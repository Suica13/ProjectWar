from pathlib import Path
p=Path('scripts/core/catalog.gd');s=p.read_text(encoding='utf8');s=s[:s.index('func list_units(')]+'''func list_units(faction: String = "", query: String = "") -> Array:
	var result: Array = []
	for item in entries:
		if not faction.is_empty() and not faction in item.tags: continue
		if not query.is_empty() and not query.to_lower() in (str(item.id) + str(item.name)).to_lower(): continue
		result.append(item)
	return result
''';p.write_text(s,encoding='utf8')
for p in Path('scripts').rglob('*.gd'):
 s=p.read_text(encoding='utf8');p.write_text(s.rstrip()+'\n',encoding='utf8')
Path('artifacts/.gdignore').write_text('',encoding='utf8')