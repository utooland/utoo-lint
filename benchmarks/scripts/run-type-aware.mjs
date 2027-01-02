// Opt-in experiment measuring the incremental cost of a separate TypeScript
// checker. Keep this out of shared-rule rankings and the normal lint path.
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdir, mkdtemp, readFile, realpath, rm, writeFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { cpus, tmpdir } from "node:os";
import { basename, dirname, join, resolve } from "node:path";
import { performance } from "node:perf_hooks";
import { fileURLToPath } from "node:url";
import { parseArgs, promisify } from "node:util";

const scriptDir = dirname(fileURLToPath(import.meta.url));
const benchDir = dirname(scriptDir);
const run = promisify(execFile);
const { values } = parseArgs({
  args: process.argv.slice(2).filter(arg => arg !== "--"),
  options: {
    files: { type: "string", default: "200" },
    runs: { type: "string", default: "9" },
    warmups: { type: "string", default: "1" },
    "typescript-dir": { type: "string", default: join(benchDir, ".tools/ts7") },
    output: { type: "string", default: join(benchDir, "results/type-aware.json") },
  },
});
const files = integer("files", 1);
const runs = integer("runs", 1);
const warmups = integer("warmups", 0);
const prefix = resolve(values["typescript-dir"]);
const output = resolve(values.output);
const exe = process.platform === "win32" ? "utoo-lint.exe" : "utoo-lint";
const binary = resolve(process.env.UTOO_LINT_BIN ?? join(benchDir, "../zig-out/bin", exe));
const rule = "@typescript-eslint/restrict-plus-operands";
const typescript = createRequire(join(prefix, "package.json"))("typescript/package.json").version;
assert.equal(typescript, "7.1.2", "Install the isolated TypeScript version documented in benchmarks/README.md");
const report = {
  files, runs, warmups, typescript, node: process.version, cpu: cpus()[0]?.model,
  platform: process.platform, arch: process.arch,
  binarySha256: createHash("sha256").update(await readFile(binary)).digest("hex"),
  scenarios: {},
};
const root = await realpath(await mkdtemp(join(tmpdir(), "utoo-lint-type-aware-")));
try {
  const sparse = Math.ceil(files / 10);
  for (const [label, active, candidates] of [
    ["none", 0, 0],
    ["comments", 0, sparse],
    ["sparse", sparse, sparse],
    ["dense", files, files],
  ]) {
    const dir = join(root, label);
    const expected = await generate(dir, active, candidates);
    const samples = { native: [], serial: [], parallel: [] };
    const modes = Object.keys(samples);
    for (let i = 0; i < warmups + runs; i++) {
      // Rotate the starting mode and exclude warmups, including their startup costs.
      for (let j = 0; j < modes.length; j++) {
        const mode = modes[(i + j) % modes.length];
        const sample = await measure(dir, mode, expected);
        if (i >= warmups) samples[mode].push(sample);
      }
    }
    const medianMs = Object.fromEntries(modes.map(mode => [mode, median(samples[mode].map(s => s.wallMs))]));
    const edits = active ? await measureEdits(dir, expected) : undefined;
    report.scenarios[label] = { active, candidates, medianMs, samples, edits };
    console.log(label, medianMs, edits ? { medianEditMs: edits.medianMs } : {});
  }
  await mkdir(dirname(output), { recursive: true });
  await writeFile(output, JSON.stringify(report, null, 2) + "\n");
} finally {
  await rm(root, { force: true, recursive: true });
}

function integer(name, min) {
  const value = Number(values[name]);
  assert.ok(Number.isSafeInteger(value) && value >= min, `Invalid --${name}: ${values[name]}`);
  return value;
}

function median(samples) {
  const sorted = samples.toSorted((a, b) => a - b);
  const mid = Math.floor(sorted.length / 2);
  return sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

async function generate(dir, active, candidates) {
  await mkdir(join(dir, "src"), { recursive: true });
  await writeFile(join(dir, "utlint.config.json"), JSON.stringify({
    rules: { [rule]: ["warn", { allowAny: false, checkCompoundAssignments: false }] },
  }));
  await writeFile(join(dir, "tsconfig.json"), JSON.stringify({
    compilerOptions: {
      target: "ES2022", module: "ESNext", moduleResolution: "bundler", strict: true,
      paths: { "@api": ["./api"] }, noEmit: true, types: [],
    },
    include: ["src/**/*.ts", "api.ts"],
  }));
  await writeFile(join(dir, "api.ts"), "export declare function read(): Promise<{ value: any; safe: number }>;\n");
  const local = [];
  const imported = [];
  for (let i = 0; i < files; i++) {
    const name = `input-${i}.ts`;
    let line = "  return [local, value, safe];";
    if (i < active) line = "  return [1 + local, 1 + value, 1 + safe];";
    else if (i < candidates) line += " // 1 + value";
    await writeFile(join(dir, "src", name), [
      'import { read } from "@api";',
      "export async function sum(local: any) {",
      "  const { value, safe } = await read();",
      line, "}", "",
    ].join("\n"));
    if (i < active) {
      for (const [identifier, hits] of [["local", local], ["value", imported]]) {
        const column = line.indexOf(identifier) + 1;
        hits.push([name, 4, column, 4, column + identifier.length]);
      }
    }
  }
  return { local, imported, candidates };
}

function sorted(hits) {
  return hits.map(([file, ...range]) => [basename(file), ...range].join(":")).sort();
}

async function measureEdits(dir, { local, imported }) {
  const { stdout } = await run(process.execPath, [
    join(scriptDir, "type-aware-worker.mjs"), prefix, String(2 * runs),
  ], { cwd: dir, maxBuffer: 64 * 1024 * 1024 });
  const { hits, safeHits, editMs: samples } = JSON.parse(stdout);
  assert.deepEqual(sorted(hits), sorted([...local, ...imported]));
  assert.deepEqual(sorted(safeHits), sorted(local));
  assert.equal(samples.length, 2 * runs);
  return { samples, medianMs: median(samples) };
}

async function measure(dir, mode, { local, imported, candidates }) {
  const options = { cwd: dir, maxBuffer: 64 * 1024 * 1024 };
  const native = () => run(binary, ["--config=utlint.config.json", "--format=json", "src"], options);
  const typed = () => run(process.execPath, [join(scriptDir, "type-aware-worker.mjs"), prefix], options);
  const start = performance.now();
  let base;
  let extra;
  if (mode === "parallel") {
    // Both processes must stop before the temporary project is removed.
    const results = await Promise.allSettled([native(), typed()]);
    for (const result of results) {
      if (result.status === "rejected") throw result.reason;
    }
    [base, extra] = results.map(result => result.value);
  } else {
    base = await native();
    if (mode === "serial") extra = await typed();
  }
  const wallMs = performance.now() - start;

  // Validate after timing. The typed process sees both the local and the
  // imported any. Do not count the local finding twice.
  const result = JSON.parse(base.stdout);
  assert.equal(result.files, files);
  const nativeHits = result.diagnostics.map(d => {
    assert.equal(d.ruleId, rule);
    assert.equal(d.severity, "warning");
    return [d.filePath, d.line, d.column, d.endLine, d.endColumn];
  });
  assert.deepEqual(sorted(nativeHits), sorted(local));
  if (!extra) return { wallMs, diagnostics: nativeHits.length };
  const { hits, ...phase } = JSON.parse(extra.stdout);
  assert.equal(phase.files, files);
  assert.equal(phase.candidates, candidates);
  assert.equal(phase.operands, 6 * local.length);
  assert.deepEqual(sorted(hits), sorted([...local, ...imported]));
  return { wallMs, diagnostics: hits.length, ...phase };
}
