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
import "vendor:raylib"
import "vendor:stb/image"

Vec2 :: [2]f32
Vec3 :: [3]f32
Vec4 :: [4]f32

to_vec3 :: proc(v2: Vec2, z: f32 = 0) -> Vec3 {
	return Vec3{v2.x, v2.y, z}
}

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
	view:            linalg.Matrix4f32,
	projection:      linalg.Matrix4f32,
	camera_position: Vec3,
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
	grid_texture:                  u32,
	matcap_01:                     u32,
	big_grid_texture:              u32,
	cube_model:                    Model,
	stack:                         queue.Queue(ecs.EntityID),
	free_cam:                      struct {
		enabled:  bool,
		position: Vec3,
		rotation: quaternion128,
		yaw:      f32,
		pitch:    f32,
	},
}

game: ^Game_Context

main :: proc() {
	glfw_ok := glfw.Init()
	assert(glfw_ok != false)

	start_width: i32 = 1920 / 2
	start_height: i32 = 1080 / 2

	game = new(Game_Context)
	game.mouse_lock = true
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

	glfw.SetWindowPos(game.render.window, 1920 / 4, 64)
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

	game.grid_texture = load_texture("resources/uv.png")
	game.big_grid_texture = load_texture("resources/grid.png")
	game.matcap_01 = load_texture("resources/matcap_01_128.png")

	default_shader_id, default_shader_ok := gl.load_shaders(
		"resources/shaders/default.vert.glsl",
		"resources/shaders/default.frag.glsl",
	)
	assert(default_shader_ok)
	game.default_shader = default_shader_id

	game.cube_model = load_model("resources/models/cube.glb", game.default_shader)

	queue.init(&game.undo_history, UNDO_HISTORY_LENGTH)
	queue.init(&game.stack, 16)

	// Load first level
	game.level_index = 0
	load_level(game.level_index)
	// game.player = spawn_player({1, 1})
	game.render.camera_position = {-16, 24, -24}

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

		game.time = time_now_f32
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

		if input_released(.KEY_C) {
			game.free_cam.enabled = !game.free_cam.enabled
			fmt.printfln("Free cam: {}", game.free_cam.enabled)
		}

		if game.free_cam.enabled {
			LOOK_SPEED :: 4
			mouse_delta := game.input.mouse_delta
			if game.mouse_lock {
				game.free_cam.yaw -= mouse_delta.x * LOOK_SPEED
				game.free_cam.pitch = clamp(
					game.free_cam.pitch + mouse_delta.y * LOOK_SPEED,
					-89,
					89,
				)
			}

			game.free_cam.rotation =
				raylib.QuaternionFromAxisAngle(
					Vec3{0, 1, 0},
					game.free_cam.yaw * math.RAD_PER_DEG,
				) *
				raylib.QuaternionFromAxisAngle(
					Vec3{1, 0, 0},
					game.free_cam.pitch * math.RAD_PER_DEG,
				)

			move_dir: Vec3
			if input_held(.KEY_W) {
				move_dir += {0, 0, 1}
			}

			if input_held(.KEY_S) {
				move_dir += {0, 0, -1}
			}

			if input_held(.KEY_D) {
				move_dir += {-1, 0, 0}
			}

			if input_held(.KEY_A) {
				move_dir += {1, 0, 0}
			}

			if input_held(.KEY_F) {
				move_dir += {0, -1, 0}
			}

			move_speed: f32 = 15

			move_dir = raylib.Vector3Normalize(move_dir)
			rotated_move_dir := linalg.mul(game.free_cam.rotation, move_dir)
			// rotated_move_dir.y = 0 // 0 so we can look down and still move.
			rotated_move_dir = raylib.Vector3Normalize(rotated_move_dir)

			game.free_cam.position += rotated_move_dir * 20 * game.delta_time
		}

		w, h := glfw.GetFramebufferSize(game.render.window)
		game.render.width = i32(w)
		game.render.height = i32(h)

		gl.Viewport(0, 0, game.render.width, game.render.height)
		gl.Clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT)
		gl.ClearColor(0.0, 0, 0.05, 1)

		// TODO: Fix stretching.
		aspect_ratio := f32(game.render.width / game.render.height)

		{
			ply := ecs.get_component(game.world, game.player, Actor)
			// game.render.camera_position = {ply.position.x, 48, ply.position.y}
			game.render.camera_position.x = -ply.visual_position.x * 2
			game.render.camera_position.z = -ply.visual_position.y - 32
		}

		fwd := Vec3{0, 0, 1}
		view := linalg.matrix4_look_at(
			game.render.camera_position,
			game.render.camera_position +
			linalg.mul(linalg.quaternion_angle_axis_f32(linalg.RAD_PER_DEG * 35, DIR_RIGHT), fwd),
			DIR_UP,
		)
		view *= linalg.matrix4_rotate_f32(linalg.RAD_PER_DEG * 180, DIR_UP)
		projection := linalg.matrix4_perspective_f32(
			linalg.to_radians(f32(90)),
			aspect_ratio,
			0.1,
			10_000,
		)

		game.render.view = view
		game.render.projection = projection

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

			if input_pressed(.KEY_SPACE) {
				ply := ecs.get_component(game.world, game.player, Actor)
				spawn_rock(ply.position + {1, 0})
				if popped, pop_ok := queue.pop_back_safe(&game.stack); pop_ok {
					fmt.println(popped)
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
			for arch in ecs.query(game.world, {ecs.not(Do_Not_Destroy)}) {
				for entity in arch.entities {
					ecs.remove_entity(game.world, entity)
				}
			}
			// hm.clear(&game.entities)
			tilemap_clear_occupiers(game.tilemap)
			queue.clear(&game.undo_history)
			load_level(game.level_index)
			game.is_level_transition = false
		}

		{
			gl.BindTexture(gl.TEXTURE_2D, game.grid_texture)
			tilemap_draw(game.tilemap)
			gl.BindTexture(gl.TEXTURE_2D, 0)

			for arch in ecs.query(game.world, {Actor}) {
				actors := ecs.get_table(game.world, arch, Actor)
				for idx in 0 ..< len(actors) {
					if actors[idx].easing != {} {
						actors[idx].easing.time += game.delta_time / actors[idx].easing.duration
						e := ease.ease(actors[idx].easing.kind, actors[idx].easing.time)

						actors[idx].visual_position = math.lerp(
							actors[idx].easing.from,
							actors[idx].easing.to,
							e,
						)
						if actors[idx].easing.time >= 1.0 {
							actors[idx].visual_position = actors[idx].easing.to
							actors[idx].easing = {}

							if actors[idx].disable_after_easing {
								ecs.add_component(game.world, arch.entities[idx], Disabled{})
								actors[idx].disable_after_easing = false
							}
						}
					}

					if ecs.has_component(game.world, arch.entities[idx], Disabled) {
						continue
					}

					render := ecs.get_component(game.world, arch.entities[idx], Render)
					if render != nil {
						render_pos: Vec3 =
							{actors[idx].visual_position.x, 0, actors[idx].visual_position.y} *
							TILE_SIZE
						if ecs.has_component(game.world, arch.entities[idx], Player) {
							gl.BindTexture(gl.TEXTURE_2D, game.matcap_01)
						} else {
							gl.BindTexture(gl.TEXTURE_2D, game.grid_texture)
						}
						model_render(render.model, render_pos, actors[idx].yaw_angle_degrees)
					}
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

entity_occupy_tile :: proc(destination: Vec2, entity_id: ecs.EntityID) -> bool {
	if game.tilemap != nil {
		dest_tile, dest_tile_ok := tilemap_index_vec2(game.tilemap, destination)
		if dest_tile_ok {
			if dest_tile.occupier == {} {
				dest_tile.occupier = entity_id
			}
		}

		return true
	}

	return false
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
			kind     = ease.Ease.Quintic_Out,
			duration = 0.250,
		}
	}

	if ecs.has_component(game.world, entity_id, Bring_Me_To_Goal) {
		goal_pos := Vec2{cast(f32)game.tilemap.goal_tile.x, cast(f32)game.tilemap.goal_tile.y}

		if entity.position == goal_pos {
			fmt.println("Win level")

			game.is_level_transition = true
			game.time_level_transition_started = game.time
			game.level_index += 1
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

	fmt.println("Map size:", map_size_x, "by", map_size_y)
	for y in 0 ..< map_size_y {
		for x in 0 ..< map_size_x {
			x := i32(x)
			y := i32(y)

			t, t_ok := tilemap_index_xy(game.tilemap, x, y)
			assert(t_ok)

			as_rune := cast(rune)res[y][x]
			switch as_rune {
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
					dest := Vec2{auto_cast x, auto_cast y}
					game.player = spawn_player(dest)
					entity_move(game.player, dest, dest)
					t.id = .Floor
				}
			case 'r':
				{
					spawn_rock({cast(f32)x, cast(f32)y})
					t.id = .Floor
				}
			case 'R':
				{
					rock := spawn_rock({cast(f32)x, cast(f32)y})
					ecs.add_component(game.world, rock, Bring_Me_To_Goal{})
					t.id = .Floor
				}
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
			case 'g':
				{
					spawn_goal_hole({cast(f32)x, cast(f32)y})
					t.id = .Floor
					game.tilemap.goal_tile = t^
				}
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

load_texture :: proc(path: string) -> u32 {
	x: c.int = ---
	y: c.int = ---
	num_channels: c.int = ---
	image.set_flip_vertically_on_load(1)
	cstr_path := strings.clone_to_cstring(path, context.temp_allocator)
	img_data := image.load(cstr_path, &x, &y, &num_channels, 3)

	texture: u32 = ---
	gl.GenTextures(1, &texture)
	gl.BindTexture(gl.TEXTURE_2D, texture)
	gl.TexImage2D(gl.TEXTURE_2D, 0, gl.RGB, x, y, 0, gl.RGB, gl.UNSIGNED_BYTE, img_data)
	gl.GenerateMipmap(gl.TEXTURE_2D)
	gl.BindTexture(gl.TEXTURE_2D, 0)

	return texture
}
