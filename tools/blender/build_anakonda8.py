#!/usr/bin/env python3
"""
ANAKONDA-8 Agir Is ROV (bluerov2_heavy, 456 x 408 x 268 mm, 8x Degz Mitras).
Stealth dark graphite syntactic foam, tactical crimson anodized accents, matte 2x2 carbon
twin-arch CNC C-frame, 4x open vertical Mitras bays (NO duplicate nozzles), 4x 45-deg
vectored corner Mitras bays, 4" acrylic electronics enclosure + 3" battery tube.
"""

import math
import os
import sys
import bpy

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import rov_common as rc


def _make_end_foam_rings(side, is_front, xv=0.130, zv=0.082):
    zs = -1.0 if is_front else 1.0
    r_arc = 0.0535
    y0 = 0.074
    tiers = [
        (y0 + 0.000, 0.068, 0.198, 0.218, 0.156, 0.000),
        (y0 + 0.006, 0.066, 0.203, 0.225, 0.162, -0.001),
        (y0 + 0.022, 0.066, 0.204, 0.224, 0.162, -0.001),
        (y0 + 0.044, 0.069, 0.184, 0.208, 0.144, 0.002),
        (y0 + 0.058, 0.074, 0.166, 0.194, 0.130, 0.006),
        (y0 + 0.064, 0.082, 0.154, 0.184, 0.122, 0.010),
    ]
    n_arc = 14
    rings = []
    for (y, x_in, x_out, z_far, x_nose, r_off) in tiers:
        ra = r_arc + r_off
        x_a0 = min(x_out, xv + ra * 0.62)
        x_a1 = max(x_in, xv - ra * 0.92)
        ang0 = math.acos(max(-0.98, min(0.98, (x_a0 - xv) / ra)))
        ang1 = math.acos(max(-0.98, min(0.98, (x_a1 - xv) / ra)))
        pts = [(xv + ra * math.cos(ang0 + (ang1 - ang0) * i / n_arc),
                zv + ra * math.sin(ang0 + (ang1 - ang0) * i / n_arc)) for i in range(n_arc + 1)]
        z_out_s = pts[0][1]
        z_in_s = pts[-1][1]
        span_in = max(0.028, z_far - z_in_s)
        span_out = max(0.028, z_far - z_out_s)
        r_cnr = min(0.013, (x_nose - x_in) * 0.28, span_in * 0.18)
        pts.extend([
            (x_in, z_in_s + span_in * 0.18),
            (x_in, z_far - r_cnr * 1.4),
            (x_in + r_cnr * 0.35, z_far - r_cnr * 0.45),
            (x_in + r_cnr * 1.15, z_far),
            (x_nose - r_cnr * 1.05, z_far),
            (x_nose, z_far - r_cnr * 0.50),
            (x_nose + (x_out - x_nose) * 0.35, z_far - span_out * 0.22),
            (x_out - (x_out - x_nose) * 0.16, z_out_s + span_out * 0.48),
            (x_out, z_out_s + span_out * 0.14),
        ])
        h_frac = (y - y0) / 0.064
        slope = (0.009 if is_front else 0.006) * h_frac
        r3 = [(side * px, y - slope * ((pz - 0.13) / 0.10), zs * pz) for (px, pz) in pts]
        if side * zs < 0:
            r3.reverse()
        rings.append(r3)
    return rings


def _make_mid_foam_rings(side, xv=0.130, zv=0.082):
    """Double-concave sculpted central foam saddle sitting cleanly between front (z=-0.082) & rear (z=+0.082) vertical Mitras."""
    r_arc = 0.054
    y0 = 0.074
    tiers = [
        (y0 + 0.000, 0.068, 0.194, 0.000),
        (y0 + 0.006, 0.066, 0.200, -0.001),
        (y0 + 0.024, 0.066, 0.201, -0.001),
        (y0 + 0.048, 0.070, 0.180, 0.003),
        (y0 + 0.062, 0.078, 0.162, 0.007),
    ]
    n_arc = 12
    rings = []
    for (y, x_in, x_out, r_off) in tiers:
        ra = r_arc + r_off
        x_a0 = min(x_out - 0.004, xv + ra * 0.56)
        x_a1 = max(x_in + 0.004, xv - ra * 0.86)
        a0 = math.acos(max(-0.98, min(0.98, (x_a0 - xv) / ra)))
        a1 = math.acos(max(-0.98, min(0.98, (x_a1 - xv) / ra)))
        pts = []
        # Rear concave arc (facing +zv, curving inward toward z=0) from outer to inner
        for i in range(n_arc + 1):
            ang = a0 + (a1 - a0) * i / n_arc
            pts.append((xv + ra * math.cos(ang), zv - ra * math.sin(ang)))
        # Inner straight edge from +z to -z
        pts.append((x_in, 0.0))
        # Front concave arc (facing -zv) from inner to outer
        for i in range(n_arc, -1, -1):
            ang = a0 + (a1 - a0) * i / n_arc
            pts.append((xv + ra * math.cos(ang), -zv + ra * math.sin(ang)))
        # Outer straight flank
        pts.append((x_out, 0.0))
        r3 = [(side * px, y, pz) for (px, pz) in pts]
        if side < 0:
            r3.reverse()
        rings.append(r3)
    return rings


def build_anakonda8(out_dir, mitras_dir, samples=48, do_render=True):
    rc.clear_caches()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    mats = rc.create_materials()

    rov_col = rc.make_col("ANAKONDA8_Mitras")
    root = rc.add_empty("ANAKONDA8_Root", (0, 0, 0), (0, 0, 0), 0.06, rov_col, display_type='PLAIN_AXES')

    sx_p = 0.196     # SidePlate centerline (t=0.010 -> inner 0.191, outer 0.201 -> 402 mm)
    t_p = 0.010
    y_bot = -0.138
    y_skid_top = -0.104
    y_ub_bot = 0.052
    y_ub_top = 0.076
    z_f, z_r = -0.228, 0.228
    z_waist = 0.126
    zv = 0.082
    xv = 0.130
    yv = 0.094
    cy4, cy3 = 0.022, -0.082

    # 1) Heavy Twin-Arch CNC Carbon Side Frames
    grp_f = rc.make_col("Chassis_Frame", rov_col)
    outer_raw = [
        (z_f + 0.018, y_bot), (z_r - 0.018, y_bot),
        (z_r, y_bot + 0.015), (z_r - 0.002, y_skid_top),
        (z_waist + 0.016, y_skid_top), (z_waist, y_skid_top + 0.018),
        (z_waist, y_ub_bot - 0.016), (z_waist + 0.016, y_ub_bot),
        (z_r - 0.004, y_ub_bot), (z_r + 0.002, y_ub_top - 0.004),
        (z_r - 0.010, y_ub_top),
        # Rear vertical Mitras arch (centered at +zv = +0.082)
        (zv + 0.036, y_ub_top), (zv + 0.022, y_ub_top + 0.032),
        (zv - 0.022, y_ub_top + 0.032), (zv - 0.036, y_ub_top),
        # Front vertical Mitras arch (centered at -zv = -0.082)
        (-zv + 0.036, y_ub_top), (-zv + 0.022, y_ub_top + 0.032),
        (-zv - 0.022, y_ub_top + 0.032), (-zv - 0.036, y_ub_top),
        (z_f + 0.010, y_ub_top), (z_f - 0.002, y_ub_top - 0.004),
        (z_f + 0.004, y_ub_bot),
        (-z_waist - 0.016, y_ub_bot), (-z_waist, y_ub_bot - 0.016),
        (-z_waist, y_skid_top + 0.018), (-z_waist - 0.016, y_skid_top),
        (z_f + 0.002, y_skid_top), (z_f, y_bot + 0.015),
    ]
    outer = rc.round_poly_2d(outer_raw, 0.006, segs=5)
    holes = [
        rc.round_poly_2d([(-0.044, -0.078), (0.044, -0.078), (0.032, 0.022), (-0.032, 0.022)], 0.009, segs=5),
        rc.round_poly_2d([(-0.106, -0.074), (-0.058, -0.074), (-0.048, 0.022), (-0.106, 0.022)], 0.008, segs=5),
        rc.round_poly_2d([(0.058, -0.074), (0.106, -0.074), (0.106, 0.022), (0.048, 0.022)], 0.008, segs=5),
        rc.stadium_2d(0.0, -0.121, 0.130, 0.012),
        rc.stadium_2d(-0.162, -0.121, 0.072, 0.011),
        rc.stadium_2d(0.162, -0.121, 0.072, 0.011),
        rc.stadium_2d(-0.168, 0.064, 0.058, 0.008),
        rc.stadium_2d(0.168, 0.064, 0.058, 0.008),
    ]

    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        px = side * sx_p
        rc.create_2d_plate(f"SidePlate_{tag}", outer, holes, t_p, 0.0019, 'YZ', px, mats["carbon"], grp_f, parent=root)
        rc.create_box(f"SkidRunner_{tag}", (0.024, 0.008, 0.398), (px, y_bot + 0.003, 0.0), mats["alu_dark"], grp_f, bevel=0.0024, parent=root)
        for zs, ztag in [(-1.0, "Fwd"), (1.0, "Aft")]:
            bz = zs * 0.220
            rc.create_box(f"SkidBumper_{tag}_{ztag}", (0.028, 0.034, 0.032), (px, y_bot + 0.017, bz), mats["rubber"], grp_f, bevel=0.006, segs=3, parent=root)
            rc.create_box(f"SkidAccent_{tag}_{ztag}", (0.0295, 0.012, 0.018), (px, y_bot + 0.017, bz + zs * 0.002), mats["hazard"], grp_f, bevel=0.0012, parent=root)
            rc.add_bolt(f"Bolt_SB_{tag}_{ztag}", (px + side * 0.0138, y_bot + 0.017, bz - zs * 0.008), (side, 0, 0), 0.0036, mats["steel"], grp_f, parent=root, washer_mat=mats["alu_red"])

        # Center recessed nav LED strip (clear of both twin arches!) + red tactical trim strips
        rc.create_box(f"NavBezel_{tag}", (0.013, 0.010, 0.092), (px + side * 0.0042, 0.064, 0.0), mats["alu_dark"], grp_f, bevel=0.0018, parent=root)
        rc.create_box(f"NavLED_{tag}", (0.0036, 0.0044, 0.064), (px + side * 0.0095, 0.064, 0.0), mats["led_green"] if side > 0 else mats["led_red"], grp_f, bevel=0.0008, parent=root)

        # Exposed crimson-anodized tactical bolts along heavy frame
        b_pts = [
            (-0.208, 0.064), (-0.116, 0.064), (0.0, 0.044), (0.116, 0.064), (0.208, 0.064),
            (-0.116, -0.092), (0.0, -0.092), (0.116, -0.092),
            (-0.206, -0.121), (-0.116, -0.121), (0.116, -0.121), (0.206, -0.121),
            (-0.052, 0.040), (0.052, 0.040), (-0.052, -0.092), (0.052, -0.092),
        ]
        for bi, (bz, by) in enumerate(b_pts):
            wm = mats["alu_red"] if bi in (0, 2, 4, 6, 8, 11) else mats["alu_silver"]
            rc.add_bolt(f"Bolt_S_{tag}_{bi}", (px + side * 0.0048, by, bz), (side, 0, 0), 0.0042, mats["steel"], grp_f, parent=root, washer_mat=wm)

    # Full-width heavy CENTER bulkhead at z = 0.0 (sits cleanly between front & rear vertical thrusters z = ±0.082!)
    bh_w = sx_p - 0.004
    bh_out = rc.round_poly_2d([(-bh_w, -0.126), (bh_w, -0.126), (bh_w, 0.074), (0.072, 0.086), (-0.072, 0.086), (-bh_w, 0.074)], 0.008, segs=5)
    bh_holes = [
        rc.circle_2d(0.0, cy4, 0.0565, 44),
        rc.circle_2d(0.0, cy3, 0.0395, 36),
        rc.round_poly_2d([(0.080, -0.094), (bh_w - 0.020, -0.094), (bh_w - 0.020, 0.036), (0.086, 0.036)], 0.009, 5),
        rc.round_poly_2d([(-bh_w + 0.020, -0.094), (-0.080, -0.094), (-0.086, 0.036), (-bh_w + 0.020, 0.036)], 0.009, 5),
    ]
    rc.create_2d_plate("Bulkhead_Center", bh_out, bh_holes, 0.010, 0.0016, 'XY', 0.0, mats["carbon"], grp_f, parent=root)

    # Inner tube-cradle bulkheads at z = ±0.114 (spanning ONLY x ∈ [-0.074, +0.074] so vertical thruster jets at x=±0.130 are 100% open!)
    ib_out = rc.round_poly_2d([(-0.074, -0.126), (0.074, -0.126), (0.074, 0.078), (0.060, 0.086), (-0.060, 0.086), (-0.074, 0.078)], 0.007, 5)
    ib_holes = [rc.circle_2d(0.0, cy4, 0.0565, 40), rc.circle_2d(0.0, cy3, 0.0395, 32)]
    for zs, ztag in [(-1.0, "Fwd"), (1.0, "Aft")]:
        rc.create_2d_plate(f"InnerCradle_{ztag}", ib_out, ib_holes, 0.008, 0.0013, 'XY', zs * 0.114, mats["carbon"], grp_f, parent=root)

    # Full-width end crossbars (clear of tubes) + split center tie-standoffs (NEVER piercing tubes!)
    bar_len = (sx_p - t_p * 0.5) * 2.0
    for bname, by, bz, br in [("Crossbar_RearTop", 0.064, 0.208, 0.008), ("Crossbar_RearBot", -0.121, 0.206, 0.0085), ("Crossbar_FwdBot", -0.121, -0.206, 0.0085)]:
        rc.create_cyl(bname, br, bar_len, (0, by, bz), (1, 0, 0), mats["alu_silver"], grp_f, 24, parent=root)
        for side, tag in [(-1, "L"), (1, "R")]:
            rc.create_cyl(f"{bname}_C_{tag}", br + 0.003, 0.012, (side * (sx_p - 0.011), by, bz), (1, 0, 0), mats["alu_dark"], grp_f, 18, parent=root)

    for bname, by, bz, x_in, br in [("Standoff_CTop", 0.044, 0.0, 0.066, 0.0068), ("Standoff_CBot", -0.121, 0.0, 0.062, 0.0072),
                                    ("Standoff_FBot", -0.121, -0.116, 0.064, 0.0065), ("Standoff_ABot", -0.121, 0.116, 0.064, 0.0065)]:
        xo = sx_p - t_p * 0.5
        for side, tag in [(-1, "L"), (1, "R")]:
            rc.create_cyl(f"{bname}_{tag}", br, xo - x_in, (side * 0.5 * (xo + x_in), by, bz), (1, 0, 0), mats["alu_silver"], grp_f, 20, parent=root)

    # Upper corner & center carbon deck plates (leaving 4 open vertical Mitras bays!)
    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        for zs, ztag in [(-1.0, "Fwd"), (1.0, "Aft")]:
            pts = [(side * 0.064, zs * 0.132), (side * (sx_p - 0.002), zs * 0.132),
                   (side * (sx_p - 0.002), zs * 0.218), (side * 0.168, zs * 0.228), (side * 0.064, zs * 0.216)]
            if side * zs < 0:
                pts.reverse()
            rc.create_2d_plate(f"UpperDeck_{ztag}_{tag}", rc.round_poly_2d(pts, 0.008, 5), [], 0.008, 0.0013, 'XZ', 0.070, mats["carbon"], grp_f, parent=root)
        # Mid deck strip between front/rear vertical thrusters
        mpts = [(side * 0.064, -0.032), (side * (sx_p - 0.002), -0.032), (side * (sx_p - 0.002), 0.032), (side * 0.064, 0.032)]
        if side < 0:
            mpts.reverse()
        rc.create_2d_plate(f"MidDeck_{tag}", rc.round_poly_2d(mpts, 0.006, 4), [], 0.008, 0.0013, 'XZ', 0.070, mats["carbon"], grp_f, parent=root)

    # Dorsal Spine & Belly Plate
    sp_out = rc.round_poly_2d([(-0.064, -0.218), (0.064, -0.218), (0.064, 0.218), (-0.064, 0.218)], 0.008, 5)
    sp_h = [rc.stadium_2d(0, 0, 0.105, 0.028, 90), rc.stadium_2d(0, 0.125, 0.052, 0.018, 90), rc.circle_2d(0, -0.128, 0.014, 20)]
    rc.create_2d_plate("DorsalSpine", sp_out, sp_h, 0.008, 0.0013, 'XZ', 0.088, mats["carbon"], grp_f, parent=root)

    bl_out = rc.round_poly_2d([(-0.068, -0.208), (0.068, -0.208), (0.068, 0.208), (-0.068, 0.208)], 0.008, 5)
    bl_h = [rc.stadium_2d(0, -0.006, 0.130, 0.032, 90), rc.stadium_2d(0, -0.148, 0.050, 0.024, 90), rc.stadium_2d(0, 0.148, 0.050, 0.024, 90)]
    rc.create_2d_plate("BellyPlate", bl_out, bl_h, 0.006, 0.0010, 'XZ', -0.129, mats["alu_dark"], grp_f, parent=root)

    # Heavy Front Tubular Roll-Brow (open lower bay for gripper!)
    brow_pts = [(-sx_p + 0.002, 0.068, -0.208), (-sx_p + 0.012, 0.072, -0.236), (-0.105, 0.082, -0.246),
                (0.0, 0.086, -0.248), (0.105, 0.082, -0.246), (sx_p - 0.012, 0.072, -0.236), (sx_p - 0.002, 0.068, -0.208)]
    rc.create_cable("BowGuard_UpperBar", brow_pts, 0.0080, mats["alu_dark"], grp_f, parent=root, bevel_res=6)
    rc.create_box("BowVisor", (0.210, 0.007, 0.036), (0.0, 0.090, -0.226), mats["carbon"], grp_f, rot_deg_g=(14, 0, 0), bevel=0.0024, parent=root)
    for lx in (-0.082, 0.0, 0.082):
        rc.add_bolt(f"Bolt_BV_{lx:.2f}", (lx, 0.0938, -0.224), (0, 0.97, -0.24), 0.0032, mats["steel"], grp_f, parent=root, washer_mat=mats["alu_red"])

    # 2) Sculpted Stealth Graphite Syntactic Foam Pods (6 modular blocks + crimson accent rails & heavy twin-bar handle!)
    grp_b = rc.make_col("Buoyancy_Fairing", rov_col)
    for side, stag in [(-1.0, "L"), (1.0, "R")]:
        for is_f, ftag in [(True, "F"), (False, "A")]:
            rc.create_loft_solid(f"Foam_{ftag}{stag}", _make_end_foam_rings(side, is_f, xv, zv), mats["foam_stealth"], grp_b, parent=root, angle_deg=30.0)
            zs = -1.0 if is_f else 1.0
            slope = 0.009 if is_f else 0.006
            for (bx, bz) in [(0.118, 0.160)]:
                by = 0.138 - slope * ((bz - 0.13) / 0.10)
                rc.create_cyl(f"FoamBoss_{ftag}{stag}", 0.0078, 0.003, (side * bx, by, zs * bz), (0, 1, 0), mats["alu_red"], grp_b, 18, parent=root)
                rc.add_bolt(f"Bolt_F_{ftag}{stag}", (side * bx, by + 0.0014, zs * bz), (0, 1, 0), 0.0036, mats["steel"], grp_b, parent=root)
        # Double-concave center bridge foam pod + crimson top accent bar
        rc.create_loft_solid(f"Foam_M{stag}", _make_mid_foam_rings(side, xv, zv), mats["foam_stealth"], grp_b, parent=root, angle_deg=30.0)
        rc.create_box(f"FoamAccent_M{stag}", (0.056, 0.0035, 0.012), (side * 0.120, 0.1372, 0.0), mats["alu_red"], grp_b, bevel=0.001, parent=root)
        rc.add_bolt(f"Bolt_FM_{stag}", (side * 0.120, 0.139, 0.0), (0, 1, 0), 0.0032, mats["steel"], grp_b, parent=root)

        # Twin slim tactical crimson dorsal side rails framing the heavy center spine
        rc.create_cyl(f"DorsalRail_{stag}", 0.0045, 0.250, (side * 0.052, 0.102, 0.0), (0, 0, 1), mats["alu_red"], grp_b, 16, parent=root)
        for rz in (-0.112, 0.0, 0.112):
            rc.create_cyl(f"DorsalRailPost_{stag}_{rz:.2f}", 0.004, 0.012, (side * 0.052, 0.095, rz), (0, 1, 0), mats["alu_silver"], grp_b, 14, parent=root)

    # Heavy Armored Twin-Bar Lifting Handle / Recovery Bale
    for sx in (-0.022, 0.022):
        rc.create_cyl(f"HandleBar_{sx:.3f}", 0.0068, 0.140, (sx, 0.158, 0.0), (0, 0, 1), mats["alu_dark"], grp_b, 22, parent=root)
        rc.create_cyl(f"HandleGrip_{sx:.3f}", 0.0086, 0.084, (sx, 0.158, 0.0), (0, 0, 1), mats["rubber"], grp_b, 22, parent=root)
        for zs, ztag in [(-1, "F"), (1, "A")]:
            rc.create_cyl(f"HandleRing_{sx:.3f}_{ztag}", 0.0092, 0.0045, (sx, 0.158, zs * 0.044), (0, 0, 1), mats["alu_red"], grp_b, 20, parent=root)
    for zs, ztag in [(-1, "F"), (1, "A")]:
        pz = zs * 0.062
        rc.create_box(f"HandleBridge_{ztag}", (0.058, 0.012, 0.016), (0, 0.158, pz), mats["alu_dark"], grp_b, bevel=0.0025, parent=root)
        for sx in (-0.022, 0.022):
            rc.create_cyl(f"HandlePost_{ztag}_{sx:.3f}", 0.0062, 0.064, (sx, 0.126, pz), (0, 1, 0), mats["alu_silver"], grp_b, 18, parent=root)
        rc.create_box(f"HandleBase_{ztag}", (0.062, 0.008, 0.024), (0, 0.095, pz), mats["alu_dark"], grp_b, bevel=0.002, parent=root)
        for sx in (-0.022, 0.0, 0.022):
            rc.add_bolt(f"Bolt_HB_{ztag}_{sx:.3f}", (sx, 0.099, pz), (0, 1, 0), 0.003, mats["steel"], grp_b, parent=root)

    # Ping360 blanking pad
    rc.create_cyl("Ping360_Pad", 0.024, 0.010, (0, 0.096, -0.132), (0, 1, 0), mats["alu_dark"], grp_b, 28, parent=root)
    rc.create_cyl("Ping360_Cap", 0.014, 0.006, (0, 0.102, -0.132), (0, 1, 0), mats["rubber"], grp_b, 22, parent=root)
    for i in range(4):
        a = i * math.pi * 0.5 + math.pi * 0.25
        rc.add_bolt(f"Bolt_SP_{i}", (0.018 * math.cos(a), 0.101, -0.132 + 0.018 * math.sin(a)), (0, 1, 0), 0.0028, mats["steel"], grp_b, parent=root)

    # 3) 8x Real Degz Mitras Thrusters (4 horizontal 45-deg + 4 vertical, ZERO double nozzles!)
    grp_t = rc.make_col("Mitras_Thrusters_8x", rov_col)
    mc = rc.load_mitras_cache(mitras_dir, mats)
    pad_y, pad_zc = mc["pad_y"], mc["pad_zc"]
    pad_w, pad_l = 0.032, 0.048

    hx, hy, hz = 0.172, -0.015, 0.180
    y_pad_bot = hy + pad_y
    y_deck_bot = 0.066
    for tag, pos, yaw, sdir in [
        ("M1_FR", (hx, hy, -hz), 45.0, 1), ("M2_FL", (-hx, hy, -hz), -45.0, -1),
        ("M3_RR", (hx, hy, hz), -45.0, 1), ("M4_RL", (-hx, hy, hz), 45.0, -1),
    ]:
        px, py, pz = pos
        cy_a, sy_a = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
        cx_p, cz_p = px + pad_zc * sy_a, pz + pad_zc * cy_a
        em = rc.add_empty(f"Mount_{tag}", pos, (0, yaw, 0), 0.038, grp_t, parent=root)
        sx_s = 1.0 if px > 0 else -1.0
        fl_w = 0.044
        rc.create_box(f"MountFlange_{tag}", (fl_w, 0.007, 0.054), (sx_s * (sx_p - 0.0055 - fl_w * 0.5), y_deck_bot - 0.003, cz_p), mats["alu_dark"], grp_t, bevel=0.0016, parent=root)
        ph = max(0.012, (y_deck_bot - 0.006) - (y_pad_bot + 0.005))
        rc.create_box(f"MountPylon_{tag}", (0.013, ph + 0.003, 0.022), (cx_p, y_pad_bot + 0.005 + ph * 0.5, cz_p), mats["alu_silver"], grp_t, rot_deg_g=(0, yaw, 0), bevel=0.0018, parent=root)
        rc.create_box(f"MountPad_{tag}", (pad_w, 0.006, pad_l), (cx_p, y_pad_bot + 0.003, cz_p), mats["alu_dark"], grp_t, rot_deg_g=(0, yaw, 0), bevel=0.0015, parent=root)
        for (lu, lv) in [(-0.0095, -0.0095), (0.0095, -0.0095), (-0.0095, 0.0095), (0.0095, 0.0095)]:
            rc.add_bolt(f"Bolt_M_{tag}_{lu:.4f}_{lv:.4f}", (cx_p + lu * cy_a + lv * sy_a, y_pad_bot + 0.006, cz_p - lu * sy_a + lv * cy_a), (0, 1, 0), 0.0028, mats["steel"], grp_t, parent=root, washer_mat=mats["alu_red"])
        rc.spawn_thruster(tag, em, sdir, mc, grp_t)

    # 4x Vertical Mitras (directly mounted via CNC spacer to SidePlate twin arches — NO outer nozzle!)
    for tag, side, zs, sdir in [
        ("M5_VFR", 1.0, -1.0, 1), ("M6_VFL", -1.0, -1.0, -1),
        ("M7_VAR", 1.0, 1.0, -1), ("M8_VAL", -1.0, 1.0, 1),
    ]:
        pz = zs * zv
        em = rc.add_empty_basis(f"Mount_{tag}", (side * xv, yv, pz), (0, 0, -side), (side, 0, 0), (0, -1, 0), 0.036, grp_t, parent=root)
        x_pad = xv + pad_y
        x_wall = sx_p - t_p * 0.5
        sp_t = x_wall - x_pad
        sp_yc = yv - pad_zc
        rc.create_box(f"VertSpacer_{tag}", (sp_t + 0.001, 0.036, 0.030), (side * (x_pad + sp_t * 0.5), sp_yc, pz), mats["alu_dark"], grp_t, bevel=0.0016, parent=root)
        x_out = side * (sx_p + t_p * 0.5 - 0.0002)
        for (dy, dz) in [(-0.0095, -0.0095), (0.0095, -0.0095), (-0.0095, 0.0095), (0.0095, 0.0095)]:
            rc.add_bolt(f"Bolt_VA_{tag}_{dy:.4f}_{dz:.4f}", (x_out, sp_yc + dy, pz + dz), (side, 0, 0), 0.0028, mats["steel"], grp_t, parent=root, washer_mat=mats["alu_silver"])
        rc.spawn_thruster(tag, em, sdir, mc, grp_t, phase_off=0.4 * zs)

    # 4) 4" Acrylic Electronics Tube + 3" Battery Tube (shortened rear z_aft = 0.146 clear of M3/M4 jets)
    grp_e = rc.make_col("Pressure_Enclosures", rov_col)
    zf4, za4 = -0.130, 0.148
    rc.create_lathe("Tube4_Acrylic", [(0.0495, zf4), (0.055, zf4), (0.055, za4), (0.0495, za4)], (0, cy4, 0), (0, 0, 1), 64, mats["acrylic"], grp_e, parent=root, angle_deg=45)
    for zp, zd, zt in [(zf4, -1.0, "Fwd"), (za4, 1.0, "Aft")]:
        pf = [(0.042, zp - zd * 0.020), (0.049, zp - zd * 0.020), (0.049, zp - zd * 0.002),
              (0.0605, zp - zd * 0.002), (0.0605, zp + zd * 0.014), (0.0585, zp + zd * 0.016),
              (0.044 if zd < 0 else 0.0, zp + zd * 0.016), (0.044 if zd < 0 else 0.0, zp - zd * 0.008)]
        if zd > 0:
            pf.append((0.0, zp - zd * 0.020))
        rc.create_lathe(f"Tube4_Flange_{zt}", pf, (0, cy4, 0), (0, 0, 1), 56, mats["alu_dark"], grp_e, parent=root)
        for oi, oz in enumerate([0.008, 0.015]):
            rc.create_lathe(f"Tube4_OR_{zt}_{oi}", [(0.0477 + 0.0022 * math.cos(2 * math.pi * k / 12), zp - zd * oz + 0.0022 * math.sin(2 * math.pi * k / 12)) for k in range(12)],
                            (0, cy4, 0), (0, 0, 1), 44, mats["oring"], grp_e, parent=root, angle_deg=60)
        for bi in range(12):
            a = 2 * math.pi * bi / 12
            rc.add_bolt(f"Bolt_F4_{zt}_{bi}", (0.0535 * math.cos(a), cy4 + 0.0535 * math.sin(a), zp + zd * 0.016), (0, 0, zd), 0.0028, mats["steel"], grp_e, parent=root)
    rc.create_lathe("Tube4_DomeBezel", [(0.0485, zf4 - 0.016), (0.0575, zf4 - 0.016), (0.0585, zf4 - 0.018), (0.0555, zf4 - 0.023), (0.0495, zf4 - 0.023)], (0, cy4, 0), (0, 0, 1), 56, mats["alu_silver"], grp_e, parent=root)
    zd_c = zf4 - 0.018
    pd = [(0.051 * math.cos(math.pi * 0.5 * i / 18), zd_c - 0.051 * math.sin(math.pi * 0.5 * i / 18)) for i in range(19)] + \
         [(0.047 * math.cos(math.pi * 0.5 * i / 18), zd_c - 0.047 * math.sin(math.pi * 0.5 * i / 18)) for i in range(18, -1, -1)]
    rc.create_lathe("Tube4_Dome", pd, (0, cy4, 0), (0, 0, 1), 56, mats["acrylic"], grp_e, parent=root, angle_deg=60)
    rc.build_camera_gimbal("CameraGimbal", (0, cy4, zf4 - 0.014), mats, grp_e, root)

    # Internal sled
    rc.create_box("Tray", (0.078, 0.0035, 0.220), (0, cy4 - 0.012, 0.008), mats["alu_silver"], grp_e, bevel=0.0008, parent=root)
    rc.create_box("PCB_Main", (0.068, 0.003, 0.200), (0, cy4 - 0.006, 0.010), mats["pcb"], grp_e, bevel=0.0005, parent=root)
    rc.create_box("Pixhawk", (0.044, 0.017, 0.068), (0, cy4 + 0.008, -0.028), mats["alu_dark"], grp_e, bevel=0.0022, parent=root)
    rc.create_box("Pixhawk_Red", (0.045, 0.004, 0.060), (0, cy4 + 0.012, -0.028), mats["alu_red"], grp_e, bevel=0.0008, parent=root)
    for fi in range(7):
        rc.create_box(f"HS_{fi}", (0.0022, 0.014, 0.046), (-0.018 + fi * 0.006, cy4 + 0.018, 0.056), mats["copper"], grp_e, bevel=0.0004, parent=root)
    for cz in (-0.114, 0.0, 0.114):
        rc.create_lathe(f"Tube4_Clamp_{cz:.3f}", [(0.0555, cz - 0.008), (0.062, cz - 0.008), (0.062, cz + 0.008), (0.0555, cz + 0.008)], (0, cy4, 0), (0, 0, 1), 44, mats["alu_silver"], grp_e, parent=root)

    # 3" Battery Tube (22Ah pack)
    zf3, za3 = -0.112, 0.132
    rc.create_lathe("Tube3_Acrylic", [(0.0335, zf3), (0.038, zf3), (0.038, za3), (0.0335, za3)], (0, cy3, 0), (0, 0, 1), 48, mats["acrylic"], grp_e, parent=root)
    for zp, zd, zt in [(zf3, -1.0, "Fwd"), (za3, 1.0, "Aft")]:
        rc.create_lathe(f"Tube3_Cap_{zt}", [(0, zp - zd * 0.014), (0.033, zp - zd * 0.014), (0.033, zp - zd * 0.002), (0.042, zp - zd * 0.002), (0.042, zp + zd * 0.011), (0.038, zp + zd * 0.014), (0, zp + zd * 0.014)], (0, cy3, 0), (0, 0, 1), 44, mats["alu_dark"], grp_e, parent=root)
        rc.create_lathe(f"Tube3_OR_{zt}", [(0.0321 + 0.0018 * math.cos(2 * math.pi * k / 10), zp - zd * 0.008 + 0.0018 * math.sin(2 * math.pi * k / 10)) for k in range(10)], (0, cy3, 0), (0, 0, 1), 36, mats["oring"], grp_e, parent=root, angle_deg=60)
        for bi in range(8):
            a = 2 * math.pi * bi / 8 + math.pi / 8
            rc.add_bolt(f"Bolt_C3_{zt}_{bi}", (0.034 * math.cos(a), cy3 + 0.034 * math.sin(a), zp + zd * 0.014), (0, 0, zd), 0.0025, mats["steel"], grp_e, parent=root)
    rc.create_cyl("Tube3_Med", 0.022, 0.004, (0, cy3, zf3 - 0.015), (0, 0, 1), mats["alu_silver"], grp_e, 32, parent=root)
    rc.create_box("LiPo_22Ah", (0.044, 0.040, 0.172), (0, cy3, 0.008), mats["battery"], grp_e, bevel=0.005, segs=3, parent=root)
    rc.create_box("LiPo_XT90", (0.016, 0.011, 0.020), (0, cy3 + 0.006, 0.104), mats["xt90"], grp_e, bevel=0.0015, parent=root)
    rc.create_cyl("Tube3_MainPen", 0.0085, 0.010, (0, cy3 + 0.008, za3 + 0.018), (0, 0, 1), mats["alu_silver"], grp_e, 6, parent=root)
    rc.create_cyl("Tube3_Vent", 0.0065, 0.008, (0, cy3 - 0.014, za3 + 0.017), (0, 0, 1), mats["alu_red"], grp_e, 16, parent=root)

    # 10-port Rear Bulkhead (8 thruster WetLinks + 2 blanks) + PRV + Tether + Main Power
    z_bk = za4 + 0.016
    z_boot = z_bk + 0.026
    pen_pos = []
    for pi in range(10):
        a = 2 * math.pi * pi / 10
        pp = (0.032 * math.cos(a), cy4 + 0.032 * math.sin(a), z_bk)
        pen_pos.append(pp)
        rc.add_penetrator(f"Pen4_{pi}", pp, (0, 0, 1), mats, grp_e, root, blank=(pi in (7, 8)), scale=0.92, silver=(pi % 2 == 0))
    rc.create_cyl("PRV_Base", 0.008, 0.008, (-0.011, cy4 + 0.008, z_bk + 0.004), (0, 0, 1), mats["alu_silver"], grp_e, 6, parent=root)
    rc.create_cyl("PRV_Cap", 0.0074, 0.010, (-0.011, cy4 + 0.008, z_bk + 0.012), (0, 0, 1), mats["alu_red"], grp_e, 18, parent=root)
    rc.create_cyl("Pen4_Tether", 0.0084, 0.010, (0.010, cy4 + 0.009, z_bk + 0.005), (0, 0, 1), mats["alu_silver"], grp_e, 6, parent=root)
    rc.create_cyl("Pen4_MainPwr", 0.0088, 0.011, (0.0, cy4 - 0.012, z_bk + 0.0055), (0, 0, 1), mats["alu_silver"], grp_e, 6, parent=root)

    # 5) Cables & Tether Gantry (routed cleanly outside vertical downwash!)
    grp_c = rc.make_col("Cabling", rov_col)
    rc.create_cable("Cable_Batt", [(0, cy3 + 0.008, za3 + 0.022), (0, cy3 + 0.004, za3 + 0.056), (0, -0.03, z_bk + 0.042), (0, cy4 - 0.012, z_bk + 0.012)], 0.005, mats["rubber"], grp_c, parent=root)
    rc.create_cable("Cable_TetherIn", [(0.010, cy4 + 0.009, z_bk + 0.010), (0.012, 0.054, z_bk + 0.036), (0.0, 0.076, 0.208)], 0.0046, mats["rubber"], grp_c, parent=root)
    sx_in = sx_p - 0.014
    routes = [
        ("C_M3", [pen_pos[9][:2] + (z_boot,), (0.092, 0.020, 0.202), (0.148, 0.044, 0.194), (hx - 0.004, 0.034, hz + 0.002)]),
        ("C_M4", [pen_pos[6][:2] + (z_boot,), (-0.092, 0.020, 0.202), (-0.148, 0.044, 0.194), (-hx + 0.004, 0.034, hz + 0.002)]),
        ("C_M7", [pen_pos[0][:2] + (z_boot,), (0.118, 0.036, 0.172), (sx_in, 0.088, zv + 0.020)]),
        ("C_M8", [pen_pos[5][:2] + (z_boot,), (-0.118, 0.036, 0.172), (-sx_in, 0.088, zv + 0.020)]),
        ("C_M5", [pen_pos[1][:2] + (z_boot,), (0.115, 0.046, 0.155), (0.168, 0.026, 0.0), (sx_in, 0.088, -zv + 0.018)]),
        ("C_M6", [pen_pos[4][:2] + (z_boot,), (-0.115, 0.046, 0.155), (-0.168, 0.026, 0.0), (-sx_in, 0.088, -zv + 0.018)]),
        ("C_M1", [pen_pos[2][:2] + (z_boot,), (0.088, 0.056, 0.148), (0.184, 0.028, 0.0), (hx - 0.006, 0.036, -hz + 0.010)]),
        ("C_M2", [pen_pos[3][:2] + (z_boot,), (-0.088, 0.056, 0.148), (-0.184, 0.028, 0.0), (-hx + 0.006, 0.036, -hz + 0.010)]),
    ]
    for cn, pts in routes:
        rc.create_cable(cn, pts, 0.0028, mats["rubber"], grp_c, parent=root)

    tp = rc.add_empty("TetherAnchor", (0, 0.076, 0.236), (0, 0, 0), 0.02, grp_c, parent=root, display_type='PLAIN_AXES')
    rc.create_box("TetherGantry", (0.048, 0.018, 0.028), (0, 0.076, 0.218), mats["alu_dark"], grp_c, bevel=0.0025, parent=tp)
    rc.create_cyl("TetherCollar", 0.0115, 0.006, (0, 0.076, 0.230), (0, 0, 1), mats["alu_silver"], grp_c, 22, parent=tp)
    rc.create_lathe("TetherBoot", [(0, 0), (0.0108, 0), (0.0108, 0.006), (0.0082, 0.016), (0.0058, 0.032), (0, 0.032)], (0, 0.076, 0.230), (0, 0, 1), 20, mats["rubber"], grp_c, parent=tp, closed_profile=False)

    # 6) 2x Front Lumen LEDs clamped to BowGuard_UpperBar + Ballast + Open Gripper Mount
    grp_l = rc.make_col("Lights_And_Ballast", rov_col)
    for lname, side, yaw in [("Lumen_LED_L", -1.0, 6.0), ("Lumen_LED_R", 1.0, -6.0)]:
        px, py, pz = side * 0.105, 0.058, -0.238
        rc.create_cyl(f"{lname}_Clamp", 0.0116, 0.018, (px, 0.082, -0.245), (0.99, -0.07 * side, 0.07 * side), mats["alu_silver"], grp_l, 22, parent=root)
        rc.create_box(f"{lname}_YT", (0.042, 0.005, 0.014), (px, py + 0.018, pz + 0.001), mats["alu_silver"], grp_l, bevel=0.001, parent=root)
        for sx in (-0.019, 0.019):
            rc.create_box(f"{lname}_YA_{sx:.3f}", (0.004, 0.020, 0.011), (px + sx, py + 0.008, pz + 0.001), mats["alu_silver"], grp_l, bevel=0.0008, parent=root)
        rc.build_lumen_pod(lname, (px, py, pz), (-6.0, yaw, 0.0), mats, grp_l, root)

    # Heavy 6x lead ballast bricks tucked neatly inside lower skids (clear of Standoff_CBot/FBot/ABot)
    for side, stag in [(-1, "L"), (1, "R")]:
        for bz, btag in [(-0.072, "F"), (0.072, "A")]:
            rc.create_box(f"Ballast_{btag}{stag}", (0.022, 0.020, 0.062), (side * (sx_p - 0.018), -0.118, bz), mats["lead"], grp_l, bevel=0.0028, parent=root)
    rc.create_box("GripperMount", (0.058, 0.018, 0.028), (0, -0.113, -0.200), mats["alu_silver"], grp_l, bevel=0.002, parent=root)
    for sx in (-0.020, 0.020):
        for sz in (-0.008, 0.008):
            rc.add_bolt(f"Bolt_GM_{sx:.3f}_{sz:.3f}", (sx, -0.104, -0.200 + sz), (0, 1, 0), 0.0028, mats["steel"], grp_l, parent=root)

    import rov_mounts as rm
    rm.add_rov_hardpoints("anakonda8_mitras", mats, rov_col, root)

    bpy.context.view_layer.update()
    no, nt = rc.count_stats(rov_col)
    print(f"[STATS] anakonda8_mitras: {no} mesh objects, {nt:,} eval tris")
    os.makedirs(out_dir, exist_ok=True)
    rc.export_glb(rov_col, os.path.join(out_dir, "anakonda8_mitras.glb"))

    studio = rc.build_studio(y_bot - 0.001, scale=1.15)
    rc.configure_cycles(scene, samples=samples)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out_dir, "anakonda8_mitras.blend"))

    if do_render:
        views = [
            ("anakonda8_hero_front.png", (0.76, 0.28, -0.96), (0, 0.008, -0.005), 48.0, 1440, 900),
            ("anakonda8_hero_rear.png", (-0.80, 0.30, 0.90), (0, 0.008, 0.008), 46.0, 1440, 900),
            ("anakonda8_side.png", (1.38, 0.025, 0.0), (0, 0.010, 0.0), 68.0, 1440, 820),
            ("anakonda8_top_34.png", (-0.48, 0.98, -0.64), (0, 0.010, 0.0), 46.0, 1440, 900),
        ]
        rc.render_views(scene, studio, os.path.join(out_dir, "renders_anakonda8"), views)


if __name__ == "__main__":
    build_anakonda8(
        os.path.join(SCRIPT_DIR, "out"),
        os.path.join(SCRIPT_DIR, "out", "mitras_parts"),
        samples=48,
    )
