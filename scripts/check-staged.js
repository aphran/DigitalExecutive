import { execFileSync } from 'node:child_process';

const paths = execFileSync('git', ['diff', '--cached', '--name-only', '--diff-filter=ACMR', '-z'], { encoding: 'utf8' })
  .split('\0').filter(Boolean);
const forbidden = /bosch/i;
const policyFile = 'scripts/check-staged.js';
let failed = false;

for (const path of paths) {
  if (path === policyFile) continue;
  const privatePath = /(^|\/)\.env(?:\..*)?$/.test(path) && path !== '.env.example';
  if (privatePath || path.startsWith('data/') || forbidden.test(path)) {
    console.error(`Commit blocked: private or company-specific path: ${path}`);
    failed = true;
    continue;
  }
  const contents = execFileSync('git', ['show', `:${path}`]);
  if (forbidden.test(contents.toString('utf8'))) {
    console.error(`Commit blocked: company-specific content in ${path}`);
    failed = true;
  }
}
if (failed) process.exitCode = 1;
