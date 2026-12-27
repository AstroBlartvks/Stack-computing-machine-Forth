"use strict";
const { slot } = require("./expressions");
function target(doc, rec, depth = 0, bank = "d", path = "") {
  return { uri: doc.uri.toString(), version: doc.version, anchor: rec.anchor, depth, bank, path };
}
function allowed(rec, depth = 0, bank = "d") {
  return (
    (bank === "d" || bank === "r") &&
    Number.isInteger(depth) &&
    depth >= 0 &&
    rec?.after?.[bank]?.length > depth &&
    !rec.terminal &&
    !rec.note
  );
}
function hasCells(rec) {
  return allowed(rec) || allowed(rec, 0, "r");
}
function cellName(depth, bank = "d") {
  if (bank === "r") return depth === 0 ? "RTOS" : "R−" + depth;
  return depth === 0 ? "TOS" : depth === 1 ? "NOS" : "D−" + depth;
}
function picker(doc, records) {
  return { ...target(doc, records.at(-1)), choose: true, first: records[0].anchor };
}
function selectionSteps(doc, selection, stack, rec) {
  if (!rec) return [];
  const start = doc.offsetAt(selection.start),
    end = doc.offsetAt(selection.end);
  if (start === end) return [rec];
  return stack.steps.filter(
    (x) => x.definition === rec.definition && x.token.start < end && start < x.end,
  );
}
function options(doc, seq, reset) {
  const choices = [];
  const last = seq.at(-1);
  function add(rec, index, depth, bank, path = "", label) {
    if (!allowed(rec, depth, bank)) return;
    const value = label ?? rec.after[bank].at(-1 - depth);
    const pos = doc.positionAt(rec.token.start);
    choices.push({
      label: cellName(depth, bank) + "   " + value,
      description: (rec === last ? "Итог" : "Шаг " + (index + 1)) + " · " + rec.operation,
      detail:
        rec.word +
        " · строка " +
        (pos.line + 1) +
        ", столбец " +
        (pos.character + 1) +
        (path ? " · фрагмент" : ""),
      args: target(doc, rec, depth, bank, path),
    });
  }
  if (reset) {
    seq.forEach((rec, index) =>
      rec.replacements.forEach((x) => add(rec, index, x.depth, x.bank, x.path, x.name + " = " + x.expr)),
    );
    return choices;
  }
  for (const bank of ["d", "r"]) {
    for (let i = 0; i < (last.after?.[bank].length || 0); i++) add(last, seq.length - 1, i, bank);
  }
  // Include each intermediate result even if the last operation consumed it.
  seq.slice(0, -1).forEach((rec, i) => {
    if (rec.operation !== ">r") add(rec, i, 0, "d");
    if (rec.operation === ">r" || rec.after?.r?.at(-1) !== rec.before?.r?.at(-1)) add(rec, i, 0, "r");
    for (const x of rec.replacements)
      if (x.depth || x.path) add(rec, i, x.depth, x.bank, x.path, x.name);
  });
  return choices;
}
module.exports = { target, allowed, hasCells, cellName, picker, selectionSteps, options, slot };
