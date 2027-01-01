extends "res://tests/mechanics_live.gd"

# Launch into Poyraz and drive AKIN toward the east transformer without relocating.
func run():
	change_scene_to_file("res://scenes/workshop_scene.tscn")
	await frames(14)
	var shop=current_scene
	shop._on_variant_picked(7)
	shop._on_site_picked(6)
	shop._on_kit_picked(1)
	shop._on_auto_balance()
	await frames(4)
	shop._on_launch_dive()
	await frames(22)
	var app=current_scene
	var r=app.rov
	var start:Vector3=r.global_position
	var yaw:float=-atan2(68.0,38.0)
	r.reset_pose(start,rad_to_deg(yaw))
	r.controller.set_mode(FlightController.Mode.DEPTH_HOLD,-start.y,yaw,start)
	app.tether.physics_mode=TetherSim.PhysicsMode.REALISTIC
	app.tether.reset_chain(app.world_arena.tether_anchor_world,r.get_tether_lug_world(),app.world_arena)
	print("MEASURE departure ",start," cable ",app.tether.max_tether_length)
	key(KEY_W,true)
	for i in 65:
		await frames(10)
		if i%6==0:
			print("MEASURE transit ",r.global_position," payout ",app.tether.slack_length," heading ",r.rotation_degrees.y)
		if r.global_position.distance_to(start)>72 or r.tether_link_lost:
			break
	key(KEY_W,false)
	await frames(3)
	var distance:float=start.distance_to(r.global_position)
	print("MEASURE sailed ",distance," line ",app.tether.slack_length," pos ",r.global_position)
	check(distance>66 and r.global_position.x>36,"drive beyond former border")
	check(not r.tether_link_lost and app.tether.slack_length>65,"live line pays out")
	await snap("transit")
	print("FINISH transit failures=",errors)
	quit(errors)
