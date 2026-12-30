"""Monta o CJ no carro de troncos e grava rodas, piloto animado e volante.

blender -b --factory-startup --disable-autoexec -P tools/skins/prepare_cj.py -- char-a-tronc.zip cj-animated-gta-character-rigged-game-ready.zip cj_tronco.glb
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

# Blender: +Y é a frente, Z é a altura. Comprimento do veículo = 2 unidades.
SCALE = 2 / 12.657
WIDTH = .319
DRIVER_SCALE = .0224
SEAT = Vector((0, -.302, .571))
HUB = Vector((0, .133, .868))
AXIS = Vector((0, -.83, .558)).normalized()
NECK = SEAT + DRIVER_SCALE * Vector((0, -.32, 21.695))


def ease(a, b, x):
    u = max(0, min(1, (x - a) / (b - a)))
    return u * u * (3 - 2 * u)


def motion(clip, u):
    t = math.tau * u
    s = math.sin
    if clip == 'Idle':
        look = ease(.12,.23,u) - ease(.29,.44,u) - .7*(ease(.58,.69,u) - ease(.73,.86,u))
        return (.003*s(t*2), -.55*s(t*2), -.9*look, 1.75*s(t*2), 21*look, -4*look, 1.8*look)
    if clip == 'Drive':
        shake = s(6*t) + .35*s(9*t)
        turn = s(t) + .17*s(3*t)
        return (.006*shake, -1.2-.62*shake, -1.55*turn, 2*s(6*t-.57), 6.3*turn, -3.4*turn, 6.8*turn)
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


def wagon(source, temp):
    with ZipFile(source) as data:
        scene = temp / 'cart.blend'
        scene.write_bytes(data.read('source/Sketchfab_2018_06_17_10_59_15.blend'))
        (temp/'charabois.png').write_bytes(data.read('textures/charabois.png'))
    # Apenas a malha e o mapa de cor, sem executar scripts da cena.
    with bpy.data.libraries.load(str(scene), link=False) as (_, target):
        target.meshes = ['Circle.001']
    mesh = target.meshes[0]
    texture = bpy.data.images.load(str(temp/'charabois.png'))
    texture.scale(1536,1536)
    texture.pack()
    bark = material('Madeira', texture)
    wheels = {}
    pieces = {'Troncos':[]}
    # Os quatro aros e seus raios ficam em planos separados dos eixos.
    for face in mesh.polygons:
        xyz = [mesh.vertices[i].co for i in face.vertices]
        x, y, z = face.center
        if all(1.625 < abs(v.z) < 1.97 for v in xyz):
            key = ('WheelF' if x>0 else 'WheelB') + ('R' if z>0 else 'L')
            wheels[key] = Vector((math.copysign(1.797*WIDTH,z), math.copysign(3.061*SCALE,x), 1.5015*SCALE))
        else:
            key = 'Troncos'
        pieces.setdefault(key,[]).append(face)
    # Corrige a pequena diferença de altura entre as duas rodas da frente
    # e as de trás. Mantém os pés entre as toras e as laterais.
    points = []
    for v in mesh.vertices:
        x, y, z = v.co
        out = Vector((z*WIDTH, x*SCALE, y*SCALE))
        if abs(z)>1.59 or (abs(abs(x)-3.061)<.25 and y<1.79):
            out.z += math.copysign(.0352*SCALE,x)
        if abs(z)>1.97:
            out.x = math.copysign(.616+(abs(z)-1.97)*.04,z)
        if abs(x)<.13 and abs(z)>.87 and y>=1.759:
            out.y -= .263
        points.append(out)
    if len(wheels) != 4 or any(len(pieces[name]) != 144 for name in wheels):
        raise ValueError("A geometria das rodas não corresponde ao carro esperado")
    for name, faces in pieces.items():
        part(name, mesh, faces, points, wheels.get(name, Vector()), [bark])


def hardware():
    iron = material('Ferro', color=(.052,.045,.04), metal=.66, roughness=.42)
    brass = material('Latão', color=(.82,.44,.12), metal=.63, roughness=.31)
    team = material('FitaPaint', color=(.075,.17,.71), roughness=.41)
    def rod(a,b,r,m,n=12):
        d = b-a
        bpy.ops.mesh.primitive_cylinder_add(vertices=n, radius=r, depth=d.length, location=(a+b)*.5)
        ob = bpy.context.object
        ob.rotation_mode = 'QUATERNION'
        ob.rotation_quaternion = d.to_track_quat('Z','X')
        ob.data.materials.append(m)
        return ob

    def ring(center, axis, radius, tube, m):
        bpy.ops.mesh.primitive_torus_add(major_segments=28 if radius>.1 else 16,
                                        minor_segments=6 if radius>.1 else 5, major_radius=radius,
                                        minor_radius=tube,location=center)
        ob = bpy.context.object
        ob.rotation_mode = 'QUATERNION'
        ob.rotation_quaternion = Vector((0,0,1)).rotation_difference(axis)
        ob.data.materials.append(m)
        for f in ob.data.polygons:
            f.use_smooth = True
        return ob

    def group(items, name, center):
        bpy.ops.object.select_all(action='DESELECT')
        for obj in items:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = items[0]
        bpy.ops.object.join()
        bpy.context.scene.cursor.location = center
        bpy.ops.object.origin_set(type='ORIGIN_CURSOR')
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
        items[0].name = name
        items[0].data.name = name

    wheel = [ring(HUB, AXIS, .200, .018, iron)]
    for angle in [math.pi/6, 5*math.pi/6, -math.pi/2]:
        spoke = Quaternion(AXIS,-angle) @ Vector((.193,0,0))
        wheel.append(rod(HUB,HUB+spoke,.010,brass))
    wheel.append(rod(HUB-.033*AXIS,HUB+.034*AXIS,.041,team))
    wheel.append(rod(HUB+.034*AXIS,HUB+.040*AXIS,.028,brass))
    group(wheel, 'SteeringWheel', HUB)
    fixed = [rod(HUB-AXIS*.018,HUB-AXIS*.75,.028,iron)]
    fixed.append(rod(HUB-AXIS*.068,HUB-AXIS*.032,.040,brass))
    for sign in (-1,1):
        # Duas ponteiras metálicas logo abaixo das toras de trás.
        mouth = Vector((sign*.278,-.862,.197))
        front = Vector((0,1,0))
        fixed.append(rod(mouth+front*.021, mouth+front*.222,.060,iron,20))
        fixed.append(ring(mouth+front*.010,front,.054,.008,brass))
        fixed.append(rod(mouth+front*.015,mouth+front*.020,.051,iron,20))
        for y in (-.739,.738):
            start = Vector((sign*.069,y,.522))
            end = Vector((sign*.262,y,.381))
            fixed.append(rod(start,end,.016,team))
            fixed.append(rod(end,Vector((end.x,y,.26)),.016,team))
            fixed.append(rod(start,Vector((0,y,.532)),.016,team))
        for y in (-.484,.484):
            out = Vector((sign,0,0))
            key = ('WheelF' if y > 0 else 'WheelB') + ('R' if sign > 0 else 'L')
            tire = bpy.data.objects[key]
            hub = tire.location + out*.0238
            parts = [tire, rod(hub,hub+.088*out,.095,team,16),
                     ring(hub+.080*out,out,.091,.011,brass),
                     rod(hub+.088*out,hub+.102*out,.029,iron,10)]
            group(parts, key, tire.location.copy())
    group(fixed, 'Ferragens', Vector())


def pose(character):
    # A pose de repouso do GLB é um T. Os pivôs reais e pesos de skin da
    # malha original guiam a dobra do quadril, cotovelos e dedos no volante.
    arm = character.parent
    rest = arm.data.bones
    origin = arm.matrix_world @ rest['mixamorig:Hips'].head_local
    def to_game(v):
        p = v-origin
        return SEAT + Vector((-p.x,-p.y,p.z))*DRIVER_SCALE
    def joint(b):
        return to_game(arm.matrix_world @ b.head_local)
    def rotate(name, direction, child):
        b = rest['mixamorig:'+name]
        dest = rest['mixamorig:'+child]
        base = joint(b)
        end = joint(dest)
        rot = (end-base).rotation_difference(direction.normalized()).to_matrix().to_4x4()
        transforms[name] = Matrix.Translation(transforms[b.parent.name.split(':')[-1]] @ base) @ rot @ Matrix.Translation(-base)

    transforms = {b.name.split(':')[-1]:Matrix.Identity(4) for b in rest}
    for side, s in [('Left',-1),('Right',1)]:
        rotate(side+'UpLeg',Vector((s*.254,.334,.155)),side+'Leg')
        rotate(side+'Leg',Vector((s*.058,.221,-.282)),side+'Foot')
        # Pés avançados, apoiados na base do carro.
        rotate(side+'Foot',Vector((s*.012,.163,-.027)),side+'ToeBase')
        rotate(side+'Arm',Vector((s*.102,.181,-.114)),side+'ForeArm')
        rotate(side+'ForeArm',Vector((-s*.043,.265,.004)),side+'Hand')
        rotate(side+'Hand',Vector((-s*.003,.065,.018)),side+'HandIndex1')
        rotate(side+'HandIndex1',Vector((-s*.026,.024,.011)),side+'HandIndex2')
        rotate(side+'HandIndex2',Vector((-s*.025,-.013,-.011)),side+'HandIndex3')
    for b in rest:
        k = b.name.split(':')[-1]
        if b.parent and transforms[k] == Matrix.Identity(4):
            transforms[k] = transforms[b.parent.name.split(':')[-1]]
    offsets = [transforms[g.name.split(':')[-1]] for g in character.vertex_groups]
    points = []
    for v in character.data.vertices:
        p = to_game(character.matrix_world @ v.co)
        total = sum(w.weight for w in v.groups)
        dest = sum(((offsets[w.group] @ p) * w.weight for w in v.groups),Vector())/total if total else p
        points.append(dest)
    return points


def pilot(driver, temp):
    with ZipFile(driver) as pack:
        (temp/'cj.glb').write_bytes(pack.read('source/cj_final.glb'))
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(temp/'cj.glb'))
    objs = set(bpy.data.objects)-before
    cj = next(o for o in objs if o.type=='MESH' and o.parent and o.parent.type=='ARMATURE')
    cj.parent.animation_data_clear()
    for b in cj.parent.pose.bones:
        b.matrix_basis = Matrix.Identity(4)
    bpy.context.view_layer.update()
    mats = []
    for m in cj.data.materials:
        image = next(n.image for n in m.node_tree.nodes if n.type=='TEX_IMAGE')
        mats.append(material('CJ_'+m.name,image))
    part('CJ',cj.data,cj.data.polygons,pose(cj),Vector(),mats)
    for ob in objs:
        bpy.data.objects.remove(ob,do_unlink=True)


def rig(doc, buf, nodes, accessor):
    # Quatro juntas compartilham uma só malha. A transição suave pelo pescoço e
    # pelos cotovelos evita frestas quando o piloto olha para o lado ou pula.
    joints = []
    rest = []
    for name, origin in [('Base',Vector()), ('Tronco',SEAT), ('Cabeca',NECK), ('Luvas',HUB)]:
        name = 'CJ_'+name
        nodes[name] = len(doc['nodes'])
        pos = (origin.x, origin.z, -origin.y)
        joints.append(nodes[name])
        doc['nodes'].append({'name':name, 'translation':pos})
        matrix = np.eye(4)
        matrix[3,:3] = -np.array(pos)
        rest.append(matrix.ravel())
    doc['scenes'][0]['nodes'].extend(joints)
    doc['skins'] = [{'name':'Piloto','inverseBindMatrices':accessor(rest,'MAT4'),'joints':joints}]
    mesh_node = doc['nodes'][nodes['CJ']]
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
            head = ease(1.016,1.114,h)*(1-ease(.103,.190,abs(x))*(1-ease(1.08,1.15,h)))
            wrist = ease(-.1,.102,-z)*ease(.79,.835,h)
            body = ease(.615,.782,h)
            weights.append((1-body,body*(1-head)*(1-wrist),body*head*(1-wrist),body*wrist))
        attrs['JOINTS_0'] = accessor([(0,1,2,3)]*len(coords),'JOINTS')
        attrs['WEIGHTS_0'] = accessor(weights,'VEC4')


def main():
    source, driver, output = [Path(p).resolve() for p in sys.argv[sys.argv.index('--')+1:]]
    if output.suffix.lower() != '.glb':
        raise ValueError('Use .glb na saída')
    bpy.ops.wm.read_factory_settings(use_empty=True)
    with tempfile.TemporaryDirectory(prefix='CJ-') as tmp:
        temp = Path(tmp)
        wagon(source,temp)
        hardware()
        pilot(driver,temp)
        bpy.ops.export_scene.gltf(filepath=str(output), export_format='GLB',export_animations=False,
                                  export_yup=True,export_lights=False,export_cameras=False,
                                  export_image_format='JPEG',export_image_quality=92)
    animate(output,'CJ', AXIS,motion,rig)


if __name__=='__main__':
    main()
