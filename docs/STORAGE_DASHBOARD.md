# Storage dashboard

This patch updates the existing `mark07Storage` Lightning component, adds a read-only archive count and schedule query, and preserves all existing write methods, retention dates, batch sizes and guard conditions.

## How to deploy

After applying this patch to the v2.5 Apex cleanup baseline:

```powershell
sf project deploy start --manifest manifest/storage-ui.xml --target-org Mark07 --dry-run --test-level RunLocalTests
sf project deploy start --manifest manifest/storage-ui.xml --target-org Mark07 --test-level RunLocalTests
```

Run the second command only once validation passes. No destructive metadata or Big Object index changes are included.

## Data displayed

- Daily: total for the signed-in MARK 07 profile and V2 rows at least seven days old.
- History: total for that profile and rows at least 30 days old.
- Archive: actual indexed Big Object days for the same profile. The key-only query reads at most 10,001 rows and shows 10,000+ if capped. Archive copies can overlap live History and are not a verified backup count.
- Storage: regular org data storage in MB, not exact Big Object allocation.
- Schedule: status and available fire times for the conventional `MARK07 archive <userId>` job. This is not confirmation that the archive transaction succeeded. A missing or unavailable schedule does not mean other differently named jobs do not exist.
- Verification: the result of the most recent explicit verification of the oldest eligible History batch. It resets after refresh or another operation; deletion always re-verifies in Apex.

## Setup for the next step

The existing LWC is exposed to Lightning App and Home pages. Assign the appropriate existing MARK 07 Integration Access and Storage Management permission sets to the operator, ensure there is one linked active profile, and place the component on a Lightning App Page.

Check scheduled jobs before running `scripts/apex/schedule-mark07-archive.apex`. The scheduled job copies only; it never deletes Daily or History. Actual schedule, storage usage, Big Object query behaviour and permissions must be verified in the target org.

## Test locally

```powershell
node --test scripts/tests/storage-lwc.test.mjs
```

The included framework-independent tests exercise the controller with mocked Apex requests, including error/cancellation and duplicate-click cases. The Apex regression test uses the existing mock archive and must be run in Salesforce. Live Big Object query and actual LWC rendering are not covered by local tests.
