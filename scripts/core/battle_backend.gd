extends RefCounted
## Load only when the managed assembly is available. The same gameplay scripts
## can still run in script-only test tools and builds without the .NET runtime.
static var _scripts := {}
static var _args := OS.get_cmdline_user_args()

static var _warned_missing_build := false

static func create(module: String, fallback_flag: String) -> RefCounted:
	if "--script-battle" in _args or fallback_flag in _args: return null
	if not ClassDB.class_exists("CSharpScript"): return null
	# A fresh checkout may have a .NET editor but no compiled scripts yet.
	# Exported games load from their platform-specific assembly bundle.
	if OS.has_feature("editor") and _scripts.is_empty() and not FileAccess.file_exists("res://.godot/mono/temp/bin/Debug/ProjectWar.dll"):
		if not _warned_missing_build:
			push_warning("Using script battle logic until ProjectWar.csproj is built.")
			_warned_missing_build = true
		return null
	if not _scripts.has(module):
		var path := "res://scripts/battle_cs/" + module + ".cs"
		var source := load(path) as Script if ResourceLoader.exists(path) else null
		if source == null or not source.can_instantiate():
			push_warning("C# battle module unavailable: %s. Build ProjectWar.csproj." % module)
			source = null
		_scripts[module] = source
	var script: Script = _scripts[module]
	return script.new() if script != null else null
