extends RefCounted
## Only a host can create or retire devices, change durability, or resolve a fuse.

static func receive_input(world, actor, command: Dictionary):
	var support = world.strategic
	if support == null or not world.is_authority or actor.hp <= 0 or actor.awaiting_deployment: return
	if command.has("support_point") and command.support_point is Vector2:
		support.deploy(command.get("support_kind",""),command.support_point,actor)
	if actor.cargo == null and command.get("interact") == true:
		var d = support.nearby(actor)
		if d != null: d.pickup(actor)
	if actor.cargo == null: return
	var device = actor.cargo
	if command.has("device_arm"):
		var arm = command.device_arm
		if not arm is Array or arm.size()!=3 or arm[0]!=device.actor_id or arm[1]!=device.arm_epoch or not arm[2] is int: return
		if command.get("drop_device") == true or command.get("secondary") == true:
			device.place(false)
		else:
			device.receive_hold(arm[2])
		return
	if command.get("drop_device") == true or command.get("secondary") == true:
		device.place(false)
	# Remote controls arrive at 20 Hz. Do not finish arming on stale input.
	device.held_until = world.elapsed+0.18 if command.get("fire") == true else -1.0

static func snapshot(s) -> Dictionary:
	var devices := []
	for d in s.devices:
		devices.append([d.actor_id,d.position,d.hp,d.fuse,d.axis,d.action,d.progress,d.grip,
			d.hold,d.planting,d.from,d.destination,d.carrier.actor_id if d.carrier != null else -1,
			d.operator.actor_id if d.operator != null else -1,d.arm_epoch])
	return {"raids":s.raids.runs.duplicate(true),"next":s.next_id,"devices":devices,
		"ready_at":s.ready_at.duplicate(true),"paid_second":s.paid_second,
		"field":s.field,"remaining":s.remaining,"previous_field":s.previous_field,
		"previous_remaining":s.previous_remaining,"bursts":s.bursts.duplicate(true)}

static func _actor(s, index:int):
	return s.world.actors[index] if index >= 0 and index < s.world.actors.size() else null

static func apply(s, state:Dictionary):
	# Also used when taking over an authoritative checkpoint. Never replay damage.
	if not state.has("devices"): return
	var refresh: bool = s.field != state.field or (s.remaining > 0) != (state.remaining > 0)
	s.ready_at = state.get("ready_at",[{},{}]).duplicate(true)
	s.paid_second = int(state.get("paid_second",floori(s.world.elapsed)))
	var previous:Vector2 = state.get("previous_field",Vector2.ZERO)
	var duration:float = state.get("previous_remaining",0.0)
	refresh = refresh or s.previous_field != previous or (s.previous_remaining > 0) != (duration > 0)
	s.previous_field = previous
	s.previous_remaining = duration
	s.raids.restore(state.get("raids",[]))
	s.field = state.field
	s.remaining = state.remaining
	var keep := {}
	for row in state.devices:
		var d = s.find_device(row[0])
		if d == null:
			d = s.spawn(row[1],row[0])
		keep[d.actor_id] = true
		var carrier = _actor(s,row[12])
		if carrier != d.carrier:
			if d.carrier != null: d.detach()
			if carrier != null:
				if carrier.cargo != null: carrier.cargo.detach()
				d.pickup(carrier)
			refresh = true
		if d.fuse < 0 and row[3] >= 0:
			GameAudio.cue("warning")
			refresh = true
		if row[2] < d.hp: d.impact = 0.15
		d.position = row[1]
		d.hp = row[2]
		d.fuse = row[3]
		d.axis = row[4]
		var epoch:int = row[14] if row.size()>14 else d.arm_epoch
		var same_action:bool = d.action != "" and d.action == row[5] and d.arm_epoch == epoch and d.carrier == s.world.player
		d.action = row[5]
		if epoch != d.arm_epoch or d.action != "": d.local_hold = -1.0
		d.arm_epoch = epoch
		# A delayed acknowledgement must not replay the hand lifting/lowering.
		if not same_action or row[6] >= d.progress:
			d.progress = row[6]
			d.grip = row[7]
		d.hold = row[8]
		d.planting = row[9]
		d.from = row[10]
		d.destination = row[11]
		d.operator = _actor(s,row[13])
		d.queue_redraw()
	for d in s.devices.duplicate():
		if not keep.has(d.actor_id): d.retire()
	s.next_id = state.next
	if refresh: s.refresh_map()
	for burst in state.bursts:
		if not s.bursts.any(func(old):return old.id == burst.id):
			s.show_burst(burst.id,burst.center,burst.age)
	s.bursts = state.bursts.duplicate(true)
	s.queue_redraw()

static func present(s,delta:float):
	# Extrapolate visuals only. A packet gap must never detonate a disarmed device.
	s.raids.step(delta)
	var focus = s.nearby(s.world.player) if not s.devices.is_empty() else null
	for d in s.devices:
		d.highlight = d == focus
		d.impact = maxf(0,d.impact-delta)
		if d.fuse > 0: d.fuse = maxf(0,d.fuse-delta)
		if d.carrier != null:
			if d.action != "":
				d.progress = minf(1,d.progress+delta/s.PLACE_TIME)
				var t := smoothstep(0.12,0.88,d.progress)
				d.grip = t if d.action == "pickup" else 1-t
			d.sync_grip(d.carrier.visual)
			d.visible = d.carrier.visible
		else: d.visible = true
		d.queue_redraw()
	if not s.bursts.is_empty():
		for b in s.bursts: b.age += delta
		s.queue_redraw()
