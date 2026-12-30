"""Monta o Shrek sobre a Vespa Kart com guidão, animações e três rodas.

blender -b --factory-startup --disable-autoexec -P tools/skins/prepare_shrek.py -- vespa-kart.zip shrek-dreamworks-all-star-kart-racing.zip shrek_vespa.glb
"""
import math
from pathlib import Path
import sys
import tempfile
from zipfile import ZipFile

import bpy
from mathutils import Vector, Matrix, Quaternion
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kart_clips import animate

# A Vespa e o piloto do usuário olham para -Y. Montagem com +Y como frente
# para a conversão final para o sistema de coordenadas do glTF.
DRIVER_SCALE = .687
SEAT = Vector((0, .12, .353))
HUB = Vector((0, .420, .595))
AXIS = Vector((0, -.23, .974)).normalized()
NECK = SEAT + DRIVER_SCALE * Vector((0, .136, .968))


def ease(a, b, x):
    u = max(0, min(1, (x - a) / (b - a)))
    return u * u * (3 - 2 * u)


def motion(clip, u):
    t = math.tau * u
    s = math.sin
    if clip == 'Idle':
        look = ease(.12,.23,u) - ease(.29,.44,u) - .7*(ease(.58,.69,u) - ease(.73,.86,u))
        return (.003*s(t*2), -.55*s(t*2), -.9*look, 1.75*s(t*2), 14*look, -4*look, 1.8*look)
    if clip == 'Drive':
        shake = s(6*t) + .35*s(9*t)
        turn = s(t) + .17*s(3*t)
        return (.006*shake, -1.2-.62*shake, -1.55*turn, 2*s(6*t-.57), 6.3*turn, -3.4*turn, 4.3*turn)
    up = ease(.12,.34,u) - ease(.52,.8,u)
    hop = up - .65*(ease(0,.12,u) - ease(.12,.32,u)) - .35*(ease(.65,.83,u) - ease(.83,1,u))
    return (.014*hop, 2.6*hop, -1.25*up, 9*hop, 2*up, -3*up, 2*hop)


def material(name, image=None, color=(1,1,1), roughness=.65, metal=0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    node = m.node_tree.nodes.get('Principled BSDF')
    node.inputs['Base Color'].default_value = (*color,1)
    node.inputs['Roughness'].default_value = roughness
    node.inputs['Metallic'].default_value = metal
    if image:
        tex = m.node_tree.nodes.new('ShaderNodeTexImage')
        tex.image = image
        m.node_tree.links.new(tex.outputs['Color'], node.inputs['Base Color'])
    return m


def part(name, mesh, polygons, points, pivot, mats):
    lookup, verts, faces, uvs = {}, [], [], []
    for poly in polygons:
        face = []
        for li in poly.loop_indices:
            i = mesh.loops[li].vertex_index
            if i not in lookup:
                lookup[i] = len(verts)
                verts.append(points[i] - pivot)
            face.append(lookup[i])
            uvs.append(mesh.uv_layers.active.data[li].uv[:])
        faces.append(face)
    data = bpy.data.meshes.new(name)
    data.from_pydata(verts, [], faces)
    data.update()
    for m in mats:
        data.materials.append(m)
    for dst, src in zip(data.polygons, polygons):
        dst.material_index = src.material_index
        dst.use_smooth = True
    layer = data.uv_layers.new(name='UVMap')
    layer.data.foreach_set('uv', np.array(uvs, dtype=np.float32).ravel())
    ob = bpy.data.objects.new(name, data)
    ob.location = pivot
    bpy.context.scene.collection.objects.link(ob)
    return ob


def pieces(obj):
    coords = [obj.matrix_world @ v.co for v in obj.data.vertices]
    keys = [tuple(round(x,5) for x in co) for co in coords]
    graph = {k:set() for k in keys}
    for edge in obj.data.edges:
        a,b = [keys[i] for i in edge.vertices]
        graph[a].add(b)
        graph[b].add(a)
    done, groups = set(), []
    for key in graph:
        if key in done:
            continue
        done.add(key)
        group = [key]
        for k in group:
            for n in graph[k]-done:
                done.add(n)
                group.append(n)
        groups.append(group)
    groups.sort(key=len,reverse=True)
    indices = {k:i for i,group in enumerate(groups) for k in group}
    return coords, [indices[k] for k in keys]


def cart(temp):
    before = set(bpy.data.objects)
    bpy.ops.wm.fbx_import(filepath=str(temp / 'SM_VespaKart.fbx'))
    bpy.context.view_layer.update()
    obj = next(o for o in set(bpy.data.objects)-before if o.type=='MESH')
    mesh = obj.data
    points, ids = pieces(obj)
    mapped = {}
    for i in (10,12,21):
        mapped[i] = 'WheelFR'
    for i in (11,13,22):
        mapped[i] = 'WheelFL'
    for i in (4,14,23):
        mapped[i] = 'WheelBL'
    for i in (16,19,20,41,42,50,60,61):
        mapped[i] = 'SteeringWheel'
    pivots = {'WheelBL':Vector((0,-.50,.2837)),
              'WheelFR':Vector((.576,.729,.1343)), 'WheelFL':Vector((-.576,.729,.1343)),
              'Vespa':Vector(), 'SteeringWheel':HUB}
    # A frente larga acomoda o piloto. Mantenha os diâmetros originais
    # das três rodas, com os raios e as calotas nos eixos corretos.
    out = []
    for p, i in zip(points,ids):
        x,y,z = p
        name = mapped.get(i,'Vespa')
        sign = 1 if x>0 else -1
        if name == 'WheelBL':
            v = Vector((-x, .4985-y,z))
        elif name.startswith('WheelF'):
            v = Vector((-x-sign*.1751,.1425-y,z))
        else:
            # O banco e o tanque se aproximam sem deformar as rodas.
            Y = .27 - y
            if y>.34:
                Y += min(.2285, (y-.34)*.62)
            if y<-.23:
                Y -= min(.1275, (-y-.23)*.38)
            X = -x*1.15
            if i in (32,33):
                X -= sign*ease(.229,.328,abs(x))*.119
            v = Vector((X,Y,z))
        out.append(v)
    tex = bpy.data.images.load(str(temp/'M_VespaKart_albedo.jpg'),check_existing=True)
    tex.scale(1536,1536)
    tex.pack()
    body = material('Vespa',tex,roughness=.42, metal=.14)
    lamps = material('Farol',color=(1,.9,.66),roughness=.18)
    parts = {k:[] for k in pivots}
    for f in mesh.polygons:
        parts[mapped.get(ids[f.vertices[0]],'Vespa')].append(f)
    for name, polygons in parts.items():
        part(name,mesh,polygons,out,pivots[name],[body,lamps])
    bpy.data.objects.remove(obj,do_unlink=True)


def pose(character):
    # A pose original em T cede lugar a uma posição sentada.
    # Mantém a distribuição dos pesos originais e os pivôs das articulações.
    arm = character.parent
    rest = arm.data.bones
    origin = arm.matrix_world @ rest['pelvis'].head_local
    def to_game(v):
        p = v-origin
        return SEAT + Vector((-p.x,-p.y,p.z))*DRIVER_SCALE
    def joint(b):
        return to_game(arm.matrix_world @ b.head_local)
    def rotate(name, direction, child, twist=0):
        b = rest[name]
        base = joint(b)
        end = joint(rest[child])
        r = Quaternion(direction.normalized(),math.radians(twist)) @ (end-base).rotation_difference(direction.normalized())
        transforms[name] = Matrix.Translation(transforms[b.parent.name] @ base) @ r.to_matrix().to_4x4() @ Matrix.Translation(-base)

    transforms = {b.name:Matrix.Identity(4) for b in rest}
    for side, s in [('_l',-1),('_r',1)]:
        rotate('thigh'+side,Vector((s*.115,.226,-.032)),'calf'+side)
        rotate('calf'+side,Vector((s*.029,.12,-.173)),'foot'+side)
        rotate('foot'+side,Vector((s*.017,.15,-.078)),'ball'+side)
        rotate('upperarm'+side,Vector((s*.196,.009,-.213)),'lowerarm'+side)
        rotate('lowerarm'+side,Vector((-s*.131,.201,-.035)),'hand'+side)
        rotate('hand'+side,Vector((-s*.035,.153,-.012)),'middle_01'+side)
        for finger, lateral in [('index',-.014),('middle',0),('ring',.01),('pinky',.019)]:
            rotate(finger+'_01'+side, Vector((s*lateral,.018,-.04)),finger+'_02'+side)
            rotate(finger+'_02'+side, Vector((s*lateral,-.025,-.023)),finger+'_03'+side)
    for b in rest:
        if b.parent and transforms[b.name] == Matrix.Identity(4):
            transforms[b.name] = transforms[b.parent.name]
    offsets = [transforms.get(g.name,Matrix.Identity(4)) for g in character.vertex_groups]
    points = []
    for v in character.data.vertices:
        p = to_game(character.matrix_world @ v.co)
        total = sum(w.weight for w in v.groups)
        dest = sum(((offsets[w.group] @ p) * w.weight for w in v.groups),Vector()) / total if total else p
        points.append(dest)
    return points


def build(temp):
    bpy.ops.wm.open_mainfile(filepath=str(temp/'Shrek.blend'),load_ui=False,use_scripts=False)
    bpy.context.view_layer.update()
    body = bpy.data.objects['mesh0']
    image = bpy.data.images.load(str(temp/'T_Shrek.png'))
    image.scale(1024,1024)
    image.pack()
    shrek = material('Ogro',image,roughness=.69)
    arm = body.parent
    part('Shrek',body.data,body.data.polygons,pose(body),Vector(),[shrek])
    bpy.data.objects.remove(body,do_unlink=True)
    bpy.data.objects.remove(arm,do_unlink=True)
    cart(temp)
    bpy.context.view_layer.update()
    for obj in list(bpy.context.scene.objects):
        if obj.type != 'MESH':
            continue
        bpy.context.view_layer.objects.active = obj
        dec = obj.modifiers.new('Simplificar', 'DECIMATE')
        dec.ratio = .44 if obj.name == 'Shrek' else .33 if obj.name == 'Vespa' else .52
        dec.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=dec.name)


def rig(doc, buf, nodes, accessor):
    # Quatro juntas compartilham uma só malha. A transição suave pelo pescoço e
    # pelos cotovelos evita frestas quando o piloto olha para o lado ou pula.
    joints = []
    rest = []
    for name, origin in [('Base',Vector()), ('Tronco',SEAT), ('Cabeca',NECK), ('Luvas',HUB)]:
        name = 'Shrek_'+name
        nodes[name] = len(doc['nodes'])
        pos = (origin.x, origin.z, -origin.y)
        joints.append(nodes[name])
        doc['nodes'].append({'name':name, 'translation':pos})
        matrix = np.eye(4)
        matrix[3,:3] = -np.array(pos)
        rest.append(matrix.ravel())
    doc['scenes'][0]['nodes'].extend(joints)
    doc['skins'] = [{'name':'Piloto','inverseBindMatrices':accessor(rest,'MAT4'),'joints':joints}]
    mesh_node = doc['nodes'][nodes['Shrek']]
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
            head = ease(.986,1.072,h)*(1-ease(.128,.222,abs(x))*(1-ease(1.089,1.135,h)))
            wrist = ease(.196,.342,-z)*ease(.454,.576,h)*ease(.122,.218,abs(x))
            body = ease(.39,.558,h)
            weights.append((1-body,body*(1-head)*(1-wrist),body*head*(1-wrist),body*wrist))
        attrs['JOINTS_0'] = accessor([(0,1,2,3)]*len(coords),'JOINTS')
        attrs['WEIGHTS_0'] = accessor(weights,'VEC4')


def main():
    vehicle, driver, output = [Path(p).resolve() for p in sys.argv[sys.argv.index('--')+1:]]
    if output.suffix.lower() != '.glb':
        raise ValueError('Use .glb na saída')
    with tempfile.TemporaryDirectory(prefix='Vespa-') as folder:
        temp = Path(folder)
        for source, files in [(vehicle,['source/SM_VespaKart.fbx','textures/M_VespaKart_albedo.jpg']),
                              (driver,['source/Shrek.blend','textures/T_Shrek.png'])]:
            with ZipFile(source) as z:
                for name in files:
                    (temp / Path(name).name).write_bytes(z.read(name))
        build(temp)
        bpy.ops.export_scene.gltf(filepath=str(output), export_format='GLB',export_animations=False,
                                  export_yup=True,export_lights=False,export_cameras=False,
                                  export_image_format='JPEG',export_image_quality=92)
    animate(output,'Shrek', AXIS,motion,rig)


if __name__=='__main__':
    main()
