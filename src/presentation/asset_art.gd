extends RefCounted
## Final imported graphics assets under res://assets/ (derived from the
## art-src originals; originals stay untouched as handoff source files).

const FRANK_PORTRAIT: Texture2D = preload("res://assets/frank-portrait.webp")
const FRANK_HEADSHOT: Texture2D = preload("res://assets/frank-headshot.webp")
const FRANK_BILLBOARD: Texture2D = preload("res://assets/better-call-frank.webp")
const VAULT_DOOR: Texture2D = preload("res://assets/vault-door.webp")
const CRT_MONITOR: Texture2D = preload("res://assets/crt-monitor.webp")
const WINDOW_VIEW: Texture2D = preload("res://assets/window-view.webp")
const WINDOW_RAINDROPS: Texture2D = preload("res://assets/window-pane-raindrops.webp")
const WINDOW_PLASMA: Texture2D = preload("res://assets/window-plasma.webp")
const BUS_PLATFORMS: Texture2D = preload("res://assets/bus-platforms.webp")
const TERMINAL_INDOORS: Texture2D = preload("res://assets/terminal-indoors.webp")
const GODOT_ICON: Texture2D = preload("res://assets/godot-icon.png")
const LOGOPHILIA_LOGO: Texture2D = preload("res://assets/logophilia-logo.svg")
const STAR: Texture2D = preload("res://assets/star.webp")


static func draw_fit(canvas: CanvasItem, tex: Texture2D, target: Rect2, tint: Color = Color.WHITE) -> void:
	if tex == null or target.size.x <= 0.0 or target.size.y <= 0.0:
		return
	var tex_size: Vector2 = tex.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return
	var fit_scale: float = minf(target.size.x / tex_size.x, target.size.y / tex_size.y)
	var draw_size: Vector2 = tex_size * fit_scale
	var draw_pos: Vector2 = target.position + (target.size - draw_size) * 0.5
	canvas.draw_texture_rect(tex, Rect2(draw_pos, draw_size), false, tint)


static func draw_cover(canvas: CanvasItem, tex: Texture2D, target: Rect2, tint: Color = Color.WHITE) -> void:
	if tex == null or target.size.x <= 0.0 or target.size.y <= 0.0:
		return
	var tex_size: Vector2 = tex.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return
	var cover_scale: float = maxf(target.size.x / tex_size.x, target.size.y / tex_size.y)
	var draw_size: Vector2 = tex_size * cover_scale
	var draw_pos: Vector2 = target.position + (target.size - draw_size) * 0.5
	canvas.draw_texture_rect(tex, Rect2(draw_pos, draw_size), false, tint)


static func draw_star(canvas: CanvasItem, center: Vector2, radius: float, tint: Color = Color.WHITE) -> void:
	if STAR == null or radius <= 0.0:
		return
	var rect := Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	canvas.draw_texture_rect(STAR, rect, false, tint)
