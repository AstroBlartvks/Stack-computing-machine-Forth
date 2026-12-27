"use strict";
const vscode = require("vscode");
const builtins = require("./builtins.json");
const ident = /^[\p{L}_][\p{L}\p{N}_]*$/u;
const reserved = new Set([
  "assign",
  "mstatus",
  "mepc",
  "mtvec",
  "mscratch",
  "mcause",
  "ptbr",
  "mtval",
  "true",
  "false",
]);
const span = (doc, start, length) =>
  new vscode.Range(doc.positionAt(start), doc.positionAt(start + length));
const key = (doc, start) => doc.uri.toString() + "#" + start;
function rawSymbols(view) {
  const { file, types, imports } = view,
    doc = file.document;
  const entries = [];
  // Match by declaration location, not by spelling. This separates duplicate
  // field names, same-named locals and qualified imported functions.
  for (const { start, length, def } of types.refs.values()) {
    if (!def.token || !length) continue;
    entries.push({
      name: def.name,
      start,
      length,
      kind: def.kind,
      local: def.start !== undefined,
      origin: def.file.document,
      key: key(def.file.document, def.token.start),
    });
  }
  const add = (start, length, def, owner) => {
    if (!def || !owner) return;
    const target = owner.document.offsetAt(def.location.range.start);
    entries.push({
      name: def.name,
      start,
      length,
      kind: "word",
      origin: owner.document,
      key: key(owner.document, target),
    });
  };
  for (let i = 0; i < file.tokens.length; i++) {
    const t = file.tokens[i],
      v = t.value;
    if (v.startsWith("(")) {
      if (!file.tokens[i - 1]?.definition?.signature.startsWith(": ") || !v.includes("--")) continue;
      for (const m of v.matchAll(/[^\s(),]+/gu)) {
        if (m[0] === "--") continue;
        entries.push({
          name: m[0],
          start: t.start + m.index,
          length: m[0].length,
          kind: "argument",
          local: true,
          origin: doc,
          key: key(doc, t.start) + "/" + m[0],
        });
      }
      continue;
    }
    if (
      /^[\\"]/.test(v) ||
      types.refs.has(t.start) ||
      types.access.has(t.start) ||
      file.includes.includes(t) ||
      file.tokens[i - 1]?.value === "usenamespace" ||
      file.tokens[i - 1]?.value.toLowerCase() === "[char]"
    )
      continue;
    const def = t.definition || file.words.get(v);
    if (def) {
      add(t.start, v.length, def, file);
      continue;
    }
    const dot = v.indexOf(".");
    if (dot > 0) {
      const f = imports.get(v.slice(0, dot)),
        n = v.slice(dot + 1);
      if (f) add(t.start + dot + 1, n.length, f.words.get(n), f);
    } else {
      const matches = new Set(
        file.namespaces
          .filter((x) => x.offset < t.start)
          .map((x) => imports.get(x.name))
          .filter((x) => x?.words.has(v)),
      );
      if (matches.size === 1) {
        const f = [...matches][0];
        add(t.start, v.length, f.words.get(v), f);
      }
    }
  }
  return entries;
}
function symbols(view) {
  if (!view.symbols) view.symbols = rawSymbols(view);
  return view.symbols;
}
function hit(view, pos) {
  const offset = view.file.document.offsetAt(pos);
  return (
    symbols(view).find((x) => offset >= x.start && offset < x.start + x.length) ||
    symbols(view).find((x) => offset === x.start + x.length)
  );
}
function checkName(target, name) {
  if (
    !ident.test(name) &&
    !(["argument", "word"].includes(target.kind) && /^[\p{L}_][\p{L}\p{N}_?-]*$/u.test(name))
  )
    throw new Error("Недопустимое имя для этого символа.");
  if (
    target.kind !== "argument" &&
    (Object.hasOwn(builtins, name.toLowerCase()) || reserved.has(name.toLowerCase()))
  )
    throw new Error("Это имя занято встроенным словом или регистром.");
  if (target.kind === "property" && /^(size|align|offset|count)$/.test(name))
    throw new Error("Имя зарезервировано для свойств разметки.");
}
async function* projectViews(view, target, ui, token) {
  const doc = view.file.document;
  yield view;
  if (target.local) return;
  const folder = vscode.workspace.getWorkspaceFolder(doc.uri);
  const origin = vscode.workspace.getWorkspaceFolder(target.origin.uri);
  if (folder && folder.uri.toString() !== origin?.uri.toString())
    throw new Error("Определение вне открытой папки. Открой проект с исходниками.");
  const files = new Map();
  if (folder) {
    const paths = await vscode.workspace.findFiles(
      new vscode.RelativePattern(folder, "**/*.fth"),
      "**/{.git,node_modules,sim_build,.venv}/**",
      undefined,
      token,
    );
    for (const uri of paths) files.set(uri.toString(), uri);
  }
  for (const d of vscode.workspace.textDocuments) {
    if (d.languageId !== "csa-forth") continue;
    const inside =
      folder && vscode.workspace.getWorkspaceFolder(d.uri)?.uri.toString() === folder.uri.toString();
    if (inside || (!folder && d.uri.toString() === target.origin.uri.toString()))
      files.set(d.uri.toString(), d.uri);
  }
  for (const [id, uri] of files) {
    if (token.isCancellationRequested) return;
    if (id === doc.uri.toString()) continue;
    const other = await vscode.workspace.openTextDocument(uri);
    if (!other.getText().includes(target.name)) continue;
    const model = await ui.model(other, token);
    if (!model && !token.isCancellationRequested)
      throw new Error("Файл изменился во время поиска. Повтори команду.");
    if (model) yield model;
  }
}
function checkCollision(view, target, name, uses) {
  if (target.kind === "argument") {
    if (
      symbols(view).some(
        (s) =>
          s.kind === "argument" &&
          s.name === name &&
          s.key.split("/").slice(0, -1).join("/") === target.key.split("/").slice(0, -1).join("/"),
      )
    )
      throw new Error("В сигнатуре уже есть такое имя.");
    return;
  }
  const ref = view.types.refs.get(uses[0].start)?.def;
  if (target.kind === "property") {
    // The declaring structure owns its field namespace.
    if (ref?.parent?.fields.has(name)) throw new Error("У структуры уже есть такое поле.");
    return;
  }
  const { root } = view.types;
  if (
    view.file.words.has(name) ||
    root.types.has(name) ||
    root.objects.has(name) ||
    root.locals.some(
      (l) =>
        l.name === name && (!target.local || uses.some((x) => x.start >= l.start && x.start < l.stop)),
    ) ||
    uses.some((x) => root.lookup(name, x.start)) ||
    view.file.namespaces.some((n) => view.imports.get(n.name)?.words.has(name))
  )
    throw new Error("Имя «" + name + "» уже используется. Выбери другое.");
}
function register(context, ui) {
  const selector = "csa-forth";
  context.subscriptions.push(
    vscode.languages.registerRenameProvider(selector, {
      async prepareRename(doc, pos, token) {
        const view = await ui.model(doc, token);
        if (!view) return;
        const target = hit(view, pos);
        if (!target)
          throw new Error("Для подписи результата выдели выражение и выбери Rename над строкой.");
        return { range: span(doc, target.start, target.length), placeholder: target.name };
      },
      async provideRenameEdits(doc, pos, newName, token) {
        const view = await ui.model(doc, token);
        if (!view) return;
        const target = hit(view, pos);
        if (!target) return;
        const edit = new vscode.WorkspaceEdit();
        if (target.name === newName) return edit;
        checkName(target, newName);
        const versions = [];
        let found = false;
        for await (const v of projectViews(view, target, ui, token)) {
          const uses = symbols(v).filter((x) => x.key === target.key);
          if (!uses.length) continue;
          checkCollision(v, target, newName, uses);
          const d = v.file.document;
          versions.push([d, v.version]);
          if (d.uri.toString() === target.origin.uri.toString()) found = true;
          for (const ref of uses) edit.replace(d.uri, span(d, ref.start, ref.length), newName);
        }
        if (token.isCancellationRequested) return;
        if (!found || versions.some(([d, v]) => d.version !== v))
          throw new Error("Исходники изменились или определение недоступно. Повтори команду.");
        return edit;
      },
    }),
    vscode.languages.registerDocumentSymbolProvider(selector, {
      async provideDocumentSymbols(doc, token) {
        const view = await ui.model(doc, token);
        if (!view) return [];
        const items = [],
          k = vscode.SymbolKind;
        const ts = view.file.tokens;
        for (let i = 0; i < ts.length; i++) {
          const t = ts[i],
            def = t.definition;
          if (!def) continue;
          const fn = def.signature.startsWith(": "),
            start = ts[i - 1]?.start ?? t.start;
          let end = t.end;
          if (fn)
            for (let k = i + 1; k < ts.length; k++) {
              if (ts[k].value === ":") break;
              if (ts[k].value === ";") {
                end = ts[k].end;
                break;
              }
            }
          const kind = fn ? k.Function : def.signature.startsWith("variable ") ? k.Variable : k.Constant;
          items.push(
            new vscode.DocumentSymbol(
              def.name,
              fn ? def.signature.slice(def.name.length + 3) : "",
              kind,
              span(doc, start, end - start),
              span(doc, t.start, t.value.length),
            ),
          );
        }
        for (const type of view.types.root.types.values()) {
          const t = type.token,
            end =
              ts.find((x) => x.start > t.start && x.value === "endstruct")?.end ?? doc.getText().length;
          const entry = new vscode.DocumentSymbol(
            type.name,
            "struct",
            k.Struct,
            span(doc, t.start, end - t.start),
            span(doc, t.start, t.value.length),
          );
          for (const field of type.fields.values()) {
            const r = span(doc, field.token.start, field.name.length);
            entry.children.push(new vscode.DocumentSymbol(field.name, field.signature, k.Field, r, r));
          }
          items.push(entry);
        }
        return items;
      },
    }),
  );
}
module.exports = { register, rawSymbols };
