# Lecture IA des captures de fin de match (Phase 3)

## 1. Obtenir une cle API Gemini gratuite
1. Ouvrez [Google AI Studio](https://aistudio.google.com/) et cliquez sur **Get API key**.
2. Copiez la cle (ne la mettez **jamais** dans GitHub, `config.js` ou `staff.html`).

## 2. Configurer le secret et deployer l'Edge Function
Dans le dossier `pmmc-training` :
```bash
npx supabase secrets set GEMINI_API_KEY=VOTRE_CLE_GEMINI
npx supabase functions deploy read-scoreboard
```

## 3. Base de donnees
Executez `sql/04-phase3-and-4.sql` dans **Supabase > SQL Editor > Run** (ajoute le compteur `ai_read_log` limite a 60 lectures/jour).

## Confidentialite (notice)
Sur le niveau gratuit de l'API Gemini, Google peut utiliser les images envoyees pour ameliorer ses modeles ; les captures de classement ne contiennent que des pseudos en jeu (IGN), sans donnees personnelles.
