import bpy
import os

HERE = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
OUT = os.path.join(HERE, "out")
DST = os.path.join(REPO_ROOT, "assets", "models", "rovs")
TARGETS = [
    ("kobra6_mitras_std", "KOBRA6_Root", 0.14),
    ("anakonda8_mitras",  "ANAKONDA8_Root", 0.14),
    ("golyat8_utras",     "GOLYAT8_Root", 0.15),
    ("enginx_mitras",     "ENGINX_Root", 0.14),
]
HEAVY_KEYS = ("on_burun", "arka_burun", "govde_05_05", "govde_04_03", "pervane", "Pervane")
os.makedirs(DST, exist_ok=True)

for stem, root_name, ratio in TARGETS:
    blend_path = os.path.join(OUT, f"{stem}.blend")
    print(f"[OPT] Opening {blend_path} ...")
    bpy.ops.wm.open_mainfile(filepath=blend_path)
    done_meshes = set()
    dec_count = 0
    for obj in list(bpy.data.objects):
        if obj.type != "MESH" or not obj.data or obj.data.name in done_meshes or obj.data.name.endswith("_LOD0"):
            continue
        if any(k in obj.data.name for k in HEAVY_KEYS):
            orig_name = obj.data.name
            orig_polys = len(obj.data.polygons)
            done_meshes.add(orig_name)
            users = [u for u in bpy.data.objects if u.data == obj.data]
            tmp = bpy.data.objects.new("_dec_tmp", obj.data.copy())
            bpy.context.collection.objects.link(tmp)
            mod = tmp.modifiers.new("Dec", "DECIMATE")
            mod.ratio = ratio
            mod.use_collapse_triangulate = True
            dg = bpy.context.evaluated_depsgraph_get()
            new_me = bpy.data.meshes.new_from_object(tmp.evaluated_get(dg))
            new_me.name = orig_name + "_LOD0"
            done_meshes.add(new_me.name)
            for u in users:
                u.data = new_me
            bpy.data.objects.remove(tmp, do_unlink=True)
            print(f"  - {orig_name}: {orig_polys} -> {len(new_me.polygons)} polys (x{len(users)} inst)")
            dec_count += 1
    bpy.ops.object.select_all(action="DESELECT")
    root = bpy.data.objects[root_name]
    stack = [root]
    while stack:
        o = stack.pop()
        o.select_set(True)
        stack.extend(o.children)
    out_glb = os.path.join(DST, f"{stem}.glb")
    bpy.ops.export_scene.gltf(
        filepath=out_glb,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=False,
        export_materials="EXPORT",
    )
    print(f"[OPT] Exported {out_glb} ({os.path.getsize(out_glb) / 1024.0:.1f} KB, {dec_count} meshes decimated)")

print("[OPT] ALL GAME-READY ROV EXPORTS COMPLETE")
