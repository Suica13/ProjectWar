extends RefCounted
# Only for server -> spectator/remote views. Neither owner prediction nor
# authority migration ever uses these quantized values.
const Schema=preload("res://scripts/network/snapshot_schema.gd")
const MOTION_BYTES:=26
const SHOT_BYTES:=31
static func actor(row:Array)->Array:
 if row.size()!=10 or row[3].size()!=Schema.ACTOR_FIELDS.size() or row[5].size()!=Schema.VISUAL_FIELDS.size():return row
 var position:Vector2=row[1]
 var fields:Array=row[3].duplicate()
 var visual:Array=row[5].duplicate()
 # ACTOR_FIELDS 2/3/8/32/33 = velocity, facing, boost_heat, order_target, order_aim.
 var velocity:Vector2=fields[2]
 var target:Vector2=fields[32]
 var aim:Vector2=fields[33]
 if absf(velocity.x)>4095:return row
 if absf(velocity.y)>4095 or absf(target.x)>32767 or absf(target.y)>32767:return row
 var motion:=PackedByteArray()
 motion.resize(MOTION_BYTES)
 motion.encode_s32(0,roundi(position.x*8))
 motion.encode_s32(4,roundi(position.y*8))
 motion.encode_s16(8,roundi(velocity.x*8))
 motion.encode_s16(10,roundi(velocity.y*8))
 motion.encode_u16(12,roundi(wrapf(fields[3],0,TAU)*65536.0/TAU)&65535)
 motion.encode_half(14,fields[8])
 motion.encode_s16(16,roundi(target.x))
 motion.encode_s16(18,roundi(target.y))
 motion.encode_half(20,aim.x)
 motion.encode_half(22,aim.y)
 var ticks:=roundi(visual[0]*256.0)
 motion.encode_u16(24,ticks&65535)
 for index in [2,3,8,32,33]:fields[index]=null
 visual[0]=ticks>>16
 var result:=row.duplicate()
 result[1]=motion;result[3]=fields;result[5]=visual
 return result

# Ordinary straight shots dominate machine-gun volleys. Retain the original
# record for guided, explosive arcs, beams and any unfamiliar projectile.
static func shot(row:Array,weapon:Dictionary):
 if row.size()!=13 or row[8] or row[9]!=Vector2.ZERO or row[10]!=1.0 or row[1]!=weapon.get("id"):return row
 var extra:Dictionary=row[12]
 if extra.size()!=7 or extra.has("bolt_tint") or extra.get("target",0)!=-1 or extra.get("owner_event",0)!=-1:return row
 if extra.hp!=0 or extra.bomb_height!=0 or row[0]<0 or row[0]>255 or row[11]<0 or row[11]>4294967295:return row
 if absf(extra.start.x)>32767 or absf(extra.start.y)>32767:return row
 if not row[3].is_normalized() or row[4]>65504 or extra.remaining>65504:return row
 var bytes:=PackedByteArray()
 bytes.resize(SHOT_BYTES)
 bytes.encode_u32(0,row[11])
 bytes.encode_u8(4,row[0])
 bytes.encode_s16(5,roundi(row[3].angle()*32767.0/PI))
 bytes.encode_float(7,row[2].x);bytes.encode_float(11,row[2].y)
 bytes.encode_half(15,row[4]);bytes.encode_half(17,row[5]);bytes.encode_half(19,row[6])
 bytes.encode_half(21,row[7]);bytes.encode_half(23,extra.initial_elevation)
 bytes.encode_half(25,extra.remaining)
 bytes.encode_s16(27,roundi(extra.start.x));bytes.encode_s16(29,roundi(extra.start.y))
 return bytes

static func expand(state:Dictionary)->bool:
 for row in state.get("actors",[]):
  if not row is Array or row.size()<2:return false
  if not row[1] is PackedByteArray:continue
  if row.size()!=10 or not row[3] is Array or row[3].size()!=Schema.ACTOR_FIELDS.size():return false
  if not row[5] is Array or row[5].size()!=Schema.VISUAL_FIELDS.size() or not row[5][0] is int:return false
  var motion:PackedByteArray=row[1]
  if motion.size()!=MOTION_BYTES:return false
  row[1]=Vector2(motion.decode_s32(0),motion.decode_s32(4))/8.0
  var fields:Array=row[3]
  fields[2]=Vector2(motion.decode_s16(8),motion.decode_s16(10))/8.0
  fields[3]=wrapf(motion.decode_u16(12)*TAU/65536.0,-PI,PI)
  fields[8]=motion.decode_half(14)
  fields[32]=Vector2(motion.decode_s16(16),motion.decode_s16(18))
  fields[33]=Vector2(motion.decode_half(20),motion.decode_half(22))
  row[5][0]=row[5][0]*256.0+motion.decode_u16(24)/256.0
 var shots:Array=state.get("shots",[])
 for i in shots.size():
  if not shots[i] is PackedByteArray:continue
  var data:PackedByteArray=shots[i]
  if data.size()!=SHOT_BYTES:return false
  var key:=data.decode_u32(0)
  if not state.get("render_weapons",{}).get(key,{}).has("id"):return false
  var extra:={"owner_event":-1,"remaining":data.decode_half(25),"hp":0.0,"start":Vector2(data.decode_s16(27),data.decode_s16(29)),"initial_elevation":data.decode_half(23),"target":-1,"bomb_height":0.0}
  shots[i]=[data.decode_u8(4),state.render_weapons[key].id,Vector2(data.decode_float(7),data.decode_float(11)),Vector2.from_angle(data.decode_s16(5)*PI/32767.0),data.decode_half(15),data.decode_half(17),data.decode_half(19),data.decode_half(21),false,Vector2.ZERO,1.0,key,extra]
 return true
