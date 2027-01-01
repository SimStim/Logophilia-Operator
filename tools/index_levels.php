#!/usr/bin/env php
<?php
declare(strict_types=1);

/**
 * Index all existing levels and produce the two edition-specific level sets.
 *
 * The full/paid pool lives in data/levels/paid/*.json and is renumbered/tiered
 * in place as level-0001.json ... level-NNNN.json. For the initial launch the
 * free edition receives every 2nd indexed level (positions 1, 3, 5, ... ->
 * level-0001, level-0003, ...), giving the launch policy ratio of 1:2
 * free:paid levels. New levels generated after launch are paid-first/only.
 * Both pack manifests are updated with their ordered level lists and
 * levelsDir paths.
 *
 * Levels are sorted easiest -> hardest by baseScore
 * (1000 + 1000 * losing / winning), reachableStates, losingStates and old ID,
 * then split into five balanced quantile tiers
 * (common/uncommon/rare/epic/legendary).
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
const FREE_LEVEL_STRIDE = 2;
$root = dirname(__DIR__);
$levelsDir = $root . '/data/levels/paid';
$freeLevelsDir = $root . '/data/levels/free';
$packPaths = [
    $root . '/data/packs/free.json',
    $root . '/data/packs/paid.json',
];

$dryRun = in_array('--dry-run', $argv, true);
if (in_array('--help', $argv, true) || in_array('-h', $argv, true)) {
    fwrite(STDERR, "Usage: php tools/index_levels.php [--dry-run]\n");
    exit(0);
}

function pretty_json_2(mixed $data): string {
    $json = json_encode($data, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR);
    $json = preg_replace_callback('/^( +)/m', static function (array $m): string {
        return str_repeat(' ', intdiv(strlen($m[1]), 2));
    }, $json);
    return $json . "\n";
}

function base_score(array $metrics): int {
    $winning = max(1, (int)($metrics['winningStates'] ?? 0));
    $losing = max(0, (int)($metrics['losingStates'] ?? 0));
    return 1000 + intdiv(2000 * $losing + $winning, 2 * $winning);
}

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

$n = count($levels);
$tierCount = count(TIERS);
$tierCounts = array_fill_keys(TIERS, 0);
$freeCount = 0;
foreach ($levels as $i => &$level) {
    $tierIndex = intdiv($i * $tierCount, $n);
    $newTier = TIERS[$tierIndex];
    $newId = sprintf('level-%04d', $i + 1);
    $isFree = ($i % FREE_LEVEL_STRIDE) === 0;
    $level['newId'] = $newId;
    $level['newTier'] = $newTier;
    $level['isFree'] = $isFree;
    $tierCounts[$newTier]++;
    if ($isFree) {
        $freeCount++;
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
$freeStride = FREE_LEVEL_STRIDE;
echo "Distribution:";
foreach (TIERS as $tier) {
    echo " $tier={$tierCounts[$tier]}";
}
echo " free={$freeCount}/{$n} (every {$freeStride}nd indexed level, initial-launch 1:2 free:paid)\n";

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

// Stage old paid-pool files under non-.json names so renumbering cannot collide.
$staged = [];
foreach ($levels as $i => &$level) {
    $tmpPath = $level['path'] . '.indexing.' . getmypid() . '.' . $i . '.tmp';
    if (!rename($level['path'], $tmpPath)) {
        fwrite(STDERR, "Failed to stage {$level['path']}\n");
        exit(1);
    }
    $level['stagedPath'] = $tmpPath;
    $staged[] = $tmpPath;
}
unset($level);

$writtenFree = [];
try {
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
        $dest = $levelsDir . '/' . $level['newId'] . '.json';
        if (file_put_contents($dest, $newText) === false) {
            throw new RuntimeException('Failed writing ' . $dest);
        }
        $level['newText'] = $newText;
    }
    unset($level);

    if (!is_dir($freeLevelsDir) && !mkdir($freeLevelsDir, 0775, true) && !is_dir($freeLevelsDir)) {
        throw new RuntimeException('Failed creating free level directory ' . $freeLevelsDir);
    }
    foreach (glob($freeLevelsDir . '/*.json') ?: [] as $staleFree) {
        @unlink($staleFree);
    }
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
    // Best-effort rollback of the paid pool and any free files written.
    foreach ($levels as $level) {
        $dest = $levelsDir . '/' . $level['newId'] . '.json';
        if (is_file($dest)) {
            @unlink($dest);
        }
    }
    foreach ($writtenFree as $freeFile) {
        if (is_file($freeFile)) {
            @unlink($freeFile);
        }
    }
    foreach ($levels as $level) {
        if (isset($level['stagedPath']) && is_file($level['stagedPath'])) {
            @rename($level['stagedPath'], $level['path']);
        }
    }
    exit(1);
}

foreach ($staged as $tmpPath) {
    @unlink($tmpPath);
}

// Update pack manifests: paid gets the full indexed set, free gets the
// initial-launch 1:2 subset (every 2nd indexed level); each manifest carries
// its edition-specific levelsDir.
foreach ($packPaths as $packPath) {
    if (!is_file($packPath)) {
        continue;
    }
    $pack = json_decode((string)file_get_contents($packPath), true, 512, JSON_THROW_ON_ERROR);
    if (!is_array($pack)) {
        continue;
    }
    $packId = (string)($pack['id'] ?? '');
    if ($packId === 'free') {
        $pack['levels'] = $freeIds;
        $pack['levelsDir'] = 'res://data/levels/free';
    } elseif ($packId === 'paid') {
        $pack['levels'] = $allIds;
        $pack['levelsDir'] = 'res://data/levels/paid';
    } else {
        continue;
    }
    file_put_contents($packPath, pretty_json_2($pack));
}

// Achievement set marker: canonical free-edition level hashes, shipped in
// both editions so Galore can evaluate the Free Completionist achievement
// without exposing free level data in the paid build.
$achievementSetsDir = $root . '/data/achievement_sets';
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

echo "Indexed $n level(s): paid=$n free=$freeCount (stride {$freeStride}). Saves/leaderboards are keyed by contentHash, so surviving levels keep their records; removed levels remain frozen orphans.\n";
