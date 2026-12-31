import syncNotes from '@salesforce/apex/M07Storage.syncNotes';
import { LightningElement, api } from 'lwc';
import confirm from 'lightning/confirm';
import status from '@salesforce/apex/M07Storage.status';
import monitor from '@salesforce/apex/M07Storage.monitor';
import probe from '@salesforce/apex/M07Storage.probe';
import archiveStatus from '@salesforce/apex/M07Storage.archiveStatus';
import archive from '@salesforce/apex/M07Storage.archive';
import verify from '@salesforce/apex/M07Storage.verifyArchive';
import cleanDaily from '@salesforce/apex/M07Storage.cleanDaily';
import cleanHistory from '@salesforce/apex/M07Storage.cleanHistory';
import restoreDay from '@salesforce/apex/M07Storage.restoreDay';

const errorText = error => error?.body?.message || error?.message || 'Unexpected storage error';
const count = value => value == null ? '—' : Number(value).toLocaleString();
const positive = value => Number(value) > 0;
const validNumber = value => value != null && Number.isFinite(Number(value)) && Number(value) >= 0;
const percentText = value => value > 0 && value < 0.01 ? '<0.01%' :
    `${Number(value.toFixed(2)).toLocaleString()}%`;
const localTime = value => value ? new Intl.DateTimeFormat('en-IN', {
    timeZone: 'Asia/Kolkata', day: '2-digit', month: 'short', year: 'numeric',
    hour: '2-digit', minute: '2-digit', hour12: true
}).format(new Date(value)) : '—';
const dayLabel = value => value || '—';
const recordColors = ['#2677e5','#7954d6','#18a88b','#ee9640','#cb5a9c','#4f9dc4','#7154d6','#16a3b9'];
const primaryLimits = ['DailyApiRequests','DailyAsyncApexExecutions','DataStorageMB',
    'FileStorageMB','DailyBulkApiRequests','DailyWorkflowEmails','SingleEmail',
    'DailyStreamingApiEvents','DailyPlatformEvents','HourlyPublishedPlatformEvents',
    'ScheduledApexJobs'];
const friendly = {DailyApiRequests:'API requests / day', DailyAsyncApexExecutions:'Async Apex / day',
    DataStorageMB:'Data storage', FileStorageMB:'File storage', DailyBulkApiRequests:'Bulk API / day',
    DailyWorkflowEmails:'Workflow email / day', SingleEmail:'Single email',
    DailyStreamingApiEvents:'Streaming events / day', DailyPlatformEvents:'Platform events / day',
    HourlyPublishedPlatformEvents:'Published events / hour', ScheduledApexJobs:'Scheduled Apex'};
const stateClass = state => {
    if (['Completed','WAITING','ACQUIRED'].includes(state)) return 'chip chip-good';
    if (['Failed','Aborted','ERROR','DELETED'].includes(state)) return 'chip chip-bad';
    if (['Queued','Holding','Preparing','Processing','EXECUTING','PAUSED','BLOCKED','PAUSED_BLOCKED'].includes(state)) return 'chip chip-warn';
    return 'chip';
};
const storageSize = kb => kb < 1024 ? `${count(kb)} KB` :
    `${(kb / 1024).toLocaleString(undefined, { maximumFractionDigits: 2 })} MB`;

export default class Mark07Storage extends LightningElement {
    @api archiveCapacity = 1000000;
    data = {};
    archiveData = {};
    monitorData = {};
    monitorError = '';
    checks = {};
    showAllLimits = false;
    limitQuery = '';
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
    get actionTotal() { return count(this.data.actions); }
    get knowledgeTotal() { return count(this.data.knowledge); }
    get phaseTotal() { return count(this.data.phases); }
    get archivedTotal() {
        return this.archiveData.days == null ? '—' : count(this.archiveData.days) + (this.archiveData.atLeast ? '+' : '');
    }
    get noteTotal() { return count(this.data.notes); }
    get noteArchived() { return count(this.archiveData.noteCopies) + (this.archiveData.noteLowerBound ? '+' : ''); }
    get pendingLabel() { return count(this.data.pendingNotes); }
    get notesDisabled() { return this.busy || !this.hasStatus || !positive(this.data.pendingNotes); }
    retryNotes() { if (!this.notesDisabled) return this.run(syncNotes, 'Pending notes queued'); }
    get lowerBound() { return this.archiveData.atLeast || this.archiveData.noteLowerBound; }
    get combined() {
        return validNumber(this.archiveData.days) && validNumber(this.archiveData.noteCopies)
            ? Number(this.archiveData.days) + Number(this.archiveData.noteCopies) : null;
    }
    get combinedLabel() { return this.combined == null ? '—' : count(this.combined) + (this.lowerBound ? '+' : ''); }
    get verifiedLabel() { return this.checked ? `${this.checked} ready` : 'Not verified'; }
    get locked() { return this.busy || !this.hasStatus || !this.checked; }
    get dailyDisabled() { return this.busy || !this.hasStatus || !positive(this.data.dailyEligible); }
    get archiveDisabled() { return this.busy || !this.hasStatus || !positive(this.data.eligible); }
    get restoreDisabled() {
        return this.busy || !this.hasStatus || !this.day || !this.data.historyCutoff || this.day > this.data.historyCutoff;
    }
    get usageAvailable() {
        return validNumber(this.data.used) && validNumber(this.data.capacity) && Number(this.data.capacity) > 0;
    }
    get usagePercent() {
        return this.usageAvailable ? Number(this.data.used) / Number(this.data.capacity) * 100 : 0;
    }
    get progressValue() { return Math.max(0, Math.min(100, this.usagePercent)); }
    get usageLabel() {
        return this.usageAvailable ? `${count(this.data.used)} / ${count(this.data.capacity)} MB (${percentText(this.usagePercent)})` : 'Org data storage unavailable';
    }
    get usageClass() { return this.usagePercent >= 90 ? 'usage usage-high' : 'usage'; }
    get estimatedStorageLabel() {
        return validNumber(this.data.estimatedRegularKB) ? `~${storageSize(Number(this.data.estimatedRegularKB))}` : '—';
    }
    get regularRecordsLabel() { return count(this.data.regularRecords); }
    get archiveCapacityAvailable() {
        return validNumber(this.archiveCapacity) && Number(this.archiveCapacity) > 0 && Number.isInteger(Number(this.archiveCapacity));
    }
    get archiveUsageAvailable() {
        return this.archiveCapacityAvailable && this.combined != null;
    }
    get archiveCapacityLabel() { return this.archiveCapacityAvailable ? count(this.archiveCapacity) : '—'; }
    get archiveUsagePercent() {
        return this.archiveUsageAvailable ? this.combined / Number(this.archiveCapacity) * 100 : 0;
    }
    get archiveProgressValue() { return Math.max(0, Math.min(100, this.archiveUsagePercent)); }
    get archivePercentLabel() {
        if (!this.archiveUsageAvailable) return '—';
        const label = percentText(this.archiveUsagePercent);
        return this.lowerBound ? `At least ${this.archiveUsagePercent.toLocaleString(undefined, { maximumFractionDigits: 6 })}%` : label;
    }
    get feedbackClass() { return this.actionError ? 'feedback feedback-error' : 'feedback'; }
    get scheduleState() { return this.archiveData.scheduleState || 'Unavailable'; }
    get dailyBatch() { return this.data.dailyBatch || 25; }
    get archiveBatch() { return this.data.archiveBatch || 5; }

    get recordRows() {
        const entries = [
            ['Daily', this.data.daily, false, 'live'],
            ['History', this.data.history, false, 'live'],
            ['Action', this.data.actions, false, 'live'],
            ['Knowledge', this.data.knowledge, false, 'live'],
            ['Phase', this.data.phases, false, 'live'],
            ['Note', this.data.notes, false, 'live'],
            ['History archive', this.archiveData.days, this.archiveData.atLeast, 'archive'],
            ['Note archive', this.archiveData.noteCopies, this.archiveData.noteLowerBound, 'archive']
        ];
        // Each family uses its own scale. No fabricated counts or zero substitutes.
        const max = family => Math.max(1, ...entries.filter(x => x[3] === family && validNumber(x[1])).map(x => Number(x[1])));
        return entries.map(([name,value,lower,family],index) => ({
            key:name, name, family, label:validNumber(value)?count(value)+(lower?'+':''):'—',
            dotStyle:'background:'+recordColors[index],
            width:'width:'+(validNumber(value)?Number(value)/max(family)*100:0)+'%;background:'+recordColors[index],
            barClass:'record-fill '+family
        }));
    }
    get liveRows() { return this.recordRows.filter(row => row.family === 'live'); }
    get bigRows() { return this.recordRows.filter(row => row.family === 'archive'); }
    get liveCountLabel() {
        const values = ['daily','history','actions','knowledge','phases','notes'].map(key => this.data[key]);
        return values.every(validNumber)?count(values.reduce((sum,value) => sum+Number(value),0)):'—';
    }
    // UI only: distribution of the six live object counts, never fabricated data.
    get liveDonutStyle() {
        const values = ['daily','history','actions','knowledge','phases','notes'].map(key => this.data[key]);
        if(!values.every(validNumber))return 'background:#e9eef5';
        const total=values.reduce((sum,value)=>sum+Number(value),0);
        if(total<=0)return 'background:#e9eef5';
        let running=0;
        const stops=[];
        values.forEach((value,index)=>{
            if(Number(value)<=0)return;
            const start=running/total*100;
            running+=Number(value);
            stops.push(recordColors[index]+' '+start.toFixed(5)+'% '+(running/total*100).toFixed(5)+'%');
        });
        return 'background:conic-gradient('+stops.join(',')+')';
    }
    get verifiedClass() { return this.checked ? 'chip chip-good' : 'chip chip-warn'; }
    get updatedLabel() { return localTime(this.lastRefresh); }
    get orgLimits() {
        const rows = Array.isArray(this.monitorData.limits)?this.monitorData.limits:[];
        return rows.map(row => {
            const known = validNumber(row.used)&&validNumber(row.maximum)&&Number(row.maximum)>0;
            const percentage = known?Number(row.used)/Number(row.maximum)*100:0;
            const unit = row.name.endsWith('MB')?' MB':'';
            return {
                key:row.name, name:row.name, title:friendly[row.name]||row.name,
                used:validNumber(row.used)?count(row.used)+unit:'—',
                max:validNumber(row.maximum)?count(row.maximum)+unit:'—',
                left:known?count(Math.max(0,Number(row.maximum)-Number(row.used)))+unit:'—',
                percent:known?percentText(percentage):'Unavailable',
                width:'width:'+Math.max(0,Math.min(100,percentage))+'%',
                fillClass:'limit-fill '+(percentage>=90?'danger':percentage>=70?'warning':'normal')
            };
        }).sort((a,b)=>a.name.localeCompare(b.name));
    }
    get limitsAvailable() { return Array.isArray(this.monitorData.limits); }
    get keyLimits() {
        const rows=this.orgLimits;
        return primaryLimits.map(name=>rows.find(row=>row.name===name)).filter(Boolean);
    }
    get filteredLimits() {
        const q=this.limitQuery.trim().toLowerCase();
        return this.orgLimits.filter(row=>!q||row.name.toLowerCase().includes(q)||row.title.toLowerCase().includes(q));
    }
    get limitsToggleLabel() { return this.showAllLimits?'Hide all org limits':'View all org limits'; }
    toggleLimits() { this.showAllLimits=!this.showAllLimits; }
    searchLimits(event) { this.limitQuery=event.target.value; }
    get scheduleRows() {
        return (this.monitorData.schedules||[]).map(row=>({...row,
            stateClass:stateClass(row.state), last:localTime(row.lastRun), next:localTime(row.nextRun)}));
    }
    get jobRows() {
        return (this.monitorData.jobs||[]).map(row=>({...row,stateClass:stateClass(row.state),
            started:localTime(row.created), ended:localTime(row.completed),
            progress:positive(row.total)?count(row.processed)+' / '+count(row.total):'—'}));
    }
    get schedulesUnavailable() { return !Array.isArray(this.monitorData.schedules); }
    get jobsUnavailable() { return !Array.isArray(this.monitorData.jobs); }
    get hasSchedules() { return this.scheduleRows.length > 0; }
    get hasJobs() { return this.jobRows.length > 0; }
    get recentJobSummary() {
        if(this.jobsUnavailable)return 'Unavailable';
        const rows=this.jobRows;
        const failures=rows.filter(row=>['Failed','Aborted'].includes(row.state)||positive(row.errors)).length;
        const active=rows.filter(row=>['Queued','Holding','Preparing','Processing'].includes(row.state)).length;
        return rows.length+' recent · '+active+' active · '+failures+' with errors / aborted';
    }
    get serviceRows() {
        const m=this.monitorData;
        const row=(key,name,configured,detail,button)=>{
            const result=this.checks[key];
            const label=result?(result.accepted?(key==='coach'?'Validated':'Accepted'):'Test failed'):
                configured===false?'Setup needed':configured===true?'Configured':'Unverified';
            return {key,name,detail,button,label,
                chipClass:result?(result.accepted?'chip chip-good':'chip chip-bad'):configured===false?'chip chip-warn':'chip',
                checked:result?localTime(result.checkedAt)+' · '+result.outcome:'Not tested in this panel'};
        };
        return [
            row('coach','Agentforce AI',m.coachPermission,'On-demand · Latest review day: '+dayLabel(m.lastReviewDay),'Test AI'),
            row('telegram','Telegram bot',m.telegramConfigured,'Last accepted reminder day: '+dayLabel(m.lastTelegramAccepted),'Send test'),
            row('push','PWA notifications',m.deviceRegistered==null||m.firebaseConfigured==null?null:m.deviceRegistered&&m.firebaseConfigured,
                'Device: '+(m.deviceRegistered===true?'registered':m.deviceRegistered===false?'not registered':'unknown')+' · Last accepted: '+dayLabel(m.lastPushAccepted),'Send test')
        ];
    }
    get reminderLabel() {
        const m=this.monitorData;
        return m.remindersEnabled==null?'Not confirmed':m.remindersEnabled?'Enabled':'Disabled';
    }
    get inboxLabel() { return count(this.monitorData.inboxCount); }
    async checkService(event) {
        if(this.busy)return;
        const service=event.currentTarget.dataset.service;
        if(!['coach','telegram','push'].includes(service))return;
        this.busy=true;
        try{
            const message=service==='coach'?'Run a sample Agentforce review? This uses AI quota; it does not save a review.':
                'Send an actual test notification to your configured '+(service==='telegram'?'Telegram chat':'PWA device')+'?';
            if(!(await confirm.open({label:'Service connection test',message,variant:'header'})))return;
            this.checked=0;
            this.message='';
            this.actionError=false;
            const result=await probe({service});
            this.checks={...this.checks,[service]:result};
            this.actionError=!result.accepted;
            this.message=result.accepted?'Provider accepted the request. Check your device for delivery.':result.outcome;
            if(service==='coach'&&result.accepted)this.message='Agentforce sample response validated.';
        }catch(error){
            this.checks={...this.checks,[service]:{accepted:false,outcome:'TEST_REQUEST_FAILED',checkedAt:new Date().toISOString()}};
            this.actionError=true;
            this.message='Connection test could not be confirmed.';
        }finally{this.busy=false;}
    }

    connectedCallback() { this.refresh(); }
    refresh() { return this.run(); }
    choose(event) { this.day = event.target.value; }
    archive() {
        if (this.archiveDisabled) return;
        // Isolate the Big Object DML and the note queue request in separate transactions.
        return this.run(async () => {
            const written = await archive();
            if (positive(this.data.pendingNotes)) {
                try { await syncNotes(); }
                catch { throw new Error('History copies written. Retry pending notes with Sync notes.'); }
            }
            return written;
        }, 'History copies written');
    }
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
        const [live, archived, monitored] = await Promise.allSettled([status(), archiveStatus(), monitor()]);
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
        if (monitored.status === 'fulfilled') {
            this.monitorData = monitored.value || {};
        } else {
            this.monitorData = {};
            this.monitorError = errorText(monitored.reason);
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
            this.monitorError = '';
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