// Creator preview: the same layer stack as layered_sprite.gdshader, for a TextureRect
// showing an AtlasTexture frame (UVs are in full-sheet space, so every layer lines up).
shader_type canvas_item;

uniform sampler2D layer0 : source_color, filter_nearest, hint_default_transparent;
uniform vec4 tint0 : source_color = vec4(1.0);
uniform sampler2D layer1 : source_color, filter_nearest, hint_default_transparent;
uniform vec4 tint1 : source_color = vec4(1.0);
uniform sampler2D layer2 : source_color, filter_nearest, hint_default_transparent;
uniform vec4 tint2 : source_color = vec4(1.0);
uniform sampler2D layer3 : source_color, filter_nearest, hint_default_transparent;
uniform vec4 tint3 : source_color = vec4(1.0);
uniform sampler2D layer4 : source_color, filter_nearest, hint_default_transparent;
uniform vec4 tint4 : source_color = vec4(1.0);
uniform sampler2D layer5 : source_color, filter_nearest, hint_default_transparent;
uniform vec4 tint5 : source_color = vec4(1.0);
uniform sampler2D layer6 : source_color, filter_nearest, hint_default_transparent;
uniform vec4 tint6 : source_color = vec4(1.0);
uniform sampler2D layer7 : source_color, filter_nearest, hint_default_transparent;
uniform vec4 tint7 : source_color = vec4(1.0);
uniform sampler2D layer8 : source_color, filter_nearest, hint_default_transparent;
uniform vec4 tint8 : source_color = vec4(1.0);
uniform sampler2D layer9 : source_color, filter_nearest, hint_default_transparent;
uniform vec4 tint9 : source_color = vec4(1.0);
uniform sampler2D layer10 : source_color, filter_nearest, hint_default_transparent;
uniform vec4 tint10 : source_color = vec4(1.0);
uniform sampler2D layer11 : source_color, filter_nearest, hint_default_transparent;
uniform vec4 tint11 : source_color = vec4(1.0);

vec4 over(vec4 dst, vec4 src) {
	float a = src.a + dst.a * (1.0 - src.a);
	vec3 c = a > 0.0 ? (src.rgb * src.a + dst.rgb * dst.a * (1.0 - src.a)) / a : vec3(0.0);
	return vec4(c, a);
}

void fragment() {
	vec4 acc = vec4(0.0);
	acc = over(acc, texture(layer0, UV) * tint0);
	acc = over(acc, texture(layer1, UV) * tint1);
	acc = over(acc, texture(layer2, UV) * tint2);
	acc = over(acc, texture(layer3, UV) * tint3);
	acc = over(acc, texture(layer4, UV) * tint4);
	acc = over(acc, texture(layer5, UV) * tint5);
	acc = over(acc, texture(layer6, UV) * tint6);
	acc = over(acc, texture(layer7, UV) * tint7);
	acc = over(acc, texture(layer8, UV) * tint8);
	acc = over(acc, texture(layer9, UV) * tint9);
	acc = over(acc, texture(layer10, UV) * tint10);
	acc = over(acc, texture(layer11, UV) * tint11);
	COLOR = acc;
}
