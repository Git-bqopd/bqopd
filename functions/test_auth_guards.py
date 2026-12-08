"""Unit tests for Cloud Function authentication and authorization guards (Step 1)."""

import inspect
import types
import unittest
from unittest import mock

from firebase_functions import https_fn
import main as functions_main


class FakeDocSnapshot:
  def __init__(self, exists: bool, data=None):
    self.exists = exists
    self._data = data or {}

  def to_dict(self):
    return dict(self._data)


class FakeFirestore:
  def __init__(self, docs=None):
    # docs: dict[(collection_name, doc_id), dict]
    self.docs = docs or {}

  def collection(self, name: str):
    db = self

    class _Col:
      def document(self, doc_id: str):
        class _Doc:
          def get(self):
            key = (name, doc_id)
            if key in db.docs:
              return FakeDocSnapshot(True, db.docs[key])
            return FakeDocSnapshot(False)

        return _Doc()

    return _Col()


def _make_req(uid=None, token=None, data=None):
  auth_obj = None
  if uid is not None:
    resolved_token = {"email_verified": True}
    if token:
      resolved_token.update(token)
    auth_obj = types.SimpleNamespace(uid=uid, token=resolved_token)
  return types.SimpleNamespace(auth=auth_obj, data=data or {})


class CloudFunctionAuthGuardsTest(unittest.TestCase):
  def test_check_server_fonts_removed(self):
    self.assertFalse(hasattr(functions_main, "check_server_fonts"))

  def test_global_app_check_enforced_and_rejects_missing_token(self):
    import flask
    from firebase_functions import options as ff_options
    self.assertTrue(ff_options._GLOBAL_OPTIONS.enforce_app_check)
    app = flask.Flask(__name__)
    with app.test_request_context(
        method="POST",
        json={"data": {"address": "New York, NY"}},
    ):
      resp = functions_main.geocode_address(flask.request)
      self.assertEqual(resp.status_code, 401)

  def test_unauthenticated_rejected_across_all_callables(self):
    callables = [
        (functions_main.geocode_address, {"address": "New York, NY"}),
        (functions_main.query_nearest_letters, {"lat": 40.7, "lng": -74.0}),
        (functions_main.fetch_static_map, {"markers": []}),
        (functions_main.compile_publisher_folio, {"fanzineId": "fz1", "fullText": "hi"}),
        (functions_main.compile_publisher_page, {"fanzineId": "fz1", "imageId": "img1"}),
        (functions_main.compile_map_cover, {"fanzineId": "fz1"}),
        (functions_main.set_user_roles, {"uid": "u2", "roles": {"curator": True}}),
    ]
    for fn, payload in callables:
      with self.subTest(callable=fn.__name__):
        with self.assertRaises(https_fn.HttpsError) as ctx:
          inspect.unwrap(fn)(_make_req(uid=None, data=payload))
        self.assertEqual(ctx.exception.code, https_fn.FunctionsErrorCode.UNAUTHENTICATED)

  def test_anonymous_caller_rejected(self):
    req = _make_req(
        uid="anon_123",
        token={"firebase": {"sign_in_provider": "anonymous"}},
        data={"address": "Boston, MA"},
    )
    with self.assertRaises(https_fn.HttpsError) as ctx:
      inspect.unwrap(functions_main.geocode_address)(req)
    self.assertEqual(ctx.exception.code, https_fn.FunctionsErrorCode.UNAUTHENTICATED)

  def test_unverified_email_rejected_on_compilers_and_maps_callables(self):
    callables = [
        (functions_main.geocode_address, {"address": "New York, NY"}),
        (functions_main.query_nearest_letters, {"lat": 40.7, "lng": -74.0}),
        (functions_main.fetch_static_map, {"markers": []}),
        (functions_main.compile_publisher_folio, {"fanzineId": "fz1", "fullText": "hi"}),
        (functions_main.compile_publisher_page, {"fanzineId": "fz1", "imageId": "img1"}),
        (functions_main.sync_fanzine_printed_comments, {"fanzineId": "fz1"}),
        (functions_main.compile_map_cover, {"fanzineId": "fz1"}),
    ]
    for fn, payload in callables:
      with self.subTest(callable=fn.__name__):
        req = _make_req(
            uid="unverified_1",
            token={"email_verified": False, "firebase": {"sign_in_provider": "password"}},
            data=payload,
        )
        with self.assertRaises(https_fn.HttpsError) as ctx:
          inspect.unwrap(fn)(req)
        self.assertEqual(ctx.exception.code, https_fn.FunctionsErrorCode.PERMISSION_DENIED)

  def test_validate_safe_id_rejects_traversal(self):
    for bad in ["", "   ", "../evil", "a/b", "a\\b", "foo..bar", None, 123]:
      with self.subTest(bad=bad):
        with self.assertRaises(https_fn.HttpsError) as ctx:
          functions_main._validate_safe_id(bad, "fanzineId")
        self.assertEqual(ctx.exception.code, https_fn.FunctionsErrorCode.INVALID_ARGUMENT)

  def test_non_staff_cannot_spoof_owner_uid(self):
    resolved = functions_main._resolve_effective_owner_uid(
        caller_uid="user_a",
        caller_token={},
        requested_owner_uid="victim_uid",
    )
    self.assertEqual(resolved, "user_a")

  def test_staff_can_specify_owner_uid(self):
    resolved = functions_main._resolve_effective_owner_uid(
        caller_uid="admin_1",
        caller_token={"admin": True},
        requested_owner_uid="managed_profile_uid",
    )
    self.assertEqual(resolved, "managed_profile_uid")

  def test_fanzine_write_access_blocks_non_owner(self):
    db = FakeFirestore({("fanzines", "fz1"): {"ownerId": "owner_1", "editors": ["ed_1"]}})
    with self.assertRaises(https_fn.HttpsError) as ctx:
      functions_main._verify_fanzine_write_access(db, "fz1", "attacker_1", {})
    self.assertEqual(ctx.exception.code, https_fn.FunctionsErrorCode.PERMISSION_DENIED)

  def test_fanzine_write_access_allows_owner_editor_staff_and_unsaved_draft(self):
    db = FakeFirestore({("fanzines", "fz1"): {"ownerId": "owner_1", "editors": ["ed_1"], "isLive": True}})
    fz_data, exists = functions_main._verify_fanzine_write_access(db, "fz1", "owner_1", {})
    self.assertTrue(exists)
    self.assertEqual(functions_main._status_from_fanzine_data(fz_data), "published")

    _, exists_ed = functions_main._verify_fanzine_write_access(db, "fz1", "ed_1", {})
    self.assertTrue(exists_ed)

    _, exists_staff = functions_main._verify_fanzine_write_access(db, "fz1", "mod_1", {"moderator": True})
    self.assertTrue(exists_staff)

    unsaved_data, unsaved_exists = functions_main._verify_fanzine_write_access(db, "brand_new_fz", "owner_1", {})
    self.assertFalse(unsaved_exists)
    self.assertEqual(functions_main._status_from_fanzine_data(unsaved_data), "draft")

  def test_image_write_access_blocks_hijack_via_fake_fanzine_id(self):
    db = FakeFirestore({
        ("images", "victim_img"): {
            "uid": "victim_1",
            "uploaderId": "victim_1",
            "folioContext": "victim_fz",
            "usedInFanzines": ["victim_fz"],
        }
    })
    with self.assertRaises(https_fn.HttpsError) as ctx:
      functions_main._verify_image_write_access(
          db,
          image_id="victim_img",
          fanzine_id="fake_unsaved_fz",
          caller_uid="attacker_1",
          caller_token={},
          fanzine_exists_and_authorized=False,
      )
    self.assertEqual(ctx.exception.code, https_fn.FunctionsErrorCode.PERMISSION_DENIED)

  def test_image_write_access_allows_coeditor_of_linked_fanzine(self):
    db = FakeFirestore({
        ("images", "shared_img"): {
            "uid": "owner_1",
            "folioContext": "fz1",
            "usedInFanzines": ["fz1"],
        }
    })
    exists = functions_main._verify_image_write_access(
        db,
        image_id="shared_img",
        fanzine_id="fz1",
        caller_uid="ed_1",
        caller_token={},
        fanzine_exists_and_authorized=True,
    )
    self.assertTrue(exists)

  def test_compile_publisher_page_denies_unauthorized_fanzine_before_upload(self):
    db = FakeFirestore({("fanzines", "fz1"): {"ownerId": "victim_1"}})
    with mock.patch.object(functions_main.firestore, "client", return_value=db), \
         mock.patch.object(functions_main.storage, "bucket") as mock_bucket:
      with self.assertRaises(https_fn.HttpsError) as ctx:
        inspect.unwrap(functions_main.compile_publisher_page)(
            _make_req(
                uid="attacker_1",
                data={"fanzineId": "fz1", "imageId": "img1", "text": "pwned"},
            )
        )
      self.assertEqual(ctx.exception.code, https_fn.FunctionsErrorCode.PERMISSION_DENIED)
      mock_bucket.assert_called_once()


if __name__ == "__main__":
  unittest.main()
