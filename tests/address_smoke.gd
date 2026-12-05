extends SceneTree
const Addr = preload("res://game/net_address.gd")
func _initialize() -> void:
 var ok: bool = Addr.endpoint("127.0.0.1").port==7777
 ok = ok and Addr.endpoint("192.0.2.21:25000")=={"host":"192.0.2.21","port":25000}
 ok = ok and Addr.endpoint("[2001:db8::23]:7778")=={"host":"2001:db8::23","port":7778}
 ok = ok and Addr.endpoint("2001:db8::23").port==7777
 ok = ok and Addr.endpoint("127.0.0.1:").is_empty() and Addr.endpoint("192.0.2.1:90000").is_empty()
 print("PASS IP, custom UDP port, IPv6 and invalid inputs" if ok else "FAIL endpoint parsing")
 quit(0 if ok else 1)
