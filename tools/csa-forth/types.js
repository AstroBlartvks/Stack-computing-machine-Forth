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
        from === record && locals.slice().reverse().find((l) => l.name === key && l.start <= pos && pos < l.stop);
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
    const scopes = [[]];
    function close(pos) {
      for (const local of scopes.at(-1)) local.stop = pos;
      scopes.at(-1).length = 0;
    }
    function declare(token, label, type, ptr) {
      const item = def(token, "variable", type, label, "Локальное имя FORTH2.");
      Object.assign(item, { start: token.start, stop: Infinity, ptr });
      locals.push(item);
      scopes.at(-1).push(item);
      tag(token, "variable", item, true);
    }
    function ptrType(s, pos) {
      const m = /^(?:stack)?ptr<([^<>]+)>$/.exec(s);
      return m && lookup(m[1], pos);
    }
    let word = false,
      bound;
    for (let i = 0; i < t.length; i++) {
      const tok = t[i],
        v = tok.value,
        n = t[i + 1];
      if (v === ":" || v === ";") {
        while (scopes.length > 1) { close(tok.start); scopes.pop(); }
        close(tok.start);
        if (bound) bound.stop = tok.start;
        bound = undefined;
        word = v === ":";
        if (word) i++;
        continue;
      }
      if (f.modern && word) {
        if (v === "if" || v === "begin") scopes.push([]);
        if (["else", "then", "again", "repeat", "until"].includes(v) && scopes.length > 1) {
          close(tok.start);
          if (v !== "else") scopes.pop();
        }
        if (v.startsWith("{:")) {
          if (!require("./stack").signature(v, s => lookup(s, tok.start))?.named) continue;
          const parts = [...v.matchAll(/\S+/gu)];
          for (let j = 1; j + 1 < parts.length && parts[j][0] !== "--"; j += 2) {
            const type = parts[j][0], name = parts[j + 1];
            if (name[0] === "--" || name[0] === ":}") break;
            const start = tok.start + name.index;
            declare({ value: name[0], start, end: start + name[0].length },
              type + " " + name[0], ptrType(type, start), type);
          }
          continue;
        }
        if (v === "local" && n && id(clean(t[i+2]?.value || ""))) {
          const name = t[i+2];
          declare(name, "local " + n.value + " " + name.value, lookup(n.value, tok.start), "stackptr<" + n.value + ">");
          i += 2;
          continue;
        }
        if (v === "let" && n && id(n.value)) {
          const prev = lookup(t[i-1].value, tok.start);
          const type = t[i-2]?.value === "as" ? t[i-1].value : prev?.ptr;
          declare(n, "let " + n.value, type && ptrType(type, tok.start), type);
          i++;
          continue;
        }
      }
      if (f.modern && !word && v === "typedef" && n && t[i+2]) {
        const fn = n.value === "fn" && t[i+2].value.startsWith("{:") && t[i+3];
        const name = fn || t[i+2];
        const alias = def(name, "type", lookup(n.value, n.start), "typedef " + n.value + " " + name.value, "Тип FORTH2.");
        if (fn) {
          alias.fn = t[i+2].value;
          alias.signature = "typedef fn " + alias.fn + " " + alias.name;
          i++;
        }
        types.set(alias.name, alias);
        tag(name, "type", alias, true);
        i += 2;
        continue;
      }
      if (!word && v === "struct" && n) {
        const type = def(n, "struct", null, "struct " + n.value, "Тип структуры.");
        if (f.modern) type.description = require("./documentation").lines(f.tokens, f.tokens.indexOf(n)).join("\n") || type.description;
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
          if (f.modern) field.description = require("./documentation").lines(f.tokens, f.tokens.indexOf(b)).join("\n") || field.description;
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
          "Локальная ссылка на " + n.value + ". Указатель сохранён на R. Второй или вложенный assign запрещён.",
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
        if (type?.kind === "struct" || primitives.has(v) || (f.modern && (type?.kind === "type" || /^(?:(?:stack)?ptr<.+>|bool|waddr)$/.test(v)))) {
          const obj = def(n, "variable", type, v + " " + n.value, "Экземпляр типа " + v + ".");
          if (f.modern) obj.ptr = "ptr<" + v + ">";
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

