"use strict";
const fs = require("node:fs"),
  path = require("node:path");
const settings = { lineStyle: "native" },
  provider = {},
  docs = new Map(),
  commands = {},
  store = new Map(),
  inputs = [],
  messages = [];
class Position {
  constructor(line, character) {
    Object.assign(this, { line, character });
  }
}
class Range {
  constructor(start, end) {
    Object.assign(this, { start, end });
    this.isEmpty = start.line === end.line && start.character === end.character;
  }
  contains(p) {
    return p.line >= this.start.line && p.line <= this.end.line;
  }
}
class Uri {
  constructor(path) {
    this.path = path;
  }
  with(o) {
    return new Uri(o.path);
  }
  toString() {
    return this.path;
  }
}
class Doc {
  constructor(file, src) {
    this.uri = new Uri(file);
    this.languageId = "csa-forth";
    this.version = 0;
    this.update(src);
    docs.set(file, this);
  }
  update(src) {
    this.version++;
    this.text = src;
    this.lines = src.split("\n");
    this.offsets = [0];
    for (let l of this.lines) this.offsets.push(this.offsets.at(-1) + l.length + 1);
  }
  getText() {
    return this.text;
  }
  lineAt(i) {
    return { text: this.lines[i] };
  }
  positionAt(i) {
    let j = this.offsets.findIndex((x) => x > i) - 1;
    return new Position(j, i - this.offsets[j]);
  }
  offsetAt(p) {
    return this.offsets[p.line] + p.character;
  }
  select(start, end = start) {
    api.window.activeTextEditor = {
      document: this,
      selection: new Range(this.positionAt(start), this.positionAt(end)),
    };
  }
}
class Md {
  value = "";
  appendText(x) {
    this.value += x;
  }
  appendCodeblock(x) {
    this.value += x;
  }
  appendMarkdown(x) {
    this.value += x;
  }
}
const noop = () => ({});
const api = {
  Position,
  Range,
  MarkdownString: Md,
  Location: class {
    constructor(uri, range) {
      Object.assign(this, { uri, range });
    }
  },
  InlayHint: class {
    constructor(position, label) {
      Object.assign(this, { position, label });
    }
  },
  InlayHintLabelPart: class {
    constructor(value) {
      this.value = value;
    }
  },
  CodeLens: class {
    constructor(range, command) {
      Object.assign(this, { range, command });
    }
  },
  WorkspaceEdit: class {
    changes = [];
    replace(uri, r, name) {
      this.changes.push([uri.path, r.start.line, r.start.character, r.end.character, name]);
    }
  },
  RelativePattern: class {},
  SymbolKind: {},
  DocumentSymbol: class {
    children = [];
    constructor(name) {
      this.name = name;
    }
  },
  Hover: class {
    constructor(contents, range) {
      Object.assign(this, { contents, range });
    }
  },
  SemanticTokensLegend: class {},
  SemanticTokensBuilder: class {
    list = [];
    push(...x) {
      this.list.push(x);
    }
    build() {
      return this.list;
    }
  },
  CompletionItem: class {
    constructor(label, kind) {
      this.label = label;
    }
  },
  CompletionItemKind: {},
  EventEmitter: class {
    event = noop;
    fire() {}
  },
  commands: { registerCommand: (id, fn) => (commands[id] = fn) },
  ThemeColor: class {
    constructor(id) {
      this.id = id;
    }
  },
  window: {
    createTextEditorDecorationType: noop,
    visibleTextEditors: [],
    tabGroups: { all: [{}], onDidChangeTabGroups: noop },
    onDidChangeVisibleTextEditors: noop,
    onDidChangeTextEditorVisibleRanges: noop,
    onDidChangeTextEditorOptions: noop,
    onDidChangeTextEditorSelection: noop,
    onDidChangeActiveTextEditor: noop,
    showInputBox: async () => inputs.shift(),
    showInformationMessage: (m) => messages.push(m),
    showQuickPick: async () => undefined,
  },
  languages: new Proxy(
    {},
    {
      get: (_, key) => (selector, obj) => {
        provider[key.slice(8, -8)] = obj;
      },
    },
  ),
  workspace: {
    getConfiguration: () => ({ get: (k, d) => settings[k] ?? d }),
    onDidChangeTextDocument: noop,
    onDidCloseTextDocument: noop,
    onDidChangeConfiguration: noop,
    openTextDocument: async (uri) =>
      docs.get(uri.path) || new Doc(uri.path, fs.readFileSync(uri.path, "utf8")),
    get textDocuments() {
      return [...docs.values()];
    },
    getWorkspaceFolder: (uri) => ({ uri: new Uri(path.dirname(uri.path)) }),
    findFiles: async () => [...docs.values()].map((d) => d.uri),
  },
};
const Module = require("module"),
  load = Module._load;
Module._load = function (x, ...r) {
  return x === "vscode" ? api : load.call(this, x, ...r);
};
const activate = () =>
  require(process.env.CSA_EXT || path.resolve(__dirname, "..")).activate({
    subscriptions: [],
    workspaceState: {
      get: (k, d) => store.get(k) ?? d,
      update: async (k, v) => (v === undefined ? store.delete(k) : store.set(k, v)),
    },
  });
activate();
const token = { isCancellationRequested: false };
async function inlays(doc, mode = "line") {
  settings.stackHints = mode;
  return provider.InlayHints.provideInlayHints(
    doc,
    new Range(new Position(0, 0), new Position(doc.lines.length, 0)),
    token,
  );
}
async function run(doc, mode = "line") {
  return (await inlays(doc, mode)).map((x) => [
    x.position.line,
    typeof x.label === "string"
      ? x.label
      : x.label
          .map((part) => part.value)
          .join("")
          .trimStart(),
  ]);
}
async function hover(doc, off) {
  return (await provider.Hover.provideHover(doc, doc.positionAt(off), token))?.contents
    .map((x) => x.value)
    .join("|");
}
async function jump(doc, off) {
  return (await provider.Definition.provideDefinition(doc, doc.positionAt(off), token))?.range.start
    .line;
}
async function complete(doc, off) {
  return (await provider.CompletionItem.provideCompletionItems(doc, doc.positionAt(off), token)).map(
    (x) => x.label,
  );
}
module.exports = {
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
};
module.exports.api = api;
