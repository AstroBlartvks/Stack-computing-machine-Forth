"use strict";
const builtins = require("./builtins.json");
function typeName(s, lookup) {
  return /^(cell|byte|half|word|bool|waddr|(?:stack)?ptr<.+>)$/u.test(s) ||
    ["type", "struct"].includes(lookup?.(s)?.kind);
}
function signature(text, lookup) {
  const typed = /\{:\s*(.*?)\s*--\s*(.*?)\s*:\}/su.exec(text || "");
  if (typed) {
    const split = (s) => s.split(/\s+/u).filter(Boolean);
    const args = split(typed[1]);
    const named = !args.every(x => typeName(x, lookup));
    return { typed: true, named, types: named ? args.filter((_, i) => !(i % 2)) : args, input: named ? args.filter((_, i) => i % 2) : args, output: split(typed[2]) };
  }
  const m = /\(\s*([^()]*)--([^()]*)\)/u.exec(text || "");
  if (!m) return;
  const names = (s) => s.split(/[\s,]+/u).filter(Boolean);
  return { input: names(m[1]), output: names(m[2]) };
}
function resolve(file, modules, name, pos) {
  if (file.words.has(name)) return file.words.get(name);
  const dot = name.indexOf(".");
  if (dot > 0) return modules.get(name.slice(0, dot))?.words.get(name.slice(dot + 1));
  const candidates = new Set(
    file.namespaces
      .filter((n) => n.offset < pos)
      .map((n) => modules.get(n.name)?.words.get(name))
      .filter(Boolean),
  );
  if (candidates.size === 1) return [...candidates][0];
}
const binary = new Set("+ - * / mod = <> < > <= >= and or << >> |>>".split(" "));
const unary = new Set("negate invert 0= 1+ 1- 2* cell+ char+".split(" "));
const literal = /^[+-]?(?:\d[\d_]*|0x[\da-f_]+|0b[01_]+|0o[0-7_]+)$/i;
const { node, txt, expr, applyLabels } = require("./expressions");
const clone = (s) => s && { d: s.d.slice(), r: s.r.slice(), unknown: s.unknown };
const display = (s) => s && { d: s.d.map(txt), r: s.r.map(txt), unknown: s.unknown };
// Anchors are scoped to a definition. Comments, spacing and line numbers do
// not participate. An edit before the operation invalidates stale names.
const { createHash } = require("node:crypto");
const hash = (text) => createHash("sha256").update(text).digest("hex").slice(0, 24);
const loops = require("./loops");
function analyzeStack(file, modules, types, names = {}) {
  const plans = new Map();
  const raw = pass(file, modules, types, {}, undefined, plans);
  if (!plans.size && !Object.keys(names).length) return raw;
  return pass(file, modules, types, names, plans, null);
}
function pass(file, modules, types, names, plans, outputPlans) {
  let symbols = new Set();
  const t = file.tokens,
    records = new Map(),
    lines = new Map();
  let locals, inferred, active;
  const outputs = new Map(), bindings = new Map();
  const lookup = (s) => types.root.lookup(s, definition);
  const fn = (s) => s && signature(lookup(s)?.fn, lookup);
  function reference(token) {
    const local = types.root.lookup(token.value, token.start);
    const field = types.access.get(token.start)?.item || local;
    return { ...node(token.value), callback: bindings.get(local) || fn(local?.ptr),
      readFn: signature(field?.type?.fn, lookup) };
  }
  let state, word, hasBody, decl, ctrl, alias, failed, anchor, definition;
  const steps = [],
    perLine = new Map(),
    occurrences = new Map();
  const warn = (message) => {
    throw new Error(message);
  };
  function take(count) {
    if (count > state.d.length) warn("Нужно " + count + " знач., на стеке " + state.d.length);
    return state.d.splice(state.d.length - count, count);
  }
  function push(...args) {
    state.d.push(...args.map(node));
  }
  function apply(effect) {
    const input = take(effect.input.length);
    for (const name of effect.output) {
      const ix = effect.input.indexOf(name);
      push(effect.typed ? { ...node(name), callback: fn(name) } : ix < 0 ? name : input[ix]);
    }
  }
  function join(a, b) {
    if (!a || !b) return a || b;
    if (a.d.length !== b.d.length || a.r.length !== b.r.length) warn("Разная глубина стека в ветках");
    const combine = (x, y) => x.map((v, i) => (v.text === y[i].text ? v : expr(v, "|", y[i])));
    return { d: combine(a.d, b.d), r: combine(a.r, b.r), unknown: a.unknown || b.unknown };
  }
  function top(expected) {
    const c = ctrl.at(-1);
    if (c?.kind !== expected) warn("Ожидается " + expected);
    return c;
  }
  function result() {
    if (!state) return;
    if (active?.ignoreSignature && !active.inferOutputs) return;
    if (state.r.length) warn("На стеке возвратов остались значения");
    if (active?.inferOutputs) {
      inferred.add(state.d.length);
      return;
    }
    if (decl && state.d.length !== decl.output.length)
      warn("По сигнатуре ожидается " + decl.output.length + ", осталось " + state.d.length);
  }
  for (let i = 0; i < t.length; i++) {
    const token = t[i],
      raw = token.value,
      op = raw.toLowerCase(),
      first = i;
    if (raw === ":") {
      definition = token.start;
      word = t[++i]?.value;
      if (!word) break;
      active = t[i].definition;
      inferred = new Set();
      hasBody = false;
      decl = signature(t[i + 1]?.value, lookup);
      symbols = new Set([...(decl?.input || []), ...(decl?.output || [])]);
      const ordinal = occurrences.get(word) || 0;
      occurrences.set(word, ordinal + 1);
      anchor = hash(JSON.stringify([word, ordinal, decl]));
      ctrl = [];
      alias = null;
      failed = false;
      locals = new Set(decl?.named ? decl.input : []);
      if (decl?.typed) i++;
      state = { d: decl?.named ? [] : decl?.input.map(x => decl.typed ? { ...node(x), callback: fn(x) } : node(x)) || [], r: [], unknown: !decl };
      continue;
    }
    if (!word || /^[\\(]/.test(raw)) continue;
    if (failed) {
      if (op === ";") word = null;
      continue;
    }
    if (op !== ";") hasBody = true;
    const before = display(state);
    let effect, call;
    if (["begin", "if", "exit", "halt", "mret", "again", "until"].includes(op))
      for (const frame of ctrl) if (frame.kind === "begin") frame.complex = true;
    let note = "",
      terminal = false,
      loopFrame = undefined;
    try {
      if (op === ";") {
        if (ctrl.length) warn("Незакрытый блок " + ctrl.at(-1).kind);
        if (hasBody || decl?.typed || active?.inferOutputs) result();
        if (active?.inferOutputs && inferred.size === 1)
          outputs.set(active, Array.from({ length: [...inferred][0] }, (_, j) => "out" + j));
      } else if (op === "if") {
        if (state) take(1);
        ctrl.push({ kind: "if", base: clone(state), locals: new Set(locals) });
      } else if (op === "else") {
        const c = top("if");
        if (c.otherwise) warn("Второй else для одного if");
        locals = new Set(c.locals);
        c.yes = state;
        c.otherwise = true;
        state = clone(c.base);
      } else if (op === "then") {
        const c = top("if");
        ctrl.pop();
        locals = c.locals;
        state = join(c.otherwise ? c.yes : c.base, state);
      } else if (op === "begin") {
        const c = { kind: "begin", locals: new Set(locals), start: token.start, firstStep: steps.length };
        loops.enter(c, state, plans, symbols);
        c.base = clone(state);
        ctrl.push(c);
      } else if (op === "while") {
        if ("done" in top("begin")) warn("Повторный while");
        if (state) top("begin").test = take(1)[0];
        top("begin").done = clone(state);
      } else if (["repeat", "until", "again"].includes(op)) {
        const c = top("begin");
        if (op === "repeat" && !("done" in c)) warn("Перед repeat нужен while");
        if (op !== "repeat" && "done" in c) warn("После while нужен repeat");
        ctrl.pop();
        if (op === "until" && state) c.test = take(1)[0];
        if (
          c.base &&
          state &&
          (state.d.length !== c.base.d.length || state.r.length !== c.base.r.length)
        )
          warn("Цикл меняет глубину стека");
        if (!plans) loops.discover(c, state, outputPlans);
        else if (plans.has(c.start)) {
          const plan = plans.get(c.start);
          plan.info = loops.summarize(c, state, op);
          if (op === "repeat" && c.estimate)
            require("./trace").build(c, plan.info, steps.slice(c.firstStep));
        }
        locals = c.locals;
        loopFrame = c;
        if (op === "repeat") state = c.done;
        if (!plans) loops.leave(c, state);
        if (op === "again") terminal = true;
      } else if (!state) continue;
      else if (["exit", "halt", "mret"].includes(op)) {
        if (op === "exit") result();
        terminal = true;
      } else if (file.modern && op === "let") {
        if (!t[i+1] || t[i+1].value === ";") warn("После let нужно имя");
        const [v] = take(1);
        locals.add(t[++i].value);
        const binding = types.root.lookup(t[i].value, t[i].end);
        if (binding) bindings.set(binding, v.callback);
      } else if (file.modern && op === "local") {
        if (!t[i+2] || t[i+2].value === ";") warn("Ожидается local Тип имя");
        i += 2;
        locals.add(t[i].value.split("[")[0]);
      } else if (file.modern && op === "as") {
        const callback = fn(t[++i]?.value);
        if (callback) state.d.push({ ...take(1)[0], callback });
      } else if (file.modern && op.startsWith(".b'")) {
      } else if (file.modern && /^s?load(8|16)$/.test(op) && !resolve(file, modules, raw, token.start)) {
        push(expr(op + "(", take(1)[0], ")"));
      } else if (file.modern && /^s?store(8|16)$/.test(op) && !resolve(file, modules, raw, token.start)) {
        take(2);
      } else if (file.modern && ["sp@", "lsp@", "sload"].includes(op)) {
        push(raw);
      } else if (file.modern && ["sp!", "sstore"].includes(op)) {
        take(1);
      } else if (file.modern && locals.has(raw.split(/[.\[]/u)[0])) {
        if (raw.includes("[]")) take(1);
        push(reference(token));
      } else if (op === "ecall") {
        const comment = require("./annotations").adjacent(file, i);
        const custom = signature(comment);
        apply(custom || signature(builtins.ecall[0]));
      } else if (op === "assign") {
        if (!t[i + 2] || t[i + 1]?.value === ";" || t[i + 2].value === ";")
          warn("Ожидается assign Тип имя");
        alias = { name: t[i + 2].value, value: take(1)[0] };
        i += 2;
      } else if (["'", "[char]"].includes(op)) {
        if (!t[i + 1] || t[i + 1].value === ";") warn("Ожидается аргумент");
        const name = t[++i].value;
        const def = op === "'" && resolve(file, modules, name, token.start);
        push({ ...node(raw + " " + name), callback: def?.ignoreSignature || def?.inferOutputs ? undefined : signature(def?.signature, lookup) });
      } else if (["csr@", "csr!"].includes(t[i + 1]?.value.toLowerCase())) {
        if (t[++i].value.toLowerCase() === "csr@") push(raw);
        else take(1);
      } else if (literal.test(raw)) push(raw);
      else if (op.startsWith('s"')) push("str");
      else if (op.startsWith('."') || ["cr", "nop", "chars", "cells"].includes(op)) {
      } else if (op === "dup") {
        const [a] = take(1);
        push(a, a);
      } else if (op === "drop" || op === "2drop") take(op === "drop" ? 1 : 2);
      else if (["over", "swap", "2dup", "nip"].includes(op)) {
        const [a, b] = take(2);
        push(...{ over: [a, b, a], swap: [b, a], "2dup": [a, b, a, b], nip: [b] }[op]);
      } else if (op === "rot") {
        const [a, b, c] = take(3);
        push(b, c, a);
      } else if (op === ">r") state.r.push(take(1)[0]);
      else if (op === "r>" || op === "r@") {
        if (!state.r.length) warn("Стек возвратов пуст");
        push(op === "r>" ? state.r.pop() : state.r.at(-1));
      } else if (binary.has(op)) {
        const [a, b] = take(2);
        push(expr("(", a, " " + op + " ", b, ")"));
      } else if (unary.has(op)) {
        const [a] = take(1);
        push(expr(op + "(", a, ")"));
      } else if (["@", "cell@", "c@", "w@"].includes(op)) {
        const [a] = take(1);
        effect = { op, addr: a };
        push({ ...expr(op + "(", a, ")"), read: op, callback: a.readFn });
      } else if (["!", "cell!", "c!", "w!", "+!", "-!", "c+!", "c-!"].includes(op)) {
        const [value, addr] = take(2);
        effect = { op, addr, value };
      } else if (op === "key") push("key");
      else if (alias?.name === raw) push(alias.value);
      else if (types.access.has(token.start)) {
        const access = types.access.get(token.start);
        if (file.modern && raw.includes("[]")) take(1);
        if (access.indirect) push(expr(take(1)[0], "." + raw.split(".").slice(access.steps.length === raw.split(".").length ? 1 : 2).join(".")));
        else push(reference(token));
      } else {
        const def = resolve(file, modules, raw, token.start);
        if (def && !def.signature.startsWith(": ")) push(raw);
        else {
          let eff = signature(def ? def.signature : builtins[op]?.[0], lookup);
          if (!def && op === "execute") {
            const comment = signature(require("./annotations").adjacent(file, i));
            if (comment?.input.at(-1) === "xt") comment.input.pop();
            eff = state.d.at(-1)?.callback || comment;
            if (!eff) warn("Эффект execute зависит от вызова. Укажи execute ( вход -- выход )");
            call = eff;
            take(1);
          }
          if (!eff) warn("Нет сигнатуры для " + raw);
          if (def?.terminal) terminal = true;
          if (def?.inferOutputs) {
            if (!outputs.has(def)) warn("Неизвестны выходы " + raw);
            eff.output = outputs.get(def);
          }
          apply(eff);
        }
      }
      const label = /^\(\s*as\s+([\w.]+)\s*\)$/u.exec(require("./annotations").adjacent(file, i));
      if (label && state?.d.length && !terminal) {
        const source = state.d.at(-1);
        state.d[state.d.length - 1] = { ...node(label[1]), alias: label[1], source };
      }
      if (state && (state.d.length > 256 || state.r.length > 256)) warn("Превышена глубина стека 256");
    } catch (e) {
      note = before?.unknown && !decl ? "Нужна сигнатура ( … -- … )" : e.message;
      failed = true;
    }
    const operation = t
      .slice(first, i + 1)
      .map((tok) => tok.value)
      .join(" ");
    anchor = hash(anchor + " " + operation);
    const replacements =
      !failed && state && !terminal && op !== ";" ? applyLabels(state, names[anchor]) : [];
    const enclosing = loopFrame || [...ctrl].reverse().find((x) => x.kind === "begin");
    const rec = {
      loopStart: enclosing?.start,
      effect, call,
      before,
      after: failed ? null : display(state),
      nodes: failed ? null : clone(state),
      note,
      word,
      token,
      end: t[i].end,
      terminal,
      anchor,
      operation,
      definition,
      replacements,
    };
    if (op === ";" && !note) {
      word = null;
      continue;
    }
    for (let j = first; j <= i; j++) records.set(t[j].start, rec);
    const line = file.document.positionAt(rec.end).line;
    if (rec.before || rec.after || note) {
      lines.set(line, rec);
      steps.push(rec);
      if (!perLine.has(line)) perLine.set(line, []);
      perLine.get(line).push(rec);
    }
    if (terminal) state = null;
    if (op === ";") word = null;
  }
  if (plans)
    for (const step of steps) if (step.loopStart != null) step.loop = plans.get(step.loopStart)?.info;
  return { records, lines, steps, perLine };
}
function format(s, showR = true, max = Infinity) {
  if (!s) return "—";
  const list = (a) => (a.length > max ? "… " : "") + a.slice(-max).join("  ");
  const d = (s.unknown ? "… " : "") + list(s.d);
  return "[ " + (d.trim() || "∅") + " ]" + (showR && s.r.length ? "  R[ " + list(s.r) + " ]" : "");
}
module.exports = { analyzeStack, format, signature };
