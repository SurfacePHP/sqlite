<?php

declare(strict_types=1);

use Surface\SQLite\SQLite;

require ($argv[1] ?? dirname(__DIR__) . '/vendor/autoload.php');
require_once dirname(__DIR__) . '/src/SQLite.php';

function surface_native_call(string $plugin, string $op, string $payload): string
{
    if ($plugin !== 'sqlite' || $op === 'poll') {
        throw new LogicException('Unexpected route');
    }
    json_decode($payload, true, flags: JSON_THROW_ON_ERROR);
    return '{"ok":true,"value":null}';
}

SQLite::batch('tasks', ['a' => ['title' => 'Demo'], 'b' => null]);
SQLite::get('tasks', 'a');
SQLite::page('tasks');
try {
    SQLite::batch('../db', ['a' => []]);
    throw new LogicException('Invalid input accepted');
} catch (InvalidArgumentException) {
}

echo "SQLite contract passed\n";
