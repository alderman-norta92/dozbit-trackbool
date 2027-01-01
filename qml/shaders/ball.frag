#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float roll;
    float time;
};

void main()
{
    vec2 p = vec2((qt_TexCoord0.x - 0.5) * 2.0, (0.5 - qt_TexCoord0.y) * 2.0);
    float radius = length(p);
    float alpha = 1.0 - smoothstep(0.985, 1.0, radius);
    if (alpha <= 0.001)
        discard;

    float z = sqrt(max(0.001, 1.0 - dot(p, p)));
    vec3 normal = normalize(vec3(p, z));
    vec3 light = normalize(vec3(-0.45, -0.58, 0.9));
    float diffuse = max(dot(normal, light), 0.0);
    float specular = pow(max(dot(reflect(-light, normal), vec3(0.0, 0.0, 1.0)), 0.0), 36.0);

    float cs = cos(roll);
    float sn = sin(roll);
    vec2 skin = mat2(cs, -sn, sn, cs) * p;
    float zigzag = skin.y * 7.0 + abs(sin(skin.x * 6.0)) * 0.75;
    float line = abs(fract(zigzag + 0.5) - 0.5);
    float stripes = 1.0 - smoothstep(0.045, 0.11, line);

    vec3 base = mix(vec3(0.69, 0.49, 0.78), vec3(0.37, 0.24, 0.49), smoothstep(-0.65, 0.8, p.y));
    base = mix(base, vec3(0.18, 0.12, 0.25), stripes * 0.34);
    float rim = pow(1.0 - max(normal.z, 0.0), 2.5);
    vec3 color = base * (0.28 + 0.72 * diffuse) + vec3(0.9, 0.73, 1.0) * specular * 0.42;
    color += vec3(0.22, 0.1, 0.3) * rim;
    color += vec3(0.015, 0.008, 0.025) * sin(time * 0.8 + skin.y * 4.0);

    fragColor = vec4(color * alpha, alpha) * qt_Opacity;
}
