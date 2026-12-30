// Prepara um carro .glb de malha única (muito detalhado) para ser skin do jogo:
// separa as quatro rodas, vira a frente para -Z, alarga para a proporção da hitbox,
// reduz os triângulos e as texturas.
//
// Uso: npm i @gltf-transform/core @gltf-transform/extensions @gltf-transform/functions meshoptimizer sharp
//      node split_wheels.mjs <dolphin_mini|relampago_mcqueen|maquina_misterio> <entrada.glb> <saida.glb>
import { NodeIO } from '@gltf-transform/core';
import { ALL_EXTENSIONS } from '@gltf-transform/extensions';
import { dequantize, prune, simplifyPrimitive, textureCompress, weldPrimitive } from '@gltf-transform/functions';
import { MeshoptDecoder, MeshoptSimplifier } from 'meshoptimizer';
import sharp from 'sharp';

// Medidas com a frente em +X, o teto em +Y e as rodas dos lados em ±Z: centro e raio de cada eixo.
// "axes" converte para isso os modelos que vêm em outra posição.
// "liner" fecha a caixa de roda dos modelos em que pneu e carroceria eram uma peça só: remove os
// restos de pneu, põe um fundo escuro na caixa e fecha a banda de rodagem, que vinha furada.
// "inner" é a distância do meio do carro até a face de dentro da roda.
const CARS = {
  dolphin_mini: {
    widen: 1.36, bodyTris: 90000, wheelTris: 5000,
    front: { x: 0.319, y: -0.1285, r: 0.081, inner: 0.158 },
    rear: { x: -0.3195, y: -0.1275, r: 0.081, inner: 0.158 },
  },
  relampago_mcqueen: {
    widen: 1.22, liner: { inner: 0.112, r: 1.06, front: 0.215, rear: 0.235 }, bodyTris: 90000, wheelTris: 5000,
    front: { x: 0.2816, y: -0.0862, r: 0.0935, inner: 0.145 },
    rear: { x: -0.276, y: -0.0688, r: 0.1016, inner: 0.145 },
  },
  maquina_misterio: {
    widen: 1.3, tall: 0.85, axes: ([x, y, z]) => [-y / 42, z / 42, -x / 42],
    front: { x: 0.2268, y: 0.092, r: 0.093, inner: 0.13 },
    rear: { x: -0.1995, y: 0.092, r: 0.093, inner: 0.13 },
  },
};

const [, , name, input, output] = process.argv;
const car = CARS[name];
if (!car || !output) throw new Error('Uso: node split_wheels.mjs <carro> <entrada.glb> <saida.glb>');
await Promise.all([MeshoptDecoder.ready, MeshoptSimplifier.ready]);
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS).registerDependencies({ 'meshopt.decoder': MeshoptDecoder });
const doc = await io.read(input);
await doc.transform(dequantize());
for (const ext of doc.getRoot().listExtensionsUsed()) ext.dispose();

const root = doc.getRoot();
const source = root.listMeshes()[0].listPrimitives()[0];
const read = (name) => {
  const a = source.getAttribute(name).getArray().slice();
  if (car.axes) for (let i = 0; i < a.length; i += 3) a.set(car.axes([a[i], a[i + 1], a[i + 2]]), i);
  return a;
};
const pos = read('POSITION');
const nor = read('NORMAL');
const tall = car.tall ?? 1;
const uv = source.getAttribute('TEXCOORD_0').getArray();
const idx = source.getIndices().getArray();

const wheels = [
  { name: 'WheelFL', axle: car.front, side: -1 }, { name: 'WheelFR', axle: car.front, side: 1 },
  { name: 'WheelBL', axle: car.rear, side: -1 }, { name: 'WheelBR', axle: car.rear, side: 1 },
];
const inside = (v, w, inner, r) => pos[v * 3 + 2] * w.side > inner
  && Math.hypot(pos[v * 3] - w.axle.x, pos[v * 3 + 1] - w.axle.y) < r;
const inWheel = (v, w) => inside(v, w, w.axle.inner, w.axle.r);
const isScrap = (v) => car.liner && wheels.some((w) => inside(v, w, car.liner.inner, w.axle.r * 1.045));

const parts = [{ name: 'Body', tris: car.bodyTris, faces: [] }, ...wheels.map((w) => ({ ...w, tris: car.wheelTris, faces: [] }))];
for (let i = 0; i < idx.length; i += 3) {
  const k = wheels.findIndex((w) => inWheel(idx[i], w) && inWheel(idx[i + 1], w) && inWheel(idx[i + 2], w));
  if (k < 0 && isScrap(idx[i]) && isScrap(idx[i + 1]) && isScrap(idx[i + 2])) continue;
  parts[k + 1].faces.push(idx[i], idx[i + 1], idx[i + 2]);
}

let dark;
/** Peça preta simples, visível dos dois lados, a partir de quadriláteros [a, b, c, d, normal]. */
function darkPrimitive(acc, quads) {
  dark ??= doc.createMaterial('WheelWell').setBaseColorFactor([0.012, 0.012, 0.012, 1])
    .setMetallicFactor(0).setRoughnessFactor(1).setDoubleSided(true);
  const I = quads.flatMap((_, q) => [0, 1, 2, 0, 2, 3].map((i) => q * 4 + i));
  return doc.createPrimitive().setMaterial(dark)
    .setAttribute('POSITION', acc('VEC3', quads.flatMap((q) => q.slice(0, 4))))
    .setAttribute('NORMAL', acc('VEC3', quads.flatMap((q) => [q[4], q[4], q[4], q[4]])))
    .setIndices(doc.createAccessor().setType('SCALAR').setBuffer(buffer).setArray(new Uint32Array(I)));
}

/** Disco em z = inner e parede de cilindro até z = outer, do ângulo "from" ao "to" (graus). */
function drum(w, center, radius, inner, outer, from, to) {
  const steps = 32, quads = [];
  const point = (deg, z, r = radius) => [z * w.side * car.widen,
    center[1] + r * Math.sin(deg * Math.PI / 180), center[2] - r * Math.cos(deg * Math.PI / 180)];
  for (let i = 0; i < steps; i++) {
    const a = from + (to - from) * i / steps, b = from + (to - from) * (i + 1) / steps;
    const mid = (a + b) / 2 * Math.PI / 180;
    quads.push([point(a, inner, 0), point(a, inner), point(b, inner), point(b, inner, 0), [-w.side, 0, 0]]);
    quads.push([point(a, inner), point(b, inner), point(b, outer), point(a, outer), [0, Math.sin(mid), -Math.cos(mid)]]);
  }
  return quads;
}

const scene = root.listScenes()[0];
for (const n of root.listNodes()) n.dispose();
const buffer = root.listBuffers()[0];
for (const part of parts) {
  const map = new Map();
  const P = [], N = [], T = [];
  const I = part.faces.map((v) => {
    if (!map.has(v)) {
      map.set(v, map.size);
      // Frente de +X para -Z: x' = z, z' = -x. A largura (x') é multiplicada por "widen".
      P.push([pos[v * 3 + 2] * car.widen, pos[v * 3 + 1] * tall, -pos[v * 3]]);
      const n = [nor[v * 3 + 2] / car.widen, nor[v * 3 + 1] / tall, -nor[v * 3]];
      const l = Math.hypot(...n) || 1;
      N.push(n.map((c) => c / l));
      T.push([uv[v * 2], uv[v * 2 + 1]]);
    }
    return map.get(v);
  });
  let origin = [0, 0, 0];
  if (part.axle) {
    const xs = P.map((p) => p[0]);
    origin = [(xs.reduce((a, b) => Math.min(a, b)) + xs.reduce((a, b) => Math.max(a, b))) / 2, part.axle.y * tall, -part.axle.x];
  }
  const acc = (type, rows) => doc.createAccessor().setType(type).setBuffer(buffer).setArray(new Float32Array(rows.flat()));
  const prim = doc.createPrimitive().setMaterial(source.getMaterial())
    .setAttribute('POSITION', acc('VEC3', P.map((p) => p.map((c, a) => c - origin[a]))))
    .setAttribute('NORMAL', acc('VEC3', N)).setAttribute('TEXCOORD_0', acc('VEC2', T))
    .setIndices(doc.createAccessor().setType('SCALAR').setBuffer(buffer).setArray(new Uint32Array(I)));
  weldPrimitive(prim);
  if (part.tris) simplifyPrimitive(prim, { simplifier: MeshoptSimplifier, ratio: part.tris / (I.length / 3), error: 0.02 });
  console.log(part.name, I.length / 3, '->', prim.getIndices().getCount() / 3);
  const mesh = doc.createMesh(part.name).addPrimitive(prim);
  if (car.liner) {
    const outer = (w) => (w.axle === car.front ? car.liner.front : car.liner.rear);
    if (part.axle) {
      // Origem da roda no eixo: o x do tambor é medido a partir do meio do carro
      const quads = drum(part, [0, 0, 0], part.axle.r * 0.965, part.axle.inner + 0.008, outer(part) - 0.012, 0, 360);
      for (const q of quads) for (const p of q.slice(0, 4)) p[0] -= origin[0];
      mesh.addPrimitive(darkPrimitive(acc, quads));
    } else {
      mesh.addPrimitive(darkPrimitive(acc, wheels.flatMap((w) => drum(w, [0, w.axle.y, -w.axle.x],
        w.axle.r * car.liner.r, car.liner.inner, outer(w), 0, 180))));
    }
  }
  scene.addChild(doc.createNode(part.name).setMesh(mesh).setTranslation(origin));
}
await doc.transform(prune(), textureCompress({ encoder: sharp, targetFormat: 'jpeg', resize: [2048, 2048], quality: 88 }));
await io.write(output, doc);
