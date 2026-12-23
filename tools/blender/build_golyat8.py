#!/usr/bin/env python3
"""
GOLYAT-8 Cift Govde Is Sinifi ROV (goliath_catamaran, 716 x 616 x 366 mm, 8x Degz UTRAS).
Twin-pontoon offshore work-class catamaran with:
  - 8x real Degz UTRAS thrusters (135x127x144 mm, 11 kgf, red anodized arm, matte red prop,
    PA-11 charcoal nylon shroud & cones — straight from UTRAS_site_versiyon.step, ZERO double nozzles!)
  - 4x vertical UTRAS in open sculpted pontoon cutouts + 4x 45-deg vectored corner UTRAS
  - Bold industrial crimson-red syntactic foam pontoons (6 modular sculpted blocks)
  - 300 m deep-sea finned 5.5" hard-anodized aluminum main electronics canister + front optical dome
  - Twin parallel 3.5" lower 6S 40Ah acrylic battery canisters
  - Heavy overhead LARS crane lifting bale & stainless shackle padeye
  - 12-port rear junction bulkhead + twin 3000-lm flood Lumen LEDs + yellow/black offshore hazard bumpers
"""

import math
import os
import sys
import bpy

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import rov_common as rc


def _make_end_pontoon_rings(side, is_front, xv=0.208, zv=0.130):
    zs = -1.0 if is_front else 1.0
    r_arc = 0.0785
    y0 = 0.102
    tiers = [
        (y0 + 0.000, 0.120, 0.298, 0.342, 0.242, 0.000),
        (y0 + 0.008, 0.118, 0.305, 0.354, 0.250, -0.001),
        (y0 + 0.032, 0.118, 0.306, 0.352, 0.250, -0.001),
        (y0 + 0.062, 0.122, 0.280, 0.330, 0.226, 0.003),
        (y0 + 0.078, 0.128, 0.256, 0.310, 0.206, 0.008),
        (y0 + 0.086, 0.138, 0.242, 0.296, 0.194, 0.012),
    ]
    n_arc = 14
    rings = []
    for (y, x_in, x_out, z_far, x_nose, r_off) in tiers:
        ra = r_arc + r_off
        x_a0 = min(x_out, xv + ra * 0.62)
        x_a1 = max(x_in, xv - ra * 0.90)
        a0 = math.acos(max(-0.98, min(0.98, (x_a0 - xv) / ra)))
        a1 = math.acos(max(-0.98, min(0.98, (x_a1 - xv) / ra)))
        pts = [(xv + ra * math.cos(a0 + (a1 - a0) * i / n_arc),
                zv + ra * math.sin(a0 + (a1 - a0) * i / n_arc)) for i in range(n_arc + 1)]
        zos, zis = pts[0][1], pts[-1][1]
        si, so = max(0.038, z_far - zis), max(0.038, z_far - zos)
        rc_c = min(0.018, (x_nose - x_in) * 0.28, si * 0.18)
        pts.extend([
            (x_in, zis + si * 0.18), (x_in, z_far - rc_c * 1.4),
            (x_in + rc_c * 0.35, z_far - rc_c * 0.45), (x_in + rc_c * 1.15, z_far),
            (x_nose - rc_c * 1.05, z_far), (x_nose, z_far - rc_c * 0.50),
            (x_nose + (x_out - x_nose) * 0.35, z_far - so * 0.22),
            (x_out - (x_out - x_nose) * 0.16, zos + so * 0.48),
            (x_out, zos + so * 0.14),
        ])
        slope = (0.013 if is_front else 0.008) * ((y - y0) / 0.086)
        r3 = [(side * px, y - slope * ((pz - 0.20) / 0.16), zs * pz) for (px, pz) in pts]
        if side * zs < 0:
            r3.reverse()
        rings.append(r3)
    return rings


def _make_mid_pontoon_rings(side, xv=0.208, zv=0.130):
    r_arc = 0.079
    y0 = 0.102
    tiers = [
        (y0 + 0.000, 0.120, 0.294, 0.000),
        (y0 + 0.008, 0.118, 0.302, -0.001),
        (y0 + 0.034, 0.118, 0.303, -0.001),
        (y0 + 0.066, 0.124, 0.276, 0.004),
        (y0 + 0.084, 0.134, 0.252, 0.009),
    ]
    n_arc = 12
    rings = []
    for (y, x_in, x_out, r_off) in tiers:
        ra = r_arc + r_off
        x_a0 = min(x_out - 0.006, xv + ra * 0.56)
        x_a1 = max(x_in + 0.006, xv - ra * 0.86)
        a0 = math.acos(max(-0.98, min(0.98, (x_a0 - xv) / ra)))
        a1 = math.acos(max(-0.98, min(0.98, (x_a1 - xv) / ra)))
        pts = [(xv + ra * math.cos(a0 + (a1 - a0) * i / n_arc),
                zv - ra * math.sin(a0 + (a1 - a0) * i / n_arc)) for i in range(n_arc + 1)]
        pts.append((x_in, 0.0))
        pts.extend([(xv + ra * math.cos(a0 + (a1 - a0) * i / n_arc),
                     -zv + ra * math.sin(a0 + (a1 - a0) * i / n_arc)) for i in range(n_arc, -1, -1)])
        pts.append((x_out, 0.0))
        r3 = [(side * px, y, pz) for (px, pz) in pts]
        if side < 0:
            r3.reverse()
        rings.append(r3)
    return rings


def build_golyat8(out_dir, utras_dir, samples=48, do_render=True):
    rc.clear_caches()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    mats = rc.create_materials()

    rov_col = rc.make_col("GOLYAT8_UTRAS")
    root = rc.add_empty("GOLYAT8_Root", (0, 0, 0), (0, 0, 0), 0.08, rov_col, display_type='PLAIN_AXES')

    sx_p = 0.296      # SidePlate centerline (t=0.012 -> inner 0.290, outer 0.302 -> 604 mm)
    t_p = 0.012
    y_bot = -0.178
    y_skid_top = -0.132
    y_ub_bot = 0.070
    y_ub_top = 0.104
    z_f, z_r = -0.358, 0.358
    z_waist = 0.198
    xv, zv, yv = 0.208, 0.130, 0.128
    cy_main = 0.026
    cy_batt = -0.102
    xb_batt = 0.056

    # 1) Heavy Twin-Arch Catamaran CNC Carbon Side Frames
    grp_f = rc.make_col("Catamaran_Frame", rov_col)
    outer_raw = [
        (z_f + 0.024, y_bot), (z_r - 0.024, y_bot),
        (z_r, y_bot + 0.020), (z_r - 0.004, y_skid_top),
        (z_waist + 0.022, y_skid_top), (z_waist, y_skid_top + 0.024),
        (z_waist, y_ub_bot - 0.022), (z_waist + 0.022, y_ub_bot),
        (z_r - 0.006, y_ub_bot), (z_r + 0.002, y_ub_top - 0.006),
        (z_r - 0.014, y_ub_top),
        (zv + 0.050, y_ub_top), (zv + 0.032, y_ub_top + 0.044),
        (zv - 0.032, y_ub_top + 0.044), (zv - 0.050, y_ub_top),
        (-zv + 0.050, y_ub_top), (-zv + 0.032, y_ub_top + 0.044),
        (-zv - 0.032, y_ub_top + 0.044), (-zv - 0.050, y_ub_top),
        (z_f + 0.014, y_ub_top), (z_f - 0.002, y_ub_top - 0.006),
        (z_f + 0.006, y_ub_bot),
        (-z_waist - 0.022, y_ub_bot), (-z_waist, y_ub_bot - 0.022),
        (-z_waist, y_skid_top + 0.024), (-z_waist - 0.022, y_skid_top),
        (z_f + 0.004, y_skid_top), (z_f, y_bot + 0.020),
    ]
    outer = rc.round_poly_2d(outer_raw, 0.009, 5)
    holes = [
        rc.round_poly_2d([(-0.072, -0.098), (0.072, -0.098), (0.052, 0.032), (-0.052, 0.032)], 0.013, 5),
        rc.round_poly_2d([(-0.168, -0.094), (-0.094, -0.094), (-0.078, 0.032), (-0.168, 0.032)], 0.012, 5),
        rc.round_poly_2d([(0.094, -0.094), (0.168, -0.094), (0.168, 0.032), (0.078, 0.032)], 0.012, 5),
        rc.stadium_2d(0.0, -0.155, 0.210, 0.016),
        rc.stadium_2d(-0.254, -0.155, 0.118, 0.015),
        rc.stadium_2d(0.254, -0.155, 0.118, 0.015),
        rc.stadium_2d(-0.262, 0.087, 0.092, 0.012),
        rc.stadium_2d(0.262, 0.087, 0.092, 0.012),
    ]

    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        px = side * sx_p
        rc.create_2d_plate(f"SidePlate_{tag}", outer, holes, t_p, 0.0024, 'YZ', px, mats["carbon"], grp_f, parent=root)
        rc.create_box(f"SkidRunner_{tag}", (0.038, 0.012, 0.628), (px, y_bot + 0.0045, 0.0), mats["alu_dark"], grp_f, bevel=0.0035, parent=root)
        for zs, ztag in [(-1.0, "Fwd"), (1.0, "Aft")]:
            bz = zs * 0.346
            rc.create_box(f"SkidBumper_{tag}_{ztag}", (0.044, 0.048, 0.046), (px, y_bot + 0.024, bz), mats["rubber"], grp_f, bevel=0.008, segs=3, parent=root)
            rc.create_box(f"SkidHazard_{tag}_{ztag}", (0.046, 0.016, 0.026), (px, y_bot + 0.024, bz + zs * 0.002), mats["hazard_yellow"], grp_f, bevel=0.0018, parent=root)
            rc.add_bolt(f"Bolt_SB_{tag}_{ztag}", (px + side * 0.0218, y_bot + 0.024, bz - zs * 0.011), (side, 0, 0), 0.005, mats["steel"], grp_f, parent=root, washer_mat=mats["alu_silver"])

        rc.create_box(f"NavBezel_{tag}", (0.016, 0.013, 0.148), (px + side * 0.005, 0.088, 0.0), mats["alu_dark"], grp_f, bevel=0.0022, parent=root)
        rc.create_box(f"NavLED_{tag}", (0.0045, 0.0055, 0.104), (px + side * 0.0115, 0.088, 0.0), mats["led_green"] if side > 0 else mats["led_red"], grp_f, bevel=0.001, parent=root)

        for bi, (bz, by) in enumerate([
            (-0.330, 0.087), (-0.184, 0.087), (0.0, 0.058), (0.184, 0.087), (0.330, 0.087),
            (-0.184, -0.118), (0.0, -0.118), (0.184, -0.118),
            (-0.326, -0.155), (-0.184, -0.155), (0.184, -0.155), (0.326, -0.155),
        ]):
            wm = mats["alu_red"] if bi in (0, 2, 4, 8, 11) else mats["alu_silver"]
            rc.add_bolt(f"Bolt_S_{tag}_{bi}", (px + side * 0.0058, by, bz), (side, 0, 0), 0.0054, mats["steel"], grp_f, parent=root, washer_mat=wm)

    # Full-width heavy CENTER bulkhead (z=0.0) + twin inner bridge cradles (z=±0.175, NOT blocking vertical UTRAS at x=±0.208!)
    bh_w = sx_p - 0.006
    bh_out = rc.round_poly_2d([(-bh_w, -0.158), (bh_w, -0.158), (bh_w, 0.098), (0.122, 0.114), (-0.122, 0.114), (-bh_w, 0.098)], 0.010, 5)
    bh_holes = [
        rc.circle_2d(0.0, cy_main, 0.074, 48),
        rc.circle_2d(-xb_batt, cy_batt, 0.0435, 36),
        rc.circle_2d(xb_batt, cy_batt, 0.0435, 36),
        rc.round_poly_2d([(0.126, -0.118), (bh_w - 0.028, -0.118), (bh_w - 0.028, 0.048), (0.132, 0.048)], 0.012, 5),
        rc.round_poly_2d([(-bh_w + 0.028, -0.118), (-0.126, -0.118), (-0.132, 0.048), (-bh_w + 0.028, 0.048)], 0.012, 5),
    ]
    rc.create_2d_plate("Bulkhead_Center", bh_out, bh_holes, 0.012, 0.002, 'XY', 0.0, mats["carbon"], grp_f, parent=root)

    ib_out = rc.round_poly_2d([(-0.118, -0.158), (0.118, -0.158), (0.118, 0.106), (0.096, 0.114), (-0.096, 0.114), (-0.118, 0.106)], 0.009, 5)
    ib_holes = [rc.circle_2d(0.0, cy_main, 0.074, 44), rc.circle_2d(-xb_batt, cy_batt, 0.0435, 32), rc.circle_2d(xb_batt, cy_batt, 0.0435, 32)]
    for zs, zt in [(-1.0, "Fwd"), (1.0, "Aft")]:
        rc.create_2d_plate(f"InnerCradle_{zt}", ib_out, ib_holes, 0.010, 0.0016, 'XY', zs * 0.175, mats["carbon"], grp_f, parent=root)

    # Full-width end crossbars (clear of canisters!) + split center tie-standoffs (NEVER piercing canisters!)
    bar_len = (sx_p - t_p * 0.5) * 2.0
    for bn, by, bz, br in [("Crossbar_RearTop", 0.087, 0.330, 0.011), ("Crossbar_RearBot", -0.155, 0.326, 0.012), ("Crossbar_FwdBot", -0.155, -0.326, 0.012)]:
        rc.create_cyl(bn, br, bar_len, (0, by, bz), (1, 0, 0), mats["alu_silver"], grp_f, 24, parent=root)
        for side, tag in [(-1, "L"), (1, "R")]:
            rc.create_cyl(f"{bn}_C_{tag}", br + 0.004, 0.016, (side * (sx_p - 0.014), by, bz), (1, 0, 0), mats["alu_dark"], grp_f, 18, parent=root)

    xo = sx_p - t_p * 0.5
    for bn, by, bz, xi, br in [("Standoff_CTop", 0.058, 0.0, 0.112, 0.009), ("Standoff_CBot", -0.155, 0.0, 0.106, 0.010),
                               ("Standoff_FBot", -0.155, -0.184, 0.108, 0.009), ("Standoff_ABot", -0.155, 0.184, 0.108, 0.009)]:
        for side, tag in [(-1, "L"), (1, "R")]:
            rc.create_cyl(f"{bn}_{tag}", br, xo - xi, (side * 0.5 * (xo + xi), by, bz), (1, 0, 0), mats["alu_silver"], grp_f, 20, parent=root)

    # Upper corner & mid pontoon decks + Center Bridge Deck + Belly Plate
    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        for zs, zt in [(-1.0, "Fwd"), (1.0, "Aft")]:
            pts = [(side * 0.114, zs * 0.206), (side * (sx_p - 0.003), zs * 0.206),
                   (side * (sx_p - 0.003), zs * 0.344), (side * 0.252, zs * 0.356), (side * 0.114, zs * 0.340)]
            if side * zs < 0:
                pts.reverse()
            rc.create_2d_plate(f"UpperDeck_{zt}_{tag}", rc.round_poly_2d(pts, 0.010, 5), [], 0.010, 0.0016, 'XZ', 0.097, mats["carbon"], grp_f, parent=root)
        mp = [(side * 0.114, -0.050), (side * (sx_p - 0.003), -0.050), (side * (sx_p - 0.003), 0.050), (side * 0.114, 0.050)]
        if side < 0:
            mp.reverse()
        rc.create_2d_plate(f"MidDeck_{tag}", rc.round_poly_2d(mp, 0.008, 4), [], 0.010, 0.0016, 'XZ', 0.097, mats["carbon"], grp_f, parent=root)

    rc.create_2d_plate("CenterBridge", rc.round_poly_2d([(-0.114, -0.340), (0.114, -0.340), (0.114, 0.340), (-0.114, 0.340)], 0.010, 5),
                       [rc.stadium_2d(0, 0, 0.165, 0.052, 90), rc.stadium_2d(0, 0.200, 0.088, 0.036, 90), rc.circle_2d(0, -0.205, 0.020, 22)],
                       0.010, 0.0016, 'XZ', 0.118, mats["carbon"], grp_f, parent=root)
    rc.create_2d_plate("BellyPlate", rc.round_poly_2d([(-0.114, -0.328), (0.114, -0.328), (0.114, 0.328), (-0.114, 0.328)], 0.010, 5),
                       [rc.stadium_2d(0, 0, 0.220, 0.048, 90), rc.stadium_2d(0, -0.228, 0.084, 0.038, 90), rc.stadium_2d(0, 0.228, 0.084, 0.038, 90)],
                       0.008, 0.0014, 'XZ', -0.162, mats["alu_dark"], grp_f, parent=root)

    # Heavy Front Offshore Tubular Roll-Bar (open lower bay for 5-DoF manipulator!)
    rc.create_cable("BowGuard_UpperBar", [
        (-sx_p + 0.004, 0.092, -0.330), (-sx_p + 0.018, 0.098, -0.372), (-0.165, 0.110, -0.386),
        (0.0, 0.114, -0.390), (0.165, 0.110, -0.386), (sx_p - 0.018, 0.098, -0.372), (sx_p - 0.004, 0.092, -0.330),
    ], 0.0115, mats["alu_dark"], grp_f, parent=root, bevel_res=6)
    rc.create_box("BowVisor", (0.310, 0.009, 0.052), (0, 0.122, -0.354), mats["carbon"], grp_f, rot_deg_g=(14, 0, 0), bevel=0.003, parent=root)

    # 2) Twin Sculpted Crimson Catamaran Syntactic Foam Pontoons (6 modular blocks + LARS Lifting Bale!)
    grp_b = rc.make_col("Catamaran_Pontoons", rov_col)
    for side, stag in [(-1.0, "L"), (1.0, "R")]:
        for is_f, ft in [(True, "F"), (False, "A")]:
            rc.create_loft_solid(f"Pontoon_{ft}{stag}", _make_end_pontoon_rings(side, is_f, xv, zv), mats["foam_red"], grp_b, parent=root, angle_deg=30)
            zs = -1.0 if is_f else 1.0
            slope = 0.013 if is_f else 0.008
            by = 0.188 - slope * ((0.254 - 0.20) / 0.16)
            rc.create_cyl(f"PBoss_{ft}{stag}", 0.010, 0.004, (side * 0.190, by, zs * 0.254), (0, 1, 0), mats["alu_dark"], grp_b, 18, parent=root)
            rc.add_bolt(f"Bolt_P_{ft}{stag}", (side * 0.190, by + 0.002, zs * 0.254), (0, 1, 0), 0.0046, mats["steel"], grp_b, parent=root)
        rc.create_loft_solid(f"Pontoon_M{stag}", _make_mid_pontoon_rings(side, xv, zv), mats["foam_red"], grp_b, parent=root, angle_deg=30)
        rc.create_cyl(f"PBoss_M{stag}", 0.010, 0.004, (side * 0.192, 0.186, 0.0), (0, 1, 0), mats["alu_dark"], grp_b, 18, parent=root)
        rc.add_bolt(f"Bolt_PM_{stag}", (side * 0.192, 0.188, 0.0), (0, 1, 0), 0.0046, mats["steel"], grp_b, parent=root)

    # Heavy Overhead Offshore LARS Crane Lifting Bale & Stainless Padeye
    for zs, zt in [(-1, "F"), (1, "A")]:
        rc.create_cable(f"LARS_Arch_{zt}", [
            (-0.088, 0.122, zs * 0.082), (-0.072, 0.220, zs * 0.056), (0.0, 0.236, zs * 0.036),
            (0.072, 0.220, zs * 0.056), (0.088, 0.122, zs * 0.082),
        ], 0.0105, mats["alu_dark"], grp_b, parent=root, bevel_res=6)
        for sx in (-0.088, 0.088):
            rc.create_box(f"LARS_Foot_{zt}_{sx:.2f}", (0.032, 0.010, 0.032), (sx, 0.126, zs * 0.082), mats["alu_silver"], grp_b, bevel=0.002, parent=root)
    rc.create_cyl("LARS_TopBar", 0.012, 0.105, (0, 0.236, 0), (0, 0, 1), mats["steel"], grp_b, 24, parent=root)
    # Stainless crane padeye plate
    rc.create_2d_plate("LARS_Padeye", rc.round_poly_2d([(-0.022, 0.226), (0.022, 0.226), (0.018, 0.268), (-0.018, 0.268)], 0.012, 5),
                       [rc.circle_2d(0.0, 0.252, 0.010, 20)], 0.008, 0.0018, 'XY', 0.0, mats["steel"], grp_b, parent=root)

    # Ping360 modular sonar blanking pad over CenterBridge port (z = -0.205)
    rc.create_cyl("Ping360_Pad", 0.028, 0.008, (0.0, 0.125, -0.205), (0, 1, 0), mats["alu_dark"], grp_b, 32, parent=root)
    rc.create_cyl("Ping360_Cap", 0.017, 0.006, (0.0, 0.130, -0.205), (0, 1, 0), mats["rubber"], grp_b, 24, parent=root)
    for bi in range(4):
        a = math.pi * 0.25 + bi * math.pi * 0.5
        rc.add_bolt(f"Bolt_P360_{bi}", (0.0225 * math.cos(a), 0.129, -0.205 + 0.0225 * math.sin(a)), (0, 1, 0), 0.0028, mats["steel"], grp_b, parent=root)

    # 3) 8x REAL Degz UTRAS Thrusters (135x127x144 mm, 11 kgf — ZERO double nozzles!)
    grp_t = rc.make_col("UTRAS_Thrusters_8x", rov_col)
    uc = rc.load_utras_cache(utras_dir, mats)
    pad_y, pad_zc = uc["pad_y"], uc["pad_zc"]
    pad_w = max(0.044, uc.get("pad_w", 0.042) + 0.004)
    pad_l = max(0.064, uc.get("pad_l", 0.062) + 0.004)

    hx, hy, hz = 0.252, -0.022, 0.284
    y_pad_bot = hy + pad_y
    y_deck_bot = 0.092
    for tag, pos, yaw, sdir in [
        ("M1_FR", (hx, hy, -hz), 45.0, 1), ("M2_FL", (-hx, hy, -hz), -45.0, -1),
        ("M3_RR", (hx, hy, hz), -45.0, 1), ("M4_RL", (-hx, hy, hz), 45.0, -1),
    ]:
        px, py, pz = pos
        cy_a, sy_a = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
        cx_p, cz_p = px + pad_zc * sy_a, pz + pad_zc * cy_a
        em = rc.add_empty(f"Mount_{tag}", pos, (0, yaw, 0), 0.055, grp_t, parent=root)
        sx_s = 1.0 if px > 0 else -1.0
        fl_w = 0.072
        rc.create_box(f"MountFlange_{tag}", (fl_w, 0.010, 0.078), (sx_s * (sx_p - 0.0065 - fl_w * 0.5), y_deck_bot - 0.004, cz_p), mats["alu_dark"], grp_t, bevel=0.002, parent=root)
        ph = max(0.018, (y_deck_bot - 0.008) - (y_pad_bot + 0.007))
        rc.create_box(f"MountPylon_{tag}", (0.020, ph + 0.004, 0.036), (cx_p, y_pad_bot + 0.007 + ph * 0.5, cz_p), mats["alu_silver"], grp_t, rot_deg_g=(0, yaw, 0), bevel=0.0024, parent=root)
        rc.create_box(f"MountPad_{tag}", (pad_w, 0.008, pad_l), (cx_p, y_pad_bot + 0.004, cz_p), mats["alu_dark"], grp_t, rot_deg_g=(0, yaw, 0), bevel=0.002, parent=root)
        for (lu, lv) in [(-0.014, -0.018), (0.014, -0.018), (-0.014, 0.018), (0.014, 0.018)]:
            rc.add_bolt(f"Bolt_M_{tag}_{lu:.3f}_{lv:.3f}", (cx_p + lu * cy_a + lv * sy_a, y_pad_bot + 0.008, cz_p - lu * sy_a + lv * cy_a), (0, 1, 0), 0.0038, mats["steel"], grp_t, parent=root, washer_mat=mats["alu_red"])
        rc.spawn_thruster(tag, em, sdir, uc, grp_t)

    # 4x Vertical UTRAS bolted straight through twin arches via CNC spacer (NO duplicate outer nozzle!)
    for tag, side, zs, sdir in [
        ("M5_VFR", 1.0, -1.0, 1), ("M6_VFL", -1.0, -1.0, -1),
        ("M7_VAR", 1.0, 1.0, -1), ("M8_VAL", -1.0, 1.0, 1),
    ]:
        pz = zs * zv
        em = rc.add_empty_basis(f"Mount_{tag}", (side * xv, yv, pz), (0, 0, -side), (side, 0, 0), (0, -1, 0), 0.052, grp_t, parent=root)
        x_pad = xv + pad_y
        x_wall = sx_p - t_p * 0.5
        sp_t = x_wall - x_pad
        sp_yc = yv - pad_zc
        rc.create_box(f"VertSpacer_{tag}", (sp_t + 0.001, 0.052, 0.042), (side * (x_pad + sp_t * 0.5), sp_yc, pz), mats["alu_dark"], grp_t, bevel=0.002, parent=root)
        x_out = side * (sx_p + t_p * 0.5 - 0.0002)
        for (dy, dz) in [(-0.015, -0.014), (0.015, -0.014), (-0.015, 0.014), (0.015, 0.014)]:
            rc.add_bolt(f"Bolt_VA_{tag}_{dy:.3f}_{dz:.3f}", (x_out, sp_yc + dy, pz + dz), (side, 0, 0), 0.0040, mats["steel"], grp_t, parent=root, washer_mat=mats["alu_silver"])
        rc.spawn_thruster(tag, em, sdir, uc, grp_t, phase_off=0.5 * zs)

    # 4) 300 m Finned 5.5" Aluminum Main Canister + Twin 3.5" 6S 40Ah Acrylic Battery Canisters
    grp_e = rc.make_col("Pressure_Canisters", rov_col)
    zfm, zam = -0.210, 0.210
    prof_m = [(0.0, zfm), (0.072, zfm), (0.072, -0.150)]
    zc = -0.150
    while zc < 0.145:
        prof_m.extend([(0.0745, zc), (0.0745, zc + 0.0048), (0.0685, zc + 0.0048), (0.0685, zc + 0.010)])
        zc += 0.010
    prof_m.extend([(0.072, zam), (0.0, zam)])
    rc.create_lathe("MainCanister_Alu5in", prof_m, (0, cy_main, 0), (0, 0, 1), 64, mats["alu_titanium"], grp_e, parent=root, closed_profile=False)
    for zp, zd, zt in [(zfm, -1.0, "Fwd"), (zam, 1.0, "Aft")]:
        rc.create_cyl(f"MainFlange_{zt}", 0.079, 0.022, (0, cy_main, zp + zd * 0.010), (0, 0, 1), mats["alu_dark"], grp_e, 56, bevel=0.002, parent=root)
        rc.create_lathe(f"MainAccent_{zt}", [(0.078, zp - zd * 0.004), (0.0805, zp - zd * 0.004), (0.0805, zp), (0.078, zp)], (0, cy_main, 0), (0, 0, 1), 56, mats["alu_red"], grp_e, parent=root)
        for bi in range(16):
            a = 2 * math.pi * bi / 16
            rc.add_bolt(f"Bolt_MF_{zt}_{bi}", (0.070 * math.cos(a), cy_main + 0.070 * math.sin(a), zp + zd * 0.021), (0, 0, zd), 0.0036, mats["steel"], grp_e, parent=root)
    # Front optical viewport dome (r=0.060) + CameraGimbal
    z_deq = zfm - 0.020
    pd = [(0.060 * math.cos(math.pi * 0.5 * i / 18), z_deq - 0.060 * math.sin(math.pi * 0.5 * i / 18)) for i in range(19)] + \
         [(0.055 * math.cos(math.pi * 0.5 * i / 18), z_deq - 0.055 * math.sin(math.pi * 0.5 * i / 18)) for i in range(18, -1, -1)]
    rc.create_lathe("Main_Dome", pd, (0, cy_main, 0), (0, 0, 1), 56, mats["acrylic"], grp_e, parent=root, angle_deg=60)
    rc.create_lathe("Main_DomeBezel", [(0.056, z_deq - 0.006), (0.066, z_deq - 0.006), (0.066, z_deq + 0.002), (0.056, z_deq + 0.002)], (0, cy_main, 0), (0, 0, 1), 56, mats["alu_silver"], grp_e, parent=root)
    rc.build_camera_gimbal("CameraGimbal", (0, cy_main, z_deq - 0.006), mats, grp_e, root, tilt_deg=-6.0, scale=1.18)

    # Twin parallel 3.5" 6S 40Ah acrylic battery canisters
    zfb, zab = -0.190, 0.190
    for side, stag in [(-1, "L"), (1, "R")]:
        bx = side * xb_batt
        rc.create_lathe(f"Batt_{stag}_Tube", [(0.037, zfb), (0.042, zfb), (0.042, zab), (0.037, zab)], (bx, cy_batt, 0), (0, 0, 1), 44, mats["acrylic"], grp_e, parent=root)
        for zp, zd, zt in [(zfb, -1, "F"), (zab, 1, "A")]:
            rc.create_cyl(f"Batt_{stag}_Cap_{zt}", 0.046, 0.018, (bx, cy_batt, zp + zd * 0.008), (0, 0, 1), mats["alu_dark"], grp_e, 40, bevel=0.002, parent=root)
            for bi in range(8):
                a = 2 * math.pi * bi / 8
                rc.add_bolt(f"Bolt_B_{stag}_{zt}_{bi}", (bx + 0.038 * math.cos(a), cy_batt + 0.038 * math.sin(a), zp + zd * 0.017), (0, 0, zd), 0.0028, mats["steel"], grp_e, parent=root)
        rc.create_box(f"Batt_{stag}_Pack", (0.050, 0.046, 0.300), (bx, cy_batt, 0.0), mats["battery"], grp_e, bevel=0.006, segs=3, parent=root)
        rc.create_cyl(f"Batt_{stag}_Pen", 0.0095, 0.012, (bx, cy_batt + 0.010, zab + 0.022), (0, 0, 1), mats["alu_silver"], grp_e, 6, parent=root)

    # 12-port Rear Junction Bulkhead + PRV + Tether Gland
    z_bk = zam + 0.021
    z_boot = z_bk + 0.028
    pens = []
    for pi in range(10):
        a = 2 * math.pi * pi / 10
        pp = (0.046 * math.cos(a), cy_main + 0.046 * math.sin(a), z_bk)
        pens.append(pp)
        rc.add_penetrator(f"PenM_{pi}", pp, (0, 0, 1), mats, grp_e, root, blank=(pi in (7, 8)), scale=1.05, silver=(pi % 2 == 0))
    rc.create_cyl("Main_PRV", 0.009, 0.012, (0.0, cy_main + 0.018, z_bk + 0.006), (0, 0, 1), mats["alu_red"], grp_e, 18, parent=root)
    rc.create_cyl("Main_TethPen", 0.011, 0.014, (0.0, cy_main, z_bk + 0.007), (0, 0, 1), mats["alu_silver"], grp_e, 6, parent=root)
    for side, stag in [(-1, "L"), (1, "R")]:
        rc.create_cyl(f"Main_PwrPen_{stag}", 0.010, 0.013, (side * 0.022, cy_main - 0.020, z_bk + 0.0065), (0, 0, 1), mats["alu_silver"], grp_e, 6, parent=root)

    # 5) Cables & Heavy Tether Gantry
    grp_c = rc.make_col("Cabling", rov_col)
    for side, stag in [(-1, "L"), (1, "R")]:
        rc.create_cable(f"Cable_Batt_{stag}", [(side * xb_batt, cy_batt + 0.010, zab + 0.026), (side * 0.052, -0.042, z_bk + 0.058), (side * 0.022, cy_main - 0.020, z_bk + 0.014)], 0.0062, mats["rubber"], grp_c, parent=root)
    rc.create_cable("Cable_TetherIn", [(0, cy_main, z_bk + 0.012), (0, 0.068, z_bk + 0.062), (0, 0.104, 0.326)], 0.0065, mats["rubber"], grp_c, parent=root)
    sx_in = sx_p - 0.020
    for cn, pts in [
        ("C_M3", [pens[9][:2] + (z_boot,), (0.145, 0.024, 0.296), (hx - 0.010, 0.052, hz + 0.008)]),
        ("C_M4", [pens[6][:2] + (z_boot,), (-0.145, 0.024, 0.296), (-hx + 0.010, 0.052, hz + 0.008)]),
        ("C_M7", [pens[0][:2] + (z_boot,), (0.168, 0.054, 0.256), (sx_in, 0.118, zv + 0.028)]),
        ("C_M8", [pens[5][:2] + (z_boot,), (-0.168, 0.054, 0.256), (-sx_in, 0.118, zv + 0.028)]),
        ("C_M5", [pens[1][:2] + (z_boot,), (0.162, 0.062, 0.220), (0.268, 0.036, 0.0), (sx_in, 0.118, -zv + 0.028)]),
        ("C_M6", [pens[4][:2] + (z_boot,), (-0.162, 0.062, 0.220), (-0.268, 0.036, 0.0), (-sx_in, 0.118, -zv + 0.028)]),
        ("C_M1", [pens[2][:2] + (z_boot,), (0.138, 0.072, 0.212), (0.282, 0.038, 0.0), (hx - 0.010, 0.054, -hz + 0.012)]),
        ("C_M2", [pens[3][:2] + (z_boot,), (-0.138, 0.072, 0.212), (-0.282, 0.038, 0.0), (-hx + 0.010, 0.054, -hz + 0.012)]),
    ]:
        rc.create_cable(cn, pts, 0.0040, mats["rubber"], grp_c, parent=root)

    rc.create_box("TetherGantry", (0.068, 0.024, 0.038), (0, 0.104, 0.340), mats["alu_dark"], grp_c, bevel=0.003, parent=root)
    rc.create_cyl("TetherCollar", 0.015, 0.009, (0, 0.104, 0.358), (0, 0, 1), mats["alu_silver"], grp_c, 22, parent=root)
    rc.create_lathe("TetherBoot", [(0, 0), (0.014, 0), (0.010, 0.022), (0.0072, 0.046), (0, 0.046)], (0, 0.104, 0.360), (0, 0, 1), 20, mats["rubber"], grp_c, parent=root, closed_profile=False)

    # 6) Twin Heavy 3000-lm Flood LEDs + Open 5-DoF Arm Mount
    grp_l = rc.make_col("Lights_And_Payload", rov_col)
    for lname, side in [("Flood_LED_L", -1.0), ("Flood_LED_R", 1.0)]:
        px, py, pz = side * 0.165, 0.078, -0.378
        rc.create_cyl(f"{lname}_Clamp", 0.016, 0.024, (px, 0.110, -0.386), (0.99, -0.07 * side, 0.07 * side), mats["alu_silver"], grp_l, 22, parent=root)
        rc.create_box(f"{lname}_YT", (0.052, 0.007, 0.018), (px, py + 0.022, pz + 0.002), mats["alu_silver"], grp_l, bevel=0.0014, parent=root)
        for sx in (-0.024, 0.024):
            rc.create_box(f"{lname}_YA_{sx:.3f}", (0.005, 0.026, 0.014), (px + sx, py + 0.010, pz + 0.002), mats["alu_silver"], grp_l, bevel=0.001, parent=root)
        rc.build_lumen_pod(lname, (px, py, pz), (-8.0, -side * 8.0, 0.0), mats, grp_l, root, scale=1.22)

    rc.create_box("HeavyArmMount", (0.088, 0.024, 0.038), (0, -0.144, -0.318), mats["alu_silver"], grp_l, bevel=0.0028, parent=root)
    for sx in (-0.030, 0.030):
        for sz in (-0.011, 0.011):
            rc.add_bolt(f"Bolt_HAM_{sx:.3f}_{sz:.3f}", (sx, -0.132, -0.318 + sz), (0, 1, 0), 0.0038, mats["steel"], grp_l, parent=root)

    import rov_mounts as rm
    rm.add_rov_hardpoints("golyat8_utras", mats, rov_col, root)

    bpy.context.view_layer.update()
    no, nt = rc.count_stats(rov_col)
    print(f"[STATS] golyat8_utras: {no} mesh objects, {nt:,} eval tris")
    os.makedirs(out_dir, exist_ok=True)
    rc.export_glb(rov_col, os.path.join(out_dir, "golyat8_utras.glb"))

    studio = rc.build_studio(y_bot - 0.001, scale=1.65)
    rc.configure_cycles(scene, samples=samples)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out_dir, "golyat8_utras.blend"))

    if do_render:
        views = [
            ("golyat8_hero_front.png", (1.12, 0.42, -1.42), (0, 0.02, 0.0), 48.0, 1440, 900),
            ("golyat8_hero_rear.png", (-1.16, 0.44, 1.36), (0, 0.02, 0.02), 46.0, 1440, 900),
            ("golyat8_side.png", (2.06, 0.03, 0.0), (0, 0.02, 0.0), 66.0, 1440, 860),
            ("golyat8_top_34.png", (-0.72, 1.48, -0.96), (0, 0.02, 0.0), 46.0, 1440, 900),
        ]
        rc.render_views(scene, studio, os.path.join(out_dir, "renders_golyat8"), views)


if __name__ == "__main__":
    build_golyat8(
        os.path.join(SCRIPT_DIR, "out"),
        os.path.join(SCRIPT_DIR, "out", "utras_parts"),
        samples=48,
    )
