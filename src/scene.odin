package main

import "base:runtime"
import "core:c"
import "core:encoding/json"
import "core:fmt"
import linalg "core:math/linalg"
import "core:mem"
import "core:rexcode/isa/ppc_vle"
import "core:strings"
import "gltf2"
import gl "vendor:OpenGL"
import b3 "vendor:box3d"
import "vendor:cgltf"
import "vendor:stb/image"

Shader_Program :: u32

Shader :: struct {
	id:   Shader_Program,
	locs: map[string]any,
}

Scene_Mesh :: struct {
	vertices:       []Vertex,
	indices:        []u32,
	transform:      linalg.Matrix4f32,
	base_vertex:    i32,
	indices_offset: i32,
}

Scene :: struct {
	lit_shader: u32,
	// lights:     [MAX_LIGHTS]Light,
	map_bid:    b3.BodyId,
	vb:         Vertex_Buffer,
	shader_id:  Shader_Program,
	// map_data:   gltf2.Data,
	// meshes:     [dynamic]Scene_Mesh,
}

Model :: struct {
	vb:        Vertex_Buffer,
	meshes:    [dynamic]Scene_Mesh,
	shader_id: Shader_Program,
}

// scene_load_map :: proc(path: string) -> ^Scene {
// 	context.allocator = game.arenas[Arena_Id.Scene].allocator

// 	sc := new(Scene)
// 	sc.meshes = make([dynamic]Scene_Mesh)

// 	lit_shader, lit_shader_ok := gl.load_shaders(
// 		"resources/shaders/lighting.vert.glsl",
// 		"resources/shaders/lighting.frag.glsl",
// 	)

// 	assert(lit_shader_ok)
// 	sc.lit_shader = lit_shader
// 	gl.UseProgram(lit_shader)
// 	defer gl.UseProgram(0)

// 	amb := gl.GetUniformLocation(sc.lit_shader, "ambient")
// 	black := Vec4{0.1, 0.1, 0.1, 1}
// 	gl.Uniform4f(amb, black.x, black.y, black.z, black.w)

// 	sc.lights[0] = create_light(.LIGHT_POINT, {0, 5, 0}, Vec3(0), COLOR_BLUE, sc.lit_shader)

// 	// sc.vb = vb_init_empty()

// 	texture: u32 = ---

// 	img_w: c.int = 0
// 	img_h: c.int = 0
// 	channels: c.int = 0

// 	image.set_flip_vertically_on_load(1)
// 	grid_txt_bytes := image.load("resources/uv_arrow.png", &img_w, &img_h, &channels, 0)

// 	gl.GenTextures(1, &texture)
// 	gl.BindTexture(gl.TEXTURE_2D, texture)
// 	gl.TexImage2D(
// 		gl.TEXTURE_2D,
// 		0,
// 		gl.RGB,
// 		img_w,
// 		img_h,
// 		0,
// 		gl.RGB,
// 		gl.UNSIGNED_BYTE,
// 		grid_txt_bytes,
// 	)
// 	gl.GenerateMipmap(gl.TEXTURE_2D)

// 	program, program_ok := gl.load_shaders(
// 		"resources/shaders/terrain.vert.glsl",
// 		"resources/shaders/terrain.frag.glsl",
// 	)

// 	msg, shader_type := gl.get_last_error_message()
// 	fmt.println(msg, shader_type)

// 	assert(program_ok)

// 	sc.shader_id = program

// 	data, error := gltf2.load_from_file(path, context.temp_allocator)
// 	assert(error == nil)
// 	defer gltf2.unload(data)

// 	scenes, scene_err := gltf2.scenes_parse(data.json_value.(json.Object))
// 	assert(scene_err == nil)

// 	vert_offset_cursor: i32 = 0
// 	indice_offset_cursor: i32 = 0

// 	verts := make([dynamic]Vertex, context.temp_allocator)
// 	indices := make([dynamic]u32, context.temp_allocator)

// 	for n in scenes[0].nodes {
// 		node := data.nodes[n]
// 		if mesh, mesh_ok := node.mesh.(gltf2.Integer); mesh_ok {
// 			scene_mesh_verts := make([dynamic]Vertex, context.temp_allocator)
// 			scene_mesh_indices := make([dynamic]u32, context.temp_allocator)

// 			mesh_data := data.meshes[mesh]

// 			scene_mesh: Scene_Mesh
// 			scene_mesh.base_vertex = vert_offset_cursor
// 			scene_mesh.indices_offset = indice_offset_cursor
// 			for prim in mesh_data.primitives {
// 				buf := gltf2.buffer_slice(data, prim.attributes["POSITION"])
// 				if vert_buffer, vert_buffer_ok := buf.([][3]f32); vert_buffer_ok {
// 					for v in vert_buffer {
// 						append(&verts, Vertex{position = v, color = {1, 0, 1}})
// 						append(&scene_mesh_verts, Vertex{position = v, color = {1, 0, 1}})
// 						vert_offset_cursor += 1
// 					}
// 				}

// 				if indices_acc_index, ind_acc_ind_ok := prim.indices.(gltf2.Integer);
// 				   ind_acc_ind_ok {
// 					acc := data.accessors[indices_acc_index]
// 					if acc.buffer_view == nil {continue}
// 					buf_view := data.buffer_views[acc.buffer_view.(gltf2.Integer)]
// 					possible_buffer := gltf2.buffer_slice(data, indices_acc_index)
// 					if indice_buf, indice_buf_ok := possible_buffer.([]u16); indice_buf_ok {
// 						for x in indice_buf {
// 							append(&indices, cast(u32)x)
// 							append(&scene_mesh_indices, cast(u32)x)
// 							indice_offset_cursor += 1
// 						}
// 					}
// 				}
// 			}

// 			transform := linalg.matrix4_translate(node.translation)
// 			scene_mesh.vertices = scene_mesh_verts[:]
// 			scene_mesh.indices = scene_mesh_indices[:]
// 			scene_mesh.transform = transform
// 			append(&sc.meshes, scene_mesh)
// 		}
// 	}

// 	// vb_push_data(&sc.vb, verts[:], indices[:])
// 	sc.vb = vb_init(verts[:], indices[:])
// 	// fmt.println(sc.vb.vert_count, sc.vb.index_count)

// 	fmt.println(sc.vb.vert_count)
// 	fmt.println(sc.vb.index_count)

// 	for scene_mesh, index in sc.meshes {
// 		converted_verts := make([dynamic]b3.Vec3, context.temp_allocator)
// 		converted_indices := make([dynamic]i32, context.temp_allocator)

// 		for x in scene_mesh.vertices {
// 			append(&converted_verts, x.position)
// 		}

// 		for x in scene_mesh.indices {
// 			append(&converted_indices, i32(x))
// 		}

// 		map_body_def := b3.DefaultBodyDef()
// 		map_bid := b3.CreateBody(game.physics.world_id, map_body_def)
// 		map_body_def.type = .staticBody
// 		// map_body_def.name = "map"

// 		mesh_def := b3.MeshDef {
// 			vertexCount   = auto_cast len(scene_mesh.vertices),
// 			vertices      = raw_data(converted_verts[:]),
// 			indices       = raw_data(converted_indices[:]),
// 			triangleCount = auto_cast len(scene_mesh.vertices) * 3,
// 		}

// 		mesh := b3.CreateMesh(mesh_def, nil, 0)
// 		shape_def := b3.DefaultShapeDef()
// 		sid := b3.CreateMeshShape(map_bid, shape_def, mesh, {1, 1, 1})

// 	}


// 	// sc.lights[0] = create_light(.LIGHT_POINT, {0, 0, 0}, {0, 0, 0}, {1, 1, 1, 1}, sc.shader_id)
// 	return sc
// }

scene_tick :: proc(sc: ^Scene) {
	// 	rl.SetShaderValue(
	// 		sc.lit_shader,
	// 		sc.lit_shader.locs[rl.ShaderLocationIndex.VECTOR_VIEW],
	// 		&game.camera.position,
	// 		rl.ShaderUniformDataType.VEC3,
	// 	)

	// 	for light in sc.lights {
	// 		update_light_values(sc.lit_shader, light)
	// 	}
}

wire_frame_mode := false
scene_render :: proc(sc: ^Scene) {
	model := linalg.MATRIX4F32_IDENTITY

	// for light in sc.lights {
	// 	update_light_values(sc.shader_id, light)
	// }

	if input_released(.KEY_Z) {
		wire_frame_mode = !wire_frame_mode
	}

	if wire_frame_mode {
		gl.PolygonMode(gl.FRONT_AND_BACK, gl.LINE)
	} else {

		gl.PolygonMode(gl.FRONT_AND_BACK, gl.FILL)
	}
	// vb_draw_scene_meshes(sc.vb, model, sc.shader_id, sc.meshes[:])

	// The way our physics debug draw works is that
	// every proc (the same ones that we link to box3d, duh)
	// simply adds to a queue of structs with model matrices
	// and verts. Then we drain them at the end after they've
	// been submitted.
	// b3.World_Draw(game.physics.world_id, &game.physics.debug_draw, c.UINT64_MAX)

	// Run through the queued draw commands and actually draw them.
	// phys_debug_draw_queue_drain()
}

load_model :: proc(path: string, shader_id: Shader_Program) -> Model {
	data, error := gltf2.load_from_file(path)
	fmt.println(error)
	assert(error == nil)
	defer gltf2.unload(data)

	scenes, scene_err := gltf2.scenes_parse(data.json_value.(json.Object))
	assert(scene_err == nil)

	vert_offset_cursor: i32 = 0
	indice_offset_cursor: i32 = 0

	verts := make([dynamic]Vertex, context.temp_allocator)
	indices := make([dynamic]u32, context.temp_allocator)

	model: Model
	model.meshes = make([dynamic]Scene_Mesh)
	model.shader_id = shader_id

	for n in scenes[0].nodes {
		node := data.nodes[n]
		if mesh, mesh_ok := node.mesh.(gltf2.Integer); mesh_ok {
			scene_mesh_verts := make([dynamic]Vertex, context.temp_allocator)
			scene_mesh_indices := make([dynamic]u32, context.temp_allocator)

			mesh_data := data.meshes[mesh]

			scene_mesh: Scene_Mesh
			scene_mesh.base_vertex = vert_offset_cursor
			scene_mesh.indices_offset = indice_offset_cursor
			for prim in mesh_data.primitives {
				buf := gltf2.buffer_slice(data, prim.attributes["POSITION"])
				if vert_buffer, vert_buffer_ok := buf.([][3]f32); vert_buffer_ok {
					for v in vert_buffer {
						append(&verts, Vertex{position = v, color = {1, 0, 1}})
						append(&scene_mesh_verts, Vertex{position = v, color = {1, 0, 1}})
						vert_offset_cursor += 1
					}
				}

				if indices_acc_index, ind_acc_ind_ok := prim.indices.(gltf2.Integer);
				   ind_acc_ind_ok {
					acc := data.accessors[indices_acc_index]
					if acc.buffer_view == nil {continue}
					buf_view := data.buffer_views[acc.buffer_view.(gltf2.Integer)]
					possible_buffer := gltf2.buffer_slice(data, indices_acc_index)
					if indice_buf, indice_buf_ok := possible_buffer.([]u16); indice_buf_ok {
						for x in indice_buf {
							append(&indices, cast(u32)x)
							append(&scene_mesh_indices, cast(u32)x)
							indice_offset_cursor += 1
						}
					}
				}
			}

			transform := linalg.matrix4_translate(node.translation)
			scene_mesh.vertices = scene_mesh_verts[:]
			scene_mesh.indices = scene_mesh_indices[:]
			scene_mesh.transform = transform
			append(&model.meshes, scene_mesh)
		}
	}

	model.vb = vb_init(verts[:], indices[:])
	return model
}

model_render :: proc(model: Model, position: Vec3) {
	mtx := linalg.matrix4_translate_f32(position)

	// for light in sc.lights {
	// 	update_light_values(sc.shader_id, light)
	// }

	if input_released(.KEY_Z) {
		wire_frame_mode = !wire_frame_mode
	}

	if wire_frame_mode {
		gl.PolygonMode(gl.FRONT_AND_BACK, gl.LINE)
	} else {

		gl.PolygonMode(gl.FRONT_AND_BACK, gl.FILL)
	}
	vb_draw_scene_meshes(model.vb, mtx, model.shader_id, model.meshes[:])
}
