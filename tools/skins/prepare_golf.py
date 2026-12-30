"""Prepara o Golf com rodas independentes e assoalho fechado para o Farias League.

blender -b --factory-startup --disable-autoexec -t 2 -P tools/skins/prepare_golf.py -- nfs-mw-sonny-golf-gti.zip skins/golf_gti.glb
"""
from math import cos, pi, sin
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

# A frente do FBX aponta para -Y. Trabalhar nas coordenadas da fonte até o
# fim preserva a posição das caixas de roda, saias e dos quatro escapamentos.
TO_GAME = Matrix.Rotation(pi, 4, "Z") @ Matrix.Scale(.18, 4) @ Matrix.Translation((0, .20545, .937))
RIMS = ("Object_13.001", "Object_14", "Object_11.001", "Object_11.002")
TIRES = ("golf.001", "golf.003")


def material(name, rgb, rough=.44, metal=.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*rgb, 1)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return mat


def palette():
    # Apenas a pintura do carro usa mapas no FBX. Os vidros e detalhes PBR
    # que faltam na conversão recebem acabamentos simples compartilhados.
    livery = bpy.data.materials["Material"]
    base = livery.node_tree.nodes["Principled BSDF"]
    # A textura metálica original é mantida. Suavizar o verniz espelhado.
    for link in list(base.inputs["Roughness"].links):
        livery.node_tree.links.remove(link)
    base.inputs["Roughness"].default_value = .36
    livery.name = "Sonny"

    def lens(name, color, alpha):
        mat = material(name, color, .17, .21)
        mat.node_tree.nodes["Principled BSDF"].inputs["Alpha"].default_value = alpha
        mat.surface_render_method = "BLENDED"
        mat.use_backface_culling = True
        return mat

    return {
        "front_lens": lens("Lente dianteira", (.51, .63, .81), .31),
        "rear_lens": lens("Lente traseira", (.73, .006, .014), .52),
        "body": livery,
        "glass": material("Vidro", (.018, .042, .081), .17, .27),
        "rubber": material("Pneus", (.014, .016, .021), .83),
        "wheel": material("Aro", (.41, .45, .51), .27, .72),
        "rim": material("Grafite", (.071, .085, .107), .37, .58),
        "steel": material("Inox", (.42, .46, .53), .29, .70),
        "black": material("Carbono", (.013, .016, .024), .54, .13),
        "under": material("Chassi", (.043, .055, .073), .64, .27),
        "red": material("Lanternas", (.61, .012, .012), .22, .33),
        "lamp": material("Farois", (.54, .68, .84), .19, .31),
        "team": material("TeamPaint", (.06, .21, .88), .32, .28),
    }


def finish(name):
    if name.startswith("Object_8"):
        return "red"
    if name == "Mesh_39":
        return "steel"
    if name.startswith("Cube"):
        return "body" if name == "Cube" else "black"
    i = int(name.split(".")[-1])
    if i in (10, 17, 41, 67):
        return "body"
    if i in (8, 12, 16, 42):
        return "glass"
    if i == 14:
        return "rear_lens"
    if i == 35:
        return "front_lens"
    if i in (15, 38, 53, 50, 59):
        return "red"
    if i in (20, 28, 30, 31, 33, 48, 51):
        return "lamp"
    if i in (19, 29, 37, 45, 47, 52, 54, 56):
        return "steel"
    if i in (2, 34, 46):
        return "team"
    return "black"


def create(name, mesh, mat):
    mesh.materials.clear()
    mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def simplify(obj, ratio):
    bpy.context.view_layer.objects.active = obj
    mod = obj.modifiers.new("Controle de malha", "DECIMATE")
    mod.ratio = ratio
    mod.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=mod.name)


def split_axles(src, wheels, mats):
    # Os dois eixos e as metades dos aros vêm unidos no FBX.
    name = src.name
    key = "rubber" if name in TIRES else "wheel" if name == "Object_13.001" else "rim"
    for target in wheels:
        front = target[5] == "F"
        left = target[6] == "L"
        part = bmesh.new()
        part.from_mesh(src.data)
        remove = [v for v in part.verts if (v.co.y < 0) != front or (v.co.x > 0) != left]
        bmesh.ops.delete(part, geom=remove, context="VERTS")
        if len(part.faces):
            mesh = bpy.data.meshes.new("Eixo")
            part.to_mesh(mesh)
            obj = create("Aro", mesh, mats[key])
            simplify(obj, {"rubber": .58, "wheel": .44, "rim": .24}[key])
            wheels[target].append(obj)
        part.free()


def underbody(body, mats):
    # Travessas contínuas: a largura diminui na altura dos pneus e aumenta
    # junto às saias, seguindo a silhueta das duas extremidades do para-choque.
    def shell(name, rings, key):
        n = len(rings[0])
        verts = [co for ring in rings for co in ring]
        last = len(verts)-n
        faces = [tuple(reversed(range(n))), tuple(range(last, last+n))]
        for r in range(0, last, n):
            for i in range(n):
                a, b = r+i, r+(i+1)%n
                faces.append((a, b, b+n, a+n))
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(verts, [], faces)
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.to_mesh(mesh)
        bm.free()
        body.append(create(name, mesh, mats[key]))

    def panel(stations, key="under", height=.19, center=0):
        rings = []
        for y, w, z in stations:
            b = min(.055, w*.32, height*.50)
            rings.append([(center+x, y, h) for x, h in
                          ((-w+b, z), (w-b, z), (w, z+b), (w, z+height),
                           (-w, z+height), (-w, z+b))])
        shell("Painel", rings, key)

    def tube(coords, radius, key="steel"):
        rings = []
        for x, y, z in coords:
            rings.append([(x+radius*cos(t*pi/5), y, z+radius*sin(t*pi/5)) for t in range(10)])
        shell("Tubo", rings, key)

    panel([(-5.485, .42, -.676), (-5.28, 1.28, -.687), (-4.77, 1.875, -.701),
           (-4.30, 2.13, -.708), (-4.225, 2.195, -.706), (-4.221, 1.44, -.675),
           (-2.398, 1.44, -.677), (-2.394, 2.24, -.706), (-2.30, 2.27, -.706),
           (-1.83, 2.19, -.709), (1.90, 2.16, -.706), (2.26, 2.24, -.703),
           (2.306, 2.26, -.704), (2.312, 1.44, -.666), (4.151, 1.44, -.596),
           (4.157, 2.07, -.607), (4.55, 1.789, -.580), (4.78, 1.507, -.536)], height=.134)
    panel([(4.72, .766, -.531), (4.824, .749, -.553), (4.934, .72, -.424),
           (4.970, .52, -.397)], "black", .042)
    # Protetor frontal frisado, longarinas, túnel e pequenas aletas traseiras.
    panel([(-5.08, 1.17, -.733), (-4.08, 1.284, -.752), (-2.67, 1.20, -.749),
           (-2.01, .84, -.749)], "black", .106)
    panel([(-2.1, .52, -.736), (1.88, .4, -.739), (3.5, .63, -.693)], "black", .12)
    panel([(2.15, 1.09, -.731), (3.72, 1.28, -.706), (4.45, 1.51, -.656),
           (4.77, 1.44, -.624)], "black", .15)
    for side in (-1, 1):
        for x in (.46, .76, 1.06):
            panel([(-4.58, .039, -.774), (-3.77, .044, -.794),
                   (-2.65, .03, -.787)], "under", .058, x*side)
        for x in (.48, 1.24, 1.934):
            panel([(-2.27, .058, -.739), (-1.54, .077, -.77), (1.604, .077, -.769),
                   (2.214, .058, -.734)], "black", .094, x*side)
        for x in (.22, .58, 1.327):
            panel([(3.98, .028, -.697), (4.41, .039, -.75),
                   (4.822, .033, -.645)], "under", .154, x*side)
        tube([(side*x, y, z) for x, y, z in ((.19, -2.55, -.742), (.19, 1.85, -.738),
              (.522, 2.52, -.723), (.996, 3.21, -.704), (.996, 3.89, -.685))], .048)
        panel([(3.49, .158, -.746), (3.59, .203, -.768), (4.24, .204, -.742),
               (4.405, .142, -.702)], "rim", .20, side*1.012)
        for x in (.9142, 1.1169):
            tube([(side*x, 4.32, -.637), (side*x, 4.61, -.541)], .069, "black")
            # Tampa interna escura dentro da ponteira cromada.
            tube([(side*x, 4.781, -.534), (side*x, 4.857, -.534)], .082, "black")


def combine(name, objects, pivot):
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objects:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = name
    obj.data.name = name
    obj.data.transform(Matrix.Translation(-pivot) @ TO_GAME)
    obj.location = pivot
    obj.data.update()
    print(name, tuple(round(a, 4) for a in pivot), len(obj.data.loop_triangles))


def convert(work, target):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.fbx_import(filepath=str(work/"FOLGLP.fbx"))
    bpy.context.view_layer.update()
    mats = palette()
    body, wheels = [], {k: [] for k in ("WheelFL", "WheelFR", "WheelBL", "WheelBR")}
    for src in list(bpy.data.objects):
        if src.type != "MESH" or not src.data.polygons:
            bpy.data.objects.remove(src, do_unlink=True)
            continue
        name = src.name
        mesh = src.data.copy()
        mesh.transform(src.matrix_world)
        bpy.data.objects.remove(src, do_unlink=True)

        if name.startswith(("Object_16", "Object_4", "Object_6")):
            # Miolos e parafusos muito pequenos. Os discos continuam visíveis.
            continue
        if name in TIRES or name in RIMS:
            part = create(name, mesh, mats["rubber"])
            split_axles(part, wheels, mats)
            bpy.data.objects.remove(part, do_unlink=True)
        else:
            if mesh.uv_layers:
                mesh.uv_layers.active.name = "UVMap"
            part = create(name, mesh, mats[finish(name)])
            if name.startswith("Object_8"):
                simplify(part, .15)
            elif name in ("golf.015", "golf.049", "golf.050", "golf.056", "golf.059"):
                simplify(part, .52)
            body.append(part)

    underbody(body, mats)
    combine("Body", body, Vector((0, 0, 0)))
    for name, parts in wheels.items():
        # Centro da banda de rodagem, separado do centro de massa do veículo.
        tire = next(p for p in parts if p.data.materials[0] == mats["rubber"])
        points = [v.co.copy() for v in tire.data.vertices]
        center = Vector((min(p[i] for p in points)+max(p[i] for p in points))*.5 for i in range(3))
        combine(name, parts, TO_GAME @ center)
    bpy.ops.export_scene.gltf(filepath=str(target), export_format="GLB", export_yup=True,
                              export_animations=False, export_lights=False, export_cameras=False)


if __name__ == "__main__":
    source, out = sys.argv[sys.argv.index("--")+1:]
    target = Path(out).resolve()
    if target.suffix.lower() != ".glb":
        raise ValueError("A saída precisa ter extensão .glb")
    with TemporaryDirectory(prefix="FariasGolf-") as tmp, ZipFile(source) as pack:
        work = Path(tmp)
        for fn in ("source/FOLGLP.fbx", "textures/Material_Base_color.png",
                   "textures/Material_Roughness.png", "textures/Material_Metallic.png"):
            (work/Path(fn).name).write_bytes(pack.read(fn))
        convert(work, target)
