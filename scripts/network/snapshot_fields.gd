extends RefCounted
# Subtract exact bit patterns from the last confirmed replica. Group equal
# byte positions so repeated velocity, aim and timer deltas compress together.
# Owner and migration rows use full floats and never enter this path.
const WIDTH:=preload("res://scripts/network/replica_codec.gd").MOTION_BYTES
static func write_motion(data:PackedByteArray,next:PackedByteArray,old:PackedByteArray):
 var diff:=PackedByteArray()
 diff.resize(WIDTH)
 for i in range(0,24,4):
  diff.encode_u32(i,(next.decode_u32(i)-old.decode_u32(i))&0xffffffff)
 diff.encode_u16(24,(next.decode_u16(24)-old.decode_u16(24))&65535)
 data.append_array(diff)

static func transpose(data:PackedByteArray)->PackedByteArray:
 var result:=PackedByteArray()
 result.resize(data.size())
 @warning_ignore("integer_division")
 var stride:=data.size()/WIDTH
 for n in stride:
  for i in WIDTH:result[i*stride+n]=data[n*WIDTH+i]
 return result

static func read_motion(data:PackedByteArray,n:int,old:PackedByteArray)->PackedByteArray:
 @warning_ignore("integer_division")
 var stride:=data.size()/WIDTH
 var result:=PackedByteArray()
 result.resize(WIDTH)
 for i in WIDTH:result[i]=data[i*stride+n]
 for i in range(0,24,4):
  result.encode_u32(i,(result.decode_u32(i)+old.decode_u32(i))&0xffffffff)
 result.encode_u16(24,(result.decode_u16(24)+old.decode_u16(24))&65535)
 return result

# V3 only changes the wire representation of actor rows. A byte per
# changed field replaces nested dictionaries of integer keys. Section zero
# ends a row, MOTION uses the existing transposed predictor, and the high
# bit marks a list of changed weapon slots. All values keep Variant precision.
const FIELD_BASE := [0,0,0,16,64,88,104]
const FIELD_END := [0,0,0,64,88,104,128]
const MOTION := 10
const SLOT_LIST := 128
const END_LIST := 255

static func encode_rows(previous:Array,current:Array,packet:Dictionary)->bool:
 # Matching by slot is free in the steady state. A unit entering the
 # view must not force every other unit back to the verbose row format.
 var stable:=previous.size()==current.size()
 for i in current.size():
  if current[i].size()!=10:return false
  if stable and previous[i][0]!=current[i][0]:stable=false
 var previous_by_id:Dictionary={}
 var ids:Variant=null
 if not stable:
  ids=[]
  for row in previous:previous_by_id[row[0]]=row
 var layout:=PackedByteArray()
 var values:=[]
 var motion:=PackedByteArray()
 for n in current.size():
  var row:Array=current[n]
  if not stable:
   ids.append(row[0])
   if not previous_by_id.has(row[0]):
    layout.append(0)
    values.append(row)
    continue
  var old:Array=previous[n] if stable else previous_by_id[row[0]]
  if old.size()!=10:return false
  for i in range(1,10):
   var a=old[i]
   var b=row[i]
   if typeof(a)==typeof(b) and a==b:continue
   if i==1 and a is PackedByteArray and b is PackedByteArray and a.size()==WIDTH and b.size()==WIDTH:
    write_motion(motion,b,a)
    layout.append(MOTION)
   elif i>=3 and i<=6:
    if not a is Array or not b is Array or a.size()!=b.size() or b.size()>FIELD_END[i]-FIELD_BASE[i]:return false
    for j in b.size():
     var before=a[j]
     var after=b[j]
     if typeof(before)==typeof(after) and before==after:continue
     var code:int=FIELD_BASE[i]+j
     # Ammo, per-slot cooldown, reserves, reload, heat and lock arrays often
     # have a single changed entry even for a loadout with a dozen slots.
     if (code==28 or code==64 or (code>=67 and code<=71)) and before is Array and after is Array and before.size()==after.size() and after.size()>=4 and after.size()<=END_LIST:
      layout.append(code|SLOT_LIST)
      for slot in after.size():
       if typeof(before[slot])==typeof(after[slot]) and before[slot]==after[slot]:continue
       layout.append(slot)
       values.append(after[slot])
      layout.append(END_LIST)
     else:
      layout.append(code)
      values.append(after)
   else:
    layout.append(i)
    values.append(b)
  layout.append(0)
 packet.layout=layout
 packet.rows=values
 packet.ids=ids
 if not motion.is_empty():packet.motion=transpose(motion)
 return true

# A shared relay anchor is immutable. Copy only touched arrays, including
# the innermost slot list. Never commit a partial row on truncated input.
static func read_rows(baseline:Dictionary,packet:Dictionary,motion:PackedByteArray,shared:bool)->bool:
 if not packet.layout is PackedByteArray or not baseline.get("actors") is Array:return false
 var layout:PackedByteArray=packet.layout
 var values:Array=packet.rows
 var actors:Array=baseline.actors
 var stable:bool=packet.ids==null
 if not stable:
  if not packet.ids is Array or packet.ids.size()>layout.size():return false
  var previous:Dictionary={}
  for row in actors:previous[row[0]]=row
  actors=[]
  var seen:Dictionary={}
  for id in packet.ids:
   if not id is int or seen.has(id):return false
   seen[id]=true
   actors.append(previous.get(id))
 elif shared:actors=actors.duplicate()
 var cursor:=0
 var index:=0
 var column:=0
 for n in actors.size():
  if cursor>=layout.size():return false
  if not stable and actors[n]==null:
   if layout[cursor]!=0 or index>=values.size():return false
   var added=values[index]
   if not added is Array or added.size()!=10 or added[0]!=packet.ids[n]:return false
   actors[n]=added
   index+=1
  if layout[cursor]==0:
   cursor+=1
   continue
  if not actors[n] is Array or actors[n].size()!=10:return false
  var row:Array=actors[n].duplicate() if shared else actors[n]
  var section:=0
  var last_code:=0
  while true:
   if cursor>=layout.size():return false
   var tag:=layout[cursor]
   cursor+=1
   if tag==0:break
   var code:=tag&127
   if code==MOTION:
    if tag!=code or last_code!=0 or column*WIDTH>=motion.size() or not row[1] is PackedByteArray or row[1].size()!=WIDTH:return false
    row[1]=read_motion(motion,column,row[1])
    column+=1
    last_code=1
    continue
   if code<16:
    if tag!=code or (code>2 and (code<7 or code>9)) or index>=values.size():return false
    var order:=code if code<=2 else code+128
    if order<=last_code:return false
    row[code]=values[index]
    index+=1
    last_code=order
    continue
   if code<=last_code:return false
   last_code=code
   var i:=3 if code<64 else (4 if code<88 else (5 if code<104 else 6))
   var j:int=code-FIELD_BASE[i]
   if not row[i] is Array or j>=row[i].size():return false
   if section!=i:
    if i<section:return false
    if shared:row[i]=row[i].duplicate()
    section=i
   if tag&SLOT_LIST:
    if not (code==28 or code==64 or (code>=67 and code<=71)) or not row[i][j] is Array:return false
    var slots:Array=row[i][j]
    if slots.size()>END_LIST:return false
    if shared:slots=slots.duplicate()
    var last:=-1
    while cursor<layout.size() and layout[cursor]!=END_LIST:
     var slot:=layout[cursor]
     if slot<=last or slot>=slots.size() or index>=values.size():return false
     slots[slot]=values[index]
     last=slot
     cursor+=1
     index+=1
    if cursor>=layout.size():return false
    cursor+=1
    row[i][j]=slots
   else:
    if index>=values.size():return false
    row[i][j]=values[index]
    index+=1
  actors[n]=row
 if cursor!=layout.size() or index!=values.size() or column*WIDTH!=motion.size():return false
 baseline.actors=actors
 return true
