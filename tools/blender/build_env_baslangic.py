#!/usr/bin/env python3
"""
Builds Harita 1: 'Başlangıç' (~2x expanded: 240 m x 210 m, down to -42 m).
PRESERVES ALL 5 classic zone coordinates verbatim (Zone1_CalibrationDeck, 8 slalom rings,
Zone3_Pipeline, Zone4_OffshoreJacketRig, Zone5_DeepShipwreck + 3 vents + salvage).

Adds:
  - 176 x 154 seabed mesh spanning x: [-120, +120], z: [-165, +45] with steep canyon walls (|x| > 95)
  - Downward-flared perimeter SeabedSkirt down to -62 m (zero underside voids)
  - DockZone_Baslangic painted/lit launch & equipment swap pad on Zone1_CalibrationDeck
  - 3 outer discovery POIs:
      1) Deep Oil Wellhead ("Christmas Tree") @ (-58, -39, -110)
      2) Natural Reef Arch & Scattered Wreckage @ (+64, -26, -95)
      3) North Abyssal Canyon Pit @ (0, -42, -150) (z = -140..-160)
  - Complete Manifest v2 entry in environments_manifest.json

Strictly inside tools/blender/ (zero Godot files touched).
"""

import argparse
import math
import os
import random
import sys
import bpy
import bmesh
from mathutils import Vector

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import env_common as ec
import env_v2_helpers as v2

RENDERS_DIR = os.path.join(ec.OUT_ROOT, "renders_environments")


def clamp(v, a, b):
    return max(a, min(b, v))


def lerp(a, b, t):
    return a + (b - a) * t


def smoothstep(e0, e1, x):
    t = clamp((x - e0) / max(e1 - e0, 1e-6), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def get_seabed_height(x, z):
    """Exact match with UnderwaterWorld.get_seabed_height(x, z) across classic 5-zone arena,
    smoothly extended to 240 x 210 m with 3 new outer discovery zones & steep |x| > 95 walls."""
    shelf_t = clamp((-z - 6.0) / 48.0, 0.0, 1.0)
    base_y = lerp(-10.8, -31.8, shelf_t * shelf_t * (3.0 - 2.0 * shelf_t))

    d_calib = math.hypot(x, z + 2.0)
    calib_blend = math.exp(-(d_calib * d_calib) / 110.0)
    base_y = lerp(base_y, -10.6, calib_blend)

    d_pipe = math.hypot(x + 18.0, z + 22.0)
    pipe_blend = math.exp(-(d_pipe * d_pipe) / 145.0)
    base_y = lerp(base_y, -17.35, pipe_blend)

    d_wreck = math.hypot(x - 4.0, z + 50.0)
    wreck_blend = math.exp(-(d_wreck * d_wreck) / 120.0)
    base_y = lerp(base_y, -31.8, wreck_blend)

    # Outer zone blending (zero effect inside classic |x|<=40, -66<=z<=28!)
    outer_t = smoothstep(42.0, 74.0, max(abs(x), -z - 22.0))
    base_y = lerp(base_y, -33.2, outer_t * clamp((-z - 54.0) / 36.0, 0.0, 1.0))

    # 3 new outer discovery landmarks
    d_well = math.hypot(x + 58.0, z + 110.0)
    well_blend = math.exp(-(d_well * d_well) / 190.0)
    base_y = lerp(base_y, -39.0, well_blend)

    d_arch = math.hypot(x - 64.0, z + 95.0)
    arch_blend = math.exp(-(d_arch * d_arch) / 260.0)
    base_y = lerp(base_y, -26.0, arch_blend)

    d_pit = math.hypot(x * 0.42, z + 150.0)
    pit_blend = math.exp(-(d_pit * d_pit) / 165.0)
    base_y = lerp(base_y, -42.0, pit_blend)

    flat_mask = clamp(1.0 - max(calib_blend, pipe_blend, wreck_blend, well_blend, arch_blend, pit_blend), 0.15, 1.0)
    ridge = (math.sin(x * 0.11 + z * 0.08) * 1.45 + math.cos(x * 0.23 - z * 0.19) * 0.72) * flat_mask

    # Classic wall_boost strictly preserved inside classic zone, fades outside into wide open sea
    inner_keep = (1.0 - smoothstep(40.0, 66.0, abs(x))) * (1.0 - smoothstep(64.0, 86.0, -z))
    wall_boost = clamp((abs(x) - 34.0) * 0.18, 0.0, 7.5) * inner_keep

    # Natural rocky canyon perimeter walls for |x| > 95 & gentle north/south closing lips
    wob_x = math.sin(z * 0.065) * 4.5 + math.cos(z * 0.14) * 2.1
    canyon_x = smoothstep(93.0, 120.0, abs(x) + wob_x) * 28.5
    canyon_s = smoothstep(28.0, 45.0, z + math.sin(x * 0.07) * 3.0) * 9.5
    canyon_n = smoothstep(158.0, 166.0, -z + math.cos(x * 0.08) * 2.5) * 14.0
    return base_y + ridge + wall_boost + canyon_x + canyon_s + canyon_n


def build_seabed(root, mats, col):
    nx, nz = 176, 154
    x_min, x_max = -120.0, 120.0
    z_min, z_max = -165.0, 45.0
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    grid = []
    for iz in range(nz + 1):
        wz = lerp(z_min, z_max, iz / nz)
        row = []
        for ix in range(nx + 1):
            wx = lerp(x_min, x_max, ix / nx)
            wy = get_seabed_height(wx, wz)
            v = bm.verts.new(ec.g2b((wx, wy, wz)))
            row.append((v, wx * 0.14, wz * 0.14, wx, wy, wz))
        grid.append(row)
    for iz in range(nz):
        for ix in range(nx):
            a, b, c, d = grid[iz][ix], grid[iz][ix + 1], grid[iz + 1][ix + 1], grid[iz + 1][ix]
            f = bm.faces.new((a[0], d[0], c[0], b[0]))
            f.smooth = True
            avg_x = (a[3] + b[3] + c[3] + d[3]) * 0.25
            avg_y = (a[4] + b[4] + c[4] + d[4]) * 0.25
            avg_z = (a[5] + b[5] + c[5] + d[5]) * 0.25
            wob = math.sin(avg_z * 0.09) * 5.0 + math.cos(avg_x * 0.14) * 2.5
            is_rock = (abs(avg_x) + wob > 92.0) or (avg_z < -138.0 and avg_y < -37.5) or (math.hypot(avg_x - 64.0, avg_z + 95.0) < 16.0)
            f.material_index = 1 if is_rock else 0
            for loop, item in zip(f.loops, (a, d, c, b)):
                loop[uv_layer].uv = (item[1], item[2])
    obj = ec.finalize_bmesh("SeabedTerrain", bm, mats["sand_seabed"], col, root,
                            smooth=True, smooth_angle_deg=85.0, auto_uv=False, ensure_upward=True)
    ec.set_mat(obj, mats["rock_seabed"], 1)

    # Mandatory downward-flared perimeter SeabedSkirt down to -62 m
    v2.add_seabed_skirt("SeabedSkirt", get_seabed_height, x_min, x_max, z_min, z_max,
                        -62.0, mats["rock_seabed"], col, root, nx=40, nz=36, flare_m=12.0, uv_scale=0.05)
    return obj


def build_calib_deck(root, mats, col):
    deck = ec.add_empty("Zone1_CalibrationDeck", (0.0, -8.0, -2.0), col, root, size=0.5)
    ec.add_box("CalibSlab_Base", (16.0, 0.56, 16.0), (0.0, -8.02, -2.0),
               mats["concrete_marine"], col, deck, bevel=0.05, uv_scale=0.35)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()
    y_top = -7.732
    pts = [((-7.8, y_top, -9.8), (0, 1)), ((7.8, y_top, -9.8), (1, 1)),
           ((7.8, y_top, 5.8), (1, 0)), ((-7.8, y_top, 5.8), (0, 0))]
    vs = [bm.verts.new(ec.g2b(p)) for p, _ in pts]
    f = bm.faces.new((vs[0], vs[3], vs[2], vs[1]))
    for loop, (_, uv_c) in zip(f.loops, (pts[0], pts[3], pts[2], pts[1])):
        loop[uv].uv = uv_c
    ec.finalize_bmesh("CalibSlab_TopGrid", bm, mats["calib_pad_16x16"], col, deck, auto_uv=False, ensure_upward=True)

    # Painted/lit DockZone_Baslangic launch & equipment swap pad (clear center-south area on CalibSlab!)
    dock_info = v2.add_dock_zone_pad(
        "DockZone_Baslangic", (0.0, -7.728, 1.8), 4.2, 4.2,
        mats["dock_pad_baslangic"], mats, col, deck, yaw_deg=0.0, thickness=0.0,
        label_desc="Başlangıç Kalkış & Ekipman Değişim Pisti",
    )

    pier_coords = [(-6.2, -8.2), (6.2, -8.2), (-6.2, 4.2), (6.2, 4.2), (-6.2, -2.0), (6.2, -2.0), (0.0, -2.0)]
    for i, (px, pz) in enumerate(pier_coords):
        fy = get_seabed_height(px, pz) - 0.6
        top_y = -8.25
        h = top_y - fy
        ec.add_cyl(f"CalibPier_{i}", 0.88, 0.62, h, (px, fy + h * 0.5, pz),
                   mats["concrete_marine"], col, deck, segs=12, uv_scale=0.35)
        ec.add_cyl(f"CalibPierFoot_{i}", 1.25, 0.96, 0.45, (px, fy + 0.65, pz),
                   mats["concrete_dam"], col, deck, segs=12, uv_scale=0.35)

    for nm, sz, pos in [
        ("Curb_N", (16.3, 0.22, 0.30), (0.0, -7.68, -9.95)),
        ("Curb_S", (16.3, 0.22, 0.30), (0.0, -7.68, 5.95)),
        ("Curb_W", (0.30, 0.22, 16.3), (-7.95, -7.68, -2.0)),
        ("Curb_E", (0.30, 0.22, 16.3), (7.95, -7.68, -2.0)),
    ]:
        ec.add_box(nm, sz, pos, mats["hazard_crimson"], col, deck, bevel=0.03, uv_scale=0.6)
    for ci, (cx, cz) in enumerate([(-7.75, -9.75), (7.75, -9.75), (-7.75, 5.75), (7.75, 5.75)]):
        ec.add_cyl(f"CalibBollard_{ci}", 0.16, 0.13, 0.52, (cx, -7.45, cz), mats["steel_dark"], col, deck, segs=12)
        ec.add_cyl(f"CalibBollardLED_{ci}", 0.10, 0.10, 0.12, (cx, -7.14, cz), mats["led_green"], col, deck, segs=10)

    bx, bz = -5.6, -2.0
    ec.add_box("CalibEasel_Base", (0.75, 0.08, 1.75), (bx, -7.69, bz), mats["steel_dark"], col, deck)
    for dz in (-0.68, 0.68):
        ec.add_strut(f"CalibEasel_LegF_{dz}", (bx + 0.22, -7.66, bz + dz), (bx + 0.02, -6.52, bz + dz), 0.028, mats["steel_stainless"], col, deck)
        ec.add_strut(f"CalibEasel_LegB_{dz}", (bx - 0.30, -7.66, bz + dz), (bx - 0.02, -6.55, bz + dz), 0.024, mats["steel_stainless"], col, deck)
    ec.add_box("CalibEasel_Frame", (1.68, 1.18, 0.06), (bx + 0.08, -7.02, bz), mats["steel_dark"], col, deck, rot_deg_g=(10, -90, 0))
    ec.add_curved_decal("CalibEasel_Face", (bx + 0.118, -7.013, bz), (10, -90, 0), 1.58, 1.08, mats["calib_board"], col, deck)

    px, pz = 4.5, -4.5
    pole = ec.add_empty("CalibrationDepthPole", (px, -7.73, pz), col, deck)
    ec.add_cyl("DepthPole_Base", 0.42, 0.38, 0.08, (px, -7.69, pz), mats["steel_dark"], col, pole, segs=14)
    for gi in range(4):
        a = gi * math.pi * 0.5
        ec.add_strut(f"DepthPole_Gus_{gi}", (px + math.cos(a) * 0.32, -7.65, pz + math.sin(a) * 0.32),
                     (px + math.cos(a) * 0.08, -7.25, pz + math.sin(a) * 0.08), 0.022, mats["steel_dark"], col, pole)
    ec.add_cyl("DepthPole_Mast", 0.085, 0.070, 7.9, (px, -3.78, pz), mats["steel_stainless"], col, pole, segs=14)
    for m in range(1, 8):
        ym = -float(m)
        ec.add_cyl(f"DepthPole_Band_{m}m", 0.125, 0.125, 0.10, (px, ym, pz),
                   mats["led_red"] if m % 2 == 0 else mats["led_green"], col, pole, segs=12)
        if m < 7:
            ec.add_cyl(f"DepthPole_Half_{m}", 0.098, 0.098, 0.05, (px, ym - 0.5, pz), mats["safety_yellow"], col, pole, segs=10)
    ec.add_cyl("DepthPole_Buoy", 0.24, 0.18, 0.38, (px, 0.12, pz), mats["safety_orange"], col, pole, segs=14, bevel=0.03)

    rx, ry, rz = 2.6, -7.42, -3.2
    bask = ec.add_empty("RecoveryBasket", (rx, ry, rz), col, deck)
    ec.add_box("Basket_Floor", (1.52, 0.08, 1.52), (rx, ry - 0.26, rz), mats["steel_dark"], col, bask)
    for sx in (-0.72, 0.72):
        for sz in (-0.72, 0.72):
            ec.add_strut(f"Basket_Post_{sx}_{sz}", (rx + sx, ry - 0.24, rz + sz), (rx + sx * 1.12, ry + 0.26, rz + sz * 1.12), 0.038, mats["hazard_crimson"], col, bask)
            ec.add_cyl(f"Basket_LED_{sx}_{sz}", 0.055, 0.055, 0.08, (rx + sx * 1.12, ry + 0.32, rz + sz * 1.12), mats["led_green"], col, bask, segs=10)
    for lvl, sc in [(ry - 0.06, 1.04), (ry + 0.22, 1.12)]:
        h = 0.72 * sc
        ec.add_strut(f"Basket_RN_{lvl}", (rx - h, lvl, rz - h), (rx + h, lvl, rz - h), 0.030, mats["safety_yellow"], col, bask)
        ec.add_strut(f"Basket_RS_{lvl}", (rx - h, lvl, rz + h), (rx + h, lvl, rz + h), 0.030, mats["safety_yellow"], col, bask)
        ec.add_strut(f"Basket_RW_{lvl}", (rx - h, lvl, rz - h), (rx - h, lvl, rz + h), 0.030, mats["safety_yellow"], col, bask)
        ec.add_strut(f"Basket_RE_{lvl}", (rx + h, lvl, rz - h), (rx + h, lvl, rz + h), 0.030, mats["safety_yellow"], col, bask)
    for si in range(-5, 6):
        ec.add_box(f"Basket_Slat_{si}", (1.42, 0.02, 0.04), (rx, ry - 0.21, rz + si * 0.12), mats["steel_stainless"], col, bask)
    ec.add_empty("Spawn_Sample_Training", (-1.8, -7.52, -3.6), col, deck)
    ec.add_cyl("Sample_Training_Ref", 0.065, 0.065, 0.26, (-1.8, -7.58, -3.6), mats["safety_green"], col, deck, segs=12)
    return dock_info


def _add_lofted_pontoon(name, center_x, y0, z_center, length, width, height, mat_top, mat_bot, col, parent):
    bm = bmesh.new()
    stations = [
        (-0.50, 0.04, 0.05, 0.45),
        (-0.40, 0.36, -0.45, 0.48),
        (-0.22, 0.48, -0.50, 0.48),
        (0.18,  0.50, -0.50, 0.48),
        (0.42,  0.46, -0.44, 0.46),
        (0.50,  0.42, -0.36, 0.44),
    ]
    rings = []
    for zf, hwf, ky, dy in stations:
        wz = z_center + zf * length
        hw = max(0.03, hwf * width)
        pts2 = [
            (0.0, ky), (0.65, ky * 0.82), (0.98, -0.05), (1.0, dy * 0.85), (0.82, dy),
            (-0.82, dy), (-1.0, dy * 0.85), (-0.98, -0.05), (-0.65, ky * 0.82),
        ]
        rings.append([bm.verts.new(ec.g2b((center_x + px * hw, y0 + py * height, wz))) for px, py in pts2])
    n = len(rings[0])
    for k in range(len(rings) - 1):
        for i in range(n):
            j = (i + 1) % n
            f = bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
            f.material_index = 1 if i in (0, 1, 7, 8) else 0
    bm.faces.new(rings[0][::-1])
    bm.faces.new(rings[-1])
    obj = ec.finalize_bmesh(name, bm, mat_top, col, parent, smooth=True, smooth_angle_deg=36.0, uv_scale=0.5)
    ec.set_mat(obj, mat_bot, 1)
    return obj


def build_catamaran_and_tms(root, mats, col):
    cx, cy, cz = 0.0, 0.12, 3.3
    boat = ec.add_empty("ResearchCatamaran", (cx, cy, cz), col, root, size=0.5)
    for sx in (-1.28, 1.28):
        _add_lofted_pontoon(f"Cat_Pontoon_{sx}", sx, cy - 0.04, cz, 5.8, 0.72, 0.62,
                            mats["boat_white"], mats["boat_antifoul"], col, boat)
        ec.add_box(f"Cat_Strake_{sx}", (0.09, 0.09, 4.9), (sx + (0.37 if sx > 0 else -0.37), cy + 0.18, cz + 0.08),
                   mats["rubber_black"], col, boat)
    ec.add_box("Cat_MainDeck", (3.32, 0.20, 4.6), (cx, cy + 0.30, cz + 0.05), mats["steel_dark"], col, boat, bevel=0.02)
    ec.add_box("Cat_DeckTrim", (3.38, 0.10, 4.66), (cx, cy + 0.36, cz + 0.05), mats["boat_crimson"], col, boat)
    rail_y1, rail_y2 = cy + 0.78, cy + 1.15
    for sx in (-1.58, 1.58):
        for dz in (-2.05, -0.85, 0.45, 1.95):
            ec.add_strut(f"Cat_Stan_{sx}_{dz}", (sx, cy + 0.40, cz + dz), (sx, rail_y2, cz + dz), 0.022, mats["steel_stainless"], col, boat, segs=8)
        for ry in (rail_y1, rail_y2):
            ec.add_strut(f"Cat_Rail_{sx}_{ry}", (sx, ry, cz - 2.05), (sx, ry, cz + 1.95), 0.020, mats["steel_stainless"], col, boat, segs=8)
    for ry in (rail_y1, rail_y2):
        ec.add_strut(f"Cat_RailAft_{ry}", (-1.58, ry, cz + 1.95), (1.58, ry, cz + 1.95), 0.020, mats["steel_stainless"], col, boat, segs=8)
    ec.add_box("Cat_Cabin", (2.10, 1.18, 1.95), (cx, cy + 0.98, cz + 0.92), mats["boat_white"], col, boat, bevel=0.05)
    ec.add_box("Cat_CabinRoof", (2.28, 0.12, 2.24), (cx, cy + 1.60, cz + 0.86), mats["boat_crimson"], col, boat, bevel=0.02)
    ec.add_box("Cat_Windshield", (1.84, 0.52, 0.07), (cx, cy + 1.16, cz - 0.06), mats["glass_tinted"], col, boat, rot_deg_g=(-8, 0, 0))
    for sx in (-1.06, 1.06):
        ec.add_box(f"Cat_SideWin_{sx}", (0.06, 0.44, 1.25), (sx, cy + 1.16, cz + 0.88), mats["glass_tinted"], col, boat)
    ec.add_cyl("Cat_Mast", 0.055, 0.038, 1.15, (cx, cy + 2.18, cz + 1.12), mats["steel_stainless"], col, boat, segs=10)
    ec.add_cyl("Cat_Radome", 0.34, 0.32, 0.22, (cx, cy + 2.48, cz + 1.02), mats["boat_white"], col, boat, segs=16)
    ec.add_cyl("Cat_NavPort", 0.06, 0.06, 0.08, (-1.12, cy + 1.68, cz + 0.05), mats["led_red"], col, boat, segs=10)
    ec.add_cyl("Cat_NavStbd", 0.06, 0.06, 0.08, (1.12, cy + 1.68, cz + 0.05), mats["led_green"], col, boat, segs=10)

    ec.add_box("Cat_WinchBase", (1.15, 0.14, 0.82), (cx, cy + 0.46, cz - 0.65), mats["steel_dark"], col, boat)
    for sx in (-0.48, 0.48):
        ec.add_cyl(f"Cat_WinchFlange_{sx}", 0.36, 0.36, 0.06, (sx, cy + 0.86, cz - 0.65), mats["steel_dark"], col, boat, rot_deg_g=(0, 0, 90), segs=16)
    ec.add_cyl("Cat_WinchDrum", 0.28, 0.28, 0.88, (cx, cy + 0.86, cz - 0.65), mats["safety_yellow"], col, boat, rot_deg_g=(0, 0, 90), segs=16)
    for sx in (-0.88, 0.88):
        ec.add_strut(f"Cat_AFrameLeg_{sx}", (sx, cy + 0.40, cz - 1.55), (sx * 0.72, cy + 2.25, cz - 0.90), 0.065, mats["steel_dark"], col, boat, segs=10)
        ec.add_strut(f"Cat_AFrameCyl_{sx}", (sx, cy + 0.46, cz - 0.95), (sx * 0.80, cy + 1.48, cz - 1.18), 0.040, mats["steel_stainless"], col, boat, segs=8)
    ec.add_strut("Cat_AFrameBeam", (-0.72, cy + 2.25, cz - 0.90), (0.72, cy + 2.25, cz - 0.90), 0.072, mats["hazard_yellow"], col, boat, segs=12)
    ec.add_cyl("Cat_Sheave", 0.16, 0.16, 0.09, (cx, cy + 2.08, cz - 0.90), mats["safety_orange"], col, boat, rot_deg_g=(0, 0, 90), segs=12)

    tx, ty, tz = 0.0, -2.05, 2.4
    tms = ec.add_empty("SubseaTMSCage", (tx, ty, tz), col, root, size=0.4)
    ec.add_strut("TMS_HoistCable", (tx, cy + 2.05, tz), (tx, ty + 0.62, tz), 0.026, mats["steel_dark"], col, tms, segs=8)
    ec.add_box("TMS_FoamCrown", (1.36, 0.22, 1.36), (tx, ty + 0.60, tz), mats["safety_yellow"], col, tms, bevel=0.04)
    ec.add_box("TMS_RoofSkirt", (1.42, 0.14, 1.42), (tx, ty + 0.44, tz), mats["hazard_crimson"], col, tms)
    ec.add_cyl("TMS_InnerReel", 0.46, 0.46, 0.24, (tx, ty + 0.34, tz), mats["safety_orange"], col, tms, segs=16)
    ec.add_box("TMS_BaseSkid", (1.40, 0.09, 1.40), (tx, ty - 0.56, tz), mats["steel_dark"], col, tms)
    for si in range(-4, 5):
        ec.add_box(f"TMS_BaseSlat_{si}", (1.30, 0.02, 0.05), (tx, ty - 0.505, tz + si * 0.14), mats["steel_stainless"], col, tms)
    for sx in (-0.62, 0.62):
        for sz in (-0.62, 0.62):
            ec.add_strut(f"TMS_Leg_{sx}_{sz}", (tx + sx, ty - 0.54, tz + sz), (tx + sx, ty + 0.44, tz + sz), 0.036, mats["steel_stainless"], col, tms, segs=10)
            ec.add_cyl(f"TMS_LED_{sx}_{sz}", 0.048, 0.048, 0.07, (tx + sx, ty + 0.36, tz + sz), mats["led_green"], col, tms, segs=10)
        ec.add_strut(f"TMS_SideRail_{sx}", (tx + sx, ty - 0.08, tz - 0.62), (tx + sx, ty - 0.08, tz + 0.62), 0.024, mats["safety_yellow"], col, tms, segs=8)
    ec.add_strut("TMS_RearRail", (tx - 0.62, ty - 0.08, tz + 0.62), (tx + 0.62, ty - 0.08, tz + 0.62), 0.024, mats["safety_yellow"], col, tms, segs=8)
    ec.add_cyl("TMS_Fairlead", 0.09, 0.04, 0.14, (0.0, -1.66, 1.82), mats["steel_stainless"], col, tms, rot_deg_g=(90, 0, 0), segs=14)
    ec.add_empty("TetherAnchor", (0.0, -1.66, 1.82), col, root)
    ec.add_empty("Spawn_ROV", (0.0, -2.20, 0.0), col, root)


def build_slalom_rings(root, mats, col):
    ring_positions = [
        (6.0, -3.5, -8.0), (11.0, -5.5, -13.0), (16.0, -8.0, -17.0), (21.0, -6.5, -22.0),
        (24.0, -10.0, -27.0), (19.0, -13.0, -32.0), (13.0, -11.0, -36.0), (8.0, -9.0, -40.0),
    ]
    yaws = [-20.0, -35.0, -25.0, 10.0, 35.0, 40.0, 20.0, 0.0]
    grp = ec.add_empty("Zone2_SlalomRings", (0, 0, 0), col, root)
    for i, (pos, yaw) in enumerate(zip(ring_positions, yaws)):
        rn = ec.add_empty(f"SlalomRing_{i}", pos, col, grp, rot_deg_g=(0, yaw, 0), size=0.35)
        bm = bmesh.new()
        r_maj, r_min = 1.285, 0.115
        nm, ns = 24, 10
        rings = []
        for a_i in range(nm):
            a = (a_i / nm) * 2.0 * math.pi
            ca, sa = math.cos(a), math.sin(a)
            ring = [bm.verts.new((ca * (r_maj + r_min * math.cos((b_i / ns) * 2.0 * math.pi)),
                                  r_min * math.sin((b_i / ns) * 2.0 * math.pi),
                                  sa * (r_maj + r_min * math.cos((b_i / ns) * 2.0 * math.pi))))
                    for b_i in range(ns)]
            rings.append(ring)
        for a_i in range(nm):
            an = (a_i + 1) % nm
            is_float = (a_i % 6 in (0, 1))
            for b_i in range(ns):
                bn = (b_i + 1) % ns
                f = bm.faces.new((rings[a_i][b_i], rings[an][b_i], rings[an][bn], rings[a_i][bn]))
                f.material_index = 1 if is_float else 0
        obj = ec.finalize_bmesh(f"SlalomRing_{i}_Hoop", bm, mats["safety_red"], col, rn,
                                pos_g=pos, rot_deg_g=(0, yaw, 0), smooth=True, uv_scale=1.2)
        ec.set_mat(obj, mats["hazard_yellow"], 1)
        yr = math.radians(yaw)
        cy_, sy_ = math.cos(yr), math.sin(yr)
        for k in range(4):
            ka = k * math.pi * 0.5
            lx, ly = math.cos(ka) * 1.42, math.sin(ka) * 1.42
            ec.add_cyl(f"SlalomRing_{i}_LED_{k}", 0.065, 0.065, 0.09,
                       (pos[0] + lx * cy_, pos[1] + ly, pos[2] - lx * sy_),
                       mats["led_green"] if k % 2 == 0 else mats["led_amber"], col, rn, segs=8)
        fy = get_seabed_height(pos[0], pos[2])
        ec.add_strut(f"SlalomRing_{i}_Cable", (pos[0], pos[1] - 1.38, pos[2]), (pos[0], fy + 0.15, pos[2]),
                     0.022, mats["steel_dark"], col, rn, segs=6)
        ec.add_box(f"SlalomRing_{i}_Anchor", (0.72, 0.42, 0.72), (pos[0], fy + 0.16, pos[2]),
                   mats["concrete_marine"], col, rn)
    return ring_positions


def build_pipeline_zone(root, mats, col):
    px, py, pz = -18.0, -16.0, -22.0
    yaw = -35.0
    yr = math.radians(yaw)
    cy_, sy_ = math.cos(yr), math.sin(yr)
    def to_w(lx, ly, lz):
        return (px + lx * cy_ + lz * sy_, py + ly, pz - lx * sy_ + lz * cy_)

    grp = ec.add_empty("Zone3_Pipeline", (px, py, pz), col, root, rot_deg_g=(0, yaw, 0), size=0.5)
    ec.add_cyl("Pipeline_Main", 0.45, 0.45, 28.0, (px, py, pz), mats["pipe_yellow"], col, grp,
               rot_deg_g=(90, yaw, 0), segs=22, uv_scale=0.32)
    for s_i in range(-12, 13, 6):
        fz = s_i + 2.8
        ec.add_cyl(f"Pipe_Flange_{s_i}", 0.56, 0.56, 0.16, to_w(0, 0, fz),
                   mats["steel_dark"], col, grp, rot_deg_g=(90, yaw, 0), segs=18)
        for bi in range(8):
            ba = (bi / 8) * 2.0 * math.pi
            ec.add_cyl(f"Pipe_Bolt_{s_i}_{bi}", 0.025, 0.025, 0.22,
                       to_w(math.cos(ba) * 0.51, math.sin(ba) * 0.51, fz),
                       mats["steel_stainless"], col, grp, rot_deg_g=(90, yaw, 0), segs=6)
        ec.add_cyl(f"Pipe_Anode_{s_i}", 0.485, 0.485, 0.36, to_w(0, 0, s_i + 1.1),
                   mats["anode_zinc"], col, grp, rot_deg_g=(90, yaw, 0), segs=16)
        sp = to_w(0, 0, s_i)
        fy = get_seabed_height(sp[0], sp[2]) - 0.35
        sh = (py - 0.36) - fy
        ec.add_box(f"Pipe_Saddle_{s_i}", (1.85, sh, 0.96), (sp[0], fy + sh * 0.5, sp[2]),
                   mats["concrete_marine"], col, grp, rot_deg_g=(0, yaw, 0), uv_scale=0.4)
        for sx in (-0.64, 0.64):
            ec.add_box(f"Pipe_Cheek_{s_i}_{sx}", (0.48, 0.46, 0.88), to_w(sx, -0.22, s_i),
                       mats["concrete_dam"], col, grp, rot_deg_g=(0, yaw, 0))

    valve_pos = []
    for vi, z_off in enumerate([-9.5, -3.5, 3.5, 9.5]):
        vp = to_w(0.0, 0.52, z_off)
        valve_pos.append(vp)
        ec.add_empty(f"LeakValve_{vi}", vp, col, grp)
        ec.add_cyl(f"ValveBonnet_{vi}", 0.16, 0.11, 0.34, to_w(0, 0.54, z_off), mats["steel_dark"], col, grp, segs=12)
        ec.add_cyl(f"ValveFlange_{vi}", 0.22, 0.22, 0.06, to_w(0, 0.44, z_off), mats["steel_dark"], col, grp, segs=12)
        ec.add_spoked_valve(f"ValveWheel_{vi}", to_w(0, 0.78, z_off), 0.21, mats["safety_red"], col, grp)
        for sx in (-0.68, 0.68):
            for sz in (-0.58, 0.58):
                lp = to_w(sx, 0.0, z_off + sz)
                fy_leg = get_seabed_height(lp[0], lp[2]) - 0.15
                ec.add_strut(f"PLET_P_{vi}_{sx}_{sz}", (lp[0], fy_leg, lp[2]), to_w(sx, 0.62, z_off + sz),
                             0.042, mats["safety_yellow"], col, grp, segs=8)
        for sx in (-0.68, 0.68):
            ec.add_strut(f"PLET_T_{vi}_{sx}", to_w(sx, 0.62, z_off - 0.58), to_w(sx, 0.62, z_off + 0.58),
                         0.038, mats["safety_yellow"], col, grp, segs=8)
        ec.add_cyl(f"ValveBeacon_{vi}", 0.09, 0.09, 0.14, to_w(0.45, 0.66, z_off), mats["led_red"], col, grp, segs=10)
    return valve_pos


def build_jacket_rig(root, mats, col):
    rx, rz = -7.5, -32.0
    ry = get_seabed_height(rx, rz)
    h_tower = 14.5
    rig = ec.add_empty("Zone4_OffshoreJacketRig", (rx, ry, rz), col, root, size=0.6)
    hw = 1.85
    for sx in (-hw, hw):
        for sz in (-hw, hw):
            ly = get_seabed_height(rx + sx, rz + sz) - 0.4
            lh = (ry + h_tower) - ly
            ec.add_cyl(f"Rig_Leg_{sx}_{sz}", 0.28, 0.21, lh, (rx + sx, ly + lh * 0.5, rz + sz),
                       mats["steel_rusted"], col, rig, segs=12, uv_scale=0.35)
            ec.add_box(f"Rig_MudMat_{sx}_{sz}", (1.35, 0.36, 1.35), (rx + sx, ly + 0.45, rz + sz),
                       mats["concrete_dam"], col, rig)
    tiers = [0.6, 3.8, 7.6, 11.5]
    for ti in range(len(tiers)):
        y_lvl = ry + tiers[ti]
        for sz in (-hw, hw):
            ec.add_strut(f"Rig_HX_{ti}_{sz}", (rx - hw, y_lvl, rz + sz), (rx + hw, y_lvl, rz + sz), 0.11, mats["steel_rusted"], col, rig, segs=8)
        for sx in (-hw, hw):
            ec.add_strut(f"Rig_HZ_{ti}_{sx}", (rx + sx, y_lvl, rz - hw), (rx + sx, y_lvl, rz + hw), 0.11, mats["steel_rusted"], col, rig, segs=8)
        if ti > 0:
            ec.add_box(f"Rig_Anode_{ti}_S", (0.62, 0.16, 0.22), (rx + 0.95, y_lvl + 0.14, rz + hw), mats["anode_zinc"], col, rig)
            ec.add_box(f"Rig_Anode_{ti}_N", (0.62, 0.16, 0.22), (rx - 0.95, y_lvl + 0.14, rz - hw), mats["anode_zinc"], col, rig)
            y0 = ry + tiers[ti - 1]
            for fi, (p0, p1) in enumerate([
                ((-hw, y0, hw), (hw, y_lvl, hw)), ((hw, y0, hw), (-hw, y_lvl, hw)),
                ((-hw, y0, -hw), (hw, y_lvl, -hw)), ((hw, y0, -hw), (-hw, y_lvl, -hw)),
                ((-hw, y0, -hw), (-hw, y_lvl, hw)), ((-hw, y0, hw), (-hw, y_lvl, -hw)),
                ((hw, y0, -hw), (hw, y_lvl, hw)), ((hw, y0, hw), (hw, y_lvl, -hw)),
            ]):
                ec.add_strut(f"Rig_X_{ti}_{fi}", (rx + p0[0], p0[1], rz + p0[2]), (rx + p1[0], p1[1], rz + p1[2]), 0.072, mats["steel_rusted"], col, rig, segs=8)
    for cx, cz in [(-0.28, -0.28), (0.28, -0.28), (-0.28, 0.28), (0.28, 0.28)]:
        ec.add_cyl(f"Rig_Riser_{cx}_{cz}", 0.11, 0.11, h_tower - 0.5, (rx + cx, ry + h_tower * 0.5, rz + cz), mats["pipe_yellow"], col, rig, segs=10)
    for y_c in [2.2, 5.7, 9.6, 13.0]:
        ec.add_box(f"Rig_RiserClamp_{y_c}", (1.05, 0.18, 1.05), (rx, ry + y_c, rz), mats["steel_dark"], col, rig)
    py_ = ry + 11.55
    ec.add_box("Rig_Platform", (4.2, 0.14, 4.2), (rx, py_, rz), mats["steel_dark"], col, rig)
    ph = 2.02
    for sx in (-ph, 0.0, ph):
        for sz in (-ph, ph):
            ec.add_strut(f"Rig_RPost_{sx}_{sz}", (rx + sx, py_, rz + sz), (rx + sx, py_ + 1.05, rz + sz), 0.03, mats["safety_yellow"], col, rig, segs=6)
    for ry_r in (py_ + 0.55, py_ + 1.05):
        ec.add_strut(f"Rig_RN_{ry_r}", (rx - ph, ry_r, rz - ph), (rx + ph, ry_r, rz - ph), 0.028, mats["safety_yellow"], col, rig, segs=6)
        ec.add_strut(f"Rig_RS_{ry_r}", (rx - ph, ry_r, rz + ph), (rx + ph, ry_r, rz + ph), 0.028, mats["safety_yellow"], col, rig, segs=6)
        ec.add_strut(f"Rig_RW_{ry_r}", (rx - ph, ry_r, rz - ph), (rx - ph, ry_r, rz + ph), 0.028, mats["safety_yellow"], col, rig, segs=6)
        ec.add_strut(f"Rig_RE_{ry_r}", (rx + ph, ry_r, rz - ph), (rx + ph, ry_r, rz + ph), 0.028, mats["safety_yellow"], col, rig, segs=6)
    ec.add_box("Rig_JunctionBox", (0.72, 0.85, 0.45), (rx - 0.9, py_ + 0.50, rz - 0.9), mats["safety_orange"], col, rig)
    ec.add_cyl("Rig_BeaconMast", 0.09, 0.06, 1.2, (rx, ry + h_tower + 0.6, rz), mats["steel_dark"], col, rig, segs=10)
    ec.add_cyl("Rig_Beacon", 0.20, 0.18, 0.32, (rx, ry + h_tower + 1.32, rz), mats["led_red"], col, rig, segs=12)


def build_shipwreck_and_vents(root, mats, col):
    wx, wy, wz = 4.0, -30.4, -50.0
    wrot = (4.0, 22.0, -8.0)
    wreck = ec.add_empty("Zone5_DeepShipwreck", (wx, wy, wz), col, root, rot_deg_g=wrot, size=0.6)
    bm = bmesh.new()
    stations = [
        (-6.8, 0.06, -0.2, 1.85), (-5.2, 1.25, -1.15, 1.55), (-2.8, 2.15, -1.35, 1.28),
        (1.0,  2.28, -1.35, 1.18), (4.6,  2.05, -1.18, 1.22), (6.6,  1.65, -0.65, 1.35),
    ]
    rings = []
    for lz, hw, ky, dy in stations:
        pts2 = [
            (0.0, ky), (0.55 * hw, ky * 0.85), (0.94 * hw, -0.1), (hw, dy),
            (0.88 * hw, dy), (0.85 * hw, dy - 0.38),
            (-0.85 * hw, dy - 0.38), (-0.88 * hw, dy),
            (-hw, dy), (-0.94 * hw, -0.1), (-0.55 * hw, ky * 0.85),
        ]
        rings.append([bm.verts.new(ec.g2b((px, py, lz))) for px, py in pts2])
    n = len(rings[0])
    for k in range(len(rings) - 1):
        for i in range(n):
            j = (i + 1) % n
            f = bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
            f.material_index = 1 if i == 5 else 0
    bm.faces.new(rings[0][::-1])
    bm.faces.new(rings[-1])
    hull_obj = ec.finalize_bmesh("Wreck_Hull", bm, mats["hull_wreck"], col, wreck,
                                 pos_g=(wx, wy, wz), rot_deg_g=wrot, smooth=True, smooth_angle_deg=38.0, uv_scale=0.35)
    ec.set_mat(hull_obj, mats["steel_rusted"], 1)

    rm = ec.grot_to_bmat(wrot)
    w_origin = ec.g2b((wx, wy, wz))
    def wpos(lx, ly, lz):
        return ec.b2g(w_origin + rm @ ec.g2b((lx, ly, lz)))

    ec.add_box("Wreck_Hatch", (2.4, 0.55, 3.2), wpos(0, 1.05, -2.0), mats["steel_rusted"], col, wreck, rot_deg_g=wrot)
    ec.add_box("Wreck_HatchLid", (2.5, 0.14, 1.6), wpos(-0.4, 1.38, -2.6), mats["steel_dark"], col, wreck, rot_deg_g=(8, 32, -16))
    ec.add_box("Wreck_BridgeLower", (3.2, 1.65, 3.1), wpos(0, 1.72, 2.7), mats["hull_wreck"], col, wreck, rot_deg_g=wrot, uv_scale=0.22)
    ec.add_box("Wreck_BridgeUpper", (2.4, 1.15, 2.1), wpos(0, 2.95, 2.5), mats["steel_rusted"], col, wreck, rot_deg_g=wrot, uv_scale=0.24)
    ec.add_box("Wreck_BridgeRoof", (2.68, 0.14, 2.38), wpos(0, 3.55, 2.45), mats["steel_dark"], col, wreck, rot_deg_g=wrot)
    for lx in (-0.72, 0.0, 0.72):
        ec.add_box(f"Wreck_Win_{lx}", (0.48, 0.42, 0.08), wpos(lx, 3.02, 1.44), mats["rubber_black"], col, wreck, rot_deg_g=wrot)
    ec.add_hollow_pipe_segment("Wreck_Funnel", 0.42, 0.60, 2.4, wpos(0, 3.85, 3.9), (104, 22, -8),
                               mats["steel_dark"], col, wreck, segs=16, uv_scale=0.35, mat_inner=mats["rubber_black"])
    ec.add_hollow_pipe_segment("Wreck_FunnelBand", 0.59, 0.63, 0.38, wpos(0, 4.35, 4.02), (104, 22, -8),
                               mats["boat_crimson"], col, wreck, segs=16, uv_scale=0.35)
    ec.add_strut("Wreck_Mast", wpos(0, 1.0, -0.3), wpos(1.1, 6.2, -1.6), 0.15, mats["steel_dark"], col, wreck, segs=10, r1=0.06)
    ec.add_strut("Wreck_CrossTree", wpos(-0.7, 4.5, -1.2), wpos(2.1, 4.8, -1.2), 0.055, mats["steel_dark"], col, wreck, segs=8)
    ec.add_cyl("Wreck_PropHub", 0.22, 0.14, 0.42, wpos(0, -0.55, 6.85), mats["bronze_prop"], col, wreck, rot_deg_g=(90, 22, 0), segs=10)
    for bi in range(4):
        ba = bi * math.pi * 0.5
        ec.add_box(f"Wreck_Blade_{bi}", (0.12, 0.68, 0.26), wpos(math.cos(ba) * 0.36, -0.55 + math.sin(ba) * 0.36, 6.88),
                   mats["bronze_prop"], col, wreck, rot_deg_g=(15, 22, math.degrees(ba)))
    ec.add_box("Wreck_Rudder", (0.14, 1.35, 0.88), wpos(0, -0.45, 7.38), mats["steel_rusted"], col, wreck, rot_deg_g=(0, 35, 0))
    ec.add_cyl("Wreck_Strobe", 0.14, 0.14, 0.20, wpos(0, 3.72, 2.15), mats["led_red"], col, wreck, segs=10)

    hx, hy, hz = 8.6, -29.8, -50.0
    hold = ec.add_empty("ShipwreckInteriorCorridor", (hx, hy, hz), col, root, size=0.45)
    for nm, sz, pos in [
        ("Hold_Floor", (3.8, 0.24, 7.4), (hx, hy - 1.34, hz)),
        ("Hold_Roof",  (3.8, 0.26, 7.4), (hx, hy + 1.34, hz)),
        ("Hold_WallL", (0.24, 2.7, 7.4), (hx - 1.78, hy, hz)),
        ("Hold_WallR", (0.24, 2.7, 7.4), (hx + 1.78, hy, hz)),
        ("Hold_Back",  (3.8, 2.7, 0.26), (hx, hy, hz - 3.58)),
        ("Hold_RibL",  (0.68, 2.45, 0.22), (hx - 1.32, hy, hz + 0.6)),
        ("Hold_RibR",  (0.68, 2.45, 0.22), (hx + 1.32, hy, hz - 1.3)),
    ]:
        ec.add_box(nm, sz, pos, mats["hull_wreck"] if "Rib" not in nm else mats["steel_dark"], col, hold, uv_scale=0.22)
    ec.add_box("Hold_ArchTop", (3.95, 0.30, 0.28), (hx, hy + 1.38, hz + 3.62), mats["hazard_crimson"], col, hold)
    for lx in (-1.60, 1.60):
        ec.add_cyl(f"Hold_Marker_{lx}", 0.09, 0.09, 0.14, (hx + lx, hy + 0.95, hz + 3.68),
                   mats["led_red"] if lx < 0 else mats["led_green"], col, hold, segs=10)
    ec.add_empty("Spawn_WreckDataDisk", (8.6, -30.5, -52.4), col, hold)
    ec.add_box("DataDisk_Ref", (0.24, 0.14, 0.28), (8.6, -31.12, -52.4), mats["safety_orange"], col, hold)
    bby = get_seabed_height(2.4, -45.5) + 0.14
    ec.add_empty("Spawn_Blackbox", (2.4, bby, -45.5), col, root)
    ec.add_box("Blackbox_Ref", (0.26, 0.16, 0.30), (2.4, bby, -45.5), mats["safety_red"], col, root)
    ec.add_cyl("Blackbox_Pinger", 0.045, 0.045, 0.09, (2.4, bby + 0.12, -45.5), mats["led_red"], col, root, segs=8)

    for vi, (vx, vz) in enumerate([(10.5, -42.5), (-3.5, -45.5), (4.0, -47.2)]):
        _build_vent(f"HydrothermalVent_{vi}", (vx, vz), 2.9 + (vi % 2) * 1.15, mats, col, root, seed=90 + vi * 7)


def _build_vent(name, xz, vh, mats, col, parent, seed=1):
    vx, vz = xz
    vy = get_seabed_height(vx, vz)
    vn = ec.add_empty(name, (vx, vy, vz), col, parent)
    ec.add_boulder(f"{name}_Mound", (vx, vy - 0.15, vz), 1.95, mats["rock_vent"], col, vn, seed=seed, squash=(1.2, 0.42, 1.1), subdiv=2)
    rng = random.Random(seed)
    for ti in range(4):
        t0 = ti / 4.0
        r0 = lerp(1.05, 0.38, t0)
        r1 = lerp(0.82, 0.28, t0)
        ec.add_cyl(f"{name}_T_{ti}", r0, r1, vh / 3.4,
                   (vx + rng.uniform(-0.10, 0.10), vy + (t0 + 0.12) * vh, vz + rng.uniform(-0.10, 0.10)),
                   mats["rock_vent"], col, vn, segs=10, uv_scale=0.5)
    ec.add_hollow_pipe_segment(f"{name}_Crater", 0.18, 0.36, 0.36, (vx, vy + vh - 0.02, vz),
                               (90, seed % 90, 0), mats["rock_vent"], col, vn, segs=10, uv_scale=0.5)
    ec.add_cyl(f"{name}_Glow", 0.19, 0.21, 0.12, (vx, vy + vh - 0.10, vz), mats["magma_glow"], col, vn, segs=10)
    ec.add_empty(f"{name}_Tip", (vx, vy + vh + 0.05, vz), col, vn)


def build_outer_discovery_zones(root, mats, col):
    # ------------------------------------------------------------------
    # NEW POI 1: Deep Oil Wellhead ("Christmas Tree") @ (-58, -39, -110)
    # ------------------------------------------------------------------
    wx, wz = -58.0, -110.0
    wy = get_seabed_height(wx, wz)
    xt = ec.add_empty("Outer_ChristmasTree_Wellhead", (wx, wy, wz), col, root, size=0.8)
    ec.add_box("XT_MudMat", (6.2, 0.42, 6.2), (wx, wy + 0.12, wz), mats["concrete_marine"], col, xt, uv_scale=0.35)
    # Heavy yellow protective subsea frame
    fh = 4.6
    for sx in (-2.4, 2.4):
        for sz in (-2.4, 2.4):
            ec.add_strut(f"XT_Post_{sx}_{sz}", (wx + sx, wy + 0.25, wz + sz), (wx + sx, wy + fh, wz + sz), 0.12, mats["safety_yellow"], col, xt, segs=8)
    for ry in (wy + 2.4, wy + fh):
        for sz in (-2.4, 2.4):
            ec.add_strut(f"XT_BX_{ry}_{sz}", (wx - 2.4, ry, wz + sz), (wx + 2.4, ry, wz + sz), 0.10, mats["safety_yellow"], col, xt, segs=8)
        for sx in (-2.4, 2.4):
            ec.add_strut(f"XT_BZ_{ry}_{sx}", (wx + sx, ry, wz - 2.4), (wx + sx, ry, wz + 2.4), 0.10, mats["safety_yellow"], col, xt, segs=8)
    # Central BOP stack + flanged spool rings
    ec.add_cyl("XT_Wellbore", 0.56, 0.62, 4.4, (wx, wy + 2.35, wz), mats["steel_dark"], col, xt, segs=16)
    for fy in (1.1, 2.0, 2.9, 3.8, 4.55):
        ec.add_cyl(f"XT_Flange_{fy}", 0.82, 0.82, 0.18, (wx, wy + fy, wz), mats["steel_rusted"], col, xt, segs=14)
    # 4 winged valve arms with spoked red ROV handwheels!
    for vi, (ang_deg, dy) in enumerate([(0, 1.55), (90, 2.45), (180, 1.55), (270, 2.45)]):
        ar = math.radians(ang_deg)
        dx, dz = math.cos(ar), math.sin(ar)
        ec.add_strut(f"XT_Arm_{vi}", (wx, wy + dy, wz), (wx + dx * 1.9, wy + dy, wz + dz * 1.9), 0.22, mats["pipe_yellow"], col, xt, segs=10)
        ec.add_cyl(f"XT_Act_{vi}", 0.28, 0.28, 0.45, (wx + dx * 1.35, wy + dy + 0.35, wz + dz * 1.35), mats["safety_red"], col, xt, segs=10)
        ec.add_spoked_valve(f"XT_Wheel_{vi}", (wx + dx * 2.05, wy + dy, wz + dz * 2.05), 0.28, mats["safety_red"], col, xt,
                            rot_deg_g=(90 if abs(dz) > 0.5 else 0, 0, 90 if abs(dx) > 0.5 else 0), spokes=5)
    # Top cap dome + beacon + connecting export jumper stub heading toward Zone3 pipeline
    ec.add_cyl("XT_Cap", 0.65, 0.42, 0.72, (wx, wy + 5.0, wz), mats["safety_orange"], col, xt, segs=14)
    ec.add_cyl("XT_Beacon", 0.16, 0.16, 0.28, (wx, wy + 5.55, wz), mats["led_green"], col, xt, segs=10)
    ec.add_strut("XT_JumperPipe", (wx + 2.4, wy + 0.9, wz + 1.2), (wx + 12.5, get_seabed_height(wx + 12.5, wz + 14.0) + 0.55, wz + 14.0),
                 0.28, mats["pipe_yellow"], col, xt, segs=10)
    v2.add_depth_marker_pylon("XT_Sign", (wx - 4.4, wy, wz + 4.4), "WELL-01", mats["sign_well"], mats, col, xt, yaw_deg=25.0, beacon_key="led_amber", height=4.4)

    # ------------------------------------------------------------------
    # NEW POI 2: Natural Reef Arch & Scattered Wreckage @ (+64, -26, -95)
    # ------------------------------------------------------------------
    ax, az = 64.0, -95.0
    ay = get_seabed_height(ax, az)
    arch = ec.add_empty("Outer_ReefArch_Wreckage", (ax, ay, az), col, root, size=0.8)
    # Lofted monumental volcanic stone arch (16 m span, 9.5 m clear pass-through!)
    bm = bmesh.new()
    rng_a = random.Random(331)
    n_arc, n_ring = 18, 10
    rings = []
    for k in range(n_arc + 1):
        t = k / n_arc
        ang = math.pi * (1.0 - t)
        cx_l = math.cos(ang) * 8.6
        cy_l = math.sin(ang) * 9.8 - 1.5
        rad_base = 2.65 - math.sin(ang) * 0.72
        tang = Vector((math.sin(ang) * 8.6, math.cos(ang) * 9.8, 0.0)).normalized()
        n1 = Vector((0, 0, 1))
        n2 = tang.cross(n1).normalized()
        ring = []
        for i in range(n_ring):
            b = (i / n_ring) * 2.0 * math.pi
            r_j = rad_base * (0.85 + 0.25 * math.sin(b * 3 + k * 0.9) + rng_a.uniform(-0.08, 0.08))
            pt_l = Vector((cx_l, cy_l, 0.0)) + n1 * (math.cos(b) * r_j * 1.15) + n2 * (math.sin(b) * r_j)
            ring.append(bm.verts.new(ec.g2b((ax + pt_l.x, ay + pt_l.y, az + pt_l.z))))
        rings.append(ring)
    for k in range(n_arc):
        for i in range(n_ring):
            j = (i + 1) % n_ring
            bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
    bm.faces.new(rings[0][::-1])
    bm.faces.new(rings[-1])
    ec.finalize_bmesh("ReefArch_Stone", bm, mats["rock_seabed"], col, arch, smooth=True, smooth_angle_deg=65.0, uv_scale=0.18)

    # Scattered wreckage hull plates, bent davit & cargo box grounded flush via get_seabed_height()
    p0x, p0z = ax - 2.6, az + 1.8
    p0y = get_seabed_height(p0x, p0z)
    p1x, p1z = ax + 3.1, az - 2.2
    p1y = get_seabed_height(p1x, p1z)
    cax, caz = ax - 0.5, az - 0.8
    cay = get_seabed_height(cax, caz)
    dv0x, dv0z = ax + 1.2, az + 2.8
    dv0y = get_seabed_height(dv0x, dv0z) - 0.15
    ec.add_box("ReefWreck_Plate0", (4.8, 0.22, 2.6), (p0x, p0y + 0.08, p0z), mats["hull_wreck"], col, arch, rot_deg_g=(6, 28, -8), uv_scale=0.3)
    ec.add_box("ReefWreck_Plate1", (3.6, 0.20, 2.2), (p1x, p1y + 0.08, p1z), mats["steel_rusted"], col, arch, rot_deg_g=(-6, -42, 8), uv_scale=0.3)
    ec.add_strut("ReefWreck_Davit", (dv0x, dv0y, dv0z), (ax + 3.0, dv0y + 2.7, az + 4.0), 0.16, mats["safety_yellow"], col, arch, segs=8)
    ec.add_box("ReefWreck_Cargo", (1.2, 0.85, 1.5), (cax, cay + 0.36, caz), mats["bronze_prop"], col, arch, rot_deg_g=(0, 38, 0))
    ec.add_cyl("ReefWreck_Beacon", 0.14, 0.14, 0.24, (cax, cay + 0.90, caz), mats["led_amber"], col, arch, segs=10)

    # ------------------------------------------------------------------
    # NEW POI 3: North Abyssal Canyon Pit @ (0, -42, -150)
    # ------------------------------------------------------------------
    px, pz = 0.0, -150.0
    py = get_seabed_height(px, pz)
    pit = ec.add_empty("Outer_NorthAbyssalCanyon", (px, py, pz), col, root, size=0.8)
    for vi, (vx, vz) in enumerate([(-6.5, -148.0), (5.8, -152.5), (0.5, -145.5)]):
        _build_vent(f"CanyonVent_{vi}", (vx, vz), 3.6 + vi * 0.6, mats, col, pit, seed=190 + vi * 11)
    # Lost deep survey lander tripod & glowing survey marker
    ec.add_box("CanyonLander_Deck", (2.2, 0.28, 2.2), (px, py + 1.25, pz), mats["safety_orange"], col, pit)
    for sx in (-0.95, 0.95):
        for sz in (-0.95, 0.95):
            ec.add_strut(f"CanyonLander_Leg_{sx}_{sz}", (px + sx, py + 1.15, pz + sz), (px + sx * 1.45, py - 0.1, pz + sz * 1.45), 0.06, mats["steel_stainless"], col, pit, segs=8)
    ec.add_cyl("CanyonLander_Beacon", 0.16, 0.16, 0.30, (px, py + 1.60, pz), mats["led_red"], col, pit, segs=10)
    v2.add_depth_marker_pylon("Canyon_Sign", (px + 4.0, py, pz + 4.2), "42M", mats["sign_42m"], mats, col, pit, yaw_deg=-25.0, beacon_key="led_red", height=4.2)


def build_boulders_and_props(root, mats, col):
    grp = ec.add_empty("BouldersAndProps", (0, 0, 0), col, root)
    rock_spots = [
        (-11.0, -5.5, 1.8), (10.5, -4.5, 1.6), (-8.5, -13.0, 2.2), (7.5, -14.5, 1.9),
        (15.0, -9.5, 2.5), (22.0, -15.0, 2.8), (26.5, -24.0, 2.4), (-14.0, -9.0, 2.1),
        (-23.0, -16.0, 2.9), (-12.5, -26.0, 2.3), (1.5, -18.5, 1.7), (8.5, -24.0, 2.4),
        (16.5, -29.0, 2.6), (-2.5, -35.0, 2.2), (11.5, -36.5, 2.7), (-11.0, -40.0, 3.1),
        (16.0, -45.0, 3.0), (-4.5, -52.0, 2.6), (12.5, -54.0, 2.8), (2.0, -39.0, 1.8),
        (-16.5, -32.0, 2.4), (20.5, -37.0, 2.5), (-6.5, 2.5, 1.9), (7.5, 2.0, 1.7),
        (-36.0, -18.0, 4.8), (-40.0, -42.0, 5.5), (36.0, -20.0, 4.6), (38.0, -46.0, 5.2),
        (-28.0, -58.0, 4.4), (26.0, -60.0, 4.8),
        # Outer expanded canyon outcrops
        (-74.0, -30.0, 6.2), (-82.0, -76.0, 7.0), (-78.0, -128.0, 6.8), (-42.0, -88.0, 4.5),
        (-36.0, -130.0, 5.4), (44.0, -78.0, 5.0), (80.0, -56.0, 6.5), (84.0, -118.0, 7.2),
        (36.0, -128.0, 5.8), (-22.0, -148.0, 6.0), (24.0, -150.0, 5.6),
    ]
    for ri, (rx, rz, rad) in enumerate(rock_spots):
        wy = get_seabed_height(rx, rz)
        ec.add_boulder(f"Boulder_{ri}", (rx, wy + rad * 0.22, rz), rad,
                       mats["rock_seabed"], col, grp, seed=11 + ri * 7,
                       squash=(1.0 + (ri % 3) * 0.14, 0.58 + (ri % 2) * 0.16, 0.92), subdiv=2)

    ex, ez = -4.2, -8.8
    ey = get_seabed_height(ex, ez) + 0.34
    eng = ec.add_empty("HeavySalvage_0_Engine", (ex, ey, ez), col, grp)
    ec.add_box("Engine_Block", (0.52, 0.42, 0.78), (ex, ey, ez), mats["steel_rusted"], col, eng)
    ec.add_box("Engine_ValveCover", (0.36, 0.12, 0.68), (ex, ey + 0.26, ez), mats["boat_crimson"], col, eng)
    ec.add_cyl("Engine_Flywheel", 0.24, 0.24, 0.08, (ex, ey - 0.02, ez + 0.42), mats["steel_dark"], col, eng, rot_deg_g=(90, 0, 0), segs=14)
    ec.add_spoked_valve("Engine_LiftEye", (ex, ey + 0.38, ez), 0.075, mats["safety_yellow"], col, eng, rot_deg_g=(90, 0, 0), spokes=0)

    ax, az = 13.2, -20.5
    ay = get_seabed_height(ax, az) + 0.28
    anc = ec.add_empty("HeavySalvage_1_Anchor", (ax, ay, az), col, grp)
    ec.add_strut("Anchor_Shank", (ax, ay, az - 0.45), (ax, ay + 0.14, az + 0.48), 0.065, mats["steel_rusted"], col, anc, segs=8)
    ec.add_box("Anchor_Crown", (0.82, 0.18, 0.28), (ax, ay, az - 0.42), mats["steel_dark"], col, anc)
    for sx in (-0.34, 0.34):
        ec.add_box(f"Anchor_Fluke_{sx}", (0.20, 0.10, 0.56), (ax + sx, ay + 0.06, az - 0.18), mats["steel_rusted"], col, anc, rot_deg_g=(-12, sx * -25, 0))
    ec.add_spoked_valve("Anchor_LiftEye", (ax, ay + 0.24, az + 0.48), 0.09, mats["safety_yellow"], col, anc, rot_deg_g=(90, 0, 0), spokes=0)

    rig_y = get_seabed_height(-7.5, -32.0)
    for pi, (ppos, prot) in enumerate([
        ((-5.7, rig_y + 7.5, -29.95), (0, 0, 0)),
        ((-18.0, -16.65, -20.5), (0, -35, 0)),
        ((6.2, -29.8, -48.5), (0, -22, 0)),
    ]):
        wn = ec.add_empty(f"BiofouledWeld_{pi}", ppos, col, grp, rot_deg_g=prot)
        ec.add_box(f"WeldPlate_{pi}", (0.68, 0.48, 0.07), ppos, mats["steel_rusted"], col, wn, rot_deg_g=prot)
        ec.add_box(f"WeldCrust_{pi}", (0.56, 0.38, 0.11), ppos, mats["biofouling"], col, wn, rot_deg_g=prot)
        if pi == 1:
            fy_w = get_seabed_height(ppos[0], ppos[2]) - 0.1
            ec.add_strut("WeldStand_1", (ppos[0], fy_w, ppos[2]), (ppos[0], ppos[1] - 0.22, ppos[2]), 0.045, mats["steel_dark"], col, wn)

    sy = get_seabed_height(9.0, -11.0) + 0.18
    ec.add_empty("Spawn_Sample_Reef", (9.0, sy, -11.0), col, grp)
    ec.add_cyl("Sample_Reef_Ref", 0.065, 0.065, 0.26, (9.0, sy, -11.0), mats["safety_green"], col, grp, segs=12)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--samples", type=int, default=28)
    ap.add_argument("--no-render", action="store_true")
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    args = ap.parse_args(argv)

    scene = ec.reset_scene()
    mats = ec.build_env_materials()
    mats["dock_pad_baslangic"] = v2.make_dock_pad_material("Env_DockPadBaslangic", label="DOCK", accent=(0.14, 0.90, 0.42))
    mats["sign_well"] = v2.make_sign_material("Env_SignWell", ["WELL-01", "XMAS TREE", "-39M"], accent=(0.94, 0.72, 0.06))
    mats["sign_42m"] = v2.make_sign_material("Env_Sign42M", ["ABYSSAL", "CANYON", "-42M"], accent=(0.94, 0.22, 0.18))

    env_col = ec.make_col("Env_Baslangic")
    root = ec.add_empty("Baslangic_Root", (0, 0, 0), env_col, size=1.0)

    build_seabed(root, mats, env_col)
    dock_info = build_calib_deck(root, mats, env_col)
    build_catamaran_and_tms(root, mats, env_col)
    ring_positions = build_slalom_rings(root, mats, env_col)
    valve_positions = build_pipeline_zone(root, mats, env_col)
    build_jacket_rig(root, mats, env_col)
    build_shipwreck_and_vents(root, mats, env_col)
    build_outer_discovery_zones(root, mats, env_col)
    build_boulders_and_props(root, mats, env_col)

    objs, tris = ec.count_stats(env_col)
    os.makedirs(ec.ENV_OUT_DIR, exist_ok=True)
    glb_path = os.path.join(ec.ENV_OUT_DIR, "env_baslangic.glb")
    blend_path = os.path.join(ec.ENV_OUT_DIR, "env_baslangic.blend")
    glb_bytes = ec.export_env_glb(env_col, glb_path)
    print(f"[STATS] env_baslangic: {objs} meshes, {tris:,} tris, {glb_bytes / (1024 * 1024):.2f} MB")

    ec.save_manifest_entry("baslangic", {
        "display_name": "Başlangıç (240×210 m Genişletilmiş Açık Deniz)",
        "glb": "env_baslangic.glb",
        "blend": "env_baslangic.blend",
        "root": "Baslangic_Root",
        "mesh_objects": objs,
        "triangles": tris,
        "glb_bytes": glb_bytes,
        "water_profile": "OPEN_SEA",
        "water_density_kg_m3": 1025.0,
        "water_surface_y": 0.0,
        "bounds_m": {"x": [-120.0, 120.0], "y": [-42.0, 4.0], "z": [-165.0, 45.0]},
        "world_border_bounds": {"x": [-112.0, 112.0], "y": [-42.0, 2.0], "z": [-160.0, 40.0]},
        "spawn_rov": [0.0, -2.20, 0.0],
        "spawn_yaw_deg": 0.0,
        "tms_dock": [0.0, -2.05, 2.4],
        "tether_anchor": [0.0, -1.66, 1.82],
        "dock_zone": dock_info,
        "lamp_positions": [
            [0.0, -1.8, 2.4],
            [-58.0, -33.4, -110.0],
            [63.5, -24.8, -95.8],
            [0.0, -40.2, -150.0],
        ],
        "interactable_spawns": {
            "sample_training": [-1.8, -7.52, -3.6],
            "sample_reef": [9.0, round(get_seabed_height(9.0, -11.0) + 0.18, 2), -11.0],
            "heavy_engine": [-4.2, round(get_seabed_height(-4.2, -8.8) + 0.34, 2), -8.8],
            "heavy_anchor": [13.2, round(get_seabed_height(13.2, -20.5) + 0.28, 2), -20.5],
            "wreck_data_disk": [8.6, -30.5, -52.4],
            "blackbox": [2.4, round(get_seabed_height(2.4, -45.5) + 0.14, 2), -45.5],
            "leak_valves": [[round(c, 2) for c in vp] for vp in valve_positions],
        },
        "dark_interiors": [
            {"name": "ShipwreckInteriorCorridor", "min": [6.8, -31.1, -53.6], "max": [10.4, -28.5, -46.4]},
        ],
        "waypoints": [list(p) for p in ring_positions] + [[-58.0, -35.0, -110.0], [64.0, -21.0, -95.0], [0.0, -37.0, -150.0]],
        "inspection_targets": {
            "InspectTarget_Wellhead": {"type": "valve", "pos": [-58.0, -36.6, -110.0], "normal": [0, 0, 1]},
            "InspectTarget_ReefArchWreck": {"type": "wreck", "pos": [63.5, -25.6, -95.8], "normal": [-1, 0, 1]},
            "InspectTarget_AbyssalLander": {"type": "landmark", "pos": [0.0, -40.7, -150.0], "normal": [0, 0, 1]},
        },
    })

    prev = ec.make_col("PreviewOnly")
    ec.setup_world_gradient(scene, (0.015, 0.055, 0.105), (0.045, 0.18, 0.29), (0.20, 0.48, 0.64), strength=0.95)
    ec.add_sun("SunKey", (32, 68, 22), 3.6, (0.86, 0.95, 1.0), prev, angle_deg=4.0)
    ec.add_sun("SunFill", (-40, -15, -35), 0.75, (0.30, 0.58, 0.76), prev, angle_deg=25.0)
    ec.add_point_light("L_Well", (-53.0, -32.0, -104.0), 4200.0, (0.66, 0.92, 1.0), prev, radius=2.5)
    ec.add_point_light("L_Arch", (58.0, -19.0, -88.0), 4200.0, (0.68, 0.94, 1.0), prev, radius=2.5)
    ec.add_point_light("L_Pit", (0.0, -36.0, -145.0), 3800.0, (1.0, 0.42, 0.22), prev, radius=2.2)

    ec.append_rov_scale_ref("kobra6_mitras_std", "KOBRA6_Root", (0.0, -7.25, 1.8), (0, 0, 0), prev, headlights_energy=180.0, tag="Dock")
    ec.append_rov_scale_ref("golyat8_utras", "GOLYAT8_Root", (-54.0, -35.8, -106.0), (0, 42, 0), prev, headlights_energy=320.0, tag="Well")

    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print(f"[SAVE] {blend_path}")

    if not args.no_render:
        ec.configure_cycles(scene, samples=args.samples, exposure=0.08)
        views = [
            {"name": "env_baslangic_v2_overview.png", "pos": (88.0, 56.0, 48.0), "tgt": (-4.0, -28.0, -68.0), "lens": 20.0, "rx": 1440, "ry": 810},
            {"name": "env_baslangic_v2_wellhead.png", "pos": (-48.0, -32.8, -98.0), "tgt": (-58.0, -36.6, -110.0), "lens": 26.0, "rx": 1280, "ry": 720},
            {"name": "env_baslangic_v2_arch.png", "pos": (52.0, -18.5, -76.0), "tgt": (64.0, -23.0, -95.0), "lens": 24.0, "rx": 1280, "ry": 720},
            {"name": "env_baslangic_v2_dock.png", "pos": (5.5, -4.6, -2.5), "tgt": (0.0, -7.4, 1.8), "lens": 24.0, "rx": 1280, "ry": 720},
        ]
        ec.render_views(scene, prev, RENDERS_DIR, views)
    print("[DONE] env_baslangic complete!")


if __name__ == "__main__":
    main()
