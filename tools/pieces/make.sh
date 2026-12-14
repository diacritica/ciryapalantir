#!/bin/sh
# Makes the beveled meshes of the ciryar, client/units/cirya-w.mesh and
# cirya-b.mesh, from the flat ones here: Blender bevels them (bevel.py) and
# Godot gives them their wood (make_meshes.gd). Set GODOT to the Godot 3.5
# binary and BLENDER to Blender if they are not on the PATH.

cd "$(dirname "$0")" || exit 1
here=$(pwd)
GODOT=${GODOT:-godot}
BLENDER=${BLENDER:-blender}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

for colour in w b; do
    "$BLENDER" --background --python bevel.py -- "cirya-$colour-flat.obj" "$work/cirya-$colour.obj" > "$work/blender.log" 2>&1 \
        || { cat "$work/blender.log"; exit 1; }
done

cd ../../client || exit 1
"$GODOT" --no-window --path . -s "$here/make_meshes.gd" -- "$work" 2>&1 | grep -E "cirya-|ERROR"
