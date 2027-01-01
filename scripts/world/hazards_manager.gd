class_name HazardsManager
extends Node3D

## Dynamic Subsea Hazards & Commercial Offshore Work Targets:
##   1) Explorable Dark Shipwreck Interior Cargo Corridor (navigable enclosed hold + data disk + snag risk)
##   2) 3 Swaying Ghost Fishing Nets (Area3D -> lingering > 2.0 s fouls & jams a T200 propeller!)
##   3) 2 Heavy Salvage Objects (16.5 kg Engine Block & 19.0 kg Ship Anchor) for Lift Bag (+22 kgf) recovery
##   4) 3 Biofouled Structural Weld Cracks (must be cleaned with Cleaning Brush to expose crack for photo!)

var ghost_nets: Array[Dictionary] = []
var heavy_salvage: Array[Dictionary] = []
var biofouled_patches: Array[Dictionary] = []
var extra_dark_aabbs: Array[AABB] = []
var wreck_interior_aabb: AABB = AABB(Vector3(6.8, -31.2, -53.6), Vector3(3.6, 2.8, 7.2))
var wreck_data_disk_pos: Vector3 = Vector3(8.6, -30.5, -52.4)
var _has_wreck_corridor: bool = true

var active_net_exposure_sec: float = 0.0
var in_ghost_net_now: bool = false
var cleaned_patches_count: int = 0
var salvaged_heavy_count: int = 0
var probed_vents_count: int = 0
var probed_vent_indices: Array[int] = []

var _sim_time: float = 0.0
var _net_mat: StandardMaterial3D


func clear_all() -> void:
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	ghost_nets.clear()
	heavy_salvage.clear()
	biofouled_patches.clear()
	extra_dark_aabbs.clear()
	active_net_exposure_sec = 0.0
	in_ghost_net_now = false
	cleaned_patches_count = 0
	salvaged_heavy_count = 0
	probed_vents_count = 0
	probed_vent_indices.clear()
	_has_wreck_corridor = false


func build_all() -> void:
	build_for_site("baslangic", false, [])


func build_for_site(site_id: String, use_glb_visuals: bool = false, dark_boxes: Array = []) -> void:
	clear_all()
	for entry in dark_boxes:
		if not (entry is Dictionary):
			continue
		var d := entry as Dictionary
		var mn_arr: Array = d.get("min", [])
		var mx_arr: Array = d.get("max", [])
		if mn_arr.size() >= 3 and mx_arr.size() >= 3:
			var mn := Vector3(float(mn_arr[0]), float(mn_arr[1]), float(mn_arr[2]))
			var mx := Vector3(float(mx_arr[0]), float(mx_arr[1]), float(mx_arr[2]))
			extra_dark_aabbs.append(AABB(mn, mx - mn))
	if site_id == "baslangic":
		_has_wreck_corridor = true
		_build_shipwreck_interior_corridor(use_glb_visuals)
		_build_ghost_nets()
		_build_heavy_salvage_items()
		_build_biofouled_weld_patches()
	else:
		_has_wreck_corridor = false


func reset_all() -> void:
	active_net_exposure_sec = 0.0
	in_ghost_net_now = false
	cleaned_patches_count = 0
	salvaged_heavy_count = 0
	probed_vents_count = 0
	probed_vent_indices.clear()

	for gn in ghost_nets:
		gn["cut"] = false
		var nnode: Node3D = gn["node"] as Node3D
		if is_instance_valid(nnode):
			nnode.visible = true
			nnode.scale = Vector3.ONE

	for hs in heavy_salvage:
		hs["bag_attached"] = false
		hs["inflate_pct"] = 0.0
		hs["floating"] = false
		hs["recovered"] = false
		hs["vel_y"] = 0.0
		hs["blocked"] = false
		hs["tow"] = false
		var bag_col := hs["bag_collision"] as CollisionShape3D
		bag_col.disabled = true
		var body: Node3D = hs["node"] as Node3D
		if is_instance_valid(body):
			body.global_position = hs["spawn_pos"] as Vector3
		var bag: Node3D = hs["bag_mesh"] as Node3D
		var bag_ap: AnimationPlayer = hs.get("bag_anim_player") as AnimationPlayer
		if is_instance_valid(bag):
			bag.visible = false
			bag.scale = Vector3.ONE if (bag_ap != null and bag_ap.has_animation("inflate")) else Vector3(0.25, 0.25, 0.25)
		if bag_ap != null and is_instance_valid(bag_ap):
			bag_ap.stop()
			if bag_ap.has_animation("inflate"):
				bag_ap.play("inflate")
				bag_ap.seek(0.0, true)
				bag_ap.pause()
		var bub: GPUParticles3D = hs["bubbles"] as GPUParticles3D
		if is_instance_valid(bub):
			bub.emitting = false

	for bp in biofouled_patches:
		bp["clean_pct"] = 0.0
		bp["cleaned"] = false
		bp["photographed"] = false
		var crust: MeshInstance3D = bp["crust_mesh"] as MeshInstance3D
		if is_instance_valid(crust):
			crust.visible = true
			crust.scale = Vector3.ONE
		var crack: MeshInstance3D = bp["crack_mesh"] as MeshInstance3D
		if is_instance_valid(crack):
			crack.visible = false
		var cbub: GPUParticles3D = bp["clean_particles"] as GPUParticles3D
		if is_instance_valid(cbub):
			cbub.emitting = false


func is_inside_dark_interior(world_pos: Vector3) -> bool:
	if _has_wreck_corridor and wreck_interior_aabb.has_point(world_pos):
		return true
	for box in extra_dark_aabbs:
		if box.has_point(world_pos):
			return true
	return false


func step_hazards(dt: float, rov: ROVVehicle, integrate_salvage: bool = true) -> Dictionary:
	_sim_time += dt
	var warning_msg: String = ""

	# 1) Animate swaying Ghost Nets & detect ROV entanglement (> 2.0 s inside uncut net jams a thruster!)
	in_ghost_net_now = false
	for gn in ghost_nets:
		var nnode: Node3D = gn["node"] as Node3D
		if not is_instance_valid(nnode) or bool(gn["cut"]):
			continue
		var phase: float = float(gn["phase"])
		nnode.rotation.z = sin(_sim_time * 1.15 + phase) * 0.09
		nnode.rotation.x = cos(_sim_time * 0.85 + phase) * 0.05
		if rov != null:
			var half_ext: Vector3 = gn["half_ext"] as Vector3
			var local_p: Vector3 = nnode.to_local(rov.global_position) if nnode.is_inside_tree() else (nnode.transform.affine_inverse() * rov.global_position)
			if absf(local_p.x) <= half_ext.x and absf(local_p.y) <= half_ext.y and absf(local_p.z) <= half_ext.z:
				in_ghost_net_now = true

	if in_ghost_net_now and rov != null:
		active_net_exposure_sec += dt
		warning_msg = "⚠ HAYALET BALIK AĞI! (%.1f/2.0 sn — Uzaklaş veya Atölyede Ağ Kesici takıp [F] ile kes!)" % minf(active_net_exposure_sec, 2.0)
		if active_net_exposure_sec >= 2.0:
			active_net_exposure_sec = 0.0
			# Foul the first healthy thruster!
			for ti in range(rov.config.thrusters.size()):
				if rov.damage.get_thruster_efficiency(ti) > 0.10:
					if rov.damage.foul_thruster_with_net(ti):
						rov.config.thrusters[ti]["failed"] = true
						rov.mixer.rebuild(rov.config)
						warning_msg = "⚠ PERVANE AĞA DOLANDI! (M%d Kilitlendi)" % (ti + 1)
					break
	else:
		active_net_exposure_sec = maxf(0.0, active_net_exposure_sec - dt * 1.5)

	if integrate_salvage:
		step_salvage(dt, rov)
	for load_data in heavy_salvage:
		if load_data["blocked"] and warning_msg.is_empty():
			warning_msg = "Balon engelde! Yüke yaklaş, [F] ile açık alana çek."
			break

	# 3) Stop cleaning particles when not actively scrubbed
	for bp in biofouled_patches:
		var t_emit: float = float(bp.get("scrub_timer", 0.0))
		if t_emit > 0.0:
			bp["scrub_timer"] = maxf(0.0, t_emit - dt)
		else:
			var cbub: GPUParticles3D = bp["clean_particles"] as GPUParticles3D
			if is_instance_valid(cbub) and cbub.emitting:
				cbub.emitting = false

	return {
		"in_ghost_net": in_ghost_net_now,
		"net_exposure_sec": active_net_exposure_sec,
		"warning": warning_msg,
	}


func bag_has_room(hs: Dictionary) -> bool:
	var body := hs["node"] as PhysicsBody3D
	var envelope := hs["bag_collision"] as CollisionShape3D
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = envelope.shape
	query.transform = envelope.global_transform
	query.collision_mask = body.collision_mask
	query.exclude = [body.get_rid()]
	return body.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func step_salvage(dt: float, rov: ROVVehicle) -> void:
	for hs in heavy_salvage:
		if not hs["floating"] or hs["recovered"]:
			continue
		var body := hs["node"] as AnimatableBody3D
		if not is_instance_valid(body):
			continue
		var envelope := hs["bag_collision"] as CollisionShape3D
		envelope.disabled = false
		if hs["tow"] and is_instance_valid(rov):
			var toward := rov.global_position - body.global_position
			toward.y = 0.0
			var distance := toward.length()
			if distance > 0.88 and distance < 2.25:
				body.move_and_collide(toward.normalized() * minf(0.65 * dt, distance - 0.88), false, 0.002)
		# At 120 Hz the first rise after a stop is smaller than the safety
		# margin. Keep the blocked state until there is real clearance again.
		if hs["blocked"]:
			# Check the entire load, not just the round top of the bag at a deck edge.
			var clearance := minf(1.6, -0.45 - body.global_position.y)
			var above := body.move_and_collide(Vector3.UP * clearance, true, 0.002)
			if above != null:
				continue
		var mass_kg := float(hs["mass_kg"])
		var acceleration := (22.0 - mass_kg) * 9.81 / maxf(4.0, mass_kg)
		var vy := minf(2.6, float(hs["vel_y"]) + acceleration * dt)
		var rise := minf(vy * dt, maxf(0.0, -0.45 - body.global_position.y))
		# Sweep both shapes in one motion, including the upper envelope of the inflated bag.
		var collision := body.move_and_collide(Vector3.UP * rise, false, 0.002)
		var blocked := collision != null and collision.get_normal().y < -0.01
		hs["blocked"] = blocked
		hs["vel_y"] = 0.0 if blocked else vy
		if not blocked:
			hs["tow"] = false
		var bubbles := hs["bubbles"] as GPUParticles3D
		if not blocked and body.global_position.y >= -0.451:
			hs["recovered"] = true
			salvaged_heavy_count += 1
		bubbles.emitting = not blocked and not hs["recovered"]


func cut_nearest_net(world_pos: Vector3, max_dist: float = 2.6) -> String:
	var best_d: float = max_dist
	var best_gn: Dictionary = {}
	for gn in ghost_nets:
		if bool(gn["cut"]):
			continue
		var d: float = world_pos.distance_to(gn["center"] as Vector3)
		if d < best_d:
			best_d = d
			best_gn = gn
	if best_gn.is_empty():
		return ""
	best_gn["cut"] = true
	var nnode: Node3D = best_gn["node"] as Node3D
	if is_instance_valid(nnode):
		nnode.visible = false
	active_net_exposure_sec = 0.0
	return "✔ Hayalet Balık Ağı Kesildi (%s)!" % str(best_gn["label"])


func get_nearest_salvage(world_pos: Vector3, max_dist: float = 2.0) -> Dictionary:
	var best_d: float = max_dist
	var best_hs: Dictionary = {}
	for hs in heavy_salvage:
		if bool(hs["recovered"]) or (bool(hs["floating"]) and not bool(hs["blocked"])):
			continue
		var body: Node3D = hs["node"] as Node3D
		if not is_instance_valid(body):
			continue
		var d: float = world_pos.distance_to(body.global_position)
		if d < best_d:
			best_d = d
			best_hs = hs
	return best_hs


func get_nearest_biofouled_patch(world_pos: Vector3, max_dist: float = 1.45) -> Dictionary:
	var best_d: float = max_dist
	var best_bp: Dictionary = {}
	for bp in biofouled_patches:
		if bool(bp["cleaned"]):
			continue
		var d: float = world_pos.distance_to(bp["world_pos"] as Vector3)
		if d < best_d:
			best_d = d
			best_bp = bp
	return best_bp


func get_all_inspection_targets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for bp in biofouled_patches:
		out.append(bp)
	return out


func _build_shipwreck_interior_corridor(use_glb_visuals: bool = false) -> void:
	# Navigable dark enclosed sunken cargo hold right beside Deep Shipwreck (solid walls, roof, interior ribs!)
	var hold := StaticBody3D.new()
	hold.name = "ShipwreckInteriorCorridor"
	var center := Vector3(8.6, -29.8, -50.0)
	hold.position = center

	if not use_glb_visuals:
		var hull_mat := PBRMaterials.get_rusted_marine_steel(Color(0.28, 0.23, 0.20), 0.72)
		var rib_mat := PBRMaterials.get_rusted_marine_steel(Color(0.20, 0.18, 0.17), 0.80)

		# Floor, Ceiling, Left Wall, Right Wall, Back Bulkhead (front +Z is open archway to fly into!)
		var slabs := [
			[Vector3(3.6, 0.18, 7.2), Vector3(0.0, -1.32, 0.0)],  # Floor
			[Vector3(3.6, 0.22, 7.2), Vector3(0.0, 1.32, 0.0)],   # Solid Roof (dark interior!)
			[Vector3(0.20, 2.6, 7.2), Vector3(-1.72, 0.0, 0.0)],  # Left Wall
			[Vector3(0.20, 2.6, 7.2), Vector3(1.72, 0.0, 0.0)],   # Right Wall
			[Vector3(3.6, 2.6, 0.22), Vector3(0.0, 0.0, -3.52)],  # Back Bulkhead
			# Interior steel structural doorway ribs (creates authentic tight passage & tether snag hazard!)
			[Vector3(0.75, 2.4, 0.22), Vector3(-1.28, 0.0, 0.5)],
			[Vector3(0.75, 2.4, 0.22), Vector3(1.28, 0.0, -1.2)],
		]
		for si in range(slabs.size()):
			var sz: Vector3 = slabs[si][0]
			var sp: Vector3 = slabs[si][1]
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = sz
			mi.mesh = bm
			mi.position = sp
			mi.material_override = rib_mat if si >= 5 else hull_mat
			hold.add_child(mi)

			var col := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = sz
			col.shape = bs
			col.position = sp
			hold.add_child(col)

		# Entry frame hazard marker lights (red/green clearance guides)
		for lx in [-1.52, 1.52]:
			var guide := MeshInstance3D.new()
			var gs := SphereMesh.new()
			gs.radius = 0.08; gs.height = 0.16
			guide.mesh = gs
			guide.position = Vector3(lx, 0.95, 3.52)
			guide.material_override = PBRMaterials.get_emissive_led(Color(0.98, 0.20, 0.18) if lx < 0.0 else Color(0.16, 0.94, 0.44), 2.2)
			hold.add_child(guide)

	# Dim red emergency bulkhead glow deep inside the corridor
	var inner_light := OmniLight3D.new()
	inner_light.position = Vector3(0.0, 0.75, -2.6)
	inner_light.light_color = Color(1.0, 0.22, 0.14)
	inner_light.light_energy = 1.4
	inner_light.omni_range = 4.5
	hold.add_child(inner_light)
	add_child(hold)


func _build_ghost_nets() -> void:
	ghost_nets.clear()
	# Procedural translucent knotted ghost-net texture
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(64):
		for x in range(64):
			var d1: int = (x + y) % 16
			var d2: int = (x - y + 64) % 16
			if d1 <= 1 or d2 <= 1:
				var knot: float = 0.85 if (d1 <= 1 and d2 <= 1) else 0.56
				img.set_pixel(x, y, Color(0.46, 0.50, 0.36, knot))
	var tex := ImageTexture.create_from_image(img)
	_net_mat = StandardMaterial3D.new()
	_net_mat.albedo_texture = tex
	_net_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_net_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_net_mat.uv1_scale = Vector3(4.5, 3.5, 1.0)
	_net_mat.roughness = 0.90

	var rig_y: float = UnderwaterWorld.get_seabed_height(-7.5, -32.0)
	var specs := [
		["Resif Hayalet Ağı", Vector3(11.8, -9.2, -13.5), Vector3(3.4, 2.8, 1.4), 18.0, 0.0],
		["Kule Hayalet Ağı", Vector3(-4.2, rig_y + 4.8, -31.8), Vector3(3.6, 3.0, 1.4), -25.0, 1.8],
		["Batık Giriş Ağı", Vector3(8.6, -29.6, -45.2), Vector3(3.2, 2.5, 1.3), 8.0, 3.4],
	]
	for i in range(specs.size()):
		var lbl: String = str(specs[i][0])
		var pos: Vector3 = specs[i][1]
		var sz: Vector3 = specs[i][2]
		var yaw: float = float(specs[i][3])
		var ph: float = float(specs[i][4])

		var root_n := Node3D.new()
		root_n.name = "GhostNet_%d" % i
		root_n.position = pos
		root_n.rotation_degrees = Vector3(0.0, yaw, 0.0)

		for z_off in [-0.25, 0.25]:
			var curtain := MeshInstance3D.new()
			var pm := PlaneMesh.new()
			pm.size = Vector2(sz.x, sz.y)
			pm.orientation = PlaneMesh.FACE_Z
			curtain.mesh = pm
			curtain.position = Vector3(0.0, 0.0, z_off)
			curtain.material_override = _net_mat
			curtain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root_n.add_child(curtain)

		# Small entangled crimson buoy floats along top rope so pilot can spot hazard with lights/sonar
		for fx in [-sz.x * 0.4, 0.0, sz.x * 0.4]:
			var fl := MeshInstance3D.new()
			var fs := SphereMesh.new()
			fs.radius = 0.085; fs.height = 0.14
			fl.mesh = fs
			fl.position = Vector3(fx, sz.y * 0.48, 0.0)
			fl.material_override = PBRMaterials.get_syntactic_foam(Color(0.84, 0.34, 0.14), 4.0)
			root_n.add_child(fl)

		add_child(root_n)
		ghost_nets.append({
			"label": lbl,
			"node": root_n,
			"center": pos,
			"half_ext": sz * 0.5,
			"phase": ph,
			"cut": false,
		})


func _build_heavy_salvage_items() -> void:
	heavy_salvage.clear()
	var specs := [
		["Batık Dizel Motor Bloğu (16.5 kg)", Vector3(-4.2, UnderwaterWorld.get_seabed_height(-4.2, -8.8) + 0.34, -8.8), 16.5, Vector3(0.68, 0.52, 0.82)],
		["Ağır Gemi Çapası (19.0 kg)", Vector3(13.2, UnderwaterWorld.get_seabed_height(13.2, -20.5) + 0.32, -20.5), 19.0, Vector3(0.85, 0.44, 0.62)],
	]
	var heavy_mat := PBRMaterials.get_rusted_marine_steel(Color(0.36, 0.30, 0.25), 0.78)
	var bag_mat := PBRMaterials.get_syntactic_foam(Color(0.92, 0.42, 0.08), 3.0)

	for i in range(specs.size()):
		var lbl: String = str(specs[i][0])
		var pos: Vector3 = specs[i][1]
		var m_kg: float = float(specs[i][2])
		var sz: Vector3 = specs[i][3]

		var body := AnimatableBody3D.new()
		body.sync_to_physics = false
		body.name = "HeavySalvage_%d" % i
		body.position = pos

		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = sz
		mi.mesh = bm
		mi.material_override = heavy_mat
		body.add_child(mi)

		# Lifting shackle eye ring on top
		var eye := MeshInstance3D.new()
		var tor := TorusMesh.new()
		tor.inner_radius = 0.05; tor.outer_radius = 0.08
		eye.mesh = tor
		eye.position = Vector3(0.0, sz.y * 0.5 + 0.06, 0.0)
		eye.material_override = PBRMaterials.get_emissive_led(Color(0.96, 0.68, 0.14), 1.4)
		body.add_child(eye)

		var col := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sz
		col.shape = bs
		body.add_child(col)

		# Inflatable Parachute Lift Bag (starts hidden, inflates on F hold!)
		var bag_root := Node3D.new()
		bag_root.visible = false
		var bag_glb: Node3D = ROVAssetLoader.build_inflated_lift_bag()
		var bag_ap: AnimationPlayer = ROVAssetLoader.find_anim_player(bag_glb) if bag_glb != null else null
		if bag_ap != null and bag_ap.has_animation("float_sway"):
			var sway_init: Animation = bag_ap.get_animation("float_sway")
			if sway_init != null:
				sway_init.loop_mode = Animation.LOOP_LINEAR
		bag_root.scale = Vector3.ONE if (bag_ap != null and bag_ap.has_animation("inflate")) else Vector3(0.25, 0.25, 0.25)
		if bag_glb != null:
			# ShackleAnchor is at (0,0,0) in acc_lift_bag_inflated.glb — attach directly at salvage top (sz.y * 0.5)
			bag_root.position = Vector3(0.0, sz.y * 0.5, 0.0)
			bag_glb.scale = Vector3(1.4, 1.4, 1.4) # ~0.85 m full inflated height
			bag_root.add_child(bag_glb)
		else:
			bag_root.position = Vector3(0.0, sz.y * 0.5 + 0.55, 0.0)
			var dome := MeshInstance3D.new()
			var sph := SphereMesh.new()
			sph.radius = 0.42; sph.height = 0.88
			dome.mesh = sph
			dome.position = Vector3(0.0, 0.48, 0.0)
			dome.material_override = bag_mat
			bag_root.add_child(dome)

			var strap := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.015; cyl.bottom_radius = 0.015; cyl.height = 0.55
			strap.mesh = cyl
			strap.position = Vector3(0.0, -0.15, 0.0)
			strap.material_override = PBRMaterials.get_carbon_fiber()
			bag_root.add_child(strap)
		body.add_child(bag_root)

		# Dome, shackle and sway clearance, measured in local metres from the load top.
		var envelope := CollisionShape3D.new()
		envelope.name = "InflatedBag"
		var cap := CapsuleShape3D.new()
		cap.radius = 0.31 if bag_glb != null else 0.58
		cap.height = 0.93 if bag_glb != null else 1.85
		envelope.shape = cap
		envelope.position.y = sz.y * 0.5 + cap.height * 0.5
		envelope.disabled = true
		body.add_child(envelope)

		var bub := GPUParticles3D.new()
		bub.position = Vector3(0.0, sz.y * 0.5 + 0.2, 0.0)
		bub.amount = 36
		bub.lifetime = 2.0
		bub.emitting = false
		var pmat := ParticleProcessMaterial.new()
		pmat.direction = Vector3(0.0, 1.0, 0.0)
		pmat.spread = 22.0
		pmat.initial_velocity_min = 0.8
		pmat.initial_velocity_max = 1.6
		pmat.gravity = Vector3(0.0, 0.6, 0.0)
		bub.process_material = pmat
		var bsm := SphereMesh.new()
		bsm.radius = 0.028; bsm.height = 0.056
		var bsmat := StandardMaterial3D.new()
		bsmat.albedo_color = Color(0.88, 0.96, 1.0, 0.72)
		bsmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bsm.material = bsmat
		bub.draw_pass_1 = bsm
		body.add_child(bub)

		add_child(body)
		heavy_salvage.append({
			"label": lbl,
			"node": body,
			"bag_mesh": bag_root,
			"bag_collision": envelope,
			"blocked": false,
			"tow": false,
			"bag_anim_player": bag_ap,
			"bubbles": bub,
			"spawn_pos": pos,
			"mass_kg": m_kg,
			"bag_attached": false,
			"inflate_pct": 0.0,
			"floating": false,
			"recovered": false,
			"vel_y": 0.0,
		})


func _build_biofouled_weld_patches() -> void:
	biofouled_patches.clear()
	var rig_y: float = UnderwaterWorld.get_seabed_height(-7.5, -32.0)
	# 3 realistic marine biofouling crusts bolted flush onto Jacket Rig leg, Pipeline Flange & Shipwreck Hull!
	var specs := [
		["Kule Bacağı Kaynak Çatlağı #1", Vector3(-5.7, rig_y + 7.5, -29.95), Vector3(0.0, 0.0, 0.0)],
		["Boru Hattı Flanş Çatlağı #2", Vector3(-18.0, -16.65, -20.5), Vector3(0.0, 15.0, 0.0)],
		["Batık Karina Kaynak Çatlağı #3", Vector3(6.2, -29.8, -48.5), Vector3(0.0, -22.0, 0.0)],
	]
	var algae_mat := PBRMaterials.get_rock_material(Color(0.24, 0.34, 0.18), 0.92)
	var crack_mat := StandardMaterial3D.new()
	crack_mat.albedo_color = Color(0.16, 0.02, 0.02)
	crack_mat.emission_enabled = true
	crack_mat.emission = Color(0.95, 0.16, 0.12)
	crack_mat.emission_energy_multiplier = 1.65
	crack_mat.roughness = 0.85

	for i in range(specs.size()):
		var lbl: String = str(specs[i][0])
		var pos: Vector3 = specs[i][1]
		var rot_d: Vector3 = specs[i][2]

		var holder := Node3D.new()
		holder.name = "BiofouledWeld_%d" % i
		holder.position = pos
		holder.rotation_degrees = rot_d

		# Steel test plate backing
		var plate := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.68, 0.48, 0.08)
		plate.mesh = pm
		plate.material_override = PBRMaterials.get_rusted_marine_steel(Color(0.46, 0.42, 0.38), 0.65)
		holder.add_child(plate)

		# Hidden Structural Crack (revealed once biofouling is brushed off!)
		var crack := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(0.42, 0.045, 0.10)
		crack.mesh = cm
		crack.rotation_degrees = Vector3(0.0, 0.0, 14.0)
		crack.material_override = crack_mat
		crack.visible = false
		holder.add_child(crack)

		# Thick algae / barnacle biofouling crust covering the crack
		var crust := MeshInstance3D.new()
		var crm := BoxMesh.new()
		crm.size = Vector3(0.56, 0.38, 0.13)
		crust.mesh = crm
		crust.position = Vector3(0.0, 0.0, 0.02)
		crust.material_override = algae_mat
		holder.add_child(crust)

		var clean_p := GPUParticles3D.new()
		clean_p.amount = 34
		clean_p.lifetime = 1.4
		clean_p.emitting = false
		var pmat := ParticleProcessMaterial.new()
		pmat.direction = Vector3(0.0, 0.4, 1.0)
		pmat.spread = 48.0
		pmat.initial_velocity_min = 0.5
		pmat.initial_velocity_max = 1.4
		clean_p.process_material = pmat
		var sm := SphereMesh.new()
		sm.radius = 0.036; sm.height = 0.072
		var smat := StandardMaterial3D.new()
		smat.albedo_color = Color(0.38, 0.44, 0.24, 0.55)
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.material = smat
		clean_p.draw_pass_1 = sm
		holder.add_child(clean_p)

		add_child(holder)
		biofouled_patches.append({
			"label": lbl,
			"node": holder,
			"world_pos": pos,
			"crust_mesh": crust,
			"crack_mesh": crack,
			"clean_particles": clean_p,
			"clean_pct": 0.0,
			"cleaned": false,
			"photographed": false,
			"scrub_timer": 0.0,
		})
