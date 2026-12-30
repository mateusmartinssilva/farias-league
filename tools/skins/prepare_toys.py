"""Monta os dois brinquedos com os quatro ZIPs originais.

blender -b --factory-startup --disable-autoexec -P tools/skins/prepare_toys.py -- . skins
"""
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
import json
import math
import struct
import sys

import bpy
import bmesh
from mathutils import Matrix, Quaternion, Vector
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pose_buzz
import pose_woody


def unpack(path, dest, names):
    with ZipFile(path) as archive:
        payload = next(x for x in archive.namelist() if x.startswith('source/') and x.endswith('.zip'))
        with ZipFile(BytesIO(archive.read(payload))) as inner:
            for filename in names:
                source = archive if filename.startswith('textures/') else inner
                (dest / Path(filename).name).write_bytes(source.read(filename))


def material(name, color, texture=None, metal=0., rough=.48):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    graph = mat.node_tree
    bs = graph.nodes.get('Principled BSDF')
    bs.inputs['Base Color'].default_value = (*color, 1)
    bs.inputs['Roughness'].default_value = rough
    bs.inputs['Metallic'].default_value = metal
    if texture:
        node = graph.nodes.new('ShaderNodeTexImage')
        node.image = bpy.data.images.load(str(texture))
        node.image.pack()
        graph.links.new(node.outputs['Color'], bs.inputs['Base Color'])
    return mat


def merge(objects, name, pivot):
    bpy.ops.object.select_all(action='DESELECT')
    for ob in objects:
        ob.select_set(True)
    bpy.context.view_layer.update()
    ob = objects[0]
    bpy.context.view_layer.objects.active = ob
    if len(objects) > 1:
        bpy.ops.object.join()
        bpy.context.view_layer.update()
    ob.data.transform(Matrix.Translation(-Vector(pivot)) @ ob.matrix_world)
    ob.matrix_world = Matrix.Translation(pivot)
    ob.name = ob.data.name = name
    return ob


def parent(child, base):
    child.parent = base
    child.location -= base.location


def rider(zip_file, module, name, seat, height):
    body, head, neck = module.build(zip_file)
    seat = Vector(seat)
    for ob in body + head:
        ob.data.transform(Matrix.Translation(seat) @ Matrix.Scale(height, 4))
    if name == 'Woody':
        # A mão que acena já é uma ilha separada. O pulso fica escondido pelo punho.
        hands = next(o for o in body if o.name.endswith('woodyskin_d_high'))
        wave = hands.copy()
        wave.data = hands.data.copy()
        bpy.context.collection.objects.link(wave)
        for obj, side in [(wave,1),(hands,-1)]:
            bm = bmesh.new()
            bm.from_mesh(obj.data)
            bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.x*side>0], context='VERTS')
            bm.to_mesh(obj.data)
            bm.free()
        wrist = seat + height*Vector((-.372,.11,.672))
        hand = merge([wave], 'Aceno', wrist)
    torso = merge(body, name, seat)
    if name == 'Woody':
        parent(hand,torso)
    face = merge(head, name + '_Cabeca', seat + height * neck)
    parent(face, torso)
    return torso


def engines(base, lateral, back, height, scale):
    # Mesmo centro para os anéis que aparecem no modelo e para os dois efeitos no jogo.
    paint = material('Paint_Boost', (.13, .34, .89), metal=.45)
    rim = material('Liga', (.48, .54, .61), metal=.85, rough=.3)
    barrel = material('Grafite', (.047, .055, .079), metal=.52)
    hole = material('Saida', (.006, .009, .012))
    objs = []
    for side, suffix in [(-1, 'Left'), (1, 'Right')]:
        center = Vector((lateral*side, back, height))
        jet = bpy.data.objects.new('ToyJet'+suffix, None)
        bpy.context.collection.objects.link(jet)
        jet.location = center
        parent(jet, base)
        # Seção das pequenas turbinas, do aro traseiro à fixação.
        profile = [(0, .030, rim), (.009, .032, barrel), (.023, .033, paint),
                   (.060, .036, paint), (.091, .035, rim), (.100, .034, barrel),
                   (.117, .027, barrel), (.127, .007, barrel)]
        for (y, r, mat), (end, r2, _) in zip(profile, profile[1:]):
            loc = center + Vector((0, (y+end)*scale*.5, 0))
            bpy.ops.mesh.primitive_cone_add(vertices=20, radius1=r*scale, radius2=r2*scale,
                depth=(end-y)*scale, location=loc, rotation=(-math.pi/2, 0, 0), end_fill_type='NOTHING')
            ob = bpy.context.object
            ob.data.materials.append(mat)
            for poly in ob.data.polygons:
                poly.use_smooth = True
            objs.append(ob)
        for radius, off, mat in [(.030, .0, rim), (.023, -.0007, hole)]:
            bpy.ops.mesh.primitive_cylinder_add(vertices=20, radius=radius*scale, depth=.001,
                location=center+Vector((0,off,0)), rotation=(-math.pi/2,0,0))
            ob = bpy.context.object
            ob.data.materials.append(mat)
            objs.append(ob)
    parent(merge(objs, 'Turbinas', (0,back,height)), base)


def rod(a, b, radius, mat):
    start, end = Vector(a), Vector(b)
    direction = end - start
    bpy.ops.mesh.primitive_cylinder_add(vertices=16, radius=radius, depth=direction.length,
        location=(start+end)*.5, rotation=direction.to_track_quat('Z','Y').to_euler())
    ob = bpy.context.object
    ob.data.materials.append(mat)
    for p in ob.data.polygons:
        p.use_smooth = len(p.vertices) == 4
    return ob


def pad(center, radii, mat):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=10, location=center)
    ob = bpy.context.object
    ob.data.transform(Matrix.Diagonal((*radii, 1)))
    ob.data.materials.append(mat)
    for p in ob.data.polygons:
        p.use_smooth = True
    return ob


def rc(src, folder):
    unpack(src/'rc-toy-story.zip', folder, ['toystory2.blend', 'textures/rcts.png'])
    # Leia somente as malhas do arquivo antigo, sem carregar a cena ou executar scripts.
    with bpy.data.libraries.load(str(folder/'toystory2.blend'), link=False) as (source, target):
        target.objects = [x for x in source.objects if x not in ('CoM',)]
    meshes = [ob for ob in target.objects if ob and ob.type == 'MESH']
    for ob in meshes:
        bpy.context.collection.objects.link(ob)
    bpy.context.view_layer.update()
    paint = material('RC', (1,1,1), folder/'rcts.png')
    wheels = ['WheelFL','WheelFR','WheelBL','WheelBR']
    originals = {ob.name:ob.matrix_world.copy() for ob in meshes}
    for ob in meshes:
        original = originals[ob.name]
        if ob.data.users > 1:
            ob.data = ob.data.copy()
        ob.parent = None
        ob.matrix_world = Matrix.Identity(4)
        ob.data.transform(original)
        ob.data.materials.clear()
        ob.data.materials.append(paint)
        for v in ob.data.vertices:
            x,y,z = v.co
            h = (z+1.458)*.0821
            if ob.name == 'BODY':
                h = .145+(h-.145)*.83
            v.co = (x*.098, y*.0821, h)
        if ob.name.startswith('WHEEL'):
            points = np.array([v.co for v in ob.data.vertices])
            center = (points.min(0)+points.max(0))*.5
            merge([ob], wheels[int(ob.name[-1])], center)
    base = merge([bpy.data.objects['BODY']], 'RC', (0,0,0))
    # Apoie a antena junto ao aerofólio, longe da mochila e do ombro.
    for k in ['AERIAL','AERIAL_T']:
        bpy.data.objects.remove(bpy.data.objects[k],do_unlink=True)
    blue = material('AzulRC',(.019,.028,.51), rough=.38)
    rubber = material('Borracha',(.016,.018,.029))
    silver = material('Aluminio',(.65,.72,.78),metal=.5)
    red = material('Ponta',(.84,.014,.012))
    point = (.269,-.387,.418)
    aerial = [rod(point,(.269,-.387,.722),.007,silver),
              pad((.269,-.387,.722),(.018,.018,.028),red),
              pad(point,(.026,.026,.039),rubber)]
    parent(merge(aerial, 'Antena', point), base)
    # Guidão ao alcance das duas luvas.
    handle = [rod((0,.166,.249),(0,.155,.438),.013,silver),
              rod((-.199,.155,.438),(.199,.155,.438),.012,blue),
              pad((0,.155,.438),(.029,.024,.025),blue)]
    for sign in [-1,1]:
        handle.append(rod((sign*.114,.155,.438),(sign*.207,.155,.438),.016,rubber))
    bar = merge(handle, 'Guidao', (0,.155,.438))
    engines(base, .108, -.477, .197, 1.)
    pilot = rider(src/'buzz-lightyear-toy-story.zip', pose_buzz, 'Buzz', (0,-.078,.350), .433)
    parent(bar, pilot)


def rex(src, folder):
    unpack(src/'disney-infinity-rex-toy-story.zip', folder,
           ['Rex/Rex.obj','Rex/Rex.mtl','textures/Tex_0036_3.png','textures/Tex_0040_3.png'])
    mtl = folder/'Rex.mtl'
    mtl.write_text(''.join(line.replace('maps\\','') for line in mtl.read_text().splitlines(True) if 'map_Ka' not in line))
    bpy.ops.wm.obj_import(filepath=str(folder/'Rex.obj'))
    ob = bpy.data.objects['Rex']
    ob.data.transform(Matrix.Rotation(math.pi,4,'Z') @ ob.matrix_world)
    ob.matrix_world = Matrix.Identity(4)
    ob.data.materials.clear()
    for label, filename in [('Escamas','Tex_0036_3.png'),('Olhos','Tex_0040_3.png')]:
        ob.data.materials.append(material(label,(1,1,1),folder/filename,rough=.59))
    # O pescoço do Rex original é vertical. Incline-o para correr, abrindo espaço para a sela.
    for v in ob.data.vertices:
        x,y,z = v.co
        u = min(1.,max(0.,(z-78)/58))*min(1.,max(0.,(y+30)/30))
        angle = math.radians(-28)*u*u*(3-2*u)
        q = Vector((0,16,80))
        p = q + Matrix.Rotation(angle,3,'X') @ (v.co-q)
        # Preserve o olhar para a frente quando o pescoço se inclina.
        q2 = q + Matrix.Rotation(math.radians(-28),3,'X') @ Vector((0,10,42))
        head = min(1., max(0., (z-104.)/28.))*min(1.,max(0.,(y+18.)/20.))
        p = q2 + Matrix.Rotation(math.radians(28)*head*head*(3-2*head),3,'X') @ (p-q2)
        advance = .044 if 1249 <= v.index < 1895 else 0.
        v.co = (p.x*.00555,p.y*.00444+advance,p.z*.00355)
    # O OBJ preserva os índices das ilhas de cada membro.
    groups = [('PeL',1249,1572),('PeR',1572,1895),('BracoR',1895,2166),('BracoL',3240,3511)]
    for face in ob.data.polygons:
        face.material_index = int(face.vertices[0] >= 3511)
        face.use_smooth = True
    ob.data.update()
    limbs = []
    for label, start, end in groups + [('Rex',0,0)]:
        part = ob.copy()
        part.data = ob.data.copy()
        bpy.context.collection.objects.link(part)
        bm = bmesh.new()
        bm.from_mesh(part.data)
        def keep(i):
            if start:
                return start <= i < end
            return not any(a <= i < b for _,a,b in groups)
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not keep(v.index)],context='VERTS')
        bm.to_mesh(part.data)
        bm.free()
        sign = -1 if label.endswith('L') else 1
        if label.startswith('Pe'):
            origin = (.211*sign,-.002,.234)
        elif label.startswith('Braco'):
            origin = (.125*sign,.142,.348)
        else:
            origin = (0,-.044,.25)
        part = merge([part], label, origin)
        limbs.append(part)
    bpy.data.objects.remove(ob, do_unlink=True)
    base = limbs.pop()
    base.name = 'Rex'
    for part in limbs:
        parent(part,base)
    leather = material('Couro',(.17,.049,.012),rough=.71)
    trim = material('Caramelo',(.47,.169,.039),rough=.65)
    saddle = [pad((0,-.162,.326),(.165,.116,.041),leather),
              pad((0,-.168,.342),(.154,.113,.033),trim),
              pad((0,-.252,.354),(.135,.036,.055),leather)]
    for sign in [-1,1]:
        saddle.append(rod((.102*sign,-.225,.353),(.193*sign,-.268,.328),.029,leather))
    saddle.extend([rod((.118,-.111,.346),(.130,.050,.385),.009,leather),
                   rod((.130,.050,.385),(.090,.168,.427),.009,leather)])
    parent(merge(saddle,'Sela',(0,-.10,.35)),base)
    engines(base, .182, -.370, .342, 1.07)
    cowboy = rider(src/'woody-toy-story.zip', pose_woody, 'Woody', (0,-.163,.348), .441)
    parent(cowboy,base)


def motion(output):
    """Acrescente trilhas de transformação locais. A física controla as rodas do RC."""
    data = output.read_bytes()
    size = struct.unpack_from('<I',data,12)[0]
    doc = json.loads(data[20:20+size])
    buf = bytearray(data[28+size:28+size+doc['buffers'][0]['byteLength']])
    nodes = {ob['name']: i for i,ob in enumerate(doc['nodes'])}
    doc['animations'] = []

    def accessor(values, kind):
        arr = np.asarray(values,dtype='<f4')
        buf.extend(b'\0'*(-len(buf)%4))
        view = {'buffer':0,'byteOffset':len(buf),'byteLength':arr.nbytes}
        item = {'bufferView':len(doc['bufferViews']),'componentType':5126,'count':len(values),'type':kind}
        if kind == 'SCALAR':
            item.update(min=[float(arr.min())],max=[float(arr.max())])
        buf.extend(arr.tobytes())
        doc['bufferViews'].append(view)
        doc['accessors'].append(item)
        return len(doc['accessors'])-1

    def angles(pitch, yaw, roll):
        return (Quaternion((0,1,0),math.radians(yaw)) @ Quaternion((0,0,1),math.radians(roll))
                @ Quaternion((1,0,0),math.radians(pitch)))

    def rest(node):
        return Vector(doc['nodes'][nodes[node]]['translation'])

    soles = {}
    if 'Rex' in nodes:
        for side in ['L','R']:
            soles[side] = [Vector((v.co.x,v.co.z,-v.co.y)) for v in bpy.data.objects['Pe'+side].data.vertices if v.co.z<-.095]
    s, c = math.sin, math.cos
    for clip, count in [('Idle',138),('Drive',60),('Jump',40)]:
        timeline = accessor([i/30 for i in range(count+1)],'SCALAR')
        channels, samplers = [], []
        doc['animations'].append({'name':clip,'channels':channels,'samplers':samplers})
        tracks = {}

        def transform(node, q, pos=None):
            tracks.setdefault((node,'rotation'),[]).append((q.x,q.y,q.z,q.w))
            if pos is not None:
                tracks.setdefault((node,'translation'),[]).append(tuple(pos))

        for i in range(count+1):
            t = math.tau*i/count
            hop = s(t*.5)**2
            push = s(t)*(.65+.35*hop)
            glance = s(t)**3
            if 'Buzz' in nodes:
                if clip == 'Idle':
                    body = angles(.86*s(2*t), .95*glance, -.45*s(t))
                    face = angles(2.1*s(t*2), 18*glance, 2.3*s(t))
                    aerial = angles(1.8*s(t*2), 0, 1.6*s(3*t))
                elif clip == 'Drive':
                    body = angles(-3.2+.94*s(8*t), 1.8*s(t), 2*s(2*t))
                    face = angles(3+2.7*s(8*t-.85), 9*s(t), -2.4*s(2*t))
                    aerial = angles(13+5*s(8*t), 0, 4*s(5*t))
                else:
                    body = angles(-7*push, 0, -2.5*hop)
                    face = angles(13*push, 5*s(t*2), 4*hop)
                    aerial = angles(25*push+4*s(3*t), 0, 7*hop)
                transform('Buzz',body)
                transform('Buzz_Cabeca',face)
                transform('Antena',aerial)
                continue

            # O Rex oscila em torno do quadril. Os pés ficam apoiados durante a passada
            # e alternam a fase de avanço no ar. O cavaleiro acompanha a sela.
            phase = t*4
            if clip == 'Idle':
                lift = .003*(1-c(2*t))
                turn = angles(1.65*s(2*t), 4.8*glance, .83*s(t))
                torso = angles(-1.1*s(2*t), -2*glance, 1.2*s(t))
                face = angles(2.4*s(t*2), 16*glance, 4*s(t))
                wrist = angles(1.7*s(t*4), 0, 16*s(t*6)*(.5+.5*c(t*2)))
            elif clip == 'Drive':
                lift = .012*(1-c(2*phase))
                turn = angles(-3.2+2.7*s(phase*2), 3.5*s(phase), 2.2*c(phase))
                torso = angles(-1.5+2.2*s(phase*2-.8), -2.8*s(phase), -2.7*c(phase))
                face = angles(6+3*s(2*phase-1.4), 7*s(t), -2.5*s(phase))
                wrist = angles(7*s(phase), 0, 9*s(phase+.9))
            else:
                lift = .024*hop
                turn = angles(15*push, 3*hop, 2.5*s(t))
                torso = angles(-10*push, -6*hop, -4*s(t))
                face = angles(-5*push, 7*hop, 2*s(t))
                wrist = angles(9*s(2*t), 0, 19*s(3*t)*hop)
            transform('Rex',turn,rest('Rex')+Vector((0,lift,0)))
            transform('Woody',torso)
            transform('Woody_Cabeca',face)
            transform('Aceno',wrist)
            for label, sign in [('L',-1),('R',1)]:
                foot = 'Pe'+label
                origin = rest(foot)
                pos = origin.copy()
                air = 0.
                if clip == 'Drive':
                    stride = phase + (math.pi if sign<0 else 0.)
                    air = max(0.,s(stride))
                    pitch = -12*c(stride)
                    angle = angles(pitch, 0, 0)
                    pos.z += .025*c(stride)
                    arm = 22*c(stride)
                elif clip == 'Jump':
                    angle = angles(26*sign*hop+9*push, 0, -5*hop*sign)
                    pos.y += .040*hop
                    arm = 38*hop+10*push*sign
                else:
                    angle = angles(0,0,0)
                    arm = 5*s(2*t+.8*sign)
                # Compense a inclinação do corpo para o pé de apoio não afundar.
                if clip != 'Jump':
                    ground = min((angle @ v).y for v in soles[label])
                    pos.y = .051*air-ground-rest('Rex').y-lift
                    pos = turn.inverted() @ pos
                    angle = turn.inverted() @ angle
                transform(foot, angle, pos)
                transform('Braco'+label, angles(arm,0,sign*2*s(t)), None)

        for (node, path), values in tracks.items():
            kind = 'VEC4' if path == 'rotation' else 'VEC3'
            channels.append({'sampler':len(samplers),'target':{'node':nodes[node],'path':path}})
            samplers.append({'input':timeline,'output':accessor(values,kind),'interpolation':'LINEAR'})

    doc['buffers'][0]['byteLength'] = len(buf)
    js = json.dumps(doc,separators=(',',':')).encode('utf-8')
    js += b' '*(-len(js)%4)
    buf.extend(b'\0'*(-len(buf)%4))
    output.write_bytes(struct.pack('<4sII', b'glTF', 2, 28+len(js)+len(buf)) +
                       struct.pack('<I4s',len(js),b'JSON') + js + struct.pack('<I4s',len(buf),b'BIN\0') + buf)


def export(src, out, kind):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    with TemporaryDirectory(prefix='brinquedos-') as tmp:
        kind(src, Path(tmp))
        bpy.context.view_layer.update()
        bpy.ops.export_scene.gltf(filepath=str(out), export_format='GLB', export_animations=False,
            export_yup=True, export_lights=False, export_cameras=False,
            export_image_format='AUTO')
        motion(out)


if __name__ == '__main__':
    src, out = [Path(s).resolve() for s in sys.argv[sys.argv.index('--')+1:]]
    if not (src / 'rc-toy-story.zip').is_file() and (src / 'tools/originais').is_dir():
        src = src / 'tools/originais'
    export(src, out/'buzz_rc.glb', rc)
    export(src, out/'woody_rex.glb', rex)
