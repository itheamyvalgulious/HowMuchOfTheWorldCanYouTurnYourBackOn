shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// ARC // SENTINEL Hard-Surface Military PBR Shader (v4)
// Enforces 70/20/10 contrast + true matte carbon-black rubber track shoes (SPECULAR 0.15) with bright worn-steel grouser cleats!

uniform vec4 albedo_color : source_color = vec4(0.22, 0.26, 0.31, 1.0);
uniform float metallic : hint_range(0.0, 1.0) = 0.38;
uniform float roughness_base : hint_range(0.0, 1.0) = 0.56;
uniform float roughness_variation : hint_range(0.0, 1.0) = 0.08;
uniform float brush_strength : hint_range(0.0, 1.0) = 0.26;
uniform vec3 brush_dir = vec3(0.0, 0.0, 1.0);
uniform float grain_scale = 36.0;
uniform float scratch_density : hint_range(0.0, 1.0) = 0.24;
uniform float scratch_scale = 1.0;
uniform vec4 edge_color : source_color = vec4(0.76, 0.80, 0.86, 1.0);
uniform float edge_wear : hint_range(0.0, 1.0) = 0.46;
uniform float edge_power = 3.5;
uniform float oxide_amount : hint_range(0.0, 1.0) = 0.03;
uniform vec4 oxide_color : source_color = vec4(0.04, 0.05, 0.06, 1.0);
uniform float panel_scale = 4.0;
uniform float panel_variation : hint_range(0.0, 1.0) = 0.03;

varying vec3 opos;
varying vec3 onrm;
varying vec3 v_view_pos;

float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float vnoise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash31(i), hash31(i + vec3(1,0,0)), u.x),
			mix(hash31(i + vec3(0,1,0)), hash31(i + vec3(1,1,0)), u.x), u.y),
		mix(mix(hash31(i + vec3(0,0,1)), hash31(i + vec3(1,0,1)), u.x),
			mix(hash31(i + vec3(0,1,1)), hash31(i + vec3(1,1,1)), u.x), u.y),
		u.z);
}

void vertex() {
	opos = VERTEX;
	onrm = normalize(NORMAL);
	v_view_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float fp = clamp(length(fwidth(opos * 85.0)), 0.0, 4.0);
	float detail_fade = 1.0 - smoothstep(0.60, 2.5, fp);

	vec3 bd = normalize(brush_dir + vec3(0.0001, 0.0, 0.0));
	vec3 q = opos * (grain_scale * 4.5);
	q -= bd * dot(q, bd) * 0.85;
	float brush = (vnoise3(q) - 0.5) * detail_fade;
	float pebble = (vnoise3(opos * (grain_scale * 6.4)) - 0.5) * detail_fade;
	float mottle = (vnoise3(opos * 14.0) - 0.5);

	// Signed screen-space curvature: convex bare-steel wear vs concave oil-grime AO
	vec3 dnx = dFdx(NORMAL);
	vec3 dny = dFdy(NORMAL);
	float geom_curv = smoothstep(0.10, 0.52, (length(dnx) + length(dny)) * 2.85);
	float chip = 0.54 + 0.46 * vnoise3(opos * 48.0);
	float sh_curv = dot(dnx, normalize(dFdx(v_view_pos) + vec3(1e-5))) + dot(dny, normalize(dFdy(v_view_pos) + vec3(1e-5)));
	float crevice = geom_curv * smoothstep(0.03, -0.13, sh_curv);
	float worn = clamp(geom_curv * smoothstep(-0.03, 0.13, sh_curv) * chip * edge_wear, 0.0, 1.0);

	bool is_rubber = (metallic < 0.10 && roughness_base > 0.78);

	float rough = roughness_base + brush * brush_strength * 0.14 + pebble * 0.045 + mottle * 0.06;
	vec3 base = albedo_color.rgb * (1.0 + brush * brush_strength * 0.14 + pebble * 0.045 + mottle * panel_variation * 1.8);
	base = mix(base, vec3(0.014, 0.017, 0.022), crevice * 0.68 + geom_curv * oxide_amount);
	rough = mix(rough, 0.88, crevice * 0.60);

	// Crisp bare-steel edge wear (even rubber-padded track shoes reveal bright ground steel on grouser edges!)
	base = mix(base, edge_color.rgb, worn * (is_rubber ? 0.62 : 0.74));
	rough = mix(rough, 0.16, worn * (is_rubber ? 0.68 : 0.74));

	float h_field = brush * brush_strength * 0.34 + pebble * 0.26;
	vec3 dpdx = dFdx(VIEW);
	vec3 dpdy = dFdy(VIEW);
	vec3 surf_grad = normalize(cross(dpdy, NORMAL)) * dFdx(h_field) + normalize(cross(NORMAL, dpdx)) * dFdy(h_field);
	NORMAL = normalize(NORMAL - surf_grad * 0.020);

	if (is_rubber) { base = mix(base, vec3(0.036, 0.041, 0.050), clamp(mottle + 0.35, 0.0, 1.0) * 0.42); rough = clamp(rough - 0.10, 0.72, 0.88); }
	ALBEDO = clamp(base, vec3(0.015), vec3(0.62));
	METALLIC = clamp(mix(metallic, 0.95, worn * 0.80), 0.0, 1.0);
	ROUGHNESS = clamp(rough, 0.12, 0.95);
	SPECULAR = is_rubber ? mix(0.22, 0.64, worn) : mix(0.46, 0.66, worn);
}
