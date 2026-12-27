shader_type canvas_item;
uniform float simulation_time = 0.0;
uniform sampler2D dust_texture : source_color, filter_linear;
uniform sampler2D dust_noise : filter_linear, repeat_enable;
uniform sampler2D water_texture : source_color, filter_linear;
varying vec4 stamp_color;
varying float stamp_cell;
varying float stamp_water;
varying vec2 skirt_uv;
vec2 rotate_point(vec2 p,float angle) { float c=cos(angle);float s=sin(angle);return vec2(c*p.x-s*p.y,s*p.x+c*p.y); }
void vertex() {
 // QuadMesh uses 3D UV orientation; match the original 2D texture rectangles.
 UV.y=1.0-UV.y;
 skirt_uv=vec2(0.0);
 // CPU retirement prevents expired slots from reappearing after the two-second wrap.
 float age=mod(mod(simulation_time,2.0)-INSTANCE_CUSTOM.x+2.0,2.0);
 if(INSTANCE_CUSTOM.x<0.0 || age>=0.8 || (INSTANCE_CUSTOM.z<0.5 && INSTANCE_CUSTOM.w>0.5)) {
  VERTEX=vec2(0.0);
  stamp_color=vec4(0.0);
  stamp_water=0.0;
  stamp_cell=0.0;
 } else {
 float angle=INSTANCE_CUSTOM.y;
 float kind=INSTANCE_CUSTOM.z;
 float part=INSTANCE_CUSTOM.w;
 float t=clamp(age/0.8,0.0,1.0);
 float size=20.0*(1.0+t*1.8);
 vec2 center=-vec2(cos(angle),sin(angle))*age*18.0;
 float radius=0.0;
 float rotation=0.0;
 stamp_cell=0.0;stamp_water=kind>0.5?1.0:0.0;
 stamp_color=vec4(1.0);
 if(kind>2.5) {
  float speed=INSTANCE_CUSTOM.y;
  float flow=clamp(speed/145.0,0.0,1.0);
  bool water=kind==4.0;
  bool cold=kind==5.0;
  vec3 hue=water?vec3(0.56,0.81,0.88):(cold?vec3(0.79,0.86,0.94):vec3(0.70,0.655,0.57));
  float f=(0.38+0.62*flow)*smoothstep(3.0,36.0,speed);
  if(part>1.5) {
   // The pressure front stays with the hull. Reversing spreads the dust
   // over a wider, shallower arc close to the rear of the skirt.
   float reverse=part-2.0;
   float fade=1.0-smoothstep(0.22,0.39,age);
   skirt_uv=vec2(0.44+VERTEX.x*1.04,VERTEX.y*1.50);
   VERTEX=skirt_uv*vec2(33.0+flow*3.0-5.0*reverse,38.0+flow*4.0+reverse)+vec2(2.0,0.0);
   stamp_water=3.0;
   stamp_color=vec4(hue,f*fade*(1.0-0.15*reverse));
  } else {
   float side=part*2.0-1.0;
   float seed=fract(sin(INSTANCE_CUSTOM.x*23.4+side*7.0)*314.34);
   float u=clamp(age/0.76,0.0,1.0);
   float spread=u*(2.0-u);
   float push=spread*(8.0+flow*9.0);
   vec2 extents=vec2(24.0+push,14.0+spread*13.0);
   vec2 center_local=vec2(5.0-u*(15.0+24.0*flow)+seed*4.0,side*(29.0+push+seed*5.0));
   skirt_uv=VERTEX*vec2(1.0,side);
   stamp_cell=seed;
   stamp_water=2.0;
   float opacity=0.54*f*smoothstep(0.0,0.09,u)*(1.0-u)*(1.0-0.74*u);
   stamp_color=vec4(hue,opacity);
   VERTEX=rotate_point(VERTEX*extents,-side*(0.20+0.1*seed))+center_local;
  }
 } else {
 if(kind<0.5) {
  radius=size;stamp_color.a=part<0.5?1.0-t:0.0;
 } else if(kind<1.5) {
  center.y-=age*11.0;
  stamp_color.rgb=vec3(0.62,0.8,0.83);
  if(part<2.5) {
   float theta=simulation_time*19.0+part*2.1+t*3.0;
   center+=vec2(cos(theta),sin(theta))*(4.0+part*3.0+t*9.0);
   radius=1.5+part*0.65+t;stamp_color.a=pow(1.0-t,1.5)*0.4;
  } else {
   radius=size*0.4;rotation=angle;stamp_cell=1.0;stamp_color.a=(1.0-t)*0.18;
  }
 } else {
  if(part<0.5) {
   radius=size*0.65;rotation=angle+3.14159265*0.55;stamp_cell=2.0;
   stamp_color=vec4(0.77,0.93,0.96,pow(1.0-t,1.25)*0.55);
  } else {
   float theta=angle+3.14159265*0.65+(part-1.0)*3.14159265*0.35;
   center+=vec2(cos(theta),sin(theta))*size*(0.6+t*0.5);
   radius=1.4*(1.0-t)+0.4;stamp_color=vec4(0.89,0.97,1.0,(1.0-t)*0.5);
  }
 }
 if(stamp_water>0.5)radius/=0.8;
 VERTEX=rotate_point(VERTEX*radius,rotation)+center;
 }
 if(stamp_color.a<=0.001){stamp_color.a=0.0;VERTEX=vec2(0.0);}
 }
}
void fragment() {
 if(stamp_water>1.5) {
  vec2 q=skirt_uv;
  vec3 tint=stamp_color.rgb;
  float x=q.x;
  float envelope=1.0-smoothstep(0.48,1.0,abs(x));
  float alpha;
  if(stamp_water>2.5) {
   vec2 drift=vec2(simulation_time*0.21,-q.y*0.05*sin(simulation_time*2.6));
   float roll=texture(dust_noise,q*0.34+drift).r;
   float grit=texture(dust_noise,q*0.87+drift*1.7).r;
   float wave=roll*0.72+grit*0.28;
   float rim=length(q)-0.99+(roll-0.5)*0.20;
   float bank=1.0-smoothstep(0.04,0.29+0.18*wave,abs(rim));
   float crest=1.0-smoothstep(0.0,0.12,abs(rim-0.035));
   alpha=(bank*(0.18+wave*0.83)+crest*0.048)*smoothstep(-0.57,0.36,x);
   tint*=0.82+0.34*wave;
  } else {
   // Overlapping lobes with a soft penumbra, no tiled noise.
   float lobe=length(vec2((x-0.24)*1.72,q.y*1.36));
   lobe=min(lobe,length(vec2((x+0.24)*2.0,(q.y-0.20*stamp_cell)*1.26)));
   lobe=min(lobe,length(vec2((x+0.61)*3.1,(q.y+0.21)*1.8)));
   alpha=envelope*(1.0-smoothstep(0.18,1.0,lobe));
   alpha*=0.54+0.94*texture(dust_noise,q*0.22+vec2(stamp_cell,simulation_time*0.08)).r;
  }
  COLOR=vec4(tint,alpha*stamp_color.a);
 } else {
 vec4 stamp=stamp_water>0.5?texture(water_texture,vec2((UV.x+stamp_cell)/3.0,UV.y)):texture(dust_texture,UV);
 COLOR=stamp*stamp_color;
 }
}
