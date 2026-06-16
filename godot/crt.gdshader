shader_type canvas_item;
render_mode blend_mix;
// CCTV overlay — draw on a full-rect ColorRect ABOVE the UI, mouse_filter = Ignore.
// Does not sample the screen (no BackBufferCopy needed); it lays scanlines,
// vignette darkening, and animated grain over whatever is behind it.

uniform float scan_strength : hint_range(0.0, 0.4) = 0.14;
uniform float grain_strength : hint_range(0.0, 0.4) = 0.10;
uniform float vignette : hint_range(0.0, 2.0) = 1.1;

float rand(vec2 c) {
	return fract(sin(dot(c, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = UV;

	// scanline + vignette -> how much to darken
	float dark = (sin(uv.y * 720.0) * 0.5 + 0.5) * scan_strength;
	float d = distance(uv, vec2(0.5, 0.5));
	dark += smoothstep(0.4, 0.95, d) * vignette * 0.45;

	// animated grain (bright speckle)
	float g = (rand(uv * vec2(TIME + 1.0, TIME + 2.0)) - 0.5) * grain_strength;

	if (g > 0.02) {
		COLOR = vec4(vec3(1.0), g);          // bright grain fleck
	} else {
		COLOR = vec4(vec3(0.0), clamp(dark, 0.0, 0.8)); // darken
	}
}
