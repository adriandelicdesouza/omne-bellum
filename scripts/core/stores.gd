class_name Stores
extends RefCounted
## The kinds of crate that move through the supply chain (D11, docs/04). A stock is a plain
## dictionary of kind to whole crates, the same shape in a depot, a convoy or a factory yard.

const KINDS: Array[String] = ["small_arms", "heavy", "shells", "medical", "construction", "fuel", "rations"]
const LABELS: Dictionary = {
	"small_arms": "Ammunition", "heavy": "Heavy weapons", "shells": "Shells", "medical": "Medical",
	"construction": "Building materials", "fuel": "Fuel", "rations": "Rations"
}
const SHELLS_PER_CRATE: int = 2 # 105 mm rounds were shipped two to a crate

# assumption: opening stocks, set so that a sector left alone runs short within a day or two
const START_REAR: Dictionary = {"small_arms": 60, "heavy": 8, "shells": 12, "medical": 16, "construction": 40, "fuel": 20, "rations": 30}
const START_FORWARD: Dictionary = {"small_arms": 12, "heavy": 2, "shells": 0, "medical": 6, "construction": 14, "fuel": 6, "rations": 10}
const START_PIT_SHELLS: int = 18

static func empty() -> Dictionary:
	var out: Dictionary = {}
	for kind in KINDS:
		out[kind] = 0
	return out

## A complete stock from a partial or older record (D20).
static func from(record: Dictionary) -> Dictionary:
	var out := empty()
	for kind in KINDS:
		out[kind] = maxi(0, int(record.get(kind, 0)))
	return out

static func total(stock: Dictionary) -> int:
	var n := 0
	for kind in stock:
		n += int(stock[kind])
	return n

static func add(stock: Dictionary, more: Dictionary) -> void:
	for kind in more:
		stock[kind] = int(stock.get(kind, 0)) + int(more[kind])

## Moves up to `limit` crates of one kind and returns how many moved.
static func move(from_stock: Dictionary, to_stock: Dictionary, kind: String, limit: int) -> int:
	var n := clampi(limit, 0, int(from_stock.get(kind, 0)))
	from_stock[kind] = int(from_stock.get(kind, 0)) - n
	to_stock[kind] = int(to_stock.get(kind, 0)) + n
	return n

## Picks a mixed load crate by crate: whatever is below its minimum first, then whatever is furthest
## from its maximum. `policy` maps kind to Vector2i(min, max).
static func plan_load(have: Dictionary, policy: Dictionary, available: Dictionary, room: int) -> Dictionary:
	var load: Dictionary = {}
	var level := have.duplicate()
	var left := available.duplicate()
	for _i in range(room):
		var best := ""
		var best_score := INF
		for kind in KINDS:
			var limits: Vector2i = policy.get(kind, Vector2i.ZERO)
			var n := int(level.get(kind, 0))
			if n >= limits.y or int(left.get(kind, 0)) <= 0:
				continue
			var score := float(n) / limits.y + (0.0 if n < limits.x else 10.0)
			if score < best_score:
				best_score = score
				best = kind
		if best.is_empty():
			break
		load[best] = int(load.get(best, 0)) + 1
		level[best] = int(level.get(best, 0)) + 1
		left[best] = int(left[best]) - 1
	return load

static func describe(stock: Dictionary) -> String:
	var parts: PackedStringArray = []
	for kind in KINDS:
		if int(stock.get(kind, 0)) > 0:
			parts.append("%d %s" % [int(stock[kind]), String(LABELS[kind]).to_lower()])
	return ", ".join(parts) if not parts.is_empty() else "nothing"
