"""Monta esqueletos articulados para os quatro pilotos da Rixa.

Execute com Python e NumPy na raiz, com os ZIPs dos pilotos e as skins do jogo.
"""
from pathlib import Path
from zipfile import ZipFile
from io import BytesIO
import json
import struct
import numpy as np


def from_zip(who):
    paths = (Path('.'), Path('tools/originais'))
    z = ZipFile(next(p for folder in paths for p in folder.glob(who+'*.zip')))
    nested = ZipFile(BytesIO(z.read(z.namelist()[0])))
    lines = nested.read(nested.namelist()[0]).decode().splitlines()
    points, uv, faces, groups, textures = [], [], [], {}, []
    for line in lines:
        if line.startswith('o '):
            group = line[2:].strip()
        elif line.startswith('v '):
            points.append(line.split()[1:4])
        elif line.startswith('vt '):
            uv.append(line.split()[1:3])
        elif line.startswith('f '):
            groups.setdefault(group, []).append([int(k.split('/')[0])-1 for k in line.split()[1:]])
    p = np.asarray(points, dtype=float)
    if who == 'buzz':
        p = p[:, [2, 0, 1]] * (-1,-1,1)
    else:
        p = p[:, [0, 2, 1]] * (-1,1,1)
    uv = np.asarray(uv,dtype=float)
    uv[:,1] = 1-uv[:,1]
    for g, v in groups.items():
        if who == 'buzz':
            index = int(g.split('_')[-1])
            if index == 2:
                continue
            label = {3:'eyes',4:'tex_1',5:'tex_2',6:'tex_3',7:'tex_4',9:'tex_6'}.get(index)
            tex = z.read('textures/buzz_'+label+'_baseColor.png') if label else None
        else:
            tex = z.read('textures/'+g+'.png')
        faces.append(np.asarray(v))
        textures.append(tex)
    return p, uv, faces, textures


def from_skin(who):
    # A skin do Wick já contém a separação do cão feita sobre o GLB original.
    raw = Path('skins/' + who + '.glb').read_bytes()
    size = struct.unpack_from('<I',raw,12)[0]
    d = json.loads(raw[20:20+size])
    buf = raw[28+size:]

    def read(i):
        a = d['accessors'][i]
        view = d['bufferViews'][a['bufferView']]
        n = {'SCALAR':1,'VEC2':2,'VEC3':3}[a['type']]
        dtype = {5126:'f',5125:'I',5123:'H',5121:'B'}[a['componentType']]
        return np.frombuffer(buf,dtype=dtype,count=a['count']*n,
                offset=a.get('byteOffset',0)+view.get('byteOffset',0)).reshape(-1,n)

    view = d['bufferViews'][d['images'][0]['bufferView']]
    start = view.get('byteOffset',0)
    image = buf[start:start+view['byteLength']]
    prim = d['meshes'][0]['primitives'][0]
    uv = read(prim['attributes']['TEXCOORD_0'])
    p = read(prim['attributes']['POSITION']).copy()
    f = read(prim['indices']).reshape(-1,3)
    if who == 'john_wick':
        tags = np.rint(8*read(prim['attributes']['TEXCOORD_1'])[:,0]).astype(int)
        p = p[:,[2,0,1]]
        return p, uv, [f[tags[f[:,0]]==i] for i in [0,7]], [image,None]
    return p[:,[0,2,1]]*(1,-1,1), uv, [f], [image]


def components(p, f):
    # Ao exportar OBJ, os vértices são duplicados por face.
    _, inv = np.unique(p.round(5), axis=0, return_inverse=True)
    ids = inv.ravel()[f]
    owner = np.arange(len(p), dtype=int)
    while True:
        prev = owner.copy()
        np.minimum.at(owner,ids.ravel(),np.repeat(owner[ids].min(1),3))
        owner = owner[owner]
        if np.array_equal(owner,prev):
            break
    label = owner[ids[:,0]]
    for val in np.unique(label):
        yield f[label==val]


def ease(a, b, x):
    u = np.clip((x-a)/(b-a),0.,1.)
    return u*u*(3.-2.*u)


def basis(axis, deg):
    a = np.radians(deg)
    s,c = np.sin(a),np.cos(a)
    return np.array([[1,0,0],[0,c,-s],[0,s,c]]) if axis=='x' else np.array([[c,0,s],[0,1,0],[-s,0,c]])


def rig(name):
    source = from_zip(name) if name in ('buzz','woody') else from_skin('shrek_vespa' if name=='shrek' else 'john_wick')
    p, uv, fs, textures = source
    p = p.astype(float)
    x,y,z = p.T
    side = np.where(x>0.,1.,-1.)
    u = abs(x)
    out = p.copy()
    if name == 'buzz':
        hip = np.array([0,-.398,-.073])
        neck = np.array([0,-.377,.541])
        shoulder = np.array([.366,-.39,.419])
        elbow = np.array([.662,-.398,.302])
        palm = np.array([.752,-.309,-.086])
        leg = np.array([.137,-.398,-.073])
        knee = np.array([.137,-.433,-.39])
        arm_rot, fore_rot = basis('y',55), basis('y',5)
        arm,fore,head,lower,calf = np.zeros((5,len(p)))
        for i, f in enumerate(fs):
            for comp in components(p,f):
                ids = comp.ravel()
                cx,cy,cz = .5*(p[ids].min(0)+p[ids].max(0))
                if i==4 or (i==0 and cz>.71):
                    head[ids] = 1
                elif i in (2,3) and abs(cx)>.392:
                    arm[ids] = 1
                    fore[ids] = float(abs(cx)>.6)
                elif i==2 and cz<-.17 and abs(cx)<.29:
                    lower[ids] = 1
                    calf[ids] = float(cz<-.26)
    elif name == 'woody':
        hip = np.array([0,0,.954])
        neck = np.array([0,0,1.485])
        shoulder = np.array([.137,0.,1.365])
        elbow = np.array([.372,.01,1.211])
        palm = np.array([.721,.032,1.015])
        leg = np.array([.087,0,.961])
        knee = np.array([.09,0,.59])
        arm_rot = fore_rot = basis('y',45)
        arm = ease(.104,.202,u)*ease(1.10,1.24,z+.78*np.maximum(0.,u-.20))*(1.-ease(1.44,1.58,z))
        arm[fs[5].ravel()] = (u[fs[5].ravel()]>.45).astype(float)
        fore = ease(.303,.437,u)
        head = ease(1.439,1.588,z)
        lower = (1.-ease(.847,.995,z))*(1.-arm)
        calf = 1.-ease(.525,.677,z)
        # As abas das botas se cruzam no centro. Cada aba acompanha a sua perna.
        boots = fs[1]
        for comp in components(p,boots[z[boots].max(1)<.66]):
            side[comp.ravel()] = np.sign(x[comp.ravel()].mean())
    elif name=='shrek':
        hip = np.array([0,.12,.345])
        neck = np.array([0,.20,.97])
        shoulder = np.array([.275,.117,.89])
        elbow = np.array([.428,.158,.676])
        palm = np.array([.313,.405,.606])
        leg = np.array([.155,.131,.341])
        knee = np.array([.269,.344,.307])
        arm_rot,fore_rot = basis('y',21), basis('y',-17) @ basis('x',-58)
        arm = ease(.234,.332,u)*(1.-ease(.937,1.007,z))*ease(.44,.52,z)
        fore = np.maximum(ease(.185,.312,y),1.-ease(.599,.714,z))
        head = ease(.943,1.065,z)
        lower = np.zeros(len(p))
        for comp in components(p,fs[0]):
            ids=comp.ravel()
            lo=p[ids].min(0)
            hi=p[ids].max(0)
            if hi[2]<.48:
                lower[ids] = np.maximum(ease(.07,.24,u[ids]), 1.-ease(.24,.37,z[ids]))
            if lo[2]>.50 and hi[2]<.712 and (lo[0]>.15 or hi[0]<-.15):
                arm[ids] = 1.
                fore[ids] = 1.
        calf = (1.-ease(.197,.336,z))*ease(.231,.379,y)
    else:
        hip = np.array([0.,.016,.292])
        neck = np.array([0.,.06,.516])
        shoulder = np.array([.08,.042,.457])
        elbow = np.array([.095,.1,.38])
        palm = np.array([.071,.174,.335])
        leg = np.array([.052,.01,.30])
        knee = np.array([.099,.107,.235])
        arm_rot,fore_rot = basis('x',-30),basis('x',-54)
        # O punho direito está unido ao acessório no modelo de origem.
        # Use o braço oposto do mesmo piloto, espelhado, sem o acessório.
        # Espelhe o lado livre até a gola para preservar também a bainha e o calçado.
        fs = [f[(p[f,0].mean(1)<=0) | (p[f,2].mean(1)>.504)] for f in fs]
        arm = ease(.064,.079,u)*ease(.32,.356,z)*(1.-ease(.451,.50,z))*ease(.005,.029,y)
        arm = np.maximum(arm,ease(.081,.110,y)*ease(.291,.331,z)*(1.-ease(.391,.423,z)))
        arm = np.maximum(arm,ease(.145,.158,y)*(1.-ease(.38,.415,z)))
        fore = np.maximum(ease(.086,.135,y),1.-ease(.35,.393,z))
        head = ease(.486,.534,z)
        lower = (1.-ease(.303,.338,z))*(1.-arm)
        lower *= np.maximum(1.-ease(.238,.292,z),ease(.016,.067,y)*ease(.012,.062,u))
        calf = 1.-ease(.175,.245,z)

    # Calcule as duas laterais no mesmo espaço e restaure o sinal no final.
    local = p.copy()
    local[:,0] = u
    new_elbow = shoulder+arm_rot@(elbow-shoulder)
    new_hand = new_elbow+fore_rot@(palm-elbow)
    upper = shoulder+(local-shoulder)@arm_rot.T
    lower_arm = new_elbow+(local-elbow)@fore_rot.T
    arm_pos = upper+(lower_arm-upper)*fore[:,None]
    arm_pos[:,0]*=side
    out += (arm_pos-p)*arm[:,None]
    if name in ('shrek','wick'):
        r = basis('y',17 if name=='shrek' else 18) @ basis('x',-63 if name=='shrek' else -51)
        new_knee = leg+r@(knee-leg)
        q = basis('x',-25 if name=='shrek' else 11)
        thigh = leg + (local-leg)@r.T
        shin = new_knee + (local-knee)@q.T
        if name=='shrek':
            feet = new_knee + q@(np.array([.295,.433,.14])-knee) + local-np.array([.295,.433,.14])
            shin += (feet-shin)*(1.-ease(.131,.20,z))[:,None]
        legs = thigh+(shin-thigh)*calf[:,None]
        if name=='wick':
            # Preserve o contorno da calça ao desfazer a posição montada.
            center = .060-.009*ease(.12,.26,z)
            legs[:,0] = center+.85*(legs[:,0]-center)
            legs[:,0] -= .011*ease(.096,.212,z)
            legs[:,0] -= .006*(1.-ease(.077,.132,z))
            legs[:,0] += .004*ease(.256,.283,z)
            new_knee[0] -= .01
        legs[:,0]*=side
        out += (legs-p)*lower[:,None]
        knee=new_knee

    weights = np.zeros((len(p),11))
    weights[:,1] = head
    for i,s in enumerate([1,-1]):
        sel = side==s
        weights[:,2+2*i]=arm*(1.-fore)*sel
        weights[:,3+2*i]=arm*fore*sel
        weights[:,6+2*i]=lower*(1.-calf)*sel
        weights[:,7+2*i]=lower*calf*sel
    weights[:,0] = 1.-np.clip(weights.sum(1),0.,1.)
    if name=='wick':
        old=out.copy()
        old[:,0]*=-1.
        cnt=len(out)
        out=np.concatenate([out,old])
        uv=np.concatenate([uv,uv])
        weights=np.concatenate([weights,weights[:,[0,1,4,5,2,3,8,9,6,7,10]]])
        fs=[np.concatenate([f,cnt+f[p[f,2].mean(1)<=.504][:,::-1]]) for f in fs]
        # Feche a costura do lado espelhado.
        close = (np.abs(out[:,0])<.005)&(out[:,2]<.504)
        out[close,0] = 0.
    indices=np.unique(np.concatenate(fs).ravel())
    foot=out[indices,2].min()
    scale={'buzz':1.74,'woody':1.83,'shrek':1.91,'wick':1.817}[name]/(out[indices,2].max()-foot)
    def to_world(x):
        a=(x-np.array([0,hip[1],foot]))*scale
        return a[..., [0,2,1]]*(1,1,-1)
    h = np.array([-1.,1.,1.])
    joints = [hip,neck,shoulder,new_elbow,shoulder*h,new_elbow*h,leg,knee,leg*h,knee*h,new_hand]
    return to_world(out), uv, fs, textures, weights, to_world(np.array(joints))


NAMES = ['Hip','Head','Arm','Elbow','ArmL','ElbowL','Thigh','Knee','ThighL','KneeL','Grip']
PARENTS = [-1,0,0,2,0,4,0,6,0,8,3]


def save(name,dest):
    p,uv,fs,textures,weights,joints = rig(name)
    print(name,np.round(joints,3).tolist())
    buf=bytearray()
    doc = dict(asset={'version':'2.0'},scene=0,scenes=[{'nodes':[0,1]}],
               nodes=[{'name':'Pilot','skin':0,'mesh':0}],meshes=[{'name':'Driver','primitives':[]}],
               images=[],textures=[],bufferViews=[],accessors=[],materials=[])

    def view(data):
        buf.extend(b'\0'*(-len(buf)%4))
        doc['bufferViews'].append(dict(buffer=0,byteOffset=len(buf),byteLength=len(data)))
        buf.extend(data)
        return len(doc['bufferViews'])-1

    def acc(data,kind,component=5126,bounds=False):
        values=np.asarray(data,dtype={5126:'<f4',5123:'<u2',5125:'<u4'}[component])
        item=dict(bufferView=view(values.tobytes()),count=len(values),componentType=component,type=kind)
        if bounds:
            item.update(min=values.min(0).tolist(),max=values.max(0).tolist())
        doc['accessors'].append(item)
        return len(doc['accessors'])-1

    inverse=[]
    for i,(label,point,parent) in enumerate(zip(NAMES,joints,PARENTS)):
        rel=point if parent<0 else point-joints[parent]
        node=dict(name=label,translation=rel.tolist())
        children=[k+1 for k,j in enumerate(PARENTS) if j==i]
        if children:
            node['children']=children
        doc['nodes'].append(node)
        row=np.eye(4)
        row[3,:3]=-point
        inverse.append(row.flatten())
    doc['skins']=[dict(name='FighterRig',joints=list(range(1,len(joints)+1)),skeleton=1,
                        inverseBindMatrices=acc(inverse,'MAT4'))]
    _, merged = np.unique(p.round(5),axis=0,return_inverse=True)
    merged=merged.ravel()
    normal=np.zeros_like(p)
    for f in fs:
        v=p[f]
        n=np.cross(v[:,1]-v[:,0],v[:,2]-v[:,0])
        np.add.at(normal,merged[f.ravel()],np.repeat(n,3,axis=0))
    normal/=np.maximum(np.linalg.norm(normal,axis=1,keepdims=True),1.e-14)
    normal=normal[merged]
    for i,(f,image) in enumerate(zip(fs,textures)):
        mat=dict(roughnessFactor=.64,metallicFactor=.0)
        if image:
            doc['images'].append(dict(name=name+str(i),bufferView=view(image),
                                mimeType='image/png' if image.startswith(b'\x89PNG') else 'image/jpeg'))
            doc['textures'].append(dict(source=len(doc['images'])-1))
            mat['baseColorTexture']={'index':len(doc['textures'])-1}
        else:
            mat['baseColorFactor']=[.012,.016,.021,1] if name=='wick' else [.14,.04,.29,1.]
        doc['materials'].append(dict(name=name+str(i),doubleSided=True,pbrMetallicRoughness=mat))
        ids=f.ravel()
        _,keep,idx=np.unique(np.column_stack((p[ids],uv[ids])).round(6),axis=0,return_index=True,return_inverse=True)
        ids=ids[keep]
        bones=np.argsort(-weights[ids],axis=1)[:,:4]
        w=np.take_along_axis(weights[ids],bones,axis=1)
        w/=np.maximum(1.e-8,w.sum(1,keepdims=True))
        attrs=dict(POSITION=acc(p[ids],'VEC3',bounds=True),NORMAL=acc(normal[ids],'VEC3'),
            TEXCOORD_0=acc(uv[ids],'VEC2'),JOINTS_0=acc(bones,'VEC4',5123),WEIGHTS_0=acc(w,'VEC4'))
        doc['meshes'][0]['primitives'].append(dict(material=i,attributes=attrs,indices=acc(idx.ravel(),'SCALAR',5123)))
    doc['buffers']=[{'byteLength':len(buf)}]
    text=json.dumps(doc,separators=(',',':')).encode()
    text+=b' '*(-len(text)%4)
    buf.extend(b'\0'*(-len(buf)%4))
    dest.write_bytes(struct.pack('<4sII',b'glTF',2,28+len(text)+len(buf))+
                    struct.pack('<I4s',len(text),b'JSON')+text+struct.pack('<I4s',len(buf),b'BIN\0')+buf)


if __name__ == '__main__':
    dest=Path('assets/fighters')
    dest.mkdir(exist_ok=True)
    for name in ('buzz','woody','shrek','wick'):
        save(name,dest/(name+'.glb'))
