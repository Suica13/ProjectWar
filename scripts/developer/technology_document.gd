extends RefCounted
static func project(document: Dictionary, id: String) -> Dictionary:
	for item in document.projects:
		if str(item.id) == id: return item
	return {}
static func validate(document: Dictionary) -> String:
	var ids := {}
	for item in document.get("projects", []):
		var id := str(item.get("id", ""))
		if id.is_empty() or ids.has(id): return "科技 ID 为空或重复：" + id
		ids[id] = item
		if not document.factions.has(str(item.get("faction", ""))): return "未知阵营：" + id
		if str(item.get("name", "")).strip_edges().is_empty(): return "项目名称不能为空：" + id
		if int(item.get("cost", -1)) < 0: return "科技点消耗不能为负数：" + id
		for key in ["credits", "materials"]:
			if int(item.get("costs", {}).get(key, 0)) < 0: return "资源消耗不能为负数：" + id
		for condition in item.get("conditions", []):
			if not str(condition.get("type", "")) in ["unit", "mission"] or str(condition.get("id", "")).strip_edges().is_empty() or int(condition.get("count",0)) < 1: return "额外条件类型、ID 或数量无效：" + id
	for id in ids:
		for parent in ids[id].get("requires", []):
			if not ids.has(parent): return "前置科技不存在：" + str(parent)
			if ids[parent].faction != ids[id].faction: return "前置科技必须属于同一阵营"
			if _reaches(document, str(parent), id, {}): return "前置关联形成循环：" + id
	return ""
static func _reaches(document: Dictionary, id: String, target: String, visited: Dictionary) -> bool:
	if id == target: return true
	if visited.has(id): return false
	visited[id] = true
	for parent in project(document,id).get("requires", []):
		if _reaches(document, str(parent), target, visited): return true
	return false
static func connect_projects(document: Dictionary, parent: String, child: String) -> String:
	var target := project(document,child)
	if target.is_empty() or project(document,parent).is_empty(): return "请选择存在的科技项目"
	if parent in target.requires: return "该前置连线已存在"
	target.requires.append(parent)
	var error := validate(document)
	if not error.is_empty(): target.requires.erase(parent)
	return error
static func remove_project(document: Dictionary, id: String):
	document.projects = document.projects.filter(func(item): return str(item.id) != id)
	for item in document.projects: item.requires.erase(id)
static func save(document: Dictionary, path: String) -> String:
	var error := validate(document)
	if not error.is_empty(): return error
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null: return "无法写入文件：" + error_string(FileAccess.get_open_error())
	file.store_string(JSON.stringify(document, "  ") + "\n"); file.close()
	var absolute := ProjectSettings.globalize_path(path)
	var backup := absolute + ".bak"
	var existed := FileAccess.file_exists(path)
	if existed:
		if FileAccess.file_exists(backup) and DirAccess.remove_absolute(backup) != OK: return "无法更新备份文件"
		if DirAccess.rename_absolute(absolute, backup) != OK: return "无法备份原科技树"
	if DirAccess.rename_absolute(absolute + ".tmp", absolute) != OK:
		if existed: DirAccess.rename_absolute(backup, absolute)
		return "保存失败，已尝试恢复原科技树"
	return ""
