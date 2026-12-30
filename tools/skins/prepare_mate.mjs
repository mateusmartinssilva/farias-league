// Prepara o guincho Mate (malha com ossos e animações) para ser skin do jogo:
// deixa só as animações usadas, com os nomes que o jogo procura (Idle, Drive, Jump), tira delas o
// deslocamento do carro (quem move o carro é a física) e dá nome aos ossos das rodas.
//
// Uso: npm i @gltf-transform/core @gltf-transform/functions
//      node prepare_mate.mjs <Mater.glb> <saida.glb>
import { NodeIO } from '@gltf-transform/core';
import { prune } from '@gltf-transform/functions';

const CLIPS = { idle_01: 'Idle', duck_trace_01: 'Drive', totter_mater_jump_01: 'Jump' };
const NEUTRAL = 'duck_trace_idle_01';   // pose parada e simétrica: vira a pose de descanso
const ROOT_BONES = ['bone_00_t0', 'bone_01_t31'];
const WHEELS = { bone_06_t44: 'WheelFL', bone_08_t63: 'WheelFR', bone_41_t47: 'WheelBL', bone_43_t66: 'WheelBR' };
// Suspensão e eixos: presos no carro, senão as rodas saem do lugar nos pulos da animação
const AXLES = ['bone_05_t45', 'bone_07_t64', 'bone_39_t33', 'bone_40_t48', 'bone_42_t67'];
const WIDEN = 1.2;                      // o guincho é mais estreito que a hitbox

const io = new NodeIO();
const doc = await io.read(process.argv[2]);
const root = doc.getRoot();
const setters = { translation: 'setTranslation', rotation: 'setRotation', scale: 'setScale' };
for (const ch of root.listAnimations().find((a) => a.getName() === NEUTRAL).listChannels()) {
  ch.getTargetNode()[setters[ch.getTargetPath()]](ch.getSampler().getOutput().getElement(0, []));
}
for (const anim of root.listAnimations()) {
  const name = CLIPS[anim.getName()];
  if (!name) {
    for (const x of [...anim.listChannels(), ...anim.listSamplers()]) x.dispose();
    anim.dispose();
    continue;
  }
  anim.setName(name);
  for (const ch of anim.listChannels()) {
    const bone = ch.getTargetNode().getName();
    const fixed = [...ROOT_BONES, ...AXLES].includes(bone) && name !== 'Idle';
    if (fixed || WHEELS[bone]) {   // as rodas giram pela física
      ch.getSampler().dispose();
      ch.dispose();
    }
  }
}
for (const node of root.listNodes()) {
  if (WHEELS[node.getName()]) node.setName(WHEELS[node.getName()]);
}
// Frente de +Z para -Z
root.listNodes().find((n) => n.getName() === 'Mater').setRotation([0, 1, 0, 0]).setScale([WIDEN, 1, 1]);
await doc.transform(prune());
await io.write(process.argv[3], doc);
