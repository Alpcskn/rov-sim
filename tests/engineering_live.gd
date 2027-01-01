extends "res://tests/refit_live.gd"

func run():
	change_scene_to_file("res://scenes/workshop_scene.tscn")
	await frames(14)
	var shop = current_scene
	shop._on_variant_picked(1)
	shop._on_kit_picked(2)
	shop.console.show_page(5)
	await frames(6)
	var ed = shop.console.editor
	ed.fit_ring()
	await frames(5)
	var saved: Dictionary = ed._records()
	check(saved.size()==5 and shop.rov._spotlights.size()==6,"full kit keeps two front lights and fits four new ones")
	var copy: ROVConfig = shop._active_cfg.duplicate_config()
	if saved.has("camera"):
		copy.accessories.mount_layout.camera.position[1]+=1
		check(saved==ed._records(),"independent design copy")
	copy.apply_equipment_kit("bare_2led")
	check(not copy.has_aux_camera() and copy.lights.size()==2 and not copy.accessories.has("mount_layout"),"new kit resets old mounts")
	key(KEY_F10,true)
	await frames(2)
	key(KEY_F10,false)
	await frames(26)
	var app = current_scene
	var ws: WorkshopController = app.workshop
	check(app.app_mode==app.AppMode.WORKSHOP,"F10 engineering")
	check(ws.config.accessories.get("mount_layout",{})==saved,"engineering receives mounted design")
	ws.switch_workshop_tab(WorkshopController.WorkshopTab.MECHANICS)
	await frames(4)
	check(ws._motor_preset_opt.item_count>1 and ws._fwd_kgf!=null,"motor settings available")
	var imports:=0
	for b in ws.find_children("*","Button",true,false):
		if b.is_visible_in_tree() and ("STEP" in b.text or "CAD" in b.text):
			print("PROBE legacy control ",b.text)
			imports+=1
	for fd in ws.find_children("*","FileDialog",true,false):
		if str(fd.filters).to_lower().contains(".step"):
			imports+=1
	check(imports==0,"no CAD/STEP button or file picker")
	await snap("layout_motors")
	ws.switch_workshop_tab(WorkshopController.WorkshopTab.BALANCE)
	await frames(6)
	check(ws._balance_tab.visible and ws._balance_tab._mount_hint.visible,"balance and placement guide")
	ws._balance_tab.run_auto_balance()
	await frames(4)
	check(ws.config.accessories.get("mount_layout",{})==saved,"balance preserves positions")
	await snap("layout_balance")
	key(KEY_F10,true)
	await frames(2)
	key(KEY_F10,false)
	await frames(16)
	check(app._dive_session_started and app.rov.config.accessories.get("mount_layout",{})==saved,"engineering to dive")
	check(not app.balance_tutorial._workshop_button.visible,"no workshop shortcut during dive")
	var front=app.active_config.get_front_tool_id()
	app._on_mission_selected(MissionManager.MissionType.HEAVY_SALVAGE_OPS)
	check(front==app.active_config.get_front_tool_id(),"mission cannot exchange mounted tool")
	await snap("layout_full")
	app.return_to_workshop()
	await frames(22)
	var returned=current_scene
	check(returned._active_cfg.accessories.get("mount_layout",{})==saved,"same vehicle when returning to bench")
	print("FINISH engineering ",errors)
	quit(errors)
