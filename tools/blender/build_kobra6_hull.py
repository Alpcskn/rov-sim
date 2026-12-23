#!/usr/bin/env python3
"""
ROVLab / rov-sim — Parametric KOBRA-6 / ANAKONDA-8 Tactical ROV Hull Generator
Blender 5.3+ (headless bpy) -> .blend, Godot-ready .glb, and Cycles studio renders.

Coordinate Convention:
  Internally all design math uses Godot 3D meters:
    -Z = Forward (Bow / Burun)     +Z = Aft (Stern / Kic)
    +Y = Up (Ust)                  -Y = Down (Alt)
    +X = Starboard (Sancak / Sag)  -X = Port (Iskele / Sol)
  Helper g2b() maps (x, y, z)_godot -> (x, -z, y)_blender, which matches
  Blender's glTF 2.0 exporter with export_yup=True (proper +1 det rotation).

Motors are intentionally NOT mounted yet; clean CNC Mitras thruster mount
brackets and oriented Empty anchor nodes (Mount_M1..M6/M8) are prepared for
the user's Degz Mitras STEP file.
"""

import argparse
import json
import math
import os
import sys
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler


# ---------------------------------------------------------------------------
# Coordinate & Scene Helpers
# ---------------------------------------------------------------------------
def g2b(pt):
    """Godot (X right, Y up, -Z fwd) -> Blender (X right, +Y fwd, Z up)."""
    return Vector((pt[0], -pt[2], pt[1]))


def grot_to_bmat(rot_deg_g):
    """Convert Godot XYZ Euler (degrees) to Blender 3x3 rotation matrix."""
    # P maps Godot -> Blender: x_b = x_g, y_b = -z_g, z_b = y_g
    p = Matrix(((1.0, 0.0, 0.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)))
    r_g = Euler(tuple(math.radians(a) for a in rot_deg_g), 'YXZ').to_matrix()
    return p @ r_g @ p.transposed()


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
    """Parent obj to parent while preserving its exact world transform without stalling on view_layer.update()."""
    if parent is None:
        obj.parent = None
        return
    mw_obj = _world_matrix(obj)
    mw_par = _world_matrix(parent)
    obj.parent = parent
    obj.matrix_parent_inverse = mw_par.inverted()
    # Keep local basis as original world transform so mw_par @ inv(mw_par) @ mw_obj == mw_obj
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
    """Blender 4.1-5.3 sharp-edge auto-smooth via bmesh + EdgeSplit-free attributes."""
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.edges.ensure_lookup_table()
    bm.faces.ensure_lookup_table()
    thresh = math.radians(angle_deg)
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        if len(e.link_faces) == 2:
            ang = e.calc_face_angle(0.0)
            e.smooth = (ang <= thresh)
        else:
            e.smooth = False
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()


def add_edge_split_sharp(obj):
    mod = obj.modifiers.new("EdgeSplitSharp", 'EDGE_SPLIT')
    mod.use_edge_angle = False
    mod.use_edge_sharp = True


# ---------------------------------------------------------------------------
# Procedural Geometry Builders (all coordinates in Godot space!)
# ---------------------------------------------------------------------------
def round_poly_2d(pts, radii, segs=6):
    """Round corners of a closed 2D polygon [(u, v), ...]."""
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
        bis = (v1 + v2)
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
            t = s / segs
            ang = ang_a + diff * t
            out.append((center.x + r * math.cos(ang), center.y + r * math.sin(ang)))
    return out


def circle_2d(cu, cv, r, segs=36):
    return [(cu + r * math.cos(2.0 * math.pi * i / segs),
             cv + r * math.sin(2.0 * math.pi * i / segs)) for i in range(segs)]


def stadium_2d(cu, cv, length, width, angle_deg=0.0, segs=12):
    """Rounded slot centered at (cu, cv)."""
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
    """
    Create a CNC-milled 2D beveled plate with arbitrary rounded-corner holes.
    plane (in Godot coords):
      'YZ' -> (u=z, v=y), extruded along X centered at x=offset
      'XY' -> (u=x, v=y), extruded along Z centered at z=offset
      'XZ' -> (u=x, v=z), extruded along Y centered at y=offset
    """
    curve_data = bpy.data.curves.new(name + "_curve", 'CURVE')
    curve_data.dimensions = '2D'
    curve_data.fill_mode = 'BOTH'
    eff_ext = max(0.0002, thickness * 0.5 - bevel_depth)
    curve_data.extrude = eff_ext
    curve_data.bevel_depth = bevel_depth
    curve_data.bevel_resolution = bevel_res
    curve_data.resolution_u = 1

    def add_loop(pts):
        sp = curve_data.splines.new('POLY')
        sp.points.add(len(pts) - 1)
        for idx, (u, v) in enumerate(pts):
            sp.points[idx].co = (u, v, 0.0, 1.0)
        sp.use_cyclic_u = True

    add_loop(outer_pts)
    for h in holes:
        add_loop(h)

    tmp_obj = bpy.data.objects.new(name + "_tmp", curve_data)
    bpy.context.scene.collection.objects.link(tmp_obj)
    deps = bpy.context.evaluated_depsgraph_get()
    eval_obj = tmp_obj.evaluated_get(deps)
    mesh = bpy.data.meshes.new_from_object(eval_obj)
    mesh.name = name
    bpy.data.objects.remove(tmp_obj, do_unlink=True)
    bpy.data.curves.remove(curve_data, do_unlink=True)

    # Transform vertices from local (u, v, w) directly into Blender space via Godot coords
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


def create_loft_solid(name, rings_godot, mat, col, parent=None, cap_bottom=True, cap_top=True, angle_deg=34.0):
    """Watertight quad loft between rings of equal vertex count (Godot coords)."""
    bm = bmesh.new()
    v_rings = []
    for ring in rings_godot:
        v_rings.append([bm.verts.new(g2b(p)) for p in ring])
    nr = len(v_rings)
    nv = len(v_rings[0])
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
    """Revolve [(r, z_axis), ...] around local +Z axis in Blender space."""
    bm = bmesh.new()
    n = len(profile_rz)
    rings = []
    for (r, z) in profile_rz:
        if r <= 1e-6:
            rings.append([bm.verts.new((0.0, 0.0, z))])
        else:
            ring = []
            for s in range(segs):
                a = 2.0 * math.pi * s / segs
                ring.append(bm.verts.new((r * math.cos(a), r * math.sin(a), z)))
            rings.append(ring)
    count = n if closed_profile else n - 1
    for i in range(count):
        r0 = rings[i]
        r1 = rings[(i + 1) % n]
        if len(r0) == 1 and len(r1) == 1:
            continue
        elif len(r0) == 1:
            v0 = r0[0]
            for s in range(segs):
                bm.faces.new((v0, r1[s], r1[(s + 1) % segs]))
        elif len(r1) == 1:
            v1 = r1[0]
            for s in range(segs):
                bm.faces.new((r0[s], v1, r0[(s + 1) % segs]))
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
    quat = Vector((0.0, 0.0, 1.0)).rotation_difference(ax_b)
    obj.rotation_mode = 'QUATERNION'
    obj.rotation_quaternion = quat
    set_mat(obj, mat)
    link_obj(obj, col)
    add_edge_split_sharp(obj)
    if parent is not None:
        set_parent_keep(obj, parent)
    return obj


def create_box(name, size_g, pos_g, mat, col, rot_deg_g=(0.0, 0.0, 0.0), bevel=0.0012, segs=2, parent=None):
    sx, sy, sz = size_g
    # In local Blender coords, X=sx, Y=sz, Z=sy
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
        prof = [
            (0.0, -hl), (r - b, -hl), (r, -hl + b),
            (r, hl - b), (r - b, hl), (0.0, hl),
        ]
    else:
        prof = [(0.0, -hl), (r, -hl), (r, hl), (0.0, hl)]
    return create_lathe(name, prof, pos_g, axis_g, segs, mat, col, parent=parent, closed_profile=False)


def create_cable(name, pts_godot, radius, mat, col, parent=None, bevel_res=5, res_u=14):
    """Smooth Bezier (AUTO handle) cable or tubular guard bar."""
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


# Cached Socket-Head Cap Screw & Washer builder
_BOLT_CACHE = {}


def _get_bolt_mesh(r_head, h_head):
    key = (round(r_head, 5), round(h_head, 5))
    if key in _BOLT_CACHE:
        return _BOLT_CACHE[key]
    b = r_head * 0.16
    r_sock = r_head * 0.52
    d_sock = h_head * 0.58
    prof = [
        (0.0, 0.0),
        (r_head, 0.0),
        (r_head, h_head - b),
        (r_head - b, h_head),
        (r_sock, h_head),
        (r_sock, h_head - d_sock),
        (0.0, h_head - d_sock),
    ]
    mesh = build_lathe_mesh(f"BoltMesh_{key[0]}_{key[1]}", prof, segs=16, closed_profile=False, angle_deg=30.0)
    _BOLT_CACHE[key] = mesh
    return mesh


def _get_washer_mesh(r_in, r_out, h, mat_tag=""):
    key = ("W", round(r_in, 5), round(r_out, 5), round(h, 5), mat_tag)
    if key in _BOLT_CACHE:
        return _BOLT_CACHE[key]
    b = h * 0.25
    prof = [
        (r_in, 0.0), (r_out, 0.0), (r_out, h - b),
        (r_out - b, h), (r_in, h),
    ]
    mesh = build_lathe_mesh(f"WasherMesh_{key[1]}_{key[2]}_{mat_tag}", prof, segs=18, closed_profile=True, angle_deg=32.0)
    _BOLT_CACHE[key] = mesh
    return mesh


def add_bolt(name, pos_g, normal_g, size_m=0.004, mat=None, col=None, parent=None, washer_mat=None):
    """Place a realistic SHCS bolt sitting on pos_g pointing along normal_g."""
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
    bm = _get_bolt_mesh(r_head, h_head)
    bo = bpy.data.objects.new(name, bm)
    bo.location = p_b + n_b * offset
    bo.rotation_mode = 'QUATERNION'
    bo.rotation_quaternion = quat
    set_mat(bo, mat)
    link_obj(bo, col)
    if parent is not None:
        set_parent_keep(bo, parent)
    return bo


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


# ---------------------------------------------------------------------------
# PBR Material Library (Blender 5.3 Principled BSDF + Cycles Bevel & AO)
# ---------------------------------------------------------------------------
def _set_inp(node, name, val):
    if name in node.inputs:
        node.inputs[name].default_value = val


def _add_ao_mix(nt, bsdf, base_color_rgba, ao_dist=0.018, ao_strength=0.42):
    ao = nt.nodes.new('ShaderNodeAmbientOcclusion')
    ao.samples = 8
    ao.inputs['Distance'].default_value = ao_dist
    ao.inputs['Color'].default_value = base_color_rgba
    mix = nt.nodes.new('ShaderNodeMix')
    mix.data_type = 'RGBA'
    mix.blend_type = 'MULTIPLY'
    mix.inputs['Factor'].default_value = ao_strength
    mix.inputs[6].default_value = base_color_rgba  # A
    nt.links.new(ao.outputs['AO'], mix.inputs[7])  # B (scalar -> grey)
    nt.links.new(mix.outputs[2], bsdf.inputs['Base Color'])  # Result
    return mix


def _make_pbr(name, color, metallic=0.0, roughness=0.4, coat=0.0, coat_rough=0.1,
              noise_scale=0.0, bump_strength=0.0, rough_var=0.0,
              bevel_r=0.0005, ao_dist=0.016, ao_strength=0.35, emission=None, emission_strength=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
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
        _add_ao_mix(nt, bsdf, rgba, ao_dist=ao_dist, ao_strength=ao_strength)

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


def _make_carbon_fiber():
    mat = bpy.data.materials.new("CarbonFiber_2x2")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    nt.links.new(bsdf.outputs['BSDF'], out.inputs['Surface'])

    tc = nt.nodes.new('ShaderNodeTexCoord')
    w1 = nt.nodes.new('ShaderNodeTexWave')
    w1.wave_type = 'BANDS'
    w1.bands_direction = 'X'
    w1.wave_profile = 'SIN'
    w1.inputs['Scale'].default_value = 920.0
    nt.links.new(tc.outputs['Object'], w1.inputs['Vector'])

    w2 = nt.nodes.new('ShaderNodeTexWave')
    w2.wave_type = 'BANDS'
    w2.bands_direction = 'Y'
    w2.wave_profile = 'SIN'
    w2.inputs['Scale'].default_value = 920.0
    nt.links.new(tc.outputs['Object'], w2.inputs['Vector'])

    chk = nt.nodes.new('ShaderNodeTexChecker')
    chk.inputs['Scale'].default_value = 420.0
    nt.links.new(tc.outputs['Object'], chk.inputs['Vector'])

    mix_w = nt.nodes.new('ShaderNodeMix')
    mix_w.data_type = 'FLOAT'
    nt.links.new(chk.outputs['Fac'], mix_w.inputs['Factor'])
    nt.links.new(w1.outputs['Fac'], mix_w.inputs[2])
    nt.links.new(w2.outputs['Fac'], mix_w.inputs[3])

    mix_c = nt.nodes.new('ShaderNodeMix')
    mix_c.data_type = 'RGBA'
    mix_c.inputs[6].default_value = (0.005, 0.006, 0.008, 1.0)
    mix_c.inputs[7].default_value = (0.032, 0.036, 0.044, 1.0)
    nt.links.new(mix_w.outputs[0], mix_c.inputs['Factor'])

    ao = nt.nodes.new('ShaderNodeAmbientOcclusion')
    ao.samples = 8
    ao.inputs['Distance'].default_value = 0.016
    mix_ao = nt.nodes.new('ShaderNodeMix')
    mix_ao.data_type = 'RGBA'
    mix_ao.blend_type = 'MULTIPLY'
    mix_ao.inputs['Factor'].default_value = 0.45
    nt.links.new(mix_c.outputs[2], mix_ao.inputs[6])
    nt.links.new(ao.outputs['AO'], mix_ao.inputs[7])
    nt.links.new(mix_ao.outputs[2], bsdf.inputs['Base Color'])

    mr = nt.nodes.new('ShaderNodeMapRange')
    mr.inputs['To Min'].default_value = 0.28
    mr.inputs['To Max'].default_value = 0.44
    nt.links.new(mix_w.outputs[0], mr.inputs['Value'])
    nt.links.new(mr.outputs['Result'], bsdf.inputs['Roughness'])

    _set_inp(bsdf, 'Metallic', 0.10)
    _set_inp(bsdf, 'Coat Weight', 0.28)
    _set_inp(bsdf, 'Coat Roughness', 0.16)
    _set_inp(bsdf, 'Specular IOR Level', 0.50)

    bev = nt.nodes.new('ShaderNodeBevel')
    bev.samples = 4
    bev.inputs['Radius'].default_value = 0.0005
    bmp = nt.nodes.new('ShaderNodeBump')
    bmp.inputs['Strength'].default_value = 0.055
    bmp.inputs['Distance'].default_value = 0.00025
    nt.links.new(mix_w.outputs[0], bmp.inputs['Height'])
    nt.links.new(bev.outputs['Normal'], bmp.inputs['Normal'])
    nt.links.new(bmp.outputs['Normal'], bsdf.inputs['Normal'])
    return mat


def _make_acrylic():
    mat = bpy.data.materials.new("OpticalAcrylic_PMMA")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    _set_inp(bsdf, 'Base Color', (0.95, 0.99, 1.0, 1.0))
    _set_inp(bsdf, 'Roughness', 0.018)
    _set_inp(bsdf, 'IOR', 1.49)
    _set_inp(bsdf, 'Transmission Weight', 0.96)
    _set_inp(bsdf, 'Alpha', 0.22)  # fallback for glTF/EEVEE preview
    _set_inp(bsdf, 'Coat Weight', 0.55)
    _set_inp(bsdf, 'Coat Roughness', 0.012)

    # Architectural glass trick: transparent to shadow rays so internal electronics gleam!
    transp = nt.nodes.new('ShaderNodeBsdfTransparent')
    transp.inputs['Color'].default_value = (0.95, 0.99, 1.0, 1.0)
    lp = nt.nodes.new('ShaderNodeLightPath')
    math_m = nt.nodes.new('ShaderNodeMath')
    math_m.operation = 'MAXIMUM'
    nt.links.new(lp.outputs['Is Shadow Ray'], math_m.inputs[0])
    nt.links.new(lp.outputs['Is Diffuse Ray'], math_m.inputs[1])

    mix_s = nt.nodes.new('ShaderNodeMixShader')
    nt.links.new(math_m.outputs['Value'], mix_s.inputs['Fac'])
    nt.links.new(bsdf.outputs['BSDF'], mix_s.inputs[1])
    nt.links.new(transp.outputs['BSDF'], mix_s.inputs[2])
    nt.links.new(mix_s.outputs['Shader'], out.inputs['Surface'])
    return mat


def _make_hazard():
    mat = bpy.data.materials.new("HazardStripe_Crimson")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    nt.links.new(bsdf.outputs['BSDF'], out.inputs['Surface'])
    tc = nt.nodes.new('ShaderNodeTexCoord')
    wv = nt.nodes.new('ShaderNodeTexWave')
    wv.wave_type = 'BANDS'
    wv.bands_direction = 'DIAGONAL'
    wv.wave_profile = 'SAW'
    wv.inputs['Scale'].default_value = 95.0
    nt.links.new(tc.outputs['Object'], wv.inputs['Vector'])
    cr = nt.nodes.new('ShaderNodeValToRGB')
    cr.color_ramp.interpolation = 'CONSTANT'
    cr.color_ramp.elements[0].position = 0.0
    cr.color_ramp.elements[0].color = (0.025, 0.028, 0.032, 1.0)
    cr.color_ramp.elements[1].position = 0.52
    cr.color_ramp.elements[1].color = (0.56, 0.045, 0.055, 1.0)
    nt.links.new(wv.outputs['Fac'], cr.inputs['Fac'])
    nt.links.new(cr.outputs['Color'], bsdf.inputs['Base Color'])
    _set_inp(bsdf, 'Roughness', 0.44)
    _set_inp(bsdf, 'Coat Weight', 0.15)
    return mat


def create_materials(prop_color="blue"):
    # Authentic Degz Mitras propeller colors (default matches Mitras.step: 'Toz Boya (Mavi)' sRGB 0.188, 0.231, 0.588)
    prop_pal = {
        "blue": (0.026, 0.048, 0.310),
        "black": (0.014, 0.016, 0.020),
        "red": (0.380, 0.014, 0.020),
        "yellow": (0.680, 0.420, 0.012),
    }
    p_rgb = prop_pal.get(prop_color, prop_pal["blue"])
    return {
        "foam_red": _make_pbr("SyntacticFoam_Crimson", (0.30, 0.009, 0.015),
                              metallic=0.0, roughness=0.35, coat=0.32, coat_rough=0.14,
                              noise_scale=760.0, bump_strength=0.042, rough_var=0.055,
                              bevel_r=0.0007, ao_dist=0.024, ao_strength=0.56),
        "carbon": _make_carbon_fiber(),
        "alu_dark": _make_pbr("AnodizedAlu_Gunmetal", (0.048, 0.056, 0.068),
                              metallic=0.92, roughness=0.29, coat=0.06,
                              noise_scale=560.0, bump_strength=0.022, rough_var=0.05,
                              bevel_r=0.00045, ao_dist=0.015, ao_strength=0.45),
        "alu_silver": _make_pbr("MachinedAlu_Silver", (0.48, 0.52, 0.56),
                                metallic=0.96, roughness=0.23,
                                noise_scale=740.0, bump_strength=0.018, rough_var=0.04,
                                bevel_r=0.0004, ao_dist=0.014, ao_strength=0.38),
        "alu_red": _make_pbr("AnodizedAlu_Red", (0.46, 0.018, 0.024),
                             metallic=0.92, roughness=0.22,
                             bevel_r=0.00035, ao_dist=0.012, ao_strength=0.35),
        "steel": _make_pbr("StainlessSteel_316", (0.68, 0.71, 0.74),
                           metallic=0.98, roughness=0.18,
                           bevel_r=0.00025, ao_dist=0.008, ao_strength=0.28),
        "rubber": _make_pbr("Rubber_EPDM", (0.018, 0.020, 0.022),
                            metallic=0.0, roughness=0.72,
                            noise_scale=900.0, bump_strength=0.05, rough_var=0.06,
                            bevel_r=0.0004, ao_dist=0.014, ao_strength=0.35),
        "oring": _make_pbr("Viton_ORing", (0.78, 0.14, 0.02),
                           metallic=0.0, roughness=0.34, coat=0.28,
                           bevel_r=0.0001, ao_dist=0.006, ao_strength=0.25),
        "acrylic": _make_acrylic(),
        "lens": _make_pbr("OpticalLens_AR", (0.03, 0.18, 0.15),
                          metallic=0.28, roughness=0.03, coat=1.0, coat_rough=0.01,
                          bevel_r=0.0, ao_strength=0.0),
        "pcb": _make_pbr("PCB_DarkEmerald", (0.012, 0.11, 0.058),
                         metallic=0.08, roughness=0.36, coat=0.35, coat_rough=0.12,
                         bevel_r=0.0002, ao_dist=0.010, ao_strength=0.35),
        "gold": _make_pbr("Gold_Contact", (0.85, 0.60, 0.16),
                          metallic=0.98, roughness=0.18, bevel_r=0.0001, ao_strength=0.2),
        "copper": _make_pbr("Copper_Heatsink", (0.80, 0.36, 0.20),
                            metallic=0.96, roughness=0.22, bevel_r=0.0002, ao_strength=0.25),
        "battery": _make_pbr("LiPo_Wrap", (0.28, 0.028, 0.036),
                             metallic=0.0, roughness=0.30, coat=0.40, coat_rough=0.10,
                             bevel_r=0.0004, ao_dist=0.012, ao_strength=0.35),
        "xt90": _make_pbr("Nylon_Yellow", (0.82, 0.56, 0.02),
                          metallic=0.0, roughness=0.38, bevel_r=0.0003, ao_strength=0.25),
        "lead": _make_pbr("Ballast_Lead", (0.12, 0.13, 0.15),
                          metallic=0.76, roughness=0.52,
                          noise_scale=380.0, bump_strength=0.06, rough_var=0.08,
                          bevel_r=0.0005, ao_dist=0.016, ao_strength=0.42),
        "hazard": _make_hazard(),
        "led_red": _make_pbr("LED_PortRed", (0.85, 0.02, 0.02), roughness=0.14,
                             emission=(1.0, 0.02, 0.02), emission_strength=2.6, bevel_r=0.0),
        "led_green": _make_pbr("LED_StbdGreen", (0.02, 0.85, 0.26), roughness=0.14,
                               emission=(0.02, 1.0, 0.30), emission_strength=2.6, bevel_r=0.0),
        "led_white": _make_pbr("LED_LumenWhite", (0.95, 0.98, 1.0), roughness=0.08,
                               emission=(0.94, 0.98, 1.0), emission_strength=11.0, bevel_r=0.0),
        "led_amber": _make_pbr("LED_Amber", (1.0, 0.42, 0.01), roughness=0.14,
                               emission=(1.0, 0.45, 0.02), emission_strength=8.0, bevel_r=0.0),
        "mitras_poly": _make_pbr("Mitras_Polycarbonate_Black", (0.018, 0.021, 0.026),
                                 metallic=0.04, roughness=0.29, coat=0.34, coat_rough=0.12,
                                 noise_scale=950.0, bump_strength=0.015, rough_var=0.028,
                                 bevel_r=0.0, ao_dist=0.014, ao_strength=0.42),
        "mitras_cone": _make_pbr("Mitras_Cone_DarkGrey", (0.052, 0.056, 0.064),
                                 metallic=0.18, roughness=0.30, coat=0.22, coat_rough=0.14,
                                 bevel_r=0.0, ao_dist=0.012, ao_strength=0.38),
        "mitras_motor": _make_pbr("Mitras_M1_Black", (0.012, 0.014, 0.018),
                                  metallic=0.82, roughness=0.28,
                                  bevel_r=0.0, ao_dist=0.010, ao_strength=0.35),
        "mitras_prop": _make_pbr(f"Mitras_Prop_{prop_color.capitalize()}", p_rgb,
                                 metallic=0.02, roughness=0.22, coat=0.46, coat_rough=0.08,
                                 bevel_r=0.0, ao_dist=0.012, ao_strength=0.36),
    }


# ---------------------------------------------------------------------------
# Sub-Assembly Builders
# ---------------------------------------------------------------------------
def build_side_frames(cfg, mats, col, root):
    """Sculpted twin CNC carbon-fiber C-bay side plates, skids, bumpers, and crossbars."""
    grp = make_col("Chassis_Frame", col)
    sx_plate = cfg["side_plate_x"]
    t_plate = 0.009
    y_bot = cfg["skid_y_bot"]       # -0.136
    y_skid_top = -0.106
    y_ub_bot = 0.054
    y_ub_top = 0.076
    z_front = -0.214
    z_rear = 0.214
    z_waist = 0.088

    # Side plate profile in (u=z, v=y), counter-clockwise
    outer_raw = [
        (z_front + 0.016, y_bot),         # front skid bottom chamfer
        (z_rear - 0.016, y_bot),          # rear skid bottom chamfer
        (z_rear, y_bot + 0.014),          # rear skid tip
        (z_rear - 0.002, y_skid_top),     # rear skid top
        (z_waist + 0.016, y_skid_top),    # rear bay lower corner
        (z_waist, y_skid_top + 0.018),    # rear waist lower
        (z_waist, y_ub_bot - 0.016),      # rear waist upper
        (z_waist + 0.016, y_ub_bot),      # rear bay upper corner
        (z_rear - 0.004, y_ub_bot),       # rear upper boom bottom
        (z_rear + 0.002, y_ub_top - 0.004),
        (z_rear - 0.010, y_ub_top),       # rear upper boom top
        (0.042, y_ub_top),                # aft of vertical arch (stays strictly clear of foam pods!)
        (0.026, y_ub_top + 0.032),        # sculpted mid arch rise (bolts vertical Mitras pad!)
        (-0.026, y_ub_top + 0.032),       # fwd of mid arch
        (-0.042, y_ub_top),
        (z_front + 0.010, y_ub_top),      # front upper boom top
        (z_front - 0.002, y_ub_top - 0.004),
        (z_front + 0.004, y_ub_bot),      # front upper boom bottom
        (-z_waist - 0.016, y_ub_bot),     # front bay upper corner
        (-z_waist, y_ub_bot - 0.016),     # front waist upper
        (-z_waist, y_skid_top + 0.018),   # front waist lower
        (-z_waist - 0.016, y_skid_top),   # front bay lower corner
        (z_front + 0.002, y_skid_top),    # front skid top
        (z_front, y_bot + 0.014),         # front skid tip
    ]
    outer_radii = [
        0.006, 0.006, 0.005, 0.004,
        0.009, 0.008, 0.008, 0.009,
        0.004, 0.004, 0.005,
        0.008, 0.009, 0.009, 0.008,
        0.005, 0.004, 0.004,
        0.009, 0.008, 0.008, 0.009,
        0.004, 0.005,
    ]
    outer = round_poly_2d(outer_raw, outer_radii, segs=6)

    # Clean aerospace truss lightening cutouts inside central waist + skid/boom slots
    h_center = round_poly_2d([
        (-0.042, -0.078), (0.042, -0.078),
        (0.028, 0.024), (-0.028, 0.024),
    ], 0.009, segs=6)
    h_fwd_tri = round_poly_2d([
        (-0.072, -0.068), (-0.052, -0.068), (-0.040, 0.022), (-0.072, 0.022),
    ], 0.007, segs=5)
    h_aft_tri = round_poly_2d([
        (0.052, -0.068), (0.072, -0.068), (0.072, 0.022), (0.040, 0.022),
    ], 0.007, segs=5)
    holes = [
        h_center,
        h_fwd_tri,
        h_aft_tri,
        stadium_2d(0.0, -0.120, 0.095, 0.011, 0.0, segs=8),
        stadium_2d(-0.140, -0.120, 0.072, 0.010, 0.0, segs=8),
        stadium_2d(0.140, -0.120, 0.072, 0.010, 0.0, segs=8),
        stadium_2d(-0.136, 0.065, 0.056, 0.008, 0.0, segs=8),
        stadium_2d(0.136, 0.065, 0.056, 0.008, 0.0, segs=8),
    ]

    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        px = side * sx_plate
        create_2d_plate(f"SidePlate_{tag}", outer, holes, t_plate, 0.0018,
                        'YZ', px, mats["carbon"], grp, parent=root, bevel_res=2)

        # Machined aluminum reinforcing side rub-strip along lower skid bottom (wear shoe)
        create_box(f"SkidRunner_{tag}", (0.020, 0.007, 0.372),
                   (px, y_bot + 0.0025, 0.0), mats["alu_dark"], grp, bevel=0.0022, parent=root)

        # Replaceable molded rubber skid bumper shoes (front & rear) + crimson hazard accent
        for zs, ztag in [(-1.0, "Fwd"), (1.0, "Aft")]:
            bz = zs * 0.206
            create_box(f"SkidBumper_{tag}_{ztag}", (0.024, 0.032, 0.030),
                       (px, y_bot + 0.016, bz), mats["rubber"], grp, bevel=0.0055, segs=3, parent=root)
            create_box(f"SkidAccent_{tag}_{ztag}", (0.0255, 0.011, 0.016),
                       (px, y_bot + 0.016, bz + zs * 0.002), mats["hazard"], grp, bevel=0.0012, parent=root)
            add_bolt(f"Bolt_SkidBumper_{tag}_{ztag}", (px + side * 0.0118, y_bot + 0.016, bz - zs * 0.007),
                     (side, 0.0, 0.0), 0.0035, mats["steel"], grp, parent=root, washer_mat=mats["alu_silver"])

        # Sleek anodized aluminum upper shoulder trim rail + recessed nav LED strip (clear of vertical Mitras bolts!)
        create_box(f"ShoulderBezel_{tag}", (0.012, 0.0095, 0.128),
                   (px + side * 0.0038, 0.068, 0.0), mats["alu_dark"], grp, bevel=0.0018, parent=root)
        nav_mat = mats["led_green"] if side > 0 else mats["led_red"]
        create_box(f"NavLED_{tag}", (0.0035, 0.0040, 0.084),
                   (px + side * 0.0090, 0.068, 0.0), nav_mat, grp, bevel=0.0008, parent=root)

        # Exposed stainless mounting bolts with silver/red anodized countersunk washers
        bolt_pts = [
            (-0.194, 0.065), (-0.078, 0.065), (0.078, 0.065), (0.194, 0.065),
            (-0.078, -0.094), (0.078, -0.094), (-0.078, -0.120), (0.078, -0.120),
            (-0.078, 0.036), (0.078, 0.036), (0.0, -0.094), (0.0, 0.044),
            (-0.190, -0.120), (0.190, -0.120),
        ]
        for bi, (bz, by) in enumerate(bolt_pts):
            wmat = mats["alu_red"] if bi in (0, 3, 12, 13) else mats["alu_silver"]
            add_bolt(f"Bolt_Side_{tag}_{bi}", (px + side * (t_plate * 0.5 - 0.0002), by, bz),
                     (side, 0.0, 0.0), 0.0042, mats["steel"], grp, parent=root, washer_mat=wmat)

    # Front & Rear CNC Transverse Structural Bulkheads (tie side plates + both tubes rigidly!)
    bh_w = sx_plate - 0.004
    bh_outer = round_poly_2d([
        (-bh_w, -0.126), (bh_w, -0.126),
        (bh_w, 0.074), (0.064, 0.086), (-0.064, 0.086), (-bh_w, 0.074),
    ], [0.007, 0.007, 0.007, 0.010, 0.010, 0.007], segs=6)
    bh_holes = [
        circle_2d(0.0, cfg["tube4_y"], 0.0565, segs=44),
        circle_2d(0.0, cfg["tube3_y"], 0.0395, segs=36),
        round_poly_2d([(0.078, -0.096), (bh_w - 0.018, -0.096),
                       (bh_w - 0.018, 0.038), (0.082, 0.038)], 0.009, segs=6),
        round_poly_2d([(-bh_w + 0.018, -0.096), (-0.078, -0.096),
                       (-0.082, 0.038), (-bh_w + 0.018, 0.038)], 0.009, segs=6),
    ]
    for zs, ztag in [(-1.0, "Fwd"), (1.0, "Aft")]:
        create_2d_plate(f"Bulkhead_{ztag}", bh_outer, bh_holes, 0.008, 0.0014,
                        'XY', zs * 0.078, mats["carbon"], grp, parent=root, bevel_res=2)

    # Anodized Aluminum Turned Crossbars & Split Standoffs (NEVER piercing 4" or 3" tubes!)
    bar_len = (sx_plate - t_plate * 0.5) * 2.0
    full_crossbars = [
        ("Crossbar_RearTop", 0.065, 0.194, 0.0075),
        ("Crossbar_RearBot", -0.120, 0.190, 0.0080),
        ("Crossbar_FwdBot", -0.120, -0.190, 0.0080),
    ]
    for bname, by, bz, br in full_crossbars:
        create_cyl(bname, br, bar_len, (0.0, by, bz), (1.0, 0.0, 0.0), mats["alu_silver"], grp, segs=24, parent=root)
        for side, tag in [(-1.0, "L"), (1.0, "R")]:
            create_cyl(f"{bname}_Collar_{tag}", br + 0.0028, 0.012,
                       (side * (sx_plate - 0.010), by, bz), (1.0, 0.0, 0.0), mats["alu_dark"], grp, segs=18, parent=root)

    # Split outer tie-standoffs at z = ±0.078 (connect SidePlate to outer bulkhead flanges, cleanly stopping outside Tube4/Tube3!)
    split_bars = [
        ("Standoff_MidFwdTop", 0.065, -0.078, 0.068, 0.0062),
        ("Standoff_MidAftTop", 0.065, 0.078, 0.068, 0.0062),
        ("Standoff_MidFwdBot", -0.120, -0.078, 0.058, 0.0068),
        ("Standoff_MidAftBot", -0.120, 0.078, 0.058, 0.0068),
    ]
    x_outer_end = sx_plate - t_plate * 0.5
    for bname, by, bz, x_in_end, br in split_bars:
        seg_len = x_outer_end - x_in_end
        seg_xc = 0.5 * (x_outer_end + x_in_end)
        for side, tag in [(-1.0, "L"), (1.0, "R")]:
            create_cyl(f"{bname}_{tag}", br, seg_len, (side * seg_xc, by, bz),
                       (1.0, 0.0, 0.0), mats["alu_silver"], grp, segs=20, parent=root)
            create_cyl(f"{bname}_Collar_{tag}", br + 0.0024, 0.010,
                       (side * (x_outer_end - 0.005), by, bz), (1.0, 0.0, 0.0), mats["alu_dark"], grp, segs=18, parent=root)

    # Upper Structural Carbon Corner Deck Plates (support foam pods + cantilevered Mitras mounts!)
    deck_x = sx_plate - 0.002
    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        for zs, ztag in [(-1.0, "Fwd"), (1.0, "Aft")]:
            pts = [
                (side * 0.044, zs * 0.060),
                (side * deck_x, zs * 0.060),
                (side * deck_x, zs * 0.204),
                (side * (deck_x - 0.022), zs * 0.214),
                (side * 0.044, zs * 0.202),
            ]
            if side * zs < 0:
                pts = list(reversed(pts))
            out_d = round_poly_2d(pts, 0.008, segs=5)
            h_d = [
                stadium_2d(side * 0.102, zs * 0.132, 0.048, 0.018, 0.0, segs=8),
            ]
            create_2d_plate(f"UpperDeck_{ztag}_{tag}", out_d, h_d, 0.007, 0.0012,
                            'XZ', 0.070, mats["carbon"], grp, parent=root)

    # Central Dorsal Carbon Spine Deck (bridges left/right above 4" tube)
    sp_outer = round_poly_2d([
        (-0.046, -0.202), (0.046, -0.202),
        (0.046, 0.204), (-0.046, 0.204),
    ], 0.007, segs=5)
    sp_holes = [
        stadium_2d(0.0, 0.0, 0.095, 0.022, 90.0, segs=8),
        stadium_2d(0.0, 0.115, 0.048, 0.016, 90.0, segs=8),
        circle_2d(0.0, -0.115, 0.012, segs=20),
    ]
    create_2d_plate("DorsalSpine", sp_outer, sp_holes, 0.007, 0.0012,
                    'XZ', 0.088, mats["carbon"], grp, parent=root)

    # Lower Twin Slotted Belly Plate (cleanly below Tube3 saddle cradles, stopping at Crossbar_FwdBot / RearBot)
    belly_outer = round_poly_2d([
        (-0.064, -0.192), (0.064, -0.192),
        (0.064, 0.192), (-0.064, 0.192),
    ], 0.008, segs=5)
    belly_holes = [
        stadium_2d(0.0, -0.006, 0.122, 0.032, 90.0, segs=8),
        stadium_2d(0.0, -0.138, 0.048, 0.024, 90.0, segs=8),
        stadium_2d(0.0, 0.138, 0.048, 0.024, 90.0, segs=8),
        stadium_2d(-0.048, 0.0, 0.095, 0.009, 90.0, segs=6),
        stadium_2d(0.048, 0.0, 0.095, 0.009, 90.0, segs=6),
    ]
    create_2d_plate("BellyPlate", belly_outer, belly_holes, 0.0055, 0.0010,
                    'XZ', -0.1275, mats["alu_dark"], grp, parent=root)

    # Front Swept Tubular Aluminum Roll-Brow / Dome Guard (protects acrylic dome & holds Lumen LED clamps)
    # Note: lower front bay is intentionally left open ahead of Crossbar_FwdBot so a Newton gripper isn't blocked!
    brow_pts = [
        (-sx_plate + 0.002, 0.068, -0.194),
        (-sx_plate + 0.010, 0.072, -0.222),
        (-0.088, 0.081, -0.232),
        (0.0, 0.085, -0.234),
        (0.088, 0.081, -0.232),
        (sx_plate - 0.010, 0.072, -0.222),
        (sx_plate - 0.002, 0.068, -0.194),
    ]
    create_cable("BowGuard_UpperBar", brow_pts, 0.0072, mats["alu_dark"], grp, parent=root, bevel_res=6, res_u=16)

    # Subtle sculpted aero carbon brow visor over dome
    create_box("BowVisor", (0.172, 0.0065, 0.034), (0.0, 0.089, -0.212),
               mats["carbon"], grp, rot_deg_g=(14.0, 0.0, 0.0), bevel=0.0022, parent=root)
    for lx in (-0.066, 0.0, 0.066):
        add_bolt(f"Bolt_BowVisor_{lx:.2f}", (lx, 0.0925, -0.210), (0.0, 0.97, -0.24),
                 0.0030, mats["steel"], grp, parent=root, washer_mat=mats["alu_red"])


def _build_foam_pod_rings(side, is_front, cfg):
    """
    Build 7 vertically stacked 2D-to-3D rounded contour rings (equal vertex count)
    for one stealth-sculpted syntactic foam pod wrapping cleanly around the
    vertical thruster circular duct at (side * xv, z = 0).
    """
    xv = cfg["vert_x"]          # 0.107
    r_arc = 0.0555              # Clean ~12.5 mm open water gap directly around the real Ø86 mm Mitras shroud (no duplicate nozzle!)
    zs = -1.0 if is_front else 1.0

    # Vertical tiers: (y, x_in, x_out, z_far, x_nose_taper, r_off)
    y0 = 0.074
    if is_front:
        tiers = [
            (y0 + 0.000, 0.050, 0.167, 0.204, 0.132, 0.000),
            (y0 + 0.005, 0.048, 0.171, 0.211, 0.136, -0.001),
            (y0 + 0.020, 0.048, 0.172, 0.210, 0.136, -0.001),
            (y0 + 0.044, 0.050, 0.152, 0.194, 0.118, 0.002),
            (y0 + 0.058, 0.053, 0.136, 0.178, 0.104, 0.005),
            (y0 + 0.063, 0.058, 0.128, 0.168, 0.098, 0.008),
            (y0 + 0.065, 0.065, 0.120, 0.158, 0.092, 0.011),
        ]
    else:
        tiers = [
            (y0 + 0.000, 0.050, 0.167, 0.206, 0.140, 0.000),
            (y0 + 0.005, 0.048, 0.171, 0.212, 0.144, -0.001),
            (y0 + 0.022, 0.048, 0.172, 0.212, 0.144, -0.001),
            (y0 + 0.046, 0.050, 0.154, 0.198, 0.126, 0.002),
            (y0 + 0.059, 0.053, 0.138, 0.184, 0.112, 0.005),
            (y0 + 0.064, 0.058, 0.130, 0.175, 0.106, 0.008),
            (y0 + 0.066, 0.065, 0.122, 0.166, 0.100, 0.011),
        ]

    n_arc = 16
    rings = []
    for (y, x_in, x_out, z_far, x_nose, r_off) in tiers:
        ra = r_arc + r_off
        # Concave arc starts near x_out (kept >= 52 deg so outer edge clears SidePlate mid-arch at z=±0.042!) and sweeps inward to x_in
        x_a0 = min(x_out, xv + ra * 0.62)
        x_a1 = max(x_in, xv - ra * 0.94)
        ang0 = math.acos(max(-0.98, min(0.98, (x_a0 - xv) / ra)))
        ang1 = math.acos(max(-0.98, min(0.98, (x_a1 - xv) / ra)))

        pts = []
        # 1) Concave arc hugging vertical thruster duct (from outer to inner)
        for i in range(n_arc + 1):
            t = i / n_arc
            ang = ang0 + (ang1 - ang0) * t
            px = xv + ra * math.cos(ang)
            pz = ra * math.sin(ang)
            pts.append((px, pz))

        z_out_start = pts[0][1]
        z_in_start = pts[-1][1]
        span_in = max(0.030, z_far - z_in_start)
        span_out = max(0.030, z_far - z_out_start)
        r_cnr = min(0.014, (x_nose - x_in) * 0.28, span_in * 0.16)

        # 2) Inner edge toward bow/stern (strictly monotonic in Z!)
        pts.append((x_in, z_in_start + span_in * 0.14))
        pts.append((x_in, z_far - r_cnr * 1.4))
        pts.append((x_in + r_cnr * 0.35, z_far - r_cnr * 0.45))
        pts.append((x_in + r_cnr * 1.15, z_far))

        # 3) Far nose/tail edge with chamfered stealth corner
        pts.append((x_nose - r_cnr * 1.05, z_far))
        pts.append((x_nose, z_far - r_cnr * 0.50))
        pts.append((x_nose + (x_out - x_nose) * 0.32, z_far - span_out * 0.18))

        # 4) Outer side edge running smoothly back toward duct shoulder (strictly monotonic!)
        pts.append((x_out - (x_out - x_nose) * 0.18, z_out_start + span_out * 0.52))
        pts.append((x_out, z_out_start + span_out * 0.24))
        pts.append((x_out, z_out_start + span_out * 0.08))

        # Apply strictly LINEAR crown slope along Z so top/bottom cap n-gons stay 100% planar!
        ring_3d = []
        h_frac = (y - y0) / 0.066
        slope = (0.010 if is_front else 0.006) * h_frac
        for (px, pz) in pts:
            frac_z = (pz - 0.06) / 0.15
            ring_3d.append((side * px, y - slope * frac_z, zs * pz))
        if side * zs < 0:
            ring_3d.reverse()
        rings.append(ring_3d)
    return rings


def build_foam_fairing(cfg, mats, col, root):
    """Sculpted 4-pod stealth crimson syntactic foam cowling + dorsal grab handle + sonar pad."""
    grp = make_col("Buoyancy_Fairing", col)

    for side, stag in [(-1.0, "L"), (1.0, "R")]:
        for is_front, ftag in [(True, "F"), (False, "A")]:
            rings = _build_foam_pod_rings(side, is_front, cfg)
            create_loft_solid(f"Foam_{ftag}{stag}", rings, mats["foam_red"], grp, parent=root, angle_deg=30.0)

            # Exact planar-top height formula matching _build_foam_pod_rings top tier (y0=0.074)
            zs = -1.0 if is_front else 1.0
            y_top_base = 0.074 + (0.065 if is_front else 0.066)
            h_frac = (0.065 if is_front else 0.066) / 0.066
            slope = (0.010 if is_front else 0.006) * h_frac
            tilt_ang = math.degrees(math.atan2(slope, 0.15))
            n_top = (0.0, math.cos(math.radians(tilt_ang)), zs * math.sin(math.radians(tilt_ang)))
            for (bx, bz) in [(0.088, 0.098), (0.086, 0.148)]:
                by = y_top_base - slope * ((bz - 0.06) / 0.15)
                create_lathe(
                    f"FoamBoss_{ftag}{stag}_{bz:.2f}",
                    [(0.0038, -0.001), (0.0074, -0.001), (0.0074, 0.0018),
                     (0.0060, 0.0028), (0.0038, 0.0028)],
                    (side * bx, by, zs * bz), n_top, 20, mats["alu_dark"], grp, parent=root, closed_profile=True
                )
                add_bolt(f"Bolt_Foam_{ftag}{stag}_{bz:.2f}",
                         (side * bx, by + 0.0018, zs * bz), n_top,
                         0.0034, mats["steel"], grp, parent=root)

    # Central Dorsal Ergonomic CNC Grab / Recovery Handle (Machined Aluminum + Rubber Grip)
    for zs, ztag in [(-1.0, "Fwd"), (1.0, "Aft")]:
        pz = zs * 0.056
        create_box(f"HandleBase_{ztag}", (0.036, 0.008, 0.024),
                   (0.0, 0.094, pz), mats["alu_dark"], grp, bevel=0.002, parent=root)
        create_cyl(f"HandlePost_{ztag}", 0.0065, 0.060,
                   (0.0, 0.126, pz), (0.0, 1.0, 0.0), mats["alu_silver"], grp, segs=20, parent=root)
        for bx in (-0.012, 0.012):
            add_bolt(f"Bolt_Handle_{ztag}_{bx:.3f}", (bx, 0.098, pz),
                     (0.0, 1.0, 0.0), 0.003, mats["steel"], grp, parent=root)
    create_cyl("HandleBar_Core", 0.0075, 0.132, (0.0, 0.156, 0.0), (0.0, 0.0, 1.0),
               mats["alu_dark"], grp, segs=24, bevel=0.002, parent=root)
    create_cyl("HandleBar_Grip", 0.0092, 0.078, (0.0, 0.156, 0.0), (0.0, 0.0, 1.0),
               mats["rubber"], grp, segs=24, bevel=0.0025, parent=root)
    for zs, ztag in [(-1.0, "Fwd"), (1.0, "Aft")]:
        create_cyl(f"HandleRing_{ztag}", 0.0096, 0.005, (0.0, 0.156, zs * 0.041), (0.0, 0.0, 1.0),
                   mats["alu_red"], grp, segs=22, bevel=0.001, parent=root)

    # Front-Center Ping360 Sonar Blanking Mount Plate (modular, ready for sonar accessory)
    create_cyl("Ping360_MountPad", 0.024, 0.010, (0.0, 0.096, -0.118), (0.0, 1.0, 0.0),
               mats["alu_dark"], grp, segs=28, bevel=0.0015, parent=root)
    create_cyl("Ping360_BlankCap", 0.014, 0.006, (0.0, 0.102, -0.118), (0.0, 1.0, 0.0),
               mats["rubber"], grp, segs=22, bevel=0.0012, parent=root)
    for i in range(4):
        a = i * math.pi * 0.5 + math.pi * 0.25
        add_bolt(f"Bolt_SonarPad_{i}", (0.018 * math.cos(a), 0.101, -0.118 + 0.018 * math.sin(a)),
                 (0.0, 1.0, 0.0), 0.0028, mats["steel"], grp, parent=root)

    # Dorsal Spine Side Support Ribs (standoffs connecting dorsal spine to bulkheads)
    for sx in (-0.036, 0.036):
        for sz in (-0.078, 0.078):
            create_cyl(f"SpineStandoff_{sx:.2f}_{sz:.2f}", 0.005, 0.018,
                       (sx, 0.080, sz), (0.0, 1.0, 0.0), mats["alu_silver"], grp, segs=16, parent=root)


# Exact Degz Mitras STEP centerline & mounting pad constants (from FreeCAD manifest.json, meters)
MITRAS_AXIS_X = 0.002214
MITRAS_AXIS_Y = -0.045753
MITRAS_PAD_Y = 0.044746   # flat 9-hole shroud mounting flange height above shaft centerline (+Y)


def _load_mitras_mesh_cache(parts_dir, mats):
    """
    Import each visible Degz Mitras STL part ONCE (skipping hidden internal bearings & shaft),
    re-center onto shaft axis (0,0) with mounting pad facing +Y_godot and nose toward -Z_godot,
    convert to Blender coords via g2b(), weld STL duplicate vertices, and split sharp edges.
    """
    man_path = os.path.join(parts_dir, "manifest.json")
    if not os.path.isfile(man_path):
        return None, None
    with open(man_path, "r", encoding="utf-8") as f:
        man = json.load(f)

    cache = []
    prop_cw_mesh = None
    prop_ccw_mesh = None
    pad_bounds = None

    for p in man["parts"]:
        nm = p["name"]
        if "Rulman" in nm or nm == "Mil.STEP":
            continue
        stl_path = os.path.join(parts_dir, p["file"])
        if not os.path.isfile(stl_path):
            continue

        bpy.ops.wm.stl_import(filepath=stl_path, global_scale=1.0, forward_axis='Y', up_axis='Z')
        tmp = bpy.context.active_object
        raw_mesh = tmp.data
        bpy.data.objects.remove(tmp, do_unlink=True)

        bm = bmesh.new()
        bm.from_mesh(raw_mesh)
        bpy.data.meshes.remove(raw_mesh, do_unlink=True)

        nml = nm.lower()
        is_shroud = ("mitras" in nml and ("govde" in nml or "gövde" in nml))
        is_prop = ("pervane" in nml)
        if is_shroud:
            px_min, px_max, pz_min, pz_max = 1e9, -1e9, 1e9, -1e9

        # STL vertices are in raw mm (Blender 5.3 stl_import puts global_scale on object, not mesh!).
        # Convert mm -> m explicitly; STL axes (X right, Y pad-up, -Z nose-fwd) match Godot local axes!
        for v in bm.verts:
            gx = v.co.x * 0.001 - MITRAS_AXIS_X
            gy = v.co.y * 0.001 - MITRAS_AXIS_Y
            gz = v.co.z * 0.001
            if is_shroud and gy >= MITRAS_PAD_Y - 0.0004:
                px_min = min(px_min, gx)
                px_max = max(px_max, gx)
                pz_min = min(pz_min, gz)
                pz_max = max(pz_max, gz)
            v.co = g2b((gx, gy, gz))

        if is_shroud and px_max > px_min:
            pad_bounds = (px_min, px_max, pz_min, pz_max)
            print(f"[MITRAS] Mounting pad at y=+{MITRAS_PAD_Y*1000:.2f} mm: X=[{px_min*1000:.2f}, {px_max*1000:.2f}] mm, Z=[{pz_min*1000:.2f}, {pz_max*1000:.2f}] mm")

        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=2e-5)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        for f in bm.faces:
            f.smooth = True
        thresh = math.radians(40.0)
        sharp_edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > thresh]
        if sharp_edges:
            bmesh.ops.split_edges(bm, edges=sharp_edges)

        clean_name = "Mitras_" + os.path.splitext(p["file"])[0]
        mesh = bpy.data.meshes.new(clean_name)
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        if is_shroud:
            xs = [v.co.x for v in mesh.vertices]
            ys = [v.co.y for v in mesh.vertices]
            zs = [v.co.z for v in mesh.vertices]
            dx, dy, dz = max(xs) - min(xs), max(ys) - min(ys), max(zs) - min(zs)
            print(f"[MITRAS] Shroud verified size (m): {dx:.4f} x {dy:.4f} x {dz:.4f}")
            assert 0.08 < max(dx, dy, dz) < 0.12, f"Bad Mitras shroud scale: {(dx, dy, dz)}"

        if is_prop:
            mesh.materials.append(mats["mitras_prop"])
            prop_cw_mesh = mesh
            # Create physically mirrored CCW propeller mesh (same authentic Mitras color, true reversed blade twist!)
            bm_ccw = bmesh.new()
            bm_ccw.from_mesh(mesh)
            for v in bm_ccw.verts:
                v.co.x = -v.co.x
            bmesh.ops.reverse_faces(bm_ccw, faces=bm_ccw.faces)
            for f in bm_ccw.faces:
                f.smooth = True
            prop_ccw_mesh = bpy.data.meshes.new(clean_name + "_CCW")
            bm_ccw.to_mesh(prop_ccw_mesh)
            bm_ccw.free()
            prop_ccw_mesh.update()
            prop_ccw_mesh.materials.append(mats["mitras_prop"])
        else:
            if "krom" in nml:
                mesh.materials.append(mats["steel"])
            elif is_shroud:
                mesh.materials.append(mats["mitras_poly"])
            elif "burun" in nml:
                mesh.materials.append(mats["mitras_cone"])
            else:
                mesh.materials.append(mats["mitras_motor"])
            cache.append((clean_name, mesh))

    return {"static": cache, "prop_cw": prop_cw_mesh, "prop_ccw": prop_ccw_mesh}, pad_bounds


def _spawn_mitras_instance(tag, mount_empty, spin_dir, m_cache, col):
    """Attach instanced Degz Mitras CAD meshes + rotatable Propeller pivot under mount_empty."""
    for part_name, mesh in m_cache["static"]:
        obj = bpy.data.objects.new(f"{tag}_{part_name}", mesh)
        link_obj(obj, col)
        obj.parent = mount_empty

    prop_piv = bpy.data.objects.new(f"{tag}_Propeller", None)
    prop_piv.empty_display_type = 'PLAIN_AXES'
    prop_piv.empty_display_size = 0.020
    link_obj(prop_piv, col)
    prop_piv.parent = mount_empty
    # Slight varied static blade angle for natural look
    angle_off = 0.35 if spin_dir > 0 else -0.55
    prop_piv.rotation_mode = 'XYZ'
    prop_piv.rotation_euler = (0.0, angle_off, 0.0)  # Blender Y == Godot -Z shaft axis

    pmesh = m_cache["prop_cw"] if spin_dir >= 0 else m_cache["prop_ccw"]
    if pmesh is not None:
        pobj = bpy.data.objects.new(f"{tag}_PropMesh", pmesh)
        link_obj(pobj, col)
        pobj.parent = prop_piv


def build_thruster_mounts(cfg, mats, col, root, mitras_dir=None):
    """
    Build CNC-machined Mitras thruster mounting bays, oriented anchor Empties, and
    (when mitras_parts/manifest.json is present) mount all 6 instanced Degz Mitras CAD thrusters
    flush against their flat 9-hole shroud flanges!
    """
    grp = make_col("Mitras_Thrusters", col)
    m_cache, pad_bounds = (None, None)
    if mitras_dir:
        m_cache, pad_bounds = _load_mitras_mesh_cache(mitras_dir, mats)

    # Shroud mounting pad Z center & extents (fallback to measured Mitras CAD defaults)
    if pad_bounds is not None:
        pad_w = max(0.024, (pad_bounds[1] - pad_bounds[0]) + 0.004)
        pad_l = max(0.036, (pad_bounds[3] - pad_bounds[2]) + 0.004)
        pad_zc = 0.5 * (pad_bounds[2] + pad_bounds[3])
    else:
        pad_w, pad_l, pad_zc = 0.030, 0.044, 0.004

    # 1) 4x Horizontal 45-deg Vectored Mounts (hanging cleanly from upper corner deck plates)
    hx = cfg["horiz_x"]   # 0.152
    hy = cfg["horiz_y"]   # -0.015
    hz = cfg["horiz_z"]   # 0.162
    horiz_defs = [
        ("M1_FR", (hx, hy, -hz), (0.0, 45.0, 0.0), 1),
        ("M2_FL", (-hx, hy, -hz), (0.0, -45.0, 0.0), -1),
        ("M3_RR", (hx, hy, hz), (0.0, -45.0, 0.0), 1),
        ("M4_RL", (-hx, hy, hz), (0.0, 45.0, 0.0), -1),
    ]
    y_pad_bot = hy + MITRAS_PAD_Y   # exact flush contact with Mitras flat flange!
    y_deck_bot = 0.0665
    for tag, pos, rot, spin_dir in horiz_defs:
        px, py, pz = pos
        yaw = rot[1]
        cy = math.cos(math.radians(yaw))
        sy = math.sin(math.radians(yaw))
        # Pad center offset along local +Z (rotated by yaw around +Y_godot: x'=z*sin, z'=z*cos)
        cx_p = px + pad_zc * sy
        cz_p = pz + pad_zc * cy

        # Oriented Empty anchor matching Godot ROVConfig thruster transform
        mount_em = add_empty(f"Mount_{tag}", pos, rot, 0.038, grp, parent=root)

        # Axis-aligned CNC upper mounting flange tucked strictly inboard of SidePlate inner face (x <= sx_plate - 0.005)
        side_x = 1.0 if px > 0 else -1.0
        fl_w_x = 0.042
        fl_xc = side_x * (cfg["side_plate_x"] - 0.005 - fl_w_x * 0.5)
        create_box(f"MountFlange_{tag}", (fl_w_x, 0.007, 0.052),
                   (fl_xc, y_deck_bot - 0.003, cz_p), mats["alu_dark"], grp,
                   rot_deg_g=(0.0, 0.0, 0.0), bevel=0.0016, parent=root)

        # Machined Silver Aluminum Drop-Pylon Stem bridging upper flange down to Mitras pad (100% clear of SidePlate!)
        pylon_h = max(0.012, (y_deck_bot - 0.006) - (y_pad_bot + 0.005))
        pylon_yc = (y_pad_bot + 0.005) + pylon_h * 0.5
        create_box(f"MountPylon_{tag}", (0.013, pylon_h + 0.003, 0.022),
                   (cx_p, pylon_yc, cz_p), mats["alu_silver"], grp,
                   rot_deg_g=(0.0, yaw, 0.0), bevel=0.0018, parent=root)

        # Flush CNC Mitras Interface Pad (mates at y = y_pad_bot to 0.00 mm!)
        create_box(f"MountPad_{tag}", (max(pad_w, 0.032), 0.006, pad_l),
                   (cx_p, y_pad_bot + 0.003, cz_p), mats["alu_dark"], grp,
                   rot_deg_g=(0.0, yaw, 0.0), bevel=0.0015, parent=root)

        # 4x M3 stainless cap screws seated on top of interface pad (T200/Mitras 19x19 mm bolt pattern)
        for (lu, lv) in [(-0.0095, -0.0095), (0.0095, -0.0095), (-0.0095, 0.0095), (0.0095, 0.0095)]:
            wx = cx_p + lu * cy + lv * sy
            wz = cz_p - lu * sy + lv * cy
            add_bolt(f"Bolt_Mount_{tag}_{lu:.4f}_{lv:.4f}", (wx, y_pad_bot + 0.006, wz),
                     (0.0, 1.0, 0.0), 0.0028, mats["steel"], grp, parent=root, washer_mat=mats["alu_red"])

        if m_cache is not None:
            _spawn_mitras_instance(tag, mount_em, spin_dir, m_cache, grp)

    # 2) 2x Vertical Ducted Mitras Thrusters (M5_VR, M6_VL) — bolted flush to SidePlate mid-arch!
    xv = cfg["vert_x"]   # 0.107
    yv = cfg["vert_y"]   # 0.100
    # Godot rotation: -Z_local -> +Y_godot (thrust up), +Y_local -> +side*X_godot (flat pad outward!)
    # Check YXZ Euler: (90, -90*side, 0) -> built cleanly via exact orthonormal basis
    vert_defs = [
        ("M5_VR", (xv, yv, 0.0), 1.0, 1),
        ("M6_VL", (-xv, yv, 0.0), -1.0, -1),
    ]
    for tag, pos, side, spin_dir in vert_defs:
        px, py, pz = pos
        mount_em = bpy.data.objects.new(f"Mount_{tag}", None)
        mount_em.empty_display_type = 'ARROWS'
        mount_em.empty_display_size = 0.038
        mount_em.location = g2b(pos)
        # Orthonormal basis in Godot space converted via similarity transform P @ R_g @ P^T:
        #   col0 (x_local) -> (0, 0, -side)
        #   col1 (y_local) -> (side, 0, 0)   [flat mounting pad faces outward!]
        #   col2 (z_local) -> (0, -1, 0)     [-z_local nose points straight UP!]
        p_mat = Matrix(((1.0, 0.0, 0.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)))
        r_g = Matrix((
            (0.0, side, 0.0),
            (0.0, 0.0, -1.0),
            (-side, 0.0, 0.0),
        ))
        rot_b = p_mat @ r_g @ p_mat.transposed()
        mount_em.rotation_mode = 'QUATERNION'
        mount_em.rotation_quaternion = rot_b.to_quaternion()
        link_obj(mount_em, grp)
        set_parent_keep(mount_em, root)

        # Direct mount into the sculpted open foam bay — NO redundant second outer nozzle!
        # Degz Mitras already has its own integrated polycarbonate shroud (Ø86 mm).
        # Precision CNC spacer block bolts Mitras flat 9-hole flange (x = side*(xv+0.04475)) flush to SidePlate inner face (0.1605).
        x_pad = xv + MITRAS_PAD_Y
        x_wall = cfg["side_plate_x"] - 0.0045
        sp_t = max(0.004, x_wall - x_pad)
        sp_xc = side * (x_pad + sp_t * 0.5)
        sp_yc = yv - pad_zc  # since z_local -> -Y_godot
        create_box(f"VertMountSpacer_{tag}", (sp_t + 0.001, min(pad_l, 0.036), pad_w),
                   (sp_xc, sp_yc, pz), mats["alu_dark"], grp, bevel=0.0015, parent=root)

        # 4x M3 stainless through-bolts visible on the outer face of SidePlate mid-arch!
        x_outer = side * (cfg["side_plate_x"] + 0.0043)
        for (dy, dz) in [(-0.0095, -0.0095), (0.0095, -0.0095), (-0.0095, 0.0095), (0.0095, 0.0095)]:
            add_bolt(f"Bolt_VertArch_{tag}_{dy:.4f}_{dz:.4f}",
                     (x_outer, sp_yc + dy, pz + dz),
                     (side, 0.0, 0.0), 0.0028, mats["steel"], grp, parent=root, washer_mat=mats["alu_silver"])

        if m_cache is not None:
            _spawn_mitras_instance(tag, mount_em, spin_dir, m_cache, grp)


def build_main_enclosure(cfg, mats, col, root):
    """4-inch optical acrylic electronics tube, dual-O-ring CNC flanges, dome, gimbal, internals & rear bulkhead."""
    grp = make_col("Electronics_Enclosure_4in", col)
    cy = cfg["tube4_y"]   # 0.022
    r_out = 0.055
    r_in = 0.0495         # 5.5 mm realistic cast acrylic wall thickness
    z_fwd = -0.124
    z_aft = 0.142         # 14 mm further forward so rear bulkhead & cables stay clear of M3/M4 exhaust jets

    # 1) Thick-walled hollow cast acrylic cylinder
    prof_tube = [
        (r_in, z_fwd), (r_out, z_fwd), (r_out, z_aft), (r_in, z_aft),
    ]
    create_lathe("Tube4_Acrylic", prof_tube, (0.0, cy, 0.0), (0.0, 0.0, 1.0),
                 64, mats["acrylic"], grp, parent=root, closed_profile=True, angle_deg=45.0)

    # 2) Front & Rear CNC Machined Aluminum O-Ring Flanges (gunmetal anodized + silver lock ring)
    for z_pos, zdir, ztag in [(z_fwd, -1.0, "Fwd"), (z_aft, 1.0, "Aft")]:
        prof_fl = [
            (0.042, z_pos - zdir * 0.020),
            (r_in - 0.0005, z_pos - zdir * 0.020),
            (r_in - 0.0005, z_pos - zdir * 0.002),
            (0.0605, z_pos - zdir * 0.002),
            (0.0605, z_pos + zdir * 0.014),
            (0.0585, z_pos + zdir * 0.016),
            (0.044 if zdir < 0 else 0.0, z_pos + zdir * 0.016),
            (0.044 if zdir < 0 else 0.0, z_pos - zdir * 0.008),
        ]
        if zdir > 0:
            prof_fl.append((0.0, z_pos - zdir * 0.020))
        create_lathe(f"Tube4_Flange_{ztag}", prof_fl, (0.0, cy, 0.0), (0.0, 0.0, 1.0),
                     56, mats["alu_dark"], grp, parent=root, closed_profile=True)

        # Twin visible Viton orange-red radial O-rings seated inside the acrylic tube wall!
        for oi, oz_off in enumerate([0.008, 0.015]):
            create_lathe(
                f"Tube4_ORing_{ztag}_{oi}",
                [(r_in - 0.0018 + 0.0022 * math.cos(2 * math.pi * k / 12),
                  z_pos - zdir * oz_off + 0.0022 * math.sin(2 * math.pi * k / 12)) for k in range(12)],
                (0.0, cy, 0.0), (0.0, 0.0, 1.0), 48, mats["oring"], grp, parent=root, closed_profile=True, angle_deg=60.0
            )

        # 12x Perimeter M3 Stainless Socket-Head Bolts around flange face
        for bi in range(12):
            a = 2.0 * math.pi * bi / 12.0
            bx = 0.0535 * math.cos(a)
            by = cy + 0.0535 * math.sin(a)
            add_bolt(f"Bolt_Flange4_{ztag}_{bi}", (bx, by, z_pos + zdir * 0.016),
                     (0.0, 0.0, zdir), 0.0028, mats["steel"], grp, parent=root)

    # Front Silver Anodized Dome Retaining Bezel Ring
    prof_bezel = [
        (0.0485, z_fwd - 0.016), (0.0575, z_fwd - 0.016),
        (0.0585, z_fwd - 0.018), (0.0555, z_fwd - 0.023),
        (0.0495, z_fwd - 0.023),
    ]
    create_lathe("Tube4_DomeBezel", prof_bezel, (0.0, cy, 0.0), (0.0, 0.0, 1.0),
                 56, mats["alu_silver"], grp, parent=root, closed_profile=True)

    # 3) Precision Hemispherical Optical Acrylic Front Dome (hollow, 4 mm wall)
    z_dome = z_fwd - 0.018
    r_do = 0.051
    r_di = 0.047
    n_seg = 18
    prof_dome = []
    for i in range(n_seg + 1):
        a = (math.pi * 0.5) * (i / n_seg)  # 0 at equator, pi/2 at apex
        prof_dome.append((r_do * math.cos(a), z_dome - r_do * math.sin(a)))
    for i in range(n_seg, -1, -1):
        a = (math.pi * 0.5) * (i / n_seg)
        prof_dome.append((r_di * math.cos(a), z_dome - r_di * math.sin(a)))
    create_lathe("Tube4_FrontDome", prof_dome, (0.0, cy, 0.0), (0.0, 0.0, 1.0),
                 56, mats["acrylic"], grp, parent=root, closed_profile=True, angle_deg=60.0)

    # 4) Two-Piece Machined Aluminum Saddle Clamps holding 4" tube at z = ±0.078
    for zs, ztag in [(-1.0, "Fwd"), (1.0, "Aft")]:
        cz = zs * 0.078
        prof_cl = [
            (r_out + 0.0005, cz - 0.009), (r_out + 0.0065, cz - 0.009),
            (r_out + 0.0075, cz - 0.007), (r_out + 0.0075, cz + 0.007),
            (r_out + 0.0065, cz + 0.009), (r_out + 0.0005, cz + 0.009),
        ]
        create_lathe(f"Tube4_Clamp_{ztag}", prof_cl, (0.0, cy, 0.0), (0.0, 0.0, 1.0),
                     48, mats["alu_silver"], grp, parent=root, closed_profile=True)
        # Black rubber isolation liner peeking slightly beyond clamp
        prof_lin = [
            (r_out, cz - 0.011), (r_out + 0.0018, cz - 0.011),
            (r_out + 0.0018, cz + 0.011), (r_out, cz + 0.011),
        ]
        create_lathe(f"Tube4_Liner_{ztag}", prof_lin, (0.0, cy, 0.0), (0.0, 0.0, 1.0),
                     48, mats["rubber"], grp, parent=root, closed_profile=True)

    # 5) Detailed Internal Electronics Sled (visible right through clear acrylic!)
    sled_grp = make_col("Internal_Electronics", grp)
    # Main aluminum tray plate & twin slide rods (sized cleanly inside shortened z_aft = 0.142)
    create_box("Tray_Plate", (0.078, 0.0035, 0.214), (0.0, cy - 0.012, 0.008),
               mats["alu_silver"], sled_grp, bevel=0.0008, parent=root)
    for sx in (-0.035, 0.035):
        create_cyl(f"Tray_Rod_{sx:.3f}", 0.0028, 0.222, (sx, cy - 0.018, 0.008),
                   (0.0, 0.0, 1.0), mats["alu_dark"], sled_grp, segs=12, parent=root)
        create_box(f"Tray_Wall_{sx:.3f}", (0.0025, 0.018, 0.192), (sx, cy - 0.002, 0.010),
                   mats["alu_dark"], sled_grp, bevel=0.0006, parent=root)

    # Main PCB stack (Power distribution + Companion computer)
    create_box("PCB_Main", (0.068, 0.003, 0.192), (0.0, cy - 0.006, 0.010),
               mats["pcb"], sled_grp, bevel=0.0005, parent=root)
    create_box("PCB_Upper", (0.058, 0.0028, 0.088), (0.0, cy + 0.010, 0.052),
               mats["pcb"], sled_grp, bevel=0.0005, parent=root)

    # Pixhawk-style CNC anodized aluminum flight controller cube
    create_box("Pixhawk_Cube", (0.044, 0.017, 0.066), (0.0, cy + 0.008, -0.028),
               mats["alu_dark"], sled_grp, bevel=0.0022, parent=root)
    create_box("Pixhawk_Stripe", (0.045, 0.004, 0.058), (0.0, cy + 0.012, -0.028),
               mats["alu_red"], sled_grp, bevel=0.0008, parent=root)

    # Finned copper heatsink on companion board
    for fi in range(7):
        fx = -0.018 + fi * 0.006
        create_box(f"Heatsink_Fin_{fi}", (0.0022, 0.014, 0.044), (fx, cy + 0.020, 0.054),
                   mats["copper"], sled_grp, bevel=0.0004, parent=root)

    # ESC heat-sink modules (6x) lined along lower underside of tray
    for ei in range(3):
        ez = -0.052 + ei * 0.054
        for sx in (-0.019, 0.019):
            create_box(f"ESC_{ei}_{sx:.3f}", (0.022, 0.009, 0.040), (sx, cy - 0.022, ez),
                       mats["alu_dark"], sled_grp, bevel=0.0012, parent=root)
            create_box(f"ESC_Pad_{ei}_{sx:.3f}", (0.016, 0.002, 0.026), (sx, cy - 0.027, ez),
                       mats["gold"], sled_grp, bevel=0.0003, parent=root)

    # Gold pin headers, XT90 power block, cylindrical capacitors & status micro-LEDs
    for gi in range(6):
        create_box(f"GoldPin_{gi}", (0.003, 0.006, 0.003), (-0.026 + gi * 0.0045, cy - 0.001, -0.072),
                   mats["gold"], sled_grp, bevel=0.0002, parent=root)
    create_box("Internal_XT90", (0.016, 0.011, 0.022), (0.018, cy + 0.002, 0.096),
               mats["xt90"], sled_grp, bevel=0.0015, parent=root)
    for ci, cz in enumerate([0.086, 0.098]):
        create_cyl(f"Cap_{ci}", 0.0055, 0.016, (-0.018, cy + 0.004, cz),
                   (0.0, 1.0, 0.0), mats["alu_silver"], sled_grp, segs=16, parent=root)
    create_box("StatusLED_Green", (0.005, 0.004, 0.005), (0.014, cy + 0.018, -0.048),
               mats["led_green"], sled_grp, bevel=0.0005, parent=root)
    create_box("StatusLED_Amber", (0.005, 0.004, 0.005), (-0.014, cy + 0.018, -0.048),
               mats["led_amber"], sled_grp, bevel=0.0005, parent=root)

    # 6) Front 2-Axis CNC Tilt Camera Gimbal inside the dome (own pivot node for Godot!)
    cam_piv = add_empty("CameraGimbal", (0.0, cy, z_fwd - 0.014), (-4.0, 0.0, 0.0), 0.018, grp, parent=root, display_type='PLAIN_AXES')
    # U-bracket arms
    for sx in (-0.024, 0.024):
        create_box(f"CamArm_{sx:.3f}", (0.004, 0.022, 0.026), (sx, cy, z_fwd - 0.008),
                   mats["alu_silver"], grp, bevel=0.0008, parent=cam_piv)
    create_box("CamBody", (0.036, 0.034, 0.026), (0.0, cy, z_fwd - 0.012),
               mats["alu_dark"], grp, bevel=0.0025, parent=cam_piv)
    # Multi-step anodized wide-angle lens barrel + AR-coated optical element
    prof_lens = [
        (0.0, 0.0), (0.0155, 0.0), (0.0155, 0.010), (0.0138, 0.012),
        (0.0138, 0.019), (0.0150, 0.021), (0.0142, 0.023), (0.0112, 0.023),
        (0.0112, 0.018), (0.0, 0.018),
    ]
    create_lathe("CamLens_Barrel", prof_lens, (0.0, cy, z_fwd - 0.024), (0.0, 0.0, -1.0),
                 36, mats["alu_dark"], grp, parent=cam_piv, closed_profile=False)
    create_cyl("CamLens_Ring", 0.0152, 0.0025, (0.0, cy, z_fwd - 0.044), (0.0, 0.0, 1.0),
               mats["alu_red"], grp, segs=32, bevel=0.0005, parent=cam_piv)
    create_cyl("CamLens_Glass", 0.0112, 0.004, (0.0, cy, z_fwd - 0.043), (0.0, 0.0, 1.0),
               mats["lens"], grp, segs=32, bevel=0.001, parent=cam_piv)

    # 7) Rear 4" Bulkhead WetLink Cable Penetrators + Blank Plugs + Knurled Red PRV + Tether Gland
    # 8 perimeter ports: 0=M5, 1=M1, 2=M2, 3=M6, 4=M4, 5=Blank(DVL), 6=Blank(Sonar), 7=M3 — zero empty open rubber boots!
    z_bk = z_aft + 0.016
    blank_indices = {5, 6}
    for pi in range(8):
        a = 2.0 * math.pi * pi / 8.0 + math.pi / 8.0
        px = 0.029 * math.cos(a)
        py = cy + 0.029 * math.sin(a)
        if pi in blank_indices:
            # Machined anodized aluminum blanking plug for unused optional accessory ports
            create_cyl(f"Penetrator4_Blank_{pi}", 0.0064, 0.006, (px, py, z_bk + 0.003),
                       (0.0, 0.0, 1.0), mats["alu_dark"], grp, segs=6, bevel=0.0008, parent=root)
            create_cyl(f"Penetrator4_BlankCap_{pi}", 0.0042, 0.0025, (px, py, z_bk + 0.0068),
                       (0.0, 0.0, 1.0), mats["alu_silver"], grp, segs=16, bevel=0.0005, parent=root)
        else:
            create_cyl(f"Penetrator4_Nut_{pi}", 0.0066, 0.008, (px, py, z_bk + 0.004),
                       (0.0, 0.0, 1.0), mats["alu_silver"] if pi % 2 == 0 else mats["alu_dark"],
                       grp, segs=6, bevel=0.0008, parent=root)
            prof_boot = [
                (0.0, 0.0), (0.0050, 0.0), (0.0046, 0.006),
                (0.0034, 0.015), (0.0029, 0.021), (0.0, 0.021),
            ]
            create_lathe(f"Penetrator4_Boot_{pi}", prof_boot, (px, py, z_bk + 0.008),
                         (0.0, 0.0, 1.0), 16, mats["rubber"], grp, parent=root, closed_profile=False)

    # Center-left Red Anodized Knurled Pressure Relief Valve (PRV)
    create_cyl("PRV_Base", 0.0082, 0.008, (-0.011, cy + 0.008, z_bk + 0.004),
               (0.0, 0.0, 1.0), mats["alu_silver"], grp, segs=6, bevel=0.001, parent=root)
    create_cyl("PRV_Cap", 0.0076, 0.010, (-0.011, cy + 0.008, z_bk + 0.012),
               (0.0, 0.0, 1.0), mats["alu_red"], grp, segs=18, bevel=0.0014, parent=root)
    # Center-right Tether Penetrator (connects via curved tether pigtail straight up into TetherGantry_Base!)
    create_cyl("Penetrator4_Tether", 0.0084, 0.010, (0.010, cy + 0.009, z_bk + 0.005),
               (0.0, 0.0, 1.0), mats["alu_silver"], grp, segs=6, bevel=0.001, parent=root)
    # Center-bottom Main Power Penetrator (connects down to 3" battery tube)
    create_cyl("Penetrator4_MainPwr", 0.0088, 0.011, (0.0, cy - 0.012, z_bk + 0.0055),
               (0.0, 0.0, 1.0), mats["alu_silver"], grp, segs=6, bevel=0.001, parent=root)


def build_battery_enclosure(cfg, mats, col, root):
    """3-inch lower battery tube, CNC end-caps, O-rings, 4S LiPo pack inside, saddle cradles."""
    grp = make_col("Battery_Enclosure_3in", col)
    cy = cfg["tube3_y"]   # -0.084
    r_out = 0.038
    r_in = 0.0335
    z_fwd = -0.106
    z_aft = 0.126         # 14 mm further forward to stay cleanly inside stern bay away from M3/M4 jets

    # Clear/smoked acrylic battery cylinder
    prof = [(r_in, z_fwd), (r_out, z_fwd), (r_out, z_aft), (r_in, z_aft)]
    create_lathe("Tube3_Acrylic", prof, (0.0, cy, 0.0), (0.0, 0.0, 1.0),
                 52, mats["acrylic"], grp, parent=root, closed_profile=True)

    # Front & Rear Machined Aluminum End-Caps + O-rings + Bolts
    for z_pos, zdir, ztag in [(z_fwd, -1.0, "Fwd"), (z_aft, 1.0, "Aft")]:
        prof_cap = [
            (0.0, z_pos - zdir * 0.014),
            (r_in - 0.0004, z_pos - zdir * 0.014),
            (r_in - 0.0004, z_pos - zdir * 0.002),
            (0.042, z_pos - zdir * 0.002),
            (0.042, z_pos + zdir * 0.011),
            (0.038, z_pos + zdir * 0.014),
            (0.0, z_pos + zdir * 0.014),
        ]
        create_lathe(f"Tube3_Cap_{ztag}", prof_cap, (0.0, cy, 0.0), (0.0, 0.0, 1.0),
                     48, mats["alu_dark"], grp, parent=root, closed_profile=True)
        create_lathe(
            f"Tube3_ORing_{ztag}",
            [(r_in - 0.0014 + 0.0018 * math.cos(2 * math.pi * k / 10),
              z_pos - zdir * 0.008 + 0.0018 * math.sin(2 * math.pi * k / 10)) for k in range(10)],
            (0.0, cy, 0.0), (0.0, 0.0, 1.0), 40, mats["oring"], grp, parent=root, closed_profile=True, angle_deg=60.0
        )
        for bi in range(8):
            a = 2.0 * math.pi * bi / 8.0 + math.pi / 8.0
            add_bolt(f"Bolt_Cap3_{ztag}_{bi}", (0.034 * math.cos(a), cy + 0.034 * math.sin(a), z_pos + zdir * 0.014),
                     (0.0, 0.0, zdir), 0.0025, mats["steel"], grp, parent=root)

    # Front silver machined center cap medallion
    create_cyl("Tube3_FrontMedallion", 0.022, 0.004, (0.0, cy, z_fwd - 0.015),
               (0.0, 0.0, 1.0), mats["alu_silver"], grp, segs=32, bevel=0.001, parent=root)

    # Internal 4S 18Ah LiPo Battery Pack (visible through acrylic)
    create_box("LiPo_Pack", (0.044, 0.040, 0.160), (0.0, cy, 0.006),
               mats["battery"], grp, bevel=0.005, segs=3, parent=root)
    for zs, ztag in [(-1.0, "Fwd"), (1.0, "Aft")]:
        create_box(f"LiPo_Bracket_{ztag}", (0.047, 0.043, 0.014), (0.0, cy, 0.006 + zs * 0.075),
                   mats["alu_silver"], grp, bevel=0.002, parent=root)
    create_box("LiPo_XT90", (0.016, 0.011, 0.020), (0.0, cy + 0.006, 0.098),
               mats["xt90"], grp, bevel=0.0015, parent=root)
    create_box("LiPo_Label", (0.045, 0.010, 0.064), (0.0, cy + 0.004, 0.000),
               mats["alu_dark"], grp, bevel=0.0004, parent=root)

    # Twin CNC Band Clamps holding 3" tube at z = ±0.078
    for zs, ztag in [(-1.0, "Fwd"), (1.0, "Aft")]:
        cz = zs * 0.078
        prof_cl = [
            (r_out + 0.0004, cz - 0.008), (r_out + 0.0048, cz - 0.008),
            (r_out + 0.0048, cz + 0.008), (r_out + 0.0004, cz + 0.008),
        ]
        create_lathe(f"Tube3_Clamp_{ztag}", prof_cl, (0.0, cy, 0.0), (0.0, 0.0, 1.0),
                     44, mats["alu_silver"], grp, parent=root, closed_profile=True)

    # Rear power penetrator + knurled vent plug
    create_cyl("Tube3_MainPen", 0.0085, 0.010, (0.0, cy + 0.008, z_aft + 0.018),
               (0.0, 0.0, 1.0), mats["alu_silver"], grp, segs=6, bevel=0.001, parent=root)
    create_cyl("Tube3_VentPlug", 0.0065, 0.008, (0.0, cy - 0.014, z_aft + 0.017),
               (0.0, 0.0, 1.0), mats["alu_red"], grp, segs=16, bevel=0.001, parent=root)


def build_cables_and_tether(cfg, mats, col, root):
    """Neatly routed Bezier subsea cables — every cable exits a real WetLink boot, threads through bulkhead cutouts, and terminates at its motor/gantry."""
    grp = make_col("Cabling_And_Tether", col)
    cy4 = cfg["tube4_y"]
    cy3 = cfg["tube3_y"]
    z_bk4 = 0.142 + 0.016       # rear face of 4" bulkhead flange (0.158)
    z_boot = z_bk4 + 0.026      # tip of tapered rubber penetrator boot (0.184)
    z_bk3 = 0.126 + 0.018       # rear face of 3" power penetrator (0.144)

    # 1) Thick armored power umbilical looping from 3" battery tube up into 4" bulkhead
    pwr_pts = [
        (0.0, cy3 + 0.008, z_bk3 + 0.004),
        (0.0, cy3 + 0.004, z_bk3 + 0.036),
        (0.0, (cy3 + cy4) * 0.5, z_bk4 + 0.038),
        (0.0, cy4 - 0.014, z_bk4 + 0.032),
        (0.0, cy4 - 0.012, z_bk4 + 0.010),
    ]
    create_cable("Cable_BatteryUmbilical", pwr_pts, 0.0050, mats["rubber"], grp, parent=root)

    # 2) Tether internal pigtail connecting Penetrator4_Tether cleanly up into TetherGantry_Base!
    teth_in_pts = [
        (0.010, cy4 + 0.009, z_bk4 + 0.009),
        (0.012, cy4 + 0.024, z_bk4 + 0.030),
        (0.006, 0.068, z_bk4 + 0.038),
        (0.0, 0.076, 0.194),
    ]
    create_cable("Cable_TetherPigtail", teth_in_pts, 0.0044, mats["rubber"], grp, parent=root)

    # 3) 6x Subsea thruster cables matching perimeter penetrators 0,1,2,3,4,7
    #    (5 & 6 are machined blanking plugs!)
    hx, hy, hz = cfg["horiz_x"], cfg["horiz_y"], cfg["horiz_z"]
    sx_in = cfg["side_plate_x"] - 0.014
    yv = cfg["vert_y"]
    cable_routes = [
        # M3_RR (port 7: +0.027, cy4-0.011) -> routes to rear-right Mitras mount/stator exit
        ("Cable_M3_RR", [(0.027, cy4 - 0.011, z_boot), (0.068, 0.020, 0.192), (0.118, 0.044, 0.184), (hx - 0.002, 0.032, hz + 0.002)]),
        # M4_RL (port 4: -0.027, cy4-0.011)
        ("Cable_M4_RL", [(-0.027, cy4 - 0.011, z_boot), (-0.068, 0.020, 0.192), (-0.118, 0.044, 0.184), (-hx + 0.002, 0.032, hz + 0.002)]),
        # M5_VR (port 0: +0.027, cy4+0.011) -> threads along outer bulkhead cutout to M5 outer mounting spacer!
        ("Cable_M5_VR", [(0.027, cy4 + 0.011, z_boot), (0.078, 0.034, 0.178), (0.136, 0.034, 0.078), (sx_in, yv - 0.004, 0.022)]),
        # M6_VL (port 3: -0.027, cy4+0.011)
        ("Cable_M6_VL", [(-0.027, cy4 + 0.011, z_boot), (-0.078, 0.034, 0.178), (-0.136, 0.034, 0.078), (-sx_in, yv - 0.004, 0.022)]),
        # M1_FR (port 1: +0.011, cy4+0.027) -> threads through bulkhead wing cutouts and hugs inner SidePlate (x=±0.156) outside M5/M6 downwash!
        ("Cable_M1_FR", [(0.011, cy4 + 0.027, z_boot), (0.068, 0.048, 0.162), (0.136, 0.026, 0.078), (0.155, 0.028, 0.0), (0.136, 0.028, -0.078), (hx - 0.004, 0.036, -hz + 0.008)]),
        # M2_FL (port 2: -0.011, cy4+0.027)
        ("Cable_M2_FL", [(-0.011, cy4 + 0.027, z_boot), (-0.068, 0.048, 0.162), (-0.136, 0.026, 0.078), (-0.155, 0.028, 0.0), (-0.136, 0.028, -0.078), (-hx + 0.004, 0.036, -hz + 0.008)]),
    ]
    for cname, pts in cable_routes:
        create_cable(cname, pts, 0.0029, mats["rubber"], grp, parent=root)

    # 3) Rear CNC Tether Strain-Relief Gantry & Stainless Thimble + Bend Restrictor (own node!)
    teth_piv = add_empty("TetherAnchor", (0.0, 0.078, 0.222), (0.0, 0.0, 0.0), 0.020, grp, parent=root, display_type='PLAIN_AXES')
    create_box("TetherGantry_Base", (0.044, 0.018, 0.028), (0.0, 0.076, 0.204),
               mats["alu_dark"], grp, bevel=0.0025, parent=teth_piv)
    for sx in (-0.015, 0.015):
        add_bolt(f"Bolt_Tether_{sx:.3f}", (sx, 0.085, 0.204), (0.0, 1.0, 0.0),
                 0.003, mats["steel"], grp, parent=teth_piv, washer_mat=mats["alu_red"])
    # Molded stepped strain-relief cone pointing aft
    prof_cone = [
        (0.0, 0.0), (0.0105, 0.0), (0.0105, 0.006), (0.0088, 0.012),
        (0.0078, 0.018), (0.0066, 0.024), (0.0056, 0.030), (0.0, 0.030),
    ]
    create_lathe("Tether_BendRestrictor", prof_cone, (0.0, 0.076, 0.216), (0.0, 0.0, 1.0),
                 22, mats["rubber"], grp, parent=teth_piv, closed_profile=False)
    create_cyl("Tether_Collar", 0.0112, 0.006, (0.0, 0.076, 0.216), (0.0, 0.0, 1.0),
               mats["alu_silver"], grp, segs=22, bevel=0.001, parent=teth_piv)


def build_lumen_lights(cfg, mats, col, root):
    """2x CNC-finned front Lumen subsea LED spotlight pods clamped directly onto BowGuard_UpperBar."""
    grp = make_col("Lumen_LED_Pods", col)
    lights = [
        ("Lumen_LED_L", (-0.088, 0.056, -0.224), (-6.0, 7.0, 0.0)),
        ("Lumen_LED_R", (0.088, 0.056, -0.224), (-6.0, -7.0, 0.0)),
    ]
    for lname, pos, rot in lights:
        piv = add_empty(lname, pos, rot, 0.018, grp, parent=root, display_type='PLAIN_AXES')
        px, py, pz = pos
        side = 1.0 if px > 0 else -1.0
        # Real machined split-collar clamp wrapping BowGuard_UpperBar tangentially (at y=0.081, z=-0.231, r=0.0072)!
        create_cyl(f"{lname}_BarClamp", 0.0108, 0.018, (px, 0.0805, -0.231),
                   (0.99, -0.08 * side, 0.08 * side), mats["alu_silver"], grp, segs=22, bevel=0.0014, parent=root)
        add_bolt(f"Bolt_{lname}_Clamp", (px, 0.0916, -0.231), (0.0, 1.0, 0.0),
                 0.0024, mats["steel"], grp, parent=root)
        # C-yoke aluminum bracket dropping cleanly from the bar clamp to the LED barrel pivot
        create_box(f"{lname}_YokeTop", (0.042, 0.005, 0.014), (px, py + 0.018, pz + 0.001),
                   mats["alu_silver"], grp, bevel=0.001, parent=root)
        for sx in (-0.019, 0.019):
            create_box(f"{lname}_YokeArm_{sx:.3f}", (0.004, 0.020, 0.011), (px + sx, py + 0.008, pz + 0.001),
                       mats["alu_silver"], grp, bevel=0.0008, parent=root)
            add_bolt(f"Bolt_{lname}_Yoke_{sx:.3f}", (px + sx + (0.002 if sx > 0 else -0.002), py, pz + 0.001),
                     (1.0 if sx > 0 else -1.0, 0.0, 0.0), 0.0025, mats["steel"], grp, parent=root)

        # Finned CNC LED barrel (revolved profile along local -Z forward, directly in piv-local coords!)
        prof = [(0.0, 0.0), (0.016, 0.0), (0.018, 0.004)]
        z_cur = 0.004
        for _ in range(6):
            prof.extend([(0.018, z_cur), (0.018, z_cur + 0.0022), (0.0148, z_cur + 0.0022), (0.0148, z_cur + 0.0048)])
            z_cur += 0.0048
        prof.extend([(0.0195, z_cur), (0.0195, z_cur + 0.009), (0.018, z_cur + 0.011),
                     (0.014, z_cur + 0.011), (0.013, z_cur + 0.007), (0.0, z_cur + 0.007)])
        barrel = create_lathe(f"{lname}_Barrel", prof, (0.0, 0.0, 0.018), (0.0, 0.0, -1.0),
                              36, mats["alu_dark"], grp, parent=None, closed_profile=False)
        barrel.parent = piv

        # HOLLOW machined silver front bezel ring + parabolic reflector + glowing emitter + clear glass lens!
        prof_bez = [
            (0.0138, 0.0), (0.0200, 0.0), (0.0200, 0.0045),
            (0.0184, 0.0068), (0.0148, 0.0068), (0.0138, 0.0042),
        ]
        bezel = create_lathe(f"{lname}_Bezel", prof_bez, (0.0, 0.0, -0.022), (0.0, 0.0, -1.0),
                             36, mats["alu_silver"], grp, parent=None, closed_profile=True)
        bezel.parent = piv
        prof_ref = [
            (0.0060, 0.0), (0.0074, 0.0), (0.0142, 0.0052), (0.0134, 0.0058),
        ]
        refl = create_lathe(f"{lname}_Reflector", prof_ref, (0.0, 0.0, -0.0220), (0.0, 0.0, -1.0),
                            32, mats["alu_silver"], grp, parent=None, closed_profile=True)
        refl.parent = piv
        emitter = create_cyl(f"{lname}_Emitter", 0.0068, 0.0022, (0.0, 0.0, -0.0226), (0.0, 0.0, 1.0),
                             mats["led_white"], grp, segs=24, bevel=0.0004, parent=None)
        emitter.parent = piv
        glass = create_cyl(f"{lname}_Glass", 0.0146, 0.0016, (0.0, 0.0, -0.0276), (0.0, 0.0, 1.0),
                           mats["acrylic"], grp, segs=32, bevel=0.0003, parent=None)
        glass.parent = piv
        for bi in range(4):
            a = bi * math.pi * 0.5 + math.pi * 0.25
            b_obj = add_bolt(f"Bolt_{lname}_Bez_{bi}",
                             (0.0168 * math.cos(a), 0.0168 * math.sin(a), -0.0287),
                             (0.0, 0.0, -1.0), 0.0014, mats["steel"], grp, parent=None)
            b_obj.parent = piv

        # Short LED power pigtail curving back into front upper deck
        create_cable(f"{lname}_Cable", [
            (px, py + 0.002, pz + 0.018),
            (px, py + 0.012, pz + 0.036),
            (px * 0.88, 0.070, pz + 0.056),
        ], 0.0024, mats["rubber"], grp, parent=root)


def build_ballast_and_payload_pads(cfg, mats, col, root):
    """Modular chamfered lead ballast bricks bolted to inner skid rails + open-bay front gripper clamp & rear DVL pad."""
    grp = make_col("Ballast_And_PayloadPads", col)
    sx_b = cfg["side_plate_x"] - 0.014

    for side, stag in [(-1.0, "L"), (1.0, "R")]:
        for zs, ztag in [(-1.0, "F"), (1.0, "A")]:
            bx = side * sx_b
            by = -0.118
            bz = zs * 0.034   # cleanly clear of Standoff_MidBot at z = ±0.078!
            create_box(f"Ballast_{ztag}{stag}", (0.018, 0.016, 0.042),
                       (bx, by, bz), mats["lead"], grp, bevel=0.0025, parent=root)
            for dz in (-0.012, 0.012):
                add_bolt(f"Bolt_Ballast_{ztag}{stag}_{dz:.3f}", (bx, by - 0.008, bz + dz),
                         (0.0, -1.0, 0.0), 0.0028, mats["steel"], grp, parent=root)

    # Empty Front Gripper Quick-Release Clamp mounted directly on front Crossbar_FwdBot (unobstructed forward bay!)
    create_box("GripperMount_Base", (0.052, 0.018, 0.028), (0.0, -0.112, -0.184),
               mats["alu_silver"], grp, bevel=0.0020, parent=root)
    for sx in (-0.018, 0.018):
        for sz in (-0.008, 0.008):
            add_bolt(f"Bolt_Grip_{sx:.3f}_{sz:.3f}", (sx, -0.103, -0.184 + sz),
                     (0.0, 1.0, 0.0), 0.0026, mats["steel"], grp, parent=root)

    # Empty Rear DVL-A50 Blanking Mount Pad (at z = +0.145, flush on underside of BellyPlate)
    create_box("DVLMount_Pad", (0.060, 0.006, 0.054), (0.0, -0.132, 0.145),
               mats["alu_dark"], grp, bevel=0.0014, parent=root)
    for sx in (-0.022, 0.022):
        for sz in (-0.019, 0.019):
            add_bolt(f"Bolt_DVL_{sx:.3f}_{sz:.3f}", (sx, -0.135, 0.145 + sz),
                     (0.0, -1.0, 0.0), 0.0026, mats["steel"], grp, parent=root)


# ---------------------------------------------------------------------------
# Studio Lighting, Cyclorama & Rendering
# ---------------------------------------------------------------------------
def build_studio(floor_y_g, mats):
    studio = make_col("Studio")
    fz = floor_y_g  # Blender Z == Godot Y

    # Seamless dark-slate matte-satin product studio cyclorama
    bm = bmesh.new()
    w = 3.2
    pts_yz = [
        (-1.8, fz),
        (0.55, fz),
    ]
    r_cove = 0.75
    for i in range(1, 17):
        a = -math.pi * 0.5 + (math.pi * 0.5) * (i / 16)
        pts_yz.append((0.55 + r_cove * math.cos(a), fz + r_cove + r_cove * math.sin(a)))
    pts_yz.append((0.55 + r_cove, fz + r_cove + 1.6))

    # Build wide disc-like floor so 360-degree cameras all see clean seamless studio
    bmesh.ops.create_circle(bm, cap_ends=True, radius=3.5, segments=64)
    for v in bm.verts:
        v.co.z = fz
    mesh = bpy.data.meshes.new("StudioFloor")
    bm.to_mesh(mesh)
    bm.free()
    floor = bpy.data.objects.new("StudioFloor", mesh)
    fmat = _make_pbr("Studio_FloorMat", (0.014, 0.018, 0.025),
                     metallic=0.0, roughness=0.34, coat=0.18, coat_rough=0.20,
                     bevel_r=0.0, ao_strength=0.0)
    set_mat(floor, fmat)
    link_obj(floor, studio)

    # Dark subtle maritime-slate gradient world
    world = bpy.data.worlds.new("StudioWorld")
    bpy.context.scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputWorld')
    bg = nt.nodes.new('ShaderNodeBackground')
    tc = nt.nodes.new('ShaderNodeTexCoord')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    cr = nt.nodes.new('ShaderNodeValToRGB')
    cr.color_ramp.elements[0].position = 0.0
    cr.color_ramp.elements[0].color = (0.008, 0.013, 0.022, 1.0)
    cr.color_ramp.elements[1].position = 0.65
    cr.color_ramp.elements[1].color = (0.028, 0.048, 0.072, 1.0)
    nt.links.new(tc.outputs['Generated'], sep.inputs['Vector'])
    nt.links.new(sep.outputs['Z'], cr.inputs['Fac'])
    nt.links.new(cr.outputs['Color'], bg.inputs['Color'])
    bg.inputs['Strength'].default_value = 0.42
    nt.links.new(bg.outputs['Background'], out.inputs['Surface'])

    def add_area(name, pos_g, target_g, energy, color, size_x, size_y=None):
        ld = bpy.data.lights.new(name, 'AREA')
        ld.energy = energy
        ld.color = color
        if size_y is None:
            ld.shape = 'DISK'
            ld.size = size_x
        else:
            ld.shape = 'RECTANGLE'
            ld.size = size_x
            ld.size_y = size_y
        if hasattr(ld, 'spread'):
            ld.spread = math.radians(82.0)
        lo = bpy.data.objects.new(name, ld)
        lo.location = g2b(pos_g)
        direction = g2b(target_g) - lo.location
        lo.rotation_mode = 'QUATERNION'
        lo.rotation_quaternion = direction.to_track_quat('-Z', 'Y')
        link_obj(lo, studio)
        return lo

    # 5-point calibrated aerospace product studio lighting (balanced for AgX)
    add_area("KeyLight", (0.85, 0.88, -0.85), (0.0, 0.01, 0.0), 11.5, (1.0, 0.96, 0.91), 0.90, 0.60)
    add_area("FillLight", (-0.95, 0.45, -0.68), (0.0, 0.0, 0.0), 4.6, (0.82, 0.93, 1.0), 1.10, 0.70)
    add_area("RimLight_Cyan", (-0.72, 0.72, 0.94), (0.0, 0.02, 0.0), 13.5, (0.45, 0.84, 1.0), 0.95, 0.30)
    add_area("RimLight_WarmRear", (0.80, 0.50, 0.88), (0.0, 0.0, 0.0), 6.2, (1.0, 0.92, 0.82), 0.75, 0.45)
    add_area("TopStrip", (0.0, 1.18, -0.04), (0.0, 0.06, 0.0), 7.2, (0.95, 0.98, 1.0), 0.24, 1.25)
    return studio


def configure_cycles(scene, samples=64, res_x=1440, res_y=900):
    scene.render.engine = 'CYCLES'
    prefs = bpy.context.preferences.addons['cycles'].preferences
    device_set = False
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
                device_set = True
                break
        except Exception as exc:
            print(f"[WARN] Cycles {backend} unavailable: {exc}")
    if not device_set:
        scene.cycles.device = 'CPU'
        print("[INFO] Cycles backend: CPU")

    scene.cycles.samples = samples
    scene.cycles.use_adaptive_sampling = True
    scene.cycles.adaptive_threshold = 0.02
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

    scene.render.resolution_x = res_x
    scene.render.resolution_y = res_y
    scene.render.resolution_percentage = 100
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


def render_views(scene, studio_col, out_dir, prefix="kobra6"):
    os.makedirs(out_dir, exist_ok=True)
    views = [
        (f"{prefix}_hero_front.png", (0.68, 0.25, -0.92), (0.0, 0.008, -0.010), 48.0, 1600, 1000),
        (f"{prefix}_hero_rear.png", (-0.76, 0.30, 0.84), (0.0, 0.008, 0.008), 46.0, 1600, 1000),
        (f"{prefix}_side_profile.png", (1.32, 0.025, 0.0), (0.0, 0.010, 0.0), 68.0, 1600, 900),
        (f"{prefix}_top_34.png", (-0.48, 0.90, -0.64), (0.0, 0.012, 0.0), 46.0, 1600, 1000),
        (f"{prefix}_closeup_mitras.png", (0.42, 0.08, -0.44), (0.115, 0.002, -0.155), 62.0, 1400, 960),
    ]
    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    link_obj(cam_obj, studio_col)
    scene.camera = cam_obj

    for fname, pos_g, tgt_g, lens_mm, rx, ry in views:
        cam_data.lens = lens_mm
        cam_obj.location = g2b(pos_g)
        direction = g2b(tgt_g) - cam_obj.location
        cam_obj.rotation_mode = 'QUATERNION'
        cam_obj.rotation_quaternion = direction.to_track_quat('-Z', 'Y')
        scene.render.resolution_x = rx
        scene.render.resolution_y = ry
        out_path = os.path.join(out_dir, fname)
        scene.render.filepath = out_path
        print(f"[RENDER] {fname} ({rx}x{ry})...")
        bpy.ops.render.render(write_still=True)


def export_glb(rov_col, out_glb):
    bpy.ops.object.select_all(action='DESELECT')

    def sel_col(c):
        for o in c.objects:
            o.select_set(True)
        for ch in c.children:
            sel_col(ch)

    sel_col(rov_col)
    os.makedirs(os.path.dirname(out_glb), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=out_glb,
        export_format='GLB',
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_normals=True,
        export_materials='EXPORT',
    )
    print(f"[EXPORT] {out_glb} ({os.path.getsize(out_glb) / 1024:.1f} KB)")


def count_stats(rov_col):
    objs = 0
    tris = 0
    deps = bpy.context.evaluated_depsgraph_get()

    def walk(c):
        nonlocal objs, tris
        for o in c.objects:
            if o.type == 'MESH':
                objs += 1
                eo = o.evaluated_get(deps)
                m = eo.to_mesh()
                m.calc_loop_triangles()
                tris += len(m.loop_triangles)
                eo.to_mesh_clear()
        for ch in c.children:
            walk(ch)

    walk(rov_col)
    return objs, tris


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--variant", default="std", choices=["std", "heavy"])
    ap.add_argument("--out-dir", default=os.path.join(os.path.dirname(__file__), "out"))
    ap.add_argument("--samples", type=int, default=64)
    ap.add_argument("--prop-color", default="blue", choices=["blue", "black", "red", "yellow"])
    ap.add_argument("--mitras-dir", default=os.path.join(os.path.dirname(__file__), "out", "mitras_parts"))
    ap.add_argument("--no-mitras", action="store_true")
    ap.add_argument("--no-render", action="store_true")
    args = ap.parse_args(argv)

    use_mitras = (not args.no_mitras) and os.path.isfile(os.path.join(args.mitras_dir, "manifest.json"))

    cfg = {
        "variant": args.variant,
        "side_plate_x": 0.165 if args.variant == "std" else 0.198,
        "skid_y_bot": -0.136,
        "tube4_y": 0.022,
        "tube3_y": -0.082,
        "horiz_x": 0.144 if args.variant == "std" else 0.176,
        "horiz_y": -0.015,
        "horiz_z": 0.170,
        "vert_x": 0.107 if args.variant == "std" else 0.128,
        "vert_y": 0.094,
    }

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    mats = create_materials(prop_color=args.prop_color)

    rov_col = make_col("KOBRA6_Mitras" if use_mitras else "KOBRA6_Hull")
    root = add_empty("KOBRA6_Root", (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), 0.05, rov_col, display_type='PLAIN_AXES')

    build_side_frames(cfg, mats, rov_col, root)
    build_foam_fairing(cfg, mats, rov_col, root)
    build_thruster_mounts(cfg, mats, rov_col, root, mitras_dir=args.mitras_dir if use_mitras else None)
    build_main_enclosure(cfg, mats, rov_col, root)
    build_battery_enclosure(cfg, mats, rov_col, root)
    build_cables_and_tether(cfg, mats, rov_col, root)
    build_lumen_lights(cfg, mats, rov_col, root)
    build_ballast_and_payload_pads(cfg, mats, rov_col, root)
    if args.variant == "std":
        _sd = os.path.dirname(os.path.abspath(__file__))
        if _sd not in sys.path:
            sys.path.insert(0, _sd)
        import rov_common as _rc
        import rov_mounts as _rm
        _rc.clear_caches()
        _rm.add_rov_hardpoints("kobra6_mitras_std", mats, rov_col, root)
    bpy.context.view_layer.update()

    n_objs, n_tris = count_stats(rov_col)
    stem = f"kobra6_mitras_{args.variant}" if use_mitras else f"kobra6_hull_{args.variant}"
    print(f"[STATS] {stem}: {n_objs} mesh objects, {n_tris:,} evaluated triangles (instanced)")

    os.makedirs(args.out_dir, exist_ok=True)
    glb_path = os.path.join(args.out_dir, f"{stem}.glb")
    export_glb(rov_col, glb_path)

    studio_col = build_studio(cfg["skid_y_bot"] - 0.001, mats)
    configure_cycles(scene, samples=args.samples)

    blend_path = os.path.join(args.out_dir, f"{stem}.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print(f"[SAVE] {blend_path}")

    if not args.no_render:
        render_dir = os.path.join(args.out_dir, "renders_mitras" if use_mitras else "renders")
        render_views(scene, studio_col, render_dir, prefix="kobra6_mitras" if use_mitras else "kobra6")


if __name__ == "__main__":
    main()
