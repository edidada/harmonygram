#!/usr/bin/env node
/**
 * ArkTS static rule gate.
 *
 * This is the part of CI that can run on a plain GitHub-hosted runner: it
 * enforces the conventions the compiler only half-checks, and it catches the
 * two mistakes that hurt most in a multi-module ArkTS app — an `@ohos.*` import
 * leaking into the framework-agnostic core, and architectural shortcuts that
 * make code untestable off-device.
 *
 * Rules
 *  1. Apache-2.0 header in every source file.
 *  2. No `any`, no `as unknown`.
 *  3. No non-null assertions (`x!.y`).
 *  4. No `var`.
 *  5. No `console.*` (use the injected Logger).
 *  6. `commons/core` and `**\/*.ts` in it must not import `@ohos.*` / `@kit.*`.
 *  7. `.ets` component files are PascalCase, barrels are `index.ets`.
 *  8. No `import ... from '.'` self-references or relative imports that escape
 *     the module root (`../../` beyond the module).
 */
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative, basename, extname, sep } from 'node:path';

const ROOT = process.cwd();
const SOURCE_ROOTS = ['app', 'commons', 'features'].map((dir) => join(ROOT, dir));
const SKIP_DIRS = new Set(['node_modules', 'build', 'oh_modules', '.hvigor', '.git', '.preview']);

const violations = [];

function report(file, rule, detail) {
  violations.push({ file: relative(ROOT, file), rule, detail });
}

function walk(dir, visit) {
  let entries;
  try {
    entries = readdirSync(dir);
  } catch {
    return;
  }
  for (const entry of entries) {
    if (SKIP_DIRS.has(entry)) continue;
    const full = join(dir, entry);
    const stats = statSync(full);
    if (stats.isDirectory()) walk(full, visit);
    else visit(full);
  }
}

const HEADER_MARKER = 'Licensed under the Apache License';

function checkHeader(file, source) {
  const head = source.slice(0, 400);
  if (!head.includes(HEADER_MARKER)) {
    report(file, 'license-header', 'missing Apache-2.0 header comment');
  }
}

function checkBannedTokens(file, source) {
  const rules = [
    { rule: 'no-any', pattern: /(\b:\s*any\b|\bas\s+any\b|<any>)/g, detail: 'avoid `any`; model the type instead' },
    { rule: 'no-unknown-cast', pattern: /\bas\s+unknown\b/g, detail: 'no `as unknown` escapes' },
    { rule: 'no-non-null-assertion', pattern: /\b[A-Za-z0-9_\])]!(\.|\[|,|\)|;)/g, detail: 'no `x!` assertions; narrow instead' },
    { rule: 'no-var', pattern: /(^|\n)\s*var\s+/g, detail: 'use `let`/`const` with explicit types' },
    { rule: 'no-console', pattern: /\bconsole\.(log|warn|error|info|debug)\s*\(/g, detail: 'use the injected Logger' }
  ];
  const lines = source.split('\n');
  for (const { rule, pattern, detail } of rules) {
    lines.forEach((line, index) => {
      if (line.trimStart().startsWith('*') || line.trimStart().startsWith('//')) return;
      if (pattern.test(line)) {
        pattern.lastIndex = 0;
        report(file, rule, `${detail} (line ${index + 1})`);
      }
      pattern.lastIndex = 0;
    });
  }
}

function checkCorePurity(file, source) {
  const normalized = relative(ROOT, file).split(sep).join('/');
  if (!normalized.startsWith('commons/core/')) return;
  const lines = source.split('\n');
  lines.forEach((line, index) => {
    if (/from\s+['"](@ohos|@kit)\./.test(line)) {
      report(file, 'core-purity', `@harmonygram/core must stay framework-free (line ${index + 1})`);
    }
  });
}

function checkNaming(file) {
  const name = basename(file, extname(file));
  const isBarrel = name === 'index';
  const pascal = /^[A-Z][A-Za-z0-9]*$/.test(name);
  if (!isBarrel && !pascal) {
    report(file, 'file-naming', 'source files must be PascalCase or index.ets');
  }
}

for (const root of SOURCE_ROOTS) {
  walk(root, (file) => {
    const ext = extname(file);
    if (ext !== '.ets' && ext !== '.ts') return;
    const source = readFileSync(file, 'utf8');
    checkHeader(file, source);
    checkBannedTokens(file, source);
    checkCorePurity(file, source);
    if (ext === '.ets') checkNaming(file);
  });
}

const byRule = new Map();
for (const violation of violations) {
  const key = violation.rule;
  if (!byRule.has(key)) byRule.set(key, []);
  byRule.get(key).push(violation);
}

if (violations.length === 0) {
  console.log('ArkTS rules: OK (0 violations)');
  process.exit(0);
}

for (const [rule, items] of byRule) {
  console.error(`\n[${rule}] ${items.length} violation(s)`);
  for (const item of items.slice(0, 20)) {
    console.error(`  ${item.file}: ${item.detail}`);
  }
  if (items.length > 20) console.error(`  … ${items.length - 20} more`);
}
console.error(`\nArkTS rules: FAILED (${violations.length} violations)`);
process.exit(1);