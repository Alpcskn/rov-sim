extends "res://tests/refit_live.gd"

func run():
	var fleet: Array[ROVVehicle] = []
	for gain in [0.25,0.50,0.75,1.0]:
		var r := ROVVehicle.new()
		r.config=ROVConfig.create_by_variant("akin6")
		root.add_child(r)
		r.reset_pose(Vector3(fleet.size()*12,-10,0))
		r.controller.set_mode(FlightController.Mode.DEPTH_HOLD,10,0,r.position)
		r.pilot_surge=-1.0
		r.pilot_gain=gain
		r.wave_amplitude_m=0
		fleet.append(r)
	var max_pitch := 0.0
	var max_depth_error := 0.0
	for sec in 14:
		for frame in Engine.physics_ticks_per_second:
			await physics_frame
			for r in fleet:
				max_pitch = maxf(max_pitch, absf(r.rotation_degrees.x))
				max_depth_error = maxf(max_depth_error, absf(r.position.y+10))
		var a := "MEASURE rev %d " % sec
		for r in fleet: a += "%.2f/%.1f  " % [r.rotation_degrees.x,r.linear_velocity.z]
		print(a)
	check(max_pitch < 4,"reverse peak pitch %.2f deg"%max_pitch)
	check(max_depth_error < .4,"reverse peak depth error %.2f m"%max_depth_error)
	var previous := 0.0
	for r in fleet:
		check(r.linear_velocity.z>previous,"reverse gain %.2f"%r.pilot_gain)
		previous=r.linear_velocity.z
		r.queue_free()
	await process_frame
	print("FINISH reverse failures=",errors)
	quit(errors)
