extends WarBattleWorld

var blocked := {}
var probes := 0
func line_clear(_from: Vector2, to: Vector2) -> bool:
	probes += 1
	return not blocked.has(to)
