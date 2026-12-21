// Copies the About page texts from the Flutter app into web/public/about-data.js
// so the website About matches the app word for word.
//
//   node tools/about-data.mjs          writes public/about-data.js
//   node tools/about-data.mjs --check  exits 1 when the file is out of date
//
// It reads Dart constant lists with a small parser that understands strings,
// numbers, Color(0x...), lists, maps, records and constructor calls. Nothing
// else from the app is copied.
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const appLib = new URL('../../app/lib/', import.meta.url);
const output = new URL('../public/about-data.js', import.meta.url);

function tokenize(source) {
  const tokens = [];
  let i = 0;
  while (i < source.length) {
    const c = source[i];
    if (/\s/.test(c)) { i++; continue; }
    if (source.startsWith('//', i)) { i = source.indexOf('\n', i); if (i < 0) break; continue; }
    if (source.startsWith('/*', i)) { i = source.indexOf('*/', i) + 2; continue; }
    if (c === "'" || c === '"') {
      let value = '';
      i++;
      while (source[i] !== c) {
        if (source[i] === '\\') {
          const next = source[i + 1];
          value += { n: '\n', t: '\t', r: '\r' }[next] ?? next;
          i += 2;
        } else {
          value += source[i++];
        }
      }
      i++;
      const last = tokens.at(-1);
      // Adjacent string literals are one string in Dart.
      if (last?.type === 'string') last.value += value;
      else tokens.push({ type: 'string', value });
      continue;
    }
    const number = /^(0x[0-9a-fA-F]+|\d+(\.\d+)?)/.exec(source.slice(i));
    if (number) {
      tokens.push({ type: 'number', value: Number(number[0]), raw: number[0] });
      i += number[0].length;
      continue;
    }
    const word = /^[A-Za-z_$][\w$]*/.exec(source.slice(i));
    if (word) {
      tokens.push({ type: 'ident', value: word[0] });
      i += word[0].length;
      continue;
    }
    tokens.push({ type: 'punct', value: c });
    i++;
  }
  return tokens;
}

function parseValue(tokens, at) {
  const token = tokens[at];
  if (!token) throw new Error('Unexpected end of Dart literal.');
  if (token.type === 'string') return [token.value, at + 1];
  if (token.type === 'number') return [token.value, at + 1];
  if (token.type === 'punct' && token.value === '[') return parseList(tokens, at + 1, ']');
  if (token.type === 'punct' && token.value === '{') return parseMap(tokens, at + 1);
  if (token.type === 'punct' && token.value === '(') return parseGroup(tokens, at + 1);
  if (token.type === 'ident') {
    if (token.value === 'true' || token.value === 'false') return [token.value === 'true', at + 1];
    if (token.value === 'const') return parseValue(tokens, at + 1);
    if (tokens[at + 1]?.value === '(') {
      const [args, next] = parseGroup(tokens, at + 2);
      if (token.value === 'Color') {
        const hex = tokens[at + 2].raw.slice(-6).toUpperCase();
        return [`#${hex}`, next];
      }
      return [args, next];
    }
    return [token.value, at + 1];
  }
  throw new Error(`Unexpected ${token.value} in Dart literal.`);
}

function parseList(tokens, at, close) {
  const items = [];
  while (tokens[at].value !== close) {
    const [value, next] = parseValue(tokens, at);
    items.push(value);
    at = next;
    if (tokens[at].value === ',') at++;
  }
  return [items, at + 1];
}

function parseMap(tokens, at) {
  const map = {};
  while (tokens[at].value !== '}') {
    const [key, afterKey] = parseValue(tokens, at);
    if (tokens[afterKey].value !== ':') throw new Error('Expected : in Dart map.');
    const [value, next] = parseValue(tokens, afterKey + 1);
    map[key] = value;
    at = next;
    if (tokens[at].value === ',') at++;
  }
  return [map, at + 1];
}

/** A record, tuple or argument list: an object when fields are named. */
function parseGroup(tokens, at) {
  const positional = [];
  const named = {};
  let hasNamed = false;
  while (tokens[at].value !== ')') {
    if (tokens[at].type === 'ident' && tokens[at + 1]?.value === ':') {
      const name = tokens[at].value;
      const [value, next] = parseValue(tokens, at + 2);
      named[name] = value;
      hasNamed = true;
      at = next;
    } else {
      const [value, next] = parseValue(tokens, at);
      positional.push(value);
      at = next;
    }
    if (tokens[at].value === ',') at++;
  }
  return [hasNamed ? named : positional, at + 1];
}

/** Parses the literal that follows [marker] in [file]. */
function extract(file, marker) {
  const source = readFileSync(new URL(file, appLib), 'utf8');
  const start = source.indexOf(marker);
  if (start < 0) throw new Error(`${marker} not found in ${file}`);
  const tokens = tokenize(source.slice(start + marker.length));
  let at = 0;
  // Skip generic type arguments such as <String, String>.
  while (tokens[at].value !== '[' && tokens[at].value !== '{') at++;
  return parseValue(tokens, at)[0];
}

function extractEnum(file, name) {
  const source = readFileSync(new URL(file, appLib), 'utf8');
  const start = source.indexOf(`enum ${name} {`);
  const body = source.slice(start, source.indexOf(';', start));
  const values = {};
  for (const match of body.matchAll(/(\w+)\(\s*'((?:[^'\\]|\\.)*)',\s*'((?:[^'\\]|\\.)*)',?\s*\)/g)) {
    values[match[1]] = [match[2].replace(/\\'/g, "'"), match[3].replace(/\\'/g, "'")];
  }
  return values;
}

export function buildAboutData() {
  const realm = 'features/settings/about_realm_page.dart';
  const extras = 'features/settings/about_extras.dart';
  const fun = 'features/settings/about_fun.dart';
  const arcade = 'features/settings/arcade_commentary.dart';
  const schema = /static const schemaVersion = (\d+);/.exec(
    readFileSync(new URL('data/local_item_repository.dart', appLib), 'utf8'),
  );
  return {
    excuses: extract(realm, 'List<String> _excuses ='),
    dwellRoasts: extract(realm, '_dwellRoasts ='),
    majorVersions: extract(realm, 'List<_MajorVersionInfo> _majorVersions ='),
    threats: extract(realm, '_threatCatalog ='),
    commentary: [
      extract(arcade, 'List<String> tier0Boot ='),
      extract(arcade, 'List<String> tier1Momentum ='),
      extract(arcade, 'List<String> tier2Spree ='),
      extract(arcade, 'List<String> tier3Overclocked ='),
      extract(arcade, 'List<String> tier4Deity ='),
    ],
    deadBugs: extract(extras, 'const deadBugs ='),
    releaseTaglines: extract(extras, 'const releaseTaglines ='),
    committee: extract(extras, 'const committee ='),
    knownIssues: extract(extras, 'const knownIssues ='),
    fakeNoteTitles: extract(fun, 'const fakeNoteTitles ='),
    sponsorAds: extract(fun, 'const sponsorAds ='),
    chat: extract(fun, 'const _chat ='),
    hotTakes: extract(fun, 'const committeeHotTakes ='),
    madeUp: extract(fun, 'const madeUp ='),
    achievements: extractEnum('settings/pact_achievements.dart', 'PactAchievement'),
    schemaVersion: schema ? Number(schema[1]) : null,
  };
}

export function renderAboutData(data = buildAboutData()) {
  return [
    '// Generated by web/tools/about-data.mjs from the Flutter app About page.',
    '// Do not edit by hand: change the app, then run `node tools/about-data.mjs`.',
    `export const appAbout = ${JSON.stringify(data, null, 2)};`,
    '',
  ].join('\n');
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const fresh = renderAboutData();
  if (process.argv.includes('--check')) {
    const current = readFileSync(output, 'utf8');
    if (current !== fresh) {
      console.error('web/public/about-data.js is out of date. Run: node tools/about-data.mjs');
      process.exit(1);
    }
    console.log('about-data.js matches the app.');
  } else {
    writeFileSync(output, fresh);
    console.log('Wrote public/about-data.js');
  }
}
