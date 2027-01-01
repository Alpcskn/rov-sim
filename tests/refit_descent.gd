extends "res://tests/refit_live.gd"

# A single launch. No reset_pose, cable reset, time scale or teleport after leaving the workshop.
func run():
	change_scene_to_file("res://scenes/workshop_scene.tscn")
	await frames(12)
	var shop=current_scene
	shop._on_variant_picked(8)
	shop._on_site_picked(3)
	shop._on_kit_picked(1)
	shop._on_auto_balance()
	await frames(5)
	shop._on_launch_dive()
	await frames(14)
	var app=current_scene
	var r=app.rov
	var line=app.tether
	r.pilot_gain=1.0
	var pressed:Dictionary={}
	var start=Engine.get_physics_frames()
	var last_report=-10.0
	var wrap_time:=0.0
	var old_time:=0.0
	var best:=0.0
	var last_progress:=0.0
	var stations=0
	var limits=[100.0,210.0,340.0]
	while true:
		var t=(Engine.get_physics_frames()-start)/60.0
		var p:Vector3=r.global_position
		var depth=-p.y
		# Start each descent beyond the shelf lip. Pass north of the basalt arch before descending below 190 m.
		var next_z=lerpf(18.0,-7.0,clampf((depth-16.0)/74.0,0,1))
		if depth>=90:
			next_z=lerpf(-22.0,-36.0,clampf((depth-90.0)/91.0,0,1))
		if depth>=199:
			next_z=-54.5
		var limit=16.0 if p.z>20.0 else (99.0 if p.z > -20.0 else (209.0 if p.z > -49.0 else 343.0))
		var cmds={KEY_W:p.z>next_z+.8,KEY_S:p.z<next_z-1.2,KEY_A:p.x>1.1,KEY_D:p.x< -1.1,KEY_SHIFT:depth<limit-.4,KEY_SPACE:depth>limit+1.7}
		for k in cmds:
			if cmds[k]!=pressed.get(k,false):
				key(k,cmds[k])
				pressed[k]=cmds[k]
		# Godot updates modifier flags on every synthetic keyboard event.
		if cmds[KEY_SHIFT] and not Input.is_physical_key_pressed(KEY_SHIFT):
			key(KEY_SHIFT,true)
		if line.wrap_active:
			if wrap_time==0.0:
				print("FIRST_WRAP ",p," contacts=",line.last_contact_count)
			wrap_time+=t-old_time
		old_time=t
		if depth-p.z>best+1.0:
			last_progress=t
			best=depth-p.z
		if t-last_report>=10.0 or depth>=limits[stations]:
			last_report=t
			print("CONTROL down=",Input.is_physical_key_pressed(KEY_SHIFT)," axis=",app.input_ctrl._smoothed_axes["heave"]," force=",line.last_force)
			print("DESCENT %.1f s pos %s yaw %.1f cable %.2f / %.1f m contacts %d wrap %.2f s" % [t,p,r.global_rotation_degrees.y,line.slack_length,line.max_tether_length,line.last_contact_count,wrap_time])
		if depth>=limits[stations]:
			check(line.tether_enabled and not r.damage.leak_detected and not r.damage.enclosure_imploded and line.slack_length<=390,"continuous "+str(limits[stations]))
			stations+=1
			if stations==3:
				break
		if t>1050.0 or t-last_progress>35.0 or r.damage.enclosure_imploded:
			check(false,"stopped near "+str(p))
			break
		await process_frame
	for k in pressed:
		key(k,false)
	await snap("descent")
	print("FINISH stations=",stations," failures=",errors," wrap_seconds=",wrap_time)
	quit(errors)
