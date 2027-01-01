extends RefCounted
## Local coordinates throughout. A preview never mutates the vehicle configuration.
const Bracket := preload("res://scripts/models/equipment_bracket.gd")
const NORMALS := {
	"bottom": Vector3.DOWN, "top": Vector3.UP, "front": Vector3.FORWARD,
	"rear": Vector3.BACK, "left": Vector3.LEFT, "right": Vector3.RIGHT
}
# Rigid envelopes of the actual accessory GLBs. Flexible pigtails enter the adapter.
const PARTS := {
	"camera": AABB(Vector3(-.030,-.018,-.033), Vector3(.060,.046,.058)),
	"led": AABB(Vector3(-.026,-.022,-.032), Vector3(.052,.050,.057)),
	"lasers": AABB(Vector3(-.060,-.010,-.034), Vector3(.120,.031,.054)),
	"altimeter": AABB(Vector3(-.025,-.047,-.025), Vector3(.050,.047,.066)),
	"sonar": AABB(Vector3(-.033,0,-.033), Vector3(.066,.077,.081))
}
const LABELS := {"camera":"Kamera", "led":"LED", "lasers":"Lazer", "altimeter":"Altimetre", "sonar":"Sonar"}
const SLOT_KEYS := {
	"Slot_Ping1D": "altimeter", "Slot_Ping360":"sonar", "Slot_ScalingLasers":"lasers",
	"Slot_AuxCam":"camera", "Slot_AuxLED_L":"led_0", "Slot_AuxLED_R":"led_1"
}
const SIDE := .058
var bounds := AABB()
var _hull: Array[AABB] = []
var _mounts: Array[Dictionary] = []
var _obstacles: Array[Dictionary] = []
var _records := {}

static func normal(face: String) -> Vector3:
	return NORMALS.get(face, Vector3.DOWN)

static func default_angles(id: String, face: String) -> Vector3:
	var direction := normal(face)
	if id == "sonar" or id == "altimeter":
		var axis := Vector3.UP if id == "sonar" else Vector3.DOWN
		if axis == -direction:
			return Vector3(180,0,0)
		return Quaternion(axis, direction).get_euler() * (180.0/PI)
	return Basis.looking_at(direction, Vector3.FORWARD if direction.y < 0 else (Vector3.BACK if direction.y > 0 else Vector3.UP)).get_euler() * (180.0/PI)

static func _vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])

static func _array(v: Vector3) -> Array:
	return [v.x, v.y, v.z]

static func _part(id: String) -> String:
	return "led" if id.begins_with("led_") else id

static func _tag(node: Node, root: Node) -> String:
	var tag := ""
	while node != root and node != null:
		# Rebuilding queues only the old vehicle root, not its children.
		if node.is_queued_for_deletion():
			return "deleted"
		if tag.is_empty():
			var title := str(node.name)
			if node.has_meta("mount_id"):
				tag = str(node.get_meta("mount_id"))
			elif title.begins_with("Slot_"):
				tag = "fixed"
				for slot: String in SLOT_KEYS:
					if title.begins_with(slot):
						tag = SLOT_KEYS[slot]
						break
			elif title.begins_with("Mount_M"):
				tag = "motor"
		node = node.get_parent()
	return tag

func setup(rov: ROVVehicle) -> void:
	_records = rov.config.accessories.get("mount_layout", {}).duplicate(true)
	var size: Vector3 = rov.config.hull_size_hint
	bounds = AABB(-size * .5, size)
	_hull.clear()
	_mounts.clear()
	_obstacles.clear()
	var root: Node3D = rov._hull_container
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if part.mesh == null or not part.is_visible_in_tree() or part.is_queued_for_deletion():
			continue
		var xf := ROVAssetLoader.local_transform_in(part, rov)
		var box := xf * part.get_aabb()
		if box.size.length_squared() < .000081:
			continue
		var tag := _tag(part, root)
		if not tag.is_empty():
			# A custom pod's previous position is never an obstacle after it
			# has been moved or removed. Keep other factory-mounted devices.
			if tag != "deleted" and not _records.has(tag):
				_obstacles.append({"box":box, "id":tag})
			continue
		_hull.append(box)
		var title := str(part.name)
		if box.size.length_squared() <= .043*.043 or "Cable" in title or "Tether" in title:
			continue
		if "Foam" in title or title.begins_with("BW_") or title.begins_with("Ballast_") or "Gimbal" in title:
			continue
		_mounts.append({"box": box, "mesh": part.mesh, "xf": xf})

func preset(id: String, face: String) -> Dictionary:
	var h := bounds.size * .5
	var base := Vector3.ZERO
	if face in ["bottom","top"]:
		match id:
			"camera": base.z = h.z*.12
			"altimeter":
				# On the short chassis keep room for a tilted camera light.
				base = Vector3(0, 0, -h.z*.92) if h.z < .16 else Vector3(-h.x*.26, 0, -h.z*.72)
			"sonar": base.z = -h.z*.51
			"lasers": base.z = -h.z*.66
	elif face in ["front","rear"]:
		base.y = h.y * (.68 if id == "lasers" else .47)
	if id.begins_with("led_"):
		var cam: Dictionary = _records.get("camera", {})
		if cam.is_empty() or cam.face != face:
			cam = preset("camera", face)
		return ring(cam).get(id, {})
	var candidate := place(id, face, base, Vector3.ZERO)
	var trial := _records.duplicate()
	trial[id] = candidate
	if validate(trial).is_empty():
		return candidate
	for i in 5:
		for j in 8:
			var p := Vector3(cos(j*PI/4), sin(j*PI/4), 0) * .033 * (i+1)
			var axes := Basis.from_euler(default_angles("camera",face) * (PI/180.0))
			var option := place(id,face,base + axes*p,Vector3.ZERO)
			trial[id] = option
			if validate(trial).is_empty():
				return option
	return candidate

func place(id: String, face: String, local_point: Vector3, rotation_offset: Vector3) -> Dictionary:
	var n := normal(face)
	var axis := n.abs().max_axis_index()
	var p := local_point.clamp(bounds.position*.92,bounds.end*.92)
	p[axis] = 0.0
	var orient := Basis.from_euler(default_angles(id, face)*(PI/180.0)) * Basis.from_euler(rotation_offset*(PI/180.0))
	var shape: AABB = PARTS[_part(id)]
	var volume := Transform3D(orient,p) * shape
	var ray := volume.grow(.003).expand(volume.get_center()+n*3).expand(volume.get_center()-n*3)
	var edge := -INF
	for box in _hull:
		if ray.intersects(box):
			edge = maxf(edge, box.get_center().dot(n)+box.size[axis]*.5)
	if not is_finite(edge):
		edge = bounds.size[axis]*.5
	var margin := .009
	if id == "camera" or id.begins_with("led_"):
		margin = .030
	p += n * (edge + margin + volume.size[axis]*.5 - n.dot(volume.get_center()))
	return {"position":_array(p), "face":face, "rotation_deg":_array(orient.get_euler()*(180.0/PI)), "offset":_array(rotation_offset), "anchor":_array(_anchor(p))}

# Project onto a triangle, including its edges (the nearest support may be a
# rail beside the optical axis). Rounded tubes do not fill their bounding box.
static func _closest(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var ab := b-a
	var ac := c-a
	var d1 := ab.dot(p-a)
	var d2 := ac.dot(p-a)
	if d1 <= 0 and d2 <= 0:
		return a
	var d3 := ab.dot(p-b)
	var d4 := ac.dot(p-b)
	if d3 >= 0 and d4 <= d3:
		return b
	var vc := d1*d4-d3*d2
	if vc <= 0 and d1 >= 0 and d3 <= 0:
		return Geometry3D.get_closest_point_to_segment(p, a, b)
	var d5 := ab.dot(p-c)
	var d6 := ac.dot(p-c)
	if d6 >= 0 and d5 <= d6:
		return c
	var vb := d5*d2-d1*d6
	if vb <= 0 and d2 >= 0 and d6 <= 0:
		return Geometry3D.get_closest_point_to_segment(p, a, c)
	var va := d3*d6-d5*d4
	if va <= 0 and d4 >= d3 and d5 >= d6:
		return Geometry3D.get_closest_point_to_segment(p, b, c)
	var denom := va+vb+vc
	if denom <= 1.0e-20:
		return a
	return a + ab*(vb/denom) + ac*(vc/denom)

func _anchor(p: Vector3) -> Vector3:
	var candidates: Array[Dictionary] = []
	var best := .18*.18
	var anchor := Vector3.INF
	for surface in _mounts:
		var box: AABB = surface.box
		var limit := p.distance_squared_to(p.clamp(box.position,box.end))
		if limit < best:
			surface.limit = limit
			candidates.append(surface)
	candidates.sort_custom(func(a, b): return a.limit < b.limit)
	for surface in candidates:
		if surface.limit >= best:
			break
		if not surface.has("faces"):
			var mesh: Mesh = surface.mesh
			var xf: Transform3D = surface.xf
			surface.faces = xf * mesh.get_faces()
		var faces: PackedVector3Array = surface.faces
		for i in range(0, faces.size(), 3):
			var target := _closest(p, faces[i], faces[i+1], faces[i+2])
			var distance := p.distance_squared_to(target)
			if distance < best:
				anchor = target
				best = distance
	return anchor

func ring(camera: Dictionary) -> Dictionary:
	var out := {}
	var axes := Basis.from_euler(default_angles("camera",camera.face)*(PI/180.0))
	var point := _vec(camera.position)
	var offset := _vec(camera.get("offset",[0,0,0]))
	for i in 4:
		var id := "led_%d" % i
		var local := Vector3(-SIDE if i%2 == 0 else SIDE, SIDE if i<2 else -SIDE, 0)
		out[id] = place(id,camera.face,point + axes*local, offset)
	return out

# A pair of tilted housings can have overlapping AABBs even with clear
# space between them. Test the oriented boxes on all separating axes.
static func _overlap(a: Dictionary, b: Dictionary) -> bool:
	if not a.box.intersects(b.box):
		return false
	var delta: Vector3 = a.box.get_center()-b.box.get_center()
	var axes: Array[Vector3] = [a.axes.x, a.axes.y, a.axes.z, b.axes.x, b.axes.y, b.axes.z]
	for i in 3:
		for j in 3:
			axes.append(axes[i].cross(axes[3+j]))
	for axis in axes:
		if axis.length_squared() < 1.0e-10:
			continue
		var ra: float = (a.axes.transposed()*axis).abs().dot(a.half)
		var rb: float = (b.axes.transposed()*axis).abs().dot(b.half)
		if absf(delta.dot(axis)) >= ra+rb:
			return false
	return true

static func _strut_hits(bracket: Dictionary, pod: Dictionary) -> bool:
	var inv: Transform3D = pod.inverse
	var body: AABB = pod.body
	var knee: Vector3 = inv * bracket.knee
	return body.intersects_segment(inv*bracket.foot, knee) != null or body.intersects_segment(knee, inv*bracket.lug) != null

func validate(records: Dictionary) -> String:
	var occupied: Array[Dictionary] = []
	for id: String in records:
		var kind := _part(id)
		if not PARTS.has(kind) or not records[id] is Dictionary:
			return "Geçersiz bağlantı."
		var rec: Dictionary = records[id]
		if not NORMALS.has(rec.get("face","")):
			return "Geçersiz bağlantı."
		for key in ["position", "rotation_deg", "anchor"]:
			if not rec.get(key) is Array or rec[key].size()!=3:
				return "Eksik bağlantı bilgisi."
		var p := _vec(rec.position)
		var axes := Basis.from_euler(_vec(rec.rotation_deg)*(PI/180.0))
		var xf := Transform3D(axes,p)
		var shape: AABB = PARTS[kind]
		var vol := xf * shape
		var label: String = LABELS[kind]
		var anchor := _vec(rec.anchor)
		if not p.is_finite() or not axes.is_finite() or not anchor.is_finite() or p.distance_to(anchor) > .18:
			return label + " için daha yakın bir bağlantı seç."
		for box in _hull:
			if vol.intersects(box):
				return label + " gövdeye çarpıyor."
		var n := normal(rec.face)
		var foot := anchor + n*.003
		var lug := xf * (Bracket.LUGS[kind] as Vector3)
		var knee := lug - n*(lug-foot).dot(n)
		for obs in _obstacles:
			if records.has(obs.id):
				continue
			var barrier: AABB = obs.box.grow(.004)
			if vol.intersects(obs.box) or barrier.intersects_segment(foot,knee)!=null or barrier.intersects_segment(knee,lug)!=null:
				return label + (" motora çarpıyor." if obs.id == "motor" else " takılı donanıma çarpıyor.")
		var part := {"box":vol, "name":label, "axes":axes, "half":shape.size*.5,
			"body":shape.grow(.005), "inverse":xf.inverse(), "foot":foot, "knee":knee, "lug":lug}
		for prev in occupied:
			if _overlap(part,prev) or _strut_hits(part,prev) or _strut_hits(prev,part):
				return label + " ve " + str(prev.name) + " çakışıyor."
		occupied.append(part)
	return ""
