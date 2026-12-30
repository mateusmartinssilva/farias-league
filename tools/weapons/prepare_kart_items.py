"""Converte os três ZIPs dos itens da corrida em malhas de uma única superfície.

blender -b --factory-startup --disable-autoexec -t 3 --python-exit-code 1 \
    -P tools/weapons/prepare_kart_items.py -- . assets/kart/items
"""
from io import BytesIO
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from xml.etree import ElementTree
from zipfile import ZipFile

import bpy
from mathutils import Matrix, Vector
import numpy as np


def export(obj, name, output):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    obj.name = obj.data.name = name
    bpy.context.view_layer.update()
    print(name, len(obj.data.loop_triangles), "triangles", tuple(obj.dimensions))
    bpy.ops.export_scene.gltf(filepath=str(output / (name + ".glb")), export_format="GLB",
                              use_selection=True, export_yup=True, export_animations=False,
                              export_cameras=False, export_lights=False, export_vertex_color="ACTIVE",
                              export_image_format="JPEG", export_image_quality=92)


def simplify(obj, triangles):
    bpy.context.view_layer.objects.active = obj
    mod = obj.modifiers.new("Simplify", "DECIMATE")
    mod.ratio = min(triangles / len(obj.data.loop_triangles), 1.0)
    bpy.ops.object.modifier_apply(modifier=mod.name)


def material(obj, name, roughness):
    mat = bpy.data.materials.new(name)
    if mat.node_tree is None:
        mat.use_nodes = True
    mat.use_backface_culling = True
    shader = mat.node_tree.nodes["Principled BSDF"]
    shader.inputs["Roughness"].default_value = roughness
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    return mat.node_tree, shader


def toy(src, temp, output, name, archive, file, width, triangles, palette):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    with ZipFile(src / archive) as data:
        path = temp / file
        path.write_bytes(data.read("source/" + file))
    bpy.ops.wm.fbx_import(filepath=str(path))
    bpy.context.view_layer.update()
    obj = next(o for o in bpy.context.scene.objects if o.type == 'MESH')
    mesh = obj.data
    mesh.transform(obj.matrix_world)
    obj.parent = None
    obj.matrix_world = Matrix.Identity(4)
    pts = np.array([v.co[:] for v in mesh.vertices])
    low, high = pts.min(0), pts.max(0)
    center = Vector((low + high) / 2)
    center.z = low[2]
    mesh.transform(Matrix.Scale(width / max((high-low)[:2]), 4) @ Matrix.Translation(-center))
    while mesh.uv_layers:
        mesh.uv_layers.remove(mesh.uv_layers[0])
    simplify(obj, triangles)
    mesh = obj.data
    colors = mesh.color_attributes.new(name="Color", type="BYTE_COLOR", domain="CORNER")
    for poly in mesh.polygons:
        rgba = palette[mesh.materials[poly.material_index].name]
        for index in poly.loop_indices:
            colors.data[index].color_srgb = (*rgba, 1)
        poly.use_smooth = True
    mesh.set_sharp_from_angle(angle=.93)
    material(obj, name, .36)
    export(obj, name, output)


def box(src, temp, output):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    # O Blender 5 não lê Collada. Os índices da caixa são compartilhados pelas
    # coordenadas, normais e UV e a matriz da cena original é a identidade.
    with ZipFile(src / "super-mario-box.zip") as archive:
        with ZipFile(BytesIO(archive.read("source/model.zip"))) as nested:
            dae = ElementTree.fromstring(nested.read("model/model.dae"))
        path = temp / "BoxColor.jpeg"
        path.write_bytes(archive.read("textures/lambert1_albedo.jpeg"))
    mesh = bpy.data.meshes.new("Box")
    obj = bpy.data.objects.new("Box", mesh)
    bpy.context.collection.objects.link(obj)

    def data(name, columns):
        array = dae.find(".//{*}float_array[@id='meshId0-" + name + "-array']")
        return np.fromstring(array.text, sep=" ", dtype=np.float32).reshape(-1, columns)

    pos, uv = data("positions", 3), data("tex0", 2)
    faces = np.fromstring(dae.find(".//{*}polylist/{*}p").text, sep=" ", dtype=int).reshape(-1, 3)
    pos = pos[:, [0, 2, 1]] * np.array([.425, -.425, .425])
    mesh.from_pydata(pos.tolist(), [], faces.tolist())
    mesh.update()
    layer = mesh.uv_layers.new(name="UVMap")
    layer.data.foreach_set("uv", uv[faces.ravel()].ravel())
    tree, shader = material(obj, "Box", .43)
    tex = tree.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(str(path))
    tex.image.scale(512, 512)
    tree.links.new(tex.outputs["Color"], shader.inputs["Base Color"])
    simplify(obj, 1850)
    export(obj, "box", output)


if __name__ == "__main__":
    src, output = (Path(p).resolve() for p in sys.argv[sys.argv.index("--")+1:])
    output.mkdir(exist_ok=True, parents=True)
    with TemporaryDirectory() as folder:
        temp = Path(folder)
        toy(src, temp, output, "banana", "banana-peel-mario-kart.zip", "Banana Peel.fbx",
            .76, 1250, {"02 - Default": (1, .864, .034), "03 - Default": (.38, .18, .057),
                         "07 - Default": (.092, .044, .021)})
        toy(src, temp, output, "mushroom", "mario-mushroom.zip", "mushroom.fbx",
            .6, 3240, {"cap": (.99, .05, .11), "face": (1, .842, .664), "eyes": (.045,.028,.083),
                       "spots": (1, .995, .96), "lambert1": (1, 1, 1), "pupil": (1, 1, 1)})
        box(src, temp, output)
