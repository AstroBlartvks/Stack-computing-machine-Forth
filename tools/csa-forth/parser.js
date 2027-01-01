"use strict";
const declarations = new Set([":", "variable", "constant", "#define", "static_string"]);
const cache = new WeakMap();

function parse(document) {
  const saved = cache.get(document);
  if (saved?.version === document.version) return saved;

  const source = document.getText();
  const modern = /^\s*#lang\s+FORTH2\b/mu.test(source);
  const pattern = modern
    ? /\\[^\r\n]*|\([^)]*(?:\)|$)|\{:[\s\S]*?:\}|\.b'(?:\\.|[^'\\\r\n])*'|'(?!\s)(?:\\.|[^'\\\r\n])*'|(?:S"|\.")[ ][^"]*(?:"|$)|"[^"\r\n]*(?:"|$)|\S+/gu
    : /\\[^\r\n]*|\([^)]*(?:\)|$)|(?:S"|\.") [^"]*(?:"|$)|"[^"\r\n]*(?:"|$)|\S+/gu;
  const tokens = Array.from(
    source.matchAll(pattern),
    (match) => {
      const value = match[0];
      return { value, start: match.index, end: match.index + value.length };
    },
  );
  const words = new Map();
  const includes = [];
  const namespaces = [];

  for (let i = 0; i < tokens.length; i++) {
    const { value, start } = tokens[i];
    const name = tokens[i + 1];
    if (!name || /^[\\(]/.test(name.value)) continue;
    if (value === "#include") {
      includes.push(name);
    } else if (value === "usenamespace") {
      namespaces.push({ offset: start, name: name.value });
    } else if (declarations.has(value)) {
      name.definition = readDefinition(document, tokens, i);
      if (modern && tokens[i - 2]?.value === "#ignore" && tokens[i - 1]?.value === "stack_associate")
        name.definition.inferOutputs = true;
      words.set(name.value, name.definition);
    }
  }

  // A word ending unconditionally in HALT or MRET never rejoins the caller.
  let active,
    last,
    mayExit = false;
  for (const token of tokens) {
    if (/^[\\(]/.test(token.value)) continue;
    if (token.definition) {
      active = token.definition;
      last = undefined;
      mayExit = false;
    } else if (active && token.value === ";") {
      active.terminal = !mayExit && ["halt", "mret"].includes(last);
      active = undefined;
    } else if (active) {
      if (token.value === "exit") mayExit = true;
      last = token.value;
    }
  }
  const result = { modern, version: document.version, tokens, words, includes, namespaces, document };
  cache.set(document, result);
  return result;
}

function readDefinition(document, tokens, index) {
  const kind = tokens[index].value;
  const name = tokens[index + 1];
  let tail = index + 2;
  let signature = kind + " " + name.value;
  if (kind === ":" && /^(?:\(|\{:)/u.test(tokens[tail]?.value || "")) {
    signature += " " + tokens[tail++].value.replace(/\s+/g, " ");
  } else if (kind === "#define" || kind === "static_string") {
    if (tokens[tail]) signature += " " + tokens[tail++].value;
  } else if (kind === "constant" && tokens[index - 1]) {
    signature = tokens[index - 1].value + " " + signature;
  }

  const comments = [];
  let previous = tokens[tail - 1];
  while (tokens[tail]?.value.startsWith("\\")) {
    const line = tokens[tail++];
    const distance = document.positionAt(line.start).line - document.positionAt(previous.end).line;
    if (distance > 1) break;
    comments.push(line.value.replace(/^\\+\s*/, "").trim());
    previous = line;
  }
  return {
    name: name.value,
    signature,
    description: comments.join(" ").trim(),
    location: {
      uri: document.uri,
      range: { start: document.positionAt(name.start), end: document.positionAt(name.end) },
    },
  };
}

module.exports = { parse };
