#!/usr/bin/env python3
"""
Builds ROVLab Map 4 (NEW): 'Abisal Çukur' — Mariana-style 350 m Deep Tectonic Trench.

Clean wide terraced amphitheater canyon (140 x 140 m footprint, x:[-70,+70], z:[-70,+70]):
  - Shelf 1 (y = -18 m, z:[26..56]): Research Platform & DockZone_Abisal (spawn_rov)
  - Threshold 2 (y = -105 m, z:[-8..12] — Acrylic 100 m crush limit!): 100M pylon, sensor cage, fissure vent
  - Threshold 3 (y = -215 m, z:[-38..-20]): Basalt tectonic bridge arch, basalt columns, capsule wreck, 200M pylon
  - Abyssal Floor (y = -345 m, z:[-66..-48] — Aluminum 300 m crush limit!): 6 Black Smokers, 300M/340M pylons, blackbox

Strictly inside tools/blender/ (zero Godot files touched):
  - tools/blender/out/environments/env_abisal_cukur.blend
  - tools/blender/out/environments/env_abisal_cukur.glb
  - tools/blender/out/environments/environments_manifest.json (entry: "abisal_cukur", Manifest v2)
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


def smoothstep(e0, e1, x):
    if e0 > e1:
        t = clamp((e0 - x) / max(e0 - e1, 1e-6), 0.0, 1.0)
        return t * t * (3.0 - 2.0 * t)
    t = clamp((x - e0) / max(e1 - e0, 1e-6), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def get_trench_height(x, z):
    """Broad stepped Mariana-style amphitheater trench: 4 flat horizontal terraces (-18/-105/-215/-345 m),
    zero sharp Gaussian cones/spikes, steep layered basalt side & back cliffs."""
    # Longitudinal stepped terrace spine (monotonically stepping down from +Z south to -Z north)
    y_spine = -18.0
    y_spine += (-105.0 - (-18.0)) * smoothstep(26.0, 12.0, z)   # S1 -> S2
    y_spine += (-215.0 - (-105.0)) * smoothstep(-8.0, -20.0, z)  # S2 -> S3
    y_spine += (-345.0 - (-215.0)) * smoothstep(-38.0, -48.0, z) # S3 -> S4

    # Wide flat central corridor (half-width ~22 m) rising smoothly into steep tectonic cliffs beyond |x| > 24..64
    half_w = 24.0 - 3.0 * smoothstep(10.0, -50.0, z)
    wob_x = math.sin(z * 0.075) * 2.8 + math.cos(z * 0.16) * 1.2
    wall_t = smoothstep(half_w, 62.0, abs(x) + wob_x)
    rim_y = -18.0 + math.sin(z * 0.06 + x * 0.04) * 3.0
    y_val = y_spine * (1.0 - wall_t) + rim_y * wall_t

    # Steep back north amphitheater wall closing behind z < -62
    north_t = smoothstep(-62.0, -70.0, z + math.cos(x * 0.08) * 1.8)
    y_val = y_val * (1.0 - north_t) + (-24.0) * north_t

    # Subtle tectonic rock strata ONLY on steep side slopes (ZERO bumps on the 4 flat landing shelves!)
    on_slope = wall_t * (1.0 - wall_t) * 4.0
    strata = math.sin(y_val * 0.14) * 1.6 + math.sin(x * 0.15 + z * 0.11) * 1.8
    return y_val + strata * on_slope


def build_trench_terrain(mats, col, root):
    nx, nz = 128, 128
    x0, x1 = -70.0, 70.0
    z0, z1 = -70.0, 70.0
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    grid = []
    for iz in range(nz + 1):
        wz = z0 + (z1 - z0) * (iz / nz)
        row = []
        for ix in range(nx + 1):
            wx = x0 + (x1 - x0) * (ix / nx)
            wy = get_trench_height(wx, wz)
            v = bm.verts.new(ec.g2b((wx, wy, wz)))
            row.append((v, wx * 0.09, wz * 0.09, wy))
        grid.append(row)
    for iz in range(nz):
        for ix in range(nx):
            a, b, c, d = grid[iz][ix], grid[iz][ix + 1], grid[iz + 1][ix + 1], grid[iz + 1][ix]
            f = bm.faces.new((a[0], d[0], c[0], b[0]))
            f.smooth = True
            avg_y = (a[3] + b[3] + c[3] + d[3]) * 0.25
            dy = max(abs(a[3] - b[3]), abs(a[3] - d[3]))
            f.material_index = 1 if (dy > 2.5 or avg_y < -280.0) else 0
            for loop, item in zip(f.loops, (a, d, c, b)):
                loop[uv_layer].uv = (item[1], item[2])
    obj = ec.finalize_bmesh("TrenchTerrain", bm, mats["rock_seabed"], col, root,
                            smooth=True, smooth_angle_deg=72.0, auto_uv=False, ensure_upward=True)
    ec.set_mat(obj, mats["rock_vent"], 1)

    v2.add_seabed_skirt("SeabedSkirt", get_trench_height, x0, x1, z0, z1,
                        -385.0, mats["rock_vent"], col, root, nx=32, nz=32, flare_m=12.0, uv_scale=0.04)
    return obj


def _build_smoker(name, xz, vh, mats, col, parent, seed=1):
    vx, vz = xz
    vy = get_trench_height(vx, vz)
    vn = ec.add_empty(name, (vx, vy, vz), col, parent)
    ec.add_boulder(f"{name}_Talus", (vx, vy - 0.3, vz), 2.8, mats["rock_vent"], col, vn, seed=seed, squash=(1.2, 0.45, 1.15), subdiv=2)
    rng = random.Random(seed)
    for ti in range(5):
        t0 = ti / 5.0
        r0 = 1.45 * (1 - t0) + 0.50 * t0
        r1 = 1.15 * (1 - t0) + 0.38 * t0
        ec.add_cyl(f"{name}_T_{ti}", r0, r1, vh / 4.0,
                   (vx + rng.uniform(-0.15, 0.15), vy + (t0 + 0.10) * vh, vz + rng.uniform(-0.15, 0.15)),
                   mats["rock_vent"], col, vn, segs=10, uv_scale=0.4)
    ec.add_hollow_pipe_segment(f"{name}_Crater", 0.28, 0.54, 0.60, (vx, vy + vh - 0.05, vz),
                               (90, seed % 90, 0), mats["rock_vent"], col, vn, segs=10)
    ec.add_cyl(f"{name}_Magma", 0.30, 0.34, 0.18, (vx, vy + vh - 0.18, vz), mats["magma_glow"], col, vn, segs=10)
    return [round(vx, 2), round(vy + vh + 0.2, 2), round(vz, 2)]


def build_shelf1_dock(mats, col, root):
    sz = 38.0
    sy = -18.0
    grp = ec.add_empty("Shelf1_ResearchPlatform", (0.0, sy, sz), col, root, size=0.8)
    ec.add_box("S1_Slab", (14.0, 0.85, 14.0), (0.0, sy + 0.15, sz), mats["concrete_marine"], col, grp, uv_scale=0.25)
    dock_info = v2.add_dock_zone_pad(
        "DockZone_Abisal", (0.0, sy + 0.58, sz), 6.2, 6.2,
        mats["dock_pad_abisal"], mats, col, grp, yaw_deg=0.0, thickness=0.08,
        label_desc="Abisal Çukur Araştırma Platformu & İkmal Pisti",
    )
    ec.add_strut("S1_RiserCable", (0.0, sy + 0.8, sz + 4.0), (0.0, 0.0, sz + 4.0), 0.08, mats["safety_yellow"], col, grp, segs=8)
    ec.add_cyl("S1_SurfaceBuoy", 1.35, 1.15, 1.4, (0.0, -0.1, sz + 4.0), mats["safety_orange"], col, grp, segs=16)
    ec.add_cyl("S1_BuoyBeacon", 0.22, 0.20, 0.36, (0.0, 0.78, sz + 4.0), mats["led_green"], col, grp, segs=10)
    for lx in (-4.8, 0.0, 4.8):
        ec.add_cyl(f"S1_EdgeLight_{lx}", 0.16, 0.14, 0.26, (lx, sy + 0.72, 31.4), mats["led_amber"], col, grp, segs=10)
    return dock_info


def build_threshold2_105m(mats, col, root, lamp_pts):
    y2 = -105.0
    z2 = 2.0
    grp = ec.add_empty("Threshold2_105m_AcrylicLimit", (0.0, y2, z2), col, root, size=0.8)
    v2.add_depth_marker_pylon("DepthPylon_100m", (6.5, get_trench_height(6.5, 3.0), 3.0), "100M",
                              mats["sign_100m"], mats, col, grp, yaw_deg=30.0, beacon_key="led_amber", height=5.8)
    lamp_pts.append([6.5, y2 + 6.2, 3.0])

    cx, cz = -5.5, 1.5
    cy = get_trench_height(cx, cz)
    ec.add_box("SensorCage_Base", (2.8, 0.24, 2.8), (cx, cy + 0.12, cz), mats["steel_rusted"], col, grp)
    for sx in (-1.2, 1.2):
        for sz in (-1.2, 1.2):
            ec.add_strut(f"SC_Leg_{sx}_{sz}", (cx + sx, cy + 0.20, cz + sz), (cx + sx * 0.85, cy + 2.8, cz + sz * 0.85), 0.08, mats["safety_yellow"], col, grp, segs=8)
    ec.add_box("SensorCage_Top", (2.4, 0.22, 2.4), (cx, cy + 2.85, cz), mats["safety_yellow"], col, grp)
    ec.add_cyl("SensorCage_Sphere", 0.55, 0.55, 0.85, (cx, cy + 1.45, cz), mats["steel_dark"], col, grp, segs=14)
    ec.add_cyl("SensorCage_Beacon", 0.16, 0.16, 0.28, (cx, cy + 3.12, cz), mats["led_red"], col, grp, segs=10)

    vt = _build_smoker("T2_FissureVent", (0.5, 0.5), 5.6, mats, col, grp, seed=201)
    lamp_pts.append(vt)

    by = get_trench_height(-0.5, 8.2)
    ec.add_strut("Buoy100_Cable", (-0.5, by + 0.1, 8.2), (-0.5, by + 5.2, 8.2), 0.04, mats["steel_dark"], col, grp, segs=6)
    ec.add_cyl("Buoy100_Float", 0.72, 0.62, 1.1, (-0.5, by + 5.6, 8.2), mats["safety_orange"], col, grp, segs=14)
    ec.add_cyl("Buoy100_LED", 0.18, 0.18, 0.26, (-0.5, by + 6.3, 8.2), mats["led_amber"], col, grp, segs=10)


def build_threshold3_215m(mats, col, root, lamp_pts):
    y3 = -215.0
    z3 = -29.0
    grp = ec.add_empty("Threshold3_215m_TectonicBridge", (0.0, y3, z3), col, root, size=0.8)
    v2.add_depth_marker_pylon("DepthPylon_200m", (7.8, get_trench_height(7.8, -26.0), -26.0), "200M",
                              mats["sign_200m"], mats, col, grp, yaw_deg=28.0, beacon_key="led_amber", height=5.8)
    lamp_pts.append([7.8, y3 + 6.2, -26.0])

    # Dramatic natural basalt tectonic bridge arch spanning cleanly across S3
    bm = bmesh.new()
    rng_a = random.Random(419)
    n_arc, n_ring = 18, 10
    rings = []
    for k in range(n_arc + 1):
        t = k / n_arc
        ang = math.pi * (1.0 - t)
        cx_l = math.cos(ang) * 18.0
        cy_l = math.sin(ang) * 15.0 - 1.5
        rad_base = 3.8 - math.sin(ang) * 1.1
        tang = Vector((math.sin(ang) * 18.0, math.cos(ang) * 15.0, 0.0)).normalized()
        n1 = Vector((0, 0, 1))
        n2 = tang.cross(n1).normalized()
        ring = []
        for i in range(n_ring):
            b = (i / n_ring) * 2.0 * math.pi
            r_j = rad_base * (0.82 + 0.24 * math.sin(b * 3 + k * 0.8) + rng_a.uniform(-0.08, 0.08))
            pt_l = Vector((cx_l, cy_l, 0.0)) + n1 * (math.cos(b) * r_j * 1.15) + n2 * (math.sin(b) * r_j)
            ring.append(bm.verts.new(ec.g2b((pt_l.x, y3 + pt_l.y, z3 + pt_l.z))))
        rings.append(ring)
    for k in range(n_arc):
        for i in range(n_ring):
            j = (i + 1) % n_ring
            bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
    bm.faces.new(rings[0][::-1])
    bm.faces.new(rings[-1])
    ec.finalize_bmesh("T3_BasaltBridgeArch", bm, mats["rock_vent"], col, grp, smooth=True, smooth_angle_deg=60.0, uv_scale=0.14)

    rng_b = random.Random(522)
    for ci, (cx, cz, ch, rad) in enumerate([
        (-19.5, -24.0, 26.0, 2.2), (-20.5, -33.0, 32.0, 2.5), (-15.5, -35.5, 22.0, 1.8),
        (19.0, -23.5, 28.0, 2.4),  (20.5, -32.5, 34.0, 2.6),  (15.0, -35.0, 24.0, 1.9),
        (-22.0, -52.0, 38.0, 2.8), (22.5, -53.0, 42.0, 3.0),
    ]):
        by = get_trench_height(cx, cz) - 2.0
        ec.add_cyl(f"BasaltCol_{ci}", rad * 1.15, rad * 0.92, ch, (cx, by + ch * 0.5, cz),
                   mats["rock_vent"], col, grp, rot_deg_g=(rng_b.uniform(-4, 4), rng_b.uniform(0, 360), rng_b.uniform(-4, 4)), segs=6, uv_scale=0.16)

    rx, rz = -5.5, -29.0
    ry = get_trench_height(rx, rz) + 1.55
    cap = ec.add_empty("Abisal_CapsuleWreck", (rx, ry, rz), col, grp, rot_deg_g=(12, 28, -16), size=0.6)
    ec.add_cyl("Cap_Hull", 1.95, 1.85, 3.2, (rx, ry, rz), mats["hull_wreck"], col, cap, rot_deg_g=(90, 28, -16), segs=18)
    ec.add_cyl("Cap_CapF", 1.65, 1.05, 0.95, (rx - 0.85, ry + 0.15, rz + 1.45), mats["safety_yellow"], col, cap, rot_deg_g=(90, 28, -16), segs=16)
    ec.add_cyl("Cap_Viewport", 0.82, 0.82, 0.25, (rx - 1.15, ry + 0.2, rz + 1.95), mats["glass_window"], col, cap, rot_deg_g=(90, 28, -16), segs=14)
    ec.add_strut("Cap_BrokenArm", (rx + 0.8, ry - 0.6, rz + 1.2), (rx + 2.6, ry - 1.1, rz + 2.5), 0.14, mats["safety_yellow"], col, cap, segs=8)
    ec.add_cyl("Cap_Strobe", 0.18, 0.18, 0.30, (rx, ry + 2.0, rz), mats["led_red"], col, cap, segs=10)
    lamp_pts.append([rx, ry + 2.4, rz])


def build_abyssal_floor_345m(mats, col, root, lamp_pts):
    y4 = -345.0
    z4 = -55.0
    grp = ec.add_empty("AbyssalFloor_345m_AluLimit", (0.0, y4, z4), col, root, size=0.8)
    p300_y = get_trench_height(7.5, -45.5)
    v2.add_depth_marker_pylon("DepthPylon_300m", (7.5, p300_y, -45.5), "300M", mats["sign_300m"], mats, col, grp, yaw_deg=18.0, beacon_key="led_red", height=6.0)
    v2.add_depth_marker_pylon("DepthPylon_340m", (8.5, get_trench_height(8.5, -53.5), -53.5), "340M", mats["sign_340m"], mats, col, grp, yaw_deg=26.0, beacon_key="led_red", height=6.4)
    lamp_pts.append([7.5, p300_y + 6.4, -45.5])
    lamp_pts.append([8.5, y4 + 6.8, -53.5])

    smoker_specs = [
        (-8.5, -53.0, 10.5), (4.8, -58.0, 12.6), (-11.2, -59.5, 9.2),
        (10.5, -58.8, 11.4), (-2.2, -60.5, 13.8), (2.4, -50.8, 8.2),
    ]
    for si, (sx, sz, sh) in enumerate(smoker_specs):
        vt = _build_smoker(f"BlackSmoker_{si}", (sx, sz), sh, mats, col, grp, seed=800 + si * 17)
        lamp_pts.append(vt)

    bx, bz = -2.2, -54.5
    by = get_trench_height(bx, bz) + 0.25
    ec.add_box("Abyss_Blackbox", (0.78, 0.48, 0.92), (bx, by, bz), mats["safety_orange"], col, grp)
    ec.add_cyl("Abyss_BBPinger", 0.12, 0.12, 0.24, (bx, by + 0.36, bz), mats["led_red"], col, grp, segs=10)
    ec.add_empty("Spawn_AbyssBlackbox", (bx, by + 0.2, bz), col, grp)

    cx, cz = 3.2, -54.2
    cy = get_trench_height(cx, cz) + 0.18
    ec.add_box("Abyss_CoreFrame", (1.6, 0.32, 1.6), (cx, cy, cz), mats["safety_yellow"], col, grp)
    ec.add_cyl("Abyss_CoreTube", 0.22, 0.22, 1.5, (cx, cy + 0.85, cz), mats["steel_stainless"], col, grp, segs=12)
    ec.add_cyl("Abyss_CoreLED", 0.12, 0.12, 0.20, (cx, cy + 1.72, cz), mats["led_green"], col, grp, segs=10)
    ec.add_empty("Spawn_AbyssCoreSample", (cx, cy + 0.6, cz), col, grp)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--samples", type=int, default=28)
    ap.add_argument("--no-render", action="store_true")
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    args = ap.parse_args(argv)

    scene = ec.reset_scene()
    ec.configure_cycles(scene, samples=args.samples, exposure=0.22)

    env_col = ec.make_col("Env_AbisalCukur")
    prev_col = ec.make_col("PreviewOnly")
    root = ec.add_empty("Env_AbisalCukur_Root", (0, 0, 0), env_col, size=1.0)

    mats = ec.build_env_materials()
    mats["dock_pad_abisal"] = v2.make_dock_pad_material("Env_DockPadAbisal", label="DOCK", accent=(0.14, 0.88, 0.42))
    mats["sign_100m"] = v2.make_sign_material("Env_Sign100M_Ab", ["100M", "ACRYLIC", "LIMIT"], accent=(0.96, 0.68, 0.08))
    mats["sign_200m"] = v2.make_sign_material("Env_Sign200M_Ab", ["200M", "TRENCH", "BRIDGE"], accent=(0.96, 0.56, 0.08))
    mats["sign_300m"] = v2.make_sign_material("Env_Sign300M_Ab", ["300M", "ALU HULL", "LIMIT!"], accent=(0.96, 0.16, 0.14))
    mats["sign_340m"] = v2.make_sign_material("Env_Sign340M_Ab", ["340M", "ABYSSAL", "FLOOR"], accent=(0.96, 0.14, 0.14))

    build_trench_terrain(mats, env_col, root)
    lamp_pts = [[0.0, -16.8, 31.4], [0.0, 0.8, 42.0]]
    dock_info = build_shelf1_dock(mats, env_col, root)
    build_threshold2_105m(mats, env_col, root, lamp_pts)
    build_threshold3_215m(mats, env_col, root, lamp_pts)
    build_abyssal_floor_345m(mats, env_col, root, lamp_pts)

    spawn_g = (0.0, -15.5, 38.0)
    tether_g = (0.0, -13.0, 42.0)
    ec.add_empty("Spawn_ROV", spawn_g, env_col, root, size=0.5)
    ec.add_empty("TetherAnchor", tether_g, env_col, root, size=0.4)

    os.makedirs(ec.ENV_OUT_DIR, exist_ok=True)
    out_glb = os.path.join(ec.ENV_OUT_DIR, "env_abisal_cukur.glb")
    out_blend = os.path.join(ec.ENV_OUT_DIR, "env_abisal_cukur.blend")
    n_objs, n_tris = ec.count_stats(env_col)
    glb_bytes = ec.export_env_glb(env_col, out_glb)
    print(f"[STATS] env_abisal_cukur: {n_objs} mesh objects, {n_tris:,} tris, {glb_bytes / (1024 * 1024):.2f} MB")

    ec.save_manifest_entry("abisal_cukur", {
        "display_name": "Abisal Çukur (Mariana Tarzı 350 m Derinlik)",
        "glb": "env_abisal_cukur.glb",
        "blend": "env_abisal_cukur.blend",
        "root": "Env_AbisalCukur_Root",
        "mesh_objects": n_objs,
        "triangles": n_tris,
        "glb_bytes": glb_bytes,
        "water_profile": "ABYSSAL_TRENCH",
        "water_density_kg_m3": 1028.0,
        "water_surface_y": 0.0,
        "bounds_m": {"x": [-70.0, 70.0], "y": [-345.0, 5.0], "z": [-70.0, 70.0]},
        "world_border_bounds": {"x": [-64.0, 64.0], "y": [-345.0, 0.0], "z": [-64.0, 64.0]},
        "spawn_rov": list(spawn_g),
        "spawn_yaw_deg": 0.0,
        "tether_anchor": list(tether_g),
        "dock_zone": dock_info,
        "lamp_positions": lamp_pts,
        "interactable_spawns": {
            "blackbox_340m": [-2.2, -344.55, -54.5],
            "core_sample_340m": [3.2, -344.2, -54.2],
            "sensor_cage_105m": [-5.5, -103.5, 1.5],
        },
        "dark_interiors": [
            {"name": "AbyssalTrench_DeepZone", "min": [-28.0, -346.0, -68.0], "max": [28.0, -180.0, -16.0]},
        ],
        "waypoints": [
            [0.0, -15.5, 38.0],
            [0.0, -58.0, 19.0],
            [0.0, -101.0, 2.0],
            [0.0, -162.0, -14.0],
            [0.0, -210.0, -29.0],
            [0.0, -280.0, -43.0],
            [0.0, -338.0, -55.0],
        ],
        "inspection_targets": {
            "InspectTarget_Vent_105m": {"type": "vent", "pos": [0.5, -99.4, 0.5], "normal": [0, 1, 0]},
            "InspectTarget_CapsuleWreck": {"type": "wreck", "pos": [-5.5, -213.5, -29.0], "normal": [1, 0, 1]},
            "InspectTarget_Blackbox_340m": {"type": "salvage", "pos": [-2.2, -344.55, -54.5], "normal": [0, 1, 0]},
            "InspectTarget_CoreSample_338m": {"type": "salvage", "pos": [3.2, -344.2, -54.2], "normal": [0, 1, 0]},
        },
    })

    # Dramatic but clearly legible deep-trench Cycles preview lighting
    ec.setup_world_gradient(scene, (0.015, 0.038, 0.072), (0.03, 0.09, 0.16), (0.10, 0.28, 0.42), strength=0.85)
    ec.add_sun("PreviewSun", (24, 92, 42), 3.2, (0.68, 0.88, 1.0), prev_col, angle_deg=8.0)
    ec.add_point_light("L_S1", (0.0, -8.0, 34.0), 12000.0, (0.65, 0.90, 1.0), prev_col, radius=3.5)
    ec.add_point_light("L_T2", (2.0, -90.0, 6.0), 28000.0, (0.58, 0.88, 1.0), prev_col, radius=5.0)
    ec.add_point_light("L_T2_Vent", (0.5, -98.5, 0.5), 3200.0, (1.0, 0.30, 0.06), prev_col, radius=1.0)
    ec.add_point_light("L_T3", (4.0, -196.0, -22.0), 48000.0, (0.54, 0.86, 1.0), prev_col, radius=6.0)
    ec.add_point_light("L_T3_Cap", (-4.5, -208.0, -25.0), 9500.0, (1.0, 0.48, 0.28), prev_col, radius=3.0)
    ec.add_point_light("L_Floor", (0.0, -322.0, -50.0), 65000.0, (0.48, 0.80, 1.0), prev_col, radius=7.0)
    for si, lp in enumerate(lamp_pts):
        if lp[1] < -300.0:
            ec.add_point_light(f"L_Smoker_{si}", lp, 4200.0, (1.0, 0.26, 0.06), prev_col, radius=1.2)

    ec.append_rov_scale_ref("golyat8_utras", "GOLYAT8_Root", (0.0, -102.0, 5.2), (0, 0, 0), prev_col, headlights_energy=650.0, tag="T2")
    ec.append_rov_scale_ref("golyat8_utras", "GOLYAT8_Root", (0.5, -342.5, -53.2), (0, 0, 0), prev_col, headlights_energy=800.0, tag="Abyss")

    bpy.ops.wm.save_as_mainfile(filepath=out_blend)
    print(f"[SAVE] {out_blend}")

    if not args.no_render:
        views = [
            {"name": "env_abisal_cutaway.png", "pos": (10.0, 6.0, 48.0), "tgt": (0.0, -185.0, -24.0), "lens": 17.0, "rx": 1440, "ry": 810, "exposure": 0.45},
            {"name": "env_abisal_105m.png", "pos": (11.5, -96.5, 11.2), "tgt": (-1.0, -103.0, 1.5), "lens": 22.0, "rx": 1280, "ry": 720, "exposure": 0.35},
            {"name": "env_abisal_215m.png", "pos": (13.5, -203.0, -21.2), "tgt": (-1.5, -211.0, -30.0), "lens": 20.0, "rx": 1280, "ry": 720, "exposure": 0.35},
            {"name": "env_abisal_340m.png", "pos": (14.0, -332.5, -48.2), "tgt": (-1.0, -340.5, -56.5), "lens": 20.0, "rx": 1280, "ry": 720, "exposure": 0.35},
        ]
        ec.render_views(scene, prev_col, RENDERS_DIR, views)
    print("[DONE] env_abisal_cukur complete!")


if __name__ == "__main__":
    main()
