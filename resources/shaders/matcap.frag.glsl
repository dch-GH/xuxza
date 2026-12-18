#version 450

in vec3 fragPosition;
in vec3 fragNormal;
in vec3 fragColor;
in vec2 fragUv;

out vec4 o_color;

uniform vec3 lightPos;
uniform vec3 lightColor;
uniform vec3 viewPos;
uniform sampler2D my_texture;

uniform mat4 view;

void main()
{
    highp vec2 muv = vec2(view * vec4(normalize(fragNormal), 0)) * 0.5 + vec2(0.5, 0.5);
    o_color = texture2D(my_texture, vec2(muv.x, 1.0 - muv.y));
}
