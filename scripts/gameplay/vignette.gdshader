shader_type canvas_item;

// Subtle cinematic vignette over the 3D viewport (sits below the UI layer).
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.24;
uniform float vignette_softness : hint_range(0.1, 1.0) = 0.58;
uniform vec3 tint : source_color = vec3(0.07, 0.05, 0.03);

void fragment() {
	vec2 centered = UV * 2.0 - 1.0;
	centered.x *= 0.85;
	float dist = length(centered);
	float edge = smoothstep(1.0 - vignette_softness, 1.38, dist);
	COLOR = vec4(tint, edge * vignette_strength);
}
