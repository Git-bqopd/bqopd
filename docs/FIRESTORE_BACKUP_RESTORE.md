# Firestore Backup & Recovery Runbook (`bqopd-9ce06`)

## Enabled Protections on `(default)` (`nam5`)
- **Point-in-Time Recovery (PITR):** Enabled (`7`-day continuous history down to the minute).
- **Database Delete Protection:** Enabled (`DELETE_PROTECTION_ENABLED`).
- **Managed Backup Schedules:**
  - **Daily** (`3ee72cfb-5551-4498-97b8-9e0cb9ff1846`): retained `7` days (`604800s`).
  - **Weekly (Sunday)** (`6d8f675f-76ce-4e12-b0ad-f1aff9ddca72`): retained `14` weeks (`8467200s`).
- **GCS Export Bucket:** `gs://bqopd-9ce06-firestore-exports` (`US` multi-region, uniform bucket-level access, `30`-day lifecycle auto-delete).

---

## 1. Restore from a Managed Backup (Creates a New Database)
Managed backups restore into a **new** database ID (never overwriting `(default)` directly), so you can inspect data safely before migrating:

```powershell
# List available backups in nam5
gcloud firestore backups list --location=nam5 --project=bqopd-9ce06

# Restore a backup into a temporary recovery database
gcloud firestore databases restore `
  --source-backup="projects/bqopd-9ce06/locations/nam5/backups/<BACKUP_ID>" `
  --destination-database="recovery-tmp" `
  --project=bqopd-9ce06
```

## 2. Restore a Specific Collection from a GCS Export
Use `--collection-ids` to restore only selected collections without touching others:

```powershell
# Create an on-demand export anytime before a risky migration
gcloud firestore export gs://bqopd-9ce06-firestore-exports/manual-$(Get-Date -Format yyyyMMdd-HHmm) `
  --database="(default)" --project=bqopd-9ce06

# Import specific collection(s) back from an export
gcloud firestore import gs://bqopd-9ce06-firestore-exports/<EXPORT_PREFIX> `
  --collection-ids="fanzines,shortcodes" `
  --database="(default)" --project=bqopd-9ce06
```

## 3. Restore via Point-in-Time Recovery (PITR)
To inspect or recover documents from an exact timestamp within the last 7 days, use the Firebase/GCP Console (**Firestore → (default) → Backups / PITR**) or `gcloud alpha firestore databases clone` into a temporary database.
