extends SceneTree

var failed := 0
const Music = preload("res://game/menu_music.gd")

func _initialize() -> void:
 call_deferred("run")

func verify(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ") + label)
 if not ok:
  failed += 1

func run() -> void:
 var m := Music.new()
 root.add_child(m)
 verify(m.stream is AudioStreamMP3 and m.stream.loop and m.stream.get_length() > 170.0, "source track is imported and loops")
 verify(not m.playing, "initial state is silent")
 m.set_menu_active(true)
 await create_timer(0.38).timeout
 verify(m.playing and absf(m.volume_db - Music.MENU_DB) < 0.05, "menu fades up")
 m.set_menu_active(false)
 await create_timer(0.31).timeout
 verify(m.playing and m.volume_db < Music.MENU_DB - 1.0, "match starts with an audible smooth fade")
 m.set_menu_active(true)
 await create_timer(0.82).timeout
 verify(m.playing and absf(m.volume_db - Music.MENU_DB) < 0.05, "return to menu during fade cancels stale stop")
 m.set_menu_active(false)
 await create_timer(0.84).timeout
 verify(not m.playing and m.volume_db == Music.SILENT_DB, "match ends the transition in silence")
 m.set_menu_active(false)
 verify(not m.playing, "leaving music off is idempotent")
 quit(failed)
