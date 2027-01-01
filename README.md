<p align="center">
  <a href="https://github.com/SurfacePHP/surface"><img src="docs/banner.svg" alt="SurfacePHP SQLite" width="100%"></a>
</p>

<p align="center"><strong>Transactional SQLite document collections for mobile and desktop</strong></p>

<p align="center"><a href="LICENSE">MIT</a> · <a href="https://opencollective.com/surfacephp">Sponsor SurfacePHP</a></p>

Transactional SQLite collections on Android, iOS, Linux, macOS and Windows.

With the private catalog configured, run `surface plugin add sqlite` in the
project and rebuild the native app.

```php
use Surface\SQLite\SQLite;

SQLite::batch('tasks', ['a' => ['title' => 'Demo'], 'b' => null])->then(
    static function (int $count) use ($showTask, $failed) {
        SQLite::get('tasks', 'a')->then($showTask, $failed);
    },
    $failed,
);
```

Each batch commits atomically. get returns an `{id,value}` row or null. page returns ordered `{id,value}` rows; pass the last ID as `after`. App-private unencrypted storage, JSON documents up to 32 KiB each. No raw SQL over the preview channel.

## Migration to 1.0.0

Preserve the app identifier, data directory and collection names. A batch
accepts 1–100 edits. `SQLite::page('tasks', after: 'a', limit: 20)` accepts
1–50 rows per call. Invalid keys, document sizes and counts fail before
dispatch. Handle `database_error` in the rejection callback. Retry the
whole batch after correcting the error. The `transactions` example checks
rollback and paging across restarts. Run `composer test` for the PHP contract.

iOS links the system SQLite library and runs operations on a serial background queue.
It rejects malformed stored rows and incomplete pages with `database_error`.
After 30 seconds a pending operation rejects with `database_timeout`; a
terminating host uses `database_closed`. Queued writes are discarded. If a
commit was already underway, read back by ID before retrying. Preserve the
same document IDs to avoid applying an edit twice.

Desktop uses synchronous, bounded operations with system SQLite on macOS
and bundled SQLite on Windows and Linux. The local catalog supplies Linux
x64 and Windows x64 libraries. For a custom library, build with
`cargo build --locked --release` and copy the release library under your project's
`.surface/plugins/` into `linux/libsurface_plugin_sqlite.so`,
`windows/x64/surface_plugin_sqlite.dll` or `macos/<arm64|x86_64>/libsurface_plugin_sqlite.dylib`.
Set `SURFACE_APP_ID` to a stable unique identifier or supply an absolute app-specific
`SURFACE_DATA_DIR`. Run `php -d ffi.enable=1 tests/desktop.php target/release/libsurface_plugin_sqlite.so`
with the corresponding path on each desktop host.
