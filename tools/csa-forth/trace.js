"use strict";
// Prove constant distance by cancelling shared expression nodes. Never
// equate two independent memory loads merely because their names coincide.
function unwrap(n) {
  while (n?.source) n = n.source;
  return n;
}
function number(n) {
  n = unwrap(n);
  if (!n || n.parts.length !== 1 || !/^(-?\d+|0x[\da-f]+|0b[01]+)$/i.test(n.text)) return;
  const x = Number(n.text);
  if (Number.isSafeInteger(x) && x >= -2147483648 && x <= 2147483647) return x;
}
function distance(to, from) {
  const terms = new Map();
  let total = 0,
    budget = 512;
  function collect(n, k) {
    if (--budget < 0 || !Number.isSafeInteger(k)) return;
    n = unwrap(n);
    const x = number(n);
    if (x !== undefined) {
      total += k * x;
      return;
    }
    const p = n.parts;
    if (p.length === 5 && p[0] === "(") {
      if (p[2] === " + " || p[2] === " - ") {
        collect(p[1], k);
        collect(p[3], p[2] === " + " ? k : -k);
        return;
      }
      const b = number(p[3]);
      if (p[2] === " << " && b >= 0 && b <= 30) {
        collect(p[1], k * 2 ** b);
        return;
      }
    }
    terms.set(n, (terms.get(n) || 0) + k);
  }
  collect(to, 1);
  collect(from, -1);
  if (budget >= 0 && Number.isSafeInteger(total) && [...terms.values()].every((k) => k === 0))
    return total;
}
function estimate(c, slots) {
  if (c.complex || slots.length !== 1 || !c.done || !c.test) return;
  const { bank, index, base, change } = slots[0];
  if (c.base.d.length !== c.done.d.length || c.base.r.length !== c.done.r.length) return;
  if (["d", "r"].some((b) => c.base[b].some((n, i) => n !== c.done[b][i]))) return;
  const p = unwrap(c.test).parts;
  if (!change || p.length !== 5 || ![" > ", " < "].includes(p[2])) return;
  const left = unwrap(p[1]) === base,
    right = unwrap(p[3]) === base;
  if (left === right) return;
  const limit = left ? p[3] : p[1],
    inc = (p[2] === " < ") === left;
  const by = number(change.term) * (change.sign === "+" ? 1 : -1);
  if (!Number.isSafeInteger(by) || by === 0 || inc !== by > 0) return;
  // While must leave the cursor in place and the limit must be invariant.
  if (
    c.done[bank][index] !== base ||
    !(number(limit) !== undefined || c.base.d.includes(limit) || c.base.r.includes(limit))
  )
    return;
  if (change.term === base) return;
  const span = distance(limit, base);
  if (span === undefined || !Number.isSafeInteger(span) || Math.abs(span) > 2147483647) return;
  const count = Math.max(0, Math.ceil(span / by));
  if (count > 10000000) return;
  const initial = number(base);
  if (initial !== undefined && Math.abs(initial + count * by) > 2147483647) return;
  return { count, by, left, span, bank, index };
}
// Each snapshot is a short template. Scrubbing costs O(expression size),
// independent of whether the loop has 10 or 1,000,000 iterations.
function build(c, info, steps) {
  if (!info || !c.estimate) return;
  const conditionEnd = steps.findIndex((s) => s.operation.toLowerCase() === "while");
  if (conditionEnd < 0 || steps.slice(0, conditionEnd).some((s) => s.effect)) return;
  const { count, by, left, bank, index, span } = c.estimate;
  const v = c.variables[0],
    start = v.origin,
    sym = v.sym;
  const guard = unwrap(c.test),
    bound = guard.parts[left ? 3 : 1];
  const init = number(start);
  const pos = (n) => {
    n = unwrap(n);
    if (n === sym) return 0;
    const p = n.parts;
    if (p.length === 5 && [" + ", " - "].includes(p[2]) && unwrap(p[1]) === sym) {
      const offset = number(p[3]);
      if (offset !== undefined) return offset * (p[2] === " + " ? 1 : -1);
    }
    if (p.length === 3 && ["1+(", "1-("].includes(p[0]) && unwrap(p[1]) === sym)
      return p[0] === "1+(" ? 1 : -1;
  };
  function format(n) {
    const shift = pos(n);
    if (shift !== undefined) return [{ offset: shift }];
    if (n.read) return [require("./effects").area(n.read) + "[", ...format(n.parts[1]), "]"];
    if (n.parts.length === 1) return [/^0x0+$/i.test(n.text) ? "0" : n.text];
    return n.parts.flatMap((p) => (typeof p === "string" ? [p] : format(p)));
  }
  const memory = [];
  for (const s of steps) {
    const e = s.effect;
    if (!e) continue;
    const prefix = require("./effects").area(e.op);
    const addr = [prefix + "[", ...format(e.addr), "]"];
    const update = e.op.match(/[+-]/)?.[0];
    memory.push(
      e.value
        ? [...addr, " ← ", ...(update ? [...addr, " " + update + " "] : []), ...format(e.value)]
        : ["Чтение ", ...addr],
    );
  }
  let end;
  if (count === 0) end = start;
  else if (count * by === span) end = bound;
  else if (init !== undefined) end = require("./expressions").node(String(init + count * by));
  else
    end = require("./expressions").node(
      "(" + start.text + " " + (by > 0 ? "+" : "-") + " " + Math.abs(count * by) + ")",
    );
  c.done[bank][index] = end;
  const finish = ["d", "r"]
    .map((b) =>
      b === "r" && !c.done.r.length
        ? ""
        : (b === "d" ? "" : "R") + "[ " + c.done[b].map((n) => n.text).join("  ") + " ]",
    )
    .filter(Boolean)
    .join("  ");
  info.trace = {
    id: c.start,
    count,
    by,
    initial: start.text,
    base: start.alias ? undefined : init,
    limit: bound.text,
    bank,
    index,
    memory,
    finish,
    conditional: init === undefined,
    head: c.base[bank].map(format),
  };
}
module.exports = { estimate, build };
