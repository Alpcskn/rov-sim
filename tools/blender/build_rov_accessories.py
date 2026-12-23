#!/usr/bin/env python3
"""
ROVLab — Modular ROV Accessories & Swappable Tool Suite (15 Standalone GLBs).
Blender 5.3+ headless bpy -> individual origin-centered Godot-ready .glb files in
tools/blender/out/accessories/, master rov_accessories_pack.blend, and 6 Cycles
studio showcase plates in tools/blender/out/renders_accessories/.

Coordinate convention (Godot 3D meters):
  -Z = Forward (tool working tip / lens / laser)
  +Y = Up
  +X = Starboard

Catalog (exact match to rov_tool_manager.gd & hydrostatic_assembly.gd ACCESSORY_SPECS):
  Manipulators & Swappable Front Tools (unified Ø38 mm quick-change collar + toggleable RailClamp):
    1. acc_newton_gripper      — 4-bar parallel-linkage articulated subsea gripper (JawLeft/JawRight/GrabAnchor)
    2. acc_heavy_arm_5dof      — 5-DoF work-class manipulator arm (Joint1..4 + ToolQuickMount + JawLeft/JawRight)
    3. acc_rope_cutter         — Hooked C-anvil & scissor-shear rope/net cutter (CutterBlade/CutAnchor)
    4. acc_cleaning_brush      — Rotary wire-bristle biofouling brush & cavitation jets (BrushHead_Spin)
    5. acc_thermal_probe       — Hydrothermal vent thermocouple & radiation lance w/ 3-strut cage (ProbeTip)
    6. acc_lift_bag_dispenser  — Compact packed lift-bag canister + CO2 bottle + carabiner (ReleaseLatch)
    7. acc_lift_bag_inflated   — +22 kgf international-orange scalloped parachute lift bag (origin at shackle)
  Modular Sensors, Cameras, Lights, Power & Ballast:
    8. acc_ping360_sonar       — Ping360 mechanical scanning sonar (SonarHead +Y spin inside dark dome)
    9. acc_ping1d_altimeter    — Ping1D cobalt-blue anodized echosounder/altimeter (-Y down)
   10. acc_dvl_a50             — Water Linked DVL-A50 yellow/black 4-beam 22.5-deg piezo DVL (-Y down)
   11. acc_scaling_lasers      — Dual 532 nm green scaling lasers at exact 100 mm spacing (x = ±0.050 m)
   12. acc_aux_fixed_camera    — Compact rugged fixed subsea camera pod w/ tilt U-fork (CamLens_Origin)
   13. acc_lumen_led           — Standalone finned Lumen LED pod w/ U-yoke & split bar clamp
   14. acc_aux_battery_tube    — 3" finned aluminum 4S LiPo auxiliary battery tube w/ saddle cradles
   15. acc_ballast_weight      — 200 g chamfered machined lead trim weight w/ counterbored M4 bolts
"""

import argparse
import math
import os
import sys
import bpy
import bmesh
from mathutils import Vector, Euler, Quaternion

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import rov_common as rc


# ---------------------------------------------------------------------------
# Extra Accessory Materials
# ---------------------------------------------------------------------------
def _add_acc_materials(mats):
    mats["alu_blue"] = rc.make_pbr(
        "AnodizedAlu_CobaltBlue", (0.020, 0.14, 0.56),
        metallic=0.90, roughness=0.22, coat=0.14, coat_rough=0.12,
        bevel_r=0.00035, ao_dist=0.012, ao_strength=0.35,
    )
    mats["alu_yellow"] = rc.make_pbr(
        "AnodizedAlu_SafetyYellow", (0.82, 0.54, 0.012),
        metallic=0.25, roughness=0.26, coat=0.35, coat_rough=0.10,
        bevel_r=0.00035, ao_dist=0.012, ao_strength=0.35,
    )
    mats["pvc_orange"] = rc.make_pbr(
        "MarinePVC_RescueOrange", (0.86, 0.135, 0.008),
        metallic=0.0, roughness=0.30, coat=0.38, coat_rough=0.14,
        noise_scale=520.0, bump_strength=0.028, rough_var=0.045,
        bevel_r=0.0004, ao_dist=0.030, ao_strength=0.45,
    )
    mats["reflective_white"] = rc.make_pbr(
        "ReflectiveTape_SOLAS", (0.82, 0.86, 0.90),
        metallic=0.55, roughness=0.20, coat=0.45, coat_rough=0.08,
        bevel_r=0.0002, ao_strength=0.20,
    )
    mats["brass"] = rc.make_pbr(
        "MarineBrass_C360", (0.78, 0.54, 0.14),
        metallic=0.96, roughness=0.22, bevel_r=0.0003, ao_dist=0.010, ao_strength=0.32,
    )
    mats["piezo"] = rc.make_pbr(
        "PiezoCeramic_Copper", (0.64, 0.34, 0.16),
        metallic=0.68, roughness=0.26, coat=0.32, coat_rough=0.10,
        bevel_r=0.0002, ao_dist=0.008, ao_strength=0.30,
    )
    mats["blade_steel"] = rc.make_pbr(
        "BladeSteel_Polished316", (0.80, 0.83, 0.86),
        metallic=0.99, roughness=0.10, coat=0.20, coat_rough=0.05,
        bevel_r=0.00018, ao_dist=0.008, ao_strength=0.22,
    )
    mats["led_cyan"] = rc.make_pbr(
        "LED_TelemetryCyan", (0.04, 0.90, 1.0),
        roughness=0.10, emission=(0.06, 0.92, 1.0), emission_strength=6.0, bevel_r=0.0,
    )
    mats["led_laser_green"] = rc.make_pbr(
        "LED_Laser532nm", (0.04, 1.0, 0.18),
        roughness=0.08, emission=(0.08, 1.0, 0.22), emission_strength=10.0, bevel_r=0.0,
    )
    mats["nylon_webbing"] = rc.make_pbr(
        "NylonWebbing_Black", (0.016, 0.018, 0.022),
        roughness=0.78, noise_scale=1400.0, bump_strength=0.08, rough_var=0.06,
        bevel_r=0.0002, ao_strength=0.40,
    )
    # Tinted dark smoked translucent polyurethane dome for Ping360 (shows internal spinning SonarHead!)
    mat = bpy.data.materials.new("Ping360_AcousticDome")
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    rc._set_inp(bsdf, 'Base Color', (0.08, 0.10, 0.12, 1.0))
    rc._set_inp(bsdf, 'Roughness', 0.08)
    rc._set_inp(bsdf, 'IOR', 1.48)
    rc._set_inp(bsdf, 'Transmission Weight', 0.78)
    rc._set_inp(bsdf, 'Coat Weight', 0.65)
    rc._set_inp(bsdf, 'Coat Roughness', 0.04)
    transp = nt.nodes.new('ShaderNodeBsdfTransparent')
    transp.inputs['Color'].default_value = (0.38, 0.44, 0.48, 1.0)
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
    mats["ping_dome"] = mat


def _attach(obj, parent):
    """Attach object created with local coordinates directly to parent Empty."""
    obj.parent = parent
    return obj


# ---------------------------------------------------------------------------
# Keyframe & Kinematic Helpers (Godot 3D space -> Blender 5.3 NLA)
# ---------------------------------------------------------------------------
def _key_loc_g(obj, pos_g, frame):
    obj.location = rc.g2b(pos_g)
    obj.keyframe_insert(data_path='location', frame=frame)


def _key_rot_g(obj, rot_deg_g, frame, prev_q=None):
    obj.rotation_mode = 'QUATERNION'
    q = rc.grot_to_bmat(rot_deg_g).to_quaternion()
    q = rc.ensure_quat_continuity(prev_q, q)
    obj.rotation_quaternion = q
    obj.keyframe_insert(data_path='rotation_quaternion', frame=frame)
    return q


def _key_axis_angle_g(obj, axis_g, angle_deg, frame, prev_q=None):
    obj.rotation_mode = 'QUATERNION'
    q = Quaternion(rc.g2b(axis_g).normalized(), math.radians(angle_deg))
    q = rc.ensure_quat_continuity(prev_q, q)
    obj.rotation_quaternion = q
    obj.keyframe_insert(data_path='rotation_quaternion', frame=frame)
    return q


def _key_pose_g(obj, pos_g, rot_deg_g, frame, prev_q=None):
    _key_loc_g(obj, pos_g, frame)
    return _key_rot_g(obj, rot_deg_g, frame, prev_q=prev_q)


def _reset_obj_pose_g(obj, pos_g, rot_deg_g=(0.0, 0.0, 0.0)):
    obj.location = rc.g2b(pos_g)
    obj.rotation_mode = 'QUATERNION'
    obj.rotation_quaternion = rc.grot_to_bmat(rot_deg_g).to_quaternion()


def _add_spin_loop_nla(obj, track_name, axis_g, frames_end, action_name):
    """5-keyframe (0/90/180/270/360 deg) LINEAR hemisphere-continuous full rotation loop."""
    def _keys(o):
        prev_q = None
        for i, deg in enumerate((0.0, 90.0, 180.0, 270.0, 360.0)):
            f = round(frames_end * i / 4.0)
            prev_q = _key_axis_angle_g(o, axis_g, deg, f, prev_q=prev_q)
    rc.add_nla_clip(obj, track_name, action_name, _keys, 0, frames_end, interpolation='LINEAR')


def _build_helical_leadscrew(name, r_core, r_thread, length, turns, pos_g, mat, col, parent=None, segs=24):
    """Machined stainless helical leadscrew with g2b-baked vertices (Godot Z axis, identity rest rot)."""
    hl = length * 0.5
    n_rings = int(turns * 8) + 1
    bm = bmesh.new()
    rings = []
    for ri in range(n_rings):
        tz = ri / (n_rings - 1)
        z_local = -hl + tz * length
        # Smooth end chamfers so shaft threads blend cleanly into journal necks
        end_fade = min(1.0, tz / 0.12, (1.0 - tz) / 0.12)
        ring = []
        for s in range(segs):
            ang = 2.0 * math.pi * s / segs
            phase = (tz * turns - ang / (2.0 * math.pi)) % 1.0
            # Crisp trapezoidal thread ridge profile
            if phase < 0.18 or phase > 0.82:
                ridge = 1.0
            elif phase < 0.32:
                ridge = (0.32 - phase) / 0.14
            elif phase > 0.68:
                ridge = (phase - 0.68) / 0.14
            else:
                ridge = 0.0
            r = r_core + (r_thread - r_core) * ridge * end_fade
            ring.append(bm.verts.new(rc.g2b((r * math.cos(ang), r * math.sin(ang), z_local))))
        rings.append(ring)
    for ri in range(n_rings - 1):
        r0, r1 = rings[ri], rings[ri + 1]
        for s in range(segs):
            sn = (s + 1) % segs
            bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
    # Cap both ends
    fb = bm.faces.new(list(reversed(rings[0])))
    bmesh.ops.triangulate(bm, faces=[fb], quad_method='BEAUTY', ngon_method='EAR_CLIP')
    ft = bm.faces.new(rings[-1])
    bmesh.ops.triangulate(bm, faces=[ft], quad_method='BEAUTY', ngon_method='EAR_CLIP')
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    rc.apply_smooth_angle(mesh, 42.0)
    obj = bpy.data.objects.new(name, mesh)
    obj.location = rc.g2b(pos_g)
    obj.rotation_mode = 'QUATERNION'
    obj.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
    rc.set_mat(obj, mat)
    rc.link_obj(obj, col)
    rc.add_edge_split_sharp(obj)
    if parent is not None:
        rc.set_parent_keep(obj, parent)
    return obj


def _add_quick_mount(prefix, r_body, mats, col, root, with_clamp=True, clamp_z=(-0.024, -0.068), with_cable=True, r_strap=None):
    """Unified Ø38 mm 4-bolt CNC quick-change rear collar + standardized bottom RailClamp foot (y_foot = -0.034 m)."""
    r_fl = max(r_body + 0.002, 0.019)
    rc.create_cyl(f"{prefix}_QCollar", r_fl, 0.010, (0, 0, -0.005), (0, 0, 1), mats["alu_titanium"], col, 32, bevel=0.0014, parent=root)
    rc.create_lathe(f"{prefix}_QORing", [
        (r_fl + 0.0005 + 0.0012 * math.cos(2 * math.pi * k / 10), -0.005 + 0.0012 * math.sin(2 * math.pi * k / 10)) for k in range(10)
    ], (0, 0, 0), (0, 0, 1), 32, mats["oring"], col, parent=root)
    for bi in range(4):
        a = bi * math.pi * 0.5 + math.pi * 0.25
        rc.add_bolt(f"Bolt_{prefix}_Q_{bi}", ((r_fl - 0.004) * math.cos(a), (r_fl - 0.004) * math.sin(a), 0.0),
                    (0, 0, 1), 0.0022, mats["steel"], col, parent=root)
    if with_cable:
        rc.add_penetrator(f"{prefix}_Pen", (0.0, 0.004, 0.0), (0, 0, 1), mats, col, root, scale=0.82, silver=True)
        # Compact curved quick-disconnect whip tucked tight to starboard with a real inline WetLink plug
        rc.create_cable(f"{prefix}_Pigtail", [
            (0.0, 0.004, 0.018), (0.018, -0.008, 0.032), (0.038, -0.018, 0.042),
        ], 0.0030, mats["rubber"], col, parent=root, bevel_res=5, res_u=12)
        rc.create_cyl(f"{prefix}_PlugBody", 0.0046, 0.011, (0.042, -0.020, 0.044), (0.82, -0.40, 0.40), mats["alu_silver"], col, 6, bevel=0.0008, parent=root)
        rc.create_cyl(f"{prefix}_PlugCap", 0.0042, 0.005, (0.048, -0.023, 0.047), (0.82, -0.40, 0.40), mats["alu_dark"], col, 16, bevel=0.0008, parent=root)
    if with_clamp:
        cg = rc.add_empty("RailClamp", (0, 0, 0), (0, 0, 0), 0.018, col, parent=root, display_type='PLAIN_AXES')
        rs = r_strap if r_strap is not None else (r_body + 0.0036)
        y_foot = -0.034
        foot_t = 0.005
        # Standardized CNC bottom mounting foot plate (36x58 mm, flat bottom at y = -0.034 m, 4x M4 bolts at ±0.013 x -0.024/-0.068)
        rc.create_box(f"{prefix}_FootPlate", (0.036, foot_t, 0.058), (0.0, y_foot + foot_t * 0.5, -0.046),
                      mats["alu_silver"], col, bevel=0.0012, parent=cg)
        for ci, cz in enumerate(clamp_z):
            rc.create_cyl(f"{prefix}_CClamp_{ci}", rs, 0.010, (0, 0, cz), (0, 0, 1), mats["alu_dark"], col, 32, bevel=0.0014, parent=cg)
            # Vertical saddle riser connecting bottom of cylindrical strap down onto the universal foot plate
            y_bot_strap = -rs + 0.003
            y_top_foot = y_foot + foot_t
            riser_h = max(0.004, y_bot_strap - y_top_foot + 0.004)
            rc.create_box(f"{prefix}_CRiser_{ci}", (0.018, riser_h, 0.012),
                          (0.0, y_top_foot + riser_h * 0.5 - 0.001, cz), mats["alu_titanium"], col, bevel=0.0012, parent=cg)
            for sx in (-0.013, 0.013):
                rc.add_bolt(f"Bolt_{prefix}_C_{ci}_{sx:+.3f}", (sx, y_top_foot, cz), (0, 1, 0), 0.0022, mats["steel"], col, parent=cg)


# ---------------------------------------------------------------------------
# 1) Newton Subsea Gripper (4-Bar Parallel Linkage + Serrated Curved Jaws)
# ---------------------------------------------------------------------------
def build_newton_gripper(mats):
    col = rc.make_col("ACC_newton_gripper")
    root = rc.add_empty("NewtonGripper", (0, 0, 0), (0, 0, 0), 0.03, col)
    r_b = 0.018
    _add_quick_mount("NG", r_b, mats, col, root, with_clamp=True)

    # Main hard-anodized linear-actuator barrel with subtle machining bands & red accent ring
    prof = [
        (0.0, -0.104), (r_b - 0.0015, -0.104), (r_b, -0.101), (r_b, -0.010), (0.0, -0.010),
    ]
    rc.create_lathe("NG_Barrel", prof, (0, 0, 0), (0, 0, 1), 36, mats["alu_dark"], col, parent=root, closed_profile=False)
    rc.create_cyl("NG_AccentRing", r_b + 0.0008, 0.006, (0, 0, -0.092), (0, 0, 1), mats["alu_red"], col, 36, bevel=0.0008, parent=root)
    rc.create_cyl("NG_FrontNose", 0.014, 0.010, (0, 0, -0.108), (0, 0, 1), mats["alu_titanium"], col, 28, bevel=0.0012, parent=root)

    # Slotted twin-plate clevis yoke head (top & bottom plates + visible central stainless leadscrew!)
    yoke_poly = rc.round_poly_2d([(-0.022, -0.102), (0.022, -0.102), (0.025, -0.128), (-0.025, -0.128)], 0.005, 4)
    for ys in (-1.0, 1.0):
        rc.create_2d_plate(f"NG_Yoke_{ys:+.0f}", yoke_poly, [], 0.0045, 0.0009, 'XZ', ys * 0.010, mats["alu_titanium"], col, parent=root)
        # Machined longitudinal guide slots matching rear 4-bar pin travel (LPin0)
        for side in (-1.0, 1.0):
            rc.create_box(f"NG_YokeSlot_{ys:+.0f}_{side:+.0f}", (0.0046, 0.0014, 0.010),
                          (side * 0.021, ys * 0.0121, -0.1128), mats["alu_dark"], col, bevel=0.0004, parent=root)

    # Helical stainless leadscrew directly animated on NG_Leadscrew (identity rest rotation!)
    screw_piv = _build_helical_leadscrew("NG_Leadscrew", 0.0033, 0.0044, 0.032, 6.0, (0, 0, -0.122), mats["steel"], col, parent=root)

    # Sliding nut block (rest z = -0.118, closes to -0.106 along Godot +Z)
    slider_obj = rc.create_box("NG_Slider", (0.020, 0.013, 0.010), (0, 0, -0.118), mats["alu_silver"], col, bevel=0.0015, parent=root)
    _attach(rc.create_cyl("NG_SliderNut", 0.0058, 0.0112, (0, 0, 0), (0, 0, 1), mats["brass"], col, 16, bevel=0.0006), slider_obj)

    # Articulated JawLeft (+Y = +20 deg open) & JawRight (-20 deg open) — exact rov_vehicle.gd convention!
    jaw_data = []
    def _jaw_ear_g(side, yaw_deg):
        rad = math.radians(yaw_deg)
        lx, lz = side * 0.016, -0.024
        return Vector((
            side * 0.015 + lx * math.cos(rad) + lz * math.sin(rad),
            0.0,
            -0.122 - lx * math.sin(rad) + lz * math.cos(rad),
        ))

    def _link_geom(side, yaw_deg, link_len):
        p_ear = _jaw_ear_g(side, yaw_deg)
        x0 = side * 0.021
        dx = p_ear.x - x0
        dz_sq = max(1e-8, link_len * link_len - dx * dx)
        p_pin0 = Vector((x0, 0.0, p_ear.z + math.sqrt(dz_sq)))
        dv = p_ear - p_pin0
        ang = math.degrees(math.atan2(dv.x, dv.z))
        # Exact pin-lock check
        err = (p_pin0 + Vector((math.sin(math.radians(ang)) * link_len, 0.0, math.cos(math.radians(ang)) * link_len)) - p_ear).length
        assert err < 1e-6, f"Newton linkage drift {err:.6e} m"
        return p_pin0, p_ear, ang

    for jname, side, yaw in [("JawLeft", -1.0, 20.0), ("JawRight", 1.0, -20.0)]:
        jpiv = rc.add_empty(jname, (side * 0.015, 0.0, -0.122), (0.0, yaw, 0.0), 0.018, col, parent=root)
        # Sculpted curved serrated CNC claw (inner pipe-grip V-notch + 4 teeth + rounded outer spine)
        pts = [
            (0.0, 0.005), (side * 0.008, 0.002),
            (side * 0.022, -0.028), (side * 0.022, -0.052),
            (side * 0.010, -0.072), (side * 0.001, -0.072),
            # Serrated inner grip teeth
            (side * 0.005, -0.064), (side * 0.002, -0.058),
            (side * 0.009, -0.050), (side * 0.006, -0.044),
            (side * 0.013, -0.036), (side * 0.013, -0.024),
            (side * 0.005, -0.014), (-side * 0.005, -0.004),
        ]
        if side < 0:
            pts.reverse()
        _attach(rc.create_2d_plate(f"{jname}_Body", rc.round_poly_2d(pts, 0.0018, 3), [], 0.014, 0.0018, 'XZ', 0.0, mats["alu_silver"], col), jpiv)
        # Rubberized ribbed grip pad & crimson hazard wear tip
        _attach(rc.create_box(f"{jname}_Tip", (0.007, 0.015, 0.018), (side * 0.007, 0.0, -0.062), mats["hazard"], col, rot_deg_g=(0, side * 26.0, 0), bevel=0.0012), jpiv)
        _attach(rc.create_cyl(f"{jname}_Bushing", 0.0058, 0.015, (0, 0, 0), (0, 1, 0), mats["brass"], col, 16), jpiv)
        # Stainless main pivot pin on yoke
        rc.create_cyl(f"{jname}_Pin", 0.0032, 0.026, (side * 0.015, 0.0, -0.122), (0, 1, 0), mats["steel"], col, 14, parent=root)

        # Rigid outer 4-bar linkage struts driven by true kinematic pivots (zero stretch, zero pin drift!)
        p_yoke_open = Vector((side * 0.021, 0.0, -0.111))
        p_ear_open = _jaw_ear_g(side, yaw)
        link_len = (p_ear_open - p_yoke_open).length
        p_pin0, _, ang = _link_geom(side, yaw, link_len)

        link_pivs = []
        for ys in (-1.0, 1.0):
            # LPin1 rides strictly inside the rotating jaw ear!
            _attach(rc.create_cyl(f"{jname}_LPin1_{ys:+.0f}", 0.0024, 0.028, (side * 0.016, 0.0, -0.024), (0, 1, 0), mats["steel"], col, 12), jpiv)
            # LinkPiv sits centered on LPin0 (sliding cleanly inside NG_YokeSlot) and aims local +Z right through LPin1!
            lpiv = rc.add_empty(f"{jname}_LinkPiv_{ys:+.0f}", (p_pin0.x, ys * 0.0135, p_pin0.z), (0.0, ang, 0.0), 0.010, col, parent=root, display_type='PLAIN_AXES')
            _attach(rc.create_box(f"{jname}_Link_{ys:+.0f}", (0.005, 0.0028, link_len + 0.005),
                                  (0.0, 0.0, 0.5 * link_len), mats["steel"], col, bevel=0.0008), lpiv)
            _attach(rc.create_cyl(f"{jname}_LPin0_{ys:+.0f}", 0.0024, 0.006, (0.0, -ys * 0.0005, 0.0), (0, 1, 0), mats["steel"], col, 12), lpiv)
            link_pivs.append((ys, lpiv))
        jaw_data.append((jname, side, yaw, jpiv, link_len, link_pivs))

    rc.add_empty("GrabAnchor", (0.0, 0.0, -0.178), (0, 0, 0), 0.018, col, parent=root)

    # --- NLA Clips (30 FPS): idle_open, close [18f], open [18f], valve_grip_pulse [20f] ---
    def _ng_sample_clip(track_name, frames_end, yaw_abs_fn, screw_deg_fn, screw_keys=None):
        frames = list(range(frames_end + 1))
        def _slider_z(yaw_abs):
            u = (20.0 - yaw_abs) / 18.0
            return -0.118 + 0.012 * u

        # Jaws & 4-bar linkage pivots (per-frame exact coupling)
        for jname, side, _yaw0, jpiv, link_len, link_pivs in jaw_data:
            def _j_keys(o, s=side):
                prev_q = None
                for f in frames:
                    ya = yaw_abs_fn(f)
                    prev_q = _key_rot_g(o, (0.0, -s * ya, 0.0), f, prev_q=prev_q)
            rc.add_nla_clip(jpiv, track_name, f"NG_{jname}__{track_name}", _j_keys, 0, frames_end, interpolation='LINEAR')

            for ys, lpiv in link_pivs:
                def _l_keys(o, s=side, y_s=ys, ll=link_len):
                    prev_q = None
                    for f in frames:
                        ya = yaw_abs_fn(f)
                        p0, _pe, a_deg = _link_geom(s, -s * ya, ll)
                        prev_q = _key_pose_g(o, (p0.x, y_s * 0.0135, p0.z), (0.0, a_deg, 0.0), f, prev_q=prev_q)
                rc.add_nla_clip(lpiv, track_name, f"NG_{jname}_LinkPiv_{ys:+.0f}__{track_name}", _l_keys, 0, frames_end, interpolation='LINEAR')

        # Slider linear travel (-0.118 -> -0.106)
        def _sl_keys(o):
            for f in frames:
                _key_loc_g(o, (0.0, 0.0, _slider_z(yaw_abs_fn(f))), f)
        rc.add_nla_clip(slider_obj, track_name, f"NG_Slider__{track_name}", _sl_keys, 0, frames_end, interpolation='LINEAR')

        # Leadscrew 720-deg spin (explicit 90-deg-step keys when screw_keys provided)
        def _sc_keys(o):
            prev_q = None
            pts = screw_keys if screw_keys is not None else [(f, screw_deg_fn(f)) for f in frames]
            for f, deg in pts:
                prev_q = _key_axis_angle_g(o, (0.0, 0.0, 1.0), deg, f, prev_q=prev_q)
        rc.add_nla_clip(screw_piv, track_name, f"NG_Leadscrew__{track_name}", _sc_keys, 0, frames_end, interpolation='LINEAR')

    _ng_sample_clip("idle_open", 12, lambda f: 20.0, lambda f: 0.0, screw_keys=[(0, 0.0), (12, 0.0)])
    # Close [18f]: leadscrew 0 -> 720 deg (9 keys at 90-deg steps), slider -0.118 -> -0.106, jaws +-20 -> +-2
    _ng_sample_clip(
        "close", 18,
        lambda f: 20.0 - 18.0 * (f / 18.0),
        lambda f: 720.0 * (f / 18.0),
        screw_keys=[(round(18 * i / 8.0), 90.0 * i) for i in range(9)],
    )
    # Open [18f]: reverse 720 -> 0 deg
    _ng_sample_clip(
        "open", 18,
        lambda f: 2.0 + 18.0 * (f / 18.0),
        lambda f: 720.0 * (1.0 - f / 18.0),
        screw_keys=[(round(18 * i / 8.0), 720.0 - 90.0 * i) for i in range(9)],
    )
    # Valve grip pulse [20f]: cyclic clamping pulse around valve T-bar (5 -> 2 -> 7 -> 2 -> 5 deg)
    def _pulse_yaw(f):
        u = f / 20.0
        if u <= 0.25:
            return 5.0 - 3.0 * rc.smoothstep(u / 0.25)
        elif u <= 0.55:
            return 2.0 + 5.0 * rc.smoothstep((u - 0.25) / 0.30)
        elif u <= 0.80:
            return 7.0 - 5.0 * rc.smoothstep((u - 0.55) / 0.25)
        else:
            return 2.0 + 3.0 * rc.smoothstep((u - 0.80) / 0.20)
    _ng_sample_clip("valve_grip_pulse", 20, _pulse_yaw, lambda f: 720.0 * ((20.0 - _pulse_yaw(f)) / 18.0))

    # Restore exact rest pose (idle_open)
    _reset_obj_pose_g(slider_obj, (0.0, 0.0, -0.118))
    _reset_obj_pose_g(screw_piv, (0.0, 0.0, -0.122))
    for _jname, side, yaw0, jpiv, link_len, link_pivs in jaw_data:
        _reset_obj_pose_g(jpiv, (side * 0.015, 0.0, -0.122), (0.0, yaw0, 0.0))
        p0, _pe, a_deg = _link_geom(side, yaw0, link_len)
        for ys, lpiv in link_pivs:
            _reset_obj_pose_g(lpiv, (p0.x, ys * 0.0135, p0.z), (0.0, a_deg, 0.0))
    return col, root, "acc_newton_gripper"


# ---------------------------------------------------------------------------
# 2) Heavy 5-DoF Work-Class Manipulator Arm (Joint1..4 + QuickMount + Jaws)
# ---------------------------------------------------------------------------
def build_heavy_arm_5dof(mats):
    col = rc.make_col("ACC_heavy_arm_5dof")
    root = rc.add_empty("HeavyArm5DoF", (0, 0, 0), (0, 0, 0), 0.036, col)

    # Heavy 4-bolt mounting base flange + rear umbilical gland
    rc.create_2d_plate("HA_BaseFlange", rc.round_poly_2d([(-0.038, -0.038), (0.038, -0.038), (0.038, 0.038), (-0.038, 0.038)], 0.010, 4),
                       [], 0.010, 0.002, 'XY', -0.005, mats["alu_dark"], col, parent=root)
    for sx in (-0.026, 0.026):
        for sy in (-0.026, 0.026):
            rc.add_bolt(f"Bolt_HAB_{sx:+.3f}_{sy:+.3f}", (sx, sy, -0.010), (0, 0, -1), 0.0038, mats["steel"], col, parent=root, washer_mat=mats["alu_silver"])
    rc.add_penetrator("HA_UmbPen", (0.0, 0.0, 0.0), (0, 0, 1), mats, col, root, scale=1.15, silver=True)
    rc.create_cable("HA_UmbCable", [(0, 0, 0.022), (0.018, -0.014, 0.038), (0.040, -0.026, 0.048)], 0.0046, mats["rubber"], col, parent=root)
    rc.create_cyl("HA_UmbPlug", 0.0064, 0.013, (0.045, -0.0285, 0.0505), (0.82, -0.42, 0.38), mats["alu_silver"], col, 6, bevel=0.0010, parent=root)
    rc.create_cyl("HA_UmbPlugCap", 0.0058, 0.006, (0.052, -0.032, 0.0535), (0.82, -0.42, 0.38), mats["alu_dark"], col, 16, bevel=0.0008, parent=root)

    # Joint 1: Base Yaw Turret (+Y axis)
    j1 = _attach(rc.add_empty("Joint1_BaseYaw", (0, 0, -0.010), (0, 0, 0), 0.028, col), root)
    _attach(rc.create_cyl("HA_Turret", 0.030, 0.032, (0, 0, -0.016), (0, 0, 1), mats["alu_titanium"], col, 36, bevel=0.0025), j1)
    _attach(rc.create_cyl("HA_TurretRing", 0.0315, 0.006, (0, 0, -0.008), (0, 0, 1), mats["alu_red"], col, 36, bevel=0.0008), j1)
    for sx in (-0.026, 0.026):
        _attach(rc.create_box(f"HA_ShEar_{sx:+.3f}", (0.010, 0.038, 0.038), (sx, 0.0, -0.036), mats["alu_dark"], col, bevel=0.0025), j1)

    # Joint 2: Shoulder Pitch Harmonic Actuator (+X axis, posed +20 deg upward for crisp articulated silhouette)
    j2 = _attach(rc.add_empty("Joint2_ShoulderPitch", (0, 0, -0.044), (20.0, 0, 0), 0.028, col), j1)
    _attach(rc.create_cyl("HA_ShDrum", 0.024, 0.048, (0, 0, 0), (1, 0, 0), mats["alu_dark"], col, 36, bevel=0.0025), j2)
    for sx in (-1.0, 1.0):
        _attach(rc.create_cyl(f"HA_ShCap_{sx:+.0f}", 0.018, 0.006, (sx * 0.032, 0, 0), (1, 0, 0), mats["alu_silver"], col, 24, bevel=0.001), j2)
        _attach(rc.create_cyl(f"HA_ShRing_{sx:+.0f}", 0.021, 0.003, (sx * 0.029, 0, 0), (1, 0, 0), mats["alu_red"], col, 28), j2)
    # Ribbed twin-plate carbon/titanium upper boom (L = 136 mm) with stadium lightening slots
    boom_out = rc.round_poly_2d([(-0.136, -0.018), (0.0, -0.022), (0.0, 0.022), (-0.136, 0.018)], 0.010, 4)
    boom_h = [rc.stadium_2d(-0.046, 0.0, 0.042, 0.014), rc.stadium_2d(-0.096, 0.0, 0.038, 0.012)]
    for sx in (-1.0, 1.0):
        _attach(rc.create_2d_plate(f"HA_BoomSide_{sx:+.0f}", boom_out, boom_h, 0.007, 0.0015, 'YZ', sx * 0.018, mats["carbon"], col), j2)
    _attach(rc.create_box("HA_BoomCore", (0.028, 0.022, 0.096), (0, 0, -0.068), mats["alu_titanium"], col, bevel=0.003), j2)
    _attach(rc.create_cyl("HA_BoomStatusLED", 0.0045, 0.004, (0, 0.013, -0.068), (0, 1, 0), mats["led_green"], col, 14), j2)
    # Armored flex hose loop arching cleanly between boom plates with seated silver hex ferrules
    _attach(rc.create_cable("HA_BoomHose", [
        (0.018, 0.012, -0.020), (0.020, 0.032, -0.068), (0.018, 0.010, -0.116),
    ], 0.0040, mats["rubber"], col, bevel_res=5, res_u=14), j2)
    _attach(rc.create_cyl("HA_BoomFerrule_0", 0.0056, 0.007, (0.018, 0.020, -0.020), (0, 1, 0), mats["alu_silver"], col, 6, bevel=0.0008), j2)
    _attach(rc.create_cyl("HA_BoomFerrule_1", 0.0056, 0.007, (0.018, 0.017, -0.116), (0, 1, 0), mats["alu_silver"], col, 6, bevel=0.0008), j2)

    # Joint 3: Elbow Pitch Harmonic Actuator (+X axis, counter-pitched -24 deg back to level!)
    j3 = _attach(rc.add_empty("Joint3_ElbowPitch", (0, 0, -0.136), (-24.0, 0, 0), 0.026, col), j2)
    _attach(rc.create_cyl("HA_ElDrum", 0.021, 0.044, (0, 0, 0), (1, 0, 0), mats["alu_dark"], col, 32, bevel=0.0022), j3)
    for sx in (-1.0, 1.0):
        _attach(rc.create_cyl(f"HA_ElCap_{sx:+.0f}", 0.015, 0.005, (sx * 0.024, 0, 0), (1, 0, 0), mats["alu_silver"], col, 22, bevel=0.0009), j3)
    # Tapered machined forearm cylinder (L = 86 mm) + hazard stripe warning sleeve
    _attach(rc.create_lathe("HA_Forearm", [
        (0.0, -0.082), (0.019, -0.082), (0.021, -0.062), (0.021, -0.016), (0.016, -0.006), (0.0, -0.006),
    ], (0, 0, 0), (0, 0, 1), 36, mats["alu_titanium"], col, closed_profile=False), j3)
    _attach(rc.create_cyl("HA_ForearmHaz", 0.0218, 0.018, (0, 0, -0.048), (0, 0, 1), mats["hazard_yellow"], col, 36, bevel=0.0008), j3)
    _attach(rc.create_cyl("HA_ElLED", 0.0042, 0.004, (0, 0.0215, -0.028), (0, 1, 0), mats["led_green"], col, 14), j3)
    _attach(rc.create_cable("HA_ElHose", [
        (0.015, 0.013, -0.004), (0.018, 0.030, -0.019), (0.015, 0.009, -0.034),
    ], 0.0036, mats["rubber"], col, bevel_res=5, res_u=12), j3)
    _attach(rc.create_cyl("HA_ElFerrule_0", 0.0052, 0.006, (0.015, 0.020, -0.004), (0, 1, 0), mats["alu_silver"], col, 6, bevel=0.0008), j3)
    _attach(rc.create_cyl("HA_ElFerrule_1", 0.0052, 0.006, (0.015, 0.0145, -0.034), (0.70, 0.71, 0), mats["alu_silver"], col, 6, bevel=0.0008), j3)

    # Joint 4: Continuous Wrist Roll (-Z axis) + unified Ø38 mm Quick-Change Tool Interface!
    j4 = _attach(rc.add_empty("Joint4_WristRoll", (0, 0, -0.084), (0, 0, 0), 0.024, col), j3)
    _attach(rc.create_cyl("HA_WristCollar", 0.020, 0.014, (0, 0, -0.007), (0, 0, 1), mats["alu_dark"], col, 32, bevel=0.0018), j4)
    _attach(rc.create_cyl("HA_WristRing", 0.021, 0.004, (0, 0, -0.012), (0, 0, 1), mats["alu_red"], col, 32), j4)
    qm = _attach(rc.add_empty("ToolQuickMount", (0, 0, -0.014), (0, 0, 0), 0.022, col), j4)

    # Heavy Interlocking Offshore Titanium Claws mounted on ToolQuickMount
    yoke = rc.round_poly_2d([(-0.028, -0.010), (0.028, -0.010), (0.032, -0.036), (-0.032, -0.036)], 0.006, 4)
    for ys in (-1.0, 1.0):
        _attach(rc.create_2d_plate(f"HA_Yoke_{ys:+.0f}", yoke, [], 0.006, 0.0012, 'XZ', ys * 0.013, mats["alu_dark"], col), qm)
    _attach(rc.create_cyl("HA_YokeCore", 0.014, 0.018, (0, 0, -0.018), (0, 0, 1), mats["steel"], col, 24), qm)

    jaw_pivs = {}
    for jname, side, yaw, y_layers in [("JawLeft", -1.0, 22.0, (-0.006, 0.006)), ("JawRight", 1.0, -22.0, (0.0,))]:
        jpiv = _attach(rc.add_empty(jname, (side * 0.020, 0.0, -0.030), (0, yaw, 0), 0.020, col), qm)
        jaw_pivs[jname] = jpiv
        pts = [
            (0.0, 0.006), (side * 0.012, 0.002),
            (side * 0.030, -0.034), (side * 0.030, -0.068),
            (side * 0.014, -0.094), (side * 0.002, -0.094),
            (side * 0.008, -0.082), (side * 0.003, -0.072),
            (side * 0.014, -0.062), (side * 0.009, -0.052),
            (side * 0.018, -0.042), (side * 0.018, -0.028),
            (side * 0.006, -0.016), (-side * 0.006, -0.005),
        ]
        if side < 0:
            pts.reverse()
        for li, yl in enumerate(y_layers):
            _attach(rc.create_2d_plate(f"HA_{jname}_P{li}", rc.round_poly_2d(pts, 0.0022, 3), [], 0.0085, 0.0014, 'XZ', yl, mats["alu_silver"], col), jpiv)
        _attach(rc.create_box(f"HA_{jname}_Tip", (0.009, 0.022, 0.022), (side * 0.010, 0.0, -0.080), mats["hazard_yellow"], col, rot_deg_g=(0, side * 28.0, 0), bevel=0.0014), jpiv)
        _attach(rc.create_cyl(f"HA_{jname}_Pin", 0.0042, 0.034, (side * 0.020, 0.0, -0.030), (0, 1, 0), mats["steel"], col, 16), qm)

    _attach(rc.add_empty("GrabAnchor", (0, 0, -0.105), (0, 0, 0), 0.020, col), qm)

    # --- NLA Clips (30 FPS): stow [20f], deploy [24f], jaw_close [15f], jaw_open [15f], valve_turn [30f], reach_grab [24f] ---
    jl, jr = jaw_pivs["JawLeft"], jaw_pivs["JawRight"]
    ha_joints = [
        ("J1", j1, (0, 1, 0)),
        ("J2", j2, (1, 0, 0)),
        ("J3", j3, (1, 0, 0)),
        ("J4", j4, (0, 0, 1)),
        ("JL", jl, (0, 1, 0)),
        ("JR", jr, (0, 1, 0)),
    ]

    def _ha_clip(track_name, frames_end, pose_fn):
        frames = list(range(frames_end + 1))
        for tag, obj, axis in ha_joints:
            def _keys(o, t=tag, ax=axis):
                prev_q = None
                for f in frames:
                    ang = pose_fn(f)[t]
                    prev_q = _key_axis_angle_g(o, ax, ang, f, prev_q=prev_q)
            rc.add_nla_clip(obj, track_name, f"HA_{tag}__{track_name}", _keys, 0, frames_end, interpolation='LINEAR')

    def _lerp_pose(p0, p1, s):
        return {k: p0[k] + (p1[k] - p0[k]) * s for k in p0}

    p_rest = {"J1": 0.0, "J2": 20.0, "J3": -24.0, "J4": 0.0, "JL": 22.0, "JR": -22.0}
    p_stow = {"J1": 0.0, "J2": 74.0, "J3": -110.0, "J4": 0.0, "JL": 3.0, "JR": -3.0}
    p_jclosed = {"J1": 0.0, "J2": 20.0, "J3": -24.0, "J4": 0.0, "JL": 2.0, "JR": -2.0}
    p_reach_open = {"J1": -10.0, "J2": 4.0, "J3": -4.0, "J4": -12.0, "JL": 26.0, "JR": -26.0}
    p_reach_grip = {"J1": -10.0, "J2": 4.0, "J3": -4.0, "J4": -12.0, "JL": 2.0, "JR": -2.0}
    p_retract_hold = {"J1": 0.0, "J2": 12.0, "J3": -16.0, "J4": 0.0, "JL": 2.0, "JR": -2.0}

    _ha_clip("stow", 20, lambda f: _lerp_pose(p_rest, p_stow, rc.smoothstep(f / 20.0)))
    _ha_clip("deploy", 24, lambda f: _lerp_pose(p_stow, p_rest, rc.smoothstep(f / 24.0)))
    _ha_clip("jaw_close", 15, lambda f: _lerp_pose(p_rest, p_jclosed, rc.smoothstep(f / 15.0)))
    _ha_clip("jaw_open", 15, lambda f: _lerp_pose(p_jclosed, p_rest, rc.smoothstep(f / 15.0)))

    def _valve_pose(f):
        if f <= 8:
            roll = 180.0 * rc.smoothstep(f / 8.0)
        elif f <= 15:
            roll = 180.0 * (1.0 - rc.smoothstep((f - 8.0) / 7.0))
        elif f <= 23:
            roll = -180.0 * rc.smoothstep((f - 15.0) / 8.0)
        else:
            roll = -180.0 * (1.0 - rc.smoothstep((f - 23.0) / 7.0))
        return {"J1": 0.0, "J2": 12.0, "J3": -14.0, "J4": roll, "JL": 3.0, "JR": -3.0}
    _ha_clip("valve_turn", 30, _valve_pose)

    def _reach_pose(f):
        if f <= 10:
            return _lerp_pose(p_rest, p_reach_open, rc.smoothstep(f / 10.0))
        elif f <= 16:
            return _lerp_pose(p_reach_open, p_reach_grip, rc.smoothstep((f - 10.0) / 6.0))
        else:
            return _lerp_pose(p_reach_grip, p_retract_hold, rc.smoothstep((f - 16.0) / 8.0))
    _ha_clip("reach_grab", 24, _reach_pose)

    # Restore exact rest pose
    _reset_obj_pose_g(j1, (0, 0, -0.010), (0, 0, 0))
    _reset_obj_pose_g(j2, (0, 0, -0.044), (20.0, 0, 0))
    _reset_obj_pose_g(j3, (0, 0, -0.136), (-24.0, 0, 0))
    _reset_obj_pose_g(j4, (0, 0, -0.084), (0, 0, 0))
    _reset_obj_pose_g(jl, (-0.020, 0.0, -0.030), (0, 22.0, 0))
    _reset_obj_pose_g(jr, (0.020, 0.0, -0.030), (0, -22.0, 0))
    return col, root, "acc_heavy_arm_5dof"


# ---------------------------------------------------------------------------
# 3) Rope / Ghost-Net Cutter (Hooked C-Anvil + Razor Scissor Shear Blade)
# ---------------------------------------------------------------------------
def build_rope_cutter(mats):
    col = rc.make_col("ACC_rope_cutter")
    root = rc.add_empty("RopeCutter", (0, 0, 0), (0, 0, 0), 0.03, col)
    r_b = 0.019
    _add_quick_mount("RC", r_b, mats, col, root, with_clamp=True)

    rc.create_cyl("RC_Barrel", r_b, 0.096, (0, 0, -0.058), (0, 0, 1), mats["alu_dark"], col, 36, bevel=0.0018, parent=root)
    rc.create_cyl("RC_HazardCollar", r_b + 0.001, 0.018, (0, 0, -0.088), (0, 0, 1), mats["hazard_yellow"], col, 36, bevel=0.0008, parent=root)
    rc.create_cyl("RC_ArmedLED", 0.0038, 0.003, (0, r_b + 0.001, -0.046), (0, 1, 0), mats["led_amber"], col, 14, parent=root)
    rc.create_box("RC_Head", (0.046, 0.028, 0.024), (0, 0, -0.114), mats["alu_titanium"], col, bevel=0.003, parent=root)

    # Fixed protective hooked C-anvil (guides ghost nets & ropes smoothly into the 32 mm throat!)
    anvil_pts = [
        (0.004, -0.120), (0.024, -0.120), (0.032, -0.138), (0.032, -0.172),
        (0.016, -0.194), (-0.014, -0.194), (-0.020, -0.184), (-0.014, -0.176),
        (0.008, -0.176), (0.017, -0.164), (0.017, -0.144), (0.008, -0.132), (-0.004, -0.126),
    ]
    rc.create_2d_plate("RC_CutterAnvil", rc.round_poly_2d(anvil_pts, 0.0035, 4), [], 0.010, 0.0018, 'XZ', 0.0, mats["alu_dark"], col, parent=root)
    # Recessed inner stainless backing shear strip on the anvil
    rc.create_box("RC_AnvilEdge", (0.004, 0.003, 0.028), (0.015, 0.006, -0.154), mats["alu_silver"], col, bevel=0.0006, parent=root)

    # Pivoting razor-beveled brushed-stainless curved shear blade (CutterBlade, rotates around +Y!)
    bpiv = rc.add_empty("CutterBlade", (-0.012, 0.0075, -0.126), (0.0, 32.0, 0.0), 0.020, col, parent=root)
    blade_pts = [
        (-0.010, 0.004), (0.008, 0.004),
        # Convex inner polished razor edge
        (0.016, -0.022), (0.014, -0.044), (0.004, -0.062),
        # Sharp tapered spine
        (-0.008, -0.056), (-0.014, -0.030),
    ]
    _attach(rc.create_2d_plate("RC_BladeSteel", rc.round_poly_2d(blade_pts, 0.0022, 4), [], 0.0045, 0.0012, 'XZ', 0.0, mats["blade_steel"], col), bpiv)
    _attach(rc.create_cyl("RC_BladeBoss", 0.0068, 0.006, (0, 0, 0), (0, 1, 0), mats["brass"], col, 16), bpiv)
    rc.create_cyl("RC_PivotBolt", 0.0042, 0.032, (-0.012, 0.0, -0.126), (0, 1, 0), mats["steel"], col, 16, parent=root)

    # Swiveling trunnion hydraulic gland + rigid piston pushrod tracking RC_ClevisPin with 0.000 mm drift!
    elx, elz = 0.010, -0.015
    p_trunnion = Vector((0.003, 0.0075, -0.126))
    rod_len = 0.032

    def _rc_piston_geom(yaw_deg):
        yr = math.radians(yaw_deg)
        p_ear = Vector((
            -0.012 + elx * math.cos(yr) + elz * math.sin(yr),
            0.0075,
            -0.126 - elx * math.sin(yr) + elz * math.cos(yr),
        ))
        dv = p_ear - p_trunnion
        dist = dv.length
        # Rotating local (0, 0, -1) around +Y by ang gives (-sin(ang), 0, -cos(ang))
        ang_deg = math.degrees(math.atan2(-dv.x, -dv.z))
        rod_local_z = -(dist - rod_len * 0.5)
        # Assert tip lands exactly on RC_ClevisPin!
        tip_local_z = rod_local_z - rod_len * 0.5
        ar = math.radians(ang_deg)
        tip_world = p_trunnion + Vector((-math.sin(ar) * (-tip_local_z), 0.0, -math.cos(ar) * (-tip_local_z)))
        err = (tip_world - p_ear).length
        assert err < 1e-6, f"RopeCutter piston drift {err:.6e} m"
        return ang_deg, rod_local_z

    init_ang, init_rod_z = _rc_piston_geom(32.0)
    piston_piv = rc.add_empty("RC_PistonPivot", tuple(p_trunnion), (0.0, init_ang, 0.0), 0.014, col, parent=root, display_type='PLAIN_AXES')
    _attach(rc.create_cyl("RC_PistonGland", 0.0062, 0.0065, (0.0, 0.0, 0.0), (0, 0, 1), mats["alu_silver"], col, 18, bevel=0.001), piston_piv)
    piston_rod = _attach(rc.create_cyl("RC_PistonRod", 0.0036, rod_len, (0.0, 0.0, init_rod_z), (0, 0, 1), mats["steel"], col, 16, bevel=0.0005), piston_piv)
    _attach(rc.create_cyl("RC_RodEye", 0.0048, 0.0052, (0.0, 0.0, -rod_len * 0.5), (0, 1, 0), mats["alu_silver"], col, 14, bevel=0.0008), piston_rod)
    _attach(rc.create_cyl("RC_ClevisBoss", 0.0046, 0.0065, (elx, 0.0, elz), (0, 1, 0), mats["brass"], col, 14, bevel=0.0008), bpiv)
    _attach(rc.create_cyl("RC_ClevisPin", 0.0026, 0.011, (elx, 0.0, elz), (0, 1, 0), mats["steel"], col, 12, bevel=0.0006), bpiv)
    rc.add_empty("CutAnchor", (0.002, 0.0, -0.158), (0, 0, 0), 0.018, col, parent=root)

    # --- NLA Clips (30 FPS): idle_open, cut_snap [16f], cut_loop [16f] ---
    def _cut_yaw(f):
        # 6f snappy shear (+32 -> -5), 2f clamped dwell (-5), 8f hydraulic return (-5 -> +32)
        if f <= 6:
            return 32.0 - 37.0 * ((f / 6.0) ** 1.6)
        elif f <= 8:
            return -5.0
        else:
            return -5.0 + 37.0 * rc.smoothstep((f - 8.0) / 8.0)

    def _rc_clip(track_name, frames_end, yaw_fn):
        frames = list(range(frames_end + 1))
        def _b_keys(o):
            prev_q = None
            for f in frames:
                prev_q = _key_axis_angle_g(o, (0, 1, 0), yaw_fn(f), f, prev_q=prev_q)
        def _p_keys(o):
            prev_q = None
            for f in frames:
                ang, _rz = _rc_piston_geom(yaw_fn(f))
                prev_q = _key_axis_angle_g(o, (0, 1, 0), ang, f, prev_q=prev_q)
        def _r_keys(o):
            for f in frames:
                _ang, rz = _rc_piston_geom(yaw_fn(f))
                _key_loc_g(o, (0.0, 0.0, rz), f)
        rc.add_nla_clip(bpiv, track_name, f"RC_Blade__{track_name}", _b_keys, 0, frames_end, interpolation='LINEAR')
        rc.add_nla_clip(piston_piv, track_name, f"RC_PistonPivot__{track_name}", _p_keys, 0, frames_end, interpolation='LINEAR')
        rc.add_nla_clip(piston_rod, track_name, f"RC_PistonRod__{track_name}", _r_keys, 0, frames_end, interpolation='LINEAR')

    _rc_clip("idle_open", 12, lambda f: 32.0)
    _rc_clip("cut_snap", 16, _cut_yaw)
    _rc_clip("cut_loop", 16, _cut_yaw)

    # Restore exact rest pose (+32 deg open)
    _reset_obj_pose_g(bpiv, (-0.012, 0.0075, -0.126), (0.0, 32.0, 0.0))
    _reset_obj_pose_g(piston_piv, tuple(p_trunnion), (0.0, init_ang, 0.0))
    _reset_obj_pose_g(piston_rod, (0.0, 0.0, init_rod_z), (0.0, 0.0, 0.0))
    return col, root, "acc_rope_cutter"


# ---------------------------------------------------------------------------
# 4) Rotary Cleaning Brush & Cavitation Jet Nozzle
# ---------------------------------------------------------------------------
def build_cleaning_brush(mats):
    col = rc.make_col("ACC_cleaning_brush")
    root = rc.add_empty("CleaningBrush", (0, 0, 0), (0, 0, 0), 0.03, col)
    r_m = 0.021
    _add_quick_mount("CB", r_m, mats, col, root, with_clamp=True, r_strap=0.0252)

    # Finned waterproof brushless drive motor barrel
    prof = [(0.0, -0.010), (r_m, -0.010), (r_m, -0.028)]
    zc = -0.028
    for _ in range(7):
        prof.extend([(r_m + 0.0028, zc), (r_m + 0.0028, zc - 0.0028), (r_m - 0.001, zc - 0.0028), (r_m - 0.001, zc - 0.0065)])
        zc -= 0.0065
    prof.extend([(r_m, -0.098), (0.014, -0.106), (0.0, -0.106)])
    rc.create_lathe("CB_Motor", prof, (0, 0, 0), (0, 0, 1), 36, mats["alu_dark"], col, parent=root, closed_profile=False)
    rc.create_cyl("CB_HazardBand", r_m + 0.0010, 0.011, (0, 0, -0.086), (0, 0, 1), mats["hazard_yellow"], col, 36, bevel=0.0008, parent=root)

    # Upper 210-deg half-shroud splash/debris guard + twin cavitation jet nozzles
    s_rings = []
    n_arc = 36
    for zr, rr in [(-0.098, 0.034), (-0.118, 0.056), (-0.156, 0.058)]:
        ring = [(rr * math.cos(math.radians(-15.0 + 210.0 * i / n_arc)), rr * math.sin(math.radians(-15.0 + 210.0 * i / n_arc)), zr) for i in range(n_arc + 1)]
        ring += [((rr - 0.004) * math.cos(math.radians(-15.0 + 210.0 * i / n_arc)), (rr - 0.004) * math.sin(math.radians(-15.0 + 210.0 * i / n_arc)), zr) for i in range(n_arc, -1, -1)]
        s_rings.append(ring)
    rc.create_loft_solid("CB_Shroud", s_rings, mats["alu_titanium"], col, parent=root, angle_deg=35)
    for side in (-1.0, 1.0):
        ang = math.radians(90.0 - side * 52.0)
        nx, ny = 0.052 * math.cos(ang), 0.052 * math.sin(ang)
        rc.create_cyl(f"CB_JetNoz_{side:+.0f}", 0.0055, 0.022, (nx, ny, -0.140), (-side * 0.25, -0.18, -0.95), mats["brass"], col, 16, bevel=0.001, parent=root)
        rc.create_cable(f"CB_JetTube_{side:+.0f}", [
            (side * 0.020, 0.012, -0.088), (nx * 1.12, ny * 1.12, -0.110), (nx, ny, -0.130),
        ], 0.0028, mats["steel"], col, parent=root, bevel_res=4, res_u=10)

    # Spinning rotary wire-bristle brush head (BrushHead_Spin, spins around -Z!)
    spiv = rc.add_empty("BrushHead_Spin", (0, 0, -0.116), (0, 0, 0), 0.026, col, parent=root)
    _attach(rc.create_cyl("CB_Shaft", 0.006, 0.026, (0, 0, 0.008), (0, 0, 1), mats["steel"], col, 16), spiv)
    _attach(rc.create_cyl("CB_HubDisc", 0.044, 0.010, (0, 0, -0.006), (0, 0, 1), mats["alu_silver"], col, 36, bevel=0.002), spiv)
    _attach(rc.create_cyl("CB_SpinnerCap", 0.011, 0.012, (0, 0, -0.016), (0, 0, 1), mats["alu_red"], col, 6, bevel=0.0018), spiv)
    for bi in range(6):
        a = bi * math.pi / 3.0
        _attach(rc.add_bolt(f"Bolt_CB_{bi}", (0.024 * math.cos(a), 0.024 * math.sin(a), -0.011), (0, 0, -1), 0.0024, mats["steel"], col), spiv)

    # Three staggered dense concentric rings of crisp stiff rotary bristle tufts (70 tufts total)
    for r_ring, count, splay, phase, m_key in [
        (0.039, 32, 0.22, 0.00, "alu_yellow"),
        (0.030, 24, 0.16, 0.50, "alu_yellow"),
        (0.020, 14, 0.09, 0.25, "steel"),
    ]:
        for ti in range(count):
            a = (ti + phase) * 2.0 * math.pi / count
            ca, sa = math.cos(a), math.sin(a)
            ax = Vector((ca * splay, sa * splay, -1.0)).normalized()
            tuft = rc.create_cyl(f"CB_Tuft_{r_ring:.3f}_{ti}", 0.0018, 0.036,
                                 (r_ring * ca + ax.x * 0.017, r_ring * sa + ax.y * 0.017, -0.010 + ax.z * 0.017),
                                 tuple(ax), mats[m_key], col, 8, bevel=0.0003)
            _attach(tuft, spiv)

    # --- NLA Clips (30 FPS): idle, spin_loop [24f, LOOP_LINEAR] ---
    rc.add_nla_clip(spiv, "idle", "CB_BrushHead__idle",
                    lambda o: [_key_axis_angle_g(o, (0, 0, -1), 0.0, f) for f in (0, 12)],
                    0, 12, interpolation='LINEAR')
    _add_spin_loop_nla(spiv, "spin_loop", (0, 0, -1), 24, "CB_BrushHead__spin_loop")
    _reset_obj_pose_g(spiv, (0, 0, -0.116), (0, 0, 0))
    return col, root, "acc_cleaning_brush"


# ---------------------------------------------------------------------------
# 5) Hydrothermal Thermal / Radiation Probe
# ---------------------------------------------------------------------------
def build_thermal_probe(mats):
    col = rc.make_col("ACC_thermal_probe")
    root = rc.add_empty("ThermalProbe", (0, 0, 0), (0, 0, 0), 0.03, col)
    r_b = 0.020
    _add_quick_mount("TP", r_b, mats, col, root, with_clamp=True)

    rc.create_cyl("TP_Body", r_b, 0.088, (0, 0, -0.054), (0, 0, 1), mats["alu_dark"], col, 36, bevel=0.002, parent=root)
    rc.create_cyl("TP_RadCollar", r_b + 0.0012, 0.020, (0, 0, -0.078), (0, 0, 1), mats["alu_yellow"], col, 36, bevel=0.001, parent=root)
    rc.create_cyl("TP_StatusRing", r_b + 0.0008, 0.005, (0, 0, -0.044), (0, 0, 1), mats["led_cyan"], col, 36, parent=root)

    # Stepped stainless thermal-isolation cone with radial flow grooves
    prof = [(0.0, -0.098), (0.017, -0.098), (0.017, -0.106), (0.013, -0.106), (0.013, -0.112),
            (0.016, -0.112), (0.016, -0.118), (0.009, -0.128), (0.009, -0.136), (0.0, -0.136)]
    rc.create_lathe("TP_IsoCone", prof, (0, 0, 0), (0, 0, 1), 32, mats["alu_silver"], col, parent=root, closed_profile=False)

    # Long slender tapered Inconel/titanium thermocouple lance + copper/platinum tip
    # Extended rear shank (-0.088) hides inside TP_Body/TP_IsoCone at rest so +3.5 cm extension shows zero air gap!
    lance_piv = rc.add_empty("TP_LanceExtend", (0, 0, 0), (0, 0, 0), 0.016, col, parent=root, display_type='PLAIN_AXES')
    _attach(rc.create_lathe("TP_Lance", [
        (0.0, -0.088), (0.0052, -0.088), (0.0052, -0.134), (0.0046, -0.205), (0.0028, -0.232), (0.0, -0.236),
    ], (0, 0, 0), (0, 0, 1), 24, mats["steel"], col, closed_profile=False), lance_piv)
    _attach(rc.create_cyl("TP_SensorTip", 0.0032, 0.014, (0, 0, -0.228), (0, 0, 1), mats["copper"], col, 20, bevel=0.001), lance_piv)

    # 3-strut perforated titanium protective tip cage (NOAA/WHOI hydrothermal style!)
    rc.create_lathe("TP_CageRingMid", [(0.0105, -0.186), (0.0135, -0.186), (0.0135, -0.191), (0.0105, -0.191)],
                    (0, 0, 0), (0, 0, 1), 28, mats["alu_titanium"], col, parent=root)
    rc.create_lathe("TP_CageRingTip", [(0.0095, -0.236), (0.0125, -0.236), (0.0125, -0.241), (0.0095, -0.241)],
                    (0, 0, 0), (0, 0, 1), 28, mats["alu_titanium"], col, parent=root)
    for si in range(3):
        a = si * 2.0 * math.pi / 3.0 + math.pi / 6.0
        p0 = Vector((0.014 * math.cos(a), 0.014 * math.sin(a), -0.118))
        p1 = Vector((0.011 * math.cos(a), 0.011 * math.sin(a), -0.238))
        dv = p1 - p0
        rc.create_cyl(f"TP_CageStrut_{si}", 0.0018, dv.length, tuple(0.5 * (p0 + p1)), tuple(dv.normalized()), mats["steel"], col, 10, parent=root)

    rc.add_empty("ProbeTip", (0, 0, -0.236), (0, 0, 0), 0.016, col, parent=root)

    # --- NLA Clips (30 FPS): idle_stowed, probe_extend [15f], probe_retract [15f] ---
    rc.add_nla_clip(lance_piv, "idle_stowed", "TP_Lance__idle_stowed",
                    lambda o: [_key_loc_g(o, (0.0, 0.0, 0.0), f) for f in (0, 12)],
                    0, 12, interpolation='LINEAR')
    rc.add_nla_clip(lance_piv, "probe_extend", "TP_Lance__probe_extend",
                    lambda o: [_key_loc_g(o, (0.0, 0.0, -0.035 * rc.smoothstep(f / 15.0)), f) for f in range(16)],
                    0, 15, interpolation='LINEAR')
    rc.add_nla_clip(lance_piv, "probe_retract", "TP_Lance__probe_retract",
                    lambda o: [_key_loc_g(o, (0.0, 0.0, -0.035 * (1.0 - rc.smoothstep(f / 15.0))), f) for f in range(16)],
                    0, 15, interpolation='LINEAR')
    _reset_obj_pose_g(lance_piv, (0, 0, 0), (0, 0, 0))
    return col, root, "acc_thermal_probe"


# ---------------------------------------------------------------------------
# 6) Lift Bag Dispenser (Packed Canister + CO2 Bottle + Carabiner)
# ---------------------------------------------------------------------------
def build_lift_bag_dispenser(mats):
    col = rc.make_col("ACC_lift_bag_dispenser")
    root = rc.add_empty("LiftBagDispenser", (0, 0, 0), (0, 0, 0), 0.03, col)
    _add_quick_mount("LB", 0.022, mats, col, root, with_clamp=True, r_strap=0.0298)

    # Open-ended slotted dark canister housing tightly rolled rescue-orange parachute bag
    rc.create_lathe("LB_Canister", [
        (0.024, -0.128), (0.028, -0.128), (0.028, -0.012), (0.022, -0.012), (0.022, -0.020), (0.024, -0.020),
    ], (0, 0, 0), (0, 0, 1), 36, mats["alu_dark"], col, parent=root)
    rolled_bag = rc.create_cyl("LB_RolledBag", 0.0235, 0.116, (0, 0, -0.076), (0, 0, 1), mats["pvc_orange"], col, 32, bevel=0.004, parent=root)
    for sz in (-0.044, -0.088, -0.118):
        rc.create_cyl(f"LB_Band_{sz:.3f}", 0.029, 0.006, (0, 0, sz), (0, 0, 1), mats["nylon_webbing"], col, 36, parent=root)
    # Red anodized release latch arm (rotates -55 deg around +X to swing downward clear of canister mouth!)
    lpiv = rc.add_empty("ReleaseLatch", (0, -0.028, -0.118), (0, 0, 0), 0.016, col, parent=root)
    _attach(rc.create_box("LB_LatchArm", (0.014, 0.006, 0.034), (0, -0.004, -0.012), mats["alu_red"], col, rot_deg_g=(24, 0, 0), bevel=0.0014), lpiv)
    # Front stainless carabiner / hook pivoted cleanly at attachment eye (0, 0, -0.132)
    carab_piv = rc.add_empty("LB_CarabinerPiv", (0.0, 0.0, -0.132), (0, 0, 0), 0.014, col, parent=root, display_type='PLAIN_AXES')
    _attach(rc.create_cable("LB_Carabiner", [
        (0.0, 0.0, 0.0), (-0.009, 0.0, -0.014), (0.0, 0.0, -0.032), (0.009, 0.0, -0.014), (0.0, 0.0, 0.0),
    ], 0.0028, mats["steel"], col, bevel_res=5, res_u=12), carab_piv)

    # Side-mounted mini brushed-silver high-pressure CO2/air bottle + pivoting brass valve trigger + inflation whip
    bx, by = 0.038, -0.004
    rc.create_cyl("LB_CO2Bottle", 0.013, 0.082, (bx, by, -0.066), (0, 0, 1), mats["alu_silver"], col, 28, bevel=0.006, parent=root)
    rc.create_cyl("LB_CO2Neck", 0.006, 0.014, (bx, by, -0.112), (0, 0, 1), mats["brass"], col, 18, bevel=0.001, parent=root)
    valve_piv = rc.add_empty("LB_CO2ValvePiv", (bx, by, -0.118), (0, 0, 0), 0.012, col, parent=root, display_type='PLAIN_AXES')
    _attach(rc.create_box("LB_CO2Valve", (0.014, 0.012, 0.012), (0.0, 0.0, -0.004), mats["brass"], col, bevel=0.0018), valve_piv)
    _attach(rc.create_cyl("LB_CO2Trigger", 0.0034, 0.006, (0.0, 0.008, -0.004), (0, 1, 0), mats["alu_red"], col, 14, bevel=0.0008), valve_piv)
    for sz in (-0.044, -0.088):
        rc.create_box(f"LB_CO2Brk_{sz:.3f}", (0.022, 0.010, 0.010), (0.028, by, sz), mats["alu_titanium"], col, bevel=0.0015, parent=root)
    rc.create_cable("LB_FillWhip", [
        (bx - 0.005, by, -0.122), (0.022, -0.018, -0.134), (0.008, -0.008, -0.132),
    ], 0.0024, mats["rubber"], col, parent=root, bevel_res=4, res_u=10)

    # --- NLA Clips (30 FPS): idle_packed, latch_open [12f], deploy_bag [18f], reset_packed [12f] ---
    def _lb_clip(track_name, frames_end, latch_fn, bag_z_fn, valve_fn, carab_fn):
        frames = list(range(frames_end + 1))
        def _l_keys(o):
            prev_q = None
            for f in frames:
                prev_q = _key_axis_angle_g(o, (1, 0, 0), latch_fn(f), f, prev_q=prev_q)
        def _b_keys(o):
            for f in frames:
                _key_loc_g(o, (0.0, 0.0, bag_z_fn(f)), f)
        def _v_keys(o):
            prev_q = None
            for f in frames:
                dz, rot_z = valve_fn(f)
                _key_loc_g(o, (bx, by, -0.118 + dz), f)
                prev_q = _key_axis_angle_g(o, (0, 0, 1), rot_z, f, prev_q=prev_q)
        def _c_keys(o):
            prev_q = None
            for f in frames:
                cz, pitch = carab_fn(f)
                _key_loc_g(o, (0.0, 0.0, cz), f)
                prev_q = _key_axis_angle_g(o, (1, 0, 0), pitch, f, prev_q=prev_q)
        rc.add_nla_clip(lpiv, track_name, f"LB_Latch__{track_name}", _l_keys, 0, frames_end, interpolation='LINEAR')
        rc.add_nla_clip(rolled_bag, track_name, f"LB_Bag__{track_name}", _b_keys, 0, frames_end, interpolation='LINEAR')
        rc.add_nla_clip(valve_piv, track_name, f"LB_Valve__{track_name}", _v_keys, 0, frames_end, interpolation='LINEAR')
        rc.add_nla_clip(carab_piv, track_name, f"LB_Carab__{track_name}", _c_keys, 0, frames_end, interpolation='LINEAR')

    _lb_clip("idle_packed", 12,
             lambda f: 0.0, lambda f: -0.076,
             lambda f: (0.0, 0.0), lambda f: (-0.132, 0.0))

    _lb_clip("latch_open", 12,
             lambda f: -55.0 * rc.smoothstep(f / 12.0),
             lambda f: -0.076,
             lambda f: (0.0018 * rc.smoothstep(f / 12.0), -28.0 * rc.smoothstep(f / 12.0)),
             lambda f: (-0.132, -10.0 * rc.smoothstep(f / 12.0)))

    def _dep_valve(f):
        u = f / 18.0
        if u <= 0.35:
            s = rc.smoothstep(u / 0.35)
            return (0.0018 + 0.0020 * s, -28.0 - 27.0 * s)
        s = rc.smoothstep((u - 0.35) / 0.65)
        return (0.0038 - 0.0020 * s, -55.0 + 35.0 * s)

    def _dep_carab(f):
        u = f / 18.0
        cz = -0.132 - 0.106 * rc.smoothstep(u)
        pitch = -10.0 - 28.0 * math.sin(math.pi * u) * math.cos(math.pi * 1.4 * u)
        return (cz, pitch)

    _lb_clip("deploy_bag", 18,
             lambda f: -55.0,
             lambda f: -0.076 - 0.106 * rc.smoothstep(f / 18.0),
             _dep_valve, _dep_carab)

    _lb_clip("reset_packed", 12,
             lambda f: -55.0 * (1.0 - rc.smoothstep(f / 12.0)),
             lambda f: -0.182 + 0.106 * rc.smoothstep(f / 12.0),
             lambda f: (0.0018 * (1.0 - rc.smoothstep(f / 12.0)), -20.0 * (1.0 - rc.smoothstep(f / 12.0))),
             lambda f: (-0.238 + 0.106 * rc.smoothstep(f / 12.0), -10.0 * (1.0 - rc.smoothstep(f / 12.0))))

    # Restore exact packed rest pose (preserve LB_RolledBag cylinder orientation!)
    _reset_obj_pose_g(lpiv, (0, -0.028, -0.118), (0, 0, 0))
    rolled_bag.location = rc.g2b((0, 0, -0.076))
    _reset_obj_pose_g(valve_piv, (bx, by, -0.118), (0, 0, 0))
    _reset_obj_pose_g(carab_piv, (0, 0, -0.132), (0, 0, 0))
    return col, root, "acc_lift_bag_dispenser"


# ---------------------------------------------------------------------------
# 7) Inflated +22 kgf Offshore Parachute Lift Bag (Origin at bottom shackle!)
# ---------------------------------------------------------------------------
def build_lift_bag_inflated(mats):
    col = rc.make_col("ACC_lift_bag_inflated")
    root = rc.add_empty("LiftBagInflated", (0, 0, 0), (0, 0, 0), 0.05, col)
    rc.add_empty("ShackleAnchor", (0, 0, 0), (0, 0, 0), 0.03, col, parent=root)

    # Shackle & Master Ring stay strictly anchored at (0, 0, 0) with constant (1, 1, 1) scale!
    rc.create_lathe("LBI_MasterRing", [
        (0.016 + 0.0040 * math.cos(2 * math.pi * k / 14), 0.0040 * math.sin(2 * math.pi * k / 14)) for k in range(14)
    ], (0.0, 0.0335, 0.0), (1, 0, 0), 32, mats["steel"], col, parent=root)
    rc.create_cable("LBI_ShackleBow", [
        (-0.009, 0.0, 0), (-0.014, 0.014, 0), (0.0, 0.026, 0), (0.014, 0.014, 0), (0.009, 0.0, 0),
    ], 0.0042, mats["steel"], col, parent=root, bevel_res=5, res_u=12)
    rc.create_cyl("LBI_ShacklePin", 0.0042, 0.030, (0, 0, 0), (1, 0, 0), mats["alu_red"], col, 16, bevel=0.001, parent=root)

    # Buoyant bag assembly pivots around MasterRing center (0, 0.0335, 0) during float_sway
    buoy_y0 = 0.0335
    buoy_piv = rc.add_empty("LBI_BuoyPivot", (0.0, buoy_y0, 0.0), (0, 0, 0), 0.028, col, parent=root, display_type='PLAIN_AXES')

    # 8-gore scalloped rescue-orange PVC teardrop dome (rings aligned at band edges 0.400 / 0.415 / 0.436!)
    prof = [
        (0.240, 0.132), (0.268, 0.149), (0.302, 0.165), (0.340, 0.178),
        (0.378, 0.185), (0.400, 0.1868), (0.415, 0.188), (0.436, 0.1862),
        (0.450, 0.185), (0.482, 0.177), (0.510, 0.164), (0.534, 0.145),
        (0.553, 0.120), (0.567, 0.090), (0.576, 0.058), (0.581, 0.026),
    ]
    n_seg = 48
    rings = []
    for (y, r) in prof:
        ring = []
        lobe_amp = 0.032 * math.sin(math.pi * max(0.0, min(1.0, (y - 0.23) / 0.36)))
        for i in range(n_seg):
            a = 2.0 * math.pi * i / n_seg
            rr = r * (1.0 + lobe_amp * abs(math.sin(4.0 * a)))
            ring.append((rr * math.cos(a), y - buoy_y0, rr * math.sin(a)))
        rings.append(ring)
    o_dome = _attach(rc.create_loft_solid("LBI_Dome", rings, mats["pvc_orange"], col, cap_bottom=True, cap_top=True, angle_deg=48), buoy_piv)

    # SOLAS reflective white-silver equatorial band matching exact dome rings with tapered welded edges!
    def _dome_r(yq):
        for k in range(len(prof) - 1):
            y0, r0 = prof[k]
            y1, r1 = prof[k + 1]
            if y0 <= yq <= y1:
                return r0 + (yq - y0) / (y1 - y0) * (r1 - r0)
        return prof[-1][1]

    bm_rb = bmesh.new()
    band_prof = [(0.400, 0.0018), (0.415, 0.0018), (0.436, 0.0018), (0.436, -0.0005), (0.415, -0.0005), (0.400, -0.0005)]
    nbp = len(band_prof)
    rb_rings = []
    for i in range(n_seg):
        a = 2.0 * math.pi * i / n_seg
        ca, sa = math.cos(a), math.sin(a)
        lobe = abs(math.sin(4.0 * a))
        row = []
        for yq, dr in band_prof:
            la = 0.032 * math.sin(math.pi * max(0.0, min(1.0, (yq - 0.23) / 0.36)))
            rr = _dome_r(yq) * (1.0 + la * lobe) + dr
            row.append(bm_rb.verts.new(rc.g2b((rr * ca, yq - buoy_y0, rr * sa))))
        rb_rings.append(row)
    for i in range(n_seg):
        inext = (i + 1) % n_seg
        for j in range(nbp):
            jnext = (j + 1) % nbp
            bm_rb.faces.new((rb_rings[i][j], rb_rings[inext][j], rb_rings[inext][jnext], rb_rings[i][jnext]))
    bmesh.ops.recalc_face_normals(bm_rb, faces=bm_rb.faces)
    m_rb = bpy.data.meshes.new("LBI_ReflectBand")
    bm_rb.to_mesh(m_rb)
    bm_rb.free()
    rc.apply_smooth_angle(m_rb, 42.0)
    o_rb = bpy.data.objects.new("LBI_ReflectBand", m_rb)
    rc.set_mat(o_rb, mats["reflective_white"])
    rc.link_obj(o_rb, col)
    rc.add_edge_split_sharp(o_rb)
    _attach(o_rb, buoy_piv)

    o_rim = _attach(rc.create_lathe("LBI_SkirtRim", [
        (0.131, 0.238 - buoy_y0), (0.137, 0.238 - buoy_y0), (0.137, 0.252 - buoy_y0), (0.131, 0.252 - buoy_y0),
    ], (0, 0, 0), (0, 1, 0), 48, mats["nylon_webbing"], col), buoy_piv)

    # Top over-pressure dump/relief valve + hanging lanyard cord (attached directly in parent-local coords!)
    crown_inf_g = Vector((0.0, 0.581, 0.0))
    valve_piv = _attach(rc.add_empty("LBI_DumpValvePiv", (0.0, 0.581 - buoy_y0, 0.0), (0, 0, 0), 0.018, col, display_type='PLAIN_AXES'), buoy_piv)
    _attach(rc.create_cyl("LBI_DumpValve", 0.024, 0.018, (0, 0.005, 0), (0, 1, 0), mats["alu_dark"], col, 24, bevel=0.003), valve_piv)
    _attach(rc.create_cyl("LBI_DumpCap", 0.014, 0.010, (0, 0.017, 0), (0, 1, 0), mats["alu_red"], col, 20, bevel=0.002), valve_piv)
    cord_piv = _attach(rc.add_empty("LBI_DumpCordPiv", (0.018, 0.008, 0.0), (0, 0, 0), 0.016, col, display_type='PLAIN_AXES'), valve_piv)
    _attach(rc.create_cable("LBI_DumpCord", [
        (0.0, 0.0, 0), (0.070, -0.009, 0), (0.124, -0.040, 0),
        (0.162, -0.093, 0), (0.182, -0.171, 0), (0.174, -0.254, 0),
        (0.142, -0.369, 0), (0.127, -0.444, 0),
    ], 0.0024, mats["nylon_webbing"], col, bevel_res=4, res_u=14), cord_piv)
    _attach(rc.create_cyl("LBI_DumpToggle", 0.006, 0.024, (0.127, -0.451, 0), (0, 0, 1), mats["alu_yellow"], col, 14, bevel=0.002), cord_piv)

    # 8 collector-anchored rigid straps (constant length, zero scaling!) & grommets
    _attach(rc.create_cyl("LBI_Collector", 0.015, 0.016, (0.0, 0.059 - buoy_y0, 0.0), (0, 1, 0), mats["alu_titanium"], col, 24, bevel=0.0025), buoy_piv)
    _attach(rc.create_cyl("LBI_CollectorCollar", 0.009, 0.010, (0.0, 0.050 - buoy_y0, 0.0), (0, 1, 0), mats["steel"], col, 20, bevel=0.0015), buoy_piv)

    # Shared deterministic deflated-bag geometry (Godot world coordinates)
    y_bot, y_top = 0.240, 0.581
    r_hem_inf, r_hem_defl = 0.132, 0.068
    y_coll = 0.060
    strap_len = math.hypot(0.134 - 0.009, 0.244 - y_coll)
    # Exact constant-length strap rise when skirt gathers inward from 0.134 -> 0.068
    y_grom_defl = y_coll + math.sqrt(max(1e-6, strap_len * strap_len - (r_hem_defl - 0.009) ** 2))
    dy_hem = y_grom_defl - 0.244

    def _deflate_dome_pt(p_world_g, radial_offset=0.0):
        x, y, z = p_world_g.x, p_world_g.y, p_world_g.z
        r = math.hypot(x, z)
        a = math.atan2(z, x)
        u = max(0.0, min(1.0, (y - y_bot) / (y_top - y_bot)))
        # Fade umbrella pleats softly out near circular top dump valve collar
        pleat_env = 1.0 - rc.smoothstep((u - 0.72) / 0.28)
        # 8-gore crisp inward accordion folds + realistic limp PVC horizontal wrinkles
        gore_fold = 0.5 + 0.5 * math.cos(8.0 * a)  # ridges at 0, pi/4 (seams!), valleys between
        mid_sag = math.sin(math.pi * u)
        r_scale = (r_hem_defl / r_hem_inf) + 0.16 * gore_fold * (0.25 + 0.75 * mid_sag) * pleat_env
        r_scale += 0.08 * math.sin(5.0 * a + 8.5 * u) * mid_sag * pleat_env
        r_scale = max(0.32, r_scale)
        # Keep top valve collar wide enough to seat LBI_DumpValve cleanly
        if u > 0.85:
            t_cap = rc.smoothstep((u - 0.85) / 0.15)
            r_scale = r_scale * (1.0 - t_cap) + 0.94 * t_cap
        # Vertical accordion collapse: 34 cm dome collapses to ~19 cm crumpled sleeve
        y_new = y_bot + dy_hem + u * 0.192 + 0.011 * mid_sag * math.cos(4.0 * a) * pleat_env + 0.004 * math.sin(14.0 * u) * mid_sag * pleat_env
        # Gentle organic limp sideways drape
        droop_x = 0.014 * (u ** 1.6)
        droop_z = -0.009 * (u ** 1.8)
        r_new = (r * r_scale) + radial_offset if r > 1e-5 else 0.0
        ca, sa = (x / r, z / r) if r > 1e-5 else (1.0, 0.0)
        return Vector((r_new * ca + droop_x, y_new, r_new * sa + droop_z))

    crown_defl_g = _deflate_dome_pt(crown_inf_g)

    def _strap_orient_quat_g(p1_g, p0_g):
        dv = (p0_g - p1_g).normalized()
        return Vector((0.0, 0.0, 1.0)).rotation_difference(rc.g2b(tuple(dv)))

    strap_pivs = []
    grom_objs = []
    for i in range(8):
        a = i * math.pi / 4.0
        ca, sa = math.cos(a), math.sin(a)
        p1_w = Vector((0.009 * ca, y_coll, 0.009 * sa))
        p0_inf = Vector((0.134 * ca, 0.244, 0.134 * sa))
        p0_def = _deflate_dome_pt(p0_inf, radial_offset=0.002)
        sp = _attach(rc.add_empty(f"LBI_StrapPiv_{i}", (p1_w.x, p1_w.y - buoy_y0, p1_w.z), (0, 0, 0), 0.012, col, display_type='PLAIN_AXES'), buoy_piv)
        sp.rotation_mode = 'QUATERNION'
        sp.rotation_quaternion = _strap_orient_quat_g(p1_w, p0_inf)
        # Strap cylinder runs along local +Z (Blender +Z -> mapped onto p0-p1 by rotation_quaternion)
        s_mesh = rc.build_lathe_mesh(f"LBI_Strap_{i}", [(0.0, 0.0), (0.0040, 0.0), (0.0040, strap_len), (0.0, strap_len)], segs=10, closed_profile=False)
        s_obj = bpy.data.objects.new(f"LBI_Strap_{i}", s_mesh)
        rc.set_mat(s_obj, mats["nylon_webbing"])
        rc.link_obj(s_obj, col)
        rc.add_edge_split_sharp(s_obj)
        _attach(s_obj, sp)
        strap_pivs.append((sp, p1_w, p0_inf, p0_def))

        g_inf = Vector((0.135 * ca, 0.246, 0.135 * sa))
        g_def = _deflate_dome_pt(g_inf, radial_offset=0.001)
        g_obj = _attach(rc.create_cyl(f"LBI_Grom_{i}", 0.006, 0.008, (g_inf.x, g_inf.y - buoy_y0, g_inf.z), (ca, 0, sa), mats["steel"], col, 12), buoy_piv)
        grom_objs.append((g_obj, g_inf, g_def))

    # Apply ALL modifiers in acc_lift_bag_inflated BEFORE creating Shape Keys so export_apply=False keeps exact shading!
    for o in rc._iter_col_objs(col):
        if o.type == 'MESH':
            rc.apply_modifiers_to_mesh(o)

    def _add_deflated_shape_key(obj, is_band=False):
        obj.shape_key_add(name="Basis", from_mix=False)
        sk = obj.shape_key_add(name="Deflated", from_mix=False)
        for vi, vert in enumerate(obj.data.vertices):
            # Blender local -> Godot world (before buoy_piv sway)
            p_w = Vector((vert.co.x, vert.co.z + buoy_y0, -vert.co.y))
            rad_off = 0.0
            if is_band:
                # Preserve exact band radial thickness (+0.0028 outer / -0.0012 inner) against deflated dome surface!
                r_cur = math.hypot(p_w.x, p_w.z)
                ang = math.atan2(p_w.z, p_w.x)
                la = 0.032 * math.sin(math.pi * max(0.0, min(1.0, (p_w.y - 0.23) / 0.36)))
                r_surf = _dome_r(p_w.y) * (1.0 + la * abs(math.sin(4.0 * ang)))
                rad_off = r_cur - r_surf
                p_surf = Vector((r_surf * math.cos(ang), p_w.y, r_surf * math.sin(ang)))
                p_new_w = _deflate_dome_pt(p_surf, radial_offset=rad_off)
            else:
                p_new_w = _deflate_dome_pt(p_w, radial_offset=0.0)
            sk.data[vi].co = rc.g2b((p_new_w.x, p_new_w.y - buoy_y0, p_new_w.z))
        sk.value = 0.0
        return obj.data.shape_keys

    sk_dome = _add_deflated_shape_key(o_dome, is_band=False)
    sk_band = _add_deflated_shape_key(o_rb, is_band=True)
    sk_rim = _add_deflated_shape_key(o_rim, is_band=False)

    # --- NLA Clips (30 FPS): inflate [30f], float_sway [48f] ---
    def _inflate_w(f):
        # Deflated weight 1.0 -> 0.0 with brisk CO2 pop & tiny taut over-inflation settle!
        u = f / 30.0
        if u <= 0.40:
            return 1.0 - 0.58 * rc.smoothstep(u / 0.40)
        elif u <= 0.86:
            return 0.42 * (1.0 - rc.smoothstep((u - 0.40) / 0.46))
        else:
            # Tiny 0.0 -> 0.03 -> 0.0 taut PVC settle
            return 0.03 * math.sin(math.pi * (u - 0.86) / 0.14)

    def _key_lbi_state(track_name, frames_end, w_fn, buoy_rot_fn=None, cord_rot_fn=None):
        frames = list(range(frames_end + 1))
        for tag, sk in [("Dome", sk_dome), ("Band", sk_band), ("Rim", sk_rim)]:
            def _sk_keys(key_id, fn=w_fn):
                kb = key_id.key_blocks["Deflated"]
                for f in frames:
                    kb.value = fn(f)
                    kb.keyframe_insert(data_path='value', frame=f)
            rc.add_nla_clip(sk, track_name, f"LBI_SK_{tag}__{track_name}", _sk_keys, 0, frames_end, interpolation='LINEAR')

        def _vp_keys(o):
            for f in frames:
                p = crown_inf_g.lerp(crown_defl_g, w_fn(f))
                _key_loc_g(o, (p.x, p.y - buoy_y0, p.z), f)
        rc.add_nla_clip(valve_piv, track_name, f"LBI_Valve__{track_name}", _vp_keys, 0, frames_end, interpolation='LINEAR')

        for idx, (sp, p1_w, p0_inf, p0_def) in enumerate(strap_pivs):
            def _sp_keys(o, p1=p1_w, pi=p0_inf, pd=p0_def):
                prev_q = None
                for f in frames:
                    p0 = pi.lerp(pd, w_fn(f))
                    q = rc.ensure_quat_continuity(prev_q, _strap_orient_quat_g(p1, p0))
                    prev_q = q
                    o.rotation_mode = 'QUATERNION'
                    o.rotation_quaternion = q
                    o.keyframe_insert(data_path='rotation_quaternion', frame=f)
            rc.add_nla_clip(sp, track_name, f"LBI_Strap_{idx}__{track_name}", _sp_keys, 0, frames_end, interpolation='LINEAR')

        for idx, (go, g_inf, g_def) in enumerate(grom_objs):
            def _gr_keys(o, gi=g_inf, gd=g_def):
                for f in frames:
                    p = gi.lerp(gd, w_fn(f))
                    _key_loc_g(o, (p.x, p.y - buoy_y0, p.z), f)
            rc.add_nla_clip(go, track_name, f"LBI_Grom_{idx}__{track_name}", _gr_keys, 0, frames_end, interpolation='LINEAR')

        if buoy_rot_fn is not None:
            def _bp_keys(o):
                prev_q = None
                for f in frames:
                    prev_q = _key_rot_g(o, buoy_rot_fn(f), f, prev_q=prev_q)
            rc.add_nla_clip(buoy_piv, track_name, f"LBI_Buoy__{track_name}", _bp_keys, 0, frames_end, interpolation='LINEAR')
        else:
            rc.add_nla_clip(buoy_piv, track_name, f"LBI_Buoy__{track_name}",
                            lambda o: [_key_rot_g(o, (0.0, 0.0, 0.0), f) for f in (0, frames_end)],
                            0, frames_end, interpolation='LINEAR')

        if cord_rot_fn is not None:
            def _cp_keys(o):
                prev_q = None
                for f in frames:
                    prev_q = _key_rot_g(o, cord_rot_fn(f), f, prev_q=prev_q)
            rc.add_nla_clip(cord_piv, track_name, f"LBI_Cord__{track_name}", _cp_keys, 0, frames_end, interpolation='LINEAR')
        else:
            # Slight drape relaxation when deflated so lanyard hugs crumpled bag cleanly
            def _cp_inf(o):
                prev_q = None
                for f in frames:
                    prev_q = _key_rot_g(o, (0.0, 0.0, 10.0 * w_fn(f)), f, prev_q=prev_q)
            rc.add_nla_clip(cord_piv, track_name, f"LBI_Cord__{track_name}", _cp_inf, 0, frames_end, interpolation='LINEAR')

    _key_lbi_state("inflate", 30, _inflate_w)
    _key_lbi_state(
        "float_sway", 48,
        lambda f: 0.025 * (0.5 - 0.5 * math.cos(2.0 * math.pi * f / 48.0)),
        buoy_rot_fn=lambda f: (
            4.2 * math.sin(2.0 * math.pi * f / 48.0),
            0.0,
            3.0 * math.cos(2.0 * math.pi * f / 48.0),
        ),
        cord_rot_fn=lambda f: (
            7.5 * math.sin(2.0 * math.pi * f / 48.0 - 0.9),
            0.0,
            2.5 * (0.5 - 0.5 * math.cos(4.0 * math.pi * f / 48.0)),
        ),
    )

    # Restore taut inflated rest pose (Deflated = 0.0)
    for sk in (sk_dome, sk_band, sk_rim):
        sk.key_blocks["Deflated"].value = 0.0
    _reset_obj_pose_g(buoy_piv, (0.0, buoy_y0, 0.0), (0, 0, 0))
    _reset_obj_pose_g(valve_piv, (0.0, 0.581 - buoy_y0, 0.0), (0, 0, 0))
    _reset_obj_pose_g(cord_piv, (0.018, 0.008, 0.0), (0, 0, 0))
    for sp, p1_w, p0_inf, _pd in strap_pivs:
        sp.rotation_mode = 'QUATERNION'
        sp.rotation_quaternion = _strap_orient_quat_g(p1_w, p0_inf)
    for go, g_inf, _gd in grom_objs:
        go.location = rc.g2b((g_inf.x, g_inf.y - buoy_y0, g_inf.z))
    return col, root, "acc_lift_bag_inflated"


# ---------------------------------------------------------------------------
# 8) Ping360 Mechanical Scanning Sonar (SonarHead +Y spin)
# ---------------------------------------------------------------------------
def build_ping360_sonar(mats):
    col = rc.make_col("ACC_ping360_sonar")
    root = rc.add_empty("Ping360Sonar", (0, 0, 0), (0, 0, 0), 0.03, col)

    # Bottom 4-bolt mounting flange (y = 0) matching ROV Ping360_Pad
    rc.create_cyl("P360_Flange", 0.033, 0.006, (0, 0.003, 0), (0, 1, 0), mats["alu_dark"], col, 36, bevel=0.0014, parent=root)
    for bi in range(4):
        a = bi * math.pi * 0.5 + math.pi * 0.25
        rc.add_bolt(f"Bolt_P360_{bi}", (0.0275 * math.cos(a), 0.006, 0.0275 * math.sin(a)), (0, 1, 0), 0.0028, mats["steel"], col, parent=root)
    rc.create_cyl("P360_LowerBody", 0.027, 0.024, (0, 0.018, 0), (0, 1, 0), mats["alu_dark"], col, 40, bevel=0.0018, parent=root)
    rc.create_cyl("P360_BlueCollar", 0.0295, 0.007, (0, 0.031, 0), (0, 1, 0), mats["alu_blue"], col, 40, bevel=0.0012, parent=root)
    rc.add_penetrator("P360_Pen", (0, 0.017, 0.026), (0, 0, 1), mats, col, root, scale=0.80, silver=True)
    rc.create_cable("P360_Cable", [(0, 0.017, 0.048), (0, 0.012, 0.064), (0, -0.006, 0.068)], 0.0032, mats["rubber"], col, parent=root)

    # Smoked translucent acoustic polyurethane upper dome
    rc.create_lathe("P360_Dome", [
        (0.027, 0.034), (0.0305, 0.034), (0.0305, 0.068), (0.027, 0.075), (0.018, 0.077), (0.0, 0.077),
        (0.0, 0.073), (0.026, 0.071), (0.027, 0.066), (0.027, 0.034),
    ], (0, 0, 0), (0, 1, 0), 44, mats["ping_dome"], col, parent=root, angle_deg=60)

    # Internal rotating acoustic transducer head (SonarHead — rotates around +Y!)
    hpiv = rc.add_empty("SonarHead", (0, 0.052, 0), (0, 0, 0), 0.024, col, parent=root)
    _attach(rc.create_cyl("P360_Shaft", 0.006, 0.024, (0, -0.010, 0), (0, 1, 0), mats["steel"], col, 18), hpiv)
    _attach(rc.create_box("P360_TransBlock", (0.028, 0.026, 0.030), (0, 0.002, -0.002), mats["alu_silver"], col, bevel=0.003), hpiv)
    _attach(rc.create_box("P360_PiezoFace", (0.018, 0.020, 0.005), (0, 0.002, -0.018), mats["piezo"], col, bevel=0.001), hpiv)
    _attach(rc.create_box("P360_SweepLED", (0.014, 0.003, 0.004), (0, 0.014, -0.017), mats["led_green"], col), hpiv)

    # --- NLA Clip (30 FPS): scan_loop [36f, LOOP_LINEAR] ---
    _add_spin_loop_nla(hpiv, "scan_loop", (0, 1, 0), 36, "P360_SonarHead__scan_loop")
    _reset_obj_pose_g(hpiv, (0, 0.052, 0), (0, 0, 0))
    return col, root, "acc_ping360_sonar"


# ---------------------------------------------------------------------------
# 9) Ping1D Altimeter / Echosounder (Cobalt-Blue Anodized, -Y down)
# ---------------------------------------------------------------------------
def build_ping1d_altimeter(mats):
    col = rc.make_col("ACC_ping1d_altimeter")
    root = rc.add_empty("Ping1DAltimeter", (0, 0, 0), (0, 0, 0), 0.025, col)

    rc.create_cyl("P1D_Flange", 0.025, 0.005, (0, -0.0025, 0), (0, 1, 0), mats["alu_dark"], col, 32, bevel=0.0012, parent=root)
    for bi in range(4):
        a = bi * math.pi * 0.5 + math.pi * 0.25
        rc.add_bolt(f"Bolt_P1D_{bi}", (0.020 * math.cos(a), -0.005, 0.020 * math.sin(a)), (0, -1, 0), 0.0022, mats["steel"], col, parent=root)

    # Signature cobalt-blue anodized finned cylindrical barrel
    prof = [(0.0, -0.005), (0.021, -0.005), (0.021, -0.011)]
    yc = -0.011
    for _ in range(5):
        prof.extend([(0.0225, yc), (0.0225, yc - 0.0026), (0.0195, yc - 0.0026), (0.0195, yc - 0.0054)])
        yc -= 0.0054
    prof.extend([(0.021, -0.041), (0.0, -0.041)])
    rc.create_lathe("P1D_Barrel", prof, (0, 0, 0), (0, 1, 0), 40, mats["alu_blue"], col, parent=root, closed_profile=False)
    rc.create_cyl("P1D_Transducer", 0.0175, 0.006, (0, -0.043, 0), (0, 1, 0), mats["kemi_acetal"] if "kemi_acetal" in mats else mats["rubber"], col, 36, bevel=0.0016, parent=root)
    rc.create_cyl("P1D_PiezoCenter", 0.012, 0.002, (0, -0.0462, 0), (0, 1, 0), mats["piezo"], col, 32, parent=root)
    rc.create_cyl("P1D_LED", 0.0028, 0.002, (0.014, -0.0458, 0.0), (0, 1, 0), mats["led_green"], col, 12, parent=root)
    rc.add_penetrator("P1D_Pen", (0, -0.016, 0.020), (0, 0, 1), mats, col, root, scale=0.72, silver=True)
    return col, root, "acc_ping1d_altimeter"


# ---------------------------------------------------------------------------
# 10) Water Linked DVL-A50 (Yellow/Black 4-Beam 22.5-deg Phased-Array DVL)
# ---------------------------------------------------------------------------
def build_dvl_a50(mats):
    col = rc.make_col("ACC_dvl_a50")
    root = rc.add_empty("DVLPod", (0, 0, 0), (0, 0, 0), 0.03, col)

    rc.create_2d_plate("DVL_MountPlate", rc.round_poly_2d([(-0.028, -0.024), (0.028, -0.024), (0.028, 0.024), (-0.028, 0.024)], 0.006, 4),
                       [], 0.005, 0.001, 'XZ', -0.0025, mats["alu_dark"], col, parent=root)
    for sx in (-0.021, 0.021):
        for sz in (-0.017, 0.017):
            rc.add_bolt(f"Bolt_DVL_{sx:+.3f}_{sz:+.3f}", (sx, -0.005, sz), (0, -1, 0), 0.0024, mats["steel"], col, parent=root)

    # Low-profile compact Ø66 mm puck with iconic safety-yellow protective bezel collar
    rc.create_cyl("DVL_Puck", 0.033, 0.020, (0, -0.014, 0), (0, 1, 0), mats["alu_dark"], col, 48, bevel=0.0025, parent=root)
    rc.create_cyl("DVL_YellowRing", 0.0348, 0.011, (0, -0.018, 0), (0, 1, 0), mats["alu_yellow"], col, 48, bevel=0.002, parent=root)
    rc.add_penetrator("DVL_Pen", (0, -0.012, 0.032), (0, 0, 1), mats, col, root, scale=0.72, silver=True)
    rc.create_cyl("DVL_LED", 0.0032, 0.002, (0, -0.0245, -0.022), (0, 1, 0), mats["led_green"], col, 14, parent=root)

    # 4 circular piezo-ceramic phased-array transducers angled outward 22.5 deg (Janus configuration!)
    tilt = math.radians(22.5)
    for i in range(4):
        a = i * math.pi * 0.5 + math.pi * 0.25
        ca, sa = math.cos(a), math.sin(a)
        ax = (ca * math.sin(tilt), -math.cos(tilt), sa * math.sin(tilt))
        pos = (0.017 * ca, -0.0245, 0.017 * sa)
        rc.create_cyl(f"DVL_Bezel_{i}", 0.0102, 0.007, pos, ax, mats["rubber"], col, 28, bevel=0.0012, parent=root)
        p2 = (pos[0] + ax[0] * 0.0028, pos[1] + ax[1] * 0.0028, pos[2] + ax[2] * 0.0028)
        rc.create_cyl(f"DVL_Piezo_{i}", 0.0080, 0.003, p2, ax, mats["piezo"], col, 28, bevel=0.0006, parent=root)
    return col, root, "acc_dvl_a50"


# ---------------------------------------------------------------------------
# 11) Dual 10 cm Green Scaling Lasers (exact x = ±0.050 m beam spacing!)
# ---------------------------------------------------------------------------
def build_scaling_lasers(mats):
    col = rc.make_col("ACC_scaling_lasers")
    root = rc.add_empty("ScalingLasers", (0, 0, 0), (0, 0, 0), 0.025, col)

    # CNC carbon/aluminum 100 mm calibration bridge w/ stadium lightening slot
    bar = rc.round_poly_2d([(-0.058, -0.010), (0.058, -0.010), (0.058, 0.010), (-0.058, 0.010)], 0.004, 3)
    rc.create_2d_plate("SL_Bridge", bar, [rc.stadium_2d(0, 0, 0.048, 0.007)], 0.008, 0.0014, 'XZ', 0.0, mats["alu_dark"], col, parent=root)
    rc.create_box("SL_CenterMount", (0.032, 0.016, 0.018), (0, 0.011, 0), mats["alu_silver"], col, bevel=0.0018, parent=root)
    for sx in (-0.010, 0.010):
        rc.add_bolt(f"Bolt_SL_C_{sx:+.3f}", (sx, 0.019, 0), (0, 1, 0), 0.0022, mats["steel"], col, parent=root)

    for side, tag in [(-1.0, "Left"), (1.0, "Right")]:
        lx = side * 0.050  # exact 100.0 mm separation!
        rc.create_cyl(f"SL_Clamp_{tag}", 0.0098, 0.014, (lx, 0.0, 0.0), (0, 0, 1), mats["alu_titanium"], col, 24, bevel=0.0014, parent=root)
        rc.create_cyl(f"SL_Tube_{tag}", 0.0072, 0.048, (lx, 0.0, -0.006), (0, 0, 1), mats["alu_dark"], col, 24, bevel=0.0012, parent=root)
        rc.create_cyl(f"SL_Warn_{tag}", 0.0076, 0.006, (lx, 0.0, -0.020), (0, 0, 1), mats["alu_yellow"], col, 24, parent=root)
        rc.create_cyl(f"SL_Bezel_{tag}", 0.0078, 0.005, (lx, 0.0, -0.030), (0, 0, 1), mats["alu_silver"], col, 24, bevel=0.001, parent=root)
        rc.create_cyl(f"SL_Lens_{tag}", 0.0046, 0.003, (lx, 0.0, -0.0325), (0, 0, 1), mats["led_laser_green"], col, 20, parent=root)
        rc.add_empty(f"Laser{tag}_Tip", (lx, 0.0, -0.034), (0, 0, 0), 0.012, col, parent=root)
        rc.create_cable(f"SL_Cable_{tag}", [
            (lx, 0, 0.018), (lx * 0.85, 0, 0.034), (side * 0.012, 0, 0.040), (0, 0, 0.048),
        ], 0.0020, mats["rubber"], col, parent=root, bevel_res=4, res_u=10)
    rc.create_cyl("SL_YHub", 0.0055, 0.012, (0, 0, 0.046), (0, 0, 1), mats["rubber"], col, 14, bevel=0.0015, parent=root)
    return col, root, "acc_scaling_lasers"


# ---------------------------------------------------------------------------
# 12) Auxiliary Fixed Subsea Camera Pod
# ---------------------------------------------------------------------------
def build_aux_fixed_camera(mats):
    col = rc.make_col("ACC_aux_fixed_camera")
    root = rc.add_empty("AuxFixedCameraPod", (0, 0, 0), (0, 0, 0), 0.025, col)

    rc.create_box("AC_Body", (0.038, 0.032, 0.044), (0, 0, 0), mats["alu_dark"], col, bevel=0.0045, segs=3, parent=root)
    for fi in range(4):
        fz = -0.010 + fi * 0.008
        rc.create_box(f"AC_Fin_{fi}", (0.041, 0.035, 0.003), (0, 0, fz), mats["alu_titanium"], col, bevel=0.001, parent=root)
    # Cobalt-blue anodized front lens bezel + sapphire glass + 4 micro bolts + green rec LED
    rc.create_cyl("AC_BlueBezel", 0.0145, 0.010, (0, 0, -0.025), (0, 0, 1), mats["alu_blue"], col, 32, bevel=0.0018, parent=root)
    rc.create_cyl("AC_LensRing", 0.0115, 0.004, (0, 0, -0.030), (0, 0, 1), mats["alu_silver"], col, 28, bevel=0.0008, parent=root)
    rc.create_cyl("AC_Glass", 0.0100, 0.003, (0, 0, -0.0315), (0, 0, 1), mats["lens"], col, 28, bevel=0.0008, parent=root)
    rc.create_cyl("AC_RecLED", 0.0024, 0.002, (0.012, 0.010, -0.0225), (0, 0, 1), mats["led_green"], col, 12, parent=root)
    for sx in (-0.013, 0.013):
        for sy in (-0.010, 0.010):
            rc.add_bolt(f"Bolt_AC_{sx:+.3f}_{sy:+.3f}", (sx, sy, -0.022), (0, 0, -1), 0.0018, mats["steel"], col, parent=root)
    rc.add_penetrator("AC_Pen", (0, 0, 0.022), (0, 0, 1), mats, col, root, scale=0.72, silver=True)
    rc.create_cable("AC_Pigtail", [(0, 0, 0.042), (0, 0.010, 0.056)], 0.0028, mats["rubber"], col, parent=root)

    # Articulated CNC silver U-fork mounting yoke + 2x M3 top mount bolts + red thumbscrews
    rc.create_box("AC_YokeTop", (0.048, 0.005, 0.016), (0, 0.024, 0.0), mats["alu_silver"], col, bevel=0.0012, parent=root)
    for sx in (-0.014, 0.014):
        rc.add_bolt(f"Bolt_ACY_{sx:+.3f}", (sx, 0.0265, 0.0), (0, 1, 0), 0.0020, mats["steel"], col, parent=root)
    for side in (-1.0, 1.0):
        rc.create_box(f"AC_YokeArm_{side:+.0f}", (0.0045, 0.026, 0.014), (side * 0.0225, 0.012, 0.0), mats["alu_silver"], col, bevel=0.001, parent=root)
        rc.create_cyl(f"AC_Knob_{side:+.0f}", 0.0055, 0.006, (side * 0.027, 0.0, 0.0), (1, 0, 0), mats["alu_red"], col, 18, bevel=0.0012, parent=root)
    rc.add_empty("CamLens_Origin", (0, 0, -0.033), (0, 0, 0), 0.014, col, parent=root)
    return col, root, "acc_aux_fixed_camera"


# ---------------------------------------------------------------------------
# 13) Standalone Modular Lumen LED Pod (w/ U-Yoke & Universal Split Clamp)
# ---------------------------------------------------------------------------
def build_lumen_led_standalone(mats):
    col = rc.make_col("ACC_lumen_led")
    root = rc.add_empty("LumenLightPod", (0, 0, 0), (0, 0, 0), 0.025, col)

    rc.build_lumen_pod("LumenCore", (0, 0, 0), (0, 0, 0), mats, col, root, scale=1.08)
    rc.add_penetrator("LL_Pen", (0, 0, 0.019), (0, 0, 1), mats, col, root, scale=0.68, silver=True)
    rc.create_cable("LL_Pigtail", [(0, 0, 0.038), (0, 0.012, 0.052)], 0.0026, mats["rubber"], col, parent=root)

    # Silver U-yoke + split Ø16 mm universal crossbar clamp + knurled red thumbscrew
    rc.create_box("LL_YokeTop", (0.046, 0.005, 0.016), (0, 0.025, -0.002), mats["alu_silver"], col, bevel=0.0012, parent=root)
    for side in (-1.0, 1.0):
        rc.create_box(f"LL_YokeArm_{side:+.0f}", (0.0045, 0.026, 0.014), (side * 0.022, 0.013, -0.002), mats["alu_silver"], col, bevel=0.001, parent=root)
        rc.add_bolt(f"Bolt_LL_{side:+.0f}", (side * 0.024, 0.0, -0.002), (side, 0, 0), 0.0028, mats["steel"], col, parent=root)
    bc_em = rc.add_empty("BarClamp_16", (0, 0.037, -0.002), (0, 0, 0), 0.016, col, parent=root, display_type='PLAIN_AXES')
    rc.create_lathe("LL_BarClamp", [
        (0.0085, -0.010), (0.0135, -0.010), (0.0135, 0.010), (0.0085, 0.010),
    ], (0, 0.037, -0.002), (1, 0, 0), 28, mats["alu_dark"], col, parent=bc_em)
    rc.create_cyl("LL_ClampKnob", 0.0055, 0.007, (0, 0.050, -0.002), (0, 1, 0), mats["alu_red"], col, 18, bevel=0.0012, parent=bc_em)
    rc.add_empty("LightEmitter_Origin", (0, 0, -0.030), (0, 0, 0), 0.014, col, parent=root)
    return col, root, "acc_lumen_led"


# ---------------------------------------------------------------------------
# 14) Auxiliary 3" Finned Aluminum 4S LiPo Battery Tube
# ---------------------------------------------------------------------------
def build_aux_battery_tube(mats):
    col = rc.make_col("ACC_aux_battery_tube")
    root = rc.add_empty("AuxBatteryTube", (0, 0, 0), (0, 0, 0), 0.04, col)
    cy = -0.046  # top of mounting cradles sits at y = 0.0

    # Finned 3" hard-anodized dark-titanium aluminum enclosure (L = 246 mm)
    zf, za = -0.105, 0.105
    prof = [(0.0, zf), (0.040, zf), (0.040, -0.080)]
    zc = -0.080
    while zc < 0.076:
        prof.extend([(0.0422, zc), (0.0422, zc + 0.0038), (0.0378, zc + 0.0038), (0.0378, zc + 0.0082)])
        zc += 0.0082
    prof.extend([(0.040, za), (0.0, za)])
    rc.create_lathe("AB_Tube", prof, (0, cy, 0), (0, 0, 1), 48, mats["alu_titanium"], col, parent=root, closed_profile=False)

    for zp, zd, zt, col_ring in [(zf, -1.0, "Fwd", "alu_blue"), (za, 1.0, "Aft", "alu_red")]:
        rc.create_cyl(f"AB_Cap_{zt}", 0.0435, 0.018, (0, cy, zp + zd * 0.009), (0, 0, 1), mats["alu_dark"], col, 44, bevel=0.0022, parent=root)
        rc.create_lathe(f"AB_Ring_{zt}", [(0.042, zp - zd * 0.004), (0.0445, zp - zd * 0.004), (0.0445, zp), (0.042, zp)],
                        (0, cy, 0), (0, 0, 1), 44, mats[col_ring], col, parent=root)
        for bi in range(8):
            a = bi * math.pi / 4.0
            rc.add_bolt(f"Bolt_AB_{zt}_{bi}", (0.036 * math.cos(a), cy + 0.036 * math.sin(a), zp + zd * 0.018), (0, 0, zd), 0.0028, mats["steel"], col, parent=root)

    # Rear PRV vent valve + twin WetLink heavy power pigtail + XT90 connector plug
    rc.create_cyl("AB_PRV", 0.0068, 0.010, (0, cy + 0.018, za + 0.022), (0, 0, 1), mats["alu_red"], col, 16, parent=root)
    for side in (-1.0, 1.0):
        rc.add_penetrator(f"AB_Pen_{side:+.0f}", (side * 0.014, cy - 0.008, za + 0.018), (0, 0, 1), mats, col, root, scale=0.95, silver=True)
        rc.create_cable(f"AB_Wire_{side:+.0f}", [
            (side * 0.014, cy - 0.008, za + 0.042), (side * 0.012, cy - 0.004, za + 0.072), (side * 0.006, cy, za + 0.088),
        ], 0.0040, mats["rubber"], col, parent=root)
    rc.create_box("AB_XT90", (0.022, 0.012, 0.022), (0, cy, za + 0.098), mats["xt90"], col, bevel=0.0022, parent=root)

    # Twin CNC mounting saddle cradles + stainless retaining strap rings
    for sz in (-0.068, 0.068):
        rc.create_lathe(f"AB_Strap_{sz:.3f}", [(0.042, sz - 0.008), (0.045, sz - 0.008), (0.045, sz + 0.008), (0.042, sz + 0.008)],
                        (0, cy, 0), (0, 0, 1), 44, mats["alu_dark"], col, parent=root)
        rc.create_box(f"AB_Saddle_{sz:.3f}", (0.056, 0.008, 0.020), (0, -0.004, sz), mats["alu_silver"], col, bevel=0.0016, parent=root)
        for sx in (-0.021, 0.021):
            rc.add_bolt(f"Bolt_ABS_{sz:.3f}_{sx:+.3f}", (sx, 0.0, sz), (0, 1, 0), 0.0028, mats["steel"], col, parent=root)
    return col, root, "acc_aux_battery_tube"


# ---------------------------------------------------------------------------
# 15) Modular 200 g Lead Trim Ballast Weight
# ---------------------------------------------------------------------------
def build_ballast_weight(mats):
    col = rc.make_col("ACC_ballast_weight")
    root = rc.add_empty("BallastWeight", (0, 0, 0), (0, 0, 0), 0.02, col)
    outer = rc.round_poly_2d([(-0.014, -0.026), (0.014, -0.026), (0.014, 0.026), (-0.014, 0.026)], 0.0045, 4)
    holes = [rc.circle_2d(0.0, -0.014, 0.0042, 18), rc.circle_2d(0.0, 0.014, 0.0042, 18)]
    rc.create_2d_plate("BW_Brick", outer, holes, 0.018, 0.0026, 'XZ', 0.0, mats["lead"], col, parent=root, bevel_res=3)
    rc.create_box("BW_Band", (0.0298, 0.0196, 0.009), (0, 0, 0), mats["alu_silver"], col, bevel=0.0014, parent=root)
    for sz in (-0.014, 0.014):
        rc.add_bolt(f"Bolt_BW_{sz:+.3f}", (0, 0.0055, sz), (0, 1, 0), 0.0034, mats["steel"], col, parent=root)
    return col, root, "acc_ballast_weight"


# ---------------------------------------------------------------------------
# Studio & Multi-Plate Showcase Renderer
# ---------------------------------------------------------------------------
def _place_root(root, pos_g, rot_deg_g=(0, 0, 0)):
    root.location = rc.g2b(pos_g)
    root.rotation_mode = 'QUATERNION'
    root.rotation_quaternion = rc.grot_to_bmat(rot_deg_g).to_quaternion()


def _set_col_visible(col, visible):
    col.hide_render = not visible
    col.hide_viewport = not visible


def build_all_accessories(out_dir, samples=48, do_render=True, plate_filter=""):
    rc.clear_caches()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = 30
    scene.render.fps_base = 1.0
    mats = rc.create_materials()
    _add_acc_materials(mats)

    acc_dir = os.path.join(out_dir, "accessories")
    os.makedirs(acc_dir, exist_ok=True)

    builders = [
        build_newton_gripper,
        build_heavy_arm_5dof,
        build_rope_cutter,
        build_cleaning_brush,
        build_thermal_probe,
        build_lift_bag_dispenser,
        build_lift_bag_inflated,
        build_ping360_sonar,
        build_ping1d_altimeter,
        build_dvl_a50,
        build_scaling_lasers,
        build_aux_fixed_camera,
        build_lumen_led_standalone,
        build_aux_battery_tube,
        build_ballast_weight,
    ]

    items = {}
    summary = []
    for fn in builders:
        col, root, fname = fn(mats)
        bpy.context.view_layer.update()
        no, nt = rc.count_stats(col)
        has_sk = rc.collection_has_shape_keys(col)
        has_anim = rc.collection_has_nla(col)
        glb_path = os.path.join(acc_dir, f"{fname}.glb")
        rc.export_glb(
            col,
            glb_path,
            export_animations=True,
            export_animation_mode='NLA_TRACKS',
            export_nla_strips=True,
            export_apply=not has_sk,
            export_morph=True,
            export_morph_normal=True,
        )
        kb = os.path.getsize(glb_path) / 1024.0
        print(f"[STATS] {fname}: {no} mesh objects, {nt:,} eval tris, {kb:.1f} KB (anim={has_anim}, morph={has_sk})")
        summary.append((fname, no, nt, kb))
        items[fname] = (col, root)
        _set_col_visible(col, False)

    # Save master blend with all 15 laid out neatly on a clean showcase grid (y = 0 floor)
    studio = rc.build_studio(0.0, scale=0.85)
    # Slightly brighten studio floor & lights for crisp dark-anodized & stainless macro readability
    floor = bpy.data.objects.get("StudioFloor")
    if floor:
        rc.set_mat(floor, rc.make_pbr("Acc_StudioFloor", (0.042, 0.052, 0.066), roughness=0.30, coat=0.18, coat_rough=0.18, bevel_r=0.0, ao_strength=0.0))
    rc.configure_cycles(scene, samples=samples)
    scene.view_settings.exposure = -0.05

    renders_dir = os.path.join(out_dir, "renders_accessories")

    def _stitch_horizontal(panel_paths, out_path, gap_px=8):
        import numpy as np
        imgs = [bpy.data.images.load(p, check_existing=False) for p in panel_paths]
        w_list = [im.size[0] for im in imgs]
        h = imgs[0].size[1]
        total_w = sum(w_list) + gap_px * (len(imgs) - 1)
        out_img = bpy.data.images.new("_stitch_tmp", width=total_w, height=h, alpha=False)
        canvas = np.empty((h, total_w, 4), dtype=np.float32)
        canvas[:, :, :] = (0.08, 0.10, 0.13, 1.0)
        x_off = 0
        for im, w in zip(imgs, w_list):
            arr = np.empty(h * w * 4, dtype=np.float32)
            im.pixels.foreach_get(arr)
            canvas[:, x_off:x_off + w, :] = arr.reshape((h, w, 4))
            x_off += w + gap_px
        out_img.pixels.foreach_set(canvas.ravel())
        out_img.filepath_raw = out_path
        out_img.file_format = 'PNG'
        out_img.save()
        for im in imgs:
            bpy.data.images.remove(im)
        bpy.data.images.remove(out_img)
        for p in panel_paths:
            if os.path.exists(p):
                os.remove(p)
        print(f"[STITCH] {out_path} ({total_w}x{h})")

    def _render_anim_compare(plate_name, key, pos_g, rot_g, stages, cam_pos, cam_tgt, lens_mm, rx=720, ry=640):
        if plate_filter and plate_filter not in plate_name:
            return
        os.makedirs(renders_dir, exist_ok=True)
        for c, _ in items.values():
            _set_col_visible(c, False)
        col, root = items[key]
        _set_col_visible(col, True)
        _place_root(root, pos_g, rot_g)
        panel_paths = []
        for idx, (clip_name, frame) in enumerate(stages):
            rc.set_collection_nla_pose(col, clip_name, frame)
            tmp_fname = f"_tmp_{idx}_{plate_name}"
            rc.render_views(scene, studio, renders_dir, [
                (tmp_fname, cam_pos, cam_tgt, lens_mm, rx, ry),
            ])
            panel_paths.append(os.path.join(renders_dir, tmp_fname))
        rc.mute_collection_nla(col)
        _stitch_horizontal(panel_paths, os.path.join(renders_dir, plate_name))

    def _render_plate(plate_name, placements, cam_pos, cam_tgt, lens_mm, rx=1440, ry=900):
        if plate_filter and plate_filter not in plate_name:
            return
        for col, _ in items.values():
            _set_col_visible(col, False)
        for key, pos_g, rot_g in placements:
            col, root = items[key]
            _set_col_visible(col, True)
            _place_root(root, pos_g, rot_g)
        bpy.context.view_layer.update()
        rc.render_views(scene, studio, renders_dir, [
            (plate_name, cam_pos, cam_tgt, lens_mm, rx, ry),
        ])

    if do_render:
        # Animation verification comparison plates (exact matched camera per asset!)
        _render_anim_compare(
            "anim_newton_open_vs_close.png", "acc_newton_gripper",
            (0.0, 0.034, 0.08), (0, -8, 0),
            [("idle_open", 0), ("close", 18)],
            (0.09, 0.19, -0.26), (0.00, 0.034, -0.055), 55.0, rx=720, ry=640,
        )
        _render_anim_compare(
            "anim_cutter_open_vs_close.png", "acc_rope_cutter",
            (0.0, 0.034, 0.08), (0, -10, 0),
            [("idle_open", 0), ("cut_snap", 6)],
            (0.08, 0.21, -0.24), (0.00, 0.034, -0.065), 55.0, rx=720, ry=640,
        )
        _render_anim_compare(
            "anim_heavy_arm_stow_vs_deploy.png", "acc_heavy_arm_5dof",
            (0.0, 0.044, 0.14), (0, -10, 0),
            [("stow", 20), ("deploy", 24)],
            (0.46, 0.24, -0.34), (0.00, 0.075, -0.06), 46.0, rx=760, ry=640,
        )
        _render_anim_compare(
            "anim_liftbag_inflate_stages.png", "acc_lift_bag_inflated",
            (0.0, 0.0045, 0.0), (0, 18, 0),
            [("inflate", 0), ("inflate", 15), ("inflate", 30)],
            (0.44, 0.54, -1.26), (0.00, 0.30, 0.00), 46.0, rx=560, ry=680,
        )
        _render_anim_compare(
            "anim_dispenser_pack_vs_deploy.png", "acc_lift_bag_dispenser",
            (0.0, 0.034, 0.06), (0, 18, 0),
            [("idle_packed", 0), ("deploy_bag", 18)],
            (0.36, 0.18, -0.44), (0.01, 0.030, -0.085), 48.0, rx=720, ry=580,
        )
        _render_anim_compare(
            "anim_probe_stowed_vs_extend.png", "acc_thermal_probe",
            (0.0, 0.034, 0.09), (0, -12, 0),
            [("idle_stowed", 0), ("probe_extend", 15)],
            (0.24, 0.16, -0.32), (0.00, 0.034, -0.10), 52.0, rx=720, ry=540,
        )

        # Plate 1: Manipulators & Rope Cutter Hero Lineup (Newton + Heavy 5-DoF Arm + Rope Cutter)
        _render_plate("acc_plate_manipulators.png", [
            ("acc_newton_gripper", (-0.175, 0.034, 0.06), (0, -14, 0)),
            ("acc_heavy_arm_5dof", ( 0.000, 0.040, 0.14), (0, -10, 0)),
            ("acc_rope_cutter",    ( 0.185, 0.034, 0.06), (0, -18, 0)),
        ], (0.50, 0.44, -0.82), (0.00, 0.04, -0.02), 50.0)

        # Plate 2: Close-up Macro of Newton 4-Bar Linkage & Rope Cutter Blade / Piston Clevis!
        _render_plate("acc_macro_arm_cutter.png", [
            ("acc_newton_gripper", (-0.072, 0.034, 0.075), (0, -6, 0)),
            ("acc_rope_cutter",    ( 0.072, 0.034, 0.075), (0, -14, 0)),
        ], (0.12, 0.29, -0.48), (0.00, 0.030, -0.045), 50.0)

        # Plate 3: Swappable Front Mission Tools (Cleaning Brush + Thermal Probe + Lift Bag Dispenser)
        _render_plate("acc_plate_tools.png", [
            ("acc_cleaning_brush",     (-0.185, 0.050, 0.06), (0, -14, 0)),
            ("acc_thermal_probe",      ( 0.000, 0.034, 0.09), (0, -10, 0)),
            ("acc_lift_bag_dispenser", ( 0.185, 0.034, 0.06), (0,  10, 0)),
        ], (0.46, 0.40, -0.82), (0.00, 0.048, -0.02), 50.0)

        # Plate 4: Inflated +22 kgf Parachute Lift Bag (alongside packed dispenser for scale!)
        _render_plate("acc_plate_liftbag.png", [
            ("acc_lift_bag_inflated",  (-0.08, 0.0045, 0.00), (0, 22, 0)),
            ("acc_lift_bag_dispenser", ( 0.23, 0.032,  0.02), (0, 24, 0)),
        ], (0.85, 0.52, -1.48), (0.02, 0.29, 0.00), 48.0)

        # Plate 5: Sensors, Lasers, Aux Camera & Lumen LED (DVL & Ping1D tilted to show underside transducers!)
        _render_plate("acc_plate_sensors.png", [
            ("acc_ping360_sonar",    (-0.165, 0.001,  0.035), (0, -22, 0)),
            ("acc_dvl_a50",          ( 0.000, 0.032,  0.025), (124, -18, 0)),
            ("acc_ping1d_altimeter", ( 0.145, 0.028,  0.030), (122, -26, 0)),
            ("acc_scaling_lasers",   (-0.145, 0.012, -0.105), (0, -12, 0)),
            ("acc_aux_fixed_camera", ( 0.015, 0.019, -0.105), (0, -16, 0)),
            ("acc_lumen_led",        ( 0.145, 0.021, -0.105), (0, -20, 0)),
        ], (0.42, 0.44, -0.74), (0.00, 0.032, -0.03), 50.0)

        # Plate 6: Auxiliary 3" Aluminum Battery Tube (3/4 rear angle showing PRV + XT90!) & Modular 200 g Lead Ballast Weight
        _render_plate("acc_plate_power_ballast.png", [
            ("acc_aux_battery_tube", ( 0.04, 0.091,  0.02), (0, -162, 0)),
            ("acc_ballast_weight",   ( 0.18, 0.009, -0.06), (0,   24, 0)),
        ], (0.48, 0.30, -0.66), (0.05, 0.045, -0.01), 50.0)

    # Restore all visible in a neat 3-row catalog layout & save master .blend
    grid = [
        ("acc_newton_gripper", (-0.36, 0.034, 0.0)), ("acc_heavy_arm_5dof", (-0.12, 0.040, 0.08)),
        ("acc_rope_cutter", (0.12, 0.034, 0.0)), ("acc_cleaning_brush", (0.36, 0.050, 0.0)),
        ("acc_thermal_probe", (-0.36, 0.034, 0.34)), ("acc_lift_bag_dispenser", (-0.12, 0.034, 0.34)),
        ("acc_aux_battery_tube", (0.14, 0.091, 0.34)), ("acc_ballast_weight", (0.34, 0.009, 0.34)),
        ("acc_ping360_sonar", (-0.36, 0.001, -0.28)), ("acc_ping1d_altimeter", (-0.22, 0.047, -0.28)),
        ("acc_dvl_a50", (-0.06, 0.030, -0.28)), ("acc_scaling_lasers", (0.12, 0.012, -0.28)),
        ("acc_aux_fixed_camera", (0.28, 0.019, -0.28)), ("acc_lumen_led", (0.40, 0.021, -0.28)),
        ("acc_lift_bag_inflated", (0.0, 0.010, 0.72)),
    ]
    for key, pos_g in grid:
        col, root = items[key]
        _set_col_visible(col, True)
        _place_root(root, pos_g, (0, 0, 0))
    bpy.context.view_layer.update()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(acc_dir, "rov_accessories_pack.blend"))
    print(f"[DONE] Exported {len(summary)} modular accessories to {acc_dir}")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--samples", type=int, default=48)
    ap.add_argument("--no-render", action="store_true")
    ap.add_argument("--plate", type=str, default="")
    args = ap.parse_args(argv)
    build_all_accessories(os.path.join(SCRIPT_DIR, "out"), samples=args.samples, do_render=not args.no_render, plate_filter=args.plate)


if __name__ == "__main__":
    main()
