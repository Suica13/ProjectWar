shader_type canvas_item;
render_mode unshaded, blend_add;
uniform float simulation_time = 0.0;
varying vec4 particle_tint;
vec2 path(float age,vec2 direction,vec2 start,float speed) {
 return start+direction*speed*(1.0-exp(-2.6*age))/2.6+direction*sin(age*14.0)*9.0*exp(-age*3.0)-vec2(0.0,max(0.0,55.0*age-180.0*age*age));
}
void vertex() {
 particle_tint=COLOR;
 // Expired slots are cleared by the CPU before this short clock wraps.
 float age=mod(mod(simulation_time,2.0)-INSTANCE_CUSTOM.x+2.0,2.0);
 float life=INSTANCE_CUSTOM.y;
 // Unoccupied slots must not execute spark trigonometry or exponentials.
 if (particle_tint.a <= 0.001) {
  VERTEX = vec2(0.0);
 } else if(life>0.0) {
  float fade=pow(clamp(1.0-age/life,0.0,1.0),2.0);
  VERTEX.y*=fade;
  VERTEX+=INSTANCE_CUSTOM.zw*age;
  particle_tint.a*=fade;
 } else {
  bool ignition=life>-1.5;
  float i=INSTANCE_CUSTOM.z;
  float count=ignition?36.0:8.0+4.0*floor(4.0*INSTANCE_CUSTOM.w+0.5);
  bool rear=mod(i,2.0)>0.5;
  float index=floor(i/2.0);
  age-=mod(index,2.0)*0.055;
  life=0.38+fract(sin(i*51.7)*43758.5453)*0.22;
  float spread=(floor(index/2.0)/(count/4.0-1.0)-0.5)*3.14159265*0.92;
  float angle=(rear?3.14159265:0.0)+spread;
  vec2 direction=vec2(cos(angle),sin(angle));
  float speed=(ignition?(rear?240.0:155.0):210.0)+fract(sin(i*13.7)*43758.5453)*45.0;
  if (!ignition) speed*=0.5*mix(0.35,0.85,INSTANCE_CUSTOM.w);
  vec2 start=vec2(0.0);
  vec2 head=path(max(age,0.0),direction,start,speed);
  vec2 tail=path(max(age-0.03,0.0),direction,start,speed);
  vec2 d=head-tail;
  vec2 axis=length(d)>0.001?normalize(d):vec2(1.0,0.0);
  VERTEX=(head+tail)*0.5+axis*VERTEX.x*max(1.0,length(d))+vec2(-axis.y,axis.x)*VERTEX.y*2.4;
  particle_tint.rgb=age<life*0.3?vec3(1.0,0.945,0.729):vec3(0.929,0.667,0.286);
  particle_tint.a*=age>=0.0&&age<life&&i<count?pow(1.0-age/life,1.3):0.0;
 }
 if(particle_tint.a<=0.001) VERTEX=vec2(0.0);
}
void fragment() {
 float across=max(0.0,1.0-abs(UV.y*2.0-1.0));
 float along=min(1.0,max(0.0,1.0-abs(UV.x*2.0-1.0))*5.0);
 COLOR=vec4(particle_tint.rgb,particle_tint.a*across*across*along);
}
