"""Monta o carro com os dois rolos inteiros e o Fred dirigindo.

blender -b --factory-startup --disable-autoexec -P tools/skins/prepare_fred.py -- flinstones-car-v2.zip fred-flintstone.zip flintstones.glb
"""
import io
import math
from pathlib import Path
import sys
import tempfile
from zipfile import ZipFile

import bpy
from mathutils import Vector
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kart_clips import animate

# Os dois arquivos originais apontam para -Y. Trabalha na escala do carro
# até aplicar a orientação da garagem na criação das malhas.
CENTER = Vector((.014, 2.9051, .0149))
HUB = Vector((1.125, 1.445, 2.347))
AXIS = Vector((-.014, -.861, .508)).normalized()
SEAT = Vector((1.125, 3.234, 1.322))


def to_game(v):
    d = v-CENTER
    return Vector((-d.x,-d.y,d.z)) * .25872


def material(name, path=None, color=(1,1,1,1)):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Roughness'].default_value = .76
    shader.inputs['Base Color'].default_value = color
    if path:
        tex = mat.node_tree.nodes.new('ShaderNodeTexImage')
        tex.image = bpy.data.images.load(str(path))
        mat.node_tree.links.new(tex.outputs['Color'],shader.inputs['Base Color'])
    return mat


def pieces(obj):
    # Vértices nos limites UV podem estar repetidos no OBJ.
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


def assemble(obj, mats, pivots, mapping):
    mesh = obj.data
    coords, ids = pieces(obj)
    uv = mesh.uv_layers.active
    parts = {name:[] for name in pivots}
    for poly in mesh.polygons:
        name, mat, _ = mapping(ids[poly.vertices[0]],coords[poly.vertices[0]])
        parts[name].append((poly,mat))
    for name, faces in parts.items():
        lookup, points, loops, faces_new, normals = {}, [], [], [], []
        origin = to_game(pivots[name])
        for poly, _ in faces:
            face = []
            for j in poly.loop_indices:
                i = mesh.loops[j].vertex_index
                if i not in lookup:
                    lookup[i] = len(points)
                    p = mapping(ids[i],coords[i])[2]
                    points.append(to_game(p)-origin)
                face.append(lookup[i])
                loops.append(tuple(uv.data[j].uv))
                x,y,z = mesh.corner_normals[j].vector
                normals.append((-x,-y,z))
            faces_new.append(face)
        out = bpy.data.meshes.new(name)
        out.from_pydata(points,[],faces_new)
        out.update()
        layer = out.uv_layers.new(name='UVMap')
        layer.data.foreach_set('uv',np.array(loops,dtype=np.float32).ravel())
        slots = sorted(set(mat for _,mat in faces))
        for index in slots:
            out.materials.append(mats[index])
        for f,(_,mat) in zip(out.polygons,faces):
            f.use_smooth = True
            f.material_index = slots.index(mat)
        if name not in ['Fred_Luvas','Fred_PeE','Fred_PeD']:
            out.normals_split_custom_set(normals)
        model = bpy.data.objects.new(name,out)
        model.location = origin
        bpy.context.scene.collection.objects.link(model)
    bpy.data.objects.remove(obj,do_unlink=True)


def chassis(i, p):
    if i in (1,2):
        return ('RollerFront' if p.y<3 else 'RollerRear'), 0, p
    if i==3:
        return 'SteeringWheel', 0, p+Vector((0,.314,0))
    return 'Carro', int(i in (4,5,6,7)), p


def pose(i, p):
    x, y, z = p
    base = SEAT + Vector((x-.064,y-.054,z-.8))
    if i in (1,2):
        side = 1 if i==1 else -1
        t = min(1.,max(0.,(2.56-z)/1.28))
        a = Vector((.602,3.198,3.067))
        b = Vector((.971,2.409,2.126))
        c = Vector((.52,1.488,2.435))
        mid = a*(1-t)**2 + b*2*t*(1-t) + c*t*t
        tangent = ((b-a)*(1-t)+(c-b)*t).normalized()
        horizontal = Vector((1,0,0))
        vertical = horizontal.cross(tangent).normalized()
        local_x = tangent.cross(vertical).normalized()
        center_x = .694+.207*t if side>0 else .718+.173*t
        mid += (side*(x-.064)-center_x)*local_x + (y-.004)*vertical
        mid.x = SEAT.x+side*mid.x
        return 'Fred_Luvas',0,mid
    if i in (4,5):
        # Dobra da perna sob a barra da túnica, mantendo os pés entre os rolos.
        t = max(0.,min(1.,(1.19-z)/.77))
        base.y -= 1.155*t
        base.z -= .555*t
        return ('Fred_PeE' if i==4 else 'Fred_PeD'),0,base
    if i in (6,10,11,13):
        return 'Fred_Tronco',0,base
    return 'Fred_Cabeca',0,base


def motion(clip, u):
    s = math.sin
    p = u*math.tau
    if clip=='Idle':
        look = s(p)*(.5-.5*math.cos(2*p))
        return (.005*s(2*p), -.45*s(2*p), -.5*look, 1.55*s(2*p), 15*look, -3.4*look, 1.3*look)
    if clip=='Drive':
        return (.006*s(6*p), -1.3, -1.2*s(p), 1.8*s(6*p-.45), 6*s(p), -2*s(p), 3.6*s(p))
    jump = s(p*.5)*s(p*1.08-.67)
    return (.018*jump,1.4*jump,0,8*jump,0,2*jump,1.8*jump)


def feet(clip, frames, track, doc, nodes):
    # Passadas alternadas entre os rolos, com recolhimento dos pés no salto.
    for name, side in [('Fred_PeE',1),('Fred_PeD',-1)]:
        x,y,z = doc['nodes'][nodes[name]]['translation']
        keys = []
        for f in range(frames+1):
            u = f/frames
            step = side * math.sin(4*math.tau*u) if clip=='Drive' else 0.
            lift = .033*(1-side*math.cos(4*math.tau*u)) if clip=='Drive' else 0.
            if clip=='Jump':
                lift = .072*math.sin(math.pi*u)**2
            keys.append((x, y+lift, z+.067*step))
        track([name],'translation',keys)


def main():
    vehicle, fred, target = [Path(p).resolve() for p in sys.argv[sys.argv.index('--')+1:]]
    if target.suffix.lower() != '.glb':
        raise ValueError('Use a extensão .glb')
    with tempfile.TemporaryDirectory(prefix='Fred-') as temp:
        work = Path(temp)
        with ZipFile(vehicle) as pack:
            (work/'Carro.fbx').write_bytes(pack.read('source/Carro_v2.fbx'))
            (work/'Carro.png').write_bytes(pack.read('textures/Carro_Albedo.png'))
        with ZipFile(fred) as pack:
            with ZipFile(io.BytesIO(pack.read('source/PC Computer - Roblox - Fred Flintstone.zip'))) as data:
                for name in ['FredFlintstone.obj','FredFlintstone.mtl','Handle1Tex.png']:
                    (work/name).write_bytes(data.read('Fred Flintstone/'+name))
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.wm.fbx_import(filepath=str(work/'Carro.fbx'))
        bpy.context.view_layer.update()
        car = bpy.data.objects['Carro_Low.001']
        pivots = {'Carro':CENTER,'RollerFront':Vector((.0386,.0245,1.0149)),
                  'RollerRear':Vector((.0386,5.7703,1.0149)), 'SteeringWheel':HUB}
        assemble(car,[material('PedraMadeira',work/'Carro.png'),material('CordaPaint',color=(.12,.38,.95,1))],
                 pivots,chassis)
        # A coluna prolonga a peça de madeira até o painel.
        bpy.ops.mesh.primitive_cylinder_add(vertices=12, radius=.028, depth=.208,
                                           location=to_game(HUB)-AXIS*.14)
        shaft = bpy.context.object
        shaft.name = 'Coluna'
        shaft.rotation_mode = 'QUATERNION'
        shaft.rotation_quaternion = Vector((0,0,1)).rotation_difference(AXIS)
        shaft.data.materials.append(material('Cedro',color=(.17,.054,.029,1)))
        bpy.ops.wm.obj_import(filepath=str(work/'FredFlintstone.obj'))
        bpy.context.view_layer.update()
        pivots = {'Fred_Cabeca':Vector((1.125,3.18,3.18)), 'Fred_Tronco':SEAT, 'Fred_Luvas':HUB,
                  'Fred_PeE':Vector((.76,2.68,1.30)), 'Fred_PeD':Vector((1.49,2.68,1.30))}
        assemble(bpy.data.objects['Handle1'],[material('Fred',work/'Handle1Tex.png')],pivots,pose)
        bpy.ops.export_scene.gltf(filepath=str(target), export_format='GLB',export_animations=False,
                                  export_image_format='JPEG',export_image_quality=94,
                                  export_yup=True,export_lights=False,export_cameras=False)
    animate(target,"Fred",AXIS,motion,extra_tracks=feet)


if __name__ == '__main__':
    main()
