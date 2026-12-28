extends CanvasLayer

const BACKGROUNDS := [
	"res://assets/ui/battle_loading/street_duel.png",
	"res://assets/ui/battle_loading/rainforest.png",
	"res://assets/ui/battle_loading/white_base.png",
	"res://assets/ui/battle_loading/loum.png",
	"res://assets/ui/battle_loading/odessa.png",
	"res://assets/ui/battle_loading/white_dingo.png",
	"res://assets/ui/battle_loading/exam_ground.png",
	"res://assets/ui/battle_loading/exam_space.png",
]
static var last_background := -1
static var art_rng := RandomNumberGenerator.new()

var rows: Dictionary = {}
var members: Array
var local_id: int
var online: bool
var percent := 0

func _ready() -> void:
	# Pick once per battle, keeping the other full-size textures out of memory.
	var count := BACKGROUNDS.size()
	var index := art_rng.randi_range(0, count - 1 if last_background < 0 else count - 2)
	if last_background >= 0 and index >= last_background:
		index += 1
	last_background = index
	$Screen/Background.texture = load(BACKGROUNDS[index])
	online = not LobbyClient.battle.is_empty()
	local_id = LobbyClient.peer_id if online else 0
	members = LobbyClient.battle.members if online else [{"id":0, "name":Session.pilot_name, "team":Session.room.get("player_team",0)}]
	%MapName.text = str(Session.city.get("name", "战场"))
	%MapName.tooltip_text = %MapName.text
	if online: LobbyClient.loading_changed.connect(refresh)
	get_viewport().size_changed.connect(_fit)
	_fit()
	update_stage(0, "正在加载战场")

func _fit() -> void:
	var safe := preload("res://scripts/ui/ui_layout.gd").safe_insets(get_viewport().get_visible_rect().size)
	for i in 4:
		$Screen/Safe.add_theme_constant_override("margin_" + ["left","top","right","bottom"][i], maxi(36, ceili(safe[i])))

func update_stage(value: int, title: String) -> void:
	if value <= percent and not rows.is_empty(): return
	percent = maxi(value, percent)
	%Progress.value = percent
	%Percent.text = "%d%%" % percent
	%StageLabel.text = title
	if online and percent < 100: LobbyClient.loading_progress(percent)
	refresh()

func refresh() -> void:
	var progress: Dictionary = LobbyClient.battle.get("loading_progress", {})
	var counts := [0,0]
	var loaded := 0
	for member in members:
		if member.get("bot", false): continue
		var id := int(member.id)
		var team := int(member.team)
		var amount := percent if id == local_id else int(progress.get(str(id),0))
		if amount < 0:
			if rows.has(id): rows[id].hide()
			continue
		counts[team] += 1
		if amount == 100: loaded += 1
		if not rows.has(id):
			var row := %Row.duplicate()
			row.unique_name_in_owner = false
			row.name = "Pilot%d" % id
			if id == local_id: row.theme_type_variation = &"SelectedPanel"
			row.get_node("Stack/Head/Pilot").text = str(member.name)
			row.tooltip_text = str(member.name)
			var column := %TeamA if team == 0 else %TeamB
			column.add_child(row)
			if id == local_id: column.move_child(row,0)
			rows[id] = row
		var card: Control = rows[id]
		card.show()
		if card.get_meta("amount", -1) != amount:
			card.set_meta("amount", amount)
			card.get_node("Stack/Progress").value = amount
			var label: Label = card.get_node("Stack/Head/Value")
			label.text = "%d%%" % amount
			label.modulate = Color("7fffd5") if amount == 100 else Color.WHITE
	var height := 44 * clampi(maxi(counts[0],counts[1]),1,6)
	%ScrollA.custom_minimum_size.y = height
	%ScrollB.custom_minimum_size.y = height
	%TitleA.text = "TEAM  A    /    %02d" % counts[0]
	%TitleB.text = "TEAM  B    /    %02d" % counts[1]
	%Total.text = tr("就绪 %d / %d") % [loaded,counts[0]+counts[1]]
