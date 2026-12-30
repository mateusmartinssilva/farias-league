shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform sampler2D pressed : hint_default_black, repeat_disable, filter_linear;
uniform float span;
uniform bool ring_field;
uniform bool marsh;
uniform sampler2D mud_map : hint_default_black, repeat_disable, filter_linear;

varying vec3 tint;
void vertex() {
	// Janela que acompanha a câmera. Cada raiz mantém a mesma posição no mundo
	// até sumir na borda. O campo inteiro usa uma única malha de tamanho fixo.
	vec2 center = CAMERA_POSITION_WORLD.xz;
	vec2 root = mod(VERTEX.xz - center + span*.5, span) + center - span*.5;
	float distance_fade = 1. - smoothstep(span*.30,span*.49,length(vec3(root-center, CAMERA_POSITION_WORLD.y)));
	float edge = length(max(abs(root)-vec2(25.60,35.84), vec2(0.)));
	float fade = distance_fade * (1. - smoothstep(12.0,12.66,edge));
	float track = textureLod(pressed, root / vec2(84.,108.) + .5, 0.).r;
	if (marsh) {
		fade *= 1.-smoothstep(.0,.4,textureLod(mud_map,abs(root)/vec2(42.,54.),0.).r);
	}
	float seed = VERTEX.y;
	float wave = sin(dot(root,vec2(1.25,2.6)) + TIME*2.2 + seed*.83);
	float tip = UV.y;
	float bend = tip * fade * (.011*wave + .021*(seed-.5) + track*.058);
	vec2 side = INV_VIEW_MATRIX[0].xz;
	vec2 xz = root + side * UV.x * fade * (.006 + .005*seed) + vec2(bend, .34*bend);
	VERTEX = vec3(xz.x, .0006 + tip * (.027 + seed*.038) * fade * (1.-track*.89), xz.y);
	NORMAL = vec3(.0,1.,.0);
	float cut = ring_field ? length(root) : root.y;
	float stripe = smoothstep(-.12,.12,sin(cut*.785398));
	tint = mix(vec3(.033,.16,.036), vec3(.070,.253,.042),stripe);
	if (marsh) { tint *= vec3(1.48,1.09,.64); }
	float paint = min(abs(root.y),abs(length(root)-9.));
	paint = min(paint,length(root)-.32);
	tint = mix(tint,vec3(.75,.86,.75),1.-smoothstep(.075,.126,paint));
	tint *= (.61 + seed*.42 + tip*.42) * (1.-track*.45);
}

void fragment() {
	ALBEDO = tint;
	NORMAL = normalize(VIEW_MATRIX[1].xyz);
	ROUGHNESS = 1.;
}
