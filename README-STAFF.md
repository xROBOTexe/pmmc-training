# PMMC Staff — Mise en route (Phase 1)

1. Ouvrez **Supabase > SQL Editor > New query**, collez tout le contenu de `sql/02-phase1.sql` et cliquez sur **Run**.
2. Créez votre compte dans **Supabase > Authentication > Users > Add user** (email + mot de passe).
3. Dans **SQL Editor**, donnez-vous le rôle `admin` (remplacez `MY_EMAIL` par votre email) :
   ```sql
   insert into pmmc.staff (user_id, email, role)
   select id, email, 'admin' from auth.users where email = 'MY_EMAIL';
   ```
4. Dans **Supabase > Authentication > Sign In / Providers**, désactivez **Allow new users to sign up**.
5. Ouvrez `https://xrobotexe.github.io/pmmc-training/staff.html` et connectez-vous.
