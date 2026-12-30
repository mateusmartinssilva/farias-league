shader_type spatial;
// Visual da arena: gramado com linhas no chão, mureta escura e vidro limpo nas paredes.
// Tudo calculado pela posição no mundo, então não precisa de textura.
//
// O vidro só tem colunas finas a cada ~12 m e dois trilhos (embaixo e em cima). Para o jogador
// perceber onde a parede ou o teto está, aparecem anéis de luz no ponto mais perto da bola e do
// carro dele, que fecham conforme eles chegam (near_a e near_b).

uniform vec3 blue_color : source_color = vec3(0.10, 0.35, 1.0);
uniform vec3 orange_color : source_color = vec3(1.0, 0.42, 0.05);
uniform float half_x = 40.96;
uniform float half_z = 51.20;
uniform float height = 20.44;
uniform float corner_radius = 15.36;
uniform float glass_bottom = 4.6;
uniform float glass_top_margin = 2.6;
uniform bool open_roof = false;    // teto de vidro (mapas a céu aberto)
uniform bool ring_field = false;   // gramado em anéis em volta do centro, em vez de faixas
uniform vec3 near_a = vec3(0.0, -1000.0, 0.0);   // bola
uniform vec3 near_b = vec3(0.0, -1000.0, 0.0);   // carro do jogador

varying vec3 world_pos;
varying vec3 world_nrm;

float line_mask(float d, float w) {
	float aa = fwidth(d) * 1.5;
	return 1.0 - smoothstep(w - aa, w + aa, abs(d));
}

// Linha no meio de cada célula. A largura vem de "x", que é contínuo: a derivada de fract(x) salta
// na emenda das células e deixava riscos pontilhados.
float grid_line(float x, float w) {
	float aa = fwidth(x) * 1.5;
	return 1.0 - smoothstep(w - aa, w + aa, abs(fract(x) - 0.5));
}

// Distância (m) até a coluna mais próxima, andando pela parede. As colunas dividem cada parede em
// partes iguais e sempre caem no começo e no fim dos cantos arredondados.
float post_distance(vec3 p) {
	vec2 q = abs(p.xz);
	vec2 c = vec2(half_x, half_z) - corner_radius;
	float along;
	float gap;
	if (q.x < c.x) {
		along = q.x;
		gap = c.x / 2.0;
	} else if (q.y < c.y) {
		along = q.y;
		gap = c.y / 3.0;
	} else {
		along = atan(q.y - c.y, q.x - c.x) * corner_radius;
		gap = PI * 0.25 * corner_radius;
	}
	return abs(along - round(along / gap) * gap);
}

// Anéis de luz em volta do ponto da superfície mais perto de "o" (0 = nada, 1 = anel cheio).
float rings(vec3 p, vec3 n, vec3 o, float px) {
	float gap = abs(dot(o - p, n));          // distância do objeto até a superfície
	float strength = 1.0 - smoothstep(2.0, 9.0, gap);
	strength *= 1.0 - smoothstep(0.02, 0.2, abs(n.y) * step(abs(n.y), 0.98));   // só em parede reta e teto
	if (strength <= 0.0) {
		return 0.0;
	}
	vec3 v = o - p;
	float r = length(v - n * dot(v, n));
	float reach = 1.5 + gap * 0.45;          // fecha em cima do ponto de contato
	float a = abs(r - reach);
	float b = abs(r - reach * 0.6);
	float w = max(0.07 * strength, px * 0.5);
	return min(a, b) < w ? strength : 0.0;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 p = world_pos;
	float side = smoothstep(-2.0, 2.0, p.z);          // 1 = lado azul (+Z), 0 = lado laranja
	vec3 team = mix(orange_color, blue_color, side);
	bool in_goal = abs(p.z) > half_z + 0.05;
	float px = min(length(fwidth(p)), 0.3);           // tamanho de um pixel na superfície (m)

	if (p.y < 0.01) {
		// Chão: gramado em faixas + linhas
		float stripe = step(0.5, fract((ring_field ? length(p.xz) : p.z) / 8.0));
		vec3 grass = mix(vec3(0.035, 0.11, 0.045), vec3(0.045, 0.135, 0.055), stripe);
		grass += team * 0.025;
		float lines = 0.0;
		lines = max(lines, line_mask(p.z, 0.12));                              // linha do meio
		lines = max(lines, line_mask(length(p.xz) - 9.0, 0.12));               // círculo central
		lines = max(lines, line_mask(length(p.xz), 0.45));                     // ponto central
		// Grande área (retângulo à frente de cada gol)
		float az = abs(p.z);
		float box = max(line_mask(abs(p.x) - 18.0, 0.12) * step(az, half_z) * step(half_z - 16.0, az),
						line_mask(az - (half_z - 16.0), 0.12) * step(abs(p.x), 18.0));
		lines = max(lines, box);
		vec3 col = mix(grass, vec3(0.92), lines * 0.85);
		if (in_goal) {
			col = mix(col, team * 0.5, 0.5);
		}
		ALBEDO = col;
		ROUGHNESS = 0.9;
		SPECULAR = 0.15;
		NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	} else if (p.y > height - 0.01) {
		// Teto: vidro limpo, ou painéis lisos com juntas discretas no estádio coberto
		float ring = max(rings(p, vec3(0.0, -1.0, 0.0), near_a, px), rings(p, vec3(0.0, -1.0, 0.0), near_b, px));
		if (open_roof && ring <= 0.0) {
			discard;
		}
		float joint = max(grid_line(p.x / 16.0, 0.004), grid_line(p.z / 16.0, 0.004));
		float rim = smoothstep(half_x - 9.0, half_x - 3.0, abs(p.x)) + smoothstep(half_z - 9.0, half_z - 3.0, abs(p.z));
		ALBEDO = mix(vec3(0.085, 0.095, 0.12), vec3(0.03, 0.034, 0.045), joint);
		EMISSION = vec3(0.012, 0.014, 0.02) + team * min(rim, 1.0) * 0.05 + mix(team, vec3(1.0), 0.35) * ring * 1.4;
		ROUGHNESS = 0.8;
		NORMAL = normalize((VIEW_MATRIX * vec4(0.0, -1.0, 0.0, 0.0)).xyz);
	} else if (in_goal) {
		// Dentro do gol: rede clara com a cor do time
		float net = max(grid_line(p.x / 0.6, 0.06), grid_line(p.y / 0.6, 0.06));
		ALBEDO = mix(team * 0.25, vec3(0.9), net * 0.6);
		ROUGHNESS = 0.6;
		METALLIC = 0.2;
	} else {
		float glass_top = height - glass_top_margin;
		float ring = max(rings(p, world_nrm, near_a, px), rings(p, world_nrm, near_b, px));
		float low_rail = abs(p.y - glass_bottom) < max(0.09, px * 0.6) ? 1.0 : 0.0;
		float top_rail = abs(p.y - glass_top) < max(0.05, px * 0.5) ? 1.0 : 0.0;
		float post = post_distance(p) < max(0.05, px * 0.5) && p.y < glass_top ? 1.0 : 0.0;
		bool glass = p.y > glass_bottom && (open_roof || p.y < glass_top);
		if (glass && max(max(low_rail, top_rail), max(post, ring)) <= 0.0) {
			discard;
		}
		// Mureta (e a curva do teto no estádio coberto): painel escuro, um pouco mais claro em cima
		float up = clamp(p.y / glass_bottom, 0.0, 1.0);
		vec3 col = mix(vec3(0.035, 0.04, 0.055), vec3(0.075, 0.085, 0.11), up);
		col = mix(col, team * 0.22, 0.25);
		if (!glass) {
			col = mix(col, vec3(0.02), post);
			post = 0.0;
		}
		ALBEDO = mix(col, vec3(0.42, 0.46, 0.54), max(post, top_rail));
		EMISSION = team * (low_rail * 1.3 + top_rail * 0.25 + post * 0.06) + mix(team, vec3(1.0), 0.35) * ring * 1.4;
		ROUGHNESS = 0.55;
		METALLIC = 0.2;
	}
}
