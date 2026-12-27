"use strict";
const path = require("node:path"),
  fs = require("node:fs"),
  assert = require("node:assert/strict");
const { Doc, api, commands, settings, inlays, inputs, hover, run, store } = require("./setup");
const tick = () => new Promise((resolve) => setTimeout(resolve, 80));
module.exports = async function () {
  const src = fs.readFileSync(path.resolve(__dirname, "../examples/memory.fth"), "utf8");
  const extra = [
    ": zero ( -- ) 9 begin dup 2 < while 1 + repeat drop ;",
    ": early ( -- x ) 0 begin dup 4 < while 1 + dup 2 = if exit then repeat ;",
    ": dec ( -- n ) 64 begin dup 0 > while 1 - repeat ;",
    ": step ( -- n ) 0 begin dup 7 < while 2 + repeat ;",
    ": unusual ( -- x ) 0 begin dup 7 < while 1 - repeat ;",
    ": tab ( -- n )",
    "\t3",
    ";",
    ": long_word ( -- n )",
    " ".repeat(120) + "42",
    ";",
  ].join("\n");
  const doc = new Doc("/checks/memory.fth", src + extra);
  const number = (part) => doc.positionAt(doc.text.indexOf(part)).line;
  doc.select(doc.text.indexOf("swap 6 <<"));
  const editor = api.window.activeTextEditor;
  for (const [index, name] of [
    [0, "pg1"],
    [1, "pg0"],
  ]) {
    const hint = (await inlays(doc)).find((h) => h.position.line === number("swap 6 <<"));
    const action = hint.label.filter((p) => p.command)[index].command;
    inputs.push(name);
    await commands[action.command](...action.arguments);
  }
  const xs = new Map(await run(doc));
  assert.equal(xs.get(number("over over >")), "[ pg1  (pg0 + t)  (pg1 > (pg0 + t)) ]");
  assert.equal(xs.get(number("repeat")), "[ pg1  pg1 ]");
  assert.equal(xs.get(number("cp_ka @")), "[ i  j ]");
  assert.equal(xs.get(number("    swap @ swap !")), "[ ∅ ]");
  assert.equal(xs.get(number("2dup swap")), "[ i  j ]");
  assert.match(await hover(doc, doc.text.indexOf("begin")), /×64/);
  for (const [op, num] of [
    ["zero", 0],
    ["dec", 64],
    ["step", 4],
    ["early", null],
    ["unusual", null],
  ]) {
    const text = await hover(doc, doc.text.indexOf("begin", doc.text.indexOf(": " + op)));
    if (num === null) assert.doesNotMatch(text, /Проходы ×/);
    else assert.ok(text.includes("Проходы ×" + num), text);
  }
  const original = api.window.visibleTextEditors;
  let items;
  editor.options = { tabSize: 4 };
  editor.setDecorations = (_, result) => {
    items = result;
  };
  api.window.visibleTextEditors = [editor];
  settings.lineStyle = "column";
  settings.alignColumn = 48;
  assert.deepEqual(await inlays(doc), []);
  // Activate the same controller used by the VSIX in a visible editor.
  require("./setup").activate();
  await tick();
  const dec = (part) => items.find((x) => x.range.start.line === number(part)).renderOptions.after;
  assert.equal(dec("dup 0x").contentText, "[ pg1  (pg0 + t) ]   ·   M[pg0 + t] ← 0");
  assert.equal(dec("cp_ka @").contentText, "[ i  j ]   ·   M[cp_ka] ← M[cp_ka] + 1");
  assert.equal(dec("2dup swap").contentText, "[ i  j ]   ·   M[j] ← M[i]");
  assert.ok(dec("repeat").contentText.includes("выход"));
  for (const part of ["6 >>", "over over >", "1 +\n", "cp_ka @", "2dup swap", "\t3"]) {
    const row = dec(part),
      size = doc.lines[number(part)].replace("\t", "    ").length;
    assert.equal(row.margin, "0 0 0 " + (48 - size) + "ch");
    assert.ok(!row.contentText.startsWith(" ") && !row.contentText.includes("\u00a0"));
  }
  assert.equal(dec("  42").margin, "0 0 0 2ch");
  const mod = require(path.join(process.env.CSA_EXT || path.resolve(__dirname, ".."), "column.js"));
  assert.equal(mod.spacing({ get: (k, d) => d }, 9, 2), "0 0 0 max(2ch, calc(21vw - 9ch))");
  assert.match(await hover(doc, doc.text.indexOf("cp_ka !") + 6), /M\[cp_ka\] ← M\[cp_ka\] \+ 1/);
  settings.lineStyle = "native";
  delete settings.alignColumn;
  api.window.visibleTextEditors = original;
  store.clear();
  console.log(
    "PASS · clear_page 64, early return, countdown, zero trips, memory, global column, tabs, split, long line",
  );
};
