"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs"),
  path = require("node:path");
const {
  Doc,
  run,
  hover,
  jump,
  complete,
  provider,
  token,
  settings,
  commands,
  store,
  inputs,
  messages,
  inlays,
  activate,
} = require("./setup");
const lenses = (d) => provider.CodeLens.provideCodeLenses(d, token);
const invoke = (cmd) => commands[cmd.command](...cmd.arguments);
const rename = async (doc, off, name) =>
  (await provider.Rename.provideRenameEdits(doc, doc.positionAt(off), name, token)).changes;
async function main() {
  require("./lint");
  require("./documentation");
  await require("./annotations")();
  await require("./editor")();
  await require("./forth2")();
  await require("./functions")();
  await require("./panel")();
  await require("./loops")();
  await require("./memory")();
  store.clear();
  const dir = path.resolve(__dirname, "../examples");
  const source = fs.readFileSync(path.join(dir, "demo.fth"), "utf8").replace(/\r/g, "");
  const d = new Doc(path.join(dir, "demo.fth"), source);
  const start = source.indexOf("swap 10 << +", source.indexOf(": demo"));
  const end = start + "swap 10 << +".length;
  d.select(start, end);
  const before = await lenses(d);
  assert.deepEqual(
    before.map((x) => x.command.title),
    ["Rename"],
  );
  assert.equal(before[0].range.start.line, d.positionAt(start).line);
  const h = await inlays(d);
  let hint = h.find((x) => x.position.line === d.positionAt(start).line);
  assert.match(hint.tooltip.value, /По шагам/);
  assert.match(hint.tooltip.value, /swap/);
  assert.match(hint.tooltip.value, /reg \+ \(id << 10\)/);
  await invoke(before[0].command); // cancelling does nothing
  assert.equal(store.size, 0);
  require("./setup").api.window.showQuickPick = async (entries) => entries[0];
  inputs.push("addr");
  await invoke(before[0].command);
  assert.equal(store.size, 1);
  assert.equal(d.getText(), source);
  const lineno = d.positionAt(start).line;
  let hints = new Map(await run(d));
  assert.equal(hints.get(lineno), "[ addr ]");
  assert.equal(hints.get(lineno + 1), "[ addr ]  R[ addr ]");
  assert.equal(hints.get(lineno + 3), "[ addr ]");
  assert.match(await hover(d, end - 1), /addr = \(reg \+ \(id << 10\)\)/);
  assert.deepEqual(
    (await lenses(d)).map((x) => x.command.title),
    ["Rename", "Reset Name"],
  );
  assert.match(
    hints.get(d.positionAt(source.indexOf("swap 10 << +", source.indexOf(": write"))).line),
    /reg \+/,
  );
  activate(); // reload with the same workspace storage
  assert.equal(new Map(await run(d)).get(lineno), "[ addr ]");
  const stale = (await lenses(d))[0].command;
  d.update("\n" + source.replaceAll("swap 10", "swap    10"));
  assert.equal(new Map(await run(d)).get(lineno + 1), "[ addr ]");
  await invoke(stale);
  assert(messages.at(-1).includes("устарела"));
  d.update(source.replaceAll("swap 10", "swap 11"));
  assert.match(new Map(await run(d)).get(lineno), /<< 11/);
  d.update(source);
  d.select(start, end);
  await invoke((await lenses(d))[1].command);
  assert.equal(store.size, 0);
  d.select(end);
  assert.deepEqual(await lenses(d), []);
  inputs.push("offset");
  await commands["csa-forth.nameResult"]();
  assert.equal(new Map(await run(d)).get(lineno), "[ offset ]");
  await commands["csa-forth.resetResult"]();
  assert.equal(store.size, 0);
  const writeLine = d.positionAt(source.indexOf("swap 10 << +", source.indexOf(": write"))).line;
  hint = (await inlays(d)).find((h) => h.position.line === writeLine);
  const val = hint.label.find((part) => part.value === "value");
  inputs.push("data");
  await invoke(val.command);
  assert.equal(new Map(await run(d)).get(writeLine + 1), "[ data ]");
  const after = await run(d, "word");
  assert(after.length > (await run(d)).length);
  assert.deepEqual(await run(d, "off"), []);
  settings.selectionActions = false;
  d.select(start, end);
  assert.deepEqual(await lenses(d), []);
  settings.selectionActions = true;
  const local = source.indexOf("pgtbl.addr");
  const changes = await rename(d, local, "table");
  assert.equal(changes.length, 2);
  assert.equal(changes[1][1], d.positionAt(local).line);
  assert.equal((await rename(d, local + 6, "base")).length, 2);
  assert.equal((await rename(d, source.indexOf("value id reg"), "new_value")).length, 1);
  assert.equal((await rename(d, source.indexOf(": get_addr") + 3, "get_base")).length, 2);
  assert.equal((await rename(d, source.indexOf("struct PgTBL") + 8, "Page")).length, 4);
  assert.equal(await jump(d, local + 6), d.positionAt(source.indexOf("cell addr")).line);
  assert.deepEqual((await complete(d, local + 6)).sort(), ["pgtbl.addr", "pgtbl.level"]);
  await assert.rejects(rename(d, local + 6, "level"), /поле/);
  await assert.rejects(rename(d, local, "swap"), /встроенным/);
  await assert.rejects(rename(d, local, "bad.name"), /Недопустимое/);
  const defs = new Doc(
    "/test/lib.fth",
    "struct Pair cell x endstruct\nPair obj\n: fetch ( -- x ) obj.x @ ;",
  );
  const other = new Doc(
    "/test/client.fth",
    '#include "lib.fth"\n: show ( -- ) lib.fetch . lib.obj.x @ . ;\n\\ lib.fetch\n." lib.fetch"',
  );
  const third = new Doc(
    "/test/third.fth",
    '#include "lib.fth"\nusenamespace lib\n: test ( -- ) fetch . ;',
  );
  const shadow = new Doc(
    "/test/local.fth",
    ": fetch ( -- x ) 0 ;\nstruct Rec cell x endstruct\nRec obj\nobj.x @ drop",
  );
  assert.equal((await rename(other, other.text.indexOf("fetch"), "load_x")).length, 3);
  assert.equal((await rename(defs, defs.text.indexOf("cell x") + 5, "a")).length, 3);
  assert.equal((await rename(shadow, shadow.text.indexOf("fetch"), "get_it")).length, 1);
  assert.equal(
    (await provider.DocumentSymbol.provideDocumentSymbols(d, token)).find((x) => x.name === "PgTBL")
      .children.length,
    2,
  );
  const errors = new Doc(
    "/test/fail.fth",
    ": too_few ( x -- ) ! ;\n: unbalanced ( a f -- ) if drop then ;\n: leftover ( a -- ) dup ;",
  );
  assert.equal((await run(errors)).filter((x) => x[1].startsWith("?")).length, 3);
  console.log(
    "PASS · selection actions, labels, persistence, stack propagation, scopes, cross-file rename, conflicts, outline, diagnostics",
  );
}
main().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});

