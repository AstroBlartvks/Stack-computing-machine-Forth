"use strict";

// Separate declarative types from function-local aliases. Offsets are UTF-16.
const clean = (v) => v.replace(/\[.*$/, "");
const id = (s) => s && /^[^\s.:;"()[\]]+$/u.test(s);
function makeIndex(file, imports) {
  const memo = new Map(),
    marks = new Map(),
    refs = new Map();
  function build(f) {
    if (memo.has(f)) return memo.get(f);
    const types = new Map(),
      objects = new Map(),
      locals = [],
      ranges = [];
    const record = { types, objects, locals, ranges };
    memo.set(f, record);
    function lookup(name, pos) {
      let from = record,
        key = name;
      const dot = name.indexOf(".");
      if (dot > 0 && imports.has(name.slice(0, dot))) {
        from = build(imports.get(name.slice(0, dot)));
        key = name.slice(dot + 1);
      }
      const local =
        from === record && locals.find((l) => l.name === key && l.start <= pos && pos < l.stop);
      if (local) return local;
      const found = from.objects.get(key) || from.types.get(key);
      if (found || from !== record) return found;
      const others = new Set();
      for (const ns of f.namespaces) {
        if (pos < ns.offset || !imports.has(ns.name)) continue;
        const m = build(imports.get(ns.name));
        const item = m.objects.get(key) || m.types.get(key);
        if (item) others.add(item);
      }
      if (others.size === 1) return [...others][0];
    }
    record.lookup = lookup;
    const t = f.tokens.filter((x) => !/^[\\(]/.test(x.value));
    function tag(tok, kind, def, declaration = false) {
      if (f !== file || !tok) return;
      const start = tok.start,
        length = clean(tok.value).length;
      marks.set(start, { start, length, kind, declaration });
      if (def) refs.set(start, { start, length, def });
    }
    function def(token, kind, type, signature, description) {
      return { token, name: clean(token.value), kind, type, file: f, signature, description };
    }
    const primitives = new Set(["cell", "half", "byte"]);
    let word = false,
      bound;
    for (let i = 0; i < t.length; i++) {
      const tok = t[i],
        v = tok.value,
        n = t[i + 1];
      if (v === ":" || v === ";") {
        if (bound) bound.stop = tok.start;
        bound = undefined;
        word = v === ":";
        if (word) i++;
        continue;
      }
      if (!word && v === "struct" && n) {
        const type = def(n, "struct", null, "struct " + n.value, "Тип структуры.");
        type.fields = new Map();
        types.set(n.value, type);
        tag(n, "struct", type, true);
        i++;
        while (t[i + 1] && t[i + 1].value !== "endstruct" && t[i + 1].value !== ":" && t[i + 2]) {
          const a = t[i + 1],
            b = t[i + 2];
          if (!id(clean(b.value)) || b.value === "endstruct") break;
          const sub = lookup(a.value, a.start);
          const field = def(
            b,
            "property",
            sub,
            a.value + " " + b.value,
            "Поле " + type.name + "." + clean(b.value),
          );
          field.parent = type;
          type.fields.set(field.name, field);
          tag(a, primitives.has(a.value) ? "type" : "struct", sub);
          tag(b, "property", field, true);
          i += 2;
        }
        if (t[i + 1]?.value === "endstruct") i++;
        continue;
      }
      if (!word && ["#include", "usenamespace", "constant", "variable", "org"].includes(v)) {
        i++;
        continue;
      }
      if (!word && ["#define", "static_string"].includes(v)) {
        i += 2;
        continue;
      }
      if (word && v === "assign") {
        tag(tok, "keyword");
        if (!n || !/^[\w.\p{L}]+$/u.test(n.value)) continue;
        const type = lookup(n.value, n.start),
          name = t[i + 2];
        tag(n, "struct", type);
        if (!name || !id(name.value)) continue;
        bound = def(
          name,
          "variable",
          type,
          "assign " + n.value + " " + name.value,
          "Локальная ссылка на " + n.value + ". Указатель взят со стека.",
        );
        bound.start = name.start;
        bound.stop = Infinity;
        locals.push(bound);
        tag(name, "variable", bound, true);
        i += 2;
        continue;
      }
      if (!word && n && id(clean(n.value)) && !["halt", "endstruct", "struct"].includes(n.value)) {
        const type = lookup(v, tok.start);
        if (type?.kind === "struct" || primitives.has(v)) {
          const obj = def(n, "variable", type, v + " " + n.value, "Экземпляр типа " + v + ".");
          objects.set(obj.name, obj);
          tag(tok, primitives.has(v) ? "type" : "struct", type);
          tag(n, "variable", obj, true);
          i++;
          continue;
        }
      }
      ranges.push(tok);
    }
    return record;
  }
  const root = build(file);
  function path(value, pos) {
    const parts = value.split(/\.(?![^\[\]]*\])/u);
    let prefix = "",
      start = pos;
    if (parts.length > 1 && imports.has(parts[0]) && !root.lookup(clean(parts[0]), pos)) {
      prefix = parts.shift() + ".";
      start += prefix.length;
    }
    let item = root.lookup(prefix + clean(parts[0]), pos);
    if (!item) return;
    const indirect =
      item.kind === "struct" &&
      parts.length > 1 &&
      !["size", "offset", "align", "count"].includes(parts.at(-1));
    const steps = [];
    for (let i = 0; i < parts.length; i++) {
      const name = clean(parts[i]);
      if (i) {
        const fields = item.fields || item.type?.fields;
        if (fields?.has(name)) item = fields.get(name);
        else if (["size", "offset", "align", "count"].includes(name)) {
          item = {
            kind: "property",
            name,
            signature: value,
            description: "Свойство разметки структуры.",
          };
        } else return;
      }
      steps.push({ start, length: name.length, def: item });
      start += parts[i].length + 1;
    }
    return { steps, item, indirect };
  }
  const access = new Map();
  for (const tok of root.ranges) {
    const info = path(tok.value, tok.start);
    if (!info) continue;
    access.set(tok.start, info);
    for (const ref of info.steps) {
      refs.set(ref.start, ref);
      marks.set(ref.start, {
        start: ref.start,
        length: ref.length,
        kind: ref.def.kind,
        declaration: false,
      });
    }
  }
  function at(offset, token) {
    const info = access.get(token.start);
    return (
      info?.steps.find((s) => offset >= s.start && offset < s.start + s.length) ||
      refs.get(token.start) ||
      info?.steps.at(-1)
    )?.def;
  }
  function complete(prefix, pos) {
    const dot = prefix.lastIndexOf(".");
    if (dot >= 0) {
      const base = prefix.slice(0, dot);
      const obj = path(base, pos)?.item;
      const fields = obj?.fields || obj?.type?.fields;
      if (!fields) return [];
      return [...fields.values()].map((x) => [base + "." + x.name, x]);
    }
    return [
      ...root.types,
      ...root.objects,
      ...root.locals.filter((x) => x.start <= pos && pos < x.stop).map((x) => [x.name, x]),
    ];
  }
  return { marks, at, access, complete, refs, root };
}
module.exports = { makeIndex };
