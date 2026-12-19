shader_type canvas_item;
// Whole-map renderer: soft "lung reef" tissue, vessels with a travelling pulse, creep, nutrients.
// tex_color (linear)  : rgb = tissue base colour per cell
// tex_mask  (linear)  : r = cartilage wall, g = infection, b = nutrient amount, a = body (solid ground)
// tex_cell  (nearest) : r = tissue type | (takes_blood << 3) | (sleeve port dirs << 4),
//                       g = vessel type | (valve_closed << 2) | (closed valve: arms that still have blood << 3,
//                           one bit per direction +x, -x, +y, -y) | (valve: upstream arm is -x / -y << 7),
//                       b = network distance (255 = not connected; a closed valve gets the distance of
//                           its wet side + 1, so the pulse runs up to the gate), a = stress * 100

uniform sampler2D tex_color : filter_linear, repeat_disable;
uniform sampler2D tex_mask : filter_linear, repeat_disable;
uniform sampler2D tex_cell : filter_nearest, repeat_disable;
// painted tiles (1 tile = 16 x 16 cells): tissue relief (overlay), nutrient granules and mould (alpha)
uniform sampler2D tex_detail : repeat_enable, filter_linear_mipmap;
uniform sampler2D tex_nutrient : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D tex_mould : source_color, repeat_enable, filter_linear_mipmap;
uniform float use_tiles = 0.0;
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

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

// x = distance to nearest feature, y = F2 - F1 (cell border proximity)
vec2 voronoi(vec2 p, float t) {
	vec2 n = floor(p);
	vec2 f = fract(p);
	float f1 = 8.0;
	float f2 = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = hash22(n + g);
			o = 0.5 + 0.38 * sin(t + 6.2831 * o);
			float d = length(g + o - f);
			if (d < f1) {
				f2 = f1;
				f1 = d;
			} else if (d < f2) {
				f2 = d;
			}
		}
	}
	return vec2(f1, f2 - f1);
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

// Colour of a vessel pixel. d = signed distance to the vessel edge (cell units, <0 inside).
vec3 shade_vessel(int vt, float d, float w, float dd, bool connected, float stress) {
	vec3 wallcol = vt == 2 ? vec3(0.78, 0.28, 0.44) : vec3(0.92, 0.46, 0.56);
	vec3 lumen = vt == 2 ? vec3(0.97, 0.52, 0.60) : vec3(1.0, 0.68, 0.72);
	float depth = clamp(-d / max(w, 0.08), 0.0, 1.0);
	vec3 vcol = mix(wallcol, lumen, smoothstep(0.1, 0.9, depth));
	if (connected) {
		float x = fract(beat_clock - dd * 0.11);
		float pulse = smoothstep(0.0, 0.05, x) * (1.0 - smoothstep(0.05, 0.42, x));
		vcol += vec3(0.42, 0.36, 0.30) * pulse * (0.55 + 0.45 * depth);
		vcol = mix(vcol, vec3(1.0, 0.45, 0.16), smoothstep(0.85, 1.2, stress));
		float flick = smoothstep(1.0, 1.6, stress) * (0.5 + 0.5 * sin(time_s * 18.0));
		vcol += vec3(0.45, 0.12, 0.0) * flick;
		if (wash >= 0.0) {
			float front = wash * 30.0;
			float band = exp(-abs(dd - front) * 0.5);
			vcol = mix(vcol, vec3(0.62, 1.0, 0.86), band * 0.85 * (1.0 - smoothstep(2.0, 2.6, wash)));
		}
		vcol = mix(vcol, vec3(0.62, 1.0, 0.86), wash_flat);
	} else {
		vcol = mix(vcol, vec3(0.64, 0.60, 0.74), 0.72);
	}
	vcol *= 0.72 + 0.28 * smoothstep(0.0, 0.06, -d);
	return vcol;
}

void fragment() {
	vec2 g = UV * (grid_size + 2.0 * margin) - margin;
	float t = time_s * motion;
	float aa = max(fwidth(g.x), 0.002);

	// ---------------------------------------------------------------- space
	vec3 space = vec3(0.045, 0.035, 0.10) + vec3(0.035, 0.02, 0.07) * vnoise(g * 0.07 + vec2(t * 0.01, 0.0));
	vec2 sg = g * 1.5;
	vec2 sc = floor(sg);
	float sh = hash12(sc);
	if (sh > 0.968) {
		vec2 sp = 0.2 + 0.6 * hash22(sc);
		float sd = length(fract(sg) - sp);
		float tw = 0.6 + 0.4 * sin(t * 2.0 + sh * 50.0);
		space += vec3(0.8, 0.85, 1.0) * smoothstep(0.09, 0.0, sd) * tw * 0.8;
	}

	// ---------------------------------------------------------------- tissue
	vec2 warp = vec2(vnoise(g * 0.7 + vec2(t * 0.05, 0.0)), vnoise(g * 0.7 + vec2(13.1, -t * 0.04))) - 0.5;
	vec2 tuv = (g + warp * 0.55) / grid_size;
	vec4 base = texture(tex_color, tuv);
	vec4 m = texture(tex_mask, tuv);
	// outside the grid there is only space (textures would otherwise smear their edge texels)
	vec2 gw = g + warp * 0.55;
	float inside = step(0.0, gw.x) * step(0.0, gw.y) * step(gw.x, grid_size.x) * step(gw.y, grid_size.y);
	m *= inside;
	float body = smoothstep(0.38, 0.62, m.a);
	vec3 col = base.rgb;
	vec2 vor = voronoi(g * 0.85, t * 0.35);
	col *= 0.93 + 0.07 * smoothstep(0.0, 0.6, vor.x);
	col = mix(col * 0.93, col, smoothstep(0.01, 0.09, vor.y));
	vec2 tile_uv = gw / 16.0;
	if (use_tiles > 0.5) {
		// living-tissue relief: overlay blend, 0.5 = neutral
		float dtl = texture(tex_detail, tile_uv).r;
		vec3 ovl = mix(2.0 * col * dtl, 1.0 - 2.0 * (1.0 - col) * (1.0 - dtl), step(0.5, col));
		col = mix(col, ovl, 0.38 * body);
	}
	// cartilage reef (raised, ivory)
	float wall = smoothstep(0.38, 0.68, m.r);
	float wall_edge = smoothstep(0.2, 0.45, m.r) * (1.0 - smoothstep(0.45, 0.75, m.r));
	vec3 wallc = vec3(0.97, 0.93, 0.87) * (0.86 + 0.14 * smoothstep(0.0, 0.6, vor.x));
	col = mix(col, wallc, wall);
	col *= 1.0 - wall_edge * 0.22;
	// nutrient granules
	float nut = m.b;
	if (nut > 0.01 && use_tiles > 0.5) {
		float glow2 = 0.85 + 0.15 * sin(t * 1.4 + vor.x * 6.0);
		vec4 nt = texture(tex_nutrient, tile_uv + vec2(0.37, 0.11));
		col = mix(col, vec3(1.0, 0.86, 0.58), 0.16 * smoothstep(0.0, 0.6, nut));
		col = mix(col, nt.rgb * glow2 * 1.08, nt.a * smoothstep(0.02, 0.45, nut));
	} else if (nut > 0.01) {
		vec2 ng = g * 2.2;
		vec2 nc = floor(ng);
		vec2 np = 0.25 + 0.5 * hash22(nc);
		float nd = length(fract(ng) - np);
		float gran = smoothstep(0.30, 0.05, nd) * step(0.3, hash12(nc + 7.0));
		float glow = 0.75 + 0.25 * sin(t * 1.6 + hash12(nc) * 20.0);
		vec3 amber = vec3(1.0, 0.76, 0.32) * (1.05 + 0.2 * glow);
		col = mix(col, amber, gran * smoothstep(0.0, 0.5, nut));
		col = mix(col, vec3(1.0, 0.85, 0.55), 0.18 * smoothstep(0.0, 0.6, nut));
	}
	// infection creep: crystalline violet mould
	float inf = m.g;
	if (inf > 0.02) {
		vec2 vc = voronoi(g * 2.6 + 3.0, 0.0);
		float crystal = smoothstep(0.0, 0.22, vc.y);
		vec3 ic = mix(vec3(0.26, 0.14, 0.38), vec3(0.52, 0.32, 0.74), crystal);
		float spark = smoothstep(0.93, 1.0, sin(t * 3.0 + hash12(floor(g * 2.6)) * 40.0));
		ic += vec3(0.7, 0.5, 1.0) * spark * 0.35;
		if (use_tiles > 0.5) {
			// a dark violet base where it is thick, the painted crystalline creep on top
			col = mix(col, ic * 0.85, smoothstep(0.35, 1.0, inf) * 0.55);
			vec4 ml = texture(tex_mould, tile_uv + vec2(0.71, 0.53));
			col = mix(col, ml.rgb + vec3(0.7, 0.5, 1.0) * spark * 0.25, ml.a * smoothstep(0.05, 0.6, inf));
		} else {
			col = mix(col, ic, smoothstep(0.08, 0.6, inf));
		}
	}
	// rim glow at the body edge
	float rim = smoothstep(0.15, 0.5, m.a) * (1.0 - smoothstep(0.5, 0.9, m.a));
	col += vec3(0.95, 0.6, 0.8) * rim * 0.22;
	// air pockets inside the body: soft lavender bubbles with a highlight, not black holes
	float pocket = smoothstep(0.25, 0.75, 1.0 - base.a);
	vec3 bubble = mix(base.rgb * vec3(0.86, 0.84, 0.98), vec3(0.66, 0.62, 0.88), smoothstep(0.55, 0.05, m.a));
	float hl = texture(tex_mask, (g + vec2(0.45, 0.45)) / grid_size).a - m.a;
	bubble += vec3(0.95, 0.92, 1.0) * clamp(hl, 0.0, 1.0) * 0.22;
	bubble += vec3(0.9, 0.95, 1.0) * smoothstep(0.85, 0.97, vnoise(g * 1.1 + vec2(t * 0.15, 0.0))) * 0.06;
	vec3 voidc = mix(space + vec3(0.55, 0.3, 0.6) * rim * 0.35, bubble, pocket);
	col = mix(voidc, col, body);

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
		bool vsplit = vt == 3 && vclosed(cv);
		float seam = 9.0;
		if (vsplit) {
			int arms = 0;   // arms this valve really has (a vessel or a sleeved organ on that side)
			for (int k = 0; k < 4; k++) {
				vec4 nv = cellv(c + dir_of(k));
				if (vtype_of(nv) > 0 || (takes_blood(nv) && port_bit(cv, k))) {
					arms |= 1 << k;
				}
			}
			int wm = wet_mask(cv) & arms;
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
					d = min(d, da);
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
			if (cl) {
				// the shut gate: a pale membrane across the lumen, right where the blood stops
				float grim = 1.0 - smoothstep(0.070 - aa, 0.070 + aa, seam);
				float gmem = 1.0 - smoothstep(0.036 - aa, 0.036 + aa, seam);
				vcol = mix(vcol, vec3(0.60, 0.20, 0.34), grim);
				vcol = mix(vcol, vec3(1.0, 0.88, 0.86), gmem);
			}
		}
		float mask = 1.0 - smoothstep(-aa, aa, d);
		float sh2 = 1.0 - smoothstep(0.0, 0.16, d);
		col *= 1.0 - 0.25 * sh2 * (1.0 - mask);
		col = mix(col, vcol, mask);
	}
	// (Nothing is drawn in organ cells: the last stretch of a vessel, from ROOT_ARM_END on, is
	// the root that OrganLayer grows out of the organ, see OrganLayer._build_root.)

	// ---------------------------------------------------------------- overlays
	if (show_grid > 0.0) {
		vec2 gf = abs(fract(g) - 0.5);
		float gl = smoothstep(0.5 - aa * 1.5, 0.5, max(gf.x, gf.y));
		col = mix(col, vec3(1.0), gl * 0.12 * show_grid * body);
	}
	if (c.x == int(hover.x) && c.y == int(hover.y)) {
		col += vec3(0.07);
	}
	if (high_contrast > 0.5) {
		col = mix(vec3(dot(col, vec3(0.3, 0.59, 0.11))), col, 1.35);
	}
	COLOR = vec4(col, 1.0);
}
