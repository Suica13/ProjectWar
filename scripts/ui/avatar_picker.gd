extends AcceptDialog
signal selected(path: String)
const NAMES = ["Pilot_EFSF_0079_Common_1.png","Pilot_EFSF_0079_Common_2.png","Pilot_EFSF_0079_Common_3.png","Pilot_EFSF_0079_Officer_1.png","Pilot_ZEON_0079_Common_1.png"]
var status: Label
static func portrait() -> Texture2D:
 var path: String = Session.pilot_avatar
 if path.begins_with("res://assets/pilots/") and ResourceLoader.exists(path): return load(path)
 if path=="user://pilot_avatar.jpg" and FileAccess.file_exists(path):
  var image := Image.load_from_file(path)
  if image!=null and not image.is_empty():return ImageTexture.create_from_image(image)
 return load("res://assets/pilots/Pilot_EFSF_0079_Common_1.png")
func _ready() -> void:
 title="玩家头像";min_size=Vector2i(440,190)
 var column:=VBoxContainer.new();add_child(column)
 var row:=HBoxContainer.new();column.add_child(row)
 for filename in NAMES:
  var button:=Button.new();button.custom_minimum_size=Vector2(72,72);button.expand_icon=true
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
 choose("user://pilot_avatar.jpg");return true
