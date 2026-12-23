"""Generate watertight sample CAD ROV models (Binary STL in mm Z-Up, ASCII STL in m, OBJ+MTL)."""
import math
import struct
from pathlib import Path


def _sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def _cross(a, b):
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def _norm(v):
    l = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
    if l < 1e-12:
        return (0.0, 1.0, 0.0)
    return (v[0] / l, v[1] / l, v[2] / l)


def _tri_normal(v0, v1, v2):
    return _norm(_cross(_sub(v1, v0), _sub(v2, v0)))


def make_box(cx, cy, cz, sx, sy, sz, mat="body"):
    """Return outward-wound triangles for an axis-aligned watertight box."""
    hx, hy, hz = sx * 0.5, sy * 0.5, sz * 0.5
    p = [
        (cx - hx, cy - hy, cz - hz),  # 0
        (cx + hx, cy - hy, cz - hz),  # 1
        (cx + hx, cy + hy, cz - hz),  # 2
        (cx - hx, cy + hy, cz - hz),  # 3
        (cx - hx, cy - hy, cz + hz),  # 4
        (cx + hx, cy - hy, cz + hz),  # 5
        (cx + hx, cy + hy, cz + hz),  # 6
        (cx - hx, cy + hy, cz + hz),  # 7
    ]
    # Outward CCW faces
    faces = [
        (0, 3, 2, 1),  # -Z
        (4, 5, 6, 7),  # +Z
        (0, 1, 5, 4),  # -Y
        (3, 7, 6, 2),  # +Y
        (0, 4, 7, 3),  # -X
        (1, 2, 6, 5),  # +X
    ]
    tris = []
    for a, b, c, d in faces:
        tris.append((p[a], p[b], p[c], mat))
        tris.append((p[a], p[c], p[d], mat))
    return tris


def make_cylinder(cx, cy, cz, radius, length, axis="z", segments=20, mat="tube"):
    """Return outward-wound triangles for a closed watertight cylinder along axis x, y, or z."""
    hl = length * 0.5
    tris = []

    def pt(angle, h):
        ca = math.cos(angle) * radius
        sa = math.sin(angle) * radius
        if axis == "z":
            return (cx + ca, cy + sa, cz + h)
        elif axis == "y":
            return (cx + ca, cy + h, cz - sa)
        else:  # x
            return (cx + h, cy + ca, cz + sa)

    center_neg = pt(0.0, -hl)
    center_pos = pt(0.0, hl)
    if axis == "z":
        center_neg = (cx, cy, cz - hl)
        center_pos = (cx, cy, cz + hl)
    elif axis == "y":
        center_neg = (cx, cy - hl, cz)
        center_pos = (cx, cy + hl, cz)
    else:
        center_neg = (cx - hl, cy, cz)
        center_pos = (cx + hl, cy, cz)

    for i in range(segments):
        a0 = 2.0 * math.pi * i / segments
        a1 = 2.0 * math.pi * (i + 1) / segments
        p00 = pt(a0, -hl)
        p10 = pt(a1, -hl)
        p01 = pt(a0, hl)
        p11 = pt(a1, hl)
        # Side quad (outward CCW)
        tris.append((p00, p10, p11, mat))
        tris.append((p00, p11, p01, mat))
        # Caps
        tris.append((center_neg, p10, p00, mat))
        tris.append((center_pos, p01, p11, mat))
    return tris


def make_frustum_z(cx, cy, cz, r_back, r_front, length, segments=20, mat="hull"):
    """Closed tapered hull along Z (back at +hl, front at -hl)."""
    hl = length * 0.5
    tris = []
    c_back = (cx, cy, cz + hl)
    c_front = (cx, cy, cz - hl)
    for i in range(segments):
        a0 = 2.0 * math.pi * i / segments
        a1 = 2.0 * math.pi * (i + 1) / segments
        pb0 = (cx + math.cos(a0) * r_back, cy + math.sin(a0) * r_back, cz + hl)
        pb1 = (cx + math.cos(a1) * r_back, cy + math.sin(a1) * r_back, cz + hl)
        pf0 = (cx + math.cos(a0) * r_front, cy + math.sin(a0) * r_front, cz - hl)
        pf1 = (cx + math.cos(a1) * r_front, cy + math.sin(a1) * r_front, cz - hl)
        tris.append((pf0, pf1, pb1, mat))
        tris.append((pf0, pb1, pb0, mat))
        if r_back > 1e-5:
            tris.append((c_back, pb0, pb1, mat))
        if r_front > 1e-5:
            tris.append((c_front, pf1, pf0, mat))
    return tris


def signed_volume(tris):
    vol = 0.0
    for v0, v1, v2, _ in tris:
        c = _cross(v1, v2)
        vol += v0[0] * c[0] + v0[1] * c[1] + v0[2] * c[2]
    return abs(vol) / 6.0


def write_binary_stl(path: Path, tris, header_text: str):
    header = header_text.encode("ascii", errors="ignore")[:80].ljust(80, b" ")
    with open(path, "wb") as f:
        f.write(header)
        f.write(struct.pack("<I", len(tris)))
        for v0, v1, v2, _ in tris:
            n = _tri_normal(v0, v1, v2)
            f.write(struct.pack(
                "<12fH",
                n[0], n[1], n[2],
                v0[0], v0[1], v0[2],
                v1[0], v1[1], v1[2],
                v2[0], v2[1], v2[2],
                0,
            ))


def write_ascii_stl(path: Path, tris, solid_name: str):
    lines = [f"solid {solid_name}"]
    for v0, v1, v2, _ in tris:
        n = _tri_normal(v0, v1, v2)
        lines.append(f"  facet normal {n[0]:.6f} {n[1]:.6f} {n[2]:.6f}")
        lines.append("    outer loop")
        lines.append(f"      vertex {v0[0]:.6f} {v0[1]:.6f} {v0[2]:.6f}")
        lines.append(f"      vertex {v1[0]:.6f} {v1[1]:.6f} {v1[2]:.6f}")
        lines.append(f"      vertex {v2[0]:.6f} {v2[1]:.6f} {v2[2]:.6f}")
        lines.append("    endloop")
        lines.append("  endfacet")
    lines.append(f"endsolid {solid_name}\n")
    path.write_text("\n".join(lines), encoding="ascii")


def write_obj_mtl(obj_path: Path, mtl_path: Path, tris, materials: dict):
    mtl_lines = ["# ROVLab Sample MTL"]
    for mat_name, (r, g, b) in materials.items():
        mtl_lines.append(f"newmtl {mat_name}")
        mtl_lines.append(f"Kd {r:.3f} {g:.3f} {b:.3f}")
        mtl_lines.append("Ks 0.35 0.35 0.35")
        mtl_lines.append("Ns 48.0")
    mtl_path.write_text("\n".join(mtl_lines) + "\n", encoding="utf-8")

    obj_lines = [
        "# ROVLab Sample OBJ",
        f"mtllib {mtl_path.name}",
    ]
    v_idx = 1
    by_mat = {}
    for tri in tris:
        by_mat.setdefault(tri[3], []).append(tri)

    for mat_name, group in by_mat.items():
        obj_lines.append(f"usemtl {mat_name}")
        for v0, v1, v2, _ in group:
            obj_lines.append(f"v {v0[0]:.5f} {v0[1]:.5f} {v0[2]:.5f}")
            obj_lines.append(f"v {v1[0]:.5f} {v1[1]:.5f} {v1[2]:.5f}")
            obj_lines.append(f"v {v2[0]:.5f} {v2[1]:.5f} {v2[2]:.5f}")
            obj_lines.append(f"f {v_idx} {v_idx + 1} {v_idx + 2}")
            v_idx += 3
    obj_path.write_text("\n".join(obj_lines) + "\n", encoding="utf-8")


def build_xrov_vectored_mm():
    """460x340x240 mm SolidWorks-style Z-Up ROV frame (X=width, Y=length, Z=height)."""
    tris = []
    # Side HDPE plates (left/right at +/-145 mm)
    for sx in (-145.0, 145.0):
        tris += make_box(sx, 0.0, 0.0, 16.0, 440.0, 210.0)
        # Bottom skid rails
        tris += make_box(sx, 0.0, -112.0, 28.0, 460.0, 16.0)
    # Cross structural beams
    for sy in (-165.0, 0.0, 165.0):
        tris += make_box(0.0, sy, -75.0, 290.0, 24.0, 24.0)
        tris += make_box(0.0, sy, 50.0, 290.0, 24.0, 20.0)
    # Top syntactic foam buoyancy block (Z = +82 mm)
    tris += make_box(0.0, 0.0, 86.0, 310.0, 420.0, 62.0)
    # Central electronics cylinder (along Y in Z-Up)
    tris += make_cylinder(0.0, 10.0, 8.0, 56.0, 310.0, axis="y", segments=24)
    # Lower battery enclosure cylinder
    tris += make_cylinder(0.0, 0.0, -68.0, 40.0, 260.0, axis="y", segments=20)
    # Front acrylic dome flange (Y = -155 mm front in SolidWorks or +Y)
    tris += make_cylinder(0.0, -155.0, 8.0, 58.0, 28.0, axis="y", segments=24)
    return tris


def build_mini_gozlem_m():
    """0.36 x 0.26 x 0.20 m Y-Up compact observation ROV."""
    tris = []
    # Main buoyant shell
    tris += make_box(0.0, 0.03, 0.0, 0.24, 0.12, 0.34)
    # Lower skids
    for sx in (-0.115, 0.115):
        tris += make_box(sx, -0.085, 0.0, 0.025, 0.02, 0.36)
        tris += make_box(sx, -0.035, -0.10, 0.02, 0.09, 0.025)
        tris += make_box(sx, -0.035, 0.10, 0.02, 0.09, 0.025)
    # Central pressure housing along Z
    tris += make_cylinder(0.0, -0.025, 0.0, 0.048, 0.28, axis="z", segments=20)
    return tris


def build_kesif_torpido_obj():
    """Streamlined hybrid torpedo/inspection ROV in meters (Y-Up) with MTL materials."""
    tris = []
    # Main fuselage nose & tail
    tris += make_frustum_z(0.0, 0.0, -0.18, 0.11, 0.05, 0.28, segments=24, mat="hull_yellow")
    tris += make_cylinder(0.0, 0.0, 0.04, 0.11, 0.18, axis="z", segments=24, mat="hull_yellow")
    tris += make_frustum_z(0.0, 0.0, 0.23, 0.045, 0.11, 0.20, segments=24, mat="hull_dark")
    # Top dorsal fin / buoyancy wing
    tris += make_box(0.0, 0.11, 0.02, 0.28, 0.045, 0.28, mat="hull_yellow")
    # Stabilizer fins
    tris += make_box(0.0, 0.0, 0.22, 0.36, 0.014, 0.11, mat="fin_orange")
    tris += make_box(0.0, 0.09, 0.22, 0.014, 0.14, 0.11, mat="fin_orange")
    # Front camera glass collar
    tris += make_cylinder(0.0, 0.0, -0.33, 0.048, 0.03, axis="z", segments=20, mat="glass_blue")
    return tris


def main():
    out_dir = Path(__file__).resolve().parents[2] / "sample_cad"
    out_dir.mkdir(parents=True, exist_ok=True)

    xrov_tris = build_xrov_vectored_mm()
    xrov_path = out_dir / "xrov_vectored_sasi_mm.stl"
    write_binary_stl(xrov_path, xrov_tris, "solid XROV_Vectored_Chassis_MM_ZUp")
    print(f"Wrote {xrov_path.name}: {len(xrov_tris)} tris, vol={(signed_volume(xrov_tris) * 1e-6):.2f} L")

    mini_tris = build_mini_gozlem_m()
    mini_path = out_dir / "mini_gozlem_rov.stl"
    write_ascii_stl(mini_path, mini_tris, "MiniGozlemROV")
    print(f"Wrote {mini_path.name}: {len(mini_tris)} tris, vol={(signed_volume(mini_tris) * 1000.0):.2f} L")

    torp_tris = build_kesif_torpido_obj()
    obj_path = out_dir / "kesif_torpido_rov.obj"
    mtl_path = out_dir / "kesif_torpido_rov.mtl"
    mats = {
        "hull_yellow": (0.95, 0.72, 0.08),
        "hull_dark": (0.16, 0.20, 0.25),
        "fin_orange": (0.94, 0.34, 0.12),
        "glass_blue": (0.18, 0.65, 0.90),
    }
    write_obj_mtl(obj_path, mtl_path, torp_tris, mats)
    print(f"Wrote {obj_path.name}: {len(torp_tris)} tris, vol={(signed_volume(torp_tris) * 1000.0):.2f} L")


if __name__ == "__main__":
    main()
