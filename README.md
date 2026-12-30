# MARK 07 — Salesforce backend

Salesforce DX metadata for the MARK 07 React PWA. Apex owns validation, scoring, XP, snapshots and archive access. The React app is a separate repository.

## Current project

- `force-app/main/default/`: Apex, tests, three triggers, seven active objects, two permission sets and the existing storage LWC.
- `manifest/package.xml`: canonical inventory of current deployable components.
- `manifest/cleanup-deploy.xml`: targeted changed Apex and permissions for this cleanup.
- `manifest/destructiveChanges.xml`: explicit retired metadata deletion list. This is not applied by Git.
- `scripts/apex/initialize-mark07-archive-index.apex`: operational archive index initialization; retain.
- `scripts/apex/schedule-mark07-archive.apex`: optional archive schedule; retain. Check existing scheduled jobs before running it.
- `docs/`: scoring and API reference.

## Cleanup on an existing org

This release retires five legacy objects, three unused Phase fields, an unsupported notification endpoint, the migration script and outdated partial deployment manifests. It preserves current V1/V2 contracts and the seven active objects. No records in the active objects are purged.

The destructive manifest deletes metadata and its legacy data; use only after confirming the data is disposable and no org-only flows, reports, layouts, permission sets, classes or integrations depend on it. Inspect the deletion list; if an entry was already removed in the org, exclude that entry after checking its absence. Do not bypass dependency errors.

From the repository root (replace Mark07 with your Salesforce alias if necessary):

```powershell
sf project deploy start --manifest manifest/cleanup-deploy.xml --post-destructive-changes manifest/destructiveChanges.xml --target-org Mark07 --dry-run --test-level RunLocalTests
```

Only after validation passes, execute the same deployment without dry-run:

```powershell
sf project deploy start --manifest manifest/cleanup-deploy.xml --post-destructive-changes manifest/destructiveChanges.xml --target-org Mark07 --test-level RunLocalTests
```

For an existing org, the targeted manifest avoids unnecessarily redeploying the Big Object index and unchanged LWC. For new environments, the full manifest is the current source inventory; org-specific Big Object/index and security setup still need validation. Normal API and data versions are unchanged.

## Storage operations

The current Scheduled Apex job archives eligible history only. Manual Storage LWC actions verify archives, delete eligible Daily/History records and restore archived days. The cleanup does not change retention logic, activate a scheduler or delete any active data. Test storage workflows separately before using them on real records.

## Local development

Install Salesforce CLI and authorize the intended development org. Optional npm tooling is for LWC lint, formatting and Jest; it is not required to compile or deploy Apex. After the package change, run npm install if you use that tooling. Run tests in Salesforce; local source checks are not a substitute for validation.

Keep credentials, org auth and local settings outside Git.
