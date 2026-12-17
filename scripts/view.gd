extends Node3D
## Everything you see and click. It reads the Game's state and sends requests,
## but never changes the state itself.
##
## The world is 3D: flat hexes on the ground, with 2D sprites standing on them
## and turned to face the camera. A position (x, y) in the game is the point
## (x, 0, y) here.

const CAMERA_TILT := 50.0  # degrees looking down; 90 would be straight down
const ZOOM_MIN := 6.0
const ZOOM_MAX := 24.0
# Moving the camera with a track pad or the arrow keys. Distances are in hexes at the
# normal zoom, and shrink or grow with the zoom.
const PAN_PER_SCROLL := 0.9  # for one notch of two-finger scrolling
const PAN_PER_GESTURE := 0.35  # for one unit of a two-finger swipe
const PAN_KEY_SPEED := 12.0  # hexes a second with the arrow keys
const TOP_BAR_HEIGHT := 48.0  # pixels
const BOTTOM_BAR_HEIGHT := 56.0
const CARAVAN_SPEED := 5.0  # hexes a trade icon crosses each second
const CARAVAN_TIME_MIN := 2.0  # seconds, so short trips can still be seen

var game: Game
var selected_units: Array = []
var selected_settlement := -1
var selected_cell = null  # the hex chosen for a turret, or null
var menu_turret := -1  # the turret the menu was opened on, to demolish, or -1
var menu_settler := -1  # the settler the build menu was opened on, or -1

var _camera := Camera3D.new()
var _focus := Vector2.ZERO  # the spot on the ground the camera looks at
var _zoom := 12.0  # how far away the camera is
var _info := Label.new()
var _info_panel := PanelContainer.new()
var _countdown := Label.new()
var _happiness_bar := ProgressBar.new()
var _happiness_fill := StyleBoxFlat.new()
var _phase_icon := TextureRect.new()  # sun or moon
var _phase_timer := Label.new()
var _night := ColorRect.new()  # see-through dark sheet over the world
var _gold_label := Label.new()
var _worked := MeshInstance3D.new()  # a faint wash over every hex someone is working
var _worked_cells := {}  # cell -> owner, as last drawn
var _money_label := Label.new()  # what the last payout's sales and purchases left you
var _made_labels: Array[Label] = []  # in the top bar, what citizens make of each resource
var _income_label := Label.new()  # what the last payout brought in
var _flashed_payouts := 0  # the last payout the income flashed for
var _market_cells: Array = []  # for each resource, its [price, made, needed, stored, trade] labels
var _rival_cells := {}  # player -> {name, citizens, happiness, tax, theirs, slider, embargo}
var _account := {}  # what the next payout looks like for this player
var _notice := Label.new()  # warns that someone is about to win
var _result_panel := PanelContainer.new()  # shown once someone has
var _result := Label.new()
var _old_prices := PackedFloat32Array()  # as they were before the last change
var _seen_prices := PackedFloat32Array()
var _tax_label := Label.new()
var _tax_slider := HSlider.new()
var _overlay := Control.new()  # flat drawing on top: health bars and drag box
var _drag_start = null  # where the left mouse button went down, or null
var _shown_pos := {}  # unit id -> position, smoothed between updates
var _unit_nodes := {}  # unit id -> {root, ring}
var _settlement_nodes := {}  # settlement id -> {root, border}
var _hover := MeshInstance3D.new()
var _selected_outline := MeshInstance3D.new()
var _build_menu := PopupMenu.new()  # the drop-down list of things to build
var _turret_nodes := {}  # turret id -> {root, sprite}
var _zombie_nodes := {}  # zombie id -> Sprite3D
var _bullet_nodes := {}  # bullet id -> Sprite3D
var _citizen_nodes := {}  # citizen id -> Sprite3D
var _textures := {}
var _wall_nodes := {}  # wall id -> {root, material}
var _building_nodes := {}  # cell -> Sprite3D
var _wall_preview := MeshInstance3D.new()  # the side of a hex the mouse would pick
var _build_mode := false  # picking sides to put walls on
var _planned: Array = []  # the picked sides, each [a, b]: the hexes either side
var _planned_nodes := Node3D.new()  # the yellow blocks showing them
var _painting = null  # while the left button is down in build mode: adding or removing
var _mode_button := Button.new()
var _economy_button := Button.new()  # opens and closes the panel below
var _market_panel := PanelContainer.new()  # prices and rivals
var _confirm_button := Button.new()
var _build_hint := Label.new()
var _mine_label := Label.new()  # the gold mine's state, in the Economy panel
var _market_scroll := ScrollContainer.new()
var _trade_cells := {}  # [seller, buyer] -> Label, in the trade table of the Economy panel
var _caravans: Array = []  # {sprite, from, to, age, delay, duration, color}, the icons walking between countries
var _seen_payouts := -1
var _build_tab := PanelContainer.new()  # the list of things to build, beside the Build button
var _tab_walls := Button.new()
var _tab_settler := Button.new()
var _tab_warrior := Button.new()
var _site_preview := -1  # the settlement whose button the mouse is on
var _pending_unit := ""  # the unit the tab is picking a settlement for, or "" while it shows the main list
var _site_page := VBoxContainer.new()  # the list of your settlements to train in
var _site_heading := Label.new()
var _site_list := VBoxContainer.new()
var _site_buttons := {}  # settlement id -> its button
var _tab_back := Button.new()
var _tab_main := VBoxContainer.new()  # walls, settler and warrior


func _ready() -> void:
	for texture_name in TerrainTypes.TEXTURES:
		_textures[texture_name] = load("res://art/%s.png" % texture_name)
	for type in Units.TYPES:
		_textures[type] = load(Units.TYPES[type].SPRITE)
	_textures["settlement"] = load(Settlement.SPRITE)
	for sprite_name in WorkBuildings.SPRITES:
		_textures[sprite_name] = load("res://art/buildables/%s.png" % sprite_name)
	_textures["turret"] = load(Turret.SPRITE)
	_textures["gold_mine"] = load(GoldMine.SPRITE)
	_textures["wall"] = load(Walls.SPRITE)
	_textures["zombie"] = load(Zombie.SPRITE)
	_textures["citizen"] = load(Citizen.SPRITE_PATH)
	_textures["bullet"] = load(Bullet.SPRITE)
	for icon_name in ResourceTypes.ICONS:
		_textures["res_" + icon_name] = load("res://art/resources/%s.png" % icon_name)
	_textures["sun"] = load(DayNightSettings.DAY_ICON)
	_textures["moon"] = load(DayNightSettings.NIGHT_ICON)

	RenderingServer.set_default_clear_color(Color("14202c"))
	_build_ground()
	_add_sprite(self, "gold_mine", Hex.center(game.mine.cell) - Vector2(0, 0.25), GoldMine.SIZE)

	_camera.fov = 40.0
	add_child(_camera)
	_camera.make_current()
	_focus = Hex.center(game.starts[game.my_index()])
	_place_camera()

	_hover.mesh = _outline_mesh([game.starts[0]], Color(1, 1, 1, 0.6), 0.04)
	add_child(_hover)
	add_child(_selected_outline)
	add_child(_worked)
	_wall_preview.mesh = _wall_box(Walls.HEIGHT, Walls.THICKNESS)
	_wall_preview.material_override = _flat_material(Color(1, 1, 1, 0.5))
	_wall_preview.visible = false
	add_child(_wall_preview)
	add_child(_planned_nodes)

	var layer := CanvasLayer.new()
	# Added first, so the health bars and menus are drawn over it and stay bright.
	_night.color = Color(DayNightSettings.NIGHT_TINT, 0.0)
	_night.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_night.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_night)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.draw.connect(_draw_overlay)
	layer.add_child(_overlay)
	var panel := _info_panel
	panel.position = Vector2(8, TOP_BAR_HEIGHT + 8)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_info)
	layer.add_child(panel)
	_build_top_bar(layer)
	_build_market(layer)
	_build_victory(layer)
	_build_bottom_bar(layer)
	_build_build_menu(layer)
	add_child(layer)


## The drop-down of things to build. It is filled in each time it is opened.
func _build_build_menu(layer: CanvasLayer) -> void:
	_build_menu.add_theme_font_size_override("font_size", 18)
	_build_menu.index_pressed.connect(_on_build_chosen)
	# Deferred, so that a choice is handled before the menu forgets what it was for.
	_build_menu.popup_hide.connect(_forget_build_choice, CONNECT_DEFERRED)
	layer.add_child(_build_menu)


## A bar across the top of the screen with an icon and a number per resource.
func _build_top_bar(layer: CanvasLayer) -> void:
	var bar := PanelContainer.new()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.custom_minimum_size.y = TOP_BAR_HEIGHT
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := StyleBoxFlat.new()
	background.bg_color = Color("1b2430")
	background.border_color = Color("5a4a2f")
	background.border_width_bottom = 3
	background.content_margin_left = 12
	background.content_margin_right = 12
	bar.add_theme_stylebox_override("panel", background)
	layer.add_child(bar)

	var row := HBoxContainer.new()  # lays its children out left to right
	row.add_theme_constant_override("separation", 28)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(row)

	_add_icon(row, "gold")
	_gold_label.add_theme_font_size_override("font_size", 20)
	row.add_child(_gold_label)
	_income_label.add_theme_font_size_override("font_size", 20)
	row.add_child(_income_label)

	# What the citizens are making: green where that covers what they use, red where it doesn't.
	var made_row := HBoxContainer.new()
	made_row.add_theme_constant_override("separation", 14)
	made_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(made_row)
	for icon_name in ResourceTypes.ICONS:
		var cell := HBoxContainer.new()
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		made_row.add_child(cell)
		var slot := PanelContainer.new()  # a light square, so dark pictures such as oil show
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var light := StyleBoxFlat.new()
		light.bg_color = Color("c9bfa6")
		light.set_corner_radius_all(4)
		light.set_content_margin_all(1)
		slot.add_theme_stylebox_override("panel", light)
		slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cell.add_child(slot)
		_add_icon(slot, icon_name)
		var label := Label.new()
		label.add_theme_font_size_override("font_size", 20)
		label.custom_minimum_size.x = 34
		cell.add_child(label)
		_made_labels.append(label)

	_happiness_bar.custom_minimum_size = Vector2(160, 24)
	_happiness_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_happiness_bar.show_percentage = false
	_happiness_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_happiness_bar.add_theme_stylebox_override("fill", _happiness_fill)
	var mood := Label.new()
	mood.name = "Mood"
	mood.set_anchors_preset(Control.PRESET_FULL_RECT)
	mood.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mood.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_happiness_bar.add_child(mood)
	row.add_child(_happiness_bar)

	_countdown.add_theme_font_size_override("font_size", 20)
	_countdown.add_theme_color_override("font_color", Color("e8d36a"))
	row.add_child(_countdown)

	# An empty stretchy gap pushes everything after it to the right-hand end.
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(gap)

	var clock := HBoxContainer.new()
	clock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(clock)
	_phase_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_phase_icon.custom_minimum_size = Vector2(32, 32)
	_phase_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_phase_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_phase_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clock.add_child(_phase_icon)
	_phase_timer.add_theme_font_size_override("font_size", 20)
	clock.add_child(_phase_timer)


func _add_icon(parent: Node, icon_name: String) -> void:
	var icon := TextureRect.new()
	icon.texture = load("res://art/resources/%s.png" % icon_name)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.custom_minimum_size = Vector2(32, 32)  # 16x16 picture at double size
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(icon)


## A table in the top right: what each resource sells for, and how much of it
## your citizens make and need.
func _build_market(layer: CanvasLayer) -> void:
	var panel := _market_panel
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN  # leftwards from the edge
	panel.offset_top = TOP_BAR_HEIGHT + 8
	panel.offset_right = -8
	panel.offset_left = -8
	panel.visible = false  # until the Economy button is pressed
	var background := StyleBoxFlat.new()  # solid, so the map doesn't show through
	background.bg_color = Color("1b2430")
	background.border_color = Color("5a4a2f")
	background.set_border_width_all(3)
	background.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", background)
	# It catches clicks, so they don't also reach the map behind it.
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(panel)
	var table := GridContainer.new()
	table.columns = 7
	table.add_theme_constant_override("h_separation", 16)
	table.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Scrolls if the window is too short to show it all.
	_market_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(_market_scroll)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_market_scroll.add_child(column)
	column.add_child(table)
	for heading in ["", "Price", "You make", "You need", "Stored", "Rivals", "Mine"]:
		var label := Label.new()
		label.text = heading
		table.add_child(label)
	for icon_name in ResourceTypes.ICONS:
		# A light square behind the picture, so dark ones such as oil still show.
		var slot := PanelContainer.new()
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var light := StyleBoxFlat.new()
		light.bg_color = Color("c9bfa6")
		light.set_corner_radius_all(4)
		light.set_content_margin_all(2)
		slot.add_theme_stylebox_override("panel", light)
		table.add_child(slot)
		_add_icon(slot, icon_name)
		var row := []
		for i in 6:
			var label := Label.new()
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			table.add_child(label)
			row.append(label)
		_market_cells.append(row)
	column.add_child(HSeparator.new())
	column.add_child(_money_label)
	_mine_label.add_theme_color_override("font_color", Color("e8d36a"))
	column.add_child(_mine_label)
	_build_rivals(column)
	_build_trade_table(column)


## Under the prices: how each rival is doing, and what you charge on their goods.
func _build_rivals(column: VBoxContainer) -> void:
	var table := GridContainer.new()
	table.columns = 7
	table.add_theme_constant_override("h_separation", 12)
	table.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(HSeparator.new())
	column.add_child(table)
	for heading in ["Rival", "Citizens", "Hexes", "Happy", "Tax", "On you", "Your tariff"]:
		var label := Label.new()
		label.text = heading
		table.add_child(label)
	for other in game.players.size():
		if other == game.my_index():
			continue
		var cells := {}
		for key in ["name", "citizens", "hexes", "happiness", "tax", "theirs"]:
			var label := Label.new()
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if key == "name" else HORIZONTAL_ALIGNMENT_RIGHT
			table.add_child(label)
			cells[key] = label
		cells.name.text = PlayerSettings.NAMES[other]
		cells.name.add_theme_color_override("font_color", game.players[other].color.lightened(0.3))
		var mine := HBoxContainer.new()
		var slider := HSlider.new()
		slider.max_value = Economy.TARIFF_MAX
		slider.step = Economy.TARIFF_STEP
		slider.value = maxf(game.players[game.my_index()].tariffs[other], 0.0)
		slider.custom_minimum_size.x = 100
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.focus_mode = Control.FOCUS_NONE
		mine.add_child(slider)
		var percent := Label.new()
		percent.custom_minimum_size.x = 40
		percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		percent.text = _tariff_text(slider.value)
		mine.add_child(percent)
		var embargo := CheckBox.new()
		embargo.text = "Embargo"
		embargo.focus_mode = Control.FOCUS_NONE
		mine.add_child(embargo)
		slider.value_changed.connect(func(rate):
			percent.text = _tariff_text(rate)
			game.request_set_tariff.rpc_id(1, other, rate))
		# Unticking goes back to whatever the slider was left at.
		embargo.toggled.connect(func(on):
			slider.editable = not on
			game.request_set_tariff.rpc_id(1, other, Economy.EMBARGO if on else slider.value))
		table.add_child(mine)
		cells.slider = slider
		cells.embargo = embargo
		_rival_cells[other] = cells


## What changed hands at the last payout. The first table is your own trade with
## each rival (and the outside world); the second is what each rival imported
## from and exported to the other countries in total.
func _build_trade_table(column: VBoxContainer) -> void:
	column.add_child(HSeparator.new())
	var title := Label.new()
	title.text = "Trade at the last payout"
	column.add_child(title)
	var mine := GridContainer.new()
	mine.columns = 3
	mine.add_theme_constant_override("h_separation", 16)
	mine.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(mine)
	for heading in ["You trade with", "You buy", "You sell"]:
		_add_trade_label(mine, heading, false)
	for other in range(game.players.size()) + [Game.MINE, Game.WORLD]:
		if other == game.my_index():
			continue
		_color_party(_add_trade_label(mine, _party_name(other), false), other)
		_trade_cells[["mine", other, "buy"]] = _add_trade_label(mine, "", true)
		_trade_cells[["mine", other, "sell"]] = _add_trade_label(mine, "", true)
	column.add_child(HSeparator.new())
	var rivals := GridContainer.new()
	rivals.columns = 3
	rivals.add_theme_constant_override("h_separation", 16)
	rivals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(rivals)
	for heading in ["Rival's total", "Imports", "Exports"]:
		_add_trade_label(rivals, heading, false)
	for other in game.players.size():
		if other == game.my_index():
			continue
		_color_party(_add_trade_label(rivals, _party_name(other), false), other)
		_trade_cells[["all", other, "in"]] = _add_trade_label(rivals, "", true)
		_trade_cells[["all", other, "out"]] = _add_trade_label(rivals, "", true)


func _add_trade_label(table: GridContainer, text: String, wide: bool) -> Label:
	var label := Label.new()
	label.text = text
	if wide:
		label.custom_minimum_size.x = 230
	table.add_child(label)
	return label


func _party_name(party: int) -> String:
	if party == Game.MINE:
		return "Gold mine"
	if party == Game.WORLD:
		return "Outside world"
	return "You" if party == game.my_index() else PlayerSettings.NAMES[party]


func _color_party(label: Label, party: int) -> void:
	if party >= 0:
		label.add_theme_color_override("font_color", game.players[party].color.lightened(0.3))


## "3 wood, 2 oil" for amounts of [oil, wood, stone, cows]; "-" if there is nothing.
func _goods_text(amounts: PackedFloat32Array) -> String:
	var parts := []
	for i in amounts.size():
		if amounts[i] >= 0.5:
			parts.append("%d %s" % [roundi(amounts[i]), ResourceTypes.NAMES[i].to_lower()])
	return "-" if parts.is_empty() else ", ".join(parts)


func _update_trade_table() -> void:
	if not _market_panel.visible:
		return
	var mine: Dictionary = game.mine
	_mine_label.text = "Gold mine: %d miners, %d gold, %s" % [mine.miners, roundi(mine.gold),
			"all fed, growing" if mine.fed >= 0.999 else "%d%% fed" % roundi(mine.fed * 100)]
	var room := get_viewport().get_visible_rect().size.y - TOP_BAR_HEIGHT - BOTTOM_BAR_HEIGHT - 40
	_market_scroll.custom_minimum_size.y = minf(_market_scroll.get_child(0).get_combined_minimum_size().y, room)
	_market_scroll.custom_minimum_size.x = _market_scroll.get_child(0).get_combined_minimum_size().x + 12
	var me := game.my_index()
	for other in range(game.players.size()) + [Game.MINE, Game.WORLD]:
		if other == me:
			continue
		_trade_cells[["mine", other, "buy"]].text = _goods_text(game.traded_last_payout(other, me))
		_trade_cells[["mine", other, "sell"]].text = _goods_text(game.traded_last_payout(me, other))
		if other < 0:
			continue
		# A rival's totals count trade with every country but the outside world.
		var imports := PackedFloat32Array([0, 0, 0, 0])
		var exports := PackedFloat32Array([0, 0, 0, 0])
		for flow in game.last_trades:
			if flow[0] < 0 or flow[1] < 0:
				continue
			if flow[1] == other:
				imports[flow[2]] += flow[3]
			elif flow[0] == other:
				exports[flow[2]] += flow[3]
		_trade_cells[["all", other, "in"]].text = _goods_text(imports)
		_trade_cells[["all", other, "out"]].text = _goods_text(exports)


func _tariff_text(rate: float) -> String:
	return "Embargo" if rate == Economy.EMBARGO else "%d%%" % roundi(rate * 100)


func _update_rivals() -> void:
	var me := game.my_index()
	for other in _rival_cells:
		var rival := game.players[other]
		var cells: Dictionary = _rival_cells[other]
		cells.citizens.text = str(game.population_of(other))
		cells.hexes.text = str(game.territory()[other])
		cells.happiness.text = str(roundi(rival.happiness))
		cells.tax.text = "%d%%" % roundi(rival.tax * 100)
		cells.theirs.text = _tariff_text(rival.tariffs[me])


func _update_market() -> void:
	var me := game.my_index()
	if _seen_prices.is_empty():
		_seen_prices = game.prices.duplicate()
		_old_prices = game.prices.duplicate()
	elif _seen_prices != game.prices:
		_old_prices = _seen_prices
		_seen_prices = game.prices.duplicate()
	var made := game.production_of(me)
	var people := game.population_of(me)
	for i in _market_cells.size():
		var arrow := ""
		if game.prices[i] > _old_prices[i] + 0.005:
			arrow = " ▲"
		elif game.prices[i] < _old_prices[i] - 0.005:
			arrow = " ▼"
		_market_cells[i][0].text = "%.2f%s" % [game.prices[i], arrow]
		_market_cells[i][1].text = str(roundi(made[i]))
		_market_cells[i][2].text = str(people * Citizen.NEEDS[i])
		_market_cells[i][3].text = str(floori(game.players[me].reserves[i]))
		# Plus is what rivals are buying from you, minus what you buy from them.
		var trade := roundi(_account.sold[i] - _account.bought[i])
		_market_cells[i][4].text = "%+d" % trade if trade != 0 else "0"
		_market_cells[i][5].text = str(roundi(_account.to_mine[i]))
	_update_money_label()


## What citizens sold and bought at the last payout, and what that left you.
func _update_money_label() -> void:
	var player := game.players[game.my_index()]
	_money_label.text = "Last payout:  sold %d   bought %d   you gained %+.1f" % [
			roundi(player.sales), roundi(player.spending), player.income]


func _build_victory(layer: CanvasLayer) -> void:
	_notice.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_notice.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_notice.offset_bottom = -BOTTOM_BAR_HEIGHT - 8
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice.add_theme_font_size_override("font_size", 20)
	_notice.add_theme_color_override("font_color", Color("e8d36a"))
	_notice.add_theme_color_override("font_outline_color", Color.BLACK)
	_notice.add_theme_constant_override("outline_size", 6)
	layer.add_child(_notice)

	_result_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_result_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_result_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_result_panel.visible = false
	layer.add_child(_result_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	_result_panel.add_child(box)
	_result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result.add_theme_font_size_override("font_size", 28)
	box.add_child(_result)
	var leave := Button.new()
	leave.text = "Back to menu"
	leave.pressed.connect(func(): game.get_parent()._back_to_menu(""))
	box.add_child(leave)


func _update_victory() -> void:
	var me := game.my_index()
	var warnings := []
	for player in game.players.size():
		var counts: Array = game.held[player]
		for i in 2:
			if counts[i] > 0:
				var goal := "%d citizens" % VictorySettings.POPULATION if i == 0 \
						else "%d hexes" % VictorySettings.TERRITORY
				var left: int = VictorySettings.HOLD_PAYOUTS + 1 - counts[i]
				warnings.append("%s %s %s: wins in %d payout%s unless stopped" % [
						"You" if player == me else PlayerSettings.NAMES[player],
						"hold" if player == me else "holds", goal, left, "" if left == 1 else "s"])
	if warnings.is_empty() and game.is_out(me):
		warnings.append("Your country has fallen")
	_notice.text = "\n".join(warnings)
	_notice.visible = game.winner < 0
	_result_panel.visible = game.winner >= 0
	if game.winner >= 0:
		var who := "You win" if game.winner == me else "%s wins" % PlayerSettings.NAMES[game.winner]
		_result.text = "%s\n%s" % [who, game.win_reason]


## The bar along the bottom, with the button for build mode in its right corner.
func _build_bottom_bar(layer: CanvasLayer) -> void:
	var bar := PanelContainer.new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN  # upwards from the bottom edge
	bar.custom_minimum_size.y = BOTTOM_BAR_HEIGHT
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := StyleBoxFlat.new()
	background.bg_color = Color("1b2430")
	background.border_color = Color("5a4a2f")
	background.border_width_top = 3
	background.content_margin_left = 12
	background.content_margin_right = 12
	background.content_margin_top = 8
	background.content_margin_bottom = 8
	bar.add_theme_stylebox_override("panel", background)
	layer.add_child(bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(row)

	_tax_label.add_theme_font_size_override("font_size", 18)
	_tax_label.custom_minimum_size.x = 210
	row.add_child(_tax_label)
	_tax_slider.max_value = Economy.TAX_MAX
	_tax_slider.step = Economy.TAX_STEP
	_tax_slider.value = game.players[game.my_index()].tax
	_tax_slider.custom_minimum_size.x = 180
	_tax_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tax_slider.focus_mode = Control.FOCUS_NONE
	_tax_slider.value_changed.connect(func(rate): game.request_set_tax.rpc_id(1, rate))
	row.add_child(_tax_slider)

	_build_hint.add_theme_font_size_override("font_size", 18)
	_build_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL  # pushes the buttons right
	row.add_child(_build_hint)
	_economy_button.text = "Economy (E)"
	_economy_button.toggle_mode = true  # stays pressed in while the panel is open
	_economy_button.toggled.connect(func(on): _market_panel.visible = on)
	for button in [_economy_button, _confirm_button, _mode_button]:
		button.add_theme_font_size_override("font_size", 18)
		button.custom_minimum_size.x = 150
		button.focus_mode = Control.FOCUS_NONE  # so it never swallows key presses
		row.add_child(button)
	_confirm_button.pressed.connect(_confirm_walls)
	_mode_button.pressed.connect(_toggle_build)
	_build_build_tab(layer)
	_set_build_mode(false)


## The Build button and the B key: finishes wall building, else opens or closes the tab.
func _toggle_build() -> void:
	if _build_mode:
		_set_build_mode(false)
	elif _build_tab.visible:
		_close_build_tab()
	else:
		_build_tab.visible = true


## The tab that opens above the Build button: walls, settlers and warriors.
func _build_build_tab(layer: CanvasLayer) -> void:
	_build_tab.anchor_left = 1.0
	_build_tab.anchor_right = 1.0
	_build_tab.anchor_top = 1.0
	_build_tab.anchor_bottom = 1.0
	_build_tab.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_build_tab.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_build_tab.offset_right = -12
	_build_tab.offset_bottom = -BOTTOM_BAR_HEIGHT - 8
	var background := StyleBoxFlat.new()
	background.bg_color = Color("1b2430")
	background.border_color = Color("5a4a2f")
	background.set_border_width_all(3)
	background.set_content_margin_all(10)
	_build_tab.add_theme_stylebox_override("panel", background)
	_build_tab.visible = false
	layer.add_child(_build_tab)
	var column := _tab_main
	column.add_theme_constant_override("separation", 6)
	_build_tab.add_child(column)
	_site_page.add_theme_constant_override("separation", 6)
	_site_page.visible = false
	_build_tab.add_child(_site_page)
	_site_heading.add_theme_font_size_override("font_size", 18)
	_site_page.add_child(_site_heading)
	_site_list.add_theme_constant_override("separation", 6)
	_site_page.add_child(_site_list)
	_tab_back.text = "Back"
	_tab_back.add_theme_font_size_override("font_size", 18)
	_tab_back.focus_mode = Control.FOCUS_NONE
	_tab_back.pressed.connect(func(): _show_build_page(""))
	_site_page.add_child(_tab_back)
	var heading := Label.new()
	heading.text = "Build"
	heading.add_theme_font_size_override("font_size", 18)
	column.add_child(heading)
	for button in [_tab_walls, _tab_settler, _tab_warrior]:
		button.add_theme_font_size_override("font_size", 18)
		button.custom_minimum_size.x = 260
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.focus_mode = Control.FOCUS_NONE
		column.add_child(button)
	_tab_walls.pressed.connect(func():
		_build_tab.visible = false
		_set_build_mode(true))
	_tab_settler.pressed.connect(func(): _train_from_tab("settler"))
	_tab_warrior.pressed.connect(func(): _train_from_tab("warrior"))


## The settlement a unit would be trained in: the selected one, else any of yours
## that is not busy. -1 if there is none.
func _training_site() -> int:
	var me := game.my_index()
	if selected_settlement >= 0 and game.settlements.has(selected_settlement) \
			and game.settlements[selected_settlement].owner == me \
			and game.settlements[selected_settlement].training == "":
		return selected_settlement
	for id in game.settlements:
		if game.settlements[id].owner == me and game.settlements[id].training == "":
			return id
	return -1


## With more than one settlement, asks which one should train the unit. With one,
## there is nothing to choose, so it just goes there.
func _train_from_tab(type: String) -> void:
	var me := game.my_index()
	if not game.players[me].can_afford(game.train_cost(me, type)):
		return
	var mine := _my_settlements()
	if mine.size() == 1:
		if game.settlements[mine[0]].training == "":
			game.request_train.rpc_id(1, mine[0], type)
	elif mine.size() > 1:
		_show_build_page(type)


func _my_settlements() -> Array:
	var me := game.my_index()
	return game.settlements.keys().filter(func(id): return game.settlements[id].owner == me)


## "" shows walls, settlers and warriors; a unit type shows where to train it.
func _show_build_page(type: String) -> void:
	_pending_unit = type
	_site_preview = -1
	_tab_main.visible = type == ""
	_site_page.visible = type != ""


func _close_build_tab() -> void:
	_build_tab.visible = false
	_show_build_page("")


func _train_at(site: int) -> void:
	var me := game.my_index()
	if _pending_unit != "" and game.settlements.has(site) and game.settlements[site].training == "" \
			and game.players[me].can_afford(game.train_cost(me, _pending_unit)):
		game.request_train.rpc_id(1, site, _pending_unit)
		_close_build_tab()


## Keeps the list of settlements in step with the game: one button each, with how many
## citizens it has and whether it is busy. You can also click a settlement on the map.
func _update_site_page() -> void:
	var me := game.my_index()
	var mine := _my_settlements()
	for id in _site_buttons.keys():
		if not mine.has(id):
			_site_buttons[id].queue_free()
			_site_buttons.erase(id)
	var cost: int = game.train_cost(me, _pending_unit)
	_site_heading.text = "%s (%d gold): where?" % [_pending_unit.capitalize(), cost]
	for n in mine.size():
		var id: int = mine[n]
		if not _site_buttons.has(id):
			var button := Button.new()
			button.add_theme_font_size_override("font_size", 18)
			button.custom_minimum_size.x = 260
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(_train_at.bind(id))
			# Pointing at one shows which it is on the map.
			button.mouse_entered.connect(func(): _site_preview = id)
			button.mouse_exited.connect(func(): _site_preview = -1 if _site_preview == id else _site_preview)
			_site_list.add_child(button)
			_site_buttons[id] = button
		var settlement: Dictionary = game.settlements[id]
		var button: Button = _site_buttons[id]
		_site_list.move_child(button, n)
		var note := ""
		if settlement.training != "":
			note = "  (training %s)" % settlement.training
		button.text = "Settlement %d  -  %d citizens%s" % [n + 1, game.citizens_of(id).size(), note]
		button.disabled = settlement.training != ""


func _update_build_tab() -> void:
	if not _build_tab.visible:
		return
	if _pending_unit != "":
		_update_site_page()
	var me := game.my_index()
	var gold: float = game.players[me].gold
	_tab_walls.text = "Walls  (%d gold each)" % Walls.COST
	var site := _training_site()
	for entry in [[_tab_settler, "settler", "Settler"], [_tab_warrior, "warrior", "Warrior"]]:
		var cost: int = game.train_cost(me, entry[1])
		var note := ""
		if site < 0:
			note = "  (no free settlement)"
		elif gold < cost:
			note = "  (not enough gold)"
		entry[0].text = "%s  (%d gold)%s" % [entry[2], cost, note]
		entry[0].disabled = site < 0 or gold < cost


# --- Build mode ---------------------------------------------------------------

func _set_build_mode(on: bool) -> void:
	_build_mode = on
	_mode_button.text = "Done" if on else "Build (B)"
	_confirm_button.visible = on
	_planned = []
	_painting = null
	_redraw_planned()
	if on:
		_build_menu.hide()
		menu_settler = -1
		selected_cell = null
		menu_turret = -1
		selected_units = []
		selected_settlement = -1
		_drag_start = null


## The side of a hex closest to a point on the screen, as [a, b]: the two hexes
## that share it, always in the same order so a side only has one name.
func _side_under(screen: Vector2) -> Array:
	var ground := _ground_under(screen)
	var cell := Hex.cell_at(ground)
	var sides := Hex.neighbors(cell)
	sides.sort_custom(func(a, b):
		return ground.distance_squared_to(Hex.center(a)) < ground.distance_squared_to(Hex.center(b)))
	var side := [cell, sides[0]]
	side.sort()
	return side


## Adds or removes the side under the mouse from the plan.
func _paint(screen: Vector2) -> void:
	var side := _side_under(screen)
	if _painting and not _planned.has(side) and game.can_build_wall(game.my_index(), side[0], side[1]):
		_planned.append(side)
		_redraw_planned()
	elif not _painting and _planned.has(side):
		_planned.erase(side)
		_redraw_planned()


func _redraw_planned() -> void:
	for node in _planned_nodes.get_children():
		node.queue_free()
	for side in _planned:
		var block := MeshInstance3D.new()
		block.mesh = _wall_box(Walls.HEIGHT, Walls.THICKNESS)
		block.material_override = _flat_material(Color(1.0, 0.85, 0.2, 0.75))
		_planned_nodes.add_child(block)
		_place_on_edge(block, side[0], side[1], Walls.HEIGHT / 2.0)


func _plan_cost() -> int:
	return Walls.COST * _planned.size()


func _confirm_walls() -> void:
	if _planned.is_empty() or not game.players[game.my_index()].can_afford(_plan_cost()):
		return
	for side in _planned:
		game.request_build_wall.rpc_id(1, side[0], side[1])
	_planned = []
	_redraw_planned()


## Keeps the bottom bar and the highlight under the mouse up to date.
func _update_build_mode() -> void:
	_update_build_tab()
	var mouse := get_viewport().get_mouse_position()
	_wall_preview.visible = false
	if not _build_mode:
		_build_hint.text = ""
		return
	var me := game.my_index()
	# Drop sides that have been built on or lost since they were picked.
	var still := _planned.filter(func(side): return game.can_build_wall(me, side[0], side[1]))
	if still.size() != _planned.size():
		_planned = still
		_redraw_planned()
	if not _over_bar(mouse):
		var side := _side_under(mouse)
		if game.can_build_wall(me, side[0], side[1]):
			_wall_preview.visible = true
			_place_on_edge(_wall_preview, side[0], side[1], Walls.HEIGHT / 2.0)
	var affordable := game.players[me].can_afford(_plan_cost())
	if _planned.is_empty():
		_build_hint.text = "Click or drag along hex sides to plan walls (%d gold each)" % Walls.COST
	else:
		_build_hint.text = "%d walls: %d gold%s" % [_planned.size(), _plan_cost(),
				"" if affordable else "  (not enough gold)"]
	_confirm_button.text = "Build (%d)" % _planned.size()
	_confirm_button.disabled = _planned.is_empty() or not affordable


## Whether a point on the screen is on the top or bottom bar rather than the map.
func _over_bar(screen: Vector2) -> bool:
	return screen.y < TOP_BAR_HEIGHT or screen.y > get_viewport().get_visible_rect().size.y - BOTTOM_BAR_HEIGHT


# --- Building the world (once, at the start) ---------------------------------

## One mesh for each terrain type, made of all the hexes of that type.
func _build_ground() -> void:
	for terrain in TerrainTypes.TEXTURES.size():
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		var count := 0
		for cell in _all_cells():
			if game.map.terrain_at(cell) != terrain:
				continue
			count += 1
			var middle := Hex.center(cell)
			for i in 6:
				for point in [middle, Hex.corner(cell, i), Hex.corner(cell, (i + 1) % 6)]:
					# The UV says which part of the picture goes on this point.
					surface.set_uv((point - middle) / (Hex.RADIUS * 2.0) + Vector2(0.5, 0.5))
					surface.add_vertex(_to_3d(point))
		if count == 0:
			continue
		var material := _flat_material(Color.WHITE)
		material.albedo_texture = _textures[TerrainTypes.TEXTURES[terrain]]
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		var ground := MeshInstance3D.new()
		ground.mesh = surface.commit()
		ground.material_override = material
		add_child(ground)

	# Faint lines between the hexes.
	var lines := ImmediateMesh.new()
	lines.surface_begin(Mesh.PRIMITIVE_LINES, _flat_material(Color(0, 0, 0, 0.2)))
	for cell in _all_cells():
		for i in 6:
			lines.surface_add_vertex(_to_3d(Hex.corner(cell, i), 0.005))
			lines.surface_add_vertex(_to_3d(Hex.corner(cell, (i + 1) % 6), 0.005))
	lines.surface_end()
	var grid := MeshInstance3D.new()
	grid.mesh = lines
	add_child(grid)


func _all_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y in WorldMapSettings.SIZE.y:
		for x in WorldMapSettings.SIZE.x:
			cells.append(Vector2i(x, y))
	return cells


static func _to_3d(pos: Vector2, height := 0.0) -> Vector3:
	return Vector3(pos.x, height, pos.y)


static func _flat_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = color
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


## A picture that stands on the ground and faces the camera.
## "size" is its width and height, where 1 is the width of a hex.
func _add_sprite(parent: Node, sprite_name: String, pos: Vector2, size: float) -> Sprite3D:
	var sprite := Sprite3D.new()
	sprite.texture = _textures[sprite_name]
	sprite.pixel_size = size / sprite.texture.get_width()
	sprite.offset = Vector2(0, sprite.texture.get_height() / 2.0)  # feet on the ground
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.position = _to_3d(pos)
	parent.add_child(sprite)
	return sprite


## Washes every hex that has a worker on it, in its owner's colour, so the land
## in use can be told from the land that isn't, with or without a work building.
func _update_worked() -> void:
	var now := {}
	for citizen in game.citizens.values():
		if citizen.job != Game.NO_JOB and game.map.in_bounds(citizen.job):
			now[citizen.job] = game.map.tile_at(citizen.job).owner
	if now == _worked_cells:
		return
	_worked_cells = now
	var mesh := ImmediateMesh.new()
	for player in game.players.size():
		var cells := now.keys().filter(func(cell): return now[cell] == player)
		if cells.is_empty():
			continue
		mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _flat_material(Color(game.players[player].color.lightened(0.25), 0.2)))
		for cell in cells:
			var middle := Hex.center(cell)
			for i in 6:
				for point in [middle, Hex.corner(cell, i), Hex.corner(cell, (i + 1) % 6)]:
					mesh.surface_add_vertex(_to_3d(point, 0.008))
		mesh.surface_end()
	_worked.mesh = mesh


## The outline around a group of hexes, as a ribbon lying on the ground.
func _outline_mesh(cells: Array, color: Color, width: float) -> ImmediateMesh:
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _flat_material(color))
	for cell in cells:
		var middle := Hex.center(cell)
		for i in 6:
			var a := Hex.corner(cell, i)
			var b := Hex.corner(cell, (i + 1) % 6)
			# Skip edges shared with another hex in the group.
			if cells.has(Hex.cell_at((a + b) - middle)):
				continue
			var inner_a := a.move_toward(middle, width)
			var inner_b := b.move_toward(middle, width)
			for point in [a, b, inner_b, a, inner_b, inner_a]:
				mesh.surface_add_vertex(_to_3d(point, 0.015))
	mesh.surface_end()
	return mesh


# --- Every frame --------------------------------------------------------------

func _process(delta: float) -> void:
	var keys := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if keys != Vector2.ZERO:
		_pan(keys * PAN_KEY_SPEED * delta)
	_place_camera()
	# Forget things that have died or been used up.
	selected_units = selected_units.filter(func(id): return game.units.has(id))
	if not game.settlements.has(selected_settlement):
		selected_settlement = -1
	_update_settlements()
	_update_turrets()
	_update_buildings()
	_update_worked()
	_update_walls()
	_update_zombies(delta)
	_update_citizens(delta)
	_update_bullets(delta)
	_update_caravans(delta)
	_update_build_choice()
	_update_build_mode()
	_update_units(delta)
	var hovered := _cell_under(get_viewport().get_mouse_position())
	_hover.visible = game.map.in_bounds(hovered)
	if _hover.visible:
		_hover.mesh = _outline_mesh([hovered], Color(1, 1, 1, 0.6), 0.04)
	_update_info()
	_update_day_night(delta)
	_overlay.queue_redraw()


## One icon walks from the seller to the buyer for each kind of goods that changed
## hands at a payout, between the two closest settlements, or to the gold mine.
func _update_caravans(delta: float) -> void:
	if _seen_payouts < 0:
		_seen_payouts = game.payouts  # joined part way through: don't replay old ones
	if game.payouts != _seen_payouts:
		_seen_payouts = game.payouts
		_send_caravans()
	for caravan in _caravans.duplicate():
		caravan.age += delta
		var t: float = (caravan.age - caravan.delay) / caravan.duration
		caravan.sprite.visible = t >= 0.0
		if t >= 1.0:
			caravan.sprite.queue_free()
			_caravans.erase(caravan)
			continue
		var along: Vector2 = caravan.from.lerp(caravan.to, clampf(t, 0.0, 1.0))
		caravan.sprite.position = _to_3d(along, 0.15 + sin(clampf(t, 0.0, 1.0) * PI) * 0.35)


func _send_caravans() -> void:
	var queued := 0
	for flow in game.last_trades:
		if flow[3] < 0.5:
			continue
		var route := _closest_settlements(flow[0], flow[1])
		if route.is_empty():
			continue
		var sprite := Sprite3D.new()
		sprite.texture = _textures["res_" + ResourceTypes.ICONS[flow[2]]]
		sprite.pixel_size = (0.3 + minf(flow[3] / 30.0, 0.3)) / sprite.texture.get_width()
		sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		sprite.visible = false
		add_child(sprite)
		var length: float = route[0].distance_to(route[1])
		_caravans.append({"sprite": sprite, "from": route[0], "to": route[1], "age": 0.0,
				"duration": maxf(length / CARAVAN_SPEED, CARAVAN_TIME_MIN),
				"delay": queued * 0.3, "color": game.players[flow[0]].color})
		queued += 1


## The centres of the nearest pair of settlements, one from each of two countries,
## or of a country's nearest settlement and the gold mine (b == Game.MINE).
func _closest_settlements(a: int, b: int) -> Array:
	var best := []
	var best_distance := 1 << 30
	if b == Game.MINE:
		for first in game.settlements.values():
			var distance := Hex.distance(first.cell, game.mine.cell)
			if first.owner == a and distance < best_distance:
				best_distance = distance
				best = [Hex.center(first.cell), Hex.center(game.mine.cell)]
		return best
	for first in game.settlements.values():
		for second in game.settlements.values():
			if first.owner != a or second.owner != b:
				continue
			var distance := Hex.distance(first.cell, second.cell)
			if distance < best_distance:
				best_distance = distance
				best = [Hex.center(first.cell), Hex.center(second.cell)]
	return best


func _update_buildings() -> void:
	for cell in _building_nodes.keys():
		if not game.buildings.has(cell):
			_building_nodes[cell].queue_free()
			_building_nodes.erase(cell)
	for cell in game.buildings:
		if not _building_nodes.has(cell):
			var sprite_name: String = WorkBuildings.SPRITES[game.map.terrain_at(cell)]
			# Towards the back of the hex, so its workers can be seen.
			_building_nodes[cell] = _add_sprite(self, sprite_name, Hex.center(cell) - Vector2(0, 0.2), WorkBuildings.SIZE)


func _update_turrets() -> void:
	for id in _turret_nodes.keys():
		if not game.turrets.has(id):
			_turret_nodes[id].root.queue_free()
			_turret_nodes.erase(id)
	for id in game.turrets:
		var turret: Dictionary = game.turrets[id]
		if not _turret_nodes.has(id):
			var root := Node3D.new()
			add_child(root)
			# A patch of the owner's colour shows whose turret it is.
			var disc := CylinderMesh.new()
			disc.top_radius = 0.34
			disc.bottom_radius = 0.34
			disc.height = 0.02
			var base := MeshInstance3D.new()
			base.mesh = disc
			base.material_override = _flat_material(game.players[turret.owner].color)
			base.position = _to_3d(Hex.center(turret.cell), 0.02)
			root.add_child(base)
			var sprite := _add_sprite(root, "turret", Hex.center(turret.cell), Turret.SIZE)
			_turret_nodes[id] = {"root": root, "sprite": sprite}
		# Dark until it has finished being built.
		_turret_nodes[id].sprite.modulate = Color(1, 1, 1) if turret.time_left <= 0.0 else Color(0.4, 0.4, 0.4)


## A block as long as one side of a hex, lying along the x axis.
func _wall_box(height: float, thickness: float) -> BoxMesh:
	var box := BoxMesh.new()
	box.size = Vector3(Hex.RADIUS * Walls.SIZE, height, thickness)
	return box


## Moves a block onto the edge between two hexes and turns it to lie along it.
## Turning it in code means one texture does for all six sides.
func _place_on_edge(node: Node3D, a: Vector2i, b: Vector2i, height: float) -> void:
	node.position = _to_3d((Hex.center(a) + Hex.center(b)) / 2.0, height)
	# The edge is at right angles to the line joining the two middles.
	node.rotation.y = -((Hex.center(b) - Hex.center(a)).angle() + PI / 2.0)


func _update_walls() -> void:
	for id in _wall_nodes.keys():
		if not game.walls.has(id):
			_wall_nodes[id].root.queue_free()
			_wall_nodes.erase(id)
	for id in game.walls:
		var wall: Dictionary = game.walls[id]
		if not _wall_nodes.has(id):
			var root := Node3D.new()
			add_child(root)
			var material := _flat_material(Color.WHITE)
			material.albedo_texture = _textures["wall"]
			material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			material.uv1_triplanar = true  # repeat the bricks instead of stretching them
			material.uv1_scale = Vector3.ONE * 4.0
			var body := MeshInstance3D.new()
			body.mesh = _wall_box(Walls.HEIGHT, Walls.THICKNESS)
			body.material_override = material
			root.add_child(body)
			# A stripe of the owner's colour along the top.
			var cap := MeshInstance3D.new()
			cap.mesh = _wall_box(0.04, Walls.THICKNESS * 0.6)
			cap.material_override = _flat_material(game.players[wall.owner].color)
			cap.position.y = Walls.HEIGHT / 2.0 + 0.02
			root.add_child(cap)
			_place_on_edge(root, wall.a, wall.b, Walls.HEIGHT / 2.0)
			_wall_nodes[id] = {"root": root, "material": material}
		# Dark until it has finished being built.
		_wall_nodes[id].material.albedo_color = Color.WHITE if wall.time_left <= 0.0 else Color(0.4, 0.4, 0.4)


func _update_zombies(delta: float) -> void:
	for id in _zombie_nodes.keys():
		if not game.zombies.has(id):
			_zombie_nodes[id].queue_free()
			_zombie_nodes.erase(id)
	for id in game.zombies:
		var pos: Vector2 = game.zombies[id].pos
		if not _zombie_nodes.has(id):
			_zombie_nodes[id] = _add_sprite(self, "zombie", pos, Zombie.SIZE)
		var sprite: Sprite3D = _zombie_nodes[id]
		sprite.position = sprite.position.lerp(_to_3d(pos), minf(delta * 15.0, 1.0))


func _update_citizens(delta: float) -> void:
	for id in _citizen_nodes.keys():
		if not game.citizens.has(id):
			_citizen_nodes[id].queue_free()
			_citizen_nodes.erase(id)
	for id in game.citizens:
		var pos: Vector2 = game.citizens[id].pos
		if not _citizen_nodes.has(id):
			_citizen_nodes[id] = _add_sprite(self, "citizen", pos, Citizen.SIZE)
		var sprite: Sprite3D = _citizen_nodes[id]
		sprite.position = sprite.position.lerp(_to_3d(pos), minf(delta * 15.0, 1.0))


func _update_bullets(delta: float) -> void:
	for id in _bullet_nodes.keys():
		if not game.bullets.has(id):
			_bullet_nodes[id].queue_free()
			_bullet_nodes.erase(id)
	for id in game.bullets:
		var bullet: Dictionary = game.bullets[id]
		var target := _to_3d(bullet.pos, 0.35)  # about chest height
		if not _bullet_nodes.has(id):
			var made := _add_sprite(self, "bullet", bullet.pos, Bullet.SIZE)
			# Unlike other sprites it lies flat, so it can point where it is going.
			made.billboard = BaseMaterial3D.BILLBOARD_DISABLED
			made.axis = Vector3.AXIS_Y
			made.offset = Vector2.ZERO
			made.position = target
			_bullet_nodes[id] = made
		var sprite: Sprite3D = _bullet_nodes[id]
		sprite.position = sprite.position.lerp(target, minf(delta * 30.0, 1.0))
		sprite.rotation.y = -bullet.angle  # the picture points to the right at 0


## Outlines the hex being built on and keeps the drop-down up to date.
func _update_build_choice() -> void:
	var me := game.my_index()
	# The settler may have died, or the hex been built on, since the menu opened.
	if (menu_settler >= 0 and not game.units.has(menu_settler)) \
			or (selected_cell != null and not game.can_build_on(me, selected_cell)) \
			or (menu_turret >= 0 and not game.turrets.has(menu_turret)):
		_build_menu.hide()
		menu_settler = -1
		selected_cell = null
		menu_turret = -1
	_selected_outline.visible = menu_settler >= 0 or selected_cell != null or menu_turret >= 0
	if not _selected_outline.visible:
		return
	var cell: Vector2i
	if menu_turret >= 0:
		cell = game.turrets[menu_turret].cell
	elif selected_cell != null:
		cell = selected_cell
	else:
		cell = Hex.cell_at(game.units[menu_settler].pos)
	_selected_outline.mesh = _outline_mesh([cell], Color.WHITE, 0.08)
	_update_build_menu()


## Item 0 is the "Build" heading, item 1 is the thing to build.
func _open_build_menu(mouse: Vector2) -> void:
	_build_menu.clear()
	_build_menu.add_separator("Build")
	_build_menu.add_item("")
	_update_build_menu()
	_build_menu.reset_size()
	# Open the list with its top left corner at the mouse.
	_build_menu.popup(Rect2i(Vector2i(mouse), Vector2i.ZERO))


## The choice can't be picked until it is allowed and you can pay for it.
func _update_build_menu() -> void:
	if menu_turret >= 0:
		_build_menu.set_item_text(1, "Demolish turret  (+%d gold)" % (Turret.COST * Turret.REFUND))
		_build_menu.set_item_disabled(1, false)
	elif menu_settler >= 0:
		var allowed := game.can_found_settlement(Hex.cell_at(game.units[menu_settler].pos))
		_build_menu.set_item_text(1, "Settlement" if allowed else "Settlement  (can't build here)")
		_build_menu.set_item_disabled(1, not allowed)
	elif selected_cell != null:
		_build_menu.set_item_text(1, "Turret  (%d gold)" % Turret.COST)
		_build_menu.set_item_disabled(1, not game.players[game.my_index()].can_afford(Turret.COST))


func _on_build_chosen(index: int) -> void:
	if index != 1:
		return
	if menu_turret >= 0:
		game.request_demolish_turret.rpc_id(1, menu_turret)
	elif menu_settler >= 0:
		game.request_found_settlement.rpc_id(1, menu_settler)
	elif selected_cell != null:
		game.request_build_turret.rpc_id(1, selected_cell)


func _forget_build_choice() -> void:
	if not _build_menu.visible:  # it may already have been opened again
		menu_settler = -1
		selected_cell = null
		menu_turret = -1


## Right click: a build menu, if there is something to build there.
func _right_click(mouse: Vector2) -> void:
	var me := game.my_index()
	menu_settler = -1
	selected_cell = null
	menu_turret = -1
	for id in game.units:
		var unit: Dictionary = game.units[id]
		var pos := _drawn_pos(id)
		if unit.owner == me and unit.type == "settler" \
				and _screen_of(pos).distance_to(mouse) < _screen_radius(pos):
			menu_settler = id
			_open_build_menu(mouse)
			return
	var cell := _cell_under(mouse)
	var turret_id := game.turret_at(cell)
	if turret_id >= 0 and game.turrets[turret_id].owner == me:
		menu_turret = turret_id
		_open_build_menu(mouse)
		return
	if game.can_build_on(me, cell):
		selected_cell = cell
		_open_build_menu(mouse)


## Fades the world darker at night and back again in the morning.
func _update_day_night(delta: float) -> void:
	var night := game.is_night()
	var full := DayNightSettings.NIGHT_TINT.a
	var step := full * delta / DayNightSettings.FADE_TIME
	_night.color.a = move_toward(_night.color.a, full if night else 0.0, step)
	var left := ceili(game.time_left_in_phase())
	_phase_icon.texture = _textures["moon" if night else "sun"]
	_phase_timer.text = "%d:%02d" % [left / 60, left % 60]


## A scroll event. A mouse wheel clicks in whole notches and zooms. Two-finger scrolling on
## a track pad (which many systems send as scrolling too, in fractions of a notch, sideways
## as well) moves the camera. Ctrl and scroll always zooms, which is how many systems send a pinch.
func _scroll(event: InputEventMouseButton) -> void:
	var button := event.button_index
	var sideways := button == MOUSE_BUTTON_WHEEL_LEFT or button == MOUSE_BUTTON_WHEEL_RIGHT
	var whole_notch := is_equal_approx(event.factor, 1.0) or event.factor == 0.0
	if not sideways and (event.ctrl_pressed or (whole_notch and not event.shift_pressed)):
		_zoom = clampf(_zoom * (1.0 / 1.1 if button == MOUSE_BUTTON_WHEEL_UP else 1.1), ZOOM_MIN, ZOOM_MAX)
		return
	var amount := PAN_PER_SCROLL * (1.0 if event.factor == 0.0 else event.factor)
	match button:
		MOUSE_BUTTON_WHEEL_UP:
			_pan(Vector2(0, -amount))
		MOUSE_BUTTON_WHEEL_DOWN:
			_pan(Vector2(0, amount))
		MOUSE_BUTTON_WHEEL_LEFT:
			_pan(Vector2(-amount, 0))
		MOUSE_BUTTON_WHEEL_RIGHT:
			_pan(Vector2(amount, 0))


## Moves the camera by "amount" hexes at the normal zoom, further when zoomed out.
func _pan(amount: Vector2) -> void:
	_focus += amount * _zoom / 12.0
	_place_camera()


## Moves the camera so the ground stays under the mouse as it is dragged.
func _drag_camera(from: Vector2, to: Vector2) -> void:
	_focus += _ground_under(from) - _ground_under(to)
	_place_camera()


func _place_camera() -> void:
	var map_size := Vector2(WorldMapSettings.SIZE.x + 0.5, WorldMapSettings.SIZE.y * Hex.ROW_HEIGHT)
	_focus = _focus.clamp(Vector2(4, 3), map_size - Vector2(4, 3))
	var tilt := deg_to_rad(CAMERA_TILT)
	_camera.position = _to_3d(_focus) + Vector3(0, sin(tilt), cos(tilt)) * _zoom
	_camera.rotation = Vector3(-tilt, 0, 0)


func _update_settlements() -> void:
	for id in _settlement_nodes.keys():
		if not game.settlements.has(id):
			_settlement_nodes[id].root.queue_free()
			_settlement_nodes.erase(id)
	for id in game.settlements:
		var settlement: Dictionary = game.settlements[id]
		if not _settlement_nodes.has(id):
			var root := Node3D.new()
			add_child(root)
			_add_sprite(root, "settlement", Hex.center(settlement.cell), Settlement.SIZE)
			var border := MeshInstance3D.new()
			root.add_child(border)
			_settlement_nodes[id] = {"root": root, "border": border, "selected": null}
		var nodes: Dictionary = _settlement_nodes[id]
		var selected: bool = id == selected_settlement or id == _site_preview
		if nodes.selected != selected:
			nodes.selected = selected
			var color: Color = Color.WHITE if selected else game.players[settlement.owner].color
			# The border surrounds the hexes around the settlement that its owner has.
			var worked := Hex.area(settlement.cell, Settlement.CLAIM_RADIUS).filter(
				func(cell): return game.map.in_bounds(cell) and game.map.tile_at(cell).owner == settlement.owner)
			nodes.border.mesh = _outline_mesh(worked, color, 0.08)


func _update_units(delta: float) -> void:
	for id in _unit_nodes.keys():
		if not game.units.has(id):
			_unit_nodes[id].root.queue_free()
			_unit_nodes.erase(id)
			_shown_pos.erase(id)
	for id in game.units:
		var unit: Dictionary = game.units[id]
		if not _unit_nodes.has(id):
			_unit_nodes[id] = _make_unit_node(unit)
			_shown_pos[id] = unit.pos
		_shown_pos[id] = _shown_pos[id].lerp(unit.pos, minf(delta * 15.0, 1.0))
		var nodes: Dictionary = _unit_nodes[id]
		nodes.root.position = _to_3d(_drawn_pos(id))
		nodes.ring.visible = id in selected_units


func _make_unit_node(unit: Dictionary) -> Dictionary:
	var root := Node3D.new()
	add_child(root)
	var disc := CylinderMesh.new()
	disc.top_radius = 0.28
	disc.bottom_radius = 0.28
	disc.height = 0.02
	var base := MeshInstance3D.new()
	base.mesh = disc
	base.material_override = _flat_material(game.players[unit.owner].color)
	base.position.y = 0.02
	root.add_child(base)
	var torus := TorusMesh.new()
	torus.inner_radius = 0.3
	torus.outer_radius = 0.36
	var ring := MeshInstance3D.new()
	ring.mesh = torus
	ring.material_override = _flat_material(Color.WHITE)
	ring.position.y = 0.03
	root.add_child(ring)
	_add_sprite(root, unit.type, Vector2.ZERO, Units.TYPES[unit.type].SIZE)
	return {"root": root, "ring": ring}


## Where a unit appears. On a settlement it stands in front, so both can be seen.
func _drawn_pos(id: int) -> Vector2:
	var pos: Vector2 = _shown_pos.get(id, game.units[id].pos)
	var cell := Hex.cell_at(pos)
	for settlement in game.settlements.values():
		if settlement.cell == cell:
			return pos + Vector2(0, 0.35)
	if game.turret_at(cell) >= 0:
		return pos + Vector2(0, 0.35)
	return pos


# --- Mouse and keyboard -------------------------------------------------------

## The spot on the ground under a point of the screen.
func _ground_under(screen: Vector2) -> Vector2:
	var origin := _camera.project_ray_origin(screen)
	var ray := _camera.project_ray_normal(screen)
	var hit := origin - ray * (origin.y / ray.y)
	return Vector2(hit.x, hit.z)


func _cell_under(screen: Vector2) -> Vector2i:
	return Hex.cell_at(_ground_under(screen))


## Where the middle of a sprite standing at "pos" appears on the screen.
func _screen_of(pos: Vector2) -> Vector2:
	return _camera.unproject_position(_to_3d(pos, 0.3))


## Roughly how many screen pixels half a hex covers near "pos".
func _screen_radius(pos: Vector2) -> float:
	return _screen_of(pos).distance_to(_screen_of(pos + Vector2(0.45, 0)))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse: Vector2 = event.position
		# Clicks on the bars must not reach the map hidden behind them.
		if event.pressed and _over_bar(mouse):
			return
		if _build_mode and event.button_index == MOUSE_BUTTON_LEFT:
			# Whether this drag adds or removes is set by the side it starts on.
			_painting = not _planned.has(_side_under(mouse)) if event.pressed else null
			if event.pressed:
				_paint(mouse)
		elif _build_mode and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_set_build_mode(false)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				# If the menu was open, this click only closes it. (The menu's choice is
				# forgotten at the end of the frame, so it is still set here.)
				if menu_settler < 0 and selected_cell == null and menu_turret < 0:
					_drag_start = mouse
			elif _drag_start != null:
				_select(Rect2(_drag_start, mouse - _drag_start).abs())
				_drag_start = null
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_right_click(mouse)
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN,
				MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			_scroll(event)
	elif event is InputEventPanGesture:
		# Two fingers on a track pad.
		_pan(event.delta * PAN_PER_GESTURE)
	elif event is InputEventMagnifyGesture:
		# Pinching.
		_zoom = clampf(_zoom / event.factor, ZOOM_MIN, ZOOM_MAX)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
		# The scroll wheel is being held down as the mouse moves.
		_drag_camera(event.position - event.relative, event.position)
	elif event is InputEventMouseMotion and _build_mode and _painting != null \
			and event.button_mask & MOUSE_BUTTON_MASK_LEFT and not _over_bar(event.position):
		# While dragging, only take a side the mouse is really on, not one it is
		# merely nearest to while crossing the middle of a hex.
		var side := _side_under(event.position)
		var middle := (Hex.center(side[0]) + Hex.center(side[1])) / 2.0
		if _ground_under(event.position).distance_to(middle) < 0.25:
			_paint(event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE and _build_mode:
			_set_build_mode(false)
		elif event.keycode == KEY_ENTER and _build_mode:
			_confirm_walls()
		elif event.keycode == KEY_E:
			_economy_button.button_pressed = not _economy_button.button_pressed
		elif event.keycode == KEY_B:
			_toggle_build()
		elif event.keycode == KEY_ESCAPE and _build_tab.visible:
			_close_build_tab()
		elif event.keycode == KEY_ESCAPE and _economy_button.button_pressed:
			_economy_button.button_pressed = false
		elif event.keycode == KEY_ESCAPE:
			selected_units = []
			selected_settlement = -1
		elif event.keycode == KEY_1 and selected_settlement >= 0:
			game.request_train.rpc_id(1, selected_settlement, "warrior")
		elif event.keycode == KEY_2 and selected_settlement >= 0:
			game.request_train.rpc_id(1, selected_settlement, "settler")


## Left button. Clicking your unit selects it. With units selected, clicking anywhere
## else (settlements too) sends them there; with none, it can select a settlement. Dragging a box selects the units inside it.
## "box" is in screen pixels.
func _select(box: Rect2) -> void:
	var me := game.my_index()
	var is_click := box.size.length() < 6.0
	if _pending_unit != "" and is_click and _build_tab.visible:
		# Choosing where to train: a click on one of your settlements picks it.
		for id in _my_settlements():
			var middle := Hex.center(game.settlements[id].cell)
			if _cell_under(box.position) == game.settlements[id].cell \
					or _screen_of(middle).distance_to(box.position) < _screen_radius(middle):
				_train_at(id)
		return
	var previous := selected_units
	selected_units = []
	selected_settlement = -1
	for id in game.units:
		if game.units[id].owner != me:
			continue
		var pos := _drawn_pos(id)
		var clicked := is_click and _screen_of(pos).distance_to(box.position) < _screen_radius(pos)
		if clicked or (not is_click and box.has_point(_screen_of(pos))):
			selected_units.append(id)
			if is_click:
				return
	if is_click:
		var target := _cell_under(box.position)
		for id in game.settlements:
			var settlement: Dictionary = game.settlements[id]
			var middle := Hex.center(settlement.cell)
			# Accept a click on the settlement's hex or on its picture.
			if _cell_under(box.position) != settlement.cell \
					and _screen_of(middle).distance_to(box.position) >= _screen_radius(middle):
				continue
			if not previous.is_empty():
				target = settlement.cell  # units are selected, so go there instead
			elif settlement.owner == me:
				selected_settlement = id
		# None of your units was clicked, so it's an order to move there.
		if not previous.is_empty():
			game.request_move.rpc_id(1, previous, target)  # and they are deselected


## Blinks the income a few times, so a new payout is noticed.
func _flash_income() -> void:
	var tween := _income_label.create_tween().set_loops(3)
	tween.tween_property(_income_label, "modulate", Color(1.0, 0.8, 0.1), 0.15)
	tween.tween_property(_income_label, "modulate", Color.WHITE, 0.25)


func _update_info() -> void:
	var me := game.my_index()
	var player := game.players[me]
	_account = game.run_market()[me]
	_gold_label.text = "%d" % player.gold
	_income_label.text = "+%.1f" % player.income
	var made := game.production_of(me)
	var people := game.population_of(me)
	for i in _made_labels.size():
		_made_labels[i].text = str(roundi(made[i]))
		_made_labels[i].add_theme_color_override("font_color",
				Color("8fd694") if made[i] >= people * Citizen.NEEDS[i] - 0.001 else Color("e07a6f"))
	if game.payouts != _flashed_payouts:
		_flashed_payouts = game.payouts
		_flash_income()
	_tax_label.text = "Tax %d%%  (work %d%%)" % [roundi(player.tax * 100), roundi((1.0 - player.tax) * 100)]
	_update_market()
	_update_rivals()
	_update_trade_table()
	_update_victory()
	var happiness := game.players[me].happiness
	_happiness_bar.value = happiness
	_happiness_bar.get_node("Mood").text = "Happiness %d" % roundi(happiness)
	if happiness >= Citizen.CONTENT:
		_happiness_fill.bg_color = Color("3f8f4a")  # growing
	elif happiness >= Citizen.UNHAPPY:
		_happiness_fill.bg_color = Color("a8862c")  # steady
	elif happiness >= Citizen.MISERABLE:
		_happiness_fill.bg_color = Color("b5622a")  # making less
	else:
		_happiness_fill.bg_color = Color("a83a32")  # leaving
	_countdown.text = "Citizens %d/%d    Hexes %d/%d    Next in %d s" % [
			game.population_of(me), VictorySettings.POPULATION,
			game.territory()[me], VictorySettings.TERRITORY, ceili(game.time_to_collect)]
	var lines := []
	var mouse := get_viewport().get_mouse_position()
	var hovered := _cell_under(mouse)
	if not _over_bar(mouse) and game.map.in_bounds(hovered):
		var tile := game.map.tile_at(hovered)
		var owner_name := "nobody"
		if tile.owner != Tile.NO_OWNER:
			owner_name = "you" if tile.owner == me else PlayerSettings.NAMES[tile.owner]
		lines.append("Each worker makes %s    Owner: %s" % [_amount_text(game.yields_at(hovered)), owner_name])
		if hovered == game.mine.cell:
			lines.append("Gold mine: %d miners, %d gold. It buys what the countries have left over." % [game.mine.miners, roundi(game.mine.gold)])
		if game.buildings.has(hovered):
			lines.append(WorkBuildings.NAMES[tile.terrain])
		if tile.owner != Tile.NO_OWNER:
			lines.append("Workers %d / %d" % [game.workers_on(hovered), Citizen.PER_HEX])
		for id in game.settlements:
			var settlement: Dictionary = game.settlements[id]
			if settlement.cell == hovered:
				lines.append("Settlement HP %d / %d" % [ceili(settlement.hp), Settlement.HP])
				lines.append("Citizens %d / %d" % [game.citizens_of(id).size(), game.capacity_of(id)])
		var turret_id := game.turret_at(hovered)
		if turret_id >= 0:
			var left: float = game.turrets[turret_id].time_left
			lines.append("Turret" if left <= 0.0 else "Building turret... %d s" % ceili(left))
	if selected_settlement >= 0:
		var settlement: Dictionary = game.settlements[selected_settlement]
		if settlement.training != "":
			lines.append("Training %s... %d s" % [settlement.training, ceili(settlement.time_left)])
		else:
			for i in 2:
				var type: String = ["warrior", "settler"][i]
				lines.append("[%d] Train %s (%d gold)" % [i + 1, type, game.train_cost(me, type)])
	elif selected_units.any(func(id): return game.units[id].type == "settler"):
		lines.append("Right click the settler to build a settlement")
	_info.text = "\n".join(lines)
	_info_panel.visible = not lines.is_empty()


## Turns amounts of [oil, wood, stone, cows] into text, leaving out the zeros.
func _amount_text(amounts) -> String:
	var parts := []
	for i in amounts.size():
		if amounts[i] > 0:
			parts.append("%d %s" % [amounts[i], ResourceTypes.NAMES[i].to_lower()])
	return "nothing" if parts.is_empty() else ", ".join(parts)


## A health bar above "pos", shown only once something has been hurt.
func _draw_health(pos: Vector2, health: float) -> void:
	if health >= 1.0:
		return
	var width := _screen_radius(pos) * 1.6
	var top := _screen_of(pos) + Vector2(-width / 2, -width * 0.7)
	_overlay.draw_rect(Rect2(top, Vector2(width, 5)), Color.BLACK)
	_overlay.draw_rect(Rect2(top, Vector2(width * maxf(health, 0.0), 5)), Color.GREEN)


## Faint numbers in the middle of each hex: what one worker makes there, doubled once
## it has a work building. Poor hexes are white and rich ones blue. They fade out as you zoom away.
func _draw_richness() -> void:
	var size := _overlay.size
	var corners := [Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)].map(_ground_under)
	var area := Rect2(corners[0], Vector2.ZERO)
	for corner in corners:
		area = area.expand(corner)
	area = area.grow(0.6)
	var font := ThemeDB.fallback_font
	for cell in _all_cells():
		var middle := Hex.center(cell)
		if not area.has_point(middle) or not game.map.is_land(cell):
			continue
		var radius := _screen_radius(middle)
		if radius < 12.0:
			return  # too far out to read; the rest are as far or further
		var amount: int = roundi(game.yields_at(cell)[game.map.terrain_at(cell)])
		# The colour goes by the hex itself, so a building doesn't change it.
		var richness := float(game.map.tile_at(cell).richness - Citizen.RICHNESS_MIN) \
				/ (Citizen.RICHNESS_MAX - Citizen.RICHNESS_MIN)
		var color := Color(1, 1, 1, 0.5).lerp(Color(0.3, 0.62, 1.0, 0.85), richness)
		var font_size := clampi(roundi(radius * 0.5), 10, 20)
		var on_ground := _camera.unproject_position(_to_3d(middle))  # the hex's own middle
		var at := on_ground + Vector2(-30, font_size * 0.35)
		_overlay.draw_string_outline(font, at, str(amount), HORIZONTAL_ALIGNMENT_CENTER, 60, font_size, 3, Color(0, 0, 0, color.a * 0.6))
		_overlay.draw_string(font, at, str(amount), HORIZONTAL_ALIGNMENT_CENTER, 60, font_size, color)


func _draw_overlay() -> void:
	_draw_richness()
	var above := _screen_of(Hex.center(game.mine.cell)) + Vector2(0, -_screen_radius(Hex.center(game.mine.cell)) * 1.6)
	var text := "Gold mine  %d" % game.mine.miners
	_overlay.draw_string(ThemeDB.fallback_font, above + Vector2(-60, 0), text, HORIZONTAL_ALIGNMENT_CENTER, 120, 16, Color("e8d36a"))
	# A line under each walking icon, in the colour of the country that sells.
	for caravan in _caravans:
		if caravan.sprite.visible:
			_overlay.draw_line(_screen_of(caravan.from), _screen_of(caravan.to),
					Color(caravan.color, 0.55), 2.0)
	for id in game.units:
		var unit: Dictionary = game.units[id]
		_draw_health(_drawn_pos(id), unit.hp / Units.TYPES[unit.type].HP)
	for zombie in game.zombies.values():
		_draw_health(zombie.pos, zombie.hp / Zombie.HP)
	for settlement in game.settlements.values():
		_draw_health(Hex.center(settlement.cell), settlement.hp / Settlement.HP)
	for wall in game.walls.values():
		_draw_health((Hex.center(wall.a) + Hex.center(wall.b)) / 2.0, wall.hp / Walls.HP)

	if _drag_start != null:
		var mouse := get_viewport().get_mouse_position()
		_overlay.draw_rect(Rect2(_drag_start, mouse - _drag_start).abs(), Color.WHITE, false, 1.0)
