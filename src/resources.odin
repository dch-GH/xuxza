package main

import "core:fmt"
import "core:os"
import "core:strings"
import rl "vendor:raylib"

SPRITE_NAMES: []string : {
	"player",
	"rock",
	"axe",
	"wood",
	"bomb",
	"kitchen_knife",
	"bucket",
	"arrow_up",
	"brick",
	"package",
	"hole",
	"tiles",
	"ice",
	"fire",
	"brick_wall",
	"white_square",
}

Resources :: struct {
	sprites: map[string]rl.Texture,
}

resources_load_all :: proc() -> Resources {
	r := Resources{}
	r.sprites = make(map[string]rl.Texture)
	for x in SPRITE_NAMES {
		file_name := fmt.tprintf("{0}.png", x)
		r.sprites[x] = load_sprite(file_name)
	}
	// r.sprites["atlas"] = load_sprite("atlas.png")
	return r
}

resources_unload_all :: proc(resources: ^Resources) -> bool {
	for _, texture in resources.sprites {
		rl.UnloadTexture(texture)
	}

	delete(resources.sprites)
	return true
}

load_sprite :: proc(file_name: string) -> rl.Texture {
	final_path := fmt.tprintf("resources/sprites/{0}", file_name)
	result := strings.clone_to_cstring(final_path, context.temp_allocator)
	// texture := sdl.CreateTextureFromSurface(app.renderer, surface)
	// sdl.SetTextureBlendMode(texture, {sdl.BlendModeFlag.BLEND})
	// sdl.DestroySurface(surface)

	texture := rl.LoadTexture(result)
	rl.SetTextureFilter(texture, rl.TextureFilter.POINT)
	return texture
}

load_sound :: proc(file_name: string) -> rl.Sound {
	final_path := fmt.tprintf("resources/sounds/{0}", file_name)
	result := strings.clone_to_cstring(final_path, context.temp_allocator)
	return rl.LoadSound(result)
}

