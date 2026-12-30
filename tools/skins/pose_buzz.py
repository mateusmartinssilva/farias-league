"""Buzz sentado para o RC. O OBJ do usuário preserva UVs e normais por canto."""
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
from math import radians

import bpy
import numpy as np
from mathutils import Vector, Matrix

ORIGIN = Vector((0, -.401, -.178))
SCALE = 1 / (.8853671 - ORIGIN.z)


def _rx(deg):
    return Matrix.Rotation(radians(deg), 3, 'X')


def _rz(deg):
    return Matrix.Rotation(radians(deg), 3, 'Z')


def _pose(group, pos):
    low = pos.min(axis=0)
    high = pos.max(axis=0)
    cx, cy, cz = (low + high) / 2
    side = 1 if cx > 0 else -1
    # Os componentes são transformados rigidamente em torno das articulações.
    if group == 5 and cz < -.17 and abs(cx) < .29:
        hip = Vector((.137 * side, -.398, -.073))
        knee = Vector((.137 * side, -.433, -.39))
        femur = _rz(-31 * side) @ _rx(101)
        if cz > -.26:
            return "Coxa", femur, hip - femur @ hip
        shin = _rz(-9 * side) @ _rx(18)
        return "Bota", shin, hip + femur @ (knee - hip) - shin @ knee
    if group in (5, 6) and abs(cx) > .392:
        shoulder = Vector((.366 * side, -.39, .419))
        elbow = Vector((.662 * side, -.398, .302))
        arm = _rz(49 * side) @ Matrix.Rotation(radians(25 * side), 3, 'Y')
        if abs(cx) < .6:
            return "Braco", arm, shoulder - arm @ shoulder
        forearm = _rz(27 * side) @ _rx(74)
        return "Luva", forearm, shoulder + arm @ (elbow - shoulder) - forearm @ elbow
    if group == 7 or (group == 3 and cz > .71):
        return 'Cabeca', Matrix.Identity(3), Vector()
    return 'Tronco', Matrix.Identity(3), Vector()


def _parts(points, faces):
    # O exportador do OBJ duplicou os vértices de cada triângulo.
    _, inverse = np.unique(points.round(5), axis=0, return_inverse=True)
    ids = inverse.ravel()[faces]
    owner = np.arange(len(points), dtype=int)
    while True:
        before = owner.copy()
        np.minimum.at(owner, ids.ravel(), np.repeat(owner[ids].min(1), 3))
        owner = owner[owner]
        if np.array_equal(owner, before):
            break
    labels = owner[ids[:, 0]]
    for label in np.unique(labels):
        yield faces[labels == label]


def _mat(group, archive, tmp):
    names = {3: 'eyes', 4: 'tex_1', 5: 'tex_2', 6: 'tex_3', 7: 'tex_4', 9: 'tex_6'}
    mat = bpy.data.materials.new('Buzz_' + str(group))
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get('Principled BSDF')
    bsdf.inputs['Roughness'].default_value = .48
    if group in names:
        name = f'buzz_{names[group]}_baseColor.png'
        path = Path(tmp) / name
        path.write_bytes(archive.read('textures/' + name))
        tex = mat.node_tree.nodes.new('ShaderNodeTexImage')
        tex.image = bpy.data.images.load(str(path))
        tex.image.pack()
        mat.node_tree.links.new(tex.outputs['Color'], bsdf.inputs['Base Color'])
    else:
        bsdf.inputs['Base Color'].default_value = (.14, .04, .29, 1)
    return mat


def build(zip_path):
    """Retorna ([corpo], [cabeça], pivô do pescoço) em unidades da altura sentada."""
    with ZipFile(zip_path) as archive, TemporaryDirectory() as tmp:
        with ZipFile(BytesIO(archive.read('source/Buzz Lightyear Toy Story.zip'))) as source:
            obj = source.read('Buzz Lightyear Toy Story.obj').decode('utf8')
        points, normals, uv = [], [], []
        groups = {}
        for line in obj.splitlines():
            if line.startswith('o '):
                group = int(line.split('_')[-1])
                groups[group] = []
            elif line.startswith('v '):
                points.append(line.split()[1:])
            elif line.startswith('vn '):
                normals.append(line.split()[1:])
            elif line.startswith('vt '):
                uv.append(line.split()[1:3])
            elif line.startswith('f '):
                groups[group].append([int(v.split('/')[0]) - 1 for v in line.split()[1:]])
        # O Prisma3D alinhou posição, UV e normal com o mesmo índice em cada canto.
        # O modelo olha para -X, com Y para cima. O RC olha para +Y, com Z para cima.
        if len(points) != len(normals) or len(points) != len(uv) or set(groups) != set(range(2, 10)):
            raise ValueError("Esperado o OBJ original do Buzz, com UVs e normais por canto.")
        points = np.asarray(points, dtype=float)[:, [2, 0, 1]] * (-1, -1, 1)
        normals = np.asarray(normals, dtype=float)[:, [2, 0, 1]] * (-1, -1, 1)
        uv = np.asarray(uv, dtype=float)
        buffers = {'Corpo': [], 'Cabeca': []}
        materials = {}
        for group, raw in groups.items():
            if group == 2:  # Marcador minúsculo fora da malha, na origem do arquivo.
                continue
            materials[group] = _mat(group, archive, tmp)
            for faces in _parts(points, np.array(raw)):
                ids = faces.ravel()
                part, rot, move = _pose(group, points[ids])
                pos = (points[ids] @ np.array(rot).T + np.array(move - ORIGIN)) * SCALE
                n = normals[ids] @ np.array(rot).T
                tex = uv[ids]
                key = 'Cabeca' if part == 'Cabeca' else 'Corpo'
                buffers[key].append((group, pos, n, tex))
        result = []
        for name, chunks in buffers.items():
            mesh = bpy.data.meshes.new('Buzz_' + name)
            obj = bpy.data.objects.new(mesh.name, mesh)
            bpy.context.collection.objects.link(obj)
            slots = sorted({g for g, *_ in chunks})
            for g in slots:
                mesh.materials.append(materials[g])
            pos = np.concatenate([p for _, p, _, _ in chunks])
            nor = np.concatenate([n for _, _, n, _ in chunks])
            uv_all = np.concatenate([t for _, _, _, t in chunks])
            verts, idx = np.unique(pos.round(6), axis=0, return_inverse=True)
            mesh.from_pydata(verts.tolist(), [], idx.reshape(-1, 3).tolist())
            mesh.update()
            mesh.uv_layers.new(name="UVMap").data.foreach_set("uv", uv_all.astype('f').ravel())
            mats = np.concatenate([np.full(len(p)//3, slots.index(g), dtype='i') for g, p, _, _ in chunks])
            mesh.polygons.foreach_set('material_index', mats)
            mesh.polygons.foreach_set('use_smooth', np.ones(len(mats), dtype=bool))
            mesh.normals_split_custom_set(nor.tolist())
            mesh.update()
            result.append([obj])
        return result[0], result[1], (Vector((0, -.377, .496)) - ORIGIN) * SCALE
