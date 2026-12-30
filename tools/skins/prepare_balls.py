"""Converte as bolas do jogador para GLB com texturas internas e raio de 1 m.

blender -b --factory-startup --disable-autoexec -t 3 -P tools/skins/prepare_balls.py -- pasta_dos_zips assets/models
"""
import sys
import tempfile
from pathlib import Path
from zipfile import ZipFile

import bpy
import numpy as np


def read_asset(folder, dest, name, path):
    out = dest / Path(path).name
    with ZipFile(folder / name) as archive:
        out.write_bytes(archive.read(path))
    return out


def material(robot, source, dest, archive):
    mat = bpy.data.materials.new("Robo" if robot else "Trionda")
    mat.use_backface_culling = True
    tree = mat.node_tree
    bsdf = tree.nodes.get("Principled BSDF")
    bsdf.inputs["Roughness"].default_value = .42 if robot else .54
    bsdf.inputs["Metallic"].default_value = .35 if robot else .055

    def texture(filename, size, normal=False):
        path = read_asset(source, dest, archive, "textures/" + filename + ".png")
        image = bpy.data.images.load(str(path))
        if normal:
            image.colorspace_settings.name = "Non-Color"
        image.scale(size, size)
        if normal and not robot:
            # A textura da Trionda fornece apenas os canais X e Y da normal.
            pixels = np.empty((size * size, 4), dtype=np.float32)
            image.pixels.foreach_get(pixels.ravel())
            unit = 2 * pixels[:, :2] - 1
            z = np.sqrt(np.maximum(0, 1 - np.sum(unit * unit, axis=1)))
            pixels[:, 2] = (z + 1) * .5
            image.pixels.foreach_set(pixels.ravel())
            image.update()
        node = tree.nodes.new("ShaderNodeTexImage")
        node.image = image
        return node.outputs["Color"]

    albedo = texture("robo_ball_difuse" if robot else "ball951_c_bsm_alp_1", 1024)
    tree.links.new(albedo, bsdf.inputs["Base Color"])
    normal = texture("robo_ball_normal" if robot else "ball951_n_nrm_0", 512, True)
    bump = tree.nodes.new("ShaderNodeNormalMap")
    bump.inputs["Strength"].default_value = .8
    tree.links.new(normal, bump.inputs["Color"])
    tree.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    if robot:
        tree.links.new(texture("robo_ball_emit", 512), bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = 1.45
    return mat


def make_ball(robot, source, dest, output):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if robot:
        name = "robot-ball.zip"
        path = read_asset(source, dest, name, "source/robot_ball.fbx")
        bpy.ops.wm.fbx_import(filepath=str(path))
    else:
        name = "fifa-trionda-ball-world-cup-2026.zip"
        path = read_asset(source, dest, name, "source/Trionda 2026.glb")
        bpy.ops.import_scene.gltf(filepath=str(path))
    bpy.context.view_layer.update()
    obj, = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    obj.name = obj.data.name = "BallRobot" if robot else "BallTrionda"
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if robot:
        mod = obj.modifiers.new("Reduzir", "DECIMATE")
        obj.data.calc_loop_triangles()
        mod.ratio = min(1., 13500 / len(obj.data.loop_triangles))
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)
    mesh = obj.data
    # A mesma esfera de colisão acomoda o couro e a blindagem em relevo.
    # Comprimir radialmente os ressaltos preserva os sulcos na bola mecânica.
    pos = np.empty((len(mesh.vertices), 3), dtype=np.float32)
    mesh.vertices.foreach_get("co", pos.ravel())
    pos -= (pos.max(axis=0) + pos.min(axis=0)) * .5
    radii = np.linalg.norm(pos, axis=1, keepdims=True)
    if robot:
        pos *= np.power(radii / radii.max(), -.55)
        pos -= (pos.max(axis=0) + pos.min(axis=0)) * .5
    pos /= np.linalg.norm(pos, axis=1).max()
    mesh.vertices.foreach_set("co", pos.ravel())
    mesh.update()
    for uv in list(mesh.uv_layers)[1:]:
        mesh.uv_layers.remove(uv)
    mesh.materials.clear()
    mesh.materials.append(material(robot, source, dest, name))
    target = output / ("ball_robot.glb" if robot else "ball_trionda.glb")
    bpy.ops.export_scene.gltf(filepath=str(target), export_format="GLB", export_yup=True,
                              use_selection=True, export_animations=False, export_tangents=True,
                              export_image_format="JPEG", export_image_quality=94)
    print(target, len(mesh.loop_triangles), target.stat().st_size)


def main():
    source, output = (Path(s).resolve() for s in sys.argv[sys.argv.index("--") + 1:])
    with tempfile.TemporaryDirectory(prefix="Bolas-") as tmp:
        for robot in [True, False]:
            make_ball(robot, source, Path(tmp), output)


if __name__ == "__main__":
    main()
