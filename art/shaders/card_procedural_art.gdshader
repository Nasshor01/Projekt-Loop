shader_type canvas_item;
// Procedural card illustration used when a card has no artwork yet.
// Pixelated to sit with the pixel-art card frames.
uniform vec4 col_sky : source_color = vec4(0.25, 0.05, 0.05, 1.0);
uniform vec4 col_glow : source_color = vec4(1.0, 0.55, 0.2, 1.0);
uniform vec4 col_ground : source_color = vec4(0.06, 0.04, 0.05, 1.0);
uniform sampler2D icon_tex : filter_nearest;
uniform float icon_scale = 0.62;
uniform float seed = 0.0;
uniform float rays = 0.0;        // 1 = holy light rays
uniform float pixel_res = 72.0;  // virtual pixel grid width
uniform float aspect = 1.4;      // width / height of the rect

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed * 13.7) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int i = 0; i < 4; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; } return v; }

void fragment() {
	vec2 grid = vec2(pixel_res, pixel_res / aspect);
	vec2 uv = (floor(UV * grid) + 0.5) / grid;
	vec2 c = uv - vec2(0.5, 0.48);
	c.x *= aspect;
	float t = TIME * 0.04;
	// sky gradient + drifting clouds
	vec3 col = mix(col_sky.rgb * 1.35, col_sky.rgb * 0.45, uv.y);
	float cl = fbm(vec2(uv.x * 3.0 + t + seed, uv.y * 2.0));
	col = mix(col, col_sky.rgb * 1.8 + 0.05, smoothstep(0.55, 0.8, cl) * 0.45 * (1.0 - uv.y));
	// central glow
	float d = length(c);
	col += col_glow.rgb * pow(max(0.0, 1.0 - d * 1.6), 2.2) * 0.9;
	// light rays
	if (rays > 0.5) {
		float ang = atan(c.y, c.x);
		float r = pow(abs(sin(ang * 7.0 + seed + TIME * 0.15)), 8.0) * smoothstep(0.75, 0.05, d);
		col += col_glow.rgb * r * 0.35;
	}
	// rugged horizon silhouette
	float h = 0.78 + (fbm(vec2(uv.x * 4.0 + seed * 3.0, 1.0)) - 0.5) * 0.18;
	float ground = step(h, uv.y);
	col = mix(col, col_ground.rgb, ground);
	// embers / motes
	float m = step(0.985, hash(floor(uv * grid) + floor(TIME * 2.0 + hash(floor(uv * grid)) * 10.0)));
	col += col_glow.rgb * m * 0.6 * (1.0 - ground);
	// icon with drop shadow + outline glow
	vec2 iuv = (c / icon_scale) * vec2(1.0, 1.0) + 0.5;
	iuv.y -= 0.02 * sin(TIME * 1.2 + seed);
	if (iuv.x > 0.0 && iuv.x < 1.0 && iuv.y > 0.0 && iuv.y < 1.0) {
		vec4 sh = texture(icon_tex, iuv - vec2(-0.035, -0.045));
		col = mix(col, col * 0.25, sh.a * 0.75);
		vec4 ic = texture(icon_tex, iuv);
		col = mix(col, ic.rgb * 1.08, ic.a);
	}
	// vignette
	vec2 vv = UV - 0.5;
	col *= 1.0 - dot(vv, vv) * 1.1;
	COLOR = vec4(col, 1.0);
}
