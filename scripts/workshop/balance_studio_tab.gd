class_name BalanceStudioTab
extends Control

## ROVLab Tab 2 — Modüler Araç Dengeleme, Köpük Kesme, Balast Montajı & Ekipman Stüdyosu
## Works identically for both built-in parametric ROVs and imported custom .STEP/.STL/.OBJ/.GLB hulls.

signal balance_changed()
signal selection_requested(kind: String, idx: int)
signal place_ballast_requested(mass_kg: float, material: String)
signal pool_test_toggled()
signal tutorial_requested()

var _config: ROVConfig = null
var _suppress: bool = false
var _selected_foam_idx: int = 0
var _selected_ballast_idx: int = 0

# Left panel widgets (Enclosure, Tether, Cuttable Foam Blocks & Hydrostatic Advice)
var _enclosure_opt: OptionButton
var _tether_opt: OptionButton
var _foam_grade_opt: OptionButton
var _foam_list: ItemList
var _foam_enable_chk: CheckBox
var _sl_cut_x: HSlider
var _sl_cut_y: HSlider
var _sl_cut_z: HSlider
var _lbl_cut_x: Label
var _lbl_cut_y: Label
var _lbl_cut_z: Label
var _hydro_rtl: RichTextLabel
var _advice_lbl: Label
var _gauge_ctrl: Control
var _auto_bal_chk: CheckBox

# Right panel widgets (Equipment Kits, Detachable 3D Modules, Lights & Lower-Skid Ballast Mounting)
var _gripper_opt: OptionButton
var _mount_hint: Label
var _led_count_lbl: Label
var _led_mount_opt: OptionButton
var _aux_cam_chk: CheckBox
var _aux_preset_opt: OptionButton
var _chk_sonar: CheckBox
var _chk_altimeter: CheckBox
var _chk_dvl: CheckBox
var _chk_lasers: CheckBox
var _chk_extra_batt: CheckBox

var _ballast_mass_opt: OptionButton
var _ballast_mat_opt: OptionButton
var _ballast_sym_chk: CheckBox
var _ballast_list: ItemList
var _kit_btns: Dictionary = {}
var _slot_conflict_dlg: ConfirmationDialog = null
var _pending_tool_key: String = ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	theme = CockpitTheme.get_theme()
	_build_ui()


func bind_config(cfg: ROVConfig) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_config = cfg
	_ensure_cad_modular_baseline(false)
	refresh_all()


func get_selected_ballast_spec() -> Dictionary:
	var m_idx: int = maxi(0, _ballast_mass_opt.selected) if _ballast_mass_opt != null else 2
	var mass_g: int = HydrostaticAssemblySolver.BALLAST_MASS_OPTIONS_G[mini(m_idx, HydrostaticAssemblySolver.BALLAST_MASS_OPTIONS_G.size() - 1)]
	var mat_id: String = "steel" if (_ballast_mat_opt != null and _ballast_mat_opt.selected == 1) else "lead"
	return {"mass_kg": float(mass_g) * 0.001, "material": mat_id}


func is_ballast_symmetry_enabled() -> bool:
	return _ballast_sym_chk != null and _ballast_sym_chk.button_pressed


func _build_ui() -> void:
	# LEFT PANEL: Enclosure, Tether, Cuttable Foam Blocks & Live Balance Summary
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
	lv.add_theme_constant_override("separation", 5)
	lscroll.add_child(lv)

	CockpitTheme.make_section_header(lv, "1. BASINÇLI HAZNE" if TetherSim.TETHER_SUSPENDED else "1. BASINÇLI HAZNE & KABLO TİPİ", false)

	_enclosure_opt = OptionButton.new()
	_enclosure_opt.add_item("3\" Akrilik Tüp (1.42L İç Hava | 100m)", 0)
	_enclosure_opt.add_item("4\" Akrilik Tüp (2.43L İç Hava | 100m)", 1)
	_enclosure_opt.add_item("4\" Alüminyum 6061 Tüp (2.43L | 300m | Soğutmalı)", 2)
	_enclosure_opt.add_item("ATLAS Derin Su (400 m)", 3)
	_enclosure_opt.item_selected.connect(func(idx: int):
		if _suppress or _config == null: return
		var keys := ["acrylic_3in", "acrylic_4in", "aluminum_4in", "atlas_400"]
		var k: String = keys[clampi(idx, 0, keys.size() - 1)]
		_config.enclosure = (HydrostaticAssemblySolver.ENCLOSURE_PRESETS[k] as Dictionary).duplicate(true)
		_recompute_and_notify()
	)
	lv.add_child(_enclosure_opt)

	_tether_opt = OptionButton.new()
	for kind in TetherSim.CABLES:
		_tether_opt.add_item("Kablo  /  " + TetherSim.cable_label(kind))
		_tether_opt.set_item_metadata(_tether_opt.item_count - 1, kind)
	_tether_opt.item_selected.connect(func(idx: int):
		if _suppress or _config == null: return
		_config.tether_type = str(_tether_opt.get_item_metadata(idx))
		balance_changed.emit()
	)
	_tether_opt.visible = not TetherSim.TETHER_SUSPENDED
	lv.add_child(_tether_opt)

	CockpitTheme.make_section_header(lv, "2. MODÜLER KÖPÜK KESME & TAŞIMA", true)

	_foam_grade_opt = OptionButton.new()
	_foam_grade_opt.add_item("Ekonomik EPS Köpük (120 kg/m³ | 30m Sıkışır)", 0)
	_foam_grade_opt.add_item("Epoksi Mikrobalon (380 kg/m³ | 100m)", 1)
	_foam_grade_opt.add_item("Derin Deniz Sentetik (480 kg/m³ | 300m BlueROV2)", 2)
	_foam_grade_opt.add_item("ATLAS Sentetik (480 kg/m³ | 400 m)", 3)
	_foam_grade_opt.item_selected.connect(func(idx: int):
		if _suppress or _config == null: return
		var gmap := ["eps_30m", "epoxy_100m", "syntactic_300m", "syntactic_400m"]
		var gid: String = gmap[clampi(idx, 0, gmap.size() - 1)]
		var gspec: Dictionary = HydrostaticAssemblySolver.FOAM_GRADES[gid] as Dictionary
		for fb in _config.foam_blocks:
			fb["grade"] = gid
			fb["density_kg_m3"] = float(gspec["density_kg_m3"])
			fb["compressibility_per_m"] = float(gspec["compressibility_per_m"])
		_recompute_and_notify()
	)
	lv.add_child(_foam_grade_opt)

	_foam_list = ItemList.new()
	_foam_list.custom_minimum_size = Vector2(0, 88)
	_foam_list.item_selected.connect(func(idx: int):
		_selected_foam_idx = idx
		_sync_foam_sliders()
		selection_requested.emit("foam", idx)
	)
	lv.add_child(_foam_list)

	var foam_btn_r1 := HBoxContainer.new()
	foam_btn_r1.add_theme_constant_override("separation", 4)
	lv.add_child(foam_btn_r1)

	_foam_enable_chk = CheckBox.new()
	_foam_enable_chk.text = "Aktif"
	_foam_enable_chk.toggled.connect(func(v: bool):
		if _suppress or _config == null: return
		if _selected_foam_idx >= 0 and _selected_foam_idx < _config.foam_blocks.size():
			_config.foam_blocks[_selected_foam_idx]["enabled"] = v
			_recompute_and_notify()
	)
	foam_btn_r1.add_child(_foam_enable_chk)

	var btn_add_foam := Button.new()
	btn_add_foam.text = "+ Blok Ekle"
	btn_add_foam.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_add_foam.add_theme_font_size_override("font_size", 10)
	btn_add_foam.pressed.connect(func():
		if _config == null: return
		var idx_n: int = _config.foam_blocks.size() + 1
		var gmap := ["eps_30m", "epoxy_100m", "syntactic_300m", "syntactic_400m"]
		var sel_gi: int = clampi(_foam_grade_opt.selected if _foam_grade_opt != null else 2, 0, gmap.size() - 1)
		var gid: String = gmap[sel_gi]
		var block_sz := Vector3(0.13, 0.055, 0.11)
		var deck_y: float = 0.095
		if _config.has_meta("cad_deck_top_y"):
			deck_y = float(_config.get_meta("cad_deck_top_y"))
		elif not _config.cad_file_path.is_empty():
			deck_y = _config.hull_size_hint.y * 0.45
		elif _config.hull_size_hint.y > 0.05:
			deck_y = _config.hull_size_hint.y * 0.40
		var foam_y: float = deck_y - 0.002 + block_sz.y * 0.5
		_config.foam_blocks.append(HydrostaticAssemblySolver.make_foam_block(
			"foam_c%d" % idx_n, "Ek Köpük #%d" % idx_n, Vector3(0.0, foam_y, 0.0), block_sz, gid
		))
		_selected_foam_idx = _config.foam_blocks.size() - 1
		_recompute_and_notify()
		selection_requested.emit("foam", _selected_foam_idx)
	)
	foam_btn_r1.add_child(btn_add_foam)

	var btn_del_foam := Button.new()
	btn_del_foam.text = "Sil"
	btn_del_foam.add_theme_font_size_override("font_size", 10)
	btn_del_foam.pressed.connect(func():
		if _config == null or _selected_foam_idx < 0 or _selected_foam_idx >= _config.foam_blocks.size(): return
		_config.foam_blocks.remove_at(_selected_foam_idx)
		_selected_foam_idx = maxi(0, mini(_selected_foam_idx, _config.foam_blocks.size() - 1))
		_recompute_and_notify()
	)
	foam_btn_r1.add_child(btn_del_foam)

	_sl_cut_x = _add_cut_slider(lv, "✂ Genişlik Kesimi (X)", func(v: float): _on_cut_edited(0, v))
	_lbl_cut_x = _sl_cut_x.get_meta("lbl") as Label
	_sl_cut_y = _add_cut_slider(lv, "✂ Kalınlık Kesimi (Y)", func(v: float): _on_cut_edited(1, v))
	_lbl_cut_y = _sl_cut_y.get_meta("lbl") as Label
	_sl_cut_z = _add_cut_slider(lv, "✂ Uzunluk Kesimi (Z)", func(v: float): _on_cut_edited(2, v))
	_lbl_cut_z = _sl_cut_z.get_meta("lbl") as Label

	var foam_btn_r2 := HBoxContainer.new()
	foam_btn_r2.add_theme_constant_override("separation", 4)
	lv.add_child(foam_btn_r2)

	var btn_center_foam := Button.new()
	btn_center_foam.text = "🎯 Köpüğü Ortala"
	btn_center_foam.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_center_foam.add_theme_font_size_override("font_size", 10)
	btn_center_foam.pressed.connect(center_all_foam_blocks)
	foam_btn_r2.add_child(btn_center_foam)

	var btn_strip_foam := Button.new()
	btn_strip_foam.text = "🗑 Köpüksüz"
	btn_strip_foam.add_theme_font_size_override("font_size", 10)
	btn_strip_foam.pressed.connect(func():
		if _config == null: return
		for fb in _config.foam_blocks:
			fb["enabled"] = false
		_recompute_and_notify()
	)
	foam_btn_r2.add_child(btn_strip_foam)

	var btn_rst_foam := Button.new()
	btn_rst_foam.text = "↺ Standart"
	btn_rst_foam.add_theme_font_size_override("font_size", 10)
	btn_rst_foam.pressed.connect(func():
		if _config == null: return
		_config.foam_blocks = HydrostaticAssemblySolver.build_default_foam_blocks(_config.variant_id, _config.hull_size_hint)
		_recompute_and_notify()
	)
	foam_btn_r2.add_child(btn_rst_foam)

	CockpitTheme.make_section_header(lv, "3. CANLI DENGE, OTO DENGELE & ÖĞRETİCİ", false)

	var gauge_p := PanelContainer.new()
	gauge_p.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_PLOT, CockpitTheme.BORDER_SUBTLE, 1, 6, 4))
	lv.add_child(gauge_p)
	_gauge_ctrl = Control.new()
	_gauge_ctrl.custom_minimum_size = Vector2(0, 118)
	_gauge_ctrl.draw.connect(func(): BalanceTutorialOverlay.draw_live_balance_gauge(_gauge_ctrl, _config))
	gauge_p.add_child(_gauge_ctrl)

	_hydro_rtl = RichTextLabel.new()
	_hydro_rtl.bbcode_enabled = true
	_hydro_rtl.fit_content = true
	_hydro_rtl.custom_minimum_size = Vector2(0, 88)
	_hydro_rtl.add_theme_font_size_override("normal_font_size", 11)
	lv.add_child(_hydro_rtl)

	var btn_auto := Button.new()
	btn_auto.text = "⚖  TEK TIKLA OTO DENGELE (+0.16 kgf | 0°)"
	btn_auto.custom_minimum_size = Vector2(0, 34)
	btn_auto.add_theme_font_size_override("font_size", 11)
	CockpitTheme.style_action_button(btn_auto, "green")
	btn_auto.pressed.connect(run_auto_balance)
	lv.add_child(btn_auto)

	_auto_bal_chk = CheckBox.new()
	_auto_bal_chk.text = "Ekipman takınca otomatik dengele"
	_auto_bal_chk.add_theme_font_size_override("font_size", 11)
	_auto_bal_chk.toggled.connect(func(v: bool):
		if _suppress or _config == null: return
		_config.auto_balance_on_equip = v
		if v:
			run_auto_balance()
		else:
			balance_changed.emit()
	)
	lv.add_child(_auto_bal_chk)

	var guide_row := HBoxContainer.new()
	guide_row.add_theme_constant_override("separation", 4)
	lv.add_child(guide_row)

	var btn_tut := Button.new()
	btn_tut.text = "📖 Dengeleme Öğreticisi"
	btn_tut.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_tut.add_theme_font_size_override("font_size", 10)
	CockpitTheme.style_action_button(btn_tut, "slate")
	btn_tut.pressed.connect(func(): tutorial_requested.emit())
	guide_row.add_child(btn_tut)

	var btn_adv := Button.new()
	btn_adv.text = "📐 Balast Tavsiyesi"
	btn_adv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_adv.add_theme_font_size_override("font_size", 10)
	CockpitTheme.style_action_button(btn_adv, "dark")
	btn_adv.pressed.connect(refresh_ballast_advice)
	guide_row.add_child(btn_adv)

	_advice_lbl = Label.new()
	_advice_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_advice_lbl.add_theme_font_size_override("font_size", 10)
	_advice_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_PRIMARY)
	lv.add_child(_advice_lbl)

	var btn_pool := Button.new()
	btn_pool.text = "💧 3sn SANAL DENGE HAVUZU TESTİ (Önizle)"
	btn_pool.custom_minimum_size = Vector2(0, 32)
	CockpitTheme.style_action_button(btn_pool, "charcoal")
	btn_pool.pressed.connect(func(): pool_test_toggled.emit())
	lv.add_child(btn_pool)

	# RIGHT PANEL: Detachable 3D Equipment & Lower-Skid Free Ballast Mounting
	var right_panel := PanelContainer.new()
	right_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	right_panel.offset_top = 56.0
	right_panel.offset_bottom = -28.0
	right_panel.offset_left = -384.0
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
	rv.add_theme_constant_override("separation", 5)
	rscroll.add_child(rv)

	CockpitTheme.make_section_header(rv, "4. HIZLI DONANIM KİTLERİ (SÖK-TAK)", true)

	var kit_row := HBoxContainer.new()
	kit_row.add_theme_constant_override("separation", 4)
	rv.add_child(kit_row)
	for kit_s in [["Çıplak + 2 LED", "bare_2led"], ["Zemin Tarama", "inspection_kit"], ["Tam Offshore", "full_offshore_kit"]]:
		var kb := Button.new()
		kb.text = str(kit_s[0])
		kb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		kb.add_theme_font_size_override("font_size", 10)
		var kid: String = str(kit_s[1])
		kb.pressed.connect(func():
			if _config == null: return
			_ensure_cad_modular_baseline()
			_config.apply_equipment_kit(kid)
			_recompute_and_notify()
		)
		kit_row.add_child(kb)
		_kit_btns[kid] = kb

	CockpitTheme.make_section_header(rv, "5. SÖKÜLEBİLİR EKİPMAN & SENSÖRLER", false)

	var gr_row := HBoxContainer.new()
	rv.add_child(gr_row)
	var glbl := Label.new()
	glbl.text = "Ön Görev (Tek Slot):"
	glbl.add_theme_font_size_override("font_size", 11)
	gr_row.add_child(glbl)
	_gripper_opt = OptionButton.new()
	_gripper_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gripper_opt.add_item("Yok (Sökülü / Boş Ray)", 0)
	_gripper_opt.add_item("Newton Kıskaç (+176g net)", 1)
	_gripper_opt.add_item("Halat / Ağ Kesici (+177g net)", 2)
	_gripper_opt.add_item("Temizleme Fırçası (+265g net)", 3)
	_gripper_opt.add_item("Kaldırma Balonu (+314g net)", 4)
	_gripper_opt.add_item("Termal Prob (+157g net)", 5)
	_gripper_opt.add_item("Ağır 5-DoF Manipülatör (+958g net)", 6)
	_gripper_opt.item_selected.connect(func(idx: int):
		if _suppress or _config == null: return
		var gtypes := ["none", "newton", "rope_cutter", "cleaning_brush", "lift_bag", "thermal_probe", "heavy_arm_5dof"]
		var next_key: String = gtypes[clampi(idx, 0, gtypes.size() - 1)]
		var cur_key: String = _config.get_front_tool_id()
		if cur_key != "none" and next_key != "none" and next_key != cur_key and _slot_conflict_dlg != null:
			_pending_tool_key = next_key
			_slot_conflict_dlg.dialog_text = "PayloadTray_Fwd yuvası zaten dolu (%s).\nMevcut ekipmanı söküp '%s' ile değiştirmek istiyor musunuz?" % [cur_key, next_key]
			_slot_conflict_dlg.popup_centered()
			return
		_config.set_front_tool(next_key)
		_recompute_and_notify(true)
	)
	gr_row.add_child(_gripper_opt)

	_slot_conflict_dlg = ConfirmationDialog.new()
	_slot_conflict_dlg.title = "Konum Dolu — Ekipman Çakışma Uyarısı"
	_slot_conflict_dlg.ok_button_text = "Değiştir"
	_slot_conflict_dlg.cancel_button_text = "İptal"
	_slot_conflict_dlg.confirmed.connect(func():
		if _config != null and not _pending_tool_key.is_empty():
			_config.set_front_tool(_pending_tool_key)
			_pending_tool_key = ""
			_recompute_and_notify(true)
	)
	_slot_conflict_dlg.canceled.connect(func():
		_pending_tool_key = ""
		refresh_all()
	)
	add_child(_slot_conflict_dlg)

	_mount_hint = Label.new()
	_mount_hint.text = "Sabit kamera ve ek ışıklar için atölyede Yerleşim sekmesini kullan."
	_mount_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mount_hint.add_theme_font_size_override("font_size", 12)
	rv.add_child(_mount_hint)
	var led_row := HBoxContainer.new()
	led_row.add_theme_constant_override("separation", 4)
	rv.add_child(led_row)
	_led_count_lbl = Label.new()
	_led_count_lbl.text = "Lumen LED: 2x"
	_led_count_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_led_count_lbl.add_theme_font_size_override("font_size", 11)
	led_row.add_child(_led_count_lbl)

	var btn_led_add := Button.new()
	btn_led_add.text = "+ LED"
	btn_led_add.add_theme_font_size_override("font_size", 10)
	btn_led_add.pressed.connect(func():
		if _config == null or _config.lights.size() >= 6: return
		var n_l: int = _config.lights.size()
		var side_s: float = -1.0 if (n_l % 2 == 0) else 1.0
		var tier: int = n_l / 2
		var m_idx: int = _led_mount_opt.selected if _led_mount_opt != null else 0
		var lpos: Array = [side_s * (0.115 + float(tier) * 0.045), 0.048, -0.215]
		var lrot: Array = [-6.0, side_s * -8.0, 0.0]
		var lname: String = "Ön Üst LED #%d" % (n_l + 1)
		if m_idx == 1: # Ön Alt
			lpos = [side_s * (0.115 + float(tier) * 0.040), -0.075, -0.215]
			lrot = [-14.0, side_s * -6.0, 0.0]
			lname = "Ön Alt LED #%d" % (n_l + 1)
		elif m_idx == 2: # Alt Zemin
			lpos = [side_s * (0.105 + float(tier) * 0.035), -0.115, -0.040]
			lrot = [-85.0, 0.0, 0.0]
			lname = "Alt Zemin LED #%d" % (n_l + 1)
		elif m_idx == 3: # Arka Kablo
			lpos = [side_s * (0.105 + float(tier) * 0.035), 0.040, 0.215]
			lrot = [-10.0, 180.0, 0.0]
			lname = "Arka Kablo LED #%d" % (n_l + 1)
		_config.lights.append({
			"name": lname,
			"position": lpos,
			"rotation_deg": lrot,
			"lumens": 1800.0, "range": 26.0, "angle_deg": 48.0, "enabled": true,
		})
		_recompute_and_notify(true)
		selection_requested.emit("light", _config.lights.size() - 1)
	)
	led_row.add_child(btn_led_add)

	var btn_led_rem := Button.new()
	btn_led_rem.text = "- LED"
	btn_led_rem.add_theme_font_size_override("font_size", 10)
	btn_led_rem.pressed.connect(func():
		if _config == null or _config.lights.is_empty(): return
		_config.lights.pop_back()
		_recompute_and_notify(true)
	)
	led_row.add_child(btn_led_rem)

	_led_mount_opt = OptionButton.new()
	_led_mount_opt.add_item("LED Ray Konumu: Ön Üst Ray (Standart)", 0)
	_led_mount_opt.add_item("LED Ray Konumu: Ön Alt Kıskaç Işığı", 1)
	_led_mount_opt.add_item("LED Ray Konumu: Alt Zemin Tarama (-85°)", 2)
	_led_mount_opt.add_item("LED Ray Konumu: Arka Kablo İzleme (180°)", 3)
	rv.add_child(_led_mount_opt)

	_aux_cam_chk = CheckBox.new()
	_aux_cam_chk.text = "2. Sabit Kamera (+97g net) — Konum:"
	_aux_cam_chk.toggled.connect(func(v: bool):
		if _suppress or _config == null: return
		var ac: Dictionary = _config.accessories.get("aux_camera", {}) as Dictionary
		ac["enabled"] = v
		_config.accessories["aux_camera"] = ac
		_recompute_and_notify(true)
	)
	rv.add_child(_aux_cam_chk)

	_aux_preset_opt = OptionButton.new()
	_aux_preset_opt.add_item("Alt Zemin Tarama (-90°)", 0)
	_aux_preset_opt.add_item("Arka Kablo & Pervane (180°)", 1)
	_aux_preset_opt.add_item("Ön-Alt Kıskaç Yakın (-25°)", 2)
	_aux_preset_opt.item_selected.connect(func(idx: int):
		if _suppress or _config == null: return
		var pkeys := ["downward", "rear_tether", "gripper_close"]
		var pk: String = pkeys[clampi(idx, 0, pkeys.size() - 1)]
		var ps: Dictionary = HydrostaticAssemblySolver.AUX_CAM_PRESETS[pk] as Dictionary
		var ac: Dictionary = _config.accessories.get("aux_camera", {}) as Dictionary
		ac["preset"] = pk
		ac["position"] = (ps["position"] as Array).duplicate()
		ac["rotation_deg"] = (ps["rotation_deg"] as Array).duplicate()
		_config.accessories["aux_camera"] = ac
		_recompute_and_notify()
	)
	rv.add_child(_aux_preset_opt)

	_chk_sonar = _add_acc_chk(rv, "Ping360 Tarama Sonarı (+175g net)", "has_sonar")
	_chk_altimeter = _add_acc_chk(rv, "Ping1D Altimetre (+103g net)", "has_altimeter")
	_chk_dvl = _add_acc_chk(rv, "DVL-A50 Alt Hız Sensörü (+225g net)", "has_dvl")
	_chk_lasers = _add_acc_chk(rv, "10 cm Çift Lazer Ölçekleme (+88g net)", "has_lasers")
	_chk_extra_batt = _add_acc_chk(rv, "Ek 4S LiPo Batarya Tüpü (+669g net)", "extra_battery")

	CockpitTheme.make_section_header(rv, "6. ALT ŞASİ SERBEST BALAST MONTAJI", true)

	var b_pick_row := HBoxContainer.new()
	b_pick_row.add_theme_constant_override("separation", 4)
	rv.add_child(b_pick_row)
	_ballast_mass_opt = OptionButton.new()
	for mg in HydrostaticAssemblySolver.BALLAST_MASS_OPTIONS_G:
		_ballast_mass_opt.add_item("%d g" % mg, mg)
	_ballast_mass_opt.select(2) # 200 g default
	b_pick_row.add_child(_ballast_mass_opt)

	_ballast_mat_opt = OptionButton.new()
	_ballast_mat_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ballast_mat_opt.add_item("Kurşun", 0)
	_ballast_mat_opt.add_item("Paslanmaz Çelik", 1)
	b_pick_row.add_child(_ballast_mat_opt)

	_ballast_sym_chk = CheckBox.new()
	_ballast_sym_chk.text = "X-Simetrik İkiz Yerleştir"
	_ballast_sym_chk.button_pressed = true
	rv.add_child(_ballast_sym_chk)

	var b_act_row := HBoxContainer.new()
	b_act_row.add_theme_constant_override("separation", 4)
	rv.add_child(b_act_row)

	var btn_place_b := Button.new()
	btn_place_b.text = "🎯 3B Tıkla & Ağırlık Tak"
	btn_place_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_place_b.add_theme_font_size_override("font_size", 10)
	CockpitTheme.style_action_button(btn_place_b, "green")
	btn_place_b.pressed.connect(func():
		var sp := get_selected_ballast_spec()
		place_ballast_requested.emit(float(sp["mass_kg"]), str(sp["material"]))
	)
	b_act_row.add_child(btn_place_b)

	var btn_quick_aft := Button.new()
	btn_quick_aft.text = "+ Arka"
	btn_quick_aft.add_theme_font_size_override("font_size", 10)
	btn_quick_aft.pressed.connect(func(): _quick_add_ballast(0.135))
	b_act_row.add_child(btn_quick_aft)

	var btn_quick_fwd := Button.new()
	btn_quick_fwd.text = "+ Ön"
	btn_quick_fwd.add_theme_font_size_override("font_size", 10)
	btn_quick_fwd.pressed.connect(func(): _quick_add_ballast(-0.135))
	b_act_row.add_child(btn_quick_fwd)

	_ballast_list = ItemList.new()
	_ballast_list.custom_minimum_size = Vector2(0, 86)
	_ballast_list.item_selected.connect(func(idx: int):
		_selected_ballast_idx = idx
		selection_requested.emit("ballast", idx)
	)
	rv.add_child(_ballast_list)

	var b_rem_row := HBoxContainer.new()
	b_rem_row.add_theme_constant_override("separation", 4)
	rv.add_child(b_rem_row)
	var btn_del_b := Button.new()
	btn_del_b.text = "Seçili Ağırlığı Sök"
	btn_del_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_del_b.add_theme_font_size_override("font_size", 10)
	btn_del_b.pressed.connect(func():
		if _config == null or _selected_ballast_idx < 0 or _selected_ballast_idx >= _config.ballast_weights.size(): return
		_config.ballast_weights.remove_at(_selected_ballast_idx)
		_selected_ballast_idx = maxi(0, mini(_selected_ballast_idx, _config.ballast_weights.size() - 1))
		_recompute_and_notify()
	)
	b_rem_row.add_child(btn_del_b)

	var btn_clr_b := Button.new()
	btn_clr_b.text = "🗑 Tüm Ağırlıkları Sök"
	btn_clr_b.add_theme_font_size_override("font_size", 10)
	btn_clr_b.pressed.connect(func():
		if _config == null: return
		_config.ballast_weights.clear()
		_recompute_and_notify()
	)
	b_rem_row.add_child(btn_clr_b)

	var btn_rst_b := Button.new()
	btn_rst_b.text = "↺ Stok"
	btn_rst_b.add_theme_font_size_override("font_size", 10)
	btn_rst_b.pressed.connect(func():
		if _config == null: return
		_config.ballast_weights = HydrostaticAssemblySolver.build_default_ballast_weights(_config.variant_id, _config.hull_size_hint)
		_recompute_and_notify()
	)
	b_rem_row.add_child(btn_rst_b)


func _add_cut_slider(parent: Control, title_s: String, cb: Callable) -> HSlider:
	var hb := HBoxContainer.new()
	parent.add_child(hb)
	var l := Label.new()
	l.text = "%s: %%100" % title_s
	l.custom_minimum_size = Vector2(152, 0)
	l.add_theme_font_size_override("font_size", 10)
	hb.add_child(l)
	var sl := HSlider.new()
	sl.min_value = 0.15; sl.max_value = 1.0; sl.step = 0.05; sl.value = 1.0
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.set_meta("lbl", l)
	sl.set_meta("prefix", title_s)
	sl.value_changed.connect(func(v: float):
		l.text = "%s: %%%d" % [title_s, int(roundf(v * 100.0))]
		cb.call(v)
	)
	hb.add_child(sl)
	return sl


func _add_acc_chk(parent: Control, text_s: String, key_s: String) -> CheckBox:
	var chk := CheckBox.new()
	chk.text = text_s
	chk.add_theme_font_size_override("font_size", 11)
	chk.toggled.connect(func(v: bool):
		if _suppress or _config == null: return
		_config.accessories[key_s] = v
		if not v:
			var mounts: Dictionary = _config.accessories.get("mount_layout", {}).duplicate(true)
			if mounts.erase(key_s.trim_prefix("has_")):
				_config.apply_mount_layout(mounts)
		_recompute_and_notify(true)
	)
	parent.add_child(chk)
	return chk


func _on_cut_edited(axis_i: int, val: float) -> void:
	if _suppress or _config == null:
		return
	if _selected_foam_idx < 0 or _selected_foam_idx >= _config.foam_blocks.size():
		return
	var fb: Dictionary = _config.foam_blocks[_selected_foam_idx]
	var sc: Array = fb.get("cut_scale_xyz", [1.0, 1.0, 1.0])
	while sc.size() < 3:
		sc.append(1.0)
	sc[axis_i] = val
	fb["cut_scale_xyz"] = sc
	_recompute_and_notify()


func center_all_foam_blocks() -> void:
	if _config == null:
		return
	for fb in _config.foam_blocks:
		var pos_arr: Array = fb.get("position", [0.0, 0.10, 0.0])
		var keep_y: float = float(pos_arr[1]) if pos_arr.size() >= 2 else 0.10
		var keep_z: float = float(pos_arr[2]) if pos_arr.size() >= 3 else 0.0
		fb["position"] = [0.0, keep_y, keep_z]
	_recompute_and_notify()


func _quick_add_ballast(z_m: float) -> void:
	if _config == null:
		return
	var sp := get_selected_ballast_spec()
	var m_kg: float = float(sp["mass_kg"])
	var mat_id: String = str(sp["material"])
	var mass_g: int = int(roundf(m_kg * 1000.0))
	var y_b: float = -0.072 * clampf(_config.hull_size_hint.y / 0.254, 0.7, 1.8)
	var x_off: float = 0.145 * clampf(_config.hull_size_hint.x / 0.338, 0.7, 2.0)
	if is_ballast_symmetry_enabled():
		_config.ballast_weights.append(HydrostaticAssemblySolver.make_ballast_weight(
			"bw_%d_l" % (_config.ballast_weights.size() + 1), "Sol %dg (%s)" % [mass_g, mat_id], Vector3(-x_off, y_b, z_m), m_kg, mat_id
		))
		_config.ballast_weights.append(HydrostaticAssemblySolver.make_ballast_weight(
			"bw_%d_r" % (_config.ballast_weights.size() + 1), "Sağ %dg (%s)" % [mass_g, mat_id], Vector3(x_off, y_b, z_m), m_kg, mat_id
		))
	else:
		_config.ballast_weights.append(HydrostaticAssemblySolver.make_ballast_weight(
			"bw_%d" % (_config.ballast_weights.size() + 1), "Merkez %dg (%s)" % [mass_g, mat_id], Vector3(0.0, y_b, z_m), m_kg, mat_id
		))
	_selected_ballast_idx = maxi(0, _config.ballast_weights.size() - 1)
	_recompute_and_notify()
	selection_requested.emit("ballast", _selected_ballast_idx)


func _ensure_cad_modular_baseline(enable_modular: bool = true) -> void:
	if _config == null:
		return
	# When an older or manually-tuned custom CAD .rov.json (use_modular_hydrostatics=false) is opened/edited in Tab 2,
	# lock in its existing hull dry mass/volume/CoG/CoB as cad_base_* BEFORE any ballast/foam/sensor edits so adding
	# +400g ballast adds smoothly on top of the real custom CAD mass instead of falling back to BlueROV2 Standard!
	if not _config.cad_file_path.is_empty() and _config.cad_base_mass_kg <= 0.05:
		var orig_m: float = maxf(0.5, _config.dry_mass_kg)
		var orig_v: float = maxf(0.5, _config.displaced_volume_liters)
		var orig_cog: Vector3 = _config.cog_offset
		var orig_cob: Vector3 = _config.cob_offset
		_config.cad_base_mass_kg = 0.06
		_config.cad_base_volume_l = 0.20
		_config.cad_base_cog = orig_cog
		_config.cad_base_cob = orig_cob
		var probe: Dictionary = HydrostaticAssemblySolver.solve(_config)
		var non_hull_m: float = maxf(0.0, float(probe["dry_mass_kg"]) - 0.06)
		var non_hull_v: float = maxf(0.0, float(probe["displaced_volume_liters"]) - 0.20)
		_config.cad_base_mass_kg = maxf(0.5, orig_m - non_hull_m)
		_config.cad_base_volume_l = maxf(0.25, orig_v - non_hull_v)
		_config.cad_base_cog = orig_cog
		_config.cad_base_cob = orig_cob
	if enable_modular:
		_config.use_modular_hydrostatics = true


func run_auto_balance() -> Dictionary:
	if _config == null:
		return {"ok": false}
	_ensure_cad_modular_baseline()
	var res: Dictionary = HydrostaticAssemblySolver.auto_balance_config(_config, 0.16, _config.water_density)
	refresh_all()
	if _advice_lbl != null:
		_advice_lbl.text = str(res.get("summary_tr", ""))
	balance_changed.emit()
	return res


func _recompute_and_notify(is_equip_change: bool = false) -> void:
	if _config == null:
		return
	_ensure_cad_modular_baseline()
	if is_equip_change and _config.auto_balance_on_equip:
		var res: Dictionary = HydrostaticAssemblySolver.auto_balance_config(_config, 0.16, _config.water_density)
		if _advice_lbl != null:
			_advice_lbl.text = str(res.get("summary_tr", ""))
	else:
		_config.sync_assembly_hydrostatics()
	refresh_all()
	balance_changed.emit()


func refresh_all() -> void:
	if _config == null:
		return
	_suppress = true

	var eid: String = str(_config.enclosure.get("id", "acrylic_4in"))
	_enclosure_opt.set_item_disabled(3, _config.variant_id != "atlas8")
	_enclosure_opt.select(3 if eid == "atlas_400" else (0 if eid == "acrylic_3in" else (2 if eid == "aluminum_4in" else 1)))
	_tether_opt.select(maxi(0, TetherSim.CABLES.keys().find(_config.tether_type)))

	if not _config.foam_blocks.is_empty():
		var gr0: String = str(_config.foam_blocks[0].get("grade", "syntactic_300m"))
		_foam_grade_opt.select(3 if gr0 == "syntactic_400m" else (0 if gr0 == "eps_30m" else (1 if gr0 == "epoxy_100m" else 2)))

	_foam_list.clear()
	for i in range(_config.foam_blocks.size()):
		var fb: Dictionary = _config.foam_blocks[i]
		var on_s: String = "" if bool(fb.get("enabled", true)) else " [KAPALI]"
		_foam_list.add_item("🧱 %s%s" % [str(fb.get("label", "Blok #%d" % (i + 1))), on_s])
	if _foam_list.item_count > 0:
		_selected_foam_idx = clampi(_selected_foam_idx, 0, _foam_list.item_count - 1)
		_foam_list.select(_selected_foam_idx)

	var ft_id: String = _config.get_front_tool_id()
	var ft_map := {"none": 0, "newton": 1, "rope_cutter": 2, "cleaning_brush": 3, "lift_bag": 4, "thermal_probe": 5, "heavy_arm_5dof": 6}
	_gripper_opt.select(int(ft_map.get(ft_id, 0)))
	_led_count_lbl.text = "Lumen LED Sayısı: %d× (0–6)" % _config.lights.size()
	var ac_raw: Variant = _config.accessories.get("aux_camera", {})
	var ac_d: Dictionary = ac_raw as Dictionary if ac_raw is Dictionary else {}
	_aux_cam_chk.button_pressed = bool(ac_d.get("enabled", false))
	var ap: String = str(ac_d.get("preset", "downward"))
	_aux_preset_opt.select(1 if ap == "rear_tether" else (2 if ap == "gripper_close" else 0))
	_chk_sonar.button_pressed = bool(_config.accessories.get("has_sonar", false))
	_chk_altimeter.button_pressed = bool(_config.accessories.get("has_altimeter", false))
	_chk_dvl.button_pressed = bool(_config.accessories.get("has_dvl", false))
	_chk_lasers.button_pressed = bool(_config.accessories.get("has_lasers", false))
	_chk_extra_batt.button_pressed = bool(_config.accessories.get("extra_battery", false))

	# Disable physically unsupported accessory slots on compact built-in Blender ROVs (e.g. MANTIS-4, ENGIN-X)
	var is_builtin_slot_check: bool = _config.cad_file_path.is_empty() and ROVAssetLoader.has_builtin_glb(_config.variant_id)
	_mount_hint.visible = is_builtin_slot_check
	_led_count_lbl.get_parent().visible = not is_builtin_slot_check
	_led_mount_opt.visible = not is_builtin_slot_check
	_aux_cam_chk.visible = not is_builtin_slot_check
	_aux_preset_opt.visible = not is_builtin_slot_check
	var mounted: Dictionary = _config.accessories.get("mount_layout", {})
	var vid_s: String = _config.variant_id
	_chk_sonar.disabled = is_builtin_slot_check and not mounted.has("sonar") and not ROVAssetLoader.variant_has_slot(vid_s, "Slot_Ping360")
	_chk_altimeter.disabled = is_builtin_slot_check and not mounted.has("altimeter") and not ROVAssetLoader.variant_has_slot(vid_s, "Slot_Ping1D")
	_chk_dvl.disabled = is_builtin_slot_check and not ROVAssetLoader.variant_has_slot(vid_s, "Slot_DVL")
	_chk_lasers.disabled = is_builtin_slot_check and not mounted.has("lasers") and not ROVAssetLoader.variant_has_slot(vid_s, "Slot_ScalingLasers")
	_chk_extra_batt.disabled = is_builtin_slot_check and not ROVAssetLoader.variant_has_slot(vid_s, "Slot_AuxBattery")
	var has_front: bool = not is_builtin_slot_check or ROVAssetLoader.variant_has_slot(vid_s, "Slot_FrontTool")
	for fi in [1, 2, 3, 4, 5]:
		_gripper_opt.set_item_disabled(fi, not has_front)
	_gripper_opt.set_item_disabled(6, is_builtin_slot_check and not ROVAssetLoader.variant_has_slot(vid_s, "Slot_HeavyArm"))
	_aux_preset_opt.set_item_disabled(0, is_builtin_slot_check and not ROVAssetLoader.variant_has_slot(vid_s, "Slot_AuxCam_Down"))
	_aux_preset_opt.set_item_disabled(1, is_builtin_slot_check and not ROVAssetLoader.variant_has_slot(vid_s, "Slot_AuxCam_Rear"))
	_aux_preset_opt.set_item_disabled(2, is_builtin_slot_check and not ROVAssetLoader.variant_has_slot(vid_s, "Slot_AuxCam_Fwd"))

	_ballast_list.clear()
	var b_sum_g: float = 0.0
	for i in range(_config.ballast_weights.size()):
		var bw: Dictionary = _config.ballast_weights[i]
		var mg: float = float(bw.get("mass_kg", 0.2)) * 1000.0
		b_sum_g += mg
		var bp: Array = bw.get("position", [0.0, 0.0, 0.0])
		_ballast_list.add_item("⚖ %s (%.0fg @ %.2f, %.2f)" % [str(bw.get("label", "Ağırlık")), mg, float(bp[0]), float(bp[2])])
	if _ballast_list.item_count > 0:
		_selected_ballast_idx = clampi(_selected_ballast_idx, 0, _ballast_list.item_count - 1)
		_ballast_list.select(_selected_ballast_idx)

	_sync_foam_sliders()
	if _auto_bal_chk != null:
		_auto_bal_chk.set_pressed_no_signal(_config.auto_balance_on_equip)
	var active_kit: String = _config.get_equipment_kit_id()
	for kk in _kit_btns.keys():
		var kb: Button = _kit_btns[kk] as Button
		if kb != null:
			CockpitTheme.style_action_button(kb, "slate" if str(kk) == active_kit else "dark")
	_refresh_hydro_summary(b_sum_g)
	if _gauge_ctrl != null:
		_gauge_ctrl.queue_redraw()
	_suppress = false


func _sync_foam_sliders() -> void:
	if _config == null or _selected_foam_idx < 0 or _selected_foam_idx >= _config.foam_blocks.size():
		return
	var fb: Dictionary = _config.foam_blocks[_selected_foam_idx]
	_foam_enable_chk.set_pressed_no_signal(bool(fb.get("enabled", true)))
	var sc: Array = fb.get("cut_scale_xyz", [1.0, 1.0, 1.0])
	var sx: float = float(sc[0]) if sc.size() > 0 else 1.0
	var sy: float = float(sc[1]) if sc.size() > 1 else 1.0
	var sz: float = float(sc[2]) if sc.size() > 2 else 1.0
	_sl_cut_x.set_value_no_signal(sx)
	_sl_cut_y.set_value_no_signal(sy)
	_sl_cut_z.set_value_no_signal(sz)
	_lbl_cut_x.text = "%s: %%%d" % [str(_sl_cut_x.get_meta("prefix")), int(roundf(sx * 100.0))]
	_lbl_cut_y.text = "%s: %%%d" % [str(_sl_cut_y.get_meta("prefix")), int(roundf(sy * 100.0))]
	_lbl_cut_z.text = "%s: %%%d" % [str(_sl_cut_z.get_meta("prefix")), int(roundf(sz * 100.0))]


func _refresh_hydro_summary(ballast_sum_g: float) -> void:
	if _config == null:
		return
	var h: Dictionary = _config.analyze_hydrostatics()
	var mx := ThrusterMixer.new()
	mx.rebuild(_config)
	var net_kgf: float = float(h["net_buoyancy_kgf"])
	var bg_cm: float = float(h["bg_y_m"]) * 100.0
	var st_p: float = float(h["static_pitch_deg"])
	var st_r: float = float(h["static_roll_deg"])
	var p_auth: String = "[color=#56e0a2]TAM AKTİF[/color]" if mx.has_pitch_authority() else "[color=#ff8588]YOK (6-Motor)[/color]"
	var txt: String = "• Kuru Kütle: [b]%.2f kg[/b] (Balast: %.0fg)  |  Hacim: [b]%.2f L[/b]\n" % [_config.dry_mass_kg, ballast_sum_g, _config.displaced_volume_liters]
	var nb_col: String = "#56e0a2" if (net_kgf >= 0.0 and net_kgf <= 0.6) else "#ff8588"
	txt += "• Net Yüzdürme: [color=%s][b]%+.2f kgf[/b][/color]  |  BG: [b]%.1f cm[/b]\n" % [nb_col, net_kgf, bg_cm]
	txt += "• Statik Eğim: Pitch [b]%.1f°[/b] | Roll [b]%.1f°[/b]\n" % [st_p, st_r]
	txt += "• Atalet Ixx/Izz: [b]%.3f / %.3f[/b] kg·m²  |  STABILIZE Pitch: %s" % [_config.inertia_override.x, _config.inertia_override.z, p_auth]
	_hydro_rtl.text = txt


func refresh_ballast_advice() -> void:
	if _config == null:
		return
	var adv: Dictionary = HydrostaticAssemblySolver.compute_ballast_recommendation(_config)
	_advice_lbl.text = str(adv["text"])
