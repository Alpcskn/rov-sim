extends "res://tests/refit_live.gd"
# Capture the bridge output locally. No ground station or network is required.
class Capture extends "res://scripts/network/mavlink_bridge.gd":
	var packet := PackedByteArray()
	func _transmit(msgid: int, payload: PackedByteArray):
		packet = build_v2_frame(msgid,payload)
	func take() -> PackedByteArray:
		var decoded := parse_packet(packet)
		packet.clear()
		var result := PackedByteArray()
		if decoded.ok and decoded.msgid==MSG_DISTANCE_SENSOR:
			result = decoded.payload
		if not result.is_empty():
			result.resize(38)
		return result

func run():
	var capture := Capture.new()
	root.add_child(capture)
	var rov := ROVVehicle.new()
	root.add_child(rov)
	rov.freeze = true
	rov.physics_active = false
	var cfg := ROVConfig.create_by_variant("bluerov2_std")
	rov.rebuild_from_config(cfg,false)
	rov.rotation_degrees = Vector3(17,-42,11)
	capture._send_tool_range(rov)
	capture._send_altimeter(rov)
	check(capture.packet.is_empty(),"bare hull has no simulated sensor packets")
	cfg.apply_equipment_kit("full_offshore_kit")
	rov.rebuild_from_config(cfg,false)
	rov.altimeter_valid = true
	rov.altimeter_m = 3.5
	capture._send_altimeter(rov)
	var pay := capture.take()
	check(pay.size()==38 and pay[10]==1 and pay[11]==0 and pay[12]==25 and pay.decode_u16(8)==350,"stock altimeter downward")
	var layout := preload("res://scripts/workshop/equipment_layout.gd").new()
	layout.setup(rov)
	var setup := {"altimeter":layout.preset("altimeter","bottom"),"lasers":layout.preset("lasers","right")}
	setup["sonar"] = layout.place("sonar","top",Vector3.ZERO,Vector3(0,-90,0))
	cfg.apply_mount_layout(setup)
	rov.rebuild_from_config(cfg,false)
	rov.lasers_enabled = true
	rov.laser_range_m = 2.46
	capture._send_tool_range(rov)
	pay = capture.take()
	check(pay.size()==38 and pay[10]==0 and pay[11]==1 and pay[12]==2 and pay.decode_u16(8)==246,"mounted laser points to starboard in body frame")
	rov.lasers_enabled = false
	rov.sonar_bins.fill(rov.sonar_range_m)
	capture._send_tool_range(rov)
	check(capture.packet.is_empty(),"sonar sweep limit is not a return")
	rov.sonar_bins[ROVVehicle.SONAR_BINS >> 1] = 6.25
	capture._send_tool_range(rov)
	pay = capture.take()
	check(pay.size()==38 and pay[10]==1 and pay[11]==1 and pay[12]==2 and pay.decode_u16(8)==625,"sonar returns use mount frame and measured distance")
	for dir in [Vector3(.23,.42,-.59).normalized(),Vector3(-.74,-.83,.18).normalized()]:
		capture._send_body_distance(1,0,4.5,dir)
		pay = capture.take()
		if pay.size()!=38:
			check(false,"missing custom orientation")
			continue
		var q := Quaternion(pay.decode_float(26),pay.decode_float(30),pay.decode_float(34),pay.decode_float(22))
		check(pay[12]==100 and (q*Vector3.RIGHT).distance_to(Vector3(-dir.z,dir.x,-dir.y))<.0001,"custom beam orientation")
	rov.altimeter_valid = false
	capture._send_altimeter(rov)
	check(capture.packet.is_empty(),"no invalid altimeter echoes")
	rov.queue_free()
	capture.queue_free()
	await frames(3)
	ROVAssetLoader._scene_cache.clear()
	ROVAssetLoader._mat_cache.clear()
	PBRMaterials._cache.clear()
	await frames(2)
	print("FINISH telemetry ",errors)
	quit(errors)
