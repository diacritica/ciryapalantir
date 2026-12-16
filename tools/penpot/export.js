// Reads the look of the components of Cirya DS, in Penpot, for sync.py. It
// runs in execute_code of the MCP server of Penpot with the file open, and
// changes nothing. A layer gives the token of each property, or the plain
// value when it has none; "overrides" are the copies in the screens that do
// not look as their component, which sync.py does not follow.
const round = v => Math.round(v * 1000) / 1000;
const paint = (color, opacity, gradient) => gradient
  ? {gradient: gradient.stops.map(s => [s.color.toLowerCase(), round(s.opacity ?? 1), round(s.offset)]),
     from: [round(gradient.startX), round(gradient.startY)], to: [round(gradient.endX), round(gradient.endY)]}
  : color.toLowerCase() + (opacity == null || opacity == 1 ? "" : "/" + round(opacity));
const look = s => {
  const t = s.tokens || {}, o = {};
  const fills = Array.isArray(s.fills) ? s.fills.filter(f => !f.fillImage) : [];
  if (fills.length) o.fill = (fills.length == 1 && t.fill) || paint(fills[0].fillColor, fills[0].fillOpacity, fills[0].fillColorGradient);
  const stroke = (s.strokes || [])[0];
  if (stroke) {
    o.stroke = t.strokeColor || paint(stroke.strokeColor, stroke.strokeOpacity, stroke.strokeColorGradient);
    o.width = t.strokeWidth || round(stroke.strokeWidth);
  }
  const radius = t.borderRadiusTopLeft || round(s.borderRadius || 0);
  if (radius) o.radius = radius;
  if (s.type == "text") o.font = t.typography || {family: s.fontFamily, size: s.fontSize};
  const shadow = (s.shadows || [])[0];
  if (shadow) o.shadow = t.shadow || {x: shadow.offsetX, y: shadow.offsetY, blur: shadow.blur, spread: shadow.spread, color: paint(shadow.color.color, shadow.color.opacity)};
  if (s.hidden) o.hidden = true;
  return o;
};
const library = penpot.library.local, result = {design: "Cirya DS", sets: {}, components: {}, sizes: {}, overrides: []};
for (const set of library.tokens.sets) {
  result.sets[set.name] = {active: set.active, tokens: Object.fromEntries(set.tokens.map(t => [t.name, t.value]))};
}
for (const component of library.components) {
  for (const one of component.isVariant() ? component.variants.variantComponents() : [component]) {
    const main = one.mainInstance();
    const name = [component.name, Object.values(one.variantProps || {}).join("/")].join(" ").trim();
    if (!main || result.components[name]) continue;
    const layers = result.components[name] = {};
    const walk = (s, path, depth) => {
      const o = look(s);
      if (Object.keys(o).length) layers[path || "."] = o;
      if (depth < 5) for (const child of s.children || []) walk(child, path ? path + "/" + child.name : child.name, depth + 1);
    };
    walk(main, "", 0);
    const flex = main.flex;
    result.sizes[name] = [main.width, main.height, ...(flex ? [flex.topPadding, flex.rightPadding, flex.bottomPadding, flex.leftPadding] : [])].map(round);
  }
}
const compare = (s, path) => {
  const reference = s.componentRefShape && s.componentRefShape();
  if (reference) {
    const copy = look(s), main = look(reference);
    for (const key of new Set([...Object.keys(copy), ...Object.keys(main)])) {
      if (JSON.stringify(copy[key]) != JSON.stringify(main[key])) result.overrides.push([path, key, copy[key] ?? null, main[key] ?? null]);
    }
  }
  for (const child of s.children || []) compare(child, path + "/" + child.name);
};
for (const screen of penpotUtils.getPageByName("Pantallas").root.children) compare(screen, screen.name);
return result;
