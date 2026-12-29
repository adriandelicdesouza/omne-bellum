class_name LogisticsBoardView
extends Control
## The quartermaster's board (D11): standing minimum and maximum for each kind of crate at the forward
## dump, what the factory should favour, and which convoys are on the road. It only sets policy in
## SectorSim.supply and SectorSim.theatre; the numbers it shows are theirs.

const STEP: int = 5

var _actions: Array[Callable] = []
var _left: VBoxContainer
var _right: VBoxContainer
var _kind: String = "small_arms"
var _note: String = ""
var _refresh_in: float = 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	PaperKit.dim(self)
	_left = PaperKit.panel(self, Rect2(0.05, 0.06, 0.47, 0.88), "Stores")
	_right = PaperKit.panel(self, Rect2(0.54, 0.06, 0.41, 0.88), "Transport")
	visibility_changed.connect(func() -> void:
		if visible:
			_note = ""
			_rebuild())

func _process(delta: float) -> void:
	_refresh_in -= delta
	if visible and _refresh_in <= 0.0:
		_refresh_in = 0.5
		_rebuild()

func handle_key(event: InputEvent) -> bool:
	return PaperKit.press_number(event, _actions)

func _pick(box: VBoxContainer, text: String, callback: Callable, chosen: bool = false, enabled: bool = true) -> void:
	_actions.append(callback if enabled else Callable())
	box.add_child(PaperKit.pick(_actions.size(), text, callback, enabled, chosen))

func _rebuild() -> void:
	_actions.clear()
	PaperKit.empty(_left)
	PaperKit.empty(_right)
	_stores_sheet()
	_transport_sheet()

# ------------------------------------------------------------------ stores and standing orders

func _stores_sheet() -> void:
	_left.add_child(PaperKit.heading("Standing orders for the forward dump"))
	_left.add_child(PaperKit.label("%s. The truck keeps each kind between the two limits. Click a line to change it." % GameState.get_formatted_clock(), 13, PaperKit.FADED))
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 3)
	for title in ["Crates", "Rear", "Forward", "Lowest", "Highest"]:
		grid.add_child(PaperKit.cell(title, 12, PaperKit.FADED))
	var front := SectorSim.supply.front_levels()
	for kind in Stores.KINDS:
		var limits: Vector2i = SectorSim.supply.policy[kind]
		var short := int(front[kind]) < limits.x
		grid.add_child(PaperKit.pick(0, Stores.LABELS[kind], _choose.bind(kind), true, kind == _kind))
		grid.add_child(PaperKit.cell(str(int(GameState.backline[kind])), 15, PaperKit.RED if int(GameState.backline[kind]) == 0 else PaperKit.INK))
		grid.add_child(PaperKit.cell(str(int(front[kind])), 15, PaperKit.RED if short else PaperKit.INK))
		grid.add_child(PaperKit.cell(str(limits.x), 15, PaperKit.BLUE))
		grid.add_child(PaperKit.cell(str(limits.y), 15, PaperKit.BLUE))
	_left.add_child(grid)
	_left.add_child(PaperKit.label("Shells are counted at the gun pit, two to a crate. A squad that finds no crate of its kind goes without.", 12, PaperKit.FADED))
	_left.add_child(PaperKit.rule())
	var label: String = Stores.LABELS[_kind].to_lower()
	var now: Vector2i = SectorSim.supply.policy[_kind]
	var step := STEP if now.y >= 20 else 1
	_pick(_left, "Next kind (now: %s)" % label, func() -> void: _choose(Stores.KINDS[(Stores.KINDS.find(_kind) + 1) % Stores.KINDS.size()]))
	_pick(_left, "Raise the lowest level to %d" % (now.x + step), _shift.bind(step, 0))
	_pick(_left, "Cut the lowest level to %d" % maxi(0, now.x - step), _shift.bind(-step, 0), false, now.x > 0)
	_pick(_left, "Raise the highest level to %d" % (now.y + step), _shift.bind(0, step))
	_pick(_left, "Cut the highest level to %d" % maxi(now.x, now.y - step), _shift.bind(0, -step), false, now.y > now.x)
	_pick(_left, "Supply runs are on. Stop them" if SectorSim.supply.enabled else "Supply runs are off. Start them", func() -> void:
		SectorSim.set_standing_logistics_order(not SectorSim.supply.enabled, SectorSim.forward_target_ammo)
		_rebuild(), SectorSim.supply.enabled)

func _choose(kind: String) -> void:
	_kind = kind
	_rebuild()

func _shift(low: int, high: int) -> void:
	var now: Vector2i = SectorSim.supply.policy[_kind]
	SectorSim.supply.set_limits(_kind, now.x + low, maxi(now.x + low, now.y + high))
	_rebuild()

# ------------------------------------------------------------------ factory and convoys

## Eras with bombs in the road: what the engineers have found, and an order to walk the whole of it.
func _road_line() -> void:
	var marked := SectorSim.bombs.bombs.filter(func(b: Dictionary) -> bool: return b["found"]).size()
	var closed: bool = SectorSim.bombs.road_closed()
	var state := "closed while the engineers sweep it" if closed else ("%d bomb%s marked" % [marked, "" if marked == 1 else "s"] if marked > 0 else "nothing marked")
	_right.add_child(PaperKit.label("The road to the forward dump: %s." % state, 13, PaperKit.RED if closed or marked > 0 else PaperKit.INK))
	_pick(_right, "Engineers are on the road" if closed else "Sweep the road for bombs", func() -> void:
		_note = SectorSim.bombs.order_sweep()
		_rebuild(), closed, not closed)
	_right.add_child(PaperKit.label(_note if not _note.is_empty() else "Finds every bomb, but no lorry moves for half an hour.", 12, PaperKit.FADED))
	_right.add_child(PaperKit.rule())

func _transport_sheet() -> void:
	_right.add_child(PaperKit.heading("Factory and convoys"))
	var th := SectorSim.theatre
	if not EraLoader.road_bombs().is_empty():
		_road_line()
	if th == null:
		_right.add_child(PaperKit.label("No word from the rear in this sector.", 14, PaperKit.FADED))
	else:
		var ind: Dictionary = th.industry["friendly"]
		_right.add_child(PaperKit.label("Ore in the yard %d, oil %d. Recruits waiting %d." % [int(ind["ore"]), int(ind["oil"]), int(th.manpower["friendly"])], 13))
		if not th.owns("friendly", "mine"):
			_right.add_child(PaperKit.label("The mine is lost. The factory runs on scrap.", 13, PaperKit.RED))
		if not th.owns("friendly", "refinery"):
			_right.add_child(PaperKit.label("The refinery is lost. Little fuel is coming.", 13, PaperKit.RED))
		_right.add_child(PaperKit.label("In the capital's warehouse: %s." % (Stores.describe(ind["yard"]) if Stores.total(ind["yard"]) > 0 else "nothing"), 13))
		_right.add_child(PaperKit.rule())
		var focus: String = ind["focus"]
		_pick(_right, "Factory favours %s" % (Stores.LABELS[focus].to_lower() if not focus.is_empty() else "whatever is short"), func() -> void:
			var order: Array = [""]
			order.append_array(TheatreSim.YARD_POLICY.keys())
			ind["focus"] = order[(order.find(ind["focus"]) + 1) % order.size()]
			_rebuild(), not focus.is_empty())
		var escort: bool = ind.get("escort", false)
		_pick(_right, "Convoys have an escort. Send them alone" if escort else "Convoys go alone. Give them an escort", func() -> void:
			th.set_escort("friendly", not escort)
			_rebuild(), escort)
		_right.add_child(PaperKit.label("An escort takes men from the pool and cuts losses to about a third.", 12, PaperKit.FADED))
		_right.add_child(PaperKit.rule())
		_right.add_child(PaperKit.label("On the road", 14, PaperKit.FADED))
		var any := false
		for c in th.convoys:
			if c["side"] == "friendly":
				any = true
				var at: String = c["path"][mini(int(c["leg"]), c["path"].size() - 1)]
				_right.add_child(PaperKit.label("To %s, now near %s: %s.%s" % [th.sectors[c["to"]]["name"], th.sectors[at]["name"], Stores.describe(c["cargo"]), "" if c["fuelled"] else " Short of petrol."], 13))
		if not any:
			_right.add_child(PaperKit.label("Nothing on the road.", 13, PaperKit.FADED))
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right.add_child(gap)
	_right.add_child(PaperKit.pick(0, "Step away [Esc]", func() -> void: GameState.set_mode(GameState.Mode.HQ_ON_FOOT)))
