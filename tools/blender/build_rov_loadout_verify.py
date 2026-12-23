#!/usr/bin/env python3
"""
ROVLab — Adapter Export & Full-Loadout Fit-Check Assembly Renderer.
1. Exports all 33 standalone detachable CNC adapters into tools/blender/out/adapters/adp_*.glb
   plus rov_adapters_pack.blend and tools/blender/out/rov_mount_manifest.json.
2. Appends each of the 5 updated ROVs directly from its .blend, snaps every compatible
   accessory & adapter using ONLY the exact coordinates in rov_mount_manifest.json,
   hides Ping360_BlankCap / BarClamp_16 where applicable, and renders Cycles verification
   plates (full loadouts + tight macro bracket close-ups + adapter flat-lay catalog).
"""

import argparse
import os
import sys
import bpy

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import rov_common as rc
import rov_mounts as rm


def _hide_subtree(obj):
    if obj is None:
        return
    obj.hide_render = True
    obj.hide_viewport = True
    for ch in obj.children:
        _hide_subtree(ch)


def _find_in_subtree(root, prefix):
    if root.name == prefix or root.name.startswith(prefix + "."):
        return root
    for ch in root.children:
        res = _find_in_subtree(ch, prefix)
        if res is not None:
            return res
    return None


def _place(obj, pos_g, rot_deg_g=(0, 0, 0)):
    obj.location = rc.g2b(pos_g)
    obj.rotation_mode = 'QUATERNION'
    obj.rotation_quaternion = rc.grot_to_bmat(rot_deg_g).to_quaternion()


def _append_collection(blend_path, col_name):
    with bpy.data.libraries.load(blend_path, link=False) as (data_from, data_to):
        if col_name not in data_from.collections:
            raise KeyError(f"Collection '{col_name}' not found in {blend_path}")
        data_to.collections = [col_name]
    col = data_to.collections[0]
    bpy.context.scene.collection.children.link(col)
    return col


def _root_empty_of(col, expected_name):
    for o in col.all_objects:
        if o.type == 'EMPTY' and o.parent is None and (o.name == expected_name or o.name.startswith(expected_name + ".")):
            return o
    for o in col.all_objects:
        if o.parent is None:
            return o
    return None


def _assemble_rov(out_dir, rov_id, rov_col_name, rov_root_name, loadout):
    """
    loadout: dict mapping Slot_* -> accessory key (e.g. 'acc_newton_gripper').
    Returns (scene, studio_y_floor, rov_root).
    """
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    spec = rm.MOUNT_SPECS[rov_id]

    rov_blend = os.path.join(out_dir, f"{rov_id}.blend")
    acc_blend = os.path.join(out_dir, "accessories", "rov_accessories_pack.blend")
    adp_blend = os.path.join(out_dir, "adapters", "rov_adapters_pack.blend")

    rov_col = _append_collection(rov_blend, rov_col_name)
    rov_root = _root_empty_of(rov_col, rov_root_name)

    ACC_ROOT_MAP = {
        "acc_newton_gripper": "NewtonGripper",
        "acc_heavy_arm_5dof": "HeavyArm5DoF",
        "acc_rope_cutter": "RopeCutter",
        "acc_cleaning_brush": "CleaningBrush",
        "acc_thermal_probe": "ThermalProbe",
        "acc_lift_bag_dispenser": "LiftBagDispenser",
        "acc_lift_bag_inflated": "LiftBagInflated",
        "acc_ping360_sonar": "Ping360Sonar",
        "acc_ping1d_altimeter": "Ping1DAltimeter",
        "acc_dvl_a50": "DVLPod",
        "acc_scaling_lasers": "ScalingLasers",
        "acc_aux_fixed_camera": "AuxFixedCameraPod",
        "acc_lumen_led": "LumenLightPod",
        "acc_aux_battery_tube": "AuxBatteryTube",
        "acc_ballast_weight": "BallastWeight",
    }

    for sname, acc_key in loadout.items():
        sdata = spec["slots"][sname]
        # Hide blanking cap if present
        if sdata.get("blank_cap"):
            _hide_subtree(_find_in_subtree(rov_root, sdata["blank_cap"]))

        # Append & mount adapter kit if required
        adp_glb = sdata.get("adapter_glb")
        if adp_glb:
            adp_stem = adp_glb.replace(".glb", "")
            adp_col = _append_collection(adp_blend, f"ADP_{adp_stem}")
            adp_col.hide_render = False
            adp_col.hide_viewport = False
            adp_root = _root_empty_of(adp_col, adp_stem)
            _place(adp_root, sdata.get("adapter_pos", [0, 0, 0]), sdata.get("adapter_rot_deg", [0, 0, 0]))
            rc.set_parent_keep(adp_root, rov_root)

        # Append & mount accessory directly at exact Slot_* coordinates
        acc_short = acc_key.replace("acc_", "")
        acc_col = _append_collection(acc_blend, f"ACC_{acc_short}")
        acc_col.hide_render = False
        acc_col.hide_viewport = False
        acc_root = _root_empty_of(acc_col, ACC_ROOT_MAP[acc_key])
        _place(acc_root, sdata["pos"], sdata["rot_deg"])
        if sdata.get("hide_child"):
            _hide_subtree(_find_in_subtree(acc_root, sdata["hide_child"]))
        rc.set_parent_keep(acc_root, rov_root)

    bpy.context.view_layer.update()
    use_subskid = ("Slot_AuxBattery" in loadout and spec.get("subskid_y_bot", spec["skid_y_bot"]) < spec["skid_y_bot"])
    y_floor = spec["subskid_y_bot"] if use_subskid else spec["skid_y_bot"]
    return scene, y_floor - 0.001, rov_root


def _render_adapters_catalog(out_dir, render_dir, samples):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    adp_blend = os.path.join(out_dir, "adapters", "rov_adapters_pack.blend")
    from mathutils import Vector
    showcase = [
        ("adp_heavy_arm_lbracket",    (-0.28, -0.24), (0, -28, 0)),
        ("adp_dvl_bar16_kobra6",      (-0.12, -0.24), (0, -24, 0)),
        ("adp_ping1d_bar16_fwd",      ( 0.04, -0.24), (0, -32, 0)),
        ("adp_laser_bar15",           ( 0.18, -0.24), (0, -18, 0)),
        ("adp_lumen_bar23",           ( 0.30, -0.24), (0, -22, 0)),
        ("adp_enginx_chin_tool",      (-0.26, -0.06), (0, -20, 0)),
        ("adp_enginx_dvl_bridge",     ( 0.02, -0.02), (0,  22, 0)),
        ("adp_enginx_ping360_saddle", ( 0.20, -0.02), (0, -15, 0)),
        ("adp_auxcam_rear_golyat8",   ( 0.34, -0.02), (0, -25, 0)),
        ("adp_subskid_kobra6",        (-0.20,  0.38), (0, -16, 0)),
        ("adp_battbay_golyat8",       ( 0.24,  0.34), (0, -20, 0)),
    ]
    for stem, (gx, gz), rot in showcase:
        col = _append_collection(adp_blend, f"ADP_{stem}")
        col.hide_render = False
        col.hide_viewport = False
        root = _root_empty_of(col, stem)
        _place(root, (0.0, 0.0, 0.0), rot)
        bpy.context.view_layer.update()
        pts = [o.matrix_world @ Vector(c) for o in col.all_objects if o.type == 'MESH' for c in o.bound_box]
        if pts:
            cx = 0.5 * (min(p.x for p in pts) + max(p.x for p in pts))
            cy = 0.5 * (min(p.y for p in pts) + max(p.y for p in pts))
            min_z = min(p.z for p in pts)
            tgt = rc.g2b((gx, 0.0, gz))
            root.location = Vector((tgt.x - cx, tgt.y - cy, -min_z))
    bpy.context.view_layer.update()
    studio = rc.build_studio(0.0, scale=1.65)
    floor = bpy.data.objects.get("StudioFloor")
    if floor:
        rc.set_mat(floor, rc.make_pbr("Mount_StudioFloor", (0.040, 0.050, 0.064), roughness=0.30, coat=0.18, coat_rough=0.18, bevel_r=0.0, ao_strength=0.0))
    rc.configure_cycles(scene, samples=samples)
    scene.view_settings.exposure = -0.05
    rc.render_views(scene, studio, render_dir, [
        ("mount_adapters_catalog.png", (0.74, 0.78, -1.28), (0.03, 0.03, 0.02), 44.0, 1440, 900),
    ])


def _match_plate(name, plate_filter):
    if not plate_filter:
        return True
    return any(tok.strip() in name for tok in plate_filter.split(",") if tok.strip())


def _setup_studio_and_render(scene, y_floor, scale, render_dir, views, samples, plate_filter):
    filtered = [v for v in views if _match_plate(v[0], plate_filter)]
    if not filtered:
        return
    studio = rc.build_studio(y_floor, scale=scale)
    floor = bpy.data.objects.get("StudioFloor")
    if floor:
        rc.set_mat(floor, rc.make_pbr("Mount_StudioFloor", (0.036, 0.046, 0.060), roughness=0.30, coat=0.18, coat_rough=0.18, bevel_r=0.0, ao_strength=0.0))
    rc.configure_cycles(scene, samples=samples)
    scene.view_settings.exposure = -0.04
    rc.render_views(scene, studio, render_dir, filtered)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--samples", type=int, default=40)
    ap.add_argument("--plate", type=str, default="")
    ap.add_argument("--skip-adapters", action="store_true")
    args = ap.parse_args(argv)

    out_dir = os.path.join(SCRIPT_DIR, "out")
    render_dir = os.path.join(out_dir, "renders_mounts")
    os.makedirs(render_dir, exist_ok=True)

    if not args.skip_adapters:
        rm.export_all_adapters(out_dir)

    if _match_plate("mount_adapters_catalog.png", args.plate):
        _render_adapters_catalog(out_dir, render_dir, args.samples)

    # 1) KOBRA-6 Full Loadout (Newton Gripper + Sub-Skid + AuxBattery + all sensors + 4 LEDs + 4 Ballast)
    k6_views = [
        ("mount_kobra6_front.png",     ( 0.72, 0.24, -1.04), (0.0, -0.05, -0.03), 46.0, 1440, 900),
        ("mount_kobra6_rear_low.png",  (-0.76, 0.14,  0.96), (0.0, -0.06,  0.04), 46.0, 1440, 900),
        ("mount_kobra6_macro_bow.png", ( 0.36, 0.06, -0.62), (0.0, -0.05, -0.19), 54.0, 1440, 900),
    ]
    if any(_match_plate(v[0], args.plate) for v in k6_views):
        sc, yf, _ = _assemble_rov(out_dir, "kobra6_mitras_std", "KOBRA6_Mitras", "KOBRA6_Root", {
            "Slot_FrontTool": "acc_newton_gripper",
            "Slot_Ping360": "acc_ping360_sonar",
            "Slot_DVL": "acc_dvl_a50",
            "Slot_Ping1D": "acc_ping1d_altimeter",
            "Slot_ScalingLasers": "acc_scaling_lasers",
            "Slot_AuxCam_Rear": "acc_aux_fixed_camera",
            "Slot_AuxCam_Down": "acc_aux_fixed_camera",
            "Slot_AuxCam_Fwd": "acc_aux_fixed_camera",
            "Slot_AuxLED_L": "acc_lumen_led",
            "Slot_AuxLED_R": "acc_lumen_led",
            "Slot_AuxBattery": "acc_aux_battery_tube",
            "Slot_Ballast_FL": "acc_ballast_weight",
            "Slot_Ballast_FR": "acc_ballast_weight",
            "Slot_Ballast_AL": "acc_ballast_weight",
            "Slot_Ballast_AR": "acc_ballast_weight",
        })
        _setup_studio_and_render(sc, yf, 1.35, render_dir, k6_views, args.samples, args.plate)

    # 2) ANAKONDA-8 Full Loadout w/ Heavy 5-DoF Arm + Gusseted CNC L-Bracket + Sub-Skid!
    a8_views = [
        ("mount_anakonda8_heavyarm.png", (0.86, 0.28, -1.24), (0.0, -0.04, -0.08), 46.0, 1440, 900),
        ("mount_macro_lbracket.png",     (0.46, 0.10, -0.52), (0.0, -0.05, -0.23), 54.0, 1440, 900),
    ]
    if any(_match_plate(v[0], args.plate) for v in a8_views):
        sc, yf, _ = _assemble_rov(out_dir, "anakonda8_mitras", "ANAKONDA8_Mitras", "ANAKONDA8_Root", {
            "Slot_HeavyArm": "acc_heavy_arm_5dof",
            "Slot_Ping360": "acc_ping360_sonar",
            "Slot_DVL": "acc_dvl_a50",
            "Slot_Ping1D": "acc_ping1d_altimeter",
            "Slot_ScalingLasers": "acc_scaling_lasers",
            "Slot_AuxCam_Rear": "acc_aux_fixed_camera",
            "Slot_AuxLED_L": "acc_lumen_led",
            "Slot_AuxLED_R": "acc_lumen_led",
            "Slot_AuxBattery": "acc_aux_battery_tube",
            "Slot_Ballast_FL": "acc_ballast_weight",
            "Slot_Ballast_FR": "acc_ballast_weight",
            "Slot_Ballast_AL": "acc_ballast_weight",
            "Slot_Ballast_AR": "acc_ballast_weight",
        })
        _setup_studio_and_render(sc, yf, 1.45, render_dir, a8_views, args.samples, args.plate)

    # 3) GOLYAT-8 Full Loadout w/ Heavy 5-DoF Arm + Elevated Ping360 Riser + Inline Starboard Battery Bay!
    g8_views = [
        ("mount_golyat8_full.png",            (1.24, 0.44, -1.66), (0.0, 0.00, -0.10), 46.0, 1440, 900),
        ("mount_golyat8_macro_riser_batt.png",(1.18, 0.22,  0.42), (0.06, 0.04, -0.02), 50.0, 1440, 900),
    ]
    if any(_match_plate(v[0], args.plate) for v in g8_views):
        sc, yf, _ = _assemble_rov(out_dir, "golyat8_utras", "GOLYAT8_UTRAS", "GOLYAT8_Root", {
            "Slot_HeavyArm": "acc_heavy_arm_5dof",
            "Slot_Ping360": "acc_ping360_sonar",
            "Slot_DVL": "acc_dvl_a50",
            "Slot_Ping1D": "acc_ping1d_altimeter",
            "Slot_ScalingLasers": "acc_scaling_lasers",
            "Slot_AuxCam_Rear": "acc_aux_fixed_camera",
            "Slot_AuxCam_Down": "acc_aux_fixed_camera",
            "Slot_AuxCam_Fwd": "acc_aux_fixed_camera",
            "Slot_AuxLED_L": "acc_lumen_led",
            "Slot_AuxLED_R": "acc_lumen_led",
            "Slot_AuxBattery": "acc_aux_battery_tube",
            "Slot_Ballast_FL": "acc_ballast_weight",
            "Slot_Ballast_FR": "acc_ballast_weight",
            "Slot_Ballast_AL": "acc_ballast_weight",
            "Slot_Ballast_AR": "acc_ballast_weight",
        })
        _setup_studio_and_render(sc, yf, 1.80, render_dir, g8_views, args.samples, args.plate)

    # 4) ENGIN-X Full Loadout w/ RopeCutter on Chin Boom + Ping360 + Lasers + Ping1D + DVL + AuxCams!
    ex_views = [
        ("mount_enginx_full.png", (-0.98, 0.28, -1.24), (0.0, 0.00, -0.04), 46.0, 1440, 900),
        ("mount_enginx_rear.png", ( 0.96, 0.22,  1.16), (0.0, 0.00,  0.04), 46.0, 1440, 900),
    ]
    if any(_match_plate(v[0], args.plate) for v in ex_views):
        sc, yf, _ = _assemble_rov(out_dir, "enginx_mitras", "ENGINX_Mitras", "ENGINX_Root", {
            "Slot_FrontTool": "acc_rope_cutter",
            "Slot_Ping360": "acc_ping360_sonar",
            "Slot_DVL": "acc_dvl_a50",
            "Slot_Ping1D": "acc_ping1d_altimeter",
            "Slot_ScalingLasers": "acc_scaling_lasers",
            "Slot_AuxCam_Rear": "acc_aux_fixed_camera",
            "Slot_AuxCam_Down": "acc_aux_fixed_camera",
            "Slot_Ballast_L": "acc_ballast_weight",
            "Slot_Ballast_R": "acc_ballast_weight",
        })
        _setup_studio_and_render(sc, yf, 1.50, render_dir, ex_views, args.samples, args.plate)

    # 5) MANTIS-4 Full Loadout w/ ScalingLasers + Rear-Port Ping1D + Rear AuxCam + 2x Ballast!
    m4_views = [
        ("mount_mantis4_full.png", (-0.50, 0.20, -0.58), (0.0, 0.00, 0.00), 48.0, 1440, 900),
        ("mount_mantis4_rear.png", (-0.50, 0.16,  0.58), (0.0, -0.01, 0.02), 48.0, 1440, 900),
    ]
    if any(_match_plate(v[0], args.plate) for v in m4_views):
        sc, yf, _ = _assemble_rov(out_dir, "mantis4_m100", "MANTIS4_M100", "MANTIS4_Root", {
            "Slot_ScalingLasers": "acc_scaling_lasers",
            "Slot_Ping1D": "acc_ping1d_altimeter",
            "Slot_AuxCam_Rear": "acc_aux_fixed_camera",
            "Slot_Ballast_L": "acc_ballast_weight",
            "Slot_Ballast_R": "acc_ballast_weight",
        })
        _setup_studio_and_render(sc, yf, 0.90, render_dir, m4_views, args.samples, args.plate)

    print("[ALL DONE] Loadout verification renders complete.")


if __name__ == "__main__":
    main()
