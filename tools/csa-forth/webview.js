"use strict";
// Forth data enters through postMessage and textContent only.
function client() {
  const api = acquireVsCodeApi();
  let model = null,
    display = api.getState()?.display || "both";
  const $ = (id) => document.getElementById(id);
  const el = (name, cls, value) => {
    const node = document.createElement(name);
    node.className = cls;
    if (value != null) node.textContent = value;
    return node;
  };
  const send = (type, props = {}) => api.postMessage({ type, revision: model?.revision, ...props });
  function button(text, desc, fn) {
    const b = el("button", "", text);
    b.type = "button";
    b.title = desc;
    b.setAttribute("aria-label", desc);
    b.onclick = fn;
    return b;
  }
  function draw(state, after, ret) {
    const cells = state?.[ret ? "r" : "d"] || [],
      previous = model.before?.[ret ? "r" : "d"] || [];
    const side = el("section", "side");
    const cap = el("div", "caption");
    cap.append(el("span", "", after ? "После" : "До"), el("span", "count", state ? cells.length : "—"));
    side.append(cap);
    const pile = el("div", "pile");
    if (!state || !cells.length)
      pile.append(
        el(
          "div",
          "nothing",
          !state ? "Нет данных" : state.unknown && !ret ? "Вход неизвестен" : "Пусто",
        ),
      );
    for (let i = cells.length - 1; i >= 0; i--) {
      const depth = cells.length - 1 - i,
        v = cells[i];
      const changed = after && previous[i] !== v;
      const book = el("div", "book" + (depth === 0 ? " top" : "") + (changed ? " changed" : ""));
      const pos = ret
        ? depth === 0
          ? "RTOS"
          : "R−" + depth
        : depth === 0
          ? "TOS"
          : depth === 1
            ? "NOS"
            : "−" + depth;
      const spine = el("span", "rank", pos);
      spine.title = depth === 0 ? "Вершина стека" : "Смещение от вершины " + depth;
      const value = el("div", "content");
      const formula = el("code", "formula", v);
      value.append(formula);
      const bank = ret ? "r" : "d";
      const names = after ? model.replacements.filter((x) => x.depth === depth && x.bank === bank) : [];
      book.append(spine, value);
      if (after && model.canName) {
        const actions = el("div", "actions");
        let selectedText;
        const readSelection = () => {
          const sel = window.getSelection();
          if (!sel || sel.isCollapsed || !sel.rangeCount) return;
          const range = sel.getRangeAt(0);
          if (!formula.contains(range.startContainer) || !formula.contains(range.endContainer)) return;
          const prefix = document.createRange();
          prefix.selectNodeContents(formula);
          prefix.setEnd(range.startContainer, range.startOffset);
          const start = prefix.toString().length;
          return { start, end: start + range.toString().length };
        };
        const rename = button("✎", "Rename · " + pos, () => {
          const selection = readSelection() || selectedText;
          selectedText = undefined;
          send("rename", { depth, bank, selection });
        });
        rename.onmousedown = (e) => {
          selectedText = readSelection();
          e.preventDefault();
        };
        actions.append(rename);
        book.append(actions);
        for (const entry of names) {
          const line = el("div", "alias");
          line.append(el("code", "original", entry.name + " = " + entry.expr));
          line.append(
            button("↺", "Reset Name · " + entry.name, () =>
              send("reset", { depth, bank, path: entry.path }),
            ),
          );
          value.append(line);
        }
      }
      pile.append(book);
    }
    if (state?.unknown && cells.length && !ret)
      pile.append(el("div", "unknown", "?  Вход без сигнатуры"));
    side.append(pile);
    return side;
  }
  document.addEventListener("selectionchange", () => {
    const selection = window.getSelection();
    for (const elt of document.querySelectorAll(".book .actions button")) {
      const formula = elt.closest(".book").querySelector(".formula");
      const valid =
        selection &&
        !selection.isCollapsed &&
        formula.contains(selection.anchorNode) &&
        formula.contains(selection.focusNode);
      elt.classList.toggle("fragment", !!valid);
      elt.title = valid ? "Rename · " + selection.toString() : elt.getAttribute("aria-label");
    }
  });
  function section(ret) {
    const s = el("section", ret ? "stack returns" : "stack");
    const h = el("div", "sectionTitle");
    h.append(el("h2", "", ret ? "Стек возвратов" : "Стек данных"), el("span", "up", "↑ Вершина"));
    const grid = el("div", "grid");
    if (display !== "after") grid.append(draw(model.before, false, ret));
    if (display !== "before") grid.append(draw(model.after, true, ret));
    s.append(h, grid);
    return s;
  }
  const positions = new Map();
  let stepsOpen;
  function walkthrough(t) {
    const box = el("section", "walk");
    const header = el("div", "row");
    const count = el("strong", ""),
      range = el("input", "seek");
    range.type = "range";
    range.min = "0";
    range.max = String(t.count);
    range.step = "1";
    range.setAttribute("aria-label", "Номер прохода или выход из цикла");
    const key = [model.file, model.word, t.id].join("/");
    range.value = String(Math.min(t.count, positions.get(key) || 0));
    const grid = el("div", "traceGrid");
    function row(name, value) {
      grid.append(el("span", "", name), el("code", "", value));
    }
    const nav = el("div", "nav");
    const back = button("←", "Предыдущий проход", () => move(-1)),
      next = button("→", "Следующий проход", () => move(1));
    const last = button("Выход", "Проверить условие выхода", () => {
      range.value = range.max;
      update();
    });
    const first = button("Начало", "Первый проход", () => {
      range.value = "0";
      update();
    });
    nav.append(first, back, next, last);
    function move(step) {
      range.value = String(+range.value + step);
      update();
    }
    function update() {
      const k = +range.value,
        done = k === t.count;
      positions.set(key, k);
      back.disabled = first.disabled = k === 0;
      next.disabled = last.disabled = done;
      count.textContent = (done ? "Выход" : "Проход " + (k + 1) + " из " + t.count) + "  ·  t = " + k;
      function at(parts, step = k) {
        return parts
          .map((part) => {
            if (typeof part === "string") return part;
            const val = step * t.by + part.offset;
            if (t.base != null) return String(t.base + val);
            return t.initial + (val === 0 ? "" : (val > 0 ? " + " : " − ") + Math.abs(val));
          })
          .join("");
      }
      const pointer = (n) => at([{ offset: 0 }], n);
      const head = (n) =>
        (t.bank === "d" ? "D" : "R") + "[ " + t.head.map((v) => at(v, n)).join("  ") + " ]";
      grid.replaceChildren();
      row("На входе", head(k));
      row(
        "Проверка",
        pointer(k) + (t.by > 0 ? " < " : " > ") + t.limit + (done ? "  ·  нет" : "  ·  да"),
      );
      if (done) row("Память", "Тело пропущено");
      else {
        for (const m of t.memory) row("Память", at(m));
        row("Следующий", head(k + 1));
      }
      row("После цикла", t.finish);
    }
    header.append(count, nav);
    range.oninput = update;
    update();
    box.append(header, range, grid);
    if (t.conditional)
      box.append(el("div", "assumption", "Для адресов без переполнения при вычислении границ."));
    return box;
  }
  function lineInfo() {
    const area = el("section", "lineInfo");
    const rows = model.steps || [];
    const reports = rows.filter((s) => s.effect);
    if (reports.length) {
      const summary = el("div", "changes");
      summary.append(el("strong", "", "Память за строку"));
      for (const row of reports) {
        const e = row.effect;
        const line = el("div", e.kind);
        line.append(el("span", "", e.kind === "read" ? "Чтение" : "Запись"), el("code", "", e.text));
        summary.append(line);
      }
      area.append(summary);
    }
    if (rows.length > 1) {
      const details = el("details", "steps");
      details.open = stepsOpen ?? (model.mode === "line" && rows.length <= 8);
      details.ontoggle = () => {
        if (details.isConnected) stepsOpen = details.open;
      };
      details.append(el("summary", "", "Строка по шагам · " + rows.length + "   /   вершина справа"));
      rows.forEach((s, i) => {
        const btn = button("", "Перейти к операции " + (i + 1), () => send("op", { index: i }));
        btn.classList.toggle("selected", model.mode !== "line" && model.active === i);
        const txt = el("div", "");
        txt.append(el("code", "", s.stack));
        if (s.effect) txt.append(el("code", "event", s.effect.text));
        btn.append(el("span", "", String(i + 1)), el("code", "opcode", model.ops[i]), txt);
        details.append(btn);
      });
      area.append(details);
    }
    return area;
  }
  function loopCard(loop) {
    const card = el("section", "loop");
    const header = el("div", "sectionTitle");
    header.append(el("h2", "", "Цикл"), el("span", "up", "t — число завершённых итераций"));
    card.append(header);
    if (loop.trace) card.append(walkthrough(loop.trace));
    if (loop.condition && !loop.trace) {
      const predicate = el("div", "predicate");
      predicate.append(
        el("span", "", loop.op === "until" ? "Выход при" : "Пока"),
        el("code", "", loop.condition),
      );
      card.append(predicate);
    }
    const math = (tag, ...children) => {
      const x = document.createElementNS("http://www.w3.org/1998/Math/MathML", tag);
      x.append(...children);
      return x;
    };
    if (loop.trace) return card;
    for (const row of loop.rows) {
      const item = el("div", "iteration");
      const heading = el("div", "step");
      heading.append(
        el("span", row.bank === "d" ? "scope" : "scope rs", row.bank === "d" ? "D" : "R"),
        el("code", "", row.name + "₀ = " + row.initial),
        el("code", "", row.name + "ₜ₊₁ = " + row.next),
      );
      item.append(heading);
      if (row.closed || row.sum) {
        const result = el("div", "equation");
        const lhs = math("math", math("msub", math("mi", row.name), math("mi", "t")), math("mo", "="));
        result.append(lhs);
        if (row.sum) {
          if (row.initial !== "0" || row.sum.sign !== "+")
            result.append(el("span", "", row.initial + " " + row.sum.sign));
          const sum = math(
            "math",
            math(
              "munderover",
              math("mo", "∑"),
              math("mrow", math("mi", "k"), math("mo", "="), math("mn", "0")),
              math("mrow", math("mi", "t"), math("mo", "−"), math("mn", "1")),
            ),
          );
          sum.setAttribute("displaystyle", "true");
          sum.setAttribute("aria-label", "Сумма по k от нуля до t минус один");
          result.append(sum, el("span", "term", row.sum.term));
        } else result.append(el("span", "term", row.closed));
        item.append(result);
      }
      card.append(item);
    }
    return card;
  }
  function render() {
    $("empty").hidden = !model.empty;
    $("app").hidden = !!model.empty;
    if (model.empty) return;
    const line = model.mode === "line";
    $("file").textContent = model.file + "  /  " + model.word;
    $("lineNo").textContent = "Стр. " + model.line;
    for (const mode of ["line", "word"])
      $(mode).setAttribute("aria-pressed", String(model.mode === mode));
    for (const side of ["before", "both", "after"])
      $(side).setAttribute("aria-pressed", String(side === display));
    $("prev").disabled = model.index === 0;
    $("next").disabled = model.index + 1 === model.total;
    $("counter").textContent = model.index + 1 + " / " + model.total;
    $("ops").replaceChildren(
      ...model.ops.map((op, i) => {
        const b = button(op, "Показать стек после " + op, () => send("op", { index: i }));
        b.setAttribute("aria-pressed", String(line || model.active === i));
        return b;
      }),
    );
    $("note").hidden = !model.note;
    $("note").textContent = model.note || "";
    $("lineInfo").replaceChildren(lineInfo());
    if (model.loop?.trace) $("lineInfo").prepend(loopCard(model.loop));
    $("stacks").replaceChildren(section(false));
    if (model.before?.r.length || model.after?.r.length) $("stacks").append(section(true));
    if (model.loop && !model.loop.trace) $("stacks").append(loopCard(model.loop));
  }
  for (const name of ["before", "both", "after"])
    $(name).onclick = () => {
      display = name;
      api.setState({ display });
      render();
    };
  for (const value of ["line", "word"]) $(value).onclick = () => send("mode", { value });
  for (const type of ["prev", "next"]) $(type).onclick = () => send(type);
  window.addEventListener("keydown", (ev) => {
    if (!model || model.empty || ev.altKey || ev.metaKey || ev.ctrlKey || ev.shiftKey) return;
    if (ev.key === "ArrowLeft" || ev.key === "ArrowRight") {
      ev.preventDefault();
      send(ev.key === "ArrowLeft" ? "prev" : "next");
    }
  });
  window.addEventListener("message", (e) => {
    model = e.data;
    render();
  });
  send("ready");
}
function html(nonce) {
  return `<!DOCTYPE html>
<html lang="ru"><head>
<meta charset="UTF-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'nonce-${nonce}'; style-src 'nonce-${nonce}';">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Стек · Forth32</title>
<style nonce="${nonce}">
*{box-sizing:border-box}
:root{
 --bg:var(--vscode-editor-background,#181b21);
 --fg:var(--vscode-editor-foreground,#e1e6ee);
 --muted:var(--vscode-descriptionForeground,#a3acb9);
 --edge:var(--vscode-panel-border,#343b46);
 --accent:var(--vscode-textLink-foreground,#75bdff);
 --top:#59d7c1;
 --mono:var(--vscode-editor-font-family,Consolas,"DejaVu Sans Mono",monospace);
 --sub:color-mix(in srgb,var(--fg) 5%,var(--bg));
}
body.vscode-light{--top:#007868}
body{margin:0;padding:0 16px 18px;font:var(--vscode-font-size,13px)/1.5 var(--vscode-font-family,system-ui,sans-serif);background:var(--bg);color:var(--fg)}
button{cursor:pointer;background:transparent;color:inherit;font:inherit;border:1px solid transparent;border-radius:4px;padding:4px 8px;line-height:1.45}
button:hover:enabled{background:var(--vscode-toolbar-hoverBackground,var(--sub));color:var(--fg)}
button:focus-visible{outline:1px solid var(--vscode-focusBorder,var(--accent));outline-offset:1px}
button:disabled{opacity:.35;cursor:default}
[hidden]{display:none!important}
header{padding:14px 0 12px;border-bottom:1px solid var(--edge)}
.row,.caption,.sectionTitle,.nav,.tabs,.actions{display:flex;align-items:center}
.row,.sectionTitle{justify-content:space-between;gap:8px;flex-wrap:wrap}
#file{font:600 1.03em var(--mono);letter-spacing:-.02em;overflow-wrap:anywhere}
#lineNo,.up,.caption,.nothing,.unknown,#counter,footer{color:var(--muted)}
#lineNo,.up,.caption,footer{font-size:.92em}
.nav{gap:4px}
#counter{font: .94em var(--mono);text-align:center;min-width:50px}
.nav button{font:17px/1.1 system-ui;padding:3px 7px;border-color:var(--edge)}
.tabs{padding:2px;gap:1px;background:var(--sub);border:1px solid var(--edge);border-radius:6px;max-width:100%;flex-wrap:wrap}
.tabs button{font-size:.93em;color:var(--muted);padding:3px 9px}
.tabs button[aria-pressed=true]{background:var(--bg);box-shadow:0 1px 3px #0002;color:var(--fg)}
.controls{margin-top:13px}
#ops{display:flex;flex-wrap:wrap;align-items:baseline;gap:3px;margin:12px 0 0;padding:8px;background:var(--sub);border-radius:6px}
#ops button{font:1em/1.5 var(--mono);padding:2px 6px;white-space:pre-wrap;overflow-wrap:anywhere;min-width:0;max-width:100%}
#ops button[aria-pressed=true]{background:color-mix(in srgb,var(--accent) 15%,var(--bg));color:var(--accent);border-color:color-mix(in srgb,var(--accent) 50%,transparent)}
#note{margin:10px 0;color:var(--vscode-editorWarning-foreground,#daa356);overflow-wrap:anywhere}
h2{font-size:1em;line-height:1.4;margin:0;font-weight:600}
.sectionTitle{margin:12px 0 8px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,242px),1fr));gap:15px;align-items:stretch}
.side{display:flex;flex-direction:column;min-width:0}
.caption{gap:7px;margin-bottom:8px;font-weight:600}
.count{font:12px/1.5 var(--mono);min-width:22px;text-align:center;border-radius:9px;background:var(--sub);color:var(--fg);padding:0 4px}
.pile{display:flex;flex-direction:column;justify-content:flex-end;flex:1;gap:5px;border-bottom:2px solid color-mix(in srgb,var(--muted) 55%,var(--bg));padding:0 3px 6px}
.book{display:grid;grid-template-columns:3.9em minmax(0,1fr) auto;align-items:stretch;border-radius:6px 4px 4px 6px;
 --ink:var(--muted);--tone:color-mix(in srgb,var(--ink) 9%,var(--bg));
 background:var(--tone);border:1px solid color-mix(in srgb,var(--ink) 30%,var(--bg));border-left:4px solid var(--ink);
 box-shadow:0 3px 0 -1px color-mix(in srgb,var(--ink) 22%,var(--bg)),0 4px 0 -1px color-mix(in srgb,var(--ink) 37%,var(--bg))}
.book.changed{--ink:var(--accent)}
.book.top{--ink:var(--top);--tone:color-mix(in srgb,var(--ink) 12%,var(--bg))}
.rank{align-self:stretch;display:flex;justify-content:center;align-items:center;border-right:1px solid color-mix(in srgb,var(--ink) 25%,var(--bg));font:600 12px var(--mono);color:var(--ink);padding:7px 0}
.content{align-self:center;min-width:0;padding:10px 8px 10px 12px}
code{display:block;font:var(--vscode-editor-font-size,14px)/1.52 var(--mono);white-space:pre-wrap;overflow-wrap:anywhere;user-select:text}
.top .formula{color:var(--top)}
.original{color:var(--muted);font-size:.91em;padding-top:5px}
.actions{flex-direction:column;align-self:center;padding-right:3px}
.actions button{font:16px/1.5 sans-serif;color:var(--muted);padding:1px 4px}
.actions button:hover:enabled{color:var(--accent)}
.returns{--top:var(--vscode-debugTokenExpression-string,#c8aff9)}
.nothing,.unknown{text-align:center;border:1px dashed var(--edge);border-radius:4px;background:var(--sub);padding:10px}
footer{padding-top:15px}
#empty{text-align:center;color:var(--muted);margin:18vh auto;max-width:285px}
#empty strong{display:block;color:var(--fg);font-size:1.2em;margin-bottom:8px}
@media(max-width:530px){.grid{grid-template-columns:1fr}.side:last-child{order:-1}.pile{justify-content:flex-start}.book{grid-template-columns:3.45em minmax(0,1fr) auto}body{padding:0 11px 16px}}
@media(max-width:300px){.tabs button{padding:3px 5px}.content{padding:8px 5px}}
.alias{display:flex;align-items:center;gap:4px}
.alias code{min-width:0;flex:1}
.alias button{color:var(--muted);padding:2px}
.actions button.fragment{background:var(--top);color:var(--bg)}
.formula::selection{background:var(--vscode-editor-selectionBackground,#354f72)}

.loop{margin-top:20px;overflow-wrap:anywhere}
.predicate,.step,.equation{display:flex;align-items:center;gap:7px;flex-wrap:wrap}
.predicate{color:var(--muted);margin:7px 0 11px}
.predicate code{color:var(--fg)}
.iteration{border:1px solid var(--edge);border-radius:5px;margin:6px 0;padding:10px 12px}
.step{column-gap:18px;color:var(--muted)}
.scope{font-weight:bold;font-family:var(--mono);color:var(--top)}
.scope.rs{color:var(--vscode-debugTokenExpression-string,#c8aff9)}
.equation{padding:7px 0 2px 24px;font:19px/1.35 "Cambria Math", "DejaVu Serif",serif;color:var(--fg)}
.equation math{font-size:1.04em}
.term{font-style:italic;min-width:0}
.loop .sectionTitle{flex-wrap:wrap}

.lineInfo,.traceGrid{overflow-wrap:anywhere}
.changes,.walk{margin:10px 0;padding:12px;border:1px solid var(--edge);border-radius:5px}
.changes>div,.traceGrid{display:grid;grid-template-columns: minmax(5em,auto) minmax(0,1fr);gap:4px 12px}
.changes>div{grid-template-columns:5em minmax(0,1fr);margin-top:5px}
.changes span,.traceGrid span,.assumption,.steps summary,.steps button>span{color:var(--muted)}
.write code,.event{color:var(--top)}
.steps summary{cursor:pointer;padding:6px 0}
.steps button{display:grid;width:100%;grid-template-columns:2em minmax(4em,22%) minmax(0,1fr);align-items:baseline;gap:7px;text-align:left;overflow-wrap:anywhere;padding:4px 6px}
.steps code{display:block}
.opcode,.walk strong{color:var(--accent)}
.steps button.selected{background:var(--sub)}
.seek{width:100%;margin:12px 0;accent-color:var(--accent);cursor:pointer}
.walk .nav{flex-wrap:wrap}
.assumption{font-size:.92em;margin-top:8px}
.traceGrid code{white-space:pre-wrap}
.traceGrid code:nth-child(6){color:var(--top)}
@media(max-width:350px){.traceGrid{grid-template-columns:minmax(0,1fr)}.steps button{grid-template-columns:1.3em 4em minmax(0,1fr)}}
</style></head>
<body>
<div id="empty"><strong>Стек Forth32</strong>Поставь курсор на операцию внутри определения в файле .fth.</div>
<main id="app" hidden>
<header>
<div class="row"><span id="file"></span><span id="lineNo"></span></div>
<div class="row controls">
<div class="tabs"><button id="word">Инструкция</button><button id="line">Строка</button></div>
<div class="nav"><button id="prev" title="Назад (←)" aria-label="Назад">←</button><span id="counter"></span><button id="next" title="Вперёд (→)" aria-label="Вперёд">→</button></div>
</div>
<div id="ops" aria-label="Операции строки"></div>
</header>
<div id="note" role="status" hidden></div>
<div id="lineInfo"></div>
<div class="row controls"><h2>Состояние стека</h2><div class="tabs"><button id="before">До</button><button id="both">Сравнить</button><button id="after">После</button></div></div>
<div id="stacks"></div>
<footer>Выдели часть формулы в «После» и нажми ✎. Без выделения имя получит вся ячейка.</footer>
</main>
<script nonce="${nonce}">(${client.toString()})();</script>
</body></html>`;
}
module.exports = { html };
