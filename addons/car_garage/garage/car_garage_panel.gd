class_name CarGaragePanel
extends CanvasLayer
## The garage's screen: every part on the left, the chosen part on the right.

const INK := Color(0.90, 0.92, 0.94)
const DIM := Color(0.60, 0.64, 0.69)
const PLATE := Color(0.075, 0.085, 0.10, 0.93)
const LINE := Color(0.20, 0.225, 0.26)
const ACCENT := Color(1.0, 0.78, 0.22)

var garage: CarGarage

var _rows: Dictionary[StringName, Button] = {}
var _marks: Dictionary[StringName, Label] = {}
var _list: VBoxContainer
var _scroll: ScrollContainer
var _overall: Label
var _money: Label
var _view_buttons: Array[Button] = []
var _lift_button: Button
var _engine_button: Button
var _hood_button: Button
var _refit_button: Button
var _card: PanelContainer
var _title: Label
var _state: Label
var _about: Label
var _bar: ProgressBar
var _work: Button
var _repair: Button
var _replace: Button
var _note: Label
var _note_left := 0.0


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = _make_theme()
	add_child(root)
	_make_side(root)
	_make_card(root)
	_make_footer(root)


func _process(delta: float) -> void:
	if _note_left > 0.0:
		_note_left -= delta
		if _note_left <= 0.0:
			_note.text = ""


## Shows a short message for a few seconds.
func say(text: String) -> void:
	_note.text = text
	_note_left = 5.0


func refresh() -> void:
	if garage == null or not garage.is_open():
		return
	var state := garage.condition
	if _rows.is_empty():
		_make_rows()
	_overall.text = "Car condition %d%%" % roundi(state.overall() * 100.0)
	_money.text = str(garage.money_text.call()) if garage.money_text.is_valid() else ""
	for i in _view_buttons.size():
		_view_buttons[i].set_pressed_no_signal(garage.xray.mode == i)
	_lift_button.text = "Lower (L)" if garage.lifted else "Lift (L)"
	_engine_button.text = "Stop (E)" if garage.engine_running else "Start (E)"
	_hood_button.text = "Close (H)" if garage.hood_open else "Hood (H)"
	_hood_button.visible = garage.has_hood()
	var missing := 0
	for id in state.catalog:
		var fitted := state.is_fitted(id)
		missing += 0 if fitted else 1
		_marks[id].text = "%d%%" % roundi(state.condition(id) * 100.0) if fitted else "Off"
		_marks[id].modulate = CarXray.colour_of(state.condition(id)) if fitted else Color(0.45, 0.75, 1.0)
		_rows[id].set_pressed_no_signal(id == garage.selected)
		if id == garage.selected:
			_marks[id].modulate = Color(0.08, 0.07, 0.03)
	_refit_button.visible = missing > 0
	_refit_button.text = "Refit all %d parts" % missing if missing > 1 else "Refit the missing part"
	_show_card()


## Brings a part's row into view.
func reveal(id: StringName) -> void:
	if _rows.has(id):
		_scroll.ensure_control_visible.call_deferred(_rows[id])


func show_progress() -> void:
	var work := garage.work_status()
	_bar.visible = not work.is_empty()
	if work.is_empty():
		return
	_bar.value = work.share * 100.0
	_state.text = "%s %s" % ["Fitting" if work.fitting else "Removing",
			garage.condition.catalog[work.id].label.to_lower()]
	if work.left > 1:
		_state.text += ", %d to go" % work.left


func _show_card() -> void:
	var id := garage.selected
	_card.visible = id != &""
	if id == &"":
		return
	var state := garage.condition
	var info := state.catalog[id]
	var fitted := state.is_fitted(id)
	_title.text = info.label
	_about.text = info.about
	_state.text = "%d%%, %s" % [roundi(state.condition(id) * 100.0), "on the car" if fitted else "on the bench"]
	_repair.visible = not fitted
	_replace.visible = not fitted
	_repair.disabled = not state.can_repair(id)
	_repair.text = "Repair to %d%%   $%d" % [roundi(state.repair_limit(id) * 100.0), state.repair_cost(id)] \
			if state.can_repair(id) else "No repair needed" if state.condition(id) > 0.9 else "Past repair"
	_replace.text = "Buy new   $%d" % info.price
	if garage.is_working():
		_work.text = "Stop"
	elif fitted:
		var count := state.removal_plan(id).size()
		_work.text = "Remove" if count == 1 else "Remove, with %d in the way" % (count - 1)
	else:
		_work.text = "Fit"
	show_progress()


func _on_work_pressed() -> void:
	var id := garage.selected
	if garage.is_working():
		garage.stop_work()
	elif garage.condition.is_fitted(id):
		garage.remove_part(id)
	else:
		garage.fit_part(id)

#region Building

func _make_side(root: Control) -> void:
	var side := PanelContainer.new()
	side.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	side.offset_left = 16
	side.offset_top = 16
	side.offset_bottom = -16
	side.custom_minimum_size.x = 300
	root.add_child(side)
	var box := _column(side, 10)
	var head := HBoxContainer.new()
	box.add_child(head)
	_overall = _label(head, "", 18, INK)
	_overall.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_money = _label(head, "", 18, ACCENT)

	var views := HBoxContainer.new()
	box.add_child(views)
	for i in 3:
		var button := _button(views, ["Normal", "X-ray", "Deep X-ray"][i])
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func() -> void:
			garage.xray.mode = i as CarXray.Mode
			refresh())
		_view_buttons.append(button)

	var tools := HBoxContainer.new()
	box.add_child(tools)
	_lift_button = _button(tools, "Lift (L)")
	_lift_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lift_button.pressed.connect(func() -> void: garage.toggle_lift())
	_engine_button = _button(tools, "Start (E)")
	_engine_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_engine_button.pressed.connect(func() -> void: garage.toggle_engine())

	_hood_button = _button(tools, "Hood (H)")
	_hood_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hood_button.pressed.connect(func() -> void: garage.toggle_hood())

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 1)
	_scroll.add_child(_list)

	_refit_button = _button(box, "")
	_refit_button.pressed.connect(func() -> void: garage.fit_everything())
	var leave := _button(box, "Leave the garage")
	leave.pressed.connect(func() -> void: garage.close())


func _make_rows() -> void:
	var group := ""
	for id in garage.condition.catalog:
		var info := garage.condition.catalog[id]
		if info.group != group:
			group = info.group
			var heading := _label(_list, group, 13, DIM)
			heading.custom_minimum_size.y = 28
			heading.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		var row := _button(_list, info.label.get_slice(",", 0))
		row.toggle_mode = true
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_theme_stylebox_override(&"normal", _plate(Color.TRANSPARENT, Color.TRANSPARENT, 8, 4))
		row.pressed.connect(func() -> void:
			garage.select(id)
			refresh())
		row.mouse_entered.connect(func() -> void: garage.xray.hovered = id)
		row.mouse_exited.connect(func() -> void:
			if garage.is_open():
				garage.xray.hovered = &"")
		var mark := _label(row, "", 15, Color.WHITE)
		mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mark.offset_right = -14
		mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_rows[id] = row
		_marks[id] = mark


func _make_card(root: Control) -> void:
	_card = PanelContainer.new()
	_card.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_card.offset_top = 16
	_card.offset_right = -16
	_card.custom_minimum_size.x = 300
	root.add_child(_card)
	var box := _column(_card, 8)
	_title = _label(box, "", 20, INK)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_state = _label(box, "", 15, ACCENT)
	_state.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.custom_minimum_size.y = 6
	box.add_child(_bar)
	_about = _label(box, "", 15, DIM)
	_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_work = _button(box, "Remove")
	_work.pressed.connect(_on_work_pressed)
	_repair = _button(box, "")
	_repair.pressed.connect(func() -> void: garage.repair_part(garage.selected))
	_replace = _button(box, "")
	_replace.pressed.connect(func() -> void: garage.replace_part(garage.selected))
	_card.hide()


func _make_footer(root: Control) -> void:
	var foot := VBoxContainer.new()
	foot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	foot.grow_vertical = Control.GROW_DIRECTION_BEGIN
	foot.offset_left = 336
	foot.offset_right = -16
	foot.offset_bottom = -14
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(foot)
	_note = _label(foot, "", 17, ACCENT)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var help := _label(foot, "Click a part, then hold to unbolt or fit it.  Right-drag to look around, wheel to zoom, X for X-ray.", 14, INK)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for label: Label in [_note, help]:
		label.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.8))
		label.add_theme_constant_override(&"outline_size", 5)


func _column(parent: Control, gap: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", gap)
	parent.add_child(box)
	return box


func _label(parent: Control, text: String, size: int, colour: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override(&"font_size", size)
	label.add_theme_color_override(&"font_color", colour)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _button(parent: Control, text: String) -> Button:
	var button := Button.new()
	button.text = text
	# Keys drive the garage, so buttons must not keep the keyboard.
	button.focus_mode = Control.FOCUS_NONE
	parent.add_child(button)
	return button


func _make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 15
	theme.set_stylebox(&"panel", &"PanelContainer", _plate(PLATE, LINE, 14, 14))
	theme.set_stylebox(&"normal", &"Button", _plate(Color(0.15, 0.17, 0.20), LINE, 10, 6))
	theme.set_stylebox(&"hover", &"Button", _plate(Color(0.21, 0.24, 0.28), LINE, 10, 6))
	theme.set_stylebox(&"pressed", &"Button", _plate(ACCENT, ACCENT, 10, 6))
	theme.set_stylebox(&"hover_pressed", &"Button", _plate(ACCENT, ACCENT, 10, 6))
	theme.set_stylebox(&"disabled", &"Button", _plate(Color(0.10, 0.11, 0.13), LINE, 10, 6))
	theme.set_color(&"font_color", &"Button", INK)
	theme.set_color(&"font_hover_color", &"Button", Color.WHITE)
	theme.set_color(&"font_pressed_color", &"Button", Color(0.08, 0.07, 0.03))
	theme.set_color(&"font_hover_pressed_color", &"Button", Color(0.08, 0.07, 0.03))
	theme.set_color(&"font_disabled_color", &"Button", DIM)
	theme.set_stylebox(&"background", &"ProgressBar", _plate(Color(0.15, 0.17, 0.20), Color.TRANSPARENT, 0, 0))
	theme.set_stylebox(&"fill", &"ProgressBar", _plate(ACCENT, Color.TRANSPARENT, 0, 0))
	return theme


static func _plate(fill: Color, edge: Color, side: int, top: int) -> StyleBoxFlat:
	var plate := StyleBoxFlat.new()
	plate.bg_color = fill
	plate.border_color = edge
	plate.set_border_width_all(1)
	plate.set_corner_radius_all(3)
	plate.content_margin_left = side
	plate.content_margin_right = side
	plate.content_margin_top = top
	plate.content_margin_bottom = top
	return plate

#endregion
