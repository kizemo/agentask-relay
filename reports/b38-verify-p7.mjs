// B38 accident: pinpoint verification that project 7 "filemanager" chats are intact
// and enumerate duplicate project rows (case-insensitive same folder).
import { DatabaseSync } from 'node:sqlite';

const db = new DatabaseSync('E:/Users/Duanyi/.minimax/.minimax/v2/sqlite/runtime-state.sqlite', { readOnly: true });
const q = (s, ...a) => db.prepare(s).all(...a);
const L = (...a) => console.log(a.map(x => typeof x === 'string' ? x : JSON.stringify(x)).join(' '));

L('PROJ7_TOTAL_ROWS', q("select count(*) c from local_runtime_sessions where project_id=7"));
L('PROJ7_BY_ARCHIVED_VIS', q("select archived, visibility, count(*) c from local_runtime_sessions where project_id=7 group by archived, visibility"));
L('PROJ7_VISIBLE_NEWEST', q("select title, created_at_ms from local_runtime_sessions where project_id=7 and archived=0 and visibility='visible' order by created_at_ms desc limit 8"));
L('PROJ7_VISIBLE_OLDEST', q("select title, created_at_ms from local_runtime_sessions where project_id=7 and archived=0 and visibility='visible' order by created_at_ms asc limit 4"));
L('ALL_BY_ARCHIVED_VIS', q("select project_id, archived, visibility, count(*) c from local_runtime_sessions where project_id in (7,2565,2787,2801) group by project_id, archived, visibility"));
L('DUP_FOLDERS', q("select lower(workspace_dir) w, count(*) c, group_concat(project_id) ids, group_concat(coalesce(display_name,'(null)')) names from local_runtime_projects group by lower(workspace_dir) having c>1"));
L('PINNED', q("select project_id, coalesce(display_name,'(null)') name, pinned, order_index, workspace_dir, latest_activity_at_ms, session_count from local_runtime_projects where pinned=1 order by order_index"));
L('RECENT_ACTIVITY', q("select project_id, coalesce(display_name,'(null)') name, latest_activity_at_ms, session_count, hidden from local_runtime_projects order by latest_activity_at_ms desc limit 8"));
