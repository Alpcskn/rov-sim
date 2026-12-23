#!/usr/bin/env python3
"""
Builds ROVLab Pre-Dive Hangar & Workshop: 'Atolye' (14 m x 10 m x 5.2 m).

Strictly isolated inside tools/blender/ (behind .gdignore).
Zero Godot files touched (scripts/, shaders/, scenes/, tests/, assets/, data/, project.godot).

Outputs:
  - tools/blender/out/environments/env_atolye.blend
  - tools/blender/out/environments/env_atolye.glb          (no PreviewOnly / cameras / lights / ROV ref)
  - tools/blender/out/environments/environments_manifest.json  (entry: "atolye")
  - 5 Cycles OPTIX preview PNGs in tools/blender/out/renders_environments/

Godot 3D Coordinate Convention (+X starboard/right, +Y up, -Z forward/north):
  Floor: y = 0.0    Ceiling: y = 5.2
  X in [-7.0, +7.0] (14.0 m wide)
  Z in [-5.0, +5.0] (10.0 m deep)
"""

import argparse
import math
import os
import sys
import bpy
import bmesh
import numpy as np
from mathutils import Vector

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import env_common as ec

RENDERS_DIR = os.path.join(ec.OUT_ROOT, "renders_environments")
KOBRA_GLB = os.path.join(ec.OUT_ROOT, "kobra6_mitras_std.glb")
KOBRA_BLEND = os.path.join(ec.OUT_ROOT, "kobra6_mitras_std.blend")

HALL_W = 14.0   # X: -7 .. +7
HALL_D = 10.0   # Z: -5 .. +5
HALL_H = 5.2    # Y:  0 .. 5.2
HX = HALL_W * 0.5
HZ = HALL_D * 0.5


# ---------------------------------------------------------------------------
# Minimal 5x7 Bitmap Font Helper (for clean numpy-synthesized signage & HUDs)
# ---------------------------------------------------------------------------
_FONT_5X7 = {
    "A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
    "B": ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
    "C": ["01110", "10001", "10000", "10000", "10000", "10001", "01110"],
    "D": ["11100", "10010", "10001", "10001", "10001", "10010", "11100"],
    "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
    "F": ["11111", "10000", "10000", "11110", "10000", "10000", "10000"],
    "G": ["01110", "10001", "10000", "10111", "10001", "10001", "01110"],
    "H": ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
    "I": ["01110", "00100", "00100", "00100", "00100", "00100", "01110"],
    "K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
    "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
    "M": ["10001", "11011", "10101", "10101", "10001", "10001", "10001"],
    "N": ["10001", "11001", "10101", "10011", "10001", "10001", "10001"],
    "O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
    "P": ["11110", "10001", "10001", "11110", "10000", "10000", "10000"],
    "Q": ["01110", "10001", "10001", "10001", "10101", "10010", "01101"],
    "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
    "S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
    "T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
    "U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
    "V": ["10001", "10001", "10001", "10001", "10001", "01010", "00100"],
    "W": ["10001", "10001", "10001", "10101", "10101", "11011", "10001"],
    "X": ["10001", "10001", "01010", "00100", "01010", "10001", "10001"],
    "Y": ["10001", "10001", "01010", "00100", "00100", "00100", "00100"],
    "Z": ["11111", "00001", "00010", "00100", "01000", "10000", "11111"],
    "0": ["01110", "10011", "10101", "10101", "11001", "10001", "01110"],
    "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
    "2": ["01110", "10001", "00001", "00110", "01000", "10000", "11111"],
    "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
    "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
    "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
    "6": ["01110", "10000", "11110", "10001", "10001", "10001", "01110"],
    "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
    "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
    "9": ["01110", "10001", "10001", "01111", "00001", "00001", "01110"],
    ".": ["00000", "00000", "00000", "00000", "00000", "01100", "01100"],
    "-": ["00000", "00000", "00000", "11111", "00000", "00000", "00000"],
    ":": ["00000", "01100", "01100", "00000", "01100", "01100", "00000"],
    "/": ["00001", "00010", "00010", "00100", "01000", "01000", "10000"],
    " ": ["00000", "00000", "00000", "00000", "00000", "00000", "00000"],
}


def _draw_text(img, text, x0, y0, scale, color):
    """Draw crisp uppercase bitmap text onto (H, W, 3) float32 array (y0 from top)."""
    h, w = img.shape[:2]
    cx = x0
    col_arr = np.array(color, dtype=np.float32)
    for ch in text.upper():
        glyph = _FONT_5X7.get(ch, _FONT_5X7[" "])
        for ry, row in enumerate(glyph):
            for rx, bit in enumerate(row):
                if bit == "1":
                    ys = max(0, y0 + ry * scale)
                    ye = min(h, ys + scale)
                    xs = max(0, cx + rx * scale)
                    xe = min(w, xs + scale)
                    if ys < ye and xs < xe:
                        img[ys:ye, xs:xe] = col_arr
        cx += 6 * scale


# ---------------------------------------------------------------------------
# 1K (1024x1024) Tileable glTF-2.0-Native PBR Materials
# ---------------------------------------------------------------------------
def build_atolye_materials():
    S = 1024
    mats = {}
    u = np.linspace(0, 1, S, endpoint=False, dtype=np.float32)
    xx, yy = np.meshgrid(u, u)

    # 1) Epoxy-coated industrial concrete floor (1K tileable, satin reflection + faint expansion joints + scuffing)
    nf1 = ec._fbm(S, S, 6, 5, seed=701)
    nf2 = ec._fbm(S, S, 24, 3, seed=702)
    fleck = (ec._fbm(S, S, 96, 2, seed=703) > 0.72).astype(np.float32)
    jx = (np.abs((xx * 2.0) % 1.0 - 0.5) > 0.494).astype(np.float32)
    jy = (np.abs((yy * 2.0) % 1.0 - 0.5) > 0.494).astype(np.float32)
    joint = np.clip(jx + jy, 0.0, 1.0)
    alb_floor = ec._srgb_mix((0.20, 0.23, 0.26), (0.29, 0.32, 0.36), nf1 * 0.72 + nf2 * 0.28)
    alb_floor = alb_floor * (1.0 - fleck[..., None] * 0.14) + np.array([0.46, 0.49, 0.52]) * (fleck[..., None] * 0.14)
    alb_floor *= (1.0 - joint[..., None] * 0.42)
    rgh_floor = np.clip(0.24 + (1.0 - nf1) * 0.22 + nf2 * 0.10 + joint * 0.42, 0.18, 0.88)
    h_floor = np.clip(0.65 + nf2 * 0.16 + fleck * 0.05 - joint * 0.55, 0.0, 1.0)
    mats["epoxy_floor"] = ec.make_gltf_pbr(
        "Atolye_EpoxyFloor", alb_floor, rgh_floor, ec._height_to_normal(h_floor, 2.6),
        coat=0.45, normal_strength=0.65)

    # 2) Acoustic ribbed workshop wall panels (1K tileable, cool blue-slate architectural tone)
    nw = ec._fbm(S, S, 8, 4, seed=711)
    nw_micro = ec._fbm(S, S, 48, 2, seed=712)
    flute = 0.5 + 0.5 * np.cos(xx * 24.0 * 2.0 * math.pi)
    seam_w = ((np.abs((xx * 2.0) % 1.0 - 0.5) > 0.490) | (np.abs((yy * 2.0) % 1.0 - 0.5) > 0.492)).astype(np.float32)
    h_wall = np.clip(0.45 + flute * 0.28 + nw_micro * 0.08 - seam_w * 0.50, 0.0, 1.0)
    alb_wall = ec._srgb_mix((0.30, 0.34, 0.39), (0.40, 0.44, 0.49), nw * 0.65 + flute * 0.35)
    alb_wall *= (1.0 - seam_w[..., None] * 0.38)
    rgh_wall = np.clip(0.64 + (1.0 - flute) * 0.10 + nw_micro * 0.08, 0.50, 0.90)
    mats["acoustic_wall"] = ec.make_gltf_pbr(
        "Atolye_AcousticWall", alb_wall, rgh_wall, ec._height_to_normal(h_wall, 3.2),
        normal_strength=0.80)

    # 3) Dark lower wall wainscot concrete/coated panel (1K tileable)
    ndw = ec._fbm(S, S, 8, 4, seed=715)
    alb_dado = ec._srgb_mix((0.14, 0.17, 0.21), (0.21, 0.25, 0.30), ndw)
    alb_dado *= (1.0 - seam_w[..., None] * 0.30)
    mats["wall_dado"] = ec.make_gltf_pbr(
        "Atolye_WallDado", alb_dado, 0.42 + (1.0 - ndw) * 0.18,
        ec._height_to_normal(np.clip(ndw * 0.6 - seam_w * 0.45 + 0.35, 0, 1), 2.4), normal_strength=0.65)

    # 4) Corrugated dark steel ceiling deck (1K tileable)
    rib = np.clip(np.sin(xx * 16.0 * 2.0 * math.pi) * 2.4, -1.0, 1.0) * 0.5 + 0.5
    alb_ceil = ec._srgb_mix((0.12, 0.14, 0.17), (0.20, 0.23, 0.27), rib * 0.7 + nw * 0.3)
    mats["ceiling_deck"] = ec.make_gltf_pbr(
        "Atolye_CeilingDeck", alb_ceil, 0.48 + (1.0 - rib) * 0.14,
        ec._height_to_normal(rib, 3.8), metallic=0.55, normal_strength=0.85)

    # 5) Perforated steel pegboard (1K tileable, crisp 28x28 circular holes!)
    n_holes = 28.0
    hx_p = ((xx * n_holes) % 1.0) - 0.5
    hy_p = ((yy * n_holes) % 1.0) - 0.5
    dist_p = np.sqrt(hx_p * hx_p + hy_p * hy_p)
    hole_m = np.clip((0.185 - dist_p) * 38.0, 0.0, 1.0)
    bevel_m = np.clip((0.255 - dist_p) * 22.0, 0.0, 1.0) * (1.0 - hole_m)
    brush = ec._fbm(S, S, 8, 3, seed=721, scale_y=12.0)
    alb_peg = ec._srgb_mix((0.18, 0.20, 0.23), (0.26, 0.29, 0.33), brush)
    alb_peg = alb_peg * (1.0 - hole_m[..., None] * 0.88) + np.array([0.025, 0.028, 0.032]) * (hole_m[..., None] * 0.88)
    h_peg = np.clip(0.85 - bevel_m * 0.22 - hole_m * 0.78, 0.0, 1.0)
    rgh_peg = np.clip(0.36 + brush * 0.14 + hole_m * 0.52, 0.28, 0.95)
    mats["pegboard"] = ec.make_gltf_pbr(
        "Atolye_Pegboard", alb_peg, rgh_peg, ec._height_to_normal(h_peg, 5.0),
        metallic=0.72, normal_strength=1.1)

    # 6) Dark anthracite structural steel (I-beams, racks, frames — 1K brushed/painted metal)
    ns = ec._fbm(S, S, 10, 4, seed=731)
    ns_f = ec._fbm(S, S, 36, 2, seed=732)
    alb_anth = ec._srgb_mix((0.13, 0.15, 0.175), (0.20, 0.225, 0.26), ns * 0.7 + ns_f * 0.3)
    mats["steel_anthracite"] = ec.make_gltf_pbr(
        "Atolye_SteelAnthracite", alb_anth, 0.34 + ns * 0.18,
        ec._height_to_normal(ns * 0.5 + ns_f * 0.5, 2.0), metallic=0.76, normal_strength=0.55)

    # 7) Brushed stainless steel & machined aluminum (1K subtle grain)
    br = ec._fbm(S, S, 12, 3, seed=741, scale_y=14.0)
    alb_ss = ec._srgb_mix((0.68, 0.72, 0.76), (0.82, 0.85, 0.88), br)
    mats["steel_stainless"] = ec.make_gltf_pbr(
        "Atolye_Stainless", alb_ss, 0.18 + br * 0.12,
        ec._height_to_normal(br, 1.4), metallic=0.94, normal_strength=0.35)
    mats["alu_extrusion"] = ec.make_gltf_pbr(
        "Atolye_AluExtrusion", ec._srgb_mix((0.58, 0.62, 0.66), (0.72, 0.75, 0.79), br),
        0.24 + br * 0.10, ec._height_to_normal(br, 1.2), metallic=0.88, normal_strength=0.3)

    # 8) Safety yellow crane paint + hazard yellow/black stripe (1K)
    ny = ec._fbm(S, S, 8, 3, seed=751)
    alb_crane = ec._srgb_mix((0.86, 0.62, 0.05), (0.95, 0.74, 0.10), ny)
    mats["crane_yellow"] = ec.make_gltf_pbr(
        "Atolye_CraneYellow", alb_crane, 0.28 + ny * 0.14,
        ec._height_to_normal(ny, 1.4), metallic=0.14, coat=0.35, normal_strength=0.45)

    stripe = (((xx * 6.0 + yy * 6.0) % 1.0) < 0.5).astype(np.float32)
    alb_haz = ec._srgb_mix((0.08, 0.09, 0.10), (0.93, 0.70, 0.06), stripe) * (0.88 + 0.12 * ny)[..., None]
    mats["hazard_stripe"] = ec.make_gltf_pbr(
        "Atolye_HazardStripe", alb_haz, 0.36 + ny * 0.12,
        ec._height_to_normal(ny, 1.2), normal_strength=0.35)

    # 9) Non-slip ribbed EPDM rubber mat (1K)
    mrib = 0.5 + 0.5 * np.sin(xx * 42.0 * 2.0 * math.pi)
    alb_rub = ec._srgb_mix((0.08, 0.085, 0.095), (0.14, 0.15, 0.165), mrib * 0.65 + ns_f * 0.35)
    mats["rubber_mat"] = ec.make_gltf_pbr(
        "Atolye_RubberMat", alb_rub, 0.72 + (1.0 - mrib) * 0.16,
        ec._height_to_normal(mrib, 3.6), normal_strength=0.85)

    # 10) Laminated industrial butcher-block benchtop (BalanceBench — 1K)
    nwd = ec._fbm(S, S, 6, 4, seed=761, scale_y=12.0)
    plank = ((yy * 14.0) % 1.0)
    pseam = (np.abs(plank - 0.5) > 0.485).astype(np.float32)
    rng_w = np.random.default_rng(762)
    p_tint = rng_w.uniform(-0.04, 0.04, 14).astype(np.float32)[(yy * 14.0).astype(np.int32) % 14]
    alb_wood = ec._srgb_mix((0.40, 0.28, 0.17), (0.58, 0.42, 0.26), np.clip(nwd + p_tint * 4.0, 0, 1))
    alb_wood *= (1.0 - pseam[..., None] * 0.30)
    mats["butcher_block"] = ec.make_gltf_pbr(
        "Atolye_ButcherBlock", alb_wood, 0.38 + (1.0 - nwd) * 0.16,
        ec._height_to_normal(np.clip(nwd * 0.7 - pseam * 0.4 + 0.3, 0, 1), 2.2),
        coat=0.22, normal_strength=0.55)

    # 11) Mini hydrostatic test tank ceramic tiles (1K deep aquatic teal-blue grid!)
    tgx = np.abs((xx * 10.0) % 1.0 - 0.5) > 0.472
    tgy = np.abs((yy * 10.0) % 1.0 - 0.5) > 0.472
    tgr = (tgx | tgy).astype(np.float32)
    rng_tt = np.random.default_rng(771)
    tt_var = rng_tt.uniform(-0.03, 0.03, (10, 10)).astype(np.float32)
    ttv = tt_var[(yy * 10).astype(np.int32) % 10, (xx * 10).astype(np.int32) % 10]
    alb_tt = np.stack([
        np.clip(0.18 + ttv, 0, 1),
        np.clip(0.46 + ttv, 0, 1),
        np.clip(0.56 + ttv, 0, 1),
    ], axis=-1)
    alb_tt = alb_tt * (1.0 - tgr[..., None]) + np.array([0.42, 0.54, 0.58]) * tgr[..., None]
    mats["tank_tile"] = ec.make_gltf_pbr(
        "Atolye_TankTile", alb_tt, 0.16 + tgr * 0.58,
        ec._height_to_normal(1.0 - tgr * 0.65, 3.0), coat=0.45, normal_strength=0.70)

    # 12) Corrugated roll-up hangar bay door (1K)
    slat = 0.5 + 0.5 * np.sin(yy * 28.0 * 2.0 * math.pi)
    slat_gap = (np.abs((yy * 14.0) % 1.0 - 0.5) > 0.485).astype(np.float32)
    alb_door = ec._srgb_mix((0.20, 0.23, 0.27), (0.31, 0.35, 0.40), slat * 0.7 + nw * 0.3)
    alb_door *= (1.0 - slat_gap[..., None] * 0.45)
    mats["rollup_door"] = ec.make_gltf_pbr(
        "Atolye_RollupDoor", alb_door, 0.38 + (1.0 - slat) * 0.16,
        ec._height_to_normal(np.clip(slat * 0.8 - slat_gap * 0.5, 0, 1), 3.6), metallic=0.68, normal_strength=0.85)

    # 13) Accent painted solids & translucent acrylic tank glass (glTF native)
    mats["accent_red"] = ec.make_gltf_pbr("Atolye_AccentRed", base_color=(0.76, 0.11, 0.13, 1.0), roughness=0.28, coat=0.35)
    mats["accent_orange"] = ec.make_gltf_pbr("Atolye_AccentOrange", base_color=(0.90, 0.38, 0.06, 1.0), roughness=0.34, coat=0.25)
    mats["accent_blue"] = ec.make_gltf_pbr("Atolye_AccentBlue", base_color=(0.11, 0.36, 0.68, 1.0), roughness=0.34, coat=0.25)
    mats["accent_foam_green"] = ec.make_gltf_pbr("Atolye_FoamGreen", base_color=(0.12, 0.56, 0.28, 1.0), roughness=0.45)
    mats["lead_brick"] = ec.make_gltf_pbr("Atolye_LeadBrick", base_color=(0.24, 0.26, 0.29, 1.0), metallic=0.72, roughness=0.58)
    mats["brass"] = ec.make_gltf_pbr("Atolye_Brass", base_color=(0.80, 0.58, 0.18, 1.0), metallic=0.95, roughness=0.22)
    mats["plastic_dark"] = ec.make_gltf_pbr("Atolye_PlasticDark", base_color=(0.09, 0.10, 0.115, 1.0), roughness=0.46)
    mats["chair_mesh"] = ec.make_gltf_pbr("Atolye_ChairMesh", base_color=(0.12, 0.14, 0.17, 1.0), roughness=0.80)
    mats["tank_acrylic"] = ec.make_gltf_pbr(
        "Atolye_TankAcrylic", base_color=(0.68, 0.90, 0.95, 0.10),
        metallic=0.02, roughness=0.03, coat=0.35, alpha_blend=True, double_sided=True)
    mats["window_frosted"] = ec.make_gltf_pbr(
        "Atolye_WindowFrosted", base_color=(0.74, 0.86, 0.94, 1.0),
        roughness=0.22, emission_color=(0.68, 0.84, 0.98, 1.0), emission_strength=1.45)
    mats["led_softbox"] = ec.make_gltf_pbr(
        "Atolye_LEDSoftbox", base_color=(0.96, 0.98, 1.0, 1.0),
        roughness=0.14, emission_color=(0.94, 0.97, 1.0, 1.0), emission_strength=4.8)
    mats["led_tank"] = ec.make_gltf_pbr(
        "Atolye_LEDTank", base_color=(0.78, 0.98, 1.0, 1.0),
        roughness=0.10, emission_color=(0.48, 0.94, 1.0, 1.0), emission_strength=3.0)
    mats["led_warm_task"] = ec.make_gltf_pbr(
        "Atolye_LEDWarmTask", base_color=(1.0, 0.94, 0.84, 1.0),
        roughness=0.12, emission_color=(1.0, 0.90, 0.74, 1.0), emission_strength=4.2)
    mats["led_green"] = ec.make_gltf_pbr(
        "Atolye_LEDGreen", base_color=(0.14, 0.96, 0.42, 1.0),
        roughness=0.12, emission_color=(0.12, 0.98, 0.42, 1.0), emission_strength=3.8)
    mats["led_amber"] = ec.make_gltf_pbr(
        "Atolye_LEDAmber", base_color=(1.0, 0.62, 0.08, 1.0),
        roughness=0.12, emission_color=(1.0, 0.60, 0.08, 1.0), emission_strength=3.6)

    # 14) Custom graphic decals & emissive UI screens
    mats["tank_back_grid"] = _make_tank_back_grid()
    mats["qgc_screen_l"] = _make_qgc_screen(variant=0)
    mats["qgc_screen_r"] = _make_qgc_screen(variant=1)
    mats["scope_screen"] = _make_scope_screen()
    mats["scale_lcd"] = _make_scale_lcd()
    mats["sign_bay"] = _make_sign("Atolye_SignBay", "ROVLAB - TEST BAY 01", (0.11, 0.14, 0.18), (0.94, 0.72, 0.08))
    mats["sign_rack"] = _make_sign("Atolye_SignRack", "MODULAR PAYLOAD RACK", (0.10, 0.13, 0.16), (0.36, 0.86, 0.96))
    mats["whiteboard"] = _make_whiteboard()

    # 15) Preview-only translucent tank water (NOT exported!)
    mats["_preview_tank_water"] = ec.make_gltf_pbr(
        "_PreviewTankWater", base_color=(0.06, 0.48, 0.62, 0.22), roughness=0.04,
        coat=0.9, alpha_blend=True, double_sided=True)
    return mats


def _make_sign(name, text, bg, accent):
    W, H = 1024, 192
    img = np.zeros((H, W, 3), dtype=np.float32)
    img[:, :] = bg
    img[0:16, :] = accent
    img[H - 16:H, :] = accent
    # Corner rivets
    for rx in (30, W - 30):
        for ry in (36, H - 36):
            yy, xx = np.ogrid[:H, :W]
            m = (xx - rx) ** 2 + (yy - ry) ** 2 <= 49
            img[m] = (0.55, 0.60, 0.65)
    sc = 6
    tw = len(text) * 6 * sc
    x0 = max(24, (W - tw) // 2)
    _draw_text(img, text, x0, (H - 7 * sc) // 2, sc, (0.94, 0.96, 0.98))
    return ec.make_gltf_pbr(name, img, roughness=0.34, metallic=0.25)


def _make_tank_back_grid():
    W, H = 1024, 640
    img = np.zeros((H, W, 3), dtype=np.float32)
    img[:, :] = (0.15, 0.39, 0.49)
    # Ceramic tile lines
    for x in range(0, W, 64):
        img[:, max(0, x - 2):min(W, x + 2)] = (0.34, 0.49, 0.56)
    for y in range(0, H, 64):
        img[max(0, y - 2):min(H, y + 2), :] = (0.34, 0.49, 0.56)
    # Calibration crosshair center
    cx, cy = W // 2, H // 2
    img[cy - 3:cy + 3, cx - 220:cx + 220] = (0.92, 0.96, 0.98)
    img[cy - 180:cy + 180, cx - 3:cx + 3] = (0.92, 0.96, 0.98)
    yy, xx = np.ogrid[:H, :W]
    for r in (90, 175):
        ring = np.abs(np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) - r) < 4.0
        img[ring] = (0.94, 0.78, 0.14)
    # Depth ruler on both sides (1.5M / 1.0M / 0.5M from bottom)
    for frac, lbl in [(0.16, "1.5M"), (0.44, "1.0M"), (0.72, "0.5M")]:
        ry = int(H * frac)
        img[ry - 4:ry + 4, 24:110] = (0.96, 0.80, 0.10)
        img[ry - 4:ry + 4, W - 110:W - 24] = (0.96, 0.80, 0.10)
        _draw_text(img, lbl, 118, ry - 14, 4, (0.94, 0.97, 0.99))
    return ec.make_gltf_pbr("Atolye_TankBackGrid", img, roughness=0.20, coat=0.45)


def _make_qgc_screen(variant=0):
    W, H = 1024, 576
    img = np.zeros((H, W, 3), dtype=np.float32)
    img[:, :] = (0.04, 0.06, 0.09)
    # Top status bar
    img[0:48, :] = (0.07, 0.11, 0.16)
    img[46:50, :] = (0.14, 0.72, 0.88)
    _draw_text(img, "ARDUSUB QGC - ROVLAB" if variant == 0 else "SONAR + TELEMETRY", 24, 12, 3, (0.86, 0.96, 1.0))
    _draw_text(img, "ARMED", W - 150, 12, 3, (0.24, 0.96, 0.48))
    yy, xx = np.ogrid[:H, :W]
    if variant == 0:
        # Left live attitude / artificial horizon circle
        cx, cy, r = 290, 310, 185
        d = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
        sky = (d < r) & (yy < cy - 10)
        gnd = (d < r) & (yy >= cy - 10)
        img[sky] = (0.08, 0.30, 0.48)
        img[gnd] = (0.12, 0.22, 0.16)
        ring = np.abs(d - r) < 4
        img[ring] = (0.20, 0.86, 0.96)
        img[cy - 12:cy - 8, cx - 120:cx + 120] = (0.96, 0.96, 0.98)
        img[cy - 14:cy - 6, cx - 18:cx + 18] = (0.98, 0.76, 0.10)
        # Right telemetry cards
        for i, (lbl, val, col) in enumerate([
            ("DEPTH", "1.42M", (0.22, 0.88, 0.98)),
            ("HEAD", "358", (0.96, 0.82, 0.18)),
            ("BATT", "16.4V", (0.24, 0.96, 0.48)),
            ("TEMP", "19.2C", (0.98, 0.56, 0.16)),
        ]):
            by = 90 + i * 112
            img[by:by + 92, 540:980] = (0.07, 0.10, 0.14)
            img[by:by + 92, 540:550] = col
            _draw_text(img, lbl, 570, by + 16, 3, (0.62, 0.74, 0.82))
            _draw_text(img, val, 570, by + 48, 5, col)
    else:
        # Ping360 polar sonar sweep display + thruster PWM bars
        cx, cy, r = 300, 320, 210
        d = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
        ang = np.arctan2(yy - cy, xx - cx)
        img[d < r] = (0.03, 0.11, 0.14)
        for rr in (70, 140, 210):
            img[np.abs(d - rr) < 2.5] = (0.14, 0.58, 0.66)
        sweep = (d < r) & (ang > -1.1) & (ang < -0.55)
        img[sweep] = (0.10, 0.64, 0.54)
        echo = ((xx - 375) ** 2 + (yy - 210) ** 2 < 320) | ((xx - 210) ** 2 + (yy - 360) ** 2 < 240)
        img[echo] = (0.98, 0.84, 0.18)
        img[cy - 1:cy + 1, cx - r:cx + r] = (0.16, 0.56, 0.64)
        img[cy - r:cy + r, cx - 1:cx + 1] = (0.16, 0.56, 0.64)
        # Thruster bars
        for ti in range(6):
            bx = 590 + ti * 64
            bh = 120 + int(95 * math.sin(ti * 1.1 + 0.4))
            img[160:440, bx:bx + 38] = (0.09, 0.13, 0.18)
            img[440 - bh:440, bx + 4:bx + 34] = (0.18, 0.88, 0.68)
            _draw_text(img, f"M{ti + 1}", bx + 2, 456, 2, (0.76, 0.86, 0.94))
    return _make_emissive_tex_mat(f"Atolye_QGC_{variant}", img, 1.65)


def _make_scope_screen():
    W, H = 512, 320
    img = np.zeros((H, W, 3), dtype=np.float32)
    img[:, :] = (0.03, 0.06, 0.07)
    for x in range(0, W, 48):
        img[:, x:x + 2] = (0.08, 0.22, 0.22)
    for y in range(0, H, 40):
        img[y:y + 2, :] = (0.08, 0.22, 0.22)
    xs = np.arange(W)
    y1 = np.clip((110 + 52 * np.sin(xs * 0.045)).astype(np.int32), 2, H - 3)
    y2 = np.clip((210 + 44 * np.sign(np.sin(xs * 0.032))).astype(np.int32), 2, H - 3)
    for dx in (-1, 0, 1):
        img[np.clip(y1 + dx, 0, H - 1), xs] = (0.20, 0.98, 0.48)
        img[np.clip(y2 + dx, 0, H - 1), xs] = (0.20, 0.86, 1.0)
    return _make_emissive_tex_mat("Atolye_ScopeScreen", img, 1.55)


def _make_scale_lcd():
    W, H = 512, 192
    img = np.zeros((H, W, 3), dtype=np.float32)
    img[:, :] = (0.08, 0.26, 0.24)
    img[10:H - 10, 10:W - 10] = (0.12, 0.34, 0.30)
    _draw_text(img, "12.480 KG", 52, 58, 7, (0.72, 1.0, 0.90))
    _draw_text(img, "TARE READY", 22, 146, 3, (0.48, 0.90, 0.82))
    return _make_emissive_tex_mat("Atolye_ScaleLCD", img, 1.40)


def _make_whiteboard():
    W, H = 1024, 512
    img = np.ones((H, W, 3), dtype=np.float32) * 0.86
    for x in range(0, W, 64):
        img[:, x:x + 1] = 0.78
    for y in range(0, H, 64):
        img[y:y + 1, :] = 0.78
    _draw_text(img, "ROV HYDROSTATIC BALANCE", 44, 28, 4, (0.10, 0.16, 0.26))
    # Simple ROV box sketch
    img[160:170, 160:460] = (0.14, 0.22, 0.34)
    img[330:340, 160:460] = (0.14, 0.22, 0.34)
    img[160:340, 160:170] = (0.14, 0.22, 0.34)
    img[160:340, 450:460] = (0.14, 0.22, 0.34)
    # Buoyancy arrow (up, blue) & CG arrow (down, red)
    img[105:220, 305:315] = (0.12, 0.44, 0.84)
    img[270:410, 305:315] = (0.84, 0.16, 0.16)
    _draw_text(img, "CB +1.4N", 340, 118, 3, (0.12, 0.44, 0.84))
    _draw_text(img, "CG", 340, 378, 3, (0.84, 0.16, 0.16))
    _draw_text(img, "TRIM: 0.20KG X 4", 540, 190, 3, (0.12, 0.18, 0.24))
    _draw_text(img, "FOAM: 220 KG/M3", 540, 260, 3, (0.12, 0.18, 0.24))
    _draw_text(img, "TANK: 998 KG/M3", 540, 330, 3, (0.10, 0.46, 0.56))
    return ec.make_gltf_pbr("Atolye_Whiteboard", img, roughness=0.22, coat=0.55)


def _make_emissive_tex_mat(name, img_arr, strength=1.5):
    mat = ec.make_gltf_pbr(name, img_arr, roughness=0.14)
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED')
    tex = next(n for n in nt.nodes if n.type == 'TEX_IMAGE')
    nt.links.new(tex.outputs['Color'], bsdf.inputs['Emission Color'])
    bsdf.inputs['Emission Strength'].default_value = float(strength)
    return mat


def _add_panel_decal(name, pos_g, rot_deg_g, width, height, mat, col, parent=None):
    """Upright quad facing local Godot +Z (un-mirrored L-to-R text when viewed from +Z!)."""
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    hw, hh = width * 0.5, height * 0.5
    # Godot (-hw,-hh,0), (+hw,-hh,0), (+hw,+hh,0), (-hw,+hh,0) -> Blender (x, 0, y)
    corners = [
        ((-hw, 0.0, -hh), (0.0, 0.0)),
        (( hw, 0.0, -hh), (1.0, 0.0)),
        (( hw, 0.0,  hh), (1.0, 1.0)),
        ((-hw, 0.0,  hh), (0.0, 1.0)),
    ]
    verts = [bm.verts.new(c) for c, _ in corners]
    f = bm.faces.new(verts)
    for loop, (_, uv) in zip(f.loops, corners):
        loop[uv_layer].uv = uv
    obj = ec.finalize_bmesh(name, bm, mat, col, parent, pos_g, rot_deg_g,
                            smooth=False, auto_uv=False, cast_shadow=False)
    # Guarantee normal points along local Blender -Y (Godot +Z)
    if obj.data.polygons and obj.data.polygons[0].normal.y > 0.0:
        obj.data.flip_normals()
        obj.data.update()
    return obj


# ---------------------------------------------------------------------------
# Architectural Shell, Steel I-Beams, Gantry Crane & Overhead Softboxes
# ---------------------------------------------------------------------------
def _add_ibeam_col(name, x, z, h, mats, col, root):
    """Real flanged steel H/I column seated with bolted baseplate on y=0."""
    mat = mats["steel_anthracite"]
    ec.add_box(f"{name}_Base", (0.36, 0.03, 0.36), (x, 0.015, z), mat, col, root)
    ec.add_box(f"{name}_Web", (0.025, h, 0.18), (x, h * 0.5, z), mat, col, root)
    ec.add_box(f"{name}_FlA", (0.20, h, 0.026), (x, h * 0.5, z - 0.095), mat, col, root)
    ec.add_box(f"{name}_FlB", (0.20, h, 0.026), (x, h * 0.5, z + 0.095), mat, col, root)
    for sx in (-0.13, 0.13):
        for sz in (-0.13, 0.13):
            ec.add_cyl(f"{name}_Bolt_{sx:+.2f}_{sz:+.2f}", 0.014, 0.014, 0.024,
                       (x + sx, 0.038, z + sz), mats["steel_stainless"], col, root, segs=6)


def _add_floor_stripe(name, sx, sz, x, z, mat, col, root):
    ec.add_box(name, (sx, 0.006, sz), (x, 0.003, z), mat, col, root, uv_scale=1.2, cast_shadow=False)


def build_shell_and_structure(mats, col, root):
    # Epoxy concrete floor + structural sub-slab
    ec.add_box("Floor_Epoxy", (HALL_W, 0.16, HALL_D), (0.0, -0.08, 0.0),
               mats["epoxy_floor"], col, root, uv_scale=0.35)

    # Central bench safety bay perimeter markings (3.4 x 2.8 m)
    bw, bd, sw = 1.70, 1.40, 0.09
    _add_floor_stripe("FloorLine_BenchN", bw * 2 + sw, sw, 0.0, -bd, mats["hazard_stripe"], col, root)
    _add_floor_stripe("FloorLine_BenchS", bw * 2 + sw, sw, 0.0, bd, mats["hazard_stripe"], col, root)
    _add_floor_stripe("FloorLine_BenchW", sw, bd * 2, -bw, 0.0, mats["hazard_stripe"], col, root)
    _add_floor_stripe("FloorLine_BenchE", sw, bd * 2, bw, 0.0, mats["hazard_stripe"], col, root)
    # Test tank splash zone border
    _add_floor_stripe("FloorLine_TankF", 3.6, 0.09, 0.0, -2.18, mats["crane_yellow"], col, root)
    _add_floor_stripe("FloorLine_TankW", 0.09, 2.75, -1.80, -3.55, mats["crane_yellow"], col, root)
    _add_floor_stripe("FloorLine_TankE", 0.09, 2.75, 1.80, -3.55, mats["crane_yellow"], col, root)
    # Subtle walkway side guides
    _add_floor_stripe("FloorLine_WalkW", 0.06, 8.6, -2.55, 0.2, mats["crane_yellow"], col, root)
    _add_floor_stripe("FloorLine_WalkE", 0.06, 8.6, 2.55, 0.2, mats["crane_yellow"], col, root)

    # Recessed stainless drainage trench grate in front of test tank (z = -2.42)
    ec.add_box("Drain_TrenchRim", (3.20, 0.014, 0.26), (0.0, 0.005, -2.44), mats["steel_anthracite"], col, root, bevel=0.003)
    ec.add_box("Drain_TrenchVoid", (3.08, 0.016, 0.18), (0.0, 0.0055, -2.44), mats["rubber_mat"], col, root)
    for gi in range(28):
        gx = -1.48 + gi * 0.11
        ec.add_box(f"Drain_Bar_{gi}", (0.025, 0.018, 0.19), (gx, 0.007, -2.44),
                   mats["steel_stainless"], col, root)

    # 4 closed walls: lower dado (0..1.35 m) + safety bumper + upper acoustic fluted panel (1.35..5.2 m)
    wt = 0.22
    dado_h = 1.35
    up_h = HALL_H - dado_h
    up_y = dado_h + up_h * 0.5
    wall_defs = [
        ("North", (HALL_W + wt * 2, 1.0, wt), (0.0, 0.0, -HZ - wt * 0.5), (0.0, 0.0, -HZ + 0.02), (HALL_W, 0.09, 0.03)),
        ("South", (HALL_W + wt * 2, 1.0, wt), (0.0, 0.0, HZ + wt * 0.5), (0.0, 0.0, HZ - 0.02), (HALL_W, 0.09, 0.03)),
        ("West", (wt, 1.0, HALL_D), (-HX - wt * 0.5, 0.0, 0.0), (-HX + 0.02, 0.0, 0.0), (0.03, 0.09, HALL_D)),
        ("East", (wt, 1.0, HALL_D), (HX + wt * 0.5, 0.0, 0.0), (HX - 0.02, 0.0, 0.0), (0.03, 0.09, HALL_D)),
    ]
    for wname, (sx, _, sz), (px, _, pz), (bx, _, bz), bsz in wall_defs:
        ec.add_box(f"Wall_{wname}_Kick", (sx, 0.14, sz), (px, 0.07, pz), mats["steel_anthracite"], col, root, uv_scale=0.5)
        ec.add_box(f"Wall_{wname}_Dado", (sx, dado_h - 0.14, sz), (px, 0.14 + (dado_h - 0.14) * 0.5, pz),
                   mats["wall_dado"], col, root, uv_scale=0.4)
        ec.add_box(f"Wall_{wname}_Upper", (sx, up_h, sz), (px, up_y, pz),
                   mats["acoustic_wall"], col, root, uv_scale=0.45)
        ec.add_box(f"Wall_{wname}_Stripe", bsz, (bx, dado_h, bz), mats["crane_yellow"], col, root)

    # Ceiling corrugated steel deck
    ec.add_box("Ceiling_Deck", (HALL_W + wt * 2, 0.16, HALL_D + wt * 2),
               (0.0, HALL_H + 0.08, 0.0), mats["ceiling_deck"], col, root, uv_scale=0.35)

    # South wall large roll-up hangar bay door + safety bollards
    ec.add_box("BayDoor_Panel", (4.6, 3.6, 0.09), (0.0, 1.82, HZ - 0.06), mats["rollup_door"], col, root, uv_scale=0.4)
    for sx in (-2.38, 2.38):
        ec.add_box(f"BayDoor_Jamb_{sx:+.1f}", (0.16, 3.72, 0.22), (sx, 1.86, HZ - 0.08),
                   mats["steel_anthracite"], col, root, bevel=0.01)
        ec.add_cyl(f"Bollard_{sx:+.1f}", 0.085, 0.085, 0.88, (sx * 1.07, 0.44, HZ - 0.55),
                   mats["crane_yellow"], col, root, segs=16, bevel=0.01)
        ec.add_cyl(f"BollardBand_{sx:+.1f}", 0.088, 0.088, 0.14, (sx * 1.07, 0.72, HZ - 0.55),
                   mats["plastic_dark"], col, root, segs=16)
    ec.add_box("BayDoor_Header", (5.05, 0.28, 0.30), (0.0, 3.70, HZ - 0.12), mats["hazard_stripe"], col, root, uv_scale=0.6)

    # North wall illuminated ROVLab Test Bay sign centered above test tank (faces +Z, clear of softboxes)
    ec.add_box("SignBay_Frame", (3.68, 0.64, 0.08), (0.0, 2.76, -HZ + 0.06), mats["steel_anthracite"], col, root, bevel=0.012)
    _add_panel_decal("SignBay_Face", (0.0, 2.76, -HZ + 0.105), (0, 0, 0), 3.52, 0.54, mats["sign_bay"], col, root)

    # High clerestory frosted daylight window strips on West & East walls
    for side, wx, nx in [("W", -HX + 0.04, 1), ("E", HX - 0.04, -1)]:
        for zi, wz in enumerate((-3.2, -1.2, 0.8, 2.8)):
            ec.add_box(f"Clerestory_Frame_{side}_{zi}", (0.08, 0.68, 1.56), (wx, 4.30, wz),
                       mats["steel_anthracite"], col, root, bevel=0.008)
            ec.add_box(f"Clerestory_Pane_{side}_{zi}", (0.05, 0.56, 1.44), (wx + nx * 0.025, 4.30, wz),
                       mats["window_frosted"], col, root, cast_shadow=False)

    # 6 pairs of steel I-beam columns + overhead trusses
    beam_zs = (-4.65, -2.79, -0.93, 0.93, 2.79, 4.65)
    for bi, bz in enumerate(beam_zs):
        _add_ibeam_col(f"Col_W_{bi}", -HX + 0.18, bz, HALL_H, mats, col, root)
        _add_ibeam_col(f"Col_E_{bi}", HX - 0.18, bz, HALL_H, mats, col, root)
        # Overhead roof truss (top chord, bottom chord, vertical/diagonal lacing)
        ec.add_box(f"TrussTop_{bi}", (HALL_W - 0.4, 0.14, 0.16), (0.0, 5.04, bz), mats["steel_anthracite"], col, root)
        ec.add_box(f"TrussBot_{bi}", (HALL_W - 0.4, 0.12, 0.16), (0.0, 4.64, bz), mats["steel_anthracite"], col, root)
        for ti in range(9):
            tx0 = -6.0 + ti * 1.5
            ec.add_strut(f"TrussV_{bi}_{ti}", (tx0, 4.64, bz), (tx0, 5.04, bz), 0.026, mats["steel_anthracite"], col, root, segs=8)
            if ti < 8:
                p0 = (tx0, 4.64, bz) if ti % 2 == 0 else (tx0, 5.04, bz)
                p1 = (tx0 + 1.5, 5.04, bz) if ti % 2 == 0 else (tx0 + 1.5, 4.64, bz)
                ec.add_strut(f"TrussD_{bi}_{ti}", p0, p1, 0.024, mats["steel_anthracite"], col, root, segs=8)

    # Cable trays running along West & East walls (y = 3.15)
    for side, cx in [("W", -HX + 0.34), ("E", HX - 0.34)]:
        ec.add_box(f"CableTray_{side}", (0.28, 0.05, HALL_D - 0.6), (cx, 3.15, 0.0), mats["steel_stainless"], col, root)
        for bi, bz in enumerate(beam_zs):
            ec.add_box(f"CableTrayBrk_{side}_{bi}", (0.34, 0.04, 0.06), (cx, 3.11, bz), mats["steel_anthracite"], col, root)


def build_gantry_crane(mats, col, root):
    """Yellow Overhead Bridge Crane (GantryCrane) + TestTank Monorail Rail Extension."""
    crane = ec.add_empty("GantryCrane", (0.0, 4.18, -1.65), col, root, size=0.45)

    # Longitudinal steel runway girders along West & East walls (supporting bridge crane)
    for side, rx in [("W", -HX + 0.42), ("E", HX - 0.42)]:
        ec.add_box(f"CraneRunway_Beam_{side}", (0.24, 0.28, HALL_D - 0.5), (rx, 3.92, 0.0),
                   mats["steel_anthracite"], col, root, bevel=0.008)
        ec.add_box(f"CraneRunway_Rail_{side}", (0.08, 0.06, HALL_D - 0.5), (rx, 4.09, 0.0),
                   mats["steel_stainless"], col, root)
        for bi, bz in enumerate((-4.65, -2.79, -0.93, 0.93, 2.79, 4.65)):
            ec.add_box(f"CraneCorbel_{side}_{bi}", (0.32, 0.26, 0.16), (rx - (0.14 if side == "W" else -0.14), 3.66, bz),
                       mats["steel_anthracite"], col, root, bevel=0.008)

    # Bridge twin safety-yellow box girders (spanning X = -6.58..+6.58 at z = -1.65)
    cz = -1.65
    for gz in (-0.34, 0.34):
        ec.add_box(f"Gantry_Girder_{gz:+.2f}", (HALL_W - 0.88, 0.36, 0.18), (0.0, 4.38, cz + gz),
                   mats["crane_yellow"], col, crane, bevel=0.012, uv_scale=0.6)
        ec.add_box(f"Gantry_Stripe_{gz:+.2f}", (HALL_W - 1.2, 0.08, 0.195), (0.0, 4.28, cz + gz),
                   mats["hazard_stripe"], col, crane, uv_scale=1.2)
    # End trucks with flanged wheels riding on runway rails
    for side, ex in [("W", -HX + 0.42), ("E", HX - 0.42)]:
        ec.add_box(f"Gantry_EndTruck_{side}", (0.28, 0.26, 1.38), (ex, 4.24, cz),
                   mats["crane_yellow"], col, crane, bevel=0.012)
        for wz in (-0.48, 0.48):
            ec.add_cyl(f"Gantry_Wheel_{side}_{wz:+.2f}", 0.11, 0.11, 0.12, (ex, 4.18, cz + wz),
                       mats["steel_stainless"], col, crane, rot_deg_g=(0, 0, 90), segs=18)

    # Central hoist trolley + drum + cables + yellow snatch block & steel hook
    ec.add_box("Gantry_TrolleyFrame", (0.78, 0.24, 0.92), (0.0, 4.12, cz), mats["steel_anthracite"], col, crane, bevel=0.01)
    ec.add_cyl("Gantry_HoistDrum", 0.13, 0.13, 0.44, (0.0, 4.02, cz), mats["steel_stainless"], col, crane, rot_deg_g=(0, 0, 90), segs=20)
    ec.add_cyl("Gantry_Motor", 0.11, 0.11, 0.28, (0.38, 4.02, cz), mats["accent_blue"], col, crane, rot_deg_g=(0, 0, 90), segs=16)
    for sx in (-0.09, 0.09):
        ec.add_strut(f"Gantry_Cable_{sx:+.2f}", (sx, 3.96, cz), (sx, 3.16, cz), 0.010, mats["steel_stainless"], col, crane, segs=8)
    ec.add_box("Gantry_HookBlock", (0.26, 0.24, 0.13), (0.0, 3.06, cz), mats["hazard_stripe"], col, crane, bevel=0.016, uv_scale=1.6)
    ec.add_cyl("Gantry_HookStem", 0.022, 0.022, 0.10, (0.0, 2.90, cz), mats["steel_stainless"], col, crane, segs=12)
    ec.add_spoked_valve("Gantry_HookEye", (0.0, 2.80, cz), 0.068, mats["steel_stainless"], col, crane, rot_deg_g=(0, 0, 0), spokes=0)

    # Dedicated monorail I-beam extension directly over Station_TestTank (z = -4.65 .. +0.65)
    ec.add_box("TankMonorail_Web", (0.04, 0.22, 5.30), (0.0, 3.74, -2.0), mats["crane_yellow"], col, root)
    ec.add_box("TankMonorail_BotFl", (0.18, 0.032, 5.30), (0.0, 3.63, -2.0), mats["crane_yellow"], col, root, bevel=0.004)
    ec.add_box("TankMonorail_TopFl", (0.18, 0.032, 5.30), (0.0, 3.85, -2.0), mats["steel_anthracite"], col, root, bevel=0.004)
    for hz in (-4.4, -2.79, -0.93, 0.50):
        ec.add_strut(f"TankMonorail_Hanger_{hz:.2f}", (0.0, 3.86, hz), (0.0, 4.64, hz), 0.028, mats["steel_anthracite"], col, root, segs=8)
    # Mini electric trolley parked directly over TestTank
    ec.add_box("TankHoist_Trolley", (0.34, 0.20, 0.42), (0.0, 3.52, -3.80), mats["steel_anthracite"], col, root, bevel=0.008)
    ec.add_strut("TankHoist_Cable", (0.0, 3.42, -3.80), (0.0, 2.66, -3.80), 0.010, mats["steel_stainless"], col, root, segs=8)
    ec.add_box("TankHoist_Block", (0.16, 0.16, 0.10), (0.0, 2.58, -3.80), mats["hazard_stripe"], col, root, bevel=0.012, uv_scale=1.8)


def build_overhead_lighting_fixtures(mats, col, root):
    """Physical LED softbox frames & high-bay fixtures (housing mesh + emissive lens)."""
    # Twin hero angled LED softbox panels flanking Station_MainBench (keeps central monorail & SignBay clear!)
    for side, sx, roll in [("L", -1.24, 22.0), ("R", 1.24, -22.0)]:
        ec.add_box(f"Softbox_Body_{side}", (0.82, 0.10, 1.78), (sx, 3.26, 0.0),
                   mats["steel_anthracite"], col, root, rot_deg_g=(0, 0, roll), bevel=0.012)
        ec.add_box(f"Softbox_Lens_{side}", (0.72, 0.03, 1.66), (sx + (-0.022 if side == "L" else 0.022), 3.205, 0.0),
                   mats["led_softbox"], col, root, rot_deg_g=(0, 0, roll))
        for hz in (-0.70, 0.70):
            ec.add_strut(f"Softbox_Rod_{side}_{hz:+.2f}", (sx, 3.31, hz), (sx, 4.64, hz),
                         0.014, mats["steel_stainless"], col, root, segs=8)

    # 6 high-bay industrial linear LED fixtures
    for xi, lx in enumerate((-3.8, 3.8)):
        for zi, lz in enumerate((-3.1, 0.0, 3.0)):
            ec.add_box(f"HighBay_Body_{xi}_{zi}", (0.48, 0.09, 1.56), (lx, 4.56, lz),
                       mats["steel_anthracite"], col, root, bevel=0.01)
            ec.add_box(f"HighBay_Lens_{xi}_{zi}", (0.36, 0.03, 1.44), (lx, 4.505, lz),
                       mats["led_softbox"], col, root)
            for hz in (-0.62, 0.62):
                ec.add_strut(f"HighBay_Rod_{xi}_{zi}_{hz:+.2f}", (lx, 4.61, lz + hz), (lx, 5.04, lz + hz),
                             0.010, mats["steel_stainless"], col, root, segs=6)


# ---------------------------------------------------------------------------
# Station 1: Station_MainBench (ROV_MountOrigin @ (0.0, 0.85, 0.0))
# ---------------------------------------------------------------------------
def build_station_main_bench(mats, col, root):
    st = ec.add_empty("Station_MainBench", (0.0, 0.0, 0.0), col, root, size=0.40)
    ec.add_empty("ROV_MountOrigin", (0.0, 0.85, 0.0), col, st, size=0.28)

    # Extruded aluminum frame (1.44 x 0.96 m footprint, top deck y = 0.78, rotary turntable rubber mat top y = 0.85!)
    fx, fz = 0.66, 0.44
    for sx in (-fx, fx):
        for sz in (-fz, fz):
            # Vertical extruded aluminum leg (y = 0.14 .. 0.76)
            ec.add_box(f"MB_Leg_{sx:+.2f}_{sz:+.2f}", (0.065, 0.62, 0.065), (sx, 0.45, sz),
                       mats["alu_extrusion"], col, st, bevel=0.005)
            # Locking swivel caster wheel touching y = 0.0
            ec.add_box(f"MB_CasterPlate_{sx:+.2f}_{sz:+.2f}", (0.10, 0.018, 0.10), (sx, 0.132, sz),
                       mats["steel_anthracite"], col, st)
            ec.add_cyl(f"MB_Wheel_{sx:+.2f}_{sz:+.2f}", 0.058, 0.058, 0.038, (sx, 0.058, sz),
                       mats["rubber_mat"], col, st, rot_deg_g=(0, 0, 90), segs=18)
            ec.add_cyl(f"MB_WheelHub_{sx:+.2f}_{sz:+.2f}", 0.026, 0.026, 0.044, (sx, 0.058, sz),
                       mats["accent_red"], col, st, rot_deg_g=(0, 0, 90), segs=12)
            # Yellow leveling foot pad beside corner
            ec.add_cyl(f"MB_LevelFoot_{sx:+.2f}_{sz:+.2f}", 0.036, 0.026, 0.032, (sx * 0.82, 0.016, sz * 0.82),
                       mats["crane_yellow"], col, st, segs=14)
            ec.add_cyl(f"MB_LevelBolt_{sx:+.2f}_{sz:+.2f}", 0.012, 0.012, 0.12, (sx * 0.82, 0.08, sz * 0.82),
                       mats["steel_stainless"], col, st, segs=10)

    # Perimeter rails (bottom shelf y = 0.24, upper frame y = 0.75)
    for ry, tag in ((0.24, "Bot"), (0.75, "Top")):
        for sz in (-fz, fz):
            ec.add_box(f"MB_RailX_{tag}_{sz:+.2f}", (fx * 2 + 0.06, 0.055, 0.055), (0.0, ry, sz),
                       mats["alu_extrusion"], col, st)
        for sx in (-fx, fx):
            ec.add_box(f"MB_RailZ_{tag}_{sx:+.2f}", (0.055, 0.055, fz * 2), (sx, ry, 0.0),
                       mats["alu_extrusion"], col, st)

    # Bottom utility shelf + waterproof orange Pelican case + spare blue tote
    ec.add_box("MB_BotShelf", (1.28, 0.028, 0.84), (0.0, 0.275, 0.0), mats["steel_anthracite"], col, st, bevel=0.004)
    ec.add_box("MB_PelicanCase", (0.56, 0.21, 0.42), (-0.28, 0.395, 0.04), mats["accent_orange"], col, st, rot_deg_g=(0, 8, 0), bevel=0.018)
    ec.add_box("MB_PelicanLatch_0", (0.05, 0.07, 0.03), (-0.42, 0.42, 0.25), mats["plastic_dark"], col, st, rot_deg_g=(0, 8, 0))
    ec.add_box("MB_PelicanLatch_1", (0.05, 0.07, 0.03), (-0.14, 0.42, 0.21), mats["plastic_dark"], col, st, rot_deg_g=(0, 8, 0))
    ec.add_box("MB_SpareTote", (0.44, 0.19, 0.34), (0.34, 0.385, -0.04), mats["accent_blue"], col, st, rot_deg_g=(0, -6, 0), bevel=0.012)
    ec.add_box("MB_SpareToteLid", (0.46, 0.032, 0.36), (0.34, 0.495, -0.04), mats["plastic_dark"], col, st, rot_deg_g=(0, -6, 0), bevel=0.006)

    # Main top deck plate (top at y = 0.79) + yellow corner accent strips
    ec.add_box("MB_TopDeck", (1.44, 0.032, 0.98), (0.0, 0.774, 0.0), mats["steel_anthracite"], col, st, bevel=0.006)
    for sz in (-0.492, 0.492):
        ec.add_box(f"MB_EdgeTrim_{sz:+.2f}", (1.44, 0.018, 0.014), (0.0, 0.774, sz), mats["crane_yellow"], col, st)

    # Central rotating & lockable aluminum turntable pedestal (mat top sits EXACTLY at y = 0.850!)
    ec.add_cyl("MB_RotaryBase", 0.34, 0.35, 0.022, (0.0, 0.801, 0.0), mats["steel_anthracite"], col, st, segs=36, bevel=0.003)
    ec.add_cyl("MB_RotaryRing", 0.365, 0.365, 0.016, (0.0, 0.818, 0.0), mats["accent_red"], col, st, segs=36, bevel=0.003)
    ec.add_cyl("MB_RotaryPlate", 0.345, 0.345, 0.020, (0.0, 0.830, 0.0), mats["alu_extrusion"], col, st, segs=36, bevel=0.004)
    # Ribbed non-slip EPDM rubber mat — exact top at y = 0.850 m!
    ec.add_cyl("MB_RubberMat", 0.315, 0.315, 0.010, (0.0, 0.845, 0.0), mats["rubber_mat"], col, st, segs=36, bevel=0.002)
    # Stainless lock-pin indexing lever positioned on the front edge (clear of both side trays)
    ec.add_cyl("MB_LockBracket", 0.028, 0.028, 0.048, (0.14, 0.812, -0.37), mats["steel_anthracite"], col, st, segs=12)
    ec.add_strut("MB_LockPin", (0.14, 0.812, -0.36), (0.16, 0.820, -0.43), 0.010, mats["steel_stainless"], col, st, segs=10)
    ec.add_strut("MB_LockKnob", (0.16, 0.820, -0.43), (0.170, 0.823, -0.462), 0.020, mats["accent_red"], col, st, segs=14, r1=0.022)

    # Twin side stainless magnetic tool trays + small precision tools
    for sx, side in ((-0.54, "L"), (0.54, "R")):
        ec.add_box(f"MB_TrayBase_{side}", (0.28, 0.016, 0.56), (sx, 0.798, 0.04), mats["steel_stainless"], col, st)
        for rx in (-0.135, 0.135):
            ec.add_box(f"MB_TrayRimX_{side}_{rx:+.2f}", (0.012, 0.032, 0.56), (sx + rx, 0.814, 0.04), mats["steel_stainless"], col, st)
        for rz in (-0.275, 0.275):
            ec.add_box(f"MB_TrayRimZ_{side}_{rz:+.2f}", (0.28, 0.032, 0.012), (sx, 0.814, 0.04 + rz), mats["steel_stainless"], col, st)
    # Wrenches & hex drivers resting cleanly in left tray
    for wi, wz in enumerate((-0.12, -0.04, 0.04)):
        ec.add_box(f"MB_Wrench_{wi}", (0.18 - wi * 0.025, 0.007, 0.018), (-0.54, 0.812, wz),
                   mats["steel_stainless"], col, st, rot_deg_g=(0, 8 * (wi - 1), 0))
    # Spare Viton O-rings lying flat & coaxial socket driver resting in right tray
    for oi, (ox, oz) in enumerate([(0.50, -0.10), (0.57, -0.02)]):
        ec.add_spoked_valve(f"MB_ORing_{oi}", (ox, 0.810, oz), 0.030, mats["accent_orange"], col, st, rot_deg_g=(0, 0, 0), spokes=0)
    ec.add_strut("MB_DriverHandle", (0.535, 0.820, 0.075), (0.557, 0.820, 0.182), 0.014, mats["accent_red"], col, st, segs=12, r1=0.016)
    ec.add_strut("MB_DriverShaft", (0.557, 0.820, 0.182), (0.579, 0.820, 0.289), 0.004, mats["steel_stainless"], col, st, segs=8)


# ---------------------------------------------------------------------------
# Station 2: Station_ToolRack @ (-3.6, 1.40, -1.8) + 7 Exact RackSlot_* Empties
# ---------------------------------------------------------------------------
def build_station_tool_rack(mats, col, root):
    rx, rz = -3.6, -1.8
    st = ec.add_empty("Station_ToolRack", (rx, 1.40, rz), col, root, size=0.35)

    # Heavy double-bay steel gondola rack (2.60 m along Z, facing +X toward Station_MainBench!)
    hw = 1.30
    for sz in (-hw, 0.0, hw):
        ec.add_box(f"TR_Post_{sz:+.2f}", (0.068, 2.28, 0.068), (rx - 0.18, 1.14, rz + sz),
                   mats["steel_anthracite"], col, st, bevel=0.006)
        ec.add_box(f"TR_Foot_{sz:+.2f}", (0.64, 0.055, 0.10), (rx + 0.04, 0.0275, rz + sz),
                   mats["steel_anthracite"], col, st, bevel=0.006)
        ec.add_box(f"TR_FootCap_{sz:+.2f}", (0.08, 0.062, 0.11), (rx + 0.34, 0.031, rz + sz),
                   mats["crane_yellow"], col, st)

    # Lower steel drawer cabinet (y = 0.06 .. 0.48)
    ec.add_box("TR_Cabinet", (0.56, 0.42, 2.54), (rx + 0.06, 0.27, rz), mats["steel_anthracite"], col, st, bevel=0.008)
    for bi in range(4):
        dz = rz - 0.94 + bi * 0.62
        for dy in (0.16, 0.34):
            ec.add_box(f"TR_Drawer_{bi}_{dy:.2f}", (0.024, 0.15, 0.56), (rx + 0.348, dy, dz),
                       mats["accent_blue"] if dy < 0.2 else mats["steel_anthracite"], col, st)
            ec.add_box(f"TR_Pull_{bi}_{dy:.2f}", (0.022, 0.018, 0.22), (rx + 0.368, dy + 0.02, dz),
                       mats["steel_stainless"], col, st)

    # Perforated steel pegboard back panel (1K tileable circular hole grid, facing +X!)
    ec.add_box("TR_Pegboard", (0.04, 1.56, 2.54), (rx - 0.14, 1.32, rz),
               mats["pegboard"], col, st, uv_scale=1.15)
    # 3 cantilevered display shelves (y = 0.48, 0.94, 1.54)
    for si, sy in enumerate((0.48, 0.94, 1.54)):
        ec.add_box(f"TR_Shelf_{si}", (0.48, 0.032, 2.52), (rx + 0.10, sy, rz),
                   mats["steel_anthracite"], col, st, bevel=0.004)
        ec.add_box(f"TR_ShelfEdge_{si}", (0.016, 0.032, 2.52), (rx + 0.345, sy, rz),
                   mats["crane_yellow"], col, st)
        for sz in (-hw + 0.04, 0.0, hw - 0.04):
            ec.add_strut(f"TR_ShelfBrace_{si}_{sz:+.2f}", (rx - 0.12, sy - 0.14, rz + sz),
                         (rx + 0.26, sy - 0.01, rz + sz), 0.014, mats["steel_anthracite"], col, st, segs=8)

    # Overhead canopy + illuminated task bar + sign (faces +X)
    ec.add_box("TR_Canopy", (0.58, 0.08, 2.66), (rx + 0.10, 2.24, rz), mats["steel_anthracite"], col, st, bevel=0.008)
    ec.add_box("TR_TaskLED", (0.09, 0.025, 2.30), (rx + 0.28, 2.19, rz), mats["led_warm_task"], col, st)
    _add_panel_decal("TR_SignFace", (rx + 0.398, 2.24, rz), (0, 90, 0), 2.15, 0.22, mats["sign_rack"], col, st)

    # Decorative static bins / spray cans parked cleanly on bottom shelf (y = 0.496, zero interference with slots!)
    for bi, (dz, mk) in enumerate([(-0.98, "accent_orange"), (-0.52, "accent_blue"), (0.02, "accent_red"), (0.52, "accent_blue"), (0.98, "accent_orange")]):
        ec.add_box(f"TR_Bin_{bi}", (0.30, 0.18, 0.34), (rx + 0.12, 0.59, rz + dz), mats[mk], col, st, bevel=0.01)

    # 7 MANDATORY Godot RackSlot_* Empties (facing +X -> rot_deg_g=(0, -90, 0)) with physical CNC cradle brackets!
    rack_slots = [
        ("RackSlot_HeavyArm", (rx + 0.08, 0.98, rz - 0.78), 0.46),
        ("RackSlot_LiftBag",  (rx + 0.08, 0.98, rz + 0.18), 0.30),
        ("RackSlot_Sensors",  (rx + 0.08, 0.98, rz + 0.86), 0.42),
        ("RackSlot_Gripper",  (rx + 0.08, 1.58, rz - 0.76), 0.28),
        ("RackSlot_Cutter",   (rx + 0.08, 1.58, rz - 0.22), 0.26),
        ("RackSlot_Brush",    (rx + 0.08, 1.58, rz + 0.34), 0.28),
        ("RackSlot_Probe",    (rx + 0.08, 1.58, rz + 0.88), 0.26),
    ]
    for sname, spos, cw in rack_slots:
        ec.add_empty(sname, spos, col, st, rot_deg_g=(0, -90, 0), size=0.14)
        # Subtle machined rubber-lined display cradle pad right beneath each slot
        ec.add_box(f"Cradle_{sname}", (0.28, 0.022, cw), (spos[0], spos[1] - 0.015, spos[2]),
                   mats["rubber_mat"], col, st)
        ec.add_box(f"CradleRail_{sname}", (0.025, 0.026, cw), (spos[0] + 0.13, spos[1] - 0.006, spos[2]),
                   mats["alu_extrusion"], col, st)

    # Top rail mounted display hooks & neat spare hand-tools above top shelf (y = 1.94)
    for hi in range(5):
        hz = rz - 0.90 + hi * 0.45
        ec.add_strut(f"TR_THook_{hi}", (rx - 0.12, 1.96, hz), (rx + 0.04, 1.96, hz), 0.008, mats["steel_stainless"], col, st, segs=8)
        ec.add_box(f"TR_HexSet_{hi}", (0.014, 0.22, 0.024), (rx - 0.05, 1.84, hz),
                   mats["steel_stainless"] if hi % 2 == 0 else mats["accent_red"], col, st)


# ---------------------------------------------------------------------------
# Station 3: Station_BalanceBench @ (+3.6, 0.90, -1.5)
# ---------------------------------------------------------------------------
def build_station_balance_bench(mats, col, root):
    bx, bz = 3.6, -1.5
    st = ec.add_empty("Station_BalanceBench", (bx, 0.90, bz), col, root, size=0.35)

    # Heavy steel workbench frame (2.20 m along Z, facing -X toward Station_MainBench!)
    for sx in (-0.36, 0.36):
        for sz in (-1.02, 1.02):
            ec.add_box(f"BB_Leg_{sx:+.2f}_{sz:+.2f}", (0.065, 0.86, 0.065), (bx + sx, 0.43, bz + sz),
                       mats["steel_anthracite"], col, st, bevel=0.005)
            ec.add_cyl(f"BB_Foot_{sx:+.2f}_{sz:+.2f}", 0.042, 0.042, 0.024, (bx + sx, 0.012, bz + sz),
                       mats["rubber_mat"], col, st, segs=12)
    ec.add_box("BB_BotShelf", (0.70, 0.028, 2.04), (bx, 0.20, bz), mats["steel_anthracite"], col, st, bevel=0.004)
    # Butcher-block industrial worktop (top surface at EXACT y = 0.90 m!)
    ec.add_box("BB_Worktop", (0.86, 0.048, 2.22), (bx, 0.876, bz), mats["butcher_block"], col, st, bevel=0.006, uv_scale=0.6)

    # Lead / steel ballast weight drawer tower on left side (z = -2.14, y = 0.22..0.85)
    ec.add_box("BB_DrawerCab", (0.64, 0.62, 0.66), (bx - 0.04, 0.53, bz - 0.64), mats["steel_anthracite"], col, st, bevel=0.008)
    for di in range(4):
        dy = 0.31 + di * 0.145
        pull_out = -0.16 if di == 2 else 0.0  # One drawer slightly open revealing lead ballast bricks!
        ec.add_box(f"BB_Drawer_{di}", (0.028, 0.125, 0.58), (bx - 0.37 + pull_out, dy, bz - 0.64),
                   mats["accent_red"] if di == 2 else mats["steel_anthracite"], col, st)
        ec.add_box(f"BB_DPull_{di}", (0.024, 0.018, 0.24), (bx - 0.395 + pull_out, dy + 0.012, bz - 0.64),
                   mats["steel_stainless"], col, st)
    # Open drawer interior + stacked lead trim bricks!
    ec.add_box("BB_OpenDrawerBox", (0.34, 0.08, 0.54), (bx - 0.36, 0.58, bz - 0.64), mats["steel_anthracite"], col, st)
    for li in range(4):
        ec.add_box(f"BB_LeadBrick_{li}", (0.09, 0.046, 0.11), (bx - 0.44 + (li % 2) * 0.11, 0.625, bz - 0.78 + (li // 2) * 0.14),
                   mats["lead_brick"], col, st, bevel=0.004)

    # Precision digital laboratory balance scale at center (y = 0.90!)
    sx0, sz0 = bx - 0.06, bz
    ec.add_box("BB_ScaleBody", (0.34, 0.078, 0.30), (sx0, 0.939, sz0), mats["steel_anthracite"], col, st, bevel=0.008)
    ec.add_box("BB_ScaleSlope", (0.12, 0.046, 0.28), (sx0 - 0.19, 0.922, sz0), mats["plastic_dark"], col, st, rot_deg_g=(0, 0, 22), bevel=0.005)
    _add_panel_decal("BB_ScaleLCD", (sx0 - 0.205, 0.946, sz0), (-22, -90, 0), 0.19, 0.068, mats["scale_lcd"], col, st)
    ec.add_box("BB_ScalePan", (0.28, 0.014, 0.26), (sx0 + 0.01, 0.985, sz0), mats["steel_stainless"], col, st, bevel=0.004)
    # Calibration weights beside scale
    ec.add_cyl("BB_CalWeight_1kg", 0.036, 0.036, 0.082, (bx - 0.18, 0.941, bz + 0.28), mats["steel_stainless"], col, st, segs=18, bevel=0.004)
    ec.add_cyl("BB_CalWeight_500g", 0.026, 0.026, 0.060, (bx - 0.08, 0.930, bz + 0.30), mats["brass"], col, st, segs=16, bevel=0.003)

    # Syntactic foam trimming zone (right side z = -0.82)
    ec.add_box("BB_CutMat", (0.56, 0.008, 0.72), (bx - 0.04, 0.904, bz + 0.66), mats["accent_foam_green"], col, st)
    ec.add_box("BB_FoamBlock_Orange", (0.32, 0.18, 0.42), (bx + 0.04, 0.998, bz + 0.72), mats["accent_orange"], col, st, rot_deg_g=(0, 12, 0), bevel=0.016)
    ec.add_box("BB_FoamBlank_Yellow", (0.18, 0.11, 0.26), (bx - 0.16, 0.963, bz + 0.56), mats["crane_yellow"], col, st, rot_deg_g=(0, -18, 0), bevel=0.012)
    # Spare foam billets on lower shelf
    ec.add_box("BB_SpareFoam_0", (0.42, 0.20, 0.56), (bx + 0.02, 0.314, bz + 0.52), mats["accent_orange"], col, st, bevel=0.016)
    ec.add_box("BB_SpareFoam_1", (0.42, 0.16, 0.48), (bx + 0.02, 0.494, bz + 0.54), mats["crane_yellow"], col, st, rot_deg_g=(0, 4, 0), bevel=0.014)

    # Rear pegboard riser wall (facing -X) with caliper, wrench set & overhead task light
    ec.add_box("BB_PegRiser", (0.04, 0.84, 2.20), (bx + 0.38, 1.32, bz), mats["pegboard"], col, st, uv_scale=1.15)
    ec.add_box("BB_LightBar", (0.14, 0.045, 1.96), (bx + 0.24, 1.76, bz), mats["steel_anthracite"], col, st, bevel=0.006)
    ec.add_box("BB_LightLens", (0.08, 0.018, 1.84), (bx + 0.24, 1.735, bz), mats["led_warm_task"], col, st)
    # 6 graduated wrenches hung neatly on riser pegboard
    for wi in range(6):
        wl = 0.28 - wi * 0.026
        wz = bz - 0.24 + wi * 0.095
        ec.add_box(f"BB_Wrench_{wi}", (0.010, wl, 0.020), (bx + 0.34, 1.34 - (0.28 - wl) * 0.45, wz),
                   mats["steel_stainless"], col, st)
    # Hanging stainless Vernier caliper
    ec.add_box("BB_CaliperBeam", (0.010, 0.32, 0.022), (bx + 0.34, 1.38, bz + 0.52), mats["steel_stainless"], col, st)
    ec.add_box("BB_CaliperJaw0", (0.012, 0.022, 0.095), (bx + 0.34, 1.50, bz + 0.48), mats["steel_stainless"], col, st)
    ec.add_box("BB_CaliperJaw1", (0.012, 0.022, 0.095), (bx + 0.34, 1.42, bz + 0.48), mats["steel_stainless"], col, st)

    # Engineering buoyancy whiteboard centered in open East-wall bay [-4.65, -2.79] (clear of I-beams & pegboard)
    ec.add_box("Whiteboard_Frame", (0.06, 0.86, 1.60), (HX - 0.05, 2.02, -3.72), mats["alu_extrusion"], col, root, bevel=0.008)
    _add_panel_decal("Whiteboard_Face", (HX - 0.085, 2.02, -3.72), (0, -90, 0), 1.50, 0.74, mats["whiteboard"], col, root)


# ---------------------------------------------------------------------------
# Station 4: Station_TestTank @ (0.0, 0.0, -3.8) + TankWater_Origin
# ---------------------------------------------------------------------------
def build_station_test_tank(mats, col, root):
    tx, tz = 0.0, -3.8
    st = ec.add_empty("Station_TestTank", (tx, 0.0, tz), col, root, size=0.45)
    ec.add_empty("TankWater_Origin", (tx, 0.0, tz), col, st, size=0.35)

    tw, td, th = 2.80, 2.00, 2.00
    wall_t = 0.12
    base_h = 0.28
    in_w = tw - wall_t * 2
    in_d = td - wall_t * 2

    # Raised steel plinth base + floor pads
    ec.add_box("TT_BasePlinth", (tw + 0.08, base_h, td + 0.08), (tx, base_h * 0.5, tz),
               mats["steel_anthracite"], col, st, bevel=0.012)
    ec.add_box("TT_BaseStripe", (tw + 0.10, 0.075, td + 0.10), (tx, 0.08, tz),
               mats["hazard_stripe"], col, st, uv_scale=1.1)

    # Interior tiled basin floor (y = 0.30) + back calibration panel + side/back thick walls
    ec.add_box("TT_FloorTile", (in_w, 0.04, in_d), (tx, base_h + 0.02, tz), mats["tank_tile"], col, st, uv_scale=0.6)
    wall_h = th - base_h
    wy = base_h + wall_h * 0.5
    ec.add_box("TT_Wall_Back", (tw, wall_h, wall_t), (tx, wy, tz - td * 0.5 + wall_t * 0.5),
               mats["tank_tile"], col, st, uv_scale=0.55)
    _add_panel_decal("TT_BackCalib", (tx, base_h + wall_h * 0.48, tz - td * 0.5 + wall_t + 0.012),
                     (0, 0, 0), in_w - 0.16, wall_h - 0.18, mats["tank_back_grid"], col, st)
    ec.add_box("TT_Wall_West", (wall_t, wall_h, in_d + wall_t), (tx - tw * 0.5 + wall_t * 0.5, wy, tz + wall_t * 0.5),
               mats["tank_tile"], col, st, uv_scale=0.55)
    ec.add_box("TT_Wall_East", (wall_t, wall_h, in_d + wall_t), (tx + tw * 0.5 - wall_t * 0.5, wy, tz + wall_t * 0.5),
               mats["tank_tile"], col, st, uv_scale=0.55)

    # Outer structural stainless cladding & vertical I-rib stiffeners (West, East, Back)
    ec.add_box("TT_Clad_West", (0.03, wall_h, td), (tx - tw * 0.5 - 0.015, wy, tz), mats["steel_anthracite"], col, st)
    ec.add_box("TT_Clad_East", (0.03, wall_h, td), (tx + tw * 0.5 + 0.015, wy, tz), mats["steel_anthracite"], col, st)
    for rx in (-1.42, 1.42):
        for rz in (-0.65, 0.0, 0.65):
            ec.add_box(f"TT_Rib_{rx:+.2f}_{rz:+.2f}", (0.08, wall_h + 0.04, 0.07), (tx + rx, wy, tz + rz),
                       mats["steel_stainless"], col, st)
    # 4 corner stainless structural columns + top brushed coping rim
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            ec.add_box(f"TT_Corner_{sx:+.0f}_{sz:+.0f}", (0.15, th + 0.04, 0.15),
                       (tx + sx * (tw * 0.5 - 0.04), (th + 0.04) * 0.5, tz + sz * (td * 0.5 - 0.04)),
                       mats["steel_stainless"], col, st, bevel=0.01)
    ec.add_box("TT_Rim_Back", (tw + 0.08, 0.075, 0.16), (tx, th + 0.025, tz - td * 0.5 + 0.06), mats["steel_stainless"], col, st, bevel=0.01)
    ec.add_box("TT_Rim_Front", (tw + 0.08, 0.075, 0.16), (tx, th + 0.025, tz + td * 0.5 - 0.06), mats["steel_stainless"], col, st, bevel=0.01)
    ec.add_box("TT_Rim_West", (0.16, 0.075, td - 0.10), (tx - tw * 0.5 + 0.06, th + 0.025, tz), mats["steel_stainless"], col, st, bevel=0.01)
    ec.add_box("TT_Rim_East", (0.16, 0.075, td - 0.10), (tx + tw * 0.5 - 0.06, th + 0.025, tz), mats["steel_stainless"], col, st, bevel=0.01)

    # Thick acrylic crystal-clear front viewing glass (+Z face) with bolted stainless bezel frame!
    fz = tz + td * 0.5 - 0.055
    ec.add_box("TT_AcrylicFront", (in_w + 0.02, wall_h - 0.08, 0.055), (tx, wy + 0.01, fz),
               mats["tank_acrylic"], col, st, bevel=0.004, cast_shadow=False)
    # Bolted bezel bars along bottom, top, left, right of front glass
    ec.add_box("TT_GlassBezel_B", (tw - 0.04, 0.10, 0.06), (tx, base_h + 0.05, fz + 0.04), mats["steel_stainless"], col, st, bevel=0.008)
    ec.add_box("TT_GlassBezel_T", (tw - 0.04, 0.09, 0.06), (tx, th - 0.03, fz + 0.04), mats["steel_stainless"], col, st, bevel=0.008)
    for bi in range(9):
        bx_p = tx - 1.18 + bi * 0.295
        ec.add_cyl(f"TT_GlassBoltB_{bi}", 0.015, 0.015, 0.024, (bx_p, base_h + 0.05, fz + 0.076),
                   mats["steel_anthracite"], col, st, rot_deg_g=(90, 0, 0), segs=6)
        ec.add_cyl(f"TT_GlassBoltT_{bi}", 0.015, 0.015, 0.024, (bx_p, th - 0.03, fz + 0.076),
                   mats["steel_anthracite"], col, st, rot_deg_g=(90, 0, 0), segs=6)

    # 6 recessed underwater LED floodlights inside the tank (3 West wall, 3 East wall)
    tank_lamps = []
    for side, wx, roll in [("W", tx - in_w * 0.5 + 0.02, -90), ("E", tx + in_w * 0.5 - 0.02, 90)]:
        for li, lz in enumerate((-0.55, 0.0, 0.55)):
            ly = 1.16
            ec.add_cyl(f"TT_LampBezel_{side}_{li}", 0.088, 0.088, 0.028, (wx, ly, tz + lz),
                       mats["steel_stainless"], col, st, rot_deg_g=(0, 0, roll), segs=16)
            ec.add_cyl(f"TT_LampLens_{side}_{li}", 0.066, 0.066, 0.036, (wx + (0.008 if side == "W" else -0.008), ly, tz + lz),
                       mats["led_tank"], col, st, rot_deg_g=(0, 0, roll), segs=16)
            tank_lamps.append((wx + (0.14 if side == "W" else -0.14), ly, tz + lz))

    # Small side filtration pump & PVC plumbing manifold (East exterior of tank)
    ec.add_cyl("TT_PumpBody", 0.14, 0.14, 0.42, (tx + 1.72, 0.22, tz - 0.15), mats["accent_blue"], col, st, rot_deg_g=(90, 0, 0), segs=18, bevel=0.01)
    ec.add_box("TT_PumpSkid", (0.34, 0.05, 0.52), (tx + 1.72, 0.025, tz - 0.15), mats["steel_anthracite"], col, st)
    ec.add_strut("TT_PipeIn", (tx + 1.44, 0.26, tz - 0.15), (tx + 1.66, 0.26, tz - 0.15), 0.034, mats["plastic_dark"], col, st, segs=12)
    ec.add_strut("TT_PipeUp", (tx + 1.72, 0.34, tz - 0.30), (tx + 1.72, 1.82, tz - 0.30), 0.032, mats["plastic_dark"], col, st, segs=12)
    ec.add_strut("TT_PipeOver", (tx + 1.72, 1.82, tz - 0.30), (tx + 1.32, 1.82, tz - 0.30), 0.032, mats["plastic_dark"], col, st, segs=12)
    ec.add_spoked_valve("TT_ValveWheel", (tx + 1.72, 1.05, tz - 0.22), 0.088, mats["accent_red"], col, st, rot_deg_g=(90, 0, 0), spokes=4)
    # Stainless inner access ladder on West interior edge
    for sz in (-0.20, 0.20):
        ec.add_strut(f"TT_LadderRail_{sz:+.2f}", (tx - in_w * 0.5 + 0.07, 0.32, tz + sz),
                     (tx - in_w * 0.5 + 0.07, th + 0.24, tz + sz), 0.018, mats["steel_stainless"], col, st, segs=10)
    for ri in range(4):
        ec.add_box(f"TT_LadderRung_{ri}", (0.04, 0.022, 0.40), (tx - in_w * 0.5 + 0.07, 0.62 + ri * 0.36, tz),
                   mats["steel_stainless"], col, st)
    return tank_lamps


# ---------------------------------------------------------------------------
# Station 5: Station_ControlDesk @ (+3.8, 1.0, +2.4)
# ---------------------------------------------------------------------------
def build_station_control_desk(mats, col, root):
    dx, dz = 3.8, 2.4
    # Create unrotated first so all world-space child placements stay crisp, then yaw the whole station!
    st = ec.add_empty("Station_ControlDesk", (dx, 1.0, dz), col, root, rot_deg_g=(0, 0, 0), size=0.35)

    # Desk tabletop at world y = 0.76 m (faces +Z toward chair; station rotated -32 deg to face ROV bench!)
    y_top = -0.24
    ec.add_box("CD_Top", (2.10, 0.042, 0.84), (dx, 1.0 + y_top - 0.021, dz), mats["butcher_block"], col, st, bevel=0.008, uv_scale=0.6)
    for sx in (-0.96, 0.96):
        ec.add_box(f"CD_LegF_{sx:+.2f}", (0.06, 0.72, 0.06), (dx + sx, 0.36, dz - 0.34), mats["steel_anthracite"], col, st, bevel=0.005)
        ec.add_box(f"CD_LegB_{sx:+.2f}", (0.06, 0.72, 0.06), (dx + sx, 0.36, dz + 0.34), mats["steel_anthracite"], col, st, bevel=0.005)
        ec.add_box(f"CD_Foot_{sx:+.2f}", (0.07, 0.04, 0.76), (dx + sx, 0.02, dz), mats["steel_anthracite"], col, st, bevel=0.005)
    ec.add_box("CD_Modesty", (1.88, 0.42, 0.03), (dx, 0.48, dz - 0.28), mats["steel_anthracite"], col, st)

    # Dual 27" ArduSub / QGC monitors on brushed aluminum dual arm
    yt = 0.76
    ec.add_cyl("CD_MonBase", 0.085, 0.085, 0.022, (dx - 0.16, yt + 0.011, dz - 0.24), mats["steel_anthracite"], col, st, segs=18)
    ec.add_cyl("CD_MonPole", 0.024, 0.024, 0.46, (dx - 0.16, yt + 0.24, dz - 0.24), mats["alu_extrusion"], col, st, segs=14)
    for mi, (mx, myaw, mat_scr) in enumerate([(-0.48, 12.0, "qgc_screen_l"), (0.16, -12.0, "qgc_screen_r")]):
        ec.add_box(f"CD_MonBody_{mi}", (0.62, 0.36, 0.032), (dx + mx, yt + 0.38, dz - 0.18),
                   mats["plastic_dark"], col, st, rot_deg_g=(0, myaw, 0), bevel=0.008)
        _add_panel_decal(f"CD_MonScreen_{mi}", (dx + mx, yt + 0.38, dz - 0.158), (0, myaw, 0),
                         0.58, 0.325, mats[mat_scr], col, st)

    # Keyboard, mousepad & ROV 3-axis joystick controller
    ec.add_box("CD_Keyboard", (0.44, 0.018, 0.15), (dx - 0.22, yt + 0.009, dz + 0.16), mats["plastic_dark"], col, st, bevel=0.004)
    ec.add_box("CD_MousePad", (0.28, 0.005, 0.22), (dx + 0.20, yt + 0.003, dz + 0.16), mats["rubber_mat"], col, st)
    ec.add_box("CD_JoyBase", (0.18, 0.048, 0.19), (dx + 0.20, yt + 0.024, dz + 0.16), mats["plastic_dark"], col, st, bevel=0.008)
    ec.add_cyl("CD_JoyStick", 0.022, 0.028, 0.15, (dx + 0.20, yt + 0.11, dz + 0.16), mats["plastic_dark"], col, st, rot_deg_g=(-6, 0, 0), segs=12, bevel=0.005)
    ec.add_cyl("CD_JoyBtn", 0.012, 0.012, 0.016, (dx + 0.20, yt + 0.185, dz + 0.145), mats["accent_red"], col, st, segs=10)

    # Benchtop digital oscilloscope (right side)
    ec.add_box("CD_ScopeBody", (0.34, 0.19, 0.18), (dx + 0.68, yt + 0.095, dz - 0.16),
               mats["alu_extrusion"], col, st, rot_deg_g=(0, -14, 0), bevel=0.008)
    _add_panel_decal("CD_ScopeLCD", (dx + 0.648, yt + 0.10, dz - 0.066), (0, -14, 0), 0.19, 0.12, mats["scope_screen"], col, st)
    for ki in range(3):
        ec.add_cyl(f"CD_ScopeKnob_{ki}", 0.013, 0.013, 0.020, (dx + 0.77 + ki * 0.01, yt + 0.14 - ki * 0.042, dz - 0.098),
                   mats["plastic_dark"], col, st, rot_deg_g=(90, 0, -14), segs=10)

    # Dual-bay LiPo smart battery charger + 2 wrapped 4S LiPo packs (left side)
    ec.add_box("CD_Charger", (0.28, 0.095, 0.21), (dx - 0.78, yt + 0.0475, dz - 0.14),
               mats["accent_blue"], col, st, bevel=0.008)
    ec.add_box("CD_ChargerLED_0", (0.04, 0.014, 0.014), (dx - 0.84, yt + 0.072, dz - 0.032), mats["led_green"], col, st)
    ec.add_box("CD_ChargerLED_1", (0.04, 0.014, 0.014), (dx - 0.72, yt + 0.072, dz - 0.032), mats["led_amber"], col, st)
    ec.add_box("CD_FireMat", (0.34, 0.006, 0.26), (dx - 0.78, yt + 0.003, dz + 0.18), mats["rubber_mat"], col, st)
    for bi, bx_o in enumerate((-0.075, 0.075)):
        ec.add_box(f"CD_LiPo_{bi}", (0.068, 0.044, 0.145), (dx - 0.78 + bx_o, yt + 0.028, dz + 0.18),
                   mats["accent_red"], col, st, bevel=0.006)
        ec.add_box(f"CD_XT90_{bi}", (0.022, 0.014, 0.024), (dx - 0.78 + bx_o, yt + 0.028, dz + 0.092),
                   mats["crane_yellow"], col, st, bevel=0.002)

    # Ergonomic rolling task chair tucked slightly beside/in front of desk
    cx, cz = dx - 0.15, dz + 0.74
    ec.add_cyl("CD_ChairStem", 0.032, 0.032, 0.38, (cx, 0.26, cz), mats["steel_anthracite"], col, st, segs=12)
    for li in range(5):
        ang = li * 2.0 * math.pi / 5.0
        ec.add_strut(f"CD_ChairLeg_{li}", (cx, 0.10, cz), (cx + 0.28 * math.cos(ang), 0.065, cz + 0.28 * math.sin(ang)),
                     0.020, mats["steel_anthracite"], col, st, segs=8)
        ec.add_cyl(f"CD_ChairWheel_{li}", 0.028, 0.028, 0.024, (cx + 0.28 * math.cos(ang), 0.028, cz + 0.28 * math.sin(ang)),
                   mats["rubber_mat"], col, st, segs=10)
    ec.add_box("CD_ChairSeat", (0.48, 0.065, 0.46), (cx, 0.48, cz), mats["chair_mesh"], col, st, bevel=0.022)
    ec.add_box("CD_ChairBack", (0.44, 0.50, 0.055), (cx, 0.78, cz + 0.22), mats["chair_mesh"], col, st, rot_deg_g=(-8, 0, 0), bevel=0.020)

    # Rotate whole station -145 deg? Wait: facing +Z -> rotating +145 deg faces NW toward Station_MainBench (0,0,0)!
    # Check: (0,0,+1) rotated +145 deg around +Y -> (sin(145), 0, cos(145)) = (+0.57, 0, -0.82); we want (-X, 0, -Z) -> -140 deg!
    # Check: (0,0,+1) rotated -140 deg -> (sin(-140), 0, cos(-140)) = (-0.64, 0, -0.77) — wait: monitors face +Z (toward viewer in Overview at -4.65,+4.05)!
    # Facing -32 deg angles monitors toward (-0.53, 0, +0.85) = STRAIGHT toward CamAnchor_Overview AND operator side!
    bpy.context.view_layer.update()
    st.rotation_mode = 'QUATERNION'
    st.rotation_quaternion = ec.grot_to_bmat((0, -32, 0)).to_quaternion()
    bpy.context.view_layer.update()


# ---------------------------------------------------------------------------
# Surrounding Workshop Props (coherent scale & clear sightlines)
# ---------------------------------------------------------------------------
def build_workshop_props(mats, col, root):
    # 1) Rolling red 7-drawer tool chest on West side (-5.65, 0, +1.6)
    tcx, tcz = -5.65, 1.60
    ec.add_box("Prop_ToolChest", (0.58, 0.92, 1.12), (tcx, 0.56, tcz), mats["accent_red"], col, root, rot_deg_g=(0, 12, 0), bevel=0.012)
    ec.add_box("Prop_ToolChestTop", (0.60, 0.035, 1.14), (tcx, 1.035, tcz), mats["rubber_mat"], col, root, rot_deg_g=(0, 12, 0))
    for di in range(6):
        ec.add_box(f"Prop_TCDrawer_{di}", (0.022, 0.105, 0.98), (tcx + 0.295, 0.22 + di * 0.132, tcz),
                   mats["steel_stainless"], col, root, rot_deg_g=(0, 12, 0))
    for wx in (-0.22, 0.22):
        for wz in (-0.46, 0.46):
            ec.add_cyl(f"Prop_TCWheel_{wx:+.2f}_{wz:+.2f}", 0.052, 0.052, 0.036, (tcx + wx, 0.052, tcz + wz),
                       mats["rubber_mat"], col, root, rot_deg_g=(0, 12, 90), segs=12)

    # 2) Tether cable spool drum on wheeled A-frame (+5.6, 0, +2.6)
    sx, sz = 5.65, 2.55
    ec.add_box("Prop_SpoolBase", (0.72, 0.05, 0.78), (sx, 0.025, sz), mats["steel_anthracite"], col, root, rot_deg_g=(0, -24, 0))
    for fx in (-0.26, 0.26):
        ec.add_strut(f"Prop_SpoolLegA_{fx:+.2f}", (sx + fx, 0.05, sz - 0.30), (sx + fx, 0.62, sz), 0.026, mats["steel_anthracite"], col, root)
        ec.add_strut(f"Prop_SpoolLegB_{fx:+.2f}", (sx + fx, 0.05, sz + 0.30), (sx + fx, 0.62, sz), 0.026, mats["steel_anthracite"], col, root)
    ec.add_cyl("Prop_SpoolFlL", 0.44, 0.44, 0.032, (sx - 0.22, 0.62, sz), mats["steel_anthracite"], col, root, rot_deg_g=(0, -24, 90), segs=28, bevel=0.006)
    ec.add_cyl("Prop_SpoolFlR", 0.44, 0.44, 0.032, (sx + 0.22, 0.62, sz), mats["steel_anthracite"], col, root, rot_deg_g=(0, -24, 90), segs=28, bevel=0.006)
    ec.add_cyl("Prop_SpoolCore", 0.35, 0.35, 0.40, (sx, 0.62, sz), mats["crane_yellow"], col, root, rot_deg_g=(0, -24, 90), segs=28)

    # 3) Compressed N2 / Air cylinder rack in NW corner (-6.42, 0, -3.7)
    ec.add_box("Prop_CylRackBase", (0.48, 0.04, 1.05), (-6.45, 0.02, -3.7), mats["steel_anthracite"], col, root)
    for ci, (cz, mk) in enumerate([(-4.02, "accent_foam_green"), (-3.70, "accent_blue"), (-3.38, "steel_anthracite")]):
        ec.add_cyl(f"Prop_GasCyl_{ci}", 0.11, 0.11, 1.32, (-6.42, 0.70, cz), mats[mk], col, root, segs=18, bevel=0.025)
        ec.add_cyl(f"Prop_GasNeck_{ci}", 0.035, 0.035, 0.10, (-6.42, 1.40, cz), mats["brass"], col, root, segs=12)

    # 4) Heavy pallet storage rack in NW alcove (-4.6, 0, -4.15) with Pelican crates
    prx, prz = -4.65, -4.15
    for px in (-1.05, 1.05):
        for pz in (-0.42, 0.42):
            ec.add_box(f"Prop_PRPost_{px:+.2f}_{pz:+.2f}", (0.075, 2.30, 0.075), (prx + px, 1.15, prz + pz),
                       mats["accent_blue"], col, root, bevel=0.006)
    for sy in (0.14, 1.12, 2.10):
        ec.add_box(f"Prop_PRDeck_{sy:.2f}", (2.16, 0.048, 0.88), (prx, sy, prz), mats["accent_orange"], col, root, bevel=0.005)
    ec.add_box("Prop_Crate_0", (0.82, 0.46, 0.62), (prx - 0.50, 0.39, prz), mats["accent_orange"], col, root, bevel=0.018)
    ec.add_box("Prop_Crate_1", (0.82, 0.38, 0.56), (prx + 0.48, 0.35, prz), mats["plastic_dark"], col, root, bevel=0.014)
    ec.add_box("Prop_Crate_2", (0.68, 0.36, 0.58), (prx - 0.45, 1.32, prz), mats["accent_blue"], col, root, bevel=0.012)
    ec.add_box("Prop_Crate_3", (0.72, 0.42, 0.58), (prx + 0.46, 1.35, prz), mats["accent_orange"], col, root, bevel=0.016)

    # 5) Wall-mounted fire extinguisher (-6.82, 0.90, +0.4)
    ec.add_box("Prop_FireBracket", (0.06, 0.38, 0.24), (-6.85, 0.90, 0.40), mats["steel_anthracite"], col, root)
    ec.add_cyl("Prop_FireExt", 0.085, 0.085, 0.52, (-6.76, 0.92, 0.40), mats["accent_red"], col, root, segs=16, bevel=0.018)
    ec.add_cyl("Prop_FireNoz", 0.022, 0.018, 0.12, (-6.76, 1.22, 0.40), mats["brass"], col, root, segs=10)


# ---------------------------------------------------------------------------
# 5 Mandatory Godot Camera Anchor Empties
# ---------------------------------------------------------------------------
CAM_PRESETS = [
    ("CamAnchor_Overview",     (-5.05, 2.52,  4.30), (0.55, 1.08, -0.78), 22.0),
    ("CamAnchor_FrontTool",    ( 0.72, 1.12, -1.55), (0.00, 0.96, -0.06), 35.0),
    ("CamAnchor_Underbelly",   ( 0.96, 0.72,  0.80), (0.00, 0.98,  0.00), 32.0),
    ("CamAnchor_TopSonar",     ( 1.15, 2.02,  1.25), (0.00, 1.04,  0.00), 32.0),
    ("CamAnchor_TestTank",     ( 1.65, 1.50, -0.92), (0.00, 1.16, -3.80), 28.0),
]


def add_camera_anchors(col, root):
    manifest_cams = {}
    for name, pos_g, tgt_g, lens_mm in CAM_PRESETS:
        em = bpy.data.objects.new(name, None)
        em.empty_display_type = 'ARROWS'
        em.empty_display_size = 0.25
        em.location = ec.g2b(pos_g)
        em.rotation_mode = 'QUATERNION'
        # Track Blender local +Y (which maps to Godot local -Z after glTF Y-up export!) toward tgt, +Z (Godot +Y) up!
        em.rotation_quaternion = (ec.g2b(tgt_g) - em.location).to_track_quat('Y', 'Z')
        ec.link_obj(em, col)
        ec.set_parent_keep(em, root)
        # Approximate vertical FOV for 16:9 36 mm full-frame horizontal sensor
        hfov = 2.0 * math.degrees(math.atan(18.0 / lens_mm))
        manifest_cams[name] = {
            "pos": list(pos_g),
            "target": list(tgt_g),
            "lens_mm": lens_mm,
            "hfov_deg": round(hfov, 1),
        }
    return manifest_cams


def import_kobra6_ref(prev_col, mount_pos_g=(0.0, 0.85, 0.0)):
    """Append kobra6_mitras_std.blend (full Cycles PBR materials, GLB fallback) into PreviewOnly on ROV_MountOrigin."""
    added = []
    source_label = ""
    if os.path.exists(KOBRA_BLEND):
        skip_names = {"StudioFloor", "KeyLight", "FillLight", "RimLight_Cyan", "RimLight_WarmRear", "TopStrip", "PreviewCam"}
        with bpy.data.libraries.load(KOBRA_BLEND, link=False) as (data_from, data_to):
            data_to.objects = [n for n in data_from.objects if n not in skip_names]
        loaded = [o for o in data_to.objects if o is not None and o.type not in ("LIGHT", "CAMERA")]
        for o in loaded:
            ec.link_obj(o, prev_col)
        added = loaded
        source_label = "kobra6_mitras_std.blend"
    elif os.path.exists(KOBRA_GLB):
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=KOBRA_GLB)
        added = [o for o in bpy.data.objects if o not in before]
        for o in added:
            ec.link_obj(o, prev_col)
        source_label = "kobra6_mitras_std.glb"
    else:
        print(f"[WARN] Reference not found: {KOBRA_BLEND} / {KOBRA_GLB}")
        return None
    bpy.context.view_layer.update()
    min_z = min(
        (o.matrix_world @ Vector(c)).z
        for o in added if o.type == 'MESH'
        for c in o.bound_box
    )
    holder = ec.add_empty("PreviewRef_Kobra6", (mount_pos_g[0], mount_pos_g[1] - min_z, mount_pos_g[2]),
                          prev_col, rot_deg_g=(0, 0, 0), size=0.15)
    roots = [o for o in added if o.parent is None]
    for r in roots:
        r.parent = holder
    print(f"[REF] Loaded {source_label} ({len(added)} objs), min_z={min_z:.4f} -> seated flush at y={mount_pos_g[1]:.3f}")
    return holder


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--samples", type=int, default=48)
    ap.add_argument("--no-render", action="store_true")
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    args = ap.parse_args(argv)

    scene = ec.reset_scene()
    ec.configure_cycles(scene, samples=args.samples, exposure=-0.10)

    env_col = ec.make_col("Env_Atolye")
    prev_col = ec.make_col("PreviewOnly")
    root = ec.add_empty("Env_Atolye_Root", (0, 0, 0), env_col, size=0.5)

    mats = build_atolye_materials()

    build_shell_and_structure(mats, env_col, root)
    build_gantry_crane(mats, env_col, root)
    build_overhead_lighting_fixtures(mats, env_col, root)
    build_station_main_bench(mats, env_col, root)
    build_station_tool_rack(mats, env_col, root)
    build_station_balance_bench(mats, env_col, root)
    tank_lamps = build_station_test_tank(mats, env_col, root)
    build_station_control_desk(mats, env_col, root)
    build_workshop_props(mats, env_col, root)
    manifest_cams = add_camera_anchors(env_col, root)

    # Export clean .glb BEFORE adding PreviewOnly objects (zero lights/cameras/water/ROV ref!)
    os.makedirs(ec.ENV_OUT_DIR, exist_ok=True)
    out_glb = os.path.join(ec.ENV_OUT_DIR, "env_atolye.glb")
    out_blend = os.path.join(ec.ENV_OUT_DIR, "env_atolye.blend")
    n_objs, n_tris = ec.count_stats(env_col)
    glb_bytes = ec.export_env_glb(env_col, out_glb)
    print(f"[STATS] env_atolye: {n_objs} mesh objects, {n_tris:,} tris, {glb_bytes / (1024 * 1024):.2f} MB")

    ec.save_manifest_entry("atolye", {
        "display_name": "Atölye & Hangar (Dalış Öncesi Hazırlık)",
        "glb": "env_atolye.glb",
        "blend": "env_atolye.blend",
        "root": "Env_Atolye_Root",
        "mesh_objects": n_objs,
        "triangles": n_tris,
        "glb_bytes": glb_bytes,
        "scene_type": "WORKSHOP_INTERIOR",
        "bounds_m": {"x": [-HX, HX], "y": [0.0, HALL_H], "z": [-HZ, HZ]},
        "rov_mount_origin": [0.0, 0.85, 0.0],
        "tank_water_origin": [0.0, 0.0, -3.8],
        "tank_water_surface_y": 1.82,
        "tank_inner_bounds_m": {"x": [-1.28, 1.28], "y": [0.30, 1.82], "z": [-4.68, -2.92]},
        "stations": {
            "Station_MainBench": [0.0, 0.0, 0.0],
            "Station_ToolRack": [-3.6, 1.40, -1.8],
            "Station_BalanceBench": [3.6, 0.90, -1.5],
            "Station_TestTank": [0.0, 0.0, -3.8],
            "Station_ControlDesk": [3.8, 1.0, 2.4],
        },
        "rack_slots": [
            "RackSlot_Gripper",
            "RackSlot_Cutter",
            "RackSlot_Brush",
            "RackSlot_LiftBag",
            "RackSlot_Probe",
            "RackSlot_HeavyArm",
            "RackSlot_Sensors",
        ],
        "camera_anchors": manifest_cams,
    })

    # --- PreviewOnly lighting, translucent tank water & kobra6_mitras_std.glb scale ref ---
    ec.setup_world_gradient(scene, (0.04, 0.05, 0.07), (0.08, 0.11, 0.15), (0.14, 0.18, 0.24), strength=0.35)
    # Hero flanking softbox area lights aimed cleanly onto Station_MainBench
    ec.add_area_light("Prev_SoftboxL", (-1.18, 3.14, 0.0), (0.0, 0.92, 0.0), 175.0, (0.95, 0.98, 1.0), 0.72, 1.66, prev_col, 88.0)
    ec.add_area_light("Prev_SoftboxR", (1.18, 3.14, 0.0), (0.0, 0.92, 0.0), 150.0, (1.0, 0.96, 0.90), 0.72, 1.66, prev_col, 88.0)
    # High-bay hangar fill lights
    for xi, lx in enumerate((-3.8, 3.8)):
        for zi, lz in enumerate((-3.0, 0.0, 3.0)):
            ec.add_area_light(f"Prev_HighBay_{xi}_{zi}", (lx, 4.44, lz), (lx * 0.8, 0.6, lz),
                              220.0, (0.90, 0.95, 1.0), 0.45, 1.45, prev_col, 118.0)
    # Dedicated warm task lights over ToolRack & BalanceBench
    ec.add_area_light("Prev_ToolRackLight", (-3.22, 2.15, -1.8), (-3.55, 1.25, -1.8), 65.0, (1.0, 0.92, 0.80), 0.18, 2.10, prev_col, 95.0)
    ec.add_area_light("Prev_BalanceLight", (3.78, 1.70, -1.5), (3.55, 0.95, -1.5), 48.0, (1.0, 0.93, 0.82), 0.16, 1.80, prev_col, 95.0)
    # Underwater cyan-white test tank LED lights
    for i, lp in enumerate(tank_lamps):
        ec.add_point_light(f"Prev_TankLamp_{i}", lp, 20.0, (0.45, 0.92, 1.0), prev_col, radius=0.08)

    # Preview-only translucent water volume inside TestTank (y = 0.31 .. 1.82)
    ec.add_box("Preview_TankWater", (2.52, 1.50, 1.72), (0.0, 1.06, -3.80),
               mats["_preview_tank_water"], prev_col, cast_shadow=False)

    # Real ROV scale reference seated flush on ROV_MountOrigin (y = 0.85)
    import_kobra6_ref(prev_col, (0.0, 0.85, 0.0))

    bpy.ops.wm.save_as_mainfile(filepath=out_blend)
    print(f"[SAVE] {out_blend}")

    if not args.no_render:
        views = [
            {"name": "env_atolye_overview.png", "pos": (-5.05, 2.52, 4.30), "tgt": (0.55, 1.08, -0.78),
             "lens": 22.0, "rx": 1440, "ry": 810, "exposure": 0.05},
            {"name": "env_atolye_mainbench.png", "pos": (1.18, 1.38, -1.18), "tgt": (0.0, 0.92, 0.0),
             "lens": 34.0, "rx": 1280, "ry": 720, "exposure": -0.05},
            {"name": "env_atolye_toolrack.png", "pos": (-0.65, 1.54, 0.35), "tgt": (-3.60, 1.34, -1.85),
             "lens": 24.0, "rx": 1280, "ry": 720, "exposure": 0.15},
            {"name": "env_atolye_balancebench.png", "pos": (1.28, 1.48, -0.25), "tgt": (3.62, 1.08, -1.55),
             "lens": 28.0, "rx": 1280, "ry": 720, "exposure": 0.12},
            {"name": "env_atolye_testtank.png", "pos": (1.65, 1.50, -0.92), "tgt": (0.0, 1.16, -3.80),
             "lens": 28.0, "rx": 1280, "ry": 720, "exposure": 0.05},
        ]
        ec.render_views(scene, prev_col, RENDERS_DIR, views)
    print("[DONE] env_atolye complete!")


if __name__ == "__main__":
    main()
