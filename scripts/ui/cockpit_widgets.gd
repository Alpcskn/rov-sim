class_name CockpitWidgets
extends Control

## Dual-Style Cockpit Vector HUD:
##   1) FPV Fighter-Jet Combiner Glass HUD (`fpv_fighter_mode == true`, COCKPIT_FPV_MAIN):
##      - Crisp Phosphor Green (#38FF78) military aviation vector symbology
##      - Toggleable semi-transparent smoked HUD Combiner Glass frame [G]
##      - Top-center sliding Heading Scale (10° ticks) + `^` caret bug + boxed heading
##      - Left-center boxed Speed (m/s & kt) + Left-bottom ROV column (THR%, AMP, RNG, TTH%)
##      - Right-center boxed DERİNLİK (m) + V/S (m/s) above + ALT (Dip m) below
##      - Center Velocity Vector (-o-) + Horizon & Pitch Ladder (solid +, dashed - at 5°/10°/15°/20°)
##      - Bottom-center Banking Angle Roll Arc (5° short ticks, 15° long ticks) + triangle pointer
##      - Tether Snag/High-Tension Warning & Backscatter Pilot Advisory
##   2) 3rd-Person Chase Telemetry HUD (`fpv_fighter_mode == false`, CHASE_WITH_PIP):
##      - Rounded peripheral tapes, bathymetry & numbered thruster vector schematic
##   - Both modes support Live Oscilloscope [O], AR Target Waypoints [P] & Contextual Gripper Prompt [F]

const DiveStyle := preload("res://scripts/ui/dive_style.gd")
const MOTOR_SIZE := Vector2(224,148)
const HORIZONTAL := Color("5fe1ba")
const VERTICAL := Color("86cdff")
var _surfaces := {}

const PHOSPHOR := Color(0.22, 1.0, 0.47, 0.94)        # #38FF78 crisp military phosphor green
const PHOSPHOR_DIM := Color(0.22, 1.0, 0.47, 0.56)
const PHOSPHOR_GLOW := Color(0.14, 0.86, 0.38, 0.24)
const ALERT_RED := Color(1.0, 0.24, 0.26, 0.96)
const WARN_AMBER := Color(1.0, 0.78, 0.20, 0.94)

var show_hud: bool = true
var fpv_fighter_mode: bool = true
var show_combiner_glass: bool = false
var show_waypoints: bool = true
var show_oscilloscope: bool = false

var heading_deg: float = 0.0
var target_heading_deg: float = 0.0
var pitch_deg: float = 0.0
var roll_deg: float = 0.0
var depth_m: float = 0.0
var target_depth_m: float = 2.0
var crush_depth_m: float = 100.0
var altimeter_m: float = 5.0
var speed_mps: float = 0.0
var velocity_local: Vector3 = Vector3.ZERO
var fpv_tilt_deg: float = -5.0
var flight_mode: int = FlightController.Mode.DEPTH_HOLD
var vision_mode: int = 0
var isp_enabled: bool = false
var has_lasers: bool = false
var lasers_enabled: bool = true
var laser_range_m: float = -1.0
var max_esc_temp_c: float = 22.0
var thruster_load_pct: float = 0.0
var current_a: float = 0.0
var tether_load_n := 0.0
var tether_visible: bool = true
var tether_deployed_m: float = 0.0
var tether_poly_len_m: float = 0.0
var tether_tension_ratio: float = 0.0
var tether_snag_active: bool = false
var tether_wrap_angle_deg: float = 0.0
var tether_reeling_in: bool = false
var tether_contact_count: int = 0
var backscatter_glare: float = 0.0
var env_profile: int = 0
var interact_prompt: String = ""

var leak_detected: bool = false
var leak_water_kg: float = 0.0
var bms_tier: int = 0
var pressure_warning: bool = false
var esc_burned_count: int = 0
var damage_alert_text: String = ""
var hazard_warning_text: String = ""
var active_tool_name: String = ""
var tool_progress_01: float = 0.0
var tool_status_text: String = ""
var photo_feedback_text: String = ""
var photo_feedback_ok: bool = false
var maintenance_available: bool = false
var maintenance_progress_01: float = 0.0
var mavlink_connected: bool = false

var waypoint_active: bool = false
var waypoint_world: Vector3 = Vector3.ZERO
var waypoint_label: String = ""

var current_speed_mps: float = 0.0
var current_dir_deg: float = 90.0

var thrusters_cfg: Array[Dictionary] = []
var quad_stern: bool = false
var thruster_forces_n := PackedFloat32Array()
var thruster_actual: PackedFloat32Array = PackedFloat32Array()
var bathy_profile: PackedFloat32Array = PackedFloat32Array()
var telemetry_history: Array[Dictionary] = []
var active_camera: Camera3D = null
var arm_hint := ""
var arm_controls := ""
var arm_status := ""
var arm_tip := Vector3.INF
var arm_target := Vector3.INF
var arm_ready := false
var arm_blocked := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


# Reuse the same rounded surfaces on every frame. Rect size may change
# with the reading, but only a finite set of colours and radii is used.
func _surface(rect: Rect2, fill := DiveStyle.PANEL, radius := 13, edge := Color.TRANSPARENT) -> void:
	var key := [fill,radius,edge]
	if not _surfaces.has(key):
		_surfaces[key] = DiveStyle.panel(fill,radius,0,edge)
	draw_style_box(_surfaces[key],rect)


func _draw() -> void:
	if not show_hud:
		return
	var sz: Vector2 = size
	if sz.x < 320.0 or sz.y < 240.0:
		sz = get_viewport_rect().size
	if sz.x < 320.0 or sz.y < 240.0:
		return

	if not arm_controls.is_empty():
		_draw_arm_view(sz)
		_draw_operational_overlays(sz)
		return
	if not arm_hint.is_empty():
		_arm_band(sz, 58 if fpv_fighter_mode else 105, arm_hint, 250, Color("8fe4ea"))
	if fpv_fighter_mode:
		_draw_fighter_jet_fpv_hud(sz)
	else:
		_draw_virtual_horizon(sz)
		_draw_compass_tape(sz)
		_draw_depth_tape(sz)
		_draw_altimeter_speed_tape(sz)
		_draw_thruster_schematic(sz)

	if show_oscilloscope:
		_draw_live_oscilloscope(sz)
	if show_waypoints and waypoint_active:
		_draw_ar_waypoint(sz)
	_draw_operational_overlays(sz)
	_draw_interact_prompt(sz)


# ==============================================================================
# PHASE 2: FIGHTER-JET PHOSPHOR-GREEN COMBINER GLASS FPV HUD (#38FF78)
# ==============================================================================
func _draw_fighter_jet_fpv_hud(sz: Vector2) -> void:
	var fnt: Font = ThemeDB.fallback_font
	var cx: float = sz.x * 0.5
	var cy: float = sz.y * 0.49
	var hud_w: float = clampf(sz.x * 0.46, 520.0, 740.0)
	var hud_h: float = clampf(sz.y * 0.62, 410.0, 560.0)
	var glass_rect := Rect2(cx - hud_w * 0.5, cy - hud_h * 0.5, hud_w, hud_h)

	# 1) HUD Combiner Glass Frame (toggleable smoked aviation combiner silhouette)
	if show_combiner_glass:
		_draw_combiner_glass_frame(glass_rect)

	# 2) Top-Center Sliding Heading Scale + `^` Caret Bug
	_draw_fighter_heading_scale(cx, glass_rect.position.y + 34.0, hud_w * 0.56, fnt)

	# 3) Center Pitch Ladder (5°, 10°, 15°, 20° solid + / dashed -) & Horizon Line
	_draw_fighter_pitch_and_horizon(cx, cy, hud_h * 0.30, fnt)

	# 4) Center Flight-Path Velocity Vector (-o-) & Boresight Waterline
	_draw_fighter_velocity_vector(cx, cy)

	# 5) Left-Center Boxed Speed Readout (m/s & kt) + Left-Bottom ROV Column (THR/AMP/RNG/TTH)
	var left_x: float = glass_rect.position.x + 34.0
	_draw_fighter_left_block(left_x, cy, glass_rect.end.y - 36.0, fnt)

	# 6) Right-Center Boxed DERİNLİK (m) + V/S (m/s) above + ALT (Dip m) below
	var right_x: float = glass_rect.end.x - 134.0
	_draw_fighter_right_block(right_x, cy, glass_rect.end.y - 36.0, fnt)

	# 7) Bottom-Center Banking Angle Roll Arc (5° short ticks, 15° long ticks + triangle pointer)
	_draw_fighter_roll_arc(cx, cy + hud_h * 0.25, hud_h * 0.22, fnt)

	# 8) Top/Bottom Tactical Status Alerts (Tether Snag, ESC Temp, Backscatter Advisory, Vision Mode)

	if max_esc_temp_c > 78.0:
		_draw_phosphor_text(fnt, Vector2(cx - 72.0, glass_rect.position.y + 66.0), "⚠ ESC ISI: %.0f°C" % max_esc_temp_c, 12, ALERT_RED)

	var vm_labels: Array[String] = ["", "X-ROV ISP", "NVG YEŞİL", "TERMAL KENAR"]
	var v_idx: int = clampi(vision_mode if vision_mode > 0 else (1 if isp_enabled else 0), 0, 3)
	if v_idx > 0:
		_draw_phosphor_text(fnt, Vector2(cx - 42.0, glass_rect.end.y - 18.0), "[ %s ]" % vm_labels[v_idx], 11, ALERT_RED if v_idx == 3 else PHOSPHOR)
	elif backscatter_glare >= 0.42:
		_draw_phosphor_text(fnt, Vector2(cx - 126.0, glass_rect.end.y - 16.0), "ℹ YANSIMA YÜKSEK — %50 LED [L] / SONAR", 11, WARN_AMBER)


func _draw_combiner_glass_frame(r: Rect2) -> void:
	# Sleek optical bezel silhouette ONLY when player explicitly toggles [G] ON — zero green curtain!
	var cut: float = 34.0
	var poly := PackedVector2Array([
		Vector2(r.position.x + cut, r.position.y),
		Vector2(r.end.x - cut, r.position.y),
		Vector2(r.end.x, r.position.y + cut),
		Vector2(r.end.x, r.end.y - cut * 0.65),
		Vector2(r.end.x - cut * 0.65, r.end.y),
		Vector2(r.position.x + cut * 0.65, r.end.y),
		Vector2(r.position.x, r.end.y - cut * 0.65),
		Vector2(r.position.x, r.position.y + cut),
	])
	# Pure clear edge outline (no full-box green tint!)
	var closed := poly + PackedVector2Array([poly[0]])
	draw_polyline(closed, Color(0.02, 0.06, 0.04, 0.42), 2.4)
	draw_polyline(closed, Color(0.22, 1.0, 0.47, 0.34), 1.1)

	# Upper bevel mounting lugs (authentic fighter combiner silhouette)
	var lug_w: float = 42.0
	draw_line(Vector2(r.position.x + cut, r.position.y - 2.0), Vector2(r.position.x + cut + lug_w, r.position.y - 2.0), Color(0.10, 0.16, 0.12, 0.65), 3.0)
	draw_line(Vector2(r.end.x - cut - lug_w, r.position.y - 2.0), Vector2(r.end.x - cut, r.position.y - 2.0), Color(0.10, 0.16, 0.12, 0.65), 3.0)


func _draw_fighter_heading_scale(cx: float, y_base: float, width: float, fnt: Font) -> void:
	var half_w: float = width * 0.5
	var x0: float = cx - half_w
	var x1: float = cx + half_w
	var px_per_deg: float = width / 44.0 # Crisp aviation spacing: ~44° visible across tape

	# Base thin horizontal heading line
	_draw_hud_line(Vector2(x0, y_base), Vector2(x1, y_base), PHOSPHOR_DIM, 1.2)

	var start_deg: int = int(floorf(heading_deg - 24.0))
	var end_deg: int = int(ceilf(heading_deg + 24.0))
	for d in range(start_deg, end_deg + 1):
		if d % 5 != 0:
			continue
		var diff: float = float(d) - heading_deg
		var px: float = cx + diff * px_per_deg
		if px < x0 + 4.0 or px > x1 - 4.0:
			continue
		var norm_d: int = posmod(d, 360)
		var is_ten: bool = (norm_d % 10 == 0)
		var t_h: float = 10.0 if is_ten else 5.0
		_draw_hud_line(Vector2(px, y_base - t_h), Vector2(px, y_base), PHOSPHOR, 1.6 if is_ten else 1.1)
		if is_ten:
			var lbl: String = "%03d" % norm_d
			_draw_phosphor_text(fnt, Vector2(px - 11.0, y_base - 13.0), lbl, 11, PHOSPHOR)

	# Waypoint Bearing Diamond on Heading Scale
	if waypoint_active and active_camera != null:
		var wp_rel: Vector3 = waypoint_world - active_camera.global_position
		if Vector2(wp_rel.x, wp_rel.z).length() > 0.5:
			var wp_h: float = fposmod(rad_to_deg(atan2(wp_rel.x, -wp_rel.z)), 360.0)
			var bear_diff: float = _wrap_deg(wp_h - heading_deg)
			var bx: float = clampf(cx + bear_diff * px_per_deg, x0 + 6.0, x1 - 6.0)
			var pts := PackedVector2Array([
				Vector2(bx, y_base + 2.0), Vector2(bx + 5.0, y_base + 7.0),
				Vector2(bx, y_base + 12.0), Vector2(bx - 5.0, y_base + 7.0),
			])
			draw_colored_polygon(pts, ALERT_RED)

	# Center `^` Caret Heading Bug underneath tape + boxed digital readout
	var caret_y: float = y_base + 4.0
	_draw_hud_line(Vector2(cx - 6.0, caret_y + 7.0), Vector2(cx, caret_y), PHOSPHOR, 1.8)
	_draw_hud_line(Vector2(cx, caret_y), Vector2(cx + 6.0, caret_y + 7.0), PHOSPHOR, 1.8)

	var hbox := Rect2(cx - 22.0, y_base + 13.0, 44.0, 18.0)
	_surface(hbox, Color("051d1b69"),8,Color(PHOSPHOR,.85))
	_draw_phosphor_text(fnt, Vector2(cx - 14.0, y_base + 26.0), format_heading_deg(heading_deg), 11, PHOSPHOR)


func _draw_fighter_pitch_and_horizon(cx: float, cy: float, clip_radius: float, fnt: Font) -> void:
	var roll_rad: float = deg_to_rad(roll_deg)
	var right_v := Vector2(cos(roll_rad), sin(roll_rad))
	var up_v := Vector2(-sin(roll_rad), cos(roll_rad))
	var px_per_deg: float = 6.2
	var center := Vector2(cx, cy)

	# Main Artificial Horizon Line (0°)
	var h_center: Vector2 = center + up_v * (pitch_deg * px_per_deg)
	if h_center.distance_to(center) <= clip_radius + 14.0:
		var hw: float = 128.0
		var gap: float = 28.0
		_draw_hud_line(h_center - right_v * hw, h_center - right_v * gap, PHOSPHOR, 1.8)
		_draw_hud_line(h_center + right_v * gap, h_center + right_v * hw, PHOSPHOR, 1.8)
		# Small downward tips at horizon ends
		_draw_hud_line(h_center - right_v * hw, h_center - right_v * hw + up_v * 6.0, PHOSPHOR, 1.5)
		_draw_hud_line(h_center + right_v * hw, h_center + right_v * hw + up_v * 6.0, PHOSPHOR, 1.5)

	# Pitch Ladder Rungs every 5° (-25..+25): SOLID for positive pitch, DASHED for negative pitch!
	for p_deg in [-25, -20, -15, -10, -5, 5, 10, 15, 20, 25]:
		var rung_c: Vector2 = center + up_v * ((pitch_deg - float(p_deg)) * px_per_deg)
		if rung_c.distance_to(center) > clip_radius:
			continue
		var is_major: bool = (abs(p_deg) % 10 == 0)
		var rw: float = 56.0 if is_major else 42.0
		var gap_r: float = 20.0
		var tip_dir: float = 7.0 if p_deg > 0 else -7.0 # Tips always point back toward the horizon!

		if p_deg > 0:
			# Solid climb ladder bars
			_draw_hud_line(rung_c - right_v * rw, rung_c - right_v * gap_r, PHOSPHOR, 1.5)
			_draw_hud_line(rung_c + right_v * gap_r, rung_c + right_v * rw, PHOSPHOR, 1.5)
		else:
			# Dashed dive ladder bars (3 crisp segments per wing)
			_draw_dashed_segment(rung_c - right_v * rw, rung_c - right_v * gap_r, 3, PHOSPHOR, 1.5)
			_draw_dashed_segment(rung_c + right_v * gap_r, rung_c + right_v * rw, 3, PHOSPHOR, 1.5)

		# End ticks toward horizon
		_draw_hud_line(rung_c - right_v * rw, rung_c - right_v * rw + up_v * tip_dir, PHOSPHOR, 1.4)
		_draw_hud_line(rung_c + right_v * rw, rung_c + right_v * rw + up_v * tip_dir, PHOSPHOR, 1.4)

		# Degree numerals on outer flanks (5, 10, 15, 20)
		var lbl: String = "%d" % abs(p_deg)
		_draw_phosphor_text(fnt, rung_c - right_v * (rw + 18.0) + Vector2(0.0, 4.0), lbl, 10, PHOSPHOR)
		_draw_phosphor_text(fnt, rung_c + right_v * (rw + 6.0) + Vector2(0.0, 4.0), lbl, 10, PHOSPHOR)


func _draw_dashed_segment(a: Vector2, b: Vector2, dashes: int, col: Color, width: float) -> void:
	for i in range(dashes):
		var t0: float = float(i) / float(dashes)
		var t1: float = (float(i) + 0.62) / float(dashes)
		_draw_hud_line(a.lerp(b, t0), a.lerp(b, t1), col, width)


func _draw_fighter_velocity_vector(cx: float, cy: float) -> void:
	# Fixed subtle center boresight waterline (-v-)
	_draw_hud_line(Vector2(cx - 12.0, cy), Vector2(cx - 5.0, cy), PHOSPHOR_DIM, 1.3)
	_draw_hud_line(Vector2(cx - 5.0, cy), Vector2(cx, cy + 4.5), PHOSPHOR_DIM, 1.3)
	_draw_hud_line(Vector2(cx, cy + 4.5), Vector2(cx + 5.0, cy), PHOSPHOR_DIM, 1.3)
	_draw_hud_line(Vector2(cx + 5.0, cy), Vector2(cx + 12.0, cy), PHOSPHOR_DIM, 1.3)

	# Flight-Path Velocity Vector (`-o-` with wings and vertical fin)
	var drift_off := Vector2(clampf(velocity_local.x * 32.0, -76.0, 76.0), clampf(-velocity_local.y * 32.0, -64.0, 64.0))
	var fpv_pt := Vector2(cx, cy) + drift_off
	var r: float = 7.5
	draw_arc(fpv_pt + Vector2(1.0, 1.0), r, 0.0, TAU, 20, Color(0.0, 0.04, 0.02, 0.45), 2.8)
	draw_arc(fpv_pt, r, 0.0, TAU, 20, PHOSPHOR, 1.8)
	_draw_hud_line(fpv_pt - Vector2(r + 12.0, 0.0), fpv_pt - Vector2(r, 0.0), PHOSPHOR, 1.8)
	_draw_hud_line(fpv_pt + Vector2(r, 0.0), fpv_pt + Vector2(r + 12.0, 0.0), PHOSPHOR, 1.8)
	_draw_hud_line(fpv_pt - Vector2(0.0, r), fpv_pt - Vector2(0.0, r + 9.0), PHOSPHOR, 1.8)


func _draw_fighter_left_block(x0: float, cy: float, bottom_y: float, fnt: Font) -> void:
	# Boxed Speed Readout (m/s) + Knots underneath
	var box_w: float = 96.0
	var box_h: float = 28.0
	var sbox := Rect2(x0, cy - box_h * 0.5, box_w, box_h)
	_surface(sbox, Color("051d1b69"),8,Color(PHOSPHOR,.85))
	# Pointer tick facing center
	_draw_hud_line(Vector2(sbox.end.x, cy), Vector2(sbox.end.x + 8.0, cy), PHOSPHOR, 1.6)

	_draw_phosphor_text(fnt, Vector2(x0 + 3.0, sbox.position.y - 10.0), "HIZ   %.1f km/h" % (speed_mps * 3.6), 12, PHOSPHOR)
	# Fixed 1 m/s steps let pilots compare vehicles at the same scale.
	for segment in 8:
		var x := x0 + segment * 12.0
		var fill := clampf(speed_mps - segment, 0.0, 1.0)
		draw_rect(Rect2(x, sbox.position.y - 7, 10, 4), Color(PHOSPHOR, .15))
		if fill > 0.0:
			draw_rect(Rect2(x, sbox.position.y - 7, 10 * fill, 4), PHOSPHOR)
	_draw_phosphor_text(fnt, Vector2(x0 + 8.0, cy + 6.0), "%.2f m/s" % speed_mps, 16, PHOSPHOR)
	var knots: float = speed_mps * 1.94384
	_draw_phosphor_text(fnt, Vector2(x0 + 8.0, sbox.end.y + 15.0), "%.2f kt   GMB %+.0f°" % [knots, fpv_tilt_deg], 10, PHOSPHOR_DIM)

	# Left-Bottom Fighter-Jet Telemetry Column (THR / AMP / RNG / TTH / MOD)
	var col_y: float = bottom_y - 78.0
	var rng_txt: String = "%.2fm" % laser_range_m if (lasers_enabled and laser_range_m > 0.0) else ("AÇIK" if lasers_enabled else "KAPALI")
	var tth_pct: int = int(roundf(tether_tension_ratio * 100.0))
	var tth_txt: String = "SARIM %d°" % int(roundf(tether_wrap_angle_deg)) if tether_snag_active else ("SAR %.1fm" % tether_deployed_m if tether_reeling_in else "%%%d (%.1fm)" % [tth_pct, tether_deployed_m])
	var tth_col: Color = ALERT_RED if (tether_snag_active or tether_tension_ratio >= 0.85) else (WARN_AMBER if (tether_reeling_in or tether_tension_ratio >= 0.65) else PHOSPHOR)

	var mode_names := ["MANUEL", "STABİL", "DERİNLİK", "POS-DVL", "ALT-DİP", "YÜZEY", "GUIDED", "AUTO"]
	var m_str: String = mode_names[clampi(flight_mode, 0, mode_names.size() - 1)]

	_draw_phosphor_text(fnt, Vector2(x0, col_y), "THR  %%%3.0f" % thruster_load_pct, 11, PHOSPHOR)
	_draw_phosphor_text(fnt, Vector2(x0, col_y + 16.0), "AMP  %4.1fA" % current_a, 11, PHOSPHOR)
	var row_y := col_y + 32.0
	if has_lasers:
		_draw_phosphor_text(fnt, Vector2(x0, row_y), "RNG  %s" % rng_txt, 11, PHOSPHOR)
		row_y += 16.0
	if tether_visible:
		_draw_phosphor_text(fnt, Vector2(x0, row_y), "TTH  %s" % tth_txt, 11, tth_col)
		row_y += 16.0
	_draw_phosphor_text(fnt, Vector2(x0, row_y), "MOD  %s" % m_str, 11, PHOSPHOR_DIM)
	if not active_tool_name.is_empty():
		_draw_phosphor_text(fnt, Vector2(x0, row_y + 16.0), "ALET  %s" % active_tool_name.to_upper(), 10, PHOSPHOR_DIM)


func _draw_fighter_right_block(x0: float, cy: float, bottom_y: float, fnt: Font) -> void:
	# V/S (Vertical Speed) right above Depth Box
	var box_w: float = 100.0
	var box_h: float = 28.0
	var dbox := Rect2(x0, cy - box_h * 0.5, box_w, box_h)
	var danger_depth: bool = depth_m >= crush_depth_m * 0.85
	var box_col: Color = ALERT_RED if danger_depth else PHOSPHOR

	_draw_phosphor_text(fnt, Vector2(x0 + 4.0, dbox.position.y - 25.0), "V/S %+.2f m/s" % velocity_local.y, 10, PHOSPHOR)
	_draw_phosphor_text(fnt, Vector2(x0 + 4.0, dbox.position.y - 8.0), "DERİNLİK", 10, PHOSPHOR_DIM)

	_surface(dbox, Color("051d1b69"),8,Color(box_col,.85))
	# Pointer tick facing center
	_draw_hud_line(Vector2(dbox.position.x - 8.0, cy), Vector2(dbox.position.x, cy), box_col, 1.6)
	_draw_phosphor_text(fnt, Vector2(x0 + 10.0, cy + 5.0), "%.2f m" % depth_m, 13, box_col)

	if altimeter_m >= 0.0:
		var alt_col: Color = ALERT_RED if altimeter_m < 1.8 else (WARN_AMBER if altimeter_m < 3.2 else PHOSPHOR)
		_draw_phosphor_text(fnt, Vector2(x0 + 4.0, dbox.end.y + 16.0), "ALT  %.2f m" % altimeter_m, 11, alt_col)

	# Target depth & crush depth limit underneath
	var hold_active: bool = flight_mode == FlightController.Mode.DEPTH_HOLD or flight_mode == FlightController.Mode.POS_HOLD or flight_mode == FlightController.Mode.ALTITUDE_HOLD
	if hold_active:
		_draw_phosphor_text(fnt, Vector2(x0 + 4.0, dbox.end.y + (32.0 if altimeter_m >= 0.0 else 16.0)), "TGT  %.1f m" % target_depth_m, 10, PHOSPHOR_DIM)
	_draw_phosphor_text(fnt, Vector2(x0 + 4.0, bottom_y - 14.0), "LİM  %.0f m" % crush_depth_m, 10, ALERT_RED if danger_depth else PHOSPHOR_DIM)


func _draw_fighter_roll_arc(cx: float, cy_anchor: float, arc_r: float, fnt: Font) -> void:
	# Bottom-Center Banking Angle Scale (±45°): 5° short ticks, 15° long ticks + crisp triangle pointer!
	var arc_center := Vector2(cx, cy_anchor - arc_r * 0.42)
	var a_min: float = PI * 0.5 - deg_to_rad(45.0)
	var a_max: float = PI * 0.5 + deg_to_rad(45.0)
	draw_arc(arc_center + Vector2(1.0, 1.0), arc_r, a_min, a_max, 32, Color(0.0, 0.04, 0.02, 0.40), 2.3)
	draw_arc(arc_center, arc_r, a_min, a_max, 32, PHOSPHOR_DIM, 1.3)

	for b_deg in range(-45, 46, 5):
		var a: float = PI * 0.5 - deg_to_rad(float(b_deg))
		var is_major: bool = (abs(b_deg) % 15 == 0)
		var len_t: float = 11.0 if is_major else 5.5
		var p_in := arc_center + Vector2(cos(a), sin(a)) * arc_r
		var p_out := arc_center + Vector2(cos(a), sin(a)) * (arc_r + len_t)
		var col_t: Color = ALERT_RED if abs(b_deg) == 45 else PHOSPHOR
		_draw_hud_line(p_in, p_out, col_t, 1.7 if is_major else 1.1)

	# Moving Triangle Roll Pointer along bottom bank scale
	var r_ang: float = PI * 0.5 - deg_to_rad(clampf(roll_deg, -45.0, 45.0))
	var rad_dir := Vector2(cos(r_ang), sin(r_ang))
	var tan_dir := Vector2(-sin(r_ang), cos(r_ang))
	var tip := arc_center + rad_dir * (arc_r - 2.0)
	var base_c := arc_center + rad_dir * (arc_r - 12.0)
	var tri := PackedVector2Array([tip, base_c - tan_dir * 5.5, base_c + tan_dir * 5.5])
	draw_colored_polygon(tri, ALERT_RED if absf(roll_deg) > 25.0 else PHOSPHOR)
	_draw_phosphor_text(fnt, Vector2(cx - 18.0, arc_center.y + arc_r + 24.0), "%+03.0f°" % roll_deg, 10, PHOSPHOR_DIM)


func _draw_tether_alert_banner(sz: Vector2, y_top: float) -> void:
	if not tether_visible or (not tether_snag_active and tether_tension_ratio < 0.85):
		return
	var fnt: Font = ThemeDB.fallback_font
	var msg := "KABLO GERİLDİ   /   %d N" % roundi(tether_load_n)
	if tether_snag_active:
		msg = "KABLO SARILDI   /   %d°   /   %d N   •   Ters yönde çöz" % [roundi(tether_wrap_angle_deg), roundi(tether_load_n)]
	var bw := maxf(440.0, fnt.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 36.0)
	var bh: float = 34.0
	var br := Rect2(sz.x * 0.5 - bw * 0.5, maxf(54.0, y_top), bw, bh)
	_surface(br, Color(0.16, 0.03, 0.04, 0.88), 9, Color(ALERT_RED,.48))
	draw_string(fnt, Vector2(br.position.x, br.position.y + 23.0), msg, HORIZONTAL_ALIGNMENT_CENTER, bw, 16, Color("ffac94"))


func _draw_hud_line(a: Vector2, b: Vector2, col: Color, width: float) -> void:
	draw_line(a + Vector2(1.0, 1.0), b + Vector2(1.0, 1.0), Color(0.0, 0.04, 0.02, 0.45), width + 1.1, true)
	draw_line(a, b, col, width, true)


func _draw_phosphor_text(fnt: Font, pos: Vector2, txt: String, font_size: int, col: Color) -> void:
	# Subtle dark drop shadow guarantees razor clarity on sunlit OPEN_SEA AND dark abyssal depths!
	draw_string(fnt, pos + Vector2(1.0, 1.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0.0, 0.04, 0.02, 0.72))
	draw_string(fnt, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)


# ==============================================================================
# 3RD-PERSON CHASE PERIPHERAL HUD (Architectural Light-Gray Clean Telemetry)
# ==============================================================================
func _draw_compass_tape(sz: Vector2) -> void:
	var w: float = minf(480.0, sz.x * 0.36)
	var h: float = 42.0
	var x0: float = sz.x * 0.5 - w * 0.5
	var y0: float = 56.0
	var rect := Rect2(x0, y0, w, h)

	_surface(rect)

	var px_per_deg: float = w / 110.0
	var cx: float = x0 + w * 0.5
	var fnt: Font = ThemeDB.fallback_font

	var cardinals: Dictionary = {
		0: "K", 45: "KD", 90: "D", 135: "GD",
		180: "G", 225: "GB", 270: "B", 315: "KB",
	}

	var start_deg: int = int(floorf(heading_deg - 55.0))
	var end_deg: int = int(ceilf(heading_deg + 55.0))
	for d in range(start_deg, end_deg + 1):
		if d % 5 != 0:
			continue
		var diff: float = float(d) - heading_deg
		var px: float = cx + diff * px_per_deg
		if px < x0 + 6.0 or px > x0 + w - 6.0:
			continue
		var norm_d: int = posmod(d, 360)
		var is_major: bool = (norm_d % 15 == 0)
		var tick_len: float = 11.0 if is_major else 6.0
		var tick_col: Color = CockpitTheme.TEXT_PRIMARY if is_major else CockpitTheme.TEXT_MUTED
		draw_line(Vector2(px, y0 + h - tick_len - 4), Vector2(px, y0 + h - 4), tick_col, 1.4 if is_major else 1.0)
		if cardinals.has(norm_d):
			var lbl: String = str(cardinals[norm_d])
			var c_col: Color = CockpitTheme.RED_BRIGHT if norm_d == 0 else CockpitTheme.TEXT_PRIMARY
			draw_string(fnt, Vector2(px - 6.0 * float(lbl.length()) * 0.5, y0 + 18.0), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, c_col)
		elif norm_d % 30 == 0:
			draw_string(fnt, Vector2(px - 10.0, y0 + 17.0), "%03d" % norm_d, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, CockpitTheme.TEXT_SECONDARY)

	if waypoint_active and active_camera != null:
		var wp_rel: Vector3 = waypoint_world - active_camera.global_position
		if Vector2(wp_rel.x, wp_rel.z).length() > 0.5:
			var wp_heading: float = fposmod(rad_to_deg(atan2(wp_rel.x, -wp_rel.z)), 360.0)
			var bear_diff: float = _wrap_deg(wp_heading - heading_deg)
			var bx: float = clampf(cx + bear_diff * px_per_deg, x0 + 10.0, x0 + w - 10.0)
			var pts := PackedVector2Array([
				Vector2(bx, y0 + 4.0), Vector2(bx + 5.5, y0 + 9.5),
				Vector2(bx, y0 + 15.0), Vector2(bx - 5.5, y0 + 9.5),
			])
			draw_colored_polygon(pts, CockpitTheme.RED_BRIGHT)

	var box_r := Rect2(cx-28,y0+3,56,21)
	_surface(box_r,Color("973847"),8)
	draw_string(fnt,Vector2(box_r.position.x,y0+18),format_heading_deg(heading_deg),HORIZONTAL_ALIGNMENT_CENTER,56,13,CockpitTheme.TEXT_ON_DARK)


func _draw_virtual_horizon(sz: Vector2) -> void:
	var cx: float = sz.x * 0.5
	var cy: float = sz.y * 0.48
	var roll_rad: float = deg_to_rad(roll_deg)
	var right_v := Vector2(cos(roll_rad), sin(roll_rad))
	var up_v := Vector2(-sin(roll_rad), cos(roll_rad))
	var px_per_deg: float = 3.8
	var fnt: Font = ThemeDB.fallback_font

	var horizon_col := Color(0.14, 0.17, 0.19, 0.76)
	var h_center: Vector2 = Vector2(cx, cy) + up_v * (pitch_deg * px_per_deg)
	draw_line(h_center - right_v * 118.0, h_center - right_v * 26.0, horizon_col, 2.0)
	draw_line(h_center + right_v * 26.0, h_center + right_v * 118.0, horizon_col, 2.0)
	draw_line(h_center - right_v * 118.0, h_center - right_v * 118.0 + up_v * 7.0, horizon_col, 1.6)
	draw_line(h_center + right_v * 118.0, h_center + right_v * 118.0 + up_v * 7.0, horizon_col, 1.6)

	for p_deg in [-30, -20, -10, 10, 20, 30]:
		var rung_c: Vector2 = Vector2(cx, cy) + up_v * ((pitch_deg - float(p_deg)) * px_per_deg)
		if rung_c.distance_to(Vector2(cx, cy)) > 145.0:
			continue
		var rw: float = 44.0 if abs(p_deg) == 20 else 30.0
		var col_r := Color(0.14, 0.20, 0.18, 0.62) if p_deg > 0 else Color(0.76, 0.16, 0.20, 0.68)
		draw_line(rung_c - right_v * rw, rung_c - right_v * 14.0, col_r, 1.5)
		draw_line(rung_c + right_v * 14.0, rung_c + right_v * rw, col_r, 1.5)
		draw_string(fnt, rung_c + right_v * (rw + 5.0) + Vector2(0.0, 4.0), "%+d" % p_deg, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col_r)

	var arc_r: float = 132.0
	draw_arc(Vector2(cx, cy), arc_r, -PI * 0.5 - deg_to_rad(45.0), -PI * 0.5 + deg_to_rad(45.0), 26, Color(0.18, 0.22, 0.24, 0.48), 1.4)
	for b_deg in [-45, -30, -15, 0, 15, 30, 45]:
		var a: float = -PI * 0.5 + deg_to_rad(float(b_deg))
		var p_in := Vector2(cx, cy) + Vector2(cos(a), sin(a)) * (arc_r - 5.0)
		var p_out := Vector2(cx, cy) + Vector2(cos(a), sin(a)) * (arc_r + (3.0 if b_deg == 0 else 1.0))
		draw_line(p_in, p_out, CockpitTheme.RED_BRIGHT if abs(b_deg) == 45 else Color(0.18, 0.22, 0.24, 0.72), 1.4)
	var roll_ptr_ang: float = -PI * 0.5 + deg_to_rad(clampf(roll_deg, -45.0, 45.0))
	var ptr_tip := Vector2(cx, cy) + Vector2(cos(roll_ptr_ang), sin(roll_ptr_ang)) * (arc_r - 2.0)
	draw_circle(ptr_tip, 4.0, CockpitTheme.RED_BRIGHT if absf(roll_deg) > 25.0 else CockpitTheme.TEXT_PRIMARY)

	var ret_col := CockpitTheme.RED_BRIGHT
	draw_line(Vector2(cx - 20.0, cy), Vector2(cx - 8.0, cy), ret_col, 2.2)
	draw_line(Vector2(cx - 8.0, cy), Vector2(cx, cy + 7.0), ret_col, 2.2)
	draw_line(Vector2(cx, cy + 7.0), Vector2(cx + 8.0, cy), ret_col, 2.2)
	draw_line(Vector2(cx + 8.0, cy), Vector2(cx + 20.0, cy), ret_col, 2.2)
	draw_circle(Vector2(cx, cy), 2.0, CockpitTheme.TEXT_PRIMARY)

	if max_esc_temp_c > 78.0:
		draw_string(fnt, Vector2(cx - 68.0, cy - 144.0), "⚠ ESC ISINMA: %.0f°C" % max_esc_temp_c, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, CockpitTheme.RED_BRIGHT)


func _draw_depth_tape(sz: Vector2) -> void:
	var w: float = 76.0
	var h: float = 250.0
	var x0: float = sz.x - w - 20.0
	var y0: float = sz.y * 0.48 - h * 0.5
	var rect := Rect2(x0, y0, w, h)

	_surface(rect.grow_individual(4,20,4,37))

	var cy: float = y0 + h * 0.5
	var px_per_m: float = 24.0
	var fnt: Font = ThemeDB.fallback_font
	draw_string(fnt, Vector2(x0 + 10.0, y0 - 5.0), "DERİNLİK", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, CockpitTheme.TEXT_PRIMARY)

	var min_d: int = maxi(0, int(floorf(depth_m - 5.0)))
	var max_d: int = int(ceilf(depth_m + 5.0))
	for dm_i in range(min_d * 2, max_d * 2 + 1):
		var dm: float = float(dm_i) * 0.5
		var py: float = cy + (dm - depth_m) * px_per_m
		if py < y0 + 8.0 or py > y0 + h - 8.0 or absf(py-cy) < 18.0:
			continue
		var is_int: bool = (dm_i % 2 == 0)
		var danger: bool = dm >= crush_depth_m * 0.85
		var tick_w: float = 14.0 if is_int else 7.0
		var t_col: Color = CockpitTheme.RED_BRIGHT if danger else CockpitTheme.TEXT_SECONDARY
		draw_line(Vector2(x0, py), Vector2(x0 + tick_w, py), t_col, 1.3 if is_int else 1.0)
		if is_int:
			draw_string(fnt, Vector2(x0 + 18.0, py + 4.0), "%dm" % int(dm), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, t_col)

	if flight_mode == FlightController.Mode.DEPTH_HOLD or flight_mode == FlightController.Mode.POS_HOLD or flight_mode == FlightController.Mode.ALTITUDE_HOLD:
		var ty: float = clampf(cy + (target_depth_m - depth_m) * px_per_m, y0 + 6.0, y0 + h - 6.0)
		var bug := PackedVector2Array([
			Vector2(x0 - 2.0, ty), Vector2(x0 + 10.0, ty - 5.0), Vector2(x0 + 10.0, ty + 5.0)
		])
		draw_colored_polygon(bug, CockpitTheme.RED_BRIGHT)

	var cbox := Rect2(x0 - 10.0,cy-13,90,26)
	_surface(cbox,Color("a43742") if depth_m >= crush_depth_m*.85 else Color("8e3742"),9)
	draw_string(fnt,Vector2(cbox.position.x,cy+5),"%.2f m" % depth_m,HORIZONTAL_ALIGNMENT_CENTER,cbox.size.x,13,CockpitTheme.TEXT_ON_DARK)

	var v_box := Rect2(x0 - 4, y0 + h + 3, w + 8, 32)
	draw_string(fnt, Vector2(v_box.position.x + 5.0, y0 + h + 16.0), "V/S %+.2f m/s" % velocity_local.y, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, CockpitTheme.TEXT_PRIMARY)
	draw_string(fnt, Vector2(v_box.position.x + 5.0, y0 + h + 30.0), "LİM: %.0fm" % crush_depth_m, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, CockpitTheme.RED_BRIGHT if depth_m > crush_depth_m * 0.8 else CockpitTheme.TEXT_SECONDARY)


func _draw_altimeter_speed_tape(sz: Vector2) -> void:
	var x0 := 20.0
	var fnt := ThemeDB.fallback_font
	var panel_y := sz.y * 0.48 - 44.0
	if altimeter_m >= 0.0:
		panel_y = sz.y * .48 + 101.0
		_draw_altimeter_tape(x0,panel_y - 222,fnt)
	var show_graph := bathy_profile.size() >= 4
	_surface(Rect2(x0,panel_y,122,105 if show_graph else 57))
	draw_string(fnt,Vector2(x0+10,panel_y+16),"HIZ    %.2f m/s" % speed_mps,HORIZONTAL_ALIGNMENT_LEFT,-1,11,CockpitTheme.TEXT_SECONDARY)
	draw_string(fnt,Vector2(x0+10,panel_y+34),"%.1f km/h" % (speed_mps * 3.6),HORIZONTAL_ALIGNMENT_LEFT,-1,15,CockpitTheme.TEXT_PRIMARY)
	draw_string(fnt,Vector2(x0+10,panel_y+49),"Gimbal   %+.0f°" % fpv_tilt_deg,HORIZONTAL_ALIGNMENT_LEFT,-1,11,CockpitTheme.TEXT_SECONDARY)

	if show_graph:
		var br := Rect2(x0+6,panel_y+55,110,45)
		draw_string(fnt,br.position+Vector2(4,12),"BATİMETRİ   15 m",HORIZONTAL_ALIGNMENT_LEFT,-1,10,CockpitTheme.TEXT_SECONDARY)
		var pts := PackedVector2Array()
		var n: int = bathy_profile.size()
		for i in range(n):
			var px: float = br.position.x + 4.0 + (float(i) / float(n - 1)) * (br.size.x - 8.0)
			var frac_h: float = clampf(bathy_profile[i] / 10.0, 0.0, 1.0)
			var py: float = br.position.y + 14.0 + frac_h * (br.size.y - 18.0)
			pts.append(Vector2(px, py))
		draw_polyline(pts, CockpitTheme.GREEN_BRIGHT, 1.8,true)
		draw_circle(pts[0], 2.5, CockpitTheme.RED_BRIGHT,true,-1,true)


func _draw_altimeter_tape(x0: float, y0: float, fnt: Font) -> void:
	var w := 76.0
	var h := 209.0
	var rect := Rect2(x0, y0, w+8, h)
	_surface(rect.grow_individual(0,20,0,0))
	draw_string(fnt,Vector2(x0+10,y0-5),"DİP ALTIM.",HORIZONTAL_ALIGNMENT_LEFT,-1,10,CockpitTheme.TEXT_PRIMARY)

	var prox_frac: float = (1.0 - clampf(altimeter_m / 12.0, 0.0, 1.0))
	if prox_frac > 0.02:
		var bar_h: float = (h - 16.0) * prox_frac
		var p_col := Color(0.11, 0.54, 0.35, 0.32)
		if altimeter_m < 1.8:
			p_col = Color(0.80, 0.16, 0.20, 0.55)
		elif altimeter_m < 3.5:
			p_col = Color(0.78, 0.48, 0.10, 0.42)
		_surface(Rect2(x0+8,y0+h-8-bar_h,8,bar_h),p_col,4)

	for m_i in range(0, 13, 2):
		if m_i == 6:
			continue
		var py: float = y0 + h - (float(m_i) / 12.0) * (h - 16.0) - 8.0
		draw_line(Vector2(x0 + w - 12.0, py), Vector2(x0 + w, py), CockpitTheme.TEXT_MUTED, 1.1)
		draw_string(fnt, Vector2(x0 + 22.0, py + 4.0), "%dm" % m_i, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, CockpitTheme.TEXT_SECONDARY)

	var cy: float = y0 + h * 0.5
	var cbox := Rect2(x0,cy-13,90,26)
	_surface(cbox,Color("a43742") if altimeter_m < 1.8 else DiveStyle.READOUT,9)
	draw_string(fnt,Vector2(x0,cy+5),"%.2f m" % altimeter_m,HORIZONTAL_ALIGNMENT_CENTER,90,13,CockpitTheme.TEXT_ON_DARK)


func _motor_panel(sz: Vector2) -> Rect2:
	return Rect2(Vector2((sz.x - MOTOR_SIZE.x)*.5,sz.y - 56 - MOTOR_SIZE.y),MOTOR_SIZE)


func _motor_positions() -> PackedVector2Array:
	# Space the two axes independently so a short hull stays readable.
	var extent := Vector2(.01,.01)
	for t in thrusters_cfg:
		var p := ROVConfig.get_thruster_pos_local(t)
		extent = extent.max(Vector2(absf(p.x),absf(p.z)))
	var points := PackedVector2Array()
	for i in thrusters_cfg.size():
		var t := thrusters_cfg[i]
		var p := ROVConfig.get_thruster_pos_local(t)
		var vertical := absf(ROVConfig.get_thruster_force_dir_local(t).y) > .65
		var offset := Vector2(p.x,p.z) / extent
		if quad_stern and i < 4:
			# Upper and lower stern pods share a plan-view footprint.
			offset = Vector2(signf(p.x)*(17 if p.y>0 else 48),32)
		elif absf(p.x) < .005:
			# Tandem tunnel thrusters along the centre of the torpedo hulls.
			offset = Vector2(0,signf(p.z)*(13 if vertical else 39))
		elif vertical:
			offset *= Vector2(30,19)
		else:
			offset *= Vector2(48,32)
		points.append(offset)
	return points


func _arrow(at: Vector2, direction: Vector2, length: float, ink: Color) -> void:
	var tip := at + direction*length
	var base := tip - direction*minf(4.5,length*.45)
	var wing := direction.orthogonal()*3.2
	draw_line(at,tip,ink,2.0,true)
	draw_polyline(PackedVector2Array([base+wing,tip,base-wing]),ink,2.0,true)


func _draw_thruster_schematic(sz: Vector2) -> void:
	var rect := _motor_panel(sz)
	var center := rect.position + Vector2(76,77)
	var fnt := ThemeDB.fallback_font
	_surface(rect,DiveStyle.PANEL,16)
	# A fixed overhead outline. The arrow at the bow distinguishes forward
	# from the instantaneous thrust vectors around the hull.
	_surface(Rect2(center-Vector2(35,45),Vector2(70,90)),Color("263e4ed9"),17,Color("7393a490"))
	for side in [-1,1]:
		_surface(Rect2(center+Vector2(side*30-3,-32),Vector2(6,64)),Color("84a8bd59"),3)
	draw_polyline(PackedVector2Array([center+Vector2(-6,-59),center+Vector2(0,-65),center+Vector2(6,-59)]),Color.WHITE,2,true)
	var offsets := _motor_positions()
	var failed := PackedStringArray()
	for i in thrusters_cfg.size():
		var t := thrusters_cfg[i]
		var dir := ROVConfig.get_thruster_force_dir_local(t)
		var pos := center + offsets[i]
		var vertical := absf(dir.y) > .65
		var num := str(int(t.get("motor_num",i+1)))
		var fault := bool(t.get("failed",false))
		var ink := VERTICAL if vertical else HORIZONTAL
		var u := thruster_actual[i] if i < thruster_actual.size() else 0.0
		# The physical force already includes reversal of the command,
		# ventilation and lost thrust. Motor orientation is in vehicle axes.
		if i < thruster_forces_n.size():
			var force := thruster_forces_n[i]
			var rating := float(t.get("max_thrust_fwd_kgf" if force >= 0 else "max_thrust_rev_kgf",5.0))
			u = clampf(force/maxf(.01,rating*ROVConfig.GRAVITY),-1,1)
		var active := not fault and absf(u) >= .02
		if fault:
			failed.append("M"+num)
			ink = CockpitTheme.RED_BRIGHT
		var fill := Color("762833") if fault else Color("0b1b28")
		var edge := ink if active or fault else Color(ink,.48)
		if vertical:
			_surface(Rect2(pos-Vector2(17,10),Vector2(34,20)),fill,9,edge)
		else:
			draw_circle(pos,10,fill,true,-1,true)
			draw_arc(pos,10,0,TAU,32,edge,1.5,true)
		var number_at := pos - Vector2(6 if vertical else 0,0)
		draw_string(fnt,number_at+Vector2(-10,4),num,HORIZONTAL_ALIGNMENT_CENTER,20,12,Color.WHITE if active or fault else Color("cedbe3"))
		if fault:
			var x := pos + (Vector2(8,0) if vertical else Vector2(-14 if offsets[i].x < 0 else 14,-9))
			draw_line(x-Vector2(3,3),x+Vector2(3,3),ink,2.3,true)
			draw_line(x-Vector2(-3,3),x+Vector2(-3,3),ink,2.3,true)
		elif vertical:
			var indicator := pos + Vector2(7,0)
			if active:
				var lift := Vector2.UP * signf(dir.y*u)
				var height := 8.0 + 5.0 * absf(u)
				_arrow(indicator-lift*height*.5,lift,height,ink)
			else:
				draw_line(indicator-Vector2(3,0),indicator+Vector2(3,0),edge,1.8,true)
		elif active:
			var thrust := Vector2(dir.x,dir.z).normalized()*signf(u)
			# Keep the shaft on the outside of the hull in both directions.
			var length := 9.0 + 10.0*absf(u)
			var start := 13.5 if offsets[i].dot(thrust) >= 0 else -13.5-length
			_arrow(pos + thrust*start,thrust,length,ink)
	var key := rect.position + Vector2(150,26)
	draw_string(fnt,key,"MOTOR",HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color("c4d7e0"))
	for j in 2:
		var item := key+Vector2(0,24+j*23)
		draw_circle(item+Vector2(4,-4),3.5,HORIZONTAL if j==0 else VERTICAL,true,-1,true)
		draw_string(fnt,item+Vector2(15,0),"Yatay" if j==0 else "Dikey",HORIZONTAL_ALIGNMENT_LEFT,-1,11,CockpitTheme.TEXT_PRIMARY)
	if not failed.is_empty():
		var label := failed[0]+" arıza" if failed.size()==1 else "%d arıza" % failed.size()
		draw_string(fnt,key+Vector2(0,70),label,HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color("ff9792"))
	if current_speed_mps > .05:
		var angle := deg_to_rad(current_dir_deg-heading_deg)
		var flow := Vector2(sin(angle),-cos(angle))
		_arrow(key+Vector2(6,93)-flow*7,flow,14,CockpitTheme.AMBER_WARN)
		draw_string(fnt,key+Vector2(18,97),"Akıntı",HORIZONTAL_ALIGNMENT_LEFT,-1,11,CockpitTheme.TEXT_SECONDARY)


func _draw_live_oscilloscope(sz: Vector2) -> void:
	var w: float = 340.0
	var h: float = 128.0
	var x0: float = 16.0
	var y0: float = 56.0
	var rect := Rect2(x0, y0, w, h)

	_surface(rect)

	var fnt: Font = ThemeDB.fallback_font
	draw_string(fnt, Vector2(x0 + 8.0, y0 + 14.0), "CANLI TELEMETRİ OSİLOSKOPU [O]", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, CockpitTheme.TEXT_PRIMARY)
	draw_string(fnt, Vector2(x0 + 8.0, y0 + 26.0), "Yeşil: Derinlik(m) | Kırmızı: Güç(W) | Koyu Gri: Hız(m/s)", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.TEXT_SECONDARY)

	var plot := Rect2(x0 + 8.0, y0 + 32.0, w - 16.0, h - 40.0)
	_surface(plot,Color("0c1e2a"),8)
	for gy in range(1, 4):
		var py: float = plot.position.y + plot.size.y * (float(gy) / 4.0)
		draw_line(Vector2(plot.position.x, py), Vector2(plot.position.x + plot.size.x, py), Color(0.34, 0.37, 0.42, 0.85), 1.0)

	var n: int = telemetry_history.size()
	if n < 2:
		return

	var pts_d := PackedVector2Array()
	var pts_p := PackedVector2Array()
	var pts_v := PackedVector2Array()
	for i in range(n):
		var s: Dictionary = telemetry_history[i]
		var px: float = plot.position.x + (float(i) / float(maxi(1, n - 1))) * plot.size.x
		var d_norm: float = clampf(float(s.get("depth", 0.0)) / 35.0, 0.0, 1.0)
		var p_norm: float = clampf(float(s.get("power_w", 0.0)) / 650.0, 0.0, 1.0)
		var v_norm: float = clampf(float(s.get("speed", 0.0)) / 3.0, 0.0, 1.0)
		pts_d.append(Vector2(px, plot.position.y + plot.size.y - d_norm * plot.size.y))
		pts_p.append(Vector2(px, plot.position.y + plot.size.y - p_norm * plot.size.y))
		pts_v.append(Vector2(px, plot.position.y + plot.size.y - v_norm * plot.size.y))

	draw_polyline(pts_d, CockpitTheme.GREEN_BRIGHT, 1.8)
	draw_polyline(pts_p, CockpitTheme.RED_BRIGHT, 1.6)
	draw_polyline(pts_v, CockpitTheme.TEXT_PRIMARY, 1.2)


func _draw_ar_waypoint(sz: Vector2) -> void:
	if active_camera == null or not is_instance_valid(active_camera):
		return
	var fnt: Font = ThemeDB.fallback_font
	var dist: float = active_camera.global_position.distance_to(waypoint_world)
	var behind: bool = active_camera.is_position_behind(waypoint_world)
	var sp: Vector2 = active_camera.unproject_position(waypoint_world)
	if behind:
		sp = Vector2(sz.x - sp.x, sz.y - 40.0)

	var margin_l: float = 110.0
	var lbl_w: float = clampf(float(waypoint_label.length()) * 6.8 + 16.0, 74.0, 220.0)
	var margin_r: float = 118.0 + lbl_w + 18.0
	var clamped := Vector2(clampf(sp.x, margin_l, maxf(margin_l + 40.0, sz.x - margin_r)), clampf(sp.y, 105.0, sz.y - 84.0))
	if not fpv_fighter_mode:
		var panel := _motor_panel(sz)
		if panel.intersects(Rect2(clamped - Vector2(12,15),Vector2(lbl_w+25,32))):
			var left := panel.position.x - lbl_w - 22
			var right := panel.end.x + 22
			clamped.x = left if absf(left - clamped.x) < absf(right - clamped.x) else right
	var col := ALERT_RED if fpv_fighter_mode else CockpitTheme.RED_BRIGHT
	var lbl_col := PHOSPHOR if fpv_fighter_mode else CockpitTheme.GREEN_BRIGHT
	var pts := PackedVector2Array([
		clamped + Vector2(0, -11), clamped + Vector2(11, 0),
		clamped + Vector2(0, 11), clamped + Vector2(-11, 0),
	])
	draw_polyline(pts + PackedVector2Array([pts[0]]), col, 2.0)
	draw_circle(clamped, 2.5, lbl_col)
	var pill := Rect2(clamped.x + 12.0, clamped.y - 14.0, lbl_w, 30.0)
	_surface(pill, Color(0.05, 0.07, 0.08, 0.78), 9, Color(col,.48))
	draw_string(fnt, clamped + Vector2(17.0, -2.0), "%s" % waypoint_label, HORIZONTAL_ALIGNMENT_LEFT, lbl_w - 8.0, 11, Color(1.0, 0.42, 0.38) if not fpv_fighter_mode else col)
	draw_string(fnt, clamped + Vector2(17.0, 12.0), "%.1f m" % dist, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, lbl_col)


func _draw_operational_overlays(sz: Vector2) -> void:
	var fnt: Font = ThemeDB.fallback_font
	var y_stack := 56.0 if fpv_fighter_mode else 105.0
	if not arm_controls.is_empty():
		y_stack = 98.0
	elif not arm_hint.is_empty():
		y_stack += 36.0
	if tether_visible and (tether_snag_active or tether_tension_ratio >= 0.85):
		_draw_tether_alert_banner(sz, y_stack)
		y_stack += 40.0

	# 1) Critical Water Leak Alarm (💧 LEAK SENSOR) / Pressure Creak / ESC Burn / BMS
	if leak_detected:
		var lw: float = 420.0
		var lr := Rect2(sz.x * 0.5 - lw * 0.5, y_stack, lw, 26.0)
		_surface(lr, Color(0.24, 0.02, 0.04, 0.92), 9, Color(ALERT_RED,.48))
		draw_string(fnt, Vector2(lr.position.x, lr.position.y + 18.0), "💧 LEAK SENSOR — SIZINTI +%0.2f kg — TMS BAKIMINA DÖN!" % leak_water_kg, HORIZONTAL_ALIGNMENT_CENTER, lw, 12, ALERT_RED)
		y_stack += 30.0
	elif pressure_warning:
		var pw_r := Rect2(sz.x * 0.5 - 200.0, y_stack, 400.0, 24.0)
		_surface(pw_r, Color(0.20, 0.10, 0.02, 0.88), 9, Color(WARN_AMBER,.48))
		draw_string(fnt, Vector2(pw_r.position.x, pw_r.position.y + 16.0), "⚠ BASINÇ UYARISI  ·  %.0f / %.0f m  ·  %%%.0f  ·  Yükselin" % [depth_m, crush_depth_m, 100.0 * depth_m / maxf(1.0, crush_depth_m)], HORIZONTAL_ALIGNMENT_CENTER, 400.0, 11, WARN_AMBER)
		y_stack += 28.0
	if esc_burned_count > 0:
		var eb_r := Rect2(sz.x * 0.5 - 200.0, y_stack, 400.0, 24.0)
		_surface(eb_r, Color(0.24, 0.03, 0.03, 0.90), 9, Color(ALERT_RED,.48))
		draw_string(fnt, Vector2(eb_r.position.x, eb_r.position.y + 16.0), "🔥 %d× ESC KARTI YANDI (KALICI DEVRE DIŞI — [H])" % esc_burned_count, HORIZONTAL_ALIGNMENT_CENTER, 400.0, 11, ALERT_RED)
		y_stack += 28.0

	# 2) Dynamic Hazard / Ghost Net / Regional Damage Alert Banner
	var top_warn: String = hazard_warning_text if not hazard_warning_text.is_empty() else damage_alert_text
	# Keep the numeric pressure banner. The periodic creak event remains in the damage log.
	if pressure_warning and not leak_detected and top_warn.begins_with(DamageSystem.PRESSURE_EVENT):
		top_warn = ""
	if not top_warn.is_empty():
		var dw: float = 460.0
		var dr := Rect2(sz.x * 0.5 - dw * 0.5, y_stack, dw, 25.0)
		_surface(dr, Color(0.16, 0.06, 0.04, 0.88), 9, Color(WARN_AMBER,.48))
		draw_string(fnt, Vector2(dr.position.x, dr.position.y + 17.0), top_warn, HORIZONTAL_ALIGNMENT_CENTER, dw, 11, WARN_AMBER)
		y_stack += 29.0

	# 3) Inspection Photo Certification Feedback or Tool Action Status Toast
	var toast_txt: String = photo_feedback_text if not photo_feedback_text.is_empty() else tool_status_text
	if not toast_txt.is_empty():
		var tw: float = clampf(float(toast_txt.length()) * 7.2 + 36.0, 440.0, sz.x - 160.0)
		var ty := sz.y - 92.0 if fpv_fighter_mode or not arm_controls.is_empty() else _motor_panel(sz).position.y - 35
		var tr := Rect2(sz.x * 0.5 - tw * 0.5, ty, tw, 26.0)
		var ok_c: Color = PHOSPHOR if (photo_feedback_ok or toast_txt.begins_with("✔") or toast_txt.begins_with("🎈") or toast_txt.begins_with("🌡")) else WARN_AMBER
		_surface(tr, Color(0.06, 0.09, 0.08, 0.88), 9, Color(ok_c,.48))
		draw_string(fnt, Vector2(tr.position.x, tr.position.y + 17.0), toast_txt, HORIZONTAL_ALIGNMENT_CENTER, tw, 11, ok_c)

	# 4) TMS / Catamaran Maintenance Zone Prompt & 3s Repair Progress Bar
	if maintenance_available or maintenance_progress_01 > 0.01:
		var mw: float = 380.0
		var mr := Rect2(sz.x * 0.5 - mw * 0.5, sz.y * 0.65, mw, 32.0)
		_surface(mr,Color("0d241bec"),10,Color(PHOSPHOR,.55))
		if maintenance_progress_01 > 0.01:
			_surface(Rect2(mr.position.x + 2.0, mr.position.y + 2.0, (mw - 4.0) * clampf(maintenance_progress_01, 0.0, 1.0), 28.0), Color(0.14, 0.64, 0.38, 0.65), 8)
		var mtxt: String = "🔧 BAKIM & ONARIM + BATARYA ŞARJ (%%%d)" % int(roundf(maintenance_progress_01 * 100.0)) if maintenance_progress_01 > 0.01 else "[H] BAKIM & ONARIM + BATARYA ŞARJ (3 sn)"
		draw_string(fnt, Vector2(mr.position.x, mr.position.y + 21.0), mtxt, HORIZONTAL_ALIGNMENT_CENTER, mw, 12, PHOSPHOR)

	# 5) Continuous Tool Progress Bar (Lift Bag Inflation / Brush Scrub / Thermal Probe 3s Hold)
	if tool_progress_01 > 0.01:
		var pw: float = 260.0
		var bar_y := sz.y * .77 if fpv_fighter_mode else _motor_panel(sz).position.y-93
		var pr := Rect2(sz.x * 0.5 - pw * 0.5,bar_y,pw,14.0)
		_surface(pr,Color("0b202bdc"),7,Color(PHOSPHOR,.6))
		_surface(Rect2(pr.position.x + 2.0, pr.position.y + 2.0, (pw - 4.0) * clampf(tool_progress_01, 0.0, 1.0), 10.0), PHOSPHOR, 5)


func _arm_band(sz: Vector2, y: float, text: String, width: float, color: Color) -> void:
	var fnt := ThemeDB.fallback_font
	var w := minf(sz.x - 20, width)
	var r := Rect2((sz.x - w) * 0.5, y, w, 28)
	_surface(r,Color("061924ef"),10,Color(color,.4))
	var fs := clampi(int(14 * (w-14) / maxf(fnt.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x,1)),10,14)
	draw_string(fnt, r.position + Vector2(0,19), text, HORIZONTAL_ALIGNMENT_CENTER, w, fs, color)


func _draw_arm_view(sz: Vector2) -> void:
	var color := WARN_AMBER if arm_blocked else (Color("69ffb4") if arm_ready else Color("89e7fe"))
	_arm_band(sz, 62, arm_controls, 800, Color("d3eaf8"))
	_arm_band(sz, sz.y - 142, arm_status, minf(660, sz.x * .59), color)
	if not is_instance_valid(active_camera) or active_camera.is_position_behind(arm_tip):
		return
	var p := active_camera.unproject_position(arm_tip)
	draw_arc(p, 12, 0, TAU, 32, Color("031a2a"), 4, true)
	draw_arc(p, 12, 0, TAU, 32, color, 2, true)
	if arm_target.is_finite() and not active_camera.is_position_behind(arm_target):
		var dest := active_camera.unproject_position(arm_target)
		draw_dashed_line(p, dest, color, 1.5, 5.0)
		draw_arc(dest, 7, 0, TAU, 24, Color("ffd377"), 2, true)


func _draw_interact_prompt(sz: Vector2) -> void:
	if interact_prompt.is_empty():
		return
	var fnt: Font = ThemeDB.fallback_font
	var pw: float = 360.0
	var ph: float = 30.0
	var px: float = sz.x * 0.5 - pw * 0.5
	var py: float = sz.y * 0.715
	if not fpv_fighter_mode:
		py = minf(py,_motor_panel(sz).position.y - 72)
	var r := Rect2(px, py, pw, ph)
	_surface(r, CockpitTheme.BG_CHARCOAL, 9, Color(ALERT_RED if fpv_fighter_mode else CockpitTheme.RED_BRIGHT,.48))
	draw_string(fnt, Vector2(r.position.x, py + 20.0), interact_prompt, HORIZONTAL_ALIGNMENT_CENTER, pw, 12, CockpitTheme.TEXT_ON_DARK)


static func format_heading_deg(deg: float) -> String:
	return "%03d°" % (int(round(fposmod(deg, 360.0))) % 360)


static func horizon_right_vec(r_deg: float) -> Vector2:
	var roll_rad: float = deg_to_rad(r_deg)
	return Vector2(cos(roll_rad), sin(roll_rad))


static func _wrap_deg(a: float) -> float:
	var r: float = fmod(a + 180.0, 360.0)
	if r < 0.0:
		r += 360.0
	return r - 180.0
