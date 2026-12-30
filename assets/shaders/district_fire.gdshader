shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;

// Um campo de ruído pequeno é amostrado em escalas e velocidades diferentes.
// Os três materiais compartilham o programa e a textura.
uniform sampler2D flow : filter_linear_mipmap, repeat_enable;
uniform int layer_id = 0; // fumaça, fogo, brasas
uniform bool fine_detail = true;

varying vec4 plume; // lado [-1,1], altura [0,1], fase e idade da brasa

void vertex() {
	float width = INSTANCE_CUSTOM.x;
	float height = INSTANCE_CUSTOM.y;
	float phase = INSTANCE_CUSTOM.z;
	float wind = INSTANCE_CUSTOM.w;
	float x = VERTEX.x * 2.0;
	float h = VERTEX.y + .5;
	vec3 eye = transpose(mat3(MODEL_MATRIX)) * (INV_VIEW_MATRIX[3].xyz - MODEL_MATRIX[3].xyz);
	vec3 right = normalize(vec3(max(.1, eye.z), 0.0, -eye.x));
	vec3 up = vec3(0.0, 1.0, 0.0);
	float age = 0.0;
	if (layer_id == 0) {
		// A corrente de vento curva o eixo da coluna, que se expande ao subir.
		float sway = sin(phase + h * 9.0 - TIME * 1.3) + .54 * sin(phase * .7 + h * 15.0 - TIME * 1.9);
		float lean = wind * (1.55 * h + 7.0 * h * h) + sway * (.4 + h);
		float span = width * (.46 + h * 1.12);
		VERTEX = vec3(lean, (.15 + h * 2.85) * height, 1.8 * h);
		VERTEX += normalize(mix(vec3(1.0, 0.0, 0.0), right, .48)) * (span * x);
	} else if (layer_id == 1) {
		// A base fica presa à fachada e a ponta se volta parcialmente à câmera.
		float flicker = sin(phase + 5.3 * TIME) * .06 + sin(phase * .4 + 8.4 * TIME) * .034;
		float lean = wind * h * h + h * .45 * sin(phase + h * 6.0 - 3.9 * TIME);
		VERTEX = vec3(lean, height * (h * (1.0 + flicker) - .14), .55 * h);
		VERTEX += normalize(mix(vec3(1.0, 0.0, 0.0), right, .25 + .28 * h)) * (width * .56 * x);
	} else {
		age = fract(phase + TIME * (.30 + .26 * fract(phase * 1.34)));
		float jitter = sin(phase * 4.1 + age * 12.0);
		float x0 = (fract(phase * 3.4) - .5) * width * .74;
		float rise = height * (.19 + age * (.65 + fract(phase * 8.2)));
		VERTEX = vec3(x0 + wind * age * age * 3.4 + age * jitter, rise, age * 1.5);
		VERTEX += right * (x * .055 + (h - .5) * age * .14 * jitter) + up * (h - .5) * .32;
	}
	plume = vec4(x, h, phase, age);
}

void fragment() {
	float x = plume.x;
	float h = plume.y;
	float t = TIME + plume.z;
	vec3 color;
	float opacity;
	if (layer_id == 0) {
		vec2 uv = vec2(.14 * x, .59 * h - t * .073);
		float curl = texture(flow, uv + vec2(.13, .42)).r - .5;
		float large = texture(flow, uv + vec2(.051 * curl, .0)).r;
		float detail = texture(flow, uv * 2.1 + vec2(.05, t * .047)).r;
		float cloud = mix(large, detail, .33);
		if (fine_detail) {
			cloud = mix(cloud, texture(flow, uv * 5.3 + vec2(t * .016, t * .15)).r, .16);
		}
		float radius = .61 + curl * .31 + (cloud - .5) * .88;
		float body = smoothstep(-.19, .17, radius - abs(x));
		float ends = smoothstep(.0, .18, h) * (1.0 - smoothstep(.46, 1.0, h + curl * .24));
		// Sombras de carvão, bordas frias e luz vinda do incêndio na base.
		vec3 soot = mix(vec3(.006, .006, .011), vec3(.087, .094, .124),
				smoothstep(.29, .82, cloud + .09 * abs(x)));
		float heat = (1.0 - smoothstep(.02, .38, h)) * (.53 + detail) * (.34 + .66 * body);
		color = soot + vec3(.78, .092, .007) * heat * heat;
		opacity = body * ends * (.79 + .18 * detail);
	} else if (layer_id == 1) {
		vec2 uv = vec2(.18 * x, .27 * h - t * .29);
		float curl = texture(flow, uv * .81 + vec2(.57, .31)).r - .5;
		float turbulence = texture(flow, uv * 1.73 + vec2(.13 * curl, t * .078)).r - .5;
		float edges = texture(flow, uv * 3.51 + vec2(.068 * turbulence, t * .27)).r - .5;
		if (fine_detail) {
			edges += .43 * (texture(flow, uv * 7.12 + vec2(.11 * curl, t * .82)).r - .5);
		}
		float side = abs(x + (curl * .76 + turbulence * .27) * (.25 + h));
		float energy = 1.04 - side * 1.12 - h * 1.04 + turbulence * .86 + edges * .39;
		float hot = smoothstep(.08, .81, energy);
		color = mix(vec3(1.64, .034, .001), vec3(4.4, .56, .012), smoothstep(.0, .42, energy));
		color = mix(color, vec3(6.9, 3.1, .31), hot * hot);
		color = mix(color, vec3(8.2, 5.5, 1.83), smoothstep(.78, 1.0, energy));
		float fade = (1.0 - smoothstep(.78, 1.0, abs(x))) * (1.0 - smoothstep(.77, 1.0, h));
		opacity = fade * smoothstep(.0, .17, h + curl * .13) * smoothstep(-.13, .16, energy);
	} else {
		float age = plume.w;
		color = mix(vec3(7.5, 3.1, .19), vec3(2.7, .11, .008), age);
		opacity = (1.0 - smoothstep(.32, 1.0, age)) * (1.0 - smoothstep(.5, 1.0, abs(x)));
	}
	ALBEDO = color;
	ALPHA = opacity;
}
