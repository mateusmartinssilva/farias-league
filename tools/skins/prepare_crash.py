"""Gera a skin do Crash com o piloto sentado, as mãos no volante e três clipes.

blender -b --factory-startup --disable-autoexec -P tools/skins/prepare_crash.py -- crash-bandicoot-its-about-time-v3.zip kart.blend crash_kart.glb
"""
import sys
import math
import tempfile
from pathlib import Path
from zipfile import ZipFile

import bpy
import numpy as np
from mathutils import Vector, Quaternion

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kart_clips import animate

HUB = Vector((-.00219, .44924, .75413))
AXIS = Vector((0, -.81915, .57358)).normalized()
SEAT = Vector((0, .003, .358))
SCALE = .148


def ease(a, b, x):
    u = max(0., min(1., (x-a)/(b-a)))
    return u*u*(3-2*u)


def pose(p, leg_side):
    # O FBX em repouso olha para -Y. Os dois lados seguem a mesma curva.
    x, y, h = p
    side = -1. if x > 0 else 1.
    if leg_side and h < 3.74:
        side = leg_side
    x = -side*x
    base = SEAT + SCALE * Vector((side*x, -y-.18, h-3.77))
    base.y += .047*ease(3.8, 6.4, h)
    base.z += .109*ease(3.8, 6.4, h)
    if h < 4.02 and x < 1.1:
        # Quadril, joelho levantado, tornozelo e tênis apoiado no pedal.
        foot = Vector((.324, .269, .372)) + Quaternion((1,0,0), .79) @ (
            Vector((x-.314, -y-.082, h-.404)) * .121)
        t = max(0., min(1., (3.57-h)/1.34))
        k = max(0., min(1., (2.23-h)/1.83))
        # Arredonda o joelho sem afinar a dobra da calça.
        f = max(0., 1.-abs(h-2.23)/.51)
        a = 2.09 - 1.62*ease(2.68,1.84,h)
        depth = (-y-.19+.23*k)*.136
        thigh = Vector((.054 + .171*t + .099*k + (x-.314)*.148,
                        .011 + .197*t + .062*k - .014*f*f + depth*math.cos(a),
                        .362 + .182*t - .176*k - .027*f*f + depth*math.sin(a)))
        leg = thigh.lerp(foot, ease(1.18, .72, h))
        leg.x *= side
        return base.lerp(leg, ease(3.71, 3.16, h))
    if x < 1.27 or h > 7.24:
        return base

    # Os braços originais em A são reorientados ao longo de uma curva com
    # o cotovelo voltado para fora. Preserva a seção das mangas em cada ponto.
    along = .803*(x-1.397) - .596*(h-6.59)
    vertical = .596*(x-1.397) + .803*(h-6.59)
    front = .39-y
    t = min(1., max(0., along/3.56))
    a = Vector((.207, -.029, .884))
    b = Vector((.324, .176, .602))
    c = Vector((.15, .37, .759))
    axis = ((b-a)*(1-t)+(c-b)*t).normalized()
    inner = Vector((-axis.y,axis.x,0)).normalized()
    inner = Quaternion(axis, -.95*ease(.5,1.,t)) @ inner
    up = axis.cross(inner)
    arm = (1-t)**2*a + 2*t*(1-t)*b + t*t*c + (inner*front+up*vertical)*.129
    if along > 3.0:
        # Dedos fechados em torno do aro com o polegar acima da borda.
        d = along - 3.56
        arc = min(3.25,max(0., d-.91)*3.86)
        thick = vertical * .106
        reach = .111 * (min(d,.91) + math.sin(arc)/3.86) + thick*math.sin(arc)
        outer = .163 + thick*math.cos(arc) - .029*(1-math.cos(arc)) - .063*ease(.37,.94,front)
        hand = Vector((outer,.37+reach+.024*front,.769+.101*front+.012*d))
        arm = arm.lerp(hand, ease(3.08,3.75,along))
    arm.x *= side
    return base.lerp(arm, ease(1.26,2.1,x))


def material(label, image=None, color=(1,1,1,1), gloss=.68):
    m = bpy.data.materials.new('Crash_'+label)
    m.use_nodes = True
    shader = m.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Roughness'].default_value = gloss
    shader.inputs['Base Color'].default_value = color
    if image:
        tex = m.node_tree.nodes.new('ShaderNodeTexImage')
        tex.image = bpy.data.images.load(str(image))
        m.node_tree.links.new(tex.outputs['Color'],shader.inputs['Base Color'])
    return m


def driver(source, tmp):
    # Lê somente os dados do modelo e suas texturas. Descarta o rig de edição do FBX.
    with ZipFile(source) as pack:
        (tmp/'crash.fbx').write_bytes(pack.read('source/CRASH BANDICOOT ITS ABOUT TIME.fbx'))
        for code in ['001','007']:
            (tmp/(code+'.png')).write_bytes(pack.read('textures/Material.'+code+'_baseColor.png'))
    before = set(bpy.context.scene.objects)
    bpy.ops.wm.fbx_import(filepath=str(tmp/'crash.fbx'))
    bpy.context.view_layer.update()
    mats = [material('Pelo',tmp/'001.png'), material('Olhos',gloss=.37),
            material('Iris',tmp/'007.png',gloss=.33),material('Nariz',color=(.028,.012,.018,1),gloss=.39)]
    points, faces, texcoords, indices = [], [], [], []
    for i in range(7,14):
        obj = bpy.data.objects["Object_"+str(i)]
        mesh = obj.data
        coords = [obj.matrix_world @ v.co for v in mesh.vertices]
        offset = len(points)
        # Nos tênis e nas barras da calça há vértices que cruzam o plano
        # central. O osso original, e não o sinal de X, identifica cada pé.
        sides = {}
        for group in obj.vertex_groups:
            num = int(group.name.split('_')[-1])
            if num <= 47:
                sides[group.index] = -1 if num <= 22 else 1
        for v,p in zip(mesh.vertices,coords):
            g = max(v.groups,key=lambda g:g.weight) if v.groups else None
            points.append(pose(p, sides.get(g.group) if g else None))
        uv = mesh.uv_layers.active
        for face in mesh.polygons:
            faces.append(tuple(offset+j for j in face.vertices))
            idx = 0 if i==7 else 2 if i==13 else 1
            if i==8 and coords[face.vertices[0]].y < -2:
                idx = 3
            indices.append(idx)
            for j in face.loop_indices:
                texcoords.append(tuple(uv.data[j].uv))
    for obj in set(bpy.context.scene.objects) - before:
        bpy.data.objects.remove(obj,do_unlink=True)
    mesh = bpy.data.meshes.new('Crash')
    mesh.from_pydata(points,[],faces)
    mesh.update()
    uvs = mesh.uv_layers.new(name='UVMap')
    uvs.data.foreach_set('uv',np.array(texcoords,dtype=np.float32).ravel())
    for mat in mats:
        mesh.materials.append(mat)
    for poly, idx in zip(mesh.polygons,indices):
        poly.use_smooth = True
        poly.material_index = idx
    obj = bpy.data.objects.new('Crash',mesh)
    bpy.context.scene.collection.objects.link(obj)


def rig(doc, buf, nodes, accessor):
    # Quatro juntas compartilham uma só malha. A transição suave pelo pescoço e
    # pelos cotovelos evita frestas quando o piloto olha para o lado ou pula.
    joints = []
    rest = []
    for name, origin in [('Base',Vector()), ('Tronco',SEAT), ('Cabeca',Vector((0,.083,.849))), ('Luvas',HUB)]:
        name = 'Crash_'+name
        nodes[name] = len(doc['nodes'])
        pos = (origin.x, origin.z, -origin.y)
        joints.append(nodes[name])
        doc['nodes'].append({'name':name, 'translation':pos})
        matrix = np.eye(4)
        matrix[3,:3] = -np.array(pos)
        rest.append(matrix.ravel())
    doc['scenes'][0]['nodes'].extend(joints)
    doc['skins'] = [{'name':'Piloto','inverseBindMatrices':accessor(rest,'MAT4'),'joints':joints}]
    mesh_node = doc['nodes'][nodes['Crash']]
    mesh_node['skin'] = 0
    for part in doc['meshes'][mesh_node['mesh']]['primitives']:
        attrs = part['attributes']
        acc = doc['accessors'][attrs['POSITION']]
        view = doc['bufferViews'][acc['bufferView']]
        start = view.get('byteOffset',0)+acc.get('byteOffset',0)
        coords = np.ndarray((acc['count'],3),dtype='<f4',buffer=buf,offset=start,
                            strides=(view.get('byteStride',12),4)).copy()
        weights = []
        for x,h,z in coords:
            head = ease(.799,.926,h)*(1-ease(.178,.30,abs(x))*(1-ease(.887,.977,h)))
            wrist = ease(.19,.328,-z)*ease(.604,.70,h)*(1-ease(.861,.94,h))
            body = ease(.526,.690,h)
            weights.append((1-body,body*(1-head)*(1-wrist),body*head*(1-wrist),body*wrist))
        attrs['JOINTS_0'] = accessor([(0,1,2,3)]*len(coords),'JOINTS')
        attrs['WEIGHTS_0'] = accessor(weights,'VEC4')


def motion(clip, u):
    s = math.sin
    p = math.tau*u
    if clip == "Idle":
        glance = ease(.08,.19,u)-ease(.25,.38,u)-.68*(ease(.59,.69,u)-ease(.72,.88,u))
        return (.006*s(2*p), -.95*s(2*p), -glance, 2*s(2*p)+.65*s(4*p),
                16*glance, -5*glance, 2.4*glance)
    if clip == "Drive":
        bank = s(p)+.22*s(3*p)
        road = s(6*p)+.33*s(9*p)
        return (.004*road, -1.75+.4*road, -1.7*bank, -2.8+1.25*s(6*p-.54),
                6*bank, -3.7*bank, 6*bank)
    up = ease(.14,.37,u)-ease(.53,.82,u)
    bounce = up-.72*(ease(0,.14,u)-ease(.14,.30,u))-.44*(ease(.62,.81,u)-ease(.81,1,u))
    return (.017*bounce, 3*bounce, -1.5*up, 12*bounce, 2*up, -3*up, 2*up)


def main():
    source, kart, output = [Path(arg).resolve() for arg in sys.argv[sys.argv.index('--')+1:]]
    if output.suffix.lower() != '.glb':
        raise ValueError('Saída deve ser .glb')
    bpy.ops.wm.open_mainfile(filepath=str(kart),load_ui=False,use_scripts=False)
    with tempfile.TemporaryDirectory(prefix='CrashKart-') as tmp:
        driver(source, Path(tmp))
        bpy.ops.export_scene.gltf(filepath=str(output),export_format="GLB",export_yup=True,
                                  export_animations=False,export_image_format="JPEG",
                                  export_image_quality=91,export_cameras=False,export_lights=False)
    animate(output, "Crash", AXIS, motion, rig)


if __name__ == "__main__":
    main()
