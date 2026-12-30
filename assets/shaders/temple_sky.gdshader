shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;
uniform sampler2D clouds : repeat_enable, filter_linear_mipmap;
void fragment(){
	vec2 p = (UV - .5)*vec2(118., -64.);
	vec2 q = p*vec2(.037,.071) + vec2(.004 * TIME,0.);
	float n = texture(clouds,q).r * .64 + texture(clouds,q * 2.6).r * .25 + texture(clouds,q * 6.6).r * .11;
	vec3 col = mix(vec3(1.02,.79,.51),vec3(.063,.39,.79),smoothstep(-4.,9.,p.y));
	col = mix(col,vec3(.91,1.,1.11),smoothstep(.5,.65,n)*.91);
	float ridges = sin(p.x*.6) + .38*sin(p.x*1.2+.66) + .65*cos(p.x*.35);
	float detail = 1.96*texture(clouds,vec2(p.x*.21,.5)).r;
	col = mix(col,vec3(.29,.57,.73),1.-smoothstep(.0,.09,p.y+2.-ridges-detail));
	col = mix(col,vec3(.13,.36,.48),1.-smoothstep(.0,.08,p.y+5.+ridges-1.2*detail));
	col = mix(col,vec3(.68,.94,1.1),smoothstep(-.34,1.35,n*1.6-.06*p.y-.36)*smoothstep(.5,6.,-p.y));
	ALBEDO = col;
}
