"use strict";
const { parse } = require("./parser");
const { makeIndex } = require("./types");
const { analyzeStack, signature } = require("./stack");
function document(text, path = "input.fth") {
  const offsets = [0];
  for (let i = 0; i < text.length; i++) if (text[i] === "\n") offsets.push(i + 1);
  return {
    uri: { path },
    version: 1,
    getText: () => text,
    positionAt(i) {
      let lo = 0,
        hi = offsets.length;
      while (hi - lo > 1) {
        let m = (hi + lo) >> 1;
        if (offsets[m] <= i) lo = m;
        else hi = m;
      }
      return { line: lo, character: i - offsets[lo] };
    },
  };
}
function model(doc, imports = new Map()) {
  const file = parse(doc),
    types = makeIndex(file, imports);
  return { file, types, imports, stack: analyzeStack(file, imports, types) };
}
function lint(view, opt = {}) {
  const { file, types, stack, imports } = view,
    doc = file.document,
    src = doc.getText(),
    out = [],
    ignored = new Set(opt.ignore || []);
  const tokens = file.tokens,
    code = tokens.filter((t) => !/^[(\\]/.test(t.value));
  const names = new Set([
    ...file.words.keys(),
    ...[...imports.values()].flatMap((x) => [...x.words.keys()]),
  ]);
  const malformed = new Set();
  const emit = (code, t, message, fix, level = { E: "error", W: "warning", H: "hint" }[code[0]]) => {
    if (t && !ignored.has(code))
      out.push({ code, level, start: t.start, end: t.end, message, fix, ...doc.positionAt(t.start) });
  };
  for (const t of imports.missing || [])
    emit("E008", t, "Не удалось открыть " + t.value + ". Проверь путь относительно файла.");
  if (file.modern) require("./documentation").check(file, types, emit);
  require("./annotations").checkBindings(code, emit);
  const counts = new Map();
  for (const t of code) counts.set(t.value, (counts.get(t.value) || 0) + 1);
  let word, dead, struct;
  const loops = [],
    seen = new Set();
  for (let i = 0; i < code.length; i++) {
    const t = code[i],
      v = t.value,
      n = code[i + 1],
      w = n?.value;
    if (v === "struct") struct = t;
    if (v === "endstruct") struct = null;
    if (v === ":") {
      if (word) emit("E006", word, "Пропущен конец определения ; перед следующим словом.");
      word = t;
      dead = null;
      loops.length = 0;
      if (n && w !== ";" && code[i + 2]?.value === ";")
        emit(
          "W009",
          n,
          "Пустое слово " +
            w +
            ". При вызове стек останется прежним. Проверь реализацию перед запуском.",
        );
      if (!n || w === ";") emit("E006", t, "После : нужно имя слова.");
      else if (!signature(n.definition?.signature))
        emit(
          "W001",
          n,
          file.modern ? "Добавь сигнатуру {: Тип имя -- Тип :} или ( вход -- выход )." : "Добавь сигнатуру ( вход -- выход ). Без неё нельзя проверить глубину стека при вызове.",
        );
    }
    if (v === ";") {
      if (!word) emit("E006", t, "Лишний ; вне определения.");
      word = null;
      dead = null;
    }
    if (v === "variable" && w?.endsWith(";")) {
      malformed.add(w.slice(0, -1));
      emit("W005", n, "Точка с запятой вошла в имя переменной. Удали её и проверь обращения.", {
        title: "Убрать ; из имени",
        text: w.slice(0, -1),
      });
    }
    if (
      n &&
      [":", "variable", "constant", "#define", "struct"].includes(v) &&
      /^[a-zA-Z_]\w*$/.test(w)
    ) {
      const pattern =
        v === "struct"
          ? /^[A-Z][A-Za-z0-9]*$/
          : ["constant", "#define"].includes(v)
            ? /^[A-Z_][A-Z_0-9]*$/
            : /^[a-z_][a-z0-9_]*$/;
      if (!pattern.test(w))
        emit(
          "H005",
          n,
          "Стиль имени — " +
            (v === "struct"
              ? "PascalCase"
              : ["constant", "#define"].includes(v)
                ? "UPPER_CASE"
                : "snake_case") +
            ". Переименовать можно через F2.",
        );
      if (opt.strict && counts.get(w) === 1 && v !== "struct")
        emit("W006", n, "В файле нет обращений. Проверь внешние вызовы перед удалением.");
    }
    if (!word) continue;
    if (file.modern && v === "assign" && n && code[i+2] &&
        !["[char]", "'", "let", ":", "local"].includes(code[i-1]?.value)) {
      const alias = code[i+2], prev = code[i-1];
      if (/^[\p{L}_][\p{L}\d_]*$/u.test(alias.value) && /^[\w.\p{L}]+$/u.test(w)) {
        const source = types.root.lookup(prev.value, prev.start);
        const producer = file.words.get(prev.value);
        const effect = signature(producer?.signature);
        const ptr = source?.ptr || (effect?.typed && !producer.ignoreSignature && !producer.inferOutputs
          ? effect.output.at(-1) : undefined);
        const known = ptr === "ptr<" + w + ">" && !types.root.lookup(alias.value, t.start);
        const safe = known && /^assign\s+\S+\s+\S+$/u.test(src.slice(t.start, alias.end));
        emit("H008", {start: t.start, end: alias.end},
          known ? "FORTH2: используй " + prev.value + ".поле напрямую или сохрани указатель через let " + alias.value + "."
            : "FORTH2: вместо assign передай ptr<" + w + "> " + alias.value + " в {: … :} или свяжи типизированный указатель через let. Проверь единицы адреса.",
          safe ? {title: "Заменить assign на let " + alias.value, text: "let " + alias.value} : undefined);
      }
    }
    if (["else", "then", "repeat", "until", "again"].includes(v)) dead = null;
    if (dead === true) {
      emit("W004", t, "После безусловного выхода эта инструкция не выполняется.");
      dead = "shown";
    }
    if (["exit", "halt", "mret"].includes(v)) dead = true;
    if (v === "begin") loops.push({ t, exit: false });
    if (["exit", "halt", "mret"].includes(v)) for (const l of loops) l.exit = true;
    if (["again", "repeat", "until"].includes(v)) {
      const l = loops.pop();
      if (l && !l.exit && v === "again")
        emit(
          "W007",
          l.t,
          "Цикл begin … again без явного выхода. Проверь, что он должен быть бесконечным.",
        );
    }
    if (
      n &&
      ["dup drop", "swap swap", "over over"].includes(v + " " + w) &&
      /^[ \t]+$/.test(src.slice(t.end, n.start)) &&
      stack.records.has(t.start) &&
      stack.records.has(n.start)
    ) {
      const pair = v + " " + w,
        replace = v === "over" ? "2dup" : "",
        r = stack.records.get(n.start);
      if (!r.note && !seen.has(i)) {
        emit(
          { "dup drop": "H001", "swap swap": "H002", "over over": "H003" }[pair],
          { start: t.start, end: n.end },
          replace
            ? "2dup копирует две верхние ячейки."
            : "Пара " + pair + " возвращает исходный стек при достаточной глубине и свободном месте.",
          { title: replace ? "Заменить на 2dup" : "Удалить " + pair, text: replace },
        );
        seen.add(i + 1);
      }
    }
    if (opt.strict && /^(?:\d{2,}|0x[\da-f]{2,})$/i.test(v) && counts.get(v) >= 2 && !seen.has(v)) {
      emit("H007", t, "Повторяющийся литерал. Проверь, есть ли для него #define.");
      seen.add(v);
    }
  }
  if (word) emit("E006", word, "Определение не закрыто. Добавь отдельное слово ;.");
  if (struct) emit("E006", struct, "Пропущен endstruct.");
  for (const t of tokens) {
    if (file.modern && t.value.startsWith("{:")) {
      const parts = t.value.slice(2, -2).trim().split(/\s+/u);
      if (!t.value.endsWith(":}") || parts.indexOf("--") < 0 || parts.indexOf("--") !== parts.lastIndexOf("--") ||
          (parts.indexOf("--") % 2 && signature(t.value, s => types.root.lookup(s, t.start))?.named))
        emit("E006", t, "Проверь сигнатуру FORTH2. Ожидается {: Тип имя -- Тип :}.");
    }
    if (t.value.startsWith("(") && !t.value.endsWith(")"))
      emit("E006", t, "Комментарий не закрыт скобкой.");
    if (/^(?:S|\.)" /.test(t.value) && !t.value.endsWith('"'))
      emit("E006", t, "Строка не закрыта кавычкой.");
  }
  const deep = new Set(),
    repeated = new Set();
  let shuffles = 0,
    last;
  for (const r of stack.steps) {
    const t = r.token,
      m = r.note;
    if (last !== r.definition) shuffles = 0;
    last = r.definition;
    if (m) {
      let id = "E006",
        msg = m;
      if (m.startsWith("Нет сигнатуры")) {
        const name = t.value;
        if (malformed.has(name)) continue;
        if (names.has(name) || names.has(name.split(".").pop()) || name in require("./builtins.json")) {
          if (file.modern) continue;
          id = "W001";
          msg = m + ". Проверь объявление и ( вход -- выход ).";
        } else if (name.includes(".") && types.root.lookup(name.split(".")[0], t.start)) {
          id = "E007";
          msg = "Не найдено поле " + name + ". Сверь имя со struct.";
        } else {
          id = "E001";
          msg = "Не удалось разрешить " + name + ". Проверь имя, #include и пространство имён.";
        }
      } else if (/Нужно |Превышена глубина/.test(m)) {
        id = "E002";
        msg = m + ". Проверь аргументы перед " + r.operation + ".";
      } else if (/ветках|Цикл меняет/.test(m)) {
        id = "E003";
        msg = m + ". Сравни обе ветки или вход и конец итерации.";
      } else if (/сигнатуре/.test(m)) {
        id = "E004";
        msg = m + ". Проверь результат перед выходом.";
      } else if (/возвратов/.test(m)) {
        id = "E005";
        msg = m + ". Проверь баланс >r и r>.";
      } else if (/Нужна сигнатура/.test(m)) continue;
      else if (/зависит|Слишком/.test(m)) id = "W008";
      emit(id, t, msg);
      continue;
    }
    if (r.after?.d.length >= (opt.depth ?? 6) && !deep.has(r.definition)) {
      deep.add(r.definition);
      emit(
        "W002",
        t,
        "Глубина D = " + r.after.d.length + ". Проверь порядок аргументов. Это порог читаемости.",
      );
    }
    shuffles = /^(dup|2dup|swap|over|rot|nip|>r|r>|r@)$/.test(r.operation) ? shuffles + 1 : 0;
    if (shuffles === 5)
      emit(
        "W003",
        t,
        "Пять перестановок или копирований подряд. Проверь порядок входов и подпиши промежуточные значения.",
      );
  }
  for (const seq of stack.perLine.values()) {
    const t = seq[0].token;
    if (seq.at(-1).end - t.start > (opt.length ?? 96))
      emit("H004", t, "Длинная строка. Раздели логические действия переносами.");
    if (opt.strict && seq.length >= 6) {
      const key = seq.map((r) => r.operation).join(" ");
      if (repeated.has(key))
        emit("H006", t, "Повтор последовательности. Проверь, что она совпадает с предыдущей намеренно.");
      repeated.add(key);
    }
  }
  return out.sort((a, b) => a.start - b.start);
}
module.exports = { document, model, lint };

