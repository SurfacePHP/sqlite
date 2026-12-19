#import "SurfaceApplePlugin.h"
#import <sqlite3.h>

static BOOL validKey(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 128) return NO;
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-"];
    return [value rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound;
}

static BOOL bindText(sqlite3_stmt *stmt, int index, NSString *text) {
    return sqlite3_bind_text(stmt, index, text.UTF8String, -1, SQLITE_TRANSIENT) == SQLITE_OK;
}

static BOOL change(sqlite3 *db, NSString *collection, NSDictionary *row) {
    if (![row isKindOfClass:NSDictionary.class] || !validKey(row[@"id"])) return NO;
    id doc = row[@"value"];
    BOOL remove = doc == NSNull.null;
    NSData *data = nil;
    if (!remove) {
        if (![doc isKindOfClass:NSArray.class] && ![doc isKindOfClass:NSDictionary.class]) return NO;
        data = [NSJSONSerialization dataWithJSONObject:doc options:NSJSONWritingWithoutEscapingSlashes error:nil];
        if (!data || data.length > 32768) return NO;
    }
    const char *sql = remove ? "DELETE FROM docs WHERE c=? AND id=?" : "INSERT OR REPLACE INTO docs VALUES(?,?,?)";
    sqlite3_stmt *stmt = NULL;
    if (sqlite3_prepare_v2(db, sql, -1, &stmt, NULL) != SQLITE_OK) return NO;
    BOOL ok = bindText(stmt, 1, collection) && bindText(stmt, 2, row[@"id"]) &&
        (remove || sqlite3_bind_text(stmt, 3, data.bytes, (int)data.length, SQLITE_TRANSIENT) == SQLITE_OK) &&
        sqlite3_step(stmt) == SQLITE_DONE;
    sqlite3_finalize(stmt);
    return ok;
}

static id execute(sqlite3 *db, NSString *op, NSDictionary *args) {
    NSString *collection = args[@"collection"];
    if (!validKey(collection)) return nil;
    if (sqlite3_exec(db, "CREATE TABLE IF NOT EXISTS docs(c TEXT,id TEXT,doc TEXT NOT NULL,PRIMARY KEY(c,id))",
                     NULL, NULL, NULL) != SQLITE_OK) return nil;
    if ([op isEqualToString:@"batch"]) {
        NSArray *rows = args[@"rows"];
        if (![rows isKindOfClass:NSArray.class] || rows.count < 1 || rows.count > 100) return nil;
        if (sqlite3_exec(db, "BEGIN IMMEDIATE", NULL, NULL, NULL) != SQLITE_OK) return nil;
        for (NSDictionary *row in rows) {
            if (!change(db, collection, row)) {
                sqlite3_exec(db, "ROLLBACK", NULL, NULL, NULL);
                return nil;
            }
        }
        return sqlite3_exec(db, "COMMIT", NULL, NULL, NULL) == SQLITE_OK ? @(rows.count) : nil;
    }
    BOOL one = [op isEqualToString:@"get"];
    if (!one && ![op isEqualToString:@"page"]) return nil;
    NSString *cursor = one ? args[@"id"] : args[@"after"];
    if (!validKey(cursor) && (one || ![cursor isEqual:@""])) return nil;
    NSNumber *limit = one ? @1 : args[@"limit"];
    if (![limit isKindOfClass:NSNumber.class] || limit.integerValue < 1 || limit.integerValue > 50) return nil;
    const char *sql = one ? "SELECT id,doc FROM docs WHERE c=? AND id=? LIMIT ?" :
        "SELECT id,doc FROM docs WHERE c=? AND id>? ORDER BY id LIMIT ?";
    sqlite3_stmt *stmt = NULL;
    if (sqlite3_prepare_v2(db, sql, -1, &stmt, NULL) != SQLITE_OK) return nil;
    NSMutableArray *page = [NSMutableArray array];
    int status = SQLITE_ERROR;
    if (bindText(stmt, 1, collection) && bindText(stmt, 2, cursor) &&
        sqlite3_bind_int(stmt, 3, limit.intValue) == SQLITE_OK) {
        while ((status = sqlite3_step(stmt)) == SQLITE_ROW) {
            const unsigned char *key = sqlite3_column_text(stmt, 0);
            const void *bytes = sqlite3_column_blob(stmt, 1);
            if (!key || !bytes) break;
            NSString *rowID = [NSString stringWithUTF8String:(const char *)key];
            NSData *data = [NSData dataWithBytes:bytes length:sqlite3_column_bytes(stmt, 1)];
            id value = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (!rowID || !value) break;
            [page addObject:@{@"id":rowID, @"value":value}];
        }
    }
    sqlite3_finalize(stmt);
    if (status != SQLITE_DONE) return nil;
    return one ? (page.firstObject ?: NSNull.null) : page;
}

SURFACE_APPLE_PLUGIN(sqlite, ^(NSString *op, NSDictionary *args, SurfaceCompletion done) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("dev.surfacephp.sqlite", DISPATCH_QUEUE_SERIAL); });
    dispatch_async(queue, ^{
        @autoreleasepool {
            const char *path = getenv("SURFACE_DATA_DIR");
            NSString *root = path ? [NSString stringWithUTF8String:path] : nil;
            if (!root.isAbsolutePath) { done(nil, @"missing_data_directory"); return; }
            sqlite3 *db = NULL;
            NSString *file = [root stringByAppendingPathComponent:@"surface-documents.db"];
            int flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOFOLLOW;
            id value = nil;
            if (sqlite3_open_v2(file.fileSystemRepresentation, &db, flags, NULL) == SQLITE_OK) {
                sqlite3_busy_timeout(db, 1000);
                value = execute(db, op, args);
            }
            sqlite3_close(db);
            done(value, value ? nil : @"database_error");
        }
    });
})
