"""Unit tests for Step 16A: `delete_my_account` Cloud Function."""

import inspect
import time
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

  def get(self):
    return _FakeSnap(self.id, self._store.docs.get(self.path), ref=self)

  def set(self, data, merge=False):
    if merge and self.path in self._store.docs:
      merged = dict(self._store.docs[self.path])
      merged.update(data)
      self._store.docs[self.path] = merged
    else:
      self._store.docs[self.path] = dict(data)

  def update(self, updates):
    curr = dict(self._store.docs.get(self.path, {}))
    for k, v in updates.items():
      if v is functions_main.firestore.DELETE_FIELD:
        curr.pop(k, None)
      elif type(v).__name__ == "ArrayRemove":
        existing = list(curr.get(k, []))
        curr[k] = [item for item in existing if item not in v.values]
      else:
        curr[k] = v
    self._store.docs[self.path] = curr

  def delete(self):
    self._store.docs.pop(self.path, None)

  def collection(self, name):
    return _FakeCollection(self._store, f"{self.path}/{name}")

  def collections(self):
    prefix = f"{self.path}/"
    subcol_names = set()
    for p in self._store.docs:
      if p.startswith(prefix):
        rest = p[len(prefix) :]
        if "/" in rest:
          subcol_names.add(rest.split("/", 1)[0])
    return [_FakeCollection(self._store, f"{self.path}/{n}") for n in sorted(subcol_names)]


class _FakeCollection:
  def __init__(self, store, prefix, filters=None):
    self._store = store
    self._prefix = prefix
    self._filters = list(filters or [])

  def document(self, doc_id):
    return _FakeDocRef(self._store, f"{self._prefix}/{doc_id}")

  def add(self, data):
    doc_id = f"auto_{len(self._store.docs) + 1}"
    self._store.docs[f"{self._prefix}/{doc_id}"] = dict(data)
    return (None, self.document(doc_id))

  def where(self, filter=None, **_kwargs):
    return _FakeCollection(
        self._store,
        self._prefix,
        filters=[*self._filters, filter],
    )

  def list_documents(self):
    prefix = f"{self._prefix}/"
    child_ids = set()
    for p in list(self._store.docs):
      if p.startswith(prefix):
        rest = p[len(prefix) :]
        if rest:
          child_ids.add(rest.split("/", 1)[0])
    return [_FakeDocRef(self._store, f"{self._prefix}/{cid}") for cid in sorted(child_ids)]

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
        val = data.get(f.field_path)
        if f.op_string == "==" and val != f.value:
          ok = False
        elif f.op_string == "array_contains" and (
            not isinstance(val, list) or f.value not in val
        ):
          ok = False
      if ok:
        matched.append(_FakeSnap(rest, data, ref=_FakeDocRef(self._store, p)))
    return matched


class _FakeBatch:
  def commit(self):
    return None


class _FakeFirestore:
  def __init__(self, initial_docs):
    self.docs = {k: dict(v) for k, v in initial_docs.items()}

  def collection(self, name):
    return _FakeCollection(self, name)

  def batch(self):
    return _FakeBatch()


class _FakeBlob:
  def __init__(self, name, deleted_list):
    self.name = name
    self._deleted_list = deleted_list

  def delete(self):
    self._deleted_list.append(self.name)


class _FakeBucket:
  def __init__(self, name, blob_names):
    self.name = name
    self._blob_names = list(blob_names)
    self.deleted = []

  def list_blobs(self, prefix=""):
    return [
        _FakeBlob(b, self.deleted)
        for b in self._blob_names
        if b.startswith(prefix)
    ]


class DeleteMyAccountTests(unittest.TestCase):
  def test_rejects_unauthenticated_and_stale_auth_time(self):
    fn = inspect.unwrap(functions_main.delete_my_account)

    with self.assertRaises(https_fn.HttpsError) as ctx1:
      fn(types.SimpleNamespace(auth=None, data={}))
    self.assertEqual(ctx1.exception.code, https_fn.FunctionsErrorCode.UNAUTHENTICATED)

    stale_req = types.SimpleNamespace(
        auth=types.SimpleNamespace(
            uid="u1",
            token={"auth_time": time.time() - 3600},
        ),
        data={},
    )
    with self.assertRaises(https_fn.HttpsError) as ctx2:
      fn(stale_req)
    self.assertEqual(ctx2.exception.code, https_fn.FunctionsErrorCode.FAILED_PRECONDITION)

  def test_deletes_pii_handles_drafts_and_preserves_community_live_assets(self):
    uid = "user_del_1"
    community_url = (
        "https://firebasestorage.googleapis.com/v0/b/bqopd-9ce06.appspot.com/o/"
        "uploads%2Fuser_del_1%2Ffolio_assets%2Ffz_live%2Fimg_live%2Foriginal.webp?alt=media"
    )
    db = _FakeFirestore({
        f"Users/{uid}": {
            "uid": uid,
            "email": "secret@example.com",
            "username": "alice",
            "street1": "123 Secret Ln",
        },
        f"Users/{uid}/activity/likes/images/img_1": {"liked": True},
        f"profiles/{uid}": {
            "uid": uid,
            "username": "alice",
            "followerCount": 1,
            "followingCount": 1,
        },
        f"profiles/{uid}/following/user_b": {"followedAt": 1},
        f"profiles/{uid}/followers/user_c": {"followerAt": 1},
        "profiles/user_b": {"uid": "user_b", "followerCount": 4},
        "profiles/user_b/followers/user_del_1": {"followerAt": 1},
        "profiles/user_c": {"uid": "user_c", "followingCount": 2},
        "profiles/user_c/following/user_del_1": {"followedAt": 1},
        "profiles/managed_orphan": {
            "uid": "managed_orphan",
            "username": "alice_press",
            "isManaged": True,
            "createdFromBusiness": True,
            "businessOwnerUid": uid,
            "managers": [uid],
        },
        "usernames/alice_press": {"uid": "managed_orphan", "isManaged": True},
        "shortcodes/ALICE_PRESS": {"type": "user", "contentId": "managed_orphan"},
        "profiles/managed_orphan/followers/user_c": {"followerAt": 1},
        "profiles/user_c/following/managed_orphan": {"followedAt": 1},
        "profiles/managed_shared": {
            "uid": "managed_shared",
            "username": "shared_zine",
            "isManaged": True,
            "createdFromBusiness": True,
            "businessOwnerUid": uid,
            "managers": [uid, "co_manager_1"],
        },
        "usernames/shared_zine": {"uid": "managed_shared", "isManaged": True},
        "usernames/alice": {"uid": uid},
        "shortcodes/ALICE": {"type": "user", "contentId": uid},
        f"roles/{uid}": {"curator": True},
        "fanzines/fz_draft": {
            "ownerId": uid,
            "isLive": False,
            "shortCode": "DRAFT11",
        },
        "fanzines/fz_draft/pages/p1": {"pageNumber": 1},
        "shortcodes/DRAFT11": {"type": "fanzine", "contentId": "fz_draft"},
        "fanzines/fz_live": {
            "ownerId": "other_owner",
            "editorId": uid,
            "isLive": True,
            "editors": [uid, "other_owner"],
        },
        "images/img_draft": {
            "uploaderId": uid,
            "uid": uid,
            "status": "draft",
            "shortCode": "IMGDRFT",
        },
        "shortcodes/IMGDRFT": {"type": "image", "contentId": "img_draft"},
        "images/img_live": {
            "uploaderId": uid,
            "uid": uid,
            "status": "published",
            "usedInFanzines": ["fz_live"],
            "fileUrl": community_url,
            "creators": [{"uid": uid, "name": "Alice", "role": "Artist"}],
        },
        "artifacts/bqopd/public/data/comments/c_user": {
            "authorUid": uid,
            "userId": uid,
            "displayName": "Alice Secret",
            "username": "alice",
            "location": "123 Secret Ln, Madison, WI",
            "city": "Madison",
            "state": "WI",
            "geo": {"lat": 43.07, "lng": -89.4},
            "text": "Hello!",
        },
        "artifacts/bqopd/public/data/comments/c_letter": {
            "sourceType": "letter_column",
            "authorUid": uid,
            "userId": "managed_historical_1",
            "displayName": "Historical Author",
            "location": "La Crosse, WI",
            "geo": {"lat": 43.8, "lng": -91.2},
            "text": "Archival letter",
        },
        "artifacts/bqopd/public/data/game_characters/char_1": {
            "ownerId": uid,
            "name": "AliceRunner",
        },
        "artifacts/bqopd/public/data/game_characters/char_other": {
            "ownerId": "other_user",
            "name": "OtherRunner",
        },
    })
    bucket = _FakeBucket(
        "bqopd-9ce06.appspot.com",
        [
            f"uploads/{uid}/folio_assets/fz_live/img_live/original.webp",
            f"uploads/{uid}/draft_upload.jpg",
            "fanzines/fz_draft/cover/cover.webp",
            "fanzines/fz_live/cover/cover.webp",
        ],
    )

    req = types.SimpleNamespace(
        auth=types.SimpleNamespace(
            uid=uid,
            token={"auth_time": time.time() - 30},
        ),
        data={},
    )

    with mock.patch.object(functions_main.firestore, "client", return_value=db), \
         mock.patch.object(functions_main.storage, "bucket", return_value=bucket), \
         mock.patch.object(functions_main.auth, "delete_user") as mock_del_user:
      res = inspect.unwrap(functions_main.delete_my_account)(req)

    self.assertEqual(res["status"], "success")
    mock_del_user.assert_called_once_with(uid)

    # PII & user docs removed
    self.assertNotIn(f"Users/{uid}", db.docs)
    self.assertNotIn(f"Users/{uid}/activity/likes/images/img_1", db.docs)
    self.assertNotIn(f"profiles/{uid}", db.docs)
    self.assertNotIn("usernames/alice", db.docs)
    self.assertNotIn("shortcodes/ALICE", db.docs)
    self.assertNotIn(f"roles/{uid}", db.docs)
    self.assertNotIn("fanzines/fz_draft", db.docs)
    self.assertNotIn("fanzines/fz_draft/pages/p1", db.docs)
    self.assertNotIn("shortcodes/DRAFT11", db.docs)
    self.assertNotIn("images/img_draft", db.docs)
    self.assertNotIn("shortcodes/IMGDRFT", db.docs)

    # Non-owned live fanzine editorId cleared
    self.assertEqual(db.docs["fanzines/fz_live"]["editorId"], "")
    self.assertNotIn(uid, db.docs["fanzines/fz_live"]["editors"])

    # Follow graph decremented safely (both personal and orphaned managed profile edges)
    self.assertEqual(db.docs["profiles/user_b"]["followerCount"], 3)
    self.assertNotIn(f"profiles/user_b/followers/{uid}", db.docs)
    self.assertEqual(db.docs["profiles/user_c"]["followingCount"], 0)
    self.assertNotIn(f"profiles/user_c/following/{uid}", db.docs)
    self.assertNotIn("profiles/user_c/following/managed_orphan", db.docs)

    # Orphaned managed business profile & its handle/shortcode deleted
    self.assertNotIn("profiles/managed_orphan", db.docs)
    self.assertNotIn("usernames/alice_press", db.docs)
    self.assertNotIn("shortcodes/ALICE_PRESS", db.docs)
    self.assertNotIn("profiles/managed_orphan/followers/user_c", db.docs)

    # Shared managed profile stays alive with uid removed and businessOwnerUid cleared
    self.assertIn("profiles/managed_shared", db.docs)
    self.assertEqual(db.docs["profiles/managed_shared"]["managers"], ["co_manager_1"])
    self.assertEqual(db.docs["profiles/managed_shared"]["businessOwnerUid"], "")
    self.assertIn("usernames/shared_zine", db.docs)

    # Community live image anonymized & its blob preserved; draft blobs (uploads + draft fanzine) deleted
    self.assertEqual(db.docs["images/img_live"]["uploaderId"], "deleted_user")
    self.assertTrue(db.docs["images/img_live"]["uploaderDeleted"])
    self.assertEqual(db.docs["images/img_live"]["creators"][0]["name"], "Deleted User")
    self.assertCountEqual(
        bucket.deleted,
        [
            f"uploads/{uid}/draft_upload.jpg",
            "fanzines/fz_draft/cover/cover.webp",
        ],
    )

    # User-authored comment PII anonymized & geo stripped; archival letter writer preserved
    c_user = db.docs["artifacts/bqopd/public/data/comments/c_user"]
    self.assertEqual(c_user["authorUid"], "deleted_user")
    self.assertEqual(c_user["userId"], "deleted_user")
    self.assertEqual(c_user["displayName"], "Deleted User")
    self.assertEqual(c_user["username"], "deleted_user")
    self.assertEqual(c_user["location"], "")
    self.assertEqual(c_user["city"], "")
    self.assertEqual(c_user["state"], "")
    self.assertNotIn("geo", c_user)

    c_letter = db.docs["artifacts/bqopd/public/data/comments/c_letter"]
    self.assertEqual(c_letter["authorUid"], "deleted_user")
    self.assertEqual(c_letter["userId"], "managed_historical_1")
    self.assertEqual(c_letter["displayName"], "Historical Author")
    self.assertIn("geo", c_letter)

    # Game characters owned by uid deleted; others untouched
    self.assertNotIn("artifacts/bqopd/public/data/game_characters/char_1", db.docs)
    self.assertIn("artifacts/bqopd/public/data/game_characters/char_other", db.docs)

    # Audit log contains zero PII
    audit_entries = [v for k, v in db.docs.items() if k.startswith("audit_log/")]
    self.assertEqual(len(audit_entries), 1)
    audit_str = str(audit_entries[0])
    self.assertNotIn("secret@example.com", audit_str)
    self.assertNotIn("alice", audit_str)
    self.assertNotIn(uid, audit_str)


if __name__ == "__main__":
  unittest.main()
