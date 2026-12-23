#!/usr/bin/env python3
"""
Shared Blender 5.3+ environment builder utilities for ROVLab underwater maps.

Strictly isolated inside tools/blender/ (behind .gdignore).
Key design rules:
  1. Coordinate convention: all callers pass Godot 3D meters (+X right, +Y up, -Z fwd).
     g2b((x, y, z)) -> (x, -z, y) matches Blender's glTF 2.0 export_yup=True.
  2. 100% glTF-2.0-native PBR materials: uses vectorized numpy to synthesize seamlessly
     tileable albedo (sRGB), roughness (Non-Color), and tangent-space normal (Non-Color)
     PNG textures packed directly into .blend/.glb — ZERO dropped Cycles nodes, so
     Godot 4.3 renders exact colors, tiling details, and roughness!
  3. All geometry receives clean world-scale box-projected UVs automatically.
  4. PreviewOnly collection (lights, water plane, camera, real ROV scale references)
     is kept strictly separate and excluded from exported .glb files.
"""

import json
import math
import os
import random
import bpy
import bmesh
import numpy as np
from mathutils import Vector, Matrix, Euler

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
OUT_ROOT = os.path.join(SCRIPT_DIR, "out")
ENV_OUT_DIR = os.path.join(OUT_ROOT, "environments")
TEX_DIR = os.path.join(ENV_OUT_DIR, "textures")
MANIFEST_PATH = os.path.join(ENV_OUT_DIR, "environments_manifest.json")

# ---------------------------------------------------------------------------
# Coordinate & Hierarchy Helpers (Godot -> Blender)
# ---------------------------------------------------------------------------
P_G2B = Matrix(((1.0, 0.0, 0.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)))


def g2b(pt):
    return Vector((float(pt[0]), -float(pt[2]), float(pt[1])))


def b2g(pt):
    return (round(float(pt[0]), 4), round(float(pt[2]), 4), round(-float(pt[1]), 4))


def grot_to_bmat(rot_deg_g):
    """Exact Godot intrinsic Y-X-Z (yaw -> local pitch -> local roll) = R_y @ R_x @ R_z."""
    rx, ry, rz = (math.radians(a) for a in rot_deg_g)
    r_g = Matrix.Rotation(ry, 3, 'Y') @ Matrix.Rotation(rx, 3, 'X') @ Matrix.Rotation(rz, 3, 'Z')
    return P_G2B @ r_g @ P_G2B.transposed()


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = 'METRIC'
    scene.unit_settings.scale_length = 1.0
    return scene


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


def add_empty(name, pos_g, col, parent=None, rot_deg_g=(0.0, 0.0, 0.0), size=0.25):
    obj = bpy.data.objects.new(name, None)
    obj.empty_display_type = 'ARROWS'
    obj.empty_display_size = size
    obj.location = g2b(pos_g)
    obj.rotation_mode = 'QUATERNION'
    obj.rotation_quaternion = grot_to_bmat(rot_deg_g).to_quaternion()
    link_obj(obj, col)
    if parent is not None:
        set_parent_keep(obj, parent)
    return obj


def set_mat(obj, mat, slot=0):
    while len(obj.data.materials) <= slot:
        obj.data.materials.append(None)
    obj.data.materials[slot] = mat


def apply_box_uv(bm, scale=0.5):
    """Assigns clean world-scale triplanar/box UVs to all loops in a bmesh."""
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                u, v = co.x * scale, co.y * scale
            elif ax >= ay:
                u, v = co.y * scale, co.z * scale
            else:
                u, v = co.x * scale, co.z * scale
            loop[uv_layer].uv = (u, v)


def finalize_bmesh(name, bm, mat, col, parent=None, pos_g=(0, 0, 0), rot_deg_g=(0, 0, 0),
                   smooth=False, smooth_angle_deg=35.0, uv_scale=0.5, auto_uv=True,
                   cast_shadow=True, ensure_upward=False):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    if ensure_upward and len(bm.faces) > 0:
        avg_nz = sum(f.normal.z for f in bm.faces) / float(len(bm.faces))
        if avg_nz < 0.0:
            bmesh.ops.reverse_faces(bm, faces=bm.faces)
            bm.normal_update()
    if auto_uv:
        apply_box_uv(bm, uv_scale)
    if smooth:
        thresh = math.radians(smooth_angle_deg)
        for f in bm.faces:
            f.smooth = True
        for e in bm.edges:
            if len(e.link_faces) == 2:
                e.smooth = (e.calc_face_angle(0.0) <= thresh)
            else:
                e.smooth = False
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = g2b(pos_g)
    obj.rotation_mode = 'QUATERNION'
    obj.rotation_quaternion = grot_to_bmat(rot_deg_g).to_quaternion()
    if mat is not None:
        set_mat(obj, mat)
    if not cast_shadow:
        obj.visible_shadow = False
    link_obj(obj, col)
    if parent is not None:
        set_parent_keep(obj, parent)
    return obj


# ---------------------------------------------------------------------------
# Fast Vectorized Tileable PBR Texture Synthesizer (numpy -> packed PNG)
# ---------------------------------------------------------------------------
def _tile_noise(w, h, gx, gy, rng):
    """Seamlessly tileable smoothstep-interpolated value noise of shape (h, w) in [0, 1]."""
    grid = rng.random((gy, gx), dtype=np.float32)
    xs = np.linspace(0, gx, w, endpoint=False, dtype=np.float32)
    ys = np.linspace(0, gy, h, endpoint=False, dtype=np.float32)
    x0 = np.floor(xs).astype(np.int32) % gx
    y0 = np.floor(ys).astype(np.int32) % gy
    x1 = (x0 + 1) % gx
    y1 = (y0 + 1) % gy
    fx = xs - np.floor(xs)
    fy = ys - np.floor(ys)
    fx = fx * fx * (3.0 - 2.0 * fx)
    fy = fy * fy * (3.0 - 2.0 * fy)
    c00 = grid[np.ix_(y0, x0)]
    c10 = grid[np.ix_(y0, x1)]
    c01 = grid[np.ix_(y1, x0)]
    c11 = grid[np.ix_(y1, x1)]
    return (c00 * (1 - fx) + c10 * fx) * (1 - fy[:, None]) + (c01 * (1 - fx) + c11 * fx) * fy[:, None]


def _fbm(w, h, base_g, octaves, seed, persistence=0.5, scale_y=1.0):
    rng = np.random.default_rng(seed)
    acc = np.zeros((h, w), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    for i in range(octaves):
        gx = max(2, int(base_g * (2 ** i)))
        gy = max(2, int(base_g * (2 ** i) * scale_y))
        acc += _tile_noise(w, h, min(gx, w), min(gy, h), rng) * amp
        norm += amp
        amp *= persistence
    return acc / max(norm, 1e-6)


def _height_to_normal(height, strength=2.5):
    """Tangent-space RGB normal map in [0, 1] from periodic height field (h, w)."""
    dx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5 * strength
    dy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5 * strength
    nx = -dx
    ny = -dy
    nz = np.ones_like(height)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    rgb = np.stack([nx * inv_len * 0.5 + 0.5, ny * inv_len * 0.5 + 0.5, nz * inv_len * 0.5 + 0.5], axis=-1)
    return np.clip(rgb, 0.0, 1.0)


def _save_and_load_img(name, arr, is_srgb=True, force=False):
    """Saves a (H, W, 3) or (H, W, 4) float32 [0,1] numpy array to PNG, loads & packs in Blender."""
    os.makedirs(TEX_DIR, exist_ok=True)
    path = os.path.join(TEX_DIR, f"{name}.png")
    h, w = arr.shape[:2]
    if arr.ndim == 2:
        rgba = np.stack([arr, arr, arr, np.ones_like(arr)], axis=-1)
    elif arr.shape[2] == 3:
        rgba = np.concatenate([arr, np.ones((h, w, 1), dtype=np.float32)], axis=-1)
    else:
        rgba = arr.astype(np.float32)

    if name in bpy.data.images and not force:
        return bpy.data.images[name]

    img = bpy.data.images.new(name, width=w, height=h, alpha=(arr.ndim == 3 and arr.shape[2] == 4))
    img.colorspace_settings.name = 'sRGB' if is_srgb else 'Non-Color'
    # Blender image buffers are bottom-to-top
    flat = np.clip(rgba[::-1, :, :], 0.0, 1.0).astype(np.float32).ravel()
    img.pixels.foreach_set(flat)
    img.filepath_raw = path
    img.file_format = 'PNG'
    img.save()
    img.pack()
    return img


def _srgb_to_lin_c(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def srgb_to_lin(col):
    if len(col) == 4:
        return (_srgb_to_lin_c(col[0]), _srgb_to_lin_c(col[1]), _srgb_to_lin_c(col[2]), float(col[3]))
    return (_srgb_to_lin_c(col[0]), _srgb_to_lin_c(col[1]), _srgb_to_lin_c(col[2]), 1.0)


def make_gltf_pbr(name, albedo_arr=None, rough_arr=None, normal_arr=None,
                  base_color=(0.5, 0.5, 0.5, 1.0), metallic=0.0, roughness=0.55,
                  coat=0.0, normal_strength=1.0, emission_color=None, emission_strength=0.0,
                  alpha_blend=False, double_sided=False, alpha_clip=False):
    """Creates a strictly glTF-2.0-compatible Principled BSDF material with packed PNG maps."""
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    nt.links.new(bsdf.outputs['BSDF'], out.inputs['Surface'])

    bsdf.inputs['Metallic'].default_value = float(metallic)
    if 'Coat Weight' in bsdf.inputs and coat > 0.01:
        bsdf.inputs['Coat Weight'].default_value = float(coat)
        bsdf.inputs['Coat Roughness'].default_value = 0.14

    if albedo_arr is not None:
        has_a = (albedo_arr.ndim == 3 and albedo_arr.shape[2] == 4)
        img_a = _save_and_load_img(f"{name}_alb", albedo_arr, is_srgb=True)
        tex_a = nt.nodes.new('ShaderNodeTexImage')
        tex_a.image = img_a
        nt.links.new(tex_a.outputs['Color'], bsdf.inputs['Base Color'])
        if has_a and (alpha_blend or alpha_clip):
            nt.links.new(tex_a.outputs['Alpha'], bsdf.inputs['Alpha'])
    else:
        bc = srgb_to_lin(base_color)
        bsdf.inputs['Base Color'].default_value = bc
        if bc[3] < 0.99:
            bsdf.inputs['Alpha'].default_value = bc[3]

    if rough_arr is not None and np.ndim(rough_arr) >= 2:
        # Pack metallic into B and roughness into G for clean glTF ORM export (and direct Roughness in Cycles)
        r_cl = np.clip(rough_arr, 0.04, 1.0).astype(np.float32)
        orm = np.stack([np.ones_like(r_cl), r_cl, np.full_like(r_cl, float(metallic), dtype=np.float32)], axis=-1)
        img_r = _save_and_load_img(f"{name}_rgh", orm, is_srgb=False)
        tex_r = nt.nodes.new('ShaderNodeTexImage')
        tex_r.image = img_r
        sep = nt.nodes.new('ShaderNodeSeparateColor')
        nt.links.new(tex_r.outputs['Color'], sep.inputs['Color'])
        nt.links.new(sep.outputs['Green'], bsdf.inputs['Roughness'])
        nt.links.new(sep.outputs['Blue'], bsdf.inputs['Metallic'])
    else:
        r_val = float(rough_arr) if rough_arr is not None else float(roughness)
        bsdf.inputs['Roughness'].default_value = r_val

    if normal_arr is not None:
        img_n = _save_and_load_img(f"{name}_nrm", normal_arr, is_srgb=False)
        tex_n = nt.nodes.new('ShaderNodeTexImage')
        tex_n.image = img_n
        nmap = nt.nodes.new('ShaderNodeNormalMap')
        nmap.inputs['Strength'].default_value = float(normal_strength)
        nt.links.new(tex_n.outputs['Color'], nmap.inputs['Color'])
        nt.links.new(nmap.outputs['Normal'], bsdf.inputs['Normal'])

    if emission_color is not None and emission_strength > 0.0:
        ec = srgb_to_lin(emission_color)
        bsdf.inputs['Emission Color'].default_value = ec
        bsdf.inputs['Emission Strength'].default_value = float(emission_strength)

    if alpha_blend:
        if hasattr(mat, 'surface_render_method'):
            mat.surface_render_method = 'BLENDED'
        if hasattr(mat, 'blend_method'):
            mat.blend_method = 'BLEND'
    elif alpha_clip:
        if hasattr(mat, 'surface_render_method'):
            mat.surface_render_method = 'DITHERED'
        if hasattr(mat, 'blend_method'):
            mat.blend_method = 'CLIP'
    mat.use_backface_culling = not double_sided
    return mat


def _srgb_mix(c1, c2, t):
    t3 = np.clip(t, 0.0, 1.0)[..., None]
    a = np.array(c1, dtype=np.float32).reshape(1, 1, 3)
    b = np.array(c2, dtype=np.float32).reshape(1, 1, 3)
    return a * (1.0 - t3) + b * t3


def build_env_materials():
    """Builds the shared glTF-ready PBR material palette for all 3 ROVLab maps."""
    S = 512
    mats = {}
    u = np.linspace(0, 1, S, endpoint=False, dtype=np.float32)
    xx, yy = np.meshgrid(u, u)

    # 1) Rippled coastal/offshore seabed sand (sRGB natural warm-olive-sand)
    n1 = _fbm(S, S, 6, 4, seed=101)
    n2 = _fbm(S, S, 24, 3, seed=102)
    ripple = 0.5 + 0.5 * np.sin((xx * 10.0 + n1 * 1.45) * 2.0 * math.pi)
    h_sand = ripple * 0.58 + n1 * 0.28 + n2 * 0.14
    alb_sand = _srgb_mix((0.36, 0.35, 0.28), (0.56, 0.53, 0.42), h_sand)
    # subtle shell/pebble speckles
    peb = np.clip((n2 - 0.72) * 5.5, 0.0, 1.0)
    alb_sand = alb_sand * (1 - peb[..., None]) + np.array([0.24, 0.23, 0.20]) * peb[..., None]
    mats["sand_seabed"] = make_gltf_pbr(
        "Env_SandSeabed", alb_sand, 0.80 + (1 - h_sand) * 0.16, _height_to_normal(h_sand, 3.2),
        normal_strength=0.95)

    # 2) Dark reservoir dam silt & mud
    ns = _fbm(S, S, 8, 5, seed=111)
    ns2 = _fbm(S, S, 32, 3, seed=112)
    h_silt = ns * 0.65 + ns2 * 0.35
    alb_silt = _srgb_mix((0.18, 0.17, 0.13), (0.31, 0.28, 0.21), h_silt)
    mats["silt_dam"] = make_gltf_pbr(
        "Env_DamSilt", alb_silt, 0.86 + ns2 * 0.10, _height_to_normal(h_silt, 2.8),
        normal_strength=0.9)

    # 3) Limestone seabed rock (layered strata)
    nr = _fbm(S, S, 5, 5, seed=121)
    nr_s = _fbm(S, S, 6, 4, seed=122, scale_y=3.0)
    h_rock = nr * 0.55 + nr_s * 0.45
    alb_rock = _srgb_mix((0.28, 0.30, 0.28), (0.50, 0.51, 0.46), h_rock)
    moss = np.clip((_fbm(S, S, 10, 3, seed=123) - 0.56) * 3.2, 0.0, 0.65)
    alb_rock = alb_rock * (1 - moss[..., None]) + np.array([0.19, 0.24, 0.14]) * moss[..., None]
    mats["rock_seabed"] = make_gltf_pbr(
        "Env_RockSeabed", alb_rock, 0.78 + (1 - h_rock) * 0.18, _height_to_normal(h_rock, 4.8),
        normal_strength=1.15)

    # 4) Dark basalt volcanic rock (hydrothermal vents)
    nv = _fbm(S, S, 8, 5, seed=131)
    alb_basalt = _srgb_mix((0.10, 0.095, 0.09), (0.22, 0.20, 0.17), nv)
    sulfur = np.clip((_fbm(S, S, 12, 3, seed=132) - 0.68) * 4.0, 0.0, 0.55)
    alb_basalt = alb_basalt * (1 - sulfur[..., None]) + np.array([0.52, 0.36, 0.10]) * sulfur[..., None]
    mats["rock_vent"] = make_gltf_pbr(
        "Env_RockVent", alb_basalt, 0.84 + (1 - nv) * 0.12, _height_to_normal(nv, 5.5),
        normal_strength=1.2)

    # 5) Dam canyon rock (wet slate-granite)
    ng = _fbm(S, S, 6, 5, seed=141)
    alb_gran = _srgb_mix((0.22, 0.22, 0.21), (0.39, 0.38, 0.35), ng)
    mats["rock_dam"] = make_gltf_pbr(
        "Env_RockDam", alb_gran, 0.74 + (1 - ng) * 0.20, _height_to_normal(ng, 5.2),
        normal_strength=1.2)

    # 6) Wet marine concrete (formwork panels + tie-rod holes)
    nc = _fbm(S, S, 6, 4, seed=151)
    nc_streak = _fbm(S, S, 16, 3, seed=152, scale_y=0.25)
    seam_x = ((np.abs((xx * 2.0) % 1.0 - 0.5) > 0.492)).astype(np.float32)
    seam_y = ((np.abs((yy * 4.0) % 1.0 - 0.5) > 0.488)).astype(np.float32)
    seam = np.clip(seam_x + seam_y, 0.0, 1.0)
    # tie-rod dimples
    tx = ((xx * 4.0) % 1.0) - 0.5
    ty = ((yy * 8.0) % 1.0) - 0.5
    hole = (tx * tx + ty * ty < 0.0022).astype(np.float32)
    h_conc = np.clip(nc * 0.75 + 0.18 - seam * 0.35 - hole * 0.45, 0.0, 1.0)
    alb_conc = _srgb_mix((0.36, 0.38, 0.37), (0.54, 0.56, 0.54), nc * 0.7 + (1 - nc_streak) * 0.3)
    alb_conc *= (1.0 - seam[..., None] * 0.28 - hole[..., None] * 0.38)
    mats["concrete_marine"] = make_gltf_pbr(
        "Env_ConcreteMarine", alb_conc, 0.72 + (1 - nc) * 0.20, _height_to_normal(h_conc, 3.6),
        normal_strength=0.95)

    # 7) Aged hydroelectric dam concrete (darker, vertical seepage & algae streaks)
    nd = _fbm(S, S, 5, 5, seed=161)
    nd_st = _fbm(S, S, 20, 4, seed=162, scale_y=0.18)
    damp = np.clip((nd_st - 0.46) * 2.6, 0.0, 0.75)
    h_dam = np.clip(nd * 0.70 + 0.20 - seam * 0.42 - hole * 0.45, 0.0, 1.0)
    alb_dam = _srgb_mix((0.30, 0.31, 0.29), (0.48, 0.48, 0.44), nd)
    alb_dam = alb_dam * (1 - damp[..., None] * 0.52) + np.array([0.11, 0.14, 0.09]) * (damp[..., None] * 0.52)
    alb_dam *= (1.0 - seam[..., None] * 0.34 - hole[..., None] * 0.42)
    rgh_dam = 0.80 - damp * 0.34
    mats["concrete_dam"] = make_gltf_pbr(
        "Env_ConcreteDam", alb_dam, rgh_dam, _height_to_normal(h_dam, 4.2),
        normal_strength=1.05)

    # 8) Interior concrete pipe wall (slightly lighter wet grey so headlights read well!)
    np_n = _fbm(S, S, 8, 4, seed=171)
    np_st = _fbm(S, S, 14, 3, seed=172, scale_y=0.35)
    ring_seam = (np.abs((xx * 2.0) % 1.0 - 0.5) > 0.490).astype(np.float32)
    h_pipe_c = np.clip(np_n * 0.75 + 0.20 - ring_seam * 0.38, 0.0, 1.0)
    alb_pipe_c = _srgb_mix((0.34, 0.36, 0.35), (0.52, 0.53, 0.50), np_n)
    slime = np.clip((np_st - 0.54) * 2.4, 0.0, 0.55)
    alb_pipe_c = alb_pipe_c * (1 - slime[..., None]) + np.array([0.17, 0.21, 0.15]) * slime[..., None]
    alb_pipe_c *= (1.0 - ring_seam[..., None] * 0.32)
    mats["concrete_pipe"] = make_gltf_pbr(
        "Env_ConcretePipe", alb_pipe_c, 0.62 + (1 - np_n) * 0.24, _height_to_normal(h_pipe_c, 3.8),
        normal_strength=1.0)

    # 9) Concrete crack / spalling inspection decal texture (alpha-blended)
    mats["concrete_crack"] = _make_crack_material()

    # 10) Rusted marine steel (riveted/plated + oxidation + olive biofouling)
    nm = _fbm(S, S, 6, 4, seed=181)
    nm_r = _fbm(S, S, 10, 4, seed=182)
    pseam = np.clip((np.abs((xx * 2) % 1 - 0.5) > 0.492).astype(np.float32) +
                    (np.abs((yy * 2) % 1 - 0.5) > 0.492).astype(np.float32), 0, 1)
    rust = np.clip((nm_r - 0.38) * 2.8, 0.0, 0.88)
    bio = np.clip((_fbm(S, S, 12, 3, seed=183) - 0.62) * 3.0, 0.0, 0.50)
    alb_st = _srgb_mix((0.24, 0.27, 0.28), (0.34, 0.37, 0.38), nm)
    alb_st = alb_st * (1 - rust[..., None]) + np.array([0.46, 0.20, 0.09]) * rust[..., None]
    alb_st = alb_st * (1 - bio[..., None]) + np.array([0.16, 0.24, 0.13]) * bio[..., None]
    alb_st *= (1 - pseam[..., None] * 0.40)
    h_st = np.clip(nm * 0.5 + rust * 0.35 - pseam * 0.4, 0, 1)
    mats["steel_rusted"] = make_gltf_pbr(
        "Env_SteelRusted", alb_st, 0.52 + rust * 0.36, _height_to_normal(h_st, 4.0),
        metallic=0.38, normal_strength=1.05)

    # 11) Shipwreck rusted dark-red hull
    alb_wh = _srgb_mix((0.22, 0.24, 0.25), (0.48, 0.17, 0.09), np.clip(rust * 0.9 + 0.15, 0, 1))
    alb_wh = alb_wh * (1 - bio[..., None] * 0.8) + np.array([0.15, 0.22, 0.12]) * (bio[..., None] * 0.8)
    alb_wh *= (1 - pseam[..., None] * 0.42)
    mats["hull_wreck"] = make_gltf_pbr(
        "Env_HullWreck", alb_wh, 0.66 + rust * 0.26, _height_to_normal(h_st, 4.4),
        metallic=0.30, normal_strength=1.1)

    # 12) Weathered subsea yellow pipeline coating
    ny = _fbm(S, S, 8, 4, seed=191)
    ny_r = np.clip((_fbm(S, S, 12, 4, seed=192) - 0.55) * 3.0, 0.0, 0.72)
    alb_yp = _srgb_mix((0.68, 0.50, 0.11), (0.84, 0.65, 0.16), ny)
    alb_yp = alb_yp * (1 - ny_r[..., None]) + np.array([0.34, 0.22, 0.10]) * ny_r[..., None]
    mats["pipe_yellow"] = make_gltf_pbr(
        "Env_PipeYellow", alb_yp, 0.48 + ny_r * 0.34, _height_to_normal(ny * 0.5 + ny_r * 0.5, 2.8),
        metallic=0.12, coat=0.15, normal_strength=0.8)

    # 13) Clean dark structural steel / flanges / trash rack
    ndm = _fbm(S, S, 10, 3, seed=201)
    alb_dm = _srgb_mix((0.20, 0.22, 0.24), (0.32, 0.34, 0.36), ndm)
    mats["steel_dark"] = make_gltf_pbr(
        "Env_SteelDark", alb_dm, 0.38 + ndm * 0.22, _height_to_normal(ndm, 1.8),
        metallic=0.78, normal_strength=0.6)

    # 14) Clean brushed stainless / aluminum (pool ladders, anodes, boat rails)
    mats["steel_stainless"] = make_gltf_pbr(
        "Env_SteelStainless", base_color=(0.76, 0.79, 0.82, 1.0), metallic=0.92, roughness=0.22)
    mats["anode_zinc"] = make_gltf_pbr(
        "Env_AnodeZinc", base_color=(0.64, 0.68, 0.66, 1.0), metallic=0.78, roughness=0.40)
    mats["bronze_prop"] = make_gltf_pbr(
        "Env_BronzeProp", base_color=(0.48, 0.42, 0.24, 1.0), metallic=0.72, roughness=0.46)

    # 15) Hazard stripes (crimson/slate & amber/black)
    band = (((xx * 4.0 + yy * 4.0) % 1.0) < 0.5).astype(np.float32)
    wear = 0.88 + 0.12 * _fbm(S, S, 16, 3, seed=211)
    alb_hc = _srgb_mix((0.18, 0.20, 0.22), (0.76, 0.14, 0.17), band) * wear[..., None]
    alb_hy = _srgb_mix((0.12, 0.13, 0.14), (0.90, 0.68, 0.08), band) * wear[..., None]
    mats["hazard_crimson"] = make_gltf_pbr("Env_HazardCrimson", alb_hc, roughness=0.42)
    mats["hazard_yellow"] = make_gltf_pbr("Env_HazardYellow", alb_hy, roughness=0.42)

    # 16) Waterlogged drowned tree bark & deadwood
    nb = _fbm(S, S, 18, 4, seed=221, scale_y=0.14)
    nb2 = _fbm(S, S, 36, 3, seed=222, scale_y=0.30)
    h_bark = nb * 0.72 + nb2 * 0.28
    alb_bark = _srgb_mix((0.13, 0.11, 0.09), (0.28, 0.24, 0.18), h_bark)
    moss_b = np.clip((_fbm(S, S, 10, 3, seed=223) - 0.58) * 3.0, 0.0, 0.45)
    alb_bark = alb_bark * (1 - moss_b[..., None]) + np.array([0.14, 0.20, 0.10]) * moss_b[..., None]
    mats["wood_drowned"] = make_gltf_pbr(
        "Env_WoodDrowned", alb_bark, 0.78 + (1 - h_bark) * 0.18, _height_to_normal(h_bark, 5.2),
        normal_strength=1.2)
    mats["wood_deck"] = make_gltf_pbr(
        "Env_WoodDeck", _srgb_mix((0.30, 0.24, 0.17), (0.44, 0.36, 0.26), nb),
        0.72 + nb2 * 0.16, _height_to_normal(h_bark, 2.4), normal_strength=0.65)

    # 17) Biofouling / algae crust (for weld patches & kelp base)
    nal = _fbm(S, S, 14, 4, seed=231)
    alb_al = _srgb_mix((0.11, 0.18, 0.08), (0.26, 0.34, 0.14), nal)
    mats["biofouling"] = make_gltf_pbr(
        "Env_Biofouling", alb_al, normal_arr=_height_to_normal(nal, 4.5), roughness=0.88, normal_strength=1.1)

    # 18) Pool ceramic wall tiles (0.25m tiles @ uv_scale=0.5 -> 2m repeat = 8x8 tiles)
    gx = np.abs((xx * 8.0) % 1.0 - 0.5) > 0.470
    gy = np.abs((yy * 8.0) % 1.0 - 0.5) > 0.470
    grout = (gx | gy).astype(np.float32)
    rng_t = np.random.default_rng(241)
    t_var = rng_t.uniform(-0.025, 0.025, (8, 8)).astype(np.float32)
    tv = t_var[(yy * 8).astype(np.int32) % 8, (xx * 8).astype(np.int32) % 8]
    alb_pt = np.stack([
        np.clip(0.70 + tv, 0, 1),
        np.clip(0.84 + tv, 0, 1),
        np.clip(0.89 + tv, 0, 1),
    ], axis=-1)
    alb_pt = alb_pt * (1 - grout[..., None]) + np.array([0.46, 0.58, 0.64]) * grout[..., None]
    h_pt = 1.0 - grout * 0.65
    mats["pool_tile"] = make_gltf_pbr(
        "Env_PoolTile", alb_pt, 0.18 + grout * 0.65, _height_to_normal(h_pt, 3.0),
        coat=0.35, normal_strength=0.75)

    # Pool deck non-slip light stone tile
    gx4 = np.abs((xx * 4.0) % 1.0 - 0.5) > 0.482
    gy4 = np.abs((yy * 4.0) % 1.0 - 0.5) > 0.482
    gr4 = (gx4 | gy4).astype(np.float32)
    nd_p = _fbm(S, S, 16, 3, seed=245)
    alb_pd = _srgb_mix((0.68, 0.70, 0.70), (0.78, 0.80, 0.79), nd_p)
    alb_pd *= (1 - gr4[..., None] * 0.22)
    mats["pool_deck"] = make_gltf_pbr(
        "Env_PoolDeck", alb_pd, 0.58 + gr4 * 0.25, _height_to_normal(1 - gr4 * 0.5 + nd_p * 0.15, 2.2),
        normal_strength=0.6)

    # 19) Custom 2048x1280 Pool Floor Texture (exact 20m x 12m markings!)
    mats["pool_floor_20x12"] = _make_pool_floor_material()

    # 20) Custom 1024x1024 Calibration Deck Texture (Starter map 16m x 16m)
    mats["calib_pad_16x16"] = _make_calib_pad_material()

    # 21) Optical Calibration Checkerboard + ArUco-style fiducials
    mats["calib_board"] = _make_calib_board_material()

    # 22) Boat / solid industrial accent paints (clean direct colors — glTF native!)
    mats["boat_white"] = make_gltf_pbr("Env_BoatWhite", base_color=(0.76, 0.79, 0.81, 1.0), roughness=0.28, coat=0.45)
    mats["boat_crimson"] = make_gltf_pbr("Env_BoatCrimson", base_color=(0.68, 0.12, 0.15, 1.0), roughness=0.30, coat=0.40)
    mats["boat_antifoul"] = make_gltf_pbr("Env_BoatAntifoul", base_color=(0.34, 0.08, 0.09, 1.0), roughness=0.52)
    mats["rubber_black"] = make_gltf_pbr("Env_RubberBlack", base_color=(0.11, 0.12, 0.13, 1.0), roughness=0.76)
    mats["safety_yellow"] = make_gltf_pbr("Env_SafetyYellow", base_color=(0.90, 0.70, 0.08, 1.0), roughness=0.32, coat=0.25)
    mats["safety_orange"] = make_gltf_pbr("Env_SafetyOrange", base_color=(0.92, 0.36, 0.07, 1.0), roughness=0.34, coat=0.25)
    mats["safety_red"] = make_gltf_pbr("Env_SafetyRed", base_color=(0.82, 0.13, 0.16, 1.0), roughness=0.32, coat=0.25)
    mats["safety_green"] = make_gltf_pbr("Env_SafetyGreen", base_color=(0.12, 0.62, 0.32, 1.0), roughness=0.34, coat=0.25)
    mats["safety_blue"] = make_gltf_pbr("Env_SafetyBlue", base_color=(0.10, 0.38, 0.78, 1.0), roughness=0.34, coat=0.25)
    mats["pvc_white"] = make_gltf_pbr("Env_PVCWhite", base_color=(0.84, 0.86, 0.87, 1.0), roughness=0.30, coat=0.25)
    mats["pool_stripe_navy"] = make_gltf_pbr("Env_PoolStripeNavy", base_color=(0.06, 0.16, 0.30, 1.0), roughness=0.26)
    mats["pool_stripe_yellow"] = make_gltf_pbr("Env_PoolStripeYellow", base_color=(0.94, 0.76, 0.08, 1.0), roughness=0.30)
    mats["pool_wall_upper"] = make_gltf_pbr("Env_PoolLabWall", base_color=(0.30, 0.34, 0.38, 1.0), roughness=0.65)
    mats["glass_tinted"] = make_gltf_pbr("Env_GlassTinted", base_color=(0.08, 0.20, 0.26, 0.42),
                                         metallic=0.10, roughness=0.04, coat=0.9, alpha_blend=True, double_sided=True)
    mats["glass_window"] = make_gltf_pbr("Env_PoolWindow", base_color=(0.05, 0.13, 0.18, 0.72),
                                         metallic=0.15, roughness=0.03, coat=1.0, alpha_blend=True)

    # 23) Emissive beacons & lamps
    mats["led_green"] = make_gltf_pbr("Env_LEDGreen", base_color=(0.14, 0.96, 0.46, 1.0),
                                      roughness=0.12, emission_color=(0.12, 0.98, 0.44, 1.0), emission_strength=4.5)
    mats["led_red"] = make_gltf_pbr("Env_LEDRed", base_color=(0.98, 0.16, 0.16, 1.0),
                                    roughness=0.12, emission_color=(1.0, 0.16, 0.14, 1.0), emission_strength=4.8)
    mats["led_amber"] = make_gltf_pbr("Env_LEDAmber", base_color=(1.0, 0.66, 0.10, 1.0),
                                      roughness=0.14, emission_color=(1.0, 0.62, 0.08, 1.0), emission_strength=4.2)
    mats["led_white"] = make_gltf_pbr("Env_LEDWhite", base_color=(0.94, 0.98, 1.0, 1.0),
                                      roughness=0.10, emission_color=(0.90, 0.97, 1.0, 1.0), emission_strength=5.5)
    mats["led_warm"] = make_gltf_pbr("Env_LEDWarm", base_color=(1.0, 0.86, 0.62, 1.0),
                                     roughness=0.12, emission_color=(1.0, 0.82, 0.52, 1.0), emission_strength=4.6)
    mats["magma_glow"] = make_gltf_pbr("Env_MagmaGlow", base_color=(0.95, 0.16, 0.02, 1.0),
                                       roughness=0.45, emission_color=(1.0, 0.14, 0.015, 1.0), emission_strength=3.4)

    # 24) Dam grass/earth upper bank (above waterline)
    ne = _fbm(S, S, 8, 4, seed=251)
    alb_eb = _srgb_mix((0.24, 0.22, 0.16), (0.30, 0.34, 0.18), ne)
    mats["bank_earth"] = make_gltf_pbr("Env_BankEarth", alb_eb, normal_arr=_height_to_normal(ne, 3.0), roughness=0.88)

    # 25) Preview-only translucent water surface (NOT exported)
    mats["_preview_water"] = make_gltf_pbr(
        "_PreviewWater", base_color=(0.08, 0.38, 0.50, 0.24), roughness=0.05,
        coat=0.8, alpha_blend=True, double_sided=True)
    return mats


def _draw_segment(mask, px, py, x0, y0, x1, y1, half_w):
    vx, vy = x1 - x0, y1 - y0
    l2 = vx * vx + vy * vy + 1e-12
    t = np.clip(((px - x0) * vx + (py - y0) * vy) / l2, 0.0, 1.0)
    dx = px - (x0 + t * vx)
    dy = py - (y0 + t * vy)
    dist = np.sqrt(dx * dx + dy * dy)
    mask[:] = np.maximum(mask, np.clip(1.0 - (dist - half_w) * 180.0, 0.0, 1.0))


def _make_crack_material():
    S = 512
    u = np.linspace(-1, 1, S, dtype=np.float32)
    xx, yy = np.meshgrid(u, u)
    n = _fbm(S, S, 10, 4, seed=303)
    # Main jagged branching crack across X + secondary forks
    dy_main = np.abs(yy - (n - 0.5) * 0.42)
    dy_f1 = np.abs((yy - (xx * 0.65 - 0.05)) - (n - 0.5) * 0.28)
    dy_f2 = np.abs((yy + (xx * 0.55 + 0.08)) - (n - 0.5) * 0.26)
    rad = np.sqrt((xx * 0.92) ** 2 + (yy * 1.18) ** 2)
    env = np.clip(1.0 - (rad - 0.30) * 1.65, 0.0, 1.0)
    crack_w = np.clip((1.0 - dy_main / (0.115 + 0.055 * (1 - rad))) * env * 1.5, 0, 1)
    crack_f1 = np.clip((1.0 - dy_f1 / 0.062) * env * (xx > -0.25) * (xx < 0.85) * 1.4, 0, 1)
    crack_f2 = np.clip((1.0 - dy_f2 / 0.058) * env * (xx > -0.82) * (xx < 0.28) * 1.4, 0, 1)
    crack = np.clip(np.maximum.reduce([crack_w, crack_f1, crack_f2]), 0, 1)
    # Deep pitch-black spalled cavity + smooth rusty seepage + crisp calcium efflorescence rim
    spall = np.clip((1.0 - dy_main / 0.34) * env * (0.70 + 0.65 * n), 0, 1)
    effl = np.clip((1.0 - rad / 0.94) * (0.45 + 0.75 * (n - 0.38)), 0, 0.68)
    drip_mask = np.clip((yy + 0.45) * 1.4, 0.0, 1.0)
    rust_stain = np.clip((1.0 - rad / 0.78) * (n - 0.32) * 2.2 * drip_mask, 0, 0.78)
    alb = np.zeros((S, S, 3), dtype=np.float32)
    alb[:] = np.array([0.74, 0.73, 0.66])  # calcified seepage rim
    alb = alb * (1 - rust_stain[..., None]) + np.array([0.42, 0.16, 0.06]) * rust_stain[..., None]
    alb = alb * (1 - spall[..., None]) + np.array([0.07, 0.06, 0.055]) * spall[..., None]
    alb = alb * (1 - crack[..., None]) + np.array([0.008, 0.006, 0.006]) * crack[..., None]
    alpha = np.clip(np.maximum.reduce([crack * 1.0, spall * 0.98, effl * 0.58, rust_stain * 0.64]), 0, 1)
    rgba = np.concatenate([alb, alpha[..., None]], axis=-1)
    h = np.clip(0.6 + effl * 0.08 - spall * 0.42 - crack * 0.58, 0, 1)
    mat = make_gltf_pbr("Env_ConcreteCrack", rgba, 0.92 + crack * 0.06,
                        _height_to_normal(h, 4.5), normal_strength=0.85, alpha_blend=True, double_sided=True)
    # Kill Fresnel specular glare so ROV spotlights reveal a deep matte black fracture cavity!
    bsdf = next(nd for nd in mat.node_tree.nodes if nd.type == 'BSDF_PRINCIPLED')
    if 'Specular IOR Level' in bsdf.inputs:
        bsdf.inputs['Specular IOR Level'].default_value = 0.04
    return mat


# Exact Pool line-following circuit in normalized UV [0..1] (maps to X in [-10,10], Z in [6,-6] -> y_b in [-6,6])
POOL_LINE_PTS_G = [
    (-7.2, -3.6), (-3.8, -3.6), (-2.0, -2.4), (-2.0, 0.0), (0.5, 1.8),
    (3.8, 1.8), (6.4, 0.2), (7.4, -2.2), (5.8, -3.8), (2.2, -3.4),
    (0.4, -1.6), (2.6, -0.4), (5.4, -0.8),
]


def _make_pool_floor_material():
    W, H = 1600, 960
    # x in [-10, 10], z in [6, -6] (matches Blender y in [-6, 6] when v=0 at y=-6, v=1 at y=+6)
    xs = np.linspace(-10.0, 10.0, W, endpoint=False, dtype=np.float32)
    zs = np.linspace(-6.0, 6.0, H, endpoint=False, dtype=np.float32)  # row 0 = top (z=-6 -> north, y_b=+6)
    px, pz = np.meshgrid(xs, zs)

    # 0.25 m ceramic tiles
    gx = np.abs((px * 4.0) % 1.0 - 0.5) > 0.468
    gz = np.abs((pz * 4.0) % 1.0 - 0.5) > 0.468
    grout = (gx | gz).astype(np.float32)
    rng = np.random.default_rng(401)
    tv_grid = rng.uniform(-0.02, 0.02, (48, 80)).astype(np.float32)
    tv = tv_grid[((pz + 6.0) * 4.0).astype(np.int32) % 48, ((px + 10.0) * 4.0).astype(np.int32) % 80]
    alb = np.stack([
        np.clip(0.76 + tv, 0, 1),
        np.clip(0.88 + tv, 0, 1),
        np.clip(0.92 + tv, 0, 1),
    ], axis=-1)
    alb = alb * (1 - grout[..., None]) + np.array([0.52, 0.64, 0.70]) * grout[..., None]

    # Classic dark-navy engineering pool lane lines (4 lanes along X)
    navy = np.zeros((H, W), dtype=np.float32)
    for lz in (-4.5, -1.5, 1.5, 4.5):
        _draw_segment(navy, px, pz, -8.5, lz, 8.5, lz, 0.09)
        _draw_segment(navy, px, pz, -8.5, lz - 0.48, -8.5, lz + 0.48, 0.09)
        _draw_segment(navy, px, pz, 8.5, lz - 0.48, 8.5, lz + 0.48, 0.09)
    # Cross-pool perimeter safety border (1 m from walls)
    for a, b in [((-9.5, -5.5), (9.5, -5.5)), ((-9.5, 5.5), (9.5, 5.5)),
                 ((-9.5, -5.5), (-9.5, 5.5)), ((9.5, -5.5), (9.5, 5.5))]:
        _draw_segment(navy, px, pz, a[0], a[1], b[0], b[1], 0.05)
    alb = alb * (1 - navy[..., None] * 0.85) + np.array([0.09, 0.22, 0.38]) * (navy[..., None] * 0.85)

    # 4m x 4m Calibration Grid Zone in SW corner (x in [-8.5, -4.5], z in [0.5, 4.5])
    cx0, cz0 = -6.5, 2.5
    cal_bg = ((np.abs(px - cx0) <= 2.0) & (np.abs(pz - cz0) <= 2.0)).astype(np.float32)
    alb = alb * (1 - cal_bg[..., None] * 0.25) + np.array([0.88, 0.92, 0.94]) * (cal_bg[..., None] * 0.25)
    cgrid = np.zeros((H, W), dtype=np.float32)
    for d in (-2.0, -1.5, -1.0, -0.5, 0.5, 1.0, 1.5, 2.0):
        hw = 0.032 if abs(d % 1.0) < 0.01 else 0.016
        _draw_segment(cgrid, px, pz, cx0 - 2, cz0 + d, cx0 + 2, cz0 + d, hw)
        _draw_segment(cgrid, px, pz, cx0 + d, cz0 - 2, cx0 + d, cz0 + 2, hw)
    alb = alb * (1 - cgrid[..., None]) + np.array([0.14, 0.20, 0.28]) * cgrid[..., None]
    cred = np.zeros((H, W), dtype=np.float32)
    _draw_segment(cred, px, pz, cx0 - 2, cz0, cx0 + 2, cz0, 0.04)
    _draw_segment(cred, px, pz, cx0, cz0 - 2, cx0, cz0 + 2, 0.04)
    rc = np.sqrt((px - cx0) ** 2 + (pz - cz0) ** 2)
    for rr in (0.5, 1.0, 1.5):
        cred = np.maximum(cred, (np.abs(rc - rr) < 0.035).astype(np.float32))
    alb = alb * (1 - cred[..., None]) + np.array([0.84, 0.14, 0.18]) * cred[..., None]

    # High-contrast FOLLOWABLE ROV LINE-FOLLOWING CIRCUIT (yellow band + black center + red start pad)
    yel = np.zeros((H, W), dtype=np.float32)
    blk = np.zeros((H, W), dtype=np.float32)
    pts = POOL_LINE_PTS_G
    for i in range(len(pts) - 1):
        x0, z0 = pts[i]
        x1, z1 = pts[i + 1]
        _draw_segment(yel, px, pz, x0, z0, x1, z1, 0.20)
        _draw_segment(blk, px, pz, x0, z0, x1, z1, 0.085)
    # Circular end waypoint loop at (5.4, -0.8)
    re = np.sqrt((px - 5.4) ** 2 + (pz + 0.8) ** 2)
    yel = np.maximum(yel, (np.abs(re - 0.55) < 0.16).astype(np.float32))
    blk = np.maximum(blk, (np.abs(re - 0.55) < 0.065).astype(np.float32))
    # Start circle at (-7.2, -3.6)
    rs = np.sqrt((px + 7.2) ** 2 + (pz + 3.6) ** 2)
    grn_pad = (rs < 0.52).astype(np.float32)
    alb = alb * (1 - yel[..., None]) + np.array([0.96, 0.78, 0.06]) * yel[..., None]
    alb = alb * (1 - blk[..., None]) + np.array([0.08, 0.09, 0.11]) * blk[..., None]
    alb = alb * (1 - grn_pad[..., None]) + np.array([0.12, 0.72, 0.36]) * grn_pad[..., None]

    # Drop-zone painted squares (for pick-and-place bins at x in [3.2, 4.6, 6.0], z = 4.0)
    for bx, col in [(3.2, (0.84, 0.16, 0.18)), (4.6, (0.14, 0.68, 0.34)), (6.0, (0.94, 0.66, 0.08))]:
        sq = ((np.abs(px - bx) < 0.52) & (np.abs(pz - 4.0) < 0.52)).astype(np.float32)
        sq_in = ((np.abs(px - bx) < 0.38) & (np.abs(pz - 4.0) < 0.38)).astype(np.float32)
        ring = sq - sq_in
        alb = alb * (1 - ring[..., None]) + np.array(col) * ring[..., None]

    h_pf = 1.0 - grout * 0.55
    return make_gltf_pbr("Env_PoolFloor20x12", alb, 0.18 + grout * 0.60,
                         _height_to_normal(h_pf, 2.4), coat=0.35, normal_strength=0.65)


def _make_calib_pad_material():
    S = 1024
    xs = np.linspace(-8.0, 8.0, S, endpoint=False, dtype=np.float32)
    zs = np.linspace(-8.0, 8.0, S, endpoint=False, dtype=np.float32)
    px, pz = np.meshgrid(xs, zs)
    nc = _fbm(S, S, 8, 4, seed=501)
    alb = _srgb_mix((0.36, 0.40, 0.42), (0.50, 0.54, 0.55), nc)
    # 1m metric grid
    g = np.zeros((S, S), dtype=np.float32)
    for i in range(-7, 8):
        if i == 0:
            continue
        _draw_segment(g, px, pz, -7.6, i, 7.6, i, 0.025)
        _draw_segment(g, px, pz, i, -7.6, i, 7.6, 0.025)
    alb = alb * (1 - g[..., None] * 0.72) + np.array([0.16, 0.20, 0.22]) * (g[..., None] * 0.72)
    # Crimson center axes + concentric rings
    red = np.zeros((S, S), dtype=np.float32)
    _draw_segment(red, px, pz, -7.6, 0, 7.6, 0, 0.06)
    _draw_segment(red, px, pz, 0, -7.6, 0, 7.6, 0.06)
    r = np.sqrt(px * px + pz * pz)
    for rr in (1.0, 2.0, 4.0, 6.0):
        red = np.maximum(red, (np.abs(r - rr) < 0.045).astype(np.float32))
    alb = alb * (1 - red[..., None]) + np.array([0.78, 0.14, 0.18]) * red[..., None]
    # North (-Z) arrow chevron
    arr = np.zeros((S, S), dtype=np.float32)
    _draw_segment(arr, px, pz, 0.0, -7.2, -0.55, -6.3, 0.07)
    _draw_segment(arr, px, pz, 0.0, -7.2, 0.55, -6.3, 0.07)
    alb = alb * (1 - arr[..., None]) + np.array([0.92, 0.74, 0.12]) * arr[..., None]
    return make_gltf_pbr("Env_CalibPad16x16", alb, 0.70 + (1 - nc) * 0.18,
                         _height_to_normal(nc, 2.2), normal_strength=0.65)


def _make_calib_board_material():
    W, H = 512, 352
    img = np.ones((H, W, 3), dtype=np.float32) * 0.92
    # Left half: 8x6 checkerboard
    sq = 32
    for r in range(6):
        for c in range(8):
            if (r + c) % 2 == 0:
                img[32 + r * sq:32 + (r + 1) * sq, 24 + c * sq:24 + (c + 1) * sq] = 0.06
    # Right half: 2x2 ArUco-like fiducial markers
    patterns = [
        [[1,0,1,1],[0,1,0,1],[1,1,0,0],[0,0,1,1]],
        [[0,1,1,0],[1,0,1,0],[0,1,0,1],[1,1,0,0]],
        [[1,1,0,1],[0,0,1,1],[1,0,0,1],[0,1,1,0]],
        [[0,1,0,1],[1,1,0,0],[0,1,1,1],[1,0,1,0]],
    ]
    for idx, pat in enumerate(patterns):
        ox = 304 + (idx % 2) * 96
        oy = 36 + (idx // 2) * 96
        img[oy:oy + 78, ox:ox + 78] = 0.05
        for rr in range(4):
            for cc in range(4):
                if pat[rr][cc]:
                    img[oy + 13 + rr * 13:oy + 26 + rr * 13, ox + 13 + cc * 13:ox + 26 + cc * 13] = 0.94
    # Bottom: 10 cm alternating black/white/yellow scale bar + color checker chips
    for i in range(10):
        img[264:296, 24 + i * 28:24 + (i + 1) * 28] = (0.05, 0.05, 0.05) if i % 2 == 0 else (0.94, 0.78, 0.08)
    chips = [(0.82,0.14,0.14),(0.92,0.52,0.08),(0.92,0.82,0.10),(0.14,0.68,0.28),(0.12,0.44,0.82),(0.52,0.22,0.72)]
    for i, ch in enumerate(chips):
        img[264:296, 316 + i * 28:316 + (i + 1) * 26] = ch
    return make_gltf_pbr("Env_CalibBoard", img, roughness=0.40)


# ---------------------------------------------------------------------------
# Reusable Parametric 3D Environment Geometry Builders (Godot Coordinates)
# ---------------------------------------------------------------------------
def add_box(name, size_g, pos_g, mat, col, parent=None, rot_deg_g=(0, 0, 0),
            bevel=0.0, uv_scale=0.5, cast_shadow=True):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector((size_g[0], size_g[2], size_g[1])), verts=bm.verts)
    if bevel > 0.0005:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=2,
                        affect='EDGES', clamp_overlap=True, profile=0.5)
    return finalize_bmesh(name, bm, mat, col, parent, pos_g, rot_deg_g,
                          smooth=(bevel > 0.0), uv_scale=uv_scale, cast_shadow=cast_shadow)


def add_cyl(name, r_bot, r_top, height, pos_g, mat, col, parent=None,
            rot_deg_g=(0, 0, 0), segs=20, bevel=0.0, uv_scale=0.5, cap_ends=True):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=cap_ends, cap_tris=False, segments=segs,
                          radius1=r_bot, radius2=r_top, depth=height)
    if bevel > 0.0005 and cap_ends:
        ring_e = [e for e in bm.edges if abs(e.verts[0].co.z - e.verts[1].co.z) < 1e-4]
        if ring_e:
            bmesh.ops.bevel(bm, geom=ring_e, offset=bevel, segments=1,
                            affect='EDGES', clamp_overlap=True)
    return finalize_bmesh(name, bm, mat, col, parent, pos_g, rot_deg_g,
                          smooth=True, smooth_angle_deg=38.0, uv_scale=uv_scale)


def add_strut(name, p0_g, p1_g, radius, mat, col, parent=None, segs=12, r1=None):
    """Creates a cylinder connecting two Godot 3D points p0_g -> p1_g."""
    a, b = g2b(p0_g), g2b(p1_g)
    d = b - a
    length = d.length
    if length < 1e-4:
        return None
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs,
                          radius1=radius, radius2=(radius if r1 is None else r1), depth=length)
    obj = finalize_bmesh(name, bm, mat, col, parent=None, smooth=True, uv_scale=0.8)
    obj.location = (a + b) * 0.5
    obj.rotation_mode = 'QUATERNION'
    obj.rotation_quaternion = d.normalized().to_track_quat('Z', 'Y')
    if parent is not None:
        set_parent_keep(obj, parent)
    return obj


def add_hollow_pipe_segment(name, r_in, r_out, length, pos_g, rot_deg_g, mat, col,
                            parent=None, segs=36, uv_scale=0.35, mat_inner=None):
    """True thick-walled hollow pipe oriented along local Godot Z (Blender Y) axis!"""
    bm = bmesh.new()
    half = length * 0.5
    v_in_0, v_in_1, v_out_0, v_out_1 = [], [], [], []
    for i in range(segs):
        a = (i / segs) * 2.0 * math.pi
        ca, sa = math.cos(a), math.sin(a)
        v_in_0.append(bm.verts.new((ca * r_in, -half, sa * r_in)))
        v_in_1.append(bm.verts.new((ca * r_in, half, sa * r_in)))
        v_out_0.append(bm.verts.new((ca * r_out, -half, sa * r_out)))
        v_out_1.append(bm.verts.new((ca * r_out, half, sa * r_out)))
    for i in range(segs):
        j = (i + 1) % segs
        # Outer wall
        f_out = bm.faces.new((v_out_0[i], v_out_1[i], v_out_1[j], v_out_0[j]))
        f_out.material_index = 0
        # Inner wall (reversed winding -> inward normal!)
        f_in = bm.faces.new((v_in_0[j], v_in_1[j], v_in_1[i], v_in_0[i]))
        f_in.material_index = 1 if mat_inner is not None else 0
        # End caps
        f_c0 = bm.faces.new((v_out_0[j], v_in_0[j], v_in_0[i], v_out_0[i]))
        f_c1 = bm.faces.new((v_out_1[i], v_in_1[i], v_in_1[j], v_out_1[j]))
        f_c0.material_index = 0
        f_c1.material_index = 0
    obj = finalize_bmesh(name, bm, mat, col, parent, pos_g, rot_deg_g,
                         smooth=True, smooth_angle_deg=42.0, uv_scale=uv_scale)
    if mat_inner is not None:
        set_mat(obj, mat_inner, 1)
    return obj


def add_hollow_pipe_path(name, spine_pts_g, r_in, r_out, mat, col, parent=None,
                         segs=32, uv_scale=0.32, mat_inner=None, cap_start=True, cap_end=True):
    """Sweeps a smooth thick-walled hollow pipe along an ordered list of Godot 3D points."""
    pts = [g2b(p) for p in spine_pts_g]
    n_pts = len(pts)
    assert n_pts >= 2
    bm = bmesh.new()
    rings_in = []
    rings_out = []
    for k, p in enumerate(pts):
        if k == 0:
            tang = (pts[1] - pts[0]).normalized()
        elif k == n_pts - 1:
            tang = (pts[-1] - pts[-2]).normalized()
        else:
            t1 = (pts[k] - pts[k - 1]).normalized()
            t2 = (pts[k + 1] - pts[k]).normalized()
            tang = (t1 + t2).normalized()
            if tang.length < 1e-4:
                tang = t1
        up = Vector((0, 0, 1)) if abs(tang.z) < 0.95 else Vector((1, 0, 0))
        side = tang.cross(up).normalized()
        binorm = side.cross(tang).normalized()
        rin, rout = [], []
        for i in range(segs):
            a = (i / segs) * 2.0 * math.pi
            radial = side * math.cos(a) + binorm * math.sin(a)
            rin.append(bm.verts.new(p + radial * r_in))
            rout.append(bm.verts.new(p + radial * r_out))
        rings_in.append(rin)
        rings_out.append(rout)
    for k in range(n_pts - 1):
        for i in range(segs):
            j = (i + 1) % segs
            fo = bm.faces.new((rings_out[k][i], rings_out[k + 1][i], rings_out[k + 1][j], rings_out[k][j]))
            fo.material_index = 0
            fi = bm.faces.new((rings_in[k][j], rings_in[k + 1][j], rings_in[k + 1][i], rings_in[k][i]))
            fi.material_index = 1 if mat_inner is not None else 0
    if cap_start:
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((rings_out[0][j], rings_in[0][j], rings_in[0][i], rings_out[0][i]))
    if cap_end:
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((rings_out[-1][i], rings_in[-1][i], rings_in[-1][j], rings_out[-1][j]))
    obj = finalize_bmesh(name, bm, mat, col, parent, smooth=True, smooth_angle_deg=42.0, uv_scale=uv_scale)
    if mat_inner is not None:
        set_mat(obj, mat_inner, 1)
    return obj


def add_boulder(name, pos_g, radius, mat, col, parent=None, seed=1, squash=(1.0, 0.65, 0.9),
                subdiv=3, rough=0.38):
    rng = random.Random(seed)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=radius)
    # Stratified angular rock displacement (sum of plane waves + ridge creases)
    waves = [(Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))).normalized(),
              rng.uniform(1.6, 4.4) / max(radius, 0.3), rng.uniform(0, 6.28)) for _ in range(6)]
    for v in bm.verts:
        p = v.co.copy()
        disp = 0.0
        for d, freq, ph in waves:
            s = math.sin(p.dot(d) * freq + ph)
            # Ridged facet sharpening for angular limestone/granite silhouette
            ridge = 1.0 - abs(s) * 2.0
            disp += (s * 0.55 + ridge * 0.45) * (rough / len(waves)) * 1.55
        # flat stratification ledges along Blender Z
        disp += math.sin(p.z * (4.6 / max(radius, 0.4))) * rough * 0.20
        v.co *= max(0.55, 1.0 + disp)
        v.co.x *= squash[0]
        v.co.y *= squash[2]
        v.co.z *= squash[1]
        # flatten underside so boulders seat solidly in sand/silt
        if v.co.z < -radius * squash[1] * 0.50:
            v.co.z = -radius * squash[1] * 0.50 + (v.co.z + radius * squash[1] * 0.50) * 0.25
    return finalize_bmesh(name, bm, mat, col, parent, pos_g,
                          rot_deg_g=(0, rng.uniform(0, 360), 0),
                          smooth=True, smooth_angle_deg=26.0, uv_scale=0.38)


def add_drowned_tree(name, base_pos_g, height, base_radius, mat, col, parent=None,
                     seed=1, fallen=False, yaw_deg=0.0):
    """Builds a gnarled, leafless, multi-branch drowned reservoir snag or fallen trunk."""
    rng = random.Random(seed)
    bm = bmesh.new()

    def add_limb(p0, direction, length, r0, r1, steps=5, segs=7):
        cur = p0.copy()
        d = direction.normalized()
        # Parallel-transport initial frame so trunks/branches NEVER twist or pinch!
        init_up = Vector((0, 0, 1)) if abs(d.z) < 0.80 else Vector((1, 0, 0))
        prev_sx = d.cross(init_up).normalized()
        rings = []
        for k in range(steps + 1):
            t = k / steps
            r = r0 * (1 - t) + r1 * t
            sx = prev_sx - d * prev_sx.dot(d)
            if sx.length < 1e-4:
                sx = d.cross(Vector((0, 1, 0)) if abs(d.y) < 0.8 else Vector((1, 0, 0)))
            sx.normalize()
            prev_sx = sx
            sy = sx.cross(d).normalized()
            ring = []
            for i in range(segs):
                a = (i / segs) * 2.0 * math.pi
                flute = 1.0 + (0.22 * (1 - t) * math.sin(a * 4 + seed) if k <= 1 else 0.0)
                ring.append(bm.verts.new(cur + (sx * math.cos(a) + sy * math.sin(a)) * (r * flute)))
            rings.append((ring, cur.copy(), d.copy(), r))
            if k < steps:
                cur = cur + d * (length / steps)
                # organic gnarl bend
                d = (d + Vector((rng.uniform(-0.22, 0.22), rng.uniform(-0.22, 0.22), rng.uniform(-0.08, 0.14)))).normalized()
        for k in range(steps):
            r_a, r_b = rings[k][0], rings[k + 1][0]
            for i in range(segs):
                j = (i + 1) % segs
                bm.faces.new((r_a[i], r_a[j], r_b[j], r_b[i]))
        # broken jagged tip cap
        tip_v = bm.verts.new(rings[-1][1] + rings[-1][2] * (r1 * 0.9))
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((rings[-1][0][i], rings[-1][0][j], tip_v))
        return rings

    trunk_dir = Vector((rng.uniform(-0.10, 0.10), rng.uniform(-0.10, 0.10), 1.0)).normalized()
    trunk_rings = add_limb(Vector((0, 0, -0.35)), trunk_dir, height + 0.35,
                           base_radius * 1.38, base_radius * 0.22, steps=6, segs=9)
    # Flared exposed root buttresses
    n_roots = 5
    for ri in range(n_roots):
        ang = (ri / n_roots) * 2.0 * math.pi + rng.uniform(-0.25, 0.25)
        rdir = Vector((math.cos(ang) * 0.85, math.sin(ang) * 0.85, -0.52)).normalized()
        add_limb(Vector((math.cos(ang) * base_radius * 0.55, math.sin(ang) * base_radius * 0.55, 0.45)),
                 rdir, base_radius * rng.uniform(3.2, 4.8), base_radius * 0.46, base_radius * 0.10, steps=3, segs=5)
    # Primary & secondary dead branches
    n_br = rng.randint(4, 7)
    for bi in range(n_br):
        idx = rng.randint(2, len(trunk_rings) - 2)
        _, bp, bd, br = trunk_rings[idx]
        az = (bi / n_br) * 2.0 * math.pi + rng.uniform(-0.4, 0.4)
        elev = rng.uniform(0.32, 0.82)
        bdir = Vector((math.cos(az) * math.cos(elev), math.sin(az) * math.cos(elev), math.sin(elev))).normalized()
        blen = height * rng.uniform(0.24, 0.44)
        sub_rings = add_limb(bp, bdir, blen, br * 0.68, br * 0.12, steps=3, segs=6)
        if rng.random() < 0.7:
            _, sp, sd, sr = sub_rings[rng.randint(1, 2)]
            az2 = az + rng.uniform(-1.0, 1.0)
            sdir = Vector((math.cos(az2) * 0.75, math.sin(az2) * 0.75, rng.uniform(0.2, 0.85))).normalized()
            add_limb(sp, sdir, blen * 0.52, sr * 0.65, sr * 0.14, steps=2, segs=5)

    rot_g = (rng.uniform(76, 86), yaw_deg, rng.uniform(-12, 12)) if fallen else (rng.uniform(-5, 5), yaw_deg, rng.uniform(-5, 5))
    return finalize_bmesh(name, bm, mat, col, parent, base_pos_g, rot_deg_g=rot_g,
                          smooth=True, smooth_angle_deg=42.0, uv_scale=0.65)


def add_spoked_valve(name, pos_g, radius, mat, col, parent=None, rot_deg_g=(0, 0, 0), spokes=5):
    """Creates an ROV-friendly spoked industrial handwheel valve (axis along local Godot Y)."""
    bm = bmesh.new()
    # Outer torus rim
    r_maj, r_min = radius, radius * 0.11
    n_maj, n_min = 24, 10
    rings = []
    for i in range(n_maj):
        a = (i / n_maj) * 2.0 * math.pi
        ca, sa = math.cos(a), math.sin(a)
        ring = []
        for j in range(n_min):
            b = (j / n_min) * 2.0 * math.pi
            rr = r_maj + r_min * math.cos(b)
            ring.append(bm.verts.new((ca * rr, sa * rr, r_min * math.sin(b))))
        rings.append(ring)
    for i in range(n_maj):
        in_ = (i + 1) % n_maj
        for j in range(n_min):
            jn = (j + 1) % n_min
            bm.faces.new((rings[i][j], rings[in_][j], rings[in_][jn], rings[i][jn]))
    # Center hub + stem (skip for bare hoops when spokes == 0)
    if spokes > 0:
        bmesh.ops.create_cone(bm, cap_ends=True, segments=12, radius1=radius * 0.24, radius2=radius * 0.24,
                              depth=radius * 0.36, matrix=Matrix.Translation((0, 0, -radius * 0.06)))
    # Spokes
    for si in range(spokes):
        a = (si / spokes) * 2.0 * math.pi
        m = Matrix.Rotation(a, 4, 'Z') @ Matrix.Translation((r_maj * 0.5, 0, 0)) @ Matrix.Rotation(math.pi * 0.5, 4, 'Y')
        bmesh.ops.create_cone(bm, cap_ends=True, segments=8, radius1=radius * 0.08, radius2=radius * 0.07,
                              depth=r_maj * 0.92, matrix=m)
    return finalize_bmesh(name, bm, mat, col, parent, pos_g, rot_deg_g, smooth=True, uv_scale=2.0)


def add_curved_decal(name, pos_g, rot_deg_g, width, height, mat, col, parent=None, curve_radius=0.0):
    """Adds a quad (optionally curved onto a cylinder of radius curve_radius along local Y)."""
    bm = bmesh.new()
    nx, ny = 8, 8
    uv_layer = bm.loops.layers.uv.verify()
    grid = []
    for iy in range(ny + 1):
        v = iy / ny
        row = []
        for ix in range(nx + 1):
            u = ix / nx
            lx = (u - 0.5) * width
            lz = (v - 0.5) * height
            ly = 0.0
            if curve_radius > 0.05:
                ang = lz / curve_radius
                lz = math.sin(ang) * curve_radius
                ly = (1.0 - math.cos(ang)) * curve_radius
            row.append((bm.verts.new((lx, ly, lz)), u, v))
        grid.append(row)
    for iy in range(ny):
        for ix in range(nx):
            a, b, c, d = grid[iy][ix], grid[iy][ix + 1], grid[iy + 1][ix + 1], grid[iy + 1][ix]
            f = bm.faces.new((a[0], b[0], c[0], d[0]))
            for loop, (_, uu, vv) in zip(f.loops, (a, b, c, d)):
                loop[uv_layer].uv = (uu, vv)
    obj = finalize_bmesh(name, bm, mat, col, parent, pos_g, rot_deg_g,
                         smooth=True, auto_uv=False, cast_shadow=False)
    # Guarantee decal normal faces local Godot -Z (Blender +Y = inward toward viewer/pipe center)
    if obj.data.polygons and obj.data.polygons[0].normal.y < 0.0:
        obj.data.flip_normals()
        obj.data.update()
    return obj


# ---------------------------------------------------------------------------
# Append Real ROV Models as Scale References (PreviewOnly — NOT exported!)
# ---------------------------------------------------------------------------
def append_rov_scale_ref(stem, root_name, pos_g, rot_deg_g, preview_col,
                         headlights_energy=0.0, tag="Ref"):
    """Appends our real Blender ROV into preview_col for exact scale checks in renders."""
    blend_path = os.path.join(OUT_ROOT, f"{stem}.blend")
    if not os.path.exists(blend_path):
        print(f"[WARN] Scale ref missing: {blend_path}")
        return None
    before = set(bpy.data.objects)
    # Find collection containing root_name or append all objects in the main ROV collection
    with bpy.data.libraries.load(blend_path, link=False) as (data_from, data_to):
        # Load objects excluding studio
        data_to.objects = [o for o in data_from.objects if not any(
            k in o for k in ("StudioFloor", "KeyLight", "FillLight", "RimLight", "TopStrip", "PreviewCam"))]
    added = [o for o in bpy.data.objects if o not in before]
    holder = add_empty(f"ScaleRef_{tag}_{stem}", pos_g, preview_col, rot_deg_g=rot_deg_g, size=0.1)
    roots = [o for o in added if o.parent is None]
    for o in added:
        link_obj(o, preview_col)
    for r in roots:
        r.parent = holder
    if headlights_energy > 0.0:
        for sx in (-0.11, 0.11):
            ld = bpy.data.lights.new(f"ROVSpot_{tag}_{sx}", 'SPOT')
            ld.energy = headlights_energy
            ld.color = (0.94, 0.98, 1.0)
            ld.spot_size = math.radians(64.0)
            ld.spot_blend = 0.42
            ld.shadow_soft_size = 0.04
            lo = bpy.data.objects.new(ld.name, ld)
            lo.location = g2b((sx, 0.05, -0.32))
            lo.rotation_mode = 'QUATERNION'
            lo.rotation_quaternion = (g2b((sx * 0.5, -0.05, -3.5)) - lo.location).to_track_quat('-Z', 'Y')
            link_obj(lo, preview_col)
            lo.parent = holder
    return holder


# ---------------------------------------------------------------------------
# Cycles OPTIX Preview Setup, Underwater Lighting, Render & Export
# ---------------------------------------------------------------------------
def configure_cycles(scene, samples=40, exposure=0.0):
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
    scene.cycles.adaptive_threshold = 0.028
    scene.cycles.use_denoising = True
    try:
        scene.cycles.denoiser = 'OPENIMAGEDENOISE'
        scene.cycles.denoising_input_passes = 'RGB_ALBEDO_NORMAL'
    except Exception:
        pass
    scene.cycles.max_bounces = 6
    scene.cycles.diffuse_bounces = 3
    scene.cycles.glossy_bounces = 3
    scene.cycles.transmission_bounces = 4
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
    scene.view_settings.exposure = exposure


def setup_world_gradient(scene, bottom_col, horizon_col, top_col, strength=0.85):
    world = bpy.data.worlds.new("EnvPreviewWorld")
    scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputWorld')
    bg = nt.nodes.new('ShaderNodeBackground')
    tc = nt.nodes.new('ShaderNodeTexCoord')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    cr = nt.nodes.new('ShaderNodeValToRGB')
    e0 = cr.color_ramp.elements[0]
    e0.position = 0.0; e0.color = (*bottom_col, 1.0)
    e1 = cr.color_ramp.elements[1]
    e1.position = 1.0; e1.color = (*top_col, 1.0)
    em = cr.color_ramp.elements.new(0.48)
    em.color = (*horizon_col, 1.0)
    # map z from [-1, 1] -> [0, 1]
    mr = nt.nodes.new('ShaderNodeMapRange')
    mr.inputs['From Min'].default_value = -0.7
    mr.inputs['From Max'].default_value = 0.8
    nt.links.new(tc.outputs['Generated'], sep.inputs['Vector'])
    nt.links.new(sep.outputs['Z'], mr.inputs['Value'])
    nt.links.new(mr.outputs['Result'], cr.inputs['Fac'])
    nt.links.new(cr.outputs['Color'], bg.inputs['Color'])
    bg.inputs['Strength'].default_value = strength
    nt.links.new(bg.outputs['Background'], out.inputs['Surface'])


def add_sun(name, dir_from_g, energy, color, col, angle_deg=3.5):
    ld = bpy.data.lights.new(name, 'SUN')
    ld.energy = energy
    ld.color = color
    ld.angle = math.radians(angle_deg)
    lo = bpy.data.objects.new(name, ld)
    lo.location = g2b(dir_from_g)
    lo.rotation_mode = 'QUATERNION'
    lo.rotation_quaternion = (Vector((0, 0, 0)) - lo.location).to_track_quat('-Z', 'Y')
    link_obj(lo, col)
    return lo


def add_point_light(name, pos_g, energy, color, col, radius=0.25):
    ld = bpy.data.lights.new(name, 'POINT')
    ld.energy = energy
    ld.color = color
    ld.shadow_soft_size = radius
    lo = bpy.data.objects.new(name, ld)
    lo.location = g2b(pos_g)
    link_obj(lo, col)
    return lo


def add_area_light(name, pos_g, tgt_g, energy, color, sx, sy, col, spread_deg=110.0):
    ld = bpy.data.lights.new(name, 'AREA')
    ld.energy = energy
    ld.color = color
    ld.shape = 'RECTANGLE'
    ld.size = sx
    ld.size_y = sy
    if hasattr(ld, 'spread'):
        ld.spread = math.radians(spread_deg)
    lo = bpy.data.objects.new(name, ld)
    lo.location = g2b(pos_g)
    lo.rotation_mode = 'QUATERNION'
    lo.rotation_quaternion = (g2b(tgt_g) - lo.location).to_track_quat('-Z', 'Y')
    link_obj(lo, col)
    return lo


def render_views(scene, preview_col, out_dir, views):
    """views: list of dicts or tuples (fname, pos_g, tgt_g, lens_mm, rx, ry[, opts])."""
    os.makedirs(out_dir, exist_ok=True)
    cd = bpy.data.cameras.new("PreviewCam")
    cd.clip_start = 0.05
    cd.clip_end = 400.0
    co = bpy.data.objects.new("PreviewCam", cd)
    link_obj(co, preview_col)
    scene.camera = co
    for item in views:
        if isinstance(item, dict):
            fname = item["name"]; pos_g = item["pos"]; tgt_g = item["tgt"]
            lens_mm = item.get("lens", 26.0); rx = item.get("rx", 1280); ry = item.get("ry", 720)
            exp = item.get("exposure", None)
            hide = item.get("hide", [])
        else:
            fname, pos_g, tgt_g, lens_mm, rx, ry = item[:6]
            exp = None; hide = []
        old_exp = scene.view_settings.exposure
        if exp is not None:
            scene.view_settings.exposure = exp
        hidden_restore = []
        for hname in hide:
            o = bpy.data.objects.get(hname)
            if o is not None:
                hidden_restore.append((o, o.hide_render))
                o.hide_render = True
        cd.lens = lens_mm
        co.location = g2b(pos_g)
        co.rotation_mode = 'QUATERNION'
        co.rotation_quaternion = (g2b(tgt_g) - co.location).to_track_quat('-Z', 'Y')
        scene.render.resolution_x = rx
        scene.render.resolution_y = ry
        scene.render.filepath = os.path.join(out_dir, fname)
        print(f"[RENDER] {fname} ({rx}x{ry}, {lens_mm}mm)...")
        bpy.ops.render.render(write_still=True)
        for o, prev in hidden_restore:
            o.hide_render = prev
        scene.view_settings.exposure = old_exp


def count_stats(env_col):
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
    walk(env_col)
    return objs, tris


def export_env_glb(env_col, out_glb):
    bpy.ops.object.select_all(action='DESELECT')
    def sel(c):
        for o in c.objects:
            o.select_set(True)
        for ch in c.children:
            sel(ch)
    sel(env_col)
    os.makedirs(os.path.dirname(out_glb), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=out_glb,
        export_format='GLB',
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_normals=True,
        export_texcoords=True,
        export_materials='EXPORT',
        export_image_format='AUTO',
        export_lights=False,
        export_cameras=False,
    )
    kb = os.path.getsize(out_glb) / 1024.0
    print(f"[EXPORT] {out_glb} ({kb:.1f} KB)")
    return os.path.getsize(out_glb)


def save_manifest_entry(map_id, entry):
    os.makedirs(ENV_OUT_DIR, exist_ok=True)
    data = {}
    if os.path.exists(MANIFEST_PATH):
        try:
            with open(MANIFEST_PATH, "r", encoding="utf-8") as f:
                data = json.load(f)
        except Exception:
            data = {}
    data[map_id] = entry
    with open(MANIFEST_PATH, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
    print(f"[MANIFEST] Updated {map_id} in {MANIFEST_PATH}")
