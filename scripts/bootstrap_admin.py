"""Bootstrap admin utility for bqopd.

Grants the initial set of capability roles (admin, moderator, curator, terminalGM)
to a specific Firebase Auth user UID or email address using the Firebase Admin SDK.

Usage:
  python scripts/bootstrap_admin.py --uid <TARGET_UID>
  python scripts/bootstrap_admin.py --email <TARGET_EMAIL>
  python scripts/bootstrap_admin.py --uid <TARGET_UID> --roles admin,moderator,curator,terminalGM
"""

import argparse
import sys

import firebase_admin
from firebase_admin import auth, credentials, firestore

ALLOWED_ROLES = {"admin", "moderator", "curator", "terminalGM"}


def init_firebase_admin():
  """Initializes firebase_admin using application default credentials or active project."""
  if not firebase_admin._apps:
    try:
      firebase_admin.initialize_app()
    except Exception as e:
      print(f"[Error] Failed to initialize Firebase Admin SDK: {e}")
      print(
          "Tip: Run 'gcloud auth application-default login' or set"
          " GOOGLE_APPLICATION_CREDENTIALS."
      )
      sys.exit(1)


def bootstrap_roles(target_identifier: str, is_email: bool, roles_to_set: list):
  init_firebase_admin()

  # 1. Resolve Auth User
  try:
    if is_email:
      user = auth.get_user_by_email(target_identifier)
    else:
      user = auth.get_user(target_identifier)
  except Exception as e:
    print(f"[Error] User '{target_identifier}' not found in Firebase Auth: {e}")
    sys.exit(1)

  uid = user.uid
  print(f"Found user: {user.email or '(no email)'} [UID: {uid}]")

  # 2. Compute Claims
  existing_claims = dict(user.custom_claims or {})
  print(f"Current claims: {existing_claims}")

  updated_claims = dict(existing_claims)
  roles_mirror = {}
  for role in roles_to_set:
    if role in ALLOWED_ROLES:
      updated_claims[role] = True
      roles_mirror[role] = True

  # 3. Apply Claims via Admin SDK
  auth.set_custom_user_claims(uid, updated_claims)
  print(f"[Success] Updated Auth Custom Claims: {updated_claims}")

  # 4. Update roles/{uid} mirror in Firestore
  try:
    db = firestore.client()
    roles_mirror["updatedAt"] = firestore.SERVER_TIMESTAMP
    roles_mirror["updatedBy"] = "scripts/bootstrap_admin.py"
    db.collection("roles").document(uid).set(roles_mirror, merge=True)
    print(f"[Success] Updated Firestore mirror doc: roles/{uid}")

    # Write audit log
    db.collection("audit_log").add({
        "action": "bootstrap_admin",
        "actor": "scripts/bootstrap_admin.py",
        "target": uid,
        "rolesGranted": roles_to_set,
        "resultingClaims": updated_claims,
        "timestamp": firestore.SERVER_TIMESTAMP,
    })
    print("[Success] Appended entry to audit_log")
  except Exception as e:
    print(f"[Warning] Failed to write Firestore roles mirror or audit log: {e}")

  print("\n" + "=" * 60)
  print(f"User {uid} now holds roles: {list(roles_mirror.keys())}")
  print("NOTE: If the user is currently signed in, they must sign out and back in")
  print("(or call user.getIdToken(true)) to refresh their Auth token with the new claims.")
  print("=" * 60)


def main():
  parser = argparse.ArgumentParser(description="Bootstrap admin roles for bqopd")
  group = parser.add_mutually_exclusive_group(required=True)
  group.add_argument("--uid", help="Firebase Auth UID of the target user")
  group.add_argument("--email", help="Firebase Auth email of the target user")
  parser.add_argument(
      "--roles",
      default="admin,moderator,curator,terminalGM",
      help="Comma-separated list of roles to grant (default: all)",
  )

  args = parser.parse_args()
  roles = [r.strip() for r in args.roles.split(",") if r.strip()]

  invalid = set(roles) - ALLOWED_ROLES
  if invalid:
    print(f"[Error] Invalid role(s): {invalid}. Allowed: {ALLOWED_ROLES}")
    sys.exit(1)

  target = args.email if args.email else args.uid
  bootstrap_roles(target, is_email=bool(args.email), roles_to_set=roles)


if __name__ == "__main__":
  main()
