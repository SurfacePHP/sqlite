package dev.surfacephp.plugins.sqlite;

import android.app.*;
import android.content.*;
import android.net.Uri;
import android.os.*;
import dev.surfacephp.app.SurfacePlugin;
import java.util.function.Consumer;
import org.json.*;
import android.database.*;
import android.database.sqlite.*;

public final class SQLite implements SurfacePlugin {
    static JSONObject result(Object value, String error) {
        try {
            return new JSONObject().put("ok", error == null)
                .put(error == null ? "value" : "error", error != null ? error : value == null ? JSONObject.NULL : value);
        } catch (JSONException impossible) { throw new AssertionError(impossible); }
    }

    private static final java.util.concurrent.ExecutorService queue = java.util.concurrent.Executors.newSingleThreadExecutor();

    private static String key(String value) {
        if (!value.matches("[a-zA-Z0-9_.-]{1,128}")) throw new IllegalArgumentException();
        return value;
    }

    public void call(Activity host, String op, JSONObject args, Consumer<JSONObject> done) {
        Context context = host.getApplicationContext();
        queue.execute(() -> {
            JSONObject response;
            try (SQLiteDatabase db = context.openOrCreateDatabase("surface-documents.db", 0, null)) {
                db.execSQL("CREATE TABLE IF NOT EXISTS docs (c TEXT, id TEXT, doc TEXT NOT NULL, PRIMARY KEY(c,id))");
                response = result(run(db, op, args), null);
            } catch (Exception e) { response = result(null, "database_error"); }
            done.accept(response);
        });
    }

    private Object run(SQLiteDatabase db, String op, JSONObject args) throws Exception {
        String c = key(args.getString("collection"));
        if ("batch".equals(op)) {
            JSONArray rows = args.getJSONArray("rows");
            if (rows.length() < 1 || rows.length() > 100) throw new IllegalArgumentException();
            db.beginTransaction();
            try {
                for (int i=0; i<rows.length(); i++) {
                    JSONObject row = rows.getJSONObject(i);
                    String id = key(row.getString("id"));
                    Object doc = row.get("value");
                    if (doc == JSONObject.NULL) db.delete("docs", "c=? AND id=?", new String[]{c,id});
                    else {
                        if (!(doc instanceof JSONObject || doc instanceof JSONArray)
                                || doc.toString().getBytes("UTF-8").length > 32768) throw new IllegalArgumentException();
                        db.execSQL("INSERT OR REPLACE INTO docs VALUES(?,?,?)", new Object[]{c,id,doc.toString()});
                    }
                }
                db.setTransactionSuccessful();
            } finally { db.endTransaction(); }
            return rows.length();
        }
        boolean one = "get".equals(op);
        if (!one && !"page".equals(op)) throw new IllegalArgumentException();
        int limit = one ? 1 : args.getInt("limit");
        if (limit < 1 || limit > 50) throw new IllegalArgumentException();
        String cursor = one ? key(args.getString("id")) : args.getString("after");
        JSONArray rows = new JSONArray();
        try (Cursor data = db.query("docs", new String[]{"id","doc"}, one ? "c=? AND id=?" : "c=? AND id>?",
                new String[]{c,cursor}, null,null,"id", String.valueOf(limit))) {
            while (data.moveToNext()) {
                Object value = new JSONTokener(data.getString(1)).nextValue();
                if (one) return new JSONObject().put("id",data.getString(0)).put("value",value);
                rows.put(new JSONObject().put("id",data.getString(0)).put("value",value));
            }
        }
        return one ? JSONObject.NULL : rows;
    }
}
