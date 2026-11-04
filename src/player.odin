package main

import "base:runtime"
import "core:c"
import "core:container/queue"
import "core:debug/trace"
import "core:fmt"
import "core:io"
import "core:math"
import "core:math/ease"
import "core:math/linalg"
import "core:math/rand"
import "core:mem"
import "core:os"
import "core:strings"
import ecs "odecs/src"
import gl "vendor:OpenGL"
import b3 "vendor:box3d"
import "vendor:glfw"
import "vendor:stb/image"

player_move :: proc(player_id: ecs.EntityID) {
	if game.free_cam.enabled {
		return
	}
	player_actor := ecs.get_component(game.world, player_id, Actor)
	if player_actor == nil {
		panic("player is invalid lole")
	}

	player := ecs.get_component(game.world, player_id, Player)

	if player_actor.easing != {} && player_actor.easing.time < 0.15 {
		return
	}
	dt := game.delta_time

	AUTO_MOVE_RATE :: 0.05
	move_dir := Vec2(0)

	multi_bind_pressed :: proc(keys: ..Input_Key) -> bool {
		any_down := false
		for k in keys {
			any_down |= input_pressed(k)
		}

		return any_down
	}

	multi_bind_down :: proc(keys: ..Input_Key) -> bool {
		any_down := false
		for k in keys {
			any_down |= input_held(k)
		}

		return any_down
	}

	multi_bind_released :: proc(keys: ..Input_Key) -> bool {
		any_down := false
		for k in keys {
			any_down |= input_released(k)
		}

		return any_down
	}

	if multi_bind_down(.KEY_W, .KEY_UP) ||
	   multi_bind_down(.KEY_S, .KEY_DOWN) ||
	   multi_bind_down(.KEY_A, .KEY_LEFT) ||
	   multi_bind_down(.KEY_D, .KEY_RIGHT) {
		player.time_spent_holding_any_move += dt
	} else {
		player.time_spent_holding_any_move = 0
	}

	if multi_bind_released(.KEY_W, .KEY_UP) ||
	   multi_bind_released(.KEY_S, .KEY_DOWN) ||
	   multi_bind_released(.KEY_A, .KEY_LEFT) ||
	   multi_bind_released(.KEY_D, .KEY_RIGHT) {
		player.time_spent_holding_any_move = 0
	}

	can_auto_move :=
		game.time - player.last_move_time >= AUTO_MOVE_RATE &&
		player.time_spent_holding_any_move >= 0.250

	if multi_bind_pressed(.KEY_W, .KEY_UP) || (multi_bind_down(.KEY_W, .KEY_UP) && can_auto_move) {
		move_dir.y = -1
	} else if multi_bind_pressed(.KEY_S, .KEY_DOWN) ||
	   (multi_bind_down(.KEY_S, .KEY_DOWN) && can_auto_move) {
		move_dir.y = 1
	} else if multi_bind_pressed(.KEY_A, .KEY_LEFT) ||
	   (multi_bind_down(.KEY_A, .KEY_LEFT) && can_auto_move) {
		move_dir.x = -1
	} else if multi_bind_pressed(.KEY_D, .KEY_RIGHT) ||
	   (multi_bind_down(.KEY_D, .KEY_RIGHT) && can_auto_move) {
		move_dir.x = 1
	}

	wants_to_move := linalg.length(move_dir) > 0
	if wants_to_move {
		move_dir = linalg.normalize(move_dir)

		destination := player_actor.position + move_dir
		// player_actor.yaw_angle_degrees = linalg.vector_angle_between(Vec2(0), move_dir)
		prev_pos := player_actor.position

		direction := prev_pos - destination
		angle_in_rad := linalg.atan2(f32(0), f32(0)) - linalg.atan2(move_dir.y, move_dir.x)

		player_actor.yaw_angle_degrees = angle_in_rad * linalg.DEG_PER_RAD + 90

		push_direction := linalg.normalize(destination - player_actor.position)
		if !try_push_at(player_id, player_actor.position, destination, push_direction) {
			return
		}

		if tilemap_can_entity_move_to(game.tilemap, player_id, prev_pos, destination) {
			player.last_move_time = game.time
			entity_move(player_id, player_actor.position, destination)
		}
	}
}
