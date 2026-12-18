// X-ray circle (scripts/xray.gd): cuts a PS1 ordered-dither hole through occluding geometry around
// party members the camera can't see. Each xray_N global = (screen x px, screen y px, radius px, view depth);
// radius 0 = slot off. xray_feet holds each slot's feet height (world y): nothing at or below it is cut,
// so floors and the ground stay whole. Only fragments nearer the camera than the character are cut.
global uniform vec4 xray_0;
global uniform vec4 xray_1;
global uniform vec4 xray_2;
global uniform vec4 xray_3;
global uniform vec4 xray_feet;

float xray_bayer(vec2 p) {
	int x = int(mod(p.x, 4.0));
	int y = int(mod(p.y, 4.0));
	int i = x + y * 4;
	// 4x4 Bayer matrix, row-major
	float m[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return (m[i] + 0.5) / 16.0;
}

bool xray_slot(vec4 s, float feet, vec2 px, float depth, float wy) {
	if (s.z <= 0.0 || depth >= s.w - 0.3 || wy <= feet + 0.2) {
		return false;
	}
	float d = length(px - s.xy) / s.z;
	if (d >= 1.0) {
		return false;
	}
	// solid core, dithered outer quarter
	return d < 0.75 || xray_bayer(floor(px / 2.0)) < (1.0 - d) / 0.25;
}

// Call first thing in fragment(). screen_px = SCREEN_UV * VIEWPORT_SIZE, depth = -VERTEX.z.
bool xray_cut(vec2 screen_px, float depth, float world_y) {
	if (xray_0.z + xray_1.z + xray_2.z + xray_3.z <= 0.0) {
		return false;
	}
	return xray_slot(xray_0, xray_feet.x, screen_px, depth, world_y)
		|| xray_slot(xray_1, xray_feet.y, screen_px, depth, world_y)
		|| xray_slot(xray_2, xray_feet.z, screen_px, depth, world_y)
		|| xray_slot(xray_3, xray_feet.w, screen_px, depth, world_y);
}
