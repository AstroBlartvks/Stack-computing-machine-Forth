"use strict";
const assert = require("node:assert/strict");
const { model, document, lint } = require("../lint");
const { Doc, hover } = require("./setup");

module.exports = async () => {
  const lang = "#lang FORTH2\n";
  const op = lang + "typedef fn {: cell cell -- cell :} Op\n: add {: cell cell -- cell :} + ;\n";
  const issues = text => lint(model(document(text))).filter(x => !["W011","W012"].includes(x.code));
  for (const text of [
    ": apply ( a b xt -- res ) execute ( a b -- res ) ;",
    ": apply ( a b xt -- res ) execute ( a b xt -- res ) ;",
    ": plus ( a b -- sum ) + ; : f ( -- sum ) 1 2 ' plus execute ;",
    op + ": f {: cell x cell y Op cb -- cell :} x y cb execute ;",
    op + ": f {: cell cell Op -- cell :} execute ;",
    op + ": f {: -- cell :} ' add let cb 1 2 cb execute ;",
    op + ": f {: -- cell :} local Op cb ' add cb ! 1 2 cb @ execute ;",
    op + "struct Ops Op read endstruct Ops ops : f {: cell cell -- cell :} ops.read @ execute ;",
    op + ": f {: cell cell -- cell :} ' add execute ;",
    op + ": f {: -- Op :} ' add ; : g {: cell cell -- cell :} f execute ;",
    lang + ": f {: cell -- cell :} load8 42 store16 100 sload16 90 sstore8 0 load16 ;",
  ]) assert.deepEqual(issues(text), [], text);
  assert(issues(": f ( xt -- ) execute ;").some(x => x.code === "W008"));
  assert(issues(": f ( xt -- ) execute\n( -- ) ;").some(x => x.code === "W008"));
  assert(issues(op + ": f {: cell -- cell :} ' add execute ;").some(x => x.code === "E002"));
  assert(issues(op + ": f {: cell cell -- :} ' add execute ;").some(x => x.code === "E004"));
  const text = op + ": f {: cell cell Op -- cell :} execute ;";
  const d = new Doc("/test/functions.fth", text);
  assert.match(await hover(d, text.indexOf("execute")), /cell cell xt -- cell/);
  console.log("PASS · execute, typedef fn, FORTH1, FORTH2, load/store");
};
