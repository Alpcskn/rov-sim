#!/usr/bin/env python3
"""
Shared Blender 5.3+ parametric CAD/ROV geometry, PBR material, thruster-STEP loader,
and Cycles studio rendering utilities for the rov-sim fleet.

Coordinate Convention (all callers pass Godot 3D meters):
  -Z = Forward (Bow / Burun)     +Z = Aft (Stern / Kic)
  +Y = Up (Ust)                  -Y = Down (Alt)
  +X = Starboard (Sancak / Sag)  -X = Port (Iskele / Sol)
g2b() maps (x, y, z)_godot -> (x, -z, y)_blender (proper +1 det rotation matching glTF Y-up).
"""

import json
import math
import os
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler


# ---------------------------------------------------------------------------
# Coordinate & Hierarchy Helpers
# ---------------------------------------------------------------------------
P_G2B = Matrix(((1.0, 0.0, 0.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)))


def g2b(pt):
    return Vector((pt[0], -pt[2], pt[1]))


def grot_to_bmat(rot_deg_g):
    r_g = Euler(tuple(math.radians(a) for a in rot_deg_g), 'YXZ').to_matrix()
    return P_G2B @ r_g @ P_G2B.transposed()


def basis_g_to_bmat(col_x, col_y, col_z):
    r_g = Matrix((
        (col_x[0], col_y[0], col_z[0]),
        (col_x[1], col_y[1], col_z[1]),
        (col_x[2], col_y[2], col_z[2]),
    ))
    return P_G2B @ r_g @ P_G2B.transposed()


def make_col(name, parent=None):
    col = bpy.data.collections.new(name)
    if parent is None:
        bpy.context.scene.collection.children.link(col)
    else:
        parent.children.link(col)
    return col


def link_obj(obj, col):
    for c in list(obj.users_collection):
        c.objects.unlink(obj)
    col.objects.link(obj)
    return obj


def _local_matrix(obj):
    if obj.rotation_mode == 'QUATERNION':
        rot = obj.rotation_quaternion.to_matrix().to_4x4()
    else:
        rot = obj.rotation_euler.to_matrix().to_4x4()
    return Matrix.Translation(obj.location) @ rot @ Matrix.Diagonal((obj.scale.x, obj.scale.y, obj.scale.z, 1.0))


def _world_matrix(obj):
    m = _local_matrix(obj)
    cur = obj
    while cur.parent is not None:
        m = _local_matrix(cur.parent) @ cur.matrix_parent_inverse @ m
        cur = cur.parent
    return m


def set_parent_keep(obj, parent):
    if parent is None:
        obj.parent = None
        return
    mw_obj = _world_matrix(obj)
    mw_par = _world_matrix(parent)
    obj.parent = parent
    obj.matrix_parent_inverse = mw_par.inverted()
    loc, rot, sca = mw_obj.decompose()
    obj.location = loc
    obj.rotation_mode = 'QUATERNION'
    obj.rotation_quaternion = rot
    obj.scale = sca


def set_mat(obj, mat):
    if obj.data.materials:
        obj.data.materials[0] = mat
    else:
        obj.data.materials.append(mat)


def apply_smooth_angle(mesh, angle_deg=34.0):
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.edges.ensure_lookup_table()
    bm.faces.ensure_lookup_table()
    thresh = math.radians(angle_deg)
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        if len(e.link_faces) == 2:
            e.smooth = (e.calc_face_angle(0.0) <= thresh)
        else:
            e.smooth = False
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()


def add_edge_split_sharp(obj):
    mod = obj.modifiers.new("EdgeSplitSharp", 'EDGE_SPLIT')
    mod.use_edge_angle = False
    mod.use_edge_sharp = True


def apply_modifiers_to_mesh(obj):
    """Evaluate all modifiers on a mesh object directly into its mesh datablock and remove them.
    Must be run BEFORE creating Shape Keys so export_apply=False preserves final shading & topology.
    """
    if obj.type != 'MESH' or not obj.modifiers:
        return obj
    bpy.context.view_layer.update()
    deps = bpy.context.evaluated_depsgraph_get()
    old_mesh = obj.data
    new_mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(deps))
    new_mesh.name = old_mesh.name + "_applied"
    for m in list(obj.modifiers):
        obj.modifiers.remove(m)
    obj.data = new_mesh
    if old_mesh.users == 0:
        bpy.data.meshes.remove(old_mesh, do_unlink=True)
    return obj


# ---------------------------------------------------------------------------
# Animation & NLA Track Helpers (Blender 5.3 Slotted Actions -> glTF NLA)
# ---------------------------------------------------------------------------
def smoothstep(t):
    t = max(0.0, min(1.0, float(t)))
    return t * t * (3.0 - 2.0 * t)


def ensure_quat_continuity(prev_q, q):
    q = q.normalized()
    if prev_q is not None and q.dot(prev_q) < 0.0:
        q = -q
    return q


def _iter_action_fcurves(act):
    """Yield all fcurves from a Blender 5.3 layered/slotted Action (with legacy fallback)."""
    if hasattr(act, "layers") and act.layers:
        for layer in act.layers:
            for strip in getattr(layer, "strips", ()):
                for cb in getattr(strip, "channelbags", ()):
                    for fc in cb.fcurves:
                        yield fc
    elif hasattr(act, "fcurves"):
        for fc in act.fcurves:
            yield fc


def set_action_interpolation(act, interp='LINEAR'):
    for fc in _iter_action_fcurves(act):
        for kp in fc.keyframe_points:
            kp.interpolation = interp


def add_nla_clip(id_data, track_name, action_name, key_fn, frame_start=0, frame_end=1,
                 interpolation=None, mute=True):
    """Record keyframes into a dedicated Blender Action and push it onto a named NLA track.

    Multiple objects sharing the exact same `track_name` merge into one glTF animation clip when
    exported with export_animation_mode='NLA_TRACKS', export_merge_animation='NLA_TRACK'.
    """
    ad = id_data.animation_data or id_data.animation_data_create()
    act = bpy.data.actions.new(action_name)
    act.use_fake_user = False
    ad.action = act
    key_fn(id_data)
    if interpolation is not None:
        set_action_interpolation(act, interpolation)
    ad.action = None
    tr = ad.nla_tracks.new()
    tr.name = track_name
    st = tr.strips.new(action_name, int(frame_start), act)
    st.frame_start = float(frame_start)
    st.frame_end = float(frame_end)
    tr.mute = mute
    ad.use_nla = True
    return act, tr, st


def _iter_col_objs(col):
    for o in col.objects:
        yield o
    for ch in col.children:
        yield from _iter_col_objs(ch)


def collection_has_shape_keys(col):
    for o in _iter_col_objs(col):
        if o.type == 'MESH' and o.data and getattr(o.data, "shape_keys", None) and o.data.shape_keys.key_blocks:
            return True
    return False


def collection_has_nla(col):
    for o in _iter_col_objs(col):
        if o.animation_data and len(o.animation_data.nla_tracks) > 0:
            return True
        if o.type == 'MESH' and o.data and getattr(o.data, "shape_keys", None):
            sk = o.data.shape_keys
            if sk.animation_data and len(sk.animation_data.nla_tracks) > 0:
                return True
    return False


def set_collection_nla_pose(col, track_name, frame):
    """Unmute only `track_name` inside `col` and evaluate `frame` for Cycles preview rendering."""
    for o in _iter_col_objs(col):
        if o.animation_data:
            o.animation_data.action = None
            o.animation_data.use_nla = True
            for tr in o.animation_data.nla_tracks:
                active = (tr.name == track_name)
                tr.mute = not active
                tr.is_solo = active
        if o.type == 'MESH' and o.data and getattr(o.data, "shape_keys", None):
            sk = o.data.shape_keys
            if sk.animation_data:
                sk.animation_data.action = None
                sk.animation_data.use_nla = True
                for tr in sk.animation_data.nla_tracks:
                    active = (tr.name == track_name)
                    tr.mute = not active
                    tr.is_solo = active
            sk.update_tag()
            o.update_tag()
    bpy.context.scene.frame_set(int(frame))
    bpy.context.view_layer.update()


def mute_collection_nla(col):
    """Mute all NLA tracks in `col` and return timeline to frame 0 so rest transforms remain clean."""
    for o in _iter_col_objs(col):
        if o.animation_data:
            o.animation_data.action = None
            for tr in o.animation_data.nla_tracks:
                tr.is_solo = False
                tr.mute = True
        if o.type == 'MESH' and o.data and getattr(o.data, "shape_keys", None):
            sk = o.data.shape_keys
            if sk.animation_data:
                sk.animation_data.action = None
                for tr in sk.animation_data.nla_tracks:
                    tr.is_solo = False
                    tr.mute = True
            for kb in sk.key_blocks:
                if kb.name != "Basis":
                    kb.value = 0.0
            sk.update_tag()
            o.update_tag()
    bpy.context.scene.frame_set(0)
    bpy.context.view_layer.update()


# ---------------------------------------------------------------------------
# 2D Profile & 3D Primitive Builders (Godot space!)
# ---------------------------------------------------------------------------
def round_poly_2d(pts, radii, segs=6):
    n = len(pts)
    if isinstance(radii, (int, float)):
        radii = [float(radii)] * n
    out = []
    for i in range(n):
        p_prev = Vector(pts[(i - 1) % n])
        p_curr = Vector(pts[i])
        p_next = Vector(pts[(i + 1) % n])
        r = radii[i]
        v1 = p_prev - p_curr
        v2 = p_next - p_curr
        l1, l2 = v1.length, v2.length
        if r <= 1e-6 or l1 < 1e-6 or l2 < 1e-6:
            out.append((p_curr.x, p_curr.y))
            continue
        v1.normalize()
        v2.normalize()
        dot = max(-0.9999, min(0.9999, v1.dot(v2)))
        half_ang = 0.5 * math.acos(dot)
        if half_ang < 1e-4 or abs(half_ang - math.pi * 0.5) < 1e-4:
            out.append((p_curr.x, p_curr.y))
            continue
        tan_len = r / math.tan(half_ang)
        max_tan = min(l1, l2) * 0.44
        if tan_len > max_tan:
            tan_len = max_tan
            r = tan_len * math.tan(half_ang)
        a_pt = p_curr + v1 * tan_len
        b_pt = p_curr + v2 * tan_len
        bis = v1 + v2
        if bis.length < 1e-6:
            out.append((p_curr.x, p_curr.y))
            continue
        bis.normalize()
        center = p_curr + bis * (r / math.sin(half_ang))
        ang_a = math.atan2(a_pt.y - center.y, a_pt.x - center.x)
        ang_b = math.atan2(b_pt.y - center.y, b_pt.x - center.x)
        diff = ang_b - ang_a
        while diff > math.pi:
            diff -= 2.0 * math.pi
        while diff < -math.pi:
            diff += 2.0 * math.pi
        for s in range(segs + 1):
            ang = ang_a + diff * (s / segs)
            out.append((center.x + r * math.cos(ang), center.y + r * math.sin(ang)))
    return out


def circle_2d(cu, cv, r, segs=36):
    return [(cu + r * math.cos(2.0 * math.pi * i / segs),
             cv + r * math.sin(2.0 * math.pi * i / segs)) for i in range(segs)]


def stadium_2d(cu, cv, length, width, angle_deg=0.0, segs=10):
    r = width * 0.5
    hl = max(0.0, length * 0.5 - r)
    ca = math.cos(math.radians(angle_deg))
    sa = math.sin(math.radians(angle_deg))
    pts = []
    for i in range(segs + 1):
        a = -math.pi * 0.5 + math.pi * (i / segs)
        pts.append((hl + r * math.cos(a), r * math.sin(a)))
    for i in range(segs + 1):
        a = math.pi * 0.5 + math.pi * (i / segs)
        pts.append((-hl + r * math.cos(a), r * math.sin(a)))
    return [(cu + u * ca - v * sa, cv + u * sa + v * ca) for (u, v) in pts]


def create_2d_plate(name, outer_pts, holes, thickness, bevel_depth, plane, offset, mat, col, parent=None, bevel_res=2):
    cd = bpy.data.curves.new(name + "_curve", 'CURVE')
    cd.dimensions = '2D'
    cd.fill_mode = 'BOTH'
    cd.extrude = max(0.0002, thickness * 0.5 - bevel_depth)
    cd.bevel_depth = bevel_depth
    cd.bevel_resolution = bevel_res
    cd.resolution_u = 1

    def add_loop(pts):
        sp = cd.splines.new('POLY')
        sp.points.add(len(pts) - 1)
        for idx, (u, v) in enumerate(pts):
            sp.points[idx].co = (u, v, 0.0, 1.0)
        sp.use_cyclic_u = True

    add_loop(outer_pts)
    for h in holes:
        add_loop(h)

    tmp = bpy.data.objects.new(name + "_tmp", cd)
    bpy.context.scene.collection.objects.link(tmp)
    deps = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(tmp.evaluated_get(deps))
    mesh.name = name
    bpy.data.objects.remove(tmp, do_unlink=True)
    bpy.data.curves.remove(cd, do_unlink=True)

    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    for vert in bm.verts:
        u, v, w = vert.co.x, vert.co.y, vert.co.z
        if plane == 'YZ':
            gp = (offset + w, v, u)
        elif plane == 'XY':
            gp = (u, v, offset + w)
        elif plane == 'XZ':
            gp = (u, offset + w, v)
        else:
            raise ValueError(plane)
        vert.co = g2b(gp)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    apply_smooth_angle(mesh, 36.0)
    obj = bpy.data.objects.new(name, mesh)
    set_mat(obj, mat)
    link_obj(obj, col)
    add_edge_split_sharp(obj)
    if parent is not None:
        set_parent_keep(obj, parent)
    return obj


def create_loft_solid(name, rings_godot, mat, col, parent=None, cap_bottom=True, cap_top=True, angle_deg=32.0):
    bm = bmesh.new()
    v_rings = [[bm.verts.new(g2b(p)) for p in ring] for ring in rings_godot]
    nr, nv = len(v_rings), len(v_rings[0])
    for r in range(nr - 1):
        for i in range(nv):
            j = (i + 1) % nv
            bm.faces.new((v_rings[r][i], v_rings[r][j], v_rings[r + 1][j], v_rings[r + 1][i]))
    if cap_bottom and nv >= 3:
        fb = bm.faces.new(list(reversed(v_rings[0])))
        bmesh.ops.triangulate(bm, faces=[fb], quad_method='BEAUTY', ngon_method='EAR_CLIP')
    if cap_top and nv >= 3:
        ft = bm.faces.new(v_rings[-1])
        bmesh.ops.triangulate(bm, faces=[ft], quad_method='BEAUTY', ngon_method='EAR_CLIP')
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    apply_smooth_angle(mesh, angle_deg)
    obj = bpy.data.objects.new(name, mesh)
    set_mat(obj, mat)
    link_obj(obj, col)
    add_edge_split_sharp(obj)
    if parent is not None:
        set_parent_keep(obj, parent)
    return obj


def build_lathe_mesh(name, profile_rz, segs=48, closed_profile=True, angle_deg=36.0):
    bm = bmesh.new()
    n = len(profile_rz)
    rings = []
    for (r, z) in profile_rz:
        if r <= 1e-6:
            rings.append([bm.verts.new((0.0, 0.0, z))])
        else:
            rings.append([bm.verts.new((r * math.cos(2.0 * math.pi * s / segs),
                                        r * math.sin(2.0 * math.pi * s / segs), z)) for s in range(segs)])
    count = n if closed_profile else n - 1
    for i in range(count):
        r0, r1 = rings[i], rings[(i + 1) % n]
        if len(r0) == 1 and len(r1) == 1:
            continue
        elif len(r0) == 1:
            for s in range(segs):
                bm.faces.new((r0[0], r1[s], r1[(s + 1) % segs]))
        elif len(r1) == 1:
            for s in range(segs):
                bm.faces.new((r0[s], r1[0], r0[(s + 1) % segs]))
        else:
            for s in range(segs):
                sn = (s + 1) % segs
                try:
                    bm.faces.new((r0[s], r1[s], r1[sn], r0[sn]))
                except ValueError:
                    pass
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    apply_smooth_angle(mesh, angle_deg)
    return mesh


def create_lathe(name, profile_rz, origin_g, axis_g, segs, mat, col, parent=None, closed_profile=True, angle_deg=36.0):
    mesh = build_lathe_mesh(name, profile_rz, segs=segs, closed_profile=closed_profile, angle_deg=angle_deg)
    obj = bpy.data.objects.new(name, mesh)
    obj.location = g2b(origin_g)
    ax_b = g2b(axis_g).normalized()
    obj.rotation_mode = 'QUATERNION'
    obj.rotation_quaternion = Vector((0.0, 0.0, 1.0)).rotation_difference(ax_b)
    set_mat(obj, mat)
    link_obj(obj, col)
    add_edge_split_sharp(obj)
    if parent is not None:
        set_parent_keep(obj, parent)
    return obj


def create_box(name, size_g, pos_g, mat, col, rot_deg_g=(0.0, 0.0, 0.0), bevel=0.0012, segs=2, parent=None):
    sx, sy, sz = size_g
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co.x *= sx
        v.co.y *= sz
        v.co.z *= sy
    if bevel > 1e-6:
        b = min(bevel, min(sx, sy, sz) * 0.42)
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=b, segments=segs, profile=0.5,
                        affect='EDGES', clamp_overlap=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    apply_smooth_angle(mesh, 38.0)
    obj = bpy.data.objects.new(name, mesh)
    obj.location = g2b(pos_g)
    if any(abs(a) > 1e-5 for a in rot_deg_g):
        obj.rotation_mode = 'QUATERNION'
        obj.rotation_quaternion = grot_to_bmat(rot_deg_g).to_quaternion()
    set_mat(obj, mat)
    link_obj(obj, col)
    if bevel > 1e-6:
        add_edge_split_sharp(obj)
    if parent is not None:
        set_parent_keep(obj, parent)
    return obj


def create_cyl(name, r, length, pos_g, axis_g, mat, col, segs=28, bevel=0.0008, parent=None):
    hl = length * 0.5
    b = min(bevel, r * 0.35, hl * 0.4)
    if b > 1e-6:
        prof = [(0.0, -hl), (r - b, -hl), (r, -hl + b), (r, hl - b), (r - b, hl), (0.0, hl)]
    else:
        prof = [(0.0, -hl), (r, -hl), (r, hl), (0.0, hl)]
    return create_lathe(name, prof, pos_g, axis_g, segs, mat, col, parent=parent, closed_profile=False)


def create_cable(name, pts_godot, radius, mat, col, parent=None, bevel_res=5, res_u=14):
    cd = bpy.data.curves.new(name + "_c", 'CURVE')
    cd.dimensions = '3D'
    cd.resolution_u = res_u
    cd.bevel_depth = radius
    cd.bevel_resolution = bevel_res
    cd.use_fill_caps = True
    sp = cd.splines.new('BEZIER')
    sp.bezier_points.add(len(pts_godot) - 1)
    for i, p in enumerate(pts_godot):
        bp = sp.bezier_points[i]
        bp.co = g2b(p)
        bp.handle_left_type = 'AUTO'
        bp.handle_right_type = 'AUTO'
    tmp = bpy.data.objects.new(name + "_tmp", cd)
    bpy.context.scene.collection.objects.link(tmp)
    deps = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(tmp.evaluated_get(deps))
    mesh.name = name
    bpy.data.objects.remove(tmp, do_unlink=True)
    bpy.data.curves.remove(cd, do_unlink=True)
    apply_smooth_angle(mesh, 42.0)
    obj = bpy.data.objects.new(name, mesh)
    set_mat(obj, mat)
    link_obj(obj, col)
    add_edge_split_sharp(obj)
    if parent is not None:
        set_parent_keep(obj, parent)
    return obj


def add_empty(name, pos_g, rot_deg_g, size, col, parent=None, display_type='ARROWS'):
    em = bpy.data.objects.new(name, None)
    em.empty_display_type = display_type
    em.empty_display_size = size
    em.location = g2b(pos_g)
    if any(abs(a) > 1e-5 for a in rot_deg_g):
        em.rotation_mode = 'QUATERNION'
        em.rotation_quaternion = grot_to_bmat(rot_deg_g).to_quaternion()
    link_obj(em, col)
    if parent is not None:
        set_parent_keep(em, parent)
    return em


def add_empty_basis(name, pos_g, col_x, col_y, col_z, size, col, parent=None, display_type='ARROWS'):
    em = bpy.data.objects.new(name, None)
    em.empty_display_type = display_type
    em.empty_display_size = size
    em.location = g2b(pos_g)
    em.rotation_mode = 'QUATERNION'
    em.rotation_quaternion = basis_g_to_bmat(col_x, col_y, col_z).to_quaternion()
    link_obj(em, col)
    if parent is not None:
        set_parent_keep(em, parent)
    return em


# Cached SHCS Bolt & Washer (keyed by size + material name so mesh datablocks never alias materials!)
_BOLT_CACHE = {}


def clear_caches():
    _BOLT_CACHE.clear()


def _get_bolt_mesh(r_head, h_head, mat_tag=""):
    key = ("B", round(r_head, 5), round(h_head, 5), mat_tag)
    if key in _BOLT_CACHE:
        return _BOLT_CACHE[key]
    b = r_head * 0.16
    r_sock = r_head * 0.52
    d_sock = h_head * 0.58
    prof = [
        (0.0, 0.0), (r_head, 0.0), (r_head, h_head - b),
        (r_head - b, h_head), (r_sock, h_head), (r_sock, h_head - d_sock),
        (0.0, h_head - d_sock),
    ]
    mesh = build_lathe_mesh(f"BoltMesh_{key[1]}_{mat_tag}", prof, segs=16, closed_profile=False, angle_deg=30.0)
    _BOLT_CACHE[key] = mesh
    return mesh


def _get_washer_mesh(r_in, r_out, h, mat_tag=""):
    key = ("W", round(r_in, 5), round(r_out, 5), round(h, 5), mat_tag)
    if key in _BOLT_CACHE:
        return _BOLT_CACHE[key]
    b = h * 0.25
    prof = [(r_in, 0.0), (r_out, 0.0), (r_out, h - b), (r_out - b, h), (r_in, h)]
    mesh = build_lathe_mesh(f"WasherMesh_{key[1]}_{mat_tag}", prof, segs=18, closed_profile=True, angle_deg=32.0)
    _BOLT_CACHE[key] = mesh
    return mesh


def add_bolt(name, pos_g, normal_g, size_m=0.004, mat=None, col=None, parent=None, washer_mat=None):
    r_head = size_m * 0.85
    h_head = size_m * 0.72
    n_b = g2b(normal_g).normalized()
    quat = Vector((0.0, 0.0, 1.0)).rotation_difference(n_b)
    p_b = g2b(pos_g)
    offset = 0.0
    if washer_mat is not None:
        wh = size_m * 0.24
        wm = _get_washer_mesh(size_m * 0.56, r_head * 1.42, wh, mat_tag=washer_mat.name)
        wo = bpy.data.objects.new(name + "_W", wm)
        wo.location = p_b
        wo.rotation_mode = 'QUATERNION'
        wo.rotation_quaternion = quat
        set_mat(wo, washer_mat)
        link_obj(wo, col)
        if parent is not None:
            set_parent_keep(wo, parent)
        offset = wh * 0.85
    bm = _get_bolt_mesh(r_head, h_head, mat_tag=mat.name if mat else "")
    bo = bpy.data.objects.new(name, bm)
    bo.location = p_b + n_b * offset
    bo.rotation_mode = 'QUATERNION'
    bo.rotation_quaternion = quat
    set_mat(bo, mat)
    link_obj(bo, col)
    if parent is not None:
        set_parent_keep(bo, parent)
    return bo


def apply_bool_diff(target_obj, cutter_obj):
    """Apply an EXACT boolean difference cutting cutter_obj out of target_obj, removing cutter_obj."""
    # Temporarily disable EdgeSplit so we don't bake split edges before re-smoothing
    es_mods = [m for m in target_obj.modifiers if m.type == 'EDGE_SPLIT']
    for m in es_mods:
        m.show_viewport = False
    mod = target_obj.modifiers.new("BoolCut_" + cutter_obj.name, 'BOOLEAN')
    mod.operation = 'DIFFERENCE'
    mod.solver = 'EXACT'
    mod.object = cutter_obj
    bpy.context.view_layer.update()
    deps = bpy.context.evaluated_depsgraph_get()
    old_mesh = target_obj.data
    new_mesh = bpy.data.meshes.new_from_object(target_obj.evaluated_get(deps))
    new_mesh.name = old_mesh.name + "_c"
    for m in list(target_obj.modifiers):
        target_obj.modifiers.remove(m)
    target_obj.data = new_mesh
    bpy.data.meshes.remove(old_mesh, do_unlink=True)
    bpy.data.objects.remove(cutter_obj, do_unlink=True)
    apply_smooth_angle(new_mesh, 38.0)
    add_edge_split_sharp(target_obj)


# ---------------------------------------------------------------------------
# PBR Material Library (Blender 5.3 Principled BSDF + Cycles Bevel & AO)
# ---------------------------------------------------------------------------
def _set_inp(node, name, val):
    if name in node.inputs:
        node.inputs[name].default_value = val


def make_pbr(name, color, metallic=0.0, roughness=0.4, coat=0.0, coat_rough=0.1,
             noise_scale=0.0, bump_strength=0.0, rough_var=0.0,
             bevel_r=0.0005, ao_dist=0.016, ao_strength=0.35, emission=None, emission_strength=0.0):
    mat = bpy.data.materials.new(name)
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    nt.links.new(bsdf.outputs['BSDF'], out.inputs['Surface'])

    rgba = (color[0], color[1], color[2], 1.0)
    _set_inp(bsdf, 'Base Color', rgba)
    _set_inp(bsdf, 'Metallic', metallic)
    _set_inp(bsdf, 'Roughness', roughness)
    _set_inp(bsdf, 'Coat Weight', coat)
    _set_inp(bsdf, 'Coat Roughness', coat_rough)

    if ao_strength > 0.0 and emission_strength <= 0.0:
        ao = nt.nodes.new('ShaderNodeAmbientOcclusion')
        ao.samples = 8
        ao.inputs['Distance'].default_value = ao_dist
        mix = nt.nodes.new('ShaderNodeMix')
        mix.data_type = 'RGBA'
        mix.blend_type = 'MULTIPLY'
        mix.inputs['Factor'].default_value = ao_strength
        mix.inputs[6].default_value = rgba
        nt.links.new(ao.outputs['AO'], mix.inputs[7])
        nt.links.new(mix.outputs[2], bsdf.inputs['Base Color'])

    normal_src = None
    if bevel_r > 0.0 and emission_strength <= 0.0:
        bev = nt.nodes.new('ShaderNodeBevel')
        bev.samples = 4
        bev.inputs['Radius'].default_value = bevel_r
        normal_src = bev.outputs['Normal']

    if noise_scale > 0.0 and (bump_strength > 0.0 or rough_var > 0.0):
        tc = nt.nodes.new('ShaderNodeTexCoord')
        ns = nt.nodes.new('ShaderNodeTexNoise')
        ns.inputs['Scale'].default_value = noise_scale
        ns.inputs['Detail'].default_value = 6.0
        ns.inputs['Roughness'].default_value = 0.62
        nt.links.new(tc.outputs['Object'], ns.inputs['Vector'])
        if rough_var > 0.0:
            mr = nt.nodes.new('ShaderNodeMapRange')
            mr.inputs['From Min'].default_value = 0.28
            mr.inputs['From Max'].default_value = 0.72
            mr.inputs['To Min'].default_value = max(0.04, roughness - rough_var)
            mr.inputs['To Max'].default_value = min(0.96, roughness + rough_var)
            nt.links.new(ns.outputs['Fac'], mr.inputs['Value'])
            nt.links.new(mr.outputs['Result'], bsdf.inputs['Roughness'])
        if bump_strength > 0.0:
            bmp = nt.nodes.new('ShaderNodeBump')
            bmp.inputs['Strength'].default_value = bump_strength
            bmp.inputs['Distance'].default_value = 0.0005
            nt.links.new(ns.outputs['Fac'], bmp.inputs['Height'])
            if normal_src is not None:
                nt.links.new(normal_src, bmp.inputs['Normal'])
            normal_src = bmp.outputs['Normal']

    if normal_src is not None:
        nt.links.new(normal_src, bsdf.inputs['Normal'])
    if emission is not None and emission_strength > 0.0:
        _set_inp(bsdf, 'Emission Color', (emission[0], emission[1], emission[2], 1.0))
        _set_inp(bsdf, 'Emission Strength', emission_strength)
    return mat


def _make_carbon_fiber(name="CarbonFiber_2x2", tint_a=(0.005, 0.006, 0.008), tint_b=(0.032, 0.036, 0.044)):
    mat = bpy.data.materials.new(name)
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    nt.links.new(bsdf.outputs['BSDF'], out.inputs['Surface'])
    tc = nt.nodes.new('ShaderNodeTexCoord')
    w1 = nt.nodes.new('ShaderNodeTexWave')
    w1.wave_type = 'BANDS'; w1.bands_direction = 'X'; w1.wave_profile = 'SIN'
    w1.inputs['Scale'].default_value = 920.0
    nt.links.new(tc.outputs['Object'], w1.inputs['Vector'])
    w2 = nt.nodes.new('ShaderNodeTexWave')
    w2.wave_type = 'BANDS'; w2.bands_direction = 'Y'; w2.wave_profile = 'SIN'
    w2.inputs['Scale'].default_value = 920.0
    nt.links.new(tc.outputs['Object'], w2.inputs['Vector'])
    chk = nt.nodes.new('ShaderNodeTexChecker')
    chk.inputs['Scale'].default_value = 420.0
    nt.links.new(tc.outputs['Object'], chk.inputs['Vector'])
    mw = nt.nodes.new('ShaderNodeMix'); mw.data_type = 'FLOAT'
    nt.links.new(chk.outputs['Fac'], mw.inputs['Factor'])
    nt.links.new(w1.outputs['Fac'], mw.inputs[2])
    nt.links.new(w2.outputs['Fac'], mw.inputs[3])
    mc = nt.nodes.new('ShaderNodeMix'); mc.data_type = 'RGBA'
    mc.inputs[6].default_value = (*tint_a, 1.0)
    mc.inputs[7].default_value = (*tint_b, 1.0)
    nt.links.new(mw.outputs[0], mc.inputs['Factor'])
    ao = nt.nodes.new('ShaderNodeAmbientOcclusion'); ao.samples = 8; ao.inputs['Distance'].default_value = 0.016
    mao = nt.nodes.new('ShaderNodeMix'); mao.data_type = 'RGBA'; mao.blend_type = 'MULTIPLY'; mao.inputs['Factor'].default_value = 0.45
    nt.links.new(mc.outputs[2], mao.inputs[6]); nt.links.new(ao.outputs['AO'], mao.inputs[7])
    nt.links.new(mao.outputs[2], bsdf.inputs['Base Color'])
    mr = nt.nodes.new('ShaderNodeMapRange'); mr.inputs['To Min'].default_value = 0.28; mr.inputs['To Max'].default_value = 0.44
    nt.links.new(mw.outputs[0], mr.inputs['Value']); nt.links.new(mr.outputs['Result'], bsdf.inputs['Roughness'])
    _set_inp(bsdf, 'Metallic', 0.10); _set_inp(bsdf, 'Coat Weight', 0.28); _set_inp(bsdf, 'Coat Roughness', 0.16)
    bev = nt.nodes.new('ShaderNodeBevel'); bev.samples = 4; bev.inputs['Radius'].default_value = 0.0005
    bmp = nt.nodes.new('ShaderNodeBump'); bmp.inputs['Strength'].default_value = 0.055; bmp.inputs['Distance'].default_value = 0.00025
    nt.links.new(mw.outputs[0], bmp.inputs['Height']); nt.links.new(bev.outputs['Normal'], bmp.inputs['Normal'])
    nt.links.new(bmp.outputs['Normal'], bsdf.inputs['Normal'])
    return mat


def _make_acrylic():
    mat = bpy.data.materials.new("OpticalAcrylic_PMMA")
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    _set_inp(bsdf, 'Base Color', (0.95, 0.99, 1.0, 1.0))
    _set_inp(bsdf, 'Roughness', 0.018); _set_inp(bsdf, 'IOR', 1.49)
    _set_inp(bsdf, 'Transmission Weight', 0.96); _set_inp(bsdf, 'Alpha', 0.22)
    _set_inp(bsdf, 'Coat Weight', 0.55); _set_inp(bsdf, 'Coat Roughness', 0.012)
    transp = nt.nodes.new('ShaderNodeBsdfTransparent')
    transp.inputs['Color'].default_value = (0.95, 0.99, 1.0, 1.0)
    lp = nt.nodes.new('ShaderNodeLightPath')
    mm = nt.nodes.new('ShaderNodeMath'); mm.operation = 'MAXIMUM'
    nt.links.new(lp.outputs['Is Shadow Ray'], mm.inputs[0])
    nt.links.new(lp.outputs['Is Diffuse Ray'], mm.inputs[1])
    ms = nt.nodes.new('ShaderNodeMixShader')
    nt.links.new(mm.outputs['Value'], ms.inputs['Fac'])
    nt.links.new(bsdf.outputs['BSDF'], ms.inputs[1])
    nt.links.new(transp.outputs['BSDF'], ms.inputs[2])
    nt.links.new(ms.outputs['Shader'], out.inputs['Surface'])
    return mat


def _make_hazard(name="HazardStripe_Crimson", stripe_rgb=(0.56, 0.045, 0.055)):
    mat = bpy.data.materials.new(name)
    nt = mat.node_tree; nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    nt.links.new(bsdf.outputs['BSDF'], out.inputs['Surface'])
    tc = nt.nodes.new('ShaderNodeTexCoord')
    wv = nt.nodes.new('ShaderNodeTexWave')
    wv.wave_type = 'BANDS'; wv.bands_direction = 'DIAGONAL'; wv.wave_profile = 'SAW'
    wv.inputs['Scale'].default_value = 95.0
    nt.links.new(tc.outputs['Object'], wv.inputs['Vector'])
    cr = nt.nodes.new('ShaderNodeValToRGB'); cr.color_ramp.interpolation = 'CONSTANT'
    cr.color_ramp.elements[0].position = 0.0; cr.color_ramp.elements[0].color = (0.025, 0.028, 0.032, 1.0)
    cr.color_ramp.elements[1].position = 0.52; cr.color_ramp.elements[1].color = (*stripe_rgb, 1.0)
    nt.links.new(wv.outputs['Fac'], cr.inputs['Fac'])
    nt.links.new(cr.outputs['Color'], bsdf.inputs['Base Color'])
    _set_inp(bsdf, 'Roughness', 0.44); _set_inp(bsdf, 'Coat Weight', 0.15)
    return mat


def create_materials():
    return {
        "foam_red": make_pbr("SyntacticFoam_Crimson", (0.30, 0.009, 0.015),
                             roughness=0.35, coat=0.32, coat_rough=0.14,
                             noise_scale=760.0, bump_strength=0.042, rough_var=0.055,
                             bevel_r=0.0007, ao_dist=0.024, ao_strength=0.56),
        "foam_stealth": make_pbr("SyntacticFoam_StealthGraphite", (0.032, 0.040, 0.036),
                                 roughness=0.38, coat=0.22, coat_rough=0.18,
                                 noise_scale=720.0, bump_strength=0.045, rough_var=0.055,
                                 bevel_r=0.0007, ao_dist=0.024, ao_strength=0.56),
        "foam_mantis": make_pbr("SyntacticFoam_MantisGreen", (0.012, 0.22, 0.048),
                                roughness=0.30, coat=0.40, coat_rough=0.11,
                                noise_scale=760.0, bump_strength=0.032, rough_var=0.045,
                                bevel_r=0.0006, ao_dist=0.020, ao_strength=0.50),
        "carbon": _make_carbon_fiber(),
        "alu_dark": make_pbr("AnodizedAlu_Gunmetal", (0.048, 0.056, 0.068),
                             metallic=0.92, roughness=0.29, coat=0.06,
                             noise_scale=560.0, bump_strength=0.022, rough_var=0.05,
                             bevel_r=0.00045, ao_dist=0.015, ao_strength=0.45),
        "alu_titanium": make_pbr("AnodizedAlu_Titanium", (0.11, 0.125, 0.135),
                                 metallic=0.93, roughness=0.26,
                                 noise_scale=640.0, bump_strength=0.018, rough_var=0.04,
                                 bevel_r=0.0004, ao_dist=0.015, ao_strength=0.40),
        "alu_silver": make_pbr("MachinedAlu_Silver", (0.48, 0.52, 0.56),
                               metallic=0.96, roughness=0.23,
                               noise_scale=740.0, bump_strength=0.018, rough_var=0.04,
                               bevel_r=0.0004, ao_dist=0.014, ao_strength=0.38),
        "alu_red": make_pbr("AnodizedAlu_Red", (0.46, 0.018, 0.024),
                            metallic=0.92, roughness=0.22,
                            bevel_r=0.00035, ao_dist=0.012, ao_strength=0.35),
        "alu_green": make_pbr("AnodizedAlu_Emerald", (0.018, 0.42, 0.12),
                              metallic=0.90, roughness=0.24,
                              bevel_r=0.00035, ao_dist=0.012, ao_strength=0.35),
        "steel": make_pbr("StainlessSteel_316", (0.68, 0.71, 0.74),
                          metallic=0.98, roughness=0.18,
                          bevel_r=0.00025, ao_dist=0.008, ao_strength=0.28),
        "rubber": make_pbr("Rubber_EPDM", (0.018, 0.020, 0.022),
                           roughness=0.72, noise_scale=900.0, bump_strength=0.05, rough_var=0.06,
                           bevel_r=0.0004, ao_dist=0.014, ao_strength=0.35),
        "oring": make_pbr("Viton_ORing", (0.78, 0.14, 0.02),
                          roughness=0.34, coat=0.28, bevel_r=0.0001, ao_dist=0.006, ao_strength=0.25),
        "acrylic": _make_acrylic(),
        "lens": make_pbr("OpticalLens_AR", (0.03, 0.18, 0.15),
                         metallic=0.28, roughness=0.03, coat=1.0, coat_rough=0.01, bevel_r=0.0, ao_strength=0.0),
        "pcb": make_pbr("PCB_DarkEmerald", (0.012, 0.11, 0.058),
                        metallic=0.08, roughness=0.36, coat=0.35, coat_rough=0.12, bevel_r=0.0002, ao_dist=0.010),
        "gold": make_pbr("Gold_Contact", (0.85, 0.60, 0.16), metallic=0.98, roughness=0.18, bevel_r=0.0001, ao_strength=0.2),
        "copper": make_pbr("Copper_Heatsink", (0.80, 0.36, 0.20), metallic=0.96, roughness=0.22, bevel_r=0.0002, ao_strength=0.25),
        "battery": make_pbr("LiPo_Wrap", (0.28, 0.028, 0.036), roughness=0.30, coat=0.40, coat_rough=0.10, bevel_r=0.0004),
        "xt90": make_pbr("Nylon_Yellow", (0.82, 0.56, 0.02), roughness=0.38, bevel_r=0.0003),
        "lead": make_pbr("Ballast_Lead", (0.12, 0.13, 0.15), metallic=0.76, roughness=0.52,
                         noise_scale=380.0, bump_strength=0.06, rough_var=0.08, bevel_r=0.0005, ao_strength=0.42),
        "hazard": _make_hazard("HazardStripe_Crimson", (0.56, 0.045, 0.055)),
        "hazard_yellow": _make_hazard("HazardStripe_Yellow", (0.76, 0.50, 0.02)),
        "led_red": make_pbr("LED_PortRed", (0.85, 0.02, 0.02), roughness=0.14,
                            emission=(1.0, 0.02, 0.02), emission_strength=2.6, bevel_r=0.0),
        "led_green": make_pbr("LED_StbdGreen", (0.02, 0.85, 0.26), roughness=0.14,
                              emission=(0.02, 1.0, 0.30), emission_strength=2.6, bevel_r=0.0),
        "led_white": make_pbr("LED_LumenWhite", (0.95, 0.98, 1.0), roughness=0.08,
                              emission=(0.94, 0.98, 1.0), emission_strength=11.0, bevel_r=0.0),
        "led_amber": make_pbr("LED_Amber", (1.0, 0.42, 0.01), roughness=0.14,
                              emission=(1.0, 0.45, 0.02), emission_strength=8.0, bevel_r=0.0),
        # Official Degz Mitras STEP materials ('Toz Boya (Mavi)' prop, black shroud, dark grey cones)
        "mitras_poly": make_pbr("Mitras_Poly_Black", (0.018, 0.021, 0.026),
                                metallic=0.04, roughness=0.29, coat=0.34, coat_rough=0.12,
                                noise_scale=950.0, bump_strength=0.015, rough_var=0.028, bevel_r=0.0, ao_strength=0.42),
        "mitras_cone": make_pbr("Mitras_Cone_DarkGrey", (0.052, 0.056, 0.064),
                                metallic=0.18, roughness=0.30, coat=0.22, coat_rough=0.14, bevel_r=0.0, ao_strength=0.38),
        "mitras_motor": make_pbr("Mitras_M1_Black", (0.012, 0.014, 0.018),
                                 metallic=0.82, roughness=0.28, bevel_r=0.0, ao_strength=0.35),
        "mitras_prop": make_pbr("Mitras_Prop_Blue", (0.026, 0.048, 0.310),
                                metallic=0.02, roughness=0.22, coat=0.46, coat_rough=0.08, bevel_r=0.0, ao_strength=0.36),
        # Official Degz UTRAS STEP materials (PA-11 dark grey nylon, red anodized alu arm, matte red prop)
        "utras_nylon": make_pbr("Utras_PA11_Charcoal", (0.036, 0.039, 0.044),
                                metallic=0.02, roughness=0.42, coat=0.14, coat_rough=0.24,
                                noise_scale=1100.0, bump_strength=0.028, rough_var=0.045, bevel_r=0.0, ao_strength=0.45),
        "utras_alu_red": make_pbr("Utras_AluArm_Red", (0.52, 0.035, 0.038),
                                  metallic=0.88, roughness=0.28, bevel_r=0.0, ao_strength=0.38),
        "utras_motor": make_pbr("Utras_M5_Gunmetal", (0.048, 0.052, 0.058),
                                metallic=0.90, roughness=0.26, bevel_r=0.0, ao_strength=0.38),
        "utras_prop": make_pbr("Utras_Prop_Red", (0.48, 0.032, 0.018),
                               metallic=0.0, roughness=0.30, coat=0.28, coat_rough=0.14, bevel_r=0.0, ao_strength=0.38),
    }


# ---------------------------------------------------------------------------
# Thruster STEP Cache Loaders (Mitras & UTRAS) + Custom CNC M100 Micro
# ---------------------------------------------------------------------------
MITRAS_PAD_Y = 0.044746
MITRAS_PAD_ZC = 0.006115
UTRAS_PAD_Y = 0.062700


def _import_stl_bmesh(stl_path, transform_fn):
    bpy.ops.wm.stl_import(filepath=stl_path, global_scale=1.0, forward_axis='Y', up_axis='Z')
    tmp = bpy.context.active_object
    raw = tmp.data
    bpy.data.objects.remove(tmp, do_unlink=True)
    bm = bmesh.new()
    bm.from_mesh(raw)
    bpy.data.meshes.remove(raw, do_unlink=True)
    for v in bm.verts:
        v.co = g2b(transform_fn(v.co.x * 0.001, v.co.y * 0.001, v.co.z * 0.001))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=2e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = True
    thresh = math.radians(40.0)
    sharp = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > thresh]
    if sharp:
        bmesh.ops.split_edges(bm, edges=sharp)
    return bm


def _make_mirrored_prop(mesh_cw, name_ccw, mat):
    bm = bmesh.new()
    bm.from_mesh(mesh_cw)
    for v in bm.verts:
        v.co.x = -v.co.x
    bmesh.ops.reverse_faces(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = True
    m = bpy.data.meshes.new(name_ccw)
    bm.to_mesh(m)
    bm.free()
    m.update()
    m.materials.append(mat)
    return m


def load_mitras_cache(parts_dir, mats):
    """Normalized Degz Mitras (0.083x0.086x0.0965 m): -Z nose fwd, +Y flat pad at +0.04475 m."""
    man = json.load(open(os.path.join(parts_dir, "manifest.json"), encoding="utf-8"))
    cx, cy = 0.002214, -0.045753
    static, prop_cw, prop_ccw = [], None, None
    pad_zc = MITRAS_PAD_ZC
    for p in man["parts"]:
        nm = p["name"]
        if "Rulman" in nm or nm == "Mil.STEP":
            continue
        bm = _import_stl_bmesh(os.path.join(parts_dir, p["file"]), lambda x, y, z: (x - cx, y - cy, z))
        cname = "Mitras_" + os.path.splitext(p["file"])[0]
        mesh = bpy.data.meshes.new(cname)
        bm.to_mesh(mesh); bm.free(); mesh.update()
        nml = nm.lower()
        if "pervane" in nml:
            mesh.materials.append(mats["mitras_prop"])
            prop_cw = mesh
            prop_ccw = _make_mirrored_prop(mesh, cname + "_CCW", mats["mitras_prop"])
        else:
            if "krom" in nml:
                mesh.materials.append(mats["steel"])
            elif "mitras" in nml and ("govde" in nml or "gövde" in nml):
                mesh.materials.append(mats["mitras_poly"])
                zs = [-v.co.y for v in mesh.vertices if v.co.z >= MITRAS_PAD_Y - 0.0004]
                if zs:
                    pad_zc = 0.5 * (min(zs) + max(zs))
            elif "burun" in nml:
                mesh.materials.append(mats["mitras_cone"])
            else:
                mesh.materials.append(mats["mitras_motor"])
            static.append((cname, mesh))
    return {"static": static, "prop_cw": prop_cw, "prop_ccw": prop_ccw, "pad_y": MITRAS_PAD_Y, "pad_zc": pad_zc}


def load_utras_cache(parts_dir, mats):
    """
    Normalized Degz UTRAS (0.1352x0.1273x0.144 m):
      Raw STEP has buyuk_on_burun on +Z, buyuk_arka_burun on -Z, pad on +Y (+62.7 mm), mid Z = -26 mm.
      Rotate 180 deg around +Y -> (-x, +y, -(z + 0.026)) so -Z is nose fwd, +Y is flat pad up!
    """
    man = json.load(open(os.path.join(parts_dir, "manifest.json"), encoding="utf-8"))
    cz = -0.026
    static, prop_cw, prop_ccw = [], None, None
    pad_zc, pad_w, pad_l = 0.0095, 0.042, 0.062
    for p in man["parts"]:
        nm = p["name"]
        bm = _import_stl_bmesh(os.path.join(parts_dir, p["file"]), lambda x, y, z: (-x, y, -(z - cz)))
        cname = "Utras_" + os.path.splitext(p["file"])[0]
        mesh = bpy.data.meshes.new(cname)
        bm.to_mesh(mesh); bm.free(); mesh.update()
        nml = nm.lower()
        if "pervane" in nml:
            mesh.materials.append(mats["utras_prop"])
            prop_cw = mesh
            prop_ccw = _make_mirrored_prop(mesh, cname + "_CCW", mats["utras_prop"])
        else:
            if "al" in nml and "parca" in nml:
                mesh.materials.append(mats["utras_alu_red"])
            elif "solid" in nml:
                mesh.materials.append(mats["rubber"])
            elif "motor" in nml:
                mesh.materials.append(mats["utras_motor"])
            else:
                mesh.materials.append(mats["utras_nylon"])
                if "govde" in nml or "gövde" in nml:
                    xs = [v.co.x for v in mesh.vertices if v.co.z >= UTRAS_PAD_Y - 0.0005]
                    zs = [-v.co.y for v in mesh.vertices if v.co.z >= UTRAS_PAD_Y - 0.0005]
                    if xs and zs:
                        pad_w = max(xs) - min(xs)
                        pad_l = max(zs) - min(zs)
                        pad_zc = 0.5 * (min(zs) + max(zs))
                        print(f"[UTRAS] Pad at y=+{UTRAS_PAD_Y*1000:.2f} mm: W={pad_w*1000:.2f} mm, L={pad_l*1000:.2f} mm, Zc={pad_zc*1000:.2f} mm")
            static.append((cname, mesh))
    return {"static": static, "prop_cw": prop_cw, "prop_ccw": prop_ccw,
            "pad_y": UTRAS_PAD_Y, "pad_zc": pad_zc, "pad_w": pad_w, "pad_l": pad_l}


def build_m100_cache(mats, scale=1.0):
    """High-detail custom CNC M100 micro-thruster (Ø60 x L52 mm at scale=1.0): -Z nose fwd, +Y mount pad."""
    s = scale
    r_in, r_out, hl = 0.025 * s, 0.030 * s, 0.021 * s
    prof_shroud = [
        (r_in + 0.0018 * s, -hl), (r_in, -hl * 0.55), (r_in, hl * 0.65),
        (r_in + 0.0015 * s, hl), (r_out - 0.002 * s, hl), (r_out, hl * 0.50),
        (r_out, -hl * 0.55), (r_out + 0.0008 * s, -hl * 0.80), (r_out - 0.002 * s, -hl),
    ]
    # Lathe around local +Z in Blender, then rotate so axis is Blender -Y (Godot +Z)
    m_shroud = build_lathe_mesh("M100_Shroud", prof_shroud, segs=40, closed_profile=True)
    m_core = build_lathe_mesh("M100_Core", [
        (0.0, -0.026 * s), (0.006 * s, -0.023 * s), (0.0095 * s, -0.015 * s),
        (0.0102 * s, -0.010 * s), (0.0102 * s, 0.014 * s), (0.0075 * s, 0.021 * s),
        (0.0, 0.024 * s),
    ], segs=28, closed_profile=False)
    rot_fix = Vector((0.0, 0.0, 1.0)).rotation_difference(Vector((0.0, -1.0, 0.0))).to_matrix()
    for m in (m_shroud, m_core):
        for v in m.vertices:
            v.co = rot_fix @ v.co
        m.update()
    # Add 3 stator struts + flat top mounting boss to m_core
    bm_st = bmesh.new()
    for i in range(3):
        a = i * 2.0 * math.pi / 3.0 + math.pi * 0.5
        ret = bmesh.ops.create_cube(bm_st, size=1.0)
        for v in ret["verts"]:
            vx = v.co.x * 0.0026 * s
            vy = (v.co.y + 0.5) * (r_in - 0.007 * s) + 0.008 * s
            vz = v.co.z * 0.008 * s + 0.011 * s
            gx = vx * math.cos(a) - vy * math.sin(a)
            gy = vx * math.sin(a) + vy * math.cos(a)
            v.co = g2b((gx, gy, vz))
    # Flat mounting pad on +Y
    ret_p = bmesh.ops.create_cube(bm_st, size=1.0)
    for v in ret_p["verts"]:
        v.co = g2b((v.co.x * 0.018 * s, 0.030 * s + v.co.y * 0.004 * s, v.co.z * 0.026 * s))
    bmesh.ops.recalc_face_normals(bm_st, faces=bm_st.faces)
    m_struts = bpy.data.meshes.new("M100_Struts")
    bm_st.to_mesh(m_struts); bm_st.free(); apply_smooth_angle(m_struts, 35.0)

    # Sculpted twisted 3-blade propeller
    bm_p = bmesh.new()
    # Hub
    ret_h = bmesh.ops.create_cone(bm_p, cap_ends=True, cap_tris=False, segments=20,
                                  radius1=0.011 * s, radius2=0.011 * s, depth=0.012 * s)
    for v in ret_h["verts"]:
        v.co = g2b((v.co.x, v.co.y, v.co.z - 0.002 * s))
    slices = 7
    for bi in range(3):
        ba = bi * 2.0 * math.pi / 3.0
        cba, sba = math.cos(ba), math.sin(ba)
        prev = None
        for si in range(slices + 1):
            t = si / slices
            r = (0.010 + t * 0.0132) * s
            chord = 0.013 * s * max(0.32, math.sin((t * 0.82 + 0.14) * math.pi))
            th = (0.0020 - 0.0011 * t) * s
            pitch = math.radians(38.0 - 20.0 * t)
            cp, sp = math.cos(pitch), math.sin(pitch)
            ring_l = [
                (-chord * 0.5 * cp, r, -chord * 0.5 * sp - 0.002 * s),
                (-th * 0.5 * sp, r, th * 0.5 * cp - 0.002 * s),
                (chord * 0.5 * cp, r, chord * 0.5 * sp - 0.002 * s),
                (th * 0.5 * sp, r, -th * 0.5 * cp - 0.002 * s),
            ]
            ring_v = [bm_p.verts.new(g2b((x * cba - y * sba, x * sba + y * cba, z))) for (x, y, z) in ring_l]
            if prev is not None:
                for k in range(4):
                    kn = (k + 1) % 4
                    bm_p.faces.new((prev[k], ring_v[k], ring_v[kn], prev[kn]))
            prev = ring_v
        bm_p.faces.new(prev)
    bmesh.ops.recalc_face_normals(bm_p, faces=bm_p.faces)
    m_prop_cw = bpy.data.meshes.new("M100_Prop_CW")
    bm_p.to_mesh(m_prop_cw); bm_p.free(); apply_smooth_angle(m_prop_cw, 45.0)
    m_prop_cw.materials.append(mats["alu_red"])
    m_prop_ccw = _make_mirrored_prop(m_prop_cw, "M100_Prop_CCW", mats["alu_red"])

    m_shroud.materials.append(mats["mitras_poly"])
    m_core.materials.append(mats["alu_dark"])
    m_struts.materials.append(mats["alu_silver"])
    return {
        "static": [("M100_Shroud", m_shroud), ("M100_Core", m_core), ("M100_Struts", m_struts)],
        "prop_cw": m_prop_cw, "prop_ccw": m_prop_ccw, "pad_y": 0.032 * s, "pad_zc": 0.0,
    }


def spawn_thruster(tag, mount_empty, spin_dir, cache, col, phase_off=0.0):
    for pname, mesh in cache["static"]:
        obj = bpy.data.objects.new(f"{tag}_{pname}", mesh)
        link_obj(obj, col)
        obj.parent = mount_empty
    prop_piv = bpy.data.objects.new(f"{tag}_Propeller", None)
    prop_piv.empty_display_type = 'PLAIN_AXES'
    prop_piv.empty_display_size = 0.018
    link_obj(prop_piv, col)
    prop_piv.parent = mount_empty
    prop_piv.rotation_mode = 'XYZ'
    prop_piv.rotation_euler = (0.0, (0.35 if spin_dir > 0 else -0.55) + phase_off, 0.0)
    pm = cache["prop_cw"] if spin_dir >= 0 else cache["prop_ccw"]
    if pm is not None:
        po = bpy.data.objects.new(f"{tag}_PropMesh", pm)
        link_obj(po, col)
        po.parent = prop_piv
    return prop_piv


# ---------------------------------------------------------------------------
# Reusable Subsea Hardware (Camera Gimbal, Finned Lumen LED, Penetrator)
# ---------------------------------------------------------------------------
def build_camera_gimbal(name, pos_g, mats, col, parent, tilt_deg=-4.0, scale=1.0):
    s = scale
    piv = add_empty(name, pos_g, (tilt_deg, 0.0, 0.0), 0.018 * s, col, parent=parent, display_type='PLAIN_AXES')
    px, py, pz = pos_g
    for sx in (-0.023 * s, 0.023 * s):
        create_box(f"{name}_Arm_{sx:.3f}", (0.004 * s, 0.022 * s, 0.026 * s),
                   (px + sx, py, pz + 0.006 * s), mats["alu_silver"], col, bevel=0.0008 * s, parent=piv)
    create_box(f"{name}_Body", (0.036 * s, 0.034 * s, 0.026 * s),
               (px, py, pz + 0.002 * s), mats["alu_dark"], col, bevel=0.0025 * s, parent=piv)
    prof_lens = [
        (0.0, 0.0), (0.0155 * s, 0.0), (0.0155 * s, 0.010 * s), (0.0138 * s, 0.012 * s),
        (0.0138 * s, 0.019 * s), (0.0150 * s, 0.021 * s), (0.0142 * s, 0.023 * s),
        (0.0112 * s, 0.023 * s), (0.0112 * s, 0.018 * s), (0.0, 0.018 * s),
    ]
    create_lathe(f"{name}_Barrel", prof_lens, (px, py, pz - 0.010 * s), (0.0, 0.0, -1.0),
                 36, mats["alu_dark"], col, parent=piv, closed_profile=False)
    create_cyl(f"{name}_Ring", 0.0152 * s, 0.0025 * s, (px, py, pz - 0.030 * s), (0.0, 0.0, 1.0),
               mats["alu_red"], col, segs=32, bevel=0.0005 * s, parent=piv)
    create_cyl(f"{name}_Glass", 0.0112 * s, 0.004 * s, (px, py, pz - 0.029 * s), (0.0, 0.0, 1.0),
               mats["lens"], col, segs=32, bevel=0.001 * s, parent=piv)
    return piv


def build_lumen_pod(name, pos_g, rot_deg_g, mats, col, parent, scale=1.0):
    """Finned CNC Lumen LED spotlight with hollow silver bezel, parabolic reflector, glowing emitter & clear glass."""
    s = scale
    piv = add_empty(name, pos_g, rot_deg_g, 0.016 * s, col, parent=parent, display_type='PLAIN_AXES')
    prof = [(0.0, 0.0), (0.016 * s, 0.0), (0.018 * s, 0.004 * s)]
    zc = 0.004 * s
    for _ in range(6):
        prof.extend([(0.018 * s, zc), (0.018 * s, zc + 0.0022 * s), (0.0148 * s, zc + 0.0022 * s), (0.0148 * s, zc + 0.0048 * s)])
        zc += 0.0048 * s
    prof.extend([(0.0195 * s, zc), (0.0195 * s, zc + 0.009 * s), (0.018 * s, zc + 0.011 * s),
                 (0.014 * s, zc + 0.011 * s), (0.013 * s, zc + 0.007 * s), (0.0, zc + 0.007 * s)])
    barrel = create_lathe(f"{name}_Barrel", prof, (0.0, 0.0, 0.018 * s), (0.0, 0.0, -1.0),
                          32, mats["alu_dark"], col, parent=None, closed_profile=False)
    barrel.parent = piv
    bezel = create_lathe(f"{name}_Bezel", [
        (0.0138 * s, 0.0), (0.0200 * s, 0.0), (0.0200 * s, 0.0045 * s),
        (0.0184 * s, 0.0068 * s), (0.0148 * s, 0.0068 * s), (0.0138 * s, 0.0042 * s),
    ], (0.0, 0.0, -0.022 * s), (0.0, 0.0, -1.0), 32, mats["alu_silver"], col, parent=None, closed_profile=True)
    bezel.parent = piv
    refl = create_lathe(f"{name}_Reflector", [
        (0.0060 * s, 0.0), (0.0074 * s, 0.0), (0.0142 * s, 0.0052 * s), (0.0134 * s, 0.0058 * s),
    ], (0.0, 0.0, -0.0220 * s), (0.0, 0.0, -1.0), 28, mats["alu_silver"], col, parent=None, closed_profile=True)
    refl.parent = piv
    em = create_cyl(f"{name}_Emitter", 0.0068 * s, 0.0022 * s, (0.0, 0.0, -0.0226 * s), (0.0, 0.0, 1.0),
                    mats["led_white"], col, segs=22, bevel=0.0004 * s, parent=None)
    em.parent = piv
    gl = create_cyl(f"{name}_Glass", 0.0146 * s, 0.0016 * s, (0.0, 0.0, -0.0276 * s), (0.0, 0.0, 1.0),
                    mats["acrylic"], col, segs=28, bevel=0.0003 * s, parent=None)
    gl.parent = piv
    for bi in range(4):
        a = bi * math.pi * 0.5 + math.pi * 0.25
        bo = add_bolt(f"Bolt_{name}_Bez_{bi}",
                      (0.0168 * s * math.cos(a), 0.0168 * s * math.sin(a), -0.0287 * s),
                      (0.0, 0.0, -1.0), 0.0014 * s, mats["steel"], col, parent=None)
        bo.parent = piv
    return piv


def add_penetrator(name, pos_g, axis_g, mats, col, parent, blank=False, scale=1.0, silver=True):
    s = scale
    ax = Vector(axis_g).normalized()
    def pt(d): return (pos_g[0] + ax.x * d, pos_g[1] + ax.y * d, pos_g[2] + ax.z * d)
    if blank:
        create_cyl(f"{name}_Blank", 0.0064 * s, 0.006 * s, pt(0.003 * s), axis_g, mats["alu_dark"], col, segs=6, bevel=0.0008 * s, parent=parent)
        create_cyl(f"{name}_BlankCap", 0.0042 * s, 0.0025 * s, pt(0.0068 * s), axis_g, mats["alu_silver"], col, segs=16, bevel=0.0005 * s, parent=parent)
    else:
        create_cyl(f"{name}_Nut", 0.0066 * s, 0.008 * s, pt(0.004 * s), axis_g,
                   mats["alu_silver"] if silver else mats["alu_dark"], col, segs=6, bevel=0.0008 * s, parent=parent)
        create_lathe(f"{name}_Boot", [
            (0.0, 0.0), (0.0050 * s, 0.0), (0.0046 * s, 0.006 * s),
            (0.0034 * s, 0.015 * s), (0.0029 * s, 0.021 * s), (0.0, 0.021 * s),
        ], pt(0.008 * s), axis_g, 14, mats["rubber"], col, parent=parent, closed_profile=False)


# ---------------------------------------------------------------------------
# Studio Lighting, Cycles Config, Export & Render
# ---------------------------------------------------------------------------
def build_studio(floor_y_g, scale=1.0):
    studio = make_col("Studio")
    bm = bmesh.new()
    bmesh.ops.create_circle(bm, cap_ends=True, radius=4.8 * scale, segments=64)
    for v in bm.verts:
        v.co.z = floor_y_g
    mesh = bpy.data.meshes.new("StudioFloor")
    bm.to_mesh(mesh); bm.free()
    floor = bpy.data.objects.new("StudioFloor", mesh)
    set_mat(floor, make_pbr("Studio_FloorMat", (0.014, 0.018, 0.025),
                            roughness=0.34, coat=0.18, coat_rough=0.20, bevel_r=0.0, ao_strength=0.0))
    link_obj(floor, studio)

    world = bpy.data.worlds.new("StudioWorld")
    bpy.context.scene.world = world
    nt = world.node_tree; nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputWorld')
    bg = nt.nodes.new('ShaderNodeBackground')
    tc = nt.nodes.new('ShaderNodeTexCoord')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    cr = nt.nodes.new('ShaderNodeValToRGB')
    cr.color_ramp.elements[0].position = 0.0; cr.color_ramp.elements[0].color = (0.008, 0.013, 0.022, 1.0)
    cr.color_ramp.elements[1].position = 0.65; cr.color_ramp.elements[1].color = (0.028, 0.048, 0.072, 1.0)
    nt.links.new(tc.outputs['Generated'], sep.inputs['Vector'])
    nt.links.new(sep.outputs['Z'], cr.inputs['Fac'])
    nt.links.new(cr.outputs['Color'], bg.inputs['Color'])
    bg.inputs['Strength'].default_value = 0.44
    nt.links.new(bg.outputs['Background'], out.inputs['Surface'])

    s2 = scale * scale
    def add_area(name, pos_g, target_g, energy, color, sx, sy):
        ld = bpy.data.lights.new(name, 'AREA')
        ld.energy = energy * s2; ld.color = color
        ld.shape = 'RECTANGLE'; ld.size = sx * scale; ld.size_y = sy * scale
        if hasattr(ld, 'spread'):
            ld.spread = math.radians(82.0)
        lo = bpy.data.objects.new(name, ld)
        lo.location = g2b(tuple(c * scale for c in pos_g))
        lo.rotation_mode = 'QUATERNION'
        lo.rotation_quaternion = (g2b(target_g) - lo.location).to_track_quat('-Z', 'Y')
        link_obj(lo, studio)

    add_area("KeyLight", (0.88, 0.90, -0.88), (0.0, 0.01, 0.0), 12.2, (1.0, 0.96, 0.91), 0.95, 0.65)
    add_area("FillLight", (-0.98, 0.46, -0.70), (0.0, 0.0, 0.0), 5.0, (0.82, 0.93, 1.0), 1.15, 0.72)
    add_area("RimLight_Cyan", (-0.75, 0.74, 0.96), (0.0, 0.02, 0.0), 14.0, (0.45, 0.84, 1.0), 1.0, 0.34)
    add_area("RimLight_WarmRear", (0.82, 0.52, 0.90), (0.0, 0.0, 0.0), 6.6, (1.0, 0.92, 0.82), 0.78, 0.48)
    add_area("TopStrip", (0.0, 1.22, -0.04), (0.0, 0.06, 0.0), 7.6, (0.95, 0.98, 1.0), 0.28, 1.35)
    return studio


def configure_cycles(scene, samples=48):
    scene.render.engine = 'CYCLES'
    prefs = bpy.context.preferences.addons['cycles'].preferences
    for backend in ('OPTIX', 'CUDA'):
        try:
            prefs.compute_device_type = backend
            prefs.get_devices()
            gpus = [d for d in prefs.devices if d.type == backend]
            if gpus:
                for d in prefs.devices:
                    d.use = (d.type == backend)
                scene.cycles.device = 'GPU'
                print(f"[INFO] Cycles backend: {backend} ({gpus[0].name})")
                break
        except Exception:
            pass
    scene.cycles.samples = samples
    scene.cycles.use_adaptive_sampling = True
    scene.cycles.adaptive_threshold = 0.022
    scene.cycles.use_denoising = True
    try:
        scene.cycles.denoiser = 'OPENIMAGEDENOISE'
        scene.cycles.denoising_input_passes = 'RGB_ALBEDO_NORMAL'
    except Exception:
        pass
    scene.cycles.max_bounces = 8
    scene.cycles.diffuse_bounces = 3
    scene.cycles.glossy_bounces = 4
    scene.cycles.transmission_bounces = 6
    scene.cycles.transparent_max_bounces = 6
    scene.render.image_settings.file_format = 'PNG'
    scene.render.image_settings.color_mode = 'RGB'
    try:
        scene.view_settings.view_transform = 'AgX'
        for look in ('AgX - Medium High Contrast', 'AgX - Punchy', 'None'):
            try:
                scene.view_settings.look = look
                break
            except Exception:
                continue
    except Exception:
        pass
    scene.view_settings.exposure = -0.15


def render_views(scene, studio_col, out_dir, views):
    os.makedirs(out_dir, exist_ok=True)
    cd = bpy.data.cameras.new("PreviewCam")
    co = bpy.data.objects.new("PreviewCam", cd)
    link_obj(co, studio_col)
    scene.camera = co
    for fname, pos_g, tgt_g, lens_mm, rx, ry in views:
        cd.lens = lens_mm
        co.location = g2b(pos_g)
        co.rotation_mode = 'QUATERNION'
        co.rotation_quaternion = (g2b(tgt_g) - co.location).to_track_quat('-Z', 'Y')
        scene.render.resolution_x = rx
        scene.render.resolution_y = ry
        scene.render.filepath = os.path.join(out_dir, fname)
        print(f"[RENDER] {fname} ({rx}x{ry})...")
        bpy.ops.render.render(write_still=True)


def export_glb(
    rov_col,
    out_glb,
    export_animations=False,
    export_animation_mode='NLA_TRACKS',
    export_nla_strips=True,
    export_apply=True,
    export_morph=True,
    export_morph_normal=True,
    export_morph_animation=True,
    export_optimize_animation_size=False,
    export_optimize_animation_keep_anim_object=True,
    export_force_sampling=True,
    export_merge_animation='NLA_TRACK',
):
    """Export a single collection to a Godot-ready Y-up GLB with strict NLA isolation.

    Uses a temporary scene linking only `rov_col` so NLA tracks and Shape Key animations from
    sibling collections in a multi-asset build can never leak into this GLB.
    Automatically disables `export_apply` if any mesh in `rov_col` carries Shape Keys.
    """
    os.makedirs(os.path.dirname(out_glb), exist_ok=True)
    has_sk = collection_has_shape_keys(rov_col)
    effective_apply = export_apply
    if effective_apply and has_sk:
        print(f"[EXPORT] Shape keys detected in {rov_col.name}; forcing export_apply=False to preserve morph targets.")
        effective_apply = False

    orig_scene = bpy.context.scene
    prev_win_scene = bpy.context.window.scene if getattr(bpy.context, "window", None) else None
    tmp_scene = bpy.data.scenes.new(f"_export_iso_{rov_col.name}")
    tmp_scene.render.fps = orig_scene.render.fps
    tmp_scene.render.fps_base = orig_scene.render.fps_base
    tmp_scene.collection.children.link(rov_col)
    saved_sk_states = []
    saved_transforms = []
    try:
        if prev_win_scene is not None:
            bpy.context.window.scene = tmp_scene
        bpy.ops.object.select_all(action='DESELECT')
        for o in _iter_col_objs(rov_col):
            o.select_set(True)
            saved_transforms.append((
                o,
                o.location.copy(),
                o.rotation_mode,
                o.rotation_euler.copy(),
                o.rotation_quaternion.copy(),
                o.scale.copy(),
            ))
            # Blender 5.3 depsgraph quirk: if ALL NLA tracks on a Shape Key datablock are muted,
            # glTF NLA export samples stale weights unless one track is awakened & tagged first.
            if o.type == 'MESH' and o.data and getattr(o.data, "shape_keys", None):
                sk = o.data.shape_keys
                if sk.animation_data and sk.animation_data.nla_tracks:
                    states = [(tr, tr.mute, tr.is_solo) for tr in sk.animation_data.nla_tracks]
                    saved_sk_states.append((o, sk, states))
                    for idx, tr in enumerate(sk.animation_data.nla_tracks):
                        tr.mute = (idx != 0)
                        tr.is_solo = (idx == 0)
                    sk.update_tag()
                    o.update_tag()
        if saved_sk_states:
            tmp_scene.frame_set(0)
            bpy.context.view_layer.update()
            for o, sk, _states in saved_sk_states:
                for tr in sk.animation_data.nla_tracks:
                    tr.is_solo = False
                sk.update_tag()
                o.update_tag()
        bpy.ops.export_scene.gltf(
            filepath=out_glb,
            export_format='GLB',
            use_selection=True,
            export_yup=True,
            export_apply=effective_apply,
            export_normals=True,
            export_materials='EXPORT',
            export_animations=export_animations,
            export_animation_mode=export_animation_mode,
            export_nla_strips=export_nla_strips,
            export_merge_animation=export_merge_animation,
            export_optimize_animation_size=export_optimize_animation_size,
            export_optimize_animation_keep_anim_object=export_optimize_animation_keep_anim_object,
            export_force_sampling=export_force_sampling,
            export_morph=export_morph,
            export_morph_normal=export_morph_normal,
            export_morph_animation=export_morph_animation,
        )
    finally:
        for o, sk, states in saved_sk_states:
            for tr, m_flag, s_flag in states:
                tr.mute = m_flag
                tr.is_solo = s_flag
            for kb in sk.key_blocks:
                if kb.name != "Basis":
                    kb.value = 0.0
            sk.update_tag()
            o.update_tag()
        for o, loc, rmode, reul, rquat, sca in saved_transforms:
            o.location = loc
            o.rotation_mode = rmode
            o.rotation_euler = reul
            o.rotation_quaternion = rquat
            o.scale = sca
        if prev_win_scene is not None:
            bpy.context.window.scene = prev_win_scene
        bpy.data.scenes.remove(tmp_scene)
        bpy.context.view_layer.update()
    print(f"[EXPORT] {out_glb} ({os.path.getsize(out_glb) / 1024:.1f} KB)")


def count_stats(rov_col):
    objs, tris = 0, 0
    deps = bpy.context.evaluated_depsgraph_get()
    def walk(c):
        nonlocal objs, tris
        for o in c.objects:
            if o.type == 'MESH':
                objs += 1
                eo = o.evaluated_get(deps)
                m = eo.to_mesh(); m.calc_loop_triangles(); tris += len(m.loop_triangles); eo.to_mesh_clear()
        for ch in c.children:
            walk(ch)
    walk(rov_col)
    return objs, tris
