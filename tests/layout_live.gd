extends "res://tests/refit_live.gd"

func shot(tag):
	if DisplayServer.get_name()!="headless":
		await snap("layout_"+tag)

func run():
	change_scene_to_file("res://scenes/workshop_scene.tscn")
	await frames(15)
	var shop=current_scene
	shop.console.show_page(0)
	shop._on_variant_picked(1)
	shop._on_site_picked(4)
	shop._on_kit_picked(0)
	shop._on_auto_balance()
	await frames(6)
	await shot("shop")
	shop._on_launch_dive()
	await frames(24)
	var app=current_scene
	var hud=app.dive_hud
	var r=app.rov
	var w=app.world_arena
	check(hud._vehicle_info.is_visible_in_tree(),"read-only vehicle card")
	check(hud._vehicle_name_lbl.text.contains("ANAKONDA") and hud._site_badge_lbl.text.contains("Fener"),"hull and site")
	check(hud._equipment_lbl.text.contains("LED") and not hud._equipment_lbl.text.contains("Lazer"),"actual lights only")
	check(not hud._variant_opt.visible and not hud._env_opt.visible and not hud._btn_ws_drawer.visible,"remove locked controls")
	check(not hud._btn_gripper.visible and not hud._btn_lasers.visible and not hud._sonar_panel.visible,"hide missing devices")
	check(not hud.has_signal("tool_selected") and not hud.has_signal("equipment_kit_selected"),"no dock switching")
	var front=r.config.get_front_tool_id()
	app._on_tool_selected(ROVToolManager.ToolType.LIFT_BAG)
	app._on_equipment_kit_selected("full_offshore_kit")
	key(KEY_T,true)
	await frames(3)
	key(KEY_T,false)
	check(r.config.get_front_tool_id()==front and not r.config.has_sonar,"dock cannot change kit or tool")
	await shot("launch")
	var p:Vector3=w.get_spawn_pos()+Vector3(6,0,-3)
	r.reset_pose(p)
	app.tether.reset_chain(w.tether_anchor_world,r.get_tether_lug_world(),w)
	await frames(6)
	check(not w.is_in_dock_zone(r.global_position) and not hud.has_signal("tool_selected") and not hud.has_signal("equipment_kit_selected"),"no open-water switching")
	await shot("open")
	hud.set_drawer_open(true)
	await shot("drawer")
	hud.set_drawer_open(false)
	app.open_cockpit_menu()
	await frames(4)
	var menu=app.main_menu
	check(not menu._leaf_btns.ws_fleet.visible and not menu._leaf_btns.ws_kits.visible and not menu._leaf_btns.env_water.visible and not menu._leaf_btns.ops_missions.visible,"compact pause")
	await shot("pause")
	menu.select_branch("workshop")
	check(menu.get_active_page()=="ws_balance","equipment branch opens a usable page")
	menu.select_branch("env")
	check(menu.get_active_page()=="env_sea","active sea controls")
	app.end_dive_to_menu()
	await frames(4)
	check(menu._site_btns.havuz.visible and not menu._site_btns.havuz.disabled,"switches return after dive ends")
	print("FINISH layout ",errors)
	quit(errors)
