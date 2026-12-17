extends Control

# Referência à caixa de diálogo instanciada
@onready var dialogue_box = $DialogueBox

# Referência direta do contêiner de botões
@onready var hotspots_container = $HotSpots

# Caminho da cena da Batalha de Cartas e da Tela de Dicas
@export_file("*.tscn") var card_battle_scene_path: String = "res://Main/Scenes/card_game.tscn"
@export_file("*.tscn") var tips_scene_path: String = "res://Main/Scenes/tips_screen.tscn"

# --- EFEITOS VISUAIS E SONOROS ---
@export_group("Destaque e Crescimento nos Hotspots")
## Escala que o destaque dá ao passar o mouse (sensação de "crescer")
@export var hover_grow_scale: Vector2 = Vector2(1.12, 1.12)
## Escala momentânea no instante do clique
@export var press_scale: Vector2 = Vector2(0.94, 0.94)
## Duração da animação suave em segundos
@export var anim_duration: float = 0.14
## Proporção do destaque intermediário (0.72 = meio-termo entre centro e hitbox total)
@export_range(0.45, 0.92, 0.02) var highlight_area_ratio: float = 0.72
## Cor interna suave do destaque (objeto ainda não clicado)
@export var highlight_fill_color: Color = Color(1.0, 0.95, 0.72, 0.24)
## Cor da borda suave do destaque (objeto ainda não clicado)
@export var highlight_border_color: Color = Color(1.0, 0.96, 0.80, 0.75)
## Cor interna do destaque após o objeto já ter sido clicado (azul claro esbranquiçado)
@export var visited_fill_color: Color = Color(0.76, 0.90, 1.0, 0.24)
## Cor da borda do destaque após o objeto já ter sido clicado (azul claro esbranquiçado)
@export var visited_border_color: Color = Color(0.84, 0.94, 1.0, 0.82)
## Som opcional ao passar o mouse
@export var hover_sound: AudioStream
## Som opcional ao clicar no objeto (se vazio, usa o clique gerado por código)
@export var click_sound: AudioStream
## Volume do som de clique nos objetos em dB
@export_range(-36.0, 6.0, 1.0) var object_click_volume_db: float = -6.0

@export_group("Exclamação no Mouse e Ícone de Chave")
## Fonte usada na exclamação junto ao mouse e no HUD
@export var ui_font: FontFile = preload("res://Assets/Fonts/Jersey10-Regular.ttf")
## Tamanho da exclamação ao lado do mouse
@export_range(24, 72, 2) var exclamation_font_size: int = 42
## Cor da exclamação ao lado do mouse
@export var exclamation_color: Color = Color(1.0, 0.96, 0.72, 1.0)
## Deslocamento da exclamação em relação ao cursor do mouse
@export var exclamation_offset: Vector2 = Vector2(18.0, -26.0)
## Textura opcional para o ícone da chave no canto da tela (se vazio, usa ícone gerado)
@export var key_icon_texture: Texture2D
## Som opcional ao coletar a chave (se vazio, usa o jingle RPG gerado por código)
@export var key_pickup_sound: AudioStream
## Volume do som de coleta da chave em dB
@export_range(-36.0, 6.0, 1.0) var key_pickup_volume_db: float = -5.0

@export_group("Efeito de Clique Global")
## Cor do pulso simples ao clicar em qualquer lugar da tela
@export var click_pulse_color: Color = Color(1.0, 0.96, 0.78, 0.9)

var is_intro_dialogue_finished: bool = false
var waiting_for_door_unlock_dialogue: bool = false
var waiting_for_door_battle: bool = false
var waiting_for_desk_key: bool = false
var was_dialogue_active: bool = false
var has_door_key: bool = false

# Trava de segurança para impedir cliques nos hotspots enquanto as dicas estão abertas
var is_tips_active: bool = false

var _hotspot_tweens: Dictionary = {}
var _hotspot_badges: Dictionary = {}
var _hotspot_styles: Dictionary = {}
var _visited_hotspots: Dictionary = {}
var _hovered_button: Button = null
var _sfx_player: AudioStreamPlayer
var _key_sfx_player: AudioStreamPlayer
var _click_fx_layer: CanvasLayer
var _hud_layer: CanvasLayer
var _exclamation_label: Label
var _key_hud_container: PanelContainer
var _generated_click_sound: AudioStreamWAV
var _generated_key_jingle: AudioStreamWAV

func _ready() -> void:
	_generated_click_sound = _create_procedural_click_wav()
	_generated_key_jingle = _create_rpg_item_jingle_wav()
	_setup_sfx_player()
	_setup_click_fx_layer()
	_setup_hud_and_exclamation()

	# Conecta dinamicamente todos os botões existentes em HotSpots
	for child in hotspots_container.get_children():
		if child is Button:
			_configure_hotspot_button(child)
			child.pressed.connect(_on_hotspot_pressed.bind(child.name))
			child.mouse_entered.connect(_on_hotspot_mouse_entered.bind(child))
			child.mouse_exited.connect(_on_hotspot_mouse_exited.bind(child))
			child.button_down.connect(_on_hotspot_button_down.bind(child))

	await get_tree().process_frame
	for child in hotspots_container.get_children():
		if child is Button:
			_update_badge_layout(child)

	# Instancia a tela de dicas de forma modular (apenas botão flutuante ?)
	spawn_tips_screen()

	# Dispara o diálogo da Sombra logo no início da cena do quarto
	trigger_intro_shadow()

func _input(event: InputEvent) -> void:
	# Efeito visual simples sempre que clicar com o botão esquerdo em qualquer lugar/momento
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_spawn_mouse_click_effect(get_global_mouse_position())

	if event is InputEventMouseMotion:
		_update_exclamation_state()

func _setup_hud_and_exclamation() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "RoomHUDLayer"
	_hud_layer.layer = 25
	add_child(_hud_layer)

	# Exclamação (!) bem evidente junto ao mouse em objetos ainda não clicados
	_exclamation_label = Label.new()
	_exclamation_label.name = "HoverExclamationLabel"
	_exclamation_label.text = "!"
	_exclamation_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_exclamation_label.visible = false
	_exclamation_label.z_index = 20
	if ui_font:
		_exclamation_label.add_theme_font_override("font", ui_font)
	_exclamation_label.add_theme_font_size_override("font_size", exclamation_font_size)
	_exclamation_label.add_theme_color_override("font_color", exclamation_color)
	_exclamation_label.add_theme_color_override("font_outline_color", Color(0.14, 0.12, 0.24, 1.0))
	_exclamation_label.add_theme_constant_override("outline_size", 6)
	_exclamation_label.add_theme_color_override("font_shadow_color", Color(0.08, 0.07, 0.14, 0.9))
	_exclamation_label.add_theme_constant_override("shadow_offset_x", 2)
	_exclamation_label.add_theme_constant_override("shadow_offset_y", 3)
	_hud_layer.add_child(_exclamation_label)

	# Indicador discreto da chave no canto superior esquerdo quando obtida
	_key_hud_container = PanelContainer.new()
	_key_hud_container.name = "KeyIndicatorHUD"
	_key_hud_container.position = Vector2(24.0, 24.0)
	_key_hud_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_key_hud_container.visible = false

	var hud_box := StyleBoxFlat.new()
	hud_box.bg_color = Color(0.11, 0.11, 0.19, 0.88)
	hud_box.border_color = Color(0.76, 0.90, 1.0, 0.85)
	hud_box.set_border_width_all(2)
	hud_box.set_corner_radius_all(6)
	_key_hud_container.add_theme_stylebox_override("panel", hud_box)

	var hbox := HBoxContainer.new()
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 8)

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)

	var icon_rect := TextureRect.new()
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_rect.custom_minimum_size = Vector2(24.0, 24.0)
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.texture = key_icon_texture if key_icon_texture != null else _create_key_icon_texture()

	var key_label := Label.new()
	key_label.text = "CHAVE"
	key_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ui_font:
		key_label.add_theme_font_override("font", ui_font)
	key_label.add_theme_font_size_override("font_size", 22)
	key_label.add_theme_color_override("font_color", Color(0.84, 0.94, 1.0, 1.0))
	key_label.add_theme_color_override("font_outline_color", Color(0.18, 0.17, 0.31, 1.0))
	key_label.add_theme_constant_override("outline_size", 3)

	hbox.add_child(icon_rect)
	hbox.add_child(key_label)
	margin.add_child(hbox)
	_key_hud_container.add_child(margin)
	_hud_layer.add_child(_key_hud_container)

func _create_key_icon_texture() -> ImageTexture:
	var w: int = 24
	var h: int = 24
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var gold := Color(1.0, 0.88, 0.45, 1.0)

	# Cabeça circular da chave à esquerda
	var cx: float = 7.0
	var cy: float = 12.0
	for y in range(h):
		for x in range(w):
			var dx: float = float(x) - cx
			var dy: float = float(y) - cy
			var dist: float = sqrt(dx * dx + dy * dy)
			if dist <= 5.2 and dist >= 2.2:
				img.set_pixel(x, y, gold)

	# Haste horizontal e dentes da chave à direita
	for x in range(12, 21):
		img.set_pixel(x, 12, gold)
		img.set_pixel(x, 13, gold)
	for y in range(14, 17):
		img.set_pixel(16, y, gold)
		img.set_pixel(19, y, gold)

	return ImageTexture.create_from_image(img)

func _collect_door_key() -> void:
	if has_door_key:
		return
	has_door_key = true

	# Restaura a porta ao estado original (amarelo + exclamação) indicando nova interação disponível
	var door_btn := hotspots_container.get_node_or_null("ObjetoPorta") as Button
	if door_btn:
		_reset_hotspot_to_unvisited(door_btn)

	if _key_sfx_player:
		_key_sfx_player.volume_db = key_pickup_volume_db
		_key_sfx_player.stream = key_pickup_sound if key_pickup_sound != null else _generated_key_jingle
		_key_sfx_player.play()

	if _key_hud_container:
		_key_hud_container.visible = true
		_key_hud_container.scale = Vector2(0.65, 0.65)
		_key_hud_container.pivot_offset = _key_hud_container.size * 0.5
		var t := create_tween()
		t.set_trans(Tween.TRANS_BACK)
		t.set_ease(Tween.EASE_OUT)
		t.tween_property(_key_hud_container, "scale", Vector2(1.05, 1.05), 0.18)
		t.tween_property(_key_hud_container, "scale", Vector2(1.0, 1.0), 0.10)

func _update_exclamation_state() -> void:
	if not _exclamation_label:
		return

	_exclamation_label.add_theme_font_size_override("font_size", exclamation_font_size)
	_exclamation_label.add_theme_color_override("font_color", exclamation_color)

	var should_show: bool = (
		_hovered_button != null
		and _can_interact_with_hotspots()
		and not _visited_hotspots.has(_hovered_button.name)
	)

	_exclamation_label.visible = should_show
	if should_show:
		_exclamation_label.position = get_global_mouse_position() + exclamation_offset

func _create_procedural_click_wav() -> AudioStreamWAV:
	var mix_rate: int = 22050
	var duration: float = 0.016
	var num_samples: int = int(mix_rate * duration)
	var pcm := PackedByteArray()
	pcm.resize(num_samples * 2)

	for i in range(num_samples):
		var t: float = float(i) / float(mix_rate)
		var env: float = exp(-t * 360.0)
		var freq: float = 420.0 + 1480.0 * exp(-t * 280.0)
		var snap: float = sin(TAU * 3400.0 * t) * exp(-t * 900.0) * 0.45
		var sample_val: float = clampf((sin(TAU * freq * t) * 0.75 + snap) * env, -1.0, 1.0)
		var sample_int: int = int(round(sample_val * 32767.0))
		pcm.encode_s16(i * 2, sample_int)

	var wav := AudioStreamWAV.new()
	wav.data = pcm
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return wav

func _create_rpg_item_jingle_wav() -> AudioStreamWAV:
	var mix_rate: int = 22050
	var total_dur: float = 0.50
	var num_samples: int = int(mix_rate * total_dur)
	var pcm := PackedByteArray()
	pcm.resize(num_samples * 2)

	# Arpejo clássico de coleta de item em RPG: Dó5 -> Mi5 -> Sol5 -> Dó6
	var notes: Array = [
		{"freq": 523.25, "start": 0.00, "dur": 0.09},
		{"freq": 659.25, "start": 0.08, "dur": 0.09},
		{"freq": 783.99, "start": 0.16, "dur": 0.09},
		{"freq": 1046.50, "start": 0.24, "dur": 0.24}
	]

	for i in range(num_samples):
		var t: float = float(i) / float(mix_rate)
		var val: float = 0.0
		for note_variant in notes:
			var note: Dictionary = note_variant
			var freq: float = float(note["freq"])
			var start_t: float = float(note["start"])
			var dur: float = float(note["dur"])
			if t >= start_t and t <= start_t + dur:
				var lt: float = t - start_t
				var attack: float = clampf(lt / 0.008, 0.0, 1.0)
				var release_window: float = 0.04
				var release: float = 1.0
				if dur > release_window and lt > (dur - release_window):
					release = clampf(1.0 - (lt - (dur - release_window)) / release_window, 0.0, 1.0)
				elif dur <= release_window:
					release = clampf(1.0 - (lt / maxf(0.001, dur)), 0.0, 1.0)
				var env: float = attack * release
				var tone: float = (
					0.65 * sin(TAU * freq * t)
					+ 0.25 * sin(TAU * freq * 2.0 * t)
					+ 0.10 * sin(TAU * freq * 3.0 * t)
				)
				val += tone * env * 0.45

		val = clampf(val, -1.0, 1.0)
		pcm.encode_s16(i * 2, int(round(val * 32767.0)))

	var wav := AudioStreamWAV.new()
	wav.data = pcm
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return wav

func _setup_sfx_player() -> void:
	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.name = "HotspotSFX"
	_sfx_player.volume_db = object_click_volume_db
	add_child(_sfx_player)

	_key_sfx_player = AudioStreamPlayer.new()
	_key_sfx_player.name = "KeyPickupSFX"
	_key_sfx_player.volume_db = key_pickup_volume_db
	add_child(_key_sfx_player)

func _setup_click_fx_layer() -> void:
	_click_fx_layer = CanvasLayer.new()
	_click_fx_layer.name = "ClickFeedbackLayer"
	_click_fx_layer.layer = 30
	add_child(_click_fx_layer)

func _configure_hotspot_button(btn: Button) -> void:
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var empty_style := StyleBoxEmpty.new()
	btn.add_theme_stylebox_override("normal", empty_style)
	btn.add_theme_stylebox_override("hover", empty_style)
	btn.add_theme_stylebox_override("pressed", empty_style)
	btn.add_theme_stylebox_override("focus", empty_style)

	# Elemento intermediário que cresce no hover sem cobrir a hitbox inteira nem virar fumaça
	var badge := Panel.new()
	badge.name = "_HighlightBadge"
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.modulate.a = 0.0

	var style := StyleBoxFlat.new()
	style.bg_color = highlight_fill_color
	style.border_color = highlight_border_color
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	style.shadow_color = Color(1.0, 0.95, 0.72, 0.25)
	style.shadow_size = 6
	badge.add_theme_stylebox_override("panel", style)

	btn.add_child(badge)
	_hotspot_badges[btn] = badge
	_hotspot_styles[btn] = style
	_update_badge_layout(btn)

	btn.resized.connect(func() -> void:
		_update_badge_layout(btn)
	)

func _mark_hotspot_visited(btn: Button) -> void:
	_visited_hotspots[btn.name] = true
	var style: StyleBoxFlat = _hotspot_styles.get(btn) as StyleBoxFlat
	if style:
		style.bg_color = visited_fill_color
		style.border_color = visited_border_color
		style.shadow_color = Color(0.76, 0.90, 1.0, 0.28)
	_update_exclamation_state()

func _reset_hotspot_to_unvisited(btn: Button) -> void:
	_visited_hotspots.erase(btn.name)
	var style: StyleBoxFlat = _hotspot_styles.get(btn) as StyleBoxFlat
	if style:
		style.bg_color = highlight_fill_color
		style.border_color = highlight_border_color
		style.shadow_color = Color(1.0, 0.95, 0.72, 0.25)
	_update_exclamation_state()

func _update_badge_layout(btn: Button) -> void:
	var badge: Panel = _hotspot_badges.get(btn) as Panel
	if not badge:
		return

	var badge_size := Vector2(
		maxf(28.0, btn.size.x * highlight_area_ratio),
		maxf(28.0, btn.size.y * highlight_area_ratio)
	)
	badge.size = badge_size
	badge.position = (btn.size - badge_size) * 0.5
	badge.pivot_offset = badge_size * 0.5

func _can_interact_with_hotspots() -> bool:
	if is_tips_active:
		return false
	if dialogue_box and dialogue_box.get_node("DialogueControl").visible:
		return false
	if not is_intro_dialogue_finished:
		return false
	return true

func _animate_hotspot(btn: Button, target_scale: Vector2, badge_alpha: float) -> void:
	var badge: Panel = _hotspot_badges.get(btn) as Panel
	if not badge:
		return

	if _hotspot_tweens.has(badge) and _hotspot_tweens[badge] is Tween:
		var old_tween: Tween = _hotspot_tweens[badge]
		if old_tween.is_valid():
			old_tween.kill()

	var tween := create_tween()
	tween.set_parallel(true)
	tween.set_trans(Tween.TRANS_BACK if target_scale > Vector2.ONE else Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_OUT)
	tween.tween_property(badge, "scale", target_scale, anim_duration)
	tween.tween_property(badge, "modulate:a", badge_alpha, anim_duration)
	_hotspot_tweens[badge] = tween

func _spawn_mouse_click_effect(pos: Vector2) -> void:
	if not _click_fx_layer:
		return

	var ring := Panel.new()
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var start_size := Vector2(14.0, 14.0)
	ring.size = start_size
	ring.position = pos - start_size * 0.5
	ring.pivot_offset = start_size * 0.5

	var ring_style := StyleBoxFlat.new()
	ring_style.bg_color = Color(click_pulse_color.r, click_pulse_color.g, click_pulse_color.b, 0.25)
	ring_style.border_color = click_pulse_color
	ring_style.set_border_width_all(2)
	ring_style.set_corner_radius_all(99)
	ring.add_theme_stylebox_override("panel", ring_style)

	_click_fx_layer.add_child(ring)

	var fx_tween := create_tween()
	fx_tween.set_parallel(true)
	fx_tween.set_trans(Tween.TRANS_SINE)
	fx_tween.set_ease(Tween.EASE_OUT)
	fx_tween.tween_property(ring, "scale", Vector2(2.2, 2.2), 0.24)
	fx_tween.tween_property(ring, "modulate:a", 0.0, 0.24)
	fx_tween.chain().tween_callback(ring.queue_free)

func _on_hotspot_mouse_entered(btn: Button) -> void:
	_hovered_button = btn
	if not _can_interact_with_hotspots():
		btn.mouse_default_cursor_shape = Control.CURSOR_ARROW
		_update_exclamation_state()
		return
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_animate_hotspot(btn, hover_grow_scale, 1.0)
	_update_exclamation_state()
	if hover_sound and _sfx_player:
		_sfx_player.volume_db = object_click_volume_db
		_sfx_player.stream = hover_sound
		_sfx_player.play()

func _on_hotspot_mouse_exited(btn: Button) -> void:
	if _hovered_button == btn:
		_hovered_button = null
	_update_exclamation_state()
	_animate_hotspot(btn, Vector2.ONE, 0.0)

func _on_hotspot_button_down(btn: Button) -> void:
	if not _can_interact_with_hotspots():
		return
	_animate_hotspot(btn, press_scale, 1.0)
	if _sfx_player:
		_sfx_player.volume_db = object_click_volume_db
		_sfx_player.stream = click_sound if click_sound != null else _generated_click_sound
		_sfx_player.play()

func _process(_delta: float) -> void:
	_update_exclamation_state()

	if not dialogue_box:
		return

	var is_dialogue_visible = dialogue_box.get_node("DialogueControl").visible

	if is_dialogue_visible:
		was_dialogue_active = true
	elif was_dialogue_active and not is_dialogue_visible:
		was_dialogue_active = false

		# Se a introdução da Sombra terminou, libera o jogador
		if not is_intro_dialogue_finished:
			is_intro_dialogue_finished = true
			print("Diálogo inicial da Sombra finalizado. Jogador livre.")

		# Se o diálogo da escrivaninha terminou, concede a chave e toca o jingle
		elif waiting_for_desk_key:
			waiting_for_desk_key = false
			_collect_door_key()

		# Se o diálogo prévio de destrancar com a chave terminou, toca o diálogo da porta (OBJ_PORTA_01)
		elif waiting_for_door_unlock_dialogue:
			waiting_for_door_unlock_dialogue = false
			trigger_door_encounter()

		# Se o diálogo da porta (OBJ_PORTA_01) terminou, muda para o card game
		elif waiting_for_door_battle:
			waiting_for_door_battle = false
			start_card_battle()

func spawn_tips_screen() -> void:
	if ResourceLoader.exists(tips_scene_path):
		var tips_instance = load(tips_scene_path).instantiate()
		if tips_instance.has_signal("tips_toggled"):
			tips_instance.tips_toggled.connect(_on_tips_toggled)
		add_child(tips_instance)
	else:
		printerr("Cena de dicas não encontrada em: ", tips_scene_path)

func _on_tips_toggled(is_open: bool) -> void:
	is_tips_active = is_open
	_update_exclamation_state()

## Manipulador central de cliques dos hotspots
func _on_hotspot_pressed(button_name: String) -> void:
	if not _can_interact_with_hotspots():
		return

	var pressed_btn := hotspots_container.get_node_or_null(button_name) as Button
	if pressed_btn:
		_mark_hotspot_visited(pressed_btn)
		_animate_hotspot(pressed_btn, hover_grow_scale, 1.0)

	match button_name:
		"ObjetoEspelho":
			play_dialogue_prefix("OBJ_ESPELHO")
		"ObjetoCama":
			play_dialogue_prefix("OBJ_CAMA")
		"ObjetoEscrivaninha":
			if not has_door_key:
				waiting_for_desk_key = true
			play_dialogue_prefix("OBJ_ESCRIVANINHA")
		"ObjetoGuardaRoupa":
			play_dialogue_prefix("OBJ_GUARDAROUPA")
		"ObjetoPorta":
			if has_door_key:
				trigger_door_with_key_sequence()
			else:
				waiting_for_door_unlock_dialogue = false
				waiting_for_door_battle = false
				play_dialogue_prefix("OBJ_PORTA_CHAVE")
		"ObjetoJanela":
			play_dialogue_prefix("OBJ_JANELA")
		"ObjetoQuadro":
			play_dialogue_prefix("OBJ_QUADRO")

## Dispara o diálogo inicial da Sombra ao entrar no quarto
func trigger_intro_shadow() -> void:
	if dialogue_box:
		var prefixo: String = "NOITE2_SOMBRA" if Global.noite == 2 else "Sombra"
		dialogue_box.start_dialogue_filtered(prefixo, "res://Assets/Dialogues/Dialogues.csv")

## Primeiro toca o diálogo de usar a chave; ao fechar, toca OBJ_PORTA_01
func trigger_door_with_key_sequence() -> void:
	print("Usando a chave na porta...")
	if dialogue_box:
		waiting_for_door_unlock_dialogue = true
		waiting_for_door_battle = false
		dialogue_box.start_dialogue_filtered("OBJ_PORTA_DESTRANCAR", "res://Assets/Dialogues/Dialogues.csv")

## Dispara o diálogo original da porta (OBJ_PORTA_01) que antecede o card game
func trigger_door_encounter() -> void:
	print("Interagindo com a porta...")
	if dialogue_box:
		dialogue_box.start_dialogue_filtered("OBJ_PORTA_01", "res://Assets/Dialogues/Dialogues.csv")
		waiting_for_door_battle = true

func play_dialogue_prefix(prefix: String) -> void:
	if dialogue_box:
		dialogue_box.start_dialogue_filtered(prefix, "res://Assets/Dialogues/Dialogues.csv")

func start_card_battle() -> void:
	if ResourceLoader.exists(card_battle_scene_path):
		get_tree().change_scene_to_file(card_battle_scene_path)
	else:
		printerr("Cena de combate de cartas não encontrada em: ", card_battle_scene_path)
