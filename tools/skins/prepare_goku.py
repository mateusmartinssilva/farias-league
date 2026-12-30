"""Adapta o diorama do jogador para a garagem e anima a nuvem e a cabeça.

blender -b --factory-startup --disable-autoexec -P tools/skins/prepare_goku.py -- son-goku-and-kintoun-nimbus.zip goku_nuvem.glb
"""
import json
import math
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
from zipfile import ZipFile

import bpy
import numpy as np
from mathutils import Vector, Quaternion


def unpack(source, temp):
    unpacker = shutil.which("unrar") or r"C:\Program Files\WinRAR\UnRAR.exe"
    with ZipFile(source) as pack:
        for path in ("source/Desktop.rar", "textures/DBOkidgoku2.png", "textures/DBOkidgokuintoun.png"):
            (temp / Path(path).name).write_bytes(pack.read(path))
    subprocess.run([unpacker, "e", "-inul", "-o+", str(temp / "Desktop.rar"),
                    r"source\Goku Diorama.obj", r"source\Goku Diorama.mtl", str(temp) + os.sep],
                   cwd=temp, check=True, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))


def material(label, path):
    mat = bpy.data.materials.new(label)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Roughness'].default_value = .8
    tex = mat.node_tree.nodes.new('ShaderNodeTexImage')
    tex.image = bpy.data.images.load(str(path))
    mat.node_tree.links.new(tex.outputs['Color'], shader.inputs['Base Color'])
    mat.node_tree.links.new(tex.outputs['Color'], shader.inputs['Emission Color'])
    shader.inputs['Emission Strength'].default_value = .31 if label == 'Kintoun' else .13
    return mat


def shape(temp):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.obj_import(filepath=str(temp / "Goku Diorama.obj"))
    bpy.context.view_layer.update()
    cloud = material("Kintoun", temp / 'DBOkidgokuintoun.png')
    pilot = material("Goku", temp / 'DBOkidgoku2.png')
    # O diorama original aponta para +Z. A nuvem ganha a largura dos karts
    # e fica mais baixa, sem achatar o personagem sentado.
    objects = list(bpy.context.scene.objects)
    groups = {'Nuvem': [], 'Goku': [], 'Goku_Cabeca': []}
    for ob in objects:
        key = 'Nuvem' if 'nimbus' in ob.name else 'Goku_Cabeca' if 'head' in ob.name else 'Goku'
        ob.data.materials.clear()
        ob.data.materials.append(cloud if key == 'Nuvem' else pilot)
        ob.data.transform(ob.matrix_world)
        ob.matrix_world.identity()
        for v in ob.data.vertices:
            x,y,z = v.co
            if key == 'Nuvem':
                v.co = Vector((-x*1.29,-y,(z+.514479)*.55))
            else:
                v.co = Vector((-x*.90,-y*.90,(z-.228)*.90 + .408))
        for p in ob.data.polygons:
            p.use_smooth = True
        groups[key].append(ob)
    for key, items in groups.items():
        bpy.ops.object.select_all(action='DESELECT')
        for ob in items:
            ob.select_set(True)
        bpy.context.view_layer.objects.active = items[0]
        if len(items)>1:
            bpy.ops.object.join()
        ob = items[0]
        if key == 'Goku_Cabeca':
            neck = Vector((0,.011,.71))
            for v in ob.data.vertices:
                v.co -= neck
            ob.location = neck
        ob.name = key
        ob.data.name = key
        ob.data.update()
    bpy.context.view_layer.update()


def animate(output):
    data = output.read_bytes()
    size = struct.unpack_from('<I', data, 12)[0]
    doc = json.loads(data[20:20+size])
    buf = bytearray(data[28+size:28+size+doc['buffers'][0]['byteLength']])
    nodes = {ob['name']: i for i,ob in enumerate(doc['nodes'])}
    # O pivô acompanha o centro de sustentação da nuvem. O olhar do piloto
    # tem um segundo movimento local, sem separar o pescoço ao inclinar.
    root = len(doc['nodes'])
    doc['nodes'].append({'name':'Flutuacao','children':[nodes[n] for n in ('Nuvem','Goku','Goku_Cabeca')]})
    doc['scenes'][0]['nodes'] = [root]
    doc['animations'] = []

    def accessor(values, kind):
        arr = np.asarray(values, dtype='<f4')
        buf.extend(b'\0' * (-len(buf)%4))
        view = {"buffer": 0, "byteOffset": len(buf), "byteLength": arr.nbytes}
        acc = {"bufferView": len(doc['bufferViews']), "componentType":5126, "count":len(values), "type":kind}
        if kind == 'SCALAR':
            acc.update(min=[float(arr.min())],max=[float(arr.max())])
        buf.extend(arr.tobytes())
        doc['bufferViews'].append(view)
        doc['accessors'].append(acc)
        return len(doc['accessors'])-1

    def rotation(x, y, z):
        q = Quaternion((0,1,0),math.radians(y)) @ Quaternion((0,0,1),math.radians(z)) @ Quaternion((1,0,0),math.radians(x))
        return q.x,q.y,q.z,q.w

    s = math.sin
    for name, count in [('Idle',120), ('Drive',72), ('Jump',24)]:
        time = accessor([i/30 for i in range(count+1)], 'SCALAR')
        channels, samplers = [], []
        doc['animations'].append({'name':name,'channels':channels, 'samplers':samplers})
        positions, turns, heads = [], [], []
        for i in range(count+1):
            t = math.tau * i/count
            if name=='Idle':
                lift = .043*(1-math.cos(t*2))
                turn = rotation(1.15*s(t*2), 0, 1.6*s(t))
                head = rotation(1.8*s(2*t),10.5*s(t)**3,-2*s(t))
            elif name=='Drive':
                lift = .057+.019*s(4*t)
                turn = rotation(-2.5+.63*s(4*t),0,2.5*s(t))
                head = rotation(2+.92*s(t*4),4.8*s(t),-1.8*s(t))
            else:
                lift = .082*s(t*.5)**2
                turn = rotation(5.5*s(t),0,-2*s(t))
                head = rotation(4.5*s(t),0,3*s(t))
            positions.append((0,lift,0))
            turns.append(turn)
            heads.append(head)
        for node,path,values in [(root,'translation',positions),(root,'rotation',turns),
                                 (nodes['Goku_Cabeca'],'rotation',heads)]:
            kind = 'VEC4' if path=='rotation' else 'VEC3'
            channels.append({'sampler':len(samplers),'target':{'node':node,'path':path}})
            samplers.append({'input':time, 'output':accessor(values,kind), 'interpolation':'LINEAR'})

    doc['buffers'][0]['byteLength']=len(buf)
    js = json.dumps(doc,separators=(',',':')).encode('utf-8')
    js += b' ' * (-len(js)%4)
    buf.extend(b'\0' * (-len(buf)%4))
    output.write_bytes(struct.pack('<4sII', b'glTF', 2, 28+len(js)+len(buf)) +
                       struct.pack('<I4s',len(js),b'JSON') + js + struct.pack('<I4s',len(buf),b'BIN\0') + buf)


def main():
    source, output = [Path(p).resolve() for p in sys.argv[sys.argv.index('--')+1:]]
    if output.suffix.lower() != '.glb':
        raise ValueError('Use .glb na saída')
    with tempfile.TemporaryDirectory(prefix='Kintoun-') as folder:
        temp = Path(folder)
        unpack(source, temp)
        shape(temp)
        bpy.ops.export_scene.gltf(filepath=str(output),export_format='GLB',export_animations=False,
                                  export_yup=True,export_lights=False,export_cameras=False,
                                  export_image_format='AUTO')
    animate(output)


if __name__ == '__main__':
    main()
