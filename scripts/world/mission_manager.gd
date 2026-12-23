class_name MissionManager
extends Node

## Manages 5 selectable tactical underwater missions + Free Dive with performance grading (S/A/B/C).

signal mission_updated(status: Dictionary)

enum MissionType {
	FREE_TEST = 0,
	SLALOM_RINGS = 1,
	PIPELINE_INSPECT = 2,
	BLACKBOX_RECOVERY = 3,
	DEEP_STATION_KEEP = 4,
	EMERGENCY_TMS_RETURN = 5,
	COMMERCIAL_INSPECTION = 6,
	HEAVY_SALVAGE_OPS = 7,
}

var active_mission: int = MissionType.FREE_TEST
var elapsed_sec: float = 0.0
var completed: bool = false
var final_grade: String = ""

var _rings_done: Array[bool] = []
var _leaks_done: Array[bool] = []
var _station_hold_sec: float = 0.0
var _last_world: UnderwaterWorld = null


func start_mission(mission_id: int, world: UnderwaterWorld) -> void:
	_last_world = world
	active_mission = mission_id
	elapsed_sec = 0.0
	completed = false
	final_grade = ""
	_station_hold_sec = 0.0

	_rings_done.clear()
	for i in range(world.ring_positions.size()):
		_rings_done.append(false)
		world.set_ring_completed(i, false)

	_leaks_done.clear()
	for i in range(world.leak_positions.size()):
		_leaks_done.append(false)
		world.set_leak_inspected(i, false)

	world.reset_interactive_props()
	_emit_status()


func step(dt: float, rov: ROVVehicle, world: UnderwaterWorld) -> void:
	_last_world = world
	if active_mission == MissionType.FREE_TEST:
		_emit_status()
		return

	if not completed:
		elapsed_sec += dt

	var rov_pos: Vector3 = rov.global_position
	var was_done: bool = completed

	if active_mission == MissionType.SLALOM_RINGS:
		var done_count: int = 0
		for i in range(world.ring_positions.size()):
			if _rings_done[i]:
				done_count += 1
				continue
			if rov_pos.distance_to(world.ring_positions[i]) < 1.65:
				_rings_done[i] = true
				world.set_ring_completed(i, true)
				done_count += 1
		if done_count == world.ring_positions.size() and not world.ring_positions.is_empty():
			completed = true

	elif active_mission == MissionType.PIPELINE_INSPECT:
		var done_leaks: int = 0
		for i in range(world.leak_positions.size()):
			if _leaks_done[i]:
				done_leaks += 1
				continue
			var valve_sealed: bool = false
			for node in world.interactables:
				if is_instance_valid(node) and str(node.get_meta("kind", "")) == "valve" and int(node.get_meta("leak_idx", -1)) == i:
					valve_sealed = bool(node.get_meta("done", false))
			var d: float = rov_pos.distance_to(world.leak_positions[i])
			if valve_sealed or (d < 2.8 and rov.lights_enabled):
				_leaks_done[i] = true
				world.set_leak_inspected(i, true)
				done_leaks += 1
		if done_leaks == world.leak_positions.size() and not world.leak_positions.is_empty():
			completed = true

	elif active_mission == MissionType.BLACKBOX_RECOVERY:
		if world.recovered_items.has("Uçuş Kara Kutusu (Blackbox)"):
			completed = true

	elif active_mission == MissionType.DEEP_STATION_KEEP:
		var dist: float = rov_pos.distance_to(world.deep_station_pos)
		if dist < 2.2:
			_station_hold_sec = minf(8.0, _station_hold_sec + dt)
			if _station_hold_sec >= 8.0:
				completed = true
		else:
			_station_hold_sec = maxf(0.0, _station_hold_sec - dt * 0.5)

	elif active_mission == MissionType.EMERGENCY_TMS_RETURN:
		if rov_pos.distance_to(world.tms_dock_pos) < 1.35:
			completed = true

	elif active_mission == MissionType.COMMERCIAL_INSPECTION and world.hazards != null:
		var done_p: int = 0
		for bp in world.hazards.biofouled_patches:
			if bool(bp["photographed"]):
				done_p += 1
		if done_p >= 2:
			completed = true

	elif active_mission == MissionType.HEAVY_SALVAGE_OPS and world.hazards != null:
		if world.hazards.salvaged_heavy_count >= 1:
			completed = true

	if completed and not was_done:
		final_grade = _compute_grade(rov)

	_emit_status()


func _compute_grade(rov: ROVVehicle) -> String:
	var score: float = 100.0
	score -= maxf(0.0, (100.0 - rov.hull_health_pct) * 1.2)
	var par_time: float = 65.0
	if active_mission == MissionType.DEEP_STATION_KEEP:
		par_time = 25.0
	elif active_mission == MissionType.EMERGENCY_TMS_RETURN:
		par_time = 45.0
	if elapsed_sec > par_time:
		score -= (elapsed_sec - par_time) * 0.65
	if score >= 88.0: return "S"
	if score >= 74.0: return "A"
	if score >= 58.0: return "B"
	return "C"


func _emit_status() -> void:
	var rec_cnt: int = _last_world.recovered_items.size() if _last_world != null else 0
	var vlv_cnt: int = _last_world.sealed_valves_count if _last_world != null else 0

	var title: String = "Serbest Sualtı Sürüşü"
	var detail: String = "Numune: %d/3  |  Vana: %d/4  |  [F] Kıskaç  |  [Esc] Komuta Menüsü" % [rec_cnt, vlv_cnt]
	if active_mission == MissionType.FREE_TEST and _last_world != null:
		if _last_world.dive_site_id == "havuz":
			title = "Havuz: Eğitim & Kalibrasyon"
			var total_samples: int = maxi(6, _last_world.interactables.size())
			detail = "Numune: %d/%d  |  [F] Kıskaç  |  [Esc] Menü" % [rec_cnt, total_samples]
		elif _last_world.dive_site_id == "baraj_dalisi":
			title = "Baraj Dalışı: Penstock İnceleme"
			var done_cnt: int = 0
			for st in _last_world.site_inspection_targets:
				if bool(st.get("photographed", false)):
					done_cnt += 1
			detail = "Hedef: %d/%d  |  [L] Fener  [K] Lazer  [C] Foto" % [done_cnt, _last_world.site_inspection_targets.size()]
		elif _last_world.dive_site_id == "abisal_cukur":
			title = "Abisal Çukur: 350 m Basınç Testi"
			var ab_done: int = 0
			for st in _last_world.site_inspection_targets:
				if bool(st.get("photographed", false)):
					ab_done += 1
			detail = "Hedef: %d/%d  |  Numune: %d/3  |  [L] Fener" % [ab_done, _last_world.site_inspection_targets.size(), rec_cnt]
	match active_mission:
		MissionType.SLALOM_RINGS:
			title = "Görev 1: Slalom Kapı Parkuru"
			var c: int = 0
			for b in _rings_done:
				if b: c += 1
			detail = "Geçilen Kapı: %d / %d  |  Süre: %.1f sn" % [c, _rings_done.size(), elapsed_sec]
		MissionType.PIPELINE_INSPECT:
			title = "Görev 2: Boru Hattı & Vana Kapatma"
			var lc: int = 0
			for b in _leaks_done:
				if b: lc += 1
			detail = "Çözülen Kaçak: %d / %d  |  Süre: %.1f sn" % [lc, _leaks_done.size(), elapsed_sec]
		MissionType.BLACKBOX_RECOVERY:
			title = "Görev 3: Kara Kutu Kurtarma (2.2 kg)"
			detail = "Kara Kutuyu [F] ile al ve Kalibrasyon Havuzundaki sepete bırak!  |  Süre: %.1f sn" % elapsed_sec
		MissionType.DEEP_STATION_KEEP:
			title = "Görev 4: Hidrotermal Baca Sabit Kalma"
			detail = "Termal İstasyon Tutunma: %.1f / 8.0 sn  |  Süre: %.1f sn" % [_station_hold_sec, elapsed_sec]
		MissionType.EMERGENCY_TMS_RETURN:
			title = "Görev 5: Motor Arızalı TMS Acil Dönüş"
			detail = "M1 motoru devre dışı! RPI mikserle TMS Garajına (y=-2m, z=2.4m) yanaş!  |  Süre: %.1f sn" % elapsed_sec
		MissionType.COMMERCIAL_INSPECTION:
			title = "Görev 6: Ticari Temizlik & Lazerli Fotoğraf İncelemesi"
			var pc: int = 0
			var cc: int = 0
			if _last_world != null and _last_world.hazards != null:
				cc = _last_world.hazards.cleaned_patches_count
				for bp in _last_world.hazards.biofouled_patches:
					if bool(bp["photographed"]): pc += 1
			detail = "Temizlenen: %d/3  |  Onaylı Lazerli Foto: %d/2  |  [T] Fırça  [K] Lazer  [C] Foto  |  %.1f sn" % [cc, pc, elapsed_sec]
		MissionType.HEAVY_SALVAGE_OPS:
			title = "Görev 7: Ağır Kurtarma (Kaldırma Balonu +22 kgf)"
			var sc: int = _last_world.hazards.salvaged_heavy_count if (_last_world != null and _last_world.hazards != null) else 0
			detail = "Yüzeye Çıkarılan Ağır Yük: %d/1  |  [T] Kaldırma Balonu  [F] Bağla & Basılı Tut  |  %.1f sn" % [sc, elapsed_sec]

	if completed:
		detail += "  —  ● GÖREV TAMAMLANDI! [DERECE: %s]" % (final_grade if not final_grade.is_empty() else "A")

	mission_updated.emit({
		"mission_id": active_mission,
		"title": title,
		"detail": detail,
		"completed": completed,
		"grade": final_grade,
		"elapsed_sec": elapsed_sec,
	})
