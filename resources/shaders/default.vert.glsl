
#version 450

layout(location = 0) in vec3 vertPosition;
layout(location = 1) in vec3 vertNormal;
layout(location = 2) in vec3 vertColor;
layout(location = 3) in vec2 vertUv;

out vec3 fragPosition;
out vec3 fragNormal;
out vec3 fragColor;
out vec2 fragUv;

uniform mat4 mvp;

void main() {
    fragPosition = vertPosition;
    fragColor = vertColor;
    fragUv = vertUv;
    fragNormal = vertNormal;

    gl_Position = mvp * vec4(vertPosition, 1.0);
}
