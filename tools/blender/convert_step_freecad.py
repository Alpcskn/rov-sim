#!/usr/bin/env python3
"""
Convert a .STEP assembly into per-part high-precision STL meshes (in meters)
plus a manifest.json using FreeCAD 1.1's native OpenCASCADE kernel.

Run:
  freecadcmd.exe convert_step_freecad.py <input.step> <out_dir>
"""
import json
import os
import sys
import FreeCAD
import Import
import Mesh
import MeshPart


def sanitize(name):
    out = "".join(ch if ch.isalnum() or ch in "_-" else "_" for ch in name)
    return out.strip("_") or "Part"


def main():
    # FreeCADCmd passes script path then extra args in sys.argv; env vars take priority
    step_path = os.environ.get("STEP_IN", "").strip()
    out_dir = os.environ.get("STEP_OUT", "").strip()
    if not step_path or not out_dir:
        args = [a for a in sys.argv[1:] if not a.endswith(".py") and not a.startswith("-")]
        if len(args) >= 2:
            step_path, out_dir = args[0], args[1]
        else:
            here = os.path.dirname(os.path.abspath(__file__))
            step_path = os.path.join(here, "Mitras.step")
            out_dir = os.path.join(here, "out", "mitras_parts")

    os.makedirs(out_dir, exist_ok=True)
    doc = FreeCAD.newDocument("StepConv")
    Import.insert(step_path, doc.Name)
    doc.recompute()

    parts = []
    seen = {}
    all_min = [1e18, 1e18, 1e18]
    all_max = [-1e18, -1e18, -1e18]

    for obj in doc.Objects:
        if not hasattr(obj, "Shape") or obj.Shape is None or obj.Shape.isNull():
            continue
        if obj.TypeId in ("App::Part", "App::Origin", "App::Line", "App::Plane"):
            continue
        # Only export leaf Part::Feature solids/shells (skip container compounds duplicating children)
        if obj.TypeId not in ("Part::Feature", "Part::FeaturePython"):
            continue
        shape = obj.Shape
        if not shape.Faces:
            continue
        # Compute world placement through any parent App::Part containers
        gp = obj.getGlobalPlacement()
        sh_world = shape.copy()
        sh_world.Placement = gp

        bb = sh_world.BoundBox
        bmin = [bb.XMin, bb.YMin, bb.ZMin]
        bmax = [bb.XMax, bb.YMax, bb.ZMax]
        for k in range(3):
            all_min[k] = min(all_min[k], bmin[k])
            all_max[k] = max(all_max[k], bmax[k])

        base = sanitize(obj.Label or obj.Name)
        cnt = seen.get(base, 0)
        seen[base] = cnt + 1
        fname = f"{base}.stl" if cnt == 0 else f"{base}_{cnt}.stl"
        stl_path = os.path.join(out_dir, fname)

        # Fine adaptive NURBS tessellation (mm units inside FreeCAD)
        m = MeshPart.meshFromShape(
            Shape=sh_world,
            LinearDeflection=0.14,
            AngularDeflection=0.14,
            Relative=False,
        )
        m.write(stl_path)

        # Try reading diffuse color if stored
        color = None
        for attr in ("Color", "ShapeColor"):
            if hasattr(obj, attr):
                try:
                    c = getattr(obj, attr)
                    color = [round(float(c[0]), 4), round(float(c[1]), 4), round(float(c[2]), 4)]
                except Exception:
                    pass

        info = {
            "name": obj.Label,
            "file": fname,
            "tris": int(m.CountFacets),
            "bbox_min_mm": [round(x, 3) for x in bmin],
            "bbox_max_mm": [round(x, 3) for x in bmax],
            "size_mm": [round(bmax[k] - bmin[k], 3) for k in range(3)],
            "center_mm": [round(0.5 * (bmin[k] + bmax[k]), 3) for k in range(3)],
            "volume_mm3": round(float(sh_world.Volume), 2) if sh_world.Solids else 0.0,
            "color": color,
        }
        parts.append(info)
        print(f"[PART] {obj.Label:32s} tris={info['tris']:6d} size_mm={info['size_mm']} center_mm={info['center_mm']}")

    total_size = [round(all_max[k] - all_min[k], 3) for k in range(3)] if parts else [0, 0, 0]
    total_center = [round(0.5 * (all_min[k] + all_max[k]), 3) for k in range(3)] if parts else [0, 0, 0]
    manifest = {
        "source": step_path,
        "units": "mm",
        "part_count": len(parts),
        "total_tris": sum(p["tris"] for p in parts),
        "bbox_min_mm": [round(x, 3) for x in all_min],
        "bbox_max_mm": [round(x, 3) for x in all_max],
        "size_mm": total_size,
        "center_mm": total_center,
        "parts": parts,
    }
    man_path = os.path.join(out_dir, "manifest.json")
    with open(man_path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2, ensure_ascii=False)
    print(f"[DONE] {len(parts)} parts, {manifest['total_tris']} tris, total size_mm={total_size}, bbox_min={manifest['bbox_min_mm']}, bbox_max={manifest['bbox_max_mm']}")


# FreeCADCmd loads scripts with __name__ != "__main__"
main()
