extends "res://scripts/battle_screen.gd"
var process_usec := 0
func _input(_event: InputEvent) -> void:
	pass
func _process(delta: float) -> void:
	# Godot calls inherited _notification methods too. Resume focus pauses here.
	if world != null and not world.ended and intro_remaining<=0 and (not deploying or not first_deployment):
		world.suspended=false
		message_panel.hide()
	var begin := Time.get_ticks_usec()
	super._process(delta)
	process_usec = Time.get_ticks_usec()-begin

var snapshot_probe
var snapshot_encoder
var snapshot_clock:=0.0
var snapshot_times:Array=[]
# Optional host load test. Simulate immediate ACK on completion so the worker
# measures the negotiated stream cost separately from real network latency.
var profile_stream := "--profile-stream" in OS.get_cmdline_user_args()
var stream_ack := -1
var stream_samples := 0
var stream_bytes := 0
var stream_peak := 0
var stream_encode_us := 0
var stream_oversize := 0
func _ready():
	super._ready()
	if profile_stream or "--profile-snapshots" in OS.get_cmdline_user_args():
		snapshot_probe=load("res://scripts/network/online_battle.gd").new();snapshot_probe.world=world;snapshot_probe.phase="playing"
		snapshot_encoder=load("res://scripts/network/snapshot_encoder.gd").new()
func _physics_process(delta:float):
	super._physics_process(delta)
	if snapshot_probe==null or intro_remaining>0 or deploying:return
	var output:PackedByteArray=snapshot_encoder.poll_bytes()
	if profile_stream and not output.is_empty():
		stream_ack=snapshot_encoder.candidate.get("seq",stream_ack)
		stream_samples+=1
		stream_bytes+=output.size()
		stream_peak=maxi(stream_peak,output.size())
		stream_encode_us+=snapshot_encoder.encode_usec
		if output.size()>snapshot_encoder.Codec.MAX_BYTES:stream_oversize+=1
	snapshot_clock+=delta
	var interval:=0.05 if profile_stream else 0.1
	if snapshot_clock>=interval and not snapshot_encoder.busy():
		snapshot_clock=clampf(snapshot_clock-interval,0.0,delta*0.99) if profile_stream else 0.0
		var begin:=Time.get_ticks_usec()
		if profile_stream:
			snapshot_encoder.submit_stream(snapshot_probe.make_snapshot(true),stream_ack,true,true,true)
		else:
			snapshot_encoder.submit(snapshot_probe.make_snapshot(),snapshot_probe.snapshot_serial%20==0,true)
		snapshot_times.append((Time.get_ticks_usec()-begin)/1000.0)
func _exit_tree():
	super._exit_tree()
	if profile_stream:
		print("HOST STREAM samples=",stream_samples," bytes=",stream_bytes," peak=",stream_peak," oversized=",stream_oversize," worker_us=",stream_encode_us/float(maxi(1,stream_samples)))
	if snapshot_encoder!=null:snapshot_encoder.reset()
	if snapshot_probe!=null:snapshot_probe.free()
