shader_type canvas_item;
render_mode unshaded;
// Surface of the Host. Uses the same wet-arm and sleeve encoding as MapView.
// The vessel connection rules below follow map.gdshader to preserve valve
// behavior under every visual style. Nothing in this layer writes game state.
// tex_color (linear)  : rgb = tissue base colour per cell
// tex_mask  (linear)  : r = cartilage wall, g = infection, b = nutrient amount, a = body (solid ground)
// tex_cell  (nearest) : r = tissue type | (takes_blood << 3) | (sleeve port dirs << 4),
//                       g = vessel type | (valve_closed << 2) | (closed valve: arms that still have blood << 3,
//                           one bit per direction +x, -x, +y, -y) | (valve: upstream arm is -x / -y << 7),
//                       b = network distance (255 = not connected; a closed valve gets the distance of
//                           its wet side + 1, so the pulse runs up to the gate), a = stress * 100

// GLES3 can expose only 16 texture units. Godot 4.7.2 reserves unit 0
// and 9..15 for 2D textures. Keep exactly eight field samplers. A ninth
// sampler may silently read the white specular map instead of the coast.
uniform sampler2D shore : filter_linear, repeat_disable; // edge distance, organs, vessels, necrosis
uniform sampler2D nacre : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_valve : filter_nearest, repeat_disable;
uniform sampler2D tex_color : filter_linear, repeat_disable;
uniform sampler2D tex_mask : filter_linear, repeat_disable;
uniform sampler2D tex_cell : filter_nearest, repeat_disable;
// Painted tiles (1 tile = 16 x 16 cells): nutrient granules and mould.
uniform sampler2D tex_nutrient : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D tex_mould : source_color, repeat_enable, filter_linear_mipmap;
uniform vec2 grid_size = vec2(72.0, 56.0);
uniform float margin = 16.0;
uniform float time_s = 0.0;
uniform float beat_clock = 0.0;
uniform float show_grid = 0.0;
uniform vec2 hover = vec2(-100.0, -100.0);
uniform float motion = 1.0;
uniform float high_contrast = 0.0;
// Antibiotic wash: seconds since use (-1 = off); a mint front sweeps out along the network
// distance. wash_flat (0..1) is the reduced-motion version: a plain mint tint, no travelling.
uniform float wash = -1.0;
uniform float wash_flat = 0.0;


uniform vec3 shade_ink : source_color;
uniform vec3 flesh : source_color;
uniform vec3 opal : source_color;
uniform vec3 fringe : source_color;
uniform float current_time = 0.0;
uniform float breath = 0.0;
uniform float border = 8.0;
uniform float seed_shift = 0.0;
uniform vec2 heart_at;
uniform int biome = 0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

bool inb(ivec2 c) {
	return c.x >= 0 && c.y >= 0 && c.x < int(grid_size.x) && c.y < int(grid_size.y);
}

vec4 cellv(ivec2 c) {
	if (!inb(c)) {
		return vec4(0.0, 0.0, 1.0, 0.0);
	}
	return texelFetch(tex_cell, c, 0);
}

int vtype_of(vec4 v) {
	return int(v.g * 255.0 + 0.5) & 3;
}

bool vclosed(vec4 v) {
	return ((int(v.g * 255.0 + 0.5) >> 2) & 1) == 1;
}

// closed valve: which of its arms (k: +x, -x, +y, -y) still have blood
int wet_mask(vec4 v) {
	return (int(v.g * 255.0 + 0.5) >> 3) & 15;
}

bool wet_bit(vec4 v, int k) {
	return ((wet_mask(v) >> k) & 1) == 1;
}

// valve: its upstream arm is the -x / -y one (remembered while the valve is cut off)
bool vneg(vec4 v) {
	return (int(v.g * 255.0 + 0.5) >> 7) == 1;
}

ivec2 dir_of(int k) {
	return k == 0 ? ivec2(1, 0) : (k == 1 ? ivec2(-1, 0) : (k == 2 ? ivec2(0, 1) : ivec2(0, -1)));
}

bool takes_blood(vec4 v) {
	return ((int(v.r * 255.0 + 0.5) >> 3) & 1) == 1;
}

// a vessel and an organ cell are joined (visible sleeve) in direction k: +x, -x, +y, -y
bool port_bit(vec4 v, int k) {
	return ((int(v.r * 255.0 + 0.5) >> (4 + k)) & 1) == 1;
}

float vdist(vec4 v) {
	return v.b * 255.0;
}

float half_width(int vt) {
	if (vt == 2) {
		return 0.24;
	}
	if (vt == 3) {
		return 0.17;
	}
	return 0.15;
}

// A vessel arm that leads to an organ tapers away and ends this far from its cell's centre
// (cells). OrganLayer's root starts well before (0.5 - OrganLayer.ROOT_START = 0.26) and
// covers it from 0.34 on, so the arm's end is never seen.
const float ROOT_ARM_END = 0.42;


vec3 shade_vessel(int vt, float d, float w, float dd, bool connected, float stress) {
	float h = clamp(-d / max(w, 0.08), 0.0, 1.0);
	vec3 wall = vt == 2 ? vec3(0.53, 0.045, 0.22) : vec3(0.73, 0.12, 0.31);
	vec3 core = vt == 2 ? vec3(0.91, 0.16, 0.32) : vec3(1.0, 0.36, 0.49);
	vec3 red = mix(wall, core, smoothstep(0.12, 0.77, h));
	// A reflective ridge parallel to the flow, a deeper red inner lumen.
	red += vec3(0.35, 0.28, 0.27) * (1.0 - smoothstep(0.0, 0.22, abs(h - 0.41)));
	red += vec3(0.12, 0.074, 0.08) * smoothstep(0.81, 1.0, h);
	if (!connected) {
		return mix(vec3(0.32, 0.27, 0.48), vec3(0.72, 0.68, 0.78), h);
	}
	float front = fract(beat_clock - dd * 0.11);
	float wave = smoothstep(0.0, 0.063, front) * (1.0 - smoothstep(0.063, 0.37, front));
	red += vec3(0.17, 0.46, 0.35) * wave * (0.50 + h * 0.50) * step(0.5, motion);
	float danger = smoothstep(0.85, 1.2, stress);
	red = mix(red, mix(vec3(0.89, 0.16, 0.085), vec3(1.0, 0.64, 0.075), h), danger);
	float flick = 0.5 + 0.5 * sin(current_time * 7.5);
	red += vec3(0.17, 0.19, 0.09) * smoothstep(1.0, 1.6, stress) * flick;
	if (wash >= 0.0) {
		float band = exp(-abs(dd - wash * 30.0) * 0.5);
		red = mix(red, vec3(0.62, 1.0, 0.86), band * 0.9 * (1.0 - smoothstep(2.0, 2.6, wash)));
	}
	return mix(red, vec3(0.62, 1.0, 0.86), wash_flat);
}

// Three staggered samples keep the hand-painted nacre continuous at tile
// boundaries without mirrored cells. The explicit mip level keeps the tiny
// droplets stable at every zoom, including the edges of the silhouette.
float safe_sample(vec2 p) {
	vec2 edge = abs(fract(p) - 0.5);
	return 1.0 - smoothstep(0.35, 0.499, max(edge.x, edge.y));
}

vec3 enamel(vec2 uv, float lod) {
	vec2 b = uv + 0.333333;
	vec2 c = uv - 0.333333;
	float a1 = safe_sample(uv);
	float b1 = safe_sample(b);
	float c1 = safe_sample(c);
	// The first layer is dominant except at the wrap. At least one of
	// three samples always lands away from a seam in both dimensions.
	vec3 top = textureLod(nacre, uv, lod).rgb;
	vec3 inner = textureLod(nacre, vec2(-b.y, b.x), lod).rgb;
	vec3 last = textureLod(nacre, -c, lod).rgb;
	return mix(mix(last, inner, b1 / max(0.001, b1 + 0.24 * c1)), top, a1 * 0.88);
}

vec3 tissue(vec2 g, vec2 gw, vec4 coast, vec4 m, vec3 color_data, float edge, float aa) {
	float t = current_time;
	float fidelity = (1.0 - 0.82 * high_contrast) * (1.0 - 0.72 * smoothstep(0.09, 0.26, aa));
	vec2 seed = vec2(seed_shift, 0.0);
	float reef = vnoise(seed + gw * 0.092);
	float curl = vnoise(gw * 0.239 + 9.0);
	vec2 woven = g + vec2(curl, reef) * 1.08;
	float span = biome == 3 ? 23.0 : 20.0;
	vec3 glaze = enamel((woven + seed) / span, max(0.0, log2(1254.0 * aa / span)));
	float relief = dot(glaze, vec3(0.16, 0.60, 0.24)) - 0.70;
	float chroma = glaze.b - glaze.g;
	float gloss = smoothstep(0.073, 0.266, relief);
	float washout = smoothstep(0.74, 0.98, dot(color_data, vec3(0.30, 0.48, 0.22)));
	// Opalescent, translucent body. The bands lie under the cells, while
	// every socket, gate and sleeve stays anchored to the real grid.
	float broad = 0.45 + 0.31 * reef + 0.13 * curl;
	vec3 col = mix(shade_ink, flesh, broad);
	col = mix(col, opal, 0.092 * washout + 0.14 * smoothstep(0.58, 0.95, reef));
	float channel = sin(g.x * 0.38 + g.y * 0.22 + curl * 2.53 + reef * 11.0);
	float thread = smoothstep(0.982, 1.0, channel);
	float drift = 0.5 + 0.5 * sin(g.x * 0.31 + g.y * 0.29 - t * 0.57 + seed_shift);
	col += fidelity * (opal * 0.028 * thread * (0.48 + 0.52 * drift) + (drift - 0.5) * 0.048);
	// Reuse the same microstructure for cartilage and tissue.
	float cyto = clamp(0.55 * relief + 0.21 * (curl - 0.5), -0.3, 0.3);
	col += cyto * 0.065 * fidelity;
	col += (0.72 * relief + chroma * vec3(-0.19, -0.035, 0.49)) * fidelity;
	col += opal * (0.036 + drift * 0.085) * gloss * fidelity;
	// Light just ahead of the heart's contraction.
	float r = length(g - heart_at);
	float ring = fract(beat_clock * 0.5 - r * 0.055);
	float pulse = (1.0 - smoothstep(0.035, 0.25, abs(ring - 0.25))) * (1.0 - smoothstep(0.0, 18.0, r));
	col += vec3(0.084, 0.033, 0.039) * pulse * fidelity * step(0.5, motion);
	col += opal * 0.037 * breath * (1.0 - smoothstep(0.5, 6.5, r));

	// The perimeter slopes towards the surrounding depth.
	float rim = 1.0 - smoothstep(0.1, 2.62, edge);
	col = mix(col, shade_ink, rim * (0.54 + reef * 0.13));
	col = mix(col, col * 0.91 + 0.058, high_contrast);
	// Deposits and calcified obstacles use the simulation's actual mask.
	float wall = smoothstep(0.32, 0.66, m.r);
	vec3 bone = mix(opal, vec3(0.865, 0.816, 0.933), curl);
	bone += vec3(0.38) * relief + 0.22 * cyto;
	col = mix(col, bone, wall);
	col *= 1.0 - 0.30 * (1.0 - smoothstep(0.0, 0.30, abs(m.r - 0.40)));
	float nut = m.b;
	if (nut > 0.008) {
		// Resin gathers in the same cells that still feed a gut. The amber
		// darkens and thins as the patch empties. Preserve the soft cellular
		// depth and pick out a small lip at the edge of a full deposit.
		float food = smoothstep(0.04, 0.73, nut);
		float skin = 1.0 - smoothstep(0.02, 0.33, abs(nut - 0.57));
		float gem = clamp(curl * 0.52 + relief * 2.8 + nut * 0.33, 0.0, 1.0);
		vec3 resin = mix(vec3(0.86, 0.28, 0.12), vec3(1.0, 0.84, 0.31), gem);
		col = mix(col, resin, food * 0.77);
		col += vec3(0.21, 0.09, 0.014) * (0.78 + 0.22 * sin(t * 1.4 + curl * 6.0)) * food;
		col += vec3(0.17, 0.13, 0.04) * skin * (0.4 + 0.6 * drift);
		col += vec3(0.28, 0.28, 0.12) * gloss * food;
		vec4 granules = texture(tex_nutrient, gw / 16.0 + vec2(0.37, 0.11));
		col = mix(col, granules.rgb * 1.16, granules.a * smoothstep(0.02, 0.45, nut));
	}
	float inf = max(m.g, coast.a);
	if (inf > 0.015) {
		float sparkle = smoothstep(0.92, 1.0, sin(t * 1.9 + hash12(floor(g * 2.6)) * 40.0));
		vec3 infected = mix(vec3(0.29, 0.11, 0.43), vec3(0.51, 0.22, 0.63), curl);
		col = mix(col, infected, smoothstep(0.02, 0.95, inf) * 0.89);
		vec4 fungi = texture(tex_mould, gw / 16.0 + vec2(0.71, 0.53));
		col = mix(col, fungi.rgb + vec3(0.7, 0.5, 1.0) * sparkle * 0.20, fungi.a * smoothstep(0.05, 0.67, inf));
	}
	// A tinted occlusion under every socket helps small icons stand out.
	vec4 shadow = texture(shore, (g + border - vec2(0.15, 0.27)) / (grid_size + border * 2.0));
	float socket = 0.54 * shadow.g + 0.22 * coast.g + 0.14 * shadow.b;
	col *= 1.0 - socket * vec3(0.32, 0.48, 0.28);
	return col;
}

void fragment() {
	vec2 g = UV * (grid_size + 2.0 * margin) - margin;
	float aa = max(fwidth(g.x), 0.002);
	float t = current_time;
	vec2 warp = vec2(vnoise(g * 0.72 + vec2(t * 0.025, 0.0)), vnoise(g * 0.72 + vec2(13.1, -t * 0.019))) - 0.5;
	vec2 gw = g + warp * 0.47;
	vec4 coast = texture(shore, (gw + border) / (grid_size + border * 2.0));
	float edge = (coast.r - 0.5) * 17.0;
	vec4 base = texture(tex_color, gw / grid_size);
	vec4 m = texture(tex_mask, gw / grid_size);
	float pocket = 1.0 - smoothstep(0.26, 0.69, base.a);
	float body = smoothstep(-0.027 - aa, 0.042 + aa, edge);
	float opacity = body;
	vec3 col = vec3(0.0);
	if (edge > -0.36) {
		col = tissue(g, gw, coast, m, base.rgb, edge, aa);
	}
	// A translucent lower lip and a far-side cast shadow lift the reef off
	// the painted depth. Endogenous bubbles are enclosed in the tissue.
	if (edge < 1.64) {
		float drop = texture(shore, (gw + border - vec2(0.12, 0.68)) / (grid_size + border * 2.0)).r;
		float thickness = (drop - 0.5) * 17.0;
		float below = smoothstep(-0.78, 0.27, thickness);
		float shadow = 0.58 * smoothstep(-3.1, 0.4, thickness);
		vec3 underside = mix(vec3(0.014, 0.007, 0.059), shade_ink * 0.62, below);
		float veins = sin(g.y * 6.5 + g.x * 3.2 + t * 0.49);
		underside += fringe * smoothstep(-0.87, 0.03, edge) * (0.13 + veins * 0.055);
		underside += opal * 0.18 * (1.0 - smoothstep(0.00, 0.105 + aa, abs(thickness + 0.1)));
		float glow = 1.0 - smoothstep(0.05, 1.24, abs(edge));
		underside = mix(underside, fringe * 0.8, glow * (1.0 - below) * 0.55);
		float halo = max(shadow, max(below * 0.93, glow * 0.83));
		if (pocket > 0.001) {
			// A meniscus on the lit edge and a translucent hollow below.
			// Air pockets do not accept buildings, even on a ring-shaped ward.
			float depth = smoothstep(0.13, 2.35, -edge);
			float lip = 1.0 - smoothstep(0.0, 0.19 + aa, abs(edge + 0.31));
			float reflection = smoothstep(0.30, 0.86, thickness - edge);
			float shift = 0.5 + 0.5 * sin(gw.x * 0.32 - gw.y * 0.41 + t * 0.36);
			vec3 glass = mix(shade_ink * vec3(0.27, 0.28, 0.47), opal, reflection * 0.52);
			glass = mix(glass, shade_ink * vec3(0.40, 0.34, 0.68), depth);
			glass += opal * (lip * (0.21 + 0.51 * reflection) + shift * 0.083);
			underside = mix(underside, glass, pocket);
			halo = mix(halo, mix(0.96, 0.30, depth), pocket);
		}
		col = mix(underside, col, body);
		opacity = max(body, halo);
		float bevel = 1.0 - smoothstep(0.02, 0.27 + aa, abs(edge));
		float gloss = 1.0 - smoothstep(0.00, 0.055 + aa, abs(edge - 0.073));
		float glint = 0.5 + 0.5 * sin(g.x * 1.42 + g.y * 0.26 - t * 0.92);
		col = mix(col, fringe, bevel * 0.72);
		col += opal * (0.25 + 0.23 * glint + 0.15 * breath) * gloss;
		float lobe = 1.0 - smoothstep(0.0, 0.065 + aa, abs(edge - 0.39));
		col += opal * lobe * (0.05 + glint * 0.12);
	}
	// ---------------------------------------------------------------- vessels
	ivec2 c = ivec2(floor(g));
	vec2 f = fract(g) - 0.5;
	vec4 cv = cellv(c);
	int vt = vtype_of(cv);
	if (vt > 0) {
		float r = vt == 2 ? 0.30 : (vt == 3 ? 0.27 : 0.19);
		float w = half_width(vt);
		float d = length(f) - r;
		float mydist = vdist(cv);
		bool connected = mydist < 254.5;
		// A closed valve holds blood only in the arms that still reach the heart. Every pixel
		// belongs to the arm it points at most, so the wet side stays red and pulsing and only
		// the cut-off side turns grey. seam = distance to the line where the two sides meet.
		bool gate = vt == 3 && vclosed(cv);
		float opening = 1.0;
		if (vt == 3) {
			opening = motion < 0.5 ? (gate ? 0.0 : 1.0) : texelFetch(tex_valve, c, 0).r;
		}
		bool vsplit = gate || opening < 0.999;
		float seam = 9.0;
		if (vsplit) {
			int arms = 0;   // arms this valve really has (a vessel or a sleeved organ on that side)
			for (int k = 0; k < 4; k++) {
				vec4 nv = cellv(c + dir_of(k));
				if (vtype_of(nv) > 0 || (takes_blood(nv) && port_bit(cv, k))) {
					arms |= 1 << k;
				}
			}
			int wm = gate ? wet_mask(cv) & arms : arms;
			bool all_wet = arms != 0 && wm == arms;
			// The gate lies between the wet arms and the dry ones. With blood on every side
			// (a loop) or on none there is nothing to split, but the gate is still drawn: it
			// then sits in front of the upstream arm.
			int ga = wm;
			if (wm == 0 || wm == arms) {
				ga = 0;
				for (int j = 0; j < 4; j++) {
					int k = (((j & 1) << 1) | (j >> 1)) ^ (vneg(cv) ? 1 : 0);
					if (ga == 0 && ((arms >> k) & 1) == 1) {
						ga = 1 << k;
					}
				}
				if (ga == 0) {
					ga = 1;   // a lone valve: any direction will do
				}
			}
			float ma = -9.0;
			float mo = -9.0;
			vec2 ba = vec2(1.0, 0.0);
			vec2 bo = vec2(-1.0, 0.0);
			for (int k = 0; k < 4; k++) {
				bool in_a = ((ga >> k) & 1) == 1;
				if (!in_a && ((arms >> k) & 1) == 0) {
					continue;
				}
				vec2 dv = vec2(dir_of(k));
				float a = dot(f, dv);
				if (in_a) {
					if (a > ma) {
						ma = a;
						ba = dv;
					}
				} else if (a > mo) {
					mo = a;
					bo = dv;
				}
			}
			if (mo < -8.0) {
				// a single arm (dead end): the gate lies across it, nothing flows beyond
				bo = -ba;
				mo = -ma;
				all_wet = false;
			}
			seam = abs(ma - mo) / max(length(ba - bo), 1.0);
			connected = all_wet || (wm != 0 && ma > mo);
		}
		float dd = mydist;
		for (int k = 0; k < 4; k++) {
			ivec2 dir = k == 0 ? ivec2(1, 0) : (k == 1 ? ivec2(-1, 0) : (k == 2 ? ivec2(0, 1) : ivec2(0, -1)));
			vec4 nv = cellv(c + dir);
			int nt = vtype_of(nv);
			bool to_organ = takes_blood(nv) && port_bit(cv, k);
			if (nt > 0 || to_organ) {
				vec2 dv = vec2(dir);
				float along = dot(f, dv);
				if (along > 0.0) {
					float across = abs(dot(f, vec2(-dv.y, dv.x)));
					// towards an organ the vessel keeps its full width and ends short of the cell
					// edge: from there on it is the organ's root, drawn by OrganLayer on top
					float nw = nt > 0 ? min(w, half_width(nt)) : w;
					float da = across - nw;
					if (nt == 0) {
						da += smoothstep(ROOT_ARM_END - 0.09, ROOT_ARM_END, along) * (nw + 0.03);
					}
					// A shallow fillet blends each branch into its junction.
				float bend = max(0.0, 0.111 - abs(d - da));
				d = min(d, da) - bend * bend * 2.252;
					if (nt > 0 && connected && da < 0.03 && (!vsplit || wet_bit(cv, k))) {
						float nd2 = vdist(nv);
						if (nd2 < 254.5) {
							dd = mix(mydist, nd2, along);
						}
					}
				}
			}
		}
		float stress = cv.a * 255.0 / 100.0;
		vec3 vcol = shade_vessel(vt, d, w, dd, connected, stress);
		if (vt == 3) {
			bool cl = vclosed(cv);
			float ring = abs(length(f) - 0.25) - 0.055;
			float rm = 1.0 - smoothstep(-aa, aa, ring);
			vec3 ringc = cl ? vec3(0.86, 0.34, 0.46) : vec3(0.32, 0.86, 0.78);
			if (cl && !connected) {
				// the cut-off side of the ring is as bloodless as the vessel behind it
				ringc = mix(ringc, vec3(0.64, 0.60, 0.74), 0.6);
			}
			vcol = mix(vcol, ringc, rm);
			if (vsplit) {
				// Leaflets travel together over 320 ms. Wet arms, the signal
				// ring and network connectivity already reflect the real state.
				float leaf = smoothstep(opening * 0.30 - aa, opening * 0.30 + aa, length(f));
				if (opening < 0.001) {
					leaf = 1.0;
				}
				// the shut gate: a pale membrane across the lumen, right where the blood stops
				float grim = 1.0 - smoothstep(0.070 - aa, 0.070 + aa, seam);
				float gmem = 1.0 - smoothstep(0.036 - aa, 0.036 + aa, seam);
				vcol = mix(vcol, vec3(0.60, 0.20, 0.34), grim * leaf);
				vcol = mix(vcol, vec3(1.0, 0.88, 0.86), gmem * leaf);
			}
		}
		float mask = 1.0 - smoothstep(-aa, aa, d);
		float sh2 = 1.0 - smoothstep(0.0, 0.22, d);
		float lip = 1.0 - smoothstep(0.0, 0.065 + aa, d);
		col = mix(col, vec3(0.42, 0.04, 0.19), lip * 0.63);
		col *= 1.0 - 0.25 * sh2 * (1.0 - mask);
		col = mix(col, vcol, mask);
	}
	// (Nothing is drawn in organ cells: the last stretch of a vessel, from ROOT_ARM_END on, is
	// the root that OrganLayer grows out of the organ, see OrganLayer._build_root.)

	// ---------------------------------------------------------------- overlays
	if (show_grid > 0.0) {
		vec2 gf = abs(fract(g) - 0.5);
		float gl = smoothstep(0.5 - aa * 1.5, 0.5, max(gf.x, gf.y));
		col = mix(col, vec3(1.0, 0.97, 0.92), gl * 0.29 * show_grid * body);
	}
	if (c.x == int(hover.x) && c.y == int(hover.y)) {
		col += vec3(0.07);
	}
	if (high_contrast > 0.5) {
		col = mix(vec3(dot(col, vec3(0.3, 0.59, 0.11))), col, 1.35);
	}
	COLOR = vec4(col, opacity);
}
