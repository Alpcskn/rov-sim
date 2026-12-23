#!/usr/bin/env python3
"""
ROVLab — Unified ROV Hardpoint Registry, Permanent Chassis Mounts & Detachable CNC Adapters.

Single source of truth for:
  1. MOUNT_SPECS: exact Godot-space (Y-up, -Z forward, +X starboard, meters) Slot_* anchor
     transforms on all 5 ROVs, compatibility lists, fastener specs, and adapter .glb names.
  2. add_rov_hardpoints(rov_id, mats, rov_col, root): adds permanent machined CNC mounting
     plates, bolt-circle pads, risers, ballast rails, toggleable blanking caps, and Slot_*
     Empty anchor nodes directly into each ROV's .blend / .glb.
  3. export_all_adapters(out_dir): builds and exports every detachable CNC adapter bracket /
     drop-skid / contoured saddle into tools/blender/out/adapters/adp_*.glb (origin-centered
     at its exact matching Slot_* or vehicle reference) plus rov_adapters_pack.blend and
     tools/blender/out/rov_mount_manifest.json for Godot integration.

Standardized Mechanical Interfaces:
  - Compact front tools (NewtonGripper, RopeCutter, CleaningBrush, ThermalProbe,
    LiftBagDispenser): universal bottom RailClamp foot pad at y_local = -0.034 m,
    4x M4 bolt pattern at x = ±0.013 m, z = -0.024 / -0.068 m (midpoint z = -0.046 m).
    Rear Ø42 mm 4-bolt quick-change collar at z = 0 mates to HeavyArm5DoF/ToolQuickMount.
  - HeavyArm5DoF: rear 76x76 mm vertical 4-bolt flange at z = 0, y in [-0.038, +0.038].
    Bolts to PayloadTray_Fwd via adp_heavy_arm_lbracket (foot bottom y = -0.046, bolts at
    x = ±0.013 / ±0.028, z = +0.003 / +0.047 — exact match to PayloadTray_Fwd!).
  - Ping360Sonar: Ø66 mm flange (r = 0.033), bottom y = 0, 4x M3 bolts on r = 0.0275 m.
  - Ping1DAltimeter: Ø50 mm flange (r = 0.025), top y = 0, hangs down to y = -0.047 m,
    4x M3 bolts on r = 0.020 m.
  - DVLPod (DVL-A50): 56x48 mm top plate, top y = 0, hangs down to y = -0.028 m,
    4x M3 bolts at (±0.021, ±0.017). Penetrator exits +Z_local (rotated 180 deg Y on stern
    so cable points forward into hull!).
  - ScalingLasers: 100 mm spacing (x = ±0.050), flat 32x18 mm top boss at y = +0.019 m,
    2x M3 bolts at x = ±0.010 m.
  - AuxFixedCameraPod: U-yoke top at y = +0.0265 m, 2x M3 bolts at x = ±0.014 m.
  - LumenLightPod: built-in Ø17 mm split BarClamp_16 centered at (0, +0.037, -0.002) along X;
    GOLYAT-8 (Ø23 mm bow bar) hides BarClamp_16 and attaches adp_lumen_bar23.
  - AuxBatteryTube: top CNC mounting saddles at y = 0, z = ±0.068 m, 4x M4 bolts at
    (±0.021, ±0.068). Tube centerline y = -0.046, outer r = 0.045 (bottom y = -0.091).
  - BallastWeight: 28x18x52 mm brick centered at y = 0 (bottom y = -0.009), 2x M4 bolts at
    z = ±0.014 m.
"""

import json
import math
import os
import sys
import bpy

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import rov_common as rc


FRONT_TOOLS = [
    "acc_newton_gripper",
    "acc_rope_cutter",
    "acc_cleaning_brush",
    "acc_thermal_probe",
    "acc_lift_bag_dispenser",
]


def _enginx_hull_r(z):
    r_max = 0.106
    if z < -0.258:
        t = max(0.0, min(1.0, (z - (-0.358)) / 0.100))
        return 0.072 + (r_max - 0.072) * (math.sin(t * math.pi * 0.5) ** 0.78)
    elif z <= 0.255:
        return r_max
    else:
        t = max(0.0, min(1.0, (z - 0.255) / 0.175))
        return r_max - (r_max - 0.036) * (t ** 1.55)


# ---------------------------------------------------------------------------
# 1) Master Slot & Compatibility Registry (all 5 ROVs)
# ---------------------------------------------------------------------------
MOUNT_SPECS = {
    "kobra6_mitras_std": {
        "label": "KOBRA-6 (6x Mitras)",
        "skid_y_bot": -0.136,
        "subskid_y_bot": -0.234,
        "slots": {
            "Slot_FrontTool": {
                "pos": [0.0, -0.070, -0.154],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "chassis_permanent",
                "host_part": "PayloadTray_Fwd",
                "adapter_glb": None,
                "fasteners": "4x M4 SHCS (26x44 mm, z=-0.178/-0.222)",
                "compatible": FRONT_TOOLS,
                "notes": "Tum 5 on arac kendi alt RailClamp ayagiyla dogrudan PayloadTray_Fwd uzerine oturur.",
            },
            "Slot_HeavyArm": {
                "pos": [0.0, -0.058, -0.225],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "PayloadTray_Fwd",
                "adapter_glb": "adp_heavy_arm_lbracket.glb",
                "adapter_pos": [0.0, -0.058, -0.225],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "4x M5 flans + 4x M4 PayloadTray_Fwd",
                "compatible": ["acc_heavy_arm_5dof"],
                "notes": "Ayni PayloadTray_Fwd deliklerine 90 deg bayrakli CNC L-braketle baglanir; kubbeden 32 mm onde.",
            },
            "Slot_Ping360": {
                "pos": [0.0, 0.101, -0.118],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "chassis_permanent",
                "host_part": "Ping360_MountPad",
                "blank_cap": "Ping360_BlankCap",
                "adapter_glb": None,
                "fasteners": "4x M3 SHCS (r=27.5 mm dairesel)",
                "compatible": ["acc_ping360_sonar"],
                "notes": "Ø68 mm CNC ped; SonarHead y=0.153 m (kopuk tepe 0.139 m uzerinde 360 deg acik tarama).",
            },
            "Slot_DVL": {
                "pos": [0.0, -0.101, 0.232],
                "rot_deg": [0.0, 180.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "Crossbar_RearBot",
                "adapter_glb": "adp_dvl_bar16_kobra6.glb",
                "adapter_pos": [0.0, -0.120, 0.190],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "2x Ø16 mm ayrık kelepce + 4x M3 DVL",
                "compatible": ["acc_dvl_a50"],
                "notes": "Arka alt travers uzerinden sarkan CNC kopru; alt yuz y=-0.129 m (kizak altindan 7 mm yukarida). 180 deg Y donuk, kablo one bakar.",
            },
            "Slot_Ping1D": {
                "pos": [-0.102, -0.083, -0.156],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "Crossbar_FwdBot",
                "adapter_glb": "adp_ping1d_bar16_fwd.glb",
                "adapter_pos": [-0.102, -0.120, -0.190],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "1x Ø16 mm ayrık kelepce + 4x M3",
                "compatible": ["acc_ping1d_altimeter"],
                "notes": "On alt traversin ic-sol tarafinda L-braket; taban y=-0.130 m (kizaktan 6 mm yukarida, govde zirhi icinde).",
            },
            "Slot_ScalingLasers": {
                "pos": [0.0, 0.056, -0.234],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "BowGuard_UpperBar",
                "adapter_glb": "adp_laser_bar15.glb",
                "adapter_pos": [0.0, 0.085, -0.234],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "1x Ø14.4 mm bar kelepcesi + 2x M3",
                "compatible": ["acc_scaling_lasers"],
                "notes": "Iki Lumen LED arasinda (x=±0.050 m) kubbe onunde 41 mm acikta.",
            },
            "Slot_AuxCam_Rear": {
                "pos": [0.0, 0.124, 0.194],
                "rot_deg": [0.0, 180.0, 180.0],
                "mount_kind": "adapter_kit",
                "host_part": "DorsalSpine",
                "adapter_glb": "adp_auxcam_rear_kobra6.glb",
                "adapter_pos": [0.0, 0.0915, 0.194],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "2x M4 DorsalSpine + 2x M3 kamera U-catal",
                "compatible": ["acc_aux_fixed_camera"],
                "notes": "TetherGantry uzerinde dikey CNC ayak (ters U-catal, 180 deg arkaya/tether'a bakar).",
            },
            "Slot_AuxCam_Down": {
                "pos": [0.102, -0.096, 0.156],
                "rot_deg": [-90.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "Crossbar_RearBot",
                "adapter_glb": "adp_auxcam_bar16_aft.glb",
                "adapter_pos": [0.102, -0.120, 0.190],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "1x Ø16 mm kelepce + 2x M3",
                "compatible": ["acc_aux_fixed_camera"],
                "notes": "Arka alt traversin ic-sag tarafinda; dogrudan asagi (-90 deg) zemin taramasi.",
            },
            "Slot_AuxCam_Fwd": {
                "pos": [0.102, -0.090, -0.168],
                "rot_deg": [0.0, 18.0, 180.0],
                "mount_kind": "adapter_kit",
                "host_part": "Crossbar_FwdBot",
                "adapter_glb": "adp_auxcam_bar16_fwd.glb",
                "adapter_pos": [0.102, -0.120, -0.190],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "1x Ø16 mm kelepce + 2x M3",
                "compatible": ["acc_aux_fixed_camera"],
                "notes": "On-sag kiskac yakin cekim kamerasi (GrabAnchor'a 18 deg ice donuk).",
            },
            "Slot_AuxLED_L": {
                "pos": [-0.140, 0.037, -0.222],
                "rot_deg": [0.0, 14.0, 0.0],
                "mount_kind": "accessory_integrated",
                "host_part": "BowGuard_UpperBar",
                "adapter_glb": None,
                "fasteners": "LumenLightPod dahili BarClamp_16 (Ø17 mm)",
                "compatible": ["acc_lumen_led"],
                "notes": "Fenerin kendi ust kelepcesiyle dogrudan on koruma barinin dis omzuna takilir.",
            },
            "Slot_AuxLED_R": {
                "pos": [0.140, 0.037, -0.222],
                "rot_deg": [0.0, -14.0, 0.0],
                "mount_kind": "accessory_integrated",
                "host_part": "BowGuard_UpperBar",
                "adapter_glb": None,
                "fasteners": "LumenLightPod dahili BarClamp_16 (Ø17 mm)",
                "compatible": ["acc_lumen_led"],
                "notes": "Fenerin kendi ust kelepcesiyle dogrudan on koruma barinin dis omzuna takilir.",
            },
            "Slot_AuxBattery": {
                "pos": [0.0, -0.13025, 0.008],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "BellyPlate + SkidRunner_L/R",
                "adapter_glb": "adp_subskid_kobra6.glb",
                "adapter_pos": [0.0, 0.0, 0.0],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "4x M4 BellyPlate + 6x M4 sok-tak Payload Sub-Skid",
                "compatible": ["acc_aux_battery_tube"],
                "notes": "Sifir yalpalamali merkez montaj (x=0). Sok-tak 98 mm alt kizak (y=-0.234 m) bataryayi zeminden 12.7 mm korur.",
            },
            "Slot_Ballast_FL": {"pos": [-0.144, -0.118, -0.128], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "BallastRail_Port", "adapter_glb": None, "fasteners": "2x M4 (z=±14 mm)", "compatible": ["acc_ballast_weight"]},
            "Slot_Ballast_FR": {"pos": [ 0.144, -0.118, -0.128], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "BallastRail_Stbd", "adapter_glb": None, "fasteners": "2x M4 (z=±14 mm)", "compatible": ["acc_ballast_weight"]},
            "Slot_Ballast_AL": {"pos": [-0.144, -0.118,  0.128], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "BallastRail_Port", "adapter_glb": None, "fasteners": "2x M4 (z=±14 mm)", "compatible": ["acc_ballast_weight"]},
            "Slot_Ballast_AR": {"pos": [ 0.144, -0.118,  0.128], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "BallastRail_Stbd", "adapter_glb": None, "fasteners": "2x M4 (z=±14 mm)", "compatible": ["acc_ballast_weight"]},
        },
    },

    "anakonda8_mitras": {
        "label": "ANAKONDA-8 (8x Mitras)",
        "skid_y_bot": -0.138,
        "subskid_y_bot": -0.236,
        "slots": {
            "Slot_FrontTool": {
                "pos": [0.0, -0.0705, -0.168],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "chassis_permanent",
                "host_part": "PayloadTray_Fwd",
                "adapter_glb": None,
                "fasteners": "4x M4 SHCS (26x44 mm, z=-0.192/-0.236)",
                "compatible": FRONT_TOOLS,
            },
            "Slot_HeavyArm": {
                "pos": [0.0, -0.0585, -0.239],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "PayloadTray_Fwd",
                "adapter_glb": "adp_heavy_arm_lbracket.glb",
                "adapter_pos": [0.0, -0.0585, -0.239],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "4x M5 flans + 4x M4 PayloadTray_Fwd",
                "compatible": ["acc_heavy_arm_5dof"],
            },
            "Slot_Ping360": {
                "pos": [0.0, 0.101, -0.132],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "chassis_permanent",
                "host_part": "Ping360_MountPad",
                "blank_cap": "Ping360_BlankCap",
                "adapter_glb": None,
                "fasteners": "4x M3 SHCS (r=27.5 mm)",
                "compatible": ["acc_ping360_sonar"],
                "notes": "Ø68 mm CNC ped; SonarHead y=0.153 m (kopuk tepe 0.139 m uzerinde acik).",
            },
            "Slot_DVL": {
                "pos": [0.0, -0.102, 0.248],
                "rot_deg": [0.0, 180.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "Crossbar_RearBot",
                "adapter_glb": "adp_dvl_bar17_anakonda8.glb",
                "adapter_pos": [0.0, -0.121, 0.206],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "2x Ø17 mm kelepce + 4x M3 DVL",
                "compatible": ["acc_dvl_a50"],
            },
            "Slot_Ping1D": {
                "pos": [-0.118, -0.084, -0.172],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "Crossbar_FwdBot",
                "adapter_glb": "adp_ping1d_bar17_fwd.glb",
                "adapter_pos": [-0.118, -0.121, -0.206],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "1x Ø17 mm kelepce + 4x M3",
                "compatible": ["acc_ping1d_altimeter"],
            },
            "Slot_ScalingLasers": {
                "pos": [0.0, 0.056, -0.248],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "BowGuard_UpperBar",
                "adapter_glb": "adp_laser_bar16.glb",
                "adapter_pos": [0.0, 0.086, -0.248],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "1x Ø16 mm kelepce + 2x M3",
                "compatible": ["acc_scaling_lasers"],
            },
            "Slot_AuxCam_Rear": {
                "pos": [0.0, 0.1245, 0.202],
                "rot_deg": [0.0, 180.0, 180.0],
                "mount_kind": "adapter_kit",
                "host_part": "DorsalSpine",
                "adapter_glb": "adp_auxcam_rear_anakonda8.glb",
                "adapter_pos": [0.0, 0.092, 0.202],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "2x M4 DorsalSpine + 2x M3",
                "compatible": ["acc_aux_fixed_camera"],
            },
            "Slot_AuxCam_Down": {
                "pos": [0.118, -0.096, 0.172],
                "rot_deg": [-90.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "Crossbar_RearBot",
                "adapter_glb": "adp_auxcam_bar17_aft.glb",
                "adapter_pos": [0.118, -0.121, 0.206],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "1x Ø17 mm kelepce + 2x M3",
                "compatible": ["acc_aux_fixed_camera"],
            },
            "Slot_AuxCam_Fwd": {
                "pos": [0.118, -0.090, -0.184],
                "rot_deg": [0.0, 18.0, 180.0],
                "mount_kind": "adapter_kit",
                "host_part": "Crossbar_FwdBot",
                "adapter_glb": "adp_auxcam_bar17_fwd.glb",
                "adapter_pos": [0.118, -0.121, -0.206],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "1x Ø17 mm kelepce + 2x M3",
                "compatible": ["acc_aux_fixed_camera"],
            },
            "Slot_AuxLED_L": {
                "pos": [-0.164, 0.0375, -0.2365],
                "rot_deg": [0.0, 14.0, 0.0],
                "mount_kind": "accessory_integrated",
                "host_part": "BowGuard_UpperBar",
                "adapter_glb": None,
                "fasteners": "LumenLightPod dahili BarClamp_16",
                "compatible": ["acc_lumen_led"],
            },
            "Slot_AuxLED_R": {
                "pos": [0.164, 0.0375, -0.2365],
                "rot_deg": [0.0, -14.0, 0.0],
                "mount_kind": "accessory_integrated",
                "host_part": "BowGuard_UpperBar",
                "adapter_glb": None,
                "fasteners": "LumenLightPod dahili BarClamp_16",
                "compatible": ["acc_lumen_led"],
            },
            "Slot_AuxBattery": {
                "pos": [0.0, -0.132, 0.008],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "BellyPlate + SkidRunner_L/R",
                "adapter_glb": "adp_subskid_anakonda8.glb",
                "adapter_pos": [0.0, 0.0, 0.0],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "4x M4 BellyPlate + 6x M4 sok-tak Payload Sub-Skid",
                "compatible": ["acc_aux_battery_tube"],
            },
            "Slot_Ballast_FL": {"pos": [-0.172, -0.119, -0.156], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "BallastRail_Port", "adapter_glb": None, "fasteners": "2x M4", "compatible": ["acc_ballast_weight"]},
            "Slot_Ballast_FR": {"pos": [ 0.172, -0.119, -0.156], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "BallastRail_Stbd", "adapter_glb": None, "fasteners": "2x M4", "compatible": ["acc_ballast_weight"]},
            "Slot_Ballast_AL": {"pos": [-0.172, -0.119,  0.156], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "BallastRail_Port", "adapter_glb": None, "fasteners": "2x M4", "compatible": ["acc_ballast_weight"]},
            "Slot_Ballast_AR": {"pos": [ 0.172, -0.119,  0.156], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "BallastRail_Stbd", "adapter_glb": None, "fasteners": "2x M4", "compatible": ["acc_ballast_weight"]},
        },
    },

    "golyat8_utras": {
        "label": "GOLYAT-8 (8x UTRAS)",
        "skid_y_bot": -0.178,
        "subskid_y_bot": -0.178,
        "slots": {
            "Slot_FrontTool": {
                "pos": [0.0, -0.099, -0.288],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "chassis_permanent",
                "host_part": "PayloadTray_Fwd",
                "adapter_glb": None,
                "fasteners": "4x M4 SHCS (26x44 mm, z=-0.312/-0.356)",
                "compatible": FRONT_TOOLS,
            },
            "Slot_HeavyArm": {
                "pos": [0.0, -0.087, -0.359],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "PayloadTray_Fwd",
                "adapter_glb": "adp_heavy_arm_lbracket.glb",
                "adapter_pos": [0.0, -0.087, -0.359],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "4x M5 flans + 4x M4 PayloadTray_Fwd",
                "compatible": ["acc_heavy_arm_5dof"],
            },
            "Slot_Ping360": {
                "pos": [0.0, 0.157, -0.205],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "chassis_permanent",
                "host_part": "Ping360_RiserPedestal",
                "blank_cap": "Ping360_BlankCap",
                "adapter_glb": None,
                "fasteners": "4x M3 SHCS (r=27.5 mm)",
                "compatible": ["acc_ping360_sonar"],
                "notes": "28 mm yukseltici CNC kule; SonarHead y=0.209 m (kirmizi ponton tepe 0.188 m uzerinde 360 deg acik!).",
            },
            "Slot_DVL": {
                "pos": [0.0, -0.140, 0.372],
                "rot_deg": [0.0, 180.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "Crossbar_RearBot",
                "adapter_glb": "adp_dvl_bar24_golyat8.glb",
                "adapter_pos": [0.0, -0.155, 0.326],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "2x Ø24 mm kelepce + 4x M3 DVL",
                "compatible": ["acc_dvl_a50"],
            },
            "Slot_Ping1D": {
                "pos": [-0.155, -0.118, -0.286],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "Crossbar_FwdBot",
                "adapter_glb": "adp_ping1d_bar24_fwd.glb",
                "adapter_pos": [-0.155, -0.155, -0.326],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "1x Ø24 mm kelepce + 4x M3",
                "compatible": ["acc_ping1d_altimeter"],
            },
            "Slot_ScalingLasers": {
                "pos": [0.0, 0.080, -0.390],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "BowGuard_UpperBar",
                "adapter_glb": "adp_laser_bar23.glb",
                "adapter_pos": [0.0, 0.114, -0.390],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "1x Ø23 mm kelepce + 2x M3",
                "compatible": ["acc_scaling_lasers"],
            },
            "Slot_AuxCam_Rear": {
                "pos": [0.0, 0.1595, 0.326],
                "rot_deg": [0.0, 180.0, 180.0],
                "mount_kind": "adapter_kit",
                "host_part": "CenterBridge",
                "adapter_glb": "adp_auxcam_rear_golyat8.glb",
                "adapter_pos": [0.0, 0.123, 0.326],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "2x M4 CenterBridge + 2x M3",
                "compatible": ["acc_aux_fixed_camera"],
            },
            "Slot_AuxCam_Down": {
                "pos": [0.155, -0.130, 0.288],
                "rot_deg": [-90.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "Crossbar_RearBot",
                "adapter_glb": "adp_auxcam_bar24_aft.glb",
                "adapter_pos": [0.155, -0.155, 0.326],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "1x Ø24 mm kelepce + 2x M3",
                "compatible": ["acc_aux_fixed_camera"],
            },
            "Slot_AuxCam_Fwd": {
                "pos": [0.155, -0.120, -0.298],
                "rot_deg": [0.0, 18.0, 180.0],
                "mount_kind": "adapter_kit",
                "host_part": "Crossbar_FwdBot",
                "adapter_glb": "adp_auxcam_bar24_fwd.glb",
                "adapter_pos": [0.155, -0.155, -0.326],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "1x Ø24 mm kelepce + 2x M3",
                "compatible": ["acc_aux_fixed_camera"],
            },
            "Slot_AuxLED_L": {
                "pos": [-0.240, 0.065, -0.375],
                "rot_deg": [0.0, 14.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "BowGuard_UpperBar",
                "adapter_glb": "adp_lumen_bar23.glb",
                "adapter_pos": [-0.240, 0.102, -0.377],
                "adapter_rot_deg": [0.0, 14.0, 0.0],
                "hide_child": "BarClamp_16",
                "fasteners": "Ø23 mm ayrık kelepce + M4",
                "compatible": ["acc_lumen_led"],
            },
            "Slot_AuxLED_R": {
                "pos": [0.240, 0.065, -0.375],
                "rot_deg": [0.0, -14.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "BowGuard_UpperBar",
                "adapter_glb": "adp_lumen_bar23.glb",
                "adapter_pos": [0.240, 0.102, -0.377],
                "adapter_rot_deg": [0.0, -14.0, 0.0],
                "hide_child": "BarClamp_16",
                "fasteners": "Ø23 mm ayrık kelepce + M4",
                "compatible": ["acc_lumen_led"],
            },
            "Slot_AuxBattery": {
                "pos": [0.194, -0.022, 0.008],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "SidePlate_Stbd + Bulkhead_Center",
                "adapter_glb": "adp_battbay_golyat8.glb",
                "adapter_pos": [0.0, 0.0, 0.0],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "4x M4 SidePlate_Stbd + 4x M4 batarya kizagi",
                "compatible": ["acc_aux_battery_tube"],
                "notes": "Alt kizak gerekmeden dogrudan sag ic bolmeye girer (y_center=-0.068 m, taban -0.113 m > -0.178 m).",
            },
            "Slot_Ballast_FL": {"pos": [-0.264, -0.156, -0.120], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "BallastRail_Port", "adapter_glb": None, "fasteners": "2x M4", "compatible": ["acc_ballast_weight"]},
            "Slot_Ballast_FR": {"pos": [ 0.264, -0.156, -0.120], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "BallastRail_Stbd", "adapter_glb": None, "fasteners": "2x M4", "compatible": ["acc_ballast_weight"]},
            "Slot_Ballast_AL": {"pos": [-0.264, -0.156,  0.120], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "BallastRail_Port", "adapter_glb": None, "fasteners": "2x M4", "compatible": ["acc_ballast_weight"]},
            "Slot_Ballast_AR": {"pos": [ 0.264, -0.156,  0.120], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "BallastRail_Stbd", "adapter_glb": None, "fasteners": "2x M4", "compatible": ["acc_ballast_weight"]},
        },
    },

    "enginx_mitras": {
        "label": "ENGIN-X (6x Mitras Torpido)",
        "skid_y_bot": -0.130,
        "subskid_y_bot": -0.130,
        "slots": {
            "Slot_FrontTool": {
                "pos": [0.0, -0.091, -0.372],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "VentralSkid_L/R + ClampRing_0",
                "adapter_glb": "adp_enginx_chin_tool.glb",
                "adapter_pos": [0.0, 0.0, 0.0],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "4x M4 kizak + 4x M4 on arac RailClamp",
                "compatible": FRONT_TOOLS,
                "notes": "Burun altina uzanan aerodinamik cift kol CNC cene bomu (kubbe altindan acikta, y_taban=-0.125 m).",
            },
            "Slot_Ping360": {
                "pos": [0.0, 0.118, -0.258],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "ClampRing_0",
                "adapter_glb": "adp_enginx_ping360_saddle.glb",
                "adapter_pos": [0.0, 0.112, -0.258],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "2x M4 ClampRing_0 + 4x M3 Ping360",
                "compatible": ["acc_ping360_sonar"],
                "notes": "On aluminyum sikma halkasi uzerinde kavisli CNC eyer; SonarHead y=0.170 m (tutamak 0.132 m uzerinde).",
            },
            "Slot_DVL": {
                "pos": [0.0, -0.098, 0.296],
                "rot_deg": [0.0, 180.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "VentralSkid_L/R + ClampRing_3",
                "adapter_glb": "adp_enginx_dvl_bridge.glb",
                "adapter_pos": [0.0, 0.0, 0.0],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "4x M4 kizak + 4x M3 DVL",
                "compatible": ["acc_dvl_a50"],
                "notes": "Kic kuyruk daralmasi altinda cift kollu CNC kopru (taban y=-0.126 m > -0.130 m, X-kanatlardan acik).",
            },
            "Slot_Ping1D": {
                "pos": [-0.118, -0.078, 0.0],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "ClampRing_1/2",
                "adapter_glb": "adp_enginx_ping1d_cheek.glb",
                "adapter_pos": [0.0, 0.0, 0.0],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "4x M3 ClampRing_1/2 + 4x M3 Ping1D",
                "compatible": ["acc_ping1d_altimeter"],
                "notes": "Orta kuru govde iskele alt yanaginda CNC kol (taban y=-0.125 m > -0.130 m, tünellerden acik).",
            },
            "Slot_ScalingLasers": {
                "pos": [0.0, 0.098, -0.332],
                "rot_deg": [0.0, 0.0, 180.0],
                "mount_kind": "adapter_kit",
                "host_part": "Nose_Fairing",
                "adapter_glb": "adp_enginx_laser_saddle.glb",
                "adapter_pos": [0.0, 0.0, 0.0],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "2x M3 eyer + 2x M3 lazer koprusu",
                "compatible": ["acc_scaling_lasers"],
                "notes": "Burun konisi ustunde ters monteli kavisli CNC eyer; kamera kubbesini engellemez.",
            },
            "Slot_AuxCam_Rear": {
                "pos": [0.0, 0.145, 0.255],
                "rot_deg": [0.0, 180.0, 180.0],
                "mount_kind": "adapter_kit",
                "host_part": "ClampRing_3",
                "adapter_glb": "adp_enginx_auxcam_rear.glb",
                "adapter_pos": [0.0, 0.112, 0.255],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "2x M4 ClampRing_3 + 2x M3",
                "compatible": ["acc_aux_fixed_camera"],
            },
            "Slot_AuxCam_Down": {
                "pos": [0.118, -0.094, 0.0],
                "rot_deg": [-90.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "ClampRing_1/2",
                "adapter_glb": "adp_enginx_auxcam_cheek.glb",
                "adapter_pos": [0.0, 0.0, 0.0],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "4x M3 ClampRing_1/2 + 2x M3",
                "compatible": ["acc_aux_fixed_camera"],
                "notes": "Iskeledeki Ping1D'nin sancak simetrigi; dogrudan asagi bakar.",
            },
            "Slot_Ballast_L": {"pos": [-0.068, -0.112, -0.160], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "VentralSkid_L", "adapter_glb": None, "fasteners": "2x M4", "compatible": ["acc_ballast_weight"]},
            "Slot_Ballast_R": {"pos": [ 0.068, -0.112, -0.160], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "VentralSkid_R", "adapter_glb": None, "fasteners": "2x M4", "compatible": ["acc_ballast_weight"]},
        },
    },

    "mantis4_m100": {
        "label": "MANTIS-4 (4x M100 Mikro Kure)",
        "skid_y_bot": -0.106,
        "subskid_y_bot": -0.106,
        "slots": {
            "Slot_ScalingLasers": {
                "pos": [0.0, 0.079, -0.080],
                "rot_deg": [0.0, 0.0, 180.0],
                "mount_kind": "adapter_kit",
                "host_part": "Front_Bezel",
                "adapter_glb": "adp_mantis4_laser_saddle.glb",
                "adapter_pos": [0.0, 0.0, 0.0],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "2x M2.5 bezel + 2x M3 lazer",
                "compatible": ["acc_scaling_lasers"],
                "notes": "On kubbe cercevesi ustunde ters monteli kavisli CNC eyer; mikro LED'lerin ustunde.",
            },
            "Slot_Ping1D": {
                "pos": [-0.050, -0.022, 0.110],
                "rot_deg": [0.0, 0.0, 0.0],
                "mount_kind": "adapter_kit",
                "host_part": "ExoRing_Carbon",
                "adapter_glb": "adp_mantis4_ping1d_ring.glb",
                "adapter_pos": [0.0, 0.0, 0.0],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "2x M3 ExoRing + 4x M3 Ping1D",
                "compatible": ["acc_ping1d_altimeter"],
                "notes": "Arka-sol karbon koruma halkasi altina asili (taban y=-0.069 m, kizaktan 37 mm yukarida!).",
            },
            "Slot_AuxCam_Rear": {
                "pos": [0.0, 0.039, 0.121],
                "rot_deg": [0.0, 180.0, 180.0],
                "mount_kind": "adapter_kit",
                "host_part": "Teth_Clamp",
                "adapter_glb": "adp_mantis4_auxcam_rear.glb",
                "adapter_pos": [0.0, 0.008, 0.121],
                "adapter_rot_deg": [0.0, 0.0, 0.0],
                "fasteners": "2x M2.5 Teth_Clamp + 2x M3",
                "compatible": ["acc_aux_fixed_camera"],
                "notes": "Arka karbon halka uzerindeki Teth_Clamp'a dogrudan cıvatalanan kompakt CNC ayak.",
            },
            "Slot_Ballast_L": {"pos": [-0.052, -0.090, -0.006], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "MicroSkid_L", "adapter_glb": None, "fasteners": "2x M4", "compatible": ["acc_ballast_weight"]},
            "Slot_Ballast_R": {"pos": [ 0.052, -0.090, -0.006], "rot_deg": [0, 0, 0], "mount_kind": "chassis_permanent", "host_part": "MicroSkid_R", "adapter_glb": None, "fasteners": "2x M4", "compatible": ["acc_ballast_weight"]},
        },
    },
}


# ---------------------------------------------------------------------------
# 2) Reusable Low-Level Bracket Helpers
# ---------------------------------------------------------------------------
def _split_bar_clamp(prefix, r_bar, width, pos_g, mats, col, parent, axis_g=(1, 0, 0)):
    """Machined CNC split-collar clamp wrapping a horizontal crossbar along axis_g."""
    r_out = r_bar + 0.0048
    rc.create_lathe(f"{prefix}_Collar", [
        (r_bar - 0.0005, -width * 0.5), (r_out, -width * 0.5),
        (r_out, width * 0.5), (r_bar - 0.0005, width * 0.5),
    ], pos_g, axis_g, 28, mats["alu_dark"], col, parent=parent)
    # Clamp pinch flange & stainless bolt on top
    rc.create_box(f"{prefix}_Pinch", (width * 0.72, 0.007, 0.011),
                  (pos_g[0], pos_g[1] + r_out + 0.001, pos_g[2]), mats["alu_titanium"], col, bevel=0.0012, parent=parent)
    rc.add_bolt(f"Bolt_{prefix}_Pinch", (pos_g[0], pos_g[1] + r_out + 0.0045, pos_g[2]),
                (0, 1, 0), 0.0022, mats["steel"], col, parent=parent)


def _add_payload_tray_fwd(mats, grp, root, y_bar, z_bar, r_bar, y_belly_top, y_tray_top, z_fwd, z_aft, z_b0, z_b1, width=0.078, thick=0.008):
    """Permanent anodized CNC forward payload plate clamped to Crossbar_FwdBot + rear riser legs to BellyPlate."""
    yc = y_tray_top - thick * 0.5
    zc = 0.5 * (z_fwd + z_aft)
    poly = rc.round_poly_2d([(-width * 0.5, z_fwd), (width * 0.5, z_fwd), (width * 0.5, z_aft), (-width * 0.5, z_aft)], 0.006, 4)
    holes = [rc.stadium_2d(0.0, 0.5 * (z_b0 + z_b1), 0.022, 0.014, 90.0, 6)]
    rc.create_2d_plate("PayloadTray_Fwd", poly, holes, thick, 0.0014, 'XZ', yc, mats["alu_silver"], grp, parent=root)
    # Front twin saddle clamps wrapping Crossbar_FwdBot
    for sx in (-0.028, 0.028):
        _split_bar_clamp(f"PT_Clamp_{sx:+.3f}", r_bar, 0.012, (sx, y_bar, z_bar), mats, grp, root)
        # Rear vertical CNC support leg down onto BellyPlate
        leg_h = (y_tray_top - thick) - y_belly_top
        if leg_h > 0.002:
            z_leg = z_aft - 0.012
            rc.create_box(f"PT_Leg_{sx:+.3f}", (0.012, leg_h + 0.002, 0.014),
                          (sx, y_belly_top + leg_h * 0.5, z_leg), mats["alu_titanium"], grp, bevel=0.0015, parent=root)
            rc.add_bolt(f"Bolt_PTLeg_{sx:+.3f}", (sx, y_tray_top, z_leg), (0, 1, 0), 0.0024, mats["steel"], grp, parent=root)
    # Standardized threaded insert bosses / flush M4 hole markers (inner 26 mm for 5 tools, outer 56 mm for HeavyArm L-bracket)
    for bx in (-0.028, -0.013, 0.013, 0.028):
        for bz in (z_b0, z_b1):
            rc.create_cyl(f"PT_Insert_{bx:+.3f}_{bz:+.3f}", 0.0032, thick + 0.0008, (bx, yc, bz), (0, 1, 0), mats["alu_dark"], grp, 12, bevel=0.0004, parent=root)
            rc.add_bolt(f"Bolt_PT_{bx:+.3f}_{bz:+.3f}", (bx, y_tray_top + 0.0002, bz), (0, 1, 0), 0.0020, mats["steel"], grp, parent=root)


def _add_ping360_pad(mats, grp, root, y_deck_top, y_pad_top, z_pos):
    """Exact Ø68 mm Ping360 CNC mounting pad (optional riser column) with r=27.5 mm 4-bolt circle + toggleable blanking cap."""
    total_h = y_pad_top - y_deck_top
    if total_h > 0.014:
        # Elevated hollow-look riser pedestal with base flange & 4 decorative side bolts (GOLYAT-8!)
        ped_h = total_h - 0.008
        rc.create_cyl("Ping360_RiserBase", 0.038, 0.006, (0.0, y_deck_top + 0.003, z_pos), (0, 1, 0), mats["alu_dark"], grp, 36, bevel=0.0014, parent=root)
        rc.create_cyl("Ping360_RiserCol", 0.024, ped_h, (0.0, y_deck_top + 0.004 + ped_h * 0.5, z_pos), (0, 1, 0), mats["alu_titanium"], grp, 32, bevel=0.0016, parent=root)
        for bi in range(4):
            a = bi * math.pi * 0.5
            rc.add_bolt(f"Bolt_P360Base_{bi}", (0.0315 * math.cos(a), y_deck_top + 0.006, z_pos + 0.0315 * math.sin(a)), (0, 1, 0), 0.0026, mats["steel"], grp, parent=root)
        pad_h = 0.008
    else:
        pad_h = max(0.006, total_h)
    rc.create_cyl("Ping360_MountPad", 0.0345, pad_h, (0.0, y_pad_top - pad_h * 0.5, z_pos), (0, 1, 0), mats["alu_dark"], grp, 40, bevel=0.0014, parent=root)
    rc.create_cyl("Ping360_MountRing", 0.0355, 0.0022, (0.0, y_pad_top - pad_h * 0.5, z_pos), (0, 1, 0), mats["alu_silver"], grp, 40, parent=root)
    for bi in range(4):
        a = bi * math.pi * 0.5 + math.pi * 0.25
        rc.add_bolt(f"Bolt_P360Pad_{bi}", (0.0275 * math.cos(a), y_pad_top, z_pos + 0.0275 * math.sin(a)), (0, 1, 0), 0.0022, mats["steel"], grp, parent=root)
    # Toggleable rubber/aluminum blanking cap (hidden in Godot when Ping360 is installed)
    cap_em = rc.add_empty("Ping360_BlankCap", (0.0, y_pad_top, z_pos), (0, 0, 0), 0.020, grp, parent=root, display_type='PLAIN_AXES')
    rc.create_cyl("Ping360_CapDisc", 0.020, 0.005, (0.0, y_pad_top + 0.0025, z_pos), (0, 1, 0), mats["rubber"], grp, 28, bevel=0.0014, parent=cap_em)


def _add_ballast_rail(mats, grp, root, side, tag, x_wall, x_rail, y_rail, z_centers):
    """Compact CNC aluminum trim-weight mounting shelf bolted to inner lower skid plate."""
    w = abs(x_wall - x_rail) + 0.015
    xc = side * (abs(x_wall) - w * 0.5)
    for zi, zc in enumerate(z_centers):
        rc.create_box(f"BallastRail_{tag}_{zi}", (w, 0.005, 0.056), (xc, y_rail - 0.0025, zc), mats["alu_titanium"], grp, bevel=0.0010, parent=root)
        # Side mounting gusset bracket into inner skid wall
        rc.create_box(f"BallastGusset_{tag}_{zi}", (0.005, 0.012, 0.044), (x_wall - side * 0.0025, y_rail + 0.004, zc), mats["alu_dark"], grp, bevel=0.0008, parent=root)
        for dz in (-0.014, 0.014):
            rc.add_bolt(f"Bolt_BR_{tag}_{zi}_{dz:+.3f}", (side * abs(x_rail), y_rail, zc + dz), (0, 1, 0), 0.0020, mats["steel"], grp, parent=root)


def _remove_existing(names):
    for o in list(bpy.data.objects):
        if any(o.name == n or o.name.startswith(n) for n in names):
            bpy.data.objects.remove(o, do_unlink=True)


def add_rov_hardpoints(rov_id, mats, rov_col, root):
    """Add permanent machined CNC hardpoints & Slot_* Empty anchors to an ROV scene."""
    if rov_id not in MOUNT_SPECS:
        raise ValueError(f"Unknown rov_id: {rov_id}")
    spec = MOUNT_SPECS[rov_id]
    if "alu_titanium" not in mats:
        mats = dict(mats)
        mats["alu_titanium"] = rc.make_pbr(
            "AnodizedAlu_Titanium", (0.14, 0.155, 0.175),
            metallic=0.92, roughness=0.26, coat=0.12, coat_rough=0.14,
            bevel_r=0.0004, ao_dist=0.014, ao_strength=0.38,
        )
    grp = rc.make_col("Hardpoints_Permanent", rov_col)

    if rov_id == "kobra6_mitras_std":
        _remove_existing(["Ping360_MountPad", "Ping360_BlankCap", "Bolt_SonarPad_", "GripperMount_Base", "Bolt_Grip_", "DVLMount_Pad", "Bolt_DVL_"])
        _add_payload_tray_fwd(mats, grp, root, y_bar=-0.120, z_bar=-0.190, r_bar=0.0080,
                              y_belly_top=-0.12475, y_tray_top=-0.104, z_fwd=-0.232, z_aft=-0.142,
                              z_b0=-0.178, z_b1=-0.222, width=0.078, thick=0.008)
        _add_ping360_pad(mats, grp, root, y_deck_top=0.0915, y_pad_top=0.101, z_pos=-0.118)
        for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
            _add_ballast_rail(mats, grp, root, side, tag, side * 0.1605, side * 0.144, -0.127, [-0.128, 0.128])
        # Low-profile 2-bolt AuxCam_Rear pad on aft DorsalSpine
        rc.create_box("AuxCam_RearPad", (0.044, 0.004, 0.020), (0.0, 0.0935, 0.194), mats["alu_dark"], grp, bevel=0.001, parent=root)

    elif rov_id == "anakonda8_mitras":
        _remove_existing(["Ping360_Pad", "Ping360_Cap", "Bolt_SP_", "GripperMount", "Bolt_GM_"])
        _add_payload_tray_fwd(mats, grp, root, y_bar=-0.121, z_bar=-0.206, r_bar=0.0085,
                              y_belly_top=-0.126, y_tray_top=-0.1045, z_fwd=-0.246, z_aft=-0.156,
                              z_b0=-0.192, z_b1=-0.236, width=0.078, thick=0.008)
        _add_ping360_pad(mats, grp, root, y_deck_top=0.092, y_pad_top=0.101, z_pos=-0.132)
        for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
            _add_ballast_rail(mats, grp, root, side, tag, side * 0.191, side * 0.172, -0.128, [-0.156, 0.156])
        rc.create_box("AuxCam_RearPad", (0.044, 0.004, 0.020), (0.0, 0.094, 0.202), mats["alu_dark"], grp, bevel=0.001, parent=root)

    elif rov_id == "golyat8_utras":
        _remove_existing(["Ping360_Pad", "Ping360_Cap", "Bolt_P360_", "HeavyArmMount", "Bolt_HAM_"])
        _add_payload_tray_fwd(mats, grp, root, y_bar=-0.155, z_bar=-0.326, r_bar=0.0120,
                              y_belly_top=-0.158, y_tray_top=-0.133, z_fwd=-0.366, z_aft=-0.264,
                              z_b0=-0.312, z_b1=-0.356, width=0.088, thick=0.010)
        # 28 mm riser pedestal lifting SonarHead cleanly above the twin red pontoons!
        _add_ping360_pad(mats, grp, root, y_deck_top=0.123, y_pad_top=0.157, z_pos=-0.205)
        for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
            _add_ballast_rail(mats, grp, root, side, tag, side * 0.290, side * 0.264, -0.165, [-0.120, 0.120])
        rc.create_box("AuxCam_RearPad", (0.052, 0.005, 0.024), (0.0, 0.1255, 0.326), mats["alu_dark"], grp, bevel=0.0012, parent=root)
        # Starboard bay mounting boss plates on inner SidePlate_Stbd for optional AuxBattery bay rails
        for bz in (-0.084, 0.084):
            rc.create_box(f"BattBay_Boss_{bz:+.3f}", (0.006, 0.024, 0.022), (0.287, -0.022, bz), mats["alu_dark"], grp, bevel=0.001, parent=root)

    elif rov_id == "enginx_mitras":
        # Subtle permanent threaded pad bosses on front/rear skid tips & clamping rings (streamlined torpedo!)
        for side, tag in [(-1.0, "L"), (1.0, "R")]:
            rc.create_box(f"SkidPad_Fwd_{tag}", (0.020, 0.004, 0.048), (side * 0.068, -0.119, -0.246), mats["alu_silver"], grp, bevel=0.0008, parent=root)
            rc.create_box(f"SkidPad_Aft_{tag}", (0.020, 0.004, 0.044), (side * 0.068, -0.119, 0.248), mats["alu_silver"], grp, bevel=0.0008, parent=root)
            for dz in (-0.014, 0.014):
                rc.add_bolt(f"Bolt_EXBal_{tag}_{dz:+.3f}", (side * 0.068, -0.121, -0.160 + dz), (0, 1, 0), 0.0020, mats["steel"], grp, parent=root)
        rc.create_box("DorsalPad_Fwd", (0.036, 0.004, 0.020), (0.0, 0.112, -0.258), mats["alu_silver"], grp, bevel=0.0008, parent=root)
        rc.create_box("DorsalPad_Aft", (0.032, 0.004, 0.020), (0.0, 0.112, 0.255), mats["alu_silver"], grp, bevel=0.0008, parent=root)

    elif rov_id == "mantis4_m100":
        for side, tag in [(-1.0, "L"), (1.0, "R")]:
            for dz in (-0.014, 0.014):
                rc.add_bolt(f"Bolt_M4Bal_{tag}_{dz:+.3f}", (side * 0.052, -0.099, -0.006 + dz), (0, 1, 0), 0.0018, mats["steel"], grp, parent=root)
        # Small permanent flat laser-saddle pad boss on top of Front_Bezel
        rc.create_box("BezelPad_Top", (0.028, 0.004, 0.014), (0.0, 0.064, -0.077), mats["alu_silver"], grp, bevel=0.0008, parent=root)

    # Create exact Slot_* Empty anchor nodes parented directly to ROV root
    grp_s = rc.make_col("Accessory_Slots", rov_col)
    for sname, sdata in spec["slots"].items():
        rc.add_empty(sname, tuple(sdata["pos"]), tuple(sdata["rot_deg"]), 0.022, grp_s, parent=root, display_type='ARROWS')


# ---------------------------------------------------------------------------
# 3) Detachable CNC Adapter Builders (origin-centered at adapter_pos/rot!)
# ---------------------------------------------------------------------------
def _build_heavy_arm_lbracket(mats, col, root):
    """Heavy gusseted 90-deg CNC L-bracket adapting vertical 76x76 HeavyArm5DoF flange (z=0) to flat PayloadTray_Fwd (y=-0.046)."""
    # Vertical backplate backing HA_BaseFlange (z in [0.0, +0.008]) with central Ø26 mm umbilical relief hole
    vp = rc.round_poly_2d([(-0.040, -0.046), (0.040, -0.046), (0.040, 0.040), (-0.040, 0.040)], 0.008, 4)
    rc.create_2d_plate("HAL_VertPlate", vp, [rc.circle_2d(0.0, 0.0, 0.013, 24)], 0.008, 0.0014, 'XY', 0.004, mats["alu_titanium"], col, parent=root)
    # Horizontal base foot plate (y in [-0.046, -0.038], z in [0.0, +0.058])
    fp = rc.round_poly_2d([(-0.040, 0.0), (0.040, 0.0), (0.040, 0.058), (-0.040, 0.058)], 0.006, 4)
    rc.create_2d_plate("HAL_FootPlate", fp, [], 0.008, 0.0014, 'XZ', -0.042, mats["alu_titanium"], col, parent=root)
    # Twin heavy triangular stiffening gusset ribs
    gp = rc.round_poly_2d([(0.006, -0.040), (0.054, -0.040), (0.054, -0.032), (0.014, 0.036), (0.006, 0.036)], 0.003, 3)
    for sx in (-0.036, 0.036):
        rc.create_2d_plate(f"HAL_Gusset_{sx:+.3f}", gp, [], 0.007, 0.0012, 'YZ', sx, mats["alu_dark"], col, parent=root)
    # 4x M5 through-bolts on rear of vertical plate + 4x M4 base bolts into PayloadTray_Fwd (z=+0.003/+0.047)
    for sx in (-0.026, 0.026):
        for sy in (-0.026, 0.026):
            rc.add_bolt(f"Bolt_HALV_{sx:+.3f}_{sy:+.3f}", (sx, sy, 0.008), (0, 0, 1), 0.0032, mats["steel"], col, parent=root, washer_mat=mats["alu_red"])
    for sx in (-0.013, 0.013, -0.028, 0.028):
        for sz in (0.047,):
            rc.add_bolt(f"Bolt_HALF_{sx:+.3f}_{sz:+.3f}", (sx, -0.038, sz), (0, 1, 0), 0.0026, mats["steel"], col, parent=root)


def _build_dvl_bar_bridge(mats, col, root, r_bar, dy_top, dz_aft, span_x=0.042):
    """Water Linked-style twin-clamp CNC rear DVL bridge. Origin = crossbar centerline (0,0,0); DVL top at (0, dy_top, dz_aft)."""
    # Twin split collars hugging Crossbar_RearBot
    for sx in (-span_x, span_x):
        _split_bar_clamp(f"DVL_Cl_{sx:+.3f}", r_bar, 0.014, (sx, 0.0, 0.0), mats, col, root)
        # Swept side arm plate from crossbar (0,0) up/aft to DVL top plate (dz_aft, dy_top)
        arm = rc.round_poly_2d([
            (-r_bar * 0.4, -r_bar * 0.3), (r_bar * 0.5, -r_bar * 0.3),
            (dz_aft + 0.016, dy_top), (dz_aft + 0.016, dy_top + 0.008),
            (dz_aft - 0.018, dy_top + 0.008), (-r_bar * 0.4, r_bar * 0.7),
        ], 0.003, 3)
        rc.create_2d_plate(f"DVL_Arm_{sx:+.3f}", arm, [], 0.007, 0.0012, 'YZ', sx, mats["alu_silver"], col, parent=root)
    # Flat horizontal CNC mounting deck directly above DVL top plate (y in [dy_top, dy_top + 0.006])
    pw = max(0.062, span_x * 2.0 + 0.010)
    dp = rc.round_poly_2d([(-pw * 0.5, dz_aft - 0.026), (pw * 0.5, dz_aft - 0.026), (pw * 0.5, dz_aft + 0.026), (-pw * 0.5, dz_aft + 0.026)], 0.005, 4)
    rc.create_2d_plate("DVL_Deck", dp, [], 0.006, 0.0010, 'XZ', dy_top + 0.003, mats["alu_dark"], col, parent=root)
    for sx in (-0.021, 0.021):
        for sz in (-0.017, 0.017):
            rc.add_bolt(f"Bolt_DVLD_{sx:+.3f}_{sz:+.3f}", (sx, dy_top + 0.006, dz_aft + sz), (0, 1, 0), 0.0022, mats["steel"], col, parent=root)


def _build_ping1d_bar_bracket(mats, col, root, r_bar, dy_top, dz_in):
    """Split-collar CNC L-bracket holding Ping1DAltimeter top flange at (0, dy_top, dz_in) from Crossbar_FwdBot (0,0,0)."""
    _split_bar_clamp("P1D_Cl", r_bar, 0.016, (0.0, 0.0, 0.0), mats, col, root)
    # Vertical/angled riser arm plate from crossbar up to Ping1D top disc
    rc.create_box("P1D_Riser", (0.014, dy_top + 0.008, 0.008), (0.0, dy_top * 0.5 + 0.002, 0.004), mats["alu_silver"], col, bevel=0.0014, parent=root)
    rc.create_box("P1D_Arm", (0.018, 0.007, dz_in + 0.008), (0.0, dy_top + 0.0035, dz_in * 0.5), mats["alu_silver"], col, bevel=0.0014, parent=root)
    rc.create_cyl("P1D_Pad", 0.026, 0.006, (0.0, dy_top + 0.003, dz_in), (0, 1, 0), mats["alu_dark"], col, 32, bevel=0.0012, parent=root)
    for bi in range(4):
        a = bi * math.pi * 0.5 + math.pi * 0.25
        rc.add_bolt(f"Bolt_P1DP_{bi}", (0.020 * math.cos(a), dy_top + 0.006, dz_in + 0.020 * math.sin(a)), (0, 1, 0), 0.0020, mats["steel"], col, parent=root)


def _build_laser_bar_clamp(mats, col, root, r_bar, dy_boss):
    """Split-collar CNC bar clamp dropping from BowGuard_UpperBar (0,0,0) to ScalingLasers top boss (0, dy_boss, 0)."""
    _split_bar_clamp("SL_BarCl", r_bar, 0.020, (0.0, 0.0, 0.0), mats, col, root)
    drop = abs(dy_boss)
    rc.create_box("SL_Drop", (0.018, drop, 0.012), (0.0, -drop * 0.5, 0.0), mats["alu_silver"], col, bevel=0.0014, parent=root)
    rc.create_box("SL_Pad", (0.034, 0.005, 0.020), (0.0, dy_boss + 0.0025, 0.0), mats["alu_dark"], col, bevel=0.001, parent=root)
    for sx in (-0.010, 0.010):
        rc.add_bolt(f"Bolt_SLPad_{sx:+.3f}", (sx, dy_boss + 0.005, 0.0), (0, 1, 0), 0.0020, mats["steel"], col, parent=root)


def _build_auxcam_rear_stand(mats, col, root, h_stand):
    """Twin-leg CNC stand bolting to DorsalSpine/CenterBridge (0,0,0); top flat face at y = h_stand for inverted AuxFixedCameraPod."""
    rc.create_box("ACR_Base", (0.044, 0.006, 0.020), (0.0, 0.003, 0.0), mats["alu_dark"], col, bevel=0.0012, parent=root)
    rc.create_box("ACR_Top", (0.044, 0.006, 0.018), (0.0, h_stand - 0.003, 0.0), mats["alu_silver"], col, bevel=0.0012, parent=root)
    if h_stand > 0.012:
        for sx in (-0.016, 0.016):
            rc.create_cyl(f"ACR_Post_{sx:+.3f}", 0.0042, h_stand - 0.008, (sx, h_stand * 0.5, 0.0), (0, 1, 0), mats["alu_silver"], col, 16, bevel=0.0008, parent=root)
    for sx in (-0.014, 0.014):
        rc.add_bolt(f"Bolt_ACRB_{sx:+.3f}", (sx, 0.006, 0.0), (0, 1, 0), 0.0022, mats["steel"], col, parent=root)
        rc.add_bolt(f"Bolt_ACRT_{sx:+.3f}", (sx, h_stand, 0.0), (0, 1, 0), 0.0020, mats["steel"], col, parent=root)


def _build_auxcam_bar_bracket(mats, col, root, r_bar, dy_cam, dz_cam, mode="down"):
    """Split-collar CNC bracket mounting AuxFixedCameraPod to Crossbar_RearBot (downward) or Crossbar_FwdBot (forward close-up)."""
    _split_bar_clamp(f"ACB_Cl_{mode}", r_bar, 0.016, (0.0, 0.0, 0.0), mats, col, root)
    if mode == "down":
        # Camera rotated (-90, 0, 0): local +Y_yoke (0.0265) maps to -Z_world!
        # So AC_YokeTop sits at vertical plane z = dz_cam - 0.0265? Wait: R_x(-90)*(0,1,0) = (0, 0, -1)!
        # Wait: let's verify: right-handed R_x(theta): y'=y*cos-z*sin, z'=y*sin+z*cos -> theta=-90 => (0,0,-1)!
        # Check: in Godot, R_x(-90)*(0,0,-1) = (0,-1,0) (lens points DOWN!). And R_x(-90)*(0,1,0) = (0,0,-1) (yoke points -Z, i.e. forward!).
        z_yoke = dz_cam - 0.0265
        rc.create_box("ACB_VBar", (0.016, dy_cam + 0.018, 0.008), (0.0, dy_cam * 0.5 + 0.004, 0.0), mats["alu_silver"], col, bevel=0.0014, parent=root)
        rc.create_box("ACB_HBar", (0.016, 0.008, abs(z_yoke) + 0.006), (0.0, dy_cam + 0.012, z_yoke * 0.5), mats["alu_silver"], col, bevel=0.0014, parent=root)
        rc.create_box("ACB_Tab", (0.044, 0.020, 0.006), (0.0, dy_cam, z_yoke - 0.003), mats["alu_dark"], col, bevel=0.0012, parent=root)
        for sx in (-0.014, 0.014):
            rc.add_bolt(f"Bolt_ACBD_{sx:+.3f}", (sx, dy_cam, z_yoke - 0.006), (0, 0, -1), 0.0020, mats["steel"], col, parent=root)
    else:
        # Forward gripper close-up: camera at (0, dy_cam, dz_cam), inverted yoke -> bottom of yoke at y ≈ dy_cam - 0.025
        y_pad = dy_cam - 0.0255
        rc.create_box("ACB_Arm", (0.018, max(0.008, abs(y_pad) + 0.006), dz_cam + 0.014),
                      (0.0, y_pad * 0.5, dz_cam * 0.5), mats["alu_silver"], col, bevel=0.0014, parent=root)
        rc.create_box("ACB_Pad", (0.044, 0.006, 0.020), (0.0, y_pad - 0.003, dz_cam), mats["alu_dark"], col, rot_deg_g=(0, 18, 0), bevel=0.0012, parent=root)


def _build_lumen_bar23(mats, col, root):
    """Heavy Ø23 mm split bar clamp replacing LumenLightPod's BarClamp_16 on GOLYAT-8's BowGuard_UpperBar."""
    _split_bar_clamp("LL23_Cl", 0.0115, 0.020, (0.0, 0.0, 0.0), mats, col, root)
    rc.create_box("LL23_Stub", (0.020, 0.016, 0.014), (0.0, -0.014, 0.0), mats["alu_silver"], col, bevel=0.0014, parent=root)


def _build_payload_subskid(mats, col, root, sx_p, y_top, y_bot, z_len=0.372):
    """Detachable BlueROV2-style CNC Payload Drop-Skid bolted under SkidRunner_L/R to protect under-slung AuxBatteryTube."""
    hz = z_len * 0.5
    h = y_top - y_bot
    yc = 0.5 * (y_top + y_bot)
    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        px = side * sx_p
        # Side truss carbon-fiber riser plate with 2 large stadium cutouts
        poly = rc.round_poly_2d([(-hz, y_bot), (hz, y_bot), (hz - 0.018, y_top), (-hz + 0.018, y_top)], 0.008, 4)
        holes = [
            rc.stadium_2d(-0.088, yc, 0.118, h * 0.54, 0.0, 8),
            rc.stadium_2d( 0.088, yc, 0.118, h * 0.54, 0.0, 8),
        ]
        rc.create_2d_plate(f"SubSkid_Side_{tag}", poly, holes, 0.008, 0.0014, 'YZ', px, mats["carbon"], col, parent=root)
        # Top bolting flange hugging existing SkidRunner bottom + 3x M4 bolts
        rc.create_box(f"SubSkid_TopFl_{tag}", (0.026, 0.006, z_len - 0.030), (px, y_top - 0.003, 0.0), mats["alu_silver"], col, bevel=0.0014, parent=root)
        for bz in (-0.130, 0.0, 0.130):
            rc.add_bolt(f"Bolt_SS_{tag}_{bz:+.3f}", (px + side * 0.009, y_top - 0.006, bz), (0, -1, 0), 0.0024, mats["steel"], col, parent=root)
        # Bottom heavy dark-aluminum wear runner + yellow hazard skid bumpers
        rc.create_box(f"SubSkid_Run_{tag}", (0.024, 0.008, z_len + 0.006), (px, y_bot + 0.004, 0.0), mats["alu_dark"], col, bevel=0.0024, parent=root)
        for zs, zt in [(-1.0, "F"), (1.0, "A")]:
            rc.create_box(f"SubSkid_Bmp_{tag}_{zt}", (0.026, 0.018, 0.022), (px, y_bot + 0.010, zs * (hz - 0.008)), mats["rubber"], col, bevel=0.004, parent=root)
    # Front & rear aluminum tie crossbars linking left & right drop-skids rigidly (clear of AuxBatteryTube z in [-0.115, +0.131])
    for bz, zt in [(-hz + 0.022, "Fwd"), (hz - 0.022, "Aft")]:
        rc.create_cyl(f"SubSkid_Bar_{zt}", 0.007, sx_p * 2.0 - 0.008, (0.0, y_bot + 0.016, bz), (1, 0, 0), mats["alu_silver"], col, 20, parent=root)


def _build_golyat8_battbay(mats, col, root):
    """Inline CNC aluminum twin-rail battery bay carrier inside GOLYAT-8's starboard lower bay (Slot_AuxBattery = (0.194, -0.022, 0.008))."""
    y_top = -0.022
    # Two longitudinal twin-rails spanning z in [-0.094, +0.102] above AB_Saddle_±0.068
    for rx in (0.173, 0.215):
        rc.create_box(f"GBB_Rail_{rx:.3f}", (0.012, 0.008, 0.198), (rx, y_top + 0.004, 0.004), mats["alu_silver"], col, bevel=0.0014, parent=root)
    # Twin transverse cantilever brackets anchored squarely to SidePlate_Stbd inner face (x=0.290)
    for bz in (-0.084, 0.084):
        rc.create_box(f"GBB_Arm_{bz:+.3f}", (0.128, 0.012, 0.016), (0.226, y_top + 0.008, bz), mats["alu_dark"], col, bevel=0.0018, parent=root)
        rc.create_box(f"GBB_Flange_{bz:+.3f}", (0.008, 0.032, 0.024), (0.286, y_top + 0.008, bz), mats["alu_titanium"], col, bevel=0.0014, parent=root)
        for dy in (-0.009, 0.009):
            rc.add_bolt(f"Bolt_GBB_{bz:+.3f}_{dy:+.3f}", (0.282, y_top + 0.008 + dy, bz), (-1, 0, 0), 0.0026, mats["steel"], col, parent=root)
    # 4x M4 bolts locking AuxBatteryTube saddles (z = -0.060, +0.076)
    for sx in (0.173, 0.215):
        for sz in (-0.060, 0.076):
            rc.add_bolt(f"Bolt_GBBS_{sx:.3f}_{sz:+.3f}", (sx, y_top + 0.008, sz), (0, 1, 0), 0.0026, mats["steel"], col, parent=root)


def _build_enginx_chin_tool(mats, col, root):
    """Streamlined twin-arm CNC chin boom bolted to ENGIN-X front VentralSkid_L/R, holding front tool pad at y_top=-0.125, z in [-0.448, -0.386]."""
    y_top = -0.125
    # Twin swept CNC side rails converging from skid tips (x=±0.068, z=-0.246) to flat tool plate (x=±0.022, z=-0.418)
    for side, tag in [(-1.0, "L"), (1.0, "R")]:
        pts = [
            (side * 0.062, -0.232), (side * 0.074, -0.232),
            (side * 0.074, -0.272), (side * 0.026, -0.446),
            (side * 0.014, -0.446), (side * 0.058, -0.270),
        ]
        if side < 0:
            pts.reverse()
        rc.create_2d_plate(f"EXC_Arm_{tag}", rc.round_poly_2d(pts, 0.004, 3), [], 0.006, 0.0012, 'XZ', y_top + 0.0015, mats["alu_silver"], col, parent=root)
        for bz in (-0.238, -0.262):
            rc.add_bolt(f"Bolt_EXC_{tag}_{bz:.3f}", (side * 0.068, y_top + 0.007, bz), (0, 1, 0), 0.0022, mats["steel"], col, parent=root)
    # Flat horizontal tool mounting plate (Slot_FrontTool z=-0.372 -> bolts at z=-0.396, -0.440)
    fp = rc.round_poly_2d([(-0.028, -0.450), (0.028, -0.450), (0.028, -0.384), (-0.028, -0.384)], 0.005, 4)
    rc.create_2d_plate("EXC_Plate", fp, [], 0.005, 0.0010, 'XZ', y_top - 0.0025, mats["alu_dark"], col, parent=root)
    for sx in (-0.013, 0.013):
        for sz in (-0.396, -0.440):
            rc.add_bolt(f"Bolt_EXCP_{sx:+.3f}_{sz:.3f}", (sx, y_top - 0.005, sz), (0, -1, 0), 0.0020, mats["steel"], col, parent=root)


def _build_enginx_dvl_bridge(mats, col, root):
    """Twin-arm CNC aft-skid bridge carrying DVL-A50 under ENGIN-X tapered tailcone (top y=-0.098, z=0.296)."""
    y_top = -0.098
    for side, tag in [(-1.0, "L"), (1.0, "R")]:
        pts = [(side * 0.062, 0.236), (side * 0.074, 0.236), (side * 0.074, 0.272), (side * 0.036, 0.304), (side * 0.026, 0.296), (side * 0.058, 0.268)]
        if side < 0:
            pts.reverse()
        rc.create_2d_plate(f"EXD_Foot_{tag}", rc.round_poly_2d(pts, 0.003, 3), [], 0.006, 0.0012, 'XZ', -0.118, mats["alu_silver"], col, parent=root)
        rc.create_box(f"EXD_Post_{tag}", (0.008, 0.026, 0.014), (side * 0.034, -0.106, 0.296), mats["alu_silver"], col, bevel=0.0014, parent=root)
        for bz in (0.242, 0.264):
            rc.add_bolt(f"Bolt_EXD_{tag}_{bz:.3f}", (side * 0.068, -0.115, bz), (0, 1, 0), 0.0022, mats["steel"], col, parent=root)
    dp = rc.round_poly_2d([(-0.038, 0.270), (0.038, 0.270), (0.038, 0.322), (-0.038, 0.322)], 0.005, 4)
    rc.create_2d_plate("EXD_Deck", dp, [], 0.006, 0.0010, 'XZ', y_top + 0.003, mats["alu_dark"], col, parent=root)


def _build_enginx_cheek_arm(mats, col, root, side, tag, y_pad, is_dvl=False):
    """Contoured CNC side-cheek bracket anchored to ClampRing_1 & ClampRing_2 (z=±0.052) for Ping1D (port) or AuxCam_Down (stbd)."""
    r_cr = 0.111
    for zs in (-0.052, 0.052):
        # Strut coming cleanly out from ClampRing lower cheek (x = side*0.088, y = -0.066) to x = side*0.118
        rc.create_box(f"EXK_Strut_{tag}_{zs:+.3f}", (0.044, 0.010, 0.012), (side * 0.098, y_pad + 0.004, zs),
                      mats["alu_silver"], col, bevel=0.0014, parent=root)
        rc.add_bolt(f"Bolt_EXK_{tag}_{zs:+.3f}", (side * 0.086, y_pad + 0.009, zs), (0, 1, 0), 0.0020, mats["steel"], col, parent=root)
    rc.create_box(f"EXK_Rail_{tag}", (0.014, 0.008, 0.116), (side * 0.118, y_pad + 0.004, 0.0), mats["alu_titanium"], col, bevel=0.0014, parent=root)
    if side < 0:
        # Ping1D circular pad (y_top = -0.078)
        rc.create_cyl("EXK_P1DPad", 0.0255, 0.006, (side * 0.118, y_pad + 0.003, 0.0), (0, 1, 0), mats["alu_dark"], col, 32, bevel=0.0012, parent=root)
    else:
        # AuxCam_Down vertical tab at z = -0.0265 (camera rotated -90 X at y=-0.094) + vertical riser to EXK_Rail_R
        rc.create_box("EXK_CamRiser", (0.014, 0.016, 0.010), (side * 0.118, -0.084, -0.0265), mats["alu_silver"], col, bevel=0.0012, parent=root)
        rc.create_box("EXK_CamTab", (0.044, 0.020, 0.006), (side * 0.118, -0.094, -0.0295), mats["alu_dark"], col, bevel=0.0012, parent=root)


def _build_enginx_ping360_saddle(mats, col, root):
    """Contoured CNC saddle pad sitting on ENGIN-X ClampRing_0 (0,0,0 -> y_pad_top = +0.006)."""
    rc.create_box("EXP_Base", (0.046, 0.008, 0.022), (0.0, 0.001, 0.0), mats["alu_silver"], col, bevel=0.0014, parent=root)
    rc.create_cyl("EXP_Pad", 0.0345, 0.006, (0.0, 0.003, 0.0), (0, 1, 0), mats["alu_dark"], col, 40, bevel=0.0012, parent=root)
    for bi in range(4):
        a = bi * math.pi * 0.5 + math.pi * 0.25
        rc.add_bolt(f"Bolt_EXP_{bi}", (0.0275 * math.cos(a), 0.006, 0.0275 * math.sin(a)), (0, 1, 0), 0.0022, mats["steel"], col, parent=root)


def _build_enginx_laser_saddle(mats, col, root):
    """Contoured CNC dorsal nose saddle holding inverted ScalingLasers at (0, 0.098, -0.332) (SL_CenterMount bottom at y=0.079)."""
    rc.create_box("EXL_Saddle", (0.034, 0.014, 0.024), (0.0, 0.073, -0.332), mats["alu_dark"], col, rot_deg_g=(-16, 0, 0), bevel=0.002, parent=root)
    rc.create_box("EXL_Pad", (0.036, 0.005, 0.020), (0.0, 0.0765, -0.332), mats["alu_silver"], col, bevel=0.001, parent=root)


def _build_enginx_auxcam_rear(mats, col, root):
    """Compact CNC dorsal camera stand on ClampRing_3 (0,0,0 -> y_top = 0.0055, matching inverted AuxCam at y=0.144 -> yoke bottom 0.1175)."""
    _build_auxcam_rear_stand(mats, col, root, 0.0065)


def _build_mantis4_laser_saddle(mats, col, root):
    """Compact CNC bezel saddle on top of MANTIS-4 Front_Bezel (inverted ScalingLasers at y=0.079 -> yoke bottom 0.060)."""
    rc.create_box("M4L_Saddle", (0.034, 0.008, 0.018), (0.0, 0.059, -0.080), mats["alu_dark"], col, bevel=0.0014, parent=root)


def _build_mantis4_ping1d_ring(mats, col, root):
    """Compact CNC drop-bracket clamping to MANTIS-4 rear-port ExoRing_Carbon to hold Ping1D at (-0.050, -0.022, 0.110)."""
    # ExoRing_Carbon at (-0.050, 0, 0.110) has r = 0.1208 (right inside [0.112, 0.130], clear of Teth_Clamp & M2_SL!)
    rc.create_box("M4P_Clamp", (0.026, 0.014, 0.022), (-0.050, 0.0, 0.110), mats["alu_dark"], col, rot_deg_g=(0, -24, 0), bevel=0.0016, parent=root)
    rc.create_cyl("M4P_Post", 0.006, 0.018, (-0.050, -0.012, 0.110), (0, 1, 0), mats["alu_silver"], col, 18, parent=root)
    rc.create_cyl("M4P_Pad", 0.0255, 0.005, (-0.050, -0.0195, 0.110), (0, 1, 0), mats["alu_dark"], col, 32, bevel=0.0012, parent=root)


def _build_mantis4_auxcam_rear(mats, col, root):
    """Compact CNC stand bolted onto MANTIS-4 Teth_Clamp top (0,0,0) -> inverted AuxCam at y=0.038 (yoke bottom y=0.0115 -> rel +0.0035)."""
    rc.create_box("M4C_Pad", (0.042, 0.006, 0.018), (0.0, 0.0015, 0.0), mats["alu_silver"], col, bevel=0.0012, parent=root)


ADAPTER_BUILDERS = {
    "adp_heavy_arm_lbracket":    lambda m, c, r: _build_heavy_arm_lbracket(m, c, r),
    "adp_dvl_bar16_kobra6":      lambda m, c, r: _build_dvl_bar_bridge(m, c, r, 0.0080, 0.019, 0.042, 0.038),
    "adp_dvl_bar17_anakonda8":   lambda m, c, r: _build_dvl_bar_bridge(m, c, r, 0.0085, 0.019, 0.042, 0.038),
    "adp_dvl_bar24_golyat8":     lambda m, c, r: _build_dvl_bar_bridge(m, c, r, 0.0120, 0.015, 0.046, 0.042),
    "adp_ping1d_bar16_fwd":      lambda m, c, r: _build_ping1d_bar_bracket(m, c, r, 0.0080, 0.037, 0.034),
    "adp_ping1d_bar17_fwd":      lambda m, c, r: _build_ping1d_bar_bracket(m, c, r, 0.0085, 0.037, 0.034),
    "adp_ping1d_bar24_fwd":      lambda m, c, r: _build_ping1d_bar_bracket(m, c, r, 0.0120, 0.037, 0.040),
    "adp_laser_bar15":           lambda m, c, r: _build_laser_bar_clamp(m, c, r, 0.0072, -0.010),
    "adp_laser_bar16":           lambda m, c, r: _build_laser_bar_clamp(m, c, r, 0.0080, -0.011),
    "adp_laser_bar23":           lambda m, c, r: _build_laser_bar_clamp(m, c, r, 0.0115, -0.015),
    "adp_auxcam_rear_kobra6":    lambda m, c, r: _build_auxcam_rear_stand(m, c, r, 0.006),
    "adp_auxcam_rear_anakonda8": lambda m, c, r: _build_auxcam_rear_stand(m, c, r, 0.006),
    "adp_auxcam_rear_golyat8":   lambda m, c, r: _build_auxcam_rear_stand(m, c, r, 0.010),
    "adp_auxcam_bar16_aft":      lambda m, c, r: _build_auxcam_bar_bracket(m, c, r, 0.0080, 0.024, -0.034, "down"),
    "adp_auxcam_bar17_aft":      lambda m, c, r: _build_auxcam_bar_bracket(m, c, r, 0.0085, 0.025, -0.034, "down"),
    "adp_auxcam_bar24_aft":      lambda m, c, r: _build_auxcam_bar_bracket(m, c, r, 0.0120, 0.025, -0.038, "down"),
    "adp_auxcam_bar16_fwd":      lambda m, c, r: _build_auxcam_bar_bracket(m, c, r, 0.0080, 0.030, 0.022, "fwd"),
    "adp_auxcam_bar17_fwd":      lambda m, c, r: _build_auxcam_bar_bracket(m, c, r, 0.0085, 0.031, 0.022, "fwd"),
    "adp_auxcam_bar24_fwd":      lambda m, c, r: _build_auxcam_bar_bracket(m, c, r, 0.0120, 0.035, 0.028, "fwd"),
    "adp_lumen_bar23":           lambda m, c, r: _build_lumen_bar23(m, c, r),
    "adp_subskid_kobra6":        lambda m, c, r: _build_payload_subskid(m, c, r, 0.165, -0.136, -0.234, 0.372),
    "adp_subskid_anakonda8":     lambda m, c, r: _build_payload_subskid(m, c, r, 0.196, -0.138, -0.236, 0.398),
    "adp_battbay_golyat8":       lambda m, c, r: _build_golyat8_battbay(m, c, r),
    "adp_enginx_chin_tool":      lambda m, c, r: _build_enginx_chin_tool(m, c, r),
    "adp_enginx_dvl_bridge":     lambda m, c, r: _build_enginx_dvl_bridge(m, c, r),
    "adp_enginx_ping1d_cheek":   lambda m, c, r: _build_enginx_cheek_arm(m, c, r, -1.0, "L", -0.078),
    "adp_enginx_auxcam_cheek":   lambda m, c, r: _build_enginx_cheek_arm(m, c, r,  1.0, "R", -0.078),
    "adp_enginx_ping360_saddle": lambda m, c, r: _build_enginx_ping360_saddle(m, c, r),
    "adp_enginx_laser_saddle":   lambda m, c, r: _build_enginx_laser_saddle(m, c, r),
    "adp_enginx_auxcam_rear":    lambda m, c, r: _build_enginx_auxcam_rear(m, c, r),
    "adp_mantis4_laser_saddle":  lambda m, c, r: _build_mantis4_laser_saddle(m, c, r),
    "adp_mantis4_ping1d_ring":   lambda m, c, r: _build_mantis4_ping1d_ring(m, c, r),
    "adp_mantis4_auxcam_rear":   lambda m, c, r: _build_mantis4_auxcam_rear(m, c, r),
}


def write_manifest(out_dir):
    path = os.path.join(out_dir, "rov_mount_manifest.json")
    os.makedirs(out_dir, exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(MOUNT_SPECS, f, indent=2, ensure_ascii=False)
    print(f"[MANIFEST] Wrote {path} ({len(MOUNT_SPECS)} ROVs)")
    return path


def export_all_adapters(out_dir):
    rc.clear_caches()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = rc.create_materials()
    adp_dir = os.path.join(out_dir, "adapters")
    os.makedirs(adp_dir, exist_ok=True)
    items = []
    for name, fn in ADAPTER_BUILDERS.items():
        col = rc.make_col(f"ADP_{name}")
        root = rc.add_empty(name, (0, 0, 0), (0, 0, 0), 0.025, col, display_type='PLAIN_AXES')
        fn(mats, col, root)
        bpy.context.view_layer.update()
        no, nt = rc.count_stats(col)
        glb = os.path.join(adp_dir, f"{name}.glb")
        rc.export_glb(col, glb)
        kb = os.path.getsize(glb) / 1024.0
        print(f"[ADP] {name}: {no} objs, {nt:,} tris, {kb:.1f} KB")
        items.append((name, col, root))
        col.hide_render = True
        col.hide_viewport = True

    # Lay out neatly in master blend for easy visual inspection in Blender
    cols_n = 7
    for idx, (name, col, root) in enumerate(items):
        col.hide_render = False
        col.hide_viewport = False
        gx = (idx % cols_n - 3) * 0.24
        gz = (idx // cols_n) * 0.28
        root.location = rc.g2b((gx, 0.0, gz))
    bpy.context.view_layer.update()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(adp_dir, "rov_adapters_pack.blend"))
    write_manifest(out_dir)
    print(f"[DONE] Exported {len(items)} adapters to {adp_dir}")
