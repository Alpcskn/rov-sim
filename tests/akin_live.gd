extends "res://tests/refit_live.gd"

func run():
	var c := ROVConfig.create_by_variant("akin6")
	for density in [1025.0,1000.0]:
		var sol := c.sync_assembly_hydrostatics(density)
		print("MEASURE static ",density," mass ",c.dry_mass_kg," pitch ",sol.static_pitch_deg," net ",sol.net_buoyancy_kgf," cog ",c.cog_offset," cob ",c.cob_offset," cod ",c.cod_offset," drag ",c.drag_quad)
	var mix := ThrusterMixer.new()
	mix.rebuild(c)
	print("MEASURE forward ",mix.allocate_6dof(1,0,0,0,0,0)," right ",mix.allocate_6dof(0,0,0,0,1,0)," up ",mix.allocate_6dof(0,0,1,0,0,0))
	if partial.has("--trim"):
		quit(errors)
		return
	await drive()

func measure(r, tag):
	print("MEASURE ",tag," pos ",r.global_position," v ",r.linear_velocity," pitch/yaw/roll ",r.global_rotation_degrees," cmd ",Vector3(r.thruster_cmds[0],r.thruster_cmds[4],r.thruster_cmds[5])," amps ",r.total_current_a)

func drive():
	var graphics := DisplayServer.get_name() != "headless"
	change_scene_to_file("res://scenes/workshop_scene.tscn")
	await frames(14)
	var shop = current_scene
	shop._on_variant_picked(7)
	shop._on_site_picked(0)
	shop._on_kit_picked(0)
	await frames(5)
	var c: ROVConfig = shop._active_cfg
	check(shop._hydro_lbl.text.contains("A/D"), "workshop steering hint")
	check(c.duplicate_config().akin_quad and c.thrusters.size() == 6, "AKIN-6 configuration")
	var b := ROVAssetLoader.build_builtin_rov(c)
	check(b.ok and b.embedded_thrusters.size()==6, "six model mounts")
	for i in 6:
		var m = b.embedded_thrusters[i]
		var xf := ROVAssetLoader.local_transform_in(m.mount,b.node)
		var t := c.thrusters[i]
		check(m.propeller != null and xf.origin.distance_to(ROVConfig.get_thruster_pos_local(t))<0.001 and absf(xf.basis.z.dot(ROVConfig.get_thruster_force_dir_local(t)))>0.999,"mount M%d" % (i+1))
	b.node.free()
	if graphics:
		await inspect(shop,Vector3(.92,.52,.89),Vector3(0,.012,0),"akin_quad",37)
		await inspect(shop,Vector3(.15,.08,.86),Vector3(0,0,.36),"akin_tail",28)
	shop._on_launch_dive()
	await frames(14)
	var app = current_scene
	var r = app.rov
	print("PROBE start ",r.global_position," mode ",r.controller.mode," gain ",r.pilot_gain," tether ",app.tether.tether_enabled," armed ",r.controller.armed)
	check(app.tether.tether_enabled and r.config.akin_quad and r.mixer.akin_steering and r.pilot_gain==1.0,"quad dive preset")
	var start := Vector3(0,-4.0,-7.0)
	r.reset_pose(start,0.0)
	app.tether.reset_chain(app.world_arena.tether_anchor_world,r.get_tether_lug_world(),app.world_arena)
	await create_timer(.5).timeout
	measure(r,"idle")
	key(KEY_W,true)
	for i in 8:
		await create_timer(.5).timeout
		measure(r,"run "+str(i))
	if graphics:
		await snap("akin_dive")
	check(not r.brownout_active and r.battery_voltage>14.0,"cruise supply")
	check(minf(minf(r.thruster_actual[0],r.thruster_actual[1]),minf(r.thruster_actual[2],r.thruster_actual[3]))>.7, "all four stern motors active")
	var speed: float = -r.linear_velocity.z
	check(speed > 3.0 and absf(r.global_position.y-start.y)<0.6,"forward and depth")
	key(KEY_D,true)
	await create_timer(1.25).timeout
	measure(r,"D")
	check(r.global_rotation.y < -.15 and r.thruster_cmds[4]>.05,"bow to starboard")
	key(KEY_D,false)
	key(KEY_W,false)
	await create_timer(1.1).timeout
	measure(r,"coast")
	var dir:float=r.global_rotation.y
	key(KEY_Q,true)
	await create_timer(1.25).timeout
	measure(r,"Q")
	check(r.global_rotation.y>dir+.15 and r.thruster_cmds[4]<-.05,"bow to port")
	key(KEY_Q,false)
	await create_timer(.8).timeout
	var y:float=r.global_position.y
	key(KEY_SHIFT,true)
	await create_timer(1.5).timeout
	measure(r,"Shift")
	check(r.global_position.y<y-.24 and r.thruster_cmds[5]<-.1,"dive")
	key(KEY_SHIFT,false)
	await create_timer(1.1).timeout
	measure(r,"level")
	y=r.global_position.y
	key(KEY_SPACE,true)
	await create_timer(1.5).timeout
	measure(r,"Space")
	check(r.global_position.y>y+.24 and r.thruster_cmds[5]>.1,"climb")
	key(KEY_SPACE,false)
	await create_timer(1.1).timeout
	measure(r,"hold")
	key(KEY_S,true)
	await create_timer(1.5).timeout
	key(KEY_S,false)
	measure(r,"S")
	check(r.linear_velocity.dot(r.global_basis.z)>.8,"reverse")
	print("FINISH speed=",speed," failures=",errors)
	quit(errors)
