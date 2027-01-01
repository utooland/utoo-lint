import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

import {
  UtooLintWasmError,
  createUtooLint,
} from "../npm/@utoo/lint-wasm/index.js";

const wasmPath = process.argv[2];
if (!wasmPath) throw new Error("usage: node tests/wasm.mjs <utoo-lint.wasm>");

const wasmBytes = await readFile(wasmPath);
const wasmModule = await WebAssembly.compile(wasmBytes);
const linter = await createUtooLint({ wasm: wasmModule });
const rawInstance = await WebAssembly.instantiate(wasmModule, {});
const textEncoder = new TextEncoder();
const textDecoder = new TextDecoder();

function callRaw(source, optionsJson) {
  const { alloc, free, lint: rawLint, memory } = rawInstance.exports;
  const sourceBytes = typeof source === "string" ? textEncoder.encode(source) : source;
  const optionsBytes = textEncoder.encode(optionsJson);
  const sourceLength = sourceBytes.length || 1;
  const optionsLength = optionsBytes.length || 1;
  const sourcePtr = alloc(sourceBytes.length);
  let optionsPtr = 0;
  let resultPtr = 0;
  let resultLength = 0;

  try {
    new Uint8Array(memory.buffer, sourcePtr, sourceBytes.length).set(sourceBytes);
    optionsPtr = alloc(optionsBytes.length);
    new Uint8Array(memory.buffer, optionsPtr, optionsBytes.length).set(optionsBytes);
    resultPtr = rawLint(sourcePtr, sourceBytes.length, optionsPtr, optionsBytes.length);
    assert.notEqual(resultPtr, 0);
    const payloadLength = new DataView(memory.buffer).getUint32(resultPtr, true);
    resultLength = payloadLength + 4;
    const payload = new Uint8Array(memory.buffer, resultPtr + 4, payloadLength).slice();
    return JSON.parse(textDecoder.decode(payload));
  } finally {
    if (resultPtr !== 0) free(resultPtr, resultLength);
    if (optionsPtr !== 0) free(optionsPtr, optionsLength);
    free(sourcePtr, sourceLength);
  }
}

test("exports a standalone ABI v1 module", () => {
  assert.deepEqual(WebAssembly.Module.imports(wasmModule), []);
  const exports = new Set(WebAssembly.Module.exports(wasmModule).map((item) => item.name));
  for (const name of ["memory", "abi_version", "alloc", "free", "lint"]) {
    assert.ok(exports.has(name), `missing WebAssembly export ${name}`);
  }
  assert.equal(linter.abiVersion, 1);
});

test("uses defaults only when rules is absent", () => {
  const defaults = linter.lint("debugger;", { filePath: "input.js" });
  assert.ok(defaults.diagnostics.some((item) => item.ruleId === "no-debugger"));

  const empty = linter.lint("debugger;", { filePath: "input.js", rules: {} });
  assert.ok(!empty.diagnostics.some((item) => item.ruleId === "no-debugger"));
});

test("no-namespace defaults reject declarations while preserving explicit and external-module allowances", () => {
  const rule = "@typescript-eslint/no-namespace";
  const source = "declare namespace API { const value: number; }";
  for (const [setting, count, definitionCount] of [
    ["error", 1, 0],
    [2, 1, 0],
    [[2, {}], 1, 0],
    [[2, { allowDefinitionFiles: false }], 1, 1],
    [[2, { allowDeclarations: true, allowDefinitionFiles: false }], 0, 0],
  ]) {
    for (const [filePath, expected] of [["case.ts", count], ["case.d.ts", definitionCount], ["case.d.mts", definitionCount], ["case.d.cts", definitionCount]]) {
      const options = { filePath, rules: { [rule]: setting } };
      const result = linter.lint(source, options);
      assert.equal(result.diagnostics.length, expected, `${JSON.stringify(setting)}: ${filePath}`);
      assert.ok(result.diagnostics.every((item) => item.ruleId === rule && item.severity === "error"));
      const externalSource = "declare module 'foo' { export const value: number; }";
      const external = linter.lint(filePath.endsWith(".cts") ? externalSource : `export {}; ${externalSource}`, options);
      assert.deepEqual(external.diagnostics, []);
    }
  }
});

test("TypeScript private type queries and ambient module attributes survive the WASM boundary", () => {
  const source = "class C { #id = 1; copy: typeof this.#id; #unused = 2; }";
  const result = linter.lint(source, {
    filePath: "fields.ts",
    rules: { "no-unused-private-class-members": "error" },
  });
  assert.deepEqual(result.diagnostics.map(({ ruleId, column }) => [ruleId, column]), [
    ["no-unused-private-class-members", source.indexOf("#unused") + 1],
  ]);
  const ambient = linter.lint('declare module "*.css" with { type: "css" } {}', {
    filePath: "styles.d.ts",
    rules: {},
  });
  assert.deepEqual(ambient.diagnostics, []);
});

test("returns every overlapping ESLint suppression", () => {
  const source = [
    "/* eslint-disable no-extra-semi -- generated */",
    "const value = 1;; // eslint-disable-line no-extra-semi -- intentional",
    "void value;",
    "",
  ].join("\n");
  const result = linter.lint(source, {
    filePath: "overlapping-directives.js",
    rules: { "no-extra-semi": "error" },
  });

  assert.deepEqual(result.diagnostics, []);
  assert.equal(result.suppressedDiagnostics.length, 1);
  assert.deepEqual(result.suppressedDiagnostics[0].suppressions, [
    { kind: "directive", justification: "generated" },
    { kind: "directive", justification: "intentional" },
  ]);
  assert.equal(result.suppressedDiagnostics[0].suppression.justification, "intentional");
});

test("validates unknown ESLint disable rules independently of enabled rules", () => {
  const source = "// eslint-disable-next-line unknown-rule\ndebugger;";
  for (const rules of [{ "no-debugger": "error" }, {}]) {
    const result = linter.lint(source, { filePath: "unknown-disable.js", rules });
    const unknown = result.diagnostics.find((item) => item.ruleId === "unknown-rule");
    assert.equal(unknown.message, "Definition for rule 'unknown-rule' was not found.");
    assert.equal(unknown.severity, "error");
    assert.deepEqual([unknown.line, unknown.column, unknown.endLine, unknown.endColumn], [1, 1, 1, 41]);
    assert.equal(result.diagnostics.length, Object.keys(rules).length + 1);
    assert.deepEqual(result.suppressedDiagnostics, []);
  }
  const known = linter.lint("// eslint-disable-next-line no-debugger\ndebugger;", {
    filePath: "known-disable.js", rules: { "no-debugger": "error" },
  });
  assert.deepEqual(known.diagnostics, []);
  assert.equal(known.suppressedDiagnostics.length, 1);
});

test("parses JS, TS, JSX, and TSX by file name", () => {
  const fixtures = [
    ["input.js", "export const value = 1;"],
    ["input.ts", "export const value: number = 1;"],
    ["input.jsx", "export const value = <div />;"],
    ["input.tsx", "export const value: JSX.Element = <div />;"],
  ];

  for (const [filePath, source] of fixtures) {
    const result = linter.lint(source, { filePath, rules: {} });
    assert.deepEqual(
      result.diagnostics.filter((item) => item.ruleId === "parse"),
      [],
      filePath,
    );
  }
});

test("returns parser failures as diagnostics", () => {
  const result = linter.lint("const = ;", { filePath: "input.js", rules: {} });
  assert.ok(result.diagnostics.some((item) => item.ruleId === "parse"));
});

test("strict syntax stays fatal independently of rules and respects script mode", () => {
  for (const source of ["let x = 1; delete x;", "with (obj) {}"]) {
    const result = linter.lint(source, { filePath: "input.js", rules: {} });
    assert.equal(result.diagnostics.length, 1);
    assert.equal(result.diagnostics[0].ruleId, "parse");
    assert.equal(result.diagnostics[0].severity, "error");
    const sloppy = linter.lint(source, { filePath: "input.js", sourceType: "script", rules: {} });
    assert.deepEqual(sloppy.diagnostics, []);
    const strict = linter.lint(`/* eslint-disable */\n'use strict'; ${source}`, { filePath: "input.cjs", rules: {} });
    assert.equal(strict.diagnostics.length, 1);
    assert.equal(strict.diagnostics[0].ruleId, "parse");
    const unknownDirective = linter.lint(`// eslint-disable-next-line unknown-rule\n${source}`, { filePath: "input.js", rules: {} });
    assert.deepEqual(unknownDirective.diagnostics.map(({ ruleId }) => ruleId), ["parse"]);
    assert.deepEqual(strict.suppressedDiagnostics, []);
  }
});

test("applies configured severity and UTF-16 ranges", () => {
  const source = `const emoji = "😀中";\nconsole.log(emoji);`;
  const result = linter.lint(source, {
    filePath: "unicode.js",
    rules: { "no-console": "warn" },
  });
  const diagnostic = result.diagnostics.find((item) => item.ruleId === "no-console");
  assert.ok(diagnostic);
  assert.equal(diagnostic.severity, "warning");
  assert.match(source.slice(...diagnostic.range), /console/);
  assert.equal(result.offsetEncoding, "utf-16");
  assert.equal(result.diagnosticsSource, "input");
});

test("applies no-magic-numbers Number and BigInt ignore values", () => {
  const result = linter.lint("call(7, 8n, 9);", {
    filePath: "numbers.js",
    rules: { "no-magic-numbers": ["error", { ignore: [7, "8n"] }] },
  });
  const diagnostics = result.diagnostics.filter(
    (item) => item.ruleId === "no-magic-numbers",
  );
  assert.equal(diagnostics.length, 1);
  assert.equal(diagnostics[0].message, "No magic number: 9.");
});

test("applies configured Jest versions to version-aware rules", () => {
  const source = "jest.runTimersToTime(1000);";
  const oldJest = linter.lint(source, {
    filePath: "input.js",
    settings: { jest: { version: "21.4.0" } },
    rules: { "jest/no-deprecated-functions": "error" },
  });
  assert.equal(oldJest.diagnostics.length, 0);

  const newJest = linter.lint(source, {
    filePath: "input.js",
    settings: { jest: { version: 22 } },
    rules: { "jest/no-deprecated-functions": "error" },
  });
  assert.equal(newJest.diagnostics.length, 1);
  assert.equal(newJest.diagnostics[0].ruleId, "jest/no-deprecated-functions");
  assert.equal(newJest.diagnostics[0].fixes.length, 2);
});

test("reports exports from files containing Jest tests", () => {
  const result = linter.lint(
    "export const helper = 1; test('export', () => expect(helper).toBe(1));",
    {
      filePath: "input.js",
      rules: { "jest/no-export": "error" },
    },
  );
  assert.equal(result.diagnostics.length, 1);
  assert.equal(result.diagnostics[0].ruleId, "jest/no-export");
  assert.equal(result.diagnostics[0].message, "Do not export from a test file");
});

test("reports focused Jest tests with non-automatic suggestions", () => {
  const source = "context.only('suite', () => {});";
  const result = linter.lint(source, {
    filePath: "input.js",
    settings: { jest: { globalAliases: { describe: ["context"] } } },
    rules: { "jest/no-focused-tests": "error" },
  });
  assert.equal(result.diagnostics.length, 1);
  assert.equal(result.diagnostics[0].ruleId, "jest/no-focused-tests");
  assert.equal(result.diagnostics[0].fixes.length, 0);
  assert.deepEqual(result.diagnostics[0].suggestions, [
    { desc: "Remove focus from test", fix: [{ range: [7, 12], text: "" }] },
  ]);

  const fixed = linter.lintAndFix(source, {
    filePath: "input.js",
    settings: { jest: { globalAliases: { describe: ["context"] } } },
    rules: { "jest/no-focused-tests": "error" },
  });
  assert.equal(fixed.fixed, false);
  assert.equal(fixed.output, source);
});

test("reports identical Jest titles at the same suite level", () => {
  const result = linter.lint(
    "describe('group', () => { it('same', () => {}); test('same', () => {}); });",
    {
      filePath: "input.js",
      rules: { "jest/no-identical-title": "error" },
    },
  );
  assert.equal(result.diagnostics.length, 1);
  assert.equal(result.diagnostics[0].ruleId, "jest/no-identical-title");
  assert.equal(
    result.diagnostics[0].message,
    "Test title is used multiple times in the same describe block",
  );
});

test("reports interpolation in inline Jest snapshots", () => {
  const result = linter.lint(
    "expect(value).toMatchInlineSnapshot({}, `${value}`);",
    {
      filePath: "input.js",
      rules: { "jest/no-interpolation-in-snapshots": "error" },
    },
  );
  assert.equal(result.diagnostics.length, 1);
  assert.equal(result.diagnostics[0].ruleId, "jest/no-interpolation-in-snapshots");
  assert.equal(
    result.diagnostics[0].message,
    "Do not use string interpolation inside of snapshots",
  );
});

test("fixes array types without changing readonly precedence", () => {
  const options = {
    filePath: "arrays.ts",
    rules: { "@typescript-eslint/array-type": ["error", { default: "array-simple", readonly: "array" }] },
  };
  const result = linter.lintAndFix("type T = [[number, number][], ReadonlyArray<A | B>[number]];", options);
  assert.equal(result.output, "type T = [Array<[number, number]>, (readonly (A | B)[])[number]];");
  assert.deepEqual(result.diagnostics, []);
  assert.equal(linter.lintAndFix(result.output, options).fixed, false);
});

test("reports and fixes Jasmine globals", () => {
  const source = [
    "jasmine.any(String);",
    "jasmine.DEFAULT_TIMEOUT_INTERVAL = 5000;",
  ].join("\n");
  const result = linter.lintAndFix(source, {
    filePath: "input.js",
    rules: { "jest/no-jasmine-globals": "error" },
  });
  assert.equal(result.fixed, true);
  assert.equal(result.diagnostics.length, 0);
  assert.equal(result.output, [
    "expect.any(String);",
    "jest.setTimeout(5000);",
  ].join("\n"));
});

test("reports imports from mock directories", () => {
  const result = linter.lint(
    [
      "import mock from './__mocks__/mock.js';",
      "import('./nested/__mocks__/dynamic.js');",
      "require('./__mocks__/commonjs.js');",
    ].join("\n"),
    {
      filePath: "input.js",
      rules: { "jest/no-mocks-import": "error" },
    },
  );
  assert.equal(result.diagnostics.length, 3);
  assert.ok(result.diagnostics.every(({ ruleId }) => ruleId === "jest/no-mocks-import"));
});

test("reports standalone expects and honors custom test blocks", () => {
  const result = linter.lint(
    [
      "customTest('works', () => expect(true).toBe(true));",
      "describe('suite', () => expect(true).toBe(true));",
    ].join("\n"),
    {
      filePath: "input.js",
      rules: {
        "jest/no-standalone-expect": [
          "error",
          { additionalTestBlockFunctions: ["customTest"] },
        ],
      },
    },
  );
  assert.equal(result.diagnostics.length, 1);
  assert.equal(result.diagnostics[0].ruleId, "jest/no-standalone-expect");
  assert.equal(result.diagnostics[0].message, "Expect must be inside of a test block");
});

test("validates describe callbacks", () => {
  const result = linter.lint(
    [
      "describe('invalid', async done => { return value; });",
      "describe.each([1])('%s', value => {});",
    ].join("\n"),
    {
      filePath: "input.js",
      rules: { "jest/valid-describe-callback": "error" },
    },
  );
  assert.deepEqual(
    result.diagnostics.map(({ ruleId, message }) => ({ ruleId, message })),
    [
      { ruleId: "jest/valid-describe-callback", message: "No async describe callback" },
      {
        ruleId: "jest/valid-describe-callback",
        message: "Unexpected argument(s) in describe callback",
      },
      {
        ruleId: "jest/valid-describe-callback",
        message: "Unexpected return statement in describe callback",
      },
    ],
  );
});

test("reports floating expectation-bearing promise chains", () => {
  const result = linter.lint(
    [
      "it('floating', () => { load().then(value => expect(value).toBeDefined()); });",
      "it('awaited', async () => { await load().catch(error => expect(error).toBeDefined()); });",
    ].join("\n"),
    {
      filePath: "input.js",
      rules: { "jest/valid-expect-in-promise": "error" },
    },
  );
  assert.equal(result.diagnostics.length, 1);
  assert.equal(result.diagnostics[0].ruleId, "jest/valid-expect-in-promise");
  assert.equal(
    result.diagnostics[0].message,
    "This promise should either be returned or awaited to ensure the expects in its chain are called",
  );
});

test("validates expect chains with configured argument and async matcher options", () => {
  const result = linter.lint(
    [
      "expect().pass();",
      "expect(1, 'message').toBe(1);",
      "expect(Promise.resolve(1)).toSettle();",
      "expect(Promise.resolve(1)).toResolve();",
    ].join("\n"),
    {
      filePath: "input.js",
      rules: {
        "jest/valid-expect": [
          "error",
          { minArgs: 0, maxArgs: 2, asyncMatchers: ["toSettle"] },
        ],
      },
    },
  );
  assert.equal(result.diagnostics.length, 1);
  assert.equal(result.diagnostics[0].ruleId, "jest/valid-expect");
  assert.equal(result.diagnostics[0].message, "Async assertions must be awaited or returned");
});

test("validates and fixes Jest titles with configured options", () => {
  const source = [
    "describe(makeName(), () => {});",
    "test('test forbidden ', () => {});",
  ].join("\n");
  const options = {
    filePath: "input.ts",
    rules: {
      "jest/valid-title": [
        "error",
        {
          ignoreTypeOfDescribeName: true,
          disallowedWords: ["forbidden"],
        },
      ],
    },
  };
  const checked = linter.lint(source, options);
  assert.equal(checked.diagnostics.length, 1);
  assert.equal(checked.diagnostics[0].ruleId, "jest/valid-title");
  assert.equal(checked.diagnostics[0].message, '"forbidden" is not allowed in test titles');

  const fixed = linter.lintAndFix("it('it works ', () => {});", {
    filePath: "input.tsx",
    rules: { "jest/valid-title": "error" },
  });
  assert.equal(fixed.fixed, true);
  assert.equal(fixed.output, "it('works', () => {});");
  assert.equal(fixed.diagnostics.length, 0);
});

test("respects legacy restrict-plus-operands compound assignment options", () => {
  const rule = "@typescript-eslint/restrict-plus-operands";
  for (const check of [false, true]) {
    const result = linter.lint("let n: number = 0; n += 'x'; n + 'x';", {
      filePath: "compound.ts",
      rules: { [rule]: ["warn", { checkCompoundAssignments: check }] },
    });
    const diagnostics = result.diagnostics.filter((item) => item.ruleId === rule);
    assert.equal(diagnostics.length, check ? 2 : 1);
  }
});

test("applies control-flow-aware no-useless-assignment analysis", () => {
  const result = linter.lint(
    "let value = 1; console.log(value); value = 2;",
    {
      filePath: "assignment.js",
      rules: { "no-useless-assignment": "error" },
    },
  );
  const diagnostics = result.diagnostics.filter(
    (item) => item.ruleId === "no-useless-assignment",
  );
  assert.equal(diagnostics.length, 1);
  assert.equal(
    diagnostics[0].message,
    "This assigned value is not used in subsequent statements.",
  );
});

test("applies autofixes and reports diagnostics against output", () => {
  const result = linter.lintAndFix("const value = 1;;;", {
    filePath: "fix.js",
    rules: { "no-extra-semi": "error" },
  });
  assert.equal(result.mode, "fix");
  assert.equal(result.diagnosticsSource, "output");
  assert.equal(result.fixed, true);
  assert.equal(result.output, "const value = 1;");
  assert.equal(result.passes, 1);
  assert.ok(result.appliedDiagnostics > 0);
  assert.ok(!result.diagnostics.some((item) => item.ruleId === "no-extra-semi"));
});

test("prefer-destructuring only rewrites untyped bindings", () => {
  const result = linter.lintAndFix("const id: number = item.id, label = item.label;", {
    filePath: "typed.ts",
    rules: { "prefer-destructuring": "warn" },
  });
  assert.equal(result.output, "const id: number = item.id, {label} = item;");
  assert.deepEqual(result.diagnostics.map((item) => item.ruleId), ["prefer-destructuring"]);
});

test("preserves suppression metadata", () => {
  const source = "// utlint-ignore no-debugger: generated breakpoint\ndebugger;";
  const result = linter.lint(source, {
    filePath: "suppressed.js",
    rules: { "no-debugger": "error" },
  });
  assert.equal(result.diagnostics.length, 0);
  assert.equal(result.suppressedDiagnostics.length, 1);
  assert.equal(result.suppressedDiagnostics[0].ruleId, "no-debugger");
  assert.equal(result.suppressedDiagnostics[0].suppression?.justification, "generated breakpoint");
});

test("reports filesystem-backed rules as skipped", () => {
  const result = linter.lint('import value from "./missing.js";', {
    filePath: "input.js",
    rules: { "import/no-unresolved": "error" },
  });
  assert.deepEqual(result.skippedRules, ["import/no-unresolved"]);
});

test("returns structured configuration errors", () => {
  assert.throws(
    () => linter.lint("value;", { rules: { "not-a-rule": "error" } }),
    (error) => {
      assert.ok(error instanceof UtooLintWasmError);
      assert.equal(error.code, "UNKNOWN_RULE");
      assert.equal(error.ruleId, "not-a-rule");
      return true;
    },
  );
});

test("returns structured raw ABI request errors", () => {
  assert.equal(callRaw("value;", "{").error.code, "INVALID_OPTIONS_JSON");
  for (const sourceType of ["unknown", null, 1]) {
    assert.equal(callRaw("delete x;", JSON.stringify({ version: 1, sourceType, rules: {} })).error.code, "INVALID_OPTIONS");
  }
  assert.equal(
    callRaw("value;", JSON.stringify({ version: 2 })).error.code,
    "UNSUPPORTED_VERSION",
  );
  assert.equal(
    callRaw(new Uint8Array([0xff]), JSON.stringify({ version: 1 })).error.code,
    "INVALID_UTF8",
  );
});

test("supports empty and repeated calls across memory growth", () => {
  for (let index = 0; index < 25; index += 1) {
    const source = index === 24 ? `const text = "${"x".repeat(200_000)}";` : "";
    const result = linter.lint(source, { filePath: "input.js", rules: {} });
    assert.equal(result.ok, true);
  }
});

test("React Compiler use-memo works in WebAssembly", () => {
  const ruleId = "react-hooks/use-memo";
  const source = "import {useMemo as calculate} from 'react'; function Component() { return calculate(async (value) => value, []); }";
  const result = linter.lint(source, { filePath: "component.tsx", rules: { [ruleId]: "warn" } });
  assert.equal(result.diagnostics.length, 2);
  assert.ok(result.diagnostics.every((item) => item.ruleId === ruleId && item.severity === "warning" && item.fixes.length === 0));
  const disabled = linter.lint(source, { filePath: "component.tsx" });
  assert.ok(!disabled.diagnostics.some((item) => item.ruleId === ruleId));
});

test("React Compiler void-use-memo works in WebAssembly", () => {
  const ruleId = "react-hooks/void-use-memo";
  const source = "import {useMemo as calculate} from 'react'; function Component() { return calculate(() => {}, []); }";
  const result = linter.lint(source, { filePath: "component.tsx", rules: { [ruleId]: "warn" } });
  assert.equal(result.diagnostics.length, 1);
  assert.ok(result.diagnostics.every((item) => item.ruleId === ruleId && item.severity === "warning" && item.fixes.length === 0));
  const disabled = linter.lint(source, { filePath: "component.tsx" });
  assert.ok(!disabled.diagnostics.some((item) => item.ruleId === ruleId));
});

test("React Compiler purity works in WebAssembly", () => {
  const ruleId = "react-hooks/purity";
  const source = 'function Component() { return Math.random(); }';
  const result = linter.lint(source, { filePath: "component.tsx", rules: { [ruleId]: "warn" } });
  assert.equal(result.diagnostics.length, 1);
  assert.ok(result.diagnostics.every((item) => item.ruleId === ruleId && item.severity === "warning" && item.fixes.length === 0));
  const disabled = linter.lint(source, { filePath: "component.tsx" });
  assert.ok(!disabled.diagnostics.some((item) => item.ruleId === ruleId));
});

test("React Compiler set-state-in-render works in WebAssembly", () => {
  const ruleId = "react-hooks/set-state-in-render";
  const source = "import {useState as state} from 'react'; function Component() { const [,update] = state(0); update(1); return null; }";
  const result = linter.lint(source, { filePath: "component.tsx", rules: { [ruleId]: "warn" } });
  assert.equal(result.diagnostics.length, 1);
  assert.ok(result.diagnostics.every((item) => item.ruleId === ruleId && item.severity === "warning" && item.fixes.length === 0));
  const disabled = linter.lint(source, { filePath: "component.tsx" });
  assert.ok(!disabled.diagnostics.some((item) => item.ruleId === ruleId));
});

test("React Compiler use-memo resolves CommonJS and indirect values in WebAssembly", () => {
  const ruleId = "react-hooks/use-memo";
  const result = linter.lint("const {useMemo: memo} = require('react'); const calc = async value => value; function Component() { return memo(calc, []); }", { filePath: "component.tsx", rules: { [ruleId]: "error" } });
  assert.equal(result.diagnostics.length, 2);
  assert.ok(result.diagnostics.every((item) => item.ruleId === ruleId));
});

test("React Compiler void-use-memo resolves CommonJS and indirect values in WebAssembly", () => {
  const ruleId = "react-hooks/void-use-memo";
  const result = linter.lint("const {useMemo: memo} = require('react'); function Component() { const calc = () => {}; return memo(calc, []); }", { filePath: "component.tsx", rules: { [ruleId]: "error" } });
  assert.equal(result.diagnostics.length, 1);
  assert.ok(result.diagnostics.every((item) => item.ruleId === ruleId));
});

test("React Compiler purity resolves CommonJS and indirect values in WebAssembly", () => {
  const ruleId = "react-hooks/purity";
  const result = linter.lint("const {useMemo: memo} = require('react'); const random = Math.random; const calc = () => random(); function Component() { return memo(calc, []); }", { filePath: "component.tsx", rules: { [ruleId]: "error" } });
  assert.equal(result.diagnostics.length, 1);
  assert.ok(result.diagnostics.every((item) => item.ruleId === ruleId));
});

test("React Compiler set-state-in-render resolves CommonJS and indirect values in WebAssembly", () => {
  const ruleId = "react-hooks/set-state-in-render";
  const result = linter.lint("const {useState: state} = require('react'); function Component() { const [,setter] = state(0); const update = setter; for (let i=0; i<3; i++) {} update(1); return null; }", { filePath: "component.tsx", rules: { [ruleId]: "error" } });
  assert.equal(result.diagnostics.length, 1);
  assert.ok(result.diagnostics.every((item) => item.ruleId === ruleId));
});
