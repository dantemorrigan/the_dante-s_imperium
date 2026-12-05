extends Node
## Plays original stylized SFX from authoritative match snapshots.

const SHOTS := [
 preload("res://game/assets/audio/combat/shot_1.wav"),
 preload("res://game/assets/audio/combat/shot_2.wav"),
 preload("res://game/assets/audio/combat/shot_3.wav"),
]
const HITS := [
 preload("res://game/assets/audio/combat/impact_1.wav"),
 preload("res://game/assets/audio/combat/impact_2.wav"),
 preload("res://game/assets/audio/combat/impact_3.wav"),
]
const BLASTS := [
 preload("res://game/assets/audio/combat/blast_1.wav"),
 preload("res://game/assets/audio/combat/blast_2.wav"),
]
const FRONT = preload("res://game/assets/audio/combat/distant_front.wav")
const RUMBLE = preload("res://game/assets/audio/combat/vehicle_motion.wav")
const POOL := 8
const SILENCE := -66.0

var voices: Array[AudioStreamPlayer] = []
var priorities: Array[int] = []
var background: AudioStreamPlayer
var vehicles: AudioStreamPlayer
var match_active := false
var previous_snapshot := -1.0
var entered_at := 0.0
var heard: Dictionary = {}
var previous_ground: Dictionary = {}
var moving_load := 0.0
var representative_distance := 0.0
var started_voice_count := 0

func _ready() -> void:
 process_mode = Node.PROCESS_MODE_ALWAYS
 for i in range(POOL):
  var voice := AudioStreamPlayer.new()
  voice.max_polyphony = 1
  add_child(voice)
  voices.append(voice)
  priorities.append(0)
 background = _loop_player(FRONT)
 vehicles = _loop_player(RUMBLE)

func _loop_player(original: AudioStreamWAV) -> AudioStreamPlayer:
 var player := AudioStreamPlayer.new()
 var loop := original.duplicate() as AudioStreamWAV
 loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
 loop.loop_begin = 0
 loop.loop_end = int(round(loop.get_length() * loop.mix_rate))
 player.stream = loop
 player.volume_db = SILENCE
 add_child(player)
 return player

func _start_match_audio() -> void:
 match_active = true
 entered_at = 0.0
 previous_snapshot = -1.0
 representative_distance = 0.0
 moving_load = 0.0
 heard.clear()
 previous_ground.clear()
 background.volume_db = SILENCE
 vehicles.volume_db = SILENCE
 background.play()
 vehicles.play()

func _stop_match_audio() -> void:
 match_active = false
 background.stop()
 vehicles.stop()
 for voice in voices:
  voice.stop()
 previous_snapshot = -1.0
 heard.clear()
 previous_ground.clear()
 moving_load = 0.0

func update_match(view: Dictionary, active: bool, viewport_center: Vector2) -> void:
 if not is_instance_valid(background):
  return
 if not active or view.is_empty():
  if match_active:
   _stop_match_audio()
  return
 var stamp: float = view.get("time", 0.0)
 if not match_active or stamp + 0.03 < previous_snapshot:
  _start_match_audio()
 if stamp <= previous_snapshot + 0.001:
  return
 _track_movement(view.get("units", []),viewport_center)
 previous_snapshot = stamp
 for id in heard.keys():
  if float(heard[id]) < stamp:
   heard.erase(id)
 var new_events: Array[Dictionary] = []
 for raw_fx in view.get("fx", []):
  var fx: Dictionary = raw_fx
  var a: Vector2 = fx.a
  var b: Vector2 = fx.b
  var kind: String = fx.kind
  if kind not in ["armor","air","air_strike","nuke","nuke_warning","infantry","grenadier","aa","mg","boom","pulse","capture"]:
   continue
  # The host decrements life by its fixed step. The inferred expiry tick stays
  # the same even if snapshots arrive late or the same event renders many times.
  var expiry := stamp + float(fx.life)
  var id := "%s:%d:%d:%d:%d:%d:%d" % [kind,fx.f,roundi(a.x*40),roundi(a.y*40),roundi(b.x*40),roundi(b.y*40),roundi(expiry*10)]
  if heard.has(id):
   continue
  heard[id] = expiry+0.35
  var distance := minf(a.distance_to(viewport_center),b.distance_to(viewport_center))
  if distance <= 26.0:
   var ranking := (100.0 if kind in ["boom","air_strike","nuke","pulse"] else 40.0 if kind == "capture" else 60.0)-distance
   new_events.append({"kind":kind,"id":id,"distance":distance,"rank":ranking})
 new_events.sort_custom(func(a, b): return a.rank > b.rank)
 var scene_budget := 5
 var blast_budget := 2
 for event in new_events:
  if scene_budget <= 0:
   break
  var kind: String = event.kind
  var ident: String = event.id
  var distance: float = event.distance
  var selector := posmod(ident.hash(),3)
  var spatial := 0.75 * distance
  match kind:
   "boom","air_strike","nuke","pulse":
    if blast_budget > 0 and _voice(BLASTS[selector%2],(-12.0 if kind=="pulse" else -14.0)-spatial,3,1.0):
     blast_budget -= 1
     scene_budget -= 1
   "armor","air","infantry","grenadier","aa","mg":
    if _voice(SHOTS[selector],-17.5-spatial,2,1.19 if kind=="air" else 1.0):
     scene_budget -= 1
     if scene_budget > 0 and distance < 10.0 and _voice(HITS[(selector+1)%3],-22.0-spatial,1,1.0):
      scene_budget -= 1
   "capture":
    if _voice(HITS[selector],-24.0-spatial,1,0.82):
     scene_budget -= 1

func _track_movement(units: Array, center: Vector2) -> void:
 var positions: Dictionary = {}
 var nearest := 30.0
 var load := 0.0
 for u in units:
  if u.kind == "air":
   continue
  var p: Vector2 = u.p
  var id: int = u.id
  positions[id] = p
  if not previous_ground.has(id):
   continue
  var old: Vector2 = previous_ground[id]
  var distance := p.distance_to(center)
  if p.distance_to(old) >= 0.055 and distance <= 18.0:
   nearest = minf(nearest,distance)
   load += maxf(0.0,1.0-distance/18.0)
 moving_load = minf(load,6.0)
 representative_distance = nearest
 previous_ground = positions

func _voice(snd: AudioStream, gain: float, priority: int, pitch: float) -> bool:
 var index := -1
 var weakest := priority
 for i in range(voices.size()):
  if not voices[i].playing:
   index = i
   break
  if priorities[i] < weakest:
   weakest = priorities[i]
   index = i
 if index < 0:
  return false
 var player := voices[index]
 player.stop()
 player.stream = snd
 player.volume_db = gain
 player.pitch_scale = pitch
 priorities[index] = priority
 player.play()
 started_voice_count += 1
 return true

func _process(dt: float) -> void:
 if not match_active:
  return
 entered_at += dt
 var ambience_db := -32.0 if entered_at > 0.70 else SILENCE
 var moving_db := SILENCE
 if moving_load > 0.0 and entered_at > 0.5:
  moving_db = -34.0 + minf(6.6,moving_load*2.15)-representative_distance*0.48
 background.volume_db = lerpf(background.volume_db,ambience_db,1.0-exp(-dt*2.7))
 vehicles.volume_db = lerpf(vehicles.volume_db,moving_db,1.0-exp(-dt*4.7))
 vehicles.pitch_scale = lerpf(vehicles.pitch_scale,0.90+moving_load*0.029,1.0-exp(-dt*3.1))
