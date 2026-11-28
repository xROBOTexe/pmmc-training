# Changelog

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
