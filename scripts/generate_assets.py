#!/usr/bin/env python3
"""Generate the app icon set and a small placeholder demo GIF. Standard library only."""

import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ICON_DIR = ROOT / "assets" / "AppIcon.iconset"
GIF_PATH = ROOT / "assets" / "demo.gif"

SIZES = {
    "icon_16x16.png": 16,
    "icon_16x16@2x.png": 32,
    "icon_32x32.png": 32,
    "icon_32x32@2x.png": 64,
    "icon_128x128.png": 128,
    "icon_128x128@2x.png": 256,
    "icon_256x256.png": 256,
    "icon_256x256@2x.png": 512,
    "icon_512x512.png": 512,
    "icon_512x512@2x.png": 1024,
}


def png(width, height, pixels):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    raw = bytearray()
    stride = width * 3
    for y in range(height):
        raw.append(0)
        raw.extend(pixels[y * stride:(y + 1) * stride])
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")


def render_icon(size):
    pixels = bytearray([16, 16, 20]) * (size * size)
    green = (48, 209, 88)
    cx, cy = size * 0.50, size * 0.22
    half_w, half_h = size * 0.30, size * 0.055
    radius = half_h
    for y in range(int(cy - half_h) - 1, int(cy + half_h) + 2):
        for x in range(int(cx - half_w) - 1, int(cx + half_w) + 2):
            if not (0 <= x < size and 0 <= y < size):
                continue
            dx, dy = abs(x - cx), abs(y - cy)
            inside = dx <= half_w - radius or (dx - (half_w - radius)) ** 2 + dy ** 2 <= radius ** 2
            if inside and dy <= half_h:
                offset = (y * size + x) * 3
                pixels[offset:offset + 3] = bytes((244, 244, 246))
    for index, height_ratio in enumerate((0.16, 0.24, 0.18, 0.28)):
        bar_w = max(2, int(size * 0.035))
        bar_h = int(size * height_ratio)
        bx = int(size * (0.32 + index * 0.10))
        by = int(size * 0.74)
        for y in range(by - bar_h, by):
            for x in range(bx, bx + bar_w):
                if 0 <= x < size and 0 <= y < size:
                    offset = (y * size + x) * 3
                    pixels[offset:offset + 3] = bytes(green)
    return pixels


def box_down(src, src_size, dst_size):
    if src_size == dst_size:
        return src
    pixels = bytearray(dst_size * dst_size * 3)
    scale = src_size / dst_size
    for y in range(dst_size):
        for x in range(dst_size):
            x0, y0 = int(x * scale), int(y * scale)
            x1, y1 = min(src_size, int((x + 1) * scale)), min(src_size, int((y + 1) * scale))
            if x1 <= x0:
                x1 = x0 + 1
            if y1 <= y0:
                y1 = y0 + 1
            acc = [0, 0, 0]
            count = 0
            for yy in range(y0, y1):
                row = yy * src_size * 3
                for xx in range(x0, x1):
                    i = row + xx * 3
                    acc[0] += src[i]
                    acc[1] += src[i + 1]
                    acc[2] += src[i + 2]
                    count += 1
            o = (y * dst_size + x) * 3
            pixels[o:o + 3] = bytes(channel // count for channel in acc)
    return pixels


def write_icons():
    ICON_DIR.mkdir(parents=True, exist_ok=True)
    master = render_icon(1024)
    (ROOT / "assets" / "AppIcon-1024.png").write_bytes(png(1024, 1024, master))
    for name, size in SIZES.items():
        image = master if size == 1024 else box_down(master, 1024, size)
        (ICON_DIR / name).write_bytes(png(size, size, image))


def lzw(indices, min_code_size):
    clear = 1 << min_code_size
    eoi = clear + 1
    code_size = min_code_size + 1
    next_code = eoi + 1
    table = {bytes([i]): i for i in range(clear)}
    output = bytearray()
    buffer = 0
    bits = 0

    def emit(code):
        nonlocal buffer, bits, code_size
        buffer |= code << bits
        bits += code_size
        while bits >= 8:
            output.append(buffer & 0xFF)
            buffer >>= 8
            bits -= 8

    emit(clear)
    prefix = b""
    for index in indices:
        chunk = prefix + bytes([index])
        if chunk in table:
            prefix = chunk
            continue
        emit(table[prefix])
        if next_code < 4096:
            table[chunk] = next_code
            # Widen once the stored code no longer fits in the current width.
            if next_code > (1 << code_size) - 1 and code_size < 12:
                code_size += 1
            next_code += 1
        else:
            emit(clear)
            table = {bytes([i]): i for i in range(clear)}
            next_code = eoi + 1
            code_size = min_code_size + 1
        prefix = bytes([index])
    if prefix:
        emit(table[prefix])
    emit(eoi)
    if bits:
        output.append(buffer & 0xFF)
    return bytes(output)


def subblocks(data):
    out = bytearray()
    for offset in range(0, len(data), 255):
        block = data[offset:offset + 255]
        out.append(len(block))
        out.extend(block)
    out.append(0)
    return bytes(out)


def write_gif():
    width, height, frames = 480, 200, 14
    # 0 background, 1 panel, 2 progress, 3 artwork, 4 equalizer, 5 track
    palette = [
        (5, 5, 7),
        (48, 48, 54),
        (245, 245, 247),
        (96, 96, 104),
        (48, 209, 88),
        (72, 72, 80),
    ]
    while len(palette) < 8:
        palette.append((0, 0, 0))
    blob = bytearray(b"GIF89a")
    blob += struct.pack("<HHBBB", width, height, 0xF2, 0, 0)  # 8-color global table
    for red, green, blue in palette:
        blob += bytes((red, green, blue))
    # Loop forever.
    blob += b"!\xFF\x0BNETSCAPE2.0\x03\x01\x00\x00\x00"
    for frame in range(frames):
        opened = 0.2 + 0.8 * frame / (frames - 1)
        panel_w = int(120 + (250 * opened))
        panel_h = int(28 + (78 * opened))
        left = (width - panel_w) // 2
        top = 8
        pixels = bytearray([0]) * (width * height)
        for y in range(top, top + panel_h):
            for x in range(left, left + panel_w):
                pixels[y * width + x] = 1
        if opened > 0.45:
            art = (left + 16, top + 28)
            for y in range(art[1], art[1] + 36):
                for x in range(art[0], art[0] + 36):
                    if 0 <= x < width and 0 <= y < height:
                        pixels[y * width + x] = 3
            for i in range(4):
                bar_h = 8 + ((frame + i * 2) % 5) * 4
                bx = left + panel_w - 70 + i * 8
                by = top + panel_h - 18
                for y in range(by - bar_h, by):
                    if 0 <= y < height:
                        pixels[y * width + bx] = 4
                        if bx + 1 < width:
                            pixels[y * width + bx + 1] = 4
            bar_y = top + panel_h - 10
            fill = int((panel_w - 40) * ((frame % 10) / 9))
            for x in range(left + 16, left + 16 + panel_w - 40):
                if 0 <= x < width:
                    pixels[bar_y * width + x] = 5
            for x in range(left + 16, left + 16 + fill):
                if 0 <= x < width:
                    pixels[bar_y * width + x] = 2
        blob += b"!\xF9\x04\x00" + struct.pack("<HB", 12, 0) + b"\x00"
        blob += b"," + struct.pack("<HHHHB", 0, 0, width, height, 0)
        # Code size 8 matches the usual GIF palette encoder and keeps color indexes 0–7 valid.
        blob.append(8)
        blob += subblocks(lzw(pixels, 8))
    blob.append(0x3B)
    GIF_PATH.parent.mkdir(parents=True, exist_ok=True)
    GIF_PATH.write_bytes(blob)


def main():
    write_icons()
    write_gif()
    print(f"Wrote {ICON_DIR} and {GIF_PATH} ({GIF_PATH.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
