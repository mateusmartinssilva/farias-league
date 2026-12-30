class_name Quality
## Qualidade gráfica (Baixa, Média, Alta). Só muda o desenho: a física e a rede são iguais em
## todos os níveis, então dá para jogar em LAN com cada PC num nível diferente.
##
## O nível escolhido fica em Settings.quality; quem monta cenário chama as funções daqui ao
## construir e de novo no sinal Settings.quality_changed.

enum { LOW, MEDIUM, HIGH }

const NAMES := ["Baixa", "Média", "Alta"]
const HINTS := [
	"Para PCs com vídeo integrado: imagem menos nítida, sem sombras, sem brilho e com menos torcida.",
	"Sombras e suavização de bordas mais leves, sem feixes dos refletores.",
	"Resolução nativa, sombras detalhadas, torcida completa, vidro e feixes de luz.",
]

const LEVELS := [
	{
		"msaa": Viewport.MSAA_DISABLED,
		"scale": 0.7,            # resolução do 3D (o HUD e os menus continuam nítidos)
		"lod": 4.0,              # px de erro aceito ao simplificar os modelos (1 = imperceptível)
		"shadows": false,
		"shadow_atlas": 1024,
		"shadow_mode": DirectionalLight3D.SHADOW_ORTHOGONAL,
		"shadow_distance": 0.5,  # fração da distância de sombra da Alta
		"glow": false,
		"crowd": 0.35,           # fração da torcida
		"beams": false,          # feixes de luz dos refletores
		"glass": false,          # tom e reflexo do vidro (a grade da parede continua)
		"particles": 0.5,
	},
	{
		"msaa": Viewport.MSAA_DISABLED,
		"scale": 0.9,
		"lod": 2.0,
		"shadows": true,
		"shadow_atlas": 1024,
		"shadow_mode": DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
		"shadow_distance": 0.45,
		"glow": true,
		"crowd": 0.7,
		"beams": false,
		"glass": true,
		"particles": 0.75,
	},
	{
		"msaa": Viewport.MSAA_DISABLED,
		"scale": 1.0,
		"lod": 1.0,
		"shadows": true,
		"shadow_atlas": 2048,
		"shadow_mode": DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
		"shadow_distance": 1.0,
		"glow": true,
		"crowd": 1.0,
		"beams": true,
		"glass": true,
		"particles": 1.0,
	},
]

static var level := HIGH


static func value(key: String) -> Variant:
	return LEVELS[level][key]


## Nível para a primeira vez que o jogo abre: vídeo integrado (ou sem placa) começa na Baixa.
static func detect() -> int:
	match RenderingServer.get_video_adapter_type():
		RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
			return MEDIUM
	return LOW


static func apply_viewport(vp: Viewport) -> void:
	vp.msaa_3d = value("msaa")
	# Suavização em uma passada. Mudar a qualidade durante uma partida não
	# precisa mais alternar a quantidade de amostras dos buffers da cena.
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if level == LOW else Viewport.SCREEN_SPACE_AA_FXAA
	vp.scaling_3d_scale = value("scale")
	vp.mesh_lod_threshold = value("lod")


## Mantém a interface na resolução original. Não deixa a tela cheia em monitores
## grandes multiplicar o trabalho do 3D na Baixa ou na Média.
static func match_scale(size: Vector2i, step: int) -> float:
	var nominal: float = value("scale")
	if level == HIGH:
		return nominal
	var limit := 1152 * 648 if level == LOW else 1600 * 900
	var base := minf(nominal, sqrt(float(limit) / maxi(1, size.x * size.y)))
	return maxf(0.25, base * (1.0 - 0.15 * step))


static func apply_shadow_atlas() -> void:
	RenderingServer.directional_shadow_atlas_set_size(value("shadow_atlas"), true)


static func apply_environment(env: Environment) -> void:
	env.glow_enabled = value("glow")


## max_distance: distância da sombra na qualidade Alta.
static func apply_sun(sun: DirectionalLight3D, max_distance: float) -> void:
	sun.shadow_enabled = value("shadows")
	sun.directional_shadow_mode = value("shadow_mode")
	sun.directional_shadow_max_distance = max_distance * float(value("shadow_distance"))


static func apply_arena(arena_mat: Material, glass: Material) -> void:
	arena_mat.next_pass = glass if value("glass") else null


static func particles(amount: int) -> int:
	return maxi(1, roundi(amount * float(value("particles"))))
