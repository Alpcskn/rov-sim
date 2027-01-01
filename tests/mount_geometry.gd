extends "res://tests/refit_live.gd"
const Layout := preload("res://scripts/workshop/equipment_layout.gd")

func run():
	var vehicle:=ROVVehicle.new()
	root.add_child(vehicle)
	vehicle.freeze=true
	vehicle.physics_active=false
	var valid_angles := 0
	var faces := 0
	var rejected := 0
	for vid in ["bluerov2_std","bluerov2_heavy","torpedo_hybrid","goliath_catamaran","micro_observer","marti6","atlas8","piko4","akin6"]:
		var cfg := ROVConfig.create_by_variant(vid)
		cfg.apply_equipment_kit("full_offshore_kit")
		vehicle.rebuild_from_config(cfg,false)
		await frames(2)
		var layout := Layout.new()
		layout.setup(vehicle)
		var cam := layout.preset("camera","bottom")
		var rec := {"camera":cam}
		rec.merge(layout.ring(cam))
		check(layout.validate(rec).is_empty(),vid+" bottom camera and lighting")
		for id in ["sonar","altimeter","lasers"]:
			layout._records = rec.duplicate()
			rec[id] = layout.preset(id,{"sonar":"top","altimeter":"bottom","lasers":"front"}[id])
			check(layout.validate(rec).is_empty(),vid+" add "+id)
		for side in Layout.NORMALS:
			layout._records = {}
			var pose := layout.preset("camera",side)
			if layout.validate({"camera":pose}).is_empty():
				faces += 1
			var group := {"camera":pose}
			group.merge(layout.ring(pose))
			var why := layout.validate(group)
			if not why.is_empty():
				print("BLOCK ",vid," ",side," ",why)
				rejected+=1
		for id in ["camera","lasers","sonar","altimeter","led_0"]:
			for axis in [Vector3.RIGHT,Vector3.UP,Vector3.BACK]:
				for angle in [-45,-30,-15,15,30,45]:
					var old: Dictionary = rec[id]
					var rot := layout.place(id,old.face,Layout._vec(old.position),axis*angle)
					var base := Basis.from_euler(Layout.default_angles(id,old.face)*PI/180)
					var want := base*Basis.from_euler(axis*angle*PI/180)
					var got := Basis.from_euler(Layout._vec(rot.rotation_deg)*PI/180)
					var trial := rec.duplicate()
					trial[id]=rot
					if id=="camera":
						trial.merge(layout.ring(rot),true)
					if got.x.distance_to(want.x)<.0001 and got.y.distance_to(want.y)<.0001 and got.z.distance_to(want.z)<.0001 and layout.validate(trial).is_empty():
						valid_angles+=1
					else:
						print("ANGLE ",vid," ",id," ",axis," ",angle," ",layout.validate(trial))
		cfg.apply_mount_layout(rec)
		vehicle.rebuild_from_config(cfg,false)
		layout.setup(vehicle)
		check(layout.validate(rec).is_empty(),vid+" rebuild")
		check(vehicle._spotlights.size()==6 and vehicle._equipment_mounts.size()==8,vid+" lights and devices")
		for id in rec:
			var part: Node3D = vehicle._equipment_mounts.get(id)
			check(part!=null and part.has_node("MountSupport") and vehicle.to_local(part.global_position).distance_to(Layout._vec(rec[id].position))<.001,vid+" bracket "+id)
	check(faces==54,"54 single camera placements")
	check(valid_angles==810,"810 valid individual orientations")
	print("PROBE faces=",faces," blocked groups=",rejected," angles=",valid_angles)
	vehicle.queue_free()
	await frames(3)
	ROVAssetLoader._scene_cache.clear()
	ROVAssetLoader._mat_cache.clear()
	PBRMaterials._cache.clear()
	await frames(2)
	print("FINISH geometry ",errors)
	quit(errors)
