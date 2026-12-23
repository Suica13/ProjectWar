shader_type canvas_item;
render_mode unshaded;
uniform float simulation_time = 0.0;
uniform sampler2D dust_texture : source_color, filter_linear;
uniform sampler2D water_texture : source_color, filter_linear;
varying vec4 stamp_color;
varying float stamp_cell;
varying float stamp_water;
vec2 rotate_point(vec2 p,float angle) { float c=cos(angle);float s=sin(angle);return vec2(c*p.x-s*p.y,s*p.x+c*p.y); }
void vertex() {
 // QuadMesh uses 3D UV orientation; match the original 2D texture rectangles.
 UV.y=1.0-UV.y;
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
 if(stamp_color.a<=0.001){stamp_color.a=0.0;VERTEX=vec2(0.0);}
 }
}
void fragment() {
 vec4 stamp=stamp_water>0.5?texture(water_texture,vec2((UV.x+stamp_cell)/3.0,UV.y)):texture(dust_texture,UV);
 COLOR=stamp*stamp_color;
}
