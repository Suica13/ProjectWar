extends RefCounted
## The arc measures the magazine. The strip measures time until both clocks finish.
var _plan: RefCounted
var _span := 0.0
var _last_cooldown := 0.0
var _last_wait := 0.0

func clear() -> void:
	_plan = null
	_last_wait = 0.0

func progress(plan: RefCounted, cooldown: float, duration: float, reload_left: float, reloading: bool) -> float:
	# An empty magazine can precede automatic reload by one simulation tick.
	if reloading and reload_left <= 0: reload_left = plan.reload_time
	var wait := maxf(cooldown,reload_left)
	if _plan != plan or _last_wait <= 0 or cooldown > _last_cooldown + 0.0001:
		_span = maxf(wait, duration if cooldown > 0 else 0.0)
		if reloading: _span = maxf(_span,plan.reload_time)
	elif wait > _last_wait:
		# A delayed last round extends only the unfinished part of the strip.
		_span *= wait / _last_wait
	_plan = plan
	_last_wait = wait
	_last_cooldown = cooldown
	return clampf(1.0 - wait / maxf(0.01,_span),0,1)
