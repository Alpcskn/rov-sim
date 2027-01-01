extends "res://tests/refit_live.gd"

# Use the real panel, buttons and scene handoff. rope_dive_live.gd separately
# drives the vehicle at speed into a snag and a short drum.
func click_button(button: Button):
	check(button.is_visible_in_tree() and not button.disabled,button.text+" enabled")
	var point := button.get_global_rect().get_center()
	var move := InputEventMouseMotion.new()
	move.position = point
	root.push_input(move,true)
	await frames(1)
	for down in [true,false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = point
		root.push_input(e,true)
		await frames(2)
	await frames(14)

func snap_line(app):
	# Put the previous sample 10 cm before the lug, with no free line.
	var t: TetherSim = app.tether
	var lug: Vector3 = app.rov.get_tether_lug_world()
	t.max_tether_length = 2.9
	t.reset_chain(lug + Vector3.BACK*3.0, lug + Vector3.BACK*.1)
	await frames(5)
	check(t.broken and app.rov.tether_link_lost,"line failed")
	check(app.dive_hud._signal_lost_panel.is_visible_in_tree() and not app.dive_hud._ui_root.visible,"opaque screen replaces cockpit")

func run():
	change_scene_to_file("res://scenes/workshop_scene.tscn")
	await frames(12)
	var shop = current_scene
	shop.console.show_page(3)
	shop._on_variant_picked(0)
	shop._on_site_picked(0)
	shop._on_tether_mode_picked(0)
	shop._on_tether_type_picked(0)
	shop.console.mission.select(1)
	shop._on_launch_dive()
	await frames(18)
	var app = current_scene
	var mission := MissionManager.MissionType.SLALOM_RINGS
	check(app.mission_mgr.active_mission==mission,"started slalom")
	app.mission_mgr.elapsed_sec = 45.0
	app.mission_mgr._rings_done[0] = true
	app.dive_hud.set_camera_view_mode(DiveHUD.CameraViewMode.CHASE_WITH_PIP)
	app.dive_hud.set_drawer_open(true)
	await snap_line(app)
	var elapsed: float = app.mission_mgr.elapsed_sec
	await frames(8)
	check(app.mission_mgr.elapsed_sec==elapsed,"timer stopped")
	await click_button(app.dive_hud._restart_button)
	check(not is_instance_valid(app),"restart button reloads scene")
	app = current_scene
	check(app.mission_mgr.active_mission==mission and app.mission_mgr.elapsed_sec<4.0 and not app.mission_mgr._rings_done[0],"slalom restarts with fresh timer and rings")
	check(app.world_arena.dive_site_id=="baslangic" and app.active_config.variant_id=="bluerov2_std","restart keeps site and vehicle")
	check(app.rov.controller.armed and not app.tether.broken and app.dive_hud._ui_root.visible,"drive and video back")
	if DisplayServer.get_name() != "headless":
		await snap("restarted")
	# Verify the existing implosion panel still recovers without a cable failure.
	app.rov.damage.enclosure_imploded = true
	await frames(6)
	check(app.dive_hud._signal_lost_panel.visible and app.dive_hud._signal_lost_title.text.contains("HAZNE"),"implosion panel still appears")
	await click_button(app.dive_hud._restart_button)
	check(is_instance_valid(app) and not app.rov.damage.enclosure_imploded and not app.dive_hud._signal_lost_panel.visible,"ordinary rescue still works")
	await snap_line(app)
	await click_button(app.dive_hud._restart_button.get_parent().get_child(1))
	shop = current_scene
	check(shop.console.bench.visible,"workshop button opens hangar")
	shop._on_site_picked(1)
	shop._on_launch_dive()
	await frames(16)
	app = current_scene
	await snap_line(app)
	await click_button(app.dive_hud._restart_button.get_parent().get_child(2))
	check(current_scene.console.home.visible,"main menu button exits dive")
	print("FINISH signal loss failures=",errors)
	quit(errors)
