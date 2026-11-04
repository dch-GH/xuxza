
#version 450

in vec3 fragPosition;
in vec3 fragNormal;
in vec3 fragColor;
in vec2 fragUv;

out vec4 o_color;

uniform vec3 viewPos;
uniform sampler2D my_texture;

void main()
{
    // vec3 lightDir = (0.2, 0.3, 1)
    // vec3 viewDir = normalize(viewPos - fragPosition);
    // vec3 reflectDir = reflect(-lightDir, )
    // o_color = mix(vec4(fragColor, 1.0), texture(my_texture, fragUv), 0.5);
    // o_color = texture(my_texture, fragUv);
    o_color = vec4(fragNormal, 1.0);
}
