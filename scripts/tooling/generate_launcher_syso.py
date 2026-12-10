#!/usr/bin/env python3
"""Generate a Windows x64 COFF .syso embedding an .ico file as the main PE icon.

Go automatically links *_windows_amd64.syso files when building in package mode
for GOOS=windows GOARCH=amd64, giving Play Imperium.exe the launcher icon in
Windows Explorer, Taskbar, and WinForms ExtractAssociatedIcon().
"""
import struct
import sys
from pathlib import Path

RT_ICON = 3
RT_GROUP_ICON = 14
LANG_NEUTRAL = 0x0409
IMAGE_FILE_MACHINE_AMD64 = 0x8664
IMAGE_SCN_CNT_INITIALIZED_DATA = 0x00000040
IMAGE_SCN_MEM_READ = 0x40000000
IMAGE_REL_AMD64_ADDR32NB = 0x0003


def parse_ico(data: bytes):
    reserved, img_type, count = struct.unpack_from("<HHH", data, 0)
    if reserved != 0 or img_type != 1 or count < 1:
        raise ValueError("Invalid ICO header")
    entries = []
    for i in range(count):
        w, h, color_cnt, res, planes, bit_cnt, size, offset = struct.unpack_from(
            "<BBBBHHII", data, 6 + i * 16
        )
        blob = data[offset : offset + size]
        if len(blob) != size:
            raise ValueError(f"Truncated ICO image {i}")
        entries.append((w, h, color_cnt, res, planes, bit_cnt, blob))
    return entries


def build_group_icon(entries):
    out = bytearray(struct.pack("<HHH", 0, 1, len(entries)))
    for idx, (w, h, color_cnt, res, planes, bit_cnt, blob) in enumerate(entries, start=1):
        out += struct.pack("<BBBBHHIH", w, h, color_cnt, res, planes, bit_cnt, len(blob), idx)
    return bytes(out)


def build_rsrc_section(ico_bytes: bytes):
    entries = parse_ico(ico_bytes)
    group_blob = build_group_icon(entries)

    # Resource tree:
    #   Root: [RT_ICON (3), RT_GROUP_ICON (14)]
    #     RT_ICON: ids 1..N -> lang 0x0409 -> data entry
    #     RT_GROUP_ICON: id 1 -> lang 0x0409 -> data entry
    tree = [
        (RT_ICON, [(idx, entry[6]) for idx, entry in enumerate(entries, start=1)]),
        (RT_GROUP_ICON, [(1, group_blob)]),
    ]

    # Compute layout of directory tables, data entries, and raw blobs.
    rsrc = bytearray()
    relocs = []  # offsets in .rsrc needing IMAGE_REL_AMD64_ADDR32NB to .rsrc base

    def dir_size(n_entries):
        return 16 + 8 * n_entries

    # Pre-calculate offsets
    root_off = 0
    cursor = dir_size(len(tree))

    type_dir_offs = {}
    name_dir_offs = {}
    data_entry_offs = {}

    for rtype, items in tree:
        type_dir_offs[rtype] = cursor
        cursor += dir_size(len(items))
    for rtype, items in tree:
        for rid, _ in items:
            name_dir_offs[(rtype, rid)] = cursor
            cursor += dir_size(1)
    for rtype, items in tree:
        for rid, _ in items:
            data_entry_offs[(rtype, rid)] = cursor
            cursor += 16

    # Align data blobs to 4 bytes
    blob_offs = {}
    for rtype, items in tree:
        for rid, blob in items:
            cursor = (cursor + 3) & ~3
            blob_offs[(rtype, rid)] = cursor
            cursor += len(blob)
    total_size = (cursor + 3) & ~3
    rsrc = bytearray(total_size)

    def write_dir(off, entries_list):
        struct.pack_into("<IIHHHH", rsrc, off, 0, 0, 0, 0, 0, len(entries_list))
        for i, (ident, child_off, is_dir) in enumerate(entries_list):
            val = (child_off | 0x80000000) if is_dir else child_off
            struct.pack_into("<II", rsrc, off + 16 + i * 8, ident, val)

    # Write root directory
    write_dir(root_off, [(rtype, type_dir_offs[rtype], True) for rtype, _ in tree])

    # Write type directories
    for rtype, items in tree:
        write_dir(
            type_dir_offs[rtype],
            [(rid, name_dir_offs[(rtype, rid)], True) for rid, _ in items],
        )

    # Write language directories & data entries & blobs
    for rtype, items in tree:
        for rid, blob in items:
            write_dir(
                name_dir_offs[(rtype, rid)],
                [(LANG_NEUTRAL, data_entry_offs[(rtype, rid)], False)],
            )
            de_off = data_entry_offs[(rtype, rid)]
            b_off = blob_offs[(rtype, rid)]
            struct.pack_into("<IIII", rsrc, de_off, b_off, len(blob), 0, 0)
            relocs.append(de_off)
            rsrc[b_off : b_off + len(blob)] = blob

    return bytes(rsrc), relocs


def build_coff_syso(rsrc_bytes: bytes, relocs):
    # COFF file header (20 bytes) + 1 section header (40 bytes)
    sec_data_off = 20 + 40
    reloc_off = sec_data_off + len(rsrc_bytes)
    sym_off = reloc_off + len(relocs) * 10

    file_hdr = struct.pack(
        "<HHIIIHH",
        IMAGE_FILE_MACHINE_AMD64,
        1,          # NumberOfSections
        0,          # TimeDateStamp (deterministic)
        sym_off,    # PointerToSymbolTable
        1,          # NumberOfSymbols (.rsrc section symbol)
        0,          # SizeOfOptionalHeader
        0,          # Characteristics
    )

    sec_hdr = struct.pack(
        "<8sIIIIIIHHI",
        b".rsrc\x00\x00\x00",
        0,                  # VirtualSize
        0,                  # VirtualAddress
        len(rsrc_bytes),    # SizeOfRawData
        sec_data_off,       # PointerToRawData
        reloc_off,          # PointerToRelocations
        0,                  # PointerToLinenumbers
        len(relocs),        # NumberOfRelocations
        0,                  # NumberOfLinenumbers
        IMAGE_SCN_CNT_INITIALIZED_DATA | IMAGE_SCN_MEM_READ,
    )

    reloc_bytes = b"".join(
        struct.pack("<IIH", off, 0, IMAGE_REL_AMD64_ADDR32NB) for off in relocs
    )

    # Symbol 0: .rsrc section symbol (StorageClass = IMAGE_SYM_CLASS_STATIC = 3)
    sym_bytes = struct.pack("<8sIhHBB", b".rsrc\x00\x00\x00", 0, 1, 0, 3, 0)
    # String table (4-byte size = 4, empty)
    strtab = struct.pack("<I", 4)

    return file_hdr + sec_hdr + rsrc_bytes + reloc_bytes + sym_bytes + strtab


def main():
    if len(sys.argv) != 3:
        sys.exit(f"Usage: {sys.argv[0]} <input.ico> <output.syso>")
    ico_path = Path(sys.argv[1])
    out_path = Path(sys.argv[2])
    rsrc_bytes, relocs = build_rsrc_section(ico_path.read_bytes())
    out_path.write_bytes(build_coff_syso(rsrc_bytes, relocs))
    print(f"Wrote {out_path} ({out_path.stat().st_size} bytes, {len(relocs)} relocations)")


if __name__ == "__main__":
    main()
