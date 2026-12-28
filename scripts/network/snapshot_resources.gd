extends RefCounted
# V3 dictionaries are local to one stream. Only confirmed references may
# be sent. A fresh keyframe rebuilds everything, even when retrying an ACK.
const LIMIT := 96
const EMPTY := {}
var anchors: Dictionary = {}

static func specs(state: Dictionary, salvos: bool) -> Dictionary:
 if not salvos: return state.get("render_weapons", EMPTY)
 return state.get("authority_state", EMPTY).get("salvos", EMPTY)

func remember(state: Dictionary, keep: int, full: bool) -> void:
 for seq in anchors.keys():
  if seq != keep: anchors.erase(seq)
 var old: Array = anchors.get(keep, []) if not full else []
 var next: Array = []
 for i in 2:
  var active := specs(state, i == 1)
  var table: Dictionary = old[i].duplicate() if not old.is_empty() else {}
  # No order-dependent eviction: either endpoint can enumerate keys in
  # a different order after loading a patch. Keep the current set on rollover.
  table.merge(active, true)
  if table.size() > LIMIT: table = active.duplicate() if active.size() <= LIMIT else {}
  next.append(table)
 anchors[state.seq] = next

# Only the patch's own "set" dictionary is rewritten. No submitted or
# retained snapshot is ever mutated. A null ref requires a known definition.
func references(packet: Dictionary, writing: bool, shared: bool, compact := false) -> bool:
 var prior: Array = anchors.get(packet.base, [])
 if prior.is_empty(): return false
 var templates := {}
 var families := {}
 var maps = packet.get("maps")
 if not maps is Dictionary: return false
 for i in 2:
  if i == 1:
   if not maps.has("authority_state"): break
   if not maps.authority_state is Dictionary or not maps.authority_state.get("maps") is Dictionary: return false
   maps = maps.authority_state.maps
  var patch = maps.get("salvos" if i == 1 else "render_weapons")
  if patch == null: continue
  if not patch is Dictionary or not patch.get("set") is Dictionary: return false
  var changes: Dictionary = patch.set
  var table: Dictionary = prior[i]
  for key in changes:
   if writing:
    if table.has(key) and changes[key] == table[key]: changes[key] = null
    elif compact and changes[key] is Dictionary:
     if templates.is_empty():
      for side in 2:
       for old_key in prior[side]:
        var old = prior[side][old_key]
        if not old_key is int or not old is Dictionary or not old.has("id"):continue
        var ref:=[side,old_key]
        templates[old.id]=ref
        # Different IDs in the same family share most fields. Use only
        # acknowledged entries, and send every difference, including ID.
        if old.has("category"):families[old.category]=ref
     var weapon: Dictionary = changes[key]
     var source = templates.get(weapon.get("id"))
     if source==null:source=families.get(weapon.get("category"))
     if source != null:
      var old: Dictionary = prior[source[0]][source[1]]
      var overrides := {}
      for field in weapon:
       if not old.has(field) or typeof(weapon[field]) != typeof(old[field]) or weapon[field] != old[field]: overrides[field] = weapon[field]
      var removed := []
      for field in old:
       if not weapon.has(field): removed.append(field)
      if overrides.size()+removed.size()<weapon.size(): changes[key] = [source[0], source[1], overrides, removed]
   elif changes[key] is Array:
    var ref: Array = changes[key]
    if ref.size() != 4 or not ref[0] is int or ref[0] < 0 or ref[0] >= 2 or not ref[1] is int: return false
    if not ref[2] is Dictionary or not ref[3] is Array: return false
    var source = prior[ref[0]].get(ref[1])
    if not source is Dictionary: return false
    var rebuilt: Dictionary = source.duplicate(not shared)
    for field in ref[3]: rebuilt.erase(field)
    rebuilt.merge(ref[2], true)
    changes[key] = rebuilt
   elif changes[key] == null:
    if not table.get(key) is Dictionary: return false
    changes[key] = table[key] if shared else table[key].duplicate(true)
   elif not changes[key] is Dictionary: return false
 return true
