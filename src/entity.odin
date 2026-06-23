package main

import hm "core:container/handle_map"
import rl "vendor:raylib"

Entity_Handle :: hm.Handle32
ENTITY_INVALID :: Entity_Handle{0, 0}

Entity_Flag :: enum {
	NotOccupier, // goal for instance
	IncludeInUndoHistory,
}

Render_Layer :: enum {
	Bottom,
	Middle,
	Top,
}

Entity :: struct {
	handle:                      Entity_Handle,
	kind:                        Entity_Kind,
	flags:                       bit_set[Entity_Flag],
	disabled:                    bool,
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
	disable_after_easing:        bool,
}

Entity_Kind :: enum {
	Invalid,
	Player,
	Rock,
	Hole,
	Ice,
	Fire,
}

Prefab_Player :: Entity {
	kind        = .Player,
	sprite_name = "player",
	flags       = {.IncludeInUndoHistory},
}

Prefab_Rock :: Entity {
	kind          = .Rock,
	sprite_name   = "rock",
	can_be_pushed = true,
	blocks_tile   = true,
	flags         = {.IncludeInUndoHistory},
}

Prefab_Ice :: Entity {
	kind          = .Ice,
	sprite_name   = "ice",
	can_be_pushed = true,
	blocks_tile   = true,
	flags         = {.IncludeInUndoHistory},
}

Prefab_Fire :: Entity {
	kind        = .Fire,
	sprite_name = "fire",
	// can_be_pushed = true,
	blocks_tile = true,
	flags       = {},
}

Prefab_Hole :: Entity {
	kind        = .Hole,
	sprite_name = "hole",
	blocks_tile = false,
	flags       = {.NotOccupier},
}

