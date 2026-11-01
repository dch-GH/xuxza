package main

Actor :: struct {
	position:             Vec2,
	visual_position:      Vec2,
	velocity:             Vec2,
	easing:               Easing,
	disable_after_easing: bool,
	blocks_tile:          bool,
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

spawn_player :: proc(position: Vec2) {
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
