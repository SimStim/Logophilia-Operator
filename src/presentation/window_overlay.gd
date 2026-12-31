extends Control
## Window-pane weather/glass overlay for the top board region.
## Presentation-only: samples the already rendered board/terminal beneath it
## and adds either the hot-day chromatic-aberration shimmer/glare or the
## plasma-alpha glass irregularity effect (or no effect). Sits between the
## terminal board/parking stack and the CRT monitor stack, below all HUD/modal
## controls.

const WEATHER_CLEAR: String = "clear"
const WEATHER_HOT: String = "hot"
const WEATHER_PLASMA: String = "plasma"
const WEATHER_MODES: Array[String] = [WEATHER_CLEAR, WEATHER_HOT, WEATHER_PLASMA]
const AssetArt = preload("res://src/presentation/asset_art.gd")

const SHADER_CODE: String = """shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D pane_plasma : source_color, filter_linear_mipmap, repeat_disable;
uniform float hot_amount : hint_range(0.0, 1.0) = 0.0;
uniform float plasma_amount : hint_range(0.0, 1.0) = 0.0;
uniform float pane_aspect = 1.0;
uniform float plasma_aspect = 1.0;
uniform float plasma_strength : hint_range(0.0, 1.0) = 0.82;
uniform float plasma_refraction : hint_range(0.0, 0.05) = 0.010;
uniform float plasma_cloud_low : hint_range(0.0, 1.0) = 0.27;
uniform float plasma_cloud_high : hint_range(0.0, 1.0) = 0.60;
uniform vec2 plasma_cloud_drift = vec2(0.030, 0.016);
uniform vec2 plasma_cloud_offset_a = vec2(0.0, 0.0);
uniform vec2 plasma_cloud_offset_b = vec2(0.0, 0.0);
uniform float plasma_cloud_drift_speed : hint_range(0.01, 1.0) = 0.14;
uniform float plasma_cloud_blend_speed : hint_range(0.01, 1.0) = 0.13;
uniform float plasma_cloud_zoom : hint_range(0.70, 1.0) = 0.90;
uniform float plasma_glint_intensity : hint_range(0.0, 1.0) = 0.36;
uniform float plasma_light_low : hint_range(0.0, 1.0) = 0.44;
uniform float plasma_light_high : hint_range(0.0, 1.0) = 0.78;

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

float soft_light_blend(float base, float blend) {
	if (blend < 0.5) {
		return base - (1.0 - 2.0 * blend) * base * (1.0 - base);
	}
	return base + (2.0 * blend - 1.0) * (sqrt(base) - base);
}

void fragment() {
	vec2 pane_uv = UV;
	float t = TIME;

	// Hot day: slow heat shimmer as red/blue chromatic aberration (green stays
	// sharp), so the scene isn't globally warped.
	vec2 offset = vec2(0.0);
	vec2 hot_chroma_offset = vec2(0.0);
	if (hot_amount > 0.001) {
		float n1 = value_noise(vec2(pane_uv.x * pane_aspect * 5.0, pane_uv.y * 3.8 + t * 0.48));
		float n2 = value_noise(vec2(pane_uv.x * pane_aspect * 7.0 + 4.0, pane_uv.y * 5.0 - t * 0.34));
		hot_chroma_offset = vec2((n1 - 0.5) * 2.0, (n2 - 0.5) * 2.0) * 0.0024;
		float ripple = sin(pane_uv.y * 22.0 + t * 1.0 + sin(pane_uv.x * 8.0 + t * 0.45) * 1.8);
		hot_chroma_offset.x += ripple * 0.0008;
		hot_chroma_offset *= hot_amount;
	}

	// Plasma glass irregularity, Option B: separate visible cloud mask (low
	// LOD, two slowly blended offset samples) from the smooth derivative height
	// map (high LOD). Clouds mask both refraction and irregular light patches.
	float plasma_cloud_mask = 0.0;
	float plasma_glint = 0.0;
	if (plasma_amount > 0.001) {
		// Slight zoom-in leaves a safe margin for the two layers drifting in
		// opposite directions without sampling outside the plasma artwork.
		vec2 centred = pane_uv - 0.5;
		vec2 plasma_uv;
		if (pane_aspect < plasma_aspect) {
			float fit = pane_aspect / plasma_aspect;
			plasma_uv = 0.5 + vec2(centred.x * fit * plasma_cloud_zoom, centred.y * plasma_cloud_zoom);
		} else {
			float fit = plasma_aspect / pane_aspect;
			plasma_uv = 0.5 + vec2(centred.x * plasma_cloud_zoom, centred.y * fit * plasma_cloud_zoom);
		}
		// Two copies of the plasma pane drift slowly in opposite directions.
		// Blending both clouds keeps them simultaneously visible and evolving.
		vec2 cloud_drift = plasma_cloud_drift * sin(t * plasma_cloud_drift_speed);
		vec2 uv_a = plasma_uv + plasma_cloud_offset_a + cloud_drift;
		vec2 uv_b = plasma_uv + plasma_cloud_offset_b - cloud_drift;
		vec4 cloud_a = textureLod(pane_plasma, uv_a, 1.2);
		vec4 cloud_b = textureLod(pane_plasma, uv_b, 1.2);
		float cloud_blend = 0.5 + 0.18 * sin(t * plasma_cloud_blend_speed);
		float value_a = clamp(dot(cloud_a.rgb, vec3(0.299, 0.587, 0.114)) * 0.85 + cloud_a.a * 0.15, 0.0, 1.0);
		float value_b = clamp(dot(cloud_b.rgb, vec3(0.299, 0.587, 0.114)) * 0.85 + cloud_b.a * 0.15, 0.0, 1.0);
		// Soft Light in both layer orders keeps the forest of cloud detail and
		// midtone contrast; the slow blend biases which moving layer dominates.
		float soft_ab = soft_light_blend(value_a, value_b);
		float soft_ba = soft_light_blend(value_b, value_a);
		float cloud_value = mix(soft_ab, soft_ba, cloud_blend);
		plasma_cloud_mask = smoothstep(plasma_cloud_low, plasma_cloud_high, cloud_value);

		// Smooth derivative height map for pane refraction (higher LOD),
		// blended from both drifting layers so refraction follows the clouds.
		vec4 hi_a = textureLod(pane_plasma, uv_a, 3.0);
		vec4 hi_b = textureLod(pane_plasma, uv_b, 3.0);
		vec4 plasma = mix(hi_a, hi_b, cloud_blend);
		float lum = dot(plasma.rgb, vec3(0.299, 0.587, 0.114));
		float height_sample = clamp(lum * 0.85 + plasma.a * 0.15, 0.0, 1.0);
		vec2 fake_normal = vec2(dFdx(height_sample), dFdy(height_sample)) * 7.0;
		vec2 glass_offset = fake_normal * plasma_refraction * smoothstep(0.0, 0.25, plasma_strength) * plasma_amount;
		float glen = length(glass_offset);
		if (glen > 0.0020) {
			glass_offset *= 0.0020 / glen;
		}
		// Clouds drive where the glass distorts (only a little distortion in gaps).
		offset += glass_offset * mix(0.25, 1.0, plasma_cloud_mask);

		// Irregular slow light patches plus soft diagonal sun shafts reveal
		// cloud peaks over time (no regular vertical/sine stripe pattern).
		float light_a = value_noise(vec2(pane_uv.x * pane_aspect * 1.35 - t * 0.055, pane_uv.y * 1.05 + t * 0.032));
		float light_b = value_noise(vec2(pane_uv.x * pane_aspect * 2.25 + 7.3 + t * 0.040, pane_uv.y * 1.65 - t * 0.025));
		float light_field = smoothstep(plasma_light_low, plasma_light_high, light_a * 0.65 + light_b * 0.35);
		float px = pane_uv.x * pane_aspect;
		float py = pane_uv.y;
		float ray_across = (px * 0.62 - py * 0.85) * 2.0 - t * 0.055;
		float ray_along = (px * 0.85 + py * 0.62) * 0.45 + t * 0.020;
		float rays = smoothstep(0.42, 0.82, value_noise(vec2(ray_across, ray_along)));
		float sun_streaks = light_field * (0.55 + 0.45 * rays);
		plasma_glint = sun_streaks * plasma_glint_intensity * pow(plasma_cloud_mask, 2.0) * plasma_amount;
	}

	vec4 bg = texture(screen_texture, SCREEN_UV + offset);
	if (hot_amount > 0.001) {
		vec4 red_sample = texture(screen_texture, SCREEN_UV + offset + hot_chroma_offset);
		vec4 blue_sample = texture(screen_texture, SCREEN_UV + offset - hot_chroma_offset);
		bg.r = red_sample.r;
		bg.b = blue_sample.b;
	}

	if (hot_amount > 0.001) {
		// Low-opacity warm diagonal glare/sheen drifting slowly, never blinding.
		vec2 g = vec2(pane_uv.x * pane_aspect, pane_uv.y);
		float band = sin((g.x * 0.85 + g.y * 0.90) * 3.4 - t * 0.34);
		float glare = smoothstep(0.05, 1.0, band) * 0.60;
		glare += smoothstep(0.0, 1.0, 1.0 - pane_uv.y) * 0.25;
		glare *= hot_amount;
		bg.rgb = mix(bg.rgb, vec3(1.0, 0.95, 0.82), clamp(glare * 0.17, 0.0, 0.22));
	}

	if (plasma_amount > 0.001) {
		float sheen_x = pane_uv.x * 0.4 + (1.0 - pane_uv.y) * 0.6;
		float sheen = smoothstep(0.1, 0.8, sheen_x + sin(t * 0.34 + pane_uv.y * 2.5) * 0.06);
		bg.rgb = mix(bg.rgb, vec3(0.78, 0.88, 1.0), sheen * 0.010 * plasma_amount);
		// Subtle cool sky reflection reveals the cloud shapes themselves.
		vec3 cloud_reflection = bg.rgb * vec3(0.96, 0.98, 1.02) + vec3(0.040, 0.050, 0.065);
		bg.rgb = mix(bg.rgb, cloud_reflection, plasma_cloud_mask * 0.085 * plasma_amount);
		bg.rgb += vec3(1.0, 0.96, 0.84) * plasma_glint;
	}

	COLOR = vec4(bg.rgb, 1.0);
}
"""

static var _shared_shader: Shader = null

var weather_mode: String = WEATHER_CLEAR
var _pane: ColorRect = null
var _material: ShaderMaterial = null


static func _get_shared_shader() -> Shader:
	if _shared_shader == null:
		var shader: Shader = Shader.new()
		shader.code = SHADER_CODE
		_shared_shader = shader
	return _shared_shader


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
	_material = ShaderMaterial.new()
	_material.shader = _get_shared_shader()
	_material.set_shader_parameter("pane_plasma", AssetArt.WINDOW_PLASMA)
	if AssetArt.WINDOW_PLASMA != null:
		var tex_size: Vector2 = AssetArt.WINDOW_PLASMA.get_size()
		if tex_size.y > 0.0:
			_material.set_shader_parameter("plasma_aspect", tex_size.x / tex_size.y)
	# One-off starting offsets per opened level so the two drifting plasma
	# layers don't begin in identical places; kept inside the zoomed margin.
	_material.set_shader_parameter("plasma_cloud_offset_a", Vector2(randf_range(-0.018, 0.018), randf_range(-0.025, 0.025)))
	_material.set_shader_parameter("plasma_cloud_offset_b", Vector2(randf_range(-0.018, 0.018), randf_range(-0.025, 0.025)))
	_pane.material = _material


func set_weather_mode(mode: String) -> void:
	weather_mode = mode if WEATHER_MODES.has(mode) else WEATHER_CLEAR
	_ensure_nodes()
	_apply_weather()


func _apply_weather() -> void:
	if _material == null:
		return
	var hot: float = 1.0 if weather_mode == WEATHER_HOT else 0.0
	var plasma: float = 1.0 if weather_mode == WEATHER_PLASMA else 0.0
	_material.set_shader_parameter("hot_amount", hot)
	_material.set_shader_parameter("plasma_amount", plasma)
	visible = weather_mode != WEATHER_CLEAR


func set_pane_geometry(pane_rect: Rect2) -> void:
	position = pane_rect.position
	size = pane_rect.size.max(Vector2(1.0, 1.0))
	_ensure_nodes()
	if _pane != null:
		_pane.position = Vector2.ZERO
		_pane.size = size
	var aspect: float = size.x / maxf(1.0, size.y)
	_material.set_shader_parameter("pane_aspect", aspect)


func shader_material() -> ShaderMaterial:
	_ensure_nodes()
	return _material
