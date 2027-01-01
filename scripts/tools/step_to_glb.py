#!/usr/bin/env python3
"""
ROVLab Direct .STEP / .STP -> Multi-Part Binary .GLB Converter (v3)

Usage:
    python scripts/tools/step_to_glb.py <input.step> <output.glb>

Backend cascade:
    1) cascadio + trimesh (full OpenCASCADE NURBS/B-Rep tessellation, adaptive deflection)
    2) gmsh (OpenCASCADE kernel tessellation with adaptive curvature limits)
    3) Built-in zero-dependency Pure-Python ISO 10303-21 STEP (AP203/AP214/AP242)
       parser + binary glTF 2.0 (.glb) writer with:
         - Full sub-assembly hierarchy (<ParentAsm>/<ChildPart>)
         - 4x4 transform chains: ITEM_DEFINED_TRANSFORMATION,
           REPRESENTATION_RELATIONSHIP_WITH_TRANSFORMATION,
           CONTEXT_DEPENDENT_SHAPE_REPRESENTATION, MAPPED_ITEM / REPRESENTATION_MAP
         - PRODUCT / PRODUCT_DEFINITION_FORMATION / NEXT_ASSEMBLY_USAGE_OCCURRENCE naming
         - COLOUR_RGB & DRAUGHTING_PRE_DEFINED_COLOUR recovery
"""

import json
import math
import os
import re
import struct
import sys
from typing import Dict, List, Optional, Tuple


# ---------------------------------------------------------------------------
# 4x4 Rigid / Affine Transform Matrix Math (row-major 4x4 tuples)
# ---------------------------------------------------------------------------
Mat4 = Tuple[
    Tuple[float, float, float, float],
    Tuple[float, float, float, float],
    Tuple[float, float, float, float],
    Tuple[float, float, float, float],
]

MAT4_IDENTITY: Mat4 = (
    (1.0, 0.0, 0.0, 0.0),
    (0.0, 1.0, 0.0, 0.0),
    (0.0, 0.0, 1.0, 0.0),
    (0.0, 0.0, 0.0, 1.0),
)


def _vec_sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def _vec_add(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def _vec_scale(a, s):
    return (a[0] * s, a[1] * s, a[2] * s)


def _vec_dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def _vec_cross(a, b):
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def _vec_norm(a):
    m = math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])
    if m < 1e-12:
        return (0.0, 0.0, 1.0)
    return (a[0] / m, a[1] / m, a[2] / m)


def _mat4_mul(a: Mat4, b: Mat4) -> Mat4:
    rows = []
    for i in range(4):
        row = []
        for j in range(4):
            row.append(
                a[i][0] * b[0][j]
                + a[i][1] * b[1][j]
                + a[i][2] * b[2][j]
                + a[i][3] * b[3][j]
            )
        rows.append(tuple(row))
    return (rows[0], rows[1], rows[2], rows[3])


def _mat4_from_axis2(
    origin: Tuple[float, float, float],
    axis_z: Tuple[float, float, float],
    ref_x: Tuple[float, float, float],
) -> Mat4:
    """Build an orthonormal right-handed 4x4 local-to-parent transform from AXIS2_PLACEMENT_3D."""
    z = _vec_norm(axis_z)
    # Orthogonalize ref_x against z (Gram-Schmidt)
    proj = _vec_dot(ref_x, z)
    x_raw = _vec_sub(ref_x, _vec_scale(z, proj))
    if math.sqrt(_vec_dot(x_raw, x_raw)) < 1e-8:
        # Pick any perpendicular axis
        fallback = (1.0, 0.0, 0.0) if abs(z[0]) < 0.9 else (0.0, 1.0, 0.0)
        x_raw = _vec_cross(fallback, z)
    x = _vec_norm(x_raw)
    y = _vec_norm(_vec_cross(z, x))
    return (
        (x[0], y[0], z[0], origin[0]),
        (x[1], y[1], z[1], origin[1]),
        (x[2], y[2], z[2], origin[2]),
        (0.0, 0.0, 0.0, 1.0),
    )


def _mat4_inv_rigid(m: Mat4) -> Mat4:
    """Exact inverse of an orthonormal rigid transform matrix [R t; 0 1]."""
    r00, r01, r02, tx = m[0]
    r10, r11, r12, ty = m[1]
    r20, r21, r22, tz = m[2]
    itx = -(r00 * tx + r10 * ty + r20 * tz)
    ity = -(r01 * tx + r11 * ty + r21 * tz)
    itz = -(r02 * tx + r12 * ty + r22 * tz)
    return (
        (r00, r10, r20, itx),
        (r01, r11, r21, ity),
        (r02, r12, r22, itz),
        (0.0, 0.0, 0.0, 1.0),
    )


def _mat4_transform_pt(m: Mat4, p: Tuple[float, float, float]) -> Tuple[float, float, float]:
    x, y, z = p
    return (
        m[0][0] * x + m[0][1] * y + m[0][2] * z + m[0][3],
        m[1][0] * x + m[1][1] * y + m[1][2] * z + m[1][3],
        m[2][0] * x + m[2][1] * y + m[2][2] * z + m[2][3],
    )


def _mat4_is_identity(m: Mat4) -> bool:
    for i in range(4):
        for j in range(4):
            target = 1.0 if i == j else 0.0
            if abs(m[i][j] - target) > 1e-9:
                return False
    return True


def _transform_triangles(tris: List[Tuple], m: Mat4) -> List[Tuple]:
    if _mat4_is_identity(m):
        return tris
    out = []
    for v0, v1, v2 in tris:
        out.append((
            _mat4_transform_pt(m, v0),
            _mat4_transform_pt(m, v1),
            _mat4_transform_pt(m, v2),
        ))
    return out


# ---------------------------------------------------------------------------
# Binary glTF 2.0 (.glb) Multi-Node Writer (zero external dependencies!)
# ---------------------------------------------------------------------------
def _compute_normal(
    p0: Tuple[float, float, float],
    p1: Tuple[float, float, float],
    p2: Tuple[float, float, float],
) -> Tuple[float, float, float]:
    ux, uy, uz = p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]
    vx, vy, vz = p2[0] - p0[0], p2[1] - p0[1], p2[2] - p0[2]
    nx = uy * vz - uz * vy
    ny = uz * vx - ux * vz
    nz = ux * vy - uy * vx
    mag = math.sqrt(nx * nx + ny * ny + nz * nz)
    if mag < 1e-12:
        return (0.0, 1.0, 0.0)
    return (nx / mag, ny / mag, nz / mag)


def write_multipart_glb(parts: List[Dict], out_glb_path: str) -> None:
    """
    Writes a valid glTF 2.0 binary (.glb) file with 1 named Node + 1 Mesh per part.
    Node names preserve sub-assembly hierarchy (<ParentAsm>/<ChildPart>).
    """
    bin_chunks: List[bytes] = []
    bin_offset = 0
    buffer_views = []
    accessors = []
    materials = []
    meshes = []
    nodes = []

    def append_bin(data: bytes) -> Tuple[int, int]:
        nonlocal bin_offset
        pad = (4 - (len(data) % 4)) % 4
        if pad:
            data = data + (b"\x00" * pad)
        off = bin_offset
        bin_chunks.append(data)
        bin_offset += len(data)
        return off, len(data) - pad

    # Strip redundant single top-level root prefix if every part shares it (e.g. ROOT_ASM/Sub/Part -> Sub/Part)
    non_empty_names = [str(p.get("name", "")).strip() for p in parts if p.get("triangles")]
    if len(non_empty_names) > 1 and all("/" in nm for nm in non_empty_names):
        first_root = non_empty_names[0].split("/")[0]
        if all(nm.split("/")[0] == first_root for nm in non_empty_names):
            for p in parts:
                nm = str(p.get("name", "")).strip()
                if nm.startswith(first_root + "/"):
                    p["name"] = nm[len(first_root) + 1 :]

    # Helper to build real nested glTF parent->child nodes so Godot GLTFDocument preserves assembly hierarchy!
    root_node_indices: List[int] = []
    group_node_map: Dict[Tuple[str, ...], int] = {}

    def ensure_group_node(path_tuple: Tuple[str, ...]) -> int:
        if path_tuple in group_node_map:
            return group_node_map[path_tuple]
        node_idx = len(nodes)
        nodes.append({"name": path_tuple[-1], "children": []})
        group_node_map[path_tuple] = node_idx
        if len(path_tuple) == 1:
            root_node_indices.append(node_idx)
        else:
            p_idx = ensure_group_node(path_tuple[:-1])
            nodes[p_idx]["children"].append(node_idx)
        return node_idx

    for idx, part in enumerate(parts):
        tris = part.get("triangles", [])
        if not tris:
            continue
        full_pname = str(part.get("name", f"PART_{idx + 1}")).strip() or f"PART_{idx + 1}"
        segs = [s.strip() for s in full_pname.split("/") if s.strip()]
        leaf_name = segs[-1] if segs else full_pname
        col = part.get("color", (0.72, 0.74, 0.76))

        pos_bytes = bytearray()
        nrm_bytes = bytearray()
        min_v = [float("inf"), float("inf"), float("inf")]
        max_v = [float("-inf"), float("-inf"), float("-inf")]
        vcount = 0

        for v0, v1, v2 in tris:
            n = _compute_normal(v0, v1, v2)
            for v in (v0, v1, v2):
                pos_bytes.extend(struct.pack("<fff", float(v[0]), float(v[1]), float(v[2])))
                nrm_bytes.extend(struct.pack("<fff", float(n[0]), float(n[1]), float(n[2])))
                for ax in range(3):
                    if v[ax] < min_v[ax]:
                        min_v[ax] = float(v[ax])
                    if v[ax] > max_v[ax]:
                        max_v[ax] = float(v[ax])
                vcount += 1

        if vcount == 0:
            continue

        pos_off, pos_len = append_bin(bytes(pos_bytes))
        nrm_off, nrm_len = append_bin(bytes(nrm_bytes))

        bv_pos = len(buffer_views)
        buffer_views.append({"buffer": 0, "byteOffset": pos_off, "byteLength": pos_len, "target": 34962})
        bv_nrm = len(buffer_views)
        buffer_views.append({"buffer": 0, "byteOffset": nrm_off, "byteLength": nrm_len, "target": 34962})

        acc_pos = len(accessors)
        accessors.append({
            "bufferView": bv_pos,
            "componentType": 5126,
            "count": vcount,
            "type": "VEC3",
            "min": min_v,
            "max": max_v,
        })
        acc_nrm = len(accessors)
        accessors.append({
            "bufferView": bv_nrm,
            "componentType": 5126,
            "count": vcount,
            "type": "VEC3",
        })

        mat_idx = len(materials)
        materials.append({
            "name": f"mat_{idx}_{leaf_name[:40]}",
            "pbrMetallicRoughness": {
                "baseColorFactor": [float(col[0]), float(col[1]), float(col[2]), 1.0],
                "metallicFactor": 0.15,
                "roughnessFactor": 0.55,
            },
            "doubleSided": True,
        })

        mesh_idx = len(meshes)
        meshes.append({
            "name": leaf_name,
            "primitives": [{
                "attributes": {"POSITION": acc_pos, "NORMAL": acc_nrm},
                "material": mat_idx,
                "mode": 4,
            }],
        })

        leaf_node_idx = len(nodes)
        nodes.append({"name": leaf_name, "mesh": mesh_idx})
        if len(segs) > 1:
            parent_idx = ensure_group_node(tuple(segs[:-1]))
            nodes[parent_idx]["children"].append(leaf_node_idx)
        else:
            root_node_indices.append(leaf_node_idx)

    if not nodes:
        raise RuntimeError("STEP dosyasından geçerli 3B üçgen geometrisi çıkarılamadı.")

    bin_blob = b"".join(bin_chunks)
    gltf = {
        "asset": {"version": "2.0", "generator": "ROVLab step_to_glb.py v4"},
        "scene": 0,
        "scenes": [{"name": "STEP_Assembly", "nodes": root_node_indices}],
        "nodes": nodes,
        "meshes": meshes,
        "materials": materials,
        "accessors": accessors,
        "bufferViews": buffer_views,
        "buffers": [{"byteLength": len(bin_blob)}],
    }

    json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    json_pad = (4 - (len(json_bytes) % 4)) % 4
    if json_pad:
        json_bytes += b" " * json_pad

    bin_pad = (4 - (len(bin_blob) % 4)) % 4
    if bin_pad:
        bin_blob += b"\x00" * bin_pad

    total_len = 12 + 8 + len(json_bytes) + 8 + len(bin_blob)
    os.makedirs(os.path.dirname(os.path.abspath(out_glb_path)), exist_ok=True)
    with open(out_glb_path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total_len))
        f.write(struct.pack("<II", len(json_bytes), 0x4E4F534A))
        f.write(json_bytes)
        f.write(struct.pack("<II", len(bin_blob), 0x004E4942))
        f.write(bin_blob)


# ---------------------------------------------------------------------------
# Backend 1: cascadio + trimesh (if installed) with adaptive deflection
# ---------------------------------------------------------------------------
def _try_trimesh_cascadio(step_path: str, out_glb: str) -> bool:
    try:
        import cascadio  # noqa: F401
        import trimesh
    except ImportError:
        return False
    try:
        # Adaptive deflection (0.002 m linear, 0.35 rad angular) keeps real-world assemblies fast!
        loaded = trimesh.load(
            step_path,
            force="scene",
            tol_linear=0.002,
            tol_angular=0.35,
            tol_relative=True,
        )
    except TypeError:
        loaded = trimesh.load(step_path, force="scene")
    os.makedirs(os.path.dirname(os.path.abspath(out_glb)), exist_ok=True)
    loaded.export(out_glb, file_type="glb")
    return os.path.isfile(out_glb) and os.path.getsize(out_glb) > 64


# ---------------------------------------------------------------------------
# Backend 2: gmsh OpenCASCADE kernel (if installed) with adaptive mesh limits
# ---------------------------------------------------------------------------
def _try_gmsh(step_path: str, out_glb: str) -> bool:
    try:
        import gmsh
    except ImportError:
        return False
    gmsh.initialize()
    gmsh.option.setNumber("General.Terminal", 0)
    try:
        gmsh.model.add("rov_step")
        gmsh.model.occ.importShapes(step_path)
        gmsh.model.occ.synchronize()
        # Adaptive deflection guard for complex multi-part assemblies
        gmsh.option.setNumber("Mesh.MeshSizeFromCurvature", 10)
        gmsh.option.setNumber("Mesh.MeshSizeMin", 0.002)
        gmsh.option.setNumber("Mesh.MeshSizeMax", 0.045)
        gmsh.model.mesh.generate(2)
        node_tags, node_coords, _ = gmsh.model.mesh.getNodes()
        coord_map = {}
        for i, tag in enumerate(node_tags):
            coord_map[int(tag)] = (
                float(node_coords[i * 3]),
                float(node_coords[i * 3 + 1]),
                float(node_coords[i * 3 + 2]),
            )

        parts = []
        vols = gmsh.model.getEntities(3)
        max_parts = 1500
        if vols:
            for idx, (dim, vtag) in enumerate(vols[:max_parts]):
                pname = gmsh.model.getEntityName(dim, vtag) or f"SOLID_{idx + 1}"
                bound = gmsh.model.getBoundary([(dim, vtag)], oriented=False)
                tris = []
                for sdim, stag in bound:
                    etypes, _, enodes = gmsh.model.mesh.getElements(sdim, stag)
                    for et, nds in zip(etypes, enodes):
                        if et == 2:
                            for k in range(0, len(nds), 3):
                                tris.append((coord_map[int(nds[k])], coord_map[int(nds[k + 1])], coord_map[int(nds[k + 2])]))
                if tris:
                    parts.append({"name": pname, "triangles": tris, "color": (0.72, 0.74, 0.76)})
        else:
            tris = []
            etypes, _, enodes = gmsh.model.mesh.getElements(2)
            for et, nds in zip(etypes, enodes):
                if et == 2:
                    for k in range(0, len(nds), 3):
                        tris.append((coord_map[int(nds[k])], coord_map[int(nds[k + 1])], coord_map[int(nds[k + 2])]))
            if tris:
                parts.append({"name": os.path.splitext(os.path.basename(step_path))[0], "triangles": tris, "color": (0.72, 0.74, 0.76)})

        if not parts:
            return False
        write_multipart_glb(parts, out_glb)
        return True
    finally:
        gmsh.finalize()


# ---------------------------------------------------------------------------
# Backend 3: Built-In Pure-Python ISO 10303-21 STEP Parser (Zero Dependencies!)
# ---------------------------------------------------------------------------
PREDEFINED_COLOURS: Dict[str, Tuple[float, float, float]] = {
    "RED": (0.82, 0.14, 0.14),
    "GREEN": (0.14, 0.72, 0.24),
    "BLUE": (0.16, 0.42, 0.85),
    "YELLOW": (0.92, 0.78, 0.14),
    "MAGENTA": (0.82, 0.22, 0.74),
    "CYAN": (0.16, 0.78, 0.86),
    "WHITE": (0.92, 0.93, 0.94),
    "BLACK": (0.14, 0.15, 0.16),
    "ORANGE": (0.94, 0.48, 0.12),
    "GREY": (0.58, 0.60, 0.62),
    "GRAY": (0.58, 0.60, 0.62),
}


def _split_top_level(args_str: str) -> List[str]:
    out: List[str] = []
    cur: List[str] = []
    depth = 0
    in_str = False
    i = 0
    n = len(args_str)
    while i < n:
        ch = args_str[i]
        if ch == "'":
            in_str = not in_str
            cur.append(ch)
        elif not in_str:
            if ch == "(":
                depth += 1
                cur.append(ch)
            elif ch == ")":
                depth -= 1
                cur.append(ch)
            elif ch == "," and depth == 0:
                out.append("".join(cur).strip())
                cur = []
            else:
                cur.append(ch)
        else:
            cur.append(ch)
        i += 1
    tail = "".join(cur).strip()
    if tail:
        out.append(tail)
    return out


def _decode_iso10303_string(s: str) -> str:
    """Decode ISO 10303-21 escape sequences (\\X\\, \\X2\\, \\X4\\) and clean control whitespace."""
    if "\\" in s:
        def _repl_x4(m: re.Match) -> str:
            hx = re.sub(r"\s+", "", m.group(1))
            if not hx or len(hx) % 8 != 0:
                return ""
            try:
                return bytes.fromhex(hx).decode("utf-32-be", errors="replace")
            except ValueError:
                return ""

        def _repl_x2(m: re.Match) -> str:
            hx = re.sub(r"\s+", "", m.group(1))
            if not hx or len(hx) % 4 != 0:
                return ""
            try:
                return bytes.fromhex(hx).decode("utf-16-be", errors="replace")
            except ValueError:
                return ""

        def _repl_x1(m: re.Match) -> str:
            try:
                return bytes([int(m.group(1), 16)]).decode("latin-1", errors="replace")
            except ValueError:
                return ""

        s = re.sub(r"\\X4\\(.*?)\\X0\\", _repl_x4, s, flags=re.DOTALL | re.IGNORECASE)
        s = re.sub(r"\\X2\\(.*?)\\X0\\", _repl_x2, s, flags=re.DOTALL | re.IGNORECASE)
        s = re.sub(r"\\X\\([0-9A-Fa-f]{2})", _repl_x1, s, flags=re.IGNORECASE)
    s = s.replace("''", "'")
    s = re.sub(r"[\r\n\t]+", " ", s)
    s = re.sub(r" {2,}", " ", s)
    return s.strip()


def _unquote(s: str) -> str:
    s = s.strip()
    if len(s) >= 2 and s[0] == "'" and s[-1] == "'":
        s = s[1:-1]
    return _decode_iso10303_string(s)


def _parse_refs(s: str) -> List[int]:
    return [int(m) for m in re.findall(r"#(\d+)", s)]


def _parse_floats(s: str) -> List[float]:
    return [float(m) for m in re.findall(r"[-+]?(?:\d+\.\d*|\.\d+|\d+)(?:[eE][-+]?\d+)?", s)]


def _sample_circle_points(center, axis_z, ref_x, radius: float, p_start, p_end, same_sense: bool, segs: int = 16):
    z = _vec_norm(axis_z)
    proj = _vec_dot(ref_x, z)
    x_raw = _vec_sub(ref_x, _vec_scale(z, proj))
    if math.sqrt(_vec_dot(x_raw, x_raw)) < 1e-8:
        fallback = (1.0, 0.0, 0.0) if abs(z[0]) < 0.9 else (0.0, 1.0, 0.0)
        x_raw = _vec_cross(fallback, z)
    x = _vec_norm(x_raw)
    y = _vec_norm(_vec_cross(z, x))

    def angle_of(pt):
        d = _vec_sub(pt, center)
        return math.atan2(_vec_dot(d, y), _vec_dot(d, x))

    a0 = angle_of(p_start)
    a1 = angle_of(p_end)
    full_circle = math.sqrt(sum((p_start[k] - p_end[k]) ** 2 for k in range(3))) < max(1e-5, radius * 1e-4)

    if full_circle:
        sweep = 2.0 * math.pi if same_sense else -2.0 * math.pi
        steps = segs
    else:
        if same_sense:
            sweep = a1 - a0
            while sweep <= 1e-6:
                sweep += 2.0 * math.pi
        else:
            sweep = a1 - a0
            while sweep >= -1e-6:
                sweep -= 2.0 * math.pi
        steps = max(3, int(round(abs(sweep) / (2.0 * math.pi) * segs)))

    pts = []
    for k in range(steps):
        ang = a0 + sweep * (float(k) / float(steps))
        ca, sa = math.cos(ang) * radius, math.sin(ang) * radius
        pts.append((
            center[0] + x[0] * ca + y[0] * sa,
            center[1] + x[1] * ca + y[1] * sa,
            center[2] + x[2] * ca + y[2] * sa,
        ))
    return pts


def _sample_ellipse_points(center, axis_z, ref_x, r_major: float, r_minor: float, p_start, p_end, same_sense: bool, segs: int = 16):
    z = _vec_norm(axis_z)
    proj = _vec_dot(ref_x, z)
    x_raw = _vec_sub(ref_x, _vec_scale(z, proj))
    if math.sqrt(_vec_dot(x_raw, x_raw)) < 1e-8:
        fallback = (1.0, 0.0, 0.0) if abs(z[0]) < 0.9 else (0.0, 1.0, 0.0)
        x_raw = _vec_cross(fallback, z)
    x = _vec_norm(x_raw)
    y = _vec_norm(_vec_cross(z, x))
    rmaj = max(1e-7, r_major)
    rmin = max(1e-7, r_minor)

    def angle_of(pt):
        d = _vec_sub(pt, center)
        return math.atan2(_vec_dot(d, y) / rmin, _vec_dot(d, x) / rmaj)

    a0 = angle_of(p_start)
    a1 = angle_of(p_end)
    full = math.sqrt(sum((p_start[k] - p_end[k]) ** 2 for k in range(3))) < max(1e-5, max(rmaj, rmin) * 1e-4)
    if full:
        sweep = 2.0 * math.pi if same_sense else -2.0 * math.pi
        steps = segs
    else:
        if same_sense:
            sweep = a1 - a0
            while sweep <= 1e-6:
                sweep += 2.0 * math.pi
        else:
            sweep = a1 - a0
            while sweep >= -1e-6:
                sweep -= 2.0 * math.pi
        steps = max(4, int(round(abs(sweep) / (2.0 * math.pi) * segs)))

    pts = []
    for k in range(steps):
        ang = a0 + sweep * (float(k) / float(steps))
        ca, sa = math.cos(ang) * r_major, math.sin(ang) * r_minor
        pts.append((
            center[0] + x[0] * ca + y[0] * sa,
            center[1] + x[1] * ca + y[1] * sa,
            center[2] + x[2] * ca + y[2] * sa,
        ))
    return pts


def _eval_bspline_point(
    t: float,
    degree: int,
    ctrl_pts: List[Tuple[float, float, float]],
    knots: List[float],
    weights: Optional[List[float]] = None,
) -> Tuple[float, float, float]:
    """Evaluate a B-Spline / NURBS curve at parameter t via Cox-de Boor recursion."""
    n = len(ctrl_pts)
    if n == 0:
        return (0.0, 0.0, 0.0)
    if n == 1:
        return ctrl_pts[0]
    p = min(degree, n - 1)
    if len(knots) < n + p + 1:
        # Uniform fallback clamping
        knots = [0.0] * (p + 1) + [float(i) for i in range(1, n - p)] + [float(max(1, n - p))] * (p + 1)

    t_min = knots[p]
    t_max = knots[n]
    t = max(t_min, min(t_max, t))

    # Find knot span k such that knots[k] <= t < knots[k+1]
    if abs(t - t_max) <= 1e-12:
        k = n - 1
    else:
        k = p
        for idx in range(p, n):
            if knots[idx] <= t < knots[idx + 1]:
                k = idx
                break

    # De Boor algorithm in homogeneous coordinates when rational
    d_pts = []
    for j in range(p + 1):
        ci = max(0, min(n - 1, k - p + j))
        pt = ctrl_pts[ci]
        w = weights[ci] if (weights is not None and ci < len(weights)) else 1.0
        d_pts.append([pt[0] * w, pt[1] * w, pt[2] * w, w])

    for r in range(1, p + 1):
        for j in range(p, r - 1, -1):
            ki = k - p + j
            denom = knots[ki + p + 1 - r] - knots[ki]
            alpha = 0.0 if abs(denom) < 1e-12 else (t - knots[ki]) / denom
            d_pts[j][0] = (1.0 - alpha) * d_pts[j - 1][0] + alpha * d_pts[j][0]
            d_pts[j][1] = (1.0 - alpha) * d_pts[j - 1][1] + alpha * d_pts[j][1]
            d_pts[j][2] = (1.0 - alpha) * d_pts[j - 1][2] + alpha * d_pts[j][2]
            d_pts[j][3] = (1.0 - alpha) * d_pts[j - 1][3] + alpha * d_pts[j][3]

    w_out = d_pts[p][3]
    if abs(w_out) < 1e-12:
        return ctrl_pts[max(0, min(n - 1, k))]
    return (d_pts[p][0] / w_out, d_pts[p][1] / w_out, d_pts[p][2] / w_out)


def _signed_area_2d(poly: List[Tuple[float, float]]) -> float:
    a = 0.0
    n = len(poly)
    for i in range(n):
        x0, y0 = poly[i]
        x1, y1 = poly[(i + 1) % n]
        a += x0 * y1 - x1 * y0
    return 0.5 * a


def _point_in_tri_2d(p, a, b, c) -> bool:
    def _s(p1, p2, p3):
        return (p1[0] - p3[0]) * (p2[1] - p3[1]) - (p2[0] - p3[0]) * (p1[1] - p3[1])
    d1 = _s(p, a, b)
    d2 = _s(p, b, c)
    d3 = _s(p, c, a)
    has_neg = (d1 < -1e-9) or (d2 < -1e-9) or (d3 < -1e-9)
    has_pos = (d1 > 1e-9) or (d2 > 1e-9) or (d3 > 1e-9)
    return not (has_neg and has_pos)


def _bridge_hole_into_outer_2d(
    outer: List[Tuple[float, float, int]],
    hole: List[Tuple[float, float, int]],
) -> List[Tuple[float, float, int]]:
    """Eberly's algorithm to bridge a CW hole polygon into a CCW outer polygon."""
    m_idx = max(range(len(hole)), key=lambda i: hole[i][0])
    mx, my, _ = hole[m_idx]

    # Ray cast from M in +X direction against outer edges
    best_x = float("inf")
    best_edge = -1
    n_out = len(outer)
    for i in range(n_out):
        ax, ay, _ = outer[i]
        bx, by, _ = outer[(i + 1) % n_out]
        if (ay <= my <= by) or (by <= my <= ay):
            if abs(by - ay) < 1e-12:
                if max(ax, bx) >= mx:
                    ix = max(mx, min(ax, bx))
                    if ix < best_x:
                        best_x = ix
                        best_edge = i
            else:
                t = (my - ay) / (by - ay)
                if 0.0 <= t <= 1.0:
                    ix = ax + t * (bx - ax)
                    if ix >= mx - 1e-9 and ix < best_x:
                        best_x = ix
                        best_edge = i

    if best_edge < 0:
        # Fallback: closest outer vertex to M
        p_idx = min(range(n_out), key=lambda i: (outer[i][0] - mx) ** 2 + (outer[i][1] - my) ** 2)
    else:
        a = outer[best_edge]
        b = outer[(best_edge + 1) % n_out]
        # Candidate visible vertex P = higher-x endpoint of hit edge
        p_idx = best_edge if a[0] >= b[0] else (best_edge + 1) % n_out
        if abs(best_x - a[0]) < 1e-9 and abs(my - a[1]) < 1e-9:
            p_idx = best_edge
        else:
            px, py, _ = outer[p_idx]
            inter_pt = (best_x, my)
            tri_m = (mx, my)
            tri_p = (px, py)
            # Check for reflex outer vertices strictly inside triangle (M, I, P)
            best_ang = float("inf")
            cand_p = p_idx
            for i in range(n_out):
                if i == p_idx:
                    continue
                prev_v = outer[(i - 1) % n_out]
                cur_v = outer[i]
                next_v = outer[(i + 1) % n_out]
                # Reflex in CCW polygon if cross <= 0
                cross = (cur_v[0] - prev_v[0]) * (next_v[1] - cur_v[1]) - (cur_v[1] - prev_v[1]) * (next_v[0] - cur_v[0])
                if cross > 1e-9:
                    continue
                cp = (cur_v[0], cur_v[1])
                if _point_in_tri_2d(cp, tri_m, inter_pt, tri_p):
                    ang = abs(math.atan2(cp[1] - my, cp[0] - mx))
                    if ang < best_ang:
                        best_ang = ang
                        cand_p = i
            p_idx = cand_p

    # Splice hole into outer
    hole_rot = hole[m_idx:] + hole[:m_idx] + [hole[m_idx]]
    return outer[: p_idx + 1] + hole_rot + [outer[p_idx]] + outer[p_idx + 1 :]


def _ear_clip_2d(poly: List[Tuple[float, float, int]]) -> List[Tuple[int, int, int]]:
    """Robust ear-clipping triangulation returning index triples into original vertex list."""
    work = list(poly)
    tris: List[Tuple[int, int, int]] = []
    # Remove consecutive duplicate 2D points
    cleaned = []
    for item in work:
        if not cleaned or (cleaned[-1][0] - item[0]) ** 2 + (cleaned[-1][1] - item[1]) ** 2 > 1e-14:
            cleaned.append(item)
    if len(cleaned) >= 2 and (cleaned[0][0] - cleaned[-1][0]) ** 2 + (cleaned[0][1] - cleaned[-1][1]) ** 2 <= 1e-14:
        cleaned.pop()
    work = cleaned

    guard = 0
    max_guard = max(16, len(work) * 6)
    while len(work) > 3 and guard < max_guard:
        guard += 1
        ear_found = False
        n = len(work)
        for i in range(n):
            a = work[(i - 1) % n]
            b = work[i]
            c = work[(i + 1) % n]
            cross = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
            if cross <= 1e-11:
                continue
            a2, b2, c2 = (a[0], a[1]), (b[0], b[1]), (c[0], c[1])
            contains_any = False
            for j in range(n):
                if j == i or j == (i - 1) % n or j == (i + 1) % n:
                    continue
                pj = work[j]
                if pj[2] == a[2] or pj[2] == b[2] or pj[2] == c[2]:
                    continue
                if _point_in_tri_2d((pj[0], pj[1]), a2, b2, c2):
                    contains_any = True
                    break
            if not contains_any:
                tris.append((a[2], b[2], c[2]))
                work.pop(i)
                ear_found = True
                break
        if not ear_found:
            # Relaxed fallback for nearly-collinear vertices
            for i in range(n):
                a = work[(i - 1) % n]
                b = work[i]
                c = work[(i + 1) % n]
                cross = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
                if cross >= -1e-9:
                    if abs(cross) > 1e-12:
                        tris.append((a[2], b[2], c[2]))
                    work.pop(i)
                    ear_found = True
                    break
            if not ear_found:
                break
    if len(work) == 3:
        tris.append((work[0][2], work[1][2], work[2][2]))
    return tris


def _bridge_two_loops_by_angle(
    l0: List[Tuple[float, float, float]],
    l1: List[Tuple[float, float, float]],
    center: Tuple[float, float, float],
    axis_z: Tuple[float, float, float],
    ref_x: Tuple[float, float, float],
    same_sense: bool,
) -> List[Tuple]:
    """Bridge two loops (possibly unequal vertex counts!) around a rotational axis."""
    if len(l0) < 3 or len(l1) < 3:
        return []
    z = _vec_norm(axis_z)
    proj = _vec_dot(ref_x, z)
    x_raw = _vec_sub(ref_x, _vec_scale(z, proj))
    if math.sqrt(_vec_dot(x_raw, x_raw)) < 1e-8:
        fb = (1.0, 0.0, 0.0) if abs(z[0]) < 0.9 else (0.0, 1.0, 0.0)
        x_raw = _vec_cross(fb, z)
    x = _vec_norm(x_raw)
    y = _vec_norm(_vec_cross(z, x))

    # Fast exact path when vertex counts match
    if len(l0) == len(l1) and len(l0) >= 4:
        best_shift = 0
        best_d = float("inf")
        for sh in range(len(l1)):
            d = sum((l0[0][k] - l1[sh][k]) ** 2 for k in range(3))
            if d < best_d:
                best_d = d
                best_shift = sh
        l1_al = l1[best_shift:] + l1[:best_shift]
        d_fwd = sum((l0[1][k] - l1_al[1][k]) ** 2 for k in range(3))
        d_rev = sum((l0[1][k] - l1_al[-1][k]) ** 2 for k in range(3))
        if d_rev < d_fwd:
            l1_al = [l1_al[0]] + list(reversed(l1_al[1:]))
        tris = []
        n = len(l0)
        for i in range(n):
            ni = (i + 1) % n
            a, b, c, d_pt = l0[i], l0[ni], l1_al[ni], l1_al[i]
            if same_sense:
                tris.append((a, b, c))
                tris.append((a, c, d_pt))
            else:
                tris.append((a, c, b))
                tris.append((a, d_pt, c))
        return tris

    # Unequal loop lengths: align orientation and walk both loops by angular progress
    def _ang(pt):
        d = _vec_sub(pt, center)
        return math.atan2(_vec_dot(d, y), _vec_dot(d, x))

    def _signed_turn(loop):
        total = 0.0
        angs = [_ang(p) for p in loop]
        for i in range(len(angs)):
            da = angs[(i + 1) % len(angs)] - angs[i]
            while da > math.pi:
                da -= 2.0 * math.pi
            while da < -math.pi:
                da += 2.0 * math.pi
            total += da
        return total

    a_loop = list(l0)
    b_loop = list(l1)
    if _signed_turn(a_loop) * _signed_turn(b_loop) < 0.0:
        b_loop.reverse()

    best_shift = min(range(len(b_loop)), key=lambda sh: sum((a_loop[0][k] - b_loop[sh][k]) ** 2 for k in range(3)))
    b_loop = b_loop[best_shift:] + b_loop[:best_shift]

    na, nb = len(a_loop), len(b_loop)
    tris = []
    ia, ib = 0, 0
    while ia < na or ib < nb:
        if ia >= na:
            va = a_loop[0]
            vb0 = b_loop[ib % nb]
            vb1 = b_loop[(ib + 1) % nb]
            tris.append((va, vb1, vb0) if same_sense else (va, vb0, vb1))
            ib += 1
        elif ib >= nb:
            va0 = a_loop[ia % na]
            va1 = a_loop[(ia + 1) % na]
            vb = b_loop[0]
            tris.append((va0, va1, vb) if same_sense else (va0, vb, va1))
            ia += 1
        else:
            fa_next = float(ia + 1) / float(na)
            fb_next = float(ib + 1) / float(nb)
            va0 = a_loop[ia % na]
            vb0 = b_loop[ib % nb]
            if fa_next <= fb_next:
                va1 = a_loop[(ia + 1) % na]
                tris.append((va0, va1, vb0) if same_sense else (va0, vb0, va1))
                ia += 1
            else:
                vb1 = b_loop[(ib + 1) % nb]
                tris.append((va0, vb1, vb0) if same_sense else (va0, vb0, vb1))
                ib += 1
    return tris


def _bridge_torus_loops(
    l0: List[Tuple[float, float, float]],
    l1: List[Tuple[float, float, float]],
    center: Tuple[float, float, float],
    axis_z: Tuple[float, float, float],
    ref_x: Tuple[float, float, float],
    major_r: float,
    minor_r: float,
    same_sense: bool,
) -> List[Tuple]:
    """Bridge two loops on a TOROIDAL_SURFACE with intermediate parametric rings for fillets."""
    if len(l0) < 3 or len(l1) < 3:
        return []
    z = _vec_norm(axis_z)
    proj = _vec_dot(ref_x, z)
    x_raw = _vec_sub(ref_x, _vec_scale(z, proj))
    if math.sqrt(_vec_dot(x_raw, x_raw)) < 1e-8:
        fb = (1.0, 0.0, 0.0) if abs(z[0]) < 0.9 else (0.0, 1.0, 0.0)
        x_raw = _vec_cross(fb, z)
    x = _vec_norm(x_raw)
    y = _vec_norm(_vec_cross(z, x))

    # Align l1 start to l0 start and check if intermediate rings are useful
    if len(l0) == len(l1) and len(l0) >= 4 and minor_r > 1e-5:
        best_shift = min(range(len(l1)), key=lambda sh: sum((l0[0][k] - l1[sh][k]) ** 2 for k in range(3)))
        l1_al = l1[best_shift:] + l1[:best_shift]
        d_fwd = sum((l0[1][k] - l1_al[1][k]) ** 2 for k in range(3))
        d_rev = sum((l0[1][k] - l1_al[-1][k]) ** 2 for k in range(3))
        if d_rev < d_fwd:
            l1_al = [l1_al[0]] + list(reversed(l1_al[1:]))

        def _torus_uv(pt):
            d = _vec_sub(pt, center)
            dx, dy, dz = _vec_dot(d, x), _vec_dot(d, y), _vec_dot(d, z)
            u = math.atan2(dy, dx)
            rad = math.sqrt(dx * dx + dy * dy)
            v = math.atan2(dz, rad - major_r)
            return u, v

        def _torus_pt(u, v):
            cu, su = math.cos(u), math.sin(u)
            cv, sv = math.cos(v), math.sin(v)
            rho = major_r + minor_r * cv
            return (
                center[0] + x[0] * rho * cu + y[0] * rho * su + z[0] * minor_r * sv,
                center[1] + x[1] * rho * cu + y[1] * rho * su + z[1] * minor_r * sv,
                center[2] + x[2] * rho * cu + y[2] * rho * su + z[2] * minor_r * sv,
            )

        u0, v0 = _torus_uv(l0[0])
        _, v1 = _torus_uv(l1_al[0])
        dv = v1 - v0
        while dv > math.pi:
            dv -= 2.0 * math.pi
        while dv < -math.pi:
            dv += 2.0 * math.pi
        rings_n = 3 if abs(dv) > 0.7 else (2 if abs(dv) > 0.35 else 1)
        if rings_n > 1:
            rings = [l0]
            for rk in range(1, rings_n):
                frac = float(rk) / float(rings_n)
                ring = []
                for i in range(len(l0)):
                    ui, vi0 = _torus_uv(l0[i])
                    _, vi1 = _torus_uv(l1_al[i])
                    dvi = vi1 - vi0
                    while dvi > math.pi:
                        dvi -= 2.0 * math.pi
                    while dvi < -math.pi:
                        dvi += 2.0 * math.pi
                    ring.append(_torus_pt(ui, vi0 + dvi * frac))
                rings.append(ring)
            rings.append(l1_al)
            tris = []
            for r_i in range(len(rings) - 1):
                ra, rb = rings[r_i], rings[r_i + 1]
                n = len(ra)
                for i in range(n):
                    ni = (i + 1) % n
                    a, b, c, d_pt = ra[i], ra[ni], rb[ni], rb[i]
                    if same_sense:
                        tris.append((a, b, c))
                        tris.append((a, c, d_pt))
                    else:
                        tris.append((a, c, b))
                        tris.append((a, d_pt, c))
            return tris

    return _bridge_two_loops_by_angle(l0, l1, center, axis_z, ref_x, same_sense)


def _triangulate_planar_loops(
    loops: List[List[Tuple[float, float, float]]],
    plane_n: Optional[Tuple[float, float, float]],
    same_sense: bool,
) -> List[Tuple]:
    """Triangulate planar face with optional holes (loops[1:]) via Eberly bridging + ear clipping."""
    if not loops:
        return []
    outer3 = list(loops[0])
    if len(outer3) < 3:
        return []

    # Compute target normal
    if plane_n is None:
        nx, ny, nz = 0.0, 0.0, 0.0
        n = len(outer3)
        for i in range(n):
            a = outer3[i]
            b = outer3[(i + 1) % n]
            nx += (a[1] - b[1]) * (a[2] + b[2])
            ny += (a[2] - b[2]) * (a[0] + b[0])
            nz += (a[0] - b[0]) * (a[1] + b[1])
        mag = math.sqrt(nx * nx + ny * ny + nz * nz)
        plane_n = (nx / mag, ny / mag, nz / mag) if mag > 1e-12 else (0.0, 0.0, 1.0)
        if not same_sense:
            plane_n = _vec_scale(plane_n, -1.0)

    nrm = _vec_norm(plane_n)
    fb = (1.0, 0.0, 0.0) if abs(nrm[0]) < 0.9 else (0.0, 1.0, 0.0)
    u_ax = _vec_norm(_vec_cross(fb, nrm))
    v_ax = _vec_norm(_vec_cross(nrm, u_ax))
    orig = outer3[0]

    pts_3d: List[Tuple[float, float, float]] = []

    def _proj_loop(loop3: List[Tuple[float, float, float]], want_ccw: bool) -> Optional[List[Tuple[float, float, int]]]:
        pts2 = []
        raw_idx = []
        for p in loop3:
            d = _vec_sub(p, orig)
            uv = (_vec_dot(d, u_ax), _vec_dot(d, v_ax))
            if not pts2 or (uv[0] - pts2[-1][0]) ** 2 + (uv[1] - pts2[-1][1]) ** 2 > 1e-12:
                pts2.append(uv)
                raw_idx.append(len(pts_3d))
                pts_3d.append(p)
        if len(pts2) >= 2 and (pts2[0][0] - pts2[-1][0]) ** 2 + (pts2[0][1] - pts2[-1][1]) ** 2 <= 1e-12:
            pts2.pop()
            raw_idx.pop()
        if len(pts2) < 3:
            return None
        sa = _signed_area_2d(pts2)
        if abs(sa) < 1e-10:
            return None
        merged = [(pts2[i][0], pts2[i][1], raw_idx[i]) for i in range(len(pts2))]
        if (want_ccw and sa < 0.0) or ((not want_ccw) and sa > 0.0):
            merged.reverse()
        return merged

    outer2 = _proj_loop(outer3, True)
    if outer2 is None:
        return []

    holes2: List[List[Tuple[float, float, int]]] = []
    for h3 in loops[1:]:
        hp = _proj_loop(h3, False)
        if hp is not None:
            holes2.append(hp)

    # Sort holes by descending max X for Eberly hole bridging
    holes2.sort(key=lambda h: max(v[0] for v in h), reverse=True)
    combined = outer2
    for h in holes2:
        combined = _bridge_hole_into_outer_2d(combined, h)

    tri_idxs = _ear_clip_2d(combined)
    tris: List[Tuple] = []
    for i0, i1, i2 in tri_idxs:
        v0, v1, v2 = pts_3d[i0], pts_3d[i1], pts_3d[i2]
        fn = _compute_normal(v0, v1, v2)
        if _vec_dot(fn, nrm) < 0.0:
            tris.append((v0, v2, v1))
        else:
            tris.append((v0, v1, v2))
    return tris


def _parse_complex_sub_entities(raw_paren_body: str) -> Dict[str, str]:
    """
    Parse STEP complex entity instances such as:
    ( REPRESENTATION_RELATIONSHIP('','',#10,#20)
      REPRESENTATION_RELATIONSHIP_WITH_TRANSFORMATION(#30)
      SHAPE_REPRESENTATION_RELATIONSHIP() )
    """
    out: Dict[str, str] = {}
    s = raw_paren_body.strip()
    if s.startswith("(") and s.endswith(")"):
        s = s[1:-1].strip()
    i = 0
    n = len(s)
    while i < n:
        while i < n and s[i].isspace():
            i += 1
        m = re.match(r"([A-Z0-9_]+)\s*\(", s[i:], flags=re.IGNORECASE)
        if not m:
            i += 1
            continue
        ename = m.group(1).upper()
        arg_start = i + m.end()
        depth = 1
        in_str = False
        j = arg_start
        while j < n and depth > 0:
            ch = s[j]
            if ch == "'":
                in_str = not in_str
            elif not in_str:
                if ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
            j += 1
        out[ename] = s[arg_start : j - 1].strip()
        i = j
    return out


def _join_hier_name(prefix: str, child: str) -> str:
    prefix = prefix.strip("/")
    child = child.strip("/")
    if not prefix:
        return child
    if not child:
        return prefix
    last_seg = prefix.split("/")[-1]
    if last_seg.upper() == child.upper():
        return prefix
    return f"{prefix}/{child}"


def _parse_step_pure_python(step_path: str) -> List[Dict]:
    with open(step_path, "r", encoding="utf-8", errors="ignore") as f:
        raw = f.read()

    # Strip C-style STEP comments /* ... */
    raw = re.sub(r"/\*.*?\*/", "", raw, flags=re.DOTALL)

    # Extract DATA section if present
    m_data = re.search(r"DATA\s*;(.*)ENDSEC\s*;", raw, flags=re.DOTALL | re.IGNORECASE)
    body = m_data.group(1) if m_data else raw

    # Parse entity table: id -> (ENTITY_TYPE, raw_args_str)
    # Complex entities: #123 = ( SUB1(...) SUB2(...) );
    entities: Dict[int, Tuple[str, str]] = {}
    complex_entities: Dict[int, Dict[str, str]] = {}

    for stmt in body.split(";"):
        stmt = stmt.strip()
        if not stmt.startswith("#"):
            continue
        m_simple = re.match(r"#(\d+)\s*=\s*([A-Z0-9_]+)\s*\((.*)\)\s*$", stmt, flags=re.DOTALL | re.IGNORECASE)
        if m_simple:
            entities[int(m_simple.group(1))] = (m_simple.group(2).upper(), m_simple.group(3).strip())
            continue
        m_complex = re.match(r"#(\d+)\s*=\s*(\(.*\))\s*$", stmt, flags=re.DOTALL)
        if m_complex:
            eid = int(m_complex.group(1))
            subs = _parse_complex_sub_entities(m_complex.group(2))
            if subs:
                complex_entities[eid] = subs
                entities[eid] = ("COMPLEX_ENTITY", m_complex.group(2))

    # Cache geometric primitives
    points: Dict[int, Tuple[float, float, float]] = {}
    directions: Dict[int, Tuple[float, float, float]] = {}
    axes3d: Dict[int, Tuple[Tuple[float, float, float], Tuple[float, float, float], Tuple[float, float, float]]] = {}
    axes_mat4: Dict[int, Mat4] = {}
    vertices: Dict[int, Tuple[float, float, float]] = {}
    colours: Dict[int, Tuple[float, float, float]] = {}

    for eid, (etype, args_s) in entities.items():
        if etype == "CARTESIAN_POINT":
            toks = _split_top_level(args_s)
            if len(toks) >= 2:
                fl = _parse_floats(toks[1])
                if len(fl) >= 3:
                    points[eid] = (fl[0], fl[1], fl[2])
        elif etype == "DIRECTION":
            toks = _split_top_level(args_s)
            if len(toks) >= 2:
                fl = _parse_floats(toks[1])
                if len(fl) >= 3:
                    directions[eid] = _vec_norm((fl[0], fl[1], fl[2]))
        elif etype == "COLOUR_RGB":
            toks = _split_top_level(args_s)
            if len(toks) >= 4:
                try:
                    colours[eid] = (float(toks[1]), float(toks[2]), float(toks[3]))
                except ValueError:
                    pass
        elif etype == "DRAUGHTING_PRE_DEFINED_COLOUR":
            toks = _split_top_level(args_s)
            if toks:
                cname = _unquote(toks[0]).upper()
                if cname in PREDEFINED_COLOURS:
                    colours[eid] = PREDEFINED_COLOURS[cname]

    for eid, (etype, args_s) in entities.items():
        if etype == "VERTEX_POINT":
            refs = _parse_refs(args_s)
            if refs and refs[0] in points:
                vertices[eid] = points[refs[0]]
        elif etype == "AXIS2_PLACEMENT_3D":
            toks = _split_top_level(args_s)
            origin = points.get(_parse_refs(toks[1])[0], (0.0, 0.0, 0.0)) if len(toks) > 1 and _parse_refs(toks[1]) else (0.0, 0.0, 0.0)
            az = directions.get(_parse_refs(toks[2])[0], (0.0, 0.0, 1.0)) if len(toks) > 2 and _parse_refs(toks[2]) else (0.0, 0.0, 1.0)
            ax = directions.get(_parse_refs(toks[3])[0], (1.0, 0.0, 0.0)) if len(toks) > 3 and _parse_refs(toks[3]) else (1.0, 0.0, 0.0)
            axes3d[eid] = (origin, az, ax)
            axes_mat4[eid] = _mat4_from_axis2(origin, az, ax)

    # Resolve styled item colors (solid_id -> rgb)
    solid_colors: Dict[int, Tuple[float, float, float]] = {}

    def find_colour_recursive(ref_id: int, depth: int = 0) -> Optional[Tuple[float, float, float]]:
        if depth > 6:
            return None
        if ref_id in colours:
            return colours[ref_id]
        if ref_id not in entities:
            return None
        _, a_s = entities[ref_id]
        for sub in _parse_refs(a_s):
            c = find_colour_recursive(sub, depth + 1)
            if c is not None:
                return c
        return None

    for eid, (etype, args_s) in entities.items():
        if etype in ("STYLED_ITEM", "OVER_RIDING_STYLED_ITEM"):
            toks = _split_top_level(args_s)
            if len(toks) >= 3:
                style_refs = _parse_refs(toks[1])
                item_refs = _parse_refs(toks[2])
                if style_refs and item_refs:
                    col = find_colour_recursive(style_refs[0])
                    if col is not None:
                        for iref in item_refs:
                            solid_colors[iref] = col

    # Helper to compute transformation from ITEM_DEFINED_TRANSFORMATION(#from, #to)
    def get_idt_mat4(idt_id: int) -> Mat4:
        if idt_id not in entities:
            return MAT4_IDENTITY
        et, a_s = entities[idt_id]
        if et != "ITEM_DEFINED_TRANSFORMATION":
            return MAT4_IDENTITY
        toks = _split_top_level(a_s)
        # ITEM_DEFINED_TRANSFORMATION(name, desc, transform_item_1 (from), transform_item_2 (to))
        r1 = _parse_refs(toks[2]) if len(toks) > 2 else []
        r2 = _parse_refs(toks[3]) if len(toks) > 3 else []
        if not r1 or not r2:
            all_r = _parse_refs(a_s)
            if len(all_r) >= 2:
                r1, r2 = [all_r[0]], [all_r[1]]
        m_from = axes_mat4.get(r1[0], MAT4_IDENTITY) if r1 else MAT4_IDENTITY
        m_to = axes_mat4.get(r2[0], MAT4_IDENTITY) if r2 else MAT4_IDENTITY
        return _mat4_mul(m_to, _mat4_inv_rigid(m_from))

    # --- Geometry Triangulator (cached per solid_id for fast multi-instancing!) ---
    def get_edge_points(oe_id: int) -> List[Tuple[float, float, float]]:
        if oe_id not in entities:
            return []
        etype, args_s = entities[oe_id]
        toks = _split_top_level(args_s)
        if etype == "ORIENTED_EDGE":
            if len(toks) < 5:
                return []
            ec_refs = _parse_refs(toks[3])
            oe_sense = ".F." not in toks[4].upper()
            if not ec_refs or ec_refs[0] not in entities:
                return []
            ec_type, ec_args = entities[ec_refs[0]]
            if ec_type != "EDGE_CURVE":
                return []
            etoks = _split_top_level(ec_args)
            if len(etoks) < 5:
                return []
            r_v1 = _parse_refs(etoks[1])
            r_v2 = _parse_refs(etoks[2])
            r_geo = _parse_refs(etoks[3])
            ec_sense = ".F." not in etoks[4].upper()
            if not r_v1 or not r_v2 or r_v1[0] not in vertices or r_v2[0] not in vertices:
                return []
            p1 = vertices[r_v1[0]]
            p2 = vertices[r_v2[0]]
            eff_sense = (oe_sense == ec_sense)
            if r_geo and r_geo[0] in entities:
                g_type, g_args = entities[r_geo[0]]
                if g_type == "CIRCLE":
                    ctoks = _split_top_level(g_args)
                    ax_r = _parse_refs(ctoks[1]) if len(ctoks) > 1 else []
                    rad = float(ctoks[2]) if len(ctoks) > 2 else 0.0
                    if ax_r and ax_r[0] in axes3d and rad > 1e-6:
                        c_org, c_z, c_x = axes3d[ax_r[0]]
                        return _sample_circle_points(c_org, c_z, c_x, rad, p1 if oe_sense else p2, p2 if oe_sense else p1, eff_sense)
                elif g_type == "ELLIPSE":
                    etks = _split_top_level(g_args)
                    ax_r = _parse_refs(etks[1]) if len(etks) > 1 else []
                    if ax_r and ax_r[0] in axes3d and len(etks) >= 4:
                        try:
                            r_maj = float(etks[2])
                            r_min = float(etks[3])
                            if r_maj > 1e-6 and r_min > 1e-6:
                                c_org, c_z, c_x = axes3d[ax_r[0]]
                                return _sample_ellipse_points(c_org, c_z, c_x, r_maj, r_min, p1 if oe_sense else p2, p2 if oe_sense else p1, eff_sense)
                        except ValueError:
                            pass
                elif g_type == "B_SPLINE_CURVE_WITH_KNOTS" or r_geo[0] in complex_entities:
                    deg = 3
                    ctrl_refs: List[int] = []
                    knots: List[float] = []
                    weights: Optional[List[float]] = None
                    if g_type == "B_SPLINE_CURVE_WITH_KNOTS":
                        btks = _split_top_level(g_args)
                        if len(btks) >= 8:
                            try:
                                deg = int(btks[1])
                                ctrl_refs = _parse_refs(btks[2])
                                mults = [int(float(x)) for x in _parse_floats(btks[6])]
                                kvals = _parse_floats(btks[7])
                                for mv, kv in zip(mults, kvals):
                                    knots.extend([kv] * max(1, mv))
                            except ValueError:
                                ctrl_refs = []
                    else:
                        subs = complex_entities[r_geo[0]]
                        b_raw = subs.get("B_SPLINE_CURVE", "")
                        k_raw = subs.get("B_SPLINE_CURVE_WITH_KNOTS", "")
                        r_raw = subs.get("RATIONAL_B_SPLINE_CURVE", "")
                        if b_raw and k_raw:
                            try:
                                b_tks = _split_top_level(b_raw)
                                k_tks = _split_top_level(k_raw)
                                if len(b_tks) >= 2:
                                    deg = int(b_tks[0])
                                    ctrl_refs = _parse_refs(b_tks[1])
                                if len(k_tks) >= 2:
                                    mults = [int(float(x)) for x in _parse_floats(k_tks[0])]
                                    kvals = _parse_floats(k_tks[1])
                                    for mv, kv in zip(mults, kvals):
                                        knots.extend([kv] * max(1, mv))
                                if r_raw:
                                    wvals = _parse_floats(r_raw)
                                    if len(wvals) == len(ctrl_refs):
                                        weights = wvals
                            except ValueError:
                                ctrl_refs = []
                    ctrl_pts = [points[cr] for cr in ctrl_refs if cr in points]
                    if len(ctrl_pts) >= 2:
                        p_use = min(deg, len(ctrl_pts) - 1)
                        if len(knots) < len(ctrl_pts) + p_use + 1:
                            n_cp = len(ctrl_pts)
                            knots = [0.0] * (p_use + 1) + [float(i) for i in range(1, n_cp - p_use)] + [float(max(1, n_cp - p_use))] * (p_use + 1)
                        t0, t1 = knots[p_use], knots[len(ctrl_pts)]
                        steps = max(6, min(20, len(ctrl_pts) * 2))
                        sampled = [
                            _eval_bspline_point(t0 + (t1 - t0) * (float(k) / float(steps)), p_use, ctrl_pts, knots, weights)
                            for k in range(steps + 1)
                        ]
                        # Orient curve to match edge endpoints p1->p2 (then apply oe_sense)
                        d_norm = sum((sampled[0][k] - p1[k]) ** 2 for k in range(3)) + sum((sampled[-1][k] - p2[k]) ** 2 for k in range(3))
                        d_flip = sum((sampled[0][k] - p2[k]) ** 2 for k in range(3)) + sum((sampled[-1][k] - p1[k]) ** 2 for k in range(3))
                        if d_flip < d_norm:
                            sampled.reverse()
                        if not oe_sense:
                            sampled.reverse()
                        return sampled[:-1] if len(sampled) > 1 else sampled
            return [p1] if oe_sense else [p2]
        return []

    def get_loop_polygon(loop_id: int) -> List[Tuple[float, float, float]]:
        if loop_id not in entities:
            return []
        etype, args_s = entities[loop_id]
        if etype != "EDGE_LOOP":
            return []
        poly: List[Tuple[float, float, float]] = []
        for oe_ref in _parse_refs(args_s):
            pts = get_edge_points(oe_ref)
            for pt in pts:
                if not poly or math.sqrt(sum((poly[-1][k] - pt[k]) ** 2 for k in range(3))) > 1e-7:
                    poly.append(pt)
        if len(poly) >= 2 and math.sqrt(sum((poly[0][k] - poly[-1][k]) ** 2 for k in range(3))) < 1e-7:
            poly.pop()
        return poly

    def triangulate_face(af_id: int) -> List[Tuple]:
        if af_id not in entities:
            return []
        etype, args_s = entities[af_id]
        if etype not in ("ADVANCED_FACE", "FACE_SURFACE"):
            return []
        toks = _split_top_level(args_s)
        if len(toks) < 4:
            return []
        bound_refs = _parse_refs(toks[1])
        surf_refs = _parse_refs(toks[2])
        same_sense = ".F." not in toks[3].upper()

        loops: List[List[Tuple[float, float, float]]] = []
        for bref in bound_refs:
            if bref not in entities:
                continue
            btype, bargs = entities[bref]
            if btype in ("FACE_OUTER_BOUND", "FACE_BOUND"):
                btoks = _split_top_level(bargs)
                lrefs = _parse_refs(btoks[1]) if len(btoks) > 1 else []
                b_sense = ".F." not in btoks[2].upper() if len(btoks) > 2 else True
                if lrefs:
                    poly = get_loop_polygon(lrefs[0])
                    if not b_sense:
                        poly.reverse()
                    if len(poly) >= 3:
                        loops.append(poly)

        surf_type = ""
        surf_args = ""
        if surf_refs and surf_refs[0] in entities:
            surf_type, surf_args = entities[surf_refs[0]]

        if len(loops) >= 2 and surf_type == "CYLINDRICAL_SURFACE":
            ax_r = _parse_refs(surf_args)
            c_org, c_z, c_x = axes3d.get(ax_r[0], ((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0))) if ax_r else ((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0))
            return _bridge_two_loops_by_angle(loops[0], loops[1], c_org, c_z, c_x, same_sense)

        if surf_type == "CONICAL_SURFACE":
            stoks = _split_top_level(surf_args)
            ax_r = _parse_refs(stoks[1]) if len(stoks) > 1 else _parse_refs(surf_args)
            c_org, c_z, c_x = axes3d.get(ax_r[0], ((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0))) if ax_r else ((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0))
            if len(loops) >= 2:
                return _bridge_two_loops_by_angle(loops[0], loops[1], c_org, c_z, c_x, same_sense)
            if len(loops) == 1 and len(stoks) >= 4:
                try:
                    c_rad = float(stoks[2])
                    semi_a = float(stoks[3])
                    if abs(math.tan(semi_a)) > 1e-4:
                        apex_dist = c_rad / math.tan(semi_a)
                        apex = _vec_sub(c_org, _vec_scale(c_z, apex_dist))
                        l0 = loops[0]
                        avg_d = sum(math.sqrt(sum((p[k] - c_org[k]) ** 2 for k in range(3))) for p in l0) / float(len(l0))
                        if math.sqrt(sum((apex[k] - c_org[k]) ** 2 for k in range(3))) <= max(0.01, avg_d * 4.0):
                            tris = []
                            n = len(l0)
                            for i in range(n):
                                a, b = l0[i], l0[(i + 1) % n]
                                tris.append((a, b, apex) if same_sense else (a, apex, b))
                            return tris
                except ValueError:
                    pass

        if len(loops) >= 2 and surf_type == "TOROIDAL_SURFACE":
            stoks = _split_top_level(surf_args)
            ax_r = _parse_refs(stoks[1]) if len(stoks) > 1 else _parse_refs(surf_args)
            c_org, c_z, c_x = axes3d.get(ax_r[0], ((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0))) if ax_r else ((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0))
            try:
                major_r = float(stoks[2]) if len(stoks) > 2 else 0.0
                minor_r = float(stoks[3]) if len(stoks) > 3 else 0.0
                return _bridge_torus_loops(loops[0], loops[1], c_org, c_z, c_x, major_r, minor_r, same_sense)
            except ValueError:
                return _bridge_two_loops_by_angle(loops[0], loops[1], c_org, c_z, c_x, same_sense)

        if len(loops) >= 2 and surf_type in ("B_SPLINE_SURFACE_WITH_KNOTS", "COMPLEX_ENTITY"):
            # Curved NURBS strip (e.g. duct/nozzle wall with two closed rim loops)
            c0 = tuple(sum(p[k] for p in loops[0]) / float(len(loops[0])) for k in range(3))
            c1 = tuple(sum(p[k] for p in loops[1]) / float(len(loops[1])) for k in range(3))
            diff = _vec_sub(c1, c0)
            if math.sqrt(_vec_dot(diff, diff)) > 1e-4:
                ax_z = _vec_norm(diff)
                fb = (1.0, 0.0, 0.0) if abs(ax_z[0]) < 0.9 else (0.0, 1.0, 0.0)
                return _bridge_two_loops_by_angle(loops[0], loops[1], c0, ax_z, fb, same_sense)

        if loops:
            plane_n = None
            if surf_type == "PLANE":
                ax_refs = _parse_refs(surf_args)
                if ax_refs and ax_refs[0] in axes3d:
                    plane_n = axes3d[ax_refs[0]][1]
                    if not same_sense:
                        plane_n = _vec_scale(plane_n, -1.0)
            return _triangulate_planar_loops(loops, plane_n, same_sense)
        return []

    def extract_shell_tris(shell_id: int) -> List[Tuple]:
        if shell_id not in entities:
            return []
        _, s_args = entities[shell_id]
        tris = []
        for fref in _parse_refs(s_args):
            tris.extend(triangulate_face(fref))
        return tris

    # Pre-triangulate every solid & standalone shell once (cache by entity ID!)
    solid_cache: Dict[int, Dict] = {}
    used_shells = set()

    for eid, (etype, args_s) in entities.items():
        if etype in ("MANIFOLD_SOLID_BREP", "BREP_WITH_VOIDS", "FACETED_BREP"):
            toks = _split_top_level(args_s)
            pname = _unquote(toks[0]) if toks else f"SOLID_{eid}"
            if not pname:
                pname = f"SOLID_{eid}"
            shell_refs = _parse_refs(toks[1]) if len(toks) > 1 else []
            tris = []
            for sref in shell_refs:
                used_shells.add(sref)
                tris.extend(extract_shell_tris(sref))
            if tris:
                col = solid_colors.get(eid, (0.72, 0.74, 0.76))
                solid_cache[eid] = {"name": pname, "triangles": tris, "color": col}

    for eid, (etype, args_s) in entities.items():
        if etype in ("CLOSED_SHELL", "OPEN_SHELL") and eid not in used_shells:
            toks = _split_top_level(args_s)
            pname = _unquote(toks[0]) if toks else f"SHELL_{eid}"
            tris = extract_shell_tris(eid)
            if tris:
                col = solid_colors.get(eid, (0.72, 0.74, 0.76))
                solid_cache[eid] = {"name": pname or f"SHELL_{eid}", "triangles": tris, "color": col}

    # --- STEP Assembly Hierarchy & 4x4 Transform Chain Resolver ---
    # 1) PRODUCT -> PRODUCT_DEFINITION_FORMATION -> PRODUCT_DEFINITION names
    product_names: Dict[int, str] = {}
    pdf_to_prod: Dict[int, int] = {}
    pd_to_name: Dict[int, str] = {}

    for eid, (etype, args_s) in entities.items():
        if etype == "PRODUCT":
            toks = _split_top_level(args_s)
            nm = _unquote(toks[1]) if len(toks) > 1 and _unquote(toks[1]) else (_unquote(toks[0]) if toks else "")
            if nm:
                product_names[eid] = nm

    for eid, (etype, args_s) in entities.items():
        if etype in ("PRODUCT_DEFINITION_FORMATION", "PRODUCT_DEFINITION_FORMATION_WITH_SPECIFIED_SOURCE"):
            toks = _split_top_level(args_s)
            refs = _parse_refs(toks[2]) if len(toks) > 2 else _parse_refs(args_s)
            if refs and refs[0] in product_names:
                pdf_to_prod[eid] = refs[0]

    for eid, (etype, args_s) in entities.items():
        if etype == "PRODUCT_DEFINITION":
            toks = _split_top_level(args_s)
            refs = _parse_refs(toks[2]) if len(toks) > 2 else _parse_refs(args_s)
            nm = ""
            if refs and refs[0] in pdf_to_prod:
                nm = product_names.get(pdf_to_prod[refs[0]], "")
            if not nm and toks:
                nm = _unquote(toks[0])
            if nm:
                pd_to_name[eid] = nm

    # 2) SHAPE_REPRESENTATION / ADVANCED_BREP_SHAPE_REPRESENTATION items + MAPPED_ITEM / REPRESENTATION_MAP
    rep_items: Dict[int, List[int]] = {}
    rep_names: Dict[int, str] = {}
    rep_maps: Dict[int, Tuple[int, int]] = {}  # rmap_id -> (origin_axis_id, mapped_rep_id)
    mapped_items: Dict[int, Tuple[str, int, int]] = {}  # mi_id -> (name, rep_map_id, target_axis_id)

    SHAPE_REP_TYPES = (
        "SHAPE_REPRESENTATION",
        "ADVANCED_BREP_SHAPE_REPRESENTATION",
        "MANIFOLD_SURFACE_SHAPE_REPRESENTATION",
        "FACETED_BREP_SHAPE_REPRESENTATION",
        "GEOMETRICALLY_BOUNDED_SURFACE_SHAPE_REPRESENTATION",
    )
    for eid, (etype, args_s) in entities.items():
        if etype in SHAPE_REP_TYPES:
            toks = _split_top_level(args_s)
            rname = _unquote(toks[0]) if toks else ""
            irefs = _parse_refs(toks[1]) if len(toks) > 1 else []
            rep_items[eid] = irefs
            if rname:
                rep_names[eid] = rname
        elif etype == "REPRESENTATION_MAP":
            toks = _split_top_level(args_s)
            r0 = _parse_refs(toks[0]) if len(toks) > 0 else []
            r1 = _parse_refs(toks[1]) if len(toks) > 1 else []
            if r0 and r1:
                rep_maps[eid] = (r0[0], r1[0])
        elif etype == "MAPPED_ITEM":
            toks = _split_top_level(args_s)
            mname = _unquote(toks[0]) if toks else ""
            r1 = _parse_refs(toks[1]) if len(toks) > 1 else []
            r2 = _parse_refs(toks[2]) if len(toks) > 2 else []
            if r1 and r2:
                mapped_items[eid] = (mname, r1[0], r2[0])

    # 3) PRODUCT_DEFINITION_SHAPE & SHAPE_DEFINITION_REPRESENTATION (PD <-> ShapeRep)
    pds_to_def: Dict[int, int] = {}  # PDS_id -> PD_id or NAUO_id
    pd_to_reps: Dict[int, List[int]] = {}
    rep_to_pd: Dict[int, int] = {}

    for eid, (etype, args_s) in entities.items():
        if etype == "PRODUCT_DEFINITION_SHAPE":
            toks = _split_top_level(args_s)
            refs = _parse_refs(toks[2]) if len(toks) > 2 else _parse_refs(args_s)
            if refs:
                pds_to_def[eid] = refs[0]

    for eid, (etype, args_s) in entities.items():
        if etype == "SHAPE_DEFINITION_REPRESENTATION":
            refs = _parse_refs(args_s)
            if len(refs) >= 2:
                def_id = pds_to_def.get(refs[0], refs[0])
                rep_id = refs[1]
                pd_to_reps.setdefault(def_id, []).append(rep_id)
                rep_to_pd[rep_id] = def_id

    # 4) SHAPE_REPRESENTATION_RELATIONSHIP (links abstract assembly SHAPE_REPRESENTATION to geometry BREP rep)
    rep_children_edges: Dict[int, List[Tuple[int, Mat4, str]]] = {}
    referenced_reps = set()

    # Track NAUO (parent PD -> child PD) + instance name
    nauo_info: Dict[int, Tuple[int, int, str]] = {}  # nauo_id -> (parent_pd, child_pd, occ_name)
    for eid, (etype, args_s) in entities.items():
        if etype == "NEXT_ASSEMBLY_USAGE_OCCURRENCE":
            toks = _split_top_level(args_s)
            occ_name = _unquote(toks[1]) if len(toks) > 1 and _unquote(toks[1]) else (_unquote(toks[0]) if toks else "")
            r_parent = _parse_refs(toks[3]) if len(toks) > 3 else []
            r_child = _parse_refs(toks[4]) if len(toks) > 4 else []
            if r_parent and r_child:
                nauo_info[eid] = (r_parent[0], r_child[0], occ_name)

    def _register_rep_rel(rep_rel_id: int, occ_label: str = "") -> None:
        if rep_rel_id in complex_entities:
            subs = complex_entities[rep_rel_id]
            rr_args = subs.get("REPRESENTATION_RELATIONSHIP", "")
            rrwt_args = subs.get("REPRESENTATION_RELATIONSHIP_WITH_TRANSFORMATION", "")
            if rr_args:
                toks = _split_top_level(rr_args)
                r1 = _parse_refs(toks[2]) if len(toks) > 2 else []
                r2 = _parse_refs(toks[3]) if len(toks) > 3 else []
                x_refs = _parse_refs(rrwt_args) if rrwt_args else []
                mat = get_idt_mat4(x_refs[0]) if x_refs else MAT4_IDENTITY
                if r1 and r2:
                    # Standard ISO 10303-21 CDSR convention: rep_1 is child (relating), rep_2 is parent (related) OR vice versa.
                    # Check NAUO if available via rep_to_pd, else rep_2 -> rep_1 (STEP AP214/AP242 standard: rep_1=child, rep_2=parent).
                    parent_r, child_r = r2[0], r1[0]
                    rep_children_edges.setdefault(parent_r, []).append((child_r, mat, occ_label))
                    referenced_reps.add(child_r)
        elif rep_rel_id in entities:
            et, a_s = entities[rep_rel_id]
            if et == "REPRESENTATION_RELATIONSHIP_WITH_TRANSFORMATION":
                toks = _split_top_level(a_s)
                r1 = _parse_refs(toks[2]) if len(toks) > 2 else []
                r2 = _parse_refs(toks[3]) if len(toks) > 3 else []
                r_x = _parse_refs(toks[4]) if len(toks) > 4 else []
                mat = get_idt_mat4(r_x[0]) if r_x else MAT4_IDENTITY
                if r1 and r2:
                    parent_r, child_r = r2[0], r1[0]
                    rep_children_edges.setdefault(parent_r, []).append((child_r, mat, occ_label))
                    referenced_reps.add(child_r)
            elif et == "SHAPE_REPRESENTATION_RELATIONSHIP":
                toks = _split_top_level(a_s)
                r1 = _parse_refs(toks[2]) if len(toks) > 2 else []
                r2 = _parse_refs(toks[3]) if len(toks) > 3 else []
                if r1 and r2:
                    # Links empty SHAPE_REPRESENTATION to ADVANCED_BREP_SHAPE_REPRESENTATION
                    # Parent is the one with fewer solids (or rep_1 -> rep_2)
                    rep_children_edges.setdefault(r1[0], []).append((r2[0], MAT4_IDENTITY, occ_label))
                    referenced_reps.add(r2[0])

    # Process CONTEXT_DEPENDENT_SHAPE_REPRESENTATION (links NAUO occurrence to transformed rep relationship!)
    cdsr_handled_rels = set()
    for eid, (etype, args_s) in entities.items():
        if etype == "CONTEXT_DEPENDENT_SHAPE_REPRESENTATION":
            refs = _parse_refs(args_s)
            if len(refs) >= 2:
                rel_id = refs[0]
                pds_id = refs[1]
                cdsr_handled_rels.add(rel_id)
                occ_label = ""
                nauo_id = pds_to_def.get(pds_id, -1)
                if nauo_id in nauo_info:
                    p_pd, c_pd, occ_nm = nauo_info[nauo_id]
                    occ_label = occ_nm or pd_to_name.get(c_pd, "")
                    # Ensure edge direction strictly obeys NAUO (parent_pd's rep -> child_pd's rep)!
                    rel_r1, rel_r2, mat = -1, -1, MAT4_IDENTITY
                    if rel_id in complex_entities:
                        subs = complex_entities[rel_id]
                        toks = _split_top_level(subs.get("REPRESENTATION_RELATIONSHIP", ""))
                        xr = _parse_refs(subs.get("REPRESENTATION_RELATIONSHIP_WITH_TRANSFORMATION", ""))
                        if len(toks) >= 4:
                            a1, a2 = _parse_refs(toks[2]), _parse_refs(toks[3])
                            if a1 and a2:
                                rel_r1, rel_r2 = a1[0], a2[0]
                        if xr:
                            mat = get_idt_mat4(xr[0])
                    elif rel_id in entities and entities[rel_id][0] == "REPRESENTATION_RELATIONSHIP_WITH_TRANSFORMATION":
                        toks = _split_top_level(entities[rel_id][1])
                        if len(toks) >= 5:
                            a1, a2, xr = _parse_refs(toks[2]), _parse_refs(toks[3]), _parse_refs(toks[4])
                            if a1 and a2:
                                rel_r1, rel_r2 = a1[0], a2[0]
                            if xr:
                                mat = get_idt_mat4(xr[0])
                    if rel_r1 > 0 and rel_r2 > 0:
                        parent_reps = set(pd_to_reps.get(p_pd, []))
                        child_reps = set(pd_to_reps.get(c_pd, []))
                        if rel_r1 in parent_reps and rel_r2 in child_reps:
                            parent_r, child_r = rel_r1, rel_r2
                        else:
                            parent_r, child_r = rel_r2, rel_r1
                        rep_children_edges.setdefault(parent_r, []).append((child_r, mat, occ_label))
                        referenced_reps.add(child_r)
                        continue
                _register_rep_rel(rel_id, occ_label)

    # Also process any standalone SHAPE_REPRESENTATION_RELATIONSHIP / RRWT not wrapped in CDSR
    for eid, (etype, args_s) in entities.items():
        if eid in cdsr_handled_rels:
            continue
        if etype in ("SHAPE_REPRESENTATION_RELATIONSHIP", "REPRESENTATION_RELATIONSHIP_WITH_TRANSFORMATION"):
            _register_rep_rel(eid, "")
        elif eid in complex_entities and "REPRESENTATION_RELATIONSHIP_WITH_TRANSFORMATION" in complex_entities[eid]:
            _register_rep_rel(eid, "")

    # Track MAPPED_ITEM referenced reps ONLY when the MAPPED_ITEM is actually placed
    # inside a real SHAPE_REPRESENTATION (NEVER from DRAUGHTING_MODEL / STYLED_ITEM contexts!).
    has_rep_mapped_items = False
    for irefs in rep_items.values():
        for item_id in irefs:
            if item_id in mapped_items:
                has_rep_mapped_items = True
                _, rmap_id, _ = mapped_items[item_id]
                if rmap_id in rep_maps:
                    _, child_rep = rep_maps[rmap_id]
                    referenced_reps.add(child_rep)

    # Check if this STEP file actually has assembly transforms or SHAPE_REPRESENTATION MAPPED_ITEM instancing
    has_assembly_graph = bool(rep_children_edges or has_rep_mapped_items)

    parts: List[Dict] = []
    emitted_solid_ids = set()

    def traverse_rep(rep_id: int, cur_mat: Mat4, prefix: str, depth: int = 0) -> None:
        if depth > 14 or len(parts) > 2500:
            return
        rep_label = ""
        if rep_id in rep_to_pd:
            rep_label = pd_to_name.get(rep_to_pd[rep_id], "")
        if not rep_label:
            rep_label = rep_names.get(rep_id, "")
        # Avoid meaningless generic labels like 'NONE' or 'SHAPE_REPRESENTATION'
        if rep_label.upper() in ("", "NONE", "SHAPE_REPRESENTATION", "OPEN CASCADE STEP TRANSLATOR"):
            rep_label = ""

        next_prefix = _join_hier_name(prefix, rep_label) if rep_label else prefix

        # Direct geometry items & MAPPED_ITEMs inside this representation
        for item_id in rep_items.get(rep_id, []):
            if item_id in solid_cache:
                sc = solid_cache[item_id]
                emitted_solid_ids.add(item_id)
                full_name = _join_hier_name(next_prefix, sc["name"]) if next_prefix else sc["name"]
                parts.append({
                    "name": full_name,
                    "triangles": _transform_triangles(sc["triangles"], cur_mat),
                    "color": sc["color"],
                })
            elif item_id in mapped_items:
                mname, rmap_id, target_ax = mapped_items[item_id]
                if rmap_id in rep_maps:
                    orig_ax, child_rep = rep_maps[rmap_id]
                    m_orig = axes_mat4.get(orig_ax, MAT4_IDENTITY)
                    m_targ = axes_mat4.get(target_ax, MAT4_IDENTITY)
                    rel_mat = _mat4_mul(m_targ, _mat4_inv_rigid(m_orig))
                    child_mat = _mat4_mul(cur_mat, rel_mat)
                    mi_prefix = _join_hier_name(next_prefix, mname) if mname else next_prefix
                    traverse_rep(child_rep, child_mat, mi_prefix, depth + 1)

        # Child representations linked via CDSR / RRWT / SRR
        for child_rep, rel_mat, occ_label in rep_children_edges.get(rep_id, []):
            child_mat = _mat4_mul(cur_mat, rel_mat)
            c_prefix = _join_hier_name(next_prefix, occ_label) if occ_label else next_prefix
            traverse_rep(child_rep, child_mat, c_prefix, depth + 1)

    if has_assembly_graph:
        def _count_rep_subtree(start_rep: int) -> int:
            seen_local = set()
            stack = [start_rep]
            total = 0
            while stack and total < 20000:
                cur = stack.pop()
                if cur in seen_local:
                    continue
                seen_local.add(cur)
                total += 1
                for item_id in rep_items.get(cur, []):
                    if item_id in solid_cache:
                        total += 2
                    elif item_id in mapped_items:
                        _, rmap_id, _ = mapped_items[item_id]
                        if rmap_id in rep_maps:
                            _, cr = rep_maps[rmap_id]
                            stack.append(cr)
                for cr, _, _ in rep_children_edges.get(cur, []):
                    stack.append(cr)
            return total

        # Priority 1: NAUO graph top PRODUCT_DEFINITIONs (all_pds - child_pds), largest subtree first!
        root_reps: List[int] = []
        if nauo_info:
            all_pds = set()
            child_pds = set()
            for p_pd, c_pd, _ in nauo_info.values():
                all_pds.add(p_pd)
                all_pds.add(c_pd)
                child_pds.add(c_pd)
            top_pds = list(all_pds - child_pds)
            if top_pds:
                # Score each top PD by reachable rep subtree size
                top_candidates: List[Tuple[int, int]] = []
                for tpd in top_pds:
                    for rid in pd_to_reps.get(tpd, []):
                        if rid in rep_items:
                            top_candidates.append((_count_rep_subtree(rid), rid))
                top_candidates.sort(key=lambda pair: pair[0], reverse=True)
                if top_candidates:
                    # Keep unreferenced top PD reps; if all were marked referenced, still pick the single largest top PD rep
                    unreferenced_top = [rid for _, rid in top_candidates if rid not in referenced_reps]
                    root_reps = unreferenced_top if unreferenced_top else [top_candidates[0][1]]

        # Priority 2: Any unreferenced representation in rep_items (excluding empty unattached nodes)
        if not root_reps:
            unreferenced = [rid for rid in rep_items.keys() if rid not in referenced_reps]
            if unreferenced:
                root_reps = unreferenced

        # Priority 3 (safe fallback — NEVER dump all rep_items.keys() as roots!):
        # Pick the single representation with the largest reachable subtree.
        if not root_reps and rep_items:
            best_rid = max(rep_items.keys(), key=_count_rep_subtree)
            root_reps = [best_rid]

        for rid in root_reps:
            # Skip root prefix so sub-assemblies stay clean
            top_prefix = ""
            traverse_rep(rid, MAT4_IDENTITY, top_prefix, 0)

    # Emit any remaining standalone solids ONLY when no assembly graph produced output
    # (Preserves backward compatibility with flat STEP files like taktik_rov_montaj.step
    # without dumping unrelated stray solids on top of a valid Fusion 360 assembly!)
    if not has_assembly_graph or not emitted_solid_ids:
        for sid, sc in solid_cache.items():
            if sid not in emitted_solid_ids:
                parts.append({
                    "name": sc["name"],
                    "triangles": sc["triangles"],
                    "color": sc["color"],
                })

    return parts


# ---------------------------------------------------------------------------
# Backend 0: FreeCAD 1.1+ OpenCASCADE Kernel (native B-Rep tessellation!)
# ---------------------------------------------------------------------------
def _find_freecadcmd() -> Optional[str]:
    import glob
    import shutil

    env_fc = os.environ.get("FREECAD_CMD", "").strip()
    if env_fc and os.path.isfile(env_fc):
        return env_fc
    which_fc = shutil.which("freecadcmd") or shutil.which("freecadcmd.exe") or shutil.which("FreeCADCmd")
    if which_fc:
        return which_fc
    candidates: List[str] = []
    for base in (
        r"C:\Program Files",
        r"C:\Program Files (x86)",
        os.path.expandvars(r"%LOCALAPPDATA%\Programs"),
    ):
        if base and os.path.isdir(base):
            candidates.extend(sorted(glob.glob(os.path.join(base, "FreeCAD*", "bin", "freecadcmd.exe")), reverse=True))
            candidates.extend(sorted(glob.glob(os.path.join(base, "FreeCAD*", "bin", "FreeCADCmd.exe")), reverse=True))
    for p in (
        "/usr/bin/freecadcmd",
        "/usr/local/bin/freecadcmd",
        "/Applications/FreeCAD.app/Contents/Resources/bin/FreeCADCmd",
    ):
        candidates.append(p)
    for c in candidates:
        if os.path.isfile(c):
            return c
    return None


def _guess_cad_part_color(full_name: str) -> Tuple[float, float, float]:
    u = full_name.upper()
    if any(k in u for k in ("PERVANE", "PROP", "BLADE")):
        return (0.86, 0.22, 0.16)
    if any(k in u for k in ("KOPUK", "FOAM", "BUOY", "YUZDUR")):
        return (0.14, 0.56, 0.86)
    if any(k in u for k in ("HAZNE", "TUP", "TUBE", "AKRIL", "ACRYL", "DOME", "KUBBE")):
        return (0.62, 0.80, 0.90)
    if any(k in u for k in ("SIGMA", "PROFIL", "6061", "ALUM", "FLANS", "FLANGE", "PLAKA", "KAPAK", "SABITLEME")):
        return (0.76, 0.79, 0.82)
    if any(k in u for k in ("KROM", "CELIK", "STEEL", "VIDA", "CIVATA", "SOMUN", "RULMAN", "MIL", "ASME", "DIN")):
        return (0.70, 0.72, 0.75)
    if any(k in u for k in ("MITRAS", "UTRAS", "MOTOR", "T200", "T500", "DIS_GOVDE", "NOZZLE", "NOZUL", "BURUN")):
        return (0.19, 0.21, 0.24)
    if any(k in u for k in ("BATARYA", "LIPO", "BATT")):
        return (0.14, 0.36, 0.68)
    if any(k in u for k in ("KAMERA", "CAMERA", "CAM", "LENS")):
        return (0.12, 0.14, 0.18)
    return (0.58, 0.62, 0.66)


def _extract_step_color_hints(step_path: str) -> Dict[str, Tuple[float, float, float]]:
    """Lightweight scan of STEP COLOUR_RGB + PRODUCT names to preserve CAD colors under headless FreeCAD."""
    hints: Dict[str, Tuple[float, float, float]] = {}
    try:
        with open(step_path, "r", encoding="utf-8", errors="ignore") as f:
            raw = f.read()
        colours: Dict[int, Tuple[float, float, float]] = {}
        for m in re.finditer(r"#(\d+)\s*=\s*COLOUR_RGB\s*\([^,]*,\s*([-+0-9.eE]+)\s*,\s*([-+0-9.eE]+)\s*,\s*([-+0-9.eE]+)\s*\)", raw):
            colours[int(m.group(1))] = (
                max(0.0, min(1.0, float(m.group(2)))),
                max(0.0, min(1.0, float(m.group(3)))),
                max(0.0, min(1.0, float(m.group(4)))),
            )
        if not colours:
            return hints
        # Map simple solid/shell names referenced by STYLED_ITEM -> direct COLOUR_RGB if nearby
        names_by_id: Dict[int, str] = {}
        for m in re.finditer(r"#(\d+)\s*=\s*(?:MANIFOLD_SOLID_BREP|BREP_WITH_VOIDS|FACETED_BREP|CLOSED_SHELL|OPEN_SHELL)\s*\(\s*'([^']+)'", raw):
            nm = _decode_iso10303_string(m.group(2)).strip()
            if nm and nm.upper() not in ("SOLID", "BODY", "NONE", "GOVDE", "PART"):
                names_by_id[int(m.group(1))] = nm
        style_refs: Dict[int, List[int]] = {}
        for m in re.finditer(r"#(\d+)\s*=\s*(?:SURFACE_SIDE_STYLE|SURFACE_STYLE_USAGE|FILL_AREA_STYLE|SURFACE_STYLE_FILL_AREA|PRESENTATION_STYLE_ASSIGNMENT)\s*\(([^;]+)\)", raw):
            refs = [int(x) for x in re.findall(r"#(\d+)", m.group(2))]
            style_refs[int(m.group(1))] = refs

        def _resolve_col(rid: int, depth: int = 0) -> Optional[Tuple[float, float, float]]:
            if depth > 6:
                return None
            if rid in colours:
                return colours[rid]
            for nxt in style_refs.get(rid, []):
                c = _resolve_col(nxt, depth + 1)
                if c is not None:
                    return c
            return None

        for m in re.finditer(r"(?:OVER_RIDING_)?STYLED_ITEM\s*\([^,]*,\s*\(([^)]*)\)\s*,\s*#(\d+)", raw):
            item_id = int(m.group(2))
            if item_id not in names_by_id:
                continue
            for sr in [int(x) for x in re.findall(r"#(\d+)", m.group(1))]:
                c = _resolve_col(sr)
                if c is not None:
                    hints[names_by_id[item_id].upper()] = c
                    break
    except Exception:
        pass
    return hints


def _try_freecad_occ(step_path: str, out_glb: str) -> Optional[str]:
    import subprocess
    import tempfile

    fc_cmd = _find_freecadcmd()
    if not fc_cmd:
        return None

    tmp_dir = tempfile.mkdtemp(prefix="rovlab_fc_")
    fc_cfg = os.path.join(tmp_dir, "fc_home")
    os.makedirs(fc_cfg, exist_ok=True)
    raw_bin = os.path.join(tmp_dir, "parts.rovbin")
    helper_py = os.path.join(tmp_dir, "export_step_occ.py")

    helper_code = r'''
import json, os, struct, sys
import FreeCAD, Import, MeshPart

step_in = os.environ["ROV_STEP_IN"]
out_bin = os.environ["ROV_OUT_BIN"]

doc = FreeCAD.newDocument("ROVStep")
Import.insert(step_in, doc.Name)
doc.recompute()

parts_meta = []
blobs = []
offset = 0

for obj in doc.Objects:
    if not hasattr(obj, "Shape") or obj.Shape is None or obj.Shape.isNull():
        continue
    if obj.TypeId not in ("Part::Feature", "Part::FeaturePython"):
        continue
    sh = obj.Shape
    if not sh.Faces:
        continue
    gp = obj.getGlobalPlacement()
    sh_w = sh.copy()
    sh_w.Placement = gp
    bb = sh_w.BoundBox
    max_dim = max(bb.XLength, bb.YLength, bb.ZLength, 0.01)

    # Adaptive NURBS deflection in native FreeCAD units (usually mm):
    # crisp curves on housings/nozzles/props while keeping large assemblies fast & clean!
    if max_dim < 14.0:
        lin_d, ang_d = max(0.32, max_dim * 0.055), 0.55
    elif max_dim < 120.0:
        lin_d, ang_d = max(0.28, max_dim * 0.0085), 0.36
    else:
        lin_d, ang_d = max(0.45, max_dim * 0.0045), 0.30

    # If file appears to be in meters (< 2.5 total), scale deflection accordingly
    if max_dim < 1.2:
        lin_d, ang_d = max(0.0008, max_dim * 0.008), 0.35

    m = MeshPart.meshFromShape(
        Shape=sh_w,
        LinearDeflection=lin_d,
        AngularDeflection=ang_d,
        Relative=False,
    )
    pts, facets = m.Topology
    if not facets:
        continue

    parents = []
    par = obj.getParentGeoFeatureGroup() if hasattr(obj, "getParentGeoFeatureGroup") else None
    guard = 0
    while par is not None and guard < 16:
        guard += 1
        parents.append(par.Label or par.Name)
        par = par.getParentGeoFeatureGroup() if hasattr(par, "getParentGeoFeatureGroup") else None
    parents.reverse()
    full_name = "/".join(parents + [obj.Label or obj.Name])

    arr = bytearray()
    for i0, i1, i2 in facets:
        p0, p1, p2 = pts[i0], pts[i1], pts[i2]
        arr.extend(struct.pack(
            "<9f",
            float(p0.x), float(p0.y), float(p0.z),
            float(p1.x), float(p1.y), float(p1.z),
            float(p2.x), float(p2.y), float(p2.z),
        ))
    blobs.append(bytes(arr))
    parts_meta.append({"name": full_name, "tri_count": len(facets), "offset": offset, "length": len(arr)})
    offset += len(arr)

meta_bytes = json.dumps(parts_meta, ensure_ascii=False).encode("utf-8")
with open(out_bin, "wb") as f:
    f.write(struct.pack("<I", len(meta_bytes)))
    f.write(meta_bytes)
    for b in blobs:
        f.write(b)
'''
    try:
        with open(helper_py, "w", encoding="utf-8") as f:
            f.write(helper_code)

        env = os.environ.copy()
        env["APPDATA"] = fc_cfg
        env["LOCALAPPDATA"] = fc_cfg
        env["USERPROFILE"] = fc_cfg
        env["HOME"] = fc_cfg
        env["FREECAD_USER_HOME"] = fc_cfg
        env["ROV_STEP_IN"] = os.path.abspath(step_path)
        env["ROV_OUT_BIN"] = raw_bin

        proc = subprocess.run(
            [fc_cmd, helper_py],
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=180,
            check=False,
        )
        if not os.path.isfile(raw_bin) or os.path.getsize(raw_bin) < 8:
            return None

        color_hints = _extract_step_color_hints(step_path)
        with open(raw_bin, "rb") as f:
            meta_len = struct.unpack("<I", f.read(4))[0]
            meta = json.loads(f.read(meta_len).decode("utf-8"))
            data_start = 4 + meta_len
            parts: List[Dict] = []
            for pm in meta:
                f.seek(data_start + int(pm["offset"]))
                chunk = f.read(int(pm["length"]))
                tri_n = int(pm["tri_count"])
                if tri_n <= 0 or len(chunk) < tri_n * 36:
                    continue
                vals = struct.unpack(f"<{tri_n * 9}f", chunk[: tri_n * 36])
                tris = [
                    (
                        (vals[k], vals[k + 1], vals[k + 2]),
                        (vals[k + 3], vals[k + 4], vals[k + 5]),
                        (vals[k + 6], vals[k + 7], vals[k + 8]),
                    )
                    for k in range(0, tri_n * 9, 9)
                ]
                full_name = str(pm["name"])
                leaf_u = full_name.split("/")[-1].strip().upper()
                col = color_hints.get(leaf_u) or _guess_cad_part_color(full_name)
                parts.append({"name": full_name, "triangles": tris, "color": col})

        if not parts:
            return None
        # Guard: synthetic/AP203 STEP assemblies with bare BREPs/MAPPED_ITEMs can lose solids
        # under headless FreeCAD Import.insert; verify against raw BREP entity count!
        try:
            with open(step_path, "r", encoding="utf-8", errors="ignore") as _rf:
                _raw_txt = _rf.read()
            raw_brep_n = len(re.findall(r"=\s*(?:MANIFOLD_SOLID_BREP|BREP_WITH_VOIDS|FACETED_BREP)\s*\(", _raw_txt))
            if len(parts) < raw_brep_n:
                return None
        except Exception:
            pass
        write_multipart_glb(parts, out_glb)
        return f"freecad-occ ({len(parts)} parts)"
    except Exception:
        return None
    finally:
        try:
            import shutil as _sh
            _sh.rmtree(tmp_dir, ignore_errors=True)
        except Exception:
            pass


def convert_step_to_glb(step_path: str, out_glb: str) -> str:
    if not os.path.isfile(step_path):
        raise FileNotFoundError(f"STEP dosyası bulunamadı: {step_path}")

    fc_info = _try_freecad_occ(step_path, out_glb)
    if fc_info:
        return fc_info
    if _try_trimesh_cascadio(step_path, out_glb):
        return "cascadio+trimesh"
    if _try_gmsh(step_path, out_glb):
        return "gmsh"

    parts = _parse_step_pure_python(step_path)
    if not parts:
        raise RuntimeError(
            "STEP dosyasından katı gövde çıkarılamadı. Karmaşık NURBS yüzeyli STEP dosyaları için "
            "FreeCAD 1.x veya 'pip install cascadio trimesh' / 'pip install gmsh' kurabilirsiniz."
        )
    write_multipart_glb(parts, out_glb)
    return f"builtin-iso10303-v4 ({len(parts)} parts)"


def main() -> int:
    if len(sys.argv) < 3:
        print("Usage: python step_to_glb.py <input.step> <output.glb>", file=sys.stderr)
        return 2
    step_in = sys.argv[1]
    glb_out = sys.argv[2]
    try:
        backend = convert_step_to_glb(step_in, glb_out)
        print(f"OK [{backend}] -> {glb_out}")
        return 0
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
