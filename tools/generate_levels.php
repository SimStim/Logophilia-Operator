#!/usr/bin/env php
<?php
declare(strict_types=1);

/**
 * Random level generator (PHP orchestrator + persistent headless Godot bridge).
 *
 * Each candidate randomly samples all level parameters from a ranges config,
 * asks the persistent GDScript bridge to build an oriented garage layout and
 * validate it, checks W=1 as a prefilter, then tests W candidates (default
 * 10..30). A level is written only when a W candidate has either a complete
 * winning sequence set or a complete minimal losing-prefix cut within
 * --max-solutions (or, when --min-losing-ratio/--require-losing permits zero
 * losing states, is proven all-winnable and stored with just a witness +
 * allWinnable flag). Both cuts are enumerated; the smaller complete one is
 * stored in solver.solutions.
 *
 * Output level JSON keeps the existing v2 gameplay format and adds:
 *   solver.witness                 one winning sequence of vehicle IDs
 *   solver.solutions               the smaller complete cut as vehicle-index
 *                                  sequences: winning full sequences for
 *                                  "vehicle_indices_v1", or minimal losing
 *                                  prefixes for "losing_indices_v1" (empty
 *                                  for allWinnable levels)
 *   solver.solutionFormat          "losing_indices_v1" or "vehicle_indices_v1"
 *   solver.allWinnable             true when losingStates == 0
 *   solver.metrics                 solver metrics required by indexer/scoring
 *
 * New levels default to allDir from tools/level_config.json (data/levels/all).
 * Run tools/index_levels.php afterwards to redistribute all levels into the
 * free/paid edition sets and update pack manifests.
 *
 * Usage:
 *   php tools/generate_levels.php [--count=N] [--out-dir=PATH] [--seed=N]
 *       [--max-solutions=N] [--max-reachable-states=N] [--attempts=N]
 *       [--min-losing-ratio=N.N] [--require-losing] [--ranges=PATH]
 *       [--godot=PATH] [--quiet]
 */

const COLOR_IDS = ['color-1', 'color-2', 'color-3', 'color-4', 'color-5', 'color-6'];
const SENTINEL = '@@BRIDGE@@';
const GODOT_BINARY_NAME = 'Godot_v4.8-stable_linux.x86_64';
const GODOT_DOWNLOAD_URL = 'https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_linux.x86_64.zip';

$root = dirname(__DIR__);
$bridgeProc = null;
$bridgePipes = [];

function usage(): void {
    fwrite(STDERR, <<<TXT
Usage: php tools/generate_levels.php [options]

Options:
  --count=N                 Number of levels to generate (default 1)
  --out-dir=PATH            Output directory (default allDir from
                            tools/level_config.json, currently data/levels/all)
  --seed=N                  Starting seed; seeds increment across attempts
  --max-solutions=N         Reject candidates whose winning sequence set
                            AND losing-condition cut both exceed N entries
                            (default from ranges file, usually 5000)
  --max-reachable-states=N  Reject W candidates above this reachable-state
                            budget before full metrics/enumeration
  --min-losing-ratio=N      Only write levels whose losingStates/winningStates
                            ratio is at least N (decimal, e.g. 0.5 or 1.0;
                            default from ranges file, usually 0.0)
  --require-losing          Require a positive losing ratio (discard all-winnable
                            candidates; only write levels with losingStates > 0)
  --attempts=N              Max candidates per requested level (default 100)
  --request-timeout=N       Seconds to wait for one bridge response before
                            killing/restarting the bridge (default 60)
  --ranges=PATH             Ranges config (default tools/generator_ranges.json)
  --godot=PATH              Godot 4.8 binary path (or \$GODOT env)
  --quiet                   Suppress per-attempt TRY/REJECT lines
  --help, -h                Show this help

This script expects tools/rules_bridge.gd in the project and keeps one
headless Godot process alive, sending one JSON request per candidate/line.
TXT);
    exit(1);
}

function parse_cli(array $argv): array {
    $opts = [
        'count' => 1,
        'out-dir' => null,
        'seed' => null,
        'max-solutions' => null,
        'max-reachable-states' => null,
        'min-losing-ratio' => null,
        'require-losing' => false,
        'attempts' => 100,
        'request-timeout' => 60,
        'ranges' => null,
        'godot' => null,
        'quiet' => false,
    ];
    for ($i = 1; $i < count($argv); $i++) {
        $arg = (string)$argv[$i];
        if ($arg === '--help' || $arg === '-h') {
            usage();
        }
        if ($arg === '--quiet') {
            $opts['quiet'] = true;
            continue;
        }
        if ($arg === '--require-losing') {
            $opts['require-losing'] = true;
            continue;
        }
        if (!str_starts_with($arg, '--')) {
            fwrite(STDERR, "Unexpected argument: $arg\n");
            usage();
        }
        $body = substr($arg, 2);
        $eq = strpos($body, '=');
        if ($eq !== false) {
            $key = substr($body, 0, $eq);
            $value = substr($body, $eq + 1);
        } else {
            $key = $body;
            $value = $argv[++$i] ?? '';
        }
        if (!array_key_exists($key, $opts)) {
            fwrite(STDERR, "Unknown option: --$key\n");
            usage();
        }
        $opts[$key] = $value;
    }
    $opts['count'] = max(1, (int)$opts['count']);
    $opts['attempts'] = max(1, (int)$opts['attempts']);
    $opts['request-timeout'] = max(1.0, (float)$opts['request-timeout']);
    return $opts;
}

function resolve_project_path(string $root, string $value): string {
    if (str_starts_with($value, 'res://')) {
        return $root . '/' . substr($value, 6);
    }
    if (str_starts_with($value, '/')) {
        return $value;
    }
    return $root . '/' . $value;
}

function load_level_config(string $root): array {
    $path = $root . '/tools/level_config.json';
    if (!is_file($path)) {
        fwrite(STDERR, "Level config not found: $path\n");
        exit(1);
    }
    try {
        $config = json_decode((string)file_get_contents($path), true, 512, JSON_THROW_ON_ERROR);
    } catch (Throwable $e) {
        fwrite(STDERR, "Invalid level config: $path ({$e->getMessage()})\n");
        exit(1);
    }
    if (!is_array($config)) {
        fwrite(STDERR, "Invalid level config: $path\n");
        exit(1);
    }
    $defaults = [
        'allDir' => 'data/levels/all',
        'freeDir' => 'data/levels/free',
        'paidDir' => 'data/levels/paid',
    ];
    foreach ($defaults as $key => $default) {
        $value = $config[$key] ?? $default;
        if (!is_string($value) || $value === '') {
            fwrite(STDERR, "Invalid level config key $key: $path\n");
            exit(1);
        }
        $config[$key . 'Path'] = resolve_project_path($root, $value);
    }
    return $config;
}

function home_dir(): string {
    $home = getenv('HOME');
    if ($home === false || $home === '') {
        $home = (string)($_SERVER['HOME'] ?? '');
    }
    return rtrim($home, '/');
}

function godot_cache_path(): string {
    $home = home_dir();
    $dataHome = getenv('XDG_DATA_HOME');
    if ($dataHome === false || $dataHome === '') {
        $dataHome = $home !== '' ? $home . '/.local/share' : sys_get_temp_dir();
    }
    return rtrim((string)$dataHome, '/') . '/logophilia-operator/godot/' . GODOT_BINARY_NAME;
}

function remove_tree(string $dir): void {
    if (!is_dir($dir)) {
        return;
    }
    $entries = scandir($dir);
    if ($entries === false) {
        return;
    }
    foreach ($entries as $entry) {
        if ($entry === '.' || $entry === '..') {
            continue;
        }
        $path = $dir . '/' . $entry;
        if (is_dir($path) && !is_link($path)) {
            remove_tree($path);
        } else {
            @unlink($path);
        }
    }
    @rmdir($dir);
}

function download_file(string $url, string $dest): bool {
    if (function_exists('curl_init')) {
        $fp = @fopen($dest, 'wb');
        if ($fp !== false) {
            $ch = curl_init($url);
            if ($ch !== false) {
                curl_setopt_array($ch, [
                    CURLOPT_FILE => $fp,
                    CURLOPT_FOLLOWLOCATION => true,
                    CURLOPT_FAILONERROR => true,
                    CURLOPT_CONNECTTIMEOUT => 30,
                    CURLOPT_TIMEOUT => 300,
                    CURLOPT_USERAGENT => 'logophilia-operator-level-generator/1.0',
                ]);
                $ok = curl_exec($ch);
                curl_close($ch);
                fclose($fp);
                if ($ok !== false && is_file($dest) && filesize($dest) > 0) {
                    return true;
                }
                @unlink($dest);
            } else {
                fclose($fp);
            }
        }
    }
    foreach (['curl', 'wget'] as $tool) {
        $bin = trim((string)shell_exec('command -v ' . escapeshellarg($tool) . ' 2>/dev/null'));
        if ($bin === '') {
            continue;
        }
        if ($tool === 'curl') {
            $cmd = escapeshellarg($bin) . ' -fsSL --connect-timeout 30 --max-time 300 -o ' . escapeshellarg($dest) . ' ' . escapeshellarg($url);
        } else {
            $cmd = escapeshellarg($bin) . ' -q -O ' . escapeshellarg($dest) . ' ' . escapeshellarg($url);
        }
        exec($cmd . ' 2>/dev/null', $out, $code);
        if ($code === 0 && is_file($dest) && filesize($dest) > 0) {
            return true;
        }
        @unlink($dest);
    }
    return false;
}

function extract_godot_binary(string $zipPath, string $dest): bool {
    $tmpDest = $dest . '.part.' . getmypid();
    if (class_exists('ZipArchive')) {
        $zip = new ZipArchive();
        if ($zip->open($zipPath) === true) {
            $found = false;
            for ($i = 0; $i < $zip->numFiles; $i++) {
                $entry = $zip->getNameIndex($i);
                if ($entry === false || basename($entry) !== GODOT_BINARY_NAME) {
                    continue;
                }
                $in = $zip->getStream($entry);
                if ($in !== false) {
                    $out = @fopen($tmpDest, 'wb');
                    if ($out !== false) {
                        $copied = stream_copy_to_stream($in, $out);
                        fclose($out);
                        if ($copied !== false) {
                            $found = true;
                        }
                    }
                    fclose($in);
                }
                if ($found) {
                    break;
                }
                @unlink($tmpDest);
            }
            $zip->close();
            if ($found) {
                @chmod($tmpDest, 0755);
                if (@rename($tmpDest, $dest)) {
                    return true;
                }
            }
            @unlink($tmpDest);
        }
    }
    $extractDir = $dest . '.extract.' . getmypid();
    remove_tree($extractDir);
    if (!@mkdir($extractDir, 0775, true) && !is_dir($extractDir)) {
        return false;
    }
    $unzip = trim((string)shell_exec('command -v unzip 2>/dev/null'));
    $ok = false;
    if ($unzip !== '') {
        exec(escapeshellarg($unzip) . ' -q -o ' . escapeshellarg($zipPath) . ' -d ' . escapeshellarg($extractDir) . ' 2>/dev/null', $out, $code);
        $ok = $code === 0;
    }
    if ($ok) {
        $iterator = new RecursiveIteratorIterator(
            new RecursiveDirectoryIterator($extractDir, FilesystemIterator::SKIP_DOTS)
        );
        foreach ($iterator as $file) {
            if ($file instanceof SplFileInfo && $file->isFile() && $file->getFilename() === GODOT_BINARY_NAME) {
                if (@rename($file->getPathname(), $dest) || @copy($file->getPathname(), $dest)) {
                    @chmod($dest, 0755);
                    remove_tree($extractDir);
                    return is_file($dest) && is_executable($dest);
                }
            }
        }
    }
    remove_tree($extractDir);
    return false;
}

function ensure_godot_downloaded(): ?string {
    $dest = godot_cache_path();
    if (is_file($dest) && !is_executable($dest)) {
        @chmod($dest, 0755);
    }
    if (is_file($dest) && is_executable($dest)) {
        return $dest;
    }
    $dir = dirname($dest);
    if (!is_dir($dir) && !@mkdir($dir, 0775, true) && !is_dir($dir)) {
        return null;
    }
    $zipPath = $dest . '.zip.' . getmypid();
    fwrite(STDERR, "Godot 4.8 binary not found; downloading official build to $dest...\n");
    $ok = download_file(GODOT_DOWNLOAD_URL, $zipPath);
    if ($ok) {
        $ok = extract_godot_binary($zipPath, $dest);
    }
    @unlink($zipPath);
    if (!$ok) {
        fwrite(STDERR, "Failed to download Godot 4.8 from " . GODOT_DOWNLOAD_URL . "\n");
        return null;
    }
    return is_file($dest) && is_executable($dest) ? $dest : null;
}

function find_godot(?string $explicit): string {
    $candidates = [];
    if ($explicit !== null && $explicit !== '') {
        $candidates[] = $explicit;
    }
    foreach (['GODOT', 'GODOT4', 'GODOT_BIN'] as $envName) {
        $env = getenv($envName);
        if ($env !== false && $env !== '') {
            $candidates[] = $env;
        }
    }
    $candidates[] = godot_cache_path();
    $home = home_dir();
    if ($home !== '') {
        $candidates[] = $home . '/.local/bin/godot';
        $candidates[] = $home . '/.local/bin/godot4';
        $candidates[] = $home . '/bin/godot';
        $candidates[] = $home . '/bin/godot4';
    }
    $candidates[] = '/tmp/opencode/godot/' . GODOT_BINARY_NAME;
    $candidates[] = '/tmp/godot/' . GODOT_BINARY_NAME;
    $candidates[] = '/usr/local/bin/godot';
    $candidates[] = '/usr/bin/godot';
    $candidates[] = '/opt/godot/godot';
    $candidates[] = 'godot';
    $candidates[] = 'godot4';
    $candidates[] = 'godot4.8';
    foreach ($candidates as $candidate) {
        if (str_contains($candidate, '/')) {
            if (is_file($candidate) && is_executable($candidate)) {
                return $candidate;
            }
            continue;
        }
        $path = trim((string)shell_exec('command -v ' . escapeshellarg($candidate) . ' 2>/dev/null'));
        if ($path !== '') {
            return $path;
        }
    }
    $downloaded = ensure_godot_downloaded();
    if ($downloaded !== null) {
        return $downloaded;
    }
    fwrite(STDERR, "Godot 4.8 binary not found. Set GODOT=/path/to/godot or pass --godot=PATH.\n");
    exit(1);
}

function pretty_json_2(mixed $data): string {
    $json = json_encode($data, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR);
    $json = preg_replace_callback('/^( +)/m', static function (array $m): string {
        return str_repeat(' ', intdiv(strlen($m[1]), 2));
    }, $json);
    return $json . "\n";
}

function bridge_read_response($stdout, float $timeoutSeconds = 60.0): array {
    $deadline = microtime(true) + max(0.1, $timeoutSeconds);
    $buffer = '';
    while (true) {
        $remaining = $deadline - microtime(true);
        if ($remaining <= 0.0) {
            throw new RuntimeException('bridge_timeout');
        }
        $read = [$stdout];
        $write = null;
        $except = null;
        $sec = (int)floor($remaining);
        $usec = (int)(($remaining - $sec) * 1000000);
        $changed = @stream_select($read, $write, $except, $sec, $usec);
        if ($changed === false) {
            throw new RuntimeException('bridge_select_failed');
        }
        if ($changed === 0) {
            continue;
        }
        $line = fgets($stdout);
        if ($line === false) {
            throw new RuntimeException('Godot bridge exited unexpectedly');
        }
        $buffer .= $line;
        $pos = strpos($buffer, SENTINEL);
        if ($pos === false) {
            if (strlen($buffer) > 1048576) {
                $buffer = substr($buffer, -4096);
            }
            continue;
        }
        $lineEnd = strpos($buffer, "\n", $pos);
        if ($lineEnd === false) {
            continue;
        }
        $payload = substr($buffer, $pos + strlen(SENTINEL), $lineEnd - $pos - strlen(SENTINEL));
        $decoded = json_decode(trim($payload), true);
        if (!is_array($decoded)) {
            throw new RuntimeException('Invalid JSON from bridge: ' . trim($payload));
        }
        return $decoded;
    }
}

function bridge_start(string $godot, string $root, float $timeoutSeconds = 60.0): array {
    $cmd = [
        $godot,
        '--headless',
        '--path', $root,
        '--script', 'res://tools/rules_bridge.gd',
    ];
    $errLog = sys_get_temp_dir() . '/operator-rules-bridge-' . getmypid() . '.log';
    $descriptors = [
        0 => ['pipe', 'r'],
        1 => ['pipe', 'w'],
        2 => ['file', $errLog, 'a'],
    ];
    $proc = proc_open($cmd, $descriptors, $pipes, $root);
    if (!is_resource($proc)) {
        throw new RuntimeException('Failed to start Godot bridge');
    }
    $ready = bridge_read_response($pipes[1], max(10.0, $timeoutSeconds));
    if (!isset($ready['ready']) || $ready['ready'] !== true) {
        proc_terminate($proc, 9);
        throw new RuntimeException('Bridge handshake failed: ' . json_encode($ready));
    }
    return ['proc' => $proc, 'pipes' => $pipes, 'stderr' => $errLog];
}

function bridge_request(array &$bridge, array $request, float $timeoutSeconds = 60.0): array {
    $payload = json_encode($request, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR);
    $encoded = base64_encode($payload);
    $written = fwrite($bridge['pipes'][0], "@@REQUEST_BEGIN@@\n");
    foreach (str_split($encoded, 900) as $chunk) {
        $written = fwrite($bridge['pipes'][0], $chunk . "\n");
        if ($written === false) {
            throw new RuntimeException('Failed writing request chunk to bridge');
        }
    }
    $written = fwrite($bridge['pipes'][0], "@@REQUEST_END@@\n");
    if ($written === false) {
        throw new RuntimeException('Failed writing request to bridge');
    }
    fflush($bridge['pipes'][0]);
    return bridge_read_response($bridge['pipes'][1], $timeoutSeconds);
}

function bridge_stop(array $bridge): void {
    if (isset($bridge['proc']) && is_resource($bridge['proc'])) {
        @proc_terminate($bridge['proc'], 9);
    }
    if (isset($bridge['pipes'][0]) && is_resource($bridge['pipes'][0])) {
        @fclose($bridge['pipes'][0]);
    }
    if (isset($bridge['pipes'][1]) && is_resource($bridge['pipes'][1])) {
        @fclose($bridge['pipes'][1]);
    }
    if (isset($bridge['proc']) && is_resource($bridge['proc'])) {
        @proc_close($bridge['proc']);
    }
}

function pick_int(array $range): int {
    $lo = (int)($range[0] ?? 0);
    $hi = (int)($range[1] ?? $lo);
    if ($hi < $lo) {
        [$lo, $hi] = [$hi, $lo];
    }
    return random_int($lo, $hi);
}

function build_random_spec(array $ranges): array {
    $vehicleCount = pick_int($ranges['vehicles'] ?? [8, 30]);
    $maxColors = min(count(COLOR_IDS), $vehicleCount);
    $colorRange = $ranges['colors'] ?? [2, 6];
    $colorCount = max(1, min($maxColors, pick_int($colorRange)));
    $palette = COLOR_IDS;
    shuffle($palette);
    $colors = array_slice($palette, 0, $colorCount);

    $typeChoices = $ranges['vehicleTypes'] ?? ['car', 'minibus', 'coaster', 'long_bus', 'double_decker'];
    if (!is_array($typeChoices) || count($typeChoices) === 0) {
        $typeChoices = ['car'];
    }
    $vehicles = [];
    for ($i = 0; $i < $colorCount; $i++) {
        $vehicles[] = [
            'type' => (string)$typeChoices[random_int(0, count($typeChoices) - 1)],
            'color' => (string)$colors[$i],
        ];
    }
    for ($i = $colorCount; $i < $vehicleCount; $i++) {
        $vehicles[] = [
            'type' => (string)$typeChoices[random_int(0, count($typeChoices) - 1)],
            'color' => (string)$colors[random_int(0, count($colors) - 1)],
        ];
    }
    shuffle($vehicles);

    $feedCfg = $ranges['feed'] ?? [];
    $queues = pick_int($feedCfg['queues'] ?? [1, 3]);
    $queues = max(1, min($queues, $vehicleCount));
    $strategies = $feedCfg['strategies'] ?? ['shuffled'];
    $splits = $feedCfg['splits'] ?? ['chunks'];
    $strategy = (string)$strategies[random_int(0, max(0, count($strategies) - 1))];
    $split = (string)$splits[random_int(0, max(0, count($splits) - 1))];
    $pattern = [];
    for ($q = 0; $q < $queues; $q++) {
        $pattern[] = $q;
    }
    if ($queues > 1 && random_int(0, 1) === 1) {
        shuffle($pattern);
    }

    $garageCfg = $ranges['garage'] ?? [];
    $garageWidth = pick_int($garageCfg['width'] ?? [1000, 1000]);
    $garageHeight = pick_int($garageCfg['height'] ?? [700, 700]);
    $bays = pick_int($ranges['parkingBays'] ?? [4, 7]);

    return [
        'colors' => $colors,
        'vehicles' => $vehicles,
        'feed' => [
            'strategy' => $strategy,
            'queues' => $queues,
            'split' => $split,
            'pattern' => $pattern,
        ],
        'garage' => ['width' => $garageWidth, 'height' => $garageHeight],
        'parkingBays' => $bays,
    ];
}

function next_level_number(string $levelsDir): int {
    $max = 0;
    foreach (glob($levelsDir . '/level-*.json') ?: [] as $path) {
        if (preg_match('/level-(\d+)\.json$/', basename($path), $m)) {
            $max = max($max, (int)$m[1]);
        }
    }
    return $max + 1;
}

function scan_existing_hashes(string $levelsDir): array {
    $hashes = [];
    foreach (glob($levelsDir . '/*.json') ?: [] as $path) {
        $text = @file_get_contents($path);
        if ($text === false) {
            continue;
        }
        $data = json_decode($text, true);
        if (is_array($data) && isset($data['contentHash']) && is_string($data['contentHash']) && $data['contentHash'] !== '') {
            $hashes[$data['contentHash']] = basename($path);
        }
    }
    return $hashes;
}

$opts = parse_cli($argv);
$levelConfig = load_level_config($root);
$allDir = (string)$levelConfig['allDirPath'];
$freeDir = (string)$levelConfig['freeDirPath'];
$paidDir = (string)$levelConfig['paidDirPath'];
$godot = find_godot($opts['godot']);
$rangesPath = $opts['ranges'] !== null ? (string)$opts['ranges'] : $root . '/tools/generator_ranges.json';
if (!str_starts_with($rangesPath, '/')) {
    $rangesPath = $root . '/' . $rangesPath;
}
if (!is_file($rangesPath)) {
    fwrite(STDERR, "Ranges file not found: $rangesPath\n");
    exit(1);
}
$ranges = json_decode((string)file_get_contents($rangesPath), true, 512, JSON_THROW_ON_ERROR);
if (!is_array($ranges)) {
    fwrite(STDERR, "Invalid ranges config: $rangesPath\n");
    exit(1);
}
$outDir = $opts['out-dir'] !== null ? (string)$opts['out-dir'] : $allDir;
if (!str_starts_with($outDir, '/')) {
    $outDir = $root . '/' . $outDir;
}
if (!is_dir($outDir) && !mkdir($outDir, 0775, true) && !is_dir($outDir)) {
    fwrite(STDERR, "Cannot create output directory: $outDir\n");
    exit(1);
}
$maxSolutions = $opts['max-solutions'] !== null ? max(1, (int)$opts['max-solutions']) : max(1, (int)($ranges['maxSolutions'] ?? 5000));
$maxReachable = $opts['max-reachable-states'] !== null ? max(1, (int)$opts['max-reachable-states']) : max(1, (int)($ranges['maxReachableStates'] ?? 100000));
$requestTimeout = (float)$opts['request-timeout'];
$wCandidates = $ranges['waitingCandidates'] ?? range(10, 30);
if (!is_array($wCandidates)) {
    $wCandidates = range(10, 30);
}
$layoutOpts = $ranges['layout'] ?? [];
if (!is_array($layoutOpts)) {
    $layoutOpts = [];
}
$seedBase = $opts['seed'] !== null ? (int)$opts['seed'] : null;
$minLosingRatioRaw = $opts['min-losing-ratio'] ?? ($ranges['minLosingRatio'] ?? 0.0);
if (is_string($minLosingRatioRaw)) {
    $minLosingRatioRaw = trim($minLosingRatioRaw);
}
if (!is_int($minLosingRatioRaw) && !is_float($minLosingRatioRaw)
        && !(is_string($minLosingRatioRaw) && is_numeric($minLosingRatioRaw))) {
    fwrite(STDERR, "Invalid --min-losing-ratio: expected a non-negative decimal number\n");
    exit(1);
}
$minLosingRatio = (float)$minLosingRatioRaw;
if (!is_finite($minLosingRatio) || $minLosingRatio < 0.0) {
    fwrite(STDERR, "Invalid --min-losing-ratio: expected a non-negative decimal number\n");
    exit(1);
}
$requireLosing = (bool)$opts['require-losing'];
$allowAllWinnable = $minLosingRatio <= 0.0 && !$requireLosing;
$existingHashes = [];
foreach (array_unique([$outDir, $allDir, $freeDir, $paidDir]) as $hashDir) {
    if (is_dir($hashDir)) {
        $existingHashes += scan_existing_hashes($hashDir);
    }
}
$bridge = bridge_start($godot, $root, $requestTimeout);
register_shutdown_function(static function () use (&$bridge): void {
    if (is_array($bridge)) {
        bridge_stop($bridge);
    }
});
if (function_exists('pcntl_async_signals')) {
    pcntl_async_signals(true);
    foreach ([SIGINT, SIGTERM] as $sig) {
        pcntl_signal($sig, static function () use (&$bridge): void {
            if (is_array($bridge)) {
                bridge_stop($bridge);
            }
            exit(130);
        });
    }
}

$created = 0;
$failures = 0;
$attemptCounter = 0;
$createdNumbers = [];

try {
    for ($n = 0; $n < $opts['count']; $n++) {
        $made = false;
        $lastRejection = '';
        for ($attempt = 0; $attempt < $opts['attempts'] && !$made; $attempt++) {
            $attemptCounter++;
            $seed = $seedBase !== null ? $seedBase + $attemptCounter - 1 : random_int(1, 2000000000);
            $spec = build_random_spec($ranges);
            $wOrder = array_values($wCandidates);
            shuffle($wOrder);
            $request = [
                'cmd' => 'generate',
                'spec' => $spec,
                'seed' => $seed,
                'layout' => $layoutOpts,
                'w_candidates' => $wOrder,
                'max_solutions' => $maxSolutions,
                'max_reachable_states' => $maxReachable,
                'allow_all_winnable' => $allowAllWinnable,
                'min_losing_ratio' => $minLosingRatio,
            ];
            if (!$opts['quiet']) {
                echo "TRY attempt=$attemptCounter seed=$seed vehicles=" . count($spec['vehicles']) . "\n";
            }
            try {
                $res = bridge_request($bridge, $request, $requestTimeout);
            } catch (Throwable $e) {
                $lastRejection = 'bridge:' . $e->getMessage();
                if (!$opts['quiet']) {
                    echo "REJECT attempt=$attemptCounter seed=$seed stage=bridge reason=$lastRejection\n";
                }
                bridge_stop($bridge);
                $bridge = bridge_start($godot, $root, $requestTimeout);
                continue;
            }
            if (!isset($res['ok']) || $res['ok'] !== true) {
                $stage = (string)($res['stage'] ?? 'unknown');
                $reason = (string)($res['reason'] ?? $res['error'] ?? 'rejected');
                $lastRejection = $stage . ':' . $reason;
                if (!empty($res['failures']) && is_array($res['failures'])) {
                    $lastRejection .= '(' . json_encode($res['failures'], JSON_UNESCAPED_SLASHES) . ')';
                }
                if (!$opts['quiet']) {
                    echo "REJECT attempt=$attemptCounter seed=$seed stage=$stage reason=$lastRejection\n";
                }
                continue;
            }
            $data = $res['data'];
            if (!is_array($data)) {
                $lastRejection = 'empty_data';
                continue;
            }
            $losingStates = (int)($res['metrics']['losingStates'] ?? 0);
            $winningStates = max(1, (int)($res['metrics']['winningStates'] ?? 0));
            $losingRatio = (float)$losingStates / (float)$winningStates;
            if (($requireLosing && $losingStates === 0) || $losingRatio < $minLosingRatio) {
                $thresholdLabel = $minLosingRatio > 0.0
                    ? sprintf('%.6g', $minLosingRatio)
                    : ($requireLosing ? '>0' : '0');
                $lastRejection = 'below_min_losing_ratio:' . sprintf('%.6g', $losingRatio) . '<' . $thresholdLabel;
                if (!$opts['quiet']) {
                    echo "REJECT attempt=$attemptCounter seed=$seed stage=min_losing reason=$lastRejection\n";
                }
                continue;
            }
            $hash = (string)($data['contentHash'] ?? '');
            if ($hash === '') {
                $lastRejection = 'missing_hash';
                continue;
            }
            if (isset($existingHashes[$hash])) {
                $lastRejection = 'duplicate_hash:' . $existingHashes[$hash];
                if (!$opts['quiet']) {
                    echo "SKIP duplicate {$existingHashes[$hash]} seed=$seed\n";
                }
                continue;
            }
            $nextNumber = next_level_number($outDir);
            while (in_array($nextNumber, $createdNumbers, true)) {
                $nextNumber++;
            }
            $newId = sprintf('level-%04d', $nextNumber);
            $data['id'] = $newId;
            $data['title'] = sprintf('Level %04d', $nextNumber);
            // Tier is assigned later by index_levels.php; placeholder must be valid.
            if (!isset($data['tier']) || !is_string($data['tier']) || $data['tier'] === '') {
                $data['tier'] = 'common';
            }
            $outPath = $outDir . '/' . $newId . '.json';
            if (file_exists($outPath)) {
                $lastRejection = 'refuse_overwrite:' . $outPath;
                continue;
            }
            $encoded = pretty_json_2($data);
            $tmpPath = $outPath . '.tmp.' . getmypid();
            if (file_put_contents($tmpPath, $encoded) === false || !rename($tmpPath, $outPath)) {
                @unlink($tmpPath);
                $lastRejection = 'write_failed';
                continue;
            }
            $existingHashes[$hash] = $newId;
            $createdNumbers[] = $nextNumber;
            $metrics = $res['metrics'] ?? [];
            $vehiclesCount = isset($data['vehicles']) && is_array($data['vehicles']) ? count($data['vehicles']) : 0;
            $solutionLabel = !empty($res['solutionCountCapped'])
                ? 'capped(cap=' . $maxSolutions . ',enum=' . (int)($res['enumeratedSolutions'] ?? 0) . ')'
                : (string)(int)$res['solutionCount'];
            printf(
                "CREATED %s seed=%d vehicles=%d W=%d solutions=%s stored=%s:%d reachable=%d losing=%d winning=%d%s\n",
                $outPath,
                $seed,
                $vehiclesCount,
                (int)$res['waitingSlots'],
                $solutionLabel,
                (string)($res['storedKind'] ?? 'losing'),
                (int)($res['storedCount'] ?? 0),
                (int)($metrics['reachableStates'] ?? 0),
                (int)($metrics['losingStates'] ?? 0),
                (int)($metrics['winningStates'] ?? 0),
                !empty($res['allWinnable']) ? ' allWinnable' : ''
            );
            $created++;
            $made = true;
        }
        if (!$made) {
            fwrite(STDERR, "FAILED to create level {$n} after {$opts['attempts']} attempt(s); last=$lastRejection\n");
            $failures++;
        }
    }
} finally {
    bridge_stop($bridge);
    $bridge = null;
}

echo "Created $created level(s), failures $failures.\n";
if ($created > 0) {
    echo "Run `php tools/index_levels.php` to redistribute tiers and update pack manifests.\n";
}
exit($failures === 0 ? 0 : 1);
