// Tower pictures as clean pixel art on the map's own pixel grid, so towers read like the painted buildings next to
// them: crisp at every zoom, never smeared or half resolution. Shared by tower_pixel.gdshader and PathTint's canvas
// shader. Include it after defining `vec4 tp_src(sampler2D tex, vec2 uv)`, the picture's colour at a UV (straight
// alpha); fragment() passes TEXTURE in, which custom functions can't read themselves.
//
// The board sets two globals each frame (Board._sync_tower_px): tower_px_block, how many render pixels one map pixel
// covers (the zoom, times F / the map's art_scale), and tower_px_ofs, where the map's pixel grid starts in render
// pixels. Every map pixel the tower covers gets one colour:
// - its area average (3 x 3 taps over the pixel), so detail finer than a map pixel blends instead of flickering
// - a hard alpha cut, and a light sharpen against the four neighbours, so shapes keep crisp edges and contrast
// - a dark 1 px outline (the neighbour's colour pushed toward the map's ink) round the silhouette, like the
//   buildings' outlines
global uniform float tower_px_block;
global uniform vec2 tower_px_ofs;

const vec3 TP_INK = vec3(0.063, 0.071, 0.137); // Board.PAL.ink

// premultiplied area average of the map pixel centred on uv; st = one map pixel in UV
vec4 tp_area(sampler2D tex, vec2 uv, vec2 st) {
	vec4 s = vec4(0.0);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec4 c = tp_src(tex, uv + vec2(float(x), float(y)) * st / 3.0);
			s += vec4(c.rgb * c.a, c.a);
		}
	}
	return s / 9.0;
}

// the finished pixel for this fragment (straight alpha)
vec4 tp_pixel(sampler2D tex, vec2 uv, vec2 fragcoord) {
	float block = max(tower_px_block, 1.0);
	vec2 per_px = vec2(dFdx(uv.x), dFdy(uv.y));
	vec2 cell = floor((fragcoord - tower_px_ofs) / block);
	vec2 mid = (cell + 0.5) * block + tower_px_ofs;
	vec2 cuv = uv + (mid - fragcoord) * per_px;
	vec2 st = per_px * block;
	vec4 c = tp_area(tex, cuv, st);
	vec4 n0 = tp_area(tex, cuv + vec2(st.x, 0.0), st);
	vec4 n1 = tp_area(tex, cuv - vec2(st.x, 0.0), st);
	vec4 n2 = tp_area(tex, cuv + vec2(0.0, st.y), st);
	vec4 n3 = tp_area(tex, cuv - vec2(0.0, st.y), st);
	if (c.a >= 0.5) {
		vec3 col = c.rgb / c.a;
		// sharpen against the solid neighbours only, so the edge pixels don't darken toward the clear outside
		vec4 nn = vec4(0.0);
		nn += n0.a >= 0.5 ? vec4(n0.rgb / n0.a, 1.0) : vec4(0.0);
		nn += n1.a >= 0.5 ? vec4(n1.rgb / n1.a, 1.0) : vec4(0.0);
		nn += n2.a >= 0.5 ? vec4(n2.rgb / n2.a, 1.0) : vec4(0.0);
		nn += n3.a >= 0.5 ? vec4(n3.rgb / n3.a, 1.0) : vec4(0.0);
		if (nn.a > 0.0) {
			col = clamp(col + 0.6 * (col - nn.rgb / nn.a), 0.0, 1.0);
		}
		return vec4(col, 1.0);
	}
	// clear: an outline pixel when a solid pixel touches it, else nothing
	vec4 sn = vec4(0.0);
	sn += n0.a >= 0.5 ? vec4(n0.rgb / n0.a, 1.0) : vec4(0.0);
	sn += n1.a >= 0.5 ? vec4(n1.rgb / n1.a, 1.0) : vec4(0.0);
	sn += n2.a >= 0.5 ? vec4(n2.rgb / n2.a, 1.0) : vec4(0.0);
	sn += n3.a >= 0.5 ? vec4(n3.rgb / n3.a, 1.0) : vec4(0.0);
	if (sn.a > 0.0) {
		return vec4(mix(TP_INK, sn.rgb / sn.a, 0.18), 1.0);
	}
	return vec4(0.0);
}
