"""Unit tests for Step 3: Stored XSS prevention in Cloud Functions HTML output."""

import inspect
import types
import unittest
from unittest import mock

import main as functions_main


class FakeDocRef:
  def __init__(self, exists=False, data=None):
    self.exists = exists
    self._data = data or {}
    self.saved = None

  def get(self):
    return types.SimpleNamespace(exists=self.exists, to_dict=lambda: dict(self._data))

  def set(self, payload, merge=True):
    self.saved = payload


class FakeFirestore:
  def __init__(self):
    self.images_doc = FakeDocRef(exists=False)
    self.fanzines_doc = FakeDocRef(exists=True, data={"ownerId": "user_1", "isLive": True})

  def collection(self, name: str):
    db = self

    class _Col:
      def document(self, doc_id: str):
        if name == "fanzines":
          return db.fanzines_doc
        return db.images_doc

    return _Col()


class Step3XssTests(unittest.TestCase):
  def test_sanitize_reader_html_strips_xss_and_keeps_safe_markup(self):
    raw = (
        '<div class="map-cover-text">'
        '<h1 style="font-family: \'Anton\', sans-serif; background: url(https://evil.com);">Title</h1>'
        '<script>alert(1)</script>'
        '<img src="x" onerror="alert(2)" />'
        '<a href="&#106;avascript:alert(3)">bad</a>'
        '<a href="https://bqopd.com/XYZ" target="_blank">ok</a>'
        '</div>'
    )
    clean = functions_main.sanitize_reader_html(raw)
    self.assertNotIn("<script", clean)
    self.assertNotIn("onerror", clean)
    self.assertNotIn("javascript:", clean)
    self.assertNotIn("url(", clean)
    self.assertIn("font-family:", clean)
    self.assertIn('href="https://bqopd.com/XYZ"', clean)
    self.assertIn('rel="noopener noreferrer"', clean)

  def test_compile_map_cover_escapes_title_and_address_in_cover_html(self):
    fake_db = FakeFirestore()
    req = types.SimpleNamespace(
        auth=types.SimpleNamespace(uid="user_1", token={"email_verified": True}),
        data={
            "fanzineId": "fz_1",
            "title": '<img src=x onerror="alert(1)">',
            "center": {"address": '<script>alert("xss")</script>'},
            "letters": [],
            "shortCode": "MAP123",
        },
    )

    from PIL import Image
    fake_map_img = Image.new("RGB", (800, 1280), color=(200, 210, 220))

    with mock.patch.object(functions_main.firestore, "client", return_value=fake_db), \
         mock.patch.object(functions_main.storage, "bucket", return_value=mock.Mock()), \
         mock.patch.object(functions_main, "_enforce_rate_limit"), \
         mock.patch.object(functions_main, "get_maps_api_key", return_value="test-server-key"), \
         mock.patch.object(functions_main, "download_remote_image", return_value=fake_map_img), \
         mock.patch.object(
             functions_main,
             "upload_three_webp_scales",
             return_value=("https://a", "https://b", "https://c"),
         ):
      res = inspect.unwrap(functions_main.compile_map_cover)(req)

    cover_html = res["coverPage"]["text_html"]
    self.assertNotIn("<script>alert", cover_html)
    self.assertNotIn('<img src=x onerror="alert(1)">', cover_html)
    self.assertIn("&lt;img src=x onerror=&quot;alert(1)&quot;&gt;", cover_html)
    self.assertIn("&lt;script&gt;alert(&quot;xss&quot;)&lt;/script&gt;", cover_html)


if __name__ == "__main__":
  unittest.main()
