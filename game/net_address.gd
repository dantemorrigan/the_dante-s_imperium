extends RefCounted
const DEFAULT_PORT := 7777

static func endpoint(value: String, fallback: int = DEFAULT_PORT) -> Dictionary:
 var input := value.strip_edges()
 var host := input
 var port := fallback
 var port_text := ""
 var has_explicit_port := false
 if input.begins_with("["):
  var end := input.find("]")
  if end<0:
   return {}
  host = input.substr(1,end-1)
  var suffix := input.substr(end+1)
  if not suffix.is_empty():
   if not suffix.begins_with(":"):
    return {}
   has_explicit_port = true
   port_text = suffix.substr(1)
 elif input.count(":")==1:
  host = input.get_slice(":",0)
  port_text = input.get_slice(":",1)
  has_explicit_port = true
 if has_explicit_port:
  if not port_text.is_valid_int():
   return {}
  port = int(port_text)
 if not host.is_valid_ip_address() or port<1 or port>65535:
  return {}
 return {"host":host,"port":port}
