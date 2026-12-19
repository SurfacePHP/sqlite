use rusqlite::{params, Connection, OpenFlags};
use serde_json::{json, Value};
use std::ffi::{c_char, CStr, CString};
use std::path::PathBuf;

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

fn directory() -> Result<PathBuf> {
    if let Some(dir) = std::env::var_os("SURFACE_DATA_DIR") {
        return Ok(dir.into());
    }
    let id = std::env::var("SURFACE_APP_ID")?;
    key(&Value::String(id.clone()))?;
    if !id.starts_with(|c: char| c.is_ascii_alphanumeric()) || id.ends_with('.') {
        return Err("invalid application id".into());
    }
    let home = |name| {
        std::env::var_os(name)
            .map(PathBuf::from)
            .ok_or("missing home")
    };
    let base = if cfg!(windows) {
        home("APPDATA")?
    } else if cfg!(target_os = "macos") {
        home("HOME")?.join("Library/Application Support")
    } else {
        home("XDG_DATA_HOME").or_else(|_| home("HOME").map(|p| p.join(".local/share")))?
    };
    Ok(base.join(id))
}

fn open() -> Result<Connection> {
    let dir = directory()?;
    if !dir.is_absolute() {
        return Err("expected absolute directory".into());
    }
    let mut builder = std::fs::DirBuilder::new();
    #[cfg(unix)]
    {
        use std::os::unix::fs::DirBuilderExt;
        builder.mode(0o700);
    }
    builder.recursive(true).create(&dir)?;
    let db = Connection::open_with_flags(
        dir.join("surface-documents.db"),
        OpenFlags::SQLITE_OPEN_READ_WRITE
            | OpenFlags::SQLITE_OPEN_CREATE
            | OpenFlags::SQLITE_OPEN_NOFOLLOW,
    )?;
    db.busy_timeout(std::time::Duration::from_millis(250))?;
    db.execute_batch(
        "CREATE TABLE IF NOT EXISTS docs(c TEXT,id TEXT,doc TEXT NOT NULL,PRIMARY KEY(c,id))",
    )?;
    Ok(db)
}

fn key(value: &Value) -> Result<&str> {
    value
        .as_str()
        .filter(|v| {
            (1..=128).contains(&v.len())
                && v.bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b"_.-".contains(&b))
        })
        .ok_or_else(|| "invalid key".into())
}

fn run(db: &mut Connection, op: &str, args: &Value) -> Result<Value> {
    let c = key(&args["collection"])?;
    if op == "batch" {
        let rows = args["rows"]
            .as_array()
            .filter(|r| (1..=100).contains(&r.len()))
            .ok_or("invalid batch")?;
        let tx = db.transaction()?;
        for row in rows {
            let id = key(&row["id"])?;
            let value = row.get("value").ok_or("missing value")?;
            if value.is_null() {
                tx.execute("DELETE FROM docs WHERE c=? AND id=?", params![c, id])?;
            } else {
                let doc = serde_json::to_string(value)?;
                if !(value.is_array() || value.is_object()) || doc.len() > 32768 {
                    return Err("invalid document".into());
                }
                tx.execute(
                    "INSERT OR REPLACE INTO docs VALUES(?,?,?)",
                    params![c, id, doc],
                )?;
            }
        }
        tx.commit()?;
        return Ok(json!(rows.len()));
    }
    let (sql, cursor, limit) = match op {
        "get" => (
            "SELECT id,doc FROM docs WHERE c=? AND id=? LIMIT ?",
            key(&args["id"])?,
            1,
        ),
        "page" => (
            "SELECT id,doc FROM docs WHERE c=? AND id>? ORDER BY id LIMIT ?",
            if args["after"] == "" {
                ""
            } else {
                key(&args["after"])?
            },
            args["limit"]
                .as_i64()
                .filter(|n| (1..=50).contains(n))
                .ok_or("invalid limit")?,
        ),
        _ => return Err("unknown operation".into()),
    };
    let mut query = db.prepare(sql)?;
    let mut rows = query.query(params![c, cursor, limit])?;
    let mut page = Vec::new();
    while let Some(row) = rows.next()? {
        let value: Value = serde_json::from_str(&row.get::<_, String>(1)?)?;
        page.push(json!({"id":row.get::<_,String>(0)?,"value":value}));
    }
    Ok(if op == "get" {
        page.pop().unwrap_or(Value::Null)
    } else {
        Value::Array(page)
    })
}

#[no_mangle]
pub extern "C" fn surface_plugin_abi_version() -> u32 {
    1
}
#[no_mangle]
pub extern "C" fn surface_plugin_id() -> *const c_char {
    c"sqlite".as_ptr()
}

/// # Safety
/// Both arguments must be null or valid nul-terminated strings.
#[no_mangle]
pub unsafe extern "C" fn surface_plugin_call(
    op: *const c_char,
    data: *const c_char,
) -> *mut c_char {
    let answer = std::panic::catch_unwind(|| -> Result<Value> {
        if op.is_null() || data.is_null() {
            return Err("invalid arguments".into());
        }
        let args = serde_json::from_slice(CStr::from_ptr(data).to_bytes())?;
        run(&mut open()?, CStr::from_ptr(op).to_str()?, &args)
    });
    let response = match answer {
        Ok(Ok(value)) => json!({"ok":true,"value":value}),
        _ => json!({"ok":false,"error":"database_error"}),
    };
    CString::new(response.to_string()).unwrap().into_raw()
}

/// # Safety
/// Only pass null or an unfreed result of surface_plugin_call.
#[no_mangle]
pub unsafe extern "C" fn surface_plugin_free(value: *mut c_char) {
    if !value.is_null() {
        drop(CString::from_raw(value));
    }
}
