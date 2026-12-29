class_name Fields
extends RefCounted
## How the open ground of a hexagon is parcelled out (docs/12): rows of fields of different widths that lie
## at an angle to the map and bend with the land, each with its own crop. The ground, the paper map and the
## hedges between fields all read this one plan. Crops are only for the eye: they hide nobody.

enum Crop { OPEN, PASTURE, STUBBLE, PLOUGH, GREEN, HAY, GARDEN }

const CELL_M: float = 4.0
const HALF_M: float = 3520.0 # from the middle of the ground to its corners, and some to spare
const BEND: Vector2 = Vector2(60.0, 60.0) # metres the field lines wander; the shader has the same numbers
const WAVE: Vector2 = Vector2(420.0, 510.0)
# assumption: shares of pasture, stubble, plough, green crop and hay are chosen by eye for late autumn
const SHARES: Dictionary = {
	"europe_farmland": [0.40, 0.18, 0.17, 0.15, 0.10], "mountain_valley": [0.34, 0.28, 0.18, 0.10, 0.10], "desert_highway": [0.20, 0.22, 0.22, 0.32, 0.04],
	"urban_ruins": [0.50, 0.12, 0.18, 0.08, 0.12], "winter_steppe": [0.18, 0.36, 0.34, 0.06, 0.06]
}
## Share of the fields that are worked where the country is open rather than parcelled.
const WORKED: Dictionary = {"europe_farmland": 0.55, "mountain_valley": 0.12, "desert_highway": 0.04, "urban_ruins": 0.12, "winter_steppe": 0.6}

var yaw: float
var middle: Vector2
var image: Image # one byte for each 4 m: the crop, the way it was sown (8) and its shade (16 to 240)
var edges: Array = [] # field boundaries that have a hedge or a wall, each [from, to]

func _init(plan: Dictionary, field_chance: float) -> void:
	yaw = plan["yaw"]
	middle = -WorldMap.HQ_FROM_CENTRE
	var n := int(HALF_M * 2.0 / CELL_M)
	image = Image.create_empty(n, n, false, Image.FORMAT_R8)
	var world := SectorLayout.WORLD
	var rng := RandomNumberGenerator.new()
	rng.seed = plan["seed"]
	var m: float = plan["m"]
	var share: Array = SHARES[world.biome]
	var town: Vector2 = plan["town"]
	var reach: float = plan["reach"]
	var y := 0
	while y < n:
		var tall := int(m * rng.randf_range(0.65, 1.25) / CELL_M)
		var x := -rng.randi_range(0, 20)
		while x < n:
			var wide := int(m * rng.randf_range(0.6, 1.6) / CELL_M)
			var cell := Rect2i(x, y, wide, tall)
			x += wide
			var c := from_field(_corner(Vector2(cell.position) + Vector2(cell.size) * 0.5))
			if absf(c.x - middle.x) > SectorLayout.SIZE_M * 0.5 + m or absf(c.y) > SectorLayout.SIZE_M * 0.5 + m:
				continue
			var w := SectorLayout.ORIGIN + c
			var parcelled := world.enclosed(w.x, w.y)
			if c.distance_to(town) < reach: # behind the houses: gardens, paddocks and allotments
				_allotments(rng, cell)
				continue
			var crop := Crop.OPEN
			# Watered ground is worked even where the rest of the country is bare
			var chance := 0.94 if parcelled and field_chance > 0.2 else float(WORKED[world.biome])
			if field_chance <= 0.2 and (world.river_distance(w) < 420.0 or c.distance_to(town) < reach + 350.0):
				chance = 0.8
			if rng.randf() < chance:
				var roll := rng.randf()
				crop = Crop.PASTURE
				for k in range(share.size()):
					roll -= float(share[k])
					if roll <= 0.0:
						crop = (Crop.PASTURE + k) as Crop
						break
			_fill(cell, crop, rng)
			if parcelled and not SectorLayout.FRONT_AREA.grow(20.0).has_point(c):
				var a := Vector2(cell.position)
				for side in [a + Vector2(cell.size.x, 0.0), a + Vector2(0.0, cell.size.y)]:
					if rng.randf() < field_chance:
						edges.append([from_field(_corner(a)), from_field(_corner(side))])
		y += tall

func _corner(cell: Vector2) -> Vector2:
	return cell * CELL_M - Vector2.ONE * HALF_M

func _fill(cell: Rect2i, crop: int, rng: RandomNumberGenerator) -> void:
	image.fill_rect(cell, Color8(crop + 8 * (rng.randi() % 2) + 16 * rng.randi_range(0, 15), 0, 0))

func _allotments(rng: RandomNumberGenerator, cell: Rect2i) -> void:
	var bare: float = {"desert_highway": 0.6, "mountain_valley": 0.25}.get(SectorLayout.BIOME, 0.0)
	var y := cell.position.y
	while y < cell.end.y:
		var tall := mini(rng.randi_range(7, 14), cell.end.y - y)
		var x := cell.position.x
		while x < cell.end.x:
			var wide := mini(rng.randi_range(8, 20), cell.end.x - x)
			var roll := rng.randf()
			if rng.randf() < bare:
				roll = -1.0
			_fill(Rect2i(x, y, wide, tall), Crop.OPEN if roll < 0.0 else (Crop.GARDEN if roll < 0.45 else (Crop.PASTURE if roll < 0.65 else (Crop.PLOUGH if roll < 0.78 else (Crop.GREEN if roll < 0.9 else Crop.HAY)))), rng)
			x += wide
		y += tall

func to_field(p: Vector2) -> Vector2:
	var r := (p - middle).rotated(-yaw)
	return r + Vector2(sin(r.y / WAVE.x) * BEND.x, sin(r.x / WAVE.y) * BEND.y)

func from_field(q: Vector2) -> Vector2:
	var r := q
	for _i in range(5): # the bend is slight, so this closes in on the answer quickly
		r = q - Vector2(sin(r.y / WAVE.x) * BEND.x, sin(r.x / WAVE.y) * BEND.y)
	return r.rotated(yaw) + middle

## What lies at p: the crop, and its shade from 0 to 1.
func at(p: Vector2) -> Vector2:
	var c := ((to_field(p) + Vector2.ONE * HALF_M) / CELL_M).floor()
	if c.x < 0.0 or c.y < 0.0 or c.x >= image.get_width() or c.y >= image.get_height():
		return Vector2.ZERO
	var v := image.get_pixel(int(c.x), int(c.y)).r8
	return Vector2(v % 8, (v / 16) / 15.0)
