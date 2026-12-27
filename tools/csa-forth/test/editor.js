"use strict";
const { api, Doc } = require("./setup"),
  assert = require("node:assert/strict"),
  path = require("node:path");
module.exports = async () => {
  const orig = api.languages;
  const root = process.env.CSA_EXT || path.resolve(__dirname, "..");
  const { model } = require(path.join(root, "lint"));
  let action, formatter, run;
  const col = new Map(),
    d = new Doc("/checks/editor.fth", "variable ctx_bitmap;\n: init ( -- )\n1 ctx_bitmap !\n;\n");
  d.select(0);
  const before = { ...api },
    cmd = api.commands,
    ws = api.workspace;
  const context = { subscriptions: [] };
  try {
    api.languages = {
      createDiagnosticCollection: () => col,
      registerDocumentFormattingEditProvider: (l, p) => (formatter = p),
      registerCodeActionsProvider: (l, p) => (action = p),
    };
    api.commands = { registerCommand: (x, f) => (run = f), executeCommand: () => {} };
    api.workspace = { ...ws, onDidOpenTextDocument: () => {}, textDocuments: [d] };
    api.Diagnostic = class {
      constructor(range) {
        this.range = range;
      }
    };
    api.DiagnosticSeverity = { Error: 0, Warning: 1, Hint: 3 };
    api.CodeAction = class {};
    api.TextEdit = { replace: (r, value) => ({ value }) };
    api.CodeActionKind = { QuickFix: "quickfix" };
    api.Range.prototype.intersection = () => true;
    require(path.join(root, "editorTools")).register(context, {
      model: async (d) => model(d),
      changed: { event: () => {} },
      settings: () => ({ get: (k, v) => v }),
    });
    await run();
    assert.equal(col.get(d.uri)[0].code, "W005");
    assert.equal(action.provideCodeActions(d, {}, {})[0].edit.changes[0].at(-1), "ctx_bitmap");
    assert.ok(
      formatter
        .provideDocumentFormattingEdits(d, { tabSize: 4 })[0]
        .value.includes("    1 ctx_bitmap !"),
    );
    d.update(d.text + "\n");
    assert.equal(action.provideCodeActions(d, {}, {}).length, 0);
    console.log("PASS · diagnostics, Quick Fix, stale edit rejection, formatter provider");
  } finally {
    for (const sub of context.subscriptions) sub?.dispose?.();
    for (const k of Object.keys(api)) if (!(k in before)) delete api[k];
    Object.assign(api, before);
    delete api.Range.prototype.intersection;
  }
};
