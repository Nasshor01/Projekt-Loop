shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;
// Overlay drawn on top of the ruins' pixel-art stone (GeometryInstance3D.material_overlay).
// mode: 1 = snow cover, 2 = molten cracks + soot, 3 = moss & damp, 4 = void rifts
uniform int mode = 1;
uniform float strength = 1.0;

float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n2(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int i = 0; i < 4; i++) { v += a * n2(p); p *= 2.07; a *= 0.5; } return v; }
// quantise to the pixel-art texel grid so the overlay doesn't look smooth/"cheap"
vec2 px(vec2 p) { return floor(p * 16.0) / 16.0; }

varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 q = px(wpos.xz + wpos.y * vec2(0.37, 0.21));
	float n = fbm(q * 0.9);
	float up = clamp(wnrm.y, 0.0, 1.0);
	if (mode == 1) {
		float a = smoothstep(0.6, 0.78, up * 0.3 + n * 0.8) * 0.8;
		ALBEDO = mix(vec3(0.62, 0.68, 0.78), vec3(0.86, 0.9, 0.97), n);
		ROUGHNESS = 0.85;
		ALPHA = a * strength;
	} else if (mode == 2) {
		float c = 1.0 - abs(fbm(q * 0.75 + 3.1) * 2.0 - 1.0);
		float crack = smoothstep(0.94, 0.985, c) * smoothstep(0.35, 0.6, n);
		float soot = smoothstep(0.5, 0.8, n) * 0.5;
		float pulse = 0.75 + 0.25 * sin(TIME * 2.0 + wpos.x * 0.7);
		ALBEDO = mix(vec3(0.03, 0.02, 0.02), vec3(1.0, 0.45, 0.1), crack);
		EMISSION = vec3(1.0, 0.32, 0.05) * crack * 2.0 * pulse;
		ALPHA = max(crack, soot) * strength;
	} else if (mode == 3) {
		float moss = smoothstep(0.55, 0.75, n + up * 0.2);
		float damp = smoothstep(0.3, 0.6, n) * 0.35;
		ALBEDO = mix(vec3(0.1, 0.16, 0.06), vec3(0.22, 0.34, 0.1), n);
		ROUGHNESS = 0.95;
		ALPHA = max(moss * 0.9, damp) * strength;
	} else {
		float c = 1.0 - abs(fbm(q * 0.8 + 7.7) * 2.0 - 1.0);
		float rift = smoothstep(0.95, 0.985, c) * smoothstep(0.4, 0.65, n);
		float shade = smoothstep(0.5, 0.8, n) * 0.45;
		ALBEDO = mix(vec3(0.05, 0.03, 0.08), vec3(0.8, 0.45, 1.0), rift);
		EMISSION = vec3(0.6, 0.28, 1.0) * rift * 1.5;
		ALPHA = max(rift, shade) * strength;
	}
}
