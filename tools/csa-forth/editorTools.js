"use strict";
const v = require("vscode"),
  { lint } = require("./lint"),
  { format } = require("./format");
function register(context, ui) {
  if (typeof v.languages.createDiagnosticCollection !== "function" || !v.Diagnostic) return;
  const lang = "csa-forth",
    collection = v.languages.createDiagnosticCollection(lang),
    fixes = new WeakMap();
  const range = (d, a, b) => new v.Range(d.positionAt(a), d.positionAt(b));
  let clock = 0,
    timer;
  async function check(doc, stamp) {
    const cfg = ui.settings(doc);
    if (doc.languageId !== lang || !cfg.get("lint.enabled", true)) {
      collection.delete(doc.uri);
      return;
    }
    const version = doc.version;
    const view = await ui.model(doc, {
      get isCancellationRequested() {
        return stamp !== clock;
      },
    });
    if (!view || stamp !== clock || doc.isClosed || version !== doc.version) return;
    const data = lint(view, {
      strict: cfg.get("lint.strict", false),
      depth: cfg.get("lint.depth", 6),
      length: cfg.get("lint.length", 96),
      ignore: cfg.get("lint.ignore", []),
    });
    collection.set(
      doc.uri,
      data.map((x) => {
        const item = new v.Diagnostic(
          range(doc, x.start, x.end),
          x.message,
          {
            error: v.DiagnosticSeverity.Error,
            warning: v.DiagnosticSeverity.Warning,
            hint: v.DiagnosticSeverity.Hint,
          }[x.level],
        );
        item.source = "Forth32";
        item.code = x.code;
        if (x.fix) fixes.set(item, { version, ...x.fix });
        return item;
      }),
    );
  }
  function queue() {
    const stamp = ++clock;
    clearTimeout(timer);
    timer = setTimeout(() => {
      for (const d of v.workspace.textDocuments) if (d.languageId === lang) void check(d, stamp);
    }, 220);
  }
  context.subscriptions.push(
    collection,
    ui.changed.event(queue),
    v.workspace.onDidOpenTextDocument(queue),
    v.workspace.onDidCloseTextDocument((d) => collection.delete(d.uri)),
    v.languages.registerDocumentFormattingEditProvider(lang, {
      provideDocumentFormattingEdits(d, opts) {
        const src = d.getText(),
          result = format(src, Math.max(1, Math.min(8, Number(opts.tabSize) || 4)));
        return result === src ? [] : [v.TextEdit.replace(range(d, 0, src.length), result)];
      },
    }),
    v.languages.registerCodeActionsProvider(
      lang,
      {
        provideCodeActions(d, selection, ctx) {
          const actions = [];
          for (const item of collection.get(d.uri) || []) {
            const fix = fixes.get(item);
            if (!fix || fix.version !== d.version || !item.range.intersection(selection)) continue;
            const action = new v.CodeAction(fix.title, v.CodeActionKind.QuickFix);
            action.diagnostics = [item];
            action.edit = new v.WorkspaceEdit();
            action.edit.replace(d.uri, item.range, fix.text);
            actions.push(action);
          }
          return actions;
        },
      },
      { providedCodeActionKinds: [v.CodeActionKind.QuickFix] },
    ),
    v.commands.registerCommand("csa-forth.lint", async () => {
      const doc = v.window.activeTextEditor?.document;
      if (doc?.languageId === lang) {
        await check(doc, clock);
        await v.commands.executeCommand("workbench.actions.view.problems");
      }
    }),
    {
      dispose() {
        clearTimeout(timer);
        clock++;
      },
    },
  );
  queue();
}
module.exports = { register };
