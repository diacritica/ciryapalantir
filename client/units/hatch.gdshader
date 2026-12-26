shader_type spatial;

// A piece of the high contrast view that cannot come into play: plain, with
// diagonal stripes of the colour of its edge, so it is told apart by its
// pattern and not by being seen through

uniform vec4 face : source_color;
uniform vec4 stripe : source_color;
// In units of the world, across the stripes: from one to the next, and how
// wide each is
uniform float period = 0.14;
uniform float width = 0.04;

varying vec2 place;

void vertex() {
    // The stripes keep their size on a piece that is scaled
    place = VERTEX.xz * length(MODEL_MATRIX[0].xyz);
}

void fragment() {
    float across = (place.x + place.y) * 0.70710678;
    ALBEDO = mod(across, period) < width ? stripe.rgb : face.rgb;
    ROUGHNESS = 0.9;
}
