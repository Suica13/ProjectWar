extends RefCounted
## Per-battle silhouettes. Godot caches the draw commands. A negative line
## width is one screen pixel regardless of the camera and the sprite scale.
const LIVE := Color(0, 0, 0, 0.8)
const FIXED := Color(0, 0, 0, 0.9)
var shapes := {}

func contours(texture:Texture2D, grid:=Vector2i.ONE, cell:=Vector2i.ZERO, step:=1) -> Array:
	var key := Vector4i(grid.x,grid.y,cell.x+cell.y*grid.x,step)
	if not shapes.has(texture): shapes[texture] = {}
	var cache:Dictionary = shapes[texture]
	if cache.has(key): return cache[key]
	var lines := []
	cache[key] = lines
	var image := texture.get_image()
	if not image or (image.is_compressed() and image.decompress()!=OK): return lines
	var size := image.get_size()/grid
	if grid!=Vector2i.ONE: image=image.get_region(Rect2i(cell*size,size))
	if step>1: image.resize(size.x/step,size.y/step,Image.INTERPOLATE_NEAREST)
	var mask := BitMap.new()
	mask.create_from_image_alpha(image,0.5)
	for path in mask.opaque_to_polygons(Rect2i(Vector2i.ZERO,image.get_size()),0.5):
		if path.size()<3: continue
		path.append(path[0])
		lines.append(Transform2D.IDENTITY.scaled(Vector2.ONE*step)*path)
	return lines

func attach(sprite:Sprite2D, fixed:=false, step:=1):
	if DisplayServer.get_name()=="headless" or not sprite.texture: return
	var paths := contours(sprite.texture,Vector2i(sprite.hframes,sprite.vframes),sprite.frame_coords,step)
	if paths.is_empty(): return
	var edge := Node2D.new()
	edge.name = "CoverEdge"
	edge.position = sprite.get_rect().position
	edge.draw.connect(draw.bind(edge, paths, FIXED if fixed else LIVE))
	sprite.add_child(edge)

static func draw(layer:CanvasItem, paths:Array, color:Color):
	for path in paths:
		layer.draw_polyline(path,color,-1.0)
