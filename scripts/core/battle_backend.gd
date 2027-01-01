extends RefCounted
## Simulation modules are mandatory. Resolve lazily so the standalone relay
## and catalog tools can read resources without creating a battle.
static var _scripts := {}
static var _args := OS.get_cmdline_user_args()

static func required(module: String) -> RefCounted:
	if not _scripts.has(module):
		var path := "res://scripts/battle_cs/" + module + ".cs"
		var source := load(path) as Script
		if source == null or not source.can_instantiate():
			push_error("Missing C# battle module %s. Build ProjectWar.csproj with Godot .NET." % module)
			return null
		_scripts[module] = source
	var script: Script = _scripts[module]
	return script.new()

# Optional presentation and diagnostic helpers only.
static func create(module: String, diagnostic_flag: String) -> RefCounted:
	if diagnostic_flag in _args: return null
	return required(module)
