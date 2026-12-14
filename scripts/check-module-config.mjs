#!/usr/bin/env node
/**
 * Module manifest gate.
 *
 * Validates the multi-module graph without the HarmonyOS SDK: build-profile
 * wiring, module.json5 metadata, oh-package dependency edges (existence, no
 * cycles), resource references and version consistency.
 *
 * Everything here is a failure that otherwise only shows up minutes into a
 * device build, so it runs on every pull request.
 */
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative, dirname, basename } from 'node:path';
import { parseJson5 } from './lib/json5-lite.mjs';

const ROOT = process.cwd();
const problems = [];
const notes = [];

const fail = (scope, message) => problems.push(`${scope}: ${message}`);
const read = (path) => readFileSync(path, 'utf8');
const load = (path) => {
  try {
    return parseJson5(read(path));
  } catch (error) {
    fail(relative(ROOT, path), `cannot parse: ${error.message}`);
    return null;
  }
};

const rootBuild = load(join(ROOT, 'build-profile.json5'));
const rootPackage = load(join(ROOT, 'package.json'));
const rootOh = load(join(ROOT, 'oh-package.json5'));

if (rootPackage && rootOh && rootPackage.version !== rootOh.version) {
  fail('version', `package.json ${rootPackage.version} != oh-package.json5 ${rootOh.version}`);
}
if (rootBuild === null || rootOh === null) {
  console.error('manifest gate cannot continue: root manifests are invalid');
  process.exit(1);
}

const modules = Array.isArray(rootBuild.modules) ? rootBuild.modules : [];
if (modules.length === 0) fail('build-profile.json5', 'no modules declared');

const declared = new Map();

for (const entry of modules) {
  const scope = `module ${entry.name}`;
  const dir = join(ROOT, entry.srcPath || '');
  if (!entry.name) fail('build-profile.json5', 'module without a name');
  if (!entry.srcPath) fail(scope, 'missing srcPath');
  if (!existsSync(dir) || !statSync(dir).isDirectory()) {
    fail(scope, `srcPath ${entry.srcPath} does not exist`);
    continue;
  }

  const required = ['oh-package.json5', 'build-profile.json5', 'hvigorfile.ts', join('src', 'main', 'module.json5')];
  for (const file of required) {
    if (!existsSync(join(dir, file))) fail(scope, `missing ${file}`);
  }

  const moduleJsonPath = join(dir, 'src', 'main', 'module.json5');
  const moduleJson = existsSync(moduleJsonPath) ? load(moduleJsonPath) : null;
  const ohPackagePath = join(dir, 'oh-package.json5');
  const ohPackage = existsSync(ohPackagePath) ? load(ohPackagePath) : null;

  if (moduleJson && moduleJson.module) {
    if (moduleJson.module.name !== entry.name) {
      fail(scope, `module.json5 declares name "${moduleJson.module.name}"`);
    }
    const type = moduleJson.module.type;
    if (type !== 'entry' && type !== 'har' && type !== 'shared') {
      fail(scope, `unsupported module type "${type}"`);
    }
    if (type === 'entry' && !Array.isArray(moduleJson.module.abilities)) {
      fail(scope, 'entry module must declare abilities');
    }
    if (Array.isArray(moduleJson.module.deviceTypes) && moduleJson.module.deviceTypes.length === 0) {
      fail(scope, 'deviceTypes must not be empty');
    }
  } else if (moduleJson) {
    fail(scope, 'module.json5 has no "module" object');
  }

  if (ohPackage) {
    declared.set(entry.name, { dir, ohPackage, type: moduleJson?.module?.type, packageName: ohPackage.name });
    if (ohPackage.version !== rootOh.version) {
      fail(scope, `oh-package version ${ohPackage.version} != root ${rootOh.version}`);
    }
    if (ohPackage.main && !existsSync(join(dir, ohPackage.main))) {
      fail(scope, `main entry ${ohPackage.main} does not exist`);
    }
  }
}

// Dependency edges: must exist, must not cycle.
const pkgToModule = new Map();
for (const [name, info] of declared) {
  pkgToModule.set(info.packageName, name);
}

const edges = new Map();
for (const [name, info] of declared) {
  const deps = info.ohPackage.dependencies || {};
  const targets = [];
  for (const [depName, spec] of Object.entries(deps)) {
    if (typeof spec === 'string' && spec.startsWith('file:')) {
      const depDir = join(info.dir, spec.slice('file:'.length));
      if (!existsSync(depDir)) {
        fail(`module ${name}`, `dependency ${depName} points at a missing path (${spec})`);
        continue;
      }
      if (!existsSync(join(depDir, 'oh-package.json5'))) {
        fail(`module ${name}`, `dependency ${depName} has no oh-package.json5`);
        continue;
      }
      const depPackage = parseJson5(read(join(depDir, 'oh-package.json5')));
      if (depPackage.name !== depName) {
        fail(`module ${name}`, `dependency alias ${depName} resolves to ${depPackage.name}`);
      }
      targets.push(pkgToModule.get(depName) ?? depName);
    }
  }
  edges.set(name, targets);
}

const state = new Map();
function visit(node, trail) {
  if (state.get(node) === 'done') return;
  if (state.get(node) === 'visiting') {
    fail('dependency graph', `cycle detected: ${[...trail, node].join(' -> ')}`);
    return;
  }
  state.set(node, 'visiting');
  for (const next of edges.get(node) || []) {
    if (!edges.has(next)) {
      fail(`module ${node}`, `depends on undeclared module ${next}`);
      continue;
    }
    visit(next, [...trail, node]);
  }
  state.set(node, 'done');
}
for (const name of edges.keys()) visit(name, []);

// Any module directory on disk must be registered in build-profile.json5.
for (const group of ['commons', 'features']) {
  const groupDir = join(ROOT, group);
  if (!existsSync(groupDir)) continue;
  for (const entry of readdirSync(groupDir)) {
    const moduleJsonPath = join(groupDir, entry, 'src', 'main', 'module.json5');
    if (!existsSync(moduleJsonPath)) continue;
    if (!declared.has(entry)) {
      fail(`${group}/${entry}`, 'module exists on disk but is not declared in build-profile.json5');
    }
  }
}

// Resource references in the entry module.
const entryName = [...declared.entries()].find(([, info]) => info.type === 'entry')?.[0];
if (!entryName) {
  fail('build-profile.json5', 'no entry module found');
} else {
  const info = declared.get(entryName);
  const moduleJson = parseJson5(read(join(info.dir, 'src', 'main', 'module.json5')));
  const base = join(info.dir, 'src', 'main', 'resources', 'base');
  const strings = existsSync(join(base, 'element', 'string.json'))
    ? new Set(parseJson5(read(join(base, 'element', 'string.json'))).string.map((item) => item.name))
    : new Set();
  const colors = existsSync(join(base, 'element', 'color.json'))
    ? new Set(parseJson5(read(join(base, 'element', 'color.json'))).color.map((item) => item.name))
    : new Set();
  const media = existsSync(join(base, 'media'))
    ? new Set(readdirSync(join(base, 'media')).map((file) => basename(file).replace(/\.[^.]+$/, '')))
    : new Set();

  const text = read(join(info.dir, 'src', 'main', 'module.json5'));
  for (const [, name] of text.matchAll(/\$string:([A-Za-z0-9_]+)/g)) {
    if (!strings.has(name)) fail(`module ${entryName}`, `missing string resource "${name}"`);
  }
  for (const [, name] of text.matchAll(/\$color:([A-Za-z0-9_]+)/g)) {
    if (!colors.has(name)) fail(`module ${entryName}`, `missing color resource "${name}"`);
  }
  for (const [, name] of text.matchAll(/\$media:([A-Za-z0-9_]+)/g)) {
    if (!media.has(name)) fail(`module ${entryName}`, `missing media resource "${name}"`);
  }

  const mainElement = moduleJson.module?.mainElement;
  const ability = (moduleJson.module?.abilities || []).find((item) => item.name === mainElement);
  if (!ability) {
    fail(`module ${entryName}`, `mainElement "${mainElement}" has no matching ability`);
  } else if (!existsSync(join(info.dir, 'src', 'main', ability.srcEntry || ''))) {
    fail(`module ${entryName}`, `ability srcEntry ${ability.srcEntry} does not exist`);
  }

  if (typeof moduleJson.module?.pages === 'string' && moduleJson.module.pages.startsWith('$profile:')) {
    const profileName = moduleJson.module.pages.slice('$profile:'.length);
    const profilePath = join(base, 'profile', `${profileName}.json`);
    if (!existsSync(profilePath)) {
      fail(`module ${entryName}`, `pages profile ${profileName}.json does not exist`);
    } else {
      const profile = JSON.parse(read(profilePath));
      for (const page of profile.src || []) {
        if (!existsSync(join(info.dir, 'src', 'main', 'ets', `${page}.ets`))) {
          fail(`module ${entryName}`, `page "${page}" has no ${page}.ets`);
        }
      }
      notes.push(`${entryName}: ${(profile.src || []).length} page(s) verified`);
    }
  }
}

if (problems.length === 0) {
  console.log(`Manifests: OK (${declared.size} modules, ${[...edges.values()].flat().length} dependency edges)`);
  for (const note of notes) console.log(`  ${note}`);
  process.exit(0);
}

console.error(`Manifests: FAILED (${problems.length} problem(s))`);
for (const problem of problems) console.error(`  ${problem}`);
process.exit(1);