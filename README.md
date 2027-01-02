# MARK 07 — Salesforce backend

Salesforce DX metadata for the MARK 07 React PWA. Apex owns validation, scoring, XP, snapshots and archive access. The React app is a separate repository.

## Current project

- `force-app/main/default/`: Apex, tests, three triggers, seven active objects, three permission sets and the existing storage LWC.
- `manifest/package.xml`: canonical inventory of current deployable components.
- `manifest/production-cleanup.xml`: narrow, non-destructive update for an existing MARK 07 org.
- `scripts/apex/initialize-mark07-archive-index.apex`: operational archive index initialization; retain.
- `scripts/apex/schedule-mark07-archive.apex`: optional archive schedule; retain. Check existing scheduled jobs before running it.
- `docs/`: scoring and API reference.

## Stable security release
Use `manifest/stable-security.xml` for the narrow update of existing metadata, not a full-org deployment. Validate with `sf project deploy start --manifest manifest/stable-security.xml --target-org Mark07 --dry-run --test-level RunLocalTests --wait 30`. Deploy only if successful; verify the inbox, archive, profile, daily scoring, and Agentforce.
After verification and checking org-only dependencies, optionally remove obsolete Apex and labels with `manifest/destructiveChangesPost-stable.xml`. Do not remove the owner label M07_Notification_Owner; it secures the Control Panel. Existing reminder schedules still create in-app inbox records. No custom fields or objects are deleted.
Run `node scripts/audit-secrets.mjs --history` to report possible credential locations without exposing their values.
See the release configuration checklist for revocation and rollback.

## Storage operations

The current Scheduled Apex job archives eligible history only. Manual Storage LWC actions verify archives, delete eligible Daily/History records and restore archived days. The cleanup does not change retention logic, activate a scheduler or delete any active data. Test storage workflows separately before using them on real records.

## Local development

Install Salesforce CLI and authorize the intended development org. Optional npm tooling is for LWC lint, formatting and Jest; it is not required to compile or deploy Apex. After the package change, run npm install if you use that tooling. Run tests in Salesforce; local source checks are not a substitute for validation.

Keep credentials, org auth and local settings outside Git.
