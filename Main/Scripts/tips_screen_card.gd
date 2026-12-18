extends Control
## Tutorial paginado com botão de abrir (BtnAbrirDicas).
## As páginas ficam na propriedade "Paginas" do Inspector (nó raiz desta cena).

signal tutorial_aberto
signal tutorial_fechado

## Cada item é um TutorialPage (texto + imagem opcional).
@export var paginas: Array[TutorialPage] = []
## Faz o botão de interrogação pulsar até a pessoa abrir o tutorial pela 1ª vez.
@export var destacar_botao: bool = true

@onready var _fundo: ColorRect = %Fundo
@onready var _janela: CenterContainer = %Janela
@onready var _texto: RichTextLabel = %TextLabel
@onready var _imagem: TextureRect = %ImagemPagina
@onready var _contador: Label = %ContadorLabel
@onready var _btn_voltar: Button = %BtnVoltar
@onready var _btn_proximo: Button = %BtnProximo
@onready var _btn_fechar: Button = %BtnFechar
@onready var _btn_abrir: TextureButton = %BtnAbrirDicas

var _indice: int = 0
var _tween_destaque: Tween


func _ready() -> void:
	_btn_abrir.pressed.connect(abrir)
	_btn_fechar.pressed.connect(fechar)
	_btn_voltar.pressed.connect(_mudar_pagina.bind(-1))
	_btn_proximo.pressed.connect(_mudar_pagina.bind(1))
	_btn_abrir.resized.connect(_centralizar_pivot)
	_centralizar_pivot()

	_definir_aberto(false)
	if destacar_botao:
		_iniciar_destaque()


func _unhandled_input(event: InputEvent) -> void:
	if esta_aberto() and event.is_action_pressed("ui_cancel"):
		fechar()
		get_viewport().set_input_as_handled()


# --- API pública -------------------------------------------------------------

func abrir() -> void:
	_indice = 0  # apague esta linha se quiser reabrir na última página vista
	_mostrar_pagina()
	_parar_destaque()
	_definir_aberto(true)
	tutorial_aberto.emit()


func fechar() -> void:
	_definir_aberto(false)
	tutorial_fechado.emit()


func esta_aberto() -> bool:
	return _janela.visible


# --- Páginas -----------------------------------------------------------------

func _mudar_pagina(passo: int) -> void:
	_indice = clampi(_indice + passo, 0, maxi(paginas.size() - 1, 0))
	_mostrar_pagina()


func _mostrar_pagina() -> void:
	var total := paginas.size()
	var pagina: TutorialPage = null
	if total > 0:
		pagina = paginas[_indice]

	var textura: Texture2D = pagina.imagem if pagina else null
	_texto.text = pagina.texto if pagina else ""
	_imagem.texture = textura
	_imagem.visible = textura != null

	_contador.text = "%d/%d" % [_indice + 1, maxi(total, 1)]
	_btn_voltar.visible = _indice > 0
	_btn_proximo.visible = _indice < total - 1


func _definir_aberto(aberto: bool) -> void:
	_fundo.visible = aberto
	_janela.visible = aberto
	_btn_abrir.visible = not aberto


# --- Destaque do botão de interrogação -----------------------------------------

func _centralizar_pivot() -> void:
	_btn_abrir.pivot_offset = _btn_abrir.size / 2.0


func _iniciar_destaque() -> void:
	_tween_destaque = create_tween().set_loops()
	_tween_destaque.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween_destaque.tween_property(_btn_abrir, "scale", Vector2(1.2, 1.2), 0.5)
	_tween_destaque.tween_property(_btn_abrir, "scale", Vector2.ONE, 0.5)


func _parar_destaque() -> void:
	if _tween_destaque and _tween_destaque.is_valid():
		_tween_destaque.kill()
	_btn_abrir.scale = Vector2.ONE
