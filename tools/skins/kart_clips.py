"""Clipes locais para pilotos de kart. Eixos de entrada no espaço do Blender."""
import json
import math
import struct
import numpy as np
from mathutils import Vector, Quaternion


def animate(output, driver, wheel_axis, motion, rig=None, extra_tracks=None):
    # Acrescenta animações de transformações locais, com as luvas e o volante na mesma curva.
    data = output.read_bytes()
    n = struct.unpack_from('<I',data,12)[0]
    doc = json.loads(data[20:20+n])
    buf = bytearray(data[28+n:28+n+doc['buffers'][0]['byteLength']])
    nodes = {ob['name']: i for i,ob in enumerate(doc['nodes'])}
    doc['animations'] = []

    def accessor(values, kind):
        arr = np.asarray(values, dtype='<u2' if kind == 'JOINTS' else '<f4')
        buf.extend(b'\0' * (-len(buf) % 4))
        view = {"buffer": 0, "byteOffset": len(buf), "byteLength": arr.nbytes}
        item = {"bufferView": len(doc['bufferViews']), "componentType": 5123 if kind == 'JOINTS' else 5126,
                "count": len(values), "type": 'VEC4' if kind == 'JOINTS' else kind}
        if kind == "SCALAR":
            item.update(min=[float(arr.min())], max=[float(arr.max())])
        buf.extend(arr.tobytes())
        doc['bufferViews'].append(view)
        doc['accessors'].append(item)
        return len(doc['accessors'])-1

    if rig:
        rig(doc, buf, nodes, accessor)

    def rot(axis, deg):
        return Quaternion(axis, math.radians(deg))

    def xyzw(q):
        return q.x, q.y, q.z, q.w

    # Do Blender (Z para cima) para o glTF (Y para cima).
    axis = Vector((wheel_axis.x, wheel_axis.z, -wheel_axis.y))
    right, up, back = (1,0,0), (0,1,0), (0,0,1)
    seat = Vector(doc['nodes'][nodes[driver+'_Tronco']]['translation'])
    neck = Vector(doc['nodes'][nodes[driver+'_Cabeca']]['translation'])
    for name, frames in (('Idle',144), ('Drive',66), ('Jump',24)):
        timeline = accessor([i/30 for i in range(frames+1)], 'SCALAR')
        channels, samplers = [], []
        doc['animations'].append({'name': name, 'channels': channels, 'samplers': samplers})
        body_pos, body_rot, head_pos, head_rot, steering = [], [], [], [], []
        for i in range(frames+1):
            lift, pitch, roll, nod, yaw, tilt, turn = motion(name, i/frames)
            body = rot(back,roll) @ rot(right,pitch)
            head = rot(up,yaw) @ rot(back,tilt) @ rot(right,nod)
            pos = seat + Vector((0,lift,0))
            body_pos.append(tuple(pos))
            body_rot.append(xyzw(body))
            head_pos.append(tuple(pos + body @ (neck-seat)))
            head_rot.append(xyzw(head))
            steering.append(xyzw(rot(axis,turn)))

        def track(targets, path, values):
            kind = 'VEC4' if path=='rotation' else 'VEC3'
            idx = len(samplers)
            samplers.append({'input':timeline, 'output':accessor(values,kind), 'interpolation':'LINEAR'})
            for target in targets:
                channels.append({'sampler':idx, 'target':{'node':nodes[target], 'path':path}})

        track([driver+'_Tronco'], 'translation', body_pos)
        track([driver+'_Tronco'], 'rotation', body_rot)
        track([driver+'_Cabeca'], 'translation', head_pos)
        track([driver+'_Cabeca'], 'rotation', head_rot)
        track([driver+'_Luvas', 'SteeringWheel'], 'rotation', steering)
        if extra_tracks:
            extra_tracks(name, frames, track, doc, nodes)

    doc['buffers'][0]['byteLength'] = len(buf)
    js = json.dumps(doc, separators=(',', ':')).encode('utf-8')
    js += b' ' * (-len(js) % 4)
    buf.extend(b'\0' * (-len(buf) % 4))
    output.write_bytes(struct.pack('<4sII', b'glTF', 2, 28+len(js)+len(buf)) +
                       struct.pack('<I4s', len(js), b'JSON') + js +
                       struct.pack('<I4s', len(buf), b'BIN\0') + buf)
