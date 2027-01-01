extends "res://tests/mechanics_live.gd"

func press(code, duration := 1):
	key(code,true)
	await frames(duration)
	key(code,false)
	await frames(2)

func run():
	change_scene_to_file("res://scenes/workshop_scene.tscn")
	await frames(14)
	await launch(4,1,"heavy_arm_5dof")
	var app=current_scene
	var r=app.rov
	var w=app.world_arena
	var arm=r.manipulator
	await frames(28)
	var sample=w.interactables[0]
	var tip_local:Vector3=r.to_local(r._jaw_tip())
	var start:Vector3=sample.grip_point()-tip_local+Vector3.UP*.054
	await park(r,start+Vector3.UP*.56)
	await press(KEY_F2)
	check(arm.active and app._arm_camera==root.get_camera_3d(),"F2 arm view")
	if not arm.active:
		quit(1)
		return
	for k in [KEY_A,KEY_SPACE,KEY_S,KEY_Q]:
		var before:Vector4=arm.angles
		await press(k,7)
		print("MEASURE ",k," ",arm.angles," local ",r.to_local(r._jaw_tip()))
		check(before.distance_to(arm.angles)>5,"independent axis "+str(k))
		check(abs(r.pilot_surge)+abs(r.pilot_sway)+abs(r.pilot_heave)+abs(r.pilot_yaw)<.001,"no pilot thrust")
	var chosen:Vector4=arm.angles
	check(tip_local.distance_to(r.to_local(r._jaw_tip()))>.08,"real articulated reach")
	await press(KEY_F2)
	check(not arm.active and arm.angles.is_equal_approx(chosen) and app._arm_camera!=root.get_camera_3d(),"travel with retained pose")
	await press(KEY_F2)
	await press(KEY_HOME)
	await frames(20)
	check(arm.angles.is_equal_approx(arm.HOME),"home")
	# This handle is outside the normal grab radius. Swing the boom with a
	# fixed hull and put a real collision plate across its travel first.
	r.freeze = true
	await park(r,start+Vector3(.187,0,-.05))
	var fixed:Vector3=r.global_position
	check(r.find_grip_target(w)==null,"side handle initially out of reach")
	await press(KEY_F2)
	var wall:=StaticBody3D.new()
	var col:=CollisionShape3D.new()
	var box:=BoxShape3D.new()
	box.size=Vector3(.018,.4,.52)
	col.shape=box
	wall.add_child(col)
	app.add_child(wall)
	wall.global_position=r._jaw_tip()+Vector3.LEFT*.096
	await frames(3)
	await press(KEY_A,9)
	check(arm.blocked and arm.angles.x<15,"solid barrier stops articulated reach")
	wall.queue_free()
	await frames(3)
	await press(KEY_HOME)
	await frames(12)
	await press(KEY_A,10)
	check(r.global_position.distance_to(fixed)<.001 and r.find_grip_target(w)==sample,"side reach without moving hull")

	print("MEASURE box=",sample.global_position," tip=",r._jaw_tip()," delta=",sample.grip_point()-r._jaw_tip()," target=",r.find_grip_target(w))
	if DisplayServer.get_name()!="headless":
		await snap("arm_ready")
	await press(KEY_F)
	await frames(8)
	check(r.grabbed_item==sample,"grip new bay")
	check(w.get_primary_waypoint(0,r,null).pos==w.recovery_basket_pos,"carrying points to tray")
	await press(KEY_SPACE,9)
	check(r.grabbed_item==sample and arm.angles.y>30,"raise by shoulder")
	var initial:Basis=sample.global_basis
	await press(KEY_Q,10)
	print("MEASURE roll=",arm.angles.w," blocked=",arm.blocked," error=",sample.grip_point().distance_to(r._jaw_tip())," status ",r.gripper_status_text)
	check(r.grabbed_item==sample and initial.y.angle_to(sample.global_basis.y)>.35 and sample.grip_point().distance_to(r._jaw_tip())<.015,"wrist rotates held payload")
	if DisplayServer.get_name()!="headless":
		await snap("arm_rotated")
	await press(KEY_F2)
	await frames(4)
	check(r.grabbed_item==sample and arm.angles.w>15,"return to pilot holding rotated load")
	await press(KEY_F)
	var released:Vector3=sample.global_position
	await frames(16)
	check(r.grabbed_item==null and sample.global_position.y<released.y-.015,"released sample sinks")
	# Isolate the pickup, contact and deposit tests from the time taken to
	# drive between bays. Physics and input run at each test position.
	var remote=w.interactables[1]
	await park(r,remote.grip_point()-tip_local+Vector3.UP*.055)
	await press(KEY_F2)
	await press(KEY_F)
	await frames(9)
	check(r.grabbed_item==remote,"remote station pickup")
	var blocker:=StaticBody3D.new()
	var guard:=CollisionShape3D.new()
	guard.shape=box
	blocker.add_child(guard)
	app.add_child(blocker)
	blocker.global_position=remote.global_position+Vector3(.153,-.15,0)
	await frames(2)
	await press(KEY_Q,10)
	check(arm.blocked and arm.angles.w<20 and r.grabbed_item==remote,"held box cannot roll through plate")
	blocker.queue_free()
	await frames(2)
	await park(r,w.recovery_basket_pos+remote.handle-tip_local+Vector3.UP*.25)
	await press(KEY_F)
	check(remote.get_meta("done") and w.recovered_items.size()==1 and remote.global_basis.is_equal_approx(Basis.IDENTITY),"crate delivered upright in tray")
	app.return_to_workshop()
	await frames(15)
	await launch(4,1,"newton")
	await press(KEY_F2)
	check(not current_scene.rov.manipulator.active and current_scene.rov.config.get_gripper_type()=="newton","Newton retains pilot mode")
	var vehicle=current_scene.rov
	vehicle.freeze=true
	for option in WorkshopScene.VARIANT_OPTIONS + [["custom","CAD"]]:
		var vid:String=option[0]
		if vid!="custom" and not ROVAssetLoader.variant_has_slot(vid,"Slot_HeavyArm"):
			print("MEASURE no arm slot ",vid)
			continue
		var cfg=ROVConfig.create_bluerov2_standard() if vid=="custom" else ROVConfig.create_by_variant(vid)
		if vid=="custom":
			cfg.cad_file_path="res://sample_cad/kesif_torpido_rov.obj"
		cfg.set_front_tool("heavy_arm_5dof")
		vehicle.rebuild_from_config(cfg,false)
		await frames(22)
		await press(KEY_F2)
		var neutral:Vector3=vehicle._jaw_tip()
		await press(KEY_D,4)
		check(vehicle.manipulator.active and neutral.distance_to(vehicle._jaw_tip())>.025,"rig moves "+vid)
		await press(KEY_F2)
	print("FINISH ",errors)
	quit(errors)
