
#version 450

layout(location = 0) in vec3 vertPosition;
layout(location = 1) in vec3 vertColor;

out vec3 fragPosition;
out vec3 fragColor;

uniform mat4 mvp;

void main() {
    fragPosition = vertPosition;
    fragColor = vertColor;

    gl_Position = mvp * vec4(vertPosition, 1.0);
}
