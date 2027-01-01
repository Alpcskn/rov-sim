extends Node

## BlueSim-Compatible ArduPilot SITL (--model JSON) UDP 9002 Physics Bridge.
## Receives 16-channel servo PWM packets (40-byte binary servo_packet magic=18458 OR JSON {"servos":[...]})
## from `sim_vehicle.py -v ArduSub --model JSON`, drives ROVVehicle thrusters directly,
## and replies with live Fossen 6-DoF IMU, attitude, velocity & NED position in JSON format.

const DEFAULT_PORT: int = 9002
const SITL_MAGIC: int = 18458
const MavlinkBridgeScript := preload("res://scripts/network/mavlink_bridge.gd")

var _udp := PacketPeerUDP.new()
var enabled: bool = false
var listen_port: int = DEFAULT_PORT
var sitl_connected: bool = false
var last_rx_age_s: float = 999.0
var rx_packet_count: int = 0
var tx_packet_count: int = 0
var frame_count: int = 0
var last_pwm_us: PackedInt32Array = PackedInt32Array()

var _peer_ip: String = ""
var _peer_port: int = 0
var _sim_time_s: float = 0.0


func _init() -> void:
	last_pwm_us.resize(16)
	last_pwm_us.fill(1500)


func start_bridge(port: int = DEFAULT_PORT) -> bool:
	stop_bridge()
	listen_port = port
	var err: Error = _udp.bind(listen_port, "127.0.0.1")
	if err != OK:
		err = _udp.bind(listen_port)
	if err != OK:
		enabled = false
		return false
	enabled = true
	sitl_connected = false
	last_rx_age_s = 999.0
	rx_packet_count = 0
	tx_packet_count = 0
	return true


func stop_bridge() -> void:
	enabled = false
	sitl_connected = false
	_udp.close()


func get_local_port() -> int:
	return _udp.get_local_port() if enabled else 0


func step_bridge(dt: float, rov: ROVVehicle) -> bool:
	if not enabled or rov == null:
		return false
	_sim_time_s += maxf(0.001, dt)
	last_rx_age_s += dt

	var got_pkt: bool = false
	while _udp.get_available_packet_count() > 0:
		var pkt: PackedByteArray = _udp.get_packet()
		var p_ip: String = _udp.get_packet_ip()
		var p_port: int = _udp.get_packet_port()
		var decoded: Dictionary = decode_sitl_packet(pkt)
		if bool(decoded.get("ok", false)):
			got_pkt = true
			rx_packet_count += 1
			last_rx_age_s = 0.0
			sitl_connected = true
			frame_count = int(decoded.get("frame_count", frame_count + 1))
			var pwms: PackedInt32Array = decoded["pwm_us"] as PackedInt32Array
			for k in range(mini(16, pwms.size())):
				last_pwm_us[k] = pwms[k]
			if not p_ip.is_empty() and p_port > 0:
				_peer_ip = p_ip
				_peer_port = p_port

	if last_rx_age_s > 1.5:
		sitl_connected = false
		rov.sitl_pwm_override_active = false
	elif sitl_connected and rov.config != null:
		var n_t: int = rov.config.thrusters.size()
		rov.sitl_pwm_cmds.resize(n_t)
		for i in range(n_t):
			var pwm_i: int = last_pwm_us[i] if i < last_pwm_us.size() else 1500
			rov.sitl_pwm_cmds[i] = clampf((float(pwm_i) - 1500.0) / 400.0, -1.0, 1.0)
		rov.sitl_pwm_override_active = true

	if got_pkt and not _peer_ip.is_empty() and _peer_port > 0:
		var json_str: String = build_state_json(rov, _sim_time_s)
		_udp.set_dest_address(_peer_ip, _peer_port)
		_udp.put_packet(json_str.to_utf8_buffer())
		tx_packet_count += 1

	return got_pkt


static func decode_sitl_packet(pkt: PackedByteArray) -> Dictionary:
	# 1) Standard 40-byte ArduPilot SITL JSON binary servo packet:
	#    uint16 magic(18458), uint16 frame_rate, uint32 frame_count, uint16 pwm[16]
	if pkt.size() >= 40:
		var sp := StreamPeerBuffer.new()
		sp.big_endian = false
		sp.data_array = pkt
		var magic: int = sp.get_u16()
		if magic == SITL_MAGIC:
			var rate_hz: int = sp.get_u16()
			var f_cnt: int = sp.get_u32()
			var pwms := PackedInt32Array()
			pwms.resize(16)
			for i in range(16):
				pwms[i] = clampi(sp.get_u16(), 800, 2200)
			return {"ok": true, "rate_hz": rate_hz, "frame_count": f_cnt, "pwm_us": pwms}

	# 2) Fallback JSON packet: {"servos":[1500,...]}
	if pkt.size() > 2 and pkt[0] == 123: # '{'
		var parsed: Variant = JSON.parse_string(pkt.get_string_from_utf8())
		if parsed is Dictionary:
			var d := parsed as Dictionary
			var arr_v: Variant = d.get("servos", d.get("pwm", []))
			if arr_v is Array:
				var pwms_j := PackedInt32Array()
				pwms_j.resize(16)
				pwms_j.fill(1500)
				var arr := arr_v as Array
				for i in range(mini(16, arr.size())):
					pwms_j[i] = clampi(int(arr[i]), 800, 2200)
				return {"ok": true, "rate_hz": 200, "frame_count": int(d.get("frame_count", 1)), "pwm_us": pwms_j}

	return {"ok": false}


static func encode_sitl_pwm_packet(pwm_us: Array, f_cnt: int = 1, rate_hz: int = 200) -> PackedByteArray:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u16(SITL_MAGIC)
	sp.put_u16(rate_hz)
	sp.put_u32(f_cnt)
	for i in range(16):
		var v: int = clampi(int(pwm_us[i]), 800, 2200) if i < pwm_us.size() else 1500
		sp.put_u16(v)
	return sp.data_array


static func build_state_json(rov: ROVVehicle, sim_time_s: float) -> String:
	var b: Basis = rov.global_transform.basis
	var b_inv: Basis = b.inverse()
	var euler: Vector3 = b.get_euler(EULER_ORDER_YXZ)
	# Godot -> Aerospace NED mapping (North = -Z, East = +X, Down = -Y)
	var pos_ned := [-rov.global_position.z, rov.global_position.x, -rov.global_position.y]
	var vel_ned := [-rov.linear_velocity.z, rov.linear_velocity.x, -rov.linear_velocity.y]
	var ang_loc: Vector3 = b_inv * rov.angular_velocity
	var g_frd: Vector3 = MavlinkBridgeScript.godot_body_to_frd(ang_loc)
	var gyro_ned := [g_frd.x, g_frd.y, g_frd.z]
	var lin_acc := Vector3.ZERO
	if "_accel_world_filt" in rov:
		var a_val: Variant = rov.get("_accel_world_filt")
		if a_val is Vector3:
			lin_acc = a_val as Vector3
	var acc_loc: Vector3 = b_inv * (Vector3(0.0, ROVConfig.GRAVITY, 0.0) + lin_acc)
	var a_frd: Vector3 = MavlinkBridgeScript.godot_body_to_frd(acc_loc)
	var acc_ned := [a_frd.x, a_frd.y, a_frd.z]
	var att_ned := [
		-_wrap_pi(euler.z),
		euler.x,
		fposmod(-euler.y, TAU),
	]
	var payload := {
		"timestamp": snappedf(sim_time_s, 0.0001),
		"imu": {
			"gyro": gyro_ned,
			"accel_body": acc_ned,
		},
		"position": pos_ned,
		"attitude": att_ned,
		"velocity": vel_ned,
	}
	return "\n" + JSON.stringify(payload) + "\n"


static func _wrap_pi(a: float) -> float:
	var r: float = fmod(a + PI, TAU)
	if r < 0.0:
		r += TAU
	return r - PI
