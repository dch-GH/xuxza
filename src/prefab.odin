package main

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

Prefab_Hole :: Entity {
	kind        = .Hole,
	sprite_name = "hole",
	blocks_tile = false,
	flags       = {.NotOccupier},
}

