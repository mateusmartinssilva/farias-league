"""Converte o buggy e o motorista fornecidos pelo jogador em uma skin animada.

blender -b --factory-startup --disable-autoexec -t 3 -P tools/skins/prepare_leon.py -- buggy.zip leon.zip skins/leon_banana.glb
"""
import math
from pathlib import Path
import sys
import tempfile
from zipfile import ZipFile

import bpy
import bmesh
from mathutils import Vector, Matrix, Quaternion
import numpy as np

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from kart_clips import animate


HUB = Vector((0, .195, .195))
OLD_HUB = Vector((0, .168, .012))
AXIS = Vector((0, -.8660254, .5))
SEAT = Vector((0, -.055, .025))
NECK = SEAT + Vector((0, .023, .42))
UP = Vector((0, 0, 1))


def smooth(a, b, x):
    k = min(1., max(0., (x-a)/(b-a)))
    return k*k*(3-2*k)


def material(name, source=None, size=512, color=(1.,1.,1.), alpha=False):
    mat = bpy.data.materials.new('Buggy_'+name)
    mat.use_backface_culling = not alpha
    tree = mat.node_tree
    bsdf = tree.nodes.get('Principled BSDF')
    bsdf.inputs['Roughness'].default_value = .68
    bsdf.inputs['Base Color'].default_value = (*color,1.)
    if source:
        image = bpy.data.images.load(str(source))
        w,h = image.size
        image.scale(int(size*w/max(w,h)),int(size*h/max(w,h)))
        tex = tree.nodes.new('ShaderNodeTexImage')
        tex.image = image
        tree.links.new(tex.outputs['Color'],bsdf.inputs['Base Color'])
        if alpha:
            tree.links.new(tex.outputs['Alpha'],bsdf.inputs['Alpha'])
    return mat


def import_data(path, name, dest, wanted):
    with ZipFile(path) as archive:
        infile = dest/name
        infile.write_bytes(archive.read('source/'+name))
        for tex in wanted:
            (dest/tex).write_bytes(archive.read('textures/'+tex))
    before = set(bpy.context.scene.objects)
    bpy.ops.wm.fbx_import(filepath=str(infile))
    bpy.context.view_layer.update()
    return sorted(set(bpy.context.scene.objects)-before, key=lambda obj:obj.name)


def object_from(name, mesh, center=Vector()):
    mesh.transform(Matrix.Translation(-center))
    obj = bpy.data.objects.new(name,mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = center
    return obj


def select(objs):
    bpy.ops.object.select_all(action='DESELECT')
    for obj in objs:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]


def join(objs, name):
    select(objs)
    if len(objs)>1:
        bpy.ops.object.join()
    obj = objs[0]
    obj.name = name
    obj.data.name = name
    obj.data.validate()
    obj.data.update()
    return obj


def reduce(obj, triangles):
    select([obj])
    mesh = obj.data
    mesh.calc_loop_triangles()
    if triangles < len(mesh.loop_triangles):
        mod = obj.modifiers.new('Reduzir','DECIMATE')
        mod.ratio = triangles/len(mesh.loop_triangles)
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)
    for face in obj.data.polygons:
        face.use_smooth = True
    if obj.data.has_custom_normals:
        bpy.ops.mesh.customdata_custom_splitnormals_clear()


def set_material(mesh, mat):
    for attr in list(mesh.color_attributes):
        mesh.color_attributes.remove(attr)
    mesh.materials.clear()
    mesh.materials.append(mat)
    for p in mesh.polygons:
        p.material_index = 0
    uv = mesh.uv_layers.active
    if uv:
        for layer in list(mesh.uv_layers):
            if layer.name != uv.name:
                mesh.uv_layers.remove(layer)
        uv.name = 'UVMap'


def make_car(path, dest):
    names=['Exaust','Frame','Tire','Body','Pipes']
    textures=['Buggy_'+n+'_BaseMap.png' for n in names]
    obs=import_data(path,'SM_Buggy_.fbx',dest,textures)
    mats=[material('Paint',color=(.11,.22,.82))]+[material(n,dest/t,768 if n=='Body' else 512) for n,t in zip(names,textures)]
    # No arquivo, o buggy está girado em torno de Z e faltam uma mola e um amortecedor.
    rot=Matrix.Rotation(math.atan2(.84151,-.54024),4,'Z')
    src=bpy.data.objects['SM_Buggy_']
    mesh=src.data
    mesh.transform(rot@src.matrix_world)
    bm=bmesh.new()
    bm.from_mesh(mesh)
    bm.verts.ensure_lookup_table()
    # Identificar peças pela conectividade permite extrair as quatro rodas inteiras.
    islands=[]
    for v in bm.verts:
        if v.tag:
            continue
        island=[v]
        v.tag=True
        for item in island:
            for e in item.link_edges:
                neighbor=e.other_vert(item)
                if not neighbor.tag:
                    neighbor.tag=True
                    island.append(neighbor)
        islands.append(island)
    groups={}
    for island in islands:
        first=island[0]
        if not first.link_faces:
            continue
        mat=first.link_faces[0].material_index
        point=first.co
        key=mat
        if mat==3:
            key='Wheel'+('F' if point.y>0 else 'B')+('R' if point.x>0 else 'L')
        elif mat==2 and len(island) in (828,400):
            key='SteeringWheel'
        elif mat==1 and all(v.co.y>.5 for v in island):
            key='Suspension'
        elif mat==1 and len(island)>30000:
            key='Coils'
        groups.setdefault(key,[]).extend(v.index for v in island)
    bm.free()
    parts=[]
    for key,indices in groups.items():
        name=str(key)
        mat={'Suspension':1,'Coils':1,'SteeringWheel':2}.get(key,3 if name.startswith('Wheel') else key)
        budget={'Suspension':1300,'Coils':1700,'SteeringWheel':650,0:420,1:2750,2:1450,4:2900,5:1900}.get(key,1600)
        tmp=mesh.copy()
        bm=bmesh.new()
        bm.from_mesh(tmp)
        bm.verts.ensure_lookup_table()
        keep=set(indices)
        bmesh.ops.delete(bm,geom=[v for v in bm.verts if v.index not in keep],context='VERTS')
        bm.to_mesh(tmp)
        bm.free()
        center=Vector()
        if name.startswith('Wheel'):
            center=Vector((.716 if name.endswith('R') else -.716,.923 if name[5]=='F' else -.699,-.46014))
        if key=='SteeringWheel':
            center=HUB
            tmp.transform(Matrix.Translation(HUB)@Matrix.Scale(1.16,4)@Matrix.Translation(-OLD_HUB))
        set_material(tmp,mats[mat])
        obj=object_from(name,tmp,center)
        reduce(obj,budget)
        if not name.startswith('Wheel') and key!='SteeringWheel':
            parts.append(obj)
        if key=='Suspension':
            other=obj.data.copy()
            other.transform(Matrix.Diagonal(Vector((-1,1,1,1))))
            other.flip_normals()
            parts.append(object_from('SuspensionLeft',other))
        print('Kart',key,len(obj.data.polygons),flush=True)
    seat=bpy.data.objects['Seats']
    tmp=seat.data.copy()
    tmp.transform(rot@seat.matrix_world)
    set_material(tmp,material('Assento',color=(.026,.034,.054)))
    parts.append(object_from('Banco',tmp))
    reduce(parts[-1],1200)
    for obj in obs:
        bpy.data.objects.remove(obj,do_unlink=True)
    bpy.ops.mesh.primitive_cylinder_add(vertices=16,radius=.019,depth=(HUB-OLD_HUB).length,location=(HUB+OLD_HUB)*.5)
    shaft=bpy.context.object
    shaft.rotation_euler=(HUB-OLD_HUB).to_track_quat('Z','Y').to_euler()
    set_material(shaft.data,mats[0])
    parts.append(shaft)
    join(parts,'Buggy')

def along_arm(side, p):
    p=Vector((abs(p.x), -p.y, p.z))
    src=[Vector(v) for v in [(.181,0,1.429),(.393,.098,1.28),(.429,.326,1.154)]]
    dst=[Vector(v) for v in [(.141,-.023,.36),(.237,.033,.173),(.157,.146,.204)]]
    wrist=src[2]
    ends=dst[2]
    def segment(i):
        axis=src[i+1]-src[i]
        move=dst[i+1]-dst[i]
        t=(p-src[i]).dot(axis)/axis.length_squared
        r=axis.rotation_difference(move)
        return dst[i]+t*move+.74*(r@(p-src[i]-axis*t))
    upper=segment(0)
    lower=segment(1)
    first=smooth(.433,.596, p.x+.87*p.y)
    result=upper.lerp(lower,first)
    hand=ends+Quaternion((1,0,0),.53)@Quaternion((0,0,1),.28)@((p-wrist)*.758)
    # Os dedos em repouso estão estendidos no FBX. Fechar o arco a partir da
    # primeira falange conserva a palma e envolve a lateral do volante.
    h=hand.z-.192
    d=max(0.,hand.y-.205)
    arc=min(3.4,d/.022)
    hand.x-=.011*smooth(.147,.215,hand.y)
    if d>0:
        hand.y=.205+(.022+h-.024)*math.sin(arc)
        hand.z=.194+(.022+h-.024)*math.cos(arc)
    result=result.lerp(hand,smooth(.245,.334,p.y))
    result.x*=side
    return result


def transform_point(v,p,groups):
    side=-1 if p.x>0 else 1
    x,y,h=abs(p.x),-p.y,p.z
    # Escala e inclinação do tronco. Leve aumento de cabeça para manter a silhueta à distância.
    front=.036*smooth(.985,1.502,h)
    base=SEAT+.77*Vector((-p.x,y,h-.999))+Vector((0,front,0))
    if h>1.53:
        base+=.095*smooth(1.53,1.635,h)*Vector((-p.x,y-.028,h-1.56))
    if h<1.08 and x<.293:
        f=smooth(1.04,.88,h)
        thigh=smooth(.96,.5,h)
        calf=smooth(.55,.09,h)
        angle=2.03-.64*smooth(.85,.50,h)-1.09*smooth(.56,.26,h)
        base=base.lerp(Vector((side*(.745*x+.046*thigh),
                              -.037+.248*thigh+.19*calf+.60*y*math.cos(angle),
                              .009+.061*thigh-.238*calf+.60*y*math.sin(angle))),f)
    arm=sum(g.weight for g in v.groups if g.group in groups)
    if arm>0:
        base=base.lerp(along_arm(side,p),min(1.,arm))
    return base


def make_leon(path, dest):
    labels={'Jacket':768,'UpperBody':384,'LowerBody':256,'Eye':128,'Face':512,'Hair':512}
    files={key:'Leon_'+key+('_D(RE)-cut.png' if key=='Hair' else '_D.png') for key in labels}
    obs=import_data(path,'Leon.fbx',dest,files.values())
    mats={k:material(k,dest/files[k],v,alpha=k=='Hair') for k,v in labels.items()}
    pieces=[]
    # Roupas sob o casaco, corpo fora da vista, armas pessoais e os ossos de edição
    # ficam fora da malha exportada. Acomoda as pernas no vão interno do buggy.
    detail={'24_head_':('Face',4500),'24_eyes_':('Eye',560),'24_jacket_':('Jacket',5100),
            '24_jacketfur_':('Jacket',1600),'24_body_':('UpperBody',490),
            '24_shirts.part1_':('UpperBody',940),'24_shirts.part3_':('UpperBody',350),'24_glove_':('UpperBody',1750),
            '24_glove.cotton':('UpperBody',670),'24_pants_':('LowerBody',950),
            '25_hair.part1':('Hair',2650),'25_hair.part2':('Hair',4900)}
    for src in obs:
        spec=next((v for k,v in detail.items() if src.name.startswith(k)),None)
        if not spec:
            continue
        label,budget=spec
        tmp=src.data.copy()
        groups={g.index for g in src.vertex_groups if g.name.startswith('arm ') and
                not any(w in g.name for w in ('chest','scapula','shoulder'))}
        for v in tmp.vertices:
            v.co=transform_point(v,src.matrix_world@v.co,groups)
        set_material(tmp,mats[label])
        obj=object_from('LeonPart',tmp)
        reduce(obj,budget)
        pieces.append(obj)
        print('Leon',src.name,len(obj.data.polygons),flush=True)
    for ob in obs:
        bpy.data.objects.remove(ob,do_unlink=True)
    join(pieces,'Leon')


def rig(doc,buf,nodes,accessor):
    joints,bind=[],[]
    for part,p in [('Base',Vector()),('Tronco',SEAT),('Cabeca',NECK),('Luvas',HUB)]:
        name='Leon_'+part
        nodes[name]=len(doc['nodes'])
        joints.append(nodes[name])
        co=(p.x,p.z,-p.y)
        doc['nodes'].append({'name':name,'translation':co})
        inv=np.eye(4)
        inv[3,:3]=-np.array(co)
        bind.append(inv.ravel())
    doc['scenes'][0]['nodes'].extend(joints)
    doc['skins']=[{'name':'Piloto','inverseBindMatrices':accessor(bind,'MAT4'),'joints':joints}]
    node=doc['nodes'][nodes['Leon']]
    node['skin']=0
    for part in doc['meshes'][node['mesh']]['primitives']:
        attrs=part['attributes']
        acc=doc['accessors'][attrs['POSITION']]
        view=doc['bufferViews'][acc['bufferView']]
        offset=view.get('byteOffset',0)+acc.get('byteOffset',0)
        coords=np.ndarray((acc['count'],3),dtype='<f4',buffer=buf,offset=offset,
                          strides=(view.get('byteStride',12),4)).copy()
        weights=[]
        for x,h,z in coords:
            head=smooth(.414,.501,h)*(1-smooth(.09,.15,abs(x)))
            hand=smooth(.059,.152,-z)*smooth(.103,.165,h)*(1-smooth(.268,.357,h))
            torso=smooth(.064,.173,h)
            weights.append((1-torso,torso*(1-head)*(1-hand),torso*head,torso*(1-head)*hand))
        attrs['JOINTS_0']=accessor([(0,1,2,3)]*len(coords),'JOINTS')
        attrs['WEIGHTS_0']=accessor(weights,'VEC4')
    # Recorte dos fios com teste alfa para evitar ordenar as mechas em cada quadro.
    for m in doc['materials']:
        if m['name']=='Buggy_Hair':
            m.update(alphaMode='MASK',alphaCutoff=.36,doubleSided=True)


def motion(clip,t):
    a=math.tau*t
    s=math.sin
    if clip=='Idle':
        glance=smooth(.12,.24,t)-smooth(.31,.45,t)-smooth(.55,.69,t)+smooth(.8,.98,t)
        return .004*s(2*a),-.65*s(2*a),-.9*glance,2*s(2*a),18*glance,-4*glance,2*glance
    if clip=='Drive':
        bank=s(a)+.33*s(2*a)
        bounce=s(6*a)+.25*s(9*a)
        return .004*bounce,-2+.45*bounce,-2.1*bank,-3+1.1*s(6*a-.45),6*bank,-3*bank,7*bank
    jump=smooth(.1,.32,t)-smooth(.58,.81,t)
    bump=jump-.54*(smooth(0,.11,t)-smooth(.11,.26,t))-.42*(smooth(.6,.84,t)-smooth(.84,1.,t))
    return .022*bump,3*bump,-2*jump,10*bump,4*jump,-1.8*jump,3*jump


def main():
    car,driver,output=[Path(s).resolve() for s in sys.argv[sys.argv.index('--')+1:]]
    if output.suffix.lower()!='.glb':
        raise ValueError('O arquivo de saída deve terminar com .glb')
    bpy.ops.wm.read_factory_settings(use_empty=True)
    with tempfile.TemporaryDirectory(prefix='BananaKart-') as temp:
        make_car(car,Path(temp))
        make_leon(driver,Path(temp))
        bpy.ops.export_scene.gltf(filepath=str(output),export_format='GLB',export_yup=True,
                                  export_animations=False,export_image_format='JPEG',
                                  export_image_quality=89,export_cameras=False,export_lights=False)
    animate(output,'Leon',AXIS,motion,rig)


if __name__=='__main__':
    main()
