shader_type sky;
render_mode use_debanding;

uniform sampler2D clouds : repeat_enable, filter_linear_mipmap;
uniform vec3 sun_dir;
uniform bool sunset = false;

void sky() {
	vec3 ray = EYEDIR;
	float h = max(ray.y, 0.0);
	float radius = distance(ray, sun_dir);
	float glow = exp(-radius * 3.6);
	vec3 rim = sunset ? vec3(1.14, .43, .19) : vec3(.58, .78, 1.);
	vec3 horizon = sunset ? vec3(.22, .15, .36) : vec3(.04, .23, .63);
	vec3 top = sunset ? vec3(.043, .122, .35) : vec3(.027, .184, .57);
	vec3 sky = mix(rim, horizon, smoothstep(.02, .55, h));
	sky = mix(sky, top, smoothstep(.29, .98, h));
	vec3 sunlight = sunset ? vec3(1.,.56,.21) : vec3(1.,.78,.38);
	vec2 uv = ray.xz * .18 / (h + .12);
	uv.x += sunset ? .64 : .05;
	float detail = texture(clouds, uv * 3.7).r * .24 + texture(clouds, uv * 11.).r * .09;
	float shape = texture(clouds, uv).r * .67 + detail;
	float fill = smoothstep(.51, .65, shape) * smoothstep(.045, .3, h);
	float shade = texture(clouds, uv + sun_dir.xz*.024).r * .67 + detail;
	float edge = smoothstep(-.08, .06, shape - shade);
	vec3 cloud = mix(sunset ? vec3(.36,.24,.33) : vec3(.53,.77,1.02),
					sunset ? vec3(1.21,.56,.31) : vec3(1.28,1.44,1.59), edge);
	sky = mix(sky, cloud, fill * smoothstep(.11,.37,radius));
	sky += sunlight * (glow * (sunset ? .54 : .28) + exp(-radius * 18.) * .68);
	float disc = sunset ? .049 : .037;
	sky += sunlight * 4.0 * (1.0 - smoothstep(disc-.001,disc+.001,radius));
	COLOR = mix(vec3(.075,.11,.16), sky, smoothstep(-.14,.06,ray.y));
}
