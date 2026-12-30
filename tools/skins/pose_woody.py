"""Posa o Woody montado no Rex a partir do OBJ e das texturas de woody-toy-story.zip."""
from pathlib import Path
from io import BytesIO
from tempfile import TemporaryDirectory
from zipfile import ZipFile

import bpy
from mathutils import Vector, Matrix
import numpy as np


def _ease(low, high, x):
    u = np.clip((x - low) / (high - low), 0, 1)
    return (u*u*(3-2*u))[:, None]


def _rotate(direction, target):
    return np.asarray(Vector(direction).rotation_difference(Vector(target)).to_matrix()).T


def _mix(a, b, w):
    return a + (b-a)*w


def _pose(coords, kind):
    x, y, z = coords.T
    out = coords.copy()
    for side in (-1, 1):
        u = x*side
        if kind in ('_woodybody_high_d', '_woodyplastic_high_d'):
            # Abre as coxas e dobra os joelhos sobre os flancos do dinossauro.
            hip = np.array([.087*side, 0., .961])
            knee = np.array([.09*side, 0., .590])
            upper = _rotate(knee-hip, (.326*side, .117, -.117))
            lower = _rotate((0, 0, -1), (.069*side, -.229, -.44))
            aim = hip + (knee-hip) @ upper
            thigh = hip + (coords-hip) @ upper
            boots = aim + (coords-knee) @ lower
            leg = _mix(boots, thigh, _ease(.535, .65, z))
            # A coxa é mais larga que a base da sela. As botas descansam atrás do quadril do Rex.
            leg[:,0] += .138*side*(1-_ease(.56,.955,z).ravel())
            leg[:,2] += .054*(1-_ease(.52,.81,z).ravel())
            weight = (1 - _ease(.862, 1.015, z))*_mix((u > 0)[:,None].astype(float), _ease(.003,.069,u), _ease(.83,.91,z))
            if kind == '_woodyplastic_high_d':
                weight *= (z < .18)[:, None]
            weight *= (u < .27)[:, None]
            out = _mix(out, leg, weight)
        if kind not in ('woodyskin_d_high', '_woodybody_high_d'):
            continue
        # Mantém os punhos, mãos e botões das mangas na mesma transformação.
        shoulder = np.array([.137*side, 0., 1.365])
        elbow = np.array([.372*side, .01, 1.211])
        forearm = np.array([.27*side, .027, -.16])
        if side < 0:
            upper = _rotate(elbow-shoulder, (-.255, .082, .062))
            wrist = (-.055, .058, .318)
            lower = _rotate(forearm, wrist) @ np.asarray(Matrix.Rotation(1.38, 3, wrist)).T
        else:
            upper = _rotate(elbow-shoulder, (.158, .15, -.155))
            lower = _rotate(forearm, (.036, .274, -.11))
        hand = shoulder + (elbow-shoulder) @ upper + (coords-elbow) @ lower
        arm = shoulder + (coords-shoulder) @ upper
        bent = _mix(arm, hand, _ease(.312, .445, u))
        weight = _ease(.108, .209, u)*_ease(1.102, 1.255, z+.78*np.maximum(0.,u-.20))
        if kind == 'woodyskin_d_high':
            weight = (u > .45)[:, None]
        out = _mix(out, bent, weight)
    if kind == '_woodyplastic_high_d':
        # O coldre acompanha a perna, sem atravessar o quadril ou a montaria.
        pivot = np.array([.17, .051, 1.05])
        swing = _rotate((0.,0.,-1.), (.171,-.041,-.125))
        strap = pivot + (coords-pivot) @ swing
        weight = (x>.138)[:,None] * _ease(.39,.75,z) * (1.-_ease(.978,1.042,z))
        out = _mix(out, strap, weight)
    return out


def _material(image_path):
    mat = bpy.data.materials.new('Woody' + image_path.stem)
    mat.use_nodes = True
    graph = mat.node_tree
    img = graph.nodes.new('ShaderNodeTexImage')
    img.image = bpy.data.images.load(str(image_path))
    img.image.pack()
    img.location = (-365,200)
    bs = graph.nodes.get('Principled BSDF')
    bs.inputs['Roughness'].default_value = .63
    graph.links.new(img.outputs['Color'],bs.inputs['Base Color'])
    return mat


def _make_object(name, coords, faces, uv, material):
    # Reúne os vértices duplicados no OBJ, mantendo as costuras no UV por canto.
    vertex, order = np.unique(coords[faces.ravel()].round(6), axis=0, return_inverse=True)
    faces2 = order.reshape(-1,3)
    keep = (faces2 != np.roll(faces2,1,axis=1)).all(1)
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertex.tolist(), [], faces2[keep].tolist())
    layer = mesh.uv_layers.new()
    layer.data.foreach_set('uv', uv[faces[keep].ravel()].astype(np.float32).ravel())
    mesh.polygons.foreach_set('use_smooth', np.ones(len(mesh.polygons),dtype=bool))
    mesh.materials.append(material)
    mesh.update()
    ob = bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(ob)
    return ob


def build(zip_path):
    """Retorna corpo, cabeça com chapéu e eixo do pescoço. Frente +Y, altura sentada 1."""
    with TemporaryDirectory() as temp, ZipFile(zip_path) as source:
        with ZipFile(BytesIO(source.read('source/Woody Toy Story .zip'))) as nested:
            lines = nested.read('Woody Toy Story .obj').decode().splitlines()
        verts, uvs, groups = [], [], {}
        for line in lines:
            if line.startswith('o '):
                group = line[2:].strip()
            elif line.startswith('v '):
                x,y,z = map(float,line.split()[1:4])
                verts.append((-x,z,y))
            elif line.startswith('vt '):
                uvs.append(tuple(map(float,line.split()[1:3])))
            elif line.startswith('f '):
                groups.setdefault(group, []).append([int(c.split('/')[0])-1 for c in line.split()[1:]])
        raw = np.array(verts)
        uv = np.array(uvs)
        seat = np.array([0.,0.,.912])
        height = raw[:,2].max()-seat[2]
        body, head = [], []
        for group, fs in groups.items():
            path = Path(temp)/(group+'.png')
            path.write_bytes(source.read('textures/'+path.name))
            material = _material(path)
            coords = (_pose(raw, group)-seat)/height
            faces = np.asarray(fs)
            cutoff = 1.51 if group != 'woodyskin_d_high' else 1.40
            is_head = raw[faces,2].mean(1)>cutoff
            for part, mask, label in ((head,is_head,'Cabeca'), (body,~is_head,'Corpo')):
                if mask.any():
                    ob = _make_object('Woody_'+label+'_'+group,coords,faces[mask],uv,material)
                    part.append(ob)
        bpy.context.view_layer.update()
        return body, head, Vector((np.array([0.,0.,1.472])-seat)/height)
