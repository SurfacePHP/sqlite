<?php

declare(strict_types=1);

namespace Surface\SQLite;

use InvalidArgumentException;
use Surface\Native;
use Surface\NativeRequest;

final class SQLite
{
    private static function check(string $name): void
    {
        if (!preg_match('/\A[a-zA-Z0-9_.-]{1,128}\z/', $name)) {
            throw new InvalidArgumentException('Expected a collection or document ID.');
        }
    }

    /** @param array<string|int, array|null> $changes Null deletes a row. */
    public static function batch(string $collection, array $changes): NativeRequest
    {
        self::check($collection);
        if (!$changes || count($changes) > 100) {
            throw new InvalidArgumentException('Expected 1–100 changes.');
        }
        $rows = [];
        foreach ($changes as $id => $value) {
            self::check((string) $id);
            if ($value !== null && (!is_array($value) || strlen(json_encode($value, JSON_THROW_ON_ERROR)) > 32768)) {
                throw new InvalidArgumentException('Invalid document.');
            }
            $rows[] = ['id' => (string) $id, 'value' => $value];
        }
        return Native::request('sqlite', 'batch', compact('collection', 'rows'));
    }

    public static function get(string $collection, string $id): NativeRequest
    {
        self::check($collection);
        self::check($id);
        return Native::request('sqlite', 'get', compact('collection', 'id'));
    }

    public static function page(string $collection, string $after = '', int $limit = 20): NativeRequest
    {
        self::check($collection);
        if ($after !== '') {
            self::check($after);
        }
        if ($limit < 1 || $limit > 50) {
            throw new InvalidArgumentException('Invalid page size.');
        }
        return Native::request('sqlite', 'page', compact('collection', 'after', 'limit'));
    }
}
