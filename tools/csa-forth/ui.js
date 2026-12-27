"use strict";
const vscode = require("vscode");
const labels = require("./labels");
const { makeIndex } = require("./types");
const { analyzeStack, format } = require("./stack");
const analyze = require("./structures").analyze;
const settings = (doc) => vscode.workspace.getConfiguration("csaForth", doc.uri);

function createView(context, parse, importedFiles) {
  const changed = new vscode.EventEmitter();
  let cache = new WeakMap(),
    generation = 0;
  function refresh() {
    cache = new WeakMap();
    generation++;
    changed.fire();
  }
  context.subscriptions.push(
    changed,
    vscode.workspace.onDidChangeTextDocument((e) => {
      if (e.document.languageId === "csa-forth") refresh();
    }),
    vscode.workspace.onDidCloseTextDocument((d) => {
      if (d.languageId === "csa-forth") refresh();
    }),
    vscode.workspace.onDidChangeConfiguration((e) => {
      if (e.affectsConfiguration("csaForth")) refresh();
    }),
    vscode.commands.registerCommand("csa-forth.toggleStack", async () => {
      const config = settings(vscode.window.activeTextEditor?.document || {});
      const mode = config.get("stackHints", "line");
      if (mode !== "off") await context.workspaceState.update("lastMode", mode);
      await config.update(
        "stackHints",
        mode === "off" ? context.workspaceState.get("lastMode", "line") : "off",
        vscode.workspace.workspaceFolders?.length
          ? vscode.ConfigurationTarget.Workspace
          : vscode.ConfigurationTarget.Global,
      );
    }),
  );
  async function model(doc, token) {
    const saved = cache.get(doc);
    if (saved?.version === doc.version) return saved;
    const file = parse(doc),
      g = generation;
    const imports = await importedFiles(file, token);
    if (token.isCancellationRequested || doc.version !== file.version) return;
    const types = makeIndex(file, imports);
    const stack = analyzeStack(file, imports, types, labels.getNames(context, doc));
    const marks = new Map(analyze(file.tokens).map((x) => [x.start, x]));
    for (const [k, v] of types.marks) marks.set(k, v);
    const value = {
      file,
      imports,
      version: file.version,
      types,
      stack,
      marks: [...marks.values()].sort((a, b) => a.start - b.start),
    };
    if (g === generation) cache.set(doc, value);
    return value;
  }
  const { help: stackHelp } = require("./layout");
  function describe(def) {
    if (!def) return;
    const doc = def.file?.document,
      t = def.token;
    const location = t
      ? new vscode.Location(doc.uri, new vscode.Range(doc.positionAt(t.start), doc.positionAt(t.end)))
      : undefined;
    let description = def.description;
    if (def.fields?.size) description += " Поля — " + [...def.fields.keys()].join(", ") + ".";
    return { signature: def.signature, description, location };
  }
  const hints = {
    onDidChangeInlayHints: changed.event,
    async provideInlayHints(doc, range, token) {
      const config = settings(doc),
        mode = config.get("stackHints", "line");
      if (mode === "off" || require("./column").enabled(config)) return [];
      const view = await model(doc, token);
      if (!view || token.isCancellationRequested) return [];
      const showR = config.get("returnStack", true),
        max = config.get("maxItems", 0) || Infinity;

      const result = [];
      // Line mode keeps code intact. The inspector exposes all intermediate steps.
      const values =
        mode === "word"
          ? view.stack.steps
          : view.stack.steps.filter((rec) => view.stack.lines.get(doc.positionAt(rec.end).line) === rec);
      for (const rec of values) {
        if (token.isCancellationRequested) return [];
        const pos = doc.positionAt(rec.end);
        if (!range.contains(pos)) continue;
        if (!rec.after && !rec.note) continue;
        const compact = config.get("compact", false);
        const label = rec.note
          ? [new vscode.InlayHintLabelPart("? " + rec.note)]
          : labels.parts(doc, rec, showR, max, compact);

        const hint = new vscode.InlayHint(pos, label);
        hint.paddingLeft = true;
        hint.paddingRight = mode === "word" || view.stack.lines.get(pos.line) !== rec;
        hint.tooltip = stackHelp(
          rec,
          doc,
          mode === "line" && view.stack.lines.get(pos.line) === rec
            ? view.stack.perLine.get(pos.line)
            : undefined,
        );
        result.push(hint);
      }
      return result;
    },
  };
  return { model, refresh, changed, hints, describe, stackHelp, settings };
}
module.exports = { createView };
