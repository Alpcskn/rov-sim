#!/usr/bin/env python3
"""
Builds Ana Liman Harbor (oo_ana_liman.glb / oo_ana_liman.blend) in Blender 5.3+.

Museum-grade Aegean/Turkish coastal research & ROV port aligned to exact Godot world
coordinates from scripts/world/open_ocean_landmarks.gd (Y-up meters, y = 0.0 sea level).

100% glTF-2.0-native packed PNG PBR textures via env_common.py (ZERO unbaked Cycles nodes).
All exported geometry lives inside collection `AnaLiman_Root`; lights, water, seabed,
and cameras live strictly inside `PreviewOnly` (excluded from .glb).
"""

import argparse
import math
import os
import random
import sys
import bpy
import bmesh
import numpy as np
from mathutils import Vector, Matrix

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import env_common as ec

OUT_DIR = os.path.join(ec.OUT_ROOT, "open_ocean")
ec.TEX_DIR = os.path.join(OUT_DIR, "tex_harbor")
RENDERS_DIR = os.path.join(OUT_DIR, "renders_harbor")
GLB_PATH = os.path.join(OUT_DIR, "oo_ana_liman.glb")
BLEND_PATH = os.path.join(OUT_DIR, "oo_ana_liman.blend")

# ---------------------------------------------------------------------------
# Crisp 5x7 Bitmap Font (with Turkish glyphs) for Coastal Port Signage
# ---------------------------------------------------------------------------
_FONT_TR = {
    "A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
    "B": ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
    "C": ["01110", "10001", "10000", "10000", "10000", "10001", "01110"],
    "Ç": ["01110", "10001", "10000", "10000", "10001", "01110", "00100"],
    "D": ["11100", "10010", "10001", "10001", "10001", "10010", "11100"],
    "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
    "F": ["11111", "10000", "10000", "11110", "10000", "10000", "10000"],
    "G": ["01110", "10001", "10000", "10111", "10001", "10001", "01110"],
    "Ğ": ["01110", "00000", "01110", "10000", "10111", "10001", "01110"],
    "H": ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
    "I": ["01110", "00100", "00100", "00100", "00100", "00100", "01110"],
    "İ": ["00100", "00000", "01110", "00100", "00100", "00100", "01110"],
    "J": ["00111", "00010", "00010", "00010", "10010", "10010", "01100"],
    "K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
    "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
    "M": ["10001", "11011", "10101", "10101", "10001", "10001", "10001"],
    "N": ["10001", "11001", "10101", "10011", "10001", "10001", "10001"],
    "O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
    "Ö": ["01010", "00000", "01110", "10001", "10001", "10001", "01110"],
    "P": ["11110", "10001", "10001", "11110", "10000", "10000", "10000"],
    "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
    "S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
    "Ş": ["01111", "10000", "01110", "00001", "11110", "00100", "00100"],
    "T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
    "U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
    "Ü": ["01010", "00000", "10001", "10001", "10001", "10001", "01110"],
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
    "5": ["11111", "10000", "10000", "11110", "00001", "00001", "11110"],
    "6": ["01110", "10000", "10000", "11110", "10001", "10001", "01110"],
    "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
    "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
    "9": ["01110", "10001", "10001", "01111", "00001", "00001", "01110"],
    "-": ["00000", "00000", "00000", "11111", "00000", "00000", "00000"],
    ".": ["00000", "00000", "00000", "00000", "00000", "01100", "01100"],
    "•": ["00000", "00000", "00100", "01110", "00100", "00000", "00000"],
    "/": ["00001", "00010", "00010", "00100", "01000", "01000", "10000"],
    "!": ["00100", "00100", "00100", "00100", "00100", "00000", "00100"],
    " ": ["00000", "00000", "00000", "00000", "00000", "00000", "00000"],
}


def draw_text_tr(img, text, x0, y0, scale, color):
    h, w = img.shape[:2]
    col_arr = np.array(color, dtype=np.float32)
    cx = int(x0)
    for ch in text:
        pat = _FONT_TR.get(ch, _FONT_TR.get(ch.upper(), _FONT_TR[" "]))
        for ry, row in enumerate(pat):
            for rx, bit in enumerate(row):
                if bit == "1":
                    ys = max(0, int(y0 + ry * scale))
                    ye = min(h, int(y0 + (ry + 1) * scale))
                    xs = max(0, int(cx + rx * scale))
                    xe = min(w, int(cx + (rx + 1) * scale))
                    if ys < ye and xs < xe:
                        img[ys:ye, xs:xe] = col_arr
        cx += int(6 * scale)


def make_sign_mat(name, lines, bg, fg, accent, w=512, h=224, roughness=0.34, emit=0.0):
    img = np.empty((h, w, 3), dtype=np.float32)
    n = ec._fbm(w, h, 10, 3, seed=abs(hash(name)) % 9999 + 11)
    img[:] = np.array(bg, dtype=np.float32).reshape(1, 1, 3) * (0.93 + 0.12 * n[..., None])
    b = max(6, h // 20)
    img[:b, :] = accent
    img[-b:, :] = accent
    img[:, :b] = accent
    img[:, -b:] = accent
    n_lines = len(lines)
    total_h = h - b * 4
    slot_h = total_h / max(n_lines, 1)
    for idx, line in enumerate(lines):
        if not line:
            continue
        max_sc_y = max(2, int((slot_h * 0.72) / 7.0))
        max_sc_x = max(2, int(((w - b * 5) / max(len(line) * 6 - 1, 1))))
        sc = max(2, min(max_sc_y, max_sc_x))
        tw = (len(line) * 6 - 1) * sc
        th = 7 * sc
        x0 = (w - tw) // 2
        y0 = int(b * 2 + slot_h * idx + (slot_h - th) * 0.5)
        draw_text_tr(img, line, x0, y0, sc, fg)
    mat = ec.make_gltf_pbr(name, np.clip(img, 0.0, 1.0), roughness=roughness)
    if emit > 0.0:
        nt = mat.node_tree
        bsdf = next(nd for nd in nt.nodes if nd.type == 'BSDF_PRINCIPLED')
        tex = next((nd for nd in nt.nodes if nd.type == 'TEX_IMAGE'), None)
        if tex is not None and 'Emission Color' in bsdf.inputs:
            nt.links.new(tex.outputs['Color'], bsdf.inputs['Emission Color'])
            bsdf.inputs['Emission Strength'].default_value = float(emit)
    return mat


# ---------------------------------------------------------------------------
# Bespoke glTF-2.0-Native Harbor PBR Material Palette
# ---------------------------------------------------------------------------
def build_harbor_materials():
    S = 512
    u = np.linspace(0.0, 1.0, S, endpoint=False, dtype=np.float32)
    xx, yy = np.meshgrid(u, u)
    mats = {}

    # 1) Sun-warmed Aegean Concrete Quay Deck (expansion joints + fine brushed aggregate)
    n1 = ec._fbm(S, S, 6, 5, seed=701)
    n2 = ec._fbm(S, S, 24, 3, seed=702)
    j_x = (np.abs((xx * 2.0) % 1.0 - 0.5) > 0.491).astype(np.float32)
    j_y = (np.abs((yy * 2.0) % 1.0 - 0.5) > 0.491).astype(np.float32)
    joint = np.clip(j_x + j_y, 0.0, 1.0)
    h_deck = np.clip(n1 * 0.65 + n2 * 0.25 + 0.10 - joint * 0.55, 0.0, 1.0)
    alb_deck = ec._srgb_mix((0.51, 0.51, 0.48), (0.68, 0.67, 0.62), n1 * 0.72 + n2 * 0.28)
    salt = np.clip((ec._fbm(S, S, 10, 3, seed=703) - 0.58) * 2.4, 0.0, 0.35)
    alb_deck = alb_deck * (1.0 - salt[..., None]) + np.array([0.78, 0.77, 0.72]) * salt[..., None]
    alb_deck *= (1.0 - joint[..., None] * 0.42)
    mats["conc_deck"] = ec.make_gltf_pbr(
        "Hbr_ConcDeck", alb_deck, 0.76 + (1.0 - n1) * 0.16,
        ec._height_to_normal(h_deck, 3.8), normal_strength=0.95)

    # 2) Weathered Upper Quay Parapet / Coping Concrete
    np1 = ec._fbm(S, S, 8, 4, seed=705)
    np_st = ec._fbm(S, S, 16, 3, seed=706, scale_y=0.28)
    pseam = (np.abs((xx * 2.0) % 1.0 - 0.5) > 0.490).astype(np.float32)
    h_par = np.clip(np1 * 0.75 + 0.18 - pseam * 0.45, 0.0, 1.0)
    alb_par = ec._srgb_mix((0.40, 0.41, 0.39), (0.56, 0.56, 0.53), np1 * 0.7 + (1.0 - np_st) * 0.3)
    alb_par *= (1.0 - pseam[..., None] * 0.34)
    mats["conc_parapet"] = ec.make_gltf_pbr(
        "Hbr_ConcParapet", alb_par, 0.78 + (1.0 - np1) * 0.14,
        ec._height_to_normal(h_par, 3.6), normal_strength=0.95)

    # 3) Tidal Bio-Fouling Waterline Band (dark green-brown algae + barnacles + wet sheen)
    nt1 = ec._fbm(S, S, 8, 5, seed=711)
    nt_v = ec._fbm(S, S, 18, 4, seed=712, scale_y=0.22)
    nt_b = ec._fbm(S, S, 36, 3, seed=713)
    grad_v = yy
    wet_conc = ec._srgb_mix((0.20, 0.22, 0.20), (0.33, 0.34, 0.31), nt1)
    algae_col = ec._srgb_mix((0.08, 0.13, 0.06), (0.20, 0.25, 0.10), nt_v)
    barnacle = np.clip((nt_b - 0.64) * 4.5, 0.0, 0.65) * np.clip(1.4 - grad_v * 1.6, 0.0, 1.0)
    bio_mask = np.clip(0.35 + (1.0 - grad_v) * 0.55 + (nt_v - 0.45) * 0.75, 0.0, 0.92)
    alb_tidal = wet_conc * (1.0 - bio_mask[..., None]) + algae_col * bio_mask[..., None]
    alb_tidal = alb_tidal * (1.0 - barnacle[..., None]) + np.array([0.46, 0.44, 0.38]) * barnacle[..., None]
    h_tidal = np.clip(nt1 * 0.45 + nt_v * 0.25 + barnacle * 0.45, 0.0, 1.0)
    rgh_tidal = np.clip(0.28 + grad_v * 0.34 + barnacle * 0.28, 0.22, 0.86)
    mats["conc_tidal"] = ec.make_gltf_pbr(
        "Hbr_ConcTidal", alb_tidal, rgh_tidal,
        ec._height_to_normal(h_tidal, 4.8), normal_strength=1.15)

    # 4) Submerged Marine Concrete Caisson
    ns1 = ec._fbm(S, S, 6, 4, seed=721)
    ns_s = ec._fbm(S, S, 16, 3, seed=722, scale_y=0.25)
    fseam = np.clip(
        (np.abs((xx * 2.0) % 1.0 - 0.5) > 0.492).astype(np.float32) +
        (np.abs((yy * 4.0) % 1.0 - 0.5) > 0.490).astype(np.float32), 0.0, 1.0)
    tx = ((xx * 4.0) % 1.0) - 0.5
    ty = ((yy * 8.0) % 1.0) - 0.5
    hole = (tx * tx + ty * ty < 0.0020).astype(np.float32)
    alb_sub = ec._srgb_mix((0.24, 0.27, 0.25), (0.37, 0.39, 0.36), ns1)
    slime = np.clip((ns_s - 0.48) * 2.4, 0.0, 0.55)
    alb_sub = alb_sub * (1.0 - slime[..., None]) + np.array([0.13, 0.18, 0.11]) * slime[..., None]
    alb_sub *= (1.0 - fseam[..., None] * 0.34 - hole[..., None] * 0.40)
    h_sub = np.clip(ns1 * 0.70 + 0.20 - fseam * 0.40 - hole * 0.45, 0.0, 1.0)
    mats["conc_submerged"] = ec.make_gltf_pbr(
        "Hbr_ConcSubmerged", alb_sub, 0.56 + (1.0 - ns1) * 0.22,
        ec._height_to_normal(h_sub, 4.0), normal_strength=1.0)

    # 5) Weathered Aegean Ashlar Limestone Masonry
    rows, cols = 6, 4
    row_i = np.floor(yy * rows).astype(np.int32)
    x_stagger = (xx * cols + (row_i % 2) * 0.5) % 1.0
    y_cell = (yy * rows) % 1.0
    col_i = np.floor((xx * cols + (row_i % 2) * 0.5) % cols).astype(np.int32)
    mortar = ((x_stagger < 0.032) | (x_stagger > 0.968) | (y_cell < 0.055) | (y_cell > 0.945)).astype(np.float32)
    rng_st = np.random.default_rng(731)
    blk_var = rng_st.uniform(-0.08, 0.08, (rows, cols)).astype(np.float32)
    bv = blk_var[row_i % rows, col_i % cols]
    nst = ec._fbm(S, S, 12, 4, seed=732)
    alb_stone = ec._srgb_mix((0.47, 0.45, 0.39), (0.67, 0.64, 0.56), np.clip(nst + bv, 0.0, 1.0))
    alb_stone = alb_stone * (1.0 - mortar[..., None]) + np.array([0.32, 0.31, 0.28]) * mortar[..., None]
    h_stone = np.clip(0.75 + nst * 0.22 + bv * 0.35 - mortar * 0.65, 0.0, 1.0)
    mats["stone_masonry"] = ec.make_gltf_pbr(
        "Hbr_StoneMasonry", alb_stone, 0.78 + mortar * 0.16,
        ec._height_to_normal(h_stone, 5.2), normal_strength=1.15)

    # 6) Whitewashed Mediterranean Coastal Stucco
    nw = ec._fbm(S, S, 10, 4, seed=741)
    nw2 = ec._fbm(S, S, 28, 3, seed=742)
    alb_stucco = ec._srgb_mix((0.79, 0.79, 0.75), (0.91, 0.90, 0.86), nw * 0.65 + nw2 * 0.35)
    mats["white_stucco"] = ec.make_gltf_pbr(
        "Hbr_WhiteStucco", alb_stucco, 0.74 + nw2 * 0.14,
        ec._height_to_normal(nw * 0.4 + nw2 * 0.6, 2.2), normal_strength=0.65)

    # 7) Maritime Navy Fascia & Trim Paint
    nnv = ec._fbm(S, S, 12, 3, seed=745)
    alb_navy = ec._srgb_mix((0.08, 0.20, 0.38), (0.14, 0.29, 0.49), nnv)
    mats["navy_trim"] = ec.make_gltf_pbr(
        "Hbr_NavyTrim", alb_navy, 0.36 + nnv * 0.14,
        ec._height_to_normal(nnv, 1.4), metallic=0.22, coat=0.20, normal_strength=0.45)

    # 8) Corrugated Galvanized Industrial Roof & Bay Door Metal
    nr1 = ec._fbm(S, S, 10, 4, seed=751)
    corr_wave = 0.5 + 0.5 * np.sin(xx * 24.0 * 2.0 * math.pi)
    rust_sp = np.clip((ec._fbm(S, S, 14, 4, seed=752) - 0.65) * 3.8, 0.0, 0.55)
    alb_roof = ec._srgb_mix((0.34, 0.38, 0.41), (0.50, 0.54, 0.57), nr1 * 0.65 + corr_wave * 0.35)
    alb_roof = alb_roof * (1.0 - rust_sp[..., None]) + np.array([0.44, 0.22, 0.11]) * rust_sp[..., None]
    h_roof = corr_wave * 0.75 + nr1 * 0.25
    mats["roof_corrugated"] = ec.make_gltf_pbr(
        "Hbr_RoofCorrugated", alb_roof, 0.42 + rust_sp * 0.38,
        ec._height_to_normal(h_roof, 6.2), metallic=0.58, normal_strength=1.15)

    door_wave = 0.5 + 0.5 * np.sin(yy * 28.0 * 2.0 * math.pi)
    alb_door = ec._srgb_mix((0.28, 0.32, 0.36), (0.42, 0.46, 0.50), nr1 * 0.55 + door_wave * 0.45)
    mats["bay_door_steel"] = ec.make_gltf_pbr(
        "Hbr_BayDoorSteel", alb_door, 0.44 + (1.0 - door_wave) * 0.14,
        ec._height_to_normal(door_wave * 0.8 + nr1 * 0.2, 5.5), metallic=0.62, normal_strength=1.05)

    # 9) Industrial Gantry Crane Yellow Painted Steel
    nyc = ec._fbm(S, S, 8, 4, seed=761)
    nyc_w = np.clip((ec._fbm(S, S, 14, 3, seed=762) - 0.62) * 3.0, 0.0, 0.45)
    alb_yc = ec._srgb_mix((0.78, 0.54, 0.06), (0.94, 0.70, 0.10), nyc)
    alb_yc = alb_yc * (1.0 - nyc_w[..., None]) + np.array([0.36, 0.24, 0.12]) * nyc_w[..., None]
    mats["yellow_crane"] = ec.make_gltf_pbr(
        "Hbr_YellowCrane", alb_yc, 0.32 + nyc_w * 0.42,
        ec._height_to_normal(nyc * 0.6 + nyc_w * 0.4, 2.2),
        metallic=0.18, coat=0.22, normal_strength=0.65)

    # 10) Galvanized Structural Steel, Dark Cast Iron & Chrome
    ng = ec._fbm(S, S, 18, 4, seed=771)
    alb_galv = ec._srgb_mix((0.46, 0.50, 0.53), (0.66, 0.70, 0.72), ng)
    mats["steel_galv"] = ec.make_gltf_pbr(
        "Hbr_SteelGalv", alb_galv, 0.30 + ng * 0.18,
        ec._height_to_normal(ng, 1.8), metallic=0.80, normal_strength=0.55)

    nci = ec._fbm(S, S, 14, 4, seed=772)
    alb_ci = ec._srgb_mix((0.14, 0.16, 0.18), (0.25, 0.27, 0.30), nci)
    mats["steel_dark"] = ec.make_gltf_pbr(
        "Hbr_CastIron", alb_ci, 0.42 + nci * 0.22,
        ec._height_to_normal(nci, 2.6), metallic=0.76, normal_strength=0.75)

    mats["steel_chrome"] = ec.make_gltf_pbr(
        "Hbr_ChromeRam", base_color=(0.82, 0.85, 0.88, 1.0), metallic=0.95, roughness=0.14)

    # 11) Weathered Creosote Timber Pilings & Cargo Pallet Wood
    ntb = ec._fbm(S, S, 24, 4, seed=781, scale_y=0.14)
    ntb2 = ec._fbm(S, S, 44, 3, seed=782, scale_y=0.25)
    h_timb = ntb * 0.7 + ntb2 * 0.3
    alb_timb = ec._srgb_mix((0.18, 0.13, 0.09), (0.34, 0.26, 0.18), h_timb)
    mats["timber_piling"] = ec.make_gltf_pbr(
        "Hbr_TimberPiling", alb_timb, 0.78 + (1.0 - h_timb) * 0.16,
        ec._height_to_normal(h_timb, 5.2), normal_strength=1.15)
    alb_pal = ec._srgb_mix((0.46, 0.35, 0.22), (0.62, 0.50, 0.34), h_timb)
    mats["wood_pallet"] = ec.make_gltf_pbr(
        "Hbr_WoodPallet", alb_pal, 0.80 + (1.0 - h_timb) * 0.14,
        ec._height_to_normal(h_timb, 3.0), normal_strength=0.75)

    # 12) Heavy Scuffed Black Dock Rubber Fender
    nrb = ec._fbm(256, 256, 14, 3, seed=785)
    alb_rub = ec._srgb_mix((0.06, 0.065, 0.07), (0.14, 0.145, 0.15), nrb)
    mats["rubber_fender"] = ec.make_gltf_pbr(
        "Hbr_RubberFender", alb_rub, 0.64 + nrb * 0.18,
        ec._height_to_normal(nrb, 2.4), normal_strength=0.75)

    # 13) Braided Natural Hemp Mooring Rope
    ur = np.linspace(0.0, 1.0, 256, endpoint=False, dtype=np.float32)
    rx, ry = np.meshgrid(ur, ur)
    strand = 0.5 + 0.5 * np.sin((rx * 12.0 + ry * 12.0) * 2.0 * math.pi)
    nrp = ec._fbm(256, 256, 16, 3, seed=788)
    alb_rope = ec._srgb_mix((0.44, 0.34, 0.21), (0.66, 0.55, 0.38), strand * 0.65 + nrp * 0.35)
    mats["hemp_rope"] = ec.make_gltf_pbr(
        "Hbr_HempRope", alb_rope, 0.84 + (1.0 - strand) * 0.12,
        ec._height_to_normal(strand * 0.8 + nrp * 0.2, 4.5), normal_strength=1.05)

    # 14) Hazard Yellow-Black Diagonal Safety Stripes
    band = (((xx * 4.0 + yy * 4.0) % 1.0) < 0.5).astype(np.float32)
    wear_h = 0.86 + 0.14 * ec._fbm(S, S, 16, 3, seed=791)
    alb_haz = ec._srgb_mix((0.09, 0.10, 0.11), (0.93, 0.72, 0.07), band) * wear_h[..., None]
    mats["hazard_curb"] = ec.make_gltf_pbr(
        "Hbr_HazardCurb", alb_haz, 0.48 + (1.0 - wear_h) * 0.3,
        ec._height_to_normal(wear_h, 1.8), normal_strength=0.5)

    # 15) 5 Maritime Shipping Container Painted Steel Materials
    cont_colors = {
        "cont_orange": ((0.74, 0.28, 0.08), (0.89, 0.38, 0.13), 801),
        "cont_navy":   ((0.09, 0.32, 0.54), (0.16, 0.45, 0.69), 802),
        "cont_teal":   ((0.09, 0.44, 0.41), (0.16, 0.58, 0.53), 803),
        "cont_red":    ((0.60, 0.14, 0.12), (0.77, 0.21, 0.18), 804),
        "cont_amber":  ((0.76, 0.46, 0.08), (0.91, 0.59, 0.14), 805),
    }
    for key, (c1, c2, sd) in cont_colors.items():
        nc1 = ec._fbm(S, S, 8, 4, seed=sd)
        nrst = np.clip((ec._fbm(S, S, 14, 3, seed=sd + 50) - 0.68) * 3.4, 0.0, 0.48)
        alb_c = ec._srgb_mix(c1, c2, nc1)
        alb_c = alb_c * (1.0 - nrst[..., None]) + np.array([0.38, 0.18, 0.09]) * nrst[..., None]
        mats[key] = ec.make_gltf_pbr(
            f"Hbr_{key}", alb_c, 0.42 + nrst * 0.38,
            ec._height_to_normal(nc1 * 0.5 + nrst * 0.5, 2.5),
            metallic=0.32, normal_strength=0.65)

    # 16) Marine Diesel Tank Painted Industrial Cream-Grey Steel
    nft = ec._fbm(S, S, 10, 3, seed=815)
    alb_ft = ec._srgb_mix((0.68, 0.70, 0.69), (0.80, 0.82, 0.80), nft)
    mats["fuel_tank"] = ec.make_gltf_pbr(
        "Hbr_FuelTank", alb_ft, 0.34 + nft * 0.16,
        ec._height_to_normal(nft, 1.5), metallic=0.40, coat=0.20, normal_strength=0.45)

    # 17) SOLAS Orange, Reflective Tape, Shore-Power Orange Cable, HDPE Drum Blue, Beacon Paints
    mats["solas_orange"] = ec.make_gltf_pbr(
        "Hbr_SolasOrange", base_color=(0.95, 0.31, 0.05, 1.0), roughness=0.28, coat=0.35)
    mats["solas_tape"] = ec.make_gltf_pbr(
        "Hbr_SolasTape", base_color=(0.95, 0.96, 0.97, 1.0), roughness=0.14, coat=0.5,
        emission_color=(0.92, 0.96, 1.0, 1.0), emission_strength=0.18)
    mats["cable_orange"] = ec.make_gltf_pbr(
        "Hbr_CableOrange", base_color=(0.96, 0.38, 0.04, 1.0), roughness=0.38, coat=0.15)
    mats["drum_blue"] = ec.make_gltf_pbr(
        "Hbr_DrumBlue", base_color=(0.08, 0.36, 0.72, 1.0), roughness=0.34, coat=0.25)
    mats["beacon_red"] = ec.make_gltf_pbr(
        "Hbr_BeaconRed", base_color=(0.82, 0.12, 0.12, 1.0), roughness=0.32, metallic=0.15, coat=0.28)
    mats["beacon_green"] = ec.make_gltf_pbr(
        "Hbr_BeaconGreen", base_color=(0.10, 0.58, 0.28, 1.0), roughness=0.32, metallic=0.15, coat=0.28)
    mats["beacon_white"] = ec.make_gltf_pbr(
        "Hbr_BeaconWhite", base_color=(0.90, 0.91, 0.89, 1.0), roughness=0.34, metallic=0.10, coat=0.25)
    mats["copper_aged"] = ec.make_gltf_pbr(
        "Hbr_CopperAged", base_color=(0.24, 0.44, 0.38, 1.0), metallic=0.68, roughness=0.42)

    # 18) Photorealistic Architectural Marine Window Glass (`HarborWin_*`!)
    # Deep glossy ocean-slate glass with warm interior gradient & subtle emission for Godot night boost!
    uw = np.linspace(0.0, 1.0, 256, endpoint=False, dtype=np.float32)
    wx_g, wy_g = np.meshgrid(uw, uw)
    # Row 0 = top of window -> sky reflection cool slate; bottom = warm interior room glow
    blinds = 0.5 + 0.5 * np.sin(wy_g * 22.0 * 2.0 * math.pi)
    nw_g = ec._fbm(256, 256, 6, 3, seed=822)
    cool_glass = ec._srgb_mix((0.06, 0.13, 0.19), (0.14, 0.25, 0.33), np.clip(nw_g * 0.6 + (1.0 - wy_g) * 0.5, 0, 1))
    warm_room = ec._srgb_mix((0.26, 0.22, 0.14), (0.48, 0.38, 0.21), np.clip(wy_g * 0.85 + blinds * 0.15, 0, 1))
    room_mix = np.clip((wy_g - 0.18) * 0.72, 0.0, 0.55)
    alb_win = cool_glass * (1.0 - room_mix[..., None]) + warm_room * room_mix[..., None]
    # Edge frame shadow vignette
    edge_v = np.clip(np.minimum.reduce([wx_g, 1.0 - wx_g, wy_g, 1.0 - wy_g]) * 14.0, 0.25, 1.0)
    alb_win *= edge_v[..., None]
    mats["win_warm"] = ec.make_gltf_pbr(
        "Hbr_WinWarm", alb_win, roughness=0.05, metallic=0.16, coat=1.0,
        emission_color=(1.0, 0.78, 0.42, 1.0), emission_strength=0.18)

    # Emissive Globes, Status Dome & Fresnel Lenses
    mats["lamp_globe"] = ec.make_gltf_pbr(
        "Hbr_LampGlobe", base_color=(1.0, 0.91, 0.72, 1.0),
        roughness=0.14, coat=0.60,
        emission_color=(1.0, 0.84, 0.52, 1.0), emission_strength=1.5)
    mats["service_dome"] = ec.make_gltf_pbr(
        "Hbr_ServiceDome", base_color=(0.14, 0.98, 0.78, 1.0),
        roughness=0.10, coat=0.70,
        emission_color=(0.12, 0.98, 0.76, 1.0), emission_strength=3.6)
    mats["lens_port"] = ec.make_gltf_pbr(
        "Hbr_LensPort", base_color=(0.98, 0.16, 0.12, 1.0),
        roughness=0.06, coat=0.90,
        emission_color=(1.0, 0.18, 0.12, 1.0), emission_strength=4.5)
    mats["lens_stbd"] = ec.make_gltf_pbr(
        "Hbr_LensStbd", base_color=(0.14, 0.96, 0.42, 1.0),
        roughness=0.06, coat=0.90,
        emission_color=(0.14, 0.98, 0.44, 1.0), emission_strength=4.5)
    mats["avi_red"] = ec.make_gltf_pbr(
        "Hbr_AviationRed", base_color=(0.98, 0.14, 0.10, 1.0),
        roughness=0.12, emission_color=(1.0, 0.16, 0.10, 1.0), emission_strength=3.8)
    mats["panel_gauge"] = ec.make_gltf_pbr(
        "Hbr_PanelGauge", base_color=(0.06, 0.14, 0.18, 1.0),
        roughness=0.15, emission_color=(0.18, 0.85, 0.72, 1.0), emission_strength=0.95)

    # 19) Custom 1024x384 High-Contrast Service Berth Apron Pad Texture
    mats["service_apron"] = _make_service_apron_material()

    # 20) Custom Coastal Signage Materials
    mats["sign_service"] = make_sign_mat(
        "Hbr_SignService",
        ["SERVİS / ŞARJ İSKELESİ", "BATARYA • ONARIM • İKMAL"],
        bg=(0.07, 0.19, 0.34), fg=(0.76, 0.99, 0.92), accent=(0.95, 0.74, 0.08),
        w=512, h=192, roughness=0.28, emit=0.22)
    mats["sign_port"] = make_sign_mat(
        "Hbr_SignPort",
        ["ANA LİMAN", "DENİZ ARAŞTIRMA ÜSSÜ"],
        bg=(0.09, 0.22, 0.40), fg=(0.95, 0.96, 0.94), accent=(0.92, 0.72, 0.10),
        w=512, h=176, roughness=0.36, emit=0.0)
    mats["sign_fuel"] = make_sign_mat(
        "Hbr_SignFuel",
        ["DİZEL İKMAL"],
        bg=(0.76, 0.14, 0.12), fg=(0.97, 0.97, 0.95), accent=(0.96, 0.78, 0.10),
        w=320, h=112, roughness=0.32, emit=0.0)
    mats["sign_dive"] = make_sign_mat(
        "Hbr_SignDiveGuide",
        ["VANA", "6.2M"],
        bg=(0.92, 0.72, 0.08), fg=(0.08, 0.09, 0.10), accent=(0.08, 0.09, 0.10),
        w=256, h=192, roughness=0.38, emit=0.0)

    # 21) Preview-only rippled Aegean sea surface & sandy seabed (NOT exported!)
    nw_w = ec._fbm(512, 512, 18, 4, seed=895) * 0.65 + ec._fbm(512, 512, 42, 3, seed=896) * 0.35
    mats["_preview_water"] = ec.make_gltf_pbr(
        "_PreviewAegeanWater", base_color=(0.04, 0.23, 0.34, 0.72),
        normal_arr=ec._height_to_normal(nw_w, 2.2), normal_strength=0.38,
        roughness=0.14, coat=0.65, alpha_blend=True, double_sided=True)
    nsd = ec._fbm(256, 256, 8, 3, seed=899)
    mats["_preview_seabed"] = ec.make_gltf_pbr(
        "_PreviewSeabed", ec._srgb_mix((0.28, 0.28, 0.22), (0.44, 0.42, 0.34), nsd), roughness=0.90)

    return mats


def _make_service_apron_material():
    """High-contrast 1024x384 apron pad (10.4m along U/Z, 3.1m along V/X)."""
    W, H = 1024, 384
    n = ec._fbm(W, H, 12, 4, seed=851)
    img = ec._srgb_mix((0.15, 0.18, 0.21), (0.23, 0.26, 0.29), n)

    u = np.linspace(0.0, 1.0, W, endpoint=False, dtype=np.float32)
    v = np.linspace(0.0, 1.0, H, endpoint=False, dtype=np.float32)
    uu, vv = np.meshgrid(u, v)

    border = (uu < 0.042) | (uu > 0.958) | (vv < 0.095) | (vv > 0.905)
    stripe = (((uu * 24.0 + vv * 8.0) % 1.0) < 0.5)
    img[border & stripe] = np.array([0.94, 0.72, 0.06], dtype=np.float32)
    img[border & (~stripe)] = np.array([0.08, 0.09, 0.11], dtype=np.float32)

    in_b = ((uu > 0.055) & (uu < 0.945) & (vv > 0.125) & (vv < 0.875))
    cyan_line = in_b & (
        (uu < 0.066) | (uu > 0.934) | (vv < 0.152) | (vv > 0.848)
    )
    img[cyan_line] = np.array([0.14, 0.88, 0.72], dtype=np.float32)

    draw_text_tr(img, "SERVİS / ŞARJ İSKELESİ", 118, 96, 6, (0.98, 0.82, 0.18))
    draw_text_tr(img, "ROV • USV • İKMAL HATTI", 174, 210, 5, (0.64, 0.96, 0.88))

    wear = 0.88 + 0.14 * n
    img = np.clip(img * wear[..., None], 0.0, 1.0)
    return ec.make_gltf_pbr(
        "Hbr_ServiceApron", img, 0.62 + (1.0 - n) * 0.22,
        ec._height_to_normal(n, 2.4), normal_strength=0.65)


# ---------------------------------------------------------------------------
# Efficient Game-Ready Geometry Helpers (1-Segment Crisp Chamfer = 44 tris!)
# ---------------------------------------------------------------------------
def add_cbox(name, size_g, pos_g, mat, col, parent=None, rot_deg_g=(0, 0, 0),
             chamfer=0.0, uv_scale=0.5, cast_shadow=True):
    """Box with optional 1-segment crisp chamfer (44 tris vs 196 tris for 2-seg bevel)."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector((size_g[0], size_g[2], size_g[1])), verts=bm.verts)
    if chamfer > 0.0005:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=chamfer, segments=1,
                        affect='EDGES', clamp_overlap=True, profile=0.5)
    return ec.finalize_bmesh(name, bm, mat, col, parent, pos_g, rot_deg_g,
                             smooth=False, uv_scale=uv_scale, cast_shadow=cast_shadow)


def add_panel_quad(name, pos_g, rot_deg_g, w, h, mat, col, parent=None):
    """Upright single-sided textured quad facing local Godot +Z (un-mirrored L->R)."""
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()
    hw, hh = w * 0.5, h * 0.5
    verts = [
        bm.verts.new((-hw, 0.0, -hh)),
        bm.verts.new(( hw, 0.0, -hh)),
        bm.verts.new(( hw, 0.0,  hh)),
        bm.verts.new((-hw, 0.0,  hh)),
    ]
    f = bm.faces.new(verts)
    for loop, uvc in zip(f.loops, [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]):
        loop[uv].uv = uvc
    return ec.finalize_bmesh(name, bm, mat, col, parent, pos_g=pos_g, rot_deg_g=rot_deg_g,
                             smooth=False, auto_uv=False)


def add_win_quad(name, pos_g, rot_deg_g, w, h, mat, col, parent=None):
    """Upright window glass pane facing local Godot +Z with 0..1 UVs so interior gradient reads top-to-bottom!"""
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()
    hw, hh = w * 0.5, h * 0.5
    verts = [
        bm.verts.new((-hw, 0.0, -hh)),
        bm.verts.new(( hw, 0.0, -hh)),
        bm.verts.new(( hw, 0.0,  hh)),
        bm.verts.new((-hw, 0.0,  hh)),
    ]
    f = bm.faces.new(verts)
    for loop, uvc in zip(f.loops, [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]):
        loop[uv].uv = uvc
    return ec.finalize_bmesh(name, bm, mat, col, parent, pos_g=pos_g, rot_deg_g=rot_deg_g,
                             smooth=False, auto_uv=False)


def add_torus_mesh(name, r_maj, r_min, pos_g, mat, col, parent=None,
                   rot_deg_g=(0, 0, 0), n_maj=16, n_min=7, uv_scale=2.0):
    bm = bmesh.new()
    rings = []
    for i in range(n_maj):
        a = (i / n_maj) * 2.0 * math.pi
        ca, sa = math.cos(a), math.sin(a)
        ring = []
        for j in range(n_min):
            b = (j / n_min) * 2.0 * math.pi
            rr = r_maj + r_min * math.cos(b)
            ring.append(bm.verts.new((ca * rr, sa * rr, r_min * math.sin(b))))
        rings.append(ring)
    for i in range(n_maj):
        in_ = (i + 1) % n_maj
        for j in range(n_min):
            jn = (j + 1) % n_min
            bm.faces.new((rings[i][j], rings[in_][j], rings[in_][jn], rings[i][jn]))
    return ec.finalize_bmesh(name, bm, mat, col, parent, pos_g, rot_deg_g,
                             smooth=True, smooth_angle_deg=55.0, uv_scale=uv_scale)


def add_tube_path(name, pts_g, radius, mat, col, parent=None, segs=8, cap=True, uv_scale=1.5):
    pts = [ec.g2b(p) for p in pts_g]
    bm = bmesh.new()
    rings = []
    prev_sx = None
    for k, p in enumerate(pts):
        if k == 0:
            t = (pts[1] - pts[0]).normalized()
        elif k == len(pts) - 1:
            t = (pts[-1] - pts[-2]).normalized()
        else:
            t = ((pts[k] - pts[k - 1]).normalized() + (pts[k + 1] - pts[k]).normalized()).normalized()
            if t.length < 1e-4:
                t = (pts[k + 1] - pts[k]).normalized()
        if prev_sx is None:
            up = Vector((0, 0, 1)) if abs(t.z) < 0.90 else Vector((1, 0, 0))
            sx = t.cross(up).normalized()
        else:
            sx = prev_sx - t * prev_sx.dot(t)
            if sx.length < 1e-4:
                up = Vector((0, 0, 1)) if abs(t.z) < 0.90 else Vector((1, 0, 0))
                sx = t.cross(up).normalized()
            sx.normalize()
        prev_sx = sx
        sy = sx.cross(t).normalized()
        ring = []
        for i in range(segs):
            a = (i / segs) * 2.0 * math.pi
            ring.append(bm.verts.new(p + (sx * math.cos(a) + sy * math.sin(a)) * radius))
        rings.append(ring)
    for k in range(len(rings) - 1):
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((rings[k][i], rings[k + 1][i], rings[k + 1][j], rings[k][j]))
    if cap:
        bm.faces.new(rings[0][::-1])
        bm.faces.new(rings[-1])
    return ec.finalize_bmesh(name, bm, mat, col, parent, smooth=True, smooth_angle_deg=55.0, uv_scale=uv_scale)


def _bm_add_strut(bm, p0_g, p1_g, r0, r1=None, segs=6):
    """Appends a cylinder strut between two Godot points into an existing bmesh."""
    a, b = ec.g2b(p0_g), ec.g2b(p1_g)
    d = b - a
    length = d.length
    if length < 1e-4:
        return
    q = d.normalized().to_track_quat('Z', 'Y').to_matrix().to_4x4()
    m = Matrix.Translation((a + b) * 0.5) @ q
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs,
                          radius1=r0, radius2=(r0 if r1 is None else r1), depth=length, matrix=m)


def _bm_add_box(bm, size_g, pos_g, rot_deg_g=(0, 0, 0)):
    """Appends an oriented box in Godot coords into an existing bmesh."""
    m = Matrix.Translation(ec.g2b(pos_g)) @ ec.grot_to_bmat(rot_deg_g).to_4x4() @ Matrix.Diagonal((size_g[0], size_g[2], size_g[1], 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=m)


def add_tiered_quay_block(prefix, x0, x1, z0, z1, y_top, mats, col, parent):
    cx = (x0 + x1) * 0.5
    cz = (z0 + z1) * 0.5
    sx = x1 - x0
    sz = z1 - z0
    add_cbox(f"{prefix}_Submerged", (sx, 20.30, sz), (cx, -10.85, cz),
             mats["conc_submerged"], col, parent, uv_scale=0.16)
    add_cbox(f"{prefix}_TidalBand", (sx, 1.05, sz), (cx, -0.175, cz),
             mats["conc_tidal"], col, parent, uv_scale=0.38)
    h_top = y_top - 0.35
    add_cbox(f"{prefix}_DeckSlab", (sx, h_top, sz), (cx, 0.35 + h_top * 0.5, cz),
             mats["conc_deck"], col, parent, chamfer=0.035, uv_scale=0.22)


# ---------------------------------------------------------------------------
# 1) Concrete Quays, Storm Parapet, Coping, Ladders, Valve Shelf & Hardware
# ---------------------------------------------------------------------------
def build_quays_and_hardware(mats, col, root):
    grp = ec.add_empty("Quays_And_Hardware", (0, 0, 0), col, root, size=0.8)

    # Exact non-overlapping trimmed footprints matching Godot colliders:
    add_tiered_quay_block("WestQuay", -32.0, -14.0, -24.0, 22.0, 0.95, mats, col, grp)
    add_tiered_quay_block("EastPier", 14.0, 30.0, -18.0, 22.0, 0.85, mats, col, grp)
    add_tiered_quay_block("SouthQuay", -32.0, 30.0, 22.0, 32.0, 0.95, mats, col, grp)

    # Concrete transition step between South Back Quay (+0.95) and East Pier (+0.85)
    add_cbox("EastSouthTransitionStep", (15.8, 0.10, 0.45), (22.0, 0.90, 22.22),
             mats["stone_masonry"], col, grp, chamfer=0.015, uv_scale=0.45)

    # Beveled stone coping along outer edges
    add_cbox("WestCopingNorth", (18.0, 0.14, 0.55), (-23.0, 0.89, -23.75),
             mats["stone_masonry"], col, grp, chamfer=0.025, uv_scale=0.4)
    add_cbox("EastCopingNorth", (16.0, 0.14, 0.55), (22.0, 0.79, -17.75),
             mats["stone_masonry"], col, grp, chamfer=0.025, uv_scale=0.4)
    add_cbox("EastCopingOuter", (0.55, 0.14, 40.0), (29.75, 0.79, 2.0),
             mats["stone_masonry"], col, grp, chamfer=0.025, uv_scale=0.35)

    # Outer West Storm Parapet Wall (x=-31.2, y=0.95..1.69, z=-24..+28) + limestone capstones
    add_cbox("WestParapetBody", (1.56, 0.64, 52.0), (-31.2, 1.27, 2.0),
             mats["conc_parapet"], col, grp, chamfer=0.02, uv_scale=0.25)
    bm_caps = bmesh.new()
    n_caps = 13
    cap_len = 52.0 / n_caps
    for ci in range(n_caps):
        cz = -24.0 + (ci + 0.5) * cap_len
        _bm_add_box(bm_caps, (1.72, 0.12, cap_len - 0.04), (-31.2, 1.65, cz))
    for ez in (-23.5, 27.5):
        _bm_add_box(bm_caps, (1.84, 0.92, 1.10), (-31.2, 1.41, ez))
    ec.finalize_bmesh("WestParapetCaps", bm_caps, mats["stone_masonry"], col, grp, uv_scale=0.45)

    # Safety Yellow-Black Hazard Edge Curbs (zero z-fight with Service Berth at z=-10.3..+0.3!)
    add_cbox("WestCurb_N", (0.44, 0.12, 13.70), (-14.22, 1.00, -17.15),
             mats["hazard_curb"], col, grp, chamfer=0.015, uv_scale=0.55)
    add_cbox("WestCurb_S", (0.44, 0.12, 21.70), (-14.22, 1.00, 11.15),
             mats["hazard_curb"], col, grp, chamfer=0.015, uv_scale=0.55)
    add_cbox("EastCurb", (0.44, 0.12, 40.0), (14.22, 0.90, 2.0),
             mats["hazard_curb"], col, grp, chamfer=0.015, uv_scale=0.55)
    add_cbox("SouthCurb", (28.0, 0.12, 0.44), (0.0, 1.00, 22.22),
             mats["hazard_curb"], col, grp, chamfer=0.015, uv_scale=0.55)

    # 4 Recessed Concrete Marine Boarding Ladder Alcoves (2 West, 2 East)
    _build_ladder_alcove("Ladder_W1", (-14.0, 0.95, -15.2), +1.0, mats, col, grp)
    _build_ladder_alcove("Ladder_W2", (-14.0, 0.95, +9.4), +1.0, mats, col, grp)
    _build_ladder_alcove("Ladder_E1", (14.0, 0.85, -10.0), -1.0, mats, col, grp)
    _build_ladder_alcove("Ladder_E2", (14.0, 0.85, +14.5), -1.0, mats, col, grp)

    # Submerged Harbor Intake Valve Shelf (exact: x=-11.8, y=-13.6, z=+5.0, top y=-6.2)
    _build_submerged_valve_shelf(mats, col, grp)

    # Quay Hardware: Weathered Timber Pilings, Heavy Rubber Fenders, Cast-Iron Bollards + Coiled Ropes
    west_piling_zs = [-20.0, -12.0, -4.0, 4.0, 12.0, 20.0]
    east_piling_zs = [-16.0, -12.0, -4.0, 4.0, 12.0, 20.0]
    for i, pz in enumerate(west_piling_zs):
        _build_timber_piling(f"Piling_W_{i}", (-13.84, 0.95, pz), +1.0, mats, col, grp)
        _build_bollard(f"Bollard_W_{i}", (-14.55, 0.95, pz), with_rope=(i in (0, 2, 4)),
                       rope_seed=10 + i, mats=mats, col=col, parent=grp)
    for i, pz in enumerate(east_piling_zs):
        _build_timber_piling(f"Piling_E_{i}", (13.84, 0.85, pz), -1.0, mats, col, grp)
        _build_bollard(f"Bollard_E_{i}", (14.55, 0.85, pz), with_rope=(i in (1, 3, 5)),
                       rope_seed=20 + i, mats=mats, col=col, parent=grp)
    for i, bx in enumerate([-5.5, 2.5, 10.5]):
        _build_bollard(f"Bollard_S_{i}", (bx, 0.95, 22.55), with_rope=(i == 1),
                       rope_seed=30 + i, mats=mats, col=col, parent=grp)

    for i, fz in enumerate([-17.5, -9.5, -1.5, 6.5, 14.5]):
        _build_rubber_fender(f"Fender_W_{i}", (-13.88, 0.42, fz), yaw_deg=90.0, mats=mats, col=col, parent=grp)
    for i, fz in enumerate([-14.0, -6.0, 2.0, 10.0, 18.0]):
        _build_rubber_fender(f"Fender_E_{i}", (13.88, 0.36, fz), yaw_deg=-90.0, mats=mats, col=col, parent=grp)
    for i, fx in enumerate([-8.0, 0.0, 8.0]):
        _build_rubber_fender(f"Fender_S_{i}", (fx, 0.42, 21.88), yaw_deg=180.0, mats=mats, col=col, parent=grp)


def _build_ladder_alcove(name, wall_top_g, face_x_dir, mats, col, parent):
    wx, y_top, wz = wall_top_g
    bm_fr = bmesh.new()
    _bm_add_box(bm_fr, (0.14, 2.60, 0.14), (wx + face_x_dir * 0.05, y_top - 1.30, wz - 0.38))
    _bm_add_box(bm_fr, (0.14, 2.60, 0.14), (wx + face_x_dir * 0.05, y_top - 1.30, wz + 0.38))
    ec.finalize_bmesh(f"{name}_Frame", bm_fr, mats["conc_parapet"], col, parent, uv_scale=0.6)
    add_cbox(f"{name}_Backing", (0.04, 2.55, 0.64), (wx + face_x_dir * 0.01, y_top - 1.30, wz),
             mats["steel_dark"], col, parent, uv_scale=0.6)
    for tag, dz in [("L", -0.24), ("R", +0.24)]:
        pts = [
            (wx + face_x_dir * 0.11, y_top - 2.45, wz + dz),
            (wx + face_x_dir * 0.11, y_top + 0.68, wz + dz),
            (wx + face_x_dir * 0.04, y_top + 0.82, wz + dz),
            (wx - face_x_dir * 0.18, y_top + 0.85, wz + dz),
            (wx - face_x_dir * 0.36, y_top + 0.72, wz + dz),
            (wx - face_x_dir * 0.38, y_top + 0.00, wz + dz),
        ]
        add_tube_path(f"{name}_Rail_{tag}", pts, 0.024, mats["steel_galv"], col, parent, segs=6)
    bm_r = bmesh.new()
    for ri in range(8):
        ry = y_top - 2.25 + ri * 0.30
        _bm_add_strut(bm_r, (wx + face_x_dir * 0.11, ry, wz - 0.24),
                      (wx + face_x_dir * 0.11, ry, wz + 0.24), 0.016, segs=6)
    ec.finalize_bmesh(f"{name}_Rungs", bm_r, mats["yellow_crane"], col, parent, smooth=True)


def _build_submerged_valve_shelf(mats, col, parent):
    grp = ec.add_empty("HarborValveShelf_Grp", (-11.8, -6.2, 5.0), col, parent, size=0.5)
    add_cbox("HarborValveShelf_Body", (4.20, 14.40, 5.80), (-11.8, -13.80, 5.0),
             mats["conc_submerged"], col, grp, uv_scale=0.18)
    add_cbox("HarborValveShelf_Cap", (4.28, 0.40, 5.88), (-11.8, -6.40, 5.0),
             mats["conc_parapet"], col, grp, chamfer=0.04, uv_scale=0.28)
    add_cbox("IntakeScreenFrame", (0.16, 2.20, 3.20), (-9.68, -8.2, 5.0),
             mats["steel_dark"], col, grp, chamfer=0.02)
    bm_gr = bmesh.new()
    for bi in range(7):
        _bm_add_box(bm_gr, (0.10, 1.95, 0.06), (-9.60, -8.2, 3.7 + bi * 0.43))
    ec.finalize_bmesh("IntakeScreenBars", bm_gr, mats["steel_galv"], col, grp)
    # Flanged submerged intake manifold pipe stubs (keeping x=-11.9..-10.3 open for mission valves)
    for pi, pz in enumerate([3.55, 6.45]):
        ec.add_cyl(f"IntakePipe_{pi}", 0.26, 0.26, 1.65, (-13.18, -5.68, pz),
                   mats["steel_dark"], col, grp, rot_deg_g=(0, 0, 90), segs=14)
        for fi, fx in enumerate([-13.88, -12.42]):
            ec.add_cyl(f"IntakeFlange_{pi}_{fi}", 0.38, 0.38, 0.10, (fx, -5.68, pz),
                       mats["steel_galv"], col, grp, rot_deg_g=(0, 0, 90), segs=14)
        add_cbox(f"IntakeSaddle_{pi}", (0.36, 0.42, 0.68), (-13.0, -5.99, pz),
                 mats["conc_parapet"], col, grp, chamfer=0.02)
    # Vertical yellow-black dive guide marker strip down West Quay wall (x=-13.90, y=-2.5, z=+5.0)
    add_cbox("HarborDiveGuide_Strip", (0.14, 6.80, 0.36), (-13.90, -2.50, 5.0),
             mats["hazard_curb"], col, grp, chamfer=0.015, uv_scale=0.65)
    add_cbox("HarborDiveGuide_SignPlate", (0.16, 0.72, 0.96), (-13.88, -0.35, 5.0),
             mats["steel_dark"], col, grp)
    add_panel_quad("HarborDiveGuide_SignFace", (-13.79, -0.35, 5.0), (0, 90, 0),
                   0.88, 0.64, mats["sign_dive"], col, grp)


def _build_timber_piling(name, top_deck_g, face_x_dir, mats, col, parent):
    px, y_deck, pz = top_deck_g
    y_top = y_deck + 0.42
    h_sub = 21.0 - 0.65
    ec.add_cyl(f"{name}_Sub", 0.185, 0.168, h_sub, (px, -10.825, pz),
               mats["timber_piling"], col, parent, segs=9, uv_scale=0.4)
    ec.add_cyl(f"{name}_Tidal", 0.172, 0.164, 1.00, (px, -0.15, pz),
               mats["conc_tidal"], col, parent, segs=9, uv_scale=0.6)
    h_up = y_top - 0.35
    ec.add_cyl(f"{name}_Upper", 0.162, 0.150, h_up, (px, 0.35 + h_up * 0.5, pz),
               mats["timber_piling"], col, parent, segs=9, uv_scale=0.5)
    bm_cap = bmesh.new()
    bmesh.ops.create_cone(bm_cap, cap_ends=True, segments=9, radius1=0.162, radius2=0.03, depth=0.11,
                          matrix=Matrix.Translation(ec.g2b((px, y_top + 0.055, pz))))
    bmesh.ops.create_cone(bm_cap, cap_ends=True, segments=9, radius1=0.168, radius2=0.168, depth=0.10,
                          matrix=Matrix.Translation(ec.g2b((px, y_deck - 0.18, pz))))
    _bm_add_box(bm_cap, (0.20, 0.12, 0.14), (px - face_x_dir * 0.12, y_deck - 0.18, pz))
    ec.finalize_bmesh(f"{name}_Hardware", bm_cap, mats["steel_galv"], col, parent, smooth=True)


def _build_rubber_fender(name, pos_g, yaw_deg, mats, col, parent):
    yr = math.radians(yaw_deg)
    ca, sa = math.cos(yr), math.sin(yr)
    def loc(lx, ly, lz):
        return (pos_g[0] + lx * ca + lz * sa, pos_g[1] + ly, pos_g[2] - lx * sa + lz * ca)

    ec.add_cyl(f"{name}_Drum", 0.18, 0.18, 0.78, loc(0, 0, 0.12),
               mats["rubber_fender"], col, parent, rot_deg_g=(0, yaw_deg, 90), segs=10)
    bm_st = bmesh.new()
    _bm_add_box(bm_st, (0.92, 0.44, 0.06), loc(0, 0, -0.02), (0, yaw_deg, 0))
    for sx in (-0.41, +0.41):
        _bm_add_box(bm_st, (0.05, 0.34, 0.24), loc(sx, 0, 0.09), (0, yaw_deg, 0))
    ec.finalize_bmesh(f"{name}_Brackets", bm_st, mats["steel_dark"], col, parent)
    bm_ch = bmesh.new()
    for sx in (-0.41, +0.41):
        _bm_add_strut(bm_ch, loc(sx, 0.16, 0.10), loc(sx * 1.15, 0.48, -0.04), 0.018, segs=6)
    ec.finalize_bmesh(f"{name}_Chains", bm_ch, mats["steel_galv"], col, parent, smooth=True)


def _build_bollard(name, deck_pos_g, with_rope, rope_seed, mats, col, parent):
    bx, by, bz = deck_pos_g
    bm = bmesh.new()
    _bm_add_box(bm, (0.38, 0.05, 0.38), (bx, by + 0.025, bz))
    bmesh.ops.create_cone(bm, cap_ends=True, segments=10, radius1=0.125, radius2=0.095, depth=0.28,
                          matrix=Matrix.Translation(ec.g2b((bx, by + 0.18, bz))))
    bmesh.ops.create_cone(bm, cap_ends=True, segments=10, radius1=0.145, radius2=0.135, depth=0.07,
                          matrix=Matrix.Translation(ec.g2b((bx, by + 0.33, bz))))
    _bm_add_strut(bm, (bx - 0.21, by + 0.27, bz), (bx + 0.21, by + 0.27, bz), 0.055, segs=8)
    ec.finalize_bmesh(name, bm, mats["steel_dark"], col, parent, smooth=True, smooth_angle_deg=35.0)
    if with_rope:
        add_torus_mesh(f"{name}_Wrap", 0.128, 0.024, (bx, by + 0.16, bz),
                       mats["hemp_rope"], col, parent, n_maj=12, n_min=6)
        rng = random.Random(rope_seed)
        ox = -0.42 if bx < -10 else (0.42 if bx > 10 else 0.0)
        oz = 0.42 if abs(bx) < 12 else rng.choice([-0.38, 0.38])
        for ci, r_coil in enumerate([0.14, 0.21]):
            add_torus_mesh(f"{name}_Coil_{ci}", r_coil, 0.025,
                           (bx + ox, by + 0.025, bz + oz),
                           mats["hemp_rope"], col, parent, n_maj=12, n_min=6)


# ---------------------------------------------------------------------------
# 2) Research Port Cargo Gantry Crane at (-23.0, 0.95, -6.0)
# ---------------------------------------------------------------------------
def build_gantry_crane(mats, col, root):
    cx, cy, cz = -23.0, 0.95, -6.0
    grp = ec.add_empty("HarborGantryCrane", (cx, cy, cz), col, root, size=0.6)

    # Embedded rail tracks on West Quay deck (gauge 3.72m: z = -14.5 .. +2.5)
    bm_rbed = bmesh.new()
    bm_rail = bmesh.new()
    bm_stops = bmesh.new()
    for rx in (cx - 1.86, cx + 1.86):
        _bm_add_box(bm_rbed, (0.36, 0.02, 17.0), (rx, cy + 0.01, cz))
        _bm_add_box(bm_rail, (0.10, 0.06, 17.0), (rx, cy + 0.04, cz))
        for ez in (cz - 8.4, cz + 8.4):
            _bm_add_box(bm_stops, (0.28, 0.32, 0.26), (rx, cy + 0.18, ez))
    ec.finalize_bmesh("CraneRailBeds", bm_rbed, mats["conc_parapet"], col, grp, uv_scale=0.5)
    ec.finalize_bmesh("CraneRails", bm_rail, mats["steel_dark"], col, grp, uv_scale=0.5)
    ec.finalize_bmesh("CraneRailStops", bm_stops, mats["hazard_curb"], col, grp, uv_scale=0.8)

    # Sill beams & bogie wheels
    bm_wheels = bmesh.new()
    for tag, rx in [("W", cx - 1.86), ("E", cx + 1.86)]:
        add_cbox(f"CraneSill_{tag}", (0.44, 0.42, 4.60), (rx, cy + 0.48, cz),
                 mats["yellow_crane"], col, grp, chamfer=0.02)
        for wz in (cz - 1.95, cz - 1.35, cz + 1.35, cz + 1.95):
            _bm_add_strut(bm_wheels, (rx - 0.07, cy + 0.20, wz), (rx + 0.07, cy + 0.20, wz), 0.18, segs=12)
    ec.finalize_bmesh("CraneBogieWheels", bm_wheels, mats["steel_dark"], col, grp, smooth=True)

    # 4 Braced Angled Steel A-Frame Portal Legs + Portal Beams + K-Braces (batched cleanly!)
    bot_pts = [
        (cx - 1.86, cy + 0.65, cz - 1.75),
        (cx + 1.86, cy + 0.65, cz - 1.75),
        (cx - 1.86, cy + 0.65, cz + 1.75),
        (cx + 1.86, cy + 0.65, cz + 1.75),
    ]
    top_pts = [
        (cx - 1.48, cy + 6.45, cz - 1.42),
        (cx + 1.48, cy + 6.45, cz - 1.42),
        (cx - 1.48, cy + 6.45, cz + 1.42),
        (cx + 1.48, cy + 6.45, cz + 1.42),
    ]
    mid_pts = [((b[0] + t[0]) * 0.5, cy + 3.45, (b[2] + t[2]) * 0.5) for b, t in zip(bot_pts, top_pts)]
    bm_frame = bmesh.new()
    for bp, tp in zip(bot_pts, top_pts):
        _bm_add_strut(bm_frame, bp, tp, 0.21, segs=8)
    for a, b in [(mid_pts[0], mid_pts[1]), (mid_pts[2], mid_pts[3]),
                 (mid_pts[0], mid_pts[2]), (mid_pts[1], mid_pts[3])]:
        _bm_add_strut(bm_frame, a, b, 0.16, segs=8)
    for m0, m1, t0, t1 in [
        (mid_pts[0], mid_pts[1], top_pts[0], top_pts[1]),
        (mid_pts[2], mid_pts[3], top_pts[2], top_pts[3]),
        (mid_pts[0], mid_pts[2], top_pts[0], top_pts[2]),
        (mid_pts[1], mid_pts[3], top_pts[1], top_pts[3]),
    ]:
        mid_top = ((t0[0] + t1[0]) * 0.5, t0[1] - 0.15, (t0[2] + t1[2]) * 0.5)
        _bm_add_strut(bm_frame, m0, mid_top, 0.085, segs=6)
        _bm_add_strut(bm_frame, m1, mid_top, 0.085, segs=6)

    # A-Frame Apex Pylon Struts
    boom_y = cy + 6.25
    apex_y = boom_y + 3.45
    apex_l = (cx - 0.55, apex_y, cz - 0.72)
    apex_r = (cx - 0.55, apex_y, cz + 0.72)
    _bm_add_strut(bm_frame, (cx - 1.48, boom_y + 0.25, cz - 1.35), apex_l, 0.13, segs=8)
    _bm_add_strut(bm_frame, (cx - 1.48, boom_y + 0.25, cz + 1.35), apex_r, 0.13, segs=8)
    _bm_add_strut(bm_frame, (cx + 1.48, boom_y + 0.25, cz - 1.35), apex_l, 0.13, segs=8)
    _bm_add_strut(bm_frame, (cx + 1.48, boom_y + 0.25, cz + 1.35), apex_r, 0.13, segs=8)
    ec.finalize_bmesh("CranePortalAndApex", bm_frame, mats["yellow_crane"], col, grp, smooth=True, uv_scale=0.35)

    # Exterior vertical steel access ladder up SW leg
    bm_clad = bmesh.new()
    lp0 = (cx - 2.08, cy + 0.65, cz + 1.75)
    lp1 = (cx - 1.72, boom_y + 0.30, cz + 1.42)
    for dz in (-0.18, +0.18):
        _bm_add_strut(bm_clad, (lp0[0], lp0[1], lp0[2] + dz), (lp1[0], lp1[1], lp1[2] + dz), 0.018, segs=6)
    for ri in range(15):
        t = (ri + 0.5) / 15.0
        lx = lp0[0] + (lp1[0] - lp0[0]) * t
        ly = lp0[1] + (lp1[1] - lp0[1]) * t
        lz = lp0[2] + (lp1[2] - lp0[2]) * t
        _bm_add_strut(bm_clad, (lx, ly, lz - 0.18), (lx, ly, lz + 0.18), 0.012, segs=5)
    ec.finalize_bmesh("CraneAccessLadder", bm_clad, mats["steel_galv"], col, grp, smooth=True)

    # Upper Cantilevered Waterside Twin Box-Girder Boom (x: -26.8 .. -10.8)
    boom_x0, boom_x1 = cx - 3.80, cx + 12.20
    boom_cx = (boom_x0 + boom_x1) * 0.5
    boom_len = boom_x1 - boom_x0
    for tag, dz in [("N", -0.68), ("S", +0.68)]:
        add_cbox(f"CraneBoomGirder_{tag}", (boom_len, 0.56, 0.28), (boom_cx, boom_y, cz + dz),
                 mats["yellow_crane"], col, grp, chamfer=0.02, uv_scale=0.35)

    bm_ties = bmesh.new()
    bm_rail_b = bmesh.new()
    for dz in (-0.78, +0.78):
        _bm_add_strut(bm_rail_b, (boom_x0 + 0.4, boom_y + 0.92, cz + dz),
                      (boom_x1 - 0.4, boom_y + 0.92, cz + dz), 0.020, segs=6)
    for bi in range(7):
        bx = boom_x0 + 0.8 + bi * ((boom_len - 1.6) / 6.0)
        _bm_add_box(bm_ties, (0.22, 0.34, 1.36), (bx, boom_y + 0.08, cz))
        for dz in (-0.78, +0.78):
            _bm_add_strut(bm_rail_b, (bx, boom_y + 0.26, cz + dz), (bx, boom_y + 0.94, cz + dz), 0.018, segs=6)
    # Front & Back tension stay cables
    for ap, dz in [(apex_l, -0.68), (apex_r, +0.68)]:
        _bm_add_strut(bm_rail_b, ap, (boom_x1 - 0.5, boom_y + 0.25, cz + dz), 0.036, segs=6)
        _bm_add_strut(bm_rail_b, ap, (cx + 6.5, boom_y + 0.25, cz + dz), 0.030, segs=6)
        _bm_add_strut(bm_rail_b, ap, (boom_x0 + 0.4, boom_y + 0.25, cz + dz), 0.042, segs=6)
    ec.finalize_bmesh("CraneBoomTies", bm_ties, mats["steel_dark"], col, grp)
    ec.finalize_bmesh("CraneBoomStaysAndRails", bm_rail_b, mats["steel_galv"], col, grp, smooth=True)

    add_cbox("CraneCounterweight", (1.40, 0.95, 2.20), (boom_x0 + 0.70, boom_y + 0.10, cz),
             mats["conc_parapet"], col, grp, chamfer=0.03)
    ec.add_strut("CraneApex_TopBar", (cx - 0.55, apex_y, cz - 0.92), (cx - 0.55, apex_y, cz + 0.92),
                 0.14, mats["steel_dark"], col, grp, segs=8)
    ec.add_cyl("CraneApexLight", 0.09, 0.09, 0.18, (cx - 0.55, apex_y + 0.24, cz),
               mats["avi_red"], col, grp, segs=10)

    # Machinery House & Glazed Operator Cabin (using crisp glossy HarborWin_* quads!)
    add_cbox("CraneMachineHouse", (2.60, 1.45, 2.15), (cx - 0.85, boom_y + 0.98, cz),
             mats["yellow_crane"], col, grp, chamfer=0.03)
    add_cbox("CraneMachineRoof", (2.82, 0.14, 2.35), (cx - 0.85, boom_y + 1.76, cz),
             mats["steel_dark"], col, grp, chamfer=0.02)
    cab_x, cab_y, cab_z = cx + 1.55, boom_y - 0.65, cz - 1.35
    add_cbox("CraneOpCabFrame", (1.65, 1.32, 1.18), (cab_x, cab_y, cab_z),
             mats["yellow_crane"], col, grp, chamfer=0.025)
    add_cbox("CraneOpCabTrimE", (0.04, 0.84, 0.98), (cab_x + 0.82, cab_y + 0.06, cab_z),
             mats["steel_dark"], col, grp)
    add_win_quad("HarborWin_CraneCab_E", (cab_x + 0.85, cab_y + 0.06, cab_z), (0, 90, 0), 0.90, 0.76, mats["win_warm"], col, grp)
    add_cbox("CraneOpCabTrimN", (1.34, 0.84, 0.04), (cab_x + 0.08, cab_y + 0.06, cab_z - 0.59),
             mats["steel_dark"], col, grp)
    add_win_quad("HarborWin_CraneCab_N", (cab_x + 0.08, cab_y + 0.06, cab_z - 0.62), (0, 180, 0), 1.24, 0.76, mats["win_warm"], col, grp)
    add_cbox("CraneOpCabTrimS", (1.34, 0.84, 0.04), (cab_x + 0.08, cab_y + 0.06, cab_z + 0.59),
             mats["steel_dark"], col, grp)
    add_win_quad("HarborWin_CraneCab_S", (cab_x + 0.08, cab_y + 0.06, cab_z + 0.62), (0, 0, 0), 1.24, 0.76, mats["win_warm"], col, grp)

    # Waterside Trolley Winch Carriage + Twin Wire Hoist Cables + Striped Hook Block
    tx = cx + 10.20  # x = -12.80 (1.2m clear over basin water!)
    add_cbox("CraneTrolley", (1.25, 0.36, 1.56), (tx, boom_y - 0.38, cz),
             mats["steel_dark"], col, grp, chamfer=0.02)
    ec.add_cyl("CraneWinchDrum", 0.18, 0.18, 0.85, (tx, boom_y - 0.44, cz),
               mats["steel_galv"], col, grp, rot_deg_g=(90, 0, 0), segs=10)
    hook_y = 4.55
    bm_cab = bmesh.new()
    for dz in (-0.34, +0.34):
        _bm_add_strut(bm_cab, (tx, boom_y - 0.52, cz + dz), (tx, hook_y + 0.22, cz + dz * 0.72), 0.022, segs=6)
    ec.finalize_bmesh("CraneHoistCables", bm_cab, mats["steel_galv"], col, grp, smooth=True)
    add_cbox("CraneHookBlock", (0.58, 0.36, 0.88), (tx, hook_y, cz),
             mats["hazard_curb"], col, grp, chamfer=0.025, uv_scale=1.2)
    add_torus_mesh("CraneHookEye", 0.13, 0.032, (tx, hook_y - 0.26, cz),
                   mats["steel_dark"], col, grp, rot_deg_g=(90, 0, 0), n_maj=12, n_min=6)


# ---------------------------------------------------------------------------
# 3) Maritime Warehouse & Elevated Harbor Control Tower at (-23.5, 0.95, +14.5)
# ---------------------------------------------------------------------------
def build_warehouse_and_control_tower(mats, col, root):
    bx, by, bz = -23.5, 0.95, 14.5
    grp = ec.add_empty("MaritimeWarehouse_Tower", (bx, by, bz), col, root, size=0.6)
    wx, wy, wz = 6.82, 3.97, 10.23

    # Concrete loading apron & stone plinth foundation
    add_cbox("WarehouseApron", (wx + 1.40, 0.08, wz + 0.90), (bx + 0.45, by + 0.04, bz),
             mats["conc_parapet"], col, grp, chamfer=0.015, uv_scale=0.35)
    add_cbox("WarehousePlinth", (wx + 0.18, 0.42, wz + 0.18), (bx, by + 0.21, bz),
             mats["stone_masonry"], col, grp, chamfer=0.02, uv_scale=0.45)

    # Whitewashed stucco warehouse body & navy fascia trim
    add_cbox("WarehouseBody", (wx, wy - 0.40, wz), (bx, by + 0.40 + (wy - 0.40) * 0.5, bz),
             mats["white_stucco"], col, grp, chamfer=0.02, uv_scale=0.30)
    add_cbox("WarehouseFascia", (wx + 0.14, 0.42, wz + 0.14), (bx, by + wy - 0.22, bz),
             mats["navy_trim"], col, grp, chamfer=0.015, uv_scale=0.4)

    # Pitched Corrugated Steel Gable Roof
    _add_gable_roof("WarehouseRoof", (bx, by + wy, bz), wx + 0.72, wz + 0.76, ridge_h=0.95,
                    mat_roof=mats["roof_corrugated"], mat_gable=mats["white_stucco"],
                    mat_trim=mats["navy_trim"], col=col, parent=grp)

    # Twin industrial roof ventilator cowls
    for vi, vz in enumerate([bz + 1.8, bz + 3.6]):
        ec.add_cyl(f"RoofVentBase_{vi}", 0.22, 0.24, 0.45, (bx - 0.9, by + wy + 0.72, vz),
                   mats["steel_galv"], col, grp, segs=10)
        ec.add_cyl(f"RoofVentCap_{vi}", 0.34, 0.28, 0.14, (bx - 0.9, by + wy + 0.98, vz),
                   mats["steel_galv"], col, grp, segs=10)

    # 3 Rolled-Up Corrugated Steel Cargo Bay Doors on East Basin-Facing Wall
    east_x = bx + wx * 0.5
    for di, dz in enumerate([-2.79, 0.31, 3.22]):
        add_cbox(f"BayDoorFrame_{di}", (0.14, 2.52, 2.18), (east_x + 0.03, by + 1.30, bz + dz),
                 mats["steel_dark"], col, grp)
        add_cbox(f"BayDoorSlat_{di}", (0.10, 2.38, 1.98), (east_x + 0.07, by + 1.24, bz + dz),
                 mats["bay_door_steel"], col, grp, uv_scale=0.8)
        add_cbox(f"BayCanopy_{di}", (0.72, 0.08, 2.35), (east_x + 0.36, by + 2.62, bz + dz),
                 mats["navy_trim"], col, grp, rot_deg_g=(0, 0, -10))

    # Prominent Port Identification Signboard on East Upper Fascia
    add_cbox("PortSignFrame", (0.10, 0.82, 3.30), (east_x + 0.10, by + 3.48, bz + 0.4),
             mats["steel_dark"], col, grp)
    add_panel_quad("PortSignFace", (east_x + 0.16, by + 3.48, bz + 0.4), (0, 90, 0),
                   3.14, 0.68, mats["sign_port"], col, grp)

    # Ground-Floor Multi-Pane Office Windows on North & South Walls
    north_z = bz - wz * 0.5
    for wi, dx in enumerate([-1.75, 0.0, 1.75]):
        add_cbox(f"OffWinFrameN_{wi}", (1.36, 0.96, 0.12), (bx + dx, by + 2.55, north_z - 0.03),
                 mats["steel_dark"], col, grp)
        add_win_quad(f"HarborWin_WhOfficeN_{wi}", (bx + dx, by + 2.55, north_z - 0.10), (0, 180, 0),
                     1.22, 0.80, mats["win_warm"], col, grp)
        add_cbox(f"OffWinMulN_{wi}", (0.05, 0.82, 0.04), (bx + dx, by + 2.55, north_z - 0.11),
                 mats["steel_dark"], col, grp)
    add_cbox("OffWinFrameS", (2.40, 0.92, 0.12), (bx + 1.0, by + 2.55, bz + wz * 0.5 + 0.03),
             mats["steel_dark"], col, grp)
    add_win_quad("HarborWin_WhOfficeS", (bx + 1.0, by + 2.55, bz + wz * 0.5 + 0.10), (0, 0, 0),
                 2.24, 0.78, mats["win_warm"], col, grp)

    # Exterior Galvanized Steel Staircase climbing West side to Control Tower Terrace
    west_x = bx - wx * 0.5 - 0.55
    stair_z0, stair_z1 = bz + 2.8, bz - 2.6
    stair_y0, stair_y1 = by + 0.08, by + wy + 0.04
    bm_st_g = bmesh.new()
    for sx_off in (+0.40, -0.40):
        _bm_add_strut(bm_st_g, (west_x + sx_off, stair_y0, stair_z0), (west_x + sx_off, stair_y1, stair_z1), 0.055, segs=6)
        _bm_add_strut(bm_st_g, (west_x + sx_off, stair_y0 + 0.95, stair_z0), (west_x + sx_off, stair_y1 + 0.95, stair_z1), 0.022, segs=6)
    _bm_add_strut(bm_st_g, (west_x - 0.55, by, stair_z1 - 1.45), (west_x - 0.55, stair_y1, stair_z1 - 1.45), 0.06, segs=6)
    _bm_add_strut(bm_st_g, (west_x - 0.55, by, stair_z1), (west_x - 0.55, stair_y1, stair_z1), 0.06, segs=6)
    ec.finalize_bmesh("ExtStairRails", bm_st_g, mats["steel_galv"], col, grp, smooth=True)

    bm_steps = bmesh.new()
    for si in range(14):
        t = (si + 0.5) / 14.0
        _bm_add_box(bm_steps, (0.82, 0.045, 0.30),
                    (west_x, stair_y0 + (stair_y1 - stair_y0) * t, stair_z0 + (stair_z1 - stair_z0) * t))
    _bm_add_box(bm_steps, (1.25, 0.10, 1.65), (west_x - 0.05, stair_y1, stair_z1 - 0.75))
    ec.finalize_bmesh("ExtStairSteps", bm_steps, mats["steel_dark"], col, grp)

    # Elevated Harbor Control Tower on NE Corner (-21.76, 4.92, 11.40)
    tx, ty, tz = bx + 1.74, by + wy, bz - 3.10
    add_cbox("CtrlTowerBase", (3.25, 1.35, 3.45), (tx, ty + 0.45, tz),
             mats["white_stucco"], col, grp, chamfer=0.03)
    deck_y = ty + 1.15
    add_cbox("CtrlDeckSlab", (4.15, 0.14, 4.35), (tx, deck_y, tz),
             mats["conc_parapet"], col, grp, chamfer=0.02)
    _add_rect_railing("CtrlDeckRail", (tx, deck_y + 0.07, tz), 4.00, 4.20, 0.92,
                      mats["steel_galv"], col, grp)

    # Control Cab lower solid knee-wall + wrap-around glossy HarborWin_* panels + mullions!
    cab_y0 = deck_y + 0.07
    cab_w, cab_d = 3.05, 3.25
    add_cbox("CtrlCabLower", (cab_w, 0.82, cab_d), (tx, cab_y0 + 0.41, tz),
             mats["white_stucco"], col, grp, chamfer=0.025)
    win_y, win_h = cab_y0 + 1.32, 0.96
    add_cbox("CtrlCabCore", (cab_w - 0.06, win_h + 0.06, cab_d - 0.06), (tx, win_y, tz),
             mats["steel_dark"], col, grp)
    # 4 wrap-around warm-lit marine glass window panels (HarborWin_*)
    add_win_quad("HarborWin_CtrlE", (tx + cab_w * 0.5 + 0.01, win_y, tz), (0, 90, 0), cab_d - 0.30, win_h, mats["win_warm"], col, grp)
    add_win_quad("HarborWin_CtrlW", (tx - cab_w * 0.5 - 0.01, win_y, tz), (0, -90, 0), cab_d - 0.30, win_h, mats["win_warm"], col, grp)
    add_win_quad("HarborWin_CtrlN", (tx, win_y, tz - cab_d * 0.5 - 0.01), (0, 180, 0), cab_w - 0.30, win_h, mats["win_warm"], col, grp)
    add_win_quad("HarborWin_CtrlS", (tx, win_y, tz + cab_d * 0.5 + 0.01), (0, 0, 0), cab_w - 0.30, win_h, mats["win_warm"], col, grp)

    bm_mul = bmesh.new()
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            _bm_add_box(bm_mul, (0.20, win_h + 0.08, 0.20),
                        (tx + sx * (cab_w * 0.5 - 0.04), win_y, tz + sz * (cab_d * 0.5 - 0.04)))
    for dz in (-0.52, +0.52):
        _bm_add_box(bm_mul, (0.06, win_h, 0.06), (tx + cab_w * 0.5 + 0.02, win_y, tz + dz))
        _bm_add_box(bm_mul, (0.06, win_h, 0.06), (tx - cab_w * 0.5 - 0.02, win_y, tz + dz))
    for dx in (-0.48, +0.48):
        _bm_add_box(bm_mul, (0.06, win_h, 0.06), (tx + dx, win_y, tz - cab_d * 0.5 - 0.02))
        _bm_add_box(bm_mul, (0.06, win_h, 0.06), (tx + dx, win_y, tz + cab_d * 0.5 + 0.02))
    ec.finalize_bmesh("CtrlCabMullions", bm_mul, mats["navy_trim"], col, grp)

    # Overhanging Marine Sun-Visor Roof
    roof_y = cab_y0 + 1.94
    add_cbox("CtrlRoofSlab", (cab_w + 0.72, 0.24, cab_d + 0.72), (tx, roof_y, tz),
             mats["navy_trim"], col, grp, chamfer=0.03)
    add_cbox("CtrlRoofCap", (cab_w + 0.20, 0.12, cab_d + 0.20), (tx, roof_y + 0.16, tz),
             mats["conc_parapet"], col, grp, chamfer=0.02)

    # Rooftop Marine Radar Dome, X-Band Scanner Bar, VHF Mast & Red Aviation Light
    rad_y = roof_y + 0.22
    ec.add_cyl("RadarDomePed", 0.26, 0.30, 0.38, (tx - 0.75, rad_y + 0.19, tz + 0.72),
               mats["steel_galv"], col, grp, segs=12)
    bm_rd = bmesh.new()
    bmesh.ops.create_uvsphere(bm_rd, u_segments=14, v_segments=8, radius=0.42)
    ec.finalize_bmesh("RadarDomeSphere", bm_rd, mats["beacon_white"], col, grp,
                      pos_g=(tx - 0.75, rad_y + 0.62, tz + 0.72), smooth=True)
    ec.add_cyl("CtrlVhfMast", 0.10, 0.045, 3.20, (tx + 0.25, rad_y + 1.60, tz - 0.25),
               mats["steel_galv"], col, grp, segs=10)
    add_cbox("RadarScannerPod", (0.28, 0.22, 0.28), (tx + 0.25, rad_y + 1.25, tz - 0.25),
             mats["beacon_white"], col, grp, chamfer=0.02)
    add_cbox("RadarScannerBar", (1.65, 0.10, 0.14), (tx + 0.25, rad_y + 1.42, tz - 0.25),
             mats["beacon_white"], col, grp, rot_deg_g=(0, 26, 0), chamfer=0.015)
    add_cbox("VhfCrossArm", (1.55, 0.06, 0.06), (tx + 0.25, rad_y + 2.45, tz - 0.25),
             mats["steel_galv"], col, grp, rot_deg_g=(0, -22, 0))
    for wi, wx_o in enumerate([-0.68, +0.68]):
        ec.add_cyl(f"VhfWhip_{wi}", 0.015, 0.008, 1.05, (tx + 0.25 + wx_o * 0.92, rad_y + 2.85, tz - 0.25 + wx_o * 0.37),
                   mats["steel_galv"], col, grp, segs=6)
    ec.add_cyl("CtrlAviationLight", 0.11, 0.10, 0.20, (tx + 0.25, rad_y + 3.28, tz - 0.25),
               mats["avi_red"], col, grp, segs=10)


def _add_gable_roof(name, eave_center_g, sx, sz, ridge_h, mat_roof, mat_gable, mat_trim, col, parent):
    cx, cy, cz = eave_center_g
    hx, hz = sx * 0.5, sz * 0.5
    slope_len = math.hypot(hx, ridge_h)
    slope_ang = math.degrees(math.atan2(ridge_h, hx))
    add_cbox(f"{name}_SlopeW", (slope_len + 0.06, 0.10, sz),
             (cx - hx * 0.5, cy + ridge_h * 0.5 + 0.04, cz),
             mat_roof, col, parent, rot_deg_g=(0, 0, +slope_ang), uv_scale=0.55)
    add_cbox(f"{name}_SlopeE", (slope_len + 0.06, 0.10, sz),
             (cx + hx * 0.5, cy + ridge_h * 0.5 + 0.04, cz),
             mat_roof, col, parent, rot_deg_g=(0, 0, -slope_ang), uv_scale=0.55)
    add_cbox(f"{name}_RidgeCap", (0.28, 0.14, sz + 0.06), (cx, cy + ridge_h + 0.06, cz),
             mat_trim, col, parent, chamfer=0.015)
    bm = bmesh.new()
    gx, gz = hx - 0.34, hz - 0.38
    for sign_z in (-1.0, 1.0):
        z_out = cz + sign_z * gz
        z_in = cz + sign_z * (gz - 0.18)
        v0 = bm.verts.new(ec.g2b((cx - gx, cy, z_out)))
        v1 = bm.verts.new(ec.g2b((cx + gx, cy, z_out)))
        v2 = bm.verts.new(ec.g2b((cx, cy + ridge_h, z_out)))
        u0 = bm.verts.new(ec.g2b((cx - gx, cy, z_in)))
        u1 = bm.verts.new(ec.g2b((cx + gx, cy, z_in)))
        u2 = bm.verts.new(ec.g2b((cx, cy + ridge_h, z_in)))
        bm.faces.new((v0, v1, v2))
        bm.faces.new((u2, u1, u0))
        bm.faces.new((v0, u0, u1, v1))
        bm.faces.new((v1, u1, u2, v2))
        bm.faces.new((v2, u2, u0, v0))
    ec.finalize_bmesh(f"{name}_Gables", bm, mat_gable, col, parent, uv_scale=0.35)


def _add_rect_railing(name, base_center_g, sx, sz, height, mat, col, parent):
    cx, cy, cz = base_center_g
    hx, hz = sx * 0.5, sz * 0.5
    corners = [(cx - hx, cz - hz), (cx + hx, cz - hz), (cx + hx, cz + hz), (cx - hx, cz + hz)]
    bm = bmesh.new()
    for i in range(4):
        x0, z0 = corners[i]
        x1, z1 = corners[(i + 1) % 4]
        _bm_add_strut(bm, (x0, cy + height, z0), (x1, cy + height, z1), 0.022, segs=6)
        _bm_add_strut(bm, (x0, cy + height * 0.52, z0), (x1, cy + height * 0.52, z1), 0.015, segs=6)
        for st in (0.0, 0.5):
            px, pz = x0 + (x1 - x0) * st, z0 + (z1 - z0) * st
            _bm_add_strut(bm, (px, cy, pz), (px, cy + height, pz), 0.020, segs=6)
    ec.finalize_bmesh(name, bm, mat, col, parent, smooth=True)


# ---------------------------------------------------------------------------
# 4) East Pier Harbor Office & Marine Fuel Station at (+22.5, 0.85, +12.5)
# ---------------------------------------------------------------------------
def build_east_office_and_fuel_station(mats, col, root):
    ox, oy, oz = 22.5, 0.85, 12.5
    grp = ec.add_empty("EastHarborOffice_Fuel", (ox, oy, oz), col, root, size=0.6)
    wx, wy, wz = 3.97, 2.36, 5.46

    # Stone plinth + West stone entry steps
    add_cbox("EastOff_Plinth", (wx + 0.24, 0.28, wz + 0.24), (ox, oy + 0.14, oz),
             mats["stone_masonry"], col, grp, chamfer=0.02, uv_scale=0.5)
    add_cbox("EastOff_Step1", (0.72, 0.14, 1.55), (ox - wx * 0.5 - 0.38, oy + 0.07, oz + 0.95),
             mats["stone_masonry"], col, grp, chamfer=0.015, uv_scale=0.6)
    add_cbox("EastOff_Step2", (0.42, 0.26, 1.45), (ox - wx * 0.5 - 0.22, oy + 0.13, oz + 0.95),
             mats["stone_masonry"], col, grp, chamfer=0.015, uv_scale=0.6)

    # Whitewashed Mediterranean Harbor Master Office walls + navy fascia trim
    add_cbox("EastOff_Body", (wx, wy - 0.24, wz), (ox, oy + 0.24 + (wy - 0.24) * 0.5, oz),
             mats["white_stucco"], col, grp, chamfer=0.02, uv_scale=0.35)
    add_cbox("EastOff_Fascia", (wx + 0.14, 0.28, wz + 0.14), (ox, oy + wy - 0.14, oz),
             mats["navy_trim"], col, grp, chamfer=0.015)

    _add_gable_roof("EastOff_Roof", (ox, oy + wy, oz), wx + 0.56, wz + 0.56, ridge_h=0.62,
                    mat_roof=mats["roof_corrugated"], mat_gable=mats["white_stucco"],
                    mat_trim=mats["navy_trim"], col=col, parent=grp)

    # West-facing nautical entry door + slanted corrugated sun awning with brackets
    west_x = ox - wx * 0.5
    add_cbox("EastOff_DoorFrame", (0.12, 1.88, 1.02), (west_x - 0.03, oy + 1.16, oz + 0.95),
             mats["navy_trim"], col, grp)
    add_cbox("EastOff_DoorLeaf", (0.08, 1.76, 0.88), (west_x - 0.06, oy + 1.14, oz + 0.95),
             mats["steel_dark"], col, grp)
    add_win_quad("HarborWin_EastOffDoor", (west_x - 0.11, oy + 1.46, oz + 0.95), (0, -90, 0),
                 0.48, 0.58, mats["win_warm"], col, grp)

    add_cbox("EastOff_Awning", (1.28, 0.07, wz - 0.30), (west_x - 0.58, oy + 2.12, oz),
             mats["roof_corrugated"], col, grp, rot_deg_g=(0, 0, 14), uv_scale=0.7)
    add_cbox("EastOff_AwningTrim", (0.08, 0.14, wz - 0.26), (west_x - 1.20, oy + 1.94, oz),
             mats["navy_trim"], col, grp)
    bm_ab = bmesh.new()
    for az in (oz - 2.25, oz - 0.65, oz + 1.85):
        _bm_add_strut(bm_ab, (west_x, oy + 1.65, az), (west_x - 1.12, oy + 1.97, az), 0.028, segs=6)
    ec.finalize_bmesh("EastOff_AwningBrackets", bm_ab, mats["navy_trim"], col, grp, smooth=True)

    # Glossy Multi-Pane Marine Windows (HarborWin_*) on West, North, and East walls
    add_cbox("EastOff_WinFrameW", (0.12, 0.92, 2.30), (west_x - 0.03, oy + 1.38, oz - 1.05), mats["navy_trim"], col, grp)
    add_win_quad("HarborWin_EastOffW", (west_x - 0.10, oy + 1.38, oz - 1.05), (0, -90, 0), 2.14, 0.78, mats["win_warm"], col, grp)
    add_cbox("EastOff_WinMulW", (0.04, 0.80, 0.06), (west_x - 0.11, oy + 1.38, oz - 1.05), mats["navy_trim"], col, grp)

    add_cbox("EastOff_WinFrameN", (2.30, 0.92, 0.12), (ox, oy + 1.38, oz - wz * 0.5 - 0.03), mats["navy_trim"], col, grp)
    add_win_quad("HarborWin_EastOffN", (ox, oy + 1.38, oz - wz * 0.5 - 0.10), (0, 180, 0), 2.14, 0.78, mats["win_warm"], col, grp)
    add_cbox("EastOff_WinMulN", (0.06, 0.80, 0.04), (ox, oy + 1.38, oz - wz * 0.5 - 0.11), mats["navy_trim"], col, grp)

    add_cbox("EastOff_WinFrameE", (0.12, 0.86, 1.85), (ox + wx * 0.5 + 0.03, oy + 1.38, oz), mats["navy_trim"], col, grp)
    add_win_quad("HarborWin_EastOffE", (ox + wx * 0.5 + 0.10, oy + 1.38, oz), (0, 90, 0), 1.70, 0.72, mats["win_warm"], col, grp)

    # VHF whip, AC condenser, and Coastal Harbor Flagstaff beside office entrance
    ec.add_cyl("EastOff_VhfPole", 0.035, 0.02, 1.85, (ox - 1.1, oy + wy + 1.0, oz - 1.8),
               mats["steel_galv"], col, grp, segs=8)
    add_cbox("EastOff_ACUnit", (0.48, 0.55, 0.76), (ox + wx * 0.5 + 0.26, oy + 0.65, oz + 1.65),
             mats["beacon_white"], col, grp, chamfer=0.02)

    # Nautical Flagstaff at (+18.6, 0.85, +9.6)
    flx, flz = 18.6, 9.6
    ec.add_cyl("HarborFlagBase", 0.18, 0.14, 0.14, (flx, oy + 0.07, flz), mats["conc_parapet"], col, grp, segs=8)
    ec.add_cyl("HarborFlagPole", 0.042, 0.022, 4.60, (flx, oy + 2.38, flz), mats["beacon_white"], col, grp, segs=8)
    add_cbox("HarborFlagPennant", (0.03, 0.62, 1.08), (flx, oy + 4.30, flz + 0.56),
             mats["beacon_red"], col, grp)
    add_cbox("HarborFlagStripe", (0.036, 0.16, 1.08), (flx, oy + 4.30, flz + 0.56),
             mats["beacon_white"], col, grp)

    # Marine Diesel Fuel Station at (+22.62, 0.85, +16.72)
    fx, fy, fz = 22.62, oy, 16.72
    add_cbox("FuelBund_Floor", (4.10, 0.10, 2.50), (fx, fy + 0.05, fz),
             mats["conc_parapet"], col, grp, chamfer=0.015)
    bm_bw = bmesh.new()
    for sz_b, pos_b in [
        ((4.10, 0.26, 0.14), (fx, fy + 0.18, fz - 1.18)),
        ((4.10, 0.26, 0.14), (fx, fy + 0.18, fz + 1.18)),
        ((0.14, 0.26, 2.24), (fx + 1.98, fy + 0.18, fz)),
        ((0.14, 0.26, 2.24), (fx - 1.98, fy + 0.18, fz)),
    ]:
        _bm_add_box(bm_bw, sz_b, pos_b)
    ec.finalize_bmesh("FuelBund_Walls", bm_bw, mats["hazard_curb"], col, grp, uv_scale=0.6)

    tank_y, tank_r, tank_len = fy + 1.28, 0.78, 2.95
    for ci, dx in enumerate([-0.92, +0.92]):
        add_cbox(f"FuelCradleBase_{ci}", (0.36, 0.66, 1.50), (fx + dx, fy + 0.42, fz),
                 mats["steel_dark"], col, grp, chamfer=0.02)
        ec.add_cyl(f"FuelStrap_{ci}", tank_r + 0.028, tank_r + 0.028, 0.14, (fx + dx, tank_y, fz),
                   mats["steel_dark"], col, grp, rot_deg_g=(0, 0, 90), segs=16)

    ec.add_cyl("FuelTank_Barrel", tank_r, tank_r, tank_len, (fx, tank_y, fz),
               mats["fuel_tank"], col, grp, rot_deg_g=(0, 0, 90), segs=18, uv_scale=0.45)
    for tag, sx in [("W", -1.0), ("E", +1.0)]:
        bm_d = bmesh.new()
        bmesh.ops.create_uvsphere(bm_d, u_segments=14, v_segments=7, radius=tank_r)
        bmesh.ops.scale(bm_d, vec=Vector((0.38, 1.0, 1.0)), verts=bm_d.verts)
        ec.finalize_bmesh(f"FuelTank_Cap_{tag}", bm_d, mats["fuel_tank"], col, grp,
                          pos_g=(fx + sx * tank_len * 0.5, tank_y, fz), smooth=True)
    ec.add_cyl("FuelTank_RedStripe", tank_r + 0.015, tank_r + 0.015, 0.34, (fx, tank_y, fz),
               mats["beacon_red"], col, grp, rot_deg_g=(0, 0, 90), segs=18)
    add_panel_quad("FuelTank_SignN", (fx, tank_y + 0.08, fz - tank_r - 0.03), (0, 180, 0),
                   1.15, 0.40, mats["sign_fuel"], col, grp)
    add_panel_quad("FuelTank_SignW", (fx - tank_len * 0.5 - 0.34, tank_y + 0.14, fz), (0, -90, 0),
                   0.92, 0.34, mats["sign_fuel"], col, grp)
    ec.add_cyl("FuelTank_Hatch", 0.24, 0.24, 0.16, (fx + 0.4, tank_y + tank_r + 0.05, fz),
               mats["steel_galv"], col, grp, segs=10)
    add_tube_path("FuelTank_VentPipe", [
        (fx - 0.55, tank_y + tank_r - 0.02, fz),
        (fx - 0.55, tank_y + tank_r + 0.95, fz),
        (fx - 0.65, tank_y + tank_r + 1.08, fz),
        (fx - 0.78, tank_y + tank_r + 0.96, fz),
    ], 0.04, mats["steel_galv"], col, grp, segs=7)

    # Supply Pipework & Dispensing Pedestal + yellow safety bumper bollards
    disp_x = 19.15
    add_tube_path("FuelFeedPipe", [
        (fx - tank_len * 0.5 - 0.15, tank_y - 0.32, fz),
        (fx - 2.35, tank_y - 0.32, fz),
        (fx - 2.35, fy + 0.22, fz),
        (disp_x, fy + 0.22, fz),
        (disp_x, fy + 0.55, fz),
    ], 0.048, mats["steel_galv"], col, grp, segs=7)
    add_cbox("FuelDispenser_Base", (0.68, 0.18, 0.62), (disp_x, fy + 0.09, fz),
             mats["steel_dark"], col, grp, chamfer=0.015)
    add_cbox("FuelDispenser_Body", (0.52, 1.32, 0.46), (disp_x, fy + 0.84, fz),
             mats["navy_trim"], col, grp, chamfer=0.02)
    add_cbox("FuelDispenser_Meter", (0.04, 0.34, 0.32), (disp_x - 0.26, fy + 1.18, fz),
             mats["panel_gauge"], col, grp)
    add_cbox("FuelDispenser_Canopy", (0.62, 0.08, 0.56), (disp_x, fy + 1.54, fz),
             mats["beacon_red"], col, grp, chamfer=0.015)
    add_torus_mesh("FuelDispenser_Hose", 0.19, 0.025, (disp_x, fy + 0.82, fz - 0.27),
                   mats["rubber_fender"], col, grp, rot_deg_g=(90, 0, 0), n_maj=14, n_min=6)
    for bi, bdz in enumerate([-0.68, +0.68]):
        ec.add_cyl(f"FuelGuardPost_{bi}", 0.065, 0.065, 0.88, (disp_x - 0.58, fy + 0.44, fz + bdz),
                   mats["yellow_crane"], col, grp, segs=8)


# ---------------------------------------------------------------------------
# 5) Ana Liman Service & Recharge Berth (x=-17.2..-14.1, z=-10.2..+0.2)
# ---------------------------------------------------------------------------
def build_service_and_recharge_berth(mats, col, root):
    z_c = -5.0
    y_deck = 0.95
    grp = ec.add_empty("HarborServiceBerth", (-15.65, y_deck, z_c), col, root, size=0.5)

    # 1) High-contrast painted Service Berth Apron Pad (y = 0.968)
    add_cbox("ServiceApron_Slab", (3.10, 0.022, 10.40), (-15.65, y_deck + 0.008, z_c),
             mats["steel_dark"], col, grp)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.verify()
    yp = y_deck + 0.022
    v0 = bm.verts.new(ec.g2b((-14.15, yp, z_c + 5.15)))
    v1 = bm.verts.new(ec.g2b((-14.15, yp, z_c - 5.15)))
    v2 = bm.verts.new(ec.g2b((-17.15, yp, z_c - 5.15)))
    v3 = bm.verts.new(ec.g2b((-17.15, yp, z_c + 5.15)))
    f = bm.faces.new((v0, v1, v2, v3))
    for loop, uvc in zip(f.loops, [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]):
        loop[uv].uv = uvc
    ec.finalize_bmesh("ServiceApron_PaintedTop", bm, mats["service_apron"], col, grp,
                      smooth=False, auto_uv=False, ensure_upward=True)

    # Raised chamfered hazard border curbs
    add_cbox("ServiceBorder_N", (3.24, 0.05, 0.28), (-15.65, y_deck + 0.025, z_c - 5.16),
             mats["hazard_curb"], col, grp, chamfer=0.01, uv_scale=0.6)
    add_cbox("ServiceBorder_S", (3.24, 0.05, 0.28), (-15.65, y_deck + 0.025, z_c + 5.16),
             mats["hazard_curb"], col, grp, chamfer=0.01, uv_scale=0.6)
    add_cbox("ServiceBorder_W", (0.28, 0.05, 10.60), (-17.22, y_deck + 0.025, z_c),
             mats["hazard_curb"], col, grp, chamfer=0.01, uv_scale=0.6)
    add_cbox("ServiceBorder_E", (0.44, 0.12, 10.60), (-14.22, 1.00, z_c),
             mats["hazard_curb"], col, grp, chamfer=0.015, uv_scale=0.55)

    # Dockside Service Berth Signboard at x = -16.9, z = -5.0 facing +X
    for tag, dz in [("N", -1.45), ("S", +1.45)]:
        ec.add_cyl(f"ServiceSignPost_{tag}", 0.048, 0.045, 1.85, (-16.92, y_deck + 0.925, z_c + dz),
                   mats["steel_galv"], col, grp, segs=8)
        ec.add_cyl(f"ServiceSignFlange_{tag}", 0.11, 0.11, 0.04, (-16.92, y_deck + 0.02, z_c + dz),
                   mats["steel_dark"], col, grp, segs=8)
    add_cbox("ServiceSignBoard", (0.10, 0.86, 3.24), (-16.92, y_deck + 1.42, z_c),
             mats["navy_trim"], col, grp, chamfer=0.018)
    add_panel_quad("ServiceSignFace_E", (-16.86, y_deck + 1.42, z_c), (0, 90, 0),
                   3.10, 0.74, mats["sign_service"], col, grp)
    add_panel_quad("ServiceSignFace_W", (-16.98, y_deck + 1.42, z_c), (0, -90, 0),
                   3.10, 0.74, mats["sign_service"], col, grp)

    # 2) Shore-Power Electrical Cabinet at (-14.85, 0.95, -5.0) + Coiled Orange Cable Reel + ServiceBeaconDome
    cab_x, cab_y, cab_z = -14.85, y_deck, z_c
    add_cbox("ShorePow_Pedestal", (0.64, 0.24, 0.58), (cab_x, cab_y + 0.12, cab_z),
             mats["steel_dark"], col, grp, chamfer=0.018)
    add_cbox("ShorePow_Body", (0.52, 1.04, 0.46), (cab_x, cab_y + 0.76, cab_z),
             mats["beacon_white"], col, grp, chamfer=0.02)
    add_cbox("ShorePow_Stripe", (0.04, 0.22, 0.38), (cab_x + 0.26, cab_y + 0.86, cab_z),
             mats["navy_trim"], col, grp)
    add_cbox("ShorePow_MeterScreen", (0.04, 0.20, 0.26), (cab_x + 0.26, cab_y + 1.08, cab_z),
             mats["panel_gauge"], col, grp)
    ec.add_cyl("ShorePow_EStop", 0.04, 0.04, 0.05, (cab_x + 0.28, cab_y + 0.62, cab_z - 0.12),
               mats["beacon_red"], col, grp, rot_deg_g=(0, 0, 90), segs=8)
    add_cbox("ShorePow_Hood", (0.60, 0.10, 0.54), (cab_x, cab_y + 1.32, cab_z),
             mats["steel_dark"], col, grp, chamfer=0.015)

    # Prominent coiled bright-orange shore-power cable reel on North (-Z) face (visible from channel & berth!)
    ec.add_cyl("ShorePow_ReelHub", 0.09, 0.09, 0.18, (cab_x, cab_y + 0.74, cab_z - 0.30),
               mats["steel_dark"], col, grp, rot_deg_g=(90, 0, 0), segs=10)
    for ri, rr in enumerate([0.135, 0.185, 0.235]):
        add_torus_mesh(f"ShorePow_CableCoil_{ri}", rr, 0.024, (cab_x, cab_y + 0.74, cab_z - 0.32),
                       mats["cable_orange"], col, grp, rot_deg_g=(90, 0, 0), n_maj=16, n_min=7)
    # Draped orange shore-power lead + industrial plug hanging down to deck hook
    add_tube_path("ShorePow_CableLead", [
        (cab_x + 0.14, cab_y + 0.66, cab_z - 0.32),
        (cab_x + 0.30, cab_y + 0.42, cab_z - 0.36),
        (cab_x + 0.22, cab_y + 0.14, cab_z - 0.34),
        (cab_x + 0.32, cab_y + 0.06, cab_z - 0.12),
    ], 0.022, mats["cable_orange"], col, grp, segs=6)

    # Glowing cyan status dome explicitly named `ServiceBeaconDome` + protective steel cage
    ec.add_cyl("ShorePow_BeaconBase", 0.12, 0.11, 0.08, (cab_x, cab_y + 1.40, cab_z),
               mats["steel_dark"], col, grp, segs=12)
    bm_sd = bmesh.new()
    bmesh.ops.create_cone(bm_sd, cap_ends=True, segments=14, radius1=0.105, radius2=0.10, depth=0.18)
    bmesh.ops.create_uvsphere(bm_sd, u_segments=14, v_segments=7, radius=0.10,
                              matrix=Matrix.Translation((0, 0, 0.09)))
    ec.finalize_bmesh("ServiceBeaconDome", bm_sd, mats["service_dome"], col, grp,
                      pos_g=(cab_x, cab_y + 1.50, cab_z), smooth=True, cast_shadow=False)
    bm_gd = bmesh.new()
    for ci in range(4):
        ca = ci * math.pi * 0.5 + math.pi * 0.25
        _bm_add_strut(bm_gd,
                      (cab_x + math.cos(ca) * 0.125, cab_y + 1.40, cab_z + math.sin(ca) * 0.125),
                      (cab_x + math.cos(ca) * 0.115, cab_y + 1.68, cab_z + math.sin(ca) * 0.115), 0.010, segs=5)
    ec.finalize_bmesh("ServiceBeaconGuard", bm_gd, mats["steel_galv"], col, grp, smooth=True)

    # 3) Compact Hydraulic Swing Davit Crane at (-15.2, 0.95, -9.2)
    dx, dy, dz = -15.2, y_deck, z_c - 4.2
    ec.add_cyl("Davit_BaseFlange", 0.38, 0.36, 0.14, (dx, dy + 0.07, dz), mats["steel_dark"], col, grp, segs=14)
    ec.add_cyl("Davit_SlewRing", 0.31, 0.31, 0.18, (dx, dy + 0.22, dz), mats["steel_galv"], col, grp, segs=14)
    ec.add_cyl("Davit_Pedestal", 0.27, 0.21, 2.55, (dx, dy + 1.55, dz), mats["yellow_crane"], col, grp, segs=14)
    add_cbox("Davit_TurretHead", (0.54, 0.42, 0.44), (dx + 0.06, dy + 2.84, dz),
             mats["steel_dark"], col, grp, chamfer=0.02)
    jib_p0 = (dx + 0.05, dy + 2.86, dz)
    jib_p1 = (dx + 3.15, dy + 4.02, dz)
    jib_mid = ((jib_p0[0] + jib_p1[0]) * 0.5, (jib_p0[1] + jib_p1[1]) * 0.5, dz)
    jib_len = math.hypot(jib_p1[0] - jib_p0[0], jib_p1[1] - jib_p0[1])
    jib_ang = math.degrees(math.atan2(jib_p1[1] - jib_p0[1], jib_p1[0] - jib_p0[0]))
    add_cbox("Davit_JibArm", (jib_len, 0.24, 0.22), jib_mid,
             mats["yellow_crane"], col, grp, rot_deg_g=(0, 0, jib_ang), chamfer=0.02)
    ram_p0 = (dx + 0.22, dy + 1.38, dz)
    ram_p1 = (dx + 1.58, dy + 3.32, dz)
    ram_mid = (ram_p0[0] + (ram_p1[0] - ram_p0[0]) * 0.56, ram_p0[1] + (ram_p1[1] - ram_p0[1]) * 0.56, dz)
    ec.add_strut("Davit_RamBarrel", ram_p0, ram_mid, 0.072, mats["steel_dark"], col, grp, segs=10)
    ec.add_strut("Davit_RamChrome", ram_mid, ram_p1, 0.044, mats["steel_chrome"], col, grp, segs=10)
    ec.add_cyl("Davit_Sheave", 0.14, 0.14, 0.08, (jib_p1[0] - 0.08, jib_p1[1] - 0.06, dz),
               mats["steel_dark"], col, grp, rot_deg_g=(90, 0, 0), segs=10)
    ec.add_strut("Davit_HoistWire", (jib_p1[0] - 0.04, jib_p1[1] - 0.14, dz),
                 (jib_p1[0] - 0.04, dy + 2.48, dz), 0.018, mats["steel_galv"], col, grp, segs=6)
    add_cbox("Davit_HookBlock", (0.28, 0.30, 0.22), (jib_p1[0] - 0.04, dy + 2.34, dz),
             mats["hazard_curb"], col, grp, chamfer=0.02, uv_scale=1.5)
    add_torus_mesh("Davit_HookRing", 0.075, 0.020, (jib_p1[0] - 0.04, dy + 2.13, dz),
                   mats["steel_dark"], col, grp, rot_deg_g=(90, 0, 0), n_maj=10, n_min=6)

    # 4) Two Dockside Safety Life-Ring Racks (West Service Berth + East Marina Pier)
    _build_lifering_rack("LifeRingRack_West", (-14.68, 0.95, z_c + 3.4), yaw_deg=0.0, mats=mats, col=col, parent=grp)
    _build_lifering_rack("LifeRingRack_East", (14.68, 0.85, -3.0), yaw_deg=180.0, mats=mats, col=col, parent=grp)


def _build_lifering_rack(name, base_g, yaw_deg, mats, col, parent):
    grp = ec.add_empty(name, base_g, col, parent, rot_deg_g=(0, yaw_deg, 0), size=0.2)
    yr = math.radians(yaw_deg)
    ca, sa = math.cos(yr), math.sin(yr)
    def loc(lx, ly, lz):
        return (base_g[0] + lx * ca + lz * sa, base_g[1] + ly, base_g[2] - lx * sa + lz * ca)

    ec.add_cyl(f"{name}_Base", 0.11, 0.10, 0.04, loc(0, 0.02, 0), mats["steel_dark"], col, grp, segs=8)
    ec.add_cyl(f"{name}_Post", 0.042, 0.038, 1.48, loc(0, 0.74, 0), mats["steel_galv"], col, grp, segs=8)
    add_cbox(f"{name}_Backboard", (0.05, 0.62, 0.62), loc(0.05, 1.08, 0),
             mats["beacon_white"], col, grp, rot_deg_g=(0, yaw_deg, 0), chamfer=0.012)
    add_torus_mesh(f"{name}_Ring", 0.245, 0.058, loc(0.13, 1.08, 0),
                   mats["solas_orange"], col, grp, rot_deg_g=(0, yaw_deg, 90), n_maj=18, n_min=8)
    bm_tp = bmesh.new()
    for ang in (0.0, math.pi * 0.5, math.pi, math.pi * 1.5):
        _bm_add_box(bm_tp, (0.125, 0.085, 0.125),
                    loc(0.13, 1.08 + math.cos(ang) * 0.245, math.sin(ang) * 0.245),
                    (math.degrees(ang), yaw_deg, 0))
    ec.finalize_bmesh(f"{name}_ReflectiveTape", bm_tp, mats["solas_tape"], col, grp)


# ---------------------------------------------------------------------------
# 6) 9 Corrugated Steel Shipping Containers (Exact Positions & Scale 0.58)
# ---------------------------------------------------------------------------
def build_shipping_containers(mats, col, root):
    grp = ec.add_empty("ShippingContainers", (0, 0, 0), col, root, size=0.6)
    specs = [
        ("Container_W1_Bot", (-24.5, 0.95, -18.0),  0.0, "cont_orange"),
        ("Container_W1_Top", (-24.5, 2.40, -18.0),  0.0, "cont_navy"),
        ("Container_W2",     (-22.4, 0.95, -18.0),  0.0, "cont_teal"),
        ("Container_W3",     (-25.5, 0.95,   4.0),  0.0, "cont_red"),
        ("Container_E1_Bot", ( 23.5, 0.85,  -6.0),  0.0, "cont_navy"),
        ("Container_E1_Top", ( 23.5, 2.30,  -6.0),  0.0, "cont_orange"),
        ("Container_E2",     ( 23.5, 0.85,   1.2),  0.0, "cont_teal"),
        ("Container_S1",     ( 12.0, 0.95,  27.2), 90.0, "cont_red"),
        ("Container_S2",     (  6.8, 0.95,  27.2), 90.0, "cont_amber"),
    ]
    for name, pos_g, yaw_deg, mat_key in specs:
        _build_corrugated_container(name, pos_g, yaw_deg, mats[mat_key], mats["steel_galv"], col, grp)


def _build_corrugated_container(name, base_g, yaw_deg, mat_body, mat_lock, col, parent):
    W, H, L = 1.415, 1.450, 3.515
    hw, hl = W * 0.5, L * 0.5
    grp = ec.add_empty(name, base_g, col, parent, rot_deg_g=(0, yaw_deg, 0), size=0.25)

    bm = bmesh.new()
    core_w, core_h, core_l = W - 0.11, H - 0.10, L - 0.14
    bmesh.ops.create_cube(bm, size=1.0,
                          matrix=Matrix.Translation((0, 0, H * 0.5)) @ Matrix.Diagonal((core_w, core_l, core_h, 1.0)))
    n_ribs = 11
    rib_span = L - 0.34
    rib_step = rib_span / n_ribs
    for ri in range(n_ribs):
        ry = -rib_span * 0.5 + (ri + 0.5) * rib_step
        for sx in (-1.0, 1.0):
            m = Matrix.Translation((sx * (hw - 0.032), ry, H * 0.5)) @ Matrix.Diagonal((0.048, rib_step * 0.48, H - 0.20, 1.0))
            bmesh.ops.create_cube(bm, size=1.0, matrix=m)
        mr = Matrix.Translation((0.0, ry, H - 0.025)) @ Matrix.Diagonal((W - 0.22, rib_step * 0.48, 0.04, 1.0))
        bmesh.ops.create_cube(bm, size=1.0, matrix=mr)
    for ri in range(4):
        rx = -0.45 + ri * 0.30
        bmesh.ops.create_cube(bm, size=1.0,
                              matrix=Matrix.Translation((rx, -hl + 0.035, H * 0.5)) @ Matrix.Diagonal((0.12, 0.045, H - 0.22, 1.0)))
    for sx in (-1.0, 1.0):
        for sz_z in (0.055, H - 0.055):
            bmesh.ops.create_cube(bm, size=1.0,
                                  matrix=Matrix.Translation((sx * (hw - 0.045), 0, sz_z)) @ Matrix.Diagonal((0.09, L, 0.11, 1.0)))
        for sy in (-1.0, 1.0):
            bmesh.ops.create_cube(bm, size=1.0,
                                  matrix=Matrix.Translation((sx * (hw - 0.055), sy * (hl - 0.055), H * 0.5)) @ Matrix.Diagonal((0.11, 0.11, H, 1.0)))
    for sy in (-1.0, 1.0):
        for sz_z in (0.055, H - 0.055):
            bmesh.ops.create_cube(bm, size=1.0,
                                  matrix=Matrix.Translation((0, sy * (hl - 0.055), sz_z)) @ Matrix.Diagonal((W, 0.11, 0.11, 1.0)))
    for sx in (-1.0, 1.0):
        bmesh.ops.create_cube(bm, size=1.0,
                              matrix=Matrix.Translation((sx * 0.31, hl - 0.05, H * 0.5)) @ Matrix.Diagonal((0.58, 0.05, H - 0.18, 1.0)))
    ec.finalize_bmesh(f"{name}_Shell", bm, mat_body, col, grp, pos_g=base_g, rot_deg_g=(0, yaw_deg, 0),
                      smooth=False, uv_scale=0.6)

    bm_hw = bmesh.new()
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            for sz_z in (0.06, H - 0.06):
                bmesh.ops.create_cube(bm_hw, size=1.0,
                                      matrix=Matrix.Translation((sx * (hw - 0.055), sy * (hl - 0.055), sz_z)) @ Matrix.Diagonal((0.125, 0.125, 0.125, 1.0)))
    for rx in (-0.44, -0.18, 0.18, 0.44):
        bmesh.ops.create_cone(bm_hw, cap_ends=True, segments=6, radius1=0.015, radius2=0.015, depth=H - 0.16,
                              matrix=Matrix.Translation((rx, hl - 0.005, H * 0.5)))
        bmesh.ops.create_cube(bm_hw, size=1.0,
                              matrix=Matrix.Translation((rx, hl + 0.012, H * 0.36)) @ Matrix.Diagonal((0.06, 0.025, 0.03, 1.0)))
    ec.finalize_bmesh(f"{name}_Hardware", bm_hw, mat_lock, col, grp, pos_g=base_g, rot_deg_g=(0, yaw_deg, 0),
                      smooth=False, uv_scale=1.2)


# ---------------------------------------------------------------------------
# 6b) Authentic Coastal Port Props (Pallets, Sampling Drums, ROV Cases)
# ---------------------------------------------------------------------------
def build_port_props(mats, col, root):
    grp = ec.add_empty("CoastalPortProps", (0, 0, 0), col, root, size=0.4)

    # Pallet & ROV transit cases near Warehouse cargo bay doors (x=-18.5, z=11.5..18.5 — clear of road & lamps)
    bm_pal = bmesh.new()
    bm_cases = bmesh.new()
    bm_drums = bmesh.new()
    pallet_spots = [
        (-18.6, 0.95, 13.0,  12.0),
        (-18.6, 0.95, 16.4,  -8.0),
        ( -2.8, 0.95, 26.8,   5.0),
        ( 20.6, 0.85, -1.8, -14.0),
    ]
    for px, py, pz, yaw in pallet_spots:
        _bm_add_box(bm_pal, (1.18, 0.14, 0.96), (px, py + 0.07, pz), (0, yaw, 0))
    # Yellow ROV transit Pelican cases on warehouse & south pallets
    _bm_add_box(bm_cases, (0.78, 0.36, 0.54), (-18.6, 0.95 + 0.32, 13.0), (0, 14, 0))
    _bm_add_box(bm_cases, (0.64, 0.30, 0.44), (-18.6, 0.95 + 0.65, 13.0), (0, -6, 0))
    _bm_add_box(bm_cases, (0.84, 0.40, 0.58), (-2.8, 0.95 + 0.34, 26.8), (0, 8, 0))

    # Blue marine HDPE ocean-sampling drums clustered on pallets & beside warehouse
    drum_pts = [
        (-18.85, 0.95 + 0.14, 16.20), (-18.30, 0.95 + 0.14, 16.55), (-18.80, 0.95 + 0.14, 16.78),
        ( 20.42, 0.85 + 0.14, -1.98), ( 20.88, 0.85 + 0.14, -1.62),
        ( -4.25, 0.95,        27.40), ( -3.68, 0.95,        27.65),
    ]
    for dx, dy, dz in drum_pts:
        bmesh.ops.create_cone(bm_drums, cap_ends=True, segments=10, radius1=0.26, radius2=0.26, depth=0.86,
                              matrix=Matrix.Translation(ec.g2b((dx, dy + 0.43, dz))))
    ec.finalize_bmesh("PortCargoPallets", bm_pal, mats["wood_pallet"], col, grp, uv_scale=0.8)
    ec.finalize_bmesh("PortRovTransitCases", bm_cases, mats["yellow_crane"], col, grp, uv_scale=0.9)
    ec.finalize_bmesh("PortSamplingDrums", bm_drums, mats["drum_blue"], col, grp, smooth=True)


# ---------------------------------------------------------------------------
# 7) 8 Marine Swan-Neck Harbor Lamp Posts (Exact 8 Positions!)
# ---------------------------------------------------------------------------
def build_harbor_lamp_posts(mats, col, root):
    grp = ec.add_empty("HarborLampPosts", (0, 0, 0), col, root, size=0.5)
    lamp_specs = [
        ((-15.2, 0.95, -19.0), ( 1.0, 0.0,  0.0)),
        ((-15.2, 0.95,  -8.0), ( 1.0, 0.0,  0.0)),
        ((-15.2, 0.95,   5.0), ( 1.0, 0.0,  0.0)),
        ((-15.2, 0.95,  18.0), ( 1.0, 0.0,  0.0)),
        (( 15.2, 0.85, -14.0), (-1.0, 0.0,  0.0)),
        (( 15.2, 0.85,   1.0), (-1.0, 0.0,  0.0)),
        (( 15.2, 0.85,  17.0), (-1.0, 0.0,  0.0)),
        ((  0.0, 0.95,  23.2), ( 0.0, 0.0, -1.0)),
    ]
    for i, (bp, adir) in enumerate(lamp_specs):
        _build_swan_neck_lamp(i, bp, adir, mats, col, grp)


def _build_swan_neck_lamp(idx, base_g, arm_dir, mats, col, parent):
    bx, by, bz = base_g
    ax, _, az = arm_dir
    grp = ec.add_empty(f"HarborLampPost_{idx}", base_g, col, parent, size=0.2)

    bm_pole = bmesh.new()
    bmesh.ops.create_cone(bm_pole, cap_ends=True, segments=8, radius1=0.19, radius2=0.16, depth=0.10,
                          matrix=Matrix.Translation(ec.g2b((bx, by + 0.05, bz))))
    bmesh.ops.create_cone(bm_pole, cap_ends=True, segments=8, radius1=0.14, radius2=0.10, depth=0.45,
                          matrix=Matrix.Translation(ec.g2b((bx, by + 0.30, bz))))
    bmesh.ops.create_cone(bm_pole, cap_ends=True, segments=9, radius1=0.088, radius2=0.052, depth=2.55,
                          matrix=Matrix.Translation(ec.g2b((bx, by + 1.78, bz))))
    gx = bx + ax * 0.92
    gz = bz + az * 0.92
    bmesh.ops.create_cone(bm_pole, cap_ends=True, segments=10, radius1=0.09, radius2=0.05, depth=0.09,
                          matrix=Matrix.Translation(ec.g2b((gx, by + 3.44, gz))))
    ec.finalize_bmesh(f"LampPole_{idx}", bm_pole, mats["steel_dark"], col, grp, smooth=True)

    neck_pts = [
        (bx, by + 2.98, bz),
        (bx + ax * 0.06, by + 3.26, bz + az * 0.06),
        (bx + ax * 0.24, by + 3.50, bz + az * 0.24),
        (bx + ax * 0.52, by + 3.60, bz + az * 0.52),
        (bx + ax * 0.78, by + 3.54, bz + az * 0.78),
        (bx + ax * 0.92, by + 3.40, bz + az * 0.92),
    ]
    add_tube_path(f"LampSwanNeck_{idx}", neck_pts, 0.032, mats["steel_dark"], col, grp, segs=7)
    ec.add_cyl(f"LampHoodShade_{idx}", 0.26, 0.10, 0.11, (gx, by + 3.35, gz), mats["navy_trim"], col, grp, segs=12)

    bm_g = bmesh.new()
    bmesh.ops.create_uvsphere(bm_g, u_segments=12, v_segments=8, radius=0.145)
    bmesh.ops.scale(bm_g, vec=Vector((1.0, 1.0, 1.12)), verts=bm_g.verts)
    ec.finalize_bmesh(f"HarborLampGlobe_{idx}", bm_g, mats["lamp_globe"], col, grp,
                      pos_g=(gx, by + 3.22, gz), smooth=True, cast_shadow=False)


# ---------------------------------------------------------------------------
# 8) Port Red (-13, 0, -24) & Starboard Green (+13, 0, -24) Entrance Beacons
# ---------------------------------------------------------------------------
def build_entrance_beacons(mats, col, root):
    grp = ec.add_empty("EntranceBeaconTowers", (0, 0, 0), col, root, size=0.6)
    _build_single_beacon("PortBeacon", (-13.0, 0.0, -24.0), True, mats, col, grp)
    _build_single_beacon("StbdBeacon", ( 13.0, 0.0, -24.0), False, mats, col, grp)


def _build_single_beacon(prefix, base_g, is_port, mats, col, parent):
    bx, _, bz = base_g
    grp = ec.add_empty(f"{prefix}_Grp", base_g, col, parent, size=0.4)

    color_mat = mats["beacon_red"] if is_port else mats["beacon_green"]
    lens_mat = mats["lens_port"] if is_port else mats["lens_stbd"]
    lens_name = "BeaconLens_Port" if is_port else "BeaconLens_Stbd"

    # 1) Massive Octagonal Weathered Stone-and-Concrete Dolphin (y = -21.0 .. +1.62)
    # Sized cleanly at radius 0.93m so Port Beacon at (-13,-24) clears West Quay (-14,-24) cleanly!
    ec.add_cyl(f"{prefix}_DolphinSub", 1.12, 0.96, 20.25, (bx, -10.875, bz),
               mats["conc_submerged"], col, grp, segs=8, uv_scale=0.18)
    ec.add_cyl(f"{prefix}_DolphinTidal", 0.96, 0.93, 1.15, (bx, -0.175, bz),
               mats["conc_tidal"], col, grp, segs=8, uv_scale=0.42)
    ec.add_cyl(f"{prefix}_DolphinStone", 0.93, 0.90, 1.12, (bx, 0.96, bz),
               mats["stone_masonry"], col, grp, segs=8, uv_scale=0.48)
    ec.add_cyl(f"{prefix}_DolphinCap", 0.98, 0.96, 0.14, (bx, 1.57, bz),
               mats["conc_parapet"], col, grp, segs=8, uv_scale=0.45)
    add_torus_mesh(f"{prefix}_RubberRing", 0.91, 0.072, (bx, 0.56, bz),
                   mats["rubber_fender"], col, grp, n_maj=16, n_min=7)

    # 2) Tapered Striped Steel Beacon Tower (y = +1.64 .. +3.52)
    ec.add_cyl(f"{prefix}_BaseRing", 0.62, 0.58, 0.12, (bx, 1.70, bz), mats["steel_dark"], col, grp, segs=14)
    ec.add_cyl(f"{prefix}_SegBot", 0.56, 0.49, 0.64, (bx, 2.06, bz), color_mat, col, grp, segs=14)
    ec.add_cyl(f"{prefix}_SegMid", 0.49, 0.43, 0.56, (bx, 2.66, bz), mats["beacon_white"], col, grp, segs=14)
    ec.add_cyl(f"{prefix}_SegTop", 0.43, 0.38, 0.58, (bx, 3.23, bz), color_mat, col, grp, segs=14)
    hx_dir = 1.0 if is_port else -1.0
    add_cbox(f"{prefix}_Hatch", (0.08, 0.56, 0.36), (bx + hx_dir * 0.50, 2.15, bz),
             mats["steel_dark"], col, grp, chamfer=0.01)

    # 3) Exterior Galvanized Steel Climbing Ladder on sheltered harbor side (+Z)
    bm_lad = bmesh.new()
    lad_z = bz + 0.68
    for dx in (-0.18, +0.18):
        _bm_add_strut(bm_lad, (bx + dx, 0.45, bz + 0.98), (bx + dx, 3.60, lad_z), 0.020, segs=6)
    for ri in range(10):
        t = (ri + 0.5) / 10.0
        ry = 0.55 + t * 2.95
        rz = (bz + 0.98) * (1.0 - t) + lad_z * t
        _bm_add_strut(bm_lad, (bx - 0.18, ry, rz), (bx + 0.18, ry, rz), 0.014, segs=5)
    ec.finalize_bmesh(f"{prefix}_Ladder", bm_lad, mats["steel_galv"], col, grp, smooth=True)

    # 4) Upper Circular Maintenance Gallery (y = 3.54) with 8 Gusset Brackets & Steel Handrails
    gal_y, gal_r = 3.54, 0.72
    ec.add_cyl(f"{prefix}_GalleryDeck", gal_r, gal_r, 0.10, (bx, gal_y, bz),
               mats["steel_dark"], col, grp, segs=16)
    bm_brk = bmesh.new()
    bm_pst = bmesh.new()
    for bi in range(8):
        a = (bi / 8.0) * 2.0 * math.pi
        ca, sa = math.cos(a), math.sin(a)
        _bm_add_strut(bm_brk, (bx + ca * 0.40, gal_y - 0.34, bz + sa * 0.40),
                      (bx + ca * 0.68, gal_y - 0.04, bz + sa * 0.68), 0.024, segs=6)
        _bm_add_strut(bm_pst, (bx + ca * 0.68, gal_y + 0.04, bz + sa * 0.68),
                      (bx + ca * 0.68, gal_y + 0.56, bz + sa * 0.68), 0.018, segs=6)
    ec.finalize_bmesh(f"{prefix}_GalBrackets", bm_brk, mats["steel_dark"], col, grp, smooth=True)
    ec.finalize_bmesh(f"{prefix}_GalPosts", bm_pst, mats["steel_galv"], col, grp, smooth=True)
    add_torus_mesh(f"{prefix}_RailTop", 0.68, 0.020, (bx, gal_y + 0.56, bz),
                   mats["steel_galv"], col, grp, n_maj=16, n_min=6)
    add_torus_mesh(f"{prefix}_RailMid", 0.68, 0.014, (bx, gal_y + 0.30, bz),
                   mats["steel_galv"], col, grp, n_maj=16, n_min=6)

    # 5) Stepped Glass Fresnel Lantern Top (`BeaconLens_Port` / `BeaconLens_Stbd`)
    ec.add_cyl(f"{prefix}_LanternPed", 0.34, 0.30, 0.24, (bx, gal_y + 0.17, bz),
               mats["steel_dark"], col, grp, segs=14)
    bm_fl = bmesh.new()
    segs = 16
    profile = [
        (0.24, -0.22), (0.27, -0.15), (0.23, -0.11),
        (0.27, -0.04), (0.24,  0.00), (0.27,  0.04),
        (0.23,  0.11), (0.27,  0.15), (0.24,  0.22),
    ]
    rings = []
    for r_p, z_p in profile:
        rings.append([bm_fl.verts.new((math.cos((i / segs) * 2.0 * math.pi) * r_p,
                                       math.sin((i / segs) * 2.0 * math.pi) * r_p, z_p)) for i in range(segs)])
    for k in range(len(rings) - 1):
        for i in range(segs):
            j = (i + 1) % segs
            bm_fl.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
    bm_fl.faces.new(rings[0][::-1])
    bm_fl.faces.new(rings[-1])
    ec.finalize_bmesh(lens_name, bm_fl, lens_mat, col, grp,
                      pos_g=(bx, gal_y + 0.52, bz), smooth=True, smooth_angle_deg=42.0, cast_shadow=False)

    bm_cage = bmesh.new()
    for mi in range(4):
        a = mi * math.pi * 0.5 + math.pi * 0.25
        _bm_add_strut(bm_cage,
                      (bx + math.cos(a) * 0.285, gal_y + 0.28, bz + math.sin(a) * 0.285),
                      (bx + math.cos(a) * 0.285, gal_y + 0.78, bz + math.sin(a) * 0.285), 0.012, segs=5)
    ec.finalize_bmesh(f"{prefix}_LensCage", bm_cage, mats["steel_dark"], col, grp, smooth=True)
    ec.add_cyl(f"{prefix}_LanternRoof", 0.34, 0.12, 0.20, (bx, gal_y + 0.84, bz),
               mats["copper_aged"], col, grp, segs=12)
    ec.add_cyl(f"{prefix}_Finial", 0.03, 0.008, 0.32, (bx, gal_y + 1.08, bz),
               mats["copper_aged"], col, grp, segs=6)


# ---------------------------------------------------------------------------
# Preview-Only Aegean Coastal Studio Lighting, Water & Renders
# ---------------------------------------------------------------------------
def build_preview_stage(scene, mats, prev_col):
    ec.setup_world_gradient(scene, (0.14, 0.24, 0.34), (0.58, 0.74, 0.88), (0.20, 0.44, 0.76), strength=0.95)
    ec.add_sun("SunKey_Aegean", (42.0, 52.0, -34.0), 4.2, (1.0, 0.94, 0.84), prev_col, angle_deg=1.8)
    ec.add_sun("SunFill_Sky", (-38.0, 22.0, 32.0), 0.72, (0.64, 0.80, 1.0), prev_col, angle_deg=18.0)

    ec.add_point_light("Prev_PortLight", (-13.0, 4.15, -24.0), 140.0, (1.0, 0.22, 0.14), prev_col, radius=0.3)
    ec.add_point_light("Prev_StbdLight", ( 13.0, 4.15, -24.0), 140.0, (0.18, 1.0, 0.46), prev_col, radius=0.3)
    ec.add_point_light("Prev_SrvLight",  (-14.5, 2.55,  -5.0),  65.0, (0.18, 1.0, 0.78), prev_col, radius=0.25)

    bm_w = bmesh.new()
    bmesh.ops.create_grid(bm_w, x_segments=2, y_segments=2, size=90.0)
    ec.finalize_bmesh("Preview_WaterSurface", bm_w, mats["_preview_water"], prev_col,
                      pos_g=(0.0, 0.0, 0.0), smooth=False, uv_scale=0.14, cast_shadow=False, ensure_upward=True)

    bm_s = bmesh.new()
    bmesh.ops.create_grid(bm_s, x_segments=2, y_segments=2, size=90.0)
    ec.finalize_bmesh("Preview_SeabedFloor", bm_s, mats["_preview_seabed"], prev_col,
                      pos_g=(0.0, -21.0, 0.0), smooth=False, uv_scale=0.08, ensure_upward=True)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--samples", type=int, default=16)
    ap.add_argument("--no-render", action="store_true")
    args = ap.parse_args(argv)

    os.makedirs(OUT_DIR, exist_ok=True)
    os.makedirs(ec.TEX_DIR, exist_ok=True)
    os.makedirs(RENDERS_DIR, exist_ok=True)

    scene = ec.reset_scene()
    harbor_col = ec.make_col("AnaLiman_Root")
    prev_col = ec.make_col("PreviewOnly")

    mats = build_harbor_materials()
    root = ec.add_empty("AnaLiman_Root", (0.0, 0.0, 0.0), harbor_col, size=1.0)

    build_quays_and_hardware(mats, harbor_col, root)
    build_gantry_crane(mats, harbor_col, root)
    build_warehouse_and_control_tower(mats, harbor_col, root)
    build_east_office_and_fuel_station(mats, harbor_col, root)
    build_service_and_recharge_berth(mats, harbor_col, root)
    build_shipping_containers(mats, harbor_col, root)
    build_port_props(mats, harbor_col, root)
    build_harbor_lamp_posts(mats, harbor_col, root)
    build_entrance_beacons(mats, harbor_col, root)

    n_objs, n_tris = ec.count_stats(harbor_col)
    print(f"[STATS] AnaLiman_Root: {n_objs} mesh objects, {n_tris} triangles")

    glb_bytes = ec.export_env_glb(harbor_col, GLB_PATH)
    print(f"[EXPORT_OK] {GLB_PATH} | {glb_bytes / 1024.0:.1f} KB | {n_tris} tris")

    build_preview_stage(scene, mats, prev_col)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    print(f"[SAVE] {BLEND_PATH}")

    if not args.no_render:
        ec.configure_cycles(scene, samples=args.samples, exposure=-0.10)
        views = [
            {
                "name": "harbor_overview.png",
                "pos": (36.0, 26.0, -45.0),
                "tgt": (-2.0, 1.5, 3.0),
                "lens": 24.0,
                "rx": 960,
                "ry": 600,
            },
            {
                "name": "harbor_service_berth.png",
                "pos": (-3.5, 4.0, -13.2),
                "tgt": (-16.2, 2.1, -5.0),
                "lens": 28.0,
                "rx": 960,
                "ry": 600,
            },
            {
                "name": "harbor_entrance.png",
                "pos": (0.0, 6.2, -49.0),
                "tgt": (0.0, 2.2, -18.0),
                "lens": 22.0,
                "rx": 960,
                "ry": 600,
            },
            {
                "name": "harbor_east_and_tower.png",
                "pos": (-6.0, 10.5, -14.0),
                "tgt": (6.0, 2.5, 13.0),
                "lens": 24.0,
                "rx": 960,
                "ry": 600,
            },
            {
                "name": "harbor_submerged_valve.png",
                "pos": (-4.5, -2.2, -2.5),
                "tgt": (-12.5, -5.5, 5.0),
                "lens": 26.0,
                "rx": 960,
                "ry": 600,
                "hide": ["Preview_WaterSurface"],
            },
        ]
        ec.render_views(scene, prev_col, RENDERS_DIR, views)

    print("[DONE] oo_ana_liman build complete!")


if __name__ == "__main__":
    main()
