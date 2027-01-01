extends "res://tests/refit_live.gd"

func run():
	change_scene_to_file("res://scenes/workshop_scene.tscn")
	await frames(14)
	var shop = current_scene
	shop.console.show_page(2)
	shop._on_variant_picked(7)
	shop._on_site_picked(0)
	shop._on_kit_picked(0)
	shop._on_tether_mode_picked(0)
	shop._on_tether_type_picked(3)
	shop._on_launch_dive()
	await frames(18)
	var app = current_scene
	var r: ROVVehicle = app.rov
	var cable: TetherSim = app.tether
	check(app.active_config.tether_type == "aramid","workshop selection reaches dive")
	check(cable.last_force.length()<1.0 and not cable.broken, "clear at launch")
	var cap := cable.max_tether_length
	if partial.has("--post"):
		await run_post(app,r,cable)
		print("FINISH dive post failures=",errors)
		quit(errors)
		return
	for kind in ["neutral","aramid"]:
		app.active_config.tether_type = kind
		var start := Vector3(0,-4.0,-7.0)
		r.reset_pose(start,0.0)
		var anchor := r.get_tether_lug_world()+Vector3.BACK
		# Short test drum so both runs exhaust line in the same clear lane.
		cable.max_tether_length = 13.0
		cable.reset_chain(anchor,r.get_tether_lug_world())
		await create_timer(.5).timeout
		key(KEY_W,true)
		var peak_v := 0.0
		var peak_n := 0.0
		var reach := 0.0
		for i in 540:
			await physics_frame
			peak_v = maxf(peak_v,-r.linear_velocity.z)
			peak_n = maxf(peak_n,cable.load_n)
			reach = maxf(reach,r.get_tether_lug_world().distance_to(anchor))
			if cable.broken:
				break
		print("MEASURE ",kind," speed=",peak_v," load=",peak_n," reach=",reach," broken=",cable.broken," vel=",r.linear_velocity)
		check(peak_v > 5.0,"high-speed approach")
		if kind == "neutral":
			check(cable.broken and r.tether_link_lost and r.external_tether_force==Vector3.ZERO, "break and isolate drive")
			await create_timer(.6).timeout
			check(r.total_thrust_n < 2.0 and cable.broken,"drive remains disabled")
			await check_signal_loss(app)
			if DisplayServer.get_name() != "headless":
				await snap("cable_failure")
		else:
			check(not cable.broken and reach>12.95 and reach<13.35 and absf(r.linear_velocity.z)<.35,"reinforced line holds sprint")
			var then := r.global_position
			key(KEY_W,false)
			await create_timer(1.2).timeout
			print("MEASURE coast ",r.global_position-then," load ",cable.load_n)
			check(r.global_position.z-then.z < .45,"no spring launch on release")
		key(KEY_W,false)
		cable.max_tether_length = cap
		key(KEY_R,true)
		await frames(3)
		key(KEY_R,false)
		await frames(8)
		if kind == "neutral":
			check(not is_instance_valid(r),"restart replaces failed vehicle")
			app = current_scene
			r = app.rov
			cable = app.tether
			check(app.active_config.variant_id=="akin6" and app.active_config.tether_type==kind,"same vehicle and cable")
			check(app.dive_hud._ui_root.visible and not app.dive_hud._signal_lost_panel.visible and r.controller.armed,"HUD and drive return")
		check(not cable.broken and not r.tether_link_lost,"pilot reset restores line")
	key(KEY_ESCAPE,true)
	await frames(3)
	key(KEY_ESCAPE,false)
	if DisplayServer.get_name() != "headless":
		await snap("paused")
	check(app.main_menu.is_open,"pause menu opens")
	print("FINISH dive failures=",errors)
	quit(errors)

func check_signal_loss(app):
	var hud = app.dive_hud
	check(hud._signal_lost_panel.is_visible_in_tree() and hud._signal_lost_title.text=="KABLO KOPTU","full-screen failure reason")
	check(not hud._ui_root.visible and not app.world_arena.visible and not app.rov.visible and hud._pip_viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED,"no world, secondary video or instruments")
	var elapsed: float = app.mission_mgr.elapsed_sec
	var view: int = hud.view_mode
	var tilt: float = app.rov.fpv_tilt_deg
	for k in [KEY_ESCAPE, KEY_V, KEY_M, KEY_F, KEY_TAB]:
		key(k,true)
		await frames(1)
		key(k,false)
	app._on_input_command("arm")
	app._on_input_command("cycle_camera")
	await frames(4)
	check(app.mission_mgr.elapsed_sec==elapsed and not app.main_menu.is_open and hud.view_mode==view and app.rov.fpv_tilt_deg==tilt,"menu, mission and cameras locked")
	check(not app.rov.controller.armed and app.rov.pilot_surge==0.0 and not app.rov.can_operate_gripper(),"pilot and tools locked")

func run_post(app, r: ROVVehicle, cable: TetherSim):
	# Keep the ROV on the clear side of the post. After acceleration, lay a
	# fresh line across the lane, then let the real vehicle drag it around.
	for kind in ["neutral","aramid"]:
		var post := StaticBody3D.new()
		var col := CollisionShape3D.new()
		var cylinder := CylinderShape3D.new()
		cylinder.radius = .48
		cylinder.height = 4.0
		col.shape = cylinder
		post.add_child(col)
		var mesh := MeshInstance3D.new()
		var pole := CylinderMesh.new()
		pole.top_radius = .48
		pole.bottom_radius = .48
		pole.height = 4.0
		mesh.mesh = pole
		post.add_child(mesh)
		app.add_child(post)
		post.global_position = Vector3(.96,-4,-17)
		app.active_config.tether_type = kind
		r.reset_pose(Vector3(0,-4,-7),0.0)
		cable.reset_chain(r.get_tether_lug_world()+Vector3.BACK,r.get_tether_lug_world())
		await create_timer(.5).timeout
		key(KEY_W,true)
		for i in 380:
			await physics_frame
			if r.get_tether_lug_world().z < -15.5:
				break
		var start_speed := r.linear_velocity.length()
		cable.reset_chain(post.global_position + Vector3.RIGHT * 1.9, r.get_tether_lug_world())
		var peak := 0.0
		var bend := 0.0
		var reach := 0.0
		for i in 275:
			await physics_frame
			peak = maxf(peak,cable.load_n)
			bend = maxf(bend,cable.last_wrap_angle_rad)
			reach = maxf(reach,-r.get_tether_lug_world().z)
			if cable.broken:
				break
		print("MEASURE live post ",kind," approach=",start_speed," N=",peak," angle=",bend," z=",reach," paid=",cable.slack_length," broken=",cable.broken," v=",r.linear_velocity)
		check(start_speed > 5.5 and peak > 1000.0 and bend>.5,"high-speed collision at post")
		check(cable.broken == (kind == "neutral"),"live post rating "+kind)
		if kind=="aramid":
			check(reach < 20.0 and cable.drum_locked,"vehicle cannot keep going")
		key(KEY_W,false)
		if cable.broken:
			await check_signal_loss(app)
			app.dive_hud._restart_button.pressed.emit()
			await frames(14)
			app = current_scene
			r = app.rov
			cable = app.tether
			check(not r.tether_link_lost and not cable.broken and r.controller.armed,"restart button restores dive")
