"""Unit tests for Pre-Launch v2 Step 5: input bounds, rate limits, and queued comment filtering."""

import inspect
import os
import types
import unittest
from unittest import mock

from firebase_functions import https_fn

import main as functions_main


class _FakeSnap:
  def __init__(self, doc_id, data=None):
    self.id = doc_id
    self._data = data
    self.exists = data is not None

  def to_dict(self):
    return dict(self._data) if self._data is not None else None


class _FakeDocRef:
  def __init__(self, store, path):
    self._store = store
    self.path = path
    self.id = path.split("/")[-1]

  def get(self, transaction=None):
    return _FakeSnap(self.id, self._store.docs.get(self.path))

  def collection(self, name):
    return _FakeCollection(self._store, f"{self.path}/{name}")


class _FakeCollection:
  def __init__(self, store, prefix, filters=None):
    self._store = store
    self._prefix = prefix
    self._filters = list(filters or [])

  def document(self, doc_id):
    return _FakeDocRef(self._store, f"{self._prefix}/{doc_id}")

  def where(self, filter=None, **_kwargs):
    return _FakeCollection(self._store, self._prefix, [*self._filters, filter])

  def limit(self, _n):
    return self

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
        # Support nested field paths like geo.geohash_3
        val = data
        for seg in f.field_path.split("."):
          if isinstance(val, dict):
            val = val.get(seg)
          else:
            val = None
            break
        if f.op_string == "==" and val != f.value:
          ok = False
        elif f.op_string == "in" and val not in (f.value or []):
          ok = False
      if ok:
        matched.append(_FakeSnap(rest, data))
    return matched


class _FakeTransaction:
  def __init__(self, store):
    self._store = store
    self._ops = []

  def set(self, ref, data, merge=False):
    self._ops.append((ref.path, dict(data), merge))

  def commit(self):
    for path, data, merge in self._ops:
      if merge and path in self._store.docs:
        merged = dict(self._store.docs[path])
        merged.update(data)
        self._store.docs[path] = merged
      else:
        self._store.docs[path] = dict(data)


class _FakeFirestore:
  def __init__(self, docs=None):
    self.docs = {k: dict(v) for k, v in (docs or {}).items()}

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
  resolved_token = {"email_verified": True}
  if token:
    resolved_token.update(token)
  return types.SimpleNamespace(
      auth=types.SimpleNamespace(uid=uid, token=resolved_token),
      data=data or {},
  )


class Step5LimitsTests(unittest.TestCase):
  def test_geocode_address_rejects_overlong_input(self):
    with self.assertRaises(https_fn.HttpsError) as ctx:
      inspect.unwrap(functions_main.geocode_address)(
          _make_req(data={"address": "A" * 301})
      )
    self.assertEqual(ctx.exception.code, https_fn.FunctionsErrorCode.INVALID_ARGUMENT)

  def test_compile_publisher_folio_rejects_over_64_pages_and_250kb_text(self):
    fn = inspect.unwrap(functions_main.compile_publisher_folio)

    with self.assertRaises(https_fn.HttpsError) as ctx1:
      fn(_make_req(data={
          "fanzineId": "fz_1",
          "displayList": {"pages": [{} for _ in range(65)]},
      }))
    self.assertEqual(ctx1.exception.code, https_fn.FunctionsErrorCode.INVALID_ARGUMENT)

    with self.assertRaises(https_fn.HttpsError) as ctx2:
      fn(_make_req(data={
          "fanzineId": "fz_1",
          "fullText": "x" * (250 * 1024 + 1),
      }))
    self.assertEqual(ctx2.exception.code, https_fn.FunctionsErrorCode.INVALID_ARGUMENT)

  def test_compile_publisher_page_rejects_oversized_text(self):
    fn = inspect.unwrap(functions_main.compile_publisher_page)
    with self.assertRaises(https_fn.HttpsError) as ctx:
      fn(_make_req(data={
          "fanzineId": "fz_1",
          "imageId": "img_1",
          "text": "x" * (250 * 1024 + 1),
      }))
    self.assertEqual(ctx.exception.code, https_fn.FunctionsErrorCode.INVALID_ARGUMENT)

  def test_rate_limit_sliding_window_blocks_excess_and_expires_old(self):
    db = _FakeFirestore()
    with mock.patch.object(functions_main.firestore, "transactional", side_effect=_fake_transactional), \
         mock.patch.object(functions_main.time, "time", side_effect=[100.0, 101.0, 102.0, 103.0, 200.0]):
      for _ in range(3):
        functions_main._enforce_rate_limit(
            "u1", {}, "test_op", max_requests=3, window_seconds=60, db=db
        )
      with self.assertRaises(https_fn.HttpsError) as ctx:
        functions_main._enforce_rate_limit(
            "u1", {}, "test_op", max_requests=3, window_seconds=60, db=db
        )
      self.assertEqual(ctx.exception.code, https_fn.FunctionsErrorCode.RESOURCE_EXHAUSTED)

      # After 60s window passes (t=200.0), old entries prune and request succeeds again
      functions_main._enforce_rate_limit(
          "u1", {}, "test_op", max_requests=3, window_seconds=60, db=db
      )

  def test_query_nearest_letters_excludes_queued_comments(self):
    center_lat, center_lng = 43.8396, -91.2436
    gh = functions_main.encode_geohash(center_lat, center_lng, 6)
    db = _FakeFirestore({
        "artifacts/bqopd/public/data/comments/c_printed": {
            "sourceType": "letter_column",
            "printStatus": "printed",
            "text": "Printed letter",
            "geo": {"lat": center_lat, "lng": center_lng, "geohash_3": gh[:3], "geohash_2": gh[:2]},
        },
        "artifacts/bqopd/public/data/comments/c_queued": {
            "sourceType": "letter_column",
            "printStatus": "queued",
            "text": "Queued secret letter",
            "geo": {"lat": center_lat, "lng": center_lng, "geohash_3": gh[:3], "geohash_2": gh[:2]},
        },
    })
    with mock.patch.object(functions_main.firestore, "client", return_value=db), \
         mock.patch.object(functions_main, "_enforce_rate_limit"):
      res = inspect.unwrap(functions_main.query_nearest_letters)(
          _make_req(data={"lat": center_lat, "lng": center_lng, "limit": 20})
      )
    self.assertEqual(res["count"], 1)
    self.assertEqual(res["letters"][0]["_id"], "c_printed")

  def test_nominatim_not_called_when_maps_key_configured(self):
    db = _FakeFirestore()
    with mock.patch.dict(os.environ, {}, clear=False), \
         mock.patch.object(functions_main.urllib.request, "urlopen") as mock_url:
      # Google returns ZERO_RESULTS -> Nominatim should NOT be called
      fake_resp = mock.MagicMock()
      fake_resp.__enter__.return_value.read.return_value = b'{"status":"ZERO_RESULTS","results":[]}'
      mock_url.return_value = fake_resp
      res = functions_main.resolve_or_cache_geocode(
          "Nowhereville, XX", db=db, api_key="TEST_KEY"
      )
      self.assertIsNone(res)
      self.assertEqual(mock_url.call_count, 1)
      self.assertIn("maps.googleapis.com", mock_url.call_args[0][0].full_url)


if __name__ == "__main__":
  unittest.main()
