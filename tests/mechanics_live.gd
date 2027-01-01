extends "res://tests/refit_live.gd"

func launch(site,vehicle,tool):
	var shop=current_scene
	shop._on_variant_picked(vehicle)
	shop._on_site_picked(site)
	shop._on_kit_picked(0)
	shop._apply_front_tool(tool)
	shop._on_auto_balance()
	await frames(5)
	shop._on_launch_dive()
	await frames(18)

func ticks(n):
	for i in n:
		await physics_frame

func picture(name: String, point: Vector3, offset: Vector3):
	if DisplayServer.get_name()=="headless":
		return
	var cam:=Camera3D.new()
	current_scene.add_child(cam)
	cam.near=.008
	cam.fov=46
	cam.global_position=point+offset
	cam.look_at(point,Vector3.UP)
	cam.current=true
	await frames(4)
	var img=root.get_texture().get_image()
	check(img.save_png("res://.godot/phys_"+name+".png")==OK,"photo "+name)
	cam.queue_free()
	await frames(2)
	current_scene._apply_active_main_camera()

func park(r, p:Vector3):
	r.reset_pose(p,0)
	r.controller.set_mode(FlightController.Mode.DEPTH_HOLD,-p.y,0,p)
	current_scene.tether.reset_chain(current_scene.world_arena.tether_anchor_world,r.get_tether_lug_world(),current_scene.world_arena)
	await ticks(4)

func grasp(pool:bool):
	var app=current_scene
	var r=app.rov
	var w=app.world_arena
	var item=null
	for obj in w.interactables:
		if obj.has_method("grip_point") and (obj.global_position.z>7.6 if pool else str(obj.get_meta("label","")).contains("Eğitim")):
			item=obj
			break
	if item==null or r._grab_anchor==null:
		check(false,"load and arm required")
		return
	var p:Vector3=item.global_position
	if pool:
		await ticks(220)
	var offset:Vector3=r.to_local(r._jaw_tip())
	var pilot:Vector3=item.grip_point()-offset+Vector3.UP*.06
	await park(r,pilot+Vector3.BACK*.42)
	r.gripper_open=true
	app._on_tool_use_pressed()
	check(r.grabbed_item==null and item.global_position.distance_to(p)<.001,"no magnetic pickup at 42 cm")
	r.set_gripper_open(true,w)
	await park(r,pilot)
	var start:Vector3=item.global_position
	var gap:float=item.grip_point().distance_to(r._jaw_tip())
	app._on_tool_use_pressed()
	var snap_dist:float=start.distance_to(item.global_position)
	check(r.grabbed_item==item and snap_dist<.0001,"caught "+r.config.get_front_tool_id()+" gap %.3f snap %.5f m"%[gap,snap_dist])
	if r.grabbed_item==null:
		print("MEASURE ",r.gripper_status_text," jaw ",r._jaw_tip()," handle ",item.grip_point())
		return
	await ticks(12)
	var partial_dist:float=start.distance_to(item.global_position)
	check(partial_dist>.001 and partial_dist<gap,"partial approach %.4f m"%partial_dist)
	await ticks(38)
	check(item.grip_point().distance_to(r._jaw_tip())<.012,"handle at jaw")
	await picture("hold_pool" if pool else "hold",item.grip_point(),Vector3(.57,.15,-.25))
	key(KEY_SPACE,true)
	await ticks(390)
	key(KEY_SPACE,false)
	await ticks(35)
	var carried:Vector3=item.global_position
	check(r.grabbed_item==item and carried.y>p.y+.35,"physical lift %.3f m"%(carried.y-p.y))
	if r.grabbed_item==null:
		return
	app._on_tool_use_pressed()
	check(r.grabbed_item==null and item.global_position.distance_to(carried)<.001,"drop without snap")
	await ticks(90)
	check(item.global_position.y<carried.y-.04,"sinking %.3f m"%(carried.y-item.global_position.y))
	await ticks(520)
	var at_rest:Vector3=item.global_position
	await ticks(50)
	var base:float=-3.8 if pool else -7.7
	print("MEASURE sample ",p," release ",carried," settled ",at_rest)
	check(at_rest.y>base and at_rest.y<base+.23 and item.global_position.distance_to(at_rest)<.01,"stable floor or platform contact")
	w.reset_interactive_props()
	await ticks(25)
	check(item.global_position.distance_to(p)<.001 and item.velocity.length()<.001,"reset resting load")

func lift():
	var app=current_scene
	var r=app.rov
	var h=app.world_arena.hazards
	var m=h.heavy_salvage[0]
	var b=m.node
	var origin:Vector3=b.global_position
	var query=PhysicsRayQueryParameters3D.create(origin,origin+Vector3.UP*10,1,[b.get_rid(),r.get_rid()])
	var ceiling=r.get_world_3d().direct_space_state.intersect_ray(query)
	check(not ceiling.is_empty() and str(ceiling.collider.name).contains("CalibSlab"),"actual calibration deck above engine")
	await park(r,origin+Vector3(0,.46,-1.40))
	check(app.tether.last_force.length()<1.0 and not app.tether.wrap_active,"cable starts clear of deck")
	key(KEY_F,true)
	for k in 6:
		await ticks(60)
		print("MEASURE inflation ",m.inflate_pct," pilot=",r.global_position," gap=",r.global_position.distance_to(b.global_position)," force=",app.tether.last_force," prompt=",app.tool_mgr.live_prompt)
	key(KEY_F,false)
	await ticks(305)
	print("MEASURE lift ",origin," to ",b.global_position," attached=",m.bag_attached," inflated=",m.inflate_pct," blocked=",m.blocked," recovered=",m.recovered)
	var top:float=m.bag_collision.global_position.y + m.bag_collision.shape.height/2
	check(m.floating and m.blocked and not m.recovered and h.salvaged_heavy_count==0,"no credit below deck")
	check(top<=ceiling.position.y+.004 and top>ceiling.position.y-.05,"bag stops below deck top=%.4f ceiling=%.4f"%[top,ceiling.position.y])
	if not m.blocked:
		return
	await picture("deck",b.global_position+Vector3.UP*.62,Vector3(1.92,-.1,-.86))
	# No resets or position overrides during the lift or tow.
	key(KEY_F,true)
	key(KEY_W,true)
	var reached:float=b.global_position.z
	for i in 380:
		await physics_frame
		if r.global_position.z < -11.59:
			key(KEY_W,false)
		if i == 140:
			reached=b.global_position.z
			print("MEASURE tow ",b.global_position," pilot ",r.global_position," tow=",m.tow," blocked=",m.blocked)
		if not m.blocked:
			break
	key(KEY_W,false)
	key(KEY_F,false)
	await ticks(780)
	check(reached<origin.z-.25 and b.global_position.z< -10.3,"tow to open water")
	check(m.recovered and h.salvaged_heavy_count==1 and absf(b.global_position.y+.45)<.003,"surface recovery once "+str(b.global_position))
	h.reset_all()
	check(not m.floating and m.bag_collision.disabled and not m.blocked and b.global_position.distance_to(origin)<.001,"bag reset")
	var anchor=h.heavy_salvage[1]
	await park(r,anchor.node.global_position+Vector3(0,.45,1.45))
	key(KEY_F,true)
	await ticks(345)
	key(KEY_F,false)
	await ticks(1100)
	check(anchor.recovered and h.salvaged_heavy_count==1,"second load in open water "+str(anchor.node.global_position))

func cable():
	var app=current_scene
	var w=app.world_arena
	var hoop=w._site_glb_root.find_child("SlalomRing_0_Hoop_Col",true,false)
	if not is_instance_valid(hoop):
		check(false,"no slalom gate")
		return
	var sim:=TetherSim.new()
	app.add_child(sim)
	var normal:Vector3=hoop.global_basis.z.normalized()
	var radial:Vector3=hoop.global_basis.x.normalized()
	var origin:Vector3=hoop.global_position+radial*1.285
	var endpoint:Vector3=origin+radial*.51-normal*.30
	var anchor:Vector3=origin+normal*1.5
	var ex:Array[RID]=[app.rov.get_rid()]
	var space=app.get_world_3d().direct_space_state
	sim.reset_chain(anchor,endpoint)
	var count:=0
	var through:=0
	var tension:=0.0
	for step in range(110):
		var tip=endpoint.lerp(origin-radial*1.05-normal*.59,clampf(step/52.0,0,1))
		sim.step_physics(1./60.,tip,Vector3.ZERO,true,app.get_world_3d(),ex,w,"neutral",step>=78)
		if step in [0,50,77,93,109]:
			print("MEASURE gate step ",step," slack=",sim.slack_length," direct=",anchor.distance_to(tip)," contacts=",sim.last_contact_count," wrap=",sim.wrap_active, " tension=",sim.last_force.length())
		count=maxi(count,sim.last_contact_count)
		tension=maxf(tension,sim.last_force.length())
		var points=sim.get_node_positions()
		for i in range(1,points.size()):
			var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(points[i-1],points[i],1,ex))
			if not hit.is_empty() and hit.collider==hoop:
				through+=1
	sim.rebuild_mesh()
	check(count>0 and through==0 and sim.wrap_active and tension>1.0,"gate sweep contacts %d crossings %d max force %.1f N"%[count,through,tension])
	await picture("cable",origin,Vector3(1.34,.95,1.04))
	# Pull back along the incoming path and let the loop come off.
	for step in range(110):
		var tip=(origin-radial*1.05-normal*.59).lerp(endpoint,clampf(step/60.0,0,1))
		sim.step_physics(1./60.,tip,Vector3.ZERO,true,app.get_world_3d(),ex,w)
	check(not sim.wrap_active and sim.last_force.length()<.5,"gate disengages on return")
	sim.queue_free()


func run():
	change_scene_to_file("res://scenes/workshop_scene.tscn")
	await frames(14)
	for option in [["newton",0,0],["arm",1,1],["lift",0,0]]:
		if partial.has("--one") and not partial.has(option[0]):
			continue
		await launch(option[1],option[2],{"newton":"newton","arm":"heavy_arm_5dof","lift":"lift_bag"}[option[0]])
		var r=current_scene.rov
		var t=current_scene.tether
		print("MEASURE launch ",option[0]," tool=",r.config.get_front_tool_id()," line=",t.last_contact_count," wrap=",t.wrap_active)
		check(not t.wrap_active,"no spawn snag")
		if option[0]=="lift":
			await cable()
			if not partial.has("--cable-only"):
				await lift()
		else:
			await grasp(option[1]==1)
		current_scene.return_to_workshop()
		await frames(12)
	print("FINISH mechanics failures=",errors)
	quit(errors)

