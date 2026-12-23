extends AcceptDialog
signal selected(path: String)
const NAMES = ["Pilot_EFSF_0079_Common_1.png","Pilot_EFSF_0079_Common_2.png","Pilot_EFSF_0079_Common_3.png","Pilot_EFSF_0079_Officer_1.png","Pilot_ZEON_0079_Common_1.png"]
var status: Label
static var cached_path := ""
static var cached_portrait: Texture2D
static func portrait() -> Texture2D:
 if cached_portrait == null or cached_path != Session.pilot_avatar:
  cached_path = Session.pilot_avatar
  cached_portrait = _load_portrait()
 return cached_portrait

static func _load_portrait() -> Texture2D:
 var path: String = Session.pilot_avatar
 if path.begins_with("res://assets/pilots/") and ResourceLoader.exists(path): return load(path)
 if path=="user://pilot_avatar.jpg" and FileAccess.file_exists(path):
  var image := Image.load_from_file(path)
  if image!=null and not image.is_empty():return ImageTexture.create_from_image(image)
 return load("res://assets/pilots/Pilot_EFSF_0079_Common_1.png")
func _ready() -> void:
 title="玩家头像";min_size=Vector2i(480,240);borderless=true
 var skin:Theme=preload("res://assets/ui/themes/project_war.tres").duplicate();skin.set_stylebox("panel","AcceptDialog",preload("res://scripts/ui/menu_widgets.gd").style("102c37","6c9bab"));theme=skin
 var overlay:=CanvasLayer.new();overlay.layer=90;get_parent().add_child(overlay)
 var shade:=ColorRect.new();shade.color=Color(0,0,0,0.62);overlay.add_child(shade);shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);tree_exiting.connect(overlay.queue_free)
 get_ok_button().text="关闭"
 var column:=VBoxContainer.new();add_child(column)
 var heading:=Label.new();heading.text="修改玩家头像";heading.add_theme_font_size_override("font_size",20);column.add_child(heading)
 var hint:=Label.new();hint.text="选择驾驶员头像，或上传自己的图片";column.add_child(hint)
 var row:=HBoxContainer.new();row.add_theme_constant_override("separation",12);column.add_child(row)
 for filename in NAMES:
  var button:=Button.new();button.custom_minimum_size=Vector2(72,72);button.expand_icon=true
  button.add_theme_stylebox_override("normal",preload("res://scripts/ui/menu_widgets.gd").style("204451","527b8b"))
  button.icon=load("res://assets/pilots/"+filename);button.tooltip_text="驾驶员头像";row.add_child(button)
  button.pressed.connect(func():choose("res://assets/pilots/"+filename))
 var upload:=Button.new();upload.text="上传头像";column.add_child(upload);upload.pressed.connect(open_file)
 status=Label.new();status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;column.add_child(status)
 confirmed.connect(queue_free);canceled.connect(queue_free)
func choose(path:String) -> void:
 Session.pilot_avatar=path;Session.save_profile();LobbyClient.sync_portrait();selected.emit(path);queue_free()
func open_file() -> void:
 var dialog:=FileDialog.new();dialog.access=FileDialog.ACCESS_FILESYSTEM;dialog.file_mode=FileDialog.FILE_MODE_OPEN_FILE
 dialog.use_native_dialog=true;dialog.filters=PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; 图片"])
 add_child(dialog);dialog.file_selected.connect(func(path):import_image(path);dialog.queue_free());dialog.canceled.connect(dialog.queue_free);dialog.popup_centered_ratio(0.75)
func import_image(path:String) -> bool:
 var file:=FileAccess.open(path,FileAccess.READ)
 if file==null or file.get_length()>10*1024*1024:
  status.text="无法读取头像：图片不能超过 10 MB";return false
 var image:=Image.load_from_file(path)
 if image==null or image.is_empty():status.text="无法读取头像：不支持的图片";return false
 var edge:=mini(image.get_width(),image.get_height())
 image=image.get_region(Rect2i((image.get_width()-edge)/2,(image.get_height()-edge)/2,edge,edge));image.resize(96,96,Image.INTERPOLATE_LANCZOS)
 if image.save_jpg("user://pilot_avatar.jpg",0.75)!=OK:status.text="头像保存失败";return false
 cached_portrait = null
 choose("user://pilot_avatar.jpg");return true
