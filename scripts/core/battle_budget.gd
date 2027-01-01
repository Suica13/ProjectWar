extends RefCounted

# An account follows the pilot's actor ID through all loadouts and respawns.
const RULES := {
	"0079": {"opening": 5000, "win": 5000, "other": 2500},
	"0087": {"opening": 10000, "win": 10000, "other": 5000},
	"0093": {"opening": 15000, "win": 15000, "other": 7500},
}
const RETURN_TO_BASE := "@base"
var _ledger := preload("res://scripts/core/battle_backend.gd").required("WarBattleEconomy")
var KILL_MULTIPLIER: int:
	get: return _ledger.kill_value
var CAPTURE_POINTS: int:
	get: return _ledger.capture_value
var rates: Dictionary:
	get: return _ledger.rates
var accounts: Dictionary:
	get: return _ledger.accounts
	set(value): _ledger.accounts = value
var tactical_points: Array:
	get: return _ledger.tactical_points
	set(value): _ledger.tactical_points = value

func _init() -> void:
	_ledger.personal_slots = Session.PERSONAL_SLOTS
	_ledger.rates = RULES["0079"]

func setup(room: Dictionary, actors: Array) -> void:
	var era := str(room.get("era", room.get("submode", ""))).to_upper().trim_prefix("UC")
	_ledger.rates = RULES.get(era.left(4), RULES["0079"])
	_ledger.initialize(actors if Session.has_faction_units(room) else [])

func reinforce(id: int, elapsed: float) -> void:
	_ledger.reinforce(id, elapsed)

func balance(id: int) -> float:
	return _ledger.balance(id)

func at_base(id: int) -> bool:
	return _ledger.at_base(id)

func price(slot: int, cost: int) -> int:
	return _ledger.price(slot, cost)

func affordable(id: int, slot: int, cost: int) -> bool:
	return _ledger.affordable(id, slot, cost)

func deploy(id: int, slot: int, cost: int) -> bool:
	return _ledger.deploy(id, slot, cost)

func recall(id: int) -> bool:
	return _ledger.recall(id)

func record_score(id: int, points: float) -> void:
	_ledger.record_score(id, points)

static func amount_text(value: float) -> String:
	return str(int(value)) if value == int(value) else str(value)

func settle(winner: int, actors: Array, elapsed := 0.0) -> Dictionary:
	return _ledger.settle(winner, actors, elapsed)
