/* global __dirname */
/**
 * Everything of the app that can be touched, read from its code, and a copy of
 * the app that writes down what was really touched.
 *
 *   RETRODEX_TOUCHES=1 npx expo export -p web ...   pages for desktop/test/every-button.mjs
 *
 * As Metro's transformer (metro.config.js, only with RETRODEX_TOUCHES) it wraps
 * every handler: `onPress={go}` becomes `onPress={__touch('app/add.tsx add.import', go)}`,
 * and __touch keeps the name when the handler runs. A released app is never
 * built this way.
 */
const fs = require('node:fs');
const path = require('node:path');
const ts = require('typescript');

const HANDLERS = /^(onPress|onLongPress|onValueChange|onSubmitEditing|onChangeText)$/;
const root = path.join(__dirname, '..');

const TOUCH = `
function __touch(id: string, f: any): any {
  if (typeof f !== 'function') return f;
  return (...a: any[]) => {
    const all = ((globalThis as any).__touched ??= {});
    all[id] = (all[id] ?? 0) + 1;
    return f(...a);
  };
}
`;

/** The handlers of a file: [{ id, line, start, end }], where start and end hold the function. */
function touches(file, text) {
  const src = ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX);
  const short = path.relative(path.join(root, 'src'), file).replace(/\\/g, '/');
  const out = [];
  const seen = new Map();
  const add = (node, name, value, box) => {
    const words = [...new Set([...box.getText(src).matchAll(/\bt\(\s*(?:[^'"`)]*\?\s*)?['"`]([\w.]+)['"`](?:\s*:\s*['"`]([\w.]+)['"`])?/g)].flatMap((m) => [m[1], m[2]]).filter(Boolean))];
    // Its words when it has few; otherwise what it does.
    const what = words.length && words.length <= 3 ? words.join('|') : value.getText(src).replace(/\s+/g, ' ').slice(0, 70);
    const id = `${short} ${name === 'onPress' ? '' : name + ' '}${what}`;
    const n = (seen.get(id) ?? 0) + 1;
    seen.set(id, n);
    out.push({ id: n > 1 ? `${id} (${n})` : id, line: src.getLineAndCharacterOfPosition(node.getStart(src)).line + 1, start: value.getStart(src), end: value.getEnd() });
  };
  (function walk(node) {
    if (ts.isJsxAttribute(node) && HANDLERS.test(node.name.getText(src)) && node.initializer?.expression) {
      const el = node.parent.parent;
      add(node, node.name.getText(src), node.initializer.expression, ts.isJsxOpeningElement(el) ? el.parent : el);
    } else if (ts.isPropertyAssignment(node) && HANDLERS.test(node.name.getText(src))) {
      add(node, node.name.getText(src), node.initializer, node.parent);
    } else if ((ts.isMethodDeclaration(node) || ts.isShorthandPropertyAssignment(node)) && ts.isObjectLiteralExpression(node.parent) && HANDLERS.test(node.name.getText(src))) {
      throw new Error(`${short}: write "${node.name.getText(src)}: ..." in full, or scripts/touches.cjs cannot follow it`);
    }
    ts.forEachChild(node, walk);
  })(src);
  return out;
}

function wrapped(file, text) {
  let out = text;
  // From the last to the first; one inside another is already in the outer text.
  const edits = touches(file, text).flatMap((t) => [[t.start, `__touch(${JSON.stringify(t.id)}, `, 1], [t.end, ')', 0]]);
  edits.sort((a, b) => b[0] - a[0] || b[2] - a[2]);
  for (const [at, what] of edits) out = out.slice(0, at) + what + out.slice(at);
  return edits.length ? out + TOUCH : text;
}

/** Every handler of the app. */
function list() {
  const out = [];
  (function dir(d) {
    for (const f of fs.readdirSync(d, { withFileTypes: true })) {
      const p = path.join(d, f.name);
      if (f.isDirectory()) dir(p);
      else if (/\.tsx?$/.test(f.name) && !/\.(test|d)\./.test(f.name)) out.push(...touches(p, fs.readFileSync(p, 'utf8')));
    }
  })(path.join(root, 'src'));
  return out;
}

module.exports = {
  list,
  transform(props) {
    const file = path.resolve(props.options?.projectRoot ?? root, props.filename);
    const mine = file.startsWith(path.join(root, 'src') + path.sep) && /\.tsx?$/.test(file);
    return require('@expo/metro-config/babel-transformer').transform(mine ? { ...props, src: wrapped(file, props.src) } : props);
  },
};
