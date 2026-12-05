extends Node2D

const Sim = preload("res://game/sim.gd")
const Atlas = preload("res://game/atlas.gd")
const MenuMusic = preload("res://game/menu_music.gd")
const CombatAudio = preload("res://game/combat_audio.gd")
const NetAddress := preload("res://game/net_address.gd")
const PORT := NetAddress.DEFAULT_PORT
const PROTO := 8
const BUILD_VERSION := "0.5.1-dev"
const JOIN_DEADLINE := 10.0
const CHUNK := 960
const MAX_STATE := 160000
const FIXED := 0.1
const SHADE := [Color("#49bcff"),Color("#e96268"),Color("#ffcc70"),Color("#66edab")]
const LABELS := {"market":"Торговый центр","factory":"Завод","rig":"Топливный узел","wall":"Стена","hangar":"Аэродром","armor":"Бронегруппа","air":"Авиация","pulse":"Ядерный удар","silo":"Ядерный центр","barracks":"Казарма","aa":"ПВО","mg":"Пулемётный пост","infantry":"Пехота","grenadier":"Гранатомётчики"}
const HOT := [KEY_Q,KEY_G,KEY_E,KEY_R,KEY_T,KEY_Z,KEY_F,KEY_X,KEY_1,KEY_2,KEY_3,KEY_4,KEY_Y,KEY_B]
const KINDS := ["market","factory","rig","wall","hangar","armor","air","pulse","aa","mg","infantry","grenadier","silo","barracks"]
var sim = Sim.new()
var view: Dictionary = {}
var seats: Dictionary = {}
var rate: Dictionary = {}
var selected: Array = []
var control_groups: Dictionary = {}
var listening_port := PORT
var slot := -1
var running := false
var joining := false
var host := false
var offline := false
var sim_acc := 0.0
var seq := 0
var last_seq := -1
var chunk_seq := -1
var chunks: Dictionary = {}
var action := ""
var drag_from := Vector2(-1,-1)
var note := "Одиночный бой или до четырёх игроков в одной локальной сети."
var menu: PanelContainer
var headline: Label
var roster: Label
var status: Label
var ip_edit: LineEdit
var launch_btn: Button
var host_btn: Button
var join_btn: Button
var solo_btn: Button
var reset_btn: Button
var resume_btn: Button
var faction_choice: OptionButton
var quit_btn: Button
var exit_confirm: ConfirmationDialog
var exit_pending := ""
var loading_plate: PanelContainer
var loading_backdrop: ColorRect
var map_row: HBoxContainer
var entry_row: HBoxContainer
var address_row: HBoxContainer
var settings_btn: Button
var menu_page := "home"
var menu_subtitle: Label
var menu_home_row: HBoxContainer
var menu_network_row: HBoxContainer
var menu_nav_solo: Button
var menu_nav_multi: Button
var menu_nav_lan: Button
var menu_nav_internet: Button
var menu_back: Button
var menu_settings_row: HBoxContainer
var host_port_row: HBoxContainer
var host_port_edit: SpinBox
var loading_text: Label
var loading_bar: ProgressBar
var loading := false
var load_elapsed := 0.0
var vision
var faction_claims: Dictionary = {}
var factions: Dictionary = {}
var hud_group := 0
var edge_velocity := Vector2.ZERO
var wall_start := Vector2i(-1,-1)
var wall_end := Vector2i(-1,-1)
const CAPITAL_NAMES := ["Вашингтон","Москва","Пекин","Тегеран"]
const HUD_GROUPS := [[0,1,13,2,3,4,8,9,12],[7]]
const PRODUCER_UNITS := Sim.PRODUCER_UNITS
var selected_producer := Vector2i(-1,-1)
var test_mode := ""
var test_time := 0.0
var test_actions := false
var test_reported := false
var test_departed := false
var atlas: Node2D
var mobile := false
var fingers: Dictionary = {}
var touch_start := Vector2.ZERO
var touch_pan := false
var box_mode := false
var touch_owner := -1
var join_elapsed := 0.0
var map_choice: OptionButton
var ui_font: Font
var ui_bold: Font
var menu_music: AudioStreamPlayer
var combat_audio: Node
var touch_cursor := Vector2(-1,-1)
var dragging_camera := false
var left_pan := false
var mac_trackpad := OS.get_name() == "macOS"
const MAP_NAMES := ["1×1    •    Узкий рубеж","2×2    •    Двойной фронт"]
const DISPLAY_SIZES := [Vector2i(1280,720),Vector2i(1440,900),Vector2i(1600,900),Vector2i(1920,1080),Vector2i(2560,1440)]
var settings: PanelContainer
var mode_select: OptionButton
var resolution_select: OptionButton
var quality_select: OptionButton
var reduced_check: CheckButton
var menu_tween: Tween
var quality := 1
var reduced_motion := false
var window_mode := 0
var window_size_index := 1

func _ready() -> void:
 mobile = OS.has_feature("mobile") or "--touch-ui" in OS.get_cmdline_user_args()
 if mobile:
  get_window().content_scale_size = Vector2i(1260,700)
  Engine.max_fps = 60
  DisplayServer.screen_set_keep_on(true)
 multiplayer.peer_connected.connect(on_peer)
 multiplayer.peer_disconnected.connect(on_leave)
 multiplayer.connected_to_server.connect(on_connected)
 multiplayer.connection_failed.connect(func(): fail("Не удалось подключиться. Проверьте адрес хоста и UDP-порт хоста."))
 multiplayer.server_disconnected.connect(func(): fail("Хост завершил матч или отключился."))
 prepare_fonts()
 if ResourceLoader.exists("res://game/vision.gd"):
  vision = load("res://game/vision.gd").new()
 menu_music = MenuMusic.new()
 add_child(menu_music)
 combat_audio = CombatAudio.new()
 add_child(combat_audio)
 atlas = Atlas.new()
 atlas.game = self
 add_child(atlas)
 load_display()
 make_menu()
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with("--smoke="):
   test_mode = arg.trim_prefix("--smoke=")
 if test_mode in ["host","mobilehost"]:
  map_choice.select(1)
  make_host(false)
 elif test_mode.begins_with("client") or test_mode in ["late","mobileguest"]:
  ip_edit.text = "127.0.0.1"
  join_game()
 else:
  menu_music.set_menu_active(true)

func prepare_fonts() -> void:
 var path := "res://game/assets/fonts/IBMPlexSans.ttf"
 ui_font = load(path) if ResourceLoader.exists(path) else ThemeDB.fallback_font
 var heavy := FontVariation.new()
 heavy.base_font = ui_font
 heavy.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"):700}
 ui_bold = heavy

func _notification(what: int) -> void:
 if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_instance_valid(menu):
  if settings.visible:
   close_settings()
  elif running:
   toggle_pause()

func make_menu() -> void:
 var layer := CanvasLayer.new()
 add_child(layer)
 menu = make_modal(layer,Vector2(730,551))
 var col := VBoxContainer.new()
 col.add_theme_constant_override("separation",10)
 menu.add_child(col)
 var eyebrow := Label.new()
 eyebrow.text = "◆   ОПЕРАТИВНЫЙ АТЛАС   /   ПОЛЕВОЙ ВЫПУСК  "+BUILD_VERSION
 eyebrow.modulate = Color("#84dcfb")
 eyebrow.add_theme_font_size_override("font_size",15)
 col.add_child(eyebrow)
 headline = Label.new()
 headline.text = "THE DANTE’S IMPERIUM"
 headline.add_theme_font_size_override("font_size",43 if not mobile else 39)
 headline.modulate = Color("#edf7ff")
 col.add_child(headline)
 headline.add_theme_font_override("font",ui_bold)
 var logo_path := "res://game/assets/ui/imperium-logo.png"
 if ResourceLoader.exists(logo_path):
  var logo := TextureRect.new()
  logo.texture = load(logo_path)
  logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  logo.custom_minimum_size = Vector2(0,133 if mobile else 153)
  logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
  logo.tooltip_text = "The Dante’s Imperium"
  headline.hide()
  col.add_child(logo)
 var tagline := Label.new()
 tagline.text = "УДЕРЖИ РУБЕЖ. СДВИНЬ ГРАНИЦУ."
 tagline.modulate = Color("#a3bbcf")
 tagline.add_theme_font_size_override("font_size",17)
 col.add_child(tagline)
 col.add_child(HSeparator.new())
 menu_subtitle = Label.new()
 menu_subtitle.add_theme_font_override("font",ui_bold)
 menu_subtitle.add_theme_font_size_override("font_size",19)
 menu_subtitle.modulate = Color("#dcecf4")
 col.add_child(menu_subtitle)
 menu_home_row = make_row(col)
 menu_nav_solo = button(menu_home_row,"Одиночная игра с ботами",func(): show_menu_page("solo"))
 menu_nav_multi = button(menu_home_row,"Мультиплеер",func(): show_menu_page("multi"))
 menu_nav_solo.add_theme_stylebox_override("normal",button_style(Color("#16455e"),Color("#3a8daf")))
 menu_network_row = make_row(col)
 menu_nav_lan = button(menu_network_row,"Локальная сеть",func(): show_menu_page("lan"))
 menu_nav_internet = button(menu_network_row,"Интернет по IP",func(): show_menu_page("internet"))
 for choice in [menu_nav_solo,menu_nav_multi,menu_nav_lan,menu_nav_internet]:
  choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 var row := make_row(col)
 map_row = row
 setting_label(row,"Карта матча")
 map_choice = OptionButton.new()
 add_option(row,map_choice,MAP_NAMES)
 map_choice.select(1)
 setting_label(row,"Фракция").custom_minimum_size.x = 88
 faction_choice = OptionButton.new()
 add_option(row,faction_choice,PackedStringArray(Sim.NAMES))
 faction_choice.item_selected.connect(pick_faction)
 faction_choice.select(0)
 row = make_row(col)
 entry_row = row
 solo_btn = button(row,"Начать игру с ботами",func(): make_host(true))
 host_btn = button(row,"Создать матч",func(): make_host(false))
 solo_btn.add_theme_stylebox_override("normal",button_style(Color("#16455e"),Color("#3a8daf")))
 host_port_row = make_row(col)
 setting_label(host_port_row,"UDP-порт хоста")
 host_port_edit = SpinBox.new()
 host_port_edit.min_value = 1
 host_port_edit.max_value = 65535
 host_port_edit.value = 7777
 host_port_edit.custom_minimum_size = Vector2(114,36)
 host_port_edit.get_line_edit().select_all_on_focus = true
 host_port_row.add_child(host_port_edit)
 row = make_row(col)
 address_row = row
 ip_edit = LineEdit.new()
 ip_edit.placeholder_text = "IP хоста или IP:порт"
 ip_edit.max_length = 254
 ip_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
 var prefs := ConfigFile.new()
 if prefs.load("user://lan.cfg") == OK:
  ip_edit.text = str(prefs.get_value("lan","last_ip",""))
 ip_edit.custom_minimum_size.y = 56 if mobile else 43
 ip_edit.add_theme_font_size_override("font_size",20 if mobile else 17)
 ip_edit.add_theme_stylebox_override("normal",button_style(Color("#0b1725"),Color("#31506a")))
 ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 ip_edit.text_submitted.connect(func(_value): join_game())
 row.add_child(ip_edit)
 join_btn = button(row,"Подключиться",join_game)
 roster = Label.new()
 roster.add_theme_font_size_override("font_size",16)
 roster.modulate = Color("#b5cedf")
 col.add_child(roster)
 row = make_row(col)
 launch_btn = button(row,"Начать матч",begin)
 reset_btn = button(row,"Покинуть комнату",func(): ask_exit("match"))
 resume_btn = button(row,"Продолжить матч",toggle_pause)
 menu_settings_row = make_row(col)
 menu_back = button(menu_settings_row,"Назад",menu_go_back)
 settings_btn = button(menu_settings_row,"Настройки",open_settings)
 quit_btn = button(menu_settings_row,"Выйти из игры",func(): ask_exit("game"))
 status = Label.new()
 status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
 status.custom_minimum_size = Vector2(498,44)
 status.add_theme_font_size_override("font_size",16)
 status.modulate = Color("#99bdd3")
 col.add_child(status)
 build_settings(layer)
 build_loading(layer)
 exit_confirm = ConfirmationDialog.new()
 exit_confirm.cancel_button_text = "Отмена"
 exit_confirm.confirmed.connect(on_exit_confirmed)
 add_child(exit_confirm)
 refresh_menu()
 animate_modal(menu)

func ask_exit(target: String) -> void:
 exit_pending = target
 if target == "game":
  exit_confirm.title = "Выйти из игры?"
  exit_confirm.ok_button_text = "Выйти"
  exit_confirm.dialog_text = "Матч завершится для всех, если вы хост." if running and host and not offline else "Закрыть The Dante’s Imperium?"
 else:
  exit_confirm.title = "Покинуть матч?" if running else "Покинуть комнату?"
  exit_confirm.ok_button_text = "В главное меню"
  exit_confirm.dialog_text = "Матч завершится для остальных игроков." if running and host and not offline else "Вы вернётесь в главное меню."
 exit_confirm.popup_centered()

func on_exit_confirmed() -> void:
 if exit_pending == "game":
  if multiplayer.multiplayer_peer != null:
   multiplayer.multiplayer_peer.close()
  get_tree().quit()
 else:
  menu_page = "home"
  fail("Вы вернулись в главное меню.")
 exit_pending = ""

func build_loading(layer: CanvasLayer) -> void:
 loading_backdrop = ColorRect.new()
 loading_backdrop.color = Color("#07121e")
 loading_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
 layer.add_child(loading_backdrop)
 loading_backdrop.hide()
 loading_plate = make_modal(layer,Vector2(535,212))
 var column := VBoxContainer.new()
 column.add_theme_constant_override("separation",19)
 loading_plate.add_child(column)
 var title := Label.new()
 title.text = "РАЗВЁРТЫВАНИЕ"
 title.add_theme_font_override("font",ui_bold)
 title.add_theme_font_size_override("font_size",34)
 column.add_child(title)
 loading_text = Label.new()
 loading_text.add_theme_font_size_override("font_size",19)
 column.add_child(loading_text)
 loading_bar = ProgressBar.new()
 loading_bar.show_percentage = false
 loading_bar.custom_minimum_size.y = 14
 loading_bar.add_theme_stylebox_override("background",button_style(Color("#09141e"),Color("#3a5368")))
 loading_bar.add_theme_stylebox_override("fill",button_style(Color("#4897bb"),Color("#77bbe0")))
 column.add_child(loading_bar)
 loading_plate.hide()

func refresh_loading(dt: float) -> void:
 if not loading:
  return
 load_elapsed += dt
 if load_elapsed >= 0.15 and atlas.field3d.active:
  loading_text.text = "Сцена готова. Разворачиваем силы: "+faction_name(slot)
  loading_bar.value = 83
 if load_elapsed >= 0.76 and atlas.field3d.active:
  loading_bar.value = 100
  loading_plate.hide()
  loading_backdrop.hide()
  loading = false
 elif load_elapsed > 5.0:
  loading_plate.hide()
  loading_backdrop.hide()
  loading = false
  note = "3D-сцена недоступна на этом устройстве."

func faction_name(which: int) -> String:
 if which < 0:
  return "Нейтральные"
 return Sim.NAMES[clampi(int(factions.get(which,which)),0,3)]

func capital_name(which: int) -> String:
 return CAPITAL_NAMES[clampi(int(factions.get(which,which)),0,3)]

func rebuild_factions() -> void:
 factions = faction_claims.duplicate()
 var used := factions.values()
 for seat in sim.active_factions:
  if factions.has(seat):
   continue
  for candidate in [seat,0,1,2,3]:
   if candidate not in used:
    factions[seat] = candidate
    used.append(candidate)
    break

func reserve_faction(seat: int, want: int) -> bool:
 if want < 0 or want >= Sim.NAMES.size():
  return false
 for other in faction_claims:
  if other != seat and faction_claims[other] == want:
   return false
 faction_claims[seat] = want
 rebuild_factions()
 return true

func pick_faction(id: int) -> void:
 if running:
  return
 if host:
  if not reserve_faction(0,id):
   faction_choice.select(int(factions.get(0,0)))
   note = "Фракция уже занята игроком."
  else:
   publish_lobby()
  refresh_menu()
 elif slot >= 0:
  change_faction.rpc_id(1,id)

@rpc("any_peer","call_remote","reliable",0)
func change_faction(id: int) -> void:
 var peer := multiplayer.get_remote_sender_id()
 if not host or running or not seats.has(peer) or not can_send(peer):
  return
 if not reserve_faction(seats[peer],id):
  denied.rpc_id(peer,"Фракция уже занята игроком.")
 publish_lobby()

const CAMERA_SPEED := 590.0

func camera_keyboard_direction() -> Vector2:
 if Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META) or Input.is_key_pressed(KEY_ALT):
  return Vector2.ZERO
 return Vector2(
  int(Input.is_physical_key_pressed(KEY_D))-int(Input.is_physical_key_pressed(KEY_A)),
  int(Input.is_physical_key_pressed(KEY_S))-int(Input.is_physical_key_pressed(KEY_W))
 ).limit_length(1.0)

func camera_direction_keyboard_or_edge(keyboard: Vector2, pointer: Vector2, viewport_size: Vector2) -> Vector2:
 if not keyboard.is_zero_approx():
  return keyboard.limit_length(1.0)
 if not Rect2(Vector2.ZERO,viewport_size).has_point(pointer):
  return Vector2.ZERO
 var edge := 22.0
 return Vector2(clampf((pointer.x-(viewport_size.x-edge))/edge,0,1)-clampf((edge-pointer.x)/edge,0,1),
  clampf((pointer.y-(viewport_size.y-edge))/edge,0,1)-clampf((edge-pointer.y)/edge,0,1)).limit_length(1.0)

func camera_push(dt: float, direction: Vector2) -> void:
 edge_velocity = edge_velocity.lerp(-direction.limit_length(1.0)*CAMERA_SPEED,1.0-exp(-dt*12.0))
 if edge_velocity.length_squared() > 0.1:
  atlas.pan(edge_velocity*dt)

func camera_edge(dt: float) -> void:
 if not running or loading or mobile or menu.visible or settings.visible or not get_window().has_focus() or dragging_camera or drag_from.x >= 0 or sim.inside(wall_start):
  edge_velocity = Vector2.ZERO
  return
 var dir := camera_direction_keyboard_or_edge(camera_keyboard_direction(),get_viewport().get_mouse_position(),get_viewport_rect().size)
 camera_push(dt,dir)

func make_modal(layer: CanvasLayer, extent: Vector2) -> PanelContainer:
 var panel := PanelContainer.new()
 panel.set_anchors_preset(Control.PRESET_CENTER)
 panel.offset_left = -extent.x/2
 panel.offset_right = extent.x/2
 panel.offset_top = -extent.y/2
 panel.offset_bottom = extent.y/2
 layer.add_child(panel)
 var skin := button_style(Color("#0d1b2b"),Color("#456982"))
 skin.border_width_top = 3
 skin.set_corner_radius_all(17)
 skin.shadow_color = Color(0.0,0.02,0.05,0.7)
 skin.shadow_size = 24
 skin.shadow_offset = Vector2(0,10)
 skin.content_margin_left = 27
 skin.content_margin_right = 27
 skin.content_margin_top = 21
 skin.content_margin_bottom = 15
 panel.add_theme_stylebox_override("panel",skin)
 var theme := Theme.new()
 theme.default_font = ui_font
 panel.theme = theme
 return panel

func make_row(col: VBoxContainer) -> HBoxContainer:
 var row := HBoxContainer.new()
 row.add_theme_constant_override("separation",10)
 col.add_child(row)
 return row

func button_style(fill: Color, outline: Color) -> StyleBoxFlat:
 var s := StyleBoxFlat.new()
 s.bg_color = fill
 s.border_color = outline
 s.set_border_width_all(1)
 s.set_corner_radius_all(8)
 s.content_margin_left = 12
 s.content_margin_right = 12
 return s

func button(row: Container, label: String, fn: Callable) -> Button:
 var b := Button.new()
 b.text = label
 b.add_theme_font_override("font",ui_bold)
 b.custom_minimum_size = Vector2(100,55 if mobile else 42)
 b.add_theme_font_size_override("font_size",19 if mobile else 16)
 b.add_theme_stylebox_override("normal",button_style(Color("#152b40"),Color("#385d77")))
 b.add_theme_stylebox_override("hover",button_style(Color("#204762"),Color("#7ac6e8")))
 b.add_theme_stylebox_override("pressed",button_style(Color("#102230"),Color("#b9edff")))
 b.add_theme_stylebox_override("disabled",button_style(Color("#101e2b"),Color("#293849")))
 # Native hover/pressed states are the only visual owner. Extra enter/exit
 # tweens used to compete while the cursor crossed a button edge.
 var focus := button_style(Color.TRANSPARENT,Color("#83bed0"))
 focus.draw_center = false
 b.add_theme_stylebox_override("focus",focus)
 b.pressed.connect(fn)
 row.add_child(b)
 return b

func animate_modal(panel: PanelContainer) -> void:
 if is_instance_valid(menu_tween):
  menu_tween.kill()
 panel.modulate = Color.WHITE
 panel.scale = Vector2.ONE
 if reduced_motion:
  return
 panel.pivot_offset = panel.size*0.5
 panel.modulate.a = 0.0
 panel.scale = Vector2.ONE*0.975
 menu_tween = panel.create_tween().set_parallel(true)
 menu_tween.tween_property(panel,"modulate:a",1.0,0.20)
 menu_tween.tween_property(panel,"scale",Vector2.ONE,0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func build_settings(layer: CanvasLayer) -> void:
 settings = make_modal(layer,Vector2(560,340))
 var col := VBoxContainer.new()
 col.add_theme_constant_override("separation",10)
 settings.add_child(col)
 var header := Label.new()
 header.text = "ЭКРАН И ГРАФИКА"
 header.add_theme_font_size_override("font_size",27)
 col.add_child(header)
 var row := make_row(col)
 var mode := setting_label(row,"Режим окна")
 mode_select = OptionButton.new()
 add_option(row,mode_select,["Оконный","Без рамки","Полный экран"])
 row.visible = not mobile
 mode.visible = not mobile
 row = make_row(col)
 setting_label(row,"Разрешение окна")
 resolution_select = OptionButton.new()
 var options := PackedStringArray()
 for size in DISPLAY_SIZES:
  options.append("%d × %d" % [size.x,size.y])
 add_option(row,resolution_select,options)
 row.visible = not mobile
 mode_select.item_selected.connect(func(i): resolution_select.disabled = i != 0)
 row = make_row(col)
 setting_label(row,"Профиль графики")
 quality_select = OptionButton.new()
 add_option(row,quality_select,["Экономичный · 30 FPS","Чёткий · 60 FPS"])
 reduced_check = CheckButton.new()
 reduced_check.text = "Меньше анимаций"
 reduced_check.custom_minimum_size.y = 44
 col.add_child(reduced_check)
 row = make_row(col)
 button(row,"Применить",save_display)
 button(row,"Назад",close_settings)
 settings.hide()

func setting_label(row: HBoxContainer, label: String) -> Label:
 var text := Label.new()
 text.text = label
 text.custom_minimum_size.x = 179
 text.add_theme_font_size_override("font_size",18)
 row.add_child(text)
 return text

func add_option(row: Container, option: OptionButton, options: PackedStringArray) -> void:
 for value in options:
  option.add_item(value)
 option.custom_minimum_size.y = 50 if mobile else 41
 option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 option.add_theme_font_size_override("font_size",18)
 option.add_theme_stylebox_override("normal",button_style(Color("#142a40"),Color("#456982")))
 row.add_child(option)

func open_settings() -> void:
 menu.hide()
 settings.show()
 mode_select.select(window_mode)
 resolution_select.select(window_size_index)
 resolution_select.disabled = window_mode != 0
 quality_select.select(quality)
 reduced_check.button_pressed = reduced_motion
 animate_modal(settings)

func close_settings() -> void:
 settings.hide()
 menu.show()
 animate_modal(menu)

func load_display() -> void:
 var default_mode := 2 if mac_trackpad and not mobile else 0
 var cfg := ConfigFile.new()
 cfg.load("user://display.cfg")
 # Old settings were saved before the Mac fullscreen default was introduced.
 window_mode = clampi(int(cfg.get_value("display","mode",default_mode)),0,2)
 if mac_trackpad and not cfg.has_section_key("display","mac_mode_confirmed"):
  window_mode = default_mode
 window_size_index = clampi(int(cfg.get_value("display","resolution",1)),0,DISPLAY_SIZES.size()-1)
 quality = clampi(int(cfg.get_value("display","quality",1)),0,1)
 reduced_motion = bool(cfg.get_value("display","reduced_motion",false))
 var args := OS.get_cmdline_args()
 if "--windowed" in args:
  window_mode = 0
 elif "--fullscreen" in args:
  window_mode = 2
 apply_display()

func persist_display() -> void:
 var cfg := ConfigFile.new()
 cfg.load("user://display.cfg")
 cfg.set_value("display","mode",window_mode)
 cfg.set_value("display","resolution",window_size_index)
 cfg.set_value("display","quality",quality)
 cfg.set_value("display","reduced_motion",reduced_motion)
 if mac_trackpad:
  cfg.set_value("display","mac_mode_confirmed",true)
 cfg.save("user://display.cfg")

func save_display() -> void:
 window_mode = mode_select.selected
 window_size_index = resolution_select.selected
 quality = quality_select.selected
 reduced_motion = reduced_check.button_pressed
 apply_display()
 persist_display()
 close_settings()

func embedded_run() -> bool:
 for arg in OS.get_cmdline_args():
  if arg == "--wid" or arg.begins_with("--wid="):
   return true
 return false

func apply_display() -> void:
 Engine.max_fps = 30 if quality == 0 else 60
 if mobile or DisplayServer.get_name() == "headless" or embedded_run():
  return
 var win := get_window()
 if window_mode == 2:
  win.mode = Window.MODE_FULLSCREEN
  return
 win.mode = Window.MODE_WINDOWED
 win.borderless = window_mode == 1
 var screen := DisplayServer.screen_get_usable_rect(win.current_screen)
 win.size = screen.size if window_mode == 1 else DISPLAY_SIZES[window_size_index].min(screen.size)
 win.position = screen.position+(screen.size-win.size)/2

func _input(e: InputEvent) -> void:
 if not e is InputEventKey or not e.pressed or e.echo or mobile or embedded_run():
  return
 if e.keycode == KEY_F11 or (mac_trackpad and e.keycode == KEY_F and e.ctrl_pressed and e.meta_pressed):
  window_mode = 0 if window_mode == 2 else 2
  apply_display()
  persist_display()
  if is_instance_valid(settings) and settings.visible:
   mode_select.select(window_mode)
   resolution_select.disabled = window_mode != 0
  get_viewport().set_input_as_handled()

func show_menu_page(page: String) -> void:
 if not page in ["home","solo","multi","lan","internet"] or running or host or joining or slot>=0:
  return
 menu_page = page
 note = ""
 refresh_menu()

func menu_go_back() -> void:
 show_menu_page("multi" if menu_page in ["lan","internet"] else "home")

func refresh_menu() -> void:
 if not is_instance_valid(roster):
  return
 var busy := host or joining or slot>=0
 var page := menu_page
 # Smoke launchers and other entry points can connect directly without a menu click.
 if busy and page not in ["lan","internet"]:
  page = "lan"
 var network := page in ["lan","internet"]
 var choosing := not running and (page=="solo" or network)
 var titles := {"home":"ВЫБЕРИТЕ РЕЖИМ","solo":"ОДИНОЧНАЯ ИГРА С БОТАМИ","multi":"МУЛЬТИПЛЕЕР","lan":"ЛОКАЛЬНАЯ СЕТЬ","internet":"ИНТЕРНЕТ ПО IP"}
 var hints := {
  "home":"Одиночный бой или сетевой матч до четырёх игроков.",
  "solo":"Выберите карту и фракцию. Остальные места займут боты.",
  "multi":"Одна сеть Wi-Fi или прямой вход по публичному адресу хоста.",
  "lan":"В одной сети введите локальный IP хоста. Пустые места займут боты.",
  "internet":"Введите публичный IP хоста и порт. Хосту нужен входящий доступ по UDP."
 }
 menu_subtitle.text = "МАТЧ" if running else titles[page]
 menu_home_row.visible = not running and page=="home"
 menu_network_row.visible = not running and page=="multi"
 map_row.visible = choosing
 entry_row.visible = choosing and not busy
 host_port_row.visible = not running and network and not busy
 address_row.visible = not running and network and not host
 ip_edit.placeholder_text = "Публичный IP хоста или IP:порт" if page=="internet" else "Локальный IP хоста или IP:порт"
 menu_back.visible = not running and page!="home" and not busy
 settings_btn.visible = running or not busy
 quit_btn.visible = running or page=="home"
 menu_settings_row.visible = menu_back.visible or settings_btn.visible or quit_btn.visible
 solo_btn.visible = page=="solo"
 host_btn.visible = network
 launch_btn.visible = host and not offline and not running
 resume_btn.visible = running
 reset_btn.visible = running or busy
 reset_btn.text = "Выйти из матча" if running else "Покинуть комнату"
 roster.visible = busy
 faction_choice.disabled = joining or running
 map_choice.disabled = busy
 host_btn.disabled = busy
 solo_btn.disabled = busy
 join_btn.disabled = busy
 ip_edit.editable = not busy
 var lines := PackedStringArray()
 for i in sim.active_factions:
  var entry := "Бот"
  for peer in seats:
   if seats[peer] == i:
    entry = "Вы" if i == slot else "Игрок"
  lines.append("%s: %s (%s)" % [faction_name(i),entry,"А" if sim.team_for(i)==0 else "Б"])
 roster.text = "    •    ".join(lines)
 roster.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
 status.text = hints[page] if note.is_empty() else note
 if running:
  status.text = "Матч завершён." if view.get("ended",false) else "Матч продолжается, пока меню открыто. Выход из матча вернёт в главное меню."

func local_ip() -> String:
 var addresses := PackedStringArray()
 for iface in IP.get_local_interfaces():
  var name := str(iface.get("name","")).to_lower()
  if name.begins_with("utun") or name.begins_with("tun") or name.begins_with("tap") or name.begins_with("wg") or name.begins_with("lo") or name.begins_with("awdl") or name.begins_with("llw"):
   continue
  for address in iface.get("addresses",[]):
   if address.is_valid_ip_address() and "." in address and not address.begins_with("127.") and not address.begins_with("169.254.") and address not in addresses:
    if name.begins_with("en") or name.begins_with("wl"):
     addresses.insert(0,address)
    else:
     addresses.append(address)
 return ", ".join(addresses) if addresses.size() else "адрес в настройках Wi-Fi"

func make_host(solo: bool) -> void:
 if host or joining:
  return
 var choice := clampi(map_choice.selected,0,Sim.MAP_IDS.size()-1)
 if not sim.configure_map(Sim.MAP_IDS[choice]):
  fail("Не удалось открыть выбранную карту.")
  return
 if not solo:
  listening_port = clampi(int(host_port_edit.value),1,65535) if is_instance_valid(host_port_edit) else PORT
  var link := ENetMultiplayerPeer.new()
  var err := link.create_server(listening_port,sim.active_factions.size()-1)
  if err != OK:
   fail("Не удалось открыть UDP %s: %s" % [listening_port,error_string(err)])
   return
  multiplayer.multiplayer_peer = link
 host = true
 offline = solo
 slot = 0
 seats = {1:0}
 faction_claims = {0:clampi(faction_choice.selected,0,3)}
 rebuild_factions()
 note = "Локальный IP: %s   •   UDP %d. Для Интернета нужен доступный снаружи адрес." % [local_ip(),listening_port]
 refresh_menu()
 if solo:
  begin()

func join_game() -> void:
 if joining or host or ip_edit.text.strip_edges().is_empty():
  return
 var endpoint := NetAddress.endpoint(ip_edit.text,PORT)
 if endpoint.is_empty():
  note = "Введите IP или IP:порт. Для IPv6 с портом используйте [адрес]:порт."
  refresh_menu()
  return
 var link := ENetMultiplayerPeer.new()
 var err := link.create_client(endpoint.host,endpoint.port)
 if err != OK:
  fail("Адрес недоступен: "+error_string(err))
  return
 multiplayer.multiplayer_peer = link
 joining = true
 join_elapsed = 0.0
 ip_edit.release_focus()
 note = "Подключение к %s · UDP %d…" % [endpoint.host,endpoint.port]
 refresh_menu()

func fail(reason: String) -> void:
 if multiplayer.multiplayer_peer != null:
  multiplayer.multiplayer_peer.close()
 multiplayer.multiplayer_peer = null
 host = false
 offline = false
 joining = false
 running = false
 slot = -1
 seq = 0
 last_seq = -1
 chunk_seq = -1
 chunks.clear()
 sim_acc = 0
 seats.clear()
 faction_claims.clear()
 factions.clear()
 loading = false
 edge_velocity = Vector2.ZERO
 loading_plate.hide()
 loading_backdrop.hide()
 if vision != null:
  vision.reset()
 rate.clear()
 control_groups.clear()
 selected.clear()
 reset_touch()
 view.clear()
 action = ""
 note = reason
 menu_music.set_menu_active(true)
 settings.hide()
 menu.show()
 animate_modal(menu)
 refresh_menu()

func on_connected() -> void:
 if not host:
  if joining and test_mode.is_empty():
   var prefs := ConfigFile.new()
   prefs.set_value("lan","last_ip",ip_edit.text.strip_edges())
   prefs.save("user://lan.cfg")
  hello.rpc_id(1,PROTO,faction_choice.selected)

func on_peer(_peer: int) -> void:
 pass # No seat until the client's protocol version is accepted.

func on_leave(peer: int) -> void:
 if host and seats.has(peer):
  var freed: int = seats[peer]
  seats.erase(peer)
  if not running:
   faction_claims.erase(freed)
   rebuild_factions()
  rate.erase(peer)
  publish_lobby()

@rpc("any_peer","call_remote","reliable",0)
func hello(version: int, preferred: int) -> void:
 if not host:
  return
 var peer := multiplayer.get_remote_sender_id()
 if peer <= 1 or seats.has(peer):
  return
 if version != PROTO:
  rejected.rpc_id(peer,"Версии прототипа не совпадают.")
  return
 var seat_order: Array = [3,1,2] if sim.map_id == "teams" else sim.active_factions
 for index in seat_order:
  if index != 0 and index not in seats.values():
   seats[peer] = index
   break
 if not seats.has(peer):
  rejected.rpc_id(peer,"Все места заняты.")
  return
 if not running:
  var picked: int = seats[peer]
  if not reserve_faction(picked,preferred):
   rebuild_factions()
   faction_claims[picked] = factions[picked]
   rebuild_factions()
 publish_lobby()
 if running:
  start_packet.rpc_id(peer,seq,player_view(seats[peer]))

@rpc("authority","call_remote","reliable",0)
func rejected(reason: String) -> void:
 fail(reason)

func can_send(peer: int) -> bool:
 if peer == 1 or offline or not multiplayer.multiplayer_peer is ENetMultiplayerPeer:
  return false
 var transport: ENetMultiplayerPeer = multiplayer.multiplayer_peer
 var endpoint := transport.get_peer(peer)
 return endpoint != null and endpoint.get_state() == ENetPacketPeer.STATE_CONNECTED

func publish_lobby() -> void:
 if host and not offline:
  for peer in seats:
   if can_send(peer):
    lobby_packet.rpc_id(peer,seats[peer],seats,sim.map_id,factions)
 refresh_menu()

@rpc("authority","call_remote","reliable",0)
func lobby_packet(my_slot: int, all_seats: Dictionary, id: String, all_factions: Dictionary) -> void:
 if sim.map_id != id and not sim.configure_map(id):
  fail("Версия карты не совпадает.")
  return
 map_choice.select(Sim.MAP_IDS.find(id))
 slot = my_slot
 seats = all_seats
 factions = all_factions
 faction_choice.select(int(factions.get(slot,slot)))
 joining = false
 if not running:
  note = "Вы играете за %s. Ждём запуска от хоста." % faction_name(slot)
 refresh_menu()

func begin() -> void:
 if not host or running:
  return
 if vision != null:
  vision.reset()
 sim.start()
 view = player_view(slot)
 enter_match()
 if not offline:
  for peer in seats:
   if can_send(peer):
    start_packet.rpc_id(peer,seq,player_view(seats[peer]))

@rpc("authority","call_remote","reliable",0)
func start_packet(stamp: int, state: Dictionary) -> void:
 if slot < 0:
  return
 var id: String = state.get("map_id","")
 if sim.map_id != id and not sim.configure_map(id):
  fail("Не удалось открыть карту хоста.")
  return
 if stamp >= last_seq:
  last_seq = stamp
  view = state
 enter_match()

func enter_match() -> void:
 if running:
  return
 running = true
 loading = true
 load_elapsed = 0.0
 loading_text.text = "Подготовка поля боя и позиций команд"
 loading_bar.value = 26
 loading_backdrop.show()
 loading_plate.show()
 hud_group = 0
 atlas.reset_camera()
 atlas.focus_start(slot)
 note = ""
 menu.hide()
 settings.hide()
 menu_music.set_menu_active(false)

func player_view(f: int) -> Dictionary:
 var state: Dictionary = vision.frame(sim,f) if vision != null else sim.replica()
 state.factions = factions.duplicate()
 return state

@rpc("authority","call_remote","unreliable",1)
func snapshot(stamp: int, size: int, total: int, index: int, part: PackedByteArray) -> void:
 if not running or stamp<=last_seq or stamp<chunk_seq-3 or size<=0 or size>MAX_STATE or total<1 or total>64 or index<0 or index>=total or part.is_empty() or part.size()>CHUNK:
  return
 chunk_seq = maxi(chunk_seq,stamp)
 for seq_key in chunks.keys():
  if int(seq_key)<chunk_seq-3:
   chunks.erase(seq_key)
 if not chunks.has(stamp):
  chunks[stamp] = {"size":size,"total":total,"parts":{}}
 var frame: Dictionary = chunks[stamp]
 if int(frame.size)!=size or int(frame.total)!=total:
  return
 frame.parts[index] = part
 if frame.parts.size()!=total:
  return
 var zipped := PackedByteArray()
 for i in range(total):
  zipped.append_array(frame.parts[i])
 var data := zipped.decompress(size,FileAccess.COMPRESSION_DEFLATE)
 chunks.erase(stamp)
 if data.size()!=size:
  return
 var state: Variant = bytes_to_var(data)
 if state is Dictionary:
  last_seq=stamp
  view=state
  for old in chunks.keys():
   if int(old)<=stamp:
    chunks.erase(old)

func broadcast_state() -> void:
 for peer in seats:
  if not can_send(peer):
   continue
  var raw := var_to_bytes(player_view(seats[peer]))
  if raw.size() > MAX_STATE:
   continue
  var zipped := raw.compress(FileAccess.COMPRESSION_DEFLATE)
  var count := ceili(float(zipped.size()) / CHUNK)
  for i in range(count):
   snapshot.rpc_id(peer,seq,raw.size(),count,i,zipped.slice(i*CHUNK,(i+1)*CHUNK))

@rpc("any_peer","call_remote","reliable",0)
func request(verb: String, where: Vector2i, kind: String, ids: Array) -> void:
 if not host or not running or offline or loading:
  return
 var peer := multiplayer.get_remote_sender_id()
 if not seats.has(peer) or ids.size() > 96 or verb.length() > 18 or kind.length() > 12:
  return
 var now := Time.get_ticks_msec()
 if now - int(rate.get(peer,-100)) < 45:
  return
 rate[peer] = now
 if verb in ["strike","capture_building"] and not _can_see_building(seats[peer],where):
  if can_send(peer):
   denied.rpc_id(peer,"Цель должна быть видна.")
  return
 var accepted: bool = sim.command(seats[peer],verb,where,kind,ids)
 if not accepted and can_send(peer):
  denied.rpc_id(peer,"Приказ отклонён: проверьте ресурсы, контроль сектора и тип объекта.")

@rpc("authority","call_remote","reliable",0)
func denied(reason: String) -> void:
 note = reason

func _can_see_building(f: int, where: Vector2i) -> bool:
 var snapshot := player_view(f)
 var visibility: PackedByteArray = snapshot.get("visibility",PackedByteArray())
 return sim.inside(where) and visibility.size()==sim.width*sim.height and visibility[sim.idx(where)]==2

func order(verb: String, where: Vector2i, kind: String, ids: Array) -> void:
 if slot < 0 or not running or loading:
  return
 note = ""
 if host:
  if (verb in ["strike","capture_building"] and not _can_see_building(slot,where)) or not sim.command(slot,verb,where,kind,ids):
   note = "Приказ отклонён: проверьте ресурсы, контроль сектора и тип объекта."
  else:
   view = player_view(slot)
 else:
  request.rpc_id(1,verb,where,kind,ids)

func _process(dt: float) -> void:
 if joining:
  join_elapsed += dt
  if join_elapsed > JOIN_DEADLINE:
   fail("Хост не ответил. Проверьте Wi-Fi IP и разрешение локальной сети в VPN.")
 refresh_loading(dt)
 camera_edge(dt)
 if running and host and not loading:
  sim_acc = minf(sim_acc+dt,0.5)
  var advanced := false
  while sim_acc >= FIXED:
   sim_acc -= FIXED
   var bots: Array = []
   for i in sim.active_factions:
    if i not in seats.values():
     bots.append(i)
   sim.tick(FIXED,bots)
   seq += 1
   view = player_view(slot)
   advanced = true
  if advanced and not offline and seats.size()>1:
   broadcast_state()
 if not test_mode.is_empty():
  smoke(dt)
 if running and not loading:
  combat_audio.update_match(view,true,atlas.camera_cell())
 else:
  combat_audio.update_match({},false,Vector2.ZERO)
 atlas.queue_redraw()

func select_rect(a: Vector2, b: Vector2) -> void:
 selected.clear()
 var size := (b-a).abs()
 if size.length() < 12:
  var nearest := 19.0
  for u in view.units:
   if u.f != slot:
    continue
   var d: float = atlas.unit_point(u).distance_to(b)
   if d < nearest:
    nearest = d
    selected = [u.id]
 else:
  var rectangle := Rect2(a,b-a).abs()
  for u in view.units:
   if u.f == slot and rectangle.has_point(atlas.unit_point(u)):
    selected.append(u.id)

func select_all() -> void:
 close_producer()
 selected.clear()
 for u in view.units:
  if u.f == slot:
   selected.append(u.id)

func selected_producer_data() -> Dictionary:
 if not running or slot<0 or not sim.inside(selected_producer):
  return {}
 for b in view.get("build",[]):
  if b.p==selected_producer and b.f==slot and b.hp>0 and PRODUCER_UNITS.has(b.kind):
   return b
 return {}

func close_producer() -> void:
 selected_producer=Vector2i(-1,-1)

func queue_production(kind: String) -> void:
 var producer := selected_producer_data()
 if producer.is_empty() or kind not in PRODUCER_UNITS.get(producer.kind,[]):
  return
 if producer.ready<1.0:
  note="Здание ещё строится."
  return
 if producer.get("queue",[]).size()>=Sim.PRODUCTION_LIMIT:
  note="Очередь производства заполнена."
  return
 if not atlas.affordable(kind):
  note="Не хватает ресурсов."
  return
 order("train",producer.p,kind,[])

func select_producer_at(screen: Vector2) -> bool:
 if not atlas.map_accept(screen):
  return false
 var exact: Vector2i = atlas.cell(screen)
 var best := INF
 var chosen := Vector2i(-1,-1)
 for b in view.get("build",[]):
  if b.f!=slot or b.hp<=0 or not PRODUCER_UNITS.has(b.kind):
   continue
  if b.p==exact:
   chosen=b.p
   break
  if not atlas.field3d.active:
   continue
  var q: Vector2 = atlas.field3d.project(Vector2(b.p)+Vector2(.5,.5),.40)
  var distance := q.distance_to(screen)
  if distance<best and distance<23.0:
   best=distance
   chosen=b.p
 if not sim.inside(chosen):
  return false
 selected_producer=chosen
 selected.clear()
 action=""
 note=""
 return true

func choose(i: int) -> void:
 if i >= 0 and i < KINDS.size():
  var k: String = KINDS[i]
  if k in Sim.TROOP:
   if not selected_producer_data().is_empty():
    queue_production(k)
   else:
    note="Выберите своё производственное здание."
   return
  close_producer()
  if k=="pulse" and not atlas.ultimate_ready():
   note = "Для удара нужен целый ядерный центр и запас ресурсов."
   return
  hud_group = 0 if i in HUD_GROUPS[0] else 1
  stop_wall_drag()
  action = "" if action == k else k
  note = ("Выберите клетку: "+LABELS[k]) if action != "" else ""
  if action in ["infantry","grenadier"]:
   note = "Для набора выберите свой город, штаб или готовую казарму."
  elif action=="wall":
   note = "Зажмите ЛКМ и протяните стену по клеткам. Отпустите, чтобы построить." if not mobile else "Проведите одним пальцем по клеткам, чтобы построить стену."

func wall_preview_cells() -> Array[Vector2i]:
 if not sim.inside(wall_start) or not sim.inside(wall_end):
  return []
 return Sim.wall_line_cells(wall_start,wall_end)

func stop_wall_drag() -> void:
 wall_start=Vector2i(-1,-1)
 wall_end=Vector2i(-1,-1)

func begin_wall_drag(p: Vector2i) -> void:
 if sim.inside(p):
  wall_start=p
  wall_end=p

func update_wall_drag(screen: Vector2) -> void:
 if sim.inside(wall_start) and atlas.map_accept(screen):
  var tile: Vector2i = atlas.cell(screen)
  if sim.inside(tile):
   wall_end=tile

func finish_wall_drag(screen: Vector2) -> void:
 update_wall_drag(screen)
 var from := wall_start
 var finish := wall_end
 stop_wall_drag()
 if sim.inside(from) and sim.inside(finish):
  order("wall_line",from,"wall",[finish.x,finish.y])

func _unhandled_input(e: InputEvent) -> void:
 if is_instance_valid(settings) and settings.visible:
  if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
   close_settings()
  return
 if not running or loading:
  return
 if mobile and (e is InputEventScreenTouch or e is InputEventScreenDrag):
  if not menu.visible:
   touch(e)
   get_viewport().set_input_as_handled()
  return
 if e is InputEventKey and e.pressed and not e.echo:
  if e.keycode == KEY_ESCAPE:
   toggle_pause()
   get_viewport().set_input_as_handled()
  elif not menu.visible:
   if e.keycode>=KEY_1 and e.keycode<=KEY_9 and (e.ctrl_pressed or e.meta_pressed or e.shift_pressed):
    group_key(int(e.keycode-KEY_0),e.ctrl_pressed or e.meta_pressed)
    get_viewport().set_input_as_handled()
   elif e.keycode == KEY_SPACE:
    select_all()
   elif e.keycode in [KEY_COMMA,KEY_PERIOD]:
    atlas.rotate_map(-1 if e.keycode == KEY_COMMA else 1)
   else:
    # Gameplay shortcuts stay on the same physical keys regardless of keyboard layout.
    var physical: int = e.physical_keycode if e.physical_keycode!=KEY_NONE else e.keycode
    if physical in HOT:
     choose(HOT.find(physical))
  return
 if menu.visible or (mobile and e.device == InputEvent.DEVICE_ID_EMULATION):
  return
 if e is InputEventMagnifyGesture or e is InputEventPanGesture:
  if handle_trackpad(e):
   get_viewport().set_input_as_handled()
  return
 if e is InputEventMouseMotion:
  update_wall_drag(e.position)
  if dragging_camera:
   atlas.pan(e.relative)
  return
 if not e is InputEventMouseButton:
  return
 var m: Vector2 = e.position
 var p: Vector2i = atlas.cell(m)
 if e.button_index == MOUSE_BUTTON_MIDDLE:
  dragging_camera = e.pressed and atlas.map_accept(m)
  return
 if e.pressed and atlas.map_accept(m) and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
  atlas.change_zoom(1.16 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 0.86,m)
  return
 if e.button_index == MOUSE_BUTTON_LEFT:
  if left_pan and not e.pressed:
   left_pan = false
   dragging_camera = false
   return
  if e.pressed:
   if mac_trackpad and e.ctrl_pressed and atlas.map_accept(m):
    issue_secondary(p,m,e.shift_pressed)
    return
   if mac_trackpad and e.alt_pressed and atlas.map_accept(m):
    left_pan = true
    dragging_camera = true
    drag_from = Vector2(-1,-1)
    return
   if ui_press(m):
    return
   if atlas.map_accept(m) and sim.inside(p):
    if action=="wall":
     begin_wall_drag(p)
    elif action != "":
     place_action(p)
    else:
     drag_from = m
  elif sim.inside(wall_start):
   finish_wall_drag(m)
  elif drag_from.x >= 0:
   var target := Vector2(m.x,minf(m.y,atlas.hud.position.y-1))
   if drag_from.distance_to(target)>10.0 or not select_producer_at(target):
    close_producer()
    select_rect(drag_from,target)
   drag_from = Vector2(-1,-1)
 elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed and atlas.map_accept(m):
  issue_secondary(p,m,e.shift_pressed)

func handle_trackpad(e: InputEvent) -> bool:
 if mobile or menu.visible or not running or not atlas.map_accept(e.position):
  return false
 if e is InputEventMagnifyGesture:
  if is_finite(e.factor) and e.factor > 0.0:
   atlas.change_zoom(clampf(e.factor,0.65,1.55),e.position)
  return true
 if e is InputEventPanGesture:
  if not e.delta.is_finite() or e.delta.length_squared() < 0.0001:
   return true
  if e.alt_pressed:
   var amount: float = e.delta.x if absf(e.delta.x) >= absf(e.delta.y) else e.delta.y
   atlas.rotate_map_smooth(clampf(-amount*0.045,-0.24,0.24))
  elif e.shift_pressed:
   atlas.change_zoom(exp(clampf(-e.delta.y*0.075,-0.23,0.23)),e.position)
  else:
   atlas.pan((-e.delta*36.0).limit_length(125.0))
  return true
 return false

func group_key(which: int, save: bool) -> void:
 close_producer()
 if save:
  if not selected.is_empty():
   control_groups[which] = selected.duplicate()
   note = "Группа %d сохранена" % which
 else:
  var live: Dictionary = {}
  for u in view.get("units",[]):
   if u.f==slot:
    live[int(u.id)] = true
  selected = control_groups.get(which,[]).filter(func(id):return live.has(int(id)))
  note = "Группа %d: %d" % [which,selected.size()]

func _target_building(p: Vector2i, screen: Vector2) -> Dictionary:
 var best := {}
 var distance := 22.0
 var objectives: Array = view.get("build",[])+view.get("sites",[]).filter(func(c):return c.get("is_capital",false) and not c.get("destroyed",false))
 for b in objectives:
  if sim.allied(b.f,slot) or float(b.get("hp",0.0))<=0.0 or atlas.visibility_at(b.p)!=2:
   continue
  if b.p==p:
   return b
  if screen.is_finite() and atlas.field3d.active:
   var at: Vector2 = atlas.field3d.project(Vector2(b.p)+Vector2(.5,.5),.40)
   var d := at.distance_to(screen)
   if d<distance:
    best = b
    distance = d
 return best

func issue_secondary(p: Vector2i, screen: Vector2 = Vector2.INF, request_capture: bool = false, touch_auto: bool = false) -> void:
 close_producer()
 stop_wall_drag()
 if action != "":
  action = ""
  note = ""
 elif sim.inside(p) and not selected.is_empty():
  var building := _target_building(p,screen)
  if building.is_empty():
   order("order",p,"",selected)
   return
  var foot_only := true
  var foot := false
  for u in view.get("units",[]):
   if u.f != slot or int(u.id) not in selected:
    continue
   if u.kind in ["infantry","grenadier"]:
    foot = true
   else:
    foot_only = false
  if building.get("is_capital",false) and request_capture:
   note = "Штаб нельзя захватить. ПКМ по штабу: атака."
   return
  var capture: bool = foot and not building.get("is_capital",false) and (request_capture or (touch_auto and foot_only)) and building.get("kind","")!="wall" and float(building.get("ready",0.0))>=1.0
  order("capture_building" if capture else "strike",building.p,"",selected)
  if note.is_empty():
   note = "Пехота: захват здания" if capture else "Атака по зданию"

func ui_press(m: Vector2) -> bool:
 var tab: int = atlas.group_at(m)
 if tab >= 0:
  close_producer()
  stop_wall_drag()
  hud_group = tab
  if action != "" and KINDS.find(action) not in HUD_GROUPS[tab]:
   action = ""
  note = ""
  return true
 if atlas.has_method("production_kind_at"):
  var offered: String = atlas.production_kind_at(m)
  if not offered.is_empty():
   queue_production(offered)
   return true
 var picked: int = atlas.button_at(m)
 if picked >= 0:
  choose(picked)
  return true
 var tool: int = atlas.touch_tool(m)
 if tool >= 0:
  match tool:
   0: select_all()
   1:
    box_mode = not box_mode
    action = ""
    if not mobile:
     note = "Зажмите ЛКМ и обведите отряды."
    else:
     note = "Обведите рамкой свои отряды."
   2: atlas.change_zoom(1.33,atlas.play_frame.get_center())
   3: atlas.change_zoom(0.75,atlas.play_frame.get_center())
   4:
    action = ""
    toggle_pause()
  return true
 if atlas.mini_at(m):
  atlas.jump_minimap(m)
  return true
 return false

func place_action(p: Vector2i) -> void:
 if not atlas.placement_valid(p,action):
  note = "Нельзя применить здесь: выберите подходящую клетку и проверьте ресурсы."
  return
 var verb := "build"
 if action == "pulse":
  verb = "pulse"
 order(verb,p,action,[])
 action = ""

func toggle_pause() -> void:
 stop_wall_drag()
 if not running:
  return
 if action != "" and not menu.visible:
  action = ""
  note = ""
  return
 reset_touch()
 menu.visible = not menu.visible
 refresh_menu()
 if menu.visible:
  animate_modal(menu)

func reset_touch() -> void:
 close_producer()
 stop_wall_drag()
 fingers.clear()
 touch_owner = -1
 touch_pan = false
 touch_cursor = Vector2(-1,-1)
 dragging_camera = false
 left_pan = false
 box_mode = false
 drag_from = Vector2(-1,-1)

func tap_map(m: Vector2) -> void:
 var p: Vector2i = atlas.cell(m)
 if not sim.inside(p):
  return
 if action != "":
  place_action(p)
  return
 if select_producer_at(m):
  return
 close_producer()
 var previous := selected.duplicate()
 select_rect(m,m)
 if not selected.is_empty():
  return
 selected = previous
 if not selected.is_empty():
  issue_secondary(p,m,false,true)

func touch(e: InputEvent) -> void:
 var m: Vector2 = e.position
 var id: int = e.index
 if e is InputEventScreenTouch:
  if e.pressed:
   if fingers.is_empty() and ui_press(m):
    return
   if not atlas.map_accept(m) and fingers.is_empty():
    return
   touch_cursor = m
   fingers[id] = m
   if fingers.size() == 1:
    touch_owner = id
    touch_start = m
    touch_pan = false
    if action=="wall":
     begin_wall_drag(atlas.cell(m))
    elif box_mode:
     drag_from = m
     atlas.drag_end = m
   elif fingers.size() == 2:
    stop_wall_drag()
    touch_pan = true
    drag_from = Vector2(-1,-1)
   return
  var tracked: bool = fingers.has(id)
  fingers.erase(id)
  if e.canceled:
   reset_touch()
   return
  if not tracked or id != touch_owner:
   return
  if not touch_pan and sim.inside(wall_start):
   finish_wall_drag(m)
  elif not touch_pan and atlas.map_accept(m):
   if box_mode and drag_from.x >= 0.0:
    select_rect(drag_from,m)
    box_mode = false
    note = ""
   else:
    tap_map(m)
  drag_from = Vector2(-1,-1)
  touch_owner = -1
  return
 if not fingers.has(id):
  return
 var from: Vector2 = fingers[id]
 fingers[id] = m
 touch_cursor = m
 if fingers.size() == 2:
  var other: Vector2 = fingers[fingers.keys()[1] if fingers.keys()[0] == id else fingers.keys()[0]]
  var old_distance := from.distance_to(other)
  var new_distance := m.distance_to(other)
  if old_distance > 12 and new_distance > 12:
   atlas.change_zoom(clampf(new_distance/old_distance,0.7,1.4),(from+other)/2.0)
   atlas.pan((m-from)*0.5)
 elif id == touch_owner:
  if sim.inside(wall_start):
   update_wall_drag(m)
  elif box_mode:
   atlas.drag_end = m
  elif touch_pan or touch_start.distance_to(m) > 15.0:
   touch_pan = true
   atlas.pan(m-from)

func smoke(dt: float) -> void:
 test_time += dt
 if test_mode == "mobilehost":
  if not running and seats.size() >= 2:
   print("SMOKE MOBILE_SEAT")
   begin()
  if running and not test_reported and sim.s.build.any(func(b): return b.f != 0 and b.kind == "market"):
   test_reported = true
   print("SMOKE MOBILE_REAL_COMMAND")
  if test_time > 95.0:
   get_tree().quit(0 if test_reported else 6)
  return
 if test_mode == "host":
  if not running and seats.size() == 4:
   print("SMOKE FOUR_SEATS")
   begin()
  if running and not test_reported and sim.s.build.size() >= 3 and sim.s.time > 2.0:
   if sim.s.build.filter(func(b): return b.kind == "market" and b.f != 0).size() == 3:
    print("SMOKE SERVER_ACCEPTED_THREE_CLIENT_COMMANDS")
    test_reported = true
  if running and not test_departed and seats.size() == 3 and test_reported:
   print("SMOKE DISCONNECT_BECOMES_BOT")
   test_departed = true
  if test_time > 19.0:
   get_tree().quit(0 if test_reported and test_departed else 3)
 elif test_mode == "late":
  if running and last_seq > 45 and view.time > 4.5:
   print("SMOKE LATE_JOIN_SYNC slot=",slot," seq=",last_seq)
   get_tree().quit(0)
  if test_time > 9.0:
   get_tree().quit(5)
 else:
  if running and not test_actions:
   test_actions = true
   var p: Vector2i = sim.capitals[slot] + Vector2i(-1,0)
   order("build",p,"market",[])
  if running and not test_reported and view.time > 3.2 and last_seq > 15:
   if view.build.any(func(b): return b.f == slot and b.kind == "market"):
    print("SMOKE CLIENT_SYNC slot=",slot," seq=",last_seq)
    test_reported = true
    if test_mode in ["client1","mobileguest"]:
     get_tree().quit(0)
  if test_time > 13.0:
   get_tree().quit(0 if test_reported else 4)
