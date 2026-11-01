package main

import hm "core:container/handle_map"
import "core:debug/trace"
import "core:fmt"
import math "core:math"
import "core:math/linalg"
import "core:mem"
import ecs "odecs/src"
import rl "vendor:raylib"
import sdl "vendor:sdl3"

TILEMAP_DEBUG :: false

CHUNK_SIZE: i32 : 8
COLOR_CHUNK_DEBUG :: rl.Color{155, 150, 5, 255}

DDA_Raycast :: struct {
	hit:          bool,
	hit_position: rl.Vector2,
	tile:         ^Tile,
}

NORTH :: VEC2_UP
EAST :: VEC2_RIGHT
SOUTH :: VEC2_DOWN
WEST :: VEC2_LEFT

Tile_Map :: struct {
	width:        i32,
	height:       i32,
	tile_list:    map[Tile_ID]Tile_Def,
	global_tiles: [dynamic]Tile,
	goal_tile:    Tile,
}

tilemap_new :: proc(width, height: i32, allocator := context.allocator) -> ^Tile_Map {
	tm := new(Tile_Map, allocator)
	tile_list_init(tm, allocator)
	tm.width = width
	tm.height = height

	tm.global_tiles = make([dynamic]Tile, i32(auto_cast width * auto_cast height), allocator)

	tile_index := 0
	for y in 0 ..< height {
		for x in 0 ..< width {
			idx := y * width + x
			tt := Tile {
				id = Tile_ID.None,
				x  = x,
				y  = y,
			}
			tm.global_tiles[idx] = tt
		}
	}

	return tm
}

tilemap_delete :: proc(tilemap: ^Tile_Map, allocator := context.allocator) {
	delete(tilemap.tile_list)
	delete(tilemap.global_tiles)
	free(tilemap, allocator)
}

tilemap_draw :: proc(tilemap: ^Tile_Map) {
	chunk_rect := rl.Rectangle{}
	tile_rect := rl.Rectangle{}
	tile_pos := rl.Vector3{}

	for tile in tilemap.global_tiles {
		if tile == {} || tile.id == .None {
			continue
		}

		tile_def_current, tile_def_ok := tile_list_get_def(tilemap, tile.id)
		when ODIN_DEBUG {
			assert(tile_def_ok)
		}

		tile_pos.x = f32(tile.x * TILE_SIZE)
		tile_pos.y = f32(tile.y * TILE_SIZE)
		tile_pos.z = -20

		tile_color := tile_def_current.tint


		if (tile.x + tile.y) % 2 == 0 {
			amount: f32 = -0.25
			if tile.id == .Floor {
				amount = -0.5
			}
			tile_color = rl.ColorBrightness(tile_color, amount)
		}

		if tile.occupier != {} {
			tile_color = rl.RED
		}

		src_rect := tile_def_current.src_rect
		dest_rect := rl.Rectangle{tile_pos.x, tile_pos.y, auto_cast TILE_SIZE, auto_cast TILE_SIZE}
		// rl.DrawTexturePro(
		// 	game.resources.sprites["tiles"],
		// 	src_rect,
		// 	dest_rect,
		// 	{0, 0},
		// 	0,
		// 	tile_color,
		// )

		tile_size := rl.Vector3(1 * TILE_SIZE)
		rl.DrawCubeV(tile_pos, tile_size, tile_color)

	}
}

tilemap_clear_occupiers :: proc(tm: ^Tile_Map) {
	for &t in tm.global_tiles {
		t.occupier = {}
	}
}

tilemap_vacate :: proc(tm: ^Tile_Map, x, y: i32) {
	destination := rl.Vector2{cast(f32)x, cast(f32)y}
	tilemap_vacate_vec2(game.tilemap, destination)
}

tilemap_vacate_vec2 :: proc(tm: ^Tile_Map, pos: [2]f32) {
	dest_tile, dest_tile_ok := tilemap_index_vec2(tm, pos)
	if dest_tile_ok {
		dest_tile.occupier = {}
	}
}

tilemap_can_entity_move_to :: proc(
	tm: ^Tile_Map,
	entity_id: ecs.EntityID,
	current_pos, destination: [2]f32,
) -> bool {
	dest_tile, dest_tile_ok := tilemap_index_vec2(tm, destination)
	def, def_ok := tile_list_get_def(game.tilemap, dest_tile.id)

	if def_ok {
		if Tile_Flag.Collide in def.flags {
			return false
		}
	}

	if dest_tile_ok {
		if dest_tile.occupier != {} {
			occupier := ecs.get_component(&game.world, dest_tile.occupier, Actor)
			can_be_pushed := ecs.has_component(&game.world, dest_tile.occupier, Pushable)
			if occupier.blocks_tile && !can_be_pushed {
				return false
			} else if can_be_pushed {
				move_direction := linalg.normalize(destination - current_pos)
				push_destination := occupier.position + move_direction
				push_tile, _, push_dest_ok := tilemap_get_tile_world(tm, push_destination)
				if push_tile.occupier == {} {
					occupier.position = push_destination
					occupier.visual_position = occupier.position
					push_tile.occupier = dest_tile.occupier
					dest_tile.occupier = {}
				}
			}
			return false
		}
	}
	return true
}

tilemap_on_entity_moved :: proc(
	tm: ^Tile_Map,
	entity_id: ecs.EntityID,
	prev_pos: [2]f32,
	destination: [2]f32,
) {
	prev_tile, prev_tile_ok := tilemap_index_vec2(tm, prev_pos)
	if prev_tile_ok {
		prev_tile.occupier = {}
	}

	dest_tile, dest_tile_ok := tilemap_index_vec2(tm, destination)
	if dest_tile_ok {
		if dest_tile.occupier == {} {
			dest_tile.occupier = entity_id
		}
	}
}

tilemap_index_xy :: proc(tm: ^Tile_Map, x, y: i32) -> (tile: ^Tile, ok: bool) {
	if x < 0 || x >= tm.width || y < 0 || y >= tm.height {
		return nil, false
	}
	idx := y * tm.width + x
	return &tm.global_tiles[idx], true
}

tilemap_index_vec2 :: proc(tm: ^Tile_Map, pos: rl.Vector2) -> (tile: ^Tile, ok: bool) {
	x: i32 = i32(pos.x)
	y: i32 = i32(pos.y)

	return tilemap_index_xy(tm, x, y)
}

tilemap_index :: proc {
	tilemap_index_xy,
	tilemap_index_vec2,
}

tilemap_world_to_tile :: proc(
	tm: ^Tile_Map,
	pos: rl.Vector2,
) -> (
	converted: rl.Vector2,
	ok: bool,
) {
	tile := rl.Vector2{}
	tile.x = math.trunc(pos.x / f32(TILE_SIZE))
	tile.y = math.trunc(pos.y / f32(TILE_SIZE))
	if tile.x < 0 || tile.x > f32(tm.width) || tile.y < 0 || tile.y > f32(tm.height) {
		return {}, false
	}
	return tile, true
}

tilemap_get_tile_world :: proc(
	tm: ^Tile_Map,
	pos: rl.Vector2,
) -> (
	tile: ^Tile,
	def: Tile_Def,
	ok: bool,
) {
	if pos.x < 0 ||
	   pos.x > f32(tm.width * tile_size_i32()) - 1 ||
	   pos.y < 0 ||
	   pos.y > f32(tm.height * tile_size_i32()) - 1 {
		return nil, {}, false
	}
	converted, _ := tilemap_world_to_tile(tm, pos)
	found_tile, found_ok := tilemap_index_vec2(tm, converted)
	if !found_ok {
		return nil, {}, false
	}

	tile = found_tile
	def = tm.tile_list[found_tile.id]
	ok = true
	return
}

// tilemap_set_visible :: proc(tm: ^Tile_Map, x, y: i32, state: bool) {
// 	if tile, ok := tilemap_index(tm, x, y); ok {
// 		if state {
// 			tile.override_flags |= {Tile_Flag.Visible, Tile_Flag.Explored}
// 		} else if Tile_Flag.Visible in tile.override_flags {
// 			tile.override_flags -= {Tile_Flag.Visible}
// 			fmt.println(tile.override_flags)
// 		}
// 	}
// }

tilemap_get_neighbors :: proc(
	tm: ^Tile_Map,
	pos: rl.Vector2,
	include_diagonal := false,
	allocator := context.allocator,
) -> [dynamic]^Tile {
	p := pos

	x := i32(p.x)
	y := i32(p.y)

	// left, left_def, left_ok := tilemap_get_tile_world(tm, p + vec2_scale(VEC2_LEFT, TILE_SIZE))
	// right, right_def, right_ok := tilemap_get_tile_world(tm, p + vec2_scale(VEC2_RIGHT, TILE_SIZE))
	// up, up_def, up_ok := tilemap_get_tile_world(tm, p + vec2_scale(VEC2_UP, TILE_SIZE))
	// down, down_def, down_ok := tilemap_get_tile_world(tm, p + vec2_scale(VEC2_DOWN, TILE_SIZE))

	left, left_ok := tilemap_index(tm, pos + VEC2_LEFT)
	right, right_ok := tilemap_index(tm, pos + VEC2_RIGHT)
	up, up_ok := tilemap_index(tm, pos + VEC2_UP)
	down, down_ok := tilemap_index(tm, pos + VEC2_DOWN)

	// left_up, lu_def, lu_ok := tilemap_get_tile_world(
	// 	tm,
	// 	p + vec2_scale(VEC2_LEFT + VEC2_UP, TILE_SIZE),
	// )
	// right_up, ru_def, ru_ok := tilemap_get_tile_world(
	// 	tm,
	// 	p + vec2_scale(VEC2_RIGHT + VEC2_UP, TILE_SIZE),
	// )
	// left_down, ld_def, ld_ok := tilemap_get_tile_world(
	// 	tm,
	// 	p + vec2_scale(VEC2_LEFT + VEC2_DOWN, TILE_SIZE),
	// )
	// right_down, rd_def, rd_ok := tilemap_get_tile_world(
	// 	tm,
	// 	p + vec2_scale(VEC2_RIGHT + VEC2_DOWN, TILE_SIZE),
	// )

	left_up, lu_ok := tilemap_index(tm, p + VEC2_LEFT + VEC2_UP)
	right_up, ru_ok := tilemap_index(tm, p + VEC2_RIGHT + VEC2_UP)
	left_down, ld_ok := tilemap_index(tm, p + VEC2_LEFT + VEC2_DOWN)
	right_down, rd_ok := tilemap_index(tm, p + VEC2_RIGHT + VEC2_DOWN)

	neighbors := make([dynamic]^Tile, allocator = allocator)

	if left_ok {
		append(&neighbors, left)
	}

	if right_ok {
		append(&neighbors, right)
	}

	if up_ok {
		append(&neighbors, up)
	}

	if down_ok {
		append(&neighbors, down)
	}

	if include_diagonal {
		if lu_ok {
			append(&neighbors, left_up)
		}

		if ru_ok {
			append(&neighbors, right_up)
		}

		if ld_ok {
			append(&neighbors, left_down)
		}

		if rd_ok {
			append(&neighbors, right_down)
		}
	}

	return neighbors
}

tilemap_dda_raycast :: proc(
	tm: ^Tile_Map,
	from, to: rl.Vector2,
	max_distance: f32 = 1000,
	allocator := context.allocator,
) -> DDA_Raycast {
	start := from
	end := to

	from := from
	from.x /= tile_size_f32()
	from.y /= tile_size_f32()

	to := to
	to.x /= tile_size_f32()
	to.y /= tile_size_f32()

	dir := linalg.normalize(to - from)

	UNIT :: f32(1)
	ray_step_size: rl.Vector2
	ray_step_size.x = math.sqrt(UNIT + (dir.y / dir.x) * (dir.y / dir.x))
	ray_step_size.y = math.sqrt(UNIT + (dir.x / dir.y) * (dir.x / dir.y))

	from_array_space, _ := tilemap_world_to_tile(tm, start)
	to_array_space, _ := tilemap_world_to_tile(tm, end)

	// draw_circle(from_array_space * tile_size_f32(), 8, rl.BLUE)
	// draw_circle(to_array_space * tile_size_f32(), 8, rl.ORANGE)

	map_check := from_array_space

	side_dist := rl.Vector2{}
	step := rl.Vector2{}
	if dir.x < 0 {
		step.x = -UNIT
		side_dist.x = (from.x - f32(map_check.x)) * ray_step_size.x
	} else {
		step.x = UNIT
		side_dist.x = (f32(map_check.x + UNIT) - from.x) * ray_step_size.x
	}

	if dir.y < 0 {
		step.y = -UNIT
		side_dist.y = (from.y - f32(map_check.y)) * ray_step_size.y
	} else {
		step.y = UNIT
		side_dist.y = (f32(map_check.y + UNIT) - from.y) * ray_step_size.y
	}

	has_collided := false
	distance: f32 = 0
	iterations: i32 = 0
	tile_result: ^Tile

	for !has_collided {
		if distance >= max_distance || iterations >= 200 {
			break
		}

		if side_dist.x < side_dist.y {
			distance = side_dist.x
			side_dist.x += ray_step_size.x
			map_check.x += step.x
		} else {
			distance = side_dist.y
			side_dist.y += ray_step_size.y
			map_check.y += step.y
		}

		tile, tile_ok := tilemap_index(tm, map_check)
		if tile_ok {
			def := tm.tile_list[tile.id]
			// draw_circle(
			// 	map_check * tile_size_f32(),
			// 	3,
			// 	rl.YELLOW if Tile_Flag.Collide in def.flags else rl.WHITE,
			// )
			if Tile_Flag.Collide in def.flags {
				has_collided = true
			}
		}

		iterations += 1
	}

	hit_position := (from + dir * distance) * tile_size_f32()
	return DDA_Raycast{hit = has_collided, hit_position = hit_position, tile = tile_result}
}

TILE_SIZE :: 16
TILE_CENTER_OFFSET: f32 : f32(TILE_SIZE / 2)

Tile_ID :: enum u16 {
	None,
	Floor,
	Wall,
}

Tile :: struct {
	id:             Tile_ID,
	x, y:           i32,
	override_flags: bit_set[Tile_Flag],
	occupier:       ecs.EntityID,
}

Tile_Flag :: enum u8 {
	None,
	// Solid and you cant walk through it
	Collide,
}

Tile_Def :: struct {
	gid:      u32,
	src_rect: rl.Rectangle,
	tint:     rl.Color,
	flags:    bit_set[Tile_Flag],
}

tile_size_f32 :: proc() -> f32 {
	return f32(TILE_SIZE)
}

tile_size_i32 :: proc() -> i32 {
	return TILE_SIZE
}

tile_center_offset :: proc(pos: rl.Vector2) -> rl.Vector2 {
	return pos + rl.Vector2{f32(TILE_CENTER_OFFSET), f32(TILE_CENTER_OFFSET)}
}

tile_def_from_gid :: proc(tm: ^Tile_Map, gid: u32) -> (def: Tile_Def, tileid: Tile_ID, ok: bool) {
	for key, value in tm.tile_list {
		if value.gid == gid {
			return value, key, true
		}
	}
	return {}, .None, false
}

tile_list_init :: proc(tm: ^Tile_Map, allocator := context.allocator) {
	list := make(map[Tile_ID]Tile_Def, allocator)
	list[Tile_ID.Floor] = Tile_Def {
		gid      = 1,
		src_rect = rl.Rectangle{auto_cast TILE_SIZE, 0, auto_cast TILE_SIZE, auto_cast TILE_SIZE},
		tint     = rl.WHITE,
		flags    = {.None},
	}
	list[Tile_ID.Wall] = Tile_Def {
		gid      = 2,
		src_rect = rl.Rectangle{0, 0, auto_cast TILE_SIZE, auto_cast TILE_SIZE},
		tint     = rl.ColorBrightness(rl.BLUE, -0.65),
		flags    = {.Collide},
	}

	tm.tile_list = list
}

tile_list_get_def :: proc(tm: ^Tile_Map, id: Tile_ID) -> (def: Tile_Def, ok: bool) {
	if id == .None do return {}, false
	return tm.tile_list[id], true
}

// chunk_get_rect :: proc(chunk: ^Tile_Chunk) -> rl.Rectangle {
// 	chunk_rect := rl.Rectangle{}

// 	chunk_rect.x = f32(chunk.x * CHUNK_SIZE * TILE_SIZE)
// 	chunk_rect.y = f32(chunk.y * CHUNK_SIZE * TILE_SIZE)
// 	chunk_rect.width = f32(CHUNK_SIZE * TILE_SIZE)
// 	chunk_rect.height = f32(CHUNK_SIZE * TILE_SIZE)
// 	return chunk_rect
// }
