class_name OpenOceanMissionDirector
extends Node3D

## Procedural Infinite Open-Ocean Dive Mission Director (Faz 5 — Kemi + ROV Tandem):
##   - Maintains 6 active random dive zones around Kemi (150–620 m away, min 140 m apart)
##   - Automatically recycles zones > 850 m behind Kemi & spawns fresh zones ahead on completion
##   - 5 playable underwater mission types:
##       1) wreck_blackbox    — Batık Kara Kutu Kurtarma (Newton Gripper or [F] pickup -> return <5m to Kemi)
##       2) pipeline_valve    — Denizaltı Vana Kapatma (close 2 leaking valves via [F] or gripper)
##       3) hydrothermal_scan — Hidrotermal Baca Ölçümü (hover <5.5m for 5.0 cumulative s)
##       4) reef_inspect      — Batık Konteyner / Resif Denetimi (photo capture OR <4.5m scan 4.0 s)
##       5) ghost_net_clear   — Hayalet Ağ / Halat Temizleme ([F] <3.2m or tool hold 1.5 s)
##   - High-visibility wave-bobbing surface beacon buoy + glowing halo ring over every mission zone

const OpenOceanStreamerScript := preload("res://scripts/world/open_ocean_streamer.gd")
const OOAssets := preload("res://scripts/world/open_ocean_asset_loader.gd")

signal mission_completed(zone_dict: Dictionary, total_completed: int)
signal mission_banner(text: String)

const TARGET_ACTIVE_ZONES: int = 6
const TARGET_ROTATING_WITH_LANDMARKS: int = 4
const MIN_SPAWN_DIST_M: float = 150.0
const MAX_SPAWN_DIST_M: float = 620.0
const MIN_ZONE_SEPARATION_M: float = 140.0
const RECYCLE_DIST_M: float = 850.0
const COMPLETED_KEEP_DIST_M: float = 480.0
const MAX_KEPT_COMPLETED: int = 4

const MISSION_TYPES: Array[String] = [
	"wreck_blackbox",
	"pipeline_valve",
	"hydrothermal_scan",
	"reef_inspect",
	"ghost_net_clear",
]

const ROTATING_WITH_LANDMARKS_TYPES: Array[String] = [
	"hydrothermal_scan",
	"reef_inspect",
	"ghost_net_clear",
	"pipeline_valve",
]

var completed_count: int = 0
var selected_zone_id: String = ""

var _streamer_ref: Node3D = null
var _world_ref: UnderwaterWorld = null
var _landmarks_ref: Node3D = null
var _rng := RandomNumberGenerator.new()
var _seed_val: int = 42026
var _next_zone_seq: int = 1
var _zones: Array[Dictionary] = []

var _prev_kemi_pos: Vector3 = Vector3.ZERO
var _has_prev_kemi_pos: bool = false
var _kemi_travel_dir_xz: Vector3 = Vector3(0.0, 0.0, -1.0)
var _sim_time_cache: float = 0.0


func setup(streamer_ref: Node3D, world_ref: UnderwaterWorld, seed_val: int, landmarks_ref: Node3D = null) -> void:
	clear_all()
	_streamer_ref = streamer_ref
	_world_ref = world_ref
	_landmarks_ref = landmarks_ref
	_seed_val = seed_val if seed_val != 0 else 42026
	_rng.seed = (_seed_val * 4099 + 17) & 0x7FFFFFFF
	_next_zone_seq = 1
	_has_prev_kemi_pos = false
	_kemi_travel_dir_xz = Vector3(0.0, 0.0, -1.0)

	if _landmarks_ref != null and is_instance_valid(_landmarks_ref):
		# 4 Signature Hand-Crafted Maritime Missions anchored directly to landmarks
		_spawn_signature_missions()

		# Plus 4 rotating infinite-sea procedural missions around the outer ocean
		for i in range(ROTATING_WITH_LANDMARKS_TYPES.size()):
			var base_ang: float = -PI * 0.25 + float(i) * (TAU / float(ROTATING_WITH_LANDMARKS_TYPES.size()))
			var ang: float = base_ang + _rng.randf_range(-0.22, 0.22)
			var dist_m: float = _rng.randf_range(280.0, 560.0)
			var pos_xz := Vector2(cos(ang) * dist_m, sin(ang) * dist_m)
			pos_xz = _resolve_separated_pos(Vector3.ZERO, pos_xz, 220.0, MAX_SPAWN_DIST_M)
			_spawn_zone_at(pos_xz, ROTATING_WITH_LANDMARKS_TYPES[i])
	else:
		# Backward-compatible mode (no landmarks): 6 procedural zones across 6 bearings
		var type_pool: Array[String] = MISSION_TYPES.duplicate()
		type_pool.append(MISSION_TYPES[_rng.randi_range(0, MISSION_TYPES.size() - 1)])

		for i in range(TARGET_ACTIVE_ZONES):
			# Sector 0 sits right ahead (-Z) at a welcoming 165–225 m so Kemi immediately spots a beacon
			var sector_base_ang: float = -PI * 0.5 + float(i) * (TAU / float(TARGET_ACTIVE_ZONES))
			var ang_jitter: float = _rng.randf_range(-0.26, 0.26)
			var ang: float = sector_base_ang + ang_jitter
			var dist_m: float = _rng.randf_range(165.0, 225.0) if i == 0 else _rng.randf_range(190.0, 560.0)
			var pos_xz := Vector2(cos(ang) * dist_m, sin(ang) * dist_m)
			pos_xz = _resolve_separated_pos(Vector3.ZERO, pos_xz, MIN_SPAWN_DIST_M, MAX_SPAWN_DIST_M)
			_spawn_zone_at(pos_xz, type_pool[i])

	if not _zones.is_empty():
		selected_zone_id = str(_zones[0]["id"])


func step(delta: float, sim_time: float, wave_amp: float, kemi_pos: Vector3, rov: ROVVehicle, rov_deployed: bool) -> void:
	_sim_time_cache = sim_time

	# Track Kemi travel hemisphere smoothly
	if _has_prev_kemi_pos:
		var move_xz := Vector3(kemi_pos.x - _prev_kemi_pos.x, 0.0, kemi_pos.z - _prev_kemi_pos.z)
		if move_xz.length_squared() > 0.02:
			_kemi_travel_dir_xz = _kemi_travel_dir_xz.lerp(move_xz.normalized(), clampf(delta * 2.0, 0.0, 1.0)).normalized()
	_prev_kemi_pos = kemi_pos
	_has_prev_kemi_pos = true

	var kemi_xz := Vector2(kemi_pos.x, kemi_pos.z)
	var to_remove_indices: Array[int] = []
	var completed_zones_indices: Array[int] = []

	for zi in range(_zones.size()):
		var z: Dictionary = _zones[zi]
		var z_xz: Vector2 = z["local_xz"] as Vector2
		var is_done: bool = bool(z["completed"])
		var is_sel: bool = (str(z["id"]) == selected_zone_id)

		# 1) Animate surface beacon buoy bobbing on real waves + pulsing beacon glow
		_animate_zone_buoy(z, sim_time, wave_amp, is_sel)

		# 2) Check distance recycle rules (signature missions stay permanently anchored to landmarks!)
		var is_sig: bool = bool(z.get("is_signature", false))
		var dist_kemi: float = kemi_xz.distance_to(z_xz)
		var carried_bb: bool = _is_zone_blackbox_carried(z, rov)
		if not is_sig:
			if not is_done:
				if dist_kemi > RECYCLE_DIST_M and float(z["progress"]) < 0.05 and not carried_bb:
					to_remove_indices.append(zi)
					continue
			else:
				completed_zones_indices.append(zi)
				if dist_kemi > COMPLETED_KEEP_DIST_M:
					to_remove_indices.append(zi)
					continue

		# 3) Per-type live mission progression
		if not is_done and rov != null and is_instance_valid(rov) and rov_deployed:
			_step_zone_mission_logic(z, delta, sim_time, kemi_pos, rov)

	# Cap kept completed zones to avoid clutter
	if completed_zones_indices.size() > MAX_KEPT_COMPLETED:
		var excess: int = completed_zones_indices.size() - MAX_KEPT_COMPLETED
		for ei in range(excess):
			var cidx: int = completed_zones_indices[ei]
			if not to_remove_indices.has(cidx):
				to_remove_indices.append(cidx)

	# Recycle distant/excess zones (reverse order so indices stay valid)
	if not to_remove_indices.is_empty():
		to_remove_indices.sort()
		to_remove_indices.reverse()
		for ridx in to_remove_indices:
			var rz: Dictionary = _zones[ridx]
			_destroy_zone_nodes(rz)
			_zones.remove_at(ridx)

	# Maintain uncompleted rotating procedural zones ahead of Kemi
	var has_lm: bool = (_landmarks_ref != null and is_instance_valid(_landmarks_ref))
	var target_rot: int = TARGET_ROTATING_WITH_LANDMARKS if has_lm else TARGET_ACTIVE_ZONES
	var active_cnt: int = _count_active_rotating() if has_lm else _count_active_uncompleted()
	var safety: int = 0
	while active_cnt < target_rot and safety < 8:
		spawn_fresh_zone_ahead(kemi_pos, _kemi_travel_dir_xz)
		active_cnt = _count_active_rotating() if has_lm else _count_active_uncompleted()
		safety += 1

	# Ensure selected_zone_id points to a valid uncompleted zone when available
	_ensure_valid_selection(kemi_pos)


func try_interact_action(rov: ROVVehicle) -> String:
	if rov == null or not is_instance_valid(rov):
		return ""
	var rpos: Vector3 = rov.global_position

	for z in _zones:
		if bool(z["completed"]):
			continue
		var mtype: String = str(z["type"])
		var zid: String = str(z["id"])

		if mtype == "pipeline_valve" or mtype == "harbor_inspect":
			var valves: Array = z.get("valves", [])
			var closed_now: int = 0
			var hit_valve: bool = false
			var closed_label: String = ""
			for vd in valves:
				var vdict := vd as Dictionary
				var vnode: Node3D = vdict.get("node") as Node3D
				if vnode == null or not is_instance_valid(vnode):
					continue
				if bool(vnode.get_meta("done", false)):
					closed_now += 1
					continue
				if rpos.distance_to(vnode.global_position) <= 2.8 and not hit_valve:
					_close_valve_entry(vdict)
					closed_now += 1
					hit_valve = true
					closed_label = str(vnode.get_meta("label", "Vana"))
			if hit_valve:
				z["progress"] = clampf(float(closed_now) / maxf(1.0, float(valves.size())), 0.0, 1.0)
				if closed_now >= valves.size():
					_complete_zone(z)
					return "✔ %s kapatıldı — Tüm vanalar mühürlendi!" % closed_label
				var msg: String = "✔ %s kapatıldı (%d/%d)" % [closed_label, closed_now, valves.size()]
				mission_banner.emit(msg)
				return msg

		elif mtype == "ship_hull_clean":
			var patches: Array = z.get("hull_patches", [])
			var clean_now: int = 0
			var hit_patch: bool = false
			var p_label: String = ""
			for pd in patches:
				var pdict := pd as Dictionary
				var pnode: Node3D = pdict.get("node") as Node3D
				if pnode == null or not is_instance_valid(pnode):
					continue
				if bool(pdict.get("cleaned", false)):
					clean_now += 1
					continue
				if rpos.distance_to(pnode.global_position) <= 3.1 and not hit_patch:
					_clean_hull_patch_entry(pdict)
					clean_now += 1
					hit_patch = true
					p_label = str(pdict.get("label", "Gövde Yosunu"))
			if hit_patch:
				z["progress"] = clampf(float(clean_now) / maxf(1.0, float(patches.size())), 0.0, 1.0)
				if clean_now >= patches.size():
					_complete_zone(z)
					return "✔ %s temizlendi — MV Anatolia gövdesi pırıl pırıl!" % p_label
				var msg_p: String = "✔ %s temizlendi (%d/%d)" % [p_label, clean_now, patches.size()]
				mission_banner.emit(msg_p)
				return msg_p

		elif mtype == "wreck_interior":
			var relics: Array = z.get("relics", [])
			var secured_now: int = 0
			var delivered_now: int = 0
			var hit_relic: bool = false
			var r_label: String = ""
			for rd in relics:
				var rdict := rd as Dictionary
				var rnode: Node3D = rdict.get("node") as Node3D
				if bool(rdict.get("delivered", false)):
					delivered_now += 1
					secured_now += 1
					continue
				if bool(rdict.get("secured", false)):
					secured_now += 1
					continue
				if rnode == null or not is_instance_valid(rnode):
					continue
				if rov.grabbed_item == rnode:
					return "%s kıskaçta — Ana Gemiye (<5 m) götürün!" % str(rdict.get("label", "Hazine"))
				if rpos.distance_to(rnode.global_position) <= 2.9 and not hit_relic:
					rdict["secured"] = true
					rnode.set_meta("done", true)
					rnode.visible = false
					if rnode.has_meta("col_shape"):
						var rcs: CollisionShape3D = rnode.get_meta("col_shape") as CollisionShape3D
						if rcs != null and is_instance_valid(rcs):
							rcs.disabled = true
					secured_now += 1
					hit_relic = true
					r_label = str(rdict.get("label", "Hazine"))
			if hit_relic:
				z["progress"] = clampf((float(secured_now) * 0.35 + float(delivered_now) * 0.15) / maxf(1.0, float(relics.size()) * 0.5), 0.0, 0.85)
				selected_zone_id = zid
				var msg_r: String = "💎 %s alındı (%d/%d) — Ana Gemiye (<5 m) geri dönün!" % [r_label, secured_now, relics.size()]
				mission_banner.emit(msg_r)
				return msg_r

		elif mtype == "ghost_net_clear":
			var target_pos: Vector3 = z["seabed_pos"] as Vector3 + Vector3(0.0, 0.9, 0.0)
			if rpos.distance_to(target_pos) <= 3.2:
				_clear_ghost_net_visuals(z)
				_complete_zone(z)
				return "✔ Hayalet ağ & halat dolanması kesilerek temizlendi!"

		elif mtype == "wreck_blackbox" or mtype == "island_salvage":
			if bool(z.get("bb_secured", false)):
				continue
			var bb_node: Node3D = z.get("blackbox_node") as Node3D
			if bb_node != null and is_instance_valid(bb_node):
				# If already physically carried by Newton gripper, don't override
				if rov.grabbed_item == bb_node:
					return "Kara Kutu kıskaçta — Ana Gemiye (<5 m) götürün!"
				if rpos.distance_to(bb_node.global_position) <= 2.8:
					z["bb_secured"] = true
					z["progress"] = 0.5
					bb_node.set_meta("done", true)
					bb_node.visible = false
					if bb_node.has_meta("col_shape"):
						var cs: CollisionShape3D = bb_node.get_meta("col_shape") as CollisionShape3D
						if cs != null and is_instance_valid(cs):
							cs.disabled = true
					selected_zone_id = zid
					var bb_lbl: String = "Fener Adası Kara Kutusu" if mtype == "island_salvage" else "Açık Deniz Kara Kutusu"
					var msg: String = "📦 %s alındı! Ana Gemiye (<5 m) geri dönün!" % bb_lbl
					mission_banner.emit(msg)
					return msg

	return ""


func on_photo_captured(rov_pos: Vector3) -> bool:
	for z in _zones:
		if bool(z["completed"]) or str(z["type"]) != "reef_inspect":
			continue
		var target_pos: Vector3 = z["seabed_pos"] as Vector3 + Vector3(0.0, 1.1, 0.0)
		if rov_pos.distance_to(target_pos) <= 8.5:
			_complete_zone(z)
			return true
	return false


func on_rov_recovered_to_kemi(carried_label: String) -> void:
	var low_lbl: String = carried_label.to_lower()
	var label_matches_bb: bool = ("kara kutu" in low_lbl or "blackbox" in low_lbl)
	var label_matches_relic: bool = ("sandık" in low_lbl or "veri kasası" in low_lbl or "hazine" in low_lbl)
	for z in _zones:
		if bool(z["completed"]):
			continue
		var mt: String = str(z["type"])
		if mt == "wreck_blackbox" or mt == "island_salvage":
			if bool(z.get("bb_secured", false)) or label_matches_bb:
				var bb_node: Node3D = z.get("blackbox_node") as Node3D
				if bb_node != null and is_instance_valid(bb_node):
					bb_node.set_meta("done", true)
					bb_node.visible = false
				z["bb_secured"] = true
				_complete_zone(z)
				return
		elif mt == "wreck_interior":
			var any_sec: bool = false
			var all_deliv: bool = true
			for rd in z.get("relics", []):
				var rdict := rd as Dictionary
				if bool(rdict.get("secured", false)) or (label_matches_relic and str(rdict.get("label", "")).to_lower() in low_lbl):
					rdict["secured"] = true
					rdict["delivered"] = true
					any_sec = true
					var rn: Node3D = rdict.get("node") as Node3D
					if rn != null and is_instance_valid(rn):
						rn.set_meta("done", true)
						rn.visible = false
				if not bool(rdict.get("delivered", false)):
					all_deliv = false
			if any_sec:
				if all_deliv:
					_complete_zone(z)
				else:
					z["progress"] = maxf(float(z["progress"]), 0.5)
				return


func select_zone_by_id(zid: String) -> void:
	for z in _zones:
		if str(z["id"]) == zid:
			selected_zone_id = zid
			return


func spawn_fresh_zone_ahead(kemi_pos: Vector3, forward_xz: Vector3) -> Dictionary:
	var fwd := Vector2(forward_xz.x, forward_xz.z)
	if fwd.length_squared() < 1e-4:
		fwd = Vector2(0.0, -1.0)
	else:
		fwd = fwd.normalized()

	var base_ang: float = atan2(fwd.y, fwd.x)
	var pos_xz := Vector2.ZERO
	var found: bool = false
	for attempt in range(24):
		var spread: float = PI * 0.55 if attempt < 14 else PI
		var ang: float = base_ang + _rng.randf_range(-spread, spread)
		var dist_m: float = _rng.randf_range(maxf(MIN_SPAWN_DIST_M, 200.0), minf(MAX_SPAWN_DIST_M, 580.0))
		var cand := Vector2(kemi_pos.x + cos(ang) * dist_m, kemi_pos.z + sin(ang) * dist_m)
		if _is_well_separated(cand, MIN_ZONE_SEPARATION_M):
			pos_xz = cand
			found = true
			break
	if not found:
		pos_xz = _resolve_separated_pos(kemi_pos, Vector2(kemi_pos.x + fwd.x * 320.0, kemi_pos.z + fwd.y * 320.0), MIN_SPAWN_DIST_M, MAX_SPAWN_DIST_M)

	# Pick a mission type that balances variety across active zones
	var mtype: String = _pick_balanced_mission_type()
	var z: Dictionary = _spawn_zone_at(pos_xz, mtype)
	return _to_public_radar_dict(z)


func get_radar_zones() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for z in _zones:
		out.append(_to_public_radar_dict(z))
	return out


func get_active_zone_info(ref_pos: Vector3) -> Dictionary:
	var chosen: Dictionary = {}
	for z in _zones:
		if str(z["id"]) == selected_zone_id and not bool(z["completed"]):
			chosen = z
			break
	if chosen.is_empty():
		var best_d: float = 1e12
		var ref_xz := Vector2(ref_pos.x, ref_pos.z)
		for z in _zones:
			if bool(z["completed"]):
				continue
			var d: float = ref_xz.distance_to(z["local_xz"] as Vector2)
			if d < best_d:
				best_d = d
				chosen = z
	if chosen.is_empty():
		return {"has_zone": false}

	var z_xz: Vector2 = chosen["local_xz"] as Vector2
	var seabed_p: Vector3 = chosen["seabed_pos"] as Vector3
	var dx: float = z_xz.x - ref_pos.x
	var dz: float = z_xz.y - ref_pos.z
	var dist_xz: float = sqrt(dx * dx + dz * dz)
	var bearing_deg: float = fposmod(rad_to_deg(atan2(dx, -dz)), 360.0)
	var pub: Dictionary = _to_public_radar_dict(chosen)
	pub["has_zone"] = true
	pub["seabed_pos"] = seabed_p
	pub["buoy_pos"] = Vector3(z_xz.x, 0.0, z_xz.y)
	pub["distance_m"] = dist_xz
	pub["bearing_deg"] = bearing_deg
	return pub


func get_interact_prompt(rov: ROVVehicle) -> String:
	if rov == null or not is_instance_valid(rov):
		return ""
	var rpos: Vector3 = rov.global_position
	for z in _zones:
		if bool(z["completed"]):
			continue
		var mtype: String = str(z["type"])
		if mtype == "pipeline_valve" or mtype == "harbor_inspect":
			for vd in z.get("valves", []):
				var vdict := vd as Dictionary
				var vnode: Node3D = vdict.get("node") as Node3D
				if vnode != null and is_instance_valid(vnode) and not bool(vnode.get_meta("done", false)):
					if rpos.distance_to(vnode.global_position) <= 2.8:
						return "[F] VANAYI KAPAT: %s" % str(vnode.get_meta("label", "Vana"))
		elif mtype == "ship_hull_clean":
			for pd in z.get("hull_patches", []):
				var pdict := pd as Dictionary
				if bool(pdict.get("cleaned", false)):
					continue
				var pnode: Node3D = pdict.get("node") as Node3D
				if pnode != null and is_instance_valid(pnode) and rpos.distance_to(pnode.global_position) <= 3.1:
					return "[F] GÖVDE YOSUNUNU TEMİZLE: %s" % str(pdict.get("label", "Yosun"))
		elif mtype == "wreck_interior":
			for rd in z.get("relics", []):
				var rdict := rd as Dictionary
				if bool(rdict.get("secured", false)):
					continue
				var rnode: Node3D = rdict.get("node") as Node3D
				if rnode != null and is_instance_valid(rnode):
					if rov.grabbed_item == rnode:
						return "💎 %s KISKAÇTA — Ana Gemiye (<5 m) dönün!" % str(rdict.get("label", "Hazine"))
					if rpos.distance_to(rnode.global_position) <= 2.9:
						return "[F] HAZİNEYİ AL: %s" % str(rdict.get("label", "Hazine"))
		elif mtype == "ghost_net_clear":
			var target_pos: Vector3 = z["seabed_pos"] as Vector3 + Vector3(0.0, 0.9, 0.0)
			if rpos.distance_to(target_pos) <= 3.2:
				return "[F] HAYALET AĞI KES / TEMİZLE"
		elif mtype == "wreck_blackbox" or mtype == "island_salvage":
			if bool(z.get("bb_secured", false)):
				return "📦 KARA KUTU ALINDI — Ana Gemiye (<5 m) dönün!"
			var bb_node: Node3D = z.get("blackbox_node") as Node3D
			if bb_node != null and is_instance_valid(bb_node):
				if rov.grabbed_item == bb_node:
					return "📦 KARA KUTU KISKAÇTA — Ana Gemiye (<5 m) dönün!"
				if rpos.distance_to(bb_node.global_position) <= 2.8:
					return "[F] KARA KUTUYU AL: %s" % ("Fener Adası Kara Kutusu" if mtype == "island_salvage" else "Açık Deniz Kara Kutusu")
		elif mtype == "hydrothermal_scan":
			var vent_c: Vector3 = z["seabed_pos"] as Vector3 + Vector3(0.0, 1.5, 0.0)
			if rpos.distance_to(vent_c) <= 5.5:
				return "🌡 HİDROTERMAL BACA ÖLÇÜMÜ (%%%d)" % int(roundf(float(z["progress"]) * 100.0))
		elif mtype == "reef_inspect":
			var target_pos: Vector3 = z["seabed_pos"] as Vector3 + Vector3(0.0, 1.1, 0.0)
			if rpos.distance_to(target_pos) <= 4.8:
				return "📷 RESİF DENETİMİ: [C] Foto Çek veya Yakında Bekle (%%%d)" % int(roundf(float(z["progress"]) * 100.0))
	return ""


func apply_origin_shift(shift_xz: Vector3) -> void:
	var sxz := Vector3(shift_xz.x, 0.0, shift_xz.z)
	if sxz.length_squared() < 1e-8:
		return
	var shift_v2 := Vector2(sxz.x, sxz.z)
	if _has_prev_kemi_pos:
		_prev_kemi_pos -= sxz

	for z in _zones:
		var z_root: Node3D = z.get("root") as Node3D
		if z_root != null and is_instance_valid(z_root):
			z_root.position -= sxz
		z["local_xz"] = (z["local_xz"] as Vector2) - shift_v2
		z["seabed_pos"] = (z["seabed_pos"] as Vector3) - sxz

		var bb_node: Node3D = z.get("blackbox_node") as Node3D
		if bb_node != null and is_instance_valid(bb_node) and bb_node.has_meta("spawn_pos"):
			bb_node.set_meta("spawn_pos", (bb_node.get_meta("spawn_pos") as Vector3) - sxz)

		for rd in z.get("relics", []):
			var rdict := rd as Dictionary
			var rnode: Node3D = rdict.get("node") as Node3D
			if rnode != null and is_instance_valid(rnode) and rnode.has_meta("spawn_pos"):
				rnode.set_meta("spawn_pos", (rnode.get_meta("spawn_pos") as Vector3) - sxz)

		# Shift registered hydrothermal vents in UnderwaterWorld.vent_positions
		var v_list: Array = z.get("vent_world_positions", [])
		for vi in range(v_list.size()):
			var old_vp: Vector3 = v_list[vi] as Vector3
			var new_vp: Vector3 = old_vp - sxz
			v_list[vi] = new_vp
			if _world_ref != null:
				var widx: int = _world_ref.vent_positions.find(old_vp)
				if widx >= 0:
					_world_ref.vent_positions[widx] = new_vp


func clear_all() -> void:
	for z in _zones:
		_destroy_zone_nodes(z)
	_zones.clear()
	completed_count = 0
	selected_zone_id = ""
	_has_prev_kemi_pos = false


# --- Internal Zone Spawning & Building ---

func _sample_local_height(lx: float, lz: float) -> float:
	if _streamer_ref != null and is_instance_valid(_streamer_ref) and _streamer_ref.has_method("sample_height_local"):
		return float(_streamer_ref.call("sample_height_local", lx, lz))
	return OpenOceanStreamerScript.sample_seabed_height(lx, lz, _seed_val)


func _is_well_separated(cand_xz: Vector2, min_sep: float) -> bool:
	var sep_sq: float = min_sep * min_sep
	for z in _zones:
		if bool(z["completed"]):
			continue
		var zxz: Vector2 = z["local_xz"] as Vector2
		if cand_xz.distance_squared_to(zxz) < sep_sq:
			return false
	return true


func _resolve_separated_pos(origin_pos: Vector3, initial_xz: Vector2, min_r: float, max_r: float) -> Vector2:
	if _is_well_separated(initial_xz, MIN_ZONE_SEPARATION_M):
		return initial_xz
	for _i in range(28):
		var ang: float = _rng.randf_range(0.0, TAU)
		var r: float = _rng.randf_range(min_r, max_r)
		var cand := Vector2(origin_pos.x + cos(ang) * r, origin_pos.z + sin(ang) * r)
		if _is_well_separated(cand, MIN_ZONE_SEPARATION_M):
			return cand
	return initial_xz


func _pick_balanced_mission_type() -> String:
	var pool: Array[String] = ROTATING_WITH_LANDMARKS_TYPES if (_landmarks_ref != null and is_instance_valid(_landmarks_ref)) else MISSION_TYPES
	var counts: Dictionary = {}
	for t in pool:
		counts[t] = 0
	for z in _zones:
		if not bool(z["completed"]) and not bool(z.get("is_signature", false)):
			var mt: String = str(z["type"])
			if counts.has(mt):
				counts[mt] = int(counts[mt]) + 1
	var min_c: int = 999
	for t in pool:
		min_c = mini(min_c, int(counts[t]))
	var cands: Array[String] = []
	for t in pool:
		if int(counts[t]) == min_c:
			cands.append(t)
	return cands[_rng.randi_range(0, cands.size() - 1)]


func _count_active_uncompleted() -> int:
	var c: int = 0
	for z in _zones:
		if not bool(z["completed"]):
			c += 1
	return c


func _count_active_rotating() -> int:
	var c: int = 0
	for z in _zones:
		if not bool(z["completed"]) and not bool(z.get("is_signature", false)):
			c += 1
	return c


func _ensure_valid_selection(ref_pos: Vector3) -> void:
	for z in _zones:
		if str(z["id"]) == selected_zone_id and not bool(z["completed"]):
			return
	var best_id: String = ""
	var best_d: float = 1e12
	var ref_xz := Vector2(ref_pos.x, ref_pos.z)
	for z in _zones:
		if bool(z["completed"]):
			continue
		var d: float = ref_xz.distance_to(z["local_xz"] as Vector2)
		if d < best_d:
			best_d = d
			best_id = str(z["id"])
	selected_zone_id = best_id


func _get_mission_meta(mtype: String) -> Dictionary:
	match mtype:
		"harbor_inspect":
			return {
				"title": "Liman İçi Vana & İskele Onarımı",
				"objective_tr": "Batı iskelesi altındaki 2 vanayı kapat ([F] veya Kıskaç)",
				"accent": Color(1.0, 0.78, 0.14),
			}
		"island_salvage":
			return {
				"title": "Fener Adası Kayıp Kara Kutu",
				"objective_tr": "İskele yanındaki koyda Kara Kutuyu al ([F]/Kıskaç) ve tekneye dön",
				"accent": Color(1.0, 0.34, 0.16),
			}
		"ship_hull_clean":
			return {
				"title": "MV Anatolia Tekne Altı Temizliği",
				"objective_tr": "Yük gemisi altındaki 4 yosunlu lekeyi temizle ([F] veya Fırça)",
				"accent": Color(0.28, 0.94, 0.42),
			}
		"wreck_interior":
			return {
				"title": "Batık Tekne İçi Hazine Kurtarma",
				"objective_tr": "SS Marmara içine dal, 2 hazineyi al ([F]/Kıskaç) ve tekneye (<5 m) getir",
				"accent": Color(1.0, 0.84, 0.18),
			}
		"wreck_blackbox":
			return {
				"title": "Batık Kara Kutu Kurtarma",
				"objective_tr": "Batıktaki Kara Kutuyu al ([F]/Kıskaç) ve Ana Gemiye (<5 m) getir",
				"accent": Color(1.0, 0.36, 0.16),
			}
		"pipeline_valve":
			return {
				"title": "Denizaltı Vana Kapatma",
				"objective_tr": "Sızdıran 2 denizaltı vanasını kapat ([F] veya Kıskaç)",
				"accent": Color(1.0, 0.72, 0.14),
			}
		"hydrothermal_scan":
			return {
				"title": "Hidrotermal Baca Ölçümü",
				"objective_tr": "Baca alanında (<5.5 m) toplam 5 sn ölçüm yap",
				"accent": Color(1.0, 0.44, 0.18),
			}
		"reef_inspect":
			return {
				"title": "Batık Konteyner / Resif Denetimi",
				"objective_tr": "Hedefi fotoğrafla ([C]) veya <4.5 m'de 4 sn görsel tara",
				"accent": Color(0.18, 0.88, 1.0),
			}
		_:
			return {
				"title": "Hayalet Ağ / Halat Temizleme",
				"objective_tr": "Dolanmış tripoda yaklaş (<3.2 m) ve [F] ile ağı kes",
				"accent": Color(1.0, 0.56, 0.14),
			}


func _spawn_signature_missions() -> void:
	if _landmarks_ref == null or not is_instance_valid(_landmarks_ref):
		return
	var harbor_p: Vector3 = _landmarks_ref.call("get_landmark_pos", "harbor_mission") as Vector3
	_spawn_signature_zone("sig_harbor_inspect", "harbor_inspect", harbor_p, Vector2(2.6, 0.0))

	var cove_p: Vector3 = _landmarks_ref.call("get_landmark_pos", "island_cove") as Vector3
	_spawn_signature_zone("sig_island_salvage", "island_salvage", cove_p, Vector2.ZERO)

	var hull_p: Vector3 = _landmarks_ref.call("get_landmark_pos", "freighter_hull") as Vector3
	var ship_yaw: float = deg_to_rad(35.0)
	var stbd_off_3d: Vector3 = Basis(Vector3.UP, ship_yaw) * Vector3(9.5, 0.0, 0.0)
	_spawn_signature_zone("sig_ship_hull_clean", "ship_hull_clean", hull_p, Vector2(stbd_off_3d.x, stbd_off_3d.z))

	var wreck_p: Vector3 = _landmarks_ref.call("get_landmark_pos", "wreck_interior") as Vector3
	_spawn_signature_zone("sig_wreck_interior", "wreck_interior", wreck_p, Vector2.ZERO)


func _spawn_signature_zone(zid: String, mtype: String, anchor_pos: Vector3, buoy_offset_xz: Vector2) -> Dictionary:
	var meta: Dictionary = _get_mission_meta(mtype)
	var pos_xz := Vector2(anchor_pos.x, anchor_pos.z)

	var z_root := Node3D.new()
	z_root.name = "MissionZone_%s" % zid
	z_root.position = Vector3(pos_xz.x, 0.0, pos_xz.y)
	add_child(z_root)

	var accent: Color = meta["accent"] as Color
	var buoy_refs: Dictionary = _build_surface_beacon_buoy(z_root, accent)
	if mtype == "wreck_interior":
		# SS Marmara already has its own overhead salvage buoy — keep mission halo ring subtle & avoid double tower clash
		var bnode_w: Node3D = buoy_refs["buoy"] as Node3D
		if bnode_w != null:
			bnode_w.scale = Vector3(0.85, 0.85, 0.85)
	elif mtype == "harbor_inspect":
		var bnode_h: Node3D = buoy_refs["buoy"] as Node3D
		if bnode_h != null:
			bnode_h.scale = Vector3(0.72, 0.72, 0.72)

	var zone: Dictionary = {
		"id": zid,
		"title": str(meta["title"]),
		"type": mtype,
		"objective_tr": str(meta["objective_tr"]),
		"accent": accent,
		"is_signature": true,
		"local_xz": pos_xz,
		"buoy_offset_xz": buoy_offset_xz,
		"seabed_pos": anchor_pos,
		"depth_m": maxf(0.0, -anchor_pos.y),
		"completed": false,
		"progress": 0.0,
		"scan_sec": 0.0,
		"bb_secured": false,
		"root": z_root,
		"buoy_node": buoy_refs["buoy"],
		"buoy_lamp_mat": buoy_refs["lamp_mat"],
		"buoy_light": buoy_refs["light"],
		"buoy_halo_mat": buoy_refs["halo_mat"],
		"buoy_phase": _rng.randf_range(0.0, TAU),
		"interactables": [] as Array[Node3D],
		"vent_world_positions": [] as Array[Vector3],
		"valves": [] as Array[Dictionary],
		"hull_patches": [] as Array[Dictionary],
		"relics": [] as Array[Dictionary],
		"net_visuals": [] as Array[Node3D],
		"blackbox_node": null,
		"target_beacon_mat": null,
	}

	match mtype:
		"harbor_inspect":
			_build_props_harbor_inspect(zone, anchor_pos.y)
		"island_salvage":
			_build_props_island_salvage(zone, anchor_pos.y)
		"ship_hull_clean":
			_build_props_ship_hull_clean(zone, anchor_pos.y)
		"wreck_interior":
			_build_props_wreck_interior(zone, anchor_pos.y)

	_zones.append(zone)
	return zone


func _spawn_zone_at(pos_xz: Vector2, mtype: String) -> Dictionary:
	var seq: int = _next_zone_seq
	_next_zone_seq += 1
	var zid: String = "oz_%s_%03d" % [mtype.substr(0, 4), seq]
	var meta: Dictionary = _get_mission_meta(mtype)
	var seabed_y: float = _sample_local_height(pos_xz.x, pos_xz.y)
	var seabed_pos := Vector3(pos_xz.x, seabed_y, pos_xz.y)

	var z_root := Node3D.new()
	z_root.name = "MissionZone_%s" % zid
	z_root.position = Vector3(pos_xz.x, 0.0, pos_xz.y)
	add_child(z_root)

	var accent: Color = meta["accent"] as Color
	var buoy_refs: Dictionary = _build_surface_beacon_buoy(z_root, accent)

	var zone: Dictionary = {
		"id": zid,
		"title": str(meta["title"]),
		"type": mtype,
		"objective_tr": str(meta["objective_tr"]),
		"accent": accent,
		"is_signature": false,
		"local_xz": pos_xz,
		"buoy_offset_xz": Vector2.ZERO,
		"seabed_pos": seabed_pos,
		"depth_m": maxf(0.0, -seabed_y),
		"completed": false,
		"progress": 0.0,
		"scan_sec": 0.0,
		"bb_secured": false,
		"root": z_root,
		"buoy_node": buoy_refs["buoy"],
		"buoy_lamp_mat": buoy_refs["lamp_mat"],
		"buoy_light": buoy_refs["light"],
		"buoy_halo_mat": buoy_refs["halo_mat"],
		"buoy_phase": _rng.randf_range(0.0, TAU),
		"interactables": [] as Array[Node3D],
		"vent_world_positions": [] as Array[Vector3],
		"valves": [] as Array[Dictionary],
		"hull_patches": [] as Array[Dictionary],
		"relics": [] as Array[Dictionary],
		"net_visuals": [] as Array[Node3D],
		"blackbox_node": null,
		"target_beacon_mat": null,
	}

	match mtype:
		"wreck_blackbox":
			_build_props_wreck_blackbox(zone, seabed_y)
		"pipeline_valve":
			_build_props_pipeline_valve(zone, seabed_y)
		"hydrothermal_scan":
			_build_props_hydrothermal_scan(zone, seabed_y)
		"reef_inspect":
			_build_props_reef_inspect(zone, seabed_y)
		"ghost_net_clear":
			_build_props_ghost_net_clear(zone, seabed_y)

	_zones.append(zone)
	return zone


func _build_surface_beacon_buoy(parent: Node3D, accent: Color) -> Dictionary:
	var buoy := Node3D.new()
	buoy.name = "MissionSurfaceBuoy"
	parent.add_child(buoy)

	var mat_orange := PBRMaterials.get_syntactic_foam(Color(0.96, 0.42, 0.08), 2.5)
	var mat_white := PBRMaterials.get_syntactic_foam(Color(0.94, 0.96, 0.98), 2.5)
	var mat_steel := PBRMaterials.get_brushed_metal(Color(0.32, 0.36, 0.40), 0.72, 0.34)

	# Flared floating bell/spar hull
	var hull := MeshInstance3D.new()
	var h_cyl := CylinderMesh.new()
	h_cyl.top_radius = 0.62
	h_cyl.bottom_radius = 0.78
	h_cyl.height = 0.78
	h_cyl.radial_segments = 16
	hull.mesh = h_cyl
	hull.position = Vector3(0.0, 0.04, 0.0)
	hull.material_override = mat_orange
	buoy.add_child(hull)

	var stripe := MeshInstance3D.new()
	var s_cyl := CylinderMesh.new()
	s_cyl.top_radius = 0.65
	s_cyl.bottom_radius = 0.69
	s_cyl.height = 0.22
	s_cyl.radial_segments = 16
	stripe.mesh = s_cyl
	stripe.position = Vector3(0.0, 0.26, 0.0)
	stripe.material_override = mat_white
	buoy.add_child(stripe)

	# Tall lattice-style 2.6 m mast (high visibility from Kemi's deck!)
	var mast := MeshInstance3D.new()
	var m_cyl := CylinderMesh.new()
	m_cyl.top_radius = 0.075
	m_cyl.bottom_radius = 0.14
	m_cyl.height = 2.60
	m_cyl.radial_segments = 12
	mast.mesh = m_cyl
	mast.position = Vector3(0.0, 1.50, 0.0)
	mast.material_override = mat_orange
	buoy.add_child(mast)

	var mast_band := MeshInstance3D.new()
	var mb_cyl := CylinderMesh.new()
	mb_cyl.top_radius = 0.115
	mb_cyl.bottom_radius = 0.125
	mb_cyl.height = 0.42
	mast_band.mesh = mb_cyl
	mast_band.position = Vector3(0.0, 1.65, 0.0)
	mast_band.material_override = mat_white
	buoy.add_child(mast_band)

	# Daymark cross-ring
	var crown := MeshInstance3D.new()
	var c_tor := TorusMesh.new()
	c_tor.inner_radius = 0.20
	c_tor.outer_radius = 0.26
	crown.mesh = c_tor
	crown.position = Vector3(0.0, 2.48, 0.0)
	crown.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	crown.material_override = mat_steel
	buoy.add_child(crown)

	# Pulsing amber/cyan beacon globe (unique material per buoy so it turns emerald on completion!)
	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.albedo_color = accent
	lamp_mat.emission_enabled = true
	lamp_mat.emission = accent
	lamp_mat.emission_energy_multiplier = 3.2
	lamp_mat.roughness = 0.12

	var lamp := MeshInstance3D.new()
	var l_sph := SphereMesh.new()
	l_sph.radius = 0.19
	l_sph.height = 0.38
	lamp.mesh = l_sph
	lamp.position = Vector3(0.0, 2.86, 0.0)
	lamp.material_override = lamp_mat
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	buoy.add_child(lamp)

	var blight := OmniLight3D.new()
	blight.position = Vector3(0.0, 3.05, 0.0)
	blight.light_color = accent
	blight.light_energy = 2.6
	blight.omni_range = 16.0
	blight.shadow_enabled = false
	buoy.add_child(blight)

	# Subtle floating surface halo ring so mission zones pop cleanly on the water
	var halo_mat := StandardMaterial3D.new()
	halo_mat.albedo_color = Color(accent.r, accent.g, accent.b, 0.44)
	halo_mat.emission_enabled = true
	halo_mat.emission = accent
	halo_mat.emission_energy_multiplier = 1.65
	halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	halo_mat.roughness = 0.25

	var halo := MeshInstance3D.new()
	var h_tor := TorusMesh.new()
	h_tor.inner_radius = 2.05
	h_tor.outer_radius = 2.28
	h_tor.rings = 32
	halo.mesh = h_tor
	halo.position = Vector3(0.0, 0.06, 0.0)
	halo.material_override = halo_mat
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	buoy.add_child(halo)

	return {
		"buoy": buoy,
		"lamp_mat": lamp_mat,
		"light": blight,
		"halo_mat": halo_mat,
	}


func _build_props_wreck_blackbox(zone: Dictionary, seabed_y: float) -> void:
	var z_root: Node3D = zone["root"] as Node3D
	var zid: String = str(zone["id"])
	var yaw_rad: float = _rng.randf_range(0.0, TAU)

	var wreck := StaticBody3D.new()
	wreck.name = "SunkenWreck_%s" % zid
	wreck.position = Vector3(0.0, seabed_y + 0.85, 0.0)
	wreck.rotation = Vector3(deg_to_rad(5.0), yaw_rad, deg_to_rad(-9.0))

	var wmat := PBRMaterials.get_rusted_marine_steel(Color(0.50, 0.40, 0.34), 0.48)
	var dark_mat := PBRMaterials.get_rusted_marine_steel(Color(0.26, 0.24, 0.22), 0.65)

	var hull_m := MeshInstance3D.new()
	hull_m.mesh = ProceduralMeshes.build_shipwreck_hull(11.0, 4.0, 2.3)
	hull_m.material_override = wmat
	wreck.add_child(hull_m)

	var hcol := CollisionShape3D.new()
	var hbox := BoxShape3D.new()
	hbox.size = Vector3(3.8, 2.2, 10.2)
	hcol.shape = hbox
	wreck.add_child(hcol)

	var bridge := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.8, 1.8, 2.6)
	bridge.mesh = bm
	bridge.position = Vector3(0.0, 1.9, 2.2)
	bridge.material_override = wmat
	wreck.add_child(bridge)

	var bcol := CollisionShape3D.new()
	var bbox := BoxShape3D.new()
	bbox.size = Vector3(2.8, 1.8, 2.6)
	bcol.shape = bbox
	bcol.position = Vector3(0.0, 1.9, 2.2)
	wreck.add_child(bcol)

	var funnel := MeshInstance3D.new()
	var fc := CylinderMesh.new()
	fc.top_radius = 0.46
	fc.bottom_radius = 0.56
	fc.height = 2.0
	funnel.mesh = fc
	funnel.position = Vector3(0.0, 3.0, 2.9)
	funnel.material_override = dark_mat
	wreck.add_child(funnel)

	# Red distress strobe on wreck bridge
	var strobe := MeshInstance3D.new()
	var ss := SphereMesh.new()
	ss.radius = 0.16
	ss.height = 0.32
	strobe.mesh = ss
	strobe.position = Vector3(0.0, 2.95, 1.6)
	strobe.material_override = PBRMaterials.get_emissive_led(Color(1.0, 0.18, 0.14), 3.0)
	wreck.add_child(strobe)

	var wlight := OmniLight3D.new()
	wlight.position = Vector3(0.0, 3.15, 1.6)
	wlight.light_color = Color(1.0, 0.24, 0.16)
	wlight.light_energy = 2.8
	wlight.omni_range = 14.0
	wlight.shadow_enabled = false
	wreck.add_child(wlight)
	z_root.add_child(wreck)

	# Grabbable Blackbox resting cleanly beside the wreck bow
	var bb_local := Vector3(cos(yaw_rad) * 2.8, seabed_y + 0.18, sin(yaw_rad) * 2.8)
	var bb_world: Vector3 = z_root.position + bb_local

	var item := StaticBody3D.new()
	item.name = "OpenBlackbox_%s" % zid
	item.position = bb_local

	var col_shape := CollisionShape3D.new()
	var bshape := BoxShape3D.new()
	bshape.size = Vector3(0.26, 0.18, 0.30)
	col_shape.shape = bshape
	item.add_child(col_shape)

	var mat := PBRMaterials.get_syntactic_foam(Color(0.98, 0.22, 0.14), 4.5).duplicate() as StandardMaterial3D
	mat.emission_enabled = true
	mat.emission = Color(0.95, 0.22, 0.12) * 0.55

	var mesh := MeshInstance3D.new()
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(0.26, 0.18, 0.30)
	mesh.mesh = bmesh
	mesh.material_override = mat
	item.add_child(mesh)

	var ping := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 0.055
	sp.height = 0.11
	ping.mesh = sp
	ping.position = Vector3(0.0, 0.13, 0.0)
	ping.material_override = PBRMaterials.get_emissive_led(Color(1.0, 0.30, 0.14), 3.0)
	item.add_child(ping)

	var bb_id: String = "open_bb_%s" % zid
	item.set_meta("kind", "sample")
	item.set_meta("id", bb_id)
	item.set_meta("item_id", bb_id)
	item.set_meta("label", "Açık Deniz Kara Kutusu")
	item.set_meta("submerged_mass_kg", 1.25)
	item.set_meta("spawn_pos", bb_world)
	item.set_meta("done", false)
	item.set_meta("col_shape", col_shape)
	item.set_meta("open_ocean_zone_id", zid)
	z_root.add_child(item)

	zone["blackbox_node"] = item
	(zone["interactables"] as Array[Node3D]).append(item)
	if _world_ref != null:
		_world_ref.interactables.append(item)


func _build_props_pipeline_valve(zone: Dictionary, seabed_y: float) -> void:
	var z_root: Node3D = zone["root"] as Node3D
	var zid: String = str(zone["id"])
	var yaw_rad: float = _rng.randf_range(0.0, TAU)

	var pipe_mat := PBRMaterials.get_rusted_marine_steel(Color(0.86, 0.66, 0.14), 0.72)
	var conc_mat := PBRMaterials.get_concrete(Color(0.28, 0.31, 0.32), 0.55)
	var flange_mat := PBRMaterials.get_brushed_metal(Color(0.26, 0.28, 0.30), 0.78, 0.38)

	var pipe_root := StaticBody3D.new()
	pipe_root.name = "SubseaManifold_%s" % zid
	pipe_root.position = Vector3(0.0, seabed_y + 0.52, 0.0)
	pipe_root.rotation = Vector3(0.0, yaw_rad, 0.0)

	var pmesh := MeshInstance3D.new()
	var pcyl := CylinderMesh.new()
	pcyl.top_radius = 0.42
	pcyl.bottom_radius = 0.42
	pcyl.height = 14.0
	pcyl.radial_segments = 18
	pmesh.mesh = pcyl
	pmesh.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	pmesh.material_override = pipe_mat
	pipe_root.add_child(pmesh)

	var pcol := CollisionShape3D.new()
	var pcs := CylinderShape3D.new()
	pcs.radius = 0.44
	pcs.height = 14.0
	pcol.shape = pcs
	pcol.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	pipe_root.add_child(pcol)

	for sz in [-4.8, 0.0, 4.8]:
		var saddle := MeshInstance3D.new()
		var sbox := BoxMesh.new()
		sbox.size = Vector3(1.55, 1.15, 0.85)
		saddle.mesh = sbox
		saddle.position = Vector3(0.0, -0.58, float(sz))
		saddle.material_override = conc_mat
		pipe_root.add_child(saddle)

		var fl := MeshInstance3D.new()
		var fc := CylinderMesh.new()
		fc.top_radius = 0.52
		fc.bottom_radius = 0.52
		fc.height = 0.14
		fl.mesh = fc
		fl.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		fl.position = Vector3(0.0, 0.0, float(sz) + 1.4)
		fl.material_override = flange_mat
		pipe_root.add_child(fl)

	z_root.add_child(pipe_root)

	# 2 Leaking red valves with rising bubble plumes
	var pipe_xf := Transform3D(Basis(Vector3.UP, yaw_rad), Vector3(0.0, seabed_y + 0.52, 0.0))
	var z_offs: Array[float] = [-2.6, 2.6]
	for vi in range(z_offs.size()):
		var vpos_local: Vector3 = pipe_xf * Vector3(0.0, 0.62, z_offs[vi])

		var valve := StaticBody3D.new()
		valve.name = "OpenValve_%s_%d" % [zid, vi]
		valve.position = vpos_local

		var vcol := CollisionShape3D.new()
		var vcs := CylinderShape3D.new()
		vcs.radius = 0.22
		vcs.height = 0.10
		vcol.shape = vcs
		valve.add_child(vcol)

		var vmat := StandardMaterial3D.new()
		vmat.albedo_color = Color(0.96, 0.18, 0.16)
		vmat.emission_enabled = true
		vmat.emission = Color(0.92, 0.16, 0.12)
		vmat.emission_energy_multiplier = 0.8
		vmat.metallic = 0.5
		vmat.roughness = 0.32

		var v_ring := MeshInstance3D.new()
		var v_tor := TorusMesh.new()
		v_tor.inner_radius = 0.15
		v_tor.outer_radius = 0.23
		v_ring.mesh = v_tor
		v_ring.material_override = vmat
		valve.add_child(v_ring)

		var v_bar := MeshInstance3D.new()
		var v_box := BoxMesh.new()
		v_box.size = Vector3(0.38, 0.035, 0.035)
		v_bar.mesh = v_box
		v_bar.material_override = vmat
		valve.add_child(v_bar)

		var bubbles := GPUParticles3D.new()
		bubbles.name = "LeakBubbles"
		bubbles.position = Vector3(0.0, -0.15, 0.0)
		bubbles.amount = 28
		bubbles.lifetime = 3.4
		var pmat := ParticleProcessMaterial.new()
		pmat.direction = Vector3(0.0, 1.0, 0.0)
		pmat.spread = 15.0
		pmat.initial_velocity_min = 0.9
		pmat.initial_velocity_max = 1.7
		pmat.gravity = Vector3(0.0, 0.38, 0.0)
		bubbles.process_material = pmat
		var b_draw := SphereMesh.new()
		b_draw.radius = 0.045
		b_draw.height = 0.09
		var b_dmat := StandardMaterial3D.new()
		b_dmat.albedo_color = Color(0.86, 0.96, 0.92, 0.72)
		b_dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		b_draw.material = b_dmat
		bubbles.draw_pass_1 = b_draw
		valve.add_child(bubbles)

		valve.set_meta("kind", "valve")
		valve.set_meta("id", "open_valve_%s_%d" % [zid, vi])
		valve.set_meta("leak_idx", -1)
		valve.set_meta("done", false)
		valve.set_meta("label", "Denizaltı Vanası #%d" % (vi + 1))
		valve.set_meta("open_ocean_zone_id", zid)
		z_root.add_child(valve)

		(zone["valves"] as Array[Dictionary]).append({
			"node": valve,
			"mat": vmat,
			"bubbles": bubbles,
			"visual_closed": false,
		})
		(zone["interactables"] as Array[Node3D]).append(valve)
		if _world_ref != null:
			_world_ref.interactables.append(valve)

	var mlight := OmniLight3D.new()
	mlight.position = Vector3(0.0, seabed_y + 2.4, 0.0)
	mlight.light_color = Color(1.0, 0.65, 0.22)
	mlight.light_energy = 2.2
	mlight.omni_range = 12.0
	mlight.shadow_enabled = false
	z_root.add_child(mlight)


func _build_props_hydrothermal_scan(zone: Dictionary, seabed_y: float) -> void:
	var z_root: Node3D = zone["root"] as Node3D
	var zid: String = str(zone["id"])
	var vent_rock := PBRMaterials.get_rock_material(Color(0.14, 0.13, 0.12), 0.72)
	var magma_mat := PBRMaterials.get_emissive_led(Color(1.0, 0.28, 0.08), 3.2)

	var offsets: Array[Vector2] = [Vector2(-1.8, -0.7), Vector2(1.9, 0.8)]
	for vi in range(offsets.size()):
		var off: Vector2 = offsets[vi]
		var vx: float = z_root.position.x + off.x
		var vz: float = z_root.position.z + off.y
		var wy: float = _sample_local_height(vx, vz)
		var h: float = 2.9 + float(vi) * 0.9

		var vb := StaticBody3D.new()
		vb.name = "OpenVent_%s_%d" % [zid, vi]
		vb.position = Vector3(off.x, wy - 0.20, off.y)

		var chim := MeshInstance3D.new()
		chim.mesh = ProceduralMeshes.build_hydrothermal_chimney(h, 1.15, 0.34, 91 + vi * 23)
		chim.material_override = vent_rock
		vb.add_child(chim)

		var ccol := CollisionShape3D.new()
		var ccs := CylinderShape3D.new()
		ccs.radius = 0.65
		ccs.height = h
		ccol.shape = ccs
		ccol.position = Vector3(0.0, h * 0.5, 0.0)
		vb.add_child(ccol)

		var glow_m := MeshInstance3D.new()
		var gs := SphereMesh.new()
		gs.radius = 0.24
		gs.height = 0.20
		glow_m.mesh = gs
		glow_m.position = Vector3(0.0, h - 0.12, 0.0)
		glow_m.material_override = magma_mat
		vb.add_child(glow_m)

		var vlight := OmniLight3D.new()
		vlight.position = Vector3(0.0, h + 0.45, 0.0)
		vlight.light_color = Color(1.0, 0.34, 0.12)
		vlight.light_energy = 2.8
		vlight.omni_range = 10.0
		vlight.shadow_enabled = false
		vb.add_child(vlight)

		var smoke := GPUParticles3D.new()
		smoke.position = Vector3(0.0, h + 0.05, 0.0)
		smoke.amount = 34
		smoke.lifetime = 4.0
		var pmat := ParticleProcessMaterial.new()
		pmat.direction = Vector3(0.0, 1.0, 0.0)
		pmat.spread = 18.0
		pmat.initial_velocity_min = 1.0
		pmat.initial_velocity_max = 2.0
		pmat.gravity = Vector3(0.0, 0.35, 0.0)
		pmat.scale_min = 0.6
		pmat.scale_max = 2.2
		smoke.process_material = pmat
		var sm := SphereMesh.new()
		sm.radius = 0.15
		sm.height = 0.30
		var smat := StandardMaterial3D.new()
		smat.albedo_color = Color(0.10, 0.09, 0.08, 0.52)
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.material = smat
		smoke.draw_pass_1 = sm
		vb.add_child(smoke)

		z_root.add_child(vb)

		var vent_world := Vector3(vx, wy + h, vz)
		(zone["vent_world_positions"] as Array[Vector3]).append(vent_world)
		if _world_ref != null:
			_world_ref.vent_positions.append(vent_world)

	# Keep seabed_y referenced cleanly for zone center
	zone["seabed_pos"] = Vector3(z_root.position.x, seabed_y, z_root.position.z)


func _build_props_reef_inspect(zone: Dictionary, seabed_y: float) -> void:
	var z_root: Node3D = zone["root"] as Node3D
	var zid: String = str(zone["id"])
	var yaw_rad: float = _rng.randf_range(0.0, TAU)

	# Bright sunken cargo container
	var cont := StaticBody3D.new()
	cont.name = "SunkenContainer_%s" % zid
	cont.position = Vector3(0.0, seabed_y + 1.05, 0.0)
	cont.rotation = Vector3(deg_to_rad(4.0), yaw_rad, deg_to_rad(-6.0))

	var cont_mat := PBRMaterials.get_rusted_marine_steel(Color(0.92, 0.40, 0.14), 0.55)
	var cm := MeshInstance3D.new()
	var cbox := BoxMesh.new()
	cbox.size = Vector3(2.44, 2.50, 6.06)
	cm.mesh = cbox
	cm.material_override = cont_mat
	cont.add_child(cm)

	var ccol := CollisionShape3D.new()
	var cbsh := BoxShape3D.new()
	cbsh.size = Vector3(2.44, 2.50, 6.06)
	ccol.shape = cbsh
	cont.add_child(ccol)

	# Glowing cyan inspection target panel on container side
	var tgt_mat := StandardMaterial3D.new()
	tgt_mat.albedo_color = Color(0.16, 0.92, 1.0)
	tgt_mat.emission_enabled = true
	tgt_mat.emission = Color(0.14, 0.88, 1.0)
	tgt_mat.emission_energy_multiplier = 2.4
	zone["target_beacon_mat"] = tgt_mat

	var tgt := MeshInstance3D.new()
	var t_tor := TorusMesh.new()
	t_tor.inner_radius = 0.42
	t_tor.outer_radius = 0.54
	tgt.mesh = t_tor
	tgt.position = Vector3(1.26, 0.25, 0.0)
	tgt.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	tgt.material_override = tgt_mat
	cont.add_child(tgt)

	var ilight := OmniLight3D.new()
	ilight.position = Vector3(1.8, 0.6, 0.0)
	ilight.light_color = Color(0.18, 0.90, 1.0)
	ilight.light_energy = 2.4
	ilight.omni_range = 12.0
	ilight.shadow_enabled = false
	cont.add_child(ilight)
	z_root.add_child(cont)

	# Sculpted natural rock reef arch framing the site
	var arch := StaticBody3D.new()
	arch.name = "ReefArch_%s" % zid
	arch.position = Vector3(0.0, seabed_y - 0.15, 0.0)
	arch.rotation = Vector3(0.0, yaw_rad + 0.55, 0.0)
	var rock_mat := PBRMaterials.get_rock_material(Color(0.46, 0.50, 0.48), 0.55)
	var pillar_mesh := ProceduralMeshes.build_organic_boulder(1.8, 43, 1.45)
	for sx in [-3.8, 3.8]:
		var pmi := MeshInstance3D.new()
		pmi.mesh = pillar_mesh
		pmi.position = Vector3(float(sx), 2.0, -3.5)
		pmi.material_override = rock_mat
		arch.add_child(pmi)
		var pcol := CollisionShape3D.new()
		var pcs := CapsuleShape3D.new()
		pcs.radius = 1.35
		pcs.height = 4.4
		pcol.shape = pcs
		pcol.position = Vector3(float(sx), 2.0, -3.5)
		arch.add_child(pcol)
	var lintel := MeshInstance3D.new()
	lintel.mesh = ProceduralMeshes.build_organic_boulder(2.4, 71, 0.42)
	lintel.position = Vector3(0.0, 4.3, -3.5)
	lintel.scale = Vector3(2.2, 1.0, 0.85)
	lintel.material_override = rock_mat
	arch.add_child(lintel)
	var lcol := CollisionShape3D.new()
	var lb := BoxShape3D.new()
	lb.size = Vector3(8.5, 1.4, 2.2)
	lcol.shape = lb
	lcol.position = Vector3(0.0, 4.3, -3.5)
	arch.add_child(lcol)
	z_root.add_child(arch)


func _build_props_ghost_net_clear(zone: Dictionary, seabed_y: float) -> void:
	var z_root: Node3D = zone["root"] as Node3D
	var zid: String = str(zone["id"])

	# Subsea steel mooring tripod
	var tripod := StaticBody3D.new()
	tripod.name = "MooringTripod_%s" % zid
	tripod.position = Vector3(0.0, seabed_y, 0.0)

	var steel_mat := PBRMaterials.get_brushed_metal(Color(0.44, 0.48, 0.50), 0.76, 0.36)
	var beacon_mat := StandardMaterial3D.new()
	beacon_mat.albedo_color = Color(1.0, 0.52, 0.14)
	beacon_mat.emission_enabled = true
	beacon_mat.emission = Color(1.0, 0.48, 0.12)
	beacon_mat.emission_energy_multiplier = 2.5
	zone["target_beacon_mat"] = beacon_mat

	for li in range(3):
		var ang: float = float(li) * TAU / 3.0
		var leg := MeshInstance3D.new()
		var lc := CylinderMesh.new()
		lc.top_radius = 0.08
		lc.bottom_radius = 0.11
		lc.height = 2.6
		leg.mesh = lc
		leg.position = Vector3(cos(ang) * 0.65, 1.1, sin(ang) * 0.65)
		leg.rotation = Vector3(sin(ang) * 0.34, 0.0, -cos(ang) * 0.34)
		leg.material_override = steel_mat
		tripod.add_child(leg)

	var tcol := CollisionShape3D.new()
	var tcs := CylinderShape3D.new()
	tcs.radius = 0.72
	tcs.height = 2.2
	tcol.shape = tcs
	tcol.position = Vector3(0.0, 1.1, 0.0)
	tripod.add_child(tcol)

	var top_head := MeshInstance3D.new()
	var ts := SphereMesh.new()
	ts.radius = 0.22
	ts.height = 0.44
	top_head.mesh = ts
	top_head.position = Vector3(0.0, 2.35, 0.0)
	top_head.material_override = beacon_mat
	tripod.add_child(top_head)

	var tlight := OmniLight3D.new()
	tlight.position = Vector3(0.0, 2.6, 0.0)
	tlight.light_color = Color(1.0, 0.56, 0.14)
	tlight.light_energy = 2.2
	tlight.omni_range = 10.0
	tlight.shadow_enabled = false
	tripod.add_child(tlight)
	z_root.add_child(tripod)

	# Glowing orange entangled hazard netting lines & draped sheets
	var net_mat := StandardMaterial3D.new()
	net_mat.albedo_color = Color(1.0, 0.44, 0.08, 0.78)
	net_mat.emission_enabled = true
	net_mat.emission = Color(0.98, 0.38, 0.06)
	net_mat.emission_energy_multiplier = 1.6
	net_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	net_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var net_root := Node3D.new()
	net_root.name = "EntangledHazardNet"
	net_root.position = Vector3(0.0, seabed_y + 1.15, 0.0)
	for ni in range(6):
		var a: float = float(ni) * TAU / 6.0
		var strand := MeshInstance3D.new()
		var sm := CylinderMesh.new()
		sm.top_radius = 0.035
		sm.bottom_radius = 0.035
		sm.height = 2.9
		strand.mesh = sm
		strand.position = Vector3(cos(a) * 0.95, 0.1, sin(a) * 0.95)
		strand.rotation = Vector3(0.45 * sin(a * 2.0), a, 0.52)
		strand.material_override = net_mat
		net_root.add_child(strand)

	for si in range(3):
		var drape := MeshInstance3D.new()
		var dm := PlaneMesh.new()
		dm.size = Vector2(2.4, 1.8)
		drape.mesh = dm
		drape.position = Vector3(0.0, 0.25, 0.0)
		drape.rotation_degrees = Vector3(18.0, float(si) * 60.0, 12.0)
		drape.material_override = net_mat
		net_root.add_child(drape)

	z_root.add_child(net_root)
	(zone["net_visuals"] as Array[Node3D]).append(net_root)


# --- Signature Hand-Crafted Maritime Mission Builders ---

func _build_props_harbor_inspect(zone: Dictionary, shelf_y: float) -> void:
	var z_root: Node3D = zone["root"] as Node3D
	var zid: String = str(zone["id"])

	var pipe_mat := PBRMaterials.get_rusted_marine_steel(Color(0.86, 0.66, 0.14), 0.72)
	var flange_mat := PBRMaterials.get_brushed_metal(Color(0.28, 0.32, 0.36), 0.80, 0.34)

	var pipe_root := StaticBody3D.new()
	pipe_root.name = "HarborPierManifold"
	pipe_root.position = Vector3(0.0, shelf_y + 0.42, 0.0)
	var pm := MeshInstance3D.new()
	var pcyl := CylinderMesh.new()
	pcyl.top_radius = 0.28
	pcyl.bottom_radius = 0.28
	pcyl.height = 4.6
	pm.mesh = pcyl
	pm.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	pm.material_override = pipe_mat
	pipe_root.add_child(pm)
	var pcol := CollisionShape3D.new()
	var pcs := CylinderShape3D.new()
	pcs.radius = 0.30
	pcs.height = 4.6
	pcol.shape = pcs
	pcol.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	pipe_root.add_child(pcol)

	for sz in [-1.8, 1.8]:
		var fl := MeshInstance3D.new()
		var fc := CylinderMesh.new()
		fc.top_radius = 0.38
		fc.bottom_radius = 0.38
		fc.height = 0.14
		fl.mesh = fc
		fl.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		fl.position = Vector3(0.0, 0.0, float(sz))
		fl.material_override = flange_mat
		pipe_root.add_child(fl)
	z_root.add_child(pipe_root)

	var z_offs: Array[float] = [-1.25, 1.25]
	for vi in range(z_offs.size()):
		var valve := StaticBody3D.new()
		valve.name = "HarborValve_%d" % vi
		valve.position = Vector3(0.0, shelf_y + 0.90, z_offs[vi])

		var vcol := CollisionShape3D.new()
		var vcs := CylinderShape3D.new()
		vcs.radius = 0.24
		vcs.height = 0.12
		vcol.shape = vcs
		valve.add_child(vcol)

		var vmat := StandardMaterial3D.new()
		vmat.albedo_color = Color(0.98, 0.20, 0.16)
		vmat.emission_enabled = true
		vmat.emission = Color(0.95, 0.18, 0.12)
		vmat.emission_energy_multiplier = 1.05
		vmat.metallic = 0.48
		vmat.roughness = 0.28

		var v_ring := MeshInstance3D.new()
		var v_tor := TorusMesh.new()
		v_tor.inner_radius = 0.17
		v_tor.outer_radius = 0.25
		v_ring.mesh = v_tor
		v_ring.material_override = vmat
		valve.add_child(v_ring)

		var v_bar := MeshInstance3D.new()
		var v_box := BoxMesh.new()
		v_box.size = Vector3(0.42, 0.04, 0.04)
		v_bar.mesh = v_box
		v_bar.material_override = vmat
		valve.add_child(v_bar)

		var bubbles := GPUParticles3D.new()
		bubbles.name = "LeakBubbles"
		bubbles.position = Vector3(0.0, -0.10, 0.0)
		bubbles.amount = 24
		bubbles.lifetime = 2.8
		var pmat := ParticleProcessMaterial.new()
		pmat.direction = Vector3(0.0, 1.0, 0.0)
		pmat.spread = 14.0
		pmat.initial_velocity_min = 0.8
		pmat.initial_velocity_max = 1.5
		pmat.gravity = Vector3(0.0, 0.35, 0.0)
		bubbles.process_material = pmat
		var b_draw := SphereMesh.new()
		b_draw.radius = 0.045
		b_draw.height = 0.09
		var b_dmat := StandardMaterial3D.new()
		b_dmat.albedo_color = Color(0.86, 0.96, 0.92, 0.72)
		b_dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		b_draw.material = b_dmat
		bubbles.draw_pass_1 = b_draw
		valve.add_child(bubbles)

		valve.set_meta("kind", "valve")
		valve.set_meta("id", "harbor_valve_%d" % vi)
		valve.set_meta("leak_idx", -1)
		valve.set_meta("done", false)
		valve.set_meta("label", "İskele Vanası #%d" % (vi + 1))
		valve.set_meta("open_ocean_zone_id", zid)
		z_root.add_child(valve)

		(zone["valves"] as Array[Dictionary]).append({
			"node": valve,
			"mat": vmat,
			"bubbles": bubbles,
			"visual_closed": false,
		})
		(zone["interactables"] as Array[Node3D]).append(valve)
		if _world_ref != null:
			_world_ref.interactables.append(valve)

	var mlight := OmniLight3D.new()
	mlight.position = Vector3(0.8, shelf_y + 2.2, 0.0)
	mlight.light_color = Color(1.0, 0.76, 0.28)
	mlight.light_energy = 2.8
	mlight.omni_range = 12.0
	mlight.shadow_enabled = false
	z_root.add_child(mlight)


func _build_props_island_salvage(zone: Dictionary, cove_y: float) -> void:
	var z_root: Node3D = zone["root"] as Node3D
	var zid: String = str(zone["id"])

	# Small sunken aluminum boat debris frame beside the blackbox
	var debris := StaticBody3D.new()
	debris.name = "CoveDebris"
	debris.position = Vector3(-1.4, cove_y + 0.35, -0.8)
	debris.rotation = Vector3(0.08, 0.65, -0.18)
	var d_mat := PBRMaterials.get_rusted_marine_steel(Color(0.68, 0.42, 0.26), 0.65)
	var dm := MeshInstance3D.new()
	var dbox := BoxMesh.new()
	dbox.size = Vector3(1.6, 0.65, 2.8)
	dm.mesh = dbox
	dm.material_override = d_mat
	debris.add_child(dm)
	var dc := CollisionShape3D.new()
	var dcs := BoxShape3D.new()
	dcs.size = Vector3(1.6, 0.65, 2.8)
	dc.shape = dcs
	debris.add_child(dc)
	z_root.add_child(debris)

	# Glowing lost orange-red flight recorder / blackbox
	var bb_local := Vector3(0.0, cove_y + 0.24, 0.0)
	var bb_world: Vector3 = z_root.position + bb_local
	var item := StaticBody3D.new()
	item.name = "IslandCoveBlackbox"
	item.position = bb_local

	var col_shape := CollisionShape3D.new()
	var bshape := BoxShape3D.new()
	bshape.size = Vector3(0.32, 0.24, 0.36)
	col_shape.shape = bshape
	item.add_child(col_shape)

	var mat := PBRMaterials.get_syntactic_foam(Color(1.0, 0.24, 0.12), 4.0).duplicate() as StandardMaterial3D
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.26, 0.10) * 0.72

	var mesh := MeshInstance3D.new()
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(0.32, 0.24, 0.36)
	mesh.mesh = bmesh
	mesh.material_override = mat
	item.add_child(mesh)

	var ping := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 0.07
	sp.height = 0.14
	ping.mesh = sp
	ping.position = Vector3(0.0, 0.18, 0.0)
	ping.material_override = PBRMaterials.get_emissive_led(Color(1.0, 0.32, 0.14), 3.6)
	item.add_child(ping)

	var bl := OmniLight3D.new()
	bl.position = Vector3(0.0, 0.65, 0.0)
	bl.light_color = Color(1.0, 0.36, 0.18)
	bl.light_energy = 2.6
	bl.omni_range = 10.0
	bl.shadow_enabled = false
	item.add_child(bl)

	item.set_meta("kind", "sample")
	item.set_meta("id", "island_bb_cove")
	item.set_meta("item_id", "island_bb_cove")
	item.set_meta("label", "Fener Adası Kara Kutusu")
	item.set_meta("submerged_mass_kg", 1.35)
	item.set_meta("spawn_pos", bb_world)
	item.set_meta("done", false)
	item.set_meta("col_shape", col_shape)
	item.set_meta("open_ocean_zone_id", zid)
	z_root.add_child(item)

	zone["blackbox_node"] = item
	(zone["interactables"] as Array[Node3D]).append(item)
	if _world_ref != null:
		_world_ref.interactables.append(item)


func _build_props_ship_hull_clean(zone: Dictionary, hull_bottom_y: float) -> void:
	var z_root: Node3D = zone["root"] as Node3D
	var ship_basis := Basis(Vector3.UP, deg_to_rad(35.0))

	var bio_mat_base := PBRMaterials.get_rock_material(Color(0.18, 0.38, 0.16), 1.6)
	var clean_plate_mat := PBRMaterials.get_rusted_marine_steel(Color(0.76, 0.22, 0.18), 0.55)
	var patch_offsets: Array[Vector3] = [
		Vector3(-1.35, 0.32, -7.8),
		Vector3(1.35, 0.26, -2.6),
		Vector3(-1.40, 0.26, 2.8),
		Vector3(1.30, 0.32, 7.6),
	]

	for pi in range(patch_offsets.size()):
		var local_p: Vector3 = ship_basis * patch_offsets[pi]
		var p_root := Node3D.new()
		p_root.name = "HullBiofoulPatch_%d" % pi
		p_root.position = Vector3(local_p.x, hull_bottom_y + local_p.y, local_p.z)
		p_root.rotation.y = deg_to_rad(35.0)
		z_root.add_child(p_root)

		var crust_mat := bio_mat_base.duplicate() as StandardMaterial3D
		crust_mat.albedo_color = Color(0.24, 0.48, 0.18) if (pi % 2 == 0) else Color(0.32, 0.36, 0.14)
		crust_mat.emission_enabled = true
		crust_mat.emission = Color(0.18, 0.58, 0.20)
		crust_mat.emission_energy_multiplier = 0.55

		var crust := MeshInstance3D.new()
		crust.mesh = ProceduralMeshes.build_organic_boulder(0.85, 53 + pi * 19, 0.26)
		crust.scale = Vector3(1.25, 1.0, 1.55)
		crust.material_override = crust_mat
		p_root.add_child(crust)

		# Clean red anti-fouling patch revealed once algae is scrubbed off
		var clean_mi := MeshInstance3D.new()
		var cbox := BoxMesh.new()
		cbox.size = Vector3(1.7, 0.14, 2.1)
		clean_mi.mesh = cbox
		clean_mi.position = Vector3(0.0, 0.10, 0.0)
		clean_mi.material_override = clean_plate_mat
		clean_mi.visible = false
		p_root.add_child(clean_mi)

		# Subtle downward spotlight/beacon halo so player spots all 4 patches under the dark hull
		var halo_mat := StandardMaterial3D.new()
		halo_mat.albedo_color = Color(0.34, 1.0, 0.42, 0.55)
		halo_mat.emission_enabled = true
		halo_mat.emission = Color(0.28, 0.96, 0.38)
		halo_mat.emission_energy_multiplier = 1.9
		halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		halo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		var halo := MeshInstance3D.new()
		var tor := TorusMesh.new()
		tor.inner_radius = 1.05
		tor.outer_radius = 1.18
		halo.mesh = tor
		halo.position = Vector3(0.0, -0.18, 0.0)
		halo.material_override = halo_mat
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p_root.add_child(halo)

		(zone["hull_patches"] as Array[Dictionary]).append({
			"node": p_root,
			"crust": crust,
			"clean_mi": clean_mi,
			"halo": halo,
			"label": "Gövde Yosunu #%d" % (pi + 1),
			"cleaned": false,
			"scrub_sec": 0.0,
		})

	var ulight := OmniLight3D.new()
	ulight.position = Vector3(0.0, hull_bottom_y - 2.6, 0.0)
	ulight.light_color = Color(0.38, 0.96, 0.58)
	ulight.light_energy = 3.2
	ulight.omni_range = 18.0
	ulight.shadow_enabled = false
	z_root.add_child(ulight)


func _build_props_wreck_interior(zone: Dictionary, interior_y: float) -> void:
	var z_root: Node3D = zone["root"] as Node3D
	var zid: String = str(zone["id"])
	var wreck_basis := Basis(Vector3.UP, deg_to_rad(22.0)) * Basis(Vector3.FORWARD, deg_to_rad(8.0))

	var relic_defs: Array[Dictionary] = [
		{
			"id": "wreck_gold_chest",
			"label": "Antik Altın Sandık",
			"offset": Vector3(-0.35, -1.38, -3.6),
			"size": Vector3(0.68, 0.44, 0.46),
			"color": Color(0.98, 0.78, 0.16),
			"glow": Color(1.0, 0.76, 0.18),
			"mass": 1.85,
		},
		{
			"id": "wreck_captain_vault",
			"label": "Kaptan Veri Kasası",
			"offset": Vector3(0.55, -1.42, 2.4),
			"size": Vector3(0.52, 0.36, 0.44),
			"color": Color(0.18, 0.76, 0.88),
			"glow": Color(0.20, 0.94, 1.0),
			"mass": 1.55,
		},
	]

	for rdef in relic_defs:
		var local_off: Vector3 = wreck_basis * (rdef["offset"] as Vector3)
		var r_local := Vector3(local_off.x, interior_y + local_off.y, local_off.z)
		var r_world: Vector3 = z_root.position + r_local

		var item := StaticBody3D.new()
		item.name = "WreckRelic_%s" % str(rdef["id"])
		item.position = r_local
		item.rotation = wreck_basis.get_euler()

		var sz: Vector3 = rdef["size"] as Vector3
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = sz
		cs.shape = bx
		item.add_child(cs)

		var rcol: Color = rdef["color"] as Color
		var rglow: Color = rdef["glow"] as Color
		var glb_key: String = "salvage_chest" if str(rdef["id"]) == "wreck_gold_chest" else "salvage_vault"
		var relic_glb: Node3D = OOAssets.instantiate_glb(glb_key)
		if relic_glb != null:
			relic_glb.name = "BlenderRelic_%s" % glb_key
			relic_glb.position = Vector3(0.0, -sz.y * 0.5, 0.0)
			item.add_child(relic_glb)
			item.set_meta("oo_blender_asset", glb_key)
		else:
			var rmat := PBRMaterials.get_brushed_metal(rcol, 0.86, 0.24)
			rmat = rmat.duplicate() as StandardMaterial3D
			rmat.emission_enabled = true
			rmat.emission = rglow * 0.48

			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = sz
			mi.mesh = bm
			mi.material_override = rmat
			item.add_child(mi)

			# Ornate trim strap fallback
			var band := MeshInstance3D.new()
			var b_m := BoxMesh.new()
			b_m.size = Vector3(sz.x + 0.04, sz.y * 0.28, sz.z + 0.04)
			band.mesh = b_m
			band.material_override = PBRMaterials.get_emissive_led(rglow, 2.8)
			item.add_child(band)

		# Compact pulsing transponder beacon & subtle deck shimmer halo
		var beacon_mat := StandardMaterial3D.new()
		beacon_mat.albedo_color = rglow
		beacon_mat.emission_enabled = true
		beacon_mat.emission = rglow
		beacon_mat.emission_energy_multiplier = 3.2
		beacon_mat.roughness = 0.14

		var stalk_base_y: float = (-sz.y * 0.5 + 0.47) if relic_glb != null else (sz.y * 0.5)
		var stalk := MeshInstance3D.new()
		var st_cyl := CylinderMesh.new()
		st_cyl.top_radius = 0.016
		st_cyl.bottom_radius = 0.022
		st_cyl.height = 0.14
		stalk.mesh = st_cyl
		stalk.position = Vector3(0.0, stalk_base_y + 0.07, 0.0)
		stalk.material_override = PBRMaterials.get_brushed_metal(Color(0.32, 0.36, 0.40), 0.80, 0.30)
		item.add_child(stalk)

		var b_orb := MeshInstance3D.new()
		var bo_s := SphereMesh.new()
		bo_s.radius = 0.056
		bo_s.height = 0.112
		b_orb.mesh = bo_s
		b_orb.position = Vector3(0.0, stalk_base_y + 0.17, 0.0)
		b_orb.material_override = beacon_mat
		b_orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		item.add_child(b_orb)

		var halo_mat := StandardMaterial3D.new()
		halo_mat.albedo_color = Color(rglow.r, rglow.g, rglow.b, 0.36)
		halo_mat.emission_enabled = true
		halo_mat.emission = rglow
		halo_mat.emission_energy_multiplier = 1.7
		halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		halo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

		var halo_mi := MeshInstance3D.new()
		var h_tor := TorusMesh.new()
		h_tor.inner_radius = 0.42
		h_tor.outer_radius = 0.50
		h_tor.rings = 24
		halo_mi.mesh = h_tor
		halo_mi.position = Vector3(0.0, -sz.y * 0.5 + 0.025, 0.0)
		halo_mi.material_override = halo_mat
		halo_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		item.add_child(halo_mi)

		var rl := OmniLight3D.new()
		rl.position = Vector3(0.0, 0.62, 0.0)
		rl.light_color = rglow
		rl.light_energy = 2.4
		rl.omni_range = 8.5
		rl.shadow_enabled = false
		item.add_child(rl)

		item.set_meta("kind", "sample")
		item.set_meta("id", str(rdef["id"]))
		item.set_meta("item_id", str(rdef["id"]))
		item.set_meta("label", str(rdef["label"]))
		item.set_meta("submerged_mass_kg", float(rdef["mass"]))
		item.set_meta("spawn_pos", r_world)
		item.set_meta("done", false)
		item.set_meta("col_shape", cs)
		item.set_meta("open_ocean_zone_id", zid)
		z_root.add_child(item)

		(zone["relics"] as Array[Dictionary]).append({
			"node": item,
			"label": str(rdef["label"]),
			"secured": false,
			"delivered": false,
			"beacon_mat": beacon_mat,
			"halo_mat": halo_mat,
			"light": rl,
		})
		(zone["interactables"] as Array[Node3D]).append(item)
		if _world_ref != null:
			_world_ref.interactables.append(item)


# --- Live Step Logic & Animation ---

func _step_zone_mission_logic(z: Dictionary, delta: float, sim_time: float, kemi_pos: Vector3, rov: ROVVehicle) -> void:
	var mtype: String = str(z["type"])
	var rpos: Vector3 = rov.global_position

	if mtype == "wreck_blackbox" or mtype == "island_salvage":
		var bb_node: Node3D = z.get("blackbox_node") as Node3D
		var carried: bool = bool(z.get("bb_secured", false)) or (bb_node != null and is_instance_valid(bb_node) and rov.grabbed_item == bb_node)
		if carried:
			z["progress"] = maxf(float(z["progress"]), 0.5)
			if rpos.distance_to(kemi_pos) <= 5.0:
				# Release cleanly if carried by Newton gripper
				if bb_node != null and is_instance_valid(bb_node):
					if rov.grabbed_item == bb_node:
						var p: Node = bb_node.get_parent()
						if p != null:
							p.remove_child(bb_node)
						rov.grabbed_item = null
						rov.carried_mass_kg = 0.0
						rov.gripper_open = true
						bb_node.queue_free()
						z["blackbox_node"] = null
					else:
						bb_node.set_meta("done", true)
						bb_node.visible = false
				_complete_zone(z)

	elif mtype == "ship_hull_clean":
		var patches: Array = z.get("hull_patches", [])
		var has_brush: bool = (rov.config != null and rov.config.get_front_tool_id() == "cleaning_brush")
		var clean_cnt: int = 0
		for pd in patches:
			var pdict := pd as Dictionary
			if bool(pdict.get("cleaned", false)):
				clean_cnt += 1
				continue
			var pnode: Node3D = pdict.get("node") as Node3D
			if has_brush and pnode != null and is_instance_valid(pnode) and rpos.distance_to(pnode.global_position) <= 2.9:
				var sc: float = float(pdict.get("scrub_sec", 0.0)) + delta
				pdict["scrub_sec"] = sc
				var crust: MeshInstance3D = pdict.get("crust") as MeshInstance3D
				if crust != null and is_instance_valid(crust):
					var rem: float = maxf(0.1, 1.0 - sc / 1.2)
					crust.scale = Vector3(1.25 * rem, rem, 1.55 * rem)
				if sc >= 1.2:
					_clean_hull_patch_entry(pdict)
					clean_cnt += 1
		if not patches.is_empty():
			z["progress"] = clampf(float(clean_cnt) / float(patches.size()), 0.0, 1.0)
			if clean_cnt >= patches.size():
				_complete_zone(z)

	elif mtype == "wreck_interior":
		var relics: Array = z.get("relics", [])
		var deliv_cnt: int = 0
		var sec_cnt: int = 0
		var near_kemi: bool = (rpos.distance_to(kemi_pos) <= 5.0)
		for ri in range(relics.size()):
			var rdict := relics[ri] as Dictionary
			var rnode: Node3D = rdict.get("node") as Node3D
			var is_grabbed: bool = (rnode != null and is_instance_valid(rnode) and rov.grabbed_item == rnode)
			# Subtle salvage shimmer & transponder pulse inside the hold while unsecured
			if not bool(rdict.get("secured", false)) and rnode != null and is_instance_valid(rnode):
				var r_pulse: float = 0.72 + 0.28 * sin(sim_time * 3.6 + float(ri) * 1.9)
				var b_mat: StandardMaterial3D = rdict.get("beacon_mat") as StandardMaterial3D
				if b_mat != null:
					b_mat.emission_energy_multiplier = 3.6 * r_pulse
				var h_mat: StandardMaterial3D = rdict.get("halo_mat") as StandardMaterial3D
				if h_mat != null:
					h_mat.albedo_color.a = 0.24 + 0.18 * r_pulse
					h_mat.emission_energy_multiplier = 1.9 * r_pulse
				var r_ol: OmniLight3D = rdict.get("light") as OmniLight3D
				if r_ol != null and is_instance_valid(r_ol):
					r_ol.light_energy = 2.4 * r_pulse
			if bool(rdict.get("secured", false)) or is_grabbed:
				sec_cnt += 1
				if near_kemi and not bool(rdict.get("delivered", false)):
					rdict["delivered"] = true
					rdict["secured"] = true
					if is_grabbed:
						var p: Node = rnode.get_parent()
						if p != null:
							p.remove_child(rnode)
						rov.grabbed_item = null
						rov.carried_mass_kg = 0.0
						rov.gripper_open = true
						rnode.queue_free()
						rdict["node"] = null
					elif rnode != null and is_instance_valid(rnode):
						rnode.set_meta("done", true)
						rnode.visible = false
			if bool(rdict.get("delivered", false)):
				deliv_cnt += 1
		if not relics.is_empty():
			z["progress"] = clampf((float(deliv_cnt) * 0.5 + float(sec_cnt - deliv_cnt) * 0.25) / float(relics.size()) * 2.0, 0.0, 1.0)
			if deliv_cnt >= relics.size():
				_complete_zone(z)

	elif mtype == "pipeline_valve" or mtype == "harbor_inspect":
		var valves: Array = z.get("valves", [])
		var closed_cnt: int = 0
		for vd in valves:
			var vdict := vd as Dictionary
			var vnode: Node3D = vdict.get("node") as Node3D
			if vnode != null and is_instance_valid(vnode) and bool(vnode.get_meta("done", false)):
				if not bool(vdict.get("visual_closed", false)):
					_close_valve_entry(vdict)
				closed_cnt += 1
		if not valves.is_empty():
			z["progress"] = clampf(float(closed_cnt) / float(valves.size()), 0.0, 1.0)
			if closed_cnt >= valves.size():
				_complete_zone(z)

	elif mtype == "hydrothermal_scan":
		var vent_c: Vector3 = z["seabed_pos"] as Vector3 + Vector3(0.0, 1.5, 0.0)
		var in_field: bool = (rpos.distance_to(vent_c) <= 5.5)
		if not in_field:
			for vp in z.get("vent_world_positions", []):
				if rpos.distance_to(vp as Vector3) <= 5.5:
					in_field = true
					break
		if in_field:
			var s_sec: float = float(z["scan_sec"]) + delta
			z["scan_sec"] = s_sec
			z["progress"] = clampf(s_sec / 5.0, 0.0, 1.0)
			if s_sec >= 5.0:
				_complete_zone(z)

	elif mtype == "reef_inspect":
		var target_pos: Vector3 = z["seabed_pos"] as Vector3 + Vector3(0.0, 1.1, 0.0)
		if rpos.distance_to(target_pos) <= 4.5:
			var s_sec: float = float(z["scan_sec"]) + delta
			z["scan_sec"] = s_sec
			z["progress"] = clampf(s_sec / 4.0, 0.0, 1.0)
			if s_sec >= 4.0:
				_complete_zone(z)

	elif mtype == "ghost_net_clear":
		# Gentle current sway on hazard net
		for nv in z.get("net_visuals", []):
			var nnode: Node3D = nv as Node3D
			if nnode != null and is_instance_valid(nnode) and nnode.visible:
				nnode.rotation.y = sin(sim_time * 1.1) * 0.12
		# Allow 1.5 s continuous cut when ROV hovers close (<3.2 m) with rope cutter equipped
		var target_pos: Vector3 = z["seabed_pos"] as Vector3 + Vector3(0.0, 0.9, 0.0)
		var has_cutter: bool = (rov.config != null and rov.config.get_front_tool_id() == "rope_cutter")
		if has_cutter and rpos.distance_to(target_pos) <= 3.2:
			var s_sec: float = float(z["scan_sec"]) + delta
			z["scan_sec"] = s_sec
			z["progress"] = clampf(s_sec / 1.5, 0.0, 1.0)
			if s_sec >= 1.5:
				_clear_ghost_net_visuals(z)
				_complete_zone(z)


func _animate_zone_buoy(z: Dictionary, sim_time: float, wave_amp: float, is_selected: bool) -> void:
	var buoy: Node3D = z.get("buoy_node") as Node3D
	if buoy == null or not is_instance_valid(buoy):
		return
	var z_xz: Vector2 = z["local_xz"] as Vector2
	var b_off: Vector2 = z.get("buoy_offset_xz", Vector2.ZERO) as Vector2
	var bx: float = z_xz.x + b_off.x
	var bz: float = z_xz.y + b_off.y
	var wy: float = UnderwaterWorld.get_wave_height(bx, bz, sim_time, wave_amp)
	var h_dx: float = UnderwaterWorld.get_wave_height(bx + 0.7, bz, sim_time, wave_amp) - wy
	var h_dz: float = UnderwaterWorld.get_wave_height(bx, bz + 0.7, sim_time, wave_amp) - wy
	var phase: float = float(z.get("buoy_phase", 0.0))

	buoy.position = Vector3(b_off.x, wy, b_off.y)
	buoy.rotation = Vector3(
		clampf(h_dz * 0.38 + sin(sim_time * 1.3 + phase) * 0.045, -0.34, 0.34),
		0.0,
		clampf(-h_dx * 0.38 + cos(sim_time * 1.1 + phase) * 0.045, -0.34, 0.34)
	)

	var pulse: float = 0.65 + 0.35 * sin(sim_time * (4.2 if is_selected else 2.6) + phase)
	var lmat: StandardMaterial3D = z.get("buoy_lamp_mat") as StandardMaterial3D
	var blight: OmniLight3D = z.get("buoy_light") as OmniLight3D
	var hmat: StandardMaterial3D = z.get("buoy_halo_mat") as StandardMaterial3D
	if lmat != null:
		lmat.emission_energy_multiplier = (3.8 if is_selected else 2.8) * pulse
	if blight != null and is_instance_valid(blight):
		blight.light_energy = (3.2 if is_selected else 2.2) * pulse
	if hmat != null:
		hmat.emission_energy_multiplier = (2.1 if is_selected else 1.45) * pulse


func _close_valve_entry(vdict: Dictionary) -> void:
	var vnode: Node3D = vdict.get("node") as Node3D
	if vnode != null and is_instance_valid(vnode):
		vnode.set_meta("done", true)
		vnode.rotate_y(PI * 0.75)
	var vmat: StandardMaterial3D = vdict.get("mat") as StandardMaterial3D
	if vmat != null:
		vmat.albedo_color = Color(0.14, 0.94, 0.48)
		vmat.emission = Color(0.12, 0.88, 0.42)
	var bub: GPUParticles3D = vdict.get("bubbles") as GPUParticles3D
	if bub != null and is_instance_valid(bub):
		bub.emitting = false
	vdict["visual_closed"] = true


func _clear_ghost_net_visuals(z: Dictionary) -> void:
	for nv in z.get("net_visuals", []):
		var nnode: Node3D = nv as Node3D
		if nnode != null and is_instance_valid(nnode):
			nnode.visible = false
	var tmat: StandardMaterial3D = z.get("target_beacon_mat") as StandardMaterial3D
	if tmat != null:
		tmat.albedo_color = Color(0.12, 0.96, 0.56)
		tmat.emission = Color(0.10, 0.92, 0.50)


func _complete_zone(z: Dictionary) -> void:
	if bool(z["completed"]):
		return
	z["completed"] = true
	z["progress"] = 1.0
	completed_count += 1

	# Turn surface beacon buoy & halo luminous sea-emerald!
	var emerald := Color(0.10, 0.96, 0.58)
	var lmat: StandardMaterial3D = z.get("buoy_lamp_mat") as StandardMaterial3D
	if lmat != null:
		lmat.albedo_color = emerald
		lmat.emission = emerald
	var blight: OmniLight3D = z.get("buoy_light") as OmniLight3D
	if blight != null and is_instance_valid(blight):
		blight.light_color = emerald
	var hmat: StandardMaterial3D = z.get("buoy_halo_mat") as StandardMaterial3D
	if hmat != null:
		hmat.albedo_color = Color(emerald.r, emerald.g, emerald.b, 0.48)
		hmat.emission = emerald
	var tmat: StandardMaterial3D = z.get("target_beacon_mat") as StandardMaterial3D
	if tmat != null:
		tmat.albedo_color = emerald
		tmat.emission = emerald

	var pub: Dictionary = _to_public_radar_dict(z)
	mission_banner.emit("✔ GÖREV TAMAMLANDI: %s (Toplam: %d)" % [str(z["title"]), completed_count])
	mission_completed.emit(pub, completed_count)


func _clean_hull_patch_entry(pdict: Dictionary) -> void:
	pdict["cleaned"] = true
	var crust: MeshInstance3D = pdict.get("crust") as MeshInstance3D
	if crust != null and is_instance_valid(crust):
		crust.visible = false
	var clean_mi: MeshInstance3D = pdict.get("clean_mi") as MeshInstance3D
	if clean_mi != null and is_instance_valid(clean_mi):
		clean_mi.visible = true
	var halo: MeshInstance3D = pdict.get("halo") as MeshInstance3D
	if halo != null and is_instance_valid(halo):
		halo.visible = false


func _is_zone_blackbox_carried(z: Dictionary, rov: ROVVehicle) -> bool:
	var mt: String = str(z["type"])
	if mt != "wreck_blackbox" and mt != "island_salvage":
		return false
	if bool(z.get("bb_secured", false)):
		return true
	if rov != null and is_instance_valid(rov) and rov.grabbed_item != null:
		return rov.grabbed_item == z.get("blackbox_node")
	return false


func _destroy_zone_nodes(z: Dictionary) -> void:
	# Unregister interactables & hydrothermal vents from UnderwaterWorld cleanly
	if _world_ref != null and is_instance_valid(_world_ref):
		for it in z.get("interactables", []):
			var idx: int = _world_ref.interactables.find(it)
			if idx >= 0:
				_world_ref.interactables.remove_at(idx)
		for vp in z.get("vent_world_positions", []):
			var vidx: int = _world_ref.vent_positions.find(vp as Vector3)
			if vidx >= 0:
				_world_ref.vent_positions.remove_at(vidx)

	var z_root: Node3D = z.get("root") as Node3D
	if z_root != null and is_instance_valid(z_root):
		if z_root.get_parent() == self:
			remove_child(z_root)
		z_root.queue_free()


func _to_public_radar_dict(z: Dictionary) -> Dictionary:
	return {
		"id": str(z["id"]),
		"title": str(z["title"]),
		"type": str(z["type"]),
		"pos_xz": z["local_xz"] as Vector2,
		"depth_m": float(z["depth_m"]),
		"completed": bool(z["completed"]),
		"progress": float(z["progress"]),
		"selected": (str(z["id"]) == selected_zone_id),
		"objective_tr": str(z["objective_tr"]),
		"is_signature": bool(z.get("is_signature", false)),
	}
