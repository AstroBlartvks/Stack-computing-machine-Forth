"use strict";
const vscode = require("vscode");
const labels = require("./labels");

// Columns are in monospace cells. A tab advances to the next tab stop.
function width(text, tabSize) {
  let n = 0;
  for (const ch of text) {
    if (ch === "\t") n += tabSize - (n % tabSize);
    else if (!/\p{M}/u.test(ch)) n += /[\u3000-\u9FFF\uAC00-\uD7AF\uFF01-\uFF60]/u.test(ch) ? 2 : 1;
  }
  return n;
}
function table(state) {
  if (!state) return "—";
  const lines = [];
  function append(values, ret) {
    const tag = ret ? "R" : "";
    for (let i = 0; i < values.length; i++) {
      const label = i === 0 ? tag + "TOS" : i === 1 && !ret ? "NOS" : tag + "−" + i;
      lines.push(label.padEnd(6) + values[values.length - 1 - i]);
    }
  }
  append(state.d, false);
  if (state.unknown) lines.push("      ?  вход без сигнатуры");
  if (!lines.length) lines.push("∅");
  if (state.r.length) {
    lines.push("");
    append(state.r, true);
  }
  return lines.join("\n");
}
function help(rec, doc, lineSteps) {
  const md = new vscode.MarkdownString();
  const seq = lineSteps?.length > 1 ? lineSteps : [rec],
    first = seq[0];
  const before = first.before,
    after = rec.after;
  const title = seq.length > 1 ? "Строка · " + seq.length + " операций" : "Стек";
  md.appendMarkdown("**" + title + "** · вершина сверху\n\n");
  if (rec.note) md.appendText(rec.note + "\n\n");
  if (doc) {
    const args = encodeURIComponent(JSON.stringify([labels.target(doc, rec)]));
    md.isTrusted = { enabledCommands: ["csa-forth.showStack", labels.rename, labels.reset] };
    md.appendMarkdown("[По шагам ↗](command:csa-forth.showStack?" + args + ")");
    if (seq.some(labels.hasCells)) {
      const choice = encodeURIComponent(JSON.stringify([labels.picker(doc, seq)]));
      md.appendMarkdown("　[Rename…](command:" + labels.rename + "?" + choice + ")");
      if (seq.some((r) => r.replacements.length))
        md.appendMarkdown("　[Reset Name](command:" + labels.reset + "?" + choice + ")");
    }
  }
  const effects = require("./effects").report(seq);
  if (effects.length) {
    md.appendMarkdown("\n\n**Память**\n\n");
    md.appendCodeblock(
      effects.map((e) => (e.kind === "read" ? "Чтение  " : "Запись  ") + e.text).join("\n"),
      "text",
    );
  }
  if (after) {
    md.appendMarkdown("\n\n**После** · " + after.d.length + "\n\n");
    md.appendCodeblock(table(after), "text");
  }
  if (doc && labels.hasCells(rec)) {
    const links = [];
    for (const bank of ["d", "r"]) {
      for (let i = 0; i < Math.min(4, rec.after[bank].length); i++) {
        const to = encodeURIComponent(JSON.stringify([labels.target(doc, rec, i, bank)]));
        links.push(
          "[" + require("./targets").cellName(i, bank) + " ✎](command:" + labels.rename + "?" + to + ")",
        );
      }
    }
    if (links.length > 1) md.appendMarkdown("\n\n" + links.join("　"));
  }
  for (const step of seq)
    for (const entry of step.replacements) md.appendCodeblock(entry.name + " = " + entry.expr, "text");
  if (before) {
    md.appendMarkdown("\n\n**До** · " + before.d.length + "\n\n");
    md.appendCodeblock(table(before), "text");
  }
  if (seq.length > 1) {
    const pad = Math.max(...seq.map((x) => x.operation.length));
    md.appendMarkdown("\n\n**По шагам** · вершина справа\n\n");
    md.appendCodeblock(
      seq
        .map((x) => x.operation.padEnd(pad) + "  " + (x.note || require("./stack").format(x.after)))
        .join("\n"),
      "text",
    );
  }
  if (rec.loop) {
    md.appendMarkdown("\n\n**Цикл** · t — число завершённых итераций\n\n");
    md.appendCodeblock(require("./loops").inline(rec.loop), "text");
  }
  return md;
}
module.exports = { help, width, table };
