"""Prepara o kart vermelho com o piloto, rodas e animações locais para a Godot.

blender -b --factory-startup --disable-autoexec -t 3 -P tools/skins/prepare_knuckles.py -- modular-go-kart.zip ugandan-knuckles.zip skins/knuckles_kart.glb
"""
import math
from pathlib import Path
import sys
import tempfile
from zipfile import ZipFile

import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kart_clips import animate

HUB = Vector((0, .177, .597))
AXIS = Vector((0, -.95, .31)).normalized()
SEAT = Vector((0, -.193, .25))
NECK = Vector((0, -.164, .669))
FACE_FORWARD = Matrix.Rotation(math.pi, 4, 'Z')


def smooth(a, b, x):
    u = min(1., max(0., (x-a)/(b-a)))
    return u*u*(3-2*u)


def finish(label, rgb, roughness=.47, metal=0., image=None):
    mat = bpy.data.materials.new(label)
    shader = mat.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Roughness'].default_value = roughness
    shader.inputs['Metallic'].default_value = metal
    shader.inputs['Base Color'].default_value = (*rgb, 1.)
    if image:
        tex = mat.node_tree.nodes.new('ShaderNodeTexImage')
        tex.image = bpy.data.images.load(str(image))
        mat.node_tree.links.new(tex.outputs[0], shader.inputs[0])
    return mat


def import_meshes(pack, path, tmp):
    f = tmp / Path(path).name
    f.write_bytes(pack.read(path))
    before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=str(f), use_image_search=False, use_anim=False)
    bpy.context.view_layer.update()
    imported = set(bpy.data.objects) - before
    meshes = {}
    for obj in imported:
        if obj.type != 'MESH' or not obj.data.vertices:
            continue
        transform = FACE_FORWARD @ obj.matrix_world
        obj.parent = None
        obj.modifiers.clear()
        if obj.data.shape_keys:
            obj.shape_key_clear()
        obj.matrix_world = Matrix.Identity(4)
        obj.data.transform(transform)
        meshes[obj.name.split('_gameasset')[0]] = obj
    for obj in imported - set(meshes.values()):
        bpy.data.objects.remove(obj, do_unlink=True)
    return meshes


def origin(obj, pivot):
    obj.data.transform(Matrix.Translation(-pivot))
    obj.location = pivot


def sample_arm(x, y, z, base):
    # O braço original descreve uma curva a partir do ombro. Reaproveita o
    # contorno de cada seção e enrola a luva sobre a empunhadura do volante.
    angle = math.atan2(x-1.28, z-1.71)
    r = math.hypot(x-1.28, z-1.71)
    t = smooth(.06, 1.14, angle)
    a = Vector((.285, -.174, .706))
    b = Vector((.405, .005, .572))
    c = Vector((.194, .111, .591))
    axis = ((b-a)*(1-t)+(c-b)*t).normalized()
    outside = axis.cross(Vector((0,1.-t,t))).normalized()
    over = outside.cross(axis)
    pos = a*(1-t)**2 + 2*b*t*(1-t) + c*t**2
    pos += .202*((r-1.09)*outside + y*over)
    d = angle-1.11
    reach = .108+.22*min(d,.43)
    grip = .164 + .167*(r-1.14)
    curl = min(2.76,max(0.,d-.43)*7.15)
    reach += .031*math.sin(curl) + (r-1.37)*.105*math.sin(curl)
    grip -= .039*(1-math.cos(curl))
    glove = Vector((grip,reach+.019*y,.591+.175*y+.023*d))
    pos = pos.lerp(glove,smooth(.865,1.16,angle))
    return base.lerp(pos,smooth(1.32,1.72,x))


def seated(p, is_leg):
    x, y, z = abs(p.x), p.y, p.z
    side = -1 if p.x < 0 else 1
    if is_leg:
        # A perna avança até o pedaleiro. As solas descansam sobre o assoalho.
        t = smooth(.32,1.46,z)
        shoe = Vector((.15+.18*(x-.85),.121+.204*y,.159+.255*z))
        hip = Vector((.15+.178*(x-.85),-.181,.355))
        knee = Vector((.15+.175*(x-.85),.038,.411))
        leg = hip*t*t + knee*2*t*(1.-t) + shoe*(1.-t)**2
        leg.z += y*.15*math.sin(math.pi*t)
        pos = leg
        blend = (1.,0.,0.,0.)
    else:
        pos = SEAT + Vector((.209*x,.221*y,.254*(z-.976)))
        if x > 1.32:
            pos = sample_arm(x,y,z,pos)
        # Olhos, nariz e espinhos giram inteiros. Uma transição suave no
        # pescoço preserva o volume ao inclinar a cabeça.
        head = smooth(2.23,2.88,z)*(1.-smooth(.93,1.43,x))
        head = max(head,smooth(.63,.88,y)*smooth(1.89,2.17,z)*(1.-smooth(.99,1.24,x)))
        wrist = smooth(1.71,2.19,x)
        body = smooth(1.03,1.84,z)
        blend = ((1-body)*(1-wrist),body*(1-head)*(1-wrist),body*head*(1-wrist),wrist)
    pos.x *= side
    return pos,blend


def driver(archive, tmp):
    with ZipFile(archive) as pack:
        image = tmp/'KnucklesAlbedo.png'
        image.write_bytes(pack.read('textures/KnucklesAlbedo.png'))
        model = import_meshes(pack,'source/Knuckles.fbx',tmp)['Cube']
    model.name = model.data.name = "Knuckles"
    model.data.materials.clear()
    model.data.materials.append(finish("Knuckles",(.85,.06,.12),.59,image=image))
    legs = {g.index for g in model.vertex_groups if g.name.startswith(('Upper leg','Lower leg','Foot','Toe'))}
    weights = {}
    for v in model.data.vertices:
        leg = any(g.group in legs and g.weight>.04 for g in v.groups)
        p, blend = seated(v.co.copy(),leg)
        v.co = p
        weights[tuple(np.rint(np.array([p.x,p.z,-p.y])*100000).astype(int))] = blend
    model.vertex_groups.clear()
    model.data.update()
    for f in model.data.polygons:
        f.use_smooth=True
    return weights


def skin(doc, buf, nodes, accessor, weights):
    joints, matrices = [], []
    for part, anchor in zip(("Base","Tronco","Cabeca","Luvas"), (Vector(),SEAT,NECK,HUB)):
        name = 'Knuckles_'+part
        nodes[name] = len(doc['nodes'])
        xyz = (anchor.x,anchor.z,-anchor.y)
        joints.append(nodes[name])
        doc['nodes'].append(dict(name=name,translation=xyz))
        matrix = np.eye(4)
        matrix[3,:3] = -np.array(xyz)
        matrices.append(matrix.ravel())
    doc['scenes'][0]['nodes'].extend(joints)
    doc['skins'] = [dict(name='Piloto',inverseBindMatrices=accessor(matrices,'MAT4'),joints=joints)]
    model = doc['nodes'][nodes['Knuckles']]
    model['skin'] = 0
    for component in doc['meshes'][model['mesh']]['primitives']:
        attrs = component['attributes']
        acc = doc['accessors'][attrs['POSITION']]
        view = doc['bufferViews'][acc['bufferView']]
        points = np.ndarray((acc['count'],3),dtype='<f4',buffer=buf,
                            offset=view.get('byteOffset',0)+acc.get('byteOffset',0),
                            strides=(view.get('byteStride',12),4)).copy()
        coords = np.rint(points.astype(float)*100000).astype(int)
        w = [weights[tuple(p)] for p in coords]
        attrs['JOINTS_0'] = accessor([(0,1,2,3)]*len(w),'JOINTS')
        attrs['WEIGHTS_0'] = accessor(w,'VEC4')



def tube(label, mat, at, axis, radius, length, segments=20):
    bpy.ops.mesh.primitive_cylinder_add(vertices=segments, radius=radius, depth=length, location=at)
    obj = bpy.context.object
    obj.name = label
    obj.data.materials.append(mat)
    obj.rotation_euler = Vector(axis).to_track_quat('Z','Y').to_euler()
    for face in obj.data.polygons:
        face.use_smooth = len(face.vertices)==4
    return obj


def join(group, label):
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.view_layer.objects.active = group[0]
    for obj in group:
        obj.select_set(True)
    bpy.ops.object.join()
    group[0].name = group[0].data.name = label
    return group[0]


def ribbon(mat, side, inner, outer, profile):
    # Faixas estreitas sobre a superfície curva do nariz e da asa.
    vs = [(side*x, y, z) for y,z in profile for x in (inner,outer)]
    faces = [(i,i+1,i+3,i+2)[::side] for i in range(0,len(vs)-2,2)]
    mesh = bpy.data.meshes.new("Faixa")
    mesh.from_pydata(vs,[],faces)
    mesh.materials.append(mat)
    mesh.update()
    part = bpy.data.objects.new("Faixa",mesh)
    bpy.context.collection.objects.link(part)
    return part


def stripe(mat, side, y, z, width):
    # Nas laterais a faixa acompanha o leve afunilamento das caixas.
    vs = [(side*(.623-.064*t),t,h) for t,h in
          ((y-.09,z),(y+.086,z),(y+.068,z+width),(y-.103,z+width))]
    mesh = bpy.data.meshes.new("Filete")
    mesh.from_pydata(vs,[],[(0,1,2,3)[::side]])
    mesh.materials.append(mat)
    mesh.update()
    part = bpy.data.objects.new("Filete",mesh)
    bpy.context.collection.objects.link(part)
    return part


def kart(source, tmp):
    with ZipFile(source) as pack:
        parts = import_meshes(pack,'source/Modular Go-kart.fbx',tmp)
    red = finish('Rosso',(.71,.018,.023),.29,.17)
    rubber = finish('Borracha',(.011,.013,.019),.63)
    rim = finish('Aro',(.38,.413,.47),.30,.73)
    dark = finish('Carbono',(.028,.031,.039),.42,.22)
    gold = finish('AluminioDourado',(.88,.39,.044),.33,.58)
    cream = finish("Marfim",(.97,.887,.72),.35,.11)
    body = []
    for tag,obj in parts.items():
        for f in obj.data.polygons:
            f.use_smooth = True
        obj.data.materials.clear()
        if tag in ('root.2','root.3','root.4','root.5'):
            coords = np.array([v.co[:] for v in obj.data.vertices])
            center = Vector((coords.max(0)+coords.min(0))/2)
            height = center.z
            front = center.y>0.
            sign = 1 if center.x>0 else -1
            name = 'Wheel'+('F' if front else 'B')+('R' if sign>0 else 'L')
            obj.data.materials.append(rubber)
            obj.data.materials.append(rim)
            obj.data.materials.append(gold)
            for f in obj.data.polygons:
                r = (f.center-center).yz.length / height
                f.material_index = 1 if r<.32 else 2 if r<.48 else 0
            origin(obj,center)
            obj.name = obj.data.name = name
            continue
        if tag.startswith('Steering'):
            obj.data.materials.append(dark)
            obj.data.materials.append(red)
            obj.data.materials.append(rim)
            obj.data.transform(Matrix.Translation(HUB - Vector((.029,.193,.594))))
            for f in obj.data.polygons:
                f.material_index = 1 if abs(f.center.x)>.119 else 2 if f.center.y>.212 else 0
            origin(obj,HUB)
            obj.name = obj.data.name = 'SteeringWheel'
            continue
        mat = red
        if tag in ('root.0.4','root.0.5','root.0.6','root.0.7','root.9') or tag.startswith('Cylinder'):
            mat = rim
        if tag in ('root.1','root.0.8','root.0.9','root.0.10','root.0.11'):
            mat = dark
        obj.data.materials.append(mat)
        body.append(obj)
    for side in (-1,1):
        # Bocal rebaixado com borda clara para casar com o boost e a fumaça.
        for mat,rad,y,length in ((dark,.062,-.835,.104),(rim,.054,-.857,.068),(rubber,.043,-.886,.012)):
            body.append(tube("Escape",mat,(side*.158,y,.298),(0,1,0),rad,length))
        nose = [(.306,.536),(.343,.518),(.402,.478),(.469,.435),
                (.512,.406),(.563,.371),(.608,.340),(.65,.307)]
        wing = [(-.842,.5988),(-.748,.598),(-.654,.598)]
        body.extend((ribbon(cream,side,.016,.045,nose),ribbon(gold,side,.049,.058,nose),
                     ribbon(cream,side,.223,.267,wing),ribbon(gold,side,.274,.29,wing),
                     stripe(cream,side,-.157,.155,.032),stripe(gold,side,-.178,.194,.012)))
    chassis = join(body, "Kart")
    for obj,ratio in [(chassis,.38)]+[(obj,.58) for obj in bpy.data.objects if obj.name.startswith('Wheel')]:
        bpy.context.view_layer.objects.active = obj
        mod = obj.modifiers.new("Detalhe",'DECIMATE')
        mod.ratio = ratio
        bpy.ops.object.modifier_apply(modifier=mod.name)


def motion(clip, u):
    p = math.tau*u
    s = math.sin
    if clip=='Idle':
        # Dois olhares para os lados e um aceno duplo. Volta ao primeiro
        # quadro sem salto de rotação ao repetir o ciclo.
        look = smooth(.05,.15,u)-smooth(.29,.39,u)-smooth(.44,.55,u)+smooth(.65,.76,u)
        beat = s(6*p) * (.55+.45*s(2*p)**2)
        return (.008*s(4*p), 1.4*s(4*p), -2.3*s(2*p), 8*beat+2*s(2*p),
                24*look+6*s(3*p), 10*s(3*p)+3*look, 4.5*look)
    if clip=='Drive':
        bank = s(2*p)+.18*s(6*p)
        return (.009*s(7*p), -1.5+.8*s(7*p), -2.6*bank, 8.6*s(5*p),
                19*s(2*p)+3*s(5*p), 11*s(3*p), 6*bank)
    up = smooth(.14,.36,u)-smooth(.54,.86,u)
    lift = up - .6*(smooth(0,.14,u)-smooth(.14,.29,u))-.38*(smooth(.66,.83,u)-smooth(.83,1,u))
    return (.023*lift,4*lift,-1.3*up,14*lift,13*s(p)*up,11*up,3*up)


def main():
    source, pilot, output = [Path(x).resolve() for x in sys.argv[sys.argv.index('--')+1:]]
    if output.suffix.lower()!='.glb':
        raise ValueError("A saída deve ser um GLB")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    with tempfile.TemporaryDirectory(prefix='KartVermelho-') as folder:
        kart(source,Path(folder))
        weights = driver(pilot,Path(folder))
        bpy.ops.export_scene.gltf(filepath=str(output),export_format='GLB',export_yup=True,
                                  export_animations=False,export_morph=False,export_image_format='JPEG',
                                  export_image_quality=92,export_cameras=False,export_lights=False)
        animate(output,'Knuckles',AXIS,motion,lambda *args:skin(*args,weights))


if __name__=='__main__':
    main()
