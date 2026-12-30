"""Gera o kart com peças móveis a partir do OBJ do jogador.

blender -b --factory-startup --disable-autoexec -t 3 -P tools/skins/prepare_crash_kart.py -- crash-team-racing-nitro-fueled-kart.zip kart.blend
"""

from collections import defaultdict
from io import BytesIO
from pathlib import Path
import sys
from zipfile import ZipFile

import bpy
import numpy as np

HUB = (-0.00219, 0.44924, 0.75413)
SCALE = 2 / 86.59

# As cores originais do MTL representam materiais inteiros. No jogo o Paint
# segue a equipe do piloto. Os demais detalhes permanecem fixos.
SURFACES = {
    "CrashPaint": ((0.024, 0.20, 0.95), 0.36, 0.38),
    "KartGold": ((1.0, 0.53, 0.018), 0.31, 0.54),
    "Chrome": ((0.71, 0.77, 0.84), 0.24, 0.63),
    "Steel": ((0.138, 0.172, 0.218), 0.34, 0.58),
    "Rubber": ((0.016, 0.020, 0.028), 0.68, 0.02),
    "Black": ((0.003, 0.004, 0.007), 0.97, 0.00),
    "Leather": ((0.31, 0.072, 0.016), 0.58, 0.03),
}
ASSIGN = {
    "body":"CrashPaint", "body_yellow":"KartGold", "logo":"Chrome",
    "seat":"Leather", "metal":"Chrome", "helm":"Rubber", "opassity":"Chrome",
    "carcase":"KartGold", "baracking":"Leather", "denim_metal":"CrashPaint",
    "wire_217217217":"Steel", "brake":"KartGold", "deep":"Black",
    "tire":"Rubber", "rim":"Chrome",
}
WHEELS = {
    "WheelFL": ("lf_Tire", "lf_rim", "lf_rim_cap", "wheel_deep_1"),
    "WheelFR": ("rf_tire", "rf_rim", "rf_rim_cap", "wheel_deep_2"),
    "WheelBL": ("lb_tire", "lb_rim", "lb_rim_cap", "wheel_deep_3"),
    "WheelBR": ("rb_tire", "rb_rim", "rb_rim_cap", "wheel_deep_4"),
}


def read_mesh(source):
    with ZipFile(source) as archive:
        with ZipFile(BytesIO(archive.read("source/kart.zip"))) as model:
            lines = model.read("kart.obj").decode("utf-8").splitlines()
    vertices, normals, groups = [], [], defaultdict(list)
    for line in lines:
        if line.startswith("v "):
            vertices.append(tuple(map(float, line.split()[1:4])))
        elif line.startswith("vn "):
            normals.append(tuple(map(float, line.split()[1:4])))
        elif line.startswith("g "):
            name = line.split()[1]
        elif line.startswith("usemtl "):
            mat = ASSIGN[line.split()[1]]
        elif line.startswith("f "):
            corners = [v.split("/") for v in line.split()[1:]]
            vs = tuple(int(v[0])-1 for v in corners)
            ns = tuple(int(v[2])-1 for v in corners)
            groups[name].append((vs, ns, mat))
    # Os dois aros traseiros têm o mesmo nome no OBJ. Separar pelo lado do
    # eixo, para que cada roda mantenha o seu próprio conjunto ao esterçar.
    shared = groups.pop("lb_rim")
    for face in shared:
        side = "lb_rim" if vertices[face[0][0]][0] < 0 else "rb_rim"
        groups[side].append(face)
    # Frente do OBJ para -Z, altura Y. O Blender trabalha com frente +Y e altura Z.
    points = (np.asarray(vertices)[:, [0, 2, 1]] - [0, 202.375, -19.66]) * [1, -1, 1] * SCALE
    shading = np.asarray(normals)[:, [0, 2, 1]] * [1, -1, 1]
    return points, shading, groups


def material(name):
    color, roughness, metallic = SURFACES[name]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = mat.node_tree.nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = roughness
    mat.diffuse_color = (*color, 1)
    return mat


def part_color(g, mat, center, normal):
    if g in ("lbigmaffer", "rbigmaffer"):
        left = g == "lbigmaffer"
        p = [-.37263 if left else .37864, -.91474, .82434]
        n = np.array([-.24569 if left else .24569, -.64991, .71920])
        delta = center - p
        depth = -delta @ n
        radial = delta + depth*n
        radius = np.linalg.norm(radial)
        # A parede interna do escapamento deve ficar escura, mesmo sob luz frontal.
        if .002 < depth and radius < .103 and radial @ normal < 0:
            return "Black"
        if .020 < depth < .04:
            return "KartGold"
        if depth > .325:
            return "Steel"
    elif g in ("lmuffer", "rmaffer"):
        if center[1] > -.949:
            return "Steel"
    elif g in ("bottom", "engine", "front_axis", "back_axis") and mat == "Chrome":
        return "Steel"
    return mat


def build(source, target):
    points, shading, groups = read_mesh(source)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    materials = {name:material(name) for name in SURFACES}

    def assemble(name, components, origin, ratio):
        vertices, polygons, normals, ids = [], [], [], []
        local, used = {}, []
        for g in components:
            for vs, ns, mat in groups[g]:
                indices = []
                for vi in vs:
                    if vi not in local:
                        local[vi] = len(vertices)
                        vertices.append(points[vi] - origin)
                    indices.append(local[vi])
                center = points[list(vs)].mean(0)
                normal = shading[list(ns)].mean(0)
                color = part_color(g, mat, center, normal)
                if color not in used:
                    used.append(color)
                ids.append(used.index(color))
                polygons.append(indices)
                normals.extend(shading[list(ns)].tolist())
        data = bpy.data.meshes.new(name)
        data.from_pydata(vertices, [], polygons)
        for color in used:
            data.materials.append(materials[color])
        data.polygons.foreach_set("material_index", np.asarray(ids, dtype=np.int32))
        data.polygons.foreach_set("use_smooth", np.ones(len(ids), dtype=bool))
        data.normals_split_custom_set(normals)
        data.update()
        part = bpy.data.objects.new(name, data)
        part.location = origin
        bpy.context.scene.collection.objects.link(part)
        # Reduz as subdivisões invisíveis, preservando ranhuras e silhueta.
        bpy.context.view_layer.objects.active = part
        mod = part.modifiers.new(name="Simplify", type="DECIMATE")
        mod.ratio = ratio
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)
        data.update()
        print(name, tuple(part.location), tuple(part.dimensions), len(data.loop_triangles), used)

    free = {piece for pieces in WHEELS.values() for piece in pieces} | {"Helm"}
    assemble("Kart", [g for g in groups if g not in free], (0, 0, 0), .34)
    assemble("SteeringWheel", ["Helm"], HUB, .28)
    for name, pieces in WHEELS.items():
        tire = points[[v for vs, _, _ in groups[pieces[0]] for v in vs]]
        origin = (tire.max(0) + tire.min(0)) * .5
        assemble(name, pieces, origin, .28)
    bpy.ops.wm.save_as_mainfile(filepath=str(target), compress=True)


if __name__ == "__main__":
    source, target = sys.argv[sys.argv.index("--")+1:]
    destination = Path(target).resolve()
    if destination.suffix.lower() != ".blend":
        raise ValueError("Saída deve terminar em .blend")
    build(source, destination)
