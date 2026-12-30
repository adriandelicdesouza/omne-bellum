class_name WarWindow
extends PanelContainer
## A dark window that opens beside the building or ground you click, as in Foxhole: tiles with a picture
## and a count, a yellow bar for how far something is. It shows records and passes on orders.

signal close_wanted()
signal tech_wanted()
signal place_wanted(coord: Vector2i, def_id: String) ## the player picked something to put on the ground

const INK := Color("e9e7df")
const DIM := Color("adaba1")
const GOLD := Color("eac56c")
const BAD := Color("f0806a")
const PANEL := Color("161716f0")
const KEY := Color("262725")
const KEY_HOVER := Color("3b3d38")
const HEAD_OURS := Color("22405f")
const HEAD_THEIRS := Color("6b2f26")
const TILE: float = 52.0
const REASONS: Dictionary = {
	"town_hall": "The heart of the town", "fob": "Holds this ground", "refinery": "Turns what is gathered into materials",
	"factory": "Makes rifles, ammunition and kit", "vehicle_garage": "Builds trucks, tanks and guns", "resource_mine": "Gathers from a field three times as fast",
	"barracks": "Trains twenty men at a time instead of ten", "field_hospital": "With bandages, saves two in five wounded", "watchtower": "Sees one hexagon further", "storage_depot": "Lets this base keep far more, and trucks here haul half as much again", "trench": "Hides men from fire that comes across it, not along it. Lead it to the base, and give it bends against shells. Every shape, and saps, pits and dugouts, are in the strip below",
	"trench_connector": "Leads up to the others under cover. Quick to dig, with room for few", "sap": "Dug towards the enemy. The closer a joined one gets, the fewer men are lost attacking that way",
	"rifle_pit": "A hole for three men", "dugout": "Ten men sit out shelling in it, when it opens into a trench", "sandbag_wall": "Quick cover. Draw it from point to point",
	"barbed_wire": "Slows men down under fire. Draw it from point to point", "tank_traps": "Stops tanks. Draw it from point to point",
	"minefield": "Hurts whatever crosses it", "rifle_pillbox": "A small post for a rifle. A trench to the base gives it two men of its own", "mg_pillbox": "A small post for a machine gun",
	"at_pillbox": "A small post against tanks", "rifle_garrison": "A bunker for riflemen", "mg_garrison": "A bunker for a machine gun",
	"at_garrison": "A bunker for an anti-tank gun", "howitzer_garrison": "Shells whoever attacks, within 120 degrees of where it faces. R turns it", "observation_bunker": "A bunker to watch from",
	"bunker_square": "Joins bunkers together", "bunker_corner": "Turns a bunker line",
}

var war: CountryWar
var faction: String
var icons: ModelIcons
var coord: Vector2i
var structure_id: String = ""
var page: String = "Stores" ## Which part of a base the window shows.

var put: Variant = null ## Where the player has dragged the window, or nothing while it stays beside its place.

const PAGE_TALL: float = 640.0
const ROW_TALL: float = 38.0
const ROWS: int = 6 ## A longer list scrolls.

var _hint: Label ## Says at once what the pointer is on.
var _hint_rest: String = ""
var _hover: Button
var _box: VBoxContainer
var _live: Array[Callable] = [] ## Run a few times a second to keep numbers and bars right.
var _sig: String = ""
var _asked: Dictionary = {} ## What all bases are short of.
var _said: Label
var _tabbed: bool = false


func setup(p_war: CountryWar, p_faction: String, p_icons: ModelIcons) -> void:
	war = p_war
	faction = p_faction
	icons = p_icons
	custom_minimum_size.x = 361.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", _flat(PANEL, 12.0))
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 6)
	add_child(_box)
	visible = false


func open(p_coord: Vector2i, p_structure: String = "") -> void:
	coord = p_coord
	structure_id = p_structure
	put = null
	visible = true
	_sig = ""
	refresh()


## How tall the window may get by turning its pages.
func reserve() -> float:
	return PAGE_TALL if _tabbed else 0.0


## Rebuilds only when something came or went; otherwise the numbers are brought up to date.
func refresh() -> void:
	if not visible or war == null:
		return
	var now: String = _signature()
	if now != _sig and not ((Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)) and not _sig.is_empty()):
		_sig = now
		_rebuild()
	_asked = war.all_asked_for(faction)
	for f in _live:
		f.call()


func _signature() -> String:
	var t: Dictionary = war.town(coord)
	var parts: Array = [page, war.tech[faction].known.size(), coord, structure_id, t.get("faction", ""), t.get("site", false), t.get("decaying", false), FightHandover.place_of(war, coord, faction)]
	if t.get("faction", "") == faction:
		for s in war.buildings(coord, "", false):
			parts.append("%s%s%s" % [s["id"], s["state"], s["tier"]])
		var sp: Stockpile = war.stock(coord)
		parts.append(war.town(coord).get("keep", {}).is_empty())
		parts.append(war.objective_at(faction, coord))
		parts.append_array([sp.materials.keys(), sp.crates.keys(), sp.raw.keys(), sp.unboxed.keys()])
	else:
		var known: Dictionary = war.world.get_intel_for(faction, coord)
		parts.append_array([known["spotted"], known["owner"], war.can_claim(faction, coord)["ok"], war.objective_at(faction, coord)])
		for n in HexMath.neighbors(coord):
			if war.town(n).get("faction", "") == faction:
				parts.append(n)
	return str(parts)


func _rebuild() -> void:
	for child in _box.get_children():
		_box.remove_child(child)
		child.queue_free()
	_live.clear()
	_said = null
	_hint = null
	_hover = null
	_tabbed = false
	var t: Dictionary = war.town(coord)
	var reg: Dictionary = war.world.get_region(coord)
	var s: Dictionary = war.builder.structures.get(structure_id, {})
	if t.get("faction", "") != faction:
		_head(reg["name"], _ground_words(reg))
		_foreign(reg)
	elif t["site"]:
		_head(reg["name"], "Ruined base" if t.get("ruin", false) else "New base")
		if t.get("ruin", false):
			_box.add_child(_wrapped("The base fell when it was taken. Until it stands again nobody holds this ground, and nothing else can be built or kept here.", 13, DIM))
		_site(war.core_of(coord))
	elif s.is_empty() or s["def_id"] in ["town_hall", "fob"]:
		_head(reg["name"], _ground_words(reg))
		_base()
	else:
		var def: Dictionary = BaseCatalog.get_def(s["def_id"])
		_head(def["name"], "%s. %s." % [reg["name"], REASONS.get(s["def_id"], "")])
		if s["state"] != "built":
			_site(s)
		else:
			match String(s["def_id"]):
				"factory": _orders(CountryWar.FACTORY_ITEMS)
				"vehicle_garage": _orders(CountryWar.GARAGE_ITEMS)
				"refinery": _refining(s)
				_:
					if CountryWar.DEFENCE_WORTH.has(s["def_id"]):
						_strength(s)
						_line(_reached.bind(s))
	if war.can_take_back(faction, coord, structure_id):
		var id: String = structure_id
		_box.add_child(_button("Drop this plan" if s["state"] == "blueprint" else "Fill it in", func() -> void:
			war.take_back(faction, coord, [id])
			close_wanted.emit()))
	_into_battle()
	_said = _text("", 13, BAD)
	_said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_said.visible = false
	_box.add_child(_said)
	reset_size()


## Down to the level of a single soldier, in a battle of ours that is going on here.
func _into_battle() -> void:
	var place: Variant = FightHandover.place_of(war, coord, faction)
	if place == null:
		return
	var b: Button = _button("Fight as a soldier at %s" % war.world.get_region(place)["name"], func() -> void:
		var setup: Dictionary = FightHandover.setup_for(war, place, faction)
		if setup.is_empty():
			_try({"ok": false, "reason": "There is nobody left to fight there."})
			return
		FightScreen.next = setup
		get_tree().change_scene_to_file.call_deferred(FightScreen.SCENE))
	b.add_theme_color_override("font_color", GOLD)
	_box.add_child(b)


func _ground_words(reg: Dictionary) -> String:
	var words: Array[String] = [String(reg["terrain"]).capitalize()]
	if reg["is_victory_town"]:
		words.append("victory town")
	for f in reg["resource_fields"]:
		var kind: String = String(ItemCatalog.get_item(f["type"]).get("name", String(f["type"]).capitalize())).to_lower()
		if not words.has(kind):
			words.append(kind)
	return ", ".join(words)


# ------------------------------------------------------------------ what a window holds

func _foreign(reg: Dictionary) -> void:
	var known: Dictionary = war.world.get_intel_for(faction, coord)
	if known["spotted"] and known["owner"] == war.enemy_of(faction):
		_line(func() -> String:
			var k: Dictionary = war.world.get_intel_for(faction, coord)
			var old: int = int((war.world.sim_time_sec - float(k["reported_at_sec"])) / 60.0)
			return "Enemy base, %s%s." % ["about %d men" % int(k["force_estimate"]) if int(k["force_estimate"]) > 0 else "no soldiers seen", "" if old < 2 else ", seen %d minutes ago" % old])
		var near: int = 0
		for n in HexMath.neighbors(coord):
			if war.town(n).get("faction", "") != faction or war.town(n)["site"]:
				continue
			near += 1
		if near > 0:
			_mark("Take this town", "Leave this town alone")
			_line(func() -> String:
				var men: int = 0
				var fighting: bool = false
				for n in HexMath.neighbors(coord):
					if war.town(n).get("faction", "") == faction:
						men += war.men_in(n, faction)
						fighting = fighting or war.attack_from(n).get("to", n) == coord
				if fighting:
					return "Our men are attacking."
				if war.objective_at(faction, coord).is_empty():
					return "We have %d men next to it. It would take about %d." % [men, war.men_needed(faction, coord)]
				return "Men and ammunition are gathering: %d of about %d men next to it. They go in when it can be done." % [men, war.men_needed(faction, coord)])
		if near == 0:
			_box.add_child(_text("You have no base next to it.", 14, DIM))
		return
	if reg["is_water"]:
		_box.add_child(_text("Open water.", 14, DIM))
		return
	var check: Dictionary = war.can_claim(faction, coord)
	_box.add_child(_text("Nobody holds this ground." if check["ok"] or not known["spotted"] else check["reason"], 14))
	if check["ok"]:
		_box.add_child(_button("Build a base here: %s" % _cost_words(BaseCatalog.upgrade_cost("fob", 1)), func() -> void: _try(war.claim(faction, coord))))
		_box.add_child(_text("Trucks bring the materials from your other bases.", 13, DIM))
	elif not known["spotted"]:
		_box.add_child(_text("No word from there. " + String(check["reason"]), 13, DIM))


func _base() -> void:
	_line(func() -> String:
		var men: int = war.men_in(coord, faction)
		var coming: int = war.men_coming(coord, faction)
		var words: String = "%s%s" % ["%d soldiers" % men if men > 0 else "No soldiers", ", %d coming" % coming if coming > 0 else ""]
		if war.town(coord).get("hungry", false):
			words += ", with nothing to eat"
		return words + ".")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	_box.add_child(row)
	_mark("Hold at all costs", "Hold like any other", row)
	if coord == war.home_of(faction):
		row.add_child(_button("Technology", func() -> void: tech_wanted.emit()))
	for b in row.get_children():
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_line(func() -> String:
		var all: int = war.trucks_total(faction)
		return "%d of your %d trucks are free" % [war.trucks_free(faction), all], DIM)
	_strength(war.core_of(coord))
	_upkeep()
	_tabbed = true
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 5)
	for words in ["Stores", "Build", "Defences"]:
		var name_of_page: String = words
		var b: Button = _button(words, func() -> void: page = name_of_page)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if page == words:
			b.add_theme_color_override("font_color", GOLD)
		tabs.add_child(b)
	_box.add_child(tabs)
	match page:
		"Build": _catalogue(CountryWar.BUILDABLE)
		"Defences":
			_line(_trenches)
			_catalogue(CountryWar.DEFENCE_WORTH.keys().filter(func(id: String) -> bool: return id == "trench" or not CountryTrenches.DUG.has(id)))
		_: _keeps()


## What the trenches of this base do for it.
func _trenches() -> String:
	var here: Array[Dictionary] = war.buildings(coord)
	var lines: Array = here.filter(CountryTrenches.is_trench)
	if lines.is_empty():
		return "No trenches yet. Digging takes no materials, only time."
	var net: Dictionary = CountryTrenches.joined(here)
	var cut: int = lines.filter(func(s: Dictionary) -> bool: return not CountryTrenches.is_open(s)).size()
	var words: String = "Trenches with room for %d men. %s joined to the base" % [CountryTrenches.room(here), "All" if lines.all(func(s: Dictionary) -> bool: return net.has(s["id"])) else "%d of %d pieces" % [lines.filter(func(s: Dictionary) -> bool: return net.has(s["id"])).size(), lines.size()]]
	var posts: int = CountryTrenches.posts_joined(here)
	if posts > 0:
		words += ", with %d outpost%s" % [posts, "" if posts == 1 else "s"]
	return words + (". Shells have cut %d." % cut if cut > 0 else ".")


## Whether a trench or post can be reached from the base.
func _reached(s: Dictionary) -> String:
	if CountryTrenches.is_trench(s):
		if not CountryTrenches.is_open(s):
			return "Shells have caved it in. The men dig it out again when nothing else is being built."
		return "Room for %d men. %s" % [CountryTrenches.room([s]), "Joined to the base." if CountryTrenches.joined(war.buildings(coord)).has(s["id"]) else "Not joined to the base, so men reach it over open ground."]
	if CountryTrenches.POSTS.has(s["def_id"]):
		return "An outpost: a trench joins it to the base, and it has two men of its own." if CountryTrenches.joined(war.buildings(coord)).has(s["id"]) else "No trench leads here from the base."
	return ""


## How strong something is, and the button that makes it stronger.
func _strength(s: Dictionary) -> void:
	if s.is_empty():
		return
	var core: bool = s["def_id"] in ["town_hall", "fob"]
	var id: String = s["id"]
	var tier: int = int(s["tier"])
	_line(func() -> String:
		var words: String = "Tier %d of %d, %s" % [tier, int(BaseCatalog.get_def(s["def_id"])["max_tier"]), ["", "timber and earth", "braced", "concrete"][clampi(tier, 1, 3)]]
		if core:
			words += ", %s garrison" % ["no", "small", "large"][war.garrison_level(coord)]
		if float(s["dry_sec"]) > 0.0:
			words += ", drying for %d more minutes" % ceili(float(s["dry_sec"]) / 60.0)
		return words + ".")
	if s["state"] == "upgrading":
		_site(s)
		return
	if tier >= int(BaseCatalog.get_def(s["def_id"])["max_tier"]):
		return
	var b: Button = _button("Raise to tier %d: %s" % [tier + 1, _cost_words(BaseCatalog.upgrade_cost(s["def_id"], tier + 1))], func() -> void: _try(war.upgrade(faction, coord, id)))
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size.x = 330.0
	_live.append(func() -> void:
		var check: Dictionary = war.can_upgrade(faction, coord, id)
		b.modulate = Color.WHITE if check["ok"] else Color(1.0, 1.0, 1.0, 0.45)
		b.tooltip_text = check["reason"])
	_box.add_child(b)


## What stands outside the towns wears away without maintenance supplies.
func _upkeep() -> void:
	if war.upkept_in(coord).is_empty():
		return
	_line(func() -> String:
		var using: int = war.upkept_in(coord).size() * CountryWar.UPKEEP_AN_HOUR
		var left: int = war.items_in(coord, "garrison_supplies")
		var wait: float = war.hours_to_decay(coord)
		if left > 0:
			return "Maintenance supplies for %d hours." % int(float(left) / float(maxi(1, using)))
		if wait > 0.0 or not war.town(coord).get("decaying", false):
			return "No maintenance supplies. What stands here starts to fall apart%s." % (" in %d hours" % ceili(wait) if wait > 0.0 else " after a day or so")
		return "No maintenance supplies: this base is falling apart.", DIM)


## What the base has and what it should keep. Trucks bring what is missing; the rations kept decide how
## many soldiers can live here. The staff sets every number the player has not.
func _keeps() -> void:
	_line(func() -> String:
		var crates: int = int(war.keep_of(coord).get("rations", 0))
		return "%d crates of rations feed %d men for a day. %s" % [crates, war.room_for(coord, crates), "That is how many will come, if there are kits and rifles." if war.town(coord)["keep"].has("rations") else "The staff decides how many are needed."])
	var grid: GridContainer = _grid()
	for good in CountryWar.FACTORY_ITEMS + CountryWar.KEEP_MATERIALS:
		var id: String = good
		if not war.tech[faction].can_make(id):
			continue
		var loose: bool = CountryWar.KEEP_MATERIALS.has(id)
		var tile: Dictionary = _tile(grid, id, "", func(right: bool) -> void:
			var each: int = (100 if loose else 1) * (5 if Input.is_key_pressed(KEY_SHIFT) else 1)
			_try(war.set_keep(faction, coord, id, maxi(0, int(war.keep_of(coord).get(id, 0)) + (-each if right else each)))))
		_live.append(func() -> void:
			var sp: Stockpile = war.stock(coord)
			var has: int = sp.get_material(id) if loose else sp.get_crates(id)
			var keep: int = int(war.keep_of(coord).get(id, 0))
			var set_here: bool = war.town(coord)["keep"].has(id)
			tile["count"].text = "%s/%s" % [_short(has), _short(keep)] if keep > 0 or set_here else (_short(has) if has > 0 else "")
			tile["count"].add_theme_color_override("font_color", GOLD if set_here else INK)
			tile["bar"].value = minf(1.0, float(has) / float(keep)) if keep > 0 else 0.0
			tile["button"].tooltip_text = "%s\n%d %s here, %d to be kept (%s)" % [_name_of(id), has, "" if loose else "crates", keep, "set by you" if set_here else "set by the staff"])
	_add_hint("Click to keep more, right click for less, with Shift by five.")
	if not war.town(coord)["keep"].is_empty():
		_box.add_child(_button("Leave it all to the staff", func() -> void:
			for id in war.town(coord)["keep"].keys():
				war.set_keep(faction, coord, id, -1)))
	if not war.stock(coord).raw.is_empty():
		_title("Waiting to be refined")
		_raw()


func _raw() -> void:
	var sp: Stockpile = war.stock(coord)
	var grid: GridContainer = _grid()
	for res in sp.raw.keys():
		var id: String = res
		var tile: Dictionary = _tile(grid, id, _name_of(id))
		_live.append(func() -> void: tile["count"].text = _short(sp.get_raw(id)))


## Things to build. Picking one closes the window and hands it to the pointer to be put down.
func _catalogue(ids: Array) -> void:
	var known: Array = ids.filter(func(id: String) -> bool: return war.knows_how(faction, id))
	var grid: GridContainer = _grid()
	grid.columns = 2
	if known.size() > ROWS * 2:
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.custom_minimum_size.y = ROWS * (ROW_TALL + 5.0) - 5.0
		_box.add_child(scroll)
		grid.reparent(scroll, false)
	for def_id in known:
		var id: String = def_id
		var price: Dictionary = BaseCatalog.upgrade_cost(id, 1)
		price.erase("shovel_work")
		var cost: String = _cost_words(price)
		var tile: Dictionary = _tile(grid, id, "%s\n%s\n%s" % [BaseCatalog.get_def(id)["name"], REASONS.get(id, ""), cost if not cost.is_empty() else "Only digging"], func(right: bool) -> void:
			var check: Dictionary = war.can_build(faction, coord, id)
			if not check["ok"]:
				_try(check)
			elif not right:
				place_wanted.emit(coord, id))
		_name_tile(tile, "Trenches" if id == "trench" else String(BaseCatalog.get_def(id)["name"]), TechWindow.short_cost(price) if not price.is_empty() else "only digging", 162.0 if known.size() > ROWS * 2 else 166.0)
		var tip: String = tile["button"].tooltip_text
		_live.append(func() -> void:
			var here: int = war.buildings(coord, id, false).size() if id != "trench" else war.buildings(coord, "", false).filter(func(s: Dictionary) -> bool: return CountryTrenches.DUG.has(s["def_id"])).size()
			var check: Dictionary = war.can_build(faction, coord, id)
			tile["button"].modulate = Color.WHITE if check["ok"] else Color(1.0, 1.0, 1.0, 0.35)
			tile["button"].tooltip_text = tip if check["ok"] else "%s\n%s" % [tip, check["reason"]]
			tile["count"].text = str(here) if here > 0 else "")
	if known.size() < ids.size():
		_box.add_child(_button("%d more to develop" % (ids.size() - known.size()), func() -> void: tech_wanted.emit()))
	_add_hint("Click one, then click the ground. Right click brings you back here.")


## Turns a tile into a wide one that says what it is and what it costs.
func _name_tile(tile: Dictionary, words: String, cost: String, wide: float) -> void:
	var b: Button = tile["button"]
	b.custom_minimum_size = Vector2(wide, ROW_TALL)
	var pic: Control = b.get_child(0)
	pic.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	pic.offset_left = 2.0
	pic.offset_right = 40.0
	pic.offset_top = 2.0
	pic.offset_bottom = -2.0
	var title: Label = _text(words, 13)
	title.position = Vector2(44.0, 1.0)
	title.size.x = 114.0
	title.clip_text = true
	b.add_child(title)
	var under: Label = _text(cost, 11, DIM)
	under.position = Vector2(44.0, 18.0)
	b.add_child(under)


## The line under the tiles. It says how to use them, and what the pointer is on as soon as it is on it.
func _add_hint(words: String) -> void:
	_hint_rest = words
	_hint = _wrapped(words, 13, DIM)
	_hint.custom_minimum_size.y = 52.0
	_hint.max_lines_visible = 3
	_live.append(func() -> void: _hint.text = _hint_rest if not is_instance_valid(_hover) else _hover.tooltip_text.replace(".\n", ". ").replace("\n", ". "))
	_box.add_child(_hint)


func _mark(on_words: String, off_words: String, into: Control = _box) -> void:
	var on: bool = not war.objective_at(faction, coord).is_empty()
	into.add_child(_button(off_words if on else on_words, func() -> void: _try(war.set_objective(faction, coord, not on))))


func _stores() -> void:
	var sp: Stockpile = war.stock(coord)
	var grid: GridContainer = _grid()
	var some: bool = false
	for mat in sp.materials.keys() + sp.raw.keys():
		var id: String = mat
		var raw: bool = sp.raw.has(id)
		var tile: Dictionary = _tile(grid, id, _name_of(id))
		_live.append(func() -> void: tile["count"].text = _short(sp.get_raw(id) if raw else sp.get_material(id)))
		some = true
	for item in CountryWar.FACTORY_ITEMS:
		if not sp.crates.has(item) and not sp.unboxed.has(item):
			continue
		var id: String = item
		var tile: Dictionary = _tile(grid, id, _name_of(id))
		_live.append(func() -> void: tile["count"].text = _short(war.items_in(coord, id)))
		some = true
	if not some:
		_box.add_child(_text("Empty", 14, DIM))


func _orders(items: Array[String]) -> void:
	_box.add_child(_wrapped("Click to order one more, right click for one less, with Ctrl five. Shift click keeps it coming. Red is what your bases are short of.%s" % (" Three or more of the same at once are cheaper each." if war.knows(faction, "mass") else ""), 13, DIM))
	var grid: GridContainer = _grid()
	for item in items:
		var id: String = item
		if not war.tech[faction].can_make(id):
			continue
		var car: bool = ItemCatalog.has_vehicle(id)
		var what: Dictionary = ItemCatalog.get_vehicle(id) if car else ItemCatalog.get_item(id)
		var tip: String = "%s\n%s, %d seconds" % [_name_of(id) if car else "%s, crate of %d" % [_name_of(id), ItemCatalog.crate_size(id)], _cost_words(what["craft_cost"]), int(what["craft_sec"])]
		var tile: Dictionary = _tile(grid, id, tip, func(right: bool) -> void:
			if right:
				war.reduce_order(faction, coord, id)
			else:
				_try(war.order(faction, coord, id, 5 if Input.is_key_pressed(KEY_CTRL) else 1, Input.is_key_pressed(KEY_SHIFT))))
		_live.append(func() -> void:
			var left: int = 0
			var again: bool = false
			for o in war.town(coord)["orders"]:
				if o["item"] == id:
					left = int(o["count"]) - int(o["done"])
					again = o["repeat"]
			var part: float = _part_done(id, car)
			var words: String = str(left + (1 if part > 0.0 else 0)) if left > 0 or part > 0.0 else ""
			tile["count"].text = words + ("+" if again else "")
			if not car:
				var asked: int = int(_asked.get(id, 0))
				tile["button"].tooltip_text = tip + ("\nYour bases still ask for %d crates" % asked if asked > 0 else "\nNobody is short of it")
				tile["count"].add_theme_color_override("font_color", BAD.lightened(0.25) if asked > 0 and left == 0 else INK)
				if words.is_empty() and asked > 0:
					tile["count"].text = "-%d" % asked
			tile["bar"].value = part)
	_title("In the stores")
	_stores()


## How far the one being made right now is, 0 when none is.
func _part_done(id: String, car: bool) -> float:
	for s in war.buildings(coord, "vehicle_garage" if car else "factory"):
		var queue: Array = []
		if car:
			queue = war.economy.garages[s["id"]]["vehicle_queue"]
		else:
			queue = war.economy.factories[s["id"]]["queues_by_line"].get(ItemCatalog.get_item(id)["factory_line"], [])
		if not queue.is_empty() and queue[0]["vehicle_id" if car else "item_id"] == id:
			return maxf(0.02, float(queue[0]["progress_sec"]) / float(queue[0]["total_sec"]))
	return 0.0


func _refining(s: Dictionary) -> void:
	_line(func() -> String:
		var words: Array[String] = []
		for o in war.economy.refineries[s["id"]]["queues"]:
			words.append("%s into %s" % [_name_of(o["input_id"]).to_lower(), _name_of(o["output_id"]).to_lower()])
		return "Turning %s." % " and ".join(words) if not words.is_empty() else "Waiting for something to refine.")
	_title("In the stores")
	_stores()


func _site(s: Dictionary) -> void:
	var bar: ProgressBar = _bar(_box)
	bar.custom_minimum_size.y = 8.0
	_live.append(func() -> void: bar.value = float(s["build_progress"]))
	_line(func() -> String:
		var cost: Dictionary = BaseCatalog.upgrade_cost(s["def_id"], int(s["target_tier"]))
		var words: Array[String] = []
		for mat in cost:
			if mat == "shovel_work":
				continue
			var got: int = int(s["materials_spent"].get(mat, 0)) + war.stock(coord).get_material(mat)
			words.append("%d of %d %s" % [mini(got, int(cost[mat])), int(cost[mat]), _name_of(mat).to_lower()])
		return "Delivered: %s" % ", ".join(words) if not words.is_empty() else "Being dug, %d%% done." % int(float(s["build_progress"]) * 100.0))


# ------------------------------------------------------------------ parts

func _try(result: Dictionary) -> void:
	if result["ok"] or _said == null:
		return
	_said.text = result["reason"]
	_said.visible = true
	get_tree().create_timer(4.0).timeout.connect(func() -> void:
		if is_instance_valid(_said):
			_said.visible = false)


func _head(title: String, under: String) -> void:
	var row := HBoxContainer.new()
	var name_label := _text(title.to_upper(), 19)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var shut: Button = _button("×", func() -> void: close_wanted.emit())
	shut.custom_minimum_size = Vector2(28, 28)
	row.add_child(shut)
	var strip := PanelContainer.new()
	var theirs: bool = war.town(coord).get("faction", "") != faction and war.world.get_intel_for(faction, coord)["owner"] == war.enemy_of(faction)
	var paint: StyleBoxFlat = _flat(HEAD_THEIRS if theirs else HEAD_OURS, 6.0)
	paint.expand_margin_left = 12.0
	paint.expand_margin_right = 12.0
	paint.expand_margin_top = 12.0
	paint.content_margin_left = 0.0
	paint.content_margin_right = 0.0
	paint.content_margin_top = 0.0
	strip.add_theme_stylebox_override("panel", paint)
	strip.add_child(row)
	strip.mouse_default_cursor_shape = Control.CURSOR_MOVE
	strip.gui_input.connect(func(e: InputEvent) -> void: # the head is what the window is dragged by
		if e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT:
			put = position + e.relative
			position = put)
	_box.add_child(strip)
	var sub := _text(under, 13, DIM)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size.x = 330.0
	_box.add_child(sub)


func _wrapped(words: String, points: int, color: Color) -> Label:
	var l: Label = _text(words, points, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 330.0
	return l


func _title(words: String) -> void:
	_box.add_child(_text(words, 13, GOLD))


func _line(words: Callable, color: Color = INK) -> void:
	var l := _text("", 14, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 330.0
	_live.append(func() -> void: l.text = words.call())
	_box.add_child(l)


func _grid() -> GridContainer:
	var g := GridContainer.new()
	g.columns = 6
	g.add_theme_constant_override("h_separation", 5)
	g.add_theme_constant_override("v_separation", 5)
	_box.add_child(g)
	return g


func _tile(grid: GridContainer, id: String, tip: String, pressed: Callable = Callable()) -> Dictionary:
	var b := Button.new()
	b.custom_minimum_size = Vector2(TILE, TILE)
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("normal", _flat(KEY, 0.0))
	b.add_theme_stylebox_override("hover", _flat(KEY_HOVER if pressed.is_valid() else KEY, 0.0))
	b.add_theme_stylebox_override("pressed", _flat(Color(0.1, 0.1, 0.1, 0.95), 0.0))
	if pressed.is_valid():
		b.button_mask = MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT
		b.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
				get_viewport().set_input_as_handled() # what is pressed here ends here, even if the window goes away
				pressed.call(e.button_index == MOUSE_BUTTON_RIGHT)
				refresh())
	b.mouse_entered.connect(func() -> void:
		_hover = b
		refresh())
	b.mouse_exited.connect(func() -> void:
		if _hover == b:
			_hover = null
			refresh())
	var pic := TextureRect.new()
	pic.texture = icons.of(id)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(pic)
	pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 3)
	var count := _text("", 14)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	count.add_theme_constant_override("outline_size", 5)
	count.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.8))
	b.add_child(count)
	count.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
	var bar: ProgressBar = _bar(b)
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -4.0
	grid.add_child(b)
	return {"button": b, "count": count, "bar": bar}


func _bar(parent: Control) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.max_value = 1.0
	bar.step = 0.0
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", _flat(Color(0.0, 0.0, 0.0, 0.35), 0.0))
	bar.add_theme_stylebox_override("fill", _flat(GOLD, 0.0))
	parent.add_child(bar)
	return bar


func _button(words: String, pressed: Callable) -> Button:
	var b := Button.new()
	b.text = words
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_color_override("font_color", INK)
	b.add_theme_stylebox_override("normal", _flat(KEY, 7.0))
	b.add_theme_stylebox_override("hover", _flat(KEY_HOVER, 7.0))
	b.add_theme_stylebox_override("pressed", _flat(Color(0.12, 0.12, 0.12, 0.95), 7.0))
	b.add_theme_stylebox_override("disabled", _flat(Color(0.13, 0.13, 0.13, 0.6), 7.0))
	b.pressed.connect(func() -> void:
		if is_inside_tree():
			get_viewport().set_input_as_handled()
		pressed.call()
		refresh())
	return b


## The letters of the whole game: a narrow face that every Windows has, or whatever the system offers instead.
static func dress() -> void:
	if ThemeDB.fallback_font is SystemFont:
		return
	var face := SystemFont.new()
	face.font_names = PackedStringArray(["Bahnschrift", "DIN Alternate", "Noto Sans", "sans-serif"])
	face.font_stretch = 87
	face.allow_system_fallback = true
	ThemeDB.fallback_font = face
	ThemeDB.get_default_theme().default_font = face


static func _text(words: String, points: int = 14, color: Color = INK) -> Label:
	var l := Label.new()
	l.text = words
	l.add_theme_font_size_override("font_size", points)
	l.add_theme_color_override("font_color", color)
	return l


static func _flat(color: Color, pad: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_content_margin_all(pad)
	return box


static func _name_of(id: String) -> String:
	if ItemCatalog.has_vehicle(id):
		return ItemCatalog.get_vehicle(id)["name"]
	var item: Dictionary = ItemCatalog.get_item(id)
	if item.has("name"):
		return item["name"]
	return {"bmats": "Basic materials", "rmats": "Refined materials", "emats": "Explosive materials", "hemats": "Heavy explosive materials"}.get(id, id.replace("_", " ").capitalize())


static func _cost_words(cost: Dictionary) -> String:
	var words: Array[String] = []
	for mat in cost:
		if mat != "shovel_work":
			words.append("%d %s" % [int(cost[mat]), _name_of(mat).to_lower()])
	return ", ".join(words)


static func _short(n: int) -> String:
	return str(n) if n < 1000 else "%.1fk" % (float(n) / 1000.0)
