shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Physical Deep-Cavity Military Electro-Optical Sensor Core Shader (v5 Final Master)
// Zero fake painted crescent smudge! Zero 2D bullseye!
// The outer physical transparent curved glass dome (IOR/Clearcoat mesh) handles real 3D studio reflections;
// this inner plane renders a deep pitch-black baffled optical well, 12 precision dark-titanium shutter blades,
// ultra-fine collimator threads, and a compact high-density deep-ruby laser emitter diode.

uniform vec4 glass_color : source_color = vec4(0.005, 0.008, 0.013, 1.0);
uniform vec4 iris_color : source_color = vec4(0.95, 0.05, 0.012, 1.0);
uniform vec4 core_color : source_color = vec4(1.0, 0.36, 0.10, 1.0);
uniform float intensity = 2.25;
uniform float pupil_radius = 0.44;
uniform float blade_count = 12.0;
uniform float ring_frequency = 92.0;
uniform float scan_speed = 0.55;
uniform float seed = 0.3;
uniform float alert = 0.30;
uniform float aperture = 0.38;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	vec3 v_local = normalize(VIEW);
	vec2 p_mid = p - v_local.xy * 0.10;
	vec2 p_deep = p - v_local.xy * 0.24;
	float r = length(p);
	float rm = length(p_mid);
	float rd = length(p_deep);
	float ang_m = atan(p_mid.y, p_mid.x);

	// 12-leaf dark anodized titanium mechanical shutter diaphragm + matte-black threaded anti-glare barrel
	float ap_r = clamp(pupil_radius * mix(1.04, 0.68, clamp(aperture, 0.0, 1.0)), 0.28, 0.52);
	float blade_phase = ang_m * 12.0 + rm * 3.2 + seed;
	float iris_poly = ap_r * (1.0 + 0.014 * cos(ang_m * 12.0 + seed));
	float fw_m = max(fwidth(rm), 0.008);
	float in_pupil = smoothstep(iris_poly + fw_m, iris_poly - fw_m, rm);
	float on_diaphragm = (1.0 - in_pupil) * smoothstep(0.99, 0.88, r);

	float leaf_seam = smoothstep(0.87, 0.99, cos(blade_phase));
	float leaf_bevel = smoothstep(0.72, 0.88, cos(blade_phase)) * (1.0 - leaf_seam);
	float leaf_shade = 0.58 + 0.42 * sin(blade_phase);
	float baffle_threads = pow(0.5 + 0.5 * cos(r * ring_frequency), 10.0) * smoothstep(0.98, 0.56, r);
	vec3 blade_col = vec3(0.024, 0.029, 0.038) * leaf_shade * (1.0 - 0.78 * leaf_seam);
	blade_col += vec3(0.14, 0.17, 0.21) * leaf_bevel * 0.68 + vec3(0.055, 0.068, 0.085) * baffle_threads * 0.50;

	// Deep pitch-black optical cavity + compact precision laser emitter diode (NO fuzzy red gummy ball or painted crescent!)
	float deep_ruby_coat = exp(-pow(rd / max(iris_poly * 0.68, 0.10), 2.0)) * 0.16 * in_pupil;
	float collimator_ring = exp(-pow((rd - iris_poly * 0.78) / 0.014, 2.0)) * 0.34 * in_pupil;
	float laser_diode = exp(-pow(rd / 0.082, 2.0)) * 0.92 * in_pupil;
	float hot_core = exp(-pow(rd / 0.028, 2.0)) * 1.45 * in_pupil;

	// Subtle Dichroic emerald-violet AR coating tint inside the recessed glass objective
	float coat_fres = pow(clamp(rd / max(iris_poly, 0.12), 0.0, 1.0), 2.2) * in_pupil;
	vec3 glass_base = vec3(0.004, 0.007, 0.011) + vec3(0.012, 0.038, 0.036) * coat_fres;

	ALBEDO = mix(glass_base, blade_col, on_diaphragm * 0.95);
	METALLIC = mix(0.10, 0.88, on_diaphragm * 0.85);
	ROUGHNESS = mix(0.025, 0.28, on_diaphragm * 0.75);
	SPECULAR = 0.95;
	CLEARCOAT = 1.0;
	CLEARCOAT_ROUGHNESS = 0.02;

	float eff_int = min(intensity, 2.45);
	vec3 em = iris_color.rgb * (deep_ruby_coat + collimator_ring + laser_diode);
	em += core_color.rgb * hot_core;
	// Subtle internal ruby reflection kissing the inner machined titanium shutter bevels
	float blade_rim = exp(-pow((rm - iris_poly * 1.015) / 0.015, 2.0)) * (0.28 + 0.25 * alert + 0.34 * leaf_bevel);
	em += iris_color.rgb * blade_rim * 0.52;

	EMISSION = em * eff_int * smoothstep(0.99, 0.88, r);
}
