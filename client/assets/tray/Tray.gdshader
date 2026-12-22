shader_type spatial;
render_mode cull_disabled;

// The bronze of the trays, as the material that comes with them, but with the
// highlight of each light squeezed below a ceiling. The bronze is almost a
// mirror, so the highlight of a light is a small spot many times brighter than
// white, which burns; the wide and soft sheen around it stays as it was

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap, repeat_enable;
// Metalness in the blue channel and roughness in the green one
uniform sampler2D metal_roughness_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
// The brightest a highlight can be, in the units of the light
uniform float highlight_ceiling = 3.0;

void fragment() {
    ALBEDO = texture(albedo_texture, UV).rgb;
    vec4 metal_roughness = texture(metal_roughness_texture, UV);
    METALLIC = metal_roughness.b;
    ROUGHNESS = metal_roughness.g;
    NORMAL_MAP = texture(normal_texture, UV).rgb;
}

// The same model as Godot's own lights (GGX, with Schlick's Fresnel), up to the
// ceiling: a highlight below it is hardly touched, and one above tends to it
void light() {
    vec3 half_vector = normalize(VIEW + LIGHT);
    float n_dot_l = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
    float n_dot_v = clamp(dot(NORMAL, VIEW), 0.0001, 1.0);
    float n_dot_h = clamp(dot(NORMAL, half_vector), 0.0, 1.0);
    float l_dot_h = clamp(dot(LIGHT, half_vector), 0.0, 1.0);

    float alpha = ROUGHNESS * ROUGHNESS;
    float alpha2 = alpha * alpha;
    float spread = n_dot_h * n_dot_h * (alpha2 - 1.0) + 1.0;
    float distribution = alpha2 / (PI * spread * spread);
    float visibility = 0.5 / (n_dot_l * sqrt(n_dot_v * n_dot_v * (1.0 - alpha2) + alpha2) + n_dot_v * sqrt(n_dot_l * n_dot_l * (1.0 - alpha2) + alpha2));
    vec3 reflectance = mix(vec3(0.04), ALBEDO, METALLIC);
    vec3 fresnel = reflectance + (1.0 - reflectance) * pow(1.0 - l_dot_h, 5.0);

    vec3 highlight = distribution * visibility * fresnel * n_dot_l * ATTENUATION * LIGHT_COLOR;
    float strength = max(highlight.r, max(highlight.g, highlight.b));
    SPECULAR_LIGHT += highlight / (1.0 + strength / highlight_ceiling);
    DIFFUSE_LIGHT += (1.0 - METALLIC) * n_dot_l * ATTENUATION * LIGHT_COLOR / PI;
}
