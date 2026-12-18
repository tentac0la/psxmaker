// PS1-style shader for 3D props (box props folded from LPC sprites, imported .glb models):
// vertex snapping, affine texture warp, per-vertex lighting, reduced colour depth, cut-out alpha.
// Same look as psx.gdshader, but uses the mesh's own UVs instead of world-space tiling.
shader_type spatial;
render_mode diffuse_lambert, specular_disabled, vertex_lighting, cull_disabled, depth_draw_opaque;

uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float snap_resolution = 120.0;
uniform float color_depth = 32.0;

#include "res://shaders/xray.gdshaderinc"

varying vec3 affine_uv;

void vertex() {
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec3 ndc = clip.xyz / clip.w;
	ndc.xy = floor(ndc.xy * snap_resolution + 0.5) / snap_resolution;
	clip.xyz = ndc * clip.w;
	POSITION = clip;
	affine_uv = vec3(UV * clip.w, clip.w);
}

void fragment() {
	if (xray_cut(SCREEN_UV * VIEWPORT_SIZE, -VERTEX.z, (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).y)) {
		discard;
	}
	vec2 uv = affine_uv.xy / affine_uv.z;
	vec4 c = texture(albedo_tex, uv) * tint * COLOR;
	if (c.a < 0.5) {
		discard;
	}
	ALBEDO = floor(c.rgb * color_depth + 0.5) / color_depth;
}
