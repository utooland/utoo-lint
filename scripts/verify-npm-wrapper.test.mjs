import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { copyFileSync, mkdirSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';

const fixture = 'test/fixtures/bad.ts';

// Keep expected diagnostics out of the runner's ESLint problem matcher.
function checkWrapper(args, expectedExit, expectedRules) {
  const result = spawnSync(process.execPath, [
    'npm/utoo-lint/bin/utoo-lint.js', '--format=json', ...args,
  ], { encoding: 'utf8' });
  if (result.error) throw result.error;
  assert.equal(result.status, expectedExit, result.stderr || result.stdout);
  const report = JSON.parse(result.stdout);
  assert.equal(report.files, 1);
  const rules = report.diagnostics.map(({ ruleId, severity }) => [ruleId, severity]);
  assert.deepEqual(rules.sort(), expectedRules);
}

test('the staged npm wrapper accepts warnings without a config', () => {
  checkWrapper(['--no-config', fixture], 0, [
    ['eqeqeq', 'warning'],
    ['no-console', 'warning'],
    ['no-debugger', 'warning'],
    ['no-undef', 'warning'],
    ['no-var', 'warning'],
  ]);
});

test('the frontend config promotes equality and debugger diagnostics to errors', (t) => {
  const dir = mkdtempSync(join(tmpdir(), 'utoo-lint-wrapper-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const config = join(dir, 'utlint.config.json');
  const file = join(dir, 'src', 'bad.ts');
  mkdirSync(join(dir, 'src'));
  copyFileSync('npm/utoo-lint/configs/frontend.json', config);
  copyFileSync(fixture, file);
  checkWrapper([`--config=${config}`, file], 1, [
    ['eqeqeq', 'error'],
    ['no-console', 'warning'],
    ['no-debugger', 'error'],
  ]);
});
