extends "res://tests/refit_live.gd"

func check_layouts():
	var scope := CockpitWidgets.new()
	for option in WorkshopScene.VARIANT_OPTIONS:
		var cfg := ROVConfig.create_by_variant(option[0])
		scope.thrusters_cfg = cfg.thrusters
		scope.quad_stern = cfg.akin_quad
		var points := scope._motor_positions()
		var badges: Array[Rect2] = []
		var clear := points.size() == cfg.thrusters.size()
		for i in points.size():
			var axis := ROVConfig.get_thruster_force_dir_local(cfg.thrusters[i])
			var half := Vector2(17 if absf(axis.y) > .65 else 10,10)
			var badge := Rect2(points[i]-half,half*2)
			for other in badges:
				if other.intersects(badge):
					clear = false
			badges.append(badge)
		check(clear, "separate motor badges " + cfg.variant_id)
	scope.free()

func run():
	check_layouts()
	var prefix := "cockpit"
	change_scene_to_file("res://scenes/workshop_scene.tscn")
	await frames(15)
	var shop = current_scene
	shop.console.show_page(0)
	shop._on_variant_picked(0)
	shop._on_site_picked(3)
	shop._on_kit_picked(0)
	await frames(5)
	shop._on_launch_dive()
	await frames(30)
	var app = current_scene
	var hud: DiveHUD = app.dive_hud
	var rov: ROVVehicle = app.rov
	var scope: CockpitWidgets = hud._cockpit
	hud.set_camera_view_mode(DiveHUD.CameraViewMode.CHASE_WITH_PIP)
	app._apply_active_main_camera()
	await frames(86)
	check(scope.show_hud and not scope.fpv_fighter_mode,"third person with schematic")
	var bar := hud._top_bar.get_theme_stylebox("panel") as StyleBoxFlat
	check(bar != null and bar.corner_radius_top_left > 0,"rounded dive toolbar")
	await snap(prefix+"_chase")
	key(KEY_W,true)
	await frames(14)
	await snap(prefix+"_thrust")
	check(scope.thruster_forces_n.size() == 6 and absf(scope.thruster_forces_n[0]) > .1,"live KOBRA thrust")
	key(KEY_W,false)
	rov.set_thruster_failed(0,true)
	await frames(4)
	await snap(prefix+"_fault")
	check(scope.thrusters_cfg[0].get("failed",false),"M1 fault on HUD")
	rov.set_thruster_failed(0,false)
	hud.set_camera_view_mode(DiveHUD.CameraViewMode.COCKPIT_FPV_MAIN)
	app._apply_active_main_camera()
	await snap(prefix+"_fpv")
	shop = null
	app.return_to_workshop()
	await frames(16)
	shop=current_scene
	shop._on_variant_picked(1)
	shop._on_site_picked(4)
	shop._on_kit_picked(2)
	await frames(4)
	shop._on_launch_dive()
	await frames(25)
	app=current_scene
	hud=app.dive_hud
	hud.set_camera_view_mode(DiveHUD.CameraViewMode.CHASE_WITH_PIP)
	app._apply_active_main_camera()
	await frames(74)
	key(KEY_S,true)
	await frames(12)
	await snap(prefix+"_heavy")
	key(KEY_S,false)
	check(hud._cockpit.thruster_forces_n.size() == 8 and absf(hud._cockpit.thruster_forces_n[0]) > .1, "live ANAKONDA thrust")
	hud.set_drawer_open(true)
	await snap(prefix+"_drawer")
	check(not hud._vehicle_info.get_rect().intersects(hud._drawer_panel.get_rect()),"drawer clears equipment list")
	hud.set_drawer_open(false)
	hud.set_camera_view_mode(DiveHUD.CameraViewMode.CLEAN_CINEMATIC)
	await frames(4)
	check(not hud._cockpit.show_hud,"cinematic view stays clean")
	if partial.has("--fleet"):
		await remaining_hulls()
	print("FINISH cockpit ",errors)
	quit(errors)

# KOBRA and ANAKONDA already covered above. Check each other factory mixer
# against its own on-screen layout, including the paired AKIN stern pods.
func remaining_hulls():
	for i in range(2,WorkshopScene.VARIANT_OPTIONS.size()):
		current_scene.return_to_workshop()
		await frames(16)
		var shop = current_scene
		shop._on_variant_picked(i)
		shop._on_site_picked(0)
		shop._on_kit_picked(0)
		await frames(5)
		shop._on_launch_dive()
		await frames(26)
		var app = current_scene
		var hud: DiveHUD = app.dive_hud
		hud.set_camera_view_mode(DiveHUD.CameraViewMode.CHASE_WITH_PIP)
		app._apply_active_main_camera()
		var scope := hud._cockpit
		var id: String = WorkshopScene.VARIANT_OPTIONS[i][0]
		key(KEY_W,true)
		await frames(15)
		await snap("cockpit_"+id)
		key(KEY_W,false)
		var cfg: ROVConfig = app.rov.config
		if scope.hazard_warning_text.to_lower().contains("pitch"):
			check(scope.hazard_warning_text.contains("%d motor" % cfg.thrusters.size()),"pitch warning motor count " + id)
		var forward := 0.0
		for j in scope.thruster_forces_n.size():
			forward -= ROVConfig.get_thruster_force_dir_local(scope.thrusters_cfg[j]).z * scope.thruster_forces_n[j]
		check(cfg.variant_id == id and scope.thrusters_cfg.size() == cfg.thrusters.size() and scope.quad_stern == cfg.akin_quad and forward > .1, "live forward thrust " + id)
