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
        "asset": {"version": "2.0", "generator": "ROVLab step_to_glb.py v3"},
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


def _unquote(s: str) -> str:
    s = s.strip()
    if len(s) >= 2 and s[0] == "'" and s[-1] == "'":
        return s[1:-1]
    return s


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
            if r_geo and r_geo[0] in entities and entities[r_geo[0]][0] == "CIRCLE":
                ctoks = _split_top_level(entities[r_geo[0]][1])
                ax_r = _parse_refs(ctoks[1]) if len(ctoks) > 1 else []
                rad = float(ctoks[2]) if len(ctoks) > 2 else 0.0
                if ax_r and ax_r[0] in axes3d and rad > 1e-6:
                    c_org, c_z, c_x = axes3d[ax_r[0]]
                    return _sample_circle_points(c_org, c_z, c_x, rad, p1 if oe_sense else p2, p2 if oe_sense else p1, eff_sense)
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

        if len(loops) == 2 and surf_refs and surf_refs[0] in entities and entities[surf_refs[0]][0] == "CYLINDRICAL_SURFACE":
            l0, l1 = loops[0], loops[1]
            if len(l0) == len(l1) and len(l0) >= 4:
                best_shift = 0
                best_d = float("inf")
                for sh in range(len(l1)):
                    d = sum((l0[0][k] - l1[sh][k]) ** 2 for k in range(3))
                    if d < best_d:
                        best_d = d
                        best_shift = sh
                l1_aligned = l1[best_shift:] + l1[:best_shift]
                d_fwd = sum((l0[1][k] - l1_aligned[1][k]) ** 2 for k in range(3))
                d_rev = sum((l0[1][k] - l1_aligned[-1][k]) ** 2 for k in range(3))
                if d_rev < d_fwd:
                    l1_aligned = [l1_aligned[0]] + list(reversed(l1_aligned[1:]))
                tris = []
                n = len(l0)
                for i in range(n):
                    ni = (i + 1) % n
                    a, b, c, d_pt = l0[i], l0[ni], l1_aligned[ni], l1_aligned[i]
                    if same_sense:
                        tris.append((a, b, c))
                        tris.append((a, c, d_pt))
                    else:
                        tris.append((a, c, b))
                        tris.append((a, d_pt, c))
                return tris

        tris = []
        if loops:
            outer = loops[0]
            plane_n = None
            if surf_refs and surf_refs[0] in entities and entities[surf_refs[0]][0] == "PLANE":
                ax_refs = _parse_refs(entities[surf_refs[0]][1])
                if ax_refs and ax_refs[0] in axes3d:
                    plane_n = axes3d[ax_refs[0]][1]
                    if not same_sense:
                        plane_n = _vec_scale(plane_n, -1.0)

            p0 = outer[0]
            if plane_n is not None and len(outer) >= 3:
                n_est = _compute_normal(p0, outer[1], outer[2])
                if _vec_dot(n_est, plane_n) < 0.0:
                    outer = list(reversed(outer))
                    p0 = outer[0]
            elif not same_sense:
                outer = list(reversed(outer))
                p0 = outer[0]

            for i in range(1, len(outer) - 1):
                tris.append((p0, outer[i], outer[i + 1]))
        return tris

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

    # Track MAPPED_ITEM referenced reps so we know which reps are roots vs instanced children
    for mi_id, (mname, rmap_id, target_ax) in mapped_items.items():
        if rmap_id in rep_maps:
            _, child_rep = rep_maps[rmap_id]
            referenced_reps.add(child_rep)

    # Check if this STEP file actually has assembly transforms or MAPPED_ITEM instancing
    has_assembly_graph = bool(rep_children_edges or mapped_items)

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
        # Find root representations (those never referenced as a child by another rep)
        root_reps = [rid for rid in rep_items.keys() if rid not in referenced_reps]
        if not root_reps:
            root_reps = list(rep_items.keys())
        for rid in root_reps:
            # Skip root prefix if there's only 1 top-level root assembly wrapper so sub-assemblies stay clean
            top_prefix = ""
            traverse_rep(rid, MAT4_IDENTITY, top_prefix, 0)

    # Emit any remaining standalone solids not traversed through an assembly graph
    # (Preserves 100% backward compatibility with simple flat STEP files like taktik_rov_montaj.step!)
    for sid, sc in solid_cache.items():
        if sid not in emitted_solid_ids:
            parts.append({
                "name": sc["name"],
                "triangles": sc["triangles"],
                "color": sc["color"],
            })

    return parts


def convert_step_to_glb(step_path: str, out_glb: str) -> str:
    if not os.path.isfile(step_path):
        raise FileNotFoundError(f"STEP dosyası bulunamadı: {step_path}")

    if _try_trimesh_cascadio(step_path, out_glb):
        return "cascadio+trimesh"
    if _try_gmsh(step_path, out_glb):
        return "gmsh"

    parts = _parse_step_pure_python(step_path)
    if not parts:
        raise RuntimeError(
            "STEP dosyasından katı gövde çıkarılamadı. Karmaşık NURBS yüzeyli STEP dosyaları için "
            "'pip install cascadio trimesh' veya 'pip install gmsh' kurabilirsiniz."
        )
    write_multipart_glb(parts, out_glb)
    return f"builtin-iso10303-v3 ({len(parts)} parts)"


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
