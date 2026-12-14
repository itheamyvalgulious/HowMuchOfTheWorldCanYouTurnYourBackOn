shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Unified Aethel Global Master Hard-Surface Military PBR Shader (v4)
// Enforces 70/20/10 Military Value & Roughness Contrast:
//   Mode 0.0: Coated Military Ceramic-Slate Armor (Roughness 0.54-0.64, crisp bare-steel +H edge wear @ 0.15, dark -H crevice oil AO @ 0.84)
//   Mode 1.0: Machined Structural Gunmetal / Anodized Alloy (Directional CNC brush + lathe turning, Roughness 0.28-0.42)
//   Mode 2.0: Vulcanized Carbon-Black Rubber / Ballistic Kevlar Weave (Deep linear black floor 0.007, SPECULAR 0.14, Roughness 0.88-0.95)
//   Mode 3.0: Mirror-Chrome Hydraulic Shafts / Ground Tungsten Edges (SPECULAR 0.72, Metallic 0.98, Roughness 0.06-0.14)

uniform vec4 coating : source_color = vec4(0.22, 0.25, 0.30, 1.0);
uniform vec4 edge_tint : source_color = vec4(0.76, 0.80, 0.85, 1.0);
uniform vec4 grime_tint : source_color = vec4(0.018, 0.022, 0.028, 1.0);
uniform float metalness : hint_range(0.0, 1.0) = 0.36;
uniform float finish_roughness : hint_range(0.04, 0.96) = 0.56;
uniform float surface_mode : hint_range(0.0, 3.0) = 0.0;
uniform float edge_wear : hint_range(0.0, 1.2) = 0.48;
uniform float normal_strength : hint_range(0.0, 1.0) = 0.34;
uniform float clearcoat_amt : hint_range(0.0, 1.0) = 0.02;

varying vec3 v_obj_pos;
varying vec3 v_obj_nrm;
varying vec3 v_view_pos;

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
	vec3 cell = floor(p);
	vec3 u = fract(p);
	u = u * u * (3.0 - 2.0 * u);
	return mix(
		mix(mix(hash31(cell), hash31(cell + vec3(1.0, 0.0, 0.0)), u.x),
			mix(hash31(cell + vec3(0.0, 1.0, 0.0)), hash31(cell + vec3(1.0, 1.0, 0.0)), u.x), u.y),
		mix(mix(hash31(cell + vec3(0.0, 0.0, 1.0)), hash31(cell + vec3(1.0, 0.0, 1.0)), u.x),
			mix(hash31(cell + vec3(0.0, 1.0, 1.0)), hash31(cell + vec3(1.0, 1.0, 1.0)), u.x), u.y),
		u.z
	);
}

void vertex() {
	v_obj_pos = VERTEX;
	v_obj_nrm = normalize(NORMAL);
	v_view_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 p = v_obj_pos;
	float fp = clamp(length(fwidth(p * 95.0)), 0.0, 4.0);
	float detail_fade = 1.0 - smoothstep(0.60, 2.5, fp);

	// Signed screen-space mean curvature: convex chamfers (+H) vs concave seams (-H)
	vec3 dnx = dFdx(NORMAL);
	vec3 dny = dFdy(NORMAL);
	vec3 dvx = dFdx(v_view_pos);
	vec3 dvy = dFdy(v_view_pos);
	float curv_mag = (length(dnx) + length(dny)) * 2.85;
	float signed_h = dot(dnx, normalize(dvx + vec3(1e-5))) + dot(dny, normalize(dvy + vec3(1e-5)));
	float convex_mask = smoothstep(0.09, 0.50, curv_mag) * smoothstep(-0.03, 0.13, signed_h);
	float concave_ao = smoothstep(0.07, 0.48, curv_mag) * smoothstep(0.03, -0.13, signed_h);

	float chip_mask = 0.52 + 0.48 * noise3(p * 64.0);
	float micro_scratch = pow(noise3(p * vec3(185.0, 32.0, 185.0)), 6.0) * detail_fade;
	float worn = clamp((convex_mask * chip_mask + micro_scratch * 0.16) * edge_wear, 0.0, 1.0);
	float grime = clamp(concave_ao * (0.68 + 0.32 * noise3(p * 36.0)), 0.0, 1.0);

	vec3 base_col = coating.rgb;
	float rough = finish_roughness;
	float met = metalness;
	float spec_lvl = 0.48;
	float h_field = 0.0;

	if (surface_mode < 0.5) {
		// 70% Primary Matte Military Ceramic-Coated Armor + High-Contrast Bare-Steel Chamfer Wear
		float micro_pebble = (noise3(p * 215.0) - 0.5) * detail_fade;
		float med_mottle = (noise3(p * 18.0) - 0.5);
		float fine_oxide = (noise3(p * 72.0) - 0.5) * detail_fade;
		h_field = micro_pebble * 0.34 + fine_oxide * 0.16 - micro_scratch * 0.28;
		base_col *= (1.0 + 0.042 * micro_pebble + 0.048 * med_mottle);
		rough = clamp(rough + 0.075 * med_mottle + 0.045 * micro_pebble, 0.26, 0.88);
		// Deep concave crevice oil-grime AO
		base_col = mix(base_col, grime_tint.rgb, grime * 0.68);
		rough = mix(rough, 0.86, grime * 0.60);
		met = mix(met, 0.06, grime * 0.55);
		// Crisp convex chamfer bare-steel wear (strong roughness contrast: matte 0.58 -> polished steel 0.15!)
		base_col = mix(base_col, edge_tint.rgb, worn * 0.76);
		met = mix(met, 0.95, worn * 0.82);
		rough = mix(rough, 0.15, worn * 0.76);
		spec_lvl = mix(0.42, 0.68, worn);
	} else if (surface_mode < 1.5) {
		// 20% Machined Structural Gunmetal & Anodized Alloys
		float brush = (noise3(p * vec3(260.0, 34.0, 260.0)) - 0.5) * detail_fade;
		float fine_turn = sin((p.y * 360.0 + p.x * 68.0)) * 0.34 * detail_fade;
		h_field = brush * 0.42 + fine_turn * 0.16;
		base_col *= (1.0 + 0.065 * brush);
		base_col = mix(base_col, grime_tint.rgb, grime * 0.60);
		base_col = mix(base_col, edge_tint.rgb, worn * 0.64);
		rough = clamp(rough + 0.055 * brush + grime * 0.28 - worn * 0.16, 0.12, 0.86);
		met = clamp(mix(met, 0.94, worn * 0.60) * (1.0 - grime * 0.25), 0.0, 1.0);
		spec_lvl = 0.54;
	} else if (surface_mode < 2.5) {
		// Ultra-Matte Vulcanized Carbon-Black Rubber / Ballistic Kevlar Weave (ZERO grey sky wash!)
		float fp_w = clamp(length(fwidth(p * 340.0)), 0.0, 4.0);
		float wf = 1.0 - smoothstep(0.45, 1.85, fp_w);
		vec2 uv_ar = (abs(v_obj_nrm.y) > 0.72 ? p.xz : (abs(v_obj_nrm.x) > 0.72 ? p.zy : p.xy)) * 560.0;
		vec2 cell_ar = floor(uv_ar);
		float twill = mod(cell_ar.x + floor(cell_ar.y * 0.5), 2.0);
		float rubber_grain = (noise3(p * 185.0) - 0.5) * detail_fade;
		h_field = (twill - 0.5) * 0.24 * wf + rubber_grain * 0.28;
		base_col *= (1.0 + (twill - 0.5) * 0.06 * wf + rubber_grain * 0.05);
		base_col = mix(base_col, grime_tint.rgb * 0.6, grime * 0.48);
		base_col = mix(base_col, edge_tint.rgb * 0.45, worn * 0.18);
		float dust_mottle = smoothstep(-0.15, 0.45, noise3(p * 11.0) - 0.12);
		base_col = mix(base_col, vec3(0.036, 0.041, 0.049), dust_mottle * 0.45);
		rough = clamp(rough - 0.08 + (twill - 0.5) * 0.05 * wf + rubber_grain * 0.05 - dust_mottle * 0.06, 0.72, 0.88);
		met = 0.03;
		spec_lvl = 0.22;
	} else {
		// 10% Precision Mirror-Chrome Hydraulic Pistons & Ground Tungsten Edges
		float lathe = sin(p.y * 410.0) * 0.30 * detail_fade;
		float micro = (noise3(p * 230.0) - 0.5) * detail_fade;
		h_field = lathe * 0.20 + micro * 0.15;
		base_col = mix(base_col, edge_tint.rgb, worn * 0.42);
		rough = clamp(rough + 0.024 * micro, 0.05, 0.28);
		met = clamp(met, 0.92, 1.0);
		spec_lvl = 0.74;
	}

	vec3 dpdx = dFdx(VIEW);
	vec3 dpdy = dFdy(VIEW);
	vec3 surf_grad = normalize(cross(dpdy, NORMAL)) * dFdx(h_field) + normalize(cross(NORMAL, dpdx)) * dFdy(h_field);
	NORMAL = normalize(NORMAL - surf_grad * (normal_strength * 0.078));

	ALBEDO = clamp(base_col, vec3(0.014), surface_mode > 2.5 ? vec3(0.84) : vec3(0.62));
	METALLIC = clamp(met, 0.0, 1.0);
	ROUGHNESS = rough;
	SPECULAR = spec_lvl;
	CLEARCOAT = surface_mode > 1.5 && surface_mode < 2.5 ? 0.0 : clearcoat_amt;
	CLEARCOAT_ROUGHNESS = 0.32;
}
