class_name EnvironmentsPanel
extends CanvasLayer

## ROVLab — Ortamlar & Deniz Durumu Kontrol Merkezi (F8 / Ana Menü / Mühendislik)
## Manages:
##   - 5 Jerlov Natural Water Palettes (Open Sea IB, Coastal Reef II, Turbid Lake 3C, Night Abyss, Test Pool)
##   - 5 Beaufort Sea State Presets (B0 Pool .. B5 Offshore Storm)
##   - Interactive Draggable Current Compass Dial showing live Surface / Mid / Sub-Thermocline flow vectors
##   - Salinity (1000 / 1025 / 1030 kg/m³) with live hydrostatic buoyancy delta readout
##   - Dynamic 2-Octave Gusts, Compass Wander, 3-Layer Depth Shear & Reproducible Seed Generator

signal closed()
signal environment_changed(profile_id: int)
signal sea_state_changed()

const ENV_CARDS: Array[Dictionary] = [
	{"id": UnderwaterWorld.EnvironmentProfile.OPEN_SEA, "title": "🌊 Açık Deniz (Jerlov IB)", "desc": "Doğal derin okyanus mavisi, güneş kostikleri, 22m görüş"},
	{"id": UnderwaterWorld.EnvironmentProfile.COASTAL_REEF, "title": "🏝 Kıyı / Resif (Jerlov II)", "desc": "Ege/Marmara petrol-turkuazı, ılık sığ ışık, 14m görüş"},
	{"id": UnderwaterWorld.EnvironmentProfile.TURBID_LAKE, "title": "🌫 Bulanık Göl (Jerlov 3C)", "desc": "Zeytin-çamur liman suyu, ~4m görüş, 1000 kg/m³ tatlı su"},
	{"id": UnderwaterWorld.EnvironmentProfile.NIGHT_DIVE, "title": "🌑 Gece / Abisal Dalış", "desc": "Zifiri karanlık, hacimsel LED fener konileri kritik"},
	{"id": UnderwaterWorld.EnvironmentProfile.TEST_POOL, "title": "🧪 Kapalı Test Havuzu", "desc": "Berrak tatlı su (1000 kg/m³), durgun 0 m/s, kalibrasyon"},
]

var _world: UnderwaterWorld = null
var _cf: OceanCurrentField = null
var _suppress: bool = false
var _dive_locked: bool = false
var _sim_clock: float = 0.0
var _dragging_compass: bool = false

var _root: Control
var _seed_lbl: Label
var _lock_banner_lbl: Label = null
var _btn_rand: Button = null
var _btn_calm: Button = null
var _env_btns: Dictionary = {}
var _beaufort_btns: Dictionary = {}
var _sal_btns: Dictionary = {}
var _sal_delta_lbl: Label

var _sl_speed: HSlider
var _lbl_speed: Label
var _sl_wave: HSlider
var _lbl_wave: Label
var _sl_turb: HSlider
var _lbl_turb: Label
var _sl_thermo: HSlider
var _lbl_thermo: Label

var _chk_dynamic: CheckBox
var _chk_multilayer: CheckBox
var _sl_gust: HSlider
var _lbl_gust: Label
var _sl_wander: HSlider
var _lbl_wander: Label

var _compass_ctrl: Control
var _layers_rtl: RichTextLabel


func _ready() -> void:
	layer = 47
	visible = false
	_build_ui()
	CockpitTheme.disable_focus_tree(self)


func set_dive_locked(locked: bool) -> void:
	_dive_locked = locked
	if _lock_banner_lbl != null:
		_lock_banner_lbl.visible = locked
	for eid in _env_btns.keys():
		var eb: Button = _env_btns[eid] as Button
		if eb != null:
			eb.disabled = locked
			eb.tooltip_text = "🔒 Dalış sırasında ortam kilitli" if locked else ""
	if _btn_rand != null:
		_btn_rand.disabled = locked
	if _btn_calm != null:
		_btn_calm.disabled = locked


func bind_world(world: UnderwaterWorld) -> void:
	_world = world
	_cf = world.current_field if world != null else null
	refresh_ui()


func open_overlay() -> void:
	visible = true
	refresh_ui()


func close_overlay() -> void:
	visible = false
	_dragging_compass = false
	closed.emit()


func _process(delta: float) -> void:
	if not visible or _cf == null:
		return
	_sim_clock += delta
	if _compass_ctrl != null:
		_compass_ctrl.queue_redraw()
	_refresh_live_layer_readout()


func refresh_ui() -> void:
	if _world == null or _cf == null:
		return
	_suppress = true
	for eid in _env_btns.keys():
		var eb: Button = _env_btns[eid] as Button
		if eb != null:
			CockpitTheme.style_action_button(eb, "slate" if int(eid) == _world.env_profile else "dark")
	for bid in _beaufort_btns.keys():
		var bb: Button = _beaufort_btns[bid] as Button
		if bb != null:
			CockpitTheme.style_action_button(bb, "slate" if int(bid) == _cf.beaufort_preset else "dark")
	for rho_k in _sal_btns.keys():
		var sb: Button = _sal_btns[rho_k] as Button
		if sb != null:
			var is_sel: bool = absf(float(rho_k) - _cf.salinity_kg_m3) < 1.5
			CockpitTheme.style_action_button(sb, "slate" if is_sel else "dark")

	if _seed_lbl != null:
		_seed_lbl.text = "Seed: #%d" % _cf.seed_id
	if _sl_speed != null:
		_sl_speed.value = _cf.base_speed_mps
		_lbl_speed.text = "Akıntı Taban Hızı: %.2f m/s" % _cf.base_speed_mps
	if _sl_wave != null:
		_sl_wave.value = _cf.wave_height_m
		_lbl_wave.text = "Yüzey Dalga Yüksekliği: %.2f m" % _cf.wave_height_m
	if _sl_turb != null:
		_sl_turb.value = _cf.turbidity
		_lbl_turb.text = "Su Bulanıklığı (Optik): %.2f" % _cf.turbidity
	if _sl_thermo != null:
		_sl_thermo.value = _cf.thermocline_depth_m
		_lbl_thermo.text = "Termoklin Katman Derinliği: %.0f m" % _cf.thermocline_depth_m
	if _chk_dynamic != null:
		_chk_dynamic.button_pressed = _cf.dynamic_gusts_enabled
	if _chk_multilayer != null:
		_chk_multilayer.button_pressed = _cf.multilayer_shear_enabled
	if _sl_gust != null:
		_sl_gust.value = _cf.gust_strength * 100.0
		_lbl_gust.text = "Sağanak Şiddeti (Gust): ±%d%%" % int(roundf(_cf.gust_strength * 100.0))
	if _sl_wander != null:
		_sl_wander.value = _cf.dir_wander_deg
		_lbl_wander.text = "Yön Salınımı (Wander): ±%d°" % int(roundf(_cf.dir_wander_deg))

	if _sal_delta_lbl != null:
		var delta_gf: float = (_cf.salinity_kg_m3 - 1025.0) * 12.0 # 12 L reference ROV
		var desc_s: String = "Standart okyanus referansı (0 gf fark)"
		if delta_gf < -10.0:
			desc_s = "12 L ROV için %+.0f gf daha az kaldırma (araç hafif batar!)" % delta_gf
		elif delta_gf > 10.0:
			desc_s = "12 L ROV için %+.0f gf ek kaldırma (tuzlu suda yükselme eğilimi!)" % delta_gf
		_sal_delta_lbl.text = "Yoğunluk: %.0f kg/m³  —  %s" % [_cf.salinity_kg_m3, desc_s]

	_suppress = false
	_refresh_live_layer_readout()
	if _compass_ctrl != null:
		_compass_ctrl.queue_redraw()


func _refresh_live_layer_readout() -> void:
	if _layers_rtl == null or _cf == null:
		return
	var s: Dictionary = _cf.get_layer_summary(_sim_clock)
	var dyn_tag: String = "[color=#56e0a2][b]DİNAMİK SAĞANAK AÇIK[/b][/color]" if _cf.dynamic_gusts_enabled else "[color=#b8c1cc]SABİT AKIŞ[/color]"
	var sh_tag: String = "3-Katman Çapraz" if _cf.multilayer_shear_enabled else "Tek Katman Kayma"
	_layers_rtl.text = (
		"%s  |  %s\n" % [dyn_tag, sh_tag] +
		"[color=#6dc5f2]● Yüzey (0–6m):[/color]  [b]%.2f m/s[/b] @ %.0f°\n" % [float(s["surface_speed"]), float(s["surface_deg"])] +
		"[color=#56e0a2]● Orta (6–%.0fm):[/color] [b]%.2f m/s[/b] @ %.0f°\n" % [_cf.thermocline_depth_m, float(s["mid_speed"]), float(s["mid_deg"])] +
		"[color=#ff8588]● Derin (>%.0fm):[/color] [b]%.2f m/s[/b] @ %.0f°  (Dip <1.5m: %%38 fren)" % [_cf.thermocline_depth_m, float(s["deep_speed"]), float(s["deep_deg"])]
	)


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = CockpitTheme.get_theme()
	add_child(_root)

	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.06, 0.09, 0.12, 0.62)
	_root.add_child(backdrop)

	var card := PanelContainer.new()
	card.anchor_left = 0.07
	card.anchor_top = 0.05
	card.anchor_right = 0.93
	card.anchor_bottom = 0.95
	CockpitTheme.style_cockpit_glass(card, "cyan", 14)
	CockpitTheme.attach_corner_frame(card, Color(0.34, 0.84, 0.97, 0.72), 12.0, 1.7)
	_root.add_child(card)

	var main_v := VBoxContainer.new()
	main_v.add_theme_constant_override("separation", 10)
	card.add_child(main_v)

	# Header
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	main_v.add_child(hdr)

	var accent := ColorRect.new()
	accent.custom_minimum_size = Vector2(5, 28)
	accent.color = CockpitTheme.OCEAN_CYAN
	hdr.add_child(accent)

	var title := Label.new()
	title.text = "🌊  ORTAMLAR & DENİZ DURUMU // JERLOV OPTİK, BEAUFORT AKINTI & TUZLULUK"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", CockpitTheme.TEXT_PRIMARY)
	hdr.add_child(title)

	_seed_lbl = Label.new()
	_seed_lbl.text = "Seed: #10420"
	_seed_lbl.add_theme_font_size_override("font_size", 12)
	_seed_lbl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT)
	hdr.add_child(_seed_lbl)

	var btn_close := Button.new()
	btn_close.text = "✖  Kapat (Esc / F8)"
	CockpitTheme.style_action_button(btn_close, "red")
	btn_close.pressed.connect(close_overlay)
	hdr.add_child(btn_close)

	main_v.add_child(HSeparator.new())

	_lock_banner_lbl = Label.new()
	_lock_banner_lbl.text = "🔒 Dalış sırasında bölge ve su ortamı değiştirilemez. Değiştirmek için [Esc] → 'Dalışı Bitir / Bölge Değiştir' butonuna basın."
	_lock_banner_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lock_banner_lbl.add_theme_font_size_override("font_size", 11)
	_lock_banner_lbl.add_theme_color_override("font_color", Color(0.98, 0.76, 0.28))
	_lock_banner_lbl.visible = _dive_locked
	main_v.add_child(_lock_banner_lbl)

	# Body: 2 Columns
	var body_h := HBoxContainer.new()
	body_h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_h.add_theme_constant_override("separation", 16)
	main_v.add_child(body_h)

	# LEFT COLUMN: 5 Jerlov Palettes + Beaufort Presets + Physics Sliders + Salinity
	var left_sc := ScrollContainer.new()
	left_sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_sc.size_flags_stretch_ratio = 1.15
	left_sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body_h.add_child(left_sc)

	var lv := VBoxContainer.new()
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.add_theme_constant_override("separation", 7)
	left_sc.add_child(lv)

	CockpitTheme.make_section_header(lv, "1. SUALTI SU OPTİĞİ & JERLOV ORTAM PROFİLLERİ", false)
	for ec in ENV_CARDS:
		var eid: int = int(ec["id"])
		var eb := Button.new()
		eb.text = "%s\n   %s" % [str(ec["title"]), str(ec["desc"])]
		eb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		eb.add_theme_font_size_override("font_size", 11)
		CockpitTheme.style_action_button(eb, "dark")
		eb.pressed.connect(func(): _on_pick_environment(eid))
		lv.add_child(eb)
		_env_btns[eid] = eb

	lv.add_child(HSeparator.new())
	CockpitTheme.make_section_header(lv, "2. DENİZ DURUMU ÖN AYARLARI (BEAUFORT B0 – B5)", true)
	var b_row := HBoxContainer.new()
	b_row.add_theme_constant_override("separation", 5)
	lv.add_child(b_row)
	for bp in OceanCurrentField.PRESETS:
		var bid: int = int(bp["id"])
		var bb := Button.new()
		bb.text = str(bp["label"])
		bb.tooltip_text = str(bp["full_name"])
		bb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bb.add_theme_font_size_override("font_size", 11)
		CockpitTheme.style_action_button(bb, "dark")
		bb.pressed.connect(func(): _on_pick_beaufort(bid))
		b_row.add_child(bb)
		_beaufort_btns[bid] = bb

	var s_sp := _make_slider_row(lv, "Akıntı Taban Hızı: 0.00 m/s", 0.0, 2.0, 0.02, 0.0, func(v: float):
		if _suppress or _cf == null: return
		_cf.base_speed_mps = v
		_lbl_speed.text = "Akıntı Taban Hızı: %.2f m/s" % v
		sea_state_changed.emit()
	)
	_sl_speed = s_sp[0]; _lbl_speed = s_sp[1]

	var s_wv := _make_slider_row(lv, "Yüzey Dalga Yüksekliği: 0.14 m", 0.0, 1.5, 0.02, 0.14, func(v: float):
		if _suppress or _cf == null: return
		_cf.wave_height_m = v
		_lbl_wave.text = "Yüzey Dalga Yüksekliği: %.2f m" % v
		sea_state_changed.emit()
	)
	_sl_wave = s_wv[0]; _lbl_wave = s_wv[1]

	var s_tb := _make_slider_row(lv, "Su Bulanıklığı (Optik): 0.16", 0.0, 1.0, 0.02, 0.16, func(v: float):
		if _suppress or _cf == null: return
		_cf.turbidity = v
		_lbl_turb.text = "Su Bulanıklığı (Optik): %.2f" % v
		sea_state_changed.emit()
	)
	_sl_turb = s_tb[0]; _lbl_turb = s_tb[1]

	var s_th := _make_slider_row(lv, "Termoklin Katman Derinliği: 18 m", 6.0, 28.0, 1.0, 18.0, func(v: float):
		if _suppress or _cf == null: return
		_cf.thermocline_depth_m = v
		_lbl_thermo.text = "Termoklin Katman Derinliği: %.0f m" % v
		sea_state_changed.emit()
	)
	_sl_thermo = s_th[0]; _lbl_thermo = s_th[1]

	lv.add_child(HSeparator.new())
	CockpitTheme.make_section_header(lv, "3. SU TUZLULUĞU & HİDROSTATİK YOĞUNLUK", false)
	var sal_row := HBoxContainer.new()
	sal_row.add_theme_constant_override("separation", 6)
	lv.add_child(sal_row)
	for sd in [[1000.0, "Tatlı Su (1000)"], [1025.0, "Deniz (1025)"], [1030.0, "Akdeniz (1030)"]]:
		var rho_v: float = float(sd[0])
		var sb := Button.new()
		sb.text = str(sd[1])
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.add_theme_font_size_override("font_size", 11)
		CockpitTheme.style_action_button(sb, "dark")
		sb.pressed.connect(func():
			if _cf == null: return
			_cf.salinity_kg_m3 = rho_v
			refresh_ui()
			sea_state_changed.emit()
		)
		sal_row.add_child(sb)
		_sal_btns[rho_v] = sb

	_sal_delta_lbl = Label.new()
	_sal_delta_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sal_delta_lbl.add_theme_font_size_override("font_size", 11)
	_sal_delta_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	lv.add_child(_sal_delta_lbl)

	# RIGHT COLUMN: Interactive Current Compass + Dynamic Gust/Shear + Procedural Generator
	var right_sc := ScrollContainer.new()
	right_sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_sc.size_flags_stretch_ratio = 0.85
	right_sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body_h.add_child(right_sc)

	var rv := VBoxContainer.new()
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.add_theme_constant_override("separation", 8)
	right_sc.add_child(rv)

	CockpitTheme.make_section_header(rv, "4. CANLI AKINTI PUSULASI (TIKLA / SÜRÜKLE)", false)

	var comp_panel := PanelContainer.new()
	comp_panel.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_PLOT, CockpitTheme.BORDER_SUBTLE, 1, 8, 6))
	rv.add_child(comp_panel)

	_compass_ctrl = Control.new()
	_compass_ctrl.custom_minimum_size = Vector2(240, 230)
	_compass_ctrl.draw.connect(_draw_compass)
	_compass_ctrl.gui_input.connect(_on_compass_input)
	comp_panel.add_child(_compass_ctrl)

	_layers_rtl = RichTextLabel.new()
	_layers_rtl.bbcode_enabled = true
	_layers_rtl.fit_content = true
	_layers_rtl.custom_minimum_size = Vector2(0, 74)
	_layers_rtl.add_theme_font_size_override("normal_font_size", 11)
	rv.add_child(_layers_rtl)

	rv.add_child(HSeparator.new())
	CockpitTheme.make_section_header(rv, "5. RASTGELE DALGALANAN AKINTI & 3 KATMAN", true)

	_chk_dynamic = CheckBox.new()
	_chk_dynamic.text = "Rastgele Dalgalanan Akıntı (Sağanak & Yön Salınımı)"
	_chk_dynamic.toggled.connect(func(on: bool):
		if _suppress or _cf == null: return
		_cf.dynamic_gusts_enabled = on
		sea_state_changed.emit()
	)
	rv.add_child(_chk_dynamic)

	_chk_multilayer = CheckBox.new()
	_chk_multilayer.text = "3 Katmanlı Derinlik Kayması (Termoklin Çapraz Akıntı)"
	_chk_multilayer.toggled.connect(func(on: bool):
		if _suppress or _cf == null: return
		_cf.multilayer_shear_enabled = on
		sea_state_changed.emit()
	)
	rv.add_child(_chk_multilayer)

	var s_gs := _make_slider_row(rv, "Sağanak Şiddeti (Gust): ±30%", 0.0, 50.0, 5.0, 30.0, func(v: float):
		if _suppress or _cf == null: return
		_cf.gust_strength = v * 0.01
		_lbl_gust.text = "Sağanak Şiddeti (Gust): ±%d%%" % int(roundf(v))
		sea_state_changed.emit()
	)
	_sl_gust = s_gs[0]; _lbl_gust = s_gs[1]

	var s_wd := _make_slider_row(rv, "Yön Salınımı (Wander): ±28°", 0.0, 60.0, 2.0, 28.0, func(v: float):
		if _suppress or _cf == null: return
		_cf.dir_wander_deg = v
		_lbl_wander.text = "Yön Salınımı (Wander): ±%d°" % int(roundf(v))
		sea_state_changed.emit()
	)
	_sl_wander = s_wd[0]; _lbl_wander = s_wd[1]

	rv.add_child(HSeparator.new())

	var btn_rand := Button.new()
	btn_rand.text = "🎲  RASTGELE DENİZ ÜRET (YENİ SEED)"
	btn_rand.custom_minimum_size = Vector2(0, 40)
	btn_rand.add_theme_font_size_override("font_size", 13)
	CockpitTheme.style_action_button(btn_rand, "green")
	btn_rand.pressed.connect(_on_randomize_sea)
	rv.add_child(btn_rand)
	_btn_rand = btn_rand

	var btn_calm := Button.new()
	btn_calm.text = "↺  Durgun Açık Denize Sıfırla (0.0 m/s)"
	btn_calm.custom_minimum_size = Vector2(0, 30)
	CockpitTheme.style_action_button(btn_calm, "dark")
	btn_calm.pressed.connect(func():
		if _dive_locked or _cf == null: return
		_cf.apply_beaufort_preset(OceanCurrentField.BeaufortPreset.POOL_B0)
		_cf.salinity_kg_m3 = 1025.0
		_cf.wave_height_m = 0.14
		_cf.turbidity = 0.16
		_cf.base_speed_mps = 0.0
		environment_changed.emit(UnderwaterWorld.EnvironmentProfile.OPEN_SEA)
		sea_state_changed.emit()
		refresh_ui()
	)
	rv.add_child(btn_calm)
	_btn_calm = btn_calm


func _on_pick_environment(profile_id: int) -> void:
	if _dive_locked:
		refresh_ui()
		return
	if _cf != null:
		if profile_id == UnderwaterWorld.EnvironmentProfile.TEST_POOL:
			_cf.apply_beaufort_preset(OceanCurrentField.BeaufortPreset.POOL_B0)
		elif profile_id == UnderwaterWorld.EnvironmentProfile.TURBID_LAKE:
			_cf.salinity_kg_m3 = 1000.0
			_cf.turbidity = maxf(_cf.turbidity, 0.72)
		elif profile_id == UnderwaterWorld.EnvironmentProfile.COASTAL_REEF:
			_cf.salinity_kg_m3 = 1025.0
			_cf.turbidity = clampf(_cf.turbidity, 0.18, 0.36)
		else:
			_cf.salinity_kg_m3 = 1025.0
			if _cf.turbidity < 0.08:
				_cf.turbidity = 0.16
	environment_changed.emit(profile_id)
	sea_state_changed.emit()
	refresh_ui()


func _on_pick_beaufort(preset_id: int) -> void:
	if _cf == null:
		return
	_cf.apply_beaufort_preset(preset_id)
	if preset_id == OceanCurrentField.BeaufortPreset.POOL_B0 and not _dive_locked:
		environment_changed.emit(UnderwaterWorld.EnvironmentProfile.TEST_POOL)
	sea_state_changed.emit()
	refresh_ui()


func _on_randomize_sea() -> void:
	if _dive_locked or _cf == null:
		return
	var res: Dictionary = _cf.randomize_sea(-1)
	environment_changed.emit(int(res["env_profile"]))
	sea_state_changed.emit()
	refresh_ui()


func _on_compass_input(ev: InputEvent) -> void:
	if _cf == null:
		return
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging_compass = mb.pressed
			if mb.pressed:
				_set_dir_from_mouse(mb.position)
	elif ev is InputEventMouseMotion and _dragging_compass:
		_set_dir_from_mouse((ev as InputEventMouseMotion).position)


func _set_dir_from_mouse(pos: Vector2) -> void:
	var c: Vector2 = _compass_ctrl.size * 0.5
	var d: Vector2 = pos - c
	if d.length() < 6.0:
		return
	# Screen up (-Y) = North (0°), right (+X) = East (90°)
	var deg: float = fposmod(rad_to_deg(atan2(d.x, -d.y)), 360.0)
	_cf.base_dir_deg = roundf(deg / 5.0) * 5.0
	if _cf.base_speed_mps < 0.05:
		_cf.base_speed_mps = 0.25
	sea_state_changed.emit()
	refresh_ui()


func _draw_compass() -> void:
	if _compass_ctrl == null or _cf == null:
		return
	var sz: Vector2 = _compass_ctrl.size
	var c: Vector2 = sz * 0.5
	var r: float = minf(sz.x, sz.y) * 0.42
	var fnt: Font = ThemeDB.fallback_font

	# Outer dial & speed rings (0.5 / 1.0 / 1.5 m/s)
	_compass_ctrl.draw_circle(c, r, Color(0.18, 0.20, 0.23, 1.0))
	for frac in [0.33, 0.66, 1.0]:
		_compass_ctrl.draw_arc(c, r * frac, 0.0, TAU, 48, Color(0.45, 0.49, 0.54, 0.9), 1.2)
	for deg_i in range(0, 360, 30):
		var a: float = deg_to_rad(float(deg_i))
		var p1: Vector2 = c + Vector2(sin(a), -cos(a)) * (r * 0.90)
		var p2: Vector2 = c + Vector2(sin(a), -cos(a)) * r
		_compass_ctrl.draw_line(p1, p2, Color(0.62, 0.66, 0.72), 1.4 if deg_i % 90 == 0 else 1.0)

	# Cardinal labels
	_compass_ctrl.draw_string(fnt, c + Vector2(-4, -r - 5), "K", HORIZONTAL_ALIGNMENT_CENTER, -1, 11, CockpitTheme.TEXT_PRIMARY)
	_compass_ctrl.draw_string(fnt, c + Vector2(r + 6, 4), "D", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, CockpitTheme.TEXT_PRIMARY)
	_compass_ctrl.draw_string(fnt, c + Vector2(-4, r + 14), "G", HORIZONTAL_ALIGNMENT_CENTER, -1, 11, CockpitTheme.TEXT_PRIMARY)
	_compass_ctrl.draw_string(fnt, c + Vector2(-r - 15, 4), "B", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, CockpitTheme.TEXT_PRIMARY)

	# Draw 3 depth-layer flow arrows
	var s: Dictionary = _cf.get_layer_summary(_sim_clock)
	var layers := [
		[float(s["deep_speed"]), float(s["deep_deg"]), CockpitTheme.RED_BRIGHT, 2.6],
		[float(s["mid_speed"]), float(s["mid_deg"]), CockpitTheme.GREEN_BRIGHT, 3.0],
		[float(s["surface_speed"]), float(s["surface_deg"]), Color(0.42, 0.78, 0.96, 1.0), 2.4],
	]
	for ly in layers:
		var spd: float = float(ly[0])
		var ang: float = deg_to_rad(float(ly[1]))
		var col: Color = ly[2] as Color
		var w: float = float(ly[3])
		var len_px: float = clampf(spd / 1.5, 0.14, 1.0) * r if spd > 0.01 else r * 0.18
		var dir_v := Vector2(sin(ang), -cos(ang))
		var tip: Vector2 = c + dir_v * len_px
		_compass_ctrl.draw_line(c, tip, col, w)
		var perp := Vector2(-dir_v.y, dir_v.x)
		var ah1: Vector2 = tip - dir_v * 9.0 + perp * 4.5
		var ah2: Vector2 = tip - dir_v * 9.0 - perp * 4.5
		_compass_ctrl.draw_colored_polygon(PackedVector2Array([tip, ah1, ah2]), col)

	_compass_ctrl.draw_circle(c, 4.0, CockpitTheme.TEXT_PRIMARY)
	_compass_ctrl.draw_string(fnt, Vector2(8, 16), "Yön: %.0f° | %.2f m/s" % [_cf.base_dir_deg, _cf.base_speed_mps], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, CockpitTheme.TEXT_SECONDARY)


func _make_slider_row(parent: Control, init_txt: String, min_v: float, max_v: float, step_v: float, init_v: float, cb: Callable) -> Array:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	parent.add_child(box)
	var lbl := Label.new()
	lbl.text = init_txt
	lbl.add_theme_font_size_override("font_size", 11)
	box.add_child(lbl)
	var sl := HSlider.new()
	sl.min_value = min_v
	sl.max_value = max_v
	sl.step = step_v
	sl.value = init_v
	sl.value_changed.connect(cb)
	box.add_child(sl)
	return [sl, lbl]
