"use strict";
const a = require("node:assert/strict"),
  path = require("node:path");
const root = process.env.CSA_EXT || path.resolve(__dirname, "..");
const { lint, document, model } = require(path.join(root, "lint"));
const { format } = require(path.join(root, "format"));
const check = (src, opt) => lint(model(document(src)), opt);
const cases = {
  E001: ": f ( -- ) pick ;",
  E002: ": f ( -- ) drop ;",
  E003: ": f ( x -- ) if 1 then ;",
  E004: ": f ( -- ) 1 ;",
  E005: ": f ( x -- ) >r ;",
  E006: ": f ( -- ) begin repeat ;",
  E007: "struct Foo cell a endstruct Foo obj : f ( -- a ) obj.bad ;",
  W001: ": f 1 ;",
  W002: ": f ( -- a b c d e f ) 1 2 3 4 5 6 ;",
  W003: ": f ( x -- x x ) dup swap swap swap swap ;",
  W004: ": f ( -- ) exit 1 ;",
  W005: "variable ctx_bitmap;\n: init ( -- ) 1 ctx_bitmap ! ;",
  W006: "variable unused",
  W007: ": f ( -- ) begin again ;",
  W008: ": f ( -- ) ecall ;",
  W009: ": load ( ctx -- success ) ;",
  H001: ": f ( x -- x ) 1 drop dup drop ;",
  H002: ": f ( a b -- a b ) 1 drop swap swap ;",
  H003: ": f ( a b -- a b a b ) over over ;",
  H004: ": f ( -- ) 1" + " ".repeat(100) + "drop ;",
  H005: ": BadName ( -- ) ;",
  H006: ": f ( -- )\n1 drop 2 drop 3 drop\n1 drop 2 drop 3 drop\n;",
  H007: ": f ( -- ) 123 drop 123 drop ;",
};
for (const [id, s] of Object.entries(cases)) {
  const issue = check(s, { strict: true }).find((x) => x.code === id);
  a.ok(issue, id + JSON.stringify(check(s)));
  if (issue.fix) {
    const fixed = s.slice(0, issue.start) + issue.fix.text + s.slice(issue.end);
    a.deepEqual(check(fixed), []);
  }
}
a.equal(check(cases.H001, { ignore: ["H001"] }).length, 0);
const src = ':   f ( x -- )\r\nif\r\n." a  ;   b"  \\  hello  world\r\nelse\r\n1  drop\r\nthen\r\n;\r\n';
const result = format(src);
a.equal(format(result), result);
a.ok(result.includes('        ." a  ;   b" \\  hello  world\r\n    else'));
a.equal(format("variable x\n: f ( -- )\n1 x !\n;\n"), "variable x\n\n: f ( -- )\n    1 x !\n;\n");
console.log(
  "PASS · " +
    Object.keys(cases).length +
    " lint rules, fixes, ignore, CRLF, strings, comments, formatting",
);
for (const code of [
  ": load ( ctx -- success ) ;",
  ": store ( value id index -- ) \\ TODO\n;",
  ": find ( -- id ) ( later ) ;",
  ": empty ( -- ) ;",
]) {
  a.deepEqual(
    check(code).map((x) => x.code),
    ["W009"],
  );
}
a.deepEqual(
  check(": broken ( -- value ) 1 2 ;").map((x) => x.code),
  ["E004"],
);
a.deepEqual(
  check(": broken ( -- value ) exit ;").map((x) => x.code),
  ["E004"],
);
