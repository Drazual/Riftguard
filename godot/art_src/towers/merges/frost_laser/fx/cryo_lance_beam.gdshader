// Cryo Lance beam: drawn on a unit quad stretched from the Muzzle to the target (UV.x along, UV.y across).
// A slim freezing laser: a crisp icy core inside a frosty sheath, with frost crystals sparkling along it.
// chill (heat) 0..1: pale ice blue (cold) -> deeper icy blue -> white-blue at full chill, a bit wider and brighter.
// Flicker steps at 16 fps like the base Prism Laser's beam sprite. Works on the Compatibility renderer.
shader_type canvas_item;
render_mode blend_add, unshaded;

uniform float heat : hint_range(0.0, 1.0) = 0.0;
uniform float t = 0.0;            // the beam's own clock (set by the script, so it keeps game time)
uniform float length_px = 100.0;  // the quad's length in pixels
uniform float fade : hint_range(0.0, 1.0) = 1.0;
uniform vec4 cold_edge : source_color = vec4(0.50, 0.80, 1.0, 1.0); // pale ice
uniform vec4 warm_edge : source_color = vec4(0.28, 0.62, 1.0, 1.0);     // icy blue
uniform vec4 hot_edge : source_color = vec4(0.55, 0.84, 1.0, 1.0);      // bright ice blue at full chill
uniform vec4 cold_core : source_color = vec4(0.86, 0.97, 1.0, 1.0);
uniform vec4 hot_core : source_color = vec4(0.92, 0.98, 1.0, 1.0);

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
	float body_w = (0.26 + 0.08 * heat) * fl * (0.80 + 0.35 * flame);
	float body = smoothstep(body_w, body_w * 0.35, dd);
	float core_w = (0.09 + 0.05 * heat) * fl;
	float core = smoothstep(core_w, core_w * 0.25, dd);
	float glow = exp(-dd * dd * (7.0 - 2.0 * heat)) * (0.30 + 0.30 * heat);
	// rings of brighter plasma riding down the beam (the reactor rings' pulse)
	float rings = 0.5 + 0.5 * sin(x * 0.10 - t * spd * 0.22);
	rings = pow(rings, 6.0) * (0.35 + 0.45 * heat);
	vec3 edge = heat < 0.5 ? mix(cold_edge.rgb, warm_edge.rgb, heat * 2.0) : mix(warm_edge.rgb, hot_edge.rgb, heat * 2.0 - 1.0);
	vec3 inner = mix(edge, vec3(0.9, 0.97, 1.0), 0.35 + 0.3 * heat);
	vec3 core_c = mix(cold_core.rgb, hot_core.rgb, heat);
	float bright = 0.75 + 0.35 * heat;
	vec3 c = edge * glow * bright
		+ mix(edge, inner, smoothstep(0.0, 0.6, 1.0 - dd)) * body * (0.55 + 0.45 * flame) * bright
		+ core_c * core * (0.9 + 0.45 * heat)
		+ inner * rings * body;
	float ends = smoothstep(0.0, 6.0, x) * smoothstep(0.0, 4.0, length_px - x);
	COLOR = vec4(c, fade * ends);
}
