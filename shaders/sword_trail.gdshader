shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, fog_disabled;

uniform vec4 glow_color : source_color = vec4(1.0, 0.78, 0.2, 1.0);
uniform float emission_strength : hint_range(0.0, 20.0) = 4.0;
uniform float alpha_power : hint_range(0.2, 4.0) = 1.4;

void fragment() {
	float along = 1.0 - UV.x; // 沿轨迹方向衰减
	along = clamp(along, 0.0, 1.0);

	float alpha = COLOR.a * pow(along, alpha_power) * glow_color.a;
	vec3 c = glow_color.rgb * COLOR.rgb;

	ALBEDO = c;
	EMISSION = c * emission_strength;
	ALPHA = alpha;
}