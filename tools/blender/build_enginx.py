#!/usr/bin/env python3
"""
ENGIN-X Torpido Hibrit AUV/ROV (torpedo_hybrid, 860 x 398 x 260 mm, 6x Degz Mitras).
Myring hydrodynamic torpedo fuselage (Ø212 mm) with:
  - 2x stern airfoil-pylon mounted Degz Mitras main thrusters (M1, M2)
  - 4x true Boolean-bored through-hull tunnel Degz Mitras (M3 fwd lat, M4 aft lat, M5 fwd vert, M6 aft vert)
  - Central dry anodized-titanium electronics hull with radial cooling fins & bolted clamping rings
  - Front crystal-clear optical acrylic nose dome + 2-axis CameraGimbal + 2x cheek Lumen LED pods
  - 4x beveled X-configuration cruciform stabilizer fins (kept cleanly above ventral landing skids!)
  - Twin split ventral keel landing skids (100% unobstructed below M5/M6 vertical tunnels!)
"""

import math
import os
import sys
import bpy

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import rov_common as rc


def _hull_r(z):
    """Smooth Myring-like hydrodynamic radius profile for z in [-0.358, +0.430]."""
    r_max = 0.106
    if z < -0.258:
        t = (z - (-0.358)) / 0.100  # 0 at dome equator, 1 at cylinder start
        t = max(0.0, min(1.0, t))
        return 0.072 + (r_max - 0.072) * (math.sin(t * math.pi * 0.5) ** 0.78)
    elif z <= 0.255:
        return r_max
    else:
        t = (z - 0.255) / 0.175     # 0 at cylinder end, 1 at stern cap
        t = max(0.0, min(1.0, t))
        return r_max - (r_max - 0.036) * (t ** 1.55)


def build_enginx(out_dir, mitras_dir, samples=48, do_render=True):
    rc.clear_caches()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    mats = rc.create_materials()

    rov_col = rc.make_col("ENGINX_Mitras")
    root = rc.add_empty("ENGINX_Root", (0, 0, 0), (0, 0, 0), 0.06, rov_col, display_type='PLAIN_AXES')

    r_hull = 0.106
    y_floor = -0.130

    # 1) Forward Nose Dome & Tapered Fairing Cone (z: -0.430 -> -0.255)
    grp_h = rc.make_col("Fuselage", rov_col)
    z_eq = -0.358
    r_do, r_di = 0.070, 0.065
    pd = [(r_do * math.cos(math.pi * 0.5 * i / 20), z_eq - r_do * math.sin(math.pi * 0.5 * i / 20)) for i in range(21)] + \
         [(r_di * math.cos(math.pi * 0.5 * i / 20), z_eq - r_di * math.sin(math.pi * 0.5 * i / 20)) for i in range(20, -1, -1)]
    rc.create_lathe("Nose_Dome", pd, (0, 0, 0), (0, 0, 1), 64, mats["acrylic"], grp_h, parent=root, angle_deg=60)
    rc.create_lathe("Nose_DomeBezel", [
        (0.065, z_eq - 0.008), (0.075, z_eq - 0.008), (0.076, z_eq - 0.003),
        (0.075, z_eq + 0.009), (0.056, z_eq + 0.009), (0.056, z_eq - 0.004), (0.065, z_eq - 0.004),
    ], (0, 0, 0), (0, 0, 1), 60, mats["alu_dark"], grp_h, parent=root)
    for i in range(12):
        a = 2 * math.pi * i / 12
        rc.add_bolt(f"Bolt_ND_{i}", (0.071 * math.cos(a), 0.071 * math.sin(a), z_eq - 0.008), (0, 0, -1), 0.0028, mats["steel"], grp_h, parent=root)
    # Internal dark backing plate + 2-axis HD camera gimbal inside nose dome
    rc.create_cyl("Nose_InnerBulkhead", 0.058, 0.008, (0, 0, z_eq + 0.012), (0, 0, 1), mats["alu_dark"], grp_h, 40, parent=root)
    rc.build_camera_gimbal("CameraGimbal", (0, 0, z_eq - 0.008), mats, grp_h, root, tilt_deg=-2.0, scale=1.18)

    # Tapered forward nose fairing (matte stealth graphite)
    prof_nf = [(0.0, z_eq)]
    for i in range(15):
        z = z_eq + (-0.258 - z_eq) * (i / 14)
        prof_nf.append((_hull_r(z), z))
    prof_nf.append((0.0, -0.258))
    rc.create_lathe("Nose_Fairing", prof_nf, (0, 0, 0), (0, 0, 1), 64, mats["foam_stealth"], grp_h, parent=root, closed_profile=False, angle_deg=45)

    # 2) Forward & Aft Free-Flooding Carbon Thruster Tunnel Bays (true Boolean-bored Ø100 mm tunnels!)
    r_tun = 0.050
    for bay_name, z0, z1, z_lat, z_vert in [
        ("Bay_FwdTunnels", -0.258, -0.052, -0.206, -0.102),
        ("Bay_AftTunnels", 0.052, 0.255, 0.206, 0.102),
    ]:
        zc = 0.5 * (z0 + z1)
        bay = rc.create_cyl(bay_name, r_hull, z1 - z0, (0, 0, zc), (0, 0, 1), mats["carbon"], grp_h, segs=64, bevel=0.0015, parent=None)
        # Disable EdgeSplit during boolean inside helper
        cut_lat = rc.create_cyl(f"CutLat_{bay_name}", r_tun, r_hull * 2.6, (0, 0, z_lat), (1, 0, 0), mats["alu_titanium"], grp_h, segs=48, bevel=0.0, parent=None)
        rc.apply_bool_diff(bay, cut_lat)
        cut_vrt = rc.create_cyl(f"CutVrt_{bay_name}", r_tun, r_hull * 2.6, (0, 0, z_vert), (0, 1, 0), mats["alu_titanium"], grp_h, segs=48, bevel=0.0, parent=None)
        rc.apply_bool_diff(bay, cut_vrt)
        rc.set_parent_keep(bay, root)

    # 3) Central Dry Sealed Electronics Hull (z: -0.052 -> +0.052, finned dark titanium + acrylic status window band)
    prof_mid = [(0.0, -0.052), (r_hull - 0.001, -0.052), (r_hull - 0.001, -0.044)]
    z_cur = -0.044
    for _ in range(11):
        prof_mid.extend([(r_hull, z_cur), (r_hull, z_cur + 0.0042), (r_hull - 0.0055, z_cur + 0.0042), (r_hull - 0.0055, z_cur + 0.0080)])
        z_cur += 0.0080
    prof_mid.extend([(r_hull - 0.001, 0.052), (0.0, 0.052)])
    rc.create_lathe("Center_DryHull", prof_mid, (0, 0, 0), (0, 0, 1), 64, mats["alu_titanium"], grp_h, parent=root, closed_profile=False)

    # Bolted CNC Clamping Rings joining the modular fuselage sections
    for ri, (zr, accent) in enumerate([(-0.258, mats["alu_red"]), (-0.052, mats["alu_green"]), (0.052, mats["alu_green"]), (0.255, mats["alu_red"])]):
        rc.create_lathe(f"ClampRing_{ri}", [
            (r_hull - 0.001, zr - 0.009), (r_hull + 0.0045, zr - 0.009), (r_hull + 0.0058, zr - 0.006),
            (r_hull + 0.0058, zr + 0.006), (r_hull + 0.0045, zr + 0.009), (r_hull - 0.001, zr + 0.009),
        ], (0, 0, 0), (0, 0, 1), 64, mats["alu_dark"], grp_h, parent=root)
        rc.create_lathe(f"AccentBand_{ri}", [
            (r_hull + 0.0050, zr - 0.0018), (r_hull + 0.0068, zr - 0.0018),
            (r_hull + 0.0068, zr + 0.0018), (r_hull + 0.0050, zr + 0.0018),
        ], (0, 0, 0), (0, 0, 1), 64, accent, grp_h, parent=root)
        for bi in range(12):
            a = 2 * math.pi * bi / 12 + math.pi / 12
            rc.add_bolt(f"Bolt_CR_{ri}_{bi}", ((r_hull + 0.0055) * math.cos(a), (r_hull + 0.0055) * math.sin(a), zr - 0.005),
                        (math.cos(a), math.sin(a), 0), 0.0022, mats["steel"], grp_h, parent=root)

    # 4) Tapered Hydrodynamic Stern Tailcone (z: +0.255 -> +0.430) + Rear Tether Bulkhead
    prof_st = [(0.0, 0.255)]
    for i in range(18):
        z = 0.255 + 0.175 * (i / 17)
        prof_st.append((_hull_r(z), z))
    prof_st.append((0.0, 0.430))
    rc.create_lathe("Stern_Tailcone", prof_st, (0, 0, 0), (0, 0, 1), 64, mats["foam_stealth"], grp_h, parent=root, closed_profile=False, angle_deg=45)

    # High-vis crimson recovery band near stern
    r_b1, r_b2 = _hull_r(0.390), _hull_r(0.412)
    rc.create_lathe("Stern_HiVisBand", [(r_b1 - 0.001, 0.390), (r_b1 + 0.0015, 0.390), (r_b2 + 0.0015, 0.412), (r_b2 - 0.001, 0.412)], (0, 0, 0), (0, 0, 1), 48, mats["foam_red"], grp_h, parent=root)

    # Rear CNC end-cap + Tether bend restrictor + PRV
    rc.create_cyl("Stern_Cap", 0.036, 0.012, (0, 0, 0.434), (0, 0, 1), mats["alu_dark"], grp_h, 40, parent=root)
    rc.create_cyl("Stern_TethCollar", 0.0105, 0.007, (0, 0, 0.443), (0, 0, 1), mats["alu_silver"], grp_h, 20, parent=root)
    rc.create_lathe("Stern_TethBoot", [(0, 0), (0.0096, 0), (0.0075, 0.014), (0.0052, 0.030), (0, 0.030)], (0, 0, 0.446), (0, 0, 1), 20, mats["rubber"], grp_h, parent=root, closed_profile=False)
    rc.create_cyl("Stern_PRV", 0.0062, 0.009, (0.0, 0.019, 0.442), (0, 0, 1), mats["alu_red"], grp_h, 16, parent=root)
    for i in range(6):
        a = 2 * math.pi * i / 6
        rc.add_bolt(f"Bolt_SC_{i}", (0.028 * math.cos(a), 0.028 * math.sin(a), 0.440), (0, 0, 1), 0.0022, mats["steel"], grp_h, parent=root)

    # 5) 4x True Swept Beveled X-Configuration Stabilizer Fins (45/135/225/315 deg — kept ABOVE ventral landing skids!)
    grp_fin = rc.make_col("Stabilizer_Fins", rov_col)
    # Fin profile in (u=z, v=radial r), tapering back, max r = 0.140 -> y = ±0.099 (31 mm above floor y=-0.130!)
    fin_pts = rc.round_poly_2d([
        (0.292, 0.072), (0.412, 0.042), (0.422, 0.118), (0.378, 0.140), (0.336, 0.136),
    ], 0.008, 5)
    for fi, ang_deg in enumerate([45.0, 135.0, 225.0, 315.0]):
        piv = rc.add_empty(f"FinPiv_{fi}", (0, 0, 0), (0, 0, ang_deg), 0.02, grp_fin, parent=root, display_type='PLAIN_AXES')
        fin = rc.create_2d_plate(f"TailFin_{fi}", fin_pts, [], 0.0075, 0.0024, 'YZ', 0.0, mats["alu_dark"], grp_fin, parent=None)
        fin.parent = piv
        # COLREGs port (-X, fi 0,1) = red, starboard (+X, fi 2,3) = green
        tip_mat = mats["alu_green"] if fi in (2, 3) else mats["alu_red"]
        tip = rc.create_box(f"FinTip_{fi}", (0.009, 0.0055, 0.036), (0.0, 0.1375, 0.358), tip_mat, grp_fin, rot_deg_g=(-5.0, 0, 0), bevel=0.0014, parent=None)
        tip.parent = piv

    # 6) 6x Real Degz Mitras Thrusters!
    grp_t = rc.make_col("Mitras_Thrusters_6x", rov_col)
    mc = rc.load_mitras_cache(mitras_dir, mats)
    pad_y, pad_zc = mc["pad_y"], mc["pad_zc"]

    # 6a) 2x Stern Main Wing-Pod Mitras (M1_SR, M2_SL) — flush bolted to horizontal CNC airfoil pylons!
    xm, zm = 0.156, 0.296
    for tag, side, sdir in [("M1_SR", 1.0, 1), ("M2_SL", -1.0, -1)]:
        # -Z_local -> -Z_godot (fwd), +Y_local -> -side*X_godot (flat pad faces INWARD toward fuselage!)
        # x_local = y × z = (-side*X) × (+Z) = +side*Y
        em = rc.add_empty_basis(f"Mount_{tag}", (side * xm, 0.0, zm), (0, side, 0), (-side, 0, 0), (0, 0, 1), 0.036, grp_t, parent=root)
        x_pad = xm - pad_y      # 0.11125
        x_root = _hull_r(zm) - 0.012
        pylon_pts = rc.round_poly_2d([
            (side * x_root, zm - 0.028), (side * x_pad, zm + pad_zc - 0.022),
            (side * x_pad, zm + pad_zc + 0.024), (side * x_root, zm + 0.032),
        ] if side > 0 else list(reversed([
            (side * x_root, zm - 0.028), (side * x_pad, zm + pad_zc - 0.022),
            (side * x_pad, zm + pad_zc + 0.024), (side * x_root, zm + 0.032),
        ])), 0.005, 4)
        rc.create_2d_plate(f"SternPylon_{tag}", pylon_pts, [], 0.016, 0.0045, 'XZ', 0.0, mats["alu_silver"], grp_t, parent=root)
        rc.create_box(f"SternPad_{tag}", (0.008, 0.032, 0.048), (side * (x_pad - 0.004), 0.0, zm + pad_zc), mats["alu_dark"], grp_t, bevel=0.0018, parent=root)
        for (dy, dz) in [(-0.0095, -0.0095), (0.0095, -0.0095), (-0.0095, 0.0095), (0.0095, 0.0095)]:
            rc.add_bolt(f"Bolt_SP_{tag}_{dy:.4f}_{dz:.4f}", (side * (x_pad - 0.008), dy, zm + pad_zc + dz), (-side, 0, 0), 0.0026, mats["steel"], grp_t, parent=root, washer_mat=mats["alu_red"])
        # Neat cable along pylon trailing edge into tailcone
        rc.create_cable(f"Cable_{tag}", [(side * (x_pad - 0.002), 0.0, zm + 0.012), (side * 0.098, 0.0, zm + 0.026), (side * 0.072, 0.0, zm + 0.036)], 0.0028, mats["rubber"], grp_t, parent=root)
        rc.spawn_thruster(tag, em, sdir, mc, grp_t)

    # 6b) 2x Lateral Through-Hull Tunnel Mitras (M3_FwdLat, M4_AftLat) — axis X, pad UP (+Y) flush to tunnel ceiling spacer!
    for tag, zt, sdir in [("M3_FwdLat", -0.206, 1), ("M4_AftLat", 0.206, -1)]:
        # -Z_local -> +X_godot => z_local = (-1, 0, 0); y_local = (0, 1, 0); x_local = (0, 0, -1)
        em = rc.add_empty_basis(f"Mount_{tag}", (0.0, 0.0, zt), (0, 0, -1), (0, 1, 0), (-1, 0, 0), 0.032, grp_t, parent=root)
        sp_h = r_tun - pad_y + 0.004
        rc.create_box(f"TunSpacer_{tag}", (0.044, sp_h, 0.028), (-pad_zc, pad_y + sp_h * 0.5, zt), mats["alu_dark"], grp_t, bevel=0.0012, parent=root)
        rc.spawn_thruster(tag, em, sdir, mc, grp_t)

    # 6c) 2x Vertical Through-Hull Tunnel Mitras (M5_FwdVert, M6_AftVert) — axis Y, pad RIGHT (+X) flush to tunnel wall!
    for tag, zt, sdir in [("M5_FwdVert", -0.102, 1), ("M6_AftVert", 0.102, -1)]:
        em = rc.add_empty_basis(f"Mount_{tag}", (0.0, 0.0, zt), (0, 0, -1), (1, 0, 0), (0, -1, 0), 0.032, grp_t, parent=root)
        sp_w = r_tun - pad_y + 0.004
        rc.create_box(f"TunSpacer_{tag}", (sp_w, 0.044, 0.028), (pad_y + sp_w * 0.5, -pad_zc, zt), mats["alu_dark"], grp_t, bevel=0.0012, parent=root)
        rc.spawn_thruster(tag, em, sdir, mc, grp_t)

    # 7) Dorsal Lifting Handle, Nav LEDs, Cheek Lumen LEDs & Split Ventral Landing Skids (open under M5/M6!)
    grp_a = rc.make_col("Accessories_And_Skids", rov_col)
    # Recessed streamlined dorsal lifting handle on central dry hull
    for zs in (-1.0, 1.0):
        rc.create_box(f"HandlePost_{zs:.0f}", (0.012, 0.026, 0.014), (0, r_hull + 0.012, zs * 0.034), mats["alu_silver"], grp_a, bevel=0.002, parent=root)
    rc.create_cyl("HandleBar", 0.0062, 0.082, (0, r_hull + 0.026, 0), (0, 0, 1), mats["rubber"], grp_a, 20, parent=root)
    # Flush glowing port/stbd nav LEDs on central dry hull cheeks
    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        rc.create_box(f"NavLED_{tag}", (0.006, 0.007, 0.072), (side * (r_hull + 0.0015), 0.0, 0.0), mats["led_green"] if side > 0 else mats["led_red"], grp_a, bevel=0.0015, parent=root)
        # Compact cheek Lumen LED pods mounted cleanly on nose fairing
        rc.create_box(f"LEDMount_{tag}", (0.024, 0.010, 0.020), (side * 0.074, 0.028, -0.326), mats["alu_silver"], grp_a, rot_deg_g=(0, 0, side * 18), bevel=0.002, parent=root)
        rc.build_lumen_pod(f"Lumen_LED_{tag}", (side * 0.088, 0.032, -0.338), (-3.0, -side * 4.0, 0.0), mats, grp_a, root, scale=0.82)
        rc.create_cable(f"LED_Cable_{tag}", [(side * 0.088, 0.032, -0.322), (side * 0.086, 0.030, -0.304), (side * 0.074, 0.024, -0.292)], 0.0022, mats["rubber"], grp_a, parent=root)

    # Twin split ventral landing skids (length 0.548 m spans all 4 strut legs at z=±0.258 / ±0.052; open center for M5/M6!)
    for side, tag in [(-1.0, "L"), (1.0, "R")]:
        sx = side * 0.068
        rc.create_box(f"VentralSkid_{tag}", (0.015, 0.009, 0.548), (sx, y_floor + 0.0045, 0.0), mats["alu_dark"], grp_a, bevel=0.0030, parent=root)
        # Lead keel trim bar tucked along center of skid
        rc.create_box(f"KeelBallast_{tag}", (0.012, 0.012, 0.092), (sx, y_floor + 0.014, 0.0), mats["lead"], grp_a, bevel=0.002, parent=root)
        # 4 angled CNC strut legs anchoring squarely into the clamping rings & onto the continuous skid rail
        for zs in (-0.258, -0.052, 0.052, 0.255):
            rc.create_box(f"SkidLeg_{tag}_{zs:.3f}", (0.011, 0.044, 0.012), (sx * 0.94, -0.106, zs), mats["alu_silver"], grp_a, rot_deg_g=(0, 0, side * 12), bevel=0.0018, parent=root)

    import rov_mounts as rm
    rm.add_rov_hardpoints("enginx_mitras", mats, rov_col, root)

    bpy.context.view_layer.update()
    no, nt = rc.count_stats(rov_col)
    print(f"[STATS] enginx_mitras: {no} mesh objects, {nt:,} eval tris")
    os.makedirs(out_dir, exist_ok=True)
    rc.export_glb(rov_col, os.path.join(out_dir, "enginx_mitras.glb"))

    studio = rc.build_studio(y_floor - 0.001, scale=1.35)
    rc.configure_cycles(scene, samples=samples)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out_dir, "enginx_mitras.blend"))

    if do_render:
        views = [
            ("enginx_hero_front.png", (0.86, 0.28, -1.06), (0, 0.0, 0.0), 48.0, 1440, 900),
            ("enginx_hero_rear.png", (-0.82, 0.30, 1.04), (0, 0.0, 0.02), 48.0, 1440, 900),
            ("enginx_side.png", (1.68, 0.02, 0.0), (0, 0.0, 0.0), 62.0, 1600, 760),
            ("enginx_top_34.png", (-0.54, 1.12, -0.78), (0, 0.0, 0.0), 48.0, 1440, 900),
        ]
        rc.render_views(scene, studio, os.path.join(out_dir, "renders_enginx"), views)


if __name__ == "__main__":
    build_enginx(
        os.path.join(SCRIPT_DIR, "out"),
        os.path.join(SCRIPT_DIR, "out", "mitras_parts"),
        samples=48,
    )
