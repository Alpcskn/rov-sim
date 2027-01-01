extends SceneTree

var errors := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, msg: String):
	print("OK " if ok else "FAIL ", msg)
	if not ok:
		errors += 1

func probe(t: TetherSim, site: Node3D, width: float, near_tip: bool, clearance := 0.025):
	var post := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width,2.2,width)
	col.shape = box
	post.add_child(col)
	site.add_child(post)
	post.global_position = Vector3(12,-5,-5)
	await physics_frame
	await physics_frame
	var anchor := Vector3(12,-5,-3.5)
	var start := Vector3(12.45,-5,-5.2)
	var end := Vector3(10.85,-5,-5.45)
	if near_tip:
		start.z = -5.0-width*.5-clearance
		end.z = start.z
		end.x = 12.25 if clearance > .5 else 11.7
	t.reset_chain(anchor,start)
	var interior := AABB(post.global_position - box.size * .5,box.size).grow(-.002)
	var hits := 0
	var max_force := 0.0
	var violations := 0
	var switched_side := false
	var worst := 0.0
	for i in 42:
		var lug := start.lerp(end,clampf(i / 10.0,0,1))
		if not near_tip and i >= 18:
			lug.x -= (i-18)*.09
		var result := t.step_physics(.016,lug,Vector3.ZERO,true,site.get_world_3d())
		hits = maxi(hits,t.last_contact_count)
		max_force = maxf(max_force,t.last_force.length())
		var pts := t.get_node_positions()
		var crossed := false
		for k in range(1,pts.size()):
			if interior.intersects_segment(pts[k-1],pts[k]) != null:
				crossed = true
			worst = maxf(worst, pts[k].distance_to(pts[k-1]))
		# Signed crossings cancel doubled-back slack. A change in winding
		# means the chain jumped through the pillar between frames.
		var winding := 0
		for k in range(1,pts.size()):
			if (pts[k-1].z >= -5) != (pts[k].z >= -5):
				var crossing := pts[k-1].lerp(pts[k],(-5.-pts[k-1].z)/(pts[k].z-pts[k-1].z))
				if crossing.x < 12.0 - width * 0.5:
					winding += 1 if pts[k-1].z > pts[k].z else -1
		switched_side = switched_side or winding != 0
		if crossed:
			if violations==0 or i==41:
				print("MEASURE first or final ",i," ",pts)
			violations+=1
	check((hits>0 if clearance < .05 else hits==0) and violations==0 and not switched_side,"post %.3f near=%s collisions=%d violations=%d force=%.2f longest=%.3f"%[width,near_tip,hits,violations,max_force,worst]+" side_jump="+str(switched_side))
	post.queue_free()
	await physics_frame

func run():
	var scene := Node3D.new()
	root.add_child(scene)
	var t := TetherSim.new()
	scene.add_child(t)
	for w in [.32,.048]:
		for near in [false,true]:
			await probe(t,scene,w,near)
	# Negative control. Route both ends on the same side of the post.
	await probe(t,scene,.048,true,.65)
	var anchor := Vector3(0,-2,0)
	t.reset_chain(anchor,Vector3(0,-2,-3))
	for i in range(90):
		t.step_physics(1./60.,Vector3(0,-2,-3-i*.06),Vector3.ZERO,true)
	var extended := t.slack_length
	for i in range(120):
		t.step_physics(1./60.,Vector3(0,-2,-8.34+i*.06),Vector3.ZERO,true)
	check(absf(t.slack_length-extended)<.01,"no extra payout on return %.2f -> %.2f"%[extended,t.slack_length])
	for i in range(240):
		t.step_physics(1./60.,Vector3(0,-2,-1.20),Vector3.ZERO,true,null,[],null,"neutral",true)
	check(absf(t.get_rest_length_sum()-t.slack_length)<.001,"short reel %.3f actual %.3f"%[t.slack_length,t.get_rest_length_sum()])
	print("FINISH tether failures=",errors)
	quit(errors)
