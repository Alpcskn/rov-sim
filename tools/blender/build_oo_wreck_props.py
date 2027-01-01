#!/usr/bin/env python3
r"""
Blender 5.3 PBR Builder for Open Ocean SS Marmara Wreck & Maritime Props.

Generates 8 glTF-2.0-native packed-PNG PBR assets in tools/blender/out/open_ocean/:
  1. oo_ss_marmara_wreck.glb  — 22 m Sunken Freighter Wreck (TRUE open drivable cargo hold!)
  2. oo_wreck_buoy.glb        — Ø1.7 m Orange/White Marine Salvage Marker Buoy w/ tripod tower
  3. oo_race_buoy_port.glb    — Port Can/Spar Red/White Slalom Buoy (dome: BuoyStrobeDome)
  4. oo_race_buoy_stbd.glb    — Starboard Conical Green/White Slalom Buoy (dome: BuoyStrobeDome)
  5. oo_slalom_pylon.glb      — 2.5 m Tapered Inflatable Racing Gate Pylon w/ pennant flag
  6. oo_service_buoy.glb      — Ø0.58 m White/Blue Harbor Service Buoy (dome: ServiceBuoyBeacon)
  7. oo_salvage_chest.glb     — Ornate Sunken Oak & Tarnished Brass Treasure Chest
  8. oo_salvage_vault.glb     — Captain's Bolted Brass & Ribbed Steel Strongbox Vault

Coordinate convention: Godot Y-up meters (+X right, +Y up, -Z forward), converted via
env_common.g2b((x, y, z)) -> (x, -z, y) for glTF export_yup=True.

Run:
  "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/blender/build_oo_wreck_props.py
"""

import json
import math
import os
import random
import struct
import sys

import bpy
import bmesh
import numpy as np
from mathutils import Vector, Matrix, Euler

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import env_common as ec

OUT_DIR = os.path.join(ec.OUT_ROOT, "open_ocean")
os.makedirs(OUT_DIR, exist_ok=True)
# Strictly isolate texture output directory to prevent races with sibling Blender agents!
ec.TEX_DIR = os.path.join(OUT_DIR, "tex_wreck")
os.makedirs(ec.TEX_DIR, exist_ok=True)
RENDER_DIR = os.path.join(OUT_DIR, "renders_wreck_props")
os.makedirs(RENDER_DIR, exist_ok=True)
BLEND_OUT = os.path.join(OUT_DIR, "oo_wreck_props.blend")


# ---------------------------------------------------------------------------
# 1) Custom Packed-PNG glTF-2.0 PBR Material Palette (ZERO unbaked Cycles nodes!)
# ---------------------------------------------------------------------------
def build_wreck_materials():
    S = 512
    u = np.linspace(0.0, 1.0, S, endpoint=False, dtype=np.float32)
    xx, yy = np.meshgrid(u, u)
    mats = {}

    # Realistic staggered maritime hull strake seams (long horizontal strakes + staggered vertical butt welds)
    def _plate_grid(nx_p=1.5, ny_p=3.0, riv_n=18.0):
        # Horizontal strake seam lines (continuous)
        sy = (np.abs((yy * ny_p) % 1.0 - 0.5) > 0.488).astype(np.float32)
        # Stagger vertical plate seams by half-plate per strake row!
        row_idx = np.floor(yy * ny_p)
        x_stag = (xx * nx_p + 0.5 * (row_idx % 2.0)) % 1.0
        sx = (np.abs(x_stag - 0.5) > 0.491).astype(np.float32)
        seam = np.clip(sx * 0.72 + sy * 0.85, 0.0, 1.0)
        # Subtle rivet dots along horizontal lap seams
        rx = np.abs(((xx * riv_n) % 1.0) - 0.5)
        ry = np.abs(((yy * riv_n) % 1.0) - 0.5)
        near_h = (np.abs(((yy * ny_p) % 1.0) - 0.5) > 0.425) & (np.abs(((yy * ny_p) % 1.0) - 0.5) < 0.475)
        rivet = (((rx * rx + ry * ry) < 0.028) & near_h).astype(np.float32)
        return seam, rivet

    seam_h, rivet_h = _plate_grid(1.5, 3.0, 22.0)

    # 1. Outer Rusted Freighter Hull (staggered riveted strakes, weathered dark marine iron, deep rust blooms & drips)
    n_base = ec._fbm(S, S, 5, 5, seed=701)
    n_rust = ec._fbm(S, S, 8, 5, seed=702)
    n_drip = ec._fbm(S, S, 14, 4, seed=703, scale_y=0.16)
    n_bio = ec._fbm(S, S, 10, 3, seed=704)
    rust_m = np.clip((n_rust * 0.58 + n_drip * 0.42 - 0.36) * 2.35, 0.0, 0.88)
    deep_rust = np.clip((n_rust * 0.65 + n_drip * 0.35 - 0.56) * 3.1, 0.0, 0.78)
    bio_m = np.clip((n_bio - 0.56) * 2.6, 0.0, 0.58)
    alb_hull = ec._srgb_mix((0.14, 0.17, 0.19), (0.25, 0.28, 0.30), n_base)
    alb_hull = alb_hull * (1 - rust_m[..., None]) + np.array([0.38, 0.17, 0.09], dtype=np.float32) * rust_m[..., None]
    alb_hull = alb_hull * (1 - deep_rust[..., None] * 0.55) + np.array([0.48, 0.21, 0.09], dtype=np.float32) * (deep_rust[..., None] * 0.55)
    alb_hull = alb_hull * (1 - bio_m[..., None]) + np.array([0.14, 0.22, 0.14], dtype=np.float32) * bio_m[..., None]
    alb_hull = alb_hull * (1.0 - seam_h[..., None] * 0.32) + rivet_h[..., None] * 0.045
    h_hull = np.clip(n_base * 0.42 + rust_m * 0.36 - seam_h * 0.28 + rivet_h * 0.24, 0.0, 1.0)
    rgh_hull = np.clip(0.58 + rust_m * 0.32 + bio_m * 0.12 - rivet_h * 0.08, 0.28, 0.96)
    mats["hull_outer"] = ec.make_gltf_pbr(
        "Wreck_HullOuter", alb_hull, rgh_hull, ec._height_to_normal(h_hull, 4.4),
        metallic=0.34, normal_strength=1.10)

    # 2. Anti-Fouling Lower Hull (weathered crimson-terracotta oxide + rust + encrustation)
    alb_af = ec._srgb_mix((0.36, 0.12, 0.09), (0.48, 0.17, 0.11), n_base)
    alb_af = alb_af * (1 - rust_m[..., None] * 0.55) + np.array([0.32, 0.16, 0.08], dtype=np.float32) * (rust_m[..., None] * 0.55)
    alb_af = alb_af * (1 - bio_m[..., None] * 0.85) + np.array([0.16, 0.24, 0.14], dtype=np.float32) * (bio_m[..., None] * 0.85)
    alb_af *= (1.0 - seam_h[..., None] * 0.42)
    mats["hull_antifoul"] = ec.make_gltf_pbr(
        "Wreck_HullAntifoul", alb_af, np.clip(0.68 + bio_m * 0.24, 0.4, 0.96),
        ec._height_to_normal(h_hull, 4.6), metallic=0.22, normal_strength=1.1)

    # 3. Inner Hold Steel (slightly brighter warm weathered oxide/grey so headlights & sun shafts read richly!)
    n_in = ec._fbm(S, S, 8, 4, seed=711)
    n_ir = ec._fbm(S, S, 12, 4, seed=712)
    irust = np.clip((n_ir - 0.40) * 2.6, 0.0, 0.82)
    alb_in = ec._srgb_mix((0.28, 0.31, 0.33), (0.42, 0.44, 0.45), n_in)
    alb_in = alb_in * (1 - irust[..., None]) + np.array([0.52, 0.26, 0.14], dtype=np.float32) * irust[..., None]
    alb_in *= (1.0 - seam_h[..., None] * 0.34)
    h_in = np.clip(n_in * 0.50 + irust * 0.30 - seam_h * 0.32 + rivet_h * 0.22, 0.0, 1.0)
    mats["hull_inner"] = ec.make_gltf_pbr(
        "Wreck_HullInner", alb_in, np.clip(0.60 + irust * 0.28, 0.38, 0.92),
        ec._height_to_normal(h_in, 3.8), metallic=0.30, normal_strength=1.0)

    # 4. Weathered Peeling Superstructure Paint (faded maritime cream/buff + rust bleed streaks)
    n_sp = ec._fbm(S, S, 7, 4, seed=721)
    n_sd = ec._fbm(S, S, 16, 4, seed=722, scale_y=0.18)
    peel = np.clip((n_sd - 0.48) * 3.0, 0.0, 0.85)
    alb_sp = ec._srgb_mix((0.54, 0.52, 0.46), (0.68, 0.65, 0.56), n_sp)
    alb_sp = alb_sp * (1 - peel[..., None]) + np.array([0.46, 0.20, 0.09], dtype=np.float32) * peel[..., None]
    alb_sp *= (1.0 - seam_h[..., None] * 0.32)
    h_sp = np.clip(0.65 - peel * 0.38 + n_sp * 0.20 - seam_h * 0.25, 0.0, 1.0)
    mats["superstructure_paint"] = ec.make_gltf_pbr(
        "Wreck_SuperstructurePaint", alb_sp, np.clip(0.64 + peel * 0.28, 0.42, 0.94),
        ec._height_to_normal(h_sp, 4.0), metallic=0.15, normal_strength=0.95)

    # 5. Heavy Corroded Structural Steel (I-beams, ribs, anchor, chain, funnel top, hatch coaming)
    n_st = ec._fbm(S, S, 10, 4, seed=731)
    r_st = np.clip((ec._fbm(S, S, 14, 3, seed=732) - 0.44) * 2.6, 0.0, 0.78)
    alb_st = ec._srgb_mix((0.18, 0.20, 0.22), (0.29, 0.31, 0.33), n_st)
    alb_st = alb_st * (1 - r_st[..., None]) + np.array([0.42, 0.19, 0.09], dtype=np.float32) * r_st[..., None]
    mats["steel_corroded"] = ec.make_gltf_pbr(
        "Wreck_SteelCorroded", alb_st, np.clip(0.48 + r_st * 0.38, 0.32, 0.92),
        ec._height_to_normal(n_st * 0.6 + r_st * 0.4, 3.6), metallic=0.55, normal_strength=0.95)

    # 6. Corroded Steel Deck Grating / Floor Plate (slotted industrial tread pattern)
    gx_g = (np.abs((xx * 14.0) % 1.0 - 0.5) < 0.36).astype(np.float32)
    gy_g = (np.abs((yy * 14.0) % 1.0 - 0.5) < 0.14).astype(np.float32)
    slot = gx_g * gy_g
    n_dg = ec._fbm(S, S, 10, 4, seed=741)
    alb_dg = ec._srgb_mix((0.24, 0.25, 0.24), (0.42, 0.28, 0.18), n_dg)
    alb_dg = alb_dg * (1.0 - slot[..., None] * 0.62)
    h_dg = np.clip(0.70 + n_dg * 0.22 - slot * 0.58, 0.0, 1.0)
    mats["deck_grate"] = ec.make_gltf_pbr(
        "Wreck_DeckGrate", alb_dg, np.clip(0.62 + slot * 0.30, 0.45, 0.95),
        ec._height_to_normal(h_dg, 5.0), metallic=0.42, normal_strength=1.15)

    # 7. Barnacle & Seabed Limestone/Coral Sediment Encrustation Mounds (blends organically into seabed sand!)
    n_bc1 = ec._fbm(S, S, 8, 5, seed=751)
    n_bc2 = ec._fbm(S, S, 28, 3, seed=752)
    barn = np.clip((n_bc2 - 0.60) * 4.2, 0.0, 1.0)
    algae_b = np.clip((ec._fbm(S, S, 10, 3, seed=753) - 0.48) * 2.5, 0.0, 0.68)
    alb_bc = ec._srgb_mix((0.26, 0.27, 0.21), (0.46, 0.45, 0.36), n_bc1)
    alb_bc = alb_bc * (1 - algae_b[..., None]) + np.array([0.17, 0.25, 0.14], dtype=np.float32) * algae_b[..., None]
    alb_bc = alb_bc * (1 - barn[..., None] * 0.42) + np.array([0.56, 0.54, 0.46], dtype=np.float32) * (barn[..., None] * 0.42)
    h_bc = np.clip(n_bc1 * 0.55 + n_bc2 * 0.30 + barn * 0.22, 0.0, 1.0)
    mats["barnacle_mound"] = ec.make_gltf_pbr(
        "Wreck_BarnacleMound", alb_bc, 0.88 + (1.0 - barn) * 0.08,
        ec._height_to_normal(h_bc, 5.2), metallic=0.0, normal_strength=1.15)

    # 8. Corroded Marine Bronze (stern propeller w/ verdigris patina)
    n_bz = ec._fbm(S, S, 10, 4, seed=761)
    verd = np.clip((ec._fbm(S, S, 12, 3, seed=762) - 0.52) * 3.0, 0.0, 0.72)
    alb_bz = ec._srgb_mix((0.46, 0.36, 0.18), (0.62, 0.48, 0.24), n_bz)
    alb_bz = alb_bz * (1 - verd[..., None]) + np.array([0.20, 0.44, 0.36], dtype=np.float32) * verd[..., None]
    mats["bronze_patina"] = ec.make_gltf_pbr(
        "Wreck_BronzePatina", alb_bz, np.clip(0.36 + verd * 0.45, 0.24, 0.88),
        ec._height_to_normal(n_bz * 0.6 + verd * 0.4, 3.2), metallic=0.72, normal_strength=0.85)

    # 9. Waterlogged Cargo Crate Wood
    n_cw = ec._fbm(S, S, 18, 4, seed=771, scale_y=0.16)
    pgap = (np.abs((xx * 6.0) % 1.0 - 0.5) > 0.475).astype(np.float32)
    alb_cw = ec._srgb_mix((0.20, 0.15, 0.10), (0.34, 0.25, 0.16), n_cw) * (1.0 - pgap[..., None] * 0.55)
    mats["crate_wood"] = ec.make_gltf_pbr(
        "Wreck_CrateWood", alb_cw, 0.82 + pgap * 0.14,
        ec._height_to_normal(n_cw * 0.65 - pgap * 0.45 + 0.35, 4.0), normal_strength=1.0)

    # 10. Funnel Accent Paint (weathered maritime red stripe)
    alb_fr = ec._srgb_mix((0.54, 0.14, 0.10), (0.68, 0.18, 0.12), n_sp)
    alb_fr = alb_fr * (1 - peel[..., None] * 0.72) + np.array([0.34, 0.16, 0.08], dtype=np.float32) * (peel[..., None] * 0.72)
    mats["funnel_red"] = ec.make_gltf_pbr(
        "Wreck_FunnelRed", alb_fr, np.clip(0.60 + peel * 0.30, 0.38, 0.94),
        ec._height_to_normal(h_sp, 3.6), metallic=0.18, normal_strength=0.9)

    # --- MARITIME BUOY & PYLON MATERIALS ---
    n_bp = ec._fbm(S, S, 14, 3, seed=801)
    n_wear = np.clip((ec._fbm(S, S, 10, 4, seed=802) - 0.64) * 3.0, 0.0, 0.55)
    n_bp_nrm = ec._height_to_normal(n_bp * 0.6 + n_wear * 0.4, 1.8)

    def _buoy_paint(name, c_lo, c_hi, wear_col=(0.45, 0.46, 0.45), wear_amt=0.35, rough=0.32, coat=0.38):
        alb = ec._srgb_mix(c_lo, c_hi, n_bp)
        alb = alb * (1 - n_wear[..., None] * wear_amt) + np.array(wear_col, dtype=np.float32) * (n_wear[..., None] * wear_amt)
        return ec.make_gltf_pbr(name, alb, np.clip(rough + n_wear * 0.30, 0.18, 0.85),
                                n_bp_nrm, metallic=0.06, coat=coat, normal_strength=0.45)

    mats["buoy_orange"] = _buoy_paint("Buoy_SalvageOrange", (0.88, 0.34, 0.05), (0.98, 0.46, 0.09),
                                      wear_col=(0.44, 0.24, 0.14), wear_amt=0.42, rough=0.38, coat=0.28)
    mats["buoy_white"] = _buoy_paint("Buoy_MarineWhite", (0.84, 0.86, 0.87), (0.94, 0.96, 0.97),
                                     wear_col=(0.56, 0.58, 0.54), wear_amt=0.26, rough=0.30, coat=0.38)
    mats["buoy_red"] = _buoy_paint("Buoy_PortRed", (0.82, 0.10, 0.11), (0.94, 0.16, 0.15),
                                   wear_col=(0.74, 0.72, 0.70), wear_amt=0.16, rough=0.28, coat=0.42)
    mats["buoy_green"] = _buoy_paint("Buoy_StbdGreen", (0.07, 0.56, 0.26), (0.13, 0.72, 0.34),
                                     wear_col=(0.64, 0.72, 0.66), wear_amt=0.16, rough=0.28, coat=0.42)
    mats["buoy_blue"] = _buoy_paint("Buoy_HarborBlue", (0.07, 0.34, 0.74), (0.14, 0.48, 0.88),
                                    wear_col=(0.68, 0.74, 0.80), wear_amt=0.14, rough=0.26, coat=0.44)
    mats["buoy_navy"] = _buoy_paint("Buoy_AntiFoulNavy", (0.05, 0.12, 0.24), (0.09, 0.19, 0.34),
                                    wear_col=(0.14, 0.24, 0.18), wear_amt=0.28, rough=0.48, coat=0.15)

    # Ribbed heavy black marine rubber fender
    rb_rib = 0.5 + 0.5 * np.sin(yy * 28.0 * 2.0 * math.pi)
    n_rb = ec._fbm(256, 256, 12, 3, seed=811)
    u256 = np.linspace(0.0, 1.0, 256, endpoint=False, dtype=np.float32)
    _, yy256 = np.meshgrid(u256, u256)
    h_rb = (0.5 + 0.5 * np.sin(yy256 * 24.0 * 2.0 * math.pi)) * 0.55 + n_rb * 0.45
    alb_rb = ec._srgb_mix((0.08, 0.085, 0.095), (0.15, 0.16, 0.17), n_rb)
    mats["rubber_fender"] = ec.make_gltf_pbr(
        "Buoy_RubberFender", alb_rb, 0.74 + (1.0 - n_rb) * 0.14,
        ec._height_to_normal(h_rb, 3.0), metallic=0.02, normal_strength=0.7)

    # Galvanized tower steel & polished marine stainless
    n_gv = ec._fbm(256, 256, 18, 3, seed=815)
    alb_gv = ec._srgb_mix((0.56, 0.60, 0.63), (0.76, 0.80, 0.83), n_gv)
    mats["steel_galv"] = ec.make_gltf_pbr(
        "Buoy_GalvSteel", alb_gv, 0.30 + (1.0 - n_gv) * 0.18,
        ec._height_to_normal(n_gv, 1.4), metallic=0.84, normal_strength=0.45)
    mats["steel_stainless"] = ec.make_gltf_pbr(
        "Buoy_Stainless", base_color=(0.82, 0.85, 0.88, 1.0), metallic=0.94, roughness=0.18)

    # Solar cell panel grid (256x256)
    xx256, yy256 = np.meshgrid(u256, u256)
    cell_x = (np.abs((xx256 * 6.0) % 1.0 - 0.5) > 0.45).astype(np.float32)
    cell_y = (np.abs((yy256 * 4.0) % 1.0 - 0.5) > 0.44).astype(np.float32)
    bus = (np.abs((xx256 * 18.0) % 1.0 - 0.5) > 0.46).astype(np.float32) * 0.45
    grid_s = np.clip(cell_x + cell_y + bus, 0.0, 1.0)
    alb_sol = ec._srgb_mix((0.04, 0.08, 0.22), (0.07, 0.14, 0.34), n_gv)
    alb_sol = alb_sol * (1.0 - grid_s[..., None]) + np.array([0.74, 0.78, 0.82], dtype=np.float32) * grid_s[..., None]
    mats["solar_panel"] = ec.make_gltf_pbr(
        "Buoy_SolarPanel", alb_sol, 0.12 + grid_s * 0.15,
        ec._height_to_normal(1.0 - (cell_x + cell_y) * 0.4, 1.8), metallic=0.35, coat=0.85, normal_strength=0.5)

    # Slalom Pylon High-Vis Yellow & Black Checkered Racing Column (clean cylindrical UV!)
    # Bottom band: yellow/black diagonal hazard; mid & upper: crisp checkered + bold racing bands
    chk_x = ((xx * 8.0).astype(np.int32)) % 2
    chk_y = ((yy * 14.0).astype(np.int32)) % 2
    checker = (chk_x ^ chk_y).astype(np.float32)
    # Create clean racing graphic zones along V (0 = bottom, 1 = top)
    in_chk_lo = ((yy >= 0.18) & (yy <= 0.42)).astype(np.float32)
    in_chk_hi = ((yy >= 0.64) & (yy <= 0.86)).astype(np.float32)
    in_blk_band = (((yy >= 0.14) & (yy < 0.18)) | ((yy > 0.42) & (yy < 0.46)) |
                   ((yy >= 0.60) & (yy < 0.64)) | ((yy > 0.86) & (yy < 0.90))).astype(np.float32)
    is_black = np.clip(in_blk_band + (in_chk_lo + in_chk_hi) * (1.0 - checker), 0.0, 1.0)
    alb_py = ec._srgb_mix((0.98, 0.78, 0.04), (0.08, 0.09, 0.11), is_black)
    # Subtle inflatable PVC horizontal rib shading
    pvc_rib = 0.5 + 0.5 * np.sin(yy * 12.0 * 2.0 * math.pi)
    mats["pylon_checker"] = ec.make_gltf_pbr(
        "Pylon_RaceChecker", alb_py, 0.26 + is_black * 0.08,
        ec._height_to_normal(pvc_rib * 0.25 + n_bp * 0.12, 1.4), metallic=0.04, coat=0.45, normal_strength=0.4)

    # Pylon Hex Float Base (high-vis racing yellow + dark vulcanized bumper)
    mats["pylon_yellow"] = _buoy_paint("Pylon_RaceYellow", (0.94, 0.72, 0.04), (1.0, 0.82, 0.10),
                                       wear_col=(0.45, 0.42, 0.30), wear_amt=0.14, rough=0.28, coat=0.42)

    # Fluttering Racing Pennant Flag (chevron yellow/orange/black)
    chev = (((xx * 4.0 + np.abs(yy - 0.5) * 3.0) % 1.0) < 0.45).astype(np.float32)
    border_f = ((yy < 0.10) | (yy > 0.90) | (xx < 0.08)).astype(np.float32)
    alb_flg = ec._srgb_mix((0.98, 0.46, 0.04), (1.0, 0.82, 0.08), chev)
    alb_flg = alb_flg * (1.0 - border_f[..., None]) + np.array([0.08, 0.09, 0.11], dtype=np.float32) * border_f[..., None]
    weave = (0.5 + 0.5 * np.sin(xx * 64.0 * 2.0 * math.pi)) * (0.5 + 0.5 * np.sin(yy * 64.0 * 2.0 * math.pi))
    mats["pennant_flag"] = ec.make_gltf_pbr(
        "Pylon_PennantFlag", alb_flg, 0.56, ec._height_to_normal(weave, 1.2),
        normal_strength=0.35, double_sided=True)

    # --- SALVAGE RELIC MATERIALS ---
    # Weathered Dark Marine Oak (rich horizontal wood grain flowing cleanly along planks + subtle algae patina)
    n_oak_f = ec._fbm(S, S, 6, 5, seed=851, scale_y=5.5)  # long horizontal grain fibers!
    n_oak_r = 0.5 + 0.5 * np.sin((yy * 18.0 + n_oak_f * 2.4) * 2.0 * math.pi)
    n_oak2 = ec._fbm(S, S, 8, 3, seed=852)
    oak_grain = n_oak_f * 0.62 + n_oak_r * 0.23 + n_oak2 * 0.15
    oak_alg = np.clip((ec._fbm(S, S, 10, 3, seed=853) - 0.66) * 3.0, 0.0, 0.36)
    alb_oak = ec._srgb_mix((0.12, 0.070, 0.038), (0.29, 0.175, 0.092), oak_grain)
    alb_oak = alb_oak * (1.0 - oak_alg[..., None]) + np.array([0.13, 0.23, 0.13], dtype=np.float32) * oak_alg[..., None]
    h_oak = np.clip(oak_grain * 0.78 + 0.15, 0.0, 1.0)
    mats["chest_oak"] = ec.make_gltf_pbr(
        "Relic_ChestOak", alb_oak, np.clip(0.58 + oak_alg * 0.24 + (1.0 - oak_grain) * 0.14, 0.38, 0.90),
        ec._height_to_normal(h_oak, 3.6), metallic=0.02, normal_strength=0.95)

    # Tarnished Antique Maritime Brass (treasure chest bands, straps, padlock, rivets)
    n_br = ec._fbm(S, S, 10, 4, seed=861)
    tarn = np.clip((ec._fbm(S, S, 12, 3, seed=862) - 0.54) * 2.8, 0.0, 0.65)
    verd_b = np.clip((ec._fbm(S, S, 16, 3, seed=863) - 0.72) * 4.0, 0.0, 0.45)
    alb_br = ec._srgb_mix((0.68, 0.50, 0.18), (0.94, 0.75, 0.28), n_br)
    alb_br = alb_br * (1.0 - tarn[..., None] * 0.55) + np.array([0.32, 0.24, 0.10], dtype=np.float32) * (tarn[..., None] * 0.55)
    alb_br = alb_br * (1.0 - verd_b[..., None] * 0.65) + np.array([0.18, 0.46, 0.38], dtype=np.float32) * (verd_b[..., None] * 0.65)
    mats["brass_antique"] = ec.make_gltf_pbr(
        "Relic_BrassAntique", alb_br, np.clip(0.24 + tarn * 0.34 + verd_b * 0.35, 0.16, 0.84),
        ec._height_to_normal(n_br * 0.5 + tarn * 0.5, 2.4), metallic=0.86, coat=0.15, normal_strength=0.65)

    # Forged Wrought Iron (chest carrying handles & backplates)
    n_fe = ec._fbm(256, 256, 12, 3, seed=868)
    alb_fe = ec._srgb_mix((0.14, 0.14, 0.15), (0.26, 0.24, 0.22), n_fe)
    mats["iron_forged"] = ec.make_gltf_pbr(
        "Relic_IronForged", alb_fe, 0.52 + (1.0 - n_fe) * 0.24,
        ec._height_to_normal(n_fe, 2.8), metallic=0.78, normal_strength=0.75)

    # Anodized Dark Marine Steel Case (Captain's Strongbox Vault)
    n_vs = ec._fbm(S, S, 12, 4, seed=871)
    n_vs_br = ec._fbm(S, S, 36, 3, seed=872, scale_y=0.18)
    alb_vs = ec._srgb_mix((0.13, 0.17, 0.22), (0.22, 0.27, 0.33), n_vs * 0.65 + n_vs_br * 0.35)
    mats["vault_steel"] = ec.make_gltf_pbr(
        "Relic_VaultSteel", alb_vs, np.clip(0.32 + (1.0 - n_vs) * 0.22, 0.20, 0.65),
        ec._height_to_normal(n_vs * 0.5 + n_vs_br * 0.5, 2.0), metallic=0.76, coat=0.18, normal_strength=0.6)

    # Machined Naval Brass (Vault front hatch plate, 4-spoke vault wheel, bolts)
    n_mb = ec._fbm(S, S, 14, 3, seed=878, scale_y=0.22)
    alb_mb = ec._srgb_mix((0.76, 0.58, 0.22), (0.94, 0.77, 0.34), n_mb)
    mats["brass_machined"] = ec.make_gltf_pbr(
        "Relic_BrassMachined", alb_mb, 0.22 + (1.0 - n_mb) * 0.16,
        ec._height_to_normal(n_mb, 1.5), metallic=0.90, coat=0.22, normal_strength=0.45)

    # Vault Cyan Accent Trim & Pressure Gauge Face
    mats["vault_cyan_trim"] = ec.make_gltf_pbr(
        "Relic_VaultCyanTrim", base_color=(0.14, 0.72, 0.84, 1.0), metallic=0.45, roughness=0.26, coat=0.35)

    # --- EMISSIVE BEACON DOMES & MARKERS ---
    mats["led_amber"] = ec.make_gltf_pbr(
        "Beacon_Amber", base_color=(1.0, 0.72, 0.16, 1.0), roughness=0.12, coat=0.6,
        emission_color=(1.0, 0.66, 0.10, 1.0), emission_strength=4.6)
    mats["led_red"] = ec.make_gltf_pbr(
        "Beacon_PortRed", base_color=(1.0, 0.18, 0.14, 1.0), roughness=0.10, coat=0.65,
        emission_color=(1.0, 0.16, 0.12, 1.0), emission_strength=4.8)
    mats["led_green"] = ec.make_gltf_pbr(
        "Beacon_StbdGreen", base_color=(0.12, 0.96, 0.44, 1.0), roughness=0.10, coat=0.65,
        emission_color=(0.12, 0.98, 0.42, 1.0), emission_strength=4.6)
    mats["led_cyan"] = ec.make_gltf_pbr(
        "Beacon_ServiceCyan", base_color=(0.14, 0.94, 0.88, 1.0), roughness=0.10, coat=0.65,
        emission_color=(0.12, 0.96, 0.90, 1.0), emission_strength=4.5)
    mats["led_teal_hold"] = ec.make_gltf_pbr(
        "Wreck_TealMarker", base_color=(0.20, 0.88, 0.84, 1.0), roughness=0.18,
        emission_color=(0.18, 0.86, 0.84, 1.0), emission_strength=2.6)

    # Preview-only helper materials (never exported!)
    mats["_preview_water"] = ec.make_gltf_pbr(
        "_PreviewWater", base_color=(0.06, 0.36, 0.50, 0.26), roughness=0.05,
        coat=0.85, alpha_blend=True, double_sided=True)
    n_sd = ec._fbm(S, S, 6, 4, seed=899)
    rip = 0.5 + 0.5 * np.sin((xx * 9.0 + n_sd * 1.4) * 2.0 * math.pi)
    h_sd = rip * 0.55 + n_sd * 0.45
    mats["_preview_sand"] = ec.make_gltf_pbr(
        "_PreviewSand", ec._srgb_mix((0.30, 0.31, 0.25), (0.48, 0.47, 0.38), h_sd),
        0.84, ec._height_to_normal(h_sd, 3.0), normal_strength=0.9)

    return mats


# ---------------------------------------------------------------------------
# Reusable Geometry Helpers (Godot Coordinates -> Blender BMesh)
# ---------------------------------------------------------------------------
def add_torus(name, r_maj, r_min, pos_g, mat, col, parent=None, rot_deg_g=(0, 0, 0),
              n_maj=28, n_min=14, uv_scale=1.5):
    """Creates a torus lying in horizontal Godot XZ plane (axis = Godot Y / Blender Z)."""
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


def add_sphere(name, rx, ry, rz, pos_g, mat, col, parent=None, rot_deg_g=(0, 0, 0),
               u_segs=24, v_segs=16, uv_scale=1.2, cast_shadow=True):
    """Creates an ellipsoid with Godot radii (rx, ry_up, rz)."""
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=u_segs, v_segments=v_segs, radius=1.0)
    bmesh.ops.scale(bm, vec=Vector((rx, rz, ry)), verts=bm.verts)
    return ec.finalize_bmesh(name, bm, mat, col, parent, pos_g, rot_deg_g,
                             smooth=True, smooth_angle_deg=60.0, uv_scale=uv_scale, cast_shadow=cast_shadow)


def add_lathe(name, profile_ry, pos_g, mat, col, parent=None, rot_deg_g=(0, 0, 0),
              segs=28, close_bot=True, close_top=True, cyl_uv=False, uv_scale=1.0):
    """Revolves a list of (radius, y_godot) points around Godot Y axis."""
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    y_min = min(p[1] for p in profile_ry)
    y_max = max(p[1] for p in profile_ry)
    y_span = max(y_max - y_min, 1e-4)

    rings = []
    for r, yg in profile_ry:
        ring = []
        for i in range(segs):
            a = (i / segs) * 2.0 * math.pi
            ring.append(bm.verts.new((math.cos(a) * r, math.sin(a) * r, yg)))
        rings.append((ring, (yg - y_min) / y_span))

    for k in range(len(rings) - 1):
        r0, v0 = rings[k]
        r1, v1 = rings[k + 1]
        for i in range(segs):
            j = (i + 1) % segs
            f = bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
            if cyl_uv:
                u0 = i / segs
                u1 = (i + 1) / segs
                for loop, uvc in zip(f.loops, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]):
                    loop[uv_layer].uv = uvc

    if close_bot and profile_ry[0][0] > 1e-4:
        c_bot = bm.verts.new((0.0, 0.0, profile_ry[0][1]))
        r0 = rings[0][0]
        for i in range(segs):
            j = (i + 1) % segs
            f = bm.faces.new((r0[j], r0[i], c_bot))
            if cyl_uv:
                for loop in f.loops:
                    loop[uv_layer].uv = (0.5, 0.0)
    if close_top and profile_ry[-1][0] > 1e-4:
        c_top = bm.verts.new((0.0, 0.0, profile_ry[-1][1]))
        rt = rings[-1][0]
        for i in range(segs):
            j = (i + 1) % segs
            f = bm.faces.new((rt[i], rt[j], c_top))
            if cyl_uv:
                for loop in f.loops:
                    loop[uv_layer].uv = (0.5, 1.0)

    return ec.finalize_bmesh(name, bm, mat, col, parent, pos_g, rot_deg_g,
                             smooth=True, smooth_angle_deg=42.0,
                             uv_scale=uv_scale, auto_uv=(not cyl_uv))


def add_chain_link(bm, center_b, quat, length=0.22, width=0.13, wire_r=0.024, segs_ring=14, segs_tube=8):
    """Appends one oval anchor chain link into an existing bmesh (in Blender coordinates)."""
    pts = []
    half_s = max(0.01, (length - width) * 0.5)
    rad_e = width * 0.5
    for i in range(segs_ring):
        t = i / segs_ring
        if t < 0.5:
            ang = -math.pi * 0.5 + (t / 0.5) * math.pi
            lx = half_s + math.cos(ang) * rad_e
            ly = math.sin(ang) * rad_e
        else:
            ang = math.pi * 0.5 + ((t - 0.5) / 0.5) * math.pi
            lx = -half_s + math.cos(ang) * rad_e
            ly = math.sin(ang) * rad_e
        pts.append(Vector((lx, ly, 0.0)))

    n = len(pts)
    rings = []
    for i in range(n):
        p_prev = pts[(i - 1) % n]
        p_next = pts[(i + 1) % n]
        tang = (p_next - p_prev).normalized()
        nrm = Vector((0.0, 0.0, 1.0))
        rad_v = tang.cross(nrm).normalized()
        ring = []
        for j in range(segs_tube):
            b = (j / segs_tube) * 2.0 * math.pi
            local_p = pts[i] + (rad_v * math.cos(b) + nrm * math.sin(b)) * wire_r
            ring.append(bm.verts.new(center_b + quat @ local_p))
        rings.append(ring)
    for i in range(n):
        in_ = (i + 1) % n
        for j in range(segs_tube):
            jn = (j + 1) % segs_tube
            bm.faces.new((rings[i][j], rings[in_][j], rings[in_][jn], rings[i][jn]))


def add_octa_radar_reflector(name, pos_g, size, mat, col, parent=None):
    """Creates a realistic 3-plane interlocking octahedral marine radar reflector."""
    bm = bmesh.new()
    t = size * 0.045
    # 3 orthogonal diamond plates rotated 45 deg
    mats_r = [
        Matrix.Rotation(math.radians(45.0), 4, 'Z') @ Matrix.Rotation(math.radians(45.0), 4, 'X'),
        Matrix.Rotation(math.radians(45.0), 4, 'Z') @ Matrix.Rotation(math.radians(45.0), 4, 'X') @ Matrix.Rotation(math.pi * 0.5, 4, 'Y'),
        Matrix.Rotation(math.radians(45.0), 4, 'Z') @ Matrix.Rotation(math.radians(45.0), 4, 'X') @ Matrix.Rotation(math.pi * 0.5, 4, 'X'),
    ]
    for mr in mats_r:
        res = bmesh.ops.create_cube(bm, size=1.0)
        vs = res['verts']
        bmesh.ops.scale(bm, vec=Vector((size, size, t)), verts=vs)
        bmesh.ops.transform(bm, matrix=mr, verts=vs)
    return ec.finalize_bmesh(name, bm, mat, col, parent, pos_g, smooth=False, uv_scale=2.0)


# ---------------------------------------------------------------------------
# 2) ASSET 1: SS MARMARA — 22 m Sunken Freighter Wreck (OPEN DRIVABLE INTERIOR!)
# ---------------------------------------------------------------------------
def build_ss_marmara_wreck(mats):
    col = ec.make_col("Col_SS_Marmara")
    root = ec.add_empty("SS_Marmara_Root", (0.0, 0.0, 0.0), col, size=1.0)
    rng = random.Random(1954)

    # -----------------------------------------------------------------------
    # A) CURVED DOUBLE-WALLED SHIP HULL SHELL (U-Channel Loft: z in [-11.0, +11.0])
    #    Invariant:
    #      - Floor top surface strictly y = +0.60 m (keel bottom rests at y = 0.0)
    #      - Clear inner corridor width x in [-2.48, +2.48] (> 4.9 m!)
    #      - Upper gunwale / bulwarks wrap smoothly up to y = 5.38 m outside |x| >= 3.30
    # -----------------------------------------------------------------------
    bm_hull = bmesh.new()
    n_z = 26
    zs = [-11.0 + 22.0 * (i / n_z) for i in range(n_z + 1)]

    # Cross-section loop (counter-clockwise around the U-shaped hull cross-section in Godot X-Y):
    # Outer port gunwale -> outer port hull curve -> keel bottom -> outer stbd hull curve ->
    # outer stbd gunwale -> inner stbd bulwark -> stbd catwalk deck -> inner stbd hold wall ->
    # hold floor (y=0.60) -> inner port hold wall -> port catwalk deck -> inner port bulwark -> back!
    def hull_section_pts(z):
        # Subtle longitudinal freighter sheer & beam swell (widest amidships, gentle taper at ends)
        u_z = z / 11.0  # -1 bow .. +1 stern
        end_taper = 1.0 - 0.065 * (u_z * u_z) ** 1.5
        # Subtle organic rust buckling on outer plating ONLY (never touching interior corridor!)
        dent_l = 0.055 * math.sin(z * 0.85 + 0.7) + 0.032 * math.cos(z * 1.9 - 0.4)
        dent_r = 0.055 * math.sin(z * 0.78 - 1.1) + 0.032 * math.cos(z * 1.7 + 0.9)
        sheer = 0.14 * (u_z * u_z)  # gentle classic ship sheer rising slightly at bow & stern
        bulwark_h = 0.58 + sheer
        # Bulwark slight collapse notch on port midships
        if -1.8 < z < 2.2:
            bulwark_l = bulwark_h - 0.18 * math.cos((z - 0.2) * 0.75)
        else:
            bulwark_l = bulwark_h

        w_mid = 3.56 * end_taper
        w_top = 3.64 * end_taper
        w_bilge = 3.32 * end_taper
        w_keel = 2.42 * end_taper

        pts_xy = [
            # Outer Port (top to keel)
            (-w_top - dent_l * 0.5, 4.75 + bulwark_l),
            (-w_top - dent_l * 0.6, 4.75 + sheer * 0.3),
            (-w_mid - dent_l, 3.45),
            (-w_mid - dent_l * 0.8, 2.15),
            (-w_bilge - dent_l * 0.4, 1.05),
            (-w_keel - 0.48, 0.34),
            (-w_keel, 0.02),
            # Flat keel bottom resting on seabed y = 0.0
            (0.0, 0.0),
            # Outer Starboard (keel to top)
            (w_keel, 0.02),
            (w_keel + 0.48, 0.34),
            (w_bilge + dent_r * 0.4, 1.05),
            (w_mid + dent_r * 0.8, 2.15),
            (w_mid + dent_r, 3.45),
            (w_top + dent_r * 0.6, 4.75 + sheer * 0.3),
            (w_top + dent_r * 0.5, 4.75 + bulwark_h),
            # Starboard bulwark top cap & inner bulwark
            (w_top - 0.16, 4.75 + bulwark_h),
            (w_top - 0.18, 4.75),
            # Starboard side deck (top at y = 4.75, inner coaming edge at x = +2.50)
            (2.50, 4.75),
            (2.50, 4.20),
            # Starboard inner hold wall (x = +2.50 down to clean fillet at y = 0.60, |x| >= 2.46!)
            (2.50, 2.40),
            (2.50, 0.72),
            (2.46, 0.60),
            # Hold floor strictly flat at y = +0.60 m!
            (0.0, 0.60),
            (-2.46, 0.60),
            # Port inner hold wall (x = -2.50)
            (-2.50, 0.72),
            (-2.50, 2.40),
            (-2.50, 4.20),
            (-2.50, 4.75),
            # Port side deck & inner bulwark
            (-w_top + 0.18, 4.75),
            (-w_top + 0.16, 4.75 + bulwark_l),
        ]
        return pts_xy

    rings = []
    for z in zs:
        ring = [bm_hull.verts.new(ec.g2b((x, y, z))) for (x, y) in hull_section_pts(z)]
        rings.append(ring)

    n_p = len(rings[0])
    # Assign material indices: 0 = hull_outer, 1 = hull_antifoul (lower outer), 2 = hull_inner (interior hold)
    for kz in range(len(rings) - 1):
        r0, r1 = rings[kz], rings[kz + 1]
        for i in range(n_p):
            j = (i + 1) % n_p
            f = bm_hull.faces.new((r0[i], r0[j], r1[j], r1[i]))
            if 3 <= i <= 10:
                f.material_index = 1  # Lower antifoul boot-top
            elif 17 <= i <= 27:
                f.material_index = 2  # Inner cargo hold walls & floor
            else:
                f.material_index = 0  # Upper outer hull & gunwales

    # Cap bow (z = -11.0) and stern (z = +11.0) cross-section wall thickness (leaves inner U-cavity 100% OPEN!)
    # Pair outer vertices with inner vertices cleanly around the U-profile
    def cap_u_end(ring, flip=False):
        # Connect outer indices (0..14) against inner indices (29..15) in matching pairs!
        # Let's verify: len(ring) == 30.
        # Pair k with (29 - k) for k in 0..14 -> 14 quads forming exact solid wall cross-section cap!
        for k in range(14):
            a = ring[k]
            b = ring[k + 1]
            c = ring[29 - (k + 1)]
            d = ring[29 - k]
            verts = (d, c, b, a) if flip else (a, b, c, d)
            f = bm_hull.faces.new(verts)
            f.material_index = 0

    cap_u_end(rings[0], flip=True)
    cap_u_end(rings[-1], flip=False)

    hull_obj = ec.finalize_bmesh("Marmara_HullShell", bm_hull, mats["hull_outer"], col, root,
                                 smooth=True, smooth_angle_deg=36.0, uv_scale=0.32)
    ec.set_mat(hull_obj, mats["hull_antifoul"], 1)
    ec.set_mat(hull_obj, mats["hull_inner"], 2)

    # Exterior welded steel rub-strake rails & hull strake bands along both flanks
    for side in (-1.0, 1.0):
        for ridx, (ry, rz_amp, thk) in enumerate([(1.95, 0.08, 0.14), (3.65, 0.07, 0.13), (4.68, 0.09, 0.16)]):
            pts = []
            for k in range(15):
                z = -10.8 + 21.6 * (k / 14.0)
                u_z = z / 11.0
                taper = 1.0 - 0.065 * (u_z * u_z) ** 1.5
                w = (3.62 if ry > 4.0 else 3.58) * taper + 0.05
                pts.append((side * w, ry + (0.12 * u_z * u_z if ry > 4.0 else 0.0), z))
            for k in range(len(pts) - 1):
                ec.add_strut(f"HullRubRail_{side}_{ridx}_{k}", pts[k], pts[k + 1],
                             thk * 0.55, mats["steel_corroded"], col, root, segs=8)

    # -----------------------------------------------------------------------
    # B) FORWARD & AFT DECK ROOFS (y = 4.20 underside .. 4.76 cambered top!)
    #    Strictly z in [-11.0, -3.42] and [+3.42, +11.0] -> HATCH z in [-3.4, +3.4] 100% OPEN!
    # -----------------------------------------------------------------------
    for tag, z0, z1 in [("FwdDeck", -11.0, -3.44), ("AftDeck", 3.44, 11.0)]:
        bm_d = bmesh.new()
        nx_d, nz_d = 10, 6
        # Top cambered surface (y = 4.75 at edges, 4.88 at center) & flat underside (y = 4.205)
        top_g, bot_g = [], []
        for iz in range(nz_d + 1):
            tz = iz / nz_d
            z = z0 + (z1 - z0) * tz
            u_z = z / 11.0
            hw = 3.50 * (1.0 - 0.065 * (u_z * u_z) ** 1.5)
            sheer = 0.14 * (u_z * u_z)
            trow, brow = [], []
            for ix in range(nx_d + 1):
                tx = -1.0 + 2.0 * (ix / nx_d)
                x = tx * hw
                camber = 0.11 * (1.0 - tx * tx)
                trow.append(bm_d.verts.new(ec.g2b((x, 4.75 + camber + sheer * 0.3, z))))
                brow.append(bm_d.verts.new(ec.g2b((x, 4.21, z))))
            top_g.append(trow)
            bot_g.append(brow)
        for iz in range(nz_d):
            for ix in range(nx_d):
                f_t = bm_d.faces.new((top_g[iz][ix], top_g[iz][ix + 1], top_g[iz + 1][ix + 1], top_g[iz + 1][ix]))
                f_t.material_index = 0
                f_b = bm_d.faces.new((bot_g[iz][ix], bot_g[iz + 1][ix], bot_g[iz + 1][ix + 1], bot_g[iz][ix + 1]))
                f_b.material_index = 1
        # End thickness faces
        for ix in range(nx_d):
            bm_d.faces.new((top_g[0][ix + 1], top_g[0][ix], bot_g[0][ix], bot_g[0][ix + 1]))
            bm_d.faces.new((top_g[-1][ix], top_g[-1][ix + 1], bot_g[-1][ix + 1], bot_g[-1][ix]))
        for iz in range(nz_d):
            bm_d.faces.new((top_g[iz][0], top_g[iz + 1][0], bot_g[iz + 1][0], bot_g[iz][0]))
            bm_d.faces.new((top_g[iz + 1][-1], top_g[iz][-1], bot_g[iz][-1], bot_g[iz + 1][-1]))
        dobj = ec.finalize_bmesh(f"Marmara_{tag}", bm_d, mats["hull_outer"], col, root,
                                 smooth=True, smooth_angle_deg=32.0, uv_scale=0.35)
        ec.set_mat(dobj, mats["hull_inner"], 1)

    # -----------------------------------------------------------------------
    # C) TORN FLARED RAKED SHIP BOW CHEEK PLATES & JAGGED BREACH FRAMING (z in [-11.0, -15.4])
    #    Dramatic raked clipper-freighter bow rake sweeping forward at upper forecastle!
    #    Strictly |x| >= 2.50 so Bow Portal x in [-2.45, +2.45] is 100% OPEN!
    # -----------------------------------------------------------------------
    for side in (-1.0, 1.0):
        s_tag = "Port" if side < 0 else "Stbd"
        bm_bow = bmesh.new()
        # Graceful raked ship bow stations: upper sheer sweeps forward to z=-15.3 while lower forefoot rakes back!
        stations = [
            # (z_bot, z_top, x_outer_top, x_outer_bot, x_inner, y_top_sheer, y_bot)
            (-10.90, -10.90, 3.44, 2.95, 2.52, 5.42, 0.04),
            (-11.75, -12.15, 3.42, 2.90, 2.52, 5.64, 0.06),
            (-12.50, -13.35, 3.30, 2.84, 2.54, 5.82 if side > 0 else 5.58, 0.14),
            (-13.15, -14.40, 3.08, 2.78, 2.56, 5.20 if side > 0 else 4.65, 0.36),
            (-13.65, -15.25, 2.86, 2.70, 2.58, 4.15 if side > 0 else 3.55, 0.88),
        ]
        n_v = 8
        s_rings = []
        for si, (zb, zt, xo_t, xo_b, xi, yt, yb) in enumerate(stations):
            ring = []
            # Outer curved flared ship bow plating (top -> bottom)
            for k in range(n_v):
                ty = 1.0 - k / (n_v - 1)
                y = yb + (yt - yb) * ty
                z_raked = zb + (zt - zb) * (ty ** 1.25)
                flare = 0.32 * (ty ** 1.7)
                jag = (0.16 * math.sin(k * 2.3 + side) if si >= 3 else 0.0)
                x = side * (xo_b + (xo_t - xo_b) * ty + flare + jag)
                z_j = z_raked - (0.34 * math.sin(k * 2.1 + side * 0.8) if si == len(stations) - 1 else 0.0)
                ring.append(bm_bow.verts.new(ec.g2b((x, y, z_j))))
            # Inner bow plating thickness (bottom -> top, strictly |x| >= 2.52!)
            for k in range(n_v):
                ty = k / (n_v - 1)
                y = yb + (yt - yb) * ty
                z_raked = zb + (zt - zb) * (ty ** 1.25)
                x = side * (xi + 0.08 * ty + (0.06 if si >= 3 else 0.0))
                z_j = z_raked - (0.28 * math.sin((n_v - 1 - k) * 2.1 + side * 0.8) if si == len(stations) - 1 else 0.0)
                ring.append(bm_bow.verts.new(ec.g2b((x, y, z_j))))
            s_rings.append(ring)

        m_p = len(s_rings[0])
        for ks in range(len(s_rings) - 1):
            r0, r1 = s_rings[ks], s_rings[ks + 1]
            for i in range(m_p):
                j = (i + 1) % m_p
                f = bm_bow.faces.new((r0[i], r0[j], r1[j], r1[i]))
                f.material_index = 1 if (4 <= i <= 6) else 0
        # Cap torn front breach rim
        for k in range(n_v - 1):
            a, b = s_rings[-1][k], s_rings[-1][k + 1]
            c, d = s_rings[-1][m_p - 1 - (k + 1)], s_rings[-1][m_p - 1 - k]
            bm_bow.faces.new((a, b, c, d))
        b_obj = ec.finalize_bmesh(f"Marmara_BowCheek_{s_tag}", bm_bow, mats["hull_outer"], col, root,
                                  smooth=True, smooth_angle_deg=36.0, uv_scale=0.35)
        ec.set_mat(b_obj, mats["hull_antifoul"], 1)

        # Jagged peeled steel breach shards jutting outward from bow breach edge (strictly |x| >= 2.68!)
        for sh_i, (sy, sz, slen, sang_y, sang_z) in enumerate([
            (4.55, -14.5, 1.45, side * -32.0, side * 16.0),
            (3.15, -14.7, 1.20, side * -40.0, side * -12.0),
            (1.80, -14.0, 1.08, side * -26.0, side * 18.0),
        ]):
            ec.add_box(f"BowBreachShard_{s_tag}_{sh_i}", (0.12, 0.56, slen),
                       (side * 2.98, sy, sz), mats["steel_corroded"], col, root,
                       rot_deg_g=(rng.uniform(-12, 12), sang_y, sang_z), bevel=0.015, uv_scale=0.6)

        # Exposed broken deck girder stubs on outer bow cheeks
        ec.add_box(f"BowGirderStub_{s_tag}", (0.28, 0.28, 2.4),
                   (side * 2.92, 4.65, -12.3), mats["steel_corroded"], col, root,
                   rot_deg_g=(rng.uniform(-6, 4), side * -12.0, side * 6.0), bevel=0.02)

    # Heavy Rusted Bower Anchor & Draped Anchor Chain on Port Bow Cheek (strictly x <= -2.95!)
    # Hawsepipe reinforcement collar on port & stbd bow cheeks
    for side, s_tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        add_torus(f"HawseCollar_{s_tag}", 0.26, 0.08, (side * 3.36, 3.65, -12.15),
                  mats["steel_corroded"], col, root, rot_deg_g=(0, side * -18, 90), n_maj=18, n_min=10)

    # Sculpted Hall's Stockless Bower Anchor hanging off Port Bow Cheek
    anc_grp = ec.add_empty("Marmara_PortAnchor", (-3.58, 2.15, -12.35), col, root, rot_deg_g=(12, -16, 18), size=0.3)
    # Main forged shank
    ec.add_box("Anchor_Shank", (0.15, 1.48, 0.16), (-3.58, 2.15, -12.35), mats["steel_corroded"], col, anc_grp,
               rot_deg_g=(12, -16, 18), bevel=0.025)
    # Top shackle ring
    add_torus("Anchor_Ring", 0.16, 0.042, (-3.82, 2.86, -12.22), mats["steel_corroded"], col, anc_grp,
              rot_deg_g=(90, -16, 18), n_maj=16, n_min=8)
    # Heavy crown base + twin curved flukes
    ec.add_box("Anchor_Crown", (0.24, 0.28, 0.78), (-3.36, 1.40, -12.48), mats["steel_corroded"], col, anc_grp,
               rot_deg_g=(12, -16, 18), bevel=0.04)
    for f_s in (-1.0, 1.0):
        ec.add_box(f"Anchor_Fluke_{f_s}", (0.18, 0.86, 0.26),
                   (-3.46 + f_s * 0.08, 1.78, -12.46 + f_s * 0.34),
                   mats["steel_corroded"], col, anc_grp,
                   rot_deg_g=(12 + f_s * 24, -16, 18 + f_s * 8), bevel=0.03)

    # Draped individual interlocking anchor chain links from Port Hawsepipe down to seabed & forward!
    bm_chain = bmesh.new()
    chain_pts_g = [
        (-3.36, 3.65, -12.15), (-3.54, 3.40, -12.18), (-3.68, 3.12, -12.20),
        (-3.78, 2.82, -12.22), (-3.76, 2.48, -12.26), (-3.70, 2.12, -12.32),
        (-3.62, 1.76, -12.40), (-3.54, 1.40, -12.50), (-3.48, 1.04, -12.64),
        (-3.44, 0.68, -12.82), (-3.46, 0.34, -13.06), (-3.56, 0.12, -13.38),
        (-3.74, 0.08, -13.72), (-3.98, 0.08, -14.04), (-4.22, 0.08, -14.32),
    ]
    # Subdivide chain curve for tight interlocking links
    chain_dense = []
    for i in range(len(chain_pts_g) - 1):
        a = Vector(chain_pts_g[i])
        b = Vector(chain_pts_g[i + 1])
        chain_dense.append(a)
        chain_dense.append(a.lerp(b, 0.5))
    chain_dense.append(Vector(chain_pts_g[-1]))
    for idx in range(len(chain_dense) - 1):
        pa = ec.g2b(chain_dense[idx])
        pb = ec.g2b(chain_dense[idx + 1])
        mid = (pa + pb) * 0.5
        tang = (pb - pa).normalized()
        q = tang.to_track_quat('X', 'Z')
        if idx % 2 == 1:
            q = q @ Matrix.Rotation(math.pi * 0.5, 3, 'X').to_quaternion()
        add_chain_link(bm_chain, mid, q, length=0.24, width=0.14, wire_r=0.026, segs_ring=12, segs_tube=7)
    ec.finalize_bmesh("Marmara_AnchorChain", bm_chain, mats["steel_corroded"], col, root,
                      smooth=True, smooth_angle_deg=55.0, uv_scale=2.0)

    # -----------------------------------------------------------------------
    # D) STERN QUARTERS & BROKEN CORRODED BRONZE PROPELLER (z in [+11.0, +13.0])
    #    Strictly |x| >= 2.50 so Stern Portal x in [-2.45, +2.45] is 100% OPEN!
    # -----------------------------------------------------------------------
    for side in (-1.0, 1.0):
        s_tag = "Port" if side < 0 else "Stbd"
        bm_st = bmesh.new()
        st_stations = [
            (10.90, 3.44, 2.95, 2.52, 5.40, 0.05),
            (11.75, 3.24, 2.86, 2.54, 5.36, 0.16),
            (12.55, 2.94, 2.74, 2.56, 4.95 if side > 0 else 4.35, 0.42),
        ]
        n_v = 6
        st_rings = []
        for si, (z, xo_t, xo_b, xi, yt, yb) in enumerate(st_stations):
            ring = []
            for k in range(n_v):
                ty = 1.0 - k / (n_v - 1)
                y = yb + (yt - yb) * ty
                x = side * (xo_b + (xo_t - xo_b) * ty)
                ring.append(bm_st.verts.new(ec.g2b((x, y, z))))
            for k in range(n_v):
                ty = k / (n_v - 1)
                y = yb + (yt - yb) * ty
                x = side * (xi + 0.06 * ty)
                ring.append(bm_st.verts.new(ec.g2b((x, y, z))))
            st_rings.append(ring)
        m_p = len(st_rings[0])
        for ks in range(len(st_rings) - 1):
            r0, r1 = st_rings[ks], st_rings[ks + 1]
            for i in range(m_p):
                j = (i + 1) % m_p
                f = bm_st.faces.new((r0[i], r0[j], r1[j], r1[i]))
                f.material_index = 1 if (3 <= i <= 4) else 0
        for k in range(n_v - 1):
            a, b = st_rings[-1][k], st_rings[-1][k + 1]
            c, d = st_rings[-1][m_p - 1 - (k + 1)], st_rings[-1][m_p - 1 - k]
            bm_st.faces.new((a, b, c, d))
        sobj = ec.finalize_bmesh(f"Marmara_SternQuarter_{s_tag}", bm_st, mats["hull_outer"], col, root,
                                 smooth=True, smooth_angle_deg=34.0, uv_scale=0.35)
        ec.set_mat(sobj, mats["hull_antifoul"], 1)

    # Stern keel skeg (strictly below y <= 0.56!) + detached corroded 4-blade bronze propeller resting at stbd stern!
    ec.add_box("Marmara_SternKeelSkeg", (0.48, 0.54, 1.85), (0.0, 0.27, 11.75),
               mats["hull_antifoul"], col, root, bevel=0.04)
    # 4-blade bronze ship propeller leaning dramatically on seabed off starboard stern quarter (x=+3.25, z=+12.1)
    prop_grp = ec.add_empty("Marmara_BrokenPropeller", (3.25, 0.58, 12.15), col, root, rot_deg_g=(62, -28, 15), size=0.3)
    ec.add_cyl("Prop_Hub", 0.26, 0.22, 0.52, (3.25, 0.58, 12.15), mats["bronze_patina"], col, prop_grp,
               rot_deg_g=(62, -28, 15), segs=16, bevel=0.02)
    bm_bl = bmesh.new()
    for bi in range(4):
        ang = bi * (math.pi * 0.5)
        rot_m = Matrix.Rotation(ang, 4, 'Z')
        # Skewed elliptical propeller blade
        b_res = bmesh.ops.create_cube(bm_bl, size=1.0)
        vs = b_res['verts']
        bmesh.ops.scale(bm_bl, vec=Vector((0.88, 0.42, 0.055)), verts=vs)
        bmesh.ops.translate(bm_bl, vec=Vector((0.52, 0.0, 0.0)), verts=vs)
        bmesh.ops.rotate(bm_bl, cent=Vector((0.2, 0, 0)), matrix=Matrix.Rotation(math.radians(28.0), 3, 'X'), verts=vs)
        bmesh.ops.transform(bm_bl, matrix=rot_m, verts=vs)
    ec.finalize_bmesh("Prop_Blades", bm_bl, mats["bronze_patina"], col, prop_grp,
                      pos_g=(3.25, 0.58, 12.15), rot_deg_g=(62, -28, 15), smooth=True, uv_scale=1.2)

    # -----------------------------------------------------------------------
    # E) INTERIOR HOLD ARCHITECTURE (Strictly Outside Clear Corridor |x|<=2.02, y in [0.64,4.02]!)
    # -----------------------------------------------------------------------
    # 1) Curved steel I-beam hull ribs & overhead deck girders
    rib_zs = [-9.8, -7.7, -5.6, -3.62, -1.25, 1.25, 3.62, 5.6, 7.7, 9.8]
    bm_ribs = bmesh.new()

    def add_bmesh_box(bm, size_g, center_g, rot_deg_g=(0, 0, 0)):
        res = bmesh.ops.create_cube(bm, size=1.0)
        vs = res['verts']
        bmesh.ops.scale(bm, vec=Vector((size_g[0], size_g[2], size_g[1])), verts=vs)
        if rot_deg_g != (0, 0, 0):
            rm = ec.grot_to_bmat(rot_deg_g)
            bmesh.ops.rotate(bm, cent=Vector((0, 0, 0)), matrix=rm, verts=vs)
        bmesh.ops.translate(bm, vec=ec.g2b(center_g), verts=vs)

    for rz in rib_zs:
        for side in (-1.0, 1.0):
            # I-beam web against inner wall (|x| in [2.30, 2.50])
            rib_h = 3.58 if abs(rz) > 3.5 else 3.54
            rib_yc = 0.60 + rib_h * 0.5
            add_bmesh_box(bm_ribs, (0.20, rib_h, 0.08), (side * 2.40, rib_yc, rz))
            # Inner flange cap (|x| in [2.28, 2.34], width 0.24 along Z)
            add_bmesh_box(bm_ribs, (0.06, rib_h, 0.24), (side * 2.31, rib_yc, rz))
            # Lower bilge knee gusset bracket tucked at far bottom corner (|x| in [2.14, 2.46], y in [0.60, 0.96])
            add_bmesh_box(bm_ribs, (0.34, 0.34, 0.14), (side * 2.30, 0.78, rz), rot_deg_g=(0, 0, side * 38.0))
            # Upper deck-beam knee bracket (|x| in [2.16, 2.48], y in [3.86, 4.18] — ONLY under roofs, NOT hatch!)
            if abs(rz) > 3.5:
                add_bmesh_box(bm_ribs, (0.32, 0.32, 0.14), (side * 2.32, 4.02, rz), rot_deg_g=(0, 0, side * -38.0))
        # Transverse overhead I-beam deck girder under forward & aft roofs ONLY (y in [4.05, 4.21] -> clear below 4.02!)
        if abs(rz) > 3.5:
            add_bmesh_box(bm_ribs, (4.96, 0.14, 0.08), (0.0, 4.14, rz))
            add_bmesh_box(bm_ribs, (4.96, 0.04, 0.22), (0.0, 4.06, rz))

    # Longitudinal side stringers hugging inner walls (|x| in [2.38, 2.50], strictly inside z in [-10.6, +10.6])
    for side in (-1.0, 1.0):
        for sy in (1.58, 2.95):
            add_bmesh_box(bm_ribs, (0.12, 0.14, 21.2), (side * 2.44, sy, 0.0))

    ec.finalize_bmesh("Marmara_InteriorRibs", bm_ribs, mats["steel_corroded"], col, root,
                      smooth=False, uv_scale=0.55)

    # 2) Corroded Floor Deck Grate Panels & Bilge Rails (strictly y <= 0.628 -> zero snag!)
    bm_gr = bmesh.new()
    for gz in (-8.6, -5.2, -1.8, 1.8, 5.2, 8.6):
        add_bmesh_box(bm_gr, (3.65, 0.024, 2.85), (0.0, 0.612, gz))
    # Side floor runner curbs outside |x| >= 2.08
    for side in (-1.0, 1.0):
        add_bmesh_box(bm_gr, (0.16, 0.036, 21.4), (side * 2.16, 0.618, 0.0))
    ec.finalize_bmesh("Marmara_HoldDeckGrates", bm_gr, mats["deck_grate"], col, root,
                      smooth=False, uv_scale=0.65)

    # 3) Tucked Corner Hold Debris (Strictly |x| >= 2.06 even after rotation -> 4.00 m corridor 100% CLEAR!)
    # Broken cargo crates, dented rusted drums, and twisted pipes tucked neatly against walls
    debris_crates = [
        ((-2.30, 0.82, -8.4), (0.26, 0.42, 0.56), (3, 6, -5)),
        ((2.30, 0.78, -6.5), (0.26, 0.36, 0.52), (-4, -6, 6)),
        ((-2.31, 0.76, -0.4), (0.25, 0.32, 0.52), (4, 5, -6)),
        ((2.30, 0.84, 4.4), (0.26, 0.46, 0.56), (-4, 7, 5)),
        ((-2.30, 0.80, 8.2), (0.26, 0.40, 0.50), (4, -5, -5)),
    ]
    for ci, (pos, sz, rot) in enumerate(debris_crates):
        ec.add_box(f"HoldDebris_Crate_{ci}", sz, pos, mats["crate_wood"], col, root,
                   rot_deg_g=rot, bevel=0.015, uv_scale=1.2)
    # Rusted oil drums tucked into corners (|x| = 2.30, r = 0.145 -> even tilted min |x| >= 2.08!)
    for di, (dx, dy, dz, drot) in enumerate([
        (2.30, 0.85, -8.8, (5, 0, -5)),
        (2.30, 0.75, -8.30, (88, 6, 0)),
        (-2.30, 0.85, 6.4, (-4, 0, 5)),
        (2.30, 0.85, 8.7, (6, 0, -5)),
    ]):
        ec.add_cyl(f"HoldDebris_Drum_{di}", 0.145, 0.145, 0.48, (dx, dy, dz),
                   mats["hull_antifoul"] if di % 2 == 0 else mats["steel_corroded"],
                   col, root, rot_deg_g=drot, segs=14, bevel=0.012)
    # Twisted utility pipes running along upper inner hull corner (|x| >= 2.34, y = 3.55)
    for side in (-1.0, 1.0):
        ec.add_strut(f"HoldUtilityPipe_{side}_A", (side * 2.39, 3.55, -10.5), (side * 2.39, 3.55, -3.7),
                     0.055, mats["steel_corroded"], col, root, segs=10)
        ec.add_strut(f"HoldUtilityPipe_{side}_B", (side * 2.39, 3.55, 3.7), (side * 2.39, 3.40, 10.5),
                     0.055, mats["steel_corroded"], col, root, segs=10)

    # Interior Caged Emergency Lantern Housings (metal cages framing entrances, strictly |x| >= 2.32!)
    for li, (lx, ly, lz) in enumerate([
        (-2.36, 3.72, -10.45), (2.36, 3.72, -10.45),
        (-2.36, 3.72, 10.45), (2.36, 3.72, 10.45),
    ]):
        ec.add_cyl(f"HoldLanternBase_{li}", 0.11, 0.11, 0.08, (lx, ly + 0.14, lz),
                   mats["steel_corroded"], col, root, segs=10)
        add_sphere(f"HoldLanternGlow_{li}", 0.085, 0.10, 0.085, (lx, ly, lz),
                   mats["led_amber"], col, root, u_segs=12, v_segs=8, cast_shadow=False)

    # -----------------------------------------------------------------------
    # F) RIVETED CARGO HATCH COAMING & BENT COLLAPSED HATCH COVER
    #    Coamings strictly outside x in [-2.48, +2.48], z in [-3.42, +3.42]!
    # -----------------------------------------------------------------------
    # Longitudinal side coamings (|x| in [2.52, 2.86], z in [-3.76, +3.76], y in [4.72, 5.46])
    for side, s_tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        ec.add_box(f"HatchCoaming_{s_tag}", (0.32, 0.74, 7.56), (side * 2.68, 5.09, 0.0),
                   mats["steel_corroded"], col, root, bevel=0.02, uv_scale=0.5)
        # Top rolled lip & external vertical gusset stiffeners
        ec.add_box(f"HatchLip_{s_tag}", (0.42, 0.10, 7.64), (side * 2.70, 5.48, 0.0),
                   mats["steel_corroded"], col, root, bevel=0.015)
        for gz in (-3.2, -1.6, 0.0, 1.6, 3.2):
            ec.add_box(f"HatchGusset_{s_tag}_{gz:.1f}", (0.28, 0.56, 0.08),
                       (side * 2.94, 5.02, gz), mats["steel_corroded"], col, root)
    # Transverse forward & aft hatch end coamings (strictly |z| >= 3.43!)
    for z_sign, z_tag in [(-1.0, "Fwd"), (1.0, "Aft")]:
        ec.add_box(f"HatchCoaming_{z_tag}", (5.68, 0.74, 0.32), (0.0, 5.09, z_sign * 3.64),
                   mats["steel_corroded"], col, root, bevel=0.02, uv_scale=0.5)
        ec.add_box(f"HatchLip_{z_tag}", (5.76, 0.10, 0.40), (0.0, 5.48, z_sign * 3.64),
                   mats["steel_corroded"], col, root, bevel=0.015)

    # Bent Half-Collapsed Steel Hatch Cover leaning over Starboard Outer Deck (x >= +2.75 -> 100% clear of hatch!)
    hc_grp = ec.add_empty("Marmara_CollapsedHatchCover", (3.92, 5.05, -0.35), col, root, rot_deg_g=(4, -6, -42), size=0.3)
    ec.add_box("HatchCover_Plate", (1.95, 0.14, 4.40), (3.92, 5.05, -0.35),
               mats["hull_outer"], col, hc_grp, rot_deg_g=(4, -6, -42), bevel=0.02, uv_scale=0.45)
    for r_i, rz_off in enumerate((-1.7, -0.55, 0.55, 1.7)):
        ec.add_box(f"HatchCover_Rib_{r_i}", (1.88, 0.18, 0.12), (3.96, 5.16, -0.35 + rz_off),
                   mats["steel_corroded"], col, hc_grp, rot_deg_g=(4, -6, -42))

    # -----------------------------------------------------------------------
    # G) FORWARD DECK MACHINERY & COLLAPSED CARGO DERRICK BOOM (y >= 4.75, z <= -3.7!)
    # -----------------------------------------------------------------------
    # Anchor windlass winch on foredeck (z = -9.1)
    ec.add_box("Foredeck_WindlassBase", (2.25, 0.42, 1.15), (0.0, 5.02, -9.15),
               mats["steel_corroded"], col, root, bevel=0.03)
    ec.add_cyl("Foredeck_WindlassDrum", 0.36, 0.36, 2.65, (0.0, 5.42, -9.15),
               mats["steel_corroded"], col, root, rot_deg_g=(0, 0, 90), segs=16, bevel=0.02)
    for sx in (-1.35, 1.35):
        ec.add_cyl(f"Foredeck_Gypsy_{sx}", 0.44, 0.44, 0.24, (sx, 5.42, -9.15),
                   mats["hull_antifoul"], col, root, rot_deg_g=(0, 0, 90), segs=14)
    # Mooring bollards & cowl ventilators on foredeck
    for bi, (bx, bz) in enumerate([(-2.55, -9.6), (2.55, -9.6), (-2.55, -6.2), (-2.55, 9.8), (2.55, 9.8)]):
        ec.add_box(f"DeckBollardBase_{bi}", (0.42, 0.12, 0.76), (bx, 4.86, bz), mats["steel_corroded"], col, root)
        ec.add_cyl(f"DeckBollardA_{bi}", 0.11, 0.10, 0.44, (bx, 5.12, bz - 0.19), mats["steel_corroded"], col, root, segs=10)
        ec.add_cyl(f"DeckBollardB_{bi}", 0.11, 0.10, 0.44, (bx, 5.12, bz + 0.19), mats["steel_corroded"], col, root, segs=10)
    # 2 Weathered Rusted Ship Cowl Ventilators on foredeck
    for vi, (vx, vz, vyaw) in enumerate([(-2.15, -5.0, 35.0), (2.05, -7.8, -110.0)]):
        ec.add_cyl(f"CowlVentStem_{vi}", 0.17, 0.15, 1.15, (vx, 5.38, vz), mats["superstructure_paint"], col, root, segs=12)
        ec.add_cyl(f"CowlVentHood_{vi}", 0.26, 0.15, 0.42, (vx, 6.00, vz), mats["hull_outer"], col, root,
                   rot_deg_g=(78, vyaw, 0), segs=14)
        ec.add_cyl(f"CowlVentThroat_{vi}", 0.21, 0.21, 0.04, (vx, 6.00, vz), mats["rubber_fender"], col, root,
                   rot_deg_g=(78, vyaw, 0), segs=12)

    # Collapsed Cargo Derrick Kingpost & Trussed Crane Boom (strictly z <= -3.7, starboard outer deck!)
    kp_base = (2.42, 4.78, -4.15)
    kp_top = (2.30, 8.65, -4.45)  # slightly leaning forward/inward
    ec.add_strut("Derrick_Kingpost", kp_base, kp_top, 0.22, mats["steel_corroded"], col, root, segs=14, r1=0.16)
    ec.add_cyl("Derrick_PedestalCollar", 0.38, 0.30, 0.55, (2.42, 5.05, -4.15), mats["hull_outer"], col, root, segs=14)
    # Collapsed lattice crane boom slumping diagonally forward onto starboard bow gunwale (strictly x >= +2.35, z <= -4.1!)
    boom_p0 = (2.45, 5.65, -4.25)
    boom_p1 = (3.42, 5.25, -10.65)
    # 3-chord triangular truss boom
    ch_offs = [(0.0, 0.22, 0.0), (-0.18, -0.14, 0.0), (0.18, -0.14, 0.0)]
    for ci, (ox, oy, oz) in enumerate(ch_offs):
        p0 = (boom_p0[0] + ox, boom_p0[1] + oy, boom_p0[2] + oz)
        p1 = (boom_p1[0] + ox * 0.55, boom_p1[1] + oy * 0.55, boom_p1[2] + oz)
        ec.add_strut(f"Derrick_BoomChord_{ci}", p0, p1, 0.042, mats["steel_corroded"], col, root, segs=8)
    # Cross truss bracing along boom
    n_bays = 9
    for bi in range(n_bays):
        t0, t1 = bi / n_bays, (bi + 1) / n_bays
        def _bp(t, ci):
            ox, oy, oz = ch_offs[ci]
            sc = 1.0 - 0.45 * t
            return (boom_p0[0] + (boom_p1[0] - boom_p0[0]) * t + ox * sc,
                    boom_p0[1] + (boom_p1[1] - boom_p0[1]) * t + oy * sc,
                    boom_p0[2] + (boom_p1[2] - boom_p0[2]) * t)
        for ci in range(3):
            cj = (ci + 1) % 3
            ec.add_strut(f"Derrick_Lace_{bi}_{ci}", _bp(t0, ci), _bp(t1, cj), 0.022, mats["steel_corroded"], col, root, segs=6)
    # Slack guy cables from kingpost top to slumped boom tip & winch
    ec.add_strut("Derrick_ToppingWire", kp_top, boom_p1, 0.022, mats["steel_corroded"], col, root, segs=6)
    ec.add_strut("Derrick_StayWire", kp_top, (2.95, 4.95, -7.2), 0.018, mats["steel_corroded"], col, root, segs=6)

    # -----------------------------------------------------------------------
    # H) RUINED AFT SUPERSTRUCTURE, WHEELHOUSE, FUNNEL & MAST (z in [+4.6, +10.6], y >= +4.75!)
    # -----------------------------------------------------------------------
    # 1) Lower Deckhouse / Crew Quarters (y = 4.75 .. 6.72, z = +5.0 .. +9.9, x = -2.45 .. +2.45)
    ec.add_box("Super_LowerDeckhouse", (4.86, 1.98, 4.90), (0.0, 5.74, 7.45),
               mats["superstructure_paint"], col, root, bevel=0.04, uv_scale=0.38)
    # Weathered steel overhang deck lip (y = 6.72 .. 6.90)
    ec.add_box("Super_BridgeDeckSlab", (5.40, 0.18, 5.35), (0.0, 6.80, 7.35),
               mats["hull_outer"], col, root, bevel=0.025, uv_scale=0.40)
    # Recessed dark steel bulkhead doorway on forward lower deckhouse face (z = +5.0)
    ec.add_box("Super_DoorFrame", (0.98, 1.62, 0.16), (-1.20, 5.62, 4.98), mats["steel_corroded"], col, root, bevel=0.02)
    ec.add_box("Super_DoorRecess", (0.76, 1.44, 0.08), (-1.20, 5.60, 4.93), mats["hull_outer"], col, root)
    # Bolted brass-and-steel portholes along both sides of lower deckhouse
    for side in (-1.0, 1.0):
        for pz in (5.85, 7.15, 8.45):
            add_torus(f"PortholeRim_{side}_{pz:.1f}", 0.20, 0.045, (side * 2.45, 5.95, pz),
                      mats["bronze_patina"], col, root, rot_deg_g=(0, 0, 90), n_maj=14, n_min=8)
            ec.add_cyl(f"PortholeDark_{side}_{pz:.1f}", 0.17, 0.17, 0.04, (side * 2.42, 5.95, pz),
                       mats["rubber_fender"], col, root, rot_deg_g=(0, 0, 90), segs=12)
    # Exterior corroded companionway steel ladder up port side (x = -2.62, z = 5.4 -> 6.8)
    for l_off in (-0.22, 0.22):
        ec.add_strut(f"BridgeLadderRail_{l_off:.2f}", (-2.70, 4.82, 5.25 + l_off), (-2.68, 6.85, 6.25 + l_off),
                     0.032, mats["steel_corroded"], col, root, segs=6)
    for st in range(7):
        t = (st + 0.5) / 7.0
        ec.add_box(f"BridgeLadderStep_{st}", (0.16, 0.04, 0.44),
                   (-2.69, 4.82 + 2.03 * t, 5.25 + 1.0 * t), mats["steel_corroded"], col, root)

    # 2) Upper Ruined Wheelhouse with TRUE HOLLOW SHATTERED WINDOW FRAMES! (y = 6.88 .. 8.38, z = +5.15 .. +8.15)
    # Lower solid wainscot wall (y = 6.88 .. 7.46)
    ec.add_box("Bridge_WainscotFwd", (4.30, 0.58, 0.22), (0.0, 7.17, 5.25), mats["superstructure_paint"], col, root, bevel=0.02)
    ec.add_box("Bridge_WainscotAft", (4.30, 1.48, 0.22), (0.0, 7.62, 8.05), mats["superstructure_paint"], col, root, bevel=0.02)
    for side in (-1.0, 1.0):
        ec.add_box(f"Bridge_WainscotSide_{side}", (0.22, 0.58, 2.86), (side * 2.05, 7.17, 6.65),
                   mats["superstructure_paint"], col, root, bevel=0.02)
    # Hollow window mullion pillars along forward bridge face (5 open shattered windows!)
    for mx in (-2.05, -1.23, -0.41, 0.41, 1.23, 2.05):
        ec.add_box(f"Bridge_FwdMullion_{mx:.2f}", (0.14, 0.78, 0.20), (mx, 7.82, 5.25),
                   mats["steel_corroded"], col, root, bevel=0.015)
    # Side bridge window mullions (2 open windows per side)
    for side in (-1.0, 1.0):
        for mz in (6.15, 7.10):
            ec.add_box(f"Bridge_SideMullion_{side}_{mz:.1f}", (0.20, 0.78, 0.14), (side * 2.05, 7.82, mz),
                       mats["steel_corroded"], col, root, bevel=0.015)
    # Ruined Wheelhouse Roof Slab + Angled Sun Visor Brow (y = 8.20 .. 8.42)
    ec.add_box("Bridge_RoofSlab", (4.54, 0.22, 3.16), (0.0, 8.30, 6.65),
               mats["hull_outer"], col, root, bevel=0.03)
    ec.add_box("Bridge_SunVisor", (4.58, 0.12, 0.58), (0.0, 8.26, 4.94),
               mats["steel_corroded"], col, root, rot_deg_g=(18, 0, 0), bevel=0.015)
    # Interior ruined ship helm wheel visible inside the hollow wheelhouse!
    ec.add_cyl("Bridge_HelmPedestal", 0.12, 0.10, 0.76, (0.0, 7.26, 5.75), mats["steel_corroded"], col, root, segs=10)
    ec.add_spoked_valve("Bridge_HelmWheel", (0.0, 7.66, 5.62), 0.34, mats["chest_oak"], col, root,
                        rot_deg_g=(90, 0, 0), spokes=6)

    # Bent Bridge Wing Walkways & Twisted Pipe Railings (extending to |x| = 3.15)
    for side, s_tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        ec.add_box(f"BridgeWing_Deck_{s_tag}", (1.12, 0.14, 1.55), (side * 2.68, 6.82, 5.95),
                   mats["hull_outer"], col, root, rot_deg_g=(0, 0, side * -6.0), bevel=0.02)
        # Bent pipe railing posts & top rails (deliberately crumpled/leaning for sunken realism!)
        rail_pts = [
            (side * 2.25, 7.72, 5.22), (side * 3.18, 7.64, 5.22),
            (side * 3.18, 7.56, 6.68), (side * 2.25, 7.70, 6.68),
        ]
        for ri in range(len(rail_pts)):
            px, py, pz = rail_pts[ri]
            ec.add_strut(f"WingPost_{s_tag}_{ri}", (px, 6.84, pz), (px + side * 0.06, py, pz),
                         0.026, mats["steel_corroded"], col, root, segs=6)
            if ri < len(rail_pts) - 1:
                nx, ny, nz = rail_pts[ri + 1]
                ec.add_strut(f"WingRailTop_{s_tag}_{ri}", (px + side * 0.06, py, pz), (nx + side * 0.06, ny, nz),
                             0.026, mats["steel_corroded"], col, root, segs=6)
                ec.add_strut(f"WingRailMid_{s_tag}_{ri}", (px + side * 0.03, py - 0.40, pz), (nx + side * 0.03, ny - 0.40, nz),
                             0.020, mats["steel_corroded"], col, root, segs=6)

    # 3) Tilted Holed Freighter Smokestack / Funnel (z = +8.65, y = 6.75..10.35, rot_z = +14 deg!)
    fun_grp = ec.add_empty("Marmara_TiltedFunnel", (0.0, 6.82, 8.75), col, root, rot_deg_g=(0, 0, 14.0), size=0.35)
    bm_fun = bmesh.new()
    segs_f = 24
    rings_f = []
    # Oval freighter funnel profile with a dramatic rusted-out corrosion hole on upper port flank!
    f_levels = [
        (0.00, 0.72, 1.02), (0.65, 0.70, 0.98), (1.35, 0.67, 0.94),
        (2.05, 0.64, 0.90), (2.70, 0.61, 0.86), (3.30, 0.58, 0.82),
    ]
    for h_l, rx, rz in f_levels:
        r_out, r_in = [], []
        for i in range(segs_f):
            a = (i / segs_f) * 2.0 * math.pi
            ca, sa = math.cos(a), math.sin(a)
            # Slight buckled indentation near corrosion blowout
            r_out.append(bm_fun.verts.new(ec.g2b((ca * rx, h_l, sa * rz))))
            r_in.append(bm_fun.verts.new(ec.g2b((ca * (rx - 0.09), h_l, sa * (rz - 0.09)))))
        rings_f.append((r_out, r_in))

    for kl in range(len(rings_f) - 1):
        ro0, ri0 = rings_f[kl]
        ro1, ri1 = rings_f[kl + 1]
        for i in range(segs_f):
            j = (i + 1) % segs_f
            # Carve a dramatic corroded blowout hole on upper port-forward flank (kl in (2,3), i in (9..13))
            if kl in (2, 3) and i in (10, 11, 12):
                continue
            fo = bm_fun.faces.new((ro0[i], ro0[j], ro1[j], ro1[i]))
            fi = bm_fun.faces.new((ri0[j], ri0[i], ri1[i], ri1[j]))
            # Classic maritime freighter funnel livery: cream lower, bold red band mid, dark soot black top!
            if kl <= 1:
                fo.material_index = 0  # superstructure_paint
            elif kl <= 3:
                fo.material_index = 1  # funnel_red
            else:
                fo.material_index = 2  # steel_corroded (soot top)
            fi.material_index = 2
    # Cap top funnel rim
    ro_t, ri_t = rings_f[-1]
    for i in range(segs_f):
        j = (i + 1) % segs_f
        ft = bm_fun.faces.new((ro_t[i], ro_t[j], ri_t[j], ri_t[i]))
        ft.material_index = 2

    fun_obj = ec.finalize_bmesh("Funnel_Casing", bm_fun, mats["superstructure_paint"], col, fun_grp,
                                pos_g=(0.0, 6.82, 8.75), rot_deg_g=(0, 0, 14.0),
                                smooth=True, smooth_angle_deg=42.0, uv_scale=0.5)
    ec.set_mat(fun_obj, mats["funnel_red"], 1)
    ec.set_mat(fun_obj, mats["steel_corroded"], 2)
    # Internal diesel exhaust uptake pipes protruding from funnel top + external steam whistle pipe!
    ec.add_cyl("Funnel_ExhaustPipeA", 0.18, 0.18, 3.65, (-0.38, 8.65, 8.55), mats["steel_corroded"], col, root,
               rot_deg_g=(0, 0, 14.0), segs=12)
    ec.add_cyl("Funnel_ExhaustPipeB", 0.14, 0.14, 3.55, (-0.42, 8.60, 8.95), mats["steel_corroded"], col, root,
               rot_deg_g=(0, 0, 14.0), segs=12)
    ec.add_cyl("Funnel_SteamWhistle", 0.045, 0.045, 2.35, (-0.36, 8.15, 7.62), mats["bronze_patina"], col, root,
               rot_deg_g=(0, 0, 14.0), segs=8)

    # 4) Leaning Corroded Ship Mast, Yardarm & Broken Radar Scanner atop Wheelhouse (y = 8.38..11.65)
    ec.add_strut("Super_MainMast", (0.0, 8.35, 6.45), (-0.42, 11.65, 6.72), 0.11, mats["steel_corroded"], col, root, segs=10, r1=0.055)
    ec.add_strut("Super_MastStayL", (-1.85, 8.35, 6.85), (-0.30, 10.75, 6.64), 0.028, mats["steel_corroded"], col, root, segs=6)
    ec.add_strut("Super_MastStayR", (1.85, 8.35, 6.85), (-0.30, 10.75, 6.64), 0.028, mats["steel_corroded"], col, root, segs=6)
    # Bent signal yardarm
    ec.add_strut("Super_Yardarm", (-1.95, 10.25, 6.62), (1.35, 10.68, 6.68), 0.042, mats["steel_corroded"], col, root, segs=8)
    # Radar scanner pedestal & skewed bar
    ec.add_box("Super_RadarBar", (1.32, 0.14, 0.12), (-0.38, 11.42, 6.70), mats["superstructure_paint"], col, root,
               rot_deg_g=(8, 32, -12), bevel=0.015)

    # -----------------------------------------------------------------------
    # I) ORGANIC CONTINUOUS BILGE SEDIMENT & BARNACLE ENCRUSTATION DRIFTS
    #    Pressed tightly into the outer hull-to-seabed crease (|x| >= 2.85, zero hull bleed-through!)
    # -----------------------------------------------------------------------
    bilge_mounds = [
        # Continuous overlapping irregular port bilge sediment & coral reef drifts
        (-3.45, 0.28, -10.4, 0.84, (0.62, 0.56, 1.95)),
        (-3.55, 0.34, -8.0,  0.96, (0.65, 0.60, 2.35)),
        (-3.62, 0.26, -5.2,  0.88, (0.62, 0.50, 2.25)),
        (-3.58, 0.36, -2.4,  1.02, (0.68, 0.62, 2.45)),
        (-3.65, 0.28,  0.6,  0.92, (0.64, 0.52, 2.30)),
        (-3.56, 0.38,  3.6,  0.98, (0.66, 0.64, 2.40)),
        (-3.52, 0.30,  6.8,  0.90, (0.64, 0.54, 2.20)),
        (-3.42, 0.26,  9.8,  0.84, (0.62, 0.50, 2.00)),
        # Secondary smaller outer coral/barnacle shelf clusters breaking up silhouette
        (-4.08, 0.16, -6.5,  0.56, (0.85, 0.42, 1.45)),
        (-4.15, 0.18, -0.8,  0.64, (0.88, 0.46, 1.65)),
        (-4.04, 0.16,  5.2,  0.58, (0.82, 0.44, 1.50)),
        # Continuous overlapping starboard bilge sediment drifts
        (3.48,  0.28, -9.8,  0.88, (0.64, 0.54, 2.05)),
        (3.58,  0.34, -6.8,  0.96, (0.66, 0.60, 2.35)),
        (3.64,  0.28, -3.6,  0.92, (0.64, 0.52, 2.30)),
        (3.60,  0.36, -0.4,  1.00, (0.68, 0.60, 2.45)),
        (3.62,  0.30,  2.8,  0.94, (0.64, 0.54, 2.30)),
        (3.54,  0.36,  6.2,  0.92, (0.66, 0.58, 2.25)),
        (3.42,  0.26,  9.4,  0.84, (0.62, 0.50, 1.95)),
        (4.12,  0.16, -2.0,  0.62, (0.85, 0.44, 1.60)),
        (4.06,  0.16,  4.4,  0.58, (0.84, 0.42, 1.45)),
        # Low-profile encrusted barnacle crust patches hugging lower outer hull strakes
        (-3.55, 1.45, -4.4,  0.36, (0.28, 0.72, 1.85)),
        (3.56,  1.65,  1.4,  0.38, (0.28, 0.78, 1.95)),
        (-3.52, 1.25,  6.2,  0.38, (0.28, 0.68, 1.75)),
    ]
    for mi, (mx, my, mz, mr, sq) in enumerate(bilge_mounds):
        bobj = ec.add_boulder(f"Marmara_BarnacleMound_{mi}", (mx, my, mz), mr,
                              mats["barnacle_mound"], col, root, seed=500 + mi * 7,
                              squash=sq, subdiv=2, rough=0.36)
        bobj.rotation_mode = 'QUATERNION'
        bobj.rotation_quaternion = ec.grot_to_bmat((0.0, rng.uniform(-8.0, 8.0), 0.0)).to_quaternion()

    return col, root


def verify_marmara_corridor_invariant(col):
    """
    Mathematically verifies EVERY vertex & triangle of EVERY mesh in SS Marmara
    against the critical drivable corridor & open hatch/bow/stern invariants!
    """
    deps = bpy.context.evaluated_depsgraph_get()
    violations = []

    def check_mesh(obj):
        eo = obj.evaluated_get(deps)
        mesh = eo.to_mesh()
        mesh.calc_loop_triangles()
        mw = obj.matrix_world
        # Convert all vertices to Godot world coordinates (x, y_up, z_aft)
        verts_g = []
        for v in mesh.vertices:
            wb = mw @ v.co
            verts_g.append((wb.x, wb.z, -wb.y))  # b2g exact!

        for tri in mesh.loop_triangles:
            p0, p1, p2 = (verts_g[vi] for vi in tri.vertices)
            # Check triangle centroid AND vertices against forbidden zones
            cx = (p0[0] + p1[0] + p2[0]) / 3.0
            cy = (p0[1] + p1[1] + p2[1]) / 3.0
            cz = (p0[2] + p1[2] + p2[2]) / 3.0
            # 1) Central drivable bow-to-stern corridor: x in [-2.00, +2.00], y in [0.64, 4.02], z in [-11.6, +11.6]
            for px, py, pz in (p0, p1, p2, (cx, cy, cz)):
                if -2.00 <= px <= 2.00 and 0.64 <= py <= 4.02 and -11.6 <= pz <= 11.6:
                    violations.append(f"CORRIDOR {obj.name} pt=({px:.2f},{py:.2f},{pz:.2f})")
                    break
            # 2) Open upper cargo hatch opening (full 4.9m x 6.8m roof aperture y >= 4.20) AND vertical ROV drop shaft (|x| <= 2.00)
            for px, py, pz in (p0, p1, p2, (cx, cy, cz)):
                if -2.45 <= px <= 2.45 and 4.20 <= py <= 16.0 and -3.40 <= pz <= 3.40:
                    violations.append(f"HATCH_APERTURE {obj.name} pt=({px:.2f},{py:.2f},{pz:.2f})")
                    break
                if -2.00 <= px <= 2.00 and 0.64 <= py <= 16.0 and -3.40 <= pz <= 3.40:
                    violations.append(f"HATCH_DROPSHAFT {obj.name} pt=({px:.2f},{py:.2f},{pz:.2f})")
                    break
            # 3) Open bow portal (z <= -10.8) & stern portal (z >= +10.8): x in [-2.45, +2.45], y in [0.64, 4.15]
            for px, py, pz in (p0, p1, p2, (cx, cy, cz)):
                if -2.45 <= px <= 2.45 and 0.64 <= py <= 4.15 and (pz <= -10.8 or pz >= 10.8):
                    violations.append(f"PORTAL {obj.name} pt=({px:.2f},{py:.2f},{pz:.2f})")
                    break
        eo.to_mesh_clear()

    def walk(c):
        for o in c.objects:
            if o.type == 'MESH':
                check_mesh(o)
        for ch in c.children:
            walk(ch)

    walk(col)
    if violations:
        sample = "\n  ".join(violations[:12])
        raise RuntimeError(f"SS Marmara corridor invariant FAILED ({len(violations)} hits):\n  {sample}")
    print("[VERIFY OK] SS Marmara: 0 violations across corridor x∈[-2.0,+2.0] y∈[0.65,4.00] z∈[-11.5,+11.5], open hatch z∈[-3.4,+3.4], bow & stern portals!")


# ---------------------------------------------------------------------------
# 3) ASSET 2: oo_wreck_buoy.glb (origin y = 0.0 waterline)
# ---------------------------------------------------------------------------
def build_wreck_buoy(mats):
    col = ec.make_col("Col_WreckBuoy")
    root = ec.add_empty("WreckBuoy_Root", (0.0, 0.0, 0.0), col, size=0.4)

    # 1) Submerged counterweight conical ballast skirt & mooring eye (y = -0.82 .. 0.0)
    add_lathe("WreckBuoy_BallastSkirt", [
        (0.18, -0.82), (0.34, -0.68), (0.64, -0.32), (0.82, -0.04)
    ], (0, 0, 0), mats["buoy_navy"], col, root, segs=28)
    add_torus("WreckBuoy_MooringEye", 0.11, 0.032, (0.0, -0.86, 0.0),
              mats["steel_galv"], col, root, rot_deg_g=(90, 0, 0), n_maj=14, n_min=8)

    # 2) Sculpted Ø1.7 m (r=0.85 m) Orange-and-White Cylindrical/Conical Steel Float Body
    # Lower orange hull body (y = -0.05 .. +0.44)
    add_lathe("WreckBuoy_FloatOrange", [
        (0.82, -0.05), (0.85, 0.05), (0.85, 0.34), (0.82, 0.44)
    ], (0, 0, 0), mats["buoy_orange"], col, root, segs=32)
    # Upper white conical deck shoulder (y = 0.44 .. +0.64)
    add_lathe("WreckBuoy_FloatWhiteShoulder", [
        (0.82, 0.44), (0.74, 0.56), (0.64, 0.64)
    ], (0, 0, 0), mats["buoy_white"], col, root, segs=32)
    # Center orange deck plate & bolted inspection manhole hatch
    ec.add_cyl("WreckBuoy_DeckPlate", 0.64, 0.64, 0.04, (0.0, 0.64, 0.0), mats["buoy_orange"], col, root, segs=24)
    ec.add_cyl("WreckBuoy_InspHatch", 0.22, 0.22, 0.05, (0.28, 0.675, 0.16), mats["steel_galv"], col, root, segs=14, bevel=0.008)

    # 3) Heavy Black Ribbed Rubber Fender Band around waterline waist (r ~0.88 m)
    add_torus("WreckBuoy_RubberFenderMain", 0.84, 0.075, (0.0, 0.16, 0.0),
              mats["rubber_fender"], col, root, n_maj=32, n_min=14, uv_scale=2.5)
    add_torus("WreckBuoy_RubberFenderUpper", 0.84, 0.042, (0.0, 0.28, 0.0),
              mats["rubber_fender"], col, root, n_maj=32, n_min=10, uv_scale=2.5)

    # 4) 4 Riveted Steel Lifting Lugs & Mooring Padeyes around upper shoulder
    for i in range(4):
        ang = i * (math.pi * 0.5) + math.pi * 0.25
        cx, cz = math.cos(ang) * 0.72, math.sin(ang) * 0.72
        ec.add_box(f"WreckBuoy_LugBase_{i}", (0.14, 0.06, 0.16), (cx, 0.58, cz),
                   mats["steel_galv"], col, root, rot_deg_g=(0, -math.degrees(ang), 0), bevel=0.008)
        add_torus(f"WreckBuoy_LugRing_{i}", 0.075, 0.022, (math.cos(ang) * 0.75, 0.67, math.sin(ang) * 0.75),
                  mats["steel_galv"], col, root, rot_deg_g=(90, -math.degrees(ang), 0), n_maj=14, n_min=8)

    # 5) Galvanized Tripod Lattice Tower Mast (2.8 m tall -> top lantern platform at y = 2.95 m!)
    y_bot, y_top = 0.64, 2.92
    r_bot, r_top = 0.52, 0.22
    leg_angles = [math.radians(90.0 + k * 120.0) for k in range(3)]
    # 3 primary tubular legs + foot flange pads
    for k, ang in enumerate(leg_angles):
        p0 = (math.cos(ang) * r_bot, y_bot, math.sin(ang) * r_bot)
        p1 = (math.cos(ang) * r_top, y_top, math.sin(ang) * r_top)
        ec.add_strut(f"WreckBuoy_TowerLeg_{k}", p0, p1, 0.036, mats["steel_galv"], col, root, segs=10, r1=0.028)
        ec.add_cyl(f"WreckBuoy_LegFoot_{k}", 0.085, 0.075, 0.04, p0, mats["steel_corroded"], col, root, segs=10)

    # Horizontal rings & diagonal X-bracing across 4 vertical bays
    bay_ts = [0.0, 0.26, 0.54, 0.80, 1.0]
    def _leg_pt(k, t):
        ang = leg_angles[k]
        r = r_bot + (r_top - r_bot) * t
        return (math.cos(ang) * r, y_bot + (y_top - y_bot) * t, math.sin(ang) * r)

    for bi in range(1, len(bay_ts)):
        t_cur = bay_ts[bi]
        t_prv = bay_ts[bi - 1]
        for k in range(3):
            kn = (k + 1) % 3
            ec.add_strut(f"WreckBuoy_HBrace_{bi}_{k}", _leg_pt(k, t_cur), _leg_pt(kn, t_cur),
                         0.018, mats["steel_galv"], col, root, segs=8)
            if bi <= 3:
                ec.add_strut(f"WreckBuoy_XBraceA_{bi}_{k}", _leg_pt(k, t_prv), _leg_pt(kn, t_cur),
                             0.014, mats["steel_galv"], col, root, segs=6)
                ec.add_strut(f"WreckBuoy_XBraceB_{bi}_{k}", _leg_pt(kn, t_prv), _leg_pt(k, t_cur),
                             0.014, mats["steel_galv"], col, root, segs=6)

    # High-vis orange-bordered maritime daymark boards on mid-tower bay
    for k in range(3):
        kn = (k + 1) % 3
        a0 = _leg_pt(k, 0.30)
        a1 = _leg_pt(kn, 0.30)
        mx, my, mz = (a0[0] + a1[0]) * 0.5, (a0[1] + a1[1]) * 0.5 + 0.24, (a0[2] + a1[2]) * 0.5
        yaw = math.degrees(math.atan2(mx, mz))
        ec.add_box(f"WreckBuoy_DaymarkOuter_{k}", (0.50, 0.44, 0.022), (mx * 1.04, my, mz * 1.04),
                   mats["buoy_orange"], col, root, rot_deg_g=(0, yaw, 0), bevel=0.005)
        ec.add_box(f"WreckBuoy_DaymarkInner_{k}", (0.36, 0.26, 0.028), (mx * 1.05, my, mz * 1.05),
                   mats["buoy_white"], col, root, rot_deg_g=(0, yaw, 0), bevel=0.004)

    # 6) Crossed Diamond Metallic Radar Reflector inside upper mast (y = 2.38)
    add_octa_radar_reflector("WreckBuoy_RadarReflector", (0.0, 2.38, 0.0), 0.36, mats["steel_stainless"], col, root)

    # 7) Tilted Solar Panel Mini-Pad on bracket (y = 1.92, z = -0.36)
    ec.add_strut("WreckBuoy_SolarArm", (0.0, 1.88, -0.18), (0.0, 1.92, -0.44), 0.020, mats["steel_galv"], col, root, segs=8)
    ec.add_box("WreckBuoy_SolarFrame", (0.42, 0.036, 0.32), (0.0, 1.94, -0.46),
               mats["steel_galv"], col, root, rot_deg_g=(-34, 0, 0), bevel=0.006)
    # Top photovoltaic face quad with clean 0..1 UVs
    bm_sp = bmesh.new()
    uv = bm_sp.loops.layers.uv.verify()
    hw, hd = 0.185, 0.135
    vs = [bm_sp.verts.new((-hw, -hd, 0.020)), bm_sp.verts.new((hw, -hd, 0.020)),
          bm_sp.verts.new((hw, hd, 0.020)), bm_sp.verts.new((-hw, hd, 0.020))]
    f = bm_sp.faces.new(vs)
    for lp, uvc in zip(f.loops, [(0, 0), (1, 0), (1, 1), (0, 1)]):
        lp[uv].uv = uvc
    ec.finalize_bmesh("WreckBuoy_SolarCells", bm_sp, mats["solar_panel"], col, root,
                      pos_g=(0.0, 1.94, -0.46), rot_deg_g=(-34, 0, 0), auto_uv=False, ensure_upward=True)

    # 8) Top Lantern Platform & Glowing Amber/White Marine Beacon Cage (y = 2.92 .. 3.44)
    ec.add_cyl("WreckBuoy_LanternPlatform", 0.28, 0.28, 0.055, (0.0, 2.94, 0.0), mats["steel_galv"], col, root, segs=20, bevel=0.008)
    ec.add_cyl("WreckBuoy_LanternBase", 0.16, 0.15, 0.10, (0.0, 3.01, 0.0), mats["rubber_fender"], col, root, segs=18)
    # Glowing ribbed Fresnel amber-white beacon dome
    add_lathe("WreckBuoy_BeaconDome", [
        (0.135, 3.05), (0.145, 3.12), (0.135, 3.19), (0.142, 3.25),
        (0.115, 3.32), (0.065, 3.37), (0.01, 3.385)
    ], (0, 0, 0), mats["led_amber"], col, root, segs=20, close_bot=True, close_top=True)
    # Protective 4-bar beacon bird-guard cage + lightning finial
    add_torus("WreckBuoy_CageRingBot", 0.19, 0.014, (0.0, 3.04, 0.0), mats["steel_galv"], col, root, n_maj=20, n_min=8)
    add_torus("WreckBuoy_CageRingTop", 0.18, 0.014, (0.0, 3.40, 0.0), mats["steel_galv"], col, root, n_maj=20, n_min=8)
    for gi in range(4):
        a = gi * math.pi * 0.5
        ec.add_strut(f"WreckBuoy_CageBar_{gi}", (math.cos(a) * 0.19, 2.96, math.sin(a) * 0.19),
                     (math.cos(a) * 0.18, 3.42, math.sin(a) * 0.18), 0.012, mats["steel_galv"], col, root, segs=6)
        ec.add_strut(f"WreckBuoy_CageArch_{gi}", (math.cos(a) * 0.18, 3.40, math.sin(a) * 0.18),
                     (0.0, 3.50, 0.0), 0.011, mats["steel_galv"], col, root, segs=6)
    ec.add_cyl("WreckBuoy_BirdSpike", 0.012, 0.004, 0.18, (0.0, 3.57, 0.0), mats["steel_stainless"], col, root, segs=8)

    return col, root


# ---------------------------------------------------------------------------
# 4) ASSETS 3 & 4: oo_race_buoy_port.glb & oo_race_buoy_stbd.glb (origin y = 0.0)
#    Exact dome node name on export: "BuoyStrobeDome"
# ---------------------------------------------------------------------------
def build_race_buoy(mats, is_port=True):
    tag = "Port" if is_port else "Stbd"
    col = ec.make_col(f"Col_RaceBuoy_{tag}")
    root = ec.add_empty(f"RaceBuoy_{tag}_Root", (0.0, 0.0, 0.0), col, size=0.35)

    body_mat = mats["buoy_red"] if is_port else mats["buoy_green"]
    led_mat = mats["led_red"] if is_port else mats["led_green"]

    # 1) Submerged ballast counterweight skirt (y = -0.45 .. 0.0) + mooring eye
    add_lathe(f"RaceBuoy_{tag}_Ballast", [
        (0.14, -0.45), (0.24, -0.36), (0.42, -0.14), (0.48, 0.0)
    ], (0, 0, 0), mats["rubber_fender"], col, root, segs=24)
    add_torus(f"RaceBuoy_{tag}_MoorEye", 0.075, 0.022, (0.0, -0.49, 0.0),
              mats["steel_stainless"], col, root, rot_deg_g=(90, 0, 0), n_maj=12, n_min=7)

    # 2) Chunky Black Foam Bumper Collar Ring around waterline (~1.08 m dia, r_outer ~0.55 m)
    add_torus(f"RaceBuoy_{tag}_FoamCollar", 0.48, 0.078, (0.0, 0.09, 0.0),
              mats["rubber_fender"], col, root, n_maj=30, n_min=14, uv_scale=2.6)

    # 3) Distinct IALA Maritime Buoy Body (~1.05 m float dia, horizontal stripes!)
    if is_port:
        # PORT = Classic IALA Red-and-White Cylindrical "Can / Spar" silhouette!
        add_lathe("RaceBuoy_Port_BandBot", [
            (0.49, 0.00), (0.525, 0.14), (0.515, 0.42)
        ], (0, 0, 0), body_mat, col, root, segs=28)
        add_lathe("RaceBuoy_Port_BandMidWhite", [
            (0.515, 0.42), (0.495, 0.68)
        ], (0, 0, 0), mats["buoy_white"], col, root, segs=28)
        add_lathe("RaceBuoy_Port_BandTopCan", [
            (0.495, 0.68), (0.475, 0.96), (0.445, 1.04), (0.34, 1.08)
        ], (0, 0, 0), body_mat, col, root, segs=28)
        # Crisp Port cylindrical flat-top can daymark crown
        ec.add_cyl("RaceBuoy_Port_CanCrown", 0.34, 0.34, 0.05, (0.0, 1.09, 0.0), mats["buoy_white"], col, root, segs=24, bevel=0.01)
        tripod_y0 = 1.09
        tripod_r0 = 0.29
    else:
        # STARBOARD = Classic IALA Green-and-White Tapered Conical "Nun" silhouette!
        add_lathe("RaceBuoy_Stbd_BandBot", [
            (0.49, 0.00), (0.525, 0.14), (0.48, 0.42)
        ], (0, 0, 0), body_mat, col, root, segs=28)
        add_lathe("RaceBuoy_Stbd_BandMidWhite", [
            (0.48, 0.42), (0.38, 0.72)
        ], (0, 0, 0), mats["buoy_white"], col, root, segs=28)
        add_lathe("RaceBuoy_Stbd_BandTopCone", [
            (0.38, 0.72), (0.24, 1.06), (0.18, 1.16)
        ], (0, 0, 0), body_mat, col, root, segs=28)
        ec.add_cyl("RaceBuoy_Stbd_ConeCollar", 0.21, 0.18, 0.05, (0.0, 1.16, 0.0), mats["steel_galv"], col, root, segs=20, bevel=0.008)
        tripod_y0 = 1.16
        tripod_r0 = 0.21

    # 4) Twin Stainless Lifting Bails / Grab Handles on opposite shoulders
    for side in (-1.0, 1.0):
        bx = side * (0.46 if is_port else 0.40)
        by = 0.56 if is_port else 0.48
        add_torus(f"RaceBuoy_{tag}_LiftBail_{side}", 0.072, 0.017, (bx, by, 0.0),
                  mats["steel_stainless"], col, root, rot_deg_g=(90, 0, 0), n_maj=14, n_min=8)
        ec.add_box(f"RaceBuoy_{tag}_BailPad_{side}", (0.05, 0.09, 0.09), (side * (abs(bx) - 0.04), by, 0.0),
                   mats["steel_stainless"], col, root, bevel=0.006)

    # 5) Steel Top Tripod Mast rising to lantern base (~1.86 m)
    tripod_y1 = 1.84
    tripod_r1 = 0.105
    t_angs = [math.radians(90.0 + k * 120.0) for k in range(3)]
    for k, a in enumerate(t_angs):
        p0 = (math.cos(a) * tripod_r0, tripod_y0, math.sin(a) * tripod_r0)
        p1 = (math.cos(a) * tripod_r1, tripod_y1, math.sin(a) * tripod_r1)
        ec.add_strut(f"RaceBuoy_{tag}_TripodLeg_{k}", p0, p1, 0.022, mats["steel_galv"], col, root, segs=8, r1=0.018)
        # Mid horizontal brace ring
        kn = (k + 1) % 3
        an = t_angs[kn]
        rm = (tripod_r0 + tripod_r1) * 0.5
        ym = (tripod_y0 + tripod_y1) * 0.5
        ec.add_strut(f"RaceBuoy_{tag}_MidBrace_{k}", (math.cos(a) * rm, ym, math.sin(a) * rm),
                     (math.cos(an) * rm, ym, math.sin(an) * rm), 0.014, mats["steel_galv"], col, root, segs=6)

    # 6) Crossed-Plate Metallic Octahedral Radar Reflector inside tripod (y = 1.50)
    add_octa_radar_reflector(f"RaceBuoy_{tag}_RadarRef", (0.0, 1.50, 0.0), 0.28, mats["steel_stainless"], col, root)

    # 7) Top Lantern Housing & Exact Named Strobe Dome ("BuoyStrobeDome") (~2.10 m total height!)
    ec.add_cyl(f"RaceBuoy_{tag}_LanternCap", 0.145, 0.135, 0.045, (0.0, 1.85, 0.0), mats["steel_galv"], col, root, segs=18, bevel=0.006)
    ec.add_cyl(f"RaceBuoy_{tag}_LanternBase", 0.105, 0.098, 0.075, (0.0, 1.91, 0.0), mats["rubber_fender"], col, root, segs=18)
    # Protective mini guard ring
    add_torus(f"RaceBuoy_{tag}_LanternGuard", 0.135, 0.010, (0.0, 2.02, 0.0), mats["steel_stainless"], col, root, n_maj=18, n_min=6)

    # Create strobe dome (temporary distinct name, renamed to exact "BuoyStrobeDome" on export!)
    dome = add_lathe(f"_{tag}_BuoyStrobeDome", [
        (0.088, 1.94), (0.098, 2.01), (0.088, 2.075), (0.052, 2.115), (0.008, 2.128)
    ], (0, 0, 0), led_mat, col, root, segs=20, close_bot=True, close_top=True)

    return col, root, dome


# ---------------------------------------------------------------------------
# 5) ASSET 5: oo_slalom_pylon.glb (origin y = 0.0 waterline, 2.5 m tall)
# ---------------------------------------------------------------------------
def build_slalom_pylon(mats):
    col = ec.make_col("Col_SlalomPylon")
    root = ec.add_empty("SlalomPylon_Root", (0.0, 0.0, 0.0), col, size=0.35)

    # 1) Weighted submerged keel skirt (y = -0.22 .. 0.0)
    add_lathe("SlalomPylon_BallastBase", [
        (0.18, -0.22), (0.34, -0.14), (0.42, 0.0)
    ], (0, 0, 0), mats["rubber_fender"], col, root, segs=6)

    # 2) Wide Hexagonal Inflatable Weighted Float Base (Ø ~0.96 m, y = -0.02 .. +0.26)
    add_lathe("SlalomPylon_HexFloat", [
        (0.44, -0.02), (0.50, 0.07), (0.49, 0.17), (0.40, 0.25), (0.26, 0.27)
    ], (0, 0, 0), mats["pylon_yellow"], col, root, segs=6)
    # Dark protective hexagonal rub-bumper band & 6 stainless tie-down D-rings
    add_lathe("SlalomPylon_HexBumper", [
        (0.505, 0.05), (0.525, 0.10), (0.525, 0.14), (0.505, 0.19)
    ], (0, 0, 0), mats["rubber_fender"], col, root, segs=6)
    for k in range(6):
        a = k * (math.pi / 3.0) + math.pi / 6.0
        add_torus(f"SlalomPylon_DRing_{k}", 0.036, 0.009, (math.cos(a) * 0.45, 0.21, math.sin(a) * 0.45),
                  mats["steel_stainless"], col, root, rot_deg_g=(65, -math.degrees(a), 0), n_maj=12, n_min=6)

    # 3) Sleek Tapered 2.5 m High-Vis Yellow/Black Checkered Inflatable Air-Column!
    # Built with clean cylindrical UV (cyl_uv=True) so checker & stripe bands wrap razor-sharp!
    col_prof = []
    n_seg_h = 22
    for i in range(n_seg_h + 1):
        t = i / n_seg_h
        y = 0.24 + t * 2.24  # 0.24 .. 2.48 m
        # Smooth aerodynamic taper + subtle inflatable air-chamber pillow ribs
        r_lin = 0.255 * (1.0 - t) + 0.058 * t
        rib = 0.006 * math.sin(t * 7.0 * math.pi) if 0.05 < t < 0.92 else 0.0
        if t > 0.94:
            # Rounded inflatable tip dome
            dt = (t - 0.94) / 0.06
            r = max(0.008, (0.072) * math.sqrt(max(0.0, 1.0 - dt * dt)))
        else:
            r = r_lin + rib
        col_prof.append((r, y))
    add_lathe("SlalomPylon_RaceColumn", col_prof, (0, 0, 0), mats["pylon_checker"],
              col, root, segs=24, close_bot=True, close_top=True, cyl_uv=True)

    # Base reinforcement black collar ring & top flag ferrule sleeve
    add_torus("SlalomPylon_CollarBase", 0.255, 0.026, (0.0, 0.26, 0.0), mats["rubber_fender"], col, root, n_maj=24, n_min=10)
    ec.add_cyl("SlalomPylon_FlagStaff", 0.016, 0.014, 0.56, (0.0, 2.34, 0.0), mats["steel_stainless"], col, root, segs=10)
    add_sphere("SlalomPylon_Finial", 0.030, 0.030, 0.030, (0.0, 2.62, 0.0), mats["led_amber"], col, root, u_segs=12, v_segs=8)

    # 4) Fluttering Tapered Racing Pennant Flag at top (y = 2.16 .. 2.60, angled ~50 deg so fluttering profile reads from every angle!)
    bm_fl = bmesh.new()
    uv_l = bm_fl.loops.layers.uv.verify()
    nx_f, ny_f = 12, 4
    f_grid = []
    ang_f = math.radians(52.0)
    dir_x, dir_z = math.sin(ang_f), math.cos(ang_f)
    perp_x, perp_z = math.cos(ang_f), -math.sin(ang_f)
    for iy in range(ny_f + 1):
        v = iy / ny_f
        row = []
        for ix in range(nx_f + 1):
            u_f = ix / nx_f
            # Taper from height 0.46 at mast (u=0) to pointed racing pennant tip (u=1)
            half_h = 0.23 * (1.0 - 0.88 * u_f)
            yg = 2.38 + (v - 0.5) * 2.0 * half_h + 0.045 * math.sin(u_f * math.pi)
            dist = 0.02 + u_f * 0.88
            wave = 0.085 * math.sin(u_f * 2.2 * math.pi) * (u_f ** 0.7)
            xg = dir_x * dist + perp_x * wave
            zg = dir_z * dist + perp_z * wave
            row.append((bm_fl.verts.new(ec.g2b((xg, yg, zg))), u_f, v))
        f_grid.append(row)
    for iy in range(ny_f):
        for ix in range(nx_f):
            a, b, c, d = f_grid[iy][ix], f_grid[iy][ix + 1], f_grid[iy + 1][ix + 1], f_grid[iy + 1][ix]
            f = bm_fl.faces.new((a[0], b[0], c[0], d[0]))
            for lp, (_, uu, vv) in zip(f.loops, (a, b, c, d)):
                lp[uv_l].uv = (uu, vv)
    ec.finalize_bmesh("SlalomPylon_RacingPennant", bm_fl, mats["pennant_flag"], col, root,
                      smooth=True, smooth_angle_deg=60.0, auto_uv=False)

    return col, root


# ---------------------------------------------------------------------------
# 6) ASSET 6: oo_service_buoy.glb (origin y = 0.0 waterline, Ø0.58 m)
#    Exact dome node name: "ServiceBuoyBeacon"
# ---------------------------------------------------------------------------
def build_service_buoy(mats):
    col = ec.make_col("Col_ServiceBuoy")
    root = ec.add_empty("ServiceBuoy_Root", (0.0, 0.0, 0.0), col, size=0.25)

    # 1) Ø0.58 m (r=0.29 m) Spherical/Oblate Harbor Service Float (white upper + dark blue submerged lower)
    # Upper glossy marine white dome (y = 0.02 .. +0.27)
    upper_p = []
    for i in range(11):
        ang = (i / 10.0) * (math.pi * 0.5)
        r = max(0.008, 0.29 * math.cos(ang))
        y = 0.02 + 0.25 * math.sin(ang)
        upper_p.append((r, y))
    add_lathe("ServiceBuoy_UpperWhite", upper_p, (0, 0, 0), mats["buoy_white"], col, root, segs=28)

    # Submerged lower navy hemisphere + counterweight eye (y = -0.34 .. +0.02)
    lower_p = [(0.08, -0.34), (0.14, -0.28)]
    for i in range(9):
        ang = -math.pi * 0.42 + (i / 8.0) * (math.pi * 0.42)
        r = 0.29 * math.cos(ang)
        y = 0.02 + 0.25 * math.sin(ang)
        lower_p.append((r, y))
    add_lathe("ServiceBuoy_LowerNavy", lower_p, (0, 0, 0), mats["buoy_navy"], col, root, segs=28)
    add_torus("ServiceBuoy_SubEye", 0.045, 0.013, (0.0, -0.37, 0.0),
              mats["steel_stainless"], col, root, rot_deg_g=(90, 0, 0), n_maj=12, n_min=6)

    # 2) Harbor Blue Foam Bumper Collar Ring around equator
    add_torus("ServiceBuoy_BlueCollar", 0.29, 0.048, (0.0, 0.045, 0.0),
              mats["buoy_blue"], col, root, n_maj=28, n_min=14, uv_scale=3.0)
    # Molded rubber rub-strakes on collar (6 small dark bumpers)
    for k in range(6):
        a = k * (math.pi / 3.0)
        ec.add_box(f"ServiceBuoy_CollarRib_{k}", (0.025, 0.085, 0.045),
                   (math.cos(a) * 0.335, 0.045, math.sin(a) * 0.335),
                   mats["rubber_fender"], col, root, rot_deg_g=(0, -math.degrees(a), 0), bevel=0.005)

    # 3) Heavy Stainless Steel Mooring Pickup Ring & Top Mounting Collar
    ec.add_cyl("ServiceBuoy_TopCollar", 0.105, 0.095, 0.045, (0.0, 0.27, 0.0), mats["steel_stainless"], col, root, segs=18, bevel=0.006)
    add_torus("ServiceBuoy_MooringRing", 0.072, 0.015, (0.19, 0.25, 0.0),
              mats["steel_stainless"], col, root, rot_deg_g=(90, 0, -28), n_maj=16, n_min=8)
    ec.add_box("ServiceBuoy_RingShackle", (0.055, 0.055, 0.055), (0.135, 0.24, 0.0),
               mats["steel_stainless"], col, root, rot_deg_g=(0, 0, -28), bevel=0.006)

    # 4) Short Tapered Stainless Mast (y = 0.27 .. 0.74) + Cyan/Green Glowing Beacon Dome ("ServiceBuoyBeacon")
    ec.add_cyl("ServiceBuoy_Mast", 0.034, 0.024, 0.48, (0.0, 0.51, 0.0), mats["steel_stainless"], col, root, segs=14)
    ec.add_cyl("ServiceBuoy_BeaconBase", 0.082, 0.074, 0.055, (0.0, 0.74, 0.0), mats["buoy_blue"], col, root, segs=18, bevel=0.006)
    add_torus("ServiceBuoy_BeaconGuard", 0.096, 0.009, (0.0, 0.81, 0.0), mats["steel_stainless"], col, root, n_maj=18, n_min=6)
    add_lathe("ServiceBuoyBeacon", [
        (0.068, 0.76), (0.078, 0.82), (0.068, 0.875), (0.040, 0.905), (0.006, 0.916)
    ], (0, 0, 0), mats["led_cyan"], col, root, segs=20, close_bot=True, close_top=True)

    return col, root


# ---------------------------------------------------------------------------
# 7) ASSET 7: oo_salvage_chest.glb (origin at bottom center y = 0.0, ~0.68 x 0.46 x 0.44 m)
# ---------------------------------------------------------------------------
def build_salvage_chest(mats):
    col = ec.make_col("Col_SalvageChest")
    root = ec.add_empty("SalvageChest_Root", (0.0, 0.0, 0.0), col, size=0.25)

    # Overall footprint: width X = 0.68 m, depth Z = 0.44 m, height Y = 0.46 m (bottom strictly y = 0.0!)
    # 1) Slightly tapered lower dark-oak sea-chest body (y = 0.015 .. 0.275)
    bm_box = bmesh.new()
    # 4 corner oak feet resting cleanly at y = 0.0
    for sx in (-0.28, 0.28):
        for sz in (-0.175, 0.175):
            ec.add_box(f"Chest_Foot_{sx:.2f}_{sz:.2f}", (0.085, 0.022, 0.075), (sx, 0.011, sz),
                       mats["brass_antique"], col, root, bevel=0.005)
    # Tapered lower oak box hull (slightly wider at top rim for authentic maritime sea-chest flare!)
    x0, x1 = 0.305, 0.328
    z0, z1 = 0.195, 0.212
    y0, y1 = 0.018, 0.272
    v_b = [bm_box.verts.new(ec.g2b((-x0, y0, -z0))), bm_box.verts.new(ec.g2b((x0, y0, -z0))),
           bm_box.verts.new(ec.g2b((x0, y0, z0))), bm_box.verts.new(ec.g2b((-x0, y0, z0)))]
    v_t = [bm_box.verts.new(ec.g2b((-x1, y1, -z1))), bm_box.verts.new(ec.g2b((x1, y1, -z1))),
           bm_box.verts.new(ec.g2b((x1, y1, z1))), bm_box.verts.new(ec.g2b((-x1, y1, z1)))]
    bm_box.faces.new((v_b[0], v_b[3], v_b[2], v_b[1]))
    bm_box.faces.new((v_t[0], v_t[1], v_t[2], v_t[3]))
    for i in range(4):
        j = (i + 1) % 4
        bm_box.faces.new((v_b[i], v_b[j], v_t[j], v_t[i]))
    bmesh.ops.bevel(bm_box, geom=list(bm_box.edges), offset=0.010, segments=2, affect='EDGES', clamp_overlap=True)
    ec.finalize_bmesh("Chest_OakBody", bm_box, mats["chest_oak"], col, root, smooth=True, smooth_angle_deg=35.0, uv_scale=2.2)

    # Individual sculpted horizontal oak plank slats along front & back walls for real depth relief
    for sz in (-0.210, 0.210):
        for py in (0.068, 0.145, 0.222):
            ec.add_box(f"Chest_Plank_{sz:.2f}_{py:.2f}", (0.635, 0.064, 0.014), (0.0, py, sz),
                       mats["chest_oak"], col, root, bevel=0.004, uv_scale=2.6)

    # 2) Arched Barrel-Vault Weathered Dark Oak Lid (y = 0.272 .. 0.452)
    bm_lid = bmesh.new()
    n_arc = 14
    hl_x = 0.334
    lid_r_z = 0.215
    lid_h = 0.175
    r_left, r_right = [], []
    for i in range(n_arc + 1):
        a = (i / n_arc) * math.pi  # 0 (+Z) .. pi (-Z)
        lz = math.cos(a) * lid_r_z
        ly = 0.272 + math.sin(a) * lid_h
        r_left.append(bm_lid.verts.new(ec.g2b((-hl_x, ly, lz))))
        r_right.append(bm_lid.verts.new(ec.g2b((hl_x, ly, lz))))
    for i in range(n_arc):
        bm_lid.faces.new((r_left[i], r_left[i + 1], r_right[i + 1], r_right[i]))
    # Cap vaulted end gables & underside
    bm_lid.faces.new(tuple(reversed(r_left)))
    bm_lid.faces.new(tuple(r_right))
    bm_lid.faces.new((r_left[0], r_right[0], r_right[-1], r_left[-1]))
    bmesh.ops.bevel(bm_lid, geom=[e for e in bm_lid.edges if e.calc_face_angle(0.0) > 0.6],
                    offset=0.008, segments=2, affect='EDGES', clamp_overlap=True)
    ec.finalize_bmesh("Chest_ArchedOakLid", bm_lid, mats["chest_oak"], col, root,
                      smooth=True, smooth_angle_deg=36.0, uv_scale=2.2)

    # 3) Ornate Riveted Tarnished Brass Straps, Rim Trim & Corner Guards
    bm_brass = bmesh.new()
    # Lid-seam brass rim molding band wrapping all 4 sides at y = 0.272
    ec.add_box("Chest_LidRimFront", (0.684, 0.026, 0.022), (0.0, 0.272, -0.215), mats["brass_antique"], col, root, bevel=0.004)
    ec.add_box("Chest_LidRimBack", (0.684, 0.026, 0.022), (0.0, 0.272, 0.215), mats["brass_antique"], col, root, bevel=0.004)
    for sx in (-0.336, 0.336):
        ec.add_box(f"Chest_LidRimSide_{sx:.2f}", (0.022, 0.026, 0.448), (sx, 0.272, 0.0), mats["brass_antique"], col, root, bevel=0.004)
    # Bottom brass base molding trim
    ec.add_box("Chest_BaseRimFront", (0.635, 0.026, 0.020), (0.0, 0.032, -0.198), mats["brass_antique"], col, root, bevel=0.004)
    ec.add_box("Chest_BaseRimBack", (0.635, 0.026, 0.020), (0.0, 0.032, 0.198), mats["brass_antique"], col, root, bevel=0.004)

    # 4 Arched Vertical Brass Bands wrapping over lid + down front & back + domed brass rivets!
    strap_xs = (-0.324, -0.115, 0.115, 0.324)
    for si, sx in enumerate(strap_xs):
        sw = 0.044 if abs(sx) > 0.25 else 0.038
        # Curved arched strap segments over lid
        for k in range(n_arc):
            a0 = (k / n_arc) * math.pi
            a1 = ((k + 1) / n_arc) * math.pi
            am = 0.5 * (a0 + a1)
            z0s, y0s = math.cos(a0) * (lid_r_z + 0.007), 0.272 + math.sin(a0) * (lid_h + 0.007)
            z1s, y1s = math.cos(a1) * (lid_r_z + 0.007), 0.272 + math.sin(a1) * (lid_h + 0.007)
            seg_len = math.hypot(z1s - z0s, y1s - y0s) + 0.006
            pitch_deg = math.degrees(math.atan2(y1s - y0s, z1s - z0s))
            res = bmesh.ops.create_cube(bm_brass, size=1.0)
            vs = res['verts']
            bmesh.ops.scale(bm_brass, vec=Vector((sw, seg_len, 0.012)), verts=vs)
            bmesh.ops.rotate(bm_brass, cent=Vector((0, 0, 0)),
                             matrix=ec.grot_to_bmat((-pitch_deg, 0, 0)), verts=vs)
            bmesh.ops.translate(bm_brass, vec=ec.g2b((sx, 0.5 * (y0s + y1s), 0.5 * (z0s + z1s))), verts=vs)
            # Domed brass rivets every 2nd arc step
            if k % 2 == 1:
                rz_r = math.cos(am) * (lid_r_z + 0.013)
                ry_r = 0.272 + math.sin(am) * (lid_h + 0.013)
                rv = bmesh.ops.create_icosphere(bm_brass, subdivisions=1, radius=0.0075)['verts']
                bmesh.ops.translate(bm_brass, vec=ec.g2b((sx, ry_r, rz_r)), verts=rv)
        # Vertical lower straps down front (-Z) & back (+Z)
        for sz_s in (-1.0, 1.0):
            res = bmesh.ops.create_cube(bm_brass, size=1.0)
            vs = res['verts']
            bmesh.ops.scale(bm_brass, vec=Vector((sw, 0.014, 0.246)), verts=vs)
            bmesh.ops.translate(bm_brass, vec=ec.g2b((sx, 0.145, sz_s * 0.214)), verts=vs)
            for ry_r in (0.065, 0.145, 0.225):
                rv = bmesh.ops.create_icosphere(bm_brass, subdivisions=1, radius=0.0075)['verts']
                bmesh.ops.translate(bm_brass, vec=ec.g2b((sx, ry_r, sz_s * 0.221)), verts=rv)

    # Vertical brass corner edge angles on all 4 vertical box edges
    for sx in (-0.326, 0.326):
        for sz in (-0.212, 0.212):
            res = bmesh.ops.create_cube(bm_brass, size=1.0)
            vs = res['verts']
            bmesh.ops.scale(bm_brass, vec=Vector((0.036, 0.036, 0.258)), verts=vs)
            bmesh.ops.translate(bm_brass, vec=ec.g2b((sx, 0.146, sz)), verts=vs)

    ec.finalize_bmesh("Chest_BrassBandsAndRivets", bm_brass, mats["brass_antique"], col, root,
                      smooth=True, smooth_angle_deg=42.0, uv_scale=2.5)

    # 4) Heavy Ornate Brass Lock Plate, Hasp & Sculpted Maritime Padlock on Front Face (-Z)
    ec.add_box("Chest_LockPlate", (0.115, 0.115, 0.018), (0.0, 0.238, -0.222),
               mats["brass_antique"], col, root, bevel=0.004)
    ec.add_box("Chest_LockHasp", (0.044, 0.105, 0.020), (0.0, 0.285, -0.228),
               mats["brass_antique"], col, root, rot_deg_g=(8, 0, 0), bevel=0.004)
    # Hanging brass padlock body + steel shackle arch
    ec.add_box("Chest_PadlockBody", (0.062, 0.068, 0.028), (0.0, 0.188, -0.238),
               mats["brass_machined"], col, root, bevel=0.006)
    add_torus("Chest_PadlockShackle", 0.022, 0.0065, (0.0, 0.230, -0.236),
              mats["iron_forged"], col, root, rot_deg_g=(90, 0, 0), n_maj=14, n_min=7)
    # Rear brass strap hinges (+Z)
    for hx in (-0.19, 0.19):
        ec.add_cyl(f"Chest_HingeBarrel_{hx:.2f}", 0.013, 0.013, 0.068, (hx, 0.272, 0.224),
                   mats["brass_antique"], col, root, rot_deg_g=(0, 0, 90), segs=10)

    # 5) Heavy Wrought-Iron Side Carrying Handles (x = +-0.34, great visual grab handles!)
    for side in (-1.0, 1.0):
        ec.add_box(f"Chest_HandlePlate_{side}", (0.016, 0.072, 0.125), (side * 0.332, 0.175, 0.0),
                   mats["iron_forged"], col, root, bevel=0.004)
        ec.add_cyl(f"Chest_HandlePin_{side}", 0.012, 0.012, 0.076, (side * 0.348, 0.185, 0.0),
                   mats["iron_forged"], col, root, rot_deg_g=(90, 0, 0), segs=10)
        add_torus(f"Chest_CarryRing_{side}", 0.048, 0.010, (side * 0.354, 0.145, 0.0),
                  mats["iron_forged"], col, root, rot_deg_g=(0, 0, side * 78), n_maj=16, n_min=8)

    # 6) Subtle Seafloor Barnacle & Patina Accents at bottom corner (tasteful sunken detail!)
    ec.add_boulder("Chest_BarnacleAccA", (-0.28, 0.045, -0.19), 0.042, mats["barnacle_mound"], col, root,
                   seed=941, squash=(1.2, 0.65, 0.9), subdiv=2, rough=0.35)
    ec.add_boulder("Chest_BarnacleAccB", (0.29, 0.038, 0.18), 0.036, mats["barnacle_mound"], col, root,
                   seed=942, squash=(1.1, 0.60, 1.0), subdiv=2, rough=0.35)

    return col, root


# ---------------------------------------------------------------------------
# 8) ASSET 8: oo_salvage_vault.glb (origin at bottom center y = 0.0, ~0.58 x 0.45 x 0.44 m)
# ---------------------------------------------------------------------------
def build_salvage_vault(mats):
    col = ec.make_col("Col_SalvageVault")
    root = ec.add_empty("SalvageVault_Root", (0.0, 0.0, 0.0), col, size=0.25)

    # Dimensions: width X = 0.56 m, height Y = 0.37 m case + lifting eye to 0.45 m, depth Z = 0.43 m
    # 1) Main Ribbed Anodized Dark Steel Waterproof Pressure Case (y = 0.025 .. 0.375)
    ec.add_box("Vault_MainCase", (0.52, 0.34, 0.40), (0.0, 0.20, 0.0),
               mats["vault_steel"], col, root, bevel=0.018, uv_scale=2.2)

    # Horizontal structural pressure ribs wrapping top, bottom & sides
    for rz in (-0.14, -0.05, 0.05, 0.14):
        ec.add_box(f"Vault_SteelRib_{rz:.2f}", (0.548, 0.362, 0.028), (0.0, 0.20, rz),
                   mats["vault_steel"], col, root, bevel=0.006, uv_scale=2.4)
    # Recessed cyan marine identification band around upper waist
    ec.add_box("Vault_CyanStripeL", (0.014, 0.028, 0.34), (-0.272, 0.28, 0.0), mats["vault_cyan_trim"], col, root)
    ec.add_box("Vault_CyanStripeR", (0.014, 0.028, 0.34), (0.272, 0.28, 0.0), mats["vault_cyan_trim"], col, root)

    # 2) 8 Chunky Reinforced Corner Bumpers (resting feet strictly at y = 0.0!)
    for sx in (-1.0, 1.0):
        for sy_i, by in enumerate((0.052, 0.348)):
            for sz in (-1.0, 1.0):
                ec.add_box(f"Vault_CornerBumper_{sx:.0f}_{sy_i}_{sz:.0f}",
                           (0.095, 0.104, 0.095), (sx * 0.242, by, sz * 0.182),
                           mats["rubber_fender"], col, root, bevel=0.014, uv_scale=3.0)

    # 3) Thick Bolted Machined Naval-Brass Front Hatch Plate (-Z face)
    ec.add_box("Vault_FrontBezel", (0.43, 0.28, 0.028), (0.0, 0.20, -0.206),
               mats["brass_machined"], col, root, bevel=0.008, uv_scale=2.6)
    # Recessed inner brass door disc
    ec.add_cyl("Vault_HatchDisc", 0.115, 0.112, 0.022, (-0.04, 0.20, -0.220),
               mats["brass_antique"], col, root, rot_deg_g=(90, 0, 0), segs=24, bevel=0.005)
    # 12 Perimeter Hex Flange Bolts securing front brass hatch plate
    bm_bolts = bmesh.new()
    bolt_pts = [
        (-0.185, 0.31), (-0.062, 0.31), (0.062, 0.31), (0.185, 0.31),
        (-0.185, 0.09), (-0.062, 0.09), (0.062, 0.09), (0.185, 0.09),
        (-0.185, 0.20), (0.185, 0.20), (-0.185, 0.255), (0.185, 0.255),
    ]
    for bx, by in bolt_pts:
        res = bmesh.ops.create_cone(bm_bolts, cap_ends=True, segments=6, radius1=0.011, radius2=0.010, depth=0.016)
        vs = res['verts']
        bmesh.ops.rotate(bm_bolts, cent=Vector((0, 0, 0)), matrix=Matrix.Rotation(math.pi * 0.5, 3, 'X'), verts=vs)
        bmesh.ops.translate(bm_bolts, vec=ec.g2b((bx, by, -0.224)), verts=vs)
    ec.finalize_bmesh("Vault_FrontBolts", bm_bolts, mats["steel_stainless"], col, root, smooth=False, uv_scale=4.0)

    # 4) Sculpted 4-Spoke Mini Naval-Brass Vault Locking Handwheel on Front Hatch!
    ec.add_spoked_valve("Vault_LockWheel", (-0.04, 0.20, -0.252), 0.088, mats["brass_machined"],
                        col, root, rot_deg_g=(90, 0, 0), spokes=4)
    ec.add_cyl("Vault_WheelShaft", 0.022, 0.022, 0.038, (-0.04, 0.20, -0.236),
               mats["steel_stainless"], col, root, rot_deg_g=(90, 0, 0), segs=12)

    # Waterproof Pressure Gauge & Glowing Cyan Status Transponder Indicator on Front Right
    ec.add_cyl("Vault_GaugeBezel", 0.036, 0.036, 0.018, (0.125, 0.235, -0.224),
               mats["steel_stainless"], col, root, rot_deg_g=(90, 0, 0), segs=16, bevel=0.003)
    ec.add_cyl("Vault_GaugeDial", 0.028, 0.028, 0.008, (0.125, 0.235, -0.232),
               mats["buoy_white"], col, root, rot_deg_g=(90, 0, 0), segs=16)
    ec.add_cyl("Vault_StatusLEDBezel", 0.022, 0.020, 0.014, (0.125, 0.145, -0.223),
               mats["steel_stainless"], col, root, rot_deg_g=(90, 0, 0), segs=12)
    add_sphere("Vault_StatusLED", 0.014, 0.014, 0.014, (0.125, 0.145, -0.230),
               mats["led_cyan"], col, root, u_segs=12, v_segs=8)

    # Rear Marine Bulkhead Data Ports & Hinge Bar (+Z face)
    ec.add_box("Vault_RearPlate", (0.36, 0.22, 0.020), (0.0, 0.20, 0.205), mats["brass_antique"], col, root, bevel=0.005)
    for px in (-0.09, 0.09):
        ec.add_cyl(f"Vault_RearPort_{px:.2f}", 0.028, 0.024, 0.032, (px, 0.20, 0.218),
                   mats["steel_stainless"], col, root, rot_deg_g=(90, 0, 0), segs=12)

    # 5) Heavy Top Stainless Steel Lifting Eye & T-Bar Bail (engineered for ROV Newton Gripper grab!)
    ec.add_box("Vault_TopSaddle", (0.16, 0.026, 0.12), (0.0, 0.382, 0.0),
               mats["brass_machined"], col, root, bevel=0.005)
    for lx in (-0.055, 0.055):
        ec.add_cyl(f"Vault_LiftPost_{lx:.2f}", 0.016, 0.014, 0.068, (lx, 0.422, 0.0),
                   mats["steel_stainless"], col, root, segs=10)
    ec.add_cyl("Vault_LiftGripBar", 0.016, 0.016, 0.135, (0.0, 0.452, 0.0),
               mats["steel_stainless"], col, root, rot_deg_g=(0, 0, 90), segs=12, bevel=0.004)
    # Recessed brass top data nameplate
    ec.add_box("Vault_TopNameplate", (0.14, 0.008, 0.065), (0.155, 0.376, -0.04),
               mats["brass_machined"], col, root, bevel=0.002)

    # Side heavy locking latches (2 per side)
    for side in (-1.0, 1.0):
        for lz in (-0.095, 0.095):
            ec.add_box(f"Vault_SideLatch_{side}_{lz:.2f}", (0.024, 0.088, 0.044),
                       (side * 0.275, 0.18, lz), mats["brass_machined"], col, root, bevel=0.004)

    return col, root


# ---------------------------------------------------------------------------
# 9) GLB Binary Node Verification Helper
# ---------------------------------------------------------------------------
def inspect_glb_nodes(glb_path):
    """Reads the glTF 2.0 JSON chunk directly from a .glb file to verify exact node names."""
    with open(glb_path, "rb") as f:
        magic, ver, length = struct.unpack("<4sII", f.read(12))
        assert magic == b"glTF", f"Not a valid GLB: {glb_path}"
        chunk_len, chunk_type = struct.unpack("<I4s", f.read(8))
        assert chunk_type == b"JSON"
        data = json.loads(f.read(chunk_len).decode("utf-8"))
    names = [n.get("name", "") for n in data.get("nodes", [])]
    n_imgs = len(data.get("images", []))
    n_mats = len(data.get("materials", []))
    return names, n_mats, n_imgs


# ---------------------------------------------------------------------------
# 10) Build, Verify, Export All 8 GLBs & Render 4 Cycles Verification Views
# ---------------------------------------------------------------------------
def main():
    scene = ec.reset_scene()
    mats = build_wreck_materials()

    # Build all 8 assets strictly at world origin (0, 0, 0) in isolated collections!
    col_wreck, root_wreck = build_ss_marmara_wreck(mats)
    col_wbuoy, root_wbuoy = build_wreck_buoy(mats)
    col_rport, root_rport, dome_port = build_race_buoy(mats, is_port=True)
    col_rstbd, root_rstbd, dome_stbd = build_race_buoy(mats, is_port=False)
    col_pylon, root_pylon = build_slalom_pylon(mats)
    col_sbuoy, root_sbuoy = build_service_buoy(mats)
    col_chest, root_chest = build_salvage_chest(mats)
    col_vault, root_vault = build_salvage_vault(mats)

    bpy.context.view_layer.update()

    # CRITICAL: Mathematically verify SS Marmara's open drivable cargo hold corridor & portals!
    verify_marmara_corridor_invariant(col_wreck)

    # Export all 8 GLBs with exact origins (0,0,0) and exact required node names!
    exports = [
        ("oo_ss_marmara_wreck.glb", col_wreck, None, None),
        ("oo_wreck_buoy.glb", col_wbuoy, None, None),
        ("oo_race_buoy_port.glb", col_rport, dome_port, "BuoyStrobeDome"),
        ("oo_race_buoy_stbd.glb", col_rstbd, dome_stbd, "BuoyStrobeDome"),
        ("oo_slalom_pylon.glb", col_pylon, None, None),
        ("oo_service_buoy.glb", col_sbuoy, None, "ServiceBuoyBeacon"),
        ("oo_salvage_chest.glb", col_chest, None, None),
        ("oo_salvage_vault.glb", col_vault, None, None),
    ]

    summary = []
    for fname, col, rename_obj, req_node in exports:
        # Handle Blender unique-name rule so BOTH race buoys export exact "BuoyStrobeDome"!
        prev_name = None
        if rename_obj is not None and req_node is not None:
            # Make sure no other object holds req_node right now
            conflict = bpy.data.objects.get(req_node)
            if conflict is not None and conflict != rename_obj:
                conflict.name = f"_tmp_{req_node}"
            prev_name = rename_obj.name
            rename_obj.name = req_node

        objs_c, tris_c = ec.count_stats(col)
        out_path = os.path.join(OUT_DIR, fname)
        nbytes = ec.export_env_glb(col, out_path)
        node_names, n_mats, n_imgs = inspect_glb_nodes(out_path)
        if req_node is not None:
            assert req_node in node_names, f"Missing required node '{req_node}' in {fname}! Found: {node_names}"
            print(f"[NODE OK] {fname} contains exact node '{req_node}' ({n_mats} mats, {n_imgs} packed imgs)")
        summary.append({
            "file": fname, "objs": objs_c, "tris": tris_c,
            "kb": round(nbytes / 1024.0, 1), "mats": n_mats, "imgs": n_imgs,
            "verified_node": req_node or "-",
        })

        if rename_obj is not None and prev_name is not None:
            rename_obj.name = prev_name

    # Save master .blend file with all 8 collections cleanly centered at origin (0,0,0)
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    print(f"[SAVED] {BLEND_OUT}")

    # Print full stats summary table
    print("\n================ EXPORT SUMMARY ================")
    for s in summary:
        print(f"  {s['file']:26s} | {s['objs']:3d} objs | {s['tris']:6d} tris | {s['kb']:7.1f} KB | mats={s['mats']:2d} imgs={s['imgs']:2d} | node={s['verified_node']}")
    print("================================================\n")

    # -----------------------------------------------------------------------
    # 11) Render 4 Quick Cycles Verification Previews (16 samples, 960x600)
    # -----------------------------------------------------------------------
    ec.configure_cycles(scene, samples=16, exposure=0.25)
    prev_col = ec.make_col("PreviewOnly")

    all_cols = [col_wreck, col_wbuoy, col_rport, col_rstbd, col_pylon, col_sbuoy, col_chest, col_vault]

    def set_visible_cols(visible_list):
        vset = set(visible_list)
        for c in all_cols:
            hide = c not in vset
            c.hide_render = hide
            for o in c.objects:
                o.hide_render = hide

    # --- Preview Studio Lights & Floor/Water helpers ---
    seabed = ec.add_box("Preview_Seabed", (70.0, 0.20, 70.0), (0.0, -0.10, 0.0), mats["_preview_sand"], prev_col, uv_scale=0.18)
    water = ec.add_box("Preview_WaterPlane", (40.0, 0.02, 40.0), (0.0, 0.0, 0.0), mats["_preview_water"], prev_col, cast_shadow=False)

    sun_main = ec.add_sun("Preview_Sun", (-16.0, 26.0, -14.0), 4.2, (0.86, 0.96, 1.0), prev_col, angle_deg=4.0)
    fill_l = ec.add_area_light("Preview_Fill", (14.0, 10.0, -16.0), (0.0, 3.0, 0.0), 1600.0, (0.42, 0.78, 0.92), 10.0, 6.0, prev_col)

    # Interior wreck showcase lights (simulating sunlight shafts pouring through open hatch + soft hold bounce!)
    int_lights = [
        ec.add_area_light("Hold_HatchSun", (0.0, 9.5, 0.0), (0.0, 0.6, 0.4), 5200.0, (0.62, 0.96, 1.0), 4.2, 6.0, prev_col, spread_deg=55.0),
        ec.add_point_light("Hold_BowFill", (0.0, 2.8, -8.5), 420.0, (0.65, 0.92, 0.96), prev_col, radius=0.6),
        ec.add_point_light("Hold_AftFill", (0.0, 2.8, 7.8), 520.0, (0.55, 0.88, 0.98), prev_col, radius=0.6),
        ec.add_area_light("Hold_SternBacklight", (0.0, 2.5, 16.5), (0.0, 2.2, 8.0), 3200.0, (0.52, 0.92, 1.0), 5.5, 4.0, prev_col, spread_deg=70.0),
    ]

    # SHOT 1 & 2: SS Marmara Exterior & Interior Corridor (underwater turquoise ambience!)
    ec.setup_world_gradient(scene, (0.02, 0.09, 0.14), (0.06, 0.24, 0.34), (0.16, 0.48, 0.60), strength=1.05)
    set_visible_cols([col_wreck])
    seabed.hide_render = False
    water.hide_render = True
    ec.render_views(scene, prev_col, RENDER_DIR, [
        {
            "name": "wreck_exterior.png",
            "pos": (-19.8, 10.0, -22.2),
            "tgt": (0.0, 3.6, -0.4),
            "lens": 28.0, "rx": 960, "ry": 600, "exposure": 0.35,
        },
        {
            "name": "wreck_interior_corridor.png",
            "pos": (0.0, 2.35, -13.6),
            "tgt": (0.0, 2.15, 11.0),
            "lens": 22.0, "rx": 960, "ry": 600, "exposure": 0.45,
        },
    ])

    # Hide interior hold lights for buoy & relic studio lineups
    for l in int_lights:
        l.hide_render = True

    # SHOT 3: Buoys Lineup (5 marine buoys side-by-side at y=0.0 waterline!)
    ec.setup_world_gradient(scene, (0.06, 0.18, 0.28), (0.36, 0.56, 0.72), (0.52, 0.76, 0.94), strength=1.15)
    set_visible_cols([col_wbuoy, col_rport, col_rstbd, col_pylon, col_sbuoy])
    seabed.location = ec.g2b((0.0, -1.35, 0.0))
    seabed.hide_render = False
    water.hide_render = False
    # Stage roots along X cleanly for lineup render (centered symmetrically with breathing room!)
    root_wbuoy.location = ec.g2b((-3.85, 0.0, 0.0))
    root_rport.location = ec.g2b((-1.55, 0.0, 0.0))
    root_rstbd.location = ec.g2b((0.35, 0.0, 0.0))
    root_pylon.location = ec.g2b((2.20, 0.0, 0.0))
    root_sbuoy.location = ec.g2b((3.85, 0.0, 0.0))
    fill_l.location = ec.g2b((-6.0, 5.0, -9.0))
    fill_l.data.energy = 1200.0
    fill_l.data.color = (1.0, 0.96, 0.90)
    bpy.context.view_layer.update()

    ec.render_views(scene, prev_col, RENDER_DIR, [
        {
            "name": "buoys_lineup.png",
            "pos": (-0.1, 2.45, -11.4),
            "tgt": (-0.1, 1.35, 0.0),
            "lens": 36.0, "rx": 960, "ry": 600, "exposure": 0.15,
        },
    ])

    # SHOT 4: Salvage Relics Close-Up Hero Render (Treasure Chest & Captain's Vault)
    ec.setup_world_gradient(scene, (0.04, 0.12, 0.17), (0.14, 0.30, 0.38), (0.28, 0.52, 0.62), strength=0.95)
    set_visible_cols([col_chest, col_vault])
    seabed.location = ec.g2b((0.0, -0.10, 0.0))
    seabed.hide_render = False
    water.hide_render = True
    # Viewing from -Z toward +Z: +X is screen-left, -X is screen-right!
    # Angle both relics inward toward the camera so front details AND side hardware shine!
    root_chest.location = ec.g2b((-0.44, 0.0, 0.0))
    root_chest.rotation_mode = 'QUATERNION'
    root_chest.rotation_quaternion = ec.grot_to_bmat((0.0, -20.0, 0.0)).to_quaternion()
    root_vault.location = ec.g2b((0.44, 0.0, 0.0))
    root_vault.rotation_mode = 'QUATERNION'
    root_vault.rotation_quaternion = ec.grot_to_bmat((0.0, 20.0, 0.0)).to_quaternion()

    # Warm key + cool rim lights to showcase brass rivets, oak planks, vault wheel, gauge & cyan LED!
    relic_key = ec.add_area_light("Relic_Key", (-1.5, 1.7, -2.0), (0.0, 0.22, 0.0), 170.0, (1.0, 0.94, 0.84), 1.5, 1.2, prev_col)
    relic_rim = ec.add_area_light("Relic_Rim", (1.6, 1.5, 1.5), (0.0, 0.22, 0.0), 120.0, (0.48, 0.88, 1.0), 1.4, 1.2, prev_col)
    sun_main.data.energy = 1.4
    fill_l.hide_render = True
    bpy.context.view_layer.update()

    ec.render_views(scene, prev_col, RENDER_DIR, [
        {
            "name": "salvage_relics.png",
            "pos": (0.0, 0.80, -2.35),
            "tgt": (0.0, 0.22, 0.0),
            "lens": 46.0, "rx": 960, "ry": 600, "exposure": 0.22,
        },
    ])

    print("[DONE] All 8 GLBs exported and 4 verification renders completed!")


if __name__ == "__main__":
    main()
