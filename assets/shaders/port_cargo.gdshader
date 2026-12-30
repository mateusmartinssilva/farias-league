shader_type spatial;

// Uma caixa por contêiner. Posição e face no espaço local da caixa unitária,
// cor e código de inventário por instância, mesmo nas pilhas do horizonte.
uniform sampler2D wear : filter_linear_mipmap, repeat_enable;
uniform sampler2D stamps : filter_linear_mipmap, repeat_disable;
uniform vec3 focus = vec3(0., -1000., 0.);
#include "res://assets/shaders/local_focus.gdshaderinc"
varying vec3 local;
varying vec3 world;
varying flat vec3 face;
varying flat vec4 paint;

void vertex() {
	view_focus = camera_focus(CAMERA_VISIBLE_LAYERS, focus);
	local = VERTEX * vec3(12., 3.1, 3.4);
	world = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
	face = NORMAL;
	paint = INSTANCE_CUSTOM;
}

float line(float x, float r, float aa) {
	return 1. - smoothstep(r - aa, r + aa, abs(x));
}

void fragment() {
	vec3 ray = view_focus - CAMERA_POSITION_WORLD;
	float length2 = dot(ray, ray);
	// Recorte opaco pontilhado só entre a câmera e a carroceria.
	// Não revela adversários atrás do obstáculo à frente do jogador.
	if (length2 < 120. && length2 > .001) {
		vec3 d = world - CAMERA_POSITION_WORLD;
		float t = dot(d, ray) / length2;
		if (t > 0. && t < 1.) {
			float radius = .16 + 1.01 * t;
			float fade = smoothstep(radius * .68, radius * 1.28, length(d - t * ray));
			float grain = fract(52.982 * fract(dot(floor(FRAGCOORD.xy), vec2(.06711, .005837))));
			if (grain > .07 + .93 * fade) { discard; }
		}
	}

	bool door = abs(face.x) > .5;
	bool roof = abs(face.y) > .5;
	vec2 p = vec2(door ? -local.z * face.x : (roof ? local.x : local.x * face.z), roof ? local.z : local.y);
	vec2 extent = vec2(door ? 1.7 : 6., roof ? 1.7 : 1.55);
	vec2 edge = extent - abs(p);
	vec2 dx = clamp(fwidth(p) * .57, vec2(.001), vec2(.18));
	float rim = min(edge.x, edge.y);
	float aa = max(dx.x, dx.y);
	float seed = paint.a * .731;
	float dirt = texture(wear, p * vec2(.43, .14) + seed).r;
	float scuff = texture(wear, p * vec2(.17, .71) - seed).r;
	float rib = fract(p.x / .43);
	float ripple = smoothstep(.04, .14, rib) - smoothstep(.42, .52, rib);
	float crest = line(rib - .09, .043, dx.x * 2.);
	float detail = 1. - smoothstep(.038, .17, dx.x);
	vec3 metal = paint.rgb * (1. + detail * (.34 * ripple - .21 + crest * .46));
	metal *= .63 + .49 * dirt + .29 * scuff;
	vec3 ivory = vec3(.91, .83, .67);
	vec3 caution = vec3(.98, .55, .046);
	vec3 dark = vec3(.015, .018, .029);
	float striped = line(fract((p.x - p.y * .67) / .45) - .5, .25, aa * 2.1);
	vec3 bands = mix(dark, caution, striped);
	float trim = line(rim, .126, aa);
	float scratch = smoothstep(.61, .79, scuff * .73 + dirt * .27 + .1 * trim);
	vec3 ink = vec3(0.);
	if (!door) {
		// Emblema de três pontas e matrícula pintados sobre a chapa.
		float x = (p.x + 1.15) * .127 + .5;
		float y = .5 - p.y * .63;
		if (x > 0. && x < 1. && y > .0 && y < 1.) {
			float stamp = texture(stamps, vec2(x, (floor(paint.a) + y) / 16.)).r;
			float wash = .67 + .21 * ripple * detail;
			metal = mix(metal, ivory, wash * stamp * (1. - scratch));
		}
		float arrows = line(fract((p.x - abs(p.y) * -.63) / .76) - .5, .22, dx.x * 1.8);
		float field = line(p.x + .63 * abs(p.y) - 4.56, 1.14, aa) * line(p.y, .69, aa);
		metal = mix(metal, caution, arrows * field * .9);
	} else {
		// Folhas, varetas de travamento, puxadores e placa de risco.
		metal *= 1. - line(p.x, .022, dx.x) * .94;
		metal = mix(metal, dark, line(abs(p.x) - .85, .15, dx.x) * line(p.y + .67, .32, dx.y));
		float rod = min(abs(abs(p.x) - .26), abs(abs(p.x) - 1.35));
		float handle = line(p.y + .78, .041, dx.y) * line(abs(p.x) - .51, .31, dx.x);
		float chrome = max(line(rod, .042, dx.x), handle);
		metal = mix(metal, dark, line(rod, .081, dx.x));
		metal = mix(metal, vec3(.44, .5, .6), chrome);
		float diamond = abs(p.x - .83) + abs(p.y - .34);
		metal = mix(metal, dark, line(diamond, .45, aa));
		metal = mix(metal, caution, line(diamond, .38, aa));
		metal = mix(metal, dark, line(p.x - .83, .043, dx.x) * line(p.y - .39, .16, dx.y));
		metal = mix(metal, ivory, line(p.x + .84, .34, dx.x) * line(p.y - .56, .29, dx.y));
		metal *= 1. - .86 * line(p.x + .84, .29, dx.x) * line(p.y - .61, .12, dx.y);
	}
	// Longarinas, cantoneiras e catadióptricos.
	metal *= .41 + .59 * smoothstep(.10, .31, rim);
	metal = mix(metal, paint.rgb * .66, trim);
	metal *= 1. - line(rim, .024, aa) * .81;
	metal += vec3(.13, .14, .15) * line(rim - .105, .014, aa);
	float corner = line(edge.x, .25, dx.x) * line(edge.y, .23, dx.y);
	metal = mix(metal, dark, corner);
	metal = mix(metal, bands, line(edge.x - .4, .14, dx.x) * line(edge.y, .81, dx.y));
	if (!roof) {
		ink = vec3(1.4, .64, .07) * line(edge.y - .26, .044, dx.y) * line(edge.x - .93, .36, dx.x);
	}
	metal = mix(metal, vec3(.124, .05, .02), scratch * .6);
	metal *= .70 + .30 * smoothstep(0., .45, world.y);
	ALBEDO = metal;
	EMISSION = metal * .29 + ink;
	ROUGHNESS = .76;
	SPECULAR = .18;
}
