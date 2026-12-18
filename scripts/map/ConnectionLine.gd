# ConnectionLine.gd
# Tento skript patří ke scéně ConnectionLine.tscn (kořenový uzel Line2D).
# Stará se o dynamické vykreslování čáry mezi dvěma uzly.
extends Line2D

var node_from: Node2D
var node_to: Node2D

# Funkce pro nastavení počátečního a koncového uzlu čáry.
func setup(from: Node2D, to: Node2D):
	node_from = from
	node_to = to
	
	# Základní nastavení vzhledu čáry.
	width = 4.0
	default_color = Color(0.86, 0.78, 0.6, 0.6)
	antialiased = true
	texture = _dash_texture()
	texture_mode = Line2D.LINE_TEXTURE_TILE
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	begin_cap_mode = Line2D.LINE_CAP_ROUND
	end_cap_mode = Line2D.LINE_CAP_ROUND

# _process se volá každý snímek. Aktualizuje pozici čáry.
func _process(_delta):
	# Zkontroluje, zda jsou oba uzly stále platné (nebyly smazány).
	if is_instance_valid(node_from) and is_instance_valid(node_to):
		# Vymaže staré body a nastaví nové.
		clear_points()
		
		# Klíčový krok: Převod globálních pozic uzlů do lokálního prostoru Line2D.
		# To je nutné, aby se čára správně vykreslila bez ohledu na to, kde
		# v hierarchii scény se nachází.
		## stop short of the node icons so dashes don't run under them
		var a := node_from.global_position
		var b := node_to.global_position
		var d := (b - a)
		var gap := minf(26.0, d.length() * 0.3)
		var n := d.normalized()
		add_point(to_local(a + n * gap))
		add_point(to_local(b - n * gap))


static var _dash_tex: Texture2D = null
static func _dash_texture() -> Texture2D:
	## Ink-dash path texture (tiles along the line).
	if _dash_tex == null:
		var img := Image.create(24, 8, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		for x in 13:
			for y in range(1, 7):
				var edge := (y == 1 or y == 6 or x == 0 or x == 12)
				img.set_pixel(x + 2, y, Color(1, 1, 1, 0.55 if edge else 1.0))
		_dash_tex = ImageTexture.create_from_image(img)
	return _dash_tex
