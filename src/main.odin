package main

import "base:runtime"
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

Vec2 :: [2]f32
Vec3 :: [3]f32
Vec4 :: [4]f32

Entity_State_Kind :: enum {
	Move,
	Destroy,
}

Entity_Move_Info :: struct {
	kind:       Entity_State_Kind,
	entity_id:  ecs.EntityID,
	moved_from: Vec2,
	moved_to:   Vec2,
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

Rendering_Info :: struct {
	window:          glfw.WindowHandle,
	width:           i32,
	height:          i32,
	view_projection: linalg.Matrix4f32,
}

Game_Context :: struct {
	default_shader:                Shader_Program,
	resources:                     Resources,
	render:                        Rendering_Info,
	world:                         ^ecs.World,
	input:                         Input,
	delta_time:                    f32,
	time:                          f32,
	player:                        ecs.EntityID,
	tilemap:                       ^Tile_Map,
	debug:                         Debug_Info,
	undo_history:                  queue.Queue(Undo_Entry),
	entity_state_buffer:           [dynamic; UNDO_ENTRY_STATE_BUFFER_SIZE]Entity_Move_Info,
	last_undo_time:                f32,
	undo_repeat_threshold_timer:   f32,
	level_index:                   i32,
	is_level_transition:           bool,
	time_level_transition_started: f32,
	mouse_lock:                    bool,
}

game: ^Game_Context

main :: proc() {
	glfw_ok := glfw.Init()
	assert(glfw_ok != false)

	start_width: i32 = 1200
	start_height: i32 = 900

	game = new(Game_Context)
	game.world = ecs.create_world()
	// game.resources = resources_load_all()
	game.render = {
		window = glfw.CreateWindow(start_width, start_width, "xuxza", nil, nil),
		width  = start_width,
		height = start_height,
	}

	if game.render.window == nil {
		glfw.Terminate()
		return
	}

	glfw.SetWindowPos(game.render.window, 1920 / 2, 500 / 2)
	glfw.SetInputMode(game.render.window, glfw.CURSOR, glfw.CURSOR_DISABLED)
	glfw.SetCursorPosCallback(game.render.window, cursor_callback)

	glfw.MakeContextCurrent(game.render.window)
	glfw.SwapInterval(1)
	gl.load_up_to(4, 5, glfw.gl_set_proc_address)

	gl.Enable(gl.DEPTH_TEST)
	gl.DepthFunc(gl.LESS)

	gl.FrontFace(gl.CCW)
	gl.Enable(gl.CULL_FACE)
	gl.CullFace(gl.BACK)

	default_shader_id, default_shader_ok := gl.load_shaders(
		"resources/shaders/default.vert.glsl",
		"resources/shaders/default.frag.glsl",
	)
	assert(default_shader_ok)
	game.default_shader = default_shader_id

	queue.init(&game.undo_history, UNDO_HISTORY_LENGTH)

	game.player = spawn_player({0, 0})
	// Load first level
	game.level_index = 0
	load_level(game.level_index)

	num_frames: i32 = 0

	last_frame: f64 = 0
	frame_time: f64 = 0
	for glfw.WindowShouldClose(game.render.window) == false {
		defer free_all(context.temp_allocator)
		time_now := glfw.GetTime()
		time_now_f32 := f32(time_now)

		frame_time = time_now - last_frame
		last_frame = glfw.GetTime()

		glfw.PollEvents()
		tick_input()

		game.delta_time = f32(frame_time)

		if input_pressed(.KEY_ESCAPE) {
			break
		}


		if input_released(.KEY_TAB) {
			game.mouse_lock = !game.mouse_lock

			if game.mouse_lock {
				glfw.SetInputMode(game.render.window, glfw.CURSOR, glfw.CURSOR_DISABLED)
			} else {
				glfw.SetInputMode(game.render.window, glfw.CURSOR, glfw.CURSOR_NORMAL)
			}
		}


		w, h := glfw.GetFramebufferSize(game.render.window)
		game.render.width = i32(w)
		game.render.height = i32(h)

		gl.Viewport(0, 0, game.render.width, game.render.height)
		gl.Clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT)
		gl.ClearColor(0.1, 0, 0.2, 1)

		// TODO: Fix stretching.
		aspect_ratio := f32(game.render.width / game.render.height)

		fwd := Vec3{0, 0, 1}
		camera_position: Vec3 = {0, 32, -16}
		view := linalg.matrix4_look_at(
			camera_position,
			camera_position +
			linalg.mul(linalg.quaternion_angle_axis_f32(linalg.RAD_PER_DEG * 45, DIR_RIGHT), fwd),
			DIR_UP,
		)
		projection := linalg.matrix4_perspective_f32(
			linalg.to_radians(f32(60)),
			aspect_ratio,
			0.1,
			10_000,
		)

		game.render.view_projection = projection * view

		UNDO_WAIT_UNTIL_REPEAT :: 0.65
		UNDO_REPEAT_DELAY :: 0.1
		if input_held(.KEY_Z) {
			game.undo_repeat_threshold_timer += game.delta_time
		} else {
			game.undo_repeat_threshold_timer = 0
		}

		if !game.is_level_transition {
			if input_released(.KEY_Z) ||
			   (game.undo_repeat_threshold_timer >= UNDO_WAIT_UNTIL_REPEAT &&
					   input_held(.KEY_Z) &&
					   game.time - game.last_undo_time >= UNDO_REPEAT_DELAY) {
				fmt.println("Undo")
				try_undo()
				game.last_undo_time = game.time
			}

			if input_released(.KEY_R) {
				fmt.println("Restart")

				for queue.len(game.undo_history) > 0 {
					try_undo()
				}
			}

			if ecs.entity_alive(game.world, game.player) {
				player_move(game.player)
			}
		}

		LEVEL_TRANSITION_TIME :: 0.5
		if game.is_level_transition &&
		   game.time - game.time_level_transition_started >= LEVEL_TRANSITION_TIME {
			// load next level
			// hm.clear(&game.entities)
			tilemap_clear_occupiers(game.tilemap)
			queue.clear(&game.undo_history)
			// load_level(game.level_index)
			game.is_level_transition = false
		}

		{
			// rl.DrawCube(0, 16, 16, 16, rl.YELLOW)
			// rl.DrawCubeWires({0, 0, 16}, 8, 8, 8, rl.YELLOW)
			tilemap_draw(game.tilemap)

			for arch in ecs.query(game.world, {Actor}) {
				actors := ecs.get_table(game.world, arch, Actor)
				for idx in 0 ..< len(actors) {
					entity := actors[idx]
					easing := &entity.easing
					if easing^ != {} {
						easing.time += game.delta_time / easing.duration
						e := ease.ease(easing.kind, easing.time)

						entity.visual_position = math.lerp(easing.from, easing.to, e)
						if easing.time >= 1.0 {
							entity.visual_position = easing.to
							entity.easing = {}

							if entity.disable_after_easing {
								ecs.add_component(game.world, arch.entities[idx], Disabled{})
								entity.disable_after_easing = false
							}
						}
					}

					if ecs.has_component(game.world, arch.entities[idx], Disabled) {
						continue
					}

					render := ecs.get_component(game.world, arch.entities[idx], Render)
					if render != nil {
						render_pos: Vec3 = {entity.visual_position.x, entity.visual_position.y, 1}
						model_render(render.model, render_pos)
					}

					// rl.DrawTextureV(
					// 	game.resources.sprites[entity.sprite_name],
					// 	vec2_scale(entity.visual_position, TILE_SIZE),
					// 	rl.WHITE,
					// )
				}
			}
		}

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

		game.input.mouse_delta = 0
		glfw.SwapBuffers(game.render.window)

		if game.time - game.debug.last_fps_print_time >= 1 {
			// fmt.println(fmt.tprintf("FPS: {0}", rl.GetFPS()))
			game.debug.last_fps_print_time = game.time
		}

	}

	glfw.Terminate()
}

player_move :: proc(player_id: ecs.EntityID) {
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

		prev_pos := player_actor.position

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

// Place an entity into the world with grid coordinates (not worldspace).
// E.g. : right 2, down 4
// 0,0 is top left corner and inside the grid
entity_spawn :: proc(x, y: i32, try_occupy_tile := true) -> ecs.EntityID {
	destination := Vec2{f32(x), f32(y)}
	entity_id := ecs.add_entity(game.world, Actor{position = destination})

	if try_occupy_tile && game.tilemap != nil {
		dest_tile, dest_tile_ok := tilemap_index_vec2(game.tilemap, destination)
		if dest_tile_ok {
			if dest_tile.occupier == {} {
				dest_tile.occupier = entity_id
			}
		}
	}

	return entity_id
}

entity_delete :: proc(entity_id: ecs.EntityID) {
	when ODIN_DEBUG {
		ecs.entity_alive(game.world, entity_id)
	}

	if ecs.has_component(game.world, entity_id, Does_Not_Occupy_Tile) {
		ecs.remove_entity(game.world, entity_id)
		return
	}

	actor := ecs.get_component(game.world, entity_id, Actor)
	tilemap_vacate_vec2(game.tilemap, actor.position)
	ecs.remove_entity(game.world, entity_id)
}

entity_move :: proc(
	entity_id: ecs.EntityID,
	from, to: [2]f32,
	is_undo := false,
	no_easing := false,
) {
	if !ecs.entity_alive(game.world, entity_id) {
		return
	}

	entity := ecs.get_component(game.world, entity_id, Actor)
	entity.position = to
	tilemap_on_entity_moved(game.tilemap, entity_id, from, to)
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

	// if entity.kind == .Rock {
	// 	goal_pos := Vec2 {
	// 		cast(f32)game.tilemap.goal_tile.x,
	// 		cast(f32)game.tilemap.goal_tile.y,
	// 	}
	// 	if entity.position == goal_pos {
	// 		fmt.println("Win level")

	// 		game.is_level_transition = true
	// 		game.time_level_transition_started = game.time
	// 		game.level_index += 1
	// 	}
	// }

	// if entity.kind == .Ice {
	// 	neighbors := tilemap_get_neighbors(
	// 		game.tilemap,
	// 		entity.position,
	// 		false,
	// 		context.temp_allocator,
	// 	)

	// 	for n in neighbors {
	// 		if hm.is_valid(game.entities, n.occupier) {
	// 			neighbor_ent := hm.get(&game.entities, n.occupier)
	// 			if neighbor_ent.kind == .Fire {
	// 				fmt.println("Burn")
	// 				entity.disable_after_easing = true
	// 				tilemap_vacate_vec2(game.tilemap, entity.position)
	// 				append(
	// 					&game.entity_state_buffer,
	// 					Entity_Move_Info{.Destroy, entity_id, {}, {}},
	// 				)

	// 			}
	// 		}
	// 	}
	// }

	if !is_undo && !ecs.has_component(game.world, entity_id, Do_Not_Include_In_Undo_History) {
		// Add this entity move to the list of things that moved this frame.
		append(&game.entity_state_buffer, Entity_Move_Info{.Move, entity_id, from, to})

	}
}

try_push_at :: proc(pusher: ecs.EntityID, pusher_pos, at: [2]f32, push_direction: [2]f32) -> bool {
	tm := game.tilemap

	dest_tile, dest_tile_ok := tilemap_index_vec2(tm, at)
	if !dest_tile_ok {
		fmt.println("ERROR: Destination tile null try_push_at")
		return false
	}

	if dest_tile.occupier != {} {
		occupier := dest_tile.occupier
		if !ecs.has_component(game.world, dest_tile.occupier, Pushable) {
			return false
		}

		dest_actor := ecs.get_component(game.world, dest_tile.occupier, Actor)

		// Get the tile that the thing that is being pushed will be pushed into.
		push_destination := dest_actor.position + push_direction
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
			entity_move(occupier, dest_actor.position, push_destination)
			return true
		} else if ecs.has_component(game.world, occupier, Does_Not_Occupy_Tile) {
			entity_move(occupier, dest_actor.position, push_destination)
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
				ecs.remove_component(game.world, s.entity_id, Disabled)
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
			// case 'p':
			// 	{
			// 		dest := Vec2{auto_cast x, auto_cast y}
			// 		game.player = entity_spawn(Prefab_Player, x, y)
			// 		entity_move(game.player, dest, dest)
			// 		t.id = .Floor
			// 	}
			// case 'r':
			// 	{
			// 		entity_spawn(Prefab_Rock, x, y)
			// 		t.id = .Floor
			// 	}
			// case 'i':
			// 	{
			// 		entity_spawn(Prefab_Ice, x, y)
			// 		t.id = .Floor
			// 	}
			// case 'f':
			// 	{
			// 		entity_spawn(Prefab_Fire, x, y)
			// 		t.id = .Floor
			// 	}
			// case 'g':
			// 	{
			// 		entity_spawn(Prefab_Hole, x, y)
			// 		t.id = .Floor
			// 		game.tilemap.goal_tile = t^
			// 	}
			}
		}
	}
}

cursor_callback :: proc "cdecl" (window: glfw.WindowHandle, xpos, ypos: f64) {
	context = runtime.default_context()

	xpos_f32 := f32(xpos)
	ypos_f32 := f32(ypos)

	if game.input.is_mouse_first_tick {
		game.input.mouse_prev_x = xpos_f32
		game.input.mouse_prev_y = ypos_f32
		game.input.is_mouse_first_tick = false
	}

	delta_x := xpos_f32 - game.input.mouse_prev_x
	delta_y := ypos_f32 - game.input.mouse_prev_y

	game.input.mouse_delta = {delta_x * game.delta_time, delta_y * game.delta_time}

	game.input.mouse_prev_x = xpos_f32
	game.input.mouse_prev_y = ypos_f32
}

tick_input :: proc() {
	for &state, key in game.input.keys {
		state.pressed = false
		state.held = false
		state.released = false

		converted := i32(key)
		if glfw.GetKey(game.render.window, converted) == 1 {
			state.pressed = true && !state.was_held_last_frame
			state.was_held_last_frame = true
			if state.was_held_last_frame {
				state.held = true
			}
		} else {
			state.pressed = false
			if state.was_held_last_frame {
				state.released = true
				state.was_held_last_frame = false
			}
		}
	}
}

input_pressed :: proc(key: Input_Key) -> bool {
	return game.input.keys[key].pressed
}

input_held :: proc(key: Input_Key) -> bool {
	return game.input.keys[key].held
}

input_released :: proc(key: Input_Key) -> bool {
	return game.input.keys[key].released
}
