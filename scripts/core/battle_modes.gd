extends RefCounted

# The path describes gameplay. Protocol 10 still calls the team matchup
# "submode", so keep that key at the network boundary.
const ADVANCE_MAP := "BREAKTHROUGH_TEST"
const ADVANCE_TITLE := "[M] 推进演习场"
const REINFORCEMENTS := 10000
const COST_LIMITS := [600, 1000, 1500]
const DEFENDER_REPAIR := 1.5
const RETREAT_SECONDS := 20.0

const TREE := {
	"skirmish": {"battlefield": ["base_assault", "breakthrough"], "frontline": ["base_assault"]},
	"mission": {"contract": ["difficulty_1", "difficulty_2", "difficulty_3", "difficulty_4", "difficulty_5"]},
}
const DEFAULT := ["skirmish", "battlefield", "base_assault"]
const PLAYABLE := ["base_assault", "breakthrough"]
const MATCHUPS := ["order", "UC0079"]
const FILTERS := ["modes", "secondary_modes", "submodes"]
const LABELS := {
	"skirmish":"遭遇战", "mission":"任务", "battlefield":"战场", "frontline":"战线", "contract":"合约",
	"base_assault":"据点攻坚", "breakthrough":"战线推进", "difficulty_1":"难度 1", "difficulty_2":"难度 2", "difficulty_3":"难度 3",
	"difficulty_4":"难度 4", "difficulty_5":"难度 5", "order":"守序 vs 反抗", "UC0079":"UC0079 联邦 vs 吉翁",
}

static func from_room(rules: Dictionary) -> Array:
	if rules.get("submode") == "expedition":
		var difficulty := clampi(int(rules.get("contract_difficulty", 1)), 1, 5)
		return ["mission", "contract", "difficulty_%d" % difficulty]
	var path := DEFAULT.duplicate()
	if rules.get("variant") in PLAYABLE: path[2] = rules.variant
	return path

static func title(path: Array) -> String:
	var words := PackedStringArray()
	for key in path:
		words.append(TranslationServer.translate(LABELS[key]))
	return " / ".join(words)

static func options(level: int) -> Array:
	var values := []
	for primary in TREE:
		if level == 0:
			values.append(primary)
			continue
		for secondary in TREE[primary]:
			if level == 1:
				values.append(secondary)
				continue
			for variant in TREE[primary][secondary]:
				if variant not in values: values.append(variant)
	return values

static func task_filters(task: Dictionary) -> Dictionary:
	# Old missions combined the top-level game type and a faction matchup.
	# A large-battle objective must not also match the future frontline mode.
	var old: Array = task.get("modes", [])
	var subs: Array = task.get("submodes", [])
	if "large_battle" not in old and "expedition" not in old and not ("order" in subs or "UC0079" in subs):
		return task
	var result := task.duplicate()
	result.matchups = subs.filter(func(id): return id in MATCHUPS)
	result.modes = []
	result.secondary_modes = []
	result.submodes = []
	if "large_battle" in old:
		result.modes.append("skirmish")
		result.secondary_modes.append("battlefield")
		if "expedition" not in old: result.submodes.append("base_assault")
	if "expedition" in old:
		result.modes.append("mission")
		result.secondary_modes.append("contract")
	return result

static func matches(task: Dictionary, path: Array, matchup: String) -> bool:
	var filters := task_filters(task)
	for i in FILTERS.size():
		var allowed: Array = filters.get(FILTERS[i], [])
		if not allowed.is_empty() and path[i] not in allowed: return false
	return filters.get("matchups", []).is_empty() or matchup in filters.matchups

static func has_matching_path(task: Dictionary) -> bool:
	for primary in TREE:
		for secondary in TREE[primary]:
			for variant in TREE[primary][secondary]:
				for matchup in (MATCHUPS if primary == "skirmish" else [""]):
					if matches(task, [primary, secondary, variant], matchup): return true
	return false
