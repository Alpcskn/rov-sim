class_name USVTandemHUD
extends CanvasLayer

## Faz 5 Surface Vessel + ROV Tandem Operations HUD (Layer 18):
##   - Styled 100% with ROVLab Deep-Ocean Glassmorphic CockpitTheme
##   - Supports ALL surface vessels dynamically via active vessel display/short name
##   - Top-Left Compact Mission & Vessel Status Card (sits cleanly below DiveHUD top bar)
##   - Top-Right 2D Live Tactical Ocean Radar (650 m range, clickable zones, dashed cable circle, drag glow)
##   - Bottom-Left Marine Instruments Card (visible ONLY in surface vessel focus -> zero DiveHUD overlap)
##   - Bottom-Center Tandem Control Dock (shifts cleanly above DiveHUD bottom dock when in ROV focus)

signal deploy_rov_requested()
signal recover_rov_requested()
signal toggle_focus_requested()
signal cycle_support_mode_requested()
signal cycle_kemi_cam_requested()
signal toggle_kemi_lights_requested()
signal kemi_mode_selected(mode_id: int)
signal radar_zone_selected(zone_id: String)
signal spawn_new_zone_requested()
signal open_menu_requested()
signal weather_cycle_requested()
signal time_cycle_requested()
signal toggle_dvl_requested()
signal toggle_sonar_requested()
signal radar_waypoint_requested(world_pos: Vector3)
signal radar_waypoint_cancel_requested()

const RADAR_MAX_RANGE_M: float = 650.0
const RADAR_RINGS_M: Array[float] = [100.0, 300.0, 600.0]
const ECHOSOUNDER_INTERVAL_S: float = 0.125


class _SonarProfileView extends Control:
	const MAX_SAMPLES: int = 72
	var samples: Array[Dictionary] = []
	var scroll_phase: float = 0.0
	var last_depth_m: float = 0.0
	var last_ahead_min_depth_m: float = 99.0
	var last_obj_label: String = ""

	func _init() -> void:
		custom_minimum_size = Vector2(260.0, 104.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true

	func push_sample(depth_m: float, obj_depth_m: float, is_obj: bool, obj_label: String = "", ahead_min_depth_m: float = 99.0) -> void:
		var d_clamped: float = maxf(0.0, depth_m)
		var od_clamped: float = maxf(0.0, obj_depth_m)
		samples.append({
			"depth_m": d_clamped,
			"obj_depth_m": od_clamped,
			"is_obj": is_obj,
			"obj_label": obj_label,
			"ahead_min_depth_m": ahead_min_depth_m,
		})
		while samples.size() > MAX_SAMPLES:
			samples.pop_front()
		scroll_phase += 1.0
		last_depth_m = d_clamped
		last_ahead_min_depth_m = ahead_min_depth_m
		if is_obj and not obj_label.is_empty():
			last_obj_label = obj_label
		queue_redraw()

	func get_sample_count() -> int:
		return samples.size()

	func _draw() -> void:
		var sz: Vector2 = size
		if sz.x < 40.0 or sz.y < 30.0:
			return
		var font: Font = CockpitTheme.get_ui_font()
		if font == null:
			font = ThemeDB.fallback_font

		# Deep navy acoustic canvas background + crisp cyan border
		draw_rect(Rect2(Vector2.ZERO, sz), Color(0.012, 0.034, 0.064, 0.97), true)
		draw_rect(Rect2(Vector2(0.5, 0.5), sz - Vector2(1.0, 1.0)), Color(0.28, 0.78, 0.94, 0.62), false, 1.0)

		var plot_x0: float = 28.0
		var plot_x1: float = sz.x - 4.0
		var plot_y0: float = 4.0
		var plot_y1: float = sz.y - 4.0
		var plot_w: float = maxf(10.0, plot_x1 - plot_x0)
		var plot_h: float = maxf(10.0, plot_y1 - plot_y0)

		# Auto-scale vertical depth window cleanly to local bathymetry
		var peak_d: float = 16.0
		for s in samples:
			var sd: float = float(s.get("depth_m", 0.0))
			if sd > peak_d:
				peak_d = sd
		var scale_max_d: float = clampf(ceilf((peak_d * 1.18) / 5.0) * 5.0, 10.0, 120.0)
		var step_m: float = 5.0 if scale_max_d <= 20.0 else (10.0 if scale_max_d <= 45.0 else (20.0 if scale_max_d <= 90.0 else 30.0))

		# Subtle vertical scrolling time gridlines
		var v_step: float = plot_w / 6.0
		var v_off: float = fmod(scroll_phase * (plot_w / float(MAX_SAMPLES - 1)), v_step)
		var vx: float = plot_x1 - v_off
		while vx >= plot_x0:
			draw_line(Vector2(vx, plot_y0), Vector2(vx, plot_y1), Color(0.16, 0.44, 0.58, 0.16), 1.0)
			vx -= v_step

		# Horizontal depth gridlines & axis labels (0 m, -10 m, -20 m, ...)
		var d_tick: float = 0.0
		while d_tick <= scale_max_d + 0.01:
			var frac: float = clampf(d_tick / scale_max_d, 0.0, 1.0)
			var gy: float = lerpf(plot_y0, plot_y1, frac)
			var gcol: Color = Color(0.28, 0.72, 0.88, 0.36) if d_tick < 0.1 else Color(0.18, 0.48, 0.64, 0.24)
			draw_line(Vector2(plot_x0, gy), Vector2(plot_x1, gy), gcol, 1.0)
			if font != null:
				var lbl_d: String = "0m" if d_tick < 0.1 else "-%d" % int(roundf(d_tick))
				draw_string(font, Vector2(3.0, clampf(gy + 3.0, 10.0, sz.y - 2.0)), lbl_d, HORIZONTAL_ALIGNMENT_LEFT, 24.0, 8, Color(0.56, 0.78, 0.90, 0.78))
			d_tick += step_m

		# Left gutter divider
		draw_line(Vector2(plot_x0, plot_y0), Vector2(plot_x0, plot_y1), Color(0.22, 0.54, 0.70, 0.40), 1.0)

		var n: int = samples.size()
		if n == 0:
			if font != null:
				draw_string(font, Vector2(plot_x0 + 12.0, sz.y * 0.5 + 3.0), "BATİMETRİ TARANIYOR...", HORIZONTAL_ALIGNMENT_LEFT, plot_w - 20.0, 9, Color(0.45, 0.74, 0.88, 0.70))
			return

		var dx: float = plot_w / float(MAX_SAMPLES - 1)
		var ridge_pts := PackedVector2Array()
		var body_pts := PackedVector2Array()
		var sed_top := PackedVector2Array()
		var sed_bot := PackedVector2Array()
		var latest_obj_lbl: String = ""
		var latest_obj_pt := Vector2.ZERO
		var has_obj_tag: bool = false

		for i in range(n):
			var s: Dictionary = samples[i]
			var sx: float = plot_x1 - float(n - 1 - i) * dx
			if n == 1:
				sx = plot_x1
			var sd: float = float(s.get("depth_m", 0.0))
			var sy: float = lerpf(plot_y0, plot_y1, clampf(sd / scale_max_d, 0.0, 1.0))
			ridge_pts.append(Vector2(sx, sy))
			sed_top.append(Vector2(sx, sy))
			sed_bot.append(Vector2(sx, minf(plot_y1, sy + 7.5)))

		if n == 1:
			var p0: Vector2 = ridge_pts[0]
			ridge_pts = PackedVector2Array([Vector2(plot_x0, p0.y), Vector2(plot_x1, p0.y)])
			sed_top = ridge_pts.duplicate()
			sed_bot = PackedVector2Array([Vector2(plot_x0, minf(plot_y1, p0.y + 7.5)), Vector2(plot_x1, minf(plot_y1, p0.y + 7.5))])

		# 1) Deep seabed body polygon
		body_pts.append(Vector2(ridge_pts[0].x, plot_y1))
		for pt in ridge_pts:
			body_pts.append(pt)
		body_pts.append(Vector2(ridge_pts[ridge_pts.size() - 1].x, plot_y1))
		if body_pts.size() >= 3:
			draw_colored_polygon(body_pts, Color(0.05, 0.24, 0.34, 0.88))

		# 2) Acoustic sediment return sub-layer
		var sed_poly := PackedVector2Array()
		for pt in sed_top:
			sed_poly.append(pt)
		for bi in range(sed_bot.size() - 1, -1, -1):
			sed_poly.append(sed_bot[bi])
		if sed_poly.size() >= 3:
			draw_colored_polygon(sed_poly, Color(0.13, 0.52, 0.66, 0.64))

		# 3) Acoustic anomaly / underwater structure highlights (wreck, hull keel, reef, pier)
		var bar_w: float = maxf(2.4, dx * 1.15)
		for i in range(n):
			var s: Dictionary = samples[i]
			if not bool(s.get("is_obj", false)):
				continue
			var sx: float = plot_x1 - float(n - 1 - i) * dx
			var sd: float = float(s.get("depth_m", 0.0))
			var od: float = float(s.get("obj_depth_m", 0.0))
			if od <= 0.1 or od >= sd - 0.3:
				od = maxf(0.5, sd - 2.6)
			var sy: float = lerpf(plot_y0, plot_y1, clampf(sd / scale_max_d, 0.0, 1.0))
			var oy: float = lerpf(plot_y0, plot_y1, clampf(od / scale_max_d, 0.0, 1.0))
			var h_bar: float = maxf(4.0, sy - oy)
			draw_rect(Rect2(sx - bar_w * 0.85, oy - 1.5, bar_w * 1.7, h_bar + 3.0), Color(1.0, 0.48, 0.10, 0.30), true)
			draw_rect(Rect2(sx - bar_w * 0.5, oy, bar_w, h_bar), Color(1.0, 0.76, 0.22, 0.86), true)
			draw_line(Vector2(sx - bar_w * 0.6, oy), Vector2(sx + bar_w * 0.6, oy), Color(1.0, 0.96, 0.72, 0.98), 1.8)
			var olbl: String = str(s.get("obj_label", ""))
			if not olbl.is_empty():
				latest_obj_lbl = olbl
				latest_obj_pt = Vector2(sx, oy)
				has_obj_tag = true

		# 4) Crisp seabed acoustic return ridge line (cyan in deep water, amber-gold in shallow < 4.5 m)
		for i in range(ridge_pts.size() - 1):
			var p_a: Vector2 = ridge_pts[i]
			var p_b: Vector2 = ridge_pts[i + 1]
			var sample_idx: int = mini(i, n - 1)
			var d_val: float = float(samples[sample_idx].get("depth_m", 10.0))
			var seg_col: Color = Color(0.98, 0.62, 0.22, 0.98) if d_val < 3.5 else (Color(0.98, 0.82, 0.34, 0.98) if d_val < 5.0 else Color(0.36, 0.94, 1.0, 0.98))
			draw_line(p_a, p_b, seg_col, 1.9, true)

		# 5) Live Ping Cursor on right edge
		var cur_pt: Vector2 = ridge_pts[ridge_pts.size() - 1]
		draw_line(Vector2(plot_x1 - 0.5, plot_y0), Vector2(plot_x1 - 0.5, plot_y1), Color(0.36, 0.92, 1.0, 0.35), 1.0)
		draw_circle(cur_pt, 3.2, Color(0.36, 0.96, 1.0, 0.36))
		draw_circle(cur_pt, 1.8, Color(0.96, 1.0, 1.0, 0.98))

		# 6) Target anomaly tag pill inside echogram
		if has_obj_tag and font != null:
			var tag_txt: String = "◆ %s" % latest_obj_lbl
			var tag_w: float = clampf(float(tag_txt.length()) * 5.6 + 10.0, 64.0, plot_w - 8.0)
			var tx: float = clampf(latest_obj_pt.x - tag_w * 0.5, plot_x0 + 4.0, plot_x1 - tag_w - 4.0)
			var ty: float = clampf(latest_obj_pt.y - 16.0, plot_y0 + 2.0, plot_y1 - 15.0)
			draw_rect(Rect2(tx, ty, tag_w, 13.0), Color(0.18, 0.11, 0.03, 0.90), true)
			draw_rect(Rect2(tx, ty, tag_w, 13.0), Color(1.0, 0.76, 0.24, 0.88), false, 1.0)
			draw_string(font, Vector2(tx + 4.0, ty + 10.0), tag_txt, HORIZONTAL_ALIGNMENT_LEFT, tag_w - 8.0, 8, Color(1.0, 0.92, 0.66, 1.0))


class _ThrottleRudderBar extends Control:
	var throttle_01: float = 0.0
	var steer_deg: float = 0.0
	var steer_label: String = "DÜMEN"

	func _init() -> void:
		custom_minimum_size = Vector2(142.0, 22.0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_values(thr: float, deg: float, lbl: String) -> void:
		var nt: float = clampf(thr, -1.0, 1.0)
		var nd: float = clampf(deg, -35.0, 35.0)
		if absf(nt - throttle_01) > 0.005 or absf(nd - steer_deg) > 0.25 or lbl != steer_label:
			throttle_01 = nt
			steer_deg = nd
			steer_label = lbl
			queue_redraw()

	func _draw() -> void:
		var sz: Vector2 = size
		if sz.x < 40.0 or sz.y < 14.0:
			return
		var font: Font = CockpitTheme.get_ui_font()
		if font == null:
			font = ThemeDB.fallback_font
		var gap: float = 6.0
		var half_w: float = (sz.x - gap) * 0.5

		# Left strip: Throttle (GAZ)
		var r_thr := Rect2(0.0, 1.0, half_w, sz.y - 2.0)
		draw_rect(r_thr, Color(0.022, 0.054, 0.094, 0.92), true)
		draw_rect(r_thr, Color(0.20, 0.42, 0.56, 0.65), false, 1.0)
		var bar_y: float = r_thr.end.y - 4.5
		var bar_h: float = 3.0
		var inner_x0: float = r_thr.position.x + 3.0
		var inner_w: float = maxf(6.0, r_thr.size.x - 6.0)
		draw_rect(Rect2(inner_x0, bar_y, inner_w, bar_h), Color(0.06, 0.14, 0.22, 0.90), true)
		if throttle_01 >= 0.0:
			var fw: float = inner_w * throttle_01
			draw_rect(Rect2(inner_x0, bar_y, fw, bar_h), CockpitTheme.OCEAN_EMERALD if throttle_01 > 0.75 else CockpitTheme.OCEAN_CYAN, true)
		else:
			var rw: float = inner_w * absf(throttle_01)
			draw_rect(Rect2(inner_x0 + inner_w - rw, bar_y, rw, bar_h), CockpitTheme.OCEAN_GOLD_BRIGHT, true)
		if font != null:
			var thr_txt: String = "GAZ %%%d" % int(roundf(throttle_01 * 100.0))
			draw_string(font, Vector2(r_thr.position.x + 4.0, r_thr.position.y + 11.0), thr_txt, HORIZONTAL_ALIGNMENT_LEFT, r_thr.size.x - 8.0, 8, CockpitTheme.OCEAN_TEXT)

		# Right strip: Rudder / Nozzle (DÜMEN / NOZUL)
		var r_str := Rect2(half_w + gap, 1.0, half_w, sz.y - 2.0)
		draw_rect(r_str, Color(0.022, 0.054, 0.094, 0.92), true)
		draw_rect(r_str, Color(0.20, 0.42, 0.56, 0.65), false, 1.0)
		var sx0: float = r_str.position.x + 3.0
		var sw: float = maxf(6.0, r_str.size.x - 6.0)
		var smid: float = sx0 + sw * 0.5
		draw_rect(Rect2(sx0, bar_y, sw, bar_h), Color(0.06, 0.14, 0.22, 0.90), true)
		var defl: float = clampf(steer_deg / 30.0, -1.0, 1.0)
		var dw: float = absf(defl) * (sw * 0.5)
		if defl >= 0.0:
			draw_rect(Rect2(smid, bar_y, dw, bar_h), CockpitTheme.OCEAN_GOLD_BRIGHT, true)
		else:
			draw_rect(Rect2(smid - dw, bar_y, dw, bar_h), CockpitTheme.OCEAN_CYAN, true)
		draw_line(Vector2(smid, bar_y - 1.0), Vector2(smid, bar_y + bar_h + 1.0), Color(0.85, 0.94, 1.0, 0.70), 1.0)
		if font != null:
			var deg_i: int = int(roundf(steer_deg))
			var str_txt: String = "%s %+d°" % [steer_label, deg_i]
			draw_string(font, Vector2(r_str.position.x + 4.0, r_str.position.y + 11.0), str_txt, HORIZONTAL_ALIGNMENT_LEFT, r_str.size.x - 8.0, 8, CockpitTheme.OCEAN_TEXT)


class _RainLensOverlay extends Control:
	var rain_intensity: float = 0.0
	var active_surface: bool = true
	var wind_slant_x: float = 0.0
	var _drops: Array[Dictionary] = []

	func _init() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false
		_init_droplets()

	func _init_droplets() -> void:
		_drops.clear()
		var rng := RandomNumberGenerator.new()
		rng.seed = 20260419
		for i in range(34):
			var nx: float = 0.0
			var ny: float = rng.randf_range(0.03, 0.94)
			var zone: int = i % 5
			if zone <= 1:
				nx = rng.randf_range(0.015, 0.21) # Left margin
			elif zone <= 3:
				nx = rng.randf_range(0.79, 0.985) # Right margin
			else:
				nx = rng.randf_range(0.24, 0.76) # Top rim only (above center view!)
				ny = rng.randf_range(0.02, 0.16)
			_drops.append({
				"nx": nx,
				"ny": ny,
				"zone": zone,
				"radius": rng.randf_range(2.2, 5.4),
				"speed": rng.randf_range(0.055, 0.165),
				"streak": rng.randf_range(14.0, 42.0),
				"alpha": rng.randf_range(0.55, 1.0),
				"phase": rng.randf_range(0.0, TAU),
			})

	func step_rain(dt: float, intensity: float, surface_mode: bool, wind_x: float = 0.0) -> void:
		rain_intensity = clampf(intensity, 0.0, 1.0)
		active_surface = surface_mode
		wind_slant_x = clampf(wind_x, -1.0, 1.0)
		var should_show: bool = active_surface and (rain_intensity > 0.15)
		visible = should_show
		if not should_show:
			return
		var rate: float = lerpf(0.65, 1.35, clampf((rain_intensity - 0.15) / 0.85, 0.0, 1.0))
		for d in _drops:
			var ny: float = float(d["ny"]) + float(d["speed"]) * rate * dt
			var zone: int = int(d["zone"])
			var max_ny: float = 0.20 if zone == 4 else 0.98
			if ny > max_ny:
				ny = 0.015 if zone == 4 else 0.02
			d["ny"] = ny
			d["phase"] = float(d["phase"]) + dt * 2.2
		queue_redraw()

	func _draw() -> void:
		if not visible or not active_surface or rain_intensity <= 0.15:
			return
		var eff: float = clampf((rain_intensity - 0.15) / 0.85, 0.0, 1.0)
		var sz: Vector2 = size
		if sz.x < 100.0 or sz.y < 100.0:
			return
		var active_cnt: int = clampi(int(roundf(lerpf(10.0, float(_drops.size()), eff))), 0, _drops.size())
		for i in range(active_cnt):
			var d: Dictionary = _drops[i]
			var px: float = float(d["nx"]) * sz.x + sin(float(d["phase"])) * 1.4
			var py: float = float(d["ny"]) * sz.y
			var r: float = float(d["radius"])
			var a: float = eff * float(d["alpha"])
			var st_len: float = float(d["streak"]) * (0.65 + 0.35 * eff)
			var slant_dx: float = wind_slant_x * 4.5
			# Translucent water trail streak above sliding droplet
			draw_line(
				Vector2(px - slant_dx, maxf(0.0, py - st_len)),
				Vector2(px, py - r * 0.4),
				Color(0.76, 0.90, 1.0, 0.14 * a),
				maxf(1.0, r * 0.36),
				true
			)
			# Soft refracted rim + lens droplet body
			draw_circle(Vector2(px, py), r + 0.8, Color(0.06, 0.16, 0.26, 0.16 * a))
			draw_circle(Vector2(px, py), r, Color(0.74, 0.89, 1.0, 0.17 * a))
			# Specular top-left glint
			draw_circle(Vector2(px - r * 0.30, py - r * 0.30), maxf(0.9, r * 0.32), Color(0.96, 0.99, 1.0, 0.38 * a))

# Surface vessel ArduRover mode button specification: [label, mode_id]
# Mode IDs match standard ArduRover / RoverController enum values (overridable via set_mode_buttons)
var _mode_specs: Array[Array] = [
	["MANUAL", 0],
	["STEER", 3],
	["HOLD", 4],
	["LOITER", 5],
	["RTL", 11],
]

var _ui_root: Control = null

# Top-Left Mission & Vessel Status Card
var _status_card: PanelContainer = null
var _lbl_vessel_name: Label = null
var _pill_state_panel: PanelContainer = null
var _lbl_state_pill: Label = null
var _lbl_mission_title: Label = null
var _lbl_completed_count: Label = null
var _lbl_mission_nav: Label = null
var _lbl_mission_obj: Label = null
var _mission_progress: ProgressBar = null
var _mission_fill_sb: StyleBoxFlat = null

# Top-Right Tactical Ocean Radar
var _radar_panel: PanelContainer = null
var _radar_canvas: Control = null
var _lbl_radar_caption: Label = null
var _btn_spawn_zone: Button = null
var _lbl_radar_autopilot_hint: Label = null
var _btn_cancel_route: Button = null
var _last_guided_screen_pt: Vector2 = Vector2.ZERO
var _has_guided_screen_pt: bool = false

# Bottom-Right Live Scrolling Echosounder / Bathymetry SONAR Panel (Paket B3)
var _sonar_panel: PanelContainer = null
var _sonar_view: _SonarProfileView = null
var _lbl_sonar_depth: Label = null
var _sonar_warn_panel: PanelContainer = null
var _lbl_sonar_warn: Label = null
var _sonar_warn_active: bool = false
var _last_echo_sample_time: float = -999.0
var _last_vessel_speed_mps: float = 0.0

# Top-Center Harbor Service Status Badge (Paket C)
var _harbor_badge_center: CenterContainer = null
var _harbor_badge_panel: PanelContainer = null
var _lbl_harbor_badge: Label = null
var _harbor_service_active: bool = false

# Storm Raindrop Lens Overlay (Paket C — lowest z-index, MOUSE_FILTER_IGNORE)
var _rain_overlay: _RainLensOverlay = null

# Bottom-Left Surface Marine Instruments Card (Surface Focus Only)
var _marine_card: PanelContainer = null
var _lbl_marine_hdr: Label = null
var _lbl_marine_bat: Label = null
var _lbl_speed_kn: Label = null
var _lbl_speed_ms: Label = null
var _lbl_heading: Label = null
var _lbl_depth_keel: Label = null
var _lbl_draft_cm: Label = null
var _lbl_wind_ind: Label = null
var _throttle_rudder_bar: _ThrottleRudderBar = null
var _dvl_badge_panel: PanelContainer = null
var _lbl_dvl_badge: Label = null
var _lbl_mast_cam: Label = null
var _mode_btns: Dictionary = {} # mode_id -> Button

# Bottom-Center Tandem Control Dock
var _dock_center: CenterContainer = null
var _dock_panel: PanelContainer = null
var _stowed_row: HBoxContainer = null
var _active_row: HBoxContainer = null
var _btn_deploy: Button = null
var _btn_kemi_cam: Button = null
var _btn_kemi_lights: Button = null
var _btn_menu: Button = null

var _tether_meter_box: PanelContainer = null
var _lbl_tether_meter: Label = null
var _tether_bar: ProgressBar = null
var _tether_fill_sb: StyleBoxFlat = null
var _btn_toggle_focus: Button = null
var _btn_support_mode: Button = null
var _btn_active_kemi_cam: Button = null
var _btn_recover: Button = null

# Toast notification banner
var _toast_center: CenterContainer = null
var _toast_panel: PanelContainer = null
var _lbl_toast: Label = null
var _toast_timer: float = 0.0

# Cached live telemetry state for radar drawing & animations
var _last_tandem_state: Dictionary = {}
var _last_radar_zones: Array[Dictionary] = []
var _last_radar_landmarks: Array[Dictionary] = []
var _last_weather_state: Dictionary = {}
var _last_slalom_info: Dictionary = {}
var _last_active_zone: Dictionary = {}
var _radar_blip_hits: Array[Dictionary] = []
var _sim_time: float = 0.0
var _last_dock_rov_mode: bool = false
var _last_is_dragging: bool = false
var _wx_bar_panel: PanelContainer = null
var _btn_weather_cycle: Button = null
var _btn_time_cycle: Button = null
var _slalom_card: PanelContainer = null
var _lbl_slalom_title: Label = null
var _lbl_slalom_split: Label = null
var _lbl_slalom_time: Label = null
var _lbl_slalom_penalty: Label = null
var _btn_dvl_tog: Button = null
var _btn_sonar_tog: Button = null


func _ready() -> void:
	layer = 18
	_build_hud()


func _process(delta: float) -> void:
	if not visible:
		return
	_sim_time += delta
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _toast_panel != null:
			_toast_panel.visible = (_toast_timer > 0.0)
			if _toast_timer < 0.65:
				_toast_panel.modulate.a = clampf(_toast_timer / 0.65, 0.0, 1.0)
			else:
				_toast_panel.modulate.a = 1.0
	if _radar_canvas != null and _radar_panel != null and _radar_panel.visible:
		_radar_canvas.queue_redraw()
	if _sonar_warn_active and _sonar_warn_panel != null and _sonar_warn_panel.visible:
		var wp: float = 0.5 + 0.5 * sin(_sim_time * 8.5)
		var w_col: Color = CockpitTheme.AMBER_WARN.lerp(CockpitTheme.RED_BRIGHT, wp)
		var w_bg: Color = Color(0.30, 0.12, 0.06, 0.94).lerp(Color(0.42, 0.10, 0.10, 0.96), wp)
		_sonar_warn_panel.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(w_bg, w_col, 1, 3, 2))
		if _lbl_sonar_warn != null:
			_lbl_sonar_warn.add_theme_color_override("font_color", Color(1.0, 0.94, 0.76).lerp(Color(1.0, 0.80, 0.80), wp))
	if _harbor_service_active and _harbor_badge_panel != null and _harbor_badge_panel.visible:
		var hp: float = 0.5 + 0.5 * sin(_sim_time * 4.5)
		var h_brd: Color = CockpitTheme.OCEAN_EMERALD.lerp(CockpitTheme.OCEAN_CYAN, hp)
		var h_bg: Color = Color(0.05, 0.22, 0.20, 0.92).lerp(Color(0.06, 0.28, 0.30, 0.96), hp)
		_harbor_badge_panel.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(h_bg, h_brd, 1, 6, 5))
	if _rain_overlay != null:
		var rain_v: float = float(_last_weather_state.get("rain_01", _last_weather_state.get("rain_intensity", _last_tandem_state.get("rain_intensity", 0.0))))
		var is_rov_f: bool = (int(_last_tandem_state.get("control_focus", 0)) == 1)
		var wvec_r: Vector3 = _get_vec3(_last_weather_state, "wind_vec", _get_vec3(_last_tandem_state, "wind_world", Vector3.ZERO))
		_rain_overlay.step_rain(delta, rain_v, not is_rov_f, clampf(wvec_r.x / 14.0, -1.0, 1.0))
	if _last_is_dragging and _tether_meter_box != null and _tether_meter_box.visible:
		var pulse: float = 0.5 + 0.5 * sin(_sim_time * 9.0)
		if _lbl_tether_meter != null:
			_lbl_tether_meter.add_theme_color_override("font_color", CockpitTheme.OCEAN_GOLD_BRIGHT.lerp(Color(1.0, 0.96, 0.78, 1.0), pulse))


func set_active(active: bool) -> void:
	visible = active


func set_mode_buttons(specs: Array[Array]) -> void:
	## Optional helper if caller wants custom ArduRover mode IDs/labels.
	if specs.is_empty():
		return
	_mode_specs = specs
	if _marine_card != null:
		_rebuild_mode_buttons()


func show_toast(msg: String, duration_s: float = 3.8) -> void:
	if msg.is_empty():
		return
	if _lbl_toast != null:
		_lbl_toast.text = msg
	if _toast_panel != null:
		_toast_panel.visible = true
		_toast_panel.modulate.a = 1.0
	_toast_timer = maxf(0.8, duration_s)


func _build_hud() -> void:
	_ui_root = Control.new()
	_ui_root.name = "USVTandemRoot"
	_ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.theme = CockpitTheme.get_theme()
	add_child(_ui_root)

	_rain_overlay = _RainLensOverlay.new()
	_rain_overlay.name = "StormRainLensOverlay"
	_ui_root.add_child(_rain_overlay)

	_build_status_card()
	_build_radar_card()
	_build_weather_and_slalom_cards()
	_build_harbor_service_badge()
	_build_marine_instruments_card()
	_build_echosounder_card()
	_build_control_dock()
	_build_toast_banner()

	CockpitTheme.disable_focus_tree(self)


func _build_status_card() -> void:
	_status_card = PanelContainer.new()
	_status_card.name = "TandemStatusCard"
	_status_card.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_status_card.offset_left = 14.0
	_status_card.offset_top = 52.0
	_status_card.offset_right = 304.0
	_status_card.offset_bottom = 186.0
	_status_card.custom_minimum_size = Vector2(290.0, 132.0)
	CockpitTheme.style_ocean_glass(_status_card, "ice", 8)
	CockpitTheme.attach_corner_frame(_status_card, Color(0.34, 0.84, 0.97, 0.72), 10.0, 1.5)
	_ui_root.add_child(_status_card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	_status_card.add_child(vb)

	# Row 1: Vessel Name + Tandem State Pill
	var top_r := HBoxContainer.new()
	top_r.add_theme_constant_override("separation", 6)
	vb.add_child(top_r)

	_lbl_vessel_name = Label.new()
	_lbl_vessel_name.text = "Su Üstü Ana Tekne"
	_lbl_vessel_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_vessel_name.clip_text = true
	_lbl_vessel_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_lbl_vessel_name.add_theme_font_size_override("font_size", 12)
	_lbl_vessel_name.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT)
	top_r.add_child(_lbl_vessel_name)

	_pill_state_panel = PanelContainer.new()
	_pill_state_panel.add_theme_stylebox_override(
		"panel",
		CockpitTheme.make_panel_style(Color(0.08, 0.24, 0.34, 0.92), CockpitTheme.OCEAN_CYAN, 1, 4, 3)
	)
	top_r.add_child(_pill_state_panel)

	_lbl_state_pill = Label.new()
	_lbl_state_pill.text = "GÜVERTEDE SEYİR"
	_lbl_state_pill.add_theme_font_size_override("font_size", 9)
	_lbl_state_pill.add_theme_color_override("font_color", CockpitTheme.OCEAN_CYAN)
	_pill_state_panel.add_child(_lbl_state_pill)

	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0, 1)
	sep.color = Color(0.28, 0.62, 0.80, 0.45)
	vb.add_child(sep)

	# Row 2: Mission Site Title + Completed Count
	var m_row := HBoxContainer.new()
	m_row.add_theme_constant_override("separation", 6)
	vb.add_child(m_row)

	_lbl_mission_title = Label.new()
	_lbl_mission_title.text = "Açık Deniz Keşif Bölgesi"
	_lbl_mission_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_mission_title.clip_text = true
	_lbl_mission_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_lbl_mission_title.add_theme_font_size_override("font_size", 11)
	_lbl_mission_title.add_theme_color_override("font_color", CockpitTheme.OCEAN_GOLD_BRIGHT)
	m_row.add_child(_lbl_mission_title)

	_lbl_completed_count = Label.new()
	_lbl_completed_count.text = "Tamamlanan: 0"
	_lbl_completed_count.add_theme_font_size_override("font_size", 10)
	_lbl_completed_count.add_theme_color_override("font_color", CockpitTheme.OCEAN_EMERALD)
	m_row.add_child(_lbl_completed_count)

	# Row 3: Distance, Bearing, Seabed Depth
	_lbl_mission_nav = Label.new()
	_lbl_mission_nav.text = "Mesafe: -- m  •  Kerteriz: ---°  •  Taban: -- m"
	_lbl_mission_nav.clip_text = true
	_lbl_mission_nav.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_lbl_mission_nav.add_theme_font_size_override("font_size", 10)
	_lbl_mission_nav.add_theme_color_override("font_color", CockpitTheme.OCEAN_CYAN)
	vb.add_child(_lbl_mission_nav)

	# Row 4: Live Objective
	_lbl_mission_obj = Label.new()
	_lbl_mission_obj.text = "Radardan hedef bölge seçin veya yaklaşarak ROV'u indirin."
	_lbl_mission_obj.clip_text = true
	_lbl_mission_obj.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_lbl_mission_obj.add_theme_font_size_override("font_size", 10)
	_lbl_mission_obj.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT_DIM)
	vb.add_child(_lbl_mission_obj)

	# Row 5: Progress Bar
	_mission_progress = ProgressBar.new()
	_mission_progress.min_value = 0.0
	_mission_progress.max_value = 100.0
	_mission_progress.value = 0.0
	_mission_progress.show_percentage = false
	_mission_progress.custom_minimum_size = Vector2(0, 7)
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.025, 0.060, 0.105, 0.92)
	bg_sb.border_color = Color(0.20, 0.42, 0.56, 0.72)
	bg_sb.set_border_width_all(1)
	bg_sb.set_corner_radius_all(3)
	_mission_fill_sb = StyleBoxFlat.new()
	_mission_fill_sb.bg_color = CockpitTheme.OCEAN_CYAN
	_mission_fill_sb.set_corner_radius_all(3)
	_mission_progress.add_theme_stylebox_override("background", bg_sb)
	_mission_progress.add_theme_stylebox_override("fill", _mission_fill_sb)
	vb.add_child(_mission_progress)


func _build_radar_card() -> void:
	_radar_panel = PanelContainer.new()
	_radar_panel.name = "TacticalOceanRadar"
	_radar_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_radar_panel.offset_left = -230.0
	_radar_panel.offset_top = 52.0
	_radar_panel.offset_right = -14.0
	_radar_panel.offset_bottom = 310.0
	_radar_panel.custom_minimum_size = Vector2(216.0, 258.0)
	CockpitTheme.style_ocean_glass(_radar_panel, "deep", 7)
	CockpitTheme.attach_corner_frame(_radar_panel, Color(0.34, 0.84, 0.97, 0.72), 10.0, 1.5)
	_ui_root.add_child(_radar_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	_radar_panel.add_child(vb)

	_radar_canvas = Control.new()
	_radar_canvas.name = "RadarCanvas"
	_radar_canvas.custom_minimum_size = Vector2(200.0, 194.0)
	_radar_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_radar_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_radar_canvas.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_radar_canvas.draw.connect(_draw_tactical_radar)
	_radar_canvas.gui_input.connect(_on_radar_gui_input)
	vb.add_child(_radar_canvas)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 4)
	vb.add_child(foot)

	_lbl_radar_caption = Label.new()
	_lbl_radar_caption.text = "RADAR (650m) • Hedef"
	_lbl_radar_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_radar_caption.clip_text = true
	_lbl_radar_caption.add_theme_font_size_override("font_size", 9)
	_lbl_radar_caption.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT_DIM)
	foot.add_child(_lbl_radar_caption)

	_btn_spawn_zone = Button.new()
	_btn_spawn_zone.text = "↻ Yeni Nokta"
	_btn_spawn_zone.add_theme_font_size_override("font_size", 9)
	CockpitTheme.style_ocean_button(_btn_spawn_zone, "ghost")
	_btn_spawn_zone.pressed.connect(func(): spawn_new_zone_requested.emit())
	foot.add_child(_btn_spawn_zone)

	# Paket B4: Radar Autopilot Hint & Route Cancel Pill
	var ap_row := HBoxContainer.new()
	ap_row.add_theme_constant_override("separation", 4)
	vb.add_child(ap_row)

	_lbl_radar_autopilot_hint = Label.new()
	_lbl_radar_autopilot_hint.text = "Sağ Tık: Otopilot Rota"
	_lbl_radar_autopilot_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_radar_autopilot_hint.clip_text = true
	_lbl_radar_autopilot_hint.add_theme_font_size_override("font_size", 8)
	_lbl_radar_autopilot_hint.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT_DIM)
	ap_row.add_child(_lbl_radar_autopilot_hint)

	_btn_cancel_route = Button.new()
	_btn_cancel_route.text = "✕ ROTA"
	_btn_cancel_route.visible = false
	_btn_cancel_route.add_theme_font_size_override("font_size", 8)
	CockpitTheme.style_ocean_button(_btn_cancel_route, "danger")
	_btn_cancel_route.pressed.connect(func(): radar_waypoint_cancel_requested.emit())
	ap_row.add_child(_btn_cancel_route)


func _build_weather_and_slalom_cards() -> void:
	# Compact live Weather & Time Bar right below Tactical Radar (top-right)
	_wx_bar_panel = PanelContainer.new()
	_wx_bar_panel.name = "WeatherTimeBar"
	_wx_bar_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_wx_bar_panel.offset_left = -230.0
	_wx_bar_panel.offset_top = 316.0
	_wx_bar_panel.offset_right = -14.0
	_wx_bar_panel.offset_bottom = 352.0
	CockpitTheme.style_ocean_glass(_wx_bar_panel, "deep", 5)
	_ui_root.add_child(_wx_bar_panel)

	var wxh := HBoxContainer.new()
	wxh.add_theme_constant_override("separation", 4)
	_wx_bar_panel.add_child(wxh)

	_btn_weather_cycle = Button.new()
	_btn_weather_cycle.text = "☀ Güneşli [F7]"
	_btn_weather_cycle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_weather_cycle.add_theme_font_size_override("font_size", 9)
	CockpitTheme.style_ocean_button(_btn_weather_cycle, "ghost")
	_btn_weather_cycle.pressed.connect(func(): weather_cycle_requested.emit())
	wxh.add_child(_btn_weather_cycle)

	_btn_time_cycle = Button.new()
	_btn_time_cycle.text = "10:48 [T]"
	_btn_time_cycle.custom_minimum_size = Vector2(74.0, 0.0)
	_btn_time_cycle.add_theme_font_size_override("font_size", 9)
	CockpitTheme.style_ocean_button(_btn_time_cycle, "ghost")
	_btn_time_cycle.pressed.connect(func(): time_cycle_requested.emit())
	wxh.add_child(_btn_time_cycle)

	# Buoy Slalom Race Timer Card (shows cleanly below Top-Left mission card!)
	_slalom_card = PanelContainer.new()
	_slalom_card.name = "SlalomTimerCard"
	_slalom_card.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_slalom_card.offset_left = 14.0
	_slalom_card.offset_top = 192.0
	_slalom_card.offset_right = 304.0
	_slalom_card.offset_bottom = 266.0
	_slalom_card.visible = false
	CockpitTheme.style_ocean_glass(_slalom_card, "gold", 6)
	CockpitTheme.attach_corner_frame(_slalom_card, CockpitTheme.OCEAN_GOLD_BRIGHT, 8.0, 1.4)
	_ui_root.add_child(_slalom_card)

	var svb := VBoxContainer.new()
	svb.add_theme_constant_override("separation", 2)
	_slalom_card.add_child(svb)

	var shdr := HBoxContainer.new()
	shdr.add_theme_constant_override("separation", 6)
	svb.add_child(shdr)

	_lbl_slalom_title = Label.new()
	_lbl_slalom_title.text = "🏁 DUBA PİSTİ  •  Kapı 1/8"
	_lbl_slalom_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_slalom_title.clip_text = true
	_lbl_slalom_title.add_theme_font_size_override("font_size", 10)
	_lbl_slalom_title.add_theme_color_override("font_color", CockpitTheme.OCEAN_GOLD_BRIGHT)
	shdr.add_child(_lbl_slalom_title)

	_lbl_slalom_split = Label.new()
	_lbl_slalom_split.text = ""
	_lbl_slalom_split.visible = false
	_lbl_slalom_split.add_theme_font_size_override("font_size", 10)
	_lbl_slalom_split.add_theme_color_override("font_color", CockpitTheme.OCEAN_EMERALD)
	shdr.add_child(_lbl_slalom_split)

	_lbl_slalom_time = Label.new()
	_lbl_slalom_time.text = "Süre: 0.0 sn  •  En İyi: --"
	_lbl_slalom_time.clip_text = true
	_lbl_slalom_time.add_theme_font_size_override("font_size", 10)
	_lbl_slalom_time.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT)
	svb.add_child(_lbl_slalom_time)

	_lbl_slalom_penalty = Label.new()
	_lbl_slalom_penalty.text = ""
	_lbl_slalom_penalty.visible = false
	_lbl_slalom_penalty.clip_text = true
	_lbl_slalom_penalty.add_theme_font_size_override("font_size", 9)
	_lbl_slalom_penalty.add_theme_color_override("font_color", Color(1.0, 0.56, 0.36, 1.0))
	svb.add_child(_lbl_slalom_penalty)


func _build_harbor_service_badge() -> void:
	_harbor_badge_center = CenterContainer.new()
	_harbor_badge_center.name = "HarborServiceBadgeCenter"
	_harbor_badge_center.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_harbor_badge_center.offset_left = 316.0
	_harbor_badge_center.offset_right = -242.0
	_harbor_badge_center.offset_top = 52.0
	_harbor_badge_center.offset_bottom = 82.0
	_harbor_badge_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_harbor_badge_center)

	_harbor_badge_panel = PanelContainer.new()
	_harbor_badge_panel.name = "HarborServiceBadgePanel"
	_harbor_badge_panel.visible = false
	_harbor_badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_harbor_badge_panel.add_theme_stylebox_override(
		"panel",
		CockpitTheme.make_panel_style(Color(0.05, 0.24, 0.22, 0.94), CockpitTheme.OCEAN_EMERALD, 1, 6, 5)
	)
	_harbor_badge_center.add_child(_harbor_badge_panel)

	_lbl_harbor_badge = Label.new()
	_lbl_harbor_badge.text = "⚓ LİMAN SERVİSİ — ŞARJ & BAKIM AKTİF"
	_lbl_harbor_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_harbor_badge.add_theme_font_size_override("font_size", 10)
	_lbl_harbor_badge.add_theme_color_override("font_color", Color(0.76, 1.0, 0.92, 1.0))
	_harbor_badge_panel.add_child(_lbl_harbor_badge)


func _build_echosounder_card() -> void:
	_sonar_panel = PanelContainer.new()
	_sonar_panel.name = "LiveEchosounderPanel"
	_sonar_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_sonar_panel.offset_left = -288.0
	_sonar_panel.offset_top = -200.0
	_sonar_panel.offset_right = -14.0
	_sonar_panel.offset_bottom = -62.0
	_sonar_panel.custom_minimum_size = Vector2(274.0, 138.0)
	CockpitTheme.style_ocean_glass(_sonar_panel, "deep", 7)
	CockpitTheme.attach_corner_frame(_sonar_panel, Color(0.34, 0.84, 0.97, 0.72), 9.0, 1.4)
	_ui_root.add_child(_sonar_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	_sonar_panel.add_child(vb)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	vb.add_child(hdr)

	var lbl_s_title := Label.new()
	lbl_s_title.text = "SONAR"
	lbl_s_title.add_theme_font_size_override("font_size", 9)
	lbl_s_title.add_theme_color_override("font_color", CockpitTheme.OCEAN_CYAN)
	hdr.add_child(lbl_s_title)

	_sonar_warn_panel = PanelContainer.new()
	_sonar_warn_panel.visible = false
	_sonar_warn_panel.add_theme_stylebox_override(
		"panel",
		CockpitTheme.make_panel_style(Color(0.34, 0.12, 0.06, 0.94), CockpitTheme.AMBER_WARN, 1, 3, 2)
	)
	hdr.add_child(_sonar_warn_panel)

	_lbl_sonar_warn = Label.new()
	_lbl_sonar_warn.text = "⚠ SIĞ SU / ENGEL"
	_lbl_sonar_warn.add_theme_font_size_override("font_size", 8)
	_lbl_sonar_warn.add_theme_color_override("font_color", Color(1.0, 0.92, 0.74, 1.0))
	_sonar_warn_panel.add_child(_lbl_sonar_warn)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(sp)

	_lbl_sonar_depth = Label.new()
	_lbl_sonar_depth.text = "DERİNLİK: --.- m"
	_lbl_sonar_depth.add_theme_font_size_override("font_size", 9)
	_lbl_sonar_depth.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT)
	hdr.add_child(_lbl_sonar_depth)

	_sonar_view = _SonarProfileView.new()
	_sonar_view.name = "SonarProfileCanvas"
	_sonar_view.custom_minimum_size = Vector2(260.0, 104.0)
	_sonar_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sonar_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(_sonar_view)


func _build_marine_instruments_card() -> void:
	_marine_card = PanelContainer.new()
	_marine_card.name = "SurfaceMarineInstruments"
	_marine_card.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_marine_card.offset_left = 14.0
	_marine_card.offset_top = -224.0
	_marine_card.offset_right = 358.0
	_marine_card.offset_bottom = -62.0
	_marine_card.custom_minimum_size = Vector2(344.0, 162.0)
	CockpitTheme.style_ocean_glass(_marine_card, "ice", 8)
	CockpitTheme.attach_corner_frame(_marine_card, Color(0.98, 0.78, 0.38, 0.72), 10.0, 1.5)
	_ui_root.add_child(_marine_card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	_marine_card.add_child(vb)

	# Header Row
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	vb.add_child(hdr)

	_lbl_marine_hdr = Label.new()
	_lbl_marine_hdr.text = "DENİZCİLİK ENSTRÜMANLARI"
	_lbl_marine_hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_marine_hdr.add_theme_font_size_override("font_size", 10)
	_lbl_marine_hdr.add_theme_color_override("font_color", CockpitTheme.OCEAN_CYAN)
	hdr.add_child(_lbl_marine_hdr)

	_lbl_marine_bat = Label.new()
	_lbl_marine_bat.text = "BAT %100 • 22.2V"
	_lbl_marine_bat.add_theme_font_size_override("font_size", 10)
	_lbl_marine_bat.add_theme_color_override("font_color", CockpitTheme.OCEAN_EMERALD)
	hdr.add_child(_lbl_marine_bat)

	# Metrics Grid (4 compact marine readout cells)
	var metrics := HBoxContainer.new()
	metrics.add_theme_constant_override("separation", 6)
	vb.add_child(metrics)

	var c_spd := _make_metric_cell("HIZ", "0.0 kn", "0.00 m/s", CockpitTheme.OCEAN_GOLD_BRIGHT)
	_lbl_speed_kn = c_spd["val"] as Label
	_lbl_speed_ms = c_spd["sub"] as Label
	metrics.add_child(c_spd["panel"] as Control)

	var c_hdg := _make_metric_cell("PRUVA", "000°", "PUSULA", CockpitTheme.OCEAN_CYAN)
	_lbl_heading = c_hdg["val"] as Label
	metrics.add_child(c_hdg["panel"] as Control)

	var c_dep := _make_metric_cell("DERİNLİK", "-- m", "OMURGA ALTI", CockpitTheme.OCEAN_EMERALD)
	_lbl_depth_keel = c_dep["val"] as Label
	metrics.add_child(c_dep["panel"] as Control)

	var c_drf := _make_metric_cell("DRAFT", "-- cm", "SU HATTI", CockpitTheme.OCEAN_TEXT)
	_lbl_draft_cm = c_drf["val"] as Label
	metrics.add_child(c_drf["panel"] as Control)

	# Paket C: Compact Wind + Throttle/Rudder Bar + DVL Lock Badge Row
	var inst_row := HBoxContainer.new()
	inst_row.add_theme_constant_override("separation", 5)
	vb.add_child(inst_row)

	_lbl_wind_ind = Label.new()
	_lbl_wind_ind.text = "↑ Rüzgar 2.4 m/s"
	_lbl_wind_ind.custom_minimum_size = Vector2(98.0, 0.0)
	_lbl_wind_ind.add_theme_font_size_override("font_size", 9)
	_lbl_wind_ind.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT_DIM)
	inst_row.add_child(_lbl_wind_ind)

	_throttle_rudder_bar = _ThrottleRudderBar.new()
	_throttle_rudder_bar.name = "ThrottleRudderBar"
	inst_row.add_child(_throttle_rudder_bar)

	_dvl_badge_panel = PanelContainer.new()
	_dvl_badge_panel.add_theme_stylebox_override(
		"panel",
		CockpitTheme.make_panel_style(Color(0.05, 0.18, 0.28, 0.92), CockpitTheme.OCEAN_CYAN, 1, 4, 3)
	)
	inst_row.add_child(_dvl_badge_panel)

	_lbl_dvl_badge = Label.new()
	_lbl_dvl_badge.text = "DVL HAZIR"
	_lbl_dvl_badge.add_theme_font_size_override("font_size", 8)
	_lbl_dvl_badge.add_theme_color_override("font_color", CockpitTheme.OCEAN_CYAN)
	_dvl_badge_panel.add_child(_lbl_dvl_badge)

	# ArduRover Mode Buttons Row
	var mode_row := HBoxContainer.new()
	mode_row.name = "ModeButtonsRow"
	mode_row.add_theme_constant_override("separation", 4)
	vb.add_child(mode_row)
	_populate_mode_buttons(mode_row)

	# Mast Camera Pan/Tilt Readout
	_lbl_mast_cam = Label.new()
	_lbl_mast_cam.text = "Direk Kamera: Pan +0° | Tilt -8°  •  Görüş: Dış Takip"
	_lbl_mast_cam.clip_text = true
	_lbl_mast_cam.add_theme_font_size_override("font_size", 10)
	_lbl_mast_cam.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT_DIM)
	vb.add_child(_lbl_mast_cam)


func _make_metric_cell(title_txt: String, val_txt: String, sub_txt: String, val_col: Color) -> Dictionary:
	var pc := PanelContainer.new()
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc.add_theme_stylebox_override(
		"panel",
		CockpitTheme.make_panel_style(Color(0.026, 0.058, 0.100, 0.90), Color(0.20, 0.40, 0.54, 0.65), 1, 4, 4)
	)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	pc.add_child(v)

	var lt := Label.new()
	lt.text = title_txt
	lt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lt.add_theme_font_size_override("font_size", 8)
	lt.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT_DIM)
	v.add_child(lt)

	var lv := Label.new()
	lv.text = val_txt
	lv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lv.add_theme_font_size_override("font_size", 13)
	lv.add_theme_color_override("font_color", val_col)
	v.add_child(lv)

	var ls := Label.new()
	ls.text = sub_txt
	ls.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ls.add_theme_font_size_override("font_size", 8)
	ls.add_theme_color_override("font_color", CockpitTheme.TEXT_MUTED)
	v.add_child(ls)

	return {"panel": pc, "val": lv, "sub": ls}


func _rebuild_mode_buttons() -> void:
	if _marine_card == null:
		return
	var row := _marine_card.find_child("ModeButtonsRow", true, false) as HBoxContainer
	if row == null:
		return
	for ch in row.get_children():
		ch.queue_free()
	_populate_mode_buttons(row)
	CockpitTheme.disable_focus_tree(row)


func _populate_mode_buttons(mode_row: HBoxContainer) -> void:
	_mode_btns.clear()
	for spec in _mode_specs:
		var lbl_m: String = str(spec[0])
		var mid: int = int(spec[1])
		var mb := Button.new()
		mb.text = lbl_m
		mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mb.add_theme_font_size_override("font_size", 9)
		CockpitTheme.style_ocean_button(mb, "tab_idle")
		var cap_id: int = mid
		mb.pressed.connect(func(): kemi_mode_selected.emit(cap_id))
		mode_row.add_child(mb)
		_mode_btns[mid] = mb


func _build_control_dock() -> void:
	_dock_center = CenterContainer.new()
	_dock_center.name = "TandemDockCenter"
	_dock_center.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_dock_center.offset_left = 10.0
	_dock_center.offset_right = -10.0
	_dock_center.offset_top = -52.0
	_dock_center.offset_bottom = -8.0
	_dock_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_dock_center)

	_dock_panel = PanelContainer.new()
	_dock_panel.name = "TandemDockPanel"
	CockpitTheme.style_ocean_glass(_dock_panel, "gold", 6)
	CockpitTheme.attach_corner_frame(_dock_panel, Color(0.98, 0.78, 0.38, 0.76), 9.0, 1.4)
	_dock_center.add_child(_dock_panel)

	var dock_wrap := HBoxContainer.new()
	dock_wrap.add_theme_constant_override("separation", 6)
	_dock_panel.add_child(dock_wrap)

	# Mode A: STOWED_TRANSIT / DEPLOYING / RECOVERING controls
	_stowed_row = HBoxContainer.new()
	_stowed_row.add_theme_constant_override("separation", 6)
	dock_wrap.add_child(_stowed_row)

	_btn_deploy = Button.new()
	_btn_deploy.text = "▼ [F] ROV'U DENİZE İNDİR"
	_btn_deploy.add_theme_font_size_override("font_size", 11)
	CockpitTheme.style_ocean_button(_btn_deploy, "gold")
	_btn_deploy.pressed.connect(func(): deploy_rov_requested.emit())
	_stowed_row.add_child(_btn_deploy)

	_btn_kemi_cam = Button.new()
	_btn_kemi_cam.text = "📷 [V] Dış Takip"
	_btn_kemi_cam.custom_minimum_size = Vector2(124.0, 0.0)
	_btn_kemi_cam.add_theme_font_size_override("font_size", 11)
	CockpitTheme.style_ocean_button(_btn_kemi_cam, "ghost")
	_btn_kemi_cam.pressed.connect(func(): cycle_kemi_cam_requested.emit())
	_stowed_row.add_child(_btn_kemi_cam)

	_btn_kemi_lights = Button.new()
	_btn_kemi_lights.text = "☀ [L] LED"
	_btn_kemi_lights.add_theme_font_size_override("font_size", 10)
	CockpitTheme.style_ocean_button(_btn_kemi_lights, "ghost")
	_btn_kemi_lights.pressed.connect(func(): toggle_kemi_lights_requested.emit())
	_stowed_row.add_child(_btn_kemi_lights)

	_btn_dvl_tog = Button.new()
	_btn_dvl_tog.text = "DVL"
	_btn_dvl_tog.tooltip_text = "DVL Dalga/Akıntı Dengeleme"
	_btn_dvl_tog.add_theme_font_size_override("font_size", 10)
	CockpitTheme.style_ocean_button(_btn_dvl_tog, "tab_active")
	_btn_dvl_tog.pressed.connect(func(): toggle_dvl_requested.emit())
	_stowed_row.add_child(_btn_dvl_tog)

	_btn_sonar_tog = Button.new()
	_btn_sonar_tog.text = "SONAR"
	_btn_sonar_tog.tooltip_text = "Ping360 / Alt-Su Sonarı (Sis & Gece)"
	_btn_sonar_tog.add_theme_font_size_override("font_size", 10)
	CockpitTheme.style_ocean_button(_btn_sonar_tog, "tab_active")
	_btn_sonar_tog.pressed.connect(func(): toggle_sonar_requested.emit())
	_stowed_row.add_child(_btn_sonar_tog)

	_btn_menu = Button.new()
	_btn_menu.text = "☰ [Esc] Menü"
	_btn_menu.add_theme_font_size_override("font_size", 11)
	CockpitTheme.style_ocean_button(_btn_menu, "danger")
	_btn_menu.pressed.connect(func(): open_menu_requested.emit())
	_stowed_row.add_child(_btn_menu)

	# Mode B: ROV_ACTIVE_TANDEM controls (with live Tether Distance & Drag Meter!)
	_active_row = HBoxContainer.new()
	_active_row.add_theme_constant_override("separation", 6)
	_active_row.visible = false
	dock_wrap.add_child(_active_row)

	_tether_meter_box = PanelContainer.new()
	_tether_meter_box.custom_minimum_size = Vector2(182.0, 30.0)
	_tether_meter_box.add_theme_stylebox_override(
		"panel",
		CockpitTheme.make_panel_style(Color(0.025, 0.062, 0.108, 0.94), CockpitTheme.OCEAN_BORDER, 1, 5, 4)
	)
	_active_row.add_child(_tether_meter_box)

	var tm_v := VBoxContainer.new()
	tm_v.add_theme_constant_override("separation", 2)
	_tether_meter_box.add_child(tm_v)

	_lbl_tether_meter = Label.new()
	_lbl_tether_meter.text = "Kablo: 0.0 / 50.0 m"
	_lbl_tether_meter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_tether_meter.add_theme_font_size_override("font_size", 11)
	_lbl_tether_meter.add_theme_color_override("font_color", Color(0.86, 0.96, 1.0))
	tm_v.add_child(_lbl_tether_meter)

	_tether_bar = ProgressBar.new()
	_tether_bar.min_value = 0.0
	_tether_bar.max_value = 100.0
	_tether_bar.value = 0.0
	_tether_bar.show_percentage = false
	_tether_bar.custom_minimum_size = Vector2(168.0, 5.0)
	var t_bg := StyleBoxFlat.new()
	t_bg.bg_color = Color(0.02, 0.05, 0.09, 0.94)
	t_bg.set_corner_radius_all(2)
	_tether_fill_sb = StyleBoxFlat.new()
	_tether_fill_sb.bg_color = CockpitTheme.OCEAN_CYAN
	_tether_fill_sb.set_corner_radius_all(2)
	_tether_bar.add_theme_stylebox_override("background", t_bg)
	_tether_bar.add_theme_stylebox_override("fill", _tether_fill_sb)
	tm_v.add_child(_tether_bar)

	_btn_toggle_focus = Button.new()
	_btn_toggle_focus.text = "⇄ [B] Su Üstü ↔ ROV"
	_btn_toggle_focus.add_theme_font_size_override("font_size", 11)
	CockpitTheme.style_ocean_button(_btn_toggle_focus, "emerald")
	_btn_toggle_focus.pressed.connect(func(): toggle_focus_requested.emit())
	_active_row.add_child(_btn_toggle_focus)

	_btn_support_mode = Button.new()
	_btn_support_mode.text = "⚓ [U] Destek: Serbest"
	_btn_support_mode.tooltip_text = "Destek Modu: Serbest / LOITER / USBL Takip"
	_btn_support_mode.add_theme_font_size_override("font_size", 11)
	CockpitTheme.style_ocean_button(_btn_support_mode, "ghost")
	_btn_support_mode.pressed.connect(func(): cycle_support_mode_requested.emit())
	_active_row.add_child(_btn_support_mode)

	_btn_active_kemi_cam = Button.new()
	_btn_active_kemi_cam.text = "📷 [V] Dış Takip"
	_btn_active_kemi_cam.visible = false
	_btn_active_kemi_cam.add_theme_font_size_override("font_size", 10)
	CockpitTheme.style_ocean_button(_btn_active_kemi_cam, "ghost")
	_btn_active_kemi_cam.pressed.connect(func(): cycle_kemi_cam_requested.emit())
	_active_row.add_child(_btn_active_kemi_cam)

	_btn_recover = Button.new()
	_btn_recover.text = "▲ [G] Tekneye Al"
	_btn_recover.add_theme_font_size_override("font_size", 11)
	CockpitTheme.style_ocean_button(_btn_recover, "ghost")
	_btn_recover.pressed.connect(func(): recover_rov_requested.emit())
	_active_row.add_child(_btn_recover)


func _build_toast_banner() -> void:
	_toast_center = CenterContainer.new()
	_toast_center.name = "TandemToastCenter"
	_toast_center.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_toast_center.offset_left = 364.0
	_toast_center.offset_right = -298.0
	_toast_center.offset_top = -98.0
	_toast_center.offset_bottom = -64.0
	_toast_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_toast_center)

	_toast_panel = PanelContainer.new()
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	CockpitTheme.style_ocean_glass(_toast_panel, "gold", 6)
	_toast_center.add_child(_toast_panel)

	_lbl_toast = Label.new()
	_lbl_toast.text = ""
	_lbl_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_toast.add_theme_font_size_override("font_size", 11)
	_lbl_toast.add_theme_color_override("font_color", CockpitTheme.OCEAN_GOLD_BRIGHT)
	_toast_panel.add_child(_lbl_toast)


func push_echosounder_sample(
	depth_m: float,
	obj_depth_m: float,
	is_obj: bool,
	obj_label: String = "",
	ahead_min_depth_m: float = 99.0
) -> void:
	if _sonar_view == null:
		return
	var d_clean: float = maxf(0.0, depth_m)
	_sonar_view.push_sample(d_clean, maxf(0.0, obj_depth_m), is_obj, obj_label, ahead_min_depth_m)
	if _lbl_sonar_depth != null:
		_lbl_sonar_depth.text = "DERİNLİK: %.1f m" % d_clean
		_lbl_sonar_depth.add_theme_color_override("font_color", CockpitTheme.AMBER_WARN if d_clean < 4.5 else CockpitTheme.OCEAN_TEXT)
	var shallow_now: bool = (d_clean > 0.05 and d_clean < 3.5)
	var moving_or_direct: bool = (_last_vessel_speed_mps > 0.25) or _last_tandem_state.is_empty()
	var ahead_danger: bool = (ahead_min_depth_m < 4.5) and (moving_or_direct or ahead_min_depth_m < 3.5)
	_sonar_warn_active = shallow_now or ahead_danger
	if _sonar_warn_panel != null:
		_sonar_warn_panel.visible = _sonar_warn_active


func get_echosounder_sample_count() -> int:
	return _sonar_view.get_sample_count() if _sonar_view != null else 0


func is_echosounder_visible() -> bool:
	return visible and _sonar_panel != null and _sonar_panel.visible


func is_rain_overlay_active() -> bool:
	return visible and _rain_overlay != null and _rain_overlay.visible


func is_harbor_service_visible() -> bool:
	return visible and _harbor_badge_panel != null and _harbor_badge_panel.visible


func update_telemetry(t: Dictionary) -> void:
	## Convenience telemetry feed that updates cached state, visibility & echosounder without requiring radar arrays.
	if t.is_empty():
		return
	for k in t.keys():
		_last_tandem_state[k] = t[k]
	if t.has("wind_vec") or t.has("rain_01") or t.has("rain_intensity"):
		for wk in ["wind_vec", "rain_01", "rain_intensity", "fog_factor", "night_factor"]:
			if t.has(wk):
				_last_weather_state[wk] = t[wk]
	_last_vessel_speed_mps = float(_last_tandem_state.get("vessel_speed_mps", _last_tandem_state.get("speed_mps", _last_vessel_speed_mps)))
	var is_rov_f: bool = (int(_last_tandem_state.get("control_focus", 0)) == 1)
	var sonar_on: bool = bool(_last_tandem_state.get("has_sonar", true)) and bool(_last_tandem_state.get("sonar_enabled", true))
	if _sonar_panel != null:
		_sonar_panel.visible = (not is_rov_f) and sonar_on
	_update_harbor_service_badge(_last_tandem_state)
	_update_radar_autopilot_footer(_last_tandem_state)
	var has_explicit_echo: bool = t.has("echosounder_seabed_y") or t.has("echosounder_depth_m") or (t.get("echosounder") is Dictionary)
	if has_explicit_echo:
		_ingest_echosounder_from_dict(t, true)
	elif t.has("depth_under_keel_m"):
		_ingest_echosounder_from_dict(t, false)
	if _rain_overlay != null:
		var rain_v: float = float(_last_weather_state.get("rain_01", _last_weather_state.get("rain_intensity", _last_tandem_state.get("rain_intensity", 0.0))))
		var wvec_r: Vector3 = _get_vec3(_last_weather_state, "wind_vec", _get_vec3(_last_tandem_state, "wind_world", Vector3.ZERO))
		_rain_overlay.step_rain(0.016, rain_v, not is_rov_f, clampf(wvec_r.x / 14.0, -1.0, 1.0))


func _ingest_echosounder_from_dict(src: Dictionary, force_push: bool) -> void:
	if _sonar_view == null:
		return
	var need_push: bool = force_push or (_sonar_view.get_sample_count() == 0) or (_sim_time < _last_echo_sample_time) or ((_sim_time - _last_echo_sample_time) >= ECHOSOUNDER_INTERVAL_S)
	if not need_push:
		return

	var has_data: bool = false
	var depth_m: float = 0.0
	var obj_depth_m: float = 0.0
	var is_obj: bool = false
	var obj_label: String = ""
	var ahead_min_d: float = 99.0

	if src.get("echosounder") is Dictionary:
		var ed: Dictionary = src["echosounder"] as Dictionary
		has_data = true
		if ed.has("depth_m"):
			depth_m = absf(float(ed["depth_m"]))
		elif ed.has("seabed_y"):
			depth_m = absf(float(ed["seabed_y"]))
		is_obj = bool(ed.get("is_obj", ed.get("hit_obj", false)))
		if ed.has("obj_depth_m"):
			obj_depth_m = absf(float(ed["obj_depth_m"]))
		elif ed.has("obj_y"):
			obj_depth_m = absf(float(ed["obj_y"]))
		obj_label = str(ed.get("obj_label", ed.get("label", "")))
		ahead_min_d = float(ed.get("ahead_min_depth_m", 99.0))
	elif src.has("echosounder_seabed_y") or src.has("echosounder_depth_m"):
		has_data = true
		if src.has("echosounder_depth_m"):
			depth_m = absf(float(src["echosounder_depth_m"]))
		else:
			depth_m = absf(float(src["echosounder_seabed_y"]))
		is_obj = bool(src.get("echosounder_is_obj", src.get("echosounder_hit_obj", false)))
		if src.has("echosounder_obj_depth_m"):
			obj_depth_m = absf(float(src["echosounder_obj_depth_m"]))
		elif src.has("echosounder_obj_y"):
			obj_depth_m = absf(float(src["echosounder_obj_y"]))
		obj_label = str(src.get("echosounder_obj_label", src.get("echosounder_label", "")))
		ahead_min_d = float(src.get("echosounder_ahead_min_depth_m", src.get("ahead_min_depth_m", 99.0)))
	elif src.has("depth_under_keel_m"):
		has_data = true
		depth_m = maxf(0.0, float(src.get("depth_under_keel_m", 0.0)) + float(src.get("vessel_draft_m", 0.0)))
		ahead_min_d = float(src.get("echosounder_ahead_min_depth_m", src.get("ahead_min_depth_m", 99.0)))

	if has_data:
		_last_echo_sample_time = _sim_time
		push_echosounder_sample(depth_m, obj_depth_m, is_obj, obj_label, ahead_min_d)


func _update_harbor_service_badge(tandem_state: Dictionary) -> void:
	_harbor_service_active = bool(tandem_state.get("harbor_service_active", false))
	if _harbor_badge_panel != null:
		_harbor_badge_panel.visible = _harbor_service_active


func _is_guided_active(tandem_state: Dictionary) -> bool:
	if bool(tandem_state.get("guided_active", false)):
		return true
	if int(tandem_state.get("vessel_mode", 0)) == 15 or str(tandem_state.get("vessel_mode_name", "")) == "GUIDED":
		return tandem_state.has("guided_target") or tandem_state.has("guided_target_world")
	return false


func _update_radar_autopilot_footer(tandem_state: Dictionary) -> void:
	var g_act: bool = _is_guided_active(tandem_state)
	if _btn_cancel_route != null:
		_btn_cancel_route.visible = g_act
	if _lbl_radar_autopilot_hint != null:
		if g_act:
			var v_pos: Vector3 = _get_vec3(tandem_state, "vessel_pos", Vector3.ZERO)
			var g_tgt: Vector3 = _get_vec3(tandem_state, "guided_target", _get_vec3(tandem_state, "guided_target_world", v_pos))
			var g_dist: float = float(tandem_state.get("guided_dist_m", -1.0))
			if g_dist < 0.0:
				g_dist = Vector2(g_tgt.x - v_pos.x, g_tgt.z - v_pos.z).length()
			_lbl_radar_autopilot_hint.text = "🧭 OTOPİLOT: %.0fm [Sağ Tık=Değiştir]" % g_dist
			_lbl_radar_autopilot_hint.add_theme_color_override("font_color", CockpitTheme.OCEAN_GOLD_BRIGHT)
		else:
			_lbl_radar_autopilot_hint.text = "Sağ Tık: Otopilot Rota"
			_lbl_radar_autopilot_hint.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT_DIM)


func _get_radar_metrics() -> Dictionary:
	var sz: Vector2 = _radar_canvas.size if (_radar_canvas != null and _radar_canvas.size.x > 10.0 and _radar_canvas.size.y > 10.0) else Vector2(200.0, 194.0)
	return {
		"size": sz,
		"center": sz * 0.5,
		"radius": maxf(1.0, minf(sz.x, sz.y) * 0.455),
	}


func screen_to_radar_world(local_pos: Vector2) -> Vector3:
	var rm: Dictionary = _get_radar_metrics()
	var center: Vector2 = rm["center"] as Vector2
	var radius: float = float(rm["radius"])
	var vessel_pos: Vector3 = _get_vec3(_last_tandem_state, "vessel_pos", Vector3.ZERO)
	var rel_px: Vector2 = local_pos - center
	var dx_m: float = (rel_px.x / radius) * RADAR_MAX_RANGE_M
	var dz_m: float = (rel_px.y / radius) * RADAR_MAX_RANGE_M
	return Vector3(vessel_pos.x + dx_m, 0.0, vessel_pos.z + dz_m)


func radar_world_to_screen(world_pos: Vector3) -> Vector2:
	var rm: Dictionary = _get_radar_metrics()
	var center: Vector2 = rm["center"] as Vector2
	var radius: float = float(rm["radius"])
	var vessel_pos: Vector3 = _get_vec3(_last_tandem_state, "vessel_pos", Vector3.ZERO)
	var rel_xz := Vector2(world_pos.x - vessel_pos.x, world_pos.z - vessel_pos.z)
	return center + (rel_xz / RADAR_MAX_RANGE_M) * radius


func simulate_radar_click_world(world_pos: Vector3) -> void:
	var local_pt: Vector2 = radar_world_to_screen(world_pos)
	var resolved_world: Vector3 = screen_to_radar_world(local_pt)
	radar_waypoint_requested.emit(resolved_world)


func update_hud(
	tandem_state: Dictionary,
	radar_zones: Array[Dictionary],
	active_zone: Dictionary,
	sim_time: float,
	radar_landmarks: Array[Dictionary] = [],
	weather_state: Dictionary = {},
	slalom_info: Dictionary = {}
) -> void:
	_last_tandem_state = tandem_state
	_last_radar_zones = radar_zones
	_last_radar_landmarks = radar_landmarks
	_last_weather_state = weather_state
	_last_slalom_info = slalom_info
	_last_active_zone = active_zone
	_sim_time = sim_time

	var t_state: int = int(tandem_state.get("state", 0))
	var focus: int = int(tandem_state.get("control_focus", 0))
	var is_rov_focus: bool = (focus == 1)
	var vessel_display: String = str(tandem_state.get("vessel_display_name", tandem_state.get("vessel_short_name", "Su Üstü Ana Tekne")))
	var vessel_short: String = str(tandem_state.get("vessel_short_name", vessel_display))
	if vessel_display.is_empty():
		vessel_display = "Su Üstü Ana Tekne"
	if vessel_short.is_empty():
		vessel_short = vessel_display

	# 1) Top-Left Status & Mission Card
	if _lbl_vessel_name != null:
		_lbl_vessel_name.text = vessel_display

	var state_txt: String = "GÜVERTEDE SEYİR"
	var state_col: Color = CockpitTheme.OCEAN_CYAN
	var state_bg: Color = Color(0.08, 0.22, 0.32, 0.92)
	match t_state:
		1:
			state_txt = "İNİŞ"
			state_col = CockpitTheme.OCEAN_GOLD_BRIGHT
			state_bg = Color(0.30, 0.22, 0.08, 0.94)
		2:
			state_txt = "ROV SUALTI"
			state_col = CockpitTheme.OCEAN_EMERALD
			state_bg = Color(0.07, 0.28, 0.20, 0.94)
		3:
			state_txt = "GERİ ALIM"
			state_col = CockpitTheme.OCEAN_GOLD_BRIGHT
			state_bg = Color(0.30, 0.22, 0.08, 0.94)
	if _lbl_state_pill != null:
		_lbl_state_pill.text = state_txt
		_lbl_state_pill.add_theme_color_override("font_color", state_col)
	if _pill_state_panel != null:
		_pill_state_panel.add_theme_stylebox_override(
			"panel",
			CockpitTheme.make_panel_style(state_bg, state_col, 1, 4, 3)
		)

	var completed_cnt: int = int(tandem_state.get("completed_missions", 0))
	if active_zone.has("completed_total"):
		completed_cnt = maxi(completed_cnt, int(active_zone.get("completed_total", 0)))
	if _lbl_completed_count != null:
		_lbl_completed_count.text = "Tamamlanan: %d" % completed_cnt

	var has_active_zone: bool = (not active_zone.is_empty()) and bool(active_zone.get("has_zone", true))
	if has_active_zone:
		var z_title: String = str(active_zone.get("title", active_zone.get("name", "Açık Deniz Bölgesi")))
		var z_dist: float = float(active_zone.get("distance_m", -1.0))
		var z_brg: float = float(active_zone.get("bearing_deg", -1.0))
		var z_depth: float = float(active_zone.get("seabed_depth_m", active_zone.get("depth_m", 0.0)))
		if z_dist < 0.0 or z_brg < 0.0:
			var ref_pos: Vector3 = _get_vec3(tandem_state, "rov_pos" if is_rov_focus else "vessel_pos", Vector3.ZERO)
			var z_pos: Vector3 = _extract_zone_pos(active_zone)
			var d_xz := Vector2(z_pos.x - ref_pos.x, z_pos.z - ref_pos.z)
			if z_dist < 0.0:
				z_dist = d_xz.length()
			if z_brg < 0.0:
				z_brg = fposmod(rad_to_deg(atan2(d_xz.x, -d_xz.y)), 360.0)
		var z_obj: String = str(active_zone.get("objective_tr", active_zone.get("objective", active_zone.get("detail", "Hedef noktaya yaklaşın ve ROV'u indirin."))))
		var z_prog: float = clampf(float(active_zone.get("progress", 0.0)), 0.0, 1.0)
		var z_done: bool = bool(active_zone.get("completed", false))

		if _lbl_mission_title != null:
			_lbl_mission_title.text = ("✔ " + z_title) if z_done else z_title
			_lbl_mission_title.add_theme_color_override("font_color", CockpitTheme.OCEAN_EMERALD if z_done else CockpitTheme.OCEAN_GOLD_BRIGHT)
		if _lbl_mission_nav != null:
			_lbl_mission_nav.text = "Mesafe: %.0f m  •  Kerteriz: %03d°  •  Taban: %.1f m" % [z_dist, int(roundf(z_brg)) % 360, absf(z_depth)]
		if _lbl_mission_obj != null:
			_lbl_mission_obj.text = z_obj
		if _mission_progress != null:
			_mission_progress.value = 100.0 if z_done else (z_prog * 100.0)
		if _mission_fill_sb != null:
			_mission_fill_sb.bg_color = CockpitTheme.OCEAN_EMERALD if z_done else CockpitTheme.OCEAN_CYAN
	else:
		if _lbl_mission_title != null:
			_lbl_mission_title.text = "Açık Deniz Serbest Keşif"
			_lbl_mission_title.add_theme_color_override("font_color", CockpitTheme.OCEAN_GOLD_BRIGHT)
		if _lbl_mission_nav != null:
			var keel_d: float = float(tandem_state.get("depth_under_keel_m", 0.0))
			_lbl_mission_nav.text = "Aktif Bölge Yok  •  Taban Derinliği: %.1f m" % keel_d
		if _lbl_mission_obj != null:
			_lbl_mission_obj.text = "Radardan bir hedefe tıklayın veya '↻ Yeni Nokta' oluşturun."
		if _mission_progress != null:
			_mission_progress.value = 0.0

	# 2) Bottom-Left Surface Marine Instruments Card + Bottom-Right Echosounder SONAR (Surface Focus Only!)
	_last_vessel_speed_mps = float(tandem_state.get("vessel_speed_mps", 0.0))
	_update_harbor_service_badge(tandem_state)
	_update_radar_autopilot_footer(tandem_state)

	var sonar_on: bool = bool(tandem_state.get("has_sonar", true)) and bool(tandem_state.get("sonar_enabled", true))
	if _sonar_panel != null:
		_sonar_panel.visible = (not is_rov_focus) and sonar_on
	if sonar_on:
		_ingest_echosounder_from_dict(tandem_state, false)

	if _rain_overlay != null:
		var rain_v: float = float(weather_state.get("rain_01", weather_state.get("rain_intensity", tandem_state.get("rain_intensity", 0.0))))
		var wvec_r: Vector3 = _get_vec3(weather_state, "wind_vec", _get_vec3(tandem_state, "wind_world", Vector3.ZERO))
		_rain_overlay.step_rain(0.0, rain_v, not is_rov_focus, clampf(wvec_r.x / 14.0, -1.0, 1.0))

	if _marine_card != null:
		_marine_card.visible = not is_rov_focus
		if _marine_card.visible:
			var spd_ms: float = float(tandem_state.get("vessel_speed_mps", 0.0))
			var spd_kn: float = float(tandem_state.get("vessel_speed_knots", spd_ms * 1.94384))
			var hdg_deg: float = fposmod(float(tandem_state.get("vessel_heading_deg", 0.0)), 360.0)
			var keel_m: float = float(tandem_state.get("depth_under_keel_m", 0.0))
			var draft_cm: float = float(tandem_state.get("vessel_draft_cm", float(tandem_state.get("vessel_draft_m", 0.16)) * 100.0))
			var bat_pct: float = float(tandem_state.get("vessel_battery_pct", 100.0))
			var bat_v: float = float(tandem_state.get("vessel_battery_v", 22.2))
			var pan_deg: float = float(tandem_state.get("mast_pan_deg", 0.0))
			var tilt_deg: float = float(tandem_state.get("mast_tilt_deg", -8.0))
			var cam_name: String = str(tandem_state.get("kemi_cam_name", "Dış Takip"))
			var active_rover_mode: int = int(tandem_state.get("vessel_mode", 0))
			var dvl_has: bool = bool(tandem_state.get("has_dvl", true))
			var dvl_on: bool = dvl_has and bool(tandem_state.get("dvl_enabled", true))
			var dvl_lock: bool = dvl_on and bool(tandem_state.get("dvl_hold_active", false))

			if _lbl_marine_hdr != null:
				var g_tag: String = " • OTOPİLOT" if _is_guided_active(tandem_state) else ""
				_lbl_marine_hdr.text = "%s // DENİZCİLİK%s" % [_upper_tr(vessel_short), g_tag]
			if _lbl_marine_bat != null:
				_lbl_marine_bat.text = "BAT %%%.0f • %.1fV" % [bat_pct, bat_v]
				_lbl_marine_bat.add_theme_color_override("font_color", CockpitTheme.RED_BRIGHT if bat_pct < 20.0 else CockpitTheme.OCEAN_EMERALD)
			if _lbl_speed_kn != null:
				_lbl_speed_kn.text = "%.1f kn" % spd_kn
			if _lbl_speed_ms != null:
				_lbl_speed_ms.text = "%.2f m/s" % spd_ms
			if _lbl_heading != null:
				_lbl_heading.text = "%03d°" % (int(roundf(hdg_deg)) % 360)
			if _lbl_depth_keel != null:
				_lbl_depth_keel.text = "%.1f m" % keel_m
			if _lbl_draft_cm != null:
				_lbl_draft_cm.text = "%.0f cm" % draft_cm

			# Wind directional arrow + speed
			if _lbl_wind_ind != null:
				var wvec: Vector3 = _get_vec3(weather_state, "wind_vec", _get_vec3(tandem_state, "wind_world", _get_vec3(tandem_state, "wind_vec", Vector3.ZERO)))
				var wspd: float = float(tandem_state.get("wind_speed_mps", tandem_state.get("wind_mps", weather_state.get("wind_mps", wvec.length()))))
				var waz_deg: float = float(tandem_state.get("wind_dir_deg", weather_state.get("wind_dir_deg", fposmod(rad_to_deg(atan2(wvec.x, -wvec.z)), 360.0))))
				var arrows: PackedStringArray = ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"]
				var a_idx: int = int(floor((fposmod(waz_deg, 360.0) + 22.5) / 45.0)) % 8
				_lbl_wind_ind.text = "%s Rüzgar %.1f m/s" % [arrows[a_idx], wspd]
				var wcol: Color = CockpitTheme.RED_BRIGHT if wspd >= 12.0 else (CockpitTheme.AMBER_WARN if wspd >= 6.0 else CockpitTheme.OCEAN_TEXT_DIM)
				_lbl_wind_ind.add_theme_color_override("font_color", wcol)

			# Throttle & Rudder/Nozzle visual bar
			if _throttle_rudder_bar != null:
				var thr_val: float = 0.0
				if tandem_state.has("throttle_pct"):
					thr_val = float(tandem_state["throttle_pct"]) * 0.01
				elif tandem_state.has("vessel_throttle"):
					thr_val = float(tandem_state["vessel_throttle"])
				elif tandem_state.has("pilot_throttle"):
					thr_val = float(tandem_state["pilot_throttle"])
				else:
					thr_val = (float(tandem_state.get("port_cmd", 0.0)) + float(tandem_state.get("stbd_cmd", 0.0))) * 0.5
				var is_jet: bool = (str(tandem_state.get("propulsion_type", "")) == "waterjet") or (str(tandem_state.get("vessel_variant_id", "")) == "kemi_jet")
				var steer_deg: float = 0.0
				if tandem_state.has("nozzle_or_rudder_deg"):
					steer_deg = float(tandem_state["nozzle_or_rudder_deg"])
				elif tandem_state.has("nozzle_deg"):
					steer_deg = float(tandem_state["nozzle_deg"])
				elif tandem_state.has("vessel_nozzle_deg"):
					steer_deg = float(tandem_state["vessel_nozzle_deg"])
				elif tandem_state.has("rudder_deg"):
					steer_deg = float(tandem_state["rudder_deg"])
				elif tandem_state.has("vessel_steer"):
					steer_deg = float(tandem_state["vessel_steer"]) * 30.0
				elif tandem_state.has("pilot_steer"):
					steer_deg = float(tandem_state["pilot_steer"]) * 30.0
				else:
					steer_deg = (float(tandem_state.get("port_cmd", 0.0)) - float(tandem_state.get("stbd_cmd", 0.0))) * 15.0
				_throttle_rudder_bar.set_values(thr_val, steer_deg, "NOZUL" if is_jet else "DÜMEN")

			# DVL Lock Badge (DVL KİLİT / DVL HAZIR / GPS)
			if _dvl_badge_panel != null and _lbl_dvl_badge != null:
				if dvl_lock:
					_lbl_dvl_badge.text = "DVL KİLİT"
					_lbl_dvl_badge.add_theme_color_override("font_color", CockpitTheme.OCEAN_EMERALD)
					_dvl_badge_panel.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(Color(0.06, 0.26, 0.18, 0.94), CockpitTheme.OCEAN_EMERALD, 1, 4, 3))
				elif dvl_on:
					_lbl_dvl_badge.text = "DVL HAZIR"
					_lbl_dvl_badge.add_theme_color_override("font_color", CockpitTheme.OCEAN_CYAN)
					_dvl_badge_panel.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(Color(0.05, 0.18, 0.28, 0.92), CockpitTheme.OCEAN_CYAN, 1, 4, 3))
				else:
					_lbl_dvl_badge.text = "GPS"
					_lbl_dvl_badge.add_theme_color_override("font_color", Color(0.92, 0.72, 0.36, 0.95))
					_dvl_badge_panel.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(Color(0.22, 0.16, 0.06, 0.90), Color(0.76, 0.56, 0.24, 0.80), 1, 4, 3))

			if _lbl_mast_cam != null:
				_lbl_mast_cam.text = "Kam: %+.0f°/%+.0f°  •  Görüş: %s" % [pan_deg, tilt_deg, cam_name]

			for mid_k in _mode_btns.keys():
				var mb: Button = _mode_btns[mid_k] as Button
				if mb != null:
					CockpitTheme.style_ocean_button(mb, "tab_active" if int(mid_k) == active_rover_mode else "tab_idle")

	# 2b) Live Weather & Time Pill + Slalom Competition Readout Card
	if _btn_weather_cycle != null and not weather_state.is_empty():
		var wid: String = str(weather_state.get("weather_id", "sunny"))
		var wico: String = "☀"
		if wid == "cloudy": wico = "⛅"
		elif wid == "foggy": wico = "🌫"
		elif wid == "windy": wico = "💨"
		elif wid == "storm": wico = "⛈"
		_btn_weather_cycle.text = "%s %s [F7]" % [wico, str(weather_state.get("weather_label_tr", "Güneşli")).split(" ")[0]]
	if _btn_time_cycle != null and not weather_state.is_empty():
		var hr: float = float(weather_state.get("hour_24", 10.8))
		var hh: int = int(floor(hr)) % 24
		var mm: int = int(floor((hr - floor(hr)) * 60.0)) % 60
		var t_ico: String = "🌙" if float(weather_state.get("night_factor", 0.0)) > 0.5 else "☀"
		_btn_time_cycle.text = "%s %02d:%02d [T]" % [t_ico, hh, mm]
	if _slalom_card != null:
		var sl_active: bool = bool(slalom_info.get("active", tandem_state.get("slalom_active", false)))
		var sl_best: float = float(slalom_info.get("vessel_best_lap_s", slalom_info.get("best_lap_s", tandem_state.get("slalom_best_lap_s", 0.0))))
		var sl_dist: float = float(slalom_info.get("next_gate_dist_m", tandem_state.get("slalom_next_gate_dist_m", 999.0)))
		var sl_has_info: bool = (not slalom_info.is_empty()) or sl_active or sl_best > 0.0
		var sl_show: bool = (not is_rov_focus) and sl_has_info and (sl_active or sl_dist < 180.0 or sl_best > 0.0)
		_slalom_card.visible = sl_show
		if sl_show:
			var g_idx: int = int(slalom_info.get("gate_idx", tandem_state.get("slalom_gate_idx", 0)))
			var g_tot: int = maxi(1, int(slalom_info.get("total_gates", slalom_info.get("gate_total", tandem_state.get("slalom_gate_total", 8)))))
			var lt: float = float(slalom_info.get("lap_time_s", tandem_state.get("slalom_lap_time_s", 0.0)))
			var has_split: bool = bool(slalom_info.get("has_split_delta", slalom_info.get("slalom_has_split_delta", tandem_state.get("slalom_has_split_delta", false))))
			var split_s: float = float(slalom_info.get("split_delta_s", slalom_info.get("last_split_delta_s", slalom_info.get("slalom_split_delta_s", tandem_state.get("slalom_split_delta_s", 0.0)))))
			var grazes: int = int(slalom_info.get("buoy_grazes", slalom_info.get("slalom_buoy_grazes", tandem_state.get("slalom_buoy_grazes", 0))))
			var pen_s: float = float(slalom_info.get("penalty_s", slalom_info.get("slalom_penalty_s", float(grazes) * 1.5)))
			var rec_vessel: String = str(slalom_info.get("vessel_short_name", vessel_short))

			if _lbl_slalom_title != null:
				_lbl_slalom_title.text = "🏁 DUBA PİSTİ  •  Kapı %d/%d (%.0f m)" % [g_idx + 1, g_tot, sl_dist]
			if _lbl_slalom_split != null:
				_lbl_slalom_split.visible = has_split
				if has_split:
					_lbl_slalom_split.text = "%+.1f sn" % split_s
					_lbl_slalom_split.add_theme_color_override("font_color", CockpitTheme.OCEAN_EMERALD if split_s <= 0.0 else CockpitTheme.RED_BRIGHT)
			if _lbl_slalom_time != null:
				var best_str: String = ("%.1f sn" % sl_best) if sl_best > 0.1 else "--"
				_lbl_slalom_time.text = "Süre: %.1f sn  •  En İyi [%s]: %s" % [lt, rec_vessel, best_str]
			if _lbl_slalom_penalty != null:
				_lbl_slalom_penalty.visible = (grazes > 0)
				if grazes > 0:
					_lbl_slalom_penalty.text = "⚠ Duba Teması: %d× (+%.1fs ceza)" % [grazes, pen_s]

	# 3) Adaptive Tandem Control Dock & Toast (Top-Center in ROV focus -> ZERO overlap with DiveHUD bottom dock; Bottom-Center in USV focus!)
	if _dock_center != null and _last_dock_rov_mode != is_rov_focus:
		_last_dock_rov_mode = is_rov_focus
		if is_rov_focus:
			_dock_center.set_anchors_preset(Control.PRESET_TOP_WIDE)
			_dock_center.offset_left = 316.0
			_dock_center.offset_right = -242.0
			_dock_center.offset_top = 86.0
			_dock_center.offset_bottom = 128.0
			if _toast_center != null:
				_toast_center.set_anchors_preset(Control.PRESET_TOP_WIDE)
				_toast_center.offset_left = 316.0
				_toast_center.offset_right = -242.0
				_toast_center.offset_top = 132.0
				_toast_center.offset_bottom = 166.0
		else:
			_dock_center.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
			_dock_center.offset_left = 10.0
			_dock_center.offset_right = -10.0
			_dock_center.offset_top = -52.0
			_dock_center.offset_bottom = -8.0
			if _toast_center != null:
				_toast_center.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
				_toast_center.offset_left = 364.0
				_toast_center.offset_right = -298.0
				_toast_center.offset_top = -98.0
				_toast_center.offset_bottom = -64.0

	var is_tandem_active: bool = (t_state == 2)
	if _stowed_row != null:
		_stowed_row.visible = not is_tandem_active
	if _active_row != null:
		_active_row.visible = is_tandem_active

	if not is_tandem_active:
		_last_is_dragging = false
		if _btn_deploy != null:
			if t_state == 1:
				var p_pct: int = int(roundf(clampf(float(tandem_state.get("anim_progress", 0.0)), 0.0, 1.0) * 100.0))
				_btn_deploy.text = "⏳ ROV İNDİRİLİYOR... %%%d" % p_pct
				_btn_deploy.disabled = true
			elif t_state == 3:
				var r_pct: int = int(roundf(clampf(float(tandem_state.get("anim_progress", 0.0)), 0.0, 1.0) * 100.0))
				_btn_deploy.text = "⏳ TEKNEYE ALINIYOR... %%%d" % r_pct
				_btn_deploy.disabled = true
			else:
				var carry_rov: bool = bool(tandem_state.get("carry_rov_enabled", true))
				if carry_rov:
					_btn_deploy.text = "▼ [F] ROV'U DENİZE İNDİR"
					_btn_deploy.disabled = false
					CockpitTheme.style_ocean_button(_btn_deploy, "gold")
				else:
					_btn_deploy.text = "🚤 Sadece Tekne (Pist Modu)"
					_btn_deploy.disabled = true
					CockpitTheme.style_ocean_button(_btn_deploy, "ghost")
		if _btn_kemi_cam != null:
			var cam_short: String = str(tandem_state.get("kemi_cam_name", "Dış Takip"))
			_btn_kemi_cam.text = "📷 [V] %s" % cam_short
		if _btn_kemi_lights != null:
			var l_on: bool = bool(tandem_state.get("vessel_lights_on", false))
			_btn_kemi_lights.text = "☀ [L] LED: AÇ" if l_on else "☀ [L] LED"
			CockpitTheme.style_ocean_button(_btn_kemi_lights, "emerald" if l_on else "ghost")
		if _btn_dvl_tog != null:
			var d_on: bool = bool(tandem_state.get("dvl_enabled", true)) and bool(tandem_state.get("has_dvl", true))
			_btn_dvl_tog.text = "DVL:AÇ" if d_on else "DVL:KAP"
			CockpitTheme.style_ocean_button(_btn_dvl_tog, "tab_active" if d_on else "ghost")
		if _btn_sonar_tog != null:
			var s_on: bool = bool(tandem_state.get("sonar_enabled", true)) and bool(tandem_state.get("has_sonar", true))
			_btn_sonar_tog.text = "SONAR" if s_on else "SON:KAP"
			CockpitTheme.style_ocean_button(_btn_sonar_tog, "tab_active" if s_on else "ghost")
	else:
		var cable_dist_m: float = float(tandem_state.get("tether_dist_m", 0.0))
		var cable_max_m: float = maxf(1.0, float(tandem_state.get("cable_length_m", 50.0)))
		var is_drag: bool = bool(tandem_state.get("is_dragging_anchor", false))
		var pull_n: float = float(tandem_state.get("anchor_pull_n", 0.0))
		_last_is_dragging = is_drag
		var ratio_01: float = clampf(cable_dist_m / cable_max_m, 0.0, 1.0)

		if _tether_bar != null:
			_tether_bar.value = ratio_01 * 100.0
		if _lbl_tether_meter != null:
			if is_drag:
				_lbl_tether_meter.text = "⚡ %s SÜRÜKLENİYOR! (%.0fN)" % [_upper_tr(vessel_short), pull_n]
				_lbl_tether_meter.add_theme_color_override("font_color", CockpitTheme.OCEAN_GOLD_BRIGHT)
			else:
				_lbl_tether_meter.text = "Kablo: %.1f / %.0f m" % [cable_dist_m, cable_max_m]
				_lbl_tether_meter.add_theme_color_override("font_color", CockpitTheme.AMBER_WARN if ratio_01 > 0.85 else Color(0.86, 0.96, 1.0))
		if _tether_fill_sb != null:
			if is_drag:
				_tether_fill_sb.bg_color = CockpitTheme.OCEAN_GOLD_BRIGHT
			elif ratio_01 > 0.85:
				_tether_fill_sb.bg_color = CockpitTheme.AMBER_WARN
			else:
				_tether_fill_sb.bg_color = CockpitTheme.OCEAN_CYAN
		if _tether_meter_box != null:
			var m_bg: Color = Color(0.28, 0.20, 0.06, 0.96) if is_drag else Color(0.025, 0.062, 0.108, 0.94)
			var m_brd: Color = CockpitTheme.OCEAN_GOLD_BRIGHT if is_drag else (CockpitTheme.AMBER_WARN if ratio_01 > 0.85 else CockpitTheme.OCEAN_BORDER)
			_tether_meter_box.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(m_bg, m_brd, 2 if is_drag else 1, 5, 4))

		if _btn_toggle_focus != null:
			_btn_toggle_focus.text = "⇄ [B] Su Üstü ↔ ROV"
			CockpitTheme.style_ocean_button(_btn_toggle_focus, "emerald" if is_rov_focus else "gold")

		if _btn_support_mode != null:
			var sup_id: String = str(tandem_state.get("support_mode", "drift"))
			var sup_lbl: String = "Serbest"
			if sup_id == "loiter":
				sup_lbl = "LOITER"
			elif sup_id == "follow_rov":
				sup_lbl = "USBL Takip"
			_btn_support_mode.text = "⚓ [U] Destek: %s" % sup_lbl
			CockpitTheme.style_ocean_button(_btn_support_mode, "tab_active" if sup_id != "drift" else "ghost")

		if _btn_active_kemi_cam != null:
			_btn_active_kemi_cam.visible = not is_rov_focus
			if _btn_active_kemi_cam.visible:
				var cam_short_a: String = str(tandem_state.get("kemi_cam_name", "Dış Takip"))
				_btn_active_kemi_cam.text = "📷 [V] %s" % cam_short_a

		if _btn_recover != null:
			var can_rec: bool = bool(tandem_state.get("can_recover_now", false))
			_btn_recover.text = "▲ [G] Tekneye Al" if can_rec else "▲ [G] Tekneye Al (%.0fm)" % float(tandem_state.get("rov_horiz_dist_m", cable_dist_m))
			CockpitTheme.style_ocean_button(_btn_recover, "emerald" if can_rec else "ghost")

	if _radar_canvas != null:
		_radar_canvas.queue_redraw()


func _draw_tactical_radar() -> void:
	if _radar_canvas == null:
		return
	var sz: Vector2 = _radar_canvas.size
	if sz.x < 30.0 or sz.y < 30.0:
		return

	var center: Vector2 = sz * 0.5
	var radius: float = minf(sz.x, sz.y) * 0.455
	var font: Font = CockpitTheme.get_ui_font()

	# 1) Marine blueprint circular backdrop
	_radar_canvas.draw_circle(center, radius, Color(0.016, 0.044, 0.078, 0.96))
	_radar_canvas.draw_arc(center, radius, 0.0, TAU, 56, Color(0.34, 0.84, 0.97, 0.72), 1.6, true)
	_radar_canvas.draw_arc(center, radius + 2.0, 0.0, TAU, 56, Color(0.20, 0.50, 0.68, 0.25), 1.0, true)

	# 2) Subtle compass crosshairs
	var cross_col := Color(0.22, 0.48, 0.64, 0.30)
	_radar_canvas.draw_line(center + Vector2(-radius, 0.0), center + Vector2(radius, 0.0), cross_col, 1.0)
	_radar_canvas.draw_line(center + Vector2(0.0, -radius), center + Vector2(0.0, radius), cross_col, 1.0)

	# 3) Range rings (100m / 300m / 600m)
	for r_m in RADAR_RINGS_M:
		var rr: float = (r_m / RADAR_MAX_RANGE_M) * radius
		_radar_canvas.draw_arc(center, rr, 0.0, TAU, 48, Color(0.26, 0.56, 0.74, 0.34), 1.0, true)
		_radar_canvas.draw_string(
			font,
			center + Vector2(3.0, -rr + 9.0),
			"%d" % int(r_m),
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			8,
			Color(0.52, 0.72, 0.84, 0.65)
		)

	# 4) Cardinal ticks & N/E/S/W labels
	var cardinals: Array[Array] = [
		["N", Vector2(0.0, -1.0), CockpitTheme.OCEAN_GOLD_BRIGHT],
		["E", Vector2(1.0, 0.0), CockpitTheme.OCEAN_TEXT_DIM],
		["S", Vector2(0.0, 1.0), CockpitTheme.OCEAN_TEXT_DIM],
		["W", Vector2(-1.0, 0.0), CockpitTheme.OCEAN_TEXT_DIM],
	]
	for c_spec in cardinals:
		var lbl_c: String = str(c_spec[0])
		var dir_v: Vector2 = c_spec[1] as Vector2
		var col_c: Color = c_spec[2] as Color
		_radar_canvas.draw_line(center + dir_v * (radius - 5.0), center + dir_v * radius, col_c, 1.5)
		var txt_p: Vector2 = center + dir_v * (radius - 11.0) + Vector2(-3.5, 3.5)
		_radar_canvas.draw_string(font, txt_p, lbl_c, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, col_c)

	# 5) Glowing rotating radar sweep arm
	var sweep_ang: float = fmod(_sim_time * 1.15, TAU) - PI * 0.5
	var trail_steps: int = 7
	for k in range(trail_steps):
		var a0: float = sweep_ang - float(k + 1) * 0.075
		var a1: float = sweep_ang - float(k) * 0.075
		var alpha: float = lerpf(0.22, 0.02, float(k) / float(trail_steps))
		var pts := PackedVector2Array([
			center,
			center + Vector2(cos(a0), sin(a0)) * radius,
			center + Vector2(cos(a1), sin(a1)) * radius,
		])
		_radar_canvas.draw_colored_polygon(pts, Color(0.28, 0.86, 0.96, alpha))
	_radar_canvas.draw_line(
		center,
		center + Vector2(cos(sweep_ang), sin(sweep_ang)) * radius,
		Color(0.45, 0.94, 1.0, 0.85),
		1.5,
		true
	)

	# 6b) Maritime Landmarks on Tactical Radar (Islands, Harbor, Ships, Wreck, Patrol, Buoy Slalom Gates)
	var vessel_pos: Vector3 = _get_vec3(_last_tandem_state, "vessel_pos", Vector3.ZERO)
	var sonar_active: bool = bool(_last_tandem_state.get("has_sonar", true)) and bool(_last_tandem_state.get("sonar_enabled", true))
	var env_obscured: float = maxf(float(_last_weather_state.get("fog_factor", 0.0)), float(_last_weather_state.get("night_factor", 0.0)) * 0.72)
	var contact_vis: float = 1.0 if sonar_active else clampf(1.0 - env_obscured * 0.76, 0.22, 1.0)
	for lm in _last_radar_landmarks:
		var lpos: Vector3 = lm.get("pos", Vector3.ZERO) as Vector3
		var lkind: String = str(lm.get("kind", ""))
		var lrad_m: float = float(lm.get("radius_m", 10.0))
		var lrel := Vector2(lpos.x - vessel_pos.x, lpos.z - vessel_pos.z)
		if lrel.length() > RADAR_MAX_RANGE_M + lrad_m:
			continue
		var lp: Vector2 = center + (lrel / RADAR_MAX_RANGE_M) * radius
		var r_px: float = maxf(2.5, (lrad_m / RADAR_MAX_RANGE_M) * radius)
		match lkind:
			"island":
				_radar_canvas.draw_circle(lp, r_px, Color(0.22, 0.44, 0.28, 0.56 * contact_vis))
				_radar_canvas.draw_arc(lp, r_px, 0.0, TAU, 20, Color(0.46, 0.78, 0.44, 0.75 * contact_vis), 1.0, true)
			"harbor":
				_radar_canvas.draw_rect(Rect2(lp - Vector2(r_px, r_px * 0.8), Vector2(r_px * 2.0, r_px * 1.6)), Color(0.36, 0.56, 0.74, 0.48 * contact_vis), true)
				_radar_canvas.draw_rect(Rect2(lp - Vector2(r_px, r_px * 0.8), Vector2(r_px * 2.0, r_px * 1.6)), Color(0.62, 0.84, 0.98, 0.78 * contact_vis), false, 1.0)
			"ship":
				_radar_canvas.draw_circle(lp, 3.6, Color(0.92, 0.96, 1.0, 0.88 * contact_vis))
				_radar_canvas.draw_arc(lp, 5.2, 0.0, TAU, 12, Color(0.32, 0.86, 0.98, 0.65 * contact_vis), 1.0, true)
			"patrol":
				_radar_canvas.draw_circle(lp, 2.8, Color(0.28, 0.94, 0.98, 0.90 * contact_vis))
			"wreck":
				var dpts := PackedVector2Array([lp + Vector2(0, -4.5), lp + Vector2(4.5, 0), lp + Vector2(0, 4.5), lp + Vector2(-4.5, 0)])
				_radar_canvas.draw_colored_polygon(dpts, Color(0.98, 0.62, 0.24, 0.75 * contact_vis))
			"slalom_gate":
				_radar_canvas.draw_circle(lp, 2.1, Color(0.28, 0.92, 0.62, 0.68 * contact_vis))

	# 6) Dashed cyan max-cable radius circle around surface vessel
	var cable_max_m: float = maxf(10.0, float(_last_tandem_state.get("cable_length_m", 50.0)))
	var is_drag: bool = bool(_last_tandem_state.get("is_dragging_anchor", false))
	var cable_r_px: float = clampf((cable_max_m / RADAR_MAX_RANGE_M) * radius, 8.0, radius - 3.0)
	var dash_col: Color = CockpitTheme.OCEAN_GOLD_BRIGHT if is_drag else Color(0.34, 0.86, 0.98, 0.78)
	var dash_cnt: int = 24
	for di in range(dash_cnt):
		var a_start: float = (float(di) / float(dash_cnt)) * TAU
		var a_end: float = a_start + (TAU / float(dash_cnt)) * 0.55
		_radar_canvas.draw_arc(center, cable_r_px, a_start, a_end, 4, dash_col, 1.4 if is_drag else 1.1, true)

	# 7) Clickable Mission Zone Blips
	_radar_blip_hits.clear()
	var selected_id: String = str(_last_active_zone.get("id", ""))
	var pulse_01: float = 0.5 + 0.5 * sin(_sim_time * 4.5)
	for z in _last_radar_zones:
		var zid: String = str(z.get("id", ""))
		var z_pos: Vector3 = _extract_zone_pos(z)
		var rel_xz := Vector2(z_pos.x - vessel_pos.x, z_pos.z - vessel_pos.z)
		var dist_m: float = rel_xz.length()
		var clamped_edge: bool = dist_m > RADAR_MAX_RANGE_M
		var norm_v: Vector2 = (rel_xz / maxf(1e-4, dist_m)) * minf(dist_m / RADAR_MAX_RANGE_M, 0.96)
		# North (-Z) -> Screen Up (-Y); East (+X) -> Screen Right (+X)
		var pt: Vector2 = center + Vector2(norm_v.x, norm_v.y) * radius

		var is_done: bool = bool(z.get("completed", false))
		var is_sel: bool = bool(z.get("selected", false)) or (not selected_id.is_empty() and zid == selected_id)
		_radar_blip_hits.append({"id": zid, "pos": pt})

		if is_done:
			_radar_canvas.draw_circle(pt, 4.0, CockpitTheme.OCEAN_EMERALD)
			_radar_canvas.draw_arc(pt, 6.2, 0.0, TAU, 16, Color(0.24, 0.88, 0.63, 0.55), 1.1, true)
		elif is_sel:
			_radar_canvas.draw_arc(pt, 8.0 + pulse_01 * 3.0, 0.0, TAU, 20, Color(0.98, 0.78, 0.38, 0.55), 1.2, true)
			_radar_canvas.draw_arc(pt, 6.2, 0.0, TAU, 20, CockpitTheme.OCEAN_GOLD_BRIGHT, 1.5, true)
			_radar_canvas.draw_circle(pt, 3.6, CockpitTheme.OCEAN_GOLD_BRIGHT)
		else:
			_radar_canvas.draw_circle(pt, 3.2 + pulse_01 * 0.9, CockpitTheme.AMBER_WARN)
			_radar_canvas.draw_arc(pt, 5.2 + pulse_01 * 1.8, 0.0, TAU, 14, Color(0.98, 0.78, 0.38, 0.35), 1.0, true)

		if clamped_edge:
			_radar_canvas.draw_arc(pt, 8.0, 0.0, TAU, 12, Color(1.0, 0.92, 0.68, 0.45), 1.0, true)

	# 8) ROV Live Dot & Tether Line (when deployed or animating)
	var t_state: int = int(_last_tandem_state.get("state", 0))
	if t_state != 0:
		var rov_pos: Vector3 = _get_vec3(_last_tandem_state, "rov_pos", vessel_pos)
		var r_rel := Vector2(rov_pos.x - vessel_pos.x, rov_pos.z - vessel_pos.z)
		var r_px: Vector2 = center + (r_rel / RADAR_MAX_RANGE_M) * radius
		if (r_px - center).length() > radius - 4.0:
			r_px = center + (r_px - center).normalized() * (radius - 4.0)
		var tether_col: Color = CockpitTheme.OCEAN_GOLD_BRIGHT if is_drag else Color(0.34, 0.88, 0.98, 0.82)
		_radar_canvas.draw_line(center, r_px, tether_col, 1.8 if is_drag else 1.2, true)
		_radar_canvas.draw_circle(r_px, 4.0, CockpitTheme.OCEAN_CYAN)
		_radar_canvas.draw_circle(r_px, 1.8, Color(0.96, 0.99, 1.0, 1.0))

	# 8b) Paket B4: Active GUIDED Autopilot Route Line & Pulsing Diamond Waypoint Reticle
	_has_guided_screen_pt = false
	if _is_guided_active(_last_tandem_state):
		var g_tgt: Vector3 = _get_vec3(_last_tandem_state, "guided_target", _get_vec3(_last_tandem_state, "guided_target_world", vessel_pos))
		var g_rel := Vector2(g_tgt.x - vessel_pos.x, g_tgt.z - vessel_pos.z)
		var g_dist_m: float = g_rel.length()
		var g_clamped: bool = g_dist_m > RADAR_MAX_RANGE_M
		var g_dir: Vector2 = (g_rel / maxf(1e-4, g_dist_m)) if g_dist_m > 1e-4 else Vector2(0.0, -1.0)
		var wp_px: Vector2 = center + g_dir * (radius - 6.0) if g_clamped else (center + (g_rel / RADAR_MAX_RANGE_M) * radius)
		_last_guided_screen_pt = wp_px
		_has_guided_screen_pt = true

		# Glowing cyan-gold animated dashed autopilot course line
		var line_vec: Vector2 = wp_px - center
		var line_len: float = line_vec.length()
		if line_len > 6.0:
			var l_dir: Vector2 = line_vec / line_len
			_radar_canvas.draw_line(center, wp_px, Color(0.32, 0.90, 1.0, 0.22), 3.6, true)
			var dash_len: float = 6.0
			var gap_len: float = 4.0
			var stride: float = dash_len + gap_len
			var march: float = fmod(_sim_time * 18.0, stride)
			var d_cur: float = march
			var seg_i: int = 0
			while d_cur < line_len:
				var d_end: float = minf(line_len, d_cur + dash_len)
				var d_col: Color = Color(0.98, 0.84, 0.36, 0.96) if (seg_i % 2 == 0) else Color(0.36, 0.96, 1.0, 0.96)
				_radar_canvas.draw_line(center + l_dir * d_cur, center + l_dir * d_end, d_col, 1.8, true)
				d_cur += stride
				seg_i += 1

		# Pulsing diamond waypoint reticle (+ edge chevron when > 650 m)
		var outer_r: float = 6.5 + pulse_01 * 2.4
		var inner_r: float = 4.2
		var outer_dia := PackedVector2Array([
			wp_px + Vector2(0.0, -outer_r),
			wp_px + Vector2(outer_r, 0.0),
			wp_px + Vector2(0.0, outer_r),
			wp_px + Vector2(-outer_r, 0.0),
			wp_px + Vector2(0.0, -outer_r),
		])
		var inner_dia := PackedVector2Array([
			wp_px + Vector2(0.0, -inner_r),
			wp_px + Vector2(inner_r, 0.0),
			wp_px + Vector2(0.0, inner_r),
			wp_px + Vector2(-inner_r, 0.0),
		])
		_radar_canvas.draw_colored_polygon(inner_dia, Color(0.32, 0.96, 1.0, 0.92))
		_radar_canvas.draw_polyline(outer_dia, Color(0.98, 0.82, 0.34, 0.92), 1.4, true)
		if g_clamped:
			var perp := Vector2(-g_dir.y, g_dir.x)
			var tip: Vector2 = center + g_dir * (radius - 1.0)
			var chev := PackedVector2Array([
				tip - g_dir * 6.0 + perp * 4.5,
				tip,
				tip - g_dir * 6.0 - perp * 4.5,
			])
			_radar_canvas.draw_polyline(chev, CockpitTheme.OCEAN_GOLD_BRIGHT, 1.8, true)

		# Distance label ("WP 142m") cleanly clamped inside radar bounds
		if font != null:
			var wp_lbl: String = "WP %dm" % int(roundf(g_dist_m))
			var lx: float = clampf(wp_px.x + 8.0, center.x - radius + 8.0, center.x + radius - 46.0)
			var ly: float = clampf(wp_px.y - 6.0, center.y - radius + 14.0, center.y + radius - 8.0)
			_radar_canvas.draw_rect(Rect2(lx - 2.0, ly - 9.0, 42.0, 12.0), Color(0.02, 0.06, 0.11, 0.85), true)
			_radar_canvas.draw_string(font, Vector2(lx, ly), wp_lbl, HORIZONTAL_ALIGNMENT_LEFT, 42.0, 8, CockpitTheme.OCEAN_GOLD_BRIGHT)

	# 9) Surface Vessel Heading Arrow (Gold) at Radar Center
	var hdg_rad: float = deg_to_rad(float(_last_tandem_state.get("vessel_heading_deg", 0.0)))
	# Heading 0 deg = North = (0, -1), 90 deg = East = (1, 0)
	var fwd := Vector2(sin(hdg_rad), -cos(hdg_rad))
	var right := Vector2(-fwd.y, fwd.x)
	var arrow_pts := PackedVector2Array([
		center + fwd * 8.5,
		center - fwd * 5.0 + right * 4.8,
		center - fwd * 2.2,
		center - fwd * 5.0 - right * 4.8,
	])
	_radar_canvas.draw_colored_polygon(arrow_pts, CockpitTheme.OCEAN_GOLD_BRIGHT)
	_radar_canvas.draw_polyline(
		PackedVector2Array([arrow_pts[0], arrow_pts[1], arrow_pts[2], arrow_pts[3], arrow_pts[0]]),
		Color(1.0, 0.96, 0.82, 0.95),
		1.1,
		true
	)


func _on_radar_gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if not mb.pressed:
			return
		var click_p: Vector2 = mb.position
		var is_wp_click: bool = (mb.button_index == MOUSE_BUTTON_RIGHT) or (mb.button_index == MOUSE_BUTTON_LEFT and mb.shift_pressed)
		if is_wp_click:
			var rm: Dictionary = _get_radar_metrics()
			var center: Vector2 = rm["center"] as Vector2
			var radius: float = float(rm["radius"])
			if click_p.distance_to(center) <= radius + 6.0:
				if _is_guided_active(_last_tandem_state) and _has_guided_screen_pt and click_p.distance_to(_last_guided_screen_pt) <= 12.0:
					radar_waypoint_cancel_requested.emit()
				else:
					var wp_world: Vector3 = screen_to_radar_world(click_p)
					radar_waypoint_requested.emit(wp_world)
				if _radar_canvas != null:
					_radar_canvas.accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var best_id: String = ""
			var best_d: float = 18.0
			for hit in _radar_blip_hits:
				var hp: Vector2 = hit["pos"] as Vector2
				var d: float = click_p.distance_to(hp)
				if d < best_d:
					best_d = d
					best_id = str(hit["id"])
			if not best_id.is_empty():
				radar_zone_selected.emit(best_id)


static func _get_vec3(d: Dictionary, key: String, fallback: Vector3) -> Vector3:
	var v: Variant = d.get(key, fallback)
	return v as Vector3 if v is Vector3 else fallback


static func _extract_zone_pos(z: Dictionary) -> Vector3:
	var p: Variant = z.get("pos", z.get("world_pos", null))
	if p is Vector3:
		return p as Vector3
	var pxz: Variant = z.get("pos_xz", null)
	if pxz is Vector2:
		var v2 := pxz as Vector2
		return Vector3(v2.x, 0.0, v2.y)
	return Vector3(float(z.get("x", 0.0)), float(z.get("y", 0.0)), float(z.get("z", 0.0)))


static func _upper_tr(s: String) -> String:
	return s.replace("i", "İ").replace("ı", "I").replace("ş", "Ş").replace("ğ", "Ğ").replace("ü", "Ü").replace("ö", "Ö").replace("ç", "Ç").to_upper()
