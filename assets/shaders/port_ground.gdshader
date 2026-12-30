shader_type spatial;
// Concreto do cais, trilhos embutidos, faixas de circulação e demarcação da carga.
uniform sampler2D base_mask : repeat_disable, filter_linear_mipmap;
uniform sampler2D wear : repeat_enable, filter_linear_mipmap_anisotropic;
uniform float half_x = 58.0;
uniform float half_z = 72.0;
uniform float height = 20.44;
uniform vec3 near_a = vec3(0., -1000., 0.);
uniform vec3 near_b = vec3(0., -1000., 0.);
#include "res://assets/shaders/local_focus.gdshaderinc"
varying vec3 wp;
varying vec3 wn;

float stripe(float d, float w, float aa) {
	return 1.0 - smoothstep(w - aa, w + aa, abs(d));
}

float repeat_d(float x, float period) {
	return abs(mod(x + period * .5, period) - period * .5);
}

float warning(vec3 p, vec3 n, vec3 o, float pixel) {
	float gap = abs(dot(o - p, n));
	float a = 1.0 - smoothstep(2., 8., gap);
	vec3 v = o - p;
	float r = length(v - n * dot(v, n));
	float reach = 1.5 + .45 * gap;
	return stripe(min(abs(r - reach), abs(r - reach * .6)), .065, pixel) * a;
}

// Faixas gastas e vagas de carga no perímetro.
vec2 markings(vec2 q, float aa) {
	vec2 v = abs(q);
	float lane = stripe(v.x - 5.4, .105, aa);
	float dashed = stripe(v.x - 5.86, .067, aa) * stripe(repeat_d(q.y, 4.), 1.25, aa);
	float divider = stripe(v.y - 16., .082, aa) * stripe(repeat_d(q.x, 6.), 2.2, aa);
	float bay = stripe(v.x - 48., 4., aa) * stripe(repeat_d(q.y, 6.), .065, aa);
	float end_bay = stripe(v.y - 60., 3., aa) * stripe(repeat_d(q.x, 6.), .062, aa);
	float chevrons = stripe(repeat_d(q.y - .61 * v.x, 2.85), .23, aa);
	float arrows = stripe(v.x, 1.18, aa) * stripe(v.y - 31., 4., aa) * chevrons;
	float corners = stripe(v.x - 43.9, .1, aa) * stripe(q.y, 55., aa);
	float rings = stripe(length(q) - 5.5, .10, aa);
	float center = stripe(v.x, .14, aa) * stripe(v.y, 2.4, aa) + stripe(v.y, .14, aa) * stripe(v.x, 2.4, aa);
	return clamp(vec2(lane + dashed + corners + arrows, bay + end_bay + divider + rings + center), vec2(0.), vec2(1.));
}

void vertex() {
	view_focus = camera_focus(CAMERA_VISIBLE_LAYERS, near_b);
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
	wn = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 p = wp;
	vec2 q = p.xz;
	vec2 side = abs(q);
	vec3 team = mix(vec3(1., .195, .035), vec3(.033, .35, 1.), smoothstep(-2., 2., p.z));
	float aa = clamp(length(fwidth(p)) * .45, .001, .32);

	if (p.y < .015) {
		float coarse = texture(wear, q * .024).r;
		float stone = texture(wear, q * .36).r;
		float grit = texture(wear, q * 2.45).r;
		float rough = clamp(.5 * coarse + stone * .2 + grit * .3, 0., 1.);
		float wet = smoothstep(.47, .66, coarse + (stone - .5) * .36);
		vec3 color = mix(vec3(.037, .035, .047), vec3(.195, .215, .245), rough);
		float seams = stripe(min(repeat_d(q.x + 1.27, 5.8), repeat_d(q.y - 1.4, 6.3)), .024, aa);
		color *= 1. - seams * .34 - wet * .17;
		// Duplicar as curvas das marcas de pneus, em vez de desenhar círculos de jogo.
		vec2 arc = vec2(length(q + vec2(-9., 2.)), length(q + vec2(8.5, -17.)));
		vec2 tire = abs(abs(arc - vec2(13., 9.5)) - vec2(.37));
		float skid = stripe(min(tire.x, tire.y), .096, aa) * smoothstep(.32, .6, rough);
		color *= 1. - .72 * skid;
		vec2 paint = markings(q, aa);
		vec2 edge = texture(base_mask, q / vec2(half_x * 2., half_z * 2.) + .5).rg;
		float marking = stripe(edge.x - .49, .095, aa / 2.8);
		float hatch = stripe(repeat_d(q.x - q.y, 1.45), .33, aa);
		paint = mix(paint, vec2(marking * hatch, 0.), 1. - smoothstep(.54, .9, edge.x));
		float worn = smoothstep(.27, .55, stone * .53 + grit * .47);
		color = mix(color, vec3(.94, .53, .06), paint.x * worn);
		color = mix(color, vec3(.60, .61, .63), min(1., paint.y) * worn * .82);
		// Frestas de aço no concreto acompanham os dois guindastes.
		float rail = abs(abs(abs(q.x) - 21.) - 1.1);
		color *= 1. - stripe(rail, .15, aa) * .77;
		color += vec3(.22, .23, .24) * stripe(rail, .053, aa);
		float shadow = (.36 + .64 * smoothstep(.0, .48, edge.x)) * (.55 + .45 * edge.y);
		color *= shadow;
		// Luz difusa dos incêndios, refletida em faixas quebradas na pista molhada.
		vec3 ray = normalize(p - CAMERA_POSITION_WORLD);
		float fres = pow(1. - min(abs(ray.y), 1.), 2.);
		vec2 hit = q + ray.xz * (9. / (.12 + abs(ray.y)));
		float streak = texture(wear, q * vec2(.08, 1.72)).r;
		float patch = clamp(.28 + .72 * wet + (streak - .5) * .9, 0., 1.);
		float source = .5 + .5 * sin(hit.x * .41 + hit.y * .24 + stone * .85);
		float ember = .91 + .06 * sin(TIME * 4.1 + q.x * .15) + .03 * sin(TIME * 9.7);
		float lanes = smoothstep(.55, .95, source);
		vec3 reflected = mix(vec3(.008, .084, .114), vec3(.55, .158, .022) * ember, lanes);
		ALBEDO = color;
		EMISSION = reflected * patch * fres * shadow * .42 + color * .065;
		ROUGHNESS = mix(.85, .34, wet);
		SPECULAR = .2;
		NORMAL = normalize((VIEW_MATRIX * vec4(0., 1., 0., 0.)).xyz);
	} else if (p.y > 1.45) {
		float glow = max(warning(p, wn, near_a, aa), warning(p, wn, view_focus, aa));
		if (glow < .035) { discard; }
		ALBEDO = team * glow;
		EMISSION = mix(team, vec3(1.), .36) * glow * 1.5;
	} else {
		// Barreira de concreto com chapas pretas e amarelas e refletores.
		float along = side.x > 42. && side.y < 56. ? p.z : (side.y > 56. && side.x < 42. ? p.x : side.x - side.y);
		vec2 uv = vec2(along, p.y);
		float dirt = texture(wear, uv * .26).r;
		float dash = stripe(repeat_d(along + p.y * .72, 1.25), .32, aa);
		float band = stripe(p.y - 1.08, .22, aa);
		float joint = stripe(repeat_d(along, 5.), .035, aa);
		vec3 stripe_col = mix(vec3(.014), vec3(.91, .38, .02), dash);
		vec3 cement = vec3(.15,.16,.18) * (.4 + dirt);
		ALBEDO = mix(cement, stripe_col * (.4 + dirt), band) * (1. - joint * .68);
		EMISSION = team * stripe(p.y - 1.39, .044, aa) * 1.3 + vec3(1., .52, .12) * stripe(repeat_d(along, 5.), .23, aa) * stripe(p.y - .55, .07, aa);
		ROUGHNESS = .8;
	}
}
