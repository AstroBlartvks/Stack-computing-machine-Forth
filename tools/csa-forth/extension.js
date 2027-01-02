"use strict";

const path = require("node:path").posix;
const vscode = require("vscode");
const builtins = require("./builtins.json");
const { createView } = require("./ui");
const semanticKinds = ["struct", "type", "variable", "property", "number", "keyword"];
const semanticModifiers = ["declaration"];
const semanticLegend = new vscode.SemanticTokensLegend(semanticKinds, semanticModifiers);
const jump = "csa-forth.openDefinition";

const { parse } = require("./parser");
function range(document, token) {
  return new vscode.Range(document.positionAt(token.start), document.positionAt(token.end));
}

function includeUri(document, token) {
  const filename = token.value.replace(/^"|"$/g, "").replace(/\\/g, "/");
  const uri = document.uri;
  const absolute = /^[a-z]:\//i.test(filename) ? "/" + filename : filename;
  return uri.with({ path: path.resolve(path.dirname(uri.path), absolute), query: "", fragment: "" });
}

async function importedFiles(entry, cancellation) {
  const modules = new Map();
  modules.missing = [];
  const visited = new Set([entry.document.uri.toString()]);

  async function visit(file) {
    for (const token of file.includes) {
      if (cancellation.isCancellationRequested) return;
      const uri = includeUri(file.document, token);
      if (visited.has(uri.toString())) continue;
      visited.add(uri.toString());
      try {
        const child = parse(await vscode.workspace.openTextDocument(uri));
        const namespace = path.basename(uri.path, path.extname(uri.path));
        if (!modules.has(namespace)) {
          modules.set(namespace, child);
          await visit(child);
        }
      } catch {
        if (file === entry) modules.missing.push(token);
      }
    }
  }
  await visit(entry);
  return modules;
}

async function resolve(file, token, cancellation) {
  const name = token.value;
  if (token.definition) return token.definition;
  if (file.words.has(name)) return file.words.get(name);

  const modules = await importedFiles(file, cancellation);
  for (let dot = name.lastIndexOf("."); dot > 0; dot = name.lastIndexOf(".", dot - 1)) {
    const definition = modules.get(name.slice(0, dot))?.words.get(name.slice(dot + 1));
    if (definition) return definition;
  }
  const matches = file.namespaces
    .filter((entry) => entry.offset < token.start)
    .map((entry) => modules.get(entry.name)?.words.get(name))
    .filter(Boolean);
  const unique = [...new Set(matches)];
  return unique.length === 1 ? unique[0] : undefined;
}

function builtinInfo(name) {
  if (name === "1=") {
    return [
      "1 =",
      "Сравнение с единицей записывается двумя токенами. Отдельное слово 1= пока отсутствует в трансляторе Lab 4.",
    ];
  }
  return Object.hasOwn(builtins, name)
    ? builtins[name]
    : Object.hasOwn(builtins, name.toLowerCase())
      ? builtins[name.toLowerCase()]
      : undefined;
}

async function definitionAt(document, position, cancellation) {
  const file = parse(document);
  const offset = document.offsetAt(position);
  const token = file.tokens.find((part) => part.start <= offset && offset < part.end);
  if (!token || /^[\\(]/.test(token.value)) return {};
  if (file.includes.includes(token)) {
    const uri = includeUri(document, token);
    const included = await vscode.workspace.openTextDocument(uri).catch(() => undefined);
    if (!included) return { token };
    const start = new vscode.Position(0, 0);
    return {
      token,
      definition: { signature: "#include " + token.value, location: new vscode.Location(uri, start) },
    };
  }
  if (/^(?:[.S]?"|\d|[+-]\d)/.test(token.value) && !builtinInfo(token.value)) return {};
  return { token, definition: await resolve(file, token, cancellation) };
}

function documentation(signature, description, location) {
  const contents = new vscode.MarkdownString();
  contents.appendCodeblock(signature, "csa-forth");
  if (description) contents.appendText(description);
  if (location) {
    const target = location.range.start;
    const args = encodeURIComponent(
      JSON.stringify([location.uri.toString(), target.line, target.character]),
    );
    contents.isTrusted = { enabledCommands: [jump] };
    contents.appendMarkdown("\n\n[Перейти к определению](command:" + jump + "?" + args + ")");
  }
  return contents;
}

function activate(context) {
  const selector = "csa-forth";
  const ui = createView(context, parse, importedFiles);
  require("./labels").register(context, ui);
  require("./symbols").register(context, ui);
  require("./panel").register(context, ui);
  require("./column").register(context, ui);
  require("./editorTools").register(context, ui);
  context.subscriptions.push(
    vscode.languages.registerInlayHintsProvider(selector, ui.hints),
    vscode.commands.registerCommand(jump, async (uri, line, character) => {
      if (
        typeof uri !== "string" ||
        !Number.isSafeInteger(line) ||
        line < 0 ||
        !Number.isSafeInteger(character) ||
        character < 0
      )
        return;
      const target = vscode.Uri.parse(uri);
      const document = await vscode.workspace.openTextDocument(target);
      const point = document.validatePosition(new vscode.Position(line, character));
      await vscode.window.showTextDocument(document, { selection: new vscode.Range(point, point) });
    }),
    vscode.languages.registerDocumentSemanticTokensProvider(
      selector,
      {
        onDidChangeSemanticTokens: ui.changed.event,
        async provideDocumentSemanticTokens(document, cancellation) {
          const view = await ui.model(document, cancellation);
          if (!view) return;
          const builder = new vscode.SemanticTokensBuilder(semanticLegend);
          for (const item of view.marks) {
            if (cancellation.isCancellationRequested) return;
            const pos = document.positionAt(item.start);
            builder.push(
              pos.line,
              pos.character,
              item.length,
              semanticKinds.indexOf(item.kind),
              item.declaration ? 1 : 0,
            );
          }
          return builder.build();
        },
      },
      semanticLegend,
    ),
    vscode.languages.registerDefinitionProvider(selector, {
      async provideDefinition(document, position, cancellation) {
        const view = await ui.model(document, cancellation);
        const offset = document.offsetAt(position);
        const tok = parse(document).tokens.find((t) => t.start <= offset && offset < t.end);
        const target = tok && ui.describe(view?.types.at(offset, tok));
        if (target?.location) return target.location;
        const { definition } = await definitionAt(document, position, cancellation);
        return definition?.location;
      },
    }),
    vscode.languages.registerHoverProvider(selector, {
      async provideHover(document, position, cancellation) {
        const view = await ui.model(document, cancellation);
        if (!view || cancellation.isCancellationRequested) return;
        const offset = document.offsetAt(position);
        const token = parse(document).tokens.find((t) => t.start <= offset && offset < t.end);
        if (!token || /^[\\(]/.test(token.value)) return;
        let info = builtinInfo(token.value);
        if (token.value === "ecall") {
          const file = parse(document);
          const comment = require("./annotations").adjacent(file, file.tokens.indexOf(token));
          if (require("./stack").signature(comment))
            info = ["ecall " + comment, "Эффект задан комментарием для этого вызова."];
        }
        let definition = ui.describe(view.types.at(offset, token));
        if (!definition && (!info || parse(document).words.has(token.value)))
          definition = (await definitionAt(document, position, cancellation)).definition;
        if (cancellation.isCancellationRequested) return;
        const parts = [];
        const rec = view.stack.records.get(token.start);
        if (rec?.call) {
          const inputs = [...(rec.call.types || rec.call.input), "xt"];
          info = ["( " + inputs.join(" ") + " -- " + rec.call.output.join(" ") + " )",
            "Эффект вызова с учётом адреса слова на вершине стека."];
        }
        if (rec && ui.settings(document).get("stackHover", true))
          parts.push(
            ui.stackHelp(
              rec,
              document,
              require("./column").enabled(ui.settings(document)) &&
                view.stack.lines.get(position.line) === rec
                ? view.stack.perLine.get(position.line)
                : undefined,
            ),
          );
        if (definition)
          parts.push(documentation(definition.signature, definition.description, definition.location));
        else if (info)
          parts.push(
            documentation(info[0].startsWith("(") ? token.value + " " + info[0] : info[0], info[1]),
          );
        if (parts.length) return new vscode.Hover(parts, range(document, token));
      },
    }),
    vscode.languages.registerCompletionItemProvider(
      selector,
      {
        async provideCompletionItems(document, position, cancellation) {
          const file = parse(document);
          const offset = document.offsetAt(position);
          const token = file.tokens.find((part) => part.start <= offset && offset <= part.end);
          if (token && /^(?:[\\(]|[.S]?")/.test(token.value)) return;
          const prefix = /\S*$/.exec(
            document.lineAt(position.line).text.slice(0, position.character),
          )[0];
          if (!prefix) return;
          const edit = new vscode.Range(document.positionAt(offset - prefix.length), position);
          const items = new Map();
          function add(label, signature, description, kind) {
            if (!label.toLowerCase().startsWith(prefix.toLowerCase())) return;
            const item = new vscode.CompletionItem(label, kind);
            item.detail = signature;
            item.documentation = documentation(signature, description);
            item.range = edit;
            items.set(label, item);
          }
          const kinds = vscode.CompletionItemKind;
          const view = await ui.model(document, cancellation);
          if (!view || cancellation.isCancellationRequested) return;
          if (prefix.startsWith("#")) add("#lang FORTH2", "#lang FORTH2", "Версия языка текущего файла.", kinds.Keyword);
          if (file.modern) {
            for (const [label, detail] of Object.entries({
              "let": "let имя", "local": "local Тип имя", "typedef": "typedef Тип Имя",
              "as": "as Тип", "ptr<>": "ptr<Тип>", "stackptr<>": "stackptr<Тип>",
              "sp@": "( -- esp )", "sp!": "( esp -- )", "lsp@": "( -- lsp )",
              "fn": "typedef fn {: Тип -- Тип :} Имя",
              "load8": "( addr -- byte )", "load16": "( addr -- half )",
              "store8": "( byte addr -- )", "store16": "( half addr -- )",
              "sload8": "( addr -- byte )", "sload16": "( addr -- half )",
              "sstore8": "( byte addr -- )", "sstore16": "( half addr -- )",
              "sload": "( -- value )", "sstore": "( value -- )",
              "#ignore signature": "Пропустить проверку сигнатуры следующего слова",
              "#ignore stack_associate": "Вывести результаты по телу следующего слова"
            })) add(label, detail, detail, kinds.Keyword);
          }
          for (const [label, info] of Object.entries(builtins)) add(label, ...info, kinds.Keyword);
          for (const [label, def] of file.words)
            add(label, def.signature, def.description, kinds.Function);
          const modules = await importedFiles(file, cancellation);
          for (const [namespace, module] of modules) {
            const opened = file.namespaces.some(
              (entry) => entry.name === namespace && entry.offset < offset,
            );
            for (const [label, def] of module.words) {
              add(namespace + "." + label, def.signature, def.description, kinds.Function);
              if (opened) add(label, def.signature, def.description, kinds.Function);
            }
          }
          for (const [label, d] of view.types.complete(prefix, offset - prefix.length)) {
            const kind =
              d.kind === "property" ? kinds.Field : d.kind === "struct" ? kinds.Struct : kinds.Variable;
            add(label, d.signature, d.description, kind);
          }
          const shorthand = prefix.split(".")[0];
          const target = require("./annotations").aliases(file, offset).get(shorthand);
          if (target && prefix.includes(".") && !view.types.root.lookup(shorthand, offset)) {
            const expanded = target + prefix.slice(shorthand.length);
            for (const [full, field] of view.types.complete(expanded, offset - prefix.length)) {
              const short = shorthand + full.slice(target.length);
              if (items.has(short) || !short.toLowerCase().startsWith(prefix.toLowerCase())) continue;
              add(short, full, "Вставить " + full, kinds.Field);
              items.get(short).insertText = full;
            }
          }
          return [...items.values()];
        },
      },
      ".",
    ),
  );
}

module.exports = { activate };

