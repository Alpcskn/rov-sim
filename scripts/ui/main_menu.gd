class_name MainMenuOverlay
extends CanvasLayer

## Dive pause menu. Keep locked options out of the active route list.
##   - Dedicated Balance & Tutorial sub-branch + 1-Click Auto-Balance + External CAD UI cleanly hidden

signal resume_dive_requested()
signal end_dive_requested()
signal return_to_workshop_requested()
signal dive_site_selected(site_id: String)
signal mission_launch_requested(mission_id: int)
signal environment_selected(profile_id: int)
signal sea_state_changed()
signal variant_preview_requested(variant_id: String)
signal equipment_kit_requested(kit_id: String)
signal custom_design_selected(design_path: String)
signal custom_design_deleted(design_path: String)
signal auto_balance_requested()
signal auto_balance_mode_toggled(enabled: bool)
signal balance_tutorial_requested()
signal workshop_requested()
signal dyno_requested()
signal controls_requested()
signal environments_requested()
signal tutorials_toggled(enabled: bool)
signal tutorials_reset_requested()
signal world_markers_toggled(enabled: bool)
signal battery_drain_scale_changed(scale_val: float)
signal quit_requested()

const SHOW_EXTERNAL_CAD_UI: bool = true

const TREE_SCHEMA: Array[Dictionary] = [
	{
		"id": "ops",
		"title": "GÖREVLER",
		"default_page": "ops_summary",
		"children": [
			{"id": "ops_summary", "label": "Dalış özeti", "kind": "page"},
			{"id": "ops_missions", "label": "Görev seçimi", "kind": "page"},
		],
	},
	{
		"id": "workshop",
		"title": "ARAÇ VE EKİPMAN",
		"default_page": "ws_fleet",
		"children": [
			{"id": "ws_fleet", "label": "Hazır Araç Hangarı (9)", "kind": "page"},
			{"id": "ws_kits", "label": "Donanım Kiti & Ekipman", "kind": "page"},
			{"id": "ws_balance", "label": "Araç Dengeleme & Öğretici", "kind": "page"},
			{"id": "ws_garage", "label": "Kayıtlı araçlar", "kind": "page", "cad_only": true},
			{"id": "act_workshop", "label": "Mühendislik   F10", "kind": "action"},
			{"id": "act_dyno", "label": "Test Havuzu & Dyno Lab ↗", "kind": "action"},
		],
	},
	{
		"id": "env",
		"title": "DENİZ KOŞULLARI",
		"default_page": "env_water",
		"children": [
			{"id": "env_water", "label": "Su Profili & Jerlov Optiği (5)", "kind": "page"},
			{"id": "env_sea", "label": "Akıntı, Dalga & Beaufort", "kind": "page"},
			{"id": "env_salinity", "label": "Tuzluluk & Yoğunluk Fiziği", "kind": "page"},
			{"id": "act_env_full", "label": "Tam Ekran Pusula Paneli (F8) ↗", "kind": "action"},
		],
	},
	{
		"id": "sys",
		"title": "AYARLAR",
		"default_page": "sys_controls",
		"children": [
			{"id": "sys_controls", "label": "Klavye & ArduSub Joystick (F9)", "kind": "page"},
			{"id": "sys_shortcuts", "label": "Kokpit Kısayolları & Rehber", "kind": "page"},
		],
	},
]

const ENV_CARDS: Array[Dictionary] = [
	{"id": UnderwaterWorld.EnvironmentProfile.OPEN_SEA, "title": "🌊 Açık Deniz (Jerlov IB)", "desc": "Doğal derin okyanus mavisi, güneş kostikleri ve 22m görüş"},
	{"id": UnderwaterWorld.EnvironmentProfile.COASTAL_REEF, "title": "🏝 Kıyı / Resif (Jerlov II)", "desc": "Ege/Marmara petrol-turkuazı, ılık sığ ışık ve 14m görüş"},
	{"id": UnderwaterWorld.EnvironmentProfile.TURBID_LAKE, "title": "🌫 Bulanık Göl (Jerlov 3C)", "desc": "Zeytin-çamur liman suyu, ~4m görüş, 1000 kg/m³ tatlı su"},
	{"id": UnderwaterWorld.EnvironmentProfile.NIGHT_DIVE, "title": "🌑 Gece / Abisal Dalış", "desc": "Zifiri karanlık derin deniz, hacimsel LED huzmeleri kritik"},
	{"id": UnderwaterWorld.EnvironmentProfile.TEST_POOL, "title": "🧪 Kapalı Test Havuzu", "desc": "Berrak tatlı su (1000 kg/m³), durgun 0 m/s, kalibrasyon"},
]

const FLEET_LIST: Array = [
	["bluerov2_std", "KOBRA-6 TAKTİK (6× MITRAS)", "Dengeli 6-DoF vektörel keşif & müdahale ROV"],
	["bluerov2_heavy", "ANAKONDA-8 AĞIR İŞ (8× MITRAS)", "Tam Pitch/Roll otoritesi, 4 LED & yüksek yük kapasitesi"],
	["torpedo_hybrid", "ENGİN-X TORPİDO HİBRİT (6× MITRAS)", "Düşük dirençli yüksek sürat uzun menzil gövde"],
	["goliath_catamaran", "GOLYAT-8 ÇİFT GÖVDE (8× UTRAS)", "300 m ağır iş sınıfı · motor başına 11 kgf"],
	["micro_observer", "MANTİS-4 MİKRO KÜRE (4× M100)", "Dar alanlara giren ultra çevik kompakt gözlem aracı"],
	["piko4", "PİKO-4 KAFES", "4× M100 · mercek koruması · 60 m"],
	["marti6", "MARTI-6 KIYI", "6× MITRAS · koruma rayları · 100 m"],
	["akin6", "AKIN-6 SPRINT", "4× UTRAS + 2× MITRAS · 44 kgf ileri itiş"],
	["atlas8", "ATLAS-8 DERİN SU", "8× UTRAS · servis kafesi · 400 m"],
]

const MISSIONS_LIST: Array = [
	[MissionManager.MissionType.FREE_TEST, "00 // SERBEST SUALTI KEŞİF & TEST", "Kalibrasyon havuzu, 3 numune, 4 vana & hidrotermal bacalar"],
	[MissionManager.MissionType.SLALOM_RINGS, "01 // SLALOM ÇEVİKLİK KAPILARI", "8 taktik kapıdan zamana karşı tam 6-DoF slalom geçişi"],
	[MissionManager.MissionType.PIPELINE_INSPECT, "02 // BORU HATTI ACİL VANA KAPATMA", "4 yüksek basınçlı kaçağı sonar ile bul ve kıskaçla kapat"],
	[MissionManager.MissionType.BLACKBOX_RECOVERY, "03 // DERİN BATIK KARA KUTU (2.2 kg)", "30m karanlık kanyondan kara kutuyu al, akıntıda teslim et"],
	[MissionManager.MissionType.DEEP_STATION_KEEP, "04 // HİDROTERMAL BACA SABİT KALMA", "1.85 m/s termal yükseliş akımında DVL/manuel tutunma"],
	[MissionManager.MissionType.EMERGENCY_TMS_RETURN, "05 // MOTOR ARIZALI TMS ACİL DÖNÜŞ", "1 motor devre dışıyken RPI mikserle TMS kafesine yanaş"],
	[MissionManager.MissionType.COMMERCIAL_INSPECTION, "06 // TİCARİ TEMİZLİK & LAZERLİ FOTOĞRAF", "Yosun fırçala, 10 cm lazeri aç ve çatlak fotoğrafı çek"],
	[MissionManager.MissionType.HEAVY_SALVAGE_OPS, "07 // AĞIR KURTARMA (KALDIRMA BALONU +22kgf)", "16-19 kg batık yükü balonla şişirip yüzeye çıkar"],
]

var is_open: bool = false
var matte_backdrop_enabled: bool = false

var _world: UnderwaterWorld = null
var _live_vehicle: ROVVehicle
const InputCtrlRef := preload("res://scripts/core/input_controller.gd")
const USVConfigScript := preload("res://scripts/core/usv_config.gd")

var _input_ctrl: Node = null
var _active_cfg: ROVConfig = null
var _active_variant: String = "bluerov2_std"
var _active_site_id: String = "baslangic"
var _active_env_profile: int = UnderwaterWorld.EnvironmentProfile.OPEN_SEA
var _has_started_dive: bool = false
var _dive_locked: bool = false

var _expanded_branch: String = "ops"
var _active_page: String = "ops_summary"
var _suppress_ui: bool = false
var _sim_clock: float = 0.0
var _dragging_compass: bool = false

var _root: Control
var _backdrop_rect: ColorRect
var _reticle_bg: Control
var _title_lbl: Label
var _status_lbl: Label
var _btn_backdrop: Button
var _center_badge_lbl: Label
var _btn_resume: Button
var _btn_end_dive: Button
var _breadcrumb_lbl: Label

# Tree widgets
var _branch_btns: Dictionary = {}
var _branch_children_box: Dictionary = {}
var _leaf_btns: Dictionary = {}

# Contextual Detail Pages
var _pages: Dictionary = {}
var _summary_rtl: RichTextLabel
var _spec_rtl: RichTextLabel
var _kit_rtl: RichTextLabel
var _kit_auto_chk: CheckBox
var _bal_gauge_ctrl: Control
var _bal_rtl: RichTextLabel
var _bal_advice_lbl: Label
var _bal_auto_chk: CheckBox
var _variant_btns: Dictionary = {}
var _kit_btns: Dictionary = {}
var _garage_box: VBoxContainer
var _site_btns: Dictionary = {}
var _mission_btns: Dictionary = {}
var _site_heading: Control
var _mission_link: Button
var _btn_rand_sea: Button = null
var _env_btns: Dictionary = {}

# Sea-State & Salinity widgets inside Ortamlar sub-tree
var _beaufort_btns: Dictionary = {}
var _sl_speed: HSlider
var _lbl_speed: Label
var _sl_wave: HSlider
var _lbl_wave: Label
var _sl_turb: HSlider
var _lbl_turb: Label
var _chk_dynamic: CheckBox
var _chk_multilayer: CheckBox
var _seed_lbl: Label
var _mini_compass: Control
var _layers_rtl: RichTextLabel
var _sal_btns: Dictionary = {}
var _sal_rtl: RichTextLabel
var _sl_thermo: HSlider
var _lbl_thermo: Label
var _ctrl_rtl: RichTextLabel
var _ws_open_btns: Array[Button] = []
var _chk_tutorials: CheckBox = null
var _chk_world_markers: CheckBox = null
var _drain_btns: Dictionary = {}
var _tutorials_enabled_ui: bool = true
var _world_markers_enabled_ui: bool = true
var _battery_drain_scale_ui: float = 1.0


func _ready() -> void:
	layer = 30
	visible = false
	_build_ui()
	_apply_tree_state()
	CockpitTheme.disable_focus_tree(self)


func _process(delta: float) -> void:
	if not visible:
		return
	_sim_clock += delta
	if _active_page == "env_sea" and _mini_compass != null and _world != null and _world.current_field != null:
		_mini_compass.queue_redraw()
		_refresh_live_layers_text()


func bind_context(world: UnderwaterWorld, ic: Node, vehicle: ROVVehicle = null) -> void:
	_live_vehicle = vehicle
	_world = world
	_input_ctrl = ic
	if _world != null:
		_active_site_id = _world.dive_site_id
		_active_env_profile = _world.env_profile
	_refresh_all_detail_views()


func open_menu(cfg: ROVConfig, already_diving: bool = false) -> void:
	_active_variant = cfg.variant_id if cfg != null else ""
	is_open = true
	visible = true
	_has_started_dive = already_diving
	_btn_resume.text = "▶  DALIŞA DÖN    (Esc)" if already_diving else "▶  DALIŞA BAŞLA"
	refresh_garage()
	set_dive_locked(already_diving)
	if _world != null:
		set_dive_site(_world.dive_site_id)
	refresh_vehicle_spec(cfg)
	_refresh_all_detail_views()


func close_menu() -> void:
	is_open = false
	visible = false
	_dragging_compass = false


func set_matte_backdrop(matte_on: bool) -> void:
	matte_backdrop_enabled = matte_on
	if _backdrop_rect != null:
		_backdrop_rect.color = Color(0.21, 0.23, 0.26, 0.97) if matte_on else Color(0.12, 0.14, 0.17, 0.16)
	if _reticle_bg != null:
		_reticle_bg.visible = not matte_on
	if _btn_backdrop != null:
		_btn_backdrop.text = "🖼 Arka Plan: Mat Gri" if matte_on else "🖼 Arka Plan: 3B Araç"
		_menu_button(_btn_backdrop, "slate" if matte_on else "dark")


func set_dive_site(site_id: String) -> void:
	_active_site_id = site_id
	for sid in _site_btns.keys():
		var sb: Button = _site_btns[sid] as Button
		if sb != null:
			_menu_button(sb, "slate" if str(sid) == _active_site_id else "dark")
	for mid in _mission_btns.keys():
		var mb: Button = _mission_btns[mid] as Button
		if mb != null:
			var allow: bool = (int(mid) == MissionManager.MissionType.FREE_TEST) or (_active_site_id == "baslangic")
			mb.visible = allow
			mb.disabled = not allow
			mb.tooltip_text = "" if allow else "Yalnızca 'Başlangıç' bölgesinde kullanılabilir"
	_refresh_navigation()
	_refresh_header_and_summary()


func _available_page(id: String) -> bool:
	if id == "ws_kits":
		return false
	if id == "ops_missions":
		return _active_site_id == "baslangic"
	if not _dive_locked:
		return true
	return id not in ["ws_fleet", "ws_garage", "act_workshop", "env_water", "act_env_full"]


func _refresh_navigation() -> void:
	for id in _leaf_btns:
		_leaf_btns[id].visible = _available_page(id)
	if _mission_link != null:
		_mission_link.visible = _available_page("ops_missions")
	if not _available_page(_active_page):
		_active_page = "ops_summary"
		_expanded_branch = "ops"
	_apply_tree_state()


func set_dive_locked(locked: bool) -> void:
	_dive_locked = locked
	if _btn_end_dive != null:
		_btn_end_dive.visible = locked
	if _site_heading != null:
		_site_heading.visible = not locked
	if _bal_auto_chk != null:
		_bal_auto_chk.visible = not locked
	for sid in _site_btns.keys():
		var sb: Button = _site_btns[sid] as Button
		if sb != null:
			sb.visible = not locked
			sb.disabled = locked
			sb.tooltip_text = "🔒 Dalış sırasında bölge değiştirilemez" if locked else ""
	for eid in _env_btns.keys():
		var eb: Button = _env_btns[eid] as Button
		if eb != null:
			eb.visible = not locked
			eb.disabled = locked
			eb.tooltip_text = "🔒 Dalış sırasında su ortamı değiştirilemez" if locked else ""
	if _btn_rand_sea != null:
		_btn_rand_sea.visible = not locked
		_btn_rand_sea.disabled = locked
	var act_env_btn: Button = _leaf_btns.get("act_env_full") as Button
	if act_env_btn != null:
		act_env_btn.disabled = locked
		act_env_btn.tooltip_text = "🔒 Dalış sırasında ortam kilitli" if locked else ""
	var v_tip: String = "🔒 Dalış sırasında araç/atölye kilitli ([Esc] → Dalışı Bitir)" if locked else ""
	for vk in _variant_btns.keys():
		var vb: Button = _variant_btns[vk] as Button
		if vb != null:
			vb.visible = not locked
			vb.disabled = locked
			vb.tooltip_text = v_tip
	if _garage_box != null:
		for gc in _garage_box.get_children():
			if gc is Button:
				(gc as Button).disabled = locked
				(gc as Button).tooltip_text = v_tip
	var act_ws_btn: Button = _leaf_btns.get("act_workshop") as Button
	if act_ws_btn != null:
		act_ws_btn.disabled = locked
		act_ws_btn.tooltip_text = v_tip
	for wsb in _ws_open_btns:
		if wsb != null:
			wsb.visible = not locked
			wsb.disabled = locked
			wsb.tooltip_text = v_tip
	_refresh_navigation()


func sync_player_prefs(tut_on: bool, markers_on: bool, drain_scale: float) -> void:
	_tutorials_enabled_ui = tut_on
	_world_markers_enabled_ui = markers_on
	_battery_drain_scale_ui = drain_scale
	if _chk_tutorials != null:
		_chk_tutorials.set_pressed_no_signal(tut_on)
	if _chk_world_markers != null:
		_chk_world_markers.set_pressed_no_signal(markers_on)
	for dk in _drain_btns.keys():
		var db: Button = _drain_btns[dk] as Button
		if db != null:
			_menu_button(db, "slate" if absf(float(dk) - drain_scale) < 0.2 else "dark")


func set_environment_profile(profile_id: int) -> void:
	_active_env_profile = clampi(profile_id, UnderwaterWorld.EnvironmentProfile.OPEN_SEA, UnderwaterWorld.EnvironmentProfile.TEST_POOL)
	_refresh_env_views()
	_refresh_header_and_summary()


func select_branch(branch_id: String, toggle_if_open: bool = false) -> void:
	for br in TREE_SCHEMA:
		if str(br["id"]) == branch_id:
			if toggle_if_open and _expanded_branch == branch_id:
				_expanded_branch = ""
			else:
				_expanded_branch = branch_id
				var def_p: String = str(br["default_page"])
				if not _available_page(def_p):
					def_p = "ws_balance" if branch_id == "workshop" else "env_sea"
				if not def_p.is_empty():
					_active_page = def_p
			_apply_tree_state()
			_refresh_all_detail_views()
			return


func select_page(page_id: String) -> void:
	if not _available_page(page_id):
		return
	for br in TREE_SCHEMA:
		for ch in (br["children"] as Array):
			if str(ch["id"]) == page_id:
				_expanded_branch = str(br["id"])
				if str(ch["kind"]) == "action":
					_trigger_tree_action(page_id)
					return
				_active_page = page_id
				_apply_tree_state()
				_refresh_all_detail_views()
				return


func get_active_page() -> String:
	return _active_page


func get_expanded_branch() -> String:
	return _expanded_branch


func show_balance_feedback(msg: String) -> void:
	if _bal_advice_lbl != null:
		_bal_advice_lbl.text = msg


func _trigger_tree_action(action_id: String) -> void:
	match action_id:
		"act_workshop":
			if not _dive_locked:
				workshop_requested.emit()
		"act_dyno":
			dyno_requested.emit()
		"act_env_full":
			if not _dive_locked:
				environments_requested.emit()


func refresh_vehicle_spec(cfg: ROVConfig) -> void:
	if cfg == null:
		return
	_active_cfg = cfg
	_active_variant = cfg.variant_id

	for k in _variant_btns.keys():
		var b: Button = _variant_btns[k] as Button
		if b != null:
			_menu_button(b, "slate" if str(k) == _active_variant else "dark")
	var active_kit: String = cfg.get_equipment_kit_id()
	for kk in _kit_btns.keys():
		var kb: Button = _kit_btns[kk] as Button
		if kb != null:
			_menu_button(kb, "slate" if str(kk) == active_kit else "dark")

	_suppress_ui = true
	if _kit_auto_chk != null:
		_kit_auto_chk.button_pressed = cfg.auto_balance_on_equip
	if _bal_auto_chk != null:
		_bal_auto_chk.button_pressed = cfg.auto_balance_on_equip
	_suppress_ui = false

	var hydro: Dictionary = cfg.analyze_hydrostatics()
	var auth: Dictionary = ThrusterMixer.compute_authority_report(cfg)
	var net_b: float = float(hydro["net_buoyancy_kgf"])
	var st_p: float = float(hydro["static_pitch_deg"])
	var st_r: float = float(hydro["static_roll_deg"])
	var bg_cm: float = float(hydro["bg_y_m"]) * 100.0
	var is_bal: bool = (absf(net_b - 0.16) <= 0.25 and absf(st_p) <= 2.5 and absf(st_r) <= 2.0 and bg_cm >= 2.0)
	var stab_col: String = "#56e0a2" if is_bal else "#ff8588"
	var stab_str: String = "DENGELİ" if is_bal else "DENGE GEREKLİ"

	if _spec_rtl != null:
		_spec_rtl.text = "[b]%s[/b]\n" % cfg.design_name
		_spec_rtl.text += "• Kuru Kütle: [b]%.1f kg[/b]  |  Hacim: [b]%.2f L[/b]  |  Net Yüzdürme: [b]%+.2f kgf[/b]\n" % [
			cfg.dry_mass_kg, cfg.displaced_volume_liters, net_b
		]
		_spec_rtl.text += "• Denge Durumu: [color=%s][b]%s[/b][/color] (BG: %.1f cm, Pitch: %+.1f°)  |  DoF: [b]%d/6[/b]\n" % [
			stab_col, stab_str, bg_cm, st_p, int(auth["dof_rank"])
		]
		_spec_rtl.text += "• Maks. İtki: İleri [b]%.0f N[/b] | Yana [b]%.0f N[/b] | Dikey [b]%.0f N[/b] | Yaw [b]%.1f N·m[/b]\n" % [
			float(auth["surge_fwd_n"]), float(auth["sway_n"]), float(auth["heave_up_n"]), float(auth["yaw_nm"])
		]
		_spec_rtl.text += "• Batarya: [b]%.1f V / %.0f Ah[/b]  |  Ezilme: [b]%.0f m[/b]" % [
			cfg.battery_voltage_nominal, cfg.battery_capacity_ah, cfg.crush_depth_m
		]

	if _kit_rtl != null:
		var grip_s: String = ROVConfig.get_front_tool_display_name(cfg.get_front_tool_id())
		var aux_s: String = "Takılı" if cfg.has_aux_camera() else "Yok"
		_kit_rtl.text = (
			"[b]Takılı Donanım & Denge Etkisi (%s):[/b]\n" % cfg.design_name +
			"• Lumen LED: [b]%d adet[/b]   |   2. Sabit Kamera: [b]%s[/b]\n" % [cfg.lights.size(), aux_s] +
			"• Ön Kol: [b]%s[/b]   |   10 cm Lazer: [b]%s[/b]\n" % [grip_s, "VAR" if cfg.has_lasers() else "YOK"] +
			"• Sonar: [b]%s[/b]  |  Altimetre: [b]%s[/b]  |  DVL-A50: [b]%s[/b]\n" % [
				"VAR" if cfg.has_sonar else "YOK",
				"VAR" if cfg.has_altimeter() else "YOK",
				"VAR" if cfg.has_dvl else "YOK",
			] +
			"• Kütle: [b]%.2f kg[/b]  |  Net: [color=%s][b]%+.2f kgf[/b][/color]  |  Pitch: [color=%s][b]%+.1f°[/b][/color]" % [
				cfg.dry_mass_kg, stab_col, net_b, stab_col, st_p
			]
		)

	if _bal_rtl != null:
		var adv_d: Dictionary = HydrostaticAssemblySolver.compute_ballast_recommendation(cfg)
		var b_sum_g: float = 0.0
		for bw in cfg.ballast_weights:
			b_sum_g += float(bw.get("mass_kg", 0.0)) * 1000.0
		_bal_rtl.text = (
			"[b]Aktif Araç:[/b] %s  |  [color=%s][b]%s[/b][/color]\n" % [cfg.design_name, stab_col, stab_str] +
			"• [b]Net Yüzdürme:[/b] %+.2f kgf  (Hedef: +0.10 .. +0.25 kgf)\n" % net_b +
			"• [b]Denge Mesafesi (BG):[/b] %.1f cm  (Hedef: ≥ 2.5 cm)\n" % bg_cm +
			"• [b]Statik Eğim:[/b] Pitch [b]%+.1f°[/b]  |  Roll [b]%+.1f°[/b]\n" % [st_p, st_r] +
			"• [b]Toplam Balast:[/b] %.0f g  |  [b]Köpük Bloku:[/b] %d adet  |  [b]Su:[/b] %.0f kg/m³" % [b_sum_g, cfg.foam_blocks.size(), cfg.water_density]
		)
		if _bal_advice_lbl != null:
			_bal_advice_lbl.text = str(adv_d.get("text", ""))
	if _bal_gauge_ctrl != null:
		_bal_gauge_ctrl.queue_redraw()

	_refresh_header_and_summary()
	_refresh_salinity_view()


func _refresh_all_detail_views() -> void:
	if _active_cfg != null:
		refresh_vehicle_spec(_active_cfg)
	else:
		_refresh_header_and_summary()
		_refresh_salinity_view()
	_refresh_env_views()
	_refresh_controls_view()
	if _bal_gauge_ctrl != null:
		_bal_gauge_ctrl.queue_redraw()


func _refresh_header_and_summary() -> void:
	var vname: String = _active_cfg.design_name.get_slice(" (", 0) if _active_cfg != null else "KOBRA-6"
	var mot_cnt: int = _active_cfg.thrusters.size() if _active_cfg != null else 6
	var env_name: String = _world.get_environment_name(_active_env_profile) if _world != null else "Açık Deniz"
	var site_name: String = str(UnderwaterWorld.get_dive_site_meta(_active_site_id).get("short_name", "Başlangıç"))
	var rho_v: float = _world.get_water_density_kg_m3() if _world != null else UnderwaterWorld.get_environment_water_density(_active_env_profile)
	var cur_spd: float = _world.current_field.base_speed_mps if (_world != null and _world.current_field != null) else 0.0
	var wave_h: float = _world.current_field.wave_height_m if (_world != null and _world.current_field != null) else 0.14

	if _status_lbl != null:
		_status_lbl.text = "BÖLGE: %s  |  ARAÇ: %s (%dM)  |  ORTAM: %s (%.0f kg/m³)" % [
			site_name.to_upper(), vname.to_upper(), mot_cnt, env_name.to_upper(), rho_v
		]
	if _center_badge_lbl != null:
		_center_badge_lbl.text = "📍 %s  •  %s  •  %s  •  %.0f kg/m³" % [site_name, vname, env_name, rho_v]

	if _summary_rtl != null and _active_cfg != null:
		var hydro: Dictionary = _active_cfg.analyze_hydrostatics()
		var count := -1
		if _dive_locked and is_instance_valid(_live_vehicle):
			count = _live_vehicle._spotlights.size() - _live_vehicle._spotlights.count(null)
		var gear := DiveHUD.equipment_text(_active_cfg,count)
		var net_b: float = float(hydro["net_buoyancy_kgf"])
		var st_p: float = float(hydro["static_pitch_deg"])
		var b_ok: bool = absf(net_b - 0.16) <= 0.25 and absf(st_p) <= 2.5
		var b_col: String = "#56e0a2" if b_ok else "#ff8588"
		var b_tag: String = "DENGELİ ✔" if b_ok else "DENGE GEREKLİ ⚠"
		var usv_line: String = ""
		if UnderwaterWorld.is_usv_site(_active_site_id):
			var gs_m: Node = get_node_or_null("/root/GameSession")
			var u_id: String = str(gs_m.get("selected_usv_variant")) if gs_m != null else "kemi_utras"
			var u_cfg = USVConfigScript.create_by_variant(u_id)
			var u_len: float = float(gs_m.call("get_effective_tether_length_m", _active_site_id)) if (gs_m != null and gs_m.has_method("get_effective_tether_length_m")) else 50.0
			usv_line = "• [b]Su Üstü Aracı[/b]  [color=#ffdd8a]%s[/color]  ·  Kablo [b]%.0f m[/b]\n" % [u_cfg.display_name, u_len]
		_summary_rtl.text = (
			"[b]DALIŞ BİLGİLERİ[/b]\n\n" +
			"• [b]Bölge[/b]  [color=#6dc5f2]%s[/color]\n" % site_name +
			usv_line +
			"• [b]Araç[/b]  %s (%d motor)\n" % [vname, mot_cnt] +
			"• [b]Ekipman[/b]  %s\n" % gear +
			"• [b]Denge Durumu:[/b] [color=%s][b]%s[/b][/color] (Net %+.2f kgf | Pitch %+.1f° | BG %.1f cm)\n" % [b_col, b_tag, net_b, st_p, float(hydro["bg_y_m"]) * 100.0] +
			"• [b]Sualtı Ortamı:[/b] %s  |  Akıntı [b]%.2f m/s[/b]  |  Dalga [b]%.2f m[/b]  |  [b]%.0f kg/m³[/b]" % [env_name, cur_spd, wave_h, rho_v]
		)


func _refresh_env_views() -> void:
	for eid in _env_btns.keys():
		var eb: Button = _env_btns[eid] as Button
		if eb != null:
			_menu_button(eb, "slate" if int(eid) == _active_env_profile else "dark")

	if _world == null or _world.current_field == null:
		return
	var cf: OceanCurrentField = _world.current_field
	_suppress_ui = true
	for bid in _beaufort_btns.keys():
		var bb: Button = _beaufort_btns[bid] as Button
		if bb != null:
			_menu_button(bb, "slate" if int(bid) == cf.beaufort_preset else "dark")
	if _sl_speed != null:
		_sl_speed.value = cf.base_speed_mps
		_lbl_speed.text = "Akıntı Hızı: %.2f m/s" % cf.base_speed_mps
	if _sl_wave != null:
		_sl_wave.value = cf.wave_height_m
		_lbl_wave.text = "Dalga Yüksekliği: %.2f m" % cf.wave_height_m
	if _sl_turb != null:
		_sl_turb.value = cf.turbidity
		_lbl_turb.text = "Su Bulanıklığı: %.2f" % cf.turbidity
	if _chk_dynamic != null:
		_chk_dynamic.button_pressed = cf.dynamic_gusts_enabled
	if _chk_multilayer != null:
		_chk_multilayer.button_pressed = cf.multilayer_shear_enabled
	if _seed_lbl != null:
		_seed_lbl.text = "Seed: #%d" % cf.seed_id
	_suppress_ui = false
	_refresh_live_layers_text()
	if _mini_compass != null:
		_mini_compass.queue_redraw()


func _refresh_salinity_view() -> void:
	if _world == null or _world.current_field == null:
		return
	var cf: OceanCurrentField = _world.current_field
	_suppress_ui = true
	for rho_k in _sal_btns.keys():
		var sb: Button = _sal_btns[rho_k] as Button
		if sb != null:
			_menu_button(sb, "slate" if absf(float(rho_k) - cf.salinity_kg_m3) < 1.5 else "dark")
	if _sl_thermo != null:
		_sl_thermo.value = cf.thermocline_depth_m
		_lbl_thermo.text = "Termoklin Derinliği: %.0f m" % cf.thermocline_depth_m
	_suppress_ui = false

	if _sal_rtl != null:
		var vol_l: float = _active_cfg.displaced_volume_liters if _active_cfg != null else 11.5
		var dry_kg: float = _active_cfg.dry_mass_kg if _active_cfg != null else 11.3
		var net_now: float = (vol_l * 0.001 * cf.salinity_kg_m3) - dry_kg
		var delta_vs_sea: float = (cf.salinity_kg_m3 - 1025.0) * vol_l
		var note_col: String = "#56e0a2" if absf(net_now - 0.16) < 0.25 else "#ff8588"
		_sal_rtl.text = (
			"[b]Aktif Su Yoğunluğu: %.0f kg/m³[/b]\n\n" % cf.salinity_kg_m3 +
			"• Araç Hacmi: [b]%.2f L[/b]  |  Kuru Kütle: [b]%.2f kg[/b]\n" % [vol_l, dry_kg] +
			"• Standart Denize (1025) Göre Fark: [b]%+.0f gf[/b]\n" % delta_vs_sea +
			"• Güncel Net Yüzdürme: [color=%s][b]%+.2f kgf[/b][/color]\n\n" % [note_col, net_now] +
			"[color=#b8c1cc]Not: Tuzluluk değişince aracın yüzdürme dengesi değişir; isterseniz Araç Dengeleme sekmesinden tek tıkla yeni suya göre oto dengeleme yapabilirsiniz.[/color]"
		)


func _refresh_controls_view() -> void:
	if _ctrl_rtl == null:
		return
	var pad_name: String = _input_ctrl.active_gamepad_name if _input_ctrl != null else "Klavye + Fare"
	var prof_s: String = InputCtrlRef.get_profile_label(_input_ctrl.joy_profile if _input_ctrl != null else InputCtrlRef.JoyProfile.ARDUSUB_STANDARD)
	_ctrl_rtl.text = (
		"[b]Aktif Giriş Aygıtı:[/b] [color=#56e0a2]%s[/color]\n" % pad_name +
		"[b]Joystick Profili:[/b] %s\n\n" % prof_s +
		"• [b]ArduSub Mode 1–4:[/b] Detaylı Kontrol menüsünden [F9] seçebilirsiniz\n" +
		"• [b]Y Tuşu:[/b] Pitch/Roll Trim Sıfırla  |  [b]LT + Y:[/b] Roll/Pitch geçişi (Gelişmiş ayarda)\n" +
		"• [b]Start / Back:[/b] ARM / DISARM  |  [b]X / A / B:[/b] Manual / Stab / Depth\n" +
		"• [b]LT + A / LT + B:[/b] POS HOLD / ALT HOLD  |  [b]RT:[/b] Kıskaç / Alet"
	)


func _refresh_live_layers_text() -> void:
	if _layers_rtl == null or _world == null or _world.current_field == null:
		return
	var cf: OceanCurrentField = _world.current_field
	var s: Dictionary = cf.get_layer_summary(_sim_clock)
	_layers_rtl.text = (
		"[color=#6dc5f2]● Yüzey:[/color] [b]%.2f m/s[/b] @ %.0f°   " % [float(s["surface_speed"]), float(s["surface_deg"])] +
		"[color=#56e0a2]● Orta:[/color] [b]%.2f m/s[/b] @ %.0f°\n" % [float(s["mid_speed"]), float(s["mid_deg"])] +
		"[color=#ff8588]● Derin (>%.0fm):[/color] [b]%.2f m/s[/b] @ %.0f°" % [cf.thermocline_depth_m, float(s["deep_speed"]), float(s["deep_deg"])]
	)


func _menu_button(button: Button, kind: String) -> void:
	var accent := kind in ["slate","green"]
	var edge := Color("eabc6d") if accent else Color("427892")
	var fill := Color("64451e") if accent else Color("102d41")
	if kind == "charcoal":
		fill = Color("1c485f")
		edge = Color("75cbe8")
	elif kind == "red":
		fill = Color("38242c")
		edge = Color("99535b")
	button.add_theme_stylebox_override("normal",CockpitTheme.make_panel_style(fill,edge,1,4,7))
	button.add_theme_stylebox_override("hover",CockpitTheme.make_panel_style(fill.lightened(.12),edge.lightened(.23),1,4,7))
	button.add_theme_stylebox_override("pressed",CockpitTheme.make_panel_style(fill.darkened(.15),edge,1,4,7))
	button.add_theme_stylebox_override("disabled",CockpitTheme.make_panel_style(Color("102432"),Color("2a4353"),1,4,7))
	button.add_theme_color_override("font_color",Color("ffdf92") if accent else Color("e5f4fa"))
	button.add_theme_color_override("font_disabled_color",Color("96acb9"))
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func _apply_tree_state() -> void:
	var active_branch_title: String = ""
	var active_leaf_title: String = ""
	for br in TREE_SCHEMA:
		var bid: String = str(br["id"])
		var is_exp: bool = (_expanded_branch == bid)
		var title := str(br["title"])
		if bid == "workshop" and _dive_locked:
			title = "DENGE VE TEST"
		elif bid == "ops" and not _available_page("ops_missions"):
			title = "DALIŞ"
		var b_btn: Button = _branch_btns.get(bid) as Button
		var ch_box: Control = _branch_children_box.get(bid) as Control
		if b_btn != null:
			b_btn.text = "%s  %s" % ["▾" if is_exp else "▸", title]
			_menu_button(b_btn, "charcoal" if is_exp else "dark")
		if ch_box != null:
			ch_box.visible = is_exp
		for ch in (br["children"] as Array):
			var cid: String = str(ch["id"])
			var l_btn: Button = _leaf_btns.get(cid) as Button
			var is_sel: bool = (cid == _active_page)
			if l_btn != null:
				_menu_button(l_btn, "slate" if is_sel else "dark")
			if is_sel:
				active_branch_title = title
				active_leaf_title = str(ch["label"])

	for pid in _pages.keys():
		var pg: Control = _pages[pid] as Control
		if pg != null:
			pg.visible = (str(pid) == _active_page)

	if _breadcrumb_lbl != null:
		_breadcrumb_lbl.text = "%s   ▸   %s" % [active_branch_title, active_leaf_title]


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = CockpitTheme.get_theme()
	add_child(_root)

	# Calm backdrop layer (subtle dim in 3D mode, solid matte gray in Mat Stüdyo mode!)
	_backdrop_rect = ColorRect.new()
	_backdrop_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop_rect.color = Color(0.14, 0.17, 0.20, 0.14)
	_backdrop_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_backdrop_rect)

	# Subtle center 3D ROV framing reticle
	_reticle_bg = Control.new()
	_reticle_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_reticle_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle_bg.draw.connect(_draw_cockpit_menu_frame)
	_root.add_child(_reticle_bg)

	# 1) TOP MATTE HEADER BAR
	var top_bar := PanelContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_bottom = 52.0
	var top_sb := CockpitTheme.make_panel_style(Color("081f30"), Color("427892"), 0, 0, 8)
	top_sb.border_width_bottom = 1
	top_bar.add_theme_stylebox_override("panel", top_sb)
	_root.add_child(top_bar)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 10)
	top_bar.add_child(top_h)

	var accent_bar := ColorRect.new()
	accent_bar.custom_minimum_size = Vector2(4, 28)
	accent_bar.color = Color("9addf2")
	top_h.add_child(accent_bar)

	_title_lbl = Label.new()
	_title_lbl.text = "ROV LAB    /    DALIŞ MENÜSÜ"
	_title_lbl.add_theme_font_size_override("font_size", 18)
	_title_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_PRIMARY)
	top_h.add_child(_title_lbl)

	_status_lbl = Label.new()
	_status_lbl.text = "SİSTEM HAZIR // FOSSEN 6-DoF @ 120Hz"
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_lbl.add_theme_font_size_override("font_size", 11)
	_status_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	top_h.add_child(_status_lbl)

	_btn_backdrop = Button.new()
	_btn_backdrop.text = "🖼 Arka Plan: 3B Araç"
	_btn_backdrop.add_theme_font_size_override("font_size", 10)
	_menu_button(_btn_backdrop, "dark")
	_btn_backdrop.pressed.connect(func(): set_matte_backdrop(not matte_backdrop_enabled))
	top_h.add_child(_btn_backdrop)

	# 2) LEFT HIERARCHICAL TREE SIDEBAR (100% Opaque Matte Slate-Gray!)
	var left_p := PanelContainer.new()
	left_p.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left_p.offset_left = 18.0
	left_p.offset_top = 64.0
	left_p.offset_right = 364.0
	left_p.offset_bottom = -52.0
	left_p.add_theme_stylebox_override("panel",CockpitTheme.make_panel_style(Color("091e2ef5"),Color("427892"),1,6,14))
	_root.add_child(left_p)

	var left_v := VBoxContainer.new()
	left_v.add_theme_constant_override("separation", 8)
	left_p.add_child(left_v)

	_btn_resume = Button.new()
	_btn_resume.text = "▶  DALIŞA BAŞLA"
	_btn_resume.custom_minimum_size = Vector2(0, 42)
	_btn_resume.add_theme_font_size_override("font_size", 17)
	_menu_button(_btn_resume, "green")
	_btn_resume.pressed.connect(func(): resume_dive_requested.emit())
	left_v.add_child(_btn_resume)

	_btn_end_dive = Button.new()
	_btn_end_dive.text = "DALIŞI BİTİR"
	_btn_end_dive.custom_minimum_size = Vector2(0, 36)
	_btn_end_dive.add_theme_font_size_override("font_size", 15)
	_menu_button(_btn_end_dive, "red")
	_btn_end_dive.visible = false
	_btn_end_dive.pressed.connect(func(): end_dive_requested.emit())
	left_v.add_child(_btn_end_dive)

	var btn_ret_ws := Button.new()
	btn_ret_ws.text = "ATÖLYEYE DÖN"
	btn_ret_ws.custom_minimum_size = Vector2(0, 32)
	btn_ret_ws.add_theme_font_size_override("font_size", 15)
	_menu_button(btn_ret_ws, "charcoal")
	btn_ret_ws.pressed.connect(func(): return_to_workshop_requested.emit())
	left_v.add_child(btn_ret_ws)

	left_v.add_child(HSeparator.new())

	var tree_sc := ScrollContainer.new()
	tree_sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree_sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_v.add_child(tree_sc)

	var tree_v := VBoxContainer.new()
	tree_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tree_v.add_theme_constant_override("separation", 6)
	tree_sc.add_child(tree_v)

	for br in TREE_SCHEMA:
		var bid: String = str(br["id"])
		var b_btn := Button.new()
		b_btn.text = "▸  %s" % str(br["title"])
		b_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b_btn.custom_minimum_size = Vector2(0, 44)
		b_btn.add_theme_font_size_override("font_size", 16)
		_menu_button(b_btn, "dark")
		b_btn.pressed.connect(func(): select_branch(bid, true))
		tree_v.add_child(b_btn)
		_branch_btns[bid] = b_btn

		var ch_wrap := HBoxContainer.new()
		ch_wrap.add_theme_constant_override("separation", 6)
		ch_wrap.visible = false
		tree_v.add_child(ch_wrap)

		var indent_pad := Control.new()
		indent_pad.custom_minimum_size = Vector2(10, 0)
		ch_wrap.add_child(indent_pad)

		var trunk_line := ColorRect.new()
		trunk_line.custom_minimum_size = Vector2(2, 0)
		trunk_line.color = Color("9addf2")
		ch_wrap.add_child(trunk_line)

		var ch_col := VBoxContainer.new()
		ch_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ch_col.add_theme_constant_override("separation", 4)
		ch_wrap.add_child(ch_col)

		var visible_children: Array[Dictionary] = []
		for raw_ch in (br["children"] as Array):
			var cd: Dictionary = raw_ch as Dictionary
			if bool(cd.get("cad_only", false)) and not SHOW_EXTERNAL_CAD_UI:
				continue
			visible_children.append(cd)

		for ci in range(visible_children.size()):
			var ch: Dictionary = visible_children[ci]
			var cid: String = str(ch["id"])
			var lb := Button.new()
			lb.text = str(ch["label"])
			lb.alignment = HORIZONTAL_ALIGNMENT_LEFT
			lb.custom_minimum_size = Vector2(0, 30)
			lb.add_theme_font_size_override("font_size", 15)
			_menu_button(lb, "dark")
			lb.pressed.connect(func(): select_page(cid))
			ch_col.add_child(lb)
			_leaf_btns[cid] = lb

		_branch_children_box[bid] = ch_wrap

	left_v.add_child(HSeparator.new())
	var btn_quit := Button.new()
	btn_quit.text = "OYUNDAN ÇIK"
	btn_quit.custom_minimum_size = Vector2(0, 32)
	_menu_button(btn_quit, "red")
	btn_quit.pressed.connect(func(): quit_requested.emit())
	left_v.add_child(btn_quit)

	# 3) RIGHT CONTEXTUAL DETAIL INSPECTOR (100% Opaque Matte Slate-Gray!)
	var right_p := PanelContainer.new()
	right_p.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	right_p.offset_left = -444.0
	right_p.offset_top = 64.0
	right_p.offset_right = -18.0
	right_p.offset_bottom = -52.0
	right_p.add_theme_stylebox_override("panel",CockpitTheme.make_panel_style(Color("091e2ef5"),Color("427892"),1,6,14))
	_root.add_child(right_p)

	var right_outer := VBoxContainer.new()
	right_outer.add_theme_constant_override("separation", 8)
	right_p.add_child(right_outer)

	_breadcrumb_lbl = Label.new()
	_breadcrumb_lbl.text = "OPERASYON & GÖREVLER   ▸   Operasyon Özeti"
	_breadcrumb_lbl.add_theme_font_size_override("font_size", 15)
	_breadcrumb_lbl.add_theme_color_override("font_color", Color("9addf2"))
	right_outer.add_child(_breadcrumb_lbl)
	right_outer.add_child(HSeparator.new())

	var right_sc := ScrollContainer.new()
	right_sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_outer.add_child(right_sc)

	var pages_host := VBoxContainer.new()
	pages_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_sc.add_child(pages_host)

	_build_page_ops_summary(pages_host)
	_build_page_ops_missions(pages_host)
	_build_page_ws_fleet(pages_host)
	_build_page_ws_kits(pages_host)
	_build_page_ws_balance(pages_host)
	_build_page_ws_garage(pages_host)
	_build_page_env_water(pages_host)
	_build_page_env_sea(pages_host)
	_build_page_env_salinity(pages_host)
	_build_page_sys_controls(pages_host)
	_build_page_sys_shortcuts(pages_host)

	# 4) BOTTOM MATTE STATUS TICKER BAR
	var bot_bar := PanelContainer.new()
	bot_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bot_bar.offset_top = -40.0
	bot_bar.offset_bottom = -8.0
	bot_bar.offset_left = 18.0
	bot_bar.offset_right = -18.0
	bot_bar.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(Color("081f30"), Color("427892"), 1, 5, 6))
	_root.add_child(bot_bar)

	_center_badge_lbl = Label.new()
	_center_badge_lbl.text = "KOBRA-6 TAKTİK  •  Açık Deniz  •  1025 kg/m³  •  Akıntı 0.00 m/s"
	_center_badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center_badge_lbl.add_theme_font_size_override("font_size", 14)
	_center_badge_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	bot_bar.add_child(_center_badge_lbl)


func _make_page_box(parent: Control, page_id: String) -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 7)
	vb.visible = false
	parent.add_child(vb)
	_pages[page_id] = vb
	return vb


func _build_page_ops_summary(parent: Control) -> void:
	var vb := _make_page_box(parent, "ops_summary")
	_site_heading = CockpitTheme.make_section_header(vb, "DALIŞ BÖLGESİ", false)
	for site_meta in UnderwaterWorld.DIVE_SITES:
		var sid: String = str(site_meta["id"])
		var sb := Button.new()
		sb.text = "%s\n   %s" % [str(site_meta["title"]), str(site_meta["subtitle"])]
		sb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		sb.custom_minimum_size = Vector2(0, 48)
		sb.add_theme_font_size_override("font_size", 14)
		sb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_menu_button(sb, "slate" if sid == _active_site_id else "dark")
		sb.pressed.connect(func(): _on_pick_dive_site(sid))
		vb.add_child(sb)
		_site_btns[sid] = sb

	_summary_rtl = RichTextLabel.new()
	_summary_rtl.bbcode_enabled = true
	_summary_rtl.fit_content = true
	_summary_rtl.custom_minimum_size = Vector2(0, 155)
	_summary_rtl.add_theme_font_size_override("normal_font_size", 15)
	vb.add_child(_summary_rtl)

	vb.add_child(HSeparator.new())
	var b_mis := Button.new()
	_mission_link = b_mis
	b_mis.text = "Görev seç"
	b_mis.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b_mis.custom_minimum_size = Vector2(0, 34)
	_menu_button(b_mis, "dark")
	b_mis.pressed.connect(func(): select_page("ops_missions"))
	vb.add_child(b_mis)


func _build_page_ops_missions(parent: Control) -> void:
	var vb := _make_page_box(parent, "ops_missions")
	CockpitTheme.make_section_header(vb, "OPERASYON GÖREV PARKURLARI (8 GÖREV)", false)
	for m in MISSIONS_LIST:
		var mb := Button.new()
		mb.text = "%s\n   %s" % [str(m[1]), str(m[2])]
		mb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		mb.add_theme_font_size_override("font_size", 11)
		_menu_button(mb, "dark")
		var mid: int = int(m[0])
		mb.pressed.connect(func(): mission_launch_requested.emit(mid))
		vb.add_child(mb)
		_mission_btns[mid] = mb


func _build_page_ws_fleet(parent: Control) -> void:
	var vb := _make_page_box(parent, "ws_fleet")
	CockpitTheme.make_section_header(vb, "HAZIR ARAÇ HANGARI // PLATFORM SEÇİMİ", false)
	for f in FLEET_LIST:
		var vid: String = str(f[0])
		var fb := Button.new()
		fb.text = "%s\n   %s" % [str(f[1]), str(f[2])]
		fb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		fb.add_theme_font_size_override("font_size", 11)
		_menu_button(fb, "slate" if vid == _active_variant else "dark")
		fb.pressed.connect(func(): variant_preview_requested.emit(vid))
		vb.add_child(fb)
		_variant_btns[vid] = fb

	vb.add_child(HSeparator.new())
	CockpitTheme.make_section_header(vb, "CANLI MÜHENDİSLİK ÖZETİ", false)
	_spec_rtl = RichTextLabel.new()
	_spec_rtl.bbcode_enabled = true
	_spec_rtl.fit_content = true
	_spec_rtl.custom_minimum_size = Vector2(0, 112)
	_spec_rtl.add_theme_font_size_override("normal_font_size", 11)
	vb.add_child(_spec_rtl)

	var btn_open_ws := Button.new()
	btn_open_ws.text = "⚖  Bu Aracı 3B Denge & Donanım Atölyesinde Ayarla (F10)"
	btn_open_ws.custom_minimum_size = Vector2(0, 34)
	_menu_button(btn_open_ws, "charcoal")
	btn_open_ws.pressed.connect(func(): workshop_requested.emit())
	vb.add_child(btn_open_ws)
	_ws_open_btns.append(btn_open_ws)


func _build_page_ws_kits(parent: Control) -> void:
	var vb := _make_page_box(parent, "ws_kits")
	CockpitTheme.make_section_header(vb, "TEK TIK DONANIM KİTLERİ (SÖK-TAK)", false)
	var kit_defs := [
		["bare_2led", "🔦  Çıplak 2x Lumen LED", "En hafif ve çevik kurulum — kıskaç/sonar/DVL sökülü"],
		["inspection_kit", "🔬  Denetim & Tarama Kiti", "4x LED + Ping1D Altimetre + 10 cm Lazer + 2. Sabit Kamera"],
		["full_offshore_kit", "🦾  Tam Offshore Müdahale Kiti", "4x LED + Newton Kıskaç + DVL-A50 + Sonar + Altimetre + Lazer"],
	]
	for kd in kit_defs:
		var kid_s: String = str(kd[0])
		var kb := Button.new()
		kb.text = "%s\n   %s" % [ROVConfig.get_kit_display_name(kid_s), str(kd[2])]
		kb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		kb.add_theme_font_size_override("font_size", 11)
		_menu_button(kb, "slate" if kid_s == "bare_2led" else "dark")
		kb.pressed.connect(func(): equipment_kit_requested.emit(kid_s))
		vb.add_child(kb)
		_kit_btns[kid_s] = kb

	vb.add_child(HSeparator.new())
	_kit_rtl = RichTextLabel.new()
	_kit_rtl.bbcode_enabled = true
	_kit_rtl.fit_content = true
	_kit_rtl.custom_minimum_size = Vector2(0, 108)
	_kit_rtl.add_theme_font_size_override("normal_font_size", 11)
	vb.add_child(_kit_rtl)

	_kit_auto_chk = CheckBox.new()
	_kit_auto_chk.text = "Ekipman / Kit takınca aracı otomatik dengele"
	_kit_auto_chk.toggled.connect(func(v: bool):
		if _suppress_ui: return
		auto_balance_mode_toggled.emit(v)
	)
	vb.add_child(_kit_auto_chk)

	var kit_act := HBoxContainer.new()
	kit_act.add_theme_constant_override("separation", 6)
	vb.add_child(kit_act)

	var btn_ab := Button.new()
	btn_ab.text = "⚖  Tek Tıkla Oto Dengele"
	btn_ab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_ab.custom_minimum_size = Vector2(0, 34)
	_menu_button(btn_ab, "green")
	btn_ab.pressed.connect(func(): auto_balance_requested.emit())
	kit_act.add_child(btn_ab)

	var btn_goto_bal := Button.new()
	btn_goto_bal.text = "📖 Denge Menüsü →"
	btn_goto_bal.custom_minimum_size = Vector2(130, 34)
	_menu_button(btn_goto_bal, "dark")
	btn_goto_bal.pressed.connect(func(): select_page("ws_balance"))
	kit_act.add_child(btn_goto_bal)


func _build_page_ws_balance(parent: Control) -> void:
	var vb := _make_page_box(parent, "ws_balance")
	CockpitTheme.make_section_header(vb, "CANLI ARAÇ DENGE GÖSTERGESİ (PITCH / YÜZDÜRME)", false)

	var gp := PanelContainer.new()
	gp.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_PLOT, CockpitTheme.BORDER_SUBTLE, 1, 6, 4))
	vb.add_child(gp)
	_bal_gauge_ctrl = Control.new()
	_bal_gauge_ctrl.custom_minimum_size = Vector2(0, 128)
	_bal_gauge_ctrl.draw.connect(func(): BalanceTutorialOverlay.draw_live_balance_gauge(_bal_gauge_ctrl, _active_cfg))
	gp.add_child(_bal_gauge_ctrl)

	_bal_rtl = RichTextLabel.new()
	_bal_rtl.bbcode_enabled = true
	_bal_rtl.fit_content = true
	_bal_rtl.custom_minimum_size = Vector2(0, 108)
	_bal_rtl.add_theme_font_size_override("normal_font_size", 11)
	vb.add_child(_bal_rtl)

	_bal_advice_lbl = Label.new()
	_bal_advice_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bal_advice_lbl.add_theme_font_size_override("font_size", 11)
	_bal_advice_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	vb.add_child(_bal_advice_lbl)

	vb.add_child(HSeparator.new())

	var btn_auto := Button.new()
	btn_auto.text = "⚖  TEK TIKLA OTO DENGELE (+0.16 kgf | 0° Pitch & Roll)"
	btn_auto.custom_minimum_size = Vector2(0, 38)
	btn_auto.add_theme_font_size_override("font_size", 12)
	_menu_button(btn_auto, "green")
	btn_auto.pressed.connect(func(): auto_balance_requested.emit())
	vb.add_child(btn_auto)

	_bal_auto_chk = CheckBox.new()
	_bal_auto_chk.text = "Yeni ekipman / malzeme takınca otomatik dengele (Tavsiye)"
	_bal_auto_chk.toggled.connect(func(v: bool):
		if _suppress_ui: return
		auto_balance_mode_toggled.emit(v)
	)
	vb.add_child(_bal_auto_chk)

	var btn_tut := Button.new()
	btn_tut.text = "📖  Adım Adım Dengeleme Öğreticisini Aç (5 Adım Görselli)"
	btn_tut.custom_minimum_size = Vector2(0, 34)
	_menu_button(btn_tut, "slate")
	btn_tut.pressed.connect(func(): balance_tutorial_requested.emit())
	vb.add_child(btn_tut)

	var btn_ws_bal := Button.new()
	btn_ws_bal.text = "📐  3B Köpük Kesme, Balast & Sanal Havuz Atölyesini Aç (F10)"
	btn_ws_bal.custom_minimum_size = Vector2(0, 34)
	_menu_button(btn_ws_bal, "charcoal")
	btn_ws_bal.pressed.connect(func(): workshop_requested.emit())
	vb.add_child(btn_ws_bal)
	_ws_open_btns.append(btn_ws_bal)


func _build_page_ws_garage(parent: Control) -> void:
	# Kept in background for programmatic / future re-enablement; hidden when SHOW_EXTERNAL_CAD_UI == false
	var vb := _make_page_box(parent, "ws_garage")
	CockpitTheme.make_section_header(vb, "ARAÇ GARAJIM // KAYITLI ÖZEL TASARIMLAR", false)
	_garage_box = VBoxContainer.new()
	_garage_box.add_theme_constant_override("separation", 5)
	vb.add_child(_garage_box)
	refresh_garage()


func _build_page_env_water(parent: Control) -> void:
	var vb := _make_page_box(parent, "env_water")
	CockpitTheme.make_section_header(vb, "5 DOĞAL JERLOV SU OPTİĞİ PROFİLİ (CANLI 3B ÖNİZLEME)", false)
	for ec in ENV_CARDS:
		var eid: int = int(ec["id"])
		var eb := Button.new()
		eb.text = "%s\n   %s" % [str(ec["title"]), str(ec["desc"])]
		eb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		eb.add_theme_font_size_override("font_size", 11)
		_menu_button(eb, "slate" if eid == _active_env_profile else "dark")
		eb.pressed.connect(func(): _on_pick_water_profile(eid))
		vb.add_child(eb)
		_env_btns[eid] = eb

	vb.add_child(HSeparator.new())
	var b_sea := Button.new()
	b_sea.text = "🌬  Akıntı, Dalga & Beaufort Detaylarına Geç →"
	b_sea.custom_minimum_size = Vector2(0, 32)
	_menu_button(b_sea, "dark")
	b_sea.pressed.connect(func(): select_page("env_sea"))
	vb.add_child(b_sea)


func _build_page_env_sea(parent: Control) -> void:
	var vb := _make_page_box(parent, "env_sea")
	CockpitTheme.make_section_header(vb, "BEAUFORT DENİZ DURUMU ÖN AYARLARI (B0 – B5)", false)

	var b_row := HBoxContainer.new()
	b_row.add_theme_constant_override("separation", 4)
	vb.add_child(b_row)
	for bp in OceanCurrentField.PRESETS:
		var bid: int = int(bp["id"])
		var bb := Button.new()
		bb.text = str(bp["label"])
		bb.tooltip_text = str(bp["full_name"])
		bb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bb.add_theme_font_size_override("font_size", 10)
		_menu_button(bb, "dark")
		bb.pressed.connect(func(): _on_pick_beaufort(bid))
		b_row.add_child(bb)
		_beaufort_btns[bid] = bb

	var comp_panel := PanelContainer.new()
	comp_panel.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_PLOT, CockpitTheme.BORDER_SUBTLE, 1, 8, 4))
	vb.add_child(comp_panel)

	_mini_compass = Control.new()
	_mini_compass.custom_minimum_size = Vector2(220, 148)
	_mini_compass.draw.connect(_draw_mini_compass)
	_mini_compass.gui_input.connect(_on_mini_compass_input)
	comp_panel.add_child(_mini_compass)

	_layers_rtl = RichTextLabel.new()
	_layers_rtl.bbcode_enabled = true
	_layers_rtl.fit_content = true
	_layers_rtl.custom_minimum_size = Vector2(0, 38)
	_layers_rtl.add_theme_font_size_override("normal_font_size", 10)
	vb.add_child(_layers_rtl)

	var s_sp := _make_slider_row(vb, "Akıntı Hızı: 0.00 m/s", 0.0, 2.0, 0.02, 0.0, func(v: float):
		if _suppress_ui or _world == null or _world.current_field == null: return
		_world.current_field.base_speed_mps = v
		_lbl_speed.text = "Akıntı Hızı: %.2f m/s" % v
		sea_state_changed.emit()
		_refresh_header_and_summary()
	)
	_sl_speed = s_sp[0]; _lbl_speed = s_sp[1]

	var s_wv := _make_slider_row(vb, "Dalga Yüksekliği: 0.14 m", 0.0, 1.5, 0.02, 0.14, func(v: float):
		if _suppress_ui or _world == null or _world.current_field == null: return
		_world.current_field.wave_height_m = v
		_lbl_wave.text = "Dalga Yüksekliği: %.2f m" % v
		sea_state_changed.emit()
		_refresh_header_and_summary()
	)
	_sl_wave = s_wv[0]; _lbl_wave = s_wv[1]

	var s_tb := _make_slider_row(vb, "Su Bulanıklığı: 0.16", 0.0, 1.0, 0.02, 0.16, func(v: float):
		if _suppress_ui or _world == null or _world.current_field == null: return
		_world.current_field.turbidity = v
		_lbl_turb.text = "Su Bulanıklığı: %.2f" % v
		sea_state_changed.emit()
	)
	_sl_turb = s_tb[0]; _lbl_turb = s_tb[1]

	_chk_dynamic = CheckBox.new()
	_chk_dynamic.text = "Rastgele Dalgalanan Akıntı (Sağanak & Salınım)"
	_chk_dynamic.toggled.connect(func(on: bool):
		if _suppress_ui or _world == null or _world.current_field == null: return
		_world.current_field.dynamic_gusts_enabled = on
		sea_state_changed.emit()
	)
	vb.add_child(_chk_dynamic)

	_chk_multilayer = CheckBox.new()
	_chk_multilayer.text = "3 Katmanlı Derinlik Kayması (Termoklin Çapraz)"
	_chk_multilayer.toggled.connect(func(on: bool):
		if _suppress_ui or _world == null or _world.current_field == null: return
		_world.current_field.multilayer_shear_enabled = on
		sea_state_changed.emit()
	)
	vb.add_child(_chk_multilayer)

	var rand_row := HBoxContainer.new()
	rand_row.add_theme_constant_override("separation", 6)
	vb.add_child(rand_row)

	var btn_rand := Button.new()
	btn_rand.text = "🎲  Rastgele Deniz"
	btn_rand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_menu_button(btn_rand, "green")
	btn_rand.pressed.connect(_on_randomize_sea)
	rand_row.add_child(btn_rand)
	_btn_rand_sea = btn_rand

	_seed_lbl = Label.new()
	_seed_lbl.text = "Seed: #10420"
	_seed_lbl.custom_minimum_size = Vector2(86, 0)
	_seed_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_seed_lbl.add_theme_font_size_override("font_size", 11)
	_seed_lbl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT)
	rand_row.add_child(_seed_lbl)
	var seed_pad := Control.new()
	seed_pad.custom_minimum_size = Vector2(6, 0)
	rand_row.add_child(seed_pad)


func _build_page_env_salinity(parent: Control) -> void:
	var vb := _make_page_box(parent, "env_salinity")
	CockpitTheme.make_section_header(vb, "SU TUZLULUĞU & HİDROSTATİK KALDIRMA ETKİSİ", false)

	var sal_row := HBoxContainer.new()
	sal_row.add_theme_constant_override("separation", 5)
	vb.add_child(sal_row)
	for sd in [[1000.0, "Tatlı Su\n1000 kg/m³"], [1025.0, "Deniz\n1025 kg/m³"], [1030.0, "Akdeniz\n1030 kg/m³"]]:
		var rho_v: float = float(sd[0])
		var sb := Button.new()
		sb.text = str(sd[1])
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.custom_minimum_size = Vector2(0, 44)
		sb.add_theme_font_size_override("font_size", 14)
		sb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_menu_button(sb, "dark")
		sb.pressed.connect(func():
			if _world == null or _world.current_field == null: return
			_world.current_field.salinity_kg_m3 = rho_v
			sea_state_changed.emit()
			_refresh_salinity_view()
			_refresh_header_and_summary()
		)
		sal_row.add_child(sb)
		_sal_btns[rho_v] = sb

	var s_th := _make_slider_row(vb, "Termoklin Derinliği: 18 m", 6.0, 28.0, 1.0, 18.0, func(v: float):
		if _suppress_ui or _world == null or _world.current_field == null: return
		_world.current_field.thermocline_depth_m = v
		_lbl_thermo.text = "Termoklin Derinliği: %.0f m" % v
		sea_state_changed.emit()
	)
	_sl_thermo = s_th[0]; _lbl_thermo = s_th[1]

	vb.add_child(HSeparator.new())
	_sal_rtl = RichTextLabel.new()
	_sal_rtl.bbcode_enabled = true
	_sal_rtl.fit_content = true
	_sal_rtl.custom_minimum_size = Vector2(0, 155)
	_sal_rtl.add_theme_font_size_override("normal_font_size", 11)
	vb.add_child(_sal_rtl)

	var btn_sal_ab := Button.new()
	btn_sal_ab.text = "⚖  Aracı Bu Su Yoğunluğuna Göre Oto Dengele"
	btn_sal_ab.custom_minimum_size = Vector2(0, 34)
	_menu_button(btn_sal_ab, "green")
	btn_sal_ab.pressed.connect(func(): auto_balance_requested.emit())
	vb.add_child(btn_sal_ab)


func _build_page_sys_controls(parent: Control) -> void:
	var vb := _make_page_box(parent, "sys_controls")
	CockpitTheme.make_section_header(vb, "KLAVYE & ARDUSUB MODE 3 JOYSTICK AYARLARI", false)
	_ctrl_rtl = RichTextLabel.new()
	_ctrl_rtl.bbcode_enabled = true
	_ctrl_rtl.fit_content = true
	_ctrl_rtl.custom_minimum_size = Vector2(0, 180)
	_ctrl_rtl.add_theme_font_size_override("normal_font_size", 11)
	vb.add_child(_ctrl_rtl)

	var btn_ctrl := Button.new()
	btn_ctrl.text = "🎮  Detaylı Kontrol, Eksen Kalibrasyonu & Tuş Atama Menüsünü Aç (F9)"
	btn_ctrl.custom_minimum_size = Vector2(0, 38)
	_menu_button(btn_ctrl, "green")
	btn_ctrl.pressed.connect(func(): controls_requested.emit())
	vb.add_child(btn_ctrl)

	vb.add_child(HSeparator.new())
	CockpitTheme.make_section_header(vb, "DENEYİM, ÖĞRETİCİLER & BATARYA AYARLARI", false)

	_chk_tutorials = CheckBox.new()
	_chk_tutorials.text = "Etkileşimli Öğreticiler (Köşe Rehber Kartları)"
	_chk_tutorials.button_pressed = _tutorials_enabled_ui
	_chk_tutorials.toggled.connect(func(v: bool):
		_tutorials_enabled_ui = v
		tutorials_toggled.emit(v)
	)
	vb.add_child(_chk_tutorials)

	var btn_rst_tut := Button.new()
	btn_rst_tut.text = "↺  Öğreticileri Sıfırla"
	_menu_button(btn_rst_tut, "dark")
	btn_rst_tut.pressed.connect(func(): tutorials_reset_requested.emit())
	vb.add_child(btn_rst_tut)

	_chk_world_markers = CheckBox.new()
	_chk_world_markers.text = "3B Yer İşaretleri & AR Göstergeleri"
	_chk_world_markers.button_pressed = _world_markers_enabled_ui
	_chk_world_markers.toggled.connect(func(v: bool):
		_world_markers_enabled_ui = v
		world_markers_toggled.emit(v)
	)
	vb.add_child(_chk_world_markers)

	var d_lbl := Label.new()
	d_lbl.text = "Batarya Tüketim Ölçeği:"
	d_lbl.add_theme_font_size_override("font_size", 11)
	vb.add_child(d_lbl)
	var d_row := HBoxContainer.new()
	d_row.add_theme_constant_override("separation", 6)
	vb.add_child(d_row)
	for sv in [1.0, 4.0, 8.0]:
		var db := Button.new()
		db.text = "%d×" % int(sv)
		db.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_menu_button(db, "slate" if absf(sv - _battery_drain_scale_ui) < 0.2 else "dark")
		var s_cap: float = sv
		db.pressed.connect(func():
			_battery_drain_scale_ui = s_cap
			for dk in _drain_btns.keys():
				_menu_button(_drain_btns[dk] as Button, "slate" if absf(float(dk) - s_cap) < 0.2 else "dark")
			battery_drain_scale_changed.emit(s_cap)
		)
		d_row.add_child(db)
		_drain_btns[sv] = db


func _build_page_sys_shortcuts(parent: Control) -> void:
	var vb := _make_page_box(parent, "sys_shortcuts")
	CockpitTheme.make_section_header(vb, "KOKPİT KLAVYE KISAYOLLARI", false)
	var rtl := RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.fit_content = true
	rtl.custom_minimum_size = Vector2(0, 260)
	rtl.add_theme_font_size_override("normal_font_size", 11)
	rtl.text = (
		"[b]Hareket & Dalış[/b]\n" +
		"• [b]W / S / A / D:[/b] İleri, Geri, Sola, Sağa Kayma\n" +
		"• [b]Space / Shift:[/b] Yukarı Çıkış / Aşağı Dalış\n" +
		"• [b]Q / E:[/b] Sola / Sağa Dönüş (Yaw)  |  [b]U/J & Z/Y:[/b] Pitch / Roll\n" +
		"• [b]1 – 5:[/b] Manual / Stabilize / Depth / PosHold / AltHold\n" +
		"• [b][ / ] veya - / =:[/b] Pilot Gücü (Gain %25–%100)\n\n" +
		"[b]Aletler, Kamera & Optik[/b]\n" +
		"• [b]F[/b]  Takılı ön aleti kullan\n" +
		"• [b]C:[/b] Lazerli İnceleme Fotoğrafı  |  [b]H:[/b] TMS Bakım & Şarj\n" +
		"• [b]V:[/b] FPV ↔ 3. Şahıs ↔ 2. Sabit Kamera  |  [b]I:[/b] Vizyon Modu\n" +
		"• [b]L:[/b] Lumen LED  |  [b]K:[/b] 10 cm Lazer  |  [b]G:[/b] HUD Çerçevesi\n\n" +
		"[b]Menüler & Paneller[/b]\n" +
		"• [b]Tab:[/b] Mühendislik Çekmecesi  |  [b]O:[/b] Canlı Osiloskop\n" +
		"• [b]F9[/b]  Kontroller"
	)
	vb.add_child(rtl)


func _on_pick_dive_site(site_id: String) -> void:
	if _dive_locked:
		set_dive_site(_active_site_id)
		return
	set_dive_site(site_id)
	dive_site_selected.emit(site_id)


func _on_pick_water_profile(profile_id: int) -> void:
	if _dive_locked:
		set_environment_profile(_active_env_profile)
		return
	if _world != null and _world.current_field != null:
		if profile_id == UnderwaterWorld.EnvironmentProfile.TEST_POOL:
			_world.current_field.apply_beaufort_preset(OceanCurrentField.BeaufortPreset.POOL_B0)
		elif profile_id == UnderwaterWorld.EnvironmentProfile.TURBID_LAKE:
			_world.current_field.salinity_kg_m3 = 1000.0
			_world.current_field.turbidity = maxf(_world.current_field.turbidity, 0.72)
		elif profile_id == UnderwaterWorld.EnvironmentProfile.COASTAL_REEF:
			_world.current_field.salinity_kg_m3 = 1025.0
			_world.current_field.turbidity = clampf(_world.current_field.turbidity, 0.18, 0.36)
		else:
			_world.current_field.salinity_kg_m3 = 1025.0
	environment_selected.emit(profile_id)
	sea_state_changed.emit()
	_refresh_all_detail_views()


func _on_pick_beaufort(preset_id: int) -> void:
	if _world == null or _world.current_field == null:
		return
	_world.current_field.apply_beaufort_preset(preset_id)
	if preset_id == OceanCurrentField.BeaufortPreset.POOL_B0 and not _dive_locked:
		environment_selected.emit(UnderwaterWorld.EnvironmentProfile.TEST_POOL)
	sea_state_changed.emit()
	_refresh_all_detail_views()


func _on_randomize_sea() -> void:
	if _dive_locked or _world == null or _world.current_field == null:
		return
	var res: Dictionary = _world.current_field.randomize_sea(-1)
	environment_selected.emit(int(res["env_profile"]))
	sea_state_changed.emit()
	_refresh_all_detail_views()


func _on_mini_compass_input(ev: InputEvent) -> void:
	if _world == null or _world.current_field == null:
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
	var c: Vector2 = _mini_compass.size * 0.5
	var d: Vector2 = pos - c
	if d.length() < 5.0:
		return
	var deg: float = fposmod(rad_to_deg(atan2(d.x, -d.y)), 360.0)
	_world.current_field.base_dir_deg = roundf(deg / 5.0) * 5.0
	if _world.current_field.base_speed_mps < 0.05:
		_world.current_field.base_speed_mps = 0.25
	sea_state_changed.emit()
	_refresh_env_views()
	_refresh_header_and_summary()


func _draw_mini_compass() -> void:
	if _mini_compass == null or _world == null or _world.current_field == null:
		return
	var cf: OceanCurrentField = _world.current_field
	var sz: Vector2 = _mini_compass.size
	var c: Vector2 = sz * 0.5
	var r: float = minf(sz.x, sz.y) * 0.40
	var fnt: Font = ThemeDB.fallback_font

	_mini_compass.draw_circle(c, r, Color(0.18, 0.20, 0.23, 1.0))
	for frac in [0.5, 1.0]:
		_mini_compass.draw_arc(c, r * frac, 0.0, TAU, 40, Color(0.45, 0.49, 0.54, 0.9), 1.1)
	_mini_compass.draw_string(fnt, c + Vector2(-4, -r - 3), "K", HORIZONTAL_ALIGNMENT_CENTER, -1, 10, CockpitTheme.TEXT_PRIMARY)
	_mini_compass.draw_string(fnt, c + Vector2(r + 5, 4), "D", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, CockpitTheme.TEXT_PRIMARY)
	_mini_compass.draw_string(fnt, c + Vector2(-4, r + 12), "G", HORIZONTAL_ALIGNMENT_CENTER, -1, 10, CockpitTheme.TEXT_PRIMARY)
	_mini_compass.draw_string(fnt, c + Vector2(-r - 13, 4), "B", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, CockpitTheme.TEXT_PRIMARY)

	var s: Dictionary = cf.get_layer_summary(_sim_clock)
	var layers := [
		[float(s["deep_speed"]), float(s["deep_deg"]), CockpitTheme.RED_BRIGHT, 2.2],
		[float(s["mid_speed"]), float(s["mid_deg"]), CockpitTheme.GREEN_BRIGHT, 2.6],
		[float(s["surface_speed"]), float(s["surface_deg"]), Color(0.42, 0.78, 0.96, 1.0), 2.0],
	]
	for ly in layers:
		var spd: float = float(ly[0])
		var ang: float = deg_to_rad(float(ly[1]))
		var col: Color = ly[2] as Color
		var len_px: float = clampf(spd / 1.5, 0.18, 1.0) * r if spd > 0.01 else r * 0.22
		var dv := Vector2(sin(ang), -cos(ang))
		var tip: Vector2 = c + dv * len_px
		_mini_compass.draw_line(c, tip, col, float(ly[3]))
		var perp := Vector2(-dv.y, dv.x)
		_mini_compass.draw_colored_polygon(PackedVector2Array([tip, tip - dv * 7.0 + perp * 3.5, tip - dv * 7.0 - perp * 3.5]), col)

	_mini_compass.draw_circle(c, 3.2, CockpitTheme.TEXT_PRIMARY)
	_mini_compass.draw_string(fnt, Vector2(6, 14), "Pusula (Tıkla): %.0f° | %.2f m/s" % [cf.base_dir_deg, cf.base_speed_mps], HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.TEXT_SECONDARY)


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


func _draw_cockpit_menu_frame() -> void:
	var sz: Vector2 = _reticle_bg.size
	var open_l: float = 346.0
	var open_r: float = sz.x - 450.0
	var cx: float = (open_l + open_r) * 0.5
	var cy: float = sz.y * 0.5
	var r_outer: float = minf(maxf(76.0, (open_r - open_l) * 0.34), sz.y * 0.26)
	_reticle_bg.draw_arc(Vector2(cx, cy), r_outer, 0.0, TAU, 48, Color(0.85, 0.90, 0.94, 0.16), 1.1)
	var center_box := Rect2(cx - r_outer - 14.0, cy - r_outer - 14.0, (r_outer + 14.0) * 2.0, (r_outer + 14.0) * 2.0)
	CockpitTheme.draw_corner_brackets(_reticle_bg, center_box, Color(0.88, 0.92, 0.95, 0.32), 12.0, 1.3)


func refresh_garage() -> void:
	if _garage_box == null:
		return
	for c in _garage_box.get_children():
		c.queue_free()
	var designs: Array[Dictionary] = ROVConfig.discover_garage_designs()
	if designs.is_empty():
		var empty_l := Label.new()
		empty_l.text = "Henüz kayıtlı özel araç yok."
		empty_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_l.add_theme_font_size_override("font_size", 11)
		empty_l.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
		_garage_box.add_child(empty_l)
		return
	for d in designs:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var gb := Button.new()
		var sw_tag: String = " | ArduSub ✓" if bool(d["has_ardusub"]) else ""
		var cad_tag: String = " [CAD]" if bool(d["has_cad"]) else ""
		gb.text = "🛠 %s%s\n   %d Motor | %.1f kg%s" % [
			str(d["design_name"]), cad_tag, int(d["thruster_count"]), float(d["dry_mass_kg"]), sw_tag
		]
		gb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		gb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gb.add_theme_font_size_override("font_size", 11)
		_menu_button(gb, "dark")
		var dpath: String = str(d["path"])
		gb.disabled = _dive_locked
		gb.tooltip_text = "🔒 Dalış sırasında araç/atölye kilitli ([Esc] → Dalışı Bitir)" if _dive_locked else ""
		gb.pressed.connect(func(): custom_design_selected.emit(dpath))
		row.add_child(gb)
		if bool(d.get("deletable", false)):
			var del_b := Button.new()
			del_b.text = "🗑"
			del_b.custom_minimum_size = Vector2(36, 0)
			del_b.tooltip_text = "Kayıtlı özel aracı sil"
			_menu_button(del_b, "dark")
			del_b.disabled = _dive_locked
			del_b.pressed.connect(func():
				if ROVConfig.delete_garage_design(dpath):
					custom_design_deleted.emit(dpath)
					refresh_garage()
			)
			row.add_child(del_b)
		_garage_box.add_child(row)
	CockpitTheme.disable_focus_tree(_garage_box)
