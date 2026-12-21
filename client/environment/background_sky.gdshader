// A sky of one colour, the one of the background, for the ambient light and
// the reflections of the tavern. Godot 3 reflected the background colour when
// the environment had no sky, and lit the trays and the mugs with it; Godot 4
// reflects nothing from a background colour. The background itself stays a
// colour
shader_type sky;

uniform vec3 color : source_color;

void sky() {
    COLOR = color;
}
