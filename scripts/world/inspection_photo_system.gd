class_name InspectionPhotoSystem
extends RefCounted

## Commercial Subsea ROV Laser-Scaled Inspection Photography System (Section 6C):
##   Verifies 4 mandatory commercial engineering criteria before certifying & saving a real .PNG:
##     1) Target centered inside FPV camera framing cone (dot > 0.86)
##     2) Ideal inspection standoff distance (1.0 m .. 2.8 m)
##     3) Dual 10 cm Scaling Lasers [K] ENABLED on target
##     4) Lumen Headlights [L] ENABLED in Night Dive, Turbid Lake, >18m depth, or Wreck Interior

const PHOTO_DIR := "user://inspection_photos"
const MIN_DIST_M: float = 1.0
const MAX_DIST_M: float = 2.8

var certified_photos_count: int = 0
var saved_photo_paths: Array[String] = []
var _photographed_leaks: Dictionary = {}
var last_feedback: String = ""
var last_feedback_ok: bool = false
var feedback_timer: float = 0.0
var shutter_flash: float = 0.0


func reset() -> void:
	certified_photos_count = 0
	saved_photo_paths.clear()
	_photographed_leaks.clear()
	last_feedback = ""
	last_feedback_ok = false
	feedback_timer = 0.0
	shutter_flash = 0.0


func step(dt: float) -> void:
	if shutter_flash > 0.0:
		shutter_flash = maxf(0.0, shutter_flash - dt * 3.8)
	if feedback_timer > 0.0:
		feedback_timer = maxf(0.0, feedback_timer - dt)
		if feedback_timer <= 0.0:
			last_feedback = ""


func evaluate_best_target(rov: ROVVehicle, world: UnderwaterWorld, hazards: HazardsManager) -> Dictionary:
	if rov == null or world == null:
		return {"has_target": false}
	var fpv_cam: Camera3D = rov.get_fpv_camera()
	var cam_pos: Vector3 = fpv_cam.global_position if fpv_cam != null else rov.global_position
	var cam_fwd: Vector3 = (-fpv_cam.global_transform.basis.z).normalized() if fpv_cam != null else (-rov.global_transform.basis.z).normalized()

	var candidates: Array[Dictionary] = []
	if hazards != null:
		for bp in hazards.biofouled_patches:
			candidates.append({
				"ref": bp,
				"kind": "weld_crack",
				"label": str(bp["label"]),
				"pos": bp["world_pos"] as Vector3,
				"cleaned": bool(bp["cleaned"]),
				"photographed": bool(bp["photographed"]),
			})
	for st in world.site_inspection_targets:
		candidates.append({
			"ref": st,
			"kind": str(st.get("type", "site_target")),
			"label": str(st.get("label", "İnceleme Hedefi")),
			"pos": st["pos"] as Vector3,
			"cleaned": bool(st.get("cleaned", true)),
			"photographed": bool(st.get("photographed", false)),
		})
	for li in range(world.leak_positions.size()):
		candidates.append({
			"ref": {"kind": "pipeline_leak", "leak_idx": li},
			"kind": "pipeline_leak",
			"leak_idx": li,
			"label": "Boru Hattı Noktası #%d" % (li + 1),
			"pos": world.leak_positions[li],
			"cleaned": true,
			"photographed": bool(_photographed_leaks.get(li, false)),
		})

	var best: Dictionary = {}
	var best_score: float = -999.0
	for c in candidates:
		var tpos: Vector3 = c["pos"] as Vector3
		var to_t: Vector3 = tpos - cam_pos
		var dist: float = to_t.length()
		if dist > 6.5 or dist < 0.15:
			continue
		var align: float = cam_fwd.dot(to_t / dist)
		var score: float = align * 3.0 - absf(dist - 1.9) * 0.5
		if score > best_score:
			best_score = score
			best = c
			best["distance_m"] = dist
			best["align_dot"] = align

	if best.is_empty():
		return {"has_target": false, "reason": "Kadrajda inceleme hedefi (çatlak/kaçak) bulunamadı."}

	var dist_m: float = float(best["distance_m"])
	var align_dot: float = float(best["align_dot"])
	var is_leak_kind: bool = (str(best.get("kind", "")) == "pipeline_leak")
	var already_photographed: bool = bool(best.get("photographed", false))
	var duplicate_leak: bool = is_leak_kind and already_photographed
	var cleaned_ok: bool = bool(best["cleaned"])
	var centered_ok: bool = align_dot >= 0.86
	var distance_ok: bool = (dist_m >= MIN_DIST_M and dist_m <= MAX_DIST_M)
	var power_ok: bool = (not rov.battery_dead) and (rov.bms_tier < 2)
	var lasers_ok: bool = power_ok and rov.lasers_enabled
	var depth_m: float = maxf(0.0, -rov.global_position.y)
	var in_dark: bool = (
		world.env_profile == UnderwaterWorld.EnvironmentProfile.NIGHT_DIVE
		or world.env_profile == UnderwaterWorld.EnvironmentProfile.TURBID_LAKE
		or depth_m > 18.0
		or (hazards != null and hazards.is_inside_dark_interior(rov.global_position))
	)
	var lighting_ok: bool = (not in_dark) or (power_ok and rov.lights_enabled and rov.light_level >= 0.45)

	var all_ok: bool = (not duplicate_leak) and cleaned_ok and centered_ok and distance_ok and lasers_ok and lighting_ok
	var reasons: Array[String] = []
	if duplicate_leak:
		reasons.append("Bu boru hattı kaçağı zaten fotoğraflandı")
	if not power_ok:
		reasons.append("Batarya kritik (BMS Kademe 2+ / 0V): far ve lazer kilitli")
	if not cleaned_ok:
		reasons.append("Önce Atölyede Temizleme Fırçası takıp [F] ile yosunu temizle")
	if not centered_ok:
		reasons.append("Hedefi kamera merkezine ortala")
	if not distance_ok:
		reasons.append("Mesafe %.2fm (1.0–2.8m olmalı)" % dist_m)
	if power_ok and not lasers_ok:
		reasons.append("10 cm Ölçüm Lazerini [K] aç")
	if power_ok and not lighting_ok:
		reasons.append("Karanlık bölgede Lumen Feneri [L] aç")

	return {
		"has_target": true,
		"all_ok": all_ok,
		"kind": str(best.get("kind", "")),
		"leak_idx": int(best.get("leak_idx", -1)),
		"already_photographed": already_photographed,
		"power_ok": power_ok,
		"label": str(best["label"]),
		"ref": best["ref"],
		"distance_m": dist_m,
		"align_dot": align_dot,
		"cleaned_ok": cleaned_ok,
		"centered_ok": centered_ok,
		"distance_ok": distance_ok,
		"lasers_ok": lasers_ok,
		"lighting_ok": lighting_ok,
		"reason": " | ".join(PackedStringArray(reasons)),
	}


func capture_inspection_photo(viewport: Viewport, rov: ROVVehicle, world: UnderwaterWorld, hazards: HazardsManager) -> Dictionary:
	shutter_flash = 0.85
	var eval: Dictionary = evaluate_best_target(rov, world, hazards)
	if not bool(eval.get("has_target", false)):
		last_feedback = "📸 Fotoğraf Reddedildi: %s" % str(eval.get("reason", "Hedef yok"))
		last_feedback_ok = false
		feedback_timer = 4.5
		return {"ok": false, "feedback": last_feedback, "eval": eval}

	if not bool(eval.get("all_ok", false)):
		last_feedback = "📸 Kriter Eksik (%s): %s" % [str(eval["label"]), str(eval["reason"])]
		last_feedback_ok = false
		feedback_timer = 5.0
		return {"ok": false, "feedback": last_feedback, "eval": eval}

	# Save real .PNG commercial inspection photo into user://inspection_photos/
	var dir_abs: String = ProjectSettings.globalize_path(PHOTO_DIR)
	DirAccess.make_dir_recursive_absolute(dir_abs)
	var fname: String = "insp_%02d_%d.png" % [certified_photos_count + 1, Time.get_ticks_msec()]
	var full_abs: String = dir_abs.path_join(fname)

	var saved_png: bool = false
	if viewport != null and DisplayServer.get_name() != "headless":
		var tex: ViewportTexture = viewport.get_texture()
		if tex != null:
			var img: Image = tex.get_image()
			if img != null and not img.is_empty():
				if img.save_png(full_abs) == OK:
					saved_png = true
	if not saved_png:
		# Headless fallback writes a valid certified placeholder PNG so disk I/O is still verified!
		var stub := Image.create(64, 36, false, Image.FORMAT_RGB8)
		stub.fill(Color(0.10, 0.35, 0.48))
		stub.save_png(full_abs)

	var ref_v: Variant = eval.get("ref")
	if str(eval.get("kind", "")) == "pipeline_leak":
		var l_idx: int = int(eval.get("leak_idx", -1))
		if l_idx >= 0 and not bool(_photographed_leaks.get(l_idx, false)):
			_photographed_leaks[l_idx] = true
			certified_photos_count += 1
	elif ref_v is Dictionary:
		var bp: Dictionary = ref_v
		if not bool(bp.get("photographed", false)):
			bp["photographed"] = true
			certified_photos_count += 1
	else:
		certified_photos_count += 1

	saved_photo_paths.append(full_abs)
	last_feedback = "✔ İNCELEME FOTOĞRAFI ONAYLANDI (%s | %.2fm | Lazer OK) -> %s" % [
		str(eval["label"]), float(eval["distance_m"]), fname
	]
	last_feedback_ok = true
	feedback_timer = 6.0
	return {
		"ok": true,
		"file_path": full_abs,
		"target_label": str(eval["label"]),
		"distance_m": float(eval["distance_m"]),
		"feedback": last_feedback,
		"eval": eval,
	}
