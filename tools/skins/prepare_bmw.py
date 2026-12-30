"""Skin do BMW com a pintura fornecida, quatro rodas independentes e fundo fechado.

blender -b --factory-startup --disable-autoexec -t 2 -P tools/skins/prepare_bmw.py -- 2005-bmw-m3-e46-gtr-nfs-most-wanted.zip skins/bmw_m3_gtr.glb [ffmpeg]
"""
import io
import sys
import tempfile
import zipfile
from pathlib import Path
import subprocess

import bpy
from mathutils import Matrix, Vector


# A frente no FBX é -Y. Invertemos X e Y juntos para alinhar sem espelhar a pintura.
WORLD = Matrix.Diagonal((-100, -100, 100, 1))
GROUND = Vector((0, 0, .1173904))


def prepare_materials(work):
    def material(name, tex=None, rough=.45, metal=.0, color=(1, 1, 1, 1), normal=None, light=0):
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        tree = m.node_tree
        shader = tree.nodes.get("Principled BSDF")
        shader.inputs["Roughness"].default_value = rough
        shader.inputs["Metallic"].default_value = metal
        shader.inputs["Base Color"].default_value = color
        if color[3] < 1:
            shader.inputs["Alpha"].default_value = color[3]
            m.surface_render_method = "BLENDED"

        def image(file):
            node = tree.nodes.new("ShaderNodeTexImage")
            node.image = bpy.data.images.load(str(work / (file + ".png")), check_existing=True)
            return node

        if tex:
            albedo = image(tex)
            tree.links.new(albedo.outputs["Color"], shader.inputs["Base Color"])
            if light:
                tree.links.new(albedo.outputs["Color"], shader.inputs["Emission Color"])
                shader.inputs["Emission Strength"].default_value = light
        if normal:
            detail = image(normal)
            detail.image.colorspace_settings.name = "Non-Color"
            bump = tree.nodes.new("ShaderNodeNormalMap")
            tree.links.new(detail.outputs["Color"], bump.inputs["Color"])
            tree.links.new(bump.outputs["Normal"], shader.inputs["Normal"])
        return m

    # SkinLoader usa materiais com 'paint' para a cor do time. Preservamos o vinil.
    return {
        "m:MAT_Carpaint_Blue1": material("PrataAzul", "Car_Paint_00_D", .29, .30),
        "m:MAT_Details_MAT_025": material("Acabamento", "TEX_Details_MAT_D", .48, .25),
        "m:MAT_Lights_014": material("Farol", "TEX_Light_D", .28, .07, light=.17),
        "m:MAT_Carbon1": material("Carbono", "common_carbon05_black_diff", .42, .23),
        "m:MAT_Glass_013": material("Vidro", rough=.26, metal=.29, color=(.025, .054, .09, .73)),
        "red_glass": material("Lanterna", rough=.19, color=(.7, .005, .004, .66)),
        "m:MAT_Details_Chassis1": material("Assoalho", "TEX_Details_Chassis_0001_D"),
        "m:MAT_Details_Disk1": material("Freio", "TEX_Tire_Disk_D"),
        "m:MAT_Details_EXT_010": material("Emblemas", "TEX_Details_EXT_D", .29, .15),
        "m:MAT_Details_Grid_02_006": material("Grade1", "TEX_Details_Grid_01_D"),
        "m:MAT_Details_Grid_03": material("Grade2", "TEX_Details_Grid_02_D"),
        "m:MAT_Details_INT_004": material("Painel", "TEX_Details_INT_D"),
        "m:MAT_Tire_Brake_048": material("Roda", "TEX_Tire_Brake_D", .32, .35, normal="TEX_Tire_Brake_N"),
        "tire": material("Pneus", rough=.73, color=(.022, .022, .022, 1), normal="Shared_Car_Tire_Sport_N"),
    }


def build(work, output):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.fbx_import(filepath=str(work / "FINAL_MODEL_MW.fbx"))
    bpy.context.view_layer.update()
    source = list(bpy.context.scene.objects)
    mats = prepare_materials(work)
    bpy.ops.object.select_all(action="DESELECT")
    centers = {"BMW": Vector((0, 0, 0))}
    for tag, y in [("F", 1.579708), ("B", -1.181010)]:
        for side, x in [("L", -.797488), ("R", .797488)]:
            centers["Wheel" + tag + side] = Vector((x, y, .3307514))
    groups = {name: ([], [], [], [], []) for name in centers}

    for ob in source:
        if ob.type != 'MESH' or "SM_Root_" in ob.name:
            continue
        # Conservar os pneus, as bordas da carroceria e as ponteiras de escape.
        ratio = 1.
        if "Interior" in ob.name:
            ratio = .15 if len(ob.data.polygons) > 5000 else .55
        elif "SM_Brake_" in ob.name or "SM_Hub_" in ob.name:
            ratio = .68
        elif "SM_Hood" in ob.name or "MAT_Lights" in ob.material_slots[0].name:
            ratio = .56
        if ratio < 1. and len(ob.data.polygons) > 500:
            bpy.context.view_layer.objects.active = ob
            mod = ob.modifiers.new("Interior", "DECIMATE")
            mod.ratio = ratio
            bpy.ops.object.modifier_apply(modifier=mod.name)
        mesh = ob.data
        xf = WORLD @ ob.matrix_world
        nf = xf.to_3x3().inverted().transposed()
        points = [xf @ v.co + GROUND for v in mesh.vertices]
        normals = [nf @ n.vector for n in mesh.corner_normals]
        uv = mesh.uv_layers.active.data
        # A pinça fica presa à carroceria. As quatro borrachas vêm juntas no FBX.
        wheel = any(key in ob.name for key in ("Tire_High", "SM_Hub_", "SM_Disk_"))
        lookup = {}
        for face in mesh.polygons:
            name = "BMW"
            if wheel:
                point = points[face.vertices[0]]
                name = "Wheel" + ("F" if point.y > 0 else "B") + ("L" if point.x < 0 else "R")
            verts, polys, ids, coords, ns = groups[name]
            part_indices = lookup.setdefault(name, {})
            poly = []
            for j in face.loop_indices:
                i = mesh.loops[j].vertex_index
                if i not in part_indices:
                    part_indices[i] = len(verts)
                    verts.append(points[i] - centers[name])
                poly.append(part_indices[i])
                coords.append(uv[j].uv[:])
                ns.append(normals[j].normalized())
            polys.append(poly)
            ids.append(mats[ob.material_slots[face.material_index].name])

    for ob in source:
        bpy.data.objects.remove(ob, do_unlink=True)

    for name, (verts, polys, ids, coords, ns) in groups.items():
        data = bpy.data.meshes.new(name)
        data.from_pydata(verts, [], polys)
        data.update()
        tex = data.uv_layers.new(name="UVMap")
        tex.data.foreach_set("uv", [c for pt in coords for c in pt])
        slots = list(dict.fromkeys(ids))
        for m in slots:
            data.materials.append(m)
        for polygon, mat in zip(data.polygons, ids):
            polygon.use_smooth = True
            polygon.material_index = slots.index(mat)
        data.normals_split_custom_set(ns)
        part = bpy.data.objects.new(name, data)
        bpy.context.scene.collection.objects.link(part)
        part.location = centers[name]
        part.select_set(True)
        print(name, len(data.loop_triangles), tuple(x for x in part.location))

    bpy.ops.export_scene.gltf(filepath=str(output), export_format="GLB", use_selection=True,
                              export_animations=False, export_yup=True, export_cameras=False,
                              export_lights=False, export_image_format="AUTO")


def main():
    origin, target, *tools = sys.argv[sys.argv.index("--")+1:]
    source, output = Path(origin).resolve(), Path(target).resolve()
    if output.suffix.lower() != ".glb":
        raise ValueError("A saída deve ser um arquivo .glb")
    with tempfile.TemporaryDirectory(prefix="FariasBMW-") as tmp, zipfile.ZipFile(source) as outer:
        work = Path(tmp)
        with zipfile.ZipFile(io.BytesIO(outer.read("source/FINAL_MODEL_MW.zip"))) as pack:
            for name in pack.namelist():
                if name.endswith(".png") or name == "FINAL_MODEL_MW.fbx":
                    (work/Path(name).name).write_bytes(pack.read(name))
        # O vinil original tem 2048 px. A textura reduzida conserva as linhas claras
        # das faixas em azul e economiza memória gráfica nas máquinas integradas.
        for key, size in [("Car_Paint_00_D", 1024), ("Shared_Car_Tire_Sport_N", 512)]:
            path = work / (key + ".png")
            reduced = work / "reduced.png"
            subprocess.run([tools[0] if tools else "ffmpeg", "-hide_banner", "-loglevel", "error",
                            "-threads", "2", "-i", str(path), "-filter_threads", "2",
                            "-vf", f"scale={size}:{size}:flags=lanczos", "-frames:v", "1",
                            "-pix_fmt", "rgb24", "-threads", "2", str(reduced)], check=True)
            reduced.replace(path)
        build(work, output)


if __name__ == "__main__":
    main()
