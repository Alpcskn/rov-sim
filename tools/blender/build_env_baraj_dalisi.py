#!/usr/bin/env python3
"""
Builds ROVLab Map 3: 'Baraj Dalışı' (~2x reservoir + 174 m dam + long branching/blocked Penstock).

Key upgrades:
  - Reservoir: x in [-85, +85], z in [-118, +48] + downward SeabedSkirt (-38 m)
  - Dam wall: 174 m wide, sunken concrete bridge piers, expanded drowned forest
  - Concrete launch & equipment swap pad DockZone_Baraj on widened Dam_ToeApron (x:[-10,10], z:[-18,-11])
  - Long Branching Ø 3.2 m Penstock Network:
      Portal_Center_Entry (0, -25.8)
        -> Penstock A (z=-26..-52)
        -> SurgeChamber_Main (z=-52..-62)
        -> Manifold_Junction (3-way T-junction, z=-62..-72)
            -> Kol A-Kuzey (dead-end z=-72..-102, TotalCollapse_DeadEnd @ z=-98!)
            -> Kol B-Doğu Bypass -> ValveChamber_East -> Portal_Right_Exit (+18, -25.8)
            -> Kol C-Batı Maint Pocket -> MaintChamber_West (x=-18)
  - Distance plaques: 25M / 50M / 75M / 100M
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

DAM_W = 174.0
DAM_Z_FRONT = -25.8
DAM_Z_BACK = -29.0
DAM_Z_MID = -27.4
DAM_CREST_Y = 6.5
DAM_BASE_Y = -24.0
PORTAL_Y = -14.5
PIPE_R_IN = 1.60
PIPE_R_OUT = 1.94


def clamp(v, a, b):
    return max(a, min(b, v))


def smoothstep(e0, e1, x):
    t = clamp((x - e0) / max(e1 - e0, 1e-6), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def get_reservoir_height(x, z):
    if z < -28.0:
        t_side = smoothstep(50.0, 84.0, abs(x))
        t_back = smoothstep(106.0, 118.0, -z)
        return -22.2 + max(t_side, t_back) * 20.0 + math.sin(x * 0.14 + z * 0.11) * 0.22

    t_back = smoothstep(-24.0, 40.0, z)
    valley_y = -20.6 + t_back * 14.0

    wobble = math.sin(z * 0.09) * 3.8 + math.cos(z * 0.21) * 1.6
    t_canyon_x = smoothstep(46.0, 84.0, abs(x) + wobble)
    t_canyon_z = smoothstep(32.0, 48.0, z + math.sin(x * 0.11) * 2.5)
    canyon_rise = t_canyon_x * 30.0 + t_canyon_z * 16.0

    t_apron = smoothstep(-25.0, -9.0, z) * (1.0 - math.exp(-(x * x + (z + 14.5) ** 2) / 150.0))
    undul = (math.sin(x * 0.14 + z * 0.12) * 1.15 + math.cos(x * 0.26 - z * 0.18) * 0.55) * t_apron

    y_open = valley_y + canyon_rise + undul
    # Flatten excavated pocket cleanly BELOW Dam_ToeApron & DockZone_Baraj (y = -20.0)!
    apron_x = 1.0 - smoothstep(10.5, 16.5, abs(x))
    apron_z = (1.0 - smoothstep(-10.5, -5.0, z)) * smoothstep(-26.5, -24.5, z)
    apron_mask = apron_x * apron_z
    y_open = y_open * (1.0 - apron_mask) + (-20.85) * apron_mask
    if z < -25.0:
        blend = smoothstep(-28.0, -25.0, z)
        y_behind = -22.2 + smoothstep(50.0, 84.0, abs(x)) * 20.0
        return y_behind * (1.0 - blend) + y_open * blend
    return y_open


def build_terrain(mats, col, root):
    nx, nz = 136, 128
    x0, x1 = -85.0, 85.0
    z0, z1 = -118.0, 48.0
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    grid = []
    for iz in range(nz + 1):
        wz = z0 + (z1 - z0) * (iz / nz)
        row = []
        for ix in range(nx + 1):
            wx = x0 + (x1 - x0) * (ix / nx)
            wy = get_reservoir_height(wx, wz)
            v = bm.verts.new(ec.g2b((wx, wy, wz)))
            row.append((v, wx * 0.12, wz * 0.12, wx, wy, wz))
        grid.append(row)
    for iz in range(nz):
        for ix in range(nx):
            a, b, c, d = grid[iz][ix], grid[iz][ix + 1], grid[iz + 1][ix + 1], grid[iz + 1][ix]
            f = bm.faces.new((a[0], d[0], c[0], b[0]))
            f.smooth = True
            avg_y = (a[4] + b[4] + c[4] + d[4]) * 0.25
            avg_x = (a[3] + b[3] + c[3] + d[3]) * 0.25
            avg_z = (a[5] + b[5] + c[5] + d[5]) * 0.25
            dy = max(abs(a[4] - b[4]), abs(a[4] - d[4]))
            wob = math.sin(avg_x * 0.18 + avg_z * 0.16) * 1.8
            if avg_y > 2.2 + wob * 0.45:
                f.material_index = 2
            elif (dy > 0.72 and avg_y > -16.0) or avg_y > -7.2 + wob:
                f.material_index = 1
            else:
                f.material_index = 0
            for loop, item in zip(f.loops, (a, d, c, b)):
                loop[uv_layer].uv = (item[1], item[2])
    obj = ec.finalize_bmesh("ReservoirTerrain", bm, mats["silt_dam"], col, root,
                            smooth=True, smooth_angle_deg=80.0, auto_uv=False, ensure_upward=True)
    ec.set_mat(obj, mats["rock_dam"], 1)
    ec.set_mat(obj, mats["bank_earth"], 2)

    v2.add_seabed_skirt("SeabedSkirt", get_reservoir_height, x0, x1, z0, z1,
                        -38.0, mats["rock_dam"], col, root, nx=38, nz=34, flare_m=10.0, uv_scale=0.05)
    return obj


def build_dam_wall(mats, col, root):
    grp = ec.add_empty("DamStructure", (0.0, 0.0, DAM_Z_MID), col, root, size=0.8)
    wt = DAM_Z_FRONT - DAM_Z_BACK
    open_r = 1.62
    py_b, py_t = PORTAL_Y - open_r, PORTAL_Y + open_r
    hw = DAM_W * 0.5  # 87.0 m

    ec.add_box("Dam_Sill", (DAM_W, py_b - DAM_BASE_Y, wt), (0.0, (DAM_BASE_Y + py_b) * 0.5, DAM_Z_MID), mats["concrete_dam"], col, grp, uv_scale=0.10)
    ec.add_box("Dam_UpperWall", (DAM_W, DAM_CREST_Y - py_t, wt), (0.0, (py_t + DAM_CREST_Y) * 0.5, DAM_Z_MID), mats["concrete_dam"], col, grp, uv_scale=0.10)
    # 3 open cutouts at x = -12, 0, +18
    piers = [(-hw, -12.0 - open_r), (-12.0 + open_r, -open_r), (open_r, 18.0 - open_r), (18.0 + open_r, hw)]
    for i, (xa, xb) in enumerate(piers):
        ec.add_box(f"Dam_MidPier_{i}", (xb - xa, py_t - py_b, wt), ((xa + xb) * 0.5, PORTAL_Y, DAM_Z_MID), mats["concrete_dam"], col, grp, uv_scale=0.10)

    # Widened concrete Dam_ToeApron & DockZone_Baraj launch/swap pad (x in [-10, 10], z in [-18, -11], top y = -20.0)
    ec.add_box("Dam_ToeApron", (28.0, 1.4, 16.0), (0.0, -20.7, -18.0), mats["concrete_marine"], col, grp, uv_scale=0.18)
    # Outer yellow/green painted concrete perimeter curb around x:[-10, 10], z:[-18, -11]
    for nm, sz, pos, mk in [
        ("DockBaraj_BorderN", (20.2, 0.08, 0.34), (0.0, -19.96, -18.0), "safety_yellow"),
        ("DockBaraj_BorderS", (20.2, 0.08, 0.34), (0.0, -19.96, -11.0), "safety_green"),
        ("DockBaraj_BorderW", (0.34, 0.08, 7.34), (-10.0, -19.96, -14.5), "safety_yellow"),
        ("DockBaraj_BorderE", (0.34, 0.08, 7.34), (10.0, -19.96, -14.5), "safety_green"),
    ]:
        ec.add_box(nm, sz, pos, mats[mk], col, grp)
    for bi, (bx, bz) in enumerate([(-10.0, -18.0), (10.0, -18.0), (-10.0, -11.0), (10.0, -11.0)]):
        ec.add_cyl(f"DockBaraj_Post_{bi}", 0.14, 0.12, 0.65, (bx, -19.65, bz), mats["steel_dark"], col, grp, segs=10)
        ec.add_cyl(f"DockBaraj_LED_{bi}", 0.11, 0.11, 0.16, (bx, -19.24, bz), mats["led_green"] if bz < -14 else mats["led_amber"], col, grp, segs=10)
    dock_info = v2.add_dock_zone_pad(
        "DockZone_Baraj", (0.0, -19.99, -14.5), 6.2, 6.2,
        mats["dock_pad_baraj"], mats, col, grp, yaw_deg=0.0, thickness=0.0, add_beacons=False,
        label_desc="Baraj Betonarme Kalkış & Ekipman Değişim Pisti",
    )
    dock_info["radius_m"] = 6.5

    # Tapered vertical buttress piers (none obstruct -12, 0, +18 portals!)
    for bi, bx in enumerate((-72.0, -56.0, -42.0, -28.0, -18.0, -6.0, 6.0, 12.0, 24.0, 38.0, 54.0, 72.0)):
        bm = bmesh.new()
        bhw = 1.15
        bot = [bm.verts.new(ec.g2b(p)) for p in [
            (bx - bhw, DAM_BASE_Y, DAM_Z_FRONT - 0.1), (bx + bhw, DAM_BASE_Y, DAM_Z_FRONT - 0.1),
            (bx + bhw * 0.85, DAM_BASE_Y, DAM_Z_FRONT + 4.1), (bx - bhw * 0.85, DAM_BASE_Y, DAM_Z_FRONT + 4.1),
        ]]
        top = [bm.verts.new(ec.g2b(p)) for p in [
            (bx - bhw, DAM_CREST_Y, DAM_Z_FRONT - 0.1), (bx + bhw, DAM_CREST_Y, DAM_Z_FRONT - 0.1),
            (bx + bhw * 0.78, DAM_CREST_Y, DAM_Z_FRONT + 1.0), (bx - bhw * 0.78, DAM_CREST_Y, DAM_Z_FRONT + 1.0),
        ]]
        for i in range(4):
            j = (i + 1) % 4
            bm.faces.new((bot[i], bot[j], top[j], top[i]))
        bm.faces.new(bot[::-1])
        bm.faces.new(top)
        ec.finalize_bmesh(f"Dam_Buttress_{bi}", bm, mats["concrete_dam"], col, grp, smooth=False, uv_scale=0.14)

    for li, ly in enumerate((-18.2, -10.5, -4.5, 1.4)):
        ec.add_box(f"Dam_Ledge_{li}", (DAM_W - 4.0, 0.36, 0.42), (0.0, ly, DAM_Z_FRONT + 0.18), mats["concrete_marine"], col, grp, uv_scale=0.16)
    ec.add_box("Dam_WaterlineBand", (DAM_W - 4.0, 1.25, 0.08), (0.0, -0.1, DAM_Z_FRONT + 0.04), mats["biofouling"], col, grp, uv_scale=0.22)

    ec.add_box("Dam_CrestDeck", (DAM_W, 0.75, 5.4), (0.0, DAM_CREST_Y + 0.32, DAM_Z_MID), mats["concrete_marine"], col, grp, uv_scale=0.14)
    ec.add_box("Dam_ParapetF", (DAM_W, 0.65, 0.42), (0.0, DAM_CREST_Y + 0.98, DAM_Z_MID + 2.48), mats["concrete_dam"], col, grp, uv_scale=0.18)
    ec.add_box("Dam_ParapetB", (DAM_W, 0.65, 0.42), (0.0, DAM_CREST_Y + 0.98, DAM_Z_MID - 2.48), mats["concrete_dam"], col, grp, uv_scale=0.18)
    for ry in (DAM_CREST_Y + 1.55, DAM_CREST_Y + 1.98):
        ec.add_strut(f"Dam_RailF_{ry:.2f}", (-78, ry, DAM_Z_MID + 2.48), (78, ry, DAM_Z_MID + 2.48), 0.038, mats["safety_yellow"], col, grp, segs=8)
        ec.add_strut(f"Dam_RailB_{ry:.2f}", (-78, ry, DAM_Z_MID - 2.48), (78, ry, DAM_Z_MID - 2.48), 0.038, mats["safety_yellow"], col, grp, segs=8)

    # 7 spillway gates across wide crest
    for gi, gx in enumerate((-32.0, -18.0, -9.0, 0.0, 9.0, 18.0, 32.0)):
        gw = 5.4 if gx == 0.0 else 4.2
        ec.add_box(f"Spillway_Gate_{gi}", (gw, 4.2, 0.48), (gx, 3.7, DAM_Z_FRONT + 0.55), mats["steel_rusted"], col, grp, rot_deg_g=(12, 0, 0))
        for sx in (-gw * 0.34, gw * 0.34):
            ec.add_cyl(f"Spillway_Cyl_{gi}_{sx}", 0.13, 0.13, 3.2, (gx + sx, 6.2, DAM_Z_FRONT + 0.95), mats["steel_dark"], col, grp, segs=10)

    # Crest gantry crane
    gcx = -2.0
    for sx in (-2.4, 2.4):
        for sz in (-1.6, 1.6):
            ec.add_strut(f"CrestCrane_Leg_{sx}_{sz}", (gcx + sx, DAM_CREST_Y + 0.68, DAM_Z_MID + sz),
                         (gcx + sx * 0.82, DAM_CREST_Y + 4.8, DAM_Z_MID + sz * 0.72), 0.16, mats["safety_yellow"], col, grp, segs=8)
    ec.add_box("CrestCrane_Bridge", (5.2, 0.55, 2.8), (gcx, DAM_CREST_Y + 5.05, DAM_Z_MID), mats["safety_yellow"], col, grp)
    ec.add_box("CrestCrane_Cab", (1.6, 1.5, 1.8), (gcx + 1.5, DAM_CREST_Y + 4.1, DAM_Z_MID + 0.8), mats["steel_dark"], col, grp)

    # 3 Intake Portals: -12 (clogged trash rack), 0 (open entry), +18 (open bypass exit)
    for px, mode, pname in [
        (-12.0, "rack_clogged", "Portal_Left_TrashRack"),
        (  0.0, "open_entry",   "Portal_Center_Entry"),
        ( 18.0, "open_exit",    "Portal_Right_Exit"),
    ]:
        ec.add_empty(pname, (px, PORTAL_Y, DAM_Z_FRONT + 0.2), col, grp, size=0.6)
        ct, cd = 0.58, 1.15
        cz = DAM_Z_FRONT + cd * 0.42
        ec.add_box(f"{pname}_FrameT", (open_r * 2 + ct * 2, ct, cd), (px, PORTAL_Y + open_r + ct * 0.5, cz), mats["concrete_marine"], col, grp)
        ec.add_box(f"{pname}_FrameB", (open_r * 2 + ct * 2, ct, cd), (px, PORTAL_Y - open_r - ct * 0.5, cz), mats["concrete_marine"], col, grp)
        ec.add_box(f"{pname}_FrameL", (ct, open_r * 2, cd), (px - open_r - ct * 0.5, PORTAL_Y, cz), mats["concrete_marine"], col, grp)
        ec.add_box(f"{pname}_FrameR", (ct, open_r * 2, cd), (px + open_r + ct * 0.5, PORTAL_Y, cz), mats["concrete_marine"], col, grp)
        ec.add_hollow_pipe_segment(f"{pname}_Sleeve", PIPE_R_IN, 2.08, wt + 0.35, (px, PORTAL_Y, DAM_Z_MID), (0, 0, 0),
                                   mats["concrete_dam"], col, grp, segs=26, uv_scale=0.28, mat_inner=mats["concrete_pipe"])
        if mode == "rack_clogged":
            ec.add_box(f"{pname}_BackPlug", (3.8, 3.8, 0.5), (px, PORTAL_Y, DAM_Z_BACK - 0.15), mats["steel_dark"], col, grp)
            for bi in range(10):
                ec.add_box(f"{pname}_BarV_{bi}", (0.06, 3.26, 0.16), (px - 1.35 + bi * 0.30, PORTAL_Y, DAM_Z_FRONT + 0.72), mats["steel_rusted"], col, grp)
            for hi, hy in enumerate((-15.5, -14.8, -14.1, -13.4)):
                ec.add_box(f"{pname}_BarH_{hi}", (3.24, 0.08, 0.20), (px, hy, DAM_Z_FRONT + 0.72), mats["steel_dark"], col, grp)
            for li, (dx, dy, dz, yaw, pitch, rad, length) in enumerate([
                (-0.4, -0.8, 1.05, 18, 72, 0.16, 2.6), (0.5, -0.3, 1.12, -28, 64, 0.14, 2.4), (-0.1, -1.2, 1.18, 78, 82, 0.18, 2.9),
            ]):
                ec.add_cyl(f"{pname}_Log_{li}", rad, rad * 0.72, length, (px + dx, PORTAL_Y + dy, DAM_Z_FRONT + dz), mats["wood_drowned"], col, grp, rot_deg_g=(pitch, yaw, 0), segs=8)
            ec.add_empty("InspectTarget_TrashRack_Left", (px, PORTAL_Y - 0.4, DAM_Z_FRONT + 1.25), col, root, size=0.4)
            ec.add_cyl(f"{pname}_RedBeacon", 0.12, 0.12, 0.18, (px, PORTAL_Y + open_r + ct + 0.14, cz + 0.3), mats["led_red"], col, grp, segs=10)
        else:
            ec.add_box(f"{pname}_Hazard", (open_r * 2 + 0.4, 0.32, 0.12), (px, PORTAL_Y + open_r + 0.26, DAM_Z_FRONT + cd - 0.04), mats["hazard_yellow"], col, grp)
            for sx in (-open_r - 0.12, open_r + 0.12):
                ec.add_box(f"{pname}_Guide_{sx}", (0.18, 7.6, 0.34), (px + sx, PORTAL_Y + 2.2, DAM_Z_FRONT + 0.92), mats["steel_dark"], col, grp)
            ec.add_box(f"{pname}_SluiceGate", (3.35, 3.1, 0.28), (px, PORTAL_Y + 3.65, DAM_Z_FRONT + 0.92), mats["steel_rusted"], col, grp)
            for sx in (-open_r - 0.32, open_r + 0.32):
                ec.add_cyl(f"{pname}_Beacon_{sx}", 0.12, 0.12, 0.20, (px + sx, PORTAL_Y + 1.35, DAM_Z_FRONT + cd + 0.04),
                           mats["led_green"] if mode == "open_entry" else mats["led_amber"], col, grp, segs=10)
    return dock_info


def _add_collar_and_pier(name, pos_g, rot_y_deg, mats, col, parent):
    ec.add_hollow_pipe_segment(f"{name}_Collar", PIPE_R_OUT - 0.02, PIPE_R_OUT + 0.22, 0.56, pos_g, (0, rot_y_deg, 0), mats["concrete_marine"], col, parent, segs=20, uv_scale=0.35)
    fy = -22.2
    top_y = pos_g[1] - PIPE_R_OUT + 0.35
    if top_y - fy > 0.2:
        ec.add_box(f"{name}_Pier", (3.5, top_y - fy, 1.0), (pos_g[0], fy + (top_y - fy) * 0.5, pos_g[2]), mats["concrete_dam"], col, parent, rot_deg_g=(0, rot_y_deg, 0), uv_scale=0.22)


def _add_lamp(name, pos_g, mats, col, parent, lamp_pts):
    ec.add_cyl(f"{name}_Base", 0.20, 0.18, 0.08, pos_g, mats["steel_dark"], col, parent, segs=10)
    ec.add_cyl(f"{name}_Lens", 0.14, 0.14, 0.09, (pos_g[0], pos_g[1] - 0.02, pos_g[2]), mats["led_warm"], col, parent, segs=10)
    lamp_pts.append([round(pos_g[0], 2), round(pos_g[1] - 0.22, 2), round(pos_g[2], 2)])


def _add_rebar(name, pos_g, normal_g, mats, col, parent):
    n = Vector(normal_g).normalized()
    up = Vector((0, 1, 0)) if abs(n.y) < 0.9 else Vector((1, 0, 0))
    t1 = n.cross(up).normalized()
    t2 = t1.cross(n).normalized()
    c = Vector(pos_g)
    for i, off in enumerate((-0.14, 0.02, 0.18)):
        span = 0.50 if i == 1 else 0.36
        ec.add_strut(f"{name}_H{i}", tuple(c + t2 * off - t1 * span + n * 0.02), tuple(c + t2 * off + t1 * span + n * 0.02), 0.013, mats["steel_rusted"], col, parent, segs=6)


def _build_chamber_box(name, x0, x1, z0, z1, y0, y1, portals, mats, col, parent, has_skylight=False):
    """Builds a hollow concrete chamber with true open rectangular/pipe portals on N/S/E/W.
    portals: set of wall keys in {'N','S','E','W','NO_S'} (NO_S skips south wall for clean join)."""
    ct = 0.58
    ch_h = y1 - y0
    ch_ym = (y0 + y1) * 0.5
    cx, cz = (x0 + x1) * 0.5, (z0 + z1) * 0.5
    w, d = x1 - x0, z1 - z0
    pr = 1.66
    ch = ec.add_empty(name, (cx, ch_ym, cz), col, parent, size=0.6)
    ec.add_box(f"{name}_Floor", (w + ct * 2, 0.72, d + ct * 2), (cx, y0 - 0.36, cz), mats["concrete_pipe"], col, ch, uv_scale=0.22)
    ec.add_box(f"{name}_Found", (w + 1.0, 5.0, d + 1.0), (cx, -19.7, cz), mats["concrete_dam"], col, ch, uv_scale=0.16)

    def wall_z(tag, wz, open_p):
        if not open_p:
            ec.add_box(f"{name}_Wall{tag}", (w + ct * 2, ch_h, ct), (cx, ch_ym, wz), mats["concrete_pipe"], col, ch, uv_scale=0.24)
            return
        ec.add_box(f"{name}_W{tag}_T", (w + ct * 2, y1 - (PORTAL_Y + pr), ct), (cx, (PORTAL_Y + pr + y1) * 0.5, wz), mats["concrete_pipe"], col, ch, uv_scale=0.24)
        ec.add_box(f"{name}_W{tag}_B", (w + ct * 2, (PORTAL_Y - pr) - y0, ct), (cx, (y0 + PORTAL_Y - pr) * 0.5, wz), mats["concrete_pipe"], col, ch, uv_scale=0.24)
        ec.add_box(f"{name}_W{tag}_L", ((cx - pr) - (x0 - ct), pr * 2, ct), ((x0 - ct + cx - pr) * 0.5, PORTAL_Y, wz), mats["concrete_pipe"], col, ch, uv_scale=0.24)
        ec.add_box(f"{name}_W{tag}_R", ((x1 + ct) - (cx + pr), pr * 2, ct), ((cx + pr + x1 + ct) * 0.5, PORTAL_Y, wz), mats["concrete_pipe"], col, ch, uv_scale=0.24)

    def wall_x(tag, wx, open_p):
        if not open_p:
            ec.add_box(f"{name}_Wall{tag}", (ct, ch_h, d), (wx, ch_ym, cz), mats["concrete_pipe"], col, ch, uv_scale=0.24)
            return
        ec.add_box(f"{name}_W{tag}_T", (ct, y1 - (PORTAL_Y + pr), d), (wx, (PORTAL_Y + pr + y1) * 0.5, cz), mats["concrete_pipe"], col, ch, uv_scale=0.24)
        ec.add_box(f"{name}_W{tag}_B", (ct, (PORTAL_Y - pr) - y0, d), (wx, (y0 + PORTAL_Y - pr) * 0.5, cz), mats["concrete_pipe"], col, ch, uv_scale=0.24)
        ec.add_box(f"{name}_W{tag}_N", (ct, pr * 2, (cz - pr) - z0), (wx, PORTAL_Y, (z0 + cz - pr) * 0.5), mats["concrete_pipe"], col, ch, uv_scale=0.24)
        ec.add_box(f"{name}_W{tag}_S", (ct, pr * 2, z1 - (cz + pr)), (wx, PORTAL_Y, (cz + pr + z1) * 0.5), mats["concrete_pipe"], col, ch, uv_scale=0.24)

    wall_z("N", z0 - ct * 0.5, "N" in portals)
    if "NO_S" not in portals:
        wall_z("S", z1 + ct * 0.5, "S" in portals)
    wall_x("W", x0 - ct * 0.5, "W" in portals)
    wall_x("E", x1 + ct * 0.5, "E" in portals)

    ry_m = y1 + ct * 0.5
    if has_skylight:
        sr = 1.85
        ec.add_box(f"{name}_RoofN", (w + ct * 2, ct, (cz - sr) - (z0 - ct)), (cx, ry_m, (z0 - ct + cz - sr) * 0.5), mats["concrete_dam"], col, ch)
        ec.add_box(f"{name}_RoofS", (w + ct * 2, ct, (z1 + ct) - (cz + sr)), (cx, ry_m, (cz + sr + z1 + ct) * 0.5), mats["concrete_dam"], col, ch)
        ec.add_box(f"{name}_RoofW", ((cx - sr) - (x0 - ct), ct, sr * 2), ((x0 - ct + cx - sr) * 0.5, ry_m, cz), mats["concrete_dam"], col, ch)
        ec.add_box(f"{name}_RoofE", ((x1 + ct) - (cx + sr), ct, sr * 2), ((cx + sr + x1 + ct) * 0.5, ry_m, cz), mats["concrete_dam"], col, ch)
        ec.add_hollow_pipe_segment(f"{name}_SkyShaft", 1.80, 2.20, 7.6, (cx, -6.0, cz), (90, 0, 0), mats["concrete_dam"], col, ch, segs=24, mat_inner=mats["concrete_pipe"])
        for gi in (-1.2, 0.0, 1.2):
            ec.add_box(f"{name}_GrateX_{gi}", (0.10, 0.14, 3.6), (cx + gi, -2.2, cz), mats["steel_rusted"], col, ch)
            ec.add_box(f"{name}_GrateZ_{gi}", (3.6, 0.14, 0.10), (cx, -2.2, cz + gi), mats["steel_rusted"], col, ch)
    else:
        ec.add_box(f"{name}_Roof", (w + ct * 2, ct, d + ct * 2), (cx, ry_m, cz), mats["concrete_dam"], col, ch, uv_scale=0.2)
    return ch


def build_penstock_network(mats, col, root):
    grp = ec.add_empty("PenstockNetwork", (0.0, PORTAL_Y, -60.0), col, root, size=0.8)
    lamp_pts = []
    inspect_targets = {}

    # 1) PENSTOCK A: straight 24 m entry gallery (z = -28.6 .. -52.2)
    ec.add_hollow_pipe_segment("PipeA_Main", PIPE_R_IN, PIPE_R_OUT, 23.6, (0.0, PORTAL_Y, -40.4), (0, 0, 0),
                               mats["concrete_dam"], col, grp, segs=30, uv_scale=0.26, mat_inner=mats["concrete_pipe"])
    for zi, pz in enumerate((-32.0, -38.0, -44.0, -49.5)):
        _add_collar_and_pier(f"PipeA_J_{zi}", (0.0, PORTAL_Y, pz), 0.0, mats, col, grp)
    ec.add_box("PipeA_Stripe", (0.22, 0.025, 23.0), (0.0, PORTAL_Y - PIPE_R_IN + 0.06, -40.4), mats["safety_yellow"], col, grp, cast_shadow=False)
    for li, lz in enumerate((-31.5, -39.0, -46.5)):
        _add_lamp(f"PipeA_Lamp_{li}", (0.0, PORTAL_Y + PIPE_R_IN - 0.06, lz), mats, col, grp, lamp_pts)
    # Distance plaque 25M near entry to SurgeChamber
    v2.add_panel_decal("Dist_25M", (-1.42, PORTAL_Y + 0.35, -50.2), (0, 90, 0), 1.35, 0.65, mats["sign_25m"], col, grp)

    c1 = (-1.54, PORTAL_Y, -35.0)
    ec.add_curved_decal("Crack01_Decal", c1, (0, -90, 0), 2.1, 1.15, mats["concrete_crack"], col, grp, curve_radius=1.54)
    _add_rebar("Crack01_Rebar", c1, (1, 0, 0), mats, col, grp)
    ec.add_empty("InspectTarget_Crack_01", c1, col, root)
    inspect_targets["InspectTarget_Crack_01"] = {"type": "crack", "pos": list(c1), "normal": [1, 0, 0]}

    # Passable partial blockage on lower-right (~35%)
    b1 = (0.55, PORTAL_Y - 1.05, -42.0)
    for li, (p0_l, p1_l) in enumerate([
        ((-0.35, PORTAL_Y - 1.48, -41.6), (1.35, PORTAL_Y - 0.88, -42.2)),
        ((0.10, PORTAL_Y - 1.40, -42.4), (1.42, PORTAL_Y - 0.48, -41.8)),
    ]):
        ec.add_strut(f"Block01_Log_{li}", p0_l, p1_l, 0.16, mats["wood_drowned"], col, grp, segs=8, r1=0.09)
    for ri, (dx, dy, dz, rad) in enumerate([(0.65, -1.35, -41.8, 0.34), (1.02, -1.16, -42.0, 0.30)]):
        ec.add_boulder(f"Block01_Rock_{ri}", (dx, PORTAL_Y + dy, dz), rad, mats["rock_dam"], col, grp, seed=500 + ri, subdiv=2)
    ec.add_empty("InspectTarget_Blockage_01", b1, col, root)
    inspect_targets["InspectTarget_Blockage_01"] = {"type": "blockage", "pos": list(b1), "normal": [0, 0, 1]}

    # 2) SURGECHAMBER_MAIN: x:[-5.5, 5.5], z:[-62.0, -52.0], y:[-16.6, -9.8] (skylight!)
    sc = _build_chamber_box("SurgeChamber_Main", -5.5, 5.5, -62.0, -52.0, -16.6, -9.8, {"S", "N"}, mats, col, grp, has_skylight=True)
    ec.add_box("Surge_Stripe", (0.22, 0.025, 9.8), (0.0, -16.54, -57.0), mats["safety_yellow"], col, sc, cast_shadow=False)
    ec.add_box("Surge_CatwalkW", (1.28, 0.14, 9.2), (-4.78, -12.15, -57.0), mats["steel_rusted"], col, sc)
    for li, (lx, lz) in enumerate([(-4.2, -53.5), (4.2, -53.5), (-4.2, -60.5), (4.2, -60.5)]):
        _add_lamp(f"Surge_Lamp_{li}", (lx, -9.90, lz), mats, col, sc, lamp_pts)
    c2 = (-5.44, -14.1, -57.0)
    ec.add_curved_decal("Crack02_Decal", c2, (0, -90, 0), 2.2, 1.2, mats["concrete_crack"], col, sc)
    _add_rebar("Crack02_Rebar", c2, (1, 0, 0), mats, col, sc)
    inspect_targets["InspectTarget_Crack_02"] = {"type": "crack", "pos": list(c2), "normal": [1, 0, 0]}

    # 3) MANIFOLD_JUNCTION (3-way T-junction room): x:[-5.0, 5.0], z:[-72.0, -62.0], y:[-16.6, -11.0]
    mj = _build_chamber_box("Manifold_Junction", -5.0, 5.0, -72.0, -62.0, -16.6, -11.0, {"NO_S", "N", "E", "W"}, mats, col, grp)
    # Yellow 4-way directional floor guides
    ec.add_box("MJ_StripeNS", (0.24, 0.025, 9.8), (0.0, -16.54, -67.0), mats["safety_yellow"], col, mj, cast_shadow=False)
    ec.add_box("MJ_StripeEW", (9.8, 0.025, 0.24), (0.0, -16.54, -67.0), mats["safety_yellow"], col, mj, cast_shadow=False)
    # Clear illuminated junction signs mounted cleanly ABOVE circular portal collars!
    v2.add_panel_decal("MJ_SignN", (0.0, -11.95, -71.90), (0, 0, 0), 2.8, 0.72, mats["sign_north_100m"], col, mj)
    v2.add_panel_decal("MJ_SignE", (4.90, -11.95, -67.0), (0, -90, 0), 2.8, 0.72, mats["sign_bypass_east"], col, mj)
    v2.add_panel_decal("MJ_SignW", (-4.90, -11.95, -67.0), (0, 90, 0), 2.8, 0.72, mats["sign_maint_west"], col, mj)
    # Trim flange collars bridging square chamber portals seamlessly to circular pipes
    ec.add_hollow_pipe_segment("MJ_CollarN", PIPE_R_IN, 2.18, 0.42, (0.0, PORTAL_Y, -72.0), (0, 0, 0), mats["concrete_marine"], col, mj, segs=24)
    ec.add_hollow_pipe_segment("MJ_CollarE", PIPE_R_IN, 2.18, 0.42, (5.0, PORTAL_Y, -67.0), (0, 90, 0), mats["concrete_marine"], col, mj, segs=24)
    ec.add_hollow_pipe_segment("MJ_CollarW", PIPE_R_IN, 2.18, 0.42, (-5.0, PORTAL_Y, -67.0), (0, 90, 0), mats["concrete_marine"], col, mj, segs=24)
    for li, (lx, lz) in enumerate([(-3.6, -63.4), (3.6, -63.4), (-3.6, -70.6), (3.6, -70.6)]):
        _add_lamp(f"MJ_Lamp_{li}", (lx, -11.12, lz), mats, col, mj, lamp_pts)
    ec.add_cyl("MJ_BeaconE", 0.13, 0.13, 0.20, (4.72, -13.0, -68.9), mats["led_green"], col, mj, segs=10)
    ec.add_cyl("MJ_BeaconN", 0.13, 0.13, 0.20, (1.85, -13.0, -71.75), mats["led_red"], col, mj, segs=10)
    ec.add_cyl("MJ_BeaconW", 0.13, 0.13, 0.20, (-4.72, -13.0, -65.1), mats["led_amber"], col, mj, segs=10)

    # 4) KOL A-KUZEY (Tıkalı Çıkmaz, z = -72.0 .. -102.0, 30 m!)
    ec.add_hollow_pipe_segment("KolA_NorthPipe", PIPE_R_IN, PIPE_R_OUT, 30.6, (0.0, PORTAL_Y, -87.3), (0, 0, 0),
                               mats["concrete_dam"], col, grp, segs=28, uv_scale=0.26, mat_inner=mats["concrete_pipe"])
    ec.add_box("KolA_EndCap", (4.2, 4.2, 0.8), (0.0, PORTAL_Y, -102.4), mats["concrete_dam"], col, grp)
    for zi, pz in enumerate((-78.0, -86.0, -94.0, -100.0)):
        _add_collar_and_pier(f"KolA_J_{zi}", (0.0, PORTAL_Y, pz), 0.0, mats, col, grp)
    ec.add_box("KolA_Stripe", (0.20, 0.025, 25.0), (0.0, PORTAL_Y - PIPE_R_IN + 0.06, -85.0), mats["safety_yellow"], col, grp, cast_shadow=False)
    for li, lz in enumerate((-76.0, -84.0, -92.0)):
        _add_lamp(f"KolA_Lamp_{li}", (0.0, PORTAL_Y + PIPE_R_IN - 0.06, lz), mats, col, grp, lamp_pts)
    # Distance plaques 50M / 75M / 100M
    v2.add_panel_decal("Dist_50M", (-1.42, PORTAL_Y + 0.35, -75.8), (0, 90, 0), 1.35, 0.65, mats["sign_50m"], col, grp)
    v2.add_panel_decal("Dist_75M", (-1.42, PORTAL_Y + 0.35, -87.5), (0, 90, 0), 1.35, 0.65, mats["sign_75m"], col, grp)
    v2.add_panel_decal("Dist_100M", (-1.42, PORTAL_Y + 0.40, -95.2), (0, 90, 0), 1.50, 0.72, mats["sign_100m"], col, grp)
    # Inspection targets inside Kol A
    c_n1 = (1.54, PORTAL_Y, -80.0)
    ec.add_curved_decal("CrackN1_Decal", c_n1, (0, 90, 0), 2.1, 1.15, mats["concrete_crack"], col, grp, curve_radius=1.54)
    _add_rebar("CrackN1_Rebar", c_n1, (-1, 0, 0), mats, col, grp)
    inspect_targets["InspectTarget_Crack_North1"] = {"type": "crack", "pos": list(c_n1), "normal": [-1, 0, 0]}
    vn_pos = (1.12, PORTAL_Y - 0.45, -89.0)
    ec.add_spoked_valve("KolA_Valve", vn_pos, 0.28, mats["safety_red"], col, grp, rot_deg_g=(0, 0, 90), spokes=5)
    inspect_targets["InspectTarget_Valve_North"] = {"type": "valve", "pos": list(vn_pos), "normal": [-1, 0, 0]}

    # TOTAL COLLAPSE DEAD-END @ z = -98.0 (100% SEALED across entire Ø 3.2 m bore!)
    dead = ec.add_empty("TotalCollapse_DeadEnd", (0.0, PORTAL_Y, -98.0), col, grp, size=0.6)
    # Solid hidden concrete backing plug sealing 100% behind collapse rubble
    ec.add_box("DeadEnd_SealPlug", (4.0, 4.0, 1.2), (0.0, PORTAL_Y, -99.8), mats["concrete_dam"], col, dead)
    # Collapsed giant jagged concrete ceiling slabs wedged diagonally across tunnel
    ec.add_box("DeadEnd_Slab0", (3.2, 1.55, 1.25), (-0.25, PORTAL_Y + 0.72, -98.1), mats["concrete_pipe"], col, dead, rot_deg_g=(24, 12, -18), uv_scale=0.35)
    ec.add_box("DeadEnd_Slab1", (3.0, 1.35, 1.15), (0.35, PORTAL_Y - 0.65, -97.9), mats["concrete_dam"], col, dead, rot_deg_g=(-18, -14, 14), uv_scale=0.35)
    # Interlocking boulders & wedged drowned logs filling EVERY gap
    rng_d = random.Random(612)
    for bi, (bx, by, bz, rad) in enumerate([
        (-0.95, -0.85, -97.5, 0.78), (0.05, -0.92, -97.4, 0.85), (1.02, -0.78, -97.6, 0.76),
        (-1.05, 0.15, -97.7, 0.80),  (0.18, 0.08, -97.3, 0.88),  (1.08, 0.22, -97.6, 0.78),
        (-0.62, 0.98, -97.8, 0.74),  (0.55, 0.95, -97.7, 0.76),  (-0.08, 0.42, -97.5, 0.70),
    ]):
        ec.add_boulder(f"DeadEnd_Rock_{bi}", (bx, PORTAL_Y + by, bz), rad, mats["rock_dam"], col, dead, seed=610 + bi, subdiv=2, rough=0.44)
    for li, (p0_l, p1_l) in enumerate([
        ((-1.55, PORTAL_Y - 1.0, -96.8), (1.48, PORTAL_Y + 0.92, -97.1)),
        ((1.52, PORTAL_Y - 0.85, -96.7), (-1.42, PORTAL_Y + 1.05, -97.2)),
        ((-1.45, PORTAL_Y - 0.12, -96.6), (1.45, PORTAL_Y - 0.35, -96.9)),
        ((-0.45, PORTAL_Y - 1.52, -96.5), (0.25, PORTAL_Y + 1.48, -97.0)),
    ]):
        ec.add_strut(f"DeadEnd_Log_{li}", p0_l, p1_l, 0.16, mats["wood_drowned"], col, dead, segs=8, r1=0.11)
    ec.add_cyl("DeadEnd_RedLamp", 0.14, 0.14, 0.20, (0.0, PORTAL_Y + 1.15, -96.8), mats["led_red"], col, dead, segs=10)
    ec.add_empty("InspectTarget_Collapse_DeadEnd", (0.0, PORTAL_Y, -97.0), col, root)
    inspect_targets["InspectTarget_Collapse_DeadEnd"] = {"type": "blockage", "pos": [0.0, PORTAL_Y, -97.0], "normal": [0, 0, 1]}

    # 5) KOL B-DOĞU (Bypass & Return -> Portal_Right_Exit @ x=+18.0, z=-25.8)
    ec.add_hollow_pipe_segment("KolB_CrossPipe", PIPE_R_IN, PIPE_R_OUT, 9.5, (9.5, PORTAL_Y, -67.0), (0, 90, 0),
                               mats["concrete_dam"], col, grp, segs=28, uv_scale=0.26, mat_inner=mats["concrete_pipe"])
    _add_collar_and_pier("KolB_CrossJ", (9.5, PORTAL_Y, -67.0), 90.0, mats, col, grp)
    ec.add_box("KolB_CrossStripe", (9.0, 0.025, 0.20), (9.5, PORTAL_Y - PIPE_R_IN + 0.06, -67.0), mats["safety_yellow"], col, grp, cast_shadow=False)
    _add_lamp("KolB_CrossLamp", (9.5, PORTAL_Y + PIPE_R_IN - 0.06, -67.0), mats, col, grp, lamp_pts)

    vc = _build_chamber_box("ValveChamber_East", 14.0, 22.0, -71.0, -63.0, -16.6, -11.4, {"W", "S"}, mats, col, grp)
    # Wait: S face is z=-63 (facing +Z toward Portal_Right_Exit @ z=-25.8!)
    ec.add_box("VC_StripeW", (4.0, 0.025, 0.22), (16.0, -16.54, -67.0), mats["safety_yellow"], col, vc, cast_shadow=False)
    ec.add_box("VC_StripeS", (0.22, 0.025, 4.0), (18.0, -16.54, -65.0), mats["safety_yellow"], col, vc, cast_shadow=False)
    v2.add_panel_decal("VC_ExitSign", (18.0, -12.35, -63.10), (0, 180, 0), 2.5, 0.78, mats["sign_exit_dam"], col, vc)
    ec.add_cyl("VC_ValveBody", 0.72, 0.72, 0.95, (20.4, PORTAL_Y, -67.0), mats["steel_dark"], col, vc, rot_deg_g=(0, 0, 90), segs=16)
    ec.add_spoked_valve("VC_ValveWheel", (19.8, PORTAL_Y, -67.0), 0.42, mats["safety_red"], col, vc, rot_deg_g=(0, 0, 90), spokes=5)
    inspect_targets["InspectTarget_Valve_East"] = {"type": "valve", "pos": [19.8, PORTAL_Y, -67.0], "normal": [-1, 0, 0]}
    _add_lamp("VC_Lamp_0", (16.0, -11.52, -65.0), mats, col, vc, lamp_pts)
    _add_lamp("VC_Lamp_1", (20.0, -11.52, -69.0), mats, col, vc, lamp_pts)

    # Return pipe from ValveChamber_East south wall (18.0, -14.5, -63.0) -> Portal_Right_Exit (18.0, -14.5, -28.6)
    ec.add_hollow_pipe_segment("KolB_ReturnPipe", PIPE_R_IN, PIPE_R_OUT, 34.8, (18.0, PORTAL_Y, -45.8), (0, 0, 0),
                               mats["concrete_dam"], col, grp, segs=28, uv_scale=0.24, mat_inner=mats["concrete_pipe"])
    for zi, pz in enumerate((-56.0, -48.0, -40.0, -33.0)):
        _add_collar_and_pier(f"KolB_RetJ_{zi}", (18.0, PORTAL_Y, pz), 0.0, mats, col, grp)
    ec.add_box("KolB_RetStripe", (0.20, 0.025, 34.0), (18.0, PORTAL_Y - PIPE_R_IN + 0.06, -45.8), mats["safety_yellow"], col, grp, cast_shadow=False)
    for li, lz in enumerate((-55.0, -45.0, -35.0)):
        _add_lamp(f"KolB_RetLamp_{li}", (18.0, PORTAL_Y + PIPE_R_IN - 0.06, lz), mats, col, grp, lamp_pts)
    c_e1 = (19.54, PORTAL_Y, -44.0)
    ec.add_curved_decal("CrackE1_Decal", c_e1, (0, 90, 0), 2.1, 1.15, mats["concrete_crack"], col, grp, curve_radius=1.54)
    inspect_targets["InspectTarget_Crack_East1"] = {"type": "crack", "pos": list(c_e1), "normal": [-1, 0, 0]}

    # 6) KOL C-BATI (Bakım Cebi / Keşif Kolu, x = -18.0)
    ec.add_hollow_pipe_segment("KolC_WestPipe", PIPE_R_IN, PIPE_R_OUT, 9.5, (-9.5, PORTAL_Y, -67.0), (0, 90, 0),
                               mats["concrete_dam"], col, grp, segs=28, uv_scale=0.26, mat_inner=mats["concrete_pipe"])
    _add_collar_and_pier("KolC_WestJ", (-9.5, PORTAL_Y, -67.0), 90.0, mats, col, grp)
    ec.add_box("KolC_Stripe", (9.0, 0.025, 0.20), (-9.5, PORTAL_Y - PIPE_R_IN + 0.06, -67.0), mats["safety_yellow"], col, grp, cast_shadow=False)
    _add_lamp("KolC_Lamp", (-9.5, PORTAL_Y + PIPE_R_IN - 0.06, -67.0), mats, col, grp, lamp_pts)

    mc = _build_chamber_box("MaintChamber_West", -22.5, -14.0, -71.0, -63.0, -16.6, -11.8, {"E"}, mats, col, grp)
    ec.add_box("MC_ToolCab", (1.2, 2.2, 2.8), (-21.5, -15.45, -67.0), mats["safety_orange"], col, mc)
    ec.add_box("MC_PumpSkid", (1.8, 0.85, 1.4), (-18.2, -16.12, -69.5), mats["safety_blue"], col, mc)
    ec.add_spoked_valve("MC_SpareValve", (-18.2, -15.3, -69.5), 0.28, mats["safety_red"], col, mc, spokes=5)
    inspect_targets["InspectTarget_MaintValve_West"] = {"type": "valve", "pos": [-18.2, -15.3, -69.5], "normal": [0, 1, 0]}
    _add_lamp("MC_Lamp_0", (-16.2, -11.92, -65.2), mats, col, mc, lamp_pts)
    _add_lamp("MC_Lamp_1", (-20.4, -11.92, -68.8), mats, col, mc, lamp_pts)

    pipe_wps = [
        (0.0, PORTAL_Y, -24.0), (0.0, PORTAL_Y, -35.0), (0.0, PORTAL_Y, -46.0),
        (0.0, PORTAL_Y, -57.0), (0.0, PORTAL_Y, -67.0),
        # Dead-end north branch peek & return
        (0.0, PORTAL_Y, -78.0), (0.0, PORTAL_Y, -90.0), (0.0, PORTAL_Y, -95.5),
        # West maintenance pocket
        (-10.0, PORTAL_Y, -67.0), (-18.0, PORTAL_Y, -67.0),
        # East bypass exit route
        (10.0, PORTAL_Y, -67.0), (18.0, PORTAL_Y, -67.0), (18.0, PORTAL_Y, -54.0),
        (18.0, PORTAL_Y, -40.0), (18.0, PORTAL_Y, -28.0), (18.0, PORTAL_Y, -23.5),
    ]
    for i, wp in enumerate(pipe_wps):
        ec.add_empty(f"Dam_PipePath_{i:02d}", wp, col, root, size=0.28)
    return lamp_pts, inspect_targets, pipe_wps


def build_external_reservoir_landmarks(mats, col, root, inspect_targets):
    grp = ec.add_empty("ExternalInfrastructure", (0, 0, 0), col, root, size=0.5)

    # West bypass pipe
    p0, p1 = (-28.0, -17.6, -26.0), (-34.5, -12.6, -3.5)
    ec.add_strut("ExtPipeW_Main", p0, p1, 0.70, mats["steel_rusted"], col, grp, segs=18)
    vx, vy, vz = -31.2, -14.8, -14.8
    ec.add_spoked_valve("ExtPipeW_ValveWheel", (vx, vy + 0.45, vz), 0.30, mats["safety_red"], col, grp, spokes=5)
    inspect_targets["InspectTarget_ExtPipe_01"] = {"type": "valve", "pos": [vx, vy + 0.45, vz], "normal": [1, 0, 0]}

    # Floating launch pontoon @ (0, 0.14, -9.5)
    dx, dy, dz = 0.0, 0.14, -9.5
    dock = ec.add_empty("LaunchPontoon", (dx, dy, dz), col, grp, size=0.5)
    ec.add_box("Pontoon_Deck", (5.8, 0.24, 3.4), (dx, dy + 0.18, dz), mats["wood_deck"], col, dock)
    ec.add_box("Pontoon_Frame", (5.95, 0.18, 3.55), (dx, dy + 0.08, dz), mats["steel_dark"], col, dock)
    for fi, fx in enumerate((-2.35, -0.78, 0.78, 2.35)):
        for fz in (-1.15, 1.15):
            ec.add_cyl(f"Pontoon_Float_{fi}_{fz}", 0.36, 0.36, 1.05, (dx + fx, dy - 0.18, dz + fz),
                       mats["safety_blue"] if fi % 2 == 0 else mats["safety_orange"], col, dock, rot_deg_g=(0, 0, 90), segs=12)

    # Sunken concrete bridge piers spanning across wide reservoir @ z = +14.0
    for pi, px in enumerate((-42.0, -21.0, 0.0, 21.0, 42.0)):
        fy = get_reservoir_height(px, 14.0) - 0.6
        top_y = -3.8
        h = top_y - fy
        ec.add_box(f"BridgePier_{pi}", (2.6, h, 3.8), (px, fy + h * 0.5, 14.0), mats["concrete_dam"], col, grp, uv_scale=0.18)
        ec.add_box(f"BridgeCap_{pi}", (4.4, 0.95, 4.6), (px, top_y, 14.0), mats["concrete_marine"], col, grp)
        if pi in (1, 3):
            ec.add_box(f"BridgeDeckStub_{pi}", (10.5, 0.85, 3.4), (px + (4.5 if pi == 1 else -4.5), top_y + 0.85, 14.0),
                       mats["concrete_dam"], col, grp, rot_deg_g=(0, 0, -4 if pi == 1 else 6))

    # Expanded drowned forest (24 standing + 10 fallen + 30 boulders — clean launch corridor!)
    fgrp = ec.add_empty("DrownedForestAndRocks", (0, 0, 0), col, root, size=0.5)
    standing = [
        (-16, -18, 9.8, 0.38, 12), (-24, -10, 11.0, 0.42, 78), (-14, -4, 8.4, 0.32, 145),
        (-30, -2, 9.6, 0.39, 210), (-18, 5, 7.8, 0.31, 44), (-34, 10, 7.4, 0.28, 305),
        (-46, -16, 10.5, 0.42, 82), (-52, 4, 8.8, 0.36, 155), (-48, 22, 6.8, 0.29, 22),
        (-28, 24, 7.5, 0.31, 195), (-12, 26, 6.9, 0.28, 60), (-38, -22, 9.2, 0.38, 280),
        (24, -19, 9.4, 0.36, 162), (32, -13, 10.6, 0.41, 25), (26, -6, 8.9, 0.35, 248),
        (38, -1, 9.2, 0.37, 94), (16, 4, 7.4, 0.29, 188), (34, 8, 6.8, 0.26, 330),
        (48, -14, 10.2, 0.40, 110), (54, 6, 8.6, 0.35, 40), (46, 24, 6.5, 0.28, 215),
        (26, 26, 7.2, 0.30, 12), (8, 28, 6.4, 0.26, 140), (36, -21, 9.0, 0.36, 74),
    ]
    for i, (tx, tz, h, r, yaw) in enumerate(standing):
        ty = get_reservoir_height(tx, tz) - 0.15
        ec.add_drowned_tree(f"DrownedTree_Stand_{i}", (tx, ty, tz), h, r, mats["wood_drowned"], col, fgrp, seed=700 + i * 13, fallen=False, yaw_deg=yaw)
    fallen = [
        (-19, -15, 7.6, 0.30, 42), (-15, 2, 8.2, 0.32, 126), (25, -10, 7.8, 0.31, -55),
        (13, -3, 6.8, 0.27, 74), (-32, 18, 7.2, 0.28, -18), (28, 19, 6.5, 0.26, 152),
        (-5, 22, 7.4, 0.29, 86), (40, -18, 7.8, 0.31, 30),
    ]
    for i, (tx, tz, h, r, yaw) in enumerate(fallen):
        ty = get_reservoir_height(tx, tz) + r * 0.95
        ec.add_drowned_tree(f"DrownedTree_Fallen_{i}", (tx, ty, tz), h, r, mats["wood_drowned"], col, fgrp, seed=780 + i * 17, fallen=True, yaw_deg=yaw)

    rng = random.Random(905)
    for ri in range(30):
        rx = rng.uniform(-62.0, 62.0)
        rz = rng.uniform(-20.0, 36.0)
        if abs(rx) < 12.0 and -26.0 < rz < -6.0:
            rx += 16.0 if rx >= 0 else -16.0
        rad = rng.uniform(1.6, 4.2)
        ry = get_reservoir_height(rx, rz)
        ec.add_boulder(f"DamBoulder_{ri}", (rx, ry + rad * 0.10, rz), rad, mats["rock_dam"], col, fgrp, seed=850 + ri * 11, subdiv=2)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--samples", type=int, default=28)
    ap.add_argument("--no-render", action="store_true")
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    args = ap.parse_args(argv)

    scene = ec.reset_scene()
    ec.configure_cycles(scene, samples=args.samples, exposure=0.05)

    env_col = ec.make_col("Env_BarajDalisi")
    prev_col = ec.make_col("PreviewOnly")
    root = ec.add_empty("Env_BarajDalisi_Root", (0, 0, 0), env_col, size=1.0)

    mats = ec.build_env_materials()
    mats["dock_pad_baraj"] = v2.make_dock_pad_material("Env_DockPadBaraj", label="DOCK", accent=(0.14, 0.90, 0.42))
    mats["sign_25m"] = v2.make_sign_material("Env_Sign25M", ["DEPTH", "25M"], accent=(0.94, 0.72, 0.06))
    mats["sign_50m"] = v2.make_sign_material("Env_Sign50M", ["PENSTOCK", "50M"], accent=(0.94, 0.72, 0.06))
    mats["sign_75m"] = v2.make_sign_material("Env_Sign75M", ["PENSTOCK", "75M"], accent=(0.96, 0.48, 0.08))
    mats["sign_100m"] = v2.make_sign_material("Env_Sign100M", ["100M", "DEAD END"], accent=(0.96, 0.16, 0.14))
    mats["sign_north_100m"] = v2.make_sign_material("Env_SignNorth", ["NORTH 100M", "BLOCKED!"], accent=(0.96, 0.18, 0.14))
    mats["sign_bypass_east"] = v2.make_sign_material("Env_SignBypass", ["BYPASS", "EXIT +18M"], accent=(0.14, 0.88, 0.42))
    mats["sign_maint_west"] = v2.make_sign_material("Env_SignMaint", ["MAINT", "POCKET"], accent=(0.94, 0.72, 0.06))
    mats["sign_exit_dam"] = v2.make_sign_material("Env_SignExitDam", ["RESERVOIR", "EXIT"], accent=(0.14, 0.88, 0.42))

    build_terrain(mats, env_col, root)
    dock_info = build_dam_wall(mats, env_col, root)
    lamp_pts, inspect_targets, pipe_wps = build_penstock_network(mats, env_col, root)
    inspect_targets["InspectTarget_TrashRack_Left"] = {"type": "trash_rack", "pos": [-12.0, PORTAL_Y - 0.4, DAM_Z_FRONT + 1.25], "normal": [0, 0, 1]}
    build_external_reservoir_landmarks(mats, env_col, root, inspect_targets)

    spawn_g = (0.0, -2.5, -12.4)
    tether_g = (0.0, -0.30, -11.1)
    ec.add_empty("Spawn_ROV", spawn_g, env_col, root, size=0.45)
    ec.add_empty("TetherAnchor", tether_g, env_col, root, size=0.35)

    os.makedirs(ec.ENV_OUT_DIR, exist_ok=True)
    out_glb = os.path.join(ec.ENV_OUT_DIR, "env_baraj_dalisi.glb")
    out_blend = os.path.join(ec.ENV_OUT_DIR, "env_baraj_dalisi.blend")
    n_objs, n_tris = ec.count_stats(env_col)
    glb_bytes = ec.export_env_glb(env_col, out_glb)
    print(f"[STATS] env_baraj_dalisi: {n_objs} mesh objects, {n_tris:,} tris, {glb_bytes / (1024 * 1024):.2f} MB")

    ec.save_manifest_entry("baraj_dalisi", {
        "display_name": "Baraj Dalışı (2× Rezervuar & Dallanan Penstock)",
        "glb": "env_baraj_dalisi.glb",
        "blend": "env_baraj_dalisi.blend",
        "root": "Env_BarajDalisi_Root",
        "mesh_objects": n_objs,
        "triangles": n_tris,
        "glb_bytes": glb_bytes,
        "water_profile": "DAM_TURBID",
        "water_density_kg_m3": 998.8,
        "water_surface_y": 0.0,
        "bounds_m": {"x": [-85.0, 85.0], "y": [-22.2, 6.5], "z": [-118.0, 48.0]},
        "world_border_bounds": {"x": [-80.0, 80.0], "y": [-22.0, 4.0], "z": [-106.0, 44.0]},
        "spawn_rov": list(spawn_g),
        "spawn_yaw_deg": 0.0,
        "tether_anchor": list(tether_g),
        "dock_zone": dock_info,
        "lamp_positions": lamp_pts,
        "interactable_spawns": {
            "valve_north": [1.12, PORTAL_Y - 0.45, -89.0],
            "valve_east": [19.8, PORTAL_Y, -67.0],
            "valve_west": [-18.2, -15.3, -69.5],
            "valve_ext_pipe": [-31.2, -14.35, -14.8],
        },
        "penstock_inner_diameter_m": PIPE_R_IN * 2.0,
        "waypoints": [list(p) for p in pipe_wps],
        "pipe_waypoints": [list(p) for p in pipe_wps],
        "inspection_targets": inspect_targets,
        "dark_interiors": [
            {"name": "Penstock_A", "min": [-2.0, -16.5, -52.2], "max": [2.0, -12.5, -28.0]},
            {"name": "SurgeChamber_Main", "min": [-5.5, -16.8, -62.0], "max": [5.5, -9.8, -52.0]},
            {"name": "Manifold_Junction", "min": [-5.0, -16.8, -72.0], "max": [5.0, -11.0, -62.0]},
            {"name": "KolA_NorthDeadEnd", "min": [-2.0, -16.5, -102.0], "max": [2.0, -12.5, -72.0]},
            {"name": "KolB_CrossPipe", "min": [5.0, -16.5, -69.0], "max": [14.0, -12.5, -65.0]},
            {"name": "ValveChamber_East", "min": [14.0, -16.8, -71.0], "max": [22.0, -11.4, -63.0]},
            {"name": "KolB_ReturnPipe", "min": [16.0, -16.5, -63.0], "max": [20.0, -12.5, -28.0]},
            {"name": "KolC_WestPipe", "min": [-14.0, -16.5, -69.0], "max": [-5.0, -12.5, -65.0]},
            {"name": "MaintChamber_West", "min": [-22.5, -16.8, -71.0], "max": [-14.0, -11.8, -63.0]},
        ],
    })

    ec.setup_world_gradient(scene, (0.02, 0.06, 0.07), (0.08, 0.18, 0.16), (0.42, 0.56, 0.52), strength=0.90)
    ec.add_sun("PreviewSun", (40, 62, 54), 3.4, (0.94, 0.96, 0.88), prev_col, angle_deg=5.0)
    for i, lp in enumerate(lamp_pts):
        ec.add_point_light(f"Lamp_{i}", lp, 180.0, (1.0, 0.86, 0.62), prev_col, radius=0.25)
    ec.add_point_light("L_DeadEnd", (0.0, PORTAL_Y + 0.5, -95.2), 260.0, (1.0, 0.35, 0.25), prev_col, radius=0.35)
    ec.add_point_light("L_DockApron", (0.0, -16.0, -14.5), 1400.0, (0.76, 0.94, 0.88), prev_col, radius=2.0)

    ec.append_rov_scale_ref("golyat8_utras", "GOLYAT8_Root", (0.0, PORTAL_Y, -64.5), (0, 0, 0), prev_col, headlights_energy=360.0, tag="Manifold")
    ec.append_rov_scale_ref("kobra6_mitras_std", "KOBRA6_Root", (0.0, -19.5, -14.5), (0, 0, 0), prev_col, headlights_energy=180.0, tag="Dock")

    bpy.ops.wm.save_as_mainfile(filepath=out_blend)
    print(f"[SAVE] {out_blend}")

    if not args.no_render:
        views = [
            {"name": "env_baraj_v2_overview.png", "pos": (46.0, 34.0, 38.0), "tgt": (0.0, -14.0, -28.0), "lens": 22.0, "rx": 1440, "ry": 810, "exposure": -0.05},
            {"name": "env_baraj_v2_dock.png", "pos": (9.5, -14.0, -5.0), "tgt": (0.0, -19.4, -15.5), "lens": 24.0, "rx": 1280, "ry": 720, "exposure": 0.15},
            {"name": "env_baraj_v2_manifold.png", "pos": (-2.4, -13.6, -63.0), "tgt": (0.8, -14.2, -71.5), "lens": 18.0, "rx": 1280, "ry": 720, "exposure": 0.55},
            {"name": "env_baraj_v2_deadend.png", "pos": (-0.15, -14.2, -92.8), "tgt": (0.0, -14.5, -98.0), "lens": 20.0, "rx": 1280, "ry": 720, "exposure": 0.65},
            {"name": "env_baraj_v2_bypass_exit.png", "pos": (18.0, -13.8, -17.0), "tgt": (18.0, -14.5, -26.8), "lens": 24.0, "rx": 1280, "ry": 720, "exposure": 0.25},
        ]
        ec.render_views(scene, prev_col, RENDERS_DIR, views)
    print("[DONE] env_baraj_dalisi complete!")


if __name__ == "__main__":
    main()
