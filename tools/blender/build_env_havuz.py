#!/usr/bin/env python3
"""
Builds ROVLab Map 2: 'Havuz' (34 m x 22 m, 2-tier floor: -3.8 m shallow / -6.5 m deep pit).

Strictly inside tools/blender/ (zero Godot files touched):
  - tools/blender/out/environments/env_havuz.blend
  - tools/blender/out/environments/env_havuz.glb
  - tools/blender/out/environments/environments_manifest.json (entry: "havuz", Manifest v2)
  - Cycles OPTIX preview PNGs in tools/blender/out/renders_environments/
"""

import argparse
import math
import os
import sys
import numpy as np
import bpy
import bmesh

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import env_common as ec
import env_v2_helpers as v2

RENDERS_DIR = os.path.join(ec.OUT_ROOT, "renders_environments")

POOL_L = 34.0       # X: -17.0 .. +17.0
POOL_W = 22.0       # Z: -11.0 .. +11.0
FLOOR_SHALLOW = -3.8
FLOOR_DEEP = -6.5
RAMP_X0 = 2.0
RAMP_X1 = 6.0
DECK_Y = 0.45
DECK_PAD = 3.6
WALL_T = 0.60

# Spacious line-following circuit (>= 4.5 m spacing between stations)
LINE_PTS_G = [
    (-13.8, -5.5), (-9.0, -5.5), (-3.8, -5.5), (-0.5, -2.5), (-0.5, 2.5),
    (4.0, 2.5), (8.8, 2.5), (12.8, 0.0), (12.8, -5.5), (8.5, -6.8),
    (4.0, -3.5), (8.2, -1.8),
]


def get_pool_floor_y(x):
    if x <= RAMP_X0:
        return FLOOR_SHALLOW
    if x >= RAMP_X1:
        return FLOOR_DEEP
    t = (x - RAMP_X0) / (RAMP_X1 - RAMP_X0)
    return FLOOR_SHALLOW + (FLOOR_DEEP - FLOOR_SHALLOW) * t


def make_pool_floor_34x22_material():
    W, H = 2048, 1320
    xs = np.linspace(-POOL_L * 0.5, POOL_L * 0.5, W, endpoint=False, dtype=np.float32)
    zs = np.linspace(-POOL_W * 0.5, POOL_W * 0.5, H, endpoint=False, dtype=np.float32)
    px, pz = np.meshgrid(xs, zs)

    # Crisp 0.50 m ceramic pool tiles (2 tiles per m) + subtle tile color variance
    gx = np.abs((px * 2.0) % 1.0 - 0.5) > 0.472
    gz = np.abs((pz * 2.0) % 1.0 - 0.5) > 0.472
    grout = (gx | gz).astype(np.float32)
    rng = np.random.default_rng(421)
    tv_grid = rng.uniform(-0.022, 0.022, (44, 68)).astype(np.float32)
    tv = tv_grid[((pz + 11.0) * 2.0).astype(np.int32) % 44, ((px + 17.0) * 2.0).astype(np.int32) % 68]
    # Slightly deeper blue tint inside the -6.5 m eastern pit for instant visual depth cue
    deep_t = np.clip((px - RAMP_X0) / (RAMP_X1 - RAMP_X0), 0.0, 1.0)
    base_r = np.clip(0.76 - deep_t * 0.12 + tv, 0, 1)
    base_g = np.clip(0.88 - deep_t * 0.09 + tv, 0, 1)
    base_b = np.clip(0.92 - deep_t * 0.04 + tv, 0, 1)
    alb = np.stack([base_r, base_g, base_b], axis=-1)
    alb = alb * (1 - grout[..., None]) + np.array([0.48, 0.62, 0.69]) * grout[..., None]

    # 5 dark-navy engineering lane lines along X
    navy = np.zeros((H, W), dtype=np.float32)
    for lz in (-8.0, -4.0, 0.0, 4.0, 8.0):
        ec._draw_segment(navy, px, pz, -15.2, lz, 15.2, lz, 0.09)
        ec._draw_segment(navy, px, pz, -15.2, lz - 0.55, -15.2, lz + 0.55, 0.09)
        ec._draw_segment(navy, px, pz, 15.2, lz - 0.55, 15.2, lz + 0.55, 0.09)
    # Perimeter safety border (1 m from walls)
    for a, b in [((-16.0, -10.0), (16.0, -10.0)), ((-16.0, 10.0), (16.0, 10.0)),
                 ((-16.0, -10.0), (-16.0, 10.0)), ((16.0, -10.0), (16.0, 10.0))]:
        ec._draw_segment(navy, px, pz, a[0], a[1], b[0], b[1], 0.06)
    alb = alb * (1 - navy[..., None] * 0.85) + np.array([0.09, 0.22, 0.38]) * (navy[..., None] * 0.85)

    # Ramp slope hazard warning bands along x = [2.0, 6.0]
    ramp_mask = (px >= RAMP_X0) & (px <= RAMP_X1)
    chev = (((px * 1.4 + np.abs(pz) * 0.35) % 1.0) < 0.32) & ramp_mask
    edge_band = ((np.abs(px - RAMP_X0) < 0.14) | (np.abs(px - RAMP_X1) < 0.14))
    alb[chev] = alb[chev] * 0.45 + np.array([0.96, 0.72, 0.08]) * 0.55
    alb[edge_band] = np.array([0.96, 0.68, 0.06], dtype=np.float32)

    # 5 m x 5 m SW Calibration Grid Zone centered at (-12.2, 6.0)
    cx0, cz0 = -12.2, 6.0
    cal_bg = ((np.abs(px - cx0) <= 2.5) & (np.abs(pz - cz0) <= 2.5)).astype(np.float32)
    alb = alb * (1 - cal_bg[..., None] * 0.25) + np.array([0.90, 0.94, 0.96]) * (cal_bg[..., None] * 0.25)
    cgrid = np.zeros((H, W), dtype=np.float32)
    for d in (-2.5, -2.0, -1.5, -1.0, -0.5, 0.5, 1.0, 1.5, 2.0, 2.5):
        hw = 0.036 if abs(d % 1.0) < 0.01 else 0.018
        ec._draw_segment(cgrid, px, pz, cx0 - 2.5, cz0 + d, cx0 + 2.5, cz0 + d, hw)
        ec._draw_segment(cgrid, px, pz, cx0 + d, cz0 - 2.5, cx0 + d, cz0 + 2.5, hw)
    alb = alb * (1 - cgrid[..., None]) + np.array([0.14, 0.20, 0.28]) * cgrid[..., None]
    cred = np.zeros((H, W), dtype=np.float32)
    ec._draw_segment(cred, px, pz, cx0 - 2.5, cz0, cx0 + 2.5, cz0, 0.045)
    ec._draw_segment(cred, px, pz, cx0, cz0 - 2.5, cx0, cz0 + 2.5, 0.045)
    rc = np.sqrt((px - cx0) ** 2 + (pz - cz0) ** 2)
    for rr in (0.75, 1.5, 2.25):
        cred = np.maximum(cred, (np.abs(rc - rr) < 0.04).astype(np.float32))
    alb = alb * (1 - cred[..., None]) + np.array([0.84, 0.14, 0.18]) * cred[..., None]

    # Followable high-contrast ROV circuit (yellow band + black centerline)
    yel = np.zeros((H, W), dtype=np.float32)
    blk = np.zeros((H, W), dtype=np.float32)
    for i in range(len(LINE_PTS_G) - 1):
        x0, z0 = LINE_PTS_G[i]
        x1, z1 = LINE_PTS_G[i + 1]
        ec._draw_segment(yel, px, pz, x0, z0, x1, z1, 0.22)
        ec._draw_segment(blk, px, pz, x0, z0, x1, z1, 0.09)
    # Circular end waypoint loop at (8.2, -1.8)
    re = np.sqrt((px - 8.2) ** 2 + (pz + 1.8) ** 2)
    yel = np.maximum(yel, (np.abs(re - 0.65) < 0.18).astype(np.float32))
    blk = np.maximum(blk, (np.abs(re - 0.65) < 0.075).astype(np.float32))
    alb = alb * (1 - yel[..., None]) + np.array([0.96, 0.78, 0.06]) * yel[..., None]
    alb = alb * (1 - blk[..., None]) + np.array([0.08, 0.09, 0.11]) * blk[..., None]

    # Painted drop-zone squares for sorting bins (-4.8, -3.0, -1.2 @ z = 7.6)
    for bx, col_rgb in [(-4.8, (0.84, 0.16, 0.18)), (-3.0, (0.14, 0.68, 0.34)), (-1.2, (0.94, 0.66, 0.08))]:
        sq = ((np.abs(px - bx) < 0.58) & (np.abs(pz - 7.6) < 0.58)).astype(np.float32)
        sq_in = ((np.abs(px - bx) < 0.42) & (np.abs(pz - 7.6) < 0.42)).astype(np.float32)
        ring = sq - sq_in
        alb = alb * (1 - ring[..., None]) + np.array(col_rgb) * ring[..., None]

    # Floor depth labels ("-3.8M", "RAMP", "-6.5M")
    v2.draw_text(alb, "-3.8M", 300, 108, 7, (0.08, 0.22, 0.38))
    v2.draw_text(alb, "RAMP", 1185, 108, 7, (0.12, 0.14, 0.16))
    v2.draw_text(alb, "-6.5M", 1560, 108, 7, (0.94, 0.96, 0.98))

    # env_common already flips top-down arrays to bottom-up!
    h_pf = 1.0 - grout * 0.55
    return ec.make_gltf_pbr("Env_PoolFloor34x22", alb, 0.18 + grout * 0.60,
                            ec._height_to_normal(h_pf, 2.4), coat=0.35, normal_strength=0.65)


def build_pool_floor(mats, col, root):
    hx, hz = POOL_L * 0.5, POOL_W * 0.5
    # Piecewise 2-tier floor mesh: shallow flat [-17..2], ramp [2..6], deep pit [6..17]
    x_stops = [-hx, -7.5, RAMP_X0, 3.0, 4.0, 5.0, RAMP_X1, 11.5, hx]
    z_stops = [-hz, -5.5, 0.0, 5.5, hz]
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    grid = []
    for wz in z_stops:
        row = []
        v = (hz - wz) / POOL_W  # z=-11 -> v=1 (top/north), z=+11 -> v=0 (bottom/south)
        for wx in x_stops:
            u = (wx + hx) / POOL_L
            row.append((bm.verts.new(ec.g2b((wx, get_pool_floor_y(wx), wz))), u, v))
        grid.append(row)
    for iz in range(len(z_stops) - 1):
        for ix in range(len(x_stops) - 1):
            a, b = grid[iz][ix], grid[iz][ix + 1]
            c, d = grid[iz + 1][ix + 1], grid[iz + 1][ix]
            # Face normal upward (+Y Godot / +Z Blender)
            f = bm.faces.new((a[0], d[0], c[0], b[0]))
            f.smooth = False
            for loop, item in zip(f.loops, (a, d, c, b)):
                loop[uv_layer].uv = (item[1], item[2])
    ec.finalize_bmesh("Pool_Floor_34x22", bm, mats["pool_floor_34x22"], col, root,
                      smooth=False, auto_uv=False, ensure_upward=True)

    # Thick solid concrete substructure under shallow, ramp, and deep zones (prevents leaks)
    ec.add_box("Pool_SubShallow", (RAMP_X0 + hx + WALL_T + 0.2, 3.25, POOL_W + WALL_T * 2 + 0.4),
               ((-hx - WALL_T + RAMP_X0) * 0.5, FLOOR_SHALLOW - 1.63, 0.0), mats["concrete_marine"], col, root, uv_scale=0.25)
    ec.add_box("Pool_SubDeep", (POOL_L + WALL_T * 2 + 0.4, 0.65, POOL_W + WALL_T * 2 + 0.4),
               (0.0, FLOOR_DEEP - 0.33, 0.0), mats["concrete_marine"], col, root, uv_scale=0.25)
    # Ramp edge backing wedge
    bm_r = bmesh.new()
    v_fl = [
        bm_r.verts.new(ec.g2b((RAMP_X0, FLOOR_SHALLOW - 0.02, -hz - 0.2))),
        bm_r.verts.new(ec.g2b((RAMP_X1, FLOOR_DEEP - 0.02, -hz - 0.2))),
        bm_r.verts.new(ec.g2b((RAMP_X0, FLOOR_DEEP - 0.02, -hz - 0.2))),
        bm_r.verts.new(ec.g2b((RAMP_X0, FLOOR_SHALLOW - 0.02, hz + 0.2))),
        bm_r.verts.new(ec.g2b((RAMP_X1, FLOOR_DEEP - 0.02, hz + 0.2))),
        bm_r.verts.new(ec.g2b((RAMP_X0, FLOOR_DEEP - 0.02, hz + 0.2))),
    ]
    bm_r.faces.new((v_fl[0], v_fl[2], v_fl[1]))
    bm_r.faces.new((v_fl[3], v_fl[4], v_fl[5]))
    bm_r.faces.new((v_fl[0], v_fl[3], v_fl[5], v_fl[2]))
    bm_r.faces.new((v_fl[2], v_fl[5], v_fl[4], v_fl[1]))
    bm_r.faces.new((v_fl[0], v_fl[1], v_fl[4], v_fl[3]))
    ec.finalize_bmesh("Pool_RampCore", bm_r, mats["concrete_marine"], col, root, uv_scale=0.3)

    # 4 recessed stainless floor drain grates (2 shallow, 2 deep pit)
    for i, (dx, dz) in enumerate([(-15.6, -9.6), (-15.6, 9.6), (15.6, -9.6), (15.6, 9.6)]):
        dy = get_pool_floor_y(dx)
        ec.add_box(f"Pool_DrainFrame_{i}", (0.72, 0.03, 0.72), (dx, dy + 0.012, dz),
                   mats["steel_stainless"], col, root, bevel=0.005)
        ec.add_box(f"Pool_DrainCore_{i}", (0.56, 0.036, 0.56), (dx, dy + 0.014, dz),
                   mats["rubber_black"], col, root)
        for s in range(-2, 3):
            ec.add_box(f"Pool_DrainBar_{i}_{s}", (0.56, 0.04, 0.032),
                       (dx, dy + 0.016, dz + s * 0.10), mats["steel_stainless"], col, root)


def build_pool_walls_and_windows(mats, col, root):
    hx, hz = POOL_L * 0.5, POOL_W * 0.5
    wh = -FLOOR_DEEP + DECK_Y
    wy = (FLOOR_DEEP + DECK_Y) * 0.5

    # South, West, East solid tiled walls extending cleanly down to FLOOR_DEEP
    ec.add_box("Pool_Wall_South", (POOL_L + WALL_T * 2, wh, WALL_T),
               (0.0, wy, hz + WALL_T * 0.5), mats["pool_tile"], col, root, uv_scale=0.45)
    ec.add_box("Pool_Wall_West", (WALL_T, DECK_Y - FLOOR_SHALLOW + 0.4, POOL_W),
               (-hx - WALL_T * 0.5, (DECK_Y + FLOOR_SHALLOW - 0.4) * 0.5, 0.0), mats["pool_tile"], col, root, uv_scale=0.45)
    ec.add_box("Pool_Wall_East", (WALL_T, wh, POOL_W),
               (hx + WALL_T * 0.5, wy, 0.0), mats["pool_tile"], col, root, uv_scale=0.45)

    # North wall (z = -11.0) with 5 REAL recessed underwater observation windows
    win_xs = (-12.0, -6.0, 0.0, 6.0, 12.0)
    win_w, win_h = 3.6, 2.0
    win_yb, win_yt = -3.1, -1.1
    nz = -hz - WALL_T * 0.5

    ec.add_box("Pool_WallN_Sill", (POOL_L + WALL_T * 2, win_yb - FLOOR_DEEP, WALL_T),
               (0.0, (FLOOR_DEEP + win_yb) * 0.5, nz), mats["pool_tile"], col, root, uv_scale=0.45)
    ec.add_box("Pool_WallN_Header", (POOL_L + WALL_T * 2, DECK_Y - win_yt, WALL_T),
               (0.0, (win_yt + DECK_Y) * 0.5, nz), mats["pool_tile"], col, root, uv_scale=0.45)
    piers = [
        (-hx - WALL_T, -12.0 - win_w * 0.5),
        (-12.0 + win_w * 0.5, -6.0 - win_w * 0.5),
        (-6.0 + win_w * 0.5, -win_w * 0.5),
        (win_w * 0.5, 6.0 - win_w * 0.5),
        (6.0 + win_w * 0.5, 12.0 - win_w * 0.5),
        (12.0 + win_w * 0.5, hx + WALL_T),
    ]
    for i, (x0, x1) in enumerate(piers):
        ec.add_box(f"Pool_WallN_Pier_{i}", (x1 - x0, win_h, WALL_T),
                   ((x0 + x1) * 0.5, (win_yb + win_yt) * 0.5, nz), mats["pool_tile"], col, root, uv_scale=0.45)

    for i, wx in enumerate(win_xs):
        wy_c = (win_yb + win_yt) * 0.5
        ec.add_box(f"Pool_WinBack_{i}", (win_w + 0.28, win_h + 0.28, 0.14),
                   (wx, wy_c, -hz - WALL_T - 0.18), mats["pool_wall_upper"], col, root)
        ft = 0.09
        ec.add_box(f"Pool_WinFrameT_{i}", (win_w + 0.18, ft, WALL_T + 0.08),
                   (wx, win_yt + ft * 0.35, nz + 0.02), mats["steel_stainless"], col, root, bevel=0.012)
        ec.add_box(f"Pool_WinFrameB_{i}", (win_w + 0.18, ft, WALL_T + 0.08),
                   (wx, win_yb - ft * 0.35, nz + 0.02), mats["steel_stainless"], col, root, bevel=0.012)
        ec.add_box(f"Pool_WinFrameL_{i}", (ft, win_h + 0.18, WALL_T + 0.08),
                   (wx - win_w * 0.5 - ft * 0.35, wy_c, nz + 0.02), mats["steel_stainless"], col, root, bevel=0.012)
        ec.add_box(f"Pool_WinFrameR_{i}", (ft, win_h + 0.18, WALL_T + 0.08),
                   (wx + win_w * 0.5 + ft * 0.35, wy_c, nz + 0.02), mats["steel_stainless"], col, root, bevel=0.012)
        ec.add_box(f"Pool_WinRoomStrip_{i}", (win_w - 0.4, 0.08, 0.05),
                   (wx, win_yt - 0.18, -hz - WALL_T - 0.06), mats["led_warm"], col, root)
        ec.add_box(f"Pool_WinGlass_{i}", (win_w, win_h, 0.06),
                   (wx, wy_c, -hz - 0.22), mats["glass_window"], col, root, cast_shadow=False)

    # Continuous dark-navy depth stripes: -1, -2, -3 full wall; -4, -5, -6 on deep pit walls (x >= 2..6)
    stripes = [
        (-3.0, 0.075, "pool_stripe_navy", -hx),
        (-2.0, 0.075, "pool_stripe_navy", -hx),
        (-1.0, 0.085, "pool_stripe_navy", -hx),
        ( 0.0, 0.15,  "pool_stripe_navy", -hx),
        ( 0.11, 0.05, "pool_stripe_yellow", -hx),
        (-4.0, 0.075, "pool_stripe_navy", 2.3),
        (-5.0, 0.075, "pool_stripe_navy", 3.8),
        (-6.0, 0.085, "pool_stripe_navy", 5.25),
    ]
    for si, (sy, sh, mkey, x_start) in enumerate(stripes):
        mat = mats[mkey]
        ln = hx - x_start - 0.04
        xc = (x_start + hx) * 0.5
        ec.add_box(f"Pool_StripeS_{si}", (ln, sh, 0.018), (xc, sy, hz - 0.01), mat, col, root, cast_shadow=False)
        if x_start <= -hx + 0.1:
            ec.add_box(f"Pool_StripeW_{si}", (0.018, sh, POOL_W - 0.04), (-hx + 0.01, sy, 0.0), mat, col, root, cast_shadow=False)
        ec.add_box(f"Pool_StripeE_{si}", (0.018, sh, POOL_W - 0.04), (hx - 0.01, sy, 0.0), mat, col, root, cast_shadow=False)
        if win_yb - 0.10 <= sy <= win_yt + 0.10:
            for pi, (x0, x1) in enumerate(piers):
                x0c = max(x0, -hx + 0.02)
                x1c = min(x1, hx - 0.02)
                if x1c - x0c > 0.1:
                    ec.add_box(f"Pool_StripeN_{si}_{pi}", (x1c - x0c, sh, 0.018),
                               ((x0c + x1c) * 0.5, sy, -hz + 0.01), mat, col, root, cast_shadow=False)
        else:
            ec.add_box(f"Pool_StripeN_{si}", (ln, sh, 0.018), (xc, sy, -hz + 0.01), mat, col, root, cast_shadow=False)

    # 20 recessed underwater round LED floodlights (upper row y=-1.8, deep pit lower row y=-4.6)
    lamps = []
    for lx in (-13.5, -8.5, -3.5, 1.5, 6.5, 11.5, 15.0):
        lamps.append(((lx, -1.8, hz - 0.02), (90, 0, 0), (lx, -1.8, hz - 0.42)))
    for lx in (-15.0, -9.0, -3.0, 3.0, 9.0, 15.0):
        lamps.append(((lx, -1.8, -hz + 0.02), (-90, 0, 0), (lx, -1.8, -hz + 0.42)))
    for lz in (-6.0, 0.0, 6.0):
        lamps.append(((-hx + 0.02, -1.8, lz), (0, 0, -90), (-hx + 0.42, -1.8, lz)))
        lamps.append(((hx - 0.02, -4.6, lz), (0, 0, 90), (hx - 0.42, -4.6, lz)))
    for lx in (8.5, 13.5):
        lamps.append(((lx, -4.6, hz - 0.02), (90, 0, 0), (lx, -4.6, hz - 0.42)))
        lamps.append(((lx, -4.6, -hz + 0.02), (-90, 0, 0), (lx, -4.6, -hz + 0.42)))
    for i, (pos, rot, _) in enumerate(lamps):
        ec.add_cyl(f"Pool_LampBezel_{i}", 0.19, 0.19, 0.045, pos, mats["steel_stainless"],
                   col, root, rot_deg_g=rot, segs=16)
        ec.add_cyl(f"Pool_LampLens_{i}", 0.14, 0.14, 0.058, pos, mats["led_white"],
                   col, root, rot_deg_g=rot, segs=16)
    return lamps


def build_deck_and_lab_shell(mats, col, root):
    hx, hz = POOL_L * 0.5, POOL_W * 0.5
    ox, oz = hx + DECK_PAD, hz + DECK_PAD
    slab_h = 0.38
    sy = DECK_Y - slab_h * 0.5

    ec.add_box("Deck_North", (ox * 2, slab_h, DECK_PAD), (0.0, sy, -hz - DECK_PAD * 0.5),
               mats["pool_deck"], col, root, uv_scale=0.45)
    ec.add_box("Deck_South", (ox * 2, slab_h, DECK_PAD), (0.0, sy, hz + DECK_PAD * 0.5),
               mats["pool_deck"], col, root, uv_scale=0.45)
    ec.add_box("Deck_West", (DECK_PAD, slab_h, POOL_W), (-hx - DECK_PAD * 0.5, sy, 0.0),
               mats["pool_deck"], col, root, uv_scale=0.45)
    ec.add_box("Deck_East", (DECK_PAD, slab_h, POOL_W), (hx + DECK_PAD * 0.5, sy, 0.0),
               mats["pool_deck"], col, root, uv_scale=0.45)

    # Outer structural concrete apron skirt down below deep pit (-6.85 m)
    sk_h = DECK_Y - FLOOR_DEEP + 0.35
    sk_y = (DECK_Y + FLOOR_DEEP - 0.35) * 0.5
    ec.add_box("Deck_SkirtN", (ox * 2, sk_h, 0.4), (0.0, sk_y, -oz + 0.2), mats["concrete_marine"], col, root, uv_scale=0.22)
    ec.add_box("Deck_SkirtS", (ox * 2, sk_h, 0.4), (0.0, sk_y, oz - 0.2), mats["concrete_marine"], col, root, uv_scale=0.22)
    ec.add_box("Deck_SkirtW", (0.4, sk_h, oz * 2 - 0.8), (-ox + 0.2, sk_y, 0.0), mats["concrete_marine"], col, root, uv_scale=0.22)
    ec.add_box("Deck_SkirtE", (0.4, sk_h, oz * 2 - 0.8), (ox - 0.2, sk_y, 0.0), mats["concrete_marine"], col, root, uv_scale=0.22)

    cw = 0.26
    for name, sz, pos in [
        ("Coping_N", (POOL_L + cw * 2, 0.06, cw), (0.0, DECK_Y + 0.02, -hz - cw * 0.5 + 0.02)),
        ("Coping_S", (POOL_L + cw * 2, 0.06, cw), (0.0, DECK_Y + 0.02, hz + cw * 0.5 - 0.02)),
        ("Coping_W", (cw, 0.06, POOL_W), (-hx - cw * 0.5 + 0.02, DECK_Y + 0.02, 0.0)),
        ("Coping_E", (cw, 0.06, POOL_W), (hx + cw * 0.5 - 0.02, DECK_Y + 0.02, 0.0)),
    ]:
        ec.add_box(name, sz, pos, mats["pvc_white"], col, root, bevel=0.015)

    gw = 0.22
    goff = cw + gw * 0.5 + 0.02
    for name, sz, pos in [
        ("Gutter_N", (POOL_L + goff * 2, 0.022, gw), (0.0, DECK_Y + 0.004, -hz - goff)),
        ("Gutter_S", (POOL_L + goff * 2, 0.022, gw), (0.0, DECK_Y + 0.004, hz + goff)),
        ("Gutter_W", (gw, 0.022, POOL_W + cw * 2), (-hx - goff, DECK_Y + 0.004, 0.0)),
        ("Gutter_E", (gw, 0.022, POOL_W + cw * 2), (hx + goff, DECK_Y + 0.004, 0.0)),
    ]:
        ec.add_box(name, sz, pos, mats["steel_dark"], col, root)

    lh = 2.6
    ly = DECK_Y + lh * 0.5
    ec.add_box("LabWall_N", (ox * 2 + 0.4, lh, 0.36), (0.0, ly, -oz - 0.14), mats["pool_wall_upper"], col, root, uv_scale=0.25)
    ec.add_box("LabWall_W", (0.36, lh, oz * 2 + 0.2), (-ox - 0.14, ly, 0.0), mats["pool_wall_upper"], col, root, uv_scale=0.25)
    ec.add_box("LabWall_E", (0.36, lh, oz * 2 + 0.2), (ox + 0.14, ly, 0.0), mats["pool_wall_upper"], col, root, uv_scale=0.25)
    ec.add_box("LabStripe_N", (ox * 2, 0.16, 0.02), (0.0, DECK_Y + 1.12, -oz + 0.05), mats["safety_yellow"], col, root)
    ec.add_box("LabStripe_W", (0.02, 0.16, oz * 2), (-ox + 0.05, DECK_Y + 1.12, 0.0), mats["safety_yellow"], col, root)
    ec.add_box("LabStripe_E", (0.02, 0.16, oz * 2), (ox - 0.05, DECK_Y + 1.12, 0.0), mats["safety_yellow"], col, root)
    for px in (-18.0, -12.0, -6.0, 0.0, 6.0, 12.0, 18.0):
        ec.add_box(f"LabPilaster_N_{px}", (0.30, lh + 0.15, 0.30), (px, ly + 0.05, -oz + 0.06),
                   mats["steel_dark"], col, root)
    for pz in (-10.0, -5.0, 0.0, 5.0, 10.0):
        ec.add_box(f"LabPilaster_W_{pz}", (0.30, lh + 0.15, 0.30), (-ox + 0.06, ly + 0.05, pz), mats["steel_dark"], col, root)
        ec.add_box(f"LabPilaster_E_{pz}", (0.30, lh + 0.15, 0.30), (ox - 0.06, ly + 0.05, pz), mats["steel_dark"], col, root)

    # Low South safety curb + sleek railing
    ec.add_box("LabCurb_S", (ox * 2 + 0.4, 0.24, 0.28), (0.0, DECK_Y + 0.12, oz - 0.10),
               mats["hazard_yellow"], col, root, uv_scale=0.8)
    for ry in (DECK_Y + 0.62, DECK_Y + 1.05):
        ec.add_strut(f"SouthRail_{ry:.2f}", (-ox + 0.1, ry, oz - 0.10), (ox - 0.1, ry, oz - 0.10),
                     0.024, mats["steel_stainless"], col, root)
    for px in range(-18, 20, 4):
        ec.add_strut(f"SouthPost_{px}", (px, DECK_Y + 0.20, oz - 0.10), (px, DECK_Y + 1.06, oz - 0.10),
                     0.024, mats["steel_stainless"], col, root)

    # 2 stainless underwater ladders on North wall (shallow x=-15.5, deep x=+15.5)
    for li, (lx, ly_bot) in enumerate([(-15.5, -2.8), (15.5, -5.6)]):
        for sx in (-0.24, 0.24):
            ec.add_strut(f"LadderRail_{li}_{sx}", (lx + sx, ly_bot, -hz + 0.14),
                         (lx + sx, DECK_Y + 0.78, -hz + 0.14), 0.022, mats["steel_stainless"], col, root)
            ec.add_strut(f"LadderTop_{li}_{sx}", (lx + sx, DECK_Y + 0.78, -hz + 0.14),
                         (lx + sx, DECK_Y + 0.78, -hz - 0.42), 0.022, mats["steel_stainless"], col, root)
            ec.add_strut(f"LadderBack_{li}_{sx}", (lx + sx, DECK_Y + 0.78, -hz - 0.42),
                         (lx + sx, DECK_Y, -hz - 0.42), 0.022, mats["steel_stainless"], col, root)
        n_rungs = 6 if li == 0 else 12
        for ri in range(n_rungs):
            ry = ly_bot + 0.35 + ri * 0.44
            if ry < DECK_Y:
                ec.add_box(f"LadderRung_{li}_{ri}", (0.48, 0.028, 0.085),
                           (lx, ry, -hz + 0.14), mats["steel_stainless"], col, root)

    # 5 starting blocks on East deck (x = +17.7)
    for bi, bz in enumerate((-8.0, -4.0, 0.0, 4.0, 8.0)):
        ec.add_box(f"StartBase_{bi}", (0.62, 0.12, 0.56), (hx + 0.72, DECK_Y + 0.06, bz),
                   mats["steel_dark"], col, root)
        ec.add_strut(f"StartPed_{bi}", (hx + 0.78, DECK_Y + 0.10, bz), (hx + 0.60, DECK_Y + 0.52, bz),
                     0.075, mats["steel_stainless"], col, root)
        ec.add_box(f"StartTop_{bi}", (0.58, 0.06, 0.54), (hx + 0.56, DECK_Y + 0.55, bz),
                   mats["pool_stripe_navy"], col, root, rot_deg_g=(0, 0, 8))

    # ROV Launch Jib Crane on West deck above DockZone_Havuz (-13.8, -5.5)
    cx, cz = -hx - 1.35, -5.5
    ec.add_cyl("Crane_BasePlate", 0.52, 0.52, 0.08, (cx, DECK_Y + 0.04, cz), mats["steel_dark"], col, root, segs=16)
    ec.add_cyl("Crane_Mast", 0.16, 0.14, 3.0, (cx, DECK_Y + 1.54, cz), mats["safety_yellow"], col, root, segs=16)
    ec.add_cyl("Crane_SlewCollar", 0.22, 0.22, 0.36, (cx, DECK_Y + 2.88, cz), mats["steel_dark"], col, root, segs=16)
    ec.add_box("Crane_Boom", (4.85, 0.22, 0.18), (cx + 2.35, DECK_Y + 2.92, cz),
               mats["safety_yellow"], col, root, bevel=0.012)
    ec.add_strut("Crane_Brace", (cx + 0.12, DECK_Y + 1.65, cz), (cx + 2.65, DECK_Y + 2.86, cz),
                 0.05, mats["steel_dark"], col, root)
    ec.add_cyl("Crane_Winch", 0.20, 0.20, 0.32, (cx - 0.20, DECK_Y + 1.25, cz),
               mats["steel_dark"], col, root, rot_deg_g=(90, 0, 0), segs=16)
    ec.add_box("Crane_HookBlock", (0.18, 0.26, 0.14), (-13.8, DECK_Y + 2.36, cz),
               mats["hazard_yellow"], col, root, bevel=0.012)
    ec.add_strut("Crane_Cable", (-13.8, DECK_Y + 2.86, cz), (-13.8, DECK_Y + 2.48, cz),
                 0.014, mats["steel_stainless"], col, root)

    # Operator control station & yellow tether reel on West deck
    tx, tz = -hx - 1.75, -0.5
    ec.add_box("OpTable_Top", (1.10, 0.06, 2.0), (tx, DECK_Y + 0.86, tz), mats["steel_dark"], col, root)
    for sx in (-0.46, 0.46):
        for sz in (-0.88, 0.88):
            ec.add_strut(f"OpTable_Leg_{sx}_{sz}", (tx + sx, DECK_Y, tz + sz),
                         (tx + sx, DECK_Y + 0.86, tz + sz), 0.025, mats["steel_stainless"], col, root)
    ec.add_box("OpCase_Base", (0.60, 0.16, 0.90), (tx, DECK_Y + 0.97, tz), mats["safety_yellow"], col, root)
    ec.add_box("OpCase_Lid", (0.06, 0.50, 0.90), (tx - 0.26, DECK_Y + 1.24, tz), mats["rubber_black"], col, root, rot_deg_g=(0, 0, 14))
    ec.add_box("OpCase_Screen", (0.02, 0.36, 0.74), (tx - 0.22, DECK_Y + 1.24, tz), mats["led_white"], col, root, rot_deg_g=(0, 0, 14))
    ec.add_cyl("TetherReel_L", 0.40, 0.40, 0.04, (-hx - 1.15, DECK_Y + 0.42, -3.1), mats["steel_dark"], col, root, rot_deg_g=(90, 0, 0), segs=16)
    ec.add_cyl("TetherReel_R", 0.40, 0.40, 0.04, (-hx - 1.15, DECK_Y + 0.42, -2.7), mats["steel_dark"], col, root, rot_deg_g=(90, 0, 0), segs=16)
    ec.add_cyl("TetherReel_Spool", 0.32, 0.32, 0.36, (-hx - 1.15, DECK_Y + 0.42, -2.9), mats["safety_yellow"], col, root, rot_deg_g=(90, 0, 0), segs=16)


def _world_from_local(origin_g, yaw_deg, local_g):
    a = math.radians(yaw_deg)
    ca, sa = math.cos(a), math.sin(a)
    lx, ly, lz = local_g
    return (origin_g[0] + lx * ca + lz * sa, origin_g[1] + ly, origin_g[2] - lx * sa + lz * ca)


def build_pvc_gate_world(name, pos_g, yaw_deg, mats, col, root, w=2.00, h=1.70):
    holder = ec.add_empty(name, pos_g, col, root, rot_deg_g=(0, yaw_deg, 0), size=0.35)
    hw, r = w * 0.5, 0.042
    P = lambda lx, ly, lz: _world_from_local(pos_g, yaw_deg, (lx, ly, lz))
    ec.add_strut(f"{name}_PostL", P(-hw, 0.04, 0), P(-hw, h, 0), r, mats["pvc_white"], col, holder)
    ec.add_strut(f"{name}_PostR", P(hw, 0.04, 0), P(hw, h, 0), r, mats["pvc_white"], col, holder)
    ec.add_strut(f"{name}_Top", P(-hw - 0.04, h, 0), P(hw + 0.04, h, 0), r * 1.05, mats["safety_orange"], col, holder)
    for si, sx in enumerate((-hw, hw)):
        ec.add_cyl(f"{name}_Band_{si}", r * 1.18, r * 1.18, 0.38, P(sx, h * 0.55, 0), mats["safety_orange"], col, holder, segs=12)
        ec.add_cyl(f"{name}_Elbow_{si}", r * 1.40, r * 1.40, 0.14, P(sx, h, 0), mats["steel_dark"], col, holder, segs=12)
        ec.add_box(f"{name}_Foot_{si}", (0.16, 0.08, 0.96), P(sx, 0.04, 0), mats["rubber_black"], col, holder, rot_deg_g=(0, yaw_deg, 0))
        ec.add_box(f"{name}_WeightF_{si}", (0.22, 0.09, 0.26), P(sx, 0.085, 0.32), mats["concrete_marine"], col, holder, rot_deg_g=(0, yaw_deg, 0))
        ec.add_box(f"{name}_WeightB_{si}", (0.22, 0.09, 0.26), P(sx, 0.085, -0.32), mats["concrete_marine"], col, holder, rot_deg_g=(0, yaw_deg, 0))
    ec.add_cyl(f"{name}_Beacon", 0.065, 0.065, 0.10, P(0, h + 0.08, 0), mats["led_green"], col, holder, segs=12)
    return holder


def build_hoop(name, center_g, yaw_deg, r_inner, mat_key, mats, col, root):
    r_maj = r_inner + 0.06
    fy = get_pool_floor_y(center_g[0])
    holder = ec.add_empty(name, center_g, col, root, rot_deg_g=(0, yaw_deg, 0), size=0.30)
    ec.add_spoked_valve(f"{name}_Ring", center_g, r_maj, mats[mat_key], col, holder,
                        rot_deg_g=(90, yaw_deg, 0), spokes=0)
    P = lambda lx, ly: _world_from_local(center_g, yaw_deg, (lx, ly, 0.0))
    for i, a in enumerate((0, 90, 180, 270)):
        ar = math.radians(a)
        ec.add_box(f"{name}_LED_{i}", (0.10, 0.10, 0.10), P(math.cos(ar) * r_maj, math.sin(ar) * r_maj),
                   mats["led_amber"], col, holder, rot_deg_g=(0, yaw_deg, 0))
    bot_y = center_g[1] - r_maj - 0.04
    ec.add_strut(f"{name}_Tether", (center_g[0], bot_y, center_g[2]),
                 (center_g[0], fy + 0.14, center_g[2]), 0.016, mats["steel_stainless"], col, holder)
    ec.add_box(f"{name}_Anchor", (0.54, 0.18, 0.54), (center_g[0], fy + 0.09, center_g[2]),
               mats["concrete_marine"], col, holder, rot_deg_g=(0, yaw_deg, 0))
    ec.add_cyl(f"{name}_Float", 0.09, 0.09, 0.28, (center_g[0], center_g[1] + r_maj + 0.09, center_g[2]),
               mats["safety_yellow"], col, holder, rot_deg_g=(0, yaw_deg, 90), segs=12)


def build_training_stations(mats, col, root):
    for i, (px, pz) in enumerate(LINE_PTS_G):
        ec.add_empty(f"Pool_LinePath_{i:02d}", (px, get_pool_floor_y(px) + 0.10, pz), col, root, size=0.18)

    # DockZone_Havuz launch & equipment swap platform on West shallow shelf
    dock_info = v2.add_dock_zone_pad(
        "DockZone_Havuz", (-13.8, FLOOR_SHALLOW, -5.5), 3.4, 3.4,
        mats["dock_pad_havuz"], mats, col, root, yaw_deg=-90.0, thickness=0.12,
        label_desc="Havuz Kalkış & Ekipman Değişim Platformu",
    )

    # Spacious slalom gates & hoops (>= 4.8 m spacing!) spanning shallow -> ramp -> deep pit
    build_pvc_gate_world("Pool_Gate_0", (-9.0, FLOOR_SHALLOW, -5.5), 90.0, mats, col, root)
    build_hoop("Pool_Hoop_0", (-3.8, -2.15, -5.5), 90.0, 0.85, "safety_orange", mats, col, root)
    build_pvc_gate_world("Pool_Gate_1", (-0.5, FLOOR_SHALLOW, 0.0), 0.0, mats, col, root)
    build_hoop("Pool_Hoop_1", (4.0, -3.20, 2.5), 90.0, 0.85, "safety_yellow", mats, col, root)
    build_pvc_gate_world("Pool_Gate_2", (8.8, FLOOR_DEEP, 2.5), 90.0, mats, col, root)
    build_hoop("Pool_Hoop_2", (12.8, -4.30, -2.8), 0.0, 0.85, "safety_orange", mats, col, root)
    build_pvc_gate_world("Pool_Gate_3", (8.5, FLOOR_DEEP, -6.8), 90.0, mats, col, root)

    # Mini Pipe-Following Track in the East deep pit (y = -6.5)
    pz_pipe, py_pipe = 7.4, FLOOR_DEEP + 0.22
    ec.add_cyl("MiniPipe_Main", 0.11, 0.11, 8.2, (11.2, py_pipe, pz_pipe),
               mats["pipe_yellow"], col, root, rot_deg_g=(0, 0, 90), segs=20)
    for fi, fx in enumerate((7.8, 10.0, 12.2, 14.4)):
        ec.add_cyl(f"MiniPipe_Flange_{fi}", 0.17, 0.17, 0.08, (fx, py_pipe, pz_pipe),
                   mats["steel_dark"], col, root, rot_deg_g=(0, 0, 90), segs=16)
        ec.add_box(f"MiniPipe_Cradle_{fi}", (0.26, 0.20, 0.48), (fx, FLOOR_DEEP + 0.10, pz_pipe),
                   mats["concrete_marine"], col, root)
    ec.add_cyl("MiniPipe_Stub", 0.08, 0.08, 0.48, (11.2, py_pipe + 0.24, pz_pipe), mats["pipe_yellow"], col, root, segs=14)
    ec.add_spoked_valve("MiniPipe_Valve", (11.2, py_pipe + 0.50, pz_pipe), 0.16, mats["safety_red"], col, root, spokes=5)
    ec.add_empty("Pool_MiniPipe_Center", (11.2, py_pipe, pz_pipe), col, root, size=0.25)

    # Manipulator Task Stand in deep pit facing -X @ (15.2, -6.5, 0.45)
    sx, sy0, sz = 15.2, FLOOR_DEEP, 0.45
    stand = ec.add_empty("Pool_TaskStand", (sx, sy0, sz), col, root, rot_deg_g=(0, 90, 0), size=0.35)
    for lx in (-0.38, 0.38):
        for lz in (-0.86, 0.86):
            ec.add_strut(f"Stand_Leg_{lx}_{lz}", (sx + lx, sy0 + 0.04, sz + lz), (sx + lx, sy0 + 1.56, sz + lz), 0.032, mats["pvc_white"], col, stand)
    for lz in (-0.86, 0.86):
        ec.add_strut(f"Stand_SideT_{lz}", (sx - 0.38, sy0 + 1.56, sz + lz), (sx + 0.38, sy0 + 1.56, sz + lz), 0.028, mats["pvc_white"], col, stand)
    ec.add_box("Stand_Base", (0.94, 0.12, 1.94), (sx, sy0 + 0.06, sz), mats["concrete_marine"], col, stand)
    ec.add_box("Stand_Panel", (0.06, 1.02, 1.76), (sx - 0.36, sy0 + 1.02, sz), mats["steel_dark"], col, stand)
    ec.add_box("Stand_PanelTrim", (0.08, 0.08, 1.80), (sx - 0.37, sy0 + 1.52, sz), mats["hazard_yellow"], col, stand)
    ec.add_cyl("Stand_Beacon", 0.07, 0.07, 0.12, (sx - 0.36, sy0 + 1.64, sz), mats["led_amber"], col, stand, segs=12)
    for vi, (dz, mkey) in enumerate([(-0.56, "safety_red"), (0.0, "safety_yellow"), (0.56, "safety_green")]):
        ec.add_cyl(f"Stand_ValveCollar_{vi}", 0.075, 0.075, 0.12, (sx - 0.43, sy0 + 1.18, sz + dz), mats["steel_stainless"], col, stand, rot_deg_g=(0, 0, 90), segs=14)
        ec.add_spoked_valve(f"Stand_Valve_{vi}", (sx - 0.50, sy0 + 1.18, sz + dz), 0.145, mats[mkey], col, stand, rot_deg_g=(0, 0, 90), spokes=5)
    for pi, dz in enumerate((-0.48, -0.14)):
        ec.add_cyl(f"Stand_PinSocket_{pi}", 0.045, 0.045, 0.10, (sx - 0.41, sy0 + 0.76, sz + dz), mats["steel_stainless"], col, stand, rot_deg_g=(0, 0, 90), segs=12)
        ec.add_cyl(f"Stand_PinStem_{pi}", 0.018, 0.018, 0.12, (sx - 0.49, sy0 + 0.76, sz + dz), mats["safety_orange"], col, stand, rot_deg_g=(0, 0, 90), segs=10)
        ec.add_cyl(f"Stand_PinTBar_{pi}", 0.018, 0.018, 0.14, (sx - 0.55, sy0 + 0.76, sz + dz), mats["safety_orange"], col, stand, rot_deg_g=(90, 0, 0), segs=10)
    ec.add_box("Stand_Flap", (0.04, 0.30, 0.44), (sx - 0.42, sy0 + 0.76, sz + 0.42), mats["safety_blue"], col, stand, rot_deg_g=(0, 0, 12))

    # 3 Colored Pick-and-Place Sorting Bins on shallow south deck (-4.8, -3.0, -1.2 @ z=7.6)
    bins_info = {}
    for bi, (bx, mkey) in enumerate([(-4.8, "safety_red"), (-3.0, "safety_green"), (-1.2, "safety_yellow")]):
        bz, sy_s = 7.6, FLOOR_SHALLOW
        ec.add_empty(f"Pool_Bin_{bi}", (bx, sy_s + 0.18, bz), col, root, size=0.22)
        bins_info[f"Pool_Bin_{bi}"] = [bx, sy_s + 0.18, bz]
        ec.add_box(f"Bin_Base_{bi}", (0.82, 0.05, 0.82), (bx, sy_s + 0.025, bz), mats["rubber_black"], col, root)
        for lx in (-0.38, 0.38):
            for lz in (-0.38, 0.38):
                ec.add_box(f"Bin_Post_{bi}_{lx}_{lz}", (0.055, 0.36, 0.055), (bx + lx, sy_s + 0.18, bz + lz), mats[mkey], col, root)
        for ry in (sy_s + 0.16, sy_s + 0.34):
            ec.add_box(f"Bin_RailN_{bi}_{ry:.2f}", (0.82, 0.05, 0.04), (bx, ry, bz - 0.38), mats[mkey], col, root)
            ec.add_box(f"Bin_RailS_{bi}_{ry:.2f}", (0.82, 0.05, 0.04), (bx, ry, bz + 0.38), mats[mkey], col, root)
            ec.add_box(f"Bin_RailW_{bi}_{ry:.2f}", (0.04, 0.05, 0.82), (bx - 0.38, ry, bz), mats[mkey], col, root)
            ec.add_box(f"Bin_RailE_{bi}_{ry:.2f}", (0.04, 0.05, 0.82), (bx + 0.38, ry, bz), mats[mkey], col, root)

    # Sample Tray at (-7.4, -3.8, 7.6) with 6 grab-ready colored samples
    stx, stz, sy_s = -7.4, 7.6, FLOOR_SHALLOW
    ec.add_box("SampleTray_Base", (1.42, 0.07, 0.96), (stx, sy_s + 0.035, stz), mats["rubber_black"], col, root)
    for nm, sz, pos in [
        ("SampleTray_RimN", (1.46, 0.11, 0.05), (stx, sy_s + 0.055, stz - 0.47)),
        ("SampleTray_RimS", (1.46, 0.11, 0.05), (stx, sy_s + 0.055, stz + 0.47)),
        ("SampleTray_RimW", (0.05, 0.11, 0.96), (stx - 0.70, sy_s + 0.055, stz)),
        ("SampleTray_RimE", (0.05, 0.11, 0.96), (stx + 0.70, sy_s + 0.055, stz)),
    ]:
        ec.add_box(nm, sz, pos, mats["pvc_white"], col, root)
    samples_info = {}
    samples = [
        (-0.44, -0.22, "safety_red", "cyl"),
        ( 0.00, -0.22, "safety_green", "cyl"),
        ( 0.44, -0.22, "safety_yellow", "cyl"),
        (-0.44,  0.22, "safety_red", "box"),
        ( 0.00,  0.22, "safety_green", "box"),
        ( 0.44,  0.22, "safety_yellow", "box"),
    ]
    for si, (dx, dz, mkey, shape) in enumerate(samples):
        px, pz = stx + dx, stz + dz
        ec.add_empty(f"Pool_Sample_{si}", (px, sy_s + 0.18, pz), col, root, size=0.14)
        samples_info[f"Pool_Sample_{si}"] = [round(px, 2), round(sy_s + 0.18, 2), round(pz, 2)]
        if shape == "cyl":
            ec.add_cyl(f"SampleBody_{si}", 0.075, 0.075, 0.18, (px, sy_s + 0.16, pz), mats[mkey], col, root, segs=14)
        else:
            ec.add_box(f"SampleBody_{si}", (0.15, 0.16, 0.15), (px, sy_s + 0.15, pz), mats[mkey], col, root)
        ec.add_cyl(f"SampleStem_{si}", 0.015, 0.015, 0.08, (px, sy_s + 0.28, pz), mats["pvc_white"], col, root, segs=8)
        ec.add_cyl(f"SampleTBar_{si}", 0.015, 0.015, 0.12, (px, sy_s + 0.32, pz), mats["pvc_white"], col, root, rot_deg_g=(0, 0, 90), segs=8)

    # Optical Calibration Easel in SW calibration zone (-12.2, -3.8, 9.2) facing -Z
    ex, ez = -12.2, 9.2
    ec.add_empty("Pool_CalibBoard", (ex, sy_s + 0.85, ez), col, root, size=0.30)
    ec.add_box("CalibEasel_Back", (1.68, 1.18, 0.055), (ex, sy_s + 0.92, ez), mats["steel_dark"], col, root, rot_deg_g=(8, 0, 0))
    ec.add_curved_decal("CalibEasel_Face", (ex, sy_s + 0.925, ez - 0.034), (8, 0, 0), 1.58, 1.08, mats["calib_board"], col, root)
    for lx in (-0.72, 0.72):
        ec.add_strut(f"CalibLegF_{lx}", (ex + lx, sy_s + 0.04, ez - 0.12), (ex + lx, sy_s + 1.48, ez + 0.10), 0.026, mats["steel_stainless"], col, root)
        ec.add_strut(f"CalibLegB_{lx}", (ex + lx, sy_s + 0.04, ez + 0.62), (ex + lx, sy_s + 1.46, ez + 0.12), 0.026, mats["steel_stainless"], col, root)
        ec.add_box(f"CalibFoot_{lx}", (0.20, 0.08, 0.92), (ex + lx, sy_s + 0.04, ez + 0.24), mats["concrete_marine"], col, root)

    # Scale test cubes & shallow + deep depth ruler poles
    ec.add_box("ScaleBlock_25cm", (0.25, 0.25, 0.25), (-15.0, sy_s + 0.125, 4.2), mats["hazard_yellow"], col, root, uv_scale=1.5)
    ec.add_box("ScaleBlock_50cm", (0.50, 0.50, 0.50), (-14.8, sy_s + 0.25, 5.2), mats["hazard_crimson"], col, root, uv_scale=1.0)
    ec.add_cyl("DepthPole_Deep", 0.06, 0.06, 6.2, (15.6, -3.4, -9.2), mats["pvc_white"], col, root, segs=12)
    for dy in (-6.0, -5.0, -4.0, -3.0, -2.0, -1.0):
        ec.add_cyl(f"DepthPole_DeepBand_{dy}", 0.072, 0.072, 0.20, (15.6, dy, -9.2), mats["safety_red"], col, root, segs=12)
    ec.add_box("DepthPole_DeepBase", (0.50, 0.12, 0.50), (15.6, FLOOR_DEEP + 0.06, -9.2), mats["concrete_marine"], col, root)

    return dock_info, samples_info, bins_info


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--samples", type=int, default=32)
    ap.add_argument("--no-render", action="store_true")
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    args = ap.parse_args(argv)

    scene = ec.reset_scene()
    ec.configure_cycles(scene, samples=args.samples, exposure=0.05)

    env_col = ec.make_col("Env_Havuz")
    prev_col = ec.make_col("PreviewOnly")
    root = ec.add_empty("Env_Havuz_Root", (0, 0, 0), env_col, size=0.6)

    mats = ec.build_env_materials()
    mats["pool_floor_34x22"] = make_pool_floor_34x22_material()
    mats["dock_pad_havuz"] = v2.make_dock_pad_material("Env_DockPadHavuz", label="DOCK", accent=(0.14, 0.90, 0.42))

    build_pool_floor(mats, env_col, root)
    lamps = build_pool_walls_and_windows(mats, env_col, root)
    build_deck_and_lab_shell(mats, env_col, root)
    dock_info, samples_info, bins_info = build_training_stations(mats, env_col, root)

    spawn_g = (-13.8, -1.8, -5.5)
    tether_g = (-16.0, 0.35, -5.5)
    ec.add_empty("Spawn_ROV", spawn_g, env_col, root, rot_deg_g=(0, -90, 0), size=0.45)
    ec.add_empty("TetherAnchor", tether_g, env_col, root, size=0.35)

    os.makedirs(ec.ENV_OUT_DIR, exist_ok=True)
    out_glb = os.path.join(ec.ENV_OUT_DIR, "env_havuz.glb")
    out_blend = os.path.join(ec.ENV_OUT_DIR, "env_havuz.blend")
    n_objs, n_tris = ec.count_stats(env_col)
    glb_bytes = ec.export_env_glb(env_col, out_glb)
    print(f"[STATS] env_havuz: {n_objs} mesh objects, {n_tris:,} tris, {glb_bytes / (1024 * 1024):.2f} MB")

    # Manifest v2 entry
    ec.save_manifest_entry("havuz", {
        "display_name": "Havuz (34×22 m · 2 Kademeli Test & Eğitim)",
        "glb": "env_havuz.glb",
        "blend": "env_havuz.blend",
        "root": "Env_Havuz_Root",
        "mesh_objects": n_objs,
        "triangles": n_tris,
        "glb_bytes": glb_bytes,
        "water_profile": "POOL_CLEAR",
        "water_density_kg_m3": 998.2,
        "water_surface_y": 0.0,
        "floor_y": FLOOR_DEEP,
        "floor_shallow_y": FLOOR_SHALLOW,
        "floor_deep_y": FLOOR_DEEP,
        "ramp_x_range": [RAMP_X0, RAMP_X1],
        "bounds_m": {"x": [-17.0, 17.0], "y": [FLOOR_DEEP, 0.0], "z": [-11.0, 11.0]},
        "world_border_bounds": {"x": [-16.6, 16.6], "y": [FLOOR_DEEP + 0.2, 0.0], "z": [-10.6, 10.6]},
        "spawn_rov": list(spawn_g),
        "spawn_yaw_deg": -90.0,
        "tether_anchor": list(tether_g),
        "dock_zone": dock_info,
        "lamp_positions": [list(lp) for _, _, lp in lamps],
        "interactable_spawns": {
            "samples": samples_info,
            "bins": bins_info,
            "task_stand": [15.2, FLOOR_DEEP, 0.45],
            "calib_board": [-12.2, FLOOR_SHALLOW + 0.85, 9.2],
        },
        "dark_interiors": [],
        "waypoints": [[x, round(get_pool_floor_y(x), 3), z] for x, z in LINE_PTS_G],
        "line_following_waypoints": [[x, round(get_pool_floor_y(x), 3), z] for x, z in LINE_PTS_G],
        "inspection_targets": {
            "InspectTarget_TaskStand": {"type": "valve", "pos": [14.7, FLOOR_DEEP + 1.18, 0.45], "normal": [-1, 0, 0]},
            "InspectTarget_MiniPipeValve": {"type": "valve", "pos": [11.2, FLOOR_DEEP + 0.72, 7.4], "normal": [0, 1, 0]},
            "InspectTarget_CalibBoard": {"type": "calib", "pos": [-12.2, FLOOR_SHALLOW + 0.92, 9.1], "normal": [0, 0, -1]},
        },
        "gates": ["Pool_Gate_0", "Pool_Gate_1", "Pool_Gate_2", "Pool_Gate_3"],
        "hoops": ["Pool_Hoop_0", "Pool_Hoop_1", "Pool_Hoop_2"],
        "bins": ["Pool_Bin_0", "Pool_Bin_1", "Pool_Bin_2"],
        "samples": [f"Pool_Sample_{i}" for i in range(6)],
        "task_stand": "Pool_TaskStand",
        "calib_board": "Pool_CalibBoard",
    })

    # PreviewOnly lighting, water surface & real ROV scale references
    ec.setup_world_gradient(scene, (0.08, 0.22, 0.28), (0.36, 0.56, 0.66), (0.72, 0.86, 0.94), strength=0.85)
    ec.add_sun("PreviewSun", (24, 34, 28), 2.1, (0.94, 0.98, 1.0), prev_col, angle_deg=6.0)
    ec.add_area_light("LabSkylight_1", (-8, 10.0, 0), (-8, -4, 0), 1850, (0.66, 0.92, 1.0), 12.0, 16.0, prev_col, 115.0)
    ec.add_area_light("LabSkylight_2", (8, 10.0, 0), (8, -6, 0), 2150, (0.66, 0.92, 1.0), 12.0, 16.0, prev_col, 115.0)
    for i, (_, _, lpos) in enumerate(lamps):
        ec.add_point_light(f"PoolLampPt_{i}", lpos, 150.0, (0.66, 0.94, 1.0), prev_col, radius=0.20)

    water = ec.add_box("PreviewWater", (POOL_L - 0.04, 0.02, POOL_W - 0.04),
                       (0.0, 0.0, 0.0), mats["_preview_water"], prev_col, cast_shadow=False)
    water.visible_shadow = False

    ec.append_rov_scale_ref("kobra6_mitras_std", "KOBRA6_Root", (-13.8, -3.55, -5.5), (0, -90, 0), prev_col, headlights_energy=180.0, tag="Dock")
    ec.append_rov_scale_ref("golyat8_utras", "GOLYAT8_Root", (13.6, -5.3, 0.45), (0, -90, 0), prev_col, headlights_energy=240.0, tag="DeepPit")

    bpy.ops.wm.save_as_mainfile(filepath=out_blend)
    print(f"[SAVE] {out_blend}")

    if not args.no_render:
        views = [
            {"name": "env_havuz_v2_overview.png", "pos": (-4.5, 17.5, 25.5), "tgt": (0.5, -3.0, -0.5),
             "lens": 22.0, "rx": 1440, "ry": 810, "exposure": -0.22, "hide": ["PreviewWater"]},
            {"name": "env_havuz_v2_dock_tier.png", "pos": (-6.0, -1.6, 2.5), "tgt": (-12.8, -3.5, -5.5),
             "lens": 24.0, "rx": 1280, "ry": 720, "exposure": -0.15, "hide": ["PreviewWater"]},
            {"name": "env_havuz_v2_ramp_deep.png", "pos": (-3.5, -1.4, -1.5), "tgt": (11.5, -5.4, 0.8),
             "lens": 24.0, "rx": 1280, "ry": 720, "exposure": -0.18, "hide": ["PreviewWater"]},
        ]
        ec.render_views(scene, prev_col, RENDERS_DIR, views)
    print("[DONE] env_havuz complete!")


if __name__ == "__main__":
    main()
