// B38 accident audit: read-only inspection of MCode runtime state DB.
// Answers: did project_id 7 ("filemanager") lose sessions, or is it shadowed by a duplicate row?
import { DatabaseSync } from 'node:sqlite';

const DB = 'E:/Users/Duanyi/.minimax/.minimax/v2/sqlite/runtime-state.sqlite';
const db = new DatabaseSync(DB, { readOnly: true });

const out = [];
const log = (...a) => out.push(a.map(x => typeof x === 'string' ? x : JSON.stringify(x)).join(' '));

try {
  const tables = db.prepare("select name from sqlite_master where type='table' order by name").all().map(r => r.name);
  log('TABLES', tables.join(','));

  const cols = (t) => { try { return db.prepare(`PRAGMA table_info(${t})`).all().map(r => r.name); } catch (e) { return []; } };

  const pCols = cols('local_runtime_projects');
  const sCols = cols('local_runtime_sessions');
  log('PROJ_COLS', pCols.join(','));
  log('SESS_COLS', sCols.join(','));

  // every project row that mentions filemanager
  const projRows = db.prepare("select * from local_runtime_projects where lower(workspace_dir) like '%filemanager%'").all();
  for (const r of projRows) log('PROJ_ROW', r);

  // all projects, so we can see how the sidebar would order them
  const allProj = db.prepare("select * from local_runtime_projects").all();
  log('PROJ_COUNT', allProj.length);
  for (const r of allProj) log('PROJ_ALL', r);

  // session counts per candidate project id
  const ids = projRows.map(r => r.project_id);
  if (ids.length) {
    const ph = ids.map(() => '?').join(',');
    const counts = db.prepare(`select project_id, count(*) as c from local_runtime_sessions where project_id in (${ph}) group by project_id`).all(...ids);
    log('SESSION_COUNTS_BY_PROJECT', counts);
  }

  // newest / oldest sessions of project 7 (the user's original project row)
  const timeCol = ['updated_at','last_active_at','created_at'].find(c => sCols.includes(c));
  const archCol = ['archived','is_archived','archived_at','status'].find(c => sCols.includes(c));
  log('TIME_COL', timeCol || 'none', 'ARCH_COL', archCol || 'none');
  for (const pid of ids) {
    const newest = db.prepare(`select * from local_runtime_sessions where project_id=? order by ${timeCol||'rowid'} desc limit 5`).all(pid);
    for (const r of newest) log('NEWEST', pid, r);
    const oldest = db.prepare(`select * from local_runtime_sessions where project_id=? order by ${timeCol||'rowid'} asc limit 3`).all(pid);
    for (const r of oldest) log('OLDEST', pid, r);
    if (archCol) {
      const arch = db.prepare(`select ${archCol} as v, count(*) as c from local_runtime_sessions where project_id=? group by ${archCol}`).all(pid);
      log('ARCH_DIST', pid, arch);
    }
  }

  // do any sessions still point at the original (uppercase) workspace?
  const wsRows = db.prepare("select project_id, count(*) as c from local_runtime_sessions where lower(workspace_dir) like '%filemanager%' group by project_id").all();
  log('SESS_BY_WORKSPACE', wsRows);
} catch (e) {
  log('ERROR', e && e.message ? e.message : String(e));
}

process.stdout.write(out.join('\n') + '\n');
