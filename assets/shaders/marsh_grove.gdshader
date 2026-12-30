shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled, world_vertex_coords;

// Uma só paleta de materiais para os lotes da margem. Cada instância leva cor,
// tipo, fase do vento e comprimento. Sem animação de nós pela CPU.
uniform sampler2D noise_map : repeat_enable, filter_linear_mipmap;
uniform float excite = 0.;
varying vec3 tint;
varying vec3 point;
varying flat float kind;

void vertex() {
    float k = INSTANCE_CUSTOM.x;
    kind = k;
    float phase = INSTANCE_CUSTOM.y * TAU;
    float w = INSTANCE_CUSTOM.z;
    vec3 origin = MODEL_MATRIX[3].xyz;
    vec3 rel = VERTEX - origin;
    float pulse = sin(TIME * 1.58 + origin.z * .29 + origin.x * .22);
    float gust = pulse * .75 + .45 * sin(TIME * 2.75 + phase);
    float shade = 1.;
    if (k > .5 && k < 1.5) {
        // Copa e colinas: bainha mais escura, cume levemente iluminado.
        float height = clamp(rel.y / max(w,.01), -1., 1.);
        VERTEX.xz += vec2(.095,.059)*gust*(1.+height)*min(1.,w*.55);
        shade = .84 + .30*height;
    } else if (k > 1.5 && k < 2.5) {
        // Pencas de salgueiro presas pelo topo.
        float bend = smoothstep(0.,1.,UV.y);
        VERTEX.xz += vec2(.125,.053)*w*bend*(gust+.38*sin(phase+TIME*2.1-UV.y*3.));
        shade = .58 + UV.y*.59;
    } else if (k > 2.5 && k < 3.5) {
        VERTEX.xz += vec2(.16,.055)*w*UV.y*UV.y*gust;
        shade = .47 + UV.y*.72;
    } else if (k > 3.5 && k < 4.5) {
        VERTEX.y += .036*sin(TIME*1.46 + origin.z*.82 + origin.x*.4);
    } else if (k > 4.5 && k < 5.5) {
        // Libélulas: o par de asas acompanha a curva do voo e bate rapidamente.
        VERTEX.y += abs(rel.x)*.75*sin(TIME*36.+phase);
        VERTEX.xz += vec2(1.4*sin(.83*TIME+phase), 1.73*cos(.56*TIME+phase));
        VERTEX.y += .45*sin(TIME*1.8+phase) + excite * .95;
    } else if (k > 5.5 && k < 6.5) {
        float a = fract(TIME*.14+phase/TAU);
        VERTEX += rel*(1.1*a-.25) + vec3(5.*a*a+.55*a*pulse, 7.2*a, .67*a*gust);
        VERTEX += rel*(-1.8*smoothstep(.68,1.,a));
        shade = .95+a*.3;
    }
    tint = COLOR.rgb * shade;
    point = VERTEX;
}

void fragment() {
    vec3 n = NORMAL;
    if (!FRONT_FACING) {n = -n;}
    NORMAL = n;
    vec2 coord = point.xz + vec2(-.63,.37) * point.y;
    float grain = texture(noise_map, coord*.058).r;
    float wash = texture(noise_map, coord*.016).r;
    vec3 col = tint*(.67 + .36*grain + .30*wash);
    if (kind > .5 && kind < 3.5) {
        float fleck = smoothstep(.47,.66,grain);
        col *= vec3(.80,.89,.91) + fleck * vec3(.39,.22,.06);
        EMISSION = col * vec3(.14,.20,.12);
    } else if (kind > 6.5 && kind < 7.5) {
        EMISSION = tint * (1.75 + .48*excite);
    } else if (kind < .5) {
        float wood = texture(noise_map, (point.xz + vec2(.02,.08)*point.y)*.217).r;
        col *= .84 + .33*wood;
    }
    ALBEDO = col;
    ROUGHNESS = .94;
}
