"""Prepara o mapa Champions Field a partir do modelo original e grava em assets/maps/.

Uso (o Claude roda isso, você não precisa):
  pip install bpy numpy pillow trimesh embreex
  python make_champions.py <ChampionsField-Prabhu-v01.fbx> <pasta Textures> <pasta de saída>

O original tem 827 mil triângulos e cores de identificação (verde, magenta...). Este script:
 1. centraliza e escala o estádio para o campo dele ficar do tamanho do campo do jogo;
 2. tira o campo e o vidro do modelo (quem desenha o campo é o arena.glb, igual em todos os mapas);
 3. joga fora o que nunca aparece para quem está dentro da arena e simplifica o resto;
 4. pinta por tipo de peça e junta tudo em poucas malhas (menos trabalho para a placa de vídeo);
 5. grava onde fica cada torcedor (champions_crowd.json).

Modelo: "Champions Field - Rocket League Stadium", de Prabhu Ram (sketchfab.com/virtualmakes),
licença CC-BY 4.0.
"""
import json, os, sys
import bpy
import numpy as np
import trimesh
from PIL import Image
from trimesh.ray.ray_pyembree import RayMeshIntersector

SRC, TEX, OUT = sys.argv[1:4]
HALF_X, HALF_Z = 40.96, 51.20       # meia largura e meio comprimento do campo do jogo (m)
TARGET_TRIS = 130_000
GAP = 1.25                          # distância entre torcedores (m)
# O chão em volta do campo fica um pouco abaixo do gramado do jogo, para os dois não brigarem.
GROUND_DROP = 0.05

BLUE, ORANGE = (0.03, 0.16, 0.75), (0.85, 0.22, 0.015)
GLOW_BLUE, GLOW_ORANGE = (0.08, 0.38, 1.0), (1.0, 0.33, 0.03)
WHITE_LIGHT = (1.0, 0.95, 0.85)

# Material original -> imagem. Os que mudam com o lado usam a versão azul ou laranja.
PICTURES = {
    "blueBanner": ("BlueBanner.jpg", "OrangeBanner.jpg"),
    "blue_banner2": ("BlueBanner2.jpg", "OrangeBanner2.jpg"),
    "PlateNeutral": ("PlateBluePromo.jpg", "PlateOrangePromo.jpg"),
    "PlateNeutral.001": ("PlateTexture3.jpg",) * 2,
    "PLATE2": ("PlateTexture2.jpg",) * 2,
    "plate": ("PlateTexture.jpg",) * 2,
    "plate4": ("PlateTexture4.jpg",) * 2,
    "sci_BigScreen": ("ScifiBigScreen.jpg",) * 2,
    "sciBigScreen2": ("ScifiBigScreen.jpg",) * 2,
}
SCOREBOARD = "entry_Screen"         # telões atrás dos gols: o jogo mostra o placar neles


def base_name(name):
    return name if name in PICTURES else name.split(".")[0]


def load_triangles():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=SRC)
    pos, uvs, mats, names = [], [], [], []
    for ob in bpy.data.objects:
        if ob.type != "MESH":
            continue
        me = ob.data
        me.calc_loop_triangles()
        co = np.empty(len(me.vertices) * 3, np.float32)
        me.vertices.foreach_get("co", co)
        world = np.array(ob.matrix_world)
        co = co.reshape(-1, 3) @ world[:3, :3].T + world[:3, 3]
        n = len(me.loop_triangles)
        verts, loops, index = np.empty(n * 3, np.int32), np.empty(n * 3, np.int32), np.empty(n, np.int32)
        me.loop_triangles.foreach_get("vertices", verts)
        me.loop_triangles.foreach_get("loops", loops)
        me.loop_triangles.foreach_get("material_index", index)
        uv = np.zeros(len(me.loops) * 2, np.float32)
        if me.uv_layers:
            me.uv_layers.active.data.foreach_get("uv", uv)
        slots = []
        for s in ob.material_slots:
            if s.name not in names:
                names.append(s.name)
            slots.append(names.index(s.name))
        pos.append(co[verts].reshape(-1, 3, 3))
        uvs.append(uv.reshape(-1, 2)[loops].reshape(-1, 3, 2))
        mats.append(np.array(slots)[index])
    return np.concatenate(pos).astype(float), np.concatenate(uvs), np.concatenate(mats), names


def fit_to_field(pos, mats, names):
    """Eixos da Godot (X largura, Y altura, Z comprimento; azul em +Z), em metros."""
    field = pos[mats == names.index("play_lambert1")].reshape(-1, 3)
    lo, hi = field.min(0), field.max(0)
    half = (hi - lo) / 2
    scale = (HALF_Z / half[0] + HALF_X / half[1]) / 2
    center = np.array([(lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, lo[2]])
    p = (pos - center) * scale
    print("escala", scale, "campo do modelo", half[1] * scale * 2, "x", half[0] * scale * 2)
    return np.stack([-p[..., 1], p[..., 2] - GROUND_DROP, -p[..., 0]], -1)


def visible_from_field(pos):
    """Marca os triângulos vistos de algum ponto de dentro da arena."""
    n = len(pos)
    ray = RayMeshIntersector(trimesh.Trimesh(pos.reshape(-1, 3), np.arange(n * 3).reshape(-1, 3), process=False))
    rng = np.random.default_rng(1)
    eyes = [(x, y, z) for x in (-39, -13, 13, 39) for z in (-49, -17, 17, 49) for y in (1.5, 18.5)]
    eyes += [(0, 3, 58), (0, 3, -58), (0, 10, 0)]
    area = np.linalg.norm(np.cross(pos[:, 1] - pos[:, 0], pos[:, 2] - pos[:, 0]), axis=1) / 2
    samples = np.clip((area / 4).astype(int) + 1, 1, 12)
    seen = np.zeros(n, bool)
    for k in range(12):
        for eye in np.array(eyes, float):
            idx = np.where(~seen & (samples > k))[0]
            if len(idx) == 0:
                continue
            w = np.full(3, 1 / 3) if k == 0 else rng.dirichlet([1, 1, 1])
            v = np.einsum("i,nij->nj", w, pos[idx]) - eye
            v /= np.linalg.norm(v, axis=1)[:, None]
            seen[idx[ray.intersects_first(np.repeat(eye[None], len(idx), 0), v) == idx]] = True
    return seen


def paint(name, centers):
    """(cor linear por triângulo, brilha?)"""
    n = base_name(name)
    low = n.lower()
    blue = centers[:, 2] > 0
    side = lambda b, o: np.where(blue[:, None], b, o)
    if n.startswith("lightRank") or n == "LightEmissive":
        return np.tile(WHITE_LIGHT, (len(centers), 1)), True
    if "glow" in low and "holder" not in low:
        return side(GLOW_BLUE, GLOW_ORANGE), True
    if n == "seatBase":
        return side(BLUE, ORANGE), False
    if n in ("Side", "shield_octaneBody", "shield_ball", "trophy_main"):
        return side(np.multiply(BLUE, 0.8), np.multiply(ORANGE, 0.8)), False
    if n == "blinn4":
        color = (0.018, 0.045, 0.022)      # gramado em volta
    elif n.startswith("playarea"):
        color = (0.05, 0.055, 0.07)
    elif n in ("standBackside", "lambert18", "stairs_mid", "stairs_nearMid"):
        color = (0.10, 0.11, 0.13)
    elif any(k in low for k in ("frame", "screen", "holder", "translucent")):
        color = (0.045, 0.055, 0.08)
    elif any(k in low for k in ("pipe", "bars", "beam", "lambert1", "ring", "curve", "split")):
        color = (0.30, 0.32, 0.37)
    else:
        color = (0.17, 0.185, 0.22)
    return np.tile(color, (len(centers), 1)), False


def simplify(pos, ratio):
    me = bpy.data.meshes.new("tmp")
    n = len(pos)
    me.from_pydata(pos.reshape(-1, 3).tolist(), [], np.arange(n * 3).reshape(-1, 3).tolist())
    ob = bpy.data.objects.new("tmp", me)
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    weld = ob.modifiers.new("w", "WELD")
    weld.merge_threshold = 0.02
    flat = ob.modifiers.new("p", "DECIMATE")
    flat.decimate_type = "DISSOLVE"
    flat.angle_limit = np.radians(4)
    if ratio < 1:
        ob.modifiers.new("t", "TRIANGULATE")
        col = ob.modifiers.new("c", "DECIMATE")
        col.ratio = ratio
    ob.modifiers.new("t2", "TRIANGULATE")
    ev = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    ev.calc_loop_triangles()
    co = np.array([v.co for v in ev.vertices])
    out = co[np.array([t.vertices for t in ev.loop_triangles], int).reshape(-1)].reshape(-1, 3, 3)
    bpy.data.objects.remove(ob)
    bpy.data.meshes.remove(me)
    return out


def crowd_spots(pos):
    """Um torcedor a cada ~1,25 m das partes horizontais dos assentos, sem empilhar. A ordem é
    sorteada: nas qualidades menores o jogo desenha só os primeiros."""
    rng = np.random.default_rng(7)
    normal = np.cross(pos[:, 1] - pos[:, 0], pos[:, 2] - pos[:, 0])
    size = np.linalg.norm(normal, axis=1)
    flat = np.abs(normal[:, 1]) > 0.9 * np.maximum(size, 1e-9)
    pos, area = pos[flat], size[flat] / 2
    pick = rng.choice(len(pos), 150_000, p=area / area.sum())
    w = rng.dirichlet([1, 1, 1], len(pick))
    p = np.einsum("ni,nij->nj", w, pos[pick])
    p = p[np.argsort(-p[:, 1])]                # a face de cima de cada assento ganha
    taken, out = {}, []
    for q in p:
        c = np.floor(q / GAP).astype(int)
        near = [taken[k] for dx in (-1, 0, 1) for dz in (-1, 0, 1)
                if (k := (c[0] + dx, c[2] + dz)) in taken]
        if any((a[0] - q[0]) ** 2 + (a[2] - q[2]) ** 2 < GAP ** 2 and abs(a[1] - q[1]) < 2.5 for lst in near for a in lst):
            continue
        taken.setdefault((c[0], c[2]), []).append(q)
        out.append(q)
    return rng.permutation(np.array(out))


def build_atlas(items):
    """Recorta de cada imagem só o pedaço usado e junta tudo numa textura."""
    size, x, y, row = 1024, 0, 0, 0
    atlas = Image.new("RGB", (size, size))
    for it in items:
        im = Image.open(os.path.join(TEX, it["file"])).convert("RGB")
        uv = it["uv"]
        lo, hi = uv.reshape(-1, 2).min(0), uv.reshape(-1, 2).max(0)
        print("imagem", it["file"], len(uv), "uv", lo.round(3), hi.round(3))
        assert (lo > -0.01).all() and (hi < 1.01).all()
        box = (lo[0] * im.width, (1 - hi[1]) * im.height, hi[0] * im.width, (1 - lo[1]) * im.height)
        crop = im.crop([int(b) for b in box])
        f = min(it["px"] / max(crop.size), 1.0)
        crop = crop.resize([max(4, round(c * f)) for c in crop.size], Image.LANCZOS)
        if x + crop.width > size:
            x, y, row = 0, y + row + 4, 0
        assert y + crop.height <= size
        atlas.paste(crop, (x, y))
        t = (uv - lo) / np.maximum(hi - lo, 1e-6)
        it["uv"] = np.stack([(x + 1 + t[..., 0] * (crop.width - 2)) / size,
                             1 - (y + 1 + (1 - t[..., 1]) * (crop.height - 2)) / size], -1)
        x += crop.width + 4
        row = max(row, crop.height)
    return atlas.crop((0, 0, size, size))


def add_mesh(name, pos, color=None, uv=None, material=None):
    # Godot (x, y, z) -> Blender (x, -z, y)
    p = np.stack([pos[..., 0], -pos[..., 2], pos[..., 1]], -1).reshape(-1, 3)
    me = bpy.data.meshes.new(name)
    me.from_pydata(p.tolist(), [], np.arange(len(p)).reshape(-1, 3).tolist())
    if uv is not None:
        me.uv_layers.new(name="UV").data.foreach_set("uv", uv.reshape(-1).astype(np.float32))
    if color is not None:
        layer = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        rgba = np.ones((len(p), 4), np.float32)
        rgba[:, :3] = np.repeat(color, 3, 0)
        layer.data.foreach_set("color", rgba.reshape(-1))
        me.color_attributes.active_color = layer
        me.color_attributes.render_color_index = 0
    me.materials.append(material)
    bpy.context.scene.collection.objects.link(bpy.data.objects.new(name, me))


def main():
    pos, uvs, mats, names = load_triangles()
    pos = fit_to_field(pos, mats, names)
    field = [i for i, n in enumerate(names) if n.startswith(("play_", "goal", "playOuter", "playouter"))]
    # Abaixo de -12 m há cópias soltas de peças, fora do estádio
    keep = ~np.isin(mats, field) & (pos[..., 1].max(1) > -12)
    pos, uvs, mats = pos[keep], uvs[keep], mats[keep]
    seat_ids = [i for i, n in enumerate(names) if n.startswith("seatBase")]
    seen = visible_from_field(pos)
    pos, uvs, mats = pos[seen], uvs[seen], mats[seen]
    print("triângulos visíveis", len(pos))
    crowd = crowd_spots(pos[np.isin(mats, seat_ids)])
    print("torcedores", len(crowd))

    solid, glow, pictures, board = [], [], {}, None
    parts = []
    for i, name in enumerate(names):
        p = pos[mats == i]
        if len(p) == 0:
            continue
        key = base_name(name)
        if key == SCOREBOARD:
            board = p
        elif key in PICTURES:
            for k, sel in enumerate((p[:, :, 2].mean(1) > 0, p[:, :, 2].mean(1) <= 0)):
                if sel.any():
                    pictures.setdefault(PICTURES[key][k], []).append((p[sel], uvs[mats == i][sel].astype(float)))
        else:
            parts.append((name, p))
    dissolved = [(n, simplify(p, 1.0)) for n, p in parts]
    total = sum(len(p) for _, p in dissolved)
    print("sem perda visível", total)
    if total > TARGET_TRIS:
        # Peças com poucos triângulos ficam como estão; o corte sai das mais pesadas
        small = sum(len(p) for _, p in dissolved if len(p) < 1500)
        ratio = (TARGET_TRIS - small) / (total - small)
        dissolved = [(n, simplify(p, ratio) if len(p) >= 1500 else p) for n, p in dissolved]
    for name, p in dissolved:
        if len(p) == 0:
            continue
        color, shines = paint(name, p.mean(1))
        (glow if shines else solid).append((p, color))

    for block in (bpy.data.objects, bpy.data.meshes, bpy.data.materials):
        for item in list(block):
            block.remove(item)
    mat = {n: bpy.data.materials.new(n) for n in ("solid", "glow", "pictures", "scoreboard")}
    for key, items in (("solid", solid), ("glow", glow)):
        p, c = np.concatenate([a for a, _ in items]), np.concatenate([b for _, b in items])
        mid = p.mean(1)
        # Quatro pedaços: a placa de vídeo pula os que estão atrás da câmera
        for q in range(4):
            sel = ((mid[:, 0] > 0) * 1 + (mid[:, 2] > 0) * 2) == q
            if sel.any():
                add_mesh("%s_%d" % (key, q), p[sel], c[sel], None, mat[key])
        print(key, len(p))
    pictures = [{"file": f, "pos": np.concatenate([a for a, _ in v]), "uv": np.concatenate([b for _, b in v]),
                 "px": 256 if "Banner" in f else 384 if "BigScreen" in f else 1020} for f, v in pictures.items()]
    atlas = build_atlas(pictures)
    os.makedirs(OUT, exist_ok=True)
    atlas.save(os.path.join(OUT, "champions_pictures.png"))
    add_mesh("pictures", np.concatenate([i["pos"] for i in pictures]), None,
             np.concatenate([i["uv"] for i in pictures]), mat["pictures"])
    for k, sel in enumerate((board[:, :, 2].mean(1) > 0, board[:, :, 2].mean(1) <= 0)):
        q = board[sel].reshape(-1, 3)
        print("telão", k, q.min(0).round(2), q.max(0).round(2))
        # UV do placar: "u" cresce para a direita de quem olha do campo
        size = q.max(0) - q.min(0)
        u = (q[:, 0] - q.min(0)[0]) / size[0]
        uv = np.stack([1 - u if k == 0 else u, (q[:, 1] - q.min(0)[1]) / size[1]], -1)
        add_mesh("scoreboard_%d" % k, board[sel], None, uv, mat["scoreboard"])
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "champions.glb"), export_format="GLB", export_yup=True,
                              export_vertex_color="ACTIVE", export_all_vertex_colors=False)
    with open(os.path.join(OUT, "champions_crowd.json"), "w") as f:
        json.dump([int(round(v * 100)) for q in crowd for v in q], f, separators=(",", ":"))


main()
