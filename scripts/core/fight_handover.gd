class_name FightHandover
extends RefCounted
## Carries a battle of the country war into a Firefight and its outcome back (D10). Every man in the
## fight is a man of the country: whoever dies there is dead here. The two levels keep one set of books.

const TERRAIN: Dictionary = {"mountain": "mountain", "hills": "hills", "coast": "coast", "marsh": "marsh", "forest": "forest"}
const MIDDLE := Vector2(0.0, -40.0) ## FightGround.middle
## What each kind of work is for a man on the ground.
const WORKS: Dictionary = {
	"trench": "trench", "trench_connector": "trench", "sap": "trench", "rifle_pit": "nest", "sandbag_wall": "sandbags",
	"rifle_pillbox": "nest", "mg_pillbox": "nest", "at_pillbox": "nest", "rifle_garrison": "nest", "mg_garrison": "nest", "dugout": "dugout"
}
const GUARD: String = "guard:" ## Townspeople under arms have no records of their own.

## Battles this side is in at a base: those that fall on it, or the one that goes out from it. Returns the
## base that is fought over, or null.
static func place_of(war: CountryWar, coord: Vector2i, faction: String) -> Variant:
	for b in war.battles.values():
		if b["to"] == coord and (b["faction"] == faction or war.town(coord).get("faction", "") == faction):
			return coord
		if b["from"] == coord and b["faction"] == faction:
			return b["to"]
	return null

static func attacks_on(war: CountryWar, to: Vector2i) -> Array:
	return war.battles.values().filter(func(b: Dictionary) -> bool: return b["to"] == to)

## What Firefight and the soldier's screen need to know, or {} when nobody is fighting there.
static func setup_for(war: CountryWar, to: Vector2i, faction: String) -> Dictionary:
	var attacks := attacks_on(war, to)
	if attacks.is_empty():
		return {}
	var holder: String = war.town(to)["faction"]
	var attacker: String = attacks[0]["faction"]
	var in_attack: Array = []
	for b in attacks:
		in_attack.append_array(_men_at(war, b["from"], attacker))
	var in_defence := _men_at(war, to, holder)
	for i in range(ceili(float(war.town(to)["guard"]))):
		in_defence.append(GUARD + str(i))
	if in_attack.is_empty() or in_defence.is_empty():
		return {}
	var open_ground := war.cover_of(to, attacks[0]["from"]) / (CountryWar.DEFENDER_COVER * float(CountryWar.TERRAIN_COVER.get(war.world.get_region(to)["terrain"], 1.0)))
	var side_of := func(f: String) -> String: return "west" if f == war.world.west_faction else "east"
	var setup := {
		"seed": absi(hash([war.world.config.get("seed", 0), to])) & 0xffffff, "terrain": TERRAIN.get(war.world.get_region(to)["terrain"], "plains"),
		"works": clampf(0.12 + 0.88 * (open_ground - 1.0) / CountryWar.COVER_MOST, 0.0, 1.0), "wreck": float(war.town(to).get("wreck", 0.0)),
		"attackers": side_of.call(attacker), "side": side_of.call(faction), "kit": "rifleman", "handover": {"to": to}, "name": war.world.get_region(to)["name"]
	}
	setup["lines"] = lines_of(war, to, attacks[0]["from"]) + sites_of(war, to, attacks[0]["from"])
	setup[side_of.call(attacker)] = in_attack
	setup[side_of.call(holder)] = in_defence
	return setup

## The finished works round a base, turned so that the attack comes from the south of the fight's ground
## and the base's middle is the middle of its village. Lengths are the same in both, in metres.
static func lines_of(war: CountryWar, to: Vector2i, from: Vector2i) -> Array:
	return _works(war, to, from, ["built", "upgrading"])

## What is still being built there, each piece with how far it has got. The garrison goes on with the one the
## base's crew was at.
static func sites_of(war: CountryWar, to: Vector2i, from: Vector2i) -> Array:
	var site: Dictionary = war.worksite(to)
	var out := _works(war, to, from, ["blueprint"])
	for w in out:
		var s: Dictionary = war.builder.structures[w["id"]]
		w["done"] = float(s["build_progress"])
		w["at_work"] = site.get("id", "") == w["id"] and not war.lacks_materials(to, s)
	return out

static func _works(war: CountryWar, to: Vector2i, from: Vector2i, states: Array) -> Array:
	var way := HexMath.to_world_2d(from, 1.0) - HexMath.to_world_2d(to, 1.0)
	var turn := Vector2(0.0, 1.0).angle() - way.angle()
	var out: Array = []
	for s in war.buildings(to, "", false):
		if not s["state"] in states or not WORKS.has(s["def_id"]):
			continue
		var at := Vector2(s["pos"].x, s["pos"].z)
		var ahead := Vector2(sin(s["yaw_rad"]), cos(s["yaw_rad"])) # the side it faces
		var a := at
		var b := at + ahead
		if BaseCatalog.is_linear(s["def_id"]):
			b = Vector2(s["end_pos"].x, s["end_pos"].z)
			if s["end_pos"] == Vector3.ZERO: # put down as one piece rather than drawn
				var half: float = (BaseCatalog.get_def(s["def_id"])["footprint_m"] as Vector2).y * 0.5
				a = at - ahead * half
				b = at + ahead * half
		out.append({"id": s["id"], "kind": WORKS[s["def_id"]], "a": a.rotated(turn) + MIDDLE, "b": b.rotated(turn) + MIDDLE, "shelled": float(s["hp"]) < float(s["max_hp"]) * CountryTrenches.CUT})
	return out

static func _men_at(war: CountryWar, coord: Vector2i, faction: String) -> Array:
	var out: Array = []
	for sq in war.squads_in(coord, faction):
		out.append_array(war._living(sq))
	return out

## Writes the outcome into the country. A result without a winner is a fight the player walked away
## from: its dead stay dead and the battle goes on without him.
static func conclude(war: CountryWar, to: Vector2i, result: Dictionary) -> void:
	var attacks := attacks_on(war, to)
	if attacks.is_empty():
		return
	var holder: String = war.town(to)["faction"]
	var attacker: String = attacks[0]["faction"]
	var by_side := {"west": war.world.west_faction, "east": war.world.east_faction}
	var where: String = war.world.get_region(to)["name"]
	for side in by_side:
		var faction: String = by_side[side]
		for id in result["lost"][side]:
			if String(id).begins_with(GUARD):
				war.town(to)["guard"] = maxf(0.0, float(war.town(to)["guard"]) - 1.0)
				continue
			war.deployment.record_casualty(id, "battle at %s" % where, war.clock_sec)
			war.world.manpower[faction] = maxf(0.0, float(war.world.manpower[faction]) - 1.0)
			war.world.morale[faction] = maxf(0.0, float(war.world.morale[faction]) - CountryWar.MORALE_PER_DEATH)
		# What was fired comes out of the stores it was drawn from
		var spent := int(result["fired"][side])
		if faction == attacker:
			for b in attacks:
				war._take_items(b["from"], "ammo_rifle", mini(war.items_in(b["from"], "ammo_rifle"), ceili(float(spent) / attacks.size())))
		else:
			war._take_items(to, "ammo_rifle", mini(war.items_in(to, "ammo_rifle"), spent))
	war.lend_hands(to, float(result.get("worked", 0.0)))
	war._men_dirty = true
	var won: String = result.get("winner", "")
	if won.is_empty():
		war.country_changed.emit()
		return
	if by_side[won] == attacker:
		_flee(war, to, holder)
		war._capture(to, attacks)
		return
	for b in attacks:
		war.battles.erase(war._battle_key(b["from"], to))
	war.report.emit(attacker, "The attack on %s has failed." % where, "critical", to)
	war.report.emit(holder, "%s has held." % where, "high", to)
	war.country_changed.emit()

## Defenders who are still on their feet get away to the nearest base of theirs next door, if there is one.
static func _flee(war: CountryWar, to: Vector2i, holder: String) -> void:
	var refuge: Variant = null
	for n in HexMath.neighbors(to):
		if war.town(n).get("faction", "") == holder and not war.town(n)["site"]:
			refuge = n
			break
	for sq in war.squads_in(to, holder).duplicate():
		if refuge != null:
			sq["hex_coord"] = refuge
			continue
		for id in war._living(sq).duplicate():
			war.deployment.record_casualty(id, "captured at %s" % war.world.get_region(to)["name"], war.clock_sec)
			war.world.manpower[holder] = maxf(0.0, float(war.world.manpower[holder]) - 1.0)
	war.town(to)["guard"] = 0.0
	war._men_dirty = true
