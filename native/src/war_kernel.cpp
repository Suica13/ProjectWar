#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/character_body2d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <algorithm>
#include <cmath>
using namespace godot;
namespace {
inline double f(Object *o, const StringName &k) { return double(o->get(k)); }
inline bool b(Object *o, const StringName &k) { return bool(o->get(k)); }
inline double df(const Dictionary &d, const char *k, double fallback) { return double(d.get(k, fallback)); }
inline double clamp(double x, double a, double z) { return std::max(a, std::min(x,z)); }
inline double toward(double from, double to, double amount) { return from < to ? std::min(from+amount,to) : std::max(from-amount,to); }
inline double wrap(double a) { return a - 6.283185307179586 * std::floor((a+3.141592653589793)/6.283185307179586); }
inline double rotate(double a,double target,double rate) { return a+clamp(wrap(target-a),-rate,rate); }
constexpr double PI=3.141592653589793;
}
// Native counterpart of unit_motor.gd. Godot remains authoritative for body collision.
// No worker thread mutates the scene tree; all calls execute on the physics thread.
class WarMotorKernel : public RefCounted {
 GDCLASS(WarMotorKernel, RefCounted)

 // Intern property names once per kernel, not once per actor tick.
 const StringName key_abilities{"abilities"};
 const StringName key_action_locked{"action_locked"};
 const StringName key_active{"active"};
 const StringName key_actor{"actor"};
 const StringName key_adaptability{"adaptability"};
 const StringName key_arsenal{"arsenal"};
 const StringName key_attacking{"attacking"};
 const StringName key_boost_age{"boost_age"};
 const StringName key_boost_capacity{"boost_capacity"};
 const StringName key_boost_cooldown{"boost_cooldown"};
 const StringName key_boost_exhausted{"boost_exhausted"};
 const StringName key_boost_heat{"boost_heat"};
 const StringName key_boost_held{"boost_held"};
 const StringName key_boost_overheat_recover{"boost_overheat_recover"};
 const StringName key_boost_recover{"boost_recover"};
 const StringName key_boost_start_use{"boost_start_use"};
 const StringName key_boost_use{"boost_use"};
 const StringName key_boosting{"boosting"};
 const StringName key_bounds{"bounds"};
 const StringName key_burn_remaining{"burn_remaining"};
 const StringName key_channel_target{"channel_target"};
 const StringName key_channeling{"channeling"};
 const StringName key_city{"city"};
 const StringName key_counter_stance{"counter_stance"};
 const StringName key_elevation{"elevation"};
 const StringName key_evade_direction{"evade_direction"};
 const StringName key_evasion{"evasion"};
 const StringName key_facing{"facing"};
 const StringName key_feedback{"feedback"};
 const StringName key_flying{"flying"};
 const StringName key_foot_clock{"foot_clock"};
 const StringName key_foot_contacts{"foot_contacts"};
 const StringName key_foot_cycle{"foot_cycle"};
 const StringName key_forced_injection{"forced_injection"};
 const StringName key_guarding{"guarding"};
 const StringName key_hover{"hover"};
 const StringName key_in_space{"in_space"};
 const StringName key_knockback{"knockback"};
 const StringName key_lunge_velocity{"lunge_velocity"};
 const StringName key_melee_active{"melee_active"};
 const StringName key_moving{"moving"};
 const StringName key_order_aim{"order_aim"};
 const StringName key_order_boost{"order_boost"};
 const StringName key_order_guard{"order_guard"};
 const StringName key_order_move{"order_move"};
 const StringName key_roof_exit{"roof_exit"};
 const StringName key_rotation{"rotation"};
 const StringName key_shield_hp{"shield_hp"};
 const StringName key_special_stage{"special_stage"};
 const StringName key_speeds{"speeds"};
 const StringName key_stun_remaining{"stun_remaining"};
 const StringName key_submerged{"submerged"};
 const StringName key_tank{"tank"};
 const StringName key_terrain_kind{"terrain_kind"};
 const StringName key_transform_spec{"transform_spec"};
 const StringName key_transformed{"transformed"};
 const StringName key_turns{"turns"};
 const StringName key_turret_angles{"turret_angles"};
 const StringName key_turrets{"turrets"};
 const StringName key_update_roof_exit{"update_roof_exit"};
 const StringName key_vehicle{"vehicle"};
 const StringName key_vehicle_inertia{"vehicle_inertia"};
 const StringName key_vehicle_type{"vehicle_type"};
 const StringName key_visual{"visual"};

 CharacterBody2D *cached_actor=nullptr;
 Object *cached_arsenal=nullptr, *cached_abilities=nullptr, *cached_visual=nullptr;
 double cached_startup_accel=0,cached_startup_hold=0,cached_startup_decel=0,cached_startup_ratio=1;
 double cached_capacity=100, cached_start=20, cached_use=10, cached_recover=25, cached_overheat=35, cached_inertia=-1, cached_foot_cycle=.95;
 bool cached_tank=false, cached_hover=false, cached_injection=false;
 String cached_vehicle_type;
 Dictionary cached_vehicle, cached_adapt;
 PackedFloat32Array cached_turns, cached_speeds;
 Array cached_turrets, cached_contacts;
 Vector2 cached_bounds;
protected:
 static void _bind_methods() { ClassDB::bind_method(D_METHOD("step_motor", "motor", "delta"), &WarMotorKernel::step_motor); ClassDB::bind_method(D_METHOD("configure_motor", "motor"), &WarMotorKernel::configure_motor); }
public:
 void configure_motor(Object *m) {
  cached_actor=Object::cast_to<CharacterBody2D>((Object*)m->get(key_actor));
  if(!cached_actor)return;
  cached_arsenal=(Object*)cached_actor->get(key_arsenal);cached_abilities=(Object*)cached_actor->get(key_abilities);cached_visual=(Object*)cached_actor->get(key_visual);
  cached_startup_accel=f(m,"startup_accel");cached_startup_hold=f(m,"startup_hold");cached_startup_decel=f(m,"startup_decel");cached_startup_ratio=f(m,"startup_ratio");
  cached_capacity=f(m,key_boost_capacity);cached_start=f(m,key_boost_start_use);cached_use=f(m,key_boost_use);cached_recover=f(m,key_boost_recover);cached_overheat=f(m,key_boost_overheat_recover);
  cached_tank=b(m,key_tank);cached_hover=b(m,key_hover);cached_injection=b(m,key_forced_injection);cached_inertia=f(m,key_vehicle_inertia);
  cached_vehicle_type=m->get(key_vehicle_type);cached_vehicle=m->get(key_vehicle);cached_adapt=m->get(key_adaptability);
  cached_turns=m->get(key_turns);cached_speeds=m->get(key_speeds);cached_turrets=m->get(key_turrets);cached_contacts=m->get(key_foot_contacts);cached_foot_cycle=f(m,key_foot_cycle);cached_bounds=m->get(key_bounds);
 }
 void step_motor(Object *m, double delta) {
  if(!cached_actor)configure_motor(m);
  auto *a=cached_actor;
  if(!a) return;
  Object *ars=cached_arsenal, *ab=cached_abilities, *visual=cached_visual;
  const Dictionary active=ab->get(key_active), special=ars->get(key_special_stage);
  const double capacity=cached_capacity;
  const bool previous=b(a,key_boosting), order_boost=b(a,key_order_boost), exhausted=b(a,key_boost_exhausted), space=b(a,key_in_space), tank=cached_tank, hover=cached_hover, flying=b(ab,key_flying);
  const double stun=f(a,key_stun_remaining);
  const String type=active.get("type", "");
  const String vehicle_type=cached_vehicle_type;
  const bool unlimited=(type=="overboost"||type=="fullboost")&&!active.has("selfDestruct");
  const double consumption=df(active,"boostConsumptionMultiplier",1);
  // Mirror the small script predicates without repeated GDScript call bridges.
  const Array jobs=ars->get("jobs");
  bool channeling=f(ars,"channel_remaining")>0;
  if(!channeling)for(int i=0;i<jobs.size();++i){Dictionary job=jobs[i];Dictionary payload=job.get("payload",Dictionary());if(bool(payload.get("locksActions",false))){channeling=true;break;}}
  const Dictionary clash=a->get("clash");
  const bool action_locked=channeling||!special.is_empty()||!clash.is_empty();
  const bool melee=f(ars,"combo")>=0;
  bool boosting=previous, is_exhausted=exhausted;
  double heat=f(a,key_boost_heat), boost_age=f(m,key_boost_age), cooldown=std::max(0., f(m,key_boost_cooldown)-delta);
  if(order_boost&&!b(m,key_boost_held)&&(!exhausted||unlimited)&&cooldown==0&&capacity>0&&!tank&&stun<=0&&!action_locked) {
   boosting=true; boost_age=0;
   heat=std::min(capacity,heat+cached_start*consumption*(space?.75:1.));
   // Feedback observes the same state as the GDScript branch.
   a->set(key_boosting,true); a->set(key_boost_heat,heat); m->set(key_boost_age,0.0);
   a->emit_signal(key_feedback,a,"boostStart",Dictionary());
  }
  if(!order_boost||stun>0||action_locked) { boosting=false; if(previous)cooldown=.1; }
  boost_age+=delta;
  double rate=boosting?cached_use:-(is_exhausted?cached_overheat:cached_recover);
  if(rate>0&&space) rate*=.75;
  if(rate>0)rate*=consumption;
  if(flying&&!boosting)rate=0;
  if(f(a,key_burn_remaining)>0&&rate<0)rate*=.25;
  heat=clamp(heat+rate*delta,0.,capacity);
  if(capacity>0&&heat>=capacity&&!unlimited){is_exhausted=true;boosting=false;cooldown=.1;}
  if(heat==0||unlimited)is_exhausted=false;
  if(tank){heat=0;boosting=false;is_exhausted=false;}
  bool guarding=b(a,key_order_guard)&&stun<=0&&!melee&&jobs.is_empty()&&f(ars,"charge_slot")<0&&f(ars,"secondary_charge_slot")<0;
  const PackedFloat32Array turns=cached_turns, speeds=cached_speeds;
  const double turn=turns[boosting?1:0]*(space?1.25:1.0);
  Vector2 direction=Vector2(a->get(key_order_move)).limit_length();
  double facing=f(a,key_facing);
  const Vector2 position=a->get_position(), order_aim=a->get(key_order_aim);
  if(channeling){direction=Vector2();boosting=false;guarding=false;facing=position.angle_to_point(Vector2(ars->get(key_channel_target)));}
  const double aim=order_aim.length_squared()>.001&&special.is_empty()?order_aim.angle():facing;
  const Dictionary vehicle=cached_vehicle;
  if(!vehicle.is_empty()){
   if(direction.length_squared()>.001)facing=rotate(facing,direction.angle(),turn*delta);
   const Array turrets=cached_turrets; Dictionary angles=a->get(key_turret_angles);
   for(int i=0;i<turrets.size();++i){
    Dictionary turret=turrets[i]; const Variant bone=turret["bone"];
    const double idle=df(turret,"idleDir",0)*PI/180., arc=df(turret,"arc",180)*PI/180.;
    const double target=idle+clamp(wrap(aim-facing-idle),-arc,arc);
    angles[bone]=rotate(double(angles.get(bone,idle)),target,PI*delta);
   }
  }else facing=rotate(facing,aim,turn*delta*(melee?.5:1.));
  const double relative=wrap(direction.angle()-facing);
  const int bearing=std::abs(relative)<PI/4?0:(std::abs(relative)>PI*.75?2:1);
  double speed=speeds[(boosting?6:0)+(f(a,key_shield_hp)>0?3:0)+bearing];
  if(b(a,"order_scoped"))speed*=.75;
  if(guarding&&!boosting)speed*=.65;
  const bool startup_active=cached_startup_accel>0&&cached_startup_ratio>0&&boost_age<cached_startup_accel+cached_startup_hold+cached_startup_decel;
  if(boosting&&startup_active){
   const double peak=speed*cached_startup_ratio;
   if(boost_age<cached_startup_accel){const double initial=f(m,"boost_initial_speed");speed=initial+(peak-initial)*(boost_age/cached_startup_accel);}
   else if(boost_age<cached_startup_accel+cached_startup_hold)speed=peak;
   else speed=peak+(speed-peak)*((boost_age-cached_startup_accel-cached_startup_hold)/std::max(.001,cached_startup_decel));
  }
  String terrain=space?String("space"):(b(a,key_submerged)?String("water"):(flying?String("air"):String(a->get(key_terrain_kind))));
  Dictionary adapt=cached_adapt;
  speed*=std::max(0.,double(adapt.get(terrain,100)))*.01*df(active,"speedMultiplier",1)*(space?1.25:1.);
  Dictionary transform=ab->get(key_transform_spec);
  if(b(ab,key_transformed)&&bool(transform.get("deploymentMode",false)))speed=0;
  Vector2 target_velocity=direction*speed;
  if(!vehicle.is_empty())target_velocity=Vector2::from_angle(facing)*direction.length()*speed;
  a->set(key_facing,facing);
  const double lunge_multiplier=melee?double(ars->call("boost_lunge_multiplier")):1.;
  if(melee)target_velocity=(target_velocity+Vector2(ars->call(key_lunge_velocity)))*lunge_multiplier;
  if(stun>0){target_velocity=Vector2();direction=Vector2();}
  const bool driving=direction.length_squared()>.001||boosting;
  double tau=cached_inertia;
  if(tau<0)tau=(hover&&!space)?(driving?.48:.64):(driving?.24:.32);
  if(vehicle_type=="aircraft")tau*=1.5;
  else if(flying&&vehicle_type!="ship")tau*=1.25;
  if(space)tau*=2*(vehicle_type=="aircraft"?1.25:(vehicle_type=="ship"?1.1:1.));
  const bool forced_acceleration=stun<=0&&((boosting&&!hover&&startup_active)||lunge_multiplier>1.);
  Vector2 velocity=forced_acceleration?target_velocity:a->get_velocity().lerp(target_velocity,1-std::exp(-delta/std::max(.025,tau)));
  if(channeling)velocity=velocity.move_toward(Vector2(),525*delta);
  if(!driving&&velocity.length()<.5)velocity=Vector2();
  if(f(ab,key_evasion)>0)velocity=Vector2(ab->get(key_evade_direction))*300;
  Vector2 knockback=a->get(key_knockback);
  if(knockback.length_squared()>1){velocity=knockback;a->set(key_knockback,knockback.move_toward(Vector2(),525*delta));}
  a->set(key_boosting,boosting);a->set(key_boost_heat,heat);a->set(key_boost_exhausted,is_exhausted);a->set(key_guarding,guarding);
  m->set(key_boost_held,order_boost);m->set(key_boost_age,boost_age);m->set(key_boost_cooldown,cooldown);
  if(a->has_meta(key_roof_exit)){
   Object *city=(Object*)a->get_parent()->get(key_city); if(city)city->call(key_update_roof_exit,a);
  }
  a->set_velocity(velocity);a->move_and_slide();
  a->set_position(a->get_position().clamp(Vector2(32,32), cached_bounds));
  visual->set(key_rotation,facing);visual->set(key_boosting,boosting);visual->set(key_guarding,guarding||b(ars,key_counter_stance));
  const bool moving=stun<=0&&driving&&a->get_velocity().length_squared()>25;
  visual->set(key_moving,moving);
  if(moving&&!space&&!tank&&!boosting&&!hover&&f(a,key_elevation)<=1.1&&vehicle_type!="aircraft"&&vehicle_type!="ship"){
   const double before=f(m,key_foot_clock), after=before+delta, cycle=cached_foot_cycle;
   m->set(key_foot_clock,after); const Array contacts=cached_contacts;
   for(int i=0;i<contacts.size();++i){double contact=contacts[i];if(std::floor((after-contact)/cycle)>std::floor((before-contact)/cycle)){Dictionary details;details["tank"]=tank;a->emit_signal(key_feedback,a,"footstep",details);}}
  }else m->set(key_foot_clock,0.0);
 }
};
void initialize_war(ModuleInitializationLevel level){if(level==MODULE_INITIALIZATION_LEVEL_SCENE)ClassDB::register_class<WarMotorKernel>();}
void uninitialize_war(ModuleInitializationLevel level){}
extern "C" {
GDExtensionBool GDE_EXPORT war_kernel_init(GDExtensionInterfaceGetProcAddress addr,GDExtensionClassLibraryPtr lib,GDExtensionInitialization *init){
 GDExtensionBinding::InitObject obj(addr,lib,init);obj.register_initializer(initialize_war);obj.register_terminator(uninitialize_war);obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);return obj.init();
}
}
