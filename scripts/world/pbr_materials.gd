class_name PBRMaterials
extends RefCounted
## Procedural PBR material library for Omne Bellum's mid-poly visual standard (A1).
## Synthesizes and caches 256x256 tileable ImageTexture sets (albedo, Sobel tangent-space
## normal map, roughness map, and cavity AO) with crisp anisotropic mipmapped linear
## filtering. Safe in headless mode with zero GPU/DisplayServer dependencies.

const TEX_SIZE: int = 256
const TEX_MASK: int = 255
const TEX_PIXELS: int = 65536
const INV_255: float = 1.0 / 255.0
const INV_TEX: float = 1.0 / 256.0

const PRESET_KEYS: Array[String] = [
	"concrete_reinforced",
	"concrete_weathered",
	"timber_planks",
	"corrugated_iron",
	"sandbag_burlap",
	"armor_olive",
	"armor_feldgrau",
	"armor_tan",
	"armor_winter",
	"armor_slate",
	"gunmetal_dark",
	"weapon_wood",
	"rubber_tread",
	"crate_wood",
	"brass_casing",
	"brick_masonry",
	"plaster_wall",
	"dark_glass",
	"barbed_wire_steel",
	"mud_earth",
	"blueprint_ghost_valid",
	"blueprint_ghost_invalid",
]

static var _base_cache: Dictionary = {}
static var _tinted_cache: Dictionary = {}
static var _noise_ready: bool = false
static var _n_broad: PackedByteArray = PackedByteArray()
static var _n_mid: PackedByteArray = PackedByteArray()
static var _n_fine: PackedByteArray = PackedByteArray()
static var _n_cell: PackedByteArray = PackedByteArray()


static func get_preset_keys() -> Array[String]:
	return PRESET_KEYS.duplicate()


static func has_preset(key: String) -> bool:
	return PRESET_KEYS.has(key)


static func clear_cache() -> void:
	_base_cache.clear()
	_tinted_cache.clear()


## Pre-synthesizes and caches procedural PBR materials (all presets when `keys` is empty)
## so loading screens can pay texture generation cost up front instead of mid-frame.
static func prewarm(keys: Array[String] = []) -> void:
	_ensure_noise()
	if keys.is_empty():
		for k in PRESET_KEYS:
			get_mat(k)
	else:
		for k in keys:
			get_mat(k)


## Returns a cached PBR StandardMaterial3D for the requested preset key and optional tint.
## Unknown keys fall back to "concrete_reinforced" so callers never receive null.
static func get_mat(key: String, tint: Color = Color.WHITE) -> StandardMaterial3D:
	var resolved: String = key if PRESET_KEYS.has(key) else "concrete_reinforced"
	if not _base_cache.has(resolved):
		_ensure_noise()
		_base_cache[resolved] = _build_preset(resolved)
	var base: StandardMaterial3D = _base_cache[resolved]
	if tint.is_equal_approx(Color.WHITE):
		return base
	var cache_key: String = "%s|%s" % [resolved, tint.to_html(true)]
	if not _tinted_cache.has(cache_key):
		var cloned: StandardMaterial3D = base.duplicate() as StandardMaterial3D
		cloned.albedo_color = base.albedo_color * tint
		_tinted_cache[cache_key] = cloned
	return _tinted_cache[cache_key]


static func _ensure_noise() -> void:
	if _noise_ready:
		return
	_n_broad = _make_seamless_noise(1944, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.025, 4)
	_n_mid = _make_seamless_noise(2026, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.075, 4)
	_n_fine = _make_seamless_noise(4099, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.20, 3)
	_n_cell = _make_seamless_noise(7717, FastNoiseLite.TYPE_CELLULAR, 0.055, 2)
	_noise_ready = true


static func _make_seamless_noise(seed_val: int, noise_type: FastNoiseLite.NoiseType, freq: float, octaves: int) -> PackedByteArray:
	var f := FastNoiseLite.new()
	f.seed = seed_val
	f.noise_type = noise_type
	f.frequency = freq
	f.fractal_type = FastNoiseLite.FRACTAL_FBM
	f.fractal_octaves = octaves
	if noise_type == FastNoiseLite.TYPE_CELLULAR:
		f.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	var img: Image = f.get_seamless_image(TEX_SIZE, TEX_SIZE)
	if img.get_format() != Image.FORMAT_L8:
		img.convert(Image.FORMAT_L8)
	return img.get_data()


static func _build_preset(key: String) -> StandardMaterial3D:
	match key:
		"concrete_reinforced":
			return _gen_concrete(false)
		"concrete_weathered":
			return _gen_concrete(true)
		"timber_planks":
			return _gen_timber_planks(false)
		"crate_wood":
			return _gen_timber_planks(true)
		"corrugated_iron":
			return _gen_corrugated_iron()
		"sandbag_burlap":
			return _gen_sandbag_burlap()
		"armor_olive":
			return _gen_painted_armor(Color(0.30, 0.34, 0.22), 0.38, 0.50, 0.72, 17, 41, false)
		"armor_feldgrau":
			return _gen_painted_armor(Color(0.31, 0.35, 0.33), 0.40, 0.48, 0.70, 83, 19, false)
		"armor_tan":
			return _gen_painted_armor(Color(0.60, 0.53, 0.37), 0.32, 0.55, 0.78, 137, 73, false)
		"armor_winter":
			return _gen_painted_armor(Color(0.79, 0.80, 0.78), 0.22, 0.54, 0.86, 191, 113, true)
		"armor_slate":
			return _gen_painted_armor(Color(0.27, 0.31, 0.35), 0.48, 0.44, 0.66, 223, 157, false)
		"gunmetal_dark":
			return _gen_gunmetal()
		"weapon_wood":
			return _gen_weapon_wood()
		"rubber_tread":
			return _gen_rubber_tread()
		"brass_casing":
			return _gen_brass_casing()
		"brick_masonry":
			return _gen_brick_masonry()
		"plaster_wall":
			return _gen_plaster_wall()
		"dark_glass":
			return _gen_dark_glass()
		"barbed_wire_steel":
			return _gen_barbed_wire_steel()
		"mud_earth":
			return _gen_mud_earth()
		"blueprint_ghost_valid":
			return _gen_blueprint_ghost(true)
		"blueprint_ghost_invalid":
			return _gen_blueprint_ghost(false)
		_:
			return _gen_concrete(false)


# ------------------------------------------------------------------ material generators

static func _gen_concrete(weathered: bool) -> StandardMaterial3D:
	var alb := PackedByteArray()
	alb.resize(TEX_PIXELS * 3)
	var rough := PackedByteArray()
	rough.resize(TEX_PIXELS)
	var hmap := PackedFloat32Array()
	hmap.resize(TEX_PIXELS)

	var ox: int = 97 if weathered else 13
	var oy: int = 163 if weathered else 29
	var base_r: float = 0.45 if weathered else 0.55
	var base_g: float = 0.46 if weathered else 0.555
	var base_b: float = 0.42 if weathered else 0.525

	for y in range(TEX_SIZE):
		var row: int = y << 8
		var form_y: int = y & 63
		var h_seam: float = 0.0
		if form_y < 3 or form_y >= 62:
			h_seam = 1.0 - float(mini(form_y, 63 - form_y)) * 0.32
		var board_band: int = y >> 6
		var band_shift: float = (float((board_band * 37 + 11) % 7) - 3.0) * 0.012
		var ny_b: int = ((y + oy) & TEX_MASK) << 8
		var ny_m: int = ((y + oy * 2) & TEX_MASK) << 8
		var ny_f: int = ((y + oy * 3) & TEX_MASK) << 8
		var ny_c: int = ((y + oy + 51) & TEX_MASK) << 8
		for x in range(TEX_SIZE):
			var idx: int = row + x
			var nb: float = float(_n_broad[ny_b | ((x + ox) & TEX_MASK)]) * INV_255
			var nm: float = float(_n_mid[ny_m | ((x + ox * 2) & TEX_MASK)]) * INV_255
			var nf: float = float(_n_fine[ny_f | ((x + ox * 3) & TEX_MASK)]) * INV_255
			var nc: float = float(_n_cell[ny_c | ((x + ox + 51) & TEX_MASK)]) * INV_255

			var v_joint_x: int = (x + (board_band & 1) * 128) & 127
			var v_seam: float = 0.8 if (v_joint_x < 2 or v_joint_x == 127) else 0.0
			var seam: float = maxf(h_seam, v_seam * 0.7)

			# Tie-rod dimples centered inside each formwork panel
			var tx: float = float(((x + 32) & 63) - 32)
			var ty: float = float((y & 63) - 32)
			var d2: float = tx * tx + ty * ty
			var dimple: float = maxf(0.0, 1.0 - d2 / 22.0)

			var aggregate: float = (nm - 0.5) * 0.14 + (nf - 0.5) * 0.12
			var pit: float = 0.0
			if weathered:
				var pit_raw: float = maxf(0.0, 0.34 - nc) / 0.34
				pit = pit_raw * pit_raw * 0.58
			else:
				var micro_pit: float = maxf(0.0, 0.18 - nc) / 0.18
				pit = micro_pit * 0.18

			var h: float = 0.72 + aggregate - seam * 0.28 - dimple * 0.32 - pit
			hmap[idx] = clampf(h, 0.0, 1.0)

			var shade: float = 1.0 + band_shift + (nb - 0.5) * 0.18 + (nm - 0.5) * 0.10 + (nf - 0.5) * 0.08
			shade -= seam * 0.18 + dimple * 0.22 + pit * 0.28
			var r_col: float = base_r * shade
			var g_col: float = base_g * shade
			var b_col: float = base_b * shade

			# Subtle vertical rain streaking & damp moss in weathered concrete
			if weathered:
				var streak: float = float(_n_broad[(((y + 33) & TEX_MASK) << 8) | ((x * 2 + 19) & TEX_MASK)]) * INV_255
				var moss: float = clampf((streak - 0.56) * 2.1 * (0.4 + h_seam * 0.6), 0.0, 0.45)
				r_col = lerpf(r_col, 0.24, moss)
				g_col = lerpf(g_col, 0.31, moss)
				b_col = lerpf(b_col, 0.20, moss)
			else:
				# Lightened bevel wear along formwork ridges
				var wear: float = clampf((form_y - 2) * 0.3, 0.0, 1.0)
				if form_y >= 3 and form_y <= 6:
					var edge_hi: float = (1.0 - float(form_y - 3) * 0.25) * 0.07 * wear
					r_col += edge_hi
					g_col += edge_hi
					b_col += edge_hi

			var i3: int = idx * 3
			alb[i3] = clampi(int(r_col * 255.0), 0, 255)
			alb[i3 + 1] = clampi(int(g_col * 255.0), 0, 255)
			alb[i3 + 2] = clampi(int(b_col * 255.0), 0, 255)

			var rv: float = (0.85 if weathered else 0.80) + (1.0 - nb) * 0.09 + seam * 0.06 + pit * 0.12
			rough[idx] = clampi(int(clampf(rv, 0.72, 0.98) * 255.0), 0, 255)

	return _finalize_material(alb, false, hmap, rough, {
		"metallic": 0.0,
		"normal_scale": 1.15 if weathered else 0.95,
		"sobel": 3.4 if weathered else 2.8,
		"ao_min": 0.55 if weathered else 0.65,
		"ao_affect": 0.50,
	})


static func _gen_timber_planks(stenciled_crate: bool) -> StandardMaterial3D:
	var alb := PackedByteArray()
	alb.resize(TEX_PIXELS * 3)
	var rough := PackedByteArray()
	rough.resize(TEX_PIXELS)
	var hmap := PackedFloat32Array()
	hmap.resize(TEX_PIXELS)

	var ox: int = 149 if stenciled_crate else 43
	var oy: int = 71 if stenciled_crate else 19

	for y in range(TEX_SIZE):
		var row: int = y << 8
		var plank_id: int = y >> 6 # 4 horizontal planks of 64 px each
		var py: int = y & 63
		var groove_h: float = 0.0
		if py < 3:
			groove_h = 1.0 - float(py) * 0.33
		elif py > 60:
			groove_h = 1.0 - float(63 - py) * 0.33

		var plank_tone: float = 0.92 + float((plank_id * 53 + (17 if stenciled_crate else 5)) % 9) * 0.022
		var butt_x: int = (plank_id * 96 + 48) & TEX_MASK
		var ny_grain: int = (((y * 4 + plank_id * 37 + oy) & TEX_MASK)) << 8
		var ny_fine: int = ((y + oy) & TEX_MASK) << 8

		for x in range(TEX_SIZE):
			var idx: int = row + x
			var gx_idx: int = (x + plank_id * 41 + ox) & TEX_MASK
			var grain_n: float = float(_n_broad[ny_grain | gx_idx]) * INV_255
			var fine_n: float = float(_n_fine[ny_fine | ((x + ox) & TEX_MASK)]) * INV_255
			var broad_n: float = float(_n_broad[(((y + oy) & TEX_MASK) << 8) | ((x + ox) & TEX_MASK)]) * INV_255

			var fiber_wave: float = sin((float(py) * 0.38 + grain_n * 5.2 + sin(float(x) * TAU * INV_TEX * 2.0) * 0.7)) * 0.5 + 0.5
			var grain: float = fiber_wave * 0.65 + fine_n * 0.35

			var dx_butt: int = mini((x - butt_x + TEX_SIZE) & TEX_MASK, (butt_x - x + TEX_SIZE) & TEX_MASK)
			var groove_v: float = 0.85 if dx_butt < 2 else 0.0
			var groove: float = maxf(groove_h, groove_v)

			# Pair of iron nail heads near butt joint on each plank
			var nail: float = 0.0
			var nail_x1: int = (butt_x + 12) & TEX_MASK
			var nail_x2: int = (butt_x - 12 + TEX_SIZE) & TEX_MASK
			var ndx: int = mini(
				mini((x - nail_x1 + TEX_SIZE) & TEX_MASK, (nail_x1 - x + TEX_SIZE) & TEX_MASK),
				mini((x - nail_x2 + TEX_SIZE) & TEX_MASK, (nail_x2 - x + TEX_SIZE) & TEX_MASK)
			)
			if ndx <= 3:
				var ndy: int = mini(absi(py - 14), absi(py - 50))
				var nd2: int = ndx * ndx + ndy * ndy
				if nd2 <= 9:
					nail = 1.0 - float(nd2) / 10.0

			var h: float = 0.74 + (grain - 0.5) * 0.14 - groove * 0.44 - nail * 0.18
			hmap[idx] = clampf(h, 0.0, 1.0)

			var r_col: float = (0.55 if stenciled_crate else 0.48) * plank_tone
			var g_col: float = (0.46 if stenciled_crate else 0.36) * plank_tone
			var b_col: float = (0.31 if stenciled_crate else 0.24) * plank_tone

			var tone: float = 0.82 + grain * 0.24 + (broad_n - 0.5) * 0.14 - groove * 0.42
			r_col *= tone
			g_col *= tone
			b_col *= tone

			if nail > 0.05:
				r_col = lerpf(r_col, 0.16, nail * 0.85)
				g_col = lerpf(g_col, 0.15, nail * 0.85)
				b_col = lerpf(b_col, 0.14, nail * 0.85)

			# Military crate stencil bands & crisp identification bar marks
			if stenciled_crate and groove < 0.3:
				var in_band: bool = (y >= 112 and y <= 142) and (x >= 28 and x <= 228)
				if in_band:
					var stencil_hit: bool = false
					if (y >= 114 and y <= 118) or (y >= 136 and y <= 140):
						stencil_hit = true
					elif x >= 44 and x <= 212 and ((x - 44) % 24) < 12 and y >= 122 and y <= 132:
						stencil_hit = true
					if stencil_hit:
						var fade: float = 0.48 + 0.30 * fine_n
						r_col = lerpf(r_col, 0.14, fade)
						g_col = lerpf(g_col, 0.15, fade)
						b_col = lerpf(b_col, 0.11, fade)

			var i3: int = idx * 3
			alb[i3] = clampi(int(r_col * 255.0), 0, 255)
			alb[i3 + 1] = clampi(int(g_col * 255.0), 0, 255)
			alb[i3 + 2] = clampi(int(b_col * 255.0), 0, 255)

			var rv: float = 0.78 + (1.0 - grain) * 0.12 + groove * 0.10 - nail * 0.25
			rough[idx] = clampi(int(clampf(rv, 0.45, 0.96) * 255.0), 0, 255)

	return _finalize_material(alb, false, hmap, rough, {
		"metallic": 0.0,
		"normal_scale": 1.0,
		"sobel": 3.0,
		"ao_min": 0.56,
		"ao_affect": 0.48,
	})


static func _gen_corrugated_iron() -> StandardMaterial3D:
	var alb := PackedByteArray()
	alb.resize(TEX_PIXELS * 3)
	var rough := PackedByteArray()
	rough.resize(TEX_PIXELS)
	var hmap := PackedFloat32Array()
	hmap.resize(TEX_PIXELS)

	for y in range(TEX_SIZE):
		var row: int = y << 8
		var lap_seam: float = 1.0 if (y >= 126 and y <= 129) else 0.0
		var ny_b: int = ((y + 37) & TEX_MASK) << 8
		var ny_m: int = ((y + 111) & TEX_MASK) << 8
		var ny_c: int = ((y + 73) & TEX_MASK) << 8
		for x in range(TEX_SIZE):
			var idx: int = row + x
			# 12 seamless sinusoidal corrugation ribs across X
			var rib_angle: float = float(x) * TAU * 12.0 * INV_TEX
			var rib: float = sin(rib_angle) * 0.5 + 0.5

			var nb: float = float(_n_broad[ny_b | ((x + 19) & TEX_MASK)]) * INV_255
			var nm: float = float(_n_mid[ny_m | ((x + 67) & TEX_MASK)]) * INV_255
			var nc: float = float(_n_cell[ny_c | ((x + 41) & TEX_MASK)]) * INV_255

			# Rivet heads along lap seam on rib crests
			var rivet: float = 0.0
			if absi(y - 122) <= 3 and rib > 0.88:
				var rdy: float = float(y - 122)
				rivet = maxf(0.0, 1.0 - rdy * rdy / 10.0) * (rib - 0.88) * 8.0

			var rust_mask: float = clampf((nb * 0.65 + (1.0 - nc) * 0.35 - 0.44 + (1.0 - rib) * 0.14 + lap_seam * 0.25) * 2.6, 0.0, 1.0)
			var spangle: float = (nc - 0.5) * 0.10 + (nm - 0.5) * 0.08

			var h: float = 0.18 + rib * 0.68 - lap_seam * 0.16 + rivet * 0.14 + (nm - 0.5) * 0.05 * rust_mask
			hmap[idx] = clampf(h, 0.0, 1.0)

			var galv: float = 0.46 + spangle + (rib - 0.5) * 0.08 - lap_seam * 0.12
			var r_col: float = lerpf(galv * 0.96, 0.43 + (nm - 0.5) * 0.14, rust_mask)
			var g_col: float = lerpf(galv * 1.00, 0.24 + (nm - 0.5) * 0.08, rust_mask)
			var b_col: float = lerpf(galv * 1.05, 0.14 + (nm - 0.5) * 0.05, rust_mask)

			var i3: int = idx * 3
			alb[i3] = clampi(int(r_col * 255.0), 0, 255)
			alb[i3 + 1] = clampi(int(g_col * 255.0), 0, 255)
			alb[i3 + 2] = clampi(int(b_col * 255.0), 0, 255)

			var rv: float = lerpf(0.42 + (1.0 - nc) * 0.14, 0.86 + nm * 0.10, rust_mask)
			rough[idx] = clampi(int(clampf(rv, 0.34, 0.96) * 255.0), 0, 255)

	return _finalize_material(alb, false, hmap, rough, {
		"metallic": 0.62,
		"normal_scale": 1.25,
		"sobel": 3.8,
		"ao_min": 0.55,
		"ao_affect": 0.45,
	})


static func _gen_sandbag_burlap() -> StandardMaterial3D:
	var alb := PackedByteArray()
	alb.resize(TEX_PIXELS * 3)
	var rough := PackedByteArray()
	rough.resize(TEX_PIXELS)
	var hmap := PackedFloat32Array()
	hmap.resize(TEX_PIXELS)

	for y in range(TEX_SIZE):
		var row: int = y << 8
		var wy_cell: int = (y >> 3) & 1 # 32 warp/weft threads per 256 px
		var weft_wave: float = sin(float(y) * TAU * 32.0 * INV_TEX) * 0.5 + 0.5
		var ny_b: int = ((y + 53) & TEX_MASK) << 8
		var ny_f: int = ((y + 109) & TEX_MASK) << 8
		for x in range(TEX_SIZE):
			var idx: int = row + x
			var wx_cell: int = (x >> 3) & 1
			var warp_wave: float = sin(float(x) * TAU * 32.0 * INV_TEX) * 0.5 + 0.5

			var over_warp: bool = ((wx_cell + wy_cell) & 1) == 0
			var weave: float = (warp_wave * 0.72 + weft_wave * 0.28) if over_warp else (weft_wave * 0.72 + warp_wave * 0.28)
			var nb: float = float(_n_broad[ny_b | ((x + 29) & TEX_MASK)]) * INV_255
			var nf: float = float(_n_fine[ny_f | ((x + 83) & TEX_MASK)]) * INV_255

			var h: float = 0.25 + weave * 0.58 + (nf - 0.5) * 0.14
			hmap[idx] = clampf(h, 0.0, 1.0)

			var dust: float = clampf((nb - 0.45) * 1.4, 0.0, 0.45)
			var shade: float = 0.80 + weave * 0.28 + (nf - 0.5) * 0.10
			var r_col: float = lerpf(0.56 * shade, 0.40, dust)
			var g_col: float = lerpf(0.49 * shade, 0.35, dust)
			var b_col: float = lerpf(0.35 * shade, 0.25, dust)

			var i3: int = idx * 3
			alb[i3] = clampi(int(r_col * 255.0), 0, 255)
			alb[i3 + 1] = clampi(int(g_col * 255.0), 0, 255)
			alb[i3 + 2] = clampi(int(b_col * 255.0), 0, 255)

			var rv: float = 0.90 + (1.0 - weave) * 0.07 + (nf - 0.5) * 0.04
			rough[idx] = clampi(int(clampf(rv, 0.84, 0.98) * 255.0), 0, 255)

	return _finalize_material(alb, false, hmap, rough, {
		"metallic": 0.0,
		"normal_scale": 0.90,
		"sobel": 2.9,
		"ao_min": 0.58,
		"ao_affect": 0.45,
	})


static func _gen_painted_armor(
	base_col: Color,
	metallic_val: float,
	rough_lo: float,
	rough_hi: float,
	ox: int,
	oy: int,
	winter_whitewash: bool
) -> StandardMaterial3D:
	var alb := PackedByteArray()
	alb.resize(TEX_PIXELS * 3)
	var rough := PackedByteArray()
	rough.resize(TEX_PIXELS)
	var hmap := PackedFloat32Array()
	hmap.resize(TEX_PIXELS)

	for y in range(TEX_SIZE):
		var row: int = y << 8
		var panel_y: bool = (y < 2 or y >= 254)
		var ny_b: int = ((y + oy) & TEX_MASK) << 8
		var ny_m: int = ((y + oy * 2) & TEX_MASK) << 8
		var ny_f: int = ((y + oy * 3) & TEX_MASK) << 8
		var ny_brush: int = (((y * 4 + oy) & TEX_MASK)) << 8
		for x in range(TEX_SIZE):
			var idx: int = row + x
			var panel_x: bool = (x < 2 or x >= 254)
			var seam: float = 1.0 if (panel_x or panel_y) else 0.0

			var nb: float = float(_n_broad[ny_b | ((x + ox) & TEX_MASK)]) * INV_255
			var nm: float = float(_n_mid[ny_m | ((x + ox * 2) & TEX_MASK)]) * INV_255
			var nf: float = float(_n_fine[ny_f | ((x + ox * 3) & TEX_MASK)]) * INV_255
			var brush: float = float(_n_mid[ny_brush | ((x + ox) & TEX_MASK)]) * INV_255

			# Corner rivet studs inside rolled armor panel
			var rx: int = mini(absi(x - 14), absi(x - 242))
			var ry: int = mini(absi(y - 14), absi(y - 242))
			var rd2: int = rx * rx + ry * ry
			var rivet: float = maxf(0.0, 1.0 - float(rd2) / 20.0) if rd2 < 20 else 0.0

			# Subtle edge paint wear exposing darker rolled steel along seam edges
			var near_edge: float = 1.0 if (x < 9 or x > 246 or y < 9 or y > 246) else 0.0
			var chip: float = clampf((nm - 0.60) * 3.0 * near_edge, 0.0, 0.85)

			var h: float = 0.64 + (nb - 0.5) * 0.08 + (brush - 0.5) * 0.06 + (nf - 0.5) * 0.04 - seam * 0.24 + rivet * 0.26
			hmap[idx] = clampf(h, 0.0, 1.0)

			var grime: float = 0.88 + nb * 0.16 + (brush - 0.5) * 0.08 - seam * 0.22
			var r_col: float = base_col.r * grime
			var g_col: float = base_col.g * grime
			var b_col: float = base_col.b * grime

			if winter_whitewash:
				# Chalky streaky whitewash scuffing down to dark primer beneath
				var wash_mask: float = clampf((nb * 0.7 + brush * 0.3 - 0.32) * 2.4, 0.0, 1.0)
				r_col = lerpf(0.28 * grime, r_col, wash_mask)
				g_col = lerpf(0.30 * grime, g_col, wash_mask)
				b_col = lerpf(0.27 * grime, b_col, wash_mask)
				var rv_w: float = lerpf(rough_lo, rough_hi, wash_mask)
				rough[idx] = clampi(int(clampf(rv_w, 0.35, 0.94) * 255.0), 0, 255)
			else:
				if chip > 0.05:
					r_col = lerpf(r_col, 0.36, chip * 0.65)
					g_col = lerpf(g_col, 0.38, chip * 0.65)
					b_col = lerpf(b_col, 0.40, chip * 0.65)
				var rv: float = lerpf(rough_lo, rough_hi, clampf(0.45 + (1.0 - nb) * 0.35 + (nm - 0.5) * 0.25 - chip * 0.35, 0.0, 1.0))
				rough[idx] = clampi(int(clampf(rv, 0.30, 0.90) * 255.0), 0, 255)

			var i3: int = idx * 3
			alb[i3] = clampi(int(r_col * 255.0), 0, 255)
			alb[i3 + 1] = clampi(int(g_col * 255.0), 0, 255)
			alb[i3 + 2] = clampi(int(b_col * 255.0), 0, 255)

	return _finalize_material(alb, false, hmap, rough, {
		"metallic": metallic_val,
		"normal_scale": 0.78,
		"sobel": 2.4,
		"ao_min": 0.65,
		"ao_affect": 0.40,
	})


static func _gen_gunmetal() -> StandardMaterial3D:
	var alb := PackedByteArray()
	alb.resize(TEX_PIXELS * 3)
	var rough := PackedByteArray()
	rough.resize(TEX_PIXELS)
	var hmap := PackedFloat32Array()
	hmap.resize(TEX_PIXELS)

	for y in range(TEX_SIZE):
		var row: int = y << 8
		var ny_b: int = ((y + 61) & TEX_MASK) << 8
		var ny_f: int = ((y * 4 + 17) & TEX_MASK) << 8
		var lathe_groove: float = sin(float(y) * TAU * 48.0 * INV_TEX) * 0.5 + 0.5
		for x in range(TEX_SIZE):
			var idx: int = row + x
			var nb: float = float(_n_broad[ny_b | ((x + 31) & TEX_MASK)]) * INV_255
			var brush: float = float(_n_mid[ny_f | ((x + 91) & TEX_MASK)]) * INV_255

			var h: float = 0.55 + (lathe_groove - 0.5) * 0.14 + (brush - 0.5) * 0.12
			hmap[idx] = clampf(h, 0.0, 1.0)

			var oil_sheen: float = 0.88 + nb * 0.20 + (brush - 0.5) * 0.08
			var i3: int = idx * 3
			alb[i3] = clampi(int(0.17 * oil_sheen * 255.0), 0, 255)
			alb[i3 + 1] = clampi(int(0.185 * oil_sheen * 255.0), 0, 255)
			alb[i3 + 2] = clampi(int(0.205 * oil_sheen * 255.0), 0, 255)

			var rv: float = 0.28 + (1.0 - nb) * 0.14 + (1.0 - brush) * 0.06
			rough[idx] = clampi(int(clampf(rv, 0.22, 0.48) * 255.0), 0, 255)

	return _finalize_material(alb, false, hmap, rough, {
		"metallic": 0.86,
		"normal_scale": 0.55,
		"sobel": 1.8,
		"ao_min": 0.76,
		"ao_affect": 0.35,
	})


static func _gen_weapon_wood() -> StandardMaterial3D:
	var alb := PackedByteArray()
	alb.resize(TEX_PIXELS * 3)
	var rough := PackedByteArray()
	rough.resize(TEX_PIXELS)
	var hmap := PackedFloat32Array()
	hmap.resize(TEX_PIXELS)

	for y in range(TEX_SIZE):
		var row: int = y << 8
		var ny_b: int = ((y * 4 + 23) & TEX_MASK) << 8
		var ny_m: int = (((y * 2) + 89) & TEX_MASK) << 8
		for x in range(TEX_SIZE):
			var idx: int = row + x
			var nb: float = float(_n_broad[ny_b | ((x + 17) & TEX_MASK)]) * INV_255
			var nm: float = float(_n_mid[ny_m | ((x + 59) & TEX_MASK)]) * INV_255

			var rings: float = sin(float(y) * TAU * 6.0 * INV_TEX + nb * 7.5 + nm * 2.2) * 0.5 + 0.5
			var grain: float = rings * 0.72 + nm * 0.28
			hmap[idx] = clampf(0.50 + (grain - 0.5) * 0.22, 0.0, 1.0)

			var r_col: float = lerpf(0.24, 0.42, grain)
			var g_col: float = lerpf(0.14, 0.26, grain)
			var b_col: float = lerpf(0.07, 0.14, grain)

			var i3: int = idx * 3
			alb[i3] = clampi(int(r_col * 255.0), 0, 255)
			alb[i3 + 1] = clampi(int(g_col * 255.0), 0, 255)
			alb[i3 + 2] = clampi(int(b_col * 255.0), 0, 255)

			var rv: float = 0.42 + (1.0 - grain) * 0.14 + (1.0 - nb) * 0.05
			rough[idx] = clampi(int(clampf(rv, 0.36, 0.62) * 255.0), 0, 255)

	return _finalize_material(alb, false, hmap, rough, {
		"metallic": 0.0,
		"normal_scale": 0.65,
		"sobel": 2.2,
		"ao_min": 0.72,
		"ao_affect": 0.35,
	})


static func _gen_rubber_tread() -> StandardMaterial3D:
	var alb := PackedByteArray()
	alb.resize(TEX_PIXELS * 3)
	var rough := PackedByteArray()
	rough.resize(TEX_PIXELS)
	var hmap := PackedFloat32Array()
	hmap.resize(TEX_PIXELS)

	for y in range(TEX_SIZE):
		var row: int = y << 8
		var ny_f: int = ((y + 47) & TEX_MASK) << 8
		var ny_b: int = ((y + 131) & TEX_MASK) << 8
		for x in range(TEX_SIZE):
			var idx: int = row + x
			# Directional V-chevron military tire / track tread blocks (4 repeats across X and Y)
			var half_mirror: int = absi(((x + 128) & TEX_MASK) - 128)
			var chev_y: int = (y + half_mirror) & 63
			var lug: float = 1.0 if (chev_y >= 10 and chev_y <= 52 and absi(x - 128) > 6) else 0.0
			var bevel_t: float = 0.0
			if chev_y >= 7 and chev_y < 10:
				bevel_t = float(chev_y - 6) / 4.0
			elif chev_y > 52 and chev_y <= 55:
				bevel_t = float(56 - chev_y) / 4.0
			var tread_h: float = maxf(lug, bevel_t)

			var nf: float = float(_n_fine[ny_f | ((x + 71) & TEX_MASK)]) * INV_255
			var nb: float = float(_n_broad[ny_b | ((x + 11) & TEX_MASK)]) * INV_255

			hmap[idx] = clampf(0.18 + tread_h * 0.72 + (nf - 0.5) * 0.08, 0.0, 1.0)

			var groove_dust: float = (1.0 - tread_h) * (0.35 + nb * 0.35)
			var base_v: float = 0.125 + (nf - 0.5) * 0.03 + tread_h * 0.02
			var r_col: float = lerpf(base_v, 0.24, groove_dust)
			var g_col: float = lerpf(base_v, 0.22, groove_dust)
			var b_col: float = lerpf(base_v * 1.04, 0.18, groove_dust)

			var i3: int = idx * 3
			alb[i3] = clampi(int(r_col * 255.0), 0, 255)
			alb[i3 + 1] = clampi(int(g_col * 255.0), 0, 255)
			alb[i3 + 2] = clampi(int(b_col * 255.0), 0, 255)

			var rv: float = 0.74 + (1.0 - tread_h) * 0.16 + (nf - 0.5) * 0.06
			rough[idx] = clampi(int(clampf(rv, 0.68, 0.96) * 255.0), 0, 255)

	return _finalize_material(alb, false, hmap, rough, {
		"metallic": 0.0,
		"normal_scale": 1.15,
		"sobel": 3.5,
		"ao_min": 0.52,
		"ao_affect": 0.50,
	})


static func _gen_brass_casing() -> StandardMaterial3D:
	var alb := PackedByteArray()
	alb.resize(TEX_PIXELS * 3)
	var rough := PackedByteArray()
	rough.resize(TEX_PIXELS)
	var hmap := PackedFloat32Array()
	hmap.resize(TEX_PIXELS)

	for y in range(TEX_SIZE):
		var row: int = y << 8
		var ny_b: int = ((y + 17) & TEX_MASK) << 8
		var ny_f: int = ((y * 4 + 5) & TEX_MASK) << 8
		var polish_ring: float = sin(float(y) * TAU * 32.0 * INV_TEX) * 0.5 + 0.5
		for x in range(TEX_SIZE):
			var idx: int = row + x
			var nb: float = float(_n_broad[ny_b | ((x + 43) & TEX_MASK)]) * INV_255
			var nf: float = float(_n_mid[ny_f | ((x + 29) & TEX_MASK)]) * INV_255

			hmap[idx] = clampf(0.55 + (polish_ring - 0.5) * 0.10 + (nf - 0.5) * 0.08, 0.0, 1.0)

			var tarnish: float = clampf((nb - 0.55) * 1.4, 0.0, 0.45)
			var r_col: float = lerpf(0.75, 0.54, tarnish) * (0.94 + nf * 0.10)
			var g_col: float = lerpf(0.60, 0.41, tarnish) * (0.94 + nf * 0.10)
			var b_col: float = lerpf(0.27, 0.19, tarnish) * (0.94 + nf * 0.10)

			var i3: int = idx * 3
			alb[i3] = clampi(int(r_col * 255.0), 0, 255)
			alb[i3 + 1] = clampi(int(g_col * 255.0), 0, 255)
			alb[i3 + 2] = clampi(int(b_col * 255.0), 0, 255)

			var rv: float = 0.22 + tarnish * 0.22 + (1.0 - nf) * 0.06
			rough[idx] = clampi(int(clampf(rv, 0.18, 0.48) * 255.0), 0, 255)

	return _finalize_material(alb, false, hmap, rough, {
		"metallic": 0.90,
		"normal_scale": 0.45,
		"sobel": 1.6,
		"ao_min": 0.80,
		"ao_affect": 0.30,
	})


static func _gen_brick_masonry() -> StandardMaterial3D:
	var alb := PackedByteArray()
	alb.resize(TEX_PIXELS * 3)
	var rough := PackedByteArray()
	rough.resize(TEX_PIXELS)
	var hmap := PackedFloat32Array()
	hmap.resize(TEX_PIXELS)

	# 8 courses (32 px high) x 4 bricks per row (64 px wide), running-bond stagger
	for y in range(TEX_SIZE):
		var row: int = y << 8
		var course: int = y >> 5
		var by: int = y & 31
		var stagger: int = (course & 1) * 32
		var ny_m: int = ((y + 19) & TEX_MASK) << 8
		var ny_f: int = ((y + 77) & TEX_MASK) << 8
		for x in range(TEX_SIZE):
			var idx: int = row + x
			var sx: int = (x + stagger) & TEX_MASK
			var brick_col: int = sx >> 6
			var bx: int = sx & 63

			var nm: float = float(_n_mid[ny_m | ((x + 37) & TEX_MASK)]) * INV_255
			var nf: float = float(_n_fine[ny_f | ((x + 113) & TEX_MASK)]) * INV_255

			var edge_x: int = mini(bx, 63 - bx)
			var edge_y: int = mini(by, 31 - by)
			var edge_d: int = mini(edge_x, edge_y)

			var brick_mask: float = clampf(float(edge_d - 2) * 0.45, 0.0, 1.0)
			var h: float = lerpf(0.22 + (nf - 0.5) * 0.08, 0.78 + (nm - 0.5) * 0.14 + (nf - 0.5) * 0.10, brick_mask)
			hmap[idx] = clampf(h, 0.0, 1.0)

			var b_hash: int = (course * 73 + brick_col * 151 + 29) % 11
			var hue_t: float = float(b_hash) / 10.0
			var br: float = lerpf(0.39, 0.54, hue_t) * (0.86 + nm * 0.22)
			var bg: float = lerpf(0.21, 0.29, hue_t) * (0.86 + nm * 0.22)
			var bb: float = lerpf(0.16, 0.21, hue_t) * (0.86 + nm * 0.22)

			var mortar_v: float = 0.52 + (nf - 0.5) * 0.10
			var r_col: float = lerpf(mortar_v * 1.02, br, brick_mask)
			var g_col: float = lerpf(mortar_v * 0.99, bg, brick_mask)
			var b_col: float = lerpf(mortar_v * 0.92, bb, brick_mask)

			var i3: int = idx * 3
			alb[i3] = clampi(int(r_col * 255.0), 0, 255)
			alb[i3 + 1] = clampi(int(g_col * 255.0), 0, 255)
			alb[i3 + 2] = clampi(int(b_col * 255.0), 0, 255)

			var rv: float = lerpf(0.95, 0.80 + (1.0 - nm) * 0.12, brick_mask)
			rough[idx] = clampi(int(clampf(rv, 0.76, 0.98) * 255.0), 0, 255)

	return _finalize_material(alb, false, hmap, rough, {
		"metallic": 0.0,
		"normal_scale": 1.20,
		"sobel": 3.6,
		"ao_min": 0.50,
		"ao_affect": 0.52,
	})


static func _gen_plaster_wall() -> StandardMaterial3D:
	var alb := PackedByteArray()
	alb.resize(TEX_PIXELS * 3)
	var rough := PackedByteArray()
	rough.resize(TEX_PIXELS)
	var hmap := PackedFloat32Array()
	hmap.resize(TEX_PIXELS)

	for y in range(TEX_SIZE):
		var row: int = y << 8
		var ny_b: int = ((y + 89) & TEX_MASK) << 8
		var ny_m: int = ((y + 157) & TEX_MASK) << 8
		var ny_f: int = ((y + 31) & TEX_MASK) << 8
		var ny_c: int = ((y + 193) & TEX_MASK) << 8
		for x in range(TEX_SIZE):
			var idx: int = row + x
			var nb: float = float(_n_broad[ny_b | ((x + 53) & TEX_MASK)]) * INV_255
			var nm: float = float(_n_mid[ny_m | ((x + 127) & TEX_MASK)]) * INV_255
			var nf: float = float(_n_fine[ny_f | ((x + 17) & TEX_MASK)]) * INV_255
			var nc: float = float(_n_cell[ny_c | ((x + 101) & TEX_MASK)]) * INV_255

			var chip: float = clampf((0.20 - nc) * 5.0, 0.0, 1.0)
			var h: float = 0.72 + (nb - 0.5) * 0.14 + (nm - 0.5) * 0.10 + (nf - 0.5) * 0.08 - chip * 0.30
			hmap[idx] = clampf(h, 0.0, 1.0)

			var tone: float = 0.90 + nb * 0.14 + (nf - 0.5) * 0.06
			var r_col: float = lerpf(0.69 * tone, 0.50, chip * 0.75)
			var g_col: float = lerpf(0.65 * tone, 0.45, chip * 0.75)
			var b_col: float = lerpf(0.56 * tone, 0.37, chip * 0.75)

			var i3: int = idx * 3
			alb[i3] = clampi(int(r_col * 255.0), 0, 255)
			alb[i3 + 1] = clampi(int(g_col * 255.0), 0, 255)
			alb[i3 + 2] = clampi(int(b_col * 255.0), 0, 255)

			var rv: float = 0.84 + (1.0 - nb) * 0.08 + chip * 0.08
			rough[idx] = clampi(int(clampf(rv, 0.78, 0.97) * 255.0), 0, 255)

	return _finalize_material(alb, false, hmap, rough, {
		"metallic": 0.0,
		"normal_scale": 0.85,
		"sobel": 2.6,
		"ao_min": 0.65,
		"ao_affect": 0.40,
	})


static func _gen_dark_glass() -> StandardMaterial3D:
	var alb := PackedByteArray()
	alb.resize(TEX_PIXELS * 4)
	var rough := PackedByteArray()
	rough.resize(TEX_PIXELS)
	var hmap := PackedFloat32Array()
	hmap.resize(TEX_PIXELS)

	for y in range(TEX_SIZE):
		var row: int = y << 8
		var ny_b: int = ((y + 41) & TEX_MASK) << 8
		var ny_f: int = ((y + 173) & TEX_MASK) << 8
		var edge_y: float = absf(float(y) * INV_TEX - 0.5) * 2.0
		for x in range(TEX_SIZE):
			var idx: int = row + x
			var edge_x: float = absf(float(x) * INV_TEX - 0.5) * 2.0
			var edge_grime: float = pow(maxf(edge_x, edge_y), 3.0)
			var nb: float = float(_n_broad[ny_b | ((x + 67) & TEX_MASK)]) * INV_255
			var nf: float = float(_n_fine[ny_f | ((x + 23) & TEX_MASK)]) * INV_255

			var grime: float = clampf(edge_grime * (0.45 + nb * 0.55), 0.0, 0.65)
			hmap[idx] = clampf(0.50 + (nf - 0.5) * 0.04 + grime * 0.08, 0.0, 1.0)

			var i4: int = idx * 4
			alb[i4] = clampi(int(lerpf(0.10, 0.22, grime) * 255.0), 0, 255)
			alb[i4 + 1] = clampi(int(lerpf(0.16, 0.25, grime) * 255.0), 0, 255)
			alb[i4 + 2] = clampi(int(lerpf(0.19, 0.24, grime) * 255.0), 0, 255)
			alb[i4 + 3] = clampi(int(lerpf(0.70, 0.88, grime) * 255.0), 0, 255)

			var rv: float = 0.07 + grime * 0.28 + nf * 0.03
			rough[idx] = clampi(int(clampf(rv, 0.05, 0.42) * 255.0), 0, 255)

	return _finalize_material(alb, true, hmap, rough, {
		"metallic": 0.18,
		"specular": 0.85,
		"normal_scale": 0.25,
		"sobel": 1.4,
		"ao_min": 0.85,
		"ao_affect": 0.20,
		"transparent": true,
		"alpha": 0.85,
	})


static func _gen_barbed_wire_steel() -> StandardMaterial3D:
	var alb := PackedByteArray()
	alb.resize(TEX_PIXELS * 3)
	var rough := PackedByteArray()
	rough.resize(TEX_PIXELS)
	var hmap := PackedFloat32Array()
	hmap.resize(TEX_PIXELS)

	for y in range(TEX_SIZE):
		var row: int = y << 8
		var ny_m: int = ((y + 139) & TEX_MASK) << 8
		var ny_f: int = ((y + 11) & TEX_MASK) << 8
		for x in range(TEX_SIZE):
			var idx: int = row + x
			var twist: float = sin(float((x + y) & TEX_MASK) * TAU * 16.0 * INV_TEX) * 0.5 + 0.5
			var nm: float = float(_n_mid[ny_m | ((x + 89) & TEX_MASK)]) * INV_255
			var nf: float = float(_n_fine[ny_f | ((x + 53) & TEX_MASK)]) * INV_255

			hmap[idx] = clampf(0.24 + twist * 0.56 + (nf - 0.5) * 0.16, 0.0, 1.0)

			var rust: float = clampf((nm - 0.42) * 2.2, 0.0, 0.85)
			var r_col: float = lerpf(0.28, 0.44, rust) * (0.85 + twist * 0.24)
			var g_col: float = lerpf(0.28, 0.24, rust) * (0.85 + twist * 0.24)
			var b_col: float = lerpf(0.29, 0.15, rust) * (0.85 + twist * 0.24)

			var i3: int = idx * 3
			alb[i3] = clampi(int(r_col * 255.0), 0, 255)
			alb[i3 + 1] = clampi(int(g_col * 255.0), 0, 255)
			alb[i3 + 2] = clampi(int(b_col * 255.0), 0, 255)

			var rv: float = lerpf(0.46, 0.82, rust) + (1.0 - twist) * 0.08
			rough[idx] = clampi(int(clampf(rv, 0.40, 0.92) * 255.0), 0, 255)

	return _finalize_material(alb, false, hmap, rough, {
		"metallic": 0.72,
		"normal_scale": 1.0,
		"sobel": 3.2,
		"ao_min": 0.58,
		"ao_affect": 0.45,
	})


static func _gen_mud_earth() -> StandardMaterial3D:
	var alb := PackedByteArray()
	alb.resize(TEX_PIXELS * 3)
	var rough := PackedByteArray()
	rough.resize(TEX_PIXELS)
	var hmap := PackedFloat32Array()
	hmap.resize(TEX_PIXELS)

	for y in range(TEX_SIZE):
		var row: int = y << 8
		var ny_b: int = ((y + 7) & TEX_MASK) << 8
		var ny_m: int = ((y + 101) & TEX_MASK) << 8
		var ny_f: int = ((y + 199) & TEX_MASK) << 8
		var ny_c: int = ((y + 37) & TEX_MASK) << 8
		for x in range(TEX_SIZE):
			var idx: int = row + x
			var nb: float = float(_n_broad[ny_b | ((x + 17) & TEX_MASK)]) * INV_255
			var nm: float = float(_n_mid[ny_m | ((x + 73) & TEX_MASK)]) * INV_255
			var nf: float = float(_n_fine[ny_f | ((x + 149) & TEX_MASK)]) * INV_255
			var nc: float = float(_n_cell[ny_c | ((x + 61) & TEX_MASK)]) * INV_255

			var clod: float = nb * 0.45 + nm * 0.30 + (1.0 - nc) * 0.15 + nf * 0.10
			var puddle: float = clampf((0.36 - clod) * 5.0, 0.0, 1.0)
			var h: float = lerpf(clod, 0.34, puddle * 0.85)
			hmap[idx] = clampf(h, 0.0, 1.0)

			var dry_r: float = 0.27 * (0.78 + clod * 0.42)
			var dry_g: float = 0.21 * (0.78 + clod * 0.42)
			var dry_b: float = 0.145 * (0.78 + clod * 0.42)
			var r_col: float = lerpf(dry_r, 0.13, puddle)
			var g_col: float = lerpf(dry_g, 0.105, puddle)
			var b_col: float = lerpf(dry_b, 0.08, puddle)

			var i3: int = idx * 3
			alb[i3] = clampi(int(r_col * 255.0), 0, 255)
			alb[i3 + 1] = clampi(int(g_col * 255.0), 0, 255)
			alb[i3 + 2] = clampi(int(b_col * 255.0), 0, 255)

			var rv: float = lerpf(0.84 + nf * 0.12, 0.26, puddle)
			rough[idx] = clampi(int(clampf(rv, 0.22, 0.96) * 255.0), 0, 255)

	return _finalize_material(alb, false, hmap, rough, {
		"metallic": 0.0,
		"normal_scale": 1.15,
		"sobel": 3.4,
		"ao_min": 0.54,
		"ao_affect": 0.50,
	})


static func _gen_blueprint_ghost(valid: bool) -> StandardMaterial3D:
	var alb := PackedByteArray()
	alb.resize(TEX_PIXELS * 4)
	var rough := PackedByteArray()
	rough.resize(TEX_PIXELS)
	var hmap := PackedFloat32Array()
	hmap.resize(TEX_PIXELS)

	var base_r: float = 0.16 if valid else 0.92
	var base_g: float = 0.92 if valid else 0.22
	var base_b: float = 0.72 if valid else 0.18

	for y in range(TEX_SIZE):
		var row: int = y << 8
		var major_y: bool = (y & 63) < 3
		var minor_y: bool = (y & 15) == 0
		for x in range(TEX_SIZE):
			var idx: int = row + x
			var major_x: bool = (x & 63) < 3
			var minor_x: bool = (x & 15) == 0

			var line_val: float = 0.0
			if major_x or major_y:
				line_val = 1.0
			elif minor_x or minor_y:
				line_val = 0.45
			elif not valid and (((x + y) & 31) < 10):
				line_val = 0.60

			hmap[idx] = clampf(0.45 + line_val * 0.40, 0.0, 1.0)

			var boost: float = 0.78 + line_val * 0.35
			var alpha: float = clampf(0.56 + line_val * 0.44, 0.0, 1.0)
			var i4: int = idx * 4
			alb[i4] = clampi(int(minf(1.0, base_r * boost) * 255.0), 0, 255)
			alb[i4 + 1] = clampi(int(minf(1.0, base_g * boost) * 255.0), 0, 255)
			alb[i4 + 2] = clampi(int(minf(1.0, base_b * boost) * 255.0), 0, 255)
			alb[i4 + 3] = clampi(int(alpha * 255.0), 0, 255)

			rough[idx] = clampi(int(lerpf(0.32, 0.14, line_val) * 255.0), 0, 255)

	return _finalize_material(alb, true, hmap, rough, {
		"metallic": 0.0,
		"normal_scale": 0.45,
		"sobel": 1.8,
		"ao_min": 0.82,
		"ao_affect": 0.15,
		"transparent": true,
		"alpha": 0.56 if valid else 0.62,
		"cull_disabled": true,
		"emission": Color(base_r, base_g, base_b),
		"emission_energy": 0.75 if valid else 0.85,
	})


# ------------------------------------------------------------------ Sobel normal, cavity AO & packing

static func _finalize_material(
	albedo_bytes: PackedByteArray,
	albedo_rgba: bool,
	hmap: PackedFloat32Array,
	rough_bytes: PackedByteArray,
	cfg: Dictionary
) -> StandardMaterial3D:
	var sobel_strength: float = float(cfg.get("sobel", 2.8))
	var ao_min: float = float(cfg.get("ao_min", 0.60))

	var normal_bytes := PackedByteArray()
	normal_bytes.resize(TEX_PIXELS * 3)
	var ao_bytes := PackedByteArray()
	ao_bytes.resize(TEX_PIXELS)

	for y in range(TEX_SIZE):
		var ym: int = ((y + TEX_SIZE - 1) & TEX_MASK) << 8
		var y0: int = y << 8
		var yp: int = ((y + 1) & TEX_MASK) << 8
		var y_m2: int = ((y + TEX_SIZE - 2) & TEX_MASK) << 8
		var y_p2: int = ((y + 2) & TEX_MASK) << 8
		var y_m5: int = ((y + TEX_SIZE - 5) & TEX_MASK) << 8
		var y_p5: int = ((y + 5) & TEX_MASK) << 8

		for x in range(TEX_SIZE):
			var idx: int = y0 + x
			var xm: int = (x + TEX_SIZE - 1) & TEX_MASK
			var xp: int = (x + 1) & TEX_MASK

			# Seamless toroidal 3x3 Sobel filter
			var tl: float = hmap[ym + xm]
			var tc: float = hmap[ym + x]
			var tr: float = hmap[ym + xp]
			var ml: float = hmap[y0 + xm]
			var mc: float = hmap[idx]
			var mr: float = hmap[y0 + xp]
			var bl: float = hmap[yp + xm]
			var bc: float = hmap[yp + x]
			var br: float = hmap[yp + xp]

			var gx: float = (tr + 2.0 * mr + br) - (tl + 2.0 * ml + bl)
			var gy: float = (bl + 2.0 * bc + br) - (tl + 2.0 * tc + tr)

			# Godot uses OpenGL Y+ (Green-Up) tangent-space normal maps:
			# +X right (R > 0.5), +Y up toward image top / -v (G > 0.5), +Z outward (B > 0.5).
			# Since image +y runs downward, gy = dh/dy_down = -dh/dy_up, so ny = +gy * sobel_strength.
			var nx: float = -gx * sobel_strength
			var ny: float = gy * sobel_strength
			var inv_len: float = 1.0 / sqrt(nx * nx + ny * ny + 1.0)
			nx *= inv_len
			ny *= inv_len
			var nz: float = inv_len

			var i3: int = idx * 3
			normal_bytes[i3] = clampi(int((nx * 0.5 + 0.5) * 255.0 + 0.5), 0, 255)
			normal_bytes[i3 + 1] = clampi(int((ny * 0.5 + 0.5) * 255.0 + 0.5), 0, 255)
			normal_bytes[i3 + 2] = clampi(int((nz * 0.5 + 0.5) * 255.0 + 0.5), 0, 255)

			# Subtle multi-radius toroidal cavity AO
			var x_m2: int = (x + TEX_SIZE - 2) & TEX_MASK
			var x_p2: int = (x + 2) & TEX_MASK
			var x_m5: int = (x + TEX_SIZE - 5) & TEX_MASK
			var x_p5: int = (x + 5) & TEX_MASK
			var avg_local: float = (
				hmap[y_m2 + x] + hmap[y_p2 + x] + hmap[y0 + x_m2] + hmap[y0 + x_p2]
				+ hmap[y_m5 + x] + hmap[y_p5 + x] + hmap[y0 + x_m5] + hmap[y0 + x_p5]
			) * 0.125
			var cavity: float = maxf(0.0, avg_local - mc)
			var ao_val: float = clampf(1.0 - cavity * 2.2, ao_min, 1.0)
			ao_bytes[idx] = clampi(int(ao_val * 255.0 + 0.5), 0, 255)

	var alb_fmt: Image.Format = Image.FORMAT_RGBA8 if albedo_rgba else Image.FORMAT_RGB8
	var tex_albedo: ImageTexture = _make_mipmapped_tex(albedo_bytes, alb_fmt)
	var tex_normal: ImageTexture = _make_mipmapped_tex(normal_bytes, Image.FORMAT_RGB8)
	var tex_rough: ImageTexture = _make_mipmapped_tex(rough_bytes, Image.FORMAT_L8)
	var tex_ao: ImageTexture = _make_mipmapped_tex(ao_bytes, Image.FORMAT_L8)

	var mat := StandardMaterial3D.new()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.albedo_color = Color(1.0, 1.0, 1.0, float(cfg.get("alpha", 1.0)))
	mat.albedo_texture = tex_albedo
	mat.metallic = float(cfg.get("metallic", 0.0))
	mat.metallic_specular = float(cfg.get("specular", 0.5))
	mat.roughness = 1.0
	mat.roughness_texture = tex_rough
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.normal_enabled = true
	mat.normal_texture = tex_normal
	mat.normal_scale = float(cfg.get("normal_scale", 1.0))
	mat.ao_enabled = true
	mat.ao_texture = tex_ao
	mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.ao_light_affect = float(cfg.get("ao_affect", 0.40))

	if bool(cfg.get("transparent", false)):
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if bool(cfg.get("cull_disabled", false)):
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if cfg.has("emission"):
		mat.emission_enabled = true
		mat.emission = cfg["emission"] as Color
		mat.emission_energy_multiplier = float(cfg.get("emission_energy", 0.75))

	return mat


static func _make_mipmapped_tex(bytes: PackedByteArray, fmt: Image.Format) -> ImageTexture:
	var img: Image = Image.create_from_data(TEX_SIZE, TEX_SIZE, false, fmt, bytes)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
