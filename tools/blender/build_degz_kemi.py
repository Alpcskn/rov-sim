#!/usr/bin/env python3
"""
Degz Kemi USV / IDA — Parametric Blender 5.3 CAD Generator (All Game Variants, v3).
Calibrated directly against official degzrobotics.com photos (kemi_9, kemi_7, kemi_5,
water-jet-system-1) and exact 1100 x 416 x 570 mm (24 kg) dimensions:
  - Solid glossy jet-black deep-V hard-chine monohull (1100 mm L x 416 mm W x ~241 mm hull H)
    with crisp 125 mm vertical freeboard, ~21 deg stern deadrise (30 deg bow), protruding
    18 mm bonded gunwale flange, and 3 chunky raised beveled fast-access hatches
  - AFT-RAKED (swept-back, ~28.6 deg leading edge, ~7.4 deg trailing edge) brushed 316
    stainless / 6061-T6 aluminum radar-style A-frame gantry arch with 2 rounded-trapezoid
    weight-relief cutouts per leg, 3 internal routed black cables per leg, slim flat top bar
    with aft spoiler overhang, and central vertical black stub antenna
  - Suspended Ø60 x 150 mm clear acrylic 300-deg camera turret (3 internal tie-rods, camera
    gimbal, silver bottom bezel), 2x Ø56 mm Fer-3000 style round spotlights, 2x 110 x 32 mm
    vertical multi-emitter LED bars mounted flush along the slanted leading arch edges
  - Chunky 316 stainless marine over-center draw latches with double black paracord lanyards
    hooking to stainless hull-side padeyes
  - Compact optional modular bow fixed camera (AuxBowCam_Module)

Coordinate convention (Godot 3D meters):
  -Z = Bow (Forward)    +Z = Stern (Aft)
  +Y = Up (0.0 = static design waterline, DWL)
  +X = Starboard        -X = Port
"""

import argparse
import math
import os
import sys
import bpy
import bmesh
from mathutils import Vector

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import rov_common as rc


# ---------------------------------------------------------------------------
# Hull Station Table (L=1.100 m, W=0.416 m, sleek real-photo proportions!)
# ---------------------------------------------------------------------------
# Tuple: (z, x_pad, x_ci, x_co, x_top, x_lip, y_k, y_ch, y_sh, y_deck)
_HULL_CTRL = [
    (-0.550, 0.0015, 0.0030, 0.0045, 0.0055, 0.0095,  0.095,  0.100, 0.118, 0.119),
    (-0.520, 0.0018, 0.0320, 0.0420, 0.0500, 0.0680,  0.052,  0.074, 0.118, 0.119),
    (-0.470, 0.0020, 0.0720, 0.0860, 0.0960, 0.1140, -0.008,  0.044, 0.117, 0.118),
    (-0.410, 0.0022, 0.1100, 0.1260, 0.1360, 0.1540, -0.062,  0.016, 0.116, 0.117),
    (-0.340, 0.0025, 0.1410, 0.1590, 0.1680, 0.1860, -0.094, -0.004, 0.115, 0.116),
    (-0.265, 0.0028, 0.1590, 0.1780, 0.1860, 0.2040, -0.105, -0.012, 0.114, 0.115),
    (-0.185, 0.0030, 0.1640, 0.1840, 0.1900, 0.2080, -0.101, -0.015, 0.113, 0.114),
    (-0.080, 0.0035, 0.1640, 0.1840, 0.1900, 0.2080, -0.094, -0.015, 0.112, 0.113),
    ( 0.060, 0.0050, 0.1640, 0.1840, 0.1900, 0.2080, -0.088, -0.015, 0.112, 0.113),
    ( 0.200, 0.0120, 0.1640, 0.1840, 0.1900, 0.2080, -0.083, -0.015, 0.111, 0.112),
    ( 0.360, 0.0320, 0.1640, 0.1840, 0.1900, 0.2080, -0.080, -0.015, 0.111, 0.112),
    ( 0.480, 0.0380, 0.1640, 0.1840, 0.1900, 0.2080, -0.079, -0.015, 0.110, 0.111),
    ( 0.546, 0.0380, 0.1640, 0.1840, 0.1900, 0.2080, -0.078, -0.015, 0.110, 0.111),
]


def _catmull(p0, p1, p2, p3, t):
    t2 = t * t
    t3 = t2 * t
    return 0.5 * (
        (2.0 * p1)
        + (-p0 + p2) * t
        + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
        + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
    )


def _sample_hull_station(z, flat_pad=True):
    ctrl = _HULL_CTRL
    if z <= ctrl[0][0]:
        st = list(ctrl[0])
    elif z >= ctrl[-1][0]:
        st = list(ctrl[-1])
        st[0] = z
    else:
        for i in range(len(ctrl) - 1):
            z0, z1 = ctrl[i][0], ctrl[i + 1][0]
            if z0 <= z <= z1:
                t = (z - z0) / (z1 - z0)
                c0 = ctrl[max(0, i - 1)]
                c1 = ctrl[i]
                c2 = ctrl[i + 1]
                c3 = ctrl[min(len(ctrl) - 1, i + 2)]
                st = [z]
                for k in range(1, len(c1)):
                    v = _catmull(c0[k], c1[k], c2[k], c3[k], t)
                    lo, hi = min(c1[k], c2[k]), max(c1[k], c2[k])
                    if k in (1, 2, 3, 4, 5):
                        v = max(lo, min(hi, v))
                    st.append(v)
                break
    if not flat_pad:
        st[1] = min(st[1], 0.004)
    st[1] = max(0.0012, st[1])
    st[2] = max(st[1] + 0.0012, st[2])
    st[3] = max(st[2] + 0.0012, st[3])
    st[4] = max(st[3] + 0.0010, st[4])
    st[5] = max(st[4] + 0.0030, st[5])
    return tuple(st)


def _station_ring(st, inset=0.0):
    z, xp, xci, xco, xtop, xlip, yk, ych, ysh, yd = st
    s = 1.0 - inset
    xp, xci, xco, xtop, xlip = xp * s, xci * s, xco * s, xtop * s, xlip * s
    dy = inset * 0.06
    yk += dy
    ysh -= dy
    yd -= dy
    lip_h = max(0.006, 0.016 * min(1.0, (z + 0.560) / 0.080))
    # 4 smooth spanwise V-bottom strips prevent diagonal faceting on twisted bow quads
    stbd = [(xp + (xci - xp) * (k / 4.0), yk + (ych - yk) * (k / 4.0), z) for k in range(4)]
    stbd.extend([
        (xci, ych, z),
        (xco, ych + 0.003, z),
        (xtop, ysh - lip_h, z),
        (xlip, ysh - lip_h + 0.002, z),
        (xlip, ysh, z),
        (xtop - 0.004, ysh + 0.002, z),
        (xtop * 0.52, yd, z),
    ])
    center = [(0.0, yd + 0.0015, z)]
    port = [(-p[0], p[1], p[2]) for p in reversed(stbd)]
    return stbd + center + port


# ---------------------------------------------------------------------------
# Extra Materials Specific to Degz Kemi
# ---------------------------------------------------------------------------
def _make_coiled_tether():
    mat = bpy.data.materials.new("Tether_YellowCoiled")
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    nt.links.new(bsdf.outputs['BSDF'], out.inputs['Surface'])
    tc = nt.nodes.new('ShaderNodeTexCoord')
    wv = nt.nodes.new('ShaderNodeTexWave')
    wv.wave_type = 'BANDS'
    wv.bands_direction = 'Z'
    wv.wave_profile = 'SIN'
    wv.inputs['Scale'].default_value = 92.0
    nt.links.new(tc.outputs['Object'], wv.inputs['Vector'])
    mc = nt.nodes.new('ShaderNodeMix')
    mc.data_type = 'RGBA'
    mc.inputs[6].default_value = (0.36, 0.22, 0.008, 1.0)
    mc.inputs[7].default_value = (0.90, 0.62, 0.015, 1.0)
    nt.links.new(wv.outputs['Fac'], mc.inputs['Factor'])
    nt.links.new(mc.outputs[2], bsdf.inputs['Base Color'])
    rc._set_inp(bsdf, 'Roughness', 0.42)
    rc._set_inp(bsdf, 'Coat Weight', 0.18)
    bmp = nt.nodes.new('ShaderNodeBump')
    bmp.inputs['Strength'].default_value = 0.28
    bmp.inputs['Distance'].default_value = 0.0012
    nt.links.new(wv.outputs['Fac'], bmp.inputs['Height'])
    nt.links.new(bmp.outputs['Normal'], bsdf.inputs['Normal'])
    return mat


def _add_kemi_materials(mats, livery="black"):
    if livery == "crimson":
        hull_rgb = (0.28, 0.012, 0.016)
        hatch_rgb = (0.003, 0.0035, 0.0045)
    elif livery == "orange":
        hull_rgb = (0.72, 0.14, 0.012)
        hatch_rgb = (0.003, 0.0035, 0.0045)
    else:
        hull_rgb = (0.0015, 0.0018, 0.0024)
        hatch_rgb = (0.0022, 0.0026, 0.0034)

    mats["kemi_hull"] = rc.make_pbr(
        f"Kemi_Hull_{livery.capitalize()}", hull_rgb,
        metallic=0.0, roughness=0.22, coat=0.58, coat_rough=0.055,
        noise_scale=680.0, bump_strength=0.006, rough_var=0.020,
        bevel_r=0.0010, ao_dist=0.022, ao_strength=0.45,
    )
    mats["kemi_hatch"] = rc.make_pbr(
        f"Kemi_Hatch_{livery.capitalize()}", hatch_rgb,
        metallic=0.0, roughness=0.19, coat=0.68, coat_rough=0.045,
        noise_scale=720.0, bump_strength=0.005, rough_var=0.016,
        bevel_r=0.0008, ao_dist=0.018, ao_strength=0.45,
    )
    for mk in ("kemi_hull", "kemi_hatch"):
        for n in mats[mk].node_tree.nodes:
            if n.type == 'BSDF_PRINCIPLED':
                rc._set_inp(n, 'Specular IOR Level', 0.36)

    mats["kemi_deck"] = rc.make_pbr(
        "Kemi_Deck_SatinBlack", (0.009, 0.011, 0.014),
        metallic=0.02, roughness=0.38, coat=0.20, coat_rough=0.16,
        noise_scale=950.0, bump_strength=0.022, rough_var=0.04,
        bevel_r=0.0006, ao_dist=0.020, ao_strength=0.48,
    )
    mats["kemi_arch"] = rc.make_pbr(
        "Kemi_Arch_BrushedSS316", (0.50, 0.52, 0.55),
        metallic=0.96, roughness=0.24, coat=0.06, coat_rough=0.16,
        noise_scale=1200.0, bump_strength=0.026, rough_var=0.050,
        bevel_r=0.0004, ao_dist=0.016, ao_strength=0.38,
    )
    mats["kemi_acetal"] = rc.make_pbr(
        "Kemi_Waterjet_POMBlack", (0.014, 0.016, 0.020),
        metallic=0.04, roughness=0.26, coat=0.34, coat_rough=0.12,
        noise_scale=880.0, bump_strength=0.014, rough_var=0.028,
        bevel_r=0.0006, ao_dist=0.016, ao_strength=0.45,
    )
    mats["tether_coil"] = _make_coiled_tether()
    mats["tether_line"] = rc.make_pbr(
        "Tether_YellowLine", (0.86, 0.56, 0.015),
        roughness=0.40, coat=0.15, bevel_r=0.0, ao_strength=0.25,
    )
    mats["led_green_bright"] = rc.make_pbr(
        "LED_RecoveryGreen", (0.02, 0.92, 0.30),
        roughness=0.10, emission=(0.04, 1.0, 0.34), emission_strength=6.5, bevel_r=0.0,
    )
    mats["lock_strap"] = rc.make_pbr(
        "LockStrap_HiVis", (0.94, 0.72, 0.04),
        roughness=0.52, coat=0.08,
        noise_scale=1100.0, bump_strength=0.028, bevel_r=0.0005,
    )
    mats["piezo_ceramic"] = rc.make_pbr(
        "PiezoCeramic_Copper", (0.76, 0.42, 0.16),
        metallic=0.82, roughness=0.22, coat=0.28, coat_rough=0.10,
        bevel_r=0.0002, ao_strength=0.25,
    )


# ---------------------------------------------------------------------------
# Hull, Deck & 3 Chunky Raised Fast-Access Hatches
# ---------------------------------------------------------------------------
def _build_hull_and_deck(mats, col, root, flat_pad=True):
    bow_z = [-0.550 + (0.365 * i / 24.0) for i in range(25)]
    mid_z = [-0.145, -0.090, -0.030, 0.040, 0.120, 0.200, 0.280, 0.360, 0.440, 0.500, 0.546]
    rings = [_station_ring((-0.555, 0.0008, 0.0014, 0.0020, 0.0025, 0.0040, 0.105, 0.107, 0.116, 0.117))]
    for z in bow_z + mid_z:
        rings.append(_station_ring(_sample_hull_station(z, flat_pad=flat_pad)))
    st_end = _sample_hull_station(0.546, flat_pad=flat_pad)
    rings.append(_station_ring((0.550,) + st_end[1:], inset=0.014))

    hull = rc.create_loft_solid("Kemi_Hull", rings, mats["kemi_hull"], col, parent=root, angle_deg=32.0)

    # Continuous overhanging rear transom gunwale flange
    rc.create_box("Kemi_TransomLip", (0.416, 0.016, 0.018), (0.0, 0.102, 0.555),
                  mats["kemi_hull"], col, bevel=0.003, segs=3, parent=root)

    # Satin-black deck coaming skin
    z_samples = [-0.530, -0.490, -0.440, -0.370, -0.290, -0.210, -0.175, 0.530]
    deck_pts = [(_sample_hull_station(z, flat_pad=flat_pad)[4] - 0.010, z) for z in z_samples]
    deck_pts += [(-_sample_hull_station(z, flat_pad=flat_pad)[4] + 0.010, z) for z in reversed(z_samples)]
    rc.create_2d_plate("Kemi_DeckSkin", rc.round_poly_2d(deck_pts, 0.008, 4), [],
                       0.005, 0.0012, 'XZ', 0.113, mats["kemi_deck"], col, parent=root)

    # 3 Chunky Full-Width Raised Glossy Black Hatches (matching kemi_5 close-up: ~18 mm proud!)
    # 1) Bow triangular hatch (z ∈ [-0.514, -0.195])
    bow_h_z = [-0.510, -0.470, -0.410, -0.340, -0.265, -0.195]
    bh_pts = [(max(0.012, _sample_hull_station(z, flat_pad=flat_pad)[4] - 0.016), z) for z in bow_h_z]
    bh_pts += [(-max(0.012, _sample_hull_station(z, flat_pad=flat_pad)[4] - 0.016), z) for z in reversed(bow_h_z)]
    bh_poly = rc.round_poly_2d(bh_pts, 0.014, 5)
    rc.create_2d_plate("Hatch_Bow_Gasket", bh_poly, [], 0.006, 0.0015, 'XZ', 0.118, mats["rubber"], col, parent=root)
    rc.create_2d_plate("Hatch_Bow_Lid", bh_poly, [], 0.016, 0.0052, 'XZ', 0.128, mats["kemi_hatch"], col, parent=root, bevel_res=3)

    # 2) Mid cargo hatch (20 L / 8 kg bay, z ∈ [-0.180, +0.180])
    mh_poly = rc.round_poly_2d([(-0.174, -0.180), (0.174, -0.180), (0.174, 0.180), (-0.174, 0.180)], 0.016, 5)
    rc.create_2d_plate("Hatch_Mid_Gasket", mh_poly, [], 0.006, 0.0015, 'XZ', 0.117, mats["rubber"], col, parent=root)
    rc.create_2d_plate("Hatch_Mid_Lid", mh_poly, [], 0.016, 0.0052, 'XZ', 0.127, mats["kemi_hatch"], col, parent=root, bevel_res=3)

    # 3) Aft electronics/battery hatch (full-width; arch bolts onto its outer rim! z ∈ [+0.195, +0.520])
    ah_poly = rc.round_poly_2d([(-0.174, 0.195), (0.174, 0.195), (0.174, 0.520), (-0.174, 0.520)], 0.016, 5)
    rc.create_2d_plate("Hatch_Aft_Gasket", ah_poly, [], 0.006, 0.0015, 'XZ', 0.115, mats["rubber"], col, parent=root)
    rc.create_2d_plate("Hatch_Aft_Lid", ah_poly, [], 0.016, 0.0052, 'XZ', 0.125, mats["kemi_hatch"], col, parent=root, bevel_res=3)
    return hull


def _add_marine_latch_and_cords(name, hatch_edge_g, side_normal_xz, hull_eye_g, mats, col, root):
    """Chunky ~54 mm 316 stainless over-center toggle latch + twin black paracord loops (exact kemi_5!)."""
    dx, dz = Vector((side_normal_xz[0], 0.0, side_normal_xz[1])).normalized().xz
    yaw = math.degrees(math.atan2(dx, dz))
    piv = rc.add_empty(name, hatch_edge_g, (0.0, yaw, 0.0), 0.015, col, parent=root, display_type='PLAIN_AXES')
    # Base bracket riveted onto top of glossy hatch lid
    for o in [
        rc.create_box(f"{name}_Base", (0.026, 0.0045, 0.042), (0.0, 0.0022, -0.028), mats["steel"], col, bevel=0.0012),
        rc.create_box(f"{name}_EarL", (0.0038, 0.011, 0.018), (-0.011, 0.0075, -0.018), mats["steel"], col, bevel=0.0008),
        rc.create_box(f"{name}_EarR", (0.0038, 0.011, 0.018), ( 0.011, 0.0075, -0.018), mats["steel"], col, bevel=0.0008),
        rc.create_box(f"{name}_Lever", (0.017, 0.0065, 0.044), (0.0, 0.011, -0.028), mats["steel"], col, rot_deg_g=(10.0, 0.0, 0.0), bevel=0.0018),
        rc.create_cyl(f"{name}_Pin", 0.0028, 0.026, (0.0, 0.0095, -0.014), (1, 0, 0), mats["steel"], col, 12),
        rc.create_cable(f"{name}_Bail", [
            (-0.0085, 0.0095, -0.012), (-0.0085, 0.006, 0.010), (0.0, 0.003, 0.018),
            ( 0.0085, 0.006, 0.010), ( 0.0085, 0.0095, -0.012),
        ], 0.0018, mats["steel"], col, bevel_res=4, res_u=10),
    ]:
        o.parent = piv

    # Stainless padeye mounted on glossy vertical hull side below the gunwale lip
    ex, ey, ez = hull_eye_g
    rc.create_box(f"{name}_EyePlate", (0.004, 0.014, 0.020), (ex, ey, ez),
                  mats["steel"], col, rot_deg_g=(0.0, yaw - 90.0, 0.0), bevel=0.001, parent=root)
    rc.create_cyl(f"{name}_EyeLoop", 0.0048, 0.0036, (ex + dx * 0.006, ey, ez + dz * 0.006),
                  (0, 0, 1) if abs(dx) > 0.5 else (1, 0, 0), mats["steel"], col, 12, parent=root)

    # Double parallel black paracord tension strands looping over the overhanging gunwale lip (exact kemi_5!)
    hx, hy, hz = hatch_edge_g
    bx, by, bz = hx + dx * 0.016, hy + 0.002, hz + dz * 0.016
    tx_v, tz_v = -dz, dx
    for ci, off in enumerate((-0.0045, 0.0045)):
        rc.create_cable(f"{name}_Cord_{ci}", [
            (bx + tx_v * off * 0.5, by, bz + tz_v * off * 0.5),
            (hx + dx * 0.042 + tx_v * off, hy - 0.014, hz + dz * 0.042 + tz_v * off),
            (ex + dx * 0.024 + tx_v * off, 0.5 * (hy + ey), ez + dz * 0.024 + tz_v * off),
            (ex + dx * 0.007 + tx_v * off * 0.4, ey, ez + dz * 0.007 + tz_v * off * 0.4),
        ], 0.0019, mats["rubber"], col, parent=root, bevel_res=4, res_u=10)


def _add_padeye(name, pos_g, normal_g, mats, col, root):
    n = Vector(normal_g).normalized()
    rc.create_cyl(f"{name}_Plate", 0.0075, 0.0032, pos_g, normal_g, mats["steel"], col, 16, bevel=0.0008, parent=root)
    p2 = (pos_g[0] + n.x * 0.006, pos_g[1] + n.y * 0.006, pos_g[2] + n.z * 0.006)
    rc.create_cyl(f"{name}_Loop", 0.0042, 0.0028, p2, (0, 0, 1) if abs(n.x) > 0.5 else (1, 0, 0), mats["steel"], col, 12, parent=root)


def _build_latches_and_hardware(mats, col, root, flat_pad=True):
    for side, tag in [(-1.0, "L"), (1.0, "R")]:
        # Bow hatch: 1 chunky latch per side (z = -0.340) + fwd bow padeye
        st_b = _sample_hull_station(-0.340, flat_pad=flat_pad)
        _add_marine_latch_and_cords(
            f"Latch_Bow_{tag}",
            (side * (st_b[4] - 0.018), 0.136, -0.340),
            (side * 0.88, -0.47),
            (side * (st_b[4] + 0.001), 0.056, -0.340),
            mats, col, root,
        )
        # Mid cargo hatch: 2 chunky latches per side (z = -0.095, +0.105)
        for li, z in enumerate([-0.095, 0.105]):
            _add_marine_latch_and_cords(
                f"Latch_Mid_{tag}_{li}",
                (side * 0.172, 0.135, z),
                (side, 0.0),
                (side * 0.191, 0.052, z),
                mats, col, root,
            )
        # Aft hatch: 1 chunky latch per side cleanly AHEAD of arch base leading edge (z_fwd=0.265, exact kemi_5!)
        _add_marine_latch_and_cords(
            f"Latch_Aft_{tag}",
            (side * 0.172, 0.133, 0.228),
            (side, 0.0),
            (side * 0.191, 0.050, 0.228),
            mats, col, root,
        )
        # Small forward bow cheek padeye
        st_f = _sample_hull_station(-0.460, flat_pad=flat_pad)
        _add_padeye(f"Padeye_Bow_{tag}", (side * (st_f[4] + 0.001), 0.072, -0.460), (side * 0.86, 0.0, -0.50), mats, col, root)

    # Bow towing eye under forefoot tip & transom lanyard padeye above jet/blanking plate
    _add_padeye("Padeye_BowTow", (0.0, 0.062, -0.526), (0.0, -0.45, -0.89), mats, col, root)
    _add_padeye("Padeye_Transom", (0.0, 0.036, 0.551), (0.0, 0.0, 1.0), mats, col, root)


# ---------------------------------------------------------------------------
# Hull-Mounted Modular Underwater Sensors (DVL-A50 & Multibeam/Ping360 Sonar)
# ---------------------------------------------------------------------------
def _build_hull_sensors(mats, col, root):
    """Flush keel-mounted DVL-A50 4-beam Janus puck & streamlined hydrodynamic sonar pod."""
    # 1) Sensor_DVL_Pod: Flush 4-beam DVL-A50 transducer puck (Ø64 x 18 mm) at keel z = -0.140
    dvl_piv = rc.add_empty("Sensor_DVL_Pod", (0.0, -0.095, -0.140), (0.0, 0.0, 0.0),
                           0.032, col, parent=root, display_type='PLAIN_AXES')
    dvl_parts = [
        # Upper beveled fairing skirt extending up into deep-V hull bottom (zero floating gap!)
        rc.create_lathe("DVL_FairingSkirt", [
            (0.0, 0.022), (0.0330, 0.022), (0.0345, 0.010),
            (0.0385, -0.001), (0.0380, -0.003), (0.0320, -0.003), (0.0, -0.003),
        ], (0.0, 0.0, 0.0), (0, 1, 0), 40, mats["kemi_acetal"], col, closed_profile=False),
        # Stainless mounting flange ring flush at keel apex (y_world ~ -0.098)
        rc.create_lathe("DVL_MountFlange", [
            (0.0310, -0.0020), (0.0380, -0.0020), (0.0380, -0.0050),
            (0.0368, -0.0058), (0.0310, -0.0058),
        ], (0.0, 0.0, 0.0), (0, 1, 0), 40, mats["steel"], col, closed_profile=True),
        # Main Ø64 x 18 mm dark anodized DVL puck body (y_local = +0.002..-0.016)
        rc.create_lathe("DVL_Body", [
            (0.0, 0.002), (0.0320, 0.002), (0.0320, -0.0138),
            (0.0298, -0.0160), (0.0245, -0.0160), (0.0238, -0.0152), (0.0, -0.0152),
        ], (0.0, 0.0, 0.0), (0, 1, 0), 44, mats["alu_dark"], col, closed_profile=False),
        # Central stainless temperature/pressure calibration port
        rc.create_cyl("DVL_CenterPort", 0.0044, 0.0026, (0.0, -0.0158, 0.0), (0, 1, 0),
                      mats["steel"], col, 18, bevel=0.0005),
    ]
    for bi in range(4):
        a = math.radians(45.0 + bi * 90.0)
        dvl_parts.append(rc.add_bolt(
            f"Bolt_DVL_{bi}", (0.0348 * math.cos(a), -0.0058, 0.0348 * math.sin(a)),
            (0, -1, 0), 0.0024, mats["steel"], col,
        ))
    # 4 Janus acoustic transducer faces angled 22.5 deg outward from straight down (-Y)
    tilt = math.radians(22.5)
    st, ct = math.sin(tilt), math.cos(tilt)
    for ti in range(4):
        a = math.radians(45.0 + ti * 90.0)
        ca, sa = math.cos(a), math.sin(a)
        ax = (st * ca, -ct, st * sa)
        bx, by, bz = 0.0178 * ca, -0.0145, 0.0178 * sa
        dvl_parts.extend([
            rc.create_cyl(
                f"DVL_Bezel_{ti}", 0.0082, 0.0046,
                (bx + ax[0] * 0.0008, by + ax[1] * 0.0008, bz + ax[2] * 0.0008),
                ax, mats["alu_silver"], col, 24, bevel=0.0006,
            ),
            rc.create_cyl(
                f"DVL_GoldRing_{ti}", 0.0073, 0.0014,
                (bx + ax[0] * 0.0028, by + ax[1] * 0.0028, bz + ax[2] * 0.0028),
                ax, mats["gold"], col, 24, bevel=0.0003,
            ),
            rc.create_cyl(
                f"DVL_Piezo_{ti}", 0.0065, 0.0016,
                (bx + ax[0] * 0.0033, by + ax[1] * 0.0033, bz + ax[2] * 0.0033),
                ax, mats["piezo_ceramic"], col, 24, bevel=0.0003,
            ),
        ])
    for o in dvl_parts:
        o.parent = dvl_piv

    # 2) Sensor_Sonar_Pod: Streamlined 48 x 24 x 106 mm teardrop fairing at keel z = -0.265
    son_piv = rc.add_empty("Sensor_Sonar_Pod", (0.0, -0.090, -0.265), (0.0, 0.0, 0.0),
                           0.032, col, parent=root, display_type='PLAIN_AXES')
    # Hydrodynamic teardrop loft (top y_local=+0.014 embeds cleanly inside curved V-hull, belly at -0.024)
    # (z_local, half_w, y_bot, y_top)
    son_stations = [
        (-0.0530, 0.0040, -0.0120, 0.0130),
        (-0.0480, 0.0135, -0.0185, 0.0140),
        (-0.0400, 0.0205, -0.0225, 0.0145),
        (-0.0280, 0.0238, -0.0240, 0.0145),
        (-0.0140, 0.0240, -0.0240, 0.0145),
        ( 0.0040, 0.0230, -0.0240, 0.0145),
        ( 0.0220, 0.0205, -0.0240, 0.0145),
        ( 0.0360, 0.0160, -0.0225, 0.0145),
        ( 0.0460, 0.0102, -0.0185, 0.0140),
        ( 0.0530, 0.0036, -0.0125, 0.0130),
    ]
    son_rings = []
    for (zl, hw, yb, yt_s) in son_stations:
        ym = yb + 0.0055
        yw = yb + 0.0140
        son_rings.append([
            ( 0.0,      yb,   zl),
            ( hw * 0.72, yb,  zl),
            ( hw,        ym,  zl),
            ( hw * 0.96, yw,  zl),
            ( hw * 0.78, yt_s, zl),
            ( 0.0,       yt_s, zl),
            (-hw * 0.78, yt_s, zl),
            (-hw * 0.96, yw,  zl),
            (-hw,        ym,  zl),
            (-hw * 0.72, yb,  zl),
        ])
    son_parts = [
        rc.create_loft_solid("Sonar_Fairing", son_rings, mats["kemi_acetal"], col, angle_deg=36.0),
        # Recessed underside acoustic window bezel & flush Gold_Contact transducer strip
        rc.create_box("Sonar_WindowBezel", (0.023, 0.0026, 0.070), (0.0, -0.0234, -0.002),
                      mats["alu_dark"], col, bevel=0.0006),
        rc.create_box("Sonar_AcousticWindow", (0.017, 0.0020, 0.062), (0.0, -0.0243, -0.002),
                      mats["gold"], col, bevel=0.0004),
        # Forward & aft stainless mounting studs with silver washers
        rc.add_bolt("Sonar_Stud_Fwd", (0.0, -0.0218, -0.041), (0, -1, 0), 0.0028,
                    mats["steel"], col, washer_mat=mats["alu_silver"]),
        rc.add_bolt("Sonar_Stud_Aft", (0.0, -0.0218,  0.039), (0, -1, 0), 0.0028,
                    mats["steel"], col, washer_mat=mats["alu_silver"]),
    ]
    for o in son_parts:
        o.parent = son_piv


# ---------------------------------------------------------------------------
# Iconic AFT-RAKED (Swept-Back) Brushed Stainless A-Frame Arch & Optics!
# ---------------------------------------------------------------------------
def _build_arch_and_optics(mats, col, root, include_bow_cam=True):
    """Exact aft-raked (swept toward stern +Z!) Degz Kemi arch with 2 cutouts, Ø60 turret,
    Ø56 round spotlights, 110x32 vertical LED bars, stub antenna & 3 cables per upright."""
    y_base = 0.132          # sits squarely on Hatch_Aft top outer rim
    h_arch = 0.293          # y_top = 0.425 (+ stub antenna 0.465 -> total H = 570 mm!)
    x_base = 0.156
    x_top = 0.144
    tilt_rad = math.atan2(x_base - x_top, h_arch)
    tilt_deg = math.degrees(tilt_rad)
    h_plate = h_arch / math.cos(tilt_rad)

    # SWEPT BACKWARD (+Z = stern)! Leading edge ~28 deg aft rake, trailing edge ~7 deg aft rake!
    def z_fwd(t): return 0.268 + (0.418 - 0.268) * t
    def z_aft(t): return 0.476 + (0.512 - 0.476) * t

    outer_leg = rc.round_poly_2d([
        (z_fwd(0.0), 0.0), (z_aft(0.0), 0.0),
        (z_aft(1.0), h_plate), (z_fwd(1.0), h_plate),
    ], 0.005, 4)

    def trap_hole(t0, t1, s0, s1, r=0.008):
        pts = [
            (z_fwd(t0) + (z_aft(t0) - z_fwd(t0)) * s0, t0 * h_plate),
            (z_fwd(t0) + (z_aft(t0) - z_fwd(t0)) * s1, t0 * h_plate),
            (z_fwd(t1) + (z_aft(t1) - z_fwd(t1)) * s1, t1 * h_plate),
            (z_fwd(t1) + (z_aft(t1) - z_fwd(t1)) * s0, t1 * h_plate),
        ]
        return rc.round_poly_2d(pts, r, 4)

    # EXACT 2 weight-relief cutouts per upright (from full-res kemi_5 photo!)
    leg_holes = [
        trap_hole(0.11, 0.44, 0.18, 0.78, 0.009),
        trap_hole(0.55, 0.90, 0.22, 0.78, 0.007),
    ]

    yt = y_base + h_arch
    zc = 0.440

    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        piv = rc.add_empty(f"ArchLegPiv_{tag}", (side * x_base, y_base, 0.0),
                           (0.0, 0.0, side * tilt_deg), 0.03, col, parent=root, display_type='PLAIN_AXES')
        leg = rc.create_2d_plate(f"Arch_Leg_{tag}", outer_leg, leg_holes, 0.0045, 0.0009,
                                 'YZ', 0.0, mats["kemi_arch"], col, parent=None)
        leg.parent = piv

        # Slim inward-folded bottom mounting flange + 4 stainless rivets/bolts on Hatch_Aft
        rc.create_box(f"Arch_Foot_{tag}", (0.020, 0.0045, 0.208),
                      (side * (x_base - 0.008), y_base + 0.002, 0.372),
                      mats["kemi_arch"], col, bevel=0.001, parent=root)
        for bi, bz in enumerate([0.288, 0.344, 0.400, 0.456]):
            rc.add_bolt(f"Bolt_AF_{tag}_{bi}", (side * (x_base - 0.011), y_base + 0.0045, bz),
                        (0, 1, 0), 0.0030, mats["steel"], col, parent=root)

        # Compact upper corner L-bracket joining tilted leg to flat top sheet
        rc.create_box(f"Arch_TopFlange_{tag}", (0.016, 0.0045, 0.088),
                      (side * (x_top - 0.006), yt - 0.003, 0.460),
                      mats["kemi_arch"], col, bevel=0.0009, parent=root)

        # Vertical Multi-Emitter LED Floodlight Bar (110 x 32 x 28 mm, FLUSH on slanted leading edge!)
        tm = 0.50
        ly = y_base + h_arch * tm
        lx = side * (x_base + (x_top - x_base) * tm - 0.002)
        lz = z_fwd(tm) - 0.011
        # +26 deg around +X tilts top BACKWARD (+Z) matching the 28.6 deg aft-raked leading edge!
        lpiv = rc.add_empty(f"VertLED_{tag}", (lx, ly, lz), (26.0, 0.0, 0.0), 0.016, col, parent=root, display_type='PLAIN_AXES')
        for o in [
            rc.create_box(f"VertLED_{tag}_Body", (0.030, 0.108, 0.026), (0.0, 0.0, 0.0), mats["alu_dark"], col, bevel=0.0035),
            rc.create_box(f"VertLED_{tag}_Face", (0.024, 0.098, 0.0035), (0.0, 0.0, -0.0122), mats["alu_silver"], col, bevel=0.0008),
            rc.create_box(f"VertLED_{tag}_Lens", (0.026, 0.102, 0.0025), (0.0, 0.0, -0.0155), mats["acrylic"], col, bevel=0.0008),
            rc.create_box(f"VertLED_{tag}_Brk", (0.005, 0.056, 0.018), (side * 0.013, 0.0, 0.012), mats["kemi_arch"], col, bevel=0.001),
        ]:
            o.parent = lpiv
        for row in range(4):
            for col_i in (-1, 1):
                ey = -0.033 + row * 0.022
                ex = col_i * 0.0062
                cup = rc.create_cyl(f"VertLED_{tag}_E_{row}_{col_i}", 0.0046, 0.0028, (ex, ey, -0.0140), (0, 0, 1), mats["led_white"], col, 14, bevel=0.0005)
                cup.parent = lpiv

        # Round Waterproof Spotlight (Degz Fer-3000, Ø56 mm, scale=1.40, tucked tight in upper corner!)
        sx, sy, sz = side * 0.104, yt - 0.036, 0.422
        rc.create_box(f"SpotYokeTop_{tag}", (0.046, 0.005, 0.018), (sx, yt - 0.004, sz + 0.008), mats["alu_dark"], col, bevel=0.001, parent=root)
        for ox in (-0.024, 0.024):
            rc.create_box(f"SpotYokeArm_{tag}_{ox:+.3f}", (0.0045, 0.034, 0.014), (sx + ox, sy + 0.016, sz + 0.008), mats["alu_dark"], col, bevel=0.0009, parent=root)
        rc.build_lumen_pod(f"SpotLED_{tag}", (sx, sy, sz), (-4.0, 0.0, 0.0), mats, col, root, scale=1.40)

        # Low-profile recessed COLREGs navigation LED pod on outer lower arch base
        rc.create_box(f"NavPod_{tag}", (0.008, 0.010, 0.036),
                      (side * (x_base + 0.004), y_base + 0.022, 0.312),
                      mats["alu_dark"], col, bevel=0.0016, parent=root)
        rc.create_box(f"NavLED_{tag}", (0.003, 0.0048, 0.024),
                      (side * (x_base + 0.008), y_base + 0.022, 0.312),
                      mats["led_green"] if side > 0 else mats["led_red"], col, bevel=0.0006, parent=root)

        # 3 Neat Black Cables visibly routed behind the 2 open arch cutouts (exact kemi_5 photo!)
        # 1) Main turret/hub arching cable down trailing edge
        rc.create_cable(f"Arch_CableMain_{tag}", [
            (side * 0.008, yt + 0.008, zc),
            (side * 0.048, yt + 0.032, zc),
            (side * 0.114, yt + 0.010, zc + 0.004),
            (side * 0.140, yt - 0.016, 0.482),
            (side * 0.148, y_base + 0.130, 0.462),
            (side * 0.151, y_base + 0.002, 0.432),
        ], 0.0028, mats["rubber"], col, parent=root, bevel_res=5, res_u=16)
        # 2) Round spotlight cable down inner center
        rc.create_cable(f"Arch_CableSpot_{tag}", [
            (sx + side * 0.012, sy, sz + 0.028),
            (side * 0.140, sy - 0.010, 0.456),
            (side * 0.148, y_base + 0.120, 0.418),
            (side * 0.151, y_base + 0.002, 0.392),
        ], 0.0023, mats["rubber"], col, parent=root, bevel_res=4, res_u=14)
        # 3) Vertical LED bar cable down inner leading side
        rc.create_cable(f"Arch_CableVLED_{tag}", [
            (lx - side * 0.002, ly - 0.018, lz + 0.020),
            (side * 0.148, y_base + 0.110, 0.372),
            (side * 0.151, y_base + 0.002, 0.354),
        ], 0.0022, mats["rubber"], col, parent=root, bevel_res=4, res_u=12)

    # Slim 4 mm flat brushed-stainless top sheet with crisp aft spoiler overhang (exact kemi_5!)
    top_poly = rc.round_poly_2d([
        (-0.152, 0.412), (0.152, 0.412),
        (0.152, 0.548), (0.118, 0.548),
        (0.112, 0.468), (-0.112, 0.468),
        (-0.118, 0.548), (-0.152, 0.548),
    ], 0.004, 3)
    rc.create_2d_plate("Arch_TopBar", top_poly, [], 0.004, 0.0008, 'XZ', yt + 0.001,
                       mats["kemi_arch"], col, parent=root)
    for side in (-1.0, 1.0):
        for bz in (0.432, 0.464, 0.494):
            rc.add_bolt(f"Bolt_AT_{side:+.0f}_{bz:.3f}", (side * 0.144, yt + 0.0032, bz),
                        (0, 1, 0), 0.0026, mats["steel"], col, parent=root)

    # Central Vertical Black Stub Antenna + Hub Cap (exact kemi_5 photo!)
    rc.create_cyl("Turret_TopHub", 0.012, 0.008, (0.0, yt + 0.006, zc), (0, 1, 0), mats["alu_dark"], col, 20, bevel=0.0015, parent=root)
    rc.create_cyl("Stub_AntennaRod", 0.0028, 0.028, (0.0, yt + 0.022, zc), (0, 1, 0), mats["rubber"], col, 14, parent=root)
    rc.create_cyl("Stub_AntennaCap", 0.0072, 0.015, (0.0, yt + 0.036, zc), (0, 1, 0), mats["kemi_acetal"], col, 20, bevel=0.0022, parent=root)

    # Suspended Ø60 x 150 mm Clear Acrylic 300-deg Camera Turret (exact kemi_5 photo!)
    pan_piv = rc.add_empty("CamTurret_Pan", (0.0, yt - 0.002, zc), (0.0, 0.0, 0.0), 0.036, col, parent=root, display_type='ARROWS')
    for o in [
        rc.create_cyl("Turret_UpperCap", 0.032, 0.022, (0.0, -0.011, 0.0), (0, 1, 0), mats["alu_dark"], col, 40, bevel=0.0024),
        rc.create_lathe("Turret_AcrylicTube", [
            (0.0265, -0.132), (0.0295, -0.132), (0.0295, -0.022), (0.0265, -0.022),
        ], (0.0, 0.0, 0.0), (0, 1, 0), 48, mats["acrylic"], col, angle_deg=60),
        rc.create_cyl("Turret_BotFlange", 0.0315, 0.018, (0.0, -0.141, 0.0), (0, 1, 0), mats["kemi_arch"], col, 40, bevel=0.0022),
        rc.create_cyl("Turret_BotRing", 0.0295, 0.005, (0.0, -0.129, 0.0), (0, 1, 0), mats["alu_dark"], col, 40, bevel=0.001),
        rc.create_cyl("Turret_SlipPost", 0.0075, 0.064, (0.0, -0.054, 0.0), (0, 1, 0), mats["alu_silver"], col, 18),
        rc.create_cyl("Turret_InnerDisc", 0.024, 0.006, (0.0, -0.056, 0.0), (0, 1, 0), mats["alu_dark"], col, 32, bevel=0.001),
    ]:
        o.parent = pan_piv
    for ri in range(3):
        a = ri * 2.0 * math.pi / 3.0 + math.pi / 6.0
        rod = rc.create_cyl(f"Turret_TieRod_{ri}", 0.0022, 0.108,
                            (0.021 * math.cos(a), -0.076, 0.021 * math.sin(a)), (0, 1, 0), mats["steel"], col, 12)
        rod.parent = pan_piv
    for bi in range(6):
        a = bi * math.pi / 3.0
        bo = rc.add_bolt(f"Bolt_TB_{bi}", (0.027 * math.cos(a), -0.150, 0.027 * math.sin(a)), (0, -1, 0), 0.0020, mats["steel"], col)
        bo.parent = pan_piv

    bpy.context.view_layer.update()
    tilt_piv = rc.add_empty("CamTurret_Tilt", (0.0, yt - 0.092, zc), (0.0, 0.0, 0.0), 0.020, col, parent=pan_piv, display_type='PLAIN_AXES')
    rc.build_camera_gimbal("Turret_Cam", (0.0, yt - 0.092, zc), mats, col, tilt_piv, tilt_deg=-3.0, scale=0.80)

    # Aft-Facing Stern Winch Deck Camera Pod (mounted cleanly on aft underside of Arch_TopBar, -28 deg pitch!)
    wpiv = rc.add_empty("WinchCam_Pod", (0.0, yt - 0.016, 0.495), (0.0, 0.0, 0.0),
                        0.018, col, parent=root, display_type='PLAIN_AXES')
    wc_bracket = [
        # Transverse CNC bridge beam cleanly aft of Turret_UpperCap (z_local = -0.016)
        rc.create_box("WinchCam_Bridge", (0.084, 0.0048, 0.010), (0.0, 0.0136, -0.016), mats["alu_silver"], col, bevel=0.0010),
        # Routed rubber cable from camera rear up into Arch_TopBar underside
        rc.create_cable("WinchCam_Cable", [
            (0.0, 0.005, -0.010),
            (0.014, 0.008, -0.018),
            (0.036, 0.011, -0.028),
            (0.056, 0.014, -0.044),
        ], 0.0018, mats["rubber"], col, bevel_res=4, res_u=10),
    ]
    for side, tag in [(-1.0, "L"), (1.0, "R")]:
        # Twin forward mounting pads bolted under Arch_TopBar flanking Turret_UpperCap (|x|=0.038 > 0.032)
        wc_bracket.extend([
            rc.create_box(f"WinchCam_MountEar_{tag}", (0.014, 0.0040, 0.024),
                          (side * 0.038, 0.0136, -0.037), mats["alu_dark"], col, bevel=0.0009),
            rc.create_box(f"WinchCam_Cantilever_{tag}", (0.0055, 0.0046, 0.022),
                          (side * 0.038, 0.0136, -0.024), mats["alu_dark"], col, bevel=0.0008),
            rc.add_bolt(f"Bolt_WC_MntBot_{tag}", (side * 0.038, 0.0116, -0.039), (0, -1, 0), 0.0022, mats["steel"], col),
            rc.add_bolt(f"Bolt_WC_MntTop_{tag}", (side * 0.038, 0.0195, -0.039), (0, 1, 0), 0.0022, mats["steel"], col),
            # Twin side yoke arms extending aft from bridge to pivot bosses (open center above tilted body!)
            rc.create_box(f"WinchCam_YokeTop_{tag}", (0.0042, 0.0046, 0.020),
                          (side * 0.0155, 0.0136, -0.006), mats["alu_silver"], col, bevel=0.0008),
            rc.create_box(f"WinchCam_YokeArm_{tag}", (0.0042, 0.0180, 0.009),
                          (side * 0.0155, 0.0058, 0.0), mats["alu_silver"], col, bevel=0.0008),
            rc.add_bolt(f"Bolt_WC_Piv_{tag}", (side * 0.0176, 0.0, 0.0), (side, 0, 0), 0.0020, mats["steel"], col),
        ])
    for o in wc_bracket:
        o.parent = wpiv

    # Tilted waterproof camera head pointing aft (+Z world) and -28 deg downward (Godot -Z forward = aft+down)
    # Note: mathutils Euler 'YXZ' applies Y first then X, so (+28, 180, 0) pitches aft-facing -Z DOWN by 28 deg!
    whead = rc.add_empty("WinchCam_Head", (0.0, 0.0, 0.0), (28.0, 180.0, 0.0),
                         0.014, col, parent=None, display_type='PLAIN_AXES')
    whead.parent = wpiv
    for o in [
        rc.create_box("WinchCam_Body", (0.026, 0.020, 0.022), (0.0, 0.0, 0.0), mats["alu_dark"], col, bevel=0.0025),
        rc.create_box("WinchCam_RearCap", (0.021, 0.015, 0.0028), (0.0, 0.0, 0.0114), mats["alu_silver"], col, bevel=0.0007),
        rc.create_cyl("WinchCam_Barrel", 0.0078, 0.0075, (0.0, 0.0, -0.0135), (0, 0, 1), mats["alu_silver"], col, 26, bevel=0.0008),
        rc.create_cyl("WinchCam_Ring", 0.0082, 0.0018, (0.0, 0.0, -0.0170), (0, 0, 1), mats["alu_red"], col, 26, bevel=0.0004),
        rc.create_cyl("WinchCam_Glass", 0.0064, 0.0018, (0.0, 0.0, -0.0176), (0, 0, 1), mats["lens"], col, 26, bevel=0.0004),
        rc.create_box("WinchCam_Visor", (0.028, 0.0022, 0.011), (0.0, 0.0102, -0.0095), mats["kemi_hull"], col, bevel=0.0005),
        rc.create_box("WinchCam_LED", (0.0026, 0.0016, 0.0014), (-0.0090, 0.0065, -0.0112), mats["led_green"], col, bevel=0.0003),
    ]:
        o.parent = whead

    # Child Empty at lens front oriented with Godot -Z forward pointing aft (+Z) and -28 deg downward
    w_anchor = rc.add_empty("WinchCam_Anchor", (0.0, -0.0094, 0.0177), (28.0, 180.0, 0.0),
                            0.018, col, parent=None, display_type='ARROWS')
    w_anchor.parent = wpiv

    # Compact Optional Modular Fixed Bow Camera (AuxBowCam_Module — toggleable in Godot!)
    rc.create_box("BowCam_MountPad", (0.024, 0.003, 0.018), (0.0, 0.130, -0.494),
                  mats["alu_dark"], col, bevel=0.0008, parent=root)
    if include_bow_cam:
        bpiv = rc.add_empty("AuxBowCam_Module", (0.0, 0.142, -0.498), (-6.0, 0.0, 0.0), 0.014, col, parent=root, display_type='PLAIN_AXES')
        for o in [
            rc.create_box("AuxBowCam_Stem", (0.010, 0.012, 0.010), (0.0, -0.006, 0.003), mats["alu_silver"], col, bevel=0.0012),
            rc.create_box("AuxBowCam_Body", (0.024, 0.018, 0.020), (0.0, 0.004, 0.0), mats["alu_dark"], col, bevel=0.0025),
            rc.create_cyl("AuxBowCam_Barrel", 0.0075, 0.007, (0.0, 0.004, -0.012), (0, 0, 1), mats["alu_silver"], col, 22, bevel=0.0008),
            rc.create_cyl("AuxBowCam_Ring", 0.0078, 0.0016, (0.0, 0.004, -0.015), (0, 0, 1), mats["alu_red"], col, 22),
            rc.create_cyl("AuxBowCam_Glass", 0.0060, 0.0016, (0.0, 0.004, -0.0155), (0, 0, 1), mats["lens"], col, 22),
            rc.create_box("AuxBowCam_Visor", (0.026, 0.002, 0.010), (0.0, 0.013, -0.009), mats["kemi_hull"], col, bevel=0.0005),
        ]:
            o.parent = bpiv
        rc.create_cable("AuxBowCam_Cable", [
            (0.0, 0.145, -0.488), (0.010, 0.140, -0.478), (0.012, 0.132, -0.472),
        ], 0.0015, mats["rubber"], col, parent=root, bevel_res=4, res_u=8)


# ---------------------------------------------------------------------------
# Variant 1: Waterjet Propulsion (Flush Intake + Vectoring Nozzle + Bucket)
# ---------------------------------------------------------------------------
def _build_waterjet(mats, col, root):
    # Flush underside waterjet intake bezel & 5 stainless weed-guard bars (inside flat delta pad)
    rc.create_box("JetIntake_Well", (0.048, 0.003, 0.148), (0.0, -0.0805, 0.376),
                  mats["rubber"], col, rot_deg_g=(1.4, 0.0, 0.0), bevel=0.0008, parent=root)
    for side in (-1.0, 1.0):
        rc.create_box(f"JetIntake_Rail_{side:+.0f}", (0.005, 0.004, 0.156), (side * 0.025, -0.0812, 0.376),
                      mats["kemi_acetal"], col, rot_deg_g=(1.4, 0.0, 0.0), bevel=0.001, parent=root)
    for gi in range(5):
        gx = -0.016 + gi * 0.008
        rc.create_cyl(f"JetIntake_Bar_{gi}", 0.0015, 0.146, (gx, -0.0824, 0.376),
                      (0, -0.024, 1.0), mats["steel"], col, 10, parent=root)
    rc.create_box("Jet_RidePlate", (0.074, 0.004, 0.096), (0.0, -0.0795, 0.502),
                  mats["steel"], col, bevel=0.001, parent=root)

    yj = -0.026
    zt = 0.550
    rc.create_cyl("Jet_Flange", 0.044, 0.010, (0.0, yj, zt + 0.004), (0, 0, 1),
                  mats["kemi_acetal"], col, 40, bevel=0.002, parent=root)
    for bi in range(4):
        a = bi * math.pi * 0.5 + math.pi * 0.25
        rc.add_bolt(f"Bolt_JetF_{bi}", (0.0365 * math.cos(a), yj + 0.0365 * math.sin(a), zt + 0.009),
                    (0, 0, 1), 0.0036, mats["steel"], col, parent=root, washer_mat=mats["alu_silver"])

    rc.create_lathe("Jet_StatorDuct", [
        (0.027, 0.0), (0.035, 0.0), (0.035, 0.034), (0.032, 0.038), (0.026, 0.038), (0.026, 0.0),
    ], (0.0, yj, zt + 0.006), (0, 0, 1), 40, mats["kemi_acetal"], col, parent=root)
    imp_piv = rc.add_empty("Jet_Impeller", (0.0, yj, zt + 0.022), (0, 0, 0), 0.020, col, parent=root)
    hub = rc.create_lathe("Jet_ImpHub", [(0, -0.016), (0.010, -0.016), (0.010, 0.008), (0.004, 0.024), (0, 0.028)],
                          (0, 0, 0), (0, 0, 1), 24, mats["steel"], col, closed_profile=False)
    hub.parent = imp_piv
    for bi in range(3):
        a = bi * 2.0 * math.pi / 3.0
        bl = rc.create_box(f"Jet_ImpBlade_{bi}", (0.0022, 0.015, 0.014),
                           (0.016 * math.cos(a), 0.016 * math.sin(a), 0.0),
                           mats["steel"], col, rot_deg_g=(32.0, 0.0, math.degrees(a) - 90.0), bevel=0.0004)
        bl.parent = imp_piv

    npiv = rc.add_empty("JetNozzle_Steer", (0.0, yj, zt + 0.044), (0, 0, 0), 0.036, col, parent=root, display_type='ARROWS')
    noz = rc.create_lathe("Jet_NozzleCone", [
        (0.0265, -0.008), (0.0335, -0.008), (0.0320, 0.006), (0.0255, 0.052),
        (0.0235, 0.056), (0.0185, 0.056), (0.0185, 0.048), (0.0255, 0.004), (0.0265, -0.008),
    ], (0, 0, 0), (0, 0, 1), 40, mats["kemi_acetal"], col)
    noz.parent = npiv
    for ys in (-1.0, 1.0):
        boss = rc.create_box(f"Jet_PivotBoss_{ys:+.0f}", (0.018, 0.012, 0.022), (0.0, ys * 0.033, 0.0), mats["kemi_acetal"], col, bevel=0.002)
        boss.parent = npiv
        kb = rc.add_bolt(f"Bolt_JetKing_{ys:+.0f}", (0.0, ys * 0.039, 0.0), (0, ys, 0), 0.0032, mats["steel"], col)
        kb.parent = npiv
    horn = rc.create_box("Jet_SteerHorn", (0.026, 0.008, 0.012), (0.036, 0.002, 0.014), mats["alu_silver"], col, bevel=0.0015)
    horn.parent = npiv

    rc.create_cyl("Jet_SteerBoot", 0.0085, 0.018, (0.068, yj + 0.002, zt + 0.008), (0, 0, 1), mats["rubber"], col, 16, bevel=0.002, parent=root)
    rc.create_cyl("Jet_SteerRod", 0.0026, 0.052, (0.058, yj + 0.002, zt + 0.036), (-0.28, 0.0, 0.96), mats["steel"], col, 12, parent=root)

    bpiv = rc.add_empty("Jet_ReverseBucket", (0.0, yj, zt + 0.072), (-42.0, 0.0, 0.0), 0.030, col, parent=root, display_type='ARROWS')
    b_rings = []
    for k in range(5):
        s = k / 4.0
        zc_b = 0.024 + s * 0.022
        r_b = 0.030 - s * 0.003
        ring = [(r_b * math.cos(math.radians(-150.0 + 12.0 * ai)), -r_b * math.sin(math.radians(-150.0 + 12.0 * ai)), zc_b) for ai in range(11)]
        ring += [((r_b - 0.004) * math.cos(math.radians(-150.0 + 12.0 * ai)), -(r_b - 0.004) * math.sin(math.radians(-150.0 + 12.0 * ai)), zc_b) for ai in range(10, -1, -1)]
        b_rings.append(ring)
    scoop = rc.create_loft_solid("Jet_BucketScoop", b_rings, mats["alu_titanium"], col, angle_deg=35)
    scoop.parent = bpiv
    for side in (-1.0, 1.0):
        arm = rc.create_box(f"Jet_BucketArm_{side:+.0f}", (0.0045, 0.012, 0.044), (side * 0.032, 0.010, 0.016), mats["kemi_arch"], col, rot_deg_g=(-18.0, 0.0, 0.0), bevel=0.001)
        arm.parent = bpiv
        pin = rc.create_cyl(f"Jet_BucketPin_{side:+.0f}", 0.0032, 0.009, (side * 0.035, 0.0, 0.0), (1, 0, 0), mats["steel"], col, 12)
        pin.parent = bpiv

    clev_loc = (-0.035, 0.016, 0.026)
    clev = rc.create_box("Jet_RevClevis", (0.008, 0.009, 0.009), clev_loc, mats["alu_silver"], col, bevel=0.0012)
    clev.parent = bpiv
    ang_r = math.radians(-42.0)
    cy_w = yj + clev_loc[1] * math.cos(ang_r) - clev_loc[2] * math.sin(ang_r)
    cz_w = (zt + 0.072) + clev_loc[1] * math.sin(ang_r) + clev_loc[2] * math.cos(ang_r)
    p_boot = Vector((-0.066, yj + 0.030, zt + 0.012))
    p_clev = Vector((clev_loc[0], cy_w, cz_w))
    rc.create_cyl("Jet_RevBoot", 0.0085, 0.018, (-0.066, yj + 0.030, zt + 0.008), (0, 0, 1), mats["rubber"], col, 16, bevel=0.002, parent=root)
    dv = p_clev - p_boot
    rc.create_cyl("Jet_RevRod", 0.0025, dv.length, tuple(0.5 * (p_boot + p_clev)), tuple(dv.normalized()), mats["steel"], col, 12, parent=root)


# ---------------------------------------------------------------------------
# Variant 2: Dual Real Degz UTRAS Transom Thrusters
# ---------------------------------------------------------------------------
def _build_transom_blank(mats, col, root):
    rc.create_cyl("Transom_BlankPlate", 0.034, 0.006, (0.0, -0.026, 0.552), (0, 0, 1),
                  mats["alu_dark"], col, 32, bevel=0.0015, parent=root)
    for bi in range(4):
        a = bi * math.pi * 0.5 + math.pi * 0.25
        rc.add_bolt(f"Bolt_TB_{bi}", (0.026 * math.cos(a), -0.026 + 0.026 * math.sin(a), 0.555),
                    (0, 0, 1), 0.0030, mats["steel"], col, parent=root)


def _build_dual_utras_transom(mats, col, root, utras_dir):
    _build_transom_blank(mats, col, root)
    skeg = rc.round_poly_2d([(0.34, -0.081), (0.52, -0.078), (0.52, -0.102), (0.40, -0.098)], 0.004, 3)
    rc.create_2d_plate("Keel_TrackSkeg", skeg, [], 0.004, 0.001, 'YZ', 0.0, mats["steel"], col, parent=root)

    uc = rc.load_utras_cache(utras_dir, mats)
    pad_y, pad_zc = uc["pad_y"], uc["pad_zc"]
    pad_w = max(0.042, uc.get("pad_w", 0.033) + 0.008)
    pad_l = max(0.064, uc.get("pad_l", 0.058) + 0.006)

    for tag, side, sdir in [("M1_R", 1.0, 1), ("M2_L", -1.0, -1)]:
        tx, ty, tz = side * 0.128, -0.095, 0.630
        y_pad = ty + pad_y
        z_pad = tz + pad_zc
        em = rc.add_empty(f"Mount_{tag}", (tx, ty, tz), (0.0, 0.0, 0.0), 0.048, col, parent=root)

        rc.create_box(f"Utras_Plate_{tag}", (0.052, 0.070, 0.008), (tx, 0.012, 0.553),
                      mats["alu_dark"], col, bevel=0.002, parent=root)
        for ox in (-0.018, 0.018):
            for oy in (-0.025, 0.025):
                rc.add_bolt(f"Bolt_UP_{tag}_{ox:+.3f}_{oy:+.3f}", (tx + ox, 0.012 + oy, 0.557),
                            (0, 0, 1), 0.0032, mats["steel"], col, parent=root, washer_mat=mats["alu_silver"])

        arm_poly = rc.round_poly_2d([
            (0.555, -0.014), (0.555, 0.036), (0.585, 0.032),
            (z_pad + 0.020, y_pad + 0.008), (z_pad - 0.020, y_pad + 0.008),
            (0.576, -0.014),
        ], 0.006, 4)
        rc.create_2d_plate(f"Utras_DropArm_{tag}", arm_poly,
                           [rc.circle_2d(0.588, 0.002, 0.008, 18)],
                           0.016, 0.0022, 'YZ', tx, mats["kemi_arch"], col, parent=root)

        rc.create_box(f"Utras_Pad_{tag}", (pad_w, 0.008, pad_l), (tx, y_pad + 0.004, z_pad),
                      mats["alu_dark"], col, bevel=0.002, parent=root)
        for ox in (-0.014, 0.014):
            for oz in (-0.018, 0.018):
                rc.add_bolt(f"Bolt_UM_{tag}_{ox:+.3f}_{oz:+.3f}", (tx + ox, y_pad + 0.008, z_pad + oz),
                            (0, 1, 0), 0.0032, mats["steel"], col, parent=root, washer_mat=mats["alu_red"])

        rc.add_penetrator(f"Pen_{tag}", (tx, 0.068, 0.551), (0, 0, 1), mats, col, root, scale=1.0, silver=True)
        rc.create_cable(f"Cable_{tag}", [
            (tx, 0.068, 0.576), (tx, 0.048, 0.618), (tx + side * 0.015, -0.012, 0.648), (tx, y_pad + 0.004, z_pad + 0.024),
        ], 0.0044, mats["rubber"], col, parent=root, bevel_res=5, res_u=14)

        rc.spawn_thruster(tag, em, sdir, uc, col)


# ---------------------------------------------------------------------------
# Shared Winch & USBL Helpers (Faz 5 Tender & Carrier)
# ---------------------------------------------------------------------------
def _build_winch_unit(name, pos_g, drum_r, drum_l, mats, col, root):
    px, py, pz = pos_g
    for side in (-1.0, 1.0):
        rc.create_box(f"{name}_Cheek_{side:+.0f}", (0.008, drum_r * 2.1, drum_r * 2.2),
                      (px + side * (drum_l * 0.5 + 0.008), py - drum_r * 0.15, pz),
                      mats["alu_dark"], col, bevel=0.002, parent=root)
        rc.create_cyl(f"{name}_Flange_{side:+.0f}", drum_r + 0.010, 0.005,
                      (px + side * (drum_l * 0.5), py, pz), (1, 0, 0), mats["kemi_arch"], col, 32, bevel=0.0012, parent=root)
    dpiv = rc.add_empty("Carrier_Winch_Drum", (px, py, pz), (0, 0, 0), 0.032, col, parent=root, display_type='ARROWS')
    drum = rc.create_cyl(f"{name}_Coils", drum_r, drum_l - 0.004, (0, 0, 0), (1, 0, 0), mats["tether_coil"], col, 36, bevel=0.003)
    drum.parent = dpiv
    rc.create_cyl(f"{name}_Gearbox", drum_r * 0.62, 0.026, (px - drum_l * 0.5 - 0.023, py, pz), (1, 0, 0), mats["alu_silver"], col, 24, bevel=0.002, parent=root)
    rc.create_cyl(f"{name}_Motor", drum_r * 0.54, 0.040, (px - drum_l * 0.5 - 0.054, py, pz), (1, 0, 0), mats["alu_dark"], col, 24, bevel=0.002, parent=root)
    rc.create_cyl(f"{name}_EndCap", 0.011, 0.012, (px + drum_l * 0.5 + 0.015, py, pz), (1, 0, 0), mats["alu_red"], col, 18, parent=root)
    return dpiv


def _build_usbl_pole(pos_top_g, y_bot, mats, col, root):
    px, yt, pz = pos_top_g
    rc.create_box("USBL_Clamp", (0.024, 0.022, 0.024), (px, yt, pz), mats["alu_dark"], col, bevel=0.002, parent=root)
    rc.create_cyl("USBL_Pole", 0.006, yt - y_bot, (px, 0.5 * (yt + y_bot), pz), (0, 1, 0), mats["steel"], col, 16, parent=root)
    rc.create_cyl("USBL_Head", 0.016, 0.032, (px, y_bot - 0.010, pz), (0, 1, 0), mats["alu_titanium"], col, 24, bevel=0.003, parent=root)
    rc.create_cyl("USBL_Ring", 0.0168, 0.005, (px, y_bot - 0.004, pz), (0, 1, 0), mats["gold"], col, 24, parent=root)
    rc.create_cyl("USBL_Dome", 0.012, 0.008, (px, y_bot - 0.028, pz), (0, 1, 0), mats["rubber"], col, 20, bevel=0.003, parent=root)


def _add_tie_down_ring(name, pos_g, side, mats, col, parent):
    """Stainless steel tie-down D-ring & backing plate mounted on outer face of a cradle rail."""
    px, py, pz = pos_g
    rc.create_box(f"{name}_Plate", (0.004, 0.015, 0.024), (px, py, pz),
                  mats["steel"], col, bevel=0.0008, parent=parent)
    for oz in (-0.0075, 0.0075):
        rc.add_bolt(f"{name}_Bolt_{oz:+.3f}", (px + side * 0.002, py, pz + oz),
                    (side, 0, 0), 0.0018, mats["steel"], col, parent=parent)
    rc.create_cable(f"{name}_Loop", [
        (px + side * 0.002, py - 0.001, pz - 0.0065),
        (px + side * 0.011, py + 0.004, pz - 0.0055),
        (px + side * 0.011, py + 0.004, pz + 0.0055),
        (px + side * 0.002, py - 0.001, pz + 0.0065),
    ], 0.0018, mats["steel"], col, parent=parent, bevel_res=4, res_u=10)


def _create_flat_webbing_strap(name, pts_xy, z_pos, width_z, thick, mat, col, parent):
    """Lofted flat chamfered tactical webbing strap arching cleanly across an ROV bay."""
    n = len(pts_xy)
    hw = width_z * 0.5
    ht = thick * 0.5
    ch = min(ht * 0.45, hw * 0.15)
    rings = []
    for i in range(n):
        p0 = Vector(pts_xy[max(0, i - 1)])
        p1 = Vector(pts_xy[min(n - 1, i + 1)])
        t = (p1 - p0).normalized()
        # Outward normal in XY plane (pointing away from bay center / upward at crest)
        nx, ny = -t.y, t.x
        cx, cy = pts_xy[i]
        rings.append([
            (cx + nx * (ht - ch), cy + ny * (ht - ch), z_pos - hw),
            (cx + nx * ht,        cy + ny * ht,        z_pos - hw + ch),
            (cx + nx * ht,        cy + ny * ht,        z_pos + hw - ch),
            (cx + nx * (ht - ch), cy + ny * (ht - ch), z_pos + hw),
            (cx - nx * (ht - ch), cy - ny * (ht - ch), z_pos + hw),
            (cx - nx * ht,        cy - ny * ht,        z_pos + hw - ch),
            (cx - nx * ht,        cy - ny * ht,        z_pos - hw + ch),
            (cx - nx * (ht - ch), cy - ny * (ht - ch), z_pos - hw),
        ])
    return rc.create_loft_solid(name, rings, mat, col, parent=parent, angle_deg=38.0)


def _build_cradle_lock_straps(prefix, x_tie, y_tie, x_vchock, y_vchock, x_shoulder, y_crest, z_list, mats, col, parent):
    """Toggleable Cradle_LockStraps Empty containing twin hi-vis ratcheting webbing straps,
    machined cam buckles, and anodized hook clasps anchored to port/starboard tie-down D-rings."""
    straps_grp = rc.add_empty("Cradle_LockStraps", (0, 0, 0), (0, 0, 0),
                              0.036, col, parent=parent, display_type='PLAIN_AXES')
    for idx, zp in enumerate(z_list):
        # Smooth arch profile from port hook up over V-chock lip, rounding over ROV shoulder & crest
        ctrl = [
            (-x_tie,          y_tie + 0.008),
            (-x_vchock,       y_vchock),
            (-x_shoulder,     y_crest - 0.022),
            (-x_shoulder * 0.72, y_crest - 0.003),
            ( 0.0,            y_crest),
            ( x_shoulder * 0.72, y_crest - 0.003),
            ( x_shoulder,     y_crest - 0.022),
            ( x_vchock,       y_vchock),
            ( x_tie,          y_tie + 0.008),
        ]
        # Subdivide smoothly with Catmull-Rom for clean curved webbing silhouette
        pts_xy = []
        for s_i in range(len(ctrl) - 1):
            p0 = ctrl[max(0, s_i - 1)]
            p1 = ctrl[s_i]
            p2 = ctrl[s_i + 1]
            p3 = ctrl[min(len(ctrl) - 1, s_i + 2)]
            steps = 4
            for k in range(steps):
                t = k / float(steps)
                pts_xy.append((_catmull(p0[0], p1[0], p2[0], p3[0], t),
                               _catmull(p0[1], p1[1], p2[1], p3[1], t)))
        pts_xy.append(ctrl[-1])

        _create_flat_webbing_strap(
            f"{prefix}_Webbing_{idx}", pts_xy, zp, 0.022, 0.0040,
            mats["lock_strap"], col, straps_grp,
        )

        # Twin anodized silver spring hook clasps & stitched collar sleeves at port/stbd D-rings
        for side, tag in [(-1.0, "L"), (1.0, "R")]:
            hx = side * x_tie
            rc.create_box(f"{prefix}_HookBody_{idx}_{tag}", (0.008, 0.015, 0.018),
                          (hx, y_tie + 0.004, zp), mats["alu_silver"], col, bevel=0.0016, parent=straps_grp)
            rc.create_box(f"{prefix}_HookCollar_{idx}_{tag}", (0.007, 0.012, 0.024),
                          (hx + side * 0.001, y_tie + 0.016, zp), mats["rubber"], col, bevel=0.0014, parent=straps_grp)
            rc.create_cyl(f"{prefix}_HookPin_{idx}_{tag}", 0.0022, 0.018,
                          (hx - side * 0.002, y_tie - 0.002, zp), (0, 0, 1), mats["steel"], col, 12, parent=straps_grp)

        # Machined cam-ratchet tension buckle seated cleanly on starboard-upper crown (clear of center hoist tether!)
        bx = x_shoulder * 0.56
        by = y_crest - 0.0015
        rc.create_box(f"{prefix}_BuckleFrame_{idx}", (0.036, 0.010, 0.028),
                      (bx, by + 0.002, zp), mats["alu_dark"], col, rot_deg_g=(0, 0, -4.0), bevel=0.0018, parent=straps_grp)
        rc.create_box(f"{prefix}_BuckleLever_{idx}", (0.028, 0.006, 0.022),
                      (bx + 0.004, by + 0.008, zp), mats["alu_silver"], col, rot_deg_g=(0, 0, -8.0), bevel=0.0014, parent=straps_grp)
        rc.create_box(f"{prefix}_BuckleTab_{idx}", (0.008, 0.007, 0.018),
                      (bx - 0.014, by + 0.007, zp), mats["alu_red"], col, rot_deg_g=(0, 0, -4.0), bevel=0.0012, parent=straps_grp)
        for ox in (-0.011, 0.011):
            rc.create_cyl(f"{prefix}_BucklePin_{idx}_{ox:+.3f}", 0.0022, 0.030,
                          (bx + ox, by + 0.003, zp), (0, 0, 1), mats["steel"], col, 12, parent=straps_grp)
    return straps_grp


# ---------------------------------------------------------------------------
# Variant 3 / Toggleable ROV Carrying Bay Kit (utras, jet & tender — fits KOBRA-6!)
# ---------------------------------------------------------------------------
def _build_tender_kit(mats, col, root):
    grp = rc.add_empty("Carrier_LARS_Cradle", (0, 0, 0), (0, 0, 0), 0.04, col, parent=root, display_type='PLAIN_AXES')

    # Compact stern winch shelf clamped directly to the transom gunwale (clear of Hatch_Aft & swept-back arch!)
    rc.create_box("Winch_Bridge", (0.394, 0.012, 0.068), (0.0, 0.144, 0.562), mats["kemi_arch"], col, bevel=0.002, parent=grp)
    for side in (-1.0, 1.0):
        rc.create_box(f"Winch_BridgeFoot_{side:+.0f}", (0.022, 0.048, 0.032), (side * 0.184, 0.120, 0.546), mats["alu_dark"], col, bevel=0.002, parent=grp)
    _build_winch_unit("MicroWinch", (0.0, 0.194, 0.565), 0.032, 0.112, mats, col, grp)

    # Widened Pivoting LARS A-frame hinged at outer gunwale (clears KOBRA-6 & Cradle_LockStraps cleanly!)
    af_piv = rc.add_empty("Carrier_AFrame_Pivot", (0.0, 0.148, 0.585), (0, 0, 0), 0.036, col, parent=grp, display_type='ARROWS')
    for side in (-1.0, 1.0):
        rc.create_box(f"AF_Hinge_{side:+.0f}", (0.018, 0.034, 0.026), (side * 0.188, 0.148, 0.582), mats["alu_dark"], col, bevel=0.002, parent=grp)
        p0 = Vector((side * 0.188, 0.0, 0.0))
        p1 = Vector((side * 0.172, 0.285, 0.320))
        dv = p1 - p0
        arm = rc.create_cyl(f"AF_Leg_{side:+.0f}", 0.0088, dv.length, tuple(0.5 * (p0 + p1)), tuple(dv.normalized()), mats["kemi_arch"], col, 18)
        arm.parent = af_piv
        # Compact angled actuator strut from transom vertical stanchion post to mid A-frame leg
        rc.create_box(f"AF_Post_{side:+.0f}", (0.016, 0.105, 0.020), (side * 0.188, 0.200, 0.540), mats["alu_dark"], col, bevel=0.002, parent=grp)
        pa = Vector((side * 0.188, 0.244, 0.540))
        pb = Vector((side * 0.188, 0.148, 0.585)) + dv * 0.52
        da = pb - pa
        rc.create_cyl(f"AF_ActCyl_{side:+.0f}", 0.0072, da.length * 0.54, tuple(pa + da * 0.27), tuple(da.normalized()), mats["alu_dark"], col, 14, parent=grp)
        rc.create_cyl(f"AF_ActRod_{side:+.0f}", 0.0038, da.length * 0.50, tuple(pa + da * 0.75), tuple(da.normalized()), mats["steel"], col, 12, parent=grp)

    for o in [
        rc.create_cyl("AF_TopBar", 0.0098, 0.362, (0.0, 0.285, 0.320), (1, 0, 0), mats["kemi_arch"], col, 20),
        rc.create_cyl("AF_Sheave", 0.020, 0.010, (0.0, 0.263, 0.325), (1, 0, 0), mats["steel"], col, 24, bevel=0.002),
        rc.create_box("AF_SheaveBrk", (0.018, 0.028, 0.020), (0.0, 0.273, 0.323), mats["alu_dark"], col, bevel=0.0015),
        rc.add_empty("Carrier_Tether_WinchPoint", (0.0, 0.247, 0.343), (0, 0, 0), 0.024, col),
    ]:
        o.parent = af_piv

    pw0 = Vector((0.0, 0.225, 0.565))
    pw1 = Vector((0.0, 0.148 + 0.281, 0.585 + 0.325))
    pw2 = Vector((0.0, 0.148 + 0.263, 0.585 + 0.344))
    pw3 = Vector((0.0, 0.112, 0.929))
    for si, (a, b) in enumerate([(pw0, pw1), (pw1, pw2), (pw2, pw3)]):
        ds = b - a
        rc.create_cyl(f"Tether_Seg_{si}", 0.0028, ds.length, tuple(0.5 * (a + b)), tuple(ds.normalized()), mats["tether_line"], col, 12, bevel=0.0, parent=grp)
    rc.create_cyl("Tether_HookBody", 0.0075, 0.018, (0.0, 0.120, 0.929), (0, 1, 0), mats["steel"], col, 16, bevel=0.002, parent=grp)
    rc.create_cyl("Tether_HookShackle", 0.0085, 0.005, (0.0, 0.106, 0.929), (1, 0, 0), mats["alu_red"], col, 16, bevel=0.0012, parent=grp)

    # Widened & sculpted ROV Capture Cradle (inner rail clearance >= 0.336 m Blender -> fits KOBRA-6!)
    # 100% clear above JetNozzle_Steer / Jet_ReverseBucket (y=-0.026) and Utras transom drop arms!
    for side, tag in [(-1.0, "L"), (1.0, "R")]:
        rc.create_box(f"Cradle_Mount_{side:+.0f}", (0.022, 0.044, 0.014), (side * 0.178, 0.084, 0.556), mats["alu_dark"], col, bevel=0.002, parent=grp)
        rc.create_box(f"Cradle_Rail_{side:+.0f}", (0.016, 0.018, 0.440), (side * 0.178, 0.095, 0.775), mats["kemi_arch"], col, bevel=0.0024, parent=grp)
        rc.create_box(f"Cradle_BraceFoot_{side:+.0f}", (0.018, 0.024, 0.012), (side * 0.178, 0.036, 0.552), mats["alu_dark"], col, bevel=0.0018, parent=grp)
        kb0 = Vector((side * 0.178, 0.036, 0.551))
        kb1 = Vector((side * 0.178, 0.088, 0.675))
        dk = kb1 - kb0
        rc.create_cyl(f"Cradle_Brace_{side:+.0f}", 0.0054, dk.length, tuple(0.5 * (kb0 + kb1)), tuple(dk.normalized()), mats["alu_silver"], col, 14, parent=grp)
        # Inboard skid support ledge + thick rubber skid pad (top at y = 0.108)
        rc.create_box(f"Cradle_Shelf_{side:+.0f}", (0.028, 0.008, 0.316), (side * 0.160, 0.094, 0.805), mats["alu_dark"], col, bevel=0.0016, parent=grp)
        rc.create_box(f"Cradle_Pad_{side:+.0f}", (0.030, 0.010, 0.310), (side * 0.160, 0.103, 0.805), mats["rubber"], col, bevel=0.0028, parent=grp)
        # Sculpted angled rubberized V-chock bumper rail + stainless outer backing rib
        rc.create_box(f"Cradle_VChock_{side:+.0f}", (0.016, 0.044, 0.300), (side * 0.184, 0.124, 0.805),
                      mats["rubber"], col, rot_deg_g=(0.0, 0.0, -side * 16.0), bevel=0.0030, parent=grp)
        rc.create_box(f"Cradle_VChockRib_{side:+.0f}", (0.004, 0.038, 0.292), (side * 0.193, 0.122, 0.805),
                      mats["kemi_arch"], col, rot_deg_g=(0.0, 0.0, -side * 16.0), bevel=0.0010, parent=grp)
        # Red anodized locking jaw
        rc.create_box(f"Cradle_LockJaw_{side:+.0f}", (0.014, 0.018, 0.038), (side * 0.150, 0.114, 0.680),
                      mats["alu_red"], col, bevel=0.0020, parent=grp)
        # Flared aft capture guides + glowing green recovery guide beacons
        rc.create_box(f"Cradle_Flare_{side:+.0f}", (0.012, 0.026, 0.064), (side * 0.194, 0.100, 1.015),
                      mats["alu_dark"], col, rot_deg_g=(0, side * 26.0, 0), bevel=0.002, parent=grp)
        rc.create_cyl(f"GuideBeaconBase_{side:+.0f}", 0.0085, 0.008, (side * 0.206, 0.111, 1.030),
                      (0, 1, 0), mats["alu_dark"], col, 16, bevel=0.0012, parent=grp)
        rc.create_cyl(f"GuideBeacon_{side:+.0f}", 0.0070, 0.016, (side * 0.206, 0.122, 1.030),
                      (0, 1, 0), mats["led_green_bright"], col, 16, bevel=0.0022, parent=grp)
        # 4 Stainless tie-down D-rings aligned with forward & aft locking straps (z = 0.720, 0.880)
        for ti, tz in enumerate((0.720, 0.880)):
            _add_tie_down_ring(f"Cradle_TieRing_{tag}_{ti}", (side * 0.188, 0.095, tz), side, mats, col, grp)

    rc.create_box("Cradle_CrossFwd", (0.362, 0.015, 0.024), (0.0, 0.090, 0.625), mats["alu_dark"], col, bevel=0.002, parent=grp)
    rc.create_box("Cradle_CrossAft", (0.362, 0.015, 0.024), (0.0, 0.090, 0.935), mats["alu_dark"], col, bevel=0.002, parent=grp)
    rc.create_box("Cradle_BowStop", (0.140, 0.024, 0.018), (0.0, 0.108, 0.625), mats["rubber"], col, bevel=0.003, parent=grp)
    # ROV lock origin: 0.104 m above rubber pad top (y=0.108) -> matches 0.140 m KOBRA-6 skid height at 1.345x!
    rc.add_empty("Carrier_Cradle_Lock", (0.0, 0.212, 0.805), (0, 0, 0), 0.038, col, parent=grp)

    # Twin high-vis ratcheting ROV locking straps (hidden in Godot once ROV deploys!)
    _build_cradle_lock_straps(
        "TenderStrap",
        x_tie=0.197, y_tie=0.101,
        x_vchock=0.201, y_vchock=0.148,
        x_shoulder=0.146, y_crest=0.305,
        z_list=(0.720, 0.880),
        mats=mats, col=col, parent=grp,
    )

    # Starboard-offset USBL pole (100% clear of central Waterjet nozzle & reverse bucket!)
    _build_usbl_pole((0.155, 0.095, 0.565), -0.068, mats, col, grp)


# ---------------------------------------------------------------------------
# Variant 4: Faz 5 Heavy Mothership Carrier (<= 15 kg, KOBRA-6 / ANAKONDA-8)
# ---------------------------------------------------------------------------
def _build_outrigger_pontoon(name, x_c, side, mats, col, parent):
    stations = [
        (-0.140, 0.002, 0.004,  0.042,  0.050,  0.062),
        (-0.060, 0.026, 0.036, -0.012,  0.020,  0.062),
        ( 0.050, 0.046, 0.058, -0.056, -0.014,  0.062),
        ( 0.190, 0.050, 0.060, -0.064, -0.020,  0.062),
        ( 0.490, 0.050, 0.060, -0.064, -0.020,  0.061),
        ( 0.730, 0.048, 0.058, -0.062, -0.020,  0.060),
        ( 0.824, 0.046, 0.056, -0.060, -0.020,  0.060),
        ( 0.830, 0.042, 0.050, -0.056, -0.020,  0.056),
    ]
    rings = []
    for (z, xw, xt, yk, yc, yt) in stations:
        rings.append([
            (x_c, yk, z), (x_c + xw, yc, z), (x_c + xt, yt - 0.010, z),
            (x_c + xt * 0.72, yt, z), (x_c, yt + 0.004, z), (x_c - xt * 0.72, yt, z),
            (x_c - xt, yt - 0.010, z), (x_c - xw, yc, z),
        ])
    rc.create_loft_solid(name, rings, mats["kemi_hull"], col, parent=parent, angle_deg=26.0)
    rc.create_box(f"{name}_Stripe", (0.003, 0.010, 0.560), (x_c + side * 0.060, 0.028, 0.420),
                  mats["alu_red"], col, bevel=0.0008, parent=parent)
    rc.create_box(f"{name}_Nav", (0.004, 0.007, 0.095), (x_c + side * 0.061, 0.044, 0.160),
                  mats["led_green"] if side > 0 else mats["led_red"], col, bevel=0.001, parent=parent)
    rc.create_cyl(f"{name}_Cap", 0.026, 0.006, (x_c, 0.066, 0.320), (0, 1, 0), mats["alu_dark"], col, 24, bevel=0.0015, parent=parent)


def _build_carrier_kit(mats, col, root, utras_dir):
    _build_transom_blank(mats, col, root)

    og = rc.add_empty("Carrier_OutriggerKit", (0, 0, 0), (0, 0, 0), 0.05, col, parent=root, display_type='PLAIN_AXES')
    x_out = 0.435
    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        _build_outrigger_pontoon(f"Outrigger_{tag}", side * x_out, side, mats, col, og)

    # Two sleek CNC carbon tubular crossbeams clamping to outer gunwale flange (zero hatch piercing!)
    for btag, zb, yb in [("Fwd", 0.010, 0.158), ("Aft", 0.535, 0.164)]:
        rc.create_cyl(f"Crossbeam_{btag}", 0.012, x_out * 2.0 + 0.012, (0.0, yb, zb), (1, 0, 0),
                      mats["carbon"], col, 24, parent=og)
        for side, tag in [(-1.0, "L"), (1.0, "R")]:
            rc.create_box(f"CB_Clamp_{btag}_{tag}", (0.028, yb - 0.106 + 0.016, 0.038),
                          (side * 0.194, 0.5 * (yb + 0.106), zb), mats["alu_dark"], col, bevel=0.0022, parent=og)
            for oz in (-0.012, 0.012):
                rc.add_bolt(f"Bolt_CB_{btag}_{tag}_{oz:+.3f}", (side * 0.194, yb + 0.016, zb + oz),
                            (0, 1, 0), 0.0032, mats["steel"], col, parent=og)
            # Sleek tapered brushed-aluminum pontoon drop pylon
            pyl = rc.round_poly_2d([
                (side * (x_out - 0.026), 0.062), (side * (x_out + 0.026), 0.062),
                (side * (x_out + 0.016), yb + 0.006), (side * (x_out - 0.016), yb + 0.006),
            ] if side > 0 else [
                (side * (x_out + 0.026), 0.062), (side * (x_out - 0.026), 0.062),
                (side * (x_out - 0.016), yb + 0.006), (side * (x_out + 0.016), yb + 0.006),
            ], 0.005, 3)
            rc.create_2d_plate(f"CB_Pylon_{btag}_{tag}", pyl, [], 0.022, 0.0022, 'XY', zb, mats["kemi_arch"], col, parent=og)
            b0 = Vector((side * 0.200, yb - 0.004, zb))
            b1 = Vector((side * (x_out - 0.014), 0.068, zb))
            db = b1 - b0
            rc.create_cyl(f"CB_Brace_{btag}_{tag}", 0.006, db.length, tuple(0.5 * (b0 + b1)), tuple(db.normalized()), mats["alu_silver"], col, 14, parent=og)

    uc = rc.load_utras_cache(utras_dir, mats)
    pad_y, pad_zc = uc["pad_y"], uc["pad_zc"]
    pad_w = max(0.044, uc.get("pad_w", 0.033) + 0.010)
    pad_l = max(0.066, uc.get("pad_l", 0.058) + 0.008)
    for tag, side, sdir in [("M1_R", 1.0, 1), ("M2_L", -1.0, -1)]:
        tx, ty, tz = side * x_out, -0.132, 0.625
        y_pad = ty + pad_y
        z_pad = tz + pad_zc
        em = rc.add_empty(f"Mount_{tag}", (tx, ty, tz), (0, 0, 0), 0.052, col, parent=og)
        rc.create_box(f"Utras_Pad_{tag}", (pad_w, 0.012, pad_l), (tx, y_pad + 0.006, z_pad),
                      mats["alu_dark"], col, bevel=0.002, parent=og)
        for ox in (-0.015, 0.015):
            for oz in (-0.019, 0.019):
                rc.add_bolt(f"Bolt_UM_{tag}_{ox:+.3f}_{oz:+.3f}", (tx + ox, y_pad + 0.002, z_pad + oz),
                            (0, -1, 0), 0.0032, mats["steel"], col, parent=og, washer_mat=mats["alu_red"])
        rc.create_cyl(f"OutPen_{tag}", 0.007, 0.008, (tx, 0.064, 0.620), (0, 1, 0), mats["alu_silver"], col, 6, parent=og)
        rc.create_cable(f"Cable_{tag}", [
            (tx, 0.068, 0.620), (tx, 0.112, 0.565), (tx, 0.164, 0.556),
            (side * 0.215, 0.164, 0.556), (side * 0.135, 0.095, 0.578), (side * 0.135, 0.068, 0.556),
        ], 0.0044, mats["rubber"], col, parent=og, bevel_res=5, res_u=16)
        rc.add_penetrator(f"Pen_{tag}", (side * 0.135, 0.068, 0.551), (0, 0, 1), mats, col, root, scale=1.0, silver=True)
        rc.spawn_thruster(tag, em, sdir, uc, col)

    # Heavy Pivoting LARS A-Frame + Motorized Winch + Wide Flared ROV Capture Cradle (KOBRA-6 / ANAKONDA-8)
    cg = rc.add_empty("Carrier_LARS_Cradle", (0, 0, 0), (0, 0, 0), 0.05, col, parent=root, display_type='PLAIN_AXES')
    rc.create_box("HeavyWinch_Deck", (0.280, 0.014, 0.088), (0.0, 0.172, 0.568), mats["kemi_arch"], col, bevel=0.0024, parent=cg)
    _build_winch_unit("HeavyWinch", (0.0, 0.222, 0.575), 0.042, 0.164, mats, col, cg)

    af_piv = rc.add_empty("Carrier_AFrame_Pivot", (0.0, 0.164, 0.542), (0, 0, 0), 0.045, col, parent=cg, display_type='ARROWS')
    for side in (-1.0, 1.0):
        rc.create_box(f"HAF_Hinge_{side:+.0f}", (0.026, 0.040, 0.040), (side * 0.270, 0.164, 0.536), mats["alu_dark"], col, bevel=0.0024, parent=cg)
        p0 = Vector((side * 0.270, 0.0, 0.0))
        p1 = Vector((side * 0.218, 0.260, 0.365))
        dv = p1 - p0
        leg = rc.create_cyl(f"HAF_Leg_{side:+.0f}", 0.011, dv.length, tuple(0.5 * (p0 + p1)), tuple(dv.normalized()), mats["kemi_arch"], col, 20)
        leg.parent = af_piv
        rc.create_box(f"HAF_Post_{side:+.0f}", (0.020, 0.105, 0.026), (side * 0.270, 0.218, 0.535), mats["alu_dark"], col, bevel=0.002, parent=cg)
        pa = Vector((side * 0.270, 0.262, 0.535))
        pb = Vector((side * 0.270, 0.164, 0.542)) + dv * 0.56
        da = pb - pa
        rc.create_cyl(f"HAF_ActBody_{side:+.0f}", 0.010, da.length * 0.54, tuple(pa + da * 0.27), tuple(da.normalized()), mats["alu_dark"], col, 18, parent=cg)
        rc.create_cyl(f"HAF_ActRod_{side:+.0f}", 0.0052, da.length * 0.50, tuple(pa + da * 0.75), tuple(da.normalized()), mats["steel"], col, 14, parent=cg)

    for o in [
        rc.create_cyl("HAF_TopBar", 0.0125, 0.455, (0.0, 0.260, 0.365), (1, 0, 0), mats["kemi_arch"], col, 22),
        rc.create_cyl("HAF_Sheave", 0.025, 0.014, (0.0, 0.232, 0.371), (1, 0, 0), mats["steel"], col, 28, bevel=0.0025),
        rc.create_box("HAF_SheaveBrk", (0.022, 0.034, 0.024), (0.0, 0.246, 0.368), mats["alu_dark"], col, bevel=0.002),
        rc.create_cyl("HAF_WorkLED", 0.009, 0.010, (0.068, 0.250, 0.365), (0, 1, 0), mats["led_white"], col, 18),
        rc.add_empty("Carrier_Tether_WinchPoint", (0.0, 0.210, 0.394), (0, 0, 0), 0.030, col),
    ]:
        o.parent = af_piv

    pw0 = Vector((0.0, 0.263, 0.575))
    pw1 = Vector((0.0, 0.164 + 0.256, 0.542 + 0.371))
    pw2 = Vector((0.0, 0.164 + 0.232, 0.542 + 0.394))
    pw3 = Vector((0.0, 0.078, 0.935))
    for si, (a, b) in enumerate([(pw0, pw1), (pw1, pw2), (pw2, pw3)]):
        ds = b - a
        rc.create_cyl(f"Tether_Seg_{si}", 0.0035, ds.length, tuple(0.5 * (a + b)), tuple(ds.normalized()), mats["tether_line"], col, 14, bevel=0.0, parent=cg)
    rc.create_cyl("Tether_HookBody", 0.009, 0.022, (0.0, 0.088, 0.935), (0, 1, 0), mats["steel"], col, 18, bevel=0.002, parent=cg)
    rc.create_cyl("Tether_HookShackle", 0.0105, 0.006, (0.0, 0.072, 0.935), (1, 0, 0), mats["alu_red"], col, 18, bevel=0.0015, parent=cg)

    for side, tag in [(-1.0, "L"), (1.0, "R")]:
        rc.create_box(f"HC_Hanger_{side:+.0f}", (0.018, 0.116, 0.028), (side * 0.228, 0.114, 0.535), mats["alu_dark"], col, bevel=0.002, parent=cg)
        rc.create_box(f"HC_Rail_{side:+.0f}", (0.020, 0.020, 0.490), (side * 0.228, 0.062, 0.770), mats["kemi_arch"], col, bevel=0.0028, parent=cg)
        kb0 = Vector((side * 0.228, 0.150, 0.542))
        kb1 = Vector((side * 0.228, 0.070, 0.675))
        dk = kb1 - kb0
        rc.create_cyl(f"HC_Brace_{side:+.0f}", 0.006, dk.length, tuple(0.5 * (kb0 + kb1)), tuple(dk.normalized()), mats["alu_silver"], col, 14, parent=cg)
        rc.create_box(f"HC_Pad_{side:+.0f}", (0.026, 0.013, 0.340), (side * 0.214, 0.077, 0.818), mats["rubber"], col, bevel=0.0032, parent=cg)
        # Sculpted angled rubberized V-chock bumper rail + stainless outer backing rib
        rc.create_box(f"HC_VChock_{side:+.0f}", (0.018, 0.048, 0.336), (side * 0.232, 0.098, 0.818),
                      mats["rubber"], col, rot_deg_g=(0.0, 0.0, -side * 16.0), bevel=0.0032, parent=cg)
        rc.create_box(f"HC_VChockRib_{side:+.0f}", (0.0045, 0.042, 0.328), (side * 0.242, 0.096, 0.818),
                      mats["kemi_arch"], col, rot_deg_g=(0.0, 0.0, -side * 16.0), bevel=0.0010, parent=cg)
        rc.create_box(f"HC_Flare_{side:+.0f}", (0.012, 0.030, 0.078), (side * 0.256, 0.070, 1.038),
                      mats["alu_dark"], col, rot_deg_g=(0, side * 28.0, 0), bevel=0.002, parent=cg)
        rc.create_cyl(f"GuideBeacon_{side:+.0f}", 0.008, 0.020, (side * 0.268, 0.094, 1.052),
                      (0, 1, 0), mats["led_green_bright"], col, 16, bevel=0.0025, parent=cg)
        rc.create_box(f"HC_LockJaw_{side:+.0f}", (0.016, 0.020, 0.042), (side * 0.198, 0.084, 0.720),
                      mats["alu_red"], col, bevel=0.002, parent=cg)
        # 4 Stainless tie-down D-rings aligned with carrier locking straps (z = 0.740, 0.900)
        for ti, tz in enumerate((0.740, 0.900)):
            _add_tie_down_ring(f"HC_TieRing_{tag}_{ti}", (side * 0.240, 0.064, tz), side, mats, col, cg)

    rc.create_box("HC_CrossFwd", (0.460, 0.018, 0.026), (0.0, 0.058, 0.660), mats["alu_dark"], col, bevel=0.0022, parent=cg)
    rc.create_box("HC_CrossAft", (0.460, 0.018, 0.026), (0.0, 0.058, 0.935), mats["alu_dark"], col, bevel=0.0022, parent=cg)
    rc.create_box("HC_BowStop", (0.180, 0.026, 0.020), (0.0, 0.080, 0.660), mats["rubber"], col, bevel=0.0032, parent=cg)
    # Updated Carrier_Cradle_Lock: 0.1045 m above HC_Pad top (y = 0.0835)
    rc.add_empty("Carrier_Cradle_Lock", (0.0, 0.188, 0.830), (0, 0, 0), 0.045, col, parent=cg)

    # Twin high-vis ratcheting ROV locking straps spanning wide heavy carrier cradle (x = ±0.228)
    _build_cradle_lock_straps(
        "CarrierStrap",
        x_tie=0.249, y_tie=0.070,
        x_vchock=0.252, y_vchock=0.125,
        x_shoulder=0.184, y_crest=0.290,
        z_list=(0.740, 0.900),
        mats=mats, col=col, parent=cg,
    )

    rc.create_cyl("USBL_Strut", 0.0075, 0.220, (0.295, 0.164, 0.430), (0, 0, 1), mats["alu_silver"], col, 14, parent=cg)
    _build_usbl_pole((0.295, 0.164, 0.340), -0.115, mats, col, cg)


# ---------------------------------------------------------------------------
# Controlled Dark-Slate Marine Studio (Keeps Jet-Black Hull Deep Obsidian!)
# ---------------------------------------------------------------------------
def _build_kemi_studio(floor_y_g, scale=1.0):
    studio = rc.make_col("Studio")
    bm = bmesh.new()
    bmesh.ops.create_circle(bm, cap_ends=True, radius=7.0 * scale, segments=72)
    for v in bm.verts:
        v.co.z = floor_y_g
    mesh = bpy.data.meshes.new("StudioFloor")
    bm.to_mesh(mesh)
    bm.free()
    floor = bpy.data.objects.new("StudioFloor", mesh)
    rc.set_mat(floor, rc.make_pbr(
        "Kemi_StudioFloor", (0.075, 0.092, 0.115),
        roughness=0.38, coat=0.08, coat_rough=0.24, bevel_r=0.0, ao_strength=0.0,
    ))
    rc.link_obj(floor, studio)

    world = bpy.data.worlds.new("KemiStudioWorld")
    bpy.context.scene.world = world
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputWorld')
    bg = nt.nodes.new('ShaderNodeBackground')
    tc = nt.nodes.new('ShaderNodeTexCoord')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    cr = nt.nodes.new('ShaderNodeValToRGB')
    cr.color_ramp.elements[0].position = 0.0
    cr.color_ramp.elements[0].color = (0.032, 0.040, 0.054, 1.0)
    cr.color_ramp.elements[1].position = 0.60
    cr.color_ramp.elements[1].color = (0.14, 0.17, 0.22, 1.0)
    nt.links.new(tc.outputs['Generated'], sep.inputs['Vector'])
    nt.links.new(sep.outputs['Z'], cr.inputs['Fac'])
    nt.links.new(cr.outputs['Color'], bg.inputs['Color'])
    bg.inputs['Strength'].default_value = 0.52
    nt.links.new(bg.outputs['Background'], out.inputs['Surface'])

    s2 = scale * scale

    def add_area(name, pos_g, tgt_g, energy, color, sx, sy, spread_deg=68.0):
        ld = bpy.data.lights.new(name, 'AREA')
        ld.energy = energy * s2
        ld.color = color
        ld.shape = 'RECTANGLE'
        ld.size = sx * scale
        ld.size_y = sy * scale
        if hasattr(ld, 'spread'):
            ld.spread = math.radians(spread_deg)
        lo = bpy.data.objects.new(name, ld)
        lo.location = rc.g2b(tuple(c * scale for c in pos_g))
        lo.rotation_mode = 'QUATERNION'
        lo.rotation_quaternion = (rc.g2b(tgt_g) - lo.location).to_track_quat('-Z', 'Y')
        rc.link_obj(lo, studio)

    add_area("KeySoftbox", (-1.15, 1.12, -1.02), (0.0, 0.14, 0.0), 15.0, (1.0, 0.97, 0.93), 0.65, 0.44, 66.0)
    add_area("FillStrip", (1.25, 0.68, -0.82), (0.0, 0.10, 0.0), 7.8, (0.80, 0.92, 1.0), 0.85, 0.34, 70.0)
    add_area("TopStrip", (0.0, 1.52, 0.04), (0.0, 0.16, 0.0), 16.0, (0.96, 0.98, 1.0), 0.24, 1.90, 56.0)
    add_area("EdgeRim_Port", (-1.48, 0.60, 0.25), (0.0, 0.08, 0.05), 11.0, (0.82, 0.94, 1.0), 1.65, 0.14, 50.0)
    add_area("EdgeRim_Stbd", (1.48, 0.60, 0.25), (0.0, 0.08, 0.05), 9.5, (0.98, 0.96, 0.94), 1.65, 0.14, 50.0)
    add_area("RearRim", (0.50, 0.96, 1.48), (0.0, 0.14, 0.18), 14.0, (0.74, 0.90, 1.0), 0.95, 0.28, 58.0)
    return studio


# ---------------------------------------------------------------------------
# Main Variant Builder
# ---------------------------------------------------------------------------
def build_kemi(variant, out_dir, utras_dir, livery="black", samples=48, do_render=True):
    assert variant in ("jet", "utras", "tender", "carrier"), variant
    rc.clear_caches()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    mats = rc.create_materials()
    _add_kemi_materials(mats, livery=livery)

    col_root = rc.make_col(f"DEGZ_KEMI_{variant.upper()}")
    root = rc.add_empty("KEMI_Root", (0, 0, 0), (0, 0, 0), 0.08, col_root, display_type='PLAIN_AXES')

    grp_hull = rc.make_col("Hull_And_Deck", col_root)
    grp_hw = rc.make_col("Latches_And_Hardware", col_root)
    grp_arch = rc.make_col("Arch_And_Optics", col_root)
    grp_prop = rc.make_col("Propulsion", col_root)

    flat_pad = (variant == "jet")
    _build_hull_and_deck(mats, grp_hull, root, flat_pad=flat_pad)
    _build_latches_and_hardware(mats, grp_hw, root, flat_pad=flat_pad)
    _build_hull_sensors(mats, grp_hw, root)
    _build_arch_and_optics(mats, grp_arch, root, include_bow_cam=True)

    if variant == "jet":
        _build_waterjet(mats, grp_prop, root)
        grp_car = rc.make_col("Mothership_TenderKit", col_root)
        _build_tender_kit(mats, grp_car, root)
        floor_y = -0.118
        studio_scale = 1.78
        views = [
            ("kemi_jet_hero_front.png", (-1.66, 0.48, -1.64), (0.0, 0.15, 0.16), 46.0, 1440, 900),
            ("kemi_jet_front.png", (0.0, 0.22, -1.82), (0.0, 0.14, -0.02), 56.0, 1280, 900),
            ("kemi_jet_hero_rear.png", (1.68, 0.46, 2.34), (0.0, 0.16, 0.28), 46.0, 1440, 900),
            ("kemi_jet_side.png", (-3.48, 0.16, 0.24), (0.0, 0.15, 0.24), 64.0, 1440, 820),
            ("kemi_jet_closeup_jet.png", (0.38, 0.04, 1.02), (0.04, 0.03, 0.62), 48.0, 1280, 860),
        ]
    elif variant == "utras":
        _build_dual_utras_transom(mats, grp_prop, root, utras_dir)
        grp_car = rc.make_col("Mothership_TenderKit", col_root)
        _build_tender_kit(mats, grp_car, root)
        floor_y = -0.160
        studio_scale = 1.78
        views = [
            ("kemi_utras_hero_front.png", (-1.68, 0.50, -1.68), (0.0, 0.15, 0.18), 46.0, 1440, 900),
            ("kemi_utras_hero_rear.png", (1.68, 0.46, 2.34), (0.0, 0.16, 0.28), 46.0, 1440, 900),
            ("kemi_utras_side.png", (-3.48, 0.16, 0.24), (0.0, 0.15, 0.24), 64.0, 1440, 820),
            ("kemi_utras_top_34.png", (1.28, 1.82, 1.60), (0.0, 0.14, 0.28), 46.0, 1440, 900),
            ("kemi_utras_keel_sensors.png", (-0.34, -0.150, -0.44), (0.0, -0.095, -0.20), 48.0, 1280, 820),
        ]
    elif variant == "tender":
        _build_dual_utras_transom(mats, grp_prop, root, utras_dir)
        grp_car = rc.make_col("Mothership_TenderKit", col_root)
        _build_tender_kit(mats, grp_car, root)
        floor_y = -0.160
        studio_scale = 1.78
        views = [
            ("kemi_tender_hero_front.png", (-1.68, 0.50, -1.68), (0.0, 0.15, 0.18), 46.0, 1440, 900),
            ("kemi_tender_hero_rear.png", (1.68, 0.46, 2.34), (0.0, 0.16, 0.28), 46.0, 1440, 900),
            ("kemi_tender_side.png", (-3.48, 0.16, 0.24), (0.0, 0.15, 0.24), 64.0, 1440, 820),
            ("kemi_tender_top_34.png", (1.28, 1.82, 1.60), (0.0, 0.14, 0.28), 46.0, 1440, 900),
        ]
    else:  # carrier
        grp_car = rc.make_col("Mothership_CarrierKit", col_root)
        _build_carrier_kit(mats, grp_car, root, utras_dir)
        floor_y = -0.197
        studio_scale = 2.08
        views = [
            ("kemi_carrier_hero_front.png", (-2.12, 0.66, -2.06), (0.0, 0.14, 0.20), 45.0, 1440, 900),
            ("kemi_carrier_hero_rear.png", (1.98, 0.56, 2.54), (0.0, 0.15, 0.28), 45.0, 1440, 900),
            ("kemi_carrier_side.png", (-3.65, 0.16, 0.24), (0.0, 0.14, 0.24), 64.0, 1440, 820),
            ("kemi_carrier_top_34.png", (-1.46, 2.42, 1.84), (0.0, 0.12, 0.26), 45.0, 1440, 900),
        ]

    bpy.context.view_layer.update()
    no, nt = rc.count_stats(col_root)
    print(f"[STATS] degz_kemi_{variant}: {no} mesh objects, {nt:,} eval tris")
    # Verify key Godot integration anchor nodes are present
    req_nodes = [
        "WinchCam_Pod", "WinchCam_Anchor",
        "Sensor_DVL_Pod", "Sensor_Sonar_Pod",
        "Carrier_LARS_Cradle", "Cradle_LockStraps",
        "Carrier_Cradle_Lock", "Carrier_Winch_Drum",
        "Carrier_AFrame_Pivot", "Carrier_Tether_WinchPoint",
    ]
    missing = [n for n in req_nodes if bpy.data.objects.get(n) is None]
    if missing:
        raise RuntimeError(f"Missing required nodes in degz_kemi_{variant}: {missing}")
    print(f"[NODES] degz_kemi_{variant}: verified {len(req_nodes)}/{len(req_nodes)} required nodes OK")

    os.makedirs(out_dir, exist_ok=True)
    rc.export_glb(col_root, os.path.join(out_dir, f"degz_kemi_{variant}.glb"))

    studio = _build_kemi_studio(floor_y, scale=studio_scale)
    rc.configure_cycles(scene, samples=samples)
    scene.view_settings.exposure = -0.18
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out_dir, f"degz_kemi_{variant}.blend"))

    if do_render:
        rc.render_views(scene, studio, os.path.join(out_dir, f"renders_kemi_{variant}"), views)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--variant", default="jet", choices=["jet", "utras", "tender", "carrier", "all"])
    ap.add_argument("--livery", default="black", choices=["black", "crimson", "orange"])
    ap.add_argument("--samples", type=int, default=48)
    ap.add_argument("--no-render", action="store_true")
    args = ap.parse_args(argv)

    out_dir = os.path.join(SCRIPT_DIR, "out")
    utras_dir = os.path.join(out_dir, "utras_parts")
    variants = ["jet", "utras", "tender", "carrier"] if args.variant == "all" else [args.variant]
    for v in variants:
        build_kemi(v, out_dir, utras_dir, livery=args.livery, samples=args.samples, do_render=not args.no_render)


if __name__ == "__main__":
    main()
