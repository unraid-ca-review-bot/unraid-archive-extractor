<?php
/* Archive Extractor for Unraid: backend for the page (file browser and jobs).
 * Called by POST from ArchiveExtractor.page; the CSRF token is checked by the
 * Unraid webGUI itself before the request gets here. */

const PLUGIN = 'archive.extractor';
const JOBS   = '/var/run/archive.extractor/jobs';
const BIN    = '/usr/local/emhttp/plugins/archive.extractor/bin/7zz';
const RUNNER = '/usr/local/emhttp/plugins/archive.extractor/scripts/extract.sh';
const ARCHIVE_EXT = 'rar|zip|7z|tar|tgz|tbz|tbz2|txz|tzst|tlz|gz|bz2|xz|zst|lz|lzma|lz4|z|cab|iso|arj|cpio|rpm|deb|wim|xar|lzh|lha|jar|apk|squashfs|vhd|vhdx|vmdk|qcow2';
const TAR_COMPRESSED = '/\.(tar\.(gz|bz2|xz|zst|lz|lzma|lz4|z)|tgz|tbz2?|txz|tzst|tlz)$/i';

header('Content-Type: application/json; charset=utf-8');
require_once __DIR__ . '/i18n.php';
$LANG = ae_lang($_POST['lang'] ?? '');
function T($key, ...$a) { global $LANG; return ae_t($LANG, $key, ...$a); }

function out($data) {
  echo json_encode($data, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE | JSON_INVALID_UTF8_SUBSTITUTE);
  exit;
}
function fail($msg) { out(['error' => $msg]); }

/* Normalizes a path and checks that it is inside /mnt.
 * With $mustExist=false it accepts a path that does not exist yet (it will be created). */
function safe_path($p, $mustExist = true) {
  $p = trim((string)$p);
  if ($p === '' || $p[0] !== '/') return false;
  if ($mustExist) {
    $r = realpath($p);
  } else {
    $rest = [];
    $q = rtrim($p, '/');
    while ($q !== '' && $q !== '/' && !file_exists($q)) {
      array_unshift($rest, basename($q));
      $q = dirname($q);
    }
    foreach ($rest as $x) if ($x === '.' || $x === '..' || $x === '') return false;
    $r = realpath($q === '' ? '/' : $q);
    if ($r !== false && $rest) $r = rtrim($r, '/') . '/' . implode('/', $rest);
  }
  if ($r === false) return false;
  if ($r !== '/mnt' && strpos($r, '/mnt/') !== 0) return false;
  return $r;
}

/* 'archive' (extractable), 'first' (first part of a set), 'volume' (another part) or null. */
function classify($name) {
  $n = strtolower($name);
  if (preg_match('/\.part0*1\.rar$/', $n)) return 'first';
  if (preg_match('/\.part\d+\.rar$/', $n)) return 'volume';
  if (preg_match('/\.r\d{2,3}$/', $n)) return 'volume';
  if (preg_match('/\.z\d{2}$/', $n)) return 'volume';
  if (preg_match('/\.0*1$/', $n) && preg_match('/\.\d{3,}$/', $n)) return 'first';
  if (preg_match('/\.\d{3,}$/', $n)) return 'volume';
  if (preg_match('/\.(' . ARCHIVE_EXT . ')$/', $n)) return 'archive';
  return null;
}

/* Every file that makes up the archive (to delete them when done). */
function volumes($path) {
  $dir = dirname($path);
  $b = basename($path);
  $pat = null;
  if (preg_match('/^(.*)\.part0*1\.rar$/i', $b, $m))
    $pat = '/^' . preg_quote($m[1], '/') . '\.part\d+\.rar$/i';
  elseif (preg_match('/^(.*)\.rar$/i', $b, $m))
    $pat = '/^' . preg_quote($m[1], '/') . '\.(rar|r\d{2,3})$/i';
  elseif (preg_match('/^(.*)\.0*1$/', $b, $m) && preg_match('/\.\d{3,}$/', $b))
    $pat = '/^' . preg_quote($m[1], '/') . '\.\d{3,}$/';
  elseif (preg_match('/^(.*)\.zip$/i', $b, $m))
    $pat = '/^' . preg_quote($m[1], '/') . '\.(zip|z\d{2})$/i';
  if (!$pat) return [$path];
  $list = [];
  foreach (scandir($dir) ?: [] as $f) if (preg_match($pat, $f) && is_file("$dir/$f")) $list[] = "$dir/$f";
  sort($list, SORT_NATURAL);
  return $list ?: [$path];
}

/* Subfolder name: "Show.S01.part01.rar" -> "Show.S01". */
function folder_name($b) {
  $s = preg_replace('/\.part\d+\.rar$/i', '', $b, 1, $c);
  if (!$c) $s = preg_replace('/\.\d{3,}$/', '', $s);
  $t = preg_replace(TAR_COMPRESSED, '', $s, 1, $c2);
  if ($c2) return $t;
  if ($c) return $s;
  $s = preg_replace('/\.[A-Za-z0-9]{1,8}$/', '', $s);
  return $s !== '' ? $s : 'extracted';
}

function job_dir($id) {
  if (!preg_match('/^[A-Za-z0-9-]+$/', (string)$id)) fail(T('bad_job'));
  $d = JOBS . "/$id";
  if (!is_dir($d)) fail(T('job_gone'));
  return $d;
}

function rd($f) { return is_file($f) ? trim(file_get_contents($f)) : ''; }

function param($dir, $key) {
  foreach (@file("$dir/params", FILE_IGNORE_NEW_LINES) ?: [] as $line) {
    [$k, $v] = array_pad(explode('=', $line, 2), 2, '');
    if ($k === $key) return base64_decode($v);
  }
  return '';
}

function tail_lines($file, $n) {
  if (!is_file($file)) return [];
  $size = filesize($file);
  $fh = fopen($file, 'r');
  $chunk = min($size, max(4096, $n * 300));
  fseek($fh, -$chunk, SEEK_END);
  $data = fread($fh, $chunk);
  fclose($fh);
  $lines = explode("\n", rtrim($data, "\n"));
  if ($chunk < $size) array_shift($lines);
  return array_slice($lines, -$n);
}

function job_info($id, $logLines = 8) {
  $d = JOBS . "/$id";
  $state = rd("$d/state") ?: 'queued';
  $pid = (int)rd("$d/pid");
  if ($state === 'running' && ($pid <= 0 || !is_dir("/proc/$pid"))) $state = 'error';
  $pct = null; $current = '';
  if ($p = rd("$d/progress")) {
    if (preg_match('/(\d+)%\s*(?:\d+\s*)?(?:[-+UTR]\s+(.*))?$/', $p, $m)) {
      $pct = (int)$m[1];
      $current = $m[2] ?? '';
    }
  }
  if ($state === 'done') $pct = 100;
  $log = tail_lines("$d/log", max($logLines, 30));
  if ($current === '' && $state === 'running') {
    for ($i = count($log) - 1; $i >= 0; $i--) if (strpos($log[$i], '- ') === 0) { $current = substr($log[$i], 2); break; }
  }
  $log = $logLines ? array_slice($log, -$logLines) : [];
  return [
    'id' => $id,
    'archive' => param($d, 'archive'),
    'dest' => param($d, 'dest'),
    'mode' => param($d, 'mode'),
    'state' => $state,
    'percent' => $pct,
    'current' => $current,
    'started' => (int)rd("$d/started"),
    'ended' => (int)rd("$d/ended"),
    'exitcode' => rd("$d/exitcode"),
    'needpassword' => is_file("$d/needpassword"),
    'log' => $log,
  ];
}

$action = $_POST['action'] ?? '';

switch ($action) {

case 'browse': {
  $path = safe_path($_POST['path'] ?? '/mnt/user');
  if ($path === false || !is_dir($path)) fail(T('bad_folder'));
  $dirsOnly = !empty($_POST['dirsOnly']);
  $entries = [];
  $dh = opendir($path);
  if (!$dh) fail(T('cant_read_dir'));
  $count = 0;
  while (($f = readdir($dh)) !== false) {
    if ($f === '.' || $f === '..') continue;
    $full = "$path/$f";
    $isDir = is_dir($full);
    if ($dirsOnly && !$isDir) continue;
    $kind = $isDir ? 'dir' : classify($f);
    $st = @stat($full);
    $entries[] = [
      'name' => $f,
      'kind' => $kind ?? 'file',
      'size' => $isDir ? null : ($st['size'] ?? 0),
      'mtime' => $st['mtime'] ?? 0,
    ];
    if (++$count >= 20000) break;
  }
  closedir($dh);
  usort($entries, function ($a, $b) {
    $da = $a['kind'] === 'dir'; $db = $b['kind'] === 'dir';
    if ($da !== $db) return $da ? -1 : 1;
    return strnatcasecmp($a['name'], $b['name']);
  });
  out(['path' => $path, 'parent' => $path === '/mnt' ? null : dirname($path), 'entries' => $entries, 'truncated' => $count >= 20000]);
}

case 'contents': {
  $file = safe_path($_POST['path'] ?? '');
  if ($file === false || !is_file($file)) fail(T('bad_archive'));
  $pw = (string)($_POST['password'] ?? '');
  $tmp = tempnam('/tmp', 'ae');
  chmod($tmp, 0600);
  file_put_contents($tmp, $pw === '' ? '' : $pw . "\n");
  $cmd = 'timeout 60 ' . BIN . ' l -ba -slt ' . escapeshellarg($file) . ' < ' . escapeshellarg($tmp) . ' 2>&1';
  exec($cmd, $lines, $rc);
  unlink($tmp);
  $items = []; $cur = []; $total = 0; $n = 0;
  $flush = function () use (&$cur, &$items, &$total, &$n) {
    if (!isset($cur['Path'])) { $cur = []; return; }
    $isDir = ($cur['Folder'] ?? '') === '+' || strpos($cur['Attributes'] ?? '', 'D') === 0;
    $size = (int)($cur['Size'] ?? 0);
    if (!$isDir) { $total += $size; $n++; }
    if (count($items) < 1000) $items[] = ['path' => $cur['Path'], 'dir' => $isDir, 'size' => $size, 'enc' => ($cur['Encrypted'] ?? '') === '+'];
    $cur = [];
  };
  $text = implode("\n", $lines);
  foreach ($lines as $l) {
    if ($l === '') { $flush(); continue; }
    if (strpos($l, ' = ') !== false) { [$k, $v] = explode(' = ', $l, 2); $cur[$k] = $v; }
  }
  $flush();
  $needpw = (bool)preg_match('/wrong password|can not open encrypted|enter password/i', $text) && !$items;
  if ($rc > 1 && !$items) out(['error' => $needpw ? T('enc_list') : T('cant_read', trim(implode(' ', array_slice($lines, -3)))), 'needpassword' => $needpw]);
  out(['items' => $items, 'files' => $n, 'total' => $total, 'more' => $n + 0 > 1000]);
}

case 'start': {
  $archive = safe_path($_POST['archive'] ?? '');
  if ($archive === false || !is_file($archive)) fail(T('bad_archive'));
  if (!is_executable(BIN)) fail(T('no7z_api'));
  $mode = ($_POST['mode'] ?? 'x') === 't' ? 't' : 'x';
  $subfolder = !empty($_POST['subfolder']);
  $dest = '';
  if ($mode === 'x') {
    $dest = safe_path($_POST['dest'] ?? '', false);
    if ($dest === false) fail(T('bad_dest'));
    if (in_array($dest, ['/mnt', '/mnt/user', '/mnt/user0', '/mnt/disks', '/mnt/remotes'], true) || preg_match('#^/mnt/(disk\d+|cache[^/]*)$#', $dest))
      if (!$subfolder) fail(T('root_dest'));
    if ($subfolder) $dest = rtrim($dest, '/') . '/' . folder_name(basename($archive));
  }
  $ow = $_POST['overwrite'] ?? 'skip';
  if (!in_array($ow, ['skip', 'overwrite', 'rename'], true)) $ow = 'skip';

  @mkdir(JOBS, 0700, true);
  $id = date('Ymd-His') . '-' . bin2hex(random_bytes(3));
  $d = JOBS . "/$id";
  mkdir($d, 0700);
  $params = [
    'archive' => $archive, 'dest' => $dest, 'mode' => $mode, 'overwrite' => $ow,
    'subfolder' => $subfolder ? '1' : '0',
    'chown' => !empty($_POST['chown']) ? '1' : '0',
    'delete' => !empty($_POST['delete']) ? '1' : '0',
    'notify' => !empty($_POST['notify']) ? '1' : '0',
    'created' => ($mode === 'x' && !file_exists($dest)) ? '1' : '0',
    'lang' => $LANG,
    'tarpipe' => ($mode === 'x' && preg_match(TAR_COMPRESSED, $archive)) ? '1' : '0',
  ];
  $txt = '';
  foreach ($params as $k => $v) $txt .= $k . '=' . base64_encode($v) . "\n";
  file_put_contents("$d/params", $txt);
  file_put_contents("$d/volumes", implode("\0", volumes($archive)) . "\0");
  $pw = (string)($_POST['password'] ?? '');
  if ($pw !== '') {
    touch("$d/password"); chmod("$d/password", 0600);
    file_put_contents("$d/password", $pw . "\n");
    file_put_contents("$d/hadpassword", '1');
  }
  file_put_contents("$d/state", "queued\n");
  exec('/usr/bin/setsid -f /bin/bash ' . escapeshellarg(RUNNER) . ' ' . escapeshellarg($id) . ' >/dev/null 2>&1 </dev/null');
  out(['id' => $id, 'dest' => $dest]);
}

case 'jobs': {
  $list = [];
  foreach (glob(JOBS . '/*', GLOB_ONLYDIR) ?: [] as $d) $list[] = job_info(basename($d));
  usort($list, fn($a, $b) => strcmp($b['id'], $a['id']));
  out(['jobs' => $list, 'have7z' => is_executable(BIN)]);
}

case 'log': {
  $d = job_dir($_POST['id'] ?? '');
  out(job_info(basename($d), 2000));
}

case 'cancel': {
  $d = job_dir($_POST['id'] ?? '');
  $pid = (int)rd("$d/pid");
  touch("$d/cancel");
  if ($pid > 1 && is_dir("/proc/$pid")) exec('kill -TERM -- -' . $pid . ' 2>/dev/null');
  out(['ok' => true]);
}

case 'remove': {
  $ids = ($_POST['id'] ?? '') === '*' ? array_map('basename', glob(JOBS . '/*', GLOB_ONLYDIR) ?: []) : [basename(job_dir($_POST['id'] ?? ''))];
  foreach ($ids as $id) {
    $info = job_info($id, 0);
    if ($info['state'] === 'running' || $info['state'] === 'queued') continue;
    exec('rm -rf ' . escapeshellarg(JOBS . "/$id"));
  }
  out(['ok' => true]);
}

case 'compress': {
  $paths = (array)($_POST['paths'] ?? []);
  if (!$paths) fail(T('bad_source'));
  $base = null; $names = [];
  foreach ($paths as $p) {
    $r = safe_path($p);
    if ($r === false || $r === '/mnt' || substr_count($r, '/') < 3) fail(T('bad_source'));
    if ($base === null) $base = dirname($r);
    elseif (dirname($r) !== $base) fail(T('same_folder'));
    $names[] = basename($r);
  }
  $names = array_values(array_unique($names));
  $formats = ['7z' => '.7z', 'zip' => '.zip', 'tar' => '.tar', 'tar.gz' => '.tar.gz', 'tar.zst' => '.tar.zst', 'tar.xz' => '.tar.xz'];
  $format = $_POST['format'] ?? '7z';
  if (!isset($formats[$format])) fail(T('unknown'));
  $level = in_array($_POST['level'] ?? '', ['store', 'fast', 'normal', 'max'], true) ? $_POST['level'] : 'normal';
  $dest = safe_path($_POST['dest'] ?? '', false);
  if ($dest === false || in_array($dest, ['/mnt', '/mnt/user', '/mnt/user0', '/mnt/disks', '/mnt/remotes'], true)) fail(T('bad_dest'));
  foreach ($names as $n) {
    $src = "$base/$n";
    if ($dest === $src || strpos($dest . '/', $src . '/') === 0) fail(T('dest_inside'));
  }
  $name = trim(str_replace(['/', "\0"], '', (string)($_POST['name'] ?? '')));
  $name = preg_replace('/(\.(7z|zip|tar(\.(gz|zst|xz))?))$/i', '', $name);
  if ($name === '' || $name === '.' || $name === '..') fail(T('bad_name'));
  $split = '';
  if (in_array($format, ['7z', 'zip'], true) && preg_match('/^\s*(\d+)\s*([kmg])\s*$/i', (string)($_POST['split'] ?? ''), $m) && (int)$m[1] > 0)
    $split = (int)$m[1] . strtolower($m[2]);
  $pw = in_array($format, ['7z', 'zip'], true) ? (string)($_POST['password'] ?? '') : '';
  // Never overwrite: "name (2).7z", "name (3).7z"...
  $out = "$dest/$name" . $formats[$format];
  for ($i = 2; file_exists($out) || file_exists("$out.001"); $i++) $out = "$dest/$name ($i)" . $formats[$format];
  if (!is_executable(BIN)) fail(T('no7z_api'));

  @mkdir(JOBS, 0700, true);
  $id = date('Ymd-His') . '-' . bin2hex(random_bytes(3));
  $d = JOBS . "/$id";
  mkdir($d, 0700);
  $params = [
    'archive' => $out, 'dest' => $out, 'mode' => 'c', 'base' => $base, 'format' => $format, 'level' => $level,
    'split' => $split, 'encnames' => !empty($_POST['encnames']) ? '1' : '0',
    'chown' => !empty($_POST['chown']) ? '1' : '0', 'notify' => !empty($_POST['notify']) ? '1' : '0', 'lang' => $LANG,
  ];
  $txt = '';
  foreach ($params as $k => $v) $txt .= $k . '=' . base64_encode($v) . "\n";
  file_put_contents("$d/params", $txt);
  file_put_contents("$d/sources", implode("\0", $names) . "\0");
  if ($pw !== '') {
    touch("$d/password"); chmod("$d/password", 0600);
    file_put_contents("$d/password", "$pw\n$pw\n");   // 7-Zip asks for it twice
    file_put_contents("$d/hadpassword", '1');
  }
  file_put_contents("$d/state", "queued\n");
  exec('/usr/bin/setsid -f /bin/bash ' . escapeshellarg(RUNNER) . ' ' . escapeshellarg($id) . ' >/dev/null 2>&1 </dev/null');
  out(['id' => $id, 'dest' => $out]);
}

case 'settings': {
  $cfg = ae_cfg();
  if (isset($_POST['context_menu'])) {
    $cfg['CONTEXT_MENU'] = $_POST['context_menu'] === 'no' ? 'no' : 'yes';
    ae_cfg_save($cfg);
  }
  out($cfg);
}

case 'suggest': {
  // For "Extract here": tells which folder would be created.
  $archive = safe_path($_POST['archive'] ?? '');
  if ($archive === false) fail(T('bad_archive'));
  out(['folder' => folder_name(basename($archive)), 'volumes' => count(volumes($archive))]);
}

default:
  fail(T('unknown'));
}
