"""GBA data-format helpers shared by ROM layouts. Standard library only."""
from __future__ import annotations

import struct
import zlib


def u16(data: bytes, off: int) -> int:
    return struct.unpack_from("<H", data, off)[0]


def u32(data: bytes, off: int) -> int:
    return struct.unpack_from("<I", data, off)[0]


def ptr(data: bytes, off: int) -> int | None:
    """Reads a ROM pointer (0x08xxxxxx) and returns the file offset, or None."""
    v = u32(data, off)
    if 0x08000000 <= v < 0x0A000000:
        return v - 0x08000000
    return None


def lz77_decompress(data: bytes, off: int) -> bytes:
    """BIOS LZ77 (SWI 0x11/0x12 format, header byte 0x10)."""
    header = u32(data, off)
    if header & 0xFF != 0x10:
        raise ValueError(f"not LZ77 at 0x{off:X}")
    size = header >> 8
    out = bytearray()
    pos = off + 4
    while len(out) < size:
        flags = data[pos]
        pos += 1
        for bit in range(7, -1, -1):
            if len(out) >= size:
                break
            if flags & (1 << bit):
                b0, b1 = data[pos], data[pos + 1]
                pos += 2
                length = (b0 >> 4) + 3
                disp = ((b0 & 0xF) << 8 | b1) + 1
                for _ in range(length):
                    out.append(out[-disp])
            else:
                out.append(data[pos])
                pos += 1
    return bytes(out[:size])


def bgr555_to_rgba(color: int, transparent: bool = False) -> tuple[int, int, int, int]:
    r, g, b = color & 31, (color >> 5) & 31, (color >> 10) & 31
    return ((r << 3) | (r >> 2), (g << 3) | (g >> 2), (b << 3) | (b >> 2), 0 if transparent else 255)


def read_palette(data: bytes, off: int, count: int) -> list[tuple[int, int, int, int]]:
    return [bgr555_to_rgba(u16(data, off + 2 * i)) for i in range(count)]


def tiles_to_indices(tiles: bytes, width_tiles: int, height_tiles: int, bpp: int = 4) -> list[list[int]]:
    """Decodes row-major 8x8 tiles (4bpp or 8bpp) into a 2D list of palette indices."""
    tile_size = 32 if bpp == 4 else 64
    w, h = width_tiles * 8, height_tiles * 8
    px = [[0] * w for _ in range(h)]
    for t in range(width_tiles * height_tiles):
        base = t * tile_size
        tx, ty = (t % width_tiles) * 8, (t // width_tiles) * 8
        for y in range(8):
            for x in range(8):
                if bpp == 4:
                    byte = tiles[base + y * 4 + x // 2]
                    idx = (byte >> 4) if x & 1 else (byte & 0xF)
                else:
                    idx = tiles[base + y * 8 + x]
                px[ty + y][tx + x] = idx
    return px


def write_png(path, width: int, height: int, rgba_rows: list[list[tuple[int, int, int, int]]]) -> None:
    raw = b"".join(b"\0" + b"".join(bytes(p) for p in row) for row in rgba_rows)

    def chunk(tag: bytes, body: bytes) -> bytes:
        return struct.pack(">I", len(body)) + tag + body + struct.pack(">I", zlib.crc32(tag + body))

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)
