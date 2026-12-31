# Changelog

## 2026-12-31: One login for everyone (branch one-login)
- `captain.html` is the only login: "ID en jeu, ou e-mail staff". An e-mail signs in a staff account (checked with `staff_whoami`) and opens `staff.html`; an e-mail that is not staff is signed out with a message. An in-game ID signs in a player as before.
- `staff.html` without a staff session (or with a non-staff one) goes to that login; its own form is gone; sign-out goes back to the login.
- Captains are players: labels say "Espace joueur", "Joueur", "Créer un compte joueur". Team tools stay for the player who saves a team. No database change.
- Languages: English is the default, with a EN / FR / AR switch in the header (home, rules, privacy, terms, contact, results, analysis, player space). Arabic is Modern Standard Arabic, right to left. Staff page and Studio stay in French. Old choice FR is kept for visitors who picked it.
- Staff dashboard counts loaded once instead of twice after sign-in and after an event change.

## 2026-12-31: Home layout 3, results board first (branch design-zellige-results)
- Home opens on a full results board over the Zellige Night scene: top 10 of the latest published stage (first group) from Supabase, with team logos (saved logo first, then name/tag match from `assets/team-logos/index.json`), Maps, WWCD, Place, Kills, Total and a points bar; top 3 marked gold, silver, bronze. Phone hides Maps and Place.
- No live standings: the last finished event in `data/events.json` shows with an Archive chip; no results at all: a clean "standings coming soon" card.
- Beside the board (under it on phone): the next event card with countdown and buttons, then captain portal and Discord links.
- Under it: events posters rail, how to register, circuits, socials.
- Optional photos: put `assets/img/home-hero.webp` (16:9) and `assets/img/home-hero-phone.webp` (9:16) and they show behind the board; until then the drawn night scene stays.
- Real logos on links: Discord, TikTok, Instagram, YouTube, Linktree, Facebook, WhatsApp use their own marks (Simple Icons, CC0) on the brand colour, in the socials and the quick links; Espace capitaine uses the PMMC logo. The zellige star stays only on links with no logo.
- Fresh season: `data/site.json` `seasonStart` (2027-01-01). The site only shows events from `data/events.json` whose `start` is on or after that date; undated and older events are hidden (nothing deleted; remove or change `seasonStart` to bring them back). Empty Événements tab and home rail show "Nouvelle saison bientôt". Supabase events (home board, Résultats) are hidden with Staff > Événements > "Passer privé".
- Staff-only tools: on Résultats, Studio (header), Copier le lien, Copier pour Discord (classement, Top 10 Fraggers, qualifiés), Photoshop (CSV / JSX) and Créer l'affiche are hidden unless this browser is signed in on the Staff page with a staff account (`staff_whoami`). `studio.html` shows "Réservé au staff PMMC" to everyone else; its OBS live link (`live=1`) stays open. Writes were already blocked server-side (`pmmc.is_staff()` in every staff_/admin_ function, edge functions check `staff_whoami`).
- Résultats par match: with no published match, the empty selector is hidden and "Aucune donnée publiée." shows.
- Capitaine login: short note, "Mot de passe oublié ? Ouvrez un ticket" opens the Discord ticket invite (`TICKET_URL` in config.js overrides it).
- Shorter texts: quick links, how-to steps, circuits, contact, report, empty states.
- Header menu compact between 900 and 1239 px (from main, 27 Dec).
- Unused `miniStandings` / `miniLiveStandings` removed. `site.css?v=10`, `site.js?v=9`.

## 2026-12-24: Theme "Zellige Night" and new home layout
- Home: full-width animated hero, Casablanca at night: Hassan II minaret with its green laser, lit lantern, stars, crescent, Atlantic waves and a zellige floor with a gold shine. The next event sits on the left (title, status, countdown, buttons).
- Under the hero: latest results beside three quick links (captain portal, live results, Discord).
- Real star-and-cross zellige (`assets/img/zellige.svg`, green, blue, cream grout, gold centres): strip under every header, section dividers, footer border, card corners.
- Motion stops for visitors who turn on reduced motion. `site.css?v=6`, `site.js?v=4`, `styles.css?v=12`.

## 2026-12-22: Saisie rapide (grille)
- Staff > Résultats: new "Saisie rapide (grille)" box. One row per team, Place + Kills for up to 12 maps, keyboard like Sheets (Enter goes down, arrows), Ctrl+V pastes a block from Sheets (rows that start with a team name are matched by name; the SINGEL DAY layout with a SLOTS column every 2 maps works as is).
- Live official ranking beside the grid and checks: place used twice, no winner, kills without a place, impossible place, too many kills. Red cells block the save of that map.
- "Compléter les places 9+" gives teams with kills but no place the next free places (the sheet only types the top 8).
- Save creates the missing matches and saves drafts; "Enregistrer et publier" also publishes. Published maps are locked; per-player kills stay as they are.

## 2026-12-22: Speed
- Header logo: 51 KB PNG -> 3 KB WebP (`assets/img/pmmc-logo-96.webp`); Studio poster logo -> `pmmc-logo.webp` (8 KB, same 192 px).
- Home page: 3 Inter .woff files (89 KB) -> the shared `inter-latin.woff2` (47 KB), same file as the other pages.
- All pages now load `styles.css?v=9` (captain and studio were on v=7, so they could show an old cached stylesheet).

## 2026-12-15: PMCI registration (rules from Rulebook PMCI Morocco + PMCI registration form)
- Captain team form: device, nationality and account level per player (like the PMCI Google Form).
- `sql/14-pmci-registration.sql` (+ `tests-pmci.sql`, check-security `file_14_applied`): `events.ruleset` ('standard' | 'pmci'); PMCI events refuse a registration unless >= 3 Moroccan players, every player level >= 50, no country / brand / PUBG name, rules accepted; PMCI rosters are locked after registration. `staff_set_event_ruleset`, `staff_pmci_check`, `staff_list_events` returns ruleset.
- Staff: "Règles PMCI" button per event (Événements) and a "Contrôle PMCI" box in Équipes. Exclusions (weekly/monthly winners), bans and real device stay a staff check.

## 2026-12-15: Analysis tools and Excel export (Tournament Command merged)
- New `analysis.js` (shared, ported from PMMC_Tournament_Command.html, same scoring and tie-break as `pmmc.stage_standings`).
- `results.html` (public, `pmmc_public_*` only): new "Analyse" card per group: Rang après chaque map (bump chart, top 8), Matrice des points, Course au titre (maps restantes + kills max par map).
- `staff.html` > Résultats > "Analyse staff et export Excel" (staff only, drafts optional): Contrôle des kills (team kills vs players, duplicate places, teams without a place), Et si… (prochain map, nothing saved), matrix, rank chart, title race.
- Excel export without any library or CDN (`xlsx-lite.js`): sheets MAP n, OVERALL, PLAYERS INFO AND TEAMS, PLAYERS KILLS in the layout and colours of PUBG_Official_Results_Series_07.xlsx (formulas for totals). CSV export of the standings (UTF-8 BOM for Excel).
- `styles.css` analysis styles; cache `styles.css?v=8` on results/staff.

## 2026-12-08: Team logo library rebuilt from the PMMC logo folders
- `assets/team-logos/` replaces `assets/logos/`: 364 logos from PSD DESIINGS/08 LOGO LIBRARY (TEAMS, LADIES TEAMS) first, then MOROCCAN TEAMS LOGOS and the old app folder. 256 px WebP (was 160 px), trimmed, transparency kept. Duplicates merged (curated version kept), 4 broken flat images dropped.
- `index.json` v2: `logos {key: {n: name, t: tag}}` + `alias {team name or tag: key}` (old file names, tags like PWR/UR/X7, duplicates), so most teams get the right logo with no staff work (Ladies Training #15: 16/16).
- Photoshop: 512 px PNG copies in `PMMC_v2/assets/logos_pmmc/<key>.png` (outside the repo); the JSX asks for that folder. Build scripts kept there (`build_logos.py`, `dedupe_logos.py`).

## 2026-12-07: Studio PSD templates + Photoshop export
- `studio.html`: new "Modèle" choice for Classement général and Résultat d'un match: Design PMMC (vert), PSD violet 16 équipes (`assets/templates/psd-overall-ranking-violet.webp`, clean base of the OVERALL RANKING PSD, 1080 x 1350), or Mon fond (local image, never uploaded). Editable title and bottom banner. Live link keeps `tpl`, `title`, `foot`.
- `studio.html`: "Exporter pour Photoshop (CSV / JSX)" downloads a Photoshop Variables CSV and a .jsx script that fills text layers named `title`, `footer`, `r01_team` ... `r16_tt` (or `f01_ign` ... for fraggers, `mvp_*` for MVP) and saves a PNG + PSD copy.
- `results.html`: "Créer l'affiche" opens the Studio (PSD violet) on the same event/stage/group; new "Photoshop (CSV / JSX)" button. The old in-page poster drawing is removed.
- PSD fonts and logos: the PSD template now draws text like the PSD (Druk Bold Italic for names/title/footer, Impact for numbers, same tracking, horizontal stretch and slant). Druk Trial and Impact are used only if installed on the staff computer (local(), never served: licences forbid it); otherwise Anton (OFL, `assets/fonts/anton-latin.woff` + `OFL-Anton.txt`) replaces them and the Studio says so.
- Team logos: 325-logo library `assets/logos/<key>.webp` (160 px, from PMMC_v2/assets/logos, `index.json` keeps original PNG names). Auto-match by team name or tag; staff can correct in Studio > Logos des équipes and save (uses the staff desk session). JSX replaces smart-object layers `r01_logo`… from the PNG library; CSV gives `logos/<file>.png`.
- `sql/13-team-logos.sql` (+ `tests-team-logos.sql`, `check-security.sql` flag `file_13_applied`): `pmmc.team_logos` (RLS, no policies), `staff_set_team_logo(name, key)`, `pmmc_public_standings` and `pmmc_public_match` return `logo_key`. Anon still only gets the 7 `pmmc_public_*` functions.

## Phase 4 (Polish)
- `results.html`: bouton de partage par etape (`Copier le lien`), `Copier pour Discord` pour Top 10 Fraggers et Qualifies, rafraichissement auto toutes les 60 s, export PNG affiche `1080x1350` via `<canvas>`.
- `staff.html`: tableau de bord en direct (equipes en attente, evenements ouverts, matchs brouillons) et journal d'audit filtrable (admin uniquement).

## Phase 3 (AI Scoreboard Reading)
- `supabase/functions/read-scoreboard/index.ts`: Edge Function Deno appelant Gemini 2.5/2.0 Flash en double lecture (`temperature: 0`), matching flou IGN (>= 0.8), quota 60/jour via `ai_consume_quota`.
- `staff.html`: bouton `Lire les captures (IA)`, pre-remplissage colore (vert / orange / rouge), apercu des captures et case obligatoire `J'ai verifie ce match`.

## Phase 2 (Results & PMCI Advancement)
- `sql/03-phase2.sql` & `results.html`: matchs, placements, kills par joueur, bareme PMGC, departage WWCD, avancement automatique PMCI (regle 3/4 UIDs), export Discord.

## Phase 1 (Staff Core)
- `sql/02-phase1.sql` & `staff.html`: roles `admin`/`organiser`, evenements/etapes, approbation des equipes, tirage aleatoire et publication des groupes, audit log.

## captain-accounts (2026-11-30)
- Captain accounts (`captain.html`): sign up with in-game ID + password, save the team once, register in one click,
  check-in for Trainings, room ID/password shown to approved (and checked-in) teams, under-18 (16-17) guardian consent.
- Edge Function `captain-auth`: sign-up (5/hour/network), login with 3 tries -> 15 min lock (peppered passwords so the
  lock cannot be bypassed), password change, staff temporary-password reset, archive/restore (never delete).
- Staff: "Soiree de match" tab (check-in times, room, check-in list, promote / free slot, roster-change review,
  Discord copy) and "Capitaines" tab (search, reset, unlock, archive/restore).
- 05-hardening: approved-only "event full" + pending cap (anti-flood), one registration at a time per event;
  PMCI fix: teams qualify once when staff close a stage (was: top N added after every published match).
- Withdrawals and captain removal archive instead of deleting.
- check-security.sql: read-only RLS/grants/version check.
## captain-accounts: staff validation of new captain accounts
- New captain accounts start **pending**: no login and no captain action until staff clicks **Valider**
  (staff.html > Capitaines, badge with the pending count). **Refuser** archives the account (reason `refused`), never deletes.
- Login returns `PENDING` only after a correct password; sign-up no longer opens a session.
- Captains that existed before this change are approved once, automatically (re-running 06 never approves pending ones).
- Fix: archived/refused accounts move their Supabase Auth login email to `archived-<user id>@...`, so the same
  in-game ID can sign up again; Restore gives the email back.
- New: `staff_list_pending_captains`, `staff_approve_captain`, `svc_captain_status`, `svc_captain_refuse`;
  `check-security.sql` reports `file_06_latest`. Tests: `tests-captains.sql` sections 3b and 15.

## 2026-12-01: Security Advisor fixes, old public form retired
- `sql/07-advisor-fixes.sql`: search_path pinned on `placement_points` / `kill_points`, 11 missing foreign-key
  indexes, `rls_auto_enable()` no longer callable through the API.
- Old anonymous Training form retired: `register_training` and `pmmc_open_events` no longer callable (data kept).
  `index.html` now explains the 4 steps and links to the captain area. Public (anon) can call only `pmmc_public_*`.
- `check-security.sql` reports `file_07_applied`. `.gitignore` for `supabase/.temp/`.

## 2026-12-02: Design B "Arches"
- `styles.css`: Moroccan green night background, gold accents, red/green flag stripe, logo in an arch frame,
  arch-topped key cards (`.card.arch`), gold standard buttons, red main player actions (`.cta`: register, check-in).
- Pages tagged: index, captain (login + events), staff (login), results (filters); `styles.css?v=3` cache bump.

## 2026-12-02: Quick results (lobby + text), pro layout pass
- `sql/08-quick-results.sql`: `staff_prepare_lobby` builds a Training slot list from approved teams (no stage/group setup),
  `staff_set_slot` (swap), team-only kills (pasted / old-app results), Training publish allows no-shows and gaps.
  `results_get` returns slots and event type. Tests: `sql/tests-quick-results.sql`. `check-security.sql`: `file_08_applied`.
- staff.html Results: Lobby panel (prepare, edit slots, copy for Discord), Slot column, "Kills equipe" box,
  "Coller le resultat (texte)" (lines like `1 TEAM 9`, `#2 TEAM - 13 kills`, `4 slot 12 5`, or a RANK/TEAM/SLOT/KILLS table).
- Pro layout pass: calmer home hero, no shimmer/pulse effects. styles.css?v=5.

## 2026-12-02: WhatsApp / Discord slot-list importer
- `sql/09-slotlist-import.sql`: `staff_import_slotlist(event, name, start, slots)` creates or targets a Training event,
  creates/approves teams, builds the Lobby group, and assigns exact slots; `staff_list_registrations` now uses `LEFT JOIN`
  on `pmmc.players` so imported 0-player teams appear in Equipes. Tests: `sql/tests-slotlist-import.sql`. `check-security.sql`: `file_09_applied`.
- `staff.html` Results: collapsible "Importer une slot-list (WhatsApp / Discord)" panel porting header/date/slot parsing
  with editable preview before 1-click lobby creation.
- `staff.html` Evenements: added 1-click "Creer depuis une slot-list" shortcut and persistent "Masquer les fermes" filter
  so closed/archived events stay hidden from the table and dropdowns by default.
- Unified site (`index.html`, `site.css`, `site.js`, `captain.html`, `results.html`): merged the public PMMC community hub
  into `pmmc-training` with direct same-tab navigation and zero duplicated features (`pmmc-website` redirects here).

## 2026-12-04: Studio (posters & broadcast) merged into the platform
- New `studio.html` (from the old Tournament Command poster studio): overall standings, match result, MVP,
  top 10 fraggers (1080x1350, x2 size) and a transparent 1920x1080 stream overlay, drawn from live published results
  (public read-only functions only, no login). Live link `studio.html?live=1&...` refreshes every 30 s for OBS / venue screens.
- Links: staff.html topbar "Studio affiches", results.html "Studio".
