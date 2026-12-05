#!/usr/bin/env python3
"""Mac-only development smoke: actual Godot peers over a local-only UDP relay."""
import argparse
import heapq
import ipaddress
from pathlib import Path
import re
import select
import socket
import subprocess
import tempfile
import time
from itertools import count


def bind(address, port=0):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind((address, port))
    return sock


def wifi_address():
    output = subprocess.check_output(["/sbin/ifconfig", "en0"], text=True)
    match = re.search(r"^\s*inet\s+(\S+)", output, re.MULTILINE)
    if not match:
        raise SystemExit("No local IPv4 on en0; set --source to a local interface address.")
    return match.group(1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="/Applications/Godot.app/Contents/MacOS/Godot")
    parser.add_argument("--source", help="Locally bound IPv4, defaults to en0")
    parser.add_argument("--host-port", type=int, default=7777, help="UDP port for the loopback host; 0 chooses a free port")
    parser.add_argument("--delay-ms", type=int, default=35)
    parser.add_argument("--drop-every", type=int, default=13, help="Drop every Nth datagram after handshake; 0 disables")
    options = parser.parse_args()
    source = options.source or wifi_address()
    address = ipaddress.IPv4Address(source)
    if address.is_loopback or address.is_multicast or not address.is_private             or options.delay_ms < 0 or options.drop_every < 0 or not 0 <= options.host_port <= 65535:
        parser.error("Use a non-loopback private local interface IPv4 and nonnegative impairment.")
    repo = Path(__file__).resolve().parents[1]
    command = [options.godot, "--headless", "--path", str(repo), "--script",
               "res://tests/lan_network_guest_host.gd", "--"]
    # Front only accepts localhost. Back only sends to the local game listener.
    with bind("127.0.0.1") as front, bind(source) as back, tempfile.TemporaryDirectory() as logs:
        host_path = Path(logs) / "host.log"
        guest_path = Path(logs) / "guest.log"
        with bind("127.0.0.1", options.host_port) as reservation:
            host_port = reservation.getsockname()[1]
        host_address = ("127.0.0.1", host_port)
        with host_path.open("wb") as fd:
            host = subprocess.Popen(command + ["host", str(host_port), source], stdout=fd, stderr=subprocess.STDOUT)
        guest = None
        try:
            deadline = time.monotonic() + 6
            while time.monotonic() < deadline and host.poll() is None:
                if b"NET_PROXY_HOST_READY" in host_path.read_bytes():
                    break
                time.sleep(0.04)
            else:
                raise RuntimeError("Host did not become ready.")
            with guest_path.open("wb") as fd:
                guest = subprocess.Popen(command + ["guest", str(front.getsockname()[1]), source], stdout=fd, stderr=subprocess.STDOUT)
            deadline = time.monotonic() + 16
            schedule = []
            seq = count()
            seen = {front: 0, back: 0}
            omitted = 0
            guest_address = None
            while time.monotonic() < deadline and (host.poll() is None or guest.poll() is None):
                for sock in select.select([front, back], [], [], 0.01)[0]:
                    data, sender = sock.recvfrom(65536)
                    if sock is front:
                        if sender[0] != "127.0.0.1" or (guest_address and sender != guest_address):
                            continue
                        guest_address = sender
                        other, recipient = back, host_address
                    elif sender == host_address and guest_address:
                        other, recipient = front, guest_address
                    else:
                        continue
                    seen[sock] += 1
                    if options.drop_every and seen[sock] > 6 and seen[sock] % options.drop_every == 0:
                        omitted += 1
                        continue
                    heapq.heappush(schedule, (time.monotonic() + options.delay_ms / 1000, next(seq), other, recipient, data))
                while schedule and schedule[0][0] <= time.monotonic():
                    _, _, out, target, payload = heapq.heappop(schedule)
                    out.sendto(payload, target)
            if host.poll() != 0 or guest.poll() != 0:
                raise RuntimeError(f"Peer exit status host={host.poll()}, guest={guest.poll()}")
            if not all(seen.values()) or (options.drop_every and not omitted):
                raise RuntimeError("Insufficient packets to exercise link impairment.")
            print(f"PASS local proxy to host UDP {host_port}: {seen[front]} client datagrams, {seen[back]} host datagrams, "
                  f"{omitted} dropped, {options.delay_ms} ms added in each direction.")
        finally:
            for process in (host, guest):
                if process is not None and process.poll() is None:
                    process.terminate()
                    process.wait(timeout=3)
            for log in (host_path, guest_path):
                if log.exists():
                    print(log.read_text(errors="replace").strip())
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
