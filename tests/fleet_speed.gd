extends "res://tests/refit_live.gd"

const FLEET := ["bluerov2_std","bluerov2_heavy","torpedo_hybrid","goliath_catamaran","micro_observer","piko4","marti6","akin6","atlas8"]
func run():
	var fleet: Array[ROVVehicle] = []
	var baseline := partial.has("--baseline")
	for id in FLEET:
		var cfg := ROVConfig.create_by_variant(id)
		var r := ROVVehicle.new()
		r.config = cfg.duplicate_config()
		root.add_child(r)
		r.wave_amplitude_m = 0.0
		fleet.append(r)
		for i in cfg.thrusters.size():
			var t := cfg.thrusters[i]
			var model := "M100" if id in ["micro_observer","piko4"] else ("UTRAS" if id in ["goliath_catamaran","atlas8"] or (id=="akin6" and i<4) else "MITRAS")
			var kgf := float({"M100":2.35,"MITRAS":3.0,"UTRAS":11.0}[model])
			var pod: Node3D = r._thruster_nodes[i]
			check(t.model==model and is_equal_approx(t.max_thrust_fwd_kgf,kgf) and pod.find_child("*"+("M100" if model=="M100" else model.capitalize())+"*",true,false)!=null, "spec "+id+" "+str(i+1))
		var sol := cfg.sync_assembly_hydrostatics()
		print("PROBE %s mass %.3f lift %.3f pitch %.2f roll %.2f zDrag %.2f" % [id, cfg.dry_mass_kg, sol.net_buoyancy_kgf, sol.static_pitch_deg, sol.static_roll_deg,cfg.drag_quad.z])
		if not baseline:
			check(absf(sol.net_buoyancy_kgf)<.4 and absf(sol.static_pitch_deg)<2.0 and absf(sol.static_roll_deg)<2.0,"stock trim "+id)
	for gain in [.5,1.0]:
		for i in fleet.size():
			var r := fleet[i]
			r.reset_pose(Vector3(i*12,-10,0))
			r.controller.set_mode(FlightController.Mode.DEPTH_HOLD,10,0,r.position)
			r.pilot_surge=1.0
			r.pilot_gain=gain
			r.battery_mah_used=0
		for frame in 10*Engine.physics_ticks_per_second:
			await physics_frame
		var fastest_other := 0.0
		for i in fleet.size():
			var r := fleet[i]
			var speed := -r.linear_velocity.z
			print("MEASURE %s %.0f%% %.3f m/s depth %.2f pitch %.2f roll %.2f A %.1f BMS %s" % [FLEET[i],gain*100,speed,-r.position.y,r.rotation_degrees.x,r.rotation_degrees.z,r.total_current_a,r.brownout_active])
			if i!=7: fastest_other=maxf(fastest_other,speed)
			if not baseline:
				check(speed>.25 and absf(r.position.y+10)<.6 and not r.brownout_active,"cruise "+FLEET[i])
		if not baseline:
			check(-fleet[7].linear_velocity.z>fastest_other*1.5, "AKIN speed advantage")
	for r in fleet: r.queue_free()
	var old := ROVConfig.create_default().to_dict()
	old.erase("motor_catalog")
	for t in old.thrusters:
		ROVConfig._apply_motor_rating(t,"T200")
	for i in 6:
		old.ballast_weights[i].mass_kg = .25 if i<2 else .50
	var upgraded := ROVConfig.from_dict(JSON.parse_string(JSON.stringify(old)))
	check(upgraded.thrusters[0].model=="MITRAS" and absf(upgraded.last_assembly_solution.net_buoyancy_kgf)<.3, "garage stock migration")
	old.thrusters[0].max_thrust_fwd_kgf=4.61
	check(ROVConfig.from_dict(old).thrusters[0].max_thrust_fwd_kgf==4.61, "manual motor preserved")
	await process_frame
	print("FINISH fleet failures=",errors)
	quit(errors)
