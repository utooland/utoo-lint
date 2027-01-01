import assert from "node:assert/strict";
import { createRequire } from "node:module";
import test from "node:test";

const require = createRequire(import.meta.url);
const { parseForESLint } = require("../lib/estree-parser.cjs");
const { directiveLocations, sourceLineStartIndices } = require("../lib/source-locations.cjs");

for (const extension of ["jsx", "tsx"]) {
  test(`${extension} values decode JSX entities once and preserve raw text`, () => {
    const raw = "&amp;amp; &#x1f430; &lt;";
    const text = `<div title="${raw}">${raw}</div>`;
    const { ast, diagnostics } = parseForESLint(text, { filePath: `input.${extension}` });
    const element = ast.body[0].expression;
    const attribute = element.openingElement.attributes[0].value;
    const child = element.children[0];

    assert.deepEqual(diagnostics, []);
    assert.equal(attribute.value, "&amp; 🐰 <");
    assert.equal(attribute.raw, `"${raw}"`);
    assert.equal(child.value, "&amp; 🐰 <");
    assert.equal(child.raw, raw);
    assert.equal(text.slice(...attribute.range), attribute.raw);
    assert.equal(text.slice(...child.range), raw);
    assert.equal(ast.tokens.find((token) => token.start === child.start).value, child.value);
  });
}

test("TypeScript enum and mapped type bindings reach ESLint scope analysis", () => {
  const text = "enum Status { Active }; type Mapping<T> = { [K in keyof T]: T[K] };";
  const { ast, diagnostics, scopeManager } = parseForESLint(text, { filePath: "input.ts" });
  const enumeration = ast.body[0];
  const mappedType = ast.body[2].typeAnnotation;
  const scopes = scopeManager().scopes;

  assert.deepEqual(diagnostics, []);
  assert.equal(enumeration.body.members[0].id.parent, enumeration.body.members[0]);
  assert.equal(mappedType.key.parent, mappedType);
  assert.equal(mappedType.constraint.typeAnnotation.typeName.parent.type, "TSTypeReference");
  assert.deepEqual(scopes.find((scope) => scope.type === "tsEnum").variables.map(({ name }) => name), ["Active"]);
  const mappedScope = scopes.find((scope) => scope.type === "mappedType");
  assert.equal(mappedScope.set.get("K").references.length, 1);
  assert.equal(mappedScope.through.every(({ resolved }) => resolved?.name === "T"), true);
});

for (const extension of ["js", "jsx", "ts", "tsx"]) {
  test(`${extension} template tokens preserve delimiters and UTF-16 ranges`, () => {
    const text = "const 前缀 = '🐰';\nconst result = `hello ${前缀}!`;\nconst empty = ``;";
    const { ast, diagnostics } = parseForESLint(text, {
      filePath: `input.${extension}`,
      ecmaFeatures: { jsx: extension !== "js" }
    });
    const template = ast.body[1].declarations[0].init;
    const empty = ast.body[2].declarations[0].init;
    const tokens = ast.tokens.filter(({ type }) => type === "Template");

    assert.deepEqual(diagnostics, []);
    assert.deepEqual(tokens.map(({ value }) => value), ["`hello ${", "}!`", "``"]);
    assert.deepEqual(template.quasis.map(({ range }) => text.slice(...range)), ["`hello ${", "}!`"]);
    assert.equal(text.slice(...empty.quasis[0].range), "``");
    assert.equal(template.expressions[0].range[0], text.lastIndexOf("前缀"));
    assert.equal(template.loc.start.line, 2);
  });
}

test("comments and hashbangs retain UTF-16 ranges and stay out of the token stream", () => {
  const text = "#!/usr/bin/env node\n// 🐰 leading\nconst 前缀 = /* inner 🐰 */ '🐰'; // trailing\n";
  const { ast, diagnostics } = parseForESLint(text, { filePath: "input.js" });

  assert.deepEqual(diagnostics, []);
  assert.deepEqual(ast.comments.map(({ type, value }) => ({ type, value })), [
    { type: "Hashbang", value: "/usr/bin/env node" },
    { type: "Line", value: " 🐰 leading" },
    { type: "Block", value: " inner 🐰 " },
    { type: "Line", value: " trailing" }
  ]);
  assert.deepEqual(ast.comments.map(({ range }) => text.slice(...range)), [
    "#!/usr/bin/env node", "// 🐰 leading", "/* inner 🐰 */", "// trailing"
  ]);
  assert.deepEqual(ast.comments[2].loc, {
    start: { line: 3, column: 11 },
    end: { line: 3, column: 25 }
  });
  assert.deepEqual(ast.tokens.map(({ value }) => value), ["const", "前缀", "=", "'🐰'", ";"]);
  assert.equal("hashbang" in ast, false);
});

test("directive locations match the token stream across consecutive comments and EOF", () => {
  for (const newline of ["\n", "\r\n", "\r", "\u2028", "\u2029"]) {
    const text = [
      "#!/usr/bin/env node",
      "/* header */",
      "// utlint-ignore-all no-console",
      "// utlint-ignore no-debugger",
      "\u00a0/* note */ debugger;",
      "void 0; /* utlint-ignore no-debugger */",
      "/* note */",
      "debugger;",
      "// utlint-ignore no-debugger",
    ].join(newline);
    const { ast } = parseForESLint(text, { filePath: "directives.js" });
    const comments = ast.comments.filter(({ type }) => type !== "Hashbang");
    const locate = directiveLocations(text, comments, sourceLineStartIndices(text));
    assert.equal(comments.length, 7);
    for (const [index, comment] of comments.entries()) {
      if (!comment.value.includes("utlint-ignore")) continue;
      const next = ast.tokens.find((token) => token.start >= comment.range[1]);
      assert.deepEqual(locate(comment, index), {
        topLevel: comment.range[0] < ast.tokens[0].start,
        nextCodeLine: next?.loc.start.line ?? null,
      });
    }
  }
});

test("ambient module attributes are visited in source order and decorated for plugins", () => {
  const text = 'declare module "*.css" with { type: "css" } {}';
  const { ast, diagnostics, visitorKeys, scopeManager } = parseForESLint(text, { filePath: "styles.d.ts" });
  assert.deepEqual(diagnostics, []);
  const declaration = ast.body[0];
  const [attribute] = declaration.attributes;
  assert.deepEqual(visitorKeys[declaration.type], ["id", "attributes", "body"]);
  assert.equal(attribute.parent, declaration);
  assert.equal(attribute.key.parent, attribute);
  assert.equal(attribute.value.parent, attribute);
  assert.equal(text.slice(...attribute.range), 'type: "css"');
  assert.equal(attribute.loc.start.column, text.indexOf("type:"));
  assert.equal(ast.tokens.find((token) => token.start === attribute.key.start).type, "Identifier");
  assert.equal(scopeManager().globalScope.through.length, 0);
});

test("type queries retain private identifiers and do not create variable references", () => {
  const text = "class C { #field = 1; copy: typeof this.#field; }";
  const { ast, diagnostics, scopeManager } = parseForESLint(text, { filePath: "input.ts" });
  assert.deepEqual(diagnostics, []);
  const query = ast.body[0].body.body[1].typeAnnotation.typeAnnotation.exprName;
  assert.equal(query.right.type, "PrivateIdentifier");
  assert.equal(query.right.parent, query);
  assert.equal(text.slice(...query.right.range), "#field");
  assert.equal(scopeManager().globalScope.through.length, 0);
});

test("hashbangs end at every JavaScript line terminator", () => {
  for (const newline of ["\n", "\r\n", "\r", "\u2028", "\u2029"]) {
    const text = "#!/usr/bin/env node" + newline + "const x = 1;";
    const { ast, diagnostics } = parseForESLint(text, { filePath: "input.js" });
    assert.deepEqual(diagnostics, []);
    assert.equal(ast.comments[0].value, "/usr/bin/env node");
    assert.deepEqual(ast.body[0].loc.start, { line: 2, column: 0 });
    assert.deepEqual(ast.tokens[0].loc.start, ast.body[0].loc.start);
  }
});

test("parse diagnostics retain source spans", () => {
  const text = "const value = ;";
  const { diagnostics } = parseForESLint(text, { filePath: "input.js" });

  assert.ok(diagnostics.length > 0);
  assert.equal(diagnostics[0].severity, "error");
  assert.equal(text.slice(diagnostics[0].start, diagnostics[0].end), ";");
});
