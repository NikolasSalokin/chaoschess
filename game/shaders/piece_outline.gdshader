shader_type spatial;
render_mode unshaded, cull_front;

uniform vec3 outline_color : source_color = vec3(0.05, 0.045, 0.06);
// Толщина обводки в мире на опорном расстоянии до камеры.
uniform float outline_width = 0.0038;
// На каком расстоянии обводка имеет заданную толщину (камера сверху, y=0.55).
uniform float ref_distance = 0.55;

void vertex() {
	// Постоянная толщина на экране: дальше от камеры — толще смещение.
	float dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	VERTEX += NORMAL * outline_width * clamp(dist / ref_distance, 0.5, 2.0);
}

void fragment() {
	ALBEDO = outline_color;
}