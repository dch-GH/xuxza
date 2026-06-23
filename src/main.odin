package main

import hm "core:container/handle_map"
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
import rl "vendor:raylib"
import gl "vendor:raylib/rlgl"

Entity_State_Kind :: enum {
	Move,
	Destroy,
}

Entity_Move_Info :: struct {
	kind:       Entity_State_Kind,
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
UNDO_ENTRY_STATE_BUFFER_SIZE :: 32
UNDO_HISTORY_LENGTH :: 256
Undo_Entry :: struct {
	entity_states: [UNDO_ENTRY_STATE_BUFFER_SIZE]Entity_Move_Info,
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
	resources:                     Resources,
	delta_time:                    f32,
	time:                          f32,
	entities:                      hm.Static_Handle_Map(2048, Entity, Entity_Handle),
	player:                        Entity_Handle,
	tilemap:                       ^Tile_Map,
	debug:                         Debug_Info,
	undo_history:                  queue.Queue(Undo_Entry),
	entity_state_buffer:           [dynamic; UNDO_ENTRY_STATE_BUFFER_SIZE]Entity_Move_Info,
	last_undo_time:                f32,
	undo_repeat_threshold_timer:   f32,
	level_index:                   i32,
	is_level_transition:           bool,
	time_level_transition_started: f32,
}

game: ^Game_Context

main :: proc() {
	// NEED GPU FOR RESOURCES TO LOAD
	// SO INIT WINDOW NOW
	rl.SetConfigFlags(rl.ConfigFlags{rl.ConfigFlag.VSYNC_HINT})
	rl.InitWindow(TILE_SIZE * 12, TILE_SIZE * 12, "")

	game = new(Game_Context)
	game.resources = resources_load_all()
	queue.init(&game.undo_history, UNDO_HISTORY_LENGTH)

	// Add the "null" 0th entity.
	// entity_spawn(Entity{kind = .Invalid}, 0, 0)

	// game.player = entity_spawn(Prefab_Player, 0, 0)
	// Load first level
	game.level_index = 0
	load_level(game.level_index)

	for rl.WindowShouldClose() == false {
		elapsed_time := f32(rl.GetTime())
		game.time = elapsed_time
		delta_time := rl.GetFrameTime()
		game.delta_time = delta_time
		mouse_delta := rl.GetMouseDelta()

		if rl.IsKeyPressed(rl.KeyboardKey.ESCAPE) {
			break
		}

		UNDO_WAIT_UNTIL_REPEAT :: 0.65
		UNDO_REPEAT_DELAY :: 0.1
		if rl.IsKeyDown(rl.KeyboardKey.Z) {
			game.undo_repeat_threshold_timer += game.delta_time
		} else {
			game.undo_repeat_threshold_timer = 0
		}

		if !game.is_level_transition {
			if rl.IsKeyReleased(rl.KeyboardKey.Z) ||
			   (game.undo_repeat_threshold_timer >= UNDO_WAIT_UNTIL_REPEAT &&
					   rl.IsKeyDown(rl.KeyboardKey.Z) &&
					   game.time - game.last_undo_time >= UNDO_REPEAT_DELAY) {
				fmt.println("Undo")
				try_undo()
				game.last_undo_time = game.time
			}

			if rl.IsKeyReleased(rl.KeyboardKey.R) {
				fmt.println("Restart")

				for queue.len(game.undo_history) > 0 {
					try_undo()
				}
			}

			if hm.is_valid(game.entities, game.player) {
				player_move(game.player)
			}
		}

		LEVEL_TRANSITION_TIME :: 0.5
		if game.is_level_transition &&
		   game.time - game.time_level_transition_started >= LEVEL_TRANSITION_TIME {
			// load next level
			hm.clear(&game.entities)
			tilemap_clear_occupiers(game.tilemap)
			queue.clear(&game.undo_history)
			load_level(game.level_index)
			game.is_level_transition = false
		}

		screen_w := cast(i32)rl.GetScreenWidth()
		screen_h := cast(i32)rl.GetScreenHeight()

		rl.BeginDrawing()
		rl.ClearBackground(rl.ColorBrightness(rl.DARKPURPLE, -0.5))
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
						if entity.disable_after_easing {
							entity.disabled = true
							entity.disable_after_easing = false
						}
					}
				}

				if entity.disabled {
					continue
				}
				rl.DrawTextureV(
					game.resources.sprites[entity.sprite_name],
					vec2_scale(entity.visual_position, TILE_SIZE),
					rl.WHITE,
				)
			}
		}
		rl.EndDrawing()

		if len(game.entity_state_buffer) > 0 {
			undo_entry := Undo_Entry{}
			for s, idx in game.entity_state_buffer {
				if s == {} {
					continue
				}
				undo_entry.entity_states[idx] = s
			}
			queue.enqueue(&game.undo_history, undo_entry)

			clear(&game.entity_state_buffer)
		}

		if game.time - game.debug.last_fps_print_time >= 1 {
			fmt.println(fmt.tprintf("FPS: {0}", rl.GetFPS()))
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

	multi_bind_pressed :: proc(keys: ..rl.KeyboardKey) -> bool {
		any_down := false
		for k in keys {
			any_down |= rl.IsKeyPressed(k)
		}

		return any_down
	}

	multi_bind_down :: proc(keys: ..rl.KeyboardKey) -> bool {
		any_down := false
		for k in keys {
			any_down |= rl.IsKeyDown(k)
		}

		return any_down
	}

	multi_bind_released :: proc(keys: ..rl.KeyboardKey) -> bool {
		any_down := false
		for k in keys {
			any_down |= rl.IsKeyReleased(k)
		}

		return any_down
	}

	if multi_bind_down(rl.KeyboardKey.W, rl.KeyboardKey.UP) ||
	   multi_bind_down(rl.KeyboardKey.S, rl.KeyboardKey.DOWN) ||
	   multi_bind_down(rl.KeyboardKey.A, rl.KeyboardKey.LEFT) ||
	   multi_bind_down(rl.KeyboardKey.D, rl.KeyboardKey.RIGHT) {
		player.time_spent_holding_any_move += dt
	} else {
		player.time_spent_holding_any_move = 0
	}

	if multi_bind_released(rl.KeyboardKey.W, rl.KeyboardKey.UP) ||
	   multi_bind_released(rl.KeyboardKey.S, rl.KeyboardKey.DOWN) ||
	   multi_bind_released(rl.KeyboardKey.A, rl.KeyboardKey.LEFT) ||
	   multi_bind_released(rl.KeyboardKey.D, rl.KeyboardKey.RIGHT) {
		player.time_spent_holding_any_move = 0
	}

	can_auto_move :=
		game.time - player.last_move_time >= AUTO_MOVE_RATE &&
		player.time_spent_holding_any_move >= 0.250

	if multi_bind_pressed(rl.KeyboardKey.W, rl.KeyboardKey.UP) ||
	   (multi_bind_down(rl.KeyboardKey.W, rl.KeyboardKey.UP) && can_auto_move) {
		move_dir.y = -1
	} else if multi_bind_pressed(rl.KeyboardKey.S, rl.KeyboardKey.DOWN) ||
	   (multi_bind_down(rl.KeyboardKey.S, rl.KeyboardKey.DOWN) && can_auto_move) {
		move_dir.y = 1
	} else if multi_bind_pressed(rl.KeyboardKey.A, rl.KeyboardKey.LEFT) ||
	   (multi_bind_down(rl.KeyboardKey.A, rl.KeyboardKey.LEFT) && can_auto_move) {
		move_dir.x = -1
	} else if multi_bind_pressed(rl.KeyboardKey.D, rl.KeyboardKey.RIGHT) ||
	   (multi_bind_down(rl.KeyboardKey.D, rl.KeyboardKey.RIGHT) && can_auto_move) {
		move_dir.x = 1
	}

	wants_to_move := rl.Vector2Length(move_dir) > 0
	if wants_to_move {
		move_dir = rl.Vector2Normalize(move_dir)
		destination := player.position + move_dir

		prev_pos := player.position

		push_direction := linalg.normalize(destination - player.position)
		if !try_push_at(player_id, player.position, destination, push_direction) {
			return
		}

		if tilemap_can_entity_move_to(game.tilemap, player_id, prev_pos, destination) {
			player.last_move_time = game.time
			entity_move(player.handle, player.position, destination)
		}
	}
}

// Place an entity into the world with grid coordinates (not worldspace).
// E.g. : right 2, down 4
// 0,0 is top left corner and inside the grid
entity_spawn :: proc(info: Entity, x, y: i32) -> Entity_Handle {
	if info.kind == .Invalid && hm.len(game.entities) == 0 {
		null_entity := hm.add(&game.entities, info)
		return null_entity
	}

	info := info
	destination := rl.Vector2{f32(x), f32(y)}
	info.position = destination
	info.visual_position = destination
	entity_id := hm.add(&game.entities, info)

	if game.tilemap != nil {
		dest_tile, dest_tile_ok := tilemap_index_vec2(game.tilemap, destination)
		if dest_tile_ok {
			if dest_tile.occupier == {} && Entity_Flag.NotOccupier not_in info.flags {
				dest_tile.occupier = entity_id
			}
		}
	}

	return entity_id
}

entity_delete :: proc(handle: Entity_Handle) {
	if !hm.is_valid(game.entities, handle) {
		return
	}

	ent := hm.get(&game.entities, handle)
	when ODIN_DEBUG {
		assert(ent != nil)
	}

	if Entity_Flag.NotOccupier in ent.flags {
		return
	}

	tilemap_vacate_vec2(game.tilemap, ent.position)
	hm.remove(&game.entities, handle)
}

entity_move :: proc(
	entity_id: Entity_Handle,
	from, to: [2]f32,
	is_undo := false,
	no_easing := false,
) {
	if !hm.is_valid(game.entities, entity_id) {
		return
	}
	entity := hm.get(&game.entities, entity_id)
	entity.position = to
	tilemap_on_entity_moved(game.tilemap, entity.handle, from, to)
	if no_easing {
		entity.visual_position = entity.position
	} else {
		entity.easing = Easing {
			from     = from,
			to       = to,
			kind     = ease.Ease.Bounce_Out,
			duration = 0.250,
		}
	}

	if entity.kind == .Rock {
		goal_pos := rl.Vector2 {
			cast(f32)game.tilemap.goal_tile.x,
			cast(f32)game.tilemap.goal_tile.y,
		}
		if entity.position == goal_pos {
			fmt.println("Win level")

			game.is_level_transition = true
			game.time_level_transition_started = game.time
			game.level_index += 1
		}
	}

	if entity.kind == .Ice {
		neighbors := tilemap_get_neighbors(
			game.tilemap,
			entity.position,
			false,
			context.temp_allocator,
		)

		for n in neighbors {
			if hm.is_valid(game.entities, n.occupier) {
				neighbor_ent := hm.get(&game.entities, n.occupier)
				if neighbor_ent.kind == .Fire {
					fmt.println("Burn")
					entity.disable_after_easing = true
					tilemap_vacate_vec2(game.tilemap, entity.position)
					append(
						&game.entity_state_buffer,
						Entity_Move_Info{.Destroy, entity_id, {}, {}},
					)

				}
			}
		}
	}

	if !is_undo && Entity_Flag.IncludeInUndoHistory in entity.flags {
		// Add this entity move to the list of things that moved this frame.
		append(&game.entity_state_buffer, Entity_Move_Info{.Move, entity_id, from, to})

	}
}

try_push_at :: proc(
	pusher: Entity_Handle,
	pusher_pos, at: [2]f32,
	push_direction: [2]f32,
) -> bool {
	tm := game.tilemap

	dest_tile, dest_tile_ok := tilemap_index_vec2(tm, at)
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
		push_destination := occupier.position + push_direction
		push_tile, push_dest_ok := tilemap_index_vec2(tm, push_destination)
		// fmt.println(push_tile, push_dest_ok)
		if !push_dest_ok {
			return false
		}

		push_tile_def, push_tile_def_ok := tile_list_get_def(tm, push_tile.id)
		if !push_tile_def_ok {
			return false
		}

		if Tile_Flag.Collide in push_tile_def.flags {
			return false
		}

		if push_tile.occupier == {} {
			entity_move(occupier.handle, occupier.position, push_destination)
			return true
		} else if !occupier.blocks_tile || Entity_Flag.NotOccupier in occupier.flags {
			entity_move(occupier.handle, occupier.position, push_destination)
			return true
		}

		return false
	}

	return true
}

try_undo :: proc() -> bool {
	entry, entry_ok := queue.pop_back_safe(&game.undo_history)
	if entry_ok {
		// Absolutely must be reversed because
		// entries are added in "reverse"
		// like when something is pushed.
		// If we don't iterate in reverse, occupancy gets stomped when we undo the move.
		#reverse for s in entry.entity_states {
			if s == {} {
				continue
			}

			if s.kind == .Move {
				entity_move(s.entity_id, s.moved_to, s.moved_from, true)
			}

			if s.kind == .Destroy {
				x := hm.get(&game.entities, s.entity_id)
				x.disabled = false
			}
		}

		return false
	}

	return true
}

load_level :: proc(index: i32) {
	path := fmt.tprintf("resources/levels/level_{0}.lvl", index)
	if index < 10 {
		path = fmt.tprintf("resources/levels/level_0{0}.lvl", index)
	}
	data, read_err := os.read_entire_file(path, context.allocator)

	fmt.assertf(read_err == os.ERROR_NONE, "Failed to load level {0}", path)

	s := cast(string)data
	res, split_err := strings.split_lines(s)
	map_size_y: i32 = cast(i32)len(res) - 1
	map_size_x: i32 = cast(i32)len(res[0])
	game.tilemap = tilemap_new(map_size_x, map_size_y)

	fmt.println(map_size_x, map_size_y)
	for y in 0 ..< map_size_y {
		for x in 0 ..< map_size_x {
			x := i32(x)
			y := i32(y)

			t, t_ok := tilemap_index_xy(game.tilemap, x, y)
			assert(t_ok)

			r := cast(rune)res[y][x]
			switch r {
			case 'x':
				{continue}
			case 'w':
				{
					t.id = .Wall
				}
			case '.':
				{
					t.id = .Floor
				}
			case 'p':
				{
					dest := rl.Vector2{auto_cast x, auto_cast y}
					game.player = entity_spawn(Prefab_Player, x, y)
					entity_move(game.player, dest, dest)
					t.id = .Floor
				}
			case 'r':
				{
					entity_spawn(Prefab_Rock, x, y)
					t.id = .Floor
				}
			case 'i':
				{
					entity_spawn(Prefab_Ice, x, y)
					t.id = .Floor
				}
			case 'f':
				{
					entity_spawn(Prefab_Fire, x, y)
					t.id = .Floor
				}
			case 'g':
				{
					entity_spawn(Prefab_Hole, x, y)
					t.id = .Floor
					game.tilemap.goal_tile = t^
				}
			}
		}
	}
}

