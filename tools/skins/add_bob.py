"""Acrescenta o piloto ao hambúrguer existente sem reexportar suas malhas.

python tools/skins/add_bob.py sponge-bob--animated--textured.zip skins/bob_esponja.glb skins/bob_hamburguer.glb

Requer Python com NumPy. A saída preserva todos os clipes e nós do veículo.
"""
from pathlib import Path
from math import cos, sin, tau, radians
import argparse
import json
import struct
from zipfile import ZipFile

import numpy as np


def unpack(data):
    if data[:4] != b'glTF':
        raise ValueError('O modelo precisa estar em GLB.')
    size = struct.unpack_from('<I', data, 12)[0]
    return json.loads(data[20:20+size]), bytearray(data[28+size:])


def values(doc, buf, idx):
    acc = doc['accessors'][idx]
    view = doc['bufferViews'][acc['bufferView']]
    dtype = {5121:'u1', 5123:'<u2', 5125:'<u4', 5126:'<f4'}[acc['componentType']]
    width = {'SCALAR':1, 'VEC2':2, 'VEC3':3, 'VEC4':4}[acc['type']]
    size = np.dtype(dtype).itemsize
    return np.ndarray((acc['count'], width), dtype=dtype, buffer=buf,
                      offset=acc.get('byteOffset',0)+view.get('byteOffset',0),
                      strides=(view.get('byteStride',width*size),size)).copy()


def smooth(a, b, x):
    t = np.clip((x-a)/(b-a), 0, 1)
    return t*t*(3-2*t)


def quat(pitch, yaw, roll):
    x, y, z = (radians(d)*.5 for d in (pitch,yaw,roll))
    return (sin(x)*cos(y)*cos(z)-cos(x)*sin(y)*sin(z),
            cos(x)*sin(y)*cos(z)+sin(x)*cos(y)*sin(z),
            cos(x)*cos(y)*sin(z)-sin(x)*sin(y)*cos(z),
            cos(x)*cos(y)*cos(z)+sin(x)*sin(y)*sin(z))


def pose(pos, joints, faces):
    # Coordenadas locais de Corpo. O modelo original está em T, virado para +Z.
    seat = np.array([-.052, .401, .032])
    pivot = np.array([-.052, .444, .032])
    x, h, z = pos.T
    scale = .058
    xyz = seat + np.stack([-x, h-2.45, -z], axis=1) * scale
    side = np.where(x>0, -1., 1.)
    # Separar os membros pela conectividade dos triângulos, incluindo a costura da manga.
    # Os vértices das junções herdam o peso da cintura no arquivo de origem.
    part = np.zeros(len(pos), dtype=int)
    part[(joints==2)|(joints==3)] = 1
    part[(joints==4)|(joints==5)] = 2
    for _ in range(len(pos)):
        prev = part.copy()
        v = part[faces].max(axis=1)
        np.maximum.at(part, faces.ravel(), np.repeat(v,3))
        if np.array_equal(part, prev):
            break
    # Braços em curva até as duas extremidades do volante, ligeiramente assimétricos.
    u = np.clip((abs(x)-2.8)/1.76, 0, 1)
    arm = np.stack([seat[0]+side*.158, .496+0*x, seat[2]+0*x], axis=1)
    elbow = np.stack([seat[0]+side*.244, .455+0*x, -.102+0*x], axis=1)
    palm = np.stack([-.069+side*.075, .46+0*x, -.163+0*x], axis=1)
    t = u[:,None]
    path = (1-t)**2*arm + 2*t*(1-t)*elbow + t*t*palm
    direction = (1-t)*(elbow-arm)+t*(palm-elbow)
    direction[:,1] = 0
    direction /= np.linalg.norm(direction, axis=1, keepdims=True)
    normal = np.stack([direction[:,2]*side, 0*x, -direction[:,0]*side], axis=1)
    path += normal * ((z-.06)*.055)[:,None]
    path[:,1] += (h-4.17)*.058
    beyond = np.maximum(abs(x)-4.56,0)
    path[:,0] -= side*beyond*.011
    path[:,2] -= np.sin(beyond*1.45)*.051
    path[:,1] -= (1-np.cos(beyond*1.45))*.028
    xyz[part==1] = path[part==1]
    legs = np.stack([seat[0]+side*abs(x)*.056,
                     .398+.037*smooth(2.67,1.94,h)-.071*smooth(1.9,.1,h)+z*.018,
                     .02-.095*smooth(2.85,1.53,h)-.045*smooth(1.5,.4,h)-z*.04], axis=1)
    xyz[part==2] = legs[part==2]
    return xyz, part, pivot


def build(archive, car, output):
    doc, buf = unpack(car.read_bytes())
    with ZipFile(archive) as pack:
        model, src = unpack(pack.read('source/SpongeBob_Animated_Textured.glb'))
    prim = model['meshes'][0]['primitives'][0]
    attributes = prim['attributes']
    p = values(model, src, attributes['POSITION'])
    uv = values(model, src, attributes['TEXCOORD_0'])
    joints = values(model, src, attributes['JOINTS_0'])[:,0]
    faces = values(model, src, prim['indices']).reshape((-1,3))
    body = next(n for n in doc['nodes'] if n['name']=='Corpo')
    pos, parts, pivot = pose(p, joints, faces)

    def view(data):
        buf.extend(b'\0'*(-len(buf)%4))
        doc['bufferViews'].append(dict(buffer=0, byteOffset=len(buf), byteLength=len(data)))
        buf.extend(data)
        return len(doc['bufferViews'])-1

    def accessor(data, kind, index=False):
        arr = np.asarray(data, dtype='<u2' if index else '<f4')
        item = dict(bufferView=view(arr.tobytes()), componentType=5123 if index else 5126,
                    count=len(arr), type=kind)
        if kind=='VEC3':
            item.update(min=arr.min(0).tolist(), max=arr.max(0).tolist())
        doc['accessors'].append(item)
        return len(doc['accessors'])-1

    image = model['images'][0].copy()
    img = model['bufferViews'][image['bufferView']]
    start = img.get('byteOffset',0)
    image['bufferView'] = view(src[start:start+img['byteLength']])
    doc['images'].append(image)
    doc['samplers'].append(model['samplers'][0])
    doc['textures'].append(dict(source=len(doc['images'])-1, sampler=len(doc['samplers'])-1))
    mat = dict(name='Bob', pbrMetallicRoughness=dict(metallicFactor=0, roughnessFactor=.82,
               baseColorFactor=[.78, .68, .48, 1],
               baseColorTexture=dict(index=len(doc['textures'])-1)))
    doc['materials'].append(mat)

    def add_mesh(name, mask, origin):
        ids = np.where(mask)[0]
        tris = faces[mask[faces].all(axis=1)]
        assert len(tris)>0 and not np.any(mask[faces].any(axis=1)!=mask[faces].all(axis=1))
        # As normais não são fornecidas no piloto. Compartilhá-las entre as
        # costuras UV mantém a leitura arredondada das mãos, olhos e nariz.
        xyz = pos[ids]-origin
        f = np.searchsorted(ids,tris)
        a,b,c = xyz[f].transpose(1,0,2)
        normals = np.cross(b-a,c-a)
        normals /= np.maximum(1e-9,np.linalg.norm(normals,axis=1,keepdims=True))
        unique, rev = np.unique(xyz.round(5), axis=0, return_inverse=True)
        out = np.zeros_like(unique)
        np.add.at(out, rev.reshape(-1)[f].ravel(), np.repeat(normals,3,axis=0))
        length = np.linalg.norm(out,axis=1)
        out[length<1e-8] = [0,1,0]
        out /= np.linalg.norm(out,axis=1,keepdims=True)
        attr = dict(POSITION=accessor(xyz,'VEC3'), NORMAL=accessor(out[rev.reshape(-1)],'VEC3'),
                    TEXCOORD_0=accessor(uv[ids],'VEC2'))
        primitive = dict(attributes=attr, indices=accessor(f.ravel(),'SCALAR',True),
                         material=len(doc['materials'])-1)
        doc['meshes'].append(dict(name=name,primitives=[primitive]))
        idx = len(doc['nodes'])
        doc['nodes'].append(dict(name=name,mesh=len(doc['meshes'])-1,translation=list(origin)))
        body['children'].append(idx)
        return idx

    head = add_mesh('Bob_Cabeca',parts==0,pivot)
    add_mesh('Bob_Membros',parts!=0,np.zeros(3))

    # O piloto herda a suspensão animada de Corpo. Os braços ficam apoiados no aro.
    for clip in doc['animations']:
        timeline = clip['samplers'][0]['input']
        count = doc['accessors'][timeline]['count']
        rotations = []
        for u in np.linspace(0.,1.,count):
            a = u*tau
            if clip['name']=='Idle':
                turn = smooth(.08,.21,u)-smooth(.26,.4,u)-smooth(.54,.72,u)+smooth(.77,.95,u)
                rotations.append(quat(2*sin(2*a), 11*turn, 2.2*sin(a)))
            elif clip['name']=='Drive':
                rotations.append(quat(1.8*sin(4*a)-1, 4*sin(a), 3*sin(2*a)))
            else:
                rotations.append(quat(-9*sin(a)*sin(a*.5), 4*sin(a), 5*sin(a*.5)))
        idx = len(clip['samplers'])
        clip['samplers'].append(dict(input=timeline,output=accessor(rotations,'VEC4'),interpolation='LINEAR'))
        clip['channels'].append(dict(sampler=idx,target=dict(node=head,path='rotation')))
    buf.extend(b'\0'*(-len(buf)%4))
    doc['buffers'][0]['byteLength'] = len(buf)
    js = json.dumps(doc,separators=(',',':')).encode()
    js += b' '*(-len(js)%4)
    output.write_bytes(struct.pack('<4sII',b'glTF',2,28+len(js)+len(buf))+
                       struct.pack('<I4s',len(js),b'JSON')+js+
                       struct.pack('<I4s',len(buf),b'BIN\0')+buf)
    print(output, output.stat().st_size, np.bincount(parts), pos.min(0), pos.max(0))


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('archive', type=Path)
    parser.add_argument('car', type=Path)
    parser.add_argument('output', type=Path)
    opts = parser.parse_args()
    if opts.car.resolve()==opts.output.resolve() or opts.output.suffix.lower()!='.glb':
        parser.error('Escolha um GLB de saída diferente do original.')
    build(opts.archive,opts.car,opts.output)
