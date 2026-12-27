"use strict";
const path = require("node:path"),
  fs = require("node:fs"),
  assert = require("node:assert/strict");
const { Doc, inlays, api, commands, inputs, messages, settings } = require("./setup");
const tick = () => new Promise((r) => setImmediate(r));
module.exports = async function testPanel() {
  const source = fs.readFileSync(path.resolve(__dirname, "../examples/stack.fth"), "utf8");
  const d = new Doc("/examples/stack.fth", source);
  const hints = await inlays(d);
  assert(!hints.some((h) => h.label.some((p) => p.value.includes("…"))));
  const large = new Doc(
    "/examples/long.fth",
    ": long ( wide -- value )\n  " + "1 + ".repeat(48) + "\n;",
  );
  const expr = (await inlays(large))[0].label.find((p) => p.value.includes("wide")).value;
  assert.equal(expr.split("+").length, 49);
  assert(!expr.includes("…"));
  const many = new Doc("/examples/deep.fth", ": deep ( a b c d e f g h -- a b c d e f g h )\n  nop\n;");
  assert((await inlays(many))[0].label.some((p) => p.value === "a"));
  let view, receive, snapshot, dispose;
  api.ViewColumn = { Beside: 2 };
  api.TextEditorRevealType = { InCenterIfOutsideViewport: 1 };
  api.Selection = api.Range;
  api.window.createWebviewPanel = () =>
    (view = {
      visible: true,
      reveal() {},
      onDidDispose: (fn) => (dispose = fn),
      onDidChangeViewState() {},
      webview: { onDidReceiveMessage: (fn) => (receive = fn), postMessage: (data) => (snapshot = data) },
    });
  const pos = source.indexOf("swap -") + "swap ".length;
  d.select(pos);
  api.window.visibleTextEditors = [api.window.activeTextEditor];
  api.window.activeTextEditor.revealRange = () => {};
  commands["csa-forth.showStack"]();
  await tick();
  await receive({ type: "ready" });
  await tick();
  const post = async (data) => {
    await receive({ revision: snapshot.revision, ...data });
    await tick();
  };
  assert.equal(snapshot.word, "split_tail");
  assert.equal(snapshot.ops[snapshot.active], "-");
  assert.deepEqual(snapshot.after.d, ["((size + ptr) + Block.size)", "(@(b.block_size) - size)"]);
  assert.equal(snapshot.before.d.length, 3);
  assert(view.webview.html.includes("Content-Security-Policy"));
  const sample = { data: snapshot, html: view.webview.html };
  await post({ type: "prev" });
  assert.equal(snapshot.ops[snapshot.active], "swap");
  await post({ type: "mode", value: "line" });
  assert.equal(snapshot.before.d[0], "size");
  assert.equal(snapshot.after.d[1], "(@(b.block_size) - size)");
  await post({ type: "next" });
  assert.equal(snapshot.line, 19);
  await post({ type: "op", index: 0 });
  assert.equal(snapshot.mode, "word");
  assert.equal(snapshot.after.d.at(-1), "Block.size");
  assert.equal(snapshot.after.d.length, 3);
  await post({ type: "prev", revision: -5 });
  assert.equal(snapshot.line, 19);
  api.commands.executeCommand = (id, ...args) => commands[id](...args);
  const same = new Doc("/test/equal.fth", ": equal ( x -- out ) dup + ;");
  same.select(same.text.indexOf("+"));
  commands["csa-forth.showStack"]();
  await tick();
  assert.equal(snapshot.after.d[0], "(x + x)");
  inputs.push("right");
  await post({ type: "rename", bank: "d", depth: 0, selection: { start: 5, end: 6 } });
  await post({ type: "ready" });
  assert.equal(snapshot.after.d[0], "(x + right)");
  assert.equal(snapshot.replacements[0].path, "3");
  await post({ type: "rename", bank: "d", depth: 0, selection: { start: 5, end: 7 } });
  assert.match(messages.pop(), /целый операнд/);
  await post({ type: "reset", bank: "d", depth: 0, path: "3" });
  await post({ type: "ready" });
  assert.equal(snapshot.after.d[0], "(x + x)");
  dispose();
  console.log(
    "PASS · full expressions, alignment, stack panel, line/instruction navigation, stale messages",
  );
  return sample;
};
