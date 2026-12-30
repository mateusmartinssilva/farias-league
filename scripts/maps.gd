class_name Maps
## O porto é exclusivo do combate sem bola. As pistas de corrida ficam fora
## das listas de arenas, inclusive na seleção de treino.
## O id viaja pela rede e fica gravado nas configurações, então não mude o de um mapa que já existe.

const FARIAS := "farias"
const CHAMPIONS := "champions"
const MARSH := "brejo"
const RING := "altamar"
const TEMPLE := "templo"
const BRAWL_LIST := [TEMPLE,RING]
const Mud := preload("res://scripts/marsh_mud.gd")

const DISTRICT := "district13"
const PORT := "porto"
const KART := "lider"
const WALUIGI := "waluigi"
const KART_LIST := [KART, WALUIGI]
const LIST := [FARIAS, CHAMPIONS, DISTRICT]
const SOCCER_LIST := [FARIAS, CHAMPIONS, DISTRICT, MARSH]
const NAMES := {TEMPLE: "Templo", MARSH: "Brejo do Sol", RING: "Doca nas Nuvens", FARIAS: "Farias Arena", CHAMPIONS: "Champions Field", DISTRICT: "Distrito 13", PORT: "Porto de Ferro", KART: "Circuito Líder", WALUIGI: "Waluigi Stadium"}
const BATTLE_LIST := [FARIAS, CHAMPIONS, DISTRICT, PORT]


static func for_rules(rule: int) -> Array:
	if rule == Net.Rules.BRAWL:
		return BRAWL_LIST
	if rule == Net.Rules.TEAMS:
		return SOCCER_LIST
	if rule == Net.Rules.KART:
		return KART_LIST
	return available(rule == Net.Rules.TWISTED_METAL)


static func valid_track(id: String) -> String:
	return id if id in KART_LIST else KART


static func available(battle: bool) -> Array:
	return BATTLE_LIST if battle else LIST


## Id conhecido, ou o mapa padrão (ex.: o host tem um mapa que esta versão ainda não tem).
static func valid(id: String, battle := false) -> String:
	if id == PORT:
		return PORT if battle else DISTRICT
	return id if id in LIST or (id == MARSH and not battle) else FARIAS


static func next(id: String, step: int, battle := false) -> String:
	var choices := available(battle)
	return choices[wrapi(choices.find(valid(id, battle)) + step, 0, choices.size())]


## Estádio a céu aberto: o teto da arena vira vidro com grade.
static func is_open_air(id: String) -> bool:
	return id in [FARIAS, CHAMPIONS, MARSH] or is_industrial(id)


static func is_industrial(id: String) -> bool:
	return id == DISTRICT or id == PORT


static func create_stadium(id: String) -> Stadium:
	if id == MARSH:
		return preload("res://scripts/marsh_stadium.gd").new()
	if id == PORT:
		return PortStadium.new()
	if id == DISTRICT:
		return DistrictStadium.new()
	return ChampionsStadium.new() if id == CHAMPIONS else Stadium.new()


static func apply_arena(id: String, arena_mat: ShaderMaterial) -> void:
	if id == PORT:
		arena_mat.shader = preload("res://assets/shaders/port_ground.gdshader")
		arena_mat.set_shader_parameter("half_x", PortLayout.HX)
		arena_mat.set_shader_parameter("half_z", PortLayout.HZ)
		arena_mat.set_shader_parameter("base_mask", PortSurface.ground_mask())
		arena_mat.set_shader_parameter("wear", DistrictStadium.noise_texture())
		return
	arena_mat.set_shader_parameter("half_x", RL.ARENA_HALF_X)
	arena_mat.set_shader_parameter("half_z", RL.ARENA_HALF_Z)
	if id == DISTRICT:
		arena_mat.shader = preload("res://assets/shaders/district_road.gdshader")
		arena_mat.set_shader_parameter("wear", DistrictStadium.noise_texture())
		return
	arena_mat.shader = preload("res://assets/shaders/arena.gdshader")
	arena_mat.set_shader_parameter("open_roof", is_open_air(id))
	arena_mat.set_shader_parameter("marsh", id == MARSH)
	arena_mat.set_shader_parameter("glass_bottom", 1.05 if id == MARSH else 4.6)
	if id == MARSH:
		arena_mat.set_shader_parameter("mud_map", Mud.texture())
	arena_mat.set_shader_parameter("ring_field", id == CHAMPIONS)
	arena_mat.set_shader_parameter("turf", preload("res://assets/maps/turf.png"))


## A luz e o disco no céu têm sempre a mesma direção, inclusive na garagem.
static func sun_angles(id: String) -> Vector3:
	if id == MARSH:
		return Vector3(-29, -146, 0)
	if id == WALUIGI:
		return Vector3(-30, 145, 0)
	return Vector3(-21, 155, 0) if id == CHAMPIONS else Vector3(-24, -155, 0)


static func light_pitch(id: String, sun: DirectionalLight3D) -> void:
	sun.rotation_degrees = sun_angles(id)
	sun.light_color = Color("ffcc91") if id in [CHAMPIONS, WALUIGI] else Color("fff3dc")
	sun.light_energy = 1.54
	if id == MARSH:
		sun.light_color = Color("ffedc4")
		sun.light_energy = 1.69


static func apply_sky(id: String, env: Environment) -> void:
	if is_industrial(id):
		DistrictStadium.light_world(env)
		if id == PORT:
			env.fog_light_color = Color("465568")
			env.fog_density = .0021
		return
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = preload("res://assets/shaders/field_sky.gdshader")
	sky_mat.set_shader_parameter("sun_dir", Basis.from_euler(sun_angles(id) * (PI / 180.0)).z)
	sky_mat.set_shader_parameter("sunset", id in [CHAMPIONS, WALUIGI])
	sky_mat.set_shader_parameter("clouds", DistrictStadium.noise_texture())
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d5d3fa") if id in [CHAMPIONS, WALUIGI] else Color("c7dfff")
	env.ambient_light_energy = .57
	env.fog_enabled = true
	env.fog_light_color = Color("ffb48a") if id in [CHAMPIONS, WALUIGI] else Color("c3e1fa")
	env.fog_density = .00050
	env.fog_sky_affect = 0.0
	if id == MARSH:
		env.fog_light_color = Color("b2dfca")
		env.fog_density = .00165
		env.ambient_light_color = Color("c4e9ff")
		env.ambient_light_energy = .62
