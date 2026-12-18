class_name TutorialPage
extends Resource
## Uma página do tutorial: um texto (aceita BBCode) e uma imagem opcional.
## Se "imagem" ficar vazia, o texto ocupa a janela inteira.

@export_multiline var texto: String = ""
@export var imagem: Texture2D
