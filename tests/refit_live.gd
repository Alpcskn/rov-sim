extends SceneTree

# Live, non-headless regression run. Inputs and scene changes use the shipped workshop and pilot controllers.
var errors := 0
var partial := OS.get_cmdline_user_args()

func _initialize():
	call_deferred("run")

func check(ok: bool, msg: String):
	print("OK " if ok else "FAIL ", msg)
	if not ok:
		errors += 1

func frames(n: int):
	for i in n:
		await process_frame

func key(code,down):
	var e:=InputEventKey.new()
	e.keycode=code
	e.physical_keycode=code
	e.pressed=down
	Input.parse_input_event(e)

func snap(name):
	await frames(6)
	var out=root.get_texture().get_image()
	check(out!=null and out.save_png("res://.godot/rev_"+name+".png")==OK,"image "+name)

func inspect(shop,offset:Vector3,target:Vector3,name:String,fov=39.0):
	var camera:=Camera3D.new()
	shop.add_child(camera)
	camera.current=true
	camera.fov=fov
	camera.near=0.01
	var point:Vector3=shop.rov.global_position+target
	camera.global_position=point+offset
	var right:=Vector3.UP.cross(offset.normalized()).normalized()
	camera.look_at(point-right*offset.length()*.115, Vector3.UP)
	await snap(name)
	camera.queue_free()
	await frames(2)

func workshop():
	var shop=current_scene
	for i in 5:
		shop._on_variant_picked(i)
		var c=shop._active_cfg
		var id=c.variant_id
		shop._on_kit_picked(0)
		await frames(3)
		var r=shop.rov
		var layer=r._hull_container.find_child("ServiceLayer",true,false)
		check(layer!=null,"visual "+id)
		if i==4:
			var initial=layer.find_child("MantisSeat",true,false)
			check(initial!=null and not initial.visible,"hidden seat before auto")
		if i==1:
			shop._apply_front_tool("heavy_arm_5dof")
		elif i in [0,4]:
			shop._on_kit_picked(2 if i==0 else 1)
		shop._on_auto_balance()
		var before=c.foam_blocks.duplicate(true)
		shop._on_auto_balance()
		check(before==c.foam_blocks,"repeat "+id)
		await frames(3)
		r=shop.rov
		layer=r._hull_container.find_child("ServiceLayer",true,false)
		await frames(6)
		match i:
			0:
				shop._apply_cam_anchor("CamAnchor_TopSonar",true)
				await snap("kobra_top")
				await inspect(shop,Vector3(.05,.93,.22),Vector3(0,.06,0),"kobra")
				for block in c.foam_blocks:
					if block.id=="foam_fl":
						block.cut_scale_xyz=[.84,.76,.92]
				var cut=ROVAssetLoader.build_builtin_rov(c)
				for tag in ["FL","FR","AL","AR"]:
					var label=ROVAssetLoader.find_exact(cut.model_root,"Service_"+tag)
					check(label!=null and label.visible and label.scale.is_equal_approx(Vector3.ONE*label.scale.x),"service "+tag)
				cut.node.free()
			1:
				for deployed in [false,true]:
					var success=r.set_heavy_arm_deployed(deployed)
					var anim=r._heavy_arm_anim_player
					check(success and anim!=null,"arm deploy="+str(deployed))
					if success:
						await create_timer(anim.current_animation_length+.16).timeout
					await inspect(shop,Vector3(.984,.16,-.485),Vector3(0,-.05,-.15),"arm_"+str(deployed))
				await inspect(shop,Vector3(.62,.012,.06),Vector3(.11,-.074,.005),"gauge",32)
			2:
				await inspect(shop,Vector3(.94,.61,.19),Vector3.ZERO,"engin",40)
			3:
				await inspect(shop,Vector3(.31,.40,.79),Vector3(0,.08,.19),"golyat")
			4:
				var pad=r.find_child("ExtraFoam_foam_auto_r",true,false)
				var seat=layer.find_child("ConformalBase_iron",true,false)
				check(pad!=null and seat!=null and seat.is_visible_in_tree(),"mantis seat")
				if pad and seat:
					var gap=pad.position.y+pad.get_aabb().position.y-seat.get_aabb().end.y
					check(abs(gap)<.002,"pad gap mm "+str(gap*1000.0))
				await inspect(shop,Vector3(.395,.159,-.40),Vector3(0,.042,0),"mantis",35)
	shop._on_site_picked(3)
	check(shop._depth_warn_lbl.visible and shop._depth_warn_lbl.text.contains("390") and shop._depth_warn_lbl.text.contains("378"),"workshop cable risk "+shop._depth_warn_lbl.text.replace("\n"," / "))
	shop._on_variant_picked(8)
	check(shop._depth_warn_lbl.visible and shop._depth_warn_lbl.text.contains("400"),"workshop depth "+shop._depth_warn_lbl.text.replace("\n"," / "))
	await snap("budget")

func position_at(p:Vector3,yaw:float=0.0,tilt:float=0.0,light:float=0.5):
	var app=current_scene
	var r=app.rov
	r.reset_pose(p,yaw)
	r.adjust_fpv_tilt(tilt-r.fpv_tilt_deg)
	r.set_lights_enabled(light>0)
	r.light_level=light
	r.set_lasers_enabled(false)
	app.tether.reset_chain(app.world_arena.tether_anchor_world,r.get_tether_lug_world())
	await frames(10)

func is_clear(r,size:Vector3) -> bool:
	var shape:=BoxShape3D.new()
	shape.size=size
	var qp:=PhysicsShapeQueryParameters3D.new()
	qp.shape=shape
	qp.transform=r.global_transform
	qp.collision_mask=1
	qp.exclude=[r.get_rid()]
	return r.get_world_3d().direct_space_state.intersect_shape(qp,1).is_empty()

func arena(app):
	var r=app.rov
	app._on_mission_selected(7)
	await frames(5)
	check(is_clear(r,Vector3(1.12,.79,1.32)),"mission 07 expanded clearance "+str(r.global_position))
	await snap("salvage")
	key(KEY_W,true)
	await create_timer(1.0).timeout
	key(KEY_W,false)
	var yaw=r.global_rotation.y
	key(KEY_E,true)
	await create_timer(.94).timeout
	key(KEY_E,false)
	var before=app.tether.slack_length
	key(KEY_F6,true)
	await create_timer(.43).timeout
	var engaged=app.tether.last_reeling_in
	key(KEY_F6,false)
	check(abs(angle_difference(yaw,r.global_rotation.y))>.04,"turn "+str(r.global_rotation.y))
	check(engaged and app.tether.slack_length<before,"reel %.2f -> %.2f"%[before,app.tether.slack_length])
	var before_reverse:Vector3=r.global_position
	var rear:Vector3=r.global_basis.z
	key(KEY_S,true)
	await create_timer(1.65).timeout
	key(KEY_S,false)
	var astern:float=(r.global_position-before_reverse).dot(rear)
	check(astern>.15,"reverse from pier %.2f m"%astern)
	app._on_mission_selected(1)
	await frames(3)
	for i in 8:
		var p=app.world_arena.ring_positions[i]
		await position_at(p)
		check(is_clear(r,Vector3(1.05,.84,1.11)),"clear gate "+str(i+1))
	await position_at(Vector3(5.00,-3.04,-4.97),-20,0,.25)
	await snap("gates")

func pool(app):
	app.dive_hud.set_waypoints_enabled(false)
	await position_at(Vector3(-12.2,-2.85,7.59),180,0,0)
	await snap("chart")
	for x in [1.71,6.29]:
		var y=-3.8 if x<2 else -6.5
		await position_at(Vector3(x-1.52,y+1.74,4.34),-90,-47,0)
		await snap("pool_"+str(int(x)))
		check(abs(app.world_arena.get_seabed_height(x,0)-y)<.01,"pool "+str(y))

func dam(app):
	var w=app.world_arena
	w.set_world_markers_enabled(false)
	app.dive_hud.set_waypoints_enabled(false)
	await position_at(Vector3(0,-7.5,-16),0,0,.5)
	app.dive_hud.set_camera_view_mode(DiveHUD.CameraViewMode.CHASE_WITH_PIP)
	app._apply_active_main_camera()
	await frames(30)
	await snap("engin_water")
	app.dive_hud.set_camera_view_mode(DiveHUD.CameraViewMode.COCKPIT_FPV_MAIN)
	app._apply_active_main_camera()
	await position_at(Vector3(0,-14.5,-34.1),132,0,.5)
	await snap("joint")
	await position_at(Vector3(9.5,-14.5,-67),-9,0,.5)
	await snap("branch")
	for pair in [[0,-32],[0,-78],[18,-40],[-9.5,-67],[9.5,-67]]:
		await position_at(Vector3(pair[0],-14.5,pair[1]))
		check(is_clear(app.rov,Vector3(.69,.62,.94)),"clear joint "+str(pair))
	await position_at(Vector3(18,-14.5,-34.4),180,-14,.5)
	var z=app.rov.global_position.z
	key(KEY_W,true)
	await create_timer(2.3).timeout
	key(KEY_W,false)
	check(app.rov.global_position.z>z+.4,"unassisted exit direction "+str(app.rov.global_position))
	await snap("return")
	key(KEY_W,true)
	var elapsed=0.0
	while app.rov.global_position.z < -24.0 and elapsed<16.0:
		await create_timer(.25).timeout
		elapsed+=.25
	key(KEY_W,false)
	check(app.rov.global_position.z > -25.8,"bypass clear to reservoir "+str(app.rov.global_position))
	w.set_world_markers_enabled(true)
	app.dive_hud.set_waypoints_enabled(true)

func abyss(app):
	app.dive_hud.set_waypoints_enabled(false)
	var path=EnvironmentAssetLoader.get_site_manifest("abisal_cukur").waypoints
	var shape:=BoxShape3D.new()
	shape.size=Vector3(1.12,.79,1.32)
	var qp:=PhysicsShapeQueryParameters3D.new()
	qp.shape=shape
	qp.exclude=[app.rov.get_rid()]
	qp.collision_mask=1
	var space=app.rov.get_world_3d().direct_space_state
	for i in range(1,path.size()):
		var a=path[i-1]
		var b=path[i]
		var start=Vector3(a[0],a[1],a[2])
		var end=Vector3(b[0],b[1],b[2])
		qp.transform=Transform3D(Basis.IDENTITY,start)
		qp.motion=end-start
		var hit=space.cast_motion(qp)
		check(hit[0]>.999,"route %d clearance %.3f %s to %s"%[i,hit[0],start,end])
	for lane in [[105,5],[215,-26],[345,-52]]:
		var level=lane[0]
		await position_at(Vector3(5.6,2.1-level,lane[1]+4.5),0,0,.25)
		await snap("abyss_"+str(level))
		var r=app.rov
		var line=app.tether
		print("TETHER ",level," wrap=",line.wrap_active," contacts=",line.last_contact_count)
		check(line.tether_enabled and line.max_tether_length==390 and line.slack_length<=390 and not r.damage.leak_detected and not r.damage.enclosure_imploded,"abyss %s depth %.2f m cable %.1f / %.1f m"%[level,-r.global_position.y,line.slack_length,line.max_tether_length])

func run():
	change_scene_to_file("res://scenes/workshop_scene.tscn")
	await frames(14)
	if not partial.has("--sites-only"):
		await workshop()
	if not partial.has("--fleet-only"):
		for pair in [[0,3],[1,4],[2,2],[3,8]]:
			if partial.has("--recheck") and pair[0] not in [1,3]:
				continue
			if partial.has("--pool-only") and pair[0]!=1:
				continue
			var shop=current_scene
			shop._on_variant_picked(pair[1])
			shop._on_site_picked(pair[0])
			shop._on_kit_picked(1)
			shop._on_auto_balance()
			await frames(4)
			shop._on_launch_dive()
			await frames(14)
			var app=current_scene
			var r=app.rov
			var w=app.world_arena
			var layer=w._site_glb_root.get_node_or_null("ServiceLayer")
			check(layer!=null and w.is_using_glb,"world "+w.dive_site_id)
			var p=r.global_position
			key(KEY_W,true)
			await create_timer(.94).timeout
			key(KEY_W,false)
			check(p.distance_to(r.global_position)>.11,"live drive "+w.dive_site_id+" "+r.config.variant_id)
			match pair[0]:
				0: await arena(app)
				1: await pool(app)
				2: await dam(app)
				3: await abyss(app)
			app.return_to_workshop()
			await frames(10)
	print("FINISH failures=",errors)
	quit(errors)
