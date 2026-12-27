"use strict";
const vscode = require("vscode");
const { html } = require("./webview");
const labels = require("./labels");
const { randomBytes } = require("node:crypto");
const never = { isCancellationRequested: false };
const id = "csa-forth.showStack";

function frame(doc, stack, record, mode) {
  const steps = stack.steps.filter((r) => r.definition === record.definition);
  const groups = [];
  for (const rec of steps) {
    const line = doc.positionAt(rec.end).line;
    if (groups.at(-1)?.line !== line) groups.push({ line, items: [] });
    groups.at(-1).items.push(rec);
  }
  const group = groups.find((g) => g.items.includes(record));
  if (!group) return;
  const lines = mode === "line";
  const choices = lines ? groups.map((g) => g.items.at(-1)) : steps;
  const end = lines ? group.items.at(-1) : record;
  const first = lines ? group.items[0] : record;
  const current = choices.indexOf(end);
  const data = {
    file: doc.uri.path.split("/").at(-1),
    word: record.word,
    mode,
    line: group.line + 1,
    index: current,
    total: choices.length,
    steps: group.items.map((r) => ({
      stack: r.note || require("./stack").format(r.after),
      effect: require("./effects").report([r])[0],
    })),
    ops: group.items.map((r) => r.operation),
    active: group.items.indexOf(record),
    before: first.before,
    after: end.after,
    note: end.note,
    loop: end.loop || record.loop,
    replacements: end.replacements,
    canName: labels.hasCells(end),
  };
  return {
    data,
    prev: choices[current - 1],
    next: choices[current + 1],
    items: group.items,
    end,
    record,
  };
}
function register(context, ui) {
  let panel,
    editor,
    timer,
    selected,
    last,
    sequence = 0,
    mode = context.workspaceState.get("inspector.mode", "word");
  function deliver(data) {
    if (panel) void panel.webview.postMessage({ ...data, revision: sequence });
  }
  function focusEditor(ed) {
    if (ed?.document.languageId === "csa-forth") {
      if (ed !== editor) selected = undefined;
      editor = ed;
    }
  }
  async function render() {
    const n = ++sequence,
      doc = editor?.document;
    last = undefined;
    if (!panel?.visible) return;
    if (!doc || doc.isClosed) {
      deliver({ empty: true });
      return;
    }
    const v = await ui.model(doc, never);
    if (!v || n !== sequence || !panel) return;
    const stack = v.stack;
    let rec = selected && stack.steps.find((r) => r.anchor === selected);
    if (!rec) rec = labels.atSelection(doc, editor.selection, stack);
    if (!rec) {
      deliver({ empty: true });
      return;
    }
    last = frame(doc, stack, rec, mode);
    if (last) deliver(last.data);
  }
  function schedule() {
    if (!panel) return;
    ++sequence;
    clearTimeout(timer);
    timer = setTimeout(() => void render(), 45);
  }
  function go(rec) {
    if (!rec || !editor || editor.document.isClosed) return;
    selected = rec.anchor;
    if (vscode.window.visibleTextEditors.includes(editor)) {
      const d = editor.document;
      const start = d.positionAt(rec.token.start),
        end = d.positionAt(rec.end);
      editor.selection = new vscode.Selection(start, start);
      editor.revealRange(
        new vscode.Range(start, end),
        vscode.TextEditorRevealType.InCenterIfOutsideViewport,
      );
    }
    void render();
  }
  async function message(msg) {
    if (!msg || !panel) return;
    if (msg.type === "ready") {
      void render();
      return;
    }
    if (msg.revision !== sequence || !last || !editor) return;
    const f = last;
    const changeMode = (m) => {
      mode = m;
      void context.workspaceState.update("inspector.mode", mode);
    };
    if (msg.type === "mode" && ["line", "word"].includes(msg.value)) {
      changeMode(msg.value);
      void render();
    } else if (msg.type === "next" || msg.type === "prev") go(f[msg.type]);
    else if (msg.type === "op" && Number.isInteger(msg.index) && f.items[msg.index]) {
      changeMode("word");
      go(f.items[msg.index]);
    } else if (
      (msg.type === "rename" || msg.type === "reset") &&
      Number.isInteger(msg.depth) &&
      labels.allowed(f.end, msg.depth, msg.bank ?? "d")
    ) {
      const bank = msg.bank ?? "d",
        doc = editor.document;
      const root = f.end.nodes[bank].at(-1 - msg.depth);
      let path = "";
      if (msg.type === "rename" && msg.selection) {
        path = require("./expressions").selected(root, msg.selection.start, msg.selection.end);
        if (path === undefined)
          return vscode.window.showInformationMessage(
            "Выдели целый операнд или подвыражение, например (id << 10). Имя не изменено.",
          );
      }
      if (msg.type === "reset") {
        if (
          !f.end.replacements.some(
            (x) => x.depth === msg.depth && x.bank === bank && x.path === msg.path,
          )
        )
          return;
        path = msg.path;
      }
      const args = labels.target(doc, f.end, msg.depth, bank, path);
      if (doc.isClosed) return;
      if (vscode.window.activeTextEditor !== editor)
        await vscode.window.showTextDocument(doc, {
          viewColumn: editor.viewColumn,
          preserveFocus: false,
          preview: false,
        });
      await vscode.commands.executeCommand(msg.type === "rename" ? labels.rename : labels.reset, args);
    }
  }
  function show(args) {
    focusEditor(vscode.window.activeTextEditor);
    if (!editor || editor.document.isClosed)
      return vscode.window.showInformationMessage("Открой файл .fth и поставь курсор на операцию.");
    if (args?.uri === editor.document.uri.toString() && args.version === editor.document.version)
      selected = args.anchor;
    if (!panel) {
      panel = vscode.window.createWebviewPanel(
        "csaForth.stack",
        "Стек · Forth32",
        { viewColumn: vscode.ViewColumn.Beside, preserveFocus: true },
        { enableScripts: true, localResourceRoots: [], retainContextWhenHidden: true },
      );
      panel.onDidDispose(() => {
        ++sequence;
        clearTimeout(timer);
        panel = last = editor = selected = undefined;
      });
      panel.onDidChangeViewState(schedule);
      panel.webview.onDidReceiveMessage(message);
      panel.webview.html = html(randomBytes(18).toString("base64"));
    } else panel.reveal(panel.viewColumn, true);
    void render();
  }
  context.subscriptions.push(
    vscode.commands.registerCommand(id, show),
    vscode.window.onDidChangeActiveTextEditor((ed) => {
      if (panel && ed) {
        focusEditor(ed);
        schedule();
      }
    }),
    vscode.window.onDidChangeTextEditorSelection((e) => {
      if (!panel || e.textEditor.document.languageId !== "csa-forth") return;
      focusEditor(e.textEditor);
      selected = undefined;
      schedule();
    }),
    ui.changed.event(schedule),
    {
      dispose: () => {
        clearTimeout(timer);
        panel?.dispose();
      },
    },
  );
}
module.exports = { register, frame };
