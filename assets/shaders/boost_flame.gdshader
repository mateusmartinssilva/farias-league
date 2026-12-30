shader_type spatial;
// Chama do boost: cone com ruído subindo, núcleo claro, borda e ponta somem suave.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform float radius = 0.03;
uniform float height = 1.0;          // comprimento do cone (m)
uniform vec4 core_color : source_color = vec4(1.0, 0.95, 0.75, 1.0);
uniform vec4 mid_color : source_color = vec4(1.0, 0.43, 0.065, 1.0);
uniform vec4 tip_color : source_color = vec4(0.85, 0.12, 0.02, 1.0);
uniform float intensity = 1.20;
uniform float speed = 7.0;
uniform float seed = 0.0;

varying float h;   // 0 na saída do escape, 1 na ponta

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	// CylinderMesh: y vai de -height/2 (base, no carro) a +height/2 (ponta)
	h = clamp(VERTEX.y / height + 0.5, 0.0, 1.0);
	// A raiz ocupa só a boca. O gás se expande fora dela antes de afinar.
	float width = clamp(height * 0.135, radius, 0.09);
	float flow = h * 5.0 - TIME * speed + seed;
	float wave = sin(flow * 2.7 + 5.0 * NORMAL.x) + sin(flow * 4.3 + 5.0 * NORMAL.z);
	VERTEX.xz *= mix(1.0, width / radius, smoothstep(0.0, 0.25, h)) * (1.0 + wave * h * 0.17);
	VERTEX.y += wave * h * h * height * 0.053;
}

void fragment() {
	float ang = UV.x * 6.0;
	float n = noise(vec2(ang, h * 5.0 - TIME * speed + seed)) * 0.65
		+ noise(vec2(ang * 2.0 + 3.0, h * 11.0 - TIME * speed * 1.7 + seed)) * 0.35;
	// borda do cone some (olhando de lado parece uma chama, não um sólido)
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge = 0.32 + 0.68 * smoothstep(0.035, 0.65, facing);
	// some na ponta com recorte irregular
	float tip = 1.0 - smoothstep(0.35, 1.0, h + (n - 0.5) * 0.55);
	float a = edge * tip * (0.55 + 0.75 * n);
	vec3 col = mix(core_color.rgb, mid_color.rgb, smoothstep(0.0, 0.32, h));
	col = mix(col, tip_color.rgb, smoothstep(0.28, 0.90, h));
	ALBEDO = col * a * intensity;
	ALPHA = clamp(a, 0.0, 1.0);
}
