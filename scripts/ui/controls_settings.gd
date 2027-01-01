class_name ControlsSettingsOverlay
extends CanvasLayer

## In-Game Keyboard & ArduSub/QGC Gamepad Control Remapping & Axis Calibration Overlay:
##   - Sub-tab 1: Keyboard Rebinding (interactive press-any-key listener, ESC cancels)
##   - Sub-tab 2: Gamepad / Joystick Rebinding + Live Twin-Stick Visualizer + Per-Axis Invert / Deadzone / Expo
##   - 1-Click Presets: [ArduSub / QGC Standart], [Klasik Oyun Profili], [Varsayılana Sıfırla]
##   - Auto-persists to user://controls_config.json

signal closed()

const InputCtrlRef := preload("res://scripts/core/input_controller.gd")

var _input_ctrl: Node = null
var _root: Control
var _pad_status_lbl: Label
var _listen_banner: PanelContainer
var _listen_lbl: Label
var _key_rows_box: VBoxContainer
var _joy_rows_box: VBoxContainer
var _axis_rows_box: VBoxContainer
var _stick_viz: Control
var _live_btns_lbl: Label
var _preset_opt: OptionButton
var _reset_confirm_dlg: ConfirmationDialog
var _mode_btns: Dictionary = {}
var _rp_guard_chk: CheckBox
var _axis_label_refs: Dictionary = {} # axis_id -> {"dz": Label, "ex": Label}

var _listening_action: String = ""
var _listening_mode: String = "" # "key" or "joy"


func _ready() -> void:
	layer = 48
	visible = false
	_build_ui()


func setup(ic: Node) -> void:
	_input_ctrl = ic
	if _input_ctrl != null:
		if not _input_ctrl.config_reloaded.is_connected(_refresh_all):
			_input_ctrl.config_reloaded.connect(_refresh_all)
		if _input_ctrl.has_signal("axis_param_changed") and not _input_ctrl.axis_param_changed.is_connected(_on_axis_param_changed):
			_input_ctrl.axis_param_changed.connect(_on_axis_param_changed)
	_refresh_all()


func _on_axis_param_changed(axis_name: String, dz: float, expo: float) -> void:
	if not _axis_label_refs.has(axis_name):
		return
	var refs: Dictionary = _axis_label_refs[axis_name] as Dictionary
	var dz_l: Label = refs.get("dz") as Label
	var ex_l: Label = refs.get("ex") as Label
	if is_instance_valid(dz_l):
		dz_l.text = "Ölü Bölge %.2f" % dz
	if is_instance_valid(ex_l):
		ex_l.text = "Expo %.2f" % expo


func open_overlay() -> void:
	visible = true
	_cancel_listening()
	_refresh_all()


func close_overlay() -> void:
	_cancel_listening()
	visible = false
	closed.emit()


func _process(_delta: float) -> void:
	if visible and _stick_viz != null:
		_stick_viz.queue_redraw()
		if _input_ctrl != null and _pad_status_lbl != null:
			var prof_txt: String = InputCtrlRef.get_profile_label(_input_ctrl.joy_profile)
			_pad_status_lbl.text = "%s  |  Aktif Profil: %s" % [_input_ctrl.active_gamepad_name, prof_txt]
		if _input_ctrl != null and _live_btns_lbl != null:
			var live: Dictionary = _input_ctrl.get_live_inputs_summary()
			if not bool(live["connected"]):
				_live_btns_lbl.text = "Canlı Giriş: Gamepad bağlı değil (Klavye + Fare aktif)"
			else:
				var btns: PackedStringArray = live["buttons"] as PackedStringArray
				var btn_txt: String = ", ".join(btns) if not btns.is_empty() else "—"
				var sh_txt: String = " [SHIFT AKTİF]" if bool(live["shift"]) else ""
				_live_btns_lbl.text = "Canlı Buton: %s  |  LT: %%%d  RT: %%%d%s" % [
					btn_txt,
					int(roundf(float(live["lt"]) * 100.0)),
					int(roundf(float(live["rt"]) * 100.0)),
					sh_txt,
				]


func _input(ev: InputEvent) -> void:
	if not visible or _listening_action.is_empty():
		return
	if ev is InputEventKey:
		var kev := ev as InputEventKey
		if kev.pressed and not kev.echo:
			if kev.keycode == KEY_ESCAPE:
				_cancel_listening()
			elif _listening_mode == "key":
				var kc: int = int(kev.physical_keycode if kev.physical_keycode != KEY_NONE else kev.keycode)
				_input_ctrl.rebind_key(_listening_action, kc)
				_cancel_listening()
			get_viewport().set_input_as_handled()
	elif _listening_mode == "joy":
		if ev is InputEventJoypadButton:
			var jb := ev as InputEventJoypadButton
			if jb.pressed:
				var shifted: bool = _input_ctrl.is_shift_held()
				_input_ctrl.rebind_joy(_listening_action, {"type": "btn", "index": int(jb.button_index), "shift": shifted})
				_cancel_listening()
				get_viewport().set_input_as_handled()
		elif ev is InputEventJoypadMotion:
			var jm := ev as InputEventJoypadMotion
			if absf(jm.axis_value) > 0.65 and int(jm.axis) != _input_ctrl.shift_axis:
				var shifted: bool = _input_ctrl.is_shift_held()
				_input_ctrl.rebind_joy(_listening_action, {
					"type": "axis", "index": int(jm.axis),
					"dir": 1.0 if jm.axis_value >= 0.0 else -1.0, "shift": shifted,
				})
				_cancel_listening()
				get_viewport().set_input_as_handled()


func _start_listening(action_id: String, mode: String, label_txt: String) -> void:
	_listening_action = action_id
	_listening_mode = mode
	if _input_ctrl != null:
		_input_ctrl.capture_suppressed = true
	if _listen_banner != null:
		_listen_banner.visible = true
	if _listen_lbl != null:
		var kind_s: String = "bir klavye tuşuna basın" if mode == "key" else "gamepad butonuna basın veya ekseni oynatın (Shift için LT tutun)"
		_listen_lbl.text = "⏳ [%s] için %s... (ESC: İptal)" % [label_txt, kind_s]


func _cancel_listening() -> void:
	_listening_action = ""
	_listening_mode = ""
	if _input_ctrl != null:
		_input_ctrl.capture_suppressed = false
	if _listen_banner != null:
		_listen_banner.visible = false


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = CockpitTheme.get_theme()
	add_child(_root)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.14, 0.16, 0.18, 0.56)
	_root.add_child(bg)

	var frame := PanelContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 72.0; frame.offset_right = -72.0
	frame.offset_top = 48.0; frame.offset_bottom = -48.0
	frame.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_OBSIDIAN, CockpitTheme.OCEAN_BORDER, 1, 8, 12))
	CockpitTheme.attach_corner_frame(frame, Color(0.34, 0.84, 0.97, 0.72), 12.0, 1.7)
	_root.add_child(frame)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	frame.add_child(vbox)

	# Header bar
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 8)
	vbox.add_child(hdr)

	var accent := ColorRect.new()
	accent.custom_minimum_size = Vector2(5, 28)
	accent.color = CockpitTheme.OCEAN_CYAN
	hdr.add_child(accent)

	var title := Label.new()
	title.text = "KONTROL & JOYSTICK AYARLARI // ARDUSUB / QGC / COCKPIT STANDARDI"
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", CockpitTheme.TEXT_PRIMARY)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title)

	for mp in [
		[InputCtrlRef.JoyProfile.MODE_1, "Mode 1"],
		[InputCtrlRef.JoyProfile.CLASSIC_GAME, "Mode 2"],
		[InputCtrlRef.JoyProfile.ARDUSUB_STANDARD, "Mode 3 (Std)"],
		[InputCtrlRef.JoyProfile.MODE_4, "Mode 4"],
	]:
		var mid: int = int(mp[0])
		var mb := Button.new()
		mb.text = str(mp[1])
		CockpitTheme.style_action_button(mb, "green" if mid == InputCtrlRef.JoyProfile.ARDUSUB_STANDARD else "dark")
		mb.pressed.connect(func():
			if _input_ctrl != null: _input_ctrl.apply_profile(mid)
		)
		hdr.add_child(mb)
		_mode_btns[mid] = mb

	_preset_opt = OptionButton.new()
	_preset_opt.add_item("Xbox / BlueROV2", InputCtrlRef.ControllerPreset.XBOX)
	_preset_opt.add_item("Logitech F310", InputCtrlRef.ControllerPreset.LOGITECH_F310)
	_preset_opt.add_item("PlayStation (DS4/5)", InputCtrlRef.ControllerPreset.PLAYSTATION)
	_preset_opt.item_selected.connect(func(idx: int):
		if _input_ctrl != null:
			_input_ctrl.apply_controller_preset(_preset_opt.get_item_id(idx), false)
	)
	hdr.add_child(_preset_opt)

	var btn_reset := Button.new()
	btn_reset.text = "↺ Varsayılanlara Sıfırla"
	btn_reset.pressed.connect(func():
		if _reset_confirm_dlg != null:
			_reset_confirm_dlg.popup_centered()
	)
	hdr.add_child(btn_reset)

	_reset_confirm_dlg = ConfirmationDialog.new()
	_reset_confirm_dlg.title = "Kontrolleri Sıfırla"
	_reset_confirm_dlg.dialog_text = "Tüm özel klavye ve gamepad tuş atamaları varsayılanlara sıfırlansın mı?"
	_reset_confirm_dlg.ok_button_text = "Sıfırla"
	_reset_confirm_dlg.cancel_button_text = "İptal"
	_reset_confirm_dlg.confirmed.connect(func():
		if _input_ctrl != null:
			var keep_preset: int = int(_input_ctrl.controller_preset)
			_input_ctrl.reset_to_defaults(int(_input_ctrl.joy_profile))
			_input_ctrl.apply_controller_preset(keep_preset, true)
	)
	_root.add_child(_reset_confirm_dlg)

	var btn_close := Button.new()
	btn_close.text = "✖ KAPAT"
	CockpitTheme.style_action_button(btn_close, "red")
	btn_close.pressed.connect(close_overlay)
	hdr.add_child(btn_close)

	_pad_status_lbl = Label.new()
	_pad_status_lbl.text = "Klavye + Fare | Aktif Profil: ArduSub/QGC Mode 3"
	_pad_status_lbl.add_theme_font_size_override("font_size", 11)
	_pad_status_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	vbox.add_child(_pad_status_lbl)

	# Rebind active banner
	_listen_banner = PanelContainer.new()
	_listen_banner.visible = false
	_listen_banner.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(Color(0.24, 0.17, 0.06, 0.96), CockpitTheme.OCEAN_GOLD_BRIGHT, 2, 6, 8))
	vbox.add_child(_listen_banner)
	_listen_lbl = Label.new()
	_listen_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_listen_lbl.add_theme_font_size_override("font_size", 13)
	_listen_lbl.add_theme_color_override("font_color", CockpitTheme.OCEAN_GOLD_BRIGHT)
	_listen_banner.add_child(_listen_lbl)

	# 2 Sub-Tabs: Keyboard & Joystick/Gamepad
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(tabs)

	# TAB 1: Keyboard Rebinding
	var sc_key := ScrollContainer.new()
	sc_key.name = "⌨ Klavye Atamaları"
	tabs.add_child(sc_key)
	_key_rows_box = VBoxContainer.new()
	_key_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_key_rows_box.add_theme_constant_override("separation", 4)
	sc_key.add_child(_key_rows_box)

	# TAB 2: Joystick / Gamepad Calibration + Rebinding
	var joy_split := HBoxContainer.new()
	joy_split.name = "🎮 Joystick & Gamepad"
	joy_split.add_theme_constant_override("separation", 12)
	tabs.add_child(joy_split)

	# Left column: Live Twin-Stick Visualizer + Axis Invert/Deadzone/Expo
	var left_cal := VBoxContainer.new()
	left_cal.custom_minimum_size = Vector2(410, 0)
	left_cal.add_theme_constant_override("separation", 6)
	joy_split.add_child(left_cal)

	CockpitTheme.make_section_header(left_cal, "CANLI ANALOG ÇUBUK & TETİK ÖNİZLEME", false)
	var viz_panel := PanelContainer.new()
	viz_panel.custom_minimum_size = Vector2(0, 178)
	viz_panel.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_PLOT, CockpitTheme.BORDER_SUBTLE, 1, 6, 6))
	left_cal.add_child(viz_panel)

	_stick_viz = Control.new()
	_stick_viz.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stick_viz.draw.connect(_draw_stick_visualizer)
	viz_panel.add_child(_stick_viz)

	_live_btns_lbl = Label.new()
	_live_btns_lbl.text = "Canlı Giriş: —  |  LT: %0  RT: %0"
	_live_btns_lbl.add_theme_font_size_override("font_size", 10)
	_live_btns_lbl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT)
	left_cal.add_child(_live_btns_lbl)

	_rp_guard_chk = CheckBox.new()
	_rp_guard_chk.text = "Gelişmiş: Roll/Pitch Çubuk Geçişini Etkinleştir (Shift+Y)"
	_rp_guard_chk.add_theme_font_size_override("font_size", 10)
	_rp_guard_chk.toggled.connect(func(v: bool):
		if _input_ctrl != null:
			_input_ctrl.set_enable_roll_pitch_toggle(v)
	)
	left_cal.add_child(_rp_guard_chk)

	CockpitTheme.make_section_header(left_cal, "EKSEN KALİBRASYONU (INVERT / DEADZONE / EXPO)", true)
	var sc_ax := ScrollContainer.new()
	sc_ax.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_cal.add_child(sc_ax)
	_axis_rows_box = VBoxContainer.new()
	_axis_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_axis_rows_box.add_theme_constant_override("separation", 6)
	sc_ax.add_child(_axis_rows_box)

	# Right column: Remappable Gamepad Buttons (+ LT Shift)
	var right_btns := VBoxContainer.new()
	right_btns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_btns.add_theme_constant_override("separation", 6)
	joy_split.add_child(right_btns)

	CockpitTheme.make_section_header(right_btns, "BUTON ATAMALARI (LT = SHIFT DESTEKLİ)", false)
	var sc_joy := ScrollContainer.new()
	sc_joy.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_btns.add_child(sc_joy)
	_joy_rows_box = VBoxContainer.new()
	_joy_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_joy_rows_box.add_theme_constant_override("separation", 4)
	sc_joy.add_child(_joy_rows_box)
	CockpitTheme.disable_focus_tree(_root)


func _refresh_all() -> void:
	if _input_ctrl == null or _key_rows_box == null:
		return
	for mid in _mode_btns.keys():
		var mb: Button = _mode_btns[mid] as Button
		if mb != null:
			CockpitTheme.style_action_button(mb, "green" if int(mid) == _input_ctrl.joy_profile else "dark")
	if _preset_opt != null:
		_preset_opt.select(clampi(_input_ctrl.controller_preset, 0, _preset_opt.item_count - 1))
	if _rp_guard_chk != null:
		_rp_guard_chk.set_pressed_no_signal(_input_ctrl.enable_roll_pitch_toggle)

	# 1) Keyboard rows
	for c in _key_rows_box.get_children():
		c.queue_free()
	for entry in InputCtrlRef.ACTION_CATALOG:
		var cat: String = str(entry["category"])
		if cat == "joy":
			continue
		var aid: String = str(entry["id"])
		var lbl_s: String = str(entry["label"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var nl := Label.new()
		nl.text = lbl_s
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nl)

		var kl := Label.new()
		kl.text = "[ %s ]" % InputCtrlRef.format_key(_input_ctrl.get_key_for_action(aid))
		kl.custom_minimum_size = Vector2(140, 0)
		kl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		kl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT)
		row.add_child(kl)

		var btn := Button.new()
		btn.text = "Değiştir"
		btn.pressed.connect(func(): _start_listening(aid, "key", lbl_s))
		row.add_child(btn)
		_key_rows_box.add_child(row)

	# 2) Axis calibration rows (Surge, Sway, Heave, Yaw, Pitch, Roll)
	_axis_label_refs.clear()
	for c in _axis_rows_box.get_children():
		c.queue_free()
	var ax_labels := {
		"surge": "Surge (İleri / Geri)",
		"sway": "Sway (Sola / Sağa Kayma)",
		"heave": "Heave (Yukarı / Aşağı)",
		"yaw": "Yaw (Sola / Sağa Dönüş)",
		"pitch": "Pitch [Y] (Burun Yukarı/Aşağı)",
		"roll": "Roll [Y] (Sola / Sağa Yatış)",
	}
	for ax_id in ["surge", "sway", "heave", "yaw", "pitch", "roll"]:
		if not _input_ctrl.axis_settings.has(ax_id):
			continue
		var acfg: Dictionary = _input_ctrl.axis_settings[ax_id]
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)

		var top_r := HBoxContainer.new()
		var tl := Label.new()
		tl.text = "%s (%s)" % [str(ax_labels[ax_id]), InputCtrlRef.format_joy({"type": "axis", "index": int(acfg["joy_axis"])})]
		tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tl.add_theme_font_size_override("font_size", 11)
		top_r.add_child(tl)

		var inv_chk := CheckBox.new()
		inv_chk.text = "Ters Çevir"
		inv_chk.button_pressed = bool(acfg["invert"])
		var ax_cap: String = ax_id
		inv_chk.toggled.connect(func(b: bool): _input_ctrl.set_axis_param(ax_cap, "invert", b, true))
		top_r.add_child(inv_chk)
		box.add_child(top_r)

		var sl_r := HBoxContainer.new()
		sl_r.add_theme_constant_override("separation", 6)
		var dz_l := Label.new()
		dz_l.text = "Ölü Bölge %.2f" % float(acfg["deadzone"])
		dz_l.custom_minimum_size = Vector2(88, 0)
		dz_l.add_theme_font_size_override("font_size", 10)
		sl_r.add_child(dz_l)
		var dz_s := HSlider.new()
		dz_s.min_value = 0.02; dz_s.max_value = 0.30; dz_s.step = 0.01
		dz_s.value = float(acfg["deadzone"])
		dz_s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dz_s.value_changed.connect(func(v: float):
			_input_ctrl.set_axis_param(ax_cap, "deadzone", v, false)
		)
		dz_s.drag_ended.connect(func(_changed: bool):
			if _input_ctrl != null:
				_input_ctrl.save_config()
		)
		sl_r.add_child(dz_s)

		var ex_l := Label.new()
		ex_l.text = "Expo %.2f" % float(acfg["expo"])
		ex_l.custom_minimum_size = Vector2(62, 0)
		ex_l.add_theme_font_size_override("font_size", 10)
		sl_r.add_child(ex_l)
		var ex_s := HSlider.new()
		ex_s.min_value = 0.0; ex_s.max_value = 0.80; ex_s.step = 0.05
		ex_s.value = float(acfg["expo"])
		ex_s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ex_s.value_changed.connect(func(v: float):
			_input_ctrl.set_axis_param(ax_cap, "expo", v, false)
		)
		ex_s.drag_ended.connect(func(_changed: bool):
			if _input_ctrl != null:
				_input_ctrl.save_config()
		)
		sl_r.add_child(ex_s)
		_axis_label_refs[ax_cap] = {"dz": dz_l, "ex": ex_l}
		box.add_child(sl_r)
		_axis_rows_box.add_child(box)

	# 3) Gamepad Button rows
	for c in _joy_rows_box.get_children():
		c.queue_free()
	for entry in InputCtrlRef.ACTION_CATALOG:
		var cat: String = str(entry["category"])
		if cat == "axis_key" or cat == "key":
			continue
		var aid: String = str(entry["id"])
		var lbl_s: String = str(entry["label"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var nl := Label.new()
		nl.text = lbl_s
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nl)

		var jl := Label.new()
		jl.text = "[ %s ]" % InputCtrlRef.format_joy(_input_ctrl.joy_bindings.get(aid), _input_ctrl.controller_preset)
		jl.custom_minimum_size = Vector2(165, 0)
		jl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		jl.add_theme_color_override("font_color", CockpitTheme.RED_BRIGHT if (str(jl.text).find("LT +") >= 0 or str(jl.text).find("L2 +") >= 0) else CockpitTheme.GREEN_BRIGHT)
		row.add_child(jl)

		var btn := Button.new()
		btn.text = "Değiştir"
		btn.pressed.connect(func(): _start_listening(aid, "joy", lbl_s))
		row.add_child(btn)
		_joy_rows_box.add_child(row)


func _draw_stick_visualizer() -> void:
	if _stick_viz == null or _input_ctrl == null:
		return
	var sz: Vector2 = _stick_viz.size
	if sz.x < 120.0 or sz.y < 80.0:
		return
	var fnt: Font = ThemeDB.fallback_font
	var raw: Dictionary = _input_ctrl.get_raw_stick_vectors()
	var l_v: Vector2 = raw.get("left", Vector2.ZERO) as Vector2
	var r_v: Vector2 = raw.get("right", Vector2.ZERO) as Vector2
	var lt_v: float = float(raw.get("lt", 0.0))
	var rt_v: float = float(raw.get("rt", 0.0))

	var r_pad: float = minf(56.0, sz.y * 0.34)
	var lc := Vector2(sz.x * 0.27, sz.y * 0.56)
	var rc := Vector2(sz.x * 0.73, sz.y * 0.56)

	var rp_on: bool = _input_ctrl.enable_roll_pitch_toggle and _input_ctrl.roll_pitch_mode
	var p_id: int = _input_ctrl.joy_profile
	var l_title: String = "SOL (İleri / Yana)"
	var r_title: String = "SAĞ (Dikey / Yaw)"
	if p_id == InputCtrlRef.JoyProfile.CLASSIC_GAME:
		l_title = "SOL (Dikey / Yaw)"
		r_title = "SAĞ (Pitch / Roll)" if rp_on else "SAĞ (İleri / Yana)"
	elif p_id == InputCtrlRef.JoyProfile.MODE_1:
		l_title = "SOL (Pitch / Yaw)" if rp_on else "SOL (İleri / Yaw)"
		r_title = "SAĞ (Dikey / Roll)" if rp_on else "SAĞ (Dikey / Yana)"
	elif p_id == InputCtrlRef.JoyProfile.MODE_4:
		l_title = "SOL (Dikey / Roll)" if rp_on else "SOL (Dikey / Yana)"
		r_title = "SAĞ (Pitch / Yaw)" if rp_on else "SAĞ (İleri / Yaw)"
	else:
		l_title = "SOL (Pitch / Roll)" if rp_on else "SOL (İleri / Yana)"
		r_title = "SAĞ (Dikey / Yaw)"

	for pair in [[lc, l_v, l_title], [rc, r_v, r_title]]:
		var c: Vector2 = pair[0]
		var v: Vector2 = pair[1]
		var t: String = str(pair[2])
		_stick_viz.draw_circle(c, r_pad, Color(0.20, 0.22, 0.25))
		_stick_viz.draw_arc(c, r_pad, 0.0, TAU, 36, CockpitTheme.TEXT_SECONDARY, 1.4)
		_stick_viz.draw_arc(c, r_pad * 0.14, 0.0, TAU, 20, Color(0.92, 0.36, 0.38, 0.55), 1.0)
		_stick_viz.draw_line(c - Vector2(r_pad, 0), c + Vector2(r_pad, 0), Color(0.42, 0.46, 0.51), 1.0)
		_stick_viz.draw_line(c - Vector2(0, r_pad), c + Vector2(0, r_pad), Color(0.42, 0.46, 0.51), 1.0)
		var dot_p: Vector2 = c + v.limit_length(1.0) * r_pad
		_stick_viz.draw_line(c, dot_p, CockpitTheme.GREEN_BRIGHT, 1.8)
		_stick_viz.draw_circle(dot_p, 5.5, CockpitTheme.RED_BRIGHT)
		_stick_viz.draw_string(fnt, Vector2(c.x - 54.0, 16.0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, CockpitTheme.TEXT_PRIMARY)

	# LT / RT Trigger Bars in center column
	var mid_x: float = sz.x * 0.5
	for trig in [[mid_x - 16.0, lt_v, "LT"], [mid_x + 4.0, rt_v, "RT"]]:
		var tx: float = float(trig[0])
		var tv: float = float(trig[1])
		var tlbl: String = str(trig[2])
		var tr := Rect2(tx, 34.0, 12.0, sz.y - 54.0)
		_stick_viz.draw_rect(tr, Color(0.20, 0.22, 0.25), true)
		_stick_viz.draw_rect(Rect2(tx, tr.end.y - tr.size.y * tv, 12.0, tr.size.y * tv), CockpitTheme.RED_BRIGHT if tlbl == "LT" else CockpitTheme.GREEN_BRIGHT, true)
		_stick_viz.draw_rect(tr, CockpitTheme.BORDER_SUBTLE, false, 1.0)
		_stick_viz.draw_string(fnt, Vector2(tx, sz.y - 6.0), tlbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.TEXT_SECONDARY)
