class_name GbaData
## GBA data-format helpers shared by ROM layouts (port of tools/importer/gba.py).

const ROM_BASE := 0x08000000
const ROM_END := 0x0A000000

## Code points for cp1252 bytes 0x80..0x9F; 0xFFFD marks the undefined ones.
const _CP1252_HIGH: Array[int] = [
	0x20AC, 0xFFFD, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
	0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0xFFFD, 0x017D, 0xFFFD,
	0xFFFD, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
	0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0xFFFD, 0x017E, 0x0178,
]


## Reads a ROM pointer (0x08xxxxxx) and returns the file offset, or -1.
static func ptr(data: PackedByteArray, off: int) -> int:
	var v := data.decode_u32(off)
	if v >= ROM_BASE and v < ROM_END:
		return v - ROM_BASE
	return -1


## Decodes cp1252 bytes. Undefined bytes become U+FFFD.
static func cp1252(bytes: PackedByteArray) -> String:
	var n := bytes.size()
	if n == 0:
		return ""
	var codes := PackedInt32Array()
	codes.resize(n)
	for i in n:
		var b := bytes[i]
		codes[i] = _CP1252_HIGH[b - 0x80] if b >= 0x80 and b < 0xA0 else b
	return codes.to_byte_array().get_string_from_utf32()


## Offset of the first NUL in [off, end), or end if there is none.
static func cstr_end(data: PackedByteArray, off: int, end: int) -> int:
	var nul := data.find(0, off)
	return end if nul < 0 or nul > end else nul


## Reads 8 hex digits of `v` as a decimal number; 0 if any digit is A-F.
static func bcd_to_int(v: int) -> int:
	var out := 0
	for shift in range(28, -4, -4):
		var digit := (v >> shift) & 0xF
		if digit > 9:
			return 0
		out = out * 10 + digit
	return out


## BIOS LZ77 (SWI 0x11/0x12 format, header byte 0x10). Empty on bad input.
static func lz77_decompress(data: PackedByteArray, off: int) -> PackedByteArray:
	var out := PackedByteArray()
	var header := data.decode_u32(off)
	if header & 0xFF != 0x10:
		push_error("GbaData: not LZ77 at 0x%X" % off)
		return out
	var size := header >> 8
	out.resize(size)
	var pos := off + 4
	var n := 0
	while n < size:
		var flags := data[pos]
		pos += 1
		for bit in range(7, -1, -1):
			if n >= size:
				break
			if flags & (1 << bit):
				var b0 := data[pos]
				var b1 := data[pos + 1]
				pos += 2
				var length := (b0 >> 4) + 3
				var disp := (((b0 & 0xF) << 8) | b1) + 1
				if disp > n:
					push_error("GbaData: bad LZ77 back-reference at 0x%X" % pos)
					return PackedByteArray()
				for i in mini(length, size - n):
					out[n] = out[n - disp]
					n += 1
			else:
				out[n] = data[pos]
				n += 1
				pos += 1
	return out


## BGR555 to a little-endian RGBA8 word (R in the low byte).
static func bgr555_to_rgba(color: int, transparent: bool = false) -> int:
	var r := color & 31
	var g := (color >> 5) & 31
	var b := (color >> 10) & 31
	r = (r << 3) | (r >> 2)
	g = (g << 3) | (g >> 2)
	b = (b << 3) | (b >> 2)
	return r | (g << 8) | (b << 16) | (0 if transparent else 0xFF000000)


## `count` colors as RGBA8 words (see bgr555_to_rgba).
static func read_palette(data: PackedByteArray, off: int, count: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(count)
	for i in count:
		out[i] = bgr555_to_rgba(data.decode_u16(off + 2 * i))
	return out


## Decodes row-major 8x8 tiles (4bpp or 8bpp) into row-major palette indices.
static func tiles_to_indices(tiles: PackedByteArray, width_tiles: int, height_tiles: int,
		bpp: int = 4) -> PackedByteArray:
	var tile_size := 32 if bpp == 4 else 64
	var width := width_tiles * 8
	var px := PackedByteArray()
	px.resize(width * height_tiles * 8)
	for t in width_tiles * height_tiles:
		var base := t * tile_size
		var tx := (t % width_tiles) * 8
		@warning_ignore("integer_division")
		var ty := (t / width_tiles) * 8
		for y in 8:
			for x in 8:
				var idx: int
				if bpp == 4:
					@warning_ignore("integer_division")
					var byte := tiles[base + y * 4 + x / 2]
					idx = (byte >> 4) if x & 1 else (byte & 0xF)
				else:
					idx = tiles[base + y * 8 + x]
				px[(ty + y) * width + tx + x] = idx
	return px


## Uncompressed card picture: row-major 8x8 tiles at 6 bits per pixel (each 6
## bytes are one 8-pixel tile row, lowest bits first) with a 64-color palette.
static func tiled_6bpp_image(data: PackedByteArray, tiles_off: int, palette_off: int,
		width: int, height: int) -> Image:
	var palette := read_palette(data, palette_off, 64)
	var pixels := PackedInt32Array()
	pixels.resize(width * height)
	var off := tiles_off
	@warning_ignore("integer_division")
	var tiles_x := width / 8
	@warning_ignore("integer_division")
	var tiles_y := height / 8
	for ty in tiles_y:
		for tx in tiles_x:
			var dst := ty * 8 * width + tx * 8
			for y in 8:
				var bits := data.decode_u32(off) | (data.decode_u16(off + 4) << 32)
				pixels[dst] = palette[bits & 0x3F]
				pixels[dst + 1] = palette[(bits >> 6) & 0x3F]
				pixels[dst + 2] = palette[(bits >> 12) & 0x3F]
				pixels[dst + 3] = palette[(bits >> 18) & 0x3F]
				pixels[dst + 4] = palette[(bits >> 24) & 0x3F]
				pixels[dst + 5] = palette[(bits >> 30) & 0x3F]
				pixels[dst + 6] = palette[(bits >> 36) & 0x3F]
				pixels[dst + 7] = palette[(bits >> 42) & 0x3F]
				off += 6
				dst += width
	return Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, pixels.to_byte_array())
