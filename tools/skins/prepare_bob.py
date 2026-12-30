"""Converte o FBX e as texturas do carro de hambúrguer em uma skin animada.

blender -b --factory-startup --disable-autoexec -t 4 -P tools/skins/prepare_bob.py -- spongebobs-krabby-patty-wagon.zip bob_esponja.glb godot
"""
import json
from math import sin, cos, tau, pi, radians, exp
from pathlib import Path
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

import bmesh
import bpy
from mathutils import Vector, Matrix


def build(td):
    tiles=json.loads((td/'tiles.json').read_text())
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.fbx_import(filepath=str(td/'PattyWagon.fbx'))
    bpy.context.view_layer.update()
    source=bpy.data.objects['PattyWagon']
    names=[s.name for s in source.material_slots]
    mesh=bmesh.new()
    mesh.from_mesh(source.data)
    mesh.transform(Matrix.Scale(1000,4) @ source.matrix_world)
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o,do_unlink=True)
    image=bpy.data.images.load(str(td/'Wagon.jpg'))
    def material(name,color,rough=.57,metal=.0,textured=False):
        m=bpy.data.materials.new(name)
        m.use_nodes=True
        bsdf=m.node_tree.nodes.get('Principled BSDF')
        bsdf.inputs['Base Color'].default_value=color
        bsdf.inputs['Metallic'].default_value=metal
        bsdf.inputs['Roughness'].default_value=rough
        if textured:
            tex=m.node_tree.nodes.new('ShaderNodeTexImage')
            tex.image=image
            m.node_tree.links.new(tex.outputs['Color'],bsdf.inputs['Base Color'])
        if color[3]<1:
            bsdf.inputs['Alpha'].default_value=color[3]
            m.surface_render_method='BLENDED'
        return m
    mats=[
        material('Lanche',(1,1,1,1),textured=True),
        material('TeamPaint',(.025,.28,1,1),.33,.35),
        material('Vidro',(.09,.60,.91,.48),.2,.25),
        material('Cromado',(.66,.71,.76,1),.28,.54),
        material('Farol',(1,.91,.76,1),.24,.1,textured=True)
    ]
    bs=mats[4].node_tree.nodes.get('Principled BSDF')
    bs.inputs['Emission Color'].default_value=(1,.76,.37,1)
    bs.inputs['Emission Strength'].default_value=.45
    def pt(v):
        x,y,z=v
        return Vector((-.86*x, -(y+93.12), (z+132.596)*.90))*0.0068
    pivots={'Corpo':(0,-93.12,-104.0),'Mastro':(33.856,-64.373,-33.2),'Bandeira':(33.856,-64.373,27.0),'Helice':(0,-5.45,-100.59)}
    for left,x in [('L',73.715),('R',-73.303)]:
        for axle,y in [('F',-152.932),('B',-56.412)]:
            pivots['Wheel'+axle+left]=(x,y,-115.548)
    groups=list(pivots)
    layer=mesh.verts.layers.int.new('part')
    uv=mesh.loops.layers.uv.active
    verts=set(mesh.verts)
    while verts:
        v=verts.pop()
        node={v}; stack=[v]
        while stack:
            x=stack.pop()
            for e in x.link_edges:
                y=e.other_vert(x)
                if y in verts: verts.remove(y);stack.append(y);node.add(y)
        faces={f for v in node for f in v.link_faces}
        if not faces: continue
        title=names[next(iter(faces)).material_index]
        c=sum((v.co for v in node),Vector())/len(node)
        part='Corpo'
        mat=0
        if title=='PickleWheels':
            part='Wheel'+('F' if c.y< -100 else 'B')+('L' if c.x>0 else 'R')
        elif title=='Steel' and min(v.co.y for v in node)>-9:
            part='Helice'
            mat=1
        elif title=='Flag':
            part='Bandeira'
        elif title=='Steel' and c.x>31 and c.y>-70:
            part='Mastro'
            mat=1
        elif title=='Windshield':
            mat=2
        elif title in ['Chrome','Steel','Fasteners']:
            mat=3
        elif title=='Headlights':
            mat=4
        elif title=='RedSeat' and abs(c.x)>17:
            mat=1
        elif title=='Steering' and len(faces)>1000:
            mat=1
        if title in ('Chrome','Steel','Fasteners') and len(faces)<350 and part=='Corpo' and title!='Steel':
            for v in node:v[layer]=-1
            continue
        for v in node:
            v[layer]=groups.index(part)
            if part.startswith('Wheel'):
                q=Vector(pivots[part])
                offset=v.co-q
                v.co=pt(q)+Vector((-offset.x*1.32,-offset.y,offset.z))*.0068
                v.co.z+=17.048*.1*.0068
            else: v.co=pt(v.co)
        for f in faces:
            f.material_index=mat
            if mat in (0,4):
                x,y,sz=tiles[title]
                for loop in f.loops:
                    u,w=loop[uv].uv
                    loop[uv].uv=((x+u*sz)/2048,1-(y+(1-w)*sz)/2048)
    total=0
    for idx,group in enumerate(groups):
        part=mesh.copy()
        role=part.verts.layers.int['part']
        bmesh.ops.delete(part,geom=[v for v in part.verts if v[role]!=idx],context='VERTS')
        pivot=pt(pivots[group])
        if group.startswith('Wheel'):pivot.z+=17.048*.1*.0068
        part.transform(Matrix.Translation(-pivot))
        part.normal_update()
        used=sorted({f.material_index for f in part.faces})
        for f in part.faces:
            f.material_index=used.index(f.material_index)
        data=bpy.data.meshes.new(group)
        for i in used: data.materials.append(mats[i])
        part.to_mesh(data)
        part.free()
        obj=bpy.data.objects.new(group,data)
        obj.location=pivot
        bpy.context.scene.collection.objects.link(obj)
        bpy.context.view_layer.objects.active=obj
        mod=obj.modifiers.new('LOD','DECIMATE')
        mod.ratio={'Bandeira':.36,'Mastro':.34,'Helice':.18,'Corpo':.29}.get(group,.28)
        mod.use_collapse_triangulate=True
        bpy.ops.object.modifier_apply(modifier=mod.name)
        data.update()
        total+=len(data.loop_triangles)
        print('mesh',group,used,len(data.loop_triangles),obj.location)
    mesh.free()
    print('total',total)
    dest=td/'base.glb'
    bpy.ops.export_scene.gltf(filepath=str(dest),export_format='GLB',export_image_format='AUTO',export_animations=False,export_apply=True,export_yup=True,export_cameras=False,export_lights=False,export_materials='EXPORT')


def animate(destination,output):
    data=destination.read_bytes()
    json_length=struct.unpack_from('<I',data,12)[0]
    doc=json.loads(data[20:20+json_length])
    blob=bytearray(data[28+json_length:])
    nodes=doc['nodes']
    named={n['name']:i for i,n in enumerate(nodes)}
    roots=doc['scenes'][0]['nodes']
    doc['scenes'][0]['name']='BobEsponja'
    doc['animations']=[]
    # Mastro e hélice acompanham a suspensão. As rodas ficam sob o controle do jogo.
    for parent,child in [('Mastro','Bandeira'),('Corpo','Mastro'),('Corpo','Helice')]:
        p,c=named[parent],named[child]
        nodes[p].setdefault('children',[]).append(c)
        nodes[c]['translation']=[x-y for x,y in zip(nodes[c]['translation'],nodes[p]['translation'])]
        roots.remove(c)
    def array(values):
        width=len(values[0])
        raw=b''.join(struct.pack('<'+'f'*width,*row) for row in values)
        idx=len(doc['bufferViews'])
        doc['bufferViews'].append(dict(buffer=0,byteOffset=len(blob),byteLength=len(raw)))
        blob.extend(raw)
        acc=dict(bufferView=idx,componentType=5126,count=len(values),type={1:'SCALAR',3:'VEC3',4:'VEC4'}[width])
        if width==1:acc.update(min=[values[0][0]],max=[values[-1][0]])
        doc['accessors'].append(acc)
        return len(doc['accessors'])-1
    def quat(x=0,y=0,z=0):
        a,b,c=(radians(angle)/2 for angle in (x,y,z))
        return (sin(a)*cos(b)*cos(c)-cos(a)*sin(b)*sin(c),cos(a)*sin(b)*cos(c)+sin(a)*cos(b)*sin(c),cos(a)*cos(b)*sin(c)-sin(a)*sin(b)*cos(c),cos(a)*cos(b)*cos(c)+sin(a)*sin(b)*sin(c))
    for clip,seconds,count,turns in [('Idle',3.2,96,2),('Drive',1.2,60,6),('Jump',.82,41,4)]:
        times=array([(seconds*i/count,) for i in range(count+1)])
        anim={'name':clip,'channels':[],'samplers':[]}
        doc['animations'].append(anim)
        def track(name,path,values):
            index=len(anim['samplers'])
            anim['samplers'].append(dict(input=times,output=array(values),interpolation='LINEAR'))
            anim['channels'].append(dict(sampler=index,target=dict(node=named[name],path=path)))
        base=nodes[named['Corpo']]['translation']
        pos=[]; rot=[]; pole=[]; flag=[]; spin=[]
        for i in range(count+1):
            u=i/count
            a=u*tau
            if clip=='Idle':
                lift=.0037*sin(a*2)
                pitch=.26*sin(a*2+.3)
                roll=.24*sin(a)
                bend=1.6+.62*sin(a*2)
                wave=6*sin(3*a)+1.8*sin(5*a)
                lean=1.6*sin(2*a)
            elif clip=='Drive':
                lift=.005*sin(a*3)+.0019*sin(a*5)
                pitch=.47*sin(a*3+.62)
                roll=.52*sin(a*2)
                bend=7.4+1.5*sin(a*3-.4)
                wave=12*sin(5*a)+4*sin(8*a)
                lean=2.45*sin(a*2+.15)
            else:
                # A carroceria sobe após a extensão da suspensão e volta com amortecimento.
                lift=.033*exp(-3.6*u)*sin(a*1.63)*sin(pi*(1.-u)*.5)
                pitch=-3.1*exp(-2.9*u)*sin(a*1.5)
                roll=.55*sin(a)*sin(a*.5)
                bend=3+6*sin(pi*u)+3.8*sin(a*2.25)*exp(-2*u)
                wave=14*sin(a*3.5)*exp(-.5*u)
                lean=5*sin(a*1.5)*exp(-1.2*u)
            pos.append((base[0],base[1]+lift,base[2]))
            rot.append(quat(x=pitch,z=roll))
            pole.append(quat(x=bend,z=lean))
            flag.append(quat(y=wave,x=1.2*sin(4*a)))
            spin.append(quat(z=360*u*turns))
        track('Corpo','translation',pos)
        track('Corpo','rotation',rot)
        track('Mastro','rotation',pole)
        track('Bandeira','rotation',flag)
        track('Helice','rotation',spin)
    doc['buffers'][0]['byteLength']=len(blob)
    meta=json.dumps(doc,ensure_ascii=False,separators=(',',':')).encode()
    meta+=b' '*(-len(meta)%4)
    output.write_bytes(struct.pack('<4sIIII',b'glTF',2,28+len(meta)+len(blob),len(meta),0x4e4f534a)+meta+struct.pack('<II',len(blob),0x004e4942)+blob)


def main():
    source, output, godot = sys.argv[sys.argv.index("--")+1:]
    target = Path(output).resolve()
    if target.suffix.lower() != ".glb":
        raise ValueError("A saída deve ser um arquivo .glb")
    with TemporaryDirectory(prefix="FariasBob-") as tmp, ZipFile(source) as pack:
        work = Path(tmp)
        (work/"PattyWagon.fbx").write_bytes(pack.read("source/PattyWagon.fbx"))
        for name in pack.namelist():
            if name.startswith("textures/PattyWagon_") and name.endswith("_BaseColor.png"):
                (work/Path(name).name).write_bytes(pack.read(name))
        (work/"project.godot").write_text("config_version=5\n")
        (work/"atlas.gd").write_bytes(Path(__file__).with_name("atlas_bob.gd").read_bytes())
        subprocess.run([godot, "--headless", "--path", str(work), "--script", "res://atlas.gd"],
                       check=True, timeout=90)
        build(work)
        animate(work/"base.glb", target)


if __name__ == "__main__":
    main()
