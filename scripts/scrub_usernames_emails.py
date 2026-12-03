"""One-time cleanup script to remove PII (`email`) from public `usernames/*` docs.

Step 4B of pre_launch_v1.md:
`firestore.rules` allows public reads on `usernames/{handle}`. Earlier client
versions wrote `email` into `usernames/{handle}` during sign-up / handle claim.
This script removes the `email` field from every `usernames/*` document in
Firestore using the Firebase Admin SDK.

Usage:
  # Dry run (inspects count without modifying Firestore):
  python scripts/scrub_usernames_emails.py --dry-run

  # Apply changes:
  python scripts/scrub_usernames_emails.py --apply
"""

import argparse
import sys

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
      print(
          "Tip: Run 'gcloud auth application-default login' or set"
          " GOOGLE_APPLICATION_CREDENTIALS."
      )
      sys.exit(1)
  return firestore.client()


def scrub_usernames_emails(apply_changes: bool) -> int:
  db = init_firestore()
  docs = list(db.collection("usernames").stream())
  affected = [d for d in docs if "email" in (d.to_dict() or {})]

  print(f"Scanned {len(docs)} documents in 'usernames'.")
  print(f"Found {len(affected)} document(s) containing an 'email' field.")

  if not affected:
    print("Nothing to scrub. All 'usernames/*' documents are clean.")
    return 0

  if not apply_changes:
    print("Dry run only — no changes written. Re-run with --apply to remove 'email'.")
    for doc in affected[:10]:
      print(f"  [would scrub] usernames/{doc.id}")
    if len(affected) > 10:
      print(f"  ... and {len(affected) - 10} more.")
    return len(affected)

  batch = db.batch()
  ops_in_batch = 0
  updated = 0

  for doc in affected:
    batch.update(doc.reference, {"email": firestore.DELETE_FIELD})
    ops_in_batch += 1
    updated += 1
    if ops_in_batch >= BATCH_LIMIT:
      batch.commit()
      batch = db.batch()
      ops_in_batch = 0

  if ops_in_batch > 0:
    batch.commit()

  print(f"[Success] Removed 'email' field from {updated} 'usernames/*' document(s).")
  return updated


def main() -> None:
  parser = argparse.ArgumentParser(
      description="Remove 'email' field from public Firestore 'usernames/*' documents."
  )
  mode = parser.add_mutually_exclusive_group()
  mode.add_argument(
      "--dry-run",
      action="store_true",
      help="Count affected documents without writing changes (default).",
  )
  mode.add_argument(
      "--apply",
      action="store_true",
      help="Delete the 'email' field from all affected 'usernames/*' documents.",
  )
  args = parser.parse_args()
  scrub_usernames_emails(apply_changes=bool(args.apply))


if __name__ == "__main__":
  main()
