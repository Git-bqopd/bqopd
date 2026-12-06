"""Backfill `status: 'published'` on all images belonging to live fanzines.

When a fanzine has `isLive == True` (or `status == 'live'`), its page images
must have `status == 'published'` so signed-out readers can query them and
record anonymous view increments (`anonListCount` / `anonGridCount`) under
`firestore.rules`.

Usage:
  python scripts/sync_live_fanzine_image_statuses.py --dry-run
  python scripts/sync_live_fanzine_image_statuses.py --apply
"""

import argparse
import sys
from typing import Set

import firebase_admin
from firebase_admin import firestore

PROJECT_ID = "bqopd-9ce06"
BATCH_LIMIT = 400


def init_firestore() -> firestore.Client:
  if not firebase_admin._apps:
    try:
      firebase_admin.initialize_app(options={"projectId": PROJECT_ID})
    except Exception as e:
      print(f"[Error] Failed to initialize Firebase Admin SDK: {e}")
      sys.exit(1)
  return firestore.client()


def sync_live_fanzine_image_statuses(apply_changes: bool) -> int:
  db = init_firestore()

  live_fanzines = {}
  for doc in db.collection("fanzines").where(
      filter=firestore.FieldFilter("isLive", "==", True)
  ).stream():
    live_fanzines[doc.id] = doc
  for doc in db.collection("fanzines").where(
      filter=firestore.FieldFilter("status", "==", "live")
  ).stream():
    live_fanzines[doc.id] = doc

  print(f"Found {len(live_fanzines)} live fanzine(s).")

  image_ids: Set[str] = set()
  for fz_id, fz_doc in live_fanzines.items():
    for page_doc in fz_doc.reference.collection("pages").stream():
      p_data = page_doc.to_dict() or {}
      img_id = str(p_data.get("imageId") or "").strip()
      if img_id:
        image_ids.add(img_id)

    for img_doc in db.collection("images").where(
        filter=firestore.FieldFilter("folioContext", "==", fz_id)
    ).stream():
      image_ids.add(img_doc.id)

  print(f"Collected {len(image_ids)} unique image ID(s) across live fanzines.")

  to_update = []
  missing_docs = 0
  already_published = 0

  sorted_ids = sorted(image_ids)
  refs = [db.collection("images").document(img_id) for img_id in sorted_ids]
  for i in range(0, len(refs), 200):
    chunk_refs = refs[i : i + 200]
    for snap in db.get_all(chunk_refs):
      if not snap.exists:
        missing_docs += 1
        continue
      data = snap.to_dict() or {}
      if data.get("status") == "published":
        already_published += 1
      else:
        to_update.append((snap.reference, data.get("status")))

  print(
      f"Already published: {already_published} | Missing image docs: {missing_docs}"
      f" | Need status='published': {len(to_update)}"
  )

  if not to_update:
    print("All live fanzine images already have status == 'published'.")
    return 0

  if not apply_changes:
    print("Dry run only — no changes written. Re-run with --apply to update.")
    for ref, old_status in to_update[:15]:
      print(f"  [would update] images/{ref.id} (was: {old_status!r})")
    if len(to_update) > 15:
      print(f"  ... and {len(to_update) - 15} more.")
    return len(to_update)

  batch = db.batch()
  ops_in_batch = 0
  updated = 0
  for ref, _ in to_update:
    batch.update(ref, {"status": "published"})
    ops_in_batch += 1
    updated += 1
    if ops_in_batch >= BATCH_LIMIT:
      batch.commit()
      batch = db.batch()
      ops_in_batch = 0

  if ops_in_batch > 0:
    batch.commit()

  print(f"[Success] Updated {updated} image document(s) to status='published'.")
  return updated


def main() -> None:
  parser = argparse.ArgumentParser(
      description="Backfill status='published' on images used in live fanzines."
  )
  mode = parser.add_mutually_exclusive_group()
  mode.add_argument(
      "--dry-run",
      action="store_true",
      help="Inspect affected image docs without writing (default).",
  )
  mode.add_argument(
      "--apply",
      action="store_true",
      help="Update affected image docs to status='published'.",
  )
  args = parser.parse_args()
  sync_live_fanzine_image_statuses(apply_changes=bool(args.apply))


if __name__ == "__main__":
  main()
