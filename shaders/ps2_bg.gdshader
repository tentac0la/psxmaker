shader_type canvas_item;
// PS2-style menu backdrop: deep blue haze, slow drifting light pillars and floating motes.
uniform vec3 deep : source_color = vec3(0.0, 0.005, 0.03);
uniform vec3 glow : source_color = vec3(0.07, 0.16, 0.5);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec2 uv = UV;
	float t = TIME * 0.05;
	vec3 col = deep + glow * 0.18 * (1.0 - uv.y);                 // brighter toward the top
	float fog = noise(uv * vec2(3.0, 2.0) + vec2(t, -t * 0.5)) * 0.6 + noise(uv * 7.0 - t) * 0.4;
	col += glow * fog * 0.07;
	for (int i = 0; i < 9; i++) {                                    // light pillars
		float fi = float(i);
		float x = fract(hash(vec2(fi, 3.1)) + t * (0.2 + 0.3 * hash(vec2(fi, 9.0))));
		float w = 0.004 + 0.02 * hash(vec2(fi, 1.7));
		float h = 0.3 + 0.6 * hash(vec2(fi, 5.3));
		float p = smoothstep(w, 0.0, abs(uv.x - x)) * smoothstep(1.0 - h, 1.0, uv.y);
		col += glow * p * 0.22;
	}
	vec2 g = uv * vec2(48.0, 32.0) + vec2(0.0, TIME * 0.6);          // motes
	vec2 cell = floor(g);
	float r = hash(cell);
	vec2 c = fract(g) - vec2(hash(cell + 7.0), hash(cell + 3.0));
	col += vec3(0.35, 0.5, 0.75) * step(0.93, r) * smoothstep(0.08, 0.0, length(c)) * (0.5 + 0.5 * sin(TIME * 2.0 + r * 40.0));
	COLOR = vec4(col, 1.0);
}
