class_name WorkshopCalloutOverlay
extends Control

## Live 3D-Projected Callout Leader Lines for the Hangar Workshop:
##   - Projects real 3D anchor nodes (thrusters, front tool, LEDs, sonar, tether lug) via Camera3D.unproject_position().
##   - Draws thin ice-blue/cyan elbow leader lines + glowing anchor dots + clickable pill cards.
##   - Auto-resolves vertical overlap per side and stays safely inside the center 3D gap between side panels.

signal callout_clicked(tab_key: String, cam_key: String)

var _cam: Camera3D = null
var _items: Array[Dictionary] = []
var _hit_rects: Array[Dictionary] = []
var _hovered_id: String = ""
var _safe_left_x: float = 340.0
var _safe_right_x: float = 1260.0
var _safe_top_y: float = 128.0
var _safe_bottom_y: float = 840.0
var _active_tab_key: String = ""


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_PASS
	focus_mode = Control.FOCUS_NONE


func set_camera(cam: Camera3D) -> void:
	_cam = cam


func set_safe_bounds(left_x: float, right_x: float, top_y: float, bottom_y: float) -> void:
	_safe_left_x = left_x
	_safe_right_x = right_x
	_safe_top_y = top_y
	_safe_bottom_y = bottom_y


func set_active_tab(tab_key: String) -> void:
	_active_tab_key = tab_key
	queue_redraw()


func set_items(items: Array[Dictionary]) -> void:
	_items = items
	queue_redraw()


func _has_point(p: Vector2) -> bool:
	if not visible:
		return false
	for hr in _hit_rects:
		if (hr["rect"] as Rect2).has_point(p):
			return true
	return false


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var new_hov: String = ""
		for hr in _hit_rects:
			if (hr["rect"] as Rect2).has_point(mm.position):
				new_hov = str(hr["id"])
				break
		if new_hov != _hovered_id:
			_hovered_id = new_hov
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not _hovered_id.is_empty() else Control.CURSOR_ARROW
			queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			for hr in _hit_rects:
				if (hr["rect"] as Rect2).has_point(mb.position):
					callout_clicked.emit(str(hr["tab_key"]), str(hr["cam_key"]))
					accept_event()
					return


func _process(_delta: float) -> void:
	if visible and _cam != null and not _items.is_empty():
		queue_redraw()


func _draw() -> void:
	_hit_rects.clear()
	if not visible or _cam == null or _items.is_empty():
		return
	var fnt: Font = CockpitTheme.get_ui_font()
	if fnt == null:
		fnt = ThemeDB.fallback_font
	if fnt == null:
		return
	var gap_w: float = _safe_right_x - _safe_left_x
	if gap_w < 380.0:
		return

	var left_list: Array[Dictionary] = []
	var right_list: Array[Dictionary] = []
	var mid_x: float = (_safe_left_x + _safe_right_x) * 0.5

	for it in _items:
		var wp: Vector3 = it.get("world_pos", Vector3.ZERO) as Vector3
		if _cam.is_position_behind(wp):
			continue
		var sp: Vector2 = _cam.unproject_position(wp)
		var side: String = str(it.get("side", "auto"))
		if side == "auto":
			side = "left" if sp.x < mid_x else "right"
		var rec := it.duplicate()
		rec["screen_pt"] = sp
		rec["card_y"] = clampf(sp.y + float(it.get("y_bias", -18.0)), _safe_top_y + 12.0, _safe_bottom_y - 54.0)
		if side == "left":
			left_list.append(rec)
		else:
			right_list.append(rec)

	_spread_cards_vertical(left_list, 56.0)
	_spread_cards_vertical(right_list, 56.0)

	var card_w: float = clampf(gap_w * 0.23, 152.0, 206.0)
	var card_h: float = 42.0

	for rec in left_list:
		var cx: float = _safe_left_x + 14.0
		_draw_single_callout(fnt, rec, Vector2(cx, float(rec["card_y"])), Vector2(card_w, card_h), true)
	for rec in right_list:
		var cx: float = _safe_right_x - card_w - 14.0
		_draw_single_callout(fnt, rec, Vector2(cx, float(rec["card_y"])), Vector2(card_w, card_h), false)


func _spread_cards_vertical(list: Array[Dictionary], min_sep: float) -> void:
	if list.size() < 2:
		return
	list.sort_custom(func(a: Dictionary, b: Dictionary): return float(a["card_y"]) < float(b["card_y"]))
	for i in range(1, list.size()):
		var prev_y: float = float(list[i - 1]["card_y"])
		var cur_y: float = float(list[i]["card_y"])
		if cur_y - prev_y < min_sep:
			list[i]["card_y"] = prev_y + min_sep
	# Push back up if bottom overflowed
	var max_y: float = _safe_bottom_y - 48.0
	var last_i: int = list.size() - 1
	if float(list[last_i]["card_y"]) > max_y:
		list[last_i]["card_y"] = max_y
		for i in range(last_i - 1, -1, -1):
			var next_y: float = float(list[i + 1]["card_y"])
			if next_y - float(list[i]["card_y"]) < min_sep:
				list[i]["card_y"] = maxf(_safe_top_y + 8.0, next_y - min_sep)


func _draw_single_callout(fnt: Font, rec: Dictionary, card_pos: Vector2, card_sz: Vector2, is_left: bool) -> void:
	var id_s: String = str(rec.get("id", ""))
	var num_s: String = str(rec.get("num", "1"))
	var title_s: String = str(rec.get("title", ""))
	var sub_s: String = str(rec.get("subtitle", ""))
	var tab_k: String = str(rec.get("tab_key", ""))
	var cam_k: String = str(rec.get("cam_key", "CamAnchor_Overview"))
	var anchor_pt: Vector2 = rec["screen_pt"] as Vector2
	var is_hov: bool = (id_s == _hovered_id)
	var is_act: bool = (not _active_tab_key.is_empty() and tab_k == _active_tab_key)

	var accent_col: Color = CockpitTheme.OCEAN_GOLD_BRIGHT if (is_hov or is_act) else CockpitTheme.OCEAN_CYAN
	var line_col := Color(accent_col.r, accent_col.g, accent_col.b, 0.90 if (is_hov or is_act) else 0.68)
	var rect := Rect2(card_pos, card_sz)

	var exit_pt := Vector2(rect.end.x if is_left else rect.position.x, rect.position.y + rect.size.y * 0.5)
	var elbow_x: float = exit_pt.x + (24.0 if is_left else -24.0)
	if is_left:
		elbow_x = minf(elbow_x, anchor_pt.x - 10.0)
	else:
		elbow_x = maxf(elbow_x, anchor_pt.x + 10.0)
	var elbow_pt := Vector2(elbow_x, exit_pt.y)

	# Leader lines
	draw_line(exit_pt, elbow_pt, line_col, 1.5, true)
	draw_line(elbow_pt, anchor_pt, line_col, 1.5, true)

	# Glowing anchor ring on real 3D part
	draw_circle(anchor_pt, 5.5 if is_hov else 4.2, Color(accent_col.r, accent_col.g, accent_col.b, 0.25))
	draw_circle(anchor_pt, 2.8, accent_col)
	draw_arc(anchor_pt, 6.2, 0.0, TAU, 18, line_col, 1.1, true)

	# Glass pill card
	var bg_col := Color(0.06, 0.12, 0.19, 0.88) if not is_hov else Color(0.10, 0.19, 0.28, 0.95)
	draw_rect(rect, bg_col, true)
	draw_rect(rect, Color(accent_col.r, accent_col.g, accent_col.b, 0.92 if (is_hov or is_act) else 0.55), false, 1.2)
	# Vertical accent bar on anchor-facing edge
	var bar_x: float = rect.end.x - 2.5 if is_left else rect.position.x
	draw_rect(Rect2(bar_x, rect.position.y, 2.5, rect.size.y), accent_col, true)

	var txt_col := Color(0.95, 0.98, 1.0, 1.0)
	var sub_col := CockpitTheme.OCEAN_TEXT_DIM
	var head_line: String = "[%s] %s" % [num_s, title_s]
	draw_string(fnt, Vector2(rect.position.x + 9.0, rect.position.y + 17.0), head_line, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 18.0, 11, txt_col)
	if not sub_s.is_empty():
		draw_string(fnt, Vector2(rect.position.x + 9.0, rect.position.y + 33.0), sub_s, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 18.0, 10, sub_col)

	_hit_rects.append({"id": id_s, "rect": rect, "tab_key": tab_k, "cam_key": cam_k})
