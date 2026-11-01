
#version 450

in vec3 fragPosition;
in vec3 fragColor;

out vec4 o_color;

void main()
{
    o_color = vec4(fragColor, 1.0);
}
