extends RefCounted

# An account follows the pilot's actor ID through all loadouts and respawns.
const RULES := {
	"0079": {"opening": 5000, "win": 5000, "other": 2500},
	"0087": {"opening": 10000, "win": 10000, "other": 5000},
	"0093": {"opening": 15000, "win": 15000, "other": 7500},
}
const SORTIE_MULTIPLIER := 4
const KILL_MULTIPLIER := 2
const CAPTURE_POINTS := 1000
const RETURN_TO_BASE := "@base"
var rates: Dictionary = RULES["0079"]
var accounts: Dictionary = {}
var tactical_points := [0, 0]

func setup(room: Dictionary, actors: Array) -> void:
	accounts.clear()
	if not Session.has_faction_units(room): return
	var era := str(room.get("era", room.get("submode", ""))).to_upper().trim_prefix("UC")
	rates = RULES.get(era.left(4), RULES["0079"])
	for actor in actors:
		if actor.is_player or actor.owner_peer > 0:
			accounts[actor.actor_id] = {"income": 0.0, "spent": 0.0, "paid": 0, "base": false}

func reinforce(id: int, elapsed: float) -> void:
	accounts[id] = {"income": 0.0, "spent": 0.0, "paid": 0, "base": true, "joined_at": elapsed}

func balance(id: int) -> float:
	var account: Dictionary = accounts[id]
	return int(rates.opening) + float(account.income) - float(account.spent)

func at_base(id: int) -> bool:
	return accounts.has(id) and accounts[id].base

func price(slot: int, cost: int) -> int:
	if slot >= Session.PERSONAL_SLOTS: return 0
	return cost * SORTIE_MULTIPLIER

func affordable(id: int, slot: int, cost: int) -> bool:
	return not accounts.has(id) or price(slot, cost) <= balance(id)

# Only the simulation authority commits a charge, when landing actually starts.
func deploy(id: int, slot: int, cost: int) -> bool:
	if not accounts.has(id): return true
	var fee := price(slot, cost)
	if fee > balance(id): return false
	var account: Dictionary = accounts[id]
	account.spent += fee
	account.paid = fee
	account.base = false
	return true

func recall(id: int) -> bool:
	if not accounts.has(id) or at_base(id): return false
	var account: Dictionary = accounts[id]
	# Returning a unit reverses part of its cost. It never grants ranking points.
	account.spent -= int(account.paid) * 0.5
	account.paid = 0
	account.base = true
	return true

func record_score(id: int, points: float) -> void:
	if accounts.has(id):
		accounts[id].income = points

static func amount_text(value: float) -> String:
	return str(int(value)) if value == int(value) else str(value)

func settle(winner: int, actors: Array, elapsed := 0.0) -> Dictionary:
	var receipts := {}
	for id in accounts:
		var account: Dictionary = accounts[id]
		# Reinforcements can spend the full opening budget in combat. Only the
		# unearned opening grant and outcome bonus scale with time in the match.
		var share := 1.0
		if account.has("joined_at"):
			share = clampf((elapsed - float(account.joined_at)) / maxf(elapsed, 0.001), 0.0, 1.0)
		var bonus := roundi(float(rates.win if actors[id].team == winner else rates.other) * share)
		var opening := roundi(float(rates.opening) * share)
		receipts[id] = {"opening": opening, "income": account.income, "spent": account.spent,
			"bonus": bonus, "total": maxi(0, opening + roundi(float(account.income) - float(account.spent)) + bonus)}
	return receipts
