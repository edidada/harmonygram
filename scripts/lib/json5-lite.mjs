/**
 * Minimal JSON5 reader: handles comments, trailing commas, single-quoted keys
 * and bare keys — the subset used by HarmonyOS `*.json5` manifests.
 *
 * A dependency-free parser is deliberate: the CI config check must run before
 * (and without) `npm install`, so a broken lockfile can never hide a broken
 * module manifest.
 */
export function parseJson5(source) {
  const stripped = stripComments(source);
  const json = toStrictJson(stripped);
  try {
    return JSON.parse(json);
  } catch (error) {
    throw new Error(`JSON5 parse error: ${error.message}`);
  }
}

function stripComments(source) {
  let out = '';
  let i = 0;
  let quote = null;
  while (i < source.length) {
    const ch = source[i];
    const next = source[i + 1];
    if (quote !== null) {
      out += ch;
      if (ch === '\\') {
        out += next === undefined ? '' : next;
        i += 2;
        continue;
      }
      if (ch === quote) {
        quote = null;
      }
      i++;
      continue;
    }
    if (ch === '"' || ch === "'") {
      quote = ch;
      out += ch;
      i++;
      continue;
    }
    if (ch === '/' && next === '/') {
      while (i < source.length && source[i] !== '\n') i++;
      continue;
    }
    if (ch === '/' && next === '*') {
      i += 2;
      while (i < source.length && !(source[i] === '*' && source[i + 1] === '/')) i++;
      i += 2;
      continue;
    }
    out += ch;
    i++;
  }
  return out;
}

function toStrictJson(source) {
  let out = '';
  let i = 0;
  let quote = null;
  while (i < source.length) {
    const ch = source[i];
    if (quote !== null) {
      if (ch === '\\') {
        out += ch + (source[i + 1] === undefined ? '' : source[i + 1]);
        i += 2;
        continue;
      }
      if (ch === quote) {
        quote = null;
        out += '"';
        i++;
        continue;
      }
      out += ch;
      i++;
      continue;
    }
    if (ch === '"' || ch === "'") {
      quote = ch;
      out += '"';
      i++;
      continue;
    }
    // Bare keys: identifier followed by a colon.
    if (/[A-Za-z_$]/.test(ch) && /[{,]\s*$/.test(out)) {
      let key = '';
      let j = i;
      while (j < source.length && /[A-Za-z0-9_$]/.test(source[j])) {
        key += source[j];
        j++;
      }
      while (j < source.length && /\s/.test(source[j])) j++;
      if (source[j] === ':') {
        out += `"${key}"`;
        i = j;
        continue;
      }
    }
    out += ch;
    i++;
  }
  // Remove trailing commas before a closing bracket.
  return out.replace(/,(\s*[}\]])/g, '$1');
}