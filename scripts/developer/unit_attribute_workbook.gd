extends RefCounted
## Dependency-free XLSX exchange. Imports are validated drafts; normal Save persists them.
const Store=preload("res://scripts/core/authored_catalog.gd")
const IDENTITY_COLUMNS=4
const Roles=preload("res://scripts/core/unit_roles.gd")
const MAIN_NS="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
static func columns()->Array:
 var result=[["单位 ID","id"],["单位名称","name"],["阵营","faction"],["年代","era"]]
 for item in [["单位属性","combatRole"],["基础 COST","stats.cost"],["耐久","stats.hp"],["DP 上限","duel.dpMax"],["推进器容量","boostCapacity"],["步行速度","mobility.moveSpeed"],["推进速度","mobility.boostSpeed"],["步行转向","mobility.moveRotateSpeed"],["推进转向","mobility.boostRotateSpeed"],["步行加速时间（秒）","mobility.moveAccelerationTime"],["推进启动消耗","duel.boostFuelStartUse"],["推进恢复（每秒）","duel.boostRecoverSpeed"],["过热恢复（每秒）","duel.boostOverHeatRecoverSpeed"]]:result.append(item)
 for pair in [["ground","地面"],["space","宇宙"],["water","水中"],["air","空中"],["atmosphere","大气层"]]:result.append([pair[1]+"适应性（%）","stats.adaptability."+pair[0]])
 for pair in [["shooting","射击"],["melee","格斗"],["beam","光束"],["shell","实弹"]]:result.append([pair[1]+"加成（%）","attackBonuses."+pair[0]])
 for pair in [["shell","实弹"],["beam","光束"],["melee","格斗"],["dp","DP"],["sp","SP"]]:
  result.append([pair[1]+"固定减免","defenses."+pair[0]+".flat"]);result.append([pair[1]+"比例减免（%）","defenses."+pair[0]+".percent"])
 return result
static func identity_tags(unit:Dictionary,kind:String)->String:
 var values=[]
 for tag in unit.get("tags",[]):
  var text=str(tag)
  var is_era=text.begins_with("UC_") or (not text.is_empty() and text.left(1).is_valid_int())
  if is_era==(kind=="era"):values.append(text)
 return " / ".join(values)
static func get_value(data:Dictionary,path:String):
 var value=data
 for key in path.split("."):
  if not value is Dictionary or not value.has(key):return null
  value=value[key]
 return value
static func put_value(data:Dictionary,path:String,value):
 var keys=path.split(".");var target=data
 for key in keys.slice(0,-1):
  if not target.get(key) is Dictionary:target[key]={}
  target=target[key]
 target[keys[-1]]=value
static func document(catalog,drafts:Dictionary,id:String)->Dictionary:
 return drafts[id] if drafts.has(id) else Store.resolve(Store.read(catalog.index[id].file))
static func export_file(path:String,catalog,drafts:Dictionary={})->Dictionary:
 var specs=columns();var table=[specs.map(func(c):return c[0])];var entries=catalog.entries.duplicate()
 entries.sort_custom(func(a,b):return str(a.id)<str(b.id))
 for entry in entries:
  if entry.get("wip",false):continue
  var doc=document(catalog,drafts,str(entry.id));var u:Dictionary=doc.variants[0].unit
  if u.get("wip",false):continue
  var row=[]
  for c in specs:
   var value=get_value(u,c[1])
   if c[1]=="id":value=entry.id
   if c[1]=="combatRole":value=Roles.label(u)
   if c[1] in ["faction","era"]:value=identity_tags(u,c[1])
   if value is Array:value=" / ".join(value)
   row.append(value)
  table.append(row)
 var notes=[["导入导出说明","规则"],["数据范围","所有非 WIP 单位，每个单位一行；不含武器、盾牌、技能、套件 COST 或装备加成。"],["匹配方式","按单位 ID 匹配。ID、名称、阵营、年代为识别列，不修改单位身份。"],["编辑方式","修改数值或单位属性后保存为 .xlsx，保留表头。可排序、删行；空白单元格表示不修改。"],["导入行为","整表校验成功才写入编辑草稿；点击保存配置才落盘，重置可撤销。"],["通用基础属性","修改的基础属性同步到该机体所有套件；套件及武器配置不变。"],["数值单位","速度和转向使用开发者面板数值；百分比填 30 表示 30%，不要输入 Excel 的 30%。"],["公式","请将公式粘贴为数值后导入；不执行或读取公式缓存。"],["固定参数","推进持续消耗、DP 恢复、失衡与硬直规则、方向倍率及推进启动曲线不提供编辑；旧表中的这些列及 EN 列不导入。"],["空值","导出空白表示该字段未显式配置，运行时可能采用默认值。"],["导出数量",table.size()-1]]
 var error=write_workbook(path,table,notes)
 return {"error":"导出失败："+error_string(error) if error!=OK else "","count":table.size()-1}
static func xml(value)->String:return str(value).xml_escape()
static func letter(index:int)->String:
 var result="";index+=1
 while index>0:result=String.chr(65+(index-1)%26)+result;index=(index-1)/26
 return result
static func sheet_xml(rows:Array,notes:bool=false)->String:
 var result='<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="'+MAIN_NS+'"><sheetViews><sheetView workbookViewId="0"><pane xSplit="2" ySplit="1" topLeftCell="C2" activePane="bottomRight" state="frozen"/></sheetView></sheetViews><cols><col min="1" max="1" width="26" customWidth="1"/><col min="2" max="2" width="26" customWidth="1"/><col min="3" max="60" width="21" customWidth="1"/></cols><sheetData>'
 if notes:result=result.replace('min="2" max="2" width="26"','min="2" max="2" width="100"')
 for y in range(rows.size()):
  result+='<row r="%d" ht="%d" customHeight="1">'%[y+1,48 if notes else (36 if y==0 else 24)]
  for x in range(rows[y].size()):
   var value=rows[y][x]
   if value==null:continue
   var ref=letter(x)+str(y+1);var style=1 if y==0 else (3 if notes else 2)
   if value is float or value is int:result+='<c r="%s" s="%d"><v>%s</v></c>'%[ref,style,str(value)]
   else:result+='<c r="%s" s="%d" t="inlineStr"><is><t xml:space="preserve">%s</t></is></c>'%[ref,style,xml(value)]
  result+='</row>'
 result+='</sheetData><autoFilter ref="A1:%s%d"/>'%[letter(rows[0].size()-1),rows.size()]
 var role_column=rows[0].find("单位属性")
 if not notes and role_column>=0 and rows.size()>1:
  var column=letter(role_column)
  result+='<dataValidations count="1"><dataValidation type="list" allowBlank="1" showErrorMessage="1" errorTitle="单位属性无效" error="请选择突击、泛用、支援或一般" sqref="%s2:%s%d"><formula1>"突击,泛用,支援,一般"</formula1></dataValidation></dataValidations>'%[column,column,rows.size()]
 result+='</worksheet>'
 return result
static func write_workbook(path:String,rows:Array,notes:Array)->Error:
 var pack=ZIPPacker.new();var error=pack.open(path)
 if error!=OK:return error
 var files={
 "[Content_Types].xml":'<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>',
 "_rels/.rels":'<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>',
 "xl/workbook.xml":'<workbook xmlns="'+MAIN_NS+'" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="基础属性" sheetId="1" r:id="rId1"/><sheet name="使用说明" sheetId="2" r:id="rId2"/></sheets></workbook>',
 "xl/_rels/workbook.xml.rels":'<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/><Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>',
 "xl/styles.xml":'<styleSheet xmlns="'+MAIN_NS+'"><fonts count="2"><font><sz val="11"/><name val="Microsoft YaHei"/></font><font><b/><color rgb="FFFFFFFF"/><sz val="11"/><name val="Microsoft YaHei"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF164052"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="4"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>',
 "xl/worksheets/sheet1.xml":sheet_xml(rows),"xl/worksheets/sheet2.xml":sheet_xml(notes,true)}
 for file in files:
  error=pack.start_file(file)
  if error==OK:error=pack.write_file(str(files[file]).to_utf8_buffer())
  if error==OK:error=pack.close_file()
  if error!=OK:pack.close();return error
 return pack.close()
static func attributes(parser:XMLParser)->Dictionary:
 var result={}
 for i in range(parser.get_attribute_count()):result[parser.get_attribute_name(i)]=parser.get_attribute_value(i)
 return result
static func shared_strings(bytes:PackedByteArray)->Array:
 var parser=XMLParser.new();var result=[];var current="";var in_text=false
 if parser.open_buffer(bytes)!=OK:return result
 while parser.read()==OK:
  if parser.get_node_type()==XMLParser.NODE_ELEMENT:
   if parser.get_node_name()=="si":current=""
   if parser.get_node_name()=="t":in_text=true
  elif parser.get_node_type()==XMLParser.NODE_TEXT and in_text:current+=parser.get_node_data()
  elif parser.get_node_type()==XMLParser.NODE_ELEMENT_END:
   if parser.get_node_name()=="t":in_text=false
   if parser.get_node_name()=="si":result.append(current)
 return result
static func read_table(path:String)->Dictionary:
 var zip=ZIPReader.new()
 if zip.open(path)!=OK:return {"error":"无法打开 .xlsx 文件"}
 var relationship="";var target="";var parser=XMLParser.new()
 if parser.open_buffer(zip.read_file("xl/workbook.xml"))!=OK:zip.close();return {"error":"缺少 Excel 工作簿"}
 while parser.read()==OK:
  if parser.get_node_type()==XMLParser.NODE_ELEMENT and parser.get_node_name()=="sheet":
   var a=attributes(parser)
   if a.get("name")=="基础属性":relationship=a.get("r:id","")
 if parser.open_buffer(zip.read_file("xl/_rels/workbook.xml.rels"))!=OK:zip.close();return {"error":"缺少工作表关系"}
 while parser.read()==OK:
  if parser.get_node_type()==XMLParser.NODE_ELEMENT and parser.get_node_name()=="Relationship":
   var a=attributes(parser)
   if a.get("Id")==relationship:target=str(a.get("Target",""))
 if target.is_empty():zip.close();return {"error":"未找到“基础属性”工作表"}
 target=target.trim_prefix("/") if target.begins_with("/") else ("xl/"+target).simplify_path()
 var strings=shared_strings(zip.read_file("xl/sharedStrings.xml")) if zip.file_exists("xl/sharedStrings.xml") else []
 var bytes=zip.read_file(target);zip.close()
 if parser.open_buffer(bytes)!=OK:return {"error":"工作表 XML 无效"}
 var rows=[];var row={};var cell={};var text="";var capture=false;var status=parser.read()
 while status==OK:
  var type=parser.get_node_type()
  if type==XMLParser.NODE_ELEMENT:
   var name=parser.get_node_name()
   if name=="row":row={}
   elif name=="c":cell=attributes(parser);text=""
   elif name=="f":return {"error":"单元格 "+str(cell.get("r",""))+" 包含公式，请粘贴为数值"}
   elif name in ["v","t"]:capture=true
  elif type==XMLParser.NODE_TEXT and capture:text+=parser.get_node_data()
  elif type==XMLParser.NODE_ELEMENT_END:
   var name=parser.get_node_name()
   if name in ["v","t"]:capture=false
   elif name=="c":
    var index=0
    for character in str(cell.get("r","")):
     if character>="A" and character<="Z":index=index*26+character.unicode_at(0)-64
     else:break
    var value=text
    if cell.get("t")=="s":
     if not text.is_valid_int() or int(text)<0 or int(text)>=strings.size():return {"error":"无效共享字符串索引"}
     value=strings[int(text)]
    if cell.get("t")=="e":return {"error":"工作表包含 Excel 错误值"}
    row[index-1]=value
   elif name=="row":rows.append(row)
  status=parser.read()
 if status!=ERR_FILE_EOF:return {"error":"工作表 XML 不完整"}
 return {"error":"","rows":rows}
static func import_file(path:String,catalog,drafts:Dictionary)->Dictionary:
 var read=read_table(path)
 if not read.error.is_empty():return read
 var rows: Array=read.rows
 if rows.is_empty():return {"error":"工作表为空"}
 var specs=columns();var header={};var used={}
 for key in rows[0]:
  var title=str(rows[0][key]).strip_edges()
  if used.has(title):return {"error":"重复表头："+title}
  used[title]=true
  for i in range(specs.size()):
   if title==specs[i][0]:header[i]=key
 if not header.has(0):return {"error":"缺少单位 ID 列"}
 var updates={};var seen={};var changed=0
 for row_index in range(1,rows.size()):
  var row:Dictionary=rows[row_index];var id=str(row.get(header[0],"")).strip_edges()
  if id.is_empty():
   if row.values().any(func(v):return not str(v).strip_edges().is_empty()):return {"error":"第 %d 行缺少单位 ID"%(row_index+1)}
   continue
  if seen.has(id):return {"error":"重复单位 ID："+id}
  seen[id]=true
  if not catalog.index.has(id) or catalog.index[id].get("wip",false):return {"error":"未知或 WIP 单位："+id}
  var doc=document(catalog,drafts,id).duplicate(true);var base:Dictionary=doc.variants[0].unit;var count=0
  if base.get("wip",false):return {"error":"不能导入 WIP 单位："+id}
  for i in range(IDENTITY_COLUMNS,specs.size()):
   if not header.has(i):continue
   var raw=str(row.get(header[i],"")).strip_edges()
   if raw.is_empty():continue
   if specs[i][1]=="combatRole":
    if not raw in Roles.LABELS:return {"error":"%s / 单位属性必须为：突击、泛用、支援、一般"%id}
    var role=Roles.IDS[Roles.LABELS.find(raw)]
    if doc.variants.any(func(v):return Roles.value(v.unit)!=role):
     for v in doc.variants:v.unit.combatRole=role
     count+=1
    continue
   if not raw.is_valid_float() or not is_finite(float(raw)):return {"error":"%s / %s 必须为数字"%[id,specs[i][0]]}
   var value=float(raw);var field=str(specs[i][1])
   if (value<0 and not field.begins_with("attackBonuses.")) or (field in ["stats.hp","duel.dpMax"] and value<=0) or (field=="stats.cost" and value!=floor(value)):return {"error":"%s / %s 数值无效"%[id,specs[i][0]]}
   var old=get_value(base,field)
   if old!=null and is_equal_approx(float(old),value):continue
   for v in doc.variants:put_value(v.unit,field,value)
   count+=1
  if count>0:
   var errors=Store.validate(doc)
   if not errors.is_empty():return {"error":id+"："+str(errors[0])}
   updates[id]=doc;changed+=count
 return {"error":"","documents":updates,"count":updates.size(),"cells":changed}
