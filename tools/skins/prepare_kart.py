"""Prepara o kart estático em Blender 5.3 para prepare_mario.py.

blender -b --factory-startup --disable-autoexec -t 3 -P tools/skins/prepare_kart.py -- cartoonish-go-kart.zip mario-obj.zip kart.blend [ffmpeg.exe]

A entrada é o OBJ original com 75 peças. O FFmpeg converte as texturas
dos dois arquivos enviados à resolução de jogo. O .blend inclui as imagens.
"""

from collections import defaultdict
from io import BytesIO
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

import bpy
import numpy as np


def textures(work, ffmpeg):
    def convert(*args):
        subprocess.run(
            [ffmpeg, "-hide_banner", "-loglevel", "error", "-threads", "2",
             "-filter_threads", "2", "-filter_complex_threads", "2", "-y", *args],
            cwd=work, check=True,
        )

    # Coordenadas no atlas a 2048 px. A carenagem e o capô passam a vermelho.
    # A máscara usa a própria letra bordada na textura do boné do piloto.
    blue = "gt(b(X,Y)-r(X,Y),18)"
    hood = "lt(X,800)*lt(Y,1026)*gt(r(X,Y)-g(X,Y),32)*gt(g(X,Y)-b(X,Y),38)"
    letter = "gt(r(X,Y)-b(X,Y),24)*not(lt(X,84)*lt(Y,106))"
    graph = (
        "[0]scale=2048:2048:flags=lanczos,format=gbrp,"
        f"geq=r='if({blue},min(255,b(X,Y)*1.105),if({hood},r(X,Y)*0.905,r(X,Y)))':"
        f"g='if({blue},r(X,Y)*0.67,if({hood},g(X,Y)*0.21,g(X,Y)))':"
        f"b='if({blue},r(X,Y)*0.70,if({hood},g(X,Y)*0.17,b(X,Y)))',format=rgb24,"
        "drawbox=x=336:y=681:w=160:h=88:color=0xe71b18:t=fill,"
        "drawbox=x=1804:y=216:w=240:h=240:color=0xd31b15:t=fill[base];"
        "[1]crop=300:226:694:134,pad=358:272:29:23:color=white,format=gbrap,"
        f"geq=r='if({letter},214,254)':g='if({letter},12,251)':b='if({letter},22,240)':"
        "a='255*lte(pow((X-179)/178,2)+pow((Y-136)/135,2),1)',format=rgba,split=2[a][b];"
        "[a]scale=164:82:flags=lanczos[hood];[b]scale=210:210:flags=lanczos[hub];"
        "[base][hood]overlay=329:683:format=rgb[fr];"
        "[fr][hub]overlay=1819:231:format=rgb,format=rgb24[out]"
    )
    convert("-i", "albedo.png", "-i", "cap.png", "-filter_complex", graph,
            "-map", "[out]", "-frames:v", "1", "paint.png")
    convert("-i", "paint.png", "-pix_fmt", "yuvj444p", "-q:v", "2",
            "-frames:v", "1", "KartRosso.jpg")
    convert("-i", "normal.png", "-vf", "scale=1024:-1:flags=lanczos,format=rgb24",
            "-frames:v", "1", "KartNormal.png")


def parse(raw):
    # Lê os índices originais do OBJ. Não une vértices de rodas e carroceria.
    vertices, uvs, normals, faces, uv_faces, normal_faces = [], [], [], [], [], []
    for line in raw.splitlines():
        words = line.split()
        if not words:
            continue
        kind, fields = words[0], words[1:]
        if kind == "v":
            vertices.append(list(map(float, fields[:3])))
        elif kind == "vt":
            uvs.append(list(map(float, fields[:2])))
        elif kind == "vn":
            normals.append(list(map(float, fields[:3])))
        elif kind == "f":
            triples = [tuple(int(n)-1 for n in part.split("/")) for part in fields]
            face, face_uv, face_normal = zip(*triples)
            faces.append(face)
            uv_faces.append(face_uv)
            normal_faces.append(face_normal)

    parents = list(range(len(vertices)))

    def root(i):
        while parents[i] != i:
            i = parents[i]
        return i

    for face in faces:
        for index in face[1:]:
            parents[root(index)] = root(face[0])
    groups = defaultdict(list)
    for i in range(len(vertices)):
        groups[root(i)].append(i)
    parts = list(groups.values())
    if len(parts) != 75 or len(faces) != 6914:
        raise ValueError("A malha não corresponde ao kart original de 75 peças.")
    # No Blender a frente fica em +Y, com pneus no chão, comprimento total de 2 m.
    axes = np.array([-1, 1, 1])
    xyz = np.array(vertices)[:, [0, 2, 1]] * axes
    xyz -= (xyz.max(0) + xyz.min(0)) * [0.5, 0.5, 0]
    xyz[:, 2] -= xyz[:, 2].min()
    xyz *= 2 / np.ptp(xyz[:, 1])
    nrm = np.array(normals)[:, [0, 2, 1]] * axes
    return parts, xyz, np.array(uvs), nrm, faces, uv_faces, normal_faces


def material(name, color, roughness, metallic):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    return mat


def body_material(work):
    mat = material("KartMetal", (1, 1, 1), 0.56, 0.13)
    tree = mat.node_tree
    bsdf = tree.nodes.get("Principled BSDF")

    def sampler(name, location, normal=False):
        node = tree.nodes.new("ShaderNodeTexImage")
        node.image = bpy.data.images.load(str(work / name))
        if normal:
            node.image.colorspace_settings.name = "Non-Color"
        node.image.pack()
        node.location = location
        return node.outputs["Color"]

    normal = tree.nodes.new("ShaderNodeNormalMap")
    normal.inputs["Strength"].default_value = 0.4
    normal.location = (-480, -180)
    tree.links.new(sampler("KartRosso.jpg", (-580, 300)), bsdf.inputs["Base Color"])
    tree.links.new(sampler("KartNormal.png", (-800, -200), True), normal.inputs["Color"])
    tree.links.new(normal.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def build_kart(work, raw):
    parts, vertices, uv, normals, faces, uv_faces, normal_faces = parse(raw)
    body = body_material(work)
    team = material("KartPaint", (0.018, 0.29, 0.87), 0.35, 0.4)
    steel = material("SteelTrim", (0.47, 0.5, 0.55), 0.28, 0.74)
    face_part = {v: i for i, group in enumerate(parts) for v in group}

    def build(name, ids, origin, offset=(0, 0, 0)):
        verts = [v for part in ids for v in parts[part]]
        remap = {v: i for i, v in enumerate(verts)}
        selected = [i for i, f in enumerate(faces) if face_part[f[0]] in ids]
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata((vertices[verts]-origin).tolist(), [],
                         [[remap[v] for v in faces[i]] for i in selected])
        mesh.update()
        layer = mesh.uv_layers.new(name="UVMap")
        coords = uv[[j for i in selected for j in uv_faces[i]]]
        layer.data.foreach_set("uv", np.asarray(coords, dtype=np.float32).ravel())
        mesh.materials.append(body)
        if name == "Kart":
            mesh.materials.append(team)
            mesh.materials.append(steel)
            for polygon, i in zip(mesh.polygons, selected):
                part = face_part[faces[i][0]]
                if part in (17, 18, 70, 71):
                    polygon.material_index = 1
                if part in (63, 67, 15, 19):
                    polygon.material_index = 2
                if part in (62, 66):
                    # Os anéis dos escapamentos seguem a inclinação dos tubos.
                    t = np.dot(vertices[list(faces[i])], [0, -0.91, 0.413]).mean()
                    if 1.03 < t < 1.118:
                        polygon.material_index = 1
                    if 0.817 < t < 0.845 or 1.118 < t < 1.142 or 1.182 < t < 1.191:
                        polygon.material_index = 2
        mesh.polygons.foreach_set("use_smooth", np.ones(len(selected), dtype=bool))
        mesh.normals_split_custom_set(normals[[j for i in selected for j in normal_faces[i]]].tolist())
        mesh.update()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.location = np.array(origin) + offset

    build("Kart", [i for i in range(75) if not (24 <= i <= 31 or 38 <= i <= 53)], (0, 0, 0))
    build("SteeringWheel", range(24, 32), vertices[parts[28]].mean(0))
    for name, first in (("WheelFL", 42), ("WheelFR", 38), ("WheelBL", 46), ("WheelBR", 50)):
        tire = vertices[parts[first+1]]
        center = (tire.max(0)+tire.min(0))/2
        build(name, range(first, first+4), center, (0, 0, -tire.min(0)[2]))
    bpy.context.view_layer.update()


def main():
    kart, mario, output, *tools = sys.argv[sys.argv.index("--")+1:]
    target = Path(output).resolve()
    if target.suffix.lower() != ".blend":
        raise ValueError("A saída deve ser um .blend.")
    with TemporaryDirectory(prefix="FariasKart-") as folder:
        work = Path(folder)
        with ZipFile(kart) as source, ZipFile(mario) as driver:
            with ZipFile(BytesIO(source.read("source/GoKart.zip"))) as obj:
                raw = obj.read("GoKart.obj").decode("utf8")
            for channel in ("Albedo", "Normal"):
                data = source.read(f"textures/GoKart_[{channel}].tga.png")
                (work / f"{channel.lower()}.png").write_bytes(data)
            (work / "cap.png").write_bytes(driver.read("textures/0x3b7d69bc.png"))
        textures(work, tools[0] if tools else "ffmpeg")
        bpy.ops.wm.read_factory_settings(use_empty=True)
        build_kart(work, raw)
        bpy.ops.wm.save_as_mainfile(filepath=str(target), compress=True)


if __name__ == "__main__":
    main()
