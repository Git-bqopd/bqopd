"""Unit tests for Phase 2: Comment markup HTML sanitization & server-side print stamping."""

import inspect
import types
import unittest
from unittest import mock

from firebase_functions import https_fn
import main as functions_main


class FakeDocRef:
  def __init__(self, doc_id: str, store: dict, collection_key: str):
    self.id = doc_id
    self._store = store
    self._col = collection_key

  def get(self):
    key = (self._col, self.id)
    if key in self._store:
      data = dict(self._store[key])
      return types.SimpleNamespace(exists=True, id=self.id, to_dict=lambda: dict(data))
    return types.SimpleNamespace(exists=False, id=self.id, to_dict=lambda: {})

  def set(self, payload: dict, merge: bool = False):
    key = (self._col, self.id)
    if merge and key in self._store:
      merged = dict(self._store[key])
      merged.update(payload)
      self._store[key] = merged
    else:
      self._store[key] = dict(payload)


class FakeCollection:
  def __init__(self, store: dict, collection_key: str):
    self._store = store
    self._col = collection_key

  def document(self, doc_id: str):
    if self._col == "fanzines":
      return FakeFanzineDocRef(doc_id, self._store, self._col)
    if self._col == "artifacts":
      return FakeArtifactDocRef(self._store)
    return FakeDocRef(doc_id, self._store, self._col)

  def stream(self):
    snaps = []
    for (col_key, doc_id), data in list(self._store.items()):
      if col_key == self._col:
        d = dict(data)
        snaps.append(
            types.SimpleNamespace(exists=True, id=doc_id, to_dict=lambda d=d: dict(d))
        )
    return snaps


class FakeFanzineDocRef(FakeDocRef):
  def collection(self, sub_name: str):
    return FakeCollection(self._store, f"fanzines/{self.id}/{sub_name}")


class FakeArtifactDocRef:
  def __init__(self, store: dict):
    self._store = store

  def collection(self, name: str):
    if name == "public":
      return FakePublicCol(self._store)
    return FakeCollection(self._store, name)


class FakePublicCol:
  def __init__(self, store: dict):
    self._store = store

  def document(self, doc_id: str):
    if doc_id == "data":
      return FakeDataDocRef(self._store)
    return FakeDocRef(doc_id, self._store, "public")


class FakeDataDocRef:
  def __init__(self, store: dict):
    self._store = store

  def collection(self, name: str):
    return FakeCollection(self._store, f"comments" if name == "comments" else name)


class FakeFirestore:
  def __init__(self, initial_docs=None):
    self.store = initial_docs if initial_docs is not None else {}

  def collection(self, name: str):
    return FakeCollection(self.store, name)


def _make_req(uid=None, token=None, data=None):
  auth_obj = None
  if uid is not None:
    resolved_token = {"email_verified": True}
    if token:
      resolved_token.update(token)
    auth_obj = types.SimpleNamespace(uid=uid, token=resolved_token)
  return types.SimpleNamespace(auth=auth_obj, data=data or {})


class Phase2CommentMarkupTests(unittest.TestCase):
  def test_sanitize_reader_html_preserves_article_and_valid_comment_attrs(self):
    raw = (
        '<article class="reader-comment-block reader-reply-block" '
        'data-comment-id="cmt_neil_91" data-reply-to="cmt_root_1" '
        'onclick="alert(1)">'
        '<p>Hello</p>'
        '</article>'
        '<article data-comment-id="../bad" data-reply-to="bad space">x</article>'
    )
    clean = functions_main.sanitize_reader_html(raw)
    self.assertIn('<article class="reader-comment-block reader-reply-block" data-comment-id="cmt_neil_91" data-reply-to="cmt_root_1">', clean)
    self.assertNotIn("onclick", clean)
    self.assertNotIn("../bad", clean)
    self.assertNotIn("bad space", clean)

  def test_extract_referenced_comment_ids_deduplicates_and_filters(self):
    raw_text = (
        "{{COMMENT: cmt_1}}\nHello\n{{/COMMENT}}\n"
        "{{REPLY: cmt_2 | to=cmt_1}}\nReply\n{{/REPLY}}\n"
        "{{COMMENT: ../evil}}\nBad\n{{/COMMENT}}"
    )
    ids = functions_main._extract_referenced_comment_ids(
        ["cmt_0", "cmt_1", "../bad"],
        raw_text=raw_text,
    )
    self.assertEqual(ids, ["cmt_0", "cmt_1", "cmt_2"])

  def test_compile_publisher_page_stamps_genesis_and_reprint_on_published_fanzine(self):
    store = {
        ("fanzines", "fz_sandman_29"): {
            "ownerId": "user_1",
            "title": "The Sandman #29",
            "shortCode": "9MPbqopd",
            "publishedDate": "1991-08",
            "isLive": True,
        },
        ("fanzines", "fz_radius_mn"): {
            "ownerId": "user_1",
            "title": "Letters near Minneapolis, MN",
            "shortCode": "91bqopd0",
            "publishedDate": "2026-04",
            "isLive": True,
        },
        ("comments", "cmt_queued"): {
            "authorUid": "user_2",
            "text": "Dear Sandfolk...",
            "printStatus": "queued",
        },
    }
    fake_db = FakeFirestore(store)

    with mock.patch.object(functions_main.firestore, "client", return_value=fake_db), \
         mock.patch.object(functions_main.storage, "bucket", return_value=mock.Mock()), \
         mock.patch.object(functions_main, "_enforce_rate_limit"), \
         mock.patch.object(
             functions_main,
             "upload_three_webp_scales",
             return_value=("https://a/orig.webp", "https://a/list.webp", "https://a/grid.webp"),
         ):
      # 1. Compile genesis page in live Sandman #29
      res1 = inspect.unwrap(functions_main.compile_publisher_page)(
          _make_req(
              uid="user_1",
              data={
                  "fanzineId": "fz_sandman_29",
                  "imageId": "img_sandman_p2",
                  "pageNumber": 2,
                  "isUpdate": False,
                  "sheet": {
                      "pageNumber": 2,
                      "width": 2000,
                      "height": 3200,
                      "commands": [],
                      "extractedText": "{{COMMENT: cmt_queued}}\nDear Sandfolk...\n{{/COMMENT}}",
                      "extractedTextHtml": '<article data-comment-id="cmt_queued"><p>Dear Sandfolk...</p></article>',
                      "referencedCommentIds": ["cmt_queued"],
                      "sheetHash": "sh_1",
                  },
              },
          )
      )

      self.assertEqual(res1["referencedCommentIds"], ["cmt_queued"])
      self.assertEqual(
          store[("images", "img_sandman_p2")]["referencedCommentIds"],
          ["cmt_queued"],
      )

      cmt = store[("comments", "cmt_queued")]
      self.assertEqual(cmt["printStatus"], "printed")
      self.assertEqual(cmt["genesisImageId"], "img_sandman_p2")
      self.assertEqual(cmt["printedImageIds"], ["img_sandman_p2"])
      self.assertEqual(len(cmt["printAppearances"]), 1)
      self.assertTrue(cmt["printAppearances"][0]["isGenesis"])
      self.assertEqual(cmt["printAppearances"][0]["pageNumber"], 2)

      # 2. Reprint the same comment in live Radius Letter (must keep original genesisImageId!)
      inspect.unwrap(functions_main.compile_publisher_page)(
          _make_req(
              uid="user_1",
              data={
                  "fanzineId": "fz_radius_mn",
                  "imageId": "img_radius_p12",
                  "pageNumber": 12,
                  "isUpdate": False,
                  "sheet": {
                      "pageNumber": 12,
                      "width": 2000,
                      "height": 3200,
                      "commands": [],
                      "extractedText": "{{COMMENT: cmt_queued}}\nDear Sandfolk...\n{{/COMMENT}}",
                      "referencedCommentIds": ["cmt_queued"],
                      "sheetHash": "sh_2",
                  },
              },
          )
      )

      cmt_after = store[("comments", "cmt_queued")]
      self.assertEqual(cmt_after["genesisImageId"], "img_sandman_p2")
      self.assertEqual(
          cmt_after["printedImageIds"],
          ["img_sandman_p2", "img_radius_p12"],
      )
      self.assertEqual(len(cmt_after["printAppearances"]), 2)
      self.assertFalse(cmt_after["printAppearances"][1]["isGenesis"])
      self.assertEqual(cmt_after["printAppearances"][1]["fanzineId"], "fz_radius_mn")

  def test_compile_publisher_page_does_not_stamp_queued_comment_on_draft_fanzine(self):
    store = {
        ("fanzines", "fz_draft"): {
            "ownerId": "user_1",
            "title": "Draft Issue",
            "isLive": False,
        },
        ("comments", "cmt_queued"): {
            "authorUid": "user_2",
            "text": "Pending letter",
            "printStatus": "queued",
        },
    }
    fake_db = FakeFirestore(store)

    with mock.patch.object(functions_main.firestore, "client", return_value=fake_db), \
         mock.patch.object(functions_main.storage, "bucket", return_value=mock.Mock()), \
         mock.patch.object(functions_main, "_enforce_rate_limit"), \
         mock.patch.object(
             functions_main,
             "upload_three_webp_scales",
             return_value=("https://a/orig.webp", "https://a/list.webp", "https://a/grid.webp"),
         ):
      inspect.unwrap(functions_main.compile_publisher_page)(
          _make_req(
              uid="user_1",
              data={
                  "fanzineId": "fz_draft",
                  "imageId": "img_draft_p1",
                  "isUpdate": False,
                  "sheet": {
                      "pageNumber": 1,
                      "commands": [],
                      "extractedText": "{{COMMENT: cmt_queued}}\nPending letter\n{{/COMMENT}}",
                      "referencedCommentIds": ["cmt_queued"],
                  },
              },
          )
      )

    self.assertEqual(
        store[("images", "img_draft_p1")]["referencedCommentIds"],
        ["cmt_queued"],
    )
    self.assertEqual(store[("comments", "cmt_queued")]["printStatus"], "queued")

  def test_sync_fanzine_printed_comments_auth_and_stamping(self):
    store = {
        ("fanzines", "fz_live"): {
            "ownerId": "user_1",
            "title": "Fractilezine #7",
            "shortCode": "FRACT07",
            "isLive": True,
        },
        ("fanzines/fz_live/pages", "p1"): {
            "pageNumber": 14,
            "imageId": "img_fract_p14",
            "text": "{{COMMENT: cmt_whatever}}\nwhatever\n{{/COMMENT}}",
        },
        ("images", "img_fract_p14"): {
            "uid": "user_1",
            "text": "{{COMMENT: cmt_whatever}}\nwhatever\n{{/COMMENT}}",
        },
        ("comments", "cmt_whatever"): {
            "authorUid": "user_reader",
            "text": "whatever",
            "printStatus": "queued",
        },
    }
    fake_db = FakeFirestore(store)

    with mock.patch.object(functions_main.firestore, "client", return_value=fake_db):
      with self.assertRaises(https_fn.HttpsError) as unauth:
        inspect.unwrap(functions_main.sync_fanzine_printed_comments)(
            _make_req(uid=None, data={"fanzineId": "fz_live"})
        )
      self.assertEqual(unauth.exception.code, https_fn.FunctionsErrorCode.UNAUTHENTICATED)

      with self.assertRaises(https_fn.HttpsError) as denied:
        inspect.unwrap(functions_main.sync_fanzine_printed_comments)(
            _make_req(uid="attacker", data={"fanzineId": "fz_live"})
        )
      self.assertEqual(denied.exception.code, https_fn.FunctionsErrorCode.PERMISSION_DENIED)

      res = inspect.unwrap(functions_main.sync_fanzine_printed_comments)(
          _make_req(uid="user_1", data={"fanzineId": "fz_live"})
      )
      self.assertEqual(res["status"], "success")
      self.assertEqual(res["stampedCommentCount"], 1)
      self.assertEqual(store[("comments", "cmt_whatever")]["printStatus"], "printed")
      self.assertEqual(store[("comments", "cmt_whatever")]["genesisImageId"], "img_fract_p14")
      self.assertEqual(store[("images", "img_fract_p14")]["referencedCommentIds"], ["cmt_whatever"])


if __name__ == "__main__":
  unittest.main()
