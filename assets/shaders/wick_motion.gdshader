shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;
uniform sampler2D tex : source_color,filter_linear_mipmap_anisotropic,repeat_disable;
// No GLB o eixo X da malha aponta para a frente. O nó WickBody o alinha ao -Z do carro.
// UV2.x identifica cada peça, assim todas usam a mesma superfície, textura e LOD.
uniform vec4 gait;    // tempo, intensidade da corrida, boost e fase da passada
uniform vec3 posture; // deslocamento vertical, inclinação da coluna e suspensão no ar
uniform vec4 leap;    // impulso, subida/descida, balanço em voo e compressão ao pousar
varying flat int part;

vec2 turn(vec2 v,float a) {
	float c=cos(a);float b=sin(a);
	return vec2(c*v.x-b*v.y,b*v.x+c*v.y);
}

// Posição da articulação entre dois ossos de comprimentos a e b.
vec2 hinge(vec2 top,vec2 tip,float a,float b,float signx) {
	vec2 reach=tip-top;
	float r=max(.001,length(reach));
	float k=clamp(.5*(r*r+a*a-b*b)/r,0.,r);
	float side=sqrt(max(.0,a*a-k*k)+.00005);
	return top+reach*(k/r)+signx*vec2(-reach.y,reach.x)*(side/r);
}

vec2 bone(vec2 p,vec2 a,vec2 b,vec2 c,vec2 d) {
	vec2 rest=b-a;
	vec2 dest=d-c;
	vec2 delta=p-a;
	float u=dot(delta,rest)/dot(rest,rest);
	float v=dot(delta,vec2(-rest.y,rest.x))/length(rest);
	return c+dest*u+(vec2(-dest.y,dest.x)/max(length(dest),.00001))*v;
}

void vertex() {
	part=int(round(UV2.x*8.));
	float clock=gait.x, moving=gait.y, power=gait.z, phase=gait.w;
	float rise=posture.x, tilt=posture.y;
	vec3 p=VERTEX;
	float x=p.x,y=p.y,z=p.z;
	float blaze=power;
	float run=moving;
	float flight=posture.z, kick=leap.x, climb=leap.y, cycle=leap.z, crouch=leap.w;
	float breath=sin(clock*3.45);
	float gallop=sin(phase*6.283185);
	float weight=0.;
	float norm_rot=0.;
	if(part==0 || part==7) {
		// Piloto e paletó. A cabeça gira na base do pescoço e a mão fica na coleira.
		float trunk=smoothstep(.28,.389,y);
		float bend=-.028*breath*(1.-run)-run*(.122+.046*gallop)-.224*blaze;
		// Acompanha o arranque e amortece o impacto dobrando o tronco.
		bend-=flight*(.145+.165*kick+.038*sin(cycle-.8))+.225*crouch;
		float hand=1.-smoothstep(.083,.197,x)*(1.-smoothstep(.326,.485,y));
		p.xy=vec2(.033,.336)+turn(p.xy-vec2(.033,.336),bend*trunk*hand);
		norm_rot=bend*trunk*hand;
		float gaze=smoothstep(.476,.549,y);
		float twist=(.14*sin(clock*2.0-.5)-.11)*(1.-run)*(1.-flight)+.022*gallop*run;
		p.xz=vec2(.089,0.)+turn(p.xz-vec2(.089,0.),twist*gaze);
		NORMAL.xz=turn(NORMAL.xz,twist*gaze);
		float lift=-bend*.64*gaze;
		vec2 pivot=vec2(.033,.336)+turn(vec2(.047,.173),bend);
		p.xy=pivot+turn(p.xy-pivot,lift);
		norm_rot+=lift;
		p.y+=.005*run*sin(phase*TAU-1.)*trunk;
		float boot=1.-smoothstep(.09,.253,y);
		p.xy=vec2(.084,.233)+turn(p.xy-vec2(.084,.233),boot*(run*(-.20-.108*gallop)-flight*(.25+.17*kick+.08*sin(cycle))));
	} else if(part==6) {
		float w=smoothstep(.202,.336,-x);
		float wag=-.19*breath-.45*run+.57*blaze+.105*gallop*run;
		wag+=flight*(-.63+.44*climb+.30*sin(cycle-1.4*w))-.40*crouch;
		p.xy=turn(p.xy-vec2(-.203,.256),w*wag)+vec2(-.203,.256);
		p.z+=w*(.069*sin(6.1*clock-1.5*w)-.04)*(1.-.72*run)-.042*w*run;
		p.z+=flight*w*.032*sin(1.55*cycle-w);
	} else {
		bool front=(part==1);
		if(front) {
			float head=smoothstep(.218,.308,x)*smoothstep(.245,.318,y);
			float nod=.046*sin(clock*3.45-.7)*(1.-run)+run*(-.085+.041*gallop)-.067*blaze;
			nod+=flight*(-.13*climb+.059*sin(cycle-.8))-.115*crouch;
			p.xy=turn(p.xy-vec2(.223,.292),nod*head)+vec2(.223,.292);
			float look=(.30*sin(clock*1.96-1.95)+.055)*(1.-run)*(1.-flight);
			p.xz=turn(p.xz-vec2(.207,0.),head*look)+vec2(.207,0.);
			norm_rot=nod*head;
			NORMAL.xz=turn(NORMAL.xz,head*look);
			p.y+=.003*breath*(1.-run)*smoothstep(.16,.29,y);
		}
		// As duas patas do mesmo lado pousam em momentos diferentes.
		float side=(front ? step(-.009,z) : ((part==2 || part==4) ? 1. : 0.));
		float ph=fract(phase+(front? 0.:.477)+.146*(side-.5));
		float swing=-sin(ph*TAU);
		float air=smoothstep(.14,.47,ph)*(1.-smoothstep(.52,.885,ph));
		float land=smoothstep(.08,.30,ph)*(1.-smoothstep(.64,.92,ph));
		float a=(.120+.024*blaze);
		float dx=swing*a;
		float dy=air*(.070+.012*blaze)+land*.033*abs(swing);
		vec2 wrist=vec2(front ? mix(.193,.216,side) : mix(-.176,-.166,side),.034);
		float stride=run;
		float hock=-.06+.62*swing+.34*air;
		float angle=-.65*air+.24*land*swing;
		if (flight>0. || crouch>0.) {
			// Reutiliza as articulações da corrida. As patas de trás dão impulso,
			// passam sob o quadril no topo e se abrem antes do apoio das dianteiras.
			float side_sign=2.*side-1.;
			float wave=cycle+(front?0.:1.85)+side_sign*.78;
			float down=smoothstep(.04,.91,-climb);
			float stretch=clamp(kick+.54*max(0.,climb),0.,1.);
			float fold=(1.-stretch)*(1.-down);
			float reach=front ? .14*stretch-.054*fold+.069*down
			                 : -.14*stretch+.087*fold+.009*down;
			float paddle=sin(wave), flex=cos(wave);
			reach+=(.031+.018*fold)*paddle;
			float height=front ? .086*stretch+.095*fold+.009*down
			                   : .066*stretch+.092*fold+.037*down;
			height+=(front ? .014 : .023)*flex+.009*fold*flex;
			float stance=max(run,crouch);
			float running=run/max(.001,stance);
			stride=mix(stance,1.,flight);
			float blend=flight/max(.001,stride);
			dx=mix(dx*running,reach,blend);
			dy=mix(dy*running,height,blend);
			land=mix(land*running,1.,blend);
			hock=mix(hock*running,-1.14*stretch+.69*fold+.22*paddle,blend);
			air=mix(air*running,fold+.28*stretch,blend);
			float curl=front ? .38*stretch-.95*fold : -1.32*stretch-.36*fold;
			angle=mix(angle*running,curl-.16*paddle,blend);
			p.z+=flight*side_sign*(.019+.015*flex)*(1.-smoothstep(.05,.175,y));
		}
		vec2 target=wrist+vec2(dx,dy-(1.-land)*(rise+sin(tilt)*(wrist.x+dx)));
		vec2 pos=p.xy;
		vec2 pad=turn(pos-wrist,angle)+target;
		if (front) {
			weight=(1.-smoothstep(.148,.226,y))*max(1.-smoothstep(.114,.149,y),smoothstep(.113,.168,x)*smoothstep(.013,.049,abs(z+.007)));
			vec2 sh=vec2(wrist.x-.006,.209);
			vec2 elbow=vec2(wrist.x-.025,.134);
			vec2 reach=sh+vec2(dx*.31,.005*air);
			vec2 joint=hinge(reach,target,.080,.103,-1.);
			vec2 upper=bone(pos,sh,elbow,reach,joint);
			vec2 lower=bone(pos,elbow,wrist,joint,target);
			vec2 limb=mix(lower,upper,smoothstep(.102,.164,y));
			limb=mix(pad,limb,smoothstep(.031,.068,y));
			p.xy=mix(pos,limb,weight*stride);
			norm_rot+=weight*stride*mix(angle,dx*4.4,smoothstep(.038,.073,y));
		} else {
			weight=1.-smoothstep(.187,.278,y);
			vec2 hip=vec2(-.139,.246);
			vec2 knee=vec2(-.119,.174);
			vec2 heel=vec2(-.194,.111);
			vec2 lower_end=turn(heel-wrist,hock)+target;
			lower_end.y-=.018*air;
			lower_end.x+=.013*air;
			vec2 top=hip+vec2(dx*.18,0.);
			vec2 joint=mix(hinge(top,lower_end,.082,.097,1.),knee+vec2(dx*.33,.013*air),.34);
			vec2 upper=bone(pos,hip,knee,top,joint);
			vec2 mid=bone(pos,knee,heel,joint,lower_end);
			vec2 lower=bone(pos,heel,wrist,lower_end,target);
			vec2 limb=mix(mix(pad,lower,smoothstep(.030,.062,y)),mid,smoothstep(.087,.136,y));
			limb=mix(limb,upper,smoothstep(.143,.206,y));
			p.xy=mix(pos,limb,weight*stride);
			norm_rot+=weight*stride*mix(angle,hock,smoothstep(.034,.077,y));
		}
	}
	NORMAL.xy=turn(NORMAL.xy,norm_rot);
	VERTEX=p;
}

void fragment() {
	vec3 c=texture(tex,UV).rgb;
	if (part==4 || part==5 || part==6) {c=vec3(.020,.0115,.0085);}
	if (part==7) {c=vec3(.004,.006,.008);}
	ALBEDO=c;
	ROUGHNESS=(part==0 || part==7)?.54:.64;
	SPECULAR=.30;
}
