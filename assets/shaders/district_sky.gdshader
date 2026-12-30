shader_type sky;
render_mode use_debanding;
uniform sampler2D clouds : repeat_enable, filter_linear_mipmap;

void sky() {
	vec3 dir = EYEDIR;
	float y = max(dir.y, .0);
	vec3 dusk = mix(vec3(.56, .145, .059), vec3(.104, .069, .148), smoothstep(.015, .45, y));
	dusk = mix(dusk, vec3(.008, .016, .056), smoothstep(.26, .87, y));
	vec2 uv = dir.xz / (y + .075) * .23;
	float n = texture(clouds, uv * .42).r * .63 + texture(clouds, uv * 1.7).r * .26 + texture(clouds, uv * 5.0).r * .11;
	float smoke = smoothstep(.25, .73, n);
	vec3 out_col = mix(dusk * (1.55 - smoke), vec3(.038,.03,.055), smoke * .62);
	vec3 moon = normalize(vec3(-.34,.62,-1.));
	float d = distance(dir, moon);
	out_col += vec3(.34,.51,.81) * (.32 * exp(-d * 6.) + 2.6 * (1. - smoothstep(.058,.06,d))) * (1. - smoke * .9);
	COLOR = mix(vec3(.021,.026,.046), out_col, smoothstep(-.12,.02,dir.y));
}
