shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// Полупрозрачная шахматная плита одного слоя 8x8 (для 3D-режима).
uniform vec3 light_color : source_color = vec3(0.72, 0.78, 0.95);
uniform vec3 dark_color : source_color = vec3(0.16, 0.19, 0.38);
uniform vec3 line_color : source_color = vec3(0.55, 0.63, 0.95);
uniform float parity_offset = 0.0;
uniform float alpha = 0.10;

void fragment() {
	vec2 g = UV * 8.0;
	vec2 cell = floor(g);
	float parity = mod(cell.x + cell.y + parity_offset, 2.0);
	vec3 col = mix(light_color, dark_color, parity);
	vec2 f = fract(g);
	float line = 0.0;
	line += step(f.x, 0.05) + step(0.95, f.x);
	line += step(f.y, 0.05) + step(0.95, f.y);
	line = clamp(line, 0.0, 1.0);
	col = mix(col, line_color, line * 0.8);
	ALBEDO = col;
	ALPHA = clamp(alpha + line * 0.18, 0.0, 1.0);
}
