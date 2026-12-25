shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

// The frame of a square where the piece taken can go, in the high contrast
// view: a band of the strong colour inside the lines of the board, so the
// piece over it keeps the board behind it

uniform vec4 color : source_color;
// From the centre of the square, where the band starts and where it ends
uniform float inner = 0.9;
uniform float outer = 1.04;

varying vec3 place;

void vertex() {
    place = VERTEX;
}

void fragment() {
    vec2 from_centre = abs(place.xz);
    float distance = max(from_centre.x, from_centre.y);

    if (distance < inner || distance > outer) {
        discard;
    }

    ALBEDO = color.rgb;
}
