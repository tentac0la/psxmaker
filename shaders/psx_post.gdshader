// Full-screen pass on the low-res 3D image: ordered (Bayer) dither + color quantize.
shader_type canvas_item;

uniform float color_depth = 24.0;
uniform float dither_strength = 1.0;
uniform float pixel_scale = 2.0; // matches SubViewportContainer.stretch_shrink

void fragment() {
	const float BAYER[16] = { 0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0,
	                          3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0 };
	vec4 c = texture(TEXTURE, UV);
	ivec2 p = ivec2(mod(floor(FRAGCOORD.xy / pixel_scale), 4.0));
	float t = (BAYER[p.y * 4 + p.x] / 16.0 - 0.5) * dither_strength / color_depth;
	c.rgb = floor((c.rgb + t) * color_depth + 0.5) / color_depth;
	COLOR = vec4(c.rgb, 1.0);
}
