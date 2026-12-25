#!/usr/bin/env python3
"""Brings the look of the components of Penpot (Cirya DS) to the client.

    sync.py read FILE   keeps what export.js returned as design.json, and says
                        what changed since the last time
    sync.py             writes design.json into the scenes, styles, icons and
                        scripts of the client, following map.txt
    sync.py --check     only says what is different; exits with 1 if anything is

Only what is different is written, so a run with nothing new touches no file.
It ends with what Penpot says and this cannot follow, so nothing is lost in
silence. README.md tells the whole way, from Penpot to the exported game.
"""

import json
import math
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
CLIENT = os.path.normpath(os.path.join(HERE, "..", "..", "client"))
DESIGN = os.path.join(HERE, "design.json")
MAP = os.path.join(HERE, "map.txt")
THEME = "assets/interface/Theme.tres"
STORY = "story"
HIGH_CONTRAST = "high-contrast"
PROPERTIES = ["fill", "stroke", "width", "radius", "font", "shadow", "hidden"]
# What each kind of map.txt takes from a layer, to tell what nobody takes
TAKES = {
    "style": {"fill", "stroke", "width", "radius"}, "shape": {"fill", "stroke", "width", "radius"},
    "box": {"fill", "stroke", "width", "radius", "shadow"}, "frame": {"fill", "stroke", "width", "radius", "shadow"},
    "window": {"fill", "stroke", "width", "radius", "shadow"}, "scroll": {"fill", "stroke", "width", "radius"},
    "text": {"fill", "font"}, "fill": {"fill"}, "alpha": {"fill"}, "stroke": {"stroke"}, "width": {"width"},
    "size": {"font"}, "outline": {"stroke", "width"}, "radius": {"radius"},
}
# The height of a line of Alegreya in Godot, for its size
LINE = 34.0 / 24


class Problem(Exception):
    pass


# ---------------------------------------------------------------- the design

class Design:
    def __init__(self, data, view):
        self.data = data
        self.values = {}
        for name, token_set in data["sets"].items():
            if name.startswith("view/"):
                if name != "view/" + view:
                    continue
            elif not token_set["active"]:
                continue
            self.values.update(token_set["tokens"])

    # The value of a token, following the ones it names
    def token(self, name, trail=()):
        if name in trail:
            raise Problem("the token %s names itself" % name)
        if name not in self.values:
            raise Problem("the token %s does not exist" % name)
        return self.resolve(self.values[name], trail + (name,))

    def resolve(self, value, trail=()):
        if isinstance(value, list):
            return [self.resolve(one, trail) for one in value]
        if isinstance(value, dict):
            return {key: self.resolve(one, trail) for key, one in value.items()}
        if not isinstance(value, str):
            return value
        whole = re.fullmatch(r"\{([^{}]+)\}", value.strip())
        if whole:
            return self.token(whole.group(1).strip(), trail)
        return re.sub(r"\{([^{}]+)\}", lambda m: str(self.token(m.group(1).strip(), trail)), value)

    def layer(self, component, path):
        layers = self.data["components"].get(component)
        if layers is None:
            raise Problem("the component «%s» is not in Penpot" % component)
        if path not in layers and path != ".":
            raise Problem("«%s» has no layer «%s» with a look" % (component, path))
        return Layer(self, layers.get(path, {}), self.data["sizes"].get(component))


# The look of a layer with its tokens resolved
class Layer:
    def __init__(self, design, raw, size):
        self.design = design
        self.raw = raw
        self.size = size

    def value(self, key):
        raw = self.raw.get(key)
        if isinstance(raw, str) and raw in self.design.values:
            return self.design.token(raw)
        return raw

    def paint(self, key):
        value = self.value(key)
        if value is None:
            return None
        if isinstance(value, dict):
            return [(color(hex_value)[:3] + (alpha,), offset) for hex_value, alpha, offset in value["gradient"]]
        return color(value)

    # A single colour: of a gradient, the most solid of its ends
    def solid(self, key):
        value = self.paint(key)
        if isinstance(value, list):
            return max(value, key=lambda stop: (stop[0][3], stop[1]))[0]
        return value

    def fill(self):
        return self.solid("fill") or (0.0, 0.0, 0.0, 0.0)

    def stroke(self):
        return self.solid("stroke") or (0.0, 0.0, 0.0, 0.0)

    def width(self):
        return number(self.value("width") or 0) if "stroke" in self.raw else 0

    def radius(self):
        return number(self.value("radius") or 0)

    def font_size(self):
        font = self.value("font")
        return number(font.get("fontSize", font.get("size")))

    def font_family(self):
        font = self.value("font")
        family = font.get("fontFamily", font.get("family"))

        # A list with the token of the family, which is a list too
        while isinstance(family, list):
            family = family[0]

        return family

    def shadow(self):
        value = self.value("shadow")
        if not value:
            return None
        one = value[0] if isinstance(value, list) else value
        read = lambda *names: next(one[name] for name in names if name in one)
        return {"x": number(read("offsetX", "x")), "y": number(read("offsetY", "y")), "blur": number(read("blur")),
                "spread": number(read("spread")), "color": color(read("color"))}


def number(value):
    if isinstance(value, (int, float)):
        found = float(value)
    else:
        match = re.fullmatch(r"\s*(-?[\d.]+)\s*(px)?\s*", value)
        if not match:
            raise Problem("«%s» is not a number" % value)
        found = float(match.group(1))
    return int(found) if found == int(found) else found


# #rgb, #rrggbb, #rrggbbaa, #rrggbb/alpha, rgb(), rgba(), hsl() and hsla()
def color(value):
    text = value.strip().lower()
    match = re.fullmatch(r"#([0-9a-f]{3,8})(?:/([\d.]+))?", text)
    if match:
        digits = match.group(1)
        if len(digits) in (3, 4):
            digits = "".join(d * 2 for d in digits)
        if len(digits) in (6, 8):
            parts = [int(digits[i:i + 2], 16) / 255.0 for i in range(0, len(digits), 2)]
            return tuple(parts[:3]) + (float(match.group(2)) if match.group(2) else (parts[3] if len(parts) == 4 else 1.0),)
    match = re.fullmatch(r"(rgb|hsl)a?\(([^)]*)\)", text)
    if match:
        parts = [p for p in re.split(r"[\s,/]+", match.group(2).strip()) if p]
        alpha = percent(parts[3]) if len(parts) > 3 else 1.0
        if match.group(1) == "rgb":
            return tuple(percent(p) if p.endswith("%") else float(p) / 255 for p in parts[:3]) + (alpha,)
        import colorsys
        hue = float(parts[0].replace("deg", "")) / 360
        return tuple(colorsys.hls_to_rgb(hue % 1, percent(parts[2]), percent(parts[1]))) + (alpha,)
    raise Problem("«%s» is not a colour this knows" % value)


def percent(text):
    return float(text[:-1]) / 100 if text.endswith("%") else float(text)


# ---------------------------------------------------------------- the files

# The same colour on the screen; what cannot be seen is all the same
def same_color(one, other):
    eighth = lambda c: [int(round(v * 255)) for v in c]
    return (one[3] == 0 and other[3] == 0) or eighth(one) == eighth(other)


def godot_number(value):
    return ("%.6f" % value).rstrip("0").rstrip(".")


# A text of the client, changed in memory and written at the end
class Text:
    def __init__(self, path):
        self.path = path
        self.full = os.path.join(CLIENT, path)
        if not os.path.exists(self.full):
            raise Problem("there is no %s" % path)
        with open(self.full, encoding="utf-8") as f:
            self.before = self.text = f.read()


# A scene or a resource: sections with properties, one for each line
class Resource(Text):
    # Where the section with that header starts; its end moves as it is written
    def section(self, header):
        match = re.search(header, self.text, re.M)
        return match.end() if match else None

    def end(self, start):
        end = self.text.find("\n[", start)
        return len(self.text) if end < 0 else end + 1

    def node(self, path):
        parent, _, name = path.rpartition("/")
        found = self.section(r'^\[node name="%s"(?: type="[^"]*")? parent="%s"[^\]]*\]$' % (re.escape(name), re.escape(parent or ".")))
        if not found:
            raise Problem("%s has no node %s" % (self.path, path))
        return found

    def get(self, start, name):
        match = re.search(r"^%s = (.*)$" % re.escape(name), self.text[start:self.end(start)], re.M)
        return match.group(1) if match else None

    # Where it is missing it goes after the last property of its kind, or first
    def set(self, start, name, value):
        end = self.end(start)
        body = self.text[start:end]
        line = "%s = %s" % (name, value)
        pattern = re.compile(r"^%s = .*$" % re.escape(name), re.M)
        if pattern.search(body):
            body = pattern.sub(lambda m: line, body, 1)
        else:
            kind = re.escape(name.split("/")[0] if "/" in name else name.rsplit("_", 1)[0])
            kin = list(re.finditer(r"^%s.* = .*$" % kind, body, re.M)) or list(re.finditer(r"^(offset_|layout_|anchor|content_margin_|bg_color).* = .*$", body, re.M))
            at = kin[-1].end() if kin else 0
            body = body[:at] + "\n" + line + body[at:]
        self.text = self.text[:start] + body + self.text[end:]


class Client:
    def __init__(self):
        self.texts = {}
        self.written = {}
        self.changes = []
        self.notes = []

    def text(self, path):
        if path not in self.texts:
            self.texts[path] = (Resource if path.endswith((".tscn", ".tres")) else Text)(path)
        return self.texts[path]

    def note(self, text):
        if text not in self.notes:
            self.notes.append(text)

    # Two layers that share a place in Godot must agree on it: the first one
    # of map.txt wins, and the other is told
    def claims(self, place, value, source, same):
        if place in self.written:
            first, by = self.written[place]
            if not same(first, value):
                # One line for the four sides or corners of a style
                place = re.sub(r"(border_width|corner_radius)_\w+$", r"\1", place)
                self.note("%s and %s share %s in Godot, and now they differ: it has the first one" % (by, source, place))
            return False
        self.written[place] = (value, source)
        return True

    def change(self, place, old, new, source):
        self.changes.append("%s: %s -> %s  (%s)" % (place, old, new, source))

    # Where the properties at an address are, following SubResource and
    # ExtResource, and the name of the one to write, if any
    def find(self, address, follow=False):
        path, _, rest = address.partition("#")
        resource = self.text(path)
        node, _, name = rest.partition(":")
        if not path.endswith(".tscn"):
            node, name = "", rest
        if node:
            start = resource.node(node)
        else:
            start = resource.section(r"^\[resource\]$")
        if not follow or not name:
            return resource, start, name, "%s#%s" % (path, rest) if rest else path
        value = resource.get(start, name)
        return self.follow(resource, value, path)

    # The properties of a SubResource or ExtResource that a property names
    def follow(self, resource, value, path):
        match = re.match(r'(Sub|Ext)Resource\("([^"]+)"\)', value or "")
        if not match:
            return None
        if match.group(1) == "Sub":
            return resource, resource.section(r'^\[sub_resource type="[^"]*" id="%s"\]$' % re.escape(match.group(2))), "", "%s#SubResource(%s)" % (path, match.group(2))
        other = self.text(ext_path(resource, match.group(2)))
        return other, other.section(r"^\[resource\]$"), "", other.path

    def put_color(self, address, value, source):
        path, _, rest = address.partition("#")
        if path.endswith(".gd"):
            return self.put_constant(path, rest, value, source)
        if path.endswith(".svg"):
            return self.put_svg(path, rest, {"fill": value}, source)
        resource, start, name, place = self.find(address)
        self.write_color(resource, start, name, place, value, source)

    def write_color(self, resource, start, name, place, value, source):
        if not self.claims(place, value, source, same_color):
            return
        old = resource.get(start, name)
        if name == "text":
            match = re.search(r"\[color=(#[0-9a-fA-F]{6})\]", old)
            if not same_color(color(match.group(1)), value):
                new = "#%02X%02X%02X" % tuple(int(round(v * 255)) for v in value[:3])
                resource.set(start, name, old.replace(match.group(1), new))
                self.change(place, match.group(1), new, source)
            return
        if old and same_color(read_color(old), value):
            return
        new = "Color(%s)" % ", ".join(godot_number(v) for v in value)
        resource.set(start, name, new)
        self.change(place, old or "nothing", new, source)

    def write_number(self, resource, start, name, place, value, source, missing):
        if not self.claims(place, value, source, lambda a, b: a == b):
            return
        old = resource.get(start, name)
        if (float(old) if old else missing) == value:
            return
        resource.set(start, name, godot_number(value) + (".0" if old and "." in old and value == int(value) else ""))
        self.change(place, old or "nothing", godot_number(value), source)

    def put_constant(self, path, name, value, source):
        text = self.text(path)
        place = "%s#%s" % (path, name)
        is_color = isinstance(value, tuple)
        if not self.claims(place, value, source, same_color if is_color else lambda a, b: a == b):
            return
        match = re.search(r"^const %s = (.*)$" % re.escape(name), text.text, re.M)
        if not match:
            raise Problem("%s has no const %s" % (path, name))
        old = match.group(1)
        if same_color(read_color(old), value) if is_color else float(old) == value:
            return
        numbers = value[:3] if is_color and value[3] == 1 else value
        new = "Color(%s)" % ", ".join(godot_number(v) for v in numbers) if is_color else godot_number(value)
        text.text = text.text[:match.start(1)] + new + text.text[match.end(1):]
        self.change(place, old, new, source)

    # The attributes of the element with that id, or their place in its style
    def put_svg(self, path, name, look, source):
        text = self.text(path)
        match = re.search(r'<[a-z]+\s[^<>]*?\bid="%s"[^<>]*>' % re.escape(name), text.text)
        if not match:
            raise Problem("%s has no element #%s" % (path, name))
        tag = match.group(0)
        for key, value in look.items():
            place = "%s#%s.%s" % (path, name, key)
            is_color = isinstance(value, tuple)
            if not self.claims(place, value, source, same_color if is_color else lambda a, b: a == b):
                continue
            if is_color:
                old_hex = svg_get(tag, key)
                if old_hex in (None, "none") and value[3] == 0:
                    continue
                old = None if old_hex in (None, "none") else color(old_hex)[:3] + (float(svg_get(tag, key + "-opacity") or 1),)
                if old and same_color(old, value):
                    continue
                tag = svg_set(tag, key, svg_color(value))
                if value[3] != 1 or svg_get(tag, key + "-opacity"):
                    tag = svg_set(tag, key + "-opacity", godot_number(value[3]))
                self.change(place, old_hex, svg_color(value), source)
            elif abs(float(svg_get(tag, key) or 0) - value) > 0.0001:
                self.change(place, svg_get(tag, key), godot_number(value), source)
                tag = svg_set(tag, key, godot_number(value))
        text.text = text.text[:match.start()] + tag + text.text[match.end():]

    # A drawing made here whole: an SVG and the style that cuts it in nine
    def put_drawing(self, path, content, source):
        if not self.claims(path, content, source, lambda a, b: strip_source(a) == strip_source(b)):
            return
        full = os.path.join(CLIENT, path)
        if not os.path.exists(full):
            self.texts[path] = new = Text.__new__(Text)
            new.path, new.full, new.before = path, full, None
        old = self.text(path).before
        self.texts[path].text = content
        if old != content:
            self.change(path, "the drawing" if old else "nothing", "drawn again", source)

    def save(self):
        for text in self.texts.values():
            if text.text != text.before:
                with open(text.full, "w", encoding="utf-8") as f:
                    f.write(text.text)


def strip_source(content):
    return re.sub(r"<!--.*?-->", "", content, flags=re.S)


# The file of client/ that an ExtResource of a scene or resource names
def ext_path(resource, id):
    ext = re.search(r'^\[ext_resource type="[^"]*"(?: uid="[^"]*")? path="res://([^"]*)" id="%s"\]$' % re.escape(id), resource.text, re.M)
    if not ext:
        raise Problem("%s has no ExtResource %s" % (resource.path, id))
    return ext.group(1)


def read_color(text):
    match = re.fullmatch(r"Color\(\s*([^)]*?)\s*\)", text.strip())
    if not match:
        raise Problem("«%s» is not a colour" % text)
    parts = [float(p) for p in match.group(1).split(",")]
    return tuple(parts) if len(parts) == 4 else tuple(parts) + (1.0,)


def svg_color(value):
    return "#%02x%02x%02x" % tuple(int(round(v * 255)) for v in value[:3])


def svg_get(tag, name):
    match = re.search(r'(?<![\w-])%s="([^"]*)"' % name, tag) or re.search(r"(?<![\w-])%s:([^;\"]*)" % name, tag)
    return match.group(1) if match else None


def svg_set(tag, name, value):
    if re.search(r'(?<![\w-])%s="' % name, tag):
        return re.sub(r'(?<![\w-])%s="[^"]*"' % name, '%s="%s"' % (name, value), tag, count=1)
    if re.search(r"(?<![\w-])%s:" % name, tag):
        return re.sub(r"(?<![\w-])%s:[^;\"]*" % name, "%s:%s" % (name, value), tag, count=1)
    return re.sub(r"\s*(/?)>$", lambda m: ' %s="%s"%s>' % (name, value, m.group(1)), tag)


# ---------------------------------------------------------------- drawings

# Rectangles as Penpot paints them, with the line inside their edge and the
# shadow around, since the SVG of Godot has no blur
class Drawing:
    def __init__(self):
        self.gradients = []
        self.parts = []

    def paint(self, name, value):
        if isinstance(value, list):
            self.gradients.append(value)
            return '%s="url(#g%d)"' % (name, len(self.gradients))
        return '%s="%s"' % (name, svg_color(value)) + ("" if value[3] == 1 else ' %s-opacity="%s"' % (name, godot_number(value[3])))

    def rect(self, x, y, width, height, radius, paint):
        corner = ' rx="%s"' % godot_number(radius) if radius > 0 else ""
        self.parts.append('  <rect x="%s" y="%s" width="%s" height="%s"%s %s/>' % (*map(godot_number, (x, y, width, height)), corner, paint))

    def layer(self, layer, x, y, width, height, filled=True):
        radius = min(layer.radius(), width / 2.0, height / 2.0)
        if filled and layer.paint("fill"):
            self.rect(x, y, width, height, radius, self.paint("fill", layer.paint("fill")))
        line = layer.width()
        if line and layer.paint("stroke"):
            self.rect(x + line / 2.0, y + line / 2.0, width - line, height - line, max(radius - line / 2.0, 0),
                      'fill="none" %s stroke-width="%s"' % (self.paint("stroke", layer.paint("stroke")), godot_number(line)))

    # From outside in, each ring adding what is missing for its distance
    def shadow(self, shadow, reach, x, y, width, height, radius):
        soft = max(shadow["blur"] / 2.0, 0.01)
        before = 0.0
        for grow in range(reach, 0, -1):
            far = (grow - 0.5 - shadow["spread"]) / soft
            dark = shadow["color"][3] * (1 - 0.5 * (1 + math.erf(far / math.sqrt(2))))
            step = 1 - (1 - dark) / (1 - before) if before < 1 else 0
            before = dark
            if step > 0.002:
                self.rect(x + shadow["x"] - grow, y + shadow["y"] - grow, width + 2 * grow, height + 2 * grow, radius + grow,
                          self.paint("fill", shadow["color"][:3] + (step,)))

    def svg(self, width, height, about):
        defs = ""
        for i, stops in enumerate(self.gradients):
            inner = "".join('<stop offset="%s" stop-color="%s" stop-opacity="%s"/>' % (godot_number(at), svg_color(c), godot_number(c[3])) for c, at in stops)
            defs += '  <linearGradient id="g%d" x1="0" y1="0" x2="0" y2="1">%s</linearGradient>\n' % (i + 1, inner)
        return ('<?xml version="1.0" encoding="UTF-8"?>\n<!-- %s in the Penpot design system, drawn by tools/penpot/sync.py -->\n'
                '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">\n' % (about, width, height, width, height)
                + ("  <defs>\n%s  </defs>\n" % defs if defs else "") + "\n".join(self.parts) + "\n</svg>\n")


def reach_of(shadow):
    return int(math.ceil(max(shadow["spread"] + shadow["blur"] + max(abs(shadow["x"]), abs(shadow["y"])), 0))) + 1 if shadow else 0


# The margins come left, right, top and bottom, and are written as Godot 4
# saves them. A content margin of None is left out, for Godot to take the
# texture margin: the groove of a scroll bar is as wide as that
def style_of(svg, width, height, margins, expand, content=None):
    names = ("left", "right", "top", "bottom")
    side = lambda values: [(name, dict(zip(names, values))[name]) for name in ("left", "top", "right", "bottom")]
    lines = ['[gd_resource type="StyleBoxTexture" format=3]', "", '[ext_resource type="Texture2D" path="res://%s" id="1"]' % svg, "", "[resource]"]
    if content:
        lines += ["content_margin_%s = %.1f" % pair for pair in side(content) if pair[1] is not None]
    lines += ['texture = ExtResource("1")']
    lines += ["expand_margin_%s = %.1f" % pair for pair in side(expand) if pair[1]]
    lines += ["region_rect = Rect2(0, 0, %d, %d)" % (width, height)]
    lines += ["texture_margin_%s = %.1f" % pair for pair in side(margins)]
    return "\n".join(lines) + "\n"


def put_both(client, base, drawing, width, height, margins, expand, about, content=None):
    client.put_drawing(base + ".svg", drawing.svg(width, height, about), about)
    client.put_drawing(base.replace("-", "_") + ".tres", style_of(base + ".svg", width, height, margins, expand, content), about)


def warn_gradient(client, layer, source):
    for key in ("fill", "stroke"):
        value = layer.value(key)
        if isinstance(value, dict) and value["from"][0] != value["to"][0]:
            client.note("%s has a gradient in its %s that is not straight down: it is drawn as if it were" % (source, key))


# A button: the height of Penpot, and the width of its text with the padding
def draw_button(client, design, component, path, base, source, filled):
    layer = design.layer(component, path)
    warn_gradient(client, layer, source)
    shadow = layer.shadow() if filled else None
    reach = reach_of(shadow)
    height = layer.size[1]
    edge = int(math.ceil(max(min(layer.radius(), height / 2.0), layer.width()))) + 1
    width = 2 * edge + 14
    drawing = Drawing()
    if shadow:
        drawing.shadow(shadow, reach, reach, reach, width, height, min(layer.radius(), height / 2.0))
    drawing.layer(layer, reach, reach, width, height, filled)
    across = layer.size[3] if len(layer.size) > 2 else 0
    size = design.layer(component, "label").font_size()
    down = max(round((height - round(size * LINE)) / 2.0), 0)
    side = min(edge, int(height) // 2) + reach
    put_both(client, base, drawing, width + 2 * reach, height + 2 * reach, (edge + reach, edge + reach, side, side), (reach,) * 4, source, (across, across, down, down))


# The window of a dialog: its panel, and over it the bar of the title, which
# Godot draws out of the rectangle of the dialog
def draw_window(client, design, component, path, base, source):
    panel, bar = design.layer(component, path), design.layer(component, "title-bar")
    warn_gradient(client, panel, source)
    warn_gradient(client, bar, source)
    top = 20
    shadow = panel.shadow()
    reach = reach_of(shadow)
    edge = int(math.ceil(max(panel.radius(), panel.width(), bar.width(), min(bar.radius(), top / 2.0)))) + 1
    size = 2 * edge + 14
    drawing = Drawing()
    if shadow:
        drawing.shadow(shadow, reach, reach, reach + top, size, size, panel.radius())
    drawing.layer(panel, reach, reach + top, size, size)
    drawing.layer(bar, reach, reach, size, top)
    put_both(client, base, drawing, size + 2 * reach, size + top + 2 * reach, (edge + reach, edge + reach, edge + reach + top, edge + reach), (reach, reach, reach + top, reach), source)


# The groove of a scroll bar, or its grabber, 2 px inside of it
def draw_scroll(client, design, component, path, base, source):
    layer = design.layer(component, path)
    width = 12
    height = width + 4
    drawing = Drawing()
    if path.endswith("grabber"):
        drawing.layer(layer, 2, 2, width - 4, height - 4)
    else:
        drawing.layer(design.layer(component, "track" if path == "." else path + "/track"), 1, 1, width - 2, height - 2)
        drawing.layer(layer, 0, 0, width, height)
    content = (2, 2, 2, 2) if path.endswith("grabber") else (None, None, 0, 0)
    put_both(client, base, drawing, width, height, (width // 2,) * 4, (0,) * 4, source, content)


# ---------------------------------------------------------------- the map

def read_map():
    rules, ignored, components = [], [], []
    with open(MAP, encoding="utf-8") as f:
        for at, line in enumerate(f, 1):
            line = line.split("  //")[0].rstrip()
            if not line or line.startswith("//"):
                continue
            match = re.fullmatch(r"\[(.+)\]", line)
            if match:
                components = [one.strip() for one in match.group(1).split("|")]
                continue
            words = re.split(r"\s{2,}", line.strip())
            if len(words) < 2:
                raise Problem("map.txt:%d does not say what to do" % at)
            for component in components:
                if words[1] == "ignore":
                    ignored.append((component, words[0]))
                else:
                    kind, _, view = words[1].partition("@")
                    rules.append((component, words[0], kind, view or STORY, " ".join(words[2:]).split(), at))
    return rules, ignored


def apply_rule(client, design, component, path, kind, places):
    source = "%s, %s" % (component, path) if path != "." else component
    kind, _, state = kind.partition(":")
    if component == "token":
        # A token on its own, for what is in no component
        source = path
        value = design.token(path)
        is_font = isinstance(value, dict)
        layer = Layer(design, {"font": path} if is_font else {"fill": path, "stroke": path, "width": path}, None)
    elif kind in ("box", "frame"):
        if kind == "frame":
            usual = design.layer(component.rpartition("/")[0] + "/Default", path)
            if any(usual.raw.get(key) != design.layer(component, path).raw.get(key) for key in ("fill", "shadow")):
                client.note("%s has not the fill or the shadow of Default: Godot keeps the one of Default, under the edge of the focus" % source)
        return [draw_button(client, design, component, path, place, source, kind == "box") for place in places]
    elif kind == "window":
        return [draw_window(client, design, component, path, place, source) for place in places]
    elif kind == "scroll":
        return [draw_scroll(client, design, component, path, place, source) for place in places]
    else:
        layer = design.layer(component, path)

    for place in places:
        if kind == "fill":
            client.put_color(place, layer.fill(), source)
        elif kind == "stroke":
            if ".svg#" in place:
                client.put_svg(*place.split("#"), {"stroke": layer.stroke()}, source)
            else:
                client.put_color(place, layer.stroke(), source)
        elif kind == "width":
            # A number after the width scales it, for an SVG drawn at another size
            if ".svg#" in place:
                client.put_svg(*place.split("#"), {"stroke-width": round(layer.width() * float(state or 1), 5)}, source)
            else:
                client.put_constant(*place.split("#"), layer.width(), source)
        elif kind == "radius":
            client.put_constant(*place.split("#"), layer.radius(), source)
        elif kind == "alpha":
            # The colour of the text, as transparent as the layer
            resource, start, name, where = client.find(place)
            text = resource.get(start, name) or resource.get(start, "theme_override_colors/font_color")
            if not text:
                raise Problem("%s has no colour to make transparent" % place)
            client.write_color(resource, start, name, where, read_color(text)[:3] + (round(layer.fill()[3], 3),), source)
        elif kind == "size":
            put_size(client, place, layer, source)
        elif kind == "text":
            name = "font_%s_color" % state if state else "font_color"
            client.put_color("%s:theme_override_colors/%s" % (place, name), layer.fill(), source)
            put_size(client, place + ":theme_override_font_sizes/font_size", layer, source)
        elif kind == "outline":
            client.put_color(place + ":theme_override_colors/font_outline_color", layer.stroke(), source)
            resource, start, name, where = client.find(place + ":theme_override_constants/outline_size")
            client.write_number(resource, start, name, where, layer.width(), source, 0)
        elif kind == "shape":
            look = {"fill": layer.fill(), "stroke": layer.stroke()}
            if layer.width():
                look["stroke-width"] = layer.width()
            if layer.radius():
                look["rx"] = layer.radius()
            client.put_svg(*place.split("#"), look, source)
        elif kind == "style":
            found = client.find(place, "#" in place)
            if not found:
                raise Problem("%s is not a style" % place)
            resource, start, _, where = found
            client.write_color(resource, start, "bg_color", where + ".bg_color", layer.fill(), source)
            for side in ("left", "top", "right", "bottom"):
                client.write_number(resource, start, "border_width_" + side, where + ".border_width_" + side, layer.width(), source, 0)
            if layer.width():
                client.write_color(resource, start, "border_color", where + ".border_color", layer.stroke(), source)
            for corner in ("top_left", "top_right", "bottom_right", "bottom_left"):
                client.write_number(resource, start, "corner_radius_" + corner, where + ".corner_radius_" + corner, layer.radius(), source, 0)
        else:
            raise Problem("map.txt does not know «%s»" % kind)


# Godot 4 keeps the size of a text on its node, and a node with no size of
# its own has the one of the theme. A font of the tournament (a resource with
# no size) gives the size to every node of a scene that uses it
def put_size(client, place, layer, source):
    path, _, rest = place.partition("#")
    if path.endswith(".gd"):
        return client.put_constant(path, rest, layer.font_size(), source)
    if not rest:
        users = font_users(client, path)
        if not users:
            client.note("%s: no node uses %s" % (source, path))
        for user in users:
            put_size(client, user, layer, source)
        return
    theme = client.text(THEME)
    usual = number(theme.get(theme.section(r"^\[resource\]$"), "default_font_size") or 16)
    resource, start, name, where = client.find(place)
    client.write_number(resource, start, name, where, layer.font_size(), source, usual)
    check_family(client, resource, start, name.replace("font_sizes/", "fonts/").replace("_size", ""), layer, source, where)


# The nodes of the scenes of the client whose font is that resource
def font_users(client, font):
    users = []
    for folder, _, files in sorted(os.walk(CLIENT)):
        if os.sep + "." in folder:
            continue
        for file in sorted(files):
            if not file.endswith(".tscn"):
                continue
            path = os.path.relpath(os.path.join(folder, file), CLIENT)
            scene = client.text(path)
            for ext in re.finditer(r'^\[ext_resource type="[^"]*"(?: uid="[^"]*")? path="res://%s" id="([^"]+)"\]$' % re.escape(font), scene.text, re.M):
                for node in re.finditer(r'^\[node name="([^"]*)"([^\]]*)\]$', scene.text, re.M):
                    body = scene.text[node.end():scene.end(node.end())]
                    match = re.search(r'^theme_override_fonts/(\w+) = ExtResource\("%s"\)$' % re.escape(ext.group(1)), body, re.M)
                    if match:
                        parent = re.search(r' parent="([^"]*)"', node.group(2))
                        where = node.group(1) if parent and parent.group(1) == "." else parent and parent.group(1) + "/" + node.group(1)
                        if not parent:
                            client.note("%s: the root of %s uses %s, and its size is not followed" % (font, path, font))
                            continue
                        users.append("%s#%s:theme_override_font_sizes/%s_size" % (path, where, match.group(1)))
    return users


# The letters of the node, or of the theme, in the family of Penpot
def check_family(client, resource, start, name, layer, source, where):
    value = resource.get(start, name)
    if not value:
        resource = client.text(THEME)
        start = resource.section(r"^\[resource\]$")
        value = resource.get(start, "default_font")
    found = client.follow(resource, value, resource.path)
    if found:
        other, at, _, _ = found
        value = other.get(at, "base_font") or value
        resource = other
    match = re.match(r'ExtResource\("([^"]+)"\)', value or "")
    if match and layer.font_family().replace(" ", "") not in ext_path(resource, match.group(1)):
        client.note("%s is in %s in Penpot: the font of %s has to be changed by hand" % (source, layer.font_family(), where))


def sync(check):
    with open(DESIGN, encoding="utf-8") as f:
        data = json.load(f)
    rules, ignored = read_map()
    designs = {view: Design(data, view) for view in (STORY, HIGH_CONTRAST)}
    client = Client()
    taken = {}

    for component, path, kind, view, places, at in rules:
        try:
            apply_rule(client, designs[view], component, path, kind, places)
        except Problem as problem:
            client.note("map.txt:%d: %s" % (at, problem))
        base = kind.partition(":")[0]
        taken.setdefault((component, path), {}).setdefault(view, set()).update(TAKES.get(base, set()))
        if base == "window":
            taken.setdefault((component, "title-bar"), {}).setdefault(view, set()).update(TAKES[base])
        if base == "scroll" and not path.endswith("grabber"):
            taken.setdefault((component, "track" if path == "." else path + "/track"), {}).setdefault(view, set()).update(TAKES[base])

    for component, layers in data["components"].items():
        for path, raw in layers.items():
            if any(component.startswith(one.rstrip("*")) if one.endswith("*") else component == one for one, layer in ignored if layer in ("*", path)):
                continue
            views = taken.get((component, path))
            missing = [key for key in PROPERTIES if key in raw and key not in (views or {}).get(STORY, set())]
            where = "%s, %s" % (component, path) if path != "." else component
            if missing:
                client.note("%s: no place in Godot for its %s" % (where, " and ".join(missing)))
            if views and HIGH_CONTRAST not in views:
                story, high_contrast = (Layer(designs[view], raw, None) for view in (STORY, HIGH_CONTRAST))
                if any(story.value(key) != high_contrast.value(key) for key in raw):
                    client.note("%s changes with the view, and Godot only has the one of the story" % where)

    for path, key, copy, main in data["overrides"]:
        if any(path == one or (one.endswith("*") and path.startswith(one[:-1])) for component, one in ignored if component == "screens"):
            continue
        client.note("«%s» has its own %s on the screen, %s instead of %s: change the component for Godot to see it" % (path, key, copy, main))

    for line in client.changes:
        print("*", line)
    print("%d changes%s" % (len(client.changes), " to make" if check else ""))
    if client.notes:
        print("\nNot followed:")
        for line in client.notes:
            print("-", line)
    if not check:
        client.save()
    return 1 if check and client.changes else 0


# ---------------------------------------------------------------- reading

def flat(data):
    found = {}
    for name, token_set in data["sets"].items():
        for token, value in token_set["tokens"].items():
            found["token %s (%s)" % (token, name)] = value
    for component, layers in data["components"].items():
        for path, look in layers.items():
            for key, value in look.items():
                found["%s, %s, %s" % (component, path, key)] = value
    for component, size in data["sizes"].items():
        found["%s, size and padding" % component] = size
    return found


def read(path):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    data = data.get("result", data)
    if data.get("design") != "Cirya DS":
        raise Problem("%s is not what export.js returns" % path)
    before = {}
    if os.path.exists(DESIGN):
        with open(DESIGN, encoding="utf-8") as f:
            before = flat(json.load(f))
    after = flat(data)
    changed = 0
    for key in list(before) + [key for key in after if key not in before]:
        if before and before.get(key) != after.get(key):
            print("* %s: %s -> %s" % (key, json.dumps(before.get(key), ensure_ascii=False), json.dumps(after.get(key), ensure_ascii=False)))
            changed += 1
            if key.endswith("size and padding") and "Dialog/" not in key:
                print("  the sizes of the layout are not brought to Godot: they are in the scenes")
    print("%d changes in Penpot" % changed if before else "First reading")
    with open(DESIGN, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1, sort_keys=True)
        f.write("\n")


if __name__ == "__main__":
    try:
        if len(sys.argv) == 3 and sys.argv[1] == "read":
            read(sys.argv[2])
        elif sys.argv[1:] in ([], ["--check"]):
            sys.exit(sync(bool(sys.argv[1:])))
        else:
            sys.exit(__doc__)
    except Problem as problem:
        sys.exit(str(problem))
