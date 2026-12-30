import { LightningElement } from 'lwc';
import confirm from 'lightning/confirm';
import status from '@salesforce/apex/M07Storage.status';
import archiveStatus from '@salesforce/apex/M07Storage.archiveStatus';
import archive from '@salesforce/apex/M07Storage.archive';
import verify from '@salesforce/apex/M07Storage.verifyArchive';
import cleanDaily from '@salesforce/apex/M07Storage.cleanDaily';
import cleanHistory from '@salesforce/apex/M07Storage.cleanHistory';
import restoreDay from '@salesforce/apex/M07Storage.restoreDay';

const errorText = error => error?.body?.message || error?.message || 'Unexpected storage error';
const count = value => value == null ? '—' : Number(value).toLocaleString();
const positive = value => Number(value) > 0;

export default class Mark07Storage extends LightningElement {
    data = {};
    archiveData = {};
    busy = false;
    checked = 0;
    day = '';
    message = '';
    readError = '';
    archiveError = '';
    actionError = false;
    lastRefresh;
    hasStatus = false;

    get dailyTotal() { return count(this.data.daily); }
    get dailyEligible() { return count(this.data.dailyEligible); }
    get historyTotal() { return count(this.data.history); }
    get historyEligible() { return count(this.data.eligible); }
    get archivedTotal() {
        return this.archiveData.days == null ? '—' : count(this.archiveData.days) + (this.archiveData.atLeast ? '+' : '');
    }
    get verifiedLabel() { return this.checked ? `${this.checked} ready` : 'Not verified'; }
    get locked() { return this.busy || !this.hasStatus || !this.checked; }
    get dailyDisabled() { return this.busy || !this.hasStatus || !positive(this.data.dailyEligible); }
    get archiveDisabled() { return this.busy || !this.hasStatus || !positive(this.data.eligible); }
    get restoreDisabled() {
        return this.busy || !this.hasStatus || !this.day || !this.data.historyCutoff || this.day > this.data.historyCutoff;
    }
    get usageAvailable() {
        return this.data.used != null && this.data.capacity != null && Number(this.data.capacity) > 0 &&
            Number.isFinite(Number(this.data.used)) && Number.isFinite(Number(this.data.capacity));
    }
    get usagePercent() {
        return this.usageAvailable ? Math.round(Number(this.data.used) / Number(this.data.capacity) * 100) : 0;
    }
    get progressValue() { return Math.max(0, Math.min(100, this.usagePercent)); }
    get usageLabel() {
        return this.usageAvailable ? `${count(this.data.used)} / ${count(this.data.capacity)} MB (${this.usagePercent}%)` : 'Org data storage unavailable';
    }
    get usageClass() { return this.usagePercent >= 90 ? 'usage usage-high' : 'usage'; }
    get feedbackClass() { return this.actionError ? 'feedback feedback-error' : 'feedback'; }
    get scheduleState() { return this.archiveData.scheduleState || 'Unavailable'; }
    get dailyBatch() { return this.data.dailyBatch || 25; }
    get archiveBatch() { return this.data.archiveBatch || 5; }

    connectedCallback() { this.refresh(); }
    refresh() { return this.run(); }
    choose(event) { this.day = event.target.value; }
    archive() { if (!this.archiveDisabled) return this.run(archive, 'Archive copies written'); }
    verify() { if (!this.archiveDisabled) return this.run(verify, 'Archive batch verified'); }
    restore() {
        if (this.restoreDisabled) return;
        const day = this.day;
        return this.run(() => restoreDay({ day }), 'History days restored');
    }
    daily() {
        if (this.dailyDisabled) return;
        return this.run(cleanDaily, 'Daily rows removed', {
            label: 'Delete eligible Daily records',
            message: `Delete up to ${this.dailyBatch} Daily records at least 7 days old? Salesforce checks matching History snapshots before removal.`
        });
    }
    history() {
        if (this.locked) return;
        return this.run(cleanHistory, 'History rows removed', {
            label: 'Delete verified History',
            message: `Delete the oldest verified batch (up to ${this.checked} days)? Salesforce checks the archive again. The archive remains available.`
        });
    }

    async loadStatus() {
        // Separate requests isolate an archive query failure from the live counts.
        const [live, archived] = await Promise.allSettled([status(), archiveStatus()]);
        if (live.status === 'fulfilled') {
            this.data = live.value || {};
            this.hasStatus = true;
            this.lastRefresh = new Date().toISOString();
        } else {
            this.data = {};
            this.hasStatus = false;
            this.readError = errorText(live.reason);
        }
        if (archived.status === 'fulfilled') {
            this.archiveData = archived.value || {};
        } else {
            this.archiveData = {};
            this.archiveError = errorText(archived.reason);
        }
    }

    async run(action, label, confirmation) {
        if (this.busy) return;
        // Lock before opening a confirmation so duplicate clicks cannot queue writes.
        this.busy = true;
        try {
            if (confirmation && !(await confirm.open({ ...confirmation, variant: 'header' }))) return;
            this.checked = 0;
            this.message = '';
            this.readError = '';
            this.archiveError = '';
            this.actionError = false;
            let verified = 0;
            try {
                if (action) {
                    const result = await action();
                    if (action === verify) verified = Number(result) || 0;
                    this.message = `${label}: ${count(result)}`;
                }
            } catch (error) {
                this.actionError = true;
                this.message = errorText(error);
            }
            await this.loadStatus();
            // Require a successful live refresh as well as successful verification.
            if (this.hasStatus && !this.actionError) this.checked = verified;
        } catch (error) {
            this.actionError = true;
            this.message = errorText(error);
            this.checked = 0;
        } finally {
            this.busy = false;
        }
    }
}
