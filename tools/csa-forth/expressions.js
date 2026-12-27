"use strict";
// Preserve the boundaries of individual operands, including equal-valued
// siblings. Never match by spelling or replace text in another cell.
function expr(...parts) {
  const text = parts.map((p) => (typeof p === "string" ? p : p.text)).join("");
  if (text.length > 65536)
    throw new Error("Слишком большое выражение. Назови промежуточный результат через Rename.");
  return { text, parts };
}
const node = (x) => (typeof x === "string" ? expr(x) : x);
const txt = (x) => x.text;
function at(root, path) {
  let n = root;
  if (path)
    for (const step of path.split(".")) {
      if (!/^\d+$/.test(step)) return;
      n = n?.parts[Number(step)];
      if (!n || typeof n === "string") return;
    }
  return n;
}
function replace(root, path, name) {
  if (!path) return { ...node(name), alias: name, source: root };
  const a = path.split("."),
    i = Number(a.shift()),
    parts = root.parts.slice();
  parts[i] = replace(parts[i], a.join("."), name);
  return expr(...parts);
}
// Selection offsets are UTF-16 offsets from the webview Range, not pixels.
function selected(root, start, end) {
  if (
    !root ||
    !Number.isInteger(start) ||
    !Number.isInteger(end) ||
    start < 0 ||
    end > root.text.length ||
    end <= start
  )
    return;
  while (start < end && /\s/u.test(root.text[start])) start++;
  while (start < end && /\s/u.test(root.text[end - 1])) end--;
  let n = root,
    offset = 0,
    path = "";
  while (n) {
    if (start === offset && end === offset + n.text.length) return path;
    if (
      n.parts[0] === "(" &&
      n.parts.at(-1) === ")" &&
      start === offset + 1 &&
      end === offset + n.text.length - 1
    )
      return path;
    let child;
    for (let i = 0; i < n.parts.length; i++) {
      const part = n.parts[i],
        size = typeof part === "string" ? part.length : part.text.length;
      if (typeof part !== "string" && start >= offset && end <= offset + size) {
        child = part;
        path = path ? path + "." + i : String(i);
        break;
      }
      offset += size;
    }
    n = child;
  }
}
function slot(bank, depth, path = "") {
  // D keys stay compatible with 0.4–0.6 workspaceState.
  return (bank === "r" ? "r" : "") + depth + (path ? ":" + path : "");
}
function applyLabels(state, entries) {
  const changes = [];
  // Apply inner aliases before ones that cover a whole expression.
  for (const [key, name] of Object.entries(entries || {}).sort(([a], [b]) => b.length - a.length)) {
    const match = /^(r?)(\d+)(?::(\d+(?:\.\d+)*))?$/.exec(key);
    if (!match || typeof name !== "string") continue;
    const bank = match[1] || "d",
      depth = Number(match[2]),
      path = match[3] || "";
    const i = state[bank].length - 1 - depth;
    const root = state[bank][i],
      part = at(root, path);
    if (!part) continue;
    changes.push({ bank, depth, path, name, expr: part.text });
    state[bank][i] = replace(root, path, name);
  }
  return changes;
}
module.exports = { node, txt, expr, at, selected, slot, applyLabels };
