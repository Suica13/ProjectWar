extends RefCounted
var config:=ConfigFile.new()
func load_config(path:String)->void:
 config.load(path)
func ice_servers(peer:int)->Array:
 var urls=config.get_value("turn","urls",PackedStringArray())
 var secret:String=str(config.get_value("turn","secret",""))
 var result:Array=[]
 var stun=config.get_value("turn","stun_urls",PackedStringArray())
 if not stun.is_empty():result.append({"urls":Array(stun)})
 if not urls.is_empty() and not secret.is_empty():
  var username:String=str(int(Time.get_unix_time_from_system())+7200)+":"+str(peer)
  var password:String=Marshalls.raw_to_base64(Crypto.new().hmac_digest(HashingContext.HASH_SHA1,secret.to_utf8_buffer(),username.to_utf8_buffer()))
  result.append({"urls":Array(urls),"username":username,"credential":password})
 return result
