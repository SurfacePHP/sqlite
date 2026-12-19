# SQLite

Transactional SQLite collections on Android, iOS, Linux, macOS and Windows. Private development package, `composer require surfacephp/sqlite:dev-main`
after registering this repository as a Composer VCS source. Rebuild the native app.

```php
use Surface\SQLite\SQLite;

SQLite::batch('tasks', ['a' => ['title' => 'Demo'], 'b' => null]);
SQLite::get('tasks', 'a');
SQLite::page('tasks');
```

Each batch commits atomically. get returns an `{id,value}` row or null. page returns ordered `{id,value}` rows; pass the last ID as `after`. App-private unencrypted storage, JSON documents up to 32 KiB each. No raw SQL over the preview channel.

Run `composer test` for the PHP bridge contract. Native behavior requires a device.

iOS links the system SQLite library and runs operations on a serial background queue.
Desktop uses synchronous, bounded operations with system SQLite on macOS and bundled SQLite on Windows and Linux. Build with
`cargo build --locked --release` and copy the release library under your project's
`.surface/plugins/` into `linux/libsurface_plugin_sqlite.so`,
`windows/x64/surface_plugin_sqlite.dll` or `macos/<arm64|x86_64>/libsurface_plugin_sqlite.dylib`.
Set `SURFACE_APP_ID` to a stable unique identifier or supply an absolute app-specific
`SURFACE_DATA_DIR`. Run `python3 tests/desktop.py target/release/libsurface_plugin_sqlite.so`
with the corresponding path on each desktop host.
