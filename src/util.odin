package main

import "core:math"
import "core:math/linalg"
import "core:math/rand"
import rl "vendor:raylib"

nan_fallback :: proc {
	nan_fallback_f32,
}

nan_fallback_f32 :: proc(f: f32) -> f32 {
	if math.is_nan(f) {
		return 0
	} else {
		return f
	}
}

smooth_lerp_f32 :: proc(a, b: f32, decay, dt: f32) -> f32 {
	return b + (a - b) * math.exp(-decay * dt)
}

smooth_lerp_f64 :: proc(a, b: f64, decay, dt: f64) -> f64 {
	// dt := f64(dt)
	// decay := f64(dt)
	return b + (a - b) * math.exp(-decay * dt)
}

smooth_lerp_v2 :: proc(a, b: [2]f32, decay, dt: f32) -> [2]f32 {
	result: [2]f32
	result.x = smooth_lerp_f32(a.x, b.x, decay, dt)
	result.y = smooth_lerp_f32(a.y, b.y, decay, dt)

	return result
}

smooth_lerp :: proc {
	smooth_lerp_f32,
	smooth_lerp_f64,
	smooth_lerp_v2,
}

VEC_ZERO :: rl.Vector3{0,0,0}
DIR_UP :: rl.Vector3{0, 1, 0}
DIR_FWD :: rl.Vector3{0, 0, 1}
DIR_RIGHT :: rl.Vector3{1, 0, 0}

VEC2_ZERO :: rl.Vector2{0, 0}
VEC2_LEFT :: rl.Vector2{-1, 0}
VEC2_RIGHT :: rl.Vector2{1, 0}
VEC2_UP :: rl.Vector2{0, -1}
VEC2_DOWN :: rl.Vector2{0, 1}

Line :: struct {
	a: rl.Vector2,
	b: rl.Vector2,
}

vec2_dir :: proc(a, b: rl.Vector2) -> rl.Vector2 {
	return rl.Vector2{b.x - a.x, b.y - a.y}
}

vec2_scale_f32 :: proc(v: rl.Vector2, a: f32) -> rl.Vector2 {
	b := v
	b.x *= a
	b.y *= a
	return b
}

vec2_scale_i32 :: proc(v: rl.Vector2, a: i32) -> rl.Vector2 {
	b := v
	b.x *= f32(a)
	b.y *= f32(a)
	return b
}

vec2_scale :: proc {
	vec2_scale_f32,
	vec2_scale_i32,
}

vec2_closest_point_on_line :: proc(a, b, p: rl.Vector2) -> rl.Vector2 {
	ab := rl.Vector2{b.x - a.x, b.y - a.y}
	ap := rl.Vector2{p.x - a.x, p.y - a.y}

	dot_ap_ab := linalg.dot(ap, ab)
	// dotAPAB := AP.X*AB.X + AP.Y*AB.Y

	// Dot product of AB and AB
	dot_ab_ab := linalg.dot(ab, ab)
	// dotABAB := AB.X*AB.X + AB.Y*AB.Y

	// Scalar projection of AP onto AB
	t := linalg.clamp(dot_ap_ab / dot_ab_ab, 0, 1)

	// Closest point on the line to P
	closestPoint := rl.Vector2{a.x + t * ab.x, a.y + t * ab.y}

	return closestPoint
}

vec2_rand :: proc(scale: f32 = 1.0, min: f32 = 0.0) -> rl.Vector2 {
	x := rand.float32_range(-scale, scale)
	y := rand.float32_range(-scale, scale)
	if x < 0 {
		x += -min
	} else {
		x += min
	}

	if y < 0 {
		y += -min
	} else {
		y += min
	}
	return rl.Vector2{x, y}
}

vec2_almost_eq :: proc(a, b: rl.Vector2, difference: f32 = 0.01) -> bool {
	x := math.abs(a.x - b.y)
	y := math.abs(a.y - b.y)
	return x - x <= difference && y - y <= difference
}

vec2_round :: proc(a: rl.Vector2) -> rl.Vector2 {
	return rl.Vector2{math.round(a.x), math.round(a.y)}
}
