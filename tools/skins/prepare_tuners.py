"""Gera as skins dos dois cupês a partir dos ZIPs fornecidos.

blender -b --factory-startup --disable-autoexec -t 3 -P tools/skins/prepare_tuners.py -- pasta_dos_zips skins
"""

from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
import sys
import json
import struct

import bpy
import numpy as np
from mathutils import Matrix, Vector


MODELS = {
    'toyota_supra': '1994-toyota-supra-mk-iv-bomex-fast-furious.zip',
    'mazda_rx7': '1997-veilside-fortune-mazda-rx-7-fd-tokyo-drift.zip',
}


def load(source, work):
    with ZipFile(source) as archive:
        nested = next(n for n in archive.namelist() if n.endswith('.zip'))
        with ZipFile(BytesIO(archive.read(nested))) as pack:
            for name in pack.namelist():
                path = work / Path(name).name
                if path.suffix.lower() == '.fbx':
                    fbx = path
                if path.suffix.lower() in ('.fbx', '.png'):
                    path.write_bytes(pack.read(name))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.fbx_import(filepath=str(fbx))
    bpy.context.view_layer.update()


def solid(name, color, roughness=.44, metallic=0.0):
    mat = bpy.data.materials.new(name)
    if mat.node_tree is None:
        mat.use_nodes = True
    bs = mat.node_tree.nodes['Principled BSDF']
    bs.inputs["Base Color"].default_value = (*color, 1.0)
    bs.inputs["Roughness"].default_value = roughness
    bs.inputs["Metallic"].default_value = metallic
    return mat


def refine(mat):
    # Paint é reservado pelo carregador para a pintura do time.
    name = mat.name
    if "Paint" in name:
        mat.name = "Livery"
    bs = mat.node_tree.nodes['Principled BSDF']
    rim = 'Wheel' in name
    gloss = 'Paint' in name or 'Light' in name
    for socket in ('Normal', 'Alpha', 'Emission Color'):
        for link in list(bs.inputs[socket].links):
            mat.node_tree.links.remove(link)
    bs.inputs['Alpha'].default_value = 1
    bs.inputs['Roughness'].default_value = .28 if gloss else (.39 if rim else .54)
    bs.inputs['Metallic'].default_value = .26 if gloss or rim else .06
    if 'Paint' in name and 'Mazda' in name:
        bs.inputs['Base Color'].default_value = (1., .146, .002, 1)
    if 'Badge' in name or 'swatch' in name:
        tex = next((n for n in mat.node_tree.nodes if n.type == 'TEX_IMAGE'), None)
        if tex:
            mat.node_tree.links.new(tex.outputs['Alpha'], bs.inputs['Alpha'])
            mat.surface_render_method = 'BLENDED'


def join(parts, name):
    bpy.ops.object.select_all(action='DESELECT')
    for obj in parts:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    body = bpy.context.object
    body.name = name
    bpy.ops.object.material_slot_remove_unused()
    return body


def simplify(obj, ratio):
    if len(obj.data.polygons) < 200 or ratio >= 1:
        return
    bpy.context.view_layer.objects.active = obj
    mod = obj.modifiers.new("Simplify", "DECIMATE")
    mod.ratio = ratio
    mod.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=mod.name)


def wheel_well(shell, origin, material):
    # Os vãos atrás das rodas eram vazados de um lado ao outro.
    # O forro é fixo e fica além do curso de esterço da roda.
    x, y, z = origin
    behind = .216 if x > 0 else -.216
    bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=z*.95, depth=.003,
                                        rotation=(0,1.57079632679,0),
                                        location=(behind,y,z))
    cap = bpy.context.object
    for v in cap.data.vertices:
        v.co.x = min(v.co.x, z - .123)
    cap.data.materials.append(material)
    shell.append(cap)


def prepare(mazda):
    parts = []
    wheel_ids = set()
    for obj in list(bpy.data.objects):
        if obj.type != "MESH" or not obj.data.polygons:
            continue
        m = obj.data.materials[0].name
        if any(tag in obj.name for tag in ('Engine_Geo', 'Interior_Geo', 'SeatBelt', 'UnderLighting')):
            continue
        matrix = obj.matrix_world.copy()
        if 'Wheel' in m:
            wheel_ids.add(obj)
            if mazda:
                # As rodas do RX-7 foram exportadas com Y para baixo.
                matrix = Matrix.Rotation(-1.57079632679, 4, 'X') @ matrix
        obj.parent = None
        obj.matrix_world = Matrix.Identity(4)
        obj.data.transform(Matrix.Rotation(3.14159265359, 4, 'Z') @ matrix)
        if matrix.determinant() < 0:
            obj.data.flip_normals()
        obj.data.update()
        parts.append(obj)
    for obj in list(bpy.data.objects):
        if obj not in parts:
            bpy.data.objects.remove(obj, do_unlink=True)
    bpy.context.view_layer.update()
    corners = np.array([v[:] for p in parts for v in p.bound_box])
    low, high = corners.min(0), corners.max(0)
    center = (low + high) * .5
    center[2] = low[2]
    norm = Matrix.Scale(2 / (high[1] - low[1]), 4) @ Matrix.Translation(-Vector(center))
    print('SIZE', low, high, flush=True)
    for mat in list(bpy.data.materials):
        if mat.node_tree:
            refine(mat)
    black = solid("Trim", (.013, .017, .025), .50)
    glass = solid("Glass", (.021, .041, .066), .18, .31)
    team = solid("BrakePaint", (1.0, .16, .04), .32, .4)
    ruby = solid('RedLens', (.78, .008, .011), .19, .23)
    amber = solid('AmberLens', (1., .195, .006), .20, .23)
    for lens in (ruby, amber):
        bs = lens.node_tree.nodes['Principled BSDF']
        bs.inputs['Emission Color'].default_value = bs.inputs['Base Color'].default_value
        bs.inputs['Emission Strength'].default_value = .22
    bore = solid('Outlet', (.003, .004, .005), .94)
    shell = []
    wheels = []
    for obj in parts:
        data = obj.data
        data.transform(norm)
        data.update()
        if obj in wheel_ids:
            a = np.asarray([v.co[:] for v in data.vertices])
            pivot = Vector((a.min(0) + a.max(0)) * .5)
            obj.name = 'Wheel' + ('F' if pivot.y > 0 else 'B') + ('L' if pivot.x < 0 else 'R')
            data.transform(Matrix.Translation(-pivot))
            obj.location = pivot
            simplify(obj, .40)
            wheels.append(obj)
            continue
        if 'Window' in obj.name:
            # Retém as lentes coloridas dos piscas e lanternas. O vidro da
            # cabine é opaco para dispensar a malha interna na partida.
            import bmesh
            base = len(data.materials)
            for material in (glass, ruby, amber):
                data.materials.append(material)
            bm = bmesh.new()
            bm.from_mesh(data)
            remove = []
            for f in bm.faces:
                x, y, z = f.calc_center_median()
                slot = data.materials[f.material_index].name
                if slot in ('red_glass', 'orange_glass'):
                    f.material_index = base + (1 if slot == 'red_glass' else 2)
                elif 'Inside' in obj.name or y > .69 or y < -.804 or z < .308:
                    remove.append(f)
                elif slot == 'glass_surr':
                    # A peça acompanha o vidro por fora. Evita sobreposição
                    # no decalque do topo do para-brisa do RX-7.
                    continue
                else:
                    f.material_index = base
            if mazda:
                trim = {v for face in bm.faces
                        if data.materials[face.material_index].name == 'glass_surr'
                        for v in face.verts}
                for v in trim:
                    v.co.z += .0015
            bmesh.ops.delete(bm, geom=remove, context='FACES')
            bm.to_mesh(data)
            bm.free()
            data.update()
        if 'Coloured_Geo' in obj.name:
            data.materials.append(bore)
            x0,y0,z0 = (.2415,-.9388,.1482) if mazda else (-.2344,-.9862,.134)
            for f in data.polygons:
                x,y,z = f.center
                if y < y0+.057 and y > y0+.003 and (x-x0)**2+(z-z0)**2 < .023**2:
                    f.material_index = len(data.materials)-1
        mat = data.materials[0]
        if 'Base_' in mat.name or 'Grille' in mat.name or 'Carbon' in mat.name:
            data.materials[0] = black
        if 'CalliperGloss' in mat.name:
            data.materials[0] = team
        ratio = .40
        if 'Grille' in obj.name or 'Carbon' in obj.name:
            ratio = .28
        if 'Window' in obj.name or 'Light' in obj.name:
            ratio = .6
        simplify(obj, ratio)
        shell.append(obj)
    # Fundo da ponteira sem adicionar outro material visível à distância.
    xyz = (.2415,-.919,.1482) if mazda else (-.2344,-.965,.1340)
    bpy.ops.mesh.primitive_cylinder_add(vertices=18, radius=.022, depth=.002,
                                        rotation=(1.57079632679,0,0), location=xyz)
    cap = bpy.context.object
    cap.data.materials.append(bore)
    shell.append(cap)
    assert len(wheels) == 4
    for wheel in wheels:
        wheel_well(shell, wheel.location, black)
    body = join(shell, "Body")
    for obj in wheels + [body]:
        # Remove triângulos duplicados após a simplificação.
        obj.data.validate(verbose=False, clean_customdata=False)
        assert not obj.data.validate(verbose=False, clean_customdata=False)
        obj.data.update()
        print(obj.name, tuple(obj.location), len(obj.data.loop_triangles), list(m.name for m in obj.data.materials))
    bpy.ops.object.select_all(action='SELECT')


def tint(path):
    # Ajusta a pintura no material, conservando o UV e os PNG originais.
    data = path.read_bytes()
    n = struct.unpack_from("<I", data, 12)[0]
    info = json.loads(data[20:20+n])
    for mat in info['materials']:
        name = mat['name']
        rgb = None
        if '3DWheel' in name:
            rgb = [.53, .54, .57]
        elif 'Coloured_' in name:
            rgb = [.64, .65, .67]
        elif 'LightA_' in name:
            rgb = [.55, .57, .61]
        elif name == 'Livery' and 'supra' in path.name:
            rgb = [.91, .69, .86]
        if rgb:
            mat['pbrMetallicRoughness']['baseColorFactor'] = rgb + [1.]
        if mat.get('alphaMode') == 'BLEND':
            mat['alphaMode'] = 'MASK'
            mat['alphaCutoff'] = .5
    chunk = json.dumps(info, separators=(',', ':')).encode('utf-8')
    chunk += b' ' * (-len(chunk)%4)
    size = len(data) - n + len(chunk)
    path.write_bytes(struct.pack('<4sIII4s', b'glTF', 2, size, len(chunk), b'JSON') +
                     chunk + data[20+n:])


def main():
    root, dest = (Path(arg).resolve() for arg in sys.argv[sys.argv.index('--')+1:])
    for name, source in MODELS.items():
        with TemporaryDirectory(prefix='FariasTuner-') as temp:
            load(root/source, Path(temp))
            prepare(name == 'mazda_rx7')
            bpy.ops.export_scene.gltf(filepath=str(dest/(name+'.glb')), export_format='GLB',
                                      export_yup=True, export_animations=False, export_cameras=False,
                                      export_lights=False, export_image_format='AUTO', use_selection=True)
            tint(dest/(name+'.glb'))


if __name__ == '__main__':
    main()
