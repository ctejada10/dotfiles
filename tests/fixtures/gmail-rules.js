// The Gmail engine and both accounts' rules in Node, with small stand-ins for the
// Apps Script services. Run by tests/gmail-rules.sh. Every sender here is made up.
'use strict';
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const crypto = require('crypto');

const GMAIL = path.join(__dirname, '../../gmail');
const PERSONAL = 'carlos@carlosetejada.com';
const WORK = 'carlos@karejucar.com';
const FIELDS = {
  'todoist-address': 'todo@tasks.example',
  'health-insurers': ['insurer.example'],
  'health-retail': ['pharmacy.example'],
  'health-noise': ['promo.clinic.example'],
  'health-senders': ['clinic.example'],
  'health-invoice-sender': 'billing@therapy.example',
  'finance-noise': ['promo.bank.example'],
  'finance-loyalty-query': 'from:points@bank.example',
  billers: ['biller.example'],
  'card-issuers': ['bank.example'],
  lenders: ['lender.example'],
  'payment-services': ['wallet.example'],
  'family-forward': 'relative@family.example',
  'family-mortgage-sender': 'mortgage@house.example',
  'work-clients': [{ id: 'c-one', label: 'One', domains: ['client.example'], paperwork: { from: 'papers@portal.example', subject: 'Sign off' } }],
};

let failed = 0;
function check(name, ok, detail) {
  if (ok) console.log('  ok    ' + name);
  else { failed++; console.log('  FAIL  ' + name + (detail === undefined ? '' : '\n        ' + JSON.stringify(detail))); }
}
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

/** One account's Apps Script project. `drive` is shared by both, as the folder is. */
function project(me, drive) {
  const template = me === PERSONAL ? 'Rules.personal.gs.op' : 'Rules.work.gs.op';
  const rules = fs.readFileSync(path.join(GMAIL, template), 'utf8')
    .replace(/\{\{ op:\/\/Private\/gmail-rules\/([a-z-]+) \}\}/g, (_, field) => {
      if (!(field in FIELDS)) throw new Error('no stand-in for the 1Password field ' + field);
      return JSON.stringify(FIELDS[field]);
    });
  const world = { props: {}, filters: {}, labels: {}, hits: () => 0, searches: [], n: 0, triggers: [], viewers: drive.viewers, mail: [] };
  const iter = (list) => { let i = 0; return { hasNext: () => i < list.length, next: () => list[i++] }; };
  const file = (f) => ({
    getName: () => f.name, getId: () => f.id, getOwner: () => ({ getEmail: () => f.owner }), isTrashed: () => !!f.trashed,
    getLastUpdated: () => new Date(f.at), getBlob: () => ({ getDataAsString: () => f.text }), setContent: (s) => { f.text = s; },
  });
  const own = [];
  const weekly = {
    getOwner: () => ({ getEmail: () => PERSONAL }), getFiles: () => iter(drive.files.map(file)), addViewer: (who) => drive.viewers.push(who),
  };
  const redesign = {
    getFilesByName: (name) => iter(own.filter((f) => f.name === name).map(file)),
    createFile: (name, text) => { const f = { name, text, id: 'own-' + own.length, owner: me, at: 0 }; own.push(f); return file(f); },
    createFolder: () => { drive.made = true; return weekly; },
  };
  const planted = { getOwner: () => ({ getEmail: () => 'stranger@elsewhere.example' }), getFiles: () => iter(drive.planted.map(file)) };
  const props = {
    getProperty: (k) => (k in world.props ? world.props[k] : null), setProperty: (k, v) => { world.props[k] = v; },
    deleteProperty: (k) => { delete world.props[k]; }, getProperties: () => ({ ...world.props }), getKeys: () => Object.keys(world.props),
  };
  const trigger = (name) => {
    const t = { getHandlerFunction: () => name };
    const chain = new Proxy({}, { get: (_, k) => (k === 'create' ? () => { world.triggers.push(t); return t; } : () => chain) });
    return chain;
  };
  const context = vm.createContext({
    console, Date, JSON, Logger: { log: () => {} },
    Session: { getActiveUser: () => ({ getEmail: () => me }) },
    PropertiesService: { getUserProperties: () => props },
    LockService: { getUserLock: () => ({ tryLock: () => true, releaseLock: () => {} }) },
    Utilities: {
      DigestAlgorithm: { SHA_256: 'sha256' }, base64Encode: (b) => b.toString('base64'),
      computeDigest: (_, s) => crypto.createHash('sha256').update(s).digest(), formatDate: () => '2027/01/03',
    },
    DriveApp: {
      getFoldersByName: () => iter([redesign]), createFolder: () => redesign,
      searchFolders: (q) => { if (!q.includes('Weekly Gmail rules')) throw new Error(q); return iter(drive.made ? [planted, weekly] : [planted]); },
    },
    GmailApp: {
      search: (q) => { world.searches.push(q); return new Array(world.hits(q)).fill(0); },
      moveThreadsToTrash: () => {}, sendEmail: (to, subject, body) => world.mail.push({ to, subject, body }),
    },
    Gmail: { Users: {
      Labels: {
        list: () => ({ labels: Object.entries(world.labels).map(([name, id]) => ({ name, id })) }),
        create: (body) => { world.labels[body.name] = 'L-' + body.name; return { id: 'L-' + body.name }; },
      },
      Settings: { Filters: {
        list: () => ({ filter: Object.entries(world.filters).map(([id, f]) => ({ id, ...f })) }),
        create: (body) => { if (world.fail) throw new Error('quota'); const id = 'F-' + (++world.n); world.filters[id] = body; return { id }; },
        remove: (_, id) => { if (!world.filters[id]) throw new Error('no filter ' + id); delete world.filters[id]; },
      } },
    } },
    ScriptApp: {
      getProjectTriggers: () => world.triggers.slice(), deleteTrigger: (t) => world.triggers.splice(world.triggers.indexOf(t), 1),
      newTrigger: trigger, WeekDay: { SUNDAY: 0 },
    },
  });
  vm.runInContext(rules + '\n' + fs.readFileSync(path.join(GMAIL, 'Engine.gs'), 'utf8'), context, { filename: template });
  world.run = (code) => vm.runInContext(code, context);
  world.result = () => { const f = own.find((x) => x.name === 'weekly-result-' + me + '.json'); return f && JSON.parse(f.text); };
  return world;
}

const drive = { files: [], planted: [], viewers: [], made: false };
let clock = 1;
function week(account, day, batch, owner = PERSONAL) {
  const name = 'weekly-' + account + '-' + day + '.json';
  const text = typeof batch === 'string' ? batch : JSON.stringify(batch);
  drive.files = drive.files.filter((f) => f.name !== name).concat({ name, text, owner, id: name, at: clock++ });
}
const rule = (id, over) => ({ id: 'w-' + id, from: ['news@shop.example'], labels: ['Newsletters'], archive: true, why: 'test', ...over });

console.log('\nsetup');
const home = project(PERSONAL, drive);
const work = project(WORK, drive);
home.run('applyLabels(); applyFilters(); installTriggers()');
work.run('applyLabels(); applyFilters(); installTriggers()');
const base = Object.keys(home.filters).length;
check('both accounts make their own filters', base > 40 && Object.keys(work.filters).length > 5, base);
check('the owner makes the folder and shares it to read, once', drive.made && same(drive.viewers, [WORK]), drive.viewers);
check('the rules are checked every hour', home.triggers.filter((t) => t.getHandlerFunction() === 'applyWeeklyRules').length === 1);

console.log('\na week with new rules');
week(PERSONAL, '2027-01-03', { add: [rule('shop'), rule('ads', { from: ['ads@noise.example', 'mail.noise.example'], labels: undefined, archive: undefined, trash: true })] });
week(WORK, '2027-01-03', { add: [rule('supplier', { labels: ['Suppliers'], from: ['orders@parts.example'] })] });
home.run('applyWeeklyRules()'); work.run('applyWeeklyRules()');
const made = Object.values(home.filters).slice(base);
check('each rule becomes its filters', same(made, [
  { criteria: { query: 'from:(news@shop.example)' }, action: { addLabelIds: ['L-Newsletters'], removeLabelIds: ['INBOX'] } },
  { criteria: { query: 'from:(ads@noise.example OR mail.noise.example)' }, action: { addLabelIds: ['L-_deleted', 'TRASH'] } },
]), made);
check('each account reads only its own file', same(home.result().added, ['w-shop', 'w-ads']) && same(work.result().added, ['w-supplier']), [home.result(), work.result()]);
const before = home.searches.length;
home.run('applyWeeklyRules()');
check('an hour with no new file does nothing', home.searches.length === before && Object.keys(home.filters).length === base + 2);

console.log('\nlater weeks');
week(PERSONAL, '2027-01-10', { add: [rule('shop', { subject: ['big sale'], notSubject: ['your order'] })], remove: ['w-ads', 'noise-health'] });
home.run('applyWeeklyRules()');
check('a rule can change and another go', Object.keys(home.filters).length === base + 1
  && Object.values(home.filters).pop().criteria.query === 'from:(news@shop.example) subject:("big sale") -subject:"your order"', Object.values(home.filters).slice(base));
check("a rule in the repo can't be removed", home.result().refused.length === 1 && home.result().refused[0].id === 'noise-health', home.result());
home.run('applyFilters()');
check('applying the repo again keeps the weekly rules', Object.keys(home.filters).length === base + 1 && same(home.result().inForce, ['w-shop']), home.result());
home.run('reviewDigest()'); work.run('reviewDigest()');
const digest = JSON.parse(work.mail[0].body);
check('the work digest says what was applied', home.mail.length === 0 && same(digest.weekly.added, ['w-supplier']), digest.weekly);

console.log('\nwhat a file can never do');
const refusal = (raw, hits, on = home) => { on.hits = hits || (() => 0); const why = on.run('rdRefusal_(' + JSON.stringify(raw) + ')'); on.hits = () => 0; return why; };
const NO = [
  ['a bank', rule('x', { from: ['offers@bank.example'] }), /protected/],
  ["a bank's marketing address", rule('x', { from: ['promo.bank.example'], labels: undefined, archive: undefined, trash: true }), /protected/],
  ['a doctor', rule('x', { from: ['clinic.example'] }), /protected/],
  ['the mortgage', rule('x', { from: ['mortgage@house.example'] }), /protected/],
  ["Carlos's own domains", rule('x', { from: ['karejucar.com'] }), /protected/],
  ["a person's address", rule('x', { from: ['someone@gmail.com'] }), /person/],
  ['a whole mail provider', rule('x', { from: ['icloud.com'] }), /person/],
  ['a query in place of a sender', rule('x', { from: ['a@b.example OR in:inbox'] }), /not a sender/],
  ['a top-level domain', rule('x', { from: ['example'] }), /not a sender/],
  ['a phrase that breaks out', rule('x', { subject: ['sale") OR in:inbox ("'] }), /character/],
  ['a forward', { ...rule('x'), forward: 'a@b.example' }, /unknown field forward/],
  ['a hidden label', rule('x', { labels: ['_fwd/Dad'] }), /not a label/],
  ['the Todoist label', rule('x', { labels: ['Todoist'] }), /not a label/],
  ["a repo rule's id", { ...rule('x'), id: 'money-in' }, /id must/],
  ['a delete that also files', rule('x', { trash: true }), /nothing else/],
  ['a rule that does nothing', rule('x', { labels: [], archive: false }), /does nothing/],
  ['too short a life', rule('x', { expireDays: 1 }), /expireDays/],
  ['too long a query', rule('x', { from: Array.from({ length: 40 }, (_, i) => 'a-rather-long-sender-name-' + i + '@newsletters.shop.example') }), /1500/],
  ['no rule at all', null, /not a rule/],
];
NO.forEach(([name, raw, why]) => { const got = refusal(raw); check(name, why.test(got), got); });
check('a client, at work', /protected/.test(refusal(rule('x', { from: ['ap@client.example'], labels: ['Suppliers'] }), null, work)));
check("a client's paperwork, at work", /protected/.test(refusal(rule('x', { from: ['papers@portal.example'], labels: ['Suppliers'] }), null, work)));
const wrote = refusal(rule('x'), (q) => (q === 'in:sent to:news@shop.example' ? 1 : 0));
check('someone Carlos has written to', /written to/.test(wrote), wrote);
const trash = rule('x', { labels: undefined, archive: undefined, trash: true });
const files = refusal(trash, (q) => (/label:receipts/.test(q) && /is:starred/.test(q) && /^newer_than/.test(q) ? 1 : 0));
check('deleting mail another rule files', /would delete/.test(files), files);
const pings = refusal(rule('x'), (q) => (/\{label:notify\}$/.test(q) ? 1 : 0));
check('archiving mail that notifies', /notifies/.test(pings), pings);
check('and a plain rule passes', refusal(rule('x')) === '' && refusal(trash) === '');

console.log('\nfiles that should be ignored or stopped');
const kept = Object.keys(home.filters).length;
week(PERSONAL, '2027-01-17', { add: Array.from({ length: 41 }, (_, i) => rule('many-' + i)) });
home.run('applyWeeklyRules()');
check('a file with too many rules adds none', Object.keys(home.filters).length === kept && /more than 40/.test(home.result().refused[1].why), home.result().refused.length);
week(PERSONAL, '2027-01-17', 'not json');
home.run('applyWeeklyRules()');
check('a file that is not JSON is reported', home.result().refused.some((r) => r.why === 'not JSON'), home.result().refused);
drive.files = drive.files.filter((f) => !f.name.includes('01-17'));
week(PERSONAL, '2027-01-24', { add: [rule('stranger')] }, 'stranger@elsewhere.example');
drive.planted = [{ name: 'weekly-' + PERSONAL + '-2027-01-31.json', text: JSON.stringify({ add: [rule('planted')] }), owner: 'stranger@elsewhere.example', id: 'p', at: 99 }];
home.run('applyWeeklyRules()');
check("another person's file or folder is never read", Object.keys(home.filters).length === kept && same(home.result().inForce, ['w-shop']), home.result());

console.log('\na failure halfway');
drive.files = drive.files.filter((f) => !f.name.includes('01-24'));
week(PERSONAL, '2027-01-31', { add: [rule('one'), rule('two')] });
home.fail = true;
let threw = false;
try { home.run('applyWeeklyRules()'); } catch (e) { threw = e.message === 'quota'; }
home.fail = false;
home.run('applyWeeklyRules()');
check('is tried again the next hour, with no copy left', threw && Object.keys(home.filters).length === kept + 2
  && same(home.result().inForce.sort(), ['w-one', 'w-shop', 'w-two']), home.result());

process.exit(failed ? 1 : 0);
