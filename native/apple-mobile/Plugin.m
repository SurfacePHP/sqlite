#import "SurfaceApplePlugin.h"
#import <dispatch/dispatch.h>
#import <sqlite3.h>

// Only the main queue delivers responses. The serial database worker checks
// cancellation before starting or committing each write transaction.
@interface SurfaceDocumentQuery : NSObject
@property(atomic) BOOL closed;
@property(atomic, copy) NSDictionary *arguments;
@property(nonatomic, copy) SurfaceCompletion reply;
- (void)finish:(id)value error:(NSString *)error;
@end

static NSMutableSet<SurfaceDocumentQuery *> *pendingQueries;
@implementation SurfaceDocumentQuery
+ (void)terminate:(NSNotification *)note {
    for (SurfaceDocumentQuery *query in pendingQueries.allObjects) [query finish:nil error:@"database_closed"];
}
- (void)finish:(id)value error:(NSString *)error {
    if (self.closed) return;
    self.closed = YES;
    SurfaceCompletion done = self.reply;
    self.reply = nil;
    self.arguments = nil;
    [pendingQueries removeObject:self];
    done(error ? nil : value, error);
}
@end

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
        data = [NSJSONSerialization dataWithJSONObject:doc options:NSJSONWritingWithoutEscapingSlashes error:NULL];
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

static id execute(sqlite3 *db, NSString *op, SurfaceDocumentQuery *query) {
    NSDictionary *args = query.arguments;
    NSString *collection = args[@"collection"];
    if (!validKey(collection)) return nil;
    if (sqlite3_exec(db, "CREATE TABLE IF NOT EXISTS docs(c TEXT,id TEXT,doc TEXT NOT NULL,PRIMARY KEY(c,id))",
                     NULL, NULL, NULL) != SQLITE_OK) return nil;
    if ([op isEqualToString:@"batch"]) {
        NSArray *rows = args[@"rows"];
        if (![rows isKindOfClass:NSArray.class] || rows.count < 1 || rows.count > 100) return nil;
        if (query.closed || sqlite3_exec(db, "BEGIN IMMEDIATE", NULL, NULL, NULL) != SQLITE_OK) return nil;
        @try {
            for (NSDictionary *row in rows) if (query.closed || !change(db, collection, row)) return nil;
            if (!query.closed && sqlite3_exec(db, "COMMIT", NULL, NULL, NULL) == SQLITE_OK) return @(rows.count);
            return nil;
        } @finally {
            if (!sqlite3_get_autocommit(db)) sqlite3_exec(db, "ROLLBACK", NULL, NULL, NULL);
        }
    }
    BOOL one = [op isEqualToString:@"get"];
    if (!one && ![op isEqualToString:@"page"]) return nil;
    NSString *cursor = one ? args[@"id"] : args[@"after"];
    if (!validKey(cursor) && (one || ![cursor isEqual:@""])) return nil;
    NSNumber *limit = one ? @1 : args[@"limit"];
    if (![limit isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)limit) == CFBooleanGetTypeID() ||
        limit.integerValue < 1 || limit.integerValue > 50 || limit.doubleValue != limit.integerValue) return nil;
    const char *sql = one ? "SELECT id,doc FROM docs WHERE c=? AND id=? LIMIT ?" :
        "SELECT id,doc FROM docs WHERE c=? AND id>? ORDER BY id LIMIT ?";
    sqlite3_stmt *stmt = NULL;
    if (sqlite3_prepare_v2(db, sql, -1, &stmt, NULL) != SQLITE_OK) return nil;
    NSMutableArray *page = [NSMutableArray array];
    int status = SQLITE_ERROR;
    @try {
        if (bindText(stmt, 1, collection) && bindText(stmt, 2, cursor) &&
            sqlite3_bind_int(stmt, 3, limit.intValue) == SQLITE_OK) {
            while (!query.closed && (status = sqlite3_step(stmt)) == SQLITE_ROW) {
                if (sqlite3_column_type(stmt, 0) != SQLITE_TEXT || sqlite3_column_type(stmt, 1) != SQLITE_TEXT) break;
                const unsigned char *key = sqlite3_column_text(stmt, 0);
                const void *bytes = sqlite3_column_blob(stmt, 1);
                int length = sqlite3_column_bytes(stmt, 1);
                if (!key || !bytes || length < 1 || length > 32768) break;
                NSString *rowID = [[NSString alloc] initWithBytes:key length:sqlite3_column_bytes(stmt, 0)
                                                         encoding:NSUTF8StringEncoding];
                NSData *data = [NSData dataWithBytes:bytes length:length];
                id value = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
                if (!validKey(rowID) || (![value isKindOfClass:NSArray.class] &&
                                         ![value isKindOfClass:NSDictionary.class])) break;
                [page addObject:@{@"id":rowID, @"value":value}];
            }
        }
    } @finally {
        sqlite3_finalize(stmt);
    }
    if (status != SQLITE_DONE) return nil;
    return one ? (page.firstObject ?: NSNull.null) : page;
}

SURFACE_APPLE_PLUGIN(sqlite, ^(NSString *op, NSDictionary *args, SurfaceCompletion done) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("dev.surfacephp.sqlite", DISPATCH_QUEUE_SERIAL);
        pendingQueries = [NSMutableSet new];
        [NSNotificationCenter.defaultCenter addObserver:SurfaceDocumentQuery.class selector:@selector(terminate:)
            name:UIApplicationWillTerminateNotification object:nil];
    });
    SurfaceDocumentQuery *request = [SurfaceDocumentQuery new];
    request.reply = done;
    request.arguments = args;
    [pendingQueries addObject:request];
    __weak SurfaceDocumentQuery *owner = request;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [owner finish:nil error:@"database_timeout"];
    });
    dispatch_async(queue, ^{
        @autoreleasepool {
            SurfaceDocumentQuery *job = owner;
            if (!job || job.closed) return;
            sqlite3 *db = NULL;
            id value = nil;
            NSString *error = @"database_error";
            @try {
                const char *path = getenv("SURFACE_DATA_DIR");
                NSString *root = path ? [NSString stringWithUTF8String:path] : nil;
                NSString *file = [root stringByAppendingPathComponent:@"surface-documents.db"];
                int flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOFOLLOW;
                if (!root.isAbsolutePath) error = @"missing_data_directory";
                else if (sqlite3_open_v2(file.fileSystemRepresentation, &db, flags, NULL) == SQLITE_OK) {
                    sqlite3_busy_timeout(db, 1000);
                    sqlite3_limit(db, SQLITE_LIMIT_LENGTH, 65536);
                    value = execute(db, op, job);
                }
            } @catch (NSException *exception) {
                value = nil;
            } @finally {
                sqlite3_close_v2(db);
            }
            if (!job.closed) dispatch_async(dispatch_get_main_queue(), ^{
                [owner finish:value error:value ? nil : error];
            });
        }
    });
})
