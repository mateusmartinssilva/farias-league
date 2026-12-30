extends Node3D
## O modelo é visto de frente. O friso resolve quais das ruínas têm piso.
const Sim := preload("res://scripts/brawl_sim.gd")
var _sun := DirectionalLight3D.new()
var _env := Environment.new()
var _materials := {}

func _ready() -> void:
	var world := WorldEnvironment.new()
	world.environment = _env
	add_child(world)
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color("83cfe7")
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color("ddeafa")
	_env.ambient_light_energy = .73
	_env.glow_intensity = .31
	_sun.rotation_degrees = Vector3(-34,30,0)
	_sun.light_color = Color("ffe8bd")
	_sun.light_energy = 1.09
	add_child(_sun)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-22,-146,0)
	rim.light_color = Color("a9e5ff")
	rim.light_energy = 1.21
	add_child(rim)
	var art := preload("res://assets/fighters/temple.glb").instantiate()
	add_child(art)
	for part: MeshInstance3D in art.find_children("*","MeshInstance3D",true,false):
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for s in part.mesh.get_surface_count():
			var mat := part.get_active_material(s)
			if mat is StandardMaterial3D:
				var tint := mat.duplicate() as StandardMaterial3D
				tint.albedo_color = Color("97acce")
				tint.roughness = .88
				part.set_surface_override_material(s,tint)
	var painter := ShaderMaterial.new()
	painter.shader = preload("res://assets/shaders/temple_sky.gdshader")
	painter.set_shader_parameter("clouds",DistrictStadium.noise_texture())
	var backdrop := MeshInstance3D.new()
	var screen := QuadMesh.new()
	screen.size = Vector2(118.,64.)
	backdrop.mesh = screen
	backdrop.material_override = painter
	backdrop.position.z = -28.
	add_child(backdrop)
	for p: Vector4 in Sim.TEMPLE_PLATFORMS:
		var middle := Vector3((p.x+p.z)*.5,(p.y+p.w)*.5,-.67)
		var dir := Vector2(p.z-p.x,p.w-p.y)
		_strip(middle,dir,.109,Color("382947"),0.)
		_strip(middle+Vector3(0,.025,.04),dir,.048,Color("ffc15e"),.92)
	_quality()
	Settings.quality_changed.connect(_quality)

func _quality() -> void:
	Quality.apply_environment(_env)
	Quality.apply_sun(_sun,54.)

func _strip(mid: Vector3, dir: Vector2, depth: float, color: Color, glow: float) -> void:
	var t := MeshInstance3D.new()
	if not _materials.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.emission_enabled = glow>0.
		mat.emission = color
		mat.emission_energy_multiplier = glow
		var shape := BoxMesh.new()
		shape.material = mat
		_materials[color] = shape
	t.mesh = _materials[color]
	t.position = mid + Vector3.DOWN*.045
	t.rotation.z = dir.angle()
	t.scale = Vector3(dir.length()+.015,depth,.035)
	t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(t)
