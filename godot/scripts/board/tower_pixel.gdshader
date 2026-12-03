// Draws a tower picture as clean pixel art on the map's pixel grid (see tower_pixel.gdshaderinc).
shader_type canvas_item;

varying vec4 tint;

void vertex() {
	tint = COLOR;
}

vec4 tp_src(sampler2D tex, vec2 uv) {
	return texture(tex, uv);
}

#include "res://scripts/board/tower_pixel.gdshaderinc"

void fragment() {
	COLOR = tp_pixel(TEXTURE, UV, FRAGCOORD.xy) * tint;
}
