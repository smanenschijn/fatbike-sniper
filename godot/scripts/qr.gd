class_name Qr
extends RefCounted
## A small QR encoder for the co-op link: always version 4 (33x33), error correction L, byte mode, mask 0. Up to 78 bytes.

const N := 33
const DATA := 80
const EC := 20


## The code as a texture (ink on white, with the quiet zone), or null when the text is too long.
static func texture(text: String, ink := Color("121216")) -> ImageTexture:
	var m := matrix(text)
	if m.is_empty():
		return null
	var img := Image.create(N + 8, N + 8, false, Image.FORMAT_RGB8)
	img.fill(Color.WHITE)
	for y in N:
		for x in N:
			if m[y * N + x] == 1:
				img.set_pixel(x + 4, y + 4, ink)
	return ImageTexture.create_from_image(img)


## 33 x 33 modules, row by row: 1 = dark.
static func matrix(text: String) -> PackedByteArray:
	var bytes := text.to_utf8_buffer()
	if bytes.size() > DATA - 2:
		return PackedByteArray()
	var bits: Array[int] = []
	_push(bits, 4, 4)
	_push(bits, bytes.size(), 8)
	for b in bytes:
		_push(bits, b, 8)
	_push(bits, 0, mini(4, DATA * 8 - bits.size()))
	while bits.size() % 8 != 0:
		bits.append(0)
	var words := PackedByteArray()
	for i in range(0, bits.size(), 8):
		var w := 0
		for k in 8:
			w = w * 2 + bits[i + k]
		words.append(w)
	var pad := 0xEC
	while words.size() < DATA:
		words.append(pad)
		pad ^= 0xEC ^ 0x11
	words.append_array(_ecc(words))

	var m := PackedByteArray()
	var fixed := PackedByteArray()
	m.resize(N * N)
	fixed.resize(N * N)
	var put := func(x: int, y: int, on: bool):
		if x >= 0 and y >= 0 and x < N and y < N:
			m[y * N + x] = int(on)
			fixed[y * N + x] = 1
	for f in [Vector2i(3, 3), Vector2i(N - 4, 3), Vector2i(3, N - 4)]:   # the three big squares with their white border
		for dy in range(-4, 5):
			for dx in range(-4, 5):
				var d := maxi(absi(dx), absi(dy))
				put.call(f.x + dx, f.y + dy, d != 2 and d != 4)
	for dy in range(-2, 3):   # the small one
		for dx in range(-2, 3):
			put.call(26 + dx, 26 + dy, maxi(absi(dx), absi(dy)) != 1)
	for i in range(8, N - 8):   # timing
		put.call(i, 6, i % 2 == 0)
		put.call(6, i, i % 2 == 0)
	var rem := 8   # format: level L (01), mask 0, then its BCH code
	for i in 10:
		rem = (rem << 1) ^ ((rem >> 9) * 0x537)
	var fmt := ((8 << 10) | rem) ^ 0x5412
	var bit := func(i: int) -> bool: return (fmt >> i) & 1 == 1
	for i in 6:
		put.call(8, i, bit.call(i))
	put.call(8, 7, bit.call(6))
	put.call(8, 8, bit.call(7))
	put.call(7, 8, bit.call(8))
	for i in range(9, 15):
		put.call(14 - i, 8, bit.call(i))
	for i in 8:
		put.call(N - 1 - i, 8, bit.call(i))
	for i in range(8, 15):
		put.call(8, N - 15 + i, bit.call(i))
	put.call(8, N - 8, true)

	var at := 0   # the data, zigzagging up and down from the bottom right
	var right := N - 1
	while right >= 1:
		if right == 6:
			right = 5
		for v in N:
			for j in 2:
				var x := right - j
				var y := N - 1 - v if ((right + 1) & 2) == 0 else v
				if fixed[y * N + x] == 1:
					continue
				var on := false
				if at < words.size() * 8:
					on = (words[at >> 3] >> (7 - (at & 7))) & 1 == 1
				at += 1
				m[y * N + x] = int(on != ((x + y) % 2 == 0))
		right -= 2
	return m


static func _push(bits: Array[int], v: int, n: int) -> void:
	for i in range(n - 1, -1, -1):
		bits.append((v >> i) & 1)


static func _mul(a: int, b: int) -> int:
	var z := 0
	for i in range(7, -1, -1):
		z = (z << 1) ^ ((z >> 7) * 0x11D)
		z ^= ((b >> i) & 1) * a
	return z


## Reed-Solomon remainder.
static func _ecc(data: PackedByteArray) -> PackedByteArray:
	var gen: Array[int] = []
	gen.resize(EC)
	gen.fill(0)
	gen[EC - 1] = 1
	var root := 1
	for i in EC:
		for j in EC:
			gen[j] = _mul(gen[j], root)
			if j + 1 < EC:
				gen[j] ^= gen[j + 1]
		root = _mul(root, 2)
	var out: Array[int] = []
	out.resize(EC)
	out.fill(0)
	for b in data:
		var f: int = b ^ out.pop_front()
		out.append(0)
		for i in EC:
			out[i] ^= _mul(gen[i], f)
	return PackedByteArray(out)
