extends AudioStreamPlayer
## Persistent music for the front-end menu, not the in-match overlay.

const THEME = preload("res://game/assets/audio/menu_iron_briefing.mp3")
const MENU_DB := -15.0
const SILENT_DB := -66.0
const FADE_IN := 0.30
const FADE_OUT := 0.70

var menu_active := false
var transition: Tween

func _ready() -> void:
 process_mode = Node.PROCESS_MODE_ALWAYS
 stream = THEME.duplicate()
 stream.loop = true
 volume_db = SILENT_DB
 max_polyphony = 1

func set_menu_active(active: bool) -> void:
 if active == menu_active:
  return
 menu_active = active
 if transition != null and transition.is_valid():
  transition.kill()
 if active:
  if not playing:
   volume_db = SILENT_DB
   play()
  transition = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
  transition.tween_method(_set_gain, db_to_linear(volume_db), db_to_linear(MENU_DB), FADE_IN).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
 elif playing:
  transition = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
  transition.tween_method(_set_gain, db_to_linear(volume_db), db_to_linear(SILENT_DB), FADE_OUT).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
  transition.tween_callback(_stop_if_not_in_menu)

func _set_gain(gain: float) -> void:
 volume_db = linear_to_db(gain)

func _stop_if_not_in_menu() -> void:
 if not menu_active:
  stop()
  volume_db = SILENT_DB
