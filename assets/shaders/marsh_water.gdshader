shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D noise_map : repeat_enable, filter_linear_mipmap;
uniform vec3 sun_dir = vec3(.35,.55,-.75);
varying vec3 wpos;
void vertex() {
    wpos = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
}
void fragment() {
    vec2 p = wpos.xz;
    float a = texture(noise_map,p*.021+TIME*vec2(.014,-.003)).r;
    float b = texture(noise_map,p*vec2(.034,.104)-TIME*vec2(.007,.025)).r;
    float c = texture(noise_map,p*vec2(.011,.009)+a*.065).r;
    vec3 norm = normalize(vec3((a-.5)*.31,1.,(b-.5)*.31));
    vec3 eye = normalize(CAMERA_POSITION_WORLD - wpos);
    vec3 refl = reflect(-eye,norm);
    float rim = pow(1.-max(dot(eye, norm),0.),3.);
    float tree = texture(noise_map, refl.xz*.58+vec2(b*.036,.12)).r;
    float sky = smoothstep(.17,.38,refl.y+.43*(tree-.5));
    vec3 water = mix(vec3(.012,.124,.125),vec3(.047,.39,.31),c);
    vec3 mirror = mix(vec3(.04,.21,.145),vec3(.43,.78,.86),sky);
    vec3 color = mix(water, mirror, .32+.58*rim);
    color += vec3(.25,.43,.34)*smoothstep(.69,.80,b*.76+a*.24);
    color += vec3(2.8,2.1,1.2)*pow(max(0.,dot(refl,sun_dir)),92.);
    ALBEDO = color;
}
