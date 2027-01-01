extends "res://tests/refit_live.gd"

# Launch each combination through the workshop. No vehicle swaps during a dive.
const VEHICLES := ["bluerov2_std","bluerov2_heavy","torpedo_hybrid","goliath_catamaran","micro_observer"]
const ARENAS := ["baslangic","havuz","baraj_dalisi","abisal_cukur"]

func run():
	change_scene_to_file("res://scenes/workshop_scene.tscn")
	await frames(14)
	var count := 0
	for site in ARENAS.size():
		for vehicle in VEHICLES.size():
			var shop=current_scene
			shop._on_variant_picked(vehicle)
			shop._on_site_picked(site)
			shop._on_kit_picked(1)
			shop._on_auto_balance()
			await frames(4)
			shop._on_launch_dive()
			await frames(14)
			var app=current_scene
			var r=app.rov
			var w=app.world_arena
			var visual=r._hull_container.find_child("ServiceLayer",true,false)
			var map_layer=w._site_glb_root.get_node_or_null("ServiceLayer")
			var aligned=r.config.variant_id==VEHICLES[vehicle] and w.dive_site_id==ARENAS[site]
			var p:Vector3=r.global_position
			var forward:Vector3=-r.global_basis.z
			key(KEY_W,true)
			await create_timer(1.25).timeout
			key(KEY_W,false)
			var delta:Vector3=r.global_position-p
			var surge=forward.dot(delta)
			var safe=not r.damage.leak_detected and not r.damage.enclosure_imploded
			check(aligned and visual!=null and map_layer!=null and safe and surge>.10,
				"drive %s %s forward %.3f m depth %.2f m model=%s site=%s safe=%s" % [w.dive_site_id,r.config.variant_id,surge,-r.global_position.y,visual!=null,map_layer!=null,safe])
			count+=1
			app.return_to_workshop()
			await frames(10)
	print("FINISH launches=",count," failures=",errors)
	quit(errors)
