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
				norm_buf := gltf2.buffer_slice(data, prim.attributes["NORMAL"])
				uv_buf := gltf2.buffer_slice(data, prim.attributes["TEXCOORD_0"])
				// col_buf := gltf2.buffer_slice(data, prim.attributes["COLOR_0"])

				norm_buffer, norm_buf_ok := norm_buf.([][3]f32)
				uv_buffer, uv_buffer_ok := uv_buf.([][2]f32)
				// col_buffer, col_buffer_ok := col_buf.([][3]f32)

				if vert_buffer, vert_buffer_ok := buf.([][3]f32); vert_buffer_ok {
					for v, vert_idx in vert_buffer {
						vertex := Vertex {
							position = v,
							color    = 1,
						}

						if norm_buf_ok {
							vertex.normal = norm_buffer[vert_idx]
						}

						if uv_buffer_ok {
							vertex.uv = uv_buffer[vert_idx]
						}

						// if col_buffer_ok {
						// 	vertex.color.r = col_buffer[vert_idx].r
						// 	vertex.color.g = col_buffer[vert_idx].g
						// 	vertex.color.b = col_buffer[vert_idx].b
						// }

						append(&verts, vertex)
						append(&scene_mesh_verts, vertex)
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

model_render :: proc(model: Model, position: Vec3, yaw_degrees: f32) {
	mtx := linalg.matrix4_translate_f32(position)
	mtx *= linalg.matrix4_rotate_f32(linalg.RAD_PER_DEG * yaw_degrees, DIR_UP)

	cam_pos := game.render.camera_position
	gl.Uniform3f(
		gl.GetUniformLocation(model.shader_id, "viewPos"),
		cam_pos.x,
		cam_pos.y,
		cam_pos.z,
	)

	// for light in sc.lights {
	// 	update_light_values(sc.shader_id, light)
	// }

	// if input_released(.KEY_Z) {
	// 	wire_frame_mode = !wire_frame_mode
	// }

	// if wire_frame_mode {
	// 	gl.PolygonMode(gl.FRONT_AND_BACK, gl.LINE)
	// } else {

	// 	gl.PolygonMode(gl.FRONT_AND_BACK, gl.FILL)
	// }
	vb_draw_scene_meshes(model.vb, mtx, model.shader_id, model.meshes[:])
}
