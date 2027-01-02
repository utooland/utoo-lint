// Benchmark-only worker for the strict 'any' check on binary addition.
// The normal lint CLI keeps its current dependencies.
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { performance } from "node:perf_hooks";

const start = performance.now();
const inputs = readdirSync("src").map(name => resolve("src", name));
// A cheap necessary condition for '+'. False positives are fine. Keep the
// complete project for type resolution, including files with no candidates.
const candidates = inputs.filter(file => readFileSync(file, "utf8").includes("+"));
const scanned = performance.now();
const result = {
  files: inputs.length,
  candidates: candidates.length,
  scanMs: scanned - start,
  setupMs: 0,
  selectMs: 0,
  queryMs: 0,
  operands: 0,
  hits: [],
};

if (candidates.length > 0) {
  const require = createRequire(resolve(process.argv[2], "package.json"));
  const { API, TypeFlags, isErrorType } = require("typescript/sync");
  const { isBinaryExpression, SyntaxKind } = require("typescript/ast");
  const api = new API();
  try {
    const config = api.parseConfigFile(resolve("tsconfig.json"));
    assert.deepEqual(config.errors.map(d => d.code), []);
    let current = api.createSnapshot({
      createPrograms: [{ rootFiles: config.fileNames, compilerOptions: config.options }],
    });
    let program = current.operation.createdPrograms[0];
    try {
      assert.deepEqual(program.getProgramDiagnostics().map(d => d.code), []);
      result.setupMs = performance.now() - scanned;
      Object.assign(result, check(program));

      // Edit mode runs separately from the fresh-process samples. Only the
      // dependency changes. Re-query the same consumers on every snapshot.
      const editCount = Number(process.argv[3] ?? 0);
      if (editCount > 0) {
        const dependency = resolve("api.ts");
        const original = readFileSync(dependency, "utf8");
        const safe = original.replace("value: any", "value: number");
        const { createFileSystemLayer } = require("typescript/fs");
        result.editMs = [];
        for (let i = 0; i < editCount; i++) {
          const begin = performance.now();
          const id = program.id;
          const next = current.update({
            fileSystem: createFileSystemLayer([[dependency, i % 2 === 0 ? safe : original]]),
            ensurePrograms: [id],
          });
          program.dispose();
          current.dispose();
          current = next;
          program = next.getProgram(id);
          assert.ok(program, "Missing program after updating the dependency");
          const { hits } = check(program);
          result.editMs.push(performance.now() - begin);
          // Keep only the two expected states. Sending every range for
          // every edit would grow the report with files times iterations.
          if (i === 0) result.safeHits = hits;
          else assert.deepEqual(hits, i % 2 === 0 ? result.safeHits : result.hits);
        }
      }
    } finally {
      program?.dispose();
      current.dispose();
    }
  } finally {
    api.close();
  }

  function check(program) {
    const checker = program.getProject().checker;
    const begin = performance.now();
    const operands = [];
    for (const file of candidates) {
      const source = program.getSourceFile(file);
      assert.ok(source, file);
      function visit(node) {
        if (isBinaryExpression(node) && node.operatorToken.kind === SyntaxKind.PlusToken) {
          operands.push({ source, node: node.left }, { source, node: node.right });
        }
        node.forEachChild(visit);
      }
      visit(source);
    }
    const selected = performance.now();
    const types = operands.length ? checker.getTypeAtLocation(operands.map(entry => entry.node)) : [];
    const queryMs = performance.now() - selected;
    assert.equal(types.length, operands.length);
    const hits = [];
    types.forEach((type, i) => {
      // An unresolved import can also appear as 'any'. Reject it instead
      // of accidentally rewarding a checker that missed the dependency.
      assert.ok(!isErrorType(type), "Unresolved operand");
      if (!(type.flags & TypeFlags.Any)) return;
      const { source, node } = operands[i];
      const from = source.getLineAndCharacterOfPosition(node.getStart(source));
      const to = source.getLineAndCharacterOfPosition(node.end);
      hits.push([source.fileName, from.line + 1, from.character + 1, to.line + 1, to.character + 1]);
    });
    return { selectMs: selected - begin, queryMs, operands: operands.length, hits };
  }
}
process.stdout.write(JSON.stringify(result));
