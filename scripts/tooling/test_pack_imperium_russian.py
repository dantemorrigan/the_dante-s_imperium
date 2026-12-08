#!/usr/bin/env python3
"""Synthetic smoke tests for the unpack-free Imperium BIG packer."""
from __future__ import annotations
from pathlib import Path
import struct
import tempfile
import unittest

from pack_imperium_russian import CSF, MAX_ARCHIVE, make_pack, read_entries


def big(path: Path, entries: list[tuple[bytes, bytes]]) -> Path:
    offset = 16 + sum(9 + len(name) for name, _ in entries)
    index, payload = bytearray(), bytearray()
    for name, data in entries:
        index += struct.pack(">II", offset + len(payload), len(data)) + name + b"\0"
        payload += data
    path.write_bytes(b"BIGF" + struct.pack("<I", offset + len(payload)) +
                     struct.pack(">II", len(entries), offset) + index + payload)
    return path


def synthetic_csf():
    label = b"TEST:Menu"
    encoded = bytes(c ^ 255 for c in "Играть".encode("utf-16-le"))
    return (b" FSC" + struct.pack("<5I", 3, 1, 1, 0, 0) +
            b" LBL" + struct.pack("<II", 1, len(label)) + label +
            b" RTS" + struct.pack("<I", len(encoded) // 2) + encoded)


def synthetic_wave():
    fmt = struct.pack("<HHIIHH", 1, 1, 8000, 16000, 2, 16)
    body = b"WAVEfmt " + struct.pack("<I", len(fmt)) + fmt + b"data\x02\x00\x00\x00\x00\x00"
    return b"RIFF" + struct.pack("<I", len(body)) + body


class LanguagePackTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.text = big(self.root / "text.big", [
            (b"Data/Russian/Generals.csf", synthetic_csf()),
            (b"Data/INI/Weapon.ini", b"unrelated"),
            (b"../../escaped.wav", b"outside"),
        ])

    def test_merge_and_filter(self):
        voice = big(self.root / "voice.big", [
            (b"Data\\Audio\\Speech\\RuSsiAn\\Tester_1.wav", synthetic_wave()),
            (b"Data/Audio/Sounds/english/voice-2.wav", synthetic_wave()),
            (b"Data/Audio/Sounds/neutral.wav", synthetic_wave()),
            (b"Data/Movies/demo.bik", b"unused"),
        ])
        result = self.root / "result.big"
        self.assertEqual(make_pack(self.text, [voice], result), 2)
        with result.open("rb") as stream:
            entries = dict(read_entries(stream, result))
            self.assertEqual(set(entries), {
                CSF, b"data\\audio\\speech\\english\\tester_1.wav",
                b"data\\audio\\sounds\\english\\voice-2.wav"
            })
            for name, entry in entries.items():
                stream.seek(entry.offset)
                self.assertEqual(stream.read(entry.size), synthetic_csf() if name == CSF else synthetic_wave())
        second = self.root / "two.big"
        make_pack(self.text, [voice], second)
        self.assertEqual(second.read_bytes(), result.read_bytes())

    def test_no_voice_and_no_overwrite(self):
        result = self.root / "result.big"
        self.assertEqual(make_pack(self.text, [], result), 0)
        previous = result.read_bytes()
        with self.assertRaises(FileExistsError):
            make_pack(self.text, [], result)
        self.assertEqual(result.read_bytes(), previous)
        with self.assertRaises(FileExistsError):
            make_pack(self.text, [], self.text)

    def test_alias_collision_and_truncation(self):
        bad = big(self.root / "bad.big", [
            (b"data/english/generals.csf", synthetic_csf()),
            (b"DATA/Russian/Generals.CSF", synthetic_csf()),
        ])
        result = self.root / "result.big"
        with self.assertRaisesRegex(ValueError, "duplicate"):
            make_pack(bad, [], result)
        self.assertFalse(result.exists())
        blob = bytearray(self.text.read_bytes())
        struct.pack_into(">I", blob, 16, MAX_ARCHIVE)
        bad.write_bytes(blob)
        with self.assertRaisesRegex(ValueError, "bounds"):
            make_pack(bad, [], result)
        self.assertFalse(result.exists())
        self.assertFalse(list(self.root.glob(".imperium-language-*")))

    def test_rejects_bad_payloads(self):
        result = self.root / "result.big"
        invalid_csf = big(self.root / "invalid_csf.big", [(CSF, synthetic_csf()[:-2])])
        with self.assertRaisesRegex(ValueError, "invalid Zero Hour CSF"):
            make_pack(invalid_csf, [], result)
        invalid_voice = big(self.root / "invalid_voice.big", [
            (b"Data/audio/speech/russian/phony.wav", b"broken")
        ])
        with self.assertRaisesRegex(ValueError, "invalid WAV"):
            make_pack(self.text, [invalid_voice], result)
        self.assertFalse(result.exists())


if __name__ == "__main__":
    unittest.main()
