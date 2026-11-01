package main

import "base:runtime"
import "core:c"
import "core:fmt"
import "core:math/linalg"
import "core:mem"
import "core:slice"
import gl "vendor:OpenGL"

Vertex :: struct #packed {
	position: [3]f32,
	color:    [3]f32,
	uv:       [2]f32,
}

Vertex_Buffer :: struct {
	vao:         u32,
	vbo:         u32,
	ebo:         u32,
	vert_count:  u32,
	index_count: u32,
	vertices:    [dynamic]Vertex,
	has_indices: bool,
	indices:     [dynamic]u32,
}

vb_init :: proc(vertices: []Vertex, indices: Maybe([]u32)) -> Vertex_Buffer {
	vb: Vertex_Buffer
	vb.vert_count = cast(u32)len(vertices)
	vb.has_indices = indices != nil
	if vb.has_indices {
		vb.index_count = cast(u32)len(indices.([]u32))
	}

	vb.vertices = make([dynamic]Vertex)
	for v in vertices {
		append(&vb.vertices, v)
	}

	if vb.has_indices {
		vb.indices = make([dynamic]u32)
		for i in indices.([]u32) {
			append(&vb.indices, i)
		}
	}

	vao: u32 = ---
	vbo: u32 = ---
	ebo: u32 = ---

	gl.GenVertexArrays(1, &vao)
	gl.BindVertexArray(vao)

	gl.GenBuffers(1, &vbo)
	gl.BindBuffer(gl.ARRAY_BUFFER, vbo)
	gl.BufferData(gl.ARRAY_BUFFER, size_of(vertices), raw_data(vertices[:]), gl.DYNAMIC_DRAW)

	gl.VertexAttribPointer(0, 3, gl.FLOAT, false, size_of(Vertex), 0)
	gl.EnableVertexAttribArray(0)
	gl.VertexAttribPointer(1, 3, gl.FLOAT, false, size_of(Vertex), size_of(f32) * 3)
	gl.EnableVertexAttribArray(1)
	gl.VertexAttribPointer(2, 2, gl.FLOAT, false, size_of(Vertex), size_of(f32) * 6)
	gl.EnableVertexAttribArray(2)

	if vb.has_indices {
		gl.GenBuffers(1, &ebo)
		gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, ebo)
		gl.BufferData(
			gl.ELEMENT_ARRAY_BUFFER,
			size_of(indices),
			raw_data(indices.([]u32)[:]),
			gl.DYNAMIC_DRAW,
		)

		gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, 0)
	}

	gl.BindBuffer(gl.ARRAY_BUFFER, 0)
	gl.BindVertexArray(0)

	vb.vao = vao
	vb.vbo = vbo
	vb.ebo = ebo
	return vb
}

vb_init_empty :: proc(allocator := context.allocator) -> Vertex_Buffer {
	vb: Vertex_Buffer

	vb.vertices = make([dynamic]Vertex)
	vb.indices = make([dynamic]u32)

	vao: u32 = ---
	vbo: u32 = ---
	ebo: u32 = ---

	gl.GenVertexArrays(1, &vao)
	gl.BindVertexArray(vao)

	gl.GenBuffers(1, &vbo)
	// gl.BindBuffer(gl.ARRAY_BUFFER, vbo)
	// gl.BufferData(gl.ARRAY_BUFFER, size_of(vertices), raw_data(vertices[:]), gl.DYNAMIC_DRAW)

	// gl.VertexAttribPointer(0, 3, gl.FLOAT, false, size_of(Vertex), 0)
	// gl.EnableVertexAttribArray(0)
	// gl.VertexAttribPointer(1, 3, gl.FLOAT, false, size_of(Vertex), size_of(f32) * 3)
	// gl.EnableVertexAttribArray(1)
	// gl.VertexAttribPointer(2, 2, gl.FLOAT, false, size_of(Vertex), size_of(f32) * 6)
	// gl.EnableVertexAttribArray(2)

	gl.GenBuffers(1, &ebo)
	// gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, ebo)
	// gl.BufferData(gl.ELEMENT_ARRAY_BUFFER, size_of(indices), raw_data(indices[:]), gl.DYNAMIC_DRAW)

	// gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, 0)
	// gl.BindBuffer(gl.ARRAY_BUFFER, 0)
	gl.BindVertexArray(0)

	vb.vao = vao
	vb.vbo = vbo
	vb.ebo = ebo
	return vb
}

vb_push_data :: proc(vb: ^Vertex_Buffer, vertices: []Vertex, indices: Maybe([]u32)) {
	incoming_vert_count: u32 = cast(u32)len(vertices)
	incoming_indices_count: u32 = 0

	vb.has_indices = indices != nil
	if vb.has_indices {
		incoming_indices_count = cast(u32)len(indices.([]u32))
	}

	for v in vertices {
		append(&vb.vertices, v)
	}

	if vb.has_indices {
		for i in indices.([]u32) {
			append(&vb.indices, i)
		}
	}

	vb.vert_count += incoming_vert_count
	vb.index_count += incoming_indices_count

	gl.BindVertexArray(vb.vao)

	gl.BindBuffer(gl.ARRAY_BUFFER, vb.vbo)
	gl.BufferData(gl.ARRAY_BUFFER, size_of(vertices), raw_data(vertices[:]), gl.DYNAMIC_DRAW)

	gl.VertexAttribPointer(0, 3, gl.FLOAT, false, size_of(Vertex), 0)
	gl.EnableVertexAttribArray(0)
	gl.VertexAttribPointer(1, 3, gl.FLOAT, false, size_of(Vertex), size_of(f32) * 3)
	gl.EnableVertexAttribArray(1)
	gl.VertexAttribPointer(2, 2, gl.FLOAT, false, size_of(Vertex), size_of(f32) * 6)
	gl.EnableVertexAttribArray(2)

	if vb.has_indices {
		gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, vb.ebo)
		gl.BufferData(
			gl.ELEMENT_ARRAY_BUFFER,
			size_of(indices),
			raw_data(indices.([]u32)[:]),
			gl.DYNAMIC_DRAW,
		)

		gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, 0)
	}

	gl.BindBuffer(gl.ARRAY_BUFFER, 0)
	gl.BindVertexArray(0)
}

vb_clear :: proc(vb: ^Vertex_Buffer) {
	clear(&vb.vertices)
	clear(&vb.indices)
	vb.vert_count = 0
	vb.index_count = 0
}

vb_draw :: proc(
	vb: Vertex_Buffer,
	model := linalg.MATRIX4F32_IDENTITY,
	shader_id: Shader_Program,
) {
	gl.UseProgram(shader_id)
	defer gl.UseProgram(0)
	mvp := game.render.view_projection * model

	mvp_cast: [4 * 4]f32 = ---
	mem.copy(&mvp_cast, &mvp, size_of(mvp))

	gl.BindVertexArray(vb.vao)
	gl.BindBuffer(gl.ARRAY_BUFFER, vb.vbo)
	gl.BufferData(
		gl.ARRAY_BUFFER,
		size_of(Vertex) * cast(int)vb.vert_count,
		raw_data(vb.vertices[:]),
		gl.DYNAMIC_DRAW,
	)

	if vb.has_indices {
		gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, vb.ebo)
		gl.BufferData(
			gl.ELEMENT_ARRAY_BUFFER,
			size_of(u32) * cast(int)vb.index_count,
			raw_data(vb.indices[:]),
			gl.DYNAMIC_DRAW,
		)
	}

	gl.UniformMatrix4fv(gl.GetUniformLocation(shader_id, "mvp"), 1, false, raw_data(mvp_cast[:]))

	if vb.has_indices {
		gl.DrawElements(gl.TRIANGLES, i32(vb.index_count), gl.UNSIGNED_INT, nil)
	} else {
		gl.DrawArrays(gl.TRIANGLES, 0, cast(i32)vb.vert_count)
	}

	if vb.has_indices {
		gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, 0)
	}
	gl.BindBuffer(gl.ARRAY_BUFFER, 0)
	gl.BindVertexArray(0)
}

vb_draw_scene_meshes :: proc(
	vb: Vertex_Buffer,
	model := linalg.MATRIX4F32_IDENTITY,
	shader_id: Shader_Program,
	meshes: []Scene_Mesh,
) {
	gl.UseProgram(shader_id)
	defer gl.UseProgram(0)
	mvp := game.render.view_projection * model

	mvp_cast: [4 * 4]f32 = ---
	mem.copy(&mvp_cast, &mvp, size_of(mvp))

	gl.UniformMatrix4fv(gl.GetUniformLocation(shader_id, "mvp"), 1, false, raw_data(mvp_cast[:]))

	gl.BindVertexArray(vb.vao)
	gl.BindBuffer(gl.ARRAY_BUFFER, vb.vbo)
	gl.BufferData(
		gl.ARRAY_BUFFER,
		size_of(Vertex) * cast(int)len(vb.vertices),
		raw_data(vb.vertices[:]),
		gl.DYNAMIC_DRAW,
	)

	gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, vb.ebo)
	gl.BufferData(
		gl.ELEMENT_ARRAY_BUFFER,
		size_of(u32) * cast(int)len(vb.indices),
		raw_data(vb.indices[:]),
		gl.DYNAMIC_DRAW,
	)

	offset: c.int = 0
	for mesh in meshes {
		offset := rawptr(uintptr((mesh.indices_offset * size_of(u32))))
		gl.DrawElementsBaseVertex(
			gl.TRIANGLES,
			auto_cast len(mesh.indices),
			gl.UNSIGNED_INT,
			offset,
			mesh.base_vertex,
		)
	}

	gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, 0)
	gl.BindBuffer(gl.ARRAY_BUFFER, 0)
	gl.BindVertexArray(0)
}

mesh_cube :: proc(pos: Maybe(Vec3) = nil) -> (vertices: [6 * 4]Vertex, indices: [6 * 6]u32) {
	vertices = [6 * 4]Vertex {
		// Front face
		Vertex{{-0.5, 0.5, 0.5}, {1.0, 1.0, 0.0}, {0.0, 1.0}}, // top left      // 0
		Vertex{{-0.5, -0.5, 0.5}, {0.0, 0.0, 1.0}, {0.0, 0.0}}, // bottom left  // 1
		Vertex{{0.5, -0.5, 0.5}, {0.0, 1.0, 0.0}, {1.0, 0.0}}, // bottom right  // 2
		Vertex{{0.5, 0.5, 0.5}, {1.0, 0.0, 0.0}, {1.0, 1.0}}, // top right      // 3

		// Right face
		Vertex{{0.5, 0.5, 0.5}, {1.0, 1.0, 0.0}, {0.0, 1.0}}, // top left       // 4
		Vertex{{0.5, -0.5, 0.5}, {0.0, 0.0, 1.0}, {0.0, 0.0}}, // bottom left   // 5
		Vertex{{0.5, -0.5, -0.5}, {0.0, 1.0, 0.0}, {1.0, 0.0}}, // bottom right // 6
		Vertex{{0.5, 0.5, -0.5}, {1.0, 0.0, 0.0}, {1.0, 1.0}}, // top right     // 7

		// Back face
		Vertex{{-0.5, 0.5, -0.5}, {1.0, 1.0, 0.0}, {1.0, 1.0}}, // top left    // 8
		Vertex{{-0.5, -0.5, -0.5}, {0.0, 0.0, 1.0}, {1.0, 0.0}}, // bottom left // 9
		Vertex{{0.5, -0.5, -0.5}, {0.0, 1.0, 0.0}, {0.0, 0.0}}, // bottom right// 10
		Vertex{{0.5, 0.5, -0.5}, {1.0, 0.0, 0.0}, {0.0, 1.0}}, // top right   // 11

		// Left face
		Vertex{{-0.5, 0.5, 0.5}, {1.0, 1.0, 0.0}, {1.0, 1.0}}, // top left     // 12
		Vertex{{-0.5, -0.5, 0.5}, {0.0, 0.0, 1.0}, {1.0, 0.0}}, // bottom left  // 13
		Vertex{{-0.5, -0.5, -0.5}, {0.0, 1.0, 0.0}, {0.0, 0.0}}, // bottom right // 14
		Vertex{{-0.5, 0.5, -0.5}, {1.0, 0.0, 0.0}, {0.0, 1.0}}, // top right    // 15

		// Top face
		Vertex{{-0.5, 0.5, -0.5}, {1.0, 1.0, 0.0}, {0.0, 1.0}}, // top left     // 16
		Vertex{{-0.5, 0.5, 0.5}, {0.0, 0.0, 1.0}, {0.0, 0.0}}, // bottom left   // 17
		Vertex{{0.5, 0.5, 0.5}, {0.0, 1.0, 0.0}, {1.0, 0.0}}, // bottom right   // 18
		Vertex{{0.5, 0.5, -0.5}, {1.0, 0.0, 0.0}, {1.0, 1.0}}, // top right     // 19

		// Bottom face
		Vertex{{0.5, -0.5, -0.5}, {1.0, 1.0, 0.0}, {0.0, 1.0}}, // top left     // 20
		Vertex{{0.5, -0.5, 0.5}, {0.0, 0.0, 1.0}, {0.0, 0.0}}, // bottom left   // 21
		Vertex{{-0.5, -0.5, 0.5}, {0.0, 1.0, 0.0}, {1.0, 0.0}}, // bottom right   // 22
		Vertex{{-0.5, -0.5, -0.5}, {1.0, 0.0, 0.0}, {1.0, 1.0}}, // top right     // 23
	}

	if pos != nil {
		for &v in vertices {
			v.position += pos.(Vec3)
		}
	}

	indices = [6 * 6]u32 {
		0,
		1,
		3,
		1,
		2,
		3,
		4,
		5,
		7,
		5,
		6,
		7,
		11,
		10,
		9,
		11,
		9,
		8,
		15,
		14,
		13,
		15,
		13,
		12,
		16,
		17,
		19,
		17,
		18,
		19,
		20,
		21,
		23,
		21,
		22,
		23,
	}

	return vertices, indices
}

mesh_quad :: proc() -> (vertices: [4]Vertex, indices: [6]u32) {
	vertices = [4]Vertex {
		Vertex{{-0.5, 0.5, 0.0}, {1.0, 1.0, 0.0}, {0.0, 1.0}}, // top left
		Vertex{{-0.5, -0.5, 0.0}, {0.0, 0.0, 1.0}, {0.0, 0.0}}, // bottom left
		Vertex{{0.5, -0.5, 0.0}, {0.0, 1.0, 0.0}, {1.0, 0.0}}, // bottom right
		Vertex{{0.5, 0.5, 0.0}, {1.0, 0.0, 0.0}, {1.0, 1.0}}, // top right
	}

	indices = [6]u32{0, 1, 3, 1, 2, 3}
	return vertices, indices
}
