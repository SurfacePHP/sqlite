# SQLite

Transactional Android SQLite document collections. Private development package, `composer require surfacephp/sqlite:dev-main`
after registering this repository as a Composer VCS source. Rebuild the native app.

```php
use Surface\SQLite\SQLite;

SQLite::batch('tasks', ['a' => ['title' => 'Demo'], 'b' => null]);
SQLite::get('tasks', 'a');
SQLite::page('tasks');
```

Each batch commits atomically. get returns an `{id,value}` row or null. page returns ordered `{id,value}` rows; pass the last ID as `after`. App-private unencrypted storage, JSON documents up to 32 KiB each. No raw SQL over the preview channel.

Run `composer test` for the PHP bridge contract. Native behavior requires a device.
