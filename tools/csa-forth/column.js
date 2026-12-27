"use strict";
const vscode = require("vscode");
const { width, help } = require("./layout");
const { summary } = require("./effects");
const labels = require("./labels");

// Monaco paints the inlay background under every character, including
// padding. A CSS margin on a decoration leaves the space completely empty.
function enabled(config) {
  return config.get("stackHints", "line") === "line" && config.get("lineStyle", "column") === "column";
}
function spacing(config, size, groups) {
  const column = Number(config.get("alignColumn", 0));
  if (column > 0) return "0 0 0 " + Math.max(2, Math.min(240, column) - size) + "ch";
  const percent = Math.max(15, Math.min(80, Number(config.get("alignPercent", 42)) || 42));
  // Stable VS Code API has no editor pixel width. vw is workbench-wide.
  const share = +(percent / Math.max(1, groups)).toFixed(3);
  return "0 0 0 max(2ch, calc(" + share + "vw - " + size + "ch))";
}
function build(ed, stack, config, groups, theme) {
  const doc = ed.document,
    tab = Number(ed.options?.tabSize) || 4;
  const max = config.get("maxItems", 0) || Infinity,
    returns = config.get("returnStack", true),
    compact = config.get("compact", false);
  const items = [];
  for (const [line, rec] of stack.lines) {
    if (!rec.after && !rec.note) continue;
    if (
      ed.visibleRanges?.length &&
      !ed.visibleRanges.some((r) => line >= r.start.line - 40 && line <= r.end.line + 40)
    )
      continue;
    const seq = stack.perLine.get(line);
    const text = doc.lineAt(line).text;
    if (!text.length) continue;
    const end = new vscode.Position(line, text.length);
    const extra = config.get("showEffects", true) ? summary(seq) : "";
    const content = rec.note
      ? "? " + rec.note
      : labels
          .parts(doc, rec, returns, max, compact)
          .map((p) => p.value)
          .join("") + (extra ? "   ·   " + extra : "");
    const after = {
      contentText: content.replace(/[\n\r\t]+/g, " "),
      margin: spacing(config, width(text, tab), groups),
      color: rec.note ? theme.warning : theme.foreground,
    };
    if (config.get("stackBackground", true)) after.backgroundColor = theme.background;
    items.push({
      range: new vscode.Range(end, end),
      hoverMessage: help(rec, doc, seq),
      renderOptions: { after },
    });
  }
  return items;
}
function register(context, ui) {
  const win = vscode.window;
  const type = win.createTextEditorDecorationType({});
  const theme = {
    foreground: new vscode.ThemeColor("editorInlayHint.foreground"),
    background: new vscode.ThemeColor("editorInlayHint.background"),
    warning: new vscode.ThemeColor("editorWarning.foreground"),
  };
  let timer,
    generation = 0;
  const drawn = new WeakSet();
  async function render(ed, ticket) {
    const doc = ed.document;
    if (doc.languageId !== "csa-forth" || !enabled(ui.settings(doc))) {
      if (drawn.has(ed)) {
        ed.setDecorations(type, []);
        drawn.delete(ed);
      }
      return;
    }
    const version = doc.version;
    const view = await ui.model(doc, {
      get isCancellationRequested() {
        return ticket !== generation;
      },
    });
    if (
      !view ||
      ticket !== generation ||
      version !== doc.version ||
      !win.visibleTextEditors.includes(ed)
    )
      return;
    const groups = win.tabGroups?.all?.length || 1;
    ed.setDecorations(type, build(ed, view.stack, ui.settings(doc), groups, theme));
    drawn.add(ed);
  }
  function queue() {
    const ticket = ++generation;
    clearTimeout(timer);
    timer = setTimeout(() => {
      for (const ed of win.visibleTextEditors) void render(ed, ticket);
    }, 45);
  }
  context.subscriptions.push(
    type,
    ui.changed.event(queue),
    win.onDidChangeVisibleTextEditors(queue),
    win.onDidChangeTextEditorVisibleRanges(queue),
    win.onDidChangeTextEditorOptions(queue),
    win.tabGroups.onDidChangeTabGroups(queue),
    {
      dispose() {
        generation++;
        clearTimeout(timer);
      },
    },
  );
  queue();
}
module.exports = { register, enabled, build, spacing };
