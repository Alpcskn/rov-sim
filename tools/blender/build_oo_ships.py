#!/usr/bin/env python3
"""
Open Ocean Ships & Boats Blender 5.3 Builder for ROVLab.

Builds 5 museum-grade maritime vessel GLBs with 100% glTF-2.0-native packed PNG
PBR textures (ZERO unbaked Cycles procedural nodes) and true naval-architecture
curved lofted hulls:
  1. oo_mv_anatolia.glb    — 34.0 m Anchored Coastal Cargo/Container Freighter
  2. oo_patrol_boat.glb    — 11.5 m Coast Guard / Sahil Guvenlik Patrol Cutter
  3. oo_moored_fishing.glb —  4.5 m Aegean Coastal Fishing Boat (Taka)
  4. oo_moored_sar_rib.glb —  4.0 m Coast Guard SAR Rigid Inflatable Boat (RIB)
  5. oo_moored_tug.glb     —  5.2 m Chunky Harbor Work Tugboat

Coordinate convention (Godot Y-up meters via env_common.g2b):
  +X = Starboard (Right), +Y = Up, -Z = Bow (Forward), +Z = Stern (Aft)
  Waterline = y = 0.0 m

Run:
  "C:\\Program Files\\Blender Foundation\\Blender 5.3\\blender.exe" ^
      --background --python tools\\blender\\build_oo_ships.py
"""

import argparse
import math
import os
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
ec.TEX_DIR = os.path.join(OUT_DIR, "tex_ships")
RENDERS_DIR = os.path.join(OUT_DIR, "renders_ships")


# ---------------------------------------------------------------------------
# Math & Spline Helpers (Monotone PCHIP Cubic Hermite — Zero Overshoot!)
# ---------------------------------------------------------------------------
def clamp(v, a, b):
    return max(a, min(b, v))


def lerp(a, b, t):
    return a + (b - a) * t


def smoothstep(e0, e1, x):
    t = clamp((x - e0) / max(e1 - e0, 1e-6), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


class PchipCurve:
    """Fritsch-Carlson monotone piecewise cubic Hermite spline (C1, zero ringing)."""

    def __init__(self, pts):
        pts = sorted(pts, key=lambda p: p[0])
        self.xs = [float(p[0]) for p in pts]
        self.ys = [float(p[1]) for p in pts]
        n = len(pts)
        assert n >= 2
        h = [self.xs[i + 1] - self.xs[i] for i in range(n - 1)]
        d = [(self.ys[i + 1] - self.ys[i]) / max(h[i], 1e-9) for i in range(n - 1)]
        m = [0.0] * n
        m[0] = d[0]
        m[-1] = d[-1]
        for i in range(1, n - 1):
            if d[i - 1] * d[i] <= 0.0:
                m[i] = 0.0
            else:
                w1 = 2.0 * h[i] + h[i - 1]
                w2 = h[i] + 2.0 * h[i - 1]
                m[i] = (w1 + w2) / (w1 / d[i - 1] + w2 / d[i])
        # Endpoint slope clamp
        if n > 2:
            if d[0] * m[0] <= 0.0:
                m[0] = 0.0
            elif abs(m[0]) > 3.0 * abs(d[0]):
                m[0] = 3.0 * d[0]
            if d[-1] * m[-1] <= 0.0:
                m[-1] = 0.0
            elif abs(m[-1]) > 3.0 * abs(d[-1]):
                m[-1] = 3.0 * d[-1]
        self.m = m

    def __call__(self, x):
        if x <= self.xs[0]:
            return self.ys[0]
        if x >= self.xs[-1]:
            return self.ys[-1]
        lo, hi = 0, len(self.xs) - 1
        while hi - lo > 1:
            mid = (lo + hi) // 2
            if self.xs[mid] <= x:
                lo = mid
            else:
                hi = mid
        h = max(self.xs[hi] - self.xs[lo], 1e-9)
        t = (x - self.xs[lo]) / h
        t2 = t * t
        t3 = t2 * t
        h00 = 2 * t3 - 3 * t2 + 1
        h10 = t3 - 2 * t2 + t
        h01 = -2 * t3 + 3 * t2
        h11 = t3 - t2
        return h00 * self.ys[lo] + h10 * h * self.m[lo] + h01 * self.ys[hi] + h11 * h * self.m[hi]


# ---------------------------------------------------------------------------
# Custom Maritime PBR Materials (100% glTF-2.0-native packed PNGs)
# ---------------------------------------------------------------------------
def _make_steel_hull_tex(S, col_a, col_b, seed, rust_amt=0.18, seam_str=0.26, streak_amt=0.22):
    u = np.linspace(0, 1, S, endpoint=False, dtype=np.float32)
    xx, yy = np.meshgrid(u, u)
    n1 = ec._fbm(S, S, 6, 4, seed=seed)
    n2 = ec._fbm(S, S, 20, 3, seed=seed + 1)
    streak = ec._fbm(S, S, 18, 4, seed=seed + 2, scale_y=0.18)
    # Horizontal hull strake seams + staggered vertical plate welds
    sy = (np.abs((yy * 4.0) % 1.0 - 0.5) > 0.490).astype(np.float32)
    row_id = np.floor(yy * 4.0)
    sx = (np.abs(((xx * 2.0 + row_id * 0.5) % 1.0) - 0.5) > 0.492).astype(np.float32)
    seam = np.clip(sy + sx, 0.0, 1.0)
    alb = ec._srgb_mix(col_a, col_b, n1 * 0.72 + n2 * 0.28)
    # Subtle rust & vertical water/salt streaks
    rust_m = np.clip((streak - 0.54) * 3.0 * rust_amt + (n2 - 0.62) * rust_amt * 1.4, 0.0, 0.75)
    alb = alb * (1.0 - rust_m[..., None]) + np.array([0.46, 0.20, 0.09], dtype=np.float32) * rust_m[..., None]
    salt_m = np.clip((ec._fbm(S, S, 14, 3, seed=seed + 3, scale_y=0.25) - 0.60) * 2.4 * streak_amt, 0.0, 0.32)
    alb = alb * (1.0 - salt_m[..., None]) + np.array([0.62, 0.64, 0.65], dtype=np.float32) * salt_m[..., None]
    alb *= (1.0 - seam[..., None] * seam_str)
    h = np.clip(0.55 + n1 * 0.22 + n2 * 0.12 - seam * 0.35 + rust_m * 0.18, 0.0, 1.0)
    rgh = np.clip(0.42 + (1.0 - n1) * 0.14 + rust_m * 0.40 + seam * 0.15, 0.18, 0.94)
    return alb, rgh, ec._height_to_normal(h, 3.4)


def build_ship_materials():
    """Creates the complete maritime PBR material library (packed PNGs in tex_ships/)."""
    S = 512
    mats = {}
    u = np.linspace(0, 1, S, endpoint=False, dtype=np.float32)
    xx, yy = np.meshgrid(u, u)

    # 1) Anti-fouling oxide red lower hull (welded steel + subtle underwater patina)
    alb, rgh, nrm = _make_steel_hull_tex(S, (0.42, 0.10, 0.08), (0.56, 0.14, 0.10), seed=601,
                                         rust_amt=0.14, seam_str=0.24, streak_amt=0.18)
    bio_hint = np.clip((ec._fbm(S, S, 10, 3, seed=609) - 0.64) * 2.6, 0.0, 0.30)
    alb = alb * (1.0 - bio_hint[..., None]) + np.array([0.16, 0.22, 0.12], dtype=np.float32) * bio_hint[..., None]
    mats["hull_antifoul_red"] = ec.make_gltf_pbr(
        "Ship_HullAntifoulRed", alb, np.clip(rgh + 0.14, 0.45, 0.88), nrm,
        metallic=0.16, normal_strength=0.85)

    # 2) Tidal waterline bio-slime & rust boot-top transition band
    nb = ec._fbm(S, S, 10, 4, seed=611)
    nb2 = ec._fbm(S, S, 26, 3, seed=612)
    bio_alb = ec._srgb_mix((0.16, 0.21, 0.12), (0.34, 0.24, 0.14), nb * 0.65 + nb2 * 0.35)
    rust_patch = np.clip((ec._fbm(S, S, 14, 3, seed=613) - 0.48) * 2.8, 0.0, 0.65)
    bio_alb = bio_alb * (1.0 - rust_patch[..., None]) + np.array([0.44, 0.21, 0.10], dtype=np.float32) * rust_patch[..., None]
    mats["hull_waterline_bio"] = ec.make_gltf_pbr(
        "Ship_WaterlineBio", bio_alb, 0.56 + (1.0 - nb) * 0.32,
        ec._height_to_normal(nb * 0.6 + nb2 * 0.4, 4.6), metallic=0.10, normal_strength=1.05)

    # 3) Crisp white Plimsoll waterline stripe (lightly weathered)
    nw = ec._fbm(S, S, 12, 3, seed=615)
    alb_pw = ec._srgb_mix((0.84, 0.85, 0.84), (0.94, 0.95, 0.94), nw)
    mats["hull_plimsoll_white"] = ec.make_gltf_pbr(
        "Ship_PlimsollWhite", alb_pw, 0.34 + (1.0 - nw) * 0.14, ec._height_to_normal(nw, 1.4),
        coat=0.18, normal_strength=0.4)

    # 4) Dark navy freighter freeboard hull (welded steel strakes + subtle rust streaks)
    alb, rgh, nrm = _make_steel_hull_tex(S, (0.085, 0.145, 0.235), (0.13, 0.21, 0.32), seed=621,
                                         rust_amt=0.22, seam_str=0.28, streak_amt=0.24)
    mats["hull_navy"] = ec.make_gltf_pbr(
        "Ship_HullNavy", alb, rgh, nrm, metallic=0.24, coat=0.14, normal_strength=0.90)

    # 5) Hawsepipe rust streak stain accent
    nr = ec._fbm(S, S, 14, 4, seed=629, scale_y=0.20)
    alb_hr = ec._srgb_mix((0.28, 0.14, 0.08), (0.48, 0.22, 0.10), nr)
    mats["hawse_rust"] = ec.make_gltf_pbr(
        "Ship_HawseRust", alb_hr, 0.78 + (1.0 - nr) * 0.16, ec._height_to_normal(nr, 3.5),
        metallic=0.20, normal_strength=0.85)

    # 6) White maritime superstructure enamel (bulkhead seams + crisp satin coat)
    alb, rgh, nrm = _make_steel_hull_tex(S, (0.83, 0.85, 0.84), (0.92, 0.93, 0.92), seed=631,
                                         rust_amt=0.04, seam_str=0.12, streak_amt=0.08)
    mats["super_white"] = ec.make_gltf_pbr(
        "Ship_SuperWhite", alb, np.clip(rgh - 0.12, 0.24, 0.46), nrm,
        metallic=0.04, coat=0.30, normal_strength=0.45)

    # 7) Non-slip dark maritime steel deck (gritty anti-skid texture)
    nd = ec._fbm(S, S, 14, 4, seed=641)
    nd2 = ec._fbm(S, S, 48, 3, seed=642)
    alb_dk = ec._srgb_mix((0.20, 0.24, 0.26), (0.31, 0.35, 0.37), nd * 0.65 + nd2 * 0.35)
    mats["deck_steel_grey"] = ec.make_gltf_pbr(
        "Ship_DeckSteelGrey", alb_dk, 0.72 + (1.0 - nd2) * 0.18,
        ec._height_to_normal(nd * 0.4 + nd2 * 0.6, 3.2), metallic=0.18, normal_strength=0.85)

    # 8) Freighter cargo hatch dark marine oxide-green / slate steel
    nh = ec._fbm(S, S, 10, 4, seed=646)
    alb_hc = ec._srgb_mix((0.18, 0.26, 0.24), (0.27, 0.36, 0.33), nh)
    mats["hatch_steel"] = ec.make_gltf_pbr(
        "Ship_HatchSteel", alb_hc, 0.56 + (1.0 - nh) * 0.22,
        ec._height_to_normal(nh, 2.8), metallic=0.28, normal_strength=0.75)

    # 9) Vivid Maritime Funnel & Lifeboat Orange
    alb, rgh, nrm = _make_steel_hull_tex(S, (0.86, 0.30, 0.05), (0.96, 0.40, 0.08), seed=651,
                                         rust_amt=0.05, seam_str=0.10, streak_amt=0.05)
    mats["maritime_orange"] = ec.make_gltf_pbr(
        "Ship_MaritimeOrange", alb, np.clip(rgh - 0.12, 0.24, 0.44), nrm,
        metallic=0.06, coat=0.35, normal_strength=0.40)

    # 10) ISO Shipping Container Paints (Orange, Navy, Teal, Oxide Red)
    cont_specs = [
        ("cont_orange", (0.78, 0.28, 0.07), (0.90, 0.37, 0.11), 661),
        ("cont_navy",   (0.09, 0.26, 0.48), (0.14, 0.36, 0.62), 665),
        ("cont_teal",   (0.09, 0.42, 0.38), (0.14, 0.54, 0.48), 669),
        ("cont_red",    (0.62, 0.14, 0.12), (0.76, 0.20, 0.17), 673),
    ]
    for key, c1, c2, sd in cont_specs:
        alb, rgh, nrm = _make_steel_hull_tex(S, c1, c2, seed=sd, rust_amt=0.20, seam_str=0.14, streak_amt=0.16)
        mats[key] = ec.make_gltf_pbr(
            f"Ship_{key}", alb, np.clip(rgh + 0.04, 0.36, 0.78), nrm,
            metallic=0.22, normal_strength=0.65)

    # 11) Manganese-Bronze Marine Propeller (high metallic gleaming bronze w/ fine radial sheen)
    np_b = ec._fbm(S, S, 16, 3, seed=681)
    alb_br = ec._srgb_mix((0.64, 0.46, 0.17), (0.82, 0.63, 0.26), np_b)
    mats["bronze_prop"] = ec.make_gltf_pbr(
        "Ship_BronzeProp", alb_br, 0.24 + (1.0 - np_b) * 0.16,
        ec._height_to_normal(np_b, 1.5), metallic=0.88, coat=0.15, normal_strength=0.45)

    # 12) Forged Cast Iron (Anchors, Chains, Bollards, Windlass)
    ni = ec._fbm(S, S, 18, 4, seed=686)
    alb_ir = ec._srgb_mix((0.08, 0.09, 0.10), (0.16, 0.17, 0.18), ni)
    mats["anchor_iron"] = ec.make_gltf_pbr(
        "Ship_AnchorIron", alb_ir, 0.56 + (1.0 - ni) * 0.22,
        ec._height_to_normal(ni, 3.6), metallic=0.72, normal_strength=0.85)

    # 13) Brushed Stainless Steel & Aluminum (Railings, Davits, Arches, Shafts)
    mats["stainless"] = ec.make_gltf_pbr(
        "Ship_Stainless", base_color=(0.78, 0.82, 0.85, 1.0), metallic=0.92, roughness=0.20)
    mats["alum_marine"] = ec.make_gltf_pbr(
        "Ship_AlumMarine", base_color=(0.64, 0.68, 0.72, 1.0), metallic=0.84, roughness=0.30)
    mats["steel_dark"] = ec.make_gltf_pbr(
        "Ship_SteelDark", base_color=(0.18, 0.20, 0.23, 1.0), metallic=0.78, roughness=0.38)
    mats["anode_zinc"] = ec.make_gltf_pbr(
        "Ship_AnodeZinc", base_color=(0.68, 0.72, 0.70, 1.0), metallic=0.76, roughness=0.42)

    # 14) Heavy Matte Black EPDM Marine Rubber (Rubrails, Bow Fenders, Tire Fenders)
    nrub = ec._fbm(S, S, 22, 3, seed=691)
    alb_rub = ec._srgb_mix((0.07, 0.075, 0.08), (0.14, 0.145, 0.15), nrub)
    mats["rubber_fender"] = ec.make_gltf_pbr(
        "Ship_RubberFender", alb_rub, 0.74 + (1.0 - nrub) * 0.16,
        ec._height_to_normal(nrub, 2.8), metallic=0.02, normal_strength=0.70)

    # 15) Glossy Coast Guard Patrol Hull Materials (Fiberglass Gelcoat)
    mats["patrol_white"] = ec.make_gltf_pbr(
        "Ship_PatrolWhite", base_color=(0.94, 0.95, 0.97, 1.0), roughness=0.18, coat=0.75)
    mats["patrol_orange"] = ec.make_gltf_pbr(
        "Ship_PatrolOrange", base_color=(0.96, 0.30, 0.06, 1.0), roughness=0.20, coat=0.68)
    mats["patrol_navy"] = ec.make_gltf_pbr(
        "Ship_PatrolNavy", base_color=(0.06, 0.16, 0.34, 1.0), roughness=0.20, coat=0.68)
    npd = ec._fbm(S, S, 36, 3, seed=695)
    alb_pd = ec._srgb_mix((0.46, 0.50, 0.54), (0.56, 0.60, 0.64), npd)
    mats["patrol_deck_grey"] = ec.make_gltf_pbr(
        "Ship_PatrolDeckGrey", alb_pd, 0.64 + (1.0 - npd) * 0.18,
        ec._height_to_normal(npd, 2.4), normal_strength=0.60)

    # 16) Aegean Fishing Boat (Taka) — Painted Wooden Plank Blue, Cream White & Varnished Teak
    plank_seam = (np.abs((yy * 10.0) % 1.0 - 0.5) > 0.475).astype(np.float32)
    grain = ec._fbm(S, S, 8, 4, seed=701, scale_y=4.0)
    h_plank = np.clip(0.6 + grain * 0.25 - plank_seam * 0.42, 0.0, 1.0)
    nrm_plank = ec._height_to_normal(h_plank, 3.0)
    alb_fb = ec._srgb_mix((0.11, 0.34, 0.60), (0.18, 0.45, 0.74), grain) * (1.0 - plank_seam[..., None] * 0.22)
    mats["fishing_blue"] = ec.make_gltf_pbr(
        "Ship_FishingBlue", alb_fb, 0.36 + plank_seam * 0.25, nrm_plank, coat=0.30, normal_strength=0.70)
    alb_fw = ec._srgb_mix((0.84, 0.83, 0.78), (0.93, 0.92, 0.88), grain) * (1.0 - plank_seam[..., None] * 0.15)
    mats["fishing_white"] = ec.make_gltf_pbr(
        "Ship_FishingWhite", alb_fw, 0.38 + plank_seam * 0.22, nrm_plank, coat=0.24, normal_strength=0.60)
    alb_tk = ec._srgb_mix((0.36, 0.21, 0.10), (0.54, 0.33, 0.16), grain) * (1.0 - plank_seam[..., None] * 0.38)
    mats["teak_wood"] = ec.make_gltf_pbr(
        "Ship_TeakWood", alb_tk, 0.36 + (1.0 - grain) * 0.18 + plank_seam * 0.25,
        nrm_plank, coat=0.38, normal_strength=0.75)

    # 17) Coast Guard SAR RIB — Textured Rescue Orange Hypalon + Dark Deep-V Fiberglass
    nhyp = ec._fbm(S, S, 30, 3, seed=711)
    alb_hyp = ec._srgb_mix((0.88, 0.26, 0.05), (0.98, 0.36, 0.08), nhyp)
    mats["rib_hypalon"] = ec.make_gltf_pbr(
        "Ship_RibHypalon", alb_hyp, 0.42 + (1.0 - nhyp) * 0.14,
        ec._height_to_normal(nhyp, 1.8), coat=0.18, normal_strength=0.45)
    mats["rib_hull_dark"] = ec.make_gltf_pbr(
        "Ship_RibHullDark", base_color=(0.12, 0.14, 0.17, 1.0), roughness=0.22, coat=0.62)

    # 18) Harbor Work Tug — Industrial Slate Steel Hull & Crimson Wheelhouse
    alb, rgh, nrm = _make_steel_hull_tex(S, (0.20, 0.24, 0.28), (0.29, 0.33, 0.37), seed=721,
                                         rust_amt=0.22, seam_str=0.26, streak_amt=0.20)
    mats["tug_slate"] = ec.make_gltf_pbr(
        "Ship_TugSlate", alb, rgh, nrm, metallic=0.34, normal_strength=0.90)
    alb, rgh, nrm = _make_steel_hull_tex(S, (0.58, 0.11, 0.10), (0.72, 0.16, 0.14), seed=726,
                                         rust_amt=0.08, seam_str=0.14, streak_amt=0.10)
    mats["tug_crimson"] = ec.make_gltf_pbr(
        "Ship_TugCrimson", alb, np.clip(rgh - 0.08, 0.28, 0.52), nrm, metallic=0.12, coat=0.25, normal_strength=0.55)

    # 19) Braided Hemp Mooring Rope
    twist = 0.5 + 0.5 * np.sin((xx * 18.0 + yy * 18.0) * 2.0 * math.pi)
    nrp = ec._fbm(S, S, 24, 3, seed=731)
    alb_rp = ec._srgb_mix((0.46, 0.37, 0.24), (0.68, 0.57, 0.39), twist * 0.65 + nrp * 0.35)
    mats["rope_hemp"] = ec.make_gltf_pbr(
        "Ship_RopeHemp", alb_rp, 0.86, ec._height_to_normal(twist * 0.7 + nrp * 0.3, 4.2), normal_strength=1.0)

    # 20) Maritime Bridge & Cabin Windows (ShipWin_* — sleek dark reflective glass + subtle warm night glow!)
    mats["ship_window"] = ec.make_gltf_pbr(
        "Ship_WindowGlass",
        base_color=(0.018, 0.042, 0.072, 1.0),
        metallic=0.22, roughness=0.04, coat=1.0,
        emission_color=(1.0, 0.82, 0.45, 1.0), emission_strength=0.045)

    mats["patrol_window"] = ec.make_gltf_pbr(
        "Ship_PatrolWindow",
        base_color=(0.014, 0.034, 0.058, 1.0),
        metallic=0.26, roughness=0.03, coat=1.0,
        emission_color=(0.76, 0.90, 1.0, 1.0), emission_strength=0.035)

    # 21) Emissive Marine Navigation & Strobe Lights
    mats["led_red"] = ec.make_gltf_pbr(
        "Ship_NavRed", base_color=(0.98, 0.14, 0.12, 1.0), roughness=0.10,
        emission_color=(1.0, 0.14, 0.10, 1.0), emission_strength=4.5)
    mats["led_green"] = ec.make_gltf_pbr(
        "Ship_NavGreen", base_color=(0.12, 0.96, 0.38, 1.0), roughness=0.10,
        emission_color=(0.10, 1.0, 0.38, 1.0), emission_strength=4.5)
    mats["led_white"] = ec.make_gltf_pbr(
        "Ship_NavWhite", base_color=(1.0, 0.97, 0.88, 1.0), roughness=0.10,
        emission_color=(1.0, 0.96, 0.84, 1.0), emission_strength=4.8)
    mats["led_blue"] = ec.make_gltf_pbr(
        "Ship_StrobeBlue", base_color=(0.04, 0.32, 1.0, 1.0), roughness=0.08,
        emission_color=(0.03, 0.36, 1.0, 1.0), emission_strength=3.6)
    mats["led_amber"] = ec.make_gltf_pbr(
        "Ship_StrobeAmber", base_color=(1.0, 0.44, 0.02, 1.0), roughness=0.08,
        emission_color=(1.0, 0.42, 0.02, 1.0), emission_strength=3.6)

    # 22) Preview-only ocean water surface (NOT exported in GLBs)
    mats["_preview_ocean"] = ec.make_gltf_pbr(
        "_PreviewOcean", base_color=(0.05, 0.24, 0.36, 0.30),
        metallic=0.04, roughness=0.18, coat=0.45, alpha_blend=True, double_sided=True)

    return mats


# ---------------------------------------------------------------------------
# Reusable Ship Geometry Primitives (Godot Coordinates -> Blender)
# ---------------------------------------------------------------------------
def _attach_to_local_pivot(obj, pivot_obj, local_pos_g=(0, 0, 0), rot_deg_g=(0, 0, 0)):
    """Parents obj directly to pivot_obj with identity parent_inverse (clean glTF pivot!)."""
    obj.parent = pivot_obj
    obj.matrix_parent_inverse = Matrix.Identity(4)
    obj.location = ec.g2b(local_pos_g)
    obj.rotation_mode = 'QUATERNION'
    obj.rotation_quaternion = ec.grot_to_bmat(rot_deg_g).to_quaternion()
    return obj


def add_sphere_g(name, pos_g, radius, mat, col, parent=None, segs=14, rings=10, scale_g=(1, 1, 1)):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=radius)
    if scale_g != (1, 1, 1):
        bmesh.ops.scale(bm, vec=Vector((scale_g[0], scale_g[2], scale_g[1])), verts=bm.verts)
    return ec.finalize_bmesh(name, bm, mat, col, parent, pos_g, smooth=True, smooth_angle_deg=55.0, uv_scale=1.0)


def add_torus_g(name, pos_g, r_maj, r_min, mat, col, parent=None, rot_deg_g=(0, 0, 0), n_maj=22, n_min=10):
    """Torus lying in Godot XZ plane (axis along local Godot Y)."""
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
                             smooth=True, smooth_angle_deg=55.0, uv_scale=1.5)


def add_tube_path(bm, pts_g, radius, segs=10, closed_loop=False, cap_ends=True, radii=None, mat_idx=0):
    """Sweeps a smooth circular tube along a 3D polyline in Godot coords into an existing bmesh."""
    pts = [ec.g2b(p) for p in pts_g]
    n = len(pts)
    if n < 2:
        return
    rings = []
    prev_side = None
    for k in range(n):
        if closed_loop:
            p_prev = pts[(k - 1) % n]
            p_next = pts[(k + 1) % n]
            tang = (p_next - p_prev)
        elif k == 0:
            tang = pts[1] - pts[0]
        elif k == n - 1:
            tang = pts[-1] - pts[-2]
        else:
            t1 = (pts[k] - pts[k - 1]).normalized()
            t2 = (pts[k + 1] - pts[k]).normalized()
            tang = t1 + t2
        if tang.length < 1e-6:
            tang = Vector((0, 1, 0))
        else:
            tang.normalize()
        if prev_side is None:
            up = Vector((0, 0, 1)) if abs(tang.z) < 0.90 else Vector((1, 0, 0))
            side = tang.cross(up).normalized()
        else:
            side = prev_side - tang * prev_side.dot(tang)
            if side.length < 1e-5:
                up = Vector((0, 0, 1)) if abs(tang.z) < 0.90 else Vector((1, 0, 0))
                side = tang.cross(up).normalized()
            else:
                side.normalize()
        prev_side = side
        binorm = tang.cross(side).normalized()
        rk = radii[k] if radii is not None else radius
        ring = []
        for i in range(segs):
            a = (i / segs) * 2.0 * math.pi
            radial = side * math.cos(a) + binorm * math.sin(a)
            ring.append(bm.verts.new(pts[k] + radial * rk))
        rings.append(ring)

    n_seg = n if closed_loop else n - 1
    for k in range(n_seg):
        kn = (k + 1) % n
        for i in range(segs):
            j = (i + 1) % segs
            try:
                f = bm.faces.new((rings[k][i], rings[kn][i], rings[kn][j], rings[k][j]))
                f.material_index = mat_idx
            except ValueError:
                pass
    if cap_ends and not closed_loop:
        try:
            f0 = bm.faces.new(list(reversed(rings[0])))
            f0.material_index = mat_idx
        except ValueError:
            pass
        try:
            f1 = bm.faces.new(rings[-1])
            f1.material_index = mat_idx
        except ValueError:
            pass


def add_d_rubrail(bm, pts_g, half_w, half_h, mat_idx=0):
    """Sweeps a realistic D-section black rubber fender rubrail along an outer sheer curve (Godot coords)."""
    pts = [ec.g2b(p) for p in pts_g]
    n = len(pts)
    if n < 2:
        return
    # Local 2D D-profile: (outward, vertical)
    prof = [
        (-0.02, -half_h),
        (half_w * 0.55, -half_h * 0.92),
        (half_w, -half_h * 0.45),
        (half_w, half_h * 0.45),
        (half_w * 0.55, half_h * 0.92),
        (-0.02, half_h),
    ]
    np_ = len(prof)
    rings = []
    for k in range(n):
        if k == 0:
            tang = (pts[1] - pts[0]).normalized()
        elif k == n - 1:
            tang = (pts[-1] - pts[-2]).normalized()
        else:
            tang = ((pts[k] - pts[k - 1]).normalized() + (pts[k + 1] - pts[k]).normalized())
            tang = tang.normalized() if tang.length > 1e-6 else Vector((0, 1, 0))
        up = Vector((0, 0, 1))
        # Outward horizontal normal (away from centerline x=0; at bow stem point forward +Y_blender)
        horiz = Vector((pts[k].x, 0.0, 0.0))
        if abs(pts[k].x) < 0.06:
            out_dir = Vector((0.0, 1.0 if pts[k].y > 0 else -1.0, 0.0))
        else:
            side = tang.cross(up)
            if side.length < 1e-5:
                out_dir = Vector((1.0 if pts[k].x >= 0 else -1.0, 0.0, 0.0))
            else:
                side.normalize()
                if side.x * pts[k].x < 0:
                    side = -side
                out_dir = side
        ring = [bm.verts.new(pts[k] + out_dir * ox + up * oz) for (ox, oz) in prof]
        rings.append(ring)
    for k in range(n - 1):
        for i in range(np_):
            j = (i + 1) % np_
            try:
                f = bm.faces.new((rings[k][i], rings[k + 1][i], rings[k + 1][j], rings[k][j]))
                f.material_index = mat_idx
            except ValueError:
                pass
    try:
        bm.faces.new(list(reversed(rings[0]))).material_index = mat_idx
        bm.faces.new(rings[-1]).material_index = mat_idx
    except ValueError:
        pass


def add_railing_run(bm, base_pts_g, height=0.95, r_top=0.024, r_mid=0.018, r_post=0.022,
                    mid_fracs=(0.48,), post_spacing=1.6, mat_idx=0):
    """Builds crisp tubular maritime railings (stanchions + top/mid rails) into bm."""
    if len(base_pts_g) < 2:
        return
    # Top & mid rails
    top_pts = [(p[0], p[1] + height, p[2]) for p in base_pts_g]
    add_tube_path(bm, top_pts, r_top, segs=8, mat_idx=mat_idx)
    for mf in mid_fracs:
        mid_pts = [(p[0], p[1] + height * mf, p[2]) for p in base_pts_g]
        add_tube_path(bm, mid_pts, r_mid, segs=7, mat_idx=mat_idx)
    # Stanchion posts at regular arc-length intervals + endpoints
    post_bases = [base_pts_g[0]]
    acc = 0.0
    for i in range(len(base_pts_g) - 1):
        a = Vector(base_pts_g[i])
        b = Vector(base_pts_g[i + 1])
        seg_l = (b - a).length
        if seg_l < 1e-4:
            continue
        cur = 0.0
        while cur + (post_spacing - acc) <= seg_l - 0.15:
            step = post_spacing - acc
            cur += step
            t = cur / seg_l
            p = a.lerp(b, t)
            post_bases.append((p.x, p.y, p.z))
            acc = 0.0
        acc += seg_l - cur
    post_bases.append(base_pts_g[-1])
    for pb in post_bases:
        add_tube_path(bm, [(pb[0], pb[1] - 0.03, pb[2]), (pb[0], pb[1] + height, pb[2])],
                      r_post, segs=7, mat_idx=mat_idx)


def add_marine_propeller(name, pos_g, radius, n_blades, mat_bronze, col, parent,
                         hub_r=0.22, hub_len=0.58, handedness=1.0, rot_deg_g=(0, 0, 0)):
    """Builds a sculpted multi-blade pitched & skewed hydrofoil marine propeller (axis along Godot +Z)."""
    bm = bmesh.new()
    # Tapered bronze hub + fairwater cone along local Blender -Y (= Godot +Z aft)
    hub_steps = 8
    hub_segs = 18
    hub_rings = []
    for k in range(hub_steps + 1):
        t = k / hub_steps
        y_b = lerp(hub_len * 0.42, -hub_len * 0.58, t)
        if t < 0.62:
            r = lerp(hub_r * 0.96, hub_r * 0.88, t / 0.62)
        else:
            u = (t - 0.62) / 0.38
            r = hub_r * 0.88 * max(0.06, math.cos(u * math.pi * 0.48))
        ring = []
        for i in range(hub_segs):
            a = (i / hub_segs) * 2.0 * math.pi
            ring.append(bm.verts.new((math.cos(a) * r, y_b, math.sin(a) * r)))
        hub_rings.append(ring)
    for k in range(hub_steps):
        for i in range(hub_segs):
            j = (i + 1) % hub_segs
            bm.faces.new((hub_rings[k][i], hub_rings[k + 1][i], hub_rings[k + 1][j], hub_rings[k][j]))
    bm.faces.new(list(reversed(hub_rings[0])))
    bm.faces.new(hub_rings[-1])

    # Sculpted pitched, skewed, cambered hydrofoil blades
    r_steps = 7
    c_segs = 8  # airfoil loop (leading -> suction -> trailing -> pressure)
    for bi in range(n_blades):
        base_ang = (bi / n_blades) * 2.0 * math.pi
        ca0, sa0 = math.cos(base_ang), math.sin(base_ang)
        # Blade radial & tangential unit vectors in Blender XZ plane (prop spins around Blender Y)
        er = Vector((ca0, 0.0, sa0))
        et = Vector((-sa0, 0.0, ca0)) * handedness
        ea = Vector((0.0, -1.0, 0.0))  # Aft (+Z Godot = -Y Blender)

        blade_rings = []
        for ir in range(r_steps + 1):
            u = ir / r_steps  # 0 at hub root -> 1 at blade tip
            r_cur = lerp(hub_r * 0.78, radius, u)
            # Kaplan/Wageningen-inspired wide skewed blade chord envelope
            chord = radius * (0.28 + 0.54 * math.sin(math.pow(u, 0.72) * math.pi * 0.92))
            if u > 0.96:
                chord *= 0.38
            thick = radius * lerp(0.065, 0.012, u)
            # Realistic helical pitch angle (steeper near hub, flatter near tip)
            pitch = math.radians(lerp(46.0, 22.0, u))
            skew_t = -radius * 0.22 * (u * u)  # graceful aft-swept skew
            rake_a = radius * 0.10 * u         # gentle aft rake
            # Local airfoil axes: chord dir & thickness normal
            ec_dir = (et * math.cos(pitch) + ea * math.sin(pitch)).normalized()
            en_dir = (-et * math.sin(pitch) + ea * math.cos(pitch)).normalized()
            center = er * r_cur + et * skew_t + ea * rake_a
            ring = []
            for ic in range(c_segs):
                th = (ic / c_segs) * 2.0 * math.pi
                # Symmetric/cambered foil section
                s_c = 0.5 * math.cos(th)       # [-0.5, +0.5] along chord
                s_t = 0.5 * math.sin(th) * (1.0 - 0.35 * s_c)  # sharper trailing edge
                camber = 0.06 * chord * (0.25 - s_c * s_c)
                pt = center + ec_dir * (s_c * chord) + en_dir * (s_t * thick + camber)
                ring.append(bm.verts.new(pt))
            blade_rings.append(ring)

        for ir in range(r_steps):
            for ic in range(c_segs):
                jn = (ic + 1) % c_segs
                bm.faces.new((blade_rings[ir][ic], blade_rings[ir + 1][ic],
                              blade_rings[ir + 1][jn], blade_rings[ir][jn]))
        bm.faces.new(blade_rings[-1])

    return ec.finalize_bmesh(name, bm, mat_bronze, col, parent, pos_g, rot_deg_g,
                             smooth=True, smooth_angle_deg=55.0, uv_scale=1.5)


def add_corrugated_container(name, pos_g, size_g, mat_body, mat_frame, col, parent, rot_deg_g=(0, 0, 0)):
    """Builds a realistic ISO shipping container with 3D corrugated steel ribs, corner posts & locking bars."""
    w, h, l = size_g  # Godot (X width, Y height, Z length)
    bm = bmesh.new()

    def box_part(cx, cy, cz, sx, sy, sz, m_idx):
        ret = bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=Vector((sx, sz, sy)), verts=ret['verts'])
        bmesh.ops.translate(bm, vec=ec.g2b((cx, cy, cz)), verts=ret['verts'])
        for v in ret['verts']:
            for f in v.link_faces:
                f.material_index = m_idx

    # Core recessed container body
    box_part(0.0, 0.0, 0.0, w - 0.08, h - 0.08, l - 0.08, 0)
    # Outer structural rails & 4 corner posts (darker frame trim)
    post = 0.11
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            box_part(sx * (w * 0.5 - post * 0.5), 0.0, sz * (l * 0.5 - post * 0.5), post, h, post, 1)
        for sy in (-1.0, 1.0):
            box_part(sx * (w * 0.5 - 0.055), sy * (h * 0.5 - 0.055), 0.0, 0.11, 0.11, l, 1)
    for sz in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            box_part(0.0, sy * (h * 0.5 - 0.055), sz * (l * 0.5 - 0.055), w, 0.11, 0.11, 1)

    # 3D Corrugated steel side ribs (port & starboard)
    n_ribs = max(8, int(l / 0.38))
    rib_span = l - 0.36
    rib_z = rib_span / (n_ribs * 2.1)
    for i in range(n_ribs):
        rz = lerp(-rib_span * 0.5 + rib_z, rib_span * 0.5 - rib_z, i / max(1, n_ribs - 1))
        for sx in (-1.0, 1.0):
            box_part(sx * (w * 0.5 - 0.02), 0.0, rz, 0.045, h - 0.22, rib_z, 0)
    # Roof corrugation ribs
    for i in range(0, n_ribs, 2):
        rz = lerp(-rib_span * 0.5 + rib_z, rib_span * 0.5 - rib_z, i / max(1, n_ribs - 1))
        box_part(0.0, h * 0.5 - 0.015, rz, w - 0.24, 0.035, rib_z * 1.1, 0)
    # Aft cargo door vertical locking bars
    for dx in (-0.52, -0.18, 0.18, 0.52):
        box_part(dx * (w * 0.5), 0.0, l * 0.5 - 0.01, 0.035, h - 0.24, 0.04, 1)

    obj = ec.finalize_bmesh(name, bm, mat_body, col, parent, pos_g, rot_deg_g,
                            smooth=False, uv_scale=0.35)
    ec.set_mat(obj, mat_frame, 1)
    return obj


def add_life_ring(name, pos_g, radius, mat_orange, mat_white, col, parent, rot_deg_g=(0, 0, 0)):
    """Marine rescue lifebuoy ring with 4 reflective white bands (ring lies in Godot XY plane by default)."""
    bm = bmesh.new()
    n_maj, n_min = 24, 10
    r_min = radius * 0.21
    rings = []
    for i in range(n_maj):
        a = (i / n_maj) * 2.0 * math.pi
        ca, sa = math.cos(a), math.sin(a)
        ring = []
        for j in range(n_min):
            b = (j / n_min) * 2.0 * math.pi
            rr = radius + r_min * math.cos(b)
            # In Blender coords: XY Godot -> XZ Blender
            ring.append(bm.verts.new((ca * rr, r_min * math.sin(b), sa * rr)))
        rings.append(ring)
    for i in range(n_maj):
        in_ = (i + 1) % n_maj
        # 4 white reflective bands at 0, 90, 180, 270 deg
        is_white = (i % (n_maj // 4) == 0)
        for j in range(n_min):
            jn = (j + 1) % n_min
            f = bm.faces.new((rings[i][j], rings[in_][j], rings[in_][jn], rings[i][jn]))
            f.material_index = 1 if is_white else 0
    obj = ec.finalize_bmesh(name, bm, mat_orange, col, parent, pos_g, rot_deg_g,
                            smooth=True, smooth_angle_deg=55.0, uv_scale=2.0)
    ec.set_mat(obj, mat_white, 1)
    return obj


def add_coiled_rope(name, pos_g, r_in, r_out, turns, mat_rope, col, parent, rot_deg_g=(0, 0, 0)):
    """Realistic flat spiral deck rope coil (lies on Godot XZ deck)."""
    bm = bmesh.new()
    n_pts = turns * 10
    pts = []
    rope_r = max(0.018, (r_out - r_in) / max(turns * 2.2, 1.0))
    for k in range(n_pts + 1):
        t = k / n_pts
        ang = t * turns * 2.0 * math.pi
        rr = lerp(r_in, r_out, t)
        pts.append((math.cos(ang) * rr, rope_r, math.sin(ang) * rr))
    add_tube_path(bm, pts, rope_r, segs=6)
    return ec.finalize_bmesh(name, bm, mat_rope, col, parent, pos_g, rot_deg_g,
                             smooth=True, smooth_angle_deg=55.0, uv_scale=4.0)


def add_tire_fender(name, pos_g, radius, thickness, mat_rubber, col, parent, rot_deg_g=(0, 0, 0)):
    """Chunky slung black rubber tire fender (axis along local Godot X)."""
    return add_torus_g(name, pos_g, radius, thickness, mat_rubber, col, parent,
                       rot_deg_g=(rot_deg_g[0], rot_deg_g[1], rot_deg_g[2] + 90.0), n_maj=14, n_min=7)


def add_bower_anchor(name, pos_g, scale_m, mat_iron, col, parent, rot_deg_g=(0, 0, 0)):
    """Sculpted Hall-type stockless ship bower anchor (shank + crown + twin pointed flukes)."""
    bm = bmesh.new()
    s = scale_m

    def part(cx, cy, cz, sx, sy, sz, rx=0.0, ry=0.0, rz=0.0):
        ret = bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=Vector((sx, sz, sy)), verts=ret['verts'])
        rot = ec.grot_to_bmat((rx, ry, rz)).to_4x4()
        bmesh.ops.transform(bm, matrix=Matrix.Translation(ec.g2b((cx, cy, cz))) @ rot, verts=ret['verts'])

    # Heavy tapered central shank
    part(0.0, 0.45 * s, 0.0, 0.14 * s, 1.05 * s, 0.16 * s)
    # Crown block at base
    part(0.0, -0.05 * s, 0.0, 0.30 * s, 0.24 * s, 0.82 * s)
    # Twin articulated angled flukes (pointed diamond blades)
    for sz in (-1.0, 1.0):
        part(0.08 * s, 0.26 * s, sz * 0.36 * s, 0.10 * s, 0.68 * s, 0.22 * s, rx=sz * -14.0, rz=-16.0)
        part(0.14 * s, 0.56 * s, sz * 0.42 * s, 0.06 * s, 0.24 * s, 0.14 * s, rx=sz * -18.0, rz=-22.0)
    # Shackle eye at top
    part(0.0, 0.96 * s, 0.0, 0.18 * s, 0.16 * s, 0.22 * s)
    return ec.finalize_bmesh(name, bm, mat_iron, col, parent, pos_g, rot_deg_g,
                             smooth=True, smooth_angle_deg=35.0, uv_scale=1.5)


# ===========================================================================
# VESSEL 1: MV ANATOLIA — 34 m Anchored Coastal Cargo / Container Freighter
# ===========================================================================
def build_mv_anatolia(mats):
    col = ec.make_col("Col_MV_Anatolia")
    root = ec.add_empty("MV_Anatolia_Root", (0, 0, 0), col, size=1.5)

    # ---- Parametric Naval Architecture Curves (z in [-17.0 (bow), +17.0 (stern)]) ----
    # Half-beam at deck sheer (max 3.90 m -> 7.80 m beam)
    c_beam = PchipCurve([
        (-17.0, 0.04),
        (-16.1, 1.05),
        (-14.5, 2.38),
        (-12.2, 3.38),
        (-9.2,  3.86),
        (-5.0,  3.90),
        (5.5,   3.90),
        (10.0,  3.78),
        (13.2,  3.42),
        (15.6,  2.96),
        (17.0,  2.55),
    ])
    # Waterline half-beam (finer entry bow, sleeker stern run!)
    c_wl_beam = PchipCurve([
        (-17.0, 0.02),
        (-16.2, 0.12),
        (-15.0, 1.15),
        (-13.0, 2.45),
        (-10.0, 3.55),
        (-6.0,  3.88),
        (5.5,   3.88),
        (9.5,   3.62),
        (12.6,  2.95),
        (14.8,  2.05),
        (16.3,  1.05),
        (17.0,  0.45),
    ])
    # Hull bottom / keel curve (y = -3.80 midbody, swept forefoot bow, counter overhang stern!)
    c_keel = PchipCurve([
        (-17.0,  2.40),   # Raked upper stem nose tip at z=-17.0
        (-16.2,  0.00),   # Stem crosses waterline at z=-16.2
        (-15.5, -2.25),   # Forefoot sweep into bulbous bow
        (-13.8, -3.55),
        (-10.5, -3.80),   # Full flat cargo keel
        (8.5,   -3.80),
        (11.2,  -3.10),   # Stern run sweeps up cleanly above propeller aperture!
        (13.6,  -1.85),
        (15.5,  -0.95),
        (17.0,  -0.25),   # Transom counter bottom
    ])
    # Deck sheer line (graceful raised forecastle z < -10.2, flat cargo deck midbody, slight stern sheer)
    c_sheer = PchipCurve([
        (-17.0, 5.10),
        (-14.2, 4.78),
        (-10.7, 4.62),
        (-10.1, 3.58),    # Crisp forecastle break step!
        (-8.5,  3.55),
        (12.0,  3.55),
        (15.2,  3.72),
        (17.0,  3.88),
    ])
    # Bilge fullness power (smaller = squarer cargo U-section, larger = finer V entry/run)
    c_bilge = PchipCurve([
        (-17.0, 0.90),
        (-13.5, 0.62),
        (-9.0,  0.22),
        (7.5,   0.22),
        (12.5,  0.58),
        (16.0,  0.80),
        (17.0,  0.88),
    ])

    def hull_x(z, y):
        ky = c_keel(z)
        sy = c_sheer(z)
        if y <= ky + 1e-4:
            return 0.0
        u = clamp((y - ky) / max(sy - ky, 0.08), 0.0, 1.0)
        b_top = c_beam(z)
        b_wl = min(b_top, c_wl_beam(z))
        # Height fraction where waterline sits
        u_wl = clamp((0.0 - ky) / max(sy - ky, 0.08), 0.05, 0.92)
        p = c_bilge(z)
        if u <= u_wl:
            s = u / max(u_wl, 1e-4)
            # Smooth U-bilge turn of bilge
            w = b_wl * (1.0 - (1.0 - s) ** (1.0 / max(p, 0.16)))
            # Gentle flat bottom width amidships
            return max(0.0, w)
        else:
            s = (u - u_wl) / max(1.0 - u_wl, 1e-4)
            # Graceful outward bow flare above waterline (exponentially flares near sheer!)
            flare_t = s * s * (3.0 - 2.0 * s)
            w = lerp(b_wl, b_top, flare_t)
            # Extra concave bow flare forward of z=-11
            if z < -10.8:
                f_k = smoothstep(-10.8, -15.8, z)
                w += f_k * 0.24 * math.sin(s * math.pi * 0.85) * s
            return max(0.0, w)

    # ---- 1) Sculpted Multi-Band Lofted Hull Mesh (4 flush material bands: zero z-fighting!) ----
    # Station Z samples (denser at curved bow flare, forecastle break, and stern run!)
    z_stations = (
        [-17.0, -16.8, -16.55, -16.25, -15.9, -15.5, -15.0, -14.4, -13.7, -12.9, -12.0, -11.1, -10.55, -10.15, -9.7, -9.0]
        + [-7.5, -5.5, -3.5, -1.5, 0.5, 2.5, 4.5, 6.5, 8.2]
        + [9.4, 10.4, 11.3, 12.2, 13.0, 13.8, 14.5, 15.2, 15.8, 16.4, 17.0]
    )
    # Fixed elevation bands so paint stripes sit razor-sharp and flush on curved hull!
    # Band 0: antifoul red (y < -0.15), Band 1: bio/rust [-0.15..+0.25], Band 2: white Plimsoll [+0.25..+0.39], Band 3: navy (> +0.39)
    def station_profile_ys(z):
        ky = c_keel(z)
        sy = c_sheer(z)
        # 14 vertical rings from keel to sheer with exact waterline band breaks!
        # Sub-waterline (6 rings), bio band (1), Plimsoll white (1), upper navy (5), gunwale cap (1)
        ys = []
        # Underwater rings mapped smoothly into [ky, min(sy, -0.15)]
        y_af_top = clamp(-0.15, ky, sy)
        for k in range(6):
            frac = k / 5.0
            # Cosine spacing near bilge turn for smooth curvature
            eased = 1.0 - math.cos(frac * math.pi * 0.5)
            ys.append(lerp(ky, y_af_top, eased))
        ys.append(clamp(0.25, ky, sy))   # idx 6: top of bio-slime/rust band
        ys.append(clamp(0.39, ky, sy))   # idx 7: top of white Plimsoll stripe
        y_nav_bot = ys[-1]
        for k in range(1, 6):
            ys.append(lerp(y_nav_bot, sy, k / 5.0))  # idx 8..12: navy freeboard up to sheer
        return ys  # 13 vertical samples per station

    bm_hull = bmesh.new()
    stbd_grid = []
    port_grid = []
    for z in z_stations:
        ys = station_profile_ys(z)
        s_col = []
        p_col = []
        for idx, y in enumerate(ys):
            xw = 0.0 if idx == 0 else hull_x(z, y)
            if xw < 0.004:
                v = bm_hull.verts.new(ec.g2b((0.0, y, z)))
                s_col.append(v)
                p_col.append(v)
            else:
                s_col.append(bm_hull.verts.new(ec.g2b((xw, y, z))))
                p_col.append(bm_hull.verts.new(ec.g2b((-xw, y, z))))
        stbd_grid.append(s_col)
        port_grid.append(p_col)

    def add_quad_safe(bm, verts, mat_idx):
        uniq = []
        for v in verts:
            if not uniq or uniq[-1] != v:
                uniq.append(v)
        if len(uniq) > 1 and uniq[0] == uniq[-1]:
            uniq.pop()
        if len(uniq) >= 3:
            try:
                f = bm.faces.new(uniq)
                f.material_index = mat_idx
            except ValueError:
                pass

    n_z = len(z_stations)
    n_y = len(stbd_grid[0])
    for iz in range(n_z - 1):
        for iy in range(n_y - 1):
            if iy < 5:
                m_idx = 0  # antifoul red
            elif iy == 5:
                m_idx = 1  # tidal bio/rust band
            elif iy == 6:
                m_idx = 2  # crisp white Plimsoll stripe
            else:
                m_idx = 3  # dark navy freeboard
            # Starboard hull side
            add_quad_safe(bm_hull, (stbd_grid[iz][iy], stbd_grid[iz + 1][iy],
                                    stbd_grid[iz + 1][iy + 1], stbd_grid[iz][iy + 1]), m_idx)
            # Port hull side (reversed winding for outward normals)
            add_quad_safe(bm_hull, (port_grid[iz + 1][iy], port_grid[iz][iy],
                                    port_grid[iz][iy + 1], port_grid[iz + 1][iy + 1]), m_idx)

    # Close stern transom cleanly across port->stbd at iz = n_z - 1
    for iy in range(n_y - 1):
        m_idx = 0 if iy < 5 else (1 if iy == 5 else (2 if iy == 6 else 3))
        add_quad_safe(bm_hull, (port_grid[-1][iy], stbd_grid[-1][iy],
                                stbd_grid[-1][iy + 1], port_grid[-1][iy + 1]), m_idx)

    # Close main deck & forecastle deck top cap (mat 4 = deck_steel_grey)
    for iz in range(n_z - 1):
        add_quad_safe(bm_hull, (port_grid[iz][-1], port_grid[iz + 1][-1],
                                stbd_grid[iz + 1][-1], stbd_grid[iz][-1]), 4)

    hull_obj = ec.finalize_bmesh("Anatolia_Hull", bm_hull, mats["hull_antifoul_red"], col, root,
                                 smooth=True, smooth_angle_deg=34.0, uv_scale=0.18)
    ec.set_mat(hull_obj, mats["hull_waterline_bio"], 1)
    ec.set_mat(hull_obj, mats["hull_plimsoll_white"], 2)
    ec.set_mat(hull_obj, mats["hull_navy"], 3)
    ec.set_mat(hull_obj, mats["deck_steel_grey"], 4)

    # ---- 2) Sculpted Bulbous Bow (smooth rounded elliptical bulb protruding to z = -17.82, y = -2.4..-1.0) ----
    bm_bulb = bmesh.new()
    b_rings = []
    n_bu, n_bv = 16, 18
    for iu in range(n_bu + 1):
        t = iu / n_bu  # 0 at bulb nose (-17.82), 1 buried inside bow (-13.6)
        zb = lerp(-17.82, -13.60, t)
        # Smooth rounded elliptical maritime bulb nose (blunt hemispherical nose -> smooth fairing into stem)
        if t < 0.36:
            s = t / 0.36
            ell = math.sqrt(max(0.0, 1.0 - (1.0 - s) ** 2))
            rad_x = 0.86 * ell
            rad_y = 0.78 * ell
        else:
            s = (t - 0.36) / 0.64
            rad_x = lerp(0.86, 1.38, s * s)
            rad_y = lerp(0.78, 1.28, s)
        cy = lerp(-1.75, -2.02, t)
        ring = []
        for iv in range(n_bv):
            a = (iv / n_bv) * 2.0 * math.pi
            px = math.cos(a) * rad_x
            py = cy + math.sin(a) * rad_y
            py = max(py, -3.55)
            ring.append(bm_bulb.verts.new(ec.g2b((px, py, zb))))
        b_rings.append(ring)
    nose_v = bm_bulb.verts.new(ec.g2b((0.0, -1.75, -17.83)))
    for iv in range(n_bv):
        jn = (iv + 1) % n_bv
        bm_bulb.faces.new((nose_v, b_rings[1][jn], b_rings[1][iv]))
    for iu in range(1, n_bu):
        for iv in range(n_bv):
            jn = (iv + 1) % n_bv
            bm_bulb.faces.new((b_rings[iu][iv], b_rings[iu][jn], b_rings[iu + 1][jn], b_rings[iu + 1][iv]))
    bm_bulb.faces.new(b_rings[-1])
    ec.finalize_bmesh("Anatolia_BulbousBow", bm_bulb, mats["hull_antifoul_red"], col, root,
                      smooth=True, smooth_angle_deg=55.0, uv_scale=0.25)

    # ---- 3) Underwater Stern Skeg, Propeller Bossing, 4-Blade Bronze Prop, Steel Rudder & Bilge Keels ----
    bm_skeg = bmesh.new()
    skeg_z = [8.2, 9.8, 11.4, 12.8, 14.0, 14.65, 14.92]
    sk_rings = []
    def skeg_params(zs):
        t = clamp((zs - 8.2) / (14.92 - 8.2), 0.0, 1.0)
        y_bot = lerp(-3.76, -3.48, t)
        y_top = lerp(-2.10, -1.00, t)
        # Streamlined aft taper on final sternpost edge
        aft_taper = 1.0 - 0.55 * smoothstep(14.0, 14.92, zs)
        hw_b = lerp(0.54, 0.22, t) * aft_taper
        hw_t = lerp(0.74, 0.34, t) * aft_taper
        return y_bot, y_top, hw_b, hw_t

    for zs in skeg_z:
        y_bot, y_top, hw_b, hw_t = skeg_params(zs)
        pts_sec = [
            (0.0, y_bot - 0.04, zs),
            (hw_b, y_bot + 0.24, zs),
            (hw_t, y_top, zs),
            (0.0, y_top + 0.16, zs),
            (-hw_t, y_top, zs),
            (-hw_b, y_bot + 0.24, zs),
        ]
        sk_rings.append([bm_skeg.verts.new(ec.g2b(p)) for p in pts_sec])
    for k in range(len(sk_rings) - 1):
        for i in range(6):
            j = (i + 1) % 6
            bm_skeg.faces.new((sk_rings[k][i], sk_rings[k + 1][i], sk_rings[k + 1][j], sk_rings[k][j]))
    bm_skeg.faces.new(list(reversed(sk_rings[0])))
    bm_skeg.faces.new(sk_rings[-1])
    # Rudder shoe solepiece extending aft from bottom of skeg directly beneath rudder pintle
    add_tube_path(bm_skeg, [(0.0, -3.56, 13.7), (0.0, -3.56, 16.40)], 0.135, segs=10)
    ec.finalize_bmesh("Anatolia_SternSkeg", bm_skeg, mats["hull_antifoul_red"], col, root,
                      smooth=True, smooth_angle_deg=38.0, uv_scale=0.35)

    # Stern tube bossing & stainless tailshaft (y = -2.45 for crisp tip clearance above solepiece!)
    ec.add_cyl("Anatolia_SternBossing", 0.34, 0.27, 1.35, (0.0, -2.45, 14.35),
               mats["hull_antifoul_red"], col, root, rot_deg_g=(90, 0, 0), segs=18)
    ec.add_cyl("Anatolia_Tailshaft", 0.125, 0.125, 0.92, (0.0, -2.45, 14.96),
               mats["stainless"], col, root, rot_deg_g=(90, 0, 0), segs=16)

    # 4-Blade Sculpted Bronze Marine Propeller at (0.0, -2.45, 15.22)
    add_marine_propeller("Anatolia_Propeller", (0.0, -2.45, 15.22), radius=0.92, n_blades=4,
                         mat_bronze=mats["bronze_prop"], col=col, parent=root, hub_r=0.22, hub_len=0.60)

    # Hydrofoil Balanced Steel Rudder Blade (NACA-0018 profile!) + Cleanly Seated Stock + Bottom Pintle
    bm_rud = bmesh.new()
    rud_ys = [-3.46, -3.05, -2.30, -1.55, -1.12]
    rud_rings = []
    foil_u = [0.0, 0.10, 0.28, 0.52, 0.78, 1.0, 0.78, 0.52, 0.28, 0.10]
    foil_s = [0.0, 0.85, 1.00, 0.82, 0.44, 0.0, -0.44, -0.82, -1.00, -0.85]
    for ry in rud_ys:
        t = (ry - rud_ys[0]) / (rud_ys[-1] - rud_ys[0])
        z_le = lerp(16.04, 15.94, t)
        z_te = lerp(16.94, 17.02, t)
        max_hw = lerp(0.155, 0.175, math.sin(t * math.pi * 0.8 + 0.2))
        ring = []
        for fu, fs in zip(foil_u, foil_s):
            rz = lerp(z_le, z_te, fu)
            rx = fs * max_hw
            ring.append(bm_rud.verts.new(ec.g2b((rx, ry, rz))))
        rud_rings.append(ring)
    for k in range(len(rud_rings) - 1):
        nr = len(rud_rings[k])
        for i in range(nr):
            j = (i + 1) % nr
            bm_rud.faces.new((rud_rings[k][i], rud_rings[k + 1][i], rud_rings[k + 1][j], rud_rings[k][j]))
    bm_rud.faces.new(list(reversed(rud_rings[0])))
    bm_rud.faces.new(rud_rings[-1])
    ec.finalize_bmesh("Anatolia_RudderBlade", bm_rud, mats["hull_antifoul_red"], col, root,
                      smooth=True, smooth_angle_deg=42.0, uv_scale=0.5)
    # Rudder stock centered squarely inside foil max thickness (z=16.34, r=0.125 < 0.175!) + hull trunk collar + pintle pin!
    ec.add_cyl("Anatolia_RudderStock", 0.125, 0.125, 0.82, (0.0, -0.78, 16.34),
               mats["steel_dark"], col, root, segs=14)
    ec.add_cyl("Anatolia_RudderTrunkCollar", 0.22, 0.20, 0.18, (0.0, -0.58, 16.34),
               mats["hull_antifoul_red"], col, root, segs=14)
    ec.add_cyl("Anatolia_RudderPintle", 0.085, 0.085, 0.24, (0.0, -3.50, 16.34),
               mats["steel_dark"], col, root, segs=12)

    # Port & Starboard Bilge Keels (anti-roll fins along midbody turn of bilge) + Sacrificial Zinc Anodes
    bm_bk = bmesh.new()
    for side in (-1.0, 1.0):
        bk_z = [-8.2, -6.5, 0.0, 5.5, 7.2]
        bk_rings = []
        for k, zb in enumerate(bk_z):
            h_fin = 0.03 if k in (0, len(bk_z) - 1) else 0.34
            bx = hull_x(zb, -3.28)
            in_p = Vector((side * (bx - 0.12), -3.28, zb))
            out_p = Vector((side * (bx + h_fin * 0.72), -3.28 - h_fin * 0.68, zb))
            n_perp = Vector((-side * 0.68, -0.72, 0.0)) * 0.032
            ring = [
                bm_bk.verts.new(ec.g2b(in_p + n_perp)),
                bm_bk.verts.new(ec.g2b(out_p + n_perp * 0.5)),
                bm_bk.verts.new(ec.g2b(out_p - n_perp * 0.5)),
                bm_bk.verts.new(ec.g2b(in_p - n_perp)),
            ]
            bk_rings.append(ring)
        for k in range(len(bk_rings) - 1):
            for i in range(4):
                j = (i + 1) % 4
                bm_bk.faces.new((bk_rings[k][i], bk_rings[k + 1][i], bk_rings[k + 1][j], bk_rings[k][j]))
        bm_bk.faces.new(list(reversed(bk_rings[0])))
        bm_bk.faces.new(bk_rings[-1])
    ec.finalize_bmesh("Anatolia_BilgeKeels", bm_bk, mats["hull_antifoul_red"], col, root,
                      smooth=True, smooth_angle_deg=35.0, uv_scale=0.5)

    # Zinc sacrificial anodes mounted cleanly flush along both sides of skeg & rudder!
    bm_an = bmesh.new()
    for side in (-1.0, 1.0):
        for az, ay in [(11.8, -2.85), (12.9, -2.68), (13.9, -2.45)]:
            yb, yt, hwb, hwt = skeg_params(az)
            f_y = clamp((ay - (yb + 0.24)) / max(yt - (yb + 0.24), 0.1), 0.0, 1.0)
            ax = lerp(hwb, hwt, f_y) + 0.015
            ret = bmesh.ops.create_cube(bm_an, size=1.0)
            bmesh.ops.scale(bm_an, vec=Vector((0.055, 0.34, 0.10)), verts=ret['verts'])
            bmesh.ops.translate(bm_an, vec=ec.g2b((side * ax, ay, az)), verts=ret['verts'])
        # Rudder blade sacrificial anode
        ret = bmesh.ops.create_cube(bm_an, size=1.0)
        bmesh.ops.scale(bm_an, vec=Vector((0.055, 0.32, 0.10)), verts=ret['verts'])
        bmesh.ops.translate(bm_an, vec=ec.g2b((side * 0.165, -2.25, 16.44)), verts=ret['verts'])
    ec.finalize_bmesh("Anatolia_ZincAnodes", bm_an, mats["anode_zinc"], col, root, smooth=False, uv_scale=2.0)

    # ---- 4) Hull Gunwale Bulwark Coaming, Hawsepipe Bolsters, Rust Streaks & Bower Anchors ----
    # Solid curved bow bulwark around forecastle & stern poop gunwale
    bm_bul = bmesh.new()
    # Forecastle curved steel parapet (z = -17.0..-10.6, height +0.58 m above forecastle sheer)
    fcs_zs = [-17.0, -16.4, -15.6, -14.6, -13.4, -12.1, -10.8]
    for side in (-1.0, 1.0):
        w_rings = []
        for zf in fcs_zs:
            sy = c_sheer(zf)
            xw = max(0.02, hull_x(zf, sy))
            h_bul = 0.62 if zf < -15.0 else 0.48
            t_bul = 0.14
            xo = side * xw
            xi = side * max(0.0, xw - t_bul)
            w_rings.append([
                bm_bul.verts.new(ec.g2b((xo, sy - 0.08, zf))),
                bm_bul.verts.new(ec.g2b((xo, sy + h_bul, zf))),
                bm_bul.verts.new(ec.g2b((xi, sy + h_bul, zf))),
                bm_bul.verts.new(ec.g2b((xi, sy - 0.04, zf))),
            ])
        for k in range(len(w_rings) - 1):
            for i in range(4):
                j = (i + 1) % 4
                bm_bul.faces.new((w_rings[k][i], w_rings[k + 1][i], w_rings[k + 1][j], w_rings[k][j]))
        bm_bul.faces.new(list(reversed(w_rings[0])))
        bm_bul.faces.new(w_rings[-1])
    # Main deck side toe-rail coaming (z = -10.1..+16.8)
    md_zs = [-10.0, -6.0, 0.0, 6.0, 10.0, 13.5, 16.9]
    for side in (-1.0, 1.0):
        m_rings = []
        for zm in md_zs:
            sy = c_sheer(zm)
            xw = hull_x(zm, sy)
            m_rings.append([
                bm_bul.verts.new(ec.g2b((side * xw, sy - 0.05, zm))),
                bm_bul.verts.new(ec.g2b((side * xw, sy + 0.28, zm))),
                bm_bul.verts.new(ec.g2b((side * (xw - 0.14), sy + 0.28, zm))),
                bm_bul.verts.new(ec.g2b((side * (xw - 0.14), sy - 0.04, zm))),
            ])
        for k in range(len(m_rings) - 1):
            for i in range(4):
                j = (i + 1) % 4
                bm_bul.faces.new((m_rings[k][i], m_rings[k + 1][i], m_rings[k + 1][j], m_rings[k][j]))
        bm_bul.faces.new(list(reversed(m_rings[0])))
        bm_bul.faces.new(m_rings[-1])
    ec.finalize_bmesh("Anatolia_Bulwarks", bm_bul, mats["hull_navy"], col, root,
                      smooth=True, smooth_angle_deg=32.0, uv_scale=0.35)

    # Hawsepipe anchor bolsters, rust streaks, heavy black bower anchors & starboard hanging chain stub
    z_hawse, y_hawse = -14.15, 2.55
    x_hawse = hull_x(z_hawse, y_hawse)
    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        # Approximate local bow flare yaw angle from hull_x derivative
        dx_dz = (hull_x(z_hawse + 0.4, y_hawse) - hull_x(z_hawse - 0.4, y_hawse)) / 0.8
        yaw_deg = side * math.degrees(math.atan2(dx_dz, 1.0))
        # Raised steel hawsepipe bolster & pocket lip flush on bow cheek
        ec.add_cyl(f"Anatolia_HawseBolster_{tag}", 0.42, 0.36, 0.26,
                   (side * (x_hawse - 0.02), y_hawse, z_hawse),
                   mats["steel_dark"], col, root, rot_deg_g=(0, yaw_deg, side * 82.0), segs=16)
        # Subtle rust streak conformed flush onto the curved bow hull (zero protruding box corners!)
        bm_rs = bmesh.new()
        rs_ys = [y_hawse - 0.10, y_hawse - 0.55, y_hawse - 1.05, y_hawse - 1.55, y_hawse - 1.95]
        rs_zs = [z_hawse - 0.30, z_hawse, z_hawse + 0.30]
        rs_g = []
        for ry in rs_ys:
            row = []
            for rz in rs_zs:
                rx = side * (hull_x(rz, ry) + 0.015)
                row.append(bm_rs.verts.new(ec.g2b((rx, ry, rz))))
            rs_g.append(row)
        for iy in range(len(rs_ys) - 1):
            for iz in range(len(rs_zs) - 1):
                if side > 0:
                    bm_rs.faces.new((rs_g[iy][iz], rs_g[iy][iz + 1], rs_g[iy + 1][iz + 1], rs_g[iy + 1][iz]))
                else:
                    bm_rs.faces.new((rs_g[iy][iz + 1], rs_g[iy][iz], rs_g[iy + 1][iz], rs_g[iy + 1][iz + 1]))
        ec.finalize_bmesh(f"Anatolia_HawseRust_{tag}", bm_rs, mats["hawse_rust"], col, root, smooth=True, uv_scale=1.0)
        # Forged black stockless bower anchor tucked snugly into curved bow pocket
        add_bower_anchor(f"Anatolia_Anchor_{tag}",
                         (side * (hull_x(z_hawse + 0.06, y_hawse - 0.65) + 0.16), y_hawse - 0.68, z_hawse + 0.06),
                         scale_m=1.12, mat_iron=mats["anchor_iron"], col=col, parent=root,
                         rot_deg_g=(6.0, -yaw_deg + (0 if side > 0 else 180), side * -18.0))

    # Starboard hanging forged anchor chain stub (linked 3D chain links emerging from hawsepipe to y=-1.8 m)
    bm_ch = bmesh.new()
    n_links = 22
    for li in range(n_links):
        cy = lerp(y_hawse - 0.10, -1.85, li / (n_links - 1))
        cx = x_hawse + 0.18 + max(0.0, (y_hawse - cy) * 0.04)
        cz = z_hawse - 0.06
        rot_y = 0.0 if li % 2 == 0 else math.pi * 0.5
        n_m, n_s = 12, 6
        r_maj, r_min = 0.105, 0.036
        rings = []
        for i in range(n_m):
            a = (i / n_m) * 2.0 * math.pi
            lx = math.cos(a) * r_maj * 0.72
            lz = math.sin(a) * r_maj * 1.18
            ring = []
            for j in range(n_s):
                b = (j / n_s) * 2.0 * math.pi
                px = lx + math.cos(a) * r_min * math.cos(b)
                py = r_min * math.sin(b)
                pz = lz + math.sin(a) * r_min * math.cos(b)
                # Rotate alternating link 90 deg around vertical Z_blender
                rx = px * math.cos(rot_y) - py * math.sin(rot_y)
                ry = px * math.sin(rot_y) + py * math.cos(rot_y)
                ring.append(bm_ch.verts.new(ec.g2b((cx + rx, cy + pz, cz + ry))))
            rings.append(ring)
        for i in range(n_m):
            in_ = (i + 1) % n_m
            for j in range(n_s):
                jn = (j + 1) % n_s
                bm_ch.faces.new((rings[i][j], rings[in_][j], rings[in_][jn], rings[i][jn]))
    ec.finalize_bmesh("Anatolia_AnchorChainStub", bm_ch, mats["anchor_iron"], col, root,
                      smooth=True, smooth_angle_deg=55.0, uv_scale=2.0)

    # ---- 5) Forecastle Deck Hardware: Windlass Winches, Mooring Bitts, Breakwater & Bow Foremast ----
    # V-shaped steel breakwater wave shield at aft edge of forecastle (z = -11.0)
    for side in (-1.0, 1.0):
        ec.add_box(f"Anatolia_Breakwater_{'P' if side < 0 else 'S'}", (2.65, 0.78, 0.14),
                   (side * 1.25, c_sheer(-11.2) + 0.36, -11.15),
                   mats["hull_navy"], col, root, rot_deg_g=(0, side * 16.0, 0), bevel=0.02)

    # Twin hydraulic anchor windlass winches (z = -13.6)
    yf_w = c_sheer(-13.6)
    ec.add_box("Anatolia_WindlassBed", (2.8, 0.22, 1.25), (0.0, yf_w + 0.10, -13.6),
               mats["steel_dark"], col, root, bevel=0.02)
    ec.add_cyl("Anatolia_WindlassDrumShaft", 0.16, 0.16, 3.15, (0.0, yf_w + 0.62, -13.6),
               mats["anchor_iron"], col, root, rot_deg_g=(0, 0, 90), segs=14)
    for sx in (-1.35, -0.62, 0.62, 1.35):
        r_d = 0.34 if abs(sx) < 1.0 else 0.26
        ec.add_cyl(f"Anatolia_WindlassDrum_{sx:.1f}", r_d, r_d, 0.36, (sx, yf_w + 0.62, -13.6),
                   mats["anchor_iron"], col, root, rot_deg_g=(0, 0, 90), segs=16)
    for sx in (-0.95, 0.95):
        ec.add_box(f"Anatolia_WindlassFrame_{sx:.1f}", (0.24, 0.85, 0.95), (sx, yf_w + 0.45, -13.6),
                   mats["hull_navy"], col, root, bevel=0.02)
    ec.add_box("Anatolia_WindlassMotor", (0.72, 0.62, 0.65), (0.0, yf_w + 0.52, -13.55),
               mats["maritime_orange"], col, root, bevel=0.03)

    # Twin heavy double-post mooring bitts (forecastle + aft poop deck)
    for b_name, bx, bz in [
        ("FcsL", -2.15, -12.4), ("FcsR", 2.15, -12.4),
        ("AftL", -2.45, 15.1),  ("AftR", 2.45, 15.1),
    ]:
        by = c_sheer(bz)
        ec.add_box(f"Anatolia_BittBase_{b_name}", (0.42, 0.10, 0.95), (bx, by + 0.05, bz),
                   mats["anchor_iron"], col, root)
        for dz in (-0.28, 0.28):
            ec.add_cyl(f"Anatolia_BittPost_{b_name}_{dz:.1f}", 0.12, 0.12, 0.58, (bx, by + 0.34, bz + dz),
                       mats["anchor_iron"], col, root, segs=12)
            ec.add_cyl(f"Anatolia_BittCap_{b_name}_{dz:.1f}", 0.16, 0.16, 0.07, (bx, by + 0.62, bz + dz),
                       mats["anchor_iron"], col, root, segs=12)

    # Coiled mooring hawsers on forecastle & stern
    add_coiled_rope("Anatolia_BowRopeL", (-1.35, c_sheer(-15.0), -15.0), 0.15, 0.52, 4, mats["rope_hemp"], col, root)
    add_coiled_rope("Anatolia_SternRopeR", (1.45, c_sheer(15.6), 15.6), 0.16, 0.58, 4, mats["rope_hemp"], col, root)

    # Bow Foremast at z = -15.3 with angled stays & white bow anchor nav light
    yf_m = c_sheer(-15.3)
    ec.add_cyl("Anatolia_BowForemast", 0.11, 0.055, 3.65, (0.0, yf_m + 1.82, -15.3),
               mats["super_white"], col, root, segs=12)
    ec.add_box("Anatolia_BowMastCross", (1.25, 0.07, 0.07), (0.0, yf_m + 3.05, -15.3),
               mats["super_white"], col, root)
    ec.add_strut("Anatolia_BowMastStayL", (0.0, yf_m + 2.85, -15.3), (-0.85, yf_m + 0.05, -14.7),
                 0.025, mats["super_white"], col, root, segs=8)
    ec.add_strut("Anatolia_BowMastStayR", (0.0, yf_m + 2.85, -15.3), (0.85, yf_m + 0.05, -14.7),
                 0.025, mats["super_white"], col, root, segs=8)
    add_sphere_g("Anatolia_NavLight_Bow", (0.0, yf_m + 3.74, -15.3), 0.15, mats["led_white"], col, root)

    # ---- 6) Raised Cargo Hatch Coamings & Stacked Corrugated Shipping Containers ----
    # Forward & Aft cargo hold hatch coamings (z = -9.6..-3.8 and -3.2..+2.8)
    ec.add_box("Anatolia_HatchCoamingFwd", (5.95, 0.54, 6.20), (0.0, 3.80, -6.65),
               mats["hatch_steel"], col, root, bevel=0.03)
    ec.add_box("Anatolia_HatchCoamingAft", (5.95, 0.54, 6.20), (0.0, 3.80, -0.25),
               mats["hatch_steel"], col, root, bevel=0.03)
    # Hatch cover panel ribs + side lashing stanchions
    for cz in (-6.65, -0.25):
        ec.add_box(f"Anatolia_HatchLip_{cz:.1f}", (6.15, 0.09, 6.38), (0.0, 4.05, cz),
                   mats["steel_dark"], col, root)

    # Stacked Corrugated Steel Shipping Containers (20-ft coastal scale: 2.38W x 2.28H x 5.80L)
    # Bottom tier sits cleanly on y = 4.09 -> center y = 5.23; Top tier center y = 7.53 (top = 8.67 < bridge eye y=9.9!)
    cont_layout = [
        ("Cont_FwdP1", (-1.42, 5.23, -6.65), mats["cont_orange"]),
        ("Cont_FwdS1", ( 1.42, 5.23, -6.65), mats["cont_navy"]),
        ("Cont_FwdP2", (-1.42, 7.53, -6.65), mats["cont_teal"]),
        ("Cont_FwdS2", ( 1.42, 7.53, -6.65), mats["cont_red"]),
        ("Cont_AftP1", (-1.42, 5.23, -0.25), mats["cont_navy"]),
        ("Cont_AftS1", ( 1.42, 5.23, -0.25), mats["cont_orange"]),
    ]
    for cname, cpos, cmat in cont_layout:
        add_corrugated_container(cname, cpos, (2.38, 2.28, 5.80), cmat, mats["steel_dark"], col, root)

    # Aft deck cross walkway & stores gantry between containers and superstructure (z = +4.4)
    ec.add_box("Anatolia_MidDeckHatch", (4.8, 0.42, 2.6), (0.0, 3.76, 4.55), mats["hatch_steel"], col, root, bevel=0.02)

    # ---- 7) Aft Multi-Tier Bridge Superstructure (z = +6.5..+13.6, y = 3.55..10.95) ----
    # Tier 1: Main Accommodation Deckhouse (y = 3.55..6.35, z = 6.6..13.6, W = 6.30)
    ec.add_box("Anatolia_SuperTier1", (6.30, 2.80, 7.00), (0.0, 4.95, 10.10),
               mats["super_white"], col, root, bevel=0.05)
    # Tier 1 aft deck overhang & watertight side doors
    for side in (-1.0, 1.0):
        ec.add_box(f"Anatolia_DoorT1_{'P' if side < 0 else 'S'}", (0.10, 1.75, 0.82),
                   (side * 3.15, 4.55, 7.80), mats["steel_dark"], col, root)
        ec.add_box(f"Anatolia_DoorTrimT1_{'P' if side < 0 else 'S'}", (0.12, 0.35, 0.50),
                   (side * 3.15, 5.05, 7.80), mats["maritime_orange"], col, root)

    # Tier 2: Officer / Boat Deck (y = 6.35..8.65, z = 7.3..12.8, W = 5.45)
    ec.add_box("Anatolia_SuperTier2", (5.45, 2.30, 5.50), (0.0, 7.50, 10.05),
               mats["super_white"], col, root, bevel=0.05)
    # Boat deck walkway floor slab extending out to lifeboat davits (W = 6.50)
    ec.add_box("Anatolia_BoatDeckSlab", (6.50, 0.14, 7.20), (0.0, 6.38, 10.15),
               mats["deck_steel_grey"], col, root, bevel=0.02)

    # Tier 3: Navigation Bridge & Wide Bridge Wings (y = 8.65..10.95, z = 7.6..11.4)
    # Bridge deck platform slab extending to full wingtip width (W = 7.96 m -> x in [-3.98, +3.98])
    ec.add_box("Anatolia_BridgeDeckSlab", (7.96, 0.16, 3.85), (0.0, 8.70, 9.55),
               mats["deck_steel_grey"], col, root, bevel=0.02)
    # Cantilevered wing support brackets underneath port & stbd wings
    for side in (-1.0, 1.0):
        for zb in (8.15, 10.95):
            ec.add_strut(f"Anatolia_WingBrace_{'P' if side < 0 else 'S'}_{zb:.1f}",
                         (side * 2.70, 7.65, zb), (side * 3.82, 8.66, zb),
                         0.09, mats["super_white"], col, root, segs=8)

    # Sculpted Forward-Raked Wheelhouse Shell (angled front wall like real ocean freighters!)
    bm_wh = bmesh.new()
    # Base rectangle at y=8.75 (z=7.75..11.35, x=±2.72); Roof at y=10.95 (z=7.35..11.35, x=±2.82 — raked forward!)
    b0 = bm_wh.verts.new(ec.g2b((-2.72, 8.75, 7.75)))
    b1 = bm_wh.verts.new(ec.g2b(( 2.72, 8.75, 7.75)))
    b2 = bm_wh.verts.new(ec.g2b(( 2.72, 8.75, 11.35)))
    b3 = bm_wh.verts.new(ec.g2b((-2.72, 8.75, 11.35)))
    t0 = bm_wh.verts.new(ec.g2b((-2.82, 10.95, 7.35)))
    t1 = bm_wh.verts.new(ec.g2b(( 2.82, 10.95, 7.35)))
    t2 = bm_wh.verts.new(ec.g2b(( 2.74, 10.95, 11.35)))
    t3 = bm_wh.verts.new(ec.g2b((-2.74, 10.95, 11.35)))
    bm_wh.faces.new((b0, b1, b2, b3))
    bm_wh.faces.new((t3, t2, t1, t0))
    bm_wh.faces.new((b0, t0, t1, b1))
    bm_wh.faces.new((b1, t1, t2, b2))
    bm_wh.faces.new((b2, t2, t3, b3))
    bm_wh.faces.new((b3, t3, t0, b0))
    ec.finalize_bmesh("Anatolia_Wheelhouse", bm_wh, mats["super_white"], col, root,
                      smooth=False, uv_scale=0.25)

    # Wheelhouse roof visor overhang & compass deck rim
    ec.add_box("Anatolia_BridgeVisor", (6.10, 0.14, 4.50), (0.0, 10.98, 9.25),
               mats["super_white"], col, root, bevel=0.02)
    # Bridge Wing Enclosed Bulwark Dodger Walls (x = ±2.72..±3.96, y = 8.75..9.88)
    for side in (-1.0, 1.0):
        # Forward wing dodger
        ec.add_box(f"Anatolia_WingWallF_{'P' if side < 0 else 'S'}", (1.28, 1.12, 0.14),
                   (side * 3.34, 9.32, 7.72), mats["super_white"], col, root, bevel=0.02)
        # Outer wingtip bulwark
        ec.add_box(f"Anatolia_WingWallS_{'P' if side < 0 else 'S'}", (0.14, 1.12, 3.68),
                   (side * 3.92, 9.32, 9.55), mats["super_white"], col, root, bevel=0.02)
        # Aft wing bulwark
        ec.add_box(f"Anatolia_WingWallA_{'P' if side < 0 else 'S'}", (1.28, 1.05, 0.14),
                   (side * 3.34, 9.28, 11.35), mats["super_white"], col, root, bevel=0.02)
        # Wing bridge console pelorus stand
        ec.add_box(f"Anatolia_WingConsole_{'P' if side < 0 else 'S'}", (0.48, 0.95, 0.52),
                   (side * 3.45, 9.25, 8.20), mats["steel_dark"], col, root, bevel=0.02)

    # ---- Bridge Panoramic Windows & Cabin Portholes (ALL NAMED ShipWin_*!) ----
    # Forward-raked panoramic bridge windows (sloped to match wheelhouse rake ~10.3 deg!)
    bm_wf = bmesh.new()
    # 5 wide panoramic window panes across front bridge wall
    for ix in range(5):
        wx = lerp(-2.18, 2.18, ix / 4.0)
        ret = bmesh.ops.create_cube(bm_wf, size=1.0)
        bmesh.ops.scale(bm_wf, vec=Vector((0.92, 0.08, 0.86)), verts=ret['verts'])
        rot = ec.grot_to_bmat((-10.3, 0, 0)).to_4x4()
        bmesh.ops.transform(bm_wf, matrix=Matrix.Translation(ec.g2b((wx, 10.12, 7.50))) @ rot, verts=ret['verts'])
    ec.finalize_bmesh("ShipWin_BridgeFront", bm_wf, mats["ship_window"], col, root, smooth=False, uv_scale=1.0)

    # Dark aluminum bridge window mullions around front glass
    bm_mull = bmesh.new()
    for ix in range(6):
        mx = lerp(-2.68, 2.68, ix / 5.0)
        ret = bmesh.ops.create_cube(bm_mull, size=1.0)
        bmesh.ops.scale(bm_mull, vec=Vector((0.10, 0.12, 0.96)), verts=ret['verts'])
        rot = ec.grot_to_bmat((-10.3, 0, 0)).to_4x4()
        bmesh.ops.transform(bm_mull, matrix=Matrix.Translation(ec.g2b((mx, 10.12, 7.49))) @ rot, verts=ret['verts'])
    ec.finalize_bmesh("Anatolia_BridgeMullions", bm_mull, mats["steel_dark"], col, root, smooth=False)

    # Side & aft bridge windows
    ec.add_box("ShipWin_BridgePort", (0.08, 0.80, 2.65), (-2.79, 10.12, 9.45), mats["ship_window"], col, root)
    ec.add_box("ShipWin_BridgeStbd", (0.08, 0.80, 2.65), ( 2.79, 10.12, 9.45), mats["ship_window"], col, root)
    ec.add_box("ShipWin_BridgeAft",  (3.85, 0.72, 0.08), ( 0.0,  10.12, 11.38), mats["ship_window"], col, root)

    # Tier 2 officer cabin rectangular windows (forward + port/stbd)
    bm_w2 = bmesh.new()
    for wx in (-1.65, -0.55, 0.55, 1.65):
        ret = bmesh.ops.create_cube(bm_w2, size=1.0)
        bmesh.ops.scale(bm_w2, vec=Vector((0.76, 0.08, 0.62)), verts=ret['verts'])
        bmesh.ops.translate(bm_w2, vec=ec.g2b((wx, 7.65, 7.28)), verts=ret['verts'])
    for side in (-1.0, 1.0):
        for wz in (8.25, 9.55, 10.85, 12.05):
            ret = bmesh.ops.create_cube(bm_w2, size=1.0)
            bmesh.ops.scale(bm_w2, vec=Vector((0.08, 0.74, 0.58)), verts=ret['verts'])
            bmesh.ops.translate(bm_w2, vec=ec.g2b((side * 2.74, 7.65, wz)), verts=ret['verts'])
    ec.finalize_bmesh("ShipWin_Tier2Cabins", bm_w2, mats["ship_window"], col, root, smooth=False)

    # Tier 1 circular marine cabin portholes (port & starboard) + brass/steel rims!
    bm_ph_g = bmesh.new()
    bm_ph_r = bmesh.new()
    for side in (-1.0, 1.0):
        for pz in (8.8, 9.9, 11.0, 12.1, 13.0):
            # Glass disc
            ret = bmesh.ops.create_cone(bm_ph_g, cap_ends=True, segments=14, radius1=0.22, radius2=0.22, depth=0.06)
            rot = ec.grot_to_bmat((0, 0, 90)).to_4x4()
            bmesh.ops.transform(bm_ph_g, matrix=Matrix.Translation(ec.g2b((side * 3.16, 5.25, pz))) @ rot, verts=ret['verts'])
            # Steel bezel ring
            ret_r = bmesh.ops.create_cone(bm_ph_r, cap_ends=True, segments=14, radius1=0.28, radius2=0.28, depth=0.04)
            bmesh.ops.transform(bm_ph_r, matrix=Matrix.Translation(ec.g2b((side * 3.14, 5.25, pz))) @ rot, verts=ret_r['verts'])
    ec.finalize_bmesh("ShipWin_Tier1Portholes", bm_ph_g, mats["ship_window"], col, root, smooth=True)
    ec.finalize_bmesh("Anatolia_PortholeRims", bm_ph_r, mats["steel_dark"], col, root, smooth=True)

    # ---- External Steel Companionway Stairs (Port & Starboard: Main -> Boat Deck -> Bridge) ----
    bm_st = bmesh.new()
    def add_stair_flight(x_c, y0, z0, y1, z1, width=0.58, n_steps=9):
        # Twin angled stringer beams
        for sx in (-width * 0.5, width * 0.5):
            add_tube_path(bm_st, [(x_c + sx, y0, z0), (x_c + sx, y1, z1)], 0.04, segs=6)
            # Handrails
            add_tube_path(bm_st, [(x_c + sx, y0 + 0.92, z0), (x_c + sx, y1 + 0.92, z1)], 0.022, segs=6)
            add_tube_path(bm_st, [(x_c + sx, y0, z0), (x_c + sx, y0 + 0.92, z0)], 0.022, segs=6)
            add_tube_path(bm_st, [(x_c + sx, y1, z1), (x_c + sx, y1 + 0.92, z1)], 0.022, segs=6)
        for i in range(1, n_steps):
            t = i / n_steps
            sy = lerp(y0, y1, t)
            sz = lerp(z0, z1, t)
            ret = bmesh.ops.create_cube(bm_st, size=1.0)
            bmesh.ops.scale(bm_st, vec=Vector((width, 0.22, 0.045)), verts=ret['verts'])
            bmesh.ops.translate(bm_st, vec=ec.g2b((x_c, sy, sz)), verts=ret['verts'])

    for side in (-1.0, 1.0):
        # Main deck -> Boat deck (along forward face of Tier 1)
        add_stair_flight(side * 2.10, 3.60, 5.20, 6.40, 6.65, width=0.62, n_steps=9)
        # Boat deck -> Bridge deck (along aft-side of Tier 2)
        add_stair_flight(side * 3.05, 6.42, 12.10, 8.72, 10.60, width=0.52, n_steps=8)
    ec.finalize_bmesh("Anatolia_CompanionwayStairs", bm_st, mats["super_white"], col, root,
                      smooth=False, uv_scale=1.0)

    # ---- Port & Starboard Orange Enclosed Marine Lifeboats on Gravity Davits ----
    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        lx = side * 3.18
        ly = 7.28
        lz = 10.25
        # Sculpted teardrop enclosed lifeboat hull + canopy (3.4 m long x 1.25 m beam)
        bm_lb = bmesh.new()
        lb_zs = [-1.70, -1.35, -0.75, 0.0, 0.75, 1.35, 1.70]
        lb_rings = []
        for k, dz in enumerate(lb_zs):
            u = dz / 1.70
            w_f = max(0.05, math.sqrt(max(0.0, 1.0 - u * u)))
            hw = 0.62 * w_f
            hh = 0.56 * (0.35 + 0.65 * w_f)
            ring = []
            for i in range(12):
                a = (i / 12.0) * 2.0 * math.pi
                px = lx + math.cos(a) * hw
                py = ly + math.sin(a) * hh
                ring.append(bm_lb.verts.new(ec.g2b((px, py, lz + dz))))
            lb_rings.append(ring)
        for k in range(len(lb_rings) - 1):
            for i in range(12):
                j = (i + 1) % 12
                bm_lb.faces.new((lb_rings[k][i], lb_rings[k + 1][i], lb_rings[k + 1][j], lb_rings[k][j]))
        bm_lb.faces.new(list(reversed(lb_rings[0])))
        bm_lb.faces.new(lb_rings[-1])
        ec.finalize_bmesh(f"Anatolia_Lifeboat_{tag}", bm_lb, mats["maritime_orange"], col, root,
                          smooth=True, smooth_angle_deg=55.0, uv_scale=0.8)
        # Davit A-frame arms fore & aft of each lifeboat
        for dz in (-1.30, 1.30):
            ec.add_strut(f"Anatolia_DavitBase_{tag}_{dz:.1f}",
                         (side * 2.76, 6.42, lz + dz), (side * 3.22, 8.28, lz + dz),
                         0.065, mats["super_white"], col, root, segs=8)
            ec.add_strut(f"Anatolia_DavitArm_{tag}_{dz:.1f}",
                         (side * 3.22, 8.28, lz + dz), (side * 3.35, 7.90, lz + dz),
                         0.055, mats["super_white"], col, root, segs=8)
            ec.add_strut(f"Anatolia_DavitWire_{tag}_{dz:.1f}",
                         (side * 3.35, 7.90, lz + dz), (lx, ly + 0.30, lz + dz * 0.85),
                         0.018, mats["steel_dark"], col, root, segs=6)

    # ---- Sculpted Tall Vivid Orange Maritime Funnel with Black Exhaust Cap & Twin Exhaust Stacks ----
    bm_fun = bmesh.new()
    fun_ys = [8.65, 10.20, 11.75, 12.85, 13.18, 13.82]
    fun_rings = []
    for k, fy in enumerate(fun_ys):
        t = k / (len(fun_ys) - 1)
        zc = lerp(12.22, 12.64, t)  # sleek aft rake!
        rx = lerp(1.12, 0.84, t)
        rz = lerp(1.58, 1.20, t)
        ring = []
        for i in range(20):
            a = (i / 20.0) * 2.0 * math.pi
            ca, sa = math.cos(a), math.sin(a)
            w_mod = 1.0 - 0.16 * max(0.0, sa)
            px = ca * rx * w_mod
            pz = zc + sa * rz
            py = fy - (0.26 * sa if k == len(fun_ys) - 1 else 0.0)
            ring.append(bm_fun.verts.new(ec.g2b((px, py, pz))))
        fun_rings.append(ring)
    for k in range(len(fun_rings) - 1):
        # Bands 0..2 (y=8.65..12.85) = vivid maritime orange; band 3 = crisp navy band; band 4 = matte black hood cap!
        m_idx = 0 if k < 3 else (2 if k == 3 else 1)
        for i in range(20):
            j = (i + 1) % 20
            f = bm_fun.faces.new((fun_rings[k][i], fun_rings[k + 1][i], fun_rings[k + 1][j], fun_rings[k][j]))
            f.material_index = m_idx
    bm_fun.faces.new(fun_rings[-1]).material_index = 1
    fun_obj = ec.finalize_bmesh("Anatolia_Funnel", bm_fun, mats["maritime_orange"], col, root,
                                smooth=True, smooth_angle_deg=48.0, uv_scale=0.35)
    ec.set_mat(fun_obj, mats["anchor_iron"], 1)
    ec.set_mat(fun_obj, mats["hull_navy"], 2)

    # Twin metallic exhaust uptakes emerging from funnel cap
    for sx in (-0.34, 0.34):
        ec.add_cyl(f"Anatolia_ExhaustPipe_{sx:.1f}", 0.21, 0.19, 0.95, (sx, 14.05, 12.60),
                   mats["steel_dark"], col, root, rot_deg_g=(-8.0, 0, 0), segs=14)

    # ---- Braced Radar Mast, Yardarm, Compass Deck Radomes & Rotating RadarBar ----
    # Main tapered mast rising from bridge roof (y=11.02 -> 15.65) at z = 9.40
    ec.add_cyl("Anatolia_MainMast", 0.20, 0.09, 4.65, (0.0, 13.34, 9.40),
               mats["super_white"], col, root, segs=14)
    # Tripod aft brace legs
    for sx in (-0.95, 0.95):
        ec.add_strut(f"Anatolia_MastLeg_{sx:.1f}", (sx, 11.02, 10.65), (0.0, 13.55, 9.40),
                     0.075, mats["super_white"], col, root, segs=8)
    # Radar scanner mounting pedestal & cross yardarm
    ec.add_cyl("Anatolia_RadarPedestal", 0.28, 0.24, 0.55, (0.0, 14.02, 9.40),
               mats["super_white"], col, root, segs=14)
    ec.add_box("Anatolia_MastYardarm", (3.85, 0.10, 0.10), (0.0, 13.65, 9.40),
               mats["super_white"], col, root)
    for sx in (-1.2, 1.2):
        ec.add_strut(f"Anatolia_YardBrace_{sx:.1f}", (0.0, 13.10, 9.40), (sx, 13.65, 9.40),
                     0.032, mats["super_white"], col, root, segs=6)

    # Twin white Satcom/Inmarsat radomes + liferaft canisters on compass deck (y = 11.05)
    for sx in (-1.75, 1.75):
        ec.add_cyl(f"Anatolia_RadomePed_{sx:.1f}", 0.16, 0.18, 0.36, (sx, 11.20, 9.85),
                   mats["super_white"], col, root, segs=12)
        add_sphere_g(f"Anatolia_Radome_{sx:.1f}", (sx, 11.68, 9.85), 0.38, mats["super_white"], col, root, segs=16, rings=12)

    # ---- SEPARATE ROTATING CHILD NODE: RadarBar at EXACT (0.0, 14.35, 9.4) ----
    radar_pivot = ec.add_empty("RadarBar", (0.0, 14.35, 9.4), col, parent=root, size=0.45)
    radar_pivot.matrix_parent_inverse = Matrix.Identity(4)
    radar_pivot.location = ec.g2b((0.0, 14.35, 9.4))

    bm_rb = bmesh.new()
    # Sleek tapered open-array X-band marine radar waveguide bar (2.85 m span)
    ret_c = bmesh.ops.create_cone(bm_rb, cap_ends=True, segments=14, radius1=0.22, radius2=0.18, depth=0.24)
    bmesh.ops.translate(bm_rb, vec=ec.g2b((0.0, -0.06, 0.0)), verts=ret_c['verts'])
    for v in ret_c['verts']:
        for f in v.link_faces:
            f.material_index = 1
    # Main white waveguide array beam
    ret_b = bmesh.ops.create_cube(bm_rb, size=1.0)
    bmesh.ops.scale(bm_rb, vec=Vector((2.76, 0.22, 0.16)), verts=ret_b['verts'])
    bmesh.ops.translate(bm_rb, vec=ec.g2b((0.0, 0.08, 0.0)), verts=ret_b['verts'])
    for v in ret_b['verts']:
        for f in v.link_faces:
            f.material_index = 0
    # Orange high-vis radar end-caps
    for sx in (-1.40, 1.40):
        ret_e = bmesh.ops.create_cube(bm_rb, size=1.0)
        bmesh.ops.scale(bm_rb, vec=Vector((0.12, 0.24, 0.18)), verts=ret_e['verts'])
        bmesh.ops.translate(bm_rb, vec=ec.g2b((sx, 0.08, 0.0)), verts=ret_e['verts'])
        for v in ret_e['verts']:
            for f in v.link_faces:
                f.material_index = 2
    rb_mesh = ec.finalize_bmesh("RadarBar_Scanner", bm_rb, mats["super_white"], col,
                                smooth=False, uv_scale=1.0)
    ec.set_mat(rb_mesh, mats["steel_dark"], 1)
    ec.set_mat(rb_mesh, mats["maritime_orange"], 2)
    _attach_to_local_pivot(rb_mesh, radar_pivot, (0.0, 0.0, 0.0))

    # ---- Port Red / Starboard Green / White Masthead & Stern Nav Lights ----
    add_sphere_g("Anatolia_NavLight_PortWing", (-3.96, 10.12, 8.20), 0.18, mats["led_red"], col, root)
    add_sphere_g("Anatolia_NavLight_StbdWing", ( 3.96, 10.12, 8.20), 0.18, mats["led_green"], col, root)
    add_sphere_g("Anatolia_NavLight_YardPort", (-1.88, 13.78, 9.40), 0.13, mats["led_red"], col, root)
    add_sphere_g("Anatolia_NavLight_YardStbd", ( 1.88, 13.78, 9.40), 0.13, mats["led_green"], col, root)
    add_sphere_g("Anatolia_NavLight_Masthead", ( 0.0,  15.80, 9.40), 0.18, mats["led_white"], col, root)
    add_sphere_g("Anatolia_NavLight_Stern",    ( 0.0,   5.10, 16.95), 0.14, mats["led_white"], col, root)

    # ---- Crisp White Tubular Steel Safety Railings (Main Deck, Forecastle, Boat Deck, Compass Deck) ----
    bm_rail = bmesh.new()
    # 1) Port & Starboard main deck railings (z = -9.9..+16.7)
    rail_zs = [-9.9, -7.0, -4.0, -1.0, 2.0, 5.0, 8.0, 11.0, 13.8, 15.6, 16.75]
    for side in (-1.0, 1.0):
        pts_md = [(side * (hull_x(z, c_sheer(z)) - 0.12), c_sheer(z) + 0.25, z) for z in rail_zs]
        add_railing_run(bm_rail, pts_md, height=0.88, post_spacing=2.1)
    # Aft stern rail connecting port & starboard
    y_st = c_sheer(16.75) + 0.25
    x_st = hull_x(16.75, c_sheer(16.75)) - 0.12
    add_railing_run(bm_rail, [(-x_st, y_st, 16.75), (x_st, y_st, 16.75)], height=0.88, post_spacing=1.6)

    # 2) Forecastle curved safety rail perched neatly atop bow bulwark (continuous around stem!)
    fcs_r_zs = [-16.92, -16.2, -15.1, -13.7, -12.2, -10.8]
    pts_fc_full = (
        [(-max(0.05, hull_x(z, c_sheer(z)) - 0.08), c_sheer(z) + (0.60 if z < -15.0 else 0.46), z) for z in reversed(fcs_r_zs)]
        + [(0.0, c_sheer(-17.0) + 0.61, -16.96)]
        + [( max(0.05, hull_x(z, c_sheer(z)) - 0.08), c_sheer(z) + (0.60 if z < -15.0 else 0.46), z) for z in fcs_r_zs]
    )
    add_railing_run(bm_rail, pts_fc_full, height=0.52, mid_fracs=(), post_spacing=1.65)
    # Clean step-rail connecting main deck rail (-9.9) up to forecastle rail (-10.8)
    for side in (-1.0, 1.0):
        x_m = side * (hull_x(-9.9, c_sheer(-9.9)) - 0.12)
        x_f = side * (hull_x(-10.8, c_sheer(-10.8)) - 0.08)
        add_tube_path(bm_rail, [(x_m, c_sheer(-9.9) + 1.13, -9.9), (x_f, c_sheer(-10.8) + 0.98, -10.8)], 0.024, segs=7)

    # 3) Boat Deck (Tier 2 walkway) perimeter safety rails
    add_railing_run(bm_rail, [(-3.20, 6.45, 6.65), (3.20, 6.45, 6.65)], height=0.92, post_spacing=1.6)
    add_railing_run(bm_rail, [(-3.20, 6.45, 13.65), (3.20, 6.45, 13.65)], height=0.92, post_spacing=1.6)
    for side in (-1.0, 1.0):
        add_railing_run(bm_rail, [(side * 3.20, 6.45, 6.65), (side * 3.20, 6.45, 8.65)], height=0.92, post_spacing=1.5)
        add_railing_run(bm_rail, [(side * 3.20, 6.45, 12.05), (side * 3.20, 6.45, 13.65)], height=0.92, post_spacing=1.5)

    # 4) Compass Deck (bridge roof y=11.04) safety rails
    add_railing_run(bm_rail, [(-2.72, 11.04, 7.65), (2.72, 11.04, 7.65),
                              (2.72, 11.04, 11.28), (-2.72, 11.04, 11.28), (-2.72, 11.04, 7.65)],
                    height=0.86, post_spacing=1.8)

    ec.finalize_bmesh("Anatolia_SafetyRailings", bm_rail, mats["super_white"], col, root,
                      smooth=True, smooth_angle_deg=45.0, uv_scale=1.5)

    return col, root


# ===========================================================================
# VESSEL 2: COAST GUARD / SAHIL GUVENLIK PATROL CUTTER — 11.5 m
# ===========================================================================
def build_patrol_boat(mats):
    col = ec.make_col("Col_Patrol_Boat")
    root = ec.add_empty("PatrolBoat_Root", (0, 0, 0), col, size=1.0)

    # ---- Parametric Deep-V Planing Hull Curves (z in [-5.75 bow .. +5.75 stern]) ----
    c_beam = PchipCurve([
        (-5.75, 0.03),
        (-5.15, 0.56),
        (-4.10, 1.18),
        (-2.60, 1.56),
        (-0.80, 1.70),
        (2.00,  1.68),
        (4.40,  1.58),
        (5.75,  1.48),
    ])
    c_chine_x = PchipCurve([
        (-5.75, 0.02),
        (-5.15, 0.34),
        (-4.10, 0.88),
        (-2.60, 1.32),
        (-0.80, 1.52),
        (2.00,  1.52),
        (4.40,  1.44),
        (5.75,  1.36),
    ])
    c_keel = PchipCurve([
        (-5.75,  0.95),  # Sharp raked entry bow stem
        (-5.25, -0.05),
        (-4.30, -0.70),
        (-2.40, -0.85),  # Max deep-V draft -0.85 m
        (1.50,  -0.72),
        (4.20,  -0.60),
        (5.75,  -0.54),  # Planing transom bottom
    ])
    c_chine_y = PchipCurve([
        (-5.75,  0.98),
        (-5.10,  0.52),
        (-3.80,  0.14),
        (-1.80, -0.08),
        (1.50,  -0.14),
        (5.75,  -0.14),
    ])
    c_sheer = PchipCurve([
        (-5.75, 1.44),
        (-4.00, 1.30),
        (-1.50, 1.14),
        (1.80,  1.02),
        (4.50,  0.96),
        (5.75,  0.94),
    ])

    def patrol_section(z):
        """Returns ordered starboard cross-section points [(x, y), ...] from keel -> chine -> sheer."""
        ky = c_keel(z)
        cy = max(ky + 0.02, c_chine_y(z))
        sy = max(cy + 0.05, c_sheer(z))
        cx = c_chine_x(z)
        bx = c_beam(z)
        # 5 deep-V bottom points (with crisp spray chine flat!) + 5 flared topside points
        pts = [
            (0.0, ky),
            (cx * 0.34, lerp(ky, cy, 0.30)),
            (cx * 0.68, lerp(ky, cy, 0.64)),
            (cx * 0.94, cy - 0.03),    # Chine spray flat inner
            (cx * 1.02, cy + 0.01),    # Crisp chine lip
        ]
        # Topside smooth flare up to sheer (includes exact waterline y=-0.03 breakpoint when submerged)
        for k in range(1, 6):
            t = k / 5.0
            # Subtle convex/flared topside
            px = lerp(cx * 1.02, bx, t ** 0.85)
            py = lerp(cy + 0.01, sy, t)
            pts.append((px, py))
        return pts  # 10 points per station

    def patrol_surface_pt(z, u_top):
        """Exact point & outward normal on white topside (u_top in [0,1] from chine to sheer)."""
        pts = patrol_section(z)
        # Interpolate along indices 4..9
        f = clamp(u_top, 0.0, 1.0) * 5.0
        i0 = min(4 + int(f), 8)
        frac = f - int(f)
        x = lerp(pts[i0][0], pts[i0 + 1][0], frac)
        y = lerp(pts[i0][1], pts[i0 + 1][1], frac)
        return x, y

    # ---- 1) Sculpted Deep-V Patrol Hull Mesh (denser bow forefoot stations for razor-smooth curve!) ----
    z_st = [-5.75, -5.60, -5.42, -5.20, -4.94, -4.62, -4.24, -3.80, -3.28, -2.65, -1.85, -0.85, 0.35, 1.65, 2.95, 4.20, 5.10, 5.75]
    bm_h = bmesh.new()
    s_grid, p_grid = [], []
    for z in z_st:
        sec = patrol_section(z)
        sc, pc = [], []
        for idx, (xw, y) in enumerate(sec):
            if idx == 0 or xw < 0.004:
                v = bm_h.verts.new(ec.g2b((0.0, y, z)))
                sc.append(v); pc.append(v)
            else:
                sc.append(bm_h.verts.new(ec.g2b((xw, y, z))))
                pc.append(bm_h.verts.new(ec.g2b((-xw, y, z))))
        s_grid.append(sc)
        p_grid.append(pc)

    def quad_s(bm, vs, m):
        u = []
        for v in vs:
            if not u or u[-1] != v:
                u.append(v)
        if len(u) > 1 and u[0] == u[-1]:
            u.pop()
        if len(u) >= 3:
            try:
                f = bm.faces.new(u)
                f.material_index = m
            except ValueError:
                pass

    for iz in range(len(z_st) - 1):
        for iy in range(len(s_grid[0]) - 1):
            # Bottom below chine (iy < 4): dark antifoul navy/hull; topsides (iy >= 4): glossy white!
            m_idx = 1 if iy < 4 else 0
            quad_s(bm_h, (s_grid[iz][iy], s_grid[iz + 1][iy], s_grid[iz + 1][iy + 1], s_grid[iz][iy + 1]), m_idx)
            quad_s(bm_h, (p_grid[iz + 1][iy], p_grid[iz][iy], p_grid[iz][iy + 1], p_grid[iz + 1][iy + 1]), m_idx)
    # Close transom
    for iy in range(len(s_grid[0]) - 1):
        m_idx = 1 if iy < 4 else 0
        quad_s(bm_h, (p_grid[-1][iy], s_grid[-1][iy], s_grid[-1][iy + 1], p_grid[-1][iy + 1]), m_idx)
    # Deck cap (mat 2 = patrol_deck_grey) — foredeck & side walkaround deck
    for iz in range(len(z_st) - 1):
        quad_s(bm_h, (p_grid[iz][-1], p_grid[iz + 1][-1], s_grid[iz + 1][-1], s_grid[iz][-1]), 2)

    hull_obj = ec.finalize_bmesh("Patrol_Hull", bm_h, mats["patrol_white"], col, root,
                                 smooth=True, smooth_angle_deg=34.0, uv_scale=0.35)
    ec.set_mat(hull_obj, mats["patrol_navy"], 1)
    ec.set_mat(hull_obj, mats["patrol_deck_grey"], 2)

    # ---- 2) Iconic Coast Guard / Sahil Guvenlik Diagonal Orange & Navy Racing Stripes ----
    # Conformed cleanly +0.010 m proud along the curved topside surface (zero z-fighting!)
    def build_hull_diagonal_stripe(name, z_bot_start, z_bot_end, slant_dz, mat_s):
        bm_s = bmesh.new()
        nu, nv = 8, 8
        for side in (-1.0, 1.0):
            front_g = []
            back_g = []
            for iv in range(nv + 1):
                v = iv / nv  # 0.08 (near chine) -> 0.94 (near rubrail)
                u_top = lerp(0.06, 0.94, v)
                z0 = z_bot_start + slant_dz * v
                z1 = z_bot_end + slant_dz * v
                fg, bg = [], []
                for iu in range(nu + 1):
                    z = lerp(z0, z1, iu / nu)
                    x, y = patrol_surface_pt(z, u_top)
                    fg.append(bm_s.verts.new(ec.g2b((side * (x + 0.012), y, z))))
                    bg.append(bm_s.verts.new(ec.g2b((side * (x - 0.010), y, z))))
                front_g.append(fg)
                back_g.append(bg)
            for iv in range(nv):
                for iu in range(nu):
                    if side > 0:
                        bm_s.faces.new((front_g[iv][iu], front_g[iv][iu + 1], front_g[iv + 1][iu + 1], front_g[iv + 1][iu]))
                    else:
                        bm_s.faces.new((front_g[iv][iu + 1], front_g[iv][iu], front_g[iv + 1][iu], front_g[iv + 1][iu + 1]))
            # Mitered return edges so stripe is a crisp solid badge
            for iv in range(nv):
                bm_s.faces.new((back_g[iv][0], front_g[iv][0], front_g[iv + 1][0], back_g[iv + 1][0]))
                bm_s.faces.new((front_g[iv][-1], back_g[iv][-1], back_g[iv + 1][-1], front_g[iv + 1][-1]))
        ec.finalize_bmesh(name, bm_s, mat_s, col, root, smooth=True, smooth_angle_deg=42.0, uv_scale=0.5)

    # Wide Sahil Guvenlik diagonal orange racing slash + parallel narrow navy accent slash!
    build_hull_diagonal_stripe("Patrol_StripeOrange", -3.45, -2.05, -0.78, mats["patrol_orange"])
    build_hull_diagonal_stripe("Patrol_StripeNavy",   -1.85, -1.42, -0.78, mats["patrol_navy"])

    # ---- 3) Heavy Black Wrap-Around D-Section Rubber Fender Rubrail ----
    bm_rub = bmesh.new()
    # Continuous perimeter from stern-port -> bow stem -> stern-stbd
    rub_pts = []
    for z in reversed(z_st):
        rub_pts.append((-c_beam(z), c_sheer(z) - 0.05, z))
    for z in z_st[1:]:
        rub_pts.append((c_beam(z), c_sheer(z) - 0.05, z))
    add_d_rubrail(bm_rub, rub_pts, half_w=0.11, half_h=0.095)
    # Transom corner wrap bumper
    add_tube_path(bm_rub, [(-c_beam(5.75), c_sheer(5.75) - 0.05, 5.76),
                           ( c_beam(5.75), c_sheer(5.75) - 0.05, 5.76)], 0.085, segs=10)
    ec.finalize_bmesh("Patrol_RubberFender", bm_rub, mats["rubber_fender"], col, root,
                      smooth=True, smooth_angle_deg=48.0, uv_scale=1.5)

    # ---- 4) Foredeck Cabin Trunk, Anchor Roller, Cleats & Stainless Bow Pulpit Railings ----
    # Low aerodynamic foredeck cabin trunk / skylight hatch
    ec.add_box("Patrol_ForeHatch", (1.28, 0.22, 1.85), (0.0, 1.24, -2.65),
               mats["patrol_white"], col, root, rot_deg_g=(-4.0, 0, 0), bevel=0.06)
    ec.add_box("Patrol_Skylight", (0.68, 0.06, 0.68), (0.0, 1.38, -2.85),
               mats["patrol_window"], col, root, rot_deg_g=(-4.0, 0, 0), bevel=0.02)

    # Bow stainless anchor roller + tucked Delta anchor
    ec.add_box("Patrol_AnchorRoller", (0.22, 0.14, 0.62), (0.0, 1.44, -5.68),
               mats["stainless"], col, root, bevel=0.015)
    add_bower_anchor("Patrol_BowAnchor", (0.0, 1.32, -5.92), scale_m=0.38,
                     mat_iron=mats["stainless"], col=col, parent=root, rot_deg_g=(65.0, 90.0, 0.0))

    # Stainless steel bow pulpit & walkaround guardrails
    bm_pr = bmesh.new()
    pulp_z = [-5.48, -4.65, -3.55, -2.25, -0.85, 0.85, 2.30]
    for side in (-1.0, 1.0):
        pts_p = [(side * (c_beam(z) - 0.12), c_sheer(z) + 0.02, z) for z in pulp_z]
        add_railing_run(bm_pr, pts_p, height=0.62, r_top=0.022, r_mid=0.015, r_post=0.018,
                        mid_fracs=(0.48,), post_spacing=1.35)
    # Bow pulpit nose crossover bar
    y_bn = c_sheer(-5.48) + 0.64
    x_bn = c_beam(-5.48) - 0.12
    add_tube_path(bm_pr, [(-x_bn, y_bn, -5.48), (0.0, y_bn + 0.06, -5.78), (x_bn, y_bn, -5.48)], 0.022, segs=8)
    # Mooring cleats (bow, midship, stern)
    for side in (-1.0, 1.0):
        for cz in (-4.4, 0.2, 5.1):
            cx = side * (c_beam(cz) - 0.18)
            cy = c_sheer(cz) + 0.04
            add_tube_path(bm_pr, [(cx, cy, cz - 0.14), (cx, cy, cz + 0.14)], 0.024, segs=6)
    ec.finalize_bmesh("Patrol_StainlessPulpit", bm_pr, mats["stainless"], col, root,
                      smooth=True, smooth_angle_deg=48.0, uv_scale=2.0)

    # ---- 5) Aft-Raked Armored-Style Wheelhouse Cabin (y = 1.02..2.62, z = -1.65..+2.15) ----
    # Sculpted trapezoidal armored wheelhouse (sleek aft-raked windshield & tapered sides!)
    bm_cab = bmesh.new()
    # Lower cabin trunk y = 1.00 .. 1.72
    l0 = bm_cab.verts.new(ec.g2b((-1.08, 1.00, -1.75)))
    l1 = bm_cab.verts.new(ec.g2b(( 1.08, 1.00, -1.75)))
    l2 = bm_cab.verts.new(ec.g2b(( 1.16, 1.00,  2.15)))
    l3 = bm_cab.verts.new(ec.g2b((-1.16, 1.00,  2.15)))
    # Mid beltline y = 1.72
    m0 = bm_cab.verts.new(ec.g2b((-1.02, 1.72, -1.62)))
    m1 = bm_cab.verts.new(ec.g2b(( 1.02, 1.72, -1.62)))
    m2 = bm_cab.verts.new(ec.g2b(( 1.10, 1.72,  2.12)))
    m3 = bm_cab.verts.new(ec.g2b((-1.10, 1.72,  2.12)))
    # Roofline y = 2.58 (aft-raked windshield: front moves aft from z=-1.62 to z=-1.05!)
    u0 = bm_cab.verts.new(ec.g2b((-0.88, 2.58, -1.05)))
    u1 = bm_cab.verts.new(ec.g2b(( 0.88, 2.58, -1.05)))
    u2 = bm_cab.verts.new(ec.g2b(( 0.96, 2.58,  2.05)))
    u3 = bm_cab.verts.new(ec.g2b((-0.96, 2.58,  2.05)))
    # Lower cabin faces
    bm_cab.faces.new((l0, l1, l2, l3))
    bm_cab.faces.new((l0, m0, m1, l1))
    bm_cab.faces.new((l1, m1, m2, l2))
    bm_cab.faces.new((l2, m2, m3, l3))
    bm_cab.faces.new((l3, m3, m0, l0))
    # Upper wheelhouse faces
    bm_cab.faces.new((m0, u0, u1, m1))
    bm_cab.faces.new((m1, u1, u2, m2))
    bm_cab.faces.new((m2, u2, u3, m3))
    bm_cab.faces.new((m3, u3, u0, m0))
    bm_cab.faces.new((u3, u2, u1, u0))
    ec.finalize_bmesh("Patrol_Wheelhouse", bm_cab, mats["patrol_white"], col, root,
                      smooth=False, uv_scale=0.4)

    # Sculpted overhanging roof brow & aft visor
    ec.add_box("Patrol_RoofBrow", (2.06, 0.11, 3.45), (0.0, 2.61, 0.50),
               mats["patrol_white"], col, root, bevel=0.04)
    # Cabin navy accent stripe along lower cheek
    for side in (-1.0, 1.0):
        ec.add_box(f"Patrol_CabAccent_{'P' if side < 0 else 'S'}", (0.04, 0.14, 3.55),
                   (side * 1.11, 1.56, 0.28), mats["patrol_orange"], col, root)

    # Dark-tinted wrap-around wheelhouse windows (ALL NAMED ShipWin_*!)
    # Front aft-raked armored windshield (angle atan2(0.57, 0.86) = 33.5 deg!)
    bm_pw = bmesh.new()
    # Front glass conformed directly to exact front slope (m0..m1 -> u0..u1)
    p_wf0 = Vector((-0.86, 1.80, -1.58))
    p_wf1 = Vector(( 0.86, 1.80, -1.58))
    p_wf2 = Vector(( 0.78, 2.48, -1.14))
    p_wf3 = Vector((-0.78, 2.48, -1.14))
    off_f = Vector((0.0, 0.02, -0.035))
    vs_f = [bm_pw.verts.new(ec.g2b(p + off_f)) for p in (p_wf0, p_wf1, p_wf2, p_wf3)]
    vs_b = [bm_pw.verts.new(ec.g2b(p - off_f * 0.6)) for p in (p_wf0, p_wf1, p_wf2, p_wf3)]
    bm_pw.faces.new((vs_f[0], vs_f[1], vs_f[2], vs_f[3]))
    bm_pw.faces.new((vs_b[3], vs_b[2], vs_b[1], vs_b[0]))
    for i in range(4):
        j = (i + 1) % 4
        bm_pw.faces.new((vs_b[i], vs_f[i], vs_f[j], vs_b[j]))
    ec.finalize_bmesh("ShipWin_PatrolFront", bm_pw, mats["patrol_window"], col, root, smooth=False)

    # Side wrap-around tinted cabin windows + aft bulkhead window
    bm_pws = bmesh.new()
    for side in (-1.0, 1.0):
        # Conformed quad along cabin side slope
        s0 = Vector((side * 1.05, 1.80, -1.25))
        s1 = Vector((side * 1.09, 1.80,  1.80))
        s2 = Vector((side * 0.99, 2.48,  1.74))
        s3 = Vector((side * 0.92, 2.48, -0.82))
        on = Vector((side * 0.035, 0.0, 0.0))
        vf = [bm_pws.verts.new(ec.g2b(p + on)) for p in (s0, s1, s2, s3)]
        vb = [bm_pws.verts.new(ec.g2b(p - on * 0.5)) for p in (s0, s1, s2, s3)]
        if side > 0:
            bm_pws.faces.new((vf[0], vf[1], vf[2], vf[3]))
        else:
            bm_pws.faces.new((vf[3], vf[2], vf[1], vf[0]))
        for i in range(4):
            j = (i + 1) % 4
            bm_pws.faces.new((vb[i], vf[i], vf[j], vb[j]))
    ec.finalize_bmesh("ShipWin_PatrolSides", bm_pws, mats["patrol_window"], col, root, smooth=False)
    ec.add_box("ShipWin_PatrolAft", (1.32, 0.62, 0.08), (0.0, 2.14, 2.10), mats["patrol_window"], col, root)

    # Center windshield divider pillar + twin wiper blades + roof stainless grab rails
    ec.add_strut("Patrol_WinPillarCenter", (0.0, 1.76, -1.62), (0.0, 2.52, -1.12),
                 0.036, mats["steel_dark"], col, root, segs=6)
    for sx in (-0.42, 0.42):
        ec.add_strut(f"Patrol_Wiper_{sx:.1f}", (sx, 2.46, -1.16), (sx + 0.14, 1.98, -1.49),
                     0.012, mats["rubber_fender"], col, root, segs=5)
        # Cabin roof handrails
        ec.add_strut(f"Patrol_RoofGrab_{sx:.1f}", (sx * 2.15, 2.74, -0.75), (sx * 2.15, 2.74, 1.75),
                     0.018, mats["stainless"], col, root, segs=7)

    # ---- 6) Swept Aluminum Radar Arch, Radome, VHF Antennas & Nav Lights ----
    bm_arch = bmesh.new()
    # Twin aerodynamically swept-back legs + top crossbar (z = +1.45 -> +2.15, y = 2.60 -> 3.62)
    arch_pts = [
        (-0.92, 2.56, 1.48),
        (-0.84, 3.12, 1.88),
        (-0.62, 3.58, 2.12),
        ( 0.00, 3.66, 2.16),
        ( 0.62, 3.58, 2.12),
        ( 0.84, 3.12, 1.88),
        ( 0.92, 2.56, 1.48),
    ]
    add_tube_path(bm_arch, arch_pts, 0.068, segs=10)
    # Secondary aft strut braces on radar arch
    for side in (-1.0, 1.0):
        add_tube_path(bm_arch, [(side * 0.92, 2.56, 1.96), (side * 0.72, 3.45, 2.08)], 0.042, segs=8)
    ec.finalize_bmesh("Patrol_RadarArch", bm_arch, mats["alum_marine"], col, root,
                      smooth=True, smooth_angle_deg=45.0, uv_scale=1.0)

    # Closed white marine radar radome atop arch
    ec.add_cyl("Patrol_Radome", 0.34, 0.32, 0.22, (0.0, 3.80, 2.15), mats["patrol_white"], col, root, segs=18, bevel=0.04)
    # Twin tall whip VHF antennas
    for side in (-1.0, 1.0):
        ec.add_strut(f"Patrol_VHF_{'P' if side < 0 else 'S'}",
                     (side * 0.72, 3.56, 2.10), (side * 0.82, 5.25, 2.48),
                     0.015, mats["stainless"], col, root, segs=6, r1=0.006)
    # Nav lights: port red, stbd green on cabin cheeks + white masthead atop radome
    add_sphere_g("Patrol_NavRed",   (-1.08, 2.48, -0.35), 0.085, mats["led_red"], col, root)
    add_sphere_g("Patrol_NavGreen", ( 1.08, 2.48, -0.35), 0.085, mats["led_green"], col, root)
    add_sphere_g("Patrol_NavWhite", ( 0.00, 4.02,  2.15), 0.090, mats["led_white"], col, root)

    # ---- 7) SEPARATE ROTATING CHILD NODE: PatrolBeaconPivot on Cabin Roof (y = 2.85) ----
    beacon_pivot = ec.add_empty("PatrolBeaconPivot", (0.0, 2.85, 0.15), col, parent=root, size=0.35)
    beacon_pivot.matrix_parent_inverse = Matrix.Identity(4)
    beacon_pivot.location = ec.g2b((0.0, 2.85, 0.15))

    bm_lb = bmesh.new()
    # Sleek aluminum lightbar mount pedestal (local y = -0.22..0.0)
    ret_p = bmesh.ops.create_cube(bm_lb, size=1.0)
    bmesh.ops.scale(bm_lb, vec=Vector((0.28, 0.22, 0.22)), verts=ret_p['verts'])
    bmesh.ops.translate(bm_lb, vec=ec.g2b((0.0, -0.11, 0.0)), verts=ret_p['verts'])
    for v in ret_p['verts']:
        for f in v.link_faces:
            f.material_index = 0
    # Central anodized housing bar
    ret_c = bmesh.ops.create_cube(bm_lb, size=1.0)
    bmesh.ops.scale(bm_lb, vec=Vector((0.96, 0.24, 0.06)), verts=ret_c['verts'])
    bmesh.ops.translate(bm_lb, vec=ec.g2b((0.0, 0.02, 0.0)), verts=ret_c['verts'])
    for v in ret_c['verts']:
        for f in v.link_faces:
            f.material_index = 0
    # Center silver strobe cap
    ret_m = bmesh.ops.create_cube(bm_lb, size=1.0)
    bmesh.ops.scale(bm_lb, vec=Vector((0.18, 0.22, 0.16)), verts=ret_m['verts'])
    bmesh.ops.translate(bm_lb, vec=ec.g2b((0.0, 0.12, 0.0)), verts=ret_m['verts'])
    for v in ret_m['verts']:
        for f in v.link_faces:
            f.material_index = 0
    # Port Amber aerodynamic beveled emergency strobe lens (left)
    prev_va = set(bm_lb.verts)
    ret_a = bmesh.ops.create_cube(bm_lb, size=1.0)
    bmesh.ops.scale(bm_lb, vec=Vector((0.38, 0.21, 0.16)), verts=ret_a['verts'])
    ea = list({e for v in ret_a['verts'] for e in v.link_edges})
    bmesh.ops.bevel(bm_lb, geom=ea, offset=0.032, segments=2, affect='EDGES', clamp_overlap=True)
    va_all = [v for v in bm_lb.verts if v not in prev_va]
    bmesh.ops.translate(bm_lb, vec=ec.g2b((-0.28, 0.12, 0.0)), verts=va_all)
    for v in va_all:
        for f in v.link_faces:
            f.material_index = 1
    # Starboard Blue aerodynamic beveled emergency strobe lens (right)
    prev_verts = set(bm_lb.verts)
    ret_b = bmesh.ops.create_cube(bm_lb, size=1.0)
    bmesh.ops.scale(bm_lb, vec=Vector((0.38, 0.21, 0.16)), verts=ret_b['verts'])
    eb = list({e for v in ret_b['verts'] for e in v.link_edges})
    bmesh.ops.bevel(bm_lb, geom=eb, offset=0.032, segments=2, affect='EDGES', clamp_overlap=True)
    vb_all = [v for v in bm_lb.verts if v not in prev_verts]
    bmesh.ops.translate(bm_lb, vec=ec.g2b(( 0.28, 0.12, 0.0)), verts=vb_all)
    for v in vb_all:
        for f in v.link_faces:
            f.material_index = 2

    lb_obj = ec.finalize_bmesh("Patrol_EmergencyLightbar", bm_lb, mats["steel_dark"], col,
                               smooth=True, smooth_angle_deg=35.0, uv_scale=2.0)
    ec.set_mat(lb_obj, mats["led_amber"], 1)
    ec.set_mat(lb_obj, mats["led_blue"], 2)
    _attach_to_local_pivot(lb_obj, beacon_pivot, (0.0, 0.0, 0.0))

    # ---- 8) Aft Working Deck: Gunwale Coamings, Towing Bitt, Lifebuoy, Swim Platform & Twin Waterjets ----
    # Raised gunwale side coamings enclosing aft working deck (z = 2.15..5.65)
    for side in (-1.0, 1.0):
        ec.add_box(f"Patrol_AftCoaming_{'P' if side < 0 else 'S'}", (0.20, 0.42, 3.55),
                   (side * 1.40, 1.12, 3.92), mats["patrol_white"], col, root, bevel=0.03)
        # Aft cockpit grab rail atop coaming
        ec.add_strut(f"Patrol_AftRail_{'P' if side < 0 else 'S'}",
                     (side * 1.40, 1.40, 2.35), (side * 1.40, 1.40, 5.40),
                     0.022, mats["stainless"], col, root, segs=7)
    # Transom stern gate coaming
    ec.add_box("Patrol_SternBulwark", (2.82, 0.36, 0.18), (0.0, 1.08, 5.65),
               mats["patrol_white"], col, root, bevel=0.02)
    # Heavy stainless cruciform towing bitt on aft working deck
    ec.add_box("Patrol_TowBittBase", (0.48, 0.08, 0.48), (0.0, 1.00, 3.85), mats["steel_dark"], col, root)
    ec.add_cyl("Patrol_TowBittPost", 0.095, 0.095, 0.62, (0.0, 1.32, 3.85), mats["stainless"], col, root, segs=12)
    ec.add_cyl("Patrol_TowBittCross", 0.065, 0.065, 0.68, (0.0, 1.46, 3.85),
               mats["stainless"], col, root, rot_deg_g=(0, 0, 90), segs=10)
    # Rescue orange lifebuoy mounted cleanly on aft cabin bulkhead
    add_life_ring("Patrol_Lifebuoy", (0.68, 1.62, 2.22), 0.28,
                  mats["patrol_orange"], mats["patrol_white"], col, root)
    # Aft deck rope coil
    add_coiled_rope("Patrol_AftRope", (-0.75, 0.98, 4.35), 0.10, 0.36, 4, mats["rope_hemp"], col, root)

    # Stern Boarding / Rescue Swim Platform (z = 5.75..6.22, y = 0.22)
    ec.add_box("Patrol_SwimPlatform", (2.68, 0.12, 0.56), (0.0, 0.22, 6.00),
               mats["patrol_deck_grey"], col, root, bevel=0.02)
    ec.add_box("Patrol_SwimPlatformTrim", (2.74, 0.10, 0.08), (0.0, 0.22, 6.28),
               mats["rubber_fender"], col, root, bevel=0.02)

    # Twin Stern Waterjet Propulsion Units (transom nozzles + steering buckets + trim tabs)
    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        wx = side * 0.58
        # Intake shroud & nozzle housing emerging cleanly from stern transom
        ec.add_cyl(f"Patrol_JetNozzle_{tag}", 0.24, 0.16, 0.62, (wx, -0.26, 5.95),
                   mats["alum_marine"], col, root, rot_deg_g=(90, 0, 0), segs=14)
        # Reversing deflector bucket
        ec.add_box(f"Patrol_JetBucket_{tag}", (0.38, 0.24, 0.28), (wx, -0.14, 6.18),
                   mats["steel_dark"], col, root, rot_deg_g=(18, 0, 0), bevel=0.03)
        # Hydraulic steering ram
        ec.add_strut(f"Patrol_JetRam_{tag}", (wx + side * 0.16, -0.12, 5.72), (wx + side * 0.14, -0.18, 6.15),
                     0.025, mats["stainless"], col, root, segs=6)
        # Planing trim tab outboard of waterjet
        ec.add_box(f"Patrol_TrimTab_{tag}", (0.36, 0.04, 0.34), (side * 1.08, -0.44, 5.90),
                   mats["stainless"], col, root, rot_deg_g=(8, 0, 0))

    return col, root


# ===========================================================================
# VESSEL 3: AEGEAN COASTAL FISHING BOAT (TAKA) — 4.5 m x 1.70 m
# ===========================================================================
def build_moored_fishing(mats):
    col = ec.make_col("Col_Moored_Fishing")
    root = ec.add_empty("MooredFishing_Root", (0, 0, 0), col, size=0.7)

    # Classic Aegean Taka curved wooden sheer hull (z in [-2.25 bow .. +2.25 stern])
    c_beam = PchipCurve([
        (-2.25, 0.02),
        (-1.85, 0.42),
        (-1.20, 0.74),
        (-0.20, 0.85),  # 1.70 m beam
        (0.95,  0.80),
        (1.75,  0.64),
        (2.25,  0.46),  # Narrow graceful Aegean stern transom
    ])
    c_keel = PchipCurve([
        (-2.25,  0.65),
        (-1.90, -0.15),
        (-1.20, -0.42),
        (0.20,  -0.45),
        (1.60,  -0.36),
        (2.25,  -0.12),
    ])
    c_sheer = PchipCurve([
        (-2.25, 0.84),  # Proud upturned Aegean bow sheer!
        (-1.35, 0.68),
        (-0.10, 0.56),  # Graceful waist dip
        (1.20,  0.58),
        (2.25,  0.66),  # Slight stern rise
    ])

    def taka_x(z, y):
        ky = c_keel(z)
        sy = c_sheer(z)
        if y <= ky + 1e-4:
            return 0.0
        u = clamp((y - ky) / max(sy - ky, 0.05), 0.0, 1.0)
        bx = c_beam(z)
        # Round wooden bilge wineglass hull section
        return bx * (1.0 - (1.0 - u) ** 2.35) ** 0.72

    # 1) Curved Multi-Band Painted Hull (antifoul red < -0.02, Aegean blue [-0.02..+0.34], cream sheer > +0.34)
    z_st = [-2.25, -2.02, -1.72, -1.35, -0.90, -0.40, 0.15, 0.70, 1.25, 1.75, 2.25]
    bm_h = bmesh.new()
    s_g, p_g = [], []
    for z in z_st:
        ky, sy = c_keel(z), c_sheer(z)
        y_af = clamp(-0.02, ky, sy)
        y_bl = clamp(0.36, ky, sy)
        ys = [lerp(ky, y_af, k / 3.0) for k in range(4)]  # 0..3 antifoul
        ys += [lerp(y_af, y_bl, k / 3.0) for k in range(1, 4)]  # 4..6 Aegean blue
        ys += [lerp(y_bl, sy, k / 2.0) for k in range(1, 3)]    # 7..8 cream white sheer
        sc, pc = [], []
        for idx, y in enumerate(ys):
            xw = 0.0 if idx == 0 else taka_x(z, y)
            if xw < 0.004:
                v = bm_h.verts.new(ec.g2b((0.0, y, z)))
                sc.append(v); pc.append(v)
            else:
                sc.append(bm_h.verts.new(ec.g2b((xw, y, z))))
                pc.append(bm_h.verts.new(ec.g2b((-xw, y, z))))
        s_g.append(sc); p_g.append(pc)

    def quad_f(bm, vs, m):
        u = []
        for v in vs:
            if not u or u[-1] != v:
                u.append(v)
        if len(u) > 1 and u[0] == u[-1]:
            u.pop()
        if len(u) >= 3:
            try:
                f = bm.faces.new(u); f.material_index = m
            except ValueError:
                pass

    for iz in range(len(z_st) - 1):
        for iy in range(len(s_g[0]) - 1):
            m_idx = 0 if iy < 3 else (1 if iy < 6 else 2)
            quad_f(bm_h, (s_g[iz][iy], s_g[iz + 1][iy], s_g[iz + 1][iy + 1], s_g[iz][iy + 1]), m_idx)
            quad_f(bm_h, (p_g[iz + 1][iy], p_g[iz][iy], p_g[iz][iy + 1], p_g[iz + 1][iy + 1]), m_idx)
    for iy in range(len(s_g[0]) - 1):
        m_idx = 0 if iy < 3 else (1 if iy < 6 else 2)
        quad_f(bm_h, (p_g[-1][iy], s_g[-1][iy], s_g[-1][iy + 1], p_g[-1][iy + 1]), m_idx)

    # Recessed wooden cockpit floorboards + raised foredeck cap (mat 3 = teak_wood)
    for iz in range(len(z_st) - 1):
        if z_st[iz + 1] <= -1.0:
            quad_f(bm_h, (p_g[iz][-1], p_g[iz + 1][-1], s_g[iz + 1][-1], s_g[iz][-1]), 3)
        else:
            # Slightly recessed working deck at y = 0.28 + narrow gunwale deck cap
            z0, z1 = z_st[iz], z_st[iz + 1]
            v0 = bm_h.verts.new(ec.g2b((-taka_x(z0, 0.28) * 0.94, 0.28, z0)))
            v1 = bm_h.verts.new(ec.g2b((-taka_x(z1, 0.28) * 0.94, 0.28, z1)))
            v2 = bm_h.verts.new(ec.g2b(( taka_x(z1, 0.28) * 0.94, 0.28, z1)))
            v3 = bm_h.verts.new(ec.g2b(( taka_x(z0, 0.28) * 0.94, 0.28, z0)))
            quad_f(bm_h, (v0, v1, v2, v3), 3)
            # Inner bulwark side walls up to sheer
            quad_f(bm_h, (p_g[iz + 1][-1], p_g[iz][-1], v0, v1), 2)
            quad_f(bm_h, (s_g[iz][-1], s_g[iz + 1][-1], v2, v3), 2)
    # Close inner aft transom bulkhead
    v_al = bm_h.verts.new(ec.g2b((-taka_x(2.25, 0.28) * 0.94, 0.28, 2.25)))
    v_ar = bm_h.verts.new(ec.g2b(( taka_x(2.25, 0.28) * 0.94, 0.28, 2.25)))
    quad_f(bm_h, (s_g[-1][-1], p_g[-1][-1], v_al, v_ar), 2)

    h_obj = ec.finalize_bmesh("Fishing_Hull", bm_h, mats["hull_antifoul_red"], col, root,
                              smooth=True, smooth_angle_deg=36.0, uv_scale=0.6)
    ec.set_mat(h_obj, mats["fishing_blue"], 1)
    ec.set_mat(h_obj, mats["fishing_white"], 2)
    ec.set_mat(h_obj, mats["teak_wood"], 3)

    # 2) Proud Aegean Wooden Stempost + Varnished Teak Gunwale Cap Rail
    ec.add_box("Fishing_Stempost", (0.09, 0.56, 0.14), (0.0, 0.88, -2.22),
               mats["teak_wood"], col, root, rot_deg_g=(-22.0, 0, 0), bevel=0.015)
    bm_gun = bmesh.new()
    gun_pts = [(-c_beam(z), c_sheer(z) + 0.01, z) for z in reversed(z_st)] + \
              [( c_beam(z), c_sheer(z) + 0.01, z) for z in z_st[1:]]
    add_tube_path(bm_gun, gun_pts, 0.042, segs=8)
    ec.finalize_bmesh("Fishing_TeakGunwale", bm_gun, mats["teak_wood"], col, root, smooth=True, uv_scale=1.5)

    # Small underwater skeg, miniature 3-blade bronze propeller & wooden rudder
    ec.add_box("Fishing_Skeg", (0.10, 0.28, 0.95), (0.0, -0.32, 1.55), mats["hull_antifoul_red"], col, root)
    add_marine_propeller("Fishing_Propeller", (0.0, -0.30, 1.98), radius=0.17, n_blades=3,
                         mat_bronze=mats["bronze_prop"], col=col, parent=root, hub_r=0.045, hub_len=0.14)
    ec.add_box("Fishing_Rudder", (0.055, 0.42, 0.28), (0.0, -0.20, 2.26), mats["teak_wood"], col, root, bevel=0.012)

    # 3) Small Forward Wooden/White Pilothouse Cabin with Curved Blue Roof & ShipWin_* Windows
    ec.add_box("Fishing_CabinBody", (1.06, 1.02, 1.32), (0.0, 0.92, -0.62),
               mats["fishing_white"], col, root, bevel=0.03)
    # Teak trim waist band & aft cabin door frame
    ec.add_box("Fishing_CabinTrim", (1.10, 0.08, 1.36), (0.0, 0.96, -0.62), mats["teak_wood"], col, root)
    ec.add_box("Fishing_CabinDoor", (0.52, 0.86, 0.06), (0.0, 0.80, 0.04), mats["teak_wood"], col, root)
    # Curved Aegean Blue Roof with overhanging visor brow
    bm_rf = bmesh.new()
    rf_z = [-1.42, -0.62, 0.16]
    rf_rings = []
    for rz in rf_z:
        ring = []
        for i in range(9):
            u = (i / 8.0) * 2.0 - 1.0  # -1..+1
            rx = u * 0.62
            ry = 1.46 + 0.14 * (1.0 - u * u)
            ring.append(bm_rf.verts.new(ec.g2b((rx, ry, rz))))
        for i in range(8, -1, -1):
            u = (i / 8.0) * 2.0 - 1.0
            rx = u * 0.62
            ry = 1.40 + 0.12 * (1.0 - u * u)
            ring.append(bm_rf.verts.new(ec.g2b((rx, ry, rz))))
        rf_rings.append(ring)
    n_rr = len(rf_rings[0])
    for k in range(len(rf_rings) - 1):
        for i in range(n_rr):
            j = (i + 1) % n_rr
            bm_rf.faces.new((rf_rings[k][i], rf_rings[k + 1][i], rf_rings[k + 1][j], rf_rings[k][j]))
    bm_rf.faces.new(list(reversed(rf_rings[0])))
    bm_rf.faces.new(rf_rings[-1])
    ec.finalize_bmesh("Fishing_CabinBlueRoof", bm_rf, mats["fishing_blue"], col, root,
                      smooth=True, smooth_angle_deg=45.0, uv_scale=0.8)

    # Framed Cabin Windows (ShipWin_*)
    ec.add_box("ShipWin_FishingFront", (0.86, 0.36, 0.07), (0.0, 1.20, -1.27), mats["ship_window"], col, root)
    ec.add_box("ShipWin_FishingPort",  (0.07, 0.34, 0.86), (-0.53, 1.20, -0.64), mats["ship_window"], col, root)
    ec.add_box("ShipWin_FishingStbd",  (0.07, 0.34, 0.86), ( 0.53, 1.20, -0.64), mats["ship_window"], col, root)
    # Small roof mast & all-round anchor lamp
    ec.add_cyl("Fishing_RoofMast", 0.025, 0.018, 0.72, (0.0, 1.94, -0.58), mats["stainless"], col, root, segs=8)
    add_sphere_g("Fishing_MastLight", (0.0, 2.33, -0.58), 0.06, mats["led_white"], col, root)

    # 4) Working Aft Cockpit: Engine Box, Net Hauling Roller, Orange Crates/Buoys, Coiled Rope & Tire Fenders
    ec.add_box("Fishing_EngineBox", (0.58, 0.42, 0.72), (0.0, 0.49, 0.72), mats["teak_wood"], col, root, bevel=0.02)
    # Aft galvanized net hauling roller mounted across stern transom
    for sx in (-0.42, 0.42):
        ec.add_box(f"Fishing_RollerPost_{sx:.1f}", (0.05, 0.32, 0.08), (sx, 0.74, 2.08), mats["alum_marine"], col, root)
    ec.add_cyl("Fishing_NetRoller", 0.075, 0.075, 0.88, (0.0, 0.84, 2.08),
               mats["stainless"], col, root, rot_deg_g=(0, 0, 90), segs=14)
    # Stacked orange fishing crates + bright orange float buoys in cockpit
    ec.add_box("Fishing_Crate1", (0.44, 0.24, 0.56), (-0.36, 0.40, 1.38), mats["maritime_orange"], col, root, rot_deg_g=(0, 12, 0), bevel=0.015)
    ec.add_box("Fishing_Crate2", (0.42, 0.22, 0.52), ( 0.34, 0.39, 1.48), mats["fishing_blue"], col, root, rot_deg_g=(0, -8, 0), bevel=0.015)
    add_sphere_g("Fishing_Buoy1", ( 0.36, 0.58, 1.42), 0.13, mats["maritime_orange"], col, root)
    add_sphere_g("Fishing_Buoy2", ( 0.20, 0.56, 1.62), 0.11, mats["maritime_orange"], col, root)
    add_sphere_g("Fishing_Buoy3", (-0.32, 0.59, 1.32), 0.12, mats["led_amber"], col, root)
    # Coiled mooring rope on foredeck
    add_coiled_rope("Fishing_BowRope", (0.0, 0.70, -1.62), 0.06, 0.24, 3, mats["rope_hemp"], col, root)
    # 4 Black rubber fender tires slung cleanly with rope lanyards along port & starboard gunwales
    for side in (-1.0, 1.0):
        for tz in (-0.55, 0.92):
            tx = side * (taka_x(tz, 0.34) + 0.05)
            add_tire_fender(f"Fishing_Tire_{'P' if side < 0 else 'S'}_{tz:.1f}",
                            (tx, 0.34, tz), 0.13, 0.055, mats["rubber_fender"], col, root)
            ec.add_strut(f"Fishing_TireRope_{'P' if side < 0 else 'S'}_{tz:.1f}",
                         (tx, 0.44, tz), (side * c_beam(tz), c_sheer(tz) + 0.01, tz),
                         0.010, mats["rope_hemp"], col, root, segs=5)

    return col, root


# ===========================================================================
# VESSEL 4: COAST GUARD SAR RIB — 4.0 m x 1.65 m
# ===========================================================================
def build_moored_sar_rib(mats):
    col = ec.make_col("Col_Moored_SAR_RIB")
    root = ec.add_empty("MooredSarRib_Root", (0, 0, 0), col, size=0.7)

    # 1) Sculpted Dark Charcoal Deep-V Rigid Fiberglass Hull (inside pontoons: z in [-1.72..+1.55])
    c_hx = PchipCurve([(-1.72, 0.02), (-1.25, 0.42), (-0.45, 0.58), (0.65, 0.58), (1.55, 0.56)])
    c_hk = PchipCurve([(-1.72, 0.22), (-1.30, -0.26), (-0.45, -0.38), (0.65, -0.34), (1.55, -0.28)])
    c_ht = PchipCurve([(-1.72, 0.38), (-1.00, 0.24), (0.20, 0.18), (1.55, 0.18)])

    z_h = [-1.72, -1.48, -1.15, -0.75, -0.30, 0.20, 0.70, 1.15, 1.55]
    bm_hull = bmesh.new()
    sg, pg = [], []
    for z in z_h:
        ky, ty, bx = c_hk(z), c_ht(z), c_hx(z)
        cy = lerp(ky, ty, 0.58)
        sec = [(0.0, ky), (bx * 0.45, lerp(ky, cy, 0.42)), (bx * 0.92, cy), (bx, ty)]
        sc, pc = [], []
        for idx, (xw, y) in enumerate(sec):
            if idx == 0 or xw < 0.004:
                v = bm_hull.verts.new(ec.g2b((0.0, y, z)))
                sc.append(v); pc.append(v)
            else:
                sc.append(bm_hull.verts.new(ec.g2b((xw, y, z))))
                pc.append(bm_hull.verts.new(ec.g2b((-xw, y, z))))
        sg.append(sc); pg.append(pc)
    for iz in range(len(z_h) - 1):
        for iy in range(3):
            vs_s = [sg[iz][iy], sg[iz + 1][iy], sg[iz + 1][iy + 1], sg[iz][iy + 1]]
            vs_p = [pg[iz + 1][iy], pg[iz][iy], pg[iz][iy + 1], pg[iz + 1][iy + 1]]
            for vs in (vs_s, vs_p):
                u = []
                for v in vs:
                    if not u or u[-1] != v:
                        u.append(v)
                if len(u) > 1 and u[0] == u[-1]:
                    u.pop()
                if len(u) >= 3:
                    try:
                        bm_hull.faces.new(u).material_index = 0
                    except ValueError:
                        pass
        # Recessed non-slip grey interior deck floor (mat 1)
        try:
            bm_hull.faces.new((pg[iz][-1], pg[iz + 1][-1], sg[iz + 1][-1], sg[iz][-1])).material_index = 1
        except ValueError:
            pass
    # Structural transom bulkhead rising to y = 0.56 at z = +1.55
    for iy in range(3):
        try:
            bm_hull.faces.new((pg[-1][iy], sg[-1][iy], sg[-1][iy + 1], pg[-1][iy + 1])).material_index = 0
        except ValueError:
            pass
    h_obj = ec.finalize_bmesh("RIB_RigidHull", bm_hull, mats["rib_hull_dark"], col, root,
                              smooth=True, smooth_angle_deg=35.0, uv_scale=0.6)
    ec.set_mat(h_obj, mats["patrol_deck_grey"], 1)
    ec.add_box("RIB_TransomBoard", (1.16, 0.42, 0.12), (0.0, 0.34, 1.54), mats["rib_hull_dark"], col, root, bevel=0.02)

    # 2) Segmented Bright Rescue-Orange Inflatable Hypalon Pontoons (Continuous U-Collar + Conical End-Cones!)
    # Centerline of pontoon tube: port stern (+1.68) -> curved nose (-1.78) -> stbd stern (+1.68), radius ~0.235 m
    # Max outer beam = 0.59 + 0.235 = 0.825 m -> 1.65 m beam! Max bow = -1.78 - 0.22 = -2.00 m!
    tube_path = [
        # Port conical end-cone tail (+2.00) -> port tube forward
        (-0.59, 0.26,  2.00, 0.035),
        (-0.59, 0.26,  1.82, 0.165),
        (-0.59, 0.26,  1.62, 0.235),
        (-0.59, 0.26,  1.05, 0.238),
        (-0.59, 0.26,  0.40, 0.238),
        (-0.59, 0.27, -0.25, 0.236),
        (-0.57, 0.30, -0.82, 0.232),
        (-0.48, 0.36, -1.28, 0.224),
        (-0.30, 0.43, -1.62, 0.212),
        # Bow nose apex (smoothly rounded upturned nose)
        ( 0.00, 0.48, -1.78, 0.205),
        # Starboard tube sweeping aft -> stbd conical end-cone tail
        ( 0.30, 0.43, -1.62, 0.212),
        ( 0.48, 0.36, -1.28, 0.224),
        ( 0.57, 0.30, -0.82, 0.232),
        ( 0.59, 0.27, -0.25, 0.236),
        ( 0.59, 0.26,  0.40, 0.238),
        ( 0.59, 0.26,  1.05, 0.238),
        ( 0.59, 0.26,  1.62, 0.235),
        ( 0.59, 0.26,  1.82, 0.165),
        ( 0.59, 0.26,  2.00, 0.035),
    ]
    pts_t = [(p[0], p[1], p[2]) for p in tube_path]
    rads_t = [p[3] for p in tube_path]

    bm_tube = bmesh.new()
    add_tube_path(bm_tube, pts_t, 0.235, segs=14, radii=rads_t, mat_idx=0)
    # Color end-cone tips black (first & last segments)
    for f in bm_tube.faces:
        cz = -f.calc_center_median().y  # Godot Z
        if cz > 1.76:
            f.material_index = 1
    tube_obj = ec.finalize_bmesh("RIB_InflatablePontoons", bm_tube, mats["rib_hypalon"], col, root,
                                 smooth=True, smooth_angle_deg=55.0, uv_scale=0.8)
    ec.set_mat(tube_obj, mats["rubber_fender"], 1)

    # Helper: exact interpolated (x, y, r) along starboard side of tube_path for millimeter-snug seams!
    stbd_tp = sorted([p for p in tube_path if p[0] >= 0.0 and p[2] <= 1.65], key=lambda p: p[2])
    c_rib_x = PchipCurve([(p[2], p[0]) for p in stbd_tp])
    c_rib_y = PchipCurve([(p[2], p[1]) for p in stbd_tp])
    c_rib_r = PchipCurve([(p[2], p[3]) for p in stbd_tp])

    # Black perimeter rub-strake (exact outward horizontal normal!), exact seam bands, grab handles & lifelines!
    bm_acc = bmesh.new()
    rub_pts = []
    sub_tp = tube_path[2:-2]
    for k, (x, y, z, r) in enumerate(sub_tp):
        p_prev = sub_tp[max(0, k - 1)]
        p_next = sub_tp[min(len(sub_tp) - 1, k + 1)]
        tx_d = p_next[0] - p_prev[0]
        tz_d = p_next[2] - p_prev[2]
        t_len = math.hypot(tx_d, tz_d) + 1e-6
        # Outward normal in XZ plane (path goes port stern -> bow -> stbd stern, so left-hand normal points outward!)
        nx_d = tz_d / t_len
        nz_d = -tx_d / t_len
        # Ensure normal always points outward away from boat interior (0, 0)
        if nx_d * x + nz_d * (z - 0.1) < 0.0:
            nx_d, nz_d = -nx_d, -nz_d
        rub_pts.append((x + nx_d * (r + 0.008), y, z + nz_d * (r + 0.008)))
    add_tube_path(bm_acc, rub_pts, 0.026, segs=6, mat_idx=0)

    # Exact-fitted circumferential Hypalon chamber seam bands + molded rubber grab handles
    for side in (-1.0, 1.0):
        for sz in (-0.55, 0.35, 1.15):
            cx_s = side * c_rib_x(sz)
            cy_s = c_rib_y(sz)
            cr_s = c_rib_r(sz) + 0.006
            ring_p = []
            for i in range(12):
                a = (i / 12.0) * 2.0 * math.pi
                ring_p.append((cx_s + math.cos(a) * cr_s, cy_s + math.sin(a) * cr_s, sz))
            add_tube_path(bm_acc, ring_p, 0.013, segs=5, closed_loop=True, mat_idx=0)
        # Molded rubber grab handles atop tubes
        for hz in (-0.85, -0.05, 0.78):
            hx_s = side * c_rib_x(hz)
            hy_s = c_rib_y(hz) + c_rib_r(hz)
            add_tube_path(bm_acc, [(hx_s, hy_s - 0.005, hz - 0.11),
                                   (hx_s, hy_s + 0.038, hz - 0.06),
                                   (hx_s, hy_s + 0.038, hz + 0.06),
                                   (hx_s, hy_s - 0.005, hz + 0.11)], 0.016, segs=5, mat_idx=0)
        # Draped braided safety lifeline festooned along outer-upper tube edge (mat 1 = rope_hemp)
        life_pts = []
        l_zs = [-1.20, -0.45, 0.30, 1.05]
        for ai in range(len(l_zs) - 1):
            z0, z1 = l_zs[ai], l_zs[ai + 1]
            for s in range(5):
                t = s / 4.0
                zz = lerp(z0, z1, t)
                sag = -0.048 * math.sin(t * math.pi)
                lx = side * (c_rib_x(zz) + c_rib_r(zz) * 0.74)
                ly = c_rib_y(zz) + c_rib_r(zz) * 0.72 + sag
                life_pts.append((lx, ly, zz))
        add_tube_path(bm_acc, life_pts, 0.013, segs=5, mat_idx=1)

    acc_obj = ec.finalize_bmesh("RIB_TubeHardware", bm_acc, mats["rubber_fender"], col, root,
                                smooth=True, smooth_angle_deg=50.0, uv_scale=2.0)
    ec.set_mat(acc_obj, mats["rope_hemp"], 1)

    # 3) Center Steering Jockey Console with Windshield, Stainless Grab Hoop & Bolster Seat
    ec.add_box("RIB_ConsoleBase", (0.56, 0.68, 0.62), (0.0, 0.52, -0.25),
               mats["rib_hull_dark"], col, root, bevel=0.04)
    ec.add_box("RIB_DashPanel", (0.52, 0.24, 0.28), (0.0, 0.86, -0.22),
               mats["steel_dark"], col, root, rot_deg_g=(24, 0, 0), bevel=0.02)
    # Tinted acrylic windshield (ShipWin_*)
    ec.add_box("ShipWin_RibWindshield", (0.52, 0.36, 0.035), (0.0, 1.06, -0.40),
               mats["patrol_window"], col, root, rot_deg_g=(-26, 0, 0))
    # Stainless console grab-rail hoop around windshield
    bm_ch = bmesh.new()
    add_tube_path(bm_ch, [(-0.29, 0.78, -0.44), (-0.29, 1.24, -0.48),
                          ( 0.29, 1.24, -0.48), ( 0.29, 0.78, -0.44)], 0.016, segs=7)
    ec.finalize_bmesh("RIB_ConsoleHoop", bm_ch, mats["stainless"], col, root, smooth=True)
    # Stainless steering wheel & throttle lever
    add_torus_g("RIB_SteeringWheel", (0.0, 0.86, 0.10), 0.14, 0.016, mats["stainless"], col, root, rot_deg_g=(65, 0, 0))
    ec.add_strut("RIB_Throttle", (0.20, 0.88, -0.05), (0.22, 1.02, -0.10), 0.012, mats["stainless"], col, root)
    # Padded black jockey straddle seat behind console
    ec.add_box("RIB_JockeyPod", (0.36, 0.44, 0.72), (0.0, 0.40, 0.48), mats["rib_hull_dark"], col, root, bevel=0.03)
    ec.add_box("RIB_JockeyCushion", (0.38, 0.14, 0.74), (0.0, 0.66, 0.48), mats["rubber_fender"], col, root, bevel=0.04)

    # 4) Stainless Steel Aft A-Frame Rollbar with Nav Lights
    bm_af = bmesh.new()
    af_pts = [
        (-0.56, 0.46, 1.32),
        (-0.52, 1.15, 1.38),
        (-0.36, 1.56, 1.44),
        ( 0.36, 1.56, 1.44),
        ( 0.52, 1.15, 1.38),
        ( 0.56, 0.46, 1.32),
    ]
    add_tube_path(bm_af, af_pts, 0.028, segs=10)
    for side in (-1.0, 1.0):
        add_tube_path(bm_af, [(side * 0.56, 0.46, 1.02), (side * 0.44, 1.38, 1.41)], 0.020, segs=8)
    ec.finalize_bmesh("RIB_StainlessAFrame", bm_af, mats["stainless"], col, root, smooth=True)
    add_sphere_g("RIB_NavWhite", (0.0, 1.66, 1.44), 0.055, mats["led_white"], col, root)
    add_sphere_g("RIB_NavRed",   (-0.42, 1.52, 1.44), 0.045, mats["led_red"], col, root)
    add_sphere_g("RIB_NavGreen", ( 0.42, 1.52, 1.44), 0.045, mats["led_green"], col, root)

    # 5) Twin Sculpted Outboard Motors at Transom (x = ±0.24, z = +1.72)
    for side, tag in [(-1.0, "Port"), (1.0, "Stbd")]:
        ox = side * 0.24
        # Sculpted aerodynamic outboard cowling hood
        ec.add_box(f"RIB_OutboardCowl_{tag}", (0.28, 0.44, 0.46), (ox, 0.72, 1.72),
                   mats["rib_hull_dark"], col, root, bevel=0.07)
        ec.add_box(f"RIB_OutboardStripe_{tag}", (0.30, 0.07, 0.38), (ox, 0.76, 1.72),
                   mats["patrol_orange"], col, root)
        # Transom clamp bracket & leg shaft down into water
        ec.add_box(f"RIB_OutboardBracket_{tag}", (0.16, 0.28, 0.22), (ox, 0.44, 1.60),
                   mats["alum_marine"], col, root)
        ec.add_box(f"RIB_OutboardLeg_{tag}", (0.10, 0.72, 0.20), (ox, 0.14, 1.74),
                   mats["steel_dark"], col, root, bevel=0.02)
        # Anti-cavitation plate + torpedo lower gearcase + skeg + miniature 3-blade prop!
        ec.add_box(f"RIB_OutboardCavPlate_{tag}", (0.24, 0.025, 0.28), (ox, -0.18, 1.76),
                   mats["steel_dark"], col, root)
        ec.add_cyl(f"RIB_OutboardTorpedo_{tag}", 0.065, 0.045, 0.36, (ox, -0.28, 1.78),
                   mats["steel_dark"], col, root, rot_deg_g=(90, 0, 0), segs=12)
        ec.add_box(f"RIB_OutboardSkeg_{tag}", (0.025, 0.16, 0.14), (ox, -0.38, 1.78),
                   mats["steel_dark"], col, root)
        add_marine_propeller(f"RIB_OutboardProp_{tag}", (ox, -0.28, 1.98), radius=0.11, n_blades=3,
                             mat_bronze=mats["stainless"], col=col, parent=root, hub_r=0.032, hub_len=0.09)

    return col, root


# ===========================================================================
# VESSEL 5: CHUNKY HARBOR WORK TUGBOAT — 5.2 m x 2.10 m
# ===========================================================================
def build_moored_tug(mats):
    col = ec.make_col("Col_Moored_Tug")
    root = ec.add_empty("MooredTug_Root", (0, 0, 0), col, size=0.8)

    # Sturdy full-bodied round-bow harbor tug hull (z in [-2.55 bow .. +2.55 stern], beam 2.10 m)
    c_beam = PchipCurve([
        (-2.55, 0.14),  # Broad blunt push-bow!
        (-2.30, 0.68),
        (-1.80, 0.96),
        (-1.00, 1.05),  # 2.10 m beam
        (0.80,  1.05),
        (1.85,  0.96),
        (2.35,  0.80),
        (2.55,  0.62),  # Round sturdy tug stern
    ])
    c_keel = PchipCurve([
        (-2.55,  0.22),
        (-2.20, -0.45),
        (-1.40, -0.68),  # Deep chunky tug draft -0.68 m
        (0.90,  -0.68),
        (1.85,  -0.46),
        (2.55,  -0.14),
    ])
    c_sheer = PchipCurve([
        (-2.55, 1.04),  # High proud tug push-bow!
        (-1.60, 0.88),
        (-0.30, 0.72),
        (1.20,  0.70),
        (2.55,  0.76),
    ])

    def tug_x(z, y):
        ky, sy = c_keel(z), c_sheer(z)
        if y <= ky + 1e-4:
            return 0.0
        u = clamp((y - ky) / max(sy - ky, 0.05), 0.0, 1.0)
        return c_beam(z) * (1.0 - (1.0 - u) ** 2.8) ** 0.62

    # 1) Chunky Slate-Grey & Anti-Fouling Red Hull with Solid Bulwark Perimeter
    z_st = [-2.55, -2.38, -2.10, -1.70, -1.20, -0.60, 0.0, 0.65, 1.30, 1.85, 2.25, 2.55]
    bm_h = bmesh.new()
    sg, pg = [], []
    for z in z_st:
        ky, sy = c_keel(z), c_sheer(z)
        y_af = clamp(-0.02, ky, sy)
        ys = [lerp(ky, y_af, k / 3.0) for k in range(4)]
        ys += [lerp(y_af, sy, k / 3.0) for k in range(1, 4)]
        ys.append(sy + 0.30)  # Solid steel deck bulwark rising +0.30 m above deck!
        sc, pc = [], []
        for idx, y in enumerate(ys):
            xw = 0.0 if idx == 0 else tug_x(z, min(y, sy))
            if xw < 0.004:
                v = bm_h.verts.new(ec.g2b((0.0, y, z)))
                sc.append(v); pc.append(v)
            else:
                sc.append(bm_h.verts.new(ec.g2b((xw, y, z))))
                pc.append(bm_h.verts.new(ec.g2b((-xw, y, z))))
        sg.append(sc); pg.append(pc)

    def quad_t(bm, vs, m):
        u = []
        for v in vs:
            if not u or u[-1] != v:
                u.append(v)
        if len(u) > 1 and u[0] == u[-1]:
            u.pop()
        if len(u) >= 3:
            try:
                f = bm.faces.new(u); f.material_index = m
            except ValueError:
                pass

    for iz in range(len(z_st) - 1):
        for iy in range(len(sg[0]) - 1):
            m_idx = 0 if iy < 3 else (1 if iy < 6 else 2)  # antifoul -> slate hull -> crimson bulwark band!
            quad_t(bm_h, (sg[iz][iy], sg[iz + 1][iy], sg[iz + 1][iy + 1], sg[iz][iy + 1]), m_idx)
            quad_t(bm_h, (pg[iz + 1][iy], pg[iz][iy], pg[iz][iy + 1], pg[iz + 1][iy + 1]), m_idx)
    # Close broad bow stem & rounded stern
    for iy in range(len(sg[0]) - 1):
        m_idx = 0 if iy < 3 else (1 if iy < 6 else 2)
        quad_t(bm_h, (sg[0][iy], pg[0][iy], pg[0][iy + 1], sg[0][iy + 1]), m_idx)
        quad_t(bm_h, (pg[-1][iy], sg[-1][iy], sg[-1][iy + 1], pg[-1][iy + 1]), m_idx)
    # Working deck surface at sheer level (iy = -2) + inner bulwark sides
    for iz in range(len(z_st) - 1):
        quad_t(bm_h, (pg[iz][-2], pg[iz + 1][-2], sg[iz + 1][-2], sg[iz][-2]), 3)
        quad_t(bm_h, (pg[iz + 1][-1], pg[iz][-1], pg[iz][-2], pg[iz + 1][-2]), 1)
        quad_t(bm_h, (sg[iz][-1], sg[iz + 1][-1], sg[iz + 1][-2], sg[iz][-2]), 1)
    quad_t(bm_h, (sg[-1][-1], pg[-1][-1], pg[-1][-2], sg[-1][-2]), 1)
    quad_t(bm_h, (pg[0][-1], sg[0][-1], sg[0][-2], pg[0][-2]), 1)

    h_obj = ec.finalize_bmesh("Tug_Hull", bm_h, mats["hull_antifoul_red"], col, root,
                              smooth=True, smooth_angle_deg=35.0, uv_scale=0.5)
    ec.set_mat(h_obj, mats["tug_slate"], 1)
    ec.set_mat(h_obj, mats["tug_crimson"], 2)
    ec.set_mat(h_obj, mats["deck_steel_grey"], 3)

    # Underwater shrouded Kort-nozzle propeller & tug rudder
    ec.add_box("Tug_Skeg", (0.14, 0.36, 1.25), (0.0, -0.48, 1.30), mats["hull_antifoul_red"], col, root)
    ec.add_hollow_pipe_segment("Tug_KortNozzle", 0.24, 0.29, 0.34, (0.0, -0.46, 2.02), (0, 0, 0),
                               mats["tug_slate"], col, root, segs=16)
    add_marine_propeller("Tug_Propeller", (0.0, -0.46, 2.02), radius=0.22, n_blades=4,
                         mat_bronze=mats["bronze_prop"], col=col, parent=root, hub_r=0.055, hub_len=0.16)
    ec.add_box("Tug_Rudder", (0.07, 0.46, 0.34), (0.0, -0.44, 2.40), mats["hull_antifoul_red"], col, root, bevel=0.015)

    # 2) Heavy Black Cylindrical Bow Push-Fender, Vertical Push-Knees, Rubrail & 6 Side Tire Fenders
    bm_fend = bmesh.new()
    # Continuous thick perimeter rubber belting around sheer
    belt_pts = [(-c_beam(z) - 0.03, c_sheer(z) - 0.02, z) for z in reversed(z_st)] + \
               [( c_beam(z) + 0.03, c_sheer(z) - 0.02, z) for z in z_st[1:]]
    add_tube_path(bm_fend, belt_pts, 0.085, segs=8)
    # Chunky upper cylindrical bow push-pudding wrapping around blunt push-bow!
    bow_pud = [
        (-0.88, 1.06, -1.96),
        (-0.68, 1.14, -2.36),
        (-0.32, 1.20, -2.58),
        ( 0.00, 1.22, -2.64),
        ( 0.32, 1.20, -2.58),
        ( 0.68, 1.14, -2.36),
        ( 0.88, 1.06, -1.96),
    ]
    add_tube_path(bm_fend, bow_pud, 0.165, segs=10)
    # Lower bow cylinder bumper
    bow_pud2 = [(p[0] * 0.96, p[1] - 0.34, p[2] - 0.02) for p in bow_pud[1:-1]]
    add_tube_path(bm_fend, bow_pud2, 0.135, segs=8)
    ec.finalize_bmesh("Tug_BowAndBeltFenders", bm_fend, mats["rubber_fender"], col, root,
                      smooth=True, smooth_angle_deg=50.0, uv_scale=1.5)
    # 6 heavy black rubber tire fenders hugged snugly against hull + rope lanyards up to bulwark!
    for side in (-1.0, 1.0):
        for tz in (-1.15, 0.05, 1.25):
            tx = side * (tug_x(tz, 0.42) + 0.06)
            add_tire_fender(f"Tug_Tire_{'P' if side < 0 else 'S'}_{tz:.1f}",
                            (tx, 0.42, tz), 0.17, 0.072, mats["rubber_fender"], col, root)
            ec.add_strut(f"Tug_TireLanyard_{'P' if side < 0 else 'S'}_{tz:.1f}",
                         (tx, 0.56, tz), (side * c_beam(tz), c_sheer(tz) + 0.24, tz),
                         0.012, mats["rope_hemp"], col, root, segs=5)

    # 3) Crimson-and-White Wheelhouse with Angled Windows (ShipWin_*) & Visor Brow
    # Lower rugged crimson deckhouse coaming (y = 0.72..1.52, z = -1.15..+0.80, W = 1.44)
    ec.add_box("Tug_DeckhouseLower", (1.44, 0.84, 1.95), (0.0, 1.14, -0.18),
               mats["tug_crimson"], col, root, bevel=0.04)
    # Crisp white upper wheelhouse with slight forward-raked glare-cutting bridge face (y = 1.52..2.42)
    bm_tw = bmesh.new()
    b0 = bm_tw.verts.new(ec.g2b((-0.68, 1.52, -1.06)))
    b1 = bm_tw.verts.new(ec.g2b(( 0.68, 1.52, -1.06)))
    b2 = bm_tw.verts.new(ec.g2b(( 0.68, 1.52,  0.56)))
    b3 = bm_tw.verts.new(ec.g2b((-0.68, 1.52,  0.56)))
    t0 = bm_tw.verts.new(ec.g2b((-0.72, 2.40, -1.20)))
    t1 = bm_tw.verts.new(ec.g2b(( 0.72, 2.40, -1.20)))
    t2 = bm_tw.verts.new(ec.g2b(( 0.70, 2.40,  0.58)))
    t3 = bm_tw.verts.new(ec.g2b((-0.70, 2.40,  0.58)))
    bm_tw.faces.new((b0, b1, b2, b3))
    bm_tw.faces.new((t3, t2, t1, t0))
    bm_tw.faces.new((b0, t0, t1, b1))
    bm_tw.faces.new((b1, t1, t2, b2))
    bm_tw.faces.new((b2, t2, t3, b3))
    bm_tw.faces.new((b3, t3, t0, b0))
    ec.finalize_bmesh("Tug_WheelhouseUpper", bm_tw, mats["super_white"], col, root, smooth=False, uv_scale=0.5)
    # Overhanging wheelhouse roof visor + white safety handrail
    ec.add_box("Tug_WheelhouseRoof", (1.62, 0.11, 2.02), (0.0, 2.44, -0.32),
               mats["tug_crimson"], col, root, bevel=0.03)

    # Angled wrap-around wheelhouse windows (ALL NAMED ShipWin_*!)
    ec.add_box("ShipWin_TugFront", (1.18, 0.48, 0.08), (0.0, 2.04, -1.16),
               mats["ship_window"], col, root, rot_deg_g=(-9.0, 0, 0))
    ec.add_box("ShipWin_TugPort",  (0.08, 0.48, 1.24), (-0.71, 2.04, -0.30), mats["ship_window"], col, root)
    ec.add_box("ShipWin_TugStbd",  (0.08, 0.48, 1.24), ( 0.71, 2.04, -0.30), mats["ship_window"], col, root)
    ec.add_box("ShipWin_TugAft",   (1.06, 0.44, 0.08), ( 0.0,  2.04,  0.58), mats["ship_window"], col, root)
    # Front window mullions
    for mx in (-0.28, 0.28):
        ec.add_box(f"Tug_WinMull_{mx:.1f}", (0.055, 0.52, 0.10), (mx, 2.04, -1.17),
                   mats["super_white"], col, root, rot_deg_g=(-9.0, 0, 0))

    # 4) Black-Capped Tug Funnel, Towing Mast & Searchlight
    ec.add_cyl("Tug_FunnelBody", 0.24, 0.20, 1.15, (0.0, 2.15, 0.92),
               mats["tug_crimson"], col, root, rot_deg_g=(-6.0, 0, 0), segs=16)
    ec.add_cyl("Tug_FunnelCap", 0.21, 0.20, 0.26, (0.0, 2.82, 0.99),
               mats["anchor_iron"], col, root, rot_deg_g=(-6.0, 0, 0), segs=16)
    ec.add_cyl("Tug_ExhaustStack", 0.07, 0.065, 0.28, (0.0, 3.04, 1.01),
               mats["steel_dark"], col, root, rot_deg_g=(-6.0, 0, 0), segs=10)
    # Roof towing mast with vertical towing lights + port/stbd nav lights + roof spotlight
    ec.add_cyl("Tug_Mast", 0.045, 0.028, 0.96, (0.0, 2.95, -0.42), mats["super_white"], col, root, segs=10)
    ec.add_box("Tug_MastYard", (0.96, 0.04, 0.04), (0.0, 3.05, -0.42), mats["super_white"], col, root)
    add_sphere_g("Tug_NavTop1",  ( 0.00, 3.45, -0.42), 0.065, mats["led_white"], col, root)
    add_sphere_g("Tug_NavTop2",  ( 0.00, 3.22, -0.42), 0.055, mats["led_amber"], col, root)
    add_sphere_g("Tug_NavPort",  (-0.78, 2.38, -0.42), 0.060, mats["led_red"], col, root)
    add_sphere_g("Tug_NavStbd",  ( 0.78, 2.38, -0.42), 0.060, mats["led_green"], col, root)
    ec.add_cyl("Tug_Searchlight", 0.08, 0.09, 0.16, (0.36, 2.60, -1.06),
               mats["stainless"], col, root, rot_deg_g=(90, 0, 0), segs=12)

    # 5) Aft Heavy H-Bitt Towing Hook, Tow-Line Guide Arch, Coiled Tow Hawser & Life-Ring
    # Heavy cruciform H-bitt towing bollard (z = +1.42)
    ec.add_box("Tug_HBittBase", (0.64, 0.10, 0.34), (0.0, 0.76, 1.42), mats["anchor_iron"], col, root)
    for sx in (-0.22, 0.22):
        ec.add_cyl(f"Tug_HBittPost_{sx:.1f}", 0.075, 0.075, 0.62, (sx, 1.08, 1.42), mats["anchor_iron"], col, root, segs=12)
    ec.add_cyl("Tug_HBittCross", 0.065, 0.065, 0.72, (0.0, 1.24, 1.42),
               mats["anchor_iron"], col, root, rot_deg_g=(0, 0, 90), segs=12)
    # Steel towing hook protruding aft from H-bitt
    ec.add_box("Tug_TowHook", (0.12, 0.14, 0.32), (0.0, 1.10, 1.66), mats["maritime_orange"], col, root, bevel=0.02)
    # Heavy steel tow-line guide arch spanning aft working deck
    bm_tarch = bmesh.new()
    add_tube_path(bm_tarch, [(-0.88, 0.98, 2.02), (-0.78, 1.34, 2.02),
                             ( 0.00, 1.44, 2.02), ( 0.78, 1.34, 2.02), (0.88, 0.98, 2.02)], 0.042, segs=10)
    ec.finalize_bmesh("Tug_TowGuideArch", bm_tarch, mats["tug_slate"], col, root, smooth=True)
    # Coiled heavy hemp tow hawser on aft deck + bright orange life-ring on side of deckhouse!
    add_coiled_rope("Tug_TowHawser", (0.48, 0.73, 1.88), 0.10, 0.34, 4, mats["rope_hemp"], col, root)
    add_life_ring("Tug_LifeRing", (0.76, 1.18, 0.15), 0.24,
                  mats["maritime_orange"], mats["super_white"], col, root, rot_deg_g=(0, 90, 0))

    return col, root


# ---------------------------------------------------------------------------
# Verification Helpers & Cycles Preview Renderer
# ---------------------------------------------------------------------------
def verify_vessel(name, col, req_nodes=()):
    objs, tris = ec.count_stats(col)
    all_names = [o.name for o in col.objects]
    win_names = [n for n in all_names if n.startswith("ShipWin_")]
    # Compute exact Godot bounding box across all mesh vertices
    g_min = [1e9, 1e9, 1e9]
    g_max = [-1e9, -1e9, -1e9]
    deps = bpy.context.evaluated_depsgraph_get()
    for o in col.objects:
        if o.type != 'MESH':
            continue
        eo = o.evaluated_get(deps)
        mw = eo.matrix_world
        m = eo.to_mesh()
        for v in m.vertices:
            wp = mw @ v.co
            gp = (wp.x, wp.z, -wp.y)
            for k in range(3):
                g_min[k] = min(g_min[k], gp[k])
                g_max[k] = max(g_max[k], gp[k])
        eo.to_mesh_clear()
    missing = [rn for rn in req_nodes if rn not in all_names]
    print(f"[VERIFY] {name}: {objs} meshes, {tris:,} tris, ShipWin_*={len(win_names)} {win_names}")
    print(f"         Bounds (Godot m): X=[{g_min[0]:.2f}, {g_max[0]:.2f}] ({g_max[0]-g_min[0]:.2f}m) "
          f"Y=[{g_min[1]:.2f}, {g_max[1]:.2f}] ({g_max[1]-g_min[1]:.2f}m) "
          f"Z=[{g_min[2]:.2f}, {g_max[2]:.2f}] ({g_max[2]-g_min[2]:.2f}m)")
    for rn in req_nodes:
        obj = bpy.data.objects.get(rn)
        if obj is not None:
            gp = ec.b2g(obj.matrix_world.translation)
            print(f"         Pivot '{rn}' @ Godot {gp} (children={len(obj.children)})")
    if missing:
        raise RuntimeError(f"{name} missing required nodes: {missing}")
    return objs, tris


def set_col_hide_render(col, hide):
    col.hide_render = hide
    for o in col.objects:
        o.hide_render = hide


def build_preview_ocean(prev_col, mats):
    """Translucent maritime ocean water plane at y = 0.0 for hero verification renders."""
    bm = bmesh.new()
    s = 120.0
    v0 = bm.verts.new(ec.g2b((-s, 0.0, -s)))
    v1 = bm.verts.new(ec.g2b(( s, 0.0, -s)))
    v2 = bm.verts.new(ec.g2b(( s, 0.0,  s)))
    v3 = bm.verts.new(ec.g2b((-s, 0.0,  s)))
    bm.faces.new((v0, v1, v2, v3))
    return ec.finalize_bmesh("_PreviewOceanPlane", bm, mats["_preview_ocean"], prev_col,
                             smooth=False, cast_shadow=False, ensure_upward=True)


def main():
    parser = argparse.ArgumentParser(description="Build Open Ocean Ships & Boats GLBs.")
    parser.add_argument("--no-render", action="store_true", help="Skip verification renders")
    parser.add_argument("--samples", type=int, default=16, help="Cycles samples for verification renders")
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    args = parser.parse_args(argv)

    scene = ec.reset_scene()
    os.makedirs(OUT_DIR, exist_ok=True)
    os.makedirs(ec.TEX_DIR, exist_ok=True)
    os.makedirs(RENDERS_DIR, exist_ok=True)

    print(f"[INFO] Output dir: {OUT_DIR}")
    print(f"[INFO] Ship textures dir: {ec.TEX_DIR}")

    mats = build_ship_materials()

    # Build all 5 vessels cleanly centered at (0, 0, 0), y = 0.0 waterline, -Z bow
    col_anatolia, root_anatolia = build_mv_anatolia(mats)
    col_patrol,   root_patrol   = build_patrol_boat(mats)
    col_fishing,  root_fishing  = build_moored_fishing(mats)
    col_rib,      root_rib      = build_moored_sar_rib(mats)
    col_tug,      root_tug      = build_moored_tug(mats)

    bpy.context.view_layer.update()

    # Verify stats, bounding boxes, ShipWin_* names, and required pivot nodes
    verify_vessel("oo_mv_anatolia",    col_anatolia, req_nodes=("RadarBar",))
    verify_vessel("oo_patrol_boat",    col_patrol,   req_nodes=("PatrolBeaconPivot",))
    verify_vessel("oo_moored_fishing", col_fishing)
    verify_vessel("oo_moored_sar_rib", col_rib)
    verify_vessel("oo_moored_tug",     col_tug)

    # Export all 5 GLBs cleanly while EVERY vessel sits at (0, 0, 0)!
    exports = [
        (col_anatolia, os.path.join(OUT_DIR, "oo_mv_anatolia.glb")),
        (col_patrol,   os.path.join(OUT_DIR, "oo_patrol_boat.glb")),
        (col_fishing,  os.path.join(OUT_DIR, "oo_moored_fishing.glb")),
        (col_rib,      os.path.join(OUT_DIR, "oo_moored_sar_rib.glb")),
        (col_tug,      os.path.join(OUT_DIR, "oo_moored_tug.glb")),
    ]
    for col, glb_path in exports:
        ec.export_env_glb(col, glb_path)

    # Preview lighting & sky setup (isolated in PreviewOnly collection — NOT exported!)
    prev = ec.make_col("PreviewOnly")
    ec.setup_world_gradient(scene,
                            bottom_col=(0.04, 0.14, 0.22),
                            horizon_col=(0.48, 0.68, 0.84),
                            top_col=(0.14, 0.38, 0.72),
                            strength=1.15)
    ec.add_sun("SunKey", (45.0, 52.0, -38.0), 4.2, (1.0, 0.96, 0.90), prev, angle_deg=2.2)
    ec.add_sun("SunFill", (-40.0, 20.0, 35.0), 1.0, (0.68, 0.84, 1.0), prev, angle_deg=18.0)
    ec.add_sun("UnderBounce", (10.0, -30.0, 22.0), 1.2, (0.45, 0.78, 0.88), prev, angle_deg=35.0)
    water_plane = build_preview_ocean(prev, mats)

    # Save oo_ships.blend BEFORE temporary fleet render offsets so every ship is at (0,0,0)!
    blend_path = os.path.join(OUT_DIR, "oo_ships.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print(f"[SAVE] {blend_path} ({os.path.getsize(blend_path) / (1024 * 1024):.2f} MB)")

    if not args.no_render:
        ec.configure_cycles(scene, samples=args.samples, exposure=0.05)
        all_ship_cols = [col_anatolia, col_patrol, col_fishing, col_rib, col_tug]

        def solo_render(active_cols, view_dict, show_water=True):
            for c in all_ship_cols:
                set_col_hide_render(c, c not in active_cols)
            water_plane.hide_render = not show_water
            ec.render_views(scene, prev, RENDERS_DIR, [view_dict])

        # 1) MV Anatolia 3/4 Starboard-Bow Hero (waterline + bulbous bow peek + containers + bridge + RadarBar)
        solo_render([col_anatolia], {
            "name": "mv_anatolia_hero.png",
            "pos": (26.5, 11.5, -24.5),
            "tgt": (0.0, 4.2, -0.5),
            "lens": 34.0, "rx": 960, "ry": 600,
        }, show_water=True)

        # 2) MV Anatolia Stern Underwater Close-up (water hidden for crystal-clear prop/rudder/skeg inspection!)
        solo_render([col_anatolia], {
            "name": "mv_anatolia_stern_prop.png",
            "pos": (6.8, -1.6, 20.6),
            "tgt": (0.0, -2.2, 14.8),
            "lens": 36.0, "rx": 960, "ry": 600,
        }, show_water=False)

        # 3) Coast Guard Patrol Boat Hero (full bow-to-stern framing + diagonal stripes + PatrolBeaconPivot)
        solo_render([col_patrol], {
            "name": "patrol_boat_hero.png",
            "pos": (10.6, 4.4, -9.6),
            "tgt": (0.0, 1.4, 0.1),
            "lens": 34.0, "rx": 960, "ry": 600,
        }, show_water=True)

        # 4) All 3 Moored Marina Boats Side-by-Side Showcase (Fishing Taka, SAR RIB, Harbor Tug)
        root_fishing.location = ec.g2b((-3.30, 0.0, 0.0))
        root_rib.location     = ec.g2b(( 0.00, 0.0, 0.25))
        root_tug.location     = ec.g2b(( 3.35, 0.0, 0.0))
        bpy.context.view_layer.update()
        solo_render([col_fishing, col_rib, col_tug], {
            "name": "moored_fleet.png",
            "pos": (6.4, 4.4, -8.8),
            "tgt": (0.15, 0.90, 0.15),
            "lens": 34.0, "rx": 960, "ry": 600,
        }, show_water=True)

        # Restore moored roots back to (0,0,0) cleanly
        root_fishing.location = ec.g2b((0.0, 0.0, 0.0))
        root_rib.location     = ec.g2b((0.0, 0.0, 0.0))
        root_tug.location     = ec.g2b((0.0, 0.0, 0.0))

    print("[DONE] All 5 Open Ocean vessels built, verified, exported & rendered!")


if __name__ == "__main__":
    main()
