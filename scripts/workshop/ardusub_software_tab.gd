class_name ArduSubSoftwareTab
extends Control

## ROVLab v3 Workshop Tab 2 — Software & ArduSub Firmware Studio (.param / .hex / .bin / .apj / .cpp / .lua)
## Features:
##   - Zero-dependency Pixhawk firmware / parameter / DataFlash log loader
##   - Live editable N x 6 ArduSub factor table (Roll, Pitch, Yaw, Thr, Fwd, Lat) + MOT_k_DIRECTION toggles
##   - Automated 7-Check Physics × Software Cross-Validation Report
##   - Live 6-DoF Virtual Stick Tester (PWM bars + 3D net force/torque arrows on the live CAD model)
##   - 1-Click Auto-Optimize Matrix + Verified .param / AP_Motors6DOF.cpp / custom_motors.lua Exporters

signal software_updated()
signal virtual_stick_updated(net_force_godot_n: Vector3, net_torque_godot_nm: Vector3, motor_pwms: PackedFloat32Array)
signal test_in_water_requested()

var _config: ROVConfig = null
var _suppress: bool = false
var _active_stick: Array = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _last_report: Dictionary = {}

# UI Widgets
var _ident_rtl: RichTextLabel
var _mixer_mode_opt: OptionButton
var _stick_info_lbl: Label
var _pwm_bars_box: VBoxContainer
var _matrix_grid_box: VBoxContainer
var _report_rtl: RichTextLabel
var _export_status_lbl: Label

var _fw_dialog: FileDialog
var _extra_param_dialog: FileDialog
var _export_dialog: FileDialog
var _pending_export_kind: String = "param"


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	theme = CockpitTheme.get_theme()
	_build_ui()


func bind_config(cfg: ROVConfig) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_config = cfg
	refresh_all()


func _build_ui() -> void:
	# LEFT PANEL: Loader, Firmware Identity, Mixer Mode & Live Virtual Stick Tester
	var left_panel := PanelContainer.new()
	left_panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left_panel.offset_top = 56.0
	left_panel.offset_bottom = -28.0
	left_panel.offset_left = 10.0
	left_panel.offset_right = 374.0
	CockpitTheme.style_cockpit_glass(left_panel, "cyan", 8)
	CockpitTheme.attach_corner_frame(left_panel, Color(0.34, 0.84, 0.97, 0.68), 10.0, 1.6)
	add_child(left_panel)

	var lscroll := ScrollContainer.new()
	lscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_panel.add_child(lscroll)

	var lv := VBoxContainer.new()
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.add_theme_constant_override("separation", 6)
	lscroll.add_child(lv)

	CockpitTheme.make_section_header(lv, "1. PIXHAWK / ARDUSUB DOSYASI YÜKLE", false)

	var btn_load_fw := Button.new()
	btn_load_fw.text = "📂 .param / .apj / .hex / .bin / .cpp / .lua Yükle"
	CockpitTheme.style_ocean_button(btn_load_fw, "gold")
	btn_load_fw.pressed.connect(func(): _fw_dialog.popup_centered(Vector2i(820, 520)))
	lv.add_child(btn_load_fw)

	var btn_merge_p := Button.new()
	btn_merge_p.text = "+ Ek .param Dosyası Birleştir (Firmware + Param)"
	btn_merge_p.pressed.connect(func(): _extra_param_dialog.popup_centered(Vector2i(820, 520)))
	lv.add_child(btn_merge_p)

	var tpl_lbl := Label.new()
	tpl_lbl.text = "Hızlı ArduSub Çerçeve Şablonları:"
	tpl_lbl.add_theme_font_size_override("font_size", 10)
	tpl_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	lv.add_child(tpl_lbl)

	var tpl_row := HBoxContainer.new()
	tpl_row.add_theme_constant_override("separation", 4)
	lv.add_child(tpl_row)
	for tpl in [["6x Vect", 1], ["8x Heavy", 2], ["4x Simple", 5]]:
		var b := Button.new()
		b.text = str(tpl[0])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 10)
		var fid: int = int(tpl[1])
		b.pressed.connect(func(): apply_standard_frame_template(fid))
		tpl_row.add_child(b)

	var b_cad_gen := Button.new()
	b_cad_gen.text = "✨ CAD"
	b_cad_gen.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_cad_gen.add_theme_font_size_override("font_size", 10)
	CockpitTheme.style_action_button(b_cad_gen, "green")
	b_cad_gen.pressed.connect(auto_optimize_matrix)
	tpl_row.add_child(b_cad_gen)

	CockpitTheme.make_section_header(lv, "2. TESPİT EDİLEN YAZILIM & MİKSER MODU", true)

	_ident_rtl = RichTextLabel.new()
	_ident_rtl.bbcode_enabled = true
	_ident_rtl.fit_content = true
	_ident_rtl.custom_minimum_size = Vector2(0, 82)
	_ident_rtl.add_theme_font_size_override("normal_font_size", 11)
	lv.add_child(_ident_rtl)

	var mm_lbl := Label.new()
	mm_lbl.text = "Sualtı Sürüş Mikser Modu:"
	mm_lbl.add_theme_font_size_override("font_size", 10)
	mm_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	lv.add_child(mm_lbl)

	_mixer_mode_opt = OptionButton.new()
	_mixer_mode_opt.add_item("⚙ ROVLab Otomatik RPI Mikser (Güvenli)", 0)
	_mixer_mode_opt.add_item("🎯 Birebir Yüklediğim ArduSub Matrisi (Hatalarıyla Test Et)", 1)
	_mixer_mode_opt.item_selected.connect(func(idx: int):
		if _suppress or _config == null: return
		_config.ardusub_software["mixer_mode"] = "custom_ardusub" if idx == 1 else "auto_rpi"
		software_updated.emit()
	)
	lv.add_child(_mixer_mode_opt)

	CockpitTheme.make_section_header(lv, "3. CANLI 6-DoF SANAL KUMANDA TESTİ", false)

	var stick_grid := GridContainer.new()
	stick_grid.columns = 4
	stick_grid.add_theme_constant_override("h_separation", 4)
	stick_grid.add_theme_constant_override("v_separation", 4)
	lv.add_child(stick_grid)

	var stick_btns := [
		["▲ İleri", [0.0, 0.0, 0.0, 0.0, 1.0, 0.0]],
		["▼ Geri", [0.0, 0.0, 0.0, 0.0, -1.0, 0.0]],
		["▶ Yana", [0.0, 0.0, 0.0, 0.0, 0.0, 1.0]],
		["▲ Yukarı", [0.0, 0.0, 0.0, 1.0, 0.0, 0.0]],
		["↻ Yaw+", [0.0, 0.0, 1.0, 0.0, 0.0, 0.0]],
		["⤴ Pitch+", [0.0, 1.0, 0.0, 0.0, 0.0, 0.0]],
		["⟳ Roll+", [1.0, 0.0, 0.0, 0.0, 0.0, 0.0]],
		["⏹ Dur", [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]],
	]
	for sb in stick_btns:
		var btn := Button.new()
		btn.text = str(sb[0])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 10)
		var vec: Array = sb[1]
		btn.pressed.connect(func(): set_virtual_stick(vec))
		stick_grid.add_child(btn)

	_stick_info_lbl = Label.new()
	_stick_info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stick_info_lbl.add_theme_font_size_override("font_size", 11)
	_stick_info_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_PRIMARY)
	lv.add_child(_stick_info_lbl)

	_pwm_bars_box = VBoxContainer.new()
	_pwm_bars_box.add_theme_constant_override("separation", 3)
	lv.add_child(_pwm_bars_box)

	var btn_dive_sw := Button.new()
	btn_dive_sw.text = "▶ SUDA YÜKLEDİĞİM MATRİSLE TEST ET"
	btn_dive_sw.custom_minimum_size = Vector2(0, 34)
	CockpitTheme.style_action_button(btn_dive_sw, "green")
	btn_dive_sw.pressed.connect(func():
		if _config != null:
			_config.ardusub_software["mixer_mode"] = "custom_ardusub"
			software_updated.emit()
		test_in_water_requested.emit()
	)
	lv.add_child(btn_dive_sw)

	# RIGHT PANEL: Editable N x 6 Factor Matrix + 7-Check Validator Report + Exporters
	var right_panel := PanelContainer.new()
	right_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	right_panel.offset_top = 56.0
	right_panel.offset_bottom = -28.0
	right_panel.offset_left = -480.0
	right_panel.offset_right = -10.0
	CockpitTheme.style_cockpit_glass(right_panel, "cyan", 8)
	CockpitTheme.attach_corner_frame(right_panel, Color(0.34, 0.84, 0.97, 0.68), 10.0, 1.6)
	add_child(right_panel)

	var rscroll := ScrollContainer.new()
	rscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_panel.add_child(rscroll)

	var rv := VBoxContainer.new()
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.add_theme_constant_override("separation", 6)
	rscroll.add_child(rv)

	CockpitTheme.make_section_header(rv, "4. DÜZENLENEBİLİR ARDUSUB N × 6 MOTOR MATRİSİ", true)

	var hdr_row := HBoxContainer.new()
	hdr_row.add_theme_constant_override("separation", 2)
	rv.add_child(hdr_row)
	for col_lbl in ["M#", "Roll", "Pitch", "Yaw", "Thr", "Fwd", "Lat", "Yön"]:
		var l := Label.new()
		l.text = col_lbl
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 10)
		l.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
		if col_lbl == "M#":
			l.custom_minimum_size = Vector2(24, 0)
		elif col_lbl == "Yön":
			l.custom_minimum_size = Vector2(34, 0)
		else:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hdr_row.add_child(l)

	_matrix_grid_box = VBoxContainer.new()
	_matrix_grid_box.add_theme_constant_override("separation", 3)
	rv.add_child(_matrix_grid_box)

	var opt_row := HBoxContainer.new()
	opt_row.add_theme_constant_override("separation", 6)
	rv.add_child(opt_row)
	var btn_opt := Button.new()
	btn_opt.text = "✨ Matrisi CAD'e Göre Otomatik İyileştir"
	btn_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CockpitTheme.style_action_button(btn_opt, "green")
	btn_opt.pressed.connect(auto_optimize_matrix)
	opt_row.add_child(btn_opt)

	CockpitTheme.make_section_header(rv, "5. 7-KONTROLLÜ FİZİK × YAZILIM DOĞRULAMA RAPORU", false)

	_report_rtl = RichTextLabel.new()
	_report_rtl.bbcode_enabled = true
	_report_rtl.fit_content = true
	_report_rtl.custom_minimum_size = Vector2(0, 230)
	_report_rtl.add_theme_font_size_override("normal_font_size", 11)
	rv.add_child(_report_rtl)

	CockpitTheme.make_section_header(rv, "6. DOĞRULANMIŞ YAZILIMI DIŞA AKTAR", true)
	var exp_row := HBoxContainer.new()
	exp_row.add_theme_constant_override("separation", 5)
	rv.add_child(exp_row)
	for ex_spec in [["📤 .param", "param"], ["📤 .cpp (ArduSub)", "cpp"], ["📤 .lua Script", "lua"]]:
		var eb := Button.new()
		eb.text = str(ex_spec[0])
		eb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		eb.add_theme_font_size_override("font_size", 11)
		var kind_s: String = str(ex_spec[1])
		eb.pressed.connect(func(): _open_export_dialog(kind_s))
		exp_row.add_child(eb)

	_export_status_lbl = Label.new()
	_export_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_export_status_lbl.add_theme_font_size_override("font_size", 10)
	_export_status_lbl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT)
	rv.add_child(_export_status_lbl)

	# File Dialogs
	_fw_dialog = FileDialog.new()
	_fw_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_fw_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_fw_dialog.title = "Pixhawk ArduSub Dosyası Seç (.param / .parm / .apj / .hex / .bin / .cpp / .lua)"
	_fw_dialog.filters = PackedStringArray(["*.param, *.parm, *.apj, *.hex, *.bin, *.BIN, *.cpp, *.lua ; ArduSub Yazılım & Parametre Dosyaları"])
	_fw_dialog.file_selected.connect(load_software_file)
	add_child(_fw_dialog)

	_extra_param_dialog = FileDialog.new()
	_extra_param_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_extra_param_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_extra_param_dialog.title = "Ek .param / .parm Dosyası Birleştir"
	_extra_param_dialog.filters = PackedStringArray(["*.param, *.parm ; ArduSub Parametre Dosyası"])
	_extra_param_dialog.file_selected.connect(merge_companion_param)
	add_child(_extra_param_dialog)

	_export_dialog = FileDialog.new()
	_export_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_export_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_export_dialog.title = "Doğrulanmış ArduSub Dosyasını Kaydet"
	_export_dialog.current_dir = ProjectSettings.globalize_path("user://exports")
	_export_dialog.file_selected.connect(_perform_export_to_path)
	add_child(_export_dialog)


func load_software_file(path: String) -> Dictionary:
	var res: Dictionary = ArduSubValidator.run_python_analyzer(path)
	if not bool(res.get("ok", false)):
		_export_status_lbl.text = "Hata: %s" % str(res.get("error", "Bilinmeyen hata"))
		return res
	_apply_analyzer_result(res, path)
	return res


func merge_companion_param(param_path: String) -> Dictionary:
	if _config == null:
		return {"ok": false}
	var base_fw: String = str(_config.ardusub_software.get("source_firmware", ""))
	var target: String = base_fw if not base_fw.is_empty() and FileAccess.file_exists(base_fw) else param_path
	var extra: String = param_path if target != param_path else ""
	var res: Dictionary = ArduSubValidator.run_python_analyzer(target, extra)
	if bool(res.get("ok", false)):
		_apply_analyzer_result(res, target, param_path)
	return res


func _apply_analyzer_result(res: Dictionary, main_path: String, param_override: String = "") -> void:
	if _config == null:
		return
	var sw: Dictionary = _config.ardusub_software
	var ext: String = main_path.get_extension().to_lower()
	if ext in ["param", "parm"]:
		sw["source_param"] = main_path
	else:
		sw["source_firmware"] = main_path
	if not param_override.is_empty():
		sw["source_param"] = param_override

	sw["autopilot_kind"] = str(res.get("autopilot_kind", "ArduSub"))
	sw["is_wrong_autopilot"] = bool(res.get("is_wrong_autopilot", false))
	sw["firmware_version"] = str(res.get("firmware_version", ""))
	sw["git_hash"] = str(res.get("git_hash", ""))
	sw["board_name"] = str(res.get("board_name", ""))
	sw["frame_config"] = int(res.get("frame_config", -1))
	sw["frame_name"] = str(res.get("frame_name", ""))
	sw["extraction_confidence"] = float(res.get("extraction_confidence", 0.0))
	sw["mot_directions"] = (res.get("mot_directions", {}) as Dictionary).duplicate(true)
	sw["servo_functions"] = (res.get("servo_functions", {}) as Dictionary).duplicate(true)
	sw["servo_reversed"] = (res.get("servo_reversed", {}) as Dictionary).duplicate(true)
	sw["imported_params"] = (res.get("params", {}) as Dictionary).duplicate(true)
	sw["warnings"] = res.get("warnings", [])

	var m_raw: Variant = res.get("motor_matrix_nx6", [])
	if m_raw is Array and not (m_raw as Array).is_empty():
		sw["motor_matrix_nx6"] = (m_raw as Array).duplicate(true)
		sw["mixer_mode"] = "custom_ardusub"

	software_updated.emit()
	refresh_all()


func apply_standard_frame_template(frame_id: int) -> void:
	if _config == null:
		return
	var sw: Dictionary = _config.ardusub_software
	sw["frame_config"] = frame_id
	sw["frame_name"] = str(ArduSubValidator.STANDARD_FRAME_NAMES.get(frame_id, "CUSTOM"))
	sw["is_wrong_autopilot"] = false
	sw["autopilot_kind"] = "ArduSub"
	if ArduSubValidator.STANDARD_MATRICES.has(frame_id):
		sw["motor_matrix_nx6"] = (ArduSubValidator.STANDARD_MATRICES[frame_id] as Array).duplicate(true)
		sw["mixer_mode"] = "custom_ardusub"
	software_updated.emit()
	refresh_all()


func auto_optimize_matrix() -> void:
	if _config == null:
		return
	var opt_m: Array = ArduSubValidator.optimize_matrix_from_cad(_config)
	if opt_m.is_empty():
		return
	var sw: Dictionary = _config.ardusub_software
	sw["motor_matrix_nx6"] = opt_m
	sw["frame_config"] = 7
	sw["frame_name"] = "CUSTOM (ROVLab CAD Optimize)"
	sw["is_wrong_autopilot"] = false
	sw["autopilot_kind"] = "ArduSub"
	sw["mot_directions"] = {}
	sw["servo_reversed"] = {}
	sw["mixer_mode"] = "custom_ardusub"
	_export_status_lbl.text = "✨ %d motorlu CAD geometrisine özel sıfır-kaçaklı ArduSub matrisi üretildi!" % opt_m.size()
	software_updated.emit()
	refresh_all()


func set_virtual_stick(stick_rpytfl: Array) -> void:
	_active_stick = stick_rpytfl.duplicate()
	_refresh_virtual_stick()


func refresh_all() -> void:
	if _config == null:
		return
	var sw: Dictionary = _config.ardusub_software

	_suppress = true
	_mixer_mode_opt.select(1 if str(sw.get("mixer_mode", "auto_rpi")) == "custom_ardusub" else 0)
	_suppress = false

	# 1) Identity Summary
	var ver_s: String = str(sw.get("firmware_version", ""))
	var brd_s: String = str(sw.get("board_name", ""))
	var frm_s: String = str(sw.get("frame_name", "Yüklenmedi"))
	var fc: int = int(sw.get("frame_config", -1))
	var conf: float = float(sw.get("extraction_confidence", 0.0))
	var id_txt: String = ""
	if bool(sw.get("is_wrong_autopilot", false)):
		id_txt += "[color=#ff8588][b]✖ KRİTİK: ARDUCOPTER / YANLIŞ YAZILIM TESPİT EDİLDİ![/b][/color]\n"
	id_txt += "• Yazılım: [b]%s[/b]  |  Kart: [b]%s[/b]\n" % [ver_s if not ver_s.is_empty() else "ArduSub (Şablon/Param)", brd_s if not brd_s.is_empty() else "Pixhawk"]
	id_txt += "• Frame: [b]%s[/b] (FRAME_CONFIG=%d)  |  Güven: %%%.0f\n" % [frm_s, fc, conf]
	id_txt += "• CAD Motor: [b]%d[/b]  ↔  Matris Satır: [b]%d[/b]" % [_config.thrusters.size(), (sw.get("motor_matrix_nx6", []) as Array).size()]
	_ident_rtl.text = id_txt

	# 2) Editable N x 6 Matrix Table
	_rebuild_matrix_table()

	# 3) 7-Check Cross-Validation Report
	_refresh_validation_report()

	# 4) Virtual Stick & PWM Bars
	_refresh_virtual_stick()


func _rebuild_matrix_table() -> void:
	for c in _matrix_grid_box.get_children():
		c.queue_free()
	if _config == null:
		return
	var sw: Dictionary = _config.ardusub_software
	var mat: Array = sw.get("motor_matrix_nx6", []) as Array
	var mot_dirs: Dictionary = sw.get("mot_directions", {}) as Dictionary

	if mat.is_empty():
		var empty_l := Label.new()
		empty_l.text = "Henüz motor matrisi yok. Soldan .param / .apj / .hex / .bin yükleyin veya 'CAD'den' tuşuna basın."
		empty_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_l.add_theme_font_size_override("font_size", 11)
		empty_l.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
		_matrix_grid_box.add_child(empty_l)
		return

	for r_i in range(mat.size()):
		var row_vals: Array = mat[r_i]
		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 2)
		_matrix_grid_box.add_child(hbox)

		var ml := Label.new()
		ml.text = "M%d" % (r_i + 1)
		ml.custom_minimum_size = Vector2(24, 0)
		ml.add_theme_font_size_override("font_size", 11)
		ml.add_theme_color_override("font_color", CockpitTheme.RED_BRIGHT)
		hbox.add_child(ml)

		for c_i in range(6):
			var sp := SpinBox.new()
			sp.min_value = -2.0; sp.max_value = 2.0; sp.step = 0.001
			sp.custom_minimum_size = Vector2(40, 22)
			sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			sp.alignment = HORIZONTAL_ALIGNMENT_CENTER
			sp.get_line_edit().add_theme_font_size_override("font_size", 10)
			sp.value = float(row_vals[c_i]) if c_i < row_vals.size() else 0.0
			var rr: int = r_i
			var cc: int = c_i
			sp.value_changed.connect(func(v: float):
				if _suppress or _config == null: return
				var m_ref: Array = _config.ardusub_software.get("motor_matrix_nx6", []) as Array
				if rr < m_ref.size() and cc < (m_ref[rr] as Array).size():
					(m_ref[rr] as Array)[cc] = snappedf(v, 0.001)
					_refresh_validation_report()
					_refresh_virtual_stick()
					software_updated.emit()
			)
			hbox.add_child(sp)

		var d_key: String = str(r_i + 1)
		var d_cur: int = int(mot_dirs.get(d_key, 1))
		var btn_dir := Button.new()
		btn_dir.text = "+1" if d_cur >= 0 else "-1"
		btn_dir.custom_minimum_size = Vector2(34, 22)
		btn_dir.add_theme_font_size_override("font_size", 10)
		if d_cur < 0:
			btn_dir.add_theme_color_override("font_color", CockpitTheme.RED_BRIGHT)
		btn_dir.pressed.connect(func():
			var md: Dictionary = _config.ardusub_software.get("mot_directions", {}) as Dictionary
			var now_v: int = -1 if int(md.get(d_key, 1)) >= 0 else 1
			md[d_key] = now_v
			_config.ardusub_software["mot_directions"] = md
			software_updated.emit()
			refresh_all()
		)
		hbox.add_child(btn_dir)


func _refresh_validation_report() -> void:
	if _config == null:
		return
	_last_report = ArduSubValidator.validate(_config, _config.ardusub_software)
	var ov: String = str(_last_report["overall"])
	var sc: float = float(_last_report["score"])
	var badge: String = "[color=#56e0a2][b]✅ SUDA TESTE HAZIR (%.0f/100)[/b][/color]" % sc
	if ov == "WARN":
		badge = "[color=#f5c156][b]▲ UYARI MEVCUT (%.0f/100)[/b][/color]" % sc
	elif ov == "FAIL":
		badge = "[color=#ff8588][b]❌ KRİTİK UYUMSUZLUK TESPİT EDİLDİ (%.0f/100)[/b][/color]" % sc

	var txt: String = "%s\n" % badge
	for ch in _last_report["checks"]:
		var st: String = str(ch["status"])
		var ic: String = "[color=#56e0a2]✅[/color]" if st == "PASS" else ("[color=#f5c156]⚠[/color]" if st == "WARN" else "[color=#ff8588]❌[/color]")
		txt += "%s [b]%s[/b]\n   %s\n" % [ic, str(ch["title"]), str(ch["detail"])]
		var hint: String = str(ch.get("fix_hint", ""))
		if not hint.is_empty():
			txt += "   [color=#56e0a2]↳ %s[/color]\n" % hint
	_report_rtl.text = txt


func _refresh_virtual_stick() -> void:
	if _config == null:
		return
	var sim: Dictionary = ArduSubValidator.simulate_virtual_stick(_config, _config.ardusub_software, _active_stick)
	var pwms: PackedFloat32Array = sim["motor_pwms"]
	var f_ned: Vector3 = sim["net_force_ned_n"] as Vector3
	var t_ned: Vector3 = sim["net_torque_ned_nm"] as Vector3
	var f_g: Vector3 = sim["net_force_godot_n"] as Vector3
	var t_g: Vector3 = sim["net_torque_godot_nm"] as Vector3

	_stick_info_lbl.text = "Net İtki (NED): İleri %+.1f kgf | Sağ %+.1f kgf | Yukarı %+.1f kgf\nNet Tork (NED): Roll %+.2f | Pitch %+.2f | Yaw %+.2f N·m" % [
		f_ned.x / ROVConfig.GRAVITY, f_ned.y / ROVConfig.GRAVITY, -f_ned.z / ROVConfig.GRAVITY,
		t_ned.x, t_ned.y, t_ned.z
	]

	for c in _pwm_bars_box.get_children():
		c.queue_free()
	for i in range(pwms.size()):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var l := Label.new()
		l.text = "M%d: %d µs" % [i + 1, int(round(pwms[i]))]
		l.custom_minimum_size = Vector2(92, 0)
		l.add_theme_font_size_override("font_size", 10)
		row.add_child(l)
		var pb := ProgressBar.new()
		pb.min_value = 1100.0; pb.max_value = 1900.0; pb.value = pwms[i]
		pb.show_percentage = false
		pb.custom_minimum_size = Vector2(0, 12)
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(pb)
		_pwm_bars_box.add_child(row)

	virtual_stick_updated.emit(f_g, t_g, pwms)


func _open_export_dialog(kind_s: String) -> void:
	_pending_export_kind = kind_s
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://exports"))
	_export_dialog.current_dir = ProjectSettings.globalize_path("user://exports")
	var base_nm: String = (_config.design_name if _config != null else "rovlab_custom").replace(" ", "_").to_lower()
	match kind_s:
		"param":
			_export_dialog.filters = PackedStringArray(["*.param ; ArduSub Parametre Dosyası"])
			_export_dialog.current_file = "%s_verified.param" % base_nm
		"cpp":
			_export_dialog.filters = PackedStringArray(["*.cpp ; ArduSub AP_Motors6DOF C++"])
			_export_dialog.current_file = "AP_Motors6DOF_%s.cpp" % base_nm
		"lua":
			_export_dialog.filters = PackedStringArray(["*.lua ; ArduSub Custom Motors Lua"])
			_export_dialog.current_file = "custom_motors_%s.lua" % base_nm
	_export_dialog.popup_centered(Vector2i(760, 480))


func _perform_export_to_path(out_path: String) -> void:
	if _config == null:
		return
	var content: String = ""
	match _pending_export_kind:
		"param":
			content = ArduSubValidator.export_verified_param(_config, _config.ardusub_software)
		"cpp":
			content = ArduSubValidator.export_ardusub_cpp(_config, _config.ardusub_software)
		"lua":
			content = ArduSubValidator.export_ardusub_lua(_config, _config.ardusub_software)
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(content)
		f.close()
		_export_status_lbl.text = "✅ Dışa aktarıldı: %s" % out_path.get_file()
	else:
		_export_status_lbl.text = "❌ Yazma hatası: %s" % out_path
