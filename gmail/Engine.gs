/**
 * Gmail redesign — engine. Rules live in Rules.gs (CONFIG), rendered from Rules.<account>.gs.op.
 *
 * Entry points (run from the editor):
 *   dryRun()            report only: per-rule match counts, samples, overlaps, unmatched inbox senders
 *   applyLabels()       create every label in CONFIG.labels (idempotent)
 *   applyFilters()      delete ALL existing filters (backup taken first), create CONFIG filters
 *   backfill()          label existing mail per rule (adds labels only; never archives/deletes). Resumable.
 *   removeOldLabels()   delete labels listed in CONFIG.oldLabels that are not in CONFIG.labels
 *   installTriggers()   router every 10 min, housekeeping daily, the weekly review's rules every hour
 *   router()            forwards anything carrying a CONFIG.forwards label, then removes that label
 *   housekeeping()      trashes expired mail per rule.expireDays
 *   reviewDigest()      mails CONFIG.reviewTo a week of evidence for the Sunday review (if set)
 *   applyWeeklyRules()  adds and removes the filters the Sunday review asks for, within the limits below
 */
const RD_FOLDER = 'Gmail Redesign';
// Delete rules tag what they trash, so has:nouserlabels in:trash finds only what Carlos deleted by hand.
const RD_DELETED = '_deleted';

function rdFolder_() {
  const it = DriveApp.getFoldersByName(RD_FOLDER);
  return it.hasNext() ? it.next() : DriveApp.createFolder(RD_FOLDER);
}
function rdWrite_(name, obj) {
  const f = rdFolder_(), s = JSON.stringify(obj, null, 1), files = f.getFilesByName(name);
  if (files.hasNext()) { const file = files.next(); file.setContent(s); return file; }
  return f.createFile(name, s, 'application/json');
}
function rdRead_(name) {
  const files = rdFolder_().getFilesByName(name);
  return files.hasNext() ? JSON.parse(files.next().getBlob().getDataAsString()) : null;
}
function rdMe_() { return Session.getActiveUser().getEmail().toLowerCase(); }

/**
 * The inbox category a rule's mail gets when CONFIG.categorize is on. Mimestream can notify only for a whole inbox
 * or its Primary category, so Notify mail goes to Primary and other mail a rule leaves in the inbox goes to Updates.
 * Mail no rule touches keeps Gmail's own category. A rule can set `category` itself.
 */
function rdCategory_(r) {
  if (!CONFIG.categorize || r.trash || r.archive) return null;
  if (r.category) return r.category;
  return (r.labels || []).indexOf('Notify') >= 0 ? 'CATEGORY_PERSONAL' : 'CATEGORY_UPDATES';
}

/** Every rule in force: CONFIG's, then those the weekly review added. */
function rdRules_() {
  const weekly = rdWeeklyState_();
  return CONFIG.rules.concat(Object.keys(weekly).map(function (id) { return weekly[id].rule; }));
}

/** Expand rules into concrete Gmail filters (one per label, so parent labels work). */
function rdFilters_(rules) {
  const out = [];
  rules.forEach(function (r) {
    const labels = (r.labels || []).slice();
    labels.forEach(function (lab, i) {
      const action = { addLabelIds: [lab] };
      if (i === 0) {
        const rem = [];
        if (r.archive) rem.push('INBOX');
        if (r.read) rem.push('UNREAD');
        if (r.notImportant) rem.push('IMPORTANT');
        if (r.notSpam) rem.push('SPAM');
        if (rem.length) action.removeLabelIds = rem;
        if (r.star) action.addLabelIds.push('STARRED');
        if (r.trash) action.addLabelIds.push('TRASH');
        if (rdCategory_(r)) action.addLabelIds.push(rdCategory_(r));
      }
      out.push({ id: r.id, query: r.query, action: action });
    });
    if (!labels.length) {
      const action = { addLabelIds: [], removeLabelIds: [] };
      if (r.trash) action.addLabelIds.push(RD_DELETED, 'TRASH');
      if (r.archive) action.removeLabelIds.push('INBOX');
      if (r.read) action.removeLabelIds.push('UNREAD');
      if (r.notSpam) action.removeLabelIds.push('SPAM');
      out.push({ id: r.id, query: r.query, action: action });
    }
  });
  return out;
}

/* ---------------- dry run ---------------- */
function dryRun() {
  const window = CONFIG.dryRunWindow || 'newer_than:365d';
  const report = { account: rdMe_(), at: new Date().toISOString(), window: window, rules: [], overlaps: [], unmatched: {} };
  const seen = {};   // threadId -> [ruleIds]
  rdRules_().forEach(function (r) {
    if (r.query.length > 1500) report.rules.push({ id: r.id, error: 'query > 1500 chars (' + r.query.length + ')' });
    let threads = [], start = 0;
    while (true) {
      const page = GmailApp.search('(' + r.query + ') ' + window, start, 500);
      threads = threads.concat(page);
      if (page.length < 500 || threads.length >= 3000) break;
      start += 500;
    }
    const samples = threads.slice(0, 12).map(function (t) {
      const m = t.getMessages()[0];
      return m.getFrom().slice(0, 60) + ' | ' + t.getFirstMessageSubject().slice(0, 80);
    });
    threads.forEach(function (t) { (seen[t.getId()] = seen[t.getId()] || []).push(r.id); });
    report.rules.push({ id: r.id, labels: r.labels, archive: !!r.archive, trash: !!r.trash, count: threads.length, capped: threads.length >= 3000, samples: samples });
  });
  const pairs = {};
  Object.keys(seen).forEach(function (tid) {
    const ids = seen[tid].filter(function (x, i, a) { return a.indexOf(x) === i; });
    if (ids.length > 1) { const k = ids.sort().join(' + '); pairs[k] = (pairs[k] || 0) + 1; }
  });
  report.overlaps = Object.keys(pairs).map(function (k) { return { rules: k, threads: pairs[k] }; })
    .sort(function (a, b) { return b.threads - a.threads; });
  // what would stay in the inbox with no rule at all (last 90 days)
  const recent = GmailApp.search('newer_than:90d -in:sent -in:chats', 0, 500);
  recent.forEach(function (t) {
    if (seen[t.getId()]) return;
    const m = t.getMessages()[0];
    const from = m.getFrom();
    const k = (from.match(/<([^>]+)>/) || [null, from])[1].toLowerCase();
    const u = report.unmatched[k] || (report.unmatched[k] = { n: 0, subjects: [] });
    u.n++;
    if (u.subjects.length < 4) u.subjects.push(t.getFirstMessageSubject().slice(0, 80));
  });
  const file = rdWrite_('dryrun-' + report.account + '.json', report);
  Logger.log('DRYRUN OK: %s rules, %s overlap pairs, %s unmatched senders -> %s',
    report.rules.length, report.overlaps.length, Object.keys(report.unmatched).length, file.getId());
}

/* ---------------- labels ---------------- */
function rdLabelMap_() {
  const map = {};
  (Gmail.Users.Labels.list('me').labels || []).forEach(function (l) { map[l.name] = l.id; });
  return map;
}
function rdLabels_() {
  const deletes = CONFIG.rules.some(function (r) { return r.trash && !(r.labels || []).length; });
  return CONFIG.labels.concat(deletes ? [{ name: RD_DELETED, hidden: true }] : []);
}

function applyLabels() {
  const map = rdLabelMap_();
  let made = 0;
  const labels = rdLabels_();
  labels.forEach(function (l) {
    const name = typeof l === 'string' ? l : l.name;
    if (map[name]) return;
    const body = { name: name, labelListVisibility: 'labelShow', messageListVisibility: 'show' };
    if (l.color) body.color = l.color;
    if (l.hidden) { body.labelListVisibility = 'labelHide'; body.messageListVisibility = 'hide'; }
    map[name] = Gmail.Users.Labels.create(body, 'me').id;
    made++;
  });
  Logger.log('LABELS OK: %s created, %s total', made, labels.length);
}

/* ---------------- filters ---------------- */
/** Creates one filter, its label names turned into ids, and returns its own id. */
function rdCreateFilter_(map, f) {
  const action = JSON.parse(JSON.stringify(f.action));
  action.addLabelIds = (action.addLabelIds || []).map(function (n) {
    if (['STARRED', 'TRASH', 'IMPORTANT', 'INBOX', 'UNREAD'].indexOf(n) >= 0 || n.indexOf('CATEGORY_') === 0) return n;
    if (!map[n]) throw new Error('Missing label ' + n + ' for rule ' + f.id);
    return map[n];
  });
  if (!action.addLabelIds.length) delete action.addLabelIds;
  if (action.removeLabelIds && !action.removeLabelIds.length) delete action.removeLabelIds;
  return Gmail.Users.Settings.Filters.create({ criteria: { query: f.query }, action: action }, 'me').id;
}

function applyFilters() {
  const map = rdLabelMap_();
  const existing = (Gmail.Users.Settings.Filters.list('me') || {}).filter || [];
  rdWrite_('filters-before-apply-' + rdMe_() + '-' + Date.now() + '.json', existing);
  existing.forEach(function (f) { Gmail.Users.Settings.Filters.remove('me', f.id); });
  // The weekly review's filters went with the rest, so they are made again below.
  rdForgetWeekly_();
  let made = 0;
  const errors = [];
  rdFilters_(CONFIG.rules).forEach(function (f) {
    try { rdCreateFilter_(map, f); made++; } catch (e) { errors.push(f.id + ': ' + e.message); }
  });
  Logger.log('FILTERS OK: removed %s, created %s, errors %s %s', existing.length, made, errors.length, errors.join(' ; '));
  applyWeeklyRules();
}

/* ---------------- the weekly review's rules ---------------- */
// Every Sunday the review writes what it wants as one file per account, in the Drive folder RD_WEEKLY:
//   weekly-<account>-<yyyy-mm-dd>.json
//   { "add": [{ "id", "from": [], "subject"?: [], "notSubject"?: [], "labels"?: [], "archive"?, "read"?, "trash"?,
//               "expireDays"?, "why" }], "remove": ["id"] }
// Files are read in name order and never changed, so together they are the history. A rule is one the review built
// from mail, so nothing in a file is trusted: it can only name senders and subject phrases, never a query, a forward
// or a hidden label, and rdRefusal_ holds Carlos's limits whatever the file says. Never real people, clients, banks
// or health, and never a delete that would catch mail another rule files.
const RD_WEEKLY = 'Weekly Gmail rules';
const RD_WEEKLY_MAX = 40;        // new rules in one go; more than this is a mistake, so none is added
const RD_KEYS = ['id', 'from', 'subject', 'notSubject', 'labels', 'archive', 'read', 'trash', 'expireDays', 'why'];
// Mail from an address here comes from a person, whoever they are.
const RD_FREEMAIL = ['gmail.com', 'googlemail.com', 'icloud.com', 'me.com', 'mac.com', 'outlook.com', 'hotmail.com', 'live.com',
  'msn.com', 'yahoo.com', 'aol.com', 'proton.me', 'protonmail.com', 'pm.me', 'fastmail.com', 'hey.com', 'gmx.com', 'comcast.net',
  'verizon.net', 'optonline.net', 'att.net'];

function rdWeeklyFolder_() {
  const it = DriveApp.searchFolders('title = "' + RD_WEEKLY + '" and trashed = false');
  while (it.hasNext()) {
    const f = it.next(), owner = f.getOwner();
    if (owner && owner.getEmail().toLowerCase() === CONFIG.weeklyOwner) return f;
  }
  return null;
}

/** This account's files, oldest first, and only those the owner of the folder made. */
function rdWeeklyFiles_() {
  const folder = rdWeeklyFolder_(), out = [];
  if (!folder) return out;
  const it = folder.getFiles(), name = new RegExp('^weekly-' + CONFIG.account.replace(/\./g, '\\.') + '-\\d{4}-\\d{2}-\\d{2}\\.json$');
  while (it.hasNext()) {
    const f = it.next(), owner = f.getOwner();
    if (name.test(f.getName()) && !f.isTrashed() && owner && owner.getEmail().toLowerCase() === CONFIG.weeklyOwner) out.push(f);
  }
  return out.sort(function (a, b) { return a.getName() < b.getName() ? -1 : 1; });
}

/** What is applied now: rule id -> { rule, hash, filters }, one property each since a property holds 9 KB. */
function rdWeeklyState_() {
  const all = PropertiesService.getUserProperties().getProperties(), out = {};
  Object.keys(all).filter(function (k) { return k.indexOf('weekly_') === 0; }).forEach(function (k) {
    out[k.slice(7)] = JSON.parse(all[k]);
  });
  return out;
}
function rdForgetWeekly_() {
  const props = PropertiesService.getUserProperties();
  Object.keys(rdWeeklyState_()).forEach(function (id) { props.deleteProperty('weekly_' + id); });
  props.deleteProperty('weeklySeen');
}

function rdDomain_(sender) { return sender.slice(sender.indexOf('@') + 1); }
/** Whether one names the other's mail: the same address, or a domain and something inside it. */
function rdSameSender_(a, b) {
  if (a.indexOf('@') >= 0 && b.indexOf('@') >= 0) return a === b;
  const x = rdDomain_(a), y = rdDomain_(b);
  return x === y || x.slice(-y.length - 1) === '.' + y || y.slice(-x.length - 1) === '.' + x;
}

/** A file's rule as the engine's own, its query built here from plain senders and phrases. */
function rdWeeklyRule_(raw) {
  const quote = function (s) { return '"' + s + '"'; };
  let query = 'from:(' + raw.from.join(' OR ') + ')';
  if ((raw.subject || []).length) query += ' subject:(' + raw.subject.map(quote).join(' OR ') + ')';
  (raw.notSubject || []).forEach(function (s) { query += ' -subject:' + quote(s); });
  const rule = { id: raw.id, labels: raw.labels || [], query: query };
  ['archive', 'read', 'trash', 'expireDays'].forEach(function (k) { if (raw[k]) rule[k] = raw[k]; });
  return rule;
}

/** Why a rule isn't allowed, or '' when it is. The checks that search mail come last. */
function rdRefusal_(raw) {
  const texts = function (v) { return Array.isArray(v) && v.every(function (s) { return typeof s === 'string'; }); };
  if (!raw || typeof raw !== 'object') return 'not a rule';
  if (!/^w-[a-z0-9-]{1,60}$/.test(raw.id || '')) return 'the id must look like w-some-name';
  const extra = Object.keys(raw).filter(function (k) { return RD_KEYS.indexOf(k) < 0; });
  if (extra.length) return 'unknown field ' + extra[0];
  if (!texts(raw.from) || !raw.from.length || raw.from.length > 40) return 'needs 1 to 40 senders';
  const bad = raw.from.filter(function (s) { return !/^([a-z0-9._+-]+@)?([a-z0-9-]+\.)+[a-z]{2,}$/.test(s); });
  if (bad.length) return 'not a sender: ' + bad[0].slice(0, 60);
  const phrases = (raw.subject || []).concat(raw.notSubject || []);
  if (!texts(raw.subject || []) || !texts(raw.notSubject || []) || phrases.length > 40) return 'bad subject phrases';
  if (phrases.some(function (s) { return !s.trim() || s.length > 80 || /["\\(){}\r\n]/.test(s); })) return 'a subject phrase holds a character it can\'t';
  if (!texts(raw.labels || [])) return 'bad labels';
  const known = CONFIG.labels.filter(function (l) { return typeof l === 'string'; });
  const unknown = (raw.labels || []).filter(function (l) { return known.indexOf(l) < 0; });
  if (unknown.length) return 'not a label a weekly rule can use: ' + unknown[0].slice(0, 60);
  if (['archive', 'read', 'trash'].some(function (k) { return raw[k] !== undefined && typeof raw[k] !== 'boolean'; })) return 'archive, read and trash are true or false';
  if (raw.expireDays !== undefined && !(Number.isInteger(raw.expireDays) && raw.expireDays >= 7)) return 'expireDays is 7 or more';
  if (raw.trash && ((raw.labels || []).length || raw.archive || raw.expireDays)) return 'a delete does nothing else';
  if (!raw.trash && !(raw.labels || []).length && !raw.archive) return 'does nothing';
  if (raw.expireDays && !(raw.labels || []).length) return 'expireDays needs a label';

  // Carlos's own domains, and the people, clients, banks and providers his rules name.
  const mine = [CONFIG.account, CONFIG.weeklyOwner].map(rdDomain_).concat(CONFIG.protect || []);
  for (let i = 0; i < raw.from.length; i++) {
    const s = raw.from[i];
    if (RD_FREEMAIL.indexOf(rdDomain_(s)) >= 0) return s + ' is a person\'s address';
    if (mine.some(function (p) { return rdSameSender_(s, String(p).toLowerCase()); })) return s + ' is on a protected list';
    if (GmailApp.search('in:sent to:' + s, 0, 1).length) return s + ' is someone Carlos has written to';
  }
  const query = rdWeeklyRule_(raw).query;
  if (query.length > 1500) return 'the query is over 1500 characters; split it';
  const spelled = function (l) { return 'label:' + l.toLowerCase().replace(/[ /]/g, '-'); };
  const hides = raw.trash ? ['is:starred'].concat((CONFIG.keepLabels || []).map(spelled)) : [];
  if (raw.trash || raw.archive) hides.push(spelled('Notify'));
  if (hides.length && GmailApp.search('newer_than:365d ' + query + ' {' + hides.join(' ') + '}', 0, 1).length) {
    return raw.trash ? 'would delete mail another rule files or that is starred' : 'would archive mail that notifies';
  }
  return '';
}

/** Hourly. Does nothing until the review adds, changes or removes a file. */
function applyWeeklyRules() {
  const lock = LockService.getUserLock();
  if (!lock.tryLock(1000)) return;
  try { rdApplyWeekly_(); } finally { lock.releaseLock(); }
}
function rdApplyWeekly_() {
  const props = PropertiesService.getUserProperties(), files = rdWeeklyFiles_();
  const seen = files.map(function (f) { return f.getId() + ':' + f.getLastUpdated().getTime(); }).join(' ');
  if (seen === (props.getProperty('weeklySeen') || '')) return;

  const refused = [], wanted = {};
  files.forEach(function (f) {
    let batch;
    try { batch = JSON.parse(f.getBlob().getDataAsString()); } catch (e) { batch = null; }
    if (!batch || typeof batch !== 'object') { refused.push({ file: f.getName(), why: 'not JSON' }); return; }
    (batch.remove || []).forEach(function (id) {
      if (wanted[id]) delete wanted[id];
      else refused.push({ file: f.getName(), id: String(id).slice(0, 80), why: 'not a weekly rule, so it can\'t be removed here' });
    });
    (batch.add || []).forEach(function (raw) { wanted[raw && raw.id] = { raw: raw, file: f.getName() }; });
  });

  const state = rdWeeklyState_(), added = [], removed = [];
  const hashOf = function (raw) { return Utilities.base64Encode(Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, JSON.stringify(raw))); };
  const fresh = Object.keys(wanted).filter(function (id) { return !state[id] || state[id].hash !== hashOf(wanted[id].raw); });
  // After applyFilters every weekly rule is new again, so the ceiling is on what one file adds.
  const counts = {};
  fresh.forEach(function (id) { counts[wanted[id].file] = (counts[wanted[id].file] || 0) + 1; });
  const map = rdLabelMap_();
  const drop = function (id) {
    state[id].filters.forEach(function (f) { try { Gmail.Users.Settings.Filters.remove('me', f); } catch (e) { /* already gone */ } });
    props.deleteProperty('weekly_' + id);
    removed.push(id);
  };
  Object.keys(state).forEach(function (id) { if (!wanted[id]) drop(id); });
  fresh.forEach(function (id) {
    const w = wanted[id];
    const why = counts[w.file] > RD_WEEKLY_MAX ? 'more than ' + RD_WEEKLY_MAX + ' rules in one file' : rdRefusal_(w.raw);
    if (why) { refused.push({ file: w.file, id: String(id).slice(0, 80), why: why }); return; }
    if (state[id]) drop(id);
    const rule = rdWeeklyRule_(w.raw), made = [];
    try {
      if (rule.trash && !map[RD_DELETED]) throw new Error('run applyLabels first');
      rdFilters_([rule]).forEach(function (f) { made.push(rdCreateFilter_(map, f)); });
    } catch (e) {
      made.forEach(function (f) { Gmail.Users.Settings.Filters.remove('me', f); });
      throw e;   // the next hour tries again, since weeklySeen isn't set
    }
    props.setProperty('weekly_' + id, JSON.stringify({ rule: rule, hash: hashOf(w.raw), filters: made }));
    added.push(id);
  });
  props.setProperty('weeklySeen', seen);
  rdWrite_('weekly-result-' + rdMe_() + '.json', { account: rdMe_(), at: new Date().toISOString(), added: added,
    removed: removed.filter(function (id) { return added.indexOf(id) < 0; }), refused: refused, inForce: Object.keys(rdWeeklyState_()) });
  Logger.log('WEEKLY RULES OK: added %s, removed %s, refused %s', added.length, removed.length, refused.length);
}

/* ---------------- backfill (labels only) ---------------- */
function backfill() {
  const t0 = Date.now();
  const props = PropertiesService.getUserProperties();
  const map = rdLabelMap_();
  let state = JSON.parse(props.getProperty('bf_state') || '{"i":0,"page":null,"done":false,"n":0}');
  const skip = CONFIG.noBackfill || [];
  const rules = CONFIG.rules.filter(function (r) {
    return !r.trash && (r.labels || []).some(function (n) { return skip.indexOf(n) < 0; });
  });
  while (state.i < rules.length && Date.now() - t0 < 4.5 * 60 * 1000) {
    const r = rules[state.i];
    const ids = r.labels.filter(function (n) { return skip.indexOf(n) < 0; }).map(function (n) { return map[n]; });
    const res = Gmail.Users.Messages.list('me', { q: r.query + ' ' + (CONFIG.backfillWindow || ''), maxResults: 500, pageToken: state.page || undefined });
    const msgs = (res.messages || []).map(function (m) { return m.id; });
    if (msgs.length) {
      Gmail.Users.Messages.batchModify({ ids: msgs, addLabelIds: ids }, 'me');
      state.n += msgs.length;
    }
    if (res.nextPageToken) state.page = res.nextPageToken;
    else { state.i++; state.page = null; }
  }
  state.done = state.i >= rules.length;
  props.setProperty('bf_state', JSON.stringify(state));
  Logger.log((state.done ? 'BACKFILL DONE' : 'BACKFILL PARTIAL - run again') + ': rule %s/%s, %s messages labeled', state.i, rules.length, state.n);
}
function backfillReset() { PropertiesService.getUserProperties().deleteProperty('bf_state'); Logger.log('reset'); }

/* ---------------- old labels ---------------- */
function removeOldLabels() {
  const keep = CONFIG.labels.map(function (l) { return typeof l === 'string' ? l : l.name; });
  const map = rdLabelMap_();
  let n = 0;
  (CONFIG.oldLabels || []).forEach(function (name) {
    if (keep.indexOf(name) >= 0 || !map[name]) return;
    Gmail.Users.Labels.remove('me', map[name]);
    n++;
  });
  Logger.log('OLD LABELS REMOVED: %s', n);
}

/* ---------------- router + housekeeping ---------------- */
function router() {
  (CONFIG.forwards || []).forEach(function (f) {
    if (!/@/.test(f.to) || /TBD/.test(f.to)) return;
    const label = GmailApp.getUserLabelByName(f.label);
    if (!label) return;
    const threads = label.getThreads(0, 50);
    threads.forEach(function (t) {
      t.getMessages().forEach(function (m) {
        if (m.isInTrash()) return;
        const key = 'fwd_' + f.label + '_' + m.getId();
        const props = PropertiesService.getUserProperties();
        if (props.getProperty(key)) return;
        m.forward(f.to);
        props.setProperty(key, '1');
      });
      t.removeLabel(label);
      if (f.thenTrash) t.moveToTrash();
    });
  });
}

function housekeeping() {
  rdRules_().filter(function (r) { return r.expireDays; }).forEach(function (x) {
    let threads;
    do {
      threads = GmailApp.search('(' + x.query + ') older_than:' + x.expireDays + 'd -is:starred -label:Todoist', 0, 100);
      if (threads.length) GmailApp.moveThreadsToTrash(threads);
    } while (threads.length === 100);
  });
  const props = PropertiesService.getUserProperties();
  const all = props.getKeys().filter(function (k) { return k.indexOf('fwd_') === 0; });
  if (all.length > 400) all.slice(0, all.length - 400).forEach(function (k) { props.deleteProperty(k); });
}

/* ---------------- weekly review digest (CONFIG.reviewTo) ---------------- */
// The Sunday Claude review reads only the personal account, so an account with CONFIG.reviewTo mails it the
// same evidence about itself: what no rule caught and Carlos handled by hand, and what rules archived or
// deleted (possible misfires). Read-only on mail; the digest is the only thing sent.
function reviewDigest() {
  if (!CONFIG.reviewTo) { Logger.log('no CONFIG.reviewTo'); return; }
  const since = Date.now() - 7 * 864e5, me = rdMe_();
  const addr = function (f) { const m = String(f).match(/<([^>]+)>/); return (m ? m[1] : String(f)).trim().toLowerCase(); };
  const brief = function (m) {
    return { date: Utilities.formatDate(m.getDate(), 'America/New_York', 'yyyy/MM/dd'), subject: m.getSubject().slice(0, 120),
      text: m.getPlainBody().replace(/\s+/g, ' ').trim().slice(0, 160) };
  };
  const unruled = {};
  [['archived', 'newer_than:7d has:nouserlabels -in:inbox -in:sent -in:trash -in:spam -in:chats -from:me'],
   ['inbox', 'newer_than:7d has:nouserlabels in:inbox -from:me'],
   ['trashed', 'newer_than:7d has:nouserlabels in:trash -from:me']].forEach(function (s) {
    GmailApp.search(s[1], 0, 150).forEach(function (t) {
      t.getMessages().forEach(function (m) {
        const from = addr(m.getFrom());
        if (m.getDate().getTime() < since || from === me) return;
        const u = unruled[from] || (unruled[from] = { sender: from, archived: 0, inbox: 0, trashed: 0, samples: [] });
        u[s[0]]++;
        if (u.samples.length < 3) u.samples.push(brief(m));
      });
    });
  });
  const ruled = [];
  rdRules_().filter(function (r) { return r.archive || r.trash; }).forEach(function (r) {
    GmailApp.search('in:anywhere newer_than:7d (' + r.query + ')', 0, 15).forEach(function (t) {
      const m = t.getMessages().pop();
      if (m.getDate().getTime() >= since && addr(m.getFrom()) !== me) {
        ruled.push(Object.assign({ rule: r.id, action: r.trash ? 'deleted' : 'archived', sender: addr(m.getFrom()) }, brief(m)));
      }
    });
  });
  const digest = { account: me, generated: new Date().toISOString(),
    unruled: Object.keys(unruled).map(function (k) { return unruled[k]; })
      .sort(function (a, b) { return (b.archived + b.inbox + b.trashed) - (a.archived + a.inbox + a.trashed); }).slice(0, 150),
    ruled: ruled.slice(0, 200), weekly: rdRead_('weekly-result-' + me + '.json') };
  GmailApp.sendEmail(CONFIG.reviewTo, 'Gmail review data: ' + me + ' ' + Utilities.formatDate(new Date(), 'America/New_York', 'yyyy/MM/dd'),
    JSON.stringify(digest, null, 1));
  Logger.log('DIGEST SENT: %s unruled senders, %s ruled messages', digest.unruled.length, digest.ruled.length);
}

function installTriggers() {
  ScriptApp.getProjectTriggers().forEach(function (t) {
    if (['router', 'housekeeping', 'reviewDigest', 'applyWeeklyRules'].indexOf(t.getHandlerFunction()) >= 0) ScriptApp.deleteTrigger(t);
  });
  ScriptApp.newTrigger('router').timeBased().everyMinutes(10).create();
  ScriptApp.newTrigger('housekeeping').timeBased().atHour(4).everyDays(1).inTimezone('America/New_York').create();
  // Sunday 6 AM, ahead of the 7:47 review.
  if (CONFIG.reviewTo) ScriptApp.newTrigger('reviewDigest').timeBased().onWeekDay(ScriptApp.WeekDay.SUNDAY).atHour(6)
    .inTimezone('America/New_York').create();
  ScriptApp.newTrigger('applyWeeklyRules').timeBased().everyHours(1).create();
  // The review writes only to the owner's Drive, so the owner's project makes the folder and lets the other account read it.
  if (rdMe_() === CONFIG.weeklyOwner) {
    const folder = rdWeeklyFolder_() || rdFolder_().createFolder(RD_WEEKLY);
    (CONFIG.weeklyReaders || []).forEach(function (who) { folder.addViewer(who); });
  }
  Logger.log('TRIGGERS OK');
}

/* ---------------- unsubscribe (CONFIG.unsubscribe senders) ---------------- */
// mailto: unsubscribes are sent from here; https: links are written to the report for a browser click.
function unsubscribe() {
  const out = [];
  (CONFIG.unsubscribe || []).forEach(function (sender) {
    const t = GmailApp.search('from:' + sender, 0, 1)[0];
    if (!t) { out.push({ sender: sender, status: 'no mail found' }); return; }
    const msgs = t.getMessages(), m = msgs[msgs.length - 1];
    const header = m.getHeader('List-Unsubscribe') || '';
    const post = m.getHeader('List-Unsubscribe-Post') || '';
    const links = (header.match(/<([^>]+)>/g) || []).map(function (x) { return x.slice(1, -1); });
    const mailto = links.filter(function (l) { return l.indexOf('mailto:') === 0; })[0];
    const https = links.filter(function (l) { return l.indexOf('http') === 0; })[0];
    if (mailto) {
      const addr = mailto.slice(7).split('?')[0];
      const subj = (mailto.match(/[?&]subject=([^&]+)/i) || [null, 'unsubscribe'])[1];
      GmailApp.sendEmail(addr, decodeURIComponent(subj), 'unsubscribe');
      out.push({ sender: sender, status: 'mailto sent', to: addr, https: https || null });
    } else if (https) {
      out.push({ sender: sender, status: 'needs browser', https: https, oneClick: /One-Click/i.test(post) });
    } else {
      out.push({ sender: sender, status: 'no List-Unsubscribe header', subject: t.getFirstMessageSubject() });
    }
  });
  const file = rdWrite_('unsubscribe-' + rdMe_() + '.json', out);
  Logger.log('UNSUBSCRIBE: %s', JSON.stringify(out.map(function (o) { return o.sender + '=' + o.status; })));
}
