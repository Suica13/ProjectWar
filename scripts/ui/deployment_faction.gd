extends VBoxContainer

const CARD = preload("res://scenes/battle/pages/deployment_card.tscn")
const PAGE_SIZE := 4

@onready var grid: GridContainer = $Faction/Column/Cards
@onready var pager: HBoxContainer = $Faction/Column/Footer/Pager
var page := 0
var pages := 1

func _ready() -> void:
	pager.get_node("Previous").pressed.connect(func(): show_page(page - 1))
	pager.get_node("Next").pressed.connect(func(): show_page(page + 1))

func setup(count: int, team: int) -> void:
	$Faction.visible = count > 0
	if count == 0: return
	var side: Label = $Faction/Column/Caption/Side
	side.text = "EFSF" if team == 0 else "ZEON"
	side.modulate = Color("89dafa") if team == 0 else Color("ffadb4")
	pages = ceili(float(count) / PAGE_SIZE)
	# Complete the last row without adding playable slots or network timers.
	while grid.get_child_count() < pages * PAGE_SIZE:
		var card = CARD.instantiate()
		card.name = "Slot%d" % (Session.PERSONAL_SLOTS + grid.get_child_count())
		grid.add_child(card)
	for index in range(count, grid.get_child_count()):
		grid.get_child(index).set_empty()
	pager.visible = pages > 1
	show_page(0)

func show_page(index: int) -> void:
	page = clampi(index, 0, pages - 1)
	for i in grid.get_child_count():
		grid.get_child(i).visible = i / PAGE_SIZE == page
	pager.get_node("Page").text = "%d / %d" % [page + 1, pages]
	pager.get_node("Previous").disabled = page == 0
	pager.get_node("Next").disabled = page == pages - 1
