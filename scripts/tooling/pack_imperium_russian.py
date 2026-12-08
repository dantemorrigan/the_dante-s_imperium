#!/usr/bin/env python3
"""Build a local Imperium Zero Hour Russian language pack from your own BIG files."""
from __future__ import annotations
import argparse
from contextlib import ExitStack
from dataclasses import dataclass
import os
from pathlib import Path
import re
import stat
import struct
import tempfile
from typing import BinaryIO


MAX_ARCHIVE = 1024 ** 3
MAX_ENTRIES = 20_000
MAX_NAME = 255
MAX_CSF = 16 * 1024 ** 2
CHUNK = 1024 * 1024

CSF = b"data\\english\\generals.csf"
TEXT_PATHS = (CSF, b"data\\russian\\generals.csf")
VOICE_PATH = re.compile(
    rb"data\\audio\\(sounds|speech)\\(?:english|russian)\\([a-z0-9_ -]+\.wav)"
)
MOVIE_PATH = re.compile(
    rb"data\\(?:english|russian)\\movies\\([a-z0-9_ -]+\.bik)"
)


@dataclass(frozen=True)
class Entry:
    source: BinaryIO
    offset: int
    size: int


def localized_path(raw: bytes) -> bytes | None:
    name = raw.replace(b"/", b"\\").lower()
    if name in TEXT_PATHS:
        return CSF
    match = VOICE_PATH.fullmatch(name)
    if match:
        kind, filename = match.groups()
        if b".." not in filename:
            return b"data\\audio\\" + kind + b"\\english\\" + filename
    movie = MOVIE_PATH.fullmatch(name)
    if movie:
        filename = movie.group(1)
        if b".." not in filename:
            return b"data\\english\\movies\\" + filename
    return None


def check_csf(csf: bytes, label: Path) -> None:
    def bad():
        raise ValueError(f"{label}: invalid Zero Hour CSF")

    if len(csf) < 24 or csf[:4] != b" FSC":
        bad()
    version, labels, strings, skip, _ = struct.unpack_from("<5I", csf, 4)
    if (not 1 <= version <= 3 or not 0 < labels <= min(50_000, (len(csf) - 24) // 12)
            or strings > 100_000 or skip > len(csf) - 24):
        bad()

    cursor = 24 + skip
    counted = 0

    def take(n: int) -> bytes:
        nonlocal cursor
        if n > len(csf) - cursor:
            bad()
        begin = cursor
        cursor += n
        return csf[begin:cursor]

    def word() -> int:
        return struct.unpack("<I", take(4))[0]

    for _ in range(labels):
        if take(4) != b" LBL":
            bad()
        amount, name_len = word(), word()
        if amount > strings - counted or not 0 < name_len < 10240:
            bad()
        take(name_len)
        counted += amount
        for _ in range(amount):
            tag, text_len = take(4), word()
            if tag not in (b" RTS", b"WRTS") or text_len >= 20480:
                bad()
            take(text_len * 2)
            if tag == b"WRTS":
                extra = word()
                if extra >= 10240:
                    bad()
                take(extra)
    if counted != strings or cursor != len(csf):
        bad()


def read_entries(stream: BinaryIO, label: Path) -> list[tuple[bytes, Entry]]:
    status = os.fstat(stream.fileno())
    size = status.st_size
    if not stat.S_ISREG(status.st_mode) or not 16 <= size <= MAX_ARCHIVE:
        raise ValueError(f"{label}: expected a regular BIG file no larger than 1 GiB")
    header = stream.read(16)
    if len(header) != 16 or header[:4] not in (b"BIGF", b"BIG4"):
        raise ValueError(f"{label}: not a BIGF/BIG4 archive")
    declared = struct.unpack_from("<I", header, 4)[0]
    count, data = struct.unpack_from(">II", header, 8)
    # Older BIG producers can advertise final alignment bytes they did not write.
    # Bounds are always checked against actual file size, not that advertised value.
    if not size <= declared <= min(size + 3, MAX_ARCHIVE):
        raise ValueError(f"{label}: archive size does not match the BIG header")
    if not 0 < count <= MAX_ENTRIES or not 16 + 9 * count <= data <= min(size, 8 * 1024 ** 2):
        raise ValueError(f"{label}: invalid BIG directory size/count")

    directory = stream.read(min(data - 16, count * (8 + MAX_NAME + 1)))
    cursor = 0
    selected = []
    spans = []
    for _ in range(count):
        if cursor + 9 > len(directory):
            raise ValueError(f"{label}: truncated BIG directory")
        offset, length = struct.unpack_from(">II", directory, cursor)
        cursor += 8
        end = directory.find(b"\0", cursor, cursor + MAX_NAME + 1)
        if end <= cursor:
            raise ValueError(f"{label}: empty, too long, or unterminated BIG entry name")
        name = directory[cursor:end]
        cursor = end + 1
        if not data <= offset <= size or length > size - offset:
            raise ValueError(f"{label}: entry exceeds archive bounds: {name!r}")
        if length:
            spans.append((offset, offset + length))

        target = localized_path(name)
        if target is not None:
            if not length:
                raise ValueError(f"{label}: empty language resource: {name!r}")
            stream.seek(offset)
            if target == CSF:
                if not 24 <= length <= MAX_CSF:
                    raise ValueError(f"{label}: CSF must be at least 24 bytes and at most 16 MiB")
                check_csf(stream.read(length), label)
            elif target.endswith(b".bik"):
                bik = stream.read(min(4, length))
                if length < 44 or bik[:3] not in (b"BIK", b"KB2"):
                    raise ValueError(f"{label}: invalid BIK: {name!r}")
            else:
                wave = stream.read(min(12, length))
                if (len(wave) != 12 or wave[:4] != b"RIFF" or wave[8:] != b"WAVE"
                        or not 4 <= struct.unpack_from("<I", wave, 4)[0] <= length - 8):
                    raise ValueError(f"{label}: invalid WAV: {name!r}")
            selected.append((target, Entry(stream, offset, length)))
    spans.sort()
    if any(start < prev_end for (_, prev_end), (start, _) in zip(spans, spans[1:])):
        raise ValueError(f"{label}: overlapping BIG entry payloads")
    return selected


def align4(x: int) -> int:
    return (x + 3) & ~3


def write_pack(entries: dict[bytes, Entry], output: Path) -> None:
    names = sorted(entries)
    data = align4(16 + sum(9 + len(name) for name in names))
    end = data
    offsets = []
    for name in names:
        offsets.append(end)
        end = align4(end + entries[name].size)
    if end > MAX_ARCHIVE or len(names) > MAX_ENTRIES:
        raise ValueError("the combined pack exceeds 1 GiB or 20,000 entries")

    # Publish a complete new file atomically, never replacing an existing pack or input.
    # Hard link is standard on APFS/NTFS/typical Linux filesystems.
    temp_path = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="wb", prefix=".imperium-language-", dir=output.parent, delete=False
        ) as out:
            temp_path = Path(out.name)
            out.write(b"BIGF" + struct.pack("<I", end) + struct.pack(">II", len(names), data))
            for name, offset in zip(names, offsets):
                out.write(struct.pack(">II", offset, entries[name].size))
                out.write(name + b"\0")
            for name, offset in zip(names, offsets):
                out.write(b"\0" * (offset - out.tell()))
                entry = entries[name]
                entry.source.seek(entry.offset)
                remaining = entry.size
                while remaining:
                    block = entry.source.read(min(CHUNK, remaining))
                    if not block:
                        raise ValueError("an input archive was truncated during packaging")
                    out.write(block)
                    remaining -= len(block)
            out.write(b"\0" * (end - out.tell()))
            out.flush()
            os.fsync(out.fileno())
        os.link(temp_path, output)
    finally:
        if temp_path is not None:
            temp_path.unlink(missing_ok=True)


def make_pack(text: Path, voices: list[Path], output: Path) -> int:
    if output.suffix.lower() != ".big":
        raise ValueError("output must end in .big")
    if output.exists() or output.is_symlink():
        raise FileExistsError(f"output already exists: {output}")
    if len(voices) > 16:
        raise ValueError("at most 16 voice archives may be combined")
    entries: dict[bytes, Entry] = {}
    with ExitStack() as stack:
        for index, archive in enumerate((text, *voices)):
            if not archive.is_file():
                raise ValueError(f"{archive}: expected a regular BIG file")
            source = stack.enter_context(archive.open("rb"))
            supported = read_entries(source, archive)
            if index == 0 and not any(name == CSF for name, _ in supported):
                raise ValueError(f"{archive}: no supported Zero Hour generals.csf")
            if index and not any(name != CSF for name, _ in supported):
                raise ValueError(f"{archive}: no supported localized Zero Hour WAV entries")
            for name, entry in supported:
                if index and name == CSF:
                    raise ValueError(f"{archive}: only the text archive may provide generals.csf")
                if name in entries:
                    raise ValueError(f"{archive}: duplicate language resource: {name.decode('ascii')}")
                entries[name] = entry
        write_pack(entries, output)
    return len(entries) - 1


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--text", type=Path, required=True, help="BIG containing Zero Hour generals.csf")
    parser.add_argument("--voice", type=Path, action="append", default=[], help="optional BIG with WAV files; repeat as needed")
    parser.add_argument("--output", type=Path, required=True, help="new .big path in an existing folder")
    args = parser.parse_args()
    try:
        count = make_pack(args.text, args.voice, args.output)
    except (OSError, ValueError) as error:
        parser.exit(1, f"Could not create language pack: {error}\n")
    print(f"Created {args.output}: 1 text table, {count} localized WAV files.")


if __name__ == "__main__":
    main()
