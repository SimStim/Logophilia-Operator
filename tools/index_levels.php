#!/usr/bin/env php
<?php
declare(strict_types=1);

/**
 * Index all source levels and produce the two edition-specific level sets.
 *
 * The source level pool lives in allDir from tools/level_config.json
 * (default data/levels/all/*.json). It is treated as immutable input.
 * Indexed copies are written to paidDir (all levels, renumbered/tiered) and
 * freeDir (all common levels plus every freeStride-th non-common indexed
 * level, default every 2nd, so the configured free:paid ratio applies only to
 * the non-common difficulty tiers). Packs and the free-level achievement
 * marker are written to the paths configured in the same file.
 * New levels generated after launch are included in the paid edition; the
 * free non-common subset is recomputed from the full indexed pool according to
 * freeStride.
 *
 * Levels with losingStates == 0 always go to the common tier (tutorial
 * levels) in both editions. All other levels are sorted easiest -> hardest by
 * the game's bounded composite baseScore (scoreVersion 3 in
 * src/app/scoring.gd: 100..10000 from trap/critical-choice density, early
 * traps, auto-finish triviality, search/decision size and layout pressure),
 * reachableStates, losingStates and old ID, then assigned to difficulty tiers
 * by baseScore: 0-1999 uncommon, 2000-2999 rare, 3000-3999 epic, 4000+
 * legendary.
 *
 * Renumbering changes level IDs/filenames, but local save records and future
 * leaderboard entries are keyed by canonical gameplay contentHash (excluding
 * id/title/tier), so surviving levels keep their progress/scores. Deleted
 * levels' records stay in saves/leaderboards as inert frozen entries.
 *
 * Usage:
 *   php tools/index_levels.php [--dry-run]
 */

const TIERS = ['common', 'uncommon', 'rare', 'epic', 'legendary'];
const UNCOMMON_MAX_SCORE = 1999;
const RARE_MAX_SCORE = 2999;
const EPIC_MAX_SCORE = 3999;
const MIN_BASE_SCORE = 100;
const MAX_BASE_SCORE = 10000;
const BASE_SCORE_FLOOR = 1000;
const TRAP_WEIGHT = 2800;
const CRITICAL_WEIGHT = 2800;
const EARLY_TRAP_WEIGHT = 900;
const EARLY_CRITICAL_BONUS = 160;
const AUTO_FINISH_WEIGHT = 2800;
const SEARCH_WEIGHT = 1200;
const LAYOUT_BLOCKED_WEIGHT = 900;
const LAYOUT_DEPTH_WEIGHT = 400;
const LOG2_CAP = 16;
$root = dirname(__DIR__);

function resolve_project_path(string $root, string $value): string {
    if (str_starts_with($value, 'res://')) {
        return $root . '/' . substr($value, 6);
    }
    if (str_starts_with($value, '/')) {
        return $value;
    }
    return $root . '/' . $value;
}

function project_res_path(string $root, string $value): string {
    if (str_starts_with($value, 'res://')) {
        return $value;
    }
    $abs = resolve_project_path($root, $value);
    $rootPrefix = rtrim($root, '/') . '/';
    if (str_starts_with($abs, $rootPrefix)) {
        return 'res://' . substr($abs, strlen($rootPrefix));
    }
    return $value;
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
        'freeStride' => 2,
        'packs' => [
            'free' => 'data/packs/free.json',
            'paid' => 'data/packs/paid.json',
        ],
        'achievementSetsDir' => 'data/achievement_sets',
    ];
    foreach (['allDir', 'freeDir', 'paidDir', 'achievementSetsDir'] as $key) {
        $value = $config[$key] ?? $defaults[$key];
        if (!is_string($value) || $value === '') {
            fwrite(STDERR, "Invalid level config key $key: $path\n");
            exit(1);
        }
        $config[$key] = $value;
        $config[$key . 'Path'] = resolve_project_path($root, $value);
    }
    $stride = (int)($config['freeStride'] ?? $defaults['freeStride']);
    if ($stride < 1) {
        fwrite(STDERR, "Invalid level config key freeStride: $path\n");
        exit(1);
    }
    $config['freeStride'] = $stride;
    $packs = $config['packs'] ?? $defaults['packs'];
    if (!is_array($packs)) {
        fwrite(STDERR, "Invalid level config key packs: $path\n");
        exit(1);
    }
    $config['packPaths'] = [];
    foreach (['free', 'paid'] as $kind) {
        $value = $packs[$kind] ?? $defaults['packs'][$kind];
        if (!is_string($value) || $value === '') {
            fwrite(STDERR, "Invalid level config pack $kind: $path\n");
            exit(1);
        }
        $config['packPaths'][$kind] = resolve_project_path($root, $value);
    }
    return $config;
}

function pretty_json_2(mixed $data): string {
    $json = json_encode($data, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR);
    $json = preg_replace_callback('/^( +)/m', static function (array $m): string {
        return str_repeat(' ', intdiv(strlen($m[1]), 2));
    }, $json);
    return $json . "\n";
}

function score_clamp(int $value, int $lo, int $hi): int {
    if ($value < $lo) {
        return $lo;
    }
    if ($value > $hi) {
        return $hi;
    }
    return $value;
}

function score_div(int $numerator, int $denominator): int {
    if ($denominator <= 0) {
        return 0;
    }
    return intdiv($numerator, $denominator);
}

function score_ratio_bp(int $numerator, int $denominator): int {
    return score_clamp(score_div($numerator * 10000, $denominator), 0, 10000);
}

function score_ilog2(int $value): int {
    $v = max(0, $value);
    $out = 0;
    while ($v > 1) {
        $v >>= 1;
        $out++;
    }
    return $out;
}

function base_score(array $metrics): int {
    $winning = max(1, (int)($metrics['winningStates'] ?? 0));
    $losing = max(0, (int)($metrics['losingStates'] ?? 0));
    $reachable = max(1, (int)($metrics['reachableStates'] ?? ($winning + $losing)));
    $decision = max(0, (int)($metrics['decisionStates'] ?? 0));
    $decisionDen = max(1, $decision);
    $forced = score_clamp((int)($metrics['forcedStates'] ?? 0), 0, $decision);
    $trap = score_clamp((int)($metrics['trapStates'] ?? 0), 0, $decision);
    $autoFinish = max(0, (int)($metrics['autoFinishStates'] ?? 0));
    $legalFirst = max(1, (int)($metrics['legalFirstMoves'] ?? 0));
    $losingFirst = score_clamp((int)($metrics['losingFirstMoves'] ?? 0), 0, $legalFirst);
    $winningFirst = score_clamp((int)($metrics['winningFirstMoves'] ?? 0), 0, $legalFirst);
    $depth = max(1, (int)($metrics['maxSolutionDepth'] ?? 0));

    $trapBp = score_ratio_bp($trap, $decisionDen);
    $forcedBp = score_ratio_bp($forced, $decisionDen);
    $criticalBp = score_div(
        min($trapBp, $forcedBp) + score_div($trapBp * $forcedBp, 10000),
        2
    );
    $trapPoints = score_div($trapBp * TRAP_WEIGHT, 10000);
    $criticalPoints = score_div($criticalBp * CRITICAL_WEIGHT, 10000);

    $openingBp = score_ratio_bp($losingFirst, $legalFirst);
    $earlyPoints = score_div($openingBp * EARLY_TRAP_WEIGHT, 10000);
    if ($losingFirst > 0 && $winningFirst === 1) {
        $earlyPoints += EARLY_CRITICAL_BONUS;
    }
    $earlyPoints = min(EARLY_TRAP_WEIGHT, $earlyPoints);

    $autoBp = score_ratio_bp($autoFinish, $decisionDen);
    $autoPenalty = score_div($autoBp * AUTO_FINISH_WEIGHT, 10000);

    $logReach = min(LOG2_CAP, score_ilog2($reachable));
    $logDecision = min(LOG2_CAP, score_ilog2(max(1, $decision)));
    $searchPoints = score_div(($logReach + $logDecision) * SEARCH_WEIGHT, 32);

    $blockedBp = score_ratio_bp(max(0, $depth - $legalFirst), $depth);
    $depthBp = score_ratio_bp(score_clamp($depth - 6, 0, 14), 14);
    $layoutPoints = score_div($blockedBp * LAYOUT_BLOCKED_WEIGHT, 10000)
        + score_div($depthBp * LAYOUT_DEPTH_WEIGHT, 10000);

    $total = BASE_SCORE_FLOOR + $trapPoints + $criticalPoints + $earlyPoints
        + $searchPoints + $layoutPoints - $autoPenalty;
    return score_clamp($total, MIN_BASE_SCORE, MAX_BASE_SCORE);
}

function tier_for_level(int $losing, int $baseScore): string {
    if ($losing === 0) {
        return 'common';
    }
    if ($baseScore <= UNCOMMON_MAX_SCORE) {
        return 'uncommon';
    }
    if ($baseScore <= RARE_MAX_SCORE) {
        return 'rare';
    }
    if ($baseScore <= EPIC_MAX_SCORE) {
        return 'epic';
    }
    return 'legendary';
}

function stage_json_files(string $dir, int $pid, array &$staged): void {
    $index = count($staged);
    foreach (glob($dir . '/*.json') ?: [] as $path) {
        $tmpPath = $path . '.indexing.' . $pid . '.' . $index . '.tmp';
        if (!rename($path, $tmpPath)) {
            throw new RuntimeException('Failed to stage ' . $path);
        }
        $staged[] = ['orig' => $path, 'tmp' => $tmpPath];
        $index++;
    }
}

$dryRun = in_array('--dry-run', $argv, true);
if (in_array('--help', $argv, true) || in_array('-h', $argv, true)) {
    fwrite(STDERR, "Usage: php tools/index_levels.php [--dry-run]\n");
    exit(0);
}

$config = load_level_config($root);
$levelsDir = (string)$config['allDirPath'];
$freeLevelsDir = (string)$config['freeDirPath'];
$paidLevelsDir = (string)$config['paidDirPath'];
$freeStride = (int)$config['freeStride'];
$packPaths = $config['packPaths'];
$achievementSetsDir = (string)$config['achievementSetsDirPath'];
$freeLevelsResDir = project_res_path($root, (string)$config['freeDir']);
$paidLevelsResDir = project_res_path($root, (string)$config['paidDir']);

$files = glob($levelsDir . '/*.json') ?: [];
if (count($files) === 0) {
    fwrite(STDERR, "No level files found in $levelsDir\n");
    exit(1);
}

$levels = [];
foreach ($files as $path) {
    $text = (string)file_get_contents($path);
    $data = json_decode($text, true, 512, JSON_THROW_ON_ERROR);
    if (!is_array($data)) {
        fwrite(STDERR, "Invalid level JSON: $path\n");
        exit(1);
    }
    if (!isset($data['solver']) || !is_array($data['solver']) || ($data['solver']['winnable'] ?? false) !== true) {
        fwrite(STDERR, "Level is not solver-verified/winnable: $path\n");
        exit(1);
    }
    $metrics = $data['solver']['metrics'] ?? [];
    if (!is_array($metrics)) {
        $metrics = [];
    }
    $oldId = (string)($data['id'] ?? '');
    $oldTier = (string)($data['tier'] ?? '');
    if ($oldId === '') {
        fwrite(STDERR, "Level has no id: $path\n");
        exit(1);
    }
    $levels[] = [
        'path' => $path,
        'text' => $text,
        'oldId' => $oldId,
        'oldTier' => $oldTier,
        'contentHash' => (string)($data['contentHash'] ?? ''),
        'baseScore' => base_score($metrics),
        'reachable' => (int)($metrics['reachableStates'] ?? 0),
        'losing' => (int)($metrics['losingStates'] ?? 0),
        'winning' => (int)($metrics['winningStates'] ?? 0),
    ];
}

usort($levels, static function (array $a, array $b): int {
    return [$a['baseScore'], $a['reachable'], $a['losing'], $a['oldId']]
        <=> [$b['baseScore'], $b['reachable'], $b['losing'], $b['oldId']];
});

$commonLevels = [];
$scoredLevels = [];
foreach ($levels as $level) {
    $level['newTier'] = tier_for_level($level['losing'], $level['baseScore']);
    if ($level['newTier'] === 'common') {
        $commonLevels[] = $level;
    } else {
        $scoredLevels[] = $level;
    }
}
$levels = array_merge($commonLevels, $scoredLevels);

$n = count($levels);
$tierCounts = array_fill_keys(TIERS, 0);
$freeCount = 0;
$freeCommonCount = 0;
$freeNonCommonCount = 0;
$nonCommonIndex = 0;
foreach ($levels as $i => &$level) {
    $newId = sprintf('level-%04d', $i + 1);
    if ($level['newTier'] === 'common') {
        $isFree = true;
    } else {
        $isFree = ($nonCommonIndex % $freeStride) === 0;
        $nonCommonIndex++;
    }
    $level['newId'] = $newId;
    $level['isFree'] = $isFree;
    $tierCounts[$level['newTier']]++;
    if ($isFree) {
        $freeCount++;
        if ($level['newTier'] === 'common') {
            $freeCommonCount++;
        } else {
            $freeNonCommonCount++;
        }
    }
}
unset($level);

foreach ($levels as $level) {
    printf(
        "%-12s -> %-10s %-10s -> %-9s base=%-5d reach=%-5d lose=%-5d win=%-5d%s\n",
        $level['oldId'],
        $level['newId'],
        $level['oldTier'],
        $level['newTier'],
        $level['baseScore'],
        $level['reachable'],
        $level['losing'],
        $level['winning'],
        $level['isFree'] ? ' [free]' : '',
    );
}
echo "Distribution:";
foreach (TIERS as $tier) {
    echo " $tier={$tierCounts[$tier]}";
}
$nonCommonCount = $n - $freeCommonCount;
$freeRatio = $nonCommonCount > 0 ? sprintf('%.2f:1', $nonCommonCount / max(1, $freeNonCommonCount)) : 'n/a';
echo " free={$freeCount}/{$n} (common free={$freeCommonCount}/{$tierCounts['common']}, non-common free={$freeNonCommonCount}/{$nonCommonCount}, freeStride={$freeStride}, non-common paid:free ratio {$freeRatio})\n";

if ($dryRun) {
    echo "Dry run: no files changed.\n";
    exit(0);
}

$freeIds = [];
$allIds = [];
foreach ($levels as $level) {
    $allIds[] = $level['newId'];
    if ($level['isFree']) {
        $freeIds[] = $level['newId'];
    }
}

$paidStaged = [];
$freeStaged = [];
$writtenPaid = [];
$writtenFree = [];
try {
    if (!is_dir($paidLevelsDir) && !mkdir($paidLevelsDir, 0775, true) && !is_dir($paidLevelsDir)) {
        throw new RuntimeException('Failed creating paid level directory ' . $paidLevelsDir);
    }
    if (!is_dir($freeLevelsDir) && !mkdir($freeLevelsDir, 0775, true) && !is_dir($freeLevelsDir)) {
        throw new RuntimeException('Failed creating free level directory ' . $freeLevelsDir);
    }
    stage_json_files($paidLevelsDir, getmypid(), $paidStaged);
    stage_json_files($freeLevelsDir, getmypid(), $freeStaged);

    foreach ($levels as &$level) {
        $newText = preg_replace(
            '/^(\s*"id"\s*:\s*)"[^"]*"/m',
            '$1"' . $level['newId'] . '"',
            $level['text'],
            1
        );
        $newText = preg_replace(
            '/^(\s*"tier"\s*:\s*)"[^"]*"/m',
            '$1"' . $level['newTier'] . '"',
            (string)$newText,
            1
        );
        if (!is_string($newText) || !str_contains($newText, '"id": "' . $level['newId'] . '"')) {
            throw new RuntimeException('Failed updating id/tier in ' . $level['oldId']);
        }
        $level['newText'] = $newText;
        $dest = $paidLevelsDir . '/' . $level['newId'] . '.json';
        if (file_put_contents($dest, $newText) === false) {
            throw new RuntimeException('Failed writing ' . $dest);
        }
        $writtenPaid[] = $dest;
    }
    unset($level);

    foreach ($levels as $level) {
        if (!$level['isFree']) {
            continue;
        }
        $freeDest = $freeLevelsDir . '/' . $level['newId'] . '.json';
        if (file_put_contents($freeDest, $level['newText']) === false) {
            throw new RuntimeException('Failed writing ' . $freeDest);
        }
        $writtenFree[] = $freeDest;
    }
} catch (Throwable $e) {
    fwrite(STDERR, $e->getMessage() . "\n");
    // Best-effort rollback of any new outputs, then restore staged old outputs.
    foreach ($writtenPaid as $dest) {
        if (is_file($dest)) {
            @unlink($dest);
        }
    }
    foreach ($writtenFree as $dest) {
        if (is_file($dest)) {
            @unlink($dest);
        }
    }
    foreach (array_merge($paidStaged, $freeStaged) as $stage) {
        if (isset($stage['tmp']) && is_file($stage['tmp'])) {
            @rename($stage['tmp'], $stage['orig']);
        }
    }
    exit(1);
}

foreach (array_merge($paidStaged, $freeStaged) as $stage) {
    @unlink($stage['tmp']);
}

// Update pack manifests: paid gets the full indexed set; free gets all common
// levels plus every freeStride-th non-common level (default 1:2 split for the
// non-common tiers). Each manifest carries its edition-specific levelsDir.
foreach ($packPaths as $packKind => $packPath) {
    if (!is_file($packPath)) {
        continue;
    }
    $pack = json_decode((string)file_get_contents($packPath), true, 512, JSON_THROW_ON_ERROR);
    if (!is_array($pack)) {
        continue;
    }
    $packId = (string)($pack['id'] ?? $packKind);
    if ($packId === 'free') {
        $pack['levels'] = $freeIds;
        $pack['levelsDir'] = $freeLevelsResDir;
    } elseif ($packId === 'paid') {
        $pack['levels'] = $allIds;
        $pack['levelsDir'] = $paidLevelsResDir;
    } else {
        continue;
    }
    file_put_contents($packPath, pretty_json_2($pack));
}

// Achievement set marker: canonical free-edition level hashes, shipped in
// both editions so Galore can evaluate the Completionist achievement
// without exposing free level data in the paid build.
if (!is_dir($achievementSetsDir) && !mkdir($achievementSetsDir, 0775, true) && !is_dir($achievementSetsDir)) {
    fwrite(STDERR, "Failed creating achievement sets directory $achievementSetsDir\n");
    exit(1);
}
$freeSetEntries = [];
foreach ($levels as $level) {
    if ($level['isFree']) {
        $freeSetEntries[] = [
            'id' => $level['newId'],
            'contentHash' => $level['contentHash'],
        ];
    }
}
$freeSetPath = $achievementSetsDir . '/free_levels.json';
file_put_contents($freeSetPath, pretty_json_2([
    'schemaVersion' => 1,
    'levels' => $freeSetEntries,
]));

echo "Indexed $n level(s) from source: paid=$n free=$freeCount (common=$freeCommonCount/{$tierCounts['common']}, non-common=$freeNonCommonCount/$nonCommonCount at stride {$freeStride}). Saves/leaderboards are keyed by contentHash, so surviving levels keep their records; removed levels remain frozen orphans.\n";
