# MARK 07 v2.6 — deployment and notifications

Use the supplied Apex and React ZIP baselines. No new custom object and no existing data migration. Existing archive scheduler, history, score and XP calculations are unchanged. A Plan is an ephemeral Action record with Type/RecordType Plan, Name and Due_Date; it is intentionally excluded from scoring, history and existing full export. The two Profile fields track a single push device and the last accepted log reminder.

## 1. Deploy Apex first
From Mark07_Api, after checking git status:
```powershell
git apply --check mark07-apex-v2.6.0.patch
git apply mark07-apex-v2.6.0.patch
sf project deploy start --manifest manifest/notifications.xml --target-org Mark07 --test-level RunLocalTests --wait 60
```
Use existing assigned MARK_07_Integration_Access and MARK_07_Admin_Maintenance permission sets. The integration API never returns the device registration token. Deployment may require the org's existing Apex-job deployment setting. Don't delete the archive schedule. Apex tests are supplied, but must be compiled/run in your org.

## 2. Telegram (server-side only)
- Use your own bot, open its chat and press Start. Have your private bot token and chat ID ready. Never put the bot token in a repo, Vite environment variable, chat message or logs.
- Setup -> Named Credentials: create an External Credential with No Authentication and a named principal, grant access to the principal for the user running the scheduler. Then create Named Credential developer name **M07_Telegram**, endpoint `https://api.telegram.org/bot<your-token>`. Disable the generated authorization header for this credential. The endpoint contains a secret: restrict Setup/admin access, avoid exporting that credential, and rotate the token if exposed.
- Setup -> Custom Labels: set M07_Telegram_Chat to your numeric chat ID; M07_Notification_Owner to your Salesforce user ID (run `System.debug(UserInfo.getUserId());`).
- Execute Anonymous as that user: `System.debug(M07Notify.telegram('MARK 07 connection test'));` Expect true and a message in your chat. Do not log the full HTTP endpoint or credentials.

## 3. Real PWA push (Firebase Cloud Messaging, not browser timers)
- Create a Firebase project, register a web app, and get the public web configuration and Web Push certificate public VAPID key from Project Settings -> Cloud Messaging.
- Enable Firebase Cloud Messaging API in the Google Cloud project; create a service account in the same project with Firebase Cloud Messaging API Admin (roles/firebasecloudmessaging.admin) or a custom role with the required messaging permission. No billing upgrade is needed solely for FCM messaging (other Google services may have costs).
- Salesforce Setup -> Certificate and Key Management: create a self-signed RSA certificate with developer name **M07_Firebase**. Download its public certificate (no private key). Upload that certificate to the Google service account. If the download is DER, convert it locally using `openssl x509 -inform DER -in M07_Firebase.crt -out M07_Firebase.pem`. Example using Google Cloud CLI:
```
gcloud iam service-accounts keys upload M07_Firebase.pem --iam-account=YOUR_SERVICE_ACCOUNT_EMAIL
```
Google organization policy may block uploading keys; obtain permission or stop there. Rotate the certificate/key before expiry. Do not download or embed a service-account private key in React.
- Set Custom Labels M07_Firebase_Project to Firebase project ID and M07_Google_Service_Account to the service account email.
- Create No Authentication External Credential named principal(s) and Named Credentials **M07_GoogleToken** (`https://oauth2.googleapis.com`) and **M07_FCM** (`https://fcm.googleapis.com`). Disable generated Authorization header (Apex supplies Google's short-lived bearer itself); grant the scheduler user access to both principals. The static labels are placeholders in source; do not overwrite configured org values by redeploying those labels unmodified.
- References: https://firebase.google.com/docs/cloud-messaging/send/v1-api ; https://cloud.google.com/iam/docs/keys-upload ; https://firebase.google.com/docs/cloud-messaging/js/client

## 4. Logout
Setup -> Remote Site Settings: allow your exact Salesforce My Domain origin (URL.getOrgDomainUrl()). Backend calls Salesforce OAuth revoke; the browser clears local credentials immediately and attempts direct OAuth revocation if backend fails, including a refresh token if held in memory. Browser CORS can block fallback, and revoking a token is not global Salesforce identity-provider/browser-cookie logout. Test the old access token against an API after sign-out if you need to verify server revocation; never log the token. The next app sign-in requests interactive authentication.

## 5. React deployment
From Mark07, copy the matching React patch into repo root:
```powershell
git apply --check mark07-react-v2.6.0.patch
git apply mark07-react-v2.6.0.patch
npm ci
node --test tests/*.test.mjs
npm run build
```
Add the following five public Firebase web values to .env.local for local testing and to GitHub Actions secrets for the Pages workflow (same names):
- VITE_FIREBASE_API_KEY
- VITE_FIREBASE_PROJECT_ID
- VITE_FIREBASE_MESSAGING_SENDER_ID
- VITE_FIREBASE_APP_ID
- VITE_FIREBASE_VAPID_KEY
Existing Salesforce environment values remain untouched. Firebase web config is public in the bundle; never add a bot token or server credential to Vite. Push support is feature-detected, only loads Firebase SDK when needed, and the rest of the app works without Firebase config. After deploying Pages, update/reopen the installed PWA so it uses the new worker.

## 6. Test in order
1. Open Configuration -> Notifications. Enable push on the intended device. Press Test notification; accept browser permission. Verify on the device including while app is closed. On iOS use an installed Home Screen web app, on Android use an HTTPS browser/PWA with notifications enabled. OS focus, battery restrictions and network can delay or silence messages.
2. Configuration -> Plans: create a tomorrow plan; verify in bell, edit, delete, recreate. Check task list, history and XP are unchanged. Plan dates are date-only, so reminders begin 9 AM on the previous calendar date (Salesforce user's timezone), not exactly 24 hours before a timestamp. Check Salesforce timezone is Asia/Kolkata.
3. Test job manually as linked profile owner: `System.enqueueJob(new M07ReminderJob());` For tomorrow's plan run at/after 9 AM; overdue plans are eligible too. A missing slot is the most recently completed 3-hour block, e.g. 9 AM checks 6–9 AM. Midnight checks yesterday's 9 PM–midnight. If that slot is already filled, no log reminder is sent.
4. Click log notification: exact date and slot should open the Daily Log editor. Save and check Calendar. The normal five-day edit restriction still applies.
5. Schedule once:
```powershell
sf apex run --file scripts/apex/schedule-mark07-reminders.apex --target-org Mark07
```
Runs at 12 AM, 3 AM, 6 AM, 9 AM, noon, 3 PM, 6 PM and 9 PM in scheduler user's timezone. This is separate from 2:15 AM archive schedule.
```sql
SELECT Id, CronJobDetail.Name, State, NextFireTime, PreviousFireTime
FROM CronTrigger WHERE CronJobDetail.Name LIKE 'MARK07 reminders%'
```
```sql
SELECT Id, Name, Due_Date__c, Settings_JSON__c FROM Mark07_Action__c WHERE Type__c = 'Plan'
```
Plans delete only after Telegram AND FCM accept delivery. Partial acceptance persists for retry. Acceptance does not prove that a device displayed a message. Failed/missing registrations remain pending; fix configuration or remove plan manually. One device per profile, one private Telegram destination for the authorized owner. At most eight plans per run; failed older plans can delay subsequent ones. External sends are not transactional; a crash between acceptance and persistence can cause duplicates. Pending plans are not archived. Notifications continue after logout until disabled in Configuration; disable them before leaving a shared device. No guarantee of sound; OS settings control sound.
6. Verify health save, Calendar, Progress, Rewards, archive restore and logout as regression smoke tests. Mobile animation respects reduced-motion preference.
