"""Converte o FBX e as texturas do ZIP local do Templo para o palco da Rixa.

Na raiz do projeto, Blender 5.3 --background --factory-startup --disable-autoexec
-P tools/maps/prepare_temple.py
"""
import bpy, tempfile
from pathlib import Path
from zipfile import ZipFile
from io import BytesIO
import json, struct
import numpy as np
scratch = tempfile.TemporaryDirectory(prefix="templo-")
work = Path(scratch.name)
bpy.ops.wm.read_factory_settings(use_empty=True)
path = Path('super-smash-bros-brawl-temple.zip')
if not path.is_file():
    path = Path('tools/originais') / path.name
with ZipFile(path) as z:
    with ZipFile(BytesIO(z.read('source/ImageToStl_com_StgDxShrine00.zip'))) as f:
        fbx=work/'StgDxShrine00.fbx'
        fbx.write_bytes(f.read(fbx.name))
    for name in z.namelist():
        if name.startswith('textures/'):
            (work/Path(name).name).write_bytes(z.read(name))
bpy.ops.wm.fbx_import(filepath=str(fbx), use_custom_props=False)
scene = bpy.context.scene
objects = [o for o in scene.objects if o.type == "MESH"]

# A lateral do palco é o plano XY no Godot. O mesmo fator é usado para
# posicionar as superfícies de contato em brawl_sim.gd.
scale = 24. / 450.
surfaces = {}
for o in sorted(objects, key=lambda x: x.name):
    mesh = o.data
    mat = mesh.materials[0]
    tex = next(n.image for n in mat.node_tree.nodes if n.type == 'TEX_IMAGE')
    if tex.name.startswith(('TShadow','GrdShrineSky','GrdShrineKumo')):
        # O ZIP não inclui TShadow1. O próprio jogo ilumina a cena e gera o céu.
        continue
    vertices = np.array([o.matrix_world @ v.co for v in mesh.vertices])[:,[0,2,1]] * (1,1,-1) * scale
    mesh.calc_loop_triangles()
    idx = np.array([list(t.vertices) for t in mesh.loop_triangles])
    uvidx = np.array([list(t.loops) for t in mesh.loop_triangles])
    uv = np.array([l.uv for l in mesh.uv_layers.active.data])[uvidx]
    uv[:,:,1] = 1 - uv[:,:,1]
    p = vertices[idx]
    # Coloque o cenário atrás da linha dos pilotos. Evita que o relevo do
    # subsolo encubra os personagens quando passam pelo piso inferior.
    p[:,:,2] -= 3.45
    norms = np.cross(p[:,1] - p[:,0], p[:,2] - p[:,0])
    length = np.linalg.norm(norms, axis=1, keepdims=True)
    good = length[:,0] > 1.e-9
    normals = np.repeat((norms[good] / length[good])[:,None,:], 3, axis=1)
    row = np.concatenate((p[good], normals, uv[good]), axis=2)
    surfaces.setdefault(tex.name, []).append(row.reshape(-1,8))

# Use uma só malha, com uma superfície por textura para reduzir chamadas de desenho.
buf = bytearray()
doc = dict(asset={'version':'2.0'}, scene=0, scenes=[{'nodes':[0]}],
           nodes=[{'name':'Temple','mesh':0}], meshes=[{'name':'Temple','primitives':[]}],
           images=[], textures=[], bufferViews=[], accessors=[], materials=[])


def view(data):
    buf.extend(b'\0'*(-len(buf)%4))
    doc['bufferViews'].append(dict(buffer=0,byteOffset=len(buf),byteLength=len(data)))
    buf.extend(data)
    return len(doc['bufferViews'])-1


def acc(data,kind,component=5126,bounds=False):
    values = np.asarray(data, dtype={5126:'<f4',5123:'<u2'}[component])
    item = dict(bufferView=view(values.tobytes()),count=len(values),componentType=component,type=kind)
    if bounds:
        item.update(min=values.min(0).tolist(),max=values.max(0).tolist())
    doc['accessors'].append(item)
    return len(doc['accessors'])-1


for i, (key, parts) in enumerate(sorted(surfaces.items())):
    data = np.concatenate(parts)
    points, idx = np.unique(data.round(6), axis=0, return_inverse=True)
    stem = Path(key).stem
    image = (work/key).read_bytes()
    doc['images'].append(dict(name=stem,bufferView=view(image),mimeType='image/png'))
    doc['textures'].append(dict(source=i))
    pbr = dict(roughnessFactor=.95,metallicFactor=.0,baseColorTexture={'index':i})
    mat = dict(name=stem, doubleSided=False, pbrMetallicRoughness=pbr)
    if stem.startswith(('GrdShrineTuta','GrdShrineTetusaku')):
        mat.update(alphaMode="MASK", alphaCutoff=.4, doubleSided=True)
    doc['materials'].append(mat)
    attrs = dict(POSITION=acc(points[:,:3],'VEC3',bounds=True),NORMAL=acc(points[:,3:6],'VEC3'),
                 TEXCOORD_0=acc(points[:,6:],'VEC2'))
    doc['meshes'][0]['primitives'].append(dict(material=i,attributes=attrs,indices=acc(idx.ravel(),'SCALAR',5123)))
doc['buffers']=[{'byteLength':len(buf)}]
text=json.dumps(doc,separators=(',',':')).encode()
text+=b' '*(-len(text)%4)
buf.extend(b'\0'*(-len(buf)%4))
dest = Path('assets/fighters/temple.glb')
dest.write_bytes(struct.pack('<4sII',b'glTF',2,28+len(text)+len(buf))+
                 struct.pack('<I4s',len(text),b'JSON')+text+struct.pack('<I4s',len(buf),b'BIN\0')+buf)
scratch.cleanup()
print(dest, dest.stat().st_size, len(surfaces), 'texturas')
