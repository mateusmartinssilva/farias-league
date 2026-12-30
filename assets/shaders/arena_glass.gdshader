shader_type spatial;
// Vidro da arena (desenhado por cima do arena.gdshader, como next_pass): quase invisível de
// frente, com um reflexo claro de lado e um brilho suave onde a bola ou o carro chegam perto.
// Visto de fora, o vidro também cobre a mureta durante a subida.
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform vec3 blue_color : source_color = vec3(0.10, 0.35, 1.0);
uniform vec3 orange_color : source_color = vec3(1.0, 0.42, 0.05);
uniform float half_z = 51.20;
uniform float height = 20.44;
uniform float glass_bottom = 4.6;
uniform float glass_top_margin = 2.6;
uniform vec3 near_a = vec3(0.0, -1000.0, 0.0);   // bola
uniform vec3 near_b = vec3(0.0, -1000.0, 0.0);   // carro do jogador

#include "res://assets/shaders/local_focus.gdshaderinc"
varying vec3 world_pos;

void vertex() {
	view_focus = camera_focus(CAMERA_VISIBLE_LAYERS, near_b);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 p = world_pos;
	bool in_goal = abs(p.z) > half_z + 0.05;
	if (in_goal || p.y < 0.01 || p.y > height - 0.01) {
		discard;
	}
	vec3 team = mix(orange_color, blue_color, smoothstep(-2.0, 2.0, p.z));
	float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 3.0);
	if (FRONT_FACING) {
		if (p.y <= glass_bottom || p.y >= height - glass_top_margin) {
			discard;
		}
		float touch = max(1.0 - smoothstep(0.0, 6.0, distance(p, near_a)), 1.0 - smoothstep(0.0, 6.0, distance(p, view_focus)));
		float foot = 1.0 - smoothstep(0.0, 3.0, p.y - glass_bottom);
		ALBEDO = mix(vec3(0.75, 0.85, 1.0), team, clamp(foot + touch, 0.0, 1.0) * 0.8);
		ALPHA = 0.015 + fres * 0.14 + foot * 0.07 + touch * touch * 0.22;
	} else {
		// Atrás do vidro, mantenha só uma indicação suave do contato das rodas.
		float gap = abs(dot(view_focus - p, mat3(INV_VIEW_MATRIX) * NORMAL));
		float r = distance(p, view_focus);
		float ring = 1.0 - smoothstep(0.006, 0.023, min(abs(r - 0.96), abs(r - 1.58)));
		ALBEDO = mix(team, vec3(1.0), 0.55);
		ALPHA = 0.015 + fres * 0.045 + ring * (1.0 - smoothstep(0.2, 0.7, gap)) * 0.13;
	}
}
