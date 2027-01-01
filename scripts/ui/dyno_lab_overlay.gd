class_name DynoLabOverlay
extends CanvasLayer

## Tactical Black/Red/Green Virtual Tow-Tank & Engineering Dynamometer Overlay.
## Displays live oscilloscope plots for Drag Polar, Roll Free-Decay, Depth PID Step-Response
## and Single-Thruster Fault Resilience for any ROV or custom CAD design.

signal closed()

var _config: ROVConfig = null
var _bench: Dictionary = {}

var _root: Control
var _title_lbl: Label
var _grade_lbl: Label
var _summary_rtl: RichTextLabel
var _export_lbl: Label

var _plot_polar: Control
var _plot_roll: Control
var _plot_step: Control
var _plot_fault: Control


func _ready() -> void:
	layer = 40
	visible = false
	_build_ui()
	CockpitTheme.disable_focus_tree(self)


func open_for_config(cfg: ROVConfig) -> void:
	_config = cfg.duplicate_config()
	_run_and_refresh()
	visible = true


func close_overlay() -> void:
	visible = false
	closed.emit()


func _run_and_refresh() -> void:
	if _config == null:
		return
	_bench = DynoBench.run_full_benchmark(_config)
	_title_lbl.text = "  SANAL TEST HAVUZU & MÜHENDİSLİK DİNAMOMETRESİ  //  %s" % _config.design_name.to_upper()

	var g: String = str(_bench["grade"])
	var sc: float = float(_bench["score"])
	_grade_lbl.text = "SINIF %s  |  %.0f / 100" % [g, sc]
	var g_col: Color = CockpitTheme.GREEN_BRIGHT if (g == "S" or g == "A") else (CockpitTheme.AMBER_WARN if g == "B" else CockpitTheme.RED_BRIGHT)
	_grade_lbl.add_theme_color_override("font_color", g_col)

	var boll: Dictionary = _bench["bollard"]
	var pol: Dictionary = _bench["polar"]
	var rd: Dictionary = _bench["roll_decay"]
	var sr: Dictionary = _bench["step_response"]
	var hydro: Dictionary = _bench["hydrostatics"]
	var auth: Dictionary = _bench["authority"]

	var txt: String = "[color=#56e0a2][b]BOLLARD İTKİ & 6-DoF OTORİTE[/b][/color]  (Aktif Motor: %d/%d | DoF Rank: %d/6 | T/W: %.2f)\n" % [
		int(auth["active_thrusters"]), int(auth["total_thrusters"]), int(auth["dof_rank"]), float(auth["thrust_to_weight"])
	]
	txt += "  • İleri: [b]%.1f N[/b] (%.0f W)  |  Geri: [b]%.1f N[/b]  |  Yana: [b]%.1f N[/b]  |  Dikey: [b]+%.1f / -%.1f N[/b]  |  Yaw: [b]%.2f N·m[/b]  |  Pitch/Roll: [b]%.2f / %.2f N·m[/b]\n" % [
		float(boll["surge_fwd_n"]), float(boll["surge_fwd_w"]), float(boll["surge_rev_n"]), float(boll["sway_n"]),
		float(boll["heave_up_n"]), float(boll["heave_down_n"]), float(boll["yaw_nm"]), float(boll["pitch_nm"]), float(boll["roll_nm"])
	]
	txt += "[color=#56e0a2][b]HİDRODİNAMİK PERFORMANS & BATARYA MENZİLİ[/b][/color]\n"
	txt += "  • Maks. Hız (İleri): [b]%.2f m/s (%.2f knot)[/b]  |  Yana: [b]%.2f m/s[/b]  |  Dikey: [b]%.2f m/s[/b]  |  Karşı Akıntı Limiti: [b]%.2f m/s[/b]\n" % [
		float(pol["top_speed_surge_mps"]), float(pol["top_speed_surge_knots"]), float(pol["top_speed_sway_mps"]),
		float(pol["top_speed_heave_mps"]), float(pol["max_current_hold_mps"])
	]
	txt += "  • En Verimli Seyir: [b]%.2f m/s[/b] -> [b]%.0f dk[/b] (Menzil: [b]%.2f km[/b])  |  Tam Gaz Süresi: [b]%.0f dk[/b] (%.0f Wh)\n" % [
		float(pol["best_cruise_mps"]), float(pol["cruise_endurance_min"]), float(pol["max_range_m"]) * 0.001,
		float(pol["full_throttle_min"]), float(pol["battery_wh"])
	]
	var stab_str: String = "[color=#56e0a2]STABİL[/color]" if not bool(rd["capsized"]) else "[color=#ff8588]ALABORA RİSKİ![/color]"
	txt += "[color=#ff8588][b]STABİLİTE & OTOMATİK KONTROL[/b][/color]  • Net Yüzdürme: [b]%+.2f kgf[/b] | BG: [b]%.1f cm[/b] | Yalpa Testi: %s (T_n=%.2f sn)\n" % [
		float(hydro["net_buoyancy_kgf"]), float(hydro["bg_y_m"]) * 100.0, stab_str, float(rd["natural_period_s"])
	]
	txt += "  • Depth-Hold 1m Basamak Tepkisi: Yükselme [b]%.2f sn[/b] | Aşım [b]%%%.1f[/b] | Kalıcı Hata [b]%.1f cm[/b] | Ort. Arıza Dayanımı: [b]%%%.0f[/b]" % [
		float(sr["rise_time_s"]), float(sr["overshoot_pct"]), float(sr["steady_error_cm"]), float(_bench["avg_fault_survival_pct"])
	]
	_summary_rtl.text = txt
	_export_lbl.text = ""

	_plot_polar.queue_redraw()
	_plot_roll.queue_redraw()
	_plot_step.queue_redraw()
	_plot_fault.queue_redraw()


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = CockpitTheme.get_theme()
	add_child(_root)

	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.24, 0.27, 0.29, 0.52)
	_root.add_child(backdrop)

	var main_panel := PanelContainer.new()
	main_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	main_panel.offset_left = 48.0
	main_panel.offset_top = 34.0
	main_panel.offset_right = -48.0
	main_panel.offset_bottom = -34.0
	main_panel.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_OBSIDIAN, CockpitTheme.OCEAN_BORDER, 1, 8, 12))
	CockpitTheme.attach_corner_frame(main_panel, Color(0.34, 0.84, 0.97, 0.72), 12.0, 1.7)
	_root.add_child(main_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	main_panel.add_child(vbox)

	# Header Row
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	vbox.add_child(hdr)

	var red_bar := ColorRect.new()
	red_bar.custom_minimum_size = Vector2(5, 26)
	red_bar.color = CockpitTheme.OCEAN_CYAN
	hdr.add_child(red_bar)

	_title_lbl = Label.new()
	_title_lbl.text = "SANAL TEST HAVUZU & MÜHENDİSLİK DİNAMOMETRESİ"
	_title_lbl.add_theme_font_size_override("font_size", 15)
	_title_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_PRIMARY)
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(_title_lbl)

	_grade_lbl = Label.new()
	_grade_lbl.text = "SINIF S | 95/100"
	_grade_lbl.add_theme_font_size_override("font_size", 16)
	hdr.add_child(_grade_lbl)

	var btn_retest := Button.new()
	btn_retest.text = "↻ Testi Yenile"
	CockpitTheme.style_action_button(btn_retest, "green")
	btn_retest.pressed.connect(_run_and_refresh)
	hdr.add_child(btn_retest)

	var btn_exp := Button.new()
	btn_exp.text = "📄 Rapor Kaydet (.md)"
	CockpitTheme.style_action_button(btn_exp, "dark")
	btn_exp.pressed.connect(func():
		if not _bench.is_empty():
			var fname: String = _config.design_name
			fname = fname.replace("Ç", "c").replace("ç", "c").replace("Ğ", "g").replace("ğ", "g")
			fname = fname.replace("İ", "i").replace("I", "i").replace("ı", "i").replace("Ö", "o").replace("ö", "o")
			fname = fname.replace("Ş", "s").replace("ş", "s").replace("Ü", "u").replace("ü", "u").to_lower()
			for bad_c in [" ", "/", "\\", ":", "*", "?", "\"", "<", ">", "|", "(", ")", "+"]:
				fname = fname.replace(bad_c, "_")
			while fname.contains("__"):
				fname = fname.replace("__", "_")
			fname = fname.strip_edges().trim_prefix("_").trim_suffix("_")
			var out_p: String = DynoBench.export_markdown_report(_bench, "user://exports/%s_dyno.md" % fname.left(32))
			_export_lbl.text = "Rapor kaydedildi: %s" % out_p if not out_p.is_empty() else "Kayıt hatası!"
	)
	hdr.add_child(btn_exp)

	var btn_close := Button.new()
	btn_close.text = "✖ KAPAT"
	CockpitTheme.style_action_button(btn_close, "red")
	btn_close.pressed.connect(close_overlay)
	hdr.add_child(btn_close)

	# KPI Summary Panel
	var sum_panel := PanelContainer.new()
	CockpitTheme.style_cockpit_glass(sum_panel, "neutral", 10)
	vbox.add_child(sum_panel)
	_summary_rtl = RichTextLabel.new()
	_summary_rtl.bbcode_enabled = true
	_summary_rtl.fit_content = true
	_summary_rtl.custom_minimum_size = Vector2(0, 118)
	_summary_rtl.add_theme_font_size_override("normal_font_size", 12)
	sum_panel.add_child(_summary_rtl)

	# 2x2 Oscilloscope Grid
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	vbox.add_child(grid)

	_plot_polar = _make_plot_card(grid, _draw_polar_plot)
	_plot_roll = _make_plot_card(grid, _draw_roll_plot)
	_plot_step = _make_plot_card(grid, _draw_step_plot)
	_plot_fault = _make_plot_card(grid, _draw_fault_plot)

	_export_lbl = Label.new()
	_export_lbl.add_theme_font_size_override("font_size", 11)
	_export_lbl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT)
	vbox.add_child(_export_lbl)


func _make_plot_card(parent: Control, draw_cb: Callable) -> Control:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_ELEVATED, CockpitTheme.BORDER_SUBTLE, 1, 6, 4))
	parent.add_child(p)
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.draw.connect(draw_cb)
	p.add_child(c)
	return c


func _draw_osc_frame(c: Control, title: String, subtitle: String) -> Rect2:
	var sz: Vector2 = c.size
	var fnt: Font = ThemeDB.fallback_font
	c.draw_string(fnt, Vector2(10, 16), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, CockpitTheme.TEXT_PRIMARY)
	c.draw_string(fnt, Vector2(10, 30), subtitle, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, CockpitTheme.TEXT_SECONDARY)

	var r := Rect2(44.0, 38.0, maxf(60.0, sz.x - 58.0), maxf(50.0, sz.y - 60.0))
	c.draw_rect(r, CockpitTheme.BG_PLOT, true)
	for gx in range(1, 5):
		var x: float = r.position.x + r.size.x * (float(gx) / 5.0)
		c.draw_line(Vector2(x, r.position.y), Vector2(x, r.position.y + r.size.y), Color(0.34, 0.37, 0.42, 0.85), 1.0)
	for gy in range(1, 4):
		var y: float = r.position.y + r.size.y * (float(gy) / 4.0)
		c.draw_line(Vector2(r.position.x, y), Vector2(r.position.x + r.size.x, y), Color(0.34, 0.37, 0.42, 0.85), 1.0)
	c.draw_rect(r, CockpitTheme.BORDER_SUBTLE, false, 1.0)
	CockpitTheme.draw_corner_brackets(c, r, CockpitTheme.TEXT_SECONDARY, 7.0, 1.3)
	return r


func _draw_polar_plot() -> void:
	if _bench.is_empty(): return
	var pol: Dictionary = _bench["polar"]
	var r: Rect2 = _draw_osc_frame(_plot_polar, "1. HİDRODİNAMİK DİRENÇ & GÜÇ POLARI", "Yeşil: Güç (W)  |  Kırmızı: Su Direnci (N)  vs  Hız (m/s)")
	var sp_curve: Array = pol["speed_power_curve"]
	var dr_curve: Array = pol["drag_curve"]
	if sp_curve.size() < 2: return

	var max_v: float = maxf(0.5, float((sp_curve[sp_curve.size() - 1] as Vector2).x))
	var max_w: float = maxf(50.0, float((sp_curve[sp_curve.size() - 1] as Vector2).y) * 1.1)
	var max_d: float = maxf(10.0, float((dr_curve[dr_curve.size() - 1] as Vector2).y) * 1.1)

	var pts_w := PackedVector2Array()
	var pts_d := PackedVector2Array()
	for i in range(sp_curve.size()):
		var v_p: Vector2 = sp_curve[i] as Vector2
		var d_p: Vector2 = dr_curve[i] as Vector2
		var px: float = r.position.x + (v_p.x / max_v) * r.size.x
		var py_w: float = r.position.y + r.size.y - (v_p.y / max_w) * r.size.y
		var py_d: float = r.position.y + r.size.y - (d_p.y / max_d) * r.size.y
		pts_w.append(Vector2(px, py_w))
		pts_d.append(Vector2(px, py_d))

	_plot_polar.draw_polyline(pts_w, CockpitTheme.GREEN_BRIGHT, 2.2)
	_plot_polar.draw_polyline(pts_d, CockpitTheme.RED_BRIGHT, 2.0)

	var fnt: Font = ThemeDB.fallback_font
	_plot_polar.draw_string(fnt, Vector2(4, r.position.y + 10), "%.0fW" % max_w, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.GREEN_BRIGHT)
	_plot_polar.draw_string(fnt, Vector2(4, r.position.y + 24), "%.0fN" % max_d, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.RED_BRIGHT)
	_plot_polar.draw_string(fnt, Vector2(r.position.x + r.size.x - 48, r.position.y + r.size.y + 14), "%.2f m/s" % max_v, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.TEXT_PRIMARY)


func _draw_roll_plot() -> void:
	if _bench.is_empty(): return
	var rd: Dictionary = _bench["roll_decay"]
	var r: Rect2 = _draw_osc_frame(_plot_roll, "2. 30° YALPA SERBEST SALINIM (HİDROSTATİK STABİLİTE)", "Motorlar KAPALI (8 sn) — Sıfıra sönüm = Stabil | 180° = Alabora")
	var samples: Array = rd["samples"]
	if samples.size() < 2: return

	var cap: bool = bool(rd["capsized"])
	var y_lim: float = 180.0 if cap else 38.0
	var mid_y: float = r.position.y + r.size.y * 0.5
	_plot_roll.draw_line(Vector2(r.position.x, mid_y), Vector2(r.position.x + r.size.x, mid_y), Color(0.28, 0.52, 0.34, 0.65), 1.0)

	var pts := PackedVector2Array()
	for s in samples:
		var v: Vector2 = s as Vector2
		var px: float = r.position.x + (v.x / 8.0) * r.size.x
		var py: float = clampf(mid_y - (v.y / y_lim) * (r.size.y * 0.46), r.position.y + 2.0, r.position.y + r.size.y - 2.0)
		pts.append(Vector2(px, py))

	_plot_roll.draw_polyline(pts, CockpitTheme.RED_BRIGHT if cap else CockpitTheme.GREEN_BRIGHT, 2.2)
	var fnt: Font = ThemeDB.fallback_font
	_plot_roll.draw_string(fnt, Vector2(4, r.position.y + 10), "+%.0f°" % y_lim, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.TEXT_SECONDARY)
	_plot_roll.draw_string(fnt, Vector2(4, mid_y + 3), "0°", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.GREEN_BRIGHT)
	_plot_roll.draw_string(fnt, Vector2(4, r.position.y + r.size.y), "-%.0f°" % y_lim, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.TEXT_SECONDARY)


func _draw_step_plot() -> void:
	if _bench.is_empty(): return
	var sr: Dictionary = _bench["step_response"]
	var r: Rect2 = _draw_osc_frame(_plot_step, "3. DEPTH HOLD PID BASAMAK TEPKİSİ (2.0 m → 3.0 m)", "Kırmızı Çizgi: Hedef (3.0 m)  |  Yeşil Eğri: Gerçek Derinlik")
	var samples: Array = sr["samples"]
	if samples.size() < 2: return

	var d_min: float = 1.8
	var d_max: float = 3.5
	var target_y: float = r.position.y + r.size.y - ((3.0 - d_min) / (d_max - d_min)) * r.size.y
	_plot_step.draw_line(Vector2(r.position.x, target_y), Vector2(r.position.x + r.size.x, target_y), CockpitTheme.RED_BRIGHT, 1.4)

	var pts := PackedVector2Array()
	for s in samples:
		var v: Vector2 = s as Vector2
		var px: float = r.position.x + (v.x / 8.0) * r.size.x
		var py: float = clampf(r.position.y + r.size.y - ((v.y - d_min) / (d_max - d_min)) * r.size.y, r.position.y + 2.0, r.position.y + r.size.y - 2.0)
		pts.append(Vector2(px, py))

	_plot_step.draw_polyline(pts, CockpitTheme.GREEN_BRIGHT, 2.2)
	var fnt: Font = ThemeDB.fallback_font
	_plot_step.draw_string(fnt, Vector2(4, target_y + 4), "3.0m", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.RED_BRIGHT)
	_plot_step.draw_string(fnt, Vector2(4, r.position.y + r.size.y - 2), "1.8m", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.TEXT_SECONDARY)
	_plot_step.draw_string(fnt, Vector2(r.position.x + r.size.x - 28, r.position.y + r.size.y + 14), "8.0 sn", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.TEXT_SECONDARY)


func _draw_fault_plot() -> void:
	if _bench.is_empty(): return
	var rows: Array = _bench["fault_matrix"]
	var r: Rect2 = _draw_osc_frame(_plot_fault, "4. TEK MOTOR ARIZA DAYANIKLILIK MATRİSİ (RPI MIXER)", "Her motor tek tek bozulduğunda kalan 6-DoF kontrol yüzdesi")
	if rows.is_empty(): return

	var fnt: Font = ThemeDB.fallback_font
	var n: int = rows.size()
	var slot_w: float = r.size.x / float(maxi(1, n))
	var bar_w: float = clampf(slot_w * 0.56, 12.0, 44.0)
	for i in range(n):
		var row: Dictionary = rows[i]
		var pct: float = clampf(float(row["survival_pct"]), 0.0, 100.0)
		var bh: float = (pct / 100.0) * (r.size.y - 16.0)
		var bx: float = r.position.x + slot_w * (float(i) + 0.5) - bar_w * 0.5
		var by: float = r.position.y + r.size.y - bh
		var col: Color = CockpitTheme.GREEN_BRIGHT if pct >= 70.0 else (CockpitTheme.AMBER_WARN if pct >= 45.0 else CockpitTheme.RED_BRIGHT)
		_plot_fault.draw_rect(Rect2(bx, by, bar_w, bh), col * Color(1, 1, 1, 0.78), true)
		_plot_fault.draw_rect(Rect2(bx, by, bar_w, bh), col, false, 1.2)
		_plot_fault.draw_string(fnt, Vector2(bx, by - 3.0), "%.0f%%" % pct, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, col)
		_plot_fault.draw_string(fnt, Vector2(bx, r.position.y + r.size.y + 13.0), "M%d" % (i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.TEXT_PRIMARY)
