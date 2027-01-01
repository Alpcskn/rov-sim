#!/usr/bin/env python3
"""
Blue Robotics BlueBoat Katamaran — Museum-Grade Parametric Blender 5.3 CAD Generator.
Calibrated to real BlueBoat proportions (1.200 m L x 0.930 m B; Godot scales 1.30x to
1.56 x 1.21 m operational ROV-carrier scale) with all ROVLab game-design features baked in:
  - Twin sculpted wave-piercing Catmull-Rom lofted catamaran pontoons (Pontoon_Port /
    Pontoon_Stbd, BlueBoat_Pontoon cobalt-blue HDPE) with crisp spray chines, flat aft
    hydro-planing runs, EPDM keel wear strips, side livery stripes, bow/stern anodized
    grab handles, and recessed waterproof top battery hatches (BlueBoat_Hatch) with
    rubber gaskets & 316 stainless marine toggle latches
  - Twin brushed 6061-T6 aluminum forward/mid crossbeams with CNC billet gunmetal
    saddle clamps & hex bolts supporting the central waterproof electronics/payload
    bridge deck, recessed marine solar telemetry panel (SolarPanel_Marine), and WetLink
    cable glands
  - Slightly aft-raked brushed aluminum radar/optics arch with weight-relief cutouts,
    dual RF/GPS mast antennas, GPS/RTK puck dome, COLREGs nav LED pods, suspended
    clear acrylic 300-deg camera turret (CamTurret_Pan / CamTurret_Tilt / Acrylic_Clear),
    dual round CNC spotlights (SpotLED_Port / SpotLED_Stbd), slanted vertical multi-emitter
    LED bars (VertLED_Port_E_* / VertLED_Stbd_E_*), detachable bow camera (AuxBowCam_Module),
    and dedicated aft-facing stern winch deck camera (WinchCam_Pod / WinchCam_Anchor)
  - 2x Blue Robotics M200 open weedless stern propellers ONLY (NEVER waterjet!):
    Mount_M1_R / Mount_M2_L with M1_R_Propeller / M2_L_Propeller sculpted 3-blade swept
    weedless propellers (M200_Prop_Black), swept CNC skeg struts, brushless cans w/
    copper stator cooling rings, and transom cable loops
  - Toggleable slung recessed stern ROV cradle bay (Carrier_LARS_Cradle) with perforated
    carbon tray, rubber skid pads, angled V-chock rails, 4 stainless tie-down D-rings,
    red locking jaws, flared stern entry guides w/ GuideBeacon_-1 / GuideBeacon_+1,
    twin high-vis ratcheting straps (Cradle_LockStraps, LockStrap_HiVis), swept stern
    winch A-frame (Carrier_AFrame_Pivot / Carrier_Winch_Drum / Carrier_Tether_WinchPoint),
    exact flush ROV lock anchor (Carrier_Cradle_Lock), and compact aft USBL pole (USBL_Head)
  - Hull-mounted modular keel sensors: Sensor_DVL_Pod (4-beam 22.5-deg PiezoCeramic_Copper
    Janus DVL-A50) and Sensor_Sonar_Pod (streamlined multibeam fairing w/ Gold_Contact window)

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
# Constants (Real BlueBoat 1.200 m x 0.930 m Calibrated Proportions)
# ---------------------------------------------------------------------------
PONTOON_X = 0.355       # centerline X of each pontoon (+/-0.355 m)
PONTOON_W = 0.220       # max width per pontoon -> outer beam = 2*(0.355+0.110) = 0.930 m
PONTOON_H = 0.220       # keel ~ -0.115 m, deck ~ +0.105 m
HULL_HALF_L = 0.600     # z in [-0.600, +0.600]

# Tuple: (z, x_pad, x_ci, x_co, x_beam, x_deck, y_keel, y_chine, y_sh, y_deck)
# Sharp plumb/slightly-raked wave-piercing bow -> full sculpted displacement/planing body
# -> gently rising aft hydro-planing run (y_keel = -0.094 at z=+0.520 for clean M200 prop clearance!)
_PONTOON_CTRL = [
    (-0.600, 0.0015, 0.0030, 0.0042, 0.0055, 0.0040,  0.024,  0.056, 0.098, 0.108),
    (-0.578, 0.0022, 0.0155, 0.0205, 0.0260, 0.0205, -0.046,  0.008, 0.096, 0.107),
    (-0.535, 0.0045, 0.0380, 0.0465, 0.0560, 0.0450, -0.088, -0.024, 0.095, 0.106),
    (-0.470, 0.0085, 0.0620, 0.0720, 0.0840, 0.0680, -0.106, -0.040, 0.094, 0.105),
    (-0.380, 0.0150, 0.0800, 0.0920, 0.1030, 0.0840, -0.114, -0.048, 0.093, 0.105),
    (-0.270, 0.0220, 0.0880, 0.1000, 0.1095, 0.0890, -0.115, -0.052, 0.093, 0.105),
    (-0.140, 0.0250, 0.0900, 0.1020, 0.1100, 0.0900, -0.115, -0.052, 0.093, 0.105),
    ( 0.040, 0.0260, 0.0900, 0.1020, 0.1100, 0.0900, -0.115, -0.052, 0.093, 0.105),
    ( 0.220, 0.0260, 0.0890, 0.1010, 0.1090, 0.0890, -0.114, -0.050, 0.092, 0.105),
    ( 0.360, 0.0240, 0.0860, 0.0980, 0.1055, 0.0860, -0.108, -0.045, 0.092, 0.104),
    ( 0.480, 0.0220, 0.0820, 0.0935, 0.1005, 0.0820, -0.098, -0.038, 0.091, 0.104),
    ( 0.555, 0.0200, 0.0780, 0.0890, 0.0960, 0.0780, -0.093, -0.034, 0.091, 0.103),
    ( 0.596, 0.0185, 0.0750, 0.0860, 0.0930, 0.0750, -0.090, -0.032, 0.090, 0.103),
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


def _sample_pontoon_station(z):
    ctrl = _PONTOON_CTRL
    if z <= ctrl[0][0]:
        st = list(ctrl[0])
        st[0] = z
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
    st[1] = max(0.0012, st[1])
    st[2] = max(st[1] + 0.0012, st[2])
    st[3] = max(st[2] + 0.0010, st[3])
    st[4] = max(st[3] + 0.0010, st[4])
    st[5] = max(0.0030, min(st[4] - 0.0012, st[5]))
    return tuple(st)


def _pontoon_ring(st, x_c, inset=0.0):
    z, xp, xci, xco, xbm, xdk, yk, ych, ysh, yd = st
    s = 1.0 - inset
    xp, xci, xco, xbm, xdk = xp * s, xci * s, xco * s, xbm * s, xdk * s
    dy = inset * 0.045
    yk += dy
    ysh -= dy
    yd -= dy
    ymid = ych + (ysh - ych) * 0.50
    xmid = xco + (xbm - xco) * 0.84
    # Smooth multi-strip V-deadrise bottom + crisp spray chine + gently curved flank + rounded gunwale shoulder
    right = [
        (x_c + xp * 0.0, yk, z),
        (x_c + xp, yk + 0.0005, z),
    ]
    for k in range(1, 4):
        f = k / 4.0
        right.append((x_c + xp + (xci - xp) * f, yk + (ych - yk) * (f ** 1.05), z))
    right.extend([
        (x_c + xci, ych, z),
        (x_c + xco, ych + 0.0035, z),
        (x_c + xmid, ymid, z),
        (x_c + xbm, ysh - 0.012, z),
        (x_c + xbm - (xbm - xdk) * 0.28, ysh, z),
        (x_c + xdk, yd - 0.0015, z),
        (x_c + xdk * 0.52, yd, z),
    ])
    top_c = [(x_c, yd + 0.0012, z)]
    left = [(2.0 * x_c - p[0], p[1], p[2]) for p in reversed(right[1:])]
    return right + top_c + left


# ---------------------------------------------------------------------------
# BlueBoat Calibrated Materials (Exact Required Material Names!)
# ---------------------------------------------------------------------------
def _make_acrylic_clear():
    """Crystal-clear optical PMMA acrylic named Acrylic_Clear (exact Godot contract)."""
    mat = bpy.data.materials.new("Acrylic_Clear")
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    rc._set_inp(bsdf, 'Base Color', (0.95, 0.99, 1.0, 1.0))
    rc._set_inp(bsdf, 'Roughness', 0.018)
    rc._set_inp(bsdf, 'IOR', 1.49)
    rc._set_inp(bsdf, 'Transmission Weight', 0.96)
    rc._set_inp(bsdf, 'Alpha', 0.22)
    rc._set_inp(bsdf, 'Coat Weight', 0.58)
    rc._set_inp(bsdf, 'Coat Roughness', 0.012)
    transp = nt.nodes.new('ShaderNodeBsdfTransparent')
    transp.inputs['Color'].default_value = (0.95, 0.99, 1.0, 1.0)
    lp = nt.nodes.new('ShaderNodeLightPath')
    mm = nt.nodes.new('ShaderNodeMath')
    mm.operation = 'MAXIMUM'
    nt.links.new(lp.outputs['Is Shadow Ray'], mm.inputs[0])
    nt.links.new(lp.outputs['Is Diffuse Ray'], mm.inputs[1])
    ms = nt.nodes.new('ShaderNodeMixShader')
    nt.links.new(mm.outputs['Value'], ms.inputs['Fac'])
    nt.links.new(bsdf.outputs['BSDF'], ms.inputs[1])
    nt.links.new(transp.outputs['BSDF'], ms.inputs[2])
    nt.links.new(ms.outputs['Shader'], out.inputs['Surface'])
    return mat


def _make_solar_panel():
    """Monocrystalline marine photovoltaic solar panel with silver busbar grid & tempered glass coat."""
    mat = bpy.data.materials.new("SolarPanel_Marine")
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    nt.links.new(bsdf.outputs['BSDF'], out.inputs['Surface'])

    tc = nt.nodes.new('ShaderNodeTexCoord')
    br = nt.nodes.new('ShaderNodeTexBrick')
    br.offset = 0.0
    br.inputs['Scale'].default_value = 34.0
    br.inputs['Mortar Size'].default_value = 0.032
    br.inputs['Mortar Smooth'].default_value = 0.05
    br.inputs['Brick Width'].default_value = 0.65
    br.inputs['Row Height'].default_value = 0.55
    br.inputs['Color1'].default_value = (0.008, 0.022, 0.068, 1.0)
    br.inputs['Color2'].default_value = (0.012, 0.032, 0.095, 1.0)
    br.inputs['Mortar'].default_value = (0.48, 0.54, 0.60, 1.0)
    nt.links.new(tc.outputs['Object'], br.inputs['Vector'])
    nt.links.new(br.outputs['Color'], bsdf.inputs['Base Color'])

    mr_m = nt.nodes.new('ShaderNodeMapRange')
    mr_m.inputs['To Min'].default_value = 0.18
    mr_m.inputs['To Max'].default_value = 0.85
    nt.links.new(br.outputs['Fac'], mr_m.inputs['Value'])
    nt.links.new(mr_m.outputs['Result'], bsdf.inputs['Metallic'])

    rc._set_inp(bsdf, 'Roughness', 0.14)
    rc._set_inp(bsdf, 'Coat Weight', 0.88)
    rc._set_inp(bsdf, 'Coat Roughness', 0.035)
    bmp = nt.nodes.new('ShaderNodeBump')
    bmp.inputs['Strength'].default_value = 0.04
    bmp.inputs['Distance'].default_value = 0.0004
    nt.links.new(br.outputs['Fac'], bmp.inputs['Height'])
    nt.links.new(bmp.outputs['Normal'], bsdf.inputs['Normal'])
    return mat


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
    wv.inputs['Scale'].default_value = 96.0
    nt.links.new(tc.outputs['Object'], wv.inputs['Vector'])
    mc = nt.nodes.new('ShaderNodeMix')
    mc.data_type = 'RGBA'
    mc.inputs[6].default_value = (0.36, 0.22, 0.008, 1.0)
    mc.inputs[7].default_value = (0.92, 0.64, 0.014, 1.0)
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


def _make_hivis_strap():
    """High-vis marine safety yellow-amber woven tactical ratchet strap webbing."""
    mat = bpy.data.materials.new("LockStrap_HiVis")
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    nt.links.new(bsdf.outputs['BSDF'], out.inputs['Surface'])
    tc = nt.nodes.new('ShaderNodeTexCoord')
    wv = nt.nodes.new('ShaderNodeTexWave')
    wv.wave_type = 'BANDS'
    wv.bands_direction = 'X'
    wv.wave_profile = 'SIN'
    wv.inputs['Scale'].default_value = 260.0
    nt.links.new(tc.outputs['Object'], wv.inputs['Vector'])
    mc = nt.nodes.new('ShaderNodeMix')
    mc.data_type = 'RGBA'
    mc.inputs[6].default_value = (0.68, 0.36, 0.004, 1.0)
    mc.inputs[7].default_value = (0.94, 0.56, 0.008, 1.0)
    nt.links.new(wv.outputs['Fac'], mc.inputs['Factor'])
    ao = nt.nodes.new('ShaderNodeAmbientOcclusion')
    ao.samples = 8
    ao.inputs['Distance'].default_value = 0.016
    mao = nt.nodes.new('ShaderNodeMix')
    mao.data_type = 'RGBA'
    mao.blend_type = 'MULTIPLY'
    mao.inputs['Factor'].default_value = 0.35
    nt.links.new(mc.outputs[2], mao.inputs[6])
    nt.links.new(ao.outputs['AO'], mao.inputs[7])
    nt.links.new(mao.outputs[2], bsdf.inputs['Base Color'])
    rc._set_inp(bsdf, 'Roughness', 0.56)
    rc._set_inp(bsdf, 'Coat Weight', 0.08)
    bmp = nt.nodes.new('ShaderNodeBump')
    bmp.inputs['Strength'].default_value = 0.14
    bmp.inputs['Distance'].default_value = 0.0005
    nt.links.new(wv.outputs['Fac'], bmp.inputs['Height'])
    nt.links.new(bmp.outputs['Normal'], bsdf.inputs['Normal'])
    return mat


def _add_blueboat_materials(mats):
    # Calibrated Blue Robotics cobalt-blue HDPE with crisp clearcoat sheen (livery-tintable in Godot!)
    mats["bb_pontoon"] = rc.make_pbr(
        "BlueBoat_Pontoon", (0.008, 0.098, 0.440),
        metallic=0.0, roughness=0.25, coat=0.52, coat_rough=0.065,
        noise_scale=640.0, bump_strength=0.014, rough_var=0.024,
        bevel_r=0.0010, ao_dist=0.024, ao_strength=0.45,
    )
    # Recessed waterproof pontoon top battery hatch lids
    mats["bb_hatch"] = rc.make_pbr(
        "BlueBoat_Hatch", (0.018, 0.022, 0.028),
        metallic=0.02, roughness=0.32, coat=0.28, coat_rough=0.14,
        noise_scale=880.0, bump_strength=0.020, rough_var=0.035,
        bevel_r=0.0007, ao_dist=0.018, ao_strength=0.46,
    )
    # Crisp ice-silver marine livery accent stripe
    mats["bb_accent"] = rc.make_pbr(
        "BlueBoat_Accent", (0.76, 0.80, 0.84),
        metallic=0.08, roughness=0.22, coat=0.48, coat_rough=0.07,
        bevel_r=0.0004, ao_dist=0.012, ao_strength=0.30,
    )
    # Brushed 6061-T6 marine aluminum for crossbeams, radar arch, A-frame, skegs
    mats["bb_alu"] = rc.make_pbr(
        "BlueBoat_BrushedAlu", (0.56, 0.59, 0.63),
        metallic=0.96, roughness=0.24, coat=0.06, coat_rough=0.16,
        noise_scale=1250.0, bump_strength=0.022, rough_var=0.045,
        bevel_r=0.00045, ao_dist=0.016, ao_strength=0.38,
    )
    # Cobalt-blue anodized aluminum camera trim rings & accents
    mats["alu_blue"] = rc.make_pbr(
        "AnodizedAlu_CobaltBlue", (0.020, 0.14, 0.56),
        metallic=0.90, roughness=0.22, coat=0.14, coat_rough=0.12,
        bevel_r=0.00035, ao_dist=0.012, ao_strength=0.35,
    )
    # Safety-yellow DVL-A50 collar ring
    mats["alu_yellow"] = rc.make_pbr(
        "AnodizedAlu_SafetyYellow", (0.82, 0.54, 0.012),
        metallic=0.25, roughness=0.26, coat=0.35, coat_rough=0.10,
        bevel_r=0.00035, ao_dist=0.012, ao_strength=0.35,
    )
    # White marine GNSS/RTK radome shell
    mats["radome_white"] = rc.make_pbr(
        "MarineRadome_White", (0.78, 0.80, 0.82),
        metallic=0.0, roughness=0.24, coat=0.45, coat_rough=0.08,
        bevel_r=0.0005, ao_dist=0.012, ao_strength=0.30,
    )
    # M200 glass-filled black nylon/polycarbonate open weedless propeller
    mats["m200_prop"] = rc.make_pbr(
        "M200_Prop_Black", (0.014, 0.016, 0.020),
        metallic=0.04, roughness=0.28, coat=0.34, coat_rough=0.12,
        noise_scale=960.0, bump_strength=0.014, rough_var=0.025,
        bevel_r=0.00035, ao_dist=0.014, ao_strength=0.42,
    )
    # 4-beam DVL-A50 angled copper piezo-ceramic transducers
    mats["piezo"] = rc.make_pbr(
        "PiezoCeramic_Copper", (0.64, 0.34, 0.16),
        metallic=0.68, roughness=0.26, coat=0.32, coat_rough=0.10,
        bevel_r=0.0002, ao_dist=0.008, ao_strength=0.30,
    )
    # Exact required Acrylic_Clear for camera turret & LED lenses
    mats["acrylic_clear"] = _make_acrylic_clear()
    mats["solar"] = _make_solar_panel()
    mats["tether_coil"] = _make_coiled_tether()
    mats["tether_line"] = rc.make_pbr(
        "Tether_YellowLine", (0.88, 0.58, 0.014),
        roughness=0.40, coat=0.15, bevel_r=0.0, ao_strength=0.25,
    )
    mats["lock_strap"] = _make_hivis_strap()
    mats["led_green_bright"] = rc.make_pbr(
        "LED_RecoveryGreen", (0.02, 0.92, 0.30),
        roughness=0.10, emission=(0.04, 1.0, 0.34), emission_strength=6.5, bevel_r=0.0,
    )
    mats["led_nav_white"] = rc.make_pbr(
        "LED_NavWhite", (0.94, 0.97, 1.0),
        roughness=0.08, emission=(0.95, 0.98, 1.0), emission_strength=5.5, bevel_r=0.0,
    )
    mats["led_status_cyan"] = rc.make_pbr(
        "LED_TelemetryCyan", (0.04, 0.88, 1.0),
        roughness=0.10, emission=(0.06, 0.90, 1.0), emission_strength=4.5, bevel_r=0.0,
    )


# ---------------------------------------------------------------------------
# 1) Twin Sculpted Wave-Piercing Catamaran Pontoons + Hatches & Hardware
# ---------------------------------------------------------------------------
def _add_toggle_latch(name, pos_g, side, mats, col, parent):
    """Compact 316 stainless marine over-center draw latch on pontoon hatch outer edge."""
    yaw = 90.0 if side > 0 else -90.0
    piv = rc.add_empty(name, pos_g, (0.0, yaw, 0.0), 0.012, col, parent=parent, display_type='PLAIN_AXES')
    for o in [
        rc.create_box(f"{name}_Base", (0.018, 0.0032, 0.024), (0.0, 0.0016, -0.014), mats["steel"], col, bevel=0.0008),
        rc.create_box(f"{name}_Lever", (0.013, 0.0045, 0.026), (0.0, 0.0068, -0.013), mats["steel"], col, rot_deg_g=(8.0, 0.0, 0.0), bevel=0.0012),
        rc.create_cyl(f"{name}_Pin", 0.0018, 0.018, (0.0, 0.0060, -0.004), (1, 0, 0), mats["steel"], col, 10),
        rc.create_box(f"{name}_Catch", (0.016, 0.0060, 0.008), (0.0, -0.0020, 0.008), mats["alu_dark"], col, bevel=0.0010),
        rc.create_cable(f"{name}_Bail", [
            (-0.006, 0.006, -0.003), (-0.006, 0.003, 0.008), (0.0, -0.001, 0.011),
            ( 0.006, 0.003, 0.008), ( 0.006, 0.006, -0.003),
        ], 0.0013, mats["steel"], col, bevel_res=4, res_u=8),
    ]:
        o.parent = piv


def _add_grab_handle(name, x_c, y_deck, z0, z1, mats, col, parent):
    """Anodized aluminum tubular grab handle with 2 stanchion feet & stainless hex bolts."""
    zm = 0.5 * (z0 + z1)
    span = abs(z1 - z0)
    y_bar = y_deck + 0.028
    rc.create_cyl(f"{name}_Bar", 0.0072, span - 0.010, (x_c, y_bar, zm), (0, 0, 1), mats["bb_alu"], col, 18, bevel=0.0016, parent=parent)
    for zi, zf in enumerate((z0, z1)):
        rc.create_box(f"{name}_Foot_{zi}", (0.022, 0.005, 0.022), (x_c, y_deck + 0.0025, zf), mats["alu_dark"], col, bevel=0.0012, parent=parent)
        rc.create_cyl(f"{name}_Post_{zi}", 0.0068, 0.026, (x_c, y_deck + 0.015, zf), (0, 1, 0), mats["alu_dark"], col, 16, bevel=0.0012, parent=parent)
        rc.add_bolt(f"Bolt_{name}_{zi}", (x_c, y_bar + 0.007, zf), (0, 1, 0), 0.0026, mats["steel"], col, parent=parent)


def _build_pontoons(mats, col, root):
    bow_z = [-0.600 + (0.330 * i / 20.0) for i in range(21)]
    mid_z = [-0.220, -0.160, -0.090, 0.0, 0.100, 0.200, 0.300, 0.390, 0.460, 0.515, 0.555, 0.585, 0.596]
    z_list = bow_z + mid_z

    pontoons = {}
    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        xc = side * PONTOON_X
        rings = [_pontoon_ring((-0.604, 0.0008, 0.0016, 0.0022, 0.0028, 0.0020, 0.044, 0.068, 0.098, 0.106), xc)]
        for z in z_list:
            rings.append(_pontoon_ring(_sample_pontoon_station(z), xc))
        st_end = _sample_pontoon_station(0.596)
        rings.append(_pontoon_ring((0.600,) + st_end[1:], xc, inset=0.024))

        # Exact required node name: Pontoon_Port / Pontoon_Stbd (material: BlueBoat_Pontoon)
        p_obj = rc.create_loft_solid(f"Pontoon_{tag}", rings, mats["bb_pontoon"], col, parent=root, angle_deg=34.0)
        pontoons[tag] = p_obj

        # 1) Dark EPDM bottom keel wear strips (split cleanly around keel sensor bay z in [-0.245, -0.115]!)
        for seg_tag, z_a, z_b in [("Fwd", -0.495, -0.248), ("Aft", -0.112, 0.445)]:
            k_rings = []
            n_k = 10
            for i in range(n_k + 1):
                z = z_a + (z_b - z_a) * (i / n_k)
                st = _sample_pontoon_station(z)
                w_k = min(0.018, st[1] * 0.85)
                yk = st[6]
                k_rings.append([
                    (xc - w_k, yk + 0.0025, z), (xc + w_k, yk + 0.0025, z),
                    (xc + w_k * 0.82, yk - 0.0055, z), (xc - w_k * 0.82, yk - 0.0055, z),
                ])
            rc.create_loft_solid(f"KeelStrip_{tag}_{seg_tag}", k_rings, mats["rubber"], col, parent=root, angle_deg=36.0)

        # 2) Sleek contoured outer flank livery accent stripe + dark rub-rail molding (smooth tapered ends!)
        s_rings = []
        r_rings = []
        for i in range(19):
            u = i / 18.0
            z = -0.470 + 0.960 * u
            st = _sample_pontoon_station(z)
            end_env = min(1.0, u / 0.08, (1.0 - u) / 0.08)
            taper = min(1.0, (z + 0.485) / 0.15, (0.505 - z) / 0.11)
            h_s = 0.011 * max(0.18, taper) * max(0.35, end_env)
            x_out = xc + side * (st[4] - 0.002)
            x_p = x_out + side * (0.0038 * max(0.15, end_env))
            y_c = 0.032
            s_rings.append([
                (x_out, y_c - h_s, z), (x_p, y_c - h_s * 0.72, z),
                (x_p, y_c + h_s * 0.72, z), (x_out, y_c + h_s, z),
            ] if side > 0 else [
                (x_out, y_c + h_s, z), (x_p, y_c + h_s * 0.72, z),
                (x_p, y_c - h_s * 0.72, z), (x_out, y_c - h_s, z),
            ])
            # Upper gunwale protective rubber rub-rail along outer shoulder (tapered seamlessly at ends!)
            x_rg = xc + side * (st[4] - 0.004)
            x_rgp = x_rg + side * (0.0052 * max(0.18, end_env))
            h_rg = 0.0058 * max(0.45, end_env)
            y_rg = st[8] - 0.010
            r_rings.append([
                (x_rg, y_rg - h_rg, z), (x_rgp, y_rg - h_rg * 0.68, z),
                (x_rgp, y_rg + h_rg * 0.68, z), (x_rg, y_rg + h_rg, z),
            ] if side > 0 else [
                (x_rg, y_rg + h_rg, z), (x_rgp, y_rg + h_rg * 0.68, z),
                (x_rgp, y_rg - h_rg * 0.68, z), (x_rg, y_rg - h_rg, z),
            ])
        rc.create_loft_solid(f"LiveryStripe_{tag}", s_rings, mats["bb_accent"], col, parent=root, angle_deg=38.0)
        rc.create_loft_solid(f"RubRail_{tag}", r_rings, mats["rubber"], col, parent=root, angle_deg=38.0)

        # 3) Recessed waterproof top battery hatches (Fwd-Mid bay & Aft bay — zero clash with crossbeam clamps!)
        hatch_defs = [
            ("Fwd", -0.285, -0.035, 0.132),
            ("Aft",  0.088,  0.352, 0.128),
        ]
        for htag, z0, z1, hw_full in hatch_defs:
            hhw = hw_full * 0.5
            zm = 0.5 * (z0 + z1)
            # Recessed dark gasket coaming
            g_poly = rc.round_poly_2d([
                (xc - hhw - 0.004, z0 - 0.004), (xc + hhw + 0.004, z0 - 0.004),
                (xc + hhw + 0.004, z1 + 0.004), (xc - hhw - 0.004, z1 + 0.004),
            ], 0.014, 4)
            rc.create_2d_plate(f"HatchGasket_{tag}_{htag}", g_poly, [], 0.005, 0.0012, 'XZ', 0.106, mats["rubber"], col, parent=root)

            # Beveled waterproof HDPE hatch lid (BlueBoat_Hatch)
            l_poly = rc.round_poly_2d([
                (xc - hhw, z0), (xc + hhw, z0), (xc + hhw, z1), (xc - hhw, z1),
            ], 0.012, 4)
            rc.create_2d_plate(f"HatchLid_{tag}_{htag}", l_poly, [], 0.012, 0.0036, 'XZ', 0.112, mats["bb_hatch"], col, parent=root, bevel_res=3)

            # Molded stiffening ribs on top of hatch lid
            for rz in (zm - 0.055, zm, zm + 0.055):
                rc.create_box(f"HatchRib_{tag}_{htag}_{rz:+.3f}", (hw_full * 0.72, 0.0028, 0.010),
                              (xc, 0.119, rz), mats["bb_hatch"], col, bevel=0.0008, parent=root)

            # 2 stainless marine toggle latches along outer edge + 2 stainless hinge knuckles on inner edge
            for li, lz in enumerate((z0 + 0.052, z1 - 0.052)):
                _add_toggle_latch(f"HatchLatch_{tag}_{htag}_{li}",
                                  (xc + side * (hhw - 0.002), 0.118, lz), side, mats, col, root)
                rc.create_box(f"HatchHinge_{tag}_{htag}_{li}", (0.012, 0.006, 0.022),
                              (xc - side * (hhw + 0.003), 0.113, lz), mats["steel"], col, bevel=0.0012, parent=root)

        # 4) Bow & Stern anodized aluminum grab handles (cleanly clear of crossbeams & A-frame!)
        _add_grab_handle(f"GrabBow_{tag}", xc, 0.105, -0.488, -0.402, mats, col, root)
        _add_grab_handle(f"GrabStern_{tag}", xc, 0.104, 0.392, 0.470, mats, col, root)

        # 5) Bow towing padeye on stem + secondary COLREGs bow shoulder nav pip
        rc.create_cyl(f"BowEyeBase_{tag}", 0.0075, 0.004, (xc, 0.048, -0.586), (0, -0.25, -0.97), mats["steel"], col, 16, bevel=0.0008, parent=root)
        rc.create_cyl(f"BowEyeLoop_{tag}", 0.0055, 0.0032, (xc, 0.046, -0.593), (1, 0, 0), mats["steel"], col, 14, parent=root)
        rc.create_box(f"BowNavBezel_{tag}", (0.010, 0.008, 0.026),
                      (xc + side * 0.046, 0.109, -0.520), mats["alu_dark"], col, bevel=0.0016, parent=root)
        rc.create_box(f"BowNavLED_{tag}", (0.004, 0.004, 0.016),
                      (xc + side * 0.050, 0.109, -0.520),
                      mats["led_green"] if side > 0 else mats["led_red"], col, bevel=0.0006, parent=root)

        # 6) Subtle stainless drain plug on stern transom
        rc.create_cyl(f"DrainPlug_{tag}", 0.008, 0.006, (xc, -0.054, 0.599), (0, 0, 1), mats["alu_dark"], col, 16, bevel=0.001, parent=root)

    return pontoons


# ---------------------------------------------------------------------------
# 2) Brushed 6061-T6 Crossbeams & Central Waterproof Electronics Bridge
# ---------------------------------------------------------------------------
def _build_crossbeams_and_bridge(mats, col, root):
    cb_y = 0.132
    cb_r = 0.016
    cb_span = 0.860  # x in [-0.430, +0.430]

    for btag, cz in [("Fwd", -0.340), ("Mid", 0.020)]:
        # Brushed 6061-T6 aluminum main tubular crossbeam
        rc.create_cyl(f"Crossbeam_{btag}", cb_r, cb_span, (0.0, cb_y, cz), (1, 0, 0),
                      mats["bb_alu"], col, 32, bevel=0.0014, parent=root)
        for side, stag in [(-1.0, "Port"), (1.0, "Stbd")]:
            # Anodized gunmetal machined end cap plug
            rc.create_cyl(f"CrossbeamCap_{btag}_{stag}", cb_r + 0.0012, 0.008,
                          (side * (cb_span * 0.5 + 0.003), cb_y, cz), (1, 0, 0),
                          mats["alu_dark"], col, 24, bevel=0.0018, parent=root)

            # CNC billet gunmetal saddle clamp gripping pontoon deck + crossbeam
            xc = side * PONTOON_X
            rc.create_box(f"SaddleBase_{btag}_{stag}", (0.112, 0.018, 0.062),
                          (xc, 0.113, cz), mats["alu_dark"], col, bevel=0.0024, parent=root)
            rc.create_box(f"SaddleCollar_{btag}_{stag}", (0.068, 0.036, 0.044),
                          (xc, cb_y + 0.002, cz), mats["alu_dark"], col, bevel=0.0032, parent=root)
            rc.create_box(f"SaddleCap_{btag}_{stag}", (0.064, 0.010, 0.040),
                          (xc, cb_y + 0.022, cz), mats["alu_titanium"], col, bevel=0.0018, parent=root)
            # 4 deck-mount stainless hex bolts + 4 upper collar hex bolts
            for ox in (-0.044, 0.044):
                for oz in (-0.020, 0.020):
                    rc.add_bolt(f"Bolt_SB_{btag}_{stag}_{ox:+.3f}_{oz:+.3f}",
                                (xc + ox, 0.122, cz + oz), (0, 1, 0), 0.0030, mats["steel"], col, parent=root, washer_mat=mats["alu_silver"])
            for ox in (-0.022, 0.022):
                for oz in (-0.012, 0.012):
                    rc.add_bolt(f"Bolt_SC_{btag}_{stag}_{ox:+.3f}_{oz:+.3f}",
                                (xc + ox, cb_y + 0.027, cz + oz), (0, 1, 0), 0.0028, mats["steel"], col, parent=root)

            # Bridge-to-crossbeam billet U-clamps at x = +/-0.185
            rc.create_box(f"BridgeClamp_{btag}_{stag}", (0.030, 0.036, 0.044),
                          (side * 0.185, cb_y + 0.003, cz), mats["alu_titanium"], col, bevel=0.0022, parent=root)

    # Central waterproof anodized electronics/payload bridge deck (z in [-0.360, +0.060], w = 0.440 m)
    bridge_poly = rc.round_poly_2d([
        (-0.220, -0.360), (0.220, -0.360), (0.220, 0.060), (-0.220, 0.060),
    ], 0.022, 5)
    rc.create_2d_plate("Bridge_BasePlate", bridge_poly, [], 0.018, 0.0032, 'XZ', 0.161, mats["alu_dark"], col, parent=root, bevel_res=3)

    # Brushed aluminum outer top trim rails flanking electronics pod
    for side, stag in [(-1.0, "Port"), (1.0, "Stbd")]:
        rc.create_box(f"Bridge_SideRail_{stag}", (0.028, 0.006, 0.376),
                      (side * 0.194, 0.172, -0.150), mats["bb_alu"], col, bevel=0.0014, parent=root)
        # Side status telemetry trim strip
        rc.create_box(f"Bridge_StatusStrip_{stag}", (0.004, 0.006, 0.180),
                      (side * 0.221, 0.161, -0.165), mats["led_status_cyan"], col, bevel=0.0008, parent=root)

    # Central waterproof electronics enclosure box (z in [-0.320, +0.020], w = 0.324 m, y = 0.170..0.208)
    eb_poly = rc.round_poly_2d([
        (-0.162, -0.320), (0.162, -0.320), (0.162, 0.020), (-0.162, 0.020),
    ], 0.016, 5)
    rc.create_2d_plate("Bridge_ElecBody", eb_poly, [], 0.028, 0.0030, 'XZ', 0.184, mats["alu_dark"], col, parent=root, bevel_res=3)
    rc.create_2d_plate("Bridge_ElecGasket", eb_poly, [], 0.004, 0.0010, 'XZ', 0.199, mats["rubber"], col, parent=root)

    lid_poly = rc.round_poly_2d([
        (-0.166, -0.324), (0.166, -0.324), (0.166, 0.024), (-0.166, 0.024),
    ], 0.018, 5)
    rc.create_2d_plate("Bridge_ElecLid", lid_poly, [], 0.010, 0.0026, 'XZ', 0.205, mats["bb_hatch"], col, parent=root, bevel_res=3)

    # Perimeter stainless lid fasteners
    for sx in (-0.150, -0.050, 0.050, 0.150):
        for sz in (-0.310, 0.010):
            rc.add_bolt(f"Bolt_EL_{sx:+.3f}_{sz:+.3f}", (sx, 0.210, sz), (0, 1, 0), 0.0024, mats["steel"], col, parent=root)

    # Recessed marine Solar Telemetry Panel (SolarPanel_Marine) forward of arch uprights!
    rc.create_box("Solar_Bezel", (0.286, 0.005, 0.206), (0.0, 0.211, -0.196), mats["alu_dark"], col, bevel=0.0014, parent=root)
    rc.create_box("Solar_PanelCell", (0.268, 0.0032, 0.188), (0.0, 0.2135, -0.196), mats["solar"], col, bevel=0.0005, parent=root)

    # Underside sealed transducer junction well beneath bridge center
    rc.create_cyl("Bridge_UnderWell", 0.044, 0.026, (0.0, 0.140, -0.150), (0, 1, 0), mats["alu_dark"], col, 28, bevel=0.002, parent=root)
    rc.create_cyl("Bridge_UnderRing", 0.046, 0.005, (0.0, 0.130, -0.150), (0, 1, 0), mats["alu_blue"], col, 28, bevel=0.0008, parent=root)

    # Waterproof WetLink gland penetrators + neatly routed deck power cables to both pontoons
    for side, stag in [(-1.0, "Port"), (1.0, "Stbd")]:
        for pi, pz in enumerate((-0.260, -0.140, -0.020)):
            rc.add_penetrator(f"Pen_Bridge_{stag}_{pi}", (side * 0.162, 0.185, pz), (side, 0, 0), mats, col, root, scale=0.88, silver=True)
        # Main battery/ESC umbilical running neatly along Mid crossbeam into inner pontoon gland
        rc.add_penetrator(f"Pen_Pontoon_{stag}", (side * 0.266, 0.104, 0.020), (-side * 0.5, 0.86, 0.0), mats, col, root, scale=0.86, silver=True)
        rc.create_cable(f"Cable_Pontoon_{stag}", [
            (side * 0.180, 0.185, -0.020),
            (side * 0.210, 0.152, 0.004),
            (side * 0.236, 0.132, 0.018),
            (side * 0.258, 0.118, 0.020),
        ], 0.0040, mats["rubber"], col, parent=root, bevel_res=5, res_u=14)


# ---------------------------------------------------------------------------
# 3) Brushed Aluminum Radar/Optics Arch + Turret + LEDs + Bow & Winch Cams
# ---------------------------------------------------------------------------
def _build_arch_and_optics(mats, col, root):
    y_base = 0.172
    yt = 0.395              # exact top bar height ~ 0.395 m
    h_arch = yt - y_base    # 0.223 m
    x_base = 0.186
    x_top = 0.158
    tilt_rad = math.atan2(x_base - x_top, h_arch)
    tilt_deg = math.degrees(tilt_rad)
    h_plate = h_arch / math.cos(tilt_rad)

    # Slightly aft-raked leading edge (z: -0.095 -> -0.055) & trailing edge (z: +0.035 -> +0.052)
    def z_fwd(t): return -0.095 + (-0.055 - (-0.095)) * t
    def z_aft(t): return  0.035 + ( 0.052 -   0.035) * t

    outer_leg = rc.round_poly_2d([
        (z_fwd(0.0), 0.0), (z_aft(0.0), 0.0),
        (z_aft(1.0), h_plate), (z_fwd(1.0), h_plate),
    ], 0.006, 4)

    def trap_hole(t0, t1, s0, s1, r=0.007):
        pts = [
            (z_fwd(t0) + (z_aft(t0) - z_fwd(t0)) * s0, t0 * h_plate),
            (z_fwd(t0) + (z_aft(t0) - z_fwd(t0)) * s1, t0 * h_plate),
            (z_fwd(t1) + (z_aft(t1) - z_fwd(t1)) * s1, t1 * h_plate),
            (z_fwd(t1) + (z_aft(t1) - z_fwd(t1)) * s0, t1 * h_plate),
        ]
        return rc.round_poly_2d(pts, r, 4)

    leg_holes = [
        trap_hole(0.14, 0.46, 0.22, 0.78, 0.007),
        trap_hole(0.56, 0.88, 0.24, 0.78, 0.006),
    ]

    zc_turret = -0.020
    # Rake angle of leading edge (deg around +X tilting top aft toward +Z)
    rake_deg = math.degrees(math.atan2(z_fwd(1.0) - z_fwd(0.0), h_arch))  # ~10.2 deg

    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        piv = rc.add_empty(f"ArchLegPiv_{tag}", (side * x_base, y_base, 0.0),
                           (0.0, 0.0, side * tilt_deg), 0.025, col, parent=root, display_type='PLAIN_AXES')
        leg = rc.create_2d_plate(f"Arch_Leg_{tag}", outer_leg, leg_holes, 0.006, 0.0012,
                                 'YZ', 0.0, mats["bb_alu"], col, parent=None)
        leg.parent = piv

        # Bolted CNC foot flange onto bridge side rail
        rc.create_box(f"Arch_Foot_{tag}", (0.024, 0.006, 0.138),
                      (side * (x_base + 0.006), y_base + 0.003, -0.030),
                      mats["alu_dark"], col, bevel=0.0012, parent=root)
        for bi, bz in enumerate((-0.082, -0.030, 0.022)):
            rc.add_bolt(f"Bolt_AF_{tag}_{bi}", (side * (x_base + 0.009), y_base + 0.006, bz),
                        (0, 1, 0), 0.0028, mats["steel"], col, parent=root)

        # Upper corner bracket
        rc.create_box(f"Arch_TopBracket_{tag}", (0.018, 0.005, 0.102),
                      (side * (x_top - 0.006), yt - 0.003, -0.002),
                      mats["alu_dark"], col, bevel=0.0010, parent=root)

        # Compact slanted vertical multi-emitter LED bars (VertLED_Port_E_* / VertLED_Stbd_E_*)
        tm = 0.52
        ly = y_base + h_arch * tm
        lx = side * (x_base + (x_top - x_base) * tm)
        lz = z_fwd(tm) - 0.012
        lpiv = rc.add_empty(f"VertLED_{tag}", (lx, ly, lz), (rake_deg, 0.0, 0.0), 0.014, col, parent=root, display_type='PLAIN_AXES')
        for o in [
            rc.create_box(f"VertLED_{tag}_Body", (0.026, 0.088, 0.022), (0.0, 0.0, 0.0), mats["alu_dark"], col, bevel=0.0030),
            rc.create_box(f"VertLED_{tag}_Face", (0.020, 0.078, 0.003), (0.0, 0.0, -0.0102), mats["alu_silver"], col, bevel=0.0006),
            rc.create_box(f"VertLED_{tag}_Lens", (0.022, 0.082, 0.002), (0.0, 0.0, -0.0130), mats["acrylic_clear"], col, bevel=0.0006),
            rc.create_box(f"VertLED_{tag}_Brk", (0.006, 0.048, 0.015), (side * 0.011, 0.0, 0.010), mats["bb_alu"], col, bevel=0.0010),
        ]:
            o.parent = lpiv
        for row in range(4):
            for col_i in (-1, 1):
                ey = -0.026 + row * 0.0173
                ex = col_i * 0.0052
                cup = rc.create_cyl(f"VertLED_{tag}_E_{row}_{col_i}", 0.0038, 0.0024, (ex, ey, -0.0118),
                                    (0, 0, 1), mats["led_white"], col, 14, bevel=0.0004)
                cup.parent = lpiv

        # Dual finned CNC round LED spotlights (SpotLED_Port / SpotLED_Stbd at x = +/-0.115)
        sx, sy, sz = side * 0.115, yt - 0.033, -0.034
        rc.create_box(f"SpotYokeTop_{tag}", (0.044, 0.005, 0.016), (sx, yt - 0.004, sz + 0.006), mats["alu_dark"], col, bevel=0.0010, parent=root)
        for ox in (-0.021, 0.021):
            rc.create_box(f"SpotYokeArm_{tag}_{ox:+.3f}", (0.0042, 0.030, 0.012), (sx + ox, sy + 0.014, sz + 0.006), mats["alu_dark"], col, bevel=0.0008, parent=root)
        rc.build_lumen_pod(f"SpotLED_{tag}", (sx, sy, sz), (-4.0, 0.0, 0.0), mats, col, root, scale=1.16)

        # COLREGs port/starboard navigation LED pod on outer lower arch upright
        rc.create_box(f"NavPod_{tag}", (0.010, 0.014, 0.038),
                      (side * (x_base + 0.003), y_base + 0.036, -0.042),
                      mats["alu_dark"], col, bevel=0.0020, parent=root)
        rc.create_box(f"NavLED_{tag}", (0.004, 0.006, 0.024),
                      (side * (x_base + 0.008), y_base + 0.036, -0.042),
                      mats["led_green"] if side > 0 else mats["led_red"], col, bevel=0.0008, parent=root)

        # Dual RF/Telemetry whip antennas on outer top corners of arch (slightly canted 6 deg outward)
        ant_piv = rc.add_empty(f"RF_Antenna_{tag}", (side * 0.148, yt + 0.004, 0.026),
                               (0.0, 0.0, -side * 6.0), 0.014, col, parent=root, display_type='PLAIN_AXES')
        for o in [
            rc.create_cyl(f"RF_Base_{tag}", 0.0082, 0.012, (0, 0.006, 0), (0, 1, 0), mats["alu_silver"], col, 18, bevel=0.0012),
            rc.create_cyl(f"RF_Collar_{tag}", 0.0062, 0.016, (0, 0.018, 0), (0, 1, 0), mats["alu_dark"], col, 16, bevel=0.0010),
            rc.create_cyl(f"RF_Whip_{tag}", 0.0032, 0.148, (0, 0.098, 0), (0, 1, 0), mats["rubber"], col, 14, bevel=0.0008),
            rc.create_cyl(f"RF_Tip_{tag}", 0.0042, 0.009, (0, 0.172, 0), (0, 1, 0), mats["alu_dark"], col, 14, bevel=0.0016),
        ]:
            o.parent = ant_piv

        # Internal routed waterproof cables tucked cleanly inside arch legs
        rc.create_cable(f"Arch_CableMain_{tag}", [
            (side * 0.014, yt + 0.005, zc_turret),
            (side * 0.072, yt + 0.006, 0.010),
            (side * 0.150, yt - 0.012, 0.036),
            (side * 0.168, y_base + 0.105, 0.026),
            (side * 0.174, y_base + 0.014, 0.014),
        ], 0.0028, mats["rubber"], col, parent=root, bevel_res=4, res_u=14)
        rc.create_cable(f"Arch_CableSpot_{tag}", [
            (sx + side * 0.010, sy, sz + 0.024),
            (side * 0.156, sy - 0.012, 0.012),
            (side * 0.174, y_base + 0.014, -0.012),
        ], 0.0022, mats["rubber"], col, parent=root, bevel_res=4, res_u=12)

    # Brushed 6061-T6 aluminum arch top bar (with crisp chamfered aft spoiler lip)
    top_poly = rc.round_poly_2d([
        (-0.168, -0.060), (0.168, -0.060),
        (0.168,  0.056),  (-0.168, 0.056),
    ], 0.010, 4)
    rc.create_2d_plate("Arch_TopBar", top_poly, [], 0.006, 0.0014, 'XZ', yt + 0.001,
                       mats["bb_alu"], col, parent=root, bevel_res=3)
    for side in (-1.0, 1.0):
        for bz in (-0.038, 0.002, 0.038):
            rc.add_bolt(f"Bolt_AT_{side:+.0f}_{bz:+.3f}", (side * 0.156, yt + 0.004, bz),
                        (0, 1, 0), 0.0024, mats["steel"], col, parent=root)

    # GPS/RTK Marine Puck Dome mounted atop port-center of arch top bar
    gx, gz = -0.088, 0.004
    rc.create_cyl("GPS_Stem", 0.009, 0.014, (gx, yt + 0.011, gz), (0, 1, 0), mats["alu_silver"], col, 20, bevel=0.0012, parent=root)
    rc.create_lathe("GPS_RTK_Dome", [
        (0.0, 0.0), (0.026, 0.0), (0.031, 0.004), (0.031, 0.011),
        (0.027, 0.016), (0.018, 0.020), (0.0, 0.021),
    ], (gx, yt + 0.017, gz), (0, 1, 0), 32, mats["radome_white"], col, parent=root, closed_profile=False)
    rc.create_cyl("GPS_BaseRing", 0.0315, 0.0035, (gx, yt + 0.019, gz), (0, 1, 0), mats["alu_dark"], col, 32, bevel=0.0006, parent=root)

    # Central masthead all-round white COLREGs beacon + hub cap above turret
    rc.create_cyl("MastBeacon_Hub", 0.014, 0.008, (0.0, yt + 0.008, zc_turret), (0, 1, 0), mats["alu_dark"], col, 24, bevel=0.0016, parent=root)
    rc.create_cyl("MastBeacon_Post", 0.0045, 0.028, (0.0, yt + 0.024, zc_turret), (0, 1, 0), mats["bb_alu"], col, 16, parent=root)
    rc.create_cyl("MastBeacon_Light", 0.0075, 0.012, (0.0, yt + 0.042, zc_turret), (0, 1, 0), mats["led_nav_white"], col, 20, bevel=0.0020, parent=root)
    rc.create_cyl("MastBeacon_Cap", 0.0082, 0.0035, (0.0, yt + 0.049, zc_turret), (0, 1, 0), mats["alu_dark"], col, 20, bevel=0.0008, parent=root)

    # Suspended Clear Acrylic 300-deg Camera Turret (Exact Required Node Names: CamTurret_Pan / CamTurret_Tilt)
    pan_piv = rc.add_empty("CamTurret_Pan", (0.0, 0.392, zc_turret), (0.0, 0.0, 0.0), 0.034, col, parent=root, display_type='ARROWS')
    for o in [
        rc.create_cyl("Turret_UpperCap", 0.031, 0.020, (0.0, -0.010, 0.0), (0, 1, 0), mats["alu_dark"], col, 40, bevel=0.0022),
        rc.create_lathe("Turret_AcrylicTube", [
            (0.0258, -0.118), (0.0288, -0.118), (0.0288, -0.020), (0.0258, -0.020),
        ], (0.0, 0.0, 0.0), (0, 1, 0), 48, mats["acrylic_clear"], col, angle_deg=60),
        rc.create_cyl("Turret_BotFlange", 0.0305, 0.015, (0.0, -0.1255, 0.0), (0, 1, 0), mats["bb_alu"], col, 40, bevel=0.0020),
        rc.create_cyl("Turret_BotRing", 0.0288, 0.0045, (0.0, -0.116, 0.0), (0, 1, 0), mats["alu_blue"], col, 40, bevel=0.0008),
        rc.create_cyl("Turret_SlipPost", 0.0070, 0.052, (0.0, -0.044, 0.0), (0, 1, 0), mats["alu_silver"], col, 18),
        rc.create_cyl("Turret_InnerDisc", 0.023, 0.0055, (0.0, -0.046, 0.0), (0, 1, 0), mats["alu_dark"], col, 32, bevel=0.001),
    ]:
        o.parent = pan_piv
    for ri in range(3):
        a = ri * 2.0 * math.pi / 3.0 + math.pi / 6.0
        rod = rc.create_cyl(f"Turret_TieRod_{ri}", 0.0020, 0.098,
                            (0.0205 * math.cos(a), -0.069, 0.0205 * math.sin(a)), (0, 1, 0), mats["steel"], col, 12)
        rod.parent = pan_piv
    for bi in range(6):
        a = bi * math.pi / 3.0
        bo = rc.add_bolt(f"Bolt_TB_{bi}", (0.026 * math.cos(a), -0.133, 0.026 * math.sin(a)),
                         (0, -1, 0), 0.0018, mats["steel"], col)
        bo.parent = pan_piv

    bpy.context.view_layer.update()
    tilt_y = 0.392 - 0.078  # 0.314 m (centered cleanly in acrylic window, 49 mm clear above electronics lid!)
    tilt_piv = rc.add_empty("CamTurret_Tilt", (0.0, tilt_y, zc_turret), (0.0, 0.0, 0.0), 0.020, col, parent=pan_piv, display_type='PLAIN_AXES')
    rc.build_camera_gimbal("Turret_Cam", (0.0, tilt_y, zc_turret), mats, col, tilt_piv, tilt_deg=-3.0, scale=0.76)

    # Optional Compact Waterproof Bow Camera (Exact Required Node Name: AuxBowCam_Module at (0.0, 0.175, -0.375))
    bpiv = rc.add_empty("AuxBowCam_Module", (0.0, 0.175, -0.375), (-6.0, 0.0, 0.0), 0.016, col, parent=root, display_type='ARROWS')
    for o in [
        rc.create_box("AuxBowCam_MountBrk", (0.032, 0.014, 0.018), (0.0, -0.008, 0.015), mats["bb_alu"], col, bevel=0.0016),
        rc.create_box("AuxBowCam_Body", (0.030, 0.022, 0.026), (0.0, 0.002, 0.0), mats["alu_dark"], col, bevel=0.0030),
        rc.create_cyl("AuxBowCam_Barrel", 0.0092, 0.009, (0.0, 0.002, -0.016), (0, 0, 1), mats["alu_silver"], col, 24, bevel=0.0010),
        rc.create_cyl("AuxBowCam_Ring", 0.0098, 0.0022, (0.0, 0.002, -0.020), (0, 0, 1), mats["alu_blue"], col, 24, bevel=0.0005),
        rc.create_cyl("AuxBowCam_Glass", 0.0074, 0.0020, (0.0, 0.002, -0.0208), (0, 0, 1), mats["lens"], col, 24),
        rc.create_box("AuxBowCam_Visor", (0.032, 0.0024, 0.012), (0.0, 0.0135, -0.011), mats["bb_hatch"], col, bevel=0.0006),
        rc.create_cyl("AuxBowCam_RecLED", 0.0018, 0.0016, (0.010, 0.008, -0.0132), (0, 0, 1), mats["led_green"], col, 10),
        rc.create_cable("AuxBowCam_Cable", [
            (0.0, 0.004, 0.013), (0.012, 0.002, 0.022), (0.014, -0.004, 0.032),
        ], 0.0018, mats["rubber"], col, bevel_res=4, res_u=8),
    ]:
        o.parent = bpiv

    # Dedicated Aft-Facing Stern Winch Deck Camera (Exact Required Node Names: WinchCam_Pod + WinchCam_Anchor)
    # Mounted under rear lip of arch top bar at (0.0, 0.378, 0.045), tilted -28 deg looking aft (+Z) DOWN at cradle!
    # Exact right-handed Godot basis: local -Z = (0, -sin(28), +cos(28)), +X = (-1, 0, 0), +Y = (0, +cos(28), +sin(28))
    rc.create_box("WinchCam_Hanger", (0.024, 0.014, 0.018), (0.0, 0.388, 0.044), mats["alu_dark"], col, bevel=0.0014, parent=root)
    wc_rad = math.radians(28.0)
    wc_s, wc_c = math.sin(wc_rad), math.cos(wc_rad)
    wpiv = rc.add_empty_basis(
        "WinchCam_Pod", (0.0, 0.378, 0.045),
        (-1.0, 0.0, 0.0), (0.0, wc_c, wc_s), (0.0, wc_s, -wc_c),
        0.018, col, parent=root, display_type='ARROWS',
    )
    for o in [
        rc.create_box("WinchCam_Body", (0.036, 0.024, 0.028), (0.0, 0.0, 0.002), mats["alu_dark"], col, bevel=0.0032),
        rc.create_cyl("WinchCam_Barrel", 0.0102, 0.010, (0.0, 0.0, -0.015), (0, 0, 1), mats["alu_silver"], col, 24, bevel=0.0010),
        rc.create_cyl("WinchCam_Bezel", 0.0108, 0.0026, (0.0, 0.0, -0.0195), (0, 0, 1), mats["alu_blue"], col, 24, bevel=0.0006),
        rc.create_cyl("WinchCam_Glass", 0.0082, 0.0020, (0.0, 0.0, -0.0206), (0, 0, 1), mats["lens"], col, 24),
        rc.create_box("WinchCam_Visor", (0.038, 0.0024, 0.014), (0.0, 0.0125, -0.010), mats["bb_hatch"], col, bevel=0.0006),
        rc.create_cyl("WinchCam_LED", 0.0018, 0.0016, (-0.012, 0.007, -0.0122), (0, 0, 1), mats["led_status_cyan"], col, 10),
    ]:
        o.parent = wpiv
    w_anch = rc.add_empty("WinchCam_Anchor", (0.0, 0.0, -0.026), (0.0, 0.0, 0.0), 0.016, col, parent=None, display_type='ARROWS')
    w_anch.parent = wpiv


# ---------------------------------------------------------------------------
# 4) 2x Blue Robotics M200 Weedless Open Stern Propellers (NEVER Waterjet!)
# ---------------------------------------------------------------------------
def _build_m200_weedless_prop_mesh(name, spin_dir, mat):
    """Sculpted 3-blade swept anti-fouling weedless open M200 propeller (Godot Z spin axis!)."""
    bm = bmesh.new()

    # Conical hydrodynamic spinner hub along Godot Z (z in [-0.014, +0.020])
    hub_prof = [
        (0.0, -0.014), (0.0155, -0.014), (0.0162, -0.010), (0.0158, 0.006),
        (0.0125, 0.014), (0.0065, 0.019), (0.0, 0.021),
    ]
    segs_h = 28
    h_rings = []
    for (r, z) in hub_prof:
        if r <= 1e-6:
            h_rings.append([bm.verts.new(rc.g2b((0.0, 0.0, z)))])
        else:
            h_rings.append([bm.verts.new(rc.g2b((r * math.cos(2.0 * math.pi * s / segs_h),
                                                 r * math.sin(2.0 * math.pi * s / segs_h), z))) for s in range(segs_h)])
    for i in range(len(h_rings) - 1):
        r0, r1 = h_rings[i], h_rings[i + 1]
        if len(r0) == 1:
            for s in range(segs_h):
                bm.faces.new((r0[0], r1[s], r1[(s + 1) % segs_h]))
        elif len(r1) == 1:
            for s in range(segs_h):
                bm.faces.new((r0[s], r1[0], r0[(s + 1) % segs_h]))
        else:
            for s in range(segs_h):
                sn = (s + 1) % segs_h
                bm.faces.new((r0[s], r1[s], r1[sn], r0[sn]))

    # 3 swept-back anti-fouling weedless hydrofoil blades (r = 0.013 -> 0.043 m -> Ø86 mm real M200!)
    r_hub = 0.0135
    r_tip = 0.0430
    slices = 11
    sd = 1.0 if spin_dir >= 0 else -1.0

    # Normalized cambered foil cross-section (u along chord [-0.5..+0.5], v thickness)
    foil_uv = [
        (-0.50,  0.00),
        (-0.22,  0.46),
        ( 0.16,  0.40),
        ( 0.50,  0.00),
        ( 0.16, -0.26),
        (-0.22, -0.24),
    ]

    for bi in range(3):
        base_ang = bi * 2.0 * math.pi / 3.0
        prev_ring = None
        for si in range(slices + 1):
            t = si / slices
            r = r_hub + (r_tip - r_hub) * (t ** 0.94)
            # Weedless teardrop chord envelope: wide mid-blade, smoothly rounded anti-snag tip
            env = math.sin(math.pi * (0.14 + 0.82 * t)) ** 0.78
            chord = 0.0255 * max(0.24, env)
            thick = (0.0038 - 0.0022 * (t ** 0.85))
            # Hydrodynamic blade twist (steep at root, fine at tip)
            pitch = math.radians(38.0 - 19.0 * t) * sd
            # High backward weedless skew (sweeps leading edge smoothly aft so kelp slides off!)
            skew_ang = base_ang - sd * math.radians(40.0 * (t ** 1.45))
            rake_z = 0.001 + 0.0065 * (t ** 1.35)

            cs, ss = math.cos(skew_ang), math.sin(skew_ang)
            cp, sp = math.cos(pitch), math.sin(pitch)
            ring_v = []
            for (u, v) in foil_uv:
                # Chord axis in tangent plane, thickness normal to chord
                tang = u * chord * cp - v * thick * sp
                z_loc = u * chord * sp + v * thick * cp + rake_z
                # Map (radial=r, tangent=tang) into Godot XY plane
                gx = r * cs - tang * ss
                gy = r * ss + tang * cs
                ring_v.append(bm.verts.new(rc.g2b((gx, gy, z_loc))))
            if prev_ring is not None:
                nf = len(foil_uv)
                for k in range(nf):
                    kn = (k + 1) % nf
                    bm.faces.new((prev_ring[k], ring_v[k], ring_v[kn], prev_ring[kn]))
            prev_ring = ring_v
        # Smooth rounded tip cap
        ftip = bm.faces.new(prev_ring)
        bmesh.ops.triangulate(bm, faces=[ftip], quad_method='BEAUTY', ngon_method='EAR_CLIP')

    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=2e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    rc.apply_smooth_angle(mesh, 46.0)
    mesh.materials.append(mat)
    return mesh


def _build_m200_propulsion(mats, col, root):
    """2x Blue Robotics M200 open weedless stern thrusters under twin pontoons."""
    prop_cw = _build_m200_weedless_prop_mesh("M200_PropMesh_CW", +1, mats["m200_prop"])
    prop_ccw = _build_m200_weedless_prop_mesh("M200_PropMesh_CCW", -1, mats["m200_prop"])

    for tag, ptag, side, sdir, pmesh in [
        ("M1_R", "Stbd", +1.0, +1, prop_cw),
        ("M2_L", "Port", -1.0, -1, prop_ccw),
    ]:
        tx = side * PONTOON_X
        ty = -0.145
        tz = 0.520

        # Exact required parent Empty: Mount_M1_R (+X) / Mount_M2_L (-X)
        em = rc.add_empty(f"Mount_{tag}", (tx, ty, tz), (0.0, 0.0, 0.0), 0.044, col, parent=root)

        # Hull underside mounting flange plate + 4 stainless hex bolts (y = -0.094)
        rc.create_box(f"M200_HullPlate_{ptag}", (0.046, 0.007, 0.092),
                      (tx, -0.093, 0.492), mats["alu_dark"], col, bevel=0.0018, parent=root)
        for ox in (-0.015, 0.015):
            for oz in (-0.032, 0.032):
                rc.add_bolt(f"Bolt_M200_{ptag}_{ox:+.3f}_{oz:+.3f}",
                            (tx + ox, -0.097, 0.492 + oz), (0, -1, 0), 0.0024, mats["steel"], col, parent=root)

        # Swept hydrodynamic CNC aluminum skeg strut (Exact name: M200_Strut_Port / M200_Strut_Stbd)
        strut_poly = rc.round_poly_2d([
            (0.452, -0.092), (0.530, -0.092),
            (0.518, -0.138), (0.478, -0.138),
        ], 0.005, 4)
        rc.create_2d_plate(f"M200_Strut_{ptag}", strut_poly, [], 0.011, 0.0036, 'YZ', tx,
                           mats["bb_alu"], col, parent=root, bevel_res=3)

        # Streamlined M200 brushless torpedo motor housing (parented cleanly to Mount_M1_R / Mount_M2_L)
        motor_prof = [
            (0.0, -0.068), (0.008, -0.066), (0.016, -0.058), (0.0215, -0.045),
            (0.0225, -0.036), (0.0225, -0.012), (0.0210, -0.010), (0.0210, 0.008),
            (0.0225, 0.010), (0.0225, 0.016), (0.0175, 0.019), (0.0, 0.019),
        ]
        m_can = rc.create_lathe(f"M200_MotorCan_{ptag}", motor_prof, (0.0, 0.0, 0.0), (0, 0, 1),
                                36, mats["alu_dark"], col, parent=None, closed_profile=False)
        m_can.parent = em

        # Exposed copper/silver brushless stator cooling ring (signature M200 mechanical detail!)
        s_cu = rc.create_cyl(f"M200_StatorCopper_{ptag}", 0.0218, 0.014, (0.0, 0.0, -0.001), (0, 0, 1),
                             mats["copper"], col, 32, bevel=0.0006)
        s_cu.parent = em
        for rz in (-0.006, 0.004):
            s_rib = rc.create_cyl(f"M200_StatorRing_{ptag}_{rz:+.3f}", 0.0228, 0.0028, (0.0, 0.0, rz), (0, 0, 1),
                                  mats["alu_silver"], col, 32, bevel=0.0005)
            s_rib.parent = em

        # Billet clamp collar joining strut into motor can + weed-deflector nose cap
        collar = rc.create_box(f"M200_ClampCollar_{ptag}", (0.026, 0.022, 0.040), (0.0, 0.019, -0.022),
                               mats["alu_titanium"], col, bevel=0.0024)
        collar.parent = em
        nose_ring = rc.create_cyl(f"M200_NoseRing_{ptag}", 0.0205, 0.004, (0.0, 0.0, -0.046), (0, 0, 1),
                                  mats["alu_blue"], col, 28, bevel=0.0006)
        nose_ring.parent = em

        # Stainless propeller drive shaft + EXACT REQUIRED spinning pivot (M1_R_Propeller / M2_L_Propeller)
        shaft = rc.create_cyl(f"M200_Shaft_{ptag}", 0.0045, 0.014, (0.0, 0.0, 0.022), (0, 0, 1), mats["steel"], col, 16)
        shaft.parent = em

        prop_piv = rc.add_empty(f"{tag}_Propeller", (0.0, 0.0, 0.026), (0.0, 0.0, 0.0), 0.026, col, parent=None, display_type='PLAIN_AXES')
        prop_piv.parent = em
        prop_piv.rotation_mode = 'XYZ'
        prop_piv.rotation_euler = (0.0, 0.35 if sdir > 0 else -0.55, 0.0)  # subtle non-aligned rest phase around Godot Z

        po = bpy.data.objects.new(f"{tag}_PropMesh", pmesh)
        rc.link_obj(po, col)
        rc.add_edge_split_sharp(po)
        po.parent = prop_piv

        # 3 micro stainless spinner bolts on prop hub aft cone
        for bi in range(3):
            a = bi * 2.0 * math.pi / 3.0 + math.pi / 3.0
            bo = rc.add_bolt(f"Bolt_Prop_{tag}_{bi}", (0.009 * math.cos(a), 0.009 * math.sin(a), 0.014),
                             (0, 0, 1), 0.0014, mats["steel"], col)
            bo.parent = prop_piv

        # Waterproof transom penetrator + curved EPDM motor cable loop routed cleanly ABOVE M200 prop disc!
        rc.add_penetrator(f"Pen_M200_{ptag}", (tx, -0.022, 0.596), (0, 0, 1), mats, col, root, scale=0.92, silver=True)
        rc.create_cable(f"Cable_M200_{ptag}", [
            (tx, -0.022, 0.618),
            (tx, -0.062, 0.620),
            (tx, -0.094, 0.590),
            (tx, -0.096, 0.548),
            (tx, -0.100, 0.520),
        ], 0.0038, mats["rubber"], col, parent=root, bevel_res=5, res_u=14)


# ---------------------------------------------------------------------------
# 5) Toggleable Slung Recessed Stern ROV Cradle Bay + Straps + Winch A-Frame
# ---------------------------------------------------------------------------
def _build_lock_strap(name, z_pos, mats, col, parent):
    """Smooth continuous flat-ribbon hi-vis tactical ratchet strap arcing over ROV cradle bay."""
    # Control profile across X-Y from Port D-ring (-0.264, 0.114) over ROV crown (0.0, 0.235) to Stbd D-ring
    pts_xy = [
        (-0.264, 0.114),
        (-0.238, 0.158),
        (-0.202, 0.204),
        (-0.156, 0.224),
        (-0.088, 0.233),
        ( 0.000, 0.235),
        ( 0.088, 0.233),
        ( 0.156, 0.224),
        ( 0.202, 0.204),
        ( 0.238, 0.158),
        ( 0.264, 0.114),
    ]
    half_w = 0.013   # 26 mm wide webbing
    half_t = 0.0022  # 4.4 mm thick webbing
    rings = []
    n = len(pts_xy)
    for i, (x, y) in enumerate(pts_xy):
        p0 = Vector(pts_xy[max(0, i - 1)])
        p1 = Vector(pts_xy[min(n - 1, i + 1)])
        tang = (p1 - p0).normalized()
        nrm = Vector((-tang.y, tang.x))  # outward normal pointing UP/OUT
        if nrm.y < 0:
            nrm = -nrm
        ox, oy = nrm.x * half_t, nrm.y * half_t
        rings.append([
            (x - ox, y - oy, z_pos - half_w),
            (x + ox, y + oy, z_pos - half_w),
            (x + ox, y + oy, z_pos + half_w),
            (x - ox, y - oy, z_pos + half_w),
        ])
    rc.create_loft_solid(f"{name}_Webbing", rings, mats["lock_strap"], col, parent=parent, angle_deg=36.0)

    # CNC Anodized Aluminum Ratchet Cam Buckle at top crest (0.0, 0.238, z_pos)
    rc.create_box(f"{name}_BuckleBody", (0.044, 0.012, 0.032), (0.0, 0.239, z_pos), mats["alu_dark"], col, bevel=0.0020, parent=parent)
    rc.create_box(f"{name}_BuckleLever", (0.024, 0.015, 0.022), (0.005, 0.242, z_pos), mats["bb_alu"], col, bevel=0.0018, parent=parent)
    rc.create_cyl(f"{name}_BucklePin", 0.0022, 0.034, (-0.010, 0.241, z_pos), (0, 0, 1), mats["steel"], col, 12, parent=parent)

    # Stainless end hooks clipping cleanly onto Port & Stbd D-rings
    for side in (-1.0, 1.0):
        rc.create_box(f"{name}_Hook_{side:+.0f}", (0.012, 0.014, 0.024),
                      (side * 0.264, 0.118, z_pos), mats["steel"], col, rot_deg_g=(0, 0, side * 28.0), bevel=0.0016, parent=parent)


def _build_carrier_cradle_and_winch(mats, col, root):
    # Toggleable parent group for entire ROV carrier bay, straps, winch A-frame & USBL
    cg = rc.add_empty("Carrier_LARS_Cradle", (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), 0.05, col, parent=root, display_type='PLAIN_AXES')

    # 1) Slung Recessed Perforated Carbon-Fiber ROV Cradle Tray (z in [+0.080, +0.560], x in [-0.210, +0.210], floor y = +0.024)
    tray_outer = rc.round_poly_2d([
        (-0.208, 0.080), (0.208, 0.080), (0.208, 0.560), (-0.208, 0.560),
    ], 0.014, 4)
    tray_holes = []
    for hx in (-0.095, 0.095):
        for hz in (0.165, 0.275, 0.385, 0.495):
            tray_holes.append(rc.stadium_2d(hx, hz, 0.092, 0.028, angle_deg=0.0, segs=8))
    rc.create_2d_plate("Cradle_CarbonTray", tray_outer, tray_holes, 0.008, 0.0016, 'XZ', 0.024,
                       mats["carbon"], col, parent=cg, bevel_res=2)

    # Perimeter brushed-aluminum structural tray cross-bars & forward rubber stop bumper
    for btag, bz in [("Fwd", 0.092), ("Mid", 0.320), ("Aft", 0.548)]:
        rc.create_box(f"Cradle_Cross_{btag}", (0.416, 0.012, 0.018), (0.0, 0.018, bz), mats["alu_dark"], col, bevel=0.0018, parent=cg)
    rc.create_box("Cradle_FwdStopPad", (0.280, 0.032, 0.018), (0.0, 0.044, 0.092), mats["rubber"], col, bevel=0.0032, parent=cg)
    rc.create_box("Cradle_FwdLatchJaw", (0.048, 0.018, 0.022), (0.0, 0.046, 0.106), mats["alu_red"], col, bevel=0.0020, parent=cg)

    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        # Side aluminum perimeter frame rail
        rc.create_box(f"Cradle_SideRail_{tag}", (0.014, 0.016, 0.484), (side * 0.204, 0.026, 0.320), mats["bb_alu"], col, bevel=0.0020, parent=cg)

        # Twin longitudinal rubber skid rest pads (top surface = y +0.036 m EXACTLY!)
        rc.create_box(f"Cradle_SkidPad_{tag}", (0.034, 0.008, 0.440), (side * 0.132, 0.032, 0.325), mats["rubber"], col, bevel=0.0022, parent=cg)

        # Angled rubberized V-chock bumper rails at x = +/-0.195 m (0.39 m -> 0.507 m world clearance for KOBRA-6!)
        rc.create_box(f"Cradle_VChockBack_{tag}", (0.008, 0.056, 0.415),
                      (side * 0.202, 0.062, 0.325), mats["alu_dark"], col, rot_deg_g=(0, 0, side * 12.0), bevel=0.0014, parent=cg)
        rc.create_box(f"Cradle_VChockPad_{tag}", (0.014, 0.050, 0.405),
                      (side * 0.193, 0.064, 0.325), mats["rubber"], col, rot_deg_g=(0, 0, side * 12.0), bevel=0.0032, parent=cg)

        # Red CNC side capture locking jaws
        rc.create_box(f"Cradle_LockJaw_{tag}", (0.014, 0.022, 0.044),
                      (side * 0.184, 0.072, 0.215), mats["alu_red"], col, bevel=0.0022, parent=cg)

        # Strong CNC aluminum pontoon hanger brackets suspending cradle tray from inner pontoon deck shoulders
        for hi, hz in enumerate((0.160, 0.445)):
            # Vertical drop leg outside cradle side rail
            rc.create_box(f"Cradle_HangerVert_{tag}_{hi}", (0.014, 0.088, 0.032),
                          (side * 0.214, 0.064, hz), mats["bb_alu"], col, bevel=0.0020, parent=cg)
            # Horizontal top flange bolted onto inner pontoon shoulder (x = 0.207..0.282, clear of aft hatch at 0.291!)
            rc.create_box(f"Cradle_HangerTop_{tag}_{hi}", (0.072, 0.010, 0.036),
                          (side * 0.244, 0.107, hz), mats["bb_alu"], col, bevel=0.0018, parent=cg)
            # Gusset web
            rc.create_box(f"Cradle_HangerGusset_{tag}_{hi}", (0.018, 0.028, 0.020),
                          (side * 0.228, 0.092, hz), mats["alu_dark"], col, rot_deg_g=(0, 0, -side * 38.0), bevel=0.0014, parent=cg)
            for oz in (-0.010, 0.010):
                rc.add_bolt(f"Bolt_CH_{tag}_{hi}_{oz:+.3f}", (side * 0.264, 0.112, hz + oz),
                            (0, 1, 0), 0.0026, mats["steel"], col, parent=cg)

        # 4 Stainless tie-down D-rings (2 per pontoon at z = 0.240 and z = 0.420 — matching locking straps!)
        for di, dz in enumerate((0.240, 0.420)):
            rc.create_box(f"DRing_Plate_{tag}_{di}", (0.022, 0.0045, 0.032),
                          (side * 0.264, 0.107, dz), mats["steel"], col, bevel=0.0010, parent=cg)
            rc.create_cyl(f"DRing_Loop_{tag}_{di}", 0.0085, 0.0038,
                          (side * 0.264, 0.114, dz), (0, 0, 1), mats["steel"], col, 16, bevel=0.0008, parent=cg)
            for oz in (-0.010, 0.010):
                rc.add_bolt(f"Bolt_DR_{tag}_{di}_{oz:+.3f}", (side * 0.264, 0.1095, dz + oz),
                            (0, 1, 0), 0.0018, mats["steel"], col, parent=cg)

        # Flared stern entry guides + EXACT REQUIRED GuideBeacon_-1 / GuideBeacon_+1 (LED_RecoveryGreen)
        rc.create_box(f"Cradle_Flare_{tag}", (0.010, 0.042, 0.064),
                      (side * 0.220, 0.052, 0.580), mats["alu_dark"], col, rot_deg_g=(0, side * 26.0, 0), bevel=0.0020, parent=cg)
        rc.create_cyl(f"GuideBeaconCollar_{tag}", 0.0092, 0.008,
                      (side * 0.228, 0.078, 0.594), (0, 1, 0), mats["alu_dark"], col, 18, bevel=0.0012, parent=cg)
        rc.create_cyl(f"GuideBeacon_{side:+.0f}", 0.0072, 0.016,
                      (side * 0.228, 0.089, 0.594), (0, 1, 0), mats["led_green_bright"], col, 18, bevel=0.0022, parent=cg)

    # Exact required flush KOBRA-6 lock anchor empty: (0.0, 0.144, 0.330)
    rc.add_empty("Carrier_Cradle_Lock", (0.0, 0.144, 0.330), (0.0, 0.0, 0.0), 0.042, col, parent=cg, display_type='ARROWS')

    # 2) Toggleable Twin High-Vis Ratcheting Locking Straps (Exact Required Node Name: Cradle_LockStraps)
    straps_grp = rc.add_empty("Cradle_LockStraps", (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), 0.032, col, parent=cg, display_type='PLAIN_AXES')
    _build_lock_strap("LockStrap_Fwd", 0.240, mats, col, straps_grp)
    _build_lock_strap("LockStrap_Aft", 0.420, mats, col, straps_grp)

    # 3) Swept Brushed-Aluminum Stern Winch A-Frame Gantry (z = +0.52..+0.64, top crossbar y = +0.345)
    # Exact required node name: Carrier_AFrame_Pivot
    af_z0 = 0.540
    af_y0 = 0.118
    af_top_y = 0.345
    af_top_z = 0.616
    af_piv = rc.add_empty("Carrier_AFrame_Pivot", (0.0, af_y0, af_z0), (0.0, 0.0, 0.0), 0.040, col, parent=cg, display_type='ARROWS')

    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        xc = side * PONTOON_X
        # Heavy CNC gunmetal A-frame base deck brackets bolted onto aft pontoon decks
        rc.create_box(f"AF_BasePlate_{tag}", (0.056, 0.012, 0.116), (xc, 0.109, 0.534), mats["alu_dark"], col, bevel=0.0022, parent=cg)
        rc.create_box(f"AF_HingeClevis_{tag}", (0.034, 0.028, 0.034), (xc, 0.122, af_z0), mats["alu_titanium"], col, bevel=0.0020, parent=cg)
        rc.create_box(f"AF_BraceClevis_{tag}", (0.024, 0.020, 0.024), (xc, 0.119, 0.492), mats["alu_titanium"], col, bevel=0.0018, parent=cg)
        for ox in (-0.018, 0.018):
            for oz in (-0.044, 0.044):
                rc.add_bolt(f"Bolt_AFBase_{tag}_{ox:+.3f}_{oz:+.3f}", (xc + ox, 0.115, 0.534 + oz),
                            (0, 1, 0), 0.0028, mats["steel"], col, parent=cg)

        # Main swept brushed-aluminum A-frame tubular leg (local coords in Carrier_AFrame_Pivot!)
        p0 = Vector((xc, 0.0, 0.0))
        p1 = Vector((side * 0.278, af_top_y - af_y0, af_top_z - af_z0))
        dv = p1 - p0
        leg = rc.create_cyl(f"AF_Leg_{tag}", 0.0125, dv.length, tuple(0.5 * (p0 + p1)), tuple(dv.normalized()),
                            mats["bb_alu"], col, 22, bevel=0.0014)
        leg.parent = af_piv

        # Forward diagonal stabilizer strut from pontoon base forward ear (z = 0.492) up to upper A-frame leg
        pa = Vector((xc, 0.0, 0.492 - af_z0))
        pb = p0 + dv * 0.72
        da = pb - pa
        brace = rc.create_cyl(f"AF_Brace_{tag}", 0.0080, da.length, tuple(0.5 * (pa + pb)), tuple(da.normalized()),
                              mats["alu_dark"], col, 16, bevel=0.0010)
        brace.parent = af_piv

        # CNC corner gusset knuckle at top crossbar junction
        knuck = rc.create_box(f"AF_CornerKnuckle_{tag}", (0.030, 0.034, 0.034),
                              (side * 0.278, af_top_y - af_y0, af_top_z - af_z0), mats["alu_dark"], col, bevel=0.0026)
        knuck.parent = af_piv

    # Top horizontal brushed-aluminum crossbar + machined stainless sheave fairlead pulley
    # Sheave wheel sits cleanly BELOW crossbar at world (0.0, 0.314, 0.610), r=0.015 -> aft tangent at exact z=0.625!
    dy_top = af_top_y - af_y0
    dz_top = af_top_z - af_z0
    sh_dy = 0.314 - af_y0
    sh_dz = 0.610 - af_z0
    for o in [
        rc.create_cyl("AF_TopCrossbar", 0.0145, 0.590, (0.0, dy_top, dz_top), (1, 0, 0), mats["bb_alu"], col, 24, bevel=0.0016),
        rc.create_box("AF_SheaveCheek_L", (0.0045, 0.038, 0.026), (-0.010, dy_top - 0.018, sh_dz + 0.004), mats["alu_dark"], col, bevel=0.0012),
        rc.create_box("AF_SheaveCheek_R", (0.0045, 0.038, 0.026), ( 0.010, dy_top - 0.018, sh_dz + 0.004), mats["alu_dark"], col, bevel=0.0012),
        rc.create_cyl("AF_SheavePulley", 0.0155, 0.011, (0.0, sh_dy, sh_dz), (1, 0, 0), mats["steel"], col, 28, bevel=0.0022),
        rc.create_cyl("AF_SheavePin", 0.0040, 0.026, (0.0, sh_dy, sh_dz), (1, 0, 0), mats["alu_silver"], col, 14),
        rc.create_cyl("AF_WorkLED", 0.008, 0.008, (0.115, dy_top - 0.012, dz_top), (0, -1, 0), mats["led_white"], col, 16),
    ]:
        o.parent = af_piv

    # Motorized Yellow Coiled Tether Winch Drum (Exact Required Node Name: Carrier_Winch_Drum)
    wx, wy, wz = 0.0, 0.304, 0.576
    drum_r = 0.031
    drum_l = 0.148
    for side in (-1.0, 1.0):
        # Cheek hangar plates suspending winch cleanly below A-frame top crossbar
        cheek = rc.create_box(f"Winch_Cheek_{side:+.0f}", (0.008, 0.070, 0.068),
                              (side * (drum_l * 0.5 + 0.008), wy - af_y0 + 0.016, wz - af_z0 + 0.018),
                              mats["alu_dark"], col, bevel=0.0018)
        cheek.parent = af_piv
        flange = rc.create_cyl(f"Winch_Flange_{side:+.0f}", drum_r + 0.011, 0.005,
                               (side * (drum_l * 0.5), wy - af_y0, wz - af_z0), (1, 0, 0),
                               mats["bb_alu"], col, 32, bevel=0.0012)
        flange.parent = af_piv

    dpiv = rc.add_empty("Carrier_Winch_Drum", (wx, wy - af_y0, wz - af_z0), (0, 0, 0), 0.032, col, parent=None, display_type='ARROWS')
    dpiv.parent = af_piv
    coils = rc.create_cyl("Winch_TetherCoils", drum_r, drum_l - 0.004, (0, 0, 0), (1, 0, 0), mats["tether_coil"], col, 36, bevel=0.003)
    coils.parent = dpiv

    for o in [
        rc.create_cyl("Winch_Gearbox", drum_r * 0.62, 0.024, (-drum_l * 0.5 - 0.022, wy - af_y0, wz - af_z0), (1, 0, 0), mats["alu_silver"], col, 24, bevel=0.0018),
        rc.create_cyl("Winch_Motor", drum_r * 0.56, 0.038, (-drum_l * 0.5 - 0.052, wy - af_y0, wz - af_z0), (1, 0, 0), mats["alu_dark"], col, 24, bevel=0.0020),
        rc.create_cyl("Winch_EndCap", 0.012, 0.012, (drum_l * 0.5 + 0.015, wy - af_y0, wz - af_z0), (1, 0, 0), mats["alu_red"], col, 18, bevel=0.0016),
    ]:
        o.parent = af_piv

    # Exact Required Empty: Carrier_Tether_WinchPoint at world (0.0, 0.305, 0.625)
    bpy.context.view_layer.update()
    rc.add_empty("Carrier_Tether_WinchPoint", (0.0, 0.305, 0.625), (0.0, 0.0, 0.0), 0.026, col, parent=af_piv, display_type='ARROWS')

    # Yellow tether line paying out tangent from drum top -> over stainless sheave -> straight through WinchPoint (0,0.305,0.625)
    pw0 = Vector((0.0, wy + drum_r - 0.002, wz))
    pw1 = Vector((0.0, 0.314 + 0.0145, 0.610))
    pw2 = Vector((0.0, 0.314, 0.625))
    pw3 = Vector((0.0, 0.194, 0.625))
    for si, (a, b) in enumerate([(pw0, pw1), (pw1, pw2), (pw2, pw3)]):
        ds = b - a
        rc.create_cyl(f"Tether_Seg_{si}", 0.0030, ds.length, tuple(0.5 * (a + b)), tuple(ds.normalized()),
                      mats["tether_line"], col, 12, bevel=0.0, parent=cg)
    rc.create_cyl("Tether_HookSwivel", 0.0080, 0.020, (0.0, 0.202, 0.625), (0, 1, 0), mats["steel"], col, 16, bevel=0.0020, parent=cg)
    rc.create_cyl("Tether_HookShackle", 0.0095, 0.0055, (0.0, 0.187, 0.625), (1, 0, 0), mats["alu_red"], col, 16, bevel=0.0014, parent=cg)

    # 4) Compact USBL Transducer Pole tucked neatly on inner Starboard pontoon aft (Exact Name: USBL_Head)
    ux, uz = 0.264, 0.610
    rc.create_box("USBL_TransomClamp", (0.038, 0.022, 0.026), (0.280, 0.098, 0.598), mats["alu_dark"], col, bevel=0.0020, parent=cg)
    for ox in (-0.010, 0.010):
        rc.add_bolt(f"Bolt_USBL_{ox:+.3f}", (0.280 + ox, 0.109, 0.598), (0, 1, 0), 0.0022, mats["steel"], col, parent=cg)
    rc.create_cable("USBL_Cable", [
        (ux, 0.106, uz), (0.282, 0.114, 0.594), (0.305, 0.104, 0.576),
    ], 0.0024, mats["rubber"], col, parent=cg, bevel_res=4, res_u=10)
    rc.create_cyl("USBL_Pole", 0.0058, 0.195, (ux, 0.005, uz), (0, 1, 0), mats["steel"], col, 16, parent=cg)
    rc.create_cyl("USBL_Head", 0.0145, 0.030, (ux, -0.096, uz), (0, 1, 0), mats["alu_titanium"], col, 24, bevel=0.0028, parent=cg)
    rc.create_cyl("USBL_GoldRing", 0.0152, 0.0045, (ux, -0.090, uz), (0, 1, 0), mats["gold"], col, 24, parent=cg)
    rc.create_cyl("USBL_Dome", 0.0112, 0.0075, (ux, -0.112, uz), (0, 1, 0), mats["rubber"], col, 20, bevel=0.0028, parent=cg)


# ---------------------------------------------------------------------------
# 6) Hull-Mounted Modular Keel Sensors (Sensor_DVL_Pod & Sensor_Sonar_Pod)
# ---------------------------------------------------------------------------
def _build_keel_sensors(mats, col, root):
    # 1) Sensor_DVL_Pod at (-0.355, -0.118, -0.180): Water Linked DVL-A50 4-beam 22.5-deg Janus puck
    dvl_piv = rc.add_empty("Sensor_DVL_Pod", (-PONTOON_X, -0.118, -0.180), (0.0, 0.0, 0.0), 0.032, col, parent=root, display_type='ARROWS')
    for o in [
        # Bolted hydro-fairing mounting plate flush with port pontoon keel
        rc.create_cyl("DVL_MountFlange", 0.036, 0.006, (0.0, 0.003, 0.0), (0, 1, 0), mats["alu_dark"], col, 36, bevel=0.0014),
        rc.create_cyl("DVL_Body", 0.032, 0.018, (0.0, -0.008, 0.0), (0, 1, 0), mats["alu_dark"], col, 40, bevel=0.0022),
        rc.create_cyl("DVL_YellowCollar", 0.0330, 0.009, (0.0, -0.010, 0.0), (0, 1, 0), mats["alu_yellow"], col, 40, bevel=0.0016),
        rc.create_cyl("DVL_StatusLED", 0.0028, 0.002, (0.0, -0.0175, -0.020), (0, 1, 0), mats["led_green"], col, 12),
    ]:
        o.parent = dvl_piv
    for bi in range(4):
        a = bi * math.pi * 0.5 + math.pi * 0.25
        bo = rc.add_bolt(f"Bolt_DVL_{bi}", (0.031 * math.cos(a), 0.001, 0.031 * math.sin(a)), (0, -1, 0), 0.0018, mats["steel"], col)
        bo.parent = dvl_piv

    # 4 angled PiezoCeramic_Copper Janus transducer faces (22.5 deg outward!)
    tilt = math.radians(22.5)
    for i in range(4):
        a = i * math.pi * 0.5 + math.pi * 0.25
        ca, sa = math.cos(a), math.sin(a)
        ax = (ca * math.sin(tilt), -math.cos(tilt), sa * math.sin(tilt))
        pos = (0.0155 * ca, -0.0165, 0.0155 * sa)
        bez = rc.create_cyl(f"DVL_Bezel_{i}", 0.0092, 0.0065, pos, ax, mats["rubber"], col, 24, bevel=0.0010)
        bez.parent = dvl_piv
        p2 = (pos[0] + ax[0] * 0.0026, pos[1] + ax[1] * 0.0026, pos[2] + ax[2] * 0.0026)
        pz = rc.create_cyl(f"DVL_Piezo_{i}", 0.0072, 0.0028, p2, ax, mats["piezo"], col, 24, bevel=0.0005)
        pz.parent = dvl_piv

    # 2) Sensor_Sonar_Pod at (+0.355, -0.116, -0.180): Streamlined Multibeam Echosounder w/ Gold_Contact Window
    son_piv = rc.add_empty("Sensor_Sonar_Pod", (+PONTOON_X, -0.116, -0.180), (0.0, 0.0, 0.0), 0.032, col, parent=root, display_type='ARROWS')
    # Lofted streamlined hydrodynamic teardrop fairing (length 0.132 m, width 0.056 m, height 0.024 m)
    fair_st = [
        (-0.066, 0.004,  0.002, -0.006),
        (-0.050, 0.021,  0.002, -0.017),
        (-0.022, 0.028,  0.002, -0.022),
        ( 0.024, 0.028,  0.002, -0.022),
        ( 0.052, 0.020,  0.002, -0.016),
        ( 0.066, 0.005,  0.002, -0.006),
    ]
    f_rings = []
    for (z, hw, ytop, ybot) in fair_st:
        ym = 0.5 * (ytop + ybot)
        f_rings.append([
            (0.0, ybot, z), (hw * 0.72, ybot + 0.002, z), (hw, ym, z),
            (hw * 0.90, ytop, z), (-hw * 0.90, ytop, z), (-hw, ym, z), (-hw * 0.72, ybot + 0.002, z),
        ])
    fair_obj = rc.create_loft_solid("Sonar_Fairing", f_rings, mats["alu_dark"], col, parent=None, angle_deg=38.0)
    fair_obj.parent = son_piv

    # Recessed dark acoustic bezel + gleaming Gold_Contact multibeam transducer array window
    win_bez = rc.create_2d_plate("Sonar_WindowBezel", rc.stadium_2d(0.0, 0.0, 0.072, 0.030, 90.0, 10), [],
                                 0.004, 0.0010, 'XZ', -0.0215, mats["rubber"], col, parent=None)
    win_bez.parent = son_piv
    win_gold = rc.create_2d_plate("Sonar_AcousticWindow", rc.stadium_2d(0.0, 0.0, 0.060, 0.021, 90.0, 10), [],
                                  0.003, 0.0006, 'XZ', -0.0230, mats["gold"], col, parent=None)
    win_gold.parent = son_piv
    for o in [
        rc.create_box("Sonar_TrimBand", (0.054, 0.004, 0.044), (0.0, -0.006, 0.0), mats["alu_blue"], col, bevel=0.0010),
        rc.create_cyl("Sonar_StatusLED", 0.0024, 0.002, (0.0, -0.015, -0.046), (0, -0.45, -0.89), mats["led_status_cyan"], col, 12),
    ]:
        o.parent = son_piv
    for sx in (-0.018, 0.018):
        for sz in (-0.036, 0.036):
            bo = rc.add_bolt(f"Bolt_Sonar_{sx:+.3f}_{sz:+.3f}", (sx, -0.001, sz), (0, -1, 0), 0.0018, mats["steel"], col)
            bo.parent = son_piv


# ---------------------------------------------------------------------------
# Controlled Marine Showcase Studio (Highlights Cobalt HDPE & Brushed Alu!)
# ---------------------------------------------------------------------------
def _build_blueboat_studio(floor_y_g, scale=1.65):
    studio = rc.make_col("Studio")
    bm = bmesh.new()
    bmesh.ops.create_circle(bm, cap_ends=True, radius=7.5 * scale, segments=72)
    for v in bm.verts:
        v.co.z = floor_y_g
    mesh = bpy.data.meshes.new("StudioFloor")
    bm.to_mesh(mesh)
    bm.free()
    floor = bpy.data.objects.new("StudioFloor", mesh)
    rc.set_mat(floor, rc.make_pbr(
        "BlueBoat_StudioFloor", (0.036, 0.046, 0.060),
        roughness=0.38, coat=0.10, coat_rough=0.22, bevel_r=0.0, ao_strength=0.0,
    ))
    rc.link_obj(floor, studio)

    world = bpy.data.worlds.new("BlueBoatStudioWorld")
    bpy.context.scene.world = world
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputWorld')
    bg = nt.nodes.new('ShaderNodeBackground')
    tc = nt.nodes.new('ShaderNodeTexCoord')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    cr = nt.nodes.new('ShaderNodeValToRGB')
    cr.color_ramp.elements[0].position = 0.0
    cr.color_ramp.elements[0].color = (0.024, 0.032, 0.046, 1.0)
    cr.color_ramp.elements[1].position = 0.62
    cr.color_ramp.elements[1].color = (0.11, 0.14, 0.19, 1.0)
    nt.links.new(tc.outputs['Generated'], sep.inputs['Vector'])
    nt.links.new(sep.outputs['Z'], cr.inputs['Fac'])
    nt.links.new(cr.outputs['Color'], bg.inputs['Color'])
    bg.inputs['Strength'].default_value = 0.50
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

    add_area("KeySoftbox", (-1.18, 1.18, -1.06), (0.0, 0.14, 0.02), 14.5, (1.0, 0.97, 0.93), 0.72, 0.48, 64.0)
    add_area("FillStrip", (1.28, 0.72, -0.88), (0.0, 0.10, 0.02), 7.8, (0.82, 0.93, 1.0), 0.90, 0.36, 68.0)
    add_area("TopStrip", (0.0, 1.56, 0.06), (0.0, 0.16, 0.04), 10.8, (0.96, 0.98, 1.0), 0.24, 1.85, 52.0)
    add_area("EdgeRim_Port", (-1.52, 0.54, 0.22), (0.0, 0.06, 0.08), 10.5, (0.84, 0.95, 1.0), 1.65, 0.16, 54.0)
    add_area("EdgeRim_Stbd", (1.52, 0.54, 0.22), (0.0, 0.06, 0.08), 9.5, (0.98, 0.96, 0.94), 1.65, 0.16, 54.0)
    add_area("RearRim", (0.58, 0.88, 1.54), (0.0, 0.10, 0.26), 13.5, (0.80, 0.92, 1.0), 1.05, 0.34, 60.0)
    # Subtle low-angle under-hull fill so M200 props & DVL/Sonar pods read crisply in hero views
    add_area("UnderFill", (0.25, -0.10, 1.25), (0.0, -0.12, 0.35), 4.0, (0.86, 0.94, 1.0), 0.95, 0.22, 74.0)
    return studio


# ---------------------------------------------------------------------------
# Main Builder
# ---------------------------------------------------------------------------
def build_blueboat(out_dir, samples=24, do_render=True):
    rc.clear_caches()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    mats = rc.create_materials()
    _add_blueboat_materials(mats)

    col_root = rc.make_col("BLUEBOAT_CATAMARAN")
    root = rc.add_empty("BLUEBOAT_Root", (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), 0.08, col_root, display_type='PLAIN_AXES')

    grp_hull = rc.make_col("Pontoons_And_Hatches", col_root)
    grp_bridge = rc.make_col("Crossbeams_And_Bridge", col_root)
    grp_arch = rc.make_col("Arch_And_Optics", col_root)
    grp_prop = rc.make_col("M200_Propulsion", col_root)
    grp_cradle = rc.make_col("ROV_Carrier_Cradle", col_root)
    grp_sens = rc.make_col("Keel_Sensors", col_root)

    _build_pontoons(mats, grp_hull, root)
    _build_crossbeams_and_bridge(mats, grp_bridge, root)
    _build_arch_and_optics(mats, grp_arch, root)
    _build_m200_propulsion(mats, grp_prop, root)
    _build_carrier_cradle_and_winch(mats, grp_cradle, root)
    _build_keel_sensors(mats, grp_sens, root)

    bpy.context.view_layer.update()
    no, nt = rc.count_stats(col_root)
    print(f"[STATS] blueboat: {no} mesh objects, {nt:,} eval tris")

    # Verify every required Godot node name is present in the scene hierarchy
    required_nodes = [
        "Pontoon_Port", "Pontoon_Stbd",
        "CamTurret_Pan", "CamTurret_Tilt",
        "SpotLED_Port", "SpotLED_Stbd",
        "AuxBowCam_Module", "WinchCam_Pod", "WinchCam_Anchor",
        "Mount_M1_R", "Mount_M2_L", "M1_R_Propeller", "M2_L_Propeller",
        "M200_Strut_Port", "M200_Strut_Stbd",
        "Carrier_LARS_Cradle", "Carrier_AFrame_Pivot", "Carrier_Winch_Drum",
        "Carrier_Tether_WinchPoint", "Carrier_Cradle_Lock", "Cradle_LockStraps",
        "GuideBeacon_-1", "GuideBeacon_+1", "USBL_Head",
        "Sensor_DVL_Pod", "Sensor_Sonar_Pod",
    ]
    all_names = {o.name for o in rc._iter_col_objs(col_root)}
    missing = [n for n in required_nodes if n not in all_names]
    if missing:
        raise RuntimeError(f"Missing required BlueBoat nodes: {missing}")
    print(f"[VERIFY] All {len(required_nodes)} required Godot binding nodes verified present.")
    for anchor in (
        "CamTurret_Pan", "AuxBowCam_Module", "WinchCam_Pod", "WinchCam_Anchor",
        "Mount_M1_R", "Mount_M2_L", "M1_R_Propeller", "M2_L_Propeller",
        "Carrier_Cradle_Lock", "Carrier_Tether_WinchPoint",
        "Sensor_DVL_Pod", "Sensor_Sonar_Pod",
    ):
        o = bpy.data.objects[anchor]
        w_b = o.matrix_world.translation
        w_g = (w_b.x, w_b.z, -w_b.y)
        print(f"  [ANCHOR] {anchor:26s} godot=({w_g[0]:+.3f}, {w_g[1]:+.3f}, {w_g[2]:+.3f})")
    used_mats = sorted({m.name for o in rc._iter_col_objs(col_root) if o.type == 'MESH' for m in o.data.materials if m})
    print(f"[VERIFY] Exported materials ({len(used_mats)}): {', '.join(used_mats)}")

    os.makedirs(out_dir, exist_ok=True)
    out_glb = os.path.join(out_dir, "blueboat.glb")
    rc.export_glb(col_root, out_glb)
    glb_kb = os.path.getsize(out_glb) / 1024.0
    print(f"[EXPORT] {out_glb} ({glb_kb:.1f} KB)")

    floor_y = -0.192
    studio = _build_blueboat_studio(floor_y, scale=1.65)
    rc.configure_cycles(scene, samples=samples)
    scene.view_settings.exposure = -0.22
    out_blend = os.path.join(out_dir, "blueboat.blend")
    bpy.ops.wm.save_as_mainfile(filepath=out_blend)
    print(f"[SAVE] {out_blend}")

    if do_render:
        views = [
            ("blueboat_hero_front.png", (-1.52, 0.56, -1.60), (0.0, 0.12, 0.04), 48.0, 1440, 900),
            ("blueboat_hero_rear.png",  ( 1.52, 0.52,  1.76), (0.0, 0.11, 0.16), 48.0, 1440, 900),
            ("blueboat_side.png",       (-3.00, 0.18,  0.04), (0.0, 0.15, 0.04), 56.0, 1440, 820),
            ("blueboat_top_34.png",     (-1.16, 1.68, -1.20), (0.0, 0.10, 0.06), 48.0, 1440, 900),
        ]
        rc.render_views(scene, studio, os.path.join(out_dir, "renders_blueboat"), views)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--samples", type=int, default=24)
    ap.add_argument("--no-render", action="store_true")
    args = ap.parse_args(argv)

    out_dir = os.path.join(SCRIPT_DIR, "out")
    build_blueboat(out_dir, samples=args.samples, do_render=not args.no_render)


if __name__ == "__main__":
    main()
