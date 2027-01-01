class_name BalanceTutorialOverlay
extends CanvasLayer

## Interactive 5-Step ROV Hydrostatic Balance Tutorial + Reusable Live 2D Balance Gauge
## Explains Net Buoyancy, CoB/CoG (BG), Pitch Trim, Roll Trim, and 1-Click Auto-Balance
## in clear Turkish with custom-drawn physics illustrations in calm matte slate-gray styling.

signal closed()
signal auto_balance_requested()
signal open_workshop_balance_requested()

var _workshop_button: Button

func set_dive_locked(locked: bool):
	_workshop_button.visible = not locked

const STEPS: Array[Dictionary] = [
	{
		"title": "Adım 1 / 5 — Yüzdürme Dengesi (Batma vs. Yüzme)",
		"subtitle": "Hedef: +0.10 ile +0.25 kgf arası hafif pozitif yüzdürme",
		"body": (
			"[b]Neden hafif pozitif yüzdürme?[/b]\n" +
			"Gerçek profesyonel ROV'lar (BlueROV2 vb.) suda tamamen sıfır değil, [color=#56e0a2][b]+150..+200 gram[/b][/color] hafif yüzer dengelenir. Böylece pil biter veya motorlar kapanırsa araç dibe gömülmek yerine yavaşça yüzeye çıkar.\n\n" +
			"• [b]Araç batıyorsa (Negatif, ör. -0.40 kgf):[/b] Alt şasiden kurşun ağırlık sökün veya üst şasiye sentetik köpük ekleyin.\n" +
			"• [b]Araç yüzeye fırlıyorsa (Aşırı Pozitif, ör. +0.80 kgf):[/b] Alt şasiye kurşun balast ekleyin veya üst köpükleri tıraşlayın."
		),
	},
	{
		"title": "Adım 2 / 5 — Hacıyatmaz Kuralı: CoB Üstte, CoG Altta (BG ≥ 2.5 cm)",
		"subtitle": "Kaldırma merkezi (CoB) her zaman ağırlık merkezinin (CoG) üstünde olmalıdır",
		"body": (
			"[b]Araç suda neden dik durur?[/b]\n" +
			"Üstteki [color=#56e0a2][b]sentetik köpükler (CoB)[/b][/color] yukarı çekerken, alttaki [color=#ff8588][b]kurşun balastlar (CoG)[/b][/color] aşağı çeker. İkisi arasındaki dikey mesafeye [b]BG[/b] denir.\n\n" +
			"• [b]BG ≥ 2.5 cm:[/b] Araç dalga ve manevralarda kendiliğinden dikleşir (STABİL).\n" +
			"• [b]BG < 1.0 cm veya negatif:[/b] Köpükler sökülür ya da ağır parçalar üste takılırsa araç ters döner (KRİTİK)!\n" +
			"• [b]Kural:[/b] Köpük her zaman üstte, kurşun balast ve ağır batarya her zaman altta durmalıdır."
		),
	},
	{
		"title": "Adım 3 / 5 — Burun / Kıç Dengesi (Pitch = 0°)",
		"subtitle": "Öne kıskaç, kamera veya lazer takınca burun aşağı eğilir",
		"body": (
			"[b]Ekipman takınca araç neden öne/arkaya yatar?[/b]\n" +
			"Ön tarafa [b]Newton Kıskaç (+176 g)[/b] veya [b]5-DoF Kol (+958 g)[/b] taktığınızda ağırlık merkezi (CoG) öne kayar ve aracın burnu aşağı bakar ([color=#ff8588][b]Negatif Pitch[/b][/color]).\n\n" +
			"• [b]Çözüm 1 (Balast):[/b] Alt şasideki [b]arka kızağa (+Arka)[/b] denge kurşunu ekleyin.\n" +
			"• [b]Çözüm 2 (Köpük):[/b] Arka köpük bloğunu hafifçe kesin veya ön tarafa ek yüzdürme köpüğü koyun.\n" +
			"• [b]Dikkat:[/b] 6 motorlu araçlarda (KOBRA-6) aktif Pitch motoru olmadığı için fiziksel Pitch ≈ 0° çok önemlidir!"
		),
	},
	{
		"title": "Adım 4 / 5 — Sağ / Sol Dengesi (Roll = 0°) ve Tuzluluk Etkisi",
		"subtitle": "Simetrik yerleşim ve tatlı su ↔ deniz suyu yoğunluk farkı",
		"body": (
			"[b]Sağ / Sol Yatış (Roll):[/b]\n" +
			"Asimetrik tek bir ağırlık veya sensör takıldığında araç bir yana yatar. Atölyede [b]X-Simetrik İkiz Yerleştir[/b] kutusu açıkken eklenen her ağırlık sağ ve sol kızağa eşit konur.\n\n" +
			"[b]Tatlı Su (1000) ↔ Deniz Suyu (1025 kg/m³):[/b]\n" +
			"Tuzlu su daha yoğundur ve daha çok kaldırır! Denizde (+0.16 kgf) dengelenmiş 12 L bir ROV, tatlı su havuzuna/göle girince yaklaşık [b]300 g kaldırma kaybeder[/b] ve hafif batmaya başlar."
		),
	},
	{
		"title": "Adım 5 / 5 — Tek Tıkla Oto Dengele & 3sn Havuz Testi",
		"subtitle": "Karmaşık hesaplarla uğraşmadan anında mükemmel denge",
		"body": (
			"[b]Hızlı İş Akışı:[/b]\n" +
			"1. İstediğiniz donanım kitini, kıskacı, LED'leri veya sensörleri takın.\n" +
			"2. [color=#56e0a2][b]⚖ Tek Tıkla Oto Dengele[/b][/color] butonuna basın — fizik motoru tam gereken gramajda alt kurşun ve/veya üst köpüğü otomatik yerleştirip aracı [b]+0.16 kgf, 0.0° Pitch, 0.0° Roll[/b] dengesine getirir!\n" +
			"3. İsterseniz [b]☑ Donanım takınca otomatik dengele[/b] seçeneğini açık bırakın; ne takarsanız takın araç hep dengeli kalsın.\n" +
			"4. [b]💧 3sn Sanal Havuz Testi[/b] ile dalıştan önce aracın suda nasıl durduğunu canlı izleyin!"
		),
	},
]

var _step_idx: int = 0
var _root: Control
var _title_lbl: Label
var _sub_lbl: Label
var _step_dots_lbl: Label
var _diagram_ctrl: Control
var _body_rtl: RichTextLabel
var _btn_prev: Button
var _btn_next: Button


func _ready() -> void:
	layer = 49
	visible = false
	_build_ui()
	_refresh_step()
	CockpitTheme.disable_focus_tree(self)


func open_tutorial(start_step: int = 0) -> void:
	_step_idx = clampi(start_step, 0, STEPS.size() - 1)
	visible = true
	_refresh_step()


func close_tutorial() -> void:
	visible = false
	closed.emit()


func get_step_index() -> int:
	return _step_idx


func next_step() -> void:
	if _step_idx < STEPS.size() - 1:
		_step_idx += 1
		_refresh_step()


func prev_step() -> void:
	if _step_idx > 0:
		_step_idx -= 1
		_refresh_step()


func _refresh_step() -> void:
	var st: Dictionary = STEPS[_step_idx]
	_title_lbl.text = str(st["title"])
	_sub_lbl.text = str(st["subtitle"])
	_body_rtl.text = str(st["body"])
	var dots: PackedStringArray = []
	for i in range(STEPS.size()):
		dots.append("●" if i == _step_idx else "○")
	_step_dots_lbl.text = "  ".join(dots)
	_btn_prev.disabled = (_step_idx <= 0)
	_btn_next.text = "Bitir ve Kapat ✔" if _step_idx == STEPS.size() - 1 else "Sonraki Adım ▶"
	if _diagram_ctrl != null:
		_diagram_ctrl.queue_redraw()
	CockpitTheme.disable_focus_tree(self)


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = CockpitTheme.get_theme()
	add_child(_root)

	# Calm matte neutral backdrop (eliminates background distraction while learning!)
	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.16, 0.19, 0.22, 0.78)
	_root.add_child(backdrop)

	var card := PanelContainer.new()
	card.anchor_left = 0.14
	card.anchor_top = 0.08
	card.anchor_right = 0.86
	card.anchor_bottom = 0.92
	CockpitTheme.style_cockpit_glass(card, "neutral", 16)
	_root.add_child(card)

	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 10)
	card.add_child(mv)

	# Header
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	mv.add_child(hdr)

	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(5, 30)
	bar.color = CockpitTheme.ACCENT_SLATE
	hdr.add_child(bar)

	var h_txt := VBoxContainer.new()
	h_txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(h_txt)

	_title_lbl = Label.new()
	_title_lbl.add_theme_font_size_override("font_size", 15)
	_title_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_PRIMARY)
	h_txt.add_child(_title_lbl)

	_sub_lbl = Label.new()
	_sub_lbl.add_theme_font_size_override("font_size", 11)
	_sub_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	h_txt.add_child(_sub_lbl)

	var btn_x := Button.new()
	btn_x.text = "✖  Kapat (Esc)"
	CockpitTheme.style_action_button(btn_x, "red")
	btn_x.pressed.connect(close_tutorial)
	hdr.add_child(btn_x)

	mv.add_child(HSeparator.new())

	# Interactive 2D Physics Diagram Canvas
	var diag_panel := PanelContainer.new()
	diag_panel.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_PLOT, CockpitTheme.BORDER_SUBTLE, 1, 8, 6))
	mv.add_child(diag_panel)

	_diagram_ctrl = Control.new()
	_diagram_ctrl.custom_minimum_size = Vector2(0, 195)
	_diagram_ctrl.draw.connect(_draw_step_diagram)
	diag_panel.add_child(_diagram_ctrl)

	# Clear Turkish Explanation Body
	_body_rtl = RichTextLabel.new()
	_body_rtl.bbcode_enabled = true
	_body_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_rtl.add_theme_font_size_override("normal_font_size", 12)
	mv.add_child(_body_rtl)

	mv.add_child(HSeparator.new())

	# Quick Action Strip + Prev/Next Navigation
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 8)
	mv.add_child(nav)

	_btn_prev = Button.new()
	_btn_prev.text = "◀ Önceki"
	_btn_prev.custom_minimum_size = Vector2(110, 34)
	CockpitTheme.style_action_button(_btn_prev, "dark")
	_btn_prev.pressed.connect(prev_step)
	nav.add_child(_btn_prev)

	_step_dots_lbl = Label.new()
	_step_dots_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_step_dots_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_step_dots_lbl.add_theme_font_size_override("font_size", 14)
	_step_dots_lbl.add_theme_color_override("font_color", CockpitTheme.ACCENT_SLATE)
	nav.add_child(_step_dots_lbl)

	var btn_auto := Button.new()
	btn_auto.text = "⚖  Aracımı Şimdi Oto Dengele"
	btn_auto.custom_minimum_size = Vector2(205, 34)
	CockpitTheme.style_action_button(btn_auto, "green")
	btn_auto.pressed.connect(func():
		auto_balance_requested.emit()
		close_tutorial()
	)
	nav.add_child(btn_auto)

	_workshop_button = Button.new()
	var btn_ws := _workshop_button
	btn_ws.text = "📐  3B Denge Atölyesi"
	btn_ws.custom_minimum_size = Vector2(150, 34)
	CockpitTheme.style_action_button(btn_ws, "charcoal")
	btn_ws.pressed.connect(func():
		close_tutorial()
		open_workshop_balance_requested.emit()
	)
	nav.add_child(btn_ws)

	_btn_next = Button.new()
	_btn_next.text = "Sonraki Adım ▶"
	_btn_next.custom_minimum_size = Vector2(130, 34)
	CockpitTheme.style_action_button(_btn_next, "slate")
	_btn_next.pressed.connect(func():
		if _step_idx >= STEPS.size() - 1:
			close_tutorial()
		else:
			next_step()
	)
	nav.add_child(_btn_next)


func _draw_step_diagram() -> void:
	if _diagram_ctrl == null:
		return
	var c := _diagram_ctrl
	var sz: Vector2 = c.size
	var fnt: Font = ThemeDB.fallback_font
	var cy: float = sz.y * 0.54
	var col_ink := CockpitTheme.TEXT_PRIMARY
	var col_mut := CockpitTheme.TEXT_SECONDARY
	var col_grn := CockpitTheme.GREEN_BRIGHT
	var col_red := CockpitTheme.RED_BRIGHT
	var col_blu := Color(0.45, 0.78, 0.96, 1.0)

	# Subtle water surface line
	c.draw_line(Vector2(18, 26), Vector2(sz.x - 18, 26), Color(0.45, 0.78, 0.96, 0.55), 1.5)
	c.draw_string(fnt, Vector2(22, 20), "SU YÜZEYİ", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, col_blu)

	match _step_idx:
		0:
			# 3 ROV states: Sinking (-), Ideal (+0.16 kgf), Floating too high (+)
			var xs := [sz.x * 0.20, sz.x * 0.50, sz.x * 0.80]
			var ys := [cy + 26.0, cy, cy - 22.0]
			var lbls := ["BATIYOR (-0.45 kgf)", "İDEAL (+0.16 kgf) ✔", "AŞIRI YÜZER (+0.85 kgf)"]
			var cols := [col_red, col_grn, CockpitTheme.AMBER_WARN]
			var arr_dy := [28.0, -14.0, -32.0]
			for i in range(3):
				_draw_rov_side(c, Vector2(xs[i], ys[i]), 0.0, 0.72, false, false)
				_draw_arrow(c, Vector2(xs[i], ys[i]), Vector2(xs[i], ys[i] + arr_dy[i]), cols[i], 2.5)
				c.draw_string(fnt, Vector2(xs[i] - 66, sz.y - 10), lbls[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, cols[i])
		1:
			# CoB above CoG pendulum stability diagram
			var p := Vector2(sz.x * 0.36, cy)
			_draw_rov_side(c, p, 0.0, 1.05, false, false)
			var cob_p := p + Vector2(0, -28)
			var cog_p := p + Vector2(0, 22)
			c.draw_circle(cob_p, 7.0, col_grn)
			c.draw_circle(cog_p, 7.0, col_red)
			_draw_arrow(c, cob_p, cob_p + Vector2(0, -34), col_grn, 2.6)
			_draw_arrow(c, cog_p, cog_p + Vector2(0, 34), col_red, 2.6)
			c.draw_line(cob_p + Vector2(58, 0), cog_p + Vector2(58, 0), col_blu, 2.0)
			c.draw_string(fnt, cob_p + Vector2(14, 4), "CoB (Üst Köpük — Yukarı Çeker)", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col_grn)
			c.draw_string(fnt, cog_p + Vector2(14, 4), "CoG (Alt Kurşun — Aşağı Çeker)", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col_red)
			c.draw_string(fnt, Vector2(p.x + 68, (cob_p.y + cog_p.y) * 0.5 + 4), "BG ≥ 2.5 cm (Hacıyatmaz Dengesi)", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col_blu)
		2:
			# Before (Nose Down with Gripper) -> After (Aft Lead Counterweight = Level 0 deg)
			var p_bad := Vector2(sz.x * 0.27, cy + 4)
			var p_ok := Vector2(sz.x * 0.73, cy + 4)
			_draw_rov_side(c, p_bad, deg_to_rad(-16.0), 0.90, true, false)
			c.draw_string(fnt, Vector2(p_bad.x - 82, sz.y - 10), "Öne Kıskaç Takıldı → Burun Dalar (-Pitch)", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col_red)
			_draw_arrow(c, Vector2(sz.x * 0.44, cy), Vector2(sz.x * 0.56, cy), col_blu, 2.5)
			c.draw_string(fnt, Vector2(sz.x * 0.43, cy - 10), "+Arka Kurşun", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col_blu)
			_draw_rov_side(c, p_ok, 0.0, 0.90, true, true)
			c.draw_string(fnt, Vector2(p_ok.x - 78, sz.y - 10), "Arka Balast ile Düzleşti (Pitch 0.0°) ✔", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col_grn)
		3:
			# Front/Rear symmetry + Salinity comparison
			var p_sym := Vector2(sz.x * 0.28, cy)
			c.draw_rect(Rect2(p_sym - Vector2(46, 26), Vector2(92, 52)), Color(0.50, 0.54, 0.60), true)
			c.draw_rect(Rect2(p_sym - Vector2(46, 36), Vector2(92, 14)), Color(0.84, 0.26, 0.28), true)
			c.draw_rect(Rect2(p_sym + Vector2(-42, 22), Vector2(18, 12)), Color(0.92, 0.72, 0.34), true)
			c.draw_rect(Rect2(p_sym + Vector2(24, 22), Vector2(18, 12)), Color(0.92, 0.72, 0.34), true)
			c.draw_string(fnt, Vector2(p_sym.x - 74, sz.y - 10), "X-Simetrik İkiz Balast (Roll 0.0°)", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col_ink)

			var sx: float = sz.x * 0.58
			c.draw_string(fnt, Vector2(sx, cy - 30), "Tatlı Su (1000 kg/m³):  -300 g daha az kaldırma", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col_red)
			c.draw_string(fnt, Vector2(sx, cy), "Standart Deniz (1025 kg/m³):  Referans (+0.16 kgf)", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col_grn)
			c.draw_string(fnt, Vector2(sx, cy + 30), "Tuzlu Akdeniz (1030 kg/m³):  +60 g ek yüzme", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col_blu)
		_:
			# Step 5: Auto-Balance pipeline visual
			var boxes := ["1. Ekipman / Kit Tak", "2. ⚖ Oto Dengele", "3. Net +0.16 kgf | 0°", "4. 💧 3sn Havuz & Dalış"]
			var bw: float = (sz.x - 90.0) / 4.0
			for i in range(4):
				var bx: float = 24.0 + float(i) * (bw + 14.0)
				var r := Rect2(bx, cy - 26.0, bw, 52.0)
				var bg := col_grn if i == 1 else (CockpitTheme.BG_CHARCOAL if i == 2 else CockpitTheme.BG_ELEVATED)
				var fg := CockpitTheme.TEXT_ON_DARK if (i == 1 or i == 2) else col_ink
				c.draw_rect(r, bg, true)
				c.draw_rect(r, CockpitTheme.BORDER_SUBTLE, false, 1.2)
				c.draw_string(fnt, Vector2(bx + 8, cy + 4), boxes[i], HORIZONTAL_ALIGNMENT_LEFT, int(bw - 12), 10, fg)
				if i < 3:
					_draw_arrow(c, Vector2(bx + bw + 2, cy), Vector2(bx + bw + 12, cy), col_mut, 1.8)


static func _draw_rov_side(c: Control, center: Vector2, pitch_rad: float, sc: float, has_gripper: bool, has_aft_lead: bool) -> void:
	# Note: Bow is to the LEFT (-X on screen), Aft is to the RIGHT (+X on screen).
	# Negative pitch (nose down) rotates bow (-X) downward (+Y screen), i.e., counter-clockwise in screen coords (-angle).
	var rot_screen: float = pitch_rad
	var rot_pt := func(v: Vector2) -> Vector2:
		var vs: Vector2 = v * sc
		var ca: float = cos(rot_screen)
		var sa: float = sin(rot_screen)
		return center + Vector2(vs.x * ca - vs.y * sa, vs.x * sa + vs.y * ca)

	var body_pts := PackedVector2Array([
		rot_pt.call(Vector2(-48, -16)), rot_pt.call(Vector2(48, -16)),
		rot_pt.call(Vector2(48, 22)), rot_pt.call(Vector2(-48, 22)),
	])
	c.draw_colored_polygon(body_pts, Color(0.50, 0.54, 0.60, 0.98))
	# Red top foam
	var foam_pts := PackedVector2Array([
		rot_pt.call(Vector2(-44, -30)), rot_pt.call(Vector2(44, -30)),
		rot_pt.call(Vector2(44, -14)), rot_pt.call(Vector2(-44, -14)),
	])
	c.draw_colored_polygon(foam_pts, Color(0.84, 0.26, 0.28, 0.98))
	# Front acrylic dome (left side)
	c.draw_circle(rot_pt.call(Vector2(-48, 2)), 10.0 * sc, Color(0.52, 0.80, 0.94, 0.98))
	if has_gripper:
		var g_pts := PackedVector2Array([
			rot_pt.call(Vector2(-72, 10)), rot_pt.call(Vector2(-46, 10)),
			rot_pt.call(Vector2(-46, 20)), rot_pt.call(Vector2(-72, 20)),
		])
		c.draw_colored_polygon(g_pts, Color(0.76, 0.80, 0.85, 1.0))
	if has_aft_lead:
		var l_pts := PackedVector2Array([
			rot_pt.call(Vector2(20, 18)), rot_pt.call(Vector2(44, 18)),
			rot_pt.call(Vector2(44, 30)), rot_pt.call(Vector2(20, 30)),
		])
		c.draw_colored_polygon(l_pts, Color(0.92, 0.72, 0.34, 1.0))


static func _draw_arrow(c: Control, p0: Vector2, p1: Vector2, col: Color, w: float = 2.0) -> void:
	c.draw_line(p0, p1, col, w)
	var d: Vector2 = (p1 - p0)
	if d.length() < 4.0:
		return
	var dn: Vector2 = d.normalized()
	var perp := Vector2(-dn.y, dn.x)
	c.draw_colored_polygon(PackedVector2Array([p1, p1 - dn * 7.5 + perp * 4.0, p1 - dn * 7.5 - perp * 4.0]), col)


static func draw_live_balance_gauge(c: Control, cfg: ROVConfig) -> void:
	## Reusable live 2D Hydrostatic Balance Gauge (Side-View Pitch + Roll + Net Buoyancy Meter)
	if c == null or cfg == null:
		return
	var sz: Vector2 = c.size
	var fnt: Font = ThemeDB.fallback_font
	var sol: Dictionary = HydrostaticAssemblySolver.solve(cfg)

	var net_b: float = float(sol.get("net_buoyancy_kgf", 0.0))
	var pitch_deg: float = float(sol.get("static_pitch_deg", 0.0))
	var roll_deg: float = float(sol.get("static_roll_deg", 0.0))
	var bg_cm: float = float(sol.get("bg_y_m", 0.0)) * 100.0
	var cob_v: Vector3 = sol.get("cob_offset", Vector3.ZERO) as Vector3
	var cog_v: Vector3 = sol.get("cog_offset", Vector3.ZERO) as Vector3
	var is_ok: bool = (absf(net_b - 0.16) <= 0.24 and absf(pitch_deg) <= 2.5 and absf(roll_deg) <= 2.0 and bg_cm >= 2.0)

	# Background clean plot surface
	c.draw_rect(Rect2(Vector2.ZERO, sz), CockpitTheme.BG_PLOT, true)
	var left_cx: float = sz.x * 0.36
	var cy: float = sz.y * 0.50

	# Horizon reference line
	c.draw_line(Vector2(14, cy), Vector2(sz.x * 0.68, cy), Color(0.46, 0.50, 0.56, 0.9), 1.0)
	var clamped_p: float = clampf(pitch_deg, -28.0, 28.0)
	var has_gr: bool = cfg.get_gripper_type() != "none"
	var center_pt := Vector2(left_cx, cy)
	_draw_rov_side(c, center_pt, deg_to_rad(clamped_p), 0.72, has_gr, not cfg.ballast_weights.is_empty())

	# CoB & CoG live indicators projected from HydrostaticAssemblySolver.solve()
	var px_per_m: float = 360.0
	var p_rad: float = deg_to_rad(clamped_p)
	var ca: float = cos(p_rad)
	var sa: float = sin(p_rad)
	var cob_local := Vector2(clampf(cob_v.z * px_per_m, -36.0, 36.0), clampf(-cob_v.y * px_per_m, -28.0, 28.0))
	var cog_local := Vector2(clampf(cog_v.z * px_per_m, -36.0, 36.0), clampf(-cog_v.y * px_per_m, -28.0, 28.0))
	var cob_pt := center_pt + Vector2(cob_local.x * ca - cob_local.y * sa, cob_local.x * sa + cob_local.y * ca)
	var cog_pt := center_pt + Vector2(cog_local.x * ca - cog_local.y * sa, cog_local.x * sa + cog_local.y * ca)
	c.draw_circle(cob_pt, 4.2, CockpitTheme.GREEN_BRIGHT)
	c.draw_circle(cog_pt, 4.2, CockpitTheme.RED_BRIGHT)

	# Status badge & numbers
	var st_col := CockpitTheme.GREEN_BRIGHT if is_ok else CockpitTheme.RED_BRIGHT
	var st_txt := "DENGELİ ✔" if is_ok else "DENGE GEREKLİ ⚠"
	c.draw_string(fnt, Vector2(10, 15), "YAN GÖRÜNÜM (PITCH %+.1f° | ROLL %+.1f°)" % [pitch_deg, roll_deg], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, CockpitTheme.TEXT_SECONDARY)
	c.draw_string(fnt, Vector2(10, sz.y - 8), "BG: %.1f cm  |  %s" % [bg_cm, st_txt], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, st_col)

	# Vertical Net Buoyancy Bar on the right side
	var bx: float = sz.x * 0.78
	var by0: float = 20.0
	var bh: float = maxf(40.0, sz.y - 38.0)
	c.draw_rect(Rect2(bx, by0, 16.0, bh), Color(0.28, 0.31, 0.36), true)
	c.draw_rect(Rect2(bx, by0, 16.0, bh), CockpitTheme.BORDER_SUBTLE, false, 1.0)
	# Ideal green zone (+0.05 .. +0.35 kgf on [-1.2 .. +1.2] scale)
	var y_hi: float = by0 + bh * (1.0 - clampf((0.35 + 1.2) / 2.4, 0.0, 1.0))
	var y_lo: float = by0 + bh * (1.0 - clampf((0.05 + 1.2) / 2.4, 0.0, 1.0))
	c.draw_rect(Rect2(bx + 1, y_hi, 14.0, maxf(4.0, y_lo - y_hi)), Color(0.24, 0.78, 0.54, 0.45), true)
	# Live needle
	var frac: float = clampf((net_b + 1.2) / 2.4, 0.0, 1.0)
	var ny: float = by0 + bh * (1.0 - frac)
	c.draw_line(Vector2(bx - 4, ny), Vector2(bx + 20, ny), st_col, 2.8)
	if absf((ny + 4.0) - (by0 + 10.0)) >= 11.0:
		c.draw_string(fnt, Vector2(bx + 24, by0 + 10), "Yüzer", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.TEXT_MUTED)
	c.draw_string(fnt, Vector2(bx + 24, ny + 4), "%+.2f" % net_b, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, st_col)
	if absf((ny + 4.0) - (by0 + bh)) >= 11.0:
		c.draw_string(fnt, Vector2(bx + 24, by0 + bh), "Batar", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.TEXT_MUTED)
