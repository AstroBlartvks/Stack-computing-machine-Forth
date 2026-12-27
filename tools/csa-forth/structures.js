"use strict";

// Recognize the compiler's statically declared types without confusing
// ordinary namespace-qualified words with structure members.
const primitiveTypes = new Map([
  ["byte", { name: "byte", fields: new Map() }],
  ["half", { name: "half", fields: new Map() }],
  ["cell", { name: "cell", fields: new Map() }],
]);
const properties = new Set(["size", "align", "count", "offset"]);
const identifier = /^[^\s.\[\]:";]+$/u;

function declarator(token) {
  if (!token) return;
  const match = /^([^\[\]]+)(?:\[([^\[\]]+)\])?$/u.exec(token.value);
  if (!match || !identifier.test(match[1])) return;
  return { name: match[1], index: match[2], token, start: token.start, length: match[1].length };
}

function analyze(tokens) {
  const types = new Map(primitiveTypes);
  const objects = new Map();
  const highlights = new Map();
  const refs = [];
  function mark(start, length, kind, declaration = false) {
    if (length > 0) highlights.set(start, { start, length, kind, declaration });
  }
  function markDecl(d, kind) {
    mark(d.start, d.length, kind, true);
    if (d.index && /^\d+$/.test(d.index)) mark(d.start + d.length + 1, d.index.length, "number");
  }
  const clean = tokens.filter((t) => !/^[\\(]/.test(t.value));
  let insideWord = false;
  for (let i = 0; i < clean.length; i++) {
    const t = clean[i];
    if (t.value === ":") {
      insideWord = true;
      i++;
      continue;
    }
    if (t.value === ";") {
      insideWord = false;
      continue;
    }
    if (insideWord) {
      refs.push(t);
      continue;
    }
    if (t.value === "struct") {
      const d = declarator(clean[i + 1]);
      if (!d || d.index !== undefined) continue;
      const type = { name: d.name, fields: new Map(), declaration: d };
      types.set(d.name, type);
      markDecl(d, "struct");
      i++;
      while (i + 1 < clean.length && clean[i + 1].value !== "endstruct") {
        const typeToken = clean[++i];
        const fieldType = types.get(typeToken.value);
        const field = declarator(clean[i + 1]);
        if (!fieldType || !field || ["struct", "endstruct"].includes(field.name)) break;
        i++;
        mark(
          typeToken.start,
          typeToken.value.length,
          primitiveTypes.has(typeToken.value) ? "type" : "struct",
        );
        markDecl(field, "property");
        type.fields.set(field.name, { ...field, type: fieldType });
      }
      if (clean[i + 1]?.value === "endstruct") i++;
      continue;
    }
    if (["#include", "usenamespace", "variable", "constant", "org"].includes(t.value)) {
      i++;
      continue;
    }
    if (["#define", "static_string"].includes(t.value)) {
      i += 2;
      continue;
    }
    if (types.has(t.value)) {
      const d = declarator(clean[i + 1]);
      if (d && !["halt", "endstruct", "struct"].includes(d.name)) {
        mark(t.start, t.value.length, primitiveTypes.has(t.value) ? "type" : "struct");
        markDecl(d, "variable");
        objects.set(d.name, { ...d, type: types.get(t.value) });
        i++;
        continue;
      }
    }
    refs.push(t);
  }

  // Only classify a dotted access as a member when its root is a known
  // object/type. Imported namespaces keep their original TextMate scope.
  for (const token of refs) {
    const parts = token.value.split(/\.(?![^\[\]]*\])/u);
    const first = declarator({ value: parts[0], start: token.start });
    if (!first) continue;
    const obj = objects.get(first.name);
    let type = obj?.type || types.get(first.name);
    if (!type) continue;
    if (!obj && parts.length === 1) continue;
    mark(first.start, first.length, obj ? "variable" : "struct");
    function indexMark(d) {
      if (d.index && /^(?:[0-9]+|0[xX][0-9a-fA-F]+)$/.test(d.index))
        mark(d.start + d.length + 1, d.index.length, "number");
    }
    indexMark(first);
    let start = token.start + parts[0].length + 1;
    for (let i = 1; i < parts.length; i++) {
      const d = declarator({ value: parts[i], start });
      if (!d) break;
      const field = type.fields.get(d.name);
      if (field) {
        mark(start, d.length, "property");
        indexMark(d);
        type = field.type;
      } else if (i === parts.length - 1 && properties.has(d.name)) {
        mark(start, d.length, "property");
      } else break;
      start += parts[i].length + 1;
    }
  }
  return [...highlights.values()].sort((a, b) => a.start - b.start);
}
module.exports = { analyze };
