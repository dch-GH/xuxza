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

void main()
{
    vec3 ambient = vec3(0.1, 0.1, 0.1);
    float specularStrength = 0.5;

    // vec3 lightColor = vec3(1., 1., 1.);
    // vec3 lightPos = vec3(-12., 32., -32.);
    vec3 norm = normalize(fragNormal);
    vec3 lightDir = normalize(lightPos - fragPosition);

    float diff = max(dot(norm, lightDir), 0.0);
    vec3 diffuse = diff * lightColor;

    vec3 viewDir = normalize(viewPos - fragPosition);
    vec3 reflectDir = reflect(-lightDir, norm);

    float spec = pow(max(dot(viewDir, reflectDir), 0.0), 32);
    vec3 specular = specularStrength * spec * lightColor;

    vec4 result = vec4(ambient + diffuse + specular, 1);

    float d = fragPosition.y * 0.1;
    o_color = result;
}
