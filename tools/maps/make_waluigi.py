"""Converte a cena estática fornecida pelo usuário para o modo Kart.

python tools/maps/make_waluigi.py mario-kart-8-deluxe-gcn-waluigi-stadium.zip
Requer Python 3.10+, numpy e Pillow. Arquivo DAE preparado por CrispyShroom.
O centro e os eixos Y-up do DAE são os mesmos do mapa de colisão.
"""
import argparse
from collections import defaultdict
import io
import json
from pathlib import Path
import struct
from xml.etree import ElementTree as ET
from zipfile import ZipFile

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SCALE = .030
# As transições dos dois saltos são construídas no jogo, junto com sua física.
# Esta peça flutua sobre a nova superfície e provocaria interseções.
SKIP = {"BridgeMetalA1__M_Cnsw_36_Obj_MetalCaution"}
LAMPS = {
    "Light_GateViolet": [.64, .095, 1.0],
    "Light_GateYellow": [1.0, .64, .04],
    "Light_GateRed": [1.0, .04, .015],
}
ALPHA = {"Obj_MeshAlpha", "Kyara_Viewer"}


def read_geometry(root):
    """No DAE fornecido os ossos têm identidade e os vértices já estão no mundo."""
    batches = defaultdict(list)
    for geometry in root.findall("library_geometries/geometry"):
        if geometry.get("name") in SKIP:
            continue
        mesh = geometry.find("mesh")
        arrays = {}
        for source in mesh.findall("source"):
            width = int(source.find("technique_common/accessor").get("stride"))
            data = np.fromstring(source.findtext("float_array"), dtype="<f4", sep=" ")
            arrays["#" + source.get("id")] = data.reshape(-1, width)
        vertex = mesh.find("vertices")
        arrays["#" + vertex.get("id")] = arrays[vertex.find("input").get("source")]
        for tri in mesh.findall("triangles"):
            mat = tri.get("material")
            inputs = tri.findall("input")
            stride = max(int(i.get("offset")) for i in inputs) + 1
            ids = np.fromstring(tri.findtext("p"), dtype=np.int32, sep=" ").reshape(-1, stride)
            assert len(ids) == 3 * int(tri.get("count"))
            values = {}
            for i in inputs:
                if int(i.get("set", 0)) == 0:
                    values[i.get("semantic")] = arrays[i.get("source")][ids[:, int(i.get("offset"))]]
            pos = values["VERTEX"] * SCALE
            normal = values["NORMAL"]
            normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1.e-8)
            uv = values["TEXCOORD"]
            uv[:, 1] = 1.0 - uv[:, 1]
            color = np.ones((len(pos), 3), dtype="<f4")
            if "COLOR" in values:
                # Os canais da pista indicam mescla de terra, não luz preta.
                # Conservar a gradação sem escurecer as faixas de rodagem.
                weight = .23 if "_Road" in mat else .60
                color += weight * (values["COLOR"][:, :3].clip(0, 1) - 1.0)
            batch = np.column_stack([pos, normal, uv, color])
            if geometry.get("name").split("__")[0] in {"Bis100", "bridge_01", "Tes3"}:
                # Apenas travessas que cruzavam o piso dos novos viadutos.
                # Preservar os pilares, as grades laterais e o teto do túnel.
                xyz = values["VERTEX"].reshape(-1, 3, 3)
                x, y, z = xyz.mean(axis=1).T
                deck1 = (abs(x - 677) < 118) & (z > -1330) & (z < -825) & (y > 246)
                deck2 = (abs(x - 2) < 128) & (z > 1698) & (z < 1962) & (y > 243)
                batch = batch.reshape(-1, 3, 11)[~(deck1 | deck2)].reshape(-1, 11)
            batches[mat].append(batch)
    return batches


class Stadium:
    def __init__(self, zipfile, folder, image_names):
        self.zipfile = zipfile
        self.folder = folder
        self.image_names = image_names
        self.data = bytearray()
        self.doc = {
            "asset": {"version": "2.0", "generator": "Farias League - Waluigi Stadium"},
            "buffers": [{}], "bufferViews": [], "accessors": [],
            "meshes": [], "nodes": [], "materials": [], "textures": [], "images": [],
            "scenes": [{"nodes": []}], "scene": 0,
        }
        self.cache = {}

    def view(self, payload, target=None):
        self.data.extend(bytes(-len(self.data) % 4))
        view = {"buffer": 0, "byteOffset": len(self.data), "byteLength": len(payload)}
        if target:
            view["target"] = target
        self.data.extend(payload)
        self.doc["bufferViews"].append(view)
        return len(self.doc["bufferViews"]) - 1

    def accessor(self, a, typ, component=5126):
        scalar = typ == "SCALAR"
        view = self.view(a.tobytes(), 34963 if scalar else 34962)
        desc = {"bufferView": view, "type": typ, "componentType": component, "count": len(a)}
        if typ == "VEC3":
            desc.update(min=a.min(0).tolist(), max=a.max(0).tolist())
        if component == 5121:
            desc["normalized"] = True
        self.doc["accessors"].append(desc)
        return len(self.doc["accessors"]) - 1

    def texture(self, name):
        if name in self.cache:
            return {"index": self.cache[name]}
        file = self.image_names[name]
        raw = self.zipfile.read(self.folder + file)
        im = Image.open(io.BytesIO(raw))
        alpha = "MeshAlpha" in file or "Gallery_Alb" in file
        # Compartilhar os atlas. Detalhes da terra e placas ficam em alta resolução.
        cap = 2048 if "Obj_Sign_Alb" in file or "Road_Main_Water_Alb" in file else 1024
        if max(im.size) > cap:
            im.thumbnail((cap, cap), Image.Resampling.LANCZOS)
        png = alpha or max(im.size) <= 128 or "_Nrm" in file
        encoded = io.BytesIO()
        if png:
            im.convert("RGBA" if alpha else "RGB").save(encoded, "PNG", compress_level=4)
        else:
            im.convert("RGB").save(encoded, "JPEG", quality=93, subsampling=0)
        idx = len(self.doc["images"])
        mime = "image/png" if png else "image/jpeg"
        self.doc["images"].append({"bufferView": self.view(encoded.getvalue()), "mimeType": mime})
        self.doc["textures"].append({"source": idx})
        self.cache[name] = idx
        return {"index": idx}

    def material(self, label, maps):
        ground = label.startswith("Road")
        wet = label in {"Road_Water", "RoadDart02", "Obj_CarGlass"}
        albedo = self.texture(maps["diffuse"])
        pbr = {"baseColorTexture": albedo, "metallicFactor": .0, "roughnessFactor": .38 if wet else .86}
        mat = {"name": label, "pbrMetallicRoughness": pbr,
               "doubleSided": label in ALPHA or "Sign" in label or "Panel" in label}
        if label in ALPHA:
            mat.update(alphaMode="MASK", alphaCutoff=.36)
        if ground and maps.get("bump"):
            mat["normalTexture"] = dict(self.texture(maps["bump"]), scale=.46 if wet else .32)
        if "emission" in maps:
            mat["emissiveTexture"] = self.texture(maps["emission"])
            mat["emissiveFactor"] = [.42] * 3
        elif "Light_" in label or label.startswith("ef_"):
            tint = LAMPS.get(label, [1., 1., 1.])
            mat["emissiveTexture"] = albedo
            mat["emissiveFactor"] = tint
            pbr["baseColorFactor"] = [*tint, 1.]
        elif "ScreenTex" in label:
            mat["emissiveTexture"] = albedo
            mat["emissiveFactor"] = [.64] * 3
        self.doc["materials"].append(mat)
        return len(self.doc["materials"]) - 1

    def add(self, label, maps, parts):
        # Uma superfície por material, com costuras UV e normais de borda preservadas.
        v, indices = np.unique(np.concatenate(parts), axis=0, return_inverse=True)
        indices = indices.ravel()
        assert np.isfinite(v).all() and len(indices) % 3 == 0
        color = np.column_stack([v[:, 8:11], np.ones(len(v))])
        attrs = {"POSITION": self.accessor(v[:, :3], "VEC3"),
                 "NORMAL": self.accessor(v[:, 3:6], "VEC3"),
                 "TEXCOORD_0": self.accessor(v[:, 6:8], "VEC2")}
        if color.min() < 1.0:
            attrs["COLOR_0"] = self.accessor(np.rint(color * 255).astype("u1"), "VEC4", 5121)
        small = len(v) < 65536
        idx = self.accessor(indices.astype("<u2" if small else "<u4"), "SCALAR", 5123 if small else 5125)
        primitive = {"attributes": attrs, "material": self.material(label, maps), "indices": idx}
        self.doc["scenes"][0]["nodes"].append(len(self.doc["nodes"]))
        self.doc["nodes"].append({"name": label, "mesh": len(self.doc["meshes"])})
        self.doc["meshes"].append({"name": label, "primitives": [primitive]})

    def save(self, path):
        self.data.extend(bytes(-len(self.data) % 4))
        self.doc["buffers"][0]["byteLength"] = len(self.data)
        header = json.dumps(self.doc, separators=(",", ":"), allow_nan=False).encode()
        header += b" " * (-len(header) % 4)
        length = 28 + len(header) + len(self.data)
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("wb") as out:
            out.write(struct.pack("<4sIII4s", b"glTF", 2, length, len(header), b"JSON"))
            out.write(header)
            out.write(struct.pack("<I4s", len(self.data), b"BIN\0"))
            out.write(self.data)
        print(path, length, "bytes,", len(self.doc["meshes"]), "superfícies,", len(self.cache), "texturas")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("--output", type=Path, default=ROOT / "assets/kart/track/waluigi.glb")
    args = parser.parse_args()
    with ZipFile(args.source) as package:
        archive = next(name for name in package.namelist() if name.lower().endswith(".zip"))
        source = io.BytesIO(package.read(archive))
    with ZipFile(source) as archive:
        dae = next(x for x in archive.namelist() if x.lower().endswith(".dae"))
        root = ET.fromstring(archive.read(dae))
        for e in root.iter():
            e.tag = e.tag.split("}")[-1]
        images = {i.get("id"): i.findtext("init_from") for i in root.findall("library_images/image")}
        effects = {e.get("id"): {p.get("sid").split("-")[-1]: p.findtext("surface/init_from")
                                 for p in e.findall(".//newparam") if p.find("surface") is not None}
                   for e in root.findall("library_effects/effect")}
        materials = {m.get("id"): effects[m.find("instance_effect").get("url").lstrip("#")]
                     for m in root.findall("library_materials/material")}
        stadium = Stadium(archive, dae.rpartition("/")[0] + "/", images)
        for mat, parts in read_geometry(root).items():
            stadium.add(mat.removeprefix("M_Cnsw_36_"), materials[mat], parts)
        stadium.save(args.output)


if __name__ == "__main__":
    main()
