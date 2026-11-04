
#version 450

in vec3 fragPosition;
in vec3 fragColor;
in vec2 fragUv;

out vec4 o_color;

void main()
{
    // o_color = mix(vec4(fragColor, 1.0), texture(my_texture, fragUv), 0.5);

    float d = fragPosition.y * 0.1;
    o_color = vec4(d, d, d, 1);
}
