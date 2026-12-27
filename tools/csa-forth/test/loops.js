"use strict";
const assert = require("node:assert/strict"),
  fs = require("node:fs"),
  path = require("node:path");
const { Doc, run, hover, commands, store, inputs, api, provider, token } = require("./setup");
module.exports = async function () {
  const source = fs.readFileSync(path.resolve(__dirname, "../examples/loops.fth"), "utf8");
  const loops = new Doc("/examples/loops.fth", source);
  const stack = new Map(await run(loops));
  const effect = (text) => stack.get(loops.positionAt(source.indexOf(text)).line);
  assert.equal(effect("swap over"), "[ (S + i)  (i + 1) ]");
  assert.equal(effect("dup used_pages"), "[ i  (@((i + used_pages)) = 0xFFFFFFFF) ]");
  assert.equal(effect("dup 1026"), "[ (i + 1) ]");
  assert.equal(effect("dup 0 >"), "[ i  (i > 0) ]");
  assert.match(await hover(loops, source.indexOf("swap over")), /Sₜ = ∑\[k=0…t−1\] iₖ/);
  assert.match(await hover(loops, source.indexOf("dup 0 >")), /iₜ = 64 − t/);
  assert.match(await hover(loops, source.indexOf("dup used_pages")), /iₜ = t/);
  const extra = new Doc(
    "/test/loop2.fth",
    [
      ": test ( ptr -- ptr )",
      "  0 >r begin r@ 31 < while",
      "  r> 1 + >r",
      "  repeat r> drop",
      ";",
      ": step ( -- n )",
      "  0 begin 2 + dup 12 = until",
      ";",
      ": noop_loop ( x -- x )",
      " begin 1 until",
      ";",
      ": nest ( -- n )",
      "  0 begin dup 2 < while",
      "  0 begin dup 3 < while 1 + repeat drop",
      "  1 + repeat",
      ";",
      ": bad_loop ( -- ) 0 begin dup while drop repeat ;",
    ].join("\n"),
  );
  const xs = new Map(await run(extra));
  assert.equal(xs.get(2), "[ ptr ]  R[ (i + 1) ]");
  assert.match(await hover(extra, extra.text.indexOf("2 + dup")), /iₜ = t · 2/);
  assert.equal(xs.get(9), "[ x ]");
  assert.equal(xs.get(14), "[ i ]");
  assert.match(xs.get(16), /Цикл меняет глубину/);
  const pick = api.window.showQuickPick;
  async function name(doc, span, choose, value) {
    const from = doc.text.indexOf(span);
    doc.select(from, from + span.length);
    api.window.showQuickPick = async (entries) => {
      const match = entries.find(choose);
      assert.ok(match, entries.map((e) => e.label + e.description).join("\n"));
      return match;
    };
    const [lens] = await provider.CodeLens.provideCodeLenses(doc, token);
    inputs.push(value);
    await commands[lens.command.command](...lens.command.arguments);
    assert.equal(inputs.length, 0);
  }
  await name(loops, "dup 0 >", (e) => e.label.startsWith("NOS"), "remaining");
  const at = loops.positionAt(source.indexOf("dup 0 >")).line;
  assert.equal(new Map(await run(loops)).get(at), "[ remaining  (i > 0) ]");
  assert.match(await hover(loops, source.indexOf("dup 0 >")), /iₜ = 64 − t/);
  await commands["csa-forth.resetResult"]();
  assert.equal(new Map(await run(loops)).get(at), "[ i  (i > 0) ]");
  const example = new Doc(
    "/test/rename.fth",
    ": read ( id reg -- addr )\n swap 10 << +\n dup >r\n drop r>\n;",
  );
  await name(example, "swap 10 << +", (e) => e.description.endsWith("· <<"), "shift");
  assert.equal(new Map(await run(example)).get(1), "[ (reg + shift) ]");
  await name(example, "dup >r", (e) => e.label.startsWith("RTOS"), "saved");
  const named = new Map(await run(example));
  assert.equal(named.get(2), "[ (reg + shift) ]  R[ saved ]");
  assert.equal(named.get(3), "[ saved ]");
  const used = new Doc("/test/consumed.fth", ": save ( n a -- )\n  1 + !\n;");
  await name(used, "1 + !", (e) => e.description.endsWith("· +"), "dest");
  assert.match(await hover(used, used.text.indexOf("1 +") + 2), /dest = \(a \+ 1\)/);
  api.window.showQuickPick = pick;
  store.clear();
  console.log(
    "PASS · symbolic loops, early exit, nested loops, sums, R, NOS, reset, intermediate results",
  );
};
