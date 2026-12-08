"""Unit tests for Pre-Launch v2 Step 3: `change_my_handle` Cloud Function."""

import inspect
import types
import unittest
from unittest import mock

from firebase_functions import https_fn

import main as functions_main


class _FakeSnap:
  def __init__(self, doc_id, data=None, ref=None):
    self.id = doc_id
    self._data = data
    self.exists = data is not None
    self.reference = ref

  def to_dict(self):
    return dict(self._data) if self._data is not None else None


class _FakeDocRef:
  def __init__(self, store, path):
    self._store = store
    self.path = path
    self.id = path.split("/")[-1]

  def get(self, transaction=None):
    return _FakeSnap(self.id, self._store.docs.get(self.path), ref=self)


class _FakeCollection:
  def __init__(self, store, prefix, filters=None):
    self._store = store
    self._prefix = prefix
    self._filters = list(filters or [])

  def document(self, doc_id):
    return _FakeDocRef(self._store, f"{self._prefix}/{doc_id}")

  def where(self, filter=None, **_kwargs):
    return _FakeCollection(self._store, self._prefix, [*self._filters, filter])

  def stream(self):
    prefix = f"{self._prefix}/"
    matched = []
    for p, data in list(self._store.docs.items()):
      if not p.startswith(prefix):
        continue
      rest = p[len(prefix) :]
      if "/" in rest:
        continue
      ok = True
      for f in self._filters:
        if f is None:
          continue
        if f.op_string == "==" and data.get(f.field_path) != f.value:
          ok = False
      if ok:
        matched.append(_FakeSnap(rest, data, ref=_FakeDocRef(self._store, p)))
    return matched


class _FakeTransaction:
  def __init__(self, store):
    self._store = store
    self._ops = []

  def set(self, ref, data, merge=False):
    self._ops.append(("set", ref.path, dict(data), merge))

  def update(self, ref, data):
    self._ops.append(("update", ref.path, dict(data), False))

  def delete(self, ref):
    self._ops.append(("delete", ref.path, None, False))

  def commit(self):
    for kind, path, data, merge in self._ops:
      if kind == "delete":
        self._store.docs.pop(path, None)
      elif kind == "set":
        if merge and path in self._store.docs:
          merged = dict(self._store.docs[path])
          merged.update(data)
          self._store.docs[path] = merged
        else:
          self._store.docs[path] = dict(data)
      elif kind == "update":
        if path not in self._store.docs:
          raise RuntimeError(f"Cannot update missing doc {path}")
        curr = dict(self._store.docs[path])
        curr.update(data)
        self._store.docs[path] = curr


class _FakeFirestore:
  def __init__(self, initial_docs):
    self.docs = {k: dict(v) for k, v in initial_docs.items()}

  def collection(self, name):
    return _FakeCollection(self, name)

  def transaction(self):
    return _FakeTransaction(self)


def _fake_transactional(fn):
  def wrapper(tx, *args, **kwargs):
    res = fn(tx, *args, **kwargs)
    tx.commit()
    return res
  return wrapper


def _make_req(uid="user_1", token=None, data=None):
  auth_obj = types.SimpleNamespace(uid=uid, token=token or {}) if uid else None
  return types.SimpleNamespace(auth=auth_obj, data=data or {})


class ChangeMyHandleTests(unittest.TestCase):
  def test_atomic_rename_updates_both_docs_and_releases_old_and_orphaned_handles(self):
    uid = "user_1"
    fake_db = _FakeFirestore({
        f"profiles/{uid}": {"uid": uid, "username": "old_name", "isManaged": False},
        f"Users/{uid}": {"uid": uid, "username": "old_name", "email": "a@example.com"},
        "usernames/old_name": {"uid": uid, "isManaged": False},
        "shortcodes/OLD_NAME": {"type": "user", "contentId": uid, "displayCode": "old_name"},
        # Orphaned handle left over from a previous non-atomic rename
        "usernames/even_older": {"uid": uid, "isManaged": False},
        "shortcodes/EVEN_OLDER": {"type": "user", "contentId": uid, "displayCode": "even_older"},
    })

    with mock.patch.object(functions_main.firestore, "client", return_value=fake_db), \
         mock.patch.object(functions_main.firestore, "transactional", side_effect=_fake_transactional):
      res = inspect.unwrap(functions_main.change_my_handle)(
          _make_req(uid=uid, data={"newHandle": "@New_Handle"})
      )

    self.assertEqual(res["status"], "success")
    self.assertEqual(res["handle"], "new_handle")
    self.assertCountEqual(res["releasedHandles"], ["old_name", "even_older"])

    # Old handles removed
    self.assertNotIn("usernames/old_name", fake_db.docs)
    self.assertNotIn("shortcodes/OLD_NAME", fake_db.docs)
    self.assertNotIn("usernames/even_older", fake_db.docs)
    self.assertNotIn("shortcodes/EVEN_OLDER", fake_db.docs)

    # New handles and profile/Users docs updated
    self.assertEqual(fake_db.docs["usernames/new_handle"]["uid"], uid)
    self.assertEqual(fake_db.docs["shortcodes/NEW_HANDLE"]["contentId"], uid)
    self.assertEqual(fake_db.docs[f"profiles/{uid}"]["username"], "new_handle")
    self.assertEqual(fake_db.docs[f"Users/{uid}"]["username"], "new_handle")

  def test_rejects_taken_handle_and_shortcode_collision_atomically(self):
    uid = "user_1"
    fake_db = _FakeFirestore({
        f"profiles/{uid}": {"uid": uid, "username": "alice", "isManaged": False},
        f"Users/{uid}": {"uid": uid, "username": "alice"},
        "usernames/alice": {"uid": uid, "isManaged": False},
        "shortcodes/ALICE": {"type": "user", "contentId": uid},
        "usernames/bob": {"uid": "user_2", "isManaged": False},
        "shortcodes/ZINE99": {"type": "fanzine", "contentId": "fz_99"},
    })

    with mock.patch.object(functions_main.firestore, "client", return_value=fake_db), \
         mock.patch.object(functions_main.firestore, "transactional", side_effect=_fake_transactional):
      with self.assertRaises(https_fn.HttpsError) as ctx1:
        inspect.unwrap(functions_main.change_my_handle)(
            _make_req(uid=uid, data={"newHandle": "bob"})
        )
      self.assertEqual(ctx1.exception.code, https_fn.FunctionsErrorCode.ALREADY_EXISTS)

      with self.assertRaises(https_fn.HttpsError) as ctx2:
        inspect.unwrap(functions_main.change_my_handle)(
            _make_req(uid=uid, data={"newHandle": "zine99"})
        )
      self.assertEqual(ctx2.exception.code, https_fn.FunctionsErrorCode.ALREADY_EXISTS)

    # Original state completely intact
    self.assertEqual(fake_db.docs[f"profiles/{uid}"]["username"], "alice")
    self.assertIn("usernames/alice", fake_db.docs)
    self.assertIn("shortcodes/ALICE", fake_db.docs)

  def test_rejects_reserved_and_invalid_handles(self):
    for bad in ("admin", "login", "bqopd", "ab", "_alice", "alice_", "bad!handle", ""):
      with self.subTest(bad=bad):
        with self.assertRaises(https_fn.HttpsError) as ctx:
          inspect.unwrap(functions_main.change_my_handle)(
              _make_req(uid="user_1", data={"newHandle": bad})
          )
        self.assertEqual(ctx.exception.code, https_fn.FunctionsErrorCode.INVALID_ARGUMENT)

  def test_managed_profile_rename_requires_manager_or_admin(self):
    fake_db = _FakeFirestore({
        "profiles/managed_1": {
            "uid": "managed_1",
            "username": "old_est",
            "isManaged": True,
            "managers": ["mgr_1"],
        },
        "usernames/old_est": {"uid": "managed_1", "isManaged": True},
        "shortcodes/OLD_EST": {"type": "user", "contentId": "managed_1"},
    })

    with mock.patch.object(functions_main.firestore, "client", return_value=fake_db), \
         mock.patch.object(functions_main.firestore, "transactional", side_effect=_fake_transactional):
      # Stranger rejected
      with self.assertRaises(https_fn.HttpsError) as ctx:
        inspect.unwrap(functions_main.change_my_handle)(
            _make_req(uid="stranger", data={"newHandle": "new_est", "targetUid": "managed_1"})
        )
      self.assertEqual(ctx.exception.code, https_fn.FunctionsErrorCode.PERMISSION_DENIED)

      # Assigned manager succeeds
      res = inspect.unwrap(functions_main.change_my_handle)(
          _make_req(uid="mgr_1", data={"newHandle": "new_est", "targetUid": "managed_1"})
      )
      self.assertEqual(res["status"], "success")
      self.assertEqual(fake_db.docs["profiles/managed_1"]["username"], "new_est")
      self.assertNotIn("usernames/old_est", fake_db.docs)
      self.assertEqual(fake_db.docs["usernames/new_est"]["isManaged"], True)


if __name__ == "__main__":
  unittest.main()
