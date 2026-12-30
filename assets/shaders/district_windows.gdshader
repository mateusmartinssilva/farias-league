shader_type spatial;
render_mode unshaded, cull_disabled;

// Cada quad descreve uma fachada inteira. UV mede módulos de janela/andar.
// UV2 localiza o sinistro, ou aponta para fora da fachada se não houver fogo.
// COLOR.rgb guarda a cor linear do revestimento. Alpha escolhe o tipo de esquadria.
varying float depth_fade;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(.1031, .11369, .13787));
	q += dot(q, q.yzx + 19.19);
	return fract((q.x + q.y) * q.z);
}

void vertex() {
	depth_fade = smoothstep(80.0, 165.0, length(VERTEX.xz));
}

void fragment() {
	vec2 cell = floor(UV);
	vec2 p = fract(UV) - .5;
	vec2 aa = min(vec2(.38), fwidth(UV) * .57 + .002);
	float glass = hash(cell);
	float room = hash(vec2(floor(cell.x / 3.0), cell.y + 13.0));
	float type = round(COLOR.a * 3.);
	float warehouse = 1.0 - step(.5, type);
	float offices = step(1.5, type);
	float tower = step(2.5, type);

	// Paredes vulcânicas de tijolos, concreto e aço. Pingadeiras e fuligem.
	float row = smoothstep(.39 - aa.y, .48 + aa.y, abs(p.y));
	float grime = hash(vec2(floor(UV.x * 5.0), 73.0));
	vec3 wall = COLOR.rgb * (.75 + .24 * grime + .22 * glass - .31 * row);
	wall += vec3(.013, .019, .03) * smoothstep(.0, .6, p.y + .5);
	wall *= .72 + .28 * smoothstep(.0, 2.0, UV.y);

	// Grades de fábrica, vãos separados e faixas de escritórios envidraçados.
	vec2 extent = vec2(.266, .303) + vec2(.117, .06) * warehouse + vec2(.178, -.049) * offices;
	vec2 mask = 1.0 - smoothstep(extent - aa, extent + aa, abs(p));
	float window = mask.x * mask.y;
	float frame = smoothstep(.008, .023 + aa.x, abs(p.x));
	frame *= smoothstep(.008, .023 + aa.y, abs(p.y - .052));
	window *= mix(1., frame, (1. - tower) * (1. - smoothstep(.03, .13, max(aa.x, aa.y))));
	// Vidros quebrados, persianas e janelas com luz agrupadas por salas.
	float light = step(.79 - tower * .09, .46 * glass + .54 * room);
	float blinds = mix(.28, 1., step(p.y, hash(cell + vec2(7., 1.)) * 1.15 - .18));
	vec3 tint = mix(vec3(1.0, .57, .23), vec3(.26, .68, 1.0), step(.53, room + .21 * offices));
	vec3 interior = vec3(.003, .006, .014) + tint * light * (.25 + .74 * glass) * blinds;
	interior += vec3(.004, .008, .013) * (1.0 + p.y) * room;
	vec3 col = mix(wall, interior, window);

	// Os incêndios iluminam a alvenaria de baixo para cima e estouram os vidros.
	if (UV2.y >= 0.0) {
		vec2 d = UV - UV2;
		float flicker = .95 + .08 * sin(TIME * 7.1 + UV2.x) + .05 * sin(TIME * 13.0 + cell.x);
		float glow = max(.0, 1.0 - length(d * vec2(.22, .42)) + .11 * (grime - .5));
		float charred = smoothstep(.0, .75, d.y) * max(.0, 1. - abs(d.x * .38 + grime * .5));
		col *= 1.0 - .8 * charred;
		col += vec3(1.28, .16, .014) * glow * glow * flicker * (1.0 - .74 * window);
		vec2 hearth = cell + .5 - UV2;
		float broken = 1.0 - smoothstep(.24, .94, length(hearth * vec2(.37, .85)));
		col += vec3(3.6, .46, .026) * window * broken * flicker * (.48 + glass);
	}

	// Banho azulado na silhueta distante, sem pagar por névoa volumétrica.
	ALBEDO = mix(col, vec3(.049, .048, .092), depth_fade * .70);
}
