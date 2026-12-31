extends Control
## Window-pane weather/glass overlay for the top board region.
## Presentation-only: samples the already rendered board/terminal beneath it
## and adds subtle heat shimmer/glare, post-rain droplets or freezing-day
## corner frost and icicles. Sits between the terminal board/parking stack and
## the CRT monitor stack, below all HUD/modal controls.

const WEATHER_CLEAR: String = "clear"
const WEATHER_HOT: String = "hot"
const WEATHER_RAIN: String = "rain"
const WEATHER_FREEZE: String = "freeze"
const WEATHER_MODES: Array[String] = [WEATHER_CLEAR, WEATHER_HOT, WEATHER_RAIN, WEATHER_FREEZE]

const SHADER_CODE: String = """shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float hot_amount : hint_range(0.0, 1.0) = 0.0;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float freeze_amount : hint_range(0.0, 1.0) = 0.0;
uniform float pane_aspect = 1.0;
uniform vec2 rain_grid = vec2(7.0, 8.0);

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	vec2 pane_uv = UV;
	float t = TIME;

	// Hot day: slow heat shimmer/glass irregularity across the whole pane.
	vec2 offset = vec2(0.0);
	if (hot_amount > 0.001) {
		float n1 = value_noise(vec2(pane_uv.x * pane_aspect * 5.0, pane_uv.y * 3.8 + t * 0.48));
		float n2 = value_noise(vec2(pane_uv.x * pane_aspect * 7.0 + 4.0, pane_uv.y * 5.0 - t * 0.34));
		offset += vec2((n1 - 0.5) * 2.0, (n2 - 0.5) * 2.0) * 0.0042 * hot_amount;
		float ripple = sin(pane_uv.y * 22.0 + t * 1.0 + sin(pane_uv.x * 8.0 + t * 0.45) * 1.8);
		offset.x += ripple * 0.00125 * hot_amount;
	}

	// Rain: sparse procedural droplets anywhere across the pane, sliding slowly
	// downward, with lens refraction, a darker rim and a moving cool reflection.
	float rain_rim = 0.0;
	float rain_highlight = 0.0;
	if (rain_amount > 0.001) {
		vec2 cell_uv = pane_uv * rain_grid;
		vec2 cell_id = floor(cell_uv);
		vec2 f = fract(cell_uv);
		float present = hash21(cell_id + vec2(13.7, 7.1));
		float h1 = hash21(cell_id + vec2(2.3, 9.4));
		float h2 = hash21(cell_id + vec2(5.1, 1.7));
		float h3 = hash21(cell_id + vec2(8.2, 3.9));
		if (present > 0.86) {
			float phase = hash21(cell_id + vec2(9.7, 4.4)) * 6.28318;
			float fall = fract(h2 + t * mix(0.035, 0.070, h1));
			float fade = smoothstep(0.0, 0.12, fall) * (1.0 - smoothstep(0.88, 1.0, fall));
			vec2 center = vec2(mix(0.38, 0.62, h1) + sin(t * 0.42 + phase) * 0.02,
				mix(0.26, 0.74, fall));
			float radius = mix(0.16, 0.24, h3) * (1.0 + 0.05 * sin(t * 0.78 + phase));
			vec2 d = f - center;
			// Slightly vertical droplet shape; cells are close to square.
			vec2 de = vec2(d.x, d.y * 0.84);
			float nd = length(de) / max(radius, 0.0001);
			if (nd < 1.0) {
				float lens = (1.0 - nd * nd) * fade;
				vec2 dir = de / max(length(de), 0.0001);
				float pulse = 1.0 + 0.18 * sin(t * 0.78 + phase);
				offset += dir * lens * 0.0036 * pulse * rain_amount;
				float rim = (1.0 - smoothstep(0.78, 1.0, nd)) * smoothstep(0.56, 0.78, nd) * fade;
				rain_rim = max(rain_rim, rim);
				vec2 hl_pos = center + vec2(-radius * 0.30, -radius * 0.30);
				hl_pos += vec2(sin(t * 0.72 + phase) * radius * 0.18, cos(t * 0.59 + phase) * radius * 0.14);
				float hl = (1.0 - smoothstep(0.0, radius * 0.36, length(f - hl_pos))) * fade;
				rain_highlight = max(rain_highlight, hl * (1.0 - nd * 0.40));
			}
		}
	}

	// Freezing day: soft frost and procedural icicles only in the top corners,
	// with a slow frost drift and glinting icicle highlights.
	float frost_mask = 0.0;
	float icicle_mask = 0.0;
	float icicle_highlight = 0.0;
	float frost_sparkle = 0.0;
	if (freeze_amount > 0.001) {
		vec2 p = vec2(min(pane_uv.x, 1.0 - pane_uv.x) * pane_aspect, pane_uv.y);
		float corner_radius = 0.18;
		float corner_dist = length(p);
		frost_mask = 1.0 - smoothstep(0.0, corner_radius, corner_dist);
		float frost_noise = value_noise(p * 13.0 + vec2(t * 0.24, t * 0.14));
		frost_mask *= 0.70 + 0.30 * frost_noise;
		float field_w = 0.20;
		if (p.x < field_w && p.y < 0.16) {
			float cols = 5.0;
			float gx = p.x / field_w * cols;
			float id = floor(gx);
			float fx = fract(gx);
			float h1 = hash11(id * 17.31 + 2.7);
			float h2 = hash11(id * 7.13 + 9.1);
			float icicle_len = mix(0.035, 0.105, h1) * freeze_amount;
			float center = mix(0.34, 0.66, h2) + sin(t * 0.42 + h2 * 6.28318) * 0.026;
			float half_w = mix(0.20, 0.32, h1);
			float ty = p.y / max(icicle_len, 0.0001);
			if (ty < 1.0) {
				float w = half_w * (1.0 - ty);
				float dx = abs(fx - center);
				float shape = (1.0 - smoothstep(w * 0.72, w, dx)) * (1.0 - smoothstep(0.90, 1.0, ty));
				icicle_mask = max(icicle_mask, shape);
				float glint = 0.5 + 0.5 * sin(t * 1.25 + h1 * 6.28318);
				float hl = (1.0 - smoothstep(0.0, w * 0.55, abs(fx - center + half_w * 0.16))) * (1.0 - ty);
				icicle_highlight = max(icicle_highlight, hl * shape * (0.45 + 0.55 * glint));
			}
		}
		// A few tiny slow-drifting frost motes in the top corners.
		if (p.x < 0.22 && p.y < 0.22) {
			vec2 sg = vec2(p.x / 0.22 * 4.0, p.y / 0.22 * 5.0);
			vec2 sc = floor(sg);
			vec2 sf = fract(sg);
			float sh1 = hash21(sc + vec2(4.1, 8.3));
			float sh2 = hash21(sc + vec2(1.7, 6.2));
			if (sh1 > 0.64) {
				float drift = fract(sh1 + t * (0.045 + 0.035 * sh2));
				vec2 snow_c = vec2(mix(0.22, 0.78, sh2), drift);
				float sd = length((sf - snow_c) * vec2(1.0, 0.9));
				float mote = 1.0 - smoothstep(0.025, 0.085, sd);
				mote *= smoothstep(0.0, 0.12, drift) * (1.0 - smoothstep(0.86, 1.0, drift));
				frost_sparkle = max(frost_sparkle, mote * (0.55 + 0.45 * sin(t * 1.1 + sh1 * 9.0)));
			}
		}
	}

	// Frost mask blurs only near the top corners; otherwise sample sharp screen.
	float lod = clamp(frost_mask * freeze_amount * 2.2, 0.0, 2.2);
	vec4 bg = textureLod(screen_texture, SCREEN_UV + offset, lod);

	if (hot_amount > 0.001) {
		// Low-opacity warm diagonal glare/sheen drifting slowly, never blinding.
		vec2 g = vec2(pane_uv.x * pane_aspect, pane_uv.y);
		float band = sin((g.x * 0.85 + g.y * 0.90) * 3.4 - t * 0.34);
		float glare = smoothstep(0.05, 1.0, band) * 0.60;
		glare += smoothstep(0.0, 1.0, 1.0 - pane_uv.y) * 0.25;
		glare *= hot_amount;
		bg.rgb = mix(bg.rgb, vec3(1.0, 0.95, 0.82), clamp(glare * 0.115, 0.0, 0.16));
	}

	if (rain_amount > 0.001) {
		float sheen_x = pane_uv.x * 0.4 + (1.0 - pane_uv.y) * 0.6;
		float sheen = smoothstep(0.1, 0.8, sheen_x + sin(t * 0.34 + pane_uv.y * 2.5) * 0.06);
		bg.rgb = mix(bg.rgb, vec3(0.78, 0.88, 1.0), sheen * 0.035 * rain_amount);
		bg.rgb = mix(bg.rgb, vec3(0.04, 0.07, 0.10), rain_rim * 0.12 * rain_amount);
		bg.rgb = mix(bg.rgb, vec3(0.96, 0.99, 1.0), clamp(rain_highlight * 0.55, 0.0, 0.6) * rain_amount);
	}

	if (freeze_amount > 0.001) {
		float frost_tint = clamp(frost_mask * 0.30 + icicle_mask * 0.55, 0.0, 0.7) * freeze_amount;
		bg.rgb = mix(bg.rgb, vec3(0.84, 0.92, 1.0), frost_tint);
		bg.rgb = mix(bg.rgb, vec3(0.98, 0.995, 1.0), clamp(icicle_highlight * 0.65 + frost_sparkle * 0.45, 0.0, 0.85) * freeze_amount);
	}

	COLOR = vec4(bg.rgb, 1.0);
}
"""

var weather_mode: String = WEATHER_CLEAR
var _pane: ColorRect = null
var _material: ShaderMaterial = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ensure_nodes()
	_apply_weather()


func _ensure_nodes() -> void:
	if _pane != null:
		return
	_pane = ColorRect.new()
	_pane.color = Color.WHITE
	_pane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pane.position = Vector2.ZERO
	_pane.size = size.max(Vector2(1.0, 1.0))
	add_child(_pane)
	var shader: Shader = Shader.new()
	shader.code = SHADER_CODE
	_material = ShaderMaterial.new()
	_material.shader = shader
	_pane.material = _material


func set_weather_mode(mode: String) -> void:
	weather_mode = mode if WEATHER_MODES.has(mode) else WEATHER_CLEAR
	_ensure_nodes()
	_apply_weather()


func _apply_weather() -> void:
	if _material == null:
		return
	var hot: float = 1.0 if weather_mode == WEATHER_HOT else 0.0
	var rain: float = 1.0 if weather_mode == WEATHER_RAIN else 0.0
	var freeze: float = 1.0 if weather_mode == WEATHER_FREEZE else 0.0
	_material.set_shader_parameter("hot_amount", hot)
	_material.set_shader_parameter("rain_amount", rain)
	_material.set_shader_parameter("freeze_amount", freeze)
	visible = weather_mode != WEATHER_CLEAR


func set_pane_geometry(pane_rect: Rect2) -> void:
	position = pane_rect.position
	size = pane_rect.size.max(Vector2(1.0, 1.0))
	_ensure_nodes()
	if _pane != null:
		_pane.position = Vector2.ZERO
		_pane.size = size
	var aspect: float = size.x / maxf(1.0, size.y)
	var rows: float = 8.0
	var cols: float = maxf(1.0, roundf(rows * aspect))
	_material.set_shader_parameter("pane_aspect", aspect)
	_material.set_shader_parameter("rain_grid", Vector2(cols, rows))


func shader_material() -> ShaderMaterial:
	_ensure_nodes()
	return _material
