// Arc Lance beam: drawn on a quad stretched from the Muzzle to the target (UV.x along, UV.y across). The quad is
// QUAD_WIDE (4) times the beam width so the bolt can jitter sideways. The quad itself also grows with heat
// (~2.7× at full, SUGGESTED), so this shader spends its heat on brightness, a stronger core, more jitter and
// extra forks — not on adding still more width.
// A crackling electric beam: a jagged white-blue lightning core (re-shaped faster as static fills), a violet-blue
// glow, and fainter forks twisting around it. heat 0: thin, dim filament. heat 1: bright, restless, peaking
// just before a discharge. After the meter resets, heat snaps back to 0 and the beam goes thin again.
shader_type canvas_item;
render_mode blend_add, unshaded;

uniform float heat : hint_range(0.0, 1.0) = 0.0;
uniform float t = 0.0;
uniform float length_px = 100.0;
uniform float fade : hint_range(0.0, 1.0) = 1.0;
uniform vec4 low_glow : source_color = vec4(0.35, 0.62, 1.0, 1.0);
uniform vec4 full_glow : source_color = vec4(0.62, 0.50, 1.0, 1.0);
uniform vec4 core_col : source_color = vec4(0.93, 0.97, 1.0, 1.0);

float hash(float n) { return fract(sin(n * 127.1) * 43758.5453); }
float hash2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
// jagged 1D noise along the beam, changing every frame step
float jag(float x, float fr, float seed) {
	float i = floor(x); float f = fract(x);
	float a = hash2(vec2(i, fr + seed)); float b = hash2(vec2(i + 1.0, fr + seed));
	return mix(a, b, f) * 2.0 - 1.0;
}

void fragment() {
	float x = UV.x * length_px;
	float y = (UV.y - 0.5) * 2.0 * 4.0; // -4..4 beam-widths
	// more crackle as the meter fills: the bolt re-shapes faster and with a bigger sideways swing
	float fr = floor(t * mix(14.0, 28.0, heat));
	float ends = sin(clamp(UV.x, 0.0, 1.0) * 3.14159);
	float amp = 0.28 + 0.55 * heat;
	float c1 = (jag(x * 0.045, fr, 0.0) * 0.9 + jag(x * 0.11, fr, 3.0) * 0.45 + jag(x * 0.27, fr, 7.0) * 0.2) * amp * ends;
	float d1 = abs(y - c1);
	// a fainter second fork twisting around the first; a third fork only really shows near full static
	float c2 = c1 + (jag(x * 0.06, fr, 11.0) * 0.8 + jag(x * 0.2, fr, 17.0) * 0.3) * amp * ends;
	float d2 = abs(y - c2);
	float c3 = c1 - (jag(x * 0.08, fr, 23.0) * 0.7 + jag(x * 0.22, fr, 29.0) * 0.25) * amp * ends;
	float d3 = abs(y - c3);
	// core and sheath stay tight in beam-widths (the quad already grew); they just get a little fuller and much brighter
	float core_w = 0.11 + 0.05 * heat;
	float core = smoothstep(core_w, core_w * 0.2, d1);
	float sheath = smoothstep(0.34 + 0.08 * heat, 0.07, d1);
	float glow = exp(-d1 * d1 * (8.0 + 2.0 * heat)) * (0.16 + 0.38 * heat);
	float fork = smoothstep(0.10, 0.02, d2) * (0.28 + 0.30 * heat);
	float fork2 = smoothstep(0.09, 0.02, d3) * 0.40 * heat;
	// bright pulses racing down the bolt, stronger near a discharge
	float pulse = pow(0.5 + 0.5 * sin(x * 0.08 - t * (12.0 + 8.0 * heat)), 8.0);
	vec3 glow_c = mix(low_glow.rgb, full_glow.rgb, heat);
	float bright = 0.50 + 1.05 * heat;
	vec3 c = glow_c * glow * bright
		+ mix(glow_c, core_col.rgb, 0.4) * sheath * 0.7 * bright
		+ core_col.rgb * core * (0.75 + 1.05 * heat + 0.75 * pulse * (0.4 + 0.6 * heat))
		+ mix(glow_c, core_col.rgb, 0.6) * fork
		+ core_col.rgb * fork2;
	float e = smoothstep(0.0, 5.0, x) * smoothstep(0.0, 4.0, length_px - x);
	COLOR = vec4(c, fade * e);
}
