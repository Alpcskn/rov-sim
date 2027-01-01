extends "res://tests/refit_live.gd"

const DT := 1.0/60.0
const MASS := 15.34
const CENTER := Vector3(0,-5,0)
const LUG := CENTER + Vector3(.60,0,1.5)
var sim: TetherSim
var site := Node3D.new()

# Reproducible five-turn starting condition. The collider, contact solving,
# payout, forces and subsequent release run in Godot, with no forced contacts.
func coil():
	var pts := PackedVector3Array()
	for i in 121:
		var angle := i * TAU / 24.0
		pts.append(CENTER + Vector3(cos(angle)*.60,0,sin(angle)*.60))
	for i in range(1,11):
		pts.append(CENTER + Vector3(.6,0,.15*i))
	sim.max_tether_length = 75.0
	sim.reset_chain(pts[0],LUG)
	sim._resize_buffers(pts.size())
	sim._points = pts
	sim._contact_frames.fill(0)
	sim._vel.fill(Vector3.ZERO)
	for i in pts.size()-1:
		sim._seg_lens[i] = pts[i].distance_to(pts[i+1])
	sim.slack_length = sim.get_rest_length_sum()

func step(lug: Vector3,kind: String, thrust := Vector3.ZERO, reel := false) -> Dictionary:
	return sim.step_physics(DT,lug,Vector3.ZERO,true,site.get_world_3d(),[],null,kind,reel,MASS,thrust)

func sweep_post(kind: String):
	# Approach tangentially and round the back of a post with a free drum.
	var anchor := CENTER + Vector3(0,0,2)
	var lug := CENTER + Vector3(1.1,0,-.85)
	sim.reset_chain(anchor,lug)
	var approach := Vector3.LEFT*6.0
	var furthest := 0.0
	var force := 0.0
	var locked := false
	for i in 95:
		lug += approach*DT
		step(lug,kind)
		force = maxf(force,sim.load_n)
		locked = locked or sim.drum_locked
		if sim.broken:
			break
		approach += sim.last_force*DT/MASS
		furthest = maxf(furthest,sim._contact_route(lug).distance-sim.slack_length)
		if approach.x > -.1:
			break
	print("MEASURE free drum post ",kind," peak ",force," N, speed ",approach.length()," excess ",furthest," broken ",sim.broken," lock ",locked)
	if kind == "aramid":
		check(not sim.broken and locked and force>800.0 and furthest<.4,"brakes at post with remaining drum capacity")
	else:
		check(sim.broken and sim.slack_length < sim.max_tether_length,"direct high-speed post impact breaks line")

func run():
	root.add_child(site)
	var post := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = .584
	cylinder.height = 4.0
	col.shape = cylinder
	post.add_child(col)
	site.add_child(post)
	post.global_position = CENTER
	sim = TetherSim.new()
	site.add_child(sim)
	await physics_frame
	await physics_frame
	coil()
	var info := step(LUG,"neutral")
	print("MEASURE coil ",info)
	check(sim.drum_locked and sim.last_wrap_angle_rad > TAU*4.6,"five turns detected")
	var paid := sim.slack_length
	var pos := LUG
	var v := Vector3.ZERO
	for i in 90:
		var thrust := Vector3.BACK * 420.0
		info = step(pos,"neutral",thrust)
		v += (thrust+sim.last_force-v*v.length()*11.0)*DT/MASS
		pos += v*DT
	print("MEASURE full thrust ",pos-LUG," speed ",v," paid ",sim.slack_length-paid," angle ",sim.last_wrap_angle_rad," load ",sim.load_n)
	check(not sim.broken and sim.drum_locked and sim.slack_length-paid<.015 and absf(pos.z-LUG.z)<.15,"held at continuous thrust")
	var stop := pos
	for i in 90:
		info = step(pos,"neutral")
		v += (sim.last_force-v*v.length()*11.0)*DT/MASS
		pos += v*DT
	print("MEASURE let go ",pos-stop," speed ",v," force ",sim.last_force)
	check(stop.distance_to(pos)<.15 and sim.last_force.length()<1.0,"no recoil at rest")
	var prior := sim.slack_length
	step(pos,"neutral",Vector3.ZERO,true)
	check(sim.slack_length <= prior,"manual reel cannot feed")
	post.process_mode = Node.PROCESS_MODE_DISABLED
	await physics_frame
	await physics_frame
	for i in 25:
		step(pos,"neutral")
	check(not sim.drum_locked,"contact release frees drum")
	post.process_mode = Node.PROCESS_MODE_INHERIT
	await physics_frame
	await physics_frame
	for kind in TetherSim.CABLES:
		coil()
		step(LUG,kind)
		info = step(LUG+Vector3.BACK*.1,kind)
		print("MEASURE 6m/s coil ",kind," broken ",sim.broken," N ",sim.load_n)
		check(sim.broken == (kind != "aramid"),"impact rating "+kind)
		if sim.broken:
			check(sim.last_force == Vector3.ZERO and step(LUG+Vector3.BACK*3,kind).broken,"no invisible tow after failure")
		else:
			check(sim.last_force.z < -800,"aramid brakes outward travel")
	sweep_post("neutral")
	sweep_post("aramid")
	sim.max_tether_length = 3.0
	var from := Vector3(5,-5,0)
	sim.physics_mode = TetherSim.PhysicsMode.SIMPLIFIED
	sim.reset_chain(from,from+Vector3.BACK*3)
	step(from+Vector3.BACK*3.10,"neutral")
	check(not sim.broken and sim.load_n>0,"simple mode stops at limit without failure")
	sim.physics_mode = TetherSim.PhysicsMode.REALISTIC
	sim.max_tether_length=75.0
	sim.reset_chain(from,from+Vector3.BACK*3)
	for i in 100:
		step(from+Vector3.BACK*(3.0+i*.1),"neutral")
	check(not sim.broken and sim.load_n == 0.0 and not sim.drum_locked,"open water sprint pays out")
	print("FINISH coil failures=",errors)
	quit(errors)
