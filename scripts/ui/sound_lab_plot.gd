extends Control
## The whole sound as built: its wave above, its spectrum over time below (60 Hz to 20 kHz, bright is loud).

const SHOW_SEC: float = 0.6
const COLS: int = 240
const ROWS: int = 96
const N: int = 512

var _wave := PackedFloat32Array()
var _image: ImageTexture

func _init() -> void:
	custom_minimum_size = Vector2(300, 220)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

static func samples(w: AudioStreamWAV) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if w == null:
		return out
	var step := 4 if w.stereo else 2 # the left side of a stereo one
	out.resize(w.data.size() / step)
	for i in range(out.size()):
		out[i] = w.data.decode_s16(i * step) / 32768.0
	return out

## In place; `re` and `im` are a power of two long.
static func fft(re: PackedFloat32Array, im: PackedFloat32Array) -> Array:
	var n := re.size()
	var j := 0
	for i in range(1, n):
		var bit := n >> 1
		while j & bit:
			j ^= bit
			bit >>= 1
		j |= bit
		if i < j:
			var a := re[i]
			re[i] = re[j]
			re[j] = a
			a = im[i]
			im[i] = im[j]
			im[j] = a
	var length := 2
	while length <= n:
		var turn := -TAU / length
		for k in range(length / 2):
			var c := cos(turn * k)
			var s := sin(turn * k)
			for start in range(k, n, length):
				var other := start + length / 2
				var r := re[other] * c - im[other] * s
				var m := re[other] * s + im[other] * c
				re[other] = re[start] - r
				im[other] = im[start] - m
				re[start] += r
				im[start] += m
		length <<= 1
	return [re, im]

func put(w: AudioStreamWAV) -> void:
	_wave = samples(w)
	var img := Image.create(COLS, ROWS, false, Image.FORMAT_RGB8)
	var total := int(SHOW_SEC * CrackSynth.RATE)
	for col in range(COLS):
		var from := col * total / COLS - N / 2
		var re := PackedFloat32Array()
		var im := PackedFloat32Array()
		re.resize(N)
		im.resize(N)
		for i in range(N):
			var at := from + i
			if at >= 0 and at < _wave.size():
				re[i] = _wave[at] * (0.5 - 0.5 * cos(TAU * i / N))
		var out := fft(re, im)
		for row in range(ROWS):
			var hz := 60.0 * pow(20000.0 / 60.0, 1.0 - row / float(ROWS - 1))
			var bin := clampi(roundi(hz * N / CrackSynth.RATE), 1, N / 2 - 1)
			var db := linear_to_db(Vector2(out[0][bin], out[1][bin]).length() / (N * 0.25) + 0.000001)
			var v := clampf((db + 75.0) / 70.0, 0.0, 1.0)
			img.set_pixel(col, row, Color(v * v * 1.2, v * v * v, 0.12 + v * 0.45 if v < 0.6 else 0.39 * (1.0 - v) * 2.5))
	_image = ImageTexture.create_from_image(img)
	queue_redraw()

func _draw() -> void:
	var half := size.y * 0.4
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.05, 0.06))
	var total := int(SHOW_SEC * CrackSynth.RATE)
	for x in range(int(size.x)):
		var a := int(float(x) / size.x * total)
		var b := mini(_wave.size(), int(float(x + 1) / size.x * total) + 1)
		var low := 0.0
		var high := 0.0
		for i in range(a, b):
			low = minf(low, _wave[i])
			high = maxf(high, _wave[i])
		draw_line(Vector2(x, half * 0.5 - high * half * 0.5), Vector2(x, half * 0.5 - low * half * 0.5 + 1.0), Color(0.55, 0.8, 1.0))
	if _image != null:
		draw_texture_rect(_image, Rect2(0, half + 2, size.x, size.y - half - 2), false)
	var font := get_theme_default_font()
	for ms in range(0, 600, 100):
		var x := ms / 600.0 * size.x
		draw_line(Vector2(x, 0), Vector2(x, size.y), Color(1, 1, 1, 0.1))
		draw_string(font, Vector2(x + 3, half - 3), "%d ms" % ms, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.6))
	for hz in [100, 1000, 5000, 10000]:
		var y: float = half + 2 + (1.0 - log(hz / 60.0) / log(20000.0 / 60.0)) * (size.y - half - 2)
		draw_string(font, Vector2(size.x - 50, y), "%d Hz" % hz, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.7))
