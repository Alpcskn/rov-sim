#!/usr/bin/env python3
"""
Shared Manifest v2 geometry, signage, DockZone & SeabedSkirt helpers for ROVLab maps.
Strictly inside tools/blender/ (leaves existing env_common.py untouched).
"""

import math
import numpy as np
import bpy
import bmesh
from mathutils import Vector

import env_common as ec

_FONT_5X7 = {
    "A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
    "B": ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
    "C": ["01110", "10001", "10000", "10000", "10000", "10001", "01110"],
    "D": ["11100", "10010", "10001", "10001", "10001", "10010", "11100"],
    "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
    "F": ["11111", "10000", "10000", "11110", "10000", "10000", "10000"],
    "G": ["01110", "10001", "10000", "10111", "10001", "10001", "01110"],
    "H": ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
    "I": ["01110", "00100", "00100", "00100", "00100", "00100", "01110"],
    "K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
    "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
    "M": ["10001", "11011", "10101", "10101", "10001", "10001", "10001"],
    "N": ["10001", "11001", "10101", "10011", "10001", "10001", "10001"],
    "O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
    "P": ["11110", "10001", "10001", "11110", "10000", "10000", "10000"],
    "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
    "S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
    "T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
    "U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
    "V": ["10001", "10001", "10001", "10001", "10001", "01010", "00100"],
    "W": ["10001", "10001", "10001", "10101", "10101", "11011", "10001"],
    "X": ["10001", "10001", "01010", "00100", "01010", "10001", "10001"],
    "Y": ["10001", "10001", "01010", "00100", "00100", "00100", "00100"],
    "Z": ["11111", "00001", "00010", "00100", "01000", "10000", "11111"],
    "0": ["01110", "10011", "10101", "10101", "11001", "10001", "01110"],
    "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
    "2": ["01110", "10001", "00001", "00110", "01000", "10000", "11111"],
    "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
    "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
    "5": ["11111", "10000", "10000", "11110", "00001", "00001", "11110"],
    "6": ["01110", "10000", "10000", "11110", "10001", "10001", "01110"],
    "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
    "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
    "9": ["01110", "10001", "10001", "01111", "00001", "00001", "01110"],
    "-": ["00000", "00000", "00000", "11111", "00000", "00000", "00000"],
    ".": ["00000", "00000", "00000", "00000", "00000", "01100", "01100"],
    "/": ["00001", "00010", "00010", "00100", "01000", "01000", "10000"],
    "!": ["00100", "00100", "00100", "00100", "00100", "00000", "00100"],
    " ": ["00000", "00000", "00000", "00000", "00000", "00000", "00000"],
}


def draw_text(img, text, x0, y0, scale, color):
    """Draws crisp bitmap text top-down (row 0 = top of image) on float32 RGB array."""
    h, w = img.shape[:2]
    col_arr = np.array(color, dtype=np.float32)
    cx = int(x0)
    for ch in text.upper():
        pat = _FONT_5X7.get(ch, _FONT_5X7[" "])
        for ry, row in enumerate(pat):
            for rx, bit in enumerate(row):
                if bit == "1":
                    ys = max(0, int(y0 + ry * scale))
                    ye = min(h, int(y0 + (ry + 1) * scale))
                    xs = max(0, int(cx + rx * scale))
                    xe = min(w, int(cx + (rx + 1) * scale))
                    if ys < ye and xs < xe:
                        img[ys:ye, xs:xe] = col_arr
        cx += int(6 * scale)


def make_sign_material(name, lines, bg=(0.06, 0.08, 0.10), fg=(0.95, 0.96, 0.94),
                       accent=(0.96, 0.72, 0.06), w=512, h=256, emission_strength=1.25):
    """Creates an illuminated glTF-native signage PBR material (row 0 = top)."""
    img = np.empty((h, w, 3), dtype=np.float32)
    img[:] = np.array(bg, dtype=np.float32)
    b = max(6, h // 18)
    img[:b, :] = accent
    img[-b:, :] = accent
    img[:, :b] = accent
    img[:, -b:] = accent
    n_lines = len(lines)
    total_h = h - b * 4
    slot_h = total_h / max(n_lines, 1)
    for idx, line in enumerate(lines):
        if not line:
            continue
        # Fit horizontally & vertically
        max_sc_y = max(2, int((slot_h * 0.76) / 7.0))
        max_sc_x = max(2, int(((w - b * 5) / max(len(line) * 6 - 1, 1))))
        sc = max(2, min(max_sc_y, max_sc_x))
        tw = (len(line) * 6 - 1) * sc
        th = 7 * sc
        x0 = (w - tw) // 2
        y0 = int(b * 2 + slot_h * idx + (slot_h - th) * 0.5)
        draw_text(img, line, x0, y0, sc, fg)
    # env_common._save_and_pack_array() already flips top-down arrays to bottom-up!
    alb = img.copy()
    if emission_strength <= 0.0:
        return ec.make_gltf_pbr(name, alb, roughness=0.28)
    return _make_emissive_sign(name, alb, emission_strength)


def _make_emissive_sign(name, alb_bottom_up, emission_strength):
    """Creates a glTF-native emissive textured sign (both Base Color & Emission Color)."""
    mat = ec.make_gltf_pbr(name, alb_bottom_up, roughness=0.28)
    nt = mat.node_tree
    bsdf = next(nd for nd in nt.nodes if nd.type == 'BSDF_PRINCIPLED')
    tex_node = next((nd for nd in nt.nodes if nd.type == 'TEX_IMAGE'), None)
    if tex_node is not None:
        if 'Emission Color' in bsdf.inputs:
            nt.links.new(tex_node.outputs['Color'], bsdf.inputs['Emission Color'])
        elif 'Emission' in bsdf.inputs:
            nt.links.new(tex_node.outputs['Color'], bsdf.inputs['Emission'])
        if 'Emission Strength' in bsdf.inputs:
            bsdf.inputs['Emission Strength'].default_value = float(emission_strength)
    return mat


def make_dock_pad_material(name, label="DOCK", accent=(0.14, 0.88, 0.36)):
    """Square top-down painted dock/landing pad texture with yellow/green hazard frame & 'H'/label."""
    S = 512
    img = np.empty((S, S, 3), dtype=np.float32)
    n = ec._fbm(S, S, 8, 4, seed=911)
    img[:] = ec._srgb_mix((0.18, 0.21, 0.24), (0.28, 0.31, 0.34), n)
    u = np.linspace(-1.0, 1.0, S, dtype=np.float32)
    xx, yy = np.meshgrid(u, u)
    # Hazard diagonal border band
    outer = (np.abs(xx) > 0.84) | (np.abs(yy) > 0.84)
    stripe = (((xx * 6.0 + yy * 6.0) % 1.0) < 0.5)
    img[outer & stripe] = np.array([0.94, 0.72, 0.06], dtype=np.float32)
    img[outer & (~stripe)] = np.array([0.08, 0.09, 0.11], dtype=np.float32)
    # Inner glowing green/accent frame + circle
    inner_box = ((np.abs(xx) > 0.74) & (np.abs(xx) < 0.80)) | ((np.abs(yy) > 0.74) & (np.abs(yy) < 0.80))
    inside = (np.abs(xx) < 0.80) & (np.abs(yy) < 0.80)
    img[inner_box & inside] = np.array(accent, dtype=np.float32)
    r = np.sqrt(xx * xx + yy * yy)
    ring = (r > 0.50) & (r < 0.58)
    img[ring] = np.array([0.94, 0.78, 0.12], dtype=np.float32)
    # Crosshair ticks
    tick = ((np.abs(xx) < 0.025) & (r > 0.58) & (r < 0.72)) | ((np.abs(yy) < 0.025) & (r > 0.58) & (r < 0.72))
    img[tick] = np.array(accent, dtype=np.float32)
    # Bold label text inside circle
    sc = max(4, min(11, int(360 / max(len(label) * 6 - 1, 1))))
    tw = (len(label) * 6 - 1) * sc
    th = 7 * sc
    draw_text(img, label, (S - tw) // 2, (S - th) // 2, sc, (0.94, 0.96, 0.95))
    return ec.make_gltf_pbr(name, img.copy(), roughness=0.58)


def add_panel_decal(name, pos_g, rot_deg_g, w, h, mat, col, parent=None, double_sided=False):
    """Upright quad facing local Godot +Z (Blender -Y) with un-mirrored left-to-right UVs."""
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()
    hw, hh = w * 0.5, h * 0.5
    verts = [
        bm.verts.new((-hw, 0.0, -hh)),
        bm.verts.new(( hw, 0.0, -hh)),
        bm.verts.new(( hw, 0.0,  hh)),
        bm.verts.new((-hw, 0.0,  hh)),
    ]
    uvs = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]
    f = bm.faces.new(verts)
    for loop, uv_c in zip(f.loops, uvs):
        loop[uv].uv = uv_c
    return ec.finalize_bmesh(name, bm, mat, col, parent, pos_g=pos_g, rot_deg_g=rot_deg_g,
                             smooth=False, auto_uv=False)


def add_top_quad(name, center_g, size_x, size_z, mat, col, parent=None, yaw_deg=0.0):
    """Horizontal quad facing +Y (Godot up) with un-mirrored top-down UVs (u=+X, v=-Z)."""
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()
    hx, hz = size_x * 0.5, size_z * 0.5
    # In Blender coords: X=x, Y=-z, Z=0
    verts = [
        bm.verts.new((-hx, -hz, 0.0)),  # Godot (-hx, +hz) -> u=0, v=0
        bm.verts.new(( hx, -hz, 0.0)),  # Godot (+hx, +hz) -> u=1, v=0
        bm.verts.new(( hx,  hz, 0.0)),  # Godot (+hx, -hz) -> u=1, v=1
        bm.verts.new((-hx,  hz, 0.0)),  # Godot (-hx, -hz) -> u=0, v=1
    ]
    uvs = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]
    f = bm.faces.new(verts)
    for loop, uv_c in zip(f.loops, uvs):
        loop[uv].uv = uv_c
    return ec.finalize_bmesh(name, bm, mat, col, parent, pos_g=center_g, rot_deg_g=(0, yaw_deg, 0),
                             smooth=False, auto_uv=False, ensure_upward=True)


def add_dock_zone_pad(name, center_g, size_x, size_z, mat_pad, mats, col, parent=None,
                      yaw_deg=0.0, thickness=0.14, add_beacons=True, label_desc="Kalkış & Ekipman Değişim Pisti"):
    """Adds a painted/lit ROV launch & equipment swap pad flush with center_g[1] top surface."""
    cx, cy, cz = center_g
    grp = ec.add_empty(name, center_g, col, parent, rot_deg_g=(0, yaw_deg, 0), size=0.5)
    # Recessed chamfered concrete/steel base slab (top at cy - 0.008)
    if thickness > 0.01:
        ec.add_box(f"{name}_Slab", (size_x + 0.36, thickness, size_z + 0.36),
                   (cx, cy - thickness * 0.5 - 0.004, cz),
                   mats["steel_dark"], col, grp, rot_deg_g=(0, yaw_deg, 0), bevel=0.018, uv_scale=0.35)
    # Crisp painted landing pad decal flush at cy + 0.012
    add_top_quad(f"{name}_PadDecal", (cx, cy + 0.012, cz), size_x, size_z, mat_pad, col, grp, yaw_deg=yaw_deg)
    # Corner glowing green/amber docking LED bollards
    if add_beacons:
        yr = math.radians(yaw_deg)
        ca, sa = math.cos(yr), math.sin(yr)
        hx, hz = size_x * 0.5 + 0.14, size_z * 0.5 + 0.14
        for i, (lx, lz) in enumerate([(-hx, -hz), (hx, -hz), (hx, hz), (-hx, hz)]):
            wx = cx + lx * ca + lz * sa
            wz = cz - lx * sa + lz * ca
            ec.add_cyl(f"{name}_Post_{i}", 0.11, 0.09, 0.34, (wx, cy + 0.17, wz),
                       mats["steel_dark"], col, grp, segs=10)
            ec.add_cyl(f"{name}_LED_{i}", 0.085, 0.085, 0.11, (wx, cy + 0.38, wz),
                       mats["led_green"] if lz < 0 else mats["led_amber"], col, grp, segs=10)
    radius_m = round(max(size_x, size_z) * 0.55, 2)
    return {"pos": [round(cx, 3), round(cy, 3), round(cz, 3)], "radius_m": radius_m, "label": label_desc}


def add_seabed_skirt(name, height_fn, x_min, x_max, z_min, z_max, drop_y, mat, col, parent=None,
                     nx=48, nz=42, flare_m=8.0, uv_scale=0.06):
    """Downward-flared perimeter skirt walls around an open terrain mesh so no void shows underneath."""
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()

    def build_edge(pts, out_dir):
        ox, oz = out_dir
        top_vs, bot_vs = [], []
        acc_len = [0.0]
        for i in range(1, len(pts)):
            acc_len.append(acc_len[-1] + math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]))
        for wx, wz in pts:
            wy = height_fn(wx, wz)
            top_vs.append(bm.verts.new(ec.g2b((wx, wy + 0.25, wz))))
            bot_vs.append(bm.verts.new(ec.g2b((wx + ox * flare_m, drop_y, wz + oz * flare_m))))
        for i in range(len(pts) - 1):
            a, b, c, d = top_vs[i], top_vs[i + 1], bot_vs[i + 1], bot_vs[i]
            f = bm.faces.new((a, b, c, d))
            f.smooth = True
            u0, u1 = acc_len[i] * uv_scale, acc_len[i + 1] * uv_scale
            h0 = (height_fn(pts[i][0], pts[i][1]) - drop_y) * uv_scale
            h1 = (height_fn(pts[i + 1][0], pts[i + 1][1]) - drop_y) * uv_scale
            for loop, uvc in zip(f.loops, [(u0, h0), (u1, h1), (u1, 0.0), (u0, 0.0)]):
                loop[uv].uv = uvc

    # Walk edges counter-clockwise from top so outward normals face away from center
    xs = [x_min + (x_max - x_min) * (i / nx) for i in range(nx + 1)]
    zs = [z_min + (z_max - z_min) * (i / nz) for i in range(nz + 1)]
    build_edge([(x, z_min) for x in xs[::-1]], (0.0, -1.0))  # North (-Z)
    build_edge([(x_min, z) for z in zs], (-1.0, 0.0))        # West (-X)
    build_edge([(x, z_max) for x in xs], (0.0, 1.0))         # South (+Z)
    build_edge([(x_max, z) for z in zs[::-1]], (1.0, 0.0))   # East (+X)

    # Also cap bottom floor well below world at drop_y so underside views never see sky
    b0 = bm.verts.new(ec.g2b((x_min - flare_m, drop_y, z_min - flare_m)))
    b1 = bm.verts.new(ec.g2b((x_max + flare_m, drop_y, z_min - flare_m)))
    b2 = bm.verts.new(ec.g2b((x_max + flare_m, drop_y, z_max + flare_m)))
    b3 = bm.verts.new(ec.g2b((x_min - flare_m, drop_y, z_max + flare_m)))
    fb = bm.faces.new((b0, b1, b2, b3))
    for loop, uvc in zip(fb.loops, [(0, 0), (1, 0), (1, 1), (0, 1)]):
        loop[uv].uv = uvc

    return ec.finalize_bmesh(name, bm, mat, col, parent, smooth=True, smooth_angle_deg=60.0, auto_uv=False)


def add_depth_marker_pylon(name, base_pos_g, label_text, mat_sign, mats, col, parent=None,
                           yaw_deg=0.0, beacon_key="led_amber", height=4.2):
    """Subsea illuminated pressure/depth marker pylon with legible sign plate."""
    bx, by, bz = base_pos_g
    grp = ec.add_empty(name, base_pos_g, col, parent, rot_deg_g=(0, yaw_deg, 0), size=0.45)
    ec.add_box(f"{name}_Base", (1.2, 0.35, 1.2), (bx, by + 0.14, bz),
               mats["concrete_marine"], col, grp, rot_deg_g=(0, yaw_deg, 0), bevel=0.03)
    ec.add_cyl(f"{name}_Mast", 0.11, 0.085, height, (bx, by + height * 0.5, bz),
               mats["safety_yellow"], col, grp, segs=12)
    yr = math.radians(yaw_deg)
    ox, oz = math.sin(yr) * 0.16, math.cos(yr) * 0.16
    ec.add_box(f"{name}_SignBox", (1.95, 0.85, 0.12), (bx + ox * 0.6, by + height * 0.72, bz + oz * 0.6),
               mats["steel_dark"], col, grp, rot_deg_g=(0, yaw_deg, 0))
    add_panel_decal(f"{name}_SignFace", (bx + ox * 1.05, by + height * 0.72, bz + oz * 1.05),
                    (0, yaw_deg, 0), 1.82, 0.74, mat_sign, col, grp)
    # Back face too so readable from either direction
    add_panel_decal(f"{name}_SignBack", (bx - ox * 0.25, by + height * 0.72, bz - oz * 0.25),
                    (0, yaw_deg + 180, 0), 1.82, 0.74, mat_sign, col, grp)
    ec.add_cyl(f"{name}_Beacon", 0.18, 0.16, 0.32, (bx, by + height + 0.16, bz),
               mats[beacon_key], col, grp, segs=12)
    return grp
