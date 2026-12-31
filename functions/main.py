"""Cloud Functions for Firebase (Python 3.14).

Provides server-side verified address geocoding with Firestore caching,
fast spatial nearest-neighbor letter queries over pre-indexed coordinates,
Google Maps rasterization, baseline-grid multi-column typography layout
compilation with open-source Google Fonts (Arimo & Anton variable fonts),
deterministic Page Display List command execution, and direct multi-scale
WebP Storage uploads.
"""

import base64
from concurrent.futures import ThreadPoolExecutor
import hashlib
import html
from html.parser import HTMLParser
from io import BytesIO
import ipaddress
import json
import math
import os
import random
import re
import socket
import string
import time
from typing import Any, Dict, List, Optional, Tuple
import urllib.parse
import urllib.request

import firebase_admin
from firebase_admin import auth, firestore, storage
from firebase_functions import https_fn, scheduler_fn
from firebase_functions.options import set_global_options
from firebase_functions.params import SecretParam
from PIL import Image, ImageDraw, ImageFont
import qrcode

# Keep max instances controlled and enforce Firebase App Check across callables
set_global_options(max_instances=10, enforce_app_check=True)

# Secret parameter for Google Maps API key (managed via Secret Manager)
MAPS_API_KEY = SecretParam("MAPS_API_KEY")


_SECRET_KEY_RE = re.compile(r"([?&]key=)[^&\s'\"]+", re.IGNORECASE)


def _redact_secrets(text: Any) -> str:
  """Redacts API key query parameters from strings before logging or returning."""
  return _SECRET_KEY_RE.sub(r"\1REDACTED", str(text or ""))


def get_maps_api_key() -> str:
  """Resolves the Google Maps API key exclusively from SecretParam or server env."""
  try:
    if MAPS_API_KEY.value:
      return str(MAPS_API_KEY.value).strip()
  except Exception:
    pass
  return str(os.environ.get("MAPS_API_KEY", "")).strip()


# Initialize Firebase Admin SDK if not already initialized
if not firebase_admin._apps:
  firebase_admin.initialize_app()

# ---------------------------------------------------------------------------
# Layout and Baseline Grid Constants (Matching 2000x3200 / 63-Row Template)
# ---------------------------------------------------------------------------

PAGE_WIDTH = 2000
PAGE_HEIGHT = 3200
GRID_TOP = 33
ROW_HEIGHT = 49
MAX_Y = 3120
COLUMNS_X = [33, 696, 1359]
COL_WIDTH = 608
USABLE_COL_HEIGHT = 3087
STANDARD_ASPECT_RATIO = 0.625

# Cover QR Code Overlay Geometry (Bottom-Left Corner on 2000x3200 Plate)
COVER_QR_MARGIN = 48
COVER_QR_QUIET_ZONE_SIZE = 300
COVER_QR_QUIET_ZONE_PAD = 30
COVER_QR_MATRIX_SIZE = COVER_QR_QUIET_ZONE_SIZE - (COVER_QR_QUIET_ZONE_PAD * 2)

# Directory for bundled project TrueType fonts
FONTS_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fonts")

# ---------------------------------------------------------------------------
# Pure-Python Geohash Utilities (Zero external C/binary dependencies needed)
# ---------------------------------------------------------------------------

BASE32 = "0123456789bcdefghjkmnpqrstuvwxyz"
DECODE_MAP = {c: i for i, c in enumerate(BASE32)}


def encode_geohash(lat: float, lng: float, precision: int = 6) -> str:
  """Encodes (lat, lng) into a standard Base32 geohash string."""
  lat_interval = [-90.0, 90.0]
  lng_interval = [-180.0, 180.0]
  geohash: List[str] = []
  bits = [16, 8, 4, 2, 1]
  bit = 0
  ch = 0
  even = True

  while len(geohash) < precision:
    if even:
      mid = (lng_interval[0] + lng_interval[1]) / 2.0
      if lng > mid:
        ch |= bits[bit]
        lng_interval[0] = mid
      else:
        lng_interval[1] = mid
    else:
      mid = (lat_interval[0] + lat_interval[1]) / 2.0
      if lat > mid:
        ch |= bits[bit]
        lat_interval[0] = mid
      else:
        lat_interval[1] = mid
    even = not even
    if bit < 4:
      bit += 1
    else:
      geohash.append(BASE32[ch])
      bit = 0
      ch = 0
  return "".join(geohash)


def decode_geohash(geohash: str) -> Tuple[float, float, float, float]:
  """Decodes a geohash string into (lat, lng, lat_error, lng_error)."""
  lat_interval = [-90.0, 90.0]
  lng_interval = [-180.0, 180.0]
  even = True

  for c in geohash.lower():
    if c not in DECODE_MAP:
      continue
    cd = DECODE_MAP[c]
    for mask in [16, 8, 4, 2, 1]:
      if even:
        mid = (lng_interval[0] + lng_interval[1]) / 2.0
        if cd & mask:
          lng_interval[0] = mid
        else:
          lng_interval[1] = mid
      else:
        mid = (lat_interval[0] + lat_interval[1]) / 2.0
        if cd & mask:
          lat_interval[0] = mid
        else:
          lat_interval[1] = mid
      even = not even

  lat = (lat_interval[0] + lat_interval[1]) / 2.0
  lng = (lng_interval[0] + lng_interval[1]) / 2.0
  lat_err = lat_interval[1] - lat_interval[0]
  lng_err = lng_interval[1] - lng_interval[0]
  return lat, lng, lat_err, lng_err


def get_geohash_neighbors(geohash: str) -> List[str]:
  """Returns the center geohash cell plus its 8 surrounding bounding neighbors."""
  lat, lng, lat_err, lng_err = decode_geohash(geohash)
  precision = len(geohash)
  neighbors: List[str] = []

  for dlat in [-lat_err, 0.0, lat_err]:
    for dlng in [-lng_err, 0.0, lng_err]:
      n_lat = max(-90.0, min(90.0, lat + dlat))
      n_lng = lng + dlng
      if n_lng > 180.0:
        n_lng -= 360.0
      elif n_lng < -180.0:
        n_lng += 360.0
      neighbors.append(encode_geohash(n_lat, n_lng, precision))

  return list(dict.fromkeys(neighbors))


def haversine_miles(
    lat1: float, lon1: float, lat2: float, lon2: float
) -> float:
  """Calculates geodesic distance in miles using the Haversine formula."""
  p = 0.017453292519943295  # math.pi / 180
  a = (
      0.5
      - math.cos((lat2 - lat1) * p) / 2.0
      + math.cos(lat1 * p)
      * math.cos(lat2 * p)
      * (1.0 - math.cos((lon2 - lon1) * p))
      / 2.0
  )
  return 12742.0 * math.asin(math.sqrt(max(0.0, min(1.0, a)))) * 0.621371


def min_distance_to_ring_boundary_miles(
    target_lat: float, target_lng: float, geohash_prefix: str
) -> float:
  """Returns the shortest distance (in miles) from (target_lat, target_lng) to the outer edge
  of the 3x3 geohash neighbor ring around `geohash_prefix`.

  Any letter within this inscribed radius is guaranteed to reside inside the 3x3 ring.
  Because geohash cells are rectangular (narrower East-West than North-South at mid-latitudes),
  stopping before this check can drop closer East-West letters in favor of farther North-South ones.
  """
  c_lat, c_lng, lat_err, lng_err = decode_geohash(geohash_prefix)
  south_lat = max(-90.0, c_lat - 1.5 * lat_err)
  north_lat = min(90.0, c_lat + 1.5 * lat_err)
  west_lng = c_lng - 1.5 * lng_err
  east_lng = c_lng + 1.5 * lng_err

  edge_distances: List[float] = []
  if north_lat < 90.0:
    edge_distances.append(
        haversine_miles(target_lat, target_lng, north_lat, target_lng)
    )
  if south_lat > -90.0:
    edge_distances.append(
        haversine_miles(target_lat, target_lng, south_lat, target_lng)
    )

  # Wrap longitude offsets cleanly if crossing the antimeridian
  if east_lng - west_lng < 360.0:
    w_lng = west_lng + 360.0 if west_lng < -180.0 else west_lng
    e_lng = east_lng - 360.0 if east_lng > 180.0 else east_lng
    edge_distances.append(
        haversine_miles(target_lat, target_lng, target_lat, w_lng)
    )
    edge_distances.append(
        haversine_miles(target_lat, target_lng, target_lat, e_lng)
    )

  return min(edge_distances) if edge_distances else 0.0


def clean_location_string(raw: str) -> str:
  """Normalizes vintage state abbreviations (e.g. Wis. -> WI, Cal. -> CA)."""
  loc = raw.strip()
  replacements = [
      (r"\bWis\b\.?", "WI"),
      (r"\bIll\b\.?", "IL"),
      (r"\bMich\b\.?", "MI"),
      (r"\bMinn\b\.?", "MN"),
      (r"\bPenn\b\.?", "PA"),
      (r"\bN\.\s*D\b\.?", "ND"),
      (r"\bS\.\s*D\b\.?", "SD"),
      (r"\bCal\b\.?", "CA"),
      (r"\bCalif\b\.?", "CA"),
      (r"\bInd\b\.?", "IN"),
      (r"\bMo\b\.?", "MO"),
      (r"\bMass\b\.?", "MA"),
      (r"\bConn\b\.?", "CT"),
      (r"\bWash\b\.?", "WA"),
  ]
  for pat, rep in replacements:
    loc = re.sub(pat, rep, loc, flags=re.IGNORECASE)

  if "," in loc:
    parts = [p.strip() for p in loc.split(",")]
    if len(parts) >= 2:
      loc = f"{parts[-2]}, {parts[-1]}"
  return loc


def generate_shortcode() -> str:
  """Generates a standard Base36 7-character alphanumeric shortcode."""
  chars = string.ascii_uppercase + string.digits
  return "".join(random.choices(chars, k=7))


def resolve_parent_image_status(db: firestore.Client, fanzine_id: str) -> str:
  """Returns 'published' if the parent fanzine is already live (`isLive == True`), else 'draft'."""
  if not fanzine_id:
    return "draft"
  try:
    fz_doc = db.collection("fanzines").document(fanzine_id).get()
    if fz_doc.exists:
      fz_data = fz_doc.to_dict() or {}
      if fz_data.get("isLive") is True or fz_data.get("status") == "live":
        return "published"
  except Exception as e:
    print(f"[resolve_parent_image_status] Lookup warning for '{fanzine_id}': {e}")
  return "draft"


def resolve_or_cache_geocode(
    address: str,
    db: Optional[firestore.Client] = None,
    api_key: Optional[str] = None,
) -> Optional[Dict[str, Any]]:
  """Resolves coordinates using Firestore geocache, Google Maps API, and Nominatim fallback."""
  clean_loc = clean_location_string(address)
  if not clean_loc:
    return None

  if db is None:
    db = firestore.client()

  cache_key = re.sub(r"[^a-z0-9]+", "-", clean_loc.lower()).strip("-")
  if not cache_key:
    cache_key = "default"

  geocache_col = (
      db.collection("artifacts")
      .document("bqopd")
      .collection("public")
      .document("data")
      .collection("geocache")
  )

  # 1. Check Firestore cache first for sub-30ms returns
  try:
    cached_doc = geocache_col.document(cache_key).get()
    if cached_doc.exists:
      cached_data = cached_doc.to_dict() or {}
      if (
          cached_data.get("lat") is not None
          and cached_data.get("lng") is not None
      ):
        lat = float(cached_data["lat"])
        lng = float(cached_data["lng"])
        gh = cached_data.get("geohash") or encode_geohash(lat, lng, 6)
        return {
            "lat": lat,
            "lng": lng,
            "geohash": gh,
            "geohash_3": cached_data.get("geohash_3") or gh[:3],
            "geohash_2": cached_data.get("geohash_2") or gh[:2],
            "formatted": cached_data.get("formatted") or clean_loc,
            "city": cached_data.get("city") or "",
            "state": cached_data.get("state") or "",
            "country": cached_data.get("country") or "",
            "cached": True,
        }
  except Exception as e:
    print(
        f"[resolve_or_cache_geocode] Cache check exception for '{clean_loc}':"
        f" {e}"
    )

  resolved: Optional[Dict[str, Any]] = None
  active_key = (
      api_key.strip()
      if isinstance(api_key, str) and api_key.strip()
      else get_maps_api_key()
  )

  # 2. Query Google Geocoding API server-side
  if active_key:
    try:
      encoded = urllib.parse.quote(clean_loc)
      url = (
          "https://maps.googleapis.com/maps/api/geocode/json?address="
          f"{encoded}&key={active_key}"
      )
      req = urllib.request.Request(
          url,
          headers={
              "User-Agent": "bqopd-server-geocoder/1.0",
              "Accept": "application/json",
          },
      )
      with urllib.request.urlopen(req, timeout=6) as response:
        g_data = json.loads(response.read().decode("utf-8"))
        if g_data.get("status") == "OK" and g_data.get("results"):
          res0 = g_data["results"][0]
          loc = res0["geometry"]["location"]
          lat = float(loc["lat"])
          lng = float(loc["lng"])
          formatted = res0.get("formatted_address", clean_loc)

          city = ""
          state = ""
          country = ""
          for comp in res0.get("address_components", []):
            types = comp.get("types", [])
            if (
                "locality" in types
                or "sublocality" in types
                or "postal_town" in types
            ):
              if not city:
                city = comp.get("long_name") or comp.get("short_name", "")
            elif "administrative_area_level_1" in types:
              state = comp.get("short_name") or comp.get("long_name", "")
            elif "country" in types:
              country = comp.get("short_name") or comp.get("long_name", "")

          gh = encode_geohash(lat, lng, 6)
          resolved = {
              "lat": lat,
              "lng": lng,
              "geohash": gh,
              "geohash_3": gh[:3],
              "geohash_2": gh[:2],
              "formatted": formatted,
              "city": city,
              "state": state,
              "country": country,
          }
    except Exception as e:
      print(
          f"[resolve_or_cache_geocode] Google Geocoding API failed for"
          f" '{clean_loc}': {_redact_secrets(e)}"
      )

  # 3. Optional Nominatim fallback (dev-only; disabled in production when MAPS_API_KEY is used)
  if (
      not resolved
      and not active_key
      and os.environ.get("ALLOW_NOMINATIM_FALLBACK", "").lower() == "true"
  ):
    try:
      encoded = urllib.parse.quote(clean_loc)
      url = (
          "https://nominatim.openstreetmap.org/search?q="
          f"{encoded}&format=json&addressdetails=1&limit=1"
      )
      req = urllib.request.Request(
          url,
          headers={
              "User-Agent": "bqopd-fanzines-geocoder/1.0 (contact@bqopd.com)",
              "Accept": "application/json",
          },
      )
      with urllib.request.urlopen(req, timeout=6) as response:
        n_data = json.loads(response.read().decode("utf-8"))
        if isinstance(n_data, list) and len(n_data) > 0:
          lat = float(n_data[0]["lat"])
          lng = float(n_data[0]["lon"])
          gh = encode_geohash(lat, lng, 6)
          addr_details = n_data[0].get("address", {})
          city = (
              addr_details.get("city")
              or addr_details.get("town")
              or addr_details.get("village")
              or ""
          )
          state = addr_details.get("state", "")
          country = addr_details.get("country", "")
          resolved = {
              "lat": lat,
              "lng": lng,
              "geohash": gh,
              "geohash_3": gh[:3],
              "geohash_2": gh[:2],
              "formatted": n_data[0].get("display_name", clean_loc),
              "city": city,
              "state": state,
              "country": country,
          }
    except Exception as e:
      print(
          f"[resolve_or_cache_geocode] Nominatim fallback failed for"
          f" '{clean_loc}': {e}"
      )

  # 4. Save to Firestore geocache if coordinates resolved
  if resolved:
    try:
      doc_data = {
          **resolved,
          "query": address,
          "normalized": clean_loc,
          "updatedAt": firestore.SERVER_TIMESTAMP,
      }
      geocache_col.document(cache_key).set(doc_data, merge=True)
    except Exception as e:
      print(
          f"[resolve_or_cache_geocode] Failed saving cache for '{cache_key}':"
          f" {e}"
      )

    resolved["cached"] = False
    return resolved

  return None


def geocode_location_http(location_str: str) -> Optional[Dict[str, Any]]:
  """Backward-compatible helper redirecting to resolve_or_cache_geocode."""
  return resolve_or_cache_geocode(location_str)


_font_cache: Dict[Tuple[str, int, bool, bool], ImageFont.ImageFont] = {}


def get_font_path_candidates(
    font_family: str, bold: bool = False, italic: bool = False
) -> List[str]:
  """Generates an ordered list of candidate paths prioritizing actual bundled Google Fonts.

  Exact bundled filenames:
  - Anton-Regular.ttf
  - Arimo-VariableFont_wght.ttf
  - Arimo-Italic-VariableFont_wght.ttf
  """
  candidates: List[str] = []
  f_lower = font_family.lower()

  # 1. Bundled project fonts folder (functions/fonts/)
  if "anton" in f_lower:
    candidates.extend([
        os.path.join(FONTS_DIR, "Anton-Regular.ttf"),
        os.path.join(FONTS_DIR, "anton.ttf"),
        os.path.join(FONTS_DIR, "Anton.ttf"),
    ])
  elif italic:
    candidates.extend([
        os.path.join(FONTS_DIR, "Arimo-Italic-VariableFont_wght.ttf"),
        os.path.join(FONTS_DIR, "Arimo-VariableFont_wght.ttf"),
        os.path.join(FONTS_DIR, "Arimo-Regular.ttf"),
        os.path.join(FONTS_DIR, "LiberationSans-Italic.ttf"),
        os.path.join(FONTS_DIR, "DejaVuSans-Oblique.ttf"),
    ])
  else:
    candidates.extend([
        os.path.join(FONTS_DIR, "Arimo-VariableFont_wght.ttf"),
        os.path.join(FONTS_DIR, "Arimo-Regular.ttf"),
        os.path.join(FONTS_DIR, "Arimo-Bold.ttf"),
        os.path.join(FONTS_DIR, "arimobd.ttf"),
        os.path.join(FONTS_DIR, "LiberationSans-Regular.ttf"),
        os.path.join(FONTS_DIR, "DejaVuSans.ttf"),
    ])

  # 2. Linux / Debian Container System Fonts (Fallback)
  if "anton" in f_lower:
    candidates.extend([
        "/usr/share/fonts/truetype/freefont/FreeSansBold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
    ])
  elif italic:
    candidates.extend([
        "/usr/share/fonts/truetype/liberation/LiberationSans-Italic.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Oblique.ttf",
        "/usr/share/fonts/truetype/freefont/FreeSansOblique.ttf",
    ])
  elif bold:
    candidates.extend([
        "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/freefont/FreeSansBold.ttf",
    ])
  else:
    candidates.extend([
        "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        "/usr/share/fonts/truetype/freefont/FreeSans.ttf",
    ])

  return candidates


def get_font(
    font_family: str, size: int, bold: bool = False, italic: bool = False
) -> ImageFont.ImageFont:
  """Loads a TTF font matching browser rendering, configuring variable font weight axes."""
  cache_key = (font_family.lower(), size, bold, italic)
  if cache_key in _font_cache:
    return _font_cache[cache_key]

  candidates = get_font_path_candidates(font_family, bold=bold, italic=italic)
  font_obj: Optional[ImageFont.ImageFont] = None

  for path in candidates:
    if os.path.exists(path):
      try:
        font_obj = ImageFont.truetype(path, size=size)
        if "variablefont" in path.lower():
          target_weight = 700 if bold else 400
          try:
            if hasattr(font_obj, "set_variation_by_axes"):
              font_obj.set_variation_by_axes([target_weight])
            elif hasattr(font_obj, "set_variation_by_name"):
              font_obj.set_variation_by_name("Bold" if bold else "Regular")
          except Exception:
            pass
        break
      except Exception:
        continue

  if font_obj is None:
    try:
      font_obj = ImageFont.truetype("DejaVuSans.ttf", size=size)
    except Exception:
      font_obj = ImageFont.load_default()

  _font_cache[cache_key] = font_obj
  return font_obj


def measure_text_width(text: str, font: ImageFont.ImageFont) -> float:
  """Calculates horizontal pixel width of a string with sub-pixel accuracy."""
  if not text:
    return 0.0
  try:
    bbox = font.getbbox(text)
    return float(bbox[2] - bbox[0])
  except Exception:
    return float(len(text) * 16)


def wrap_text_words(
    text_to_wrap: str, font: ImageFont.ImageFont, max_width: float
) -> List[str]:
  """Wraps text into lines that do not exceed max_width."""
  words = text_to_wrap.split(" ")
  lines: List[str] = []
  current_line = ""

  for word in words:
    test_line = f"{current_line} {word}" if current_line else word
    if measure_text_width(test_line, font) > max_width:
      if current_line:
        lines.append(current_line)
      current_line = word
    else:
      current_line = test_line

  if current_line:
    lines.append(current_line)
  return lines


def snap_to_grid(y: float) -> float:
  """Snaps a vertical coordinate to the nearest baseline grid row."""
  if y <= GRID_TOP:
    return float(GRID_TOP)
  rows = math.ceil((y - GRID_TOP) / float(ROW_HEIGHT))
  return float(GRID_TOP + (rows * ROW_HEIGHT))


def grid_step_for_font_size(font_size: float) -> float:
  """Returns the strict grid-multiple vertical advance for a line of font_size.

  Any font taller than ROW_HEIGHT (49px) occupies the exact integer number of
  baseline rows required (e.g. 60px H1 -> 2 rows = 98px; 30-46px -> 1 row = 49px).
  """
  rows = max(1, math.ceil(font_size / float(ROW_HEIGHT)))
  return float(rows * ROW_HEIGHT)


def to_visual_display_text(raw: str) -> str:
  """Strips wikilink metadata (`[[Label|user:...|address:...]]` -> `Label`) and bold markers."""
  if not raw:
    return raw

  def _replace_wikilink(match: re.Match) -> str:
    inner = match.group(1) or ""
    pipe_idx = inner.find("|")
    label = inner[:pipe_idx] if pipe_idx >= 0 else inner
    return label.strip()

  cleaned = re.sub(r"\[\[(.*?)\]\]", _replace_wikilink, raw)
  cleaned = re.sub(r"\*\*(.+?)\*\*", r"\1", cleaned)
  return cleaned


def hex_to_rgb(
    hex_str: Optional[str], default: Tuple[int, int, int] = (0, 0, 0)
) -> Tuple[int, int, int]:
  """Converts a hex color string (e.g. '#000000', '#1a1a1a') to an RGB tuple."""
  if not hex_str:
    return default
  clean = hex_str.strip().lstrip("#")
  if len(clean) == 3:
    clean = "".join(c * 2 for c in clean)
  if len(clean) == 6:
    try:
      return (
          int(clean[0:2], 16),
          int(clean[2:4], 16),
          int(clean[4:6], 16),
      )
    except ValueError:
      return default
  return default


def init_page_canvas() -> Tuple[Image.Image, ImageDraw.ImageDraw]:
  """Initializes a blank 2000x3200 page canvas with outer border and column dividers."""
  canvas = Image.new("RGB", (PAGE_WIDTH, PAGE_HEIGHT), color=(255, 255, 255))
  ctx = ImageDraw.Draw(canvas)

  # Outer border (11px stroke width)
  ctx.rectangle(
      [5, 5, PAGE_WIDTH - 6, PAGE_HEIGHT - 6], outline=(0, 0, 0), width=11
  )

  # Two column divider lines at x=663 and x=1326
  ctx.rectangle([663, 99, 663 + 11, 3101], fill=(0, 0, 0))
  ctx.rectangle([1326, 99, 1326 + 11, 3101], fill=(0, 0, 0))

  return canvas, ctx


MAX_REMOTE_IMAGE_BYTES = 20 * 1024 * 1024  # 20 MB cap
ALLOWED_REMOTE_IMAGE_HOSTS = frozenset({
    "firebasestorage.googleapis.com",
    "storage.googleapis.com",
    "bqopd-9ce06.appspot.com",
    "bqopd-9ce06.firebasestorage.app",
    "lh3.googleusercontent.com",
    "bqopd.com",
    "www.bqopd.com",
})
MAPS_STATIC_HOSTS = frozenset({"maps.googleapis.com"})


def _is_public_ip(ip_str: str) -> bool:
  """Returns True only for globally routable unicast IP addresses."""
  try:
    addr = ipaddress.ip_address(ip_str)
  except ValueError:
    return False
  return (
      addr.is_global
      and not addr.is_private
      and not addr.is_loopback
      and not addr.is_link_local
      and not addr.is_multicast
      and not addr.is_reserved
      and not addr.is_unspecified
  )


def _validate_remote_image_url(url: str, *, allow_maps: bool = False) -> str:
  """Validates that an outbound image URL is HTTPS, on an allowlisted host, and public IP."""
  if not isinstance(url, str):
    raise ValueError("Image URL must be a string.")
  cleaned = url.strip()
  if not cleaned:
    raise ValueError("Image URL is empty.")

  parsed = urllib.parse.urlparse(cleaned)
  if parsed.scheme.lower() != "https":
    raise ValueError("Only HTTPS image URLs are allowed.")
  if parsed.username or parsed.password:
    raise ValueError("Credentials in image URLs are not allowed.")
  if parsed.port not in (None, 443):
    raise ValueError("Non-standard ports in image URLs are not allowed.")

  hostname = (parsed.hostname or "").lower().rstrip(".")
  allowed_hosts = (
      ALLOWED_REMOTE_IMAGE_HOSTS | MAPS_STATIC_HOSTS
      if allow_maps
      else ALLOWED_REMOTE_IMAGE_HOSTS
  )
  if hostname not in allowed_hosts:
    raise ValueError(f"Host '{hostname}' is not in the allowed image host list.")

  try:
    addr_infos = socket.getaddrinfo(hostname, 443, type=socket.SOCK_STREAM)
  except socket.gaierror as e:
    raise ValueError(f"DNS resolution failed for '{hostname}': {e}") from e

  if not addr_infos:
    raise ValueError(f"No IP addresses resolved for '{hostname}'.")

  for info in addr_infos:
    ip_str = info[4][0]
    if not _is_public_ip(ip_str):
      raise ValueError(f"Resolved IP for '{hostname}' is not publicly routable.")

  return cleaned


class _SafeRedirectHandler(urllib.request.HTTPRedirectHandler):
  """Re-validates every HTTP redirect target against SSRF allowlist and IP rules."""

  def __init__(self, *, allow_maps: bool = False):
    super().__init__()
    self._allow_maps = allow_maps

  def redirect_request(self, req, fp, code, msg, headers, newurl):
    target_url = urllib.parse.urljoin(req.full_url, newurl)
    _validate_remote_image_url(target_url, allow_maps=self._allow_maps)
    return super().redirect_request(req, fp, code, msg, headers, target_url)


def download_remote_image(
    url: str,
    timeout: int = 6,
    *,
    allow_maps: bool = False,
    max_bytes: int = MAX_REMOTE_IMAGE_BYTES,
) -> Optional[Image.Image]:
  """Downloads and decodes an allowlisted HTTPS image URL into a Pillow Image."""
  if not url or not isinstance(url, str):
    return None
  try:
    safe_url = _validate_remote_image_url(url, allow_maps=allow_maps)
    opener = urllib.request.build_opener(
        _SafeRedirectHandler(allow_maps=allow_maps)
    )
    req = urllib.request.Request(
        safe_url,
        headers={"User-Agent": "bqopd-server-publisher/1.0"},
    )
    with opener.open(req, timeout=timeout) as resp:
      content_length = resp.headers.get("Content-Length")
      if content_length and content_length.isdigit():
        if int(content_length) > max_bytes:
          raise ValueError(
              f"Remote image exceeds max allowed size ({max_bytes} bytes)."
          )
      data = resp.read(max_bytes + 1)
      if len(data) > max_bytes:
        raise ValueError(
            f"Remote image exceeds max allowed size ({max_bytes} bytes)."
        )
      img = Image.open(BytesIO(data))
      if img.mode in ("RGBA", "P"):
        img = img.convert("RGB")
      return img
  except Exception as e:
    print(
        f"[download_remote_image] Could not fetch '{_redact_secrets(url)}':"
        f" {_redact_secrets(e)}"
    )
    return None


def calculate_image_draw_height(
    width: Optional[float] = None,
    height: Optional[float] = None,
    aspect_ratio: Optional[float] = None,
    img_obj: Optional[Image.Image] = None,
    fallback_aspect_ratio: float = STANDARD_ASPECT_RATIO,
) -> int:
  """Calculates proportional height of an image scaled to COL_WIDTH without distortion.

  Prefers the actual downloaded image's pixel dimensions when available so
  rendered images never stretch even if markdown metadata was missing or stale.
  """
  if img_obj and img_obj.width > 0 and img_obj.height > 0:
    return int(round(COL_WIDTH * (img_obj.height / float(img_obj.width))))
  if aspect_ratio is not None and aspect_ratio > 0:
    return int(round(COL_WIDTH / aspect_ratio))
  if width is not None and height is not None and width > 0 and height > 0:
    return int(round(COL_WIDTH * (height / width)))
  return int(round(COL_WIDTH / fallback_aspect_ratio))


def draw_cover_qr_overlay(canvas: Image.Image, short_code: str) -> None:
  """Draws a bottom-left QR code linking to https://bqopd.com/<short_code> with a white quiet zone."""
  clean_code = (short_code or "").strip()
  if not clean_code:
    return

  target_url = f"https://bqopd.com/{clean_code}"
  qr = qrcode.QRCode(
      version=None,
      error_correction=qrcode.constants.ERROR_CORRECT_M,
      box_size=10,
      border=0,
  )
  qr.add_data(target_url)
  qr.make(fit=True)

  qr_img = qr.make_image(fill_color="#000000", back_color="#FFFFFF").convert(
      "RGB"
  )
  qr_resized = qr_img.resize(
      (COVER_QR_MATRIX_SIZE, COVER_QR_MATRIX_SIZE),
      Image.Resampling.NEAREST,
  )

  box_x = COVER_QR_MARGIN
  box_y = PAGE_HEIGHT - COVER_QR_MARGIN - COVER_QR_QUIET_ZONE_SIZE

  draw = ImageDraw.Draw(canvas)
  draw.rectangle(
      [
          box_x,
          box_y,
          box_x + COVER_QR_QUIET_ZONE_SIZE,
          box_y + COVER_QR_QUIET_ZONE_SIZE,
      ],
      fill=(255, 255, 255),
  )

  canvas.paste(
      qr_resized,
      (box_x + COVER_QR_QUIET_ZONE_PAD, box_y + COVER_QR_QUIET_ZONE_PAD),
  )


def upload_three_webp_scales(
    canvas: Image.Image,
    bucket: Any,
    storage_prefix: str,
    token: str,
) -> Tuple[str, str, str]:
  """Compresses canvas into original (2000x3200), list (800x1280), and grid (450x720) WebPs.

  Uploads all three directly to Cloud Storage with metadata and returns public URLs.
  Redundant blob.patch() calls are eliminated to maximize throughput.
  """
  # 1. Original (2000x3200)
  orig_io = BytesIO()
  canvas.save(orig_io, format="WEBP", quality=90)
  orig_bytes = orig_io.getvalue()

  # 2. List (800x1280)
  list_img = canvas.resize((800, 1280), Image.Resampling.LANCZOS)
  list_io = BytesIO()
  list_img.save(list_io, format="WEBP", quality=80)
  list_bytes = list_io.getvalue()

  # 3. Grid (450x720)
  grid_img = canvas.resize((450, 720), Image.Resampling.LANCZOS)
  grid_io = BytesIO()
  grid_img.save(grid_io, format="WEBP", quality=80)
  grid_bytes = grid_io.getvalue()

  def _upload(filename: str, raw_bytes: bytes) -> str:
    full_path = f"{storage_prefix}/{filename}"
    blob = bucket.blob(full_path)
    blob.metadata = {"firebaseStorageDownloadTokens": token}
    blob.upload_from_string(raw_bytes, content_type="image/webp")
    encoded = urllib.parse.quote(full_path, safe="")
    cb = int(time.time() * 1000)
    return (
        f"https://firebasestorage.googleapis.com/v0/b/{bucket.name}/o/{encoded}?alt=media&token={token}&cb={cb}"
    )

  orig_url = _upload("original.webp", orig_bytes)
  list_url = _upload("list.webp", list_bytes)
  grid_url = _upload("grid.webp", grid_bytes)
  return orig_url, list_url, grid_url


_ALLOWED_HTML_TAGS = frozenset({
    "div", "p", "h1", "h2", "h3", "h4", "h5", "h6",
    "span", "strong", "b", "em", "i", "del", "s", "u",
    "code", "pre", "blockquote", "ul", "ol", "li",
    "hr", "br", "a", "figure", "figcaption", "img",
    "table", "thead", "tbody", "tr", "th", "td",
    "article",
})
_DROP_CONTENT_HTML_TAGS = frozenset({
    "script", "style", "iframe", "frame", "frameset", "object",
    "embed", "applet", "svg", "math", "template", "noscript",
    "textarea", "title", "xmp", "select", "option",
})
_VOID_HTML_TAGS = frozenset({"br", "hr", "img"})
_GLOBAL_ALLOWED_HTML_ATTRS = frozenset({"class", "style", "title", "dir", "lang"})
_TAG_ALLOWED_HTML_ATTRS = {
    "a": frozenset({"href", "target", "rel"}),
    "img": frozenset({"src", "alt", "width", "height", "loading"}),
    "article": frozenset({"data-comment-id", "data-reply-to"}),
}
_SAFE_HTML_DATA_ID_RE = re.compile(r"^[A-Za-z0-9_-]{1,128}$")
_DANGEROUS_CSS_RE = re.compile(
    r"(?:expression\s*\(|javascript\s*:|vbscript\s*:|data\s*:|url\s*\(|@import|-moz-binding|behavior\s*:|\\)",
    re.IGNORECASE,
)


def _is_safe_reader_url(raw_url: str, *, allow_mailto: bool = False) -> Optional[str]:
  decoded = html.unescape(raw_url or "").strip()
  if not decoded:
    return None
  normalized = re.sub(r"[\x00-\x20\x7f]+", "", decoded)
  if not normalized or normalized.startswith("//"):
    return None
  if normalized.startswith("/"):
    return decoded
  if allow_mailto and normalized.startswith("#"):
    return decoded
  scheme_match = re.match(r"^([a-zA-Z][a-zA-Z0-9+.-]*):", normalized)
  if not scheme_match:
    return decoded
  scheme = scheme_match.group(1).lower()
  allowed = {"http", "https", "mailto"} if allow_mailto else {"http", "https"}
  return decoded if scheme in allowed else None


def _sanitize_reader_style(raw_style: str) -> str:
  safe_decls: List[str] = []
  for decl in (raw_style or "").split(";"):
    decl = decl.strip()
    if ":" not in decl:
      continue
    prop, val = decl.split(":", 1)
    prop = prop.strip().lower()
    val = val.strip()
    if not re.match(r"^[a-z-]+$", prop):
      continue
    if _DANGEROUS_CSS_RE.search(val):
      continue
    if prop == "position" and ("fixed" in val.lower() or "sticky" in val.lower()):
      continue
    safe_decls.append(f"{prop}: {val}")
  return "; ".join(safe_decls)


class _ReaderHtmlSanitizer(HTMLParser):
  """Allowlist HTML sanitizer for server-stored `text_html`."""

  def __init__(self) -> None:
    super().__init__(convert_charrefs=False)
    self._out: List[str] = []
    self._drop_tag: Optional[str] = None

  def handle_starttag(self, tag: str, attrs: List[Tuple[str, Optional[str]]]) -> None:
    t = tag.lower()
    if self._drop_tag is not None:
      return
    if t in _DROP_CONTENT_HTML_TAGS:
      self._drop_tag = t
      return
    if t not in _ALLOWED_HTML_TAGS:
      return
    self._out.append(self._format_tag(t, attrs, self_closing=t in _VOID_HTML_TAGS))

  def handle_startendtag(self, tag: str, attrs: List[Tuple[str, Optional[str]]]) -> None:
    t = tag.lower()
    if self._drop_tag is not None or t in _DROP_CONTENT_HTML_TAGS or t not in _ALLOWED_HTML_TAGS:
      return
    self._out.append(self._format_tag(t, attrs, self_closing=True))

  def handle_endtag(self, tag: str) -> None:
    t = tag.lower()
    if self._drop_tag is not None:
      if t == self._drop_tag:
        self._drop_tag = None
      return
    if t in _ALLOWED_HTML_TAGS and t not in _VOID_HTML_TAGS:
      self._out.append(f"</{t}>")

  def handle_data(self, data: str) -> None:
    if self._drop_tag is None:
      self._out.append(html.escape(data, quote=False))

  def handle_entityref(self, name: str) -> None:
    if self._drop_tag is None:
      self._out.append(f"&{name};")

  def handle_charref(self, name: str) -> None:
    if self._drop_tag is None:
      self._out.append(f"&#{name};")

  def _format_tag(
      self,
      tag: str,
      attrs: List[Tuple[str, Optional[str]]],
      *,
      self_closing: bool,
  ) -> str:
    allowed = _GLOBAL_ALLOWED_HTML_ATTRS | _TAG_ALLOWED_HTML_ATTRS.get(tag, frozenset())
    safe_attrs: Dict[str, str] = {}
    for raw_k, raw_v in attrs:
      k = (raw_k or "").lower()
      if not k or k.startswith("on") or k not in allowed or k in safe_attrs:
        continue
      v = html.unescape(raw_v or "")
      if k == "class":
        cleaned = re.sub(r"[^a-zA-Z0-9_\-\s]", "", v).strip()
        if cleaned:
          safe_attrs["class"] = cleaned
      elif k == "style":
        cleaned = _sanitize_reader_style(v)
        if cleaned:
          safe_attrs["style"] = cleaned
      elif k == "href":
        safe_url = _is_safe_reader_url(raw_v or "", allow_mailto=True)
        if safe_url is not None:
          safe_attrs["href"] = safe_url
      elif k == "src":
        safe_url = _is_safe_reader_url(raw_v or "", allow_mailto=False)
        if safe_url is not None:
          safe_attrs["src"] = safe_url
      elif k == "target":
        if v.strip().lower() in ("_blank", "_self"):
          safe_attrs["target"] = v.strip().lower()
      elif k == "loading":
        if v.strip().lower() in ("lazy", "eager"):
          safe_attrs["loading"] = v.strip().lower()
      elif k in ("width", "height"):
        if re.match(r"^\d{1,4}(px|%)?$", v.strip()):
          safe_attrs[k] = v.strip()
      elif k in ("data-comment-id", "data-reply-to"):
        cleaned_id = v.strip()
        if _SAFE_HTML_DATA_ID_RE.match(cleaned_id):
          safe_attrs[k] = cleaned_id
      else:
        safe_attrs[k] = v

    if tag == "a" and safe_attrs.get("target") == "_blank":
      safe_attrs["rel"] = "noopener noreferrer"

    attrs_str = "".join(
        f' {k}="{html.escape(v, quote=True)}"' for k, v in safe_attrs.items()
    )
    return f"<{tag}{attrs_str} />" if self_closing else f"<{tag}{attrs_str}>"

  def get_html(self) -> str:
    return "".join(self._out)


def sanitize_reader_html(raw_html: str) -> str:
  """Sanitizes pre-baked reader HTML against an allowlist of safe tags/attrs."""
  if not raw_html or not isinstance(raw_html, str):
    return ""
  parser = _ReaderHtmlSanitizer()
  parser.feed(raw_html)
  parser.close()
  return parser.get_html()


def rasterize_display_sheet(sheet: Dict[str, Any]) -> Tuple[Image.Image, str, str]:
  """Executes pre-calculated DrawCommands on a 2000x3200 canvas without making layout decisions.

  Preserves natural aspect ratio (contain scaling, bottom-aligned within the allocated
  bounding box) so remote images are never stretched.
  Returns canvas, extractedText, and extractedTextHtml.
  """
  width = int(sheet.get("width", PAGE_WIDTH))
  height = int(sheet.get("height", PAGE_HEIGHT))
  canvas = Image.new("RGB", (width, height), color=(255, 255, 255))
  ctx = ImageDraw.Draw(canvas)

  commands = sheet.get("commands", [])
  extracted_text = str(sheet.get("extractedText", "") or "")
  extracted_text_html = sanitize_reader_html(
      str(
          sheet.get("extractedTextHtml", "")
          or sheet.get("extracted_text_html", "")
          or ""
      )
  )

  for cmd in commands:
    c_type = cmd.get("type")

    # 1. Rectangle Command (Outer border, divider lines, image cards)
    if c_type == "rect":
      x = float(cmd.get("x", 0.0))
      y = float(cmd.get("y", 0.0))
      w = float(cmd.get("width", 0.0))
      h = float(cmd.get("height", 0.0))
      fill_hex = cmd.get("fillColor")
      border_hex = cmd.get("borderColor")
      border_w = int(float(cmd.get("borderWidth", 0) or 0))

      fill = hex_to_rgb(fill_hex) if fill_hex else None
      outline = hex_to_rgb(border_hex) if border_hex else None

      if fill or outline:
        ctx.rectangle(
            [x, y, x + w, y + h],
            fill=fill,
            outline=outline,
            width=border_w,
        )

    # 2. Rule Command (Horizontal/Vertical Strokes)
    elif c_type == "rule":
      x1 = float(cmd.get("x1", 0.0))
      y1 = float(cmd.get("y1", 0.0))
      x2 = float(cmd.get("x2", 0.0))
      y2 = float(cmd.get("y2", 0.0))
      stroke_hex = cmd.get("strokeColor", "#000000")
      stroke_w = int(float(cmd.get("strokeWidth", 1) or 1))
      ctx.line(
          [x1, y1, x2, y2],
          fill=hex_to_rgb(stroke_hex),
          width=stroke_w,
      )

    # 3. Image Command (Natural-Aspect-Ratio, Bottom-Aligned Remote Images)
    elif c_type == "image":
      url = str(cmd.get("url", "")).strip()
      x = int(round(float(cmd.get("x", 0.0))))
      y = int(round(float(cmd.get("y", 0.0))))
      w = int(round(float(cmd.get("width", COL_WIDTH))))
      h_cmd = float(cmd.get("height", 0.0) or 0.0)

      img_obj = download_remote_image(url) if url else None
      if h_cmd > 0:
        h = int(round(h_cmd))
      else:
        h = calculate_image_draw_height(img_obj=img_obj)

      if img_obj and img_obj.width > 0 and img_obj.height > 0 and w > 0 and h > 0:
        # Scale proportionally to fit within (w, h) without any stretching,
        # bottom-aligned flush against (y + h) and horizontally centered if needed.
        scale = min(w / float(img_obj.width), h / float(img_obj.height))
        target_w = max(1, int(round(img_obj.width * scale)))
        target_h = max(1, int(round(img_obj.height * scale)))
        resized = img_obj.resize((target_w, target_h), Image.Resampling.LANCZOS)
        paste_x = x + (w - target_w) // 2
        paste_y = y + (h - target_h)
        canvas.paste(resized, (paste_x, paste_y))
      else:
        ctx.rectangle(
            [x, y, x + w, y + h],
            fill=(243, 244, 246),
            outline=(209, 213, 219),
            width=2,
        )
        ctx.line(
            [x + 10, y + 10, x + w - 10, y + h - 10],
            fill=(209, 213, 219),
            width=2,
        )
        ctx.line(
            [x + w - 10, y + 10, x + 10, y + h - 10],
            fill=(209, 213, 219),
            width=2,
        )

    # 4. Text Command (Font, Weight, Italic, Sub-Pixel Justification)
    elif c_type == "text":
      text = str(cmd.get("text", "") or "")
      if not text:
        continue
      x = float(cmd.get("x", 0.0))
      y = float(cmd.get("y", 0.0))
      font_family = str(cmd.get("fontFamily", "Arimo"))
      font_size = int(float(cmd.get("fontSize", 40.0)))
      is_bold = bool(cmd.get("isBold", False))
      is_italic = bool(cmd.get("isItalic", False))
      color = hex_to_rgb(cmd.get("color", "#1a1a1a"), default=(26, 26, 26))
      font = get_font(font_family, font_size, bold=is_bold, italic=is_italic)

      word_spacing = float(cmd.get("wordSpacing", 0.0) or 0.0)
      text_align = str(cmd.get("textAlign", "left"))
      words = [w for w in text.split(" ") if w]

      if text_align == "justify" and word_spacing > 0 and len(words) > 1:
        curr_x = x
        for w in words:
          ctx.text((curr_x, y), w, font=font, fill=color)
          curr_x += measure_text_width(w, font) + word_spacing
      else:
        ctx.text((x, y), text, font=font, fill=color)

  return canvas, extracted_text, extracted_text_html


def rasterize_display_list(
    display_list: Dict[str, Any],
) -> List[Tuple[Image.Image, str, str]]:
  """Rasterizes each PageLayoutSheet in a PageDisplayList dictionary envelope."""
  pages_data = display_list.get("pages", [])
  results: List[Tuple[Image.Image, str, str]] = []
  for page_dict in pages_data:
    if isinstance(page_dict, dict):
      canvas, page_text, page_html = rasterize_display_sheet(page_dict)
      results.append((canvas, page_text, page_html))
  return results


def _extract_image_dimensions(raw_params: str) -> Dict[str, Optional[float]]:
  """Extracts optional width, height, and aspect ratio from image parameter tokens."""
  width = None
  height = None
  ratio = None

  dim_match = re.search(r"(\d+)\s*[xX]\s*(\d+)", raw_params)
  if dim_match:
    try:
      width = float(dim_match.group(1))
      height = float(dim_match.group(2))
    except (ValueError, TypeError):
      pass

  w_match = re.search(r"width=(\d+(?:\.\d+)?)", raw_params, re.IGNORECASE)
  if w_match:
    try:
      width = float(w_match.group(1))
    except (ValueError, TypeError):
      pass

  h_match = re.search(r"height=(\d+(?:\.\d+)?)", raw_params, re.IGNORECASE)
  if h_match:
    try:
      height = float(h_match.group(1))
    except (ValueError, TypeError):
      pass

  r_match = re.search(
      r"(?:ratio|aspectRatio)=(\d+(?:\.\d+)?)", raw_params, re.IGNORECASE
  )
  if r_match:
    try:
      ratio = float(r_match.group(1))
    except (ValueError, TypeError):
      pass

  if ratio is None and width and height and height > 0:
    ratio = width / height

  return {"width": width, "height": height, "aspectRatio": ratio}


def parse_markdown_to_blocks(raw_text: str) -> List[Dict[str, Any]]:
  """Parses markdown into typed blocks for the 3-column publisher layout engine."""
  blocks: List[Dict[str, Any]] = []
  current_paragraph = ""

  def commit_paragraph():
    nonlocal current_paragraph
    p_text = current_paragraph.strip()
    if not p_text:
      return

    image_regex = r"^(?:\{\{|\[\[)IMAGE(?::\s*(.*?))?(?:\}\}|\]\])$"
    template_regex = r"^(?:\{\{|\[\[)TEMPLATE_(\d+):\s*([^|]+)\s*\|\s*(.*?)(?:\}\}|\]\])$"
    col_break_regex = r"^(?:\{\{|\[\[)COLUMN_BREAK(?:\}\}|\]\])$"
    page_break_regex = r"^(?:\{\{|\[\[)PAGE_BREAK(?:\}\}|\]\])$"
    no_gap_regex = r"^(?:\{\{|\[\[)NO_GAP(?:\}\}|\]\])$"
    hr_regex = r"^(?:-{3,}|\*{3,}|_{3,})$"

    m_img = re.match(image_regex, p_text, flags=re.IGNORECASE)
    m_tmpl = re.match(template_regex, p_text, flags=re.IGNORECASE)
    m_cb = re.match(col_break_regex, p_text, flags=re.IGNORECASE)
    m_pb = re.match(page_break_regex, p_text, flags=re.IGNORECASE)
    m_ng = re.match(no_gap_regex, p_text, flags=re.IGNORECASE)

    if m_img:
      raw_arg = m_img.group(1).strip() if m_img.group(1) else ""
      parts = raw_arg.split("|")
      url = parts[0].strip()
      raw_params = "|".join(parts[1:]) if len(parts) > 1 else ""
      dims = _extract_image_dimensions(raw_params)

      blocks.append({
          "type": "image",
          "url": url,
          "raw": p_text,
          "width": dims["width"],
          "height": dims["height"],
          "aspectRatio": dims["aspectRatio"],
      })
    elif m_tmpl:
      t_num = int(m_tmpl.group(1))
      t_url = m_tmpl.group(2).strip()
      rest = m_tmpl.group(3).strip()
      target_row = None
      caption_text = rest
      row_match = re.match(
          r"^row=(\d+)\s*\|\s*(.*)$", rest, flags=re.IGNORECASE
      )
      if row_match:
        target_row = int(row_match.group(1))
        caption_text = row_match.group(2).strip()

      dims = _extract_image_dimensions(rest)

      blocks.append({"type": "column_break"})
      blocks.append({
          "type": "template_block",
          "templateNum": t_num,
          "url": t_url,
          "content": caption_text,
          "targetRow": target_row,
          "raw": p_text,
          "width": dims["width"],
          "height": dims["height"],
          "aspectRatio": dims["aspectRatio"],
      })
      blocks.append({"type": "column_break"})
    elif m_cb or p_text.lower() in ("column-break", "column_break"):
      blocks.append({"type": "column_break"})
    elif m_pb or p_text.lower() in ("page-break", "page_break"):
      blocks.append({"type": "page_break"})
    elif m_ng:
      blocks.append({"type": "no_gap"})
    elif re.match(hr_regex, p_text):
      blocks.append({"type": "horizontal_rule", "raw": p_text})
    elif p_text.startswith("#### "):
      blocks.append(
          {"type": "h4", "content": p_text[5:].strip(), "raw": p_text}
      )
    elif p_text.startswith("### "):
      blocks.append(
          {"type": "h3", "content": p_text[4:].strip(), "raw": p_text}
      )
    elif p_text.startswith("## "):
      blocks.append(
          {"type": "h2", "content": p_text[3:].strip(), "raw": p_text}
      )
    elif p_text.startswith("# "):
      blocks.append(
          {"type": "h1", "content": p_text[2:].strip(), "raw": p_text}
      )
    elif p_text.startswith("* ") or p_text.startswith("- "):
      blocks.append(
          {"type": "bullet", "content": p_text[2:].strip(), "raw": p_text}
      )
    else:
      blocks.append({"type": "text", "content": p_text, "raw": p_text})

    current_paragraph = ""

  lines = raw_text.split("\n")
  for line in lines:
    clean_line = line.strip()
    if clean_line == "":
      commit_paragraph()
    elif (
        clean_line.startswith("# ")
        or clean_line.startswith("## ")
        or clean_line.startswith("### ")
        or clean_line.startswith("#### ")
        or clean_line.startswith("* ")
        or clean_line.startswith("- ")
        or clean_line.startswith("{{")
        or clean_line.startswith("[[")
        or re.match(r"^(?:-{3,}|\*{3,}|_{3,})$", clean_line)
    ):
      commit_paragraph()
      current_paragraph = clean_line
      commit_paragraph()
    else:
      if current_paragraph:
        current_paragraph += " " + clean_line
      else:
        current_paragraph = clean_line

  commit_paragraph()
  return blocks


def render_publisher_pages_internal(
    raw_text: str,
) -> List[Tuple[Image.Image, str]]:
  """Lays out and rasterizes markdown text across 2000x3200 3-column canvases in Pillow.

  Operates on the strict 63-row (49px) baseline grid with Anton (60/46/40),
  Arimo (40 regular / 30 italic for H4), and bottom-aligned natural-aspect-ratio images.
  """
  pages_results: List[Tuple[Image.Image, str]] = []
  blocks = parse_markdown_to_blocks(raw_text)

  active_canvas, ctx = init_page_canvas()
  col_index = 0
  current_y = float(GRID_TOP)
  current_page_text_parts: List[str] = []

  def finalize_current_page():
    nonlocal active_canvas, ctx, col_index, current_y, current_page_text_parts
    page_text = "\n\n".join(current_page_text_parts).strip()
    pages_results.append((active_canvas, page_text))
    active_canvas, ctx = init_page_canvas()
    col_index = 0
    current_y = float(GRID_TOP)
    current_page_text_parts = []

  def advance_to_next_column():
    nonlocal col_index, current_y
    col_index += 1
    current_y = float(GRID_TOP)
    if col_index >= 3:
      finalize_current_page()

  for b_idx, block in enumerate(blocks):
    b_type = block.get("type")

    if b_type == "no_gap":
      continue

    if b_type == "column_break":
      if current_y > GRID_TOP:
        advance_to_next_column()
      continue

    if b_type == "page_break":
      is_explicit_repeat = (
          b_idx > 0 and blocks[b_idx - 1].get("type") == "page_break"
      )
      if (
          current_y > GRID_TOP
          or col_index > 0
          or current_page_text_parts
          or is_explicit_repeat
      ):
        finalize_current_page()
      continue

    if b_type == "horizontal_rule":
      if current_y + float(ROW_HEIGHT) > MAX_Y:
        advance_to_next_column()
      x = COLUMNS_X[col_index]
      rule_y = current_y + (float(ROW_HEIGHT) / 2.0)
      ctx.line(
          [x, rule_y, x + COL_WIDTH, rule_y],
          fill=(0, 0, 0),
          width=3,
      )
      current_y += float(ROW_HEIGHT)
      current_page_text_parts.append("---")
      continue

    if b_type == "image":
      target_url = block.get("url", "")
      img_obj = download_remote_image(target_url) if target_url else None
      draw_height = calculate_image_draw_height(
          width=block.get("width"),
          height=block.get("height"),
          aspect_ratio=block.get("aspectRatio"),
          img_obj=img_obj,
      )

      rows_needed = max(1, math.ceil(draw_height / float(ROW_HEIGHT)))
      total_image_block_height = int(rows_needed * ROW_HEIGHT)

      if current_y + total_image_block_height > MAX_Y:
        advance_to_next_column()

      x = COLUMNS_X[col_index]
      # Bottom-align image flush against the bottom grid line of its displaced rows
      y = int(round(current_y + (total_image_block_height - draw_height)))

      if img_obj:
        resized_img = img_obj.resize(
            (COL_WIDTH, draw_height), Image.Resampling.LANCZOS
        )
        active_canvas.paste(resized_img, (x, y))
      else:
        ctx.rectangle(
            [x, y, x + COL_WIDTH, y + draw_height],
            fill=(243, 244, 246),
            outline=(209, 213, 219),
            width=2,
        )
        ctx.line(
            [x + 10, y + 10, x + COL_WIDTH - 10, y + draw_height - 10],
            fill=(209, 213, 219),
            width=2,
        )
        ctx.line(
            [x + COL_WIDTH - 10, y + 10, x + 10, y + draw_height - 10],
            fill=(209, 213, 219),
            width=2,
        )

      current_y += float(total_image_block_height)
      current_page_text_parts.append(
          block.get("raw") or f"{{{{IMAGE: {target_url}}}}}"
      )

    elif b_type == "template_block" and block.get("templateNum") == 1:
      target_url = block.get("url", "")
      caption = block.get("content", "")
      visual_caption = to_visual_display_text(caption)
      target_row = block.get("targetRow")

      img_obj = download_remote_image(target_url) if target_url else None
      img_height = calculate_image_draw_height(
          width=block.get("width"),
          height=block.get("height"),
          aspect_ratio=block.get("aspectRatio"),
          img_obj=img_obj,
      )

      caption_font_size = 40
      font_caption = get_font("Arimo", caption_font_size, bold=False)
      caption_step = grid_step_for_font_size(float(caption_font_size))  # 49.0px
      lines_to_draw = wrap_text_words(visual_caption, font_caption, COL_WIDTH)
      total_text_height = len(lines_to_draw) * caption_step

      x = COLUMNS_X[col_index]

      if target_row is not None:
        target_y_bottom = GRID_TOP + target_row * ROW_HEIGHT
        target_y_top = target_y_bottom - img_height
        if (
            current_y > target_y_top
            or target_y_bottom + total_text_height > MAX_Y
        ):
          advance_to_next_column()
          x = COLUMNS_X[col_index]
          target_y_bottom = GRID_TOP + target_row * ROW_HEIGHT
          target_y_top = target_y_bottom - img_height

        if img_obj:
          resized = img_obj.resize(
              (COL_WIDTH, img_height), Image.Resampling.LANCZOS
          )
          active_canvas.paste(resized, (x, int(round(target_y_top))))
        else:
          ctx.rectangle(
              [
                  x,
                  int(round(target_y_top)),
                  x + COL_WIDTH,
                  int(round(target_y_top + img_height)),
              ],
              fill=(243, 244, 246),
          )

        caption_y = float(target_y_bottom)
        for line in lines_to_draw:
          if caption_y + caption_step > MAX_Y:
            advance_to_next_column()
            x = COLUMNS_X[col_index]
            caption_y = current_y
          ctx.text((x, caption_y), line, font=font_caption, fill=(26, 26, 26))
          caption_y += caption_step
        current_y = (
            caption_y + float(ROW_HEIGHT) if lines_to_draw else caption_y
        )
      else:
        img_rows_needed = max(1, math.ceil(img_height / float(ROW_HEIGHT)))
        img_block_height = int(img_rows_needed * ROW_HEIGHT)
        total_block_height = img_block_height + total_text_height

        if current_y + total_block_height > MAX_Y:
          advance_to_next_column()
          x = COLUMNS_X[col_index]

        # Bottom-align image flush against the bottom grid line of its displaced rows
        img_y = int(round(current_y + (img_block_height - img_height)))

        if img_obj:
          resized = img_obj.resize(
              (COL_WIDTH, img_height), Image.Resampling.LANCZOS
          )
          active_canvas.paste(resized, (x, img_y))
        else:
          ctx.rectangle(
              [x, img_y, x + COL_WIDTH, img_y + img_height],
              fill=(243, 244, 246),
          )

        caption_y = current_y + float(img_block_height)
        for line in lines_to_draw:
          if caption_y + caption_step > MAX_Y:
            advance_to_next_column()
            x = COLUMNS_X[col_index]
            caption_y = current_y
          ctx.text((x, caption_y), line, font=font_caption, fill=(26, 26, 26))
          caption_y += caption_step
        current_y = (
            caption_y + float(ROW_HEIGHT) if lines_to_draw else caption_y
        )

      current_page_text_parts.append(
          block.get("raw") or f"{{{{TEMPLATE_1: {target_url} | {caption}}}}}"
      )

    else:
      font_size = 40
      font_family = "Arimo"
      is_bold = False
      is_italic = False

      if b_type == "h1":
        font_size = 60
        font_family = "Anton"
        is_bold = False
      elif b_type == "h2":
        font_size = 46
        font_family = "Anton"
        is_bold = False
      elif b_type == "h3":
        font_size = 40
        font_family = "Anton"
        is_bold = False
      elif b_type == "h4":
        font_size = 30
        font_family = "Arimo"
        is_bold = False
        is_italic = True
      else:
        font_size = 40
        font_family = "Arimo"
        is_bold = False

      step = grid_step_for_font_size(float(font_size))

      font = get_font(font_family, font_size, bold=is_bold, italic=is_italic)
      raw_content_str = block.get("content", "")
      visual_content_str = to_visual_display_text(raw_content_str)
      is_bullet = b_type == "bullet"
      text_to_wrap = f"    {visual_content_str}" if is_bullet else visual_content_str

      lines_to_draw = wrap_text_words(text_to_wrap, font, COL_WIDTH)
      current_paragraph_lines: List[str] = []

      for i, line in enumerate(lines_to_draw):
        if current_y + step > MAX_Y:
          if current_paragraph_lines:
            current_page_text_parts.append(" ".join(current_paragraph_lines))
            current_paragraph_lines = []
          advance_to_next_column()

        x = COLUMNS_X[col_index]
        is_last_line = i == len(lines_to_draw) - 1

        if not is_last_line and b_type == "text" and len(lines_to_draw) > 1:
          words = line.split(" ")
          if len(words) > 1:
            words_w = sum(measure_text_width(w, font) for w in words)
            spacing = (COL_WIDTH - words_w) / float(len(words) - 1)
            curr_x = float(x)
            for w in words:
              ctx.text((curr_x, current_y), w, font=font, fill=(26, 26, 26))
              curr_x += measure_text_width(w, font) + spacing
          else:
            ctx.text((x, current_y), line, font=font, fill=(26, 26, 26))
        else:
          ctx.text((x, current_y), line, font=font, fill=(26, 26, 26))

        current_y += step
        current_paragraph_lines.append(line)

      # Advance by 1 full blank grid row after each text/heading block unless suppressed by {{NO_GAP}}
      suppress_trailing_row = (
          b_idx + 1 < len(blocks) and blocks[b_idx + 1].get("type") == "no_gap"
      )
      if not suppress_trailing_row:
        current_y += float(ROW_HEIGHT)

      if raw_content_str.strip():
        if b_type == "h1":
          current_page_text_parts.append(f"# {raw_content_str}")
        elif b_type == "h2":
          current_page_text_parts.append(f"## {raw_content_str}")
        elif b_type == "h3":
          current_page_text_parts.append(f"### {raw_content_str}")
        elif b_type == "h4":
          current_page_text_parts.append(f"#### {raw_content_str}")
        elif b_type == "bullet":
          current_page_text_parts.append(f"* {raw_content_str}")
        else:
          current_page_text_parts.append(raw_content_str)

  if current_y > GRID_TOP or col_index > 0:
    finalize_current_page()

  return pages_results


# ---------------------------------------------------------------------------
# Callable Authentication & Authorization Helpers
# ---------------------------------------------------------------------------

ALLOWED_ROLES = {"admin", "moderator", "curator", "terminalGM"}
_SAFE_ID_RE = re.compile(r"^[A-Za-z0-9._-]{1,256}$")


def _require_auth(
    req: https_fn.CallableRequest,
    *,
    require_verified: bool = True,
    allow_anonymous: bool = False,
) -> Tuple[str, Dict[str, Any]]:
  """Requires a signed-in Firebase Auth caller (non-anonymous & verified email by default)."""
  if not req.auth or not getattr(req.auth, "uid", None):
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.UNAUTHENTICATED,
        message="Authentication required.",
    )
  token = req.auth.token if isinstance(req.auth.token, dict) else {}
  firebase_info = token.get("firebase")
  is_anon = (
      isinstance(firebase_info, dict)
      and firebase_info.get("sign_in_provider") == "anonymous"
  )
  if is_anon and not allow_anonymous:
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.UNAUTHENTICATED,
        message="A registered account is required for this action.",
    )
  if require_verified and not is_anon and token.get("email_verified") is not True:
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.PERMISSION_DENIED,
        message="Please verify your email address to use this feature.",
    )
  return str(req.auth.uid), token


def _is_staff_claims(token: Dict[str, Any]) -> bool:
  """Returns True when the caller holds admin, moderator, or curator custom claims."""
  return bool(
      token.get("admin") or token.get("moderator") or token.get("curator")
  )


MAX_GEOCODE_ADDRESS_CHARS = 300
MAX_FOLIO_COMPILE_PAGES = 64
MAX_FOLIO_FULL_TEXT_BYTES = 250 * 1024
MAX_DISPLAY_LIST_BYTES = 2 * 1024 * 1024


def _execute_rate_limit_tx(
    transaction: Any,
    db: firestore.Client,
    *,
    uid: str,
    bucket_key: str,
    max_requests: int,
    window_seconds: int,
    now_epoch: float,
) -> int:
  """Sliding-window per-UID rate limiter stored in `rate_limits/{uid}`."""
  ref = db.collection("rate_limits").document(uid)
  snap = ref.get(transaction=transaction)
  data = (snap.to_dict() or {}) if snap.exists else {}
  buckets = dict(data.get("buckets") or {})
  raw_stamps = buckets.get(bucket_key) or []
  cutoff = now_epoch - float(window_seconds)
  recent = [
      float(ts)
      for ts in raw_stamps
      if isinstance(ts, (int, float)) and float(ts) > cutoff
  ]
  if len(recent) >= max_requests:
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.RESOURCE_EXHAUSTED,
        message=(
            f"Rate limit exceeded for {bucket_key}. "
            "Please wait a moment and try again."
        ),
    )
  recent.append(now_epoch)
  buckets[bucket_key] = recent
  transaction.set(
      ref,
      {
          "buckets": buckets,
          "updatedAt": firestore.SERVER_TIMESTAMP,
      },
      merge=True,
  )
  return len(recent)


def _enforce_rate_limit(
    caller_uid: str,
    caller_token: Dict[str, Any],
    bucket_key: str,
    *,
    max_requests: int,
    window_seconds: int = 60,
    db: Optional[firestore.Client] = None,
) -> None:
  """Enforces a per-UID sliding-window rate limit (5x headroom for staff)."""
  effective_max = (
      max_requests * 5 if _is_staff_claims(caller_token) else max_requests
  )
  client = db if db is not None else firestore.client()
  now_epoch = time.time()
  transaction = client.transaction()

  @firestore.transactional
  def _run(tx: Any) -> int:
    return _execute_rate_limit_tx(
        tx,
        client,
        uid=caller_uid,
        bucket_key=bucket_key,
        max_requests=effective_max,
        window_seconds=window_seconds,
        now_epoch=now_epoch,
    )

  _run(transaction)


def _validate_safe_id(value: Any, field_name: str) -> str:
  """Validates Firestore/Storage document identifiers against path traversal."""
  if not isinstance(value, str):
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        message=f"'{field_name}' must be a non-empty string.",
    )
  cleaned = value.strip()
  if not cleaned or ".." in cleaned or not _SAFE_ID_RE.match(cleaned):
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        message=f"'{field_name}' contains invalid characters.",
    )
  return cleaned


def _resolve_effective_owner_uid(
    caller_uid: str,
    caller_token: Dict[str, Any],
    requested_owner_uid: Any,
) -> str:
  """Uses the caller's UID for standard users; allows staff to specify an owner UID."""
  if _is_staff_claims(caller_token) and isinstance(requested_owner_uid, str):
    candidate = requested_owner_uid.strip()
    if candidate:
      return _validate_safe_id(candidate, "ownerUserId")
  return caller_uid


def _status_from_fanzine_data(fz_data: Optional[Dict[str, Any]]) -> str:
  """Returns 'published' if the parent fanzine is live, else 'draft'."""
  if fz_data and (
      fz_data.get("isLive") is True or fz_data.get("status") == "live"
  ):
    return "published"
  return "draft"


def _verify_fanzine_write_access(
    db: firestore.Client,
    fanzine_id: str,
    caller_uid: str,
    caller_token: Dict[str, Any],
) -> Tuple[Optional[Dict[str, Any]], bool]:
  """Verifies caller can compile/modify pages for `fanzine_id`.

  - If `fanzines/{fanzine_id}` exists: caller must be owner, editor, curator, or staff.
  - If it does not exist yet (brand-new unsaved draft folio): allowed for the
    authenticated caller, and returns `(None, False)` so callers cannot hijack
    unrelated existing images via a fabricated fanzine ID.
  """
  fz_doc = db.collection("fanzines").document(fanzine_id).get()
  if not fz_doc.exists:
    return None, False

  fz_data = fz_doc.to_dict() or {}
  if _is_staff_claims(caller_token):
    return fz_data, True

  editors = fz_data.get("editors") or []
  curators = fz_data.get("curators") or []
  is_authorized = (
      fz_data.get("ownerId") == caller_uid
      or fz_data.get("editorId") == caller_uid
      or (isinstance(editors, list) and caller_uid in editors)
      or (isinstance(curators, list) and caller_uid in curators)
  )
  if not is_authorized:
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.PERMISSION_DENIED,
        message="You do not have permission to modify this fanzine.",
    )
  return fz_data, True


def _verify_image_write_access(
    db: firestore.Client,
    image_id: str,
    fanzine_id: str,
    caller_uid: str,
    caller_token: Dict[str, Any],
    fanzine_exists_and_authorized: bool,
) -> bool:
  """Verifies caller can write/overwrite `images/{image_id}` and returns whether it exists."""
  img_doc = db.collection("images").document(image_id).get()
  if not img_doc.exists:
    return False

  if _is_staff_claims(caller_token):
    return True

  img_data = img_doc.to_dict() or {}
  is_uploader = (
      img_data.get("uid") == caller_uid
      or img_data.get("uploaderId") == caller_uid
  )
  if is_uploader:
    return True

  used_in = img_data.get("usedInFanzines") or []
  belongs_to_authorized_fanzine = fanzine_exists_and_authorized and (
      img_data.get("folioContext") == fanzine_id
      or (isinstance(used_in, list) and fanzine_id in used_in)
  )
  if belongs_to_authorized_fanzine:
    return True

  raise https_fn.HttpsError(
      code=https_fn.FunctionsErrorCode.PERMISSION_DENIED,
      message="You do not have permission to modify this page image.",
  )


_COMMENT_OPEN_RE = re.compile(
    r"^\{\{\s*(?:COMMENT|REPLY)\s*:\s*([A-Za-z0-9_-]+)(?:\s*\|\s*to\s*=\s*[A-Za-z0-9_-]+)?\s*\}\}$",
    re.IGNORECASE | re.MULTILINE,
)


def _extract_referenced_comment_ids(
    *candidate_lists: Any,
    raw_text: str = "",
) -> List[str]:
  """Collects ordered unique comment IDs from explicit lists and `{{COMMENT}}` / `{{REPLY}}` tags."""
  ordered: List[str] = []
  seen = set()

  def _add(raw_id: Any) -> None:
    if not isinstance(raw_id, str):
      return
    cid = raw_id.strip()
    if cid and _SAFE_HTML_DATA_ID_RE.match(cid) and cid not in seen:
      seen.add(cid)
      ordered.append(cid)

  for cand in candidate_lists:
    if isinstance(cand, list):
      for item in cand:
        _add(item)

  if raw_text:
    for match in _COMMENT_OPEN_RE.finditer(raw_text):
      _add(match.group(1))

  return ordered


def _comments_collection(db: firestore.Client) -> Any:
  return (
      db.collection("artifacts")
      .document("bqopd")
      .collection("public")
      .document("data")
      .collection("comments")
  )


def _stamp_printed_comments_on_page(
    db: firestore.Client,
    comment_ids: List[str],
    *,
    fanzine_id: str,
    fz_data: Optional[Dict[str, Any]],
    image_id: str,
    page_number: Optional[int] = None,
) -> int:
  """Stamps `printStatus='printed'`, `genesisImageId` (if unset), `printedImageIds`,
  and `printAppearances` onto each referenced comment document via Admin SDK."""
  if not comment_ids:
    return 0

  fz_meta = fz_data or {}
  fanzine_title = str(fz_meta.get("title") or "").strip()
  short_code = str(fz_meta.get("shortCode") or "").strip()
  cover_image = str(
      fz_meta.get("gridCoverImage") or fz_meta.get("coverImage") or ""
  ).strip()
  published_date = str(fz_meta.get("publishedDate") or "").strip()

  col = _comments_collection(db)
  stamped = 0
  for cid in comment_ids:
    doc_ref = col.document(cid)
    snap = doc_ref.get()
    if not snap.exists:
      continue

    existing = snap.to_dict() or {}
    existing_genesis = str(existing.get("genesisImageId") or "").strip()
    genesis_image_id = existing_genesis or image_id

    printed_ids: List[str] = [
        str(x).strip()
        for x in (existing.get("printedImageIds") or [])
        if str(x).strip()
    ]
    if image_id not in printed_ids:
      printed_ids.append(image_id)

    appearances: List[Dict[str, Any]] = [
        dict(a)
        for a in (existing.get("printAppearances") or [])
        if isinstance(a, dict)
    ]
    new_entry: Dict[str, Any] = {
        "fanzineId": fanzine_id,
        "fanzineTitle": fanzine_title,
        "shortCode": short_code,
        "coverImage": cover_image,
        "imageId": image_id,
        "pageNumber": page_number,
        "publishedDate": published_date,
        "isGenesis": genesis_image_id == image_id,
    }

    replaced = False
    for idx, app in enumerate(appearances):
      if app.get("fanzineId") == fanzine_id and app.get("imageId") == image_id:
        appearances[idx] = new_entry
        replaced = True
        break
    if not replaced:
      appearances.append(new_entry)

    update_payload: Dict[str, Any] = {
        "printStatus": "printed",
        "genesisImageId": genesis_image_id,
        "printedImageIds": printed_ids,
        "printAppearances": appearances,
    }
    if not existing.get("printedAt"):
      update_payload["printedAt"] = firestore.SERVER_TIMESTAMP

    doc_ref.set(update_payload, merge=True)
    stamped += 1

  return stamped


# ---------------------------------------------------------------------------
# Cloud Functions Callables: Geocoding, Search, and Map Cover
# ---------------------------------------------------------------------------


@https_fn.on_call(secrets=[MAPS_API_KEY])
def geocode_address(req: https_fn.CallableRequest) -> Dict[str, Any]:
  """Server-side verified address geocoding with Firestore caching."""
  caller_uid, caller_token = _require_auth(req)

  data = req.data or {}
  raw_address = data.get("address", "")
  if not isinstance(raw_address, str) or not raw_address.strip():
    raise https_fn.HttpsError(
        https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        "An 'address' string parameter is required.",
    )
  clean_address = raw_address.strip()
  if len(clean_address) > MAX_GEOCODE_ADDRESS_CHARS:
    raise https_fn.HttpsError(
        https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        f"'address' must be {MAX_GEOCODE_ADDRESS_CHARS} characters or fewer.",
    )

  db = firestore.client()
  _enforce_rate_limit(
      caller_uid,
      caller_token,
      "geocode_address",
      max_requests=30,
      window_seconds=60,
      db=db,
  )

  res = resolve_or_cache_geocode(
      clean_address, db=db, api_key=get_maps_api_key()
  )
  if res:
    return {
        "status": "success",
        **res,
    }

  return {
      "status": "error",
      "message": (
          f"Could not resolve geographic coordinates for '{clean_address}'."
      ),
  }


@https_fn.on_call()
def query_nearest_letters(req: https_fn.CallableRequest) -> Dict[str, Any]:
  """Queries and returns the closest N historical letters to target (lat, lng).

  Reads exclusively from pre-indexed spatial data (Ring 1, Ring 2, and broad
  letter queries) without any synchronous outbound HTTP geocoding calls.
  Uses inscribed-circle boundary checks so rectangular geohash rings never
  exclude closer East-West letters in favor of farther North-South letters.
  """
  caller_uid, caller_token = _require_auth(req)

  data = req.data or {}
  try:
    target_lat = float(data.get("lat"))
    target_lng = float(data.get("lng"))
  except (TypeError, ValueError):
    raise https_fn.HttpsError(
        https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        "Valid numeric 'lat' and 'lng' parameters are required.",
    )
  if not (-90.0 <= target_lat <= 90.0 and -180.0 <= target_lng <= 180.0):
    raise https_fn.HttpsError(
        https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        "'lat' and 'lng' must be valid geographic coordinates.",
    )

  try:
    limit = int(data.get("limit", 20))
    max_radius = float(data.get("max_radius_miles", 5000.0))
  except (TypeError, ValueError):
    raise https_fn.HttpsError(
        https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        "'limit' and 'max_radius_miles' must be numeric.",
    )
  limit = max(1, min(limit, 480))
  max_radius = max(0.0, min(max_radius, 25000.0))

  db = firestore.client()
  _enforce_rate_limit(
      caller_uid,
      caller_token,
      "query_nearest_letters",
      max_requests=30,
      window_seconds=60,
      db=db,
  )
  comments_col = (
      db.collection("artifacts")
      .document("bqopd")
      .collection("public")
      .document("data")
      .collection("comments")
  )

  center_gh = encode_geohash(target_lat, target_lng, 6)
  seen_ids = set()
  candidate_letters: List[Dict[str, Any]] = []

  # Ring 1: Precision 3 cells (~156km x 156km each; 3x3 grid covers ~200-300 mi across)
  p3_prefix = center_gh[:3]
  p3_neighbors = get_geohash_neighbors(p3_prefix)
  p3_docs = comments_col.where(
      filter=firestore.FieldFilter("geo.geohash_3", "in", p3_neighbors)
  ).stream()

  for doc in p3_docs:
    doc_id = doc.id
    seen_ids.add(doc_id)
    doc_data = doc.to_dict() or {}
    if doc_data.get("printStatus", "printed") != "printed":
      continue
    geo = doc_data.get("geo") or {}
    l_lat = geo.get("lat")
    l_lng = geo.get("lng")
    if l_lat is not None and l_lng is not None:
      dist = haversine_miles(target_lat, target_lng, float(l_lat), float(l_lng))
      if dist <= max_radius:
        doc_data["_id"] = doc_id
        doc_data["_calculatedDistanceMiles"] = round(dist, 2)
        candidate_letters.append(doc_data)

  # Only skip Ring 2 if we already have >= `limit` letters strictly inside Ring 1's
  # inscribed circle (so no closer letter could possibly sit just outside Ring 1's edges).
  safe_p3_radius = min(
      max_radius,
      min_distance_to_ring_boundary_miles(target_lat, target_lng, p3_prefix),
  )
  guaranteed_in_p3 = sum(
      1
      for c in candidate_letters
      if c.get("_calculatedDistanceMiles", 999999.0) <= safe_p3_radius
  )

  # Ring 2: Precision 2 cells (~1250km each)
  p2_prefix = center_gh[:2]
  if guaranteed_in_p3 < limit:
    p2_neighbors = get_geohash_neighbors(p2_prefix)
    p2_docs = comments_col.where(
        filter=firestore.FieldFilter("geo.geohash_2", "in", p2_neighbors)
    ).stream()

    for doc in p2_docs:
      doc_id = doc.id
      if doc_id in seen_ids:
        continue
      seen_ids.add(doc_id)
      doc_data = doc.to_dict() or {}
      if doc_data.get("printStatus", "printed") != "printed":
        continue
      geo = doc_data.get("geo") or {}
      l_lat = geo.get("lat")
      l_lng = geo.get("lng")
      if l_lat is not None and l_lng is not None:
        dist = haversine_miles(
            target_lat, target_lng, float(l_lat), float(l_lng)
        )
        if dist <= max_radius:
          doc_data["_id"] = doc_id
          doc_data["_calculatedDistanceMiles"] = round(dist, 2)
          candidate_letters.append(doc_data)

  # Ring 3: Broad query over pre-indexed letter comments if Ring 1 + Ring 2 still
  # haven't guaranteed `limit` letters within Ring 2's inscribed circle.
  safe_p2_radius = min(
      max_radius,
      min_distance_to_ring_boundary_miles(target_lat, target_lng, p2_prefix),
  )
  guaranteed_in_p2 = sum(
      1
      for c in candidate_letters
      if c.get("_calculatedDistanceMiles", 999999.0) <= safe_p2_radius
  )

  if len(candidate_letters) < limit or guaranteed_in_p2 < limit:
    broad_docs = (
        comments_col.where(
            filter=firestore.FieldFilter("sourceType", "==", "letter_column")
        )
        .limit(max(500, limit * 2))
        .stream()
    )

    for doc in broad_docs:
      doc_id = doc.id
      if doc_id in seen_ids:
        continue
      seen_ids.add(doc_id)
      doc_data = doc.to_dict() or {}
      if doc_data.get("printStatus", "printed") != "printed":
        continue
      geo = doc_data.get("geo") or {}
      l_lat = geo.get("lat")
      l_lng = geo.get("lng")

      if l_lat is not None and l_lng is not None:
        dist = haversine_miles(
            target_lat, target_lng, float(l_lat), float(l_lng)
        )
        if dist <= max_radius:
          doc_data["_id"] = doc_id
          doc_data["_calculatedDistanceMiles"] = round(dist, 2)
          candidate_letters.append(doc_data)

  candidate_letters.sort(
      key=lambda item: item.get("_calculatedDistanceMiles", 999999.0)
  )
  results = candidate_letters[:limit]

  return {
      "status": "success",
      "target": {"lat": target_lat, "lng": target_lng},
      "count": len(results),
      "letters": results,
  }


def _build_static_map_url(
    *,
    api_key: str,
    width: int,
    height: int,
    scale: int,
    markers: List[Dict[str, Any]],
    max_url_length: int = 7800,
) -> str:
  """Builds a Google Maps Static API URL with grouped markers under safe URL length limits."""
  base_parts = [
      f"size={width}x{height}",
      f"scale={scale}",
      "maptype=roadmap",
      f"key={urllib.parse.quote(api_key, safe='')}",
  ]
  base_url = f"https://maps.googleapis.com/maps/api/staticmap?{'&'.join(base_parts)}"

  center_coords: List[str] = []
  letter_coords: List[str] = []

  for m in markers[:200]:
    if not isinstance(m, dict):
      continue
    lat = m.get("lat")
    lng = m.get("lng")
    if lat is None or lng is None:
      continue
    try:
      lat_f = float(lat)
      lng_f = float(lng)
    except (TypeError, ValueError):
      continue
    if not (-90.0 <= lat_f <= 90.0 and -180.0 <= lng_f <= 180.0):
      continue
    coord_str = f"{lat_f:.6f},{lng_f:.6f}"
    if bool(m.get("isCenter", False)):
      center_coords.append(coord_str)
    else:
      letter_coords.append(coord_str)

  url = base_url
  if center_coords:
    center_param = "markers=color:0xd32f2f%7Csize:mid%7C" + "%7C".join(center_coords)
    if len(url) + 1 + len(center_param) <= max_url_length:
      url += "&" + center_param

  if letter_coords:
    prefix = "&markers=color:0xea4335%7Csize:small"
    if len(url) + len(prefix) + 25 <= max_url_length:
      url += prefix
      for coord in letter_coords:
        segment = "%7C" + coord
        if len(url) + len(segment) > max_url_length:
          break
        url += segment

  return url


@https_fn.on_call(secrets=[MAPS_API_KEY])
def fetch_static_map(req: https_fn.CallableRequest) -> Dict[str, Any]:
  """Fetches an official Google Maps Static API image server-side."""
  caller_uid, caller_token = _require_auth(req)

  data = req.data or {}
  markers = data.get("markers", [])
  if not isinstance(markers, list):
    raise https_fn.HttpsError(
        https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        "'markers' must be a list.",
    )
  try:
    width = max(1, min(int(data.get("width", 400)), 2048))
    height = max(1, min(int(data.get("height", 640)), 2048))
    scale = max(1, min(int(data.get("scale", 2)), 2))
  except (TypeError, ValueError):
    raise https_fn.HttpsError(
        https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        "'width', 'height', and 'scale' must be valid integers.",
    )

  api_key = get_maps_api_key()
  if not api_key:
    raise https_fn.HttpsError(
        https_fn.FunctionsErrorCode.FAILED_PRECONDITION,
        "Google Maps API key is not configured on the server.",
    )

  _enforce_rate_limit(
      caller_uid,
      caller_token,
      "fetch_static_map",
      max_requests=20,
      window_seconds=60,
  )

  url = _build_static_map_url(
      api_key=api_key,
      width=width,
      height=height,
      scale=scale,
      markers=markers,
  )

  try:
    req_obj = urllib.request.Request(
        url,
        headers={
            "User-Agent": "bqopd-web/1.0",
            "Accept": "image/png,image/*",
        },
    )
    with urllib.request.urlopen(req_obj, timeout=12) as response:
      raw_bytes = response.read(MAX_REMOTE_IMAGE_BYTES + 1)
      if len(raw_bytes) > MAX_REMOTE_IMAGE_BYTES:
        raise ValueError("Static map response exceeded maximum size.")
      b64_str = base64.b64encode(raw_bytes).decode("utf-8")
      return {
          "status": "success",
          "data_url": f"data:image/png;base64,{b64_str}",
      }
  except Exception as e:
    safe_err = _redact_secrets(e)
    print(f"[fetch_static_map error]: {safe_err}")
    return {
        "status": "error",
        "message": "Failed to fetch static map image.",
    }


# ---------------------------------------------------------------------------
# Cloud Functions Callables: Heavy Server-Side Layout & WebP Compilation
# ---------------------------------------------------------------------------


@https_fn.on_call(memory=2048, timeout_sec=300, cpu=2)
def compile_publisher_folio(req: https_fn.CallableRequest) -> Dict[str, Any]:
  """Compiles multi-page publisher folios into 2000x3200 plates.

  Renders pages directly from deterministic PageDisplayList drawing command trees
  (or legacy markdown), generates 3-size WebP binaries with multithreaded uploads,
  streams them to Cloud Storage with 2 vCPUs and 2048MB RAM, and registers Firestore records
  with pre-rendered static HTML (`text_html`).
  """
  caller_uid, caller_token = _require_auth(req)

  data = req.data or {}
  fanzine_id = _validate_safe_id(data.get("fanzineId"), "fanzineId")
  full_text = data.get("fullText", "")
  display_list_raw = data.get("displayList")
  owner_user_id = _resolve_effective_owner_uid(
      caller_uid, caller_token, data.get("ownerUserId")
  )
  template_id = data.get("templateId", "basic_text")
  start_page_number = int(data.get("startPageNumber", 1))

  if isinstance(full_text, str) and len(full_text.encode("utf-8")) > MAX_FOLIO_FULL_TEXT_BYTES:
    raise https_fn.HttpsError(
        https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        f"'fullText' exceeds maximum {MAX_FOLIO_FULL_TEXT_BYTES} byte limit.",
    )
  if isinstance(display_list_raw, str) and len(display_list_raw.encode("utf-8")) > MAX_DISPLAY_LIST_BYTES:
    raise https_fn.HttpsError(
        https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        "'displayList' exceeds maximum payload size.",
    )

  display_list: Dict[str, Any] = {}
  if display_list_raw:
    if isinstance(display_list_raw, str):
      try:
        parsed_dl = json.loads(display_list_raw)
        display_list = parsed_dl if isinstance(parsed_dl, dict) else {}
      except Exception:
        display_list = {}
    elif isinstance(display_list_raw, dict):
      display_list = display_list_raw
    dl_pages = display_list.get("pages", [])
    if isinstance(dl_pages, list) and len(dl_pages) > MAX_FOLIO_COMPILE_PAGES:
      raise https_fn.HttpsError(
          https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
          f"Cannot compile more than {MAX_FOLIO_COMPILE_PAGES} pages per request.",
      )
  elif not (isinstance(full_text, str) and full_text.strip()):
    raise https_fn.HttpsError(
        https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        "Either 'displayList' or non-empty 'fullText' must be provided.",
    )

  db = firestore.client()
  bucket = storage.bucket()
  fz_data, _ = _verify_fanzine_write_access(
      db, fanzine_id, caller_uid, caller_token
  )
  _enforce_rate_limit(
      caller_uid,
      caller_token,
      "compile_publisher_folio",
      max_requests=10,
      window_seconds=60,
      db=db,
  )
  image_status = _status_from_fanzine_data(fz_data)

  # 1. Primary: Use pre-calculated PageDisplayList from Dart layout engine
  pages_and_text: List[Tuple[Image.Image, str, str]] = []
  if display_list_raw:
    pages_and_text = rasterize_display_list(display_list)
  else:
    raw_pages = render_publisher_pages_internal(full_text)
    if len(raw_pages) > MAX_FOLIO_COMPILE_PAGES:
      raise https_fn.HttpsError(
          https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
          f"Cannot compile more than {MAX_FOLIO_COMPILE_PAGES} pages per request.",
      )
    pages_and_text = [(canvas, text, "") for canvas, text in raw_pages]

  if not pages_and_text:
    return {"status": "success", "count": 0, "pages": []}

  display_pages_raw = (
      display_list.get("pages", [])
      if display_list_raw and isinstance(display_list, dict)
      else []
  )

  now_ms = int(time.time() * 1000)

  def _process_and_upload_page(
      task: Tuple[int, Image.Image, str, str],
  ) -> Tuple[int, Dict[str, Any]]:
    i, canvas, page_text, page_html = task
    page_num = start_page_number + i
    page_image_id = f"folio_text_page_{now_ms}_{page_num}"
    page_id = f"page_{now_ms}_{page_num}"
    short_code = generate_shortcode()
    storage_prefix = (
        f"uploads/{owner_user_id}/folio_assets/{fanzine_id}/{page_image_id}"
    )

    dl_page_dict = (
        display_pages_raw[i]
        if i < len(display_pages_raw) and isinstance(display_pages_raw[i], dict)
        else {}
    )
    page_comment_ids = _extract_referenced_comment_ids(
        dl_page_dict.get("referencedCommentIds"),
        raw_text=page_text,
    )

    orig_url, list_url, grid_url = upload_three_webp_scales(
        canvas=canvas,
        bucket=bucket,
        storage_prefix=storage_prefix,
        token=page_image_id,
    )

    image_metadata = {
        "uid": owner_user_id,
        "uploaderId": owner_user_id,
        "type": "template",
        "templateId": template_id,
        "status": image_status,
        "text": page_text,
        "text_corrected": page_text,
        "text_linked": page_text,
        "text_html": page_html,
        "referencedCommentIds": page_comment_ids,
        "title": f"Letters Page {page_num}",
        "isGenerated": True,
        "width": PAGE_WIDTH,
        "height": PAGE_HEIGHT,
        "aspectRatio": 0.625,
        "is5x8": True,
        "shortCode": short_code,
        "folioContext": fanzine_id,
        "usedInFanzines": [fanzine_id],
        "fileUrl": orig_url,
        "listUrl": list_url,
        "gridUrl": grid_url,
        "timestamp": firestore.SERVER_TIMESTAMP,
    }
    db.collection("images").document(page_image_id).set(
        image_metadata, merge=True
    )

    if page_comment_ids and image_status == "published":
      _stamp_printed_comments_on_page(
          db,
          page_comment_ids,
          fanzine_id=fanzine_id,
          fz_data=fz_data,
          image_id=page_image_id,
          page_number=page_num,
      )

    return i, {
        "id": page_id,
        "pageNumber": page_num,
        "imageId": page_image_id,
        "imageUrl": orig_url,
        "gridUrl": grid_url,
        "listUrl": list_url,
        "status": "ready",
        "templateId": template_id,
        "width": PAGE_WIDTH,
        "height": PAGE_HEIGHT,
        "is5x8": True,
        "text": page_text,
        "text_html": page_html,
        "textHtml": page_html,
        "referencedCommentIds": page_comment_ids,
    }

  tasks = [
      (i, canvas, page_text, page_html)
      for i, (canvas, page_text, page_html) in enumerate(pages_and_text)
  ]
  worker_count = min(8, len(tasks)) if tasks else 1

  with ThreadPoolExecutor(max_workers=worker_count) as executor:
    results = list(executor.map(_process_and_upload_page, tasks))

  results.sort(key=lambda r: r[0])
  output_pages = [page_dict for _, page_dict in results]

  return {
      "status": "success",
      "fanzineId": fanzine_id,
      "count": len(output_pages),
      "pages": output_pages,
  }


@https_fn.on_call(memory=512, timeout_sec=120)
def compile_publisher_page(req: https_fn.CallableRequest) -> Dict[str, Any]:
  """Re-compiles a single 2000x3200 page from display commands or markdown and uploads WebP scales.

  Supports non-destructive in-place updates (`isUpdate=True`) that merge updated
  visual/text fields and `sheetHash` without clobbering existing social counters,
  shortcodes, or creation timestamps on `images/{imageId}`.
  """
  caller_uid, caller_token = _require_auth(req)

  data = req.data or {}
  fanzine_id = _validate_safe_id(data.get("fanzineId"), "fanzineId")
  image_id = _validate_safe_id(data.get("imageId"), "imageId")
  text = data.get("text", "")
  sheet_data = data.get("sheet") or data.get("pageSheet")
  display_list_raw = data.get("displayList")
  owner_user_id = _resolve_effective_owner_uid(
      caller_uid, caller_token, data.get("ownerUserId")
  )
  template_id = data.get("templateId", "basic_text")
  is_update = bool(data.get("isUpdate", True))
  sheet_hash = data.get("sheetHash")
  short_code_param = data.get("shortCode") or data.get("shortcode")
  title_param = data.get("title")
  page_number_param = data.get("pageNumber")

  if isinstance(text, str) and len(text.encode("utf-8")) > MAX_FOLIO_FULL_TEXT_BYTES:
    raise https_fn.HttpsError(
        https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        f"'text' exceeds maximum {MAX_FOLIO_FULL_TEXT_BYTES} byte limit.",
    )
  if isinstance(display_list_raw, str) and len(display_list_raw.encode("utf-8")) > MAX_DISPLAY_LIST_BYTES:
    raise https_fn.HttpsError(
        https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        "'displayList' exceeds maximum payload size.",
    )

  db = firestore.client()
  bucket = storage.bucket()
  fz_data, fz_exists = _verify_fanzine_write_access(
      db, fanzine_id, caller_uid, caller_token
  )
  doc_exists = _verify_image_write_access(
      db, image_id, fanzine_id, caller_uid, caller_token, fz_exists
  )
  _enforce_rate_limit(
      caller_uid,
      caller_token,
      "compile_publisher_page",
      max_requests=60,
      window_seconds=60,
      db=db,
  )
  image_status = _status_from_fanzine_data(fz_data)

  # 1. Check for structured sheet payload
  page_html = ""
  extracted_text = ""
  dl_first_page: Dict[str, Any] = {}
  if sheet_data:
    if isinstance(sheet_data, str):
      try:
        sheet_data = json.loads(sheet_data)
      except Exception:
        sheet_data = {}
    if isinstance(sheet_data, dict) and not sheet_hash:
      sheet_hash = sheet_data.get("sheetHash")
    canvas, extracted_text, page_html = rasterize_display_sheet(sheet_data)
  elif display_list_raw:
    if isinstance(display_list_raw, str):
      try:
        dl = json.loads(display_list_raw)
      except Exception:
        dl = {}
    else:
      dl = display_list_raw
    if isinstance(dl, dict):
      dl_pages = dl.get("pages", [])
      if dl_pages and isinstance(dl_pages[0], dict):
        dl_first_page = dl_pages[0]
        if not sheet_hash:
          sheet_hash = dl_first_page.get("sheetHash")
    pages = rasterize_display_list(dl)
    if pages:
      canvas, extracted_text, page_html = pages[0]
    else:
      canvas = init_page_canvas()[0]
  elif text and text.strip():
    pages = render_publisher_pages_internal(text)
    if pages:
      canvas, extracted_text = pages[0]
    else:
      canvas = init_page_canvas()[0]
  else:
    canvas = init_page_canvas()[0]

  resolved_text = text if text else extracted_text
  referenced_comment_ids = _extract_referenced_comment_ids(
      data.get("referencedCommentIds"),
      sheet_data.get("referencedCommentIds") if isinstance(sheet_data, dict) else None,
      dl_first_page.get("referencedCommentIds") if dl_first_page else None,
      raw_text=resolved_text or "",
  )

  storage_prefix = f"uploads/{owner_user_id}/folio_assets/{fanzine_id}/{image_id}"

  orig_url, list_url, grid_url = upload_three_webp_scales(
      canvas=canvas,
      bucket=bucket,
      storage_prefix=storage_prefix,
      token=image_id,
  )

  doc_ref = db.collection("images").document(image_id)

  image_updates: Dict[str, Any] = {
      "fileUrl": orig_url,
      "listUrl": list_url,
      "gridUrl": grid_url,
      "status": image_status,
      "referencedCommentIds": referenced_comment_ids,
      "updatedAt": firestore.SERVER_TIMESTAMP,
  }
  if sheet_hash:
    image_updates["sheetHash"] = str(sheet_hash)
  if page_html:
    image_updates["text_html"] = page_html
  if resolved_text is not None:
    image_updates["text"] = resolved_text
    image_updates["text_corrected"] = resolved_text
    image_updates["text_linked"] = resolved_text

  # Only set initial creation/identity fields when creating a brand-new image document.
  # Never overwrite shortcode, createdAt, likesCount, commentsCount, viewsCount, ownerId, or tags on existing docs.
  if not is_update and not doc_exists:
    resolved_short_code = (
        str(short_code_param).strip()
        if short_code_param
        else generate_shortcode()
    )
    resolved_title = (
        str(title_param).strip()
        if title_param
        else (
            f"Page {page_number_param}"
            if page_number_param is not None
            else "Generated Page"
        )
    )
    image_updates.update({
        "uid": owner_user_id,
        "uploaderId": owner_user_id,
        "type": "template",
        "templateId": template_id,
        "title": resolved_title,
        "isGenerated": True,
        "width": PAGE_WIDTH,
        "height": PAGE_HEIGHT,
        "aspectRatio": 0.625,
        "is5x8": True,
        "shortCode": resolved_short_code,
        "folioContext": fanzine_id,
        "usedInFanzines": [fanzine_id],
        "timestamp": firestore.SERVER_TIMESTAMP,
        "createdAt": firestore.SERVER_TIMESTAMP,
    })

  doc_ref.set(
      image_updates,
      merge=True,
  )

  resolved_page_number: Optional[int] = None
  if page_number_param is not None:
    try:
      resolved_page_number = int(page_number_param)
    except (TypeError, ValueError):
      resolved_page_number = None
  elif isinstance(sheet_data, dict) and sheet_data.get("pageNumber") is not None:
    try:
      resolved_page_number = int(sheet_data.get("pageNumber"))
    except (TypeError, ValueError):
      resolved_page_number = None

  if referenced_comment_ids and (
      image_status == "published" or bool(data.get("stampComments", False))
  ):
    _stamp_printed_comments_on_page(
        db,
        referenced_comment_ids,
        fanzine_id=fanzine_id,
        fz_data=fz_data,
        image_id=image_id,
        page_number=resolved_page_number,
    )

  return {
      "status": "success",
      "fileUrl": orig_url,
      "listUrl": list_url,
      "gridUrl": grid_url,
      "text_html": page_html,
      "sheetHash": sheet_hash,
      "referencedCommentIds": referenced_comment_ids,
  }


@https_fn.on_call(memory=256, timeout_sec=60)
def sync_fanzine_printed_comments(req: https_fn.CallableRequest) -> Dict[str, Any]:
  """Stamps all comments referenced across a published fanzine's pages as printed.

  Called when a draft fanzine transitions to live (`isLive=True`), or after editing
  pages, so `printStatus='printed'`, `genesisImageId`, `printedImageIds`, and
  `printAppearances` are updated via Admin SDK.
  """
  caller_uid, caller_token = _require_auth(req)

  data = req.data or {}
  fanzine_id = _validate_safe_id(data.get("fanzineId"), "fanzineId")

  db = firestore.client()
  fz_data, fz_exists = _verify_fanzine_write_access(
      db, fanzine_id, caller_uid, caller_token
  )
  if not fz_exists or _status_from_fanzine_data(fz_data) != "published":
    return {
        "status": "skipped",
        "reason": "fanzine_not_live",
        "fanzineId": fanzine_id,
        "stampedCommentCount": 0,
    }

  pages_snap = (
      db.collection("fanzines").document(fanzine_id).collection("pages").stream()
  )
  total_stamped = 0
  pages_scanned = 0

  for page_doc in pages_snap:
    p_data = page_doc.to_dict() or {}
    img_id = str(p_data.get("imageId") or "").strip()
    if not img_id or not _SAFE_HTML_DATA_ID_RE.match(img_id):
      continue
    pages_scanned += 1

    raw_page_num = p_data.get("pageNumber")
    try:
      page_num = int(raw_page_num) if raw_page_num is not None else None
    except (TypeError, ValueError):
      page_num = None

    img_snap = db.collection("images").document(img_id).get()
    img_data = img_snap.to_dict() if img_snap.exists else {}
    img_data = img_data or {}

    comment_ids = _extract_referenced_comment_ids(
        p_data.get("referencedCommentIds"),
        img_data.get("referencedCommentIds"),
        raw_text=str(p_data.get("text") or img_data.get("text") or ""),
    )
    if not comment_ids:
      continue

    if img_snap.exists and img_data.get("referencedCommentIds") != comment_ids:
      db.collection("images").document(img_id).set(
          {"referencedCommentIds": comment_ids},
          merge=True,
      )

    total_stamped += _stamp_printed_comments_on_page(
        db,
        comment_ids,
        fanzine_id=fanzine_id,
        fz_data=fz_data,
        image_id=img_id,
        page_number=page_num,
    )

  return {
      "status": "success",
      "fanzineId": fanzine_id,
      "pagesScanned": pages_scanned,
      "stampedCommentCount": total_stamped,
  }


@https_fn.on_call(memory=512, timeout_sec=120, secrets=[MAPS_API_KEY])
def compile_map_cover(req: https_fn.CallableRequest) -> Dict[str, Any]:
  """Generates an illustrated 2000x3200 Google Maps cover page with radial markers and QR code.

  Uploads 3 WebP sizes directly to Cloud Storage and registers the image record.
  """
  caller_uid, caller_token = _require_auth(req)

  data = req.data or {}
  fanzine_id = _validate_safe_id(data.get("fanzineId"), "fanzineId")
  owner_user_id = _resolve_effective_owner_uid(
      caller_uid, caller_token, data.get("ownerUserId")
  )
  center = data.get("center", {})
  letters = data.get("letters", [])
  short_code = data.get("shortCode") or generate_shortcode()

  db = firestore.client()
  bucket = storage.bucket()
  fz_data, fz_exists = _verify_fanzine_write_access(
      db, fanzine_id, caller_uid, caller_token
  )
  cover_image_id = f"map_cover_{fanzine_id}_1"
  _verify_image_write_access(
      db, cover_image_id, fanzine_id, caller_uid, caller_token, fz_exists
  )
  _enforce_rate_limit(
      caller_uid,
      caller_token,
      "compile_map_cover",
      max_requests=15,
      window_seconds=60,
      db=db,
  )
  image_status = _status_from_fanzine_data(fz_data)
  api_key = get_maps_api_key()

  markers_payload: List[Dict[str, Any]] = []
  if isinstance(center, dict) and center.get("lat") is not None and center.get("lng") is not None:
    try:
      markers_payload.append({
          "lat": float(center["lat"]),
          "lng": float(center["lng"]),
          "isCenter": True,
      })
    except (TypeError, ValueError):
      pass

  for l in (letters if isinstance(letters, list) else [])[:200]:
    if not isinstance(l, dict):
      continue
    lat = l.get("lat")
    lng = l.get("lng")
    if lat is not None and lng is not None:
      try:
        markers_payload.append({
            "lat": float(lat),
            "lng": float(lng),
            "isCenter": False,
        })
      except (TypeError, ValueError):
        continue

  if not api_key:
    return {
        "status": "error",
        "message": "Google Maps API key is not configured on the server.",
    }

  static_map_url = _build_static_map_url(
      api_key=api_key,
      width=400,
      height=640,
      scale=2,
      markers=markers_payload,
  )
  map_img = download_remote_image(static_map_url, timeout=15, allow_maps=True)
  if map_img is None:
    return {
        "status": "error",
        "message": "Failed to fetch static map image from Google Maps.",
    }

  # Initialize 2000x3200 plate and scale the 5:8 (800x1280) Google Static Map
  cover_canvas = Image.new(
      "RGB", (PAGE_WIDTH, PAGE_HEIGHT), color=(229, 227, 223)
  )
  resized_map = map_img.resize(
      (PAGE_WIDTH, PAGE_HEIGHT), Image.Resampling.LANCZOS
  )
  cover_canvas.paste(resized_map, (0, 0))

  cover_ctx = ImageDraw.Draw(cover_canvas)
  cover_ctx.rectangle(
      [5, 5, PAGE_WIDTH - 6, PAGE_HEIGHT - 6], outline=(0, 0, 0), width=11
  )

  # Render bottom-left QR code overlay pointing to https://bqopd.com/<short_code>
  draw_cover_qr_overlay(cover_canvas, short_code)

  storage_prefix = f"fanzines/{fanzine_id}"
  orig_url, list_url, grid_url = upload_three_webp_scales(
      canvas=cover_canvas,
      bucket=bucket,
      storage_prefix=storage_prefix,
      token=cover_image_id,
  )

  cover_title = str(
      data.get("title") or f"Letters near {center.get('address', '')}"
  )[:300]
  center_addr = str(center.get("address", "") or "")[:300]
  escaped_cover_title = html.escape(cover_title, quote=True)
  escaped_center_addr = html.escape(center_addr, quote=True)
  cover_text = f"Map Cover: {cover_title}\nCenter: {center_addr}\nLetters: {len(letters)}"
  cover_html = (
      f"<div class=\"map-cover-text\">"
      f"<h1 style=\"font-family: 'Anton', sans-serif; font-size: 26px; text-transform: uppercase; margin-bottom: 8px;\">{escaped_cover_title}</h1>"
      f"<p style=\"font-family: 'Arimo', sans-serif; font-size: 14px; color: #475569; margin: 0 0 16px 0;\"><strong>Center:</strong> {escaped_center_addr}</p>"
      f"<p style=\"font-family: 'Arimo', sans-serif; font-size: 13px; color: #64748b; margin: 0;\"><strong>Archival Radius:</strong> {len(letters)} historical letters found radiating from this location.</p>"
      f"</div>"
  )

  cover_metadata = {
      "uid": owner_user_id,
      "uploaderId": owner_user_id,
      "type": "template",
      "templateId": "map_cover",
      "status": image_status,
      "title": "Map Cover",
      "isGenerated": True,
      "width": PAGE_WIDTH,
      "height": PAGE_HEIGHT,
      "aspectRatio": 0.625,
      "is5x8": True,
      "shortCode": short_code,
      "folioContext": fanzine_id,
      "usedInFanzines": [fanzine_id],
      "fileUrl": orig_url,
      "listUrl": list_url,
      "gridUrl": grid_url,
      "text": cover_text,
      "text_html": cover_html,
      "timestamp": firestore.SERVER_TIMESTAMP,
  }
  db.collection("images").document(cover_image_id).set(
      cover_metadata, merge=True
  )

  cover_page = {
      "id": f"{fanzine_id}_page_1",
      "pageNumber": 1,
      "imageId": cover_image_id,
      "imageUrl": orig_url,
      "gridUrl": grid_url,
      "listUrl": list_url,
      "templateId": "map_cover",
      "width": PAGE_WIDTH,
      "height": PAGE_HEIGHT,
      "is5x8": True,
      "status": "ready",
      "text": cover_text,
      "text_html": cover_html,
      "textHtml": cover_html,
  }

  return {
      "status": "success",
      "fanzineId": fanzine_id,
      "coverPage": cover_page,
  }


@https_fn.on_call()
def set_user_roles(req: https_fn.CallableRequest) -> Dict[str, Any]:
  """Assigns independent capability roles to a user via Auth Custom Claims.

  Requires caller to possess admin custom claim (`req.auth.token['admin'] == True`).
  Updates:
  1. Firebase Auth custom claims on the target user
  2. The `roles/{uid}` Firestore document mirror (for Settings UI display)
  3. The append-only `audit_log` collection
  """
  caller_uid, caller_token = _require_auth(req, require_verified=False)
  if not caller_token.get("admin"):
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.PERMISSION_DENIED,
        message="Caller must possess the admin role.",
    )

  data = req.data or {}
  target_uid = (data.get("uid") or "").strip()
  if not target_uid:
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        message="Target uid is required.",
    )

  raw_roles = data.get("roles")
  if not isinstance(raw_roles, dict):
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        message="'roles' must be a map of role_name -> boolean.",
    )

  # Fetch existing claims so we don't accidentally wipe unrelated claims
  try:
    user = auth.get_user(target_uid)
  except Exception as e:
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.NOT_FOUND,
        message=f"User '{target_uid}' not found in Firebase Auth: {e}",
    )

  existing_claims = dict(user.custom_claims or {})
  new_claims = dict(existing_claims)

  roles_mirror_update: Dict[str, Any] = {}
  for role_name, enabled in raw_roles.items():
    if role_name not in ALLOWED_ROLES:
      continue
    is_active = bool(enabled)
    new_claims[role_name] = is_active
    roles_mirror_update[role_name] = is_active

  # 1. Update Auth Custom Claims
  auth.set_custom_user_claims(target_uid, new_claims)

  # 2. Update roles/{uid} mirror in Firestore
  db = firestore.client()
  roles_mirror_update["updatedAt"] = firestore.SERVER_TIMESTAMP
  roles_mirror_update["updatedBy"] = caller_uid
  db.collection("roles").document(target_uid).set(
      roles_mirror_update, merge=True
  )

  # 3. Write append-only audit log
  db.collection("audit_log").add({
      "action": "set_user_roles",
      "actor": caller_uid,
      "target": target_uid,
      "roleUpdates": raw_roles,
      "resultingClaims": {k: new_claims.get(k, False) for k in ALLOWED_ROLES},
      "timestamp": firestore.SERVER_TIMESTAMP,
  })

  return {
      "status": "success",
      "uid": target_uid,
      "roles": {k: new_claims.get(k, False) for k in ALLOWED_ROLES},
  }


# ---------------------------------------------------------------------------
# Self-Service Account Deletion (Step 16A)
# ---------------------------------------------------------------------------

RECENT_AUTH_MAX_AGE_SECONDS = 900  # 15 minutes


def _require_recent_auth(
    req: https_fn.CallableRequest,
    max_age_seconds: int = RECENT_AUTH_MAX_AGE_SECONDS,
) -> Tuple[str, Dict[str, Any]]:
  """Requires a registered caller whose auth_time is within `max_age_seconds`."""
  uid, token = _require_auth(req, require_verified=False)
  auth_time = token.get("auth_time")
  now = time.time()
  if (
      not isinstance(auth_time, (int, float))
      or isinstance(auth_time, bool)
      or auth_time <= 0
      or (now - float(auth_time)) > max_age_seconds
  ):
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.FAILED_PRECONDITION,
        message=(
            "Recent sign-in required. Please re-authenticate before deleting"
            " your account."
        ),
    )
  return uid, token


def _extract_storage_path_from_url(url: Any, bucket_name: str = "") -> Optional[str]:
  """Extracts the object path from a Firebase Storage download or GCS URL."""
  if not isinstance(url, str) or not url.strip():
    return None
  raw = url.strip()
  try:
    parsed = urllib.parse.urlparse(raw)
  except Exception:
    return None

  host = (parsed.hostname or "").lower()
  path = parsed.path or ""
  if host == "firebasestorage.googleapis.com" and "/o/" in path:
    encoded_obj = path.split("/o/", 1)[1]
    return urllib.parse.unquote(encoded_obj).lstrip("/")
  if host == "storage.googleapis.com":
    trimmed = path.lstrip("/")
    if bucket_name and trimmed.startswith(f"{bucket_name}/"):
      return trimmed[len(bucket_name) + 1 :]
    if "/" in trimmed:
      return trimmed.split("/", 1)[1]
  return None


def _recursive_delete_doc(
    db: firestore.Client,
    doc_ref: Any,
    batch_limit: int = 400,
) -> int:
  """Deletes a document and all nested subcollections (including virtual parents)."""
  deleted = 0
  for subcol in doc_ref.collections():
    child_refs = (
        list(subcol.list_documents())
        if hasattr(subcol, "list_documents")
        else [s.reference for s in subcol.stream()]
    )
    for child_ref in child_refs:
      deleted += _recursive_delete_doc(db, child_ref, batch_limit=batch_limit)
  if doc_ref.get().exists:
    doc_ref.delete()
    deleted += 1
  return deleted


def _decrement_profile_counter(
    db: firestore.Client,
    profile_id: str,
    field_name: str,
) -> None:
  """Decrements followerCount/followingCount safely without going below 0."""
  ref = db.collection("profiles").document(profile_id)
  snap = ref.get()
  if not snap.exists:
    return
  data = snap.to_dict() or {}
  curr = data.get(field_name, 0)
  next_val = max(0, int(curr) - 1) if isinstance(curr, (int, float)) else 0
  ref.update({field_name: next_val})


@https_fn.on_call(memory=512, timeout_sec=120)
def delete_my_account(req: https_fn.CallableRequest) -> Dict[str, Any]:
  """Permanently deletes the caller's account and PII after recent auth.

  Policy for user-uploaded assets (`uploads/{uid}/`) and folios:
  - Draft / unattached images and draft fanzines owned solely by the user are
    deleted along with their Storage objects.
  - Images and live fanzines already published in live/community folios are
    preserved so public spreads do not break with 404s, with personal
    `uid`/`uploaderId`/`ownerId`/`creators` attribution anonymized.
  - Logs a PII-free record (`uidHash` + deletion counts) to `audit_log`.
  """
  uid, _ = _require_recent_auth(req)

  db = firestore.client()
  bucket = storage.bucket()
  bucket_name = getattr(bucket, "name", "") or ""

  counts: Dict[str, int] = {
      "usernames": 0,
      "shortcodes": 0,
      "usersDocs": 0,
      "profilesDocs": 0,
      "deletedManagedProfiles": 0,
      "draftFanzines": 0,
      "anonymizedFanzines": 0,
      "deletedImages": 0,
      "anonymizedImages": 0,
      "anonymizedComments": 0,
      "deletedGameCharacters": 0,
      "deletedStorageObjects": 0,
      "preservedCommunityAssets": 0,
  }

  user_ref = db.collection("Users").document(uid)
  profile_ref = db.collection("profiles").document(uid)
  roles_ref = db.collection("roles").document(uid)

  user_snap = user_ref.get()
  profile_snap = profile_ref.get()

  handles_to_delete = set()
  for snap in (user_snap, profile_snap):
    if snap.exists:
      uname = ((snap.to_dict() or {}).get("username") or "").strip().lower()
      if uname:
        handles_to_delete.add(uname)

  # 1. Clean up usernames/{handle} and user shortcodes/{HANDLE}
  for un_doc in db.collection("usernames").where(
      filter=firestore.FieldFilter("uid", "==", uid)
  ).stream():
    handles_to_delete.add(un_doc.id.strip().lower())
    un_doc.reference.delete()
    counts["usernames"] += 1

  for handle in handles_to_delete:
    ref = db.collection("shortcodes").document(handle.upper())
    if ref.get().exists:
      ref.delete()
      counts["shortcodes"] += 1
    lower_ref = db.collection("shortcodes").document(handle)
    if lower_ref.get().exists:
      d = lower_ref.get().to_dict() or {}
      if d.get("type") == "user" and d.get("contentId") == uid:
        lower_ref.delete()
        counts["shortcodes"] += 1

  for sc_doc in db.collection("shortcodes").where(
      filter=firestore.FieldFilter("contentId", "==", uid)
  ).stream():
    if (sc_doc.to_dict() or {}).get("type") == "user":
      sc_doc.reference.delete()
      counts["shortcodes"] += 1

  # 2. Clean up follow graph edges & counters
  if profile_snap.exists:
    for following_doc in profile_ref.collection("following").stream():
      target_uid = following_doc.id
      target_follower_ref = (
          db.collection("profiles")
          .document(target_uid)
          .collection("followers")
          .document(uid)
      )
      if target_follower_ref.get().exists:
        target_follower_ref.delete()
        _decrement_profile_counter(db, target_uid, "followerCount")
      following_doc.reference.delete()

    for follower_doc in profile_ref.collection("followers").stream():
      follower_uid = follower_doc.id
      follower_following_ref = (
          db.collection("profiles")
          .document(follower_uid)
          .collection("following")
          .document(uid)
      )
      if follower_following_ref.get().exists:
        follower_following_ref.delete()
        _decrement_profile_counter(db, follower_uid, "followingCount")
      follower_doc.reference.delete()

  # Remove uid from managed profiles; delete orphaned managed profiles (no remaining managers)
  managed_profile_docs: Dict[str, Any] = {}
  for m_field, m_op in (("managers", "array_contains"), ("businessOwnerUid", "==")):
    for managed_doc in db.collection("profiles").where(
        filter=firestore.FieldFilter(m_field, m_op, uid)
    ).stream():
      if managed_doc.id == uid:
        continue
      managed_profile_docs[managed_doc.id] = managed_doc

  for managed_id, managed_doc in managed_profile_docs.items():
    m_data = managed_doc.to_dict() or {}
    if m_data.get("isManaged") is not True:
      continue
    raw_managers = m_data.get("managers")
    remaining_managers = (
        [m for m in raw_managers if m != uid]
        if isinstance(raw_managers, list)
        else []
    )
    if not remaining_managers:
      # Clean up handles, user shortcodes, follow edges, and delete the orphaned profile
      managed_handles = set()
      m_uname = (m_data.get("username") or "").strip().lower()
      if m_uname:
        managed_handles.add(m_uname)
      for un_doc in db.collection("usernames").where(
          filter=firestore.FieldFilter("uid", "==", managed_id)
      ).stream():
        managed_handles.add(un_doc.id.strip().lower())
        un_doc.reference.delete()
        counts["usernames"] += 1
      for mh in managed_handles:
        upper_ref = db.collection("shortcodes").document(mh.upper())
        if upper_ref.get().exists:
          upper_data = upper_ref.get().to_dict() or {}
          if upper_data.get("type") == "user" and upper_data.get("contentId") == managed_id:
            upper_ref.delete()
            counts["shortcodes"] += 1
        lower_ref = db.collection("shortcodes").document(mh)
        if lower_ref.get().exists:
          lower_data = lower_ref.get().to_dict() or {}
          if lower_data.get("type") == "user" and lower_data.get("contentId") == managed_id:
            lower_ref.delete()
            counts["shortcodes"] += 1
      for sc_doc in db.collection("shortcodes").where(
          filter=firestore.FieldFilter("contentId", "==", managed_id)
      ).stream():
        if (sc_doc.to_dict() or {}).get("type") == "user":
          sc_doc.reference.delete()
          counts["shortcodes"] += 1
      for following_doc in managed_doc.reference.collection("following").stream():
        target_uid = following_doc.id
        target_follower_ref = (
            db.collection("profiles")
            .document(target_uid)
            .collection("followers")
            .document(managed_id)
        )
        if target_follower_ref.get().exists:
          target_follower_ref.delete()
          _decrement_profile_counter(db, target_uid, "followerCount")
        following_doc.reference.delete()
      for follower_doc in managed_doc.reference.collection("followers").stream():
        follower_uid = follower_doc.id
        follower_following_ref = (
            db.collection("profiles")
            .document(follower_uid)
            .collection("following")
            .document(managed_id)
        )
        if follower_following_ref.get().exists:
          follower_following_ref.delete()
          _decrement_profile_counter(db, follower_uid, "followingCount")
        follower_doc.reference.delete()
      managed_doc.reference.delete()
      counts["deletedManagedProfiles"] += 1
    else:
      m_updates: Dict[str, Any] = {"managers": firestore.ArrayRemove([uid])}
      if m_data.get("businessOwnerUid") == uid:
        m_updates["businessOwnerUid"] = ""
      managed_doc.reference.update(m_updates)

  # 3. Inspect fanzines owned/edited by uid
  live_fanzine_cache: Dict[str, bool] = {}

  def is_fanzine_live(fz_id: str) -> bool:
    if fz_id in live_fanzine_cache:
      return live_fanzine_cache[fz_id]
    snap = db.collection("fanzines").document(fz_id).get()
    if not snap.exists:
      live_fanzine_cache[fz_id] = False
      return False
    fz_data = snap.to_dict() or {}
    is_live = fz_data.get("isLive") is True or fz_data.get("status") == "live"
    live_fanzine_cache[fz_id] = is_live
    return is_live

  for fz_doc in db.collection("fanzines").where(
      filter=firestore.FieldFilter("ownerId", "==", uid)
  ).stream():
    fz_data = fz_doc.to_dict() or {}
    fz_live = fz_data.get("isLive") is True or fz_data.get("status") == "live"
    live_fanzine_cache[fz_doc.id] = fz_live
    if not fz_live:
      sc = (fz_data.get("shortCode") or "").strip()
      if sc:
        for sc_key in dict.fromkeys((sc.upper(), sc)):
          sc_ref = db.collection("shortcodes").document(sc_key)
          if sc_ref.get().exists:
            sc_ref.delete()
            counts["shortcodes"] += 1
      for blob in bucket.list_blobs(prefix=f"fanzines/{fz_doc.id}/"):
        blob_name = getattr(blob, "name", "") or ""
        if blob_name:
          try:
            blob.delete()
            counts["deletedStorageObjects"] += 1
          except Exception as e:
            print(
                f"[delete_my_account] Warning deleting draft fanzine blob '{blob_name}': {e}"
            )
      _recursive_delete_doc(db, fz_doc.reference)
      counts["draftFanzines"] += 1
    else:
      updates: Dict[str, Any] = {
          "ownerId": "deleted_user",
          "ownerDeleted": True,
          "updatedAt": firestore.SERVER_TIMESTAMP,
      }
      if fz_data.get("editorId") == uid:
        updates["editorId"] = ""
      fz_doc.reference.update(updates)
      counts["anonymizedFanzines"] += 1

  for fz_doc in db.collection("fanzines").where(
      filter=firestore.FieldFilter("editorId", "==", uid)
  ).stream():
    fz_doc.reference.update({"editorId": ""})

  for fz_doc in db.collection("fanzines").where(
      filter=firestore.FieldFilter("editors", "array_contains", uid)
  ).stream():
    fz_doc.reference.update({"editors": firestore.ArrayRemove([uid])})

  for fz_doc in db.collection("fanzines").where(
      filter=firestore.FieldFilter("curators", "array_contains", uid)
  ).stream():
    fz_doc.reference.update({"curators": firestore.ArrayRemove([uid])})

  # 4. Handle user images & preserve published community assets
  preserved_blob_paths = set()
  seen_image_docs = {}
  for field_name in ("uploaderId", "uid"):
    for img_doc in db.collection("images").where(
        filter=firestore.FieldFilter(field_name, "==", uid)
    ).stream():
      seen_image_docs[img_doc.id] = img_doc

  for img_id, img_doc in seen_image_docs.items():
    img_data = img_doc.to_dict() or {}
    used_in = img_data.get("usedInFanzines")
    in_live_folio = False
    if isinstance(used_in, list):
      for fz_id in used_in:
        if isinstance(fz_id, str) and fz_id.strip() and is_fanzine_live(fz_id.strip()):
          in_live_folio = True
          break
    folio_ctx = (img_data.get("folioContext") or "").strip()
    if not in_live_folio and folio_ctx and is_fanzine_live(folio_ctx):
      in_live_folio = True

    if in_live_folio:
      for url_key in ("fileUrl", "imageUrl", "listUrl", "gridUrl"):
        blob_path = _extract_storage_path_from_url(img_data.get(url_key), bucket_name)
        if blob_path:
          preserved_blob_paths.add(blob_path)

      anonymized_creators = []
      raw_creators = img_data.get("creators")
      if isinstance(raw_creators, list):
        for c in raw_creators:
          if isinstance(c, dict):
            c_copy = dict(c)
            if c_copy.get("uid") == uid:
              c_copy["uid"] = ""
              c_copy["name"] = "Deleted User"
            anonymized_creators.append(c_copy)

      img_updates: Dict[str, Any] = {
          "uid": "deleted_user",
          "uploaderId": "deleted_user",
          "uploaderDeleted": True,
      }
      if isinstance(raw_creators, list):
        img_updates["creators"] = anonymized_creators
      img_doc.reference.update(img_updates)
      counts["anonymizedImages"] += 1
    else:
      img_sc = (img_data.get("shortCode") or "").strip()
      if img_sc:
        sc_ref = db.collection("shortcodes").document(img_sc)
        sc_snap = sc_ref.get()
        if sc_snap.exists and (sc_snap.to_dict() or {}).get("contentId") == img_id:
          sc_ref.delete()
          counts["shortcodes"] += 1
      img_doc.reference.delete()
      counts["deletedImages"] += 1

  counts["preservedCommunityAssets"] = len(preserved_blob_paths)

  # 5. Anonymize public comments authored by uid & remove game_characters
  public_data_ref = (
      db.collection("artifacts")
      .document("bqopd")
      .collection("public")
      .document("data")
  )
  seen_comment_docs = {}
  for c_field in ("authorUid", "userId"):
    for c_doc in public_data_ref.collection("comments").where(
        filter=firestore.FieldFilter(c_field, "==", uid)
    ).stream():
      seen_comment_docs[c_doc.id] = c_doc

  for c_doc in seen_comment_docs.values():
    c_data = c_doc.to_dict() or {}
    is_archival_letter = (
        c_data.get("sourceType") == "letter_column"
        and c_data.get("userId") != uid
    )
    if is_archival_letter:
      c_updates: Dict[str, Any] = {
          "authorUid": "deleted_user",
      }
      if "authorName" in c_data:
        c_updates["authorName"] = "Deleted User"
    else:
      c_updates = {
          "authorUid": "deleted_user",
          "userId": "deleted_user",
          "displayName": "Deleted User",
          "username": "deleted_user",
          "location": "",
          "userDeleted": True,
          "geo": firestore.DELETE_FIELD,
      }
      if "authorName" in c_data:
        c_updates["authorName"] = "Deleted User"
      if "city" in c_data:
        c_updates["city"] = ""
      if "state" in c_data:
        c_updates["state"] = ""
    c_doc.reference.update(c_updates)
    counts["anonymizedComments"] += 1

  for char_doc in public_data_ref.collection("game_characters").where(
      filter=firestore.FieldFilter("ownerId", "==", uid)
  ).stream():
    char_doc.reference.delete()
    counts["deletedGameCharacters"] += 1

  # 6. Delete unreferenced Storage objects under uploads/{uid}/
  upload_prefix = f"uploads/{uid}/"
  for blob in bucket.list_blobs(prefix=upload_prefix):
    blob_name = getattr(blob, "name", "") or ""
    if blob_name and blob_name not in preserved_blob_paths:
      try:
        blob.delete()
        counts["deletedStorageObjects"] += 1
      except Exception as e:
        print(f"[delete_my_account] Warning deleting blob '{blob_name}': {e}")

  # 7. Delete Users/{uid}, profiles/{uid}, and roles/{uid}
  if roles_ref.get().exists:
    roles_ref.delete()
  if user_snap.exists:
    counts["usersDocs"] = _recursive_delete_doc(db, user_ref)
  if profile_snap.exists:
    counts["profilesDocs"] = _recursive_delete_doc(db, profile_ref)

  # 8. Delete Firebase Auth record (revokes refresh tokens & disables sign-in)
  try:
    auth.delete_user(uid)
  except auth.UserNotFoundError:
    pass

  # 9. Append-only audit log (zero PII stored)
  uid_hash = hashlib.sha256(uid.encode("utf-8")).hexdigest()[:16]
  db.collection("audit_log").add({
      "action": "delete_my_account",
      "uidHash": uid_hash,
      "deletedCounts": counts,
      "timestamp": firestore.SERVER_TIMESTAMP,
  })

  return {
      "status": "success",
      "deleted": counts,
  }


# ---------------------------------------------------------------------------
# Moderation: User Account Banning / Re-enabling (Step 18)
# ---------------------------------------------------------------------------


@https_fn.on_call()
def set_user_disabled_status(req: https_fn.CallableRequest) -> Dict[str, Any]:
  """Disables (bans) or re-enables a user account via Firebase Auth Admin SDK.

  Requires caller to possess `admin` or `moderator` custom claim.
  Moderators cannot disable/enable admin accounts, and callers cannot disable themselves.
  """
  caller_uid, caller_token = _require_auth(req, require_verified=False)
  is_caller_admin = bool(caller_token.get("admin"))
  is_caller_mod = bool(caller_token.get("moderator"))
  if not (is_caller_admin or is_caller_mod):
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.PERMISSION_DENIED,
        message="Caller must possess the admin or moderator role.",
    )

  data = req.data or {}
  target_uid = (data.get("uid") or "").strip()
  if not target_uid:
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        message="Target uid is required.",
    )
  if target_uid == caller_uid:
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.FAILED_PRECONDITION,
        message="You cannot disable your own account from moderation tools.",
    )

  if "disabled" not in data or not isinstance(data.get("disabled"), bool):
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        message="'disabled' must be a boolean.",
    )
  disabled = bool(data["disabled"])

  raw_reason = data.get("reason")
  clean_reason = (
      str(raw_reason).strip()[:500] if isinstance(raw_reason, str) else ""
  )

  try:
    target_user = auth.get_user(target_uid)
  except Exception as e:
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.NOT_FOUND,
        message=f"User '{target_uid}' not found in Firebase Auth: {e}",
    )

  target_claims = dict(target_user.custom_claims or {})
  if target_claims.get("admin") and not is_caller_admin:
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.PERMISSION_DENIED,
        message="Moderators cannot disable or modify admin accounts.",
    )

  auth.update_user(target_uid, disabled=disabled)
  if disabled:
    auth.revoke_refresh_tokens(target_uid)

  db = firestore.client()
  role_update: Dict[str, Any] = {
      "isBanned": disabled,
      "updatedAt": firestore.SERVER_TIMESTAMP,
      "updatedBy": caller_uid,
  }
  if disabled:
    role_update["bannedAt"] = firestore.SERVER_TIMESTAMP
    role_update["bannedBy"] = caller_uid
    if clean_reason:
      role_update["bannedReason"] = clean_reason
  else:
    role_update["bannedReason"] = ""

  db.collection("roles").document(target_uid).set(role_update, merge=True)

  db.collection("audit_log").add({
      "action": "set_user_disabled_status",
      "actor": caller_uid,
      "target": target_uid,
      "disabled": disabled,
      "reason": clean_reason,
      "timestamp": firestore.SERVER_TIMESTAMP,
  })

  return {
      "status": "success",
      "uid": target_uid,
      "disabled": disabled,
  }


# ---------------------------------------------------------------------------
# Atomic Handle Renaming (Pre-Launch v2 Step 3)
# ---------------------------------------------------------------------------

_RESERVED_HANDLES = frozenset({
    "login", "register", "signup", "signin", "logout", "signout",
    "profile", "edit-info", "edit_info", "reader", "editor", "curator",
    "maker", "publisher", "terminal", "home", "index", "search",
    "explore", "discover", "feed", "upload", "create", "settings",
    "account", "auth", "oauth", "bqopd", "bqopd2026", "admin",
    "administrator", "root", "system", "staff", "mod", "moderator",
    "official", "verified", "support", "help", "contact", "about",
    "faq", "privacy", "privacy-policy", "terms", "tos", "dmca",
    "legal", "security", "status", "api", "assets", "static",
    "public", "web", "app", "www", "mail", "email", "noreply",
    "postmaster", "webmaster", "robots", "sitemap", "favicon",
    "well-known", "manifest", "null", "undefined", "anonymous",
    "guest", "me", "you", "everyone", "all",
})
_HANDLE_FORMAT_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{1,28}[a-z0-9]$")


def _validate_and_normalize_handle(raw_handle: Any) -> str:
  """Normalizes and validates a handle matching `HandleValidator` & `firestore.rules`."""
  if not isinstance(raw_handle, str):
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        message="Please enter a valid handle.",
    )
  clean = raw_handle.strip().lower().lstrip("@")
  if not clean:
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        message="Please enter a valid handle (letters, numbers, hyphens, or underscores).",
    )
  if len(clean) < 3:
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        message="Handle must be at least 3 characters.",
    )
  if len(clean) > 30:
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        message="Handle must be 30 characters or fewer.",
    )
  if not _HANDLE_FORMAT_RE.match(clean):
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        message="Handle must use letters, numbers, hyphens, or underscores, and start and end with a letter or number.",
    )
  if clean in _RESERVED_HANDLES:
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        message=f"Handle @{clean} is reserved. Please choose another.",
    )
  return clean


def _execute_handle_change_tx(
    transaction: Any,
    db: firestore.Client,
    *,
    caller_uid: str,
    caller_token: Dict[str, Any],
    target_uid: str,
    new_handle: str,
    extra_old_handles: Optional[List[str]] = None,
) -> Dict[str, Any]:
  """Executes atomic handle rename reads & writes inside a Firestore transaction."""
  profile_ref = db.collection("profiles").document(target_uid)
  user_ref = db.collection("Users").document(target_uid)

  profile_snap = profile_ref.get(transaction=transaction)
  user_snap = user_ref.get(transaction=transaction)

  profile_data = (profile_snap.to_dict() or {}) if profile_snap.exists else {}
  user_data = (user_snap.to_dict() or {}) if user_snap.exists else {}

  is_caller_admin = bool(caller_token.get("admin"))
  if target_uid != caller_uid:
    managers = profile_data.get("managers") or []
    can_manage = (
        profile_snap.exists
        and profile_data.get("isManaged") is True
        and isinstance(managers, list)
        and caller_uid in managers
    )
    if not (is_caller_admin or can_manage):
      raise https_fn.HttpsError(
          code=https_fn.FunctionsErrorCode.PERMISSION_DENIED,
          message="You do not have permission to rename this profile's handle.",
      )

  is_managed = bool(profile_data.get("isManaged", False)) or (
      target_uid != caller_uid
  )

  # Check target handle availability
  new_username_ref = db.collection("usernames").document(new_handle)
  new_upper_sc_ref = db.collection("shortcodes").document(new_handle.upper())
  new_lower_sc_ref = db.collection("shortcodes").document(new_handle)

  new_username_snap = new_username_ref.get(transaction=transaction)
  new_upper_sc_snap = new_upper_sc_ref.get(transaction=transaction)
  new_lower_sc_snap = new_lower_sc_ref.get(transaction=transaction)

  if new_username_snap.exists:
    un_data = new_username_snap.to_dict() or {}
    if un_data.get("isAlias") is True or un_data.get("uid") != target_uid:
      raise https_fn.HttpsError(
          code=https_fn.FunctionsErrorCode.ALREADY_EXISTS,
          message=f"Username @{new_handle} is already taken.",
      )

  for sc_snap in (new_upper_sc_snap, new_lower_sc_snap):
    if sc_snap.exists:
      sc_data = sc_snap.to_dict() or {}
      if sc_data.get("type") != "user" or sc_data.get("contentId") != target_uid:
        raise https_fn.HttpsError(
            code=https_fn.FunctionsErrorCode.ALREADY_EXISTS,
            message=f"Username @{new_handle} is already taken.",
        )

  # Gather all existing handles belonging to target_uid and read them before writing
  old_handles_set = set()
  for raw_old in (
      profile_data.get("username"),
      None if is_managed else user_data.get("username"),
      *(extra_old_handles or []),
  ):
    if isinstance(raw_old, str):
      cleaned_old = raw_old.strip().lower().lstrip("@")
      if cleaned_old and cleaned_old != new_handle:
        old_handles_set.add(cleaned_old)

  old_handle_refs: List[Tuple[str, Any, Any, Any, Any, Any, Any]] = []
  for old_h in sorted(old_handles_set):
    old_un_ref = db.collection("usernames").document(old_h)
    old_up_ref = db.collection("shortcodes").document(old_h.upper())
    old_lo_ref = db.collection("shortcodes").document(old_h)
    old_un_snap = old_un_ref.get(transaction=transaction)
    old_up_snap = old_up_ref.get(transaction=transaction)
    old_lo_snap = old_lo_ref.get(transaction=transaction)
    old_handle_refs.append((
        old_h,
        old_un_ref,
        old_un_snap,
        old_up_ref,
        old_up_snap,
        old_lo_ref,
        old_lo_snap,
    ))

  # ---- All writes below after all reads ----
  deleted_handles: List[str] = []
  for (
      old_h,
      old_un_ref,
      old_un_snap,
      old_up_ref,
      old_up_snap,
      old_lo_ref,
      old_lo_snap,
  ) in old_handle_refs:
    removed_any = False
    if old_un_snap.exists:
      d = old_un_snap.to_dict() or {}
      if d.get("uid") == target_uid and d.get("isAlias") is not True:
        transaction.delete(old_un_ref)
        removed_any = True
    if old_up_snap.exists:
      d = old_up_snap.to_dict() or {}
      if d.get("type") == "user" and d.get("contentId") == target_uid:
        transaction.delete(old_up_ref)
        removed_any = True
    if old_lo_snap.exists:
      d = old_lo_snap.to_dict() or {}
      if d.get("type") == "user" and d.get("contentId") == target_uid:
        transaction.delete(old_lo_ref)
        removed_any = True
    if removed_any:
      deleted_handles.append(old_h)

  username_payload: Dict[str, Any] = {
      "uid": target_uid,
      "isManaged": is_managed,
      "updatedAt": firestore.SERVER_TIMESTAMP,
  }
  if not new_username_snap.exists:
    username_payload["createdAt"] = firestore.SERVER_TIMESTAMP
  transaction.set(new_username_ref, username_payload, merge=True)

  sc_payload: Dict[str, Any] = {
      "type": "user",
      "contentId": target_uid,
      "displayCode": new_handle,
      "updatedAt": firestore.SERVER_TIMESTAMP,
  }
  if not new_upper_sc_snap.exists:
    sc_payload["createdAt"] = firestore.SERVER_TIMESTAMP
  transaction.set(new_upper_sc_ref, sc_payload, merge=True)

  transaction.set(
      profile_ref,
      {
          "username": new_handle,
          "updatedAt": firestore.SERVER_TIMESTAMP,
      },
      merge=True,
  )

  if not is_managed and user_snap.exists:
    transaction.update(
        user_ref,
        {
            "username": new_handle,
            "updatedAt": firestore.SERVER_TIMESTAMP,
        },
    )

  return {
      "status": "success",
      "uid": target_uid,
      "handle": new_handle,
      "releasedHandles": deleted_handles,
  }


@https_fn.on_call(memory=256, timeout_sec=30)
def change_my_handle(req: https_fn.CallableRequest) -> Dict[str, Any]:
  """Atomically renames a user's (or managed profile's) `@handle` in a transaction.

  Validates the new handle, verifies availability across `usernames/` and
  `shortcodes/`, deletes any old `usernames/{old}` and `shortcodes/{OLD}` docs
  owned by the target UID, claims the new lookup docs, and updates both
  `profiles/{uid}.username` and `Users/{uid}.username`.
  """
  caller_uid, caller_token = _require_auth(req, require_verified=False)

  data = req.data or {}
  new_handle = _validate_and_normalize_handle(data.get("newHandle"))

  raw_target_uid = data.get("targetUid")
  if isinstance(raw_target_uid, str) and raw_target_uid.strip():
    target_uid = _validate_safe_id(raw_target_uid, "targetUid")
  else:
    target_uid = caller_uid

  db = firestore.client()

  # Discover any pre-existing handle docs pointing to target_uid (for orphaned cleanup)
  extra_old_handles: List[str] = []
  for doc in db.collection("usernames").where(
      filter=firestore.FieldFilter("uid", "==", target_uid)
  ).stream():
    d = doc.to_dict() or {}
    if d.get("isAlias") is not True:
      extra_old_handles.append(doc.id)

  transaction = db.transaction()

  @firestore.transactional
  def _run_in_tx(tx: Any) -> Dict[str, Any]:
    return _execute_handle_change_tx(
        tx,
        db,
        caller_uid=caller_uid,
        caller_token=caller_token,
        target_uid=target_uid,
        new_handle=new_handle,
        extra_old_handles=extra_old_handles,
    )

  return _run_in_tx(transaction)


# ===========================================================================
# Phase 4: Shared Authoritative `terminal` World Actions (Transactional)
# ===========================================================================

_TERMINAL_LIVE_ROOT = "artifacts/bqopd/public/data/terminal_world/live"
_TERMINAL_DEFAULT_ROOM = "room_warehouse_7g_east"
_TERMINAL_CUBE_LOBBY_ROOM = "room_cube_lobby"
_TERMINAL_VAT_EXIT_ROOM = "room_alley_7g_south"
_TERMINAL_CUBE_RENT_CREDITS = 25
_TERMINAL_SAFE_ZONE_ROOMS = {
    "room_cube_lobby",
    "room_apt_201",
    "room_apt_202",
}
_TERMINAL_DEFAULT_CREDITS = 200
_TERMINAL_DEFAULT_HP = 30
_TERMINAL_MAX_INVENTORY = 50

_TERMINAL_PROTO_DEFAULTS: Dict[str, Dict[str, Any]] = {
    "proto_root": {
        "id": "proto_root",
        "name": "Root Object",
        "parentId": None,
        "messages": {
            "look_msg": "%object% sits here.",
            "examine_msg": "You see nothing special about %object%.",
        },
    },
    "proto_vendor": {
        "id": "proto_vendor",
        "name": "Vendor Crate / Dispenser",
        "parentId": "proto_root",
        "messages": {
            "look_msg": "%object% hums beside the wall.",
            "examine_msg": "Stocked with %item% (%price%c).",
            "buy_msg": "You buy %item% from %object% for %price%c.",
            "obuy_msg": "%actor% buys %item% from %object%.",
            "sold_out_msg": "%object% blinks red: SOLD OUT.",
        },
    },
    "proto_audio_deck": {
        "id": "proto_audio_deck",
        "name": "Audio Deck / Boombox",
        "parentId": "proto_root",
        "messages": {
            "look_msg": "%object% loops static-laced synth.",
            "examine_msg": "A scuffed cassette deck labeled \"%item%\".",
            "play_msg": "You press PLAY on %object%. %item% fills the room.",
            "oplay_msg": "%actor% hits PLAY on %object%.",
        },
    },
    "proto_lockable": {
        "id": "proto_lockable",
        "name": "Locked Container / Door",
        "parentId": "proto_root",
        "messages": {
            "look_msg": "%object% is bolted shut.",
            "examine_msg": "Heavy steel housing with a 4-digit keypad.",
            "locked_msg": "ACCESS DENIED on %object%.",
            "unlock_msg": "CLACK-HISS! %object% pops open.",
            "ounlock_msg": "%actor% unlocks %object%.",
        },
    },
    "proto_note": {
        "id": "proto_note",
        "name": "Note / Dead Drop",
        "parentId": "proto_root",
        "messages": {
            "look_msg": "A creased note (%object%) is taped nearby.",
            "examine_msg": "Try \"read %object%\" to see what is written on it.",
            "read_msg": "(blank page)",
            "oread_msg": "%actor% reads %object%.",
        },
    },
    "proto_door": {
        "id": "proto_door",
        "name": "Apartment Door",
        "parentId": "proto_root",
        "messages": {
            "look_msg": "%object% blocks the doorway.",
            "examine_msg": "A reinforced door fitted with a numeric mag-lock.",
            "knock_msg": "You knock firmly on %object%.",
            "oknock_msg": "KNOCK-KNOCK! Someone knocks on %object%.",
            "locked_msg": "ACCESS DENIED — %object% stays bolted.",
            "lock_msg": "CLICK-CLACK! You bolt %object%.",
            "olock_msg": "%actor% locks %object%.",
            "unlock_msg": "CLACK-HISS! %object% unlocks.",
            "ounlock_msg": "%actor% unlocks %object%.",
            "open_msg": "You push %object% open.",
            "oopen_msg": "%actor% opens %object%.",
            "close_msg": "You pull %object% shut.",
            "oclose_msg": "%actor% closes %object%.",
        },
    },
}

_TERMINAL_SEED_OBJECTS: Dict[str, Dict[str, Any]] = {
    "crate_frag_01": {
        "id": "crate_frag_01",
        "name": "Surplus Frag Grenade Crate",
        "aliases": ["crate", "grenades", "grenade", "ammo"],
        "description": (
            "Olive-drab military crate stamped SECTOR 7G SURPLUS. "
            "Packed with live M99 frag grenades."
        ),
        "kenneyAssetId": "prop_crate_grenades",
        "verbs": ["look", "buy"],
        "parentId": "proto_vendor",
        "ownerId": "gm_world",
        "roomId": _TERMINAL_DEFAULT_ROOM,
        "isPrototype": False,
        "messages": {},
        "editableMessages": [],
        "state": {
            "stock": 6,
            "priceCredits": 50,
            "itemName": "M99 Street Frag Grenade",
            "itemId": "item_m99_frag",
            "kenneyItemAssetId": "weapon_frag_grenade",
            "vendorNpcId": "thug_razor_7g",
        },
    },
    "boombox_7g_01": {
        "id": "boombox_7g_01",
        "name": "Chrome-Plated Street Boombox",
        "aliases": ["boombox", "mixtape", "radio", "tape", "deck"],
        "description": (
            "Battered dual-cassette deck looping Razor's underground synth-punk tape."
        ),
        "kenneyAssetId": "prop_boombox_mixtape",
        "verbs": ["look", "listen"],
        "parentId": "proto_audio_deck",
        "ownerId": "gm_world",
        "roomId": _TERMINAL_DEFAULT_ROOM,
        "isPrototype": False,
        "messages": {},
        "editableMessages": [],
        "state": {
            "mixtapeTitle": "CHROME RUST VOL. 4 — EAST DOCK SESSIONS",
            "plays": 14,
            "secretHint": "Track B3 whispers dead-drop locker code: 7742",
        },
    },
    "locker_dead_drop_42": {
        "id": "locker_dead_drop_42",
        "name": "Encrypted Dead-Drop Locker #42",
        "aliases": ["locker", "dead_drop", "cabinet", "42"],
        "description": (
            "Heavy steel locker bolted to the north wall with a 4-digit keypad."
        ),
        "kenneyAssetId": "prop_dead_drop_locker",
        "verbs": ["look", "unlock"],
        "parentId": "proto_lockable",
        "ownerId": "gm_world",
        "roomId": _TERMINAL_DEFAULT_ROOM,
        "isPrototype": False,
        "messages": {},
        "editableMessages": [],
        "state": {
            "locked": True,
            "passcode": "7742",
            "creditsStash": 150,
        },
    },
    "door_apt_201": {
        "id": "door_apt_201",
        "name": "Apt 201 Steel Door",
        "aliases": ["201", "apt201", "north", "door201"],
        "description": "Reinforced apartment door stamped \"201\" with a mag-lock keypad.",
        "kenneyAssetId": "prop_dead_drop_locker",
        "verbs": ["look", "open", "close", "lock", "unlock", "knock"],
        "parentId": "proto_door",
        "ownerId": "gm_world",
        "roomId": "room_apt_hallway",
        "isPrototype": False,
        "messages": {},
        "editableMessages": [],
        "state": {
            "locked": True,
            "open": False,
            "passcode": "2010",
            "linkedRoomId": "room_apt_201",
            "keyholders": [],
        },
    },
    "door_apt_202": {
        "id": "door_apt_202",
        "name": "Apt 202 Steel Door",
        "aliases": ["202", "apt202", "south", "door202"],
        "description": "Scratched steel apartment door stamped \"202\" with a mag-lock keypad.",
        "kenneyAssetId": "prop_dead_drop_locker",
        "verbs": ["look", "open", "close", "lock", "unlock", "knock"],
        "parentId": "proto_door",
        "ownerId": "gm_world",
        "roomId": "room_apt_hallway",
        "isPrototype": False,
        "messages": {},
        "editableMessages": [],
        "state": {
            "locked": True,
            "open": False,
            "passcode": "2020",
            "linkedRoomId": "room_apt_202",
            "keyholders": [],
        },
    },
}

_TERMINAL_SEED_NPCS: Dict[str, Dict[str, Any]] = {
    "thug_razor_7g": {
        "id": "thug_razor_7g",
        "handle": "Razor (Dock Gang Enforcer)",
        "aliases": ["razor", "thug", "guard", "enforcer", "gang"],
        "roomId": _TERMINAL_DEFAULT_ROOM,
        "alive": True,
        "hp": 28,
        "maxHp": 28,
        "lootCredits": 50,
        "defeatedBy": "",
    },
}


def _interpolate_moo_tokens(template: str, tokens: Dict[str, str]) -> str:
  """Safe plain-string token substitution matching Dart `MooObjectSystem`."""
  out = template
  for key, val in tokens.items():
    out = out.replace(f"%{key}%", str(val))
  return out


def _resolve_moo_message_server(
    obj: Dict[str, Any],
    key: str,
    live_parents: Dict[str, Dict[str, Any]],
    tokens: Dict[str, str],
    fallback: str = "",
) -> str:
  """Walks child -> parent -> root (max depth 8, cycle-guarded) for `key`."""
  current: Optional[Dict[str, Any]] = obj
  visited = set()
  depth = 0
  k = key.strip().lower()
  merged_tokens = {"object": str(obj.get("name") or obj.get("id") or "object"), **tokens}
  while current is not None and depth < 8:
    cid = str(current.get("id") or "")
    if cid and cid in visited:
      break
    if cid:
      visited.add(cid)
    msgs = current.get("messages") or {}
    raw = msgs.get(k)
    if isinstance(raw, str) and raw.strip():
      return _interpolate_moo_tokens(raw, merged_tokens)
    parent_id = current.get("parentId")
    if not isinstance(parent_id, str) or not parent_id:
      break
    current = live_parents.get(parent_id) or _TERMINAL_PROTO_DEFAULTS.get(parent_id)
    depth += 1
  return _interpolate_moo_tokens(fallback, merged_tokens) if fallback else ""


def _default_player_entity(uid: str, handle: str, room_id: str, now_ms: int) -> Dict[str, Any]:
  return {
      "uid": uid,
      "handle": handle[:60] if handle else "runner",
      "currentRoomId": room_id,
      "credits": _TERMINAL_DEFAULT_CREDITS,
      "hp": _TERMINAL_DEFAULT_HP,
      "maxHp": _TERMINAL_DEFAULT_HP,
      "inventory": [],
      "updatedAtMs": now_ms,
  }


def _default_room_event(
    room_id: str,
    actor_id: str,
    actor_handle: str,
    text: str,
    now_ms: int,
    verb: str = "action",
) -> Dict[str, Any]:
  return {
      "roomId": room_id,
      "actorId": actor_id,
      "actorHandle": actor_handle[:60] if actor_handle else "runner",
      "verb": verb,
      "text": text[:500],
      "timestampMs": now_ms,
  }


def _execute_terminal_action_tx(
    tx: Any,
    db: Any,
    *,
    caller_uid: str,
    caller_handle: str,
    action: str,
    room_id: str,
    target_id: str,
    code: str,
    now_ms: int,
    rng: Optional[random.Random] = None,
    is_anonymous: bool = False,
) -> Dict[str, Any]:
  """Atomically resolves shared multiplayer verbs (`buy`, `listen`, `unlock`, `kill`, `status`, `inventory`)."""
  rand = rng if rng is not None else random.Random()
  entities_col = f"{_TERMINAL_LIVE_ROOT}/entities"
  objects_col = f"{_TERMINAL_LIVE_ROOT}/objects"
  npcs_col = f"{_TERMINAL_LIVE_ROOT}/npcs"
  events_col = f"{_TERMINAL_LIVE_ROOT}/rooms/{room_id}/events"

  ent_ref = db.document(f"{entities_col}/{caller_uid}")
  ent_snap = ent_ref.get(transaction=tx)
  raw_ent = ent_snap.to_dict() if ent_snap.exists else None
  entity = _default_player_entity(caller_uid, caller_handle, room_id, now_ms)
  if isinstance(raw_ent, dict):
    entity.update(raw_ent)
    # Backfill authoritative defaults for pre-Phase-4 session docs
    if not isinstance(entity.get("credits"), (int, float)):
      entity["credits"] = _TERMINAL_DEFAULT_CREDITS
    if not isinstance(entity.get("hp"), (int, float)):
      entity["hp"] = _TERMINAL_DEFAULT_HP
    if not isinstance(entity.get("maxHp"), (int, float)):
      entity["maxHp"] = _TERMINAL_DEFAULT_HP
    if not isinstance(entity.get("inventory"), list):
      entity["inventory"] = []
    if caller_handle and not (
        is_anonymous and str(entity.get("templateNpcId") or "")
    ):
      entity["handle"] = caller_handle[:60]

  actor_handle = str(entity["handle"])
  credits = int(entity["credits"])
  hp = int(entity["hp"])
  max_hp = int(entity["maxHp"])
  inventory = list(entity["inventory"])

  def _save_entity() -> None:
    entity["credits"] = credits
    entity["hp"] = hp
    entity["maxHp"] = max_hp
    entity["inventory"] = inventory[:_TERMINAL_MAX_INVENTORY]
    if is_anonymous:
      entity["isGuestClone"] = True
    entity["updatedAtMs"] = now_ms
    tx.set(ent_ref, entity, merge=True)

  def _emit_event(text: str) -> None:
    evt_ref = db.collection(events_col).document()
    tx.set(evt_ref, _default_room_event(room_id, caller_uid, actor_handle, text, now_ms))

  _canonical_rooms_cache: Optional[Dict[str, Dict[str, Any]]] = None

  def _load_canonical_rooms() -> Dict[str, Dict[str, Any]]:
    nonlocal _canonical_rooms_cache
    if _canonical_rooms_cache is not None:
      return _canonical_rooms_cache
    canon_ref = db.document("artifacts/bqopd/public/data/terminal_world/canonical_prime")
    canon_snap = canon_ref.get(transaction=tx)
    if canon_snap.exists:
      raw = canon_snap.to_dict() or {}
      rooms = raw.get("rooms")
      if isinstance(rooms, dict):
        _canonical_rooms_cache = {
            str(k): dict(v) for k, v in rooms.items() if isinstance(v, dict)
        }
        return _canonical_rooms_cache
    _canonical_rooms_cache = {}
    return _canonical_rooms_cache

  def _get_room_doc(target_room_id: str) -> Optional[Dict[str, Any]]:
    if not target_room_id:
      return None
    live_ref = db.document(f"{_TERMINAL_LIVE_ROOT}/rooms/{target_room_id}")
    live_snap = live_ref.get(transaction=tx)
    if live_snap.exists:
      return dict(live_snap.to_dict() or {})
    canon_rooms = _load_canonical_rooms()
    if target_room_id in canon_rooms:
      return dict(canon_rooms[target_room_id])
    return None

  def _is_safe_zone(target_room_id: str) -> bool:
    if target_room_id.startswith("cube_") or target_room_id.startswith("vat_"):
      return True
    rdoc = _get_room_doc(target_room_id)
    if rdoc is not None and "safeZone" in rdoc:
      return bool(rdoc.get("safeZone"))
    return target_room_id in _TERMINAL_SAFE_ZONE_ROOMS

  def _is_cube_lobby(target_room_id: str) -> bool:
    rdoc = _get_room_doc(target_room_id)
    if rdoc is not None and "isCubeHotelLobby" in rdoc:
      return bool(rdoc.get("isCubeHotelLobby"))
    return target_room_id == _TERMINAL_CUBE_LOBBY_ROOM

  _canonical_entities_cache: Optional[Dict[str, Dict[str, Any]]] = None

  def _load_canonical_entities() -> Dict[str, Dict[str, Any]]:
    nonlocal _canonical_entities_cache
    if _canonical_entities_cache is not None:
      return _canonical_entities_cache
    canon_ref = db.document("artifacts/bqopd/public/data/terminal_world/canonical_prime")
    canon_snap = canon_ref.get(transaction=tx)
    if canon_snap.exists:
      raw = canon_snap.to_dict() or {}
      ents = raw.get("entities")
      if isinstance(ents, dict):
        _canonical_entities_cache = {
            str(k): dict(v) for k, v in ents.items() if isinstance(v, dict)
        }
        return _canonical_entities_cache
    _canonical_entities_cache = {}
    return _canonical_entities_cache

  def _load_clone_template(exit_room_id: str) -> Dict[str, Any]:
    tpl_id = f"npc_clone_tpl_{exit_room_id}"
    ents = _load_canonical_entities()
    tpl = ents.get(tpl_id) if isinstance(ents, dict) else None
    if isinstance(tpl, dict):
      return {
          "templateNpcId": tpl_id,
          "handle": str(tpl.get("handle") or "Clone").strip()[:48],
          "factionId": str(tpl.get("factionId") or f"gang_{exit_room_id}"),
          "maxHp": int(tpl.get("maxHp") or 18),
          "lootCredits": int(tpl.get("credits") or 15),
          "level": 1,
      }
    return {
        "templateNpcId": tpl_id,
        "handle": "Clone",
        "factionId": f"gang_{exit_room_id}",
        "maxHp": 18,
        "lootCredits": 15,
        "level": 1,
    }

  def _resolve_vat_exit_room(preferred_room_id: str = "") -> Tuple[str, str]:
    canon_rooms = _load_canonical_rooms()
    if preferred_room_id:
      p_doc = _get_room_doc(preferred_room_id)
      if p_doc and p_doc.get("isCloneVatExit") is True:
        return preferred_room_id, str(p_doc.get("title") or preferred_room_id)
    for rid, rdoc in canon_rooms.items():
      if rdoc.get("isCloneVatExit") is True:
        return rid, str(rdoc.get("title") or rid)
    # Fallback only if zero rooms have `isCloneVatExit` configured yet.
    return _TERMINAL_VAT_EXIT_ROOM, "Dockside Alley"

  def _load_object_and_parents(obj_id: str) -> Tuple[Dict[str, Any], Any, Dict[str, Dict[str, Any]]]:
    obj_ref = db.document(f"{objects_col}/{obj_id}")
    snap = obj_ref.get(transaction=tx)
    if snap.exists:
      obj = dict(snap.to_dict() or {})
      obj.setdefault("id", obj_id)
    elif obj_id in _TERMINAL_SEED_OBJECTS:
      obj = json.loads(json.dumps(_TERMINAL_SEED_OBJECTS[obj_id]))
    else:
      return {}, obj_ref, {}

    live_parents: Dict[str, Dict[str, Any]] = {}
    parent_id = obj.get("parentId")
    visited = {obj_id}
    depth = 0
    while isinstance(parent_id, str) and parent_id and parent_id not in visited and depth < 4:
      visited.add(parent_id)
      p_ref = db.document(f"{objects_col}/{parent_id}")
      p_snap = p_ref.get(transaction=tx)
      if p_snap.exists:
        p_data = dict(p_snap.to_dict() or {})
        p_data.setdefault("id", parent_id)
        live_parents[parent_id] = p_data
        parent_id = p_data.get("parentId")
      else:
        p_seed = _TERMINAL_PROTO_DEFAULTS.get(parent_id)
        parent_id = p_seed.get("parentId") if p_seed else None
      depth += 1
    return obj, obj_ref, live_parents

  def _load_npc(npc_id: str) -> Tuple[Dict[str, Any], Any]:
    npc_ref = db.document(f"{npcs_col}/{npc_id}")
    snap = npc_ref.get(transaction=tx)
    if snap.exists:
      npc = dict(snap.to_dict() or {})
      npc.setdefault("id", npc_id)
      return npc, npc_ref
    if npc_id in _TERMINAL_SEED_NPCS:
      return json.loads(json.dumps(_TERMINAL_SEED_NPCS[npc_id])), npc_ref
    return {}, npc_ref

  def _response(lines: List[str]) -> Dict[str, Any]:
    return {
        "status": "ok",
        "action": action,
        "outputLines": lines,
        "entity": {
            "credits": credits,
            "hp": hp,
            "maxHp": max_hp,
            "inventory": inventory,
            "handle": actor_handle,
        },
    }

  # --- READ-ONLY / BOOTSTRAP: status & inventory ---
  if action in ("status", "inventory"):
    _save_entity()
    if action == "status":
      return _response([
          f"PERSONA: {actor_handle} [{'ALIVE' if hp > 0 else 'DOWN'}]",
          f"HP: {hp}/{max_hp} | CREDITS: {credits}c | ITEMS: {sum(int(i.get('quantity', 1)) for i in inventory if isinstance(i, dict))}",
      ])
    if not inventory:
      return _response([f"INVENTORY // {actor_handle} ({credits}c):", "  (empty)"])
    item_lines = [
        f"  • {i.get('name', 'item')} x{int(i.get('quantity', 1))}"
        for i in inventory
        if isinstance(i, dict)
    ]
    return _response([f"INVENTORY // {actor_handle} ({credits}c):", *item_lines])

  # --- BUY ---
  if action == "buy":
    obj_id = target_id or "crate_frag_01"
    obj, obj_ref, parents = _load_object_and_parents(obj_id)
    if not obj:
      return _response([f'Nothing matching "{obj_id}" is for sale here.'])
    state = dict(obj.get("state") or {})
    price = int(state.get("priceCredits", 50))
    stock = int(state.get("stock", 0))
    item_name = str(state.get("itemName") or "Surplus Item")
    item_id = str(state.get("itemId") or f"item_{obj_id}")

    vendor_npc_id = str(state.get("vendorNpcId") or "")
    if vendor_npc_id:
      npc, _ = _load_npc(vendor_npc_id)
      if npc and not npc.get("alive", True):
        return _response([
            f"{npc.get('handle', 'The vendor')} is dead on the floor — nobody is selling from {obj.get('name', obj_id)}."
        ])

    tokens = {"actor": actor_handle, "item": item_name, "price": str(price)}
    if stock <= 0:
      msg = _resolve_moo_message_server(
          obj, "sold_out_msg", parents, tokens,
          fallback="%object% blinks red: SOLD OUT.",
      )
      return _response([msg])
    if credits < price:
      return _response([f"Insufficient credits ({credits}c < {price}c)."])

    credits -= price
    state["stock"] = stock - 1
    obj["state"] = state
    obj["updatedAtMs"] = now_ms

    found = False
    for entry in inventory:
      if isinstance(entry, dict) and entry.get("id") == item_id:
        entry["quantity"] = int(entry.get("quantity", 1)) + 1
        found = True
        break
    if not found:
      inventory.append({"id": item_id, "name": item_name, "quantity": 1})

    tx.set(obj_ref, obj, merge=True)
    _save_entity()
    caller_msg = _resolve_moo_message_server(
        obj, "buy_msg", parents, tokens,
        fallback="You buy %item% from %object% for %price%c.",
    )
    room_msg = _resolve_moo_message_server(
        obj, "obuy_msg", parents, tokens,
        fallback="%actor% buys %item% from %object%.",
    )
    _emit_event(room_msg)
    return _response([
        caller_msg,
        f"Stock remaining: {state['stock']} | Credits: {credits}c",
    ])

  # --- LISTEN ---
  if action == "listen":
    obj_id = target_id or "boombox_7g_01"
    obj, obj_ref, parents = _load_object_and_parents(obj_id)
    if not obj:
      return _response(["No audio deck or mixtape playing here."])
    state = dict(obj.get("state") or {})
    plays = int(state.get("plays", 0)) + 1
    title = str(state.get("mixtapeTitle") or obj.get("name") or "Mixtape")
    hint = str(state.get("secretHint") or "")
    state["plays"] = plays
    obj["state"] = state
    obj["updatedAtMs"] = now_ms
    tx.set(obj_ref, obj, merge=True)
    _save_entity()

    tokens = {"actor": actor_handle, "item": title}
    caller_msg = _resolve_moo_message_server(
        obj, "play_msg", parents, tokens,
        fallback="You press PLAY on %object%. %item% fills the room.",
    )
    room_msg = _resolve_moo_message_server(
        obj, "oplay_msg", parents, tokens,
        fallback="%actor% hits PLAY on %object%.",
    )
    _emit_event(room_msg)
    out = [f"NOW PLAYING: {caller_msg} (play #{plays})"]
    if hint:
      out.append(hint)
    return _response(out)

  # --- UNLOCK (locker keypad OR proto_door owner/keyholder/passcode) ---
  if action == "unlock":
    obj_id = target_id or "locker_dead_drop_42"
    obj, obj_ref, parents = _load_object_and_parents(obj_id)
    if not obj:
      return _response(["Nothing locked here requires a keypad code."])
    state = dict(obj.get("state") or {})
    if not state.get("locked", True):
      return _response([f"{obj.get('name', obj_id)} is already unlocked."])
    expected = str(state.get("passcode") or "")
    keyholders = [str(k) for k in (state.get("keyholders") or [])]
    is_owner_or_key = (
        str(obj.get("ownerId") or "") == caller_uid
        or caller_uid in keyholders
    )
    code_ok = bool(expected) and bool(code) and code.strip() == expected
    tokens = {"actor": actor_handle}
    if not (is_owner_or_key or code_ok):
      denied = _resolve_moo_message_server(
          obj, "locked_msg", parents, tokens,
          fallback="ACCESS DENIED on %object%.",
      )
      return _response([denied])

    stash = int(state.get("creditsStash", 0))
    state["locked"] = False
    state["creditsStash"] = 0
    obj["state"] = state
    obj["updatedAtMs"] = now_ms
    credits += stash
    tx.set(obj_ref, obj, merge=True)
    _save_entity()

    unlock_msg = _resolve_moo_message_server(
        obj, "unlock_msg", parents, tokens,
        fallback="CLACK-HISS! %object% pops open.",
    )
    room_msg = _resolve_moo_message_server(
        obj, "ounlock_msg", parents, tokens,
        fallback="%actor% unlocks %object%.",
    )
    _emit_event(room_msg)
    lines = [unlock_msg]
    if stash > 0:
      lines.append(f"You loot {stash}c! Credits: {credits}c")
    return _response(lines)

  # --- LOCK / OPEN / CLOSE / KNOCK (proto_door) ---
  if action in ("lock", "open", "close", "knock"):
    obj_id = target_id
    if not obj_id:
      return _response([f"Specify a door to {action}."])
    obj, obj_ref, parents = _load_object_and_parents(obj_id)
    if not obj:
      return _response([f'No door matching "{obj_id}" found.'])
    state = dict(obj.get("state") or {})
    tokens = {"actor": actor_handle}

    if action == "knock":
      caller_msg = _resolve_moo_message_server(
          obj, "knock_msg", parents, tokens,
          fallback="You knock firmly on %object%.",
      )
      room_msg = _resolve_moo_message_server(
          obj, "oknock_msg", parents, tokens,
          fallback="KNOCK-KNOCK! Someone knocks on %object%.",
      )
      _emit_event(room_msg)
      linked_room = str(state.get("linkedRoomId") or "")
      home_room = str(obj.get("roomId") or "")
      other_room = (
          home_room
          if linked_room == room_id and home_room and home_room != room_id
          else linked_room
      )
      if other_room and other_room != room_id:
        other_evt = db.collection(
            f"{_TERMINAL_LIVE_ROOT}/rooms/{other_room}/events"
        ).document()
        tx.set(
            other_evt,
            _default_room_event(
                other_room, caller_uid, actor_handle, room_msg, now_ms
            ),
        )
      return _response([caller_msg])

    expected = str(state.get("passcode") or "")
    keyholders = [str(k) for k in (state.get("keyholders") or [])]
    is_owner_or_key = (
        str(obj.get("ownerId") or "") == caller_uid
        or caller_uid in keyholders
    )
    code_ok = bool(expected) and bool(code) and code.strip() == expected

    if action == "lock":
      if not (is_owner_or_key or code_ok):
        return _response(["DENIED: You need ownership, a key, or the passcode to lock this door."])
      state["locked"] = True
      state["open"] = False
      obj["state"] = state
      obj["updatedAtMs"] = now_ms
      tx.set(obj_ref, obj, merge=True)
      msg = _resolve_moo_message_server(
          obj, "lock_msg", parents, tokens,
          fallback="CLICK-CLACK! You bolt %object%.",
      )
      omsg = _resolve_moo_message_server(
          obj, "olock_msg", parents, tokens,
          fallback="%actor% locks %object%.",
      )
      _emit_event(omsg)
      return _response([msg])

    if action == "open":
      if state.get("locked", False):
        denied = _resolve_moo_message_server(
            obj, "locked_msg", parents, tokens,
            fallback="ACCESS DENIED — %object% stays bolted.",
        )
        return _response([denied])
      state["open"] = True
      obj["state"] = state
      obj["updatedAtMs"] = now_ms
      tx.set(obj_ref, obj, merge=True)
      msg = _resolve_moo_message_server(
          obj, "open_msg", parents, tokens,
          fallback="You push %object% open.",
      )
      omsg = _resolve_moo_message_server(
          obj, "oopen_msg", parents, tokens,
          fallback="%actor% opens %object%.",
      )
      _emit_event(omsg)
      return _response([msg])

    if action == "close":
      state["open"] = False
      obj["state"] = state
      obj["updatedAtMs"] = now_ms
      tx.set(obj_ref, obj, merge=True)
      msg = _resolve_moo_message_server(
          obj, "close_msg", parents, tokens,
          fallback="You pull %object% shut.",
      )
      omsg = _resolve_moo_message_server(
          obj, "oclose_msg", parents, tokens,
          fallback="%actor% closes %object%.",
      )
      _emit_event(omsg)
      return _response([msg])

  # --- CUBE HOTEL: rent_cube / enter_cube / checkout_cube ---
  if action in ("rent_cube", "enter_cube", "checkout_cube"):
    cube_room_id = f"cube_{caller_uid}"
    cube_ref = db.document(f"{_TERMINAL_LIVE_ROOT}/rooms/{cube_room_id}")
    cube_snap = cube_ref.get(transaction=tx)

    if action == "checkout_cube":
      if not cube_snap.exists and room_id != cube_room_id:
        return _response(["You do not currently have a rented sleeper cube."])
      cube_data = dict(cube_snap.to_dict() or {}) if cube_snap.exists else {}
      return_lobby = str(cube_data.get("lobbyRoomId") or _TERMINAL_CUBE_LOBBY_ROOM)
      lobby_doc = _get_room_doc(return_lobby)
      lobby_title = str(lobby_doc.get("title") or return_lobby) if lobby_doc else return_lobby
      if cube_snap.exists:
        tx.delete(cube_ref)
      entity["cubeRoomId"] = ""
      entity["currentRoomId"] = return_lobby
      _save_entity()
      res = _response([
          "Checked out of your sleeper cube. The hatch resets for the next tenant.",
          f"Returned to {lobby_title}.",
      ])
      res["nextRoomId"] = return_lobby
      return res

    if not _is_cube_lobby(room_id) and room_id != cube_room_id:
      return _response([
          "Head to a Cube Hotel Lobby to rent or enter your sleeper cube."
      ])

    if action == "enter_cube":
      if not cube_snap.exists:
        return _response([
            f'You do not have an active cube yet. Type "rent cube" ({_TERMINAL_CUBE_RENT_CREDITS}c).'
        ])
      entity["currentRoomId"] = cube_room_id
      entity["cubeRoomId"] = cube_room_id
      _save_entity()
      res = _response([
          "Your wrist token flashes green. The sleeper cube hatch glides open.",
      ])
      res["nextRoomId"] = cube_room_id
      return res

    # rent_cube
    if is_anonymous:
      return _response([
          "DENIED: Sign in with a registered bqopd account to rent a private sleeper cube."
      ])
    if cube_snap.exists:
      entity["currentRoomId"] = cube_room_id
      entity["cubeRoomId"] = cube_room_id
      _save_entity()
      res = _response([
          "You already have an active sleeper cube — stepping back inside (no extra charge).",
      ])
      res["nextRoomId"] = cube_room_id
      return res

    if credits < _TERMINAL_CUBE_RENT_CREDITS:
      return _response([
          f"Insufficient credits ({credits}c < {_TERMINAL_CUBE_RENT_CREDITS}c)."
      ])

    credits -= _TERMINAL_CUBE_RENT_CREDITS
    short_tag = caller_uid[:4].upper()
    lobby_id = room_id if _is_cube_lobby(room_id) else _TERMINAL_CUBE_LOBBY_ROOM
    cube_doc = {
        "sectorId": "sector_7g",
        "title": f"Cube #{short_tag} (@{actor_handle}'s Sleeper Pod)",
        "description": (
            "Soundproof fiberglass sleeper cube with warm amber strip lighting, "
            "a folded thermal blanket, and a sealed hatch back to the lobby. "
            "Safe logout zone — nobody else can enter."
        ),
        "exits": {
            "out": lobby_id,
            "lobby": lobby_id,
        },
        "lobbyRoomId": lobby_id,
        "linkedPageIds": [],
        "objects": [],
        "occupantIds": [],
        "accessMode": "private_owner",
        "safeZone": True,
        "reentryBlocked": False,
        "ownerId": caller_uid,
        "updatedAtMs": now_ms,
    }
    tx.set(cube_ref, cube_doc)
    entity["currentRoomId"] = cube_room_id
    entity["cubeRoomId"] = cube_room_id
    _save_entity()
    _emit_event(f"{actor_handle} slides into a private sleeper cube.")
    res = _response([
        f"Cube #{short_tag} assigned for {_TERMINAL_CUBE_RENT_CREDITS}c (Credits: {credits}c).",
        "Safe logout zone — type 'out' to return to the lobby, or 'checkout' to release the cube.",
    ])
    res["nextRoomId"] = cube_room_id
    return res

  def _spawn_clone_vat(gen: int, preferred_exit_room_id: str = "") -> str:
    nonlocal actor_handle
    vat_room_id = f"vat_{caller_uid}_{gen}"
    short_tag = caller_uid[:4].upper()
    exit_room_id, exit_title = _resolve_vat_exit_room(
        preferred_exit_room_id or str(entity.get("vatExitRoomId") or "")
    )
    tpl = _load_clone_template(exit_room_id)

    # Read per-template clone counter BEFORE any transaction write!
    counter_ref = db.document(f"{_TERMINAL_LIVE_ROOT}/clone_counters/{exit_room_id}")
    counter_snap = counter_ref.get(transaction=tx)
    prev_count = int((counter_snap.to_dict() or {}).get("count") or 0) if counter_snap.exists else 0
    edition_num = prev_count + 1 if is_anonymous else prev_count

    assigned_handle = actor_handle
    if is_anonymous:
      base_name = str(tpl.get("handle") or "Clone").strip()
      assigned_handle = f"{base_name} ({edition_num})"[:60]
      actor_handle = assigned_handle
      entity["handle"] = assigned_handle
      tx.set(
          counter_ref,
          {
              "count": edition_num,
              "exitRoomId": exit_room_id,
              "templateNpcId": tpl["templateNpcId"],
              "updatedAtMs": now_ms,
          },
          merge=True,
      )

    vat_ref = db.document(f"{_TERMINAL_LIVE_ROOT}/rooms/{vat_room_id}")
    vat_doc = {
        "sectorId": "sector_7g",
        "title": f"Clone Vat #{short_tag}-{gen} (Decanting Bay)",
        "description": (
            "You wake inside warm saline gel beneath a hissing fiber-optic canopy. "
            f"A single green hatch leads 'out' to {exit_title}. Once you step "
            "through, this vat drains and seals permanently — there is no way back inside."
        ),
        "exits": {
            "out": exit_room_id,
            "exit": exit_room_id,
        },
        "vatExitRoomId": exit_room_id,
        "factionId": tpl["factionId"],
        "templateNpcId": tpl["templateNpcId"],
        "cloneHandle": assigned_handle,
        "cloneEdition": edition_num if is_anonymous else gen,
        "linkedPageIds": [],
        "objects": [],
        "occupantIds": [],
        "accessMode": "one_way_spawn",
        "safeZone": True,
        "reentryBlocked": False,
        "ownerId": caller_uid,
        "cloneGen": gen,
        "updatedAtMs": now_ms,
    }
    tx.set(vat_ref, vat_doc)
    entity["currentRoomId"] = vat_room_id
    entity["vatRoomId"] = vat_room_id
    entity["vatExitRoomId"] = exit_room_id
    entity["factionId"] = tpl["factionId"]
    entity["templateNpcId"] = tpl["templateNpcId"]
    entity["level"] = tpl["level"]
    entity["cloneGen"] = gen
    if is_anonymous:
      entity["cloneEdition"] = edition_num
    return vat_room_id

  # --- CLONE VAT: enter_vat (initial spawn) / seal_vat (one-way exit) ---
  if action == "enter_vat":
    existing_vat = str(entity.get("vatRoomId") or "")
    gen = int(entity.get("cloneGen") or 1)
    if existing_vat and existing_vat.startswith(f"vat_{caller_uid}_"):
      v_ref = db.document(f"{_TERMINAL_LIVE_ROOT}/rooms/{existing_vat}")
      v_snap = v_ref.get(transaction=tx)
      if v_snap.exists and not (v_snap.to_dict() or {}).get("reentryBlocked", False):
        entity["currentRoomId"] = existing_vat
        _save_entity()
        res = _response([
            "Nutrient pumps hum around you. Type 'out' or 'exit' to step out of the vat.",
        ])
        res["nextRoomId"] = existing_vat
        return res
      gen = max(gen + 1, 2)

    vat_room_id = _spawn_clone_vat(gen, preferred_exit_room_id=target_id)
    _save_entity()
    res = _response([
        f"Decanting complete — {actor_handle} online.",
        "Type 'out' or 'exit' to step out of the vat. It drains and closes behind you forever.",
    ])
    res["nextRoomId"] = vat_room_id
    res["assignedHandle"] = actor_handle
    return res

  if action == "seal_vat":
    if not room_id.startswith(f"vat_{caller_uid}_"):
      return _response(["You are not inside your Clone Vat."])
    v_ref = db.document(f"{_TERMINAL_LIVE_ROOT}/rooms/{room_id}")
    v_snap = v_ref.get(transaction=tx)
    vat_data = dict(v_snap.to_dict() or {}) if v_snap.exists else {}
    stored_exit = str(vat_data.get("vatExitRoomId") or "")
    exit_room_id, _ = _resolve_vat_exit_room(stored_exit)
    # Perform ALL Firestore transaction reads before any write/delete!
    tpl = _load_clone_template(exit_room_id) if is_anonymous else None
    if v_snap.exists:
      tx.delete(v_ref)
    entity["currentRoomId"] = exit_room_id
    entity["vatRoomId"] = ""
    _save_entity()
    # Step 6: when a disposable guest clone steps out of the vat, register its body
    # in `npcs/clone_<uid>` so it persists as a low-level NPC even after tab close.
    if is_anonymous and tpl is not None:
      clone_npc_id = f"clone_{caller_uid}"
      clone_npc_ref = db.document(f"{npcs_col}/{clone_npc_id}")
      tx.set(
          clone_npc_ref,
          {
              "id": clone_npc_id,
              "handle": actor_handle,
              "aliases": [actor_handle.lower(), "clone"],
              "roomId": exit_room_id,
              "cloneVatExitRoomId": exit_room_id,
              "templateNpcId": tpl["templateNpcId"],
              "factionId": str(vat_data.get("factionId") or tpl["factionId"]),
              "level": tpl["level"],
              "alive": True,
              "hp": tpl["maxHp"],
              "maxHp": tpl["maxHp"],
              "lootCredits": tpl["lootCredits"],
              "defeatedBy": "",
              "isGuestClone": True,
              "npcControlled": False,
              "ownerUid": caller_uid,
              "updatedAtMs": now_ms,
          },
          merge=True,
      )
    exit_evt = db.collection(
        f"{_TERMINAL_LIVE_ROOT}/rooms/{exit_room_id}/events"
    ).document()
    tx.set(
        exit_evt,
        _default_room_event(
            exit_room_id,
            caller_uid,
            actor_handle,
            f"{actor_handle} stumbles out of a steaming clone hatch.",
            now_ms,
        ),
    )
    res = _response([
        "The hatch hisses shut and drains behind you. That Clone Vat is permanently sealed.",
    ])
    res["nextRoomId"] = exit_room_id
    return res

  # --- ABANDON CLONE (Step 6: turn disconnected guest clone into full low-level NPC) ---
  if action == "abandon_clone":
    if not is_anonymous:
      return _response(["Only disposable guest clones become NPCs on disconnect."])
    if room_id.startswith("vat_") or room_id.startswith("cube_"):
      return _response(["Clone stayed inside a private chamber."])
    clone_npc_id = f"clone_{caller_uid}"
    clone_npc_ref = db.document(f"{npcs_col}/{clone_npc_id}")
    existing_snap = clone_npc_ref.get(transaction=tx)
    existing = dict(existing_snap.to_dict() or {}) if existing_snap.exists else {}
    alive = existing.get("alive", True)
    hp_val = int(existing.get("hp", 18))
    max_hp_val = int(existing.get("maxHp", 18))
    tx.set(
        clone_npc_ref,
        {
            "id": clone_npc_id,
            "handle": str(existing.get("handle") or actor_handle),
            "aliases": [actor_handle.lower(), "clone"],
            "roomId": room_id,
            "alive": alive,
            "hp": hp_val,
            "maxHp": max_hp_val,
            "lootCredits": int(existing.get("lootCredits", 15)),
            "defeatedBy": str(existing.get("defeatedBy") or ""),
            "isGuestClone": True,
            "npcControlled": True,
            "ownerUid": caller_uid,
            "abandonedAtMs": now_ms,
            "updatedAtMs": now_ms,
        },
        merge=True,
    )
    if alive:
      _emit_event(
          f"{actor_handle} goes slack-eyed and stands still — the link has gone dead."
      )
    return _response([f"{actor_handle} left behind as an NPC in {room_id}."])

  # --- KILL / ATTACK ---
  if action == "kill":
    if _is_safe_zone(room_id):
      return _response(["SAFE ZONE — weapons are locked out inside this room."])
    raw_target = (target_id or "").strip()
    if not raw_target:
      return _response(["Kill whom? Specify an NPC or player in this room."])

    # PvP branch: explicit `player:<uid>` target
    if raw_target.startswith("player:"):
      victim_uid = raw_target[len("player:"):].strip()
      if not victim_uid or victim_uid == caller_uid:
        return _response(["You can't attack yourself."])
      victim_ref = db.document(f"{_TERMINAL_LIVE_ROOT}/entities/{victim_uid}")
      victim_snap = victim_ref.get(transaction=tx)
      if not victim_snap.exists:
        return _response(["No player matching that target in this room."])
      victim = dict(victim_snap.to_dict() or {})
      victim_name = str(victim.get("handle") or victim_uid[:8])
      if str(victim.get("currentRoomId") or "") != room_id:
        return _response([f"{victim_name} is no longer in this room."])

      victim_max_hp = int(victim.get("maxHp", _TERMINAL_DEFAULT_HP))
      victim_hp = int(victim.get("hp", victim_max_hp))
      player_dmg = rand.randint(8, 16)
      victim_hp = max(0, victim_hp - player_dmg)
      victim["updatedAtMs"] = now_ms
      out = [
          f"You strike {victim_name} for {player_dmg} dmg! ({victim_hp}/{victim_max_hp} HP)"
      ]

      if victim_hp <= 0:
        victim_credits = int(victim.get("credits", _TERMINAL_DEFAULT_CREDITS))
        loot = min(25, max(0, victim_credits))
        victim["credits"] = victim_credits - loot
        credits += loot
        next_gen = int(victim.get("cloneGen") or 1) + 1
        victim_vat_id = f"vat_{victim_uid}_{next_gen}"
        short_tag = victim_uid[:4].upper()
        victim_exit_id, victim_exit_title = _resolve_vat_exit_room(
            str(victim.get("vatExitRoomId") or "")
        )
        victim_vat_ref = db.document(f"{_TERMINAL_LIVE_ROOT}/rooms/{victim_vat_id}")
        tx.set(
            victim_vat_ref,
            {
                "sectorId": "sector_7g",
                "title": f"Clone Vat #{short_tag}-{next_gen} (Decanting Bay)",
                "description": (
                    "You wake inside warm saline gel beneath a hissing fiber-optic canopy. "
                    f"A single green hatch leads 'out' to {victim_exit_title}. Once you step "
                    "through, this vat drains and seals permanently — there is no way back inside."
                ),
                "exits": {
                    "out": victim_exit_id,
                    "exit": victim_exit_id,
                },
                "vatExitRoomId": victim_exit_id,
                "linkedPageIds": [],
                "objects": [],
                "occupantIds": [],
                "accessMode": "one_way_spawn",
                "safeZone": True,
                "reentryBlocked": False,
                "ownerId": victim_uid,
                "cloneGen": next_gen,
                "updatedAtMs": now_ms,
            },
        )
        victim["hp"] = victim_max_hp
        victim["maxHp"] = victim_max_hp
        victim["currentRoomId"] = victim_vat_id
        victim["vatRoomId"] = victim_vat_id
        victim["cloneGen"] = next_gen
        tx.set(victim_ref, victim, merge=True)
        _save_entity()
        _emit_event(
            f"FLATLINED: {actor_handle} takes down {victim_name} — consciousness snapped to a fresh Clone Vat!"
        )
        if loot > 0:
          out.append(
              f"TARGET DOWN! {victim_name} flatlines! You loot {loot}c (Credits: {credits}c)."
          )
        else:
          out.append(f"TARGET DOWN! {victim_name} flatlines!")
        return _response(out)

      victim["hp"] = victim_hp
      victim["maxHp"] = victim_max_hp
      tx.set(victim_ref, victim, merge=True)
      _save_entity()
      _emit_event(
          f"{actor_handle} strikes {victim_name} for {player_dmg} dmg! ({victim_hp}/{victim_max_hp} HP)"
      )
      return _response(out)

    # NPC branch
    npc_id = raw_target
    npc, npc_ref = _load_npc(npc_id)
    if not npc:
      return _response([f'No target matching "{npc_id}" in this room.'])
    npc_room_id = str(npc.get("roomId") or "")
    if npc_room_id and npc_room_id != room_id:
      return _response([f'No target matching "{npc.get("handle") or npc_id}" in this room.'])
    npc_name = str(npc.get("handle") or npc_id)
    if not npc.get("alive", True):
      by = str(npc.get("defeatedBy") or "someone")
      return _response([f"{npc_name} is already DEAD (dropped by {by})."])

    player_dmg = rand.randint(10, 18)
    npc_hp = max(0, int(npc.get("hp", 28)) - player_dmg)
    npc["hp"] = npc_hp
    npc["updatedAtMs"] = now_ms
    out = [f"You strike {npc_name} for {player_dmg} dmg! ({npc_hp}/{npc.get('maxHp', 28)} HP)"]

    if npc_hp <= 0:
      loot = int(npc.get("lootCredits", 50))
      npc["alive"] = False
      npc["defeatedBy"] = actor_handle
      credits += loot
      tx.set(npc_ref, npc, merge=True)
      _save_entity()
      _emit_event(f"TARGET DOWN: {actor_handle} takes out {npc_name}!")
      out.append(f"TARGET DOWN! {npc_name} collapses. You loot {loot}c (Credits: {credits}c).")
      return _response(out)

    npc_dmg = rand.randint(3, 7)
    hp = hp - npc_dmg

    if hp <= 0:
      next_gen = int(entity.get("cloneGen") or 1) + 1
      hp = max_hp
      # Spawn vat (which reads canonical_prime) BEFORE writing npc_ref!
      vat_room_id = _spawn_clone_vat(next_gen)
      tx.set(npc_ref, npc, merge=True)
      _save_entity()
      _emit_event(
          f"FLATLINED: {actor_handle} goes down to {npc_name} — consciousness snapped to a fresh Clone Vat!"
      )
      out.append(f"{npc_name} fires back for {npc_dmg} dmg!")
      out.append(
          f"FLATLINED — you wake gasping inside CLONE VAT #{next_gen} ({hp}/{max_hp} HP). Type 'out' to return to the Alley."
      )
      res = _response(out)
      res["respawned"] = True
      res["nextRoomId"] = vat_room_id
      return res

    tx.set(npc_ref, npc, merge=True)
    _save_entity()
    _emit_event(f"{actor_handle} trades shots with {npc_name} ({npc_hp} HP left)!")
    out.append(f"{npc_name} fires back for {npc_dmg} dmg! (Your HP: {hp}/{max_hp})")
    return _response(out)

  raise https_fn.HttpsError(
      code=https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
      message=f"Unsupported terminal action: {action}",
  )


@https_fn.on_call(memory=256, timeout_sec=30)
def terminal_action(req: https_fn.CallableRequest) -> Dict[str, Any]:
  """Transactional multiplayer verb endpoint for `3. TERMINAL CONSOLE` (Phase 4+)."""
  caller_uid, caller_token = _require_auth(
      req, require_verified=False, allow_anonymous=True
  )
  firebase_info = caller_token.get("firebase")
  is_anonymous = (
      isinstance(firebase_info, dict)
      and firebase_info.get("sign_in_provider") == "anonymous"
  )
  db = firestore.client()
  _enforce_rate_limit(
      caller_uid,
      caller_token,
      "terminal_action",
      max_requests=30,
      window_seconds=60,
      db=db,
  )

  data = req.data or {}
  action = str(data.get("action") or "").strip().lower()
  if action not in (
      "buy",
      "listen",
      "unlock",
      "lock",
      "knock",
      "open",
      "close",
      "rent_cube",
      "enter_cube",
      "checkout_cube",
      "enter_vat",
      "seal_vat",
      "abandon_clone",
      "kill",
      "status",
      "inventory",
  ):
    raise https_fn.HttpsError(
        code=https_fn.FunctionsErrorCode.INVALID_ARGUMENT,
        message="Invalid action.",
    )

  room_id = str(data.get("roomId") or _TERMINAL_DEFAULT_ROOM).strip()[:80]
  target_id = str(data.get("targetId") or "").strip()[:80]
  code = str(data.get("code") or "").strip()[:16]
  raw_handle = str(data.get("handle") or "").strip()[:60]
  if not raw_handle:
    if is_anonymous:
      raw_handle = f"Clone_{caller_uid[:4].upper()}"
    else:
      email = str(caller_token.get("email") or "")
      raw_handle = email.split("@")[0][:60] if "@" in email else f"Runner_{caller_uid[:6]}"

  now_ms = int(time.time() * 1000)
  transaction = db.transaction()

  @firestore.transactional
  def _run(tx: Any) -> Dict[str, Any]:
    return _execute_terminal_action_tx(
        tx,
        db,
        caller_uid=caller_uid,
        caller_handle=raw_handle,
        action=action,
        room_id=room_id,
        target_id=target_id,
        code=code,
        now_ms=now_ms,
        is_anonymous=is_anonymous,
    )

  return _run(transaction)


# ---------------------------------------------------------------------------
# Scheduled Cleanup: Stale Anonymous Auth Users & Orphaned Guest Clone Docs
# ---------------------------------------------------------------------------

_ANON_AUTH_MAX_AGE_DAYS = 14
_ANON_AUTH_MAX_DELETES_PER_RUN = 500
_ANON_AUTH_DELETE_BATCH_SIZE = 100
_MS_PER_DAY = 86_400_000


def _is_anonymous_auth_user(user: Any) -> bool:
  """Returns True only when a Firebase Auth UserRecord is strictly anonymous."""
  if getattr(user, "provider_data", None):
    return False
  if getattr(user, "email", None):
    return False
  if getattr(user, "phone_number", None):
    return False
  if getattr(user, "custom_claims", None):
    return False
  return True


def _user_last_activity_ms(user: Any) -> Optional[int]:
  """Returns the newest valid activity timestamp (ms since epoch) for a user."""
  meta = getattr(user, "user_metadata", None)
  if meta is None:
    return None
  candidates: List[int] = []
  for attr in (
      "last_refresh_timestamp",
      "last_sign_in_timestamp",
      "creation_timestamp",
  ):
    val = getattr(meta, attr, None)
    if isinstance(val, (int, float)) and val > 0:
      candidates.append(int(val))
  return max(candidates) if candidates else None


def _delete_collection_docs(col_ref: Any, batch_limit: int = 200) -> int:
  """Deletes all documents inside a subcollection reference."""
  deleted = 0
  for snap in col_ref.limit(batch_limit).stream():
    snap.reference.delete()
    deleted += 1
  return deleted


def _cleanup_orphaned_guest_clone_docs(db: Any, uid: str) -> int:
  """Removes orphaned terminal Firestore documents for a deleted anonymous UID."""
  deleted_docs = 0
  ent_ref = db.document(f"{_TERMINAL_LIVE_ROOT}/entities/{uid}")
  ent_snap = ent_ref.get()
  if ent_snap.exists:
    ent_data = ent_snap.to_dict() or {}
    current_room_id = str(ent_data.get("currentRoomId") or "").strip()
    vat_room_id = str(ent_data.get("vatRoomId") or "").strip()

    if current_room_id:
      pres_ref = db.document(
          f"{_TERMINAL_LIVE_ROOT}/rooms/{current_room_id}/presence/{uid}"
      )
      if pres_ref.get().exists:
        pres_ref.delete()
        deleted_docs += 1

    if vat_room_id and vat_room_id.startswith(f"vat_{uid}_"):
      vat_ref = db.document(f"{_TERMINAL_LIVE_ROOT}/rooms/{vat_room_id}")
      for sub_name in ("events", "presence"):
        deleted_docs += _delete_collection_docs(vat_ref.collection(sub_name))
      if vat_ref.get().exists:
        vat_ref.delete()
        deleted_docs += 1

    if ent_data.get("isGuestClone") is not False:
      ent_ref.delete()
      deleted_docs += 1

  clone_npc_ref = db.document(f"{_TERMINAL_LIVE_ROOT}/npcs/clone_{uid}")
  clone_npc_snap = clone_npc_ref.get()
  if clone_npc_snap.exists:
    clone_npc_data = clone_npc_snap.to_dict() or {}
    if clone_npc_data.get("isGuestClone") is True:
      clone_npc_ref.delete()
      deleted_docs += 1

  return deleted_docs


def _cleanup_stale_anonymous_users(
    db: Any,
    *,
    now_ms: Optional[int] = None,
    max_age_days: int = _ANON_AUTH_MAX_AGE_DAYS,
    max_deletes: int = _ANON_AUTH_MAX_DELETES_PER_RUN,
    batch_size: int = _ANON_AUTH_DELETE_BATCH_SIZE,
) -> Dict[str, Any]:
  """Finds and deletes stale anonymous Firebase Auth users and their orphaned clone docs."""
  effective_now_ms = int(now_ms if now_ms is not None else time.time() * 1000)
  clamped_days = max(1, min(365, int(max_age_days)))
  cutoff_ms = effective_now_ms - clamped_days * _MS_PER_DAY

  scanned = 0
  stale_uids: List[str] = []
  page_token: Optional[str] = None

  while len(stale_uids) < max_deletes:
    page = auth.list_users(page_token=page_token, max_results=1000)
    for user in getattr(page, "users", []) or []:
      scanned += 1
      if not _is_anonymous_auth_user(user):
        continue
      last_activity = _user_last_activity_ms(user)
      if last_activity is None or last_activity >= cutoff_ms:
        continue
      stale_uids.append(user.uid)
      if len(stale_uids) >= max_deletes:
        break
    page_token = getattr(page, "next_page_token", None)
    if not page_token:
      break

  deleted_auth = 0
  auth_errors = 0
  deleted_docs = 0

  for i in range(0, len(stale_uids), batch_size):
    chunk = stale_uids[i : i + batch_size]
    result = auth.delete_users(chunk)
    failed_indices = set()
    for err in getattr(result, "errors", []) or []:
      idx = getattr(err, "index", None)
      if isinstance(idx, int):
        failed_indices.add(idx)
      auth_errors += 1

    for idx, uid in enumerate(chunk):
      if idx in failed_indices:
        continue
      deleted_auth += 1
      try:
        deleted_docs += _cleanup_orphaned_guest_clone_docs(db, uid)
      except Exception as exc:
        print(
            f"[cleanup_stale_anonymous_users] Firestore cleanup error for {uid}: "
            f"{_redact_secrets(exc)}"
        )

  summary = {
      "scanned": scanned,
      "stale_found": len(stale_uids),
      "deleted_auth_users": deleted_auth,
      "auth_delete_errors": auth_errors,
      "deleted_firestore_docs": deleted_docs,
      "cutoff_days": clamped_days,
  }
  print(f"[cleanup_stale_anonymous_users] {json.dumps(summary)}")
  return summary


@scheduler_fn.on_schedule(
    schedule="every 24 hours",
    memory=256,
    timeout_sec=300,
)
def cleanup_stale_anonymous_users(event: scheduler_fn.ScheduledEvent) -> None:
  """Daily scheduled job removing stale anonymous Auth users and orphaned clone docs."""
  del event  # Unused; triggered on schedule.
  raw_days = os.environ.get("ANON_AUTH_MAX_AGE_DAYS", "")
  try:
    max_age_days = int(raw_days) if raw_days.strip() else _ANON_AUTH_MAX_AGE_DAYS
  except ValueError:
    max_age_days = _ANON_AUTH_MAX_AGE_DAYS
  db = firestore.client()
  _cleanup_stale_anonymous_users(db, max_age_days=max_age_days)