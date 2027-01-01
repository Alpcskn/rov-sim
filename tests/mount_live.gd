extends "res://tests/refit_live.gd"

func mouse(c: Control, p: Vector2, down: bool):
	var e := InputEventMouseButton.new()
	e.position = c.get_global_transform_with_canvas() * p
	e.global_position = e.position
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	root.push_input(e,true)

func click(c: Control):
	mouse(c,c.size*.5,true)
	mouse(c,c.size*.5,false)
	await frames(4)

func run():
	change_scene_to_file("res://scenes/workshop_scene.tscn")
	await frames(15)
	var shop = current_scene
	var ui = shop.console
	ui.show_page(0)
	await frames(4)
	await click(ui.tabs[5])
	var ed = ui.editor
	check(ed.enabled and ed.canvas.is_visible_in_tree(),"open placement from tab")
	if not ed.enabled:
		ui.show_page(5)
		await frames(5)
	await snap("layout_empty")
	for i in shop.VARIANT_OPTIONS.size():
		shop._on_variant_picked(i)
		shop._on_kit_picked(0)
		await frames(5)
		ed.select_part("camera")
		check(ed._records().is_empty(),"fresh hull %d" % i)
		await click(ed.ring_button)
		var r: ROVVehicle = shop.rov
		print("PROBE ",i," ",r.config.variant_id," ",ed.notice.text," ",r._equipment_mounts.keys()," ",r._spotlights.size())
		check(r._spotlights.size()==6 and ed._records().size()==5,"bottom camera + four lights + two headlights %d" % i)
		check(r.get_aux_camera()!=null and r.get_aux_camera().basis.z.dot(Vector3.UP)>.98,"bottom lens %d" % i)
		if i in [0,4,8]:
			await snap("layout_hull%d" % i)
	if not ed._records().has("camera"):
		quit(1)
		return
	shop._on_variant_picked(0)
	shop._on_kit_picked(0)
	await frames(5)
	ed.select_part("camera")
	var spot: Vector2 = ed._project(ed.preset)
	mouse(ed.canvas,spot,true)
	mouse(ed.canvas,spot,false)
	await frames(5)
	print("PROBE spot ",spot,ed.notice.text)
	check(ed._records().has("camera"),"click mount target")
	if not ed._records().has("camera"):
		quit(1)
		return
	var original: Dictionary = ed._records()
	var p: Vector2 = ed._project(original.camera)
	var dest := p+Vector2(32,5)
	mouse(ed.canvas,p,true)
	var move := InputEventMouseMotion.new()
	move.position = ed.canvas.get_global_transform_with_canvas()*dest
	move.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(move,true)
	mouse(ed.canvas,dest,false)
	await frames(5)
	check(ed._records()!=original,"move camera by dragging")
	var dial: HSlider = ed.angles[0]
	mouse(dial,dial.size*.5,true)
	var tilt: Vector2 = dial.size*Vector2(.59,.5)
	move.position = dial.get_global_transform_with_canvas()*tilt
	root.push_input(move,true)
	mouse(dial,tilt,false)
	await frames(4)
	check(ed._records().camera.offset[0]>5 and ed._records().camera.offset[0]<20,"angle applied by dragging slider")
	await click(ed.remove)
	check(not shop.rov.config.has_aux_camera(),"remove camera")
	await click(ed.ring_button)
	await click(ed.devices.led_0)
	var before: Dictionary = ed._records()
	ed._commit(ed._trial(ed.Layout._vec(before.camera.position)))
	await frames(4)
	check(ed._records()==before,"reject overlap without losing placement")
	print("PROBE clash ",ed.notice.text)
	await click(ed.faces.right)
	await click(ed.install)
	check(ed._records().led_0.face=="right" and not ed._records().camera.get("ring",false),"separate one light")
	await click(ed.remove)
	check(shop.rov._spotlights.size()==5 and ed._records().has("led_3"),"detach LED without renumbering")
	await click(ed.ring_button)
	for id in ["sonar","altimeter","lasers"]:
		await click(ed.devices[id])
		await click(ed.install)
		print("PROBE ",id," ",ed.notice.text)
		check(ed._records().has(id) and shop.rov._equipment_mounts.has(id),"mount "+id)
	await click(ed.devices.camera)
	await snap("layout_assembly")
	var data: Dictionary = ed._records()
	await click(ui.tabs[1])
	check(not ed.visible and ui.summary_panel.visible,"exit placement view")
	await snap("layout_equipment")
	await click(ui.tabs[5])
	check(ed._records()==data,"retained when changing tabs")
	shop._on_launch_dive()
	await frames(25)
	var app = current_scene
	var rov: ROVVehicle = app.rov
	check(rov.config.accessories.get("mount_layout",{})==data,"actual dive preserves placement")
	check(rov._spotlights.size()==6 and rov.get_aux_camera()!=null,"actual dive camera and 6 lights")
	check(rov._sonar_mount!=null and rov._altimeter_mount!=null and rov.config.has_lasers(),"active sensor mounts")
	check(rov._laser_tips.size()==2 and absf(rov._laser_tips[0].global_position.distance_to(rov._laser_tips[1].global_position)-.1)<.002,"laser pair keeps 10 cm spacing")
	check(rov.altimeter_valid and rov.altimeter_m>0,"mounted altimeter reports range")
	check(rov.sonar_contact_frame().basis.y.dot(rov.global_basis.y)>.99,"sonar heading follows mount")
	for i in range(2,6):
		check(rov._spotlights[i]!=null and rov._spotlights[i].global_basis.z.normalized().dot(rov.global_basis.y)>.99,"downward LED %d" % (i-1))
	for id in data:
		var node: Node3D = rov._equipment_mounts.get(id)
		check(node!=null and rov.to_local(node.global_position).distance_to(ed_vec(data[id].position))<.005,"world-space mount "+id)
	print("PROBE HUD ",app.dive_hud._equipment_lbl.text)
	await snap("layout_equipped")
	if rov.get_aux_camera()!=null:
		rov.get_aux_camera().current=true
		await snap("layout_under")
	print("FINISH mount ",errors)
	quit(errors)

func ed_vec(a: Array) -> Vector3:
	return Vector3(a[0],a[1],a[2])
