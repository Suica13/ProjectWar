extends RefCounted
static func select(data:Dictionary)->Dictionary:
 var variants:Array=data.get("variants",[])
 var id=str(data.get("defaultKit",""))
 for variant in variants:
  if str(variant.id)==id:return variant
 return variants[0] if not variants.is_empty() else {}
