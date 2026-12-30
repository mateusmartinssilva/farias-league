"""Gera as skins Corsa Wind 2001, Fox Comfortline 2018 e C4 hatch (Pallas) a partir de perfis.

Uso (headless):
  blender --background --factory-startup --python tools/blender/make_cars.py -- <pasta_saida> [render] [carro]

Cada carro é montado por "estações" ao longo do comprimento: em cada uma há a altura do fundo,
da linha de cintura (capô/porta-malas), do teto e as larguras. As seções são ligadas num casco
fechado; as caixas de roda são recortadas com boolean; vidros e colunas recebem material pelo
lugar da face. Faróis, grade, lanternas etc. são "colados" na superfície com raycast.
Frente do carro para +Y (no glTF/Godot vira -Z), lado esquerdo em -X.

Materiais: "Body" (cor real do carro), "Glass", "Trim" (plástico preto), "Tire", "Rim",
"Light", "Tail", "Chrome", "PaintAccent" (detalhes que o jogo pinta com a cor do time).
"""
import bpy
import bmesh
import math
import os
import sys
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree


def interp(table, t):
    """Interpolação cúbica monótona (sem ondular entre os pontos)."""
    xs = [a for a, _ in table]
    ys = [b for _, b in table]
    n = len(xs)
    if t <= xs[0]:
        return ys[0]
    if t >= xs[-1]:
        return ys[-1]
    d = [(ys[i + 1] - ys[i]) / (xs[i + 1] - xs[i]) for i in range(n - 1)]
    m = [d[0]] + [0.0 if d[i - 1] * d[i] <= 0 else (d[i - 1] + d[i]) / 2 for i in range(1, n - 1)] + [d[-1]]
    for i in range(n - 1):
        if d[i] == 0:
            m[i] = m[i + 1] = 0.0
        else:
            a, b = m[i] / d[i], m[i + 1] / d[i]
            s = a * a + b * b
            if s > 9:
                k = 3 / math.sqrt(s)
                m[i], m[i + 1] = k * a * d[i], k * b * d[i]
    for i in range(n - 1):
        if t <= xs[i + 1]:
            h = xs[i + 1] - xs[i]
            u = (t - xs[i]) / h
            h00 = 2 * u ** 3 - 3 * u ** 2 + 1
            h10 = u ** 3 - 2 * u ** 2 + u
            h01 = -2 * u ** 3 + 3 * u ** 2
            h11 = u ** 3 - u ** 2
            return h00 * ys[i] + h10 * h * m[i] + h01 * ys[i + 1] + h11 * h * m[i + 1]
    return ys[-1]


CARS = {
    "corsa_wind": dict(
        name="Corsa Wind 2001",
        length=3.73, half_w=0.805, roof_half_w=0.58, glass_half_w=0.74,
        wheel_r=0.285, tire_w=0.17, wheel_t=(0.153, 0.807),
        body=(0.92, 0.92, 0.90), metallic=0.0, rough=0.22,
        rims="steel",
        bottom=[(0.0, 0.34), (0.035, 0.22), (0.965, 0.22), (1.0, 0.33)],
        belt=[(0.0, 0.80), (0.02, 0.90), (0.06, 0.93), (0.55, 0.91), (0.66, 0.885), (0.80, 0.82), (0.93, 0.73), (0.985, 0.64), (1.0, 0.56)],
        roof=[(0.0, 0.80), (0.02, 0.92), (0.05, 1.20), (0.10, 1.34), (0.18, 1.385), (0.42, 1.39), (0.50, 1.36), (0.66, 0.885), (1.0, 0.56)],
        plan=[(0.0, 0.84), (0.025, 0.95), (0.08, 0.995), (0.12, 1.0), (0.88, 1.0), (0.95, 0.95), (0.985, 0.86), (1.0, 0.76)],
        glass_from=0.035, glass_to=0.66, rear_glass_to=0.11, wind_from=0.50,
        pillars=[(0.035, 0.155, "Body"), (0.39, 0.415, "Trim"), (0.62, 0.66, "Trim")],
        side_strip=(0.57, 0.045),  # altura e espessura do friso preto lateral
        head=dict(w=0.32, h=0.14, x=0.53, z=0.565, mat="Light", round=True),
        grille=dict(w=0.40, h=0.075, z=0.555, mat="Trim", bars=0),
        bumper_strip=dict(z=0.43, h=0.05),
        lower=dict(w=0.70, h=0.07, z=0.27),
        tail=dict(kind="vertical", w=0.17, h=0.30, x=0.66, dz=-0.13),
        plate_f_z=0.33, plate_r_z=0.68,
    ),
    "fox_2018": dict(
        name="Fox Comfortline 2018",
        length=3.82, half_w=0.82, roof_half_w=0.66, glass_half_w=0.77,
        wheel_r=0.305, tire_w=0.19, wheel_t=(0.157, 0.804),
        body=(0.66, 0.67, 0.69), metallic=0.85, rough=0.3,
        rims="alloy5",
        bottom=[(0.0, 0.36), (0.035, 0.23), (0.965, 0.23), (1.0, 0.32)],
        belt=[(0.0, 0.93), (0.015, 0.99), (0.05, 1.01), (0.58, 0.99), (0.67, 0.965), (0.80, 0.91), (0.93, 0.83), (0.985, 0.76), (1.0, 0.70)],
        roof=[(0.0, 0.93), (0.012, 1.03), (0.035, 1.40), (0.07, 1.515), (0.14, 1.54), (0.45, 1.545), (0.52, 1.52), (0.67, 0.965), (1.0, 0.70)],
        plan=[(0.0, 0.90), (0.02, 0.97), (0.06, 1.0), (0.90, 1.0), (0.96, 0.96), (0.99, 0.90), (1.0, 0.84)],
        glass_from=0.02, glass_to=0.67, rear_glass_to=0.08, wind_from=0.52,
        pillars=[(0.02, 0.15, "Body"), (0.365, 0.39, "Trim"), (0.63, 0.67, "Trim")],
        side_strip=None,
        head=dict(w=0.40, h=0.17, x=0.54, z=0.665, mat="Light", round=False),
        grille=dict(w=0.66, h=0.12, z=0.655, mat="Trim", bars=2),
        bumper_strip=None,
        lower=dict(w=0.85, h=0.15, z=0.42),
        fog=dict(x=0.62, z=0.40),
        tail=dict(kind="horizontal", w=0.30, h=0.15, x=0.55, dz=-0.03),
        plate_f_z=0.47, plate_r_z=0.52,
    ),
    "c4_pallas": dict(
        name="C4 hatch (Pallas)",
        length=4.27, half_w=0.88, roof_half_w=0.63, glass_half_w=0.80,
        wheel_r=0.315, tire_w=0.205, wheel_t=(0.171, 0.782),
        body=(0.03, 0.03, 0.035), metallic=0.6, rough=0.15,
        rims="alloy10",
        bottom=[(0.0, 0.32), (0.035, 0.21), (0.965, 0.21), (1.0, 0.30)],
        belt=[(0.0, 0.86), (0.02, 0.96), (0.06, 0.99), (0.30, 0.96), (0.60, 0.90), (0.72, 0.86), (0.85, 0.78), (0.95, 0.68), (0.99, 0.60), (1.0, 0.54)],
        roof=[(0.0, 0.86), (0.02, 1.00), (0.08, 1.25), (0.18, 1.41), (0.36, 1.46), (0.48, 1.44), (0.72, 0.86), (1.0, 0.54)],
        plan=[(0.0, 0.88), (0.025, 0.96), (0.08, 1.0), (0.88, 1.0), (0.95, 0.94), (0.985, 0.86), (1.0, 0.78)],
        glass_from=0.02, glass_to=0.72, rear_glass_to=0.15, wind_from=0.48,
        pillars=[(0.02, 0.17, "Body"), (0.425, 0.45, "Trim"), (0.68, 0.72, "Trim")],
        side_strip=(0.50, 0.025),
        side_strip_mat="Chrome",
        head=dict(w=0.40, h=0.13, x=0.55, z=0.55, mat="Light", round=False, swept=True),
        grille=dict(w=0.62, h=0.06, z=0.50, mat="Trim", bars=1, chevron=True),
        bumper_strip=None,
        lower=dict(w=0.95, h=0.15, z=0.36),
        fog=dict(x=0.66, z=0.36),
        tail=dict(kind="boomerang", w=0.13, h=0.42, x=0.70, dz=0.04),
        spoiler=True,
        plate_f_z=0.42, plate_r_z=0.55,
    ),
}

SLOTS = ["Body", "Glass", "Trim", "Tire", "Rim", "Light", "Tail", "Amber", "PaintAccent", "Plate", "Chrome"]


# ---------------------------------------------------------------- materiais

def mat(name, color, metallic=0.0, rough=0.5, emit=None, emit_s=1.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = rough
    if emit is not None:
        bsdf.inputs["Emission Color"].default_value = (*emit, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emit_s
    m.diffuse_color = (*color, 1.0)
    return m


def make_materials(cfg):
    return {
        "Body": mat("Body", cfg["body"], cfg["metallic"], cfg["rough"]),
        "Glass": mat("Glass", (0.02, 0.025, 0.03), 0.3, 0.05),
        "Trim": mat("Trim", (0.02, 0.02, 0.022), 0.0, 0.65),
        "Tire": mat("Tire", (0.015, 0.015, 0.015), 0.0, 0.9),
        "Rim": mat("Rim", (0.75, 0.76, 0.78), 0.9, 0.25),
        "Light": mat("Light", (0.42, 0.47, 0.53), 0.95, 0.05, emit=(0.75, 0.82, 0.95), emit_s=0.25),
        "Tail": mat("Tail", (0.6, 0.02, 0.02), 0.2, 0.15, emit=(0.6, 0.0, 0.0), emit_s=0.6),
        "Amber": mat("Amber", (0.95, 0.5, 0.05), 0.2, 0.2),
        "PaintAccent": mat("PaintAccent", (0.1, 0.35, 1.0), 0.4, 0.35),
        "Plate": mat("Plate", (0.9, 0.9, 0.9), 0.0, 0.5),
        "Chrome": mat("Chrome", (0.9, 0.9, 0.92), 1.0, 0.08),
    }


# ---------------------------------------------------------------- casco

def section(cfg, t):
    pf = interp(cfg["plan"], t)
    w = cfg["half_w"] * pf
    zb = interp(cfg["bottom"], t)
    zbelt = interp(cfg["belt"], t)
    zroof = max(interp(cfg["roof"], t), zbelt)
    gw = cfg["glass_half_w"] * pf
    rw = cfg["roof_half_w"] * pf
    h = zroof - zbelt
    sh = zbelt - zb
    return [
        (w * 0.84, zb),
        (w * 0.95, zb + 0.04),
        (w * 0.993, zb + sh * 0.30),
        (w, zb + sh * 0.62),
        (w * 0.985, zbelt - 0.035),
        (w * 0.95, zbelt),
        (gw, zbelt + h * 0.04),
        (gw + (rw - gw) * 0.55, zbelt + h * 0.60),
        (rw, zroof - min(0.035, h * 0.25)),
        (rw * 0.82, zroof),
    ]


def build_hull(cfg, mats):
    L = cfg["length"]
    n_st = 120
    ts = [i / (n_st - 1) for i in range(n_st)]
    bm = bmesh.new()
    rings = []
    half = len(section(cfg, 0.5))
    for t in ts:
        y = (t - 0.5) * L
        side = section(cfg, t)
        pts = side + [(-x, z) for (x, z) in reversed(side)]
        rings.append([bm.verts.new((x, y, z)) for (x, z) in pts])
    n = len(rings[0])
    slot = {name: i for i, name in enumerate(SLOTS)}
    for i in range(n_st - 1):
        tm = (ts[i] + ts[i + 1]) * 0.5
        for j in range(n):
            j2 = (j + 1) % n
            f = bm.faces.new((rings[i][j], rings[i][j2], rings[i + 1][j2], rings[i + 1][j]))
            k = j if j < half else (n - 1 - j)
            k2 = j2 if j2 < half else (n - 1 - j2)
            m = "Body"
            if j == n - 1:
                m = "Trim"  # fundo
            elif k == half - 1 and k2 == half - 1:
                if cfg["wind_from"] < tm < cfg["glass_to"] or cfg["glass_from"] < tm < cfg["rear_glass_to"]:
                    m = "Glass"
            elif min(k, k2) >= 6:
                if cfg["glass_from"] < tm < cfg["glass_to"]:
                    m = "Glass"
                    for (a, b, pm) in cfg["pillars"]:
                        if a < tm < b:
                            m = pm
            f.material_index = slot[m]
    f0 = bm.faces.new(list(reversed(rings[0])))
    f1 = bm.faces.new(rings[-1])
    f0.material_index = f1.material_index = slot["Body"]
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new("BodyMesh")
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new("Body", me)
    bpy.context.collection.objects.link(ob)
    for name in SLOTS:
        me.materials.append(mats[name])
    return ob


def wheel_positions(cfg):
    L = cfg["length"]
    out = {}
    for t, tag in [(cfg["wheel_t"][1], "F"), (cfg["wheel_t"][0], "B")]:
        y = (t - 0.5) * L
        x = cfg["half_w"] - cfg["tire_w"] * 0.5 - 0.025
        for sx, s in [(-1, "L"), (1, "R")]:
            out["Wheel" + tag + s] = Vector((sx * x, y, cfg["wheel_r"]))
    return out


def apply_boolean(body, cutter):
    mod = body.modifiers.new("arch", "BOOLEAN")
    mod.operation = "DIFFERENCE"
    mod.solver = "EXACT"
    mod.object = cutter
    dg = bpy.context.evaluated_depsgraph_get()
    ev = body.evaluated_get(dg)
    me = bpy.data.meshes.new_from_object(ev)
    old = body.data
    body.modifiers.clear()
    body.data = me
    bpy.data.meshes.remove(old)


def cyl_mesh(name, r, depth, segs=40, open_ends=False, inward=False, min_z=None):
    """Cilindro com eixo X, centrado na origem."""
    bm = bmesh.new()
    a_ring, b_ring = [], []
    for i in range(segs):
        a = 2 * math.pi * i / segs
        y, z = math.cos(a) * r, math.sin(a) * r
        a_ring.append(bm.verts.new((-depth / 2, y, z)))
        b_ring.append(bm.verts.new((depth / 2, y, z)))
    for i in range(segs):
        i2 = (i + 1) % segs
        if min_z is not None and min(a_ring[i].co.z, a_ring[i2].co.z) < min_z:
            continue
        q = (a_ring[i], a_ring[i2], b_ring[i2], b_ring[i])
        bm.faces.new(tuple(reversed(q)) if inward else q)
    if not open_ends:
        bm.faces.new(list(reversed(a_ring)))
        bm.faces.new(b_ring)
    if not inward:
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    return me


def cut_wheel_arches(body, cfg, mats):
    for name, p in wheel_positions(cfg).items():
        side = 1 if p.x > 0 else -1
        r = cfg["wheel_r"] + 0.05
        depth = 0.7
        cutter = bpy.data.objects.new("cutter", cyl_mesh("cutterMesh", r, depth, 48))
        bpy.context.collection.objects.link(cutter)
        # parede interna da caixa de roda fica a ~0.10 m para dentro do pneu
        inner = p.x - side * (cfg["tire_w"] / 2 + 0.07)
        cutter.location = (inner + side * depth / 2, p.y, p.z + 0.02)
        apply_boolean(body, cutter)
        bpy.data.objects.remove(cutter, do_unlink=True)
        # forro escuro da caixa de roda (só a parte de cima, visto por dentro)
        liner = bpy.data.objects.new("Liner" + name[5:], cyl_mesh("linerMesh", r - 0.004, abs(p.x - inner) * 2 + 0.06, 48,
                                                                     open_ends=True, inward=True, min_z=-r * 0.25))
        bpy.context.collection.objects.link(liner)
        liner.location = ((inner + p.x + side * 0.1) / 2, p.y, p.z + 0.02)
        liner.data.materials.append(mats["Trim"])
        liner.parent = body


# ---------------------------------------------------------------- rodas

def build_wheel(name, p, cfg, mats):
    r = cfg["wheel_r"]
    w = cfg["tire_w"]
    side = 1 if p.x > 0 else -1
    segs = 40
    bm = bmesh.new()
    # Pneu: perfil (raio, x) de dentro para fora, girado em volta do eixo X
    prof = [(r * 0.66, -w / 2), (r * 0.92, -w / 2), (r * 0.985, -w / 2 + 0.02), (r, -w / 4), (r, w / 4),
            (r * 0.985, w / 2 - 0.02), (r * 0.92, w / 2), (r * 0.66, w / 2)]
    rings = []
    for i in range(segs):
        a = 2 * math.pi * i / segs
        rings.append([bm.verts.new((x * side, math.cos(a) * rad, math.sin(a) * rad)) for (rad, x) in prof])
    tire_faces = []
    for i in range(segs):
        i2 = (i + 1) % segs
        for k in range(len(prof) - 1):
            tire_faces.append(bm.faces.new((rings[i][k], rings[i2][k], rings[i2][k + 1], rings[i][k + 1])))
    # Aro: disco um pouco para dentro da face do pneu
    face_x = side * (w / 2 - 0.015)
    rim_r = r * 0.66
    c = bm.verts.new((face_x, 0, 0))
    ring_o = [bm.verts.new((face_x, math.cos(2 * math.pi * i / segs) * rim_r, math.sin(2 * math.pi * i / segs) * rim_r)) for i in range(segs)]
    rim_faces = [bm.faces.new((c, ring_o[i], ring_o[(i + 1) % segs])) for i in range(segs)]
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    # garante que o disco aponte para fora
    for f in rim_faces:
        if f.normal.x * side < 0:
            f.normal_flip()
    for f in tire_faces:
        f.material_index = 0
    style = cfg["rims"]
    for f in rim_faces:
        f.material_index = 1 if style == "steel" else 2
    me = bpy.data.meshes.new(name + "Mesh")
    bm.to_mesh(me)
    bm.free()
    for poly in me.polygons:
        poly.use_smooth = poly.material_index == 0
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    me.materials.append(mats["Tire"])
    me.materials.append(mats["Trim"] if style == "steel" else mats["Rim"])
    me.materials.append(mats["Trim"])
    ob.location = p
    out = side * (w / 2 - 0.005)
    def part(o):
        o.parent = ob
        o.location = o.location - p
    if style == "steel":
        # roda de ferro preta com calota pequena prateada no centro
        for k in range(4):
            a = 2 * math.pi * (k + 0.5) / 4
            b = box_obj("hole", (0.012, 0.05, 0.05), p + Vector((out - side * 0.01, math.cos(a) * rim_r * 0.55, math.sin(a) * rim_r * 0.55)), mats["Tire"])
            part(b)
        cap = cyl_obj("cap", rim_r * 0.32, 0.03, p + Vector((out, 0, 0)), mats["Rim"])
        part(cap)
        rim_lip = cyl_obj("lip", rim_r * 0.98, 0.012, p + Vector((out - side * 0.008, 0, 0)), mats["Trim"])
        part(rim_lip)
    else:
        n = 5 if style == "alloy5" else 10
        width = 0.075 if n == 5 else 0.032
        for i in range(n):
            a = 2 * math.pi * i / n
            sp = box_obj("spoke", (0.03, width, rim_r * 0.9), p + Vector((out, math.sin(a) * rim_r * 0.47, math.cos(a) * rim_r * 0.47)), mats["Rim"], rot=(-a, 0, 0))
            part(sp)
        lip = cyl_obj("lip", rim_r, 0.02, p + Vector((out, 0, 0)), mats["Rim"], inner=rim_r * 0.9)
        part(lip)
        hub = cyl_obj("hub", rim_r * 0.24, 0.05, p + Vector((out, 0, 0)), mats["Rim"])
        part(hub)
    return ob


def box_obj(name, size, loc, m, rot=(0, 0, 0)):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    ob.location = loc
    ob.rotation_euler = rot
    me.materials.append(m)
    return ob


def cyl_obj(name, r, depth, loc, m, inner=None):
    if inner is None:
        me = cyl_mesh(name, r, depth, 32)
    else:
        bm = bmesh.new()
        segs = 40
        rings = []
        for rad in (inner, r):
            for x in (-depth / 2, depth / 2):
                rings.append([bm.verts.new((x, math.cos(2 * math.pi * i / segs) * rad, math.sin(2 * math.pi * i / segs) * rad)) for i in range(segs)])
        # anel: faces da frente e de trás
        for i in range(segs):
            i2 = (i + 1) % segs
            for (a, b) in ((0, 2), (1, 3)):
                bm.faces.new((rings[a][i], rings[a][i2], rings[b][i2], rings[b][i]))
            bm.faces.new((rings[2][i], rings[2][i2], rings[3][i2], rings[3][i]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        me = bpy.data.meshes.new(name)
        bm.to_mesh(me)
        bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    ob.location = loc
    me.materials.append(m)
    return ob


# ---------------------------------------------------------------- detalhes colados na superfície

class Stick:
    def __init__(self, body):
        dg = bpy.context.evaluated_depsgraph_get()
        self.bvh = BVHTree.FromObject(body, dg)
        self.body = body

    def hit(self, origin, direction):
        loc, nrm, idx, dist = self.bvh.ray_cast(Vector(origin), Vector(direction).normalized(), 5.0)
        return loc, nrm

    def place(self, name, size, origin, direction, m, depth_in=0.3, tilt=0.0, follow=True):
        """Cola uma caixa (largura, espessura, altura) onde o raio bate no casco. A espessura fica
        na direção da normal da superfície."""
        loc, nrm = self.hit(origin, direction)
        if loc is None:
            return None
        n = nrm if follow else -Vector(direction).normalized()
        up = Vector((0, 0, 1))
        x_axis = up.cross(n)
        if x_axis.length < 1e-4:
            x_axis = Vector((1, 0, 0))
        x_axis.normalize()
        z_axis = n.cross(x_axis).normalized()
        rot = Matrix((x_axis, n, z_axis)).transposed()
        if tilt:
            rot = rot @ Matrix.Rotation(tilt, 3, "Y")
        ob = box_obj(name, size, loc + n * size[1] * (0.5 - depth_in), m)
        ob.rotation_mode = "QUATERNION"
        ob.rotation_quaternion = rot.to_quaternion()
        ob.parent = self.body
        bev = ob.modifiers.new("bev", "BEVEL")
        bev.width = min(size) * 0.3
        bev.segments = 2
        return ob


def add_details(cfg, body, mats):
    s = Stick(body)
    L = cfg["length"]
    hw = cfg["half_w"]
    FWD = (0, -1, 0)
    BACK = (0, 1, 0)
    yf = L / 2 + 1.0
    yr = -L / 2 - 1.0
    belt_f = interp(cfg["belt"], 0.97)
    # ---- frente
    hd = cfg["head"]
    for sx in (-1, 1):
        x = sx * hw * hd["x"]
        tilt = (sx * 0.12) if hd.get("swept") else 0.0
        s.place("HeadFrame", (hd["w"] + 0.03, 0.06, hd["h"] + 0.03), (x, yf, hd["z"]), FWD, mats["Trim"], depth_in=0.65, tilt=tilt)
        s.place("Head", (hd["w"], 0.07, hd["h"]), (x, yf, hd["z"]), FWD, mats[hd["mat"]], depth_in=0.5, tilt=tilt)
        s.place("HeadBulb", (hd["w"] * 0.35, 0.075, hd["h"] * 0.6), (x - sx * hd["w"] * 0.2, yf, hd["z"]), FWD, mats["Chrome"], depth_in=0.45, tilt=tilt)
        if cfg["name"].startswith("Corsa"):
            s.place("Blinker", (0.07, 0.05, 0.06), (sx * hw * 0.84, yf, hd["z"] - 0.04), FWD, mats["Amber"], depth_in=0.55)
    g = cfg["grille"]
    s.place("Grille", (g["w"], 0.06, g["h"]), (0, yf, g["z"]), FWD, mats[g["mat"]], depth_in=0.6)
    if g.get("bars"):
        for k in range(g["bars"]):
            s.place("GrilleBar", (g["w"] * 0.98, 0.07, 0.012), (0, yf, g["z"] + (k - (g["bars"] - 1) / 2) * g["h"] * 0.45), FWD, mats["Chrome"], depth_in=0.45)
    if g.get("chevron"):
        for k in (0, 1):
            for sx in (-1, 1):
                s.place("Chevron", (0.20, 0.06, 0.025), (sx * 0.085, yf, g["z"] - 0.07 - k * 0.055), FWD, mats["Chrome"], depth_in=0.4, tilt=-sx * 0.45)
    else:
        s.place("Logo", (0.08, 0.05, 0.08), (0, yf, g["z"]), FWD, mats["Chrome"], depth_in=0.35)
    lo = cfg["lower"]
    s.place("LowerGrille", (lo["w"], 0.06, lo["h"]), (0, yf, lo["z"]), FWD, mats["Trim"], depth_in=0.6)
    if cfg.get("fog"):
        for sx in (-1, 1):
            s.place("Fog", (0.11, 0.06, 0.07), (sx * hw * cfg["fog"]["x"], yf, cfg["fog"]["z"]), FWD, mats["Light"], depth_in=0.55)
    if cfg.get("bumper_strip"):
        bs = cfg["bumper_strip"]
        for k in range(-4, 5):
            xx = k * hw * 0.17
            s.place("BumperStrip", (hw * 0.18, 0.03, bs["h"]), (xx, yf, bs["z"]), FWD, mats["Trim"], depth_in=0.7)
            s.place("BumperStripR", (hw * 0.18, 0.03, bs["h"]), (xx, yr, bs["z"] + 0.05), BACK, mats["Trim"], depth_in=0.7)
    s.place("PlateF", (0.40, 0.02, 0.13), (0, yf, cfg["plate_f_z"]), FWD, mats["Plate"], depth_in=0.0, follow=False)
    # ---- traseira
    tl = cfg["tail"]
    belt_r = interp(cfg["belt"], 0.04)
    for sx in (-1, 1):
        x = sx * hw * tl["x"]
        if tl["kind"] == "vertical":
            s.place("Tail", (tl["w"], 0.07, tl["h"]), (x, yr, belt_r + tl["dz"]), BACK, mats["Tail"], depth_in=0.55)
            s.place("TailAmber", (tl["w"] * 0.9, 0.075, 0.06), (x, yr, belt_r + tl["dz"] - tl["h"] * 0.25), BACK, mats["Amber"], depth_in=0.5)
        elif tl["kind"] == "horizontal":
            s.place("Tail", (tl["w"], 0.07, tl["h"]), (x * 1.1, yr, belt_r + tl["dz"]), BACK, mats["Tail"], depth_in=0.55)
            # contorno pelas laterais
        else:  # bumerangue: sobe pela coluna traseira
            s.place("Tail", (tl["w"], 0.07, tl["h"]), (x * 0.98, yr, belt_r + 0.10), BACK, mats["Tail"], depth_in=0.55, tilt=sx * 0.30)
            s.place("TailWing", (0.24, 0.07, 0.075), (x * 0.86, yr, belt_r - 0.10), BACK, mats["Tail"], depth_in=0.55)
    s.place("PlateR", (0.40, 0.02, 0.13), (0, yr, cfg["plate_r_z"]), BACK, mats["Plate"], depth_in=0.0, follow=False)
    s.place("RearLow", (1.0, 0.05, 0.06), (0, yr, interp(cfg["bottom"], 0.0) + 0.02), BACK, mats["Trim"], depth_in=0.6)
    s.place("Wiper", (0.30, 0.03, 0.02), (0.05, yr, interp(cfg["roof"], cfg["rear_glass_to"] * 0.4)), BACK, mats["Trim"], depth_in=0.3)
    if cfg.get("spoiler"):
        zr = interp(cfg["roof"], 0.05)
        s.place("Spoiler", (1.05, 0.06, 0.12), (0, yr, zr + 0.06), BACK, mats["Body"], depth_in=0.2)
    # ---- laterais
    tm = cfg["glass_to"] - 0.03
    ym = (tm - 0.5) * L
    zm = interp(cfg["belt"], tm) + 0.07
    for sx in (-1, 1):
        side_dir = (-sx, 0, 0)
        # retrovisor: base preta + capa da cor do time
        loc, n = s.hit((sx * 2.0, ym, zm - 0.05), side_dir)
        if loc:
            box_obj("MirrorArm", (0.10, 0.05, 0.05), loc + Vector((sx * 0.04, 0, 0)), mats["Trim"]).parent = body
            mb = box_obj("Mirror", (0.11, 0.09, 0.12), loc + Vector((sx * 0.12, -0.01, 0.04)), mats["PaintAccent"])
            mb.parent = body
            bev = mb.modifiers.new("bev", "BEVEL")
            bev.width = 0.025
            bev.segments = 3
        y0 = (cfg["wheel_t"][0] + 0.075 - 0.5) * L
        y1 = (cfg["wheel_t"][1] - 0.075 - 0.5) * L
        zs = interp(cfg["bottom"], 0.5) + 0.06
        segs = 10
        for k in range(segs):
            yy = y0 + (y1 - y0) * (k + 0.5) / segs
            s.place("Skirt", (0.05, 0.03, (y1 - y0) / segs + 0.01), (sx * 2.0, yy, zs), side_dir, mats["PaintAccent"], depth_in=0.5, tilt=math.pi / 2)
            if cfg["side_strip"]:
                z, hgt = cfg["side_strip"]
                s.place("SideStrip", (hgt, 0.025, (y1 - y0) / segs + 0.01), (sx * 2.0, yy, z), side_dir, mats[cfg.get("side_strip_mat", "Trim")], depth_in=0.5, tilt=math.pi / 2)
        for tt in (0.29, 0.53):
            s.place("Handle", (0.13, 0.03, 0.03), (sx * 2.0, (tt - 0.5) * L, interp(cfg["belt"], tt) - 0.09), side_dir, mats["Trim"], depth_in=0.4)


# ---------------------------------------------------------------- montagem

def build_car(key, cfg):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = make_materials(cfg)
    root = bpy.data.objects.new(cfg["name"], None)
    bpy.context.collection.objects.link(root)
    body = build_hull(cfg, mats)
    v0 = len(body.data.polygons)
    cut_wheel_arches(body, cfg, mats)
    print("casco", key, v0, "->", len(body.data.polygons), "faces")
    for p in body.data.polygons:
        p.use_smooth = True
    try:
        body.data.set_sharp_from_angle(angle=math.radians(35))
    except Exception as e:
        print("sharp:", e)
    body.parent = root
    add_details(cfg, body, mats)
    for name, p in wheel_positions(cfg).items():
        w = build_wheel(name, p, cfg, mats)
        w.parent = root
    return root


def export(path):
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_apply=True, export_yup=True)


def render_views(views):
    scene = bpy.context.scene
    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            scene.render.engine = eng
            break
        except Exception:
            pass
    scene.render.resolution_x = 1200
    scene.render.resolution_y = 700
    try:
        scene.view_settings.view_transform = "AgX"
    except Exception:
        pass
    world = bpy.data.worlds.new("W")
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (0.62, 0.66, 0.72, 1)
    bg.inputs[1].default_value = 1.0
    scene.world = world
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=30)
    me = bpy.data.meshes.new("floor")
    bm.to_mesh(me)
    bm.free()
    fl = bpy.data.objects.new("Floor", me)
    bpy.context.collection.objects.link(fl)
    me.materials.append(mat("Floor", (0.30, 0.31, 0.33), 0.0, 0.5))
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 4.0
    sun.rotation_euler = (math.radians(45), 0, math.radians(30))
    bpy.context.collection.objects.link(sun)
    for (loc, e) in (((-5, -5, 4), 900), ((5, 5, 3), 500)):
        a = bpy.data.objects.new("Area", bpy.data.lights.new("Area", "AREA"))
        a.data.energy = e
        a.data.size = 6
        a.location = loc
        a.rotation_euler = (Vector((0, 0, 0.6)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        bpy.context.collection.objects.link(a)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.lens = 55
    bpy.context.collection.objects.link(cam)
    scene.camera = cam
    for (fname, loc) in views:
        cam.location = loc
        cam.rotation_euler = (Vector((0, 0, 0.62)) - cam.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = fname
        bpy.ops.render.render(write_still=True)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = argv[0] if argv else os.getcwd()
    do_render = len(argv) > 1 and argv[1] == "render"
    only = argv[2] if len(argv) > 2 else None
    os.makedirs(out, exist_ok=True)
    for key, cfg in CARS.items():
        if only and key != only:
            continue
        build_car(key, cfg)
        export(os.path.join(out, key + ".glb"))
        print("EXPORTADO", key)
        if do_render:
            L = cfg["length"]
            render_views([
                (os.path.join(out, key + "_frente.png"), Vector((L * 0.95, L * 1.3, 1.5))),
                (os.path.join(out, key + "_tras.png"), Vector((-L * 0.95, -L * 1.3, 1.6))),
                (os.path.join(out, key + "_lado.png"), Vector((L * 1.9, 0.0, 0.85))),
            ])
            print("RENDER", key)


main()
