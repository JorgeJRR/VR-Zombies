shader_type sky;
render_mode use_debanding;
// Sky gradient, sun and a soft layer of drifting cumulus clouds.
// The clouds are part of the sky, so they always sit behind the world.

uniform vec3 sky_top_color : source_color = vec3(0.23, 0.43, 0.76);
uniform vec3 sky_horizon_color : source_color = vec3(0.68, 0.77, 0.88);
uniform vec3 ground_horizon_color : source_color = vec3(0.6, 0.66, 0.72);
uniform vec3 ground_bottom_color : source_color = vec3(0.2, 0.2, 0.22);
uniform float clouds_enabled : hint_range(0.0, 1.0) = 1.0;
// 0 = clear sky, 1 = overcast.
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_scale = 0.16;
uniform vec2 wind = vec2(0.0018, 0.001);
// 1 = raymarched volumetric clouds instead of the flat layer (much heavier on the GPU).
uniform float volumetric : hint_range(0.0, 1.0) = 0.0;
const float VOLUME_BASE = 1.4;
const float VOLUME_TOP = 2.0;

// Tiling noise texture (made by cloud_dome.gd). Sampling a texture keeps the clouds smooth
// on mobile GPUs, where maths-based noise breaks up at low precision.
uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;

float fbm(vec2 p) {
	float value = texture(cloud_noise, p).r * 0.62;
	value += texture(cloud_noise, p * 2.7 + vec2(0.37, 0.71)).r * 0.28;
	value += texture(cloud_noise, p * 7.1 + vec2(0.13, 0.29)).r * 0.1;
	return value;
}

// Cloud density at a point in the volumetric layer (kilometres).
float volume_density(vec3 pos, vec2 drift, float edge) {
	float height = (pos.y - VOLUME_BASE) / (VOLUME_TOP - VOLUME_BASE);
	if (height < 0.0 || height > 1.0) {
		return 0.0;
	}
	// Flat bottoms, rounded tops: higher up, only the thickest parts of the noise are cloud.
	float profile = smoothstep(0.0, 0.06, height);
	float n = fbm(pos.xz * 0.16 + drift);
	float detail = texture(cloud_noise, pos.xz * 1.3 + vec2(height * 0.2)).r;
	return clamp((n - edge - height * height * 0.3 - (detail - 0.5) * 0.06) * 7.0, 0.0, 1.0) * profile;
}


vec4 volumetric_clouds(vec3 dir, vec3 camera_km, vec3 sun_dir, vec3 sun_color, vec2 drift, float edge, float jitter) {
	if (abs(dir.y) < 0.002) {
		return vec4(0.0, 0.0, 0.0, 1.0);
	}
	float t_base = (VOLUME_BASE - camera_km.y) / dir.y;
	float t_top = (VOLUME_TOP - camera_km.y) / dir.y;
	float t0 = max(min(t_base, t_top), 0.0);
	float t1 = max(t_base, t_top);
	if (t1 <= 0.0) {
		return vec4(0.0, 0.0, 0.0, 1.0);
	}
	t1 = min(t1, t0 + 9.0);
	const int STEPS = 24;
	float dt = (t1 - t0) / float(STEPS);
	float transmittance = 1.0;
	vec3 light = vec3(0.0);
	for (int i = 0; i < STEPS; i++) {
		float t = t0 + (float(i) + jitter) * dt;
		vec3 pos = camera_km + dir * t;
		float d = volume_density(pos, drift, edge);
		if (d > 0.01) {
			float toward_sun = volume_density(pos + sun_dir * 0.18, drift, edge)
					+ volume_density(pos + sun_dir * 0.45, drift, edge);
			float shadow = exp(-toward_sun * 1.8);
			float height = (pos.y - VOLUME_BASE) / (VOLUME_TOP - VOLUME_BASE);
			vec3 ambient = mix(vec3(0.42, 0.47, 0.58), vec3(0.75, 0.8, 0.9), height);
			vec3 c = ambient + sun_color * shadow * 0.85;
			// Far clouds fade into the haze.
			c = mix(c, sky_horizon_color, clamp(t / 14.0, 0.0, 0.8));
			float a = 1.0 - exp(-d * dt * 4.0);
			light += transmittance * a * c;
			transmittance *= 1.0 - a;
			if (transmittance < 0.03) {
				break;
			}
		}
	}
	float fade = 1.0 - clamp((t0 - 6.0) / 8.0, 0.0, 1.0);
	return vec4(light * fade, mix(1.0, transmittance, fade));
}


void sky() {
	vec3 dir = EYEDIR;
	float h = dir.y;
	vec3 col;
	if (h >= 0.0) {
		col = mix(sky_horizon_color, sky_top_color, pow(clamp(h, 0.0, 1.0), 0.55));
	} else {
		col = mix(ground_horizon_color, ground_bottom_color, clamp(-h * 5.0, 0.0, 1.0));
	}

	vec3 sun_dir = vec3(0.0, 1.0, 0.0);
	vec3 sun_color = vec3(1.0, 0.96, 0.88);
	float sun_dot = 0.0;
	if (LIGHT0_ENABLED) {
		sun_dir = LIGHT0_DIRECTION;
		sun_color = LIGHT0_COLOR;
		sun_dot = max(dot(dir, sun_dir), 0.0);
		// Glow around the sun and a crisp disk.
		col += sun_color * (pow(sun_dot, 12.0) * 0.18 + pow(sun_dot, 180.0) * 0.5);
		col = mix(col, sun_color * 4.0, smoothstep(0.99955, 0.9998, sun_dot));
	}

	// Cheap version for the reflection cubemap: no clouds there.
	vec2 drift = fract(TIME * wind);
	if (volumetric > 0.5 && clouds_enabled > 0.5 && !AT_CUBEMAP_PASS) {
		float jitter = fract(sin(dot(SCREEN_UV, vec2(12.9898, 78.233))) * 43758.5453);
		vec4 v = volumetric_clouds(dir, POSITION * 0.001, sun_dir, sun_color, drift,
				1.0 - cloud_coverage, jitter);
		col = col * v.a + v.rgb;
	} else if (h > 0.0 && clouds_enabled > 0.5 && !AT_CUBEMAP_PASS) {
		// Project the view ray onto a flat cloud layer, so clouds shrink towards the horizon.
		vec2 uv = dir.xz / (h + 0.12) * cloud_scale;
		uv += drift;
		float shape = fbm(uv);
		float edge = 1.0 - cloud_coverage;
		float density = smoothstep(edge - 0.08, edge + 0.22, shape);
		// Light: a cloud is brighter where it thins out towards the sun.
		float towards_sun = fbm(uv + sun_dir.xz * 0.04);
		float lit = clamp(0.62 + (shape - towards_sun) * 3.2, 0.0, 1.0);
		vec3 shadow_color = mix(vec3(0.55, 0.6, 0.7), sky_horizon_color, 0.25);
		vec3 cloud_color = mix(shadow_color, vec3(1.0, 0.99, 0.97) * (0.6 + sun_color * 0.4), lit);
		// Bright rim when the sun is behind the cloud.
		cloud_color += sun_color * pow(sun_dot, 8.0) * (1.0 - density) * 0.6;
		// Fade out near the horizon, where they would get tiny and noisy.
		float fade = smoothstep(0.02, 0.22, h);
		col = mix(col, cloud_color, density * fade * 0.94);
	}
	COLOR = col;
}
