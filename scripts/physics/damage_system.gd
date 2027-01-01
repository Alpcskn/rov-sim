class_name DamageSystem
extends RefCounted

## Regional Subsea ROV Damage, Failure & Maintenance Model:
##   - Front Acrylic Dome Scratches / Cracks (impact > 2.2 m/s, z < -0.15) -> shader distortion
##   - Internal Electronics Tube Leak Sensor (impact > 3.8 m/s or > crush depth) -> +0.08 kg/s water ingress!
##   - Left / Right Lumen Headlamp Flicker & Burnout (impact > 2.0 m/s on front corners)
##   - Propeller Blade Damage (efficiency 1.0 -> 0.55 -> 0.0 + imbalance torque) & Ghost-Net Fouling

const PRESSURE_EVENT := "⚠ BASINÇ UYARISI"
const LEAK_RATE_KG_S: float = 0.08
const MAX_LEAK_WATER_KG: float = 6.5

var dome_scratch_level: float = 0.0 # 0.0 .. 1.0
var leak_detected: bool = false
var leak_water_kg: float = 0.0
var enclosure_imploded: bool = false
var pressure_warning_active: bool = false

# 2 = OK, 1 = FLICKER, 0 = BURNED OUT
var light_states: PackedInt32Array = PackedInt32Array()
# 1.0 = healthy, 0.55 = chipped blade, 0.0 = jammed/broken
var thruster_efficiency: PackedFloat32Array = PackedFloat32Array()
var _pre_foul_efficiency: PackedFloat32Array = PackedFloat32Array()
var thruster_fouled: PackedByteArray = PackedByteArray()
var esc_burned: PackedByteArray = PackedByteArray()
var esc_thermal_stress: PackedFloat32Array = PackedFloat32Array()

var last_damage_event: String = ""
var damage_event_timer: float = 0.0
var _pending_events: Array[String] = []
var _impact_cooldown: float = 0.0
var _creak_cooldown: float = 0.0


func reset_for_config(num_thrusters: int, num_lights: int) -> void:
	dome_scratch_level = 0.0
	leak_detected = false
	leak_water_kg = 0.0
	enclosure_imploded = false
	pressure_warning_active = false
	light_states.resize(maxi(2, num_lights))
	light_states.fill(2)
	var nt: int = maxi(1, num_thrusters)
	thruster_efficiency.resize(nt)
	thruster_efficiency.fill(1.0)
	_pre_foul_efficiency.resize(nt)
	_pre_foul_efficiency.fill(1.0)
	thruster_fouled.resize(nt)
	thruster_fouled.fill(0)
	esc_burned.resize(nt)
	esc_burned.fill(0)
	esc_thermal_stress.resize(nt)
	esc_thermal_stress.fill(0.0)
	last_damage_event = ""
	damage_event_timer = 0.0
	_pending_events.clear()
	_impact_cooldown = 0.0
	_creak_cooldown = 0.0


func repair_all(silent: bool = false) -> void:
	dome_scratch_level = 0.0
	leak_detected = false
	leak_water_kg = 0.0
	enclosure_imploded = false
	pressure_warning_active = false
	light_states.fill(2)
	thruster_efficiency.fill(1.0)
	_pre_foul_efficiency.fill(1.0)
	thruster_fouled.fill(0)
	esc_burned.fill(0)
	esc_thermal_stress.fill(0.0)
	if silent:
		last_damage_event = ""
		damage_event_timer = 0.0
	else:
		_push_event("BAKIM TAMAMLANDI: Gövde, Kubbe, ESC Kartları, Fenerler ve Motorlar %100 Onarıldı!")


func step(dt: float, depth_m: float, crush_depth_m: float, max_leak_kg: float = MAX_LEAK_WATER_KG) -> void:
	if _impact_cooldown > 0.0:
		_impact_cooldown = maxf(0.0, _impact_cooldown - dt)
	if _creak_cooldown > 0.0:
		_creak_cooldown = maxf(0.0, _creak_cooldown - dt)
	if damage_event_timer > 0.0:
		damage_event_timer = maxf(0.0, damage_event_timer - dt)

	var cap_kg: float = maxf(0.1, max_leak_kg)
	if enclosure_imploded:
		leak_water_kg = cap_kg
		return

	var ratio: float = depth_m / maxf(1.0, crush_depth_m)
	pressure_warning_active = ratio >= 0.80

	if ratio >= 0.80 and ratio < 0.95 and _creak_cooldown <= 0.0:
		_creak_cooldown = 4.2
		_push_event(PRESSURE_EVENT + " (%%%d): Gövde gıcırdıyor — yüzeye yükselin!" % int(roundf(ratio * 100.0)))

	if ratio >= 0.95 and not leak_detected:
		leak_detected = true
		dome_scratch_level = maxf(dome_scratch_level, 0.45)
		_push_event("💧 LEAK SENSOR: Yüksek basınç sızıntısı (%%%d) — acil yüzeye çık!" % int(roundf(ratio * 100.0)))

	if leak_detected:
		var over_mul: float = 1.0 + maxf(0.0, ratio - 0.95) * 18.0
		leak_water_kg = minf(cap_kg, leak_water_kg + LEAK_RATE_KG_S * over_mul * dt)

	if ratio >= 1.20 or (leak_detected and leak_water_kg >= cap_kg * 0.999):
		enclosure_imploded = true
		leak_detected = true
		leak_water_kg = cap_kg
		dome_scratch_level = 1.0
		_push_event("💥 HAZNE PATLADI (IMPLOSION)! Araç devre dışı — SIGNAL LOST!")


func burn_esc(thruster_idx: int, temp_c: float) -> bool:
	if thruster_idx < 0 or thruster_idx >= esc_burned.size():
		return false
	if esc_burned[thruster_idx] == 1:
		return false
	esc_burned[thruster_idx] = 1
	esc_thermal_stress[thruster_idx] = 1.0
	thruster_efficiency[thruster_idx] = 0.0
	_push_event("🔥 ESC #%d YANDI (%.0f°C)! Kalıcı devre dışı — TMS Bakım [H] gerekir!" % [thruster_idx + 1, temp_c])
	return true


func is_esc_burned(thruster_idx: int) -> bool:
	if thruster_idx < 0 or thruster_idx >= esc_burned.size():
		return false
	return esc_burned[thruster_idx] == 1


func get_burned_esc_count() -> int:
	var c: int = 0
	for b in esc_burned:
		if b == 1:
			c += 1
	return c


func register_impact(impact_speed_mps: float, contact_local: Vector3, thrusters: Array = []) -> Array[String]:
	var typed_cfg: Array[Dictionary] = []
	for t in thrusters:
		if t is Dictionary:
			typed_cfg.append(t as Dictionary)
	return process_impact(impact_speed_mps, contact_local, typed_cfg)


func process_impact(impact_speed_mps: float, contact_local: Vector3, thrusters_cfg: Array[Dictionary]) -> Array[String]:
	var triggered: Array[String] = []
	if _impact_cooldown > 0.0 or impact_speed_mps < 1.8:
		return triggered
	_impact_cooldown = 0.35

	# 1) Front Acrylic Dome / Camera Scratch & Leak
	if impact_speed_mps > 2.2 and contact_local.z < -0.15:
		var delta_s: float = clampf((impact_speed_mps - 2.0) * 0.26, 0.16, 0.50)
		dome_scratch_level = clampf(dome_scratch_level + delta_s, 0.0, 1.0)
		var m_dome: String = "⚠ ÖN KUBBE ÇİZİLDİ / ÇATLAĞI (%%%d)" % int(roundf(dome_scratch_level * 100.0))
		_push_event(m_dome)
		triggered.append(m_dome)

	if impact_speed_mps > 3.8:
		if not leak_detected:
			leak_detected = true
			var m_leak: String = "💧 SIZINTI ALARMI (LEAK DETECTED)! İç tüpe su doluyor (+0.08 kg/sn)!"
			_push_event(m_leak)
			triggered.append(m_leak)

	# 2) Front-Left / Front-Right Headlamp Fault (Flicker -> Dead)
	if impact_speed_mps > 2.0 and contact_local.z < -0.04 and light_states.size() > 0:
		var side_idx: int = 0 if contact_local.x <= 0.0 else mini(1, light_states.size() - 1)
		if light_states[side_idx] > 0:
			light_states[side_idx] -= 1
			var side_lbl: String = "SOL" if side_idx == 0 else "SAĞ"
			var st_lbl: String = "TİTRİYOR (ARIZA)" if light_states[side_idx] == 1 else "TAMAMEN SÖNDÜ!"
			var m_l: String = "⚠ %s FENER %s" % [side_lbl, st_lbl]
			_push_event(m_l)
			triggered.append(m_l)

	# 3) Propeller Blade Chip / Jam on nearest Thruster (tight 0.22 m per-thruster radius)
	if impact_speed_mps > 1.8 and not thrusters_cfg.is_empty():
		var best_i: int = -1
		var best_d: float = 0.22
		for i in range(thrusters_cfg.size()):
			var tp: Vector3 = ROVConfig.get_thruster_pos_local(thrusters_cfg[i])
			var d: float = contact_local.distance_to(tp)
			if d < best_d:
				best_d = d
				best_i = i
		if best_i >= 0 and best_i < thruster_efficiency.size():
			var cur_eff: float = thruster_efficiency[best_i]
			if cur_eff > 0.70:
				thruster_efficiency[best_i] = 0.55
				var m_p: String = "⚠ PERVANE KANADI HASARI: M%d (Verim %%55 + Balanssızlık)" % (best_i + 1)
				_push_event(m_p)
				triggered.append(m_p)
			elif cur_eff > 0.10 and impact_speed_mps > 2.6:
				thruster_efficiency[best_i] = 0.0
				var m_j: String = "⚠ MOTOR KİLİTLENDİ: M%d (Verim %%0)" % (best_i + 1)
				_push_event(m_j)
				triggered.append(m_j)

	return triggered


func foul_thruster_with_net(thruster_idx: int) -> bool:
	if thruster_idx < 0 or thruster_idx >= thruster_efficiency.size():
		return false
	if thruster_fouled[thruster_idx] == 1:
		return false
	if _pre_foul_efficiency.size() != thruster_efficiency.size():
		var old_sz: int = _pre_foul_efficiency.size()
		_pre_foul_efficiency.resize(thruster_efficiency.size())
		for k in range(old_sz, _pre_foul_efficiency.size()):
			_pre_foul_efficiency[k] = thruster_efficiency[k]
	_pre_foul_efficiency[thruster_idx] = thruster_efficiency[thruster_idx]
	thruster_fouled[thruster_idx] = 1
	thruster_efficiency[thruster_idx] = 0.0
	_push_event("⚠ PERVANE AĞA DOLANDI! M%d kilitlendi — Atölyede Ağ Kesici ekipmanını takın ve [F] ile kesin!" % (thruster_idx + 1))
	return true


func clear_net_fouling() -> int:
	# Clears ONLY the net-fouling penalty — preserves physical impact efficiency loss & ESC burns!
	var freed: int = 0
	for i in range(thruster_fouled.size()):
		if thruster_fouled[i] == 1:
			thruster_fouled[i] = 0
			if i < esc_burned.size() and esc_burned[i] == 1:
				thruster_efficiency[i] = 0.0
			elif i < _pre_foul_efficiency.size():
				thruster_efficiency[i] = _pre_foul_efficiency[i]
			freed += 1
	if freed > 0:
		_push_event("✔ AĞ KESİLDİ: %d motor pervanesi kurtarıldı!" % freed)
	return freed


func has_any_damage() -> bool:
	if enclosure_imploded or dome_scratch_level > 0.01 or leak_detected or leak_water_kg > 0.01:
		return true
	for eb in esc_burned:
		if eb == 1:
			return true
	for ls in light_states:
		if ls < 2:
			return true
	for ef in thruster_efficiency:
		if ef < 0.99:
			return true
	return false


func get_damaged_thruster_count() -> int:
	var c: int = 0
	for ef in thruster_efficiency:
		if ef < 0.95:
			c += 1
	return c


func get_fouled_thruster_count() -> int:
	var c: int = 0
	for f in thruster_fouled:
		if f == 1:
			c += 1
	return c


func get_light_multiplier(light_idx: int, sim_time: float) -> float:
	if light_idx < 0 or light_idx >= light_states.size():
		return 1.0
	var st: int = light_states[light_idx]
	if st >= 2:
		return 1.0
	if st <= 0:
		return 0.0
	# Realistic intermittent damaged LED driver flicker
	var fl: float = sin(sim_time * 31.0 + float(light_idx) * 2.1) * sin(sim_time * 13.7)
	return 0.92 if fl > -0.15 else 0.14


func get_thruster_efficiency(idx: int) -> float:
	if idx < 0 or idx >= thruster_efficiency.size():
		return 1.0
	return thruster_efficiency[idx]


func pop_pending_events() -> Array[String]:
	var copy: Array[String] = _pending_events.duplicate()
	_pending_events.clear()
	return copy


func _push_event(msg: String) -> void:
	last_damage_event = msg
	damage_event_timer = 5.5
	_pending_events.append(msg)
