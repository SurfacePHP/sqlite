"""Run against the built plugin ABI: python3 tests/desktop.py path/to/library."""
import ctypes as c
import json
import os
import sys
import tempfile

lib = c.CDLL(sys.argv[1])
lib.surface_plugin_call.argtypes = [c.c_char_p, c.c_char_p]
lib.surface_plugin_call.restype = c.c_void_p
lib.surface_plugin_free.argtypes = [c.c_void_p]
lib.surface_plugin_free.restype = None

def call(op, collection="notes", **args):
    ptr = lib.surface_plugin_call(op.encode(), json.dumps(dict(collection=collection, **args)).encode())
    try:
        return json.loads(c.string_at(ptr))
    finally:
        lib.surface_plugin_free(ptr)

with tempfile.TemporaryDirectory() as path:
    os.environ["SURFACE_DATA_DIR"] = path
    a = {"id": "a", "value": {"request": "Привет", "n": 2}}
    b = {"id": "b", "value": [True, None]}
    assert call("batch", rows=[b,a]) == {"ok": True, "value": 2}
    assert call("page", after="", limit=1)["value"] == [a]
    assert call("page", after="a", limit=4)["value"] == [b]
    assert call("get", "other", id="a")["value"] is None
    delete = {"id":"a", "value":None}
    assert not call("batch", rows=[delete, {"id":"b"}])["ok"]
    assert call("get", id="a")["value"] == a
    assert call("batch", rows=[delete])["ok"]
    assert call("get", id="a")["value"] is None
    assert not call("page", after="", limit=51)["ok"]
    assert not call("batch", rows=[{"id":"b","value":["x"*32768]}])["ok"]
    print("SQLite persistence, isolation, pagination, rollback, deletion and limits passed")
