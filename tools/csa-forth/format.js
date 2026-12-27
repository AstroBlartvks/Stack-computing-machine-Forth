"use strict";
const { document } = require("./lint");
const { parse } = require("./parser");
function format(source, spaces = 4) {
  const eol = source.includes("\r\n") ? "\r\n" : "\n";
  const doc = document(source),
    tokens = parse(doc).tokens;
  const rows = source.split(/\r?\n/),
    lines = rows.map(() => []),
    keep = new Set();
  for (const t of tokens) {
    const a = doc.positionAt(t.start).line,
      b = doc.positionAt(t.end).line;
    for (let j = a; j <= b && a !== b; j++) keep.add(j);
    lines[a].push(t.value);
  }
  let depth = 0,
    previousEnd = false;
  const out = [];
  for (let i = 0; i < rows.length; i++) {
    const words = lines[i],
      head = words[0];
    if (keep.has(i)) {
      out.push({ text: rows[i] });
      continue;
    }
    if (!head) {
      if (out.at(-1)?.text) out.push({ text: "" });
      continue;
    }
    if (head === ":" || head === "struct") depth = 0;
    if (
      (head === ":" || head === "struct" || previousEnd) &&
      out.at(-1)?.text &&
      !/^[\\(]/.test(head) &&
      !out.at(-1).comment
    )
      out.push({ text: "" });
    const level = Math.max(
      0,
      depth -
        ([";", "else", "then", "while", "repeat", "again", "until", "endstruct"].includes(head) ? 1 : 0),
    );
    const prefix = " ".repeat(Math.min(level, 128) * spaces);
    const align =
      head === "#define" && words.length >= 3
        ? 2
        : level === 1 && ["cell", "byte", "half"].includes(head) && words.length >= 2
          ? 1
          : 0;
    out.push({
      text: prefix + words.join(" "),
      comment: /^[\\(]/.test(head),
      align,
      left: prefix + words.slice(0, align).join(" "),
      right: words.slice(align).join(" "),
    });
    previousEnd = words.includes(";") || words.includes("endstruct");
    if (head.startsWith("#")) continue;
    for (let j = 0; j < words.length; j++) {
      const v = words[j].toLowerCase();
      if ([":", "struct", "begin", "if"].includes(v)) depth++;
      if ([";", "then", "repeat", "again", "until", "endstruct"].includes(v))
        depth = Math.max(0, depth - 1);
      if (["[char]", "'", ":", "variable", "constant", "struct"].includes(v)) j++;
      if (v === "assign") j += 2;
    }
  }
  for (let i = 0; i < out.length; i++)
    if (out[i].align) {
      let j = i,
        width = 0;
      while (out[j]?.align === out[i].align) {
        width = Math.max(width, out[j].left.length);
        j++;
      }
      for (; i < j; i++) out[i].text = out[i].left.padEnd(width) + " " + out[i].right;
      i--;
    }
  while (out.length && !out.at(-1).text) out.pop();
  const result = out.map((x) => x.text).join(eol) + (out.length ? eol : "");
  const check = parse(document(result)).tokens;
  return check.length === tokens.length && check.every((t, i) => t.value === tokens[i].value)
    ? result
    : source;
}
module.exports = { format };
