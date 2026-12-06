"""Unit tests for Step 18: `set_user_disabled_status` moderation callable."""

import inspect
import types
import unittest
from unittest import mock

from firebase_functions import https_fn

import main as functions_main


class _FakeDocRef:
  def __init__(self, store, path):
    self._store = store
    self.path = path

  def set(self, data, merge=False):
    if merge and self.path in self._store.docs:
      merged = dict(self._store.docs[self.path])
      merged.update(data)
      self._store.docs[self.path] = merged
    else:
      self._store.docs[self.path] = dict(data)


class _FakeCollection:
  def __init__(self, store, prefix):
    self._store = store
    self._prefix = prefix

  def document(self, doc_id):
    return _FakeDocRef(self._store, f"{self._prefix}/{doc_id}")

  def add(self, data):
    doc_id = f"auto_{len(self._store.docs) + 1}"
    self._store.docs[f"{self._prefix}/{doc_id}"] = dict(data)
    return (None, self.document(doc_id))


class _FakeFirestore:
  def __init__(self):
    self.docs = {}

  def collection(self, name):
    return _FakeCollection(self, name)


class ModerationTests(unittest.TestCase):
  def test_non_staff_cannot_disable_user(self):
    fn = inspect.unwrap(functions_main.set_user_disabled_status)
    req = types.SimpleNamespace(
        auth=types.SimpleNamespace(uid="regular_u", token={}),
        data={"uid": "target_u", "disabled": True},
    )
    with self.assertRaises(https_fn.HttpsError) as ctx:
      fn(req)
    self.assertEqual(ctx.exception.code, https_fn.FunctionsErrorCode.PERMISSION_DENIED)

  def test_moderator_cannot_disable_admin_or_self(self):
    fn = inspect.unwrap(functions_main.set_user_disabled_status)
    self_req = types.SimpleNamespace(
        auth=types.SimpleNamespace(uid="mod_1", token={"moderator": True}),
        data={"uid": "mod_1", "disabled": True},
    )
    with self.assertRaises(https_fn.HttpsError) as ctx1:
      fn(self_req)
    self.assertEqual(ctx1.exception.code, https_fn.FunctionsErrorCode.FAILED_PRECONDITION)

    admin_target_req = types.SimpleNamespace(
        auth=types.SimpleNamespace(uid="mod_1", token={"moderator": True}),
        data={"uid": "admin_1", "disabled": True},
    )
    with mock.patch.object(
        functions_main.auth,
        "get_user",
        return_value=types.SimpleNamespace(custom_claims={"admin": True}),
    ):
      with self.assertRaises(https_fn.HttpsError) as ctx2:
        fn(admin_target_req)
      self.assertEqual(ctx2.exception.code, https_fn.FunctionsErrorCode.PERMISSION_DENIED)

  def test_moderator_can_ban_and_unban_regular_user_and_revokes_tokens(self):
    fn = inspect.unwrap(functions_main.set_user_disabled_status)
    fake_db = _FakeFirestore()
    req = types.SimpleNamespace(
        auth=types.SimpleNamespace(uid="mod_1", token={"moderator": True}),
        data={"uid": "spammer_1", "disabled": True, "reason": "Spam comments"},
    )
    with mock.patch.object(
        functions_main.auth,
        "get_user",
        return_value=types.SimpleNamespace(custom_claims={}),
    ), mock.patch.object(functions_main.auth, "update_user") as mock_update, \
         mock.patch.object(functions_main.auth, "revoke_refresh_tokens") as mock_revoke, \
         mock.patch.object(functions_main.firestore, "client", return_value=fake_db):
      res = fn(req)

    self.assertEqual(res, {"status": "success", "uid": "spammer_1", "disabled": True})
    mock_update.assert_called_once_with("spammer_1", disabled=True)
    mock_revoke.assert_called_once_with("spammer_1")
    self.assertTrue(fake_db.docs["roles/spammer_1"]["isBanned"])
    self.assertEqual(fake_db.docs["roles/spammer_1"]["bannedReason"], "Spam comments")

    audit_entries = [v for k, v in fake_db.docs.items() if k.startswith("audit_log/")]
    self.assertEqual(len(audit_entries), 1)
    self.assertEqual(audit_entries[0]["action"], "set_user_disabled_status")
    self.assertTrue(audit_entries[0]["disabled"])


if __name__ == "__main__":
  unittest.main()
