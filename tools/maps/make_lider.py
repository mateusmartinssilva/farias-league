"""Recria o Circuito Líder a partir do ZIP original entregue com o projeto.

python tools/maps/make_lider.py karting-club-lider-outdoor-race-track-ready.zip
Requer Blender 5.3, UnRAR, Python 3.12, numpy, scipy e opencv-python.
O ZIP inclui source/LiderEarly63.rar com o FBX e a pasta textures.
A saída mantém o .glb.import do projeto para embutir as texturas sem duplicatas.
"""
import argparse
import base64
import collections
from collections import Counter
import json
import os
from pathlib import Path
import pickle
import shutil
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile
import zlib

import cv2
import numpy as np
from scipy.ndimage import distance_transform_edt, gaussian_filter, gaussian_filter1d
from scipy.spatial import Voronoi, cKDTree

ROOT = Path(__file__).resolve().parents[2]
BLENDER = r"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe"
UNRAR = r"C:\Program Files\WinRAR\UnRAR.exe"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("zip", type=Path)
    parser.add_argument("--blender", default=shutil.which("blender") or BLENDER)
    parser.add_argument("--unrar", default=shutil.which("unrar") or UNRAR)
    parser.add_argument("--output", type=Path, default=ROOT / "assets/kart")
    args = parser.parse_args()
    out = args.output.resolve()
    helper = Path(__file__).with_name("lider_blender.py").resolve()
    cmd = [args.blender, "-b", "--factory-startup", "--disable-autoexec", "-t", "3",
           "--python-exit-code", "1", "-P", str(helper), "--"]
    with TemporaryDirectory(prefix="Lider-") as folder:
        work = Path(folder)
        (work / "textures").mkdir()
        with ZipFile(args.zip) as archive:
            (work / "source.rar").write_bytes(archive.read("source/LiderEarly63.rar"))
            for entry in archive.infolist():
                if entry.filename.startswith("textures/") and not entry.is_dir():
                    name = Path(entry.filename).name
                    (work / "textures" / name).write_bytes(archive.read(entry))
        subprocess.run([args.unrar, "e", "-idq", "source.rar", "LiderEarly631.fbx"], cwd=work, check=True)
        subprocess.run(cmd + ["source", folder], cwd=work, check=True)
        # Os caches de malha são gerados somente pelo helper acima nessa pasta temporária.
        previous = Path.cwd()
        try:
            os.chdir(work)
            make_track()
        finally:
            os.chdir(previous)
        subprocess.run(cmd + ["preview", folder], cwd=work, check=True)
        track_dir = out / "track"
        track_dir.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(work / "lider.glb", track_dir / "lider.glb")
        shutil.copyfile(work / "final.json", track_dir / "surface.json")
        shutil.copyfile(work / "preview.jpg", out / "preview.jpg")


S = 10  # amostras por metro


def px(p):
    return np.rint((p[...,:2]*[1,-1]+[41,59])*S).astype(np.int32)
def draw(m,v,idx,color):
    pts=px(v)
    for face in idx:
        cv2.fillConvexPoly(m,pts[face],color)

# As bordas da malha original formam dois anéis. O eixo segue as arestas de
# Voronoi comuns às duas bordas. A suavização remove ruído de triangulação.
def resample(points,ds=.08):
    loop=np.vstack([points,points[:1]])
    d=np.r_[0,np.linalg.norm(np.diff(loop,axis=0),axis=1).cumsum()]
    ss=np.linspace(0,d[-1],round(d[-1]/ds),endpoint=False)
    return np.stack([np.interp(ss,d,c) for c in loop.T],axis=1)
def cycle(edges):
    adj={}
    for x,y in edges:
        adj.setdefault(x,[]).append(y)
        adj.setdefault(y,[]).append(x)
    while adj:
        a=next(iter(adj)); path=[]
        while a in adj:
            path.append(a)
            a=next((x for x in adj.pop(a) if x in adj),None)
        yield path
def line(obs):
    _,_,v,idx,_,_,_=obs[150]
    boundary=Counter(tuple(sorted(e)) for t in idx for e in [t[[0,1]],t[[1,2]],t[[2,0]]])
    a,b=[resample(v[c,:2]) for c in cycle(e for e,n in boundary.items() if n==1)]
    ve=Voronoi(np.vstack([a,b]))
    vertices=ve.vertices
    ridges=[xy for pair,xy in zip(ve.ridge_points,ve.ridge_vertices) if (pair[0]<len(a))!=(pair[1]<len(a))]
    center=resample(vertices[max(cycle(ridges),key=len)],.055)
    center=gaussian_filter1d(center,1.12/.055,mode='wrap',axis=0)
    center=resample(center,.025)
    finish=obs[140][2][:,:2].mean(0)
    center=np.roll(center,-np.linalg.norm(center-finish,axis=1).argmin(),axis=0)
    if center[1,1]<center[0,1]:center=np.roll(center[::-1],1,axis=0)
    s=resample(center,.40)
    h=np.minimum(cKDTree(a).query(s)[0],cKDTree(b).query(s)[0])
    total=np.linalg.norm(s-np.roll(s,1,axis=0),axis=1).sum()
    return s,h,total

def make_track():
    with open('track.pkl','rb') as f:
        obs=pickle.load(f)
    # Converta cada triângulo de piso em uma grade XZ com interpolação baricêntrica.
    s,h,total=line(obs)
    height,width=116*S,100*S
    elev=np.full((height,width),-9.,np.float32)
    blocked=np.zeros((height,width),np.uint8)
    road=np.zeros((height,width),np.uint8)
    def surface(v,idx):
        p=(v[:,:2]*[1,-1]+[41,59])*S
        for face in idx:
            pts=p[face]
            x,y=np.maximum(0,np.floor(pts.min(0)).astype(int))
            xx,yy=np.minimum([width,height],np.ceil(pts.max(0)).astype(int)+1)
            if xx<=x or yy<=y: continue
            a,b,c=pts
            u=b-a; w=c-a
            d=u[0]*w[1]-u[1]*w[0]
            if abs(d)<1e-5:continue
            px0=np.arange(x,xx)-a[0];py0=np.arange(y,yy)[:,None]-a[1]
            i=(px0*w[1]-py0*w[0])/d
            j=(py0*u[0]-px0*u[1])/d
            inside=(i>=-1e-5)&(j>=-1e-5)&(i+j<=1.00001)
            a,b,c=v[face,2]
            z=a+i*(b-a)+j*(c-a)
            f=elev[y:yy,x:xx]
            np.maximum(f,z,out=f,where=inside)
    for i,name,v,idx,uv,m,mt in obs:
        if not mt:continue
        mat=mt[0]
        asphalt=mat in ('racetrack','Material #5034','kerb_with_rubber')
        base=asphalt or mat in ('conc2','grass_terrain') or (mat=='conc' and not name.startswith('WLL')) or mat.startswith('conc_t') or mat.startswith('conc_plates')
        obstacle=name.startswith('WLL') or name.startswith('Fence') or i in [23,44,111,848,849,846,847] or 'lamp_post' in name
        if base:
            surface(v,idx)
            if asphalt:draw(road,v,idx,1)
        if obstacle:
            if 'lamp_post' in name:
                foot=v[v[:,2]<v[:,2].min()+1.]
                cv2.circle(blocked, px(foot.mean(0)), 2, 1,-1)
            else:
                draw(blocked,v,idx[v[idx,2].min(1)<1.25],1)
    # Regiões sem terreno são bloqueadas.
    missing=elev < -8
    if missing.any():
        indices=distance_transform_edt(missing,return_distances=False,return_indices=True)
        elev[missing]=elev[tuple(indices[:,missing])]
    blocked=cv2.dilate(blocked,cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(11,11)))
    blocked |= (missing & (cv2.blur(missing.astype('uint8')*255,(5,5))>180))
    idx=tuple(px(s).T[::-1])
    assert not blocked[idx].any() and road[idx].all()
    starts=[]
    d=np.roll(s,-1,axis=0)-np.roll(s,1,axis=0); d/=np.linalg.norm(d,axis=1,keepdims=True)
    for j,k in enumerate([67,68,*range(57,67)]):
        v=obs[k][2][:,:2]
        org=.5*(v.min(0)+v.max(0))
        i=np.argmin(np.linalg.norm(s-org,axis=1))
        aim=d[i]
        pos=org-aim*.80
        starts.append([*np.round(pos*[1,-1],4),*np.round(aim*[1,-1],6)])
        key=tuple(px(pos)[::-1])
        assert road[key] and not blocked[key]
    # Cada célula tem 10 cm de lado. Altura em milímetros nos 14 bits inferiores.
    data=np.clip(np.rint(elev*1000.+8192.),0,16383).astype('<u2')+(road.astype('uint16')<<14)+(blocked.astype('uint16')<<15)
    out={'step':total/len(s),'samples':np.round(np.column_stack([s[:,0],-s[:,1],h]),4).ravel().tolist(),
         'grid':starts,'terrain':base64.b64encode(zlib.compress(data.tobytes(),9)).decode('ascii')}

    # Gere os lotes da versão visual com a geometria simplificada no Blender.
    with open('reduced.pkl','rb') as f:
        for k,o in pickle.load(f).items():obs[k]=o
    with open('letters.pkl','rb') as f:letters=pickle.load(f)
    e,center,half=elev,s,h
    def elevation(p):
        i,j=px(p); return e[np.clip(j,0,1159),np.clip(i,0,999)]
    def unit(v):
        return v/np.maximum(1.e-8,np.linalg.norm(v,axis=-1,keepdims=True))
    def linear(rgb):
        return (np.array(rgb,dtype=np.float32)/255.)**2.2
    def positions(v):return np.column_stack([v[:,0],v[:,2],-v[:,1]])
    batches=collections.defaultdict(list)
    def mesh(mat,p,uv=None,color=None,normal=None):
        p=np.asarray(p,dtype=np.float32).reshape(-1,3,3)
        if not p.size:return
        if uv is None:uv=np.zeros(p.shape[:-1]+(2,))
        if normal is None:
            normal=unit(np.cross(p[:,1]-p[:,0],p[:,2]-p[:,0]))
            normal=np.repeat(normal[:,None,:],3,axis=1)
        if color is None:color=[255,255,255]
        colors=np.broadcast_to(linear(color),p.shape).copy()
        batches[mat].append((p,uv,colors,normal))
    def solid(p,color):mesh('pintura',p,color=color)
    def box(c,d,color,rot=0.):
        v=np.array([[a,b,h] for h in [-1,1] for b in [-1,1] for a in [-1,1]])*np.array(d)*.5
        v=turn(v,rot)+c
        faces=[]
        for a,b,c,d in [(0,1,5,4),(1,3,7,5),(3,2,6,7),(2,0,4,6),(4,5,7,6),(0,2,3,1)]:
            faces.extend([[a,b,c],[c,d,a]])
        solid(v[faces],color)
    def turn(v,angle):
        x=np.cos(angle);y=np.sin(angle)
        return v@np.array([[x,y,0],[-y,x,0],[0,0,1]])
    rng=np.random.default_rng(4349)

    # Apoios e cartazes também participam do mapa de colisão.
    extra=np.zeros_like(e,dtype=np.uint8)
    def block(a,b,thickness):cv2.line(extra,px(a),px(b),1,thickness)
    # Pórtico preso à barreira externa e ao canteiro, perpendicular à faixa original.
    red=[242,40,32]; black=[26,38,58]; white=[244,244,241]; gold=[255,188,33]
    def gate():
        rot=-.04279; anchor=np.array([46.93,.364,-.883])
        def place(x,y,h):return anchor+turn(np.array([x,y,h]),rot)
        for x in [-4.16,4.16]:
            block(place(x,0.,0),place(x,0.,0),8)
            box(place(x,0.,2.47),[.34,.40,5.32],black,rot)
            box(place(x,0.,.38),[.64,.73,1.03],red,rot)
            for z in (1.08,1.48,4.03,4.24):box(place(x,0.,z),[.354,.414,.10],white,rot)
        box(place(0,0.,5.06),[9.04,.43,1.14],black,rot)
        box(place(0,0.,5.64),[9.12,.50,.10],red,rot)
        box(place(0,0.,4.47),[9.10,.47,.082],red,rot)
        for k,offset in enumerate([-1.69,1.53]):
            v,idx=letters[k]
            pts=np.column_stack([v[:,0],-v[:,2],v[:,1]])*1.025
            solid((turn(pts,rot)+place(offset,-.226,5.08))[idx],white if not k else gold)
        for k in range(3):
            for j in range(4):
                if (k+j)%2:continue
                for x in [-4.20,3.60]:box(place(x+k*.30,-.223,4.64+.275*j),[.3,.04,.275],white,rot)
        for i in range(24):
            for j in range(3):
                if (i+j)%2==0:
                    box(place((i-11.5)*.36,.226,4.70+.36*j),[.36,.03,.36],white,rot)
        for x in [-.56,-.28,0,.28,.56]:
            box(place(x,-.10,4.30),[.26,.19,.3],black,rot)
            box(place(x,-.201,4.30),[.155,.041,.16],[61,236,130],rot)
    gate()
    # Setas do lado externo das curvas: plano voltado a quem chega.
    def chevron(s,dist,side):
        k=round(s/.40)%len(center)
        tangent=unit(center[k+1]-center[k-1])
        right=np.array([tangent[1],-tangent[0]])
        m=center[k]+right*side*(half[k]+dist)
        face=unit(center[k-14]-m)
        rot=np.arctan2(face[0],-face[1])
        base=np.r_[m,elevation(m)]
        def place(x,y,z):return base+turn(np.array([x,y,z]),rot)
        block(place(-1.,0.,0.),place(1.,0.,0.),3)
        for x in [-.86,.86]:box(place(x,.03,.64),[.09,.095,1.40],[74,78,88],rot)
        box(place(0,0,1.03),[2.24,.102,.78],black,rot)
        box(place(0,-.046,1.41),[2.24,.03,.036],gold,rot)
        box(place(0,-.046,.65),[2.24,.03,.036],gold,rot)
        for x in [-.63,0,.63]:
            sign=-side
            v=np.array([place(x+t*sign,-.062,1.03+z)for t,z in [(-.24,.303),(-.01,.303),(.235,0),(-.01,-.303),(-.24,-.303),(.005,0)]])
            f=np.array([[0,5,1],[1,5,2],[2,5,3],[3,5,4]])
            solid(v[f[:,::sign]],gold)
    for s,side in [(42,1),(67,1),(111,-1),(116,-1),(121,-1),(156,1),(168,1),(220,1),(231,1),(288,-1),(299,-1),(345,-1),(414,1),(430,1),(485,-1),(506,1)]:
        chevron(s,1.56,side)
    # Pneus de baixo custo: perfil oco com ombro e sulco.
    def tire(v,c):
        center=(v.max(0)+v.min(0))/2
        angle=np.linspace(0,np.pi*2,12)
        segments=[]
        for radius,h in [(.34,-.106),(.351,.07),(.326,.107),(.241,.105),(.242,-.095)]:
            segments.append(np.stack([radius*np.cos(angle),radius*np.sin(angle),angle*0+h],axis=1)+center)
        strips=np.stack(segments)
        for i in range(4):
            a,b=strips[i:i+2]
            triangles=np.vstack([np.stack([a[:-1],a[1:],b[:-1]],1),np.stack([a[1:],b[1:],b[:-1]],1)])
            color=np.array(c)*[.87,1.05,1,.42][i]
            solid(triangles,color)

    # Faixa da oficina ao fundo e placas traseiras com faixas refletivas.
    box([15.1,64.34,5.63],[37.35,.26,.21],red)
    box([15.1,64.34,7.59],[37.35,.26,.23],red)
    for i in range(18):
        x=-1.9+i*2.
        box([x,64.306,4.70],[1.74,.12,.72],[71,104,137])
        box([x,64.30,5.02],[1.74,.15,.06],[139,164,180])
    for k,ox in enumerate([10.96,19.01]):
        v,f=letters[k]
        pts=np.column_stack([v[:,0],-v[:,2],v[:,1]])*2.5+[ox,64.396,6.61]
        solid(pts[f],white if not k else gold)
    for x in [2,4,26,28]:
        for i in range(4):
            for j in range(3):
                if (i+j)%2==0:box([x+.44*i,64.411,6.12+j*.47],[.44,.09,.47],white)
    names={
      'racetrack':'pista','grass_terrain':'grama','green':'folhas','kerb_with_rubber':'zebra',
      'conc':'concreto','conc2':'concreto','Material #12932':'chegada','Material #5034':'pista',
      'grey_armc':'predios','darkgrey_armc':'predios','blue_armco':'predios','black_armco':'predios','black_armco.001':'predios',
      'armco_orange':'predios','fence':'cerca','truck_blue':'caminhoes','Body':'carreta','Semi_trailer.tga':'carga',
      'Trees_Sheet':'arvores','trailer_big':'carga','trailer_base':'plataforma','sign_lider':'placa',
      'MB_Sprinter_2014':'van','skids':'borracha','bitumen_line':'asfalto','Poster':'cartaz',
    }
    tints={
     'racetrack':[221,233,250],'Material #5034':[165,168,167],'grass_terrain':[196,246,202],
     'grey_armc':[213,221,235],'darkgrey_armc':[97,107,130],'blue_armco':[36,89,236],
     'black_armco':[41,45,55],'black_armco.001':[44,49,62],'armco_orange':[255,107,41],
     'Material #3906':[35,43,49],'Material #4867':[29,27,34],'Material #4879':white,'Material #3925':[26,27,33],
     'Material #5073':[198,204,214],'Material #12663':[56,48,47],
     'blue_tyre':[26,80,179],'red_tyre':[185,38,28],'white_tyre':[218,208,202],'black_tyre':[42,41,41],
     'red_metal_barrier':red,'white_metal_barrier':white,'road_marking_lined':[221,216,201],
     'road_marking_plane':white, 'glass_lights':[66,107,124], 'DW_glass':[34,74,113], 'DW_plastic':[246,244,235],
     'metal':[85,95,104],'marble_tiles':[45,52,62], 'concreto':[142,140,140], 'conc2':[168,166,157],
     'fence_pillar':[91,91,90],'Iron_cable_top':[109,117,132],'Lamp':[211,207,187],'lamp_1':[255,232,184],
     'lamp_2':[236,233,211],'Lamp_transparent':[255,240,219],'Pillar':[111,114,123],'Lamp.001':[247,232,192],
     'mat_0':[221,48,31],'mat_1':[30,29,39],'mat_2':[248,240,226],'wire':[26,32,49],
     'Vertical_Tank_Metallic':[233,236,230],'Open_Valve_Metallic':[206,44,38],'model_97.192__0':[67,95,134],
     'wheel':[33,32,38],'Tires':[33,32,39],'interior':[44,43,45],'backside':[115,113,117],
     'None':[30,30,38],'None_Industrial_betonHQ_png':[152,153,162],'material':[37,47,65],
    }
    # Ruído lento e sombras de contato, sem texturas adicionais em tempo real.
    shadow=np.zeros_like(e)
    for i,name,v,idx,uv,m,mt in obs:
        if not (name.startswith('WLL') or name.startswith('Fence') or 'lamp_post' in name or i in (44,23,846,849)):continue
        if i>=980:cv2.circle(shadow,px(v.mean(0)),4,1.,-1)
        else:draw(shadow,v,idx[v[idx,2].min(1)<1.25],1.)
    ao=.44*gaussian_filter(shadow,3)+.29*gaussian_filter(shadow,11)
    def tint_flat(vertices,c,grass):
        q=px(vertices); x=np.clip(q[...,0],0,999);y=np.clip(q[...,1],0,1159)
        d=1.-ao[y,x]
        if grass: d*= .954+.063*np.sin(x/21.)*np.cos(y/39.)+.063*np.cos(x/90.-y/10.)
        return d[...,None]*np.array(c)
    for i,name,v,idx,uv,m,mt in obs:
        if i in (132,40,41,42,43,22) or 5<=i<=17 or 112<=i<=120:continue
        if 69<=i<=107 and np.linalg.norm(v.mean(0)[:2])>90.:continue
        if i>=980:
            tire(v,np.array(tints[mt[0]])*rng.uniform(.87,1.04))
            continue
        if i==36:
            q=v[::4]
            keep=(np.abs(q[:,0]-9)<48)&(np.abs(q[:,1])<57)
            mask=np.repeat(keep,2)&(rng.random(len(idx))>.82)
            mask=np.repeat(mask[::2],2)
            idx=idx[mask];m=m[mask];uv=uv[mask]
        for j in np.unique(m):
            mat=mt[j]
            tex=names.get(mat,'pintura')
            color=tints.get(mat, [255,255,255] if tex!='pintura' else [126,136,155])
            sel=m==j
            p=v[idx[sel]].copy()
            uvp=uv[sel].copy()
            if i in (147,148,149):color=white;tex='pintura'
            if mat=='Trees_Sheet':
                color=np.array([203,233,183])*rng.uniform(.94,1.08)
            if mat in ('road_marking_lined','road_marking_plane'):p[:,:,2]+=.006
            if mat=='bitumen_line':p[:,:,2]+=.003
            if mat=='skids':p[:,:,2]+=.0015
            if mat.startswith('conc_t'):tex='concreto';color=[163,158,153]
            if mat.startswith('conc_plates'):
                if len(p)>100:
                    # Usar a tampa de cada lajota, eliminando o fundo e chanfros enterrados.
                    a=v[[4,5,7,6]]
                    p=a[[[0,1,2],[2,3,0]]]
                    if np.cross(p[0,1]-p[0,0],p[0,2]-p[0,0])[2]<0:p=p[:,::-1]
                    uvp=p[:,:,:2]*1.3
                tex='pedras'
                color=[132,133,132] if 'dark' in mat else [217,224,218]
            if tex in ('pista','grama','concreto','zebra','pedras'):
                color=tint_flat(p,color,tex=='grama')
            mesh(tex,p,uvp,color)
    # Um cinturão de árvores da própria pista fecha visualmente o pátio além da cerca.
    for i in range(158):
        a=2*np.pi*rng.random()
        r=(80+rng.uniform(0.,32.))
        x,y=(7+r*1.2*np.cos(a),r*np.sin(a))
        if x< -76:continue
        _,_,v,idx,uv,m,mt=obs[152]
        c=v.mean(0);c[2]=v[:,2].min()
        p=turn((v-c)*rng.uniform(1.2,2.6),a)+[x,y,-2.7]
        mesh('arvores',p[idx],uv,color=np.array([202,225,185])*rng.uniform(.85,1.13))
    # Uma superfície por material, todas as instâncias estáticas agrupadas.
    buf=bytearray()
    doc={'asset':{'version':'2.0','generator':'Farias League - Circuito Lider'},'buffers':[{}],'bufferViews':[],'accessors':[],'meshes':[],'nodes':[],'images':[],'textures':[],'materials':[],'scenes':[{'nodes':[]}],'scene':0}
    def view(payload, target=None):
        buf.extend(b'\x00'*(-len(buf)%4))
        d={'buffer':0,'byteOffset':len(buf),'byteLength':len(payload)}
        if target:d['target']=target
        doc['bufferViews'].append(d)
        buf.extend(payload)
        return len(doc['bufferViews'])-1
    def accessor(arr,typ,dtype='<f4',comp=5126,idx=False):
        d={'bufferView':view(np.asarray(arr,dtype=dtype).tobytes(),34963 if idx else 34962),'type':typ,'componentType':comp,'count':len(arr)}
        if not idx and typ=='VEC3' and comp==5126:d.update(min=arr.min(0).tolist(),max=arr.max(0).tolist())
        if comp==5121:d['normalized']=True
        doc['accessors'].append(d)
        return len(doc['accessors'])-1
    for name,parts in batches.items():
        p,uv,c,n=[np.concatenate(row,axis=0)for row in zip(*parts)]
        valid=(np.linalg.norm(n,axis=-1).min(1)>.01)
        p=positions(p[valid].reshape(-1,3))
        uv=uv[valid].reshape(-1,2)
        n=positions(n[valid].reshape(-1,3))
        c=c[valid].reshape(-1,3)
        uv[:,1]=1.-uv[:,1]
        if name=='pintura':uv[:]=0
        n=np.round(n,3)
        n=unit(n)
        c=np.rint(np.clip(c,0,1)*255)
        v,indices=np.unique(np.hstack([p,n,uv,c]).astype('<f4'),axis=0,return_inverse=True)
        indices=indices.ravel()
        pbr={'metallicFactor':0.,'roughnessFactor':.88}
        mat={'name':name,'pbrMetallicRoughness':pbr,'doubleSided':name in ('pintura','cerca','arvores','folhas','predios','grama','zebra','concreto','plataforma','carga','cartaz','placa')}
        attrs={'POSITION':accessor(v[:,:3],'VEC3'),'NORMAL':accessor(v[:,3:6],'VEC3'),
               'COLOR_0':accessor(np.column_stack([v[:,8:11],np.full(len(v),255)]),'VEC4','u1',5121)}
        if name!='pintura':
            img=next(Path('atlas').glob(name+'.*'))
            alpha=img.suffix=='.png'
            doc['images'].append({'name':name,'mimeType':'image/png' if alpha else 'image/jpeg','bufferView':view(img.read_bytes())})
            doc['textures'].append({'source':len(doc['images'])-1})
            pbr['baseColorTexture']={'index':len(doc['textures'])-1}
            attrs['TEXCOORD_0']=accessor(v[:,6:8],'VEC2')
            if alpha:
                if name=='borracha':
                    mat.update(alphaMode='BLEND')
                    pbr['baseColorFactor']=[.30,.35,.39,.66]
                else:
                    mat.update(alphaMode='MASK',alphaCutoff=.29 if name not in ('cerca','asfalto') else .43)
        doc['materials'].append(mat)
        ind=accessor(indices,'SCALAR','<u2' if len(v)<65536 else '<u4',5123 if len(v)<65536 else 5125,True)
        doc['meshes'].append({'name':name,'primitives':[{'attributes':attrs,'material':len(doc['materials'])-1,'indices':ind}]})
        doc['scenes'][0]['nodes'].append(len(doc['nodes']))
        doc['nodes'].append({'name':name,'mesh':len(doc['meshes'])-1})
        print(name,len(p)//3,len(v))
    buf.extend(b'\x00'*(-len(buf)%4))
    doc['buffers'][0]['byteLength']=len(buf)
    text=json.dumps(doc,separators=(',',':')).encode('utf8');text+=b' '*(-len(text)%4)
    Path('lider.glb').write_bytes(struct.pack('<4sII',b'glTF',2,28+len(text)+len(buf))+struct.pack('<I4s',len(text),b'JSON')+text+struct.pack('<I4s',len(buf),b'BIN\0')+buf)
    print('GLB %.3f MB, %d triangles'%(len(buf)/1e6,sum(len(p[0])for parts in batches.values()for p in parts)))

    source=data
    source |= cv2.dilate(extra,cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(11,11))).astype('<u2')<<15
    out['terrain']=base64.b64encode(zlib.compress(source.tobytes(),9)).decode('ascii')
    Path("final.json").write_text(json.dumps(out,separators=(',',':')))

    assert np.all((source[tuple(px(center).T[::-1])] & 32768) == 0)


if __name__ == "__main__":
    main()
