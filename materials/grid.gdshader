shader_type spatial;
// World-space grid, so floors, walls and boxes show a 1 m grid at any size.

uniform vec3 base_color : source_color = vec3(0.35, 0.37, 0.4);
uniform vec3 line_color : source_color = vec3(0.55, 0.58, 0.62);
uniform float cell_size = 1.0;
uniform float line_width = 1.5;
uniform float roughness_value = 0.85;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	vec3 n = abs(world_normal);
	vec2 uv;
	if (n.y > n.x && n.y > n.z) {
		uv = world_pos.xz;
	} else if (n.x > n.z) {
		uv = world_pos.zy;
	} else {
		uv = world_pos.xy;
	}
	uv /= cell_size;
	vec2 grid = abs(fract(uv - 0.5) - 0.5) / max(fwidth(uv), vec2(0.0001));
	float line = 1.0 - min(min(grid.x, grid.y) / line_width, 1.0);
	ALBEDO = mix(base_color, line_color, line);
	ROUGHNESS = roughness_value;
}
