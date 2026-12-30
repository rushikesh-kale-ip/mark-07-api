# MARK 07 — Salesforce backend

Salesforce DX metadata for the MARK 07 React PWA. Apex owns validation, scoring, XP, snapshots and archive access. The React app is a separate repository.

## Current project

- `force-app/main/default/`: Apex, tests, three triggers, seven active objects, three permission sets and the existing storage LWC.
- `manifest/package.xml`: canonical inventory of current deployable components.
- `manifest/production-cleanup.xml`: narrow, non-destructive update for an existing MARK 07 org.
- `scripts/apex/initialize-mark07-archive-index.apex`: operational archive index initialization; retain.
- `scripts/apex/schedule-mark07-archive.apex`: optional archive schedule; retain. Check existing scheduled jobs before running it.
- `docs/`: scoring and API reference.

## Validate this update on an existing org

The previous retirement manifests were removed from source. The historical deletion list
included M07NotificationsApi, which is now in active use. Do not reuse it.
This update includes only the classes named in production-cleanup.xml.
It does not deploy custom label values, storage metadata, or permission sets.

Run from the repository root. Change the alias if needed.

```powershell
sf project deploy start --manifest manifest/production-cleanup.xml --target-org Mark07 --dry-run --test-level RunLocalTests --wait 30
```

After successful validation, deploy the same manifest without --dry-run.
If the CLI reports pending jobs or incomplete validation, resolve that before deploying.
Check the connected app user has the existing MARK_07_Integration_Access
permissions to read and delete Action records and read inbox fields.
Verify the notification count, single and bulk mark-as-read, and reward history
using a test profile before rolling out to other users.

## Storage operations

The current Scheduled Apex job archives eligible history only. Manual Storage LWC actions verify archives, delete eligible Daily/History records and restore archived days. The cleanup does not change retention logic, activate a scheduler or delete any active data. Test storage workflows separately before using them on real records.

## Local development

Install Salesforce CLI and authorize the intended development org. Optional npm tooling is for LWC lint, formatting and Jest; it is not required to compile or deploy Apex. After the package change, run npm install if you use that tooling. Run tests in Salesforce; local source checks are not a substitute for validation.

Keep credentials, org auth and local settings outside Git.
