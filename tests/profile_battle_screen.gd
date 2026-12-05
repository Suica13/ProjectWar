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
func _ready():
	super._ready()
	if "--profile-snapshots" in OS.get_cmdline_user_args():
		snapshot_probe=load("res://scripts/network/online_battle.gd").new();snapshot_probe.world=world;snapshot_probe.phase="playing"
		snapshot_encoder=load("res://scripts/network/snapshot_encoder.gd").new()
func _physics_process(delta:float):
	super._physics_process(delta)
	if snapshot_probe==null or intro_remaining>0 or deploying:return
	snapshot_encoder.poll();snapshot_clock+=delta
	if snapshot_clock>=0.1 and not snapshot_encoder.busy():
		snapshot_clock=0;var begin:=Time.get_ticks_usec()
		snapshot_encoder.submit(snapshot_probe.make_snapshot(),snapshot_probe.snapshot_serial%20==0,true)
		snapshot_times.append((Time.get_ticks_usec()-begin)/1000.0)
func _exit_tree():
	super._exit_tree()
	if snapshot_encoder!=null:snapshot_encoder.reset()
	if snapshot_probe!=null:snapshot_probe.free()
