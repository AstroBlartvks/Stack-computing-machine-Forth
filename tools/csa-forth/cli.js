#!/usr/bin/env node
"use strict";
const fs = require("node:fs"),
  path = require("node:path"),
  { document, model, lint } = require("./lint"),
  { parse } = require("./parser"),
  { format } = require("./format");
const args = process.argv.slice(2),
  has = (x) => args.includes(x);
const usage =
  "node cli.js [--strict] [--fail-on-stubs] [--errors-only] [--json] [--check-format | --write] file.fth | directory ...";
if (has("--help")) {
  console.log(usage);
  process.exit(0);
}
const files = new Set(),
  results = [];
function visit(p) {
  const stat = fs.statSync(p);
  if (!stat.isDirectory()) {
    files.add(path.resolve(p));
    return;
  }
  for (const x of fs.readdirSync(p, { withFileTypes: true })) {
    if (x.isSymbolicLink() || x.name.startsWith(".") || x.name === "node_modules") continue;
    if (x.isDirectory() || /\.fth$/i.test(x.name)) visit(path.join(p, x.name));
  }
}
function load(file, imports, seen) {
  const doc = document(fs.readFileSync(file, "utf8"), file);
  seen.add(fs.realpathSync(file));
  for (const tok of parse(doc).includes) {
    const child = path.resolve(path.dirname(file), tok.value.replace(/^"|"$/g, "").replace(/\\/g, "/"));
    if (!fs.existsSync(child)) {
      results.push({
        file,
        code: "E008",
        level: "error",
        message: "Не найден " + tok.value,
        ...doc.positionAt(tok.start),
      });
      continue;
    }
    if (seen.has(fs.realpathSync(child))) continue;
    const name = path.parse(child).name;
    if (!imports.has(name)) imports.set(name, parse(load(child, imports, seen)));
  }
  return doc;
}
try {
  for (const arg of args) {
    if (!arg.startsWith("--")) visit(arg);
    else if (
      !["--fail-on-stubs", "--errors-only", "--strict", "--json", "--write", "--check-format"].includes(
        arg,
      )
    )
      throw Error("Неизвестный параметр " + arg);
  }
  if (!files.size || (has("--write") && has("--check-format"))) throw Error(usage);
  const formatting = has("--write") || has("--check-format");
  if (formatting && (has("--fail-on-stubs") || has("--strict"))) throw Error(usage);
  let changed = 0;
  for (const file of files) {
    const imports = new Map();
    if (formatting) {
      const doc = document(fs.readFileSync(file, "utf8"), file);
      const s = format(doc.getText());
      if (s !== doc.getText()) {
        if (has("--write")) {
          fs.writeFileSync(file, s);
          changed++;
        } else
          results.push({
            file,
            line: 0,
            character: 0,
            level: "error",
            code: "F001",
            message: "Отличается форматирование.",
          });
      }
      continue;
    }
    const doc = load(file, imports, new Set());
    for (const item of lint(model(doc, imports), { strict: has("--strict") })) {
      if (item.code === "W009" && has("--fail-on-stubs")) item.level = "error";
      if (!has("--errors-only") || item.level === "error") results.push({ file, ...item });
    }
  }
  if (has("--json")) console.log(JSON.stringify(results, null, 2));
  else if (has("--write")) console.log(files.size + " files, " + changed + " formatted");
  else {
    for (const x of results)
      console.log(
        path.relative(process.cwd(), x.file) +
          ":" +
          (x.line + 1) +
          ":" +
          (x.character + 1) +
          " " +
          x.code +
          " " +
          x.message,
      );
    if (formatting) console.log(files.size + " files, " + results.length + " need formatting");
    else if (has("--errors-only"))
      console.log(files.size + " files, " + results.length + " errors (warnings and hints hidden)");
    else
      console.log(
        files.size +
          " files, " +
          results.filter((x) => x.level === "error").length +
          " errors, " +
          results.filter((x) => x.level === "warning").length +
          " warnings, " +
          results.filter((x) => x.level === "hint").length +
          " hints",
      );
  }
  if (results.some((x) => x.level === "error")) process.exitCode = 1;
} catch (err) {
  console.error(err.message);
  process.exitCode = 2;
}
