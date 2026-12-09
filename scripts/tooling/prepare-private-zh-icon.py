#!/usr/bin/env python3
"""Adapt the original EA Zero Hour icon for a private build, not a release."""
import argparse
import hashlib
from io import BytesIO
from pathlib import Path
import struct

# GeneralsMD/Code/Main/Generals.ico from electronicarts/CnC_Generals_Zero_Hour.
# This is the stock yellow-winged game icon, not the fork's blue GeneralsX X.
ORIGINAL_SHA256 = "dabd138c378c1dea55f3019420682789a68f4fc515cfa37c6cd665d8e413e504"
ORIGINAL_BYTES = 21630
ICNS_SLOTS = (
    (b"icp4", 16), (b"icp5", 32), (b"icp6", 64),
    (b"ic07", 128), (b"ic08", 256), (b"ic09", 512), (b"ic10", 1024),
    (b"ic11", 32), (b"ic12", 64), (b"ic13", 256), (b"ic14", 512),
)


def read_original(path):
    with path.open("rb") as stream:
        raw = stream.read(ORIGINAL_BYTES + 1)
    if len(raw) != ORIGINAL_BYTES or hashlib.sha256(raw).hexdigest() != ORIGINAL_SHA256:
        raise ValueError("Expected the unmodified stock Zero Hour icon from EA's source release.")
    return raw


def decode_master(raw):
    from PIL import Image

    # Pillow deduplicates several same-size ICO frames on load. Select the
    # last 48px/24-bit variant explicitly: this is the Zero Hour yellow icon.
    reserved, image_type, count = struct.unpack_from("<3H", raw)
    if (reserved, image_type, count) != (0, 1, 9):
        raise ValueError("Unexpected EA icon structure.")
    entries = [struct.unpack_from("<BBBBHHII", raw, 6 + 16 * i) for i in range(count)]
    width, height, colors, reserved, planes, depth, length, offset = entries[-1]
    if (width, height, depth) != (48, 48, 24):
        raise ValueError("Missing stock 48px icon.")
    single_entry = struct.pack("<3HBBBBHHII", 0, 1, 1, width, height, colors,
                               reserved, planes, depth, length, 22)
    image = Image.open(BytesIO(single_entry + raw[offset:offset + length])).convert("RGBA")
    if image.getextrema()[3] != (0, 255):
        raise ValueError("Missing stock icon transparency.")
    return image.crop(image.getbbox())


def centered(image, size, inset, background=(0, 0, 0, 0)):
    from PIL import Image, ImageOps

    scaled = ImageOps.contain(image, (inset, inset), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (size, size), background)
    canvas.alpha_composite(scaled, ((size - scaled.width) // 2, (size - scaled.height) // 2))
    return canvas


def make_icns(image, target):
    chunks = []
    for kind, size in ICNS_SLOTS:
        png = BytesIO()
        centered(image, size, round(size * .9)).save(png, format="PNG")
        data = png.getvalue()
        chunks.append(struct.pack(">4sI", kind, len(data) + 8) + data)
    data = b"".join(chunks)
    target.write_bytes(struct.pack(">4sI", b"icns", len(data) + 8) + data)


def make_android(image, resources):
    from PIL import Image

    # Adaptive icon layers are 108dp; keep the artwork within the 66dp
    # safe zone so square, round and squircle device masks do not cut it.
    d = resources / "drawable-xxxhdpi"
    d.mkdir(parents=True, exist_ok=True)
    bg = (143, 164, 189, 255)
    Image.new("RGBA", (432, 432), bg).save(d / "imperium_zh_background.png")
    centered(image, 432, 224).save(d / "imperium_zh_foreground.png")
    d = resources / "mipmap-xxxhdpi"
    d.mkdir(parents=True, exist_ok=True)
    centered(image, 192, 164).save(d / "imperium_zh.png")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=("macos", "android", "windows"))
    parser.add_argument("original", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        raw = read_original(args.original)
        if args.platform == "windows":
            # Keep all native ICO frames byte-identical in the PE resources.
            args.output.write_bytes(raw)
            return
        image = decode_master(raw)
        if args.platform == "macos":
            make_icns(image, args.output)
        else:
            make_android(image, args.output)
    except (OSError, ValueError, ImportError) as error:
        parser.exit(1, f"Private Zero Hour icon: {error}\n")


if __name__ == "__main__":
    main()
