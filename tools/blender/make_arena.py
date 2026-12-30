"""Gera a arena original do Farias League no Blender e exporta para assets/models/arena.glb.

Uso (o Claude roda isso, você não precisa):
  blender --background --factory-startup --python make_arena.py -- <saida.glb> [preview.png]

A forma é a mesma de scripts/arena_sdf.gd (física): retângulo de cantos arredondados,
rampas curvas chão/parede e parede/teto, teto e dois gols. Medidas em metros (uu * 0.01).
No Blender: X = largura, Y = comprimento, Z = altura. Na Godot: X, Y(altura), Z = -Y do Blender.
"""
import bpy, bmesh, sys, math, mathutils

UU = 0.01
HALF_X = 4096 * UU
HALF_Y = 5120 * UU
HEIGHT = 2044 * UU
CORNER_R = 1536 * UU
FILLET = 256 * UU
GOAL_HALF_W = 892.755 * UU
GOAL_H = 642.775 * UU
GOAL_DEPTH = 880 * UU
GOAL_FILLET = 200 * UU

CORNER_SEGS = 32
FILLET_SEGS = 16

argv = sys.argv[sys.argv.index("--") + 1:]
out = argv[0]
preview = argv[1] if len(argv) > 1 else None

bpy.ops.wm.read_factory_settings(use_empty=True)


def contour():
    """Contorno 2D do retângulo encolhido (pontos e normais para fora), anti-horário."""
    ax = HALF_X - FILLET
    ay = HALF_Y - FILLET
    rc = CORNER_R - FILLET
    pts = []
    corners = [(1, 1, 0.0), (-1, 1, 90.0), (-1, -1, 180.0), (1, -1, 270.0)]
    for sx, sy, a0 in corners:
        cx, cy = sx * (ax - rc), sy * (ay - rc)
        for k in range(CORNER_SEGS + 1):
            a = math.radians(a0 + 90.0 * k / CORNER_SEGS)
            n = (math.cos(a), math.sin(a))
            pts.append(((cx + rc * n[0], cy + rc * n[1]), n))
    return pts


def profile():
    """Perfil (afastamento para fora, altura) do chão até o teto."""
    r = FILLET
    prof = []
    for k in range(FILLET_SEGS + 1):
        t = math.radians(90.0 * k / FILLET_SEGS)
        prof.append((r * math.sin(t), r - r * math.cos(t)))
    for k in range(FILLET_SEGS + 1):
        t = math.radians(90.0 * k / FILLET_SEGS)
        prof.append((r * math.cos(t), HEIGHT - r + r * math.sin(t)))
    return prof


def build_arena_volume():
    bm = bmesh.new()
    cont = contour()
    prof = profile()
    cols = []
    for (c, n) in cont:
        col = []
        for (o, h) in prof:
            col.append(bm.verts.new((c[0] + n[0] * o, c[1] + n[1] * o, h)))
        cols.append(col)
    nc = len(cols)
    npf = len(prof)
    for i in range(nc):
        a = cols[i]
        b = cols[(i + 1) % nc]
        for j in range(npf - 1):
            vs = [a[j], b[j], b[j + 1], a[j + 1]]
            if len(set(vs)) == 4:
                try:
                    bm.faces.new(vs)
                except ValueError:
                    pass
    bm.faces.new([col[0] for col in cols][::-1])   # chão
    bm.faces.new([col[-1] for col in cols])        # teto
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new("ArenaVolume")
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new("Arena", me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def build_goal_volume(sign):
    y0 = HALF_Y - FILLET - GOAL_FILLET
    y1 = HALF_Y + GOAL_DEPTH
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        x = v.co.x * 2 * GOAL_HALF_W
        y = (y0 + y1) * 0.5 + v.co.y * (y1 - y0)
        z = GOAL_H * 0.5 + v.co.z * GOAL_H
        v.co = mathutils.Vector((x, sign * y, z))
    me = bpy.data.meshes.new("GoalVolume")
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new("Goal%d" % (1 if sign > 0 else 0), me)
    bpy.context.scene.collection.objects.link(ob)
    # Curvas internas do gol (mesmo raio de scripts/arena_sdf.gd)
    bev = ob.modifiers.new("Bevel", 'BEVEL')
    bev.width = GOAL_FILLET
    bev.segments = 10
    bev.profile = 0.5
    bev.affect = 'EDGES'
    bev.limit_method = 'NONE'
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.modifier_apply(modifier=bev.name)
    return ob


arena = build_arena_volume()
goals = [build_goal_volume(1), build_goal_volume(-1)]
bpy.context.view_layer.objects.active = arena
for g in goals:
    mod = arena.modifiers.new("Union", 'BOOLEAN')
    mod.operation = 'UNION'
    mod.solver = 'EXACT'
    mod.object = g
    bpy.ops.object.modifier_apply(modifier=mod.name)
for g in goals:
    bpy.data.objects.remove(g)

# Normais para dentro (vemos a arena por dentro)
bm = bmesh.new()
bm.from_mesh(arena.data)
bmesh.ops.reverse_faces(bm, faces=bm.faces)
bmesh.ops.triangulate(bm, faces=bm.faces)
bm.to_mesh(arena.data)
bm.free()

# Sombreamento: chão/teto/paredes retas planos, curvas suaves, quinas duras
bm = bmesh.new()
bm.from_mesh(arena.data)
bm.normal_update()
for f in bm.faces:
    f.smooth = abs(f.normal.z) < 0.999
for e in bm.edges:
    fs = e.link_faces
    sharp = False
    if len(fs) == 2:
        a, b = fs
        flat_a = abs(a.normal.z) > 0.999
        flat_b = abs(b.normal.z) > 0.999
        if flat_a != flat_b or a.normal.angle(b.normal) > math.radians(35):
            sharp = True
    e.smooth = not sharp
bm.to_mesh(arena.data)
bm.free()

mat = bpy.data.materials.new("Arena")
arena.data.materials.append(mat)

print("ARENA verts", len(arena.data.vertices), "faces", len(arena.data.polygons))
bpy.ops.object.select_all(action='DESELECT')
arena.select_set(True)
bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', export_yup=True, use_selection=True,
                          export_apply=True)
print("EXPORTED", out)

if preview:
    scn = bpy.context.scene
    scn.render.engine = 'BLENDER_EEVEE'
    scn.render.resolution_x = 1000
    scn.render.resolution_y = 600
    # material visível por fora: backface
    cam = bpy.data.objects.new('Cam', bpy.data.cameras.new('Cam'))
    scn.collection.objects.link(cam)
    scn.camera = cam
    cam.location = (70, -80, 70)
    cam.rotation_euler = (mathutils.Vector((0, 10, 0)) - cam.location).to_track_quat('-Z', 'Y').to_euler()
    cam.data.lens = 30
    sun = bpy.data.objects.new('Sun', bpy.data.lights.new('Sun', 'SUN'))
    sun.data.energy = 3
    sun.rotation_euler = (0.7, 0.3, 0.5)
    scn.collection.objects.link(sun)
    scn.render.filepath = preview
    bpy.ops.render.render(write_still=True)
