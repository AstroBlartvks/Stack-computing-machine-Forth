"use strict";
const { node } = require("./expressions");

// First pass: track the back edge by identity. This also distinguishes the
// two literal zeros in e.g. "0 0 begin ...". No guesses based on token names.
const banks = ["d", "r"];
const integer = (x) => /^(?:\d+|0x[\da-f]+|0b[01]+)$/i.test(x.text) && x.parts.length === 1;
function delta(start, end) {
  const p = end.parts;
  if (p.length === 3 && p[1] === start && ["1+(", "1-(", "cell+(", "char+("].includes(p[0]))
    return { sign: p[0] === "1-(" ? "−" : "+", term: node("1") };
  if (p.length !== 5 || p[0] !== "(" || ![" + ", " - "].includes(p[2])) return;
  if (p[1] === start) return { sign: p[2] === " + " ? "+" : "−", term: p[3] };
  if (p[2] === " + " && p[3] === start) return { sign: "+", term: p[1] };
}
function has(root, test) {
  const seen = new Set(),
    todo = [root];
  while (todo.length) {
    const part = todo.pop();
    if (test(part)) return true;
    if (!seen.has(part)) {
      seen.add(part);
      for (const p of part.parts) if (typeof p !== "string") todo.push(p);
    }
  }
  return false;
}
function discover(c, state, plans) {
  if (!state || !c.base) return;
  const slots = [];
  const inputs = new Set([...c.base.d, ...c.base.r]);
  for (const bank of banks)
    c.base[bank].forEach((base, index) => {
      const value = state[bank][index];
      if (value === base) return;
      const change = delta(base, value);
      const kind = !change
        ? "variable"
        : integer(change.term) && !inputs.has(change.term)
          ? "counter"
          : "sum";
      slots.push({ bank, index, kind, base, change });
    });
  c.changed = new Set(slots.map((x) => c.base[x.bank][x.index]));
  plans.set(c.start, {
    slots: slots.map(({ bank, index, kind }) => ({ bank, index, kind })),
    estimate: require("./trace").estimate(c, slots),
  });
}
function leave(c, state) {
  if (!state || !c.original) return;
  const originals = new Map();
  for (const b of banks)
    c.base[b].forEach((value, i) => {
      if (!c.changed?.has(value)) originals.set(value, c.original[b][i]);
    });
  for (const b of banks) state[b] = state[b].map((n) => originals.get(n) || n);
}
function allocate(plan, used) {
  for (const x of plan.slots) {
    const choices =
      x.kind === "counter" ? ["i", "j", "p", "q"] : x.kind === "sum" ? ["S", "A", "B"] : ["u", "v", "w"];
    let name = choices.find((ch) => !used.has(ch));
    if (!name) {
      let i = 1;
      while (used.has(choices[0] + i)) i++;
      name = choices[0] + i;
    }
    used.add(name);
    x.symbol = name;
  }
}
// Keep TOS/RTOS order from the original stacks. All variants start each
// symbolic iteration with their own name, invariant slots keep their values.
function enter(c, state, plans, used) {
  if (!state) return;
  const plan = plans?.get(c.start);
  if (!plans) {
    // Unique identity per slot, even after dup.
    c.original = { d: state.d, r: state.r };
    for (const bank of banks) state[bank] = state[bank].map((x) => ({ ...x }));
    return;
  }
  if (!plan) return;
  allocate(plan, used);
  c.estimate = plan.estimate;
  c.variables = plan.slots.map((x) => {
    const { bank, index } = x,
      initial = state[bank][index];
    const name = x.symbol;
    const step = plan.estimate?.by;
    const label = initial.alias
      ? step
        ? "(" +
          initial.alias +
          (step > 0 ? " + " : " - ") +
          (Math.abs(step) === 1 ? "" : Math.abs(step) + "·") +
          "t)"
        : initial.alias + "ₜ"
      : name;
    const sym = { ...node(label), loopSymbol: true };
    state[bank][index] = sym;
    return { ...x, name, sym, initial: initial.text, origin: initial };
  });
}
// k counts terms from zero, t is the number of completed iterations. Do
// not infer t from a bound: the loop can contain an early exit or wrap.
function summarize(c, state, op) {
  if (!c.variables?.length || !state) return;
  const dict = new Map(c.variables.map((v) => [v.sym, v.name]));
  const cache = new Map();
  function semantic(value) {
    if (cache.has(value)) return cache.get(value);
    let out = value;
    if (value.source) out = semantic(value.source);
    else if (value.parts.length > 1) {
      const parts = value.parts.map((p) => (typeof p === "string" ? p : semantic(p)));
      if (parts.some((p, i) => p !== value.parts[i])) out = { ...value, parts };
    }
    cache.set(value, out);
    return out;
  }
  const tagged = (tree, sub) => {
    if (dict.has(tree)) return dict.get(tree) + sub;
    const value = tree.parts.map((p) => (typeof p === "string" ? p : tagged(p, sub))).join("");
    if (value.length > 65536) throw new Error("Слишком длинная формула цикла");
    return value;
  };
  const rows = c.variables.map((v) => {
    const { name, sym, initial, bank, index } = v;
    // Renaming a step inside the loop must not change its recurrence.
    const end = semantic(state[bank][index]),
      d = delta(sym, end);
    const next = tagged(end, "ₜ");
    const item = { bank, name, initial, next };
    if (!d) return item;
    if (integer(d.term)) {
      const by = d.term.text === "1" ? "t" : "t · " + d.term.text;
      item.closed = initial === "0" && d.sign === "+" ? by : initial + " " + d.sign + " " + by;
    } else if (!has(d.term, (n) => n === sym || n.parts.includes("|"))) {
      const value = tagged(d.term, "ₖ");
      const dynamic = has(d.term, (n) => n.parts[0]?.endsWith?.("@(") || n.text === "key");
      item.sum = { sign: d.sign, term: dynamic ? "[" + value + "]ₖ" : value };
    }
    return item;
  });
  return { rows, condition: c.test?.text, op };
}
function inline(loop) {
  return (
    (loop.trace ? "Проходы ×" + loop.trace.count + " · выход " + loop.trace.finish + "\n" : "") +
    loop.rows
      .map((row) => {
        const { name, initial, closed, sum, next } = row;
        if (sum)
          return (
            name +
            "ₜ = " +
            (initial === "0" && sum.sign === "+" ? "" : initial + " " + sum.sign + " ") +
            "∑[k=0…t−1] " +
            sum.term
          );
        if (closed) return name + "ₜ = " + closed;
        return name + "₀ = " + initial + "   " + name + "ₜ₊₁ = " + next;
      })
      .join("\n")
  );
}
module.exports = { leave, discover, enter, summarize, inline };
