extends Node

## Complete ArduSub 4.1 MAVLink v2 (0xFD) / v1 (0xFE) UDP Stack for QGroundControl & BlueOS Cockpit:
##   Outbound Telemetry:
##     - HEARTBEAT (#0 @ 1Hz)              : MAV_TYPE_SUBMARINE(12), ARDUPILOTMEGA(3), ArduSub modes
##     - SYS_STATUS (#1 @ 2Hz)             : Sensors bitmasks, load, mV, cA, %
##     - SYSTEM_TIME (#2 @ 1Hz)            : Unix usec + boot ms
##     - GPS_RAW_INT (#24 @ 2Hz)           : Subsea USBL simulated GPS fix
##     - SCALED_PRESSURE (#29 @ 5Hz)       : Surface baro hPa & temp
##     - ATTITUDE (#30 @ 20Hz)             : Roll, Pitch, Yaw (rad) + body rates
##     - LOCAL_POSITION_NED (#32 @ 10Hz)   : Local NED position & velocity (m, m/s)
##     - GLOBAL_POSITION_INT (#33 @ 5Hz)   : Lat/Lon/Alt/RelAlt/Vel/Heading
##     - SERVO_OUTPUT_RAW (#36 @ 10Hz)     : 16-ch PWM (1..8 thrusters, 9 lights, 10 gripper, 11 gimbal, 12 lasers)
##     - RC_CHANNELS (#65 @ 10Hz)          : Active pilot/GCS 18-ch RC view
##     - VFR_HUD (#74 @ 10Hz)              : Airspeed, groundspeed, -depth_m, climb, heading, throttle%
##     - DISTANCE_SENSOR (#132 @ 10Hz)     : Mounted Ping1D altimeter (id=0) & mounted laser/sonar (id=1)
##     - SCALED_PRESSURE2 (#137 @ 10Hz)    : Bar30 water pressure (hPa) & water temp (cdegC)
##     - BATTERY_STATUS (#147 @ 2Hz)       : Voltages, current, consumed mAh, remaining %
##     - HOME_POSITION (#242 @ 0.5Hz)      : Launch origin Lat/Lon/Alt
##     - NAMED_VALUE_FLOAT (#251 @ 5Hz)    : CamTilt, Lights1, PilotGain, TethTens, ESC_Temp
##     - MOUNT_ORIENTATION (#265 @ 5Hz)    : Live FPV gimbal angles
##     - STATUSTEXT (#253 event)           : Alerts, mode changes, arm/disarm, calibration, ops
##     - CAMERA_INFORMATION (#259) / VIDEO_STREAM_INFORMATION (#269) on MAV_COMP_ID_CAMERA (100)
##   Inbound GCS Controls & Protocols:
##     - Full Parameter Server (#20, #21, #23 -> #22) via MAVLinkParams (~60 ArduSub params)
##     - Mission / Fence / Rally Protocol (#43, #44, #40, #51, #73, #45, #47, #42, #46)
##     - MANUAL_CONTROL (#69) 6-DoF + MAVLink v2 extensions + full ArduSub BTN0..15 / SFUNCTION
##     - RC_CHANNELS_OVERRIDE (#70) 1..11 ch + release
##     - Guided Map Target (#84, #86, CMD 192 DO_REPOSITION)
##     - COMMAND_LONG (#76) & COMMAND_INT (#75): ARM(400), MODE(176), MOTOR_TEST(209), MOUNT(205, 1000),
##       SERVO(183), GRIPPER(211), PHOTO(2000, 203), CAL(241), REBOOT(246), MSG_INT(511, 512, 520, 66)

signal gcs_arm_requested(arm: bool)
signal gcs_mode_requested(mode_id: int)
signal gcs_mount_tilt_requested(tilt_deg: float)
signal gcs_servo_requested(channel: int, pwm_us: int)
signal gcs_motor_test_requested(motor_idx: int, throttle_norm: float, duration_sec: float)
signal gcs_gripper_requested(action_id: int) # 0=open/release, 1=close/grab, 2=toggle
signal gcs_button_action_requested(action_code: int)
signal gcs_photo_requested()
signal gcs_reboot_requested()
signal gcs_param_changed(param_id: String, new_val: float)
signal gcs_activity_detected()
signal gcs_connection_changed(connected: bool)

const MAVLINK_V2_STX: int = 0xFD
const MAVLINK_V1_STX: int = 0xFE

const SYS_ID: int = 1
const COMP_ID: int = 1 # MAV_COMP_ID_AUTOPILOT1
const COMP_ID_CAMERA: int = 100

const HOME_LAT_DEG: float = 36.1950000
const HOME_LON_DEG: float = 29.6380000

const MSG_HEARTBEAT: int = 0
const MSG_SYS_STATUS: int = 1
const MSG_SYSTEM_TIME: int = 2
const MSG_SET_MODE: int = 11
const MSG_PARAM_REQUEST_READ: int = 20
const MSG_PARAM_REQUEST_LIST: int = 21
const MSG_PARAM_VALUE: int = 22
const MSG_PARAM_SET: int = 23
const MSG_GPS_RAW_INT: int = 24
const MSG_SCALED_PRESSURE: int = 29
const MSG_ATTITUDE: int = 30
const MSG_LOCAL_POSITION_NED: int = 32
const MSG_GLOBAL_POSITION_INT: int = 33
const MSG_SERVO_OUTPUT_RAW: int = 36
const MSG_MISSION_REQUEST: int = 40
const MSG_MISSION_CURRENT: int = 42
const MSG_MISSION_REQUEST_LIST: int = 43
const MSG_MISSION_COUNT: int = 44
const MSG_MISSION_CLEAR_ALL: int = 45
const MSG_MISSION_ITEM_REACHED: int = 46
const MSG_MISSION_ACK: int = 47
const MSG_MISSION_REQUEST_INT: int = 51
const MSG_RC_CHANNELS: int = 65
const MSG_REQUEST_DATA_STREAM: int = 66
const MSG_MANUAL_CONTROL: int = 69
const MSG_RC_CHANNELS_OVERRIDE: int = 70
const MSG_MISSION_ITEM_INT: int = 73
const MSG_VFR_HUD: int = 74
const MSG_COMMAND_INT: int = 75
const MSG_COMMAND_LONG: int = 76
const MSG_COMMAND_ACK: int = 77
const MSG_SET_POSITION_TARGET_LOCAL_NED: int = 84
const MSG_SET_POSITION_TARGET_GLOBAL_INT: int = 86
const MSG_DISTANCE_SENSOR: int = 132
const MAV_DISTANCE_SENSOR_ULTRASOUND := 1
const MAV_SENSOR_ROTATION_PITCH_90 := 24
const MAV_SENSOR_ROTATION_PITCH_270 := 25
const MAV_SENSOR_ROTATION_CUSTOM := 100
const MSG_SCALED_PRESSURE2: int = 137
const MSG_BATTERY_STATUS: int = 147
const MSG_AUTOPILOT_VERSION: int = 148
const MSG_HOME_POSITION: int = 242
const MSG_NAMED_VALUE_FLOAT: int = 251
const MSG_STATUSTEXT: int = 253
const MSG_CAMERA_INFORMATION: int = 259
const MSG_MOUNT_ORIENTATION: int = 265
const MSG_VIDEO_STREAM_INFORMATION: int = 269

const CRC_EXTRA: Dictionary = {
	0: 50,
	1: 124,
	2: 137,
	11: 89,
	20: 214,
	21: 159,
	22: 220,
	23: 168,
	24: 24,
	29: 115,
	30: 39,
	32: 185,
	33: 104,
	36: 222,
	40: 230,
	42: 28,
	43: 132,
	44: 221,
	45: 232,
	46: 11,
	47: 153,
	51: 196,
	65: 118,
	66: 148,
	69: 243,
	70: 124,
	73: 38,
	74: 20,
	75: 158,
	76: 152,
	77: 143,
	84: 143,
	86: 5,
	132: 85,
	137: 195,
	147: 154,
	148: 178,
	242: 104,
	251: 170,
	253: 83,
	259: 92,
	265: 26,
	269: 109,
}

const MAV_CMD_DO_SET_MODE: int = 176
const MAV_CMD_DO_SET_SERVO: int = 183
const MAV_CMD_DO_REPOSITION: int = 192
const MAV_CMD_IMAGE_STOP_CAPTURE: int = 2001
const MAV_CMD_DO_DIGICAM_CONTROL: int = 203
const MAV_CMD_DO_MOUNT_CONTROL: int = 205
const MAV_CMD_DO_MOTOR_TEST: int = 209
const MAV_CMD_DO_GRIPPER: int = 211
const MAV_CMD_PREFLIGHT_CALIBRATION: int = 241
const MAV_CMD_PREFLIGHT_REBOOT_SHUTDOWN: int = 246
const MAV_CMD_MISSION_START: int = 300
const MAV_CMD_COMPONENT_ARM_DISARM: int = 400
const MAV_CMD_SET_MESSAGE_INTERVAL: int = 511
const MAV_CMD_REQUEST_MESSAGE: int = 512
const MAV_CMD_REQUEST_AUTOPILOT_CAPABILITIES: int = 520
const MAV_CMD_REQUEST_CAMERA_INFORMATION: int = 521
const MAV_CMD_DO_GIMBAL_MANAGER_PITCHYAW: int = 1000
const MAV_CMD_IMAGE_START_CAPTURE: int = 2000
const MAV_CMD_VIDEO_START_CAPTURE: int = 2500
const MAV_CMD_VIDEO_STOP_CAPTURE: int = 2501
const MAV_CMD_REQUEST_VIDEO_STREAM_INFORMATION: int = 2504

# Honest common.xml MAV_PROTOCOL_CAPABILITY mask (no FTP/BYTEWISE/TERRAIN/FLIGHT_TERM/COMPASS_CAL/FENCE/RALLY/SET_ATTITUDE_TARGET):
# PARAM_FLOAT(0x0002) | MISSION_INT(0x0004) | COMMAND_INT(0x0008) | SET_POSITION_TARGET_LOCAL_NED(0x0080) |
# SET_POSITION_TARGET_GLOBAL_INT(0x0100) | MAVLINK2(0x2000)
const CAP_HONEST: int = 0x0002 | 0x0004 | 0x0008 | 0x0080 | 0x0100 | 0x2000

const MAV_RESULT_ACCEPTED: int = 0
const MAV_RESULT_TEMPORARILY_REJECTED: int = 1
const MAV_RESULT_DENIED: int = 2
const MAV_RESULT_UNSUPPORTED: int = 3
const MAV_RESULT_FAILED: int = 4

const MAV_MISSION_ACCEPTED: int = 0

var params: MAVLinkParams = MAVLinkParams.new()

var enabled: bool = false
var gcs_host: String = "127.0.0.1"
var gcs_port: int = 14550
var local_bind_port: int = 14555

var gcs_connected: bool = false
var is_in_workshop: bool = false
var video_stream_active: bool = false
var arm_request_fn: Callable = Callable()  # (want_arm: bool) -> {"ok": bool, "result": int, "reason": String}
var mode_request_fn: Callable = Callable() # (mode_id: int) -> {"ok": bool, "result": int, "reason": String}
var packets_tx: int = 0
var packets_rx: int = 0
var crc_errors_rx: int = 0

# Live GCS MANUAL_CONTROL & RC_CHANNELS_OVERRIDE state
var manual_override_active: bool = false
var rc_override_active: bool = false
var gcs_surge: float = 0.0
var gcs_sway: float = 0.0
var gcs_heave: float = 0.0
var gcs_yaw: float = 0.0
var gcs_pitch: float = 0.0
var gcs_roll: float = 0.0
var gcs_buttons: int = 0
var roll_pitch_toggle_mode: bool = false
var rc_override_pwm: PackedInt32Array = PackedInt32Array()

# Stored Mission / Fence / Rally items keyed by mission_type (0=mission, 1=fence, 2=rally)
var missions: Dictionary = {0: [], 1: [], 2: []}

var _udp: PacketPeerUDP = PacketPeerUDP.new()
var _seq: int = 0
var _cam_seq: int = 0
var _boot_msec: int = 0
var _last_gcs_rx_sec: float = -99.0
var _last_manual_rx_sec: float = -99.0
var _last_rc_rx_sec: float = -99.0
var _sim_sec: float = 0.0

var _peers: Dictionary = {} # "ip:port" -> {"ip": String, "port": int, "last_sec": float}
var _param_stream_queue: Array[int] = []

var _mission_upload_active: bool = false
var _mission_upload_type: int = 0
var _mission_upload_expected: int = 0
var _mission_upload_buf: Array[Dictionary] = []

var _t_hb: float = 0.0
var _t_sys: float = 0.0
var _t_att: float = 0.0
var _t_vfr: float = 0.0
var _t_srv: float = 0.0
var _t_prs: float = 0.0
var _t_pos: float = 0.0
var _t_named: float = 0.0
var _t_cam: float = 0.0
var _cam_announced: bool = false
var _last_wp_sent: int = -1
var _last_reached_wp_sent: int = -1
var _home_world: Vector3 = Vector3.ZERO
var _wp_speed_mps: float = -1.0
var _wp_actions: Dictionary = {} # wp_idx -> Array[Dictionary]


func _ready() -> void:
	_boot_msec = Time.get_ticks_msec()
	rc_override_pwm.resize(18)
	rc_override_pwm.fill(0)


func _exit_tree() -> void:
	stop_bridge()


func start_bridge(host: String = "127.0.0.1", port: int = 14550, bind_port: int = 14555) -> bool:
	stop_bridge()
	gcs_host = host.strip_edges() if not host.strip_edges().is_empty() else "127.0.0.1"
	gcs_port = clampi(port, 1024, 65535)
	local_bind_port = bind_port

	var err: Error = _udp.bind(local_bind_port, "0.0.0.0")
	if err != OK and local_bind_port != 0:
		# Fallback to OS ephemeral port if default bind port is held
		local_bind_port = 0
		err = _udp.bind(0, "0.0.0.0")
	if err != OK:
		enabled = false
		return false

	_udp.set_dest_address(gcs_host, gcs_port)
	enabled = true
	gcs_connected = false
	manual_override_active = false
	rc_override_active = false
	_last_gcs_rx_sec = -99.0
	_last_manual_rx_sec = -99.0
	_last_rc_rx_sec = -99.0
	_peers.clear()
	_param_stream_queue.clear()
	_cam_announced = false
	_t_hb = 1.0 # Emit first HEARTBEAT immediately
	return true


func stop_bridge() -> void:
	enabled = false
	if _udp.is_bound():
		_udp.close()
	if gcs_connected:
		gcs_connected = false
		gcs_connection_changed.emit(false)
	manual_override_active = false
	rc_override_active = false
	_peers.clear()
	_param_stream_queue.clear()


func get_local_port() -> int:
	return _udp.get_local_port() if _udp.is_bound() else 0


func get_status_text() -> String:
	if not enabled:
		return "MAVLink: KAPALI"
	if gcs_connected:
		return "QGC/Cockpit: BAĞLI [%s:%d | L:%d]" % [gcs_host, gcs_port, get_local_port()]
	return "QGC/Cockpit: BEKLENİYOR (UDP %d -> %s:%d)" % [get_local_port(), gcs_host, gcs_port]


func is_gcs_driving() -> bool:
	return manual_override_active or rc_override_active


func has_gcs_stick_input() -> bool:
	return manual_override_active and (
		absf(gcs_surge) > 0.01 or absf(gcs_sway) > 0.01 or absf(gcs_heave) > 0.01 or
		absf(gcs_yaw) > 0.01 or absf(gcs_pitch) > 0.01 or absf(gcs_roll) > 0.01
	)


func get_mission_home_world() -> Vector3:
	return _home_world


func get_mission_speed_mps() -> float:
	return _wp_speed_mps


func get_mission_wp_actions() -> Dictionary:
	return _wp_actions


static func godot_body_to_frd(v: Vector3) -> Vector3:
	# Godot right-handed body (+X right, +Y up, -Z forward) -> Aerospace FRD (+X fwd, +Y right, +Z down), det = +1
	return Vector3(-v.z, v.x, -v.y)


func get_active_axes() -> Dictionary:
	if manual_override_active:
		return {
			"surge": gcs_surge,
			"sway": gcs_sway,
			"heave": gcs_heave,
			"pitch": gcs_pitch,
			"yaw": gcs_yaw,
			"roll": gcs_roll,
		}
	if rc_override_active:
		return {
			"pitch": _rc_to_norm(rc_override_pwm[0]),
			"roll": _rc_to_norm(rc_override_pwm[1]),
			"heave": _rc_to_norm(rc_override_pwm[2]),
			"yaw": _rc_to_norm(rc_override_pwm[3]),
			"surge": _rc_to_norm(rc_override_pwm[4]),
			"sway": _rc_to_norm(rc_override_pwm[5]),
		}
	return {"surge": 0.0, "sway": 0.0, "heave": 0.0, "pitch": 0.0, "yaw": 0.0, "roll": 0.0}


static func _rc_to_norm(pwm: int) -> float:
	if pwm <= 0 or pwm >= 65535:
		return 0.0
	return clampf((float(pwm) - 1500.0) / 400.0, -1.0, 1.0)


func step_bridge(dt: float, rov: ROVVehicle, tel: Dictionary) -> void:
	_sim_sec += dt
	if not enabled or not _udp.is_bound():
		return

	# 1) Receive & dispatch incoming GCS frames
	var guard: int = 0
	while _udp.get_available_packet_count() > 0 and guard < 64:
		guard += 1
		var pkt: PackedByteArray = _udp.get_packet()
		var sender_ip: String = _udp.get_packet_ip()
		var sender_port: int = _udp.get_packet_port()
		if not sender_ip.is_empty() and sender_port > 0:
			var pkey: String = "%s:%d" % [sender_ip, sender_port]
			_peers[pkey] = {"ip": sender_ip, "port": sender_port, "last_sec": _sim_sec}
		var decoded: Dictionary = parse_packet(pkt)
		if bool(decoded.get("ok", false)):
			packets_rx += 1
			_handle_inbound_message(decoded, rov)
		else:
			if str(decoded.get("error", "")) == "bad_crc":
				crc_errors_rx += 1

	# Prune stale dynamic peers (> 10s silent)
	var stale_keys: Array[String] = []
	for pk in _peers.keys():
		var pd: Dictionary = _peers[pk] as Dictionary
		if (_sim_sec - float(pd["last_sec"])) > 10.0:
			stale_keys.append(str(pk))
	for sk in stale_keys:
		_peers.erase(sk)

	# Connection & manual/RC timeout tracking
	var now_connected: bool = (_sim_sec - _last_gcs_rx_sec) < 5.0
	if now_connected != gcs_connected:
		gcs_connected = now_connected
		gcs_connection_changed.emit(gcs_connected)
	manual_override_active = (_sim_sec - _last_manual_rx_sec) < 0.70
	rc_override_active = (_sim_sec - _last_rc_rx_sec) < 1.25 and _has_any_rc_axis_override()

	if rov == null:
		return

	# Continuous held mount tilt button support
	if manual_override_active and gcs_buttons != 0:
		var shifted: bool = params.is_shift_held(gcs_buttons)
		for bi in range(16):
			if (gcs_buttons & (1 << bi)) != 0:
				var fn: int = params.get_button_function(bi, shifted)
				if fn == MAVLinkParams.BTN_FN_MOUNT_TILT_UP:
					rov.adjust_fpv_tilt(28.0 * dt)
				elif fn == MAVLinkParams.BTN_FN_MOUNT_TILT_DOWN:
					rov.adjust_fpv_tilt(-28.0 * dt)

	# Notify GCS when an AUTO waypoint is reached
	var reached_wp: int = rov.controller.pop_reached_waypoint()
	if reached_wp >= 0 and reached_wp != _last_reached_wp_sent:
		_last_reached_wp_sent = reached_wp
		_send_mission_item_reached(reached_wp)
		send_statustext("WP #%d REACHED" % (reached_wp + 1), 6)

	# Drain queued parameter list responses (up to 32 per step so full list completes rapidly)
	var p_burst: int = 0
	while not _param_stream_queue.is_empty() and p_burst < 32:
		var idx_to_send: int = _param_stream_queue.pop_front()
		var pdict: Dictionary = params.get_param_by_index(idx_to_send)
		if not pdict.is_empty():
			_send_param_value(pdict)
			p_burst += 1

	var use_tel: Dictionary = tel
	if use_tel.is_empty():
		var e_fb: Vector3 = rov.global_transform.basis.get_euler(EULER_ORDER_YXZ)
		use_tel = {
			"depth_m": maxf(0.0, -rov.global_position.y),
			"voltage_v": rov.battery_voltage,
			"current_a": rov.total_current_a,
			"battery_pct": rov.battery_percent,
			"speed_mps": rov.linear_velocity.length(),
			"heading_deg": fposmod(-rad_to_deg(e_fb.y), 360.0),
			"pitch_deg": rad_to_deg(e_fb.x),
			"roll_deg": rad_to_deg(e_fb.z),
			"velocity_local": rov._last_local_vel,
			"max_thruster_load": rov.max_thruster_load,
			"altimeter_m": rov.altimeter_m,
			"laser_range_m": rov.laser_range_m,
		}

	# 2) Scheduled MAVLink v2 Telemetry Streams
	_t_hb += dt
	if _t_hb >= 1.0:
		_t_hb = 0.0
		_send_heartbeat(rov)
		_send_system_time()
		_send_camera_heartbeat()

	_t_cam += dt
	if (not _cam_announced and gcs_connected) or _t_cam >= 5.0:
		_t_cam = 0.0
		_cam_announced = true
		_send_camera_information(rov)
		_send_video_stream_information()

	_t_sys += dt
	if _t_sys >= 0.50:
		_t_sys = 0.0
		_send_sys_status(use_tel)
		_send_battery_status(rov, use_tel)
		_send_home_position()

	_t_att += dt
	if _t_att >= 0.05: # 20 Hz
		_t_att = 0.0
		_send_attitude(rov, use_tel)

	_t_vfr += dt
	if _t_vfr >= 0.10: # 10 Hz
		_t_vfr = 0.0
		_send_vfr_hud(rov, use_tel)
		_send_local_position_ned(rov)
		_send_altimeter(rov)
		_send_tool_range(rov)

	_t_srv += dt
	if _t_srv >= 0.10: # 10 Hz
		_t_srv = 0.0
		_send_servo_output_raw(rov)
		_send_rc_channels(rov)

	_t_prs += dt
	if _t_prs >= 0.10: # 10 Hz Bar30 + surface baro
		_t_prs = 0.0
		_send_scaled_pressure(rov, use_tel)
		_send_scaled_pressure2(rov, use_tel)

	_t_pos += dt
	if _t_pos >= 0.20: # 5 Hz USBL/GPS + mount
		_t_pos = 0.0
		_send_gps_raw_int(rov, use_tel)
		_send_global_position_int(rov, use_tel)
		_send_mount_orientation(rov)
		if rov.controller.mode == FlightController.Mode.AUTO:
			if rov.controller.mission_current_idx != _last_wp_sent:
				_last_wp_sent = rov.controller.mission_current_idx
			_send_mission_current(rov.controller.mission_current_idx)

	_t_named += dt
	if _t_named >= 0.25: # 4 Hz Cockpit custom telemetry
		_t_named = 0.0
		_send_named_value_float("CamTilt", rov.fpv_tilt_deg)
		_send_named_value_float("Lights1", rov.light_level if rov.lights_enabled else 0.0)
		_send_named_value_float("PilotGain", rov.pilot_gain)
		_send_named_value_float("ESC_Temp", rov.max_esc_temp_c)


func send_statustext(text_msg: String, severity: int = 4) -> void:
	if not enabled or not _udp.is_bound():
		return
	var buf := PackedByteArray()
	buf.resize(51)
	buf.fill(0)
	buf[0] = clampi(severity, 0, 7)
	var ascii: PackedByteArray = text_msg.to_utf8_buffer()
	var n: int = mini(50, ascii.size())
	for i in range(n):
		buf[1 + i] = ascii[i]
	_transmit(MSG_STATUSTEXT, buf)


# ---------------------------------------------------------------------------
# Subsea Coordinate Helpers (Godot 3D <-> GPS Global Int / Local NED)
# ---------------------------------------------------------------------------
static func world_to_global_int(pos_world: Vector3) -> Dictionary:
	var north_m: float = -pos_world.z
	var east_m: float = pos_world.x
	var cos_lat: float = maxf(0.1, cos(deg_to_rad(HOME_LAT_DEG)))
	var lat_deg: float = HOME_LAT_DEG + (north_m / 111132.0)
	var lon_deg: float = HOME_LON_DEG + (east_m / (111320.0 * cos_lat))
	var alt_mm: int = int(roundf(pos_world.y * 1000.0))
	return {
		"lat": int(round(lat_deg * 1e7)),
		"lon": int(round(lon_deg * 1e7)),
		"alt_mm": alt_mm,
	}


static func global_int_to_world(lat_e7: int, lon_e7: int, alt_m: float) -> Vector3:
	var cos_lat: float = maxf(0.1, cos(deg_to_rad(HOME_LAT_DEG)))
	var d_lat: float = (float(lat_e7) * 1e-7) - HOME_LAT_DEG
	var d_lon: float = (float(lon_e7) * 1e-7) - HOME_LON_DEG
	var north_m: float = d_lat * 111132.0
	var east_m: float = d_lon * (111320.0 * cos_lat)
	# Underwater y coordinate is negative (-depth). Accept negative altitude directly, or positive as depth.
	var wy: float = alt_m if alt_m < 0.0 else -maxf(0.25, alt_m)
	return Vector3(east_m, wy, -north_m)


# ---------------------------------------------------------------------------
# Outbound Message Encoders (Exact MAVLink v2 Wire Field Ordering!)
# ---------------------------------------------------------------------------
func _ticks_ms() -> int:
	return maxi(0, Time.get_ticks_msec() - _boot_msec)


func _send_heartbeat(rov: ROVVehicle) -> void:
	var cmode: int = flight_mode_to_ardusub(rov.controller.mode)
	var base_mode: int = 1 | 8 | 16 | 64 # CUSTOM_MODE + MANUAL + STABILIZE + GUIDED
	if cmode == 3:
		base_mode |= 4 # AUTO_ENABLED
	if not is_in_workshop and rov.controller.armed:
		base_mode |= 128 # MAV_MODE_FLAG_SAFETY_ARMED
	var sys_status: int = 3 # MAV_STATE_STANDBY in workshop
	if not is_in_workshop:
		sys_status = 5 if (rov.battery_dead or (rov.damage != null and rov.damage.enclosure_imploded)) else 4 # CRITICAL / ACTIVE
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u32(cmode)
	sp.put_u8(12) # MAV_TYPE_SUBMARINE
	sp.put_u8(3)  # MAV_AUTOPILOT_ARDUPILOTMEGA
	sp.put_u8(base_mode)
	sp.put_u8(sys_status)
	sp.put_u8(3)  # mavlink_version
	_transmit(MSG_HEARTBEAT, sp.data_array)


func _send_camera_heartbeat() -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u32(0)
	sp.put_u8(26) # MAV_TYPE_CAMERA
	sp.put_u8(8)  # MAV_AUTOPILOT_INVALID
	sp.put_u8(1)
	sp.put_u8(4)
	sp.put_u8(3)
	_transmit_comp(MSG_HEARTBEAT, sp.data_array, COMP_ID_CAMERA)


func _send_sys_status(tel: Dictionary) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	var sens_bits: int = 0x1200803F # gyro, accel, mag, baro, diff_press, gps, motors, batt, prearm
	sp.put_u32(sens_bits)
	sp.put_u32(sens_bits)
	sp.put_u32(sens_bits)
	sp.put_u16(clampi(int(float(tel.get("max_thruster_load", 0.0)) * 800.0), 0, 1000))
	sp.put_u16(clampi(int(roundf(float(tel.get("voltage_v", 14.8)) * 1000.0)), 0, 65000))
	sp.put_16(clampi(int(roundf(float(tel.get("current_a", 0.0)) * 100.0)), -32000, 32000))
	sp.put_u16(0)
	sp.put_u16(0)
	sp.put_u16(0); sp.put_u16(0); sp.put_u16(0); sp.put_u16(0)
	sp.put_8(clampi(int(roundf(float(tel.get("battery_pct", 100.0)))), 0, 100))
	_transmit(MSG_SYS_STATUS, sp.data_array)


func _send_system_time() -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u64(int(Time.get_unix_time_from_system() * 1000000.0))
	sp.put_u32(_ticks_ms())
	_transmit(MSG_SYSTEM_TIME, sp.data_array)


func _send_autopilot_version() -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u64(CAP_HONEST) # honest capabilities (FTP=0, BYTEWISE=0, TERRAIN/FENCE/RALLY/COMPASS_CAL/FLIGHT_TERM/SET_ATT=0)
	sp.put_u64(0x524F564C41423031) # uid "ROVLAB01"
	sp.put_u32((4 << 24) | (1 << 16) | (2 << 8) | 255) # ArduSub 4.1.2 official release
	sp.put_u32(0) # middleware_sw_version
	sp.put_u32(0) # os_sw_version
	sp.put_u32(1) # board_version
	sp.put_u16(0x1209) # vendor_id
	sp.put_u16(0x5050) # product_id
	var fw_hash: PackedByteArray = "rovlab41".to_utf8_buffer()
	for i in range(8):
		sp.put_u8(fw_hash[i] if i < fw_hash.size() else 0)
	for _i in range(16):
		sp.put_u8(0)
	_transmit(MSG_AUTOPILOT_VERSION, sp.data_array)


func _send_param_value(pdict: Dictionary) -> void:
	if pdict.is_empty():
		return
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_float(float(pdict["value"]))
	sp.put_u16(int(pdict["count"]))
	sp.put_u16(int(pdict["index"]))
	var ascii: PackedByteArray = str(pdict["name"]).to_ascii_buffer()
	for i in range(16):
		sp.put_u8(ascii[i] if i < ascii.size() else 0)
	sp.put_u8(int(pdict["type"]))
	_transmit(MSG_PARAM_VALUE, sp.data_array)


func _send_gps_raw_int(rov: ROVVehicle, tel: Dictionary) -> void:
	var g: Dictionary = world_to_global_int(rov.global_position)
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u64(_ticks_ms() * 1000)
	sp.put_32(int(g["lat"]))
	sp.put_32(int(g["lon"]))
	sp.put_32(int(g["alt_mm"]))
	sp.put_u16(90)  # eph cm
	sp.put_u16(120) # epv cm
	sp.put_u16(clampi(int(roundf(float(tel.get("speed_mps", 0.0)) * 100.0)), 0, 60000))
	sp.put_u16(clampi(int(roundf(float(tel.get("heading_deg", 0.0)) * 100.0)), 0, 35999))
	sp.put_u8(3)  # GPS_FIX_TYPE_3D_FIX (USBL)
	sp.put_u8(12) # satellites_visible
	_transmit(MSG_GPS_RAW_INT, sp.data_array)


func _send_global_position_int(rov: ROVVehicle, tel: Dictionary) -> void:
	var g: Dictionary = world_to_global_int(rov.global_position)
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u32(_ticks_ms())
	sp.put_32(int(g["lat"]))
	sp.put_32(int(g["lon"]))
	sp.put_32(int(g["alt_mm"]))
	sp.put_32(int(g["alt_mm"])) # relative_alt mm (negative underwater)
	sp.put_16(clampi(int(roundf(-rov.linear_velocity.z * 100.0)), -32000, 32000)) # vx North cm/s
	sp.put_16(clampi(int(roundf(rov.linear_velocity.x * 100.0)), -32000, 32000))  # vy East cm/s
	sp.put_16(clampi(int(roundf(-rov.linear_velocity.y * 100.0)), -32000, 32000)) # vz Down cm/s
	sp.put_u16(clampi(int(roundf(float(tel.get("heading_deg", 0.0)) * 100.0)), 0, 35999))
	_transmit(MSG_GLOBAL_POSITION_INT, sp.data_array)


func _send_home_position() -> void:
	var g: Dictionary = world_to_global_int(Vector3.ZERO)
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_32(int(g["lat"]))
	sp.put_32(int(g["lon"]))
	sp.put_32(0)
	sp.put_float(0.0); sp.put_float(0.0); sp.put_float(0.0)
	sp.put_float(1.0); sp.put_float(0.0); sp.put_float(0.0); sp.put_float(0.0)
	sp.put_float(0.0); sp.put_float(0.0); sp.put_float(-1.0)
	_transmit(MSG_HOME_POSITION, sp.data_array)


func _send_local_position_ned(rov: ROVVehicle) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u32(_ticks_ms())
	sp.put_float(-rov.global_position.z)  # NED X = North
	sp.put_float(rov.global_position.x)   # NED Y = East
	sp.put_float(-rov.global_position.y)  # NED Z = Down (+m)
	sp.put_float(-rov.linear_velocity.z)
	sp.put_float(rov.linear_velocity.x)
	sp.put_float(-rov.linear_velocity.y)
	_transmit(MSG_LOCAL_POSITION_NED, sp.data_array)


func _send_attitude(rov: ROVVehicle, tel: Dictionary) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	var ang_local: Vector3 = rov.global_transform.basis.inverse() * rov.angular_velocity
	var ang_frd: Vector3 = godot_body_to_frd(ang_local)
	var yaw_rad: float = FlightController._wrap_angle(deg_to_rad(float(tel.get("heading_deg", 0.0))))
	sp.put_u32(_ticks_ms())
	sp.put_float(deg_to_rad(float(tel.get("roll_deg", 0.0))))
	sp.put_float(deg_to_rad(float(tel.get("pitch_deg", 0.0))))
	sp.put_float(yaw_rad)
	sp.put_float(ang_frd.x) # rollspeed (-ang_local.z)
	sp.put_float(ang_frd.y) # pitchspeed (+ang_local.x)
	sp.put_float(ang_frd.z) # yawspeed (-ang_local.y)
	_transmit(MSG_ATTITUDE, sp.data_array)


func _send_vfr_hud(rov: ROVVehicle, tel: Dictionary) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	var spd: float = float(tel.get("speed_mps", 0.0))
	var depth_m: float = float(tel.get("depth_m", 0.0))
	sp.put_float(spd)
	sp.put_float(spd)
	sp.put_float(-depth_m)
	sp.put_float(rov.linear_velocity.y)
	sp.put_16(clampi(int(roundf(float(tel.get("heading_deg", 0.0)))) % 360, 0, 359))
	sp.put_u16(clampi(int(roundf(rov.max_thruster_load * 100.0)), 0, 100))
	_transmit(MSG_VFR_HUD, sp.data_array)


func _send_servo_output_raw(rov: ROVVehicle) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u32(_ticks_ms() * 1000)
	for i in range(8):
		var u: float = rov.thruster_actual[i] if i < rov.thruster_actual.size() else 0.0
		var pwm: int = clampi(int(roundf(1500.0 + u * 400.0)), 1100, 1900)
		sp.put_u16(pwm)
	sp.put_u8(0) # port
	# MAVLink v2 extensions: servo9..16_raw
	var l_lvl: float = rov.light_level if rov.lights_enabled else 0.0
	sp.put_u16(clampi(int(roundf(1100.0 + l_lvl * 800.0)), 1100, 1900)) # Ch9: Lights
	sp.put_u16(1100 if rov.gripper_open else 1900)                        # Ch10: Gripper
	sp.put_u16(clampi(int(roundf(1500.0 + (rov.fpv_tilt_deg / 55.0) * 400.0)), 1100, 1900)) # Ch11: Gimbal
	sp.put_u16(1900 if rov.lasers_enabled else 1100)                      # Ch12: Lasers
	for _ex in range(4):
		sp.put_u16(1500)
	_transmit(MSG_SERVO_OUTPUT_RAW, sp.data_array)


func _send_rc_channels(rov: ROVVehicle) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u32(_ticks_ms())
	var pitch_v: float = rov.pilot_pitch
	var roll_v: float = rov.pilot_roll
	var heave_v: float = rov.pilot_heave
	var yaw_v: float = rov.pilot_yaw
	var surge_v: float = rov.pilot_surge
	var sway_v: float = rov.pilot_sway
	if rc_override_active or has_gcs_stick_input():
		var axes: Dictionary = get_active_axes()
		pitch_v = float(axes.get("pitch", pitch_v))
		roll_v = float(axes.get("roll", roll_v))
		heave_v = float(axes.get("heave", heave_v))
		yaw_v = float(axes.get("yaw", yaw_v))
		surge_v = float(axes.get("surge", surge_v))
		sway_v = float(axes.get("sway", sway_v))

	var ch: Array[int] = [
		_norm_to_pwm(pitch_v),
		_norm_to_pwm(roll_v),
		_norm_to_pwm(heave_v),
		_norm_to_pwm(yaw_v),
		_norm_to_pwm(surge_v),
		_norm_to_pwm(sway_v),
		int(roundf(clampf(rov.pilot_gain, 0.25, 1.0) * 800.0 + 1100.0)),
		clampi(int(roundf(1500.0 + (rov.fpv_tilt_deg / 55.0) * 400.0)), 1100, 1900),
		clampi(int(roundf(1100.0 + (rov.light_level if rov.lights_enabled else 0.0) * 800.0)), 1100, 1900),
		1100 if rov.gripper_open else 1900,
		1900 if rov.lasers_enabled else 1100,
	]
	for idx in range(18):
		var val_pwm: int = ch[idx] if idx < ch.size() else 0
		if rc_override_active and idx < rc_override_pwm.size() and rc_override_pwm[idx] > 0 and rc_override_pwm[idx] < 65535:
			val_pwm = rc_override_pwm[idx]
		sp.put_u16(0 if val_pwm == 0 else clampi(val_pwm, 800, 2200))
	sp.put_u8(8)   # chancount (8 active primary channels)
	sp.put_u8(254) # rssi
	_transmit(MSG_RC_CHANNELS, sp.data_array)


static func _norm_to_pwm(v: float) -> int:
	return clampi(int(roundf(1500.0 + clampf(v, -1.0, 1.0) * 400.0)), 1100, 1900)


func _send_scaled_pressure(rov: ROVVehicle, _tel: Dictionary) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u32(_ticks_ms())
	sp.put_float(1013.25)
	sp.put_float(0.0)
	sp.put_16(clampi(int(roundf(rov.max_esc_temp_c * 100.0)), -4000, 12000))
	_transmit(MSG_SCALED_PRESSURE, sp.data_array)


func _send_scaled_pressure2(rov: ROVVehicle, tel: Dictionary) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	var depth_m: float = maxf(0.0, float(tel.get("depth_m", 0.0)) - rov.baro_depth_offset_m)
	var press_hpa: float = 1013.25 + depth_m * 100.5
	var temp_cdeg: int = clampi(int(roundf(rov.water_temp_c * 100.0)), -4000, 12000)
	sp.put_u32(_ticks_ms())
	sp.put_float(press_hpa)
	sp.put_float(depth_m * 100.5)
	sp.put_16(temp_cdeg)
	_transmit(MSG_SCALED_PRESSURE2, sp.data_array)


func _send_battery_status(rov: ROVVehicle, tel: Dictionary) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	var cells: int = 4
	var nom_v: float = 14.8
	if rov != null and rov.config != null:
		cells = clampi(int(rov.config.battery.get("cells", 4)), 1, 10)
		nom_v = maxf(3.7, float(rov.config.battery.get("nominal_v", rov.config.battery_voltage_nominal)))
	var is_dead: bool = (rov != null and rov.battery_dead)
	var v_now: float = 0.0 if is_dead else float(tel.get("voltage_v", rov.battery_voltage if rov != null else nom_v))
	var mv_total: int = 0 if is_dead else clampi(int(round(v_now * 1000.0)), 0, 65000)
	var cell_mv: int = 0 if is_dead else clampi(int(round(float(mv_total) / float(cells))), 0, 4350)
	var cur_ca: int = 0 if is_dead else clampi(int(roundf(float(tel.get("current_a", 0.0)) * 100.0)), -32000, 32000)
	var rem_pct: int = 0 if is_dead else clampi(int(roundf(float(tel.get("battery_pct", rov.battery_percent if rov != null else 100.0)))), 0, 100)
	var mah_used: float = rov.battery_mah_used if rov != null else 0.0
	var energy_hj: int = int(roundf(mah_used * nom_v * 0.036)) # 1 mAh * V * 3.6 J / 100 = hJ
	var esc_temp_cdeg: int = clampi(int(roundf((rov.max_esc_temp_c if rov != null else 22.0) * 100.0)), -4000, 12000)
	sp.put_32(int(roundf(mah_used)))
	sp.put_32(energy_hj)
	sp.put_16(esc_temp_cdeg)
	for ci in range(10):
		sp.put_u16(cell_mv if ci < cells else 65535) # UINT16_MAX = cell not present
	sp.put_16(cur_ca)
	sp.put_u8(0) # id
	sp.put_u8(1) # MAV_BATTERY_FUNCTION_ALL
	sp.put_u8(1) # MAV_BATTERY_TYPE_LIPO
	sp.put_8(rem_pct)
	_transmit(MSG_BATTERY_STATUS, sp.data_array)


func _send_altimeter(rov: ROVVehicle) -> void:
	if rov.config == null or not rov.config.has_altimeter() or not rov.altimeter_valid:
		return
	if not is_finite(rov.altimeter_m) or rov.altimeter_m < 0.0:
		return
	var beam := Vector3.DOWN
	if is_instance_valid(rov._altimeter_mount):
		beam = (rov.global_basis.inverse() * -rov._altimeter_mount.global_basis.y).normalized()
	_send_body_distance(0, MAV_DISTANCE_SENSOR_ULTRASOUND, rov.altimeter_m, beam)


func _send_tool_range(rov: ROVVehicle) -> void:
	if rov.config == null:
		return
	if rov.config.has_lasers() and rov.lasers_enabled and rov.laser_range_m > .05:
		var beam := Vector3.FORWARD
		if not rov._laser_tips.is_empty() and is_instance_valid(rov._laser_tips[0]):
			beam = (rov.global_basis.inverse() * -rov._laser_tips[0].global_basis.z).normalized()
		_send_body_distance(1, 0, rov.laser_range_m, beam)
		return
	# The sonar range setting is the sweep limit, not a measured obstruction.
	# With an even number of bins the two central samples straddle the axis.
	if not rov.config.has_sonar or rov.sonar_bins.size() != ROVVehicle.SONAR_BINS:
		return
	var center := ROVVehicle.SONAR_BINS >> 1
	var distance := minf(rov.sonar_bins[center-1], rov.sonar_bins[center])
	if distance > .05 and distance < rov.sonar_range_m:
		var axis := (rov.global_basis.inverse() * -rov.sonar_contact_frame().basis.z).normalized()
		_send_body_distance(1, MAV_DISTANCE_SENSOR_ULTRASOUND, distance, axis)


func _send_body_distance(sensor_id: int, sensor_type: int, distance: float, beam: Vector3) -> void:
	if not beam.is_finite() or not is_finite(distance):
		return
	# Aircraft coordinates are forward/right/down relative to the hull.
	var orientation := MAV_SENSOR_ROTATION_PITCH_270
	var attitude := Quaternion.IDENTITY
	var frd := Vector3(-beam.z, beam.x, -beam.y)
	if frd.is_equal_approx(Vector3.FORWARD):
		orientation = MAV_SENSOR_ROTATION_PITCH_90
	elif not frd.is_equal_approx(Vector3.BACK):
		var yaw := atan2(frd.y, frd.x)
		var yaw_step := roundi(yaw / (PI / 4.0))
		if is_zero_approx(frd.z) and is_zero_approx(yaw - yaw_step * PI / 4.0):
			orientation = posmod(yaw_step, 8)
		else:
			orientation = MAV_SENSOR_ROTATION_CUSTOM
			var pitch := asin(clampf(-frd.z, -1.0, 1.0))
			attitude = Quaternion(Vector3.BACK, yaw) * Quaternion(Vector3.UP, pitch)
	_send_distance_sensor(sensor_id, sensor_type, distance, orientation, attitude)


func _send_distance_sensor(sensor_id: int, sensor_type: int, dist_m: float, orient: int, attitude: Quaternion = Quaternion.IDENTITY) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u32(_ticks_ms())
	sp.put_u16(15)   # min 15 cm
	sp.put_u16(5000) # max 50 m
	sp.put_u16(clampi(int(roundf(dist_m * 100.0)), 15, 5000))
	sp.put_u8(sensor_type)
	sp.put_u8(sensor_id)
	sp.put_u8(orient) # 25=PITCH_270 (downward), 0=forward
	sp.put_u8(2)      # covariance
	if orient == MAV_SENSOR_ROTATION_CUSTOM:
		sp.put_float(0.0) # horizontal and vertical FOV unknown
		sp.put_float(0.0)
		sp.put_float(attitude.w)
		sp.put_float(attitude.x)
		sp.put_float(attitude.y)
		sp.put_float(attitude.z)
	_transmit(MSG_DISTANCE_SENSOR, sp.data_array)


func _send_mount_orientation(rov: ROVVehicle) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	var e: Vector3 = rov.global_transform.basis.get_euler(EULER_ORDER_YXZ)
	sp.put_u32(_ticks_ms())
	sp.put_float(0.0)
	sp.put_float(rov.fpv_tilt_deg)
	sp.put_float(fposmod(-rad_to_deg(e.y), 360.0))
	_transmit(MSG_MOUNT_ORIENTATION, sp.data_array)


func _send_named_value_float(n_name: String, val: float) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u32(_ticks_ms())
	sp.put_float(val)
	# Wire order check: time_boot_ms(4), value(4), name(char[10]) -> CRC_EXTRA 170!
	var buf := PackedByteArray()
	buf.resize(18)
	buf.fill(0)
	var sp2 := StreamPeerBuffer.new()
	sp2.big_endian = false
	sp2.put_u32(_ticks_ms())
	sp2.put_float(val)
	var hdr8: PackedByteArray = sp2.data_array
	for i in range(8):
		buf[i] = hdr8[i]
	var asc: PackedByteArray = n_name.to_ascii_buffer()
	for i in range(mini(10, asc.size())):
		buf[8 + i] = asc[i]
	_transmit(MSG_NAMED_VALUE_FLOAT, buf)


func _send_camera_information(rov: ROVVehicle) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u32(_ticks_ms())
	sp.put_u32(0x01000000)
	sp.put_float(3.6)
	sp.put_float(3.68)
	sp.put_float(2.76)
	sp.put_u32(0x00000008 if video_stream_active else 0) # CAMERA_CAP_FLAGS_HAS_VIDEO_STREAM only when active
	sp.put_u16(1280)
	sp.put_u16(720)
	sp.put_u16(1)
	var vendor: String = "ROVLab"
	var model: String = rov.config.design_name.left(28) if rov != null and rov.config != null else "BlueROV2 HD"
	_put_fixed_str(sp, vendor, 32)
	_put_fixed_str(sp, model, 32)
	sp.put_u8(0)
	_put_fixed_str(sp, "", 140)
	_transmit_comp(MSG_CAMERA_INFORMATION, sp.data_array, COMP_ID_CAMERA)


func _send_video_stream_information() -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_float(30.0 if video_stream_active else 0.0)
	sp.put_u32(4000000 if video_stream_active else 0)
	sp.put_u16(1 if video_stream_active else 0) # VIDEO_STREAM_STATUS_FLAGS_RUNNING only when real RTP stream active
	sp.put_u16(1280)
	sp.put_u16(720)
	sp.put_u16(0)
	sp.put_u16(96)
	sp.put_u8(1)     # stream_id
	sp.put_u8(1)     # count
	sp.put_u8(1)     # VIDEO_STREAM_TYPE_RTPUDP
	_put_fixed_str(sp, "ROVLab Primary FPV", 32)
	_put_fixed_str(sp, "udp://0.0.0.0:5600" if video_stream_active else "", 160)
	_transmit_comp(MSG_VIDEO_STREAM_INFORMATION, sp.data_array, COMP_ID_CAMERA)


func _send_mission_count(cnt: int, mtype: int, target_sys: int = 255, target_comp: int = 190) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u16(cnt)
	sp.put_u8(target_sys)
	sp.put_u8(target_comp)
	sp.put_u8(mtype)
	_transmit(MSG_MISSION_COUNT, sp.data_array)


func _send_mission_request_int(seq_idx: int, mtype: int, target_sys: int = 255, target_comp: int = 190) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u16(seq_idx)
	sp.put_u8(target_sys)
	sp.put_u8(target_comp)
	sp.put_u8(mtype)
	_transmit(MSG_MISSION_REQUEST_INT, sp.data_array)


func _send_mission_ack(ack_type: int, mtype: int, target_sys: int = 255, target_comp: int = 190) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u8(target_sys)
	sp.put_u8(target_comp)
	sp.put_u8(ack_type)
	sp.put_u8(mtype)
	_transmit(MSG_MISSION_ACK, sp.data_array)


func _send_mission_current(seq_idx: int) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u16(maxi(0, seq_idx))
	_transmit(MSG_MISSION_CURRENT, sp.data_array)


func _send_mission_item_reached(seq_idx: int) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u16(maxi(0, seq_idx))
	_transmit(MSG_MISSION_ITEM_REACHED, sp.data_array)


func _send_mission_item_int(item: Dictionary, mtype: int, target_sys: int = 255, target_comp: int = 190) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_float(float(item.get("param1", 0.0)))
	sp.put_float(float(item.get("param2", 0.0)))
	sp.put_float(float(item.get("param3", 0.0)))
	sp.put_float(float(item.get("param4", 0.0)))
	sp.put_32(int(item.get("x", 0)))
	sp.put_32(int(item.get("y", 0)))
	sp.put_float(float(item.get("z", -2.0)))
	sp.put_u16(int(item.get("seq", 0)))
	sp.put_u16(int(item.get("command", 16)))
	sp.put_u8(target_sys)
	sp.put_u8(target_comp)
	sp.put_u8(int(item.get("frame", 3)))
	sp.put_u8(int(item.get("current", 0)))
	sp.put_u8(int(item.get("autocontinue", 1)))
	sp.put_u8(mtype)
	_transmit(MSG_MISSION_ITEM_INT, sp.data_array)


func _send_command_ack(cmd_id: int, result_code: int = 0, target_sys: int = 255, target_comp: int = 190, from_comp: int = COMP_ID) -> void:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u16(cmd_id)
	sp.put_u8(result_code)
	sp.put_u8(100) # progress
	sp.put_32(0)   # result_param2
	sp.put_u8(target_sys)
	sp.put_u8(target_comp)
	_transmit_comp(MSG_COMMAND_ACK, sp.data_array, from_comp)


static func _put_fixed_str(sp: StreamPeerBuffer, s: String, fixed_len: int) -> void:
	# MAVLink string fields are 7-bit ASCII; fold Turkish/Unicode characters cleanly without warnings
	var clean_s: String = s.replace("Ç", "C").replace("ç", "c").replace("Ğ", "G").replace("ğ", "g")
	clean_s = clean_s.replace("İ", "I").replace("ı", "i").replace("Ö", "O").replace("ö", "o")
	clean_s = clean_s.replace("Ş", "S").replace("ş", "s").replace("Ü", "U").replace("ü", "u")
	var utf8: PackedByteArray = clean_s.to_utf8_buffer()
	var out_idx: int = 0
	for byte_v in utf8:
		if out_idx >= fixed_len:
			break
		if byte_v >= 32 and byte_v < 127:
			sp.put_u8(byte_v)
			out_idx += 1
	while out_idx < fixed_len:
		sp.put_u8(0)
		out_idx += 1


static func _read_fixed_str(bytes: PackedByteArray, offset: int, fixed_len: int) -> String:
	var out := PackedByteArray()
	for i in range(fixed_len):
		if offset + i >= bytes.size():
			break
		var c: int = bytes[offset + i]
		if c == 0:
			break
		out.append(c)
	return out.get_string_from_ascii()


func _transmit(msgid: int, payload: PackedByteArray) -> void:
	_transmit_comp(msgid, payload, COMP_ID)


func _transmit_comp(msgid: int, payload: PackedByteArray, compid: int) -> void:
	if not enabled or not _udp.is_bound():
		return
	var seq_val: int = _cam_seq if compid == COMP_ID_CAMERA else _seq
	if compid == COMP_ID_CAMERA:
		_cam_seq = (_cam_seq + 1) & 0xFF
	else:
		_seq = (_seq + 1) & 0xFF

	var pkt: PackedByteArray = build_v2_frame(msgid, payload, seq_val, SYS_ID, compid)
	if pkt.is_empty():
		return

	_udp.set_dest_address(gcs_host, gcs_port)
	_udp.put_packet(pkt)
	packets_tx += 1

	var primary_key: String = "%s:%d" % [gcs_host, gcs_port]
	for pk in _peers.keys():
		if str(pk) == primary_key:
			continue
		var pd: Dictionary = _peers[pk] as Dictionary
		_udp.set_dest_address(str(pd["ip"]), int(pd["port"]))
		_udp.put_packet(pkt)
		packets_tx += 1


# ---------------------------------------------------------------------------
# Inbound Message Handlers (QGC / BlueOS Cockpit -> ROVLab)
# ---------------------------------------------------------------------------
static func _extract_target_sys_comp(msgid: int, payload: PackedByteArray) -> Vector2i:
	match msgid:
		MSG_SET_MODE:
			return Vector2i(int(_pad_payload(payload, 6)[4]), -1)
		MSG_PARAM_REQUEST_READ:
			var p20 := _pad_payload(payload, 20)
			return Vector2i(int(p20[2]), int(p20[3]))
		MSG_PARAM_REQUEST_LIST, MSG_MISSION_REQUEST_LIST, MSG_MISSION_CLEAR_ALL:
			var p3 := _pad_payload(payload, 3)
			return Vector2i(int(p3[0]), int(p3[1]))
		MSG_PARAM_SET:
			var p23 := _pad_payload(payload, 23)
			return Vector2i(int(p23[4]), int(p23[5]))
		MSG_MANUAL_CONTROL:
			var p11 := _pad_payload(payload, 11)
			return Vector2i(int(p11[10]), -1)
		MSG_RC_CHANNELS_OVERRIDE:
			var p18 := _pad_payload(payload, 18)
			return Vector2i(int(p18[16]), int(p18[17]))
		MSG_MISSION_COUNT, MSG_MISSION_REQUEST_INT, MSG_MISSION_REQUEST:
			var p5 := _pad_payload(payload, 5)
			return Vector2i(int(p5[2]), int(p5[3]))
		MSG_MISSION_ITEM_INT:
			var p34 := _pad_payload(payload, 34)
			return Vector2i(int(p34[32]), int(p34[33]))
		MSG_COMMAND_LONG, MSG_COMMAND_INT:
			var p32 := _pad_payload(payload, 32)
			return Vector2i(int(p32[30]), int(p32[31]))
		MSG_SET_POSITION_TARGET_LOCAL_NED, MSG_SET_POSITION_TARGET_GLOBAL_INT:
			var p52 := _pad_payload(payload, 52)
			return Vector2i(int(p52[50]), int(p52[51]))
		_:
			return Vector2i(-1, -1)


func _evaluate_arm_request(want_arm: bool, rov: ROVVehicle) -> Dictionary:
	if is_in_workshop:
		return {"ok": false, "result": MAV_RESULT_TEMPORARILY_REJECTED, "reason": "PRE-ARM: VEHICLE IN WORKSHOP BENCH"}
	if arm_request_fn.is_valid():
		var rv: Variant = arm_request_fn.call(want_arm)
		if rv is Dictionary:
			var rd := rv as Dictionary
			var ok_b: bool = bool(rd.get("ok", false))
			return {
				"ok": ok_b,
				"result": int(rd.get("result", MAV_RESULT_ACCEPTED if ok_b else MAV_RESULT_DENIED)),
				"reason": str(rd.get("reason", "")),
			}
	if want_arm and rov != null:
		if rov.battery_dead:
			return {"ok": false, "result": MAV_RESULT_DENIED, "reason": "PRE-ARM: BATTERY DEAD (0.0V)"}
		if rov.damage != null and rov.damage.enclosure_imploded:
			return {"ok": false, "result": MAV_RESULT_DENIED, "reason": "PRE-ARM: ENCLOSURE IMPLODED"}
		if rov.config == null or rov.config.thrusters.is_empty():
			return {"ok": false, "result": MAV_RESULT_DENIED, "reason": "PRE-ARM: NO THRUSTERS"}
	gcs_arm_requested.emit(want_arm)
	return {"ok": true, "result": MAV_RESULT_ACCEPTED, "reason": "ARMED MOTORS" if want_arm else "DISARMED MOTORS"}


func _evaluate_mode_request(mode_id: int, rov: ROVVehicle) -> Dictionary:
	if is_in_workshop:
		return {"ok": false, "result": MAV_RESULT_TEMPORARILY_REJECTED, "reason": "MODE REJECTED: VEHICLE IN WORKSHOP BENCH"}
	if mode_request_fn.is_valid():
		var rv: Variant = mode_request_fn.call(mode_id)
		if rv is Dictionary:
			var rd := rv as Dictionary
			var ok_b: bool = bool(rd.get("ok", false))
			return {
				"ok": ok_b,
				"result": int(rd.get("result", MAV_RESULT_ACCEPTED if ok_b else MAV_RESULT_DENIED)),
				"reason": str(rd.get("reason", "")),
			}
	if rov != null:
		if mode_id == FlightController.Mode.POS_HOLD and rov.config != null and not rov.config.has_dvl:
			return {"ok": false, "result": MAV_RESULT_DENIED, "reason": "POS_HOLD DENIED: NO DVL-A50"}
		if mode_id == FlightController.Mode.ALTITUDE_HOLD and rov.config != null and not rov.config.has_altimeter():
			return {"ok": false, "result": MAV_RESULT_DENIED, "reason": "ALT_HOLD DENIED: NO ALTIMETER"}
		if mode_id == FlightController.Mode.AUTO and (missions.get(0, []) as Array).is_empty():
			return {"ok": false, "result": MAV_RESULT_DENIED, "reason": "AUTO DENIED: MISSION EMPTY"}
	gcs_mode_requested.emit(mode_id)
	return {"ok": true, "result": MAV_RESULT_ACCEPTED, "reason": ""}


func _handle_inbound_message(msg: Dictionary, rov: ROVVehicle) -> void:
	var msgid: int = int(msg["msgid"])
	var payload: PackedByteArray = msg["payload"]
	var src_sys: int = int(msg.get("sysid", 255))
	var src_comp: int = int(msg.get("compid", 190))
	var tgt: Vector2i = _extract_target_sys_comp(msgid, payload)
	if tgt.x > 0 and tgt.x != SYS_ID:
		return
	var tgt_comp: int = tgt.y
	_last_gcs_rx_sec = _sim_sec

	match msgid:
		MSG_PARAM_REQUEST_LIST:
			if rov != null:
				params.sync_from_rov(rov)
			_param_stream_queue.clear()
			for idx in range(params.get_count()):
				_param_stream_queue.append(idx)

		MSG_PARAM_REQUEST_READ:
			var padded_pr: PackedByteArray = _pad_payload(payload, 20)
			var sp_pr := StreamPeerBuffer.new()
			sp_pr.big_endian = false
			sp_pr.data_array = padded_pr
			var p_idx: int = sp_pr.get_16()
			var _ts: int = sp_pr.get_u8()
			var _tc: int = sp_pr.get_u8()
			var p_id: String = _read_fixed_str(padded_pr, 4, 16)
			if rov != null:
				params.sync_from_rov(rov)
			var pd_found: Dictionary = params.get_param_by_index(p_idx) if p_idx >= 0 else params.get_param_by_name(p_id)
			if not pd_found.is_empty():
				_send_param_value(pd_found)

		MSG_PARAM_SET:
			var padded_ps: PackedByteArray = _pad_payload(payload, 23)
			var sp_ps := StreamPeerBuffer.new()
			sp_ps.big_endian = false
			sp_ps.data_array = padded_ps
			var p_val: float = sp_ps.get_float()
			var _ts_s: int = sp_ps.get_u8()
			var _tc_s: int = sp_ps.get_u8()
			var p_name: String = _read_fixed_str(padded_ps, 6, 16)
			var updated: Dictionary = params.set_param(p_name, p_val, rov)
			if not updated.is_empty():
				_send_param_value(updated)
				gcs_param_changed.emit(p_name, float(updated["value"]))

		MSG_MANUAL_CONTROL:
			var padded_mc: PackedByteArray = _pad_payload(payload, 18)
			var sp_mc := StreamPeerBuffer.new()
			sp_mc.big_endian = false
			sp_mc.data_array = padded_mc
			var x: int = sp_mc.get_16()
			var y: int = sp_mc.get_16()
			var z: int = sp_mc.get_16()
			var r: int = sp_mc.get_16()
			var btns_lo: int = sp_mc.get_u16()
			var _tgt: int = sp_mc.get_u8()
			var btns_hi: int = sp_mc.get_u16()
			var ext_mask: int = sp_mc.get_u8()
			var s_ext: int = sp_mc.get_16()
			var t_ext: int = sp_mc.get_16()

			var btns32: int = btns_lo | (btns_hi << 16)
			var newly_pressed: int = btns32 & (~gcs_buttons)
			if newly_pressed != 0:
				var shifted: bool = params.is_shift_held(btns32)
				for bi in range(16):
					if (newly_pressed & (1 << bi)) != 0:
						var fn_code: int = params.get_button_function(bi, shifted)
						if fn_code > 0 and fn_code != MAVLinkParams.BTN_FN_SHIFT:
							if fn_code == MAVLinkParams.BTN_FN_ROLL_PITCH_TOGGLE:
								roll_pitch_toggle_mode = not roll_pitch_toggle_mode
							else:
								gcs_button_action_requested.emit(fn_code)
			gcs_buttons = btns32

			var x_n: float = clampf(float(x) / 1000.0, -1.0, 1.0)
			var y_n: float = clampf(float(y) / 1000.0, -1.0, 1.0)
			if roll_pitch_toggle_mode:
				gcs_surge = 0.0
				gcs_sway = 0.0
				gcs_pitch = x_n
				gcs_roll = y_n
			else:
				gcs_surge = x_n
				gcs_sway = y_n
				gcs_pitch = clampf(float(s_ext) / 1000.0, -1.0, 1.0) if (ext_mask & 1) != 0 else 0.0
				gcs_roll = clampf(float(t_ext) / 1000.0, -1.0, 1.0) if (ext_mask & 2) != 0 else 0.0

			gcs_heave = clampf((float(z) - 500.0) / 500.0, -1.0, 1.0)
			gcs_yaw = clampf(float(r) / 1000.0, -1.0, 1.0)
			_last_manual_rx_sec = _sim_sec
			manual_override_active = true
			if absf(gcs_surge) > 0.05 or absf(gcs_sway) > 0.05 or absf(gcs_heave) > 0.05 or absf(gcs_yaw) > 0.05 or newly_pressed != 0:
				gcs_activity_detected.emit()

		MSG_RC_CHANNELS_OVERRIDE:
			var padded_rc: PackedByteArray = _pad_payload(payload, 38)
			var sp_rc := StreamPeerBuffer.new()
			sp_rc.big_endian = false
			sp_rc.data_array = padded_rc
			for ci in range(8):
				rc_override_pwm[ci] = sp_rc.get_u16()
			var _ts_r: int = sp_rc.get_u8()
			var _tc_r: int = sp_rc.get_u8()
			for ci2 in range(8, 18):
				rc_override_pwm[ci2] = sp_rc.get_u16()

			if _has_any_rc_axis_override():
				_last_rc_rx_sec = _sim_sec
				rc_override_active = true
				gcs_activity_detected.emit()
			else:
				rc_override_active = false

			# Apply auxiliary RC overrides (Ch8 Gimbal, Ch9 Lights, Ch10 Gripper, Ch11 Lasers)
			var pwm8: int = rc_override_pwm[7]
			if pwm8 > 800 and pwm8 < 2200:
				gcs_mount_tilt_requested.emit(clampf(((float(pwm8) - 1500.0) / 400.0) * 55.0, -55.0, 55.0))
			var pwm9: int = rc_override_pwm[8]
			if pwm9 > 800 and pwm9 < 2200:
				gcs_servo_requested.emit(9, pwm9)
			var pwm10: int = rc_override_pwm[9]
			if pwm10 > 800 and pwm10 < 2200:
				if pwm10 >= 1650:
					gcs_gripper_requested.emit(1)
				elif pwm10 <= 1350:
					gcs_gripper_requested.emit(0)

		MSG_SET_MODE:
			var padded_sm: PackedByteArray = _pad_payload(payload, 6)
			var sp_sm := StreamPeerBuffer.new()
			sp_sm.big_endian = false
			sp_sm.data_array = padded_sm
			var cmode: int = sp_sm.get_u32()
			var m_res: Dictionary = _evaluate_mode_request(ardusub_to_flight_mode(cmode), rov)
			if not str(m_res.get("reason", "")).is_empty():
				send_statustext(str(m_res["reason"]), 4 if not bool(m_res["ok"]) else 6)
			gcs_activity_detected.emit()

		MSG_SET_POSITION_TARGET_LOCAL_NED:
			if is_in_workshop:
				return
			var padded_ned: PackedByteArray = _pad_payload(payload, 53)
			var sp_n := StreamPeerBuffer.new()
			sp_n.big_endian = false
			sp_n.data_array = padded_ned
			var _tb_n: int = sp_n.get_u32()
			var nx: float = sp_n.get_float() # North
			var ny: float = sp_n.get_float() # East
			var nz: float = sp_n.get_float() # Down (+m depth)
			var _vx: float = sp_n.get_float(); var _vy: float = sp_n.get_float(); var _vz: float = sp_n.get_float()
			var _ax: float = sp_n.get_float(); var _ay: float = sp_n.get_float(); var _az: float = sp_n.get_float()
			var yaw_ned: float = sp_n.get_float()
			var _yr: float = sp_n.get_float()
			var mask_n: int = sp_n.get_u16()
			if rov != null:
				var world_tgt := Vector3(ny, -maxf(0.2, nz), -nx)
				var y_rad: float = -yaw_ned if (mask_n & 1024) == 0 else NAN
				rov.controller.set_guided_target(world_tgt, y_rad)
				if rov.controller.mode != FlightController.Mode.GUIDED:
					_evaluate_mode_request(FlightController.Mode.GUIDED, rov)
					rov.controller.set_guided_target(world_tgt, y_rad)

		MSG_SET_POSITION_TARGET_GLOBAL_INT:
			if is_in_workshop:
				return
			var padded_gi: PackedByteArray = _pad_payload(payload, 53)
			var sp_g := StreamPeerBuffer.new()
			sp_g.big_endian = false
			sp_g.data_array = padded_gi
			var _tb_g: int = sp_g.get_u32()
			var lat_i: int = sp_g.get_32()
			var lon_i: int = sp_g.get_32()
			var alt_g: float = sp_g.get_float()
			if rov != null and (lat_i != 0 or lon_i != 0):
				var world_g: Vector3 = global_int_to_world(lat_i, lon_i, alt_g)
				rov.controller.set_guided_target(world_g, NAN)
				if rov.controller.mode != FlightController.Mode.GUIDED:
					_evaluate_mode_request(FlightController.Mode.GUIDED, rov)
					rov.controller.set_guided_target(world_g, NAN)

		MSG_MISSION_REQUEST_LIST:
			var padded_ml: PackedByteArray = _pad_payload(payload, 3)
			var mtype_l: int = int(padded_ml[2])
			var arr_l: Array = missions.get(mtype_l, []) as Array
			_send_mission_count(arr_l.size(), mtype_l, src_sys, src_comp)

		MSG_MISSION_CLEAR_ALL:
			var padded_mc2: PackedByteArray = _pad_payload(payload, 3)
			var mtype_c: int = int(padded_mc2[2])
			missions[mtype_c] = []
			if mtype_c == 0:
				_last_reached_wp_sent = -1
				_wp_actions.clear()
				if rov != null:
					rov.controller.set_mission_waypoints([])
			_send_mission_ack(MAV_MISSION_ACCEPTED, mtype_c, src_sys, src_comp)

		MSG_MISSION_COUNT:
			var padded_cnt: PackedByteArray = _pad_payload(payload, 5)
			var sp_cnt := StreamPeerBuffer.new()
			sp_cnt.big_endian = false
			sp_cnt.data_array = padded_cnt
			var cnt_in: int = sp_cnt.get_u16()
			var _ts_c: int = sp_cnt.get_u8()
			var _tc_c: int = sp_cnt.get_u8()
			var mtype_in: int = sp_cnt.get_u8()
			if mtype_in == 0:
				_last_reached_wp_sent = -1
			if cnt_in == 0:
				missions[mtype_in] = []
				if mtype_in == 0 and rov != null:
					rov.controller.set_mission_waypoints([])
				_send_mission_ack(MAV_MISSION_ACCEPTED, mtype_in, src_sys, src_comp)
			else:
				_mission_upload_active = true
				_mission_upload_type = mtype_in
				_mission_upload_expected = cnt_in
				_mission_upload_buf.clear()
				_send_mission_request_int(0, mtype_in, src_sys, src_comp)

		MSG_MISSION_REQUEST_INT, MSG_MISSION_REQUEST:
			var padded_mr: PackedByteArray = _pad_payload(payload, 5)
			var sp_mr := StreamPeerBuffer.new()
			sp_mr.big_endian = false
			sp_mr.data_array = padded_mr
			var seq_r: int = sp_mr.get_u16()
			var _ts_r2: int = sp_mr.get_u8()
			var _tc_r2: int = sp_mr.get_u8()
			var mtype_r: int = sp_mr.get_u8()
			var arr_r: Array = missions.get(mtype_r, []) as Array
			if seq_r >= 0 and seq_r < arr_r.size():
				_send_mission_item_int(arr_r[seq_r] as Dictionary, mtype_r, src_sys, src_comp)

		MSG_MISSION_ITEM_INT:
			var padded_mi: PackedByteArray = _pad_payload(payload, 38)
			var sp_mi := StreamPeerBuffer.new()
			sp_mi.big_endian = false
			sp_mi.data_array = padded_mi
			var mp1: float = sp_mi.get_float()
			var mp2: float = sp_mi.get_float()
			var mp3: float = sp_mi.get_float()
			var mp4: float = sp_mi.get_float()
			var mx: int = sp_mi.get_32()
			var my: int = sp_mi.get_32()
			var mz: float = sp_mi.get_float()
			var mseq: int = sp_mi.get_u16()
			var mcmd: int = sp_mi.get_u16()
			var _mts: int = sp_mi.get_u8()
			var _mtc: int = sp_mi.get_u8()
			var mframe: int = sp_mi.get_u8()
			var mcur: int = sp_mi.get_u8()
			var mauto: int = sp_mi.get_u8()
			var mtype_mi: int = sp_mi.get_u8()

			var item_d: Dictionary = {
				"seq": mseq, "command": mcmd, "frame": mframe,
				"current": mcur, "autocontinue": mauto,
				"param1": mp1, "param2": mp2, "param3": mp3, "param4": mp4,
				"x": mx, "y": my, "z": mz,
			}
			# Guided mode one-shot waypoint (current == 2)
			if mcur == 2 and rov != null:
				var gw: Vector3 = global_int_to_world(mx, my, mz)
				rov.controller.set_guided_target(gw, NAN)
				gcs_mode_requested.emit(FlightController.Mode.GUIDED)
				rov.controller.set_guided_target(gw, NAN)
				_send_mission_ack(MAV_MISSION_ACCEPTED, mtype_mi, src_sys, src_comp)
			elif _mission_upload_active and mtype_mi == _mission_upload_type:
				if mseq == _mission_upload_buf.size():
					_mission_upload_buf.append(item_d)
				if _mission_upload_buf.size() >= _mission_upload_expected:
					missions[_mission_upload_type] = _mission_upload_buf.duplicate(true)
					_mission_upload_active = false
					if _mission_upload_type == 0:
						_apply_mission_to_controller(rov)
					_send_mission_ack(MAV_MISSION_ACCEPTED, _mission_upload_type, src_sys, src_comp)
					send_statustext("MISSION UPLOADED (%d WPs)" % _mission_upload_expected, 6)
				else:
					_send_mission_request_int(_mission_upload_buf.size(), _mission_upload_type, src_sys, src_comp)

		MSG_REQUEST_DATA_STREAM:
			# Already streaming telemetry automatically; acknowledge cleanly
			pass

		MSG_COMMAND_LONG:
			var padded_cl: PackedByteArray = _pad_payload(payload, 33)
			var sp_cl := StreamPeerBuffer.new()
			sp_cl.big_endian = false
			sp_cl.data_array = padded_cl
			var p1: float = sp_cl.get_float()
			var p2: float = sp_cl.get_float()
			var p3: float = sp_cl.get_float()
			var p4: float = sp_cl.get_float()
			var p5: float = sp_cl.get_float()
			var p6: float = sp_cl.get_float()
			var p7: float = sp_cl.get_float()
			var cmd: int = sp_cl.get_u16()
			_dispatch_command(cmd, p1, p2, p3, p4, p5, p6, p7, false, 0, 0, 0.0, rov, src_sys, src_comp, tgt_comp)

		MSG_COMMAND_INT:
			var padded_ci: PackedByteArray = _pad_payload(payload, 35)
			var sp_ci := StreamPeerBuffer.new()
			sp_ci.big_endian = false
			sp_ci.data_array = padded_ci
			var ip1: float = sp_ci.get_float()
			var ip2: float = sp_ci.get_float()
			var ip3: float = sp_ci.get_float()
			var ip4: float = sp_ci.get_float()
			var ix: int = sp_ci.get_32()
			var iy: int = sp_ci.get_32()
			var iz: float = sp_ci.get_float()
			var icmd: int = sp_ci.get_u16()
			_dispatch_command(icmd, ip1, ip2, ip3, ip4, float(ix), float(iy), iz, true, ix, iy, iz, rov, src_sys, src_comp, tgt_comp)


func _dispatch_command(
	cmd: int, p1: float, p2: float, p3: float, p4: float, p5: float, p6: float, p7: float,
	is_int: bool, ix: int, iy: int, iz: float,
	rov: ROVVehicle, src_sys: int, src_comp: int, target_comp: int = COMP_ID
) -> void:
	var ack_comp: int = COMP_ID_CAMERA if target_comp == COMP_ID_CAMERA else COMP_ID
	if target_comp != 0 and target_comp != COMP_ID and target_comp != COMP_ID_CAMERA and target_comp != -1:
		return
	match cmd:
		MAV_CMD_COMPONENT_ARM_DISARM:
			var want_arm: bool = p1 > 0.5
			var arm_res: Dictionary = _evaluate_arm_request(want_arm, rov)
			_send_command_ack(cmd, int(arm_res["result"]), src_sys, src_comp, ack_comp)
			var arm_reason: String = str(arm_res.get("reason", ""))
			if not arm_reason.is_empty():
				send_statustext(arm_reason, 6 if bool(arm_res["ok"]) else 4)
			if bool(arm_res["ok"]):
				gcs_activity_detected.emit()

		MAV_CMD_DO_SET_MODE:
			var mode_res: Dictionary = _evaluate_mode_request(ardusub_to_flight_mode(int(roundf(p2))), rov)
			_send_command_ack(cmd, int(mode_res["result"]), src_sys, src_comp, ack_comp)
			var mode_reason: String = str(mode_res.get("reason", ""))
			if not mode_reason.is_empty():
				send_statustext(mode_reason, 6 if bool(mode_res["ok"]) else 4)
			if bool(mode_res["ok"]):
				gcs_activity_detected.emit()

		MAV_CMD_DO_MOTOR_TEST:
			var motor_idx: int = int(roundf(p1)) - 1
			var thr_type: int = int(roundf(p2))
			var thr_norm: float = 0.0
			if thr_type == 1: # PWM (1100..1900)
				thr_norm = clampf((p3 - 1500.0) / 400.0, -1.0, 1.0)
			elif thr_type == 2: # PILOT normalized (-1..1)
				thr_norm = clampf(p3, -1.0, 1.0)
			else: # PERCENT (-100..100)
				thr_norm = clampf(p3 / 100.0, -1.0, 1.0)
			var dur_s: float = p4 if p4 > 0.001 else (2.0 if absf(thr_norm) > 0.01 else 0.0)
			if is_in_workshop:
				_send_command_ack(cmd, MAV_RESULT_TEMPORARILY_REJECTED, src_sys, src_comp, ack_comp)
				send_statustext("MOTOR TEST REJECTED: VEHICLE IN WORKSHOP BENCH", 4)
			elif rov == null or rov.config == null or motor_idx < 0 or motor_idx >= rov.config.thrusters.size():
				_send_command_ack(cmd, MAV_RESULT_DENIED, src_sys, src_comp, ack_comp)
			else:
				gcs_motor_test_requested.emit(motor_idx, thr_norm, dur_s)
				_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, ack_comp)
				gcs_activity_detected.emit()

		MAV_CMD_DO_MOUNT_CONTROL, MAV_CMD_DO_GIMBAL_MANAGER_PITCHYAW:
			var tilt_d: float = p1 * 0.01 if (cmd == MAV_CMD_DO_MOUNT_CONTROL and absf(p1) > 90.0) else p1
			gcs_mount_tilt_requested.emit(clampf(tilt_d, -55.0, 55.0))
			_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, ack_comp)

		MAV_CMD_DO_SET_SERVO:
			gcs_servo_requested.emit(int(roundf(p1)), int(roundf(p2)))
			_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, ack_comp)

		MAV_CMD_DO_GRIPPER:
			# p2: 0=RELEASE, 1=GRAB, 2=TOGGLE
			if is_in_workshop:
				_send_command_ack(cmd, MAV_RESULT_TEMPORARILY_REJECTED, src_sys, src_comp, ack_comp)
				send_statustext("GRIPPER REJECTED: VEHICLE IN WORKSHOP BENCH", 4)
			elif rov != null:
				var ft: String = rov.config.get_front_tool_id() if rov.config != null else "none"
				var gt: String = rov.config.get_gripper_type() if rov.config != null else "none"
				var has_grip_tool: bool = (ft == "newton" or ft == "heavy_arm_5dof" or gt in ["newton", "heavy_arm_5dof", "gripper"])
				var blocked: bool = rov.is_tools_locked_by_bms() or rov.battery_dead or (rov.damage != null and rov.damage.enclosure_imploded) or not has_grip_tool
				if blocked:
					_send_command_ack(cmd, MAV_RESULT_DENIED, src_sys, src_comp, ack_comp)
					send_statustext("GRIPPER DENIED: BMS LOCK / DEAD / NOT INSTALLED", 4)
				else:
					var g_act: int = clampi(int(roundf(p2)), 0, 2)
					gcs_gripper_requested.emit(g_act)
					_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, ack_comp)
			else:
				_send_command_ack(cmd, MAV_RESULT_DENIED, src_sys, src_comp, ack_comp)

		MAV_CMD_IMAGE_START_CAPTURE, MAV_CMD_DO_DIGICAM_CONTROL:
			gcs_photo_requested.emit()
			_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, ack_comp)

		MAV_CMD_IMAGE_STOP_CAPTURE:
			_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, ack_comp)

		MAV_CMD_VIDEO_START_CAPTURE, MAV_CMD_VIDEO_STOP_CAPTURE:
			var v_res: int = MAV_RESULT_ACCEPTED if video_stream_active else MAV_RESULT_UNSUPPORTED
			_send_command_ack(cmd, v_res, src_sys, src_comp, ack_comp)

		MAV_CMD_REQUEST_CAMERA_INFORMATION:
			_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, COMP_ID_CAMERA)
			_send_camera_information(rov)

		MAV_CMD_REQUEST_VIDEO_STREAM_INFORMATION:
			_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, COMP_ID_CAMERA)
			_send_video_stream_information()

		MAV_CMD_DO_REPOSITION:
			if is_in_workshop:
				_send_command_ack(cmd, MAV_RESULT_TEMPORARILY_REJECTED, src_sys, src_comp, ack_comp)
			else:
				if rov != null:
					var rep_pos: Vector3
					if is_int:
						rep_pos = global_int_to_world(ix, iy, iz)
					else:
						rep_pos = global_int_to_world(int(round(p5 * 1e7)), int(round(p6 * 1e7)), p7)
					var yaw_r: float = -p4 if not is_nan(p4) and absf(p4) <= TAU else NAN
					rov.controller.set_guided_target(rep_pos, yaw_r)
					if rov.controller.mode != FlightController.Mode.GUIDED:
						_evaluate_mode_request(FlightController.Mode.GUIDED, rov)
						rov.controller.set_guided_target(rep_pos, yaw_r)
				_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, ack_comp)

		MAV_CMD_MISSION_START:
			if is_in_workshop:
				_send_command_ack(cmd, MAV_RESULT_TEMPORARILY_REJECTED, src_sys, src_comp, ack_comp)
				send_statustext("MISSION START REJECTED: VEHICLE IN WORKSHOP BENCH", 4)
			elif rov != null:
				_last_reached_wp_sent = -1
				var wps_applied: Array[Vector3] = _apply_mission_to_controller(rov)
				if wps_applied.is_empty():
					_send_command_ack(cmd, MAV_RESULT_DENIED, src_sys, src_comp, ack_comp)
					send_statustext("MISSION START DENIED: NO NAV WAYPOINTS", 4)
				else:
					var m_start_res: Dictionary = _evaluate_mode_request(FlightController.Mode.AUTO, rov)
					_send_command_ack(cmd, int(m_start_res["result"]), src_sys, src_comp, ack_comp)
			else:
				_send_command_ack(cmd, MAV_RESULT_DENIED, src_sys, src_comp, ack_comp)

		MAV_CMD_PREFLIGHT_CALIBRATION:
			if rov != null:
				# p3 == 1 zero pressure sensor
				if absf(p3 - 1.0) < 0.1:
					rov.baro_depth_offset_m = 0.0
				rov.controller.level_attitude_trim()
			_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, ack_comp)
			send_statustext("Calibration successful (IMU/Bar30 Zeroed)", 6)

		MAV_CMD_PREFLIGHT_REBOOT_SHUTDOWN:
			_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, ack_comp)
			if int(roundf(p1)) >= 1:
				send_statustext("ROVLab vehicle soft-resetting to dive spawn...", 6)
				gcs_reboot_requested.emit()

		MAV_CMD_REQUEST_AUTOPILOT_CAPABILITIES:
			_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, ack_comp)
			_send_autopilot_version()

		MAV_CMD_SET_MESSAGE_INTERVAL:
			_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, ack_comp)

		MAV_CMD_REQUEST_MESSAGE:
			var req_id: int = int(roundf(p1))
			match req_id:
				MSG_AUTOPILOT_VERSION:
					_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, ack_comp)
					_send_autopilot_version()
				MSG_CAMERA_INFORMATION:
					_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, COMP_ID_CAMERA)
					_send_camera_information(rov)
				MSG_VIDEO_STREAM_INFORMATION:
					_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, COMP_ID_CAMERA)
					_send_video_stream_information()
				MSG_HOME_POSITION:
					_send_command_ack(cmd, MAV_RESULT_ACCEPTED, src_sys, src_comp, ack_comp)
					_send_home_position()
				_:
					_send_command_ack(cmd, MAV_RESULT_UNSUPPORTED, src_sys, src_comp, ack_comp)

		_:
			_send_command_ack(cmd, MAV_RESULT_UNSUPPORTED, src_sys, src_comp, ack_comp)


func _apply_mission_to_controller(rov: ROVVehicle) -> Array[Vector3]:
	var wps: Array[Vector3] = []
	_wp_actions.clear()
	_wp_speed_mps = -1.0
	var arr: Array = missions.get(0, []) as Array
	var spawn_fallback: Vector3 = rov.global_position if rov != null else Vector3.ZERO
	_home_world = spawn_fallback
	for item_v in arr:
		if not (item_v is Dictionary):
			continue
		var item: Dictionary = item_v as Dictionary
		var seq_i: int = int(item.get("seq", -1))
		var cmd_i: int = int(item.get("command", 0))
		var frame_i: int = int(item.get("frame", 3))
		var mx: int = int(item.get("x", 0))
		var my: int = int(item.get("y", 0))
		var mz: float = float(item.get("z", -2.0))
		if seq_i == 0:
			if frame_i != 1 and (mx != 0 or my != 0):
				_home_world = global_int_to_world(mx, my, mz)
			continue
		match cmd_i:
			178: # MAV_CMD_DO_CHANGE_SPEED
				var spd: float = float(item.get("param2", 0.0))
				if spd > 0.0:
					_wp_speed_mps = maxf(0.1, spd)
			183, 211: # MAV_CMD_DO_SET_SERVO, MAV_CMD_DO_GRIPPER
				var act_key: int = wps.size()
				if not _wp_actions.has(act_key):
					_wp_actions[act_key] = []
				(_wp_actions[act_key] as Array).append(item.duplicate(true))
			20: # MAV_CMD_NAV_RETURN_TO_LAUNCH
				wps.append(_home_world)
			16, 17, 19, 82: # NAV_WAYPOINT, LOITER_UNLIM, LOITER_TIME, SPLINE_WAYPOINT
				if frame_i != 1 and (mx != 0 or my != 0):
					wps.append(global_int_to_world(mx, my, mz))
			_:
				pass
	if rov != null:
		rov.controller.set_mission_waypoints(wps, true)
	return wps


func _has_any_rc_axis_override() -> bool:
	for ci in range(6):
		var v: int = rc_override_pwm[ci]
		if v > 0 and v < 65535:
			return true
	return false


# ---------------------------------------------------------------------------
# Wire-Spec MAVLink v2 Framing, Zero-Truncation & CRC-16/MCRF4XX
# ---------------------------------------------------------------------------
static func crc_accumulate(byte_val: int, crc: int) -> int:
	var tmp: int = (byte_val ^ (crc & 0xFF)) & 0xFF
	tmp = (tmp ^ ((tmp << 4) & 0xFF)) & 0xFF
	return (((crc >> 8) & 0xFF) ^ (tmp << 8) ^ (tmp << 3) ^ (tmp >> 4)) & 0xFFFF


static func compute_crc(bytes: PackedByteArray, start_idx: int, end_exclusive: int, crc_extra: int) -> int:
	var crc: int = 0xFFFF
	for i in range(start_idx, end_exclusive):
		crc = crc_accumulate(bytes[i], crc)
	crc = crc_accumulate(crc_extra & 0xFF, crc)
	return crc


static func build_v2_frame(msgid: int, payload: PackedByteArray, seq: int = 0, sysid: int = 1, compid: int = 1) -> PackedByteArray:
	if not CRC_EXTRA.has(msgid):
		return PackedByteArray()
	var trimmed_len: int = payload.size()
	while trimmed_len > 1 and payload[trimmed_len - 1] == 0:
		trimmed_len -= 1

	var frame := PackedByteArray()
	frame.resize(10 + trimmed_len + 2)
	frame[0] = MAVLINK_V2_STX
	frame[1] = trimmed_len & 0xFF
	frame[2] = 0
	frame[3] = 0
	frame[4] = seq & 0xFF
	frame[5] = sysid & 0xFF
	frame[6] = compid & 0xFF
	frame[7] = msgid & 0xFF
	frame[8] = (msgid >> 8) & 0xFF
	frame[9] = (msgid >> 16) & 0xFF
	for i in range(trimmed_len):
		frame[10 + i] = payload[i]

	var crc: int = compute_crc(frame, 1, 10 + trimmed_len, int(CRC_EXTRA[msgid]))
	frame[10 + trimmed_len] = crc & 0xFF
	frame[11 + trimmed_len] = (crc >> 8) & 0xFF
	return frame


static func parse_packet(pkt: PackedByteArray) -> Dictionary:
	if pkt.size() < 8:
		return {"ok": false, "error": "short"}
	var stx: int = pkt[0]
	var plen: int = pkt[1]
	var header_len: int = 0
	var msgid: int = 0
	var sysid: int = 0
	var compid: int = 0

	if stx == MAVLINK_V2_STX:
		if pkt.size() < 12 + plen:
			return {"ok": false, "error": "trunc_v2"}
		header_len = 10
		sysid = pkt[5]
		compid = pkt[6]
		msgid = int(pkt[7]) | (int(pkt[8]) << 8) | (int(pkt[9]) << 16)
	elif stx == MAVLINK_V1_STX:
		if pkt.size() < 8 + plen:
			return {"ok": false, "error": "trunc_v1"}
		header_len = 6
		sysid = pkt[3]
		compid = pkt[4]
		msgid = int(pkt[5])
	else:
		return {"ok": false, "error": "bad_stx"}

	var crc_rx: int = int(pkt[header_len + plen]) | (int(pkt[header_len + plen + 1]) << 8)
	if CRC_EXTRA.has(msgid):
		var crc_calc: int = compute_crc(pkt, 1, header_len + plen, int(CRC_EXTRA[msgid]))
		if crc_rx != crc_calc:
			return {"ok": false, "error": "bad_crc", "msgid": msgid}

	var pay: PackedByteArray = pkt.slice(header_len, header_len + plen)
	return {
		"ok": true,
		"version": 2 if stx == MAVLINK_V2_STX else 1,
		"sysid": sysid,
		"compid": compid,
		"msgid": msgid,
		"payload": pay,
	}


static func _pad_payload(src: PackedByteArray, target_len: int) -> PackedByteArray:
	if src.size() >= target_len:
		return src
	var out := PackedByteArray()
	out.resize(target_len)
	out.fill(0)
	for i in range(src.size()):
		out[i] = src[i]
	return out


static func flight_mode_to_ardusub(mode_id: int) -> int:
	match mode_id:
		FlightController.Mode.STABILIZE: return 0
		FlightController.Mode.DEPTH_HOLD: return 2
		FlightController.Mode.AUTO: return 3
		FlightController.Mode.GUIDED: return 4
		FlightController.Mode.SURFACE: return 9
		FlightController.Mode.POS_HOLD: return 16
		FlightController.Mode.ALTITUDE_HOLD: return 21
		_: return 19 # MANUAL


static func ardusub_to_flight_mode(custom_mode: int) -> int:
	match custom_mode:
		0: return FlightController.Mode.STABILIZE
		2: return FlightController.Mode.DEPTH_HOLD
		3: return FlightController.Mode.AUTO
		4: return FlightController.Mode.GUIDED
		9: return FlightController.Mode.SURFACE
		16: return FlightController.Mode.POS_HOLD
		21: return FlightController.Mode.ALTITUDE_HOLD
		_: return FlightController.Mode.MANUAL
