"use strict";
const assert = require("node:assert/strict");
const { model, document, lint } = require("../lint");
const { Doc, complete } = require("./setup");

module.exports = async () => {
  const lang = "#lang FORTH2\n";
  const cpu = "struct Cpu cell id cell curr endstruct\nCpu current_cpu\n";
  const all = (s, options) => lint(model(document(s)), options);
  const check = (s, options) => all(s, options).filter(x => !["W011","W012"].includes(x.code));
  const old = ": cpuid ( -- id ) current_cpu assign Cpu cpu cpu.id @ ;";
  const typed = ": mycpu {: -- ptr<Cpu> :} current_cpu ;";
  assert.deepEqual(check(lang + cpu + typed), []);
  assert.deepEqual(check(lang + cpu + typed.replace(" -- ", "\r\n --\r\n ")), []);
  assert(check(lang + ": mycpu 1 ;").some(x => x.code === "W001"));
  assert(check(": mycpu 1 ;").some(x => x.code === "W001"));
  assert(!check(cpu + old).some(x => x.code === "H008"));
  assert(!check("(\n#lang FORTH2\n)\n" + cpu + old).some(x => x.code === "H008"));
  assert(check(lang + ": f {: cell name cell -- cell :} 1 ;").some(x => x.code === "E006"));
  assert.equal(check(lang + cpu + typed + " : id {: -- cell :} mycpu assign Cpu c c.id @ ;")[0].fix.text, "let c");
  const text = lang + cpu + old;
  const [hint] = check(text);
  assert.equal(hint.code, "H008");
  assert.equal(hint.level, "hint");
  assert.equal(hint.fix.text, "let cpu");
  assert.deepEqual(check(text.slice(0,hint.start) + hint.fix.text + text.slice(hint.end)), []);
  assert.deepEqual(check(text, {ignore:["H008"]}), []);
  assert(!check(lang + "variable current_cpu\n" + old).find(x => x.code === "H008").fix);
  assert.deepEqual(check(lang + ": message {: -- :} .b' assign Cpu cpu' ; \\ assign Cpu p"), []);
  assert.deepEqual(check(lang + "#ignore signature\n: f {: -- cell :} 1 2 ;"), []);
  assert(check(lang + ": f {: -- cell :} 1 2 ;").some(x => x.code === "E004"));
  assert.deepEqual(check(lang + "#ignore stack_associate\n: f {: cell x -- cell :} x x ; : g {: -- cell :} 1 f + ;"), []);
  for (const body of [": f {: ptr<Cpu> p -- cell :} p.", ": f local Cpu p p.", ": f current_cpu let p p."]) {
    const doc = new Doc("/test/cpu" + body.length + ".fth",lang + cpu + body);
    assert((await complete(doc, doc.text.length)).includes("p.curr"));
  }
  console.log("PASS · FORTH2, W001, H008, signatures, stack effects, fields");
};
