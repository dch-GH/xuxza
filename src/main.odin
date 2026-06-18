package main

import hm "core:container/handle_map"
import "core:container/queue"
import "core:debug/trace"
import "core:fmt"
import "core:math"
import "core:math/ease"
import "core:math/linalg"
import "core:math/rand"
import "core:sys/posix"
import rl "vendor:raylib"
import gl "vendor:raylib/rlgl"

Entity_Handle :: hm.Handle32

Entity_Kind :: enum {
	None,
	Player,
	Rock,
}

Entity :: struct {
	handle:                      Entity_Handle,
	kind:                        Entity_Kind,
	position:                    [2]f32,
	velocity:                    [2]f32,
	visual_position:             [2]f32,
	sprite_name:                 string,
	color_tint:                  rl.Color,

	// General entity stuff
	can_be_pushed:               bool,
	blocks_tile:                 bool,

	// Player specific
	time_spent_holding_any_move: f32,
	last_move_time:              f32,
	easing:                      Easing,
}

Entity_Undo_State :: struct {
	entity_id:  Entity_Handle,
	moved_from: [2]f32,
	moved_to:   [2]f32,
}

// For each Undo_Entry, how many
// entity states get stored per
// undo state itself.
// Multiple things can move at once,
// thus we need to store more than 1 entity info.
// This should probably stay a fixed size.
UNDO_ENTRY_STATE_BUFFER_SIZE :: 16
UNDO_HISTORY_LENGTH :: 256
Undo_Entry :: struct {
	states: [UNDO_ENTRY_STATE_BUFFER_SIZE]Entity_Undo_State,
}

Easing :: struct {
	from:     [2]f32,
	to:       [2]f32,
	time:     f32,
	kind:     ease.Ease,
	duration: f32,
}

Debug_Info :: struct {
	last_fps_print_time: f32,
}

Game_Context :: struct {
	resources:    Resources,
	delta_time:   f32,
	time:         f32,
	entities:     hm.Static_Handle_Map(2048, Entity, Entity_Handle),
	tilemap:      ^Tile_Map,
	debug:        Debug_Info,
	undo_history: queue.Queue(Undo_Entry),
}

game: ^Game_Context

main :: proc() {
	// NEED GPU FOR RESOURCES TO LOAD
	// SO INIT WINDOW NOW
	rl.SetConfigFlags(rl.ConfigFlags{rl.ConfigFlag.VSYNC_HINT})
	rl.InitWindow(TILE_SIZE * 8, TILE_SIZE * 8, "")

	game = new(Game_Context)
	game.resources = resources_load_all()
	game.tilemap = tilemap_new(8, 8)
	queue.init(&game.undo_history, UNDO_HISTORY_LENGTH)

	player := entity_spawn({kind = .Player, sprite_name = "player"}, {3, 1})
	rock := entity_spawn(
		{kind = .Rock, sprite_name = "rock", can_be_pushed = true, blocks_tile = true},
		{2, 2},
	)

	camera: rl.Camera3D = {
		position   = {0, 0, 0},
		target     = 0,
		up         = {0, 1, 0},
		fovy       = 90,
		projection = rl.CameraProjection.PERSPECTIVE,
	}

	player_ent := hm.get(&game.entities, player)
	for rl.WindowShouldClose() == false {
		elapsed_time := f32(rl.GetTime())
		game.time = elapsed_time
		delta_time := rl.GetFrameTime()
		game.delta_time = delta_time
		mouse_delta := rl.GetMouseDelta()

		if rl.IsKeyPressed(rl.KeyboardKey.ESCAPE) {
			break
		}

		player_move(player)

		screen_w := cast(i32)rl.GetScreenWidth()
		screen_h := cast(i32)rl.GetScreenHeight()

		rl.BeginDrawing()
		rl.ClearBackground(rl.DARKGRAY)
		{
			tilemap_draw(game.tilemap)

			entity_iter := hm.iterator_make(&game.entities)
			for entity, handle in hm.iterate(&entity_iter) {
				easing := &entity.easing
				if easing^ != {} {
					easing.time += game.delta_time / easing.duration
					e := ease.ease(easing.kind, easing.time)

					entity.visual_position = math.lerp(easing.from, easing.to, e)
					if easing.time >= 1.0 {
						entity.visual_position = easing.to
						entity.easing = {}
					}
				}

				rl.DrawTextureV(
					game.resources.sprites[entity.sprite_name],
					entity.visual_position,
					rl.WHITE,
				)
			}
		}
		rl.EndDrawing()

		if game.time - game.debug.last_fps_print_time >= 1 {
			fmt.println(fmt.tprintfln("FPS: {0}", rl.GetFPS()))
			game.debug.last_fps_print_time = game.time
		}
	}
}

player_move :: proc(player_id: Entity_Handle) {
	player, player_ok := hm.get(&game.entities, player_id)
	if !player_ok {
		panic("player is invalid lole")
	}

	if player.easing != {} && player.easing.time < 0.15 {
		return
	}
	dt := game.delta_time

	AUTO_MOVE_RATE :: 0.05
	move_dir := rl.Vector2(0)

	if rl.IsKeyDown(rl.KeyboardKey.W) ||
	   rl.IsKeyDown(rl.KeyboardKey.S) ||
	   rl.IsKeyDown(rl.KeyboardKey.A) ||
	   rl.IsKeyDown(rl.KeyboardKey.D) {
		player.time_spent_holding_any_move += dt
	} else {
		player.time_spent_holding_any_move = 0
	}

	if rl.IsKeyReleased(rl.KeyboardKey.W) ||
	   rl.IsKeyReleased(rl.KeyboardKey.S) ||
	   rl.IsKeyReleased(rl.KeyboardKey.A) ||
	   rl.IsKeyReleased(rl.KeyboardKey.D) {

		player.time_spent_holding_any_move = 0
	}

	can_auto_move :=
		game.time - player.last_move_time >= AUTO_MOVE_RATE &&
		player.time_spent_holding_any_move >= 0.250

	if rl.IsKeyPressed(rl.KeyboardKey.W) || (rl.IsKeyDown(rl.KeyboardKey.W) && can_auto_move) {
		move_dir.y = -1
	} else if rl.IsKeyPressed(rl.KeyboardKey.S) ||
	   (rl.IsKeyDown(rl.KeyboardKey.S) && can_auto_move) {
		move_dir.y = 1
	} else if rl.IsKeyPressed(rl.KeyboardKey.A) ||
	   (rl.IsKeyDown(rl.KeyboardKey.A) && can_auto_move) {
		move_dir.x = -1
	} else if rl.IsKeyPressed(rl.KeyboardKey.D) ||
	   (rl.IsKeyDown(rl.KeyboardKey.D) && can_auto_move) {
		move_dir.x = 1
	}

	wants_to_move := rl.Vector2Length(move_dir) > 0
	if wants_to_move {
		move_dir = rl.Vector2Normalize(move_dir)
		destination := player.position + vec2_scale(move_dir, TILE_SIZE)

		prev_pos := player.position

		push_direction := linalg.normalize(destination - player.position)
		if !try_push_at(player_id, player.position, destination, push_direction) {
			return
		}

		if tilemap_can_entity_move_to(game.tilemap, player_id, prev_pos, destination) {
			player.last_move_time = game.time
			player.position = destination
			tilemap_on_entity_moved(game.tilemap, player_id, prev_pos, destination)
			player.easing = Easing {
				from     = prev_pos,
				to       = destination,
				kind     = ease.Ease.Bounce_Out,
				duration = 0.250,
			}
		}
	}
}

// Place an entity into the world with grid coordinates (not worldspace).
// E.g. : right 2, down 4
// 0,0 is top left corner and inside the grid
entity_spawn :: proc(info: Entity, destination: [2]f32) -> Entity_Handle {
	info := info
	info.position = vec2_scale(destination, TILE_SIZE)
	info.visual_position = info.position
	entity_id := hm.add(&game.entities, info)

	if game.tilemap != nil {
		dest_tile, dest_tile_def, dest_tile_ok := tilemap_get_tile_world(
			game.tilemap,
			info.position,
		)
		if dest_tile_ok {
			if dest_tile.occupier == {} {
				dest_tile.occupier = entity_id
			}
		}
	}

	return entity_id
}

try_push_at :: proc(
	pusher: Entity_Handle,
	pusher_pos, at: [2]f32,
	push_direction: [2]f32,
) -> bool {
	tm := game.tilemap

	dest_tile, dest_tile_def, dest_tile_ok := tilemap_get_tile_world(tm, at)
	if !dest_tile_ok {
		fmt.println("ERROR: Destination tile null try_push_at")
		return false
	}

	if dest_tile.occupier != {} {
		occupier := hm.get(&game.entities, dest_tile.occupier)
		if !occupier.can_be_pushed {
			return false
		}

		// Get the tile that the thing that is being pushed will be pushed into.
		push_destination := occupier.position + vec2_scale(push_direction, TILE_SIZE)
		push_tile, _, push_dest_ok := tilemap_get_tile_world(tm, push_destination)
		fmt.println(push_tile, push_dest_ok)
		if !push_dest_ok {
			return false
		}

		if push_tile.occupier == {} {
			occupier_prev_pos := occupier.position
			occupier.position = push_destination
			tilemap_on_entity_moved(tm, occupier.handle, occupier_prev_pos, push_destination)
			occupier.easing = Easing {
				from     = occupier_prev_pos,
				to       = push_destination,
				kind     = ease.Ease.Bounce_Out,
				duration = 0.250,
			}
			return true
		}

		return false
	}

	return true
}

