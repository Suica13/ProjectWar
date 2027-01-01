extends RefCounted
# Shared nearest-filtered sprite pages. Missing or oversized textures retain the
# original resource; a bounded atlas is an optimization, never an asset dependency.
const PAGE_SIZE := 2048
const MAX_PAGES := 4
static var regions: Dictionary = {}
static var pages: Array[ImageTexture] = []
static func texture(file: String) -> Texture2D:
 if regions.has(file):return regions[file]
 if file.begins_with("res://data/authored/assets/") and not FileAccess.file_exists(file+".import"):
  var image=Image.load_from_file(file)
  if image!=null:return ImageTexture.create_from_image(image)
 if ResourceLoader.exists(file):return preload("res://scripts/rendering/energy_saber.gd").source_texture(file)
 return null
static func prepare(actors: Array, standby: Dictionary = {}) -> void:
 if "--no-unit-atlas" in OS.get_cmdline_user_args() or pages.size() >= MAX_PAGES: return
 var requested := {}
 for path in standby:
  if not regions.has(path) and ResourceLoader.exists(path): requested[path] = true
 for actor in actors:
  for layer in actor.visual.render_layers:
   var file: String = actor.model.unit.materials.textures.get(layer.texture, "")
   if not file.is_empty() and not regions.has(file): requested[file] = true
 var pending: Array = []
 for file in requested:
  var original: Texture2D = preload("res://scripts/rendering/energy_saber.gd").source_texture(file)
  var picture := original.get_image()
  if picture == null: continue
  if picture.is_compressed() and picture.decompress() != OK: continue
  if picture.get_width()+4 > PAGE_SIZE or picture.get_height()+4 > PAGE_SIZE: continue
  picture.convert(Image.FORMAT_RGBA8)
  pending.append({"file":file,"image":picture})
 pending.sort_custom(func(a,b): return a.image.get_height()>b.image.get_height())
 while not pending.is_empty() and pages.size()<MAX_PAGES:
  var image := Image.create(PAGE_SIZE,PAGE_SIZE,false,Image.FORMAT_RGBA8)
  image.fill(Color.TRANSPARENT)
  var occupied: Array = []
  var x:=2;var y:=2;var row_height:=0
  for entry in pending:
   var picture: Image = entry.image
   var size := picture.get_size()
   if x+size.x+2>PAGE_SIZE: x=2;y+=row_height+4;row_height=0
   if y+size.y+2>PAGE_SIZE: break
   image.blit_rect(picture,Rect2i(Vector2i.ZERO,size),Vector2i(x,y))
   occupied.append({"file":entry.file,"image":picture,"rect":Rect2(x,y,size.x,size.y)})
   row_height=maxi(row_height,size.y);x+=size.x+4
  if occupied.is_empty(): break
  var page := ImageTexture.create_from_image(image)
  pages.append(page)
  for entry in occupied:
   var region := AtlasTexture.new();region.atlas=page;region.region=entry.rect;region.filter_clip=true;region.set_meta("source_file",entry.file)
   # Keep only the small original cells needed to bake bodies, never read
   # the large GPU page back onto the CPU during the first combat frame.
   if max(entry.image.get_width(), entry.image.get_height()) <= 96:
    region.set_meta("_war_rgba", entry.image.get_data())
   regions[entry.file]=region
  pending=pending.slice(occupied.size())
 # Resolve the current pose and its paint first. Only unpainted layers use the atlas.
 for actor in actors:
  actor.visual.refresh_layer_textures()
