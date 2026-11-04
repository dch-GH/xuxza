package main

import ecs "odecs/src"
import gl "vendor:OpenGL"

Actor :: struct {
	position:             Vec2,
	visual_position:      Vec2,
	velocity:             Vec2,
	easing:               Easing,
	disable_after_easing: bool,
	blocks_tile:          bool,
	yaw_angle_degrees:    f32,
}

Player :: struct {
	last_move_time:              f32,
	time_spent_holding_any_move: f32,
}

Render :: struct {
	model:     Model,
	shader_id: Shader_Program,
}

Pushable :: distinct struct{}
Do_Not_Include_In_Undo_History :: distinct struct{}
Does_Not_Occupy_Tile :: distinct struct{}
Disabled :: distinct struct{}
Bring_Me_To_Goal :: distinct struct{}
Do_Not_Destroy :: distinct struct{}

spawn_player :: proc(position: Vec2) -> ecs.EntityID {
	id, id_ok := gl.load_shaders(
		"resources/shaders/default.vert.glsl",
		"resources/shaders/character.frag.glsl",
	)

	entity_id := ecs.add_entity(game.world)
	ecs.add_component(
		game.world,
		entity_id,
		Actor{position = position, visual_position = position},
	)
	ecs.add_component(game.world, entity_id, Player{})
	ecs.add_component(
		game.world,
		entity_id,
		Render{model = load_model("resources/models/person.glb", id)},
	)

	entity_occupy_tile(position, entity_id)
	return entity_id
}

spawn_rock :: proc(position: Vec2) -> ecs.EntityID {
	entity_id := ecs.add_entity(game.world)
	ecs.add_component(
		game.world,
		entity_id,
		Actor{position = position, visual_position = position, blocks_tile = true},
	)
	ecs.add_component(game.world, entity_id, Pushable{})
	ecs.add_component(
		game.world,
		entity_id,
		Render{model = load_model("resources/models/rock.glb", game.default_shader)},
	)

	entity_occupy_tile(position, entity_id)
	return entity_id
}

spawn_goal_hole :: proc(position: Vec2) -> ecs.EntityID {
	entity_id := ecs.add_entity(game.world)
	ecs.add_component(
		game.world,
		entity_id,
		Actor{position = position, visual_position = position, blocks_tile = false},
	)
	ecs.add_component(game.world, entity_id, Do_Not_Include_In_Undo_History{})

	return entity_id
}

// Prefab_Player :: Entity {
// 	kind        = .Player,
// 	sprite_name = "player",
// 	flags       = {.IncludeInUndoHistory},
// }

// Prefab_Rock :: Entity {
// 	kind          = .Rock,
// 	sprite_name   = "rock",
// 	can_be_pushed = true,
// 	blocks_tile   = true,
// 	flags         = {.IncludeInUndoHistory},
// }

// Prefab_Ice :: Entity {
// 	kind          = .Ice,
// 	sprite_name   = "ice",
// 	can_be_pushed = true,
// 	blocks_tile   = true,
// 	flags         = {.IncludeInUndoHistory},
// }

// Prefab_Fire :: Entity {
// 	kind        = .Fire,
// 	sprite_name = "fire",
// 	// can_be_pushed = true,
// 	blocks_tile = true,
// 	flags       = {},
// }

// Prefab_Hole :: Entity {
// 	kind        = .Hole,
// 	sprite_name = "hole",
// 	blocks_tile = false,
// 	flags       = {.NotOccupier},
// }
