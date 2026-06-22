extends RefCounted

const _ECC_FORMAT_LOW := 1
const _FORMAT_MASK := 0x5412
const _FORMAT_GENERATOR := 0x537
const _DATA_CODEWORDS := {
	1: 19,
	2: 34,
	3: 55,
	4: 80,
	5: 108,
}
const _ECC_CODEWORDS := {
	1: 7,
	2: 10,
	3: 15,
	4: 20,
	5: 26,
}
const _BYTE_CAPACITY := {
	1: 17,
	2: 32,
	3: 53,
	4: 78,
	5: 106,
}


static func create_texture(text: String, module_pixels: int = 6, border_modules: int = 4) -> Texture2D:
	var matrix := _encode_text(text)
	var module_count := matrix.size()
	var image_size := (module_count + border_modules * 2) * module_pixels
	var image := Image.create(image_size, image_size, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)

	for y in range(module_count):
		for x in range(module_count):
			if int(matrix[y][x]) != 1:
				continue
			var pixel_x := (x + border_modules) * module_pixels
			var pixel_y := (y + border_modules) * module_pixels
			for dy in range(module_pixels):
				for dx in range(module_pixels):
					image.set_pixel(pixel_x + dx, pixel_y + dy, Color.BLACK)

	return ImageTexture.create_from_image(image)


static func _encode_text(text: String) -> Array:
	var bytes := text.to_utf8_buffer()
	var version := _version_for_byte_count(bytes.size())
	var size := 17 + version * 4
	var modules := _new_matrix(size, -1)
	var is_function := _new_matrix(size, false)

	_draw_function_patterns(modules, is_function, version)

	var data_codewords: Array = _make_data_codewords(bytes, version)
	var ecc_codewords: Array = _reed_solomon_remainder(data_codewords, int(_ECC_CODEWORDS[version]))
	var all_codewords := data_codewords + ecc_codewords
	var data_bits := _codewords_to_bits(all_codewords)
	_draw_data_bits(modules, is_function, data_bits)

	var best_matrix: Array = []
	var best_score := 9223372036854775807
	for mask in range(8):
		var candidate := _copy_matrix(modules)
		_apply_mask(candidate, is_function, mask)
		_draw_format_bits(candidate, is_function, mask)
		var score := _penalty_score(candidate)
		if score < best_score:
			best_score = score
			best_matrix = candidate

	return best_matrix


static func _version_for_byte_count(byte_count: int) -> int:
	for version in range(1, 6):
		if byte_count <= int(_BYTE_CAPACITY[version]):
			return version
	push_error("Pairing URL is too long for local QR generator.")
	return 5


static func _make_data_codewords(bytes: PackedByteArray, version: int) -> Array:
	var bits: Array = []
	_append_bits(bits, 0b0100, 4)
	_append_bits(bits, bytes.size(), 8)
	for byte_value in bytes:
		_append_bits(bits, int(byte_value), 8)

	var data_count := int(_DATA_CODEWORDS[version])
	var capacity_bits := data_count * 8
	var terminator: int = mini(4, capacity_bits - bits.size())
	_append_bits(bits, 0, terminator)
	while bits.size() % 8 != 0:
		bits.append(0)

	var codewords: Array = []
	for index in range(0, bits.size(), 8):
		var value := 0
		for bit_index in range(8):
			value = (value << 1) | int(bits[index + bit_index])
		codewords.append(value)

	var pad_values := [0xEC, 0x11]
	var pad_index := 0
	while codewords.size() < data_count:
		codewords.append(pad_values[pad_index % 2])
		pad_index += 1
	return codewords


static func _append_bits(bits: Array, value: int, count: int) -> void:
	for shift in range(count - 1, -1, -1):
		bits.append((value >> shift) & 1)


static func _codewords_to_bits(codewords: Array) -> Array:
	var bits: Array = []
	for codeword in codewords:
		_append_bits(bits, int(codeword), 8)
	return bits


static func _reed_solomon_remainder(data: Array, degree: int) -> Array:
	var generator := _reed_solomon_generator(degree)
	var result: Array = []
	for _i in range(degree):
		result.append(0)

	for codeword in data:
		var factor := int(codeword) ^ int(result[0])
		result.pop_front()
		result.append(0)
		for index in range(degree):
			result[index] = int(result[index]) ^ _gf_multiply(int(generator[index]), factor)
	return result


static func _reed_solomon_generator(degree: int) -> Array:
	var result: Array = []
	for _i in range(degree - 1):
		result.append(0)
	result.append(1)
	var root := 1
	for _i in range(degree):
		for index in range(degree):
			result[index] = _gf_multiply(int(result[index]), root)
			if index + 1 < degree:
				result[index] = int(result[index]) ^ int(result[index + 1])
		root = _gf_multiply(root, 2)
	return result


static func _gf_multiply(left: int, right: int) -> int:
	var result := 0
	var value := left
	var factor := right
	while factor > 0:
		if (factor & 1) != 0:
			result = result ^ value
		value = value << 1
		if (value & 0x100) != 0:
			value = value ^ 0x11D
		factor = factor >> 1
	return result & 0xFF


static func _new_matrix(size: int, value: Variant) -> Array:
	var matrix: Array = []
	for _y in range(size):
		var row: Array = []
		for _x in range(size):
			row.append(value)
		matrix.append(row)
	return matrix


static func _copy_matrix(matrix: Array) -> Array:
	var copy: Array = []
	for row in matrix:
		copy.append((row as Array).duplicate())
	return copy


static func _draw_function_patterns(modules: Array, is_function: Array, version: int) -> void:
	var size := modules.size()
	_draw_finder_pattern(modules, is_function, 0, 0)
	_draw_finder_pattern(modules, is_function, size - 7, 0)
	_draw_finder_pattern(modules, is_function, 0, size - 7)

	for index in range(8, size - 8):
		var dark := index % 2 == 0
		_set_module(modules, is_function, 6, index, dark, true)
		_set_module(modules, is_function, index, 6, dark, true)

	if version >= 2:
		_draw_alignment_pattern(modules, is_function, size - 7, size - 7)

	_reserve_format_areas(modules, is_function)
	_set_module(modules, is_function, 8, size - 8, true, true)


static func _draw_finder_pattern(modules: Array, is_function: Array, left: int, top: int) -> void:
	var size := modules.size()
	for dy in range(-1, 8):
		for dx in range(-1, 8):
			var x := left + dx
			var y := top + dy
			if x < 0 or y < 0 or x >= size or y >= size:
				continue
			var dark := (
				(dx >= 0 and dx <= 6 and (dy == 0 or dy == 6))
				or (dy >= 0 and dy <= 6 and (dx == 0 or dx == 6))
				or (dx >= 2 and dx <= 4 and dy >= 2 and dy <= 4)
			)
			_set_module(modules, is_function, x, y, dark, true)


static func _draw_alignment_pattern(modules: Array, is_function: Array, center_x: int, center_y: int) -> void:
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var dark: bool = maxi(abs(dx), abs(dy)) != 1
			_set_module(modules, is_function, center_x + dx, center_y + dy, dark, true)


static func _reserve_format_areas(modules: Array, is_function: Array) -> void:
	var size := modules.size()
	for index in range(9):
		if index != 6:
			_set_module(modules, is_function, 8, index, false, true)
			_set_module(modules, is_function, index, 8, false, true)
	for index in range(8):
		_set_module(modules, is_function, size - 1 - index, 8, false, true)
	for index in range(7):
		_set_module(modules, is_function, 8, size - 1 - index, false, true)


static func _set_module(modules: Array, is_function: Array, x: int, y: int, dark: bool, function_module: bool) -> void:
	modules[y][x] = 1 if dark else 0
	if function_module:
		is_function[y][x] = true


static func _draw_data_bits(modules: Array, is_function: Array, bits: Array) -> void:
	var size := modules.size()
	var bit_index := 0
	var upward := true
	var x := size - 1
	while x > 0:
		if x == 6:
			x -= 1
		for step in range(size):
			var y := size - 1 - step if upward else step
			for dx in range(2):
				var column := x - dx
				if bool(is_function[y][column]):
					continue
				var bit := 0
				if bit_index < bits.size():
					bit = int(bits[bit_index])
				modules[y][column] = bit
				bit_index += 1
		upward = not upward
		x -= 2


static func _apply_mask(modules: Array, is_function: Array, mask: int) -> void:
	var size := modules.size()
	for y in range(size):
		for x in range(size):
			if bool(is_function[y][x]):
				continue
			if _mask_bit(mask, x, y):
				modules[y][x] = int(modules[y][x]) ^ 1


static func _mask_bit(mask: int, x: int, y: int) -> bool:
	match mask:
		0:
			return (x + y) % 2 == 0
		1:
			return y % 2 == 0
		2:
			return x % 3 == 0
		3:
			return (x + y) % 3 == 0
		4:
			return (int(y / 2) + int(x / 3)) % 2 == 0
		5:
			return ((x * y) % 2) + ((x * y) % 3) == 0
		6:
			return (((x * y) % 2) + ((x * y) % 3)) % 2 == 0
		_:
			return (((x + y) % 2) + ((x * y) % 3)) % 2 == 0


static func _draw_format_bits(modules: Array, is_function: Array, mask: int) -> void:
	var size := modules.size()
	var bits := _format_bits(mask)
	for index in range(6):
		_set_module(modules, is_function, 8, index, ((bits >> index) & 1) != 0, true)
	_set_module(modules, is_function, 8, 7, ((bits >> 6) & 1) != 0, true)
	_set_module(modules, is_function, 8, 8, ((bits >> 7) & 1) != 0, true)
	_set_module(modules, is_function, 7, 8, ((bits >> 8) & 1) != 0, true)
	for index in range(9, 15):
		_set_module(modules, is_function, 14 - index, 8, ((bits >> index) & 1) != 0, true)

	for index in range(8):
		_set_module(modules, is_function, size - 1 - index, 8, ((bits >> index) & 1) != 0, true)
	for index in range(8, 15):
		_set_module(modules, is_function, 8, size - 15 + index, ((bits >> index) & 1) != 0, true)
	_set_module(modules, is_function, 8, size - 8, true, true)


static func _format_bits(mask: int) -> int:
	var data := (_ECC_FORMAT_LOW << 3) | mask
	var bits := data << 10
	for shift in range(14, 9, -1):
		if ((bits >> shift) & 1) != 0:
			bits = bits ^ (_FORMAT_GENERATOR << (shift - 10))
	return ((data << 10) | bits) ^ _FORMAT_MASK


static func _penalty_score(modules: Array) -> int:
	return _penalty_runs(modules) + _penalty_blocks(modules) + _penalty_finder_like(modules) + _penalty_balance(modules)


static func _penalty_runs(modules: Array) -> int:
	var size := modules.size()
	var score := 0
	for y in range(size):
		score += _line_run_penalty(modules[y])
	for x in range(size):
		var column: Array = []
		for y in range(size):
			column.append(modules[y][x])
		score += _line_run_penalty(column)
	return score


static func _line_run_penalty(values: Array) -> int:
	var score := 0
	var last := int(values[0])
	var run_length := 1
	for index in range(1, values.size()):
		var value := int(values[index])
		if value == last:
			run_length += 1
		else:
			if run_length >= 5:
				score += 3 + run_length - 5
			last = value
			run_length = 1
	if run_length >= 5:
		score += 3 + run_length - 5
	return score


static func _penalty_blocks(modules: Array) -> int:
	var size := modules.size()
	var score := 0
	for y in range(size - 1):
		for x in range(size - 1):
			var value := int(modules[y][x])
			if (
				value == int(modules[y][x + 1])
				and value == int(modules[y + 1][x])
				and value == int(modules[y + 1][x + 1])
			):
				score += 3
	return score


static func _penalty_finder_like(modules: Array) -> int:
	var size := modules.size()
	var score := 0
	for y in range(size):
		score += _line_finder_penalty(modules[y])
	for x in range(size):
		var column: Array = []
		for y in range(size):
			column.append(modules[y][x])
		score += _line_finder_penalty(column)
	return score


static func _line_finder_penalty(values: Array) -> int:
	var score := 0
	var pattern := [1, 0, 1, 1, 1, 0, 1]
	for index in range(values.size() - 6):
		var matches := true
		for offset in range(7):
			if int(values[index + offset]) != int(pattern[offset]):
				matches = false
				break
		if not matches:
			continue
		var left_light := index >= 4 and int(values[index - 1]) == 0 and int(values[index - 2]) == 0 and int(values[index - 3]) == 0 and int(values[index - 4]) == 0
		var right_light := index + 10 < values.size() and int(values[index + 7]) == 0 and int(values[index + 8]) == 0 and int(values[index + 9]) == 0 and int(values[index + 10]) == 0
		if left_light or right_light:
			score += 40
	return score


static func _penalty_balance(modules: Array) -> int:
	var dark_count := 0
	var total := modules.size() * modules.size()
	for row in modules:
		for value in row:
			if int(value) == 1:
				dark_count += 1
	var percent := dark_count * 100 / total
	var lower := percent / 5
	var upper := (percent + 4) / 5
	return int(min(abs(lower - 10), abs(upper - 10)) * 10)
