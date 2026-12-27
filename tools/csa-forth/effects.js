"use strict";
// A store consumes both operands even though the value lives on in memory.
const area = (op) =>
  op.startsWith("cell") ? "M32" : op.startsWith("c") ? "M8" : op.startsWith("w") ? "M16" : "M";
function compact(text) {
  return /^0x0+$/i.test(text) ? "0" : text;
}
function mem(op, addr) {
  return area(op) + "[" + (addr.startsWith("(") && addr.endsWith(")") ? addr.slice(1, -1) : addr) + "]";
}
function pretty(n, sub) {
  const found = sub?.(n);
  if (found !== undefined) return found;
  if (n.read) return mem(n.read, pretty(n.parts[1], sub));
  if (n.parts.length === 1) return compact(n.text);
  const a = n.parts.map((x) => (typeof x === "string" ? x : pretty(x, sub)));
  return a.join("");
}
function label(e, sub) {
  const addr = pretty(e.addr, sub),
    dest = mem(e.op, addr);
  if (!e.value) return dest;
  const rhs = pretty(e.value, sub),
    operator = e.op.match(/[+-]/)?.[0];
  const val = operator ? dest + " " + operator + " " + rhs : rhs;
  return dest + " ← " + (val.startsWith("(") && val.endsWith(")") && !operator ? val.slice(1, -1) : val);
}
function report(seq) {
  return seq
    .filter((r) => r.effect)
    .map((r) => ({ kind: r.effect.value ? "write" : "read", text: label(r.effect) }));
}
function summary(seq) {
  const messages = report(seq)
    .filter((e) => e.kind === "write")
    .map((e) => e.text);
  for (const r of seq) {
    const t = r.loop?.trace;
    if (!t) continue;
    if (r.operation === "begin") messages.push("×" + t.count);
    if (r.operation === "repeat") messages.push("выход · " + t.finish);
  }
  return messages.join("   ·   ");
}
module.exports = { area, label, report, summary, pretty };
