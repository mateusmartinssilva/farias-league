extends SceneTree
## Mede a velocidade num flip em movimento: acelera, pula, flipa, aterrissa.
## Uso: godot --headless --path . --script res://tools/tests/flip_test.gd

func hspeed(car: CarPhysics) -> float:
	return Vector2(car.vel.x, car.vel.z).length() / RL.UU


func trial(name: String, pitch: float, yaw: float, boost: bool) -> void:
	var car := CarPhysics.new()
	car.reset(RL.spawn_transform(4, false))
	var c := CarControls.new()
	for i in 240:
		car.step(c, RL.DT)
	c.throttle = 1.0
	c.boost = boost
	for i in 180:  # 1.5 s acelerando
		car.step(c, RL.DT)
	var v0 := hspeed(car)
	c.jump = true
	for i in 12:
		car.step(c, RL.DT)
	c.jump = false
	for i in 6:
		car.step(c, RL.DT)
	var v_jump := hspeed(car)
	c.pitch = pitch
	c.yaw = yaw
	c.jump = true
	car.step(c, RL.DT)
	var v_flip := hspeed(car)
	c.jump = false
	var log := []
	var landed := -1.0
	for i in 240:
		car.step(c, RL.DT)
		if landed < 0.0 and car.num_wheels_contact >= 3:
			landed = i * RL.DT
		if i % 30 == 29:
			log.append("%.0f" % hspeed(car))
		if name.begins_with("FRENTE  sem") and i % 6 == 0 and i < 160:
			var f := car.forward()
			print("  t=%.2f y=%.0f pitch=%.0f° vy=%.0f rodas=%d wy=%.1f" % [i*RL.DT, car.pos.y/RL.UU, rad_to_deg(atan2(f.y, Vector2(f.x,f.z).length())) , car.vel.y/RL.UU, car.num_wheels_contact, car.ang_vel.length()])
	print("%s: antes %.0f, no ar %.0f, logo após o flip %.0f (+%.0f), aterrissou %.2fs, depois a cada 0.25s: %s" % [name, v0, v_jump, v_flip, v_flip - v_jump, landed, ", ".join(log)])


func _init() -> void:
	trial("FRENTE  sem boost", -1.0, 0.0, false)
	trial("LADO    sem boost", 0.0, 1.0, false)
	trial("FRENTE  com boost", -1.0, 0.0, true)
	quit()
