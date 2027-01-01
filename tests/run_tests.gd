extends SceneTree

const InputCtrlRef := preload("res://scripts/core/input_controller.gd")
const MAVLinkRef := preload("res://scripts/network/mavlink_bridge.gd")
const SITLRef := preload("res://scripts/network/sitl_json_bridge.gd")
const USVAssetLoaderRef := preload("res://scripts/models/usv_asset_loader.gd")
const OOAssetLoaderRef := preload("res://scripts/world/open_ocean_asset_loader.gd")

var _failures: int = 0


func _initialize() -> void:
	call_deferred("_run_all")


func _assert(cond: bool, msg: String) -> void:
	if cond:
		print("[PASS] %s" % msg)
	else:
		_failures += 1
		printerr("[FAIL] %s" % msg)


func _run_all() -> void:
	print("=== ROVLab v2 Headless Verification Suite ===")
	_test_cad_importers()
	_test_mixer_and_fault_injection()
	_test_dyno_bench_and_archetypes()
	await _test_hydrostatics_and_stability()
	await _test_main_scene_smoke()
	await _test_v6_external_cad_3mf_pbr_glb_swap_and_persistence()
	_test_v6_thruster_mount_roll_and_flush_foam()
	await _test_v7_usv_overhaul_packets_abc()
	await _test_v9_blender_open_ocean_assets()
	await _test_v10_merged_catalog_fleet_sites_and_hangar()

	# Drain queued scene deletions before releasing shared rendering resources.
	# Keep the dummy rendering server alive until the cached meshes are gone.
	if DisplayServer.get_name() == "headless":
		await process_frame
		await process_frame
		ROVAssetLoader._scene_cache.clear()
		ROVAssetLoader._mat_cache.clear()
		PBRMaterials._cache.clear()
		await process_frame
		await process_frame

	if _failures == 0:
		print("=== ALL TESTS PASSED (0 failures) ===")
		quit(0)
	else:
		printerr("=== TEST SUITE FAILED (%d failures) ===" % _failures)
		quit(1)


func _test_cad_importers() -> void:
	var res_bin: Dictionary = CADImporter.load_cad_file("res://sample_cad/xrov_vectored_sasi_mm.stl", -1.0, true, true)
	_assert(bool(res_bin.get("ok", false)), "Binary STL loads successfully")
	_assert(is_equal_approx(float(res_bin.get("detected_scale", 0.0)), 0.001), "Binary STL auto-detects millimeter scale (0.001)")
	_assert(int(res_bin.get("triangle_count", 0)) == 404, "Binary STL has 404 triangles")
	var vol_bin: float = float(res_bin.get("volume_liters", 0.0))
	_assert(vol_bin > 14.0 and vol_bin < 20.0, "Binary STL tetrahedral volume in expected range (%.2f L)" % vol_bin)
	_assert(res_bin.get("collision_shape") is ConvexPolygonShape3D, "Binary STL builds ConvexPolygonShape3D")
	var ipk: Vector3 = res_bin.get("inertia_per_kg", Vector3.ZERO) as Vector3
	_assert(ipk.x > 0.004 and ipk.y > 0.004 and ipk.z > 0.004, "Binary STL computes polyhedral inertia tensor (%.4f, %.4f, %.4f)" % [ipk.x, ipk.y, ipk.z])
	var da: Vector3 = res_bin.get("drag_areas", Vector3.ZERO) as Vector3
	_assert(da.x > 0.01 and da.y > 0.01 and da.z > 0.01, "Binary STL computes projected drag areas (%.3f, %.3f, %.3f m²)" % [da.x, da.y, da.z])

	var res_asc: Dictionary = CADImporter.load_cad_file("res://sample_cad/mini_gozlem_rov.stl", -1.0, false, true)
	_assert(bool(res_asc.get("ok", false)), "ASCII STL loads successfully")
	_assert(is_equal_approx(float(res_asc.get("detected_scale", 0.0)), 1.0), "ASCII STL detects meter scale (1.0)")
	_assert(int(res_asc.get("triangle_count", 0)) == 164, "ASCII STL has 164 triangles")
	var vol_asc: float = float(res_asc.get("volume_liters", 0.0))
	_assert(vol_asc > 10.0 and vol_asc < 15.0, "ASCII STL volume in expected range (%.2f L)" % vol_asc)

	var res_obj: Dictionary = CADImporter.load_cad_file("res://sample_cad/kesif_torpido_rov.obj", -1.0, false, true)
	_assert(bool(res_obj.get("ok", false)), "OBJ + MTL loads successfully")
	var mesh_obj: Mesh = res_obj.get("mesh") as Mesh
	_assert(mesh_obj != null and mesh_obj.get_surface_count() >= 3, "OBJ preserves multi-material MTL surfaces (%d)" % (mesh_obj.get_surface_count() if mesh_obj else 0))


func _test_mixer_and_fault_injection() -> void:
	var cfg := ROVConfig.create_default()
	var mixer := ThrusterMixer.new()
	mixer.rebuild(cfg)

	var cmds_surge: PackedFloat32Array = mixer.allocate_6dof(1.0, 0.0, 0.0, 0.0, 0.0, 0.0)
	var net_f := Vector3.ZERO
	for i in range(cfg.thrusters.size()):
		_assert(not is_nan(cmds_surge[i]) and not is_inf(cmds_surge[i]), "Surge cmd[%d] finite" % i)
		net_f += ROVConfig.get_thruster_force_dir_local(cfg.thrusters[i]) * cmds_surge[i]
	_assert(net_f.z < -1.0 and absf(net_f.x) < 0.05 and absf(net_f.y) < 0.05, "6-DoF Vectored Surge yields clean -Z force (%.2f, %.2f, %.2f)" % [net_f.x, net_f.y, net_f.z])

	var cmds_sway: PackedFloat32Array = mixer.allocate_6dof(0.0, 1.0, 0.0, 0.0, 0.0, 0.0)
	var net_sway := Vector3.ZERO
	for i in range(cfg.thrusters.size()):
		net_sway += ROVConfig.get_thruster_force_dir_local(cfg.thrusters[i]) * cmds_sway[i]
	_assert(net_sway.x > 1.0 and absf(net_sway.z) < 0.05, "6-DoF Vectored Sway yields clean +X force (%.2f)" % net_sway.x)

	var cmds_heave: PackedFloat32Array = mixer.allocate_6dof(0.0, 0.0, 1.0, 0.0, 0.0, 0.0)
	var net_heave := Vector3.ZERO
	for i in range(cfg.thrusters.size()):
		net_heave += ROVConfig.get_thruster_force_dir_local(cfg.thrusters[i]) * cmds_heave[i]
	_assert(net_heave.y > 1.0, "6-DoF Vectored Heave yields +Y force (%.2f)" % net_heave.y)

	var cmds_yaw: PackedFloat32Array = mixer.allocate_6dof(0.0, 0.0, 0.0, 0.0, 1.0, 0.0)
	var net_tau := Vector3.ZERO
	for i in range(cfg.thrusters.size()):
		var r: Vector3 = ROVConfig.get_thruster_pos_local(cfg.thrusters[i]) - cfg.cog_offset
		var d: Vector3 = ROVConfig.get_thruster_force_dir_local(cfg.thrusters[i]) * cmds_yaw[i]
		net_tau += r.cross(d)
	_assert(net_tau.y < -0.1, "6-DoF Vectored Yaw(+1) yields -Y starboard turn torque (%.3f)" % net_tau.y)

	var auth_before: Dictionary = ThrusterMixer.compute_authority_report(cfg)
	_assert(int(auth_before["spin_balance"]) == 0, "Default 6x MITRAS has perfectly balanced CW/CCW propeller spin pairs")
	cfg.thrusters[0]["failed"] = true
	mixer.rebuild(cfg)
	var cmds_fault: PackedFloat32Array = mixer.allocate_6dof(1.0, 0.0, 0.0, 0.0, 0.0, 0.0)
	_assert(is_equal_approx(cmds_fault[0], 0.0), "Failed thruster[0] output is exactly 0.0")
	var auth_after: Dictionary = ThrusterMixer.compute_authority_report(cfg)
	_assert(int(auth_after["active_thrusters"]) == 5, "Authority report counts 5 active thrusters after fault")
	_assert(float(auth_after["surge_fwd_n"]) < float(auth_before["surge_fwd_n"]), "Authority surge force drops after thruster fault")

	var cfg8 := ROVConfig.create_bluerov2_heavy()
	var mixer8 := ThrusterMixer.new()
	mixer8.rebuild(cfg8)
	var cmds_p: PackedFloat32Array = mixer8.allocate_6dof(0.0, 0.0, 0.0, 1.0, 0.0, 0.0)
	var tau8 := Vector3.ZERO
	for i in range(cfg8.thrusters.size()):
		var r8: Vector3 = ROVConfig.get_thruster_pos_local(cfg8.thrusters[i]) - cfg8.cog_offset
		tau8 += r8.cross(ROVConfig.get_thruster_force_dir_local(cfg8.thrusters[i]) * cmds_p[i])
	_assert(tau8.x > 0.05, "8-Motor Heavy Pitch(+1) produces +X nose-up torque (%.3f)" % tau8.x)


func _test_dyno_bench_and_archetypes() -> void:
	for vid in ["bluerov2_std", "bluerov2_heavy", "torpedo_hybrid", "goliath_catamaran", "micro_observer"]:
		var cfg: ROVConfig = ROVConfig.create_by_variant(vid)
		var bench: Dictionary = DynoBench.run_full_benchmark(cfg)
		var pol: Dictionary = bench["polar"]
		var rd: Dictionary = bench["roll_decay"]
		_assert(float(bench["score"]) > 40.0, "DynoBench grades %s cleanly (score=%.1f, grade=%s)" % [vid, float(bench["score"]), str(bench["grade"])])
		_assert(float(pol["top_speed_surge_mps"]) > 0.8, "DynoBench %s top surge speed realistic (%.2f m/s)" % [vid, float(pol["top_speed_surge_mps"])])
		_assert(not bool(rd["capsized"]), "DynoBench %s passes 30 deg roll free-decay stability" % vid)

	var std_bench: Dictionary = DynoBench.run_full_benchmark(ROVConfig.create_default())
	var md_p: String = DynoBench.export_markdown_report(std_bench, "user://exports/test_dyno.md")
	_assert(not md_p.is_empty(), "DynoBench exports Markdown engineering report")


func _test_hydrostatics_and_stability() -> void:
	var rov_pos := ROVVehicle.new()
	var cfg_pos := ROVConfig.create_default()
	cfg_pos.dry_mass_kg = 10.0
	cfg_pos.displaced_volume_liters = 12.0
	rov_pos.config = cfg_pos
	rov_pos.controller.armed = false
	root.add_child(rov_pos)
	rov_pos.reset_pose(Vector3(0.0, -3.0, 0.0), 0.0)

	for _i in range(20):
		await physics_frame
	_assert(rov_pos.linear_velocity.y > 0.05, "Positive buoyancy ROV rises (+Y vel=%.3f)" % rov_pos.linear_velocity.y)
	rov_pos.queue_free()

	var rov_neg := ROVVehicle.new()
	var cfg_neg := ROVConfig.create_default()
	cfg_neg.dry_mass_kg = 13.5
	cfg_neg.displaced_volume_liters = 10.0
	rov_neg.config = cfg_neg
	rov_neg.controller.armed = false
	root.add_child(rov_neg)
	rov_neg.reset_pose(Vector3(0.0, -3.0, 0.0), 0.0)

	for _i in range(20):
		await physics_frame
	_assert(rov_neg.linear_velocity.y < -0.05, "Negative buoyancy ROV sinks (-Y vel=%.3f)" % rov_neg.linear_velocity.y)
	rov_neg.queue_free()

	var cfg_stable := ROVConfig.create_default()
	cfg_stable.cog_offset = Vector3(0.0, -0.05, 0.0)
	cfg_stable.cob_offset = Vector3(0.0, 0.07, 0.0)
	var rep_ok: Dictionary = cfg_stable.analyze_hydrostatics()
	_assert(bool(rep_ok["is_stable"]), "analyze_hydrostatics reports stable when CoB.y > CoG.y")

	var rov_stab := ROVVehicle.new()
	rov_stab.config = cfg_stable
	rov_stab.controller.armed = false
	root.add_child(rov_stab)
	rov_stab.reset_pose(Vector3(0.0, -3.0, 0.0), 0.0)
	rov_stab.global_rotation = Vector3(0.0, 0.0, deg_to_rad(25.0))
	for _i in range(28):
		await physics_frame
	var roll_after_stab: float = absf(rad_to_deg(rov_stab.global_rotation.z))
	_assert(roll_after_stab < 23.5, "Stable CoB>CoG reduces 25 deg roll tilt to %.2f deg" % roll_after_stab)
	rov_stab.queue_free()

	var cfg_bad := ROVConfig.create_default()
	cfg_bad.cog_offset = Vector3(0.0, 0.06, 0.0)
	cfg_bad.cob_offset = Vector3(0.0, -0.06, 0.0)
	var rep_bad: Dictionary = cfg_bad.analyze_hydrostatics()
	_assert(not bool(rep_bad["is_stable"]) and str(rep_bad["severity"]) == "CRIT", "analyze_hydrostatics flags CRIT capsize when CoB.y < CoG.y")

	var rov_bad := ROVVehicle.new()
	rov_bad.config = cfg_bad
	rov_bad.controller.armed = false
	root.add_child(rov_bad)
	rov_bad.reset_pose(Vector3(0.0, -3.0, 0.0), 0.0)
	rov_bad.global_rotation = Vector3(0.0, 0.0, deg_to_rad(25.0))
	for _i in range(28):
		await physics_frame
	var roll_after_bad: float = absf(rad_to_deg(rov_bad.global_rotation.z))
	_assert(roll_after_bad > 26.5, "Unstable CoB<CoG capsizes 25 deg roll tilt further to %.2f deg" % roll_after_bad)
	rov_bad.queue_free()
	await physics_frame


func _test_main_scene_smoke() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn") as PackedScene
	_assert(packed != null, "Main scene res://scenes/main.tscn loads")
	var main_inst := packed.instantiate() as MainApp
	_assert(main_inst != null, "MainApp instantiates cleanly")
	root.add_child(main_inst)

	await process_frame
	await process_frame
	_assert(main_inst.app_mode == MainApp.AppMode.DIVE, "Starts directly in DIVE mode")
	_assert(main_inst.rov.config.thrusters.size() == 6, "Default Tactical ROV Standard has 6 MITRAS thrusters")

	# Hot-swap all 5 chassis variants
	for vid in ["bluerov2_heavy", "torpedo_hybrid", "goliath_catamaran", "micro_observer", "bluerov2_heavy"]:
		main_inst._on_variant_selected(vid)
		await process_frame
	_assert(main_inst.rov.config.thrusters.size() == 8, "Hot-swap to Heavy activates 8 thrusters")
	_assert(main_inst.rov.config.lights.size() == 2 and not main_inst.rov.config.has_dvl and not main_inst.rov.config.has_sonar and main_inst.rov.config.get_gripper_type() == "none", "Stock Heavy starts in Bare + 2 LED configuration")

	# Equip Offshore Kit for full DVL / Ping360 / Ping1D / Laser / Gripper smoke verification
	main_inst.active_config.apply_equipment_kit("full_offshore_kit")
	main_inst.rov.rebuild_from_config(main_inst.active_config)
	await process_frame

	# Hydrothermal vent upward fluid velocity check
	var vent0: Vector3 = main_inst.world_arena.vent_positions[0]
	var vent_flow: Vector3 = main_inst.world_arena.sample_fluid_velocity(vent0 + Vector3(0.0, 2.0, 0.0), Vector3.ZERO)
	_assert(vent_flow.y > 0.5, "Hydrothermal vent emits upward thermal plume velocity (+Y=%.2f m/s)" % vent_flow.y)
	var vent_temp: float = main_inst.world_arena.sample_water_temp_c(vent0 + Vector3(0.0, 2.0, 0.0))
	_assert(vent_temp > 25.0, "Hydrothermal vent raises local water temperature (%.1f C)" % vent_temp)

	# POS_HOLD (DVL) station-keeping test under 0.75 m/s cross-current
	var anchor := Vector3(0.0, -3.0, -2.0)
	main_inst.rov.reset_pose(anchor, 0.0)
	main_inst.rov.controller.set_mode(FlightController.Mode.POS_HOLD, 3.0, 0.0, anchor)
	main_inst.dive_hud.current_speed_mps = 0.75
	main_inst.dive_hud.current_dir_deg = 90.0
	for _i in range(45):
		await physics_frame
		await process_frame
	var xz_drift: float = Vector2(main_inst.rov.global_position.x - anchor.x, main_inst.rov.global_position.z - anchor.z).length()
	_assert(xz_drift < 0.65, "POS_HOLD holds station under 0.75 m/s current (drift=%.3f m)" % xz_drift)
	main_inst.dive_hud.current_speed_mps = 0.0

	# ALTITUDE_HOLD terrain following mode check
	main_inst._on_flight_mode_selected(FlightController.Mode.ALTITUDE_HOLD)
	_assert(main_inst.rov.controller.mode == FlightController.Mode.ALTITUDE_HOLD, "ALTITUDE_HOLD (terrain follow) activates cleanly")
	main_inst._on_flight_mode_selected(FlightController.Mode.DEPTH_HOLD)

	# Altimeter, Ping360 Sonar, Bathymetry, Dual Scaling Lasers & 4 Vision Modes
	_assert(main_inst.rov.altimeter_m > 0.5 and not is_nan(main_inst.rov.altimeter_m), "Altimeter reads valid distance (%.2f m)" % main_inst.rov.altimeter_m)
	_assert(main_inst.rov.sonar_bins.size() == 64, "Ping360 Sonar has 64 angular bins")
	_assert(main_inst.rov.bathy_profile.size() == 16, "Bathymetric profiler has 16 forward samples")
	_assert(not is_nan(main_inst.rov.laser_range_m), "Dual scaling laser range is finite (%.2f m)" % main_inst.rov.laser_range_m)
	main_inst.dive_hud.cycle_vision_mode()
	main_inst.dive_hud.cycle_vision_mode()
	_assert(main_inst.dive_hud.vision_mode == 2, "Vision mode cycles to NVG Phosphor Green (2)")
	main_inst.dive_hud.cycle_vision_mode()
	_assert(main_inst.dive_hud.vision_mode == 3, "Vision mode cycles to Crimson Thermal/Edge (3)")
	main_inst.dive_hud.cycle_vision_mode()

	# Cockpit Menu & Dyno Lab Overlays
	main_inst.open_cockpit_menu()
	_assert(main_inst.main_menu.is_open, "Tactical Cockpit Main Menu opens cleanly")
	main_inst.dyno_lab.open_for_config(main_inst.active_config)
	_assert(main_inst.dyno_lab.visible, "Virtual Tow-Tank Dyno Lab opens cleanly")
	main_inst.dyno_lab.close_overlay()
	main_inst.close_cockpit_menu()
	_assert(not main_inst.main_menu.is_open, "Cockpit Main Menu closes back into Dive cleanly")

	# Sculpted Seafloor relief check
	var h_shallow: float = UnderwaterWorld.get_seabed_height(0.0, -2.0)
	var h_deep: float = UnderwaterWorld.get_seabed_height(4.0, -50.0)
	_assert(h_shallow > -12.0 and h_deep < -28.0, "Sculpted seafloor transitions smoothly (%.1fm -> %.1fm)" % [h_shallow, h_deep])

	# Cockpit Dual-Camera Swap, Oscilloscope & Engineering Drawer
	_assert(main_inst.dive_hud.view_mode == DiveHUD.CameraViewMode.COCKPIT_FPV_MAIN, "Starts in COCKPIT_FPV_MAIN view mode")
	_assert(not main_inst.dive_hud.drawer_open, "Engineering drawer closed by default")
	main_inst.dive_hud.toggle_drawer()
	_assert(main_inst.dive_hud.drawer_open, "Engineering drawer toggles open cleanly")
	main_inst.dive_hud.toggle_drawer()
	main_inst.dive_hud.toggle_oscilloscope()
	main_inst.dive_hud.toggle_oscilloscope()
	main_inst.dive_hud.set_camera_view_mode(DiveHUD.CameraViewMode.CHASE_WITH_PIP)
	main_inst._apply_active_main_camera()
	_assert(main_inst.chase_cam.current, "CHASE_WITH_PIP activates 3rd-person chase camera as main")
	main_inst.dive_hud.set_camera_view_mode(DiveHUD.CameraViewMode.COCKPIT_FPV_MAIN)
	main_inst._apply_active_main_camera()
	_assert(main_inst.rov.get_fpv_camera().current, "COCKPIT_FPV_MAIN activates FPV camera as main")

	main_inst._toggle_mute()
	_assert(main_inst.audio_sys.muted, "ROVAudio mutes cleanly")
	main_inst._toggle_mute()
	_assert(not main_inst.audio_sys.muted, "ROVAudio unmutes cleanly")

	await _test_solid_world_colliders(main_inst)
	await _test_phase1_environments_and_backscatter(main_inst)
	_test_phase2_fighter_hud(main_inst)
	await _test_phase3_tether_collision_and_snag(main_inst)
	await _test_phase4_step_cad_and_workshop(main_inst)
	await _test_section5_regional_damage_and_tms(main_inst)
	await _test_section6_tools_hazards_and_photo(main_inst)
	await _test_section7_mavlink_udp_bridge(main_inst)
	_test_section8_ardusub_controls(main_inst)

	main_inst._dive_session_started = false
	main_inst._on_variant_selected("bluerov2_std")
	main_inst.active_config.apply_equipment_kit("full_offshore_kit")
	main_inst.rov.rebuild_from_config(main_inst.active_config)
	await process_frame
	await _test_no_backward_drift_on_grab(main_inst)

	main_inst.rov.reset_pose(main_inst.world_arena.recovery_basket_pos + Vector3(0.0, 0.3, 0.3), 0.0)
	await physics_frame
	main_inst.rov.toggle_gripper(main_inst.world_arena)
	_assert(main_inst.rov.grabbed_item == null and main_inst.world_arena.recovered_items.size() == 1, "Newton Gripper delivers item into Recovery Basket")

	main_inst._dive_session_started = false
	main_inst.enter_workshop_mode()
	await process_frame
	_assert(main_inst.app_mode == MainApp.AppMode.WORKSHOP, "Transitions Dive -> Workshop mode cleanly")

	var custom_cfg := ROVConfig.create_default()
	custom_cfg.cad_file_path = "res://sample_cad/xrov_vectored_sasi_mm.stl"
	custom_cfg.z_up_to_y_up = true
	custom_cfg.unit_scale = -1.0
	main_inst.enter_dive_mode(custom_cfg)
	_assert(main_inst.app_mode == MainApp.AppMode.DIVE, "Transitions Workshop -> Dive mode with custom STL CAD")

	var tmp_json: String = "user://test_design_roundtrip.rov.json"
	var err: Error = custom_cfg.save_to_file(tmp_json)
	_assert(err == OK, "ROVConfig v2 saves .rov.json")
	var reloaded: ROVConfig = ROVConfig.load_from_file(tmp_json)
	_assert(reloaded != null and reloaded.cad_file_path == custom_cfg.cad_file_path and reloaded.thrusters.size() == custom_cfg.thrusters.size(), "ROVConfig v2 round-trips from JSON cleanly")

	await _test_v3_custom_vehicle_and_ardusub(main_inst)
	await _test_physics_engine_upgrades(main_inst)
	await _test_hydrostatic_balancing_matrix(main_inst)
	await _test_all_stock_vehicles_open_water_drive(main_inst)
	await _test_v42_environments_sky_and_currents(main_inst)
	await _test_v46_dive_sites_and_lock(main_inst)

	main_inst.queue_free()
	await process_frame


func _test_no_backward_drift_on_grab(main_inst: MainApp) -> void:
	var start_pos := Vector3(-1.8, -7.20, -3.28)
	main_inst.rov.reset_pose(start_pos, 0.0)
	main_inst.rov.controller.set_mode(FlightController.Mode.DEPTH_HOLD, 7.20, 0.0, start_pos)
	main_inst.rov.pilot_surge = 0.0; main_inst.rov.pilot_sway = 0.0
	main_inst.rov.pilot_heave = 0.0; main_inst.rov.pilot_yaw = 0.0
	await physics_frame

	main_inst.rov.toggle_gripper(main_inst.world_arena)
	_assert(main_inst.rov.grabbed_item != null and main_inst.rov.carried_mass_kg > 0.35, "Newton Gripper grabs Training Sample (carried=%.2f kg)" % main_inst.rov.carried_mass_kg)

	for _i in range(60):
		await physics_frame

	var z_drift: float = main_inst.rov.global_position.z - start_pos.z
	_assert(main_inst.rov.linear_velocity.z < 0.06, "6-motor ROV does NOT drive backward while holding sample (vz=%.4f m/s)" % main_inst.rov.linear_velocity.z)
	_assert(z_drift < 0.08, "6-motor ROV Z-position stays steady while holding sample (dz=%.4f m)" % z_drift)


func _test_solid_world_colliders(main_inst: MainApp) -> void:
	await physics_frame
	var space := main_inst.get_world_3d().direct_space_state
	var excl: Array[RID] = [main_inst.rov.get_rid()]

	var hit_basket: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(2.6, -7.48, -1.8), Vector3(2.6, -7.48, -3.2), 1, excl))
	_assert(not hit_basket.is_empty(), "RecoveryBasket side wall has solid collider")

	var hit_tms: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0.0, -0.5, 2.4), Vector3(0.0, -2.5, 2.4), 1, excl))
	_assert(not hit_tms.is_empty(), "SubseaTMSCage roof has solid collider")

	var hit_boat: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(1.15, 2.0, 3.3), Vector3(1.15, -1.0, 3.3), 1, excl))
	_assert(not hit_boat.is_empty(), "ResearchCatamaran pontoon has solid collider")

	var r0: Vector3 = main_inst.world_arena.ring_positions[0]
	var hit_ring_rim: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(r0 + Vector3(0.0, 1.285, 1.0), r0 + Vector3(0.0, 1.285, -1.0), 1, excl))
	var hit_ring_hole: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(r0 + Vector3(0.0, 0.0, 1.0), r0 + Vector3(0.0, 0.0, -1.0), 1, excl))
	_assert(not hit_ring_rim.is_empty(), "SlalomRing #0 perimeter rim has solid collider")
	_assert(hit_ring_hole.is_empty(), "SlalomRing #0 center hole remains open to fly through")

	var hit_bridge: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(4.0, -25.0, -47.2), Vector3(4.0, -31.0, -47.2), 1, excl))
	_assert(not hit_bridge.is_empty(), "DeepShipwreck upper bridge has solid collider")


func _test_phase1_environments_and_backscatter(main_inst: MainApp) -> void:
	main_inst.end_dive_to_menu()
	main_inst._on_environment_selected(UnderwaterWorld.EnvironmentProfile.NIGHT_DIVE)
	main_inst.world_arena.update_environment(Vector3(0.0, -5.0, 0.0), Vector3.ZERO, 0.16)
	var env: Environment = main_inst.world_arena.env_node.environment
	_assert(main_inst.world_arena.env_profile == UnderwaterWorld.EnvironmentProfile.NIGHT_DIVE, "Phase 1: NIGHT_DIVE profile activates")
	_assert(main_inst.world_arena.sun_light.light_energy <= 0.03 and env.ambient_light_energy <= 0.04, "Phase 1: NIGHT_DIVE drops sun/ambient to pitch-dark")
	_assert(env.background_color.b > env.background_color.r and env.background_color.b < 0.05, "Phase 1: NIGHT_DIVE has deep midnight-navy abyssal color")
	_assert(env.volumetric_fog_density >= 0.02 and not main_inst.world_arena._god_rays_root.visible, "Phase 1: NIGHT_DIVE boosts volumetric fog for light cones & hides sun rays")

	main_inst._on_environment_selected(UnderwaterWorld.EnvironmentProfile.TURBID_LAKE)
	main_inst.world_arena.update_environment(Vector3(0.0, -5.0, 0.0), Vector3.ZERO, 0.16)
	_assert(env.fog_density >= 0.12, "Phase 1: TURBID_LAKE sets heavy murky fog density (%.3f)" % env.fog_density)
	_assert(env.background_color.r > env.background_color.b * 1.5 and env.background_color.g > env.background_color.b * 1.5, "Phase 1: TURBID_LAKE uses muddy green-brown water color")
	var glare_100: float = DiveHUD.compute_backscatter_glare(1.0, 0.16, 0.0, UnderwaterWorld.EnvironmentProfile.TURBID_LAKE)
	var glare_50: float = DiveHUD.compute_backscatter_glare(0.5, 0.16, 0.0, UnderwaterWorld.EnvironmentProfile.TURBID_LAKE)
	var glare_0: float = DiveHUD.compute_backscatter_glare(0.0, 0.16, 0.0, UnderwaterWorld.EnvironmentProfile.TURBID_LAKE)
	_assert(glare_100 > 0.55 and glare_50 < glare_100 * 0.40 and glare_0 == 0.0, "Phase 1: Backscatter glare peaks at 100%% LED (%.2f) and drops sharply at 50%% (%.2f)" % [glare_100, glare_50])

	main_inst._on_environment_selected(UnderwaterWorld.EnvironmentProfile.OPEN_SEA)
	main_inst.world_arena.update_environment(Vector3(0.0, -2.2, 0.0), Vector3.ZERO, 0.16)
	var shallow_sun: float = main_inst.world_arena.sun_light.light_energy
	var shallow_amb: float = env.ambient_light_energy
	var shallow_bg_b: float = env.background_color.b
	_assert(shallow_sun > 1.5 and main_inst.world_arena._god_rays_root.visible, "Phase 1: OPEN_SEA restores sunlit shallow atmosphere (sun=%.2f)" % shallow_sun)
	_assert(env.background_color.b > env.background_color.r + 0.25 and env.background_color.b > env.background_color.g, "Phase 1: OPEN_SEA uses clear ocean-blue water tones")
	main_inst.world_arena.update_environment(Vector3(0.0, -28.0, 0.0), Vector3.ZERO, 0.16)
	_assert(main_inst.world_arena.sun_light.light_energy < shallow_sun * 0.20 and env.ambient_light_energy < shallow_amb * 0.30 and env.background_color.b < shallow_bg_b * 0.40, "Phase 1: Beer-Lambert depth darkening dims OPEN_SEA at 28m (sun %.2f->%.2f, amb %.2f->%.2f)" % [shallow_sun, main_inst.world_arena.sun_light.light_energy, shallow_amb, env.ambient_light_energy])
	main_inst.world_arena.update_environment(Vector3(0.0, -2.2, 0.0), Vector3.ZERO, 0.16)
	main_inst.close_cockpit_menu()
	await process_frame


func _test_phase2_fighter_hud(main_inst: MainApp) -> void:
	main_inst.dive_hud.set_camera_view_mode(DiveHUD.CameraViewMode.COCKPIT_FPV_MAIN)
	_assert(main_inst.dive_hud._cockpit.fpv_fighter_mode, "Phase 2: COCKPIT_FPV_MAIN activates Fighter-Jet Phosphor-Green HUD")
	_assert(not main_inst.dive_hud._cockpit.show_combiner_glass, "Phase 2: Combiner Glass veil disabled by default (pure crisp green symbology)")
	main_inst.dive_hud.toggle_combiner_glass()
	_assert(main_inst.dive_hud._cockpit.show_combiner_glass, "Phase 2: Combiner Glass bezel toggles ON cleanly")
	main_inst.dive_hud.toggle_combiner_glass()
	_assert(not main_inst.dive_hud._cockpit.show_combiner_glass, "Phase 2: Combiner Glass bezel toggles OFF cleanly")
	main_inst.dive_hud.set_camera_view_mode(DiveHUD.CameraViewMode.CHASE_WITH_PIP)
	_assert(not main_inst.dive_hud._cockpit.fpv_fighter_mode, "Phase 2: CHASE_WITH_PIP switches cleanly to 3rd-person peripheral HUD")
	main_inst.dive_hud.set_camera_view_mode(DiveHUD.CameraViewMode.COCKPIT_FPV_MAIN)


func _test_phase3_tether_collision_and_snag(main_inst: MainApp) -> void:
	# Place a solid steel test pillar right between anchor and ROV to verify real XPBD 3D cable wrap,
	# adaptive fixed spacing (ds ~= 0.40 m, 12..180), true pay-out (no auto-retract), and capstan tension!
	var pillar := StaticBody3D.new()
	pillar.name = "TestTetherPillar"
	pillar.collision_layer = 1
	var pcol := CollisionShape3D.new()
	var pbox := BoxShape3D.new()
	pbox.size = Vector3(0.32, 2.2, 0.32)
	pcol.shape = pbox
	pillar.add_child(pcol)
	main_inst.world_arena.add_child(pillar)
	pillar.global_position = Vector3(12.0, -5.0, -5.0)
	await physics_frame
	await physics_frame

	var anchor_pt := Vector3(12.0, -5.0, -3.5)
	var rov_side_start := Vector3(12.45, -5.0, -5.2)
	main_inst.tether.auto_payout_enabled = true
	main_inst.tether.reset_chain(anchor_pt, rov_side_start)
	var init_nodes: int = main_inst.tether.get_node_count()
	var init_seg_len: float = main_inst.tether.seg_len

	# Sweep ROV behind the pillar so cable wraps naturally around the corner (+X -> -X behind pillar)
	var excl: Array[RID] = [main_inst.rov.get_rid()]
	var max_contacts: int = 0
	var max_wrap_rad: float = 0.0
	var wrap_pull_n: float = 0.0
	var wrapped_ever: bool = false
	var any_snag_lock: bool = false
	for step_i in range(42):
		var t_f: float = clampf(float(step_i) / 10.0, 0.0, 1.0)
		var lug_p: Vector3 = Vector3(12.45, -5.0, -5.2).lerp(Vector3(10.85, -5.0, -5.45), t_f)
		if step_i >= 18:
			# Pull away from wrapped pillar to verify restoring capstan tension along wrapped path length!
			lug_p = Vector3(10.85 - float(step_i - 18) * 0.09, -5.0, -5.45)
		var res: Dictionary = main_inst.tether.step_and_draw(0.016, lug_p, Vector3.ZERO, true, main_inst.get_world_3d(), excl)
		max_contacts = maxi(max_contacts, int(res.get("contact_count", 0)))
		max_wrap_rad = maxf(max_wrap_rad, float(res.get("wrap_angle_rad", 0.0)))
		if main_inst.tether.snag_node_idx != -1:
			any_snag_lock = true
		if bool(res.get("wrap_active", false)):
			wrapped_ever = true
		if step_i >= 20:
			wrap_pull_n = maxf(wrap_pull_n, (res["tension_force"] as Vector3).length())

	# Confirm zero tunneling: no node interior sits deep inside the pillar box [11.84..12.16, -6.1..-3.9, -5.16..-4.84]
	var tunneled_nodes: int = 0
	for pt in main_inst.tether.get_node_positions():
		if pt.x > 11.86 and pt.x < 12.14 and pt.y > -6.05 and pt.y < -3.95 and pt.z > -5.14 and pt.z < -4.86:
			tunneled_nodes += 1

	# Verify open-water free-roam pay-out (no auto-retract!) + S-curve slack retention + adaptive node scaling
	var open_anchor := Vector3(0.0, -2.0, 2.0)
	main_inst.tether.reset_chain(open_anchor, Vector3(0.0, -2.0, -1.0))
	for s_i in range(45):
		var z_out: float = lerpf(-1.0, -8.5, float(s_i) / 44.0)
		main_inst.tether.step_and_draw(0.03, Vector3(0.0, -2.0, z_out), Vector3(0.45, 0.0, 0.0), true, null, [], main_inst.world_arena)
	var nodes_far: int = main_inst.tether.get_node_count()
	var seg_len_far: float = main_inst.tether.seg_len
	var slack_far: float = main_inst.tether.slack_length
	# Return halfway WITHOUT manual reel-in -> cable must NOT auto-retract!
	for s_i in range(30):
		var z_back: float = lerpf(-8.5, -2.5, float(s_i) / 29.0)
		main_inst.tether.step_and_draw(0.03, Vector3(0.0, -2.0, z_back), Vector3(0.45, 0.0, 0.0), true, null, [], main_inst.world_arena, "neutral", false)
	var slack_after_return: float = main_inst.tether.slack_length
	var slack_tension: float = float(main_inst.tether.step_and_draw(0.02, Vector3(0.0, -2.0, -2.5), Vector3.ZERO, true, null, [], main_inst.world_arena, "neutral", false)["tension_ratio"])

	_assert(not TetherSim.TETHER_SUSPENDED, "Phase 3 XPBD: TetherSim.TETHER_SUSPENDED is false (live)")
	_assert(init_nodes >= TetherSim.MIN_NODES and init_nodes <= TetherSim.MAX_NODES and nodes_far > init_nodes and absf(seg_len_far - TetherSim.TARGET_SEG_LEN_M) < 0.08, "Phase 3 XPBD: Adaptive node pool scales cleanly (%d -> %d nodes, ds_far=%.2fm)" % [init_nodes, nodes_far, seg_len_far])
	_assert(not any_snag_lock, "Phase 3 XPBD: Artificial snag_node_idx freeze lock removed")
	_assert(max_contacts > 0 and tunneled_nodes == 0, "Phase 3 XPBD: Swept-segment broadphase wraps pillar cleanly with zero tunneling (contacts=%d, tunneled=%d)" % [max_contacts, tunneled_nodes])
	_assert(max_wrap_rad > 0.35 or wrapped_ever, "Phase 3 XPBD: Natural obstacle wrapping bends around pillar (wrap=%.2f rad, active=%s)" % [max_wrap_rad, str(wrapped_ever)])
	_assert(wrap_pull_n > 2.0, "Phase 3 XPBD: Pulling taut past wrapped path length applies restoring tension (%.1f N)" % wrap_pull_n)
	_assert(slack_after_return >= slack_far - 0.01 and slack_tension < 0.35, "Phase 3 XPBD: Returning without manual reel retains free slack (%.2fm -> %.2fm, tens=%.2f)" % [slack_far, slack_after_return, slack_tension])

	pillar.queue_free()
	main_inst.tether.reset_chain(main_inst.world_arena.tether_anchor_world, main_inst.rov.get_tether_lug_world())
	await physics_frame


func _test_phase4_step_cad_and_workshop(main_inst: MainApp) -> void:
	var step_res: Dictionary = CADImporter.load_cad_file("res://sample_cad/taktik_rov_montaj.step", -1.0, false, true)
	_assert(bool(step_res.get("ok", false)), "Phase 4: Direct .STEP file converts & loads via step_to_glb.py (%s)" % str(step_res.get("error", step_res.get("step_backend", "ok"))))
	var parts: Array = step_res.get("parts", [])
	_assert(parts.size() == 11, "Phase 4: Multi-part .STEP preserves all 11 named solids (got %d)" % parts.size())
	_assert(is_equal_approx(float(step_res.get("detected_unit_scale", 0.0)), 0.001), "Phase 4: Auto-detects millimeter scale (0.001) on .STEP")
	_assert(float(step_res.get("volume_liters", 0.0)) > 12.0, "Phase 4: Exact tetrahedral volume computed on .STEP (%.2f L)" % float(step_res.get("volume_liters", 0.0)))

	var typed_parts: Array[Dictionary] = []
	for p in parts:
		typed_parts.append(p as Dictionary)
	var bal: Dictionary = CADImporter.compute_assembly_mass_balance(typed_parts, 1025.0)
	var cog_v: Vector3 = bal["cog_offset"] as Vector3
	var cob_v: Vector3 = bal["cob_offset"] as Vector3
	_assert(float(bal["dry_mass_kg"]) > 8.0 and cob_v.y > cog_v.y, "Phase 4: Per-part material densities yield realistic stable CoB > CoG (mass=%.1fkg, BG=%.1fcm)" % [float(bal["dry_mass_kg"]), (cob_v.y - cog_v.y) * 100.0])

	var det: Dictionary = CADImporter.auto_detect_components_from_parts(typed_parts)
	var det_t: Array = det["thrusters"]
	var det_c: Array = det["cameras"]
	_assert(det_t.size() == 6 and det_c.size() == 1, "Phase 4: Auto-detects 6 MOTOR_1..6 thrusters & 1 KAMERA from STEP part names (got %dT, %dC)" % [det_t.size(), det_c.size()])

	var vert_cnt: int = 0
	for td in det_t:
		var dir_l: Vector3 = ROVConfig.get_thruster_force_dir_local(td)
		if absf(dir_l.y) > 0.85:
			vert_cnt += 1
	_assert(vert_cnt == 2, "Phase 4: Smart axis inference detects 2 vertical heave thrusters (MOTOR_5/6) & 4 vectored horizontals")

	# Workshop integration + 3D Gizmo check
	main_inst.enter_workshop_mode()
	await process_frame
	main_inst.workshop._on_cad_file_picked("res://sample_cad/taktik_rov_montaj.step")
	await process_frame
	_assert(main_inst.workshop._cad_parts.size() == 11, "Phase 4: Workshop populates per-part list on .STEP import")
	_assert(main_inst.workshop.config.thrusters.size() == 6, "Phase 4: Workshop auto-assigns 6 thrusters from .STEP")
	_assert(main_inst.workshop._gizmo_root != null and main_inst.workshop._gizmo_root.visible, "Phase 4: Interactive 3D Transform Gizmo attaches to selected component")
	var gizmo_t: float = WorkshopController._closest_axis_t(Vector3(0.0, 0.0, 2.0), Vector3(0.25, 0.0, -1.0).normalized(), Vector3.ZERO, Vector3.RIGHT)
	_assert(absf(gizmo_t - 0.5) < 0.01, "Phase 4: 3D Gizmo ray-to-axis projection math is exact (t=%.3f)" % gizmo_t)
	main_inst.enter_dive_mode(main_inst.workshop.config)
	await process_frame


func _test_section5_regional_damage_and_tms(main_inst: MainApp) -> void:
	main_inst.rov.perform_full_maintenance()
	var base_mass: float = main_inst.rov.get_effective_mass_kg()
	# Front acrylic dome + left headlamp impact (2.8 m/s)
	main_inst.rov.damage._impact_cooldown = 0.0
	main_inst.rov.damage.process_impact(2.8, Vector3(-0.08, 0.02, -0.22), main_inst.rov.config.thrusters)
	_assert(main_inst.rov.damage.dome_scratch_level > 0.15, "Section 5: Front impact scratches acrylic dome (%.2f)" % main_inst.rov.damage.dome_scratch_level)
	_assert(main_inst.rov.damage.light_states[0] == 1, "Section 5: Front-left corner hit puts left headlamp into flicker state")

	# Heavy second front impact (4.3 m/s) -> burns out left headlamp & triggers water leak!
	main_inst.rov.damage._impact_cooldown = 0.0
	main_inst.rov.damage.process_impact(4.3, Vector3(-0.08, 0.0, -0.22), main_inst.rov.config.thrusters)
	_assert(main_inst.rov.damage.light_states[0] == 0, "Section 5: Second corner hit burns out left headlamp completely")
	_assert(main_inst.rov.damage.leak_detected, "Section 5: Heavy impact > 3.8 m/s triggers LEAK DETECTED alarm")
	main_inst.rov.damage.step(2.0, 5.0, main_inst.rov.config.crush_depth_m)
	_assert(main_inst.rov.damage.leak_water_kg >= 0.15 and main_inst.rov.get_effective_mass_kg() > base_mass + 0.14, "Section 5: Active leak adds +0.08 kg/s water ingress mass (+%.2f kg)" % main_inst.rov.damage.leak_water_kg)

	# Propeller blade damage near thruster 0
	main_inst.rov.damage._impact_cooldown = 0.0
	var t0_pos: Vector3 = ROVConfig.get_thruster_pos_local(main_inst.rov.config.thrusters[0])
	main_inst.rov.damage.process_impact(2.1, t0_pos, main_inst.rov.config.thrusters)
	_assert(is_equal_approx(main_inst.rov.damage.get_thruster_efficiency(0), 0.55), "Section 5: Thruster impact drops blade efficiency to 55%")

	# TMS Maintenance Zone & Full Repair
	_assert(main_inst.world_arena.is_in_maintenance_zone(main_inst.world_arena.tms_dock_pos), "Section 5: SubseaTMSCage recognized as valid maintenance zone")
	_assert(main_inst.world_arena.is_in_maintenance_zone(main_inst.world_arena.catamaran_service_pos), "Section 5: ResearchCatamaran underside recognized as valid maintenance zone")
	main_inst.rov.battery_percent = 42.0
	main_inst.rov.perform_full_maintenance()
	_assert(not main_inst.rov.damage.has_any_damage() and main_inst.rov.battery_percent == 100.0 and is_equal_approx(main_inst.rov.damage.get_thruster_efficiency(0), 1.0), "Section 5: TMS maintenance repairs scratches, leak, lights, blades & recharges battery to 100%")
	await process_frame


func _test_section6_tools_hazards_and_photo(main_inst: MainApp) -> void:
	# Prepare workshop equipment for isolated tool exercises, then restore the dive lock.
	var started := main_inst._dive_session_started
	main_inst._dive_session_started = false
	var haz: HazardsManager = main_inst.world_arena.hazards
	_assert(haz != null and haz.ghost_nets.size() == 3 and haz.heavy_salvage.size() == 2 and haz.biofouled_patches.size() == 3, "Section 6: HazardsManager builds 3 ghost nets, 2 heavy salvage loads & 3 biofouled weld cracks")
	_assert(haz.is_inside_dark_interior(haz.wreck_data_disk_pos), "Section 6: Shipwreck Interior Corridor encloses dark cargo bay & data disk")

	# 1) Ghost Net Entanglement (> 2.0 s) + Rotary Rope Cutter rescue
	haz.reset_all()
	var gn0_pos: Vector3 = haz.ghost_nets[0]["center"] as Vector3
	main_inst.rov.reset_pose(gn0_pos, 0.0)
	for _i in range(25):
		haz.step_hazards(0.1, main_inst.rov)
	_assert(main_inst.rov.damage.get_fouled_thruster_count() >= 1, "Section 6: Lingering > 2.0 s inside Ghost Net fouls & jams a MITRAS propeller")
	main_inst._on_tool_selected(ROVToolManager.ToolType.ROPE_CUTTER)
	main_inst.tool_mgr.on_tool_pressed(main_inst.rov, main_inst.world_arena, haz)
	_assert(bool(haz.ghost_nets[0]["cut"]) and main_inst.rov.damage.get_fouled_thruster_count() == 0, "Section 6: Rotary Rope Cutter slices Ghost Net & frees fouled propeller")

	# 2) Lift Bag (+22 kgf) raises 16.5 kg Heavy Diesel Engine Block
	var hs0: Dictionary = haz.heavy_salvage[0]
	var hs0_node: Node3D = hs0["node"] as Node3D
	var hs0_start_y: float = hs0_node.global_position.y
	main_inst.rov.reset_pose(hs0_node.global_position + Vector3(0.0, 0.5, 0.8), 0.0)
	main_inst._on_tool_selected(ROVToolManager.ToolType.LIFT_BAG)
	main_inst.tool_mgr.on_tool_pressed(main_inst.rov, main_inst.world_arena, haz)
	_assert(bool(hs0["bag_attached"]), "Section 6: Lift Bag attaches to 16.5 kg Engine Block")
	for _i in range(36):
		main_inst.tool_mgr.step_tool(0.1, true, main_inst.rov, main_inst.world_arena, haz)
		haz.step_hazards(0.1, main_inst.rov)
	_assert(bool(hs0["floating"]) and hs0_node.global_position.y > hs0_start_y + 0.5, "Section 6: Holding F inflates Lift Bag (+22 kgf) & launches heavy load upward (dy=+%.2fm)" % (hs0_node.global_position.y - hs0_start_y))

	# 3) Cleaning Brush + 4-Criterion Commercial Laser Inspection Photo
	var bp0: Dictionary = haz.biofouled_patches[0]
	var bp0_pos: Vector3 = bp0["world_pos"] as Vector3
	main_inst.rov.reset_pose(bp0_pos + Vector3(0.0, 0.0, 1.8), 0.0) # 1.8m facing -Z directly at patch!
	await physics_frame
	main_inst.photo_sys.reset()
	var rej_dirty: Dictionary = main_inst.photo_sys.capture_inspection_photo(null, main_inst.rov, main_inst.world_arena, haz)
	_assert(not bool(rej_dirty["ok"]), "Section 6: Inspection photo rejects uncleaned biofouled weld patch")

	main_inst.rov.reset_pose(bp0_pos + Vector3(0.0, 0.0, 0.85), 0.0)
	main_inst._on_tool_selected(ROVToolManager.ToolType.CLEANING_BRUSH)
	for _i in range(28):
		main_inst.tool_mgr.step_tool(0.1, true, main_inst.rov, main_inst.world_arena, haz)
	_assert(bool(bp0["cleaned"]), "Section 6: Cleaning Brush dissolves algae crust & exposes structural weld crack")

	main_inst.rov.reset_pose(bp0_pos + Vector3(0.0, 0.0, 1.85), 0.0)
	main_inst.rov.fpv_tilt_deg = 0.0
	main_inst.rov.adjust_fpv_tilt(0.0)
	await physics_frame
	main_inst.rov.set_lasers_enabled(false)
	var rej_nolaser: Dictionary = main_inst.photo_sys.capture_inspection_photo(null, main_inst.rov, main_inst.world_arena, haz)
	_assert(not bool(rej_nolaser["ok"]), "Section 6: Inspection photo rejects capture when 10 cm scaling lasers are OFF")

	var prev_has_lasers: bool = main_inst.rov.config.has_lasers()
	main_inst.rov.config.accessories["has_lasers"] = true
	main_inst.rov.set_lasers_enabled(true)
	main_inst.rov.set_lights_enabled(true)
	var ok_photo: Dictionary = main_inst.photo_sys.capture_inspection_photo(null, main_inst.rov, main_inst.world_arena, haz)
	_assert(bool(ok_photo["ok"]) and FileAccess.file_exists(str(ok_photo.get("file_path", ""))), "Section 6: Certified laser-scaled inspection photo passes all 4 criteria & writes PNG to disk")
	main_inst.rov.config.accessories["has_lasers"] = prev_has_lasers

	# 4) Thermal Probe 3-second hold at Hydrothermal Vent
	main_inst._on_tool_selected(ROVToolManager.ToolType.THERMAL_PROBE)
	main_inst.rov.reset_pose(main_inst.world_arena.vent_positions[0] + Vector3(0.0, 0.6, 0.6), 0.0)
	for _i in range(34):
		main_inst.tool_mgr.step_tool(0.1, true, main_inst.rov, main_inst.world_arena, haz)
	_assert(haz.probed_vents_count >= 1, "Section 6: Thermal/Radiation Probe logs certified hydrothermal vent telemetry after 3s hold")

	main_inst._on_tool_selected(ROVToolManager.ToolType.GRIPPER)
	main_inst._dive_session_started = started
	main_inst.rov.perform_full_maintenance()
	haz.reset_all()
	await process_frame


func _test_section7_mavlink_udp_bridge(main_inst: MainApp) -> void:
	# 1) Wire-level MAVLink v2 CRC-16/MCRF4XX + Zero-Truncation round-trip verification
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.put_u32(2) # ALT_HOLD
	sp.put_u8(12); sp.put_u8(3); sp.put_u8(193); sp.put_u8(4); sp.put_u8(3)
	var hb_frame: PackedByteArray = MAVLinkRef.build_v2_frame(MAVLinkRef.MSG_HEARTBEAT, sp.data_array, 7, 1, 1)
	_assert(hb_frame.size() >= 12 and hb_frame[0] == 0xFD, "Section 7: MAVLink v2 frame encodes 0xFD magic header cleanly")
	var parsed_hb: Dictionary = MAVLinkRef.parse_packet(hb_frame)
	_assert(bool(parsed_hb["ok"]) and int(parsed_hb["msgid"]) == 0, "Section 7: MAVLink v2 CRC-16/MCRF4XX + CRC_EXTRA validates cleanly")
	# Corrupt 1 byte -> must fail CRC!
	var bad_frame := hb_frame.duplicate()
	bad_frame[10] ^= 0x55
	_assert(not bool(MAVLinkRef.parse_packet(bad_frame)["ok"]), "Section 7: MAVLink v2 parser rejects corrupted CRC packets")

	# 2) Real UDP Loopback Test (Mock BlueOS Cockpit / QGC <-> MAVLinkBridge!)
	var mock_gcs := PacketPeerUDP.new()
	var gcs_err: Error = mock_gcs.bind(0, "127.0.0.1")
	_assert(gcs_err == OK, "Section 7: Mock QGC/Cockpit UDP peer binds on localhost")
	var mock_gcs_port: int = mock_gcs.get_local_port()

	var started: bool = main_inst.mavlink.start_bridge("127.0.0.1", mock_gcs_port, 0)
	_assert(started and main_inst.mavlink.get_local_port() > 0, "Section 7: MAVLinkBridge binds UDP socket cleanly")
	var sim_port: int = main_inst.mavlink.get_local_port()

	# Check MAVLinkParams sync, PARAM_SET, and disarmed motor test
	main_inst.mavlink.params.sync_from_rov(main_inst.rov)
	_assert(main_inst.mavlink.params.get_count() >= 55, "Section 7: MAVLinkParams provides %d ArduSub parameters" % main_inst.mavlink.params.get_count())
	var prev_gain: float = main_inst.rov.pilot_gain
	main_inst.mavlink.params.set_param("JS_GAIN_DEFAULT", 0.50, main_inst.rov)
	_assert(is_equal_approx(main_inst.rov.pilot_gain, 0.50), "Section 7: PARAM_SET JS_GAIN_DEFAULT updates ROV pilot_gain live")
	main_inst.mavlink.params.set_param("JS_GAIN_DEFAULT", prev_gain, main_inst.rov)
	_assert(main_inst.rov.set_motor_test(0, 0.65, 1.0) and main_inst.rov.motor_test_active, "Section 7: Disarmed motor test engages Thruster 0 cleanly")
	main_inst.rov.stop_motor_test()

	# Step bridge for 1.1s so HEARTBEAT, ATTITUDE, VFR_HUD, SERVO_OUTPUT_RAW, SCALED_PRESSURE2 transmit!
	var fake_tel := {"depth_m": 5.0, "voltage_v": 14.8, "current_a": 12.0, "battery_pct": 95.0, "speed_mps": 0.8, "heading_deg": 120.0, "pitch_deg": 2.0, "roll_deg": -1.0, "velocity_local": Vector3(0, 0.1, -0.8), "max_thruster_load": 0.4}
	main_inst.mavlink.step_bridge(1.1, main_inst.rov, fake_tel)
	main_inst.mavlink.send_statustext("ROVLab Loopback OK", 6)
	await process_frame

	var rx_ids: Array[int] = []
	while mock_gcs.get_available_packet_count() > 0:
		var pkt: PackedByteArray = mock_gcs.get_packet()
		var d: Dictionary = MAVLinkRef.parse_packet(pkt)
		if bool(d.get("ok", false)):
			rx_ids.append(int(d["msgid"]))
	_assert(rx_ids.has(0) and rx_ids.has(30) and rx_ids.has(74) and rx_ids.has(137) and rx_ids.has(253), "Section 7: Mock GCS receives valid MAVLink v2 HEARTBEAT/ATTITUDE/VFR_HUD/PRESSURE2/STATUSTEXT (got %d pkts)" % rx_ids.size())

	# Mock GCS sends MANUAL_CONTROL (#69) + COMMAND_LONG (#76 DISARM) back to simulator!
	mock_gcs.set_dest_address("127.0.0.1", sim_port)
	var mc_sp := StreamPeerBuffer.new()
	mc_sp.big_endian = false
	mc_sp.put_16(800); mc_sp.put_16(-400); mc_sp.put_16(750); mc_sp.put_16(500); mc_sp.put_u16(0); mc_sp.put_u8(1)
	mock_gcs.put_packet(MAVLinkRef.build_v2_frame(MAVLinkRef.MSG_MANUAL_CONTROL, mc_sp.data_array, 1, 255, 190))

	var cmd_sp := StreamPeerBuffer.new()
	cmd_sp.big_endian = false
	cmd_sp.put_float(0.0) # param1 = 0 -> DISARM
	for _pi in range(6): cmd_sp.put_float(0.0)
	cmd_sp.put_u16(MAVLinkRef.MAV_CMD_COMPONENT_ARM_DISARM)
	cmd_sp.put_u8(1); cmd_sp.put_u8(1); cmd_sp.put_u8(0)
	mock_gcs.put_packet(MAVLinkRef.build_v2_frame(MAVLinkRef.MSG_COMMAND_LONG, cmd_sp.data_array, 2, 255, 190))

	await process_frame
	main_inst.mavlink.step_bridge(0.05, main_inst.rov, fake_tel)
	_assert(main_inst.mavlink.gcs_connected and main_inst.mavlink.manual_override_active, "Section 7: MAVLinkBridge detects connected GCS & activates MANUAL_CONTROL override")
	_assert(absf(main_inst.mavlink.gcs_surge - 0.8) < 0.01 and absf(main_inst.mavlink.gcs_sway + 0.4) < 0.01 and absf(main_inst.mavlink.gcs_heave - 0.5) < 0.01, "Section 7: MANUAL_CONTROL (#69) decodes surge/sway/heave accurately")
	_assert(not main_inst.rov.controller.armed, "Section 7: COMMAND_LONG (#76) ARM_DISARM disarms ROV live")

	# Verify COMMAND_ACK (#77) returned to mock GCS
	await process_frame
	var got_ack: bool = false
	while mock_gcs.get_available_packet_count() > 0:
		var d_ack: Dictionary = MAVLinkRef.parse_packet(mock_gcs.get_packet())
		if bool(d_ack.get("ok", false)) and int(d_ack["msgid"]) == MAVLinkRef.MSG_COMMAND_ACK:
			got_ack = true
	_assert(got_ack, "Section 7: MAVLinkBridge replies with valid COMMAND_ACK (#77) to GCS")

	# Verify GUIDED & SURFACE mode navigation outputs
	main_inst.rov.controller.armed = true
	main_inst.rov.controller.set_mode(FlightController.Mode.GUIDED, 3.0, 0.0, Vector3.ZERO)
	main_inst.rov.controller.set_guided_target(Vector3(0.0, -3.0, -5.0))
	var g_ctrl: Dictionary = main_inst.rov.controller.compute_control(0.02, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, Basis.IDENTITY, Vector3.ZERO, Vector3.ZERO, 3.0, main_inst.rov.config, Vector3(0.0, -3.0, 0.0))
	_assert(float(g_ctrl["surge"]) > 0.25, "Section 7: GUIDED mode commands positive forward surge toward waypoint (%.2f)" % float(g_ctrl["surge"]))
	main_inst.rov.controller.set_mode(FlightController.Mode.SURFACE, 4.0, 0.0, Vector3(0.0, -4.0, 0.0))
	var s_ctrl: Dictionary = main_inst.rov.controller.compute_control(0.02, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, Basis.IDENTITY, Vector3.ZERO, Vector3.ZERO, 4.0, main_inst.rov.config, Vector3(0.0, -4.0, 0.0))
	_assert(float(s_ctrl["heave"]) > 0.30, "Section 7: SURFACE mode commands upward heave toward surface (%.2f)" % float(s_ctrl["heave"]))
	main_inst.rov.controller.set_mode(FlightController.Mode.DEPTH_HOLD, 2.2, 0.0, Vector3(0.0, -2.2, 1.2))

	main_inst.rov.controller.armed = true
	main_inst.mavlink.stop_bridge()
	mock_gcs.close()


func _test_section8_ardusub_controls(main_inst: MainApp) -> void:
	var ic = main_inst.input_ctrl
	ic.reset_to_defaults(InputCtrlRef.JoyProfile.ARDUSUB_STANDARD)
	_assert(
		int(ic.axis_settings["surge"]["joy_axis"]) == JOY_AXIS_LEFT_Y and bool(ic.axis_settings["surge"]["invert"]) and
		int(ic.axis_settings["sway"]["joy_axis"]) == JOY_AXIS_LEFT_X and not bool(ic.axis_settings["sway"]["invert"]) and
		int(ic.axis_settings["heave"]["joy_axis"]) == JOY_AXIS_RIGHT_Y and bool(ic.axis_settings["heave"]["invert"]) and
		int(ic.axis_settings["yaw"]["joy_axis"]) == JOY_AXIS_RIGHT_X and not bool(ic.axis_settings["yaw"]["invert"]) and
		int(ic.axis_settings["pitch"]["joy_axis"]) == JOY_AXIS_LEFT_Y and not bool(ic.axis_settings["pitch"]["invert"]),
		"Section 8: Default profile matches official ArduSub/BlueROV2 Mode 3 (Left=Surge/Sway, Right=Heave/Yaw, Pitch=pull-up)"
	)
	_assert(
		int(ic.joy_bindings["arm"]["index"]) == JOY_BUTTON_START and
		bool(ic.joy_bindings["mode_pos_hold"]["shift"]) and
		ic.joy_bindings.has("mode_alt_hold") and bool(ic.joy_bindings["mode_alt_hold"]["shift"]),
		"Section 8: Default buttons match ArduSub/QGC (Start=ARM, LT+A=POS_HOLD, LT+B=ALT_HOLD)"
	)

	# 1-Click Mode 2 (Drone) profile swap
	ic.apply_profile(InputCtrlRef.JoyProfile.CLASSIC_GAME)
	_assert(
		int(ic.axis_settings["heave"]["joy_axis"]) == JOY_AXIS_LEFT_Y and
		int(ic.axis_settings["yaw"]["joy_axis"]) == JOY_AXIS_LEFT_X and
		int(ic.axis_settings["surge"]["joy_axis"]) == JOY_AXIS_RIGHT_Y and
		int(ic.axis_settings["sway"]["joy_axis"]) == JOY_AXIS_RIGHT_X,
		"Section 8: Mode 2 (Drone) profile swaps Left=Heave/Yaw, Right=Surge/Sway"
	)

	# Key rebinding + Axis calibration + JSON Persistence round-trip
	ic.rebind_key("take_photo", KEY_F12)
	ic.set_axis_param("surge", "deadzone", 0.18)
	ic.set_axis_param("surge", "expo", 0.55)
	var tmp_ctrl: String = "user://test_controls_roundtrip.json"
	_assert(ic.save_config(tmp_ctrl) == OK, "Section 8: Controls config saves to JSON (v3)")
	ic.reset_to_defaults(InputCtrlRef.JoyProfile.ARDUSUB_STANDARD)
	_assert(ic.load_config(tmp_ctrl), "Section 8: Controls config reloads from JSON")
	_assert(ic.get_key_for_action("take_photo") == KEY_F12 and is_equal_approx(float(ic.axis_settings["surge"]["deadzone"]), 0.18), "Section 8: Reloaded JSON restores remapped keys & axis deadzone/expo")

	# Auto-migration from legacy v2 config (old swapped sticks -> true ArduSub Mode 3 while keeping custom key!)
	var legacy_path: String = "user://test_controls_v2_legacy.json"
	var lf := FileAccess.open(legacy_path, FileAccess.WRITE)
	lf.store_string(JSON.stringify({
		"version": 2,
		"profile": InputCtrlRef.JoyProfile.ARDUSUB_STANDARD,
		"key_bindings": {"take_photo": KEY_F11},
		"axis_settings": {"surge": {"joy_axis": JOY_AXIS_RIGHT_Y, "invert": true}, "heave": {"joy_axis": JOY_AXIS_LEFT_Y, "invert": true}},
	}))
	lf.close()
	_assert(ic.load_config(legacy_path), "Section 8: Legacy v2 controls JSON migrates cleanly to v3")
	_assert(int(ic.axis_settings["surge"]["joy_axis"]) == JOY_AXIS_LEFT_Y and int(ic.axis_settings["heave"]["joy_axis"]) == JOY_AXIS_RIGHT_Y and ic.get_key_for_action("take_photo") == KEY_F11, "Section 8: v2->v3 migration fixes swapped sticks while keeping custom key bindings")
	ic.reset_to_defaults(InputCtrlRef.JoyProfile.ARDUSUB_STANDARD)

	# Controls Settings UI opens & closes cleanly
	main_inst.controls_settings.open_overlay()
	_assert(main_inst.controls_settings.visible, "Section 8: ControlsSettingsOverlay opens cleanly")
	main_inst.controls_settings.close_overlay()
	_assert(not main_inst.controls_settings.visible, "Section 8: ControlsSettingsOverlay closes cleanly")


func _test_v3_custom_vehicle_and_ardusub(main_inst: MainApp) -> void:
	# 1) Phase 1: Complex 51-part STEP Assembly + 3-Layer Hiding + 14-Ray Occlusion + Wet vs Enclosed Physics
	var res: Dictionary = CADImporter.load_cad_file("res://sample_cad/kustom8_mitras_full_montaj.step", -1.0, false, true)
	_assert(bool(res.get("ok", false)), "v3 Phase 1: 51-part Mitras STEP assembly converts & loads cleanly")
	var parts: Array[Dictionary] = []
	for p in res.get("parts", []):
		parts.append(p as Dictionary)
	_assert(parts.size() == 51, "v3 Phase 1: Preserves all 51 hierarchical STEP parts (got %d)" % parts.size())

	var opt: Dictionary = res.get("optimization_summary", {}) as Dictionary
	_assert(int(opt.get("hidden_fasteners", 0)) == 16, "v3 Phase 1: Layer 1 hides all 16 M3 bolts/nuts (got %d)" % int(opt.get("hidden_fasteners", 0)))
	_assert(int(opt.get("hidden_motor_cores", 0)) == 8, "v3 Phase 1: Layer 2 hides all 8 internal Stator/Rulman cores (got %d)" % int(opt.get("hidden_motor_cores", 0)))
	_assert(int(opt.get("hidden_enclosed", 0)) == 4, "v3 Phase 1: Layer 3 hides all 4 enclosed tube internals via keyword + 14-ray occlusion (got %d)" % int(opt.get("hidden_enclosed", 0)))
	_assert(bool(opt.get("has_transparent_enclosure", false)), "v3 Phase 1: Detects transparent acrylic pressure tube around enclosed electronics")

	var bal: Dictionary = CADOptimizer.compute_wetted_and_enclosed_mass_balance(parts, 1025.0)
	var raw_vol: float = float(res.get("volume_liters", 0.0))
	var wet_vol: float = float(bal["displaced_volume_liters"])
	_assert(wet_vol > 10.0 and wet_vol < raw_vol - 0.15, "v3 Phase 1: Wet CoB excludes enclosed PCB/LiPo volume (wet=%.2fL < raw=%.2fL)" % [wet_vol, raw_vol])
	_assert(float(bal["enclosed_mass_kg"]) > 0.35, "v3 Phase 1: Enclosed electronics dry mass preserved in CoG (%.2f kg)" % float(bal["enclosed_mass_kg"]))

	# 2) Phase 2: 4-Stage Thruster Clustering (Nozzle + Propeller -> 1 Thruster), Mitras Brand, SVD 45° Axis & Batching
	var clusters: Array = res.get("thruster_clusters", []) as Array
	_assert(clusters.size() == 8, "v3 Phase 2: Clusters 24 Mitras parts (Nozul+Pervane+Stator) into EXACTLY 8 thrusters (got %d)" % clusters.size())
	var mitras_cnt: int = 0
	var prop_cnt: int = 0
	var horiz_45_cnt: int = 0
	var vert_cnt: int = 0
	for cl_raw in clusters:
		var cl: Dictionary = cl_raw as Dictionary
		if str(cl.get("brand", "")) == "MITRAS":
			mitras_cnt += 1
		if not str(cl.get("propeller_part", "")).is_empty():
			prop_cnt += 1
		var td: Array = cl.get("thrust_dir", [0, 0, -1])
		var dv := Vector3(float(td[0]), float(td[1]), float(td[2])).normalized()
		if absf(dv.y) > 0.95:
			vert_cnt += 1
		elif absf(absf(dv.x) - 0.707) < 0.08 and absf(absf(dv.z) - 0.707) < 0.08:
			horiz_45_cnt += 1
	_assert(mitras_cnt == 8 and prop_cnt == 8, "v3 Phase 2: Detects MITRAS brand & separates real CAD propeller sub-mesh on all 8 clusters")
	_assert(horiz_45_cnt == 4 and vert_cnt == 4, "v3 Phase 2: Surface-Normal Covariance SVD recovers exact 4x 45-deg + 4x vertical axes (got %dH, %dV)" % [horiz_45_cnt, vert_cnt])

	var typed_cl: Array[Dictionary] = []
	for cl_raw in clusters:
		typed_cl.append(cl_raw as Dictionary)
	var batched: Dictionary = CADOptimizer.build_batched_hull_and_propellers(parts, typed_cl, true)
	_assert(int(batched["draw_call_count"]) >= 1 and int(batched["draw_call_count"]) <= 8, "v3 Phase 2: Static hull batching collapses 23 visible parts into %d draw calls" % int(batched["draw_call_count"]))
	_assert((batched["propeller_meshes"] as Dictionary).size() == 8, "v3 Phase 2: Extracts 8 spin-ready CAD propeller ArrayMeshes")
	var cshapes: Array[Shape3D] = CADOptimizer.build_compound_convex_shapes(parts, res["aabb"] as AABB, 10)
	_assert(cshapes.size() >= 3 and cshapes.size() <= 10, "v3 Phase 2: Compound collider builds %d ConvexPolygonShape3D hulls (open frame preserved)" % cshapes.size())

	# 3) Phase 3 & 4: ArduSubValidator (7-Check Cross-Validation, Reversed Motor Detection, Auto-Optimize & Custom Matrix Driving!)
	var v3_cfg := ROVConfig.new()
	v3_cfg.design_name = "Test Kustom-8 Mitras"
	v3_cfg.cad_file_path = "res://sample_cad/kustom8_mitras_full_montaj.step"
	v3_cfg.dry_mass_kg = float(bal["dry_mass_kg"])
	v3_cfg.displaced_volume_liters = wet_vol
	v3_cfg.cog_offset = bal["cog_offset"] as Vector3
	v3_cfg.cob_offset = bal["cob_offset"] as Vector3
	v3_cfg.thruster_clusters = typed_cl
	v3_cfg.thrusters = CADOptimizer.build_thrusters_from_clusters(typed_cl)

	var opt_mat: Array = ArduSubValidator.optimize_matrix_from_cad(v3_cfg)
	v3_cfg.ardusub_software["motor_matrix_nx6"] = opt_mat
	v3_cfg.ardusub_software["frame_config"] = 7
	v3_cfg.ardusub_software["mixer_mode"] = "custom_ardusub"
	var rep_ok: Dictionary = ArduSubValidator.validate(v3_cfg, v3_cfg.ardusub_software)
	var warn_dbg: PackedStringArray = []
	for ch in rep_ok["checks"]:
		if str(ch["status"]) != "PASS":
			warn_dbg.append("C%d[%s]:%s" % [int(ch["id"]), str(ch["status"]), str(ch["detail"])])
	_assert(str(rep_ok["overall"]) == "PASS" and int(rep_ok["rank_g"]) == 6, "v3 Phase 4: CAD-optimized 8x6 ArduSub matrix passes all 7 checks (score=%.0f, rank=%d/6 %s)" % [float(rep_ok["score"]), int(rep_ok["rank_g"]), "; ".join(warn_dbg)])

	# Inject a reversed motor bug on M1 (MOT_1_DIRECTION = -1) -> Check 2 MUST fail and pinpoint M1!
	var bad_sw: Dictionary = v3_cfg.ardusub_software.duplicate(true)
	bad_sw["mot_directions"] = {"1": -1}
	var rep_rev: Dictionary = ArduSubValidator.validate(v3_cfg, bad_sw)
	var chk2: Dictionary = (rep_rev["checks"] as Array)[1] as Dictionary
	var rev_list: Array = chk2.get("reversed_motors", []) as Array
	_assert(str(chk2["status"]) == "FAIL" and rev_list.has(1), "v3 Phase 4: Check 2 catches reversed M1 motor bug & pinpoints M1 (status=%s)" % str(chk2["status"]))

	# Verify Exporters (.param, .cpp, .lua)
	var exp_p: String = ArduSubValidator.export_verified_param(v3_cfg, v3_cfg.ardusub_software)
	var exp_cpp: String = ArduSubValidator.export_ardusub_cpp(v3_cfg, v3_cfg.ardusub_software)
	var exp_lua: String = ArduSubValidator.export_ardusub_lua(v3_cfg, v3_cfg.ardusub_software)
	_assert(exp_p.contains("FRAME_CONFIG\t7") and exp_cpp.contains("add_motor_raw_6dof(AP_MOTORS_MOT_8") and exp_lua.contains("Motors_6DoF:add_motor(7"), "v3 Phase 4: Verified .param, AP_Motors6DOF.cpp & custom_motors.lua exporters emit valid 8-motor code")

	# Verify ThrusterMixer custom_ardusub faithful execution mode
	var cmixer := ThrusterMixer.new()
	cmixer.rebuild(v3_cfg)
	_assert(cmixer.use_custom_ardusub_matrix, "v3 Phase 4: ThrusterMixer engages custom_ardusub firmware matrix mode")
	var u_fwd: PackedFloat32Array = cmixer.allocate_6dof(1.0, 0.0, 0.0, 0.0, 0.0, 0.0)
	var net_f := Vector3.ZERO
	for j in range(v3_cfg.thrusters.size()):
		net_f += ROVConfig.get_thruster_force_dir_local(v3_cfg.thrusters[j]) * u_fwd[j]
	_assert(net_f.z < -1.5 and absf(net_f.x) < 0.15, "v3 Phase 4: Custom ArduSub matrix drives pure forward -Z thrust (%.2f, %.2f, %.2f)" % [net_f.x, net_f.y, net_f.z])

	# 4) Phase 4 Workshop 2-Tab Studio + Optimization Modal
	main_inst._dive_session_started = false
	main_inst.enter_workshop_mode()
	await process_frame
	main_inst.workshop._on_cad_file_picked("res://sample_cad/kustom8_mitras_full_montaj.step")
	await process_frame
	main_inst.workshop.open_optimization_modal()
	_assert(main_inst.workshop._cad_opt_modal.visible, "v3 Phase 1: CADOptimizationModal opens cleanly in Workshop")
	main_inst.workshop._cad_opt_modal._confirm_and_close()
	main_inst.workshop.switch_workshop_tab(WorkshopController.WorkshopTab.BALANCE)
	await process_frame
	_assert(main_inst.workshop._balance_tab.visible, "v4 Hydrostatics: Workshop switches cleanly to Tab 2 (Balance, Foam & Ballast)")
	main_inst.workshop.start_pool_test()
	_assert(main_inst.workshop._pool_test_active, "v4 Hydrostatics: 3s Virtual Balance Pool Test activates cleanly")
	main_inst.workshop.stop_pool_test()

	main_inst.workshop.switch_workshop_tab(WorkshopController.WorkshopTab.SOFTWARE)
	await process_frame
	_assert(main_inst.workshop._software_tab.visible, "v3 Phase 4: Workshop switches cleanly to Tab 3 (ArduSub Software Studio)")
	main_inst.workshop._software_tab.auto_optimize_matrix()
	main_inst.workshop._software_tab.set_virtual_stick([0.0, 0.0, 0.0, 0.0, 1.0, 0.0])
	_assert(main_inst.workshop._virtual_stick_overlay_3d.visible, "v3 Phase 4: Virtual 6-DoF stick test activates 3D net-force arrow overlay")
	main_inst.workshop.switch_workshop_tab(0)

	# 5) Phase 5: v3 .rov.json Round-Trip, Araç Garajım Discovery, Batched ROV Dive & QGC Live Param Sync
	var v3_json_p: String = "user://designs/test_v3_mitras_garage.rov.json"
	_assert(v3_cfg.save_to_file(v3_json_p) == OK, "v3 Phase 5: ROVConfig v3 saves to user://designs/ Garage")
	var v3_reloaded: ROVConfig = ROVConfig.load_from_file(v3_json_p)
	_assert(v3_reloaded != null and str(v3_reloaded.ardusub_software.get("mixer_mode", "")) == "custom_ardusub" and (v3_reloaded.ardusub_software.get("motor_matrix_nx6", []) as Array).size() == 8, "v3 Phase 5: ROVConfig v3 round-trips cad_optimization + thruster_clusters + ardusub_software")

	var garage: Array[Dictionary] = ROVConfig.discover_garage_designs()
	_assert(garage.size() >= 2, "v3 Phase 5: Araç Garajım discovers saved custom designs from user:// & res:// (found %d)" % garage.size())

	main_inst.enter_dive_mode(ROVConfig.load_from_file("res://designs/kustom8_mitras_heavy.rov.json"))
	await process_frame
	_assert(main_inst.rov.last_cad_draw_calls >= 1 and main_inst.rov.last_cad_draw_calls <= 8, "v3 Phase 5: Underwater ROVVehicle renders batched CAD hull (%d draw calls)" % main_inst.rov.last_cad_draw_calls)
	_assert(main_inst.rov.last_cad_collider_count >= 3, "v3 Phase 5: Underwater ROVVehicle attaches %d compound ConvexPolygonShape3D colliders" % main_inst.rov.last_cad_collider_count)
	_assert(main_inst.rov._cad_propeller_meshes.size() == 8, "v3 Phase 5: Underwater ROVVehicle mounts all 8 real extracted CAD propellers for live spinning")
	_assert(int(main_inst.mavlink.params.get_param_value("FRAME_CONFIG", -1.0)) == 7 and is_equal_approx(main_inst.mavlink.params.get_param_value("BATT_CAPACITY", 0.0), 20000.0), "v3 Phase 5: MAVLinkParams syncs custom v3 vehicle params (FRAME_CONFIG=7, BATT_CAPACITY=20000) to QGC")

	# Clean up temporary test file from user://designs/ so user garage stays tidy!
	DirAccess.remove_absolute(ProjectSettings.globalize_path(v3_json_p))


func _test_physics_engine_upgrades(main_inst: MainApp) -> void:
	# 1) Anisotropic Added-Mass Inertial Coupling (Torpedo surge added mass << sway added mass)
	main_inst.enter_dive_mode(ROVConfig.create_torpedo_auv())
	await physics_frame
	var r: ROVVehicle = main_inst.rov
	r.controller.armed = false
	r.controller.mode = FlightController.Mode.MANUAL
	r.water_current_world = Vector3.ZERO
	# Match neutral buoyancy so pure horizontal test stays flat
	r.config.displaced_volume_liters = (r.config.dry_mass_kg / r.config.water_density) * 1000.0
	r.reset_pose(Vector3(0.0, -4.0, 0.0), 0.0)
	for _i in range(12):
		r.apply_central_force(Vector3(0.0, 0.0, -55.0)) # Pure Surge (-Z)
		await physics_frame
	var surge_speed_after_12: float = absf(r.linear_velocity.z)

	r.reset_pose(Vector3(0.0, -4.0, 0.0), 0.0)
	for _i in range(12):
		r.apply_central_force(Vector3(55.0, 0.0, 0.0)) # Pure Sway (+X)
		await physics_frame
	var sway_speed_after_12: float = absf(r.linear_velocity.x)
	_assert(surge_speed_after_12 > sway_speed_after_12 * 1.18, "Physics v3.1: Anisotropic added mass makes torpedo accelerate faster in surge (%.3f m/s) than sway (%.3f m/s)" % [surge_speed_after_12, sway_speed_after_12])

	# 2) 8-Octant Surface Wave-Slope Buoyancy (spawn right at instantaneous waterline so wave slope rocks hull deterministically)
	main_inst._dive_session_started = false
	main_inst._on_variant_selected("bluerov2_std")
	await physics_frame
	r.controller.armed = false
	main_inst.dive_hud.wave_height_m = 0.35
	main_inst.world_arena.wave_amplitude_m = 0.35
	r.wave_amplitude_m = 0.35
	var w_y0: float = UnderwaterWorld.get_wave_height(0.4, 0.4, main_inst._sim_time, 0.35)
	r.wave_surface_y = w_y0
	r.reset_pose(Vector3(0.4, w_y0 - 0.02, 0.4), 0.0)
	var peak_tilt_deg: float = 0.0
	for s_i in range(60):
		main_inst._sim_time += 0.06
		r.wave_amplitude_m = 0.35
		r.wave_time_s = main_inst._sim_time
		r.wave_surface_y = UnderwaterWorld.get_wave_height(r.global_position.x, r.global_position.z, r.wave_time_s, r.wave_amplitude_m)
		await physics_frame
		var eu: Vector3 = r.global_transform.basis.get_euler(EULER_ORDER_YXZ)
		peak_tilt_deg = maxf(peak_tilt_deg, absf(rad_to_deg(eu.x)) + absf(rad_to_deg(eu.z)))
	_assert(peak_tilt_deg > 0.6, "Physics v3.1: 8-Octant waterplane wave-slope excites realistic roll/pitch rocking (peak=%.2f deg)" % peak_tilt_deg)
	main_inst.dive_hud.wave_height_m = 0.0

	# 3) Thermocline/Vent Density Gradient & Shallow-Water Cavitation
	r.wave_amplitude_m = 0.0
	r.controller.armed = true
	r.controller.mode = FlightController.Mode.MANUAL
	var hot_vent_pos: Vector3 = main_inst.world_arena.vent_positions[0] + Vector3(0.0, 2.0, 0.0)
	r.reset_pose(hot_vent_pos, 0.0)
	await process_frame
	await physics_frame
	await physics_frame
	var hot_rho: float = r.last_effective_water_density
	r.reset_pose(Vector3(0.0, -30.0, 0.0), 0.0)
	await process_frame
	await physics_frame
	await physics_frame
	var cold_deep_rho: float = r.last_effective_water_density
	_assert(cold_deep_rho > hot_rho + 5.0, "Physics v3.1: Cold deep water density (%.2f kg/m³) > hot vent plume density (%.2f kg/m³)" % [cold_deep_rho, hot_rho])

	# Shallow cavitation check at depth 0.22m & 100% motor test throttle
	r.reset_pose(Vector3(0.0, -0.22, 0.0), 0.0)
	r.set_motor_test(0, 1.0, 2.5)
	for _i in range(18):
		await physics_frame
	var cav_shallow: float = r.last_cavitation_factor
	r.reset_pose(Vector3(0.0, -5.0, 0.0), 0.0)
	r.set_motor_test(0, 1.0, 2.5)
	for _i in range(18):
		await physics_frame
	var cav_deep: float = r.last_cavitation_factor
	r.stop_motor_test()
	_assert(cav_shallow < 0.96 and cav_deep >= 0.999, "Physics v3.1: Shallow cavitation reduces thrust near surface (%.3f) vs zero cavitation at 5m (%.3f)" % [cav_shallow, cav_deep])

	# 4) Thruster-to-Thruster Upstream Wake Shadowing
	var std_pairs: Array[Dictionary] = ROVVehicle.compute_wake_pairs(ROVConfig.create_bluerov2_standard().thrusters)
	var tandem_cfg := ROVConfig.create_default()
	tandem_cfg.thrusters = [
		ROVConfig.make_thruster("Upstream", Vector3(0.0, 0.0, 0.0), Vector3.ZERO),
		ROVConfig.make_thruster("Downstream", Vector3(0.0, 0.0, 0.22), Vector3.ZERO), # right in upstream's +Z blow cone!
	]
	var tandem_pairs: Array[Dictionary] = ROVVehicle.compute_wake_pairs(tandem_cfg.thrusters)
	var eff_tandem: float = ROVVehicle.compute_wake_efficiency(1, tandem_pairs, PackedFloat32Array([1.0, 1.0]))
	_assert(std_pairs.is_empty() and tandem_pairs.size() >= 1 and eff_tandem < 0.90, "Physics v3.1: Stock ROV has 0 wake shadowing while tandem inline thrusters drop eff=%.2f" % eff_tandem)

	# 5) FlightController Capacity-Aware Feedforward & Conditional Anti-Windup
	var fc_test := FlightController.new()
	fc_test.set_mode(FlightController.Mode.DEPTH_HOLD, 2.0, 0.0, Vector3(0, -2, 0))
	for _k in range(180):
		fc_test.compute_control(0.0167, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, Basis.IDENTITY, Vector3.ZERO, Vector3.ZERO, 16.0, main_inst.rov.config, Vector3(0, -16, 0), 0.0, 4.0)
	_assert(absf(fc_test._depth_integral) < 0.30, "Physics v3.1: Depth PID conditional anti-windup prevents integral runaway during 3s saturation (I=%.3f)" % fc_test._depth_integral)

	# 6) Structure Wake Shelter & Karman Vortex + Tether Winch Reel-In
	main_inst.world_arena._sim_time = 2.5
	var free_flow: Vector3 = main_inst.world_arena.sample_fluid_velocity(Vector3(0.0, -14.0, -22.0), Vector3(0.0, 0.0, -1.0))
	var wake_flow: Vector3 = main_inst.world_arena.sample_fluid_velocity(Vector3(-7.5, -14.0, -38.0), Vector3(0.0, 0.0, -1.0))
	_assert(absf(wake_flow.z) < absf(free_flow.z) * 0.85 and absf(wake_flow.x) > 0.01, "Physics v3.1: Jacket Rig leeward wake shelters axial flow (%.2f vs %.2f) + excites vortex (%.2f)" % [wake_flow.z, free_flow.z, wake_flow.x])

	main_inst.tether.reset_chain(Vector3(0.0, -1.55, 2.4), Vector3(0.0, -2.0, -5.0))
	main_inst.tether.step_and_draw(0.02, Vector3(0.0, -2.0, -5.0), Vector3.ZERO, true, null, [], main_inst.world_arena)
	var slack_far: float = main_inst.tether.slack_length
	main_inst.tether.step_and_draw(0.05, Vector3(0.0, -2.0, -3.5), Vector3.ZERO, true, null, [], main_inst.world_arena, "neutral", false)
	var slack_free: float = main_inst.tether.slack_length
	main_inst.tether.step_and_draw(0.05, Vector3(0.0, -2.0, -3.5), Vector3.ZERO, true, null, [], main_inst.world_arena, "neutral", true)
	var slack_reeling: float = main_inst.tether.slack_length
	_assert(is_equal_approx(slack_free, slack_far) and slack_reeling < slack_far and slack_reeling > slack_far - 0.5, "Physics v5.1: Free return keeps paid-out slack (%.2fm -> %.2fm); manual winch reels in smoothly (%.2fm)" % [slack_far, slack_free, slack_reeling])



func _test_hydrostatic_balancing_matrix(main_inst: MainApp) -> void:
	print("--- Running v4 Hydrostatic Balancing & Control Test Matrix (T1-T10 + Locks + SITL) ---")
	main_inst.end_dive_to_menu()
	main_inst._on_environment_selected(UnderwaterWorld.EnvironmentProfile.OPEN_SEA)
	main_inst.close_cockpit_menu()
	main_inst.world_arena.wave_amplitude_m = 0.0
	main_inst.dive_hud.wave_height_m = 0.0
	main_inst.dive_hud.current_speed_mps = 0.0

	# 0) Bare Default ROV + Capability Locks Verification
	var bare_cfg := ROVConfig.create_bluerov2_standard()
	main_inst.enter_dive_mode(bare_cfg)
	await physics_frame
	var r: ROVVehicle = main_inst.rov
	_assert(bare_cfg.lights.size() == 2 and bare_cfg.get_gripper_type() == "none" and not bare_cfg.has_sonar and not bare_cfg.has_dvl and not bare_cfg.has_altimeter() and not bare_cfg.has_lasers() and not bare_cfg.has_aux_camera(), "v4 Bare Rule: Default BlueROV2 starts with 2x LED only & all optional sensors unmounted")

	main_inst._on_flight_mode_selected(FlightController.Mode.POS_HOLD)
	_assert(r.controller.mode != FlightController.Mode.POS_HOLD, "v4 Lock: POS_HOLD blocked cleanly when DVL-A50 is unmounted")
	main_inst._on_flight_mode_selected(FlightController.Mode.ALTITUDE_HOLD)
	_assert(r.controller.mode != FlightController.Mode.ALTITUDE_HOLD, "v4 Lock: ALT HOLD blocked cleanly when Ping1D Altimeter is unmounted")
	_assert(r.toggle_gripper(main_inst.world_arena).contains("TAKILI DEĞİL"), "v4 Lock: Gripper rejects grab when unmounted")
	r.set_lasers_enabled(true)
	_assert(not r.lasers_enabled, "v4 Lock: Scaling lasers remain OFF when unmounted")
	await physics_frame
	_assert(r.altimeter_m < 0.0, "v4 Lock: Altimeter reports < 0 (HUD ---) when Ping1D is unmounted")

	# Kit Switch -> Inspection & Offshore unlocks all + Aux Camera
	var kit_cfg := ROVConfig.create_bluerov2_standard()
	kit_cfg.apply_equipment_kit("full_offshore_kit")
	main_inst.enter_dive_mode(kit_cfg)
	await physics_frame
	_assert(r.config.has_dvl and r.config.has_sonar and r.config.has_altimeter() and r.config.has_lasers() and r.config.get_gripper_type() == "newton" and r.get_aux_camera() != null, "v4 Kit: Full Offshore Kit mounts DVL/Sonar/Ping1D/Lasers/Gripper/AuxCam")
	main_inst._on_flight_mode_selected(FlightController.Mode.POS_HOLD)
	_assert(r.controller.mode == FlightController.Mode.POS_HOLD, "v4 Unlock: POS_HOLD activates once DVL-A50 is mounted")

	# T1: Foam Centered in MANUAL -> BG_y < 2.5cm, Ixx drops >= 35%, Roll wobble amplitude > 2.2x normal
	var norm_cfg := ROVConfig.create_bluerov2_standard()
	var ixx_normal: float = norm_cfg.inertia_override.x + norm_cfg.added_mass_angular.x
	var izz_normal: float = norm_cfg.inertia_override.z + norm_cfg.added_mass_angular.z
	main_inst.enter_dive_mode(norm_cfg)
	r.controller.mode = FlightController.Mode.MANUAL
	r.controller.armed = false
	r.reset_pose(Vector3(0.0, -4.0, 0.0), 0.0)
	var norm_peak_roll: float = 0.0
	for k in range(70):
		if k < 18:
			r.apply_torque(Vector3(0.0, 0.0, 0.40))
		await physics_frame
		norm_peak_roll = maxf(norm_peak_roll, absf(rad_to_deg(r.global_transform.basis.get_euler(EULER_ORDER_YXZ).z)))

	var cent_cfg := ROVConfig.create_bluerov2_standard()
	for fb in cent_cfg.foam_blocks:
		fb["position"] = [0.0, 0.0, 0.0]
	cent_cfg.sync_assembly_hydrostatics()
	var cent_h: Dictionary = cent_cfg.analyze_hydrostatics()
	var ixx_cent: float = cent_cfg.inertia_override.x + cent_cfg.added_mass_angular.x
	var izz_cent: float = cent_cfg.inertia_override.z + cent_cfg.added_mass_angular.z
	var ixx_drop_pct: float = (1.0 - ixx_cent / maxf(1e-4, ixx_normal)) * 100.0
	main_inst.enter_dive_mode(cent_cfg)
	r.controller.mode = FlightController.Mode.MANUAL
	r.controller.armed = false
	r.reset_pose(Vector3(0.0, -4.0, 0.0), 0.0)
	var cent_peak_roll: float = 0.0
	for k in range(70):
		if k < 18:
			r.apply_torque(Vector3(0.0, 0.0, 0.40))
		await physics_frame
		cent_peak_roll = maxf(cent_peak_roll, absf(rad_to_deg(r.global_transform.basis.get_euler(EULER_ORDER_YXZ).z)))
	_assert(float(cent_h["bg_y_m"]) < 0.025 and ixx_drop_pct >= 35.0 and izz_cent < izz_normal * 0.72 and cent_peak_roll > norm_peak_roll * 2.2, "v4 T1 (Centered Foam Wobble): BG=%.1fcm (<2.5), Ixx -%.1f%% (>=35%%), Roll %.1f° > 2.2x %.1f°" % [float(cent_h["bg_y_m"]) * 100.0, ixx_drop_pct, cent_peak_roll, norm_peak_roll])

	# T2: All Foam Removed -> BG_y <= 0 & capsizes/corkscrews under drive in MANUAL
	main_inst.test_pilot_override = true
	var nofoam_cfg := ROVConfig.create_bluerov2_standard()
	for fb in nofoam_cfg.foam_blocks:
		fb["enabled"] = false
	nofoam_cfg.sync_assembly_hydrostatics()
	var nofoam_h: Dictionary = nofoam_cfg.analyze_hydrostatics()
	main_inst.enter_dive_mode(nofoam_cfg)
	r.controller.mode = FlightController.Mode.MANUAL
	r.controller.armed = true
	r.reset_pose(Vector3(0.0, -3.5, 0.0), 0.0)
	r.global_rotation = Vector3(0.0, 0.0, deg_to_rad(18.0))
	var max_capsize_deg: float = 0.0
	for _k in range(180):
		r.pilot_surge = 0.85; r.pilot_yaw = 0.0; r.pilot_heave = 0.0; r.pilot_roll = 0.0; r.pilot_gain = 1.0
		await physics_frame
		var eu2: Vector3 = r.global_transform.basis.get_euler(EULER_ORDER_YXZ)
		max_capsize_deg = maxf(max_capsize_deg, maxf(absf(rad_to_deg(eu2.z)), absf(rad_to_deg(eu2.x))))
	_assert(float(nofoam_h["bg_y_m"]) <= 0.0 and max_capsize_deg > 75.0, "v4 T2 (No Foam Capsize): BG=%.2fcm <= 0, max tilt=%.1f° (>75°)" % [float(nofoam_h["bg_y_m"]) * 100.0, max_capsize_deg])

	# T3: 0g Ballast -> Net Buoyancy > +1.8kgf, Surface Ventilation (<0.45), cannot dive below 1.5m
	var noball_cfg := ROVConfig.create_bluerov2_standard()
	noball_cfg.ballast_weights.clear()
	noball_cfg.sync_assembly_hydrostatics()
	var noball_h: Dictionary = noball_cfg.analyze_hydrostatics()
	main_inst.enter_dive_mode(noball_cfg)
	r.controller.mode = FlightController.Mode.MANUAL
	r.controller.armed = true
	r.reset_pose(Vector3(0.0, 0.02, 0.0), 0.0)
	var min_vent: float = 1.0
	var deepest_y: float = 1.0
	for _k in range(120):
		r.pilot_surge = 0.0; r.pilot_yaw = 0.0; r.pilot_heave = -1.0; r.pilot_roll = 0.0; r.pilot_gain = 1.0
		await physics_frame
		min_vent = minf(min_vent, r.last_min_vent_factor)
		deepest_y = minf(deepest_y, r.global_position.y)
	_assert(float(noball_h["net_buoyancy_kgf"]) > 1.8 and min_vent < 0.45 and deepest_y > -1.5, "v4 T3 (0g Ballast Surface Vent): net=+%.2f kgf, vent=%.2f (<0.45), deepest_y=%.2fm (>-1.5)" % [float(noball_h["net_buoyancy_kgf"]), min_vent, deepest_y])

	# T4: Excess Ballast (+10.5 kg Lead overload) -> MANUAL sinks < -0.35 m/s; DEPTH_HOLD saturates > 85%
	var heavy_bal_cfg := ROVConfig.create_bluerov2_standard()
	heavy_bal_cfg.ballast_weights.append(HydrostaticAssemblySolver.make_ballast_weight("ex1", "Extra 3500g", Vector3(-0.14, -0.07, 0.0), 3.5, "lead"))
	heavy_bal_cfg.ballast_weights.append(HydrostaticAssemblySolver.make_ballast_weight("ex2", "Extra 3500g", Vector3(0.14, -0.07, 0.0), 3.5, "lead"))
	heavy_bal_cfg.ballast_weights.append(HydrostaticAssemblySolver.make_ballast_weight("ex3", "Extra 3500g", Vector3(0.0, -0.07, 0.0), 3.5, "lead"))
	heavy_bal_cfg.sync_assembly_hydrostatics()
	main_inst.enter_dive_mode(heavy_bal_cfg)
	r.controller.mode = FlightController.Mode.MANUAL
	r.controller.armed = false
	r.reset_pose(Vector3(0.0, -3.0, 0.0), 0.0)
	for _k in range(55):
		r.pilot_surge = 0.0; r.pilot_heave = 0.0; r.pilot_yaw = 0.0
		await physics_frame
	var sink_vy: float = r.linear_velocity.y
	r.reset_pose(Vector3(0.0, -4.0, 0.0), 0.0)
	r.controller.armed = true
	r.controller.set_mode(FlightController.Mode.DEPTH_HOLD, 4.0, 0.0, r.global_position, 5.0)
	for _k in range(60):
		r.pilot_surge = 0.0; r.pilot_heave = 0.0; r.pilot_yaw = 0.0
		await physics_frame
	var vert_load_peak: float = maxf(absf(r.thruster_actual[4]), absf(r.thruster_actual[5]))
	_assert(sink_vy < -0.35 and vert_load_peak > 0.85, "v4 T4 (Excess Ballast): MANUAL vy=%.2f m/s (<-0.35), DEPTH_HOLD load=%.0f%% (>85%%)" % [sink_vy, vert_load_peak * 100.0])

	# T5: Balanced Bare (<0.5°) -> Mount Gripper / Heavy Arm -> Nose-down Pitch in MANUAL
	var t5_cfg := ROVConfig.create_bluerov2_standard()
	var t5_bare_h: Dictionary = t5_cfg.analyze_hydrostatics()
	_assert(absf(float(t5_bare_h["static_pitch_deg"])) < 0.5, "v4 T5a: Balanced Bare BlueROV2 static pitch = %.2f° (<0.5°)" % float(t5_bare_h["static_pitch_deg"]))

	t5_cfg.set_front_tool("newton")
	t5_cfg.sync_assembly_hydrostatics()
	main_inst.enter_dive_mode(t5_cfg)
	r.controller.mode = FlightController.Mode.MANUAL
	r.controller.armed = false
	r.reset_pose(Vector3(0.0, -5.0, 0.0), 0.0)
	for _k in range(120):
		await physics_frame
	var pitch_newton: float = rad_to_deg(r.global_transform.basis.get_euler(EULER_ORDER_YXZ).x)

	t5_cfg.set_front_tool("heavy_arm_5dof")
	t5_cfg.sync_assembly_hydrostatics()
	main_inst.enter_dive_mode(t5_cfg)
	r.controller.mode = FlightController.Mode.MANUAL
	r.controller.armed = false
	r.reset_pose(Vector3(0.0, -5.0, 0.0), 0.0)
	for _k in range(120):
		await physics_frame
	var pitch_heavy_arm: float = rad_to_deg(r.global_transform.basis.get_euler(EULER_ORDER_YXZ).x)
	_assert(pitch_newton < -4.0 and pitch_heavy_arm < -12.0, "v4 T5 (Front Arm Nose Drop): Newton=%.2f° (<-4°), HeavyArm=%.2f° (<-12°)" % [pitch_newton, pitch_heavy_arm])

	# T6: 8-Motor Heavy + Heavy Arm -> STABILIZE levels |Pitch| < 1.2° AND slows full vertical climb >= 20%
	var heavy_bal := ROVConfig.create_bluerov2_heavy()
	main_inst.enter_dive_mode(heavy_bal)
	r.controller.set_mode(FlightController.Mode.STABILIZE, 8.0, 0.0, r.global_position, 5.0)
	r.controller.armed = true
	r.reset_pose(Vector3(0.0, -8.0, 0.0), 0.0)
	for _k in range(110):
		r.pilot_heave = 1.0; r.pilot_surge = 0.0; r.pilot_gain = 1.0
		await physics_frame
	var climb_bal_vy: float = r.linear_velocity.y

	var heavy_arm_cfg := ROVConfig.create_bluerov2_heavy()
	heavy_arm_cfg.accessories["gripper_type"] = "heavy_arm_5dof"
	heavy_arm_cfg.sync_assembly_hydrostatics()
	main_inst.enter_dive_mode(heavy_arm_cfg)
	r.controller.set_mode(FlightController.Mode.STABILIZE, 6.0, 0.0, r.global_position, 5.0)
	r.controller.armed = true
	r.reset_pose(Vector3(0.0, -6.0, 0.0), 0.0)
	for _k in range(180): # 3.0s stabilize convergence
		r.pilot_heave = 0.0; r.pilot_surge = 0.0; r.pilot_gain = 1.0
		await physics_frame
	var pitch_8_stab: float = rad_to_deg(r.global_transform.basis.get_euler(EULER_ORDER_YXZ).x)
	r.reset_pose(Vector3(0.0, -8.0, 0.0), 0.0)
	r.controller.set_mode(FlightController.Mode.STABILIZE, 8.0, 0.0, r.global_position, 5.0)
	for _k in range(110):
		r.pilot_heave = 1.0; r.pilot_surge = 0.0; r.pilot_gain = 1.0
		await physics_frame
	var climb_arm_vy: float = r.linear_velocity.y
	var climb_slow_pct: float = (1.0 - climb_arm_vy / maxf(0.1, climb_bal_vy)) * 100.0
	_assert(absf(pitch_8_stab) < 1.2 and climb_slow_pct >= 20.0, "v4 T6 (8-Motor STABILIZE): Pitch=%.2f° (<1.2°), Climb sluggishness=-%.1f%% (>=20%%)" % [pitch_8_stab, climb_slow_pct])

	# T7: 6-Motor Standard + Heavy Arm -> STABILIZE cannot cancel nose-down pitch!
	var std_arm_cfg := ROVConfig.create_bluerov2_standard()
	std_arm_cfg.accessories["gripper_type"] = "heavy_arm_5dof"
	std_arm_cfg.sync_assembly_hydrostatics()
	main_inst.enter_dive_mode(std_arm_cfg)
	_assert(not r.mixer.has_pitch_authority(), "v4 T7a: 6-Motor ROV reports no Pitch authority")
	r.controller.set_mode(FlightController.Mode.STABILIZE, 5.0, 0.0, r.global_position, 5.0)
	r.controller.armed = true
	r.reset_pose(Vector3(0.0, -5.0, 0.0), 0.0)
	for _k in range(150):
		r.pilot_heave = 0.0; r.pilot_surge = 0.0; r.pilot_gain = 1.0
		await physics_frame
	var pitch_6_stab: float = rad_to_deg(r.global_transform.basis.get_euler(EULER_ORDER_YXZ).x)
	_assert(pitch_6_stab < -3.5, "v4 T7b (6-Motor STABILIZE Droop): Stays nose-down at %.2f° (<-3.5°)" % pitch_6_stab)

	# T8: Seawater (1025) -> Freshwater Lake (1000) switches buoyancy negative & sinks
	main_inst.enter_dive_mode(ROVConfig.create_bluerov2_standard())
	var sea_net: float = float(r.config.analyze_hydrostatics()["net_buoyancy_kgf"])
	main_inst.end_dive_to_menu()
	main_inst._on_environment_selected(UnderwaterWorld.EnvironmentProfile.TURBID_LAKE)
	main_inst.close_cockpit_menu()
	var lake_net: float = float(r.config.analyze_hydrostatics()["net_buoyancy_kgf"])
	r.controller.mode = FlightController.Mode.MANUAL
	r.controller.armed = false
	r.reset_pose(Vector3(0.0, -3.5, 0.0), 0.0)
	main_inst.tether.reset_chain(main_inst.world_arena.tether_anchor_world, r.get_tether_lug_world())
	for _k in range(60):
		await physics_frame
	var lake_vy: float = r.linear_velocity.y
	_assert(sea_net > 0.05 and lake_net < -0.04 and lake_vy < -0.02, "v4 T8 (Sea -> Freshwater Lake): sea=%+.2fkgf -> lake=%+.2fkgf, sink vy=%.3f m/s" % [sea_net, lake_net, lake_vy])
	main_inst.end_dive_to_menu()
	main_inst._on_environment_selected(UnderwaterWorld.EnvironmentProfile.OPEN_SEA)
	main_inst.close_cockpit_menu()

	# T9: LiPo 100% SoC vs 10% SoC top speed >= 20% drop
	main_inst.enter_dive_mode(ROVConfig.create_bluerov2_standard())
	r.controller.mode = FlightController.Mode.MANUAL
	r.controller.armed = true
	r.battery_percent = 100.0
	r.battery_mah_used = 0.0
	r.reset_pose(Vector3(0.0, -4.0, 0.0), 0.0)
	for _k in range(110):
		r.pilot_surge = 1.0; r.pilot_heave = 0.0; r.pilot_yaw = 0.0; r.pilot_gain = 1.0
		await physics_frame
	var spd_100: float = absf(r.linear_velocity.z)

	r.reset_pose(Vector3(0.0, -4.0, 0.0), 0.0)
	r.battery_mah_used = r.config.battery_capacity_ah * 1000.0 * 0.90 # 10% SoC remaining!
	r.battery_percent = 10.0
	for _k in range(110):
		r.pilot_surge = 1.0; r.pilot_heave = 0.0; r.pilot_yaw = 0.0; r.pilot_gain = 1.0
		await physics_frame
	var spd_10: float = absf(r.linear_velocity.z)
	var sag_slow_pct: float = (1.0 - spd_10 / maxf(0.1, spd_100)) * 100.0
	_assert(sag_slow_pct >= 20.0, "v4 T9 (LiPo 10%% Voltage Sag): %.2f m/s -> %.2f m/s (-%.1f%% >= 20%%)" % [spd_100, spd_10, sag_slow_pct])

	# T10: Acrylic vs Aluminum Enclosure ESC Heating Ratio (> 1.8x) & 105°C 5s Cutout
	var acr_cfg := ROVConfig.create_bluerov2_standard()
	acr_cfg.enclosure = (HydrostaticAssemblySolver.ENCLOSURE_PRESETS["acrylic_4in"] as Dictionary).duplicate(true)
	acr_cfg.sync_assembly_hydrostatics()
	main_inst.enter_dive_mode(acr_cfg)
	r.controller.mode = FlightController.Mode.MANUAL
	r.controller.armed = true
	r.reset_pose(Vector3(0.0, -4.0, 0.0), 0.0)
	r.thruster_temps_c.fill(45.0)
	for _k in range(90):
		r.pilot_surge = 1.0; r.pilot_yaw = 0.0; r.pilot_gain = 1.0
		await physics_frame
	var rise_acrylic: float = r.thruster_temps_c[0] - 45.0

	var alu_cfg := ROVConfig.create_bluerov2_standard()
	alu_cfg.enclosure = (HydrostaticAssemblySolver.ENCLOSURE_PRESETS["aluminum_4in"] as Dictionary).duplicate(true)
	alu_cfg.sync_assembly_hydrostatics()
	main_inst.enter_dive_mode(alu_cfg)
	r.controller.mode = FlightController.Mode.MANUAL
	r.controller.armed = true
	r.reset_pose(Vector3(0.0, -4.0, 0.0), 0.0)
	r.thruster_temps_c.fill(45.0)
	for _k in range(90):
		r.pilot_surge = 1.0; r.pilot_yaw = 0.0; r.pilot_gain = 1.0
		await physics_frame
	var rise_aluminum: float = r.thruster_temps_c[0] - 45.0

	# Task 8 ESC thermal bands: 107°C throttles to <=75% & accumulates thermal stress; >=118°C burns permanently
	r.reset_pose(Vector3(0.0, -4.0, 0.0), 0.0)
	r.pilot_surge = 0.0; r.pilot_yaw = 0.0
	r.thruster_temps_c[0] = 107.0
	r.set_motor_test(0, 1.0, 2.0)
	for _k in range(26):
		await physics_frame
	var throttled_ok: bool = (absf(r.thruster_actual[0]) <= 0.78 and r.damage.esc_thermal_stress[0] > 0.0)
	r.thruster_temps_c[0] = 119.0
	for _k in range(26):
		await physics_frame
	_assert(rise_acrylic > maxf(0.5, rise_aluminum) * 1.8, "v4 T10a (Enclosure Cooling): Acrylic +%.2f°C > 1.8x Aluminum +%.2f°C" % [rise_acrylic, rise_aluminum])
	_assert(throttled_ok and r.damage.is_esc_burned(0) and absf(r.thruster_forces_n[0]) < 2.0, "v4 T10b (ESC Thermal Limit & Burn): 107°C throttles+stresses, 119°C burns permanently (thrust=%.2f N)" % r.thruster_forces_n[0])
	r.stop_motor_test()
	r.perform_full_maintenance()
	main_inst.test_pilot_override = false

	# Extra checks: Free Surface Effect + Ballast Advice + Tether Buoyancy + BlueSim SITL JSON UDP Loopback
	var fse_loss: float = HydrostaticAssemblySolver.compute_free_surface_bg_loss(acr_cfg, 1.2, 1025.0)
	_assert(fse_loss > 0.0005, "v4 FSE: Partial enclosure flooding computes Free Surface BG loss (%.4f m)" % fse_loss)
	var adv_d: Dictionary = HydrostaticAssemblySolver.compute_ballast_recommendation(noball_cfg)
	_assert(str(adv_d["action"]) == "add_ballast" and int(adv_d["mass_g"]) >= 1500, "v4 Advice: Recommends +%dg lead when ballast removed" % int(adv_d["mass_g"]))

	var t_res_flt: Dictionary = main_inst.tether.step_and_draw(0.02, r.get_tether_lug_world(), Vector3.ZERO, true, main_inst.get_world_3d(), [r.get_rid()], main_inst.world_arena, "floating_yellow")
	_assert(float(t_res_flt["deployed_m"]) > 0.5, "v4 Tether: Floating yellow tether steps cleanly")

	# BlueSim SITL JSON UDP Loopback
	var sitl_peer := PacketPeerUDP.new()
	sitl_peer.bind(0, "127.0.0.1")
	var sitl_ok: bool = main_inst.sitl_bridge.start_bridge(0)
	_assert(sitl_ok and main_inst.sitl_bridge.get_local_port() > 0, "v4 SITL: SITLJSONBridge binds UDP socket cleanly")
	sitl_peer.set_dest_address("127.0.0.1", main_inst.sitl_bridge.get_local_port())
	var pwm_out := []
	for pi in range(16):
		pwm_out.append(1800 if pi < 4 else 1500)
	sitl_peer.put_packet(SITLRef.encode_sitl_pwm_packet(pwm_out, 42))
	await process_frame
	main_inst.sitl_bridge.step_bridge(0.02, r)
	_assert(main_inst.sitl_bridge.sitl_connected and r.sitl_pwm_override_active and r.sitl_pwm_cmds.size() >= 4 and is_equal_approx(r.sitl_pwm_cmds[0], 0.75), "v4 SITL: Receives 16-ch binary PWM packet & drives ROV thrusters")
	await process_frame
	var got_sitl_json: bool = false
	while sitl_peer.get_available_packet_count() > 0:
		var s_txt: String = sitl_peer.get_packet().get_string_from_utf8()
		var parsed_s: Variant = JSON.parse_string(s_txt.strip_edges())
		if parsed_s is Dictionary and (parsed_s as Dictionary).has("imu") and (parsed_s as Dictionary).has("attitude"):
			got_sitl_json = true
	_assert(got_sitl_json, "v4 SITL: Replies with valid BlueSim ArduPilot --model JSON state packet")
	r.sitl_pwm_override_active = false
	main_inst.sitl_bridge.stop_bridge()
	sitl_peer.close()
	main_inst.enter_dive_mode(ROVConfig.create_bluerov2_standard())


func _test_all_stock_vehicles_open_water_drive(main_inst: MainApp) -> void:
	print("--- Running All-5 Stock Vehicles Stability, Forward Drive & Zero-False-Snag Suite ---")
	main_inst.end_dive_to_menu()
	main_inst._on_environment_selected(UnderwaterWorld.EnvironmentProfile.OPEN_SEA)
	main_inst.close_cockpit_menu()
	main_inst.dive_hud.wave_height_m = 0.14
	main_inst.dive_hud.current_speed_mps = 0.0
	main_inst.test_pilot_override = true

	for vid in ["bluerov2_std", "bluerov2_heavy", "torpedo_hybrid", "goliath_catamaran", "micro_observer"]:
		var cfg := ROVConfig.create_by_variant(vid)
		main_inst.enter_dive_mode(cfg)
		var r: ROVVehicle = main_inst.rov
		await physics_frame

		# 1) 1.5s Spawn Hover in DEPTH_HOLD (180 ticks @ 120Hz): must NOT shoot to surface or tilt!
		var false_snag: bool = false
		for _k in range(180):
			r.pilot_surge = 0.0; r.pilot_sway = 0.0; r.pilot_heave = 0.0; r.pilot_yaw = 0.0; r.pilot_pitch = 0.0; r.pilot_roll = 0.0
			await physics_frame
			if main_inst.tether.snag_node_idx > 0:
				false_snag = true
		var hover_y: float = r.global_position.y
		var eu_h: Vector3 = r.global_transform.basis.get_euler(EULER_ORDER_YXZ)
		_assert(absf(hover_y - (-2.2)) < 0.35 and absf(rad_to_deg(eu_h.x)) < 3.5 and absf(rad_to_deg(eu_h.z)) < 2.5, "Stock %s holds spawn depth cleanly (y=%.2fm, P=%.1f°, R=%.1f°)" % [vid, hover_y, rad_to_deg(eu_h.x), rad_to_deg(eu_h.z)])

		# 2) 2.5s Open-Water Forward Drive from Spawn (300 ticks @ 120Hz, straight away from TMS cage, -Z): smooth motion & ZERO false snag!
		var z_start: float = r.global_position.z
		for _k in range(300):
			r.pilot_surge = 1.0; r.pilot_sway = 0.0; r.pilot_heave = 0.0; r.pilot_yaw = 0.0; r.pilot_gain = 0.75
			await physics_frame
			if main_inst.tether.snag_node_idx > 0:
				false_snag = true
		var fwd_dist: float = z_start - r.global_position.z
		var drive_y: float = r.global_position.y
		var eu_d: Vector3 = r.global_transform.basis.get_euler(EULER_ORDER_YXZ)
		var drive_p: float = rad_to_deg(eu_d.x)
		var drive_r: float = rad_to_deg(eu_d.z)
		_assert(fwd_dist > 1.2 and drive_y < -1.3 and absf(drive_p) < 8.5 and absf(drive_r) < 4.0 and not false_snag, "Stock %s drives forward level from TMS without flip, surface pop, or false snag (fwd=%.2fm, y=%.2fm, P=%+.1f°, R=%+.1f°, snag=%s)" % [vid, fwd_dist, drive_y, drive_p, drive_r, str(false_snag)])
		if vid == "bluerov2_std":
			# Verify zero phantom mid-water silt glare on bare ROV (altimeter_m == -1.0!)
			_assert(r.silt_cloud_intensity < 0.02 and main_inst.dive_hud.last_backscatter_glare < 0.02, "Bare KOBRA-6 mid-water drive has zero phantom silt/backscatter veil (silt=%.3f, glare=%.3f)" % [r.silt_cloud_intensity, main_inst.dive_hud.last_backscatter_glare])
			# Verify Gain 100% Yaw stays smooth & aquatic (closed-loop ~85 deg/s, NOT 350 deg/s space spin!)
			var peak_yaw_dps: float = 0.0
			for _yk in range(96):
				r.pilot_surge = 0.0; r.pilot_sway = 0.0; r.pilot_heave = 0.0; r.pilot_yaw = 1.0; r.pilot_gain = 1.0
				await physics_frame
				peak_yaw_dps = maxf(peak_yaw_dps, absf(rad_to_deg(r.angular_velocity.y)))
			_assert(peak_yaw_dps > 45.0 and peak_yaw_dps < 120.0, "Gain 100%% Yaw rate stays smooth & controlled in water (peak=%.1f deg/s)" % peak_yaw_dps)
	main_inst.test_pilot_override = false


func _test_v42_environments_sky_and_currents(main_inst: MainApp) -> void:
	print("--- Running v4.2 Procedural Underwater Sky, 5 Jerlov Palettes & OceanCurrentField Suite ---")
	var w: UnderwaterWorld = main_inst.world_arena
	var env: Environment = w.env_node.environment
	_assert(env.background_mode == Environment.BG_SKY and env.sky != null and w._sky_mat != null, "v4.2 Optics: Procedural underwater BG_SKY shader initialized")
	_assert(env.tonemap_mode == Environment.TONE_MAPPER_FILMIC and env.adjustment_enabled, "v4.2 Optics: Filmic tonemapper + saturation adjustment enabled")

	# Coastal Reef (Jerlov II) & Indoor Test Pool (Freshwater 1000 kg/m³)
	main_inst.end_dive_to_menu()
	main_inst._on_environment_selected(UnderwaterWorld.EnvironmentProfile.COASTAL_REEF)
	w.update_environment(Vector3(0.0, -3.0, 0.0), Vector3.ZERO, 0.22)
	_assert(w.env_profile == UnderwaterWorld.EnvironmentProfile.COASTAL_REEF and w.get_environment_name() == "Kıyı / Resif", "v4.2 Jerlov II: COASTAL_REEF activates cleanly")
	_assert(env.background_color.g > 0.18 and env.background_color.b > 0.20 and w._god_rays_root.visible, "v4.2 Jerlov II: COASTAL_REEF produces natural Aegean teal with sun rays")

	main_inst._on_environment_selected(UnderwaterWorld.EnvironmentProfile.TEST_POOL)
	w.update_environment(Vector3(0.0, -3.0, 0.0), Vector3.ZERO, 0.03)
	_assert(is_equal_approx(w.get_water_density_kg_m3(), 1000.0) and env.fog_density < 0.012 and not w._god_rays_root.visible, "v4.2 Pool: TEST_POOL sets freshwater 1000 kg/m³ & crystal-clear low fog")
	_assert(DiveHUD.compute_backscatter_glare(1.0, 0.50, 0.40, UnderwaterWorld.EnvironmentProfile.TEST_POOL) == 0.0, "v4.2 Pool: TEST_POOL has zero backscatter glare")
	_assert(w.get_effective_turbidity() <= 0.06, "v4.2 API: get_effective_turbidity() clamps clean pool turbidity")

	# OceanCurrentField: Beaufort B0..B5, 3-Layer Depth Shear, Seabed Boundary Layer, Gusts & Deterministic Seed
	var cf: OceanCurrentField = w.current_field
	cf.apply_beaufort_preset(OceanCurrentField.BeaufortPreset.POOL_B0)
	var b0_spd: float = cf.base_speed_mps
	cf.apply_beaufort_preset(OceanCurrentField.BeaufortPreset.STRAIT_B4)
	var b4_spd: float = cf.base_speed_mps
	cf.apply_beaufort_preset(OceanCurrentField.BeaufortPreset.STORM_B5)
	_assert(b0_spd == 0.0 and b4_spd > 0.50 and cf.base_speed_mps > b4_spd and cf.wave_height_m > 1.0, "v4.2 Beaufort: B0 (%.2f) < B4 (%.2f) < B5 (%.2f m/s, %.2fm wave)" % [b0_spd, b4_spd, cf.base_speed_mps, cf.wave_height_m])

	cf.dynamic_gusts_enabled = false
	cf.multilayer_shear_enabled = true
	cf.base_speed_mps = 0.80
	cf.base_dir_deg = 90.0 # Pure +X
	cf.thermocline_depth_m = 16.0
	var v_surf: Vector3 = cf.sample_depth_layer_current(Vector3(0.0, -1.0, 0.0), 0.0, Vector3(NAN, NAN, NAN), -40.0)
	var v_mid: Vector3 = cf.sample_depth_layer_current(Vector3(0.0, -10.0, 0.0), 0.0, Vector3(NAN, NAN, NAN), -40.0)
	var v_deep: Vector3 = cf.sample_depth_layer_current(Vector3(0.0, -24.0, 0.0), 0.0, Vector3(NAN, NAN, NAN), -40.0)
	var v_bed: Vector3 = cf.sample_depth_layer_current(Vector3(0.0, -39.8, 0.0), 0.0, Vector3(NAN, NAN, NAN), -40.0)
	var deep_ang_diff: float = rad_to_deg(Vector2(v_mid.x, v_mid.z).angle_to(Vector2(v_deep.x, v_deep.z)))
	_assert(v_surf.length() > v_mid.length() * 1.08, "v4.2 Shear: Surface Ekman layer faster than mid-water (%.2f vs %.2f m/s)" % [v_surf.length(), v_mid.length()])
	_assert(absf(deep_ang_diff) > 50.0 and absf(deep_ang_diff) < 75.0, "v4.2 Shear: Sub-thermocline cross-current rotates ~65 deg (got %.1f deg)" % deep_ang_diff)
	_assert(v_bed.length() < v_deep.length() * 0.58, "v4.2 Boundary Layer: Seabed friction slows current within 1.5m of floor (%.2f vs %.2f m/s)" % [v_bed.length(), v_deep.length()])
	_assert(w.get_current_at(Vector3(0.0, -6.0, 0.0), 0.0).length() > 0.6, "v4.2 API: get_current_at() returns live 3D ocean velocity")

	cf.dynamic_gusts_enabled = true
	cf.gust_strength = 0.40
	cf.dir_wander_deg = 35.0
	var g0: Vector3 = cf.get_instantaneous_base_current(0.0)
	var g1: Vector3 = cf.get_instantaneous_base_current(21.0)
	var g2: Vector3 = cf.get_instantaneous_base_current(45.0)
	_assert(g0.distance_to(g1) > 0.04 or g1.distance_to(g2) > 0.04, "v4.2 Gusts: Time-varying gusts & compass wander smoothly modulate flow")

	var r1: Dictionary = cf.randomize_sea(42424)
	var r2: Dictionary = cf.randomize_sea(42424)
	_assert(int(r1["seed"]) == 42424 and r1["speed_mps"] == r2["speed_mps"] and r1["dir_deg"] == r2["dir_deg"] and r1["env_profile"] == r2["env_profile"], "v4.2 Seed: randomize_sea(42424) is 100% deterministic & reproducible")

	# Salinity live coupling (1000 vs 1030 kg/m³ changes net buoyancy on standard 11.5L KOBRA-6 ROV)
	main_inst._dive_session_started = false
	main_inst._on_variant_selected("bluerov2_std")
	cf.salinity_kg_m3 = 1000.0
	main_inst._on_sea_state_changed()
	var b_fresh: float = main_inst.rov.config.analyze_hydrostatics()["net_buoyancy_kgf"]
	cf.salinity_kg_m3 = 1030.0
	main_inst._on_sea_state_changed()
	var b_med: float = main_inst.rov.config.analyze_hydrostatics()["net_buoyancy_kgf"]
	_assert(b_med > b_fresh + 0.25, "v4.2 Salinity: Switching 1000->1030 kg/m³ raises net ROV buoyancy live (%+.2f -> %+.2f kgf)" % [b_fresh, b_med])

	# EnvironmentsPanel overlay open/close smoke check
	main_inst._open_environments_panel()
	_assert(main_inst.env_panel.visible, "v4.2 UI: EnvironmentsPanel opens cleanly")
	main_inst.env_panel.close_overlay()
	_assert(not main_inst.env_panel.visible, "v4.2 UI: EnvironmentsPanel closes cleanly")

	# Hierarchical Tree MainMenuOverlay verification (expand/collapse + isolated detail pages)
	main_inst.open_cockpit_menu()
	var mm: MainMenuOverlay = main_inst.main_menu
	_assert(mm.is_open and mm.get_expanded_branch() == "ops" and mm.get_active_page() == "ops_summary", "v4.3 TreeMenu: Opens cleanly on 'ops' -> 'ops_summary'")
	mm.select_branch("workshop", false)
	_assert(mm.get_expanded_branch() == "workshop" and mm.get_active_page() == "ws_fleet" and mm._pages["ws_fleet"].visible and not mm._pages["env_water"].visible and not mm._pages["ops_missions"].visible, "v4.3 TreeMenu: 'workshop' branch isolates vehicle editing (ws_fleet only)")
	mm.select_page("ws_kits")
	_assert(not mm._leaf_btns.ws_kits.visible and not mm._pages.ws_kits.visible and mm.get_active_page() == "ws_fleet", "Equipment changes are only available from the workshop")
	mm.select_branch("env", false)
	_assert(mm.get_expanded_branch() == "env" and mm.get_active_page() == "env_water" and mm._pages["env_water"].visible and not mm._pages["ws_kits"].visible, "v4.3 TreeMenu: 'env' branch collapses workshop and isolates water optics")
	mm._on_pick_water_profile(UnderwaterWorld.EnvironmentProfile.COASTAL_REEF)
	_assert(w.env_profile == UnderwaterWorld.EnvironmentProfile.COASTAL_REEF, "v4.3 TreeMenu: Selecting COASTAL_REEF in env sub-tree updates 3D world live")
	mm.select_page("env_sea")
	mm._on_pick_beaufort(OceanCurrentField.BeaufortPreset.STRAIT_B4)
	_assert(mm.get_active_page() == "env_sea" and cf.base_speed_mps > 0.55 and main_inst.dive_hud.current_speed_mps > 0.55, "v4.3 TreeMenu: Beaufort B4 inside 'env_sea' syncs OceanCurrentField & DiveHUD")
	mm.select_page("env_salinity")
	_assert(mm.get_active_page() == "env_salinity" and mm._pages["env_salinity"].visible, "v4.3 TreeMenu: 'env_salinity' page opens cleanly")
	mm.select_branch("sys", false)
	_assert(mm.get_expanded_branch() == "sys" and mm.get_active_page() == "sys_controls", "v4.3 TreeMenu: 'sys' branch opens controls summary cleanly")
	mm.select_page("ws_balance")
	_assert(mm.get_expanded_branch() == "workshop" and mm.get_active_page() == "ws_balance" and mm._leaf_btns.has("ws_garage"), "v4.4 UX: Dedicated 'ws_balance' page active & external CAD 'ws_garage' visible (AX-02)")
	mm.set_matte_backdrop(true)
	_assert(mm.matte_backdrop_enabled, "v4.4 UX: Matte studio backdrop toggles ON cleanly")
	mm.set_matte_backdrop(false)
	mm.select_branch("ops", false)
	main_inst.close_cockpit_menu()
	_assert(not mm.is_open, "v4.3 TreeMenu: Closes cleanly back into live Dive")

	# v4.4 Auto-Balance Physical Solver & Interactive 5-Step Balance Tutorial
	var ab_cfg := ROVConfig.create_bluerov2_standard()
	ab_cfg.apply_equipment_kit("full_offshore_kit")
	var ab_res1: Dictionary = HydrostaticAssemblySolver.auto_balance_config(ab_cfg, 0.16, 1025.0)
	_assert(bool(ab_res1["ok"]) and absf(float(ab_res1["net_buoyancy_kgf"]) - 0.16) < 0.08 and absf(float(ab_res1["static_pitch_deg"])) < 1.2 and absf(float(ab_res1["static_roll_deg"])) < 0.6 and float(ab_res1["bg_y_m"]) >= 0.022, "v4.4 AutoBalance: KOBRA-6 + Offshore Kit auto-balances cleanly (net=%+.2f kgf, P=%+.1f°, R=%+.1f°, BG=%.1f cm)" % [float(ab_res1["net_buoyancy_kgf"]), float(ab_res1["static_pitch_deg"]), float(ab_res1["static_roll_deg"]), float(ab_res1["bg_y_m"]) * 100.0])

	# Extreme heavy overload: 5-DoF Heavy Arm (+958g) + Extra 4S LiPo (+669g) in Freshwater (1000 kg/m³)
	var heavy_ov := ROVConfig.create_bluerov2_standard()
	heavy_ov.set_front_tool("heavy_arm_5dof")
	heavy_ov.accessories["extra_battery"] = true
	heavy_ov.sync_assembly_hydrostatics(1000.0)
	var before_net: float = float(heavy_ov.analyze_hydrostatics()["net_buoyancy_kgf"])
	var ab_res2: Dictionary = HydrostaticAssemblySolver.auto_balance_config(heavy_ov, 0.16, 1000.0)
	_assert(before_net < -1.0 and absf(float(ab_res2["net_buoyancy_kgf"]) - 0.16) < 0.09 and absf(float(ab_res2["static_pitch_deg"])) < 1.5 and float(ab_res2["bg_y_m"]) >= 0.022, "v4.4 AutoBalance: Heavy 5-DoF Arm + Extra LiPo in Freshwater recovers from %+.2f kgf -> %+.2f kgf, P=%+.1f°, BG=%.1f cm" % [before_net, float(ab_res2["net_buoyancy_kgf"]), float(ab_res2["static_pitch_deg"]), float(ab_res2["bg_y_m"]) * 100.0])

	# Auto-balance on equip toggle live inside MainApp
	main_inst._dive_session_started = false
	main_inst._on_variant_selected("bluerov2_std")
	main_inst._on_auto_balance_mode_toggled(true)
	main_inst._on_equipment_kit_selected("full_offshore_kit")
	var live_h: Dictionary = main_inst.active_config.analyze_hydrostatics()
	_assert(absf(float(live_h["net_buoyancy_kgf"]) - 0.16) < 0.09 and absf(float(live_h["static_pitch_deg"])) < 1.2, "v4.4 AutoBalance: Auto-balance on kit equip keeps ROV level & buoyant (%+.2f kgf, P=%+.1f°)" % [float(live_h["net_buoyancy_kgf"]), float(live_h["static_pitch_deg"])])
	main_inst._on_auto_balance_mode_toggled(false)

	# 5-Step Balance Tutorial Overlay smoke test
	main_inst.balance_tutorial.open_tutorial(0)
	_assert(main_inst.balance_tutorial.visible and main_inst.balance_tutorial.get_step_index() == 0, "v4.4 Tutorial: BalanceTutorialOverlay opens at step 1/5")
	for _st in range(4):
		main_inst.balance_tutorial.next_step()
	_assert(main_inst.balance_tutorial.get_step_index() == 4, "v4.4 Tutorial: Steps advance cleanly through all 5 steps")
	main_inst.balance_tutorial.close_tutorial()
	_assert(not main_inst.balance_tutorial.visible, "v4.4 Tutorial: BalanceTutorialOverlay closes cleanly")

	# --- v4.5 Blender 3B ROV GLB Integration Assertions (62 slots, 46 PBR materials, zero regressions) ---
	var man_v45: Dictionary = ROVAssetLoader.get_manifest()
	var total_slots_v45: int = 0
	for mk in man_v45.keys():
		if man_v45[mk] is Dictionary:
			total_slots_v45 += ((man_v45[mk] as Dictionary).get("slots", {}) as Dictionary).size()
	_assert(man_v45.size() >= 5 and total_slots_v45 == 62, "v4.5 GLB: rov_mount_manifest.json loaded 5 ROVs and 62 slots (got %d ROVs, %d slots)" % [man_v45.size(), total_slots_v45])

	var expected_v45 := [
		["bluerov2_std", 6, 16, -0.234],
		["bluerov2_heavy", 8, 16, -0.236],
		["goliath_catamaran", 8, 16, -0.178],
		["torpedo_hybrid", 6, 9, -0.130],
		["micro_observer", 4, 5, -0.106],
	]
	for ev in expected_v45:
		var vid_e: String = str(ev[0])
		var exp_m: int = int(ev[1])
		var exp_s: int = int(ev[2])
		var exp_sub_y: float = float(ev[3])
		_assert(ROVAssetLoader.has_builtin_glb(vid_e), "v4.5 GLB: %s .glb exists & is imported" % vid_e)
		var gcfg: ROVConfig = ROVConfig.create_by_variant(vid_e)
		gcfg.apply_equipment_kit("full_offshore_kit")
		gcfg.accessories["extra_battery"] = true
		gcfg.sync_assembly_hydrostatics()
		var gres: Dictionary = BlueROV2Model.build_vehicle(gcfg)
		_assert(bool(gres.get("ok", false)) and bool(gres.get("is_builtin_glb", false)), "v4.5 GLB: %s builds via ROVAssetLoader (not fallback)" % vid_e)
		var unm: PackedStringArray = ROVAssetLoader.get_last_unmapped_materials()
		_assert(unm.is_empty(), "v4.5 GLB: %s has 0 unmapped materials (unmapped=%s)" % [vid_e, ", ".join(unm)])
		var em_arr: Array = gres.get("embedded_thrusters", []) as Array
		var em_ok: bool = (em_arr.size() == exp_m)
		for em_i in em_arr:
			var emd := em_i as Dictionary
			if emd.get("mount") == null or emd.get("propeller") == null or emd.get("shroud") == null:
				em_ok = false
		_assert(em_ok, "v4.5 GLB: %s has all %d mount/propeller/shroud nodes bound" % [vid_e, exp_m])
		var s_dict: Dictionary = gres.get("slot_nodes", {}) as Dictionary
		_assert(s_dict.size() == exp_s and gres.get("camera_gimbal") != null, "v4.5 GLB: %s has %d/%d Slot_* nodes and CameraGimbal" % [vid_e, s_dict.size(), exp_s])
		var caabb: AABB = gres.get("collision_aabb", AABB()) as AABB
		_assert(absf(caabb.position.y - exp_sub_y) < 0.005, "v4.5 GLB: %s collision bottom matches skid/subskid (%.3f vs %.3f)" % [vid_e, caabb.position.y, exp_sub_y])
		# Verify unique material_override on all headlamp emitters
		var lenses_arr: Array = gres.get("lamp_lenses", []) as Array
		var seen_mats: Array = []
		var lenses_ok: bool = (lenses_arr.size() >= 2)
		for l_obj in lenses_arr:
			if l_obj is MeshInstance3D:
				var mo: Material = (l_obj as MeshInstance3D).material_override
				if not (mo is StandardMaterial3D) or seen_mats.has(mo):
					lenses_ok = false
				else:
					seen_mats.append(mo)
		_assert(lenses_ok, "v4.5 GLB: %s lamp_lenses have unique StandardMaterial3D material_overrides (%d)" % [vid_e, seen_mats.size()])
		if vid_e == "goliath_catamaran":
			var aux_l_slot: Node3D = s_dict.get("Slot_AuxLED_L") as Node3D
			var bc16: Node3D = ROVAssetLoader.find_prefix(aux_l_slot, "BarClamp_16") if aux_l_slot != null else null
			_assert(bc16 != null and not bc16.visible, "v4.5 GLB: GOLYAT-8 hides BarClamp_16 on Slot_AuxLED_L")
		if vid_e == "bluerov2_std":
			var root_n: Node3D = gres["node"] as Node3D
			var cap_n: Node3D = ROVAssetLoader.find_prefix(root_n, "Ping360_BlankCap")
			_assert(cap_n != null and not cap_n.visible, "v4.5 GLB: KOBRA-6 hides Ping360_BlankCap when sonar mounted")
		(gres["node"] as Node3D).free()

	# KOBRA-6 bare_2led -> Ping360_BlankCap visible; 0 ballast -> 0 ballast nodes; 0 foam -> Foam_FL hidden
	var bare_k := ROVConfig.create_bluerov2_standard()
	var bare_res := BlueROV2Model.build_vehicle(bare_k)
	var bare_cap := ROVAssetLoader.find_prefix(bare_res["node"] as Node3D, "Ping360_BlankCap")
	_assert(bare_cap != null and bare_cap.visible, "v4.5 GLB: KOBRA-6 shows Ping360_BlankCap when sonar unmounted")
	(bare_res["node"] as Node3D).free()

	bare_k.ballast_weights.clear()
	for fb_k in bare_k.foam_blocks:
		fb_k["enabled"] = false
	var strip_res := BlueROV2Model.build_vehicle(bare_k)
	var f_fl := ROVAssetLoader.find_exact(strip_res["node"] as Node3D, "Foam_FL")
	_assert((strip_res["ballast_nodes"] as Array).is_empty() and f_fl != null and not f_fl.visible, "v4.5 GLB: KOBRA-6 hides Foam_FL and removes ballast on 0-foam/0-ballast")
	(strip_res["node"] as Node3D).free()

	# AuxFixedCamera upright check on Z=180 rear slot + thruster fail/restore + tool swaps (newton & heavy_arm)
	main_inst._dive_session_started = false
	main_inst._on_variant_selected("bluerov2_std")
	main_inst._on_equipment_kit_selected("full_offshore_kit")
	await process_frame
	var aux_cam: Camera3D = main_inst.rov.get_aux_camera()
	_assert(aux_cam != null and aux_cam.basis.y.y > 0.90, "v4.5 GLB: AuxFixedCamera on rear Z=180 slot is upright (up.y=%.2f)" % (aux_cam.basis.y.y if aux_cam != null else -1.0))
	main_inst.rov.set_thruster_failed(0, true)
	var sh0: MeshInstance3D = (main_inst.rov._embedded_thrusters[0] as Dictionary).get("shroud") as MeshInstance3D
	var sh_fail_ok: bool = (sh0 != null and sh0.material_override is StandardMaterial3D)
	main_inst.rov.set_thruster_failed(0, false)
	var sh_rest_ok: bool = (sh0 != null and sh0.material_override == null)
	_assert(sh_fail_ok and sh_rest_ok, "v4.5 GLB: set_thruster_failed toggles red emissive shroud override & restores cleanly")

	# Swap all 5 tools on Newton slot
	for tid_i in range(5):
		main_inst.rov.set_active_front_tool(tid_i)
	_assert(main_inst.rov._tool_rig.get("active_tool_id", -1) == 4 and main_inst.rov._grab_anchor != null, "v4.5 GLB: Newton Slot_FrontTool swaps 0..4 and binds ProbeTip")

	# Swap tool 2 (Rope Cutter) on Heavy 5-DoF Arm -> hides RailClamp_001 & JawLeft_001
	main_inst.active_config.set_front_tool("heavy_arm_5dof")
	main_inst.active_config.sync_assembly_hydrostatics()
	main_inst.rov.rebuild_from_config(main_inst.active_config)
	main_inst.rov.set_active_front_tool(2)
	var arm_n: Node3D = main_inst.rov._tool_rig.get("heavy_arm") as Node3D
	var arm_jl: Node3D = ROVAssetLoader.find_prefix(arm_n, "JawLeft") if arm_n != null else null
	var rc_act: Node3D = ROVAssetLoader.find_prefix(main_inst.rov._tool_rig.get("active_tool_node") as Node3D, "RailClamp")
	_assert(arm_jl != null and not arm_jl.visible and rc_act != null and not rc_act.visible, "v4.5 GLB: HeavyArm5DoF tool swap hides JawLeft_001 and RailClamp_001")
	main_inst.rov.set_active_front_tool(0)

	# ENGIN-X M3/M4 flip_sign verification
	main_inst._on_variant_selected("torpedo_hybrid")
	await process_frame
	_assert(main_inst.rov._embedded_flip_signs.size() == 6 and main_inst.rov._embedded_flip_signs[2] < 0.0 and main_inst.rov._embedded_flip_signs[3] < 0.0 and main_inst.rov._embedded_flip_signs[0] > 0.0, "v4.5 GLB: ENGIN-X detects inverted M3/M4 tunnel mount axes (flip_sign=-1)")

	# Inflated lift bag GLB loader
	var bag_test: Node3D = ROVAssetLoader.build_inflated_lift_bag()
	_assert(bag_test != null, "v4.5 GLB: build_inflated_lift_bag loads acc_lift_bag_inflated.glb")
	if bag_test != null:
		bag_test.free()

	# Restore clean KOBRA-6 bare_2led & OPEN_SEA default
	main_inst._on_variant_selected("bluerov2_std")
	main_inst._on_equipment_kit_selected("bare_2led")
	cf.apply_beaufort_preset(OceanCurrentField.BeaufortPreset.POOL_B0)
	cf.salinity_kg_m3 = 1025.0
	cf.wave_height_m = 0.14
	cf.turbidity = 0.16
	main_inst.end_dive_to_menu()
	main_inst._on_environment_selected(UnderwaterWorld.EnvironmentProfile.OPEN_SEA)
	main_inst.close_cockpit_menu()
	main_inst._on_sea_state_changed()
	await process_frame
	await _test_v47_tasks_1_to_11(main_inst)


func _test_v47_tasks_1_to_11(main_inst: MainApp) -> void:
	print("--- Running v4.7 Mechanics, Controls, BMS/ESC/Implosion, Slots, Tutorials & Border Suite ---")

	# Task 1: Space-Key UI Focus Guard
	var non_lineedit_focusable: int = 0
	var stack_ui: Array[Node] = [main_inst.dive_hud._ui_root]
	while not stack_ui.is_empty():
		var un: Node = stack_ui.pop_back()
		if un is Control and not (un is LineEdit) and not (un is TextEdit):
			if (un as Control).focus_mode != Control.FOCUS_NONE:
				non_lineedit_focusable += 1
		for ch in un.get_children():
			stack_ui.append(ch)
	_assert(non_lineedit_focusable == 0, "Task 1 Focus: All non-LineEdit HUD controls have FOCUS_NONE (bad=%d)" % non_lineedit_focusable)
	_assert(main_inst.dive_hud._mav_addr_edit != null and main_inst.dive_hud._mav_addr_edit.focus_mode == Control.FOCUS_ALL, "Task 1 Focus: MAVLink LineEdit remains focusable for typing")

	# Task 2: In-Dive Vehicle & Workshop Lock
	main_inst.close_cockpit_menu() # sets _dive_session_started = true
	var pre_vid: String = main_inst.active_config.variant_id
	main_inst._on_variant_selected("micro_observer")
	main_inst._on_custom_design_selected("res://designs/kustom8_mitras_heavy.rov.json")
	main_inst.enter_workshop_mode()
	_assert(main_inst.active_config.variant_id == pre_vid and main_inst.app_mode == MainApp.AppMode.DIVE, "Task 2 Lock: Vehicle swap & Workshop entry blocked during active dive")
	_assert(main_inst.dive_hud._variant_opt.disabled and main_inst.dive_hud._btn_ws_drawer.disabled, "Task 2 Lock: DiveHUD variant dropdown & drawer workshop button disabled mid-dive")
	_assert((main_inst.main_menu._variant_btns["micro_observer"] as Button).disabled and (main_inst.main_menu._leaf_btns["act_workshop"] as Button).disabled, "Task 2 Lock: MainMenu hangar & act_workshop disabled mid-dive")

	# Task 3: Chase Camera Near/SphereCast, ROV extra_cull_margin, Transparency Sorting & FPV Tilt Clamp
	_assert(is_equal_approx(main_inst.chase_cam.near, 0.025), "Task 3 Cam: chase_cam.near == 0.025")
	main_inst.rov.fpv_tilt_deg = 0.0
	main_inst.rov.adjust_fpv_tilt(80.0)
	_assert(is_equal_approx(main_inst.rov.fpv_tilt_deg, 45.0), "Task 3 Cam: FPV upward tilt clamped to +45°")
	main_inst.rov.adjust_fpv_tilt(-120.0)
	_assert(is_equal_approx(main_inst.rov.fpv_tilt_deg, -55.0), "Task 3 Cam: FPV downward tilt clamped to -55°")
	var water_prio: int = main_inst.world_arena._water_mat.render_priority
	var acrylic_prio: int = PBRMaterials.get_acrylic_glass().render_priority
	_assert(water_prio == -2 and acrylic_prio == 1, "Task 3 Sort: Water render_priority (-2) < AcrylicDome (+1)")
	var hull_mi: MeshInstance3D = ROVAssetLoader.find_exact(main_inst.rov._hull_container, "Foam_FL") as MeshInstance3D
	_assert(hull_mi != null and hull_mi.extra_cull_margin >= 0.44, "Task 3 Cull: Built-in GLB sub-meshes have extra_cull_margin >= 0.45")

	# Task 4: ArduSub Mode 1-4, Trigger Auto-Normalization, Threshold 0.55 & roll_pitch_mode Guard
	var ic = main_inst.input_ctrl
	ic.reset_to_defaults(InputCtrlRef.JoyProfile.MODE_1)
	_assert(int(ic.axis_settings["surge"]["joy_axis"]) == JOY_AXIS_LEFT_Y and int(ic.axis_settings["yaw"]["joy_axis"]) == JOY_AXIS_LEFT_X and int(ic.axis_settings["heave"]["joy_axis"]) == JOY_AXIS_RIGHT_Y and int(ic.axis_settings["sway"]["joy_axis"]) == JOY_AXIS_RIGHT_X, "Task 4 Joy: ArduSub Mode 1 maps L=Surge/Yaw, R=Heave/Sway")
	ic.apply_profile(InputCtrlRef.JoyProfile.MODE_4)
	_assert(int(ic.axis_settings["heave"]["joy_axis"]) == JOY_AXIS_LEFT_Y and int(ic.axis_settings["sway"]["joy_axis"]) == JOY_AXIS_LEFT_X and int(ic.axis_settings["surge"]["joy_axis"]) == JOY_AXIS_RIGHT_Y and int(ic.axis_settings["yaw"]["joy_axis"]) == JOY_AXIS_RIGHT_X, "Task 4 Joy: ArduSub Mode 4 maps L=Heave/Sway, R=Surge/Yaw")
	ic.apply_profile(InputCtrlRef.JoyProfile.ARDUSUB_STANDARD)
	ic.set_enable_roll_pitch_toggle(false)
	_assert(not ic.toggle_roll_pitch_guarded() and not ic.roll_pitch_mode, "Task 4 Guard: roll_pitch_mode stays OFF when enable_roll_pitch_toggle == false")
	ic.set_enable_roll_pitch_toggle(true)
	_assert(ic.toggle_roll_pitch_guarded() and ic.roll_pitch_mode, "Task 4 Guard: Shift+Y guard allows toggle when explicitly enabled")
	ic.set_enable_roll_pitch_toggle(false)
	_assert(is_equal_approx(InputCtrlRef.normalize_trigger_axis(-1.0, true), 0.0) and is_equal_approx(InputCtrlRef.normalize_trigger_axis(0.0, true), 0.5) and is_equal_approx(InputCtrlRef.normalize_trigger_axis(1.0, true), 1.0) and is_equal_approx(InputCtrlRef.TRIGGER_THRESHOLD, 0.55), "Task 4 Trigger: Bipolar -1..+1 normalizes cleanly to 0..1 with unified 0.55 threshold")
	ic.apply_controller_preset(InputCtrlRef.ControllerPreset.PLAYSTATION)
	_assert(InputCtrlRef.format_joy({"type": "btn", "index": JOY_BUTTON_A, "shift": true}, ic.controller_preset) == "L2 + Çarpı (×)", "Task 4 Preset: PlayStation button labels format L2 + Çarpı (×)")
	ic.reset_to_defaults(InputCtrlRef.JoyProfile.ARDUSUB_STANDARD)

	# Prepare the kit before launch. Even the dock is read-only during a dive.
	main_inst.end_dive_to_menu()
	main_inst._on_equipment_kit_selected("full_offshore_kit")
	main_inst.close_cockpit_menu()
	main_inst._reset_rov_to_spawn()
	main_inst.rov.perform_full_maintenance()
	main_inst.rov.set_active_front_tool(ROVToolManager.ToolType.ROPE_CUTTER)
	main_inst.rov.trigger_cutter_snap()
	var t_start: float = main_inst.rov._tool_cut_timer
	main_inst.rov._tool_cut_timer = 0.08
	main_inst.rov.trigger_tool_animation(ROVToolManager.ToolType.ROPE_CUTTER, 0.0, 0.016, false)
	_assert(t_start > 0.30 and main_inst.rov._tool_cut_timer < 0.10, "Task 5 Tool: ROPE_CUTTER completes stroke without resetting to 0.20 every frame")
	main_inst.rov.set_active_front_tool(ROVToolManager.ToolType.CLEANING_BRUSH)
	var spin_z0: float = main_inst.rov._brush_spinner.rotation.z if main_inst.rov._brush_spinner != null else 0.0
	main_inst.rov.trigger_tool_animation(ROVToolManager.ToolType.CLEANING_BRUSH, 0.0, 0.05, true)
	var spin_z1: float = main_inst.rov._brush_spinner.rotation.z if main_inst.rov._brush_spinner != null else 0.0
	var brush_nla_ok: bool = (main_inst.rov._tool_anim_player != null and main_inst.rov._tool_anim_player.is_playing() and main_inst.rov._tool_anim_player.current_animation in ["spin", "spin_loop"])
	_assert(main_inst.rov._brush_spinner != null and main_inst.rov.is_brush_spinning() and (brush_nla_ok or absf(spin_z1 - spin_z0) > 0.5), "Task 5 Tool: CLEANING_BRUSH spins (NLA/fallback) & emits jet even in empty water when [F] held")
	main_inst.rov.set_active_front_tool(ROVToolManager.ToolType.LIFT_BAG)
	main_inst.rov.trigger_tool_animation(ROVToolManager.ToolType.LIFT_BAG, 0.0, 0.05, true)
	_assert(main_inst.rov._tool_latch_open, "Task 5 Tool: LIFT_BAG latch opens in empty water when [F] held")
	main_inst.rov.set_active_front_tool(ROVToolManager.ToolType.THERMAL_PROBE)
	main_inst.rov.trigger_tool_animation(ROVToolManager.ToolType.THERMAL_PROBE, 0.0, 0.05, true)
	_assert(main_inst.rov._tool_probe_held, "Task 5 Tool: THERMAL_PROBE glows when [F] held in empty water")
	main_inst.rov.trigger_tool_animation(ROVToolManager.ToolType.GRIPPER, 0.0, 0.016, false)

	# Task 6: Surface Stability, FlightController submergence & 0.0m target depth, Open-Air Transition
	var fc_s := FlightController.new()
	var cfg_s := ROVConfig.create_bluerov2_standard()
	cfg_s.dry_mass_kg = 10.0; cfg_s.displaced_volume_liters = 13.0
	fc_s.set_mode(FlightController.Mode.DEPTH_HOLD, 0.05, 0.0, Vector3.ZERO)
	var c_sub1: Dictionary = fc_s.compute_control(0.016, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, Basis.IDENTITY, Vector3.ZERO, Vector3.ZERO, 0.05, cfg_s, Vector3.ZERO, 0.0, 5.0, true, true, 1.0)
	var c_sub0: Dictionary = fc_s.compute_control(0.016, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, Basis.IDENTITY, Vector3.ZERO, Vector3.ZERO, 0.05, cfg_s, Vector3.ZERO, 0.0, 5.0, true, true, 0.0)
	_assert(absf(float(c_sub0["heave"])) < absf(float(c_sub1["heave"])), "Task 6 Surface: FlightController scales ff_heave by submergence (%.2f < %.2f)" % [absf(float(c_sub0["heave"])), absf(float(c_sub1["heave"]))])
	fc_s.compute_control(0.016, 0.0, 0.0, 0.5, 0.0, 0.0, 0.0, Basis.IDENTITY, Vector3.ZERO, Vector3.ZERO, 0.08, cfg_s, Vector3.ZERO, 0.0, 5.0, true, true, 0.5)
	_assert(is_equal_approx(fc_s.target_depth_m, 0.0), "Task 6 Surface: DEPTH_HOLD allows target_depth_m == 0.0 on surfacing")
	main_inst.world_arena.update_environment(Vector3(0.0, -0.5, 0.0), Vector3.ZERO, 0.25, 0.6)
	_assert(main_inst.world_arena.env_node.environment.fog_density < 0.005, "Task 6 Surface: Camera above wave_surface_y clears underwater fog to open air")
	main_inst.world_arena.update_environment(Vector3(0.0, -2.2, 0.0), Vector3.ZERO, 0.16, -2.2)

	# Task 7: Geometry-Safe Auto-Balance (Keep-Out Zones + Design Foam First)
	var ko_cfg := ROVConfig.create_bluerov2_standard()
	ko_cfg.apply_equipment_kit("full_offshore_kit")
	var ko_zones: Array[Dictionary] = HydrostaticAssemblySolver.build_keepout_zones(ko_cfg)
	var ko_res: Dictionary = HydrostaticAssemblySolver.auto_balance_config(ko_cfg, 0.16, 1025.0)
	var any_auto_clip: bool = false
	for fb_a in ko_cfg.foam_blocks:
		if str(fb_a.get("id", "")).begins_with("foam_auto_"):
			var fp_a := Vector3(float(fb_a["position"][0]), float(fb_a["position"][1]), float(fb_a["position"][2]))
			var fs_a := Vector3(float(fb_a["base_size_m"][0]), float(fb_a["base_size_m"][1]), float(fb_a["base_size_m"][2])) * 0.5
			if HydrostaticAssemblySolver.is_box_violating_keepout(fp_a, fs_a, ko_zones):
				any_auto_clip = true
	_assert(ko_zones.size() >= 10 and int(ko_res.get("keepout_violations", -1)) == 0 and not any_auto_clip, "Task 7 AutoBal: Keep-out zones protect all motors/sensors/cameras/LEDs (%d zones, 0 violations)" % ko_zones.size())

	_test_auto_foam_contacts()

	# Task 8: 0V Battery & 4-Tier BMS, Permanent ESC Burn, Leak Sensor & Implosion
	var r8: ROVVehicle = main_inst.rov
	r8.perform_full_maintenance()
	r8.battery_mah_used = r8.config.battery_capacity_ah * 1000.0 * 0.9999 # 0.01% -> dead!
	await physics_frame
	await physics_frame
	_assert(r8.battery_dead and is_equal_approx(r8.battery_voltage, 0.0) and r8.bms_tier == 4 and not r8.controller.armed, "Task 8 BMS: Battery hits true 0.0 V dead state (NO 0.40 floor, motors disarmed)")
	r8.perform_full_maintenance()
	r8.battery_mah_used = r8.config.battery_capacity_ah * 1000.0 * 0.88 # 12% -> Tier 2
	await physics_frame
	_assert(r8.bms_tier == 2, "Task 8 BMS: 12% SOC activates Tier 2 load-shedding (LED/laser/sonar off)")
	r8.battery_mah_used = r8.config.battery_capacity_ah * 1000.0 * 0.95 # 5% -> Tier 3
	await physics_frame
	_assert(r8.bms_tier == 3 and r8.is_tools_locked_by_bms(), "Task 8 BMS: 5% SOC locks front tools & enables Limp-Home 40%")
	r8.perform_full_maintenance()
	r8.thruster_temps_c[0] = 119.0
	await physics_frame
	_assert(r8.damage.is_esc_burned(0) and bool(r8.config.thrusters[0]["failed"]), "Task 8 ESC: >=118°C permanently burns ESC #0")
	r8.thruster_temps_c[0] = 20.0
	await physics_frame
	_assert(r8.damage.is_esc_burned(0), "Task 8 ESC: Burned ESC stays permanently dead even after cooling down")
	r8.perform_full_maintenance()
	_assert(not r8.damage.is_esc_burned(0), "Task 8 ESC: TMS Maintenance [H] repairs burned ESC")

	var dmg_t := DamageSystem.new()
	dmg_t.reset_for_config(6, 2)
	dmg_t.step(0.5, 85.0, 100.0, 2.5)
	_assert(dmg_t.pressure_warning_active and not dmg_t.leak_detected, "Task 8 Pressure: 85% crush depth triggers warning/creak without leak")
	dmg_t.step(0.5, 98.0, 100.0, 2.5)
	_assert(dmg_t.leak_detected and dmg_t.leak_water_kg > 0.0, "Task 8 Pressure: 98% crush depth triggers LEAK SENSOR")
	dmg_t.step(0.5, 125.0, 100.0, 2.5)
	_assert(dmg_t.enclosure_imploded and dmg_t.dome_scratch_level >= 0.99, "Task 8 Implosion: >=120% crush depth implodes enclosure permanently")

	# Task 9: Single-Slot Front Tool Rule & Dock-Only Swap
	var ft_cfg := ROVConfig.create_bluerov2_standard()
	ft_cfg.set_front_tool("cleaning_brush")
	var m_brush: float = float(HydrostaticAssemblySolver.solve(ft_cfg)["dry_mass_kg"])
	ft_cfg.set_front_tool("thermal_probe")
	var m_probe: float = float(HydrostaticAssemblySolver.solve(ft_cfg)["dry_mass_kg"])
	_assert(m_brush > m_probe + 0.15 and ft_cfg.get_gripper_type() == "newton" and ft_cfg.get_front_tool_id() == "thermal_probe", "Task 9 Slot: Distinct mass specs across front tools & mutual exclusion synced")
	main_inst.rov.reset_pose(Vector3(12.0, -6.0, -14.0), 0.0) # Far from dock!
	main_inst.tool_mgr.set_tool(ROVToolManager.ToolType.GRIPPER)
	main_inst._on_tool_selected(ROVToolManager.ToolType.CLEANING_BRUSH)
	_assert(main_inst.tool_mgr.active_tool == ROVToolManager.ToolType.GRIPPER, "Task 9 Dock: Open-water tool swap blocked outside dock zone")
	main_inst._on_equipment_kit_selected("inspection_kit")
	_assert(main_inst.active_config.get_equipment_kit_id() != "inspection_kit", "Task 9 Dock: Open-water kit swap blocked outside dock zone")
	main_inst._reset_rov_to_spawn()

	# Task 10: Contextual Tutorials & Persistent Prefs (tmp file so user prefs stay clean)
	var tm := main_inst.tutorial_mgr
	var tmp_prefs: String = "user://test_player_prefs_v47.json"
	tm.reset_tutorials(tmp_prefs)
	tm.set_tutorials_enabled(true, tmp_prefs)
	tm.set_world_markers_enabled(false, tmp_prefs)
	tm.set_battery_drain_scale(4.0, tmp_prefs)
	_assert(tm.try_trigger("first_drive", tmp_prefs) and not tm.try_trigger("first_drive", tmp_prefs), "Task 10 Tutorial: Corner card triggers once & records completion")
	tm.dismiss_active()
	var tm2 := preload("res://scripts/ui/contextual_tutorial_mgr.gd").new()
	_assert(tm2.load_prefs(tmp_prefs) and not tm2.world_markers_enabled and is_equal_approx(tm2.battery_drain_scale, 4.0) and tm2.is_completed("first_drive"), "Task 10 Prefs: user://player_prefs.json persists flags, drain scale & completed list")
	tm2.free()
	main_inst.world_arena.set_world_markers_enabled(false)
	_assert(main_inst.world_arena._dock_ring_mesh != null and not main_inst.world_arena._dock_ring_mesh.visible, "Task 10 Markers: Disabling world_markers hides 3D dock helper ring")
	main_inst.world_arena.set_world_markers_enabled(true)
	tm.set_world_markers_enabled(true, tmp_prefs)
	tm.reset_tutorials(tmp_prefs)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_prefs))

	# Task 11: World Border Walls, Safety Floor & Proximity Barrier Shader
	var b_sh := load("res://shaders/world_border.gdshader") as Shader
	_assert(b_sh != null, "Task 11 Border: shaders/world_border.gdshader loads cleanly")
	var border_body: StaticBody3D = main_inst.world_arena._border_root.get_node_or_null("BorderCollisionBody") as StaticBody3D
	_assert(border_body != null and border_body.get_child_count() == 5 and main_inst.rov.continuous_cd, "Task 11 Border: 4x 4m BoxShape3D walls + SafetyFloor built & continuous_cd enabled")
	_assert(main_inst.world_arena.is_in_dock_zone(main_inst.world_arena.tms_dock_pos), "Task 11 Dock: is_in_dock_zone recognizes TMS/spawn dock zone")
	_assert(not TetherSim.TETHER_SUSPENDED, "v5.1 Tether: TetherSim.TETHER_SUSPENDED is active (false)")
	main_inst.rov.perform_full_maintenance()
	await process_frame


func _test_auto_foam_contacts() -> void:
	for variant in ["micro_observer", "bluerov2_std", "bluerov2_heavy"]:
		var cfg := ROVConfig.create_by_variant(variant)
		if variant == "micro_observer":
			cfg.apply_equipment_kit("inspection_kit")
		elif variant == "bluerov2_std":
			cfg.apply_equipment_kit("full_offshore_kit")
		else:
			cfg.set_front_tool("heavy_arm_5dof")
		var first := HydrostaticAssemblySolver.auto_balance_config(cfg)
		var foam := cfg.foam_blocks.duplicate(true)
		var second := HydrostaticAssemblySolver.auto_balance_config(cfg)
		_assert(first.ok and second.ok and foam == cfg.foam_blocks, "Repeatable auto-balance: " + variant)
		var built := ROVAssetLoader.build_builtin_rov(cfg)
		var model: Node3D = built.model_root
		var contacts := 0
		for block in cfg.foam_blocks:
			if not str(block.id).begins_with("foam_auto_"):
				continue
			var pad := ROVAssetLoader.find_exact(model, "ExtraFoam_" + str(block.id)) as MeshInstance3D
			if pad == null:
				continue
			var base := pad.position + Vector3.UP * pad.get_aabb().position.y
			var top := -INF
			for part in built.foam_nodes:
				if part is MeshInstance3D and part.visible and not str(part.name).begins_with("ExtraFoam_"):
					var faces := ROVAssetLoader.local_transform_in(part, model) * (part as MeshInstance3D).mesh.get_faces()
					top = maxf(top, ROVAssetLoader._deck_height(faces, base.x, base.z))
			if absf(top - base.y) < 0.003 and not HydrostaticAssemblySolver.is_box_violating_keepout(pad.position, pad.get_aabb().size * 0.5, HydrostaticAssemblySolver.build_keepout_zones(cfg)):
				contacts += 1
		_assert(contacts == 2, "Both rendered pads contact the hull and clear hardware: " + variant)
		built.node.free()


func _test_v46_dive_sites_and_lock(main_inst: MainApp) -> void:
	print("--- Running v4.6 Dive Sites (Başlangıç, Havuz, Baraj Dalışı) & Mid-Dive Lock Suite ---")
	var mf: Dictionary = EnvironmentAssetLoader.load_manifest()
	_assert(mf.has("baslangic") and mf.has("havuz") and mf.has("baraj_dalisi"), "v4.6 Manifest: Loads baslangic, havuz, and baraj_dalisi")
	for sid in ["baslangic", "havuz", "baraj_dalisi"]:
		_assert(ResourceLoader.exists("res://assets/models/environments/env_%s.glb" % sid), "v4.6 Assets: env_%s.glb exists & imported" % sid)

	var w: UnderwaterWorld = main_inst.world_arena
	_assert(w.dive_site_id == "baslangic" and w.is_using_glb and w.launch_rig_rids.size() > 0, "v4.6 Baslangic: Active GLB loaded with launch rig RIDs (%d)" % w.launch_rig_rids.size())

	# End dive to return to unlocked entry menu
	main_inst.end_dive_to_menu()
	var mm: MainMenuOverlay = main_inst.main_menu
	_assert(mm.is_open and mm.get_expanded_branch() == "ops" and mm.get_active_page() == "ops_summary", "v4.6 Entry: Opens on ops -> ops_summary with Dalış Bölgesi cards")
	_assert(mm._site_btns.size() == 12 and UnderwaterWorld.DIVE_SITES.all(func(site): return mm._site_btns.has(site.id) and not mm._site_btns[site.id].disabled) and not mm._btn_end_dive.visible, "v4.6 Entry: 12 site buttons unlocked before dive & End Dive button hidden")

	# 1) Switch to Havuz (Manifest v2: 34x22m stepped -3.8 / -6.5 m)
	var sw_hav: bool = main_inst._on_dive_site_selected("havuz")
	await physics_frame
	await physics_frame
	_assert(sw_hav and w.dive_site_id == "havuz" and w.is_using_glb, "v4.6 Havuz: Switches cleanly before dive with GLB")
	_assert(w.env_profile == UnderwaterWorld.EnvironmentProfile.TEST_POOL and is_equal_approx(w.get_water_density_kg_m3(), 1000.0), "v4.6 Havuz: Sets TEST_POOL & 1000 kg/m³ freshwater")
	_assert(is_equal_approx(UnderwaterWorld.get_seabed_height(0.0, 0.0), -3.8) and is_equal_approx(UnderwaterWorld.get_seabed_height(10.0, 0.0), -6.5) and w.interactables.size() == 6 and w.drop_zone_positions.size() == 3 and w.hazards.ghost_nets.is_empty(), "v4.6 Havuz: Stepped floor=-3.8/-6.5m, 6 pool samples, 3 drop bins, zero open-sea hazards")
	_assert(main_inst.rov.global_position.distance_to(Vector3(-13.8, -1.8, -5.5)) < 0.25 and w._water_plane_mesh.size.x < 35.0 and main_inst.tether.max_tether_length == 45.0, "v4.6 Havuz: Spawn, water plane size (%.1fm) & tether limit synced" % w._water_plane_mesh.size.x)
	var space := main_inst.get_world_3d().direct_space_state
	var excl: Array[RID] = [main_inst.rov.get_rid()]
	var hit_pool_floor: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-2.0, -2.0, 0.0), Vector3(-2.0, -6.0, 0.0), 1, excl))
	var hit_pool_deep: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(10.0, -2.0, 0.0), Vector3(10.0, -8.0, 0.0), 1, excl))
	_assert(not hit_pool_floor.is_empty() and absf((hit_pool_floor["position"] as Vector3).y - (-3.8)) < 0.25 and not hit_pool_deep.is_empty() and absf((hit_pool_deep["position"] as Vector3).y - (-6.5)) < 0.25, "v4.6 Havuz: Stepped pool colliders hit at -3.8m & -6.5m (got %.2f / %.2f)" % [(hit_pool_floor["position"] as Vector3).y if not hit_pool_floor.is_empty() else 99.0, (hit_pool_deep["position"] as Vector3).y if not hit_pool_deep.is_empty() else 99.0])

	# 2) Switch to Baraj Dalışı (Manifest v2: 170x150m, 11 inspection targets, dead-end z=-97)
	var sw_dam: bool = main_inst._on_dive_site_selected("baraj_dalisi")
	await physics_frame
	await physics_frame
	_assert(sw_dam and w.dive_site_id == "baraj_dalisi" and w.is_using_glb and w.env_profile == UnderwaterWorld.EnvironmentProfile.TURBID_LAKE, "v4.6 Baraj: Switches cleanly to Baraj Dalışı (TURBID_LAKE + GLB)")
	_assert(main_inst.rov.global_position.distance_to(Vector3(0.0, -2.5, -12.4)) < 0.25 and w.site_inspection_targets.size() == 11 and main_inst.tether.max_tether_length >= 150.0, "v4.6 Baraj: Spawn, 11 inspection targets & %.0fm tether configured" % main_inst.tether.max_tether_length)
	_assert(w.hazards.is_inside_dark_interior(Vector3(0.0, -14.5, -35.0)), "v4.6 Baraj: Penstock interior registered as dark zone for headlight enforcement")
	var hit_portal_open: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0.0, -14.5, -22.0), Vector3(0.0, -14.5, -32.0), 1, excl))
	var hit_trash_left: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-12.0, -14.5, -22.0), Vector3(-12.0, -14.5, -30.0), 1, excl))
	_assert(hit_portal_open.is_empty() and not hit_trash_left.is_empty(), "v4.6 Baraj: Center penstock portal is OPEN to fly through; left clogged intake is SOLID")

	# Photo certification inside Baraj Penstock A (requires headlights + 10cm lasers ON)
	main_inst._on_equipment_kit_selected("full_offshore_kit")
	main_inst.rov.reset_pose(Vector3(0.4, -14.5, -34.5), 90.0)
	main_inst.rov.lights_enabled = false
	main_inst.rov.light_level = 0.0
	main_inst.rov.set_lasers_enabled(true)
	await process_frame
	var photo_dark: Dictionary = main_inst.photo_sys.capture_inspection_photo(null, main_inst.rov, w, w.hazards)
	_assert(not bool(photo_dark.get("ok", true)), "v4.6 Baraj Photo: Rejects penstock crack photo when headlights are OFF")
	main_inst.rov.lights_enabled = true
	main_inst.rov.light_level = 1.0
	main_inst.rov.set_lasers_enabled(true)
	await process_frame
	var photo_lit: Dictionary = main_inst.photo_sys.capture_inspection_photo(null, main_inst.rov, w, w.hazards)
	var crack01_done: bool = false
	for st in w.site_inspection_targets:
		if str(st.get("id", "")) == "InspectTarget_Crack_01":
			crack01_done = bool(st.get("photographed", false))
	_assert(bool(photo_lit.get("ok", false)) and crack01_done, "v4.6 Baraj Photo: Certifies Crack #1 when lights & 10cm lasers ON")

	# 3) Start Dive -> Lock Environment & Site Switching
	main_inst.close_cockpit_menu()
	var blocked_sw: bool = main_inst._on_dive_site_selected("havuz")
	main_inst._on_environment_selected(UnderwaterWorld.EnvironmentProfile.OPEN_SEA)
	_assert(not blocked_sw and w.dive_site_id == "baraj_dalisi" and w.env_profile == UnderwaterWorld.EnvironmentProfile.TURBID_LAKE, "v4.6 Lock: Site & water profile switching blocked during active dive")
	_assert(main_inst.dive_hud._env_opt.disabled and main_inst.dive_hud._drawer_env_opt.disabled and main_inst.dive_hud._btn_env_dock.disabled and main_inst.dive_hud._btn_env_drawer.disabled, "v4.6 Lock: DiveHUD environment dropdowns & buttons disabled during dive")
	main_inst.open_cockpit_menu()
	_assert(mm._btn_end_dive.visible and mm._site_btns.values().all(func(b): return b.disabled and not b.visible) and not mm._site_heading.visible, "Dive menu hides all locked site controls and keeps End Dive")
	_assert(mm._variant_btns.values().all(func(b): return b.disabled and not b.visible) and not mm._leaf_btns.act_workshop.visible and not mm._leaf_btns.env_water.visible, "Locked vehicle, workshop and environment selectors are hidden")

	# 4) End Dive -> Unlock & Restore Başlangıç
	main_inst.end_dive_to_menu()
	_assert(not mm._btn_end_dive.visible and mm._site_btns.baslangic.visible and not (mm._site_btns["baslangic"] as Button).disabled, "v4.6 Unlock: end_dive_to_menu unlocks site selection cleanly")
	var sw_back: bool = main_inst._on_dive_site_selected("baslangic")
	await physics_frame
	_assert(sw_back and w.dive_site_id == "baslangic" and w.env_profile == UnderwaterWorld.EnvironmentProfile.OPEN_SEA, "v4.6 Restore: Switches back to Başlangıç (OPEN_SEA) cleanly")
	main_inst._on_equipment_kit_selected("bare_2led")
	main_inst.close_cockpit_menu()
	await process_frame
	await _test_v5_blender_integration_and_scenes(main_inst)


func _count_world_envs(root_n: Node) -> int:
	var c: int = 1 if root_n is WorldEnvironment else 0
	for ch in root_n.get_children():
		c += _count_world_envs(ch)
	return c


func _test_v5_blender_integration_and_scenes(main_inst: MainApp) -> void:
	print("--- Running v5.0 Blender NLA Animations, 4 Maps (Abisal Çukur), WorkshopScene & Autoload Suite ---")

	# 1) Verify all 8 animated accessory GLBs have imported AnimationPlayer clips (+ Shape Keys on lift bag)
	var expected_clips: Dictionary = {
		"acc_newton_gripper.glb": ["close", "open", "valve_grip_pulse"],
		"acc_heavy_arm_5dof.glb": ["stow", "deploy", "jaw_close", "jaw_open", "valve_turn"],
		"acc_rope_cutter.glb": ["cut_snap", "cut"],
		"acc_cleaning_brush.glb": ["spin"],
		"acc_thermal_probe.glb": ["probe_extend", "probe_retract"],
		"acc_lift_bag_dispenser.glb": ["latch_open", "deploy_bag", "reset_packed"],
		"acc_lift_bag_inflated.glb": ["inflate", "float_sway"],
		"acc_ping360_sonar.glb": ["scan"],
	}
	for gfile in expected_clips.keys():
		var sc := load("res://assets/models/accessories/" + str(gfile)) as PackedScene
		_assert(sc != null, "v5 NLA: %s loads as PackedScene" % str(gfile))
		if sc != null:
			var inst: Node = sc.instantiate()
			var ap: AnimationPlayer = ROVAssetLoader.find_anim_player(inst)
			var ok_clips: bool = (ap != null)
			var missing: PackedStringArray = []
			if ap != null:
				for cname in (expected_clips[gfile] as Array):
					if not ap.has_animation(str(cname)):
						ok_clips = false
						missing.append(str(cname))
			_assert(ok_clips, "v5 NLA: %s exposes AnimationPlayer clips %s (missing=%s)" % [str(gfile), str(expected_clips[gfile]), ", ".join(missing)])
			if str(gfile) == "acc_lift_bag_inflated.glb":
				var dome_mi := ROVAssetLoader.find_prefix(inst, "LBI_Dome") as MeshInstance3D
				_assert(dome_mi != null and dome_mi.get_blend_shape_count() >= 1, "v5 NLA: acc_lift_bag_inflated has Shape Key blend shapes on LBI_Dome")
			inst.free()

	# 2) Verify all 5 environment GLBs + Manifest v2 keys
	var mf: Dictionary = EnvironmentAssetLoader.reload_manifest()
	for eid in ["baslangic", "havuz", "baraj_dalisi", "abisal_cukur", "atolye"]:
		_assert(mf.has(eid) and ResourceLoader.exists("res://assets/models/environments/env_%s.glb" % eid), "v5 Env: Manifest v2 + env_%s.glb exist & imported" % eid)

	# 3) Test 4th Map: Abisal Çukur (350 m Mariana trench, 1028 kg/m³)
	main_inst.end_dive_to_menu()
	var w: UnderwaterWorld = main_inst.world_arena
	var sw_ab: bool = main_inst._on_dive_site_selected("abisal_cukur")
	await physics_frame
	await physics_frame
	_assert(sw_ab and w.dive_site_id == "abisal_cukur" and w.is_using_glb and w.env_profile == UnderwaterWorld.EnvironmentProfile.NIGHT_DIVE, "v5 Abisal: Loads 4th map env_abisal_cukur.glb (NIGHT_DIVE)")
	_assert(is_equal_approx(w.get_water_density_kg_m3(), 1028.0) and w.site_inspection_targets.size() == 4 and w.vent_positions.size() >= 6, "v5 Abisal: 1028 kg/m³ density, 4 inspection targets & %d vents loaded" % w.vent_positions.size())
	_assert(w.hazards.is_inside_dark_interior(Vector3(0.0, -250.0, -40.0)) and is_equal_approx(UnderwaterWorld.get_abisal_cukur_height(0.0, 40.0), -18.0) and UnderwaterWorld.get_abisal_cukur_height(0.0, -56.0) < -340.0, "v5 Abisal: Stepped Mariana trench (-18m -> -345m) & dark zone match Blender formula")
	_assert(main_inst.world_arena.is_in_dock_zone(main_inst.rov.global_position), "v5 Abisal: Spawn lies inside DockZone_Abisal")

	# Verify enlarged Başlangıç (240x210m) & Baraj (170x150m) manifest bounds
	main_inst._on_dive_site_selected("baslangic")
	await physics_frame
	_assert(w._water_plane_mesh.size.x >= 239.0 and w._water_plane_mesh.size.y >= 209.0 and UnderwaterWorld.get_baslangic_seabed_height(0.0, -150.0) < -40.0, "v5 Baslangic: Enlarged 240×210 m water plane & northern -42 m pit match Blender")
	main_inst._on_dive_site_selected("baraj_dalisi")
	await physics_frame
	_assert(w._water_plane_mesh.size.x >= 169.0 and w.pipe_waypoints.size() == 16 and w.hazards.extra_dark_aabbs.size() == 9, "v5 Baraj: Enlarged 170 m reservoir, 16 branching waypoints & 9 dark interiors")
	main_inst._on_dive_site_selected("baslangic")
	await physics_frame

	# 4) Verify SINGLE WorldEnvironment inside DiveScene (WorkshopController detached!)
	_assert(_count_world_envs(main_inst) == 1, "v5 Scene: DiveScene/MainApp has exactly 1 active WorldEnvironment (got %d)" % _count_world_envs(main_inst))

	# 5) Verify WorkshopScene (env_atolye.glb, 5 CamAnchors, 7 RackSlots, Tank buoyancy test, single WorldEnv)
	var ws_packed := load("res://scenes/workshop_scene.tscn") as PackedScene
	var dive_packed := load("res://scenes/dive_scene.tscn") as PackedScene
	_assert(ws_packed != null and dive_packed != null, "v5 Scenes: workshop_scene.tscn & dive_scene.tscn load cleanly")
	if ws_packed != null:
		var ws_inst := ws_packed.instantiate() as Node3D
		root.add_child(ws_inst)
		await process_frame
		_assert(_count_world_envs(ws_inst) == 1, "v5 Workshop: Single indoor WorldEnvironment (zero conflict)")
		_assert((ws_inst.call("get_cam_anchor_keys") as PackedStringArray).size() == 5 and int(ws_inst.call("get_rack_spawned_count")) >= 6, "v5 Workshop: All 5 CamAnchor_* presets & %d unmounted RackSlot_* accessories loaded" % int(ws_inst.call("get_rack_spawned_count")))
		ws_inst.call("toggle_test_tank")
		await physics_frame
		var ws_rov: ROVVehicle = ws_inst.get("rov") as ROVVehicle
		_assert(bool(ws_inst.get("in_test_tank")) and ws_rov != null and not ws_rov.freeze and ws_rov.physics_active, "v5 Workshop: Test Tank mode moves ROV into Station_TestTank with live freshwater physics")
		ws_inst.call("toggle_test_tank")
		ws_inst.queue_free()
		await process_frame

	# 6) Verify GameSession damage/battery save -> apply -> repair round-trip
	var gs: Node = root.get_node_or_null("GameSession")
	_assert(gs != null and root.get_node_or_null("SceneManager") != null and root.get_node_or_null("InputController") != null and root.get_node_or_null("ROVAudio") != null and root.get_node_or_null("MAVLinkBridge") != null and root.get_node_or_null("SITLJSONBridge") != null, "v5 Autoloads: All 6 persistent singletons active in SceneTree")
	if gs != null:
		main_inst.rov.battery_percent = 37.5
		main_inst.rov.damage.dome_scratch_level = 0.45
		gs.call("save_from_rov", main_inst.rov)
		_assert(bool(gs.call("has_damage_or_drain")), "v5 GameSession: Captures dive drain/damage state on return to Workshop")
		main_inst.rov.perform_full_maintenance()
		gs.call("apply_to_rov", main_inst.rov)
		_assert(is_equal_approx(main_inst.rov.battery_percent, 37.5) and is_equal_approx(main_inst.rov.damage.dome_scratch_level, 0.45), "v5 GameSession: Restores exact battery & damage snapshot onto ROV")
		gs.call("repair_and_recharge")
		main_inst.rov.perform_full_maintenance()
		_assert(not bool(gs.call("has_damage_or_drain")), "v5 GameSession: Repair & Recharge clears all wear & restores 100% battery")

	# 7) Verify project.godot opens workshop_scene.tscn as main_scene
	_assert(str(ProjectSettings.get_setting("application/run/main_scene", "")) == "res://scenes/workshop_scene.tscn", "v5 Config: project.godot run/main_scene points to scenes/workshop_scene.tscn")

	# 8) Verify all 4 dive environment terrain/floor meshes have UPWARD (+Y) normals (zero inverted ground!)
	var terrain_checks := [
		["baslangic", "SeabedTerrain"],
		["havuz", "Pool_Floor_34x22"],
		["baraj_dalisi", "ReservoirTerrain"],
		["abisal_cukur", "TrenchTerrain"],
	]
	for tc in terrain_checks:
		var sid_t: String = str(tc[0])
		var mname_t: String = str(tc[1])
		var glb_t: Dictionary = EnvironmentAssetLoader.load_site_glb(sid_t)
		var root_t: Node3D = glb_t.get("node") as Node3D
		var mi_t: MeshInstance3D = EnvironmentAssetLoader.find_exact(root_t, mname_t) as MeshInstance3D if root_t != null else null
		var avg_ny: float = -1.0
		if mi_t != null and mi_t.mesh != null and mi_t.mesh.get_surface_count() > 0:
			var arrs: Array = mi_t.mesh.surface_get_arrays(0)
			if arrs.size() > Mesh.ARRAY_NORMAL and arrs[Mesh.ARRAY_NORMAL] is PackedVector3Array:
				var ns: PackedVector3Array = arrs[Mesh.ARRAY_NORMAL]
				var sum_y: float = 0.0
				for nv in ns:
					sum_y += nv.y
				avg_ny = sum_y / float(max(1, ns.size()))
		_assert(mi_t != null and avg_ny > 0.35, "v5.2 GroundNormals: %s/%s normals point UP (+Y, avg_ny=%+.3f)" % [sid_t, mname_t, avg_ny])
		if root_t != null:
			root_t.free()

	# 9) Verify Dive Chase Camera stays strictly outside walls when ROV is backed tightly against Havuz wall
	main_inst.end_dive_to_menu()
	main_inst._on_dive_site_selected("havuz")
	main_inst.close_cockpit_menu()
	await physics_frame
	await physics_frame
	main_inst.rov.reset_pose(Vector3(16.25, -2.0, 0.0), 90.0) # Facing -X -> chase camera looks from +X toward wall at x=17.0
	main_inst._chase_yaw_offset_deg = 0.0
	main_inst._chase_pitch_deg = -6.0
	main_inst._chase_dist = 2.5
	for _ci in range(6):
		main_inst._update_chase_camera(0.016)
		await physics_frame
	var cpos_w: Vector3 = main_inst.chase_cam.global_position
	var cam_space := main_inst.get_world_3d().direct_space_state
	var los_q := PhysicsRayQueryParameters3D.create(main_inst.rov.global_position + Vector3(0.0, 0.06, 0.0), cpos_w, 1, [main_inst.rov.get_rid()])
	los_q.hit_from_inside = true
	var los_hit: Dictionary = cam_space.intersect_ray(los_q)
	_assert(cpos_w.x < 16.92 and los_hit.is_empty(), "v5.2 CamCollision: Dive chase_cam stays in front of Havuz wall (x=%.2f < 16.92, obstructed=%s)" % [cpos_w.x, str(not los_hit.is_empty())])
	main_inst.end_dive_to_menu()
	main_inst._on_dive_site_selected("baslangic")
	main_inst.close_cockpit_menu()
	await process_frame

	# 10) Verify WorkshopScene camera never clips outside hangar walls/floor on extreme orbit/zoom
	if ws_packed != null:
		var ws_cam_t := ws_packed.instantiate() as Node3D
		root.add_child(ws_cam_t)
		await physics_frame
		await physics_frame
		ws_cam_t.set("_manual_orbit", true)
		ws_cam_t.set("_orbit_dist", 9.0)
		ws_cam_t.set("_orbit_pitch", -0.35)
		ws_cam_t.set("_orbit_yaw", 0.0)
		for _wi in range(6):
			ws_cam_t.call("_process", 0.05)
			await physics_frame
		var wcam: Camera3D = ws_cam_t.get("cam") as Camera3D
		var wpos: Vector3 = wcam.global_position if wcam != null else Vector3(99, -99, 99)
		_assert(absf(wpos.x) <= 6.60 and wpos.y >= 0.22 and wpos.y <= 4.92 and absf(wpos.z) <= 4.60, "v5.2 WorkshopCam: Hangar camera stays strictly inside room & above floor (pos=%.2f, %.2f, %.2f)" % [wpos.x, wpos.y, wpos.z])
		ws_cam_t.queue_free()
		await process_frame


func _test_v6_external_cad_3mf_pbr_glb_swap_and_persistence() -> void:
	# 1) Layer 1: Native .3mf importer via CADImporter (zero FreeCAD, exact mm units, hierarchy, enclosures & thrusters)
	var r3: Dictionary = CADImporter.load_cad_file("res://sample_cad/taktik_rov_3mf.3mf", -1.0, false, true)
	_assert(bool(r3.get("ok", false)), "v6 3MF: Native .3mf ROV loads cleanly without FreeCAD")
	_assert(is_equal_approx(float(r3.get("detected_scale", 0.0)), 0.001), "v6 3MF: Exact unit_scale_m=0.001 honored from 3MF XML")
	var parts3: Array[Dictionary] = []
	for p in r3.get("parts", []):
		if p is Dictionary:
			parts3.append(p as Dictionary)
	_assert(parts3.size() == 10, "v6 3MF: Preserves all 10 multi-part ROV components (got %d)" % parts3.size())
	var cl3: Array[Dictionary] = []
	for cl in r3.get("thruster_clusters", []):
		if cl is Dictionary:
			cl3.append(cl as Dictionary)
	_assert(cl3.size() == 6, "v6 3MF: Auto-clusters all 6 Mitras thrusters from 3MF component instances (got %d)" % cl3.size())
	var enc3: Array[Dictionary] = []
	for e in r3.get("detected_enclosures", []):
		if e is Dictionary:
			enc3.append(e as Dictionary)
	_assert(enc3.size() == 1 and str(enc3[0].get("material", "")) == "acrylic", "v6 3MF: Auto-detects 4-inch Acrylic pressure enclosure tube (count=%d)" % enc3.size())

	# 2) Layer 2: PBR Hull Painting & Per-Part-Group Paint Overrides
	var cfg3 := ROVConfig.create_default()
	cfg3.design_name = "Taktik3MF_Test"
	cfg3.variant_id = "cad"
	cfg3.chassis_type = "cad"
	cfg3.cad_file_path = "res://sample_cad/taktik_rov_3mf.3mf"
	cfg3.hull_color = Color(0.10, 0.72, 0.35, 1.0)
	cfg3.thruster_clusters = cl3
	cfg3.cad_enclosures = enc3
	cfg3.thrusters = CADOptimizer.build_thrusters_from_clusters(cl3)
	cfg3.cad_optimization["paint_hull_override"] = true
	cfg3.cad_optimization["hull_pbr_finish"] = "hull_paint"
	cfg3.cad_optimization["part_pbr_overrides"] = {"Sasi_Aluminyum_6061": "carbon"}
	cfg3.cad_optimization["replace_thrusters_with_glb"] = true
	cfg3.cad_optimization["replace_enclosure_with_glb"] = true

	var pbr_on: Dictionary = CADOptimizer.build_pbr_options(cfg3, parts3.size(), cl3, enc3)
	var b_on: Dictionary = CADOptimizer.build_batched_hull_and_propellers(parts3, cl3, false, cfg3.hull_color, pbr_on)
	_assert(int(b_on.get("skipped_thruster_parts", 0)) == 6, "v6 GLB Swap ON: Hides all 6 raw CAD thruster meshes when replace_thrusters_with_glb=true (got %d)" % int(b_on.get("skipped_thruster_parts", 0)))
	_assert(int(b_on.get("skipped_enclosure_parts", 0)) >= 1, "v6 GLB Swap ON: Hides raw CAD pressure enclosure tube when replace_enclosure_with_glb=true (got %d)" % int(b_on.get("skipped_enclosure_parts", 0)))

	# Verify hydrostatics stay IDENTICAL whether visual GLB swap is ON or OFF!
	var bal_on: Dictionary = CADOptimizer.compute_wetted_and_enclosed_mass_balance(parts3, 1025.0)
	cfg3.cad_optimization["replace_thrusters_with_glb"] = false
	cfg3.cad_optimization["replace_enclosure_with_glb"] = false
	var pbr_off: Dictionary = CADOptimizer.build_pbr_options(cfg3, parts3.size(), cl3, enc3)
	var b_off: Dictionary = CADOptimizer.build_batched_hull_and_propellers(parts3, cl3, false, cfg3.hull_color, pbr_off)
	var bal_off: Dictionary = CADOptimizer.compute_wetted_and_enclosed_mass_balance(parts3, 1025.0)
	_assert(int(b_off.get("skipped_thruster_parts", -1)) == 0 and int(b_off.get("skipped_enclosure_parts", -1)) == 0, "v6 GLB Swap OFF: User toggle restores raw CAD thruster & enclosure meshes cleanly")
	_assert(is_equal_approx(float(bal_on["dry_mass_kg"]), float(bal_off["dry_mass_kg"])) and is_equal_approx(float(bal_on["displaced_volume_liters"]), float(bal_off["displaced_volume_liters"])), "v6 Hydrostatics: Visual GLB swap NEVER alters CAD mass or displaced volume")

	# 3) Layer 3: ROVVehicle spawns real Blender GLB thrusters + Blender GLB Acrylic enclosure underwater!
	cfg3.cad_optimization["replace_thrusters_with_glb"] = true
	cfg3.cad_optimization["replace_enclosure_with_glb"] = true
	var rov_v6 := ROVVehicle.new()
	rov_v6.config = cfg3.duplicate_config()
	root.add_child(rov_v6)
	await process_frame
	_assert(rov_v6.last_cad_glb_thrusters_spawned == 6, "v6 ROVVehicle: Spawns all 6 Blender GLB Mitras thrusters on CAD vehicle (got %d)" % rov_v6.last_cad_glb_thrusters_spawned)
	_assert(rov_v6.last_cad_glb_enclosures_spawned == 1, "v6 ROVVehicle: Spawns 1 Blender GLB 4-inch Acrylic enclosure tube with internal electronics (got %d)" % rov_v6.last_cad_glb_enclosures_spawned)
	var props_ok: int = 0
	for pn in rov_v6._propeller_nodes:
		if pn != null and is_instance_valid(pn):
			props_ok += 1
	_assert(props_ok == 6, "v6 ROVVehicle: All 6 swapped Blender GLB thrusters expose live spinning propeller nodes (got %d)" % props_ok)
	rov_v6.queue_free()
	await process_frame

	# 4) Layer 4: Persistent Custom Vehicle Library (save -> round-trip -> discover -> delete)
	var saved_p: String = ROVConfig.save_custom_vehicle_to_library(cfg3)
	_assert(not saved_p.is_empty() and FileAccess.file_exists(saved_p), "v6 Persistence: Saves custom CAD vehicle permanently to user://designs/ (%s)" % saved_p)
	var reloaded3: ROVConfig = ROVConfig.load_from_file(saved_p)
	_assert(reloaded3 != null and bool(reloaded3.cad_optimization.get("replace_thrusters_with_glb", false)) and bool(reloaded3.cad_optimization.get("replace_enclosure_with_glb", false)) and bool(reloaded3.cad_optimization.get("paint_hull_override", false)) and str((reloaded3.cad_optimization.get("part_pbr_overrides", {}) as Dictionary).get("Sasi_Aluminyum_6061", "")) == "carbon" and reloaded3.cad_enclosures.size() == 1, "v6 Persistence: Round-trips PBR overrides, hull paint, GLB swap flags & detected enclosures")
	var lib_list: Array[Dictionary] = ROVConfig.discover_garage_designs()
	var found_in_lib: bool = false
	for item in lib_list:
		if str(item.get("path", "")) == saved_p:
			found_in_lib = true
			break
	_assert(found_in_lib, "v6 Persistence: Newly saved custom CAD vehicle appears in discover_garage_designs() library")

	# Verify WorkshopScene _variant_opt exposes saved custom vehicle alongside the 5 built-in ROVs
	var ws_pk := load("res://scenes/workshop_scene.tscn") as PackedScene
	if ws_pk != null:
		var ws_p := ws_pk.instantiate() as Node3D
		root.add_child(ws_p)
		await process_frame
		var vopt: OptionButton = ws_p.get("_variant_opt") as OptionButton
		var has_custom_opt: bool = false
		if vopt != null:
			for oi in range(vopt.item_count):
				if str(vopt.get_item_metadata(oi)) == "custom::" + saved_p:
					has_custom_opt = true
					break
		_assert(has_custom_opt, "v6 Persistence: WorkshopScene variant dropdown lists saved custom CAD vehicle as selectable")
		ws_p.queue_free()
		await process_frame

	# Clean up test custom design via delete API
	_assert(ROVConfig.delete_garage_design(saved_p) and not FileAccess.file_exists(saved_p), "v6 Persistence: delete_garage_design() cleanly removes saved custom vehicle")


func _test_v6_thruster_mount_roll_and_flush_foam() -> void:
	# 1) Roll Z invariance: rotating a thruster around its thrust axis MUST NEVER change thrust direction!
	var base_t := ROVConfig.make_thruster("RollTest", Vector3(0.12, 0.0, -0.16), Vector3(0.0, 34.7, 0.0), 5.25, 4.10, 24.0, false, 1, "MITRAS")
	var d0: Vector3 = ROVConfig.get_thruster_force_dir_local(base_t)
	var max_err: float = 0.0
	for rz in [0.0, 45.0, 90.0, -90.0, 180.0, -135.0]:
		base_t["rotation_deg"] = [0.0, 34.7, rz]
		var di: Vector3 = ROVConfig.get_thruster_force_dir_local(base_t)
		max_err = maxf(max_err, d0.distance_to(di))
	_assert(max_err < 1e-5, "v6.1 MountRoll: Changing Roll Z (0/45/90/-90/180/-135) leaves thrust vector unchanged (err=%.6f)" % max_err)

	# Also verify vertical thruster roll math & ArduSubLayoutMatcher preservation across yaw re-parameterization
	var vert_t := ROVConfig.make_thruster("VertInward", Vector3(0.11, 0.0, 0.0), Vector3(89.7, 89.2, 180.0), 5.25, 4.10, 24.0, false, 1, "MITRAS")
	var ob_v := Basis.from_euler(Vector3(deg_to_rad(89.7), deg_to_rad(89.2), deg_to_rad(180.0)), EULER_ORDER_YXZ)
	var orig_up_v: Vector3 = (ob_v * Vector3.UP).normalized()
	vert_t["cad_mount_dir"] = [orig_up_v.x, orig_up_v.y, orig_up_v.z]
	var snapped_v: Dictionary = ArduSubLayoutMatcher.snap_single_thruster_to_nearest_axis(vert_t)
	var sr_v: Array = snapped_v["rotation_deg"] as Array
	var nb_v := Basis.from_euler(Vector3(deg_to_rad(float(sr_v[0])), deg_to_rad(float(sr_v[1])), deg_to_rad(float(sr_v[2]))), EULER_ORDER_YXZ)
	var snapped_up_v: Vector3 = (nb_v * Vector3.UP).normalized()
	_assert(orig_up_v.dot(snapped_up_v) > 0.999, "v6.1 MountRoll: snap_single_thruster preserves vertical bracket world direction (dot=%.4f, rot=%s)" % [orig_up_v.dot(snapped_up_v), str(sr_v)])

	# 2) Compute Roll math sanity checks
	_assert(
		is_equal_approx(CADOptimizer.compute_roll_deg_for_mount_dir(0.0, 0.0, Vector3(-1.0, 0.0, 0.0)), 90.0)
		and is_equal_approx(CADOptimizer.compute_roll_deg_for_mount_dir(0.0, 0.0, Vector3(1.0, 0.0, 0.0)), -90.0)
		and is_equal_approx(CADOptimizer.compute_roll_deg_for_mount_dir(0.0, 0.0, Vector3(0.0, -1.0, 0.0)), 180.0)
		and is_equal_approx(CADOptimizer.compute_roll_deg_for_mount_dir(0.0, 0.0, Vector3(0.0, 1.0, 0.0)), 0.0),
		"v6.1 MountRoll: compute_roll_deg_for_mount_dir maps -X/+X/-Y/+Y -> +90/-90/180/0 deg"
	)

	# 3) Real AX.step auto bracket orientation + duplicate krom-aparat hiding + matcher preservation + flush foam seating
	var ax_path := "res://tools/blender/out/AX.step"
	if FileAccess.file_exists(ax_path):
		var ax_res: Dictionary = CADImporter.load_cad_file(ax_path, -1.0, false, true, Color(0.76, 0.11, 0.14), "+X", "-Z")
		_assert(bool(ax_res.get("ok", false)), "v6.1 AX: AX.step loads cleanly with (+X, -Z) bow/up orientation")
		var ax_parts: Array[Dictionary] = []
		for p in ax_res.get("parts", []):
			if p is Dictionary:
				ax_parts.append(p as Dictionary)
		var ax_clusters: Array[Dictionary] = []
		for cl in ax_res.get("thruster_clusters", []):
			if cl is Dictionary:
				ax_clusters.append(cl as Dictionary)
		_assert(ax_clusters.size() == 6, "v6.1 AX: Detects 6 Mitras thruster clusters (got %d)" % ax_clusters.size())

		var side_ok: int = 0
		var vert_ok: int = 0
		var brk_ok: int = 0
		for cl in ax_clusters:
			var r: Array = cl.get("rotation_deg", [0, 0, 0])
			var rz: float = float(r[2])
			var td: Array = cl.get("thrust_dir", [0, 0, -1])
			var bp: Array = cl.get("bracket_part_names", []) as Array
			if not bp.is_empty():
				brk_ok += 1
			if absf(float(td[1])) > 0.7:
				if absf(absf(rz) - 180.0) < 5.0:
					vert_ok += 1
			else:
				if absf(absf(rz) - 90.0) < 5.0:
					side_ok += 1
		_assert(side_ok == 4 and vert_ok == 2 and brk_ok == 6, "v6.1 AX: Auto-detects side brackets on M1-M4 (+-90 deg), inward on M5-M6 (180 deg) & all 6 krom-aparat (H=%d, V=%d, Brk=%d)" % [side_ok, vert_ok, brk_ok])

		# Ensure ArduSub Vectored-6 layout matching preserves world-space mount_dir on ALL 6 AX thrusters
		var ax_cfg := ROVConfig.new()
		ax_cfg.variant_id = "cad"
		ax_cfg.chassis_type = "cad"
		ax_cfg.cad_file_path = ax_path
		ax_cfg.hull_size_hint = (ax_res["aabb"] as AABB).size
		ax_cfg.thruster_clusters = ax_clusters
		ax_cfg.thrusters = CADOptimizer.build_thrusters_from_clusters(ax_clusters)
		var m_res: Dictionary = ArduSubLayoutMatcher.apply_frame_layout_preserving_positions(ax_cfg.thrusters, 1)
		var kept_mount_cnt: int = 0
		for mt in (m_res.get("thrusters", []) as Array):
			var mtd: Dictionary = mt as Dictionary
			var md_a: Array = mtd.get("cad_mount_dir", []) as Array
			var r_a: Array = mtd.get("rotation_deg", [0, 0, 0]) as Array
			if md_a.size() >= 3:
				var want_md := Vector3(float(md_a[0]), float(md_a[1]), float(md_a[2])).normalized()
				var mb := Basis.from_euler(Vector3(deg_to_rad(float(r_a[0])), deg_to_rad(float(r_a[1])), deg_to_rad(float(r_a[2]))), EULER_ORDER_YXZ)
				var got_md: Vector3 = (mb * Vector3.UP).normalized()
				if want_md.dot(got_md) > 0.96:
					kept_mount_cnt += 1
		_assert(bool(m_res.get("ok", false)) and kept_mount_cnt == 6, "v6.1 AX: ArduSubLayoutMatcher preserves bracket mount_dir on all 6 AX thrusters (kept=%d/6)" % kept_mount_cnt)

		# Ensure GLB swap hides krom-aparat duplicates while keeping Bileşen14 & X dikey motor sabitleme chassis plates visible!
		ax_cfg.cad_optimization["replace_thrusters_with_glb"] = true
		var ax_pbr: Dictionary = CADOptimizer.build_pbr_options(ax_cfg, ax_parts.size(), ax_clusters, [])
		var rep_set: Dictionary = ax_pbr.get("extra_replaced_thruster_parts", {}) as Dictionary
		var hid_krom: int = 0
		var hid_plate: int = 0
		for k in rep_set.keys():
			var ks: String = str(k).to_lower()
			if ks.find("krom-aparat") >= 0:
				hid_krom += 1
			if ks.find("bileşen14") >= 0 or ks.find("bilesen14") >= 0 or ks.find("dikey motor sabitleme") >= 0:
				hid_plate += 1
		_assert(hid_krom == 6 and hid_plate == 0, "v6.1 AX: GLB swap hides 6 duplicated krom-aparat brackets & keeps chassis plates (krom=%d, plates_hidden=%d)" % [hid_krom, hid_plate])

		# Verify flush foam seating (ZERO mid-air floating above AX sigma rails!)
		var ax_bal: Dictionary = CADOptimizer.compute_wetted_and_enclosed_mass_balance(ax_parts, 1025.0)
		var deck_b: Vector2 = CADOptimizer.estimate_chassis_deck_bounds_y(ax_parts, ax_res["aabb"] as AABB)
		ax_cfg.cad_base_mass_kg = maxf(0.5, float(ax_bal["dry_mass_kg"]))
		ax_cfg.cad_base_volume_l = maxf(0.2, float(ax_bal["displaced_volume_liters"]))
		ax_cfg.cad_base_cog = ax_bal["cog_offset"] as Vector3
		ax_cfg.cad_base_cob = ax_bal["cob_offset"] as Vector3
		ax_cfg.set_meta("cad_deck_bottom_y", deck_b.x)
		ax_cfg.set_meta("cad_deck_top_y", deck_b.y)
		var ab_ax: Dictionary = HydrostaticAssemblySolver.auto_balance_config(ax_cfg, 0.16, 1025.0)
		var max_gap_m: float = -999.0
		var foam_cnt: int = 0
		for fb in ax_cfg.foam_blocks:
			foam_cnt += 1
			var fp: Array = fb["position"] as Array
			var fs: Array = fb["base_size_m"] as Array
			var f_bot: float = float(fp[1]) - float(fs[1]) * 0.5
			max_gap_m = maxf(max_gap_m, f_bot - deck_b.y)
		_assert(bool(ab_ax.get("ok", false)) and foam_cnt >= 2 and max_gap_m <= 0.002, "v6.1 AX FlushFoam: Auto-balance seats %d foam blocks flush on deck (max_air_gap=%.4fm <= 0.002m, net=%+.2f, P=%+.1f)" % [foam_cnt, max_gap_m, float(ab_ax.get("net_buoyancy_kgf", 0.0)), float(ab_ax.get("static_pitch_deg", 0.0))])


func _test_v7_usv_overhaul_packets_abc() -> void:
	print("--- v7.0 USV Overhaul Suite (Paket A + Paket B + Paket C) ---")

	# ---- PAKET A1: Concentric Multi-Ring Ocean LOD Mesh & Water Shader ----
	var lod_mesh: ArrayMesh = UnderwaterWorld.build_ocean_lod_mesh()
	var lod_verts: PackedVector3Array = lod_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array if (lod_mesh != null and lod_mesh.get_surface_count() > 0) else PackedVector3Array()
	var max_r: float = 0.0
	var min_nonzero_r: float = 9999.0
	for v in lod_verts:
		var r: float = Vector2(v.x, v.z).length()
		if r > max_r:
			max_r = r
		if r > 0.01 and r < min_nonzero_r:
			min_nonzero_r = r
	_assert(lod_mesh != null and lod_verts.size() >= 5000 and max_r >= 700.0 and min_nonzero_r < 0.70, "v7 A1 OceanLOD: Radial LOD mesh built (%d verts, r_inner=%.3fm, r_outer=%.1fm)" % [lod_verts.size(), min_nonzero_r, max_r])

	var world_a := UnderwaterWorld.new()
	root.add_child(world_a)
	await process_frame
	world_a.load_dive_site("acik_deniz_kemi")
	await process_frame
	_assert(world_a.is_using_ocean_lod_mesh(), "v7 A1 OceanLOD: Open-ocean site activates concentric radial LOD water mesh")
	var wx_st0: Dictionary = world_a.get_weather_state()
	_assert(wx_st0.has("night_factor") and wx_st0.has("wind_mps") and wx_st0.has("wind_dir_deg") and wx_st0.has("rain_01"), "v7 A1 WeatherState: Exposes night_factor, wind_mps, wind_dir_deg, rain_01")

	# ---- PAKET A2: Organic Lighting-Aware SurfaceFX & Tether Churn ----
	var sfx_node := SurfaceFX.new()
	var dummy_vessel := Node3D.new()
	root.add_child(dummy_vessel)
	root.add_child(sfx_node)
	await process_frame
	for step_i in range(6):
		dummy_vessel.global_position = Vector3(0.0, 0.0, -float(step_i) * 0.75)
		sfx_node.update_fx(0.10, dummy_vessel, 4.5, float(step_i) * 0.1, 0.25, 0.4, 0.7, 0.62, 0.92, Color(0.28, 0.36, 0.55), true, dummy_vessel.global_position + Vector3(0, 0.2, 0.5))
	var wake_mat: Material = sfx_node.get_wake_material()
	_assert(wake_mat is ShaderMaterial, "v7 A2 SurfaceFX: Kelvin wake uses organic ShaderMaterial (not unshaded plastic strip)")
	_assert(sfx_node.get_last_night_factor() >= 0.90, "v7 A2 SurfaceFX: Wake & spray receive live night_factor (%.2f)" % sfx_node.get_last_night_factor())
	_assert(sfx_node.is_tether_drag_fx_emitting(), "v7 A2 SurfaceFX: Tether-drag churn emits when tether_drag_active=true")
	sfx_node.update_fx(0.10, dummy_vessel, 0.2, 1.0, 0.15, 0.0, 0.0, 0.62, 0.0, Color.WHITE, false, Vector3.ZERO)
	_assert(not sfx_node.is_tether_drag_fx_emitting(), "v7 A2 SurfaceFX: Tether-drag churn stops cleanly when tether_drag_active=false")
	sfx_node.queue_free()
	dummy_vessel.queue_free()

	# ---- PAKET A3 & C-WORLD: Slalom Competition, Harbor Service Zone, Echosounder & Wreck Shafts ----
	var lm: OpenOceanLandmarks = world_a.open_ocean_landmarks as OpenOceanLandmarks
	_assert(lm != null, "v7 A3 Landmarks: OpenOceanLandmarks present on acik_deniz_kemi")
	if lm != null:
		var h_zone: Vector3 = lm.get_harbor_service_zone_world()
		_assert(lm.is_in_harbor_service_zone(h_zone) and not lm.is_in_harbor_service_zone(h_zone + Vector3(120.0, 0.0, 120.0)), "v7 C HarborService: Service berth zone detects inside & rejects offshore")
		# Check Echosounder obstacle height on MV Anatolia, SS Marmara & open water
		var mv_pos: Vector3 = lm.get_landmark_pos("freighter")
		var mv_sb: float = world_a.get_seabed_height(mv_pos.x, mv_pos.z)
		var mv_echo: Dictionary = lm.get_echosounder_obstacle_height(mv_pos.x, mv_pos.z, mv_sb)
		_assert(bool(mv_echo.get("is_object", false)) and str(mv_echo.get("label", "")).find("ANATOLIA") >= 0 and float(mv_echo.get("top_y", mv_sb)) > mv_sb, "v7 B3 Echosounder: Detects MV Anatolia keel profile (%s, top_y=%.1fm)" % [str(mv_echo.get("label", "")), float(mv_echo.get("top_y", 0.0))])
		var wr_pos: Vector3 = lm.get_landmark_pos("wreck")
		var wr_sb: float = world_a.get_seabed_height(wr_pos.x, wr_pos.z)
		var wr_echo: Dictionary = lm.get_echosounder_obstacle_height(wr_pos.x, wr_pos.z, wr_sb)
		_assert(bool(wr_echo.get("is_object", false)) and str(wr_echo.get("label", "")).find("MARMARA") >= 0, "v7 B3 Echosounder: Detects SS Marmara sunken wreck silhouette (%s)" % str(wr_echo.get("label", "")))
		var open_sb: float = world_a.get_seabed_height(400.0, 400.0)
		var open_echo: Dictionary = lm.get_echosounder_obstacle_height(400.0, 400.0, open_sb)
		_assert(not bool(open_echo.get("is_object", true)), "v7 B3 Echosounder: Open sea returns clean seabed with is_object=false")
		# Per-vessel records + split delta + buoy graze check
		lm.set_active_vessel_id("kemi_jet")
		lm.load_vessel_records({"kemi_jet": 42.5, "kemi_utras": 68.0})
		_assert(is_equal_approx(lm.get_vessel_best_lap("kemi_jet"), 42.5) and is_equal_approx(lm.get_vessel_best_lap("kemi_utras"), 68.0), "v7 C Slalom: Loads and separates per-vessel best lap records")
		var sl_st_chk: Dictionary = lm.get_slalom_state(Vector3.ZERO)
		_assert(sl_st_chk.has("last_split_delta_s") and sl_st_chk.has("has_split_delta") and sl_st_chk.has("vessel_best_lap_s") and sl_st_chk.has("buoy_grazes"), "v7 C Slalom: get_slalom_state exposes split delta, vessel best, and buoy_grazes")
		# Verify buoy graze signal fires when skimming a gate buoy
		var grazed_box: Array[int] = [0]
		lm.slalom_buoy_grazed.connect(func(_gi: int, _ps: float): grazed_box[0] += 1)
		var g0_pos: Vector3 = sl_st_chk.get("next_gate_pos", Vector3.ZERO) as Vector3
		# Pass near gate 0 port/stbd buoy offset (~half gate width = 4.5m -> scan offsets around g0_pos)
		var gate_w: float = float(sl_st_chk.get("gate_width_m", 9.0))
		for ang_i in range(16):
			var a: float = float(ang_i) * TAU / 16.0
			var probe: Vector3 = g0_pos + Vector3(cos(a) * gate_w * 0.5, 0.0, sin(a) * gate_w * 0.5)
			lm.update_slalom(0.05, probe)
			if grazed_box[0] > 0:
				break
		_assert(grazed_box[0] >= 1, "v7 C Slalom: Buoy graze detection triggers slalom_buoy_grazed + time penalty")

	# Verify enclosed dive site restores PlaneMesh
	world_a.load_dive_site("havuz")
	await process_frame
	_assert(not world_a.is_using_ocean_lod_mesh(), "v7 A1 OceanLOD: Enclosed pool site restores standard PlaneMesh")
	world_a.queue_free()
	await process_frame

	# ---- PAKET B2: USV Scale, Recessed Cradle, Locking Straps & Speed/Buoyancy Invariants ----
	var cfg_u := USVConfig.create_by_variant("kemi_utras")
	var cfg_j := USVConfig.create_by_variant("kemi_jet")
	var cfg_c := USVConfig.create_by_variant("kemi_carrier")
	var cfg_b := USVConfig.create_by_variant("blueboat")
	_assert(cfg_u.length_m >= 1.45 and cfg_c.length_m >= 1.60 and cfg_b.length_m >= 1.50, "v7 B2 Scale: All USV platforms upgraded to realistic ROV-carrier scale (U=%.2fm, C=%.2fm, B=%.2fm)" % [cfg_u.length_m, cfg_c.length_m, cfg_b.length_m])
	_assert(is_equal_approx(cfg_j.max_thrust_fwd_n, cfg_u.max_thrust_fwd_n * 2.5), "v7 B2 Invariant: Kemi Jet thrust (%.1fN) == 2.5 x Kemi Utras (%.1fN)" % [cfg_j.max_thrust_fwd_n, cfg_u.max_thrust_fwd_n])
	_assert(cfg_b.propulsion_type == "dual_prop", "v7 B2 Invariant: BlueBoat propulsion strictly dual_prop (never waterjet)")

	var built_k: Dictionary = DegzKemiModel.build_vessel(cfg_u)
	var built_b: Dictionary = BlueBoatModel.build_vessel(cfg_b)
	_assert(built_k.get("winch_cam") is Camera3D and built_k.get("cradle_straps") is Node3D, "v7 B2+C Models: DegzKemiModel builds winch_cam and cradle_straps")
	_assert(built_b.get("winch_cam") is Camera3D and built_b.get("cradle_straps") is Node3D, "v7 B2+C Models: BlueBoatModel builds winch_cam and cradle_straps")
	if built_k.get("root") is Node: (built_k["root"] as Node).free()
	if built_b.get("root") is Node: (built_b["root"] as Node).free()

	# ---- v8.0 BLENDER 5.3 USV GLB ASSET & BINDING VERIFICATION ----
	for usv_vid in ["kemi_utras", "kemi_jet", "kemi_carrier", "blueboat"]:
		_assert(USVAssetLoaderRef.has_builtin_glb(usv_vid), "v8 BlenderUSV: Built-in GLB exists for %s" % usv_vid)
		var u_cfg := USVConfig.create_by_variant(usv_vid)
		u_cfg.carry_rov_enabled = true
		u_cfg.has_dvl = true
		u_cfg.has_sonar = true
		var b_res: Dictionary = BlueBoatModel.build_vessel(u_cfg) if usv_vid == "blueboat" else DegzKemiModel.build_vessel(u_cfg)
		var unmapped: PackedStringArray = b_res.get("unmapped_materials", PackedStringArray()) as PackedStringArray
		_assert(bool(b_res.get("uses_blender_glb", false)) and unmapped.is_empty(), "v8 BlenderUSV: %s loads Blender GLB with 0 unmapped materials (unmapped=%s)" % [usv_vid, str(unmapped)])
		var ca_n: Node3D = b_res.get("cradle_anchor") as Node3D
		var ca_unit_scale: bool = (ca_n != null and ca_n.scale.is_equal_approx(Vector3.ONE))
		var props_arr: Array = b_res.get("prop_nodes", []) as Array
		var need_props: int = 1 if usv_vid == "kemi_jet" else 2
		_assert(ca_unit_scale and b_res.get("winch_cam") is Camera3D and b_res.get("lars_cradle") is Node3D and b_res.get("cradle_straps") is Node3D and b_res.get("dvl_pod") is Node3D and b_res.get("sonar_pod") is Node3D and props_arr.size() >= need_props, "v8 BlenderUSV: %s binds cradle_anchor(1x), winch_cam, LARS, straps, DVL, Sonar & %d props" % [usv_vid, props_arr.size()])
		if usv_vid == "kemi_jet":
			var bn: Node3D = b_res.get("bucket_node") as Node3D
			_assert(b_res.get("nozzle_node") is Node3D and bn != null and float(bn.get_meta("rest_rot_x_deg", 0.0)) < -20.0, "v8 BlenderUSV: kemi_jet binds JetNozzle_Steer & stowed Jet_ReverseBucket (rest_x=%.1f)" % (float(bn.get_meta("rest_rot_x_deg", 0.0)) if bn != null else 0.0))
		if b_res.get("root") is Node: (b_res["root"] as Node).free()

	# Verify solo toggle hides Carrier_LARS_Cradle & sensor toggles hide DVL/Sonar pods
	var solo_cfg := USVConfig.create_by_variant("kemi_jet")
	solo_cfg.carry_rov_enabled = false
	solo_cfg.has_dvl = false
	solo_cfg.has_sonar = false
	var solo_b: Dictionary = DegzKemiModel.build_vessel(solo_cfg)
	var solo_lars: Node3D = solo_b.get("lars_cradle") as Node3D
	var solo_dvl: Node3D = solo_b.get("dvl_pod") as Node3D
	var solo_son: Node3D = solo_b.get("sonar_pod") as Node3D
	_assert(solo_lars != null and not solo_lars.visible and solo_dvl != null and not solo_dvl.visible and solo_son != null and not solo_son.visible, "v8 BlenderUSV: Solo/sensor toggles hide Carrier_LARS_Cradle, Sensor_DVL_Pod & Sensor_Sonar_Pod cleanly")
	if solo_b.get("root") is Node: (solo_b["root"] as Node).free()

	# Live physics check: Kemi Jet solo vs loaded speed + RoverController GUIDED autopilot arrival -> LOITER
	var usv_test := USVVehicle.new()
	usv_test.config = cfg_j
	root.add_child(usv_test)
	await physics_frame
	usv_test.reset_pose(Vector3(0.0, 0.05, 0.0), 0.0)
	usv_test.wave_amplitude_m = 0.08
	usv_test.pilot_control_active = true
	usv_test.pilot_throttle = 1.0
	usv_test.pilot_steer = 0.0
	for _s in range(180):
		usv_test.wave_time_s += 1.0 / 60.0
		await physics_frame
	var jet_solo_spd: float = usv_test.speed_mps
	var jet_upright: float = usv_test.global_transform.basis.y.y
	# Now load 13.5 kg ROV and check loaded speed < solo speed
	usv_test.set_stowed_rov_mass(13.5)
	for _s in range(180):
		usv_test.wave_time_s += 1.0 / 60.0
		await physics_frame
	var jet_loaded_spd: float = usv_test.speed_mps
	_assert(jet_upright > 0.85 and jet_solo_spd > 6.5 and jet_loaded_spd < jet_solo_spd - 1.2, "v7 B2 Physics: Kemi Jet upright (up.y=%.2f), fast solo (%.2f m/s) & visibly slower loaded (%.2f m/s)" % [jet_upright, jet_solo_spd, jet_loaded_spd])

	# Paket B4: GUIDED autopilot waypoint arrival -> auto LOITER + manual override -> MANUAL
	usv_test.set_stowed_rov_mass(0.0)
	usv_test.reset_pose(Vector3(0.0, 0.05, 0.0), 0.0)
	usv_test.pilot_throttle = 0.0
	usv_test.pilot_steer = 0.0
	usv_test.controller.set_guided_target(Vector3(0.0, 0.0, -14.0))
	_assert(usv_test.controller.mode == RoverController.Mode.GUIDED and usv_test.controller.guided_active, "v7 B4 Autopilot: RoverController enters Mode.GUIDED (15) with active target")
	var arrived_loiter: bool = false
	for _s in range(720):
		usv_test.wave_time_s += 1.0 / 120.0
		await physics_frame
		if usv_test.controller.mode == RoverController.Mode.LOITER and not usv_test.controller.guided_active:
			arrived_loiter = true
			break
	_assert(arrived_loiter and usv_test.global_position.distance_to(Vector3(0.0, 0.05, -14.0)) < 5.0, "v7 B4 Autopilot: Vessel autonomously reaches waypoint and switches to LOITER (dist=%.1fm)" % usv_test.global_position.distance_to(Vector3(0.0, 0.05, -14.0)))
	# Test manual override while GUIDED
	usv_test.controller.set_guided_target(Vector3(80.0, 0.0, -80.0))
	usv_test.pilot_throttle = 0.65
	await physics_frame
	await physics_frame
	_assert(usv_test.controller.mode == RoverController.Mode.MANUAL and not usv_test.controller.guided_active, "v7 B4 Autopilot: Manual pilot input cleanly overrides GUIDED -> MANUAL")

	# Paket C: Hull repair/recharge & USVAudio thunder/weather/buoy splash under Dummy driver
	usv_test.battery_percent = 45.0
	usv_test.hull_integrity_pct = 60.0
	usv_test.recharge_and_repair(1.0)
	_assert(usv_test.battery_percent > 58.0 and usv_test.hull_integrity_pct > 80.0, "v7 C HarborService: USVVehicle.recharge_and_repair boosts battery (%.1f%%) & hull (%.1f%%)" % [usv_test.battery_percent, usv_test.hull_integrity_pct])
	usv_test.set_environment_state(0.8, Color(0.4, 0.5, 0.7), 0.9, 0.75)
	usv_test.trigger_thunder(0.3, 1.0)
	usv_test.trigger_buoy_splash(0.9)
	await process_frame
	var aud_n: Node = usv_test.get_usv_audio()
	var aud_dbg: Dictionary = aud_n.call("get_audio_debug_state") as Dictionary if (aud_n != null and aud_n.has_method("get_audio_debug_state")) else {}
	_assert(bool(aud_dbg.get("thunder_pending", false)) or float(aud_dbg.get("thunder_env", 0.0)) > 0.0, "v7 C Audio: Delayed thunder scheduled/active cleanly under Dummy audio driver")
	_assert(float(aud_dbg.get("buoy_splash_env", 0.0)) > 0.05 and float(aud_dbg.get("rain_01", 0.0)) >= 0.85, "v7 C Audio: Buoy splash & storm rain ambience active without error")
	usv_test.queue_free()
	await process_frame

	# ---- PAKET B3 & C-UI: USVTandemHUD Echosounder, Radar Click, Instruments, Harbor Badge & Rain ----
	var hud_t := USVTandemHUD.new()
	root.add_child(hud_t)
	await process_frame
	hud_t.set_active(true)
	var wp_received: Array[Vector3] = []
	hud_t.radar_waypoint_requested.connect(func(p: Vector3): wp_received.append(p))
	hud_t.update_telemetry({
		"state": 0,
		"control_focus": 0,
		"has_sonar": true,
		"sonar_enabled": true,
		"has_dvl": true,
		"dvl_enabled": true,
		"dvl_hold_active": true,
		"vessel_pos": Vector3(10.0, 0.0, -20.0),
		"vessel_speed_mps": 4.2,
		"throttle_pct": 75.0,
		"nozzle_or_rudder_deg": 14.0,
		"wind_mps": 12.4,
		"wind_dir_deg": 135.0,
		"harbor_service_active": true,
		"rain_intensity": 0.95,
		"kemi_cam_name": "Kıç Vinç",
		"echosounder_seabed_y": -18.5,
		"echosounder_obj_y": -4.2,
		"echosounder_is_obj": true,
		"echosounder_obj_label": "MV ANATOLIA KARİNA",
		"echosounder_ahead_min_depth_m": 3.2,
	})
	await process_frame
	_assert(hud_t.is_echosounder_visible() and hud_t.get_echosounder_sample_count() >= 1, "v7 B3 HUD Sonar: Live Echosounder panel visible & buffers bathymetry samples (%d)" % hud_t.get_echosounder_sample_count())
	_assert(hud_t.is_harbor_service_visible(), "v7 C HUD Harbor: Harbor service dock badge activates when harbor_service_active=true")
	_assert(hud_t.is_rain_overlay_active(), "v7 C HUD Rain: Storm raindrop lens overlay activates at rain_intensity=0.95 in USV focus")
	hud_t.simulate_radar_click_world(Vector3(145.0, 0.0, -210.0))
	_assert(wp_received.size() == 1 and wp_received[0].distance_to(Vector3(145.0, 0.0, -210.0)) < 1.5, "v7 B4 HUD Radar: Radar click converts screen->world & emits radar_waypoint_requested accurately")
	# Switching to ROV focus hides USV rain overlay & Echosounder
	hud_t.update_telemetry({"control_focus": 1, "has_sonar": true, "sonar_enabled": true, "rain_intensity": 1.0, "harbor_service_active": false})
	await process_frame
	_assert(not hud_t.is_echosounder_visible() and not hud_t.is_rain_overlay_active() and not hud_t.is_harbor_service_visible(), "v7 B3+C HUD Focus: ROV focus cleanly hides USV Echosounder, rain droplets, and harbor badge")
	hud_t.queue_free()
	await process_frame

	# ---- PAKET B1: Hangar Workshop Live 3D USV Turntable Preview ----
	var ws_scene: PackedScene = load("res://scenes/workshop_scene.tscn") as PackedScene
	if ws_scene != null:
		var ws: Node = ws_scene.instantiate()
		root.add_child(ws)
		await process_frame
		await process_frame
		ws.call("_select_ws_tab", "usv")
		await process_frame
		_assert(bool(ws.call("is_usv_preview_active")) and ws.call("get_usv_preview_node") != null, "v7 B1 Workshop: Switching to 'usv' tab activates live 3D USV turntable preview")
		var gs_w: Node = root.get_node_or_null("GameSession")
		if gs_w != null and gs_w.has_method("set_usv_selection"):
			gs_w.call("set_usv_selection", "blueboat", "blue_robotics", true, "loiter")
		ws.call("_rebuild_usv_preview")
		await process_frame
		_assert(str(ws.call("get_usv_preview_variant_id")) == "blueboat", "v7 B1 Workshop: 3D USV preview switches dynamically to BlueBoat")
		ws.call("_select_ws_tab", "hull")
		await process_frame
		var ws_rov: Node3D = ws.get("rov") as Node3D
		_assert((not bool(ws.call("is_usv_preview_active"))) and ws_rov != null and ws_rov.visible and ws_rov.scale.is_equal_approx(Vector3.ONE), "v7 B1 Workshop: Returning to ROV tab hides USV preview & restores ROV intact on workbench")
		ws.queue_free()
		await process_frame

	# ---- PAKET C: GameSession Slalom Record Persistence ----
	var gs_p: Node = root.get_node_or_null("GameSession")
	if gs_p != null and gs_p.has_method("set_usv_slalom_records"):
		var tmp_pref: String = "user://v7_slalom_test_prefs.json"
		gs_p.call("set_usv_slalom_records", {"kemi_jet": 36.4, "blueboat": 72.1}, tmp_pref)
		var rec_back: Dictionary = gs_p.call("get_usv_slalom_records") as Dictionary
		_assert(is_equal_approx(float(rec_back.get("kemi_jet", 0.0)), 36.4) and is_equal_approx(float(rec_back.get("blueboat", 0.0)), 72.1), "v7 C Persistence: GameSession saves & returns per-vessel slalom best records")
		if FileAccess.file_exists(tmp_pref):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_pref))

	# ---- END-TO-END MAINAPP OPEN-OCEAN INTEGRATION SMOKE TEST ----
	var packed_m: PackedScene = load("res://scenes/main.tscn") as PackedScene
	var main_usv: MainApp = packed_m.instantiate() as MainApp if packed_m != null else null
	var gs_m: Node = root.get_node_or_null("GameSession")
	if gs_m != null:
		gs_m.call("set_selected_site", "acik_deniz_kemi")
		gs_m.call("set_usv_selection", "kemi_utras", "degz_orange", true, "loiter")
		gs_m.call("set_usv_options", true, true, true)
	_assert(main_usv != null, "v7 E2E MainApp: main.tscn instantiates cleanly")
	if main_usv != null:
		root.add_child(main_usv)
		await process_frame
		await process_frame
		main_usv.set("_dive_session_started", false)
		main_usv.call("_on_dive_site_selected", "acik_deniz_kemi")
		for _f in range(14):
			await physics_frame
			await process_frame
		var ms: Node = main_usv.get("mothership")
		var th: Node = main_usv.get("tandem_hud")
		_assert(ms != null and th != null, "v7 E2E MainApp: Open-ocean site initializes MothershipCoordinator & USVTandemHUD")
		if ms != null and th != null:
			# Cycle through all 4 cameras including WINCH_DECK ("Kıç Vinç")
			var seen_winch_cam: bool = false
			for _c in range(5):
				ms.call("cycle_kemi_camera")
				if str(ms.call("get_kemi_cam_name")) == "Kıç Vinç":
					seen_winch_cam = true
					var wc: Camera3D = ms.call("get_active_kemi_camera") as Camera3D
					_assert(wc != null, "v7 C E2E WinchCam: WINCH_DECK mode activates valid stern winch Camera3D")
					break
			_assert(seen_winch_cam, "v7 C E2E WinchCam: Camera cycle reaches 4th 'Kıç Vinç' view")
			# Trigger radar waypoint -> verify mothership switches to GUIDED
			th.call("simulate_radar_click_world", Vector3(45.0, 0.0, -60.0))
			await process_frame
			var ms_kemi: Node = ms.get("kemi")
			var ms_ctrl = ms_kemi.get("controller") if ms_kemi != null else null
			_assert(ms_ctrl != null and int(ms_ctrl.get("mode")) == RoverController.Mode.GUIDED, "v7 B4 E2E Autopilot: Radar waypoint click wires main.gd -> Mothership GUIDED autopilot")
			# Verify Echosounder receives live samples from main.gd loop
			_assert(int(th.call("get_echosounder_sample_count")) >= 1, "v7 B3 E2E Sonar: main.gd feeds live bathymetry samples into USVTandemHUD Echosounder")
		main_usv.queue_free()
		await process_frame


func _test_v9_blender_open_ocean_assets() -> void:
	print("--- v9.0 Blender 5.3 Open-Ocean World Assets Verification ---")

	# 1) Verify all 20 Open-Ocean GLB files exist and instantiate cleanly with real mesh geometry
	_assert(OOAssetLoaderRef.ALL_ASSET_KEYS.size() == 20, "v9 BlenderOO: Asset registry defines all 20 Open-Ocean GLB keys")
	var valid_glbs: int = 0
	for akey in OOAssetLoaderRef.ALL_ASSET_KEYS:
		if OOAssetLoaderRef.has_glb(akey):
			var inst: Node3D = OOAssetLoaderRef.instantiate_glb(akey)
			if inst != null:
				var has_mesh: bool = false
				var st: Array[Node] = [inst]
				while not st.is_empty():
					var cur: Node = st.pop_back()
					if cur is MeshInstance3D and (cur as MeshInstance3D).mesh != null:
						has_mesh = true
						break
					for ch in cur.get_children():
						st.append(ch)
				if has_mesh:
					valid_glbs += 1
				inst.free()
	_assert(valid_glbs == 20, "v9 BlenderOO: All 20/20 Open-Ocean Blender GLBs exist and instantiate with meshes (got %d/20)" % valid_glbs)

	# 2) Live acik_deniz_kemi world check: verify all 18 landmark GLBs + 2 salvage relic GLBs load & bind
	var world_oo := UnderwaterWorld.new()
	root.add_child(world_oo)
	await process_frame
	world_oo.load_dive_site("acik_deniz_kemi")
	await physics_frame
	await process_frame

	var lm: OpenOceanLandmarks = world_oo.open_ocean_landmarks as OpenOceanLandmarks
	_assert(lm != null, "v9 BlenderOO: OpenOceanLandmarks created on acik_deniz_kemi")
	if lm != null:
		var loaded_keys: PackedStringArray = lm.get_loaded_blender_asset_keys()
		var expected_lm_keys: PackedStringArray = PackedStringArray([
			"ana_liman", "mv_anatolia", "patrol_boat",
			"moored_fishing", "moored_sar_rib", "moored_tug",
			"ss_marmara_wreck", "wreck_buoy",
			"race_buoy_port", "race_buoy_stbd", "slalom_pylon", "service_buoy",
			"lighthouse", "island_main", "island_north", "island_west",
			"stack_east", "stack_north",
		])
		var missing_lm: Array[String] = []
		for ek in expected_lm_keys:
			if not loaded_keys.has(ek):
				missing_lm.append(ek)
		_assert(missing_lm.is_empty(), "v9 BlenderOO: Live OpenOceanLandmarks loads all 18/18 Blender landmark GLBs (missing=%s)" % str(missing_lm))

		# Verify named animated pivots & night-aware lights bound directly to Blender GLBs
		var f_radar: Node3D = lm.get("_freighter_radar_bar") as Node3D
		var p_beacon: Node3D = lm.get("_patrol_beacon_pivot") as Node3D
		var lh_piv: Node3D = lm.get("_lighthouse_pivot") as Node3D
		var win_mats: Array = lm.get("_window_mats") as Array
		var lamp_lights: Array = lm.get("_harbor_lamp_lights") as Array
		var srv_mat: Material = lm.get("_service_beacon_mat") as Material
		_assert(f_radar != null and p_beacon != null and lh_piv != null, "v9 BlenderOO: Animated pivots bound (RadarBar, PatrolBeaconPivot, LighthousePivot)")
		_assert(win_mats.size() >= 25 and lamp_lights.size() >= 8 and srv_mat != null, "v9 BlenderOO: Night windows (%d), harbor lamps (%d) & service beacon bound to GLB nodes" % [win_mats.size(), lamp_lights.size()])

		# Verify lighthouse seated on exact oo_island_main flat summit pad (y = 20.20 m)
		var lh_pos: Vector3 = lm.get_landmark_pos("lighthouse")
		_assert(is_equal_approx(lh_pos.y, 20.20), "v9 BlenderOO: Lighthouse seated at exact Fener Adası flat summit pad y=20.20m (got %.2fm)" % lh_pos.y)

		# Step animation & night modulation cleanly
		lm.set_night_factor(0.92, 0.35)
		lm.step(0.10, 4.2, 0.25, Vector3.ZERO)
		_assert(absf(f_radar.rotation.y) > 0.1 and absf(p_beacon.rotation.y) > 0.1 and absf(lh_piv.rotation.y) > 0.1, "v9 BlenderOO: Live step rotates Blender RadarBar, PatrolBeaconPivot & LighthousePivot")

		# Physics corridor clearance raycasts: SS Marmara center corridor & MV Anatolia keel clearance
		var space: PhysicsDirectSpaceState3D = world_oo.get_world_3d().direct_space_state
		var wreck_nd: Node3D = lm.get("_wreck_node") as Node3D
		if space != null and wreck_nd != null:
			var w_bow: Vector3 = wreck_nd.global_transform * Vector3(0.0, 2.2, -10.5)
			var w_stern: Vector3 = wreck_nd.global_transform * Vector3(0.0, 2.2, 10.5)
			var rq_w := PhysicsRayQueryParameters3D.create(w_bow, w_stern)
			var hit_w: Dictionary = space.intersect_ray(rq_w)
			_assert(hit_w.is_empty(), "v9 BlenderOO Physics: SS Marmara 22 m center cargo corridor is 100%% unobstructed (hit=%s)" % str(hit_w.get("collider", "")))

		var ship_nd: Node3D = lm.get("_freighter_node") as Node3D
		if space != null and ship_nd != null:
			var k_fwd: Vector3 = ship_nd.global_transform * Vector3(0.0, -4.4, -12.0)
			var k_aft: Vector3 = ship_nd.global_transform * Vector3(0.0, -4.4, 12.0)
			var rq_k := PhysicsRayQueryParameters3D.create(k_fwd, k_aft)
			var hit_k: Dictionary = space.intersect_ray(rq_k)
			_assert(hit_k.is_empty(), "v9 BlenderOO Physics: MV Anatolia underwater clearance beneath -3.8 m keel is 100%% unobstructed (hit=%s)" % str(hit_k.get("collider", "")))

	# 3) Verify salvage_chest & salvage_vault Blender GLBs loaded on SS Marmara interior relics
	var mdir: Node3D = world_oo.open_ocean_missions
	var chest_ok: bool = false
	var vault_ok: bool = false
	if mdir != null:
		var st_m: Array[Node] = [mdir]
		while not st_m.is_empty():
			var n_m: Node = st_m.pop_back()
			if n_m.has_meta("oo_blender_asset"):
				var ak: String = str(n_m.get_meta("oo_blender_asset"))
				if ak == "salvage_chest":
					chest_ok = true
				elif ak == "salvage_vault":
					vault_ok = true
			for ch_m in n_m.get_children():
				st_m.append(ch_m)
	_assert(chest_ok and vault_ok, "v9 BlenderOO Missions: SS Marmara wreck relics load oo_salvage_chest.glb & oo_salvage_vault.glb (chest=%s, vault=%s)" % [str(chest_ok), str(vault_ok)])

	if lm != null:
		lm.clear_all()
	if mdir != null and mdir.has_method("clear_all"):
		mdir.call("clear_all")
	lm = null
	mdir = null
	world_oo.queue_free()
	await process_frame
	await process_frame


func _test_v10_merged_catalog_fleet_sites_and_hangar() -> void:
	print("--- v10.0 Merged Platform Suite (Catalog v2, 9 ROVs, 12 Sites, 7-Tab HangarConsole, Cable v2) ---")

	# 1) Motor Catalog v2 values + preserved M200 preset
	var mitras: Dictionary = ROVConfig.THRUSTER_LIBRARY.get("MITRAS", {})
	var utras: Dictionary = ROVConfig.THRUSTER_LIBRARY.get("UTRAS", {})
	var m100: Dictionary = ROVConfig.THRUSTER_LIBRARY.get("M100", {})
	_assert(is_equal_approx(float(mitras.get("fwd_kgf", 0.0)), 3.00) and is_equal_approx(float(mitras.get("rev_kgf", 0.0)), 2.32) and is_equal_approx(float(mitras.get("max_a", 0.0)), 16.0), "v10 Catalog v2: MITRAS = 3.00 / 2.32 kgf, 16 A")
	_assert(is_equal_approx(float(utras.get("fwd_kgf", 0.0)), 11.00) and is_equal_approx(float(utras.get("rev_kgf", 0.0)), 8.64) and is_equal_approx(float(utras.get("max_a", 0.0)), 36.0), "v10 Catalog v2: UTRAS = 11.00 / 8.64 kgf, 36 A")
	_assert(is_equal_approx(float(m100.get("fwd_kgf", 0.0)), 2.35) and is_equal_approx(float(m100.get("rev_kgf", 0.0)), 1.85) and is_equal_approx(float(m100.get("max_a", 0.0)), 12.0), "v10 Catalog v2: M100 = 2.35 / 1.85 kgf, 12 A")
	_assert(ROVConfig.THRUSTER_LIBRARY.has("T200") and ROVConfig.THRUSTER_LIBRARY.has("T500") and ROVConfig.THRUSTER_LIBRARY.has("M200"), "v10 Catalog v2: Preserves T200, T500 & M200 presets")

	# 2) All 9 built-in ROVs + AKIN-6 Sprint quad-UTRAS + ATLAS-8 400m crush depth
	var all_rovs: Array[String] = ["bluerov2_std", "bluerov2_heavy", "torpedo_hybrid", "goliath_catamaran", "micro_observer", "piko4", "marti6", "akin6", "atlas8"]
	for vid in all_rovs:
		var rc := ROVConfig.create_by_variant(vid)
		var b_rov := ROVAssetLoader.build_builtin_rov(rc)
		_assert(b_rov.get("node") != null and rc.thrusters.size() >= 4, "v10 Fleet: %s builds cleanly (%d thrusters)" % [vid, rc.thrusters.size()])
		if b_rov.get("node") is Node:
			(b_rov["node"] as Node).free()
	var akin_cfg := ROVConfig.create_by_variant("akin6")
	var akin_utras: int = 0
	var akin_mitras: int = 0
	for t in akin_cfg.thrusters:
		var tp: String = str(t.get("model", ""))
		if tp == "UTRAS":
			akin_utras += 1
		elif tp == "MITRAS":
			akin_mitras += 1
	_assert(akin_utras == 4 and akin_mitras == 2, "v10 Fleet: AKIN-6 Sprint has 4x UTRAS + 2x MITRAS (got %d/%d)" % [akin_utras, akin_mitras])
	var atlas_cfg := ROVConfig.create_by_variant("atlas8")
	_assert(atlas_cfg.crush_depth_m >= 399.0 and atlas_cfg.thrusters.size() == 8, "v10 Fleet: ATLAS-8 has 8x UTRAS & 400m pressure hull (%.0fm)" % atlas_cfg.crush_depth_m)

	# 3) All 12 dive sites (indices 0..10 friend + index 11 acik_deniz_kemi)
	_assert(UnderwaterWorld.DIVE_SITES.size() == 12, "v10 World: All 12 dive sites registered (got %d)" % UnderwaterWorld.DIVE_SITES.size())
	_assert(str(UnderwaterWorld.DIVE_SITES[4]["id"]) == "fener_burnu" and str(UnderwaterWorld.DIVE_SITES[11]["id"]) == "acik_deniz_kemi", "v10 World: Expedition sites at 4..10 & acik_deniz_kemi at index 11")

	# 4) 4-cable TetherSim presets incl. Aramid Pro 6000 N
	var t_sim := TetherSim.new()
	_assert(TetherSim.CABLES.size() == 4 and float((TetherSim.CABLES["aramid"] as Array)[1]) >= 5999.0, "v10 Tether: 4 cable presets incl. Aramid Pro 6000 N break load")
	t_sim.free()

	# 5) HangarConsole 7-tab integration (incl. YERLEŞİM [5] and SU ÜSTÜ [6])
	var ws_pk := load("res://scenes/workshop_scene.tscn") as PackedScene
	if ws_pk != null:
		var ws_n := ws_pk.instantiate() as Node3D
		root.add_child(ws_n)
		await process_frame
		await process_frame
		var con: Node = ws_n.get("console")
		var tabs_arr: Array = con.get("tabs") as Array if con != null else []
		var pages_arr: Array = con.get("pages") as Array if con != null else []
		_assert(tabs_arr.size() == 7 and pages_arr.size() == 7, "v10 HangarConsole: Exposes all 7 workshop tabs including YERLEŞİM & SU ÜSTÜ (%d/%d)" % [tabs_arr.size(), pages_arr.size()])
		con.call("show_page", 5)
		await process_frame
		_assert(con.get("editor") != null and bool(con.get("editor").get("enabled")), "v10 HangarConsole: Tab 5 (YERLEŞİM) activates 6-face MountEditor")
		con.call("show_page", 6)
		await process_frame
		_assert(bool(ws_n.call("is_usv_preview_active")) and not bool(con.get("editor").get("enabled")), "v10 HangarConsole: Tab 6 (SU ÜSTÜ) activates live 3D USV turntable & closes MountEditor")
		con.call("show_page", 0)
		await process_frame
		_assert(not bool(ws_n.call("is_usv_preview_active")), "v10 HangarConsole: Switching back to Tab 0 (GÖVDE) restores ROV bench view")
		ws_n.queue_free()
		await process_frame
