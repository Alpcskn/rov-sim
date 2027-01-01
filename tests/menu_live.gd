extends "res://tests/refit_live.gd"

func run():
	change_scene_to_file("res://scenes/workshop_scene.tscn")
	await frames(14)
	var shop = current_scene
	var ui = shop.console
	var session = root.get_node("GameSession")
	shop._on_tether_type_picked(0)
	await frames(3)
	check(ui.home.visible and not ui.bench.visible,"landing screen")
	if DisplayServer.get_name() != "headless":
		await snap("home")
	var nav = ui.home.find_children("*","Button",true,false)
	nav[2].pressed.emit()
	check(ui.bench.visible and ui.pages[0].visible,"workshop navigation")
	await frames(18)
	if DisplayServer.get_name() != "headless":
		await snap("shop")
	for i in shop.VARIANT_OPTIONS.size():
		shop._on_variant_picked(i)
		await frames(3)
		check(ui.stand.get_child_count()>0 and ui.cards[0].title.text.begins_with(shop.VARIANT_OPTIONS[i][1].get_slice(" (",0)),"preview "+shop.VARIANT_OPTIONS[i][0])
	for i in ui.tabs.size():
		ui.tabs[i].pressed.emit()
		await frames(3)
		check(ui.pages[i].is_visible_in_tree(),"tab "+str(i))
		for j in ui.pages.size():
			check(ui.pages[j].visible == (i==j),"tab isolation")
	ui.show_page(2)
	shop._on_tether_mode_picked(2)
	check(not shop._tether_type_opt.visible,"wireless hides type")
	shop._on_tether_mode_picked(0)
	shop._on_tether_type_picked(3)
	session.active_config.tether_type = "neutral"
	check(session.load_prefs() and session.active_config.tether_type=="aramid","saved cable selection")
	shop._on_variant_picked(7)
	shop._on_site_picked(0)
	await frames(16)
	check(shop._active_cfg.tether_type=="aramid" and shop._active_cfg.duplicate_config().tether_type=="aramid","cable survives hull and config changes")
	if DisplayServer.get_name() != "headless":
		await snap("cable")
		ui.show_page(3)
		await snap("map")
		key(KEY_ESCAPE,true)
		await frames(2)
		key(KEY_ESCAPE,false)
		check(ui.home.visible,"Esc returns to main screen")
		await snap("akin_home")
	ui.show_page(3)
	shop._on_site_picked(1)
	check(ui.mission.disabled and ui.mission.selected==0,"free dive on non-mission sites")
	shop._on_site_picked(0)
	ui.mission.select(1)
	ui.mission.item_selected.emit(1)
	check(not ui.mission.disabled and ui.site_info.text.contains("SLALOM"),"mission selection")
	var play = ui.home.find_children("*","Button",true,false)[0]
	ui.show_home()
	play.pressed.emit()
	await frames(18)
	check(current_scene.mission_mgr.active_mission == MissionManager.MissionType.SLALOM_RINGS,"mission selected from landing page")
	print("FINISH menu failures=",errors)
	quit(errors)
