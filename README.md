<p align="center">
  <a href="https://github.com/SurfacePHP/surface"><img src="docs/banner.svg" alt="SurfacePHP SQLite" width="100%"></a>
</p>

<p align="center"><strong>Transactional SQLite document collections for mobile and desktop</strong></p>

<p align="center">
  <a href="https://packagist.org/packages/surfacephp/sqlite"><img alt="Packagist downloads" src="https://img.shields.io/packagist/dt/surfacephp/sqlite?style=flat-square&amp;logo=packagist"></a>
</p>

<p align="center"><a href="LICENSE">MIT</a> · <a href="https://opencollective.com/surfacephp">Sponsor SurfacePHP</a></p>

Transactional SQLite collections on Android, iOS, Linux, macOS and Windows.

Install with `composer require surfacephp/sqlite`. Rebuild the native app.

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
