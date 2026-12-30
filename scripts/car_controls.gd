class_name CarControls
extends RefCounted
## Entradas de um carro num tick (mesmo formato do RocketSim / RLBot).

var throttle := 0.0   # -1 ré .. 1 frente
var steer := 0.0      # -1 esquerda .. 1 direita
var pitch := 0.0      # -1 nariz para baixo .. 1 nariz para cima
var yaw := 0.0        # -1 esquerda .. 1 direita
var roll := 0.0       # -1 gira para a esquerda .. 1 para a direita
var gun := false
var bazooka := false
var discard := false    # só na corrida, descarta o item guardado ou ativo
var jump := false
var boost := false
var handbrake := false  # powerslide no chão


func clamp_fix() -> void:
	throttle = clampf(throttle, -1.0, 1.0)
	steer = clampf(steer, -1.0, 1.0)
	pitch = clampf(pitch, -1.0, 1.0)
	yaw = clampf(yaw, -1.0, 1.0)
	roll = clampf(roll, -1.0, 1.0)


func write(buf: StreamPeerBuffer) -> void:
	buf.put_8(int(round(throttle * 127.0)))
	buf.put_8(int(round(steer * 127.0)))
	buf.put_8(int(round(pitch * 127.0)))
	buf.put_8(int(round(yaw * 127.0)))
	buf.put_8(int(round(roll * 127.0)))
	buf.put_u8((1 if jump else 0) | (2 if boost else 0) | (4 if handbrake else 0)
			| (8 if gun else 0) | (16 if bazooka else 0) | (32 if discard else 0))


static func read(buf: StreamPeerBuffer) -> CarControls:
	var c := CarControls.new()
	c.throttle = buf.get_8() / 127.0
	c.steer = buf.get_8() / 127.0
	c.pitch = buf.get_8() / 127.0
	c.yaw = buf.get_8() / 127.0
	c.roll = buf.get_8() / 127.0
	var b := buf.get_u8()
	c.jump = b & 1 != 0
	c.boost = b & 2 != 0
	c.handbrake = b & 4 != 0
	c.gun = b & 8 != 0
	c.bazooka = b & 16 != 0
	c.discard = b & 32 != 0
	return c


## Quantiza como na rede, para o host e o cliente simularem exatamente o mesmo input.
func quantized() -> CarControls:
	var buf := StreamPeerBuffer.new()
	write(buf)
	buf.seek(0)
	return CarControls.read(buf)


func copy() -> CarControls:
	var c := CarControls.new()
	c.throttle = throttle
	c.steer = steer
	c.pitch = pitch
	c.yaw = yaw
	c.roll = roll
	c.gun = gun
	c.bazooka = bazooka
	c.discard = discard
	c.jump = jump
	c.boost = boost
	c.handbrake = handbrake
	return c
