"use strict";
const vscode = require("vscode");
const { createHash } = require("node:crypto");
const rename = "csa-forth.nameResult",
  reset = "csa-forth.resetResult",
  manage = "csa-forth.stackNames";
const never = { isCancellationRequested: false };
const validName = /^[\p{L}_][\p{L}\p{N}_-]{0,47}$/u;
const storageKey = (doc) =>
  "stack-names-1/" + createHash("sha256").update(doc.uri.toString()).digest("hex");
function getNames(context, doc) {
  return context.workspaceState.get(storageKey(doc), {});
}
const { at, slot } = require("./expressions");
const { target, allowed, hasCells, cellName, picker, selectionSteps, options } = require("./targets");
// For a selection, the last selected operation determines the result. Ignore
// surrounding whitespace and the final ';'. Never fall back to another line.
function atSelection(doc, selection, stack) {
  const from = doc.offsetAt(selection.start),
    end = doc.offsetAt(selection.end);
  if (from !== end) {
    const selected = stack.steps.filter((r) => r.token.start < end && from < r.end);
    if (!selected.length || selected.some((r) => r.definition !== selected[0].definition)) return;
    return selected.at(-1);
  }
  const items = stack.perLine.get(selection.start.line) || [];
  return (
    items.find((r) => r.token.start <= end && end < r.end) ||
    items.filter((r) => r.end <= end).at(-1) ||
    items[0]
  );
}
function labelPart(value, doc, rec, depth, bank = "d") {
  const part = new vscode.InlayHintLabelPart(value);
  if (allowed(rec, depth, bank)) {
    part.command = { command: rename, title: "Rename", arguments: [target(doc, rec, depth, bank)] };
  }
  return part;
}
function parts(doc, rec, showR, max, compact) {
  const plain = (x) => new vscode.InlayHintLabelPart(x);
  const s = rec.after,
    items = s.d.slice(-max);
  const out = [plain("[ " + (s.unknown || items.length < s.d.length ? "… " : ""))];
  const budget = compact ? Math.max(14, Math.floor(76 / Math.max(1, items.length))) : Infinity;
  if (!items.length && !s.unknown) out.push(plain("∅"));
  items.forEach((v, i) => {
    if (i) out.push(plain("  "));
    let text = v.replace(/[\n\r\t]+/g, " ");
    if (text.length > budget)
      text = text.slice(0, Math.floor(budget / 2)) + "…" + text.slice(-Math.floor(budget / 2) + 1);
    out.push(labelPart(text, doc, rec, items.length - 1 - i));
  });
  out.push(plain(" ]"));
  if (showR && s.r.length) {
    const ret = s.r.slice(-max);
    out.push(plain("  R[ " + (s.r.length > max ? "… " : "")));
    ret.forEach((v, i) => {
      if (i) out.push(plain("  "));
      out.push(
        labelPart(compact && v.length > 60 ? "…" + v.slice(-59) : v, doc, rec, ret.length - 1 - i, "r"),
      );
    });
    out.push(plain(" ]"));
  }
  return out;
}
function register(context, ui) {
  const emitter = new vscode.EventEmitter();
  let timer;
  function update() {
    clearTimeout(timer);
    timer = setTimeout(() => emitter.fire(), 75);
  }
  function active() {
    const ed = vscode.window.activeTextEditor;
    if (ed?.document.languageId === "csa-forth") return ed;
  }
  async function setName(args, remove) {
    const editor = active();
    if (!editor) return;
    const doc = editor.document;
    const view = await ui.model(doc, never);
    if (!view) return;
    const passed = typeof args?.anchor === "string";
    if (passed && (args.uri !== doc.uri.toString() || args.version !== doc.version))
      return vscode.window.showInformationMessage("Подсказка устарела. Выбери результат ещё раз.");
    const version = doc.version;
    let rec = passed
      ? view.stack.steps.find((r) => r.anchor === args.anchor)
      : atSelection(doc, editor.selection, view.stack);
    if (!rec) return vscode.window.showInformationMessage("Выбери операцию внутри определения.");
    if (!passed || args.choose) {
      let seq;
      if (passed) {
        const first = view.stack.steps.find((r) => r.anchor === args.first);
        if (!first || first.definition !== rec.definition || first.end > rec.end) return;
        seq = view.stack.steps.filter((r) => r.end >= first.end && r.end <= rec.end);
      } else seq = selectionSteps(doc, editor.selection, view.stack, rec);
      const picks = options(doc, seq, remove);
      if (!picks.length)
        return remove
          ? listNames()
          : vscode.window.showInformationMessage("В выделении нет доступных значений.");
      const picked =
        picks.length === 1
          ? picks[0]
          : await vscode.window.showQuickPick(picks, {
              title: (remove ? "Reset Name" : "Rename") + " · " + rec.word,
              placeHolder: "Выбери ячейку или промежуточный шаг",
              matchOnDescription: true,
              matchOnDetail: true,
            });
      if (!picked || doc.isClosed || doc.version !== version) return;
      args = picked.args;
      rec = view.stack.steps.find((r) => r.anchor === args.anchor);
    }
    const { depth, bank = "d", path = "" } = args;
    if (!allowed(rec, depth, bank) || typeof path !== "string") return;
    const part = at(rec.nodes[bank].at(-1 - depth), path);
    if (!part) return;
    const old = rec.replacements.find((x) => x.depth === depth && x.bank === bank && x.path === path);
    if (remove && !old) return listNames();
    const value = old?.expr || part.text;
    const id = slot(bank, depth, path);
    let name;
    if (!remove) {
      name = await vscode.window.showInputBox({
        title:
          "Rename · " +
          rec.word +
          " · " +
          rec.operation +
          " · " +
          cellName(depth, bank) +
          (path ? " · фрагмент" : ""),
        value: old?.name || "",
        placeHolder: "addr",
        prompt: value.replace(/[\r\n]+/g, " ") + "   ·   только в подсказках",
        validateInput: (x) =>
          validName.test(x.trim())
            ? undefined
            : "Имя до 48 знаков. Начни с буквы или _, дальше можно цифры и дефис.",
      });
      if (name === undefined) return;
      name = name.trim();
      if (!validName.test(name)) return;
    }
    if (doc.version !== version || doc.isClosed)
      return vscode.window.showInformationMessage("Код изменился. Выбери значение ещё раз.");
    const names = { ...getNames(context, doc) },
      cells = { ...names[rec.anchor] };
    if (remove) delete cells[id];
    else cells[id] = name;
    if (Object.keys(cells).length) names[rec.anchor] = cells;
    else delete names[rec.anchor];
    await context.workspaceState.update(storageKey(doc), Object.keys(names).length ? names : undefined);
    ui.refresh();
  }
  async function listNames() {
    const editor = active();
    if (!editor) return;
    const doc = editor.document,
      view = await ui.model(doc, never);
    if (!view) return;
    const choices = [];
    for (const rec of view.stack.steps)
      for (const item of rec.replacements) {
        choices.push({
          label: item.name,
          description: rec.word + " · строка " + (doc.positionAt(rec.end).line + 1),
          detail: item.expr,
          args: target(doc, rec, item.depth, item.bank, item.path),
        });
      }
    if (!Object.keys(getNames(context, doc)).length)
      return vscode.window.showInformationMessage("В этом файле пока нет имён стека.");
    choices.push({
      label: "$(clear-all) Сбросить все имена в этом файле",
      description: "Включая устаревшие привязки",
    });
    const selected = await vscode.window.showQuickPick(choices, {
      title: "Имена стека · " + doc.uri.path.split("/").at(-1),
    });
    if (!selected) return;
    if (!selected.args) {
      if (
        (await vscode.window.showWarningMessage(
          "Сбросить все имена подсказок в этом файле?",
          { modal: true },
          "Сбросить",
        )) === "Сбросить"
      ) {
        await context.workspaceState.update(storageKey(doc), undefined);
        ui.refresh();
      }
      return;
    }
    const action = await vscode.window.showQuickPick(["Rename", "Reset Name"], {
      title: selected.label,
    });
    if (action) await setName(selected.args, action === "Reset Name");
  }
  context.subscriptions.push(
    emitter,
    { dispose: () => clearTimeout(timer) },
    ui.changed.event(update),
    vscode.window.onDidChangeTextEditorSelection((e) => {
      if (e.textEditor.document.languageId === "csa-forth") update();
    }),
    vscode.window.onDidChangeActiveTextEditor(update),
    vscode.commands.registerCommand(rename, (args) => setName(args, false)),
    vscode.commands.registerCommand(reset, (args) => setName(args, true)),
    vscode.commands.registerCommand(manage, listNames),
    vscode.languages.registerCodeLensProvider("csa-forth", {
      onDidChangeCodeLenses: emitter.event,
      async provideCodeLenses(doc, token) {
        const ed = active();
        if (ed?.document !== doc || !ui.settings(doc).get("selectionActions", true)) return [];
        const selection = ed.selection;
        if (selection.isEmpty) return [];
        const view = await ui.model(doc, token);
        if (!view || token.isCancellationRequested) return [];
        const rec = atSelection(doc, selection, view.stack);
        const seq = selectionSteps(doc, selection, view.stack, rec);
        if (!seq.some(hasCells)) return [];
        const r = new vscode.Range(selection.start, selection.start);
        const lens = (command, title, tooltip) =>
          new vscode.CodeLens(r, { command, title, tooltip, arguments: [picker(doc, seq)] });
        const out = [lens(rename, "Rename", "Выбрать ячейку или промежуточный результат")];
        if (seq.some((r) => r.replacements.length))
          out.push(lens(reset, "Reset Name", "Вернуть исходное выражение"));
        return out;
      },
    }),
  );
}
module.exports = {
  register,
  parts,
  getNames,
  target,
  atSelection,
  allowed,
  hasCells,
  picker,
  rename,
  reset,
};
