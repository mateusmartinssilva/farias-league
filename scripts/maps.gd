class_name Maps
## A arena portuária só existe no combate sem bola. Todos os outros mapas
## usam as medidas de RL e a mesma malha com gols.
## O id viaja pela rede e fica gravado nas configurações, então não mude o de um mapa que já existe.

const FARIAS := "farias"
const CHAMPIONS := "champions"

const DISTRICT := "district13"
const PORT := "porto"
const LIST := [FARIAS, CHAMPIONS, DISTRICT]
const NAMES := {FARIAS: "Farias Arena", CHAMPIONS: "Champions Field", DISTRICT: "Distrito 13", PORT: "Porto de Ferro"}
const BATTLE_LIST := [FARIAS, CHAMPIONS, DISTRICT, PORT]


static func available(battle: bool) -> Array:
	return BATTLE_LIST if battle else LIST


## Id conhecido, ou o mapa padrão (ex.: o host tem um mapa que esta versão ainda não tem).
static func valid(id: String, battle := false) -> String:
	if id == PORT:
		return PORT if battle else DISTRICT
	return id if id in LIST else FARIAS


static func next(id: String, step: int, battle := false) -> String:
	var choices := available(battle)
	return choices[wrapi(choices.find(valid(id, battle)) + step, 0, choices.size())]


## Estádio a céu aberto: o teto da arena vira vidro com grade.
static func is_open_air(id: String) -> bool:
	return id == CHAMPIONS or is_industrial(id)


static func is_industrial(id: String) -> bool:
	return id == DISTRICT or id == PORT


static func create_stadium(id: String) -> Stadium:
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
	arena_mat.set_shader_parameter("ring_field", id == CHAMPIONS)


## Céu do mapa. O padrão é um estádio coberto e fica com o fundo escuro de quem chamou.
static func apply_sky(id: String, env: Environment) -> void:
	if is_industrial(id):
		DistrictStadium.light_world(env)
		if id == PORT:
			env.fog_light_color = Color("465568")
			env.fog_density = .0021
		return
	if not is_open_air(id):
		return
	# A luz ambiente continua a mesma dos outros mapas; só o fundo vira um céu de anoitecer.
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.03, 0.05, 0.13)
	sky_mat.sky_horizon_color = Color(0.30, 0.24, 0.36)
	sky_mat.sky_curve = 0.12
	sky_mat.ground_horizon_color = Color(0.12, 0.11, 0.17)
	sky_mat.ground_bottom_color = Color(0.03, 0.03, 0.05)
	sky_mat.sun_angle_max = 0.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.64, 0.80)
