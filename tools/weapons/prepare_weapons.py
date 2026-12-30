"""Prepara as armas de Twisted Metal a partir dos dois ZIPs do projeto.

Na raiz do projeto, com Blender 5.3:
  blender -b --factory-startup --disable-autoexec -t 3 --python-exit-code 1 \
    --python tools/weapons/prepare_weapons.py -- . assets/weapons

Os eixos locais correspondem aos do carro (frente -Z e cima +Y em Godot).
A posição da esfera carregada é (0, 0, 0.0774), com escala uniforme 0.32275.
"""
import math
import sys
import tempfile
from pathlib import Path
from zipfile import ZipFile

import bpy
from mathutils import Matrix, Vector

BOMB_PARTS = {"Sphere", "Sphere.001", "Cylinder", "Cylinder.001", "Cylinder.002"}
LAUNCHER_PARTS = {"Cube", "Cube.001", "Cube.002", "Torus",
                  "Cylinder.003", "Cylinder.004", "Cylinder.005", "Cylinder.006"}


def extract(archive, member, temp):
    path = temp / Path(member).name
    path.write_bytes(archive.read(member))
    return str(path)


def material(name, roughness, metallic):
    mat = bpy.data.materials.new(name)
    if mat.node_tree is None:
        mat.use_nodes = True
    shader = mat.node_tree.nodes["Principled BSDF"]
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    mat.use_backface_culling = True
    return mat, shader


def export(parts, folder, name):
    bpy.ops.object.select_all(action="DESELECT")
    for part in parts:
        part.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    if len(parts) > 1:
        bpy.ops.object.join()
    obj = bpy.context.active_object
    obj.name = obj.data.name = name
    bpy.context.view_layer.update()
    print(name, "triangles", len(obj.data.loop_triangles), "size", tuple(obj.dimensions))
    bpy.ops.export_scene.gltf(
        filepath=str(folder / (name + ".glb")), export_format="GLB",
        use_selection=True, export_yup=True, export_animations=False,
        export_cameras=False, export_lights=False, export_vertex_color="ACTIVE",
        export_image_format="JPEG", export_image_quality=94,
    )


def machine_gun(src, folder, temp):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    with ZipFile(src / "car-combat-machine-gun.zip") as archive:
        bpy.ops.wm.fbx_import(filepath=extract(archive, "source/MachineGun.fbx", temp))
        mat, shader = material("Gunmetal", 0.47, 0.42)
        tree = mat.node_tree
        for texture in ["Base_Color", "Normal_OpenGL"]:
            tex = tree.nodes.new("ShaderNodeTexImage")
            filename = extract(archive, "textures/MachineGuns_" + texture + ".png", temp)
            tex.image = bpy.data.images.load(filename)
            if texture == "Normal_OpenGL":
                tex.image.colorspace_settings.name = "Non-Color"
                normal = tree.nodes.new("ShaderNodeNormalMap")
                tree.links.new(tex.outputs["Color"], normal.inputs["Color"])
                tree.links.new(normal.outputs["Normal"], shader.inputs["Normal"])
            else:
                tree.links.new(tex.outputs["Color"], shader.inputs["Base Color"])
    bpy.context.view_layer.update()
    gun = bpy.data.objects["DM_Machinegun"]
    mesh = gun.data
    mesh.materials.clear()
    mesh.materials.append(mat)
    # O ponto médio do cano fica em X=0. Os suportes se estendem para -X.
    pts = [gun.matrix_world @ v.co for v in mesh.vertices]
    start, end = min(p.x for p in pts), max(p.x for p in pts)
    rim = [p for p in pts if p.x > end - 0.0001]
    pivot = sum(rim, Vector()) / len(rim)
    pivot.x = (start + end) / 2
    transform = (Matrix.Scale(0.38 / (end - start), 4)
                 @ Matrix.Rotation(math.pi / 2, 4, "Z")
                 @ Matrix.Translation(-pivot))
    mesh.transform(transform @ gun.matrix_world)
    gun.parent = None
    gun.matrix_world = Matrix.Identity(4)
    export([gun], folder, "machine_gun")


def bake_part(obj, graph, mat, transform, ratio):
    # Aplica espelhos e outros modificadores antes de combinar as peças.
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph))
    mesh.transform(transform @ obj.matrix_world)
    part = bpy.data.objects.new(obj.name + "_baked", mesh)
    bpy.context.collection.objects.link(part)
    if ratio < 1:
        modifier = part.modifiers.new("Simplify", "DECIMATE")
        modifier.ratio = ratio
        bpy.context.view_layer.objects.active = part
        bpy.ops.object.modifier_apply(modifier=modifier.name)
    # O .blend antigo usa materiais difusos. Cores por vértice permitem
    # desenhar a arma inteira numa superfície sem texturas externas.
    colors = mesh.color_attributes.new(name="Color", type="BYTE_COLOR", domain="CORNER")
    for face in mesh.polygons:
        rgba = mesh.materials[face.material_index].diffuse_color if mesh.materials else (1, 1, 1, 1)
        for index in face.loop_indices:
            colors.data[index].color = rgba
        face.use_smooth = True
    mesh.set_sharp_from_angle(angle=math.radians(45))
    mesh.materials.clear()
    mesh.materials.append(mat)
    return part


def bazooka(src, folder, temp):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    with ZipFile(src / "super-mario-bazooka.zip") as archive:
        path = extract(archive, "source/e0e8bfcaa86e47ecba8d6bccf4efd219.blend", temp)
    with bpy.data.libraries.load(path, link=False) as (library, result):
        result.objects = [n for n in library.objects
                          if n in BOMB_PARTS | LAUNCHER_PARTS or n.startswith("Icosphere")]
    for obj in result.objects:
        obj.hide_viewport = False
        bpy.context.collection.objects.link(obj)
        obj.hide_set(False)
        for modifier in obj.modifiers:
            if modifier.type == "SUBSURF":
                modifier.levels = 1 if obj.name.startswith("Cube") else 0
    bpy.context.view_layer.update()
    graph = bpy.context.evaluated_depsgraph_get()
    center = bpy.data.objects["Sphere"].matrix_world.translation.copy()
    radius = bpy.data.objects["Sphere"].scale.x
    # Centraliza a arma entre o fim da mola e a boca da calha de madeira.
    ends = []
    for name in ("Cube", "Cylinder.003"):
        obj = bpy.data.objects[name].evaluated_get(graph)
        ends.extend((obj.matrix_world @ v.co).y for v in obj.data.vertices)
    back, front = min(ends), max(ends)
    launcher_scale = 0.44 / (front - back)
    launcher = (Matrix.Scale(launcher_scale, 4)
                @ Matrix.Translation((0, -(front + back) / 2, -center.z)))
    bomb = Matrix.Scale(0.10 / radius, 4) @ Matrix.Translation(-center)
    print("Loaded bomb Z, scale:", -(launcher @ center).y, radius * launcher_scale / 0.10)
    wood, _ = material("Launcher", 0.52, 0.08)
    shell, _ = material("Shell", 0.32, 0.2)
    ember, shader = material("Ember", 0.85, 0)
    shader.inputs["Emission Color"].default_value = (1, 0.15, 0.005, 1)
    shader.inputs["Emission Strength"].default_value = 1.8
    shots, gun = [], []
    ratios = {"Sphere.001": 0.29, "Cylinder.001": 0.50, "Cylinder.002": 0.4,
              "Torus": 0.20, "Cube": 0.45, "Cylinder.006": 0.35}
    for obj in result.objects:
        ratio = ratios.get(obj.name, 1)
        if obj.name in LAUNCHER_PARTS:
            gun.append(bake_part(obj, graph, wood, launcher, ratio))
        elif obj.name.startswith("Icosphere"):
            # Reforça a brasa do pavio para continuar legível em movimento.
            pivot = bpy.data.objects["Icosphere"].matrix_world.translation
            scale = Matrix.Translation(pivot) @ Matrix.Scale(3.2, 4) @ Matrix.Translation(-pivot)
            shots.append(bake_part(obj, graph, ember, bomb @ scale, 0.34))
        else:
            # No original os olhos olhavam para cima, em direção à câmera do autor.
            transform = bomb
            if obj.name == "Sphere.001":
                transform = (Matrix.Translation((0, 0.004, 0))
                             @ Matrix.Rotation(-1.11, 4, "X") @ bomb)
            shots.append(bake_part(obj, graph, shell, transform, ratio))
    export(gun, folder, "bazooka")
    export(shots, folder, "bomb")


if __name__ == "__main__":
    source, output = [Path(arg).resolve() for arg in sys.argv[sys.argv.index("--") + 1:]]
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as work:
        machine_gun(source, output, Path(work))
        bazooka(source, output, Path(work))
