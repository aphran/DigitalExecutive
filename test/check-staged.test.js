import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const script = fileURLToPath(new URL('../scripts/check-staged.js', import.meta.url));

test('staged-content guard checks the index without reading unstaged edits', t => {
  const directory = mkdtempSync(join(tmpdir(), 'staged-guard-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const git = (...args) => execFileSync('git', args, { cwd: directory, stdio: 'pipe' });
  const check = () => spawnSync(process.execPath, [script], { cwd: directory, encoding: 'utf8' });
  const blocked = ['bo', 'sch'].join('');
  git('init', '-q');
  writeFileSync(join(directory, 'example.txt'), 'generic content');
  git('add', 'example.txt');
  writeFileSync(join(directory, 'example.txt'), blocked);
  assert.equal(check().status, 0);
  git('add', 'example.txt');
  assert.equal(check().status, 1);
  git('rm', '--cached', '-q', 'example.txt');
  writeFileSync(join(directory, '.env'), 'private');
  git('add', '.env');
  assert.equal(check().status, 1);
  git('rm', '--cached', '-q', '.env');
  writeFileSync(join(directory, `${blocked}.txt`), 'generic content');
  git('add', `${blocked}.txt`);
  assert.equal(check().status, 1);
});
