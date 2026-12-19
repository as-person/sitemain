// somov Toolbox feed: the Settings page items (_src/data/settings.json) turned into toolbox/items.json,
// which the toolbox window reads from https://somov.org/toolbox/. One list feeds both the site and the toolbox.
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const KIND_BY_EXT = { reg: 'reg', bat: 'script', cmd: 'script', exe: 'exe', zip: 'archive', rar: 'archive' };

const kindOf = item => {
  const first = item.file ?? item.downloads?.[0]?.file;
  if (first) return KIND_BY_EXT[first.split('.').pop().toLowerCase()] ?? 'link';
  if (item.commands) return 'commands';
  if (item.keys) return 'info';
  return 'link';
};

const urlOf = (cdn, file) => (/^https:/.test(file) ? file : `${cdn}${file}`);

const CURL = 'C:/Windows/System32/curl.exe';
const sha256 = data => createHash('sha256').update(data).digest('hex');

// What only the toolbox needs (its own texts, "already on" checks, undo files): _src/data/toolbox-items.json
const readExtra = root => JSON.parse(readFileSync(join(root, '_src', 'data', 'toolbox-items.json'), 'utf8'));
const undoFile = (site, id) => `${site}/toolbox/undo/${id}.reg`;

// Every file the toolbox may start: name on dl3 or full address
export function toolboxFiles(settings, extra, site) {
  const files = settings.items.flatMap(i => [
    extra[i.id]?.file ?? i.file,
    ...(i.downloads ?? []).map(d => d.file),
    extra[i.id]?.undo ? undoFile(site, i.id) : null,
  ]);
  return [...new Set(files.filter(Boolean))];
}

// Size and SHA-256 of every file: the toolbox does not start a file that differs. Kept in _src/data/toolbox-files.json.
// Each build asks the server for the stamp (ETag) of all files at once and downloads again only those that are new or
// were replaced. So after a file on dl3 is replaced, the site has to be built and published (GitPush).
function fileInfo(root, files, { cdn, site }) {
  const path = join(root, '_src', 'data', 'toolbox-files.json');
  const known = existsSync(path) ? JSON.parse(readFileSync(path, 'utf8')) : {};
  const info = {};
  const remote = [];
  for (const file of files) {
    if (!file.startsWith(`${site}/`)) { remote.push(file); continue; }
    const data = readFileSync(join(root, decodeURIComponent(file.slice(site.length + 1))));   // it lives in this repo
    info[file] = { size: data.length, sha256: sha256(data) };
  }
  let stamps = [];
  try {
    const args = remote.flatMap(file => ['-o', 'NUL', urlOf(cdn, file)]);
    const out = execFileSync(CURL, ['-sIZ', '--max-time', '30', '-w', '%{url_effective}|%{http_code}|%header{content-length}-%header{etag}\\n', ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] });
    stamps = out.split(/\r?\n/).filter(Boolean).map(line => line.split('|'));
  } catch (e) {
    stamps = String(e.stdout ?? '').split(/\r?\n/).filter(Boolean).map(line => line.split('|'));   // one of them failed
  }
  for (const file of remote) {
    const [, code, stamp] = stamps.find(([url]) => url === urlOf(cdn, file)) ?? [];
    if (code !== '200') {
      console.warn(`Toolbox: ${file}: the server answered ${code ?? 'nothing'}, the old size and hash stay`);
      if (known[file]) info[file] = known[file];
      continue;
    }
    if (known[file]?.stamp === stamp) { info[file] = known[file]; continue; }
    const tmp = join(tmpdir(), `somov-toolbox-hash-${process.pid}`);
    console.log(`Toolbox: new or replaced file ${file}, reading it`);
    try {
      execFileSync(CURL, ['-sf', '-o', tmp, urlOf(cdn, file)]);
      const data = readFileSync(tmp);
      info[file] = { size: data.length, sha256: sha256(data), stamp };
    } finally { rmSync(tmp, { force: true }); }
  }
  writeIfChanged(path, JSON.stringify(info, null, 2) + '\n');
  return info;
}

export function buildToolboxFeed(settings, { cdn, site, info = {}, extra = {} }) {
  // a file is a name on dl3 or a full https:// address (the small Windows 10 .reg files live on the site: toolbox/win10/)
  const fileEntry = (file, label, check) => ({
    ...(label ? { label } : {}),
    url: urlOf(cdn, file),
    name: decodeURIComponent(file.split('/').pop()),
    ...(info[file] ? { size: info[file].size, sha256: info[file].sha256 } : {}),
    ...(check ? { check } : {}),
  });
  const items = settings.items.map(item => ({ ...item, ...extra[item.id] })).map(item => ({
    id: item.id,
    category: item.category,
    title: item.title,
    desc: item.desc,
    ...(item.warning ? { warning: typeof item.warning === 'string' ? { en: item.warning, ru: item.warning } : item.warning } : {}),
    advanced: item.advanced === true,
    ...(item.os ? { os: item.os } : {}),
    kind: kindOf(item),
    files: item.file ? [fileEntry(item.file, null, item.check)] : (item.downloads ?? []).map(d => fileEntry(d.file, d.label, item.files?.[d.label])),
    ...(item.run ? { run: item.run } : {}),
    ...(item.start ? { start: item.start } : {}),   // like run, for an archive that toolboxes before 1.1.0 cannot unpack
    ...(item.undo ? { undo: fileEntry(undoFile(site, item.id)) } : {}),
    ...(item.restart || item.tags?.includes('reboot') ? { restart: true } : {}),
    ...(item.commands ? { commands: item.commands.map(c => ({ label: c.label, code: c.code })) } : {}),
    ...(item.keys ? { keys: item.keys } : {}),
    page: { en: `${site}/tweaks/${item.id}`, ru: `${site}/ru/tweaks/${item.id}` },
  }));
  return { schema: 1, categories: settings.categories.map(c => ({ id: c.id, title: c.title })), items };
}

export function writeToolboxFeed(root, settings, options) {
  const dir = join(root, 'toolbox');
  mkdirSync(dir, { recursive: true });
  const extra = readExtra(root);
  const info = fileInfo(root, toolboxFiles(settings, extra, options.site), options);
  writeIfChanged(join(dir, 'items.json'), JSON.stringify(buildToolboxFeed(settings, { info, extra, ...options }), null, 1) + '\n');

  // version.json: what the installed toolboxes compare against; the hash guards the self-update
  const scriptPath = join(dir, 'somov-toolbox.ps1');
  if (!existsSync(scriptPath)) return;
  const script = readFileSync(scriptPath);
  const version = script.toString('utf8').match(/\$ToolboxVersion = '([\d.]+)'/)?.[1];
  if (!version) throw new Error('somov-toolbox.ps1: $ToolboxVersion not found');
  writeIfChanged(join(dir, 'version.json'), JSON.stringify({ version, sha256: createHash('sha256').update(script).digest('hex') }) + '\n');

  // The zip for the site download: Windows' own tar makes real zip files (Git's tar does not)
  // Made again only when a file in it changed: tar stores each file's last-access time, which every build moves
  // (the script is read for its hash), so a fresh zip always differed and went into every commit with nothing new
  const zip = join(dir, 'somov-toolbox.zip');
  const files = ['somov-toolbox.ps1', 'Start somov Toolbox.cmd', 'items.json', 'somov.ico'];
  if (zipHolds(zip, dir, files)) return;
  rmSync(zip, { force: true });
  execFileSync('C:/Windows/System32/tar.exe', ['-a', '-c', '-f', zip, '-C', dir, ...files]);
}

// Rewriting an unchanged file gives it a new time, and tar puts that time into the zip: the zip then changed on
// every build and went into every commit with nothing new in it. Same content: the file (and its time) stays.
function writeIfChanged(path, text) {
  if (existsSync(path) && readFileSync(path, 'utf8') === text) return;
  writeFileSync(path, text);
}

// True when the zip already holds exactly these files with exactly their current bytes
function zipHolds(zip, dir, files) {
  if (!existsSync(zip)) return false;
  try {
    const tar = 'C:/Windows/System32/tar.exe';
    const listed = execFileSync(tar, ['-t', '-f', zip], { encoding: 'utf8' }).split(/\r?\n/).filter(Boolean);
    if (listed.length !== files.length || !files.every(name => listed.includes(name))) return false;
    return files.every(name => execFileSync(tar, ['-x', '-O', '-f', zip, name], { maxBuffer: 64 * 1024 * 1024 })
      .equals(readFileSync(join(dir, name))));
  } catch {
    return false;   // unreadable: make it again
  }
}
