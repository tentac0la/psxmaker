// PS1-style world shader: vertex snapping (wobble), affine texture warp,
// per-vertex (Gouraud) lighting, reduced color depth, world-space tiling UVs.
shader_type spatial;
render_mode diffuse_lambert, specular_disabled, vertex_lighting, cull_back;

uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float snap_resolution = 120.0; // lower = more wobble
uniform float tiles_per_meter = 0.5;
uniform float color_depth = 32.0;

#include "res://shaders/xray.gdshaderinc"

varying vec3 affine_uv;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 uv = abs(NORMAL.y) > 0.5 ? world.xz : vec2(world.x + world.z, world.y);
	uv *= tiles_per_meter;

	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec3 ndc = clip.xyz / clip.w;
	ndc.xy = floor(ndc.xy * snap_resolution + 0.5) / snap_resolution;
	clip.xyz = ndc * clip.w;
	POSITION = clip;

	affine_uv = vec3(uv * clip.w, clip.w);
}

void fragment() {
	if (xray_cut(SCREEN_UV * VIEWPORT_SIZE, -VERTEX.z, (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).y)) {
		discard;
	}
	vec2 uv = affine_uv.xy / affine_uv.z;
	vec3 c = texture(albedo_tex, uv).rgb * tint.rgb;
	ALBEDO = floor(c * color_depth + 0.5) / color_depth;
}
