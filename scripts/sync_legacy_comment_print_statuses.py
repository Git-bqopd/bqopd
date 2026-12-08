"""Backfill `printStatus: 'printed'` on legacy comment documents.

Pre-`dfea5c0` documents in `artifacts/bqopd/public/data/comments` lack a
`printStatus` field. While `firestore.rules` falls back to `'printed'` via
`resource.data.get('printStatus', 'printed')`, Firestore queries filtering
`where('printStatus', '==', 'printed')` skip documents where the field is
absent.

For historical letter-column transcriptions (`sourceType == 'letter_column'`)
that have a `contentId`, this script also backfills `genesisImageId` and
`printedImageIds: [contentId]` when unset so they render in the printed
section of the unified Comments Panel.

Usage:
  python scripts/sync_legacy_comment_print_statuses.py --dry-run
  python scripts/sync_legacy_comment_print_statuses.py --apply
"""

import argparse
import sys
from typing import Any, Dict, List, Tuple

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


def compute_backfill_updates(data: Dict[str, Any]) -> Dict[str, Any]:
  """Returns the minimal dict of fields to backfill on a comment doc, or {}."""
  updates: Dict[str, Any] = {}

  raw_status = str(data.get("printStatus") or "").strip()
  if not raw_status:
    updates["printStatus"] = "printed"

  if str(data.get("sourceType") or "").strip() == "letter_column":
    content_id = str(
        data.get("contentId") or data.get("aboutImageId") or ""
    ).strip()
    if content_id:
      existing_genesis = str(data.get("genesisImageId") or "").strip()
      if not existing_genesis:
        updates["genesisImageId"] = content_id

      existing_printed = data.get("printedImageIds")
      has_printed_ids = isinstance(existing_printed, list) and any(
          str(x).strip() for x in existing_printed
      )
      if not has_printed_ids:
        updates["printedImageIds"] = [content_id]

  return updates


def sync_legacy_comment_print_statuses(apply_changes: bool) -> int:
  db = init_firestore()
  comments_col = (
      db.collection("artifacts")
      .document("bqopd")
      .collection("public")
      .document("data")
      .collection("comments")
  )

  total_docs = 0
  already_current = 0
  queued_docs = 0
  to_update: List[Tuple[Any, Dict[str, Any]]] = []

  for doc in comments_col.stream():
    total_docs += 1
    data = doc.to_dict() or {}
    if str(data.get("printStatus") or "").strip() == "queued":
      queued_docs += 1

    updates = compute_backfill_updates(data)
    if not updates:
      already_current += 1
    else:
      to_update.append((doc.reference, updates))

  print(
      f"Scanned {total_docs} comment(s) | Already current: {already_current} |"
      f" Queued: {queued_docs} | Need backfill: {len(to_update)}"
  )

  if not to_update:
    print("All comment documents already have printStatus populated.")
    return 0

  if not apply_changes:
    print("Dry run only — no changes written. Re-run with --apply to update.")
    for ref, updates in to_update[:15]:
      print(f"  [would update] comments/{ref.id}: {updates}")
    if len(to_update) > 15:
      print(f"  ... and {len(to_update) - 15} more.")
    return len(to_update)

  batch = db.batch()
  ops_in_batch = 0
  updated = 0
  for ref, updates in to_update:
    batch.update(ref, updates)
    ops_in_batch += 1
    updated += 1
    if ops_in_batch >= BATCH_LIMIT:
      batch.commit()
      batch = db.batch()
      ops_in_batch = 0

  if ops_in_batch > 0:
    batch.commit()

  print(f"[Success] Backfilled {updated} legacy comment document(s).")
  return updated


def main() -> None:
  parser = argparse.ArgumentParser(
      description="Backfill printStatus='printed' on legacy comment documents."
  )
  mode = parser.add_mutually_exclusive_group()
  mode.add_argument(
      "--dry-run",
      action="store_true",
      help="Inspect affected comment docs without writing (default).",
  )
  mode.add_argument(
      "--apply",
      action="store_true",
      help="Write backfill fields to affected comment docs.",
  )
  args = parser.parse_args()
  sync_legacy_comment_print_statuses(apply_changes=bool(args.apply))


if __name__ == "__main__":
  main()
