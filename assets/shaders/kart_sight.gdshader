shader_type spatial;
render_mode cull_disabled;
uniform sampler2D paint : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float cutout = 0.;
uniform vec3 focus = vec3(0., -1000., 0.);
#include "res://assets/shaders/local_focus.gdshaderinc"
varying vec3 world;

void vertex() {
	view_focus = camera_focus(CAMERA_VISIBLE_LAYERS, focus);
	world = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
}

// Abra a visão só no trecho entre a câmera deste piloto e o kart.
void fragment() {
	vec4 tex = texture(paint, UV);
	if (tex.a < cutout) { discard; }
	vec3 ray = view_focus - CAMERA_POSITION_WORLD;
	float distance2 = dot(ray, ray);
	float t = dot(world - CAMERA_POSITION_WORLD, ray) / max(.001, distance2);
	if (t > 0. && t < 1. && distance2 < 270.) {
		float radius = .48 + t * max(1.18, sqrt(distance2) * .36);
		float d = distance(world, CAMERA_POSITION_WORLD + ray * t);
		float fade = smoothstep(.7, 1.24, d / radius);
		float grain = fract(52.982 * fract(dot(floor(FRAGCOORD.xy), vec2(.06711, .005837))));
		if (grain > .018 + .982 * fade) { discard; }
	}
	ALBEDO = tex.rgb * COLOR.rgb;
	ROUGHNESS = .88;
}
