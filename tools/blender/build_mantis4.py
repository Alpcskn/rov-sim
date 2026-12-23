#!/usr/bin/env python3
"""
MANTIS-4 Mikro Kesif Kuresi (micro_observer, ~290 x 260 x 220 mm, 4x custom CNC M100).
Compact spherical inspection drone:
  - Two-piece oblate-spherical pressure hull (r=98 mm): tactical mantis-green upper syntactic foam shell
    + matte-carbon lower pressure hemisphere, joined by a 16-bolt CNC equatorial clamping flange + Viton O-ring
  - Full-360° beveled CNC carbon-fiber equatorial exo-bumper ring (6x radial aluminum standoffs, stadium slots)
  - Large front wide-angle optical acrylic viewing dome (r=54 mm) + 10-bolt gunmetal bezel + CameraGimbal
  - 2x compact flanking micro-LED spotlights (scale=0.68) with articulated CNC arms & cables
  - 4x custom CNC M100 micro-thrusters (Ø56 mm, twisted 3-blade CW/CCW red props):
      M1/M2 aft surge/yaw + M3/M4 mid vertical heave/roll — mounted flush to the equatorial bumper ring!
  - Rear compact tether gland + 4x WetLink motor penetrators + curved cables + red PRV vent
  - Twin integrated ventral micro-skid landing feet + lead keel trim weights
"""

import math
import os
import sys
import bpy

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import rov_common as rc


def build_mantis4(out_dir, samples=48, do_render=True):
    rc.clear_caches()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    mats = rc.create_materials()

    rov_col = rc.make_col("MANTIS4_M100")
    root = rc.add_empty("MANTIS4_Root", (0, 0, 0), (0, 0, 0), 0.04, rov_col, display_type='PLAIN_AXES')

    r_sph = 0.096
    ry_sph = 0.090    # slightly oblate for sleek silhouette
    y_floor = -0.106

    # 1) Two-Piece Oblate-Spherical Pressure Shell + Bolted Equatorial Flange + Viton O-Ring
    grp_h = rc.make_col("Sphere_Hull", rov_col)
    n_lat = 20
    prof_top = [(r_sph * math.cos(a), ry_sph * math.sin(a)) for a in [math.radians(4.0 + 86.0 * i / n_lat) for i in range(n_lat + 1)]]
    prof_top.insert(0, (0.0, ry_sph * math.sin(math.radians(4.0))))
    shell_top = rc.create_lathe("Shell_UpperGreen", prof_top, (0, 0, 0), (0, 1, 0), 64, mats["foam_mantis"], grp_h, parent=root, closed_profile=False, angle_deg=50)

    prof_bot = [(0.0, -ry_sph * math.sin(math.radians(4.0)))]
    prof_bot.extend([(r_sph * math.cos(a), -ry_sph * math.sin(a)) for a in [math.radians(4.0 + 86.0 * i / n_lat) for i in range(n_lat + 1)]])
    shell_bot = rc.create_lathe("Shell_LowerCarbon", prof_bot, (0, 0, 0), (0, 1, 0), 64, mats["alu_dark"], grp_h, parent=root, closed_profile=False, angle_deg=50)

    # Heavy CNC Equatorial Clamping Flange + Viton O-ring groove + stainless bolts
    eq_flange = rc.create_lathe("Equator_Flange", [
        (r_sph - 0.008, -0.011), (r_sph + 0.004, -0.011), (r_sph + 0.006, -0.008),
        (r_sph + 0.006, -0.002), (r_sph + 0.0035, -0.002), (r_sph + 0.0035, 0.002),
        (r_sph + 0.006, 0.002), (r_sph + 0.006, 0.008), (r_sph + 0.004, 0.011),
        (r_sph - 0.008, 0.011),
    ], (0, 0, 0), (0, 1, 0), 64, mats["alu_titanium"], grp_h, parent=root)
    eq_oring = rc.create_lathe("Equator_ORing", [
        (r_sph + 0.0048 + 0.0022 * math.cos(2 * math.pi * k / 12), 0.0022 * math.sin(2 * math.pi * k / 12)) for k in range(12)
    ], (0, 0, 0), (0, 1, 0), 64, mats["oring"], grp_h, parent=root, angle_deg=60)

    # Bore clean hollow optical viewport chamber out of both shells, flange & O-ring (hidden behind Front_Bezel)
    for idx, target in enumerate([shell_top, shell_bot, eq_flange, eq_oring]):
        cutter = rc.create_cyl(f"DomeCut_{idx}", 0.0455, 0.082, (0.0, 0.004, -0.095), (0, 0, 1), mats["alu_dark"], grp_h, segs=48, bevel=0.0)
        rc.apply_bool_diff(target, cutter)

    for bi in range(16):
        a = 2 * math.pi * bi / 16
        # Skip front dome aperture (-Z -> a ≈ -pi/2) and rear junction plate (+Z -> a ≈ +pi/2)
        if abs(math.sin(a) + 1.0) < 0.24 or abs(math.sin(a) - 1.0) < 0.08:
            continue
        rc.add_bolt(f"Bolt_Eq_{bi}", ((r_sph + 0.005) * math.cos(a), 0.011, (r_sph + 0.005) * math.sin(a)),
                    (0, 1, 0), 0.0024, mats["steel"], grp_h, parent=root)

    # Slim crimson anodized tactical crown ring & recessed top folding lifting D-ring/handle
    rc.create_lathe("Crown_AccentRing", [
        (0.056, ry_sph * 0.805), (0.060, ry_sph * 0.805), (0.058, ry_sph * 0.835), (0.054, ry_sph * 0.835),
    ], (0, 0, 0), (0, 1, 0), 56, mats["alu_red"], grp_h, parent=root)
    rc.create_cyl("TopCap_Pad", 0.026, 0.007, (0, ry_sph + 0.001, 0), (0, 1, 0), mats["alu_dark"], grp_h, 32, parent=root)
    for zs in (-1, 1):
        rc.create_cyl(f"TopHandlePost_{zs}", 0.0038, 0.018, (0, ry_sph + 0.012, zs * 0.016), (0, 1, 0), mats["alu_silver"], grp_h, 16, parent=root)
    rc.create_cyl("TopHandleBar", 0.0046, 0.042, (0, ry_sph + 0.021, 0), (0, 0, 1), mats["rubber"], grp_h, 18, parent=root)

    # 2) Open-Front C-Shaped CNC Carbon-Fiber Equatorial Exo-Bumper Ring + 6 Radial Aluminum Standoffs
    grp_r = rc.make_col("ExoBumper_Ring", rov_col)
    r_bi, r_bo = 0.112, 0.130
    r_mid = 0.5 * (r_bi + r_bo)
    gap_half = 31.5  # deg from -Z; dome clears at ~25.5 deg, LED_Arm sits safely at 38.2 deg
    n_arc = 56
    th_start = math.radians(-90.0 + gap_half)
    th_end = math.radians(270.0 - gap_half)
    ring_raw = [(r_bo * math.cos(th_start + (th_end - th_start) * i / n_arc),
                 r_bo * math.sin(th_start + (th_end - th_start) * i / n_arc)) for i in range(n_arc + 1)]
    ring_raw.extend([(r_bi * math.cos(th_end - (th_end - th_start) * i / n_arc),
                      r_bi * math.sin(th_end - (th_end - th_start) * i / n_arc)) for i in range(n_arc + 1)])
    radii = [0.0] * len(ring_raw)
    for ci in (0, n_arc, n_arc + 1, len(ring_raw) - 1):
        radii[ci] = 0.0026
    ring_out = rc.round_poly_2d(ring_raw, radii, 3)

    # 4 symmetric lightening slots strictly clear of standoffs, LEDs, thrusters & rear tether clamp
    ring_holes = []
    for side in (-1.0, 1.0):
        for sdeg, slen, sw in [(112.0, 0.024, 0.0062), (158.0, 0.026, 0.0062)]:
            ad = side * sdeg
            ar = math.radians(ad)
            ring_holes.append(rc.stadium_2d(r_mid * math.sin(ar), -r_mid * math.cos(ar), slen, sw, ad, 8))
    rc.create_2d_plate("ExoRing_Carbon", ring_out, ring_holes, 0.009, 0.0018, 'XZ', 0.0, mats["carbon"], grp_r, parent=root)

    # Molded rubber bumper end-caps on the two open front C-ring tips
    for side, tag in [(-1.0, "L"), (1.0, "R")]:
        ad = side * gap_half
        ar = math.radians(ad)
        rc.create_box(f"RingTipCap_{tag}", (0.0225, 0.014, 0.0085),
                      (r_mid * math.sin(ar), 0.0, -r_mid * math.cos(ar)),
                      mats["rubber"], grp_r, rot_deg_g=(0, 90.0 - ad, 0), bevel=0.0026, segs=3, parent=root)

    # 4 rubber edge bumper guards on outer ring (clear of LED arms, NavLEDs, thruster struts & tether clamp)
    for bi, deg in enumerate([-47, 47, 152, -152]):
        a = math.radians(deg)
        rc.create_box(f"RingBumper_{bi}", (0.010, 0.016, 0.026), (r_bo * math.sin(a), 0.0, -r_bo * math.cos(a)),
                      mats["rubber"], grp_r, rot_deg_g=(0, 90.0 - deg, 0), bevel=0.003, parent=root)
        rc.create_box(f"RingBumperAcc_{bi}", (0.011, 0.005, 0.014), ((r_bo + 0.0005) * math.sin(a), 0.0, -(r_bo + 0.0005) * math.cos(a)),
                      mats["alu_red"], grp_r, rot_deg_g=(0, 90.0 - deg, 0), bevel=0.001, parent=root)

    # 6 radial silver aluminum standoffs tying ExoRing to Equator_Flange (avoiding slots & hardware)
    for si, deg in enumerate([-48, 48, -98, 98, -142, 142]):
        a = math.radians(deg)
        dx, dz = math.sin(a), -math.cos(a)
        rm = 0.5 * ((r_sph + 0.004) + r_bi)
        rc.create_cyl(f"RingStandoff_{si}", 0.0042, r_bi - r_sph, (dx * rm, 0.0, dz * rm), (dx, 0, dz), mats["alu_silver"], grp_r, 16, parent=root)
        rc.add_bolt(f"Bolt_RS_{si}", (dx * (r_bi + 0.0045), 0.0045, dz * (r_bi + 0.0045)), (0, 1, 0), 0.0024, mats["steel"], grp_r, parent=root)

    # Nav LEDs (port red, stbd green) embedded tangentially with recessed CNC bezels on upper exo-ring shoulders
    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        deg = side * 68.0
        a = math.radians(deg)
        nx, nz = r_mid * math.sin(a), -r_mid * math.cos(a)
        yaw = 90.0 - deg
        rc.create_box(f"NavBezel_{tag}", (0.009, 0.0036, 0.030), (nx, 0.0056, nz),
                      mats["alu_dark"], grp_r, rot_deg_g=(0, yaw, 0), bevel=0.0012, parent=root)
        rc.create_box(f"NavLED_{tag}", (0.0048, 0.0030, 0.022), (nx, 0.0074, nz),
                      mats["led_green"] if side > 0 else mats["led_red"], grp_r, rot_deg_g=(0, yaw, 0), bevel=0.0008, parent=root)

    # 3) Front Large Optical Acrylic Viewing Dome + Bolted Bezel + CameraGimbal + 2x Micro LEDs
    grp_o = rc.make_col("Optics_And_Lights", rov_col)
    z_deq = -0.074
    r_do, r_di = 0.052, 0.048
    rc.create_lathe("Front_Bezel", [
        (0.046, z_deq - 0.009), (0.058, z_deq - 0.009), (0.060, z_deq - 0.003),
        (0.058, z_deq + 0.016), (0.042, z_deq + 0.016), (0.042, z_deq - 0.004), (0.046, z_deq - 0.004),
    ], (0, 0.004, 0), (0, 0, 1), 56, mats["alu_dark"], grp_o, parent=root)
    rc.create_lathe("Front_BezelSilver", [
        (0.048, z_deq - 0.012), (0.056, z_deq - 0.012), (0.056, z_deq - 0.008), (0.048, z_deq - 0.008),
    ], (0, 0.004, 0), (0, 0, 1), 56, mats["alu_silver"], grp_o, parent=root)
    for i in range(10):
        a = 2 * math.pi * i / 10
        rc.add_bolt(f"Bolt_FB_{i}", (0.0535 * math.cos(a), 0.004 + 0.0535 * math.sin(a), z_deq - 0.012), (0, 0, -1), 0.0022, mats["steel"], grp_o, parent=root)
    pd = [(r_do * math.cos(math.pi * 0.5 * i / 18), z_deq - 0.008 - r_do * math.sin(math.pi * 0.5 * i / 18)) for i in range(19)] + \
         [(r_di * math.cos(math.pi * 0.5 * i / 18), z_deq - 0.008 - r_di * math.sin(math.pi * 0.5 * i / 18)) for i in range(18, -1, -1)]
    rc.create_lathe("Front_Dome", pd, (0, 0.004, 0), (0, 0, 1), 56, mats["acrylic"], grp_o, parent=root, angle_deg=60)
    # Recessed dark optical-bay bulkhead closing the rear of Front_Bezel + gimbal mounting rails
    rc.create_cyl("OptBay_Backplate", 0.0465, 0.006, (0.0, 0.004, -0.058), (0, 0, 1), mats["alu_dark"], grp_o, 48, parent=root)
    rc.create_lathe("OptBay_LinerRing", [(0.039, -0.064), (0.043, -0.064), (0.043, -0.060), (0.039, -0.060)],
                    (0, 0.004, 0), (0, 0, 1), 44, mats["alu_titanium"], grp_o, parent=root)
    rc.build_camera_gimbal("CameraGimbal", (0, 0.004, z_deq - 0.010), mats, grp_o, root, tilt_deg=-4.0, scale=0.92)
    for side in (-1.0, 1.0):
        rc.create_box(f"OptBay_Rail_{side:+.0f}", (0.0045, 0.014, 0.018), (side * 0.0215, 0.004, -0.068),
                      mats["alu_silver"], grp_o, bevel=0.0008, parent=root)

    for side, tag in [(-1.0, "L"), (1.0, "R")]:
        lx, ly, lz = side * 0.074, 0.036, -0.098
        rc.create_box(f"LED_Arm_{tag}", (0.008, 0.034, 0.010), (lx, 0.018, lz + 0.004), mats["alu_silver"], grp_o, bevel=0.0018, parent=root)
        rc.build_lumen_pod(f"MicroLED_{tag}", (lx, ly, lz), (-5.0, -side * 8.0, 0.0), mats, grp_o, root, scale=0.68)
        rc.create_cyl(f"LED_Grom_{tag}", 0.0042, 0.005, (side * 0.0640, 0.0333, -0.0622), (side * 0.66, 0.41, -0.63), mats["alu_silver"], grp_o, 16, parent=root)
        rc.create_cable(f"LED_C_{tag}", [(lx, ly, lz + 0.012), (lx * 0.94, ly - 0.003, lz + 0.026), (side * 0.062, 0.032, -0.060)], 0.0020, mats["rubber"], grp_o, parent=root)

    # 4) 4x Custom CNC M100 Micro-Thrusters (Ø56 mm, scale=0.92 — bolted flush to ExoRing!)
    grp_t = rc.make_col("M100_Thrusters_4x", rov_col)
    m100 = rc.build_m100_cache(mats, scale=0.92)
    pad_y = m100["pad_y"]

    # M1/M2 Aft Surge/Yaw (pushing -Z fwd, flat pad facing INWARD toward ExoRing!)
    for tag, side, sdir in [("M1_SR", 1.0, 1), ("M2_SL", -1.0, -1)]:
        tx, ty, tz = side * 0.146, 0.0, 0.088
        em = rc.add_empty_basis(f"Mount_{tag}", (tx, ty, tz), (0, side, 0), (-side, 0, 0), (0, 0, 1), 0.024, grp_t, parent=root)
        rc.create_box(f"Strut_{tag}", (0.042, 0.010, 0.020), (side * 0.104, 0.0, 0.086), mats["alu_silver"], grp_t, bevel=0.002, parent=root)
        rc.create_box(f"Pad_{tag}", (0.006, 0.020, 0.026), (side * (0.146 - pad_y - 0.002), 0.0, tz), mats["alu_dark"], grp_t, bevel=0.0012, parent=root)
        rc.spawn_thruster(tag, em, sdir, m100, grp_t)

    # M3/M4 Mid Vertical Heave/Roll (pushing +Y up, flat pad facing INWARD toward ExoRing!)
    for tag, side, sdir in [("M3_VR", 1.0, 1), ("M4_VL", -1.0, -1)]:
        tx, ty, tz = side * 0.162, 0.012, -0.008
        # -Z_local -> +Y_godot => z_local = (0, -1, 0); y_local = (-side, 0, 0); x_local = y × z = (0, 0, side)
        em = rc.add_empty_basis(f"Mount_{tag}", (tx, ty, tz), (0, 0, side), (-side, 0, 0), (0, -1, 0), 0.024, grp_t, parent=root)
        rc.create_box(f"Strut_{tag}", (0.022, 0.012, 0.020), (side * 0.128, 0.004, tz), mats["alu_silver"], grp_t, bevel=0.002, parent=root)
        rc.create_box(f"Pad_{tag}", (0.006, 0.026, 0.020), (side * (0.162 - pad_y - 0.002), ty, tz), mats["alu_dark"], grp_t, bevel=0.0012, parent=root)
        rc.spawn_thruster(tag, em, sdir, m100, grp_t)

    # 5) Rear Tether Gland, Exo-Ring Strain-Relief Clamp, 4x Motor Penetrators, Cables & PRV
    grp_c = rc.make_col("Rear_And_Cabling", rov_col)
    rc.create_cyl("Rear_Plate", 0.032, 0.012, (0, 0.0, 0.092), (0, 0, 1), mats["alu_dark"], grp_c, 36, parent=root)
    rc.create_cyl("Teth_BulkPen", 0.0082, 0.007, (0, 0.0, 0.100), (0, 0, 1), mats["alu_silver"], grp_c, 6, parent=root)
    rc.create_cyl("Teth_InnerPigtail", 0.0048, 0.018, (0, 0.0, 0.109), (0, 0, 1), mats["rubber"], grp_c, 18, parent=root)
    # CNC strain-relief clamp bolted cleanly onto the rear of ExoRing_Carbon (z ∈ [0.112, 0.130])
    rc.create_box("Teth_Clamp", (0.030, 0.016, 0.022), (0, 0.0, 0.121), mats["alu_dark"], grp_c, bevel=0.0024, parent=root)
    for sx in (-0.010, 0.010):
        rc.add_bolt(f"Bolt_TC_{sx:+.3f}", (sx, 0.008, 0.121), (0, 1, 0), 0.0022, mats["steel"], grp_c, parent=root)
    rc.create_cyl("Teth_Collar", 0.0088, 0.007, (0, 0.0, 0.133), (0, 0, 1), mats["alu_silver"], grp_c, 20, parent=root)
    rc.create_lathe("Teth_Boot", [(0, 0), (0.0078, 0), (0.0060, 0.014), (0.0042, 0.028), (0, 0.028)], (0, 0.0, 0.136), (0, 0, 1), 18, mats["rubber"], grp_c, parent=root, closed_profile=False)
    rc.create_cyl("Rear_PRV", 0.0056, 0.008, (0, 0.019, 0.100), (0, 0, 1), mats["alu_red"], grp_c, 16, parent=root)
    for side, stag in [(-1.0, "L"), (1.0, "R")]:
        rc.add_penetrator(f"Pen_S_{stag}", (side * 0.018, 0.006, 0.096), (0, 0, 1), mats, grp_c, root, scale=0.72, silver=True)
        rc.add_penetrator(f"Pen_V_{stag}", (side * 0.016, -0.012, 0.096), (0, 0, 1), mats, grp_c, root, scale=0.72, silver=False)
        rc.create_cable(f"C_S_{stag}", [(side * 0.018, 0.006, 0.114), (side * 0.068, 0.009, 0.112), (side * 0.116, 0.002, 0.088)], 0.0022, mats["rubber"], grp_c, parent=root)
        rc.create_cable(f"C_V_{stag}", [(side * 0.016, -0.012, 0.114), (side * 0.088, -0.012, 0.098), (side * 0.122, -0.006, -0.004)], 0.0022, mats["rubber"], grp_c, parent=root)

    # 6) Twin Ventral Micro-Skid Landing Feet + Keel Lead Trim Weights
    for side, stag in [(-1.0, "L"), (1.0, "R")]:
        sx = side * 0.052
        rc.create_box(f"MicroSkid_{stag}", (0.012, 0.007, 0.128), (sx, y_floor + 0.0035, 0.0), mats["alu_dark"], grp_c, bevel=0.0024, parent=root)
        rc.create_box(f"KeelW_{stag}", (0.010, 0.008, 0.044), (sx, y_floor + 0.010, 0.008), mats["lead"], grp_c, bevel=0.0018, parent=root)
        for zs in (-0.038, 0.038):
            rc.create_box(f"SkidStrut_{stag}_{zs:.3f}", (0.008, 0.032, 0.010), (sx * 0.90, -0.086, zs), mats["alu_silver"], grp_c, rot_deg_g=(0, 0, side * 16), bevel=0.0015, parent=root)

    import rov_mounts as rm
    rm.add_rov_hardpoints("mantis4_m100", mats, rov_col, root)

    bpy.context.view_layer.update()
    no, nt = rc.count_stats(rov_col)
    print(f"[STATS] mantis4_m100: {no} mesh objects, {nt:,} eval tris")
    os.makedirs(out_dir, exist_ok=True)
    rc.export_glb(rov_col, os.path.join(out_dir, "mantis4_m100.glb"))

    studio = rc.build_studio(y_floor - 0.001, scale=0.80)
    rc.configure_cycles(scene, samples=samples)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out_dir, "mantis4_m100.blend"))

    if do_render:
        views = [
            ("mantis4_hero_front.png", (0.48, 0.20, -0.56), (0, 0.0, 0.0), 50.0, 1440, 900),
            ("mantis4_hero_rear.png", (-0.48, 0.22, 0.56), (0, 0.0, 0.01), 50.0, 1440, 900),
            ("mantis4_side.png", (0.76, 0.02, 0.0), (0, 0.0, 0.0), 66.0, 1440, 860),
            ("mantis4_top_34.png", (-0.30, 0.62, -0.40), (0, 0.0, 0.0), 48.0, 1440, 900),
        ]
        rc.render_views(scene, studio, os.path.join(out_dir, "renders_mantis4"), views)


if __name__ == "__main__":
    build_mantis4(os.path.join(SCRIPT_DIR, "out"), samples=48)
