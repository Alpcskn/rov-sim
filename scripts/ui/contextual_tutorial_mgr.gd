class_name ContextualTutorialManager
extends CanvasLayer

## Non-blocking contextual corner tutorial cards synchronized via GameSession prefs:
##   - Delegates persistence exclusively to GameSession (single source of truth for player_prefs.json)
##   - Pauses tutorial triggers whenever any modal/overlay is open.
##   - Triggers subtle Turkish tips once per gameplay milestone without pausing the dive.

signal prefs_changed(prefs: Dictionary)

const TUTORIAL_CARDS: Dictionary = {
	"first_drive": {
		"title": "İlk Sürüş Kontrolleri",
		"body": "[W/S/A/D] ile yatay hareket edin, [Space/Shift] ile dalıp çıkın, [Q/E] ile dönün. Hız hassasiyetini üst bardaki %25–%100 ile ayarlayın.",
	},
	"first_akin": {
		"title": "AKIN-6 Sprint",
		"body": "[W/S] ile ileri ve geri gidin. [A/D] veya [Q/E] ile dönün. [Boşluk] ile yükselin, [Shift] ile dalın. Dar yerlerde üst bardan gücü azaltın.",
	},
	"first_articulated_arm": {
		"title": "5 eksenli kol",
		"body": "[F2] ile yakın kameraya geçin. Tabanı [A/D], omzu [Boşluk/Shift], dirseği [W/S], bileği [Q/E] ile yönetin. [F] ile tutup bırakın. [Home] kolu merkezler.",
	},
	"first_gripper": {
		"title": "Newton Kıskaç Kullanımı",
		"body": "Çeneleri numunenin üst tutamağına hizalayın. Kavrama uyarısı çıkınca [F] ile tutun. Tekrar [F] ile bırakın. Vanalara da [F] ile müdahale edebilirsiniz.",
	},
	"first_lift_bag": {
		"title": "Kaldırma Balonu (+22 kgf)",
		"body": "Yüke 2,2 m yaklaşın ve [F] ile balonu şişirin. Bir engele takılırsa açık tarafa geçin, [F] tuşunu bırakıp tekrar basılı tutarak yükü yana çekin.",
	},
	"first_brush_cutter": {
		"title": "Fırça & Hayalet Ağ Kesici",
		"body": "Temizleme fırçasıyla yosunlu kaynak yüzeyine [F] basılı tutun. Hayalet ağ veya dolanan pervane için Ağ Kesici ile [F] basın.",
	},
	"first_dock": {
		"title": "Ana Kalkış / İkmal Bölgesi",
		"body": "Bakım ve şarj için [H] tuşunu 3 saniye basılı tutun. Ekipman değişikliği için atölyeye dönün.",
	},
	"first_dark_water": {
		"title": "Karanlık / Bulanık Su Uyarısı",
		"body": "Görüş düştü! [L] ile LED fener gücünü ayarlayın (aşırı ışık yansıma yapar), [I] ile ISP/NVG açın veya Ping360 sonarı takip edin.",
	},
}

var tutorials_enabled: bool = true
var world_markers_enabled: bool = true
var battery_drain_scale: float = 1.0
var completed_tutorials: Array[String] = []
var any_modal_open: bool = false
var modal_open_check: Callable = Callable()

var _active_id: String = ""
var _auto_hide_timer: float = 0.0
var _drive_hint_delay: float = 0.0

var _card: PanelContainer
var _title_lbl: Label
var _body_lbl: Label
var _gs_connected: bool = false


func _ready() -> void:
	layer = 28
	_connect_game_session()
	load_prefs()
	_build_ui()


func _get_game_session() -> Node:
	if is_inside_tree():
		return get_node_or_null("/root/GameSession")
	return null


func _connect_game_session() -> void:
	if _gs_connected:
		return
	var gs: Node = _get_game_session()
	if gs == null:
		return
	if gs.has_signal("prefs_changed"):
		if not gs.is_connected("prefs_changed", _on_session_prefs_changed):
			gs.connect("prefs_changed", _on_session_prefs_changed)
		_gs_connected = true
	elif gs.has_signal("session_updated"):
		if not gs.is_connected("session_updated", _on_session_updated):
			gs.connect("session_updated", _on_session_updated)
		_gs_connected = true


func _on_session_prefs_changed(prefs: Dictionary) -> void:
	_apply_prefs_dict(prefs)
	prefs_changed.emit(get_prefs_dict())


func _on_session_updated() -> void:
	load_prefs()


func _process(delta: float) -> void:
	if _auto_hide_timer > 0.0:
		_auto_hide_timer = maxf(0.0, _auto_hide_timer - delta)
		if _auto_hide_timer <= 0.0:
			dismiss_active()


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = CockpitTheme.get_theme()
	add_child(root)

	_card = PanelContainer.new()
	_card.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_card.offset_left = 16.0
	_card.offset_top = 60.0
	_card.offset_right = 342.0
	_card.offset_bottom = 172.0
	_card.visible = false
	_card.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_OBSIDIAN, CockpitTheme.GREEN_MID, 1, 7, 10))
	root.add_child(_card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	_card.add_child(vb)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	vb.add_child(hdr)

	var badge := Label.new()
	badge.text = "ℹ REHBER"
	badge.add_theme_font_size_override("font_size", 10)
	badge.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT)
	hdr.add_child(badge)

	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.add_theme_font_size_override("font_size", 12)
	_title_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_PRIMARY)
	hdr.add_child(_title_lbl)

	var btn_ok := Button.new()
	btn_ok.text = "Anladım"
	btn_ok.focus_mode = Control.FOCUS_NONE
	btn_ok.add_theme_font_size_override("font_size", 10)
	CockpitTheme.style_action_button(btn_ok, "slate")
	btn_ok.pressed.connect(dismiss_active)
	hdr.add_child(btn_ok)

	_body_lbl = Label.new()
	_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_lbl.add_theme_font_size_override("font_size", 11)
	_body_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	vb.add_child(_body_lbl)


func get_prefs_dict() -> Dictionary:
	return {
		"tutorials_enabled": tutorials_enabled,
		"world_markers_enabled": world_markers_enabled,
		"battery_drain_scale": battery_drain_scale,
		"completed_tutorials": completed_tutorials.duplicate(),
	}


func _apply_prefs_dict(d: Dictionary) -> void:
	tutorials_enabled = bool(d.get("tutorials_enabled", true))
	world_markers_enabled = bool(d.get("world_markers_enabled", true))
	var sc: float = float(d.get("battery_drain_scale", 1.0))
	battery_drain_scale = 8.0 if sc >= 6.0 else (4.0 if sc >= 2.5 else 1.0)
	completed_tutorials.clear()
	var comp_v: Variant = d.get("completed_tutorials", [])
	if comp_v is Array:
		for item in (comp_v as Array):
			var sid: String = str(item)
			if not sid.is_empty() and not completed_tutorials.has(sid):
				completed_tutorials.append(sid)
	if not tutorials_enabled:
		dismiss_active(false)


func _is_custom_prefs_path(path: String) -> bool:
	return not path.is_empty() and path != "user://player_prefs.json"


func load_prefs(path: String = "") -> bool:
	if _is_custom_prefs_path(path):
		if not FileAccess.file_exists(path):
			return false
		var fa := FileAccess.open(path, FileAccess.READ)
		if fa == null:
			return false
		var parsed: Variant = JSON.parse_string(fa.get_as_text())
		if not (parsed is Dictionary):
			return false
		_apply_prefs_dict(parsed as Dictionary)
		return true
	var gs: Node = _get_game_session()
	if gs == null:
		return false
	if gs.has_method("get_pref"):
		var d := {
			"tutorials_enabled": gs.call("get_pref", "tutorials_enabled", true),
			"world_markers_enabled": gs.call("get_pref", "world_markers_enabled", true),
			"battery_drain_scale": gs.call("get_pref", "battery_drain_scale", 1.0),
			"completed_tutorials": gs.call("get_pref", "completed_tutorials", []),
		}
		_apply_prefs_dict(d)
		return true
	_apply_prefs_dict({
		"tutorials_enabled": gs.get("tutorials_enabled"),
		"world_markers_enabled": gs.get("world_markers_enabled"),
		"battery_drain_scale": gs.get("battery_drain_scale"),
		"completed_tutorials": gs.get("completed_tutorials"),
	})
	return true


func save_prefs(path: String = "") -> Error:
	if _is_custom_prefs_path(path):
		var fa := FileAccess.open(path, FileAccess.WRITE)
		if fa == null:
			return FileAccess.get_open_error()
		fa.store_string(JSON.stringify(get_prefs_dict(), "\t"))
		return OK
	var gs: Node = _get_game_session()
	if gs == null:
		return OK
	var d: Dictionary = get_prefs_dict()
	if gs.has_method("set_pref"):
		for k in d.keys():
			gs.call("set_pref", k, d[k])
		return OK
	gs.set("tutorials_enabled", tutorials_enabled)
	gs.set("world_markers_enabled", world_markers_enabled)
	gs.set("battery_drain_scale", battery_drain_scale)
	gs.set("completed_tutorials", completed_tutorials.duplicate())
	if gs.has_method("save_prefs"):
		gs.call("save_prefs")
	return OK


func set_tutorials_enabled(enabled: bool, path: String = "") -> void:
	tutorials_enabled = enabled
	if not enabled:
		dismiss_active(false)
	save_prefs(path)
	prefs_changed.emit(get_prefs_dict())


func set_world_markers_enabled(enabled: bool, path: String = "") -> void:
	world_markers_enabled = enabled
	save_prefs(path)
	prefs_changed.emit(get_prefs_dict())


func set_battery_drain_scale(scale_val: float, path: String = "") -> void:
	battery_drain_scale = 8.0 if scale_val >= 6.0 else (4.0 if scale_val >= 2.5 else 1.0)
	save_prefs(path)
	prefs_changed.emit(get_prefs_dict())


func reset_tutorials(path: String = "") -> void:
	completed_tutorials.clear()
	_drive_hint_delay = 0.0
	dismiss_active(false)
	save_prefs(path)
	prefs_changed.emit(get_prefs_dict())


func is_completed(tut_id: String) -> bool:
	return completed_tutorials.has(tut_id)


func get_active_tutorial_id() -> String:
	return _active_id


func try_trigger(tut_id: String, path: String = "") -> bool:
	if not tutorials_enabled or _is_modal_blocking():
		return false
	if not TUTORIAL_CARDS.has(tut_id):
		return false
	if completed_tutorials.has(tut_id):
		return false
	if not _active_id.is_empty():
		return false
	var card_d: Dictionary = TUTORIAL_CARDS[tut_id] as Dictionary
	_active_id = tut_id
	completed_tutorials.append(tut_id)
	_auto_hide_timer = 11.0
	if _title_lbl != null:
		_title_lbl.text = str(card_d["title"])
	if _body_lbl != null:
		_body_lbl.text = str(card_d["body"])
	if _card != null:
		_card.visible = true
	save_prefs(path)
	return true


func _is_modal_blocking() -> bool:
	if any_modal_open:
		return true
	if modal_open_check.is_valid():
		return bool(modal_open_check.call())
	return false


func set_top_offset(top_px: float) -> void:
	if _card != null:
		_card.offset_top = top_px
		_card.offset_bottom = top_px + 112.0


func dismiss_active(_unused: bool = true) -> void:
	_active_id = ""
	_auto_hide_timer = 0.0
	if _card != null:
		_card.visible = false


func evaluate_context(
	dt: float,
	rov: ROVVehicle,
	tool_mgr: ROVToolManager,
	world: UnderwaterWorld,
	hazards: HazardsManager,
	dive_active: bool,
	modal_open: bool = false
) -> void:
	if not dive_active or not tutorials_enabled or rov == null or modal_open or _is_modal_blocking():
		return
	if not _active_id.is_empty():
		return

	_drive_hint_delay += dt
	var drive_card := "first_akin" if rov.mixer.akin_steering else "first_drive"
	if _drive_hint_delay >= 0.8 and try_trigger(drive_card):
		return

	if world != null and world.is_in_dock_zone(rov.global_position):
		if rov.battery_percent < 95.0 or rov.damage.has_any_damage():
			if try_trigger("first_dock"):
				return

	if world != null:
		var in_dark: bool = (world.env_profile == UnderwaterWorld.EnvironmentProfile.NIGHT_DIVE) or (world.env_profile == UnderwaterWorld.EnvironmentProfile.TURBID_LAKE) or (hazards != null and hazards.is_inside_dark_interior(rov.global_position)) or (rov.global_position.y < -18.0)
		if in_dark and try_trigger("first_dark_water"):
			return

	if tool_mgr != null and rov.config != null:
		var ftool: String = rov.config.get_front_tool_id()
		if ftool == "newton" or ftool == "heavy_arm_5dof":
			if world != null and not world.get_nearest_interactable_prompt(rov).is_empty():
				if try_trigger("first_articulated_arm" if ftool == "heavy_arm_5dof" else "first_gripper"):
					return
		elif ftool == "lift_bag" and hazards != null:
			if not hazards.get_nearest_salvage(rov.global_position, 2.8).is_empty():
				if try_trigger("first_lift_bag"):
					return
		elif (ftool == "cleaning_brush" or ftool == "rope_cutter") and hazards != null:
			var near_patch: bool = not hazards.get_nearest_biofouled_patch(rov.global_position, 2.2).is_empty()
			var near_net: bool = hazards.in_ghost_net_now
			if near_patch or near_net:
				if try_trigger("first_brush_cutter"):
					return
