# PMMC — Comptes capitaines (inscription une fois, check-in, room)

Les capitaines creent **un compte** (ID en jeu + mot de passe), enregistrent **leur equipe une fois**,
puis s'inscrivent a chaque Training en **un clic**. Page joueurs : `captain.html`.

## 1. Base de donnees (Supabase > SQL Editor)
1. Executez `sql/check-security.sql` : la derniere ligne indique quels fichiers sont deja appliques
   (`file_02_latest`, `file_03_latest`, `file_04_applied`, `file_05_applied`, `file_06_latest`).
2. Executez dans l'ordre ceux qui sont a `false` : `02-phase1.sql`, `03-phase2.sql`, `04-phase3-and-4.sql`.
3. Executez `sql/05-hardening.sql` (anti-spam des inscriptions + correction des qualifications PMCI).
4. Executez `sql/06-captains.sql` (re-executable : relancez-le apres chaque mise a jour du fichier).
   Les comptes capitaines deja existants au moment ou la validation staff est ajoutee restent valides ;
   tous les nouveaux comptes attendent la validation.
5. (Recommande) Executez les tests, ils annulent tout a la fin (ROLLBACK) :
   `tests-phase1.sql`, `tests-phase2.sql`, `tests-captains.sql` -> chacun doit afficher `ALL ... TESTS PASSED`.
6. Re-executez `sql/check-security.sql` : toutes les tables `rls_on = true`, `anon_can_read = false`.

> Important (05) : les equipes PMCI ne sont plus qualifiees apres chaque match publie.
> Quand une etape est terminee, cliquez **Cloturer & qualifier le top N** (onglet Evenements > Etapes du tournoi).

## 1b. Supabase Security Advisor (avertissements)
Executez `sql/07-advisor-fixes.sql` (apres 06, re-executable). Il corrige :
- **Function Search Path Mutable** (`placement_points`, `kill_points`), **Unindexed foreign keys** (11 index ajoutes),
- **Public Can Execute** sur `rls_auto_enable()` (fonction Supabase qui active RLS sur les nouvelles tables ; elle continue de marcher).
- **Ancien formulaire public** : `register_training` et `pmmc_open_events` ne sont plus appelables. Les equipes s'inscrivent
  uniquement via un compte capitaine valide par le staff. Rien n'est supprime (les equipes deja inscrites restent).
  La page d'accueil (`index.html`) explique maintenant les etapes et renvoie vers l'Espace capitaine.
  Relancer `05-hardening.sql` rouvre l'ancien formulaire : executez toujours 07 apres 05 et 06.

Avertissements **normaux**, a laisser :
- **Signed-In Users Can Execute SECURITY DEFINER** (`staff_*`, `captain_*`, `results_*`...) : le site les appelle ;
  chacune verifie elle-meme le role (staff ou capitaine valide) et refuse tous les autres.
- **Public Can Execute** sur `pmmc_public_*` : pages de resultats publiques, lecture seule, sans ID joueur.
- **RLS Enabled No Policy** : voulu, personne ne lit les tables directement.
- **Unused Index** : base neuve, a ignorer.
- **Leaked Password Protection** : utile seulement pour les comptes staff (offre Pro de Supabase) ; les mots de passe
  capitaines sont deja transformes par la fonction (`HMAC`), ce controle ne les concerne pas.

## 1c. Resultats rapides (lobby + texte), comme l'ancienne app
Executez `sql/08-quick-results.sql` (apres 05, 06 et 07 ; re-executable), puis `sql/tests-quick-results.sql`.
Dans staff.html > Resultats, pour un Training :
1. Choisissez l'evenement, **Premier slot** (ex. 3), puis **Preparer / mettre a jour le lobby** : la liste des slots
   est creee depuis les equipes approuvees (check-in en premier). Pas besoin d'etape ni de groupe.
   **Copier la liste (Discord)** donne `SLOT 03 - EQUIPE | TAG`. Changez un numero pour coller a la room (echange auto).
2. **Creer match**, puis remplissez : **Lire les captures (IA)**, ou **Coller le resultat (texte)**
   (`1 iNexorable 9`, `#2 FOR ARAB - 13 kills`, `4 slot 12 5`, ou un tableau RANK / TEAM / SLOT / KILLS copie de Sheets),
   ou a la main. Les kills peuvent etre par joueur ou seulement par equipe (colonne **Kills equipe**).
3. Training : les equipes absentes restent sans place et les trous sont acceptes. Tournoi : regle stricte 1 a N.
Relancer 03 ou 05 annule une partie de 08 : relancez alors 08.

## 2. Secret et fonction de connexion
Dans le dossier `pmmc-training` (PowerShell) :
```powershell
# 1) Generer un "pepper" secret (48 caracteres) et le garder UNIQUEMENT dans Supabase
$pepper = -join ((48..57)+(65..90)+(97..122) | Get-Random -Count 48 | % {[char]$_})
npx supabase secrets set CAPTAIN_PEPPER=$pepper

# 2) Deployer la fonction (sans verification JWT : elle verifie elle-meme les sessions)
npx supabase functions deploy captain-auth --no-verify-jwt
```
- **Ne changez jamais `CAPTAIN_PEPPER`** une fois des comptes crees : tous les mots de passe deviendraient invalides.
- Ne le mettez jamais dans GitHub, `config.js` ou un chat.
- Si la creation de compte echoue avec une erreur d'email : `npx supabase secrets set CAPTAIN_EMAIL_DOMAIN=captains.votredomaine.ma`
  (un sous-domaine a vous, sans boite mail ; aucun email n'est jamais envoye).

## 3. Reglages Supabase
- **Authentication > Sign In / Providers : desactivez "Allow new users to sign up".**
  Les comptes capitaines passent par la fonction `captain-auth`, qui fonctionne avec les inscriptions publiques desactivees.

## 4. Pourquoi c'est sur
- Le mot de passe stocke dans Supabase est `HMAC(pepper, ID:mot de passe)` : seule la fonction connait le pepper,
  donc personne ne peut contourner le blocage **3 essais = 15 minutes** en appelant Supabase directement.
- Un capitaine ne voit que **sa** equipe et **ses** inscriptions ; aucune table n'est lisible publiquement.
- La room n'est visible que par les equipes **approuvees** (et **check-in fait** pour les Trainings).
- Maximum 5 comptes crees par heure et par reseau (anti-spam).

## 4b. Validation des nouveaux comptes (staff)
Un nouveau compte capitaine ne peut **pas** se connecter tant qu'un membre du staff ne l'a pas valide.
1. Onglet **Capitaines** : le badge indique le nombre de comptes **en attente** (liste rafraichie toutes les 2 minutes).
2. Verifiez sur le Discord PMMC que la personne existe (meme pseudo Discord, ID en jeu correct).
3. **Valider** : le capitaine peut se connecter. **Refuser** : le compte est archive (raison « refuse »), rien n'est supprime,
   et l'ID en jeu redevient libre pour le vrai joueur.
4. Le capitaine qui essaie de se connecter avant validation voit : « Votre compte attend la validation du staff PMMC ».
   Ce message n'apparait qu'avec le bon mot de passe (on ne revele pas l'etat d'un compte a un inconnu).

## 5. Soiree de Training (staff)
1. Onglet **Soiree de match** : choisissez le Training, reglez **debut**, **ouverture** et **fermeture du check-in**.
2. Onglet **Equipes** (ou Soiree de match) : approuvez les equipes. Bouton **Copier la liste approuvee** pour Discord.
3. Les capitaines approuves cliquent **Confirmer notre presence** pendant la fenetre de check-in.
4. Publiez la **Room** (ID + mot de passe) : elle s'affiche sur la page des equipes check-in. Bouton **Copier pour Discord**.
5. Apres la fermeture : **Liberer la place** des equipes absentes, puis **Promouvoir** les equipes en liste d'attente
   (une equipe promue compte comme check-in et voit la room).
6. **Roster modifie : verifie** apparait quand un capitaine change un joueur apres approbation : verifiez puis cliquez.

## 6. Mot de passe oublie (ticket Discord)
1. Le capitaine ouvre un ticket avec son **ID en jeu**.
2. Onglet **Capitaines** : recherchez l'ID, verifiez que le **pseudo Discord du ticket = pseudo Discord du compte**.
3. **Reinitialiser** : un mot de passe temporaire s'affiche **une seule fois** ; envoyez-le dans le ticket.
4. A la connexion, le capitaine doit choisir un nouveau mot de passe. **Debloquer** retire un blocage 15 min.

## 6b. Archiver plutot que supprimer
Rien n'est jamais efface :
- **Archiver** (admin) un compte capitaine bloque sa connexion mais garde l'equipe et l'historique.
  L'ID en jeu redevient libre (utile si quelqu'un a cree un compte avec l'ID d'un autre joueur) et un nouveau compte
  peut etre cree avec cet ID. **Restaurer** le reactive (sauf si un autre compte actif utilise deja l'ID).
- **Refuser** (staff) un compte en attente = l'archiver avec la raison « refuse ». Restaurer un compte refuse
  le remet **en attente** de validation.
- **Se retirer** d'un evenement archive l'inscription (marquee retiree, avec la date) au lieu de l'effacer ;
  l'equipe peut se reinscrire.

## 7. Ancien formulaire anonyme
Ferme par `sql/07-advisor-fixes.sql` (voir 1b). La page d'accueil renvoie vers l'Espace capitaine.

## 8. Donnees et mineurs
- Stockes : ID en jeu, IGN et pseudo Discord du capitaine ; nom, tag et roster (IGN + ID en jeu) de l'equipe ;
  choix "tous 18+" ou "joueurs de 16-17 ans avec accord parental". Aucune date de naissance, aucun numero de telephone.
- Moins de 16 ans : non accepte. Pour un evenement LAN ou avec prix, gardez une autorisation parentale signee par mineur.
- Votre declaration CNDP doit couvrir ces comptes capitaines **avant** l'ouverture publique.
