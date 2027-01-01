#!/usr/bin/env python3
"""
Builds 6 sculpted Mediterranean coastal environment GLBs for Open Ocean in Blender 5.3+:
  1) oo_lighthouse.glb    - Authentic Aegean stone lighthouse, rotating Fresnel lens
                            (LighthousePivot / LighthouseLens), verdigris copper dome,
                            and attached whitewashed terracotta-roofed Keeper's Cottage.
  2) oo_island_main.glb   - Fener Adasi (r=52m, flat summit pad y=20.20m, SE sandy cove,
                            built-in stone jetty pier, cliffs, Aegean pines & cypresses).
  3) oo_island_north.glb  - Kuzey Kayalik Adasi (r=34m, peak 15m, sculpted natural coastal
                            limestone sea-arch on SSW spur, pocket beach, pines & cypresses).
  4) oo_island_west.glb   - Bati Tepe Adasi (r=66m, twin-ridge peak 28m + 19.5m, terraced
                            olive hillside, golden cove beach, cliffs, 34 pines & cypresses).
  5) oo_stack_east.glb    - Dogu Deniz Kayasi (r=14m, peak 16.5m, undercut wave-cut spire,
                            stratified ledges, wet dark tidal collar, extending to y=-24m).
  6) oo_stack_north.glb   - Kuzey Sivri Kayasi (r=16m, peak 19.0m, twin-pinnacle sea-stack
                            with natural sea-cleft, wave-cut notch, wet collar, to y=-24m).

Strictly uses 100% glTF-2.0-native packed PNG PBR textures (ZERO unbaked Cycles nodes).
"""

import argparse
import json
import math
import os
import random
import struct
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
ec.TEX_DIR = os.path.join(OUT_DIR, "tex_islands")
RENDERS_DIR = os.path.join(OUT_DIR, "renders_islands")
BLEND_PATH = os.path.join(OUT_DIR, "oo_islands.blend")

# Exact flat summit pad elevation on Fener Adasi where Godot seats oo_lighthouse.glb
MAIN_ISLAND_SUMMIT_Y = 20.20


# ---------------------------------------------------------------------------
# Math & True Parent-Local Transform Helpers
# ---------------------------------------------------------------------------
def clamp(v, lo, hi):
    return max(lo, min(hi, v))


def smoothstep(e0, e1, x):
    t = clamp((x - e0) / max(e1 - e0, 1e-6), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def smoothstep_np(e0, e1, x):
    t = np.clip((x - e0) / np.maximum(e1 - e0, 1e-6), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def lerp(a, b, t):
    return a + (b - a) * t


def set_parent_local(obj, parent):
    """Parents obj directly to parent so obj.location/rotation are TRUE parent-local coords."""
    if parent is not None:
        obj.parent = parent
        obj.matrix_parent_inverse = Matrix.Identity(4)
    return obj


def add_empty_local(name, pos_g, col, parent=None, rot_deg_g=(0.0, 0.0, 0.0), size=0.25):
    obj = ec.add_empty(name, pos_g, col, parent=None, rot_deg_g=rot_deg_g, size=size)
    return set_parent_local(obj, parent)


def add_box_local(name, size_g, pos_g, mat, col, parent=None, rot_deg_g=(0, 0, 0),
                  bevel=0.0, uv_scale=0.5, cast_shadow=True):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector((size_g[0], size_g[2], size_g[1])), verts=bm.verts)
    if bevel > 0.0005:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=1,
                        affect='EDGES', clamp_overlap=True, profile=0.5)
    obj = ec.finalize_bmesh(name, bm, mat, col, parent=None, pos_g=pos_g, rot_deg_g=rot_deg_g,
                            smooth=(bevel > 0.0), smooth_angle_deg=34.0,
                            uv_scale=uv_scale, cast_shadow=cast_shadow)
    return set_parent_local(obj, parent)


def add_cyl_local(name, r_bot, r_top, height, pos_g, mat, col, parent=None,
                  rot_deg_g=(0, 0, 0), segs=18, bevel=0.0, uv_scale=0.5, cap_ends=True):
    obj = ec.add_cyl(name, r_bot, r_top, height, pos_g, mat, col, parent=None,
                     rot_deg_g=rot_deg_g, segs=segs, bevel=bevel,
                     uv_scale=uv_scale, cap_ends=cap_ends)
    return set_parent_local(obj, parent)


def finalize_local(name, bm, mat, col, parent=None, pos_g=(0, 0, 0), rot_deg_g=(0, 0, 0),
                   smooth=True, smooth_angle_deg=38.0, uv_scale=0.5, auto_uv=True,
                   cast_shadow=True, ensure_upward=False):
    obj = ec.finalize_bmesh(name, bm, mat, col, parent=None, pos_g=pos_g, rot_deg_g=rot_deg_g,
                            smooth=smooth, smooth_angle_deg=smooth_angle_deg,
                            uv_scale=uv_scale, auto_uv=auto_uv,
                            cast_shadow=cast_shadow, ensure_upward=ensure_upward)
    return set_parent_local(obj, parent)


def finalize_multimat_local(name, bm, mats_list, col, parent=None, pos_g=(0, 0, 0),
                            rot_deg_g=(0, 0, 0), smooth=True, smooth_angle_deg=38.0,
                            uv_scale=0.35, auto_uv=True, ensure_upward=False, cast_shadow=True):
    obj = finalize_local(
        name, bm, mats_list[0] if mats_list else None, col,
        parent=parent, pos_g=pos_g, rot_deg_g=rot_deg_g,
        smooth=smooth, smooth_angle_deg=smooth_angle_deg,
        uv_scale=uv_scale, auto_uv=auto_uv,
        cast_shadow=cast_shadow, ensure_upward=ensure_upward
    )
    for idx, m in enumerate(mats_list):
        ec.set_mat(obj, m, idx)
    return obj


# ---------------------------------------------------------------------------
# Mediterranean Coastal PBR Material Palette (100% glTF-2.0 Packed PNGs)
# ---------------------------------------------------------------------------
def build_mediterranean_materials():
    S = 512
    mats = {}
    u = np.linspace(0.0, 1.0, S, endpoint=False, dtype=np.float32)
    xx, yy = np.meshgrid(u, u)

    # 1) Wet dark coastal tidal rock with olive marine algae & pale barnacle flecks
    nt1 = ec._fbm(S, S, 6, 5, seed=701)
    nt2 = ec._fbm(S, S, 16, 4, seed=702, scale_y=1.8)
    nt_fine = ec._fbm(S, S, 36, 3, seed=703)
    h_tidal = nt1 * 0.52 + nt2 * 0.30 + nt_fine * 0.18
    alb_tidal = ec._srgb_mix((0.12, 0.13, 0.12), (0.28, 0.28, 0.25), h_tidal)
    algae = np.clip((ec._fbm(S, S, 10, 3, seed=704) - 0.50) * 2.6, 0.0, 0.60)
    alb_tidal = alb_tidal * (1.0 - algae[..., None]) + np.array([0.13, 0.21, 0.10], dtype=np.float32) * algae[..., None]
    barn = np.clip((nt_fine - 0.76) * 5.0, 0.0, 0.48)
    alb_tidal = alb_tidal * (1.0 - barn[..., None]) + np.array([0.56, 0.55, 0.49], dtype=np.float32) * barn[..., None]
    rgh_tidal = np.clip(0.30 + (1.0 - h_tidal) * 0.22 + barn * 0.30, 0.20, 0.85)
    mats["wet_tidal_rock"] = ec.make_gltf_pbr(
        "OO_WetTidalRock", alb_tidal, rgh_tidal, ec._height_to_normal(h_tidal, 5.2),
        normal_strength=1.20
    )

    # 2) Natural Mediterranean Limestone Cliff & Crags (authentic weathered mottled stone, ZERO contour loops!)
    nl1 = ec._fbm(S, S, 5, 5, seed=721)
    nl_h = ec._fbm(S, S, 4, 5, seed=722, scale_y=2.8)    # broad horizontal sedimentary strata
    nl_r = 1.0 - np.abs(ec._fbm(S, S, 10, 4, seed=725, scale_y=1.6) * 2.0 - 1.0)  # natural ridged rock planes
    nl_fine = ec._fbm(S, S, 36, 4, seed=724)             # crisp grainy limestone micro-texture
    h_lime = np.clip(nl1 * 0.30 + nl_h * 0.34 + nl_r * 0.22 + nl_fine * 0.14, 0.0, 1.0)
    alb_lime = ec._srgb_mix((0.44, 0.41, 0.35), (0.78, 0.74, 0.65), h_lime)
    # Warm sun-baked travertine ochre & cool coastal dove-grey mineral mottling
    ochre = np.clip((ec._fbm(S, S, 6, 4, seed=723) - 0.50) * 2.4, 0.0, 0.52)
    alb_lime = alb_lime * (1.0 - ochre[..., None]) + np.array([0.66, 0.54, 0.39], dtype=np.float32) * ochre[..., None]
    cool_grey = np.clip((ec._fbm(S, S, 7, 3, seed=726) - 0.54) * 2.5, 0.0, 0.42)
    alb_lime = alb_lime * (1.0 - cool_grey[..., None]) + np.array([0.48, 0.49, 0.47], dtype=np.float32) * cool_grey[..., None]
    # Subtle dark shadowed horizontal ledge pockets
    ledge_sh = np.clip((0.36 - nl_h) * 2.6, 0.0, 0.42)
    alb_lime *= (1.0 - ledge_sh[..., None] * 0.45)
    mats["limestone_cliff"] = ec.make_gltf_pbr(
        "OO_LimestoneCliff", alb_lime, 0.78 + (1.0 - h_lime) * 0.16,
        ec._height_to_normal(h_lime, 5.4), normal_strength=1.22
    )

    # 3) Rugged Coastal Sea-Stack Volcanic/Limestone Rock (chiseled crags, strata & sea-salt patina)
    nk1 = ec._fbm(S, S, 5, 5, seed=731)
    nk_st = ec._fbm(S, S, 5, 5, seed=732, scale_y=2.6)
    nk_r = 1.0 - np.abs(ec._fbm(S, S, 11, 4, seed=735, scale_y=1.7) * 2.0 - 1.0)
    nk_fine = ec._fbm(S, S, 40, 4, seed=734)
    h_stack = np.clip(nk1 * 0.28 + nk_st * 0.34 + nk_r * 0.24 + nk_fine * 0.14, 0.0, 1.0)
    alb_stack = ec._srgb_mix((0.24, 0.24, 0.22), (0.60, 0.57, 0.50), h_stack)
    warm_buff = np.clip((ec._fbm(S, S, 6, 3, seed=736) - 0.52) * 2.3, 0.0, 0.45)
    alb_stack = alb_stack * (1.0 - warm_buff[..., None]) + np.array([0.56, 0.48, 0.37], dtype=np.float32) * warm_buff[..., None]
    salt = np.clip((ec._fbm(S, S, 14, 3, seed=733) - 0.64) * 2.8, 0.0, 0.35)
    alb_stack = alb_stack * (1.0 - salt[..., None]) + np.array([0.74, 0.71, 0.64], dtype=np.float32) * salt[..., None]
    crev_sh = np.clip((0.35 - nk_st) * 2.8, 0.0, 0.45)
    alb_stack *= (1.0 - crev_sh[..., None] * 0.50)
    mats["stack_rock"] = ec.make_gltf_pbr(
        "OO_StackRock", alb_stack, 0.76 + (1.0 - h_stack) * 0.18,
        ec._height_to_normal(h_stack, 6.2), normal_strength=1.32
    )

    # 4) Sun-Baked Maquis Grass / Cliff Lichen (used for perched pockets on sea-stacks)
    ng1 = ec._fbm(S, S, 8, 5, seed=741)
    ng2 = ec._fbm(S, S, 24, 4, seed=742)
    h_grass = ng1 * 0.52 + ng2 * 0.48
    alb_grass = ec._srgb_mix((0.19, 0.27, 0.11), (0.35, 0.42, 0.17), h_grass)
    mats["maquis_grass"] = ec.make_gltf_pbr(
        "OO_MaquisGrass", alb_grass, 0.88 + (1.0 - h_grass) * 0.09,
        ec._height_to_normal(h_grass, 3.6), normal_strength=0.95
    )

    # 5) Weathered Pale Coastal Limestone Boulders
    nb1 = ec._fbm(S, S, 6, 5, seed=751)
    nb2 = ec._fbm(S, S, 18, 3, seed=752)
    h_b = nb1 * 0.62 + nb2 * 0.38
    alb_b = ec._srgb_mix((0.46, 0.44, 0.40), (0.72, 0.69, 0.61), h_b)
    lich = np.clip((ec._fbm(S, S, 12, 3, seed=753) - 0.64) * 3.2, 0.0, 0.36)
    alb_b = alb_b * (1.0 - lich[..., None]) + np.array([0.48, 0.52, 0.32], dtype=np.float32) * lich[..., None]
    mats["boulder_limestone"] = ec.make_gltf_pbr(
        "OO_BoulderLimestone", alb_b, 0.78 + (1.0 - h_b) * 0.16,
        ec._height_to_normal(h_b, 5.0), normal_strength=1.18
    )

    # 6) Aegean Stone Pine Bark (fissured reddish-brown plated bark)
    npb1 = ec._fbm(S, S, 16, 4, seed=761, scale_y=0.16)
    npb2 = ec._fbm(S, S, 32, 3, seed=762, scale_y=0.28)
    h_bark = npb1 * 0.72 + npb2 * 0.28
    alb_bark = ec._srgb_mix((0.18, 0.12, 0.08), (0.44, 0.28, 0.18), h_bark)
    mats["pine_bark"] = ec.make_gltf_pbr(
        "OO_PineBark", alb_bark, 0.84 + (1.0 - h_bark) * 0.12,
        ec._height_to_normal(h_bark, 5.5), normal_strength=1.25
    )

    # 7) Umbrella Stone Pine Needles (rich deep evergreen canopy with sunlit tips)
    npn1 = ec._fbm(S, S, 10, 4, seed=771)
    npn2 = ec._fbm(S, S, 44, 3, seed=772)
    h_pn = npn1 * 0.45 + npn2 * 0.55
    alb_pn = ec._srgb_mix((0.08, 0.18, 0.07), (0.24, 0.38, 0.14), h_pn)
    mats["pine_needles"] = ec.make_gltf_pbr(
        "OO_PineNeedles", alb_pn, 0.78 + (1.0 - h_pn) * 0.16,
        ec._height_to_normal(h_pn, 4.6), normal_strength=1.10
    )

    # 8) Mediterranean Cypress Foliage (deep cool blue-emerald scale needles)
    ncf1 = ec._fbm(S, S, 14, 4, seed=781, scale_y=0.55)
    ncf2 = ec._fbm(S, S, 42, 3, seed=782)
    h_cf = ncf1 * 0.50 + ncf2 * 0.50
    alb_cf = ec._srgb_mix((0.06, 0.15, 0.09), (0.17, 0.29, 0.16), h_cf)
    mats["cypress_foliage"] = ec.make_gltf_pbr(
        "OO_CypressFoliage", alb_cf, 0.78 + (1.0 - h_cf) * 0.14,
        ec._height_to_normal(h_cf, 4.4), normal_strength=1.05
    )

    # 9) Coastal Maquis Shrubs (dusty silvery-olive Mediterranean garrigue)
    nms1 = ec._fbm(S, S, 16, 4, seed=791)
    nms2 = ec._fbm(S, S, 40, 3, seed=792)
    h_ms = nms1 * 0.50 + nms2 * 0.50
    alb_ms = ec._srgb_mix((0.16, 0.25, 0.12), (0.34, 0.41, 0.21), h_ms)
    mats["maquis_scrub"] = ec.make_gltf_pbr(
        "OO_MaquisScrub", alb_ms, 0.82 + (1.0 - h_ms) * 0.14,
        ec._height_to_normal(h_ms, 4.0), normal_strength=1.0
    )

    # 10) Dressed Ashlar Cut-Stone Masonry (lighthouse plinth, surrounds, steps, quoins)
    rows, cols = 6, 3
    ry = yy * rows
    row_idx = np.floor(ry).astype(np.int32)
    rx = xx * cols + (row_idx % 2) * 0.5
    col_idx = np.floor(rx).astype(np.int32) % cols
    fx = rx - np.floor(rx)
    fy = ry - np.floor(ry)
    mortar = ((fx < 0.032) | (fx > 0.968) | (fy < 0.055) | (fy > 0.945)).astype(np.float32)
    rng_b = np.random.default_rng(801)
    block_var = rng_b.uniform(-0.065, 0.065, (rows, cols)).astype(np.float32)
    bv = block_var[row_idx % rows, col_idx]
    ncs = ec._fbm(S, S, 12, 4, seed=802)
    h_cs = np.clip(0.65 + ncs * 0.25 + bv * 0.4 - mortar * 0.55, 0.0, 1.0)
    alb_cs = ec._srgb_mix((0.54, 0.51, 0.45), (0.74, 0.70, 0.61), np.clip(ncs + bv, 0.0, 1.0))
    alb_cs = alb_cs * (1.0 - mortar[..., None]) + np.array([0.36, 0.34, 0.30], dtype=np.float32) * mortar[..., None]
    mats["cut_stone"] = ec.make_gltf_pbr(
        "OO_CutStone", alb_cs, 0.76 + (1.0 - ncs) * 0.14 + mortar * 0.08,
        ec._height_to_normal(h_cs, 4.6), normal_strength=1.15
    )

    # 11) Sea-Weathered Stone Jetty Masonry
    alb_ps = ec._srgb_mix((0.36, 0.36, 0.32), (0.58, 0.55, 0.48), np.clip(ncs + bv, 0.0, 1.0))
    alb_ps = alb_ps * (1.0 - mortar[..., None]) + np.array([0.21, 0.24, 0.18], dtype=np.float32) * mortar[..., None]
    damp_p = np.clip((ec._fbm(S, S, 8, 3, seed=805, scale_y=0.35) - 0.52) * 2.5, 0.0, 0.45)
    alb_ps = alb_ps * (1.0 - damp_p[..., None]) + np.array([0.20, 0.24, 0.16], dtype=np.float32) * damp_p[..., None]
    mats["pier_stone"] = ec.make_gltf_pbr(
        "OO_PierStone", alb_ps, 0.64 + (1.0 - ncs) * 0.20,
        ec._height_to_normal(h_cs, 5.0), normal_strength=1.20
    )

    # 12) Authentic Aegean Lime-Whitewashed Stucco Plaster (warm textured mineral plaster)
    nw1 = ec._fbm(S, S, 8, 4, seed=811)
    nw2 = ec._fbm(S, S, 24, 3, seed=812)
    nws = ec._fbm(S, S, 12, 3, seed=813, scale_y=0.22)
    h_ww = nw1 * 0.55 + nw2 * 0.45
    alb_ww = ec._srgb_mix((0.80, 0.79, 0.74), (0.94, 0.92, 0.88), h_ww)
    streak = np.clip((nws - 0.60) * 2.2, 0.0, 0.24)
    alb_ww = alb_ww * (1.0 - streak[..., None]) + np.array([0.66, 0.63, 0.57], dtype=np.float32) * streak[..., None]
    mats["whitewash"] = ec.make_gltf_pbr(
        "OO_Whitewash", alb_ww, 0.78 + (1.0 - h_ww) * 0.14,
        ec._height_to_normal(h_ww, 2.4), normal_strength=0.72
    )

    # 13) Maritime Crimson-Red Painted Masonry Band
    alb_cr = ec._srgb_mix((0.58, 0.10, 0.09), (0.77, 0.16, 0.13), h_ww)
    alb_cr = alb_cr * (1.0 - streak[..., None] * 0.7) + np.array([0.46, 0.12, 0.10], dtype=np.float32) * (streak[..., None] * 0.7)
    mats["crimson_band"] = ec.make_gltf_pbr(
        "OO_CrimsonBand", alb_cr, 0.56 + (1.0 - h_ww) * 0.18,
        ec._height_to_normal(h_ww, 2.4), normal_strength=0.70
    )

    # 14) Traditional Mediterranean Terracotta Barrel Roof Tiles
    t_cols, t_rows = 10, 6
    barrel = np.sin((xx * t_cols) * math.pi) ** 2
    row_saw = (yy * t_rows) % 1.0
    lap = (row_saw < 0.10).astype(np.float32)
    ntr = ec._fbm(S, S, 10, 4, seed=821)
    rng_tc = np.random.default_rng(822)
    tc_var = rng_tc.uniform(-0.08, 0.08, (t_rows, t_cols)).astype(np.float32)
    tcv = tc_var[(yy * t_rows).astype(np.int32) % t_rows, (xx * t_cols).astype(np.int32) % t_cols]
    h_tc = np.clip(barrel * 0.62 + row_saw * 0.24 + ntr * 0.14 - lap * 0.32, 0.0, 1.0)
    alb_tc = ec._srgb_mix((0.50, 0.21, 0.12), (0.74, 0.35, 0.19), np.clip(0.45 + barrel * 0.35 + ntr * 0.20 + tcv, 0.0, 1.0))
    alb_tc *= (1.0 - lap[..., None] * 0.34)
    mats["terracotta_roof"] = ec.make_gltf_pbr(
        "OO_TerracottaRoof", alb_tc, 0.72 + (1.0 - barrel) * 0.18,
        ec._height_to_normal(h_tc, 5.4), normal_strength=1.25
    )

    # 15) Weathered Verdigris-Copper Cupola Patina
    nvc1 = ec._fbm(S, S, 8, 4, seed=831)
    nvc2 = ec._fbm(S, S, 18, 3, seed=832, scale_y=0.25)
    ox = np.clip(nvc1 * 0.6 + nvc2 * 0.4, 0.0, 1.0)
    alb_vc = ec._srgb_mix((0.15, 0.32, 0.27), (0.33, 0.62, 0.53), ox)
    bronze_peek = np.clip((0.36 - ox) * 3.0, 0.0, 0.65)
    alb_vc = alb_vc * (1.0 - bronze_peek[..., None]) + np.array([0.24, 0.19, 0.14], dtype=np.float32) * bronze_peek[..., None]
    mats["verdigris_copper"] = ec.make_gltf_pbr(
        "OO_VerdigrisCopper", alb_vc, 0.40 + ox * 0.30,
        ec._height_to_normal(nvc1 * 0.5 + nvc2 * 0.5, 2.2),
        metallic=0.58, normal_strength=0.70
    )

    # 16) Dark Marine Wrought Iron
    nwi = ec._fbm(S, S, 12, 3, seed=841)
    alb_wi = ec._srgb_mix((0.10, 0.12, 0.13), (0.20, 0.22, 0.24), nwi)
    mats["wrought_iron"] = ec.make_gltf_pbr(
        "OO_WroughtIron", alb_wi, 0.36 + (1.0 - nwi) * 0.20,
        ec._height_to_normal(nwi, 1.8), metallic=0.82, normal_strength=0.55
    )

    # 17) Weathered Marine Timber
    nwd = ec._fbm(S, S, 14, 4, seed=851, scale_y=0.14)
    plank = (np.abs((xx * 6.0) % 1.0 - 0.5) > 0.475).astype(np.float32)
    h_wd = np.clip(nwd * 0.78 + 0.18 - plank * 0.40, 0.0, 1.0)
    alb_wd = ec._srgb_mix((0.24, 0.17, 0.11), (0.44, 0.32, 0.21), nwd)
    alb_wd *= (1.0 - plank[..., None] * 0.38)
    mats["timber"] = ec.make_gltf_pbr(
        "OO_WeatheredTimber", alb_wd, 0.74 + (1.0 - nwd) * 0.16,
        ec._height_to_normal(h_wd, 3.6), normal_strength=0.95
    )

    # 18) Aegean Blue Louvered Wooden Shutters & Cottage Door
    slat = 0.5 + 0.5 * np.sin((yy * 22.0) * 2.0 * math.pi)
    nab = ec._fbm(S, S, 12, 3, seed=861)
    alb_ab = ec._srgb_mix((0.12, 0.30, 0.50), (0.22, 0.46, 0.68), nab * 0.55 + slat * 0.45)
    mats["aegean_blue"] = ec.make_gltf_pbr(
        "OO_AegeanBlueWood", alb_ab, 0.58 + (1.0 - slat) * 0.18,
        ec._height_to_normal(slat * 0.7 + nab * 0.3, 3.2), normal_strength=0.85
    )

    # 19) Maritime Polished Brass
    mats["brass"] = ec.make_gltf_pbr(
        "OO_BrassFresnel", base_color=(0.78, 0.60, 0.24, 1.0),
        metallic=0.90, roughness=0.24
    )

    # 20) Clear Slightly Sea-Tinted Lantern Room Glass
    mats["lantern_glass"] = ec.make_gltf_pbr(
        "OO_LanternGlass", base_color=(0.76, 0.90, 0.94, 0.22),
        metallic=0.08, roughness=0.04, coat=0.9,
        alpha_blend=True, double_sided=True
    )

    # 21) Luminous Golden Prismatic Fresnel Lens Glass
    mats["fresnel_glass"] = ec.make_gltf_pbr(
        "OO_FresnelGlass", base_color=(1.0, 0.94, 0.72, 1.0),
        metallic=0.05, roughness=0.08, coat=0.85,
        emission_color=(1.0, 0.88, 0.52, 1.0), emission_strength=5.5
    )

    # 22) Warm Glowing Lighthouse & Cottage Windows (LighthouseWin_*)
    mats["lighthouse_window"] = ec.make_gltf_pbr(
        "OO_LighthouseWindow", base_color=(0.95, 0.78, 0.42, 1.0),
        metallic=0.10, roughness=0.12,
        emission_color=(1.0, 0.82, 0.44, 1.0), emission_strength=3.6
    )

    # 23) Coiled Hemp Rope Accent
    nrp = ec._fbm(S, S, 20, 3, seed=871)
    alb_rp = ec._srgb_mix((0.46, 0.38, 0.25), (0.64, 0.55, 0.38), nrp)
    mats["hemp_rope"] = ec.make_gltf_pbr(
        "OO_HempRope", alb_rp, 0.88, ec._height_to_normal(nrp, 3.5), normal_strength=0.9
    )

    # Preview-only Mediterranean sea plane (NOT exported in any GLB)
    mats["_preview_sea"] = ec.make_gltf_pbr(
        "_PreviewMedSea", base_color=(0.04, 0.26, 0.40, 0.72),
        metallic=0.05, roughness=0.06, coat=0.85,
        alpha_blend=True, double_sided=True
    )
    return mats


# ---------------------------------------------------------------------------
# Reusable Architectural & Botanical BMesh Primitives
# ---------------------------------------------------------------------------
def bm_add_cylinder_pts(bm, p0_g, p1_g, r0, r1, segs=8, mat_idx=0, cap=True):
    """Appends a tapered cylinder connecting Godot p0_g -> p1_g into bm."""
    a, b = ec.g2b(p0_g), ec.g2b(p1_g)
    d = b - a
    length = d.length
    if length < 1e-4:
        return
    q = d.normalized().to_track_quat('Z', 'Y')
    m = Matrix.Translation((a + b) * 0.5) @ q.to_matrix().to_4x4()
    before_faces = set(bm.faces)
    bmesh.ops.create_cone(
        bm, cap_ends=cap, cap_tris=False, segments=segs,
        radius1=r0, radius2=r1, depth=length, matrix=m
    )
    for f in bm.faces:
        if f not in before_faces:
            f.material_index = mat_idx


def bm_add_box_local(bm, center_b, size_b, rot_mat3=None, mat_idx=0, bevel=0.0):
    """Appends a box in Blender coordinates into bm with optional bevel (safe against bevel vert removal)."""
    before_verts = set(bm.verts)
    before_faces = set(bm.faces)
    res = bmesh.ops.create_cube(bm, size=1.0)
    verts = res["verts"]
    bmesh.ops.scale(bm, vec=Vector(size_b), verts=verts)
    if bevel > 0.0005:
        vset = set(verts)
        edges = [e for e in bm.edges if e.verts[0] in vset and e.verts[1] in vset]
        bmesh.ops.bevel(bm, geom=edges, offset=bevel, segments=1,
                        affect='EDGES', clamp_overlap=True, profile=0.5)
    new_verts = [v for v in bm.verts if v not in before_verts]
    if rot_mat3 is not None:
        bmesh.ops.rotate(bm, matrix=rot_mat3, verts=new_verts)
    bmesh.ops.translate(bm, vec=Vector(center_b), verts=new_verts)
    for f in bm.faces:
        if f not in before_faces:
            f.material_index = mat_idx


def bm_add_sculpted_canopy_cluster(bm, center_b, rx, ry, rz, rng, mat_idx=1,
                                   flatten_bottom=0.45, u_segs=9, v_segs=5):
    """Appends a lush bumpy organic evergreen bough pillow (flattened underneath for umbrella pines)."""
    before_faces = set(bm.faces)
    res = bmesh.ops.create_uvsphere(bm, u_segments=u_segs, v_segments=v_segs, radius=1.0)
    verts = res["verts"]
    ph1, ph2, ph3 = rng.uniform(0, 6.28), rng.uniform(0, 6.28), rng.uniform(0, 6.28)
    for v in verts:
        p = v.co
        # Soft multi-frequency organic bough undulations
        bump = (1.0
                + 0.16 * math.sin(p.x * 3.4 + ph1) * math.cos(p.y * 3.0 + ph2)
                + 0.10 * math.sin(p.z * 4.2 + ph3)
                + 0.07 * math.cos((p.x - p.y) * 5.0 + ph2))
        vx = p.x * rx * bump
        vy = p.y * ry * bump
        vz = p.z * rz * bump
        if vz < 0.0:
            vz *= flatten_bottom
        v.co = center_b + Vector((vx, vy, vz))
    for f in bm.faces:
        if f not in before_faces:
            f.material_index = mat_idx


def bm_add_stone_pine(bm, base_g, scale, rng, bark_mat_idx=0, needle_mat_idx=1):
    """
    Sculpts an authentic Aegean Umbrella Stone Pine (Pinus pinea):
      - Curved/leaning reddish-brown trunk with flared root base sunk -0.65m into terrain
      - 3-4 forked crooked spreading upper limbs
      - 5-6 lush overlapping sculpted evergreen crown pillows forming a natural Mediterranean parasol!
    """
    bx, by, bz = ec.g2b(base_g)
    h = rng.uniform(6.2, 9.4) * scale
    r_base = rng.uniform(0.26, 0.36) * scale
    lean_ang = rng.uniform(0.0, math.tau)
    lean_amt = rng.uniform(0.35, 1.15) * scale

    fork_h = h * rng.uniform(0.55, 0.67)
    steps = 4
    segs = 6
    trunk_pts = []
    rings = []
    for k in range(steps + 1):
        t = k / steps
        zz = lerp(-0.65 * scale, fork_h, t)
        bend = math.sin(t * math.pi * 0.85) * lean_amt
        cx = bx + math.cos(lean_ang) * bend
        cy = by + math.sin(lean_ang) * bend
        r = lerp(r_base * 1.30, r_base * 0.56, t)
        ring = []
        for i in range(segs):
            a = (i / segs) * math.tau
            flute = 1.0 + 0.14 * (1.0 - t) * math.sin(a * 3.0 + lean_ang)
            ring.append(bm.verts.new((cx + math.cos(a) * r * flute,
                                      cy + math.sin(a) * r * flute,
                                      bz + zz)))
        rings.append(ring)
        trunk_pts.append(Vector((cx, cy, bz + zz)))

    for k in range(steps):
        for i in range(segs):
            j = (i + 1) % segs
            f = bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
            f.material_index = bark_mat_idx
    bm.faces.new(list(reversed(rings[0]))).material_index = bark_mat_idx
    bm.faces.new(rings[-1]).material_index = bark_mat_idx

    # Forked upper limbs spreading into broad umbrella parasol
    fork_origin = trunk_pts[-1] - Vector((0, 0, 0.18 * scale))
    n_limbs = rng.randint(3, 4)
    base_az = rng.uniform(0.0, math.tau)
    crown_r = rng.uniform(2.5, 3.5) * scale
    crown_top_z = bz + h

    for li in range(n_limbs):
        az = base_az + (li / n_limbs) * math.tau + rng.uniform(-0.30, 0.30)
        spread = crown_r * rng.uniform(0.58, 0.92)
        mid_z = lerp(fork_origin.z, crown_top_z - 0.55 * scale, 0.52)
        tip_z = crown_top_z - rng.uniform(0.35, 0.95) * scale
        p_mid = Vector((fork_origin.x + math.cos(az) * spread * 0.52,
                        fork_origin.y + math.sin(az) * spread * 0.52, mid_z))
        p_tip = Vector((fork_origin.x + math.cos(az) * spread,
                        fork_origin.y + math.sin(az) * spread, tip_z))
        for pa, pb, ra, rb in (
            (fork_origin, p_mid, r_base * 0.44, r_base * 0.30),
            (p_mid, p_tip, r_base * 0.30, r_base * 0.16),
        ):
            d = pb - pa
            if d.length > 0.05:
                before_f = set(bm.faces)
                q = d.normalized().to_track_quat('Z', 'Y')
                m = Matrix.Translation((pa + pb) * 0.5) @ q.to_matrix().to_4x4()
                bmesh.ops.create_cone(
                    bm, cap_ends=True, cap_tris=False, segments=5,
                    radius1=ra, radius2=rb, depth=d.length, matrix=m
                )
                for f in bm.faces:
                    if f not in before_f:
                        f.material_index = bark_mat_idx

        # Lush layered umbrella bough pad perched at limb tip
        pad_r = crown_r * rng.uniform(0.48, 0.66)
        pad_h = rng.uniform(0.88, 1.32) * scale
        bm_add_sculpted_canopy_cluster(
            bm, p_tip + Vector((0, 0, pad_h * 0.28)),
            pad_r, pad_r * rng.uniform(0.84, 1.15), pad_h,
            rng, mat_idx=needle_mat_idx, flatten_bottom=0.38, u_segs=8, v_segs=4
        )

    # Central sculpted crown dome uniting the umbrella canopy
    bm_add_sculpted_canopy_cluster(
        bm, Vector((fork_origin.x + math.cos(lean_ang) * 0.25 * scale,
                    fork_origin.y + math.sin(lean_ang) * 0.25 * scale,
                    crown_top_z + 0.15 * scale)),
        crown_r * 0.76, crown_r * 0.70, rng.uniform(1.10, 1.52) * scale,
        rng, mat_idx=needle_mat_idx, flatten_bottom=0.42, u_segs=9, v_segs=5
    )


def bm_add_cypress(bm, base_g, scale, rng, bark_mat_idx=0, foliage_mat_idx=2):
    """
    Sculpts a graceful, organic slender Mediterranean Cypress (Cupressus sempervirens):
      - Exposed dark bark stem base sunk -0.55m into slope
      - Continuous multi-ring organically fluted & tufted columnar flame silhouette
        (NOT stacked blocks and NOT a primitive cone!).
    """
    bx, by, bz = ec.g2b(base_g)
    h = rng.uniform(7.2, 11.2) * scale
    r_max = rng.uniform(0.88, 1.24) * scale
    lean_x = rng.uniform(-0.28, 0.28) * scale
    lean_y = rng.uniform(-0.28, 0.28) * scale
    ph = rng.uniform(0.0, math.tau)

    # Exposed bark trunk base
    before_f = set(bm.faces)
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=6,
        radius1=0.22 * scale, radius2=0.14 * scale, depth=1.85 * scale,
        matrix=Matrix.Translation((bx, by, bz + 0.36 * scale))
    )
    for f in bm.faces:
        if f not in before_f:
            f.material_index = bark_mat_idx

    # Continuous sculpted organic flame silhouette (11 elevation rings x 10 fluted angles)
    n_rings = 11
    segs = 10
    z0 = bz + 1.15 * scale
    z1 = bz + h
    rings = []
    for kr in range(n_rings):
        t = kr / (n_rings - 1)
        zz = lerp(z0, z1 - 0.35 * scale, t)
        # Classic graceful Italian/Aegean cypress flame profile
        if t < 0.16:
            prof = lerp(0.32, 0.96, smoothstep(0.0, 0.16, t))
        else:
            prof = ((1.0 - (t - 0.16) / 0.84) ** 0.72) * (0.98 + 0.12 * math.sin(t * 14.0 + ph))
        cx = bx + lean_x * (t ** 1.3)
        cy = by + lean_y * (t ** 1.3)
        ring = []
        for i in range(segs):
            a = (i / segs) * math.tau
            # Soft organic feathery branchlet tufts around the perimeter
            tuft = (1.0
                    + 0.18 * math.sin(a * 3.0 + t * 7.5 + ph)
                    + 0.12 * math.cos(a * 5.0 - t * 11.0 + ph * 1.4))
            rr = max(0.08 * scale, r_max * prof * tuft)
            ring.append(bm.verts.new((cx + math.cos(a) * rr, cy + math.sin(a) * rr, zz)))
        rings.append(ring)

    for kr in range(n_rings - 1):
        for i in range(segs):
            j = (i + 1) % segs
            f = bm.faces.new((rings[kr][i], rings[kr][j], rings[kr + 1][j], rings[kr + 1][i]))
            f.material_index = foliage_mat_idx
    bm.faces.new(list(reversed(rings[0]))).material_index = foliage_mat_idx
    tip_v = bm.verts.new((bx + lean_x, by + lean_y, z1))
    for i in range(segs):
        j = (i + 1) % segs
        bm.faces.new((rings[-1][i], rings[-1][j], tip_v)).material_index = foliage_mat_idx


def bm_add_maquis_shrub(bm, base_g, scale, rng, mat_idx=0):
    """Lush multi-lobed Mediterranean coastal maquis shrub cushion."""
    base_b = ec.g2b(base_g)
    n_lobes = rng.randint(2, 3)
    for li in range(n_lobes):
        ang = rng.uniform(0.0, math.tau)
        dist = rng.uniform(0.0, 0.65) * scale if li > 0 else 0.0
        rx = rng.uniform(0.68, 1.25) * scale
        ry = rng.uniform(0.62, 1.15) * scale
        rz = rng.uniform(0.48, 0.88) * scale
        c = base_b + Vector((math.cos(ang) * dist, math.sin(ang) * dist, rz * 0.32 - 0.14 * scale))
        bm_add_sculpted_canopy_cluster(
            bm, c, rx, ry, rz, rng, mat_idx=mat_idx, flatten_bottom=0.52, u_segs=7, v_segs=4
        )


def bm_add_coastal_boulder(bm, pos_g, radius, rng, mat_idx=0, squash=(1.0, 0.68, 0.92),
                           subdiv=2, rough=0.40):
    """Appends an angular stratified Mediterranean limestone boulder into bm."""
    before_faces = set(bm.faces)
    res = bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=radius)
    verts = res["verts"]
    waves = [
        (Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))).normalized(),
         rng.uniform(1.5, 4.0) / max(radius, 0.35), rng.uniform(0.0, math.tau))
        for _ in range(5)
    ]
    yaw = Matrix.Rotation(rng.uniform(0.0, math.tau), 3, 'Z')
    center_b = ec.g2b(pos_g)
    for v in verts:
        p = v.co.copy()
        disp = 0.0
        for d, freq, ph in waves:
            s = math.sin(p.dot(d) * freq + ph)
            ridge = 1.0 - abs(s) * 2.0
            disp += (s * 0.50 + ridge * 0.50) * (rough / len(waves)) * 1.55
        disp += math.sin(p.z * (4.0 / max(radius, 0.4))) * rough * 0.20
        v.co *= max(0.52, 1.0 + disp)
        v.co.x *= squash[0]
        v.co.y *= squash[2]
        v.co.z *= squash[1]
        if v.co.z < -radius * squash[1] * 0.45:
            v.co.z = -radius * squash[1] * 0.45 + (v.co.z + radius * squash[1] * 0.45) * 0.25
        v.co = center_b + (yaw @ v.co)
    for f in bm.faces:
        if f not in before_faces:
            f.material_index = mat_idx


# ---------------------------------------------------------------------------
# 1) Authentic Mediterranean Stone Lighthouse & Keeper's Cottage (~12k tris)
# ---------------------------------------------------------------------------
def build_lighthouse(mats, col):
    """
    Origin (0, 0, 0) sits right on Fener Adasi flat summit pad (y = +20.20 m).
      - Heavy octagonal cut-stone plinth extending -2.2m down into summit rock (NEVER floats!)
      - Tapered whitewashed masonry tower (r=2.35->1.65m, h=15.8m) w/ 2 crimson bands
      - Arched stone entrance portal facing SE w/ steps & stairwell slit windows (LighthouseWin_*)
      - Corbeled stone gallery balcony (r=2.28m) + ornate dark iron balustrade (y~17.4m)
      - Glazed cylindrical lantern room (y~17.4..20.2m) w/ helical mullions & verdigris dome
      - Rotating child LighthousePivot @ (0, 18.8, 0) housing Fresnel drum LighthouseLens
      - Attached whitewashed terracotta-roofed Keeper's Cottage cleanly nestled on SW side
        with Aegean-blue louvered shutters, chimney & warm-lit LighthouseWin_* windows!
    """
    root = add_empty_local("LighthouseRoot", (0.0, 0.0, 0.0), col, size=0.8)

    # --- A. Heavy Octagonal Cut-Stone Plinth (-2.2m .. +1.96m) ---
    bm_plinth = bmesh.new()
    m_fnd = Matrix.Translation((0.0, 0.0, -0.925)) @ Matrix.Rotation(math.pi / 8.0, 4, 'Z')
    bmesh.ops.create_cone(bm_plinth, cap_ends=True, cap_tris=False, segments=8,
                          radius1=3.70, radius2=3.35, depth=2.55, matrix=m_fnd)
    m_pod = Matrix.Translation((0.0, 0.0, 0.95)) @ Matrix.Rotation(math.pi / 8.0, 4, 'Z')
    bmesh.ops.create_cone(bm_plinth, cap_ends=True, cap_tris=False, segments=8,
                          radius1=3.24, radius2=3.06, depth=1.22, matrix=m_pod)
    m_cap = Matrix.Translation((0.0, 0.0, 1.64)) @ Matrix.Rotation(math.pi / 8.0, 4, 'Z')
    bmesh.ops.create_cone(bm_plinth, cap_ends=True, cap_tris=False, segments=8,
                          radius1=3.18, radius2=2.92, depth=0.26, matrix=m_cap)
    bmesh.ops.create_cone(bm_plinth, cap_ends=True, cap_tris=False, segments=28,
                          radius1=2.55, radius2=2.40, depth=0.30,
                          matrix=Matrix.Translation((0.0, 0.0, 1.82)))
    finalize_local("LighthousePlinth", bm_plinth, mats["cut_stone"], col, parent=root,
                   smooth=True, smooth_angle_deg=28.0, uv_scale=0.45)

    # --- B. Arched Entrance Portal & Stone Steps (facing SE toward cove/pier: yaw=+50 deg) ---
    portal_root = add_empty_local("EntrancePortal", (0.0, 0.0, 0.0), col, parent=root,
                                  rot_deg_g=(0.0, 50.0, 0.0), size=0.3)
    add_box_local("PortalJambL", (0.42, 2.35, 0.92), (-0.64, 1.82, 2.66), mats["cut_stone"], col,
                  parent=portal_root, bevel=0.025, uv_scale=0.5)
    add_box_local("PortalJambR", (0.42, 2.35, 0.92), (0.64, 1.82, 2.66), mats["cut_stone"], col,
                  parent=portal_root, bevel=0.025, uv_scale=0.5)
    add_box_local("PortalLintel", (1.82, 0.56, 1.02), (0.0, 3.16, 2.68), mats["cut_stone"], col,
                  parent=portal_root, bevel=0.03, uv_scale=0.5)
    add_box_local("PortalKeystone", (0.34, 0.44, 0.24), (0.0, 3.24, 3.14), mats["cut_stone"], col,
                  parent=portal_root, bevel=0.02, uv_scale=0.6)
    add_box_local("PortalPediment", (2.02, 0.22, 1.14), (0.0, 3.52, 2.70), mats["cut_stone"], col,
                  parent=portal_root, bevel=0.025, uv_scale=0.5)

    # Recessed wooden door + wrought-iron strap hinges + glowing fanlight
    add_box_local("EntranceDoorWood", (0.96, 2.02, 0.16), (0.0, 1.66, 2.86), mats["timber"], col,
                  parent=portal_root, uv_scale=0.7)
    for hy in (1.15, 2.15):
        add_box_local(f"DoorHinge_{hy:.2f}", (0.66, 0.08, 0.04), (-0.12, hy, 2.95),
                      mats["wrought_iron"], col, parent=portal_root, uv_scale=1.0)
    add_cyl_local("DoorRingHandle", 0.07, 0.07, 0.04, (0.32, 1.56, 2.97), mats["wrought_iron"],
                  col, parent=portal_root, rot_deg_g=(90, 0, 0), segs=10)
    add_box_local("LighthouseWin_Portal", (0.86, 0.34, 0.10), (0.0, 2.82, 2.92),
                  mats["lighthouse_window"], col, parent=portal_root, uv_scale=1.0)

    # 4 Broad Cut-Stone Entrance Steps descending from threshold to summit pad
    for si in range(4):
        step_y_top = 0.68 - si * 0.22
        step_h = step_y_top + 0.50
        step_z = 3.18 + si * 0.38
        step_w = 1.92 + si * 0.22
        add_box_local(f"PortalStep_{si+1}", (step_w, step_h, 0.42),
                      (0.0, step_y_top - step_h * 0.5, step_z),
                      mats["cut_stone"], col, parent=portal_root, bevel=0.02, uv_scale=0.5)
    for sx in (-1.05, 1.05):
        add_box_local(f"PortalCheek_{'L' if sx < 0 else 'R'}", (0.28, 1.25, 1.55),
                      (sx, 0.42, 3.65), mats["cut_stone"], col, parent=portal_root, bevel=0.02, uv_scale=0.5)

    # --- C. Tapered Masonry Tower (y = +1.60 .. +17.40 m, r = 2.35 -> 1.65 m) ---
    bm_tower = bmesh.new()
    segs_t = 28
    y_bot, y_top = 1.60, 17.40
    r_bot, r_top = 2.35, 1.65
    y_levels = [1.60, 3.25, 4.90, 6.50, 8.10, 9.75, 11.40, 12.95, 14.50, 16.05, 16.85, 17.40]
    seg_mats = [0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 0]  # 0=whitewash, 1=crimson_band
    t_rings = []
    for yl in y_levels:
        tt = (yl - y_bot) / (y_top - y_bot)
        rr = lerp(r_bot, r_top, tt)
        if yl >= 16.85:
            rr += smoothstep(16.85, 17.40, yl) * 0.14
        ring = []
        for i in range(segs_t):
            a = (i / segs_t) * math.tau
            ring.append(bm_tower.verts.new((math.cos(a) * rr, math.sin(a) * rr, yl)))
        t_rings.append(ring)

    for k in range(len(y_levels) - 1):
        mi = seg_mats[k]
        for i in range(segs_t):
            j = (i + 1) % segs_t
            bm_tower.faces.new((t_rings[k][i], t_rings[k][j], t_rings[k + 1][j], t_rings[k + 1][i])).material_index = mi
    bm_tower.faces.new(list(reversed(t_rings[0]))).material_index = 0
    bm_tower.faces.new(t_rings[-1]).material_index = 0

    # Raised cut-stone trim courses at crimson/white transitions
    for ry in (4.90, 8.10, 11.40, 14.50):
        tt = (ry - y_bot) / (y_top - y_bot)
        rr = lerp(r_bot, r_top, tt) + 0.045
        before_f = set(bm_tower.faces)
        bmesh.ops.create_cone(
            bm_tower, cap_ends=True, cap_tris=False, segments=segs_t,
            radius1=rr, radius2=rr, depth=0.11, matrix=Matrix.Translation((0.0, 0.0, ry))
        )
        for f in bm_tower.faces:
            if f not in before_f:
                f.material_index = 2

    finalize_multimat_local("LighthouseTower", bm_tower,
                            [mats["whitewash"], mats["crimson_band"], mats["cut_stone"]],
                            col, parent=root, smooth=True, smooth_angle_deg=44.0, uv_scale=0.35)

    # --- D. Spiraling Recessed Stairwell Slit Windows (LighthouseWin_Tower_01..04) ---
    win_specs = [
        (4.25, 10.0),
        (7.55, 88.0),
        (10.85, 165.0),
        (14.10, -45.0),
    ]
    for idx, (wy, wang_deg) in enumerate(win_specs, start=1):
        tt = (wy - y_bot) / (y_top - y_bot)
        rr = lerp(r_bot, r_top, tt)
        w_holder = add_empty_local(f"TowerWinFrame_{idx:02d}", (0.0, wy, 0.0), col, parent=root,
                                   rot_deg_g=(0.0, wang_deg, 0.0), size=0.15)
        add_box_local(f"TowerWinSurround_{idx:02d}", (0.64, 1.24, 0.24), (0.0, 0.0, rr - 0.03),
                      mats["cut_stone"], col, parent=w_holder, bevel=0.015, uv_scale=0.7)
        add_box_local(f"TowerWinSill_{idx:02d}", (0.78, 0.12, 0.34), (0.0, -0.62, rr + 0.02),
                      mats["cut_stone"], col, parent=w_holder, uv_scale=0.7)
        add_box_local(f"LighthouseWin_Tower_{idx:02d}", (0.42, 0.98, 0.08), (0.0, 0.0, rr + 0.065),
                      mats["lighthouse_window"], col, parent=w_holder, uv_scale=1.0)
        add_box_local(f"TowerWinMullionV_{idx:02d}", (0.04, 1.00, 0.05), (0.0, 0.0, rr + 0.10),
                      mats["wrought_iron"], col, parent=w_holder, uv_scale=1.0)
        add_box_local(f"TowerWinMullionH_{idx:02d}", (0.44, 0.04, 0.05), (0.0, 0.12, rr + 0.10),
                      mats["wrought_iron"], col, parent=w_holder, uv_scale=1.0)

    # --- E. Corbeled Stone Gallery Balcony (y ~ 16.6..17.52m, r=2.28m) + Ornate Iron Balustrade ---
    bm_gal = bmesh.new()
    bmesh.ops.create_cone(bm_gal, cap_ends=True, cap_tris=False, segments=28,
                          radius1=1.74, radius2=2.22, depth=0.30,
                          matrix=Matrix.Translation((0.0, 0.0, 17.16)))
    bmesh.ops.create_cone(bm_gal, cap_ends=True, cap_tris=False, segments=28,
                          radius1=2.28, radius2=2.30, depth=0.24,
                          matrix=Matrix.Translation((0.0, 0.0, 17.42)))
    n_corb = 16
    for ci in range(n_corb):
        a = (ci / n_corb) * math.tau
        rm = Matrix.Rotation(a, 3, 'Z')
        bm_add_box_local(bm_gal, Vector((math.cos(a) * 1.94, math.sin(a) * 1.94, 17.06)),
                         (0.56, 0.22, 0.34), rot_mat3=rm, mat_idx=0, bevel=0.015)
        bm_add_box_local(bm_gal, Vector((math.cos(a) * 1.79, math.sin(a) * 1.79, 16.78)),
                         (0.36, 0.18, 0.32), rot_mat3=rm, mat_idx=0, bevel=0.015)
    finalize_local("LighthouseGalleryStone", bm_gal, mats["cut_stone"], col, parent=root,
                   smooth=True, smooth_angle_deg=34.0, uv_scale=0.5)

    # Ornate Dark Wrought-Iron Gallery Balustrade Railing (r = 2.20m, y = 17.54..18.58m)
    bm_rail = bmesh.new()
    r_rail = 2.20
    for rz, r_tube in ((18.56, 0.042), (18.06, 0.024), (17.60, 0.028)):
        n_maj, n_min = 28, 6
        trings = []
        for i in range(n_maj):
            a = (i / n_maj) * math.tau
            ca, sa = math.cos(a), math.sin(a)
            ring = []
            for j in range(n_min):
                b = (j / n_min) * math.tau
                rr = r_rail + r_tube * math.cos(b)
                ring.append(bm_rail.verts.new((ca * rr, sa * rr, rz + r_tube * math.sin(b))))
            trings.append(ring)
        for i in range(n_maj):
            in_ = (i + 1) % n_maj
            for j in range(n_min):
                jn = (j + 1) % n_min
                bm_rail.faces.new((trings[i][j], trings[in_][j], trings[in_][jn], trings[i][jn]))

    n_bal = 28
    for bi in range(n_bal):
        a = (bi / n_bal) * math.tau
        px, py = math.cos(a) * r_rail, math.sin(a) * r_rail
        is_post = (bi % 4 == 0)
        rad_b = 0.036 if is_post else 0.017
        h_b = 1.06 if is_post else 0.96
        bmesh.ops.create_cone(bm_rail, cap_ends=True, segments=6,
                              radius1=rad_b, radius2=rad_b, depth=h_b,
                              matrix=Matrix.Translation((px, py, 17.52 + h_b * 0.5)))
        if is_post:
            bmesh.ops.create_icosphere(bm_rail, subdivisions=1, radius=0.068,
                                       matrix=Matrix.Translation((px, py, 18.63)))
    finalize_local("LighthouseBalustrade", bm_rail, mats["wrought_iron"], col, parent=root,
                   smooth=True, smooth_angle_deg=44.0, uv_scale=1.2)

    # --- F. Glazed Cylindrical Lantern Room (y = 17.48 .. 20.20 m) ---
    bm_lan_iron = bmesh.new()
    bmesh.ops.create_cone(bm_lan_iron, cap_ends=True, cap_tris=False, segments=24,
                          radius1=1.56, radius2=1.54, depth=0.52,
                          matrix=Matrix.Translation((0.0, 0.0, 17.74)))
    bmesh.ops.create_cone(bm_lan_iron, cap_ends=True, cap_tris=False, segments=24,
                          radius1=1.60, radius2=1.58, depth=0.10,
                          matrix=Matrix.Translation((0.0, 0.0, 18.00)))
    bmesh.ops.create_cone(bm_lan_iron, cap_ends=True, cap_tris=False, segments=24,
                          radius1=1.58, radius2=1.70, depth=0.32,
                          matrix=Matrix.Translation((0.0, 0.0, 19.98)))
    r_mul = 1.50
    y_g0, y_g1 = 17.98, 19.86
    n_mull = 12
    for mi in range(n_mull):
        a0 = (mi / n_mull) * math.tau
        a1 = ((mi + 1) / n_mull) * math.tau
        bm_add_cylinder_pts(bm_lan_iron, (math.cos(a0) * r_mul, y_g0, math.sin(a0) * r_mul),
                            (math.cos(a0) * r_mul, y_g1, math.sin(a0) * r_mul), 0.028, 0.028, segs=6)
        bm_add_cylinder_pts(bm_lan_iron, (math.cos(a0) * r_mul, y_g0, math.sin(a0) * r_mul),
                            (math.cos(a1) * r_mul, y_g1, math.sin(a1) * r_mul), 0.018, 0.018, segs=5)
    for gi in range(8):
        a = (gi / 8.0) * math.tau
        bm_add_cylinder_pts(bm_lan_iron, (math.cos(a) * 1.62, 20.06, math.sin(a) * 1.62),
                            (math.cos(a) * 1.88, 20.00, math.sin(a) * 1.88), 0.044, 0.026, segs=6)
    finalize_local("LighthouseLanternFrame", bm_lan_iron, mats["wrought_iron"], col, parent=root,
                   smooth=True, smooth_angle_deg=38.0, uv_scale=1.0)

    add_cyl_local("LighthouseLanternGlass", 1.47, 1.47, 1.84, (0.0, 18.92, 0.0),
                  mats["lantern_glass"], col, parent=root, segs=24, cap_ends=False, uv_scale=0.6)

    # --- G. Weathered Verdigris-Copper Cupola Dome, Ventilator Ball, Spire & Weathervane ---
    bm_dome = bmesh.new()
    segs_d = 24
    rings_d = 9
    r_dome = 1.58
    y_dome_base = 20.12
    dome_h = 1.56
    d_rings = []
    for kr in range(rings_d):
        phi = (kr / rings_d) * (math.pi * 0.48)
        rr = r_dome * math.cos(phi)
        zz = y_dome_base + dome_h * math.sin(phi)
        ring = []
        for i in range(segs_d):
            a = (i / segs_d) * math.tau
            seam = 1.032 if (i % 2 == 0 and kr < rings_d - 1) else 1.0
            ring.append(bm_dome.verts.new((math.cos(a) * rr * seam, math.sin(a) * rr * seam, zz)))
        d_rings.append(ring)
    apex_v = bm_dome.verts.new((0.0, 0.0, y_dome_base + dome_h + 0.05))
    for kr in range(rings_d - 1):
        for i in range(segs_d):
            j = (i + 1) % segs_d
            bm_dome.faces.new((d_rings[kr][i], d_rings[kr][j], d_rings[kr + 1][j], d_rings[kr + 1][i]))
    for i in range(segs_d):
        j = (i + 1) % segs_d
        bm_dome.faces.new((d_rings[-1][i], d_rings[-1][j], apex_v))
    bm_dome.faces.new(list(reversed(d_rings[0])))
    finalize_local("LighthouseCupolaDome", bm_dome, mats["verdigris_copper"], col, parent=root,
                   smooth=True, smooth_angle_deg=44.0, uv_scale=0.5)

    bm_fin = bmesh.new()
    bmesh.ops.create_cone(bm_fin, cap_ends=True, segments=14, radius1=0.28, radius2=0.20,
                          depth=0.26, matrix=Matrix.Translation((0.0, 0.0, 21.74)))
    bmesh.ops.create_uvsphere(bm_fin, u_segments=14, v_segments=8, radius=0.28,
                              matrix=Matrix.Translation((0.0, 0.0, 22.08)))
    bmesh.ops.create_cone(bm_fin, cap_ends=True, segments=8, radius1=0.065, radius2=0.015,
                          depth=1.65, matrix=Matrix.Translation((0.0, 0.0, 23.14)))
    bm_add_cylinder_pts(bm_fin, (-0.68, 22.95, 0.0), (0.68, 22.95, 0.0), 0.018, 0.018, segs=6)
    bm_add_cylinder_pts(bm_fin, (0.0, 22.95, -0.68), (0.0, 22.95, 0.68), 0.018, 0.018, segs=6)
    for cx, cz in ((-0.72, 0.0), (0.72, 0.0), (0.0, -0.72), (0.0, 0.72)):
        bmesh.ops.create_icosphere(bm_fin, subdivisions=1, radius=0.048,
                                   matrix=Matrix.Translation(ec.g2b((cx, 22.95, cz))))
    bm_add_cylinder_pts(bm_fin, (-0.75, 23.38, -0.35), (0.75, 23.38, 0.35), 0.022, 0.016, segs=6)
    rm_v = Matrix.Rotation(math.atan2(0.35, 0.75), 3, 'Z')
    bm_add_box_local(bm_fin, ec.g2b((-0.62, 23.38, -0.29)), (0.34, 0.02, 0.24), rot_mat3=rm_v)
    finalize_local("LighthouseSpireWeathervane", bm_fin, mats["brass"], col, parent=root,
                   smooth=True, smooth_angle_deg=38.0, uv_scale=1.5)

    # --- H. Separate Rotating Node `LighthousePivot` @ (0.0, 18.8, 0.0) with `LighthouseLens` ---
    pivot = add_empty_local("LighthousePivot", (0.0, 18.80, 0.0), col, parent=root, size=0.4)

    # 1) Glowing Prismatic Glass Fresnel Lens Drum (`LighthouseLens`)
    bm_lens = bmesh.new()
    bmesh.ops.create_uvsphere(bm_lens, u_segments=14, v_segments=8, radius=0.34)
    for ry, r_ring, h_ring in (
        (-0.46, 0.56, 0.14),
        (-0.24, 0.66, 0.16),
        (0.00, 0.72, 0.20),
        (0.24, 0.66, 0.16),
        (0.46, 0.56, 0.14),
    ):
        bmesh.ops.create_cone(
            bm_lens, cap_ends=True, cap_tris=False, segments=18,
            radius1=r_ring, radius2=r_ring * 0.96, depth=h_ring,
            matrix=Matrix.Translation((0.0, 0.0, ry))
        )
    for sign_y in (-1.0, 1.0):
        for r_be, off_y, thk in ((0.44, 0.68, 0.08), (0.30, 0.74, 0.08), (0.16, 0.79, 0.07)):
            m_be = Matrix.Translation((0.0, sign_y * off_y, 0.0)) @ Matrix.Rotation(math.pi * 0.5, 4, 'X')
            bmesh.ops.create_cone(
                bm_lens, cap_ends=True, cap_tris=False, segments=14,
                radius1=r_be, radius2=r_be * 0.92, depth=thk, matrix=m_be
            )
    finalize_local("LighthouseLens", bm_lens, mats["fresnel_glass"], col, parent=pivot,
                   smooth=True, smooth_angle_deg=38.0, uv_scale=1.2)

    # 2) Ornate Brass Optical Drum Frame & Rotation Pedestal (`LighthouseLensBrassFrame`)
    bm_lf = bmesh.new()
    for ry in (-0.56, 0.56):
        bmesh.ops.create_cone(bm_lf, cap_ends=True, segments=18, radius1=0.62, radius2=0.62,
                              depth=0.07, matrix=Matrix.Translation((0.0, 0.0, ry)))
    for ri in range(8):
        a = (ri / 8.0) * math.tau + math.pi / 8.0
        bm_add_cylinder_pts(bm_lf, (math.cos(a) * 0.62, -0.56, math.sin(a) * 0.62),
                            (math.cos(a) * 0.62, 0.56, math.sin(a) * 0.62), 0.025, 0.025, segs=6)
    for sign_y in (-1.0, 1.0):
        n_m, n_s = 14, 6
        r_maj, r_min = 0.45, 0.032
        brings = []
        for i in range(n_m):
            a = (i / n_m) * math.tau
            ca, sa = math.cos(a), math.sin(a)
            ring = []
            for j in range(n_s):
                b = (j / n_s) * math.tau
                rr = r_maj + r_min * math.cos(b)
                ring.append(bm_lf.verts.new((ca * rr, sign_y * (0.71 + r_min * math.sin(b)), sa * rr)))
            brings.append(ring)
        for i in range(n_m):
            in_ = (i + 1) % n_m
            for j in range(n_s):
                jn = (j + 1) % n_s
                bm_lf.faces.new((brings[i][j], brings[in_][j], brings[in_][jn], brings[i][jn]))
    bmesh.ops.create_cone(bm_lf, cap_ends=True, segments=14, radius1=0.52, radius2=0.38,
                          depth=0.45, matrix=Matrix.Translation((0.0, 0.0, -0.78)))
    finalize_local("LighthouseLensBrassFrame", bm_lf, mats["brass"], col, parent=pivot,
                   smooth=True, smooth_angle_deg=38.0, uv_scale=1.5)

    # --- I. Attached Whitewashed Lighthouse Keeper's Cottage (cleanly nestled on SW side!) ---
    # At (-4.55, 0.0, +3.10) with rot_y = +32 deg:
    #   - Front facade (+Z) faces SSE (+0.53, +0.85) toward bay & camera
    #   - Right gable (+X) stops at 6 cm outside tower cylinder, joined via cozy stone vestibule!
    cot = add_empty_local("KeepersCottage", (-4.55, 0.0, 3.10), col, parent=root,
                          rot_deg_g=(0.0, 32.0, 0.0), size=0.4)

    cw, ch, cd = 5.60, 3.40, 4.40
    # 1) Cut-stone foundation skirt descending to y = -2.2m (matches plinth -> NEVER floats!)
    add_box_local("CottageFoundation", (cw + 0.28, 2.75, cd + 0.28), (0.0, -0.825, 0.0),
                  mats["cut_stone"], col, parent=cot, bevel=0.03, uv_scale=0.45)
    # 2) Whitewashed stucco main walls (y = +0.45 .. +3.55 m)
    add_box_local("CottageWalls", (cw, ch - 0.30, cd), (0.0, 2.00, 0.0),
                  mats["whitewash"], col, parent=cot, bevel=0.025, uv_scale=0.35)
    # 3) Vaulted whitewashed connecting vestibule linking cottage +X gable cleanly into octagonal plinth
    add_box_local("CottageLinkWall", (1.85, 2.95, 2.30), (3.30, 1.78, -0.25),
                  mats["whitewash"], col, parent=cot, uv_scale=0.35)
    add_box_local("CottageLinkFoundation", (2.05, 2.75, 2.52), (3.30, -0.825, -0.25),
                  mats["cut_stone"], col, parent=cot, uv_scale=0.45)
    add_box_local("CottageLinkRoof", (1.95, 0.26, 2.66), (3.30, 3.34, -0.25),
                  mats["terracotta_roof"], col, parent=cot, uv_scale=0.45)

    # 4) Decorative cut-stone corner quoins on all 4 cottage corners
    bm_quoin = bmesh.new()
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            for qi in range(6):
                qy = 0.72 + qi * 0.46
                q_long = 0.44 if (qi % 2 == 0) else 0.28
                q_short = 0.28 if (qi % 2 == 0) else 0.44
                cb = ec.g2b((sx * (cw * 0.5 - q_long * 0.42), qy, sz * (cd * 0.5 - q_short * 0.42)))
                bm_add_box_local(bm_quoin, cb, (q_long, q_short, 0.36), bevel=0.0)
    finalize_local("CottageCornerQuoins", bm_quoin, mats["cut_stone"], col, parent=cot,
                   smooth=False, uv_scale=0.6)

    # 5) Triangular Whitewashed Gable Walls + Pitched Terracotta Barrel-Tile Roof
    ridge_h = 1.66
    eave_y = 3.50
    overhang_x = 0.24  # keeps right roof eave cleanly outside tower cylinder
    overhang_z = 0.42

    bm_gable = bmesh.new()
    hx = cw * 0.5
    hz = cd * 0.5
    for sx in (-1.0, 1.0):
        x0 = sx * hx
        x1 = sx * (hx - 0.22)
        v00 = bm_gable.verts.new(ec.g2b((x0, eave_y - 0.05, -hz)))
        v01 = bm_gable.verts.new(ec.g2b((x0, eave_y - 0.05, hz)))
        v02 = bm_gable.verts.new(ec.g2b((x0, eave_y + ridge_h, 0.0)))
        v10 = bm_gable.verts.new(ec.g2b((x1, eave_y - 0.05, -hz)))
        v11 = bm_gable.verts.new(ec.g2b((x1, eave_y - 0.05, hz)))
        v12 = bm_gable.verts.new(ec.g2b((x1, eave_y + ridge_h, 0.0)))
        bm_gable.faces.new((v00, v01, v02))
        bm_gable.faces.new((v11, v10, v12))
        bm_gable.faces.new((v00, v10, v12, v02))
        bm_gable.faces.new((v01, v02, v12, v11))
        bm_gable.faces.new((v00, v01, v11, v10))
    finalize_local("CottageGables", bm_gable, mats["whitewash"], col, parent=cot,
                   smooth=False, uv_scale=0.35)

    slope_run = hz + overhang_z
    slope_rise = ridge_h + 0.14
    slope_len = math.hypot(slope_run, slope_rise)
    slope_ang_deg = math.degrees(math.atan2(slope_rise, slope_run))
    roof_w = cw + overhang_x * 2.0
    roof_thk = 0.20

    add_box_local("CottageRoofSlopeS", (roof_w, roof_thk, slope_len),
                  (0.0, eave_y + ridge_h * 0.5 + 0.04, slope_run * 0.5),
                  mats["terracotta_roof"], col, parent=cot,
                  rot_deg_g=(slope_ang_deg, 0.0, 0.0), bevel=0.015, uv_scale=0.45)
    add_box_local("CottageRoofSlopeN", (roof_w, roof_thk, slope_len),
                  (0.0, eave_y + ridge_h * 0.5 + 0.04, -slope_run * 0.5),
                  mats["terracotta_roof"], col, parent=cot,
                  rot_deg_g=(-slope_ang_deg, 0.0, 0.0), bevel=0.015, uv_scale=0.45)
    add_cyl_local("CottageRoofRidgeCap", 0.17, 0.17, roof_w + 0.08,
                  (0.0, eave_y + ridge_h + 0.14, 0.0),
                  mats["terracotta_roof"], col, parent=cot,
                  rot_deg_g=(0.0, 0.0, 90.0), segs=10, uv_scale=0.6)

    bm_raf = bmesh.new()
    for sz in (-1.0, 1.0):
        for ri in range(9):
            rx = lerp(-cw * 0.46, cw * 0.46, ri / 8.0)
            bm_add_cylinder_pts(bm_raf, (rx, eave_y + 0.04, sz * (hz - 0.05)),
                                (rx, eave_y - 0.16, sz * (hz + overhang_z - 0.04)), 0.055, 0.050, segs=6)
    finalize_local("CottageEavesRafters", bm_raf, mats["timber"], col, parent=cot,
                   smooth=False, uv_scale=0.8)

    # 6) Whitewashed Stone Chimney Stack with Terracotta Flue Pots
    add_box_local("CottageChimneyBody", (0.78, 1.95, 0.78), (-1.55, 5.05, -0.95),
                  mats["whitewash"], col, parent=cot, bevel=0.02, uv_scale=0.45)
    add_box_local("CottageChimneyCrown", (0.94, 0.18, 0.94), (-1.55, 6.04, -0.95),
                  mats["cut_stone"], col, parent=cot, uv_scale=0.6)
    for px in (-0.18, 0.18):
        add_cyl_local(f"CottageChimneyPot_{px:.2f}", 0.13, 0.10, 0.44,
                      (-1.55 + px, 6.32, -0.95), mats["terracotta_roof"], col, parent=cot, segs=10)

    # 7) Warm-Lit Shuttered Cottage Windows (LighthouseWin_Cottage_01..04)
    cottage_wins = [
        ("01", (-1.65, 2.05, cd * 0.5), 0.0, 1.08, 1.18),     # Front SSE Left
        ("02", (1.65, 2.05, cd * 0.5), 0.0, 1.08, 1.18),      # Front SSE Right
        ("03", (-cw * 0.5, 2.05, 0.0), -90.0, 1.04, 1.18),    # SW Gable End
        ("04", (-0.85, 2.05, -cd * 0.5), 180.0, 1.04, 1.18),  # Rear NNW Wall
    ]
    for wid, wpos, wyaw, ww, wh in cottage_wins:
        wh_node = add_empty_local(f"CottageWinGroup_{wid}", wpos, col, parent=cot,
                                  rot_deg_g=(0.0, wyaw, 0.0), size=0.12)
        add_box_local(f"CotWinFrame_{wid}", (ww + 0.20, wh + 0.20, 0.14), (0.0, 0.0, 0.02),
                      mats["cut_stone"], col, parent=wh_node, uv_scale=0.7)
        add_box_local(f"CotWinSill_{wid}", (ww + 0.34, 0.11, 0.24), (0.0, -wh * 0.5 - 0.10, 0.08),
                      mats["cut_stone"], col, parent=wh_node, uv_scale=0.7)
        add_box_local(f"LighthouseWin_Cottage_{wid}", (ww - 0.06, wh - 0.06, 0.06), (0.0, 0.0, 0.08),
                      mats["lighthouse_window"], col, parent=wh_node, uv_scale=1.0)
        add_box_local(f"CotWinMuntinV_{wid}", (0.05, wh - 0.04, 0.04), (0.0, 0.0, 0.115),
                      mats["whitewash"], col, parent=wh_node, uv_scale=1.0)
        add_box_local(f"CotWinMuntinH_{wid}", (ww - 0.04, 0.05, 0.04), (0.0, 0.08, 0.115),
                      mats["whitewash"], col, parent=wh_node, uv_scale=1.0)
        sh_w = ww * 0.46
        add_box_local(f"CotShutterL_{wid}", (sh_w, wh, 0.06), (-ww * 0.5 - sh_w * 0.52, 0.0, 0.11),
                      mats["aegean_blue"], col, parent=wh_node, rot_deg_g=(0.0, 14.0, 0.0), uv_scale=0.9)
        add_box_local(f"CotShutterR_{wid}", (sh_w, wh, 0.06), (ww * 0.5 + sh_w * 0.52, 0.0, 0.11),
                      mats["aegean_blue"], col, parent=wh_node, rot_deg_g=(0.0, -14.0, 0.0), uv_scale=0.9)

    # 8) Cottage Front Door, Stone Porch Steps & Terracotta Awning Hood
    add_box_local("CottageDoorFrame", (1.28, 2.24, 0.18), (0.0, 1.56, cd * 0.5 + 0.02),
                  mats["cut_stone"], col, parent=cot, uv_scale=0.6)
    add_box_local("CottageDoorPanel", (1.02, 2.06, 0.10), (0.0, 1.50, cd * 0.5 + 0.08),
                  mats["aegean_blue"], col, parent=cot, uv_scale=0.7)
    add_box_local("CottageDoorAwning", (1.58, 0.14, 0.88), (0.0, 2.86, cd * 0.5 + 0.40),
                  mats["terracotta_roof"], col, parent=cot, rot_deg_g=(24.0, 0.0, 0.0), uv_scale=0.6)
    for si in range(3):
        sy_top = 0.54 - si * 0.20
        sh = sy_top + 0.50
        add_box_local(f"CottageStep_{si+1}", (1.46 + si * 0.16, sh, 0.36),
                      (0.0, sy_top - sh * 0.5, cd * 0.5 + 0.24 + si * 0.32),
                      mats["cut_stone"], col, parent=cot, uv_scale=0.5)

    return root


# ---------------------------------------------------------------------------
# 2) Sculpted Mediterranean Islands (Smooth Vectorized Biome-Blended PBR Maps!)
# ---------------------------------------------------------------------------
def _island_lobe_np(ang, seed, island_id):
    ph = float(seed) * 0.173
    lobe = np.sin(ang * 3.0 + ph) * 0.11 + np.cos(ang * 5.0 - ph * 1.3) * 0.06
    if island_id == "island_main":
        da = np.arctan2(np.sin(ang - 0.67), np.cos(ang - 0.67))
        lobe = lobe - 0.16 * np.exp(-(da * da) / 0.14)
    elif island_id == "island_north":
        # Natural rocky headland on NW/SW while carving open blue sea bay right beneath the SSW sea-arch!
        da = np.arctan2(np.sin(ang - 2.30), np.cos(ang - 2.30))
        lobe = lobe + 0.10 * np.exp(-(da * da) / 0.18)
        da_arch = np.arctan2(np.sin(ang - 1.82), np.cos(ang - 1.82))
        lobe = lobe - 0.16 * np.exp(-(da_arch * da_arch) / 0.12)
        da2 = np.arctan2(np.sin(ang - 0.55), np.cos(ang - 0.55))
        lobe = lobe - 0.12 * np.exp(-(da2 * da2) / 0.15)
    elif island_id == "island_west":
        da = np.arctan2(np.sin(ang - 2.42), np.cos(ang - 2.42))
        lobe = lobe + 0.20 * np.exp(-(da * da) / 0.36)
        da2 = np.arctan2(np.sin(ang + 0.35), np.cos(ang + 0.35))
        lobe = lobe - 0.14 * np.exp(-(da2 * da2) / 0.18)
    return np.clip(lobe, -0.32, 0.35)


def eval_island_height_np(lx, lz, cfg):
    """Vectorized terrain height evaluator (works on numpy arrays AND scalars)."""
    rad = float(cfg["radius"])
    peak = float(cfg["peak"])
    seed = int(cfg["seed"])
    iid = cfg["id"]

    r = np.hypot(lx, lz)
    ang = np.arctan2(lz, lx)
    ph = float(seed) * 0.173

    edge_w = smoothstep_np(0.14, 0.52, r / rad)
    lobe = _island_lobe_np(ang, seed, iid) * edge_w
    r_eff = r / np.maximum(0.55, 1.0 + lobe)
    u = np.clip(r_eff / rad, 0.0, 1.52)

    exp_p = 1.18 if iid != "island_north" else 0.96
    h_above = peak * (np.maximum(0.0, np.cos(np.minimum(u, 1.0) * (math.pi * 0.5))) ** exp_p)
    st = np.clip((u - 1.0) / 0.48, 0.0, 1.0)
    h_below = -24.0 * (st * st * (3.0 - 2.0 * st))
    h = np.where(u <= 1.0, h_above, h_below)

    # Organic geological ridge contours
    ridge1 = np.sin(lx * 0.095 + ph) * np.cos(lz * 0.105 - ph) * 1.65
    ridge2 = np.sin((lx * 0.18 - lz * 0.15) + ph * 1.7) * 0.78
    ridge3 = (1.0 - np.abs(np.sin((lx * 0.07 + lz * 0.08) + ph * 0.6)) * 2.0) * 0.85
    mid_mask = smoothstep_np(0.12, 0.40, r / rad) * (1.0 - smoothstep_np(0.86, 1.24, u))
    h = h + (ridge1 + ridge2 + ridge3) * mid_mask

    if iid == "island_main":
        cove_d2 = (lx - 39.0) ** 2 + (lz - 31.0) ** 2
        h = h - np.where(cove_d2 < 1200.0, 6.4 * np.exp(-cove_d2 / 290.0), 0.0)
        da_nw = np.arctan2(np.sin(ang + 2.35), np.cos(ang + 2.35))
        nw_w = np.exp(-(da_nw * da_nw) / 1.15) * smoothstep_np(0.42, 0.78, u) * (1.0 - smoothstep_np(0.88, 1.02, u))
        h = h + nw_w * 4.4
        # Flat graded summit plateau (r <= 8.8m -> exact 20.20 m for lighthouse + SW cottage!)
        pad_blend = 1.0 - smoothstep_np(8.8, 14.8, r)
        h = h * (1.0 - pad_blend) + MAIN_ISLAND_SUMMIT_Y * pad_blend

    elif iid == "island_north":
        da_beach = np.arctan2(np.sin(ang - 0.55), np.cos(ang - 0.55))
        beach_w = np.exp(-(da_beach * da_beach) / 0.28)
        u_b = np.clip((u - 0.55) / 0.57, 0.0, 1.0)
        h = h - beach_w * 3.8 * np.sin(u_b * math.pi) * ((u > 0.55) & (u < 1.12))
        cliff_w = (1.0 - beach_w) * smoothstep_np(0.32, 0.72, u) * (1.0 - smoothstep_np(0.86, 1.03, u))
        h = h + cliff_w * 3.2
        h = np.minimum(h, peak + 0.6)

    elif iid == "island_west":
        d2_sh = (lx + 25.0) ** 2 + (lz - 22.0) ** 2
        sh_h = np.where(d2_sh < 2600.0,
                        19.8 * np.exp(-d2_sh / 760.0) + ridge2 * 0.55 * smoothstep_np(4.0, 18.0, np.sqrt(d2_sh)),
                        -999.0)
        h = np.maximum(h, sh_h)
        terr_mask = smoothstep_np(4.5, 6.5, h) * (1.0 - smoothstep_np(17.5, 20.0, h))
        terr = np.sin(h * 1.45) * 0.34 * smoothstep_np(0.20, 0.65, u) * (1.0 - smoothstep_np(0.75, 0.96, u))
        h = h + terr * terr_mask
        cove_w_d2 = (lx - 48.0) ** 2 + (lz + 22.0) ** 2
        h = h - np.where(cove_w_d2 < 1450.0, 5.6 * np.exp(-cove_w_d2 / 360.0), 0.0)
        da_w = np.arctan2(np.sin(ang - 3.0), np.cos(ang - 3.0))
        w_cliff = np.exp(-(da_w * da_w) / 0.85) * smoothstep_np(0.48, 0.82, u) * (1.0 - smoothstep_np(0.90, 1.04, u))
        h = h + w_cliff * 4.8

    return h


def eval_island_height(lx, lz, cfg):
    return float(eval_island_height_np(np.float32(lx), np.float32(lz), cfg))


def _island_lobe(ang, seed, island_id):
    return float(_island_lobe_np(np.float32(ang), seed, island_id))


def bake_island_terrain_material(cfg, max_extent):
    """
    Synthesizes a seamless 1024x1024 top-down biome-blended PBR texture set (Albedo + ORM + Normal)
    per island! Eliminates ALL blocky face-boundary stair-steps while staying 100% glTF-2.0-native!
      - Smooth organic transitions between:
          1) Wet dark coastal tidal rock + algae/barnacle collar (y < +0.8m)
          2) Warm golden rippled Mediterranean cove beach sand (sheltered coves + low slopes)
          3) Mottled warm cream/ochre weathered limestone cliffs (steep slopes)
          4) Sun-baked olive-sage maquis hillside grass & dry golden thyme (y > +2.8m)
          5) Subtle stone-gravel lighthouse courtyard & winding footpath on Fener Adasi!
    """
    S = 1024
    iid = cfg["id"]
    seed = int(cfg["seed"])

    # UV (u, v) in [0, 1] maps to Godot (lx, lz) in [-max_extent, +max_extent]
    # Note: _save_and_load_img flips row 0 to bottom (v=0), so row idx 0 -> v=1 -> lz=+max_extent!
    u_lin = np.linspace(-max_extent, max_extent, S, dtype=np.float32)
    v_lin = np.linspace(max_extent, -max_extent, S, dtype=np.float32)
    gx, gz = np.meshgrid(u_lin, v_lin)

    hy = eval_island_height_np(gx, gz, cfg)
    eps = 0.85
    hl = eval_island_height_np(gx - eps, gz, cfg)
    hr = eval_island_height_np(gx + eps, gz, cfg)
    hd = eval_island_height_np(gx, gz - eps, cfg)
    hu = eval_island_height_np(gx, gz + eps, cfg)
    nx = hl - hr
    ny_raw = np.full_like(hy, 2.0 * eps)
    nz = hd - hu
    inv_l = 1.0 / np.sqrt(nx * nx + ny_raw * ny_raw + nz * nz + 1e-8)
    ny = ny_raw * inv_l  # upward slope cosine in [0..1]

    # Rich multi-scale organic detail noises (crisp rock grit, grass tufts & coastal micro-detail!)
    n_macro = ec._fbm(S, S, 8, 5, seed=seed + 101)
    n_med = ec._fbm(S, S, 28, 4, seed=seed + 102)
    n_fine = ec._fbm(S, S, 84, 3, seed=seed + 103)
    n_micro = ec._fbm(S, S, 168, 2, seed=seed + 104)
    n_break = (n_macro - 0.5) * 2.0  # [-1, +1] for organic biome edge feathering!

    # Biome 1: Wet Dark Tidal Rock & Algae/Barnacle Collar
    h_wet = n_med * 0.45 + n_fine * 0.35 + n_micro * 0.20
    alb_wet = ec._srgb_mix((0.11, 0.12, 0.11), (0.30, 0.30, 0.26), h_wet)
    alg = np.clip((n_macro - 0.48) * 2.5, 0.0, 0.58)
    alb_wet = alb_wet * (1.0 - alg[..., None]) + np.array([0.12, 0.21, 0.09], dtype=np.float32) * alg[..., None]
    rgh_wet = 0.32 + (1.0 - h_wet) * 0.22

    # Biome 2: Warm Golden Aegean Cove Sand (rippled beach sand with fine coastal pebbles)
    ripple = 0.5 + 0.5 * np.sin((gx * 0.90 + gz * 0.70 + n_med * 2.4) * 1.8)
    h_sand = ripple * 0.34 + n_med * 0.28 + n_fine * 0.24 + n_micro * 0.14
    alb_sand = ec._srgb_mix((0.64, 0.55, 0.38), (0.88, 0.79, 0.58), h_sand)
    peb_s = np.clip((n_micro - 0.70) * 4.5, 0.0, 0.45)
    alb_sand = alb_sand * (1.0 - peb_s[..., None]) + np.array([0.46, 0.42, 0.33], dtype=np.float32) * peb_s[..., None]
    rgh_sand = 0.85 + (1.0 - h_sand) * 0.11

    # Biome 3: Weathered Mottled Mediterranean Limestone Cliff (rich craggy rock relief & strata!)
    strata_soft = 0.5 + 0.5 * np.sin(hy * 1.05 + n_macro * 5.2 + n_med * 1.8)
    h_rock = n_macro * 0.24 + n_med * 0.30 + n_fine * 0.26 + n_micro * 0.10 + strata_soft * 0.10
    alb_rock = ec._srgb_mix((0.39, 0.36, 0.31), (0.76, 0.72, 0.62), h_rock)
    ochre = np.clip((n_macro - 0.46) * 2.4, 0.0, 0.52)
    alb_rock = alb_rock * (1.0 - ochre[..., None]) + np.array([0.65, 0.52, 0.36], dtype=np.float32) * ochre[..., None]
    crag_sh = np.clip((0.40 - n_fine) * 2.6, 0.0, 0.45)
    alb_rock *= (1.0 - crag_sh[..., None] * 0.42)
    rgh_rock = 0.78 + (1.0 - h_rock) * 0.16

    # Biome 4: Sun-Baked Olive-Sage Maquis Grass, Rosemary Garrigue & Dry Thyme
    h_gr = n_med * 0.38 + n_fine * 0.38 + n_micro * 0.24
    alb_gr = ec._srgb_mix((0.17, 0.27, 0.09), (0.37, 0.45, 0.17), h_gr)
    thyme = np.clip((n_macro - 0.52) * 2.6, 0.0, 0.60)
    alb_gr = alb_gr * (1.0 - thyme[..., None]) + np.array([0.49, 0.44, 0.25], dtype=np.float32) * thyme[..., None]
    soil_fleck = np.clip((n_micro - 0.68) * 4.2, 0.0, 0.42)
    alb_gr = alb_gr * (1.0 - soil_fleck[..., None]) + np.array([0.62, 0.57, 0.46], dtype=np.float32) * soil_fleck[..., None]
    rgh_gr = 0.89 + (1.0 - h_gr) * 0.08

    # Smooth Sheltered Cove Mask (for wide golden beaches in sheltered coves)
    ang = np.arctan2(gz, gx)
    if iid == "island_main":
        da = np.abs(np.arctan2(np.sin(ang - 0.67), np.cos(ang - 0.67)))
        cove_w = 1.0 - smoothstep_np(0.32, 0.72, da)
    elif iid == "island_north":
        da = np.abs(np.arctan2(np.sin(ang - 0.55), np.cos(ang - 0.55)))
        cove_w = 1.0 - smoothstep_np(0.24, 0.56, da)
    else:
        da = np.abs(np.arctan2(np.sin(ang + 0.35), np.cos(ang + 0.35)))
        cove_w = 1.0 - smoothstep_np(0.26, 0.60, da)

    hy_p = hy + n_break * 0.90 + (n_med - 0.5) * 0.45
    ny_p = ny + n_break * 0.045 + (n_med - 0.5) * 0.025

    alb = alb_wet.copy()
    rgh = rgh_wet.copy()
    h_detail = h_wet.copy()

    # 1) Blend golden cove beach sand along gentle shorelines & inside sheltered coves
    beach_lo = np.where(cove_w > 0.25, -4.5, -0.8)
    beach_hi = np.where(cove_w > 0.25, 4.2, 2.0)
    w_beach_elev = smoothstep_np(beach_lo, beach_lo + 1.8, hy_p) * (1.0 - smoothstep_np(beach_hi - 1.2, beach_hi, hy_p))
    w_beach_slope = smoothstep_np(0.72, 0.87, ny_p)
    w_beach = np.clip(w_beach_elev * (0.28 + 0.72 * cove_w) * w_beach_slope, 0.0, 1.0)
    alb = alb * (1.0 - w_beach[..., None]) + alb_sand * w_beach[..., None]
    rgh = rgh * (1.0 - w_beach) + rgh_sand * w_beach
    h_detail = h_detail * (1.0 - w_beach) + h_sand * w_beach

    # 2) Blend rugged coastal limestone cliff rock above tidal splash line (y > +0.8m)
    w_dry_rock = smoothstep_np(0.55, 2.00, hy_p) * (1.0 - w_beach * 0.88)
    alb = alb * (1.0 - w_dry_rock[..., None]) + alb_rock * w_dry_rock[..., None]
    rgh = rgh * (1.0 - w_dry_rock) + rgh_rock * w_dry_rock
    h_detail = h_detail * (1.0 - w_dry_rock) + h_rock * w_dry_rock

    # 3) Blend lush sun-baked Mediterranean olive maquis grass onto hillside slopes (y > +2.2m)
    slope_thresh = 0.71 if iid != "island_north" else 0.74
    w_grass = smoothstep_np(2.0, 4.4, hy_p) * smoothstep_np(slope_thresh - 0.08, slope_thresh + 0.08, ny_p)
    alb = alb * (1.0 - w_grass[..., None]) + alb_gr * w_grass[..., None]
    rgh = rgh * (1.0 - w_grass) + rgh_gr * w_grass
    h_detail = h_detail * (1.0 - w_grass) + h_gr * w_grass

    # 4) Fener Adasi special touches: warm limestone courtyard + winding hillside stone trail to SE jetty!
    if iid == "island_main":
        r_xy = np.hypot(gx, gz)
        w_yard = (1.0 - smoothstep_np(6.8, 9.2, r_xy + n_break * 0.8)) * smoothstep_np(18.0, 19.6, hy)
        alb_yard = ec._srgb_mix((0.58, 0.54, 0.45), (0.76, 0.71, 0.59), n_fine * 0.6 + n_micro * 0.4)
        alb = alb * (1.0 - w_yard[..., None]) + alb_yard * w_yard[..., None]
        rgh = rgh * (1.0 - w_yard) + 0.86 * w_yard

        # Winding dusty limestone footpath from SE stone jetty steps (+27, +22) up to lighthouse entrance (+5, +4)
        t_path = np.clip(((gx - 5.0) * 22.0 + (gz - 4.0) * 18.0) / (22.0 ** 2 + 18.0 ** 2), 0.0, 1.0)
        px_curve = 5.0 + t_path * 22.0 + np.sin(t_path * math.pi * 2.0) * 3.8
        pz_curve = 4.0 + t_path * 18.0 - np.sin(t_path * math.pi * 2.0) * 3.0
        d_path = np.hypot(gx - px_curve, gz - pz_curve)
        w_path = (1.0 - smoothstep_np(0.85, 2.05, d_path + n_med * 0.45)) * smoothstep_np(1.8, 3.0, hy) * (1.0 - w_yard)
        alb = alb * (1.0 - w_path[..., None] * 0.78) + alb_yard * (w_path[..., None] * 0.78)

    nrm = ec._height_to_normal(h_detail, 5.8)
    return ec.make_gltf_pbr(
        f"OO_Terrain_{iid}", alb, rgh, nrm, normal_strength=1.22
    )


def build_island_terrain_mesh(cfg, col, parent):
    """
    Creates a smooth contour-following polar terrain mesh extending from peak down to y=-24m,
    using our baked seamless 1024x1024 biome-blended PBR terrain material (ZERO stair-steps!).
    """
    rad = cfg["radius"]
    iid = cfg["id"]
    seed = cfg["seed"]
    n_ang = cfg.get("n_ang", 72)

    if iid == "island_main":
        u_rings = [
            0.00, 0.06, 0.12, 0.17, 0.22, 0.29, 0.37, 0.45, 0.53, 0.61,
            0.68, 0.75, 0.81, 0.86, 0.90, 0.94, 0.975, 1.01, 1.05, 1.11,
            1.18, 1.27, 1.37, 1.48
        ]
    elif iid == "island_north":
        u_rings = [
            0.00, 0.09, 0.18, 0.28, 0.38, 0.48, 0.58, 0.67, 0.75, 0.82,
            0.88, 0.93, 0.975, 1.02, 1.08, 1.16, 1.26, 1.37, 1.48
        ]
    else:
        u_rings = [
            0.00, 0.06, 0.13, 0.21, 0.29, 0.37, 0.45, 0.53, 0.61, 0.68,
            0.75, 0.81, 0.86, 0.905, 0.945, 0.985, 1.025, 1.08, 1.15,
            1.24, 1.35, 1.48
        ]

    # Compute exact max horizontal extent for top-down UV mapping
    max_extent = rad * 1.48 * 1.38 + 2.0
    terrain_mat = bake_island_terrain_material(cfg, max_extent)

    bm = bmesh.new()
    hy_c = eval_island_height(0.0, 0.0, cfg)
    v_center = bm.verts.new(ec.g2b((0.0, hy_c, 0.0)))

    rings = []
    for ur in u_rings[1:]:
        ring = []
        edge_w = smoothstep(0.14, 0.52, ur)
        for ia in range(n_ang):
            ang = (ia / n_ang) * math.tau
            lobe = _island_lobe(ang, seed, iid) * edge_w
            rr = ur * rad * max(0.55, 1.0 + lobe)
            lx = math.cos(ang) * rr
            lz = math.sin(ang) * rr
            hy = eval_island_height(lx, lz, cfg)
            if ur >= 1.47:
                hy = min(hy, -24.0)
            ring.append(bm.verts.new(ec.g2b((lx, hy, lz))))
        rings.append(ring)

    for ia in range(n_ang):
        ian = (ia + 1) % n_ang
        bm.faces.new((v_center, rings[0][ian], rings[0][ia]))
    for ir in range(len(rings) - 1):
        r0, r1 = rings[ir], rings[ir + 1]
        for ia in range(n_ang):
            ian = (ia + 1) % n_ang
            bm.faces.new((r0[ia], r0[ian], r1[ian], r1[ia]))

    # Assign exact top-down planar UVs matching bake_island_terrain_material!
    # Blender co = (lx, -lz, hy):
    #   u = (lx + max_extent) / (2 * max_extent)
    #   v = (lz + max_extent) / (2 * max_extent) = (-co.y + max_extent) / (2 * max_extent)
    # Wait: in _save_and_load_img, arr[::-1] puts row 0 (lz=+max_extent) at image TOP (v=1.0),
    # and last row (lz=-max_extent) at image BOTTOM (v=0.0)!
    # So v = (lz + max_extent) / (2 * max_extent) matches 100%!
    uv_layer = bm.loops.layers.uv.verify()
    inv_span = 1.0 / (2.0 * max_extent)
    for f in bm.faces:
        for loop in f.loops:
            co = loop.vert.co
            lx = co.x
            lz = -co.y
            uu = clamp((lx + max_extent) * inv_span, 0.001, 0.999)
            vv = clamp((lz + max_extent) * inv_span, 0.001, 0.999)
            loop[uv_layer].uv = (uu, vv)

    return finalize_local(
        f"Terrain_{iid}", bm, terrain_mat, col, parent=parent,
        smooth=True, smooth_angle_deg=65.0, auto_uv=False, ensure_upward=True
    )


def build_island_cliff_outcrops(cfg, mats, col, parent):
    """Adds sculpted 3D protruding limestone cliff crags along steep exposed flanks."""
    iid = cfg["id"]
    rad = cfg["radius"]
    rng = random.Random(cfg["seed"] + 911)
    bm = bmesh.new()

    if iid == "island_main":
        angles = [-2.9, -2.55, -2.15, -1.75, -1.35, -0.95, 2.75, 2.35, 1.95, 0.14, 1.22]
        r_fracs = [0.68, 0.78, 0.62, 0.76, 0.65, 0.74, 0.72, 0.64, 0.78, 0.80, 0.80]
    elif iid == "island_north":
        angles = [-2.8, -2.1, -1.4, -0.7, 0.0, 2.6, 1.45]
        r_fracs = [0.68, 0.72, 0.64, 0.72, 0.70, 0.74, 0.70]
    else:
        angles = [-3.0, -2.6, -2.1, -1.6, -1.1, 2.8, 2.3, 1.7, 1.1, 0.55, -2.4, 2.0]
        r_fracs = [0.76, 0.65, 0.74, 0.68, 0.76, 0.80, 0.68, 0.72, 0.74, 0.72, 0.52, 0.56]

    for ang, rf in zip(angles, r_fracs):
        lobe = _island_lobe(ang, cfg["seed"], iid)
        rr = rf * rad * (1.0 + lobe)
        lx, lz = math.cos(ang) * rr, math.sin(ang) * rr
        hy = eval_island_height(lx, lz, cfg)
        if hy < 1.2:
            continue
        crag_r = rng.uniform(3.6, 6.2) * (rad / 52.0)
        bm_add_coastal_boulder(
            bm, (lx, hy - crag_r * 0.28, lz), crag_r, rng, mat_idx=0,
            squash=(rng.uniform(1.1, 1.5), rng.uniform(0.85, 1.32), rng.uniform(0.75, 1.1)),
            subdiv=2, rough=0.44
        )
    if len(bm.verts) > 0:
        finalize_local(f"CliffOutcrops_{iid}", bm, mats["limestone_cliff"], col, parent=parent,
                       smooth=True, smooth_angle_deg=34.0, uv_scale=0.11)
    else:
        bm.free()


def build_island_flora_and_boulders(cfg, mats, col, parent):
    """Populates realistic Aegean umbrella stone pines, Mediterranean cypresses, maquis shrubs & boulders."""
    iid = cfg["id"]
    rad = cfg["radius"]
    rng = random.Random(cfg["seed"] * 17 + 42)

    bm_trees = bmesh.new()   # mat 0=pine_bark, 1=pine_needles, 2=cypress_foliage
    bm_scrub = bmesh.new()   # mat 0=maquis_scrub
    bm_bould = bmesh.new()   # mat 0=boulder_limestone
    placed_trees = []

    def can_place_tree(lx, lz, min_sep=4.2):
        r = math.hypot(lx, lz)
        if iid == "island_main":
            if r < 12.2:
                return False
            # Keep SE sandy cove & stone jetty + footpath approach open
            if lx > 16.0 and lz > 11.0:
                return False
        elif iid == "island_north":
            if lx < -4.0 and lz > 18.0:
                return False
        elif iid == "island_west":
            if lx > 34.0 and -36.0 < lz < -4.0:
                return False
        for px, pz in placed_trees:
            if (lx - px) ** 2 + (lz - pz) ** 2 < min_sep * min_sep:
                return False
        return True

    def sample_slope(lx, lz):
        eps = 1.2
        hx = eval_island_height(lx + eps, lz, cfg) - eval_island_height(lx - eps, lz, cfg)
        hz = eval_island_height(lx, lz + eps, cfg) - eval_island_height(lx, lz - eps, cfg)
        return Vector((-hx, 2.0 * eps, -hz)).normalized().y

    # 1) Aegean Umbrella Stone Pines
    p_count = 0
    for _ in range(cfg["pines"] * 18):
        if p_count >= cfg["pines"]:
            break
        ang = rng.uniform(0.0, math.tau)
        lobe = _island_lobe(ang, cfg["seed"], iid)
        r_min = 12.4 if iid == "island_main" else 3.2
        rr = rng.uniform(r_min, rad * 0.78 * (1.0 + lobe))
        lx, lz = math.cos(ang) * rr, math.sin(ang) * rr
        hy = eval_island_height(lx, lz, cfg)
        if hy < 3.8 or sample_slope(lx, lz) < 0.70 or not can_place_tree(lx, lz, 4.5):
            continue
        bm_add_stone_pine(bm_trees, (lx, hy, lz), rng.uniform(0.85, 1.35), rng, 0, 1)
        placed_trees.append((lx, lz))
        p_count += 1

    # 2) Slender Mediterranean Cypresses
    c_count = 0
    for _ in range(cfg["cypress"] * 20):
        if c_count >= cfg["cypress"]:
            break
        ang = rng.uniform(0.0, math.tau)
        lobe = _island_lobe(ang, cfg["seed"], iid)
        r_min = 11.8 if iid == "island_main" else 2.5
        rr = rng.uniform(r_min, rad * 0.74 * (1.0 + lobe))
        lx, lz = math.cos(ang) * rr, math.sin(ang) * rr
        hy = eval_island_height(lx, lz, cfg)
        if hy < 4.2 or sample_slope(lx, lz) < 0.68 or not can_place_tree(lx, lz, 3.6):
            continue
        bm_add_cypress(bm_trees, (lx, hy, lz), rng.uniform(0.86, 1.32), rng, 0, 2)
        placed_trees.append((lx, lz))
        c_count += 1

    # 3) Coastal Maquis Shrub Clusters
    s_count = 0
    for _ in range(cfg["scrub"] * 12):
        if s_count >= cfg["scrub"]:
            break
        ang = rng.uniform(0.0, math.tau)
        lobe = _island_lobe(ang, cfg["seed"], iid)
        r_min = 9.4 if iid == "island_main" else 3.0
        rr = rng.uniform(r_min, rad * 0.88 * (1.0 + lobe))
        lx, lz = math.cos(ang) * rr, math.sin(ang) * rr
        hy = eval_island_height(lx, lz, cfg)
        if hy < 2.2 or sample_slope(lx, lz) < 0.62:
            continue
        if iid == "island_main" and lx > 22.0 and lz > 16.0:
            continue
        bm_add_maquis_shrub(bm_scrub, (lx, hy, lz), rng.uniform(0.85, 1.60), rng, 0)
        s_count += 1

    # 4) Weathered Coastal Limestone Boulders
    b_count = 0
    for _ in range(cfg["boulders"] * 10):
        if b_count >= cfg["boulders"]:
            break
        ang = rng.uniform(0.0, math.tau)
        lobe = _island_lobe(ang, cfg["seed"], iid)
        rr = rng.uniform(rad * 0.78, rad * 1.04) * (1.0 + lobe)
        lx, lz = math.cos(ang) * rr, math.sin(ang) * rr
        if iid == "island_main" and (lx - 38.2) ** 2 + (lz - 32.2) ** 2 < 160.0:
            continue
        hy = eval_island_height(lx, lz, cfg)
        if hy < -1.8 or hy > 9.5:
            continue
        br = rng.uniform(1.4, 3.6)
        bm_add_coastal_boulder(
            bm_bould, (lx, hy - br * 0.18, lz), br, rng, 0,
            squash=(rng.uniform(0.85, 1.35), rng.uniform(0.55, 0.92), rng.uniform(0.85, 1.25)),
            subdiv=2, rough=0.38
        )
        b_count += 1

    # Smooth foliage normals cleanly (85 deg) so canopies look lush & soft, NOT faceted!
    if len(bm_trees.verts) > 0:
        finalize_multimat_local(
            f"FloraTrees_{iid}", bm_trees,
            [mats["pine_bark"], mats["pine_needles"], mats["cypress_foliage"]],
            col, parent=parent, smooth=True, smooth_angle_deg=85.0, uv_scale=0.55
        )
    else:
        bm_trees.free()

    if len(bm_scrub.verts) > 0:
        finalize_local(
            f"FloraScrub_{iid}", bm_scrub, mats["maquis_scrub"], col, parent=parent,
            smooth=True, smooth_angle_deg=85.0, uv_scale=0.75
        )
    else:
        bm_scrub.free()

    if len(bm_bould.verts) > 0:
        finalize_local(
            f"CoastalBoulders_{iid}", bm_bould, mats["boulder_limestone"], col, parent=parent,
            smooth=True, smooth_angle_deg=32.0, uv_scale=0.18
        )
    else:
        bm_bould.free()


def build_fener_stone_jetty_pier(mats, col, parent):
    """
    Weathered Masonry Stone Jetty Pier built directly into Fener Adasi's SE cove!
    Matches open_ocean_landmarks.gd FenerStonePier:
      anchored solidly into the sandy SE beach (+26.5, +22.2) and extending cleanly into the cove
      to (+41.2, +34.4) right beside the underwater cove mission target (+45.0, y, +41.0).
    """
    yaw_deg = math.degrees(math.atan2(45.0, 37.0))
    pier = add_empty_local("FenerStoneJetty", (33.8, 0.0, 28.4), col, parent=parent,
                           rot_deg_g=(0.0, yaw_deg, 0.0), size=0.5)

    pier_w = 4.40
    pier_l = 19.60
    deck_y = 1.45

    # Submerged wet tidal masonry base (-11.0 .. +0.65 m)
    add_box_local("JettyBaseWet", (pier_w + 0.36, 11.65, pier_l + 0.36),
                  (0.0, -5.175, 0.0), mats["wet_tidal_rock"], col, parent=pier, bevel=0.06, uv_scale=0.22)
    # Main weathered stone masonry body (+0.55 .. +1.45 m)
    add_box_local("JettyMasonryUpper", (pier_w, 0.94, pier_l),
                  (0.0, 0.98, 0.0), mats["pier_stone"], col, parent=pier, bevel=0.04, uv_scale=0.35)
    # Dressed cut-stone edge coping slabs
    add_box_local("JettyCopingL", (0.58, 0.16, pier_l + 0.08),
                  (-pier_w * 0.5 + 0.28, deck_y + 0.05, 0.0), mats["cut_stone"], col, parent=pier, uv_scale=0.5)
    add_box_local("JettyCopingR", (0.58, 0.16, pier_l + 0.08),
                  (pier_w * 0.5 - 0.28, deck_y + 0.05, 0.0), mats["cut_stone"], col, parent=pier, uv_scale=0.5)
    add_box_local("JettyCopingHead", (pier_w + 0.08, 0.18, 0.68),
                  (0.0, deck_y + 0.06, pier_l * 0.5 - 0.30), mats["cut_stone"], col, parent=pier, uv_scale=0.5)

    # Stone shore steps climbing from pier deck up onto the beach path (-Z)
    for si in range(4):
        sy = deck_y + 0.12 + si * 0.24
        add_box_local(f"JettyShoreStep_{si+1}", (3.40, 1.40, 0.56),
                      (0.0, sy - 0.70, -pier_l * 0.5 - 0.22 - si * 0.48),
                      mats["cut_stone"], col, parent=pier, uv_scale=0.45)

    # Stone boat-landing steps down to water level on NE side (-X)
    for si in range(4):
        sy = 1.20 - si * 0.28
        add_box_local(f"JettyWaterStep_{si+1}", (0.85, sy + 1.4, 0.55),
                      (-pier_w * 0.5 - 0.36, (sy - 1.4) * 0.5, 2.2 + si * 0.52),
                      mats["pier_stone"], col, parent=pier, uv_scale=0.45)

    # Heavy Weathered Timber Rubbing Strakes, Vertical Fender Piles & Wooden Mooring Bollards
    for sx in (-1.0, 1.0):
        add_box_local(f"JettyTimberBeam_{'L' if sx < 0 else 'R'}", (0.26, 0.24, pier_l - 0.4),
                      (sx * (pier_w * 0.5 + 0.08), deck_y - 0.04, 0.0),
                      mats["timber"], col, parent=pier, uv_scale=0.55)
        for pz in (-1.5, 2.2, 5.8, 9.2):
            add_cyl_local(f"JettyFenderPile_{'L' if sx < 0 else 'R'}_{pz:.1f}",
                          0.16, 0.14, 3.60, (sx * (pier_w * 0.5 + 0.16), 0.15, pz),
                          mats["timber"], col, parent=pier, segs=8, uv_scale=0.6)
        for bz in (-3.2, 2.6, 8.4):
            add_cyl_local(f"JettyBollard_{'L' if sx < 0 else 'R'}_{bz:.1f}",
                          0.20, 0.17, 0.78, (sx * (pier_w * 0.5 - 0.45), deck_y + 0.42, bz),
                          mats["timber"], col, parent=pier, segs=10, uv_scale=0.8)
            add_cyl_local(f"JettyBollardBand_{'L' if sx < 0 else 'R'}_{bz:.1f}",
                          0.185, 0.185, 0.10, (sx * (pier_w * 0.5 - 0.45), deck_y + 0.70, bz),
                          mats["wrought_iron"], col, parent=pier, segs=10)
            add_cyl_local(f"JettyBollardPin_{'L' if sx < 0 else 'R'}_{bz:.1f}",
                          0.045, 0.045, 0.52, (sx * (pier_w * 0.5 - 0.45), deck_y + 0.62, bz),
                          mats["wrought_iron"], col, parent=pier, rot_deg_g=(0, 0, 90), segs=6)

    # Coiled hemp mooring rope resting beside seaward bollard
    bm_rope = bmesh.new()
    for ci in range(3):
        r_maj, r_min = 0.28 + ci * 0.10, 0.045
        n_m, n_s = 14, 6
        tr = []
        for i in range(n_m):
            a = (i / n_m) * math.tau
            ca, sa = math.cos(a), math.sin(a)
            ring = []
            for j in range(n_s):
                b = (j / n_s) * math.tau
                rr = r_maj + r_min * math.cos(b)
                ring.append(bm_rope.verts.new((ca * rr, sa * rr, r_min * math.sin(b))))
            tr.append(ring)
        for i in range(n_m):
            in_ = (i + 1) % n_m
            for j in range(n_s):
                jn = (j + 1) % n_s
                bm_rope.faces.new((tr[i][j], tr[in_][j], tr[in_][jn], tr[i][jn]))
    finalize_local("JettyCoiledRope", bm_rope, mats["hemp_rope"], col, parent=pier,
                   pos_g=(-1.25, deck_y + 0.12, 7.4), smooth=True, uv_scale=2.0)

    # Classic Wrought-Iron Maritime Pier Lantern Post at Seaward Head
    lpx, lpz = 1.48, pier_l * 0.5 - 0.95
    add_cyl_local("PierLampBase", 0.24, 0.14, 0.55, (lpx, deck_y + 0.30, lpz),
                  mats["wrought_iron"], col, parent=pier, segs=8)
    add_cyl_local("PierLampPost", 0.10, 0.065, 3.60, (lpx, deck_y + 2.25, lpz),
                  mats["wrought_iron"], col, parent=pier, segs=8)
    add_cyl_local("PierLampCap", 0.30, 0.04, 0.28, (lpx, deck_y + 4.46, lpz),
                  mats["wrought_iron"], col, parent=pier, segs=10)
    add_cyl_local("PierLampGlow", 0.18, 0.21, 0.42, (lpx, deck_y + 4.14, lpz),
                  mats["lighthouse_window"], col, parent=pier, segs=10)


def build_north_island_sea_arch(mats, col, parent):
    """
    Sculpted Natural Coastal Limestone Sea-Arch on Kuzey Kayalik's SSW rocky spur!
    Uses a single smooth continuous C1 parabolic arch curve from deep underwater inner cliff root,
    vaulting cleanly over open navigable water (~8.5m wide, soffit crown +7.2m) down into a rugged
    freestanding wave-cut limestone sea pillar rooted at y = -20m!
    """
    rng = random.Random(2287)
    bm = bmesh.new()

    p_in_xy = Vector((-16.2, 26.2))
    p_out_xy = Vector((-2.2, 39.8))
    mid_xy = (p_in_xy + p_out_xy) * 0.5
    axis_xy = p_out_xy - p_in_xy
    half_span = axis_xy.length * 0.5  # ~9.7m -> wide dramatic sea-arch opening right over blue water!
    dir_xy = axis_xy.normalized()
    perp_xy = Vector((-dir_xy.y, dir_xy.x))

    # Single smooth continuous C1 arch centerline parameter s in [-1.0 .. +1.0]:
    #   s = -1.0 -> inner deep root (y=-18.5)
    #   s = -0.62 -> inner springline (y=+2.5)
    #   s = 0.0 -> vaulted arch crown (y=+8.9)
    #   s = +0.62 -> outer springline (y=+2.5)
    #   s = +1.0 -> outer deep pillar root (y=-20.0)
    n_st = 31
    stations = []
    for k in range(n_st):
        s = lerp(-1.0, 1.0, k / (n_st - 1))
        # Smooth hyper-cosine arch curve with vertical underwater roots
        if abs(s) <= 0.65:
            u_a = s / 0.65  # [-1 .. +1]
            ang = u_a * (math.pi * 0.5)
            along = math.sin(ang) * half_span
            y = 1.6 + math.cos(ang) * 7.6  # crown at y = +9.2m!
        else:
            sign = 1.0 if s > 0 else -1.0
            t_leg = (abs(s) - 0.65) / 0.35  # 0 at y=+1.6 -> 1 at y=-20
            along = sign * (half_span + 0.65 * (t_leg ** 1.4))
            y = lerp(1.6, -20.0, t_leg ** 1.18)

        xy = mid_xy + dir_xy * along
        # Cross-section thickness: thinner & graceful at crown, thicker haunches, wave-cut notch near sea level!
        crown_w = math.exp(-(s * s) / 0.14)
        notch = 1.0 - 0.24 * math.exp(-((y - 0.45) ** 2) / 2.6)
        fl_sub = 1.0 + 0.52 * smoothstep(-2.0, -20.0, y)
        rx = (3.15 - 1.10 * crown_w) * notch * fl_sub  # in-plane arch thickness
        rz = (2.85 - 0.65 * crown_w) * notch * fl_sub  # transverse thickness
        stations.append((Vector((xy.x, y, xy.y)), rx, rz, crown_w))

    segs = 20
    pts_b = [ec.g2b(st[0]) for st in stations]
    side_horiz = ec.g2b((perp_xy.x, 0.0, perp_xy.y)).normalized()

    rings = []
    prev_in_plane = None
    for k in range(n_st):
        p = pts_b[k]
        if k == 0:
            tang = (pts_b[1] - pts_b[0]).normalized()
        elif k == n_st - 1:
            tang = (pts_b[-1] - pts_b[-2]).normalized()
        else:
            tang = (pts_b[k + 1] - pts_b[k - 1]).normalized()
        in_plane = side_horiz.cross(tang).normalized()
        if prev_in_plane is not None and in_plane.dot(prev_in_plane) < 0:
            in_plane = -in_plane
        prev_in_plane = in_plane

        _, rx, rz, crown_w = stations[k]
        ring = []
        for i in range(segs):
            a = (i / segs) * math.tau
            ca, sa = math.cos(a), math.sin(a)
            pt = p + in_plane * (ca * rx) + side_horiz * (sa * rz)
            gx, gy, gz = pt.x, pt.z, -pt.y
            # Rugged coastal limestone crags & subtle horizontal bedding ledges
            strata = math.sin(gy * 0.95 + gx * 0.11 - gz * 0.10) * 0.28
            crag = (1.0 - abs(math.sin(gx * 0.30 + gz * 0.26 + gy * 0.20)) * 2.0) * 0.42
            pt_disp = pt + (in_plane * ca + side_horiz * sa) * (strata + crag)
            # Carve natural rugged arch soffit + flattish weathered cliff bridge top
            if crown_w > 0.25 and pt_disp.z > 10.9:
                pt_disp.z = 10.9 + (pt_disp.z - 10.9) * 0.35
            ring.append(bm.verts.new(pt_disp))
        rings.append(ring)

    for k in range(n_st - 1):
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])

    # Sculpted jagged limestone pinnacle buttress crowning the outer sea pillar (smooth blend, no flat cylinder!)
    bm_add_coastal_boulder(bm, (p_out_xy.x + 0.5, 5.8, p_out_xy.y + 0.5), 3.6, rng, mat_idx=0,
                           squash=(1.05, 1.45, 0.95), subdiv=2, rough=0.45)
    bm_add_coastal_boulder(bm, (p_in_xy.x - 1.6, 4.4, p_in_xy.y - 2.0), 4.6, rng, mat_idx=0,
                           squash=(1.25, 1.05, 1.15), subdiv=2, rough=0.44)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    for f in bm.faces:
        c = f.calc_center_median()
        tidal_line = 1.65 + 0.32 * math.sin(c.x * 0.42 + c.y * 0.28)
        f.material_index = 1 if c.z < tidal_line else 0

    finalize_multimat_local("KuzeyCoastalSeaArch", bm,
                            [mats["limestone_cliff"], mats["wet_tidal_rock"]],
                            col, parent=parent, smooth=True, smooth_angle_deg=36.0, uv_scale=0.11)

    bm_as = bmesh.new()
    bm_add_maquis_shrub(bm_as, (mid_xy.x - 1.5, 10.5, mid_xy.y - 1.2), 1.20, rng, 0)
    bm_add_maquis_shrub(bm_as, (p_out_xy.x + 0.4, 10.2, p_out_xy.y + 0.2), 0.95, rng, 0)
    finalize_local("SeaArchCrestScrub", bm_as, mats["maquis_scrub"], col, parent=parent,
                   smooth=True, smooth_angle_deg=85.0, uv_scale=0.8)


def build_island_main(mats, col):
    cfg = {
        "id": "island_main",
        "radius": 52.0,
        "peak": 22.0,
        "seed": 1103,
        "n_ang": 64,
        "pines": 24,
        "cypress": 11,
        "scrub": 20,
        "boulders": 18,
    }
    root = add_empty_local("IslandMainRoot", (0.0, 0.0, 0.0), col, size=1.0)
    build_island_terrain_mesh(cfg, col, root)
    build_island_cliff_outcrops(cfg, mats, col, root)
    build_fener_stone_jetty_pier(mats, col, root)
    build_island_flora_and_boulders(cfg, mats, col, root)
    return root


def build_island_north(mats, col):
    cfg = {
        "id": "island_north",
        "radius": 34.0,
        "peak": 15.0,
        "seed": 2207,
        "n_ang": 60,
        "pines": 12,
        "cypress": 6,
        "scrub": 16,
        "boulders": 14,
    }
    root = add_empty_local("IslandNorthRoot", (0.0, 0.0, 0.0), col, size=1.0)
    build_island_terrain_mesh(cfg, col, root)
    build_island_cliff_outcrops(cfg, mats, col, root)
    build_north_island_sea_arch(mats, col, root)
    build_island_flora_and_boulders(cfg, mats, col, root)
    return root


def build_island_west(mats, col):
    cfg = {
        "id": "island_west",
        "radius": 66.0,
        "peak": 28.0,
        "seed": 3313,
        "n_ang": 72,
        "pines": 22,
        "cypress": 12,
        "scrub": 24,
        "boulders": 20,
    }
    root = add_empty_local("IslandWestRoot", (0.0, 0.0, 0.0), col, size=1.0)
    build_island_terrain_mesh(cfg, col, root)
    build_island_cliff_outcrops(cfg, mats, col, root)
    build_island_flora_and_boulders(cfg, mats, col, root)
    return root


# ---------------------------------------------------------------------------
# 3) Sculpted 3D Coastal Sea-Stacks (True Undercut Wave-Notches & Sharp Spires!)
# ---------------------------------------------------------------------------
def _bm_add_sculpted_spire(bm, offset_xz, r_base, peak_y, y_bottom, seed,
                           lean_xz=(0.0, 0.0), notch_depth=0.28, segs=42, n_rings=32,
                           strata_tilt=(0.18, -0.14), ridge_stretch=(1.0, 1.0)):
    """
    Appends a true 3D volumetric geological sea-stack spire from y_bottom (-24m) to peak_y:
      - Broad flared underwater reef pedestal (y = -24 .. -2.2m)
      - Genuine concave wave-cut erosion notch right at sea level (y = -0.8 .. +2.2m)
      - Diagonal stratified bedding ledges & angular chiseled cliff facets
      - Asymmetric serrated knife-edge pinnacle summit (NO flat truncated cap!).
    """
    rng = random.Random(seed)
    ph = float(seed) * 0.213
    ox, oz = offset_xz

    ys = []
    for k in range(n_rings):
        t = k / (n_rings - 1)
        if t < 0.24:
            y = lerp(y_bottom, -2.2, t / 0.24)
        elif t < 0.44:
            y = lerp(-2.2, 2.6, (t - 0.24) / 0.20)
        else:
            y = lerp(2.6, peak_y - 0.35, (t - 0.44) / 0.56)
        ys.append(y)

    ang_freqs = [3, 4, 5, 7, 9]
    ang_amps = [0.16, 0.13, 0.10, 0.075, 0.05]
    ang_phs = [rng.uniform(0.0, math.tau) for _ in range(len(ang_freqs))]

    rings = []
    for kr, y in enumerate(ys):
        t_above = clamp(y / max(peak_y, 1.0), 0.0, 1.0)
        if y < -1.8:
            sub_t = clamp((-1.8 - y) / max(1.0, -1.8 - y_bottom), 0.0, 1.0)
            rad_y = r_base * (1.0 + 0.58 * (sub_t ** 0.82))
        else:
            # Taper cleanly to a jagged serrated crag summit (0.06*r_base at top ring -> sharp spire!)
            rad_y = r_base * ((1.0 - t_above * 0.96) ** 0.66)
            rad_y *= (1.0 + 0.16 * math.exp(-((y - 4.4) ** 2) / 5.5))

        # Deep concave wave-cut erosion notch centered at y = +0.50m
        notch = 1.0 - notch_depth * math.exp(-((y - 0.50) ** 2) / 2.2)
        rad_y *= notch

        cx = ox + lean_xz[0] * (t_above ** 1.25)
        cz = oz + lean_xz[1] * (t_above ** 1.25)

        ring = []
        for i in range(segs):
            a = (i / segs) * math.tau
            ca, sa = math.cos(a), math.sin(a)
            rib = 0.0
            for f, amp, p0 in zip(ang_freqs, ang_amps, ang_phs):
                s = math.sin(a * f + p0 + y * 0.045)
                ridge = 1.0 - abs(s) * 2.0
                rib += (s * 0.48 + ridge * 0.52) * amp
            px0 = cx + ca * rad_y * ridge_stretch[0]
            pz0 = cz + sa * rad_y * ridge_stretch[1]
            strata_phase = y * 0.54 + px0 * strata_tilt[0] + pz0 * strata_tilt[1] + ph
            st_frac = strata_phase - math.floor(strata_phase)
            ledge = (st_frac - 0.5) * 0.20 + math.sin(strata_phase * math.tau) * 0.06
            ledge_w = smoothstep(-2.0, 1.5, y) * (1.0 - smoothstep(0.82, 0.98, t_above))

            r_local = max(0.20, rad_y * (1.0 + rib + ledge * ledge_w))
            vx = cx + ca * r_local * ridge_stretch[0]
            vz = cz + sa * r_local * ridge_stretch[1]
            vy = y + math.sin(a * 2.0 + ph) * 0.65 * (t_above ** 1.4)
            ring.append(bm.verts.new(ec.g2b((vx, vy, vz))))
        rings.append(ring)

    for kr in range(n_rings - 1):
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((rings[kr][i], rings[kr][j], rings[kr + 1][j], rings[kr + 1][i]))
    bm.faces.new(list(reversed(rings[0])))
    tip_v = bm.verts.new(ec.g2b((ox + lean_xz[0], peak_y, oz + lean_xz[1])))
    for i in range(segs):
        j = (i + 1) % segs
        bm.faces.new((rings[-1][i], rings[-1][j], tip_v))


def _assign_stack_materials(bm, seed):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    ph = float(seed) * 0.19
    for f in bm.faces:
        c = f.calc_center_median()
        gy = c.z
        tide_h = 1.75 + 0.34 * math.sin(c.x * 0.35 + ph) * math.cos(c.y * 0.32)
        if gy < tide_h:
            f.material_index = 1  # wet_tidal_rock
        elif gy > 10.0 and f.normal.z > 0.84:
            f.material_index = 2  # perched coastal cliff lichen
        else:
            f.material_index = 0  # stack_rock


def build_stack_east(mats, col):
    """oo_stack_east.glb (Dogu Deniz Kayasi, r=14m, peak 16.5m, ~5,000 tris)."""
    root = add_empty_local("StackEastRoot", (0.0, 0.0, 0.0), col, size=0.8)
    rng = random.Random(4421)
    bm = bmesh.new()

    _bm_add_sculpted_spire(
        bm, offset_xz=(0.0, 0.0), r_base=9.2, peak_y=16.5, y_bottom=-24.0,
        seed=4421, lean_xz=(2.6, -1.4), notch_depth=0.30, segs=42, n_rings=32,
        strata_tilt=(0.18, -0.14), ridge_stretch=(1.12, 0.88)
    )
    _bm_add_sculpted_spire(
        bm, offset_xz=(-6.8, 5.0), r_base=4.9, peak_y=8.4, y_bottom=-24.0,
        seed=4429, lean_xz=(-1.6, 0.8), notch_depth=0.24, segs=24, n_rings=20,
        strata_tilt=(0.18, -0.14)
    )
    _bm_add_sculpted_spire(
        bm, offset_xz=(7.4, -3.5), r_base=4.2, peak_y=6.2, y_bottom=-24.0,
        seed=4437, lean_xz=(1.2, -0.6), notch_depth=0.22, segs=22, n_rings=18,
        strata_tilt=(0.18, -0.14)
    )
    for ang, dist, br in ((0.8, 10.6, 2.8), (2.3, 10.2, 2.5), (-1.2, 10.8, 2.4), (-2.6, 9.8, 2.7)):
        bm_add_coastal_boulder(
            bm, (math.cos(ang) * dist, -0.6, math.sin(ang) * dist), br, rng,
            squash=(1.2, 0.72, 1.0), subdiv=2, rough=0.45
        )

    _assign_stack_materials(bm, seed=4421)
    finalize_multimat_local("StackEastMonolith", bm,
                            [mats["stack_rock"], mats["wet_tidal_rock"], mats["maquis_grass"]],
                            col, parent=root, smooth=True, smooth_angle_deg=34.0, uv_scale=0.11)
    return root


def build_stack_north(mats, col):
    """oo_stack_north.glb (Kuzey Sivri Kayasi, r=16m, peak 19.0m, twin-pinnacle cleft, ~5,800 tris)."""
    root = add_empty_local("StackNorthRoot", (0.0, 0.0, 0.0), col, size=0.8)
    rng = random.Random(5527)
    bm = bmesh.new()

    # Broad submerged/tidal reef apron joining twin spires below the deep sea-cleft
    _bm_add_sculpted_spire(
        bm, offset_xz=(0.5, 0.2), r_base=12.6, peak_y=1.5, y_bottom=-24.0,
        seed=5519, lean_xz=(0.0, 0.0), notch_depth=0.06, segs=30, n_rings=10,
        strata_tilt=(-0.15, 0.16)
    )
    # Tall Primary Jagged Spire (+19.0 m)
    _bm_add_sculpted_spire(
        bm, offset_xz=(-4.8, -1.8), r_base=7.2, peak_y=19.0, y_bottom=-24.0,
        seed=5527, lean_xz=(-2.6, -1.2), notch_depth=0.30, segs=38, n_rings=30,
        strata_tilt=(-0.16, 0.18), ridge_stretch=(0.92, 1.12)
    )
    # Secondary Leaning Fang Pinnacle (+14.6 m) across deep vertical sea-cleft
    _bm_add_sculpted_spire(
        bm, offset_xz=(5.6, 2.2), r_base=5.8, peak_y=14.6, y_bottom=-24.0,
        seed=5539, lean_xz=(2.8, 1.1), notch_depth=0.30, segs=34, n_rings=26,
        strata_tilt=(-0.16, 0.18), ridge_stretch=(1.08, 0.90)
    )
    # Flanking SW reef fang (+6.4 m)
    _bm_add_sculpted_spire(
        bm, offset_xz=(-8.4, 6.2), r_base=3.8, peak_y=6.4, y_bottom=-24.0,
        seed=5549, lean_xz=(-1.0, 0.6), notch_depth=0.22, segs=20, n_rings=16,
        strata_tilt=(-0.16, 0.18)
    )
    for ang, dist, br in ((0.4, 12.2, 2.8), (-1.7, 11.4, 2.6), (2.7, 11.8, 2.5)):
        bm_add_coastal_boulder(
            bm, (math.cos(ang) * dist, -0.8, math.sin(ang) * dist), br, rng,
            squash=(1.25, 0.70, 0.95), subdiv=2, rough=0.45
        )

    _assign_stack_materials(bm, seed=5527)
    finalize_multimat_local("StackNorthTwinMonolith", bm,
                            [mats["stack_rock"], mats["wet_tidal_rock"], mats["maquis_grass"]],
                            col, parent=root, smooth=True, smooth_angle_deg=34.0, uv_scale=0.11)
    return root


# ---------------------------------------------------------------------------
# GLB Verification Helper
# ---------------------------------------------------------------------------
def inspect_glb_nodes(glb_path):
    with open(glb_path, "rb") as f:
        header = f.read(12)
        chunk_len, _ = struct.unpack("<I4s", f.read(8))
        gltf = json.loads(f.read(chunk_len).decode("utf-8"))
    nodes = [n.get("name", "") for n in gltf.get("nodes", [])]
    mats = [m.get("name", "") for m in gltf.get("materials", [])]
    imgs = len(gltf.get("images", []))
    piv_info = None
    for n in gltf.get("nodes", []):
        if n.get("name") == "LighthousePivot":
            piv_info = n.get("translation", [0, 0, 0])
    return nodes, mats, imgs, piv_info


# ---------------------------------------------------------------------------
# Cycles Verification Preview Renders (4 crisp Mediterranean coastal views)
# ---------------------------------------------------------------------------
def render_verification_views(scene, mats, cols, roots, samples=16):
    preview_col = ec.make_col("PreviewOnly")
    ec.configure_cycles(scene, samples=samples, exposure=-0.12)

    ec.setup_world_gradient(
        scene,
        bottom_col=(0.08, 0.24, 0.38),
        horizon_col=(0.66, 0.82, 0.96),
        top_col=(0.14, 0.38, 0.76),
        strength=1.15
    )

    ec.add_sun("MedSunKey", (90.0, 82.0, 75.0), 4.8, (1.0, 0.95, 0.86), preview_col, angle_deg=1.4)
    ec.add_sun("MedSkyFill", (-70.0, 48.0, -60.0), 0.75, (0.68, 0.84, 1.0), preview_col, angle_deg=14.0)

    sea_plane = add_box_local("PreviewMedSea", (600.0, 0.08, 600.0), (0.0, -0.04, 0.0),
                              mats["_preview_sea"], preview_col, cast_shadow=False, uv_scale=0.05)
    lh_disk = add_cyl_local("PreviewLighthousePad", 12.5, 11.5, 3.0, (0.0, -1.5, 0.0),
                            mats["limestone_cliff"], preview_col, segs=24, uv_scale=0.14)

    def set_visible_cols(active_names):
        for cname, cobj in cols.items():
            hide = cname not in active_names
            cobj.hide_render = hide
            for o in cobj.objects:
                o.hide_render = hide

    # 1) lighthouse_hero.png: Full framing from stone plinth & SW cottage up to weathervane!
    set_visible_cols(["lighthouse"])
    sea_plane.hide_render = True
    lh_disk.hide_render = False
    roots["lighthouse"].location = ec.g2b((0.0, 0.0, 0.0))
    ec.render_views(scene, preview_col, RENDERS_DIR, [{
        "name": "lighthouse_hero.png",
        "pos": (15.5, 11.5, 25.5),
        "tgt": (-1.5, 11.4, 1.0),
        "lens": 28.0,
        "rx": 960,
        "ry": 600,
    }])

    # 2) island_main_hero.png: Fener Adasi + SE Sandy Cove + Stone Jetty + Lighthouse seated on summit!
    set_visible_cols(["island_main", "lighthouse"])
    sea_plane.hide_render = False
    lh_disk.hide_render = True
    roots["lighthouse"].location = ec.g2b((0.0, MAIN_ISLAND_SUMMIT_Y, 0.0))
    ec.render_views(scene, preview_col, RENDERS_DIR, [{
        "name": "island_main_hero.png",
        "pos": (84.0, 29.0, 72.0),
        "tgt": (8.0, 10.5, 9.0),
        "lens": 32.0,
        "rx": 960,
        "ry": 600,
    }])
    roots["lighthouse"].location = ec.g2b((0.0, 0.0, 0.0))

    # 3) island_north_arch.png: Kuzey Kayalik & sculpted natural Coastal Limestone Sea-Arch over open sea!
    set_visible_cols(["island_north"])
    sea_plane.hide_render = False
    lh_disk.hide_render = True
    ec.render_views(scene, preview_col, RENDERS_DIR, [{
        "name": "island_north_arch.png",
        "pos": (-32.0, 9.0, 62.0),
        "tgt": (-5.0, 5.2, 22.0),
        "lens": 32.0,
        "rx": 960,
        "ry": 600,
    }])

    # 4) sea_stacks.png: Both sculpted sea-stacks side-by-side showing wave-cut notches & twin cleft!
    set_visible_cols(["stack_east", "stack_north"])
    sea_plane.hide_render = False
    lh_disk.hide_render = True
    roots["stack_east"].location = ec.g2b((-18.5, 0.0, 2.0))
    roots["stack_north"].location = ec.g2b((18.5, 0.0, -2.0))
    ec.render_views(scene, preview_col, RENDERS_DIR, [{
        "name": "sea_stacks.png",
        "pos": (1.0, 11.5, 55.0),
        "tgt": (0.0, 7.6, 0.0),
        "lens": 32.0,
        "rx": 960,
        "ry": 600,
    }])

    roots["stack_east"].location = ec.g2b((0.0, 0.0, 0.0))
    roots["stack_north"].location = ec.g2b((0.0, 0.0, 0.0))


def parse_args():
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1:]
    else:
        argv = []
    ap = argparse.ArgumentParser()
    ap.add_argument("--samples", type=int, default=16)
    ap.add_argument("--no-render", action="store_true")
    return ap.parse_args(argv)


def main():
    args = parse_args()
    os.makedirs(OUT_DIR, exist_ok=True)
    os.makedirs(ec.TEX_DIR, exist_ok=True)
    os.makedirs(RENDERS_DIR, exist_ok=True)

    scene = ec.reset_scene()
    print(f"[INFO] Synthesizing Mediterranean glTF-native PBR textures into {ec.TEX_DIR}...")
    mats = build_mediterranean_materials()

    cols = {
        "lighthouse": ec.make_col("Col_Lighthouse"),
        "island_main": ec.make_col("Col_IslandMain"),
        "island_north": ec.make_col("Col_IslandNorth"),
        "island_west": ec.make_col("Col_IslandWest"),
        "stack_east": ec.make_col("Col_StackEast"),
        "stack_north": ec.make_col("Col_StackNorth"),
    }

    print("[INFO] Sculpting all 6 Mediterranean coastal assets...")
    roots = {
        "lighthouse": build_lighthouse(mats, cols["lighthouse"]),
        "island_main": build_island_main(mats, cols["island_main"]),
        "island_north": build_island_north(mats, cols["island_north"]),
        "island_west": build_island_west(mats, cols["island_west"]),
        "stack_east": build_stack_east(mats, cols["stack_east"]),
        "stack_north": build_stack_north(mats, cols["stack_north"]),
    }

    pad_samples = [
        eval_island_height(x, z, {"id": "island_main", "radius": 52.0, "peak": 22.0, "seed": 1103})
        for x, z in ((0, 0), (4, 0), (-4, 0), (0, 4), (0, -4), (-7.2, 4.2), (6.0, -4.0))
    ]
    print(f"[VERIFY] Fener Adasi flat summit pad samples (r<=8.4m): min={min(pad_samples):.4f}m, max={max(pad_samples):.4f}m (target={MAIN_ISLAND_SUMMIT_Y:.2f}m)")

    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    print(f"[SAVE] Master scene saved to {BLEND_PATH}")

    export_specs = [
        ("lighthouse", "oo_lighthouse.glb"),
        ("island_main", "oo_island_main.glb"),
        ("island_north", "oo_island_north.glb"),
        ("island_west", "oo_island_west.glb"),
        ("stack_east", "oo_stack_east.glb"),
        ("stack_north", "oo_stack_north.glb"),
    ]

    summary = []
    for key, fname in export_specs:
        out_glb = os.path.join(OUT_DIR, fname)
        objs, tris = ec.count_stats(cols[key])
        nbytes = ec.export_env_glb(cols[key], out_glb)
        nodes, mnames, nimgs, piv_t = inspect_glb_nodes(out_glb)
        summary.append({
            "file": fname,
            "objs": objs,
            "tris": tris,
            "kb": round(nbytes / 1024.0, 1),
            "images": nimgs,
            "materials": len(mnames),
        })
        if key == "lighthouse":
            has_piv = "LighthousePivot" in nodes
            has_lens = "LighthouseLens" in nodes
            wins = [n for n in nodes if n.startswith("LighthouseWin_")]
            print(f"[VERIFY] oo_lighthouse.glb -> LighthousePivot={has_piv} @ {piv_t}, LighthouseLens={has_lens}, LighthouseWin_* ({len(wins)}): {wins}")

    print("\n================ OPEN OCEAN ISLANDS EXPORT SUMMARY ================")
    for s in summary:
        print(f"  {s['file']:22s} | {s['tris']:6d} tris | {s['objs']:3d} meshes | {s['kb']:7.1f} KB | {s['materials']:2d} mats | {s['images']:2d} packed PNGs")
    print(f"  Exact Fener Adasi summit pad height y_summit = {MAIN_ISLAND_SUMMIT_Y:.2f} m")
    print("===================================================================\n")

    if not args.no_render:
        render_verification_views(scene, mats, cols, roots, samples=args.samples)
        print(f"[DONE] All 4 verification renders saved under {RENDERS_DIR}")


if __name__ == "__main__":
    main()
