shader_type sky;
render_mode disable_fog;
void sky(){
	vec2 p = EYEDIR.xy;
	float h = smoothstep(-.31,.47,p.y);
	vec3 sky = mix(vec3(.82,.20,.115),vec3(.044,.035,.23),h);
	sky = mix(sky,vec3(.035,.036,.153),smoothstep(.14,.62,p.y));
	float sun = distance(p,vec2(.145,.157));
	sky += vec3(.95,.36,.08)*exp(-sun*11.) + vec3(.98,.71,.26)*(1.-smoothstep(.057,.058,sun));
	float ribbon = .046*sin(p.x*8.+2.) + .034*sin(p.x*11.)+.015*sin(p.x*29.);
	sky += vec3(.19,.061,.085)*smoothstep(.85,1.,cos((p.y+ribbon)*28.));
	COLOR=sky;
}
