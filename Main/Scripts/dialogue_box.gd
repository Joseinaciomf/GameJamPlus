extends CanvasLayer

@onready var name_label: RichTextLabel = $DialogueControl/NameBox/MarginContainer/NameLabel
@onready var text_label: RichTextLabel = $DialogueControl/MainBox/MarginContainer/HBoxContainer/TextLabel
@onready var dialogue_control: Control = $DialogueControl
@onready var portrait: TextureRect = get_node_or_null("Portrait") as TextureRect
@onready var next_indicator: Label = find_child("NextIndicator", true, false) as Label
@onready var skip_button: BaseButton = find_child("SkipButton", true, false) as BaseButton

const DIALOGUE_NEXT_SOUND: AudioStream = preload("res://Sons/SoundSelectButton.wav")
const SOMBRA_PORTRAIT_PATH: String = "res://Assets/Portraits/Sombra.png"

@export_range(-40.0, 6.0, 1.0) var dialogue_sound_volume_db: float = -12.0
@export var text_speed: float = 0.03
@export var dialogue_layer: int = 20

@export_group("Som de Máquina de Escrever")
## Ativa ou desativa o som de tecla durante a escrita do diálogo
@export var typewriter_sound_enabled: bool = true
## Volume do som de máquina de escrever em dB
@export_range(-40.0, 6.0, 1.0) var typewriter_volume_db: float = -11.0
## A cada quantos caracteres revelados toca uma tecla (1 = todo caractere, 2 = ritmo bem marcado)
@export_range(1, 6, 1) var typewriter_step_chars: int = 2
## Variação sutil de pitch para cada batida de tecla
@export_range(0.0, 0.25, 0.01) var pitch_variation: float = 0.09

var current_sequence: Array = []
var text_database: Dictionary = {}
var current_index: int = 0
var is_typing: bool = false
var tween: Tween
var indicator_tween: Tween
var _dialogue_sound_player: AudioStreamPlayer
var _typewriter_players: Array[AudioStreamPlayer] = []
var _typewriter_pool_index: int = 0
var _generated_typewriter_sound: AudioStreamWAV
var _last_sound_char_bucket: int = -1

func _ready() -> void:
	layer = dialogue_layer
	visible = true

	_dialogue_sound_player = AudioStreamPlayer.new()
	_dialogue_sound_player.name = "DialogueNextSFX"
	_dialogue_sound_player.stream = DIALOGUE_NEXT_SOUND
	_dialogue_sound_player.volume_db = dialogue_sound_volume_db
	add_child(_dialogue_sound_player)

	_generated_typewriter_sound = _create_typewriter_key_wav()
	for i in range(3):
		var p := AudioStreamPlayer.new()
		p.name = "TypewriterSFX_%d" % i
		p.stream = _generated_typewriter_sound
		p.volume_db = typewriter_volume_db
		add_child(p)
		_typewriter_players.append(p)

	if skip_button and not skip_button.pressed.is_connected(_on_skip_button_pressed):
		skip_button.pressed.connect(_on_skip_button_pressed)

	dialogue_control.hide()
	if portrait:
		portrait.hide()
	if next_indicator:
		next_indicator.hide()

func _process(_delta: float) -> void:
	if not is_typing or not typewriter_sound_enabled or not dialogue_control.visible:
		_stop_typewriter_sound()
		return

	var visible_chars: int = max(0, text_label.visible_characters)
	if visible_chars <= 0:
		return

	var step: int = max(1, typewriter_step_chars)
	var bucket: int = int(visible_chars / step)
	if bucket != _last_sound_char_bucket:
		_last_sound_char_bucket = bucket
		_play_typewriter_key_sound()

func _create_typewriter_key_wav() -> AudioStreamWAV:
	var mix_rate: int = 22050
	var duration: float = 0.038
	var num_samples: int = int(mix_rate * duration)
	var pcm := PackedByteArray()
	pcm.resize(num_samples * 2)

	var rng := RandomNumberGenerator.new()
	rng.seed = 1978

	# Filtro passa-alta simples para o ruído seco da batida
	var prev_noise: float = 0.0
	var prev_raw: float = 0.0

	for i in range(num_samples):
		var t: float = float(i) / float(mix_rate)

		# Ruído branco curto com filtro passa-alta (estalo seco de impacto mecânico)
		var raw_noise: float = rng.randf_range(-1.0, 1.0)
		var hp_noise: float = 0.82 * (prev_noise + raw_noise - prev_raw)
		prev_raw = raw_noise
		prev_noise = hp_noise

		# 1) Impacto principal da tecla no rolo (0 ms -> ~9 ms)
		var strike_env: float = exp(-t * 520.0)
		var strike_metal: float = 0.55 * sin(TAU * 2750.0 * t) + 0.35 * sin(TAU * 3650.0 * t)
		var strike_thud: float = 0.65 * sin(TAU * 920.0 * exp(-t * 140.0) * t)
		var strike_part: float = (strike_env * (strike_metal + strike_thud)) + (exp(-t * 780.0) * hp_noise * 0.75)

		# 2) Retorno da tecla / engate do escapamento (~16 ms -> ~36 ms)
		var dt2: float = maxf(0.0, t - 0.016)
		var active2: float = 1.0 if t >= 0.016 else 0.0
		var return_env: float = active2 * exp(-dt2 * 240.0)
		var return_clack: float = return_env * (
			0.75 * sin(TAU * 610.0 * dt2)
			+ 0.35 * sin(TAU * 1840.0 * dt2)
			+ exp(-dt2 * 650.0) * hp_noise * 0.45
		)

		var sample_val: float = clampf((strike_part * 0.78 + return_clack * 0.65), -1.0, 1.0)
		pcm.encode_s16(i * 2, int(round(sample_val * 32767.0)))

	var wav := AudioStreamWAV.new()
	wav.data = pcm
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return wav

func _play_typewriter_key_sound() -> void:
	if _typewriter_players.is_empty() or not _generated_typewriter_sound:
		return
	var player: AudioStreamPlayer = _typewriter_players[_typewriter_pool_index]
	_typewriter_pool_index = (_typewriter_pool_index + 1) % _typewriter_players.size()
	player.volume_db = typewriter_volume_db
	player.pitch_scale = randf_range(1.0 - pitch_variation, 1.0 + pitch_variation)
	player.stream = _generated_typewriter_sound
	player.play()

func _stop_typewriter_sound() -> void:
	_last_sound_char_bucket = -1
	for player in _typewriter_players:
		if player and player.playing:
			player.stop()

func _on_skip_button_pressed() -> void:
	if not dialogue_control.visible:
		return
	_stop_typewriter_sound()
	if _dialogue_sound_player:
		_dialogue_sound_player.play()
	skip_current_dialogue()

## Pula toda a sequência de diálogos atual e libera o fluxo imediatamente
func skip_current_dialogue() -> void:
	_stop_typewriter_sound()
	current_sequence.clear()
	current_index = 0
	finish_dialogue()

func _input(event: InputEvent) -> void:
	if not dialogue_control.visible:
		return
	if skip_button and skip_button.is_hovered():
		return
	var is_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var is_space: bool = event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_select")
	if is_click or is_space:
		get_viewport().set_input_as_handled()
		if is_typing:
			finish_typing_instantly()
		else:
			_stop_typewriter_sound()
			_dialogue_sound_player.play()
			advance_dialogue()

func start_dialogue_filtered(prefix: String, csv_path: String) -> void:
	_stop_typewriter_sound()
	stop_indicator_animation()
	if tween and tween.is_running():
		tween.kill()
	is_typing = false
	text_database = load_csv_data(csv_path)
	var full_sequence: Array = load_json_data("res://Assets/Dialogues/dialogues.json")
	current_sequence.clear()
	for entry in full_sequence:
		if entry is Dictionary and str(entry.get("id", "")).begins_with(prefix):
			current_sequence.append(entry)
	current_index = 0
	print("[DIALOGO] Prefixo=", prefix, " | entradas JSON=", current_sequence.size(), " | entradas CSV=", text_database.size())
	if current_sequence.is_empty():
		push_warning("Nenhum diálogo encontrado: " + prefix)
		finish_dialogue()
		return
	if not _seek_valid_line():
		push_error("Nenhum ID do diálogo '" + prefix + "' está presente no CSV.")
		finish_dialogue()
		return
	visible = true
	dialogue_control.show()
	dialogue_control.modulate.a = 1.0
	print("[DIALOGO] Caixa exibida. DialogueControl visible=", dialogue_control.is_visible_in_tree(), " layer=", layer)
	display_current_line()

func _seek_valid_line() -> bool:
	while current_index < current_sequence.size():
		var id: String = str(current_sequence[current_index].get("id", ""))
		if text_database.has(id):
			return true
		push_warning("ID não encontrado no CSV: " + id)
		current_index += 1
	return false

func load_csv_data(file_path: String) -> Dictionary:
	var db: Dictionary = {}
	var file: FileAccess = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		push_error("Não foi possível abrir CSV: " + file_path)
		return db
	var is_header: bool = true
	while not file.eof_reached():
		var columns: PackedStringArray = file.get_csv_line()
		if is_header:
			is_header = false
			continue
		if columns.size() >= 3:
			var id: String = columns[0].strip_edges().trim_prefix("\ufeff")
			if id.is_empty():
				continue
			db[id] = {"name": columns[1].strip_edges(), "text": columns[2].strip_edges()}
	return db

func load_json_data(file_path: String) -> Array:
	var file: FileAccess = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		push_error("Não foi possível abrir JSON: " + file_path)
		return []
	var json: JSON = JSON.new()
	if json.parse(file.get_as_text()) != OK:
		push_error("Erro ao ler JSON: " + json.get_error_message())
		return []
	if json.data is Array:
		return json.data
	push_error("JSON precisa conter uma lista: " + file_path)
	return []

func display_current_line() -> void:
	_stop_typewriter_sound()
	stop_indicator_animation()
	if not _seek_valid_line():
		finish_dialogue()
		return
	var entry: Dictionary = current_sequence[current_index]
	var id: String = str(entry.get("id", ""))
	var portrait_path: String = str(entry.get("portrait", ""))
	var char_name: String = str(text_database[id]["name"])
	name_label.text = char_name
	var line_text: String = str(text_database[id]["text"])

	if char_name == "Sombra":
		portrait_path = SOMBRA_PORTRAIT_PATH

	if portrait:
		if not portrait_path.is_empty() and ResourceLoader.exists(portrait_path):
			portrait.texture = load(portrait_path)
			portrait.show()
		else:
			portrait.hide()
	text_label.text = line_text
	text_label.visible_characters = 0
	_last_sound_char_bucket = -1
	is_typing = true
	if tween:
		tween.kill()
	tween = create_tween()
	var total_time: float = maxf(0.01, text_label.get_total_character_count() * text_speed)
	tween.tween_property(text_label, "visible_characters", text_label.get_total_character_count(), total_time)
	tween.finished.connect(_on_typing_finished)
	print("[DIALOGO] Mostrando ID=", id, " | caixa visível=", dialogue_control.is_visible_in_tree())

func _on_typing_finished() -> void:
	is_typing = false
	_stop_typewriter_sound()
	start_indicator_animation()

func finish_typing_instantly() -> void:
	if tween:
		tween.kill()
	text_label.visible_characters = -1
	is_typing = false
	_stop_typewriter_sound()
	_on_typing_finished()

func advance_dialogue() -> void:
	_stop_typewriter_sound()
	current_index += 1
	if current_index < current_sequence.size():
		display_current_line()
	else:
		finish_dialogue()

func finish_dialogue() -> void:
	_stop_typewriter_sound()
	stop_indicator_animation()
	if tween and tween.is_running():
		tween.kill()
	is_typing = false
	dialogue_control.hide()
	if portrait:
		portrait.hide()

func start_indicator_animation() -> void:
	if not next_indicator:
		return
	next_indicator.show()
	if indicator_tween:
		indicator_tween.kill()
	indicator_tween = create_tween().set_loops()
	indicator_tween.tween_property(next_indicator, "position:y", 5.0, 0.4).as_relative().set_trans(Tween.TRANS_SINE)
	indicator_tween.tween_property(next_indicator, "position:y", -5.0, 0.4).as_relative().set_trans(Tween.TRANS_SINE)

func stop_indicator_animation() -> void:
	if indicator_tween:
		indicator_tween.kill()
	if next_indicator:
		next_indicator.hide()
