// Fusion Torch beam: drawn on a unit quad stretched from the Muzzle to the target (UV.x along, UV.y across).
// A thick plasma torch: a rolling flame body (two layers of flowing noise eat at its edges), a hot core, and heat
// shimmer. heat 0..1: recipe mint (cold) -> plasma orange #FF8A3D -> white-hot, wider, brighter and faster.
// Flicker steps at 16 fps like the base Prism Laser's beam sprite. Works on the Compatibility renderer.
shader_type canvas_item;
render_mode blend_add, unshaded;

uniform float heat : hint_range(0.0, 1.0) = 0.0;
uniform float t = 0.0;            // the beam's own clock (set by the script, so it keeps game time)
uniform float length_px = 100.0;  // the quad's length in pixels
uniform float fade : hint_range(0.0, 1.0) = 1.0;
uniform vec4 cold_edge : source_color = vec4(0.498, 0.878, 0.753, 1.0); // Fusion Torch #7FE0C0
uniform vec4 warm_edge : source_color = vec4(1.0, 0.54, 0.24, 1.0);     // plasma burn #FF8A3D
uniform vec4 hot_edge : source_color = vec4(1.0, 0.86, 0.55, 1.0);      // white-hot rim
uniform vec4 cold_core : source_color = vec4(0.88, 1.0, 0.95, 1.0);
uniform vec4 hot_core : source_color = vec4(1.0, 1.0, 0.96, 1.0);

float hash(float n) { return fract(sin(n * 127.1) * 43758.5453); }
float hash2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x), mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	float x = UV.x * length_px;
	float y = (UV.y - 0.5) * 2.0;
	float fr = floor(t * 16.0);
	float fl = 1.0 + (0.06 + 0.12 * heat) * (hash(fr) - 0.5) * 2.0;
	float spd = 22.0 + 30.0 * heat;
	// flowing flame: noise scrolls from the muzzle toward the target and eats the edges
	float n1 = noise(vec2(x * 0.07 - t * spd * 0.07, y * 2.2 + fr * 0.13));
	float n2 = noise(vec2(x * 0.16 - t * spd * 0.16, y * 4.0 - fr * 0.21));
	float flame = n1 * 0.65 + n2 * 0.35;
	float dd = abs(y + 0.10 * (n1 - 0.5) * (0.6 + heat));
	float body_w = (0.62 + 0.10 * heat) * fl * (0.80 + 0.35 * flame);
	float body = smoothstep(body_w, body_w * 0.35, dd);
	float core_w = (0.16 + 0.10 * heat) * fl;
	float core = smoothstep(core_w, core_w * 0.25, dd);
	float glow = exp(-dd * dd * (5.0 - 2.0 * heat)) * (0.35 + 0.35 * heat);
	// rings of brighter plasma riding down the beam (the reactor rings' pulse)
	float rings = 0.5 + 0.5 * sin(x * 0.10 - t * spd * 0.22);
	rings = pow(rings, 6.0) * (0.35 + 0.45 * heat);
	vec3 edge = heat < 0.5 ? mix(cold_edge.rgb, warm_edge.rgb, heat * 2.0) : mix(warm_edge.rgb, hot_edge.rgb, heat * 2.0 - 1.0);
	vec3 inner = mix(edge, vec3(1.0, 0.82, 0.45), 0.35 + 0.3 * heat);
	vec3 core_c = mix(cold_core.rgb, hot_core.rgb, heat);
	float bright = 0.85 + 0.6 * heat;
	vec3 c = edge * glow * bright
		+ mix(edge, inner, smoothstep(0.0, 0.6, 1.0 - dd)) * body * (0.55 + 0.45 * flame) * bright
		+ core_c * core * (1.1 + 0.6 * heat)
		+ inner * rings * body;
	float ends = smoothstep(0.0, 6.0, x) * smoothstep(0.0, 4.0, length_px - x);
	COLOR = vec4(c, fade * ends);
}
