class_name Deployment
extends RefCounted
## What an army arrives with (docs/11). Nobody is issued squads: there is room on so many lorries, and
## whoever commands decides what goes on them. Both sides and every front go through the same sums, so the
## number of men anywhere follows from what was brought up, housed, fed and lost, never from a table.

const LOADS: Array[String] = ["men", "materials", "arms", "food"]
const SEATS: int = 16 # assumption: two benches of eight along the bed of a 2.5 ton lorry
## What a lorry of each kind of stores has on it, ten crates like any other lorry.
const CRATES: Dictionary = {
	"materials": {"construction": 10},
	"arms": {"small_arms": 6, "heavy": 2, "shells": 2},
	"food": {"rations": 7, "medical": 3}
}
const COLUMNS: Array[int] = [4, 6, 9] # assumption: transport Division can spare for the first trip
const USUAL: Dictionary = {"men": 1, "materials": 2, "arms": 2, "food": 1}

static func lorries(lift: Dictionary) -> int:
	var n := 0
	for kind in LOADS:
		n += int(lift.get(kind, 0))
	return n

## Takes lorries off, always from the kind with the most, until the rest fit into a shorter column.
static func fit(lift: Dictionary, column: int) -> void:
	while lorries(lift) > column:
		var most: String = LOADS[0]
		for kind in LOADS:
			if int(lift.get(kind, 0)) > int(lift.get(most, 0)):
				most = kind
		lift[most] = int(lift[most]) - 1

static func men(lift: Dictionary) -> int:
	return int(lift.get("men", 0)) * SEATS

static func stores(lift: Dictionary) -> Dictionary:
	var out := Stores.empty()
	for kind in CRATES:
		for what in CRATES[kind]:
			out[what] += int(CRATES[kind][what]) * int(lift.get(kind, 0))
	return out

## How a commander who is not the player loads his lorries and sorts his men: {"groups": sizes in the line,
## "hands": men who build and carry, "held": men kept back, "stock": crates}. A bold one brings more men and
## less to keep them with.
static func draw(rng: RandomNumberGenerator, temper: String) -> Dictionary:
	var room := rng.randi_range(COLUMNS[0], COLUMNS[2])
	var lift := {"men": 1 + int(rng.randf() < (0.8 if temper == "bold" else 0.45)), "materials": 1, "arms": 1, "food": 1}
	while lorries(lift) < room:
		var kind: String = ["materials", "arms", "food"][rng.randi() % 3]
		lift[kind] += 1
	var came := 0
	for _i in range(int(lift["men"])):
		came += rng.randi_range(SEATS / 2, SEATS) # not every seat is taken
	var hands := roundi(came * rng.randf_range(0.2, 0.5))
	var held := roundi((came - hands) * rng.randf_range(0.0, 0.3))
	return {"groups": split(rng, came - hands - held), "hands": hands, "held": held, "stock": stores(lift)}

## Cuts a body of men into groups wherever their commander likes, from one strong force to many small ones.
static func split(rng: RandomNumberGenerator, men_count: int) -> Array[int]:
	var out: Array[int] = []
	if men_count <= 0:
		return out
	var cuts: Array[int] = [0, men_count]
	for _i in range(rng.randi_range(0, int(sqrt(men_count)))):
		var cut := rng.randi_range(1, men_count)
		if not cuts.has(cut):
			cuts.append(cut)
	cuts.sort()
	for i in range(cuts.size() - 1):
		out.append(cuts[i + 1] - cuts[i])
	return out

## How many men a commander wants together before he sends them out as a group of their own.
static func next_group(rng: RandomNumberGenerator, strength: int) -> int:
	return maxi(1, roundi(strength * rng.randf_range(0.1, 0.45)))
