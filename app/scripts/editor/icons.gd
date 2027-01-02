class_name Icons
## Ícones da interface desenhados em vetor e gerados dentro do app.
## Não dependem de emoji nem de símbolos da fonte do sistema (que somem no iOS).

const DEFAULT_COLOR := Color("#d7dbe0")
const RED := Color("#ff6b6b")
const YELLOW := Color("#ffd166")
const BLUE := Color("#7fd1ff")

const _STROKE := 'fill="none" stroke="{c}" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"'
const SHAPES := {
	"menu": '<path d="M4 6h16M4 12h16M4 18h16" S/>',
	"plus": '<path d="M12 5v14M5 12h14" S/>',
	"close": '<path d="M6 6l12 12M18 6L6 18" S/>',
	"chevron": '<path d="M6 9l6 6 6-6" S/>',
	"arrow_left": '<path d="M20 12H5M11 5l-7 7 7 7" S/>',
	"arrow_right": '<path d="M4 12h15M13 5l7 7-7 7" S/>',
	"camera": '<rect x="2" y="7" width="13" height="10" rx="2" fill="{c}"/><path d="M16 11l6-3.5v9L16 13z" fill="{c}"/>',
	"record": '<circle cx="12" cy="12" r="7" fill="{c}"/>',
	"pin": '<path fill-rule="evenodd" d="M12 2a7 7 0 0 0-7 7c0 5 7 13 7 13s7-8 7-13a7 7 0 0 0-7-7zm0 9.5a2.5 2.5 0 1 1 0-5 2.5 2.5 0 0 1 0 5z" fill="{c}"/>',
	"play": '<path d="M7 4l13 8-13 8z" fill="{c}"/>',
	"pause": '<rect x="6" y="4" width="4.5" height="16" rx="1" fill="{c}"/><rect x="13.5" y="4" width="4.5" height="16" rx="1" fill="{c}"/>',
	"key": '<path d="M12 3l9 9-9 9-9-9z" fill="{c}"/>',
	"prev_key": '<path d="M9 5v14l-8-7z" fill="{c}"/><path d="M17 6l6 6-6 6-6-6z" fill="{c}"/>',
	"next_key": '<path d="M7 6l6 6-6 6-6-6z" fill="{c}"/><path d="M15 5l8 7-8 7z" fill="{c}"/>',
	"light": '<circle cx="12" cy="9" r="6.5" fill="{c}"/><rect x="9" y="17" width="6" height="4.5" rx="1" fill="{c}"/>',
	"person": '<circle cx="12" cy="6" r="3.8" fill="{c}"/><path d="M5 21.5c0-5.5 3-8.5 7-8.5s7 3 7 8.5z" fill="{c}"/>',
	"box": '<path d="M12 2.5l8.5 4.7v9.6L12 21.5l-8.5-4.7V7.2zM3.5 7.2l8.5 4.8 8.5-4.8M12 12v9.5" S/>',
	"zoom_in": '<circle cx="10.5" cy="10.5" r="6.5" S/><path d="M15.5 15.5L21 21M7.8 10.5h5.4M10.5 7.8v5.4" S/>',
	"zoom_out": '<circle cx="10.5" cy="10.5" r="6.5" S/><path d="M15.5 15.5L21 21M7.8 10.5h5.4" S/>',
	"cut": '<circle cx="6" cy="6.5" r="2.8" S/><circle cx="6" cy="17.5" r="2.8" S/><path d="M8.3 8.2L20 18M8.3 15.8L20 6" S/>',
	"copy": '<rect x="9" y="9" width="11" height="11" rx="2" S/><path d="M15 9V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v7a2 2 0 0 0 2 2h3" S/>',
	"trash": '<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 11v6M14 11v6" S/>',
	"hand": '<path d="M12 3v18M3 12h18M12 3l-3 3M12 3l3 3M12 21l-3-3M12 21l3-3M3 12l3-3M3 12l3 3M21 12l-3-3M21 12l-3 3" S/>',
	"folder": '<path d="M3 7a2 2 0 0 1 2-2h4l2 2.5h8a2 2 0 0 1 2 2V18a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z" S/>',
	"caret_l": '<path d="M15 5l-7 7 7 7" S/>',
	"caret_r": '<path d="M9 5l7 7-7 7" S/>',
	"fit": '<path d="M4 5v14M20 5v14M8 12h8M10.5 9l-3 3 3 3M13.5 9l3 3-3 3" S/>',
	"undo": '<path d="M9 14L4 9l5-5" S/><path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11" S/>',
	"redo": '<path d="M15 14l5-5-5-5" S/><path d="M20 9H9.5a5.5 5.5 0 0 0 0 11H13" S/>',
	"history": '<path d="M3.5 12a8.5 8.5 0 1 0 2.6-6.1L3.5 8.5" S/><path d="M3.5 3.5v5h5" S/><path d="M12 7.5V12l3.5 2" S/>',
	"lock": '<rect x="5" y="11" width="14" height="10" rx="2" fill="{c}"/><path d="M8 11V8a4 4 0 0 1 8 0v3" S/>',
	"unlock": '<rect x="5" y="11" width="14" height="10" rx="2" S/><path d="M8 11V8a4 4 0 0 1 7.6-1.7" S/>',
	"eye": '<path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z" S/><circle cx="12" cy="12" r="3" fill="{c}"/>',
	"eye_off": '<path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z" S/><path d="M4 20.5L20 3.5" S/>',
	"target": '<circle cx="12" cy="12" r="3" S/><path d="M4 9V5a1 1 0 0 1 1-1h4M15 4h4a1 1 0 0 1 1 1v4M20 15v4a1 1 0 0 1-1 1h-4M9 20H5a1 1 0 0 1-1-1v-4" S/>',
	"note": '<path d="M4 5h16v11h-9l-5 4v-4H4z" S/><path d="M8 9h8M8 12.5h5" S/>',
	"script": '<path d="M6 3h9l4 4v14H6z" S/><path d="M9 10h7M9 14h7M9 18h4" S/>',
	"fix": '<rect x="3" y="4" width="18" height="16" rx="2" S/><path d="M8 12l3 3 5-6" S/>',
	"sparkle": '<path d="M11 3l2.2 6.3L19.5 11.5l-6.3 2.2L11 20l-2.2-6.3L2.5 11.5l6.3-2.2z" fill="{c}"/><path d="M19 15l.9 2.1L22 18l-2.1.9L19 21l-.9-2.1L16 18l2.1-.9z" fill="{c}"/>',
}

static var _cache: Dictionary = {}


## Textura do ícone na cor pedida. `badge` desenha um losango amarelo no canto (elemento animado).
static func tex(name: String, color: Color = DEFAULT_COLOR, badge := false) -> Texture2D:
	var key := "%s|%s|%s" % [name, color.to_html(false), badge]
	if _cache.has(key):
		return _cache[key]
	var body := _shape(name, color)
	if badge:
		body += '<path d="M18 11l6 6-6 6-6-6z" fill="#16181d"/>' \
			+ '<path d="M18 13.2l3.8 3.8-3.8 3.8-3.8-3.8z" fill="#%s"/>' % YELLOW.to_html(false)
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">%s</svg>' % body
	var img := Image.new()
	var t: Texture2D = null
	if img.load_svg_from_string(svg, 3.0) == OK:
		t = ImageTexture.create_from_image(img)
	_cache[key] = t
	return t


static func _shape(name: String, color: Color) -> String:
	var s: String = SHAPES.get(name, SHAPES["box"])
	return s.replace("S/>", _STROKE + "/>").replace("{c}", "#" + color.to_html(false))
