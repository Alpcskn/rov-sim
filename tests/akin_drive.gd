extends "res://tests/refit_live.gd"

# Same starting depth, still water, 100% gain, no site or cable. Independent lanes.
func run():
	var fleet: Array[ROVVehicle] = []
	for i in 3:
		var r := ROVVehicle.new()
		if i == 0:
			# Simulate a garage file from before the quad refit.
			var save := ROVConfig.create_torpedo_auv().to_dict()
			save.variant_id = "akin6"
			save.erase("akin_quad")
			r.config = ROVConfig.from_dict(save)
		else:
			r.config = ROVConfig.create_by_variant("akin6")
		root.add_child(r)
		var p := Vector3(i*12,-10,0)
		r.reset_pose(p)
		r.controller.set_mode(FlightController.Mode.MANUAL if i==2 else FlightController.Mode.DEPTH_HOLD,10,0,p)
		r.wave_amplitude_m = 0.0
		r.pilot_gain = 1.0
		r.pilot_surge = 1.0
		fleet.append(r)
		check(r.mixer.akin_steering == (i>0) and r._propeller_nodes.size()==6 and not r._propeller_nodes.has(null), "layout lane %d" % i)
	var hz := Engine.physics_ticks_per_second
	for sec in 30:
		for frame in hz:
			await physics_frame
		if sec in [0,2,4,9,19,29]:
			for i in 3:
				var r := fleet[i]
				print("MEASURE %ds lane %d v %.3f depth %.2f pitch %.2f esc %.2f A %.1f V %.1f sag %s" % [sec+1,i,-r.linear_velocity.z,-r.position.y,r.rotation_degrees.x,r.max_esc_temp_c,r.total_current_a,r.battery_voltage,r.brownout_active])
	var old := fleet[0]
	var quad := fleet[1]
	check(-quad.linear_velocity.z > -old.linear_velocity.z * 1.35, "speed gain with depth hold")
	check(absf(quad.position.y + 10.0) < .1 and not quad.brownout_active, "30s level cruise and battery")
	check(absf(fleet[2].position.y + 10.0) < 1.0 and -fleet[2].linear_velocity.z > 3.8, "manual cruise")
	check(not old.config.akin_quad and old._propeller_nodes[2].name.contains("FwdLat"), "legacy bow mount")
	var test_cfg := quad.config.duplicate_config()
	var mix := ThrusterMixer.new()
	for i in 6:
		test_cfg.thrusters[i].failed = true
		mix.rebuild(test_cfg)
		var cmds := mix.allocate_6dof(1,0,1,0,1,0)
		check(is_zero_approx(cmds[i]),"failed motor M%d zero" % (i+1))
		test_cfg.thrusters[i].failed = false
	test_cfg.ardusub_software = {"mixer_mode":"custom_ardusub","motor_matrix_nx6":[[0,0,0,0,1,0]]}
	mix.rebuild(test_cfg)
	check(mix.use_custom_ardusub_matrix and not mix.akin_steering,"custom ArduSub priority")
	for kit in ["bare_2led", "inspection_kit", "full_offshore_kit"]:
		var kit_cfg := ROVConfig.create_by_variant("akin6")
		kit_cfg.apply_equipment_kit(kit)
		HydrostaticAssemblySolver.auto_balance_config(kit_cfg,.16,1025)
		var blocks := kit_cfg.foam_blocks.duplicate(true)
		HydrostaticAssemblySolver.auto_balance_config(kit_cfg,.16,1025)
		check(kit_cfg.foam_blocks==blocks, "stable foam "+kit)
	for lane in 3:
		var r := fleet[lane]
		r.reset_pose(Vector3(lane*12,-10,0))
		r.config = ROVConfig.create_by_variant("akin6")
		r.rebuild_from_config(r.config,false)
		r.pilot_surge = 0.0 if lane==0 else 1.0
		r.controller.set_mode(FlightController.Mode.DEPTH_HOLD,10,0,r.position)
		r.pilot_heave = -0.78 if lane < 2 else 0.0
		r.pilot_sway = 1.0 if lane==2 else 0.0
	for sec in 8:
		if sec==4:
			for r in fleet:
				r.pilot_heave=0
				r.pilot_sway=0
		for frame in hz: await physics_frame
		if sec == 3:
			check(absf(fleet[0].position.z)<.10 and fleet[0].position.y < -11, "stationary dive")
			check(quad.position.y < -12 and quad.rotation_degrees.x < -5.0,"cruise dive")
			check(fleet[2].position.x>28.0 and absf(fleet[2].position.y+10)<0.5,"cruise turn")
		if sec in [1,3,5,7]:
			for i in 3:
				var r:=fleet[i]
				print("MEASURE move %d %d " % [sec+1,i],r.position," rot ",r.rotation_degrees," V ",r.linear_velocity)
	check(absf(quad.rotation_degrees.x)<1.0 and absf(quad.linear_velocity.y)<.10,"return to level attitude")
	quad.reset_pose(Vector3(12,-10,0))
	quad.pilot_surge = -1.0
	for i in 8:
		for frame in hz: await physics_frame
		print("MEASURE backing ",i," pos ",quad.position," pitch ",quad.rotation_degrees.x," cmds ",quad.thruster_cmds[0]," ",quad.thruster_cmds[2]," ",quad.thruster_cmds[5])
	print("MEASURE reverse ",quad.linear_velocity," pitch ",quad.rotation_degrees.x)
	check(quad.linear_velocity.z>1.0 and absf(quad.rotation_degrees.x)<8,"controlled reverse")
	quad.pilot_gain = .75
	quad.rebuild_from_config(quad.config)
	check(quad.pilot_gain == .75, "gain retained on rebuild")
	quad.rebuild_from_config(ROVConfig.create_torpedo_auv())
	check(quad.pilot_gain == .5 and not quad.mixer.akin_steering, "ENGIN-X gain and mixer restored")
	for r in fleet:
		r.queue_free()
	print("FINISH bench failures=",errors)
	await process_frame
	quit(errors)
