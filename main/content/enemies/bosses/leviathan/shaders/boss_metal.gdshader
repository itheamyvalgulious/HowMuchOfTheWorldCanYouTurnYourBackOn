shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// LEVIATHAN Capital-Ship Aerospace Pressure-Hull PBR Shader (v4)
// Eliminates "bathroom tile / graph-paper UV grid lines"!
// Uses staggered brick-offset aerospace hull plating with subtle hairline micro-seams,
// atmospheric re-entry thermal mottling, dark concave seam AO, and crisp bare-steel chamfer edge wear.

uniform vec4 albedo_color : source_color = vec4(0.21, 0.24, 0.29, 1.0);
uniform float metallic : hint_range(0.0, 1.0) = 0.38;
uniform float roughness_base : hint_range(0.0, 1.0) = 0.56;
uniform float roughness_variation : hint_range(0.0, 1.0) = 0.08;
uniform float brush_strength : hint_range(0.0, 1.0) = 0.24;
uniform vec3 brush_dir = vec3(0.0, 1.0, 0.0);
uniform float grain_scale = 28.0;
uniform float scratch_density : hint_range(0.0, 1.0) = 0.24;
uniform float scratch_scale = 1.0;
uniform vec4 edge_color : source_color = vec4(0.76, 0.80, 0.86, 1.0);
uniform float edge_wear : hint_range(0.0, 1.0) = 0.46;
uniform float edge_power = 3.6;
uniform float oxide_amount : hint_range(0.0, 1.0) = 0.03;
uniform vec4 oxide_color : source_color = vec4(0.04, 0.05, 0.06, 1.0);
uniform float panel_scale = 2.4;
uniform float panel_variation : hint_range(0.0, 1.0) = 0.032;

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
	float fp = clamp(length(fwidth(opos * 42.0)), 0.0, 4.0);
	float detail_fade = 1.0 - smoothstep(0.65, 2.6, fp);

	vec3 bd = normalize(brush_dir + vec3(0.0001, 0.0, 0.0));
	vec3 q = opos * (grain_scale * 2.6);
	q -= bd * dot(q, bd) * 0.84;
	float brush = (vnoise3(q) - 0.5) * detail_fade;
	float pebble = (vnoise3(opos * (grain_scale * 5.6)) - 0.5) * detail_fade;
	float re_entry_mottle = (vnoise3(opos * 1.45) - 0.5);

	// Staggered brick-offset aerospace hull plating (subtle hairline seams & plate-to-plate tonal variation, ZERO bathroom tile grid!)
	vec3 sp_n = normalize(opos + vec3(0.0001));
	float polar_fade = smoothstep(0.96, 0.78, abs(sp_n.z)) * step(1.8, length(opos));
	float lat_u = acos(clamp(sp_n.z, -1.0, 1.0)) * 2.8 * panel_scale;
	float row_idx = floor(lat_u);
	float lon_u = (atan(sp_n.y, sp_n.x) + 3.14159265) * 2.2 * panel_scale + mod(row_idx, 2.0) * 0.5;
	float seam_lat = 1.0 - smoothstep(0.0, 0.016, abs(fract(lat_u) - 0.5));
	float seam_lon = 1.0 - smoothstep(0.0, 0.014, abs(fract(lon_u) - 0.5));
	float panel_seam = max(seam_lat, seam_lon) * detail_fade * polar_fade;
	float tile_id = hash31(floor(vec3(lat_u, lon_u, 1.0))) * polar_fade + 0.5 * (1.0 - polar_fade);

	// Signed screen-space curvature: convex bare-steel wear (+H) vs concave oil-grime AO (-H)
	vec3 dnx = dFdx(NORMAL);
	vec3 dny = dFdy(NORMAL);
	float geom_curv = smoothstep(0.11, 0.54, (length(dnx) + length(dny)) * 2.75);
	float chip = 0.55 + 0.45 * vnoise3(opos * 22.0 + vec3(1.7, 5.3, 9.1));
	float sh_curv = dot(dnx, normalize(dFdx(v_view_pos) + vec3(1e-5))) + dot(dny, normalize(dFdy(v_view_pos) + vec3(1e-5)));
	float crevice = geom_curv * smoothstep(0.03, -0.13, sh_curv);
	float worn = clamp(geom_curv * smoothstep(-0.03, 0.13, sh_curv) * chip * edge_wear, 0.0, 1.0);

	float rough = roughness_base + brush * brush_strength * 0.14 + pebble * 0.045 + (tile_id - 0.5) * 0.05 + re_entry_mottle * 0.07;
	rough = mix(rough, 0.84, crevice * 0.60 + panel_seam * 0.22);
	rough = mix(rough, 0.16, worn * 0.72);

	vec3 base = albedo_color.rgb * (1.0 + (tile_id - 0.5) * panel_variation * 1.8 + brush * brush_strength * 0.13 + pebble * 0.04 + re_entry_mottle * 0.08);
	base = mix(base, vec3(0.015, 0.018, 0.024), panel_seam * 0.24 + crevice * 0.68);
	base = mix(base, edge_color.rgb, worn * 0.72);

	float h_field = brush * brush_strength * 0.28 + pebble * 0.24 - panel_seam * 0.22;
	vec3 dpdx = dFdx(VIEW);
	vec3 dpdy = dFdy(VIEW);
	vec3 surf_grad = normalize(cross(dpdy, NORMAL)) * dFdx(h_field) + normalize(cross(NORMAL, dpdx)) * dFdy(h_field);
	NORMAL = normalize(NORMAL - surf_grad * 0.019);

	ALBEDO = clamp(base, vec3(0.015), vec3(0.60));
	METALLIC = clamp(mix(metallic, 0.94, worn * 0.76) * (1.0 - panel_seam * 0.22), 0.0, 1.0);
	ROUGHNESS = clamp(rough, 0.14, 0.94);
	SPECULAR = mix(0.44, 0.68, worn);
}
