extends SceneTree

var failures := 0

func _initialize():
	call_deferred("run")

func expect(ok: bool, tag: String):
	if not ok:
		failures += 1
		print("FAIL ",tag)

func wait_frames(n):
	for i in n:
		await process_frame

func snap(id):
	await wait_frames(6)
	root.get_texture().get_image().save_png("res://.godot/kesif_"+id+".png")

func check_outer_bed(w,space):
	var matches := 0
	var worst := 0.0
	var covers := {}
	for v in [Vector2(-106,-112),Vector2(101,-82),Vector2(66,56),Vector2(-86,39),Vector2(-19,-119),Vector2(0,-92)]:
		var a := Vector3(v.x,0,v.y)
		var skip: Array[RID] = []
		for layer in 12:
			var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(a,a+Vector3.DOWN*70,1,skip))
			if not hit:
				break
			if str(hit.collider.name).begins_with("SeabedTerrain"):
				worst=maxf(worst,absf(hit.position.y-w.get_seabed_height(v.x,v.y)))
				matches+=1
				break
			covers[hit.collider.name]=int(covers.get(hit.collider.name,0))+1
			skip.append(hit.rid)
	print("MEASURE ",w.dive_site_id," outer bed ",matches,"/6 max error ",worst," cover ",covers)
	expect(matches==6 and worst<.03,"outer terrain "+w.dive_site_id)


func run():
	if OS.get_cmdline_user_args().has("--floor-only"):
		var arena:=UnderwaterWorld.new()
		root.add_child(arena)
		await wait_frames(3)
		for i in range(4,11):
			expect(arena.load_dive_site(UnderwaterWorld.DIVE_SITES[i].id),"load "+str(i))
			await wait_frames(4)
			check_outer_bed(arena,arena.get_world_3d().direct_space_state)
		arena.queue_free()
		await wait_frames(3)
		print("FINISH failures=",failures)
		quit(failures)
		return
	change_scene_to_file("res://scenes/workshop_scene.tscn")
	await wait_frames(12)
	for vi in range(5,9):
		var shop = current_scene
		shop._on_variant_picked(vi)
		var c = shop._active_cfg
		var vid = c.variant_id
		var copy = c.duplicate_config()
		expect(copy.variant_id == vid and copy.crush_depth_m == c.crush_depth_m, "save "+vid)
		var b = ROVAssetLoader.build_builtin_rov(c)
		expect(b.ok and b.embedded_thrusters.size()==c.thrusters.size() and b.camera_gimbal!=null,"mount "+vid)
		for e in b.embedded_thrusters:
			expect(e.mount != null and e.propeller != null,"prop "+vid)
		print("HULL ",vid," slots=",b.slot_nodes.size()," props=",b.embedded_thrusters.size()," depth=",copy.crush_depth_m)
		b.node.free()
		for kit in [1,2,0]:
			shop._on_kit_picked(kit)
			shop._on_auto_balance()
			var saved = shop._active_cfg.foam_blocks.duplicate(true)
			shop._on_auto_balance()
			expect(saved == shop._active_cfg.foam_blocks, "balance "+vid+" kit "+str(kit))
			print("KIT ",vid," ",kit," ",shop._status_lbl.text)
		var cam := Camera3D.new()
		shop.add_child(cam)
		cam.current = true
		var target = shop.rov.global_position + Vector3.UP*0.012
		var offset = Vector3(.75,.41,-.85)*c.hull_size_hint.z*1.59
		cam.global_position = target + offset
		cam.look_at(target + Vector3(.85,0,.75)*offset.length()*.117)
		cam.fov=47 if vid=="piko4" else (32 if vid=="akin6" else 41)
		if vid=="akin6":
			cam.global_position = target + Vector3(0.86,0.68,0.83)*c.hull_size_hint.z*1.63
			cam.look_at(target + Vector3(-.83,0,.86)*offset.length()*.101)
		await snap(vid)
		cam.queue_free()
		await wait_frames(3)
	for pair in [[4,6],[5,8],[6,7],[7,5],[8,6],[9,8],[10,5],[3,8]]:
		var shop = current_scene
		shop._on_variant_picked(pair[1])
		shop._on_site_picked(pair[0])
		shop._on_kit_picked(1)
		shop._on_auto_balance()
		await wait_frames(4)
		shop._on_launch_dive()
		await wait_frames(16)
		var app = current_scene
		var w=app.world_arena
		var r=app.rov
		var id=w.dive_site_id
		var start=r.global_position
		expect(w.is_using_glb and id==UnderwaterWorld.DIVE_SITES[pair[0]].id,"site "+id)
		expect(w.is_in_dock_zone(start),"dock "+id)
		var key=InputEventKey.new()
		key.physical_keycode=KEY_W
		key.keycode=KEY_W
		key.pressed=true
		Input.parse_input_event(key)
		await create_timer(1.1).timeout
		key.pressed=false
		Input.parse_input_event(key)
		var dist=start.distance_to(r.global_position)
		expect(dist>0.12,"drive "+id)
		print("DRIVE ",id," ",r.config.variant_id," ",dist," start=",start," depth=",r.config.crush_depth_m," density=",w.get_water_density_kg_m3())
		await snap(id)
		if pair[0]==3:
			r.reset_pose(Vector3(0,-344,-54))
			await create_timer(9.0).timeout
			print("DEEP ",r.global_position," leak=",r.damage.leak_detected," imploded=",r.damage.enclosure_imploded)
			expect(not r.damage.leak_detected and not r.damage.enclosure_imploded and r.global_position.y < -340,"deep")
			await snap("deep")
		else:
			expect(w.world_border_bounds.size.x==240 and w.world_border_bounds.size.z==210,"expanded bounds "+id)
			expect(w.interactables.size()==3 and w.drop_zone_positions.size()==1,"sample bays "+id)
			expect(w.site_inspection_targets.size()==9,"targets "+id)
			var space=r.get_world_3d().direct_space_state
			var pos=Vector3(0,0,5)
			var hit=space.intersect_ray(PhysicsRayQueryParameters3D.create(pos,Vector3(0,-33,5),1))
			print("FLOOR ",id," ",hit.get("position")," analytic=",w.get_seabed_height(0,5))
			expect(hit.has("position") and abs(hit.position.y - w.get_seabed_height(0,5))<0.05,"floor "+id)
			check_outer_bed(w,space)
			expect(app.tether.max_tether_length>=235.0,"reel length "+id)
			for unit in w.interactables:
				var p:Vector3=unit.global_position
				var base=space.intersect_ray(PhysicsRayQueryParameters3D.create(p,p+Vector3.DOWN*.25,1,[unit.get_rid()]))
				expect(base and abs(p.y-base.position.y-.08)<.014,"stand "+id+" "+unit.name)
				var reach=space.intersect_ray(PhysicsRayQueryParameters3D.create(unit.grip_point()+Vector3(0,.06,.76),unit.grip_point()+Vector3.UP*.06,1,[unit.get_rid()]))
				expect(reach.is_empty(),"clear pickup "+id+" "+unit.name)
			var far_count:=0
			for st in w.site_inspection_targets:
				if st.pos.distance_to(start)>40:
					far_count+=1
				if st.pos.distance_to(w.interactables[1].global_position)<4:
					app.dive_hud.hide()
					var cam:=Camera3D.new()
					app.add_child(cam)
					cam.global_position=st.pos+Vector3(4.4,2.4,5.5)
					cam.look_at(st.pos+Vector3(0,1.3,-4))
					cam.current=true
					await snap(id+"_outer")
					app.dive_hud.show()
					cam.queue_free()
					await wait_frames(2)
					app._apply_active_main_camera()
				r.reset_pose(st.pos+Vector3(0,0,2.13))
				r.set_lights_enabled(true)
				r.light_level=0.5
				r.set_lasers_enabled(true)
				await wait_frames(6)
				var result=app.photo_sys.evaluate_best_target(r,w,w.hazards)
				var capture=app.photo_sys.capture_inspection_photo(root,r,w,w.hazards)
				expect(capture.ok and st.photographed,"capture "+id+" "+st.label)
				var ray=space.intersect_ray(PhysicsRayQueryParameters3D.create(st.pos+Vector3(0,0,1.85),st.pos-Vector3(0,0,.22),1))
				var delta=ray.get("position",Vector3.ZERO).distance_to(st.pos)
				for dx in [-0.18,0.0,0.18]:
					var aim=st.pos+Vector3(dx,0,0)
					var sight=space.intersect_ray(PhysicsRayQueryParameters3D.create(aim+Vector3(0,0,1.85),aim-Vector3(0,0,0.22),1))
					expect(not sight.is_empty() and str(sight.collider.name).begins_with("Instrument_navy"),"clear "+id+" "+st.label+" "+str(dx))
				if capture.ok:
					print("SAVED ",id," ",capture.file_path)
				print("PHOTO ",id," ",st.label," ",result.get("all_ok")," ",result.get("reason")," offset=",delta)
				expect(result.get("all_ok",false) and result.label == st.label and delta<.1,"panel "+id+" "+st.label)
			expect(far_count>=6,"remote targets "+id)
			print("MEASURE ",id," remote=",far_count," stations=",w.site_inspection_targets.size()," crates=",w.interactables.size())
		if pair[0] != 3:
			expect(app.photo_sys.certified_photos_count==9,"completion "+id)
		app.return_to_workshop()
		await wait_frames(10)
	print("FINISH failures=",failures)
	quit(failures)
