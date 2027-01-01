class_name ROVToolManager
extends RefCounted

## Swappable Modular Front ROV Tool Suite (Section 6A):
##   0) Newton Kıskaç (Gripper)         — Grab/deliver samples & turn pipeline valves
##   1) Kaldırma Balonu (Lift Bag)      — Attach & inflate +22 kgf parachute bag on 16-19 kg heavy salvage!
##   2) Halat / Ağ Kesici (Rope Cutter) — Slice Ghost Fishing Nets & free fouled T200 propellers!
##   3) Temizleme Fırçası (Brush/Jet)   — Scrub biofouled algae/barnacles to expose structural weld cracks!
##   4) Sıcaklık / Radyasyon Probu      — 3s hover sampling at hydrothermal vents / leaks!

enum ToolType {
	GRIPPER = 0,
	LIFT_BAG = 1,
	ROPE_CUTTER = 2,
	CLEANING_BRUSH = 3,
	THERMAL_PROBE = 4,
}

const TOOL_NAMES: Array[String] = [
	"Newton Kıskaç",
	"Kaldırma Balonu (+22kgf)",
	"Halat / Ağ Kesici",
	"Temizleme Fırçası",
	"Sıcaklık/Radyasyon Probu",
]

const TOOL_SHORT: Array[String] = [
	"Kıskaç",
	"Kaldırma Balonu",
	"Ağ Kesici",
	"Fırça Nozulu",
	"Termal Prob",
]

var active_tool: int = ToolType.GRIPPER
var action_progress: float = 0.0 # 0..1 for continuous hold tools (Lift Bag / Brush / Probe)
var status_banner: String = ""
var status_timer: float = 0.0
var live_prompt: String = ""
var last_probe_temp_c: float = 14.0
var last_probe_rad_usv: float = 0.12

var _probe_hold_sec: float = 0.0
var _probe_vent_idx: int = -1
var _events: Array[String] = []


func set_tool(tool_id: int) -> void:
	active_tool = posmod(tool_id, TOOL_NAMES.size())
	action_progress = 0.0
	_probe_hold_sec = 0.0


func cycle_tool(step_dir: int = 1) -> int:
	set_tool(active_tool + step_dir)
	return active_tool


func get_active_tool_name() -> String:
	return TOOL_NAMES[clampi(active_tool, 0, TOOL_NAMES.size() - 1)]


func get_active_tool_short() -> String:
	return TOOL_SHORT[clampi(active_tool, 0, TOOL_SHORT.size() - 1)]


func pop_events() -> Array[String]:
	var out: Array[String] = _events.duplicate()
	_events.clear()
	return out


func on_tool_pressed(rov: ROVVehicle, world: UnderwaterWorld, hazards: HazardsManager) -> String:
	if rov == null or world == null:
		return ""
	if rov.is_tools_locked_by_bms():
		_push_status("⚡ BMS GÜÇ KORUMASI: Görev aletleri kilitli (<%8 pil veya sistem arızası)!")
		return status_banner
	if rov.config != null and rov.config.get_front_tool_id() == "none":
		_push_status("⚠ Ön görev yuvası boş — Atölye veya Ana Kalkış Noktasında alet takın!")
		return status_banner

	if active_tool == ToolType.GRIPPER:
		var msg: String = rov.toggle_gripper(world)
		_push_status(msg)
		return msg

	elif active_tool == ToolType.LIFT_BAG and hazards != null:
		var hs: Dictionary = hazards.get_nearest_salvage(rov.global_position, 2.2)
		if hs.is_empty():
			_push_status("Kaldırma Balonu: Yakında ağır yük (16–19 kg) yok!")
			return status_banner
		if hs["blocked"]:
			hs["tow"] = true
			_push_status("Yatay çekiş: [F] basılıyken yavaşça açık alana ilerle.")
			return status_banner
		if not bool(hs["bag_attached"]):
			if not hazards.bag_has_room(hs):
				_push_status("Balon için yer yok. Yükün üstünü boşalt.")
				return status_banner
			hs["bag_attached"] = true
			var bm: Node3D = hs["bag_mesh"] as Node3D
			if is_instance_valid(bm):
				bm.visible = true
			_push_status("Balon Bağlandı: %s — Şişirmek için [F] basılı tut!" % str(hs["label"]))
			return status_banner
		return "Şişiriliyor..."

	elif active_tool == ToolType.ROPE_CUTTER and hazards != null:
		var fouled_before: PackedByteArray = rov.damage.thruster_fouled.duplicate()
		var freed_p: int = rov.damage.clear_net_fouling()
		if freed_p > 0:
			for i in range(rov.config.thrusters.size()):
				var was_fouled: bool = (i < fouled_before.size() and fouled_before[i] == 1)
				if was_fouled and rov.damage.get_thruster_efficiency(i) > 0.10 and not rov.damage.is_esc_burned(i):
					rov.config.thrusters[i]["failed"] = false
			rov.mixer.rebuild(rov.config)
		var cut_msg: String = hazards.cut_nearest_net(rov.global_position, 2.8)
		if not cut_msg.is_empty():
			_push_status(cut_msg)
			return cut_msg
		if freed_p > 0:
			_push_status("✔ Ağ Kesici: %d motor pervanesi kurtarıldı!" % freed_p)
			return status_banner
		_push_status("Ağ Kesici çalıştı — yakında kesilecek ağ bulunamadı.")
		return status_banner

	elif active_tool == ToolType.CLEANING_BRUSH:
		_push_status("Temizleme Fırçası aktif — yosunlu yüzeye [F] basılı tutun (<1.3 m).")
		return status_banner

	elif active_tool == ToolType.THERMAL_PROBE:
		_push_status("Termal Prob aktif — hidrotermal bacaya (<1.8 m) yaklaşıp 3 sn tutun.")
		return status_banner

	return ""


func step_tool(dt: float, is_held: bool, rov: ROVVehicle, world: UnderwaterWorld, hazards: HazardsManager) -> void:
	if status_timer > 0.0:
		status_timer = maxf(0.0, status_timer - dt)
		if status_timer <= 0.0:
			status_banner = ""
	live_prompt = ""
	action_progress = 0.0
	if hazards != null:
		for load_data in hazards.heavy_salvage:
			if load_data["tow"] and (not is_held or active_tool != ToolType.LIFT_BAG or rov == null or rov.is_tools_locked_by_bms() or rov.global_position.distance_to(load_data["node"].global_position) > 2.2):
				load_data["tow"] = false
	if rov == null or world == null:
		return
	if rov.is_tools_locked_by_bms():
		if is_held:
			live_prompt = "⚡ BMS GÜÇ KORUMASI: Görev aletleri kilitli!"
		return
	if rov.config != null and rov.config.get_front_tool_id() == "none":
		return

	if active_tool == ToolType.GRIPPER:
		live_prompt = world.get_nearest_interactable_prompt(rov)

	elif active_tool == ToolType.LIFT_BAG and hazards != null:
		var hs: Dictionary = hazards.get_nearest_salvage(rov.global_position, 2.2)
		if not hs.is_empty():
			if hs["blocked"]:
				live_prompt = "Yük engelde · [F] basılı tutarak yana çek"
				return
			var bm: Node3D = hs["bag_mesh"] as Node3D
			var bag_ap: AnimationPlayer = hs.get("bag_anim_player") as AnimationPlayer
			var bub: GPUParticles3D = hs["bubbles"] as GPUParticles3D
			if not bool(hs["bag_attached"]):
				live_prompt = "[F] KALDIRMA BALONU BAĞLA: %s" % str(hs["label"])
			else:
				var pct: float = float(hs["inflate_pct"])
				if is_held:
					if not hazards.bag_has_room(hs):
						live_prompt = "Şişirme durdu · Yükün üstünü boşalt"
						bub.emitting = false
						return
					pct = minf(1.0, pct + dt / 2.2)
					hs["inflate_pct"] = pct
					if bag_ap != null and is_instance_valid(bag_ap) and bag_ap.has_animation("inflate"):
						var anim_inf: Animation = bag_ap.get_animation("inflate")
						bag_ap.play("inflate")
						bag_ap.seek(pct * (anim_inf.length if anim_inf != null else 1.0), true)
						bag_ap.pause()
						if is_instance_valid(bm):
							bm.scale = Vector3.ONE
					elif is_instance_valid(bm):
						var sc: float = lerpf(0.28, 1.35, pct)
						bm.scale = Vector3(sc, sc, sc)
					if is_instance_valid(bub):
						bub.emitting = true
					if pct >= 1.0:
						hs["floating"] = true
						if bag_ap != null and is_instance_valid(bag_ap) and bag_ap.has_animation("float_sway"):
							bag_ap.play("float_sway")
						_push_status("🎈 BALON ŞİŞTİ (+22 kgf)! %s yükseliyor." % str(hs["label"]))
				else:
					if is_instance_valid(bub):
						bub.emitting = false
				action_progress = pct
				live_prompt = "[F BASILI TUT] BALONU ŞİŞİR (%%%d): %s" % [int(roundf(pct * 100.0)), str(hs["label"])]

	elif active_tool == ToolType.ROPE_CUTTER and hazards != null:
		if rov.damage.get_fouled_thruster_count() > 0:
			live_prompt = "[F] AĞ KESİCİ: PERVANEDEKİ AĞI KES!"
		else:
			for gn in hazards.ghost_nets:
				if not bool(gn["cut"]) and rov.global_position.distance_to(gn["center"] as Vector3) < 2.8:
					live_prompt = "[F] HAYALET AĞI KES: %s" % str(gn["label"])
					break

	elif active_tool == ToolType.CLEANING_BRUSH and hazards != null:
		var bp: Dictionary = hazards.get_nearest_biofouled_patch(rov.global_position, 1.45)
		if not bp.is_empty():
			var pct: float = float(bp["clean_pct"])
			if is_held:
				pct = minf(1.0, pct + dt / 2.4)
				bp["clean_pct"] = pct
				bp["scrub_timer"] = 0.2
				var crust: MeshInstance3D = bp["crust_mesh"] as MeshInstance3D
				if is_instance_valid(crust):
					var rem: float = maxf(0.05, 1.0 - pct)
					crust.scale = Vector3(rem, rem, rem)
				var cbub: GPUParticles3D = bp["clean_particles"] as GPUParticles3D
				if is_instance_valid(cbub):
					cbub.emitting = true
				if pct >= 1.0:
					bp["cleaned"] = true
					hazards.cleaned_patches_count += 1
					if is_instance_valid(crust):
						crust.visible = false
					var crack: MeshInstance3D = bp["crack_mesh"] as MeshInstance3D
					if is_instance_valid(crack):
						crack.visible = true
					_push_status("✔ YÜZEY TEMİZLENDİ! %s ortaya çıktı — Lazer [K] + Fotoğraf [C] çek!" % str(bp["label"]))
			action_progress = pct
			live_prompt = "[F BASILI TUT] YOSUN TEMİZLE (%%%d): %s" % [int(roundf(pct * 100.0)), str(bp["label"])]

	elif active_tool == ToolType.THERMAL_PROBE and hazards != null:
		last_probe_temp_c = world.sample_water_temp_c(rov.global_position)
		last_probe_rad_usv = 0.12 + maxf(0.0, last_probe_temp_c - 15.0) * 0.045
		var best_vi: int = -1
		var best_d: float = 2.0
		for vi in range(world.vent_positions.size()):
			var d: float = rov.global_position.distance_to(world.vent_positions[vi])
			if d < best_d:
				best_d = d
				best_vi = vi
		if best_vi >= 0:
			var already_done: bool = hazards.probed_vent_indices.has(best_vi)
			if already_done:
				live_prompt = "✔ Baca #%d Ölçüldü: %.1f°C | %.2f µSv/h" % [best_vi + 1, last_probe_temp_c, last_probe_rad_usv]
			else:
				if _probe_vent_idx != best_vi:
					_probe_vent_idx = best_vi
					_probe_hold_sec = 0.0
				# Samples continuously while holding steady (or holding F!) inside 2.0 m of vent throat
				var speed_ok: bool = rov.linear_velocity.length() < 0.75
				if speed_ok or is_held:
					_probe_hold_sec = minf(3.0, _probe_hold_sec + dt)
					if _probe_hold_sec >= 3.0:
						hazards.probed_vent_indices.append(best_vi)
						hazards.probed_vents_count = hazards.probed_vent_indices.size()
						_push_status("🌡 TERMAL PROB ONAYLI (Baca #%d): %.1f°C | %.2f µSv/h kaydedildi!" % [best_vi + 1, last_probe_temp_c, last_probe_rad_usv])
				else:
					_probe_hold_sec = maxf(0.0, _probe_hold_sec - dt * 0.5)
				action_progress = _probe_hold_sec / 3.0
				live_prompt = "🌡 TERMAL PROB (%.1f/3.0 sn): %.1f°C | %.2f µSv/h (Sabit Kal)" % [_probe_hold_sec, last_probe_temp_c, last_probe_rad_usv]
		else:
			_probe_hold_sec = maxf(0.0, _probe_hold_sec - dt)


func _push_status(msg: String) -> void:
	status_banner = msg
	status_timer = 5.0
	_events.append(msg)
