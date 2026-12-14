shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Unified Aethel F-117 / Armored Core RAM Stealth Metamaterial Shader (v5 Final Master)
// 100% eliminates aliased white dashed border lines & high-frequency salt-and-pepper dandruff noise!
// Delivers smooth band-limited F-117 radar-absorbent carbon-ceramic matte finish + subtle anti-aliased titanium micro-bevels.

uniform vec4 base_color : source_color = vec4(0.14, 0.17, 0.21, 1.0);
uniform vec4 edge_color : source_color = vec4(1.0, 0.22, 0.045, 1.0);
uniform float metallic_value = 0.30;
uniform float roughness_value = 0.62;
uniform float edge_width = 0.022;
uniform float edge_gain = 0.0;
uniform float style = 0.0;
uniform float bump_strength = 0.014;

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
uniform vec4 fx_tint : source_color = vec4(0.14, 0.17, 0.21, 1.0);
uniform float fx_seed = 0.0;
uniform float fx_edge = 0.45;
uniform float fx_phase = 0.0;
uniform float fx_signal = 0.0;
#else
instance uniform vec4 fx_tint : source_color = vec4(0.14, 0.17, 0.21, 1.0);
instance uniform float fx_seed = 0.0;
instance uniform float fx_edge = 0.45;
instance uniform float fx_phase = 0.0;
instance uniform float fx_signal = 0.0;
#endif

varying vec3 l_nrm;
varying vec3 l_pos;
varying vec3 v_view_pos;
varying float v_inst_hash;

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x),
		mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x),
		mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

void vertex() {
	l_nrm = normalize(NORMAL);
	l_pos = VERTEX;
	v_view_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 sig_v = vec3(
		length(MODEL_MATRIX[0].xyz) * 19.3 + MODEL_MATRIX[0].y * 7.1,
		length(MODEL_MATRIX[1].xyz) * 23.7 + MODEL_MATRIX[1].z * 11.3,
		length(MODEL_MATRIX[2].xyz) * 31.1 + abs(MODEL_MATRIX[3].y) * 13.7
	);
	v_inst_hash = hash13(floor(sig_v * 40.0 + 0.5));
}

void fragment() {
	float seed_val = fx_seed > 0.0001 ? fract(sin(fx_seed * 91.73 + 1.7) * 43758.5453) : v_inst_hash;
	float border = min(min(UV.x, 1.0 - UV.x), min(UV.y, 1.0 - UV.y));
	float facing = smoothstep(0.32, 0.90, abs(l_nrm.z));

	// Strictly band-limited screen-space curvature + fwidth-antialiased bevel (ZERO white dashed jaggies!)
	vec3 dnx = dFdx(NORMAL);
	vec3 dny = dFdy(NORMAL);
	float curv_mag = (length(dnx) + length(dny)) * 2.15;
	float sh_curv = dot(dnx, normalize(dFdx(v_view_pos) + vec3(1e-5))) + dot(dny, normalize(dFdy(v_view_pos) + vec3(1e-5)));
	float convex_curv = smoothstep(0.18, 0.68, curv_mag) * smoothstep(0.0, 0.16, sh_curv);
	float concave_ao = smoothstep(0.10, 0.52, curv_mag) * smoothstep(0.02, -0.14, sh_curv);
	float fw_b = max(fwidth(border) * 1.6, 0.012);
	float uv_bevel = (1.0 - smoothstep(0.018 - fw_b * 0.5, 0.018 + fw_b, border)) * (1.0 - style) * (1.0 - facing * 0.72);
	float bevel_mask = clamp(max(convex_curv * 0.65, uv_bevel * 0.60), 0.0, 1.0);

	// Smooth low-frequency carbon-ceramic mottling (ZERO high-frequency salt-and-pepper sparkle!)
	float fp = clamp(length(fwidth(l_pos * 55.0)), 0.0, 4.0);
	float df = 1.0 - smoothstep(0.45, 1.6, fp);
	float mottle = (vnoise(l_pos * 24.0) - 0.5);
	float micro_sheen = (vnoise(l_pos * 72.0) - 0.5) * df;

	vec3 shard_col = base_color.rgb;
	float met = metallic_value;
	float rough = roughness_value;
	if (style < 0.5) {
		#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		if (seed_val < 0.14) {
			shard_col = vec3(0.145, 0.168, 0.198); // Subdued Tactical Slate ID blade (never chalk-white!)
			met = 0.24;
			rough = 0.58;
		} else if (seed_val < 0.52) {
			shard_col = vec3(0.046, 0.054, 0.066); // F-117 RAM Stealth Basalt blade
			met = 0.28;
			rough = 0.65;
		} else {
			shard_col = vec3(0.076, 0.090, 0.110) * (0.94 + 0.12 * seed_val); // Primary Stealth Charcoal-Slate blade
			met = 0.34;
			rough = 0.61;
		}
		#else
		shard_col = mix(base_color.rgb, fx_tint.rgb, 0.94);
		rough = 0.62;
		met = 0.32;
		#endif
	}

	// Restrained dark-titanium bevel wear (subtle metallic sheen, zero white outline!)
	vec3 edge_metal = vec3(0.30, 0.35, 0.41);
	vec3 col = shard_col * (1.0 + 0.05 * mottle + 0.025 * micro_sheen);
	col = mix(col, vec3(0.016, 0.020, 0.026), concave_ao * 0.55);
	col = mix(col, edge_metal, bevel_mask * (0.48 * (1.0 - style) + 0.28 * style));
	rough = clamp(rough + 0.04 * mottle + concave_ao * 0.20 - bevel_mask * 0.24, 0.24, 0.88);
	met = clamp(mix(met, 0.78, bevel_mask * 0.55), 0.0, 1.0);

	ALBEDO = clamp(col, vec3(0.016), vec3(0.58));
	METALLIC = met;
	ROUGHNESS = rough;
	SPECULAR = mix(0.36, 0.56, bevel_mask);

	// Zero orange edge glow at idle; ignites cleanly during teleport/charge phase
	float rim_e = (1.0 - smoothstep(0.0, edge_width + fw_b, border)) * (1.0 - facing * 0.5);
	float glow = rim_e * (edge_gain + fx_phase * 2.6 + fx_signal * 1.4) * fx_edge * (1.0 - style);
	EMISSION = edge_color.rgb * max(glow, 0.0);
}
