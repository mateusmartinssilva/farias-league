"""Etapas do Blender chamadas por make_lider.py (Blender 5.3, sem interface)."""
import sys
from pathlib import Path
import pickle

import bpy
import numpy as np
from mathutils import Vector

tmp = Path(sys.argv[-1])
bpy.ops.wm.read_factory_settings(use_empty=True)
if sys.argv[-2] == "preview":
    bpy.ops.import_scene.gltf(filepath=str(tmp/'lider.glb'))
    scene=bpy.context.scene
    world=scene.world=bpy.data.worlds.new("Circuito")
    world.use_nodes=True
    t=world.node_tree
    sky=t.nodes.new("ShaderNodeTexEnvironment")
    sky.image=bpy.data.images.load(str(tmp/'textures'/'DayInTheClouds4k.jpg'))
    bg=t.nodes.get('Background')
    t.links.new(sky.outputs[0],bg.inputs[0])
    bg.inputs[1].default_value=1.05
    bpy.ops.object.light_add(type='SUN')
    sun=bpy.context.object
    sun.data.energy=3.0
    sun.data.angle=.026
    sun.data.color=(1.,.86,.72)
    sun.rotation_euler=Vector((.77,.55,-1.)).to_track_quat('-Z','Y').to_euler()
    scene.render.engine='CYCLES'
    scene.cycles.samples=16
    scene.cycles.max_bounces=2
    scene.cycles.transparent_max_bounces=12
    scene.cycles.use_denoising=True
    scene.render.resolution_percentage=100
    scene.render.resolution_x=780
    scene.render.resolution_y=330
    scene.render.image_settings.file_format='JPEG'
    scene.render.image_settings.quality=94
    scene.view_settings.view_transform='AgX'
    scene.view_settings.look='AgX - Medium High Contrast'
    scene.view_settings.exposure=.46
    bpy.ops.object.camera_add()
    cam=bpy.context.object
    scene.camera=cam
    def preview(name,pos,focus,lens):
        cam.location=pos
        cam.rotation_euler=(Vector(focus)-Vector(pos)).to_track_quat('-Z','Y').to_euler()
        cam.data.lens=lens
        scene.render.filepath=str(tmp/(name+'.jpg'))
        bpy.ops.render.render(write_still=True)
    preview('preview',(31.,-19.5,7.4),(36.85,5.5,1.66),22.95)
else:


    # O FBX do ZIP traz as texturas com caminhos absolutos da máquina do autor.
    # Reassociamos apenas as imagens enviadas e usadas na versão de jogo.
    def convert(stem,name,res,alpha=False,exposure=0.):
        src=next((tmp/'textures').glob(stem))
        im=bpy.data.images.load(str(src))
        if im.size[0]>res:im.scale(res, int(im.size[1]*res/im.size[0]))
        s=bpy.context.scene
        s.render.image_settings.file_format='PNG' if alpha else 'JPEG'
        s.render.image_settings.color_mode='RGBA' if alpha else 'RGB'
        s.render.image_settings.quality=89
        s.render.image_settings.compression=80
        s.view_settings.view_transform='Standard'
        s.view_settings.look='None'
        s.view_settings.exposure=exposure
        im.save_render(str(tmp/'atlas'/(name+('.png' if alpha else '.jpg'))),scene=s)
    (tmp/'atlas').mkdir(exist_ok=True)
    convert('Concrete_Pavement*BaseColor*','pista',1024)
    convert('SuperGrass2.png','grama',768,False,1.2)
    convert('gr.png','folhas',192,True,.9)
    convert('Trees_Sheet_Diffuse.png','arvores',1024,True,.85)
    convert('monaco_curb12b.png','zebra',512,False,.3)
    convert('SuperConc.png','pedras',384)
    convert('cracked_concrete.png','concreto',512)
    convert('profiled sheet light gray.png','predios',384,False,.6)
    convert('LiderEarly22_81.png','caminhoes',384)
    convert('flatbedtrailer*','plataforma',256)
    convert('LiderEarly22_82.png','carreta',384)
    convert('Semi_trailer.png','carga',384,False,.55)
    convert('29.png','van',256)
    convert('Lider Sign 2K.jpeg','placa',512)
    convert('Metal-Fence-PNG-Transparent.png','cerca',384,True)
    convert('finish_line.png','chegada',1024,True)
    convert('skidsnew.png','borracha',256,True)
    convert('bitumen.png','asfalto',512,True)
    convert('qj9*','cartaz',384)

    # Os índices de objeto usados em make_lider são os desta revisão do FBX.
    bpy.ops.wm.fbx_import(filepath=str(tmp/'LiderEarly631.fbx'))
    bpy.context.view_layer.update()
    obs=[o for o in bpy.data.objects if o.type=='MESH']
    assert len(obs)==1306 and obs[150].name=='trackTRKASPH002', "FBX inesperado"
    def get_arr(seq, name, n, dtype=np.float32):
        data=np.empty((len(seq), n), dtype=dtype)
        seq.foreach_get(name,data.ravel())
        return data
    def read(o):
        d=o.data
        mat=np.array(o.matrix_world, dtype=np.float32)
        v=get_arr(d.vertices,'co',3)@mat[:3,:3].T + mat[:3,3]
        uv=get_arr(d.uv_layers.active.data,'uv',2) if d.uv_layers.active else np.zeros((len(d.loops),2),np.float32)
        idx=get_arr(d.loop_triangles,'vertices',3,np.int32)
        loops=get_arr(d.loop_triangles,'loops',3,np.int32)
        m=get_arr(d.loop_triangles,'material_index',1,np.int32).ravel()
        return v,idx,uv[loops],m
    volumes=[]
    for i,o in enumerate(obs):
        v,idx,uv,mat=read(o)
        m=[m.name if m else '' for m in o.data.materials]
        volumes.append((i,o.name,v,idx,uv,mat,m))
    with open(tmp/'track.pkl','wb') as f:
        pickle.dump(volumes,f)

    # Preserve intactos asfalto, zebras, pneus, guardas e marcações importantes.
    reduced={}
    for i,o in enumerate(obs):
        ratio=1.0
        if 844<=i<=849:ratio=.095
        if 850<=i<=854:ratio=.12
        if 27<=i<=35:ratio=.035
        if i in (133,134,135,136,151):ratio=.29
        if i==37:ratio=.05
        if i==111:ratio=.22
        if i in (18,19,38,39,130,131):ratio=.13
        if 69<=i<=107:ratio=.18
        if i in (147,148,149):ratio=.66
        if ratio==1.:continue
        mod=o.modifiers.new("Low","DECIMATE")
        mod.ratio=ratio
        mod.use_collapse_triangulate=True
    cache=bpy.context.evaluated_depsgraph_get()
    for i,o in enumerate(obs):
        if not o.modifiers:continue
        v,idx,uv,mat=read(o.evaluated_get(cache))
        mt=[m.name if m else '' for m in o.data.materials]
        reduced[i]=(i,o.name,v,idx,uv,mat,mt)
    print('triangles',len(reduced), sum(len(o[3])for o in reduced.values()))
    with open(tmp/'reduced.pkl','wb') as f:pickle.dump(reduced,f)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    texts=[]
    for i,(name,size,extrude) in enumerate([('FARIAS',1,.010),('LEAGUE',1,.010)]):
        bpy.ops.object.text_add()
        o=bpy.context.object
        o.data.body=name
        o.data.size=size
        o.data.align_x='CENTER'
        o.data.align_y='CENTER'
        o.data.space_character=1.07
        o.data.extrude=extrude
        o.data.resolution_u=3
        try:o.data.font=bpy.data.fonts.load(r"C:\Windows\Fonts\arialbi.ttf")
        except RuntimeError:pass
        bpy.ops.object.convert(target='MESH')
        v,idx,uv,m=read(bpy.context.object)
        texts.append((v,idx))
        print(name,v.min(0),v.max(0),len(idx))
    with open(tmp/'letters.pkl','wb') as f:pickle.dump(texts,f)
