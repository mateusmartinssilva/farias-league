"""Acopla o piloto de mario-obj.zip ao kart e exporta uma skin autocontida.

blender -b --factory-startup --disable-autoexec --python prepare_mario.py -- mario-obj.zip kart.blend mario_kart.glb
O jogo controla as quatro rodas. Os clipes movem o piloto e o volante.
"""
from pathlib import Path
import io
import math
import sys
import tempfile
import zipfile

import bpy
import numpy as np
from mathutils import Vector, Quaternion

MATERIALS = [
    ("Bone", "3b7d69bc"), ("Cabelo", "39b36443"), ("Luvas", "4c506d2f"),
    ("Olhos", "95852189"), ("Macacao", "bc4e9ae5"), ("Camisa", "96b71089"),
    ("Botas", "54faa61"), ("Rosto", "73e72eb1"),
]
SCALE = 0.15
SEAT = Vector((0, -0.158, 0.404))
HUB = Vector((-0.00174552, 0.1904435, 0.53224444))
NECK = Vector((0, -0.144, 0.725))
AXIS = Vector((0, -0.918034, 0.396502)).normalized()


def ease(a, b, x):
    t = max(0, min(1, (x-a)/(b-a)))
    return t*t*(3-2*t)


def pose(section, pt):
    # Coordenadas originais do OBJ: altura Y, frente +Z. No Blender a frente é +Y.
    raw_x, h, f = pt
    side = 1 if raw_x < 0 else -1
    x = abs(raw_x)
    base = Vector((-raw_x, f, h-2.0))*SCALE + SEAT
    if section in (0, 1, 3, 7) or (section == 6 and h > 4):
        return base
    if section == 6:
        # Inclinação do pé no pedal. A sola e a ponta acompanham o calcanhar.
        v = Vector((side*(x-0.54), f, h-0.40))*0.131
        return Vector((side*0.120, 0.224, 0.334)) + Quaternion((1,0,0), 0.79) @ v
    if section == 4 and h < 2.72:
        # Cada seção das pernas segue o quadril, o joelho e o tornozelo.
        u = ease(2.20, 1.22, h)
        k = ease(1.50, 0.86, h)
        y = 0.080 + (1.32-h)*0.176
        z = 0.449 + 0.032*(2.05-h) - max(0, 1.33-h)*0.16
        angle = 1.55 - 0.68*k
        v = f-0.01
        pos = Vector((side*(x*0.134+0.030*u+0.018*k), y+0.136*v*math.cos(angle), z+0.136*v*math.sin(angle)))
        # Transição arredondada na dobra da jardineira.
        blend = ease(2.60-0.31*f, 1.87-0.17*f, h)
        return base.lerp(pos, blend)
    if section == 5 and x > 0.66:
        # As mangas seguem os ombros, cotovelos e punhos. Curva em três dimensões.
        t = max(0.0, min(1.0, (x-0.83)/1.40))
        a = Vector((0.125, -0.146, 0.681))
        b = Vector((0.249, -0.004, 0.524))
        c = Vector((0.183, 0.156, 0.573))
        center = (1-t)**2*a + 2*t*(1-t)*b + t*t*c
        tangent = ((b-a)*(1-t)+(c-b)*t).normalized()
        up = Vector((0,0,1))
        lateral = tangent.cross(up).normalized()
        vertical = lateral.cross(tangent)
        r = 0.145 - 0.037*ease(0.72, 1.0, t)
        v = center + (h-3.887)*r*vertical - (f+0.045)*r*lateral
        v.x *= side
        return base.lerp(v, ease(0.66,1.24,x))
    if section == 2:
        # As luvas originais são abertas. Flexão progressiva nas falanges
        # em volta do aro, com o polegar voltado para dentro.
        t = x-2.79
        top = f+0.04
        ext = h-3.923
        grip = 0.113
        bend = max(t-0.19,0)
        ang = min(bend*3.55, 3.15)
        fore = min(t,0.19) + math.sin(ang)/3.55
        lateral = 0.185 + ext*grip*math.cos(ang) - grip*(1-math.cos(ang))/3.55
        if t > 0.19:
            fore += ext*math.sin(ang)
        lateral -= 0.044*ease(0.30,0.77,top)
        return Vector((side*lateral-0.002, 0.209 + fore*grip + 0.016*top, 0.584+top*grip+0.025*t))
    return base


def driver_obj(source, work):
    with zipfile.ZipFile(source) as pack:
        with zipfile.ZipFile(io.BytesIO(pack.read('source/Mario.zip'))) as model:
            text = model.read('Mario.obj').decode('utf-8')
        for name, code in MATERIALS:
            fn = '0x' + code + '.png'
            (work/fn).write_bytes(pack.read('textures/'+fn))
    materials = []
    for name,code in MATERIALS:
        m = bpy.data.materials.new('Mario_'+name)
        m.use_nodes = True
        nodes = m.node_tree.nodes
        shader = nodes.get('Principled BSDF')
        shader.inputs['Roughness'].default_value = 0.41 if name=='Olhos' else 0.7
        tex=nodes.new('ShaderNodeTexImage')
        tex.image=bpy.data.images.load(str(work/('0x'+code+'.png')))
        m.node_tree.links.new(tex.outputs['Color'],shader.inputs['Base Color'])
        materials.append(m)

    # Mantém as costuras UV, inclusive as ilhas em outros tiles da mesma textura.
    groups = {name: [] for name in ('Cabeca','Tronco','Luvas','Botas')}
    for sec in text.split('\no ')[1:]:
        lines = sec.splitlines()
        i=int(lines[0].split('_')[-1])
        v=[tuple(map(float,row.split()[1:4])) for row in lines if row.startswith('v ')]
        uv=[tuple(map(float,row.split()[1:3])) for row in lines if row.startswith('vt ')]
        vn=[tuple(map(float,row.split()[1:4])) for row in lines if row.startswith('vn ')]
        fs=np.asarray([[list(map(int,corner.split('/'))) for corner in row.split()[1:]] for row in lines if row.startswith('f ')])
        fs-=fs.min((0,1))
        pv=[pose(i,p) for p in v]
        for face in fs:
            name = ('Cabeca','Cabeca','Luvas','Cabeca','Tronco','Tronco','Botas','Cabeca')[i]
            if i==6 and v[face[0,0]][1]>4:
                name='Cabeca'
                idx=1
            else:
                idx=i
            records = []
            for vi,ti,ni in face:
                nx,ny,nz=vn[ni]
                n=Vector((-nx,nz,ny))
                if name=='Botas':
                    n=Quaternion((1,0,0),0.79) @ n
                u,w=uv[ti]
                records.append((pv[vi],(u-[2,1,5,7,3,4,6,0][idx],w+1),n))
            groups[name].append((idx,records))

    for name,faces in groups.items():
        origin={'Cabeca':NECK,'Tronco':SEAT,'Luvas':HUB,'Botas':SEAT}[name]
        vertices,triangles,texcoords,normals,matidx=[],[],[],[],[]
        lookup={}
        for mat,face in faces:
            tri=[]
            for pos,coord,n in face:
                key=tuple(round(axis,6) for axis in pos)
                if key not in lookup:
                    lookup[key]=len(vertices)
                    vertices.append(pos-origin)
                tri.append(lookup[key])
            if len(set(tri))<3:
                continue
            triangles.append(tri)
            matidx.append(mat)
            for _,coord,n in face:
                texcoords.append(coord)
                normals.append(n)
        mesh=bpy.data.meshes.new('Mario_'+name)
        mesh.from_pydata(vertices, [], triangles)
        mesh.update()
        layer=mesh.uv_layers.new(name='UVMap')
        layer.data.foreach_set('uv',np.asarray(texcoords,dtype=np.float32).ravel())
        slots=sorted(set(matidx))
        for idx in slots: mesh.materials.append(materials[idx])
        for poly,idx in zip(mesh.polygons,matidx):
            poly.use_smooth=True
            poly.material_index=slots.index(idx)
        if name in ('Cabeca','Botas'):mesh.normals_split_custom_set(normals)
        ob=bpy.data.objects.new('Mario_'+name,mesh)
        bpy.context.scene.collection.objects.link(ob)
        ob.location=origin


def motion(clip, u):
    """Fase 0..1. Deslocamento do quadril, tronco, olhar e correção do volante."""
    s = math.sin
    phase = math.tau*u
    if clip == "Idle":
        breathe = s(2*phase)
        glance = ease(.10,.20,u)-ease(.27,.40,u)-.72*(ease(.57,.65,u)-ease(.68,.81,u))
        return (.004*breathe, -.55*breathe, -.65*glance,
                1.7*breathe+.5*s(phase), 14*glance, -2*glance, 1.5*glance)
    if clip == "Drive":
        turn = s(phase) + .23*s(3*phase)
        road = s(6*phase)+.25*s(10*phase)
        return (.003*road, -1.55+.38*road, -1.0*turn,
                -3.8+.9*s(6*phase-.5), 4*turn, -2.5*turn, 3.5*turn)
    # Primeiro comprime no banco, depois levanta o olhar e amortece o retorno.
    takeoff = ease(0,.13,u)-ease(.13,.32,u)
    float_up = ease(.15,.36,u)-ease(.49,.81,u)
    settle = ease(.63,.81,u)-ease(.81,1,u)
    rise = float_up-.75*takeoff-.42*settle
    return (.011*rise, 1.8*rise, .6*float_up,
            9*rise, 0, 1.7*float_up, -.7*float_up)


def main():
    source, kart, output=[Path(a).resolve() for a in sys.argv[sys.argv.index('--')+1:]]
    bpy.ops.wm.open_mainfile(filepath=str(kart),load_ui=False,use_scripts=False)
    with tempfile.TemporaryDirectory(prefix="MarioKart-") as tmp:
        driver_obj(source,Path(tmp))
        bpy.ops.object.select_all(action='DESELECT')
        for ob in bpy.context.scene.objects:
            if ob.type=='MESH':
                ob.select_set(True)
                print('Part',ob.name,tuple(round(x,3) for x in ob.dimensions),tuple(round(x,3) for x in ob.location))
        bpy.ops.export_scene.gltf(filepath=str(output),export_format="GLB",use_selection=True,
                                  export_yup=True,export_animations=False,export_image_format="JPEG",
                                  export_image_quality=91,export_cameras=False,export_lights=False)
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from kart_clips import animate
    animate(output, "Mario", AXIS, motion)


if __name__=='__main__':
    main()
