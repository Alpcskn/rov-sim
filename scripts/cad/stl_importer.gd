class_name STLImporter
extends RefCounted

## Runtime ASCII and Binary STL loader producing raw triangle vertex arrays.
## Reliably handles SolidWorks binary STLs whose 80-byte header begins with "solid".


static func load_triangles(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "STL dosyası açılamadı: %s" % path}

	var file_len: int = f.get_length()
	var is_binary: bool = false

	if file_len >= 84:
		f.seek(80)
		var tri_count: int = f.get_32()
		var rem: int = file_len - 84
		if rem >= 0 and rem % 50 == 0 and tri_count == rem / 50:
			is_binary = true

	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()

	if is_binary:
		f.seek(80)
		var tri_count_bin: int = f.get_32()
		vertices.resize(tri_count_bin * 3)
		normals.resize(tri_count_bin * 3)
		for i in range(tri_count_bin):
			var nx: float = f.get_float()
			var ny: float = f.get_float()
			var nz: float = f.get_float()
			var v0 := Vector3(f.get_float(), f.get_float(), f.get_float())
			var v1 := Vector3(f.get_float(), f.get_float(), f.get_float())
			var v2 := Vector3(f.get_float(), f.get_float(), f.get_float())
			var _attr: int = f.get_16()

			var n := Vector3(nx, ny, nz)
			if n.length_squared() < 1e-8:
				var e1: Vector3 = v1 - v0
				var e2: Vector3 = v2 - v0
				n = e1.cross(e2)
			if n.length_squared() > 1e-12:
				n = n.normalized()
			else:
				n = Vector3.UP

			var base: int = i * 3
			# Godot ArrayMesh expects clockwise winding for front faces when default culling;
			# we keep original vertex order and set CULL_DISABLED on material + recompute face normals.
			vertices[base] = v0
			vertices[base + 1] = v1
			vertices[base + 2] = v2
			normals[base] = n
			normals[base + 1] = n
			normals[base + 2] = n
		f.close()
	else:
		f.seek(0)
		var text: String = f.get_as_text()
		f.close()
		var lines: PackedStringArray = text.split("\n", false)
		var current_normal := Vector3.UP
		var tri_verts: Array[Vector3] = []
		for raw_line in lines:
			var line: String = raw_line.replace("\t", " ").replace("\r", " ").strip_edges().to_lower()
			if line.is_empty():
				continue
			var parts: PackedStringArray = line.split(" ", false)
			if parts.is_empty():
				continue
			if parts[0] == "facet" and parts.size() >= 5 and parts[1] == "normal":
				current_normal = Vector3(float(parts[2]), float(parts[3]), float(parts[4]))
				if current_normal.length_squared() > 1e-12:
					current_normal = current_normal.normalized()
			elif parts[0] == "vertex" and parts.size() >= 4:
				tri_verts.append(Vector3(float(parts[1]), float(parts[2]), float(parts[3])))
				if tri_verts.size() == 3:
					var v0: Vector3 = tri_verts[0]
					var v1: Vector3 = tri_verts[1]
					var v2: Vector3 = tri_verts[2]
					var n: Vector3 = current_normal
					if n.length_squared() < 1e-8:
						n = (v1 - v0).cross(v2 - v0).normalized()
					vertices.append(v0)
					vertices.append(v1)
					vertices.append(v2)
					normals.append(n)
					normals.append(n)
					normals.append(n)
					tri_verts.clear()
			elif parts[0] == "endloop":
				tri_verts.clear()

	if vertices.is_empty():
		return {"ok": false, "error": "STL dosyasında hiç üçgen bulunamadı."}

	return {
		"ok": true,
		"is_binary": is_binary,
		"surfaces": [
			{
				"vertices": vertices,
				"normals": normals,
				"color": Color(-1.0, -1.0, -1.0, 1.0),
				"material_name": "stl_default",
			}
		],
	}
