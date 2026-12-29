# MARK 07 backend v2 — rollout

Base: mark-07-api commit 192a2278b67b1116fb150085b01242d14787cd2b.
Additive deployment. No destructiveChanges, no React edits, no records seeded/deleted by deployment.

## Deploy on your machine

From the Salesforce repo root, after applying the patch:

```powershell
sf project deploy start --manifest manifest/mark07-v2-schema.xml --target-org YOUR_ORG
sf project deploy start --dry-run --manifest manifest/mark07-v2.xml --target-org YOUR_ORG --test-level RunLocalTests
sf project deploy start --manifest manifest/mark07-v2.xml --target-org YOUR_ORG --test-level RunLocalTests
```

The schema deployment may be skipped if deploying the full manifest directly. The full manifest updates the existing MARK_07_Integration_Access permission set, preserving all original permissions. Verify the assignment to your integration user. Existing profiles are not activated until the first successful v2 daily/task write. Configure timezone on that Salesforce user.

## Data model

- Mark07_Profile__c: Opening_Balance__c (can be negative), Savings_Goal__c (>0 if set), V2_Start_Date__c (server managed). Existing lifetime XP/rank/level remain.
- Mark07_Daily__c: V2_Inputs_JSON__c and V2_Revision__c mark the working copy. Exactly one working record per profile/date.
- Mark07_History__c: separate required lookup to Profile, unique profile-date key, input/score/XP/task/award/finance JSON, rule version, local timezone, revision, request identity, scalar daily XP/savings/work flags for efficient range queries. Deleting a v2 Daily row does not delete its History or change its XP. The next edit restores the working copy from History.
- Lifetime mastery and awards reuse existing progression and achievement records. Skill XP is included in wellness XP, never double counted.

All 49 input codes are retained in M07V2Inputs. Calculation rules in M07V2Engine follow the draft 2 scoring specification. Proposed rule settings are product metrics, not clinical predictions. All 6 sections are stored together. A section PUT replaces that section only; send the full section state. Unknown fields and client-authored scores are rejected. Omitted fields remain unknown; true string NA excludes applicable ratings. Raw free text does not affect scores.

## API

Base: /services/apexrest/mark07/v2/

| Method | Route | Purpose |
|---|---|---|
| GET | schema | Input codes and rule ID |
| GET | profile | Profile finance settings |
| PUT | profile | openingBalance, savingsGoal (INR, nullable) |
| GET | daily?date=YYYY-MM-DD | Exact date and revision, or empty revision 0 |
| PUT | daily | Save one section and update XP/history atomically |
| GET | history?date=YYYY-MM-DD | Independent full date snapshot |
| GET | history?from=...&to=...&cursor=...&limit=5 | Date ascending pages |
| GET | calendar?from=...&to=... | Same date snapshots, paginated |
| GET | progress?from=...&to=...&metric=sleep | Dated server values. Omit metric for full snapshot including all graph series. Raw numeric field metrics use section.field, e.g. health.sleepQuality. |
| GET | finance?from=...&to=... | Balance allocation on each calendar date, even unlogged dates, max 93 days |
| GET | dashboard | Server averages, sample counts, latest values, rank and rolling indicators |
| GET | rewards | Same overview plus existing mastery & earned awards |
| GET | backup/history?from=...&to=... | Paginated complete v2 history; include profile settings, rule ID, rank config. Collect every page. |
| POST | tasks/{externalKey}/complete | Capture task then delete active row atomically; retry same day does not award twice |

All responses use {ok,data} or {ok:false,error}. Pages default 5 records, maximum 10, nextCursor null means complete. Date cursors are exclusive. For current skill choices and task CRUD, continue v1 config/skills/tasks. Use actual active skill external key, not label. Calendar graphs render saved raw inputs and Apex scores; React must not recalculate business values. History results include rolling badge snapshots; lifetime event IDs are separate.

Example PUT daily:
```json
{"date":"YYYY-MM-DD","section":"career","values":{"office":"NA","grind":5,"topic":"DSA","sideHustle":3},"expectedRevision":0,"requestId":"unique-client-save-id"}
```
Use a date within journey start and no later than Salesforce-local today. On 409 reload the snapshot and revision. On retry use the same exact request payload and ID. An immediate identical retry is OK; stale writes after subsequent updates are rejected, preventing duplicate XP.

## Critical migration safety

Do NOT activate v2 against the same profile while the live UI is still exclusively calling v1 daily writes. Initial v2 date must be after all existing legacy Daily dates. Existing v1 API remains deployed; after activation v1 daily writes, task completion and backup writes are rejected to protect the shared XP ledger. Other v1 catalog operations continue. Legacy Daily records have not been copied or converted to History. Never purge those records before a separate verified migration. Their scoring codes differ, especially MPDS. Existing v1 reads are not the new v2 views.

No automated archive purge, Big Object, backup restore, old Apex deletion, Agentforce, or email in this patch. No new long-term task/goal module. Synchronous historical correction is bounded at 209 history rows including the prior lookback. A large range is rejected atomically until a batch repair is introduced. Finance uses cumulative new savings against the goal, smoothing per elapsed month, while actual deposits and balance remain separate. Current month values are recomputed on read. Financial corrections update the affected window. Old legacy skill practice timestamps cannot always be reconstructed from v2 snapshots; legacy progression XP remains intact. Existing awards are preserved; new lifetime awards use the legacy first check-in, streak and return rules. New trend-triggered milestone/notification rules require a separate v2 calibration. Do not remove the existing engine classes yet: rank, mastery, award, consistency and config helpers are reused.

## Validation

M07V2Test contains calculation fixtures and API tests for revision/retry, archive survival, task completion, financial corrections, authorization scope, overview and exports. Run in your Salesforce org. This local artifact was checked for XML syntax, metadata dependencies, manifest coverage, Git diff integrity, and reviewed against the React field dictionary. The local workspace has no Salesforce CLI/org connection, so Apex compilation and org tests have not run here.
