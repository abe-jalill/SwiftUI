// Optional, platform-independent syntax check. Does not type-check Apple framework calls.
// Install tooling in .tooling as described in docs/VALIDATION.md.
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..');
const Parser = require(path.join(root, '.tooling/node_modules/web-tree-sitter/tree-sitter.js'));

function sources(folder) {
  return fs.readdirSync(folder, { withFileTypes: true }).flatMap(entry => {
    const full = path.join(folder, entry.name);
    return entry.isDirectory() ? sources(full) : full.endsWith('.swift') ? [full] : [];
  });
}

(async () => {
  await Parser.init();
  const language = await Parser.Language.load(path.join(root, '.tooling/node_modules/tree-sitter-wasms/out/tree-sitter-swift.wasm'));
  const parser = new Parser();
  parser.setLanguage(language);
  const files = [...sources(path.join(root, 'Latch')), ...sources(path.join(root, 'LatchTests'))];
  let problems = 0;
  for (const file of files) {
    const tree = parser.parse(fs.readFileSync(file, 'utf8'));
    function inspect(node) {
      if (node.type === 'ERROR' || node.isMissing()) {
        console.error(`${path.relative(root, file)}:${node.startPosition.row + 1}:${node.startPosition.column + 1} ${node.type}: ${node.text.slice(0, 140)}`);
        problems++;
        return;
      }
      for (const child of node.children) inspect(child);
    }
    inspect(tree.rootNode);
    tree.delete();
  }
  parser.delete();
  if (!problems) fs.writeSync(1, `PASS: Swift syntax parsed in ${files.length} files. Native type-checking and XCTest still require Xcode.\n`);
  process.exitCode = problems ? 1 : 0;
})().catch(error => { console.error(error); process.exitCode = 1; });
