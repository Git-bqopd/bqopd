"""Unit tests for Step 2: MAPS_API_KEY redaction/no-leak and SSRF/size hardening."""

import inspect
from io import BytesIO
import socket
import types
import unittest
from unittest import mock

from PIL import Image
import main as functions_main


def _make_req(uid="user_1", token=None, data=None):
  resolved_token = {"email_verified": True}
  if token:
    resolved_token.update(token)
  auth_obj = types.SimpleNamespace(uid=uid, token=resolved_token)
  return types.SimpleNamespace(auth=auth_obj, data=data or {})


class FakeResponse:
  def __init__(self, payload: bytes, headers=None):
    self._payload = payload
    self.headers = headers or {}

  def read(self, amt=-1):
    if amt is None or amt < 0:
      return self._payload
    return self._payload[:amt]

  def __enter__(self):
    return self

  def __exit__(self, exc_type, exc, tb):
    return False


class Step2SecurityTest(unittest.TestCase):
  def test_redact_secrets_strips_key_param(self):
    raw = "HTTP Error 403: https://maps.googleapis.com/maps/api/staticmap?size=400x640&key=AIzaSUPERSECRET123&scale=2"
    redacted = functions_main._redact_secrets(raw)
    self.assertNotIn("AIzaSUPERSECRET123", redacted)
    self.assertIn("key=REDACTED", redacted)

  def test_fetch_static_map_never_leaks_api_key_or_fallback_url_on_error(self):
    secret_key = "SUPER_SECRET_MAPS_KEY_999"
    with mock.patch.object(functions_main, "get_maps_api_key", return_value=secret_key), \
         mock.patch.object(functions_main, "_enforce_rate_limit"), \
         mock.patch.object(
             functions_main.urllib.request,
             "urlopen",
             side_effect=RuntimeError(f"boom https://maps.googleapis.com/maps/api/staticmap?key={secret_key}"),
         ):
      res = inspect.unwrap(functions_main.fetch_static_map)(
          _make_req(data={"markers": [{"lat": 40.7, "lng": -74.0}], "apiKey": "attacker_override"})
      )
      self.assertEqual(res["status"], "error")
      self.assertNotIn("fallback_url", res)
      self.assertNotIn(secret_key, str(res))
      self.assertNotIn("attacker_override", str(res))

  def test_fetch_static_map_ignores_client_api_key_override_and_sanitizes_markers(self):
    captured_urls = []
    png_buf = BytesIO()
    Image.new("RGB", (4, 4), color=(10, 20, 30)).save(png_buf, format="PNG")
    png_bytes = png_buf.getvalue()

    def _fake_urlopen(req_obj, timeout=12):
      captured_urls.append(req_obj.full_url)
      return FakeResponse(png_bytes)

    with mock.patch.object(functions_main, "get_maps_api_key", return_value="SERVER_KEY_ONLY"), \
         mock.patch.object(functions_main, "_enforce_rate_limit"), \
         mock.patch.object(functions_main.urllib.request, "urlopen", side_effect=_fake_urlopen):
      res = inspect.unwrap(functions_main.fetch_static_map)(
          _make_req(
              data={
                  "apiKey": "CLIENT_OVERRIDE_ATTEMPT",
                  "api_key": "CLIENT_OVERRIDE_ATTEMPT_2",
                  "markers": [
                      {"lat": "40.7&key=INJECTED", "lng": -74.0},
                      {"lat": 40.7128, "lng": -74.006, "isCenter": True},
                  ],
              }
          )
      )
      self.assertEqual(res["status"], "success")
      self.assertEqual(len(captured_urls), 1)
      self.assertIn("key=SERVER_KEY_ONLY", captured_urls[0])
      self.assertNotIn("CLIENT_OVERRIDE", captured_urls[0])
      self.assertNotIn("INJECTED", captured_urls[0])

  def test_ssrf_blocks_metadata_private_http_and_unlisted_hosts(self):
    blocked_urls = [
        "http://169.254.169.254/computeMetadata/v1/",
        "https://169.254.169.254/computeMetadata/v1/",
        "http://firebasestorage.googleapis.com/v0/b/bqopd-9ce06.appspot.com/o/a.webp",
        "https://evil.example.com/image.png",
        "https://maps.googleapis.com/maps/api/staticmap?size=100x100",  # blocked unless allow_maps=True
        "https://user:pass@firebasestorage.googleapis.com/v0/b/x/o/a.png",
        "https://firebasestorage.googleapis.com:8443/v0/b/x/o/a.png",
        "file:///etc/passwd",
    ]
    for bad_url in blocked_urls:
      with self.subTest(url=bad_url):
        with self.assertRaises(ValueError):
          functions_main._validate_remote_image_url(bad_url)

  def test_ssrf_blocks_allowlisted_host_resolving_to_private_ip(self):
    private_dns = [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("127.0.0.1", 443))]
    with mock.patch.object(functions_main.socket, "getaddrinfo", return_value=private_dns):
      with self.assertRaises(ValueError):
        functions_main._validate_remote_image_url(
            "https://firebasestorage.googleapis.com/v0/b/bqopd-9ce06.appspot.com/o/a.webp"
        )

  def test_ssrf_allows_storage_and_maps_when_explicitly_enabled(self):
    public_dns = [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("142.250.190.46", 443))]
    with mock.patch.object(functions_main.socket, "getaddrinfo", return_value=public_dns):
      storage_url = "https://firebasestorage.googleapis.com/v0/b/bqopd-9ce06.appspot.com/o/a.webp"
      self.assertEqual(functions_main._validate_remote_image_url(storage_url), storage_url)

      maps_url = "https://maps.googleapis.com/maps/api/staticmap?size=640x1024&scale=2"
      self.assertEqual(
          functions_main._validate_remote_image_url(maps_url, allow_maps=True),
          maps_url,
      )

  def test_download_remote_image_rejects_oversized_response(self):
    public_dns = [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("142.250.190.46", 443))]
    oversized_bytes = b"x" * 2048

    fake_opener = mock.Mock()
    fake_opener.open.return_value = FakeResponse(oversized_bytes, headers={"Content-Length": "2048"})

    with mock.patch.object(functions_main.socket, "getaddrinfo", return_value=public_dns), \
         mock.patch.object(functions_main.urllib.request, "build_opener", return_value=fake_opener):
      img = functions_main.download_remote_image(
          "https://firebasestorage.googleapis.com/v0/b/bqopd-9ce06.appspot.com/o/huge.webp",
          max_bytes=1024,
      )
      self.assertIsNone(img)

  def test_compile_map_cover_returns_error_instead_of_blank_when_map_download_fails(self):
    fake_db = mock.Mock()
    fz_doc = mock.Mock()
    fz_doc.exists = True
    fz_doc.to_dict.return_value = {"ownerId": "user_1", "isLive": False}
    img_doc = mock.Mock()
    img_doc.exists = False
    fake_db.collection.side_effect = lambda name: types.SimpleNamespace(
        document=lambda doc_id: types.SimpleNamespace(
            get=lambda: fz_doc if name == "fanzines" else img_doc
        )
    )
    req = _make_req(
        uid="user_1",
        data={
            "fanzineId": "fz_1",
            "center": {"lat": 43.8396, "lng": -91.2436, "address": "La Crosse, WI"},
            "letters": [{"lat": 43.8, "lng": -91.2}],
        },
    )
    with mock.patch.object(functions_main.firestore, "client", return_value=fake_db), \
         mock.patch.object(functions_main.storage, "bucket", return_value=mock.Mock()), \
         mock.patch.object(functions_main, "_enforce_rate_limit"), \
         mock.patch.object(functions_main, "get_maps_api_key", return_value="server-key"), \
         mock.patch.object(functions_main, "download_remote_image", return_value=None) as dl_mock, \
         mock.patch.object(functions_main, "upload_three_webp_scales") as upload_mock:
      res = inspect.unwrap(functions_main.compile_map_cover)(req)
      self.assertEqual(res["status"], "error")
      upload_mock.assert_not_called()
      called_url = dl_mock.call_args[0][0]
      self.assertIn("size=400x640&scale=2", called_url)


if __name__ == "__main__":
  unittest.main()
