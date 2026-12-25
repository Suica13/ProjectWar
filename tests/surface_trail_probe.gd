# Dummy rendering does not store MultiMesh transforms. Record the submitted
# stamps for headless tests, and read the real batch with a display backend.
extends "res://scripts/components/surface_trails.gd".Batch
var stamps := {}
func add_segment(start: Vector2, end: Vector2, width: float, now: float, phase: float, style: float, previous := Vector2.ZERO, elapsed := 0.0) -> void:
	var axis := start.direction_to(end)
	stamps[count] = Transform2D(end-start,axis.orthogonal()*width,(start+end)*0.5)
	super(start,end,width,now,phase,style,previous,elapsed)
