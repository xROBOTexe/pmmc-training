/* PMMC official scoring engine: 10-6-5-4-3-2-1-1 + 1 pt per kill, 6-step tie-breaker.
   Same logic as core/scoring.py and Tournament Command. */
/* Official PUBG Mobile scoring, ported 1:1 from core/scoring.py */
const PLACEMENT = {1:10,2:6,3:5,4:4,5:3,6:2,7:1,8:1};
const pp = r => PLACEMENT[r] || 0;
const sortKey = r => [-r.total, -r.wwcd, -r.place, -r.kills, r.latest, r.slot];
function cmpTeams(a, b){ const A = sortKey(a), B = sortKey(b); for (let i = 0; i < A.length; i++) if (A[i] !== B[i]) return A[i] - B[i]; return 0; }
function assignTieReasons(rows){
  const groups = new Map();
  rows.forEach(r => { if (!groups.has(r.total)) groups.set(r.total, []); groups.get(r.total).push(r); });
  for (const g of groups.values()){
    if (g.length === 1){ g[0].tie = null; continue; }
    g.forEach((t, i) => {
      const adj = []; if (i > 0) adj.push(g[i-1]); if (i < g.length - 1) adj.push(g[i+1]);
      let reason = null;
      for (const o of adj){
        if (t.wwcd !== o.wwcd){ reason = 'WWCD'; break; }
        if (t.place !== o.place){ reason = 'PLACE PTS'; break; }
        if (t.kills !== o.kills){ reason = 'KILLS'; break; }
        if (t.latest !== o.latest){ reason = 'LAST MATCH'; break; }
      }
      t.tie = reason;
    });
  }
}
function computeStandings(ev, upTo, extra){
  let ms = ev.matches.slice(0, upTo == null ? ev.matches.length : upTo);
  if (extra) ms = ms.concat([extra]);
  let last = -1; ms.forEach((m, i) => { if (m.results.some(x => x.rank > 0)) last = i; });
  const rows = Object.keys(ev.slots).map(s => ({slot:+s, name:ev.slots[s].name, tag:ev.slots[s].tag, per:ms.map(() => null), mp:0, wwcd:0, place:0, kills:0, total:0, latest:999}));
  const by = {}; rows.forEach(r => by[r.slot] = r);
  ms.forEach((m, i) => m.results.forEach(x => {
    const r = by[x.slot]; if (!r || !(x.rank > 0)) return;
    const p = pp(x.rank), k = Math.max(0, +x.kills || 0);
    r.per[i] = {rank:x.rank, kills:k, place:p, pts:p + k};
    r.mp++; if (x.rank === 1) r.wwcd++; r.place += p; r.kills += k; r.total += p + k;
    if (i === last) r.latest = x.rank;
  }));
  rows.sort(cmpTeams); rows.forEach((r, i) => r.rank = i + 1); assignTieReasons(rows);
  return rows;
}
function playedCount(ev){ let n = 0; ev.matches.forEach((m, i) => { if (m.results.some(x => x.rank > 0)) n = i + 1; }); return n; }
function playerTable(ev){
  const st = computeStandings(ev); const mpBy = {}; st.forEach(r => mpBy[r.slot] = r.mp);
  return ev.players.map(p => { const k = ev.matches.map((_, i) => +(p.k[i] || 0)); return {...p, kk:k, total:k.reduce((a,b) => a + b, 0), mp: mpBy[p.slot] || 0}; })
    .sort((a, b) => b.total - a.total || a.mp - b.mp || a.ign.localeCompare(b.ign));
}
function needOptions(need){
  if (need <= 0) return ['Already level or ahead'];
  const o = [];
  if (need > 10) o.push('WWCD + ' + (need - 10) + ' kills');
  else { for (const r of [1,2,3,4,5,6,7]){ const k = Math.max(0, need - pp(r)); o.push((r === 1 ? 'WWCD' : '#' + r) + (k ? ' + ' + k + ' kill' + (k > 1 ? 's' : '') : '')); if (o.length === 2) break; } }
  o.push(need + ' kills with no placement points');
  return o;
}
