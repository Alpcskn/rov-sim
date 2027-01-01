extends RefCounted
## Attachment geometry in hull coordinates. The optical axes stay in the GLB's
## frame even on a tilted rail. The shoe, in contrast, sits flush with the hull.

const NORMALS := {
	"top": Vector3.UP, "bottom": Vector3.DOWN,
	"right": Vector3.RIGHT, "left": Vector3.LEFT,
	"front": Vector3.FORWARD, "rear": Vector3.BACK,
}
const LUGS := {
	"camera": Vector3(0, 0.026, 0),       # AC_YokeTop
	"led": Vector3(0, 0.027, -0.002),     # LL_YokeTop
	"lasers": Vector3(0, 0.018, 0),       # SL_CenterMount
	"sonar": Vector3(0, 0.002, 0),        # P360_Flange
	"altimeter": Vector3(0, -0.002, 0),   # P1D_Flange
}


static func _vector(value: Variant) -> Vector3:
	if value is Vector3:
		return value
	if value is Array and value.size() == 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return Vector3.INF


static func record(accessories: Dictionary, key: String) -> Dictionary:
	var layout: Variant = accessories.get("mount_layout")
	if not layout is Dictionary or not layout.has(key):
		return {}
	var item: Variant = layout[key]
	if not item is Dictionary or not NORMALS.has(item.get("face", "")):
		return {}
	var p := _vector(item.get("position"))
	var rot := _vector(item.get("rotation_deg"))
	var anchor := _vector(item.get("anchor"))
	if not (p.is_finite() and rot.is_finite() and anchor.is_finite()):
		return {}
	return {"position": p, "anchor": anchor, "face": item.face, "rotation_deg": rot}


static func _part(parent: Node3D, mesh: PrimitiveMesh, xf: Transform3D, mat: Material) -> void:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.transform = xf
	part.material_override = mat
	parent.add_child(part)


static func _shaft(parent: Node3D, a: Vector3, b: Vector3, radius: float, mat: Material) -> void:
	var span := b - a
	if span.length_squared() < 1.0e-8:
		return
	var rod := CylinderMesh.new()
	rod.radial_segments = 12
	rod.rings = 1
	rod.top_radius = radius
	rod.bottom_radius = radius
	rod.height = span.length()
	var orientation := Basis(Quaternion(Vector3.UP, span.normalized()))
	_part(parent, rod, Transform3D(orientation, (a+b)*0.5), mat)


static func install(pod: Node3D, key: String, mount: Dictionary) -> void:
	pod.set_meta("mount_id", key)
	var rot: Vector3 = mount.rotation_deg
	pod.transform = Transform3D(Basis.from_euler(rot * (PI / 180.0), EULER_ORDER_YXZ), mount.position)
	var support := Node3D.new()
	support.name = "MountSupport"
	support.set_meta("mount_id", key)
	pod.add_child(support)
	# Build in vehicle space, then retain the complete bracket under the pod.
	# This also keeps the camera's own support off its render layer.
	support.transform = pod.transform.affine_inverse()
	var normal: Vector3 = NORMALS[mount.face]
	var anchor: Vector3 = mount.anchor
	var up := Vector3.FORWARD if absf(normal.y) > 0.9 else Vector3.UP
	var frame := Basis.looking_at(-normal, up)
	var alloy := PBRMaterials.get_brushed_metal(Color("8a9b9f"), 0.77, 0.34)
	var dark := PBRMaterials.get_brushed_metal(Color("26313b"), 0.57, 0.41)
	var plate := BoxMesh.new()
	plate.size = Vector3(0.032, 0.020, 0.005)
	_part(support, plate, Transform3D(frame, anchor + normal*0.0015), dark)
	for sign_x in [-1, 1]:
		var bolt: Vector3 = anchor + frame.x * (sign_x * 0.0115)
		_shaft(support, bolt, bolt + normal*0.006, 0.0022, alloy)

	var local_lug: Vector3 = LUGS["led" if key.begins_with("led_") else key]
	var lug := pod.transform * local_lug
	var foot := anchor + normal*0.003
	# Carry the offset along the hull first so that the strut meets the yoke
	# from behind rather than crossing the optical face.
	var knee := lug - normal * (lug - foot).dot(normal)
	if knee.distance_to(foot) > 0.003:
		_shaft(support, foot, knee, 0.005, dark)
	else:
		knee = foot
	_shaft(support, knee, lug, 0.005, alloy)
	_shaft(support, lug - normal*0.003, lug + normal*0.003, 0.0085, dark)
