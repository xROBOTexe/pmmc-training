/* PMMC analysis: rank after each map, points matrix, title race, what-if, kill audit.
   Ported from PMMC_Tournament_Command.html. Same official scoring and tie-break order as pmmc.stage_standings:
   total, WWCD, placement points, kills, last-match placement, team name.
   Data shape: { teams: [{key, name, tag}], matches: [{num, map, status, results: [{key, rank, kills, teamKills, players: [{ign, kills}]}]}] } */
(function(){
  const PLACEMENT = { 1: 10, 2: 6, 3: 5, 4: 4, 5: 3, 6: 2, 7: 1, 8: 1 };
  const pp = r => PLACEMENT[r] || 0;
  const esc = v => String(v ?? "").replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  const T = {
    fr: { noMaps: "Aucun map publié pour l'instant.", team: "Équipe", total: "Total", place: "Pts place", kills: "Kills", mapTotals: "Totaux du map",
      noWwcd: "pas de WWCD", leader: "En tête", alive: "Encore possible", tieOnly: "Égalité au mieux", out: "Hors course", gap: "Écart", ceil: "Plafond",
      status: "Statut", next: "Pour passer devant au prochain map", leadBy: "Devant de", already: "Déjà à égalité ou devant", kills1: "kill", killsN: "kills",
      onlyKills: "kills sans points de placement", needMore: "Il faut {n} pts : plus d'un map", audOk: "Les kills de chaque équipe correspondent à ses joueurs sur les {n} maps.",
      audNone: "Aucun kill de joueur saisi.", audTeam: "équipe", audPlayers: "joueurs", place_: "Place", reset: "Réinitialiser", noTeams: "Aucune équipe." },
    en: { noMaps: "No published map yet.", team: "Team", total: "Total", place: "Place pts", kills: "Kills", mapTotals: "Map totals",
      noWwcd: "no WWCD", leader: "Leader", alive: "Alive", tieOnly: "Tie-break only", out: "Out", gap: "Gap", ceil: "Ceiling",
      status: "Status", next: "Next map to go top", leadBy: "Lead by", already: "Already level or ahead", kills1: "kill", killsN: "kills",
      onlyKills: "kills with no placement points", needMore: "Needs {n} pts: more than one map", audOk: "Every team's kills match its players on all {n} maps.",
      audNone: "No player kills entered.", audTeam: "team", audPlayers: "players", place_: "Place", reset: "Reset", noTeams: "No teams." },
    ar: { noMaps: "لم تُنشر أي خريطة بعد.", team: "الفريق", total: "المجموع", place: "نقاط المركز", kills: "القتلات", mapTotals: "مجاميع الخريطة",
      noWwcd: "بدون WWCD", leader: "المتصدر", alive: "ما زال ممكنًا", tieOnly: "التعادل في أحسن الأحوال", out: "خارج السباق", gap: "الفارق", ceil: "الحد الأقصى",
      status: "الحالة", next: "للتقدم في الخريطة القادمة", leadBy: "متقدم بـ", already: "متعادل أو متقدم أصلًا", kills1: "قتلة", killsN: "قتلات",
      onlyKills: "قتلات دون نقاط مركز", needMore: "يحتاج {n} نقطة: أكثر من خريطة واحدة", audOk: "قتلات كل فريق تطابق لاعبيه في {n} خرائط.",
      audNone: "لم تُدخل أي قتلات للاعبين.", audTeam: "الفريق", audPlayers: "اللاعبون", place_: "المركز", reset: "إعادة الضبط", noTeams: "لا توجد فرق." }
  };
  const tr = L => T[L] || T.en;

  function standings(d, upTo, extra){
    let ms = d.matches.slice(0, upTo == null ? d.matches.length : upTo);
    if (extra) ms = ms.concat([extra]);
    let last = -1; ms.forEach((m, i) => { if (m.results.some(x => x.rank > 0)) last = i; });
    const rows = d.teams.map(t => ({ key: t.key, name: t.name, tag: t.tag, per: ms.map(() => null), mp: 0, wwcd: 0, place: 0, kills: 0, total: 0, latest: 999 }));
    const by = {}; rows.forEach(r => by[r.key] = r);
    ms.forEach((m, i) => m.results.forEach(x => {
      const r = by[x.key]; if (!r || !(x.rank > 0)) return;
      const p = pp(x.rank), k = Math.max(0, +x.kills || 0);
      r.per[i] = { rank: x.rank, kills: k, place: p, pts: p + k };
      r.mp++; if (x.rank === 1) r.wwcd++; r.place += p; r.kills += k; r.total += p + k;
      if (i === last) r.latest = x.rank;
    }));
    rows.sort((a, b) => b.total - a.total || b.wwcd - a.wwcd || b.place - a.place || b.kills - a.kills || a.latest - b.latest || a.name.localeCompare(b.name));
    rows.forEach((r, i) => r.rank = i + 1);
    return rows;
  }
  const played = d => { let n = 0; d.matches.forEach((m, i) => { if (m.results.some(x => x.rank > 0)) n = i + 1; }); return n; };

  // Rank after each map: SVG bump chart of the current top 8
  function bump(d, W, H, L){
    const n = played(d);
    if (n < 1) return `<p class="mut">${esc(tr(L).noMaps)}</p>`;
    const per = []; for (let i = 1; i <= n; i++){ const m = {}; standings(d, i).forEach(r => m[r.key] = r.rank); per.push(m); }
    const fin = standings(d, n).slice(0, 8); const maxR = Math.max(8, ...fin.map(r => Math.max(...per.map(p => p[r.key]))));
    const Lm = 34, R = 92, Tm = 18, B = 26;
    const x = i => n === 1 ? (Lm + W - R) / 2 : Lm + i * (W - Lm - R) / (n - 1), y = rk => Tm + (rk - 1) * (H - Tm - B) / (maxR - 1);
    let g = ""; const labs = [];
    for (let k = 1; k <= maxR; k += (maxR > 12 ? 3 : 1)) g += `<text x="${Lm - 10}" y="${y(k) + 4}" fill="#7d8a82" font-size="12" text-anchor="end">${k}</text>`;
    for (let i = 0; i < n; i++) g += `<line x1="${x(i)}" x2="${x(i)}" y1="${Tm - 6}" y2="${H - B + 4}" stroke="rgba(255,255,255,.08)"/><text x="${x(i)}" y="${H - 6}" fill="#a9b8ae" font-size="12" text-anchor="middle">M${d.matches[i].num || i + 1}</text>`;
    fin.slice().reverse().forEach(r => {
      const lead = r.rank === 1, col = lead ? "#e3b23c" : r.rank <= 3 ? "#3ddc84" : "#7d8a82";
      g += `<polyline points="${per.map((p, i) => `${x(i)},${y(p[r.key])}`).join(" ")}" fill="none" stroke="${col}" stroke-width="${lead ? 4 : 2.5}" stroke-linejoin="round" opacity="${r.rank <= 3 ? 1 : .8}"/>`;
      g += per.map((p, i) => `<circle cx="${x(i)}" cy="${y(p[r.key])}" r="${lead ? 5 : 3.5}" fill="${col}"><title>${esc(r.name)} : ${p[r.key]}</title></circle>`).join("");
      labs.push({ y: y(per[n - 1][r.key]), c: lead ? "#e3b23c" : r.rank <= 3 ? "#3ddc84" : "#a9b8ae", t: String(r.tag || r.name).slice(0, 9) });
    });
    labs.sort((a, b) => a.y - b.y); labs.forEach((l, i) => { l.ly = i ? Math.max(l.y, labs[i - 1].ly + 14) : l.y; });
    const over = labs.length ? labs[labs.length - 1].ly - (H - B) : 0; if (over > 0) labs.forEach(l => l.ly -= over);
    labs.forEach(l => { g += `<line x1="${x(n - 1) + 6}" x2="${x(n - 1) + 12}" y1="${l.y}" y2="${l.ly}" stroke="${l.c}" opacity=".5"/><text x="${x(n - 1) + 14}" y="${l.ly + 4}" fill="${l.c}" font-size="12.5" font-weight="700">${esc(l.t)}</text>`; });
    return `<svg viewBox="0 0 ${W} ${H}" width="100%" role="img" aria-label="Rank after each map">${g}</svg>`;
  }

  // Points matrix: every team on every map, cell colour scales with points
  function matrix(d, L){
    const t = tr(L), st = standings(d), n = d.matches.length;
    if (!played(d)) return `<p class="mut">${esc(t.noMaps)}</p>`;
    const mx = Math.max(1, ...st.flatMap(r => r.per.filter(Boolean).map(c => c.pts)));
    const head = `<thead><tr><th>#</th><th>${t.team}</th>${d.matches.map(m => `<th class="c">M${m.num}${m.map ? `<small>${esc(m.map)}</small>` : ""}</th>`).join("")}<th>WWCD</th><th>${t.place}</th><th>${t.kills}</th><th>${t.total}</th></tr></thead>`;
    const body = st.map(r => `<tr><td class="${r.rank <= 3 ? "rank-" + r.rank : ""}">${r.rank}</td><td><b>${esc(r.tag)}</b> ${esc(r.name)}</td>${r.per.map(c => {
      if (!c) return `<td class="c mut">–</td>`;
      const a = c.pts / mx, bg = c.rank === 1 ? `rgba(227,178,60,${.25 + a * .6})` : `rgba(61,220,132,${a * .5})`;
      return `<td class="c" style="background:${bg};${a > .55 ? "color:#0a120e" : ""}"><b>${c.pts}</b><small>#${c.rank} · ${c.kills}k</small></td>`; }).join("")}<td>${r.wwcd}</td><td>${r.place}</td><td>${r.kills}</td><td class="pts">${r.total}</td></tr>`).join("");
    const foot = `<tfoot><tr><td></td><td class="mut">${t.mapTotals}</td>${d.matches.map(m => { const rs = m.results.filter(x => x.rank > 0); const w = rs.find(x => x.rank === 1); const tm = w && d.teams.find(x => x.key === w.key); const k = rs.reduce((a, x) => a + (+x.kills || 0), 0); return `<td class="c mut"><b>${k}k</b><small>${tm ? "WWCD " + esc(tm.tag || tm.name) : t.noWwcd}</small></td>`; }).join("")}<td colspan="4"></td></tr></tfoot>`;
    return `<div class="tw"><table class="ana-mx">${head}<tbody>${body}</tbody>${foot}</table></div>`;
  }

  function needOptions(need, L){
    const t = tr(L);
    if (need <= 0) return [t.already];
    const o = [];
    if (need > 10) o.push("WWCD + " + (need - 10) + " " + t.killsN);
    else { for (const r of [1, 2, 3, 4, 5, 6, 7]){ const k = Math.max(0, need - pp(r)); o.push((r === 1 ? "WWCD" : "#" + r) + (k ? " + " + k + " " + (k > 1 ? t.killsN : t.kills1) : "")); if (o.length === 2) break; } }
    o.push(need + " " + t.onlyKills);
    return o;
  }
  // Title race: gap, ceiling with `left` maps to play and `cap` kills per map, status, what it takes next map
  function race(d, left, cap, L){
    const t = tr(L), n = played(d), st = standings(d, n);
    if (!n) return `<p class="mut">${esc(t.noMaps)}</p>`;
    const Ld = st[0];
    return `<div class="tw"><table><thead><tr><th>#</th><th>${t.team}</th><th>Pts</th><th>${t.gap}</th><th>${t.ceil}</th><th>${t.status}</th><th>${t.next}</th></tr></thead><tbody>` + st.map(r => {
      const gap = Ld.total - r.total, ceil = r.total + left * (10 + cap), need = gap + 1;
      const s = r === Ld ? `<span class="pill ok">${t.leader}</span>` : !left ? `<span class="pill">${t.out}</span>` : ceil > Ld.total ? `<span class="pill ana-alive">${t.alive}</span>` : ceil === Ld.total ? `<span class="pill">${t.tieOnly}</span>` : `<span class="pill ana-out">${t.out}</span>`;
      const opts = r === Ld ? `${t.leadBy} ${Ld.total - (st[1] ? st[1].total : 0)}` : !left ? "–" : need <= 10 + cap ? needOptions(need, L).slice(0, 2).join(" / ") : t.needMore.replace("{n}", need);
      return `<tr><td class="${r.rank <= 3 ? "rank-" + r.rank : ""}">${r.rank}</td><td><b>${esc(r.tag)}</b> ${esc(r.name)}</td><td class="pts">${r.total}</td><td>${gap ? "−" + gap : "–"}</td><td>${left ? ceil : r.total}</td><td>${s}</td><td class="mut">${esc(opts)}</td></tr>`;
    }).join("") + `</tbody></table></div>`;
  }

  // What-if: projected standings after one more map with the finishes `wi` = {key: {rank, kills}}
  function whatIf(d, wi){
    const n = played(d), before = {}; standings(d, n).forEach(r => before[r.key] = r.rank);
    const res = Object.entries(wi).filter(([, v]) => v.rank > 0).map(([k, v]) => ({ key: k, rank: +v.rank, kills: +v.kills || 0 }));
    return standings(d, n, res.length ? { num: 0, map: "what-if", results: res } : null).map(r => ({ ...r, move: before[r.key] - r.rank }));
  }

  // Kill audit (staff): team kill points vs the sum of its players' kills, per map
  function audit(d, L){
    const t = tr(L), out = []; let any = false;
    d.matches.forEach(m => m.results.forEach(r => {
      if (!(r.rank > 0) || !r.players) return;
      const ps = r.players.reduce((a, p) => a + (+p.kills || 0), 0);
      if (ps > 0) any = true;
      if (r.teamKills != null && ps > 0 && ps !== +r.teamKills){ const tm = d.teams.find(x => x.key === r.key); out.push(`M${m.num} · ${esc(tm ? tm.name : r.key)} : ${t.audTeam} ${r.teamKills}, ${t.audPlayers} ${ps}`); }
    }));
    if (!any) return `<p class="mut">${esc(t.audNone)}</p>`;
    return out.length ? `<ul class="ana-issues">${out.map(x => `<li>${x}</li>`).join("")}</ul>` : `<p class="ana-ok">${esc(t.audOk.replace("{n}", d.matches.length))}</p>`;
  }

  window.PMMCAna = { pp, standings, played, bump, matrix, race, whatIf, audit, esc };
})();
