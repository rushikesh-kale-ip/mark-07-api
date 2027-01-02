// Framework-independent tests for the LWC controller. Salesforce compilation
// and real Big Object queries still require org deployment validation.
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';
import { test } from 'node:test';
import assert from 'node:assert/strict';

const source = readFileSync(new URL('../../force-app/main/default/lwc/mark07Storage/mark07Storage.js', import.meta.url), 'utf8')
    .replace(/^import .*;\r?\n/gm, '')
    .replace(/@api\s+/g, '')
    .replace('export default class', 'class') + '\nMark07Storage;';
const live = { daily: 28, dailyEligible: 25, history: 31, eligible: 5, used: 8, capacity: 10, actions: 4, knowledge: 2, phases: 1, regularRecords: 67, estimatedRegularKB: 134,
    dailyCutoff: '2026-12-23', historyCutoff: '2026-11-30', archiveBatch: 5, dailyBatch: 25 };

function setup(overrides = {}) {
    const calls = [];
    const mock = (name, value) => async (...args) => { calls.push([name, ...args]); return value; };
    const context = {
        LightningElement: class {},
        confirm: { open: mock('confirm', true) },
        status: mock('status', { ...live }),
        archiveStatus: mock('archiveStatus', { days: 2, noteCopies: 0, atLeast: false, scheduleState: 'WAITING' }),
        monitor: mock('monitor', {}),
        archive: mock('archive', 5),
        verify: mock('verify', 5),
        cleanDaily: mock('cleanDaily', 25),
        cleanHistory: mock('cleanHistory', 5),
        restoreDay: mock('restoreDay', 1),
        ...overrides
    };
    const Component = runInNewContext(source, context);
    return { component: new Component(), calls };
}

test('refresh reports separate live, archive and storage metrics; delete is locked', async () => {
    const { component: c } = setup();
    assert.equal(c.dailyDisabled, true);
    await c.refresh();
    assert.equal(c.dailyTotal, '28');
    assert.equal(c.historyTotal, '31');
    assert.equal(c.archivedTotal, '2');
    assert.equal(c.progressValue, 80);
    assert.equal(c.locked, true);
    assert.equal(c.scheduleState, 'WAITING');
});

test('verification unlocks History; refresh and deletion invalidate verification', async () => {
    const { component: c, calls } = setup();
    await c.refresh();
    await c.verify();
    assert.equal(c.locked, false);
    assert.equal(c.checked, 5);
    await c.refresh();
    assert.equal(c.locked, true);
    await c.verify();
    await c.history();
    assert.equal(c.locked, true);
    assert.match(c.message, /History rows removed: 5/);
    assert.equal(calls.filter(x => x[0] === 'cleanHistory').length, 1);
});

test('confirmation is locked against duplicate destructive clicks and cancellation does not mutate', async () => {
    let resolveConfirm;
    const { component: c, calls } = setup({ confirm: { open: () => new Promise(resolve => { resolveConfirm = resolve; }) } });
    await c.refresh();
    await c.verify();
    const first = c.history();
    assert.equal(c.busy, true);
    await c.history();
    await c.daily();
    resolveConfirm(false);
    await first;
    assert.equal(c.busy, false);
    assert.equal(c.locked, false);
    assert.equal(calls.filter(x => x[0] === 'cleanHistory' || x[0] === 'cleanDaily').length, 0);
});

test('archive read failure does not zero the live counters or pretend archive copies are absent', async () => {
    const { component: c } = setup({ archiveStatus: async () => { throw Error('Big Object unavailable'); } });
    await c.refresh();
    assert.equal(c.dailyTotal, '28');
    assert.equal(c.archivedTotal, '—');
    assert.equal(c.archiveError, 'Big Object unavailable');
    assert.equal(c.archiveDisabled, false);
});

test('post-operation refresh failure preserves write outcome but disables deletion', async () => {
    let reads = 0;
    const { component: c } = setup({ status: async () => {
        if (++reads === 1) return live;
        throw Error('Refresh failed');
    } });
    await c.refresh();
    await c.archive();
    assert.equal(c.message, 'History copies written: 5');
    assert.equal(c.readError, 'Refresh failed');
    assert.equal(c.archiveDisabled, true);
    assert.equal(c.locked, true);
    assert.equal(c.dailyTotal, '—');
});

test('verification failure cannot unlock History', async () => {
    const { component: c } = setup({ verify: async () => { throw { body: { message: 'Archive mismatch' } }; } });
    await c.refresh();
    await c.verify();
    assert.equal(c.message, 'Archive mismatch');
    assert.equal(c.locked, true);
    assert.equal(c.actionError, true);
});

test('restore requires a valid selected date within Salesforce cutoff', async () => {
    const { component: c, calls } = setup();
    await c.refresh();
    assert.equal(c.restoreDisabled, true);
    c.choose({ target: { value: '2026-12-01' } });
    assert.equal(c.restoreDisabled, true);
    await c.restore();
    c.choose({ target: { value: '2026-11-30' } });
    assert.equal(c.restoreDisabled, false);
    await c.restore();
    assert.equal(calls.filter(x => x[0] === 'restoreDay').length, 1);
    assert.equal(calls.find(x => x[0] === 'restoreDay')[1].day, '2026-11-30');
});

test('archive caps are marked as lower bounds; over-capacity storage is not clamped in text', async () => {
    const { component: c } = setup({
        status: async () => ({ ...live, used: 12 }),
        archiveStatus: async () => ({ days: 10000, atLeast: true })
    });
    await c.refresh();
    assert.equal(c.archivedTotal, (10000).toLocaleString() + '+');
    assert.equal(c.progressValue, 100);
    assert.match(c.usageLabel, /120%/);
});

test('whole MB usage never masquerades as precise org usage; estimate is separate', async () => {
    const { component: c } = setup({ status: async () => ({ ...live, used: 0, capacity: 5 }) });
    await c.refresh();
    assert.equal(c.usageLabel, '0 / 5 MB (0%)');
    assert.equal(c.estimatedStorageLabel, '~134 KB');
    assert.equal(c.regularRecordsLabel, '67');
    c.data = { ...live, estimatedRegularKB: 2048 };
    assert.equal(c.estimatedStorageLabel, '~2 MB');
});

test('configurable archive allocation preserves small percentages and capped counts', async () => {
    const { component: c } = setup();
    await c.refresh();
    assert.equal(c.archiveCapacityLabel, (1000000).toLocaleString());
    assert.equal(c.archivePercentLabel, '<0.01%');
    c.archiveCapacity = 200;
    assert.equal(c.archivePercentLabel, '1%');
    c.archiveData = { days: 10000, noteCopies: 0, atLeast: true };
    c.archiveCapacity = 1000000;
    assert.equal(c.archivePercentLabel, 'At least 1%');
    assert.equal(c.archiveProgressValue, 1);
    c.archiveCapacity = 0;
    assert.equal(c.archiveUsageAvailable, false);
    assert.equal(c.archivePercentLabel, '—');
    c.archiveCapacity = 1000000;
    c.archiveData = {};
    assert.equal(c.archiveUsageAvailable, false);
    assert.equal(c.archivePercentLabel, '—');
});

test('object cards use live profile-scoped counts and distinguish zero from unavailable', async () => {
    const { component: c } = setup();
    await c.refresh();
    assert.equal(c.actionTotal, '4');
    assert.equal(c.knowledgeTotal, '2');
    assert.equal(c.phaseTotal, '1');
    c.data = { actions: 0, knowledge: 0, phases: 0 };
    assert.equal(c.actionTotal, '0');
    assert.equal(c.knowledgeTotal, '0');
    assert.equal(c.phaseTotal, '0');
    c.data = {};
    assert.equal(c.actionTotal, '—');
    assert.equal(c.knowledgeTotal, '—');
    assert.equal(c.phaseTotal, '—');
});

test('owner authorization rejection clears inventory and prevents destructive actions', async () => {
    const denied=async()=>{throw new Error('MARK 07 owner access required.')};
    const {component:c,calls}=setup({status:denied,archiveStatus:denied,monitor:denied});
    await c.refresh();
    assert.equal(c.dailyTotal,'—');
    assert.equal(c.hasStatus,false);
    assert.equal(c.locked,true);
    assert.equal(c.dailyDisabled,true);
    assert.equal(c.restoreDisabled,true);
    await c.history();await c.daily();await c.archive();
    assert.equal(calls.filter(x=>['cleanDaily','cleanHistory','archive'].includes(x[0])).length,0);
});

