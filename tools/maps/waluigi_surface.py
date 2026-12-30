"""Recria a pista de colisão do Estádio Waluigi a partir do ZIP fornecido.
Uso: python tools/maps/waluigi_surface.py [arquivo.zip] (numpy, scipy).
"""
import base64
import io
import json
import sys
import xml.etree.ElementTree as ET
import zipfile
import zlib
from pathlib import Path

import numpy as np
from scipy.interpolate import CubicSpline
from scipy.ndimage import binary_opening, distance_transform_edt, gaussian_filter
from scipy.spatial import cKDTree

ROOT = Path(__file__).resolve().parents[2]
ZIP = Path(sys.argv[1]) if len(sys.argv) > 1 else next(ROOT.glob('*waluigi*.zip'))
def load():
 z=zipfile.ZipFile(ZIP); q=zipfile.ZipFile(io.BytesIO(z.read([s for s in z.namelist() if s.endswith(".zip")][0])))
 x=ET.fromstring(q.read([s for s in q.namelist() if s.endswith('.dae')][0]))
 for e in x.iter():e.tag=e.tag.split('}')[-1]
 return x
x=load()
def parse(g):
 a=g.find("mesh")
 v=np.fromstring(a.find("source/float_array").text,sep=" ").reshape(-1,3)
 tri=a.find('triangles')
 ids=np.fromstring(tri.find("p").text,dtype=int,sep=" ").reshape(-1,1+max(int(k.get("offset","0")) for k in tri.findall("input")))[:,0].reshape(-1,3)
 return v,ids
gs={g.get("name").split('__')[0]:parse(g) for g in x.findall(".//geometry")}
# Coordenadas da malha original X,Z seguindo a faixa de largada.
knots = [
(0,400),(0,120),(0,-300),(0,-635),(25,-850),(112,-1000),(260,-1070),(460,-1080),(680,-1080),(990,-1080),(1170,-1040),(1340,-925),(1415,-735),(1435,-515),(1435,-260),(1435,-20),(1420,200),(1340,420),(1200,535),(1020,555),(858,503),(735,397),(680,235),(675,55),(677,-220),(677,-490),(677,-700),(677,-843),(677,-1050),(677,-1307),(677,-1580),(680,-1870),(730,-2150),(835,-2445),(873,-2620),(835,-2750),(717,-2840),(538,-2910),(307,-2930),(90,-2820),(-175,-2750),(-500,-2720),(-772,-2700),(-1025,-2675),(-1210,-2595),(-1330,-2445),(-1370,-2240),(-1370,-1740),(-1370,-870),(-1370,0),(-1370,800),(-1365,1210),(-1325,1460),(-1180,1630),(-1010,1700),(-711,1720),(-375,1750),(0,1755),(390,1755),(770,1755),(1060,1755),(1240,1755),(1390,1810),(1465,1910),(1470,2040),(1360,2190),(1120,2290),(935,2360),(814,2460),(735,2650),(678,2870),(577,3050),(442,3145),(280,3190),(118,3145),(30,3035),(0,2880),(0,2660),(0,2380),(2,2110),(2,1953),(2,1737),(1,1500),(0,1230),(0,900),(0,610)]
def sample(K,step):
 p=np.array(K+[K[0]],float)
 d=np.r_[0.,np.linalg.norm(np.diff(p,axis=0),axis=1).cumsum()]
 spl=CubicSpline(d,p,bc_type='periodic')
 q=spl(np.linspace(0,d[-1],10001))
 d=np.r_[0.,np.linalg.norm(np.diff(q,axis=0),axis=1).cumsum()]
 n=round(d[-1]/step)
 q=CubicSpline(d,q,bc_type='periodic')(np.arange(n)*d[-1]/n)
 f=np.roll(q,-1,0)-np.roll(q,1,0);f/=np.linalg.norm(f,axis=1)[:,None]
 return q,f,d[-1]
def covers(v,t,X0=-2000,Z0=-3500,S=1,W=4001,H=7401):
 h=np.full((H,W),np.nan,np.float32)
 for tri in v[t]:
  a,b,c=tri;n=np.cross(b-a,c-a)
  if n[1]<np.linalg.norm(n)*.20 or n[1]<1e-6:continue
  x0,y0=np.maximum(0,np.ceil((tri[:,[0,2]].min(0)-[X0,Z0])*S).astype(int))
  x1,y1=np.minimum([W,H],np.floor((tri[:,[0,2]].max(0)-[X0,Z0])*S).astype(int)+1)
  if x1<=x0 or y1<=y0:continue
  x=np.arange(x0,x1)/S+X0
  z=np.arange(y0,y1)[:,None]/S+Z0
  def ck(a,b):return (a[0]-x)*(b[2]-z)-(a[2]-z)*(b[0]-x)<=1e-4
  m=ck(a,b)&ck(b,c)&ck(c,a)
  y=a[1]-((x-a[0])*n[0]+(z-a[2])*n[2])/n[1]
  tile=h[y0:y1,x0:x1]
  tile[m]=np.fmax(tile[m],y[m])
 return h

# Os dois caminhos se cruzam duas vezes. Duas camadas alinhadas permitem
# consultar o piso correto mesmo quando os carros têm o mesmo X e Z.
SCALE = .03
W,H=1001,1851
X,Z=np.arange(W)[None,:]*4-2000,np.arange(H)[:,None]*4-3500
def height(v,t):
 return covers(v,t,S=.25,W=W,H=H)

a = height(*gs["Road_Main00"])
v,t=gs["Road_Main01"]
center=v[t].mean(1)
ramp=(abs(center[:,0])<220)&(center[:,2]<2450)&(center[:,2]>1945)&(center[:,1]>165)
b,c=height(v,t[~ramp]),height(v,t[ramp])
lower=np.fmax(a,b)
cross=(abs(X)<320)&(Z>1380)&(Z<2060)
lower[cross]=b[cross]
upper=np.fmax(a,np.fmax(b,c))
# As plataformas ligam os saltos, sem voo. Os perfis são usados também
# para montar os tabuleiros visuais no jogo.
bridges=[[677,-843.14,-1307.5,268.17,271,22,120,120],[2,1952.5,1736.6,274.90,257,9,116,142]]
for x,z0,z1,y0,y1,arch,w0,w1 in bridges:
 u=(Z-z0)/(z1-z0)
 span=(u>=0)&(u<=1)&(abs(X-x)<200)
 deck=np.where(abs(X-x)<=w0+(w1-w0)*u,y0+(y1-y0)*u+arch*np.sin(np.pi*u),np.nan)
 upper[span]=deck[span]

q,f,length=sample(knots,.35/SCALE)
step=length*SCALE/len(q)
s=np.arange(len(q))*step
width=np.interp(s,[0,28,40,160,168,175,207,217,235,260,300,330,407,439,450,473,495,515,552,579,594,609,615,623,631,645,663],
                  [4.2,4.2,4.4,4,3.7,3.2,3.2,3.0,3.5,4,4,5.3,5.3,3.9,4,4,4,3.7,4.3,4,3.5,3,3,3,3,4.2,4.2])
def widen_dirt(flags, raw, y, mask, j, i, k, margin):
 # Nas curvas o traçado não fica no meio da terra. Aproveite o piso que
 # existe de cada lado, reduzindo a folga nas entradas e sob as pontes.
 at=s[mask][k]
 extra=np.interp(at,[20,32,50,57,65,73,145,162,209,219,451,463,478,490,586,597],
                   [0,1,1,0,0,1,1,0,0,1,1,0,0,1,1,0])*2.1
 x,z=np.rint((q[mask][k]+[2000,3500])/4).astype(int).T
 rise=np.abs(y[j,i]-y[z,x])*SCALE
 grade=np.hypot(*np.gradient(gaussian_filter(y,2.5),4.0))[j,i]
 clearance=distance_transform_edt(np.isfinite(raw))[j,i]*4*SCALE
 # Afastar o centro do carro da borda da malha e das paredes de terra.
 # Remover saliências estreitas demais para manobrar com um kart.
 valid=flags!=32768
 valid[j,i]|=(margin+extra>=-.38)&(clearance>=.42)&(rise<2.)&(grade<1.05)
 a,b=np.ogrid[-7:8,-7:8]
 valid=binary_opening(valid,structure=a*a+b*b<=49)
 free=valid[j,i]
 road=free&(margin+extra>=.5)&(clearance>=.95)&(rise<1.2)&(grade<.68)
 flags[j[free],i[free]]&=16384
 flags[j[road],i[road]]=16384

def bake(raw,mask,widen=False):
 gap,near=distance_transform_edt(~np.isfinite(raw),return_indices=True)
 y=gaussian_filter(raw[tuple(near)],.75)
 packed=np.clip(np.rint(y*SCALE*1000),0,16383).astype('<u2')
 # Só mede a distância ao eixo na área da faixa. Conservar o relevo
 # fora da pista também permite que a câmera evite raspar no chão.
 j,i=np.nonzero(gap<2.5)
 d,k=cKDTree(q[mask]).query(np.column_stack((X[0,i],Z[j,0])))
 margin=width[mask][k]-d*SCALE
 flags=np.full((H,W),32768,dtype='<u2')
 flags[j,i]=np.where(margin>=.50,16384,np.where(margin>=-.38,0,32768))
 if widen:
  widen_dirt(flags,raw,y,mask,j,i,k,margin)
 return packed|flags

low=bake(lower,(s<170)|((s>203)&(s<603))|(s>636),widen=True)
high=bake(upper,((s>160)&(s<213))|((s>593)&(s<646)))
def assess(offset):
 points=q+np.column_stack((-f[:,1],f[:,0]))*offset/SCALE
 x,z=np.rint((points+[2000,3500])/4).astype(int).T
 elevated=((s>165)&(s<208))|((s>598)&(s<641))
 cells=np.where(elevated,high[z,x],low[z,x])
 y=(cells&16383).astype(float)*.001
 jumps=np.abs(y-np.roll(y,1))
 print('lateral',offset,'fora da pista',np.round(s[cells>=32768][:12],1),'maior desnível',round(jumps.max(),3),'em',round(s[jumps.argmax()],2),'picos',np.round(s[jumps>.45][:25],1))
 if offset==0:
  assert np.all((cells&16384)!=0) and jumps.max()<.55

grid=[[(-1 if n%2==0 else 1)*1.35,14+(n//2)*2.65,0,-1] for n in range(6)]
data=dict(step=step,samples=np.round(np.column_stack((q*SCALE,width)),5).flatten().tolist(),grid=grid,bridges=bridges,
          terrain=base64.b64encode(zlib.compress(low.tobytes()+high.tobytes(),9)).decode())
for bias in [-2,2,0]: assess(bias)
(ROOT/'assets/kart/track/waluigi.json').write_text(json.dumps(data,separators=(',',':'))+'\n',encoding='utf-8')
