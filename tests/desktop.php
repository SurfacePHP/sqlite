<?php

declare(strict_types=1);

function verify(bool $ok): void
{
    if (!$ok) {
        throw new RuntimeException('Unexpected SQLite result');
    }
}

$lib = FFI::cdef('char *surface_plugin_call(const char *, const char *); void surface_plugin_free(char *);', realpath($argv[1]));
$call = static function (string $op, array $args = []) use ($lib): array {
    $ptr = $lib->surface_plugin_call($op, json_encode($args + ['collection' => 'notes'], JSON_THROW_ON_ERROR));
    verify($ptr !== null && !FFI::isNull($ptr));
    try {
        return json_decode(FFI::string($ptr), true, flags: JSON_THROW_ON_ERROR);
    } finally {
        $lib->surface_plugin_free($ptr);
    }
};
$dir = sys_get_temp_dir() . '/sqlite-' . bin2hex(random_bytes(12));
verify(mkdir($dir, 0700));
putenv("SURFACE_DATA_DIR=$dir");
try {
    $a = ['id' => 'a', 'value' => ['request' => 'Привет', 'n' => 2]];
    $b = ['id' => 'b', 'value' => [true, null]];
    verify($call('batch', ['rows' => [$b, $a]]) === ['ok' => true, 'value' => 2]);
    verify($call('page', ['after' => '', 'limit' => 1])['value'] == [$a]);
    verify($call('page', ['after' => 'a', 'limit' => 4])['value'] === [$b]);
    verify($call('get', ['collection' => 'other', 'id' => 'a']) === ['ok' => true, 'value' => null]);
    $delete = ['id' => 'a', 'value' => null];
    verify(!$call('batch', ['rows' => [$delete, ['id' => 'b']]])['ok']);
    verify($call('get', ['id' => 'a'])['value'] == $a);
    verify($call('batch', ['rows' => [$delete]])['ok']);
    verify($call('get', ['id' => 'a']) === ['ok' => true, 'value' => null]);
    verify(!$call('page', ['after' => '', 'limit' => 51])['ok']);
    verify(!$call('batch', ['rows' => [['id' => 'b', 'value' => [str_repeat('x', 32768)]]]])['ok']);
    echo "SQLite persistence, isolation, pagination, rollback, deletion and limits passed\n";
} finally {
    foreach (new RecursiveIteratorIterator(new RecursiveDirectoryIterator($dir, FilesystemIterator::SKIP_DOTS),
        RecursiveIteratorIterator::CHILD_FIRST) as $entry) {
        $entry->isDir() && !$entry->isLink() ? rmdir($entry->getPathname()) : unlink($entry->getPathname());
    }
    rmdir($dir);
}
