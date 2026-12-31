/* PMMC website — static, no ads, no trackers. Player account data: see the privacy page. */
(function(){
'use strict';
const $ = s => document.querySelector(s);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const store = { get(k){ try { return localStorage.getItem(k); } catch(e){ return null; } }, set(k, v){ try { localStorage.setItem(k, v); } catch(e){} } };
const TZ = 'Africa/Casablanca';

/* ---------- icons (generic, not brand marks) ---------- */
const I = {
  home:'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><path d="M3 11 12 4l9 7v9a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z"/></svg>',
  cal:'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/></svg>',
  people:'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="9" cy="8" r="3.5"/><path d="M2.5 20c.8-3.6 3.4-5.5 6.5-5.5s5.7 1.9 6.5 5.5"/><circle cx="17.5" cy="9" r="2.6"/><path d="M17 14.6c2.4.2 4 1.8 4.6 4.4"/></svg>',
  shield:'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><path d="M12 3 4 6v6c0 4.6 3.4 8.2 8 9 4.6-.8 8-4.4 8-9V6z"/><path d="m8.5 12 2.5 2.5 4.5-5" stroke-linecap="round"/></svg>',
  chat:'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><path d="M4 5h16v11H9l-5 4z"/></svg>',
  link:'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1"/><path d="M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1"/></svg>',
  play:'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><rect x="2.5" y="5" width="19" height="14" rx="4"/><path d="m10 9 5 3-5 3z" fill="currentColor"/></svg>',
  cam:'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="3" width="18" height="18" rx="5"/><circle cx="12" cy="12" r="4"/><circle cx="17.3" cy="6.7" r="1" fill="currentColor"/></svg>',
  note:'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M14 4v10.5a3.5 3.5 0 1 1-3.5-3.5"/><path d="M14 4c.5 2.5 2.4 4 5 4"/></svg>',
  page:'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="3" width="18" height="18" rx="3"/><path d="M14 8h-1.5A1.5 1.5 0 0 0 11 9.5V21M8.5 13H15"/></svg>',
  phone:'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="6" y="2.5" width="12" height="19" rx="2.5"/><path d="M11 18.5h2" stroke-linecap="round"/></svg>',
  mail:'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="5" width="18" height="14" rx="2"/><path d="m3.5 6 8.5 7 8.5-7"/></svg>',
  share:'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M12 15V3M7.5 7.5 12 3l4.5 4.5M5 12v7a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-7"/></svg>',
  alert:'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><path d="M12 3 2 20h20z"/><path d="M12 10v4M12 17.5v.5" stroke-linecap="round"/></svg>',
  back:'<svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M15 5l-7 7 7 7"/></svg>'
};
/* brand marks: Simple Icons (CC0, simpleicons.org), drawn on the brand colour */
const BRAND = {
  discord:{c:'#5865F2',f:'#fff',p:'M20.317 4.3698a19.7913 19.7913 0 00-4.8851-1.5152.0741.0741 0 00-.0785.0371c-.211.3753-.4447.8648-.6083 1.2495-1.8447-.2762-3.68-.2762-5.4868 0-.1636-.3933-.4058-.8742-.6177-1.2495a.077.077 0 00-.0785-.037 19.7363 19.7363 0 00-4.8852 1.515.0699.0699 0 00-.0321.0277C.5334 9.0458-.319 13.5799.0992 18.0578a.0824.0824 0 00.0312.0561c2.0528 1.5076 4.0413 2.4228 5.9929 3.0294a.0777.0777 0 00.0842-.0276c.4616-.6304.8731-1.2952 1.226-1.9942a.076.076 0 00-.0416-.1057c-.6528-.2476-1.2743-.5495-1.8722-.8923a.077.077 0 01-.0076-.1277c.1258-.0943.2517-.1923.3718-.2914a.0743.0743 0 01.0776-.0105c3.9278 1.7933 8.18 1.7933 12.0614 0a.0739.0739 0 01.0785.0095c.1202.099.246.1981.3728.2924a.077.077 0 01-.0066.1276 12.2986 12.2986 0 01-1.873.8914.0766.0766 0 00-.0407.1067c.3604.698.7719 1.3628 1.225 1.9932a.076.076 0 00.0842.0286c1.961-.6067 3.9495-1.5219 6.0023-3.0294a.077.077 0 00.0313-.0552c.5004-5.177-.8382-9.6739-3.5485-13.6604a.061.061 0 00-.0312-.0286zM8.02 15.3312c-1.1825 0-2.1569-1.0857-2.1569-2.419 0-1.3332.9555-2.4189 2.157-2.4189 1.2108 0 2.1757 1.0952 2.1568 2.419 0 1.3332-.9555 2.4189-2.1569 2.4189zm7.9748 0c-1.1825 0-2.1569-1.0857-2.1569-2.419 0-1.3332.9554-2.4189 2.1569-2.4189 1.2108 0 2.1757 1.0952 2.1568 2.419 0 1.3332-.946 2.4189-2.1568 2.4189Z'},
  tiktok:{c:'#ffffff',f:'#000',p:'M12.525.02c1.31-.02 2.61-.01 3.91-.02.08 1.53.63 3.09 1.75 4.17 1.12 1.11 2.7 1.62 4.24 1.79v4.03c-1.44-.05-2.89-.35-4.2-.97-.57-.26-1.1-.59-1.62-.93-.01 2.92.01 5.84-.02 8.75-.08 1.4-.54 2.79-1.35 3.94-1.31 1.92-3.58 3.17-5.91 3.21-1.43.08-2.86-.31-4.08-1.03-2.02-1.19-3.44-3.37-3.65-5.71-.02-.5-.03-1-.01-1.49.18-1.9 1.12-3.72 2.58-4.96 1.66-1.44 3.98-2.13 6.15-1.72.02 1.48-.04 2.96-.04 4.44-.99-.32-2.15-.23-3.02.37-.63.41-1.11 1.04-1.36 1.75-.21.51-.15 1.07-.14 1.61.24 1.64 1.82 3.02 3.5 2.87 1.12-.01 2.19-.66 2.77-1.61.19-.33.4-.67.41-1.06.1-1.79.06-3.57.07-5.36.01-4.03-.01-8.05.02-12.07z'},
  instagram:{c:'#FF0069',f:'#fff',p:'M7.0301.084c-1.2768.0602-2.1487.264-2.911.5634-.7888.3075-1.4575.72-2.1228 1.3877-.6652.6677-1.075 1.3368-1.3802 2.127-.2954.7638-.4956 1.6365-.552 2.914-.0564 1.2775-.0689 1.6882-.0626 4.947.0062 3.2586.0206 3.6671.0825 4.9473.061 1.2765.264 2.1482.5635 2.9107.308.7889.72 1.4573 1.388 2.1228.6679.6655 1.3365 1.0743 2.1285 1.38.7632.295 1.6361.4961 2.9134.552 1.2773.056 1.6884.069 4.9462.0627 3.2578-.0062 3.668-.0207 4.9478-.0814 1.28-.0607 2.147-.2652 2.9098-.5633.7889-.3086 1.4578-.72 2.1228-1.3881.665-.6682 1.0745-1.3378 1.3795-2.1284.2957-.7632.4966-1.636.552-2.9124.056-1.2809.0692-1.6898.063-4.948-.0063-3.2583-.021-3.6668-.0817-4.9465-.0607-1.2797-.264-2.1487-.5633-2.9117-.3084-.7889-.72-1.4568-1.3876-2.1228C21.2982 1.33 20.628.9208 19.8378.6165 19.074.321 18.2017.1197 16.9244.0645 15.6471.0093 15.236-.005 11.977.0014 8.718.0076 8.31.0215 7.0301.0839m.1402 21.6932c-1.17-.0509-1.8053-.2453-2.2287-.408-.5606-.216-.96-.4771-1.3819-.895-.422-.4178-.6811-.8186-.9-1.378-.1644-.4234-.3624-1.058-.4171-2.228-.0595-1.2645-.072-1.6442-.079-4.848-.007-3.2037.0053-3.583.0607-4.848.05-1.169.2456-1.805.408-2.2282.216-.5613.4762-.96.895-1.3816.4188-.4217.8184-.6814 1.3783-.9003.423-.1651 1.0575-.3614 2.227-.4171 1.2655-.06 1.6447-.072 4.848-.079 3.2033-.007 3.5835.005 4.8495.0608 1.169.0508 1.8053.2445 2.228.408.5608.216.96.4754 1.3816.895.4217.4194.6816.8176.9005 1.3787.1653.4217.3617 1.056.4169 2.2263.0602 1.2655.0739 1.645.0796 4.848.0058 3.203-.0055 3.5834-.061 4.848-.051 1.17-.245 1.8055-.408 2.2294-.216.5604-.4763.96-.8954 1.3814-.419.4215-.8181.6811-1.3783.9-.4224.1649-1.0577.3617-2.2262.4174-1.2656.0595-1.6448.072-4.8493.079-3.2045.007-3.5825-.006-4.848-.0608M16.953 5.5864A1.44 1.44 0 1 0 18.39 4.144a1.44 1.44 0 0 0-1.437 1.4424M5.8385 12.012c.0067 3.4032 2.7706 6.1557 6.173 6.1493 3.4026-.0065 6.157-2.7701 6.1506-6.1733-.0065-3.4032-2.771-6.1565-6.174-6.1498-3.403.0067-6.156 2.771-6.1496 6.1738M8 12.0077a4 4 0 1 1 4.008 3.9921A3.9996 3.9996 0 0 1 8 12.0077'},
  youtube:{c:'#FF0000',f:'#fff',p:'M23.498 6.186a3.016 3.016 0 0 0-2.122-2.136C19.505 3.545 12 3.545 12 3.545s-7.505 0-9.377.505A3.017 3.017 0 0 0 .502 6.186C0 8.07 0 12 0 12s0 3.93.502 5.814a3.016 3.016 0 0 0 2.122 2.136c1.871.505 9.376.505 9.376.505s7.505 0 9.377-.505a3.015 3.015 0 0 0 2.122-2.136C24 15.93 24 12 24 12s0-3.93-.502-5.814zM9.545 15.568V8.432L15.818 12l-6.273 3.568z'},
  links:{c:'#43E55E',f:'#0b0b0b',p:'m13.73635 5.85251 4.00467-4.11665 2.3248 2.3808-4.20064 4.00466h5.9085v3.30473h-5.9365l4.22865 4.10766-2.3248 2.3338L12.0005 12.099l-5.74052 5.76852-2.3248-2.3248 4.22864-4.10766h-5.9375V8.12132h5.9085L3.93417 4.11666l2.3248-2.3808 4.00468 4.11665V0h3.4727zm-3.4727 10.30614h3.4727V24h-3.4727z'},
  facebook:{c:'#0866FF',f:'#fff',p:'M9.101 23.691v-7.98H6.627v-3.667h2.474v-1.58c0-4.085 1.848-5.978 5.858-5.978.401 0 .955.042 1.468.103a8.68 8.68 0 0 1 1.141.195v3.325a8.623 8.623 0 0 0-.653-.036 26.805 26.805 0 0 0-.733-.009c-.707 0-1.259.096-1.675.309a1.686 1.686 0 0 0-.679.622c-.258.42-.374.995-.374 1.752v1.297h3.919l-.386 2.103-.287 1.564h-3.246v8.245C19.396 23.238 24 18.179 24 12.044c0-6.627-5.373-12-12-12s-12 5.373-12 12c0 5.628 3.874 10.35 9.101 11.647Z'},
  whatsapp:{c:'#25D366',f:'#fff',p:'M17.472 14.382c-.297-.149-1.758-.867-2.03-.967-.273-.099-.471-.148-.67.15-.197.297-.767.966-.94 1.164-.173.199-.347.223-.644.075-.297-.15-1.255-.463-2.39-1.475-.883-.788-1.48-1.761-1.653-2.059-.173-.297-.018-.458.13-.606.134-.133.298-.347.446-.52.149-.174.198-.298.298-.497.099-.198.05-.371-.025-.52-.075-.149-.669-1.612-.916-2.207-.242-.579-.487-.5-.669-.51-.173-.008-.371-.01-.57-.01-.198 0-.52.074-.792.372-.272.297-1.04 1.016-1.04 2.479 0 1.462 1.065 2.875 1.213 3.074.149.198 2.096 3.2 5.077 4.487.709.306 1.262.489 1.694.625.712.227 1.36.195 1.871.118.571-.085 1.758-.719 2.006-1.413.248-.694.248-1.289.173-1.413-.074-.124-.272-.198-.57-.347m-5.421 7.403h-.004a9.87 9.87 0 01-5.031-1.378l-.361-.214-3.741.982.998-3.648-.235-.374a9.86 9.86 0 01-1.51-5.26c.001-5.45 4.436-9.884 9.888-9.884 2.64 0 5.122 1.03 6.988 2.898a9.825 9.825 0 012.893 6.994c-.003 5.45-4.437 9.884-9.885 9.884m8.413-18.297A11.815 11.815 0 0012.05 0C5.495 0 .16 5.335.157 11.892c0 2.096.547 4.142 1.588 5.945L.057 24l6.305-1.654a11.882 11.882 0 005.683 1.448h.005c6.554 0 11.89-5.335 11.893-11.893a11.821 11.821 0 00-3.48-8.413Z'}
};
const brandLogo = id => { const b = BRAND[id]; return b ? `<span class="bl" style="background:${b.c};color:${b.f}"><svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path fill="currentColor" d="${b.p}"/></svg></span>` : ''; };
const SOC_ICON = {discord:I.chat, links:I.link, tiktok:I.note, instagram:I.cam, youtube:I.play, facebook:I.page, whatsapp:I.phone};

/* ---------- strings ---------- */
const T = {
 fr:{home:'Accueil',events:'Événements',community:'Communauté',rules:'Règles',contact:'Contact',privacy:'Confidentialité',terms:'Conditions',
  heroKick:'Communauté compétitive · Casablanca',seeEvents:'Voir les événements',joinDiscord:'Rejoindre le Discord',
  next:'À ne pas manquer',allEvents:'Tous les événements',latest:'Derniers résultats',circuits:'Nos circuits',followUs:'Suivez PMMC',
  live:'En direct',open:'Inscriptions ouvertes',upcoming:'À venir',ongoing:'Chaque semaine',finished:'Terminé',all:'Tous',
  online:'En ligne',lan:'LAN',dates:'Dates',where:'Lieu',teams:'Équipes',prize:'Cashprize',time:'Horaire',maps:'Maps',
  register:'S\'inscrire',registerVia:'Inscription via',details:'Voir l\'événement',format:'Format & programme',prizes:'Prix',results:'Résultats',
  overall:'Classement général',fraggers:'Top fraggers',map:'Map',team:'Équipe',player:'Joueur',total:'Total',place:'Place',kills:'Kills',wwcd:'WWCD',
  noResults:'Les résultats seront publiés ici après vérification par le staff.',tbd:'Dates annoncées sur Discord',
  supported:'Avec le soutien de',share:'Partager',copied:'Lien copié',back:'Retour aux événements',gallery:'Visuels officiels',
  days:'j',hours:'h',mins:'min',secs:'s',startsIn:'Commence dans',
  safeTitle:'Votre sécurité d\'abord',safe1:'Le staff PMMC ne vous demandera jamais votre mot de passe, vos codes de vérification, vos UC ou un paiement.',
  safe2:'Les inscriptions sont gratuites, sauf annonce officielle sur nos canaux.',safe3:'Le Room ID et le mot de passe sont réservés aux équipes inscrites : ne les partagez jamais.',
  safe4:'Un doute sur un compte ou un message ? Signalez-le au staff.',report:'Signaler un problème',
  leaveTitle:'Vous quittez le site PMMC',leaveText:'Vous allez ouvrir un lien externe :',leaveGo:'Continuer',cancel:'Annuler',
  minors:'Moins de 18 ans ? Les événements avec prix ou en LAN demandent l\'accord écrit d\'un parent ou tuteur.',
  install:'Installer l\'app',installTitle:'Installer PMMC sur votre téléphone',
  iosSteps:'Sur iPhone / iPad (Safari) : touchez le bouton Partager, puis « Sur l\'écran d\'accueil », puis « Ajouter ».',
  androidSteps:'Sur Android (Chrome) : ouvrez le menu ⋮ puis « Installer l\'application » ou « Ajouter à l\'écran d\'accueil ».',
  appNote:'L\'app s\'ouvre en plein écran et garde les derniers résultats consultés hors ligne.',
  getApp:'L\'app PMMC',getAppText:'Ajoutez PMMC à votre écran d\'accueil sur iOS et Android, sans store et sans compte.',
  aboutTitle:'Qui sommes-nous',pillars:'Ce que nous voulons pour la communauté',inNumbers:'PMMC en chiffres',scene:'Équipes de la scène',
  staff:'Équipe PMMC',contactText:'Questions, inscriptions, partenariats : ouvrez un ticket sur Discord.',contactDiscord:'Discord PMMC',reportDiscord:'Signaler sur Discord',
  reportTitle:'Signaler un problème',reportText:'Triche, harcèlement, arnaque : ouvrez un ticket avec vos preuves.',
  copyTpl:'Copier le modèle de signalement',tplCopied:'Modèle copié : collez-le dans votre message',
  footNote:'PMMC est une organisation communautaire indépendante. PUBG MOBILE et les marques associées appartiennent à leurs propriétaires respectifs (KRAFTON, Inc., Tencent / Level Infinite, Lightspeed Studios). Le soutien d\'un éditeur ne s\'applique qu\'aux événements où il est indiqué.',
  noTrack:'Aucune pub, aucun traceur. Les données des comptes joueurs sont expliquées dans Confidentialité.',
  loadErr:'Impossible de charger les événements. Vérifiez votre connexion puis réessayez.',retry:'Réessayer',
  recurring:'Programme récurrent',winner:'Vainqueur',activeOne:'événement en cours',activeMany:'événements en cours',eventsLead:'Inscrivez votre squad, suivez les classements et ne ratez aucun drop.',followOn:'Infos & annonces sur',mvp:'MVP',perMap:'par map',updated:'Mis à jour le',offline:'Hors ligne : affichage des dernières données enregistrées.',captainPortal:'Espace joueur',liveResults:'Résultats live',archive:'Archive',howTitle:'Comment inscrire votre équipe',s1t:'1. Créez votre compte joueur',s1d:'Avec votre ID en jeu et un mot de passe.',s2t:'2. Le staff PMMC valide le compte',s2d:'Validation sur Discord.',s3t:'3. Enregistrez votre équipe une fois',s3d:'Nom, tag et 4 à 6 joueurs.',s4t:'4. Inscrivez-vous en un clic',s4d:'Check-in, puis la room s\'affiche.',
  boardKick:'Classement',boardSoon:'Les classements arrivent',boardSoonD:'Dès le premier match publié.',boardLive:'Classement en direct',liveChip:'En direct',fullStandings:'Classement complet',mapsCol:'Maps',manageTeam:'Gérer votre équipe',newsRooms:'Annonces et rooms',seasonSoon:'Nouvelle saison bientôt',seasonSoonD:'Dates annoncées sur Discord.',
  tpl:'SIGNALEMENT PMMC\nType : (triche / harcèlement / arnaque / usurpation / autre)\nÉvénement et map :\nIGN et UID concernés :\nDate et heure :\nCe qui s\'est passé :\nPreuves jointes : (captures, vidéo)',langName:'Français',playerTab:'Joueur'},
 en:{home:'Home',events:'Events',community:'Community',rules:'Rules',contact:'Contact',privacy:'Privacy',terms:'Terms',
  heroKick:'Competitive community · Casablanca',seeEvents:'See events',joinDiscord:'Join the Discord',
  next:'Don\'t miss',allEvents:'All events',latest:'Latest results',circuits:'Our circuits',followUs:'Follow PMMC',
  live:'Live',open:'Registration open',upcoming:'Upcoming',ongoing:'Weekly',finished:'Finished',all:'All',
  online:'Online',lan:'LAN',dates:'Dates',where:'Location',teams:'Teams',prize:'Prize pool',time:'Time',maps:'Maps',
  register:'Register',registerVia:'Register via',details:'View event',format:'Format & schedule',prizes:'Prizes',results:'Results',
  overall:'Overall standings',fraggers:'Top fraggers',map:'Map',team:'Team',player:'Player',total:'Total',place:'Place',kills:'Kills',wwcd:'WWCD',
  noResults:'Results will be published here after staff verification.',tbd:'Dates announced on Discord',
  supported:'Supported by',share:'Share',copied:'Link copied',back:'Back to events',gallery:'Official visuals',
  days:'d',hours:'h',mins:'min',secs:'s',startsIn:'Starts in',
  safeTitle:'Your safety first',safe1:'PMMC staff will never ask for your password, verification codes, UC or any payment.',
  safe2:'Registration is free unless officially announced on our channels.',safe3:'Room ID and password are for registered teams only: never share them.',
  safe4:'Unsure about an account or a message? Report it to staff.',report:'Report a problem',
  leaveTitle:'You are leaving the PMMC site',leaveText:'You are about to open an external link:',leaveGo:'Continue',cancel:'Cancel',
  minors:'Under 18? Prize and LAN events need written permission from a parent or guardian.',
  install:'Install app',installTitle:'Install PMMC on your phone',
  iosSteps:'On iPhone / iPad (Safari): tap Share, then "Add to Home Screen", then "Add".',
  androidSteps:'On Android (Chrome): open the ⋮ menu, then "Install app" or "Add to Home screen".',
  appNote:'The app opens full screen and keeps the last results you viewed available offline.',
  getApp:'The PMMC app',getAppText:'Add PMMC to your home screen on iOS and Android, no store and no account needed.',
  aboutTitle:'Who we are',pillars:'What we want for the community',inNumbers:'PMMC in numbers',scene:'Teams on the scene',
  staff:'PMMC team',contactText:'Questions, registrations, partnerships: open a ticket on Discord.',contactDiscord:'PMMC Discord',reportDiscord:'Report on Discord',
  reportTitle:'Report a problem',reportText:'Cheating, harassment, scams: open a ticket with your evidence.',
  copyTpl:'Copy the report template',tplCopied:'Template copied: paste it in your message',
  footNote:'PMMC is an independent community organization. PUBG MOBILE and related marks belong to their respective owners (KRAFTON, Inc., Tencent / Level Infinite, Lightspeed Studios). Publisher support applies only to events where it is stated.',
  noTrack:'No ads, no trackers. Player account data is explained in Privacy.',
  loadErr:'Could not load events. Check your connection and try again.',retry:'Retry',
  recurring:'Recurring program',winner:'Winner',activeOne:'event running now',activeMany:'events running now',eventsLead:'Register your squad, follow the standings and never miss a drop.',followOn:'Updates on',mvp:'MVP',perMap:'per map',updated:'Updated',offline:'Offline: showing the last saved data.',
  captainPortal:'Player space',liveResults:'Live results',archive:'Archive',howTitle:'How to register your team',s1t:'1. Create your player account',s1d:'With your in-game ID and a password.',s2t:'2. PMMC staff validate the account',s2d:'Checked on Discord.',s3t:'3. Save your team once',s3d:'Name, tag and 4 to 6 players.',s4t:'4. Join Trainings in one click',s4d:'Check in, then the room shows.',
  boardKick:'Standings',boardSoon:'Standings coming soon',boardSoonD:'From the first published match.',boardLive:'Live standings',liveChip:'Live',fullStandings:'Full standings',mapsCol:'Maps',manageTeam:'Manage your team',newsRooms:'News and rooms',seasonSoon:'New season coming soon',seasonSoonD:'Dates announced on Discord.',
  tpl:'PMMC REPORT\nType: (cheating / harassment / scam / impersonation / other)\nEvent and map:\nIGN and UID involved:\nDate and time:\nWhat happened:\nEvidence attached: (screenshots, video)',langName:'English',playerTab:'Player'},
 ar:{home:'الرئيسية',events:'الفعاليات',community:'المجتمع',rules:'القواعد',contact:'تواصل',privacy:'الخصوصية',terms:'الشروط',
  heroKick:'مجتمع تنافسي · الدار البيضاء',seeEvents:'عرض الفعاليات',joinDiscord:'انضم إلى ديسكورد',
  next:'لا تفوّت',allEvents:'كل الفعاليات',latest:'آخر النتائج',circuits:'بطولاتنا',followUs:'تابع PMMC',
  live:'مباشر',open:'التسجيل مفتوح',upcoming:'قريبًا',ongoing:'كل أسبوع',finished:'انتهى',all:'الكل',
  online:'عبر الإنترنت',lan:'حضوري (LAN)',dates:'التواريخ',where:'المكان',teams:'الفرق',prize:'مجموع الجوائز',time:'التوقيت',maps:'الخرائط',
  register:'سجّل',registerVia:'التسجيل عبر',details:'عرض الفعالية',format:'النظام والبرنامج',prizes:'الجوائز',results:'النتائج',
  overall:'الترتيب العام',fraggers:'أفضل القنّاصين',map:'الخريطة',team:'الفريق',player:'اللاعب',total:'المجموع',place:'المركز',kills:'القتلات',wwcd:'WWCD',
  noResults:'تُنشر النتائج هنا بعد تحقق الطاقم.',tbd:'تُعلن التواريخ على ديسكورد',
  supported:'بدعم من',share:'مشاركة',copied:'تم نسخ الرابط',back:'العودة إلى الفعاليات',gallery:'الصور الرسمية',
  days:'يوم',hours:'س',mins:'د',secs:'ث',startsIn:'يبدأ بعد',
  safeTitle:'سلامتك أولًا',safe1:'لن يطلب منك طاقم PMMC أبدًا كلمة المرور أو رموز التحقق أو UC أو أي دفع.',
  safe2:'التسجيل مجاني ما لم يُعلن خلاف ذلك رسميًا على قنواتنا.',safe3:'رقم الغرفة وكلمة مرورها للفرق المسجّلة فقط: لا تشاركها أبدًا.',
  safe4:'هل تشك في حساب أو رسالة؟ أبلغ الطاقم.',report:'الإبلاغ عن مشكلة',
  leaveTitle:'أنت تغادر موقع PMMC',leaveText:'ستفتح رابطًا خارجيًا:',leaveGo:'متابعة',cancel:'إلغاء',
  minors:'أقل من 18 سنة؟ الفعاليات ذات الجوائز أو الحضورية تتطلب موافقة كتابية من ولي الأمر.',
  install:'ثبّت التطبيق',installTitle:'ثبّت PMMC على هاتفك',
  iosSteps:'على iPhone / iPad (Safari): اضغط زر المشاركة، ثم «إضافة إلى الشاشة الرئيسية»، ثم «إضافة».',
  androidSteps:'على Android (Chrome): افتح القائمة ⋮ ثم «تثبيت التطبيق» أو «إضافة إلى الشاشة الرئيسية».',
  appNote:'يفتح التطبيق بملء الشاشة ويحفظ آخر النتائج التي شاهدتها دون اتصال.',
  getApp:'تطبيق PMMC',getAppText:'أضف PMMC إلى شاشتك الرئيسية على iOS وAndroid، دون متجر ودون حساب.',
  aboutTitle:'من نحن',pillars:'ما نريده للمجتمع',inNumbers:'PMMC بالأرقام',scene:'فرق الساحة',
  staff:'طاقم PMMC',contactText:'أسئلة، تسجيلات، شراكات: افتح تذكرة على ديسكورد.',contactDiscord:'ديسكورد PMMC',reportDiscord:'أبلغ على ديسكورد',
  reportTitle:'الإبلاغ عن مشكلة',reportText:'غش، تحرش، احتيال: افتح تذكرة مع أدلتك.',
  copyTpl:'نسخ نموذج البلاغ',tplCopied:'تم نسخ النموذج: الصقه في رسالتك',
  footNote:'PMMC منظمة مجتمعية مستقلة. PUBG MOBILE والعلامات المرتبطة بها ملك لأصحابها (KRAFTON, Inc. وTencent / Level Infinite وLightspeed Studios). دعم الناشر يخص فقط الفعاليات التي يُذكر فيها.',
  noTrack:'لا إعلانات ولا أدوات تتبع. معطيات حسابات اللاعبين مشروحة في صفحة الخصوصية.',
  loadErr:'تعذّر تحميل الفعاليات. تحقق من اتصالك ثم أعد المحاولة.',retry:'إعادة المحاولة',
  recurring:'برنامج متكرر',winner:'الفائز',activeOne:'فعالية جارية الآن',activeMany:'فعاليات جارية الآن',eventsLead:'سجّل فريقك، تابع الترتيب ولا تفوّت أي إنزال.',followOn:'الأخبار على',mvp:'أفضل لاعب',perMap:'لكل خريطة',updated:'آخر تحديث',offline:'دون اتصال: نعرض آخر البيانات المحفوظة.',
  captainPortal:'فضاء اللاعب',liveResults:'النتائج المباشرة',archive:'أرشيف',howTitle:'كيف تسجّل فريقك',s1t:'1. أنشئ حساب اللاعب',s1d:'برقم تعريفك في اللعبة وكلمة مرور.',s2t:'2. طاقم PMMC يُفعّل الحساب',s2d:'التحقق عبر ديسكورد.',s3t:'3. سجّل فريقك مرة واحدة',s3d:'الاسم، الوسم، ومن 4 إلى 6 لاعبين.',s4t:'4. سجّل بنقرة واحدة',s4d:'أكّد الحضور، ثم تظهر الغرفة.',
  boardKick:'الترتيب',boardSoon:'الترتيب قادم',boardSoonD:'ابتداءً من أول مباراة منشورة.',boardLive:'الترتيب المباشر',liveChip:'مباشر',fullStandings:'الترتيب الكامل',mapsCol:'الخرائط',manageTeam:'أدِر فريقك',newsRooms:'الأخبار والغرف',seasonSoon:'موسم جديد قريبًا',seasonSoonD:'تُعلن التواريخ على ديسكورد.',
  tpl:'بلاغ PMMC\nالنوع: (غش / تحرش / احتيال / انتحال / أخرى)\nالفعالية والخريطة:\nالـIGN والـUID المعنيّان:\nالتاريخ والساعة:\nما الذي حدث:\nالأدلة المرفقة: (صور شاشة، فيديو)',langName:'العربية',playerTab:'اللاعب'}
};

/* ---------- long-form pages (static, authored text) ---------- */
const DOCS = {
 rules:{
  fr:`<h1>Règlement communautaire</h1><p class="mut">Applicable à tous les événements PMMC (PMCI, PUBG MOBILE FLASH, Ladies Training, championnats). Le règlement spécifique d'un événement peut le compléter.</p>
  <nav class="toc"><a href="#r-elig">Éligibilité</a><a href="#r-fair">Fair-play</a><a href="#r-room">Room & lobby</a><a href="#r-score">Points</a><a href="#r-conduct">Comportement</a><a href="#r-minors">Mineurs</a><a href="#r-scam">Arnaques</a><a href="#r-sanc">Sanctions</a></nav>
  <h2 id="r-elig">1. Éligibilité</h2><ul><li>Chaque joueur utilise son propre compte PUBG Mobile et respecte les conditions d'utilisation du jeu. Le partage ou la location de compte est interdit.</li><li>Les IGN, UID et la composition déclarés lors de l'inscription doivent correspondre aux joueurs présents en lobby.</li><li>PUBG Mobile est classé PEGI 16. Les joueurs de moins de 18 ans doivent fournir l'accord écrit d'un parent ou tuteur pour tout événement avec prix ou en LAN.</li><li>Certaines compétitions (PMCI) exigent une majorité de joueurs marocains : la vérification d'identité se fait uniquement par le staff officiel, jamais en public.</li></ul>
  <h2 id="r-fair">2. Fair-play et anti-triche</h2><ul><li>Smartphones uniquement. Émulateurs, tablettes (sauf mention contraire), manettes et appareils de triche sont interdits.</li><li>Interdits : hacks, scripts, clients modifiés, macros, ESP, exploitation volontaire de bugs, déconnexions volontaires.</li><li>Interdits : teaming ou entente entre équipes, stream-sniping, ghosting, matchs arrangés, paris sur les matchs.</li>  <li>Le staff peut demander une capture d'écran ou un enregistrement de votre écran de jeu pour vérification.</li></ul>
  <h2 id="r-room">3. Room ID et lobby</h2><ul><li>Le Room ID et le mot de passe sont transmis uniquement aux équipes inscrites. Les partager entraîne la disqualification de l'équipe.</li><li>Rejoignez le lobby à l'heure annoncée, dans le slot attribué. Un slot vide au lancement peut être remplacé.</li></ul>
  <h2 id="r-score">4. Points et résultats</h2><p>Barème officiel : Top 1 = 10, Top 2 = 6, Top 3 = 5, Top 4 = 4, Top 5 = 3, Top 6 = 2, Top 7–8 = 1, Top 9 et plus = 0, plus 1 point par élimination.</p><p>Égalité : 1) total de points, 2) nombre de WWCD, 3) points de placement, 4) éliminations, 5) placement à la dernière map jouée.</p><ul><li>Les résultats sont publiés après vérification par le staff. Une contestation doit être envoyée par le capitaine dans les 30 minutes suivant la publication de la map, avec captures à l'appui.</li><li>La décision du staff après vérification est définitive.</li></ul>
  <h2 id="r-conduct">5. Comportement</h2><ul><li>Respect de tous : joueurs, casters, staff et public, en jeu, sur Discord, WhatsApp, en live et en LAN.</li><li>Interdits : insultes, harcèlement, menaces, propos haineux ou discriminatoires, contenu sexuel, spam.</li><li>Interdit : publier les informations personnelles de quelqu'un (numéro, adresse, photo, compte privé) sans son accord.</li><li>Interdit : se faire passer pour un membre du staff PMMC ou d'un éditeur.</li><li>Interdits : vente ou achat de comptes, de UC, de boosting ou de slots.</li></ul>
  <h2 id="r-minors">6. Protection des mineurs</h2><ul><li>Le staff communique avec les joueurs uniquement dans le cadre des événements et sur les canaux officiels.</li><li>Personne ne doit demander à un joueur des photos, des informations personnelles ou un rendez-vous privé. Tout comportement de ce type est signalé et exclu définitivement.</li><li>En LAN, les mineurs présentent l'autorisation parentale à l'accueil.</li></ul>
  <h2 id="r-scam">7. Arnaques</h2><ul><li>Le staff ne vous demandera jamais votre mot de passe, un code reçu par SMS ou e-mail, des UC ou un paiement.</li><li>Les prix sont versés uniquement par le staff officiel, au capitaine de l'équipe, après vérification des résultats.</li><li>Méfiez-vous des faux comptes, faux giveaways et liens raccourcis. Les liens officiels sont sur cette page.</li></ul>
  <h2 id="r-sanc">8. Sanctions</h2><p>Selon la gravité : avertissement, retrait de points, disqualification d'une map, disqualification de l'événement, exclusion temporaire ou définitive de la communauté. Les faits graves (menaces, mise en danger d'un mineur, fraude) sont signalés aux plateformes concernées et peuvent être signalés aux autorités.</p>
  <div class="note">Pour signaler un problème, allez sur la page <a href="#contact">Contact</a>.</div>`,
  en:`<h1>Community rules</h1><p class="mut">Apply to every PMMC event (PMCI, PUBG MOBILE FLASH, Ladies Training, championships). An event's own rulebook may add to them.</p>
  <nav class="toc"><a href="#r-elig">Eligibility</a><a href="#r-fair">Fair play</a><a href="#r-room">Room & lobby</a><a href="#r-score">Scoring</a><a href="#r-conduct">Conduct</a><a href="#r-minors">Minors</a><a href="#r-scam">Scams</a><a href="#r-sanc">Sanctions</a></nav>
  <h2 id="r-elig">1. Eligibility</h2><ul><li>Every player uses their own PUBG Mobile account and follows the game's terms of service. Sharing or renting accounts is not allowed.</li><li>The IGNs, UIDs and roster given at registration must match the players in the lobby.</li><li>PUBG Mobile is rated PEGI 16. Players under 18 need written permission from a parent or guardian for any prize or LAN event.</li><li>Some competitions (PMCI) require a majority of Moroccan players: identity checks are done only by official staff, never in public.</li></ul>
  <h2 id="r-fair">2. Fair play and anti-cheat</h2><ul><li>Smartphones only. Emulators, tablets (unless stated), controllers and cheating devices are banned.</li><li>Banned: hacks, scripts, modified clients, macros, ESP, deliberate bug abuse, deliberate disconnects.</li><li>Banned: teaming or collusion, stream sniping, ghosting, match fixing, betting on matches.</li><li>Staff may ask for a screenshot or a screen recording of your game for verification.</li></ul>
  <h2 id="r-room">3. Room ID and lobby</h2><ul><li>Room ID and password go only to registered teams. Sharing them disqualifies the team.</li><li>Join the lobby on time, in your assigned slot. An empty slot at start may be replaced.</li></ul>
  <h2 id="r-score">4. Scoring and results</h2><p>Official table: Top 1 = 10, Top 2 = 6, Top 3 = 5, Top 4 = 4, Top 5 = 3, Top 6 = 2, Top 7–8 = 1, Top 9 and below = 0, plus 1 point per kill.</p><p>Ties: 1) total points, 2) WWCD count, 3) placement points, 4) kills, 5) placement in the last map played.</p><ul><li>Results are published after staff verification. A dispute must be sent by the captain within 30 minutes of the map's results being published, with screenshots.</li><li>The staff decision after verification is final.</li></ul>
  <h2 id="r-conduct">5. Conduct</h2><ul><li>Respect everyone: players, casters, staff and audience, in game, on Discord, WhatsApp, on stream and at LAN.</li><li>Banned: insults, harassment, threats, hateful or discriminatory speech, sexual content, spam.</li><li>Banned: posting anyone's personal information (number, address, photo, private account) without consent.</li><li>Banned: impersonating PMMC staff or a publisher.</li><li>Banned: buying or selling accounts, UC, boosting or slots.</li></ul>
  <h2 id="r-minors">6. Protecting minors</h2><ul><li>Staff contact players only about events and only on official channels.</li><li>Nobody may ask a player for photos, personal information or a private meeting. Any such behaviour is reported and permanently banned.</li><li>At LAN events, minors show the parental permission at check-in.</li></ul>
  <h2 id="r-scam">7. Scams</h2><ul><li>Staff will never ask for your password, a code sent by SMS or email, UC or a payment.</li><li>Prizes are paid only by official staff, to the team captain, after results are verified.</li><li>Watch out for fake accounts, fake giveaways and shortened links. Official links are on this site.</li></ul>
  <h2 id="r-sanc">8. Sanctions</h2><p>Depending on severity: warning, point deduction, map disqualification, event disqualification, temporary or permanent ban from the community. Serious cases (threats, endangering a minor, fraud) are reported to the platforms involved and may be reported to the authorities.</p>
  <div class="note">To report a problem, go to the <a href="#contact">Contact</a> page.</div>`,
  ar:`<h1>قواعد المجتمع</h1><p class="mut">تطبق على كل فعاليات PMMC (PMCI وPUBG MOBILE FLASH وLadies Training والبطولات). يمكن أن يضيف نظام كل فعالية قواعد خاصة بها.</p>
  <nav class="toc"><a href="#r-elig">الأهلية</a><a href="#r-fair">اللعب النظيف</a><a href="#r-room">الغرفة واللوبي</a><a href="#r-score">احتساب النقاط</a><a href="#r-conduct">السلوك</a><a href="#r-minors">القاصرون</a><a href="#r-scam">الاحتيال</a><a href="#r-sanc">العقوبات</a></nav>
  <h2 id="r-elig">1. الأهلية</h2><ul><li>يستعمل كل لاعب حسابه الخاص في PUBG Mobile ويلتزم بشروط استخدام اللعبة. يُمنع تبادل الحسابات أو كراؤها.</li><li>يجب أن تطابق أسماء اللاعبين (IGN) وأرقامهم (UID) والتشكيلة المسجّلة اللاعبين الموجودين في اللوبي.</li><li>لعبة PUBG Mobile مصنفة PEGI 16. يحتاج اللاعبون دون 18 سنة إلى موافقة كتابية من ولي الأمر في أي فعالية بجوائز أو حضورية.</li><li>بعض المسابقات (PMCI) تشترط أغلبية من اللاعبين المغاربة: يتم التحقق من الهوية من طرف الطاقم الرسمي فقط، ولا يتم ذلك علنًا أبدًا.</li></ul>
  <h2 id="r-fair">2. اللعب النظيف ومكافحة الغش</h2><ul><li>الهواتف الذكية فقط. تُمنع المحاكيات والأجهزة اللوحية (ما لم يُذكر خلاف ذلك) ووحدات التحكم وأجهزة الغش.</li><li>يُمنع: الاختراقات والسكربتات والنسخ المعدّلة من اللعبة والماكرو وESP واستغلال الأخطاء عمدًا والانقطاع المتعمّد.</li><li>يُمنع: التحالف أو التواطؤ بين الفرق، ومشاهدة البث للتجسس، والتلاعب بنتائج المباريات، والمراهنة عليها.</li><li>يمكن للطاقم أن يطلب صورة شاشة أو تسجيلًا لشاشتك أثناء اللعب للتحقق.</li></ul>
  <h2 id="r-room">3. رقم الغرفة واللوبي</h2><ul><li>يُرسل رقم الغرفة وكلمة مرورها إلى الفرق المسجّلة فقط. مشاركتهما تؤدي إلى إقصاء الفريق.</li><li>ادخل اللوبي في الوقت المحدد وفي المكان المخصص لك. قد يُعوَّض المكان الفارغ عند البداية.</li></ul>
  <h2 id="r-score">4. احتساب النقاط والنتائج</h2><p>الجدول الرسمي: المركز 1 = 10، المركز 2 = 6، المركز 3 = 5، المركز 4 = 4، المركز 5 = 3، المركز 6 = 2، المركزان 7 و8 = 1، المركز 9 وما بعده = 0، مع نقطة واحدة عن كل قتلة.</p><p>عند التعادل: 1) مجموع النقاط، 2) عدد مرات WWCD، 3) نقاط المراكز، 4) القتلات، 5) المركز في آخر خريطة.</p><ul><li>تُنشر النتائج بعد تحقق الطاقم. يجب أن يرسل قائد الفريق أي اعتراض خلال 30 دقيقة من نشر نتائج الخريطة، مع صور الشاشة.</li><li>قرار الطاقم بعد التحقق نهائي.</li></ul>
  <h2 id="r-conduct">5. السلوك</h2><ul><li>احترم الجميع: اللاعبين والمعلّقين والطاقم والجمهور، داخل اللعبة وعلى ديسكورد وواتساب وفي البث وفي الفعاليات الحضورية.</li><li>يُمنع: السب والتحرش والتهديد وخطاب الكراهية أو التمييز والمحتوى الجنسي والرسائل المزعجة.</li><li>يُمنع: نشر المعلومات الشخصية لأي شخص (رقم، عنوان، صورة، حساب خاص) دون موافقته.</li><li>يُمنع: انتحال صفة طاقم PMMC أو أحد الناشرين.</li><li>يُمنع: بيع أو شراء الحسابات أو UC أو خدمات الرفع أو الأماكن.</li></ul>
  <h2 id="r-minors">6. حماية القاصرين</h2><ul><li>يتواصل الطاقم مع اللاعبين بخصوص الفعاليات فقط، وعبر القنوات الرسمية فقط.</li><li>لا يحق لأي شخص أن يطلب من لاعب صورًا أو معلومات شخصية أو لقاءً خاصًا. أي سلوك من هذا النوع يُبلَّغ عنه ويُمنع صاحبه نهائيًا.</li><li>في الفعاليات الحضورية، يقدّم القاصرون موافقة ولي الأمر عند تسجيل الحضور.</li></ul>
  <h2 id="r-scam">7. الاحتيال</h2><ul><li>لن يطلب منك الطاقم أبدًا كلمة المرور أو رمزًا وصلك عبر رسالة نصية أو بريد إلكتروني أو UC أو أي دفع.</li><li>تُسلَّم الجوائز من طرف الطاقم الرسمي فقط، إلى قائد الفريق، بعد التحقق من النتائج.</li><li>احذر الحسابات المزيفة والمسابقات الوهمية والروابط المختصرة. الروابط الرسمية موجودة على هذا الموقع.</li></ul>
  <h2 id="r-sanc">8. العقوبات</h2><p>حسب خطورة المخالفة: إنذار، خصم نقاط، إقصاء من خريطة، إقصاء من الفعالية، منع مؤقت أو نهائي من المجتمع. الحالات الخطيرة (التهديد، تعريض قاصر للخطر، الاحتيال) تُبلَّغ إلى المنصات المعنية وقد تُبلَّغ إلى السلطات.</p>
  <div class="note">للإبلاغ عن مشكلة، توجّه إلى صفحة <a href="#contact">تواصل</a>.</div>`},
 privacy:{
  fr:`<h1>Politique de confidentialité</h1><p class="mut">Conforme à la loi marocaine n° 09-08 sur la protection des données personnelles. Mise à jour le 31 décembre 2026.</p>
  <h2>Ce que nous collectons</h2><ul><li><b>Compte joueur :</b> ID en jeu, pseudo en jeu (IGN), pseudo Discord et mot de passe. Le mot de passe est stocké chiffré ; le staff ne peut jamais le voir.</li><li><b>Équipe :</b> nom, tag et, pour chaque joueur, IGN, ID en jeu, nationalité, appareil et niveau du compte, ainsi que si tous les joueurs sont majeurs ou si les mineurs ont l'accord d'un tuteur.</li><li><b>Événements :</b> inscriptions, heures de check-in et résultats des matchs.</li><li><b>Sécurité :</b> tentatives de connexion échouées (3 erreurs bloquent le compte 15 min) et journal des actions du staff.</li></ul>
  <h2>Pourquoi</h2><p>Pour organiser les événements, vérifier l'éligibilité (par exemple les règles de nationalité PMCI), empêcher le partage de comptes et la triche, et publier les résultats.</p>
  <h2>Ce qui est public</h2><p>Noms d'équipe, tags, IGN et statistiques de match. Nous ne publions jamais les ID en jeu, pseudos Discord, nationalités, appareils, mots de passe, numéros de téléphone ou photos. Vous pouvez demander que votre IGN soit masqué dans les résultats publiés.</p>
  <h2>Qui y a accès</h2><ul><li>Seul le staff PMMC, avec ses propres comptes staff, voit les données des comptes et des équipes.</li><li>Supabase héberge la base de données et gère la connexion. GitHub Pages héberge le site. jsDelivr fournit le code de connexion.</li><li>Quand le staff lit automatiquement les captures de fin de match, la capture (noms d'équipes et de joueurs) est envoyée à Google Gemini.</li></ul>
  <h2>Sur votre appareil</h2><p>Votre navigateur garde votre langue, votre session de connexion et, si vous installez l'app, une copie hors ligne. Aucun cookie publicitaire ou de mesure d'audience, aucun traceur.</p>
  <h2>Vos droits</h2><p>Vous pouvez à tout moment demander à voir, corriger ou supprimer vos données : <a href="https://discord.gg/Zm5GqVQNme" rel="noopener noreferrer" target="_blank">ouvrez un ticket sur Discord</a>. Vous pouvez aussi saisir la Commission nationale de contrôle de la protection des données à caractère personnel (CNDP) : <a href="https://www.cndp.ma" rel="noopener noreferrer" target="_blank">www.cndp.ma</a>.</p>`,
  en:`<h1>Privacy policy</h1><p class="mut">In line with Moroccan Law No. 09-08 on the protection of personal data. Updated 31 December 2026.</p>
  <h2>What we collect</h2><ul><li><b>Player account:</b> in-game ID, in-game name (IGN), Discord name and password. The password is stored encrypted; staff can never see it.</li><li><b>Team:</b> name, tag, and for each player IGN, in-game ID, nationality, device and account level, plus whether every player is an adult or minors have a guardian's OK.</li><li><b>Events:</b> registrations, check-in times and match results.</li><li><b>Security:</b> failed sign-in attempts (3 wrong tries lock the account for 15 min) and a log of staff actions.</li></ul>
  <h2>Why</h2><p>To run events, check eligibility (such as PMCI nationality rules), prevent account sharing and cheating, and publish results.</p>
  <h2>What is public</h2><p>Team names, tags, IGNs and match statistics. We never publish in-game IDs, Discord names, nationality, device, passwords, phone numbers or photos. You can ask for your IGN to be masked in published results.</p>
  <h2>Who handles it</h2><ul><li>Only PMMC staff, with their own staff accounts, can see account and team data.</li><li>Supabase stores the database and handles sign-in. GitHub Pages hosts the site. jsDelivr serves the sign-in code.</li><li>When staff read end-of-match screenshots automatically, the screenshot (team and player names) is sent to Google Gemini.</li></ul>
  <h2>On your device</h2><p>Your browser keeps your language, your sign-in session and, if you install the app, an offline copy. No ad or analytics cookies, no trackers.</p>
  <h2>Your rights</h2><p>You can ask to see, correct or delete your data at any time: <a href="https://discord.gg/Zm5GqVQNme" rel="noopener noreferrer" target="_blank">open a ticket on Discord</a>. You can also contact Morocco's data protection authority (CNDP): <a href="https://www.cndp.ma" rel="noopener noreferrer" target="_blank">www.cndp.ma</a>.</p>`,
  ar:`<h1>سياسة الخصوصية</h1><p class="mut">وفقًا للقانون المغربي رقم 09-08 المتعلق بحماية المعطيات ذات الطابع الشخصي. آخر تحديث: 31 دجنبر 2026.</p>
  <h2>ما نجمعه</h2><ul><li><b>حساب اللاعب:</b> رقمك في اللعبة، واسمك داخل اللعبة (IGN)، واسمك على ديسكورد، وكلمة المرور. تُخزَّن كلمة المرور مشفّرة، ولا يمكن للطاقم رؤيتها أبدًا.</li><li><b>الفريق:</b> الاسم والوسم، ولكل لاعب: الاسم داخل اللعبة، ورقمه في اللعبة، وجنسيته، وجهازه، ومستوى حسابه، وهل جميع اللاعبين راشدون أم أن القاصرين لديهم موافقة وليّ أمرهم.</li><li><b>الفعاليات:</b> التسجيلات وأوقات تأكيد الحضور ونتائج المباريات.</li><li><b>الأمان:</b> محاولات الدخول الفاشلة (3 أخطاء تقفل الحساب 15 دقيقة) وسجل لعمليات الطاقم.</li></ul>
  <h2>لماذا</h2><p>لتنظيم الفعاليات، والتحقق من الأهلية (مثل قواعد الجنسية في PMCI)، ومنع مشاركة الحسابات والغش، ونشر النتائج.</p>
  <h2>ما يُنشر للعموم</h2><p>أسماء الفرق ووسومها وأسماء اللاعبين داخل اللعبة وإحصاءات المباريات. لا ننشر أبدًا الأرقام داخل اللعبة أو أسماء ديسكورد أو الجنسية أو الجهاز أو كلمات المرور أو أرقام الهاتف أو الصور. يمكنك أن تطلب إخفاء اسمك داخل اللعبة من النتائج المنشورة.</p>
  <h2>من يطّلع عليها</h2><ul><li>طاقم PMMC وحده، بحساباته الخاصة، يرى معطيات الحسابات والفرق.</li><li>تحفظ Supabase قاعدة البيانات وتدير تسجيل الدخول. تستضيف GitHub Pages الموقع. يوفّر jsDelivr شيفرة تسجيل الدخول.</li><li>عندما يقرأ الطاقم صور نهاية المباراة آليًا، تُرسل الصورة (أسماء الفرق واللاعبين) إلى Google Gemini.</li></ul>
  <h2>على جهازك</h2><p>يحتفظ متصفحك بلغتك وجلسة دخولك، وبنسخة للاستخدام دون اتصال إذا ثبّتّ التطبيق. لا ملفات تعريف ارتباط للإعلانات أو قياس الزيارات، ولا أدوات تتبع.</p>
  <h2>حقوقك</h2><p>يمكنك في أي وقت أن تطلب الاطلاع على معطياتك أو تصحيحها أو حذفها: <a href="https://discord.gg/Zm5GqVQNme" rel="noopener noreferrer" target="_blank">افتح تذكرة على ديسكورد</a>. ويمكنك أيضًا اللجوء إلى اللجنة الوطنية لمراقبة حماية المعطيات ذات الطابع الشخصي (CNDP): <a href="https://www.cndp.ma" rel="noopener noreferrer" target="_blank">www.cndp.ma</a>.</p>`},
 terms:{
  fr:`<h1>Conditions d'utilisation</h1><h2>Objet</h2><p>Ce site présente la communauté PUBG MOBILE MOROCCO (PMMC), ses événements et leurs résultats. Son accès est gratuit.</p>
  <h2>Organisation indépendante</h2><p>PMMC est une organisation communautaire indépendante. PUBG MOBILE et les marques associées appartiennent à leurs propriétaires respectifs (KRAFTON, Inc., Tencent / Level Infinite, Lightspeed Studios). La mention d'un soutien d'éditeur ne vaut que pour l'événement où elle figure. Les visuels officiels restent la propriété de leurs auteurs.</p>
  <h2>Informations</h2><p>Nous publions les dates, formats et résultats avec soin, mais ils peuvent évoluer. Les annonces du staff sur les canaux officiels font foi. Les résultats deviennent définitifs après vérification.</p>
  <h2>Usage interdit</h2><p>Il est interdit d'utiliser ce site ou ses contenus pour harceler, usurper l'identité de PMMC ou de son staff, diffuser de faux liens d'inscription ou tromper des joueurs.</p>
  <h2>Liens externes</h2><p>Les liens vers Discord, WhatsApp et les réseaux sociaux mènent vers des services tiers qui ont leurs propres conditions.</p>
  <h2>Droit applicable</h2><p>Ces conditions sont régies par le droit marocain. Elles peuvent être mises à jour ; la date de mise à jour figure ci-dessous.</p>`,
  en:`<h1>Terms of use</h1><h2>Purpose</h2><p>This site presents the PUBG MOBILE MOROCCO (PMMC) community, its events and their results. Access is free.</p>
  <h2>Independent organization</h2><p>PMMC is an independent community organization. PUBG MOBILE and related marks belong to their respective owners (KRAFTON, Inc., Tencent / Level Infinite, Lightspeed Studios). Any mention of publisher support applies only to the event where it appears. Official visuals remain the property of their authors.</p>
  <h2>Information</h2><p>We publish dates, formats and results carefully, but they can change. Staff announcements on official channels prevail. Results become final after verification.</p>
  <h2>Prohibited use</h2><p>You may not use this site or its content to harass, impersonate PMMC or its staff, spread fake registration links or deceive players.</p>
  <h2>External links</h2><p>Links to Discord, WhatsApp and social networks lead to third-party services with their own terms.</p>
  <h2>Governing law</h2><p>These terms are governed by Moroccan law. They may be updated; the update date is shown below.</p>`,
  ar:`<h1>شروط الاستخدام</h1><h2>الغرض</h2><p>يعرّف هذا الموقع بمجتمع PUBG MOBILE MOROCCO (PMMC) وفعالياته ونتائجها. الولوج إليه مجاني.</p>
  <h2>منظمة مستقلة</h2><p>PMMC منظمة مجتمعية مستقلة. PUBG MOBILE والعلامات المرتبطة بها ملك لأصحابها (KRAFTON, Inc. وTencent / Level Infinite وLightspeed Studios). أي إشارة إلى دعم ناشر تخص فقط الفعالية التي تظهر فيها. تبقى الصور الرسمية ملكًا لأصحابها.</p>
  <h2>المعلومات</h2><p>ننشر التواريخ والأنظمة والنتائج بعناية، لكنها قد تتغير. إعلانات الطاقم على القنوات الرسمية هي المرجع. تصبح النتائج نهائية بعد التحقق.</p>
  <h2>الاستخدام الممنوع</h2><p>يُمنع استخدام هذا الموقع أو محتواه للتحرش، أو لانتحال صفة PMMC أو طاقمها، أو لنشر روابط تسجيل مزيفة، أو لخداع اللاعبين.</p>
  <h2>الروابط الخارجية</h2><p>تقود الروابط إلى ديسكورد وواتساب ومواقع التواصل الاجتماعي إلى خدمات خارجية لها شروطها الخاصة.</p>
  <h2>القانون المطبق</h2><p>تخضع هذه الشروط للقانون المغربي. قد يتم تحديثها، ويظهر تاريخ التحديث أدناه.</p>`}
};

/* ---------- state ---------- */
const LANGS = ['en','fr','ar'];
let lang = LANGS.includes(store.get('pmmc-lang')) ? store.get('pmmc-lang') : 'en';
let SITE = null, EVENTS = [], liveLatest = null, loadFailed = false, tick = null, deferredInstall = null, evFilter = 'all', circFilter = 'all', resTab = 'overall';
const t = k => (T[lang] && T[lang][k]) || T.en[k] || T.fr[k] || k;
const tr = v => v && typeof v === 'object' ? (v[lang] || v.en || v.fr || '') : (v || '');
const todayMA = () => new Intl.DateTimeFormat('en-CA', {timeZone:TZ, year:'numeric', month:'2-digit', day:'2-digit'}).format(new Date());
const dLoc = () => lang === 'fr' ? 'fr-MA' : lang === 'ar' ? 'ar-MA' : 'en-GB';
const ARW = () => lang === 'ar' ? '←' : '→';
const fmtDay = iso => { try { return new Intl.DateTimeFormat(dLoc(), {day:'numeric', month:'short', timeZone:'UTC'}).format(new Date(iso + 'T12:00:00Z')); } catch(e){ return iso; } };
const fmtDate = iso => { try { return new Intl.DateTimeFormat(dLoc(), {day:'numeric', month:'long', year:'numeric', timeZone:'UTC'}).format(new Date(iso + 'T12:00:00Z')); } catch(e){ return iso; } };
const range = e => e.when ? tr(e.when) : e.start ? (e.end && e.end !== e.start ? fmtDay(e.start) + ' – ' + fmtDate(e.end) : fmtDate(e.start)) : (e.recurring ? t('recurring') : t('tbd'));
function status(e){
  if (e.status && e.status !== 'auto') return e.status;
  const d = todayMA();
  if (e.regStart && e.regEnd && d >= e.regStart && d <= e.regEnd) return 'open';
  if (e.start && d < e.start) return 'upcoming';
  if (e.start && e.end && d >= e.start && d <= e.end) return 'live';
  if (e.end && d > e.end) return 'finished';
  return 'upcoming';
}
function tzOff(iso){ try { const p = new Intl.DateTimeFormat('en-US', {timeZone:TZ, timeZoneName:'shortOffset'}).formatToParts(new Date(iso + 'T12:00:00Z')).find(x => x.type === 'timeZoneName').value; const m = p.match(/GMT([+-])(\d+)(?::(\d+))?/); return m ? m[1] + String(m[2]).padStart(2, '0') + ':' + (m[3] || '00') : '+00:00'; } catch(e){ return '+00:00'; } }
const ORDER = {live:0, open:1, upcoming:2, ongoing:3, finished:4};
const sorted = list => list.slice().sort((a, b) => { const sa = status(a), sb = status(b); if (sa !== sb) return ORDER[sa] - ORDER[sb]; if (sa === 'finished') return (b.end || '').localeCompare(a.end || ''); if (!!a.recurring !== !!b.recurring) return a.recurring ? 1 : -1; return (a.start || '9').localeCompare(b.start || '9'); });
const chip = e => { const s = status(e); return `<span class="chip st-${s}">${esc(t(s))}</span>`; };
const circ = c => `<span class="circ ${esc(c)}">${esc(c === 'LADIES' ? 'LADIES' : c)}</span>`;
const ext = url => /^https:\/\//.test(url || '') ? url : '';
function toast(m){ const el = $('#toast'); el.textContent = m; el.classList.add('on'); clearTimeout(toast.h); toast.h = setTimeout(() => el.classList.remove('on'), 2400); }

/* ---------- shell ---------- */
const NAV = [['home','home',I.home],['events','events',I.cal],['community','community',I.people],['rules','rules',I.shield]];
function shell(route){
  document.documentElement.lang = lang;
  document.documentElement.dir = lang === 'ar' ? 'rtl' : 'ltr';
  const ls = $('#langBtn'); if (ls && ls.value !== lang) ls.value = lang;
  const top = route === 'event' ? 'events' : route;
  const s = SITE;
  const platLinks = `<a href="results.html">${esc(t('results'))}</a><a href="captain.html">${esc(t('captainPortal'))}</a>`;
  $('#nav').innerHTML = [['home','home'],['events','events']].map(([h, k]) => `<a href="#${h}" class="${top === h ? 'on' : ''}">${esc(t(k))}</a>`).join('') + platLinks + [['community','community'],['rules','rules'],['contact','contact']].map(([h, k]) => `<a href="#${h}" class="${top === h ? 'on' : ''}">${esc(t(k))}</a>`).join('');
  $('#tabbar').innerHTML = `<a href="#home" class="${top === 'home' ? 'on' : ''}">${I.home}<span>${esc(t('home'))}</span></a><a href="#events" class="${top === 'events' ? 'on' : ''}">${I.cal}<span>${esc(t('events'))}</span></a><a href="results.html">${I.shield}<span>${esc(t('results'))}</span></a><a href="captain.html">${I.people}<span>${t('playerTab')}</span></a>`;
  $('#foot').innerHTML = `<nav><a href="#events">${t('events')}</a>${platLinks}<a href="#community">${t('community')}</a><a href="#rules">${t('rules')}</a><a href="#contact">${t('contact')}</a><a href="#privacy">${t('privacy')}</a><a href="#terms">${t('terms')}</a></nav>
   <div>${esc(t('noTrack'))}</div><div class="small">${esc(t('footNote'))}</div><div class="small">© ${new Date().getFullYear()} ${esc(s ? s.name : 'PUBG MOBILE MOROCCO')} · ${esc(s ? s.city : 'Casablanca')}</div>`;
  updateInstall();
}

/* ---------- views ---------- */
const CC = {PMCI:'#f2a900', FLASH:'#38b6ff', LADIES:'#ff6fb5', PMMC:'#33d6e4', TRAINING:'#3ddc84'};
const cc = c => CC[c] || '#f2a900';
const CNAME = {PMCI:'PMCI', FLASH:'FLASH', LADIES:'LADIES', PMMC:'PMMC', TRAINING:'TRAINING'};
const art = c => `<div class="art" style="--cc:${cc(c)}"><span>${esc(CNAME[c] || c)}</span></div>`;
function zoneSVG(){
  let r = 7, houses = '';
  const rnd = () => (r = r * 16807 % 2147483647) / 2147483647;
  [[1010,330],[1180,520],[420,330],[1340,250],[760,620]].forEach(([cx, cy]) => { for (let i = 0; i < 9; i++){ const x = cx + (rnd() - .5) * 90, y = cy + (rnd() - .5) * 60, w = 8 + rnd() * 12; houses += `<rect x="${x.toFixed(0)}" y="${y.toFixed(0)}" width="${w.toFixed(0)}" height="${(w * .8).toFixed(0)}" fill="rgba(255,255,255,.16)"/>`; } });
  const zr = 'values="760;300;300;760" keyTimes="0;.72;.94;1" dur="18s" repeatCount="indefinite"';
  return `<svg viewBox="0 0 1600 900" preserveAspectRatio="xMidYMid slice" aria-hidden="true" focusable="false">
  <defs><pattern id="zg" width="80" height="80" patternUnits="userSpaceOnUse"><path d="M80 0H0V80" fill="none" stroke="rgba(255,255,255,.055)"/></pattern>
  <radialGradient id="zl" cx="66%" cy="46%" r="75%"><stop offset="0" stop-color="#1f3b40"/><stop offset=".55" stop-color="#142328"/><stop offset="1" stop-color="#0b0d10"/></radialGradient>
  <mask id="zm"><rect width="1600" height="900" fill="#fff"/><circle cx="1080" cy="430" r="760" fill="#000"><animate attributeName="r" ${zr}/></circle></mask></defs>
  <rect width="1600" height="900" fill="url(#zl)"/>
  <path d="M820 220C960 140 1220 150 1330 260C1440 370 1380 560 1240 620C1090 690 900 640 820 520C760 430 740 290 820 220Z" fill="rgba(110,170,120,.12)"/>
  <path d="M300 260C380 200 500 230 520 310C540 390 440 440 360 410C280 380 240 320 300 260Z" fill="rgba(110,170,120,.09)"/>
  <path d="M0 640C220 580 380 660 560 620C760 576 900 660 1080 630C1280 596 1420 660 1600 620V900H0Z" fill="rgba(255,255,255,.03)"/>
  <path d="M0 420C200 380 320 470 520 450C700 432 760 330 900 300C1040 270 1120 180 1250 120" fill="none" stroke="rgba(51,214,228,.22)" stroke-width="12" stroke-linecap="round"/>
  <path d="M200 900L520 300L1500 120M600 900C700 700 900 640 1300 820M1080 430L1600 470" fill="none" stroke="rgba(242,169,0,.16)" stroke-width="3"/>
  ${houses}
  <rect width="1600" height="900" fill="url(#zg)"/>
  <rect width="1600" height="900" fill="rgba(40,120,255,.24)" mask="url(#zm)"/>
  <circle cx="1080" cy="430" r="760" fill="none" stroke="#5aa9ff" stroke-width="5" opacity=".95"><animate attributeName="r" ${zr}/></circle>
  <circle cx="1080" cy="430" r="285" fill="none" stroke="#fff" stroke-width="3" stroke-dasharray="14 10" opacity=".9"/>
  <path id="zfp" d="M-120 860L1720 40" fill="none" stroke="rgba(255,255,255,.35)" stroke-width="2" stroke-dasharray="6 12"/>
  </svg>`;
}
function tickerHTML(list){
  const items = [];
  list.filter(e => ['live','open','ongoing'].includes(status(e))).forEach(e => items.push(`<a href="#event/${encodeURIComponent(e.id)}">${esc(e.title)} · ${esc(t(status(e)))}</a>`));
  const last = list.filter(e => e.results && status(e) === 'finished')[0];
  if (last){ const st = computeStandings(played(last.results)); if (st[0]) items.push(`<a href="#event/${encodeURIComponent(last.id)}">${esc(last.title)} · ${t('winner')} ${esc(st[0].name)} · ${st[0].total} pts</a>`);
    const pl = playerTable(last.results)[0]; if (pl && pl.total) items.push(`<span class="x">${t('mvp')} ${esc(pl.ign)} · ${pl.total} kills</span>`); }
  items.push(`<span class="x">${esc(t('safe1'))}</span>`);
  if (discordURL()) items.push(`<a href="${esc(discordURL())}" target="_blank" rel="noopener noreferrer" data-leave>${t('joinDiscord')}</a>`);
  const row = items.map(x => `<span>${x}</span>`).join('');
  return `<div class="ticker" role="marquee" aria-label="PMMC"><div class="tk">${row}<span aria-hidden="true" style="display:contents">${row}</span></div></div>`;
}
function liven(){
  /* count-up stats, card tilt, and pause SVG animation for reduced motion */
  const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
  document.querySelectorAll('.zone svg').forEach(s => { if (still && s.pauseAnimations) s.pauseAnimations(); });
  if (still) return;
  const nums = [...document.querySelectorAll('[data-count]')];
  const run = el => { const raw = el.dataset.count, m = raw.match(/^([\d.,]+)(.*)$/); if (!m) return; const target = parseFloat(m[1].replace(/,/g, '')), dec = (m[1].split('.')[1] || '').length, comma = m[1].includes(','), t0 = performance.now();
    const step = now => { const k = Math.min(1, (now - t0) / 1400), v = target * (1 - Math.pow(1 - k, 3)); let s = v.toFixed(dec); if (comma) s = Number(s).toLocaleString('en-US'); el.textContent = s + m[2]; if (k < 1) requestAnimationFrame(step); }; requestAnimationFrame(step); };
  if ('IntersectionObserver' in window){ const io = new IntersectionObserver(es => es.forEach(x => { if (x.isIntersecting){ run(x.target); io.unobserve(x.target); } }), {threshold:.4}); nums.forEach(n => io.observe(n)); }
}
function evCard(e){
  const img = e.image ? `<img class="cover" src="${esc(e.image)}" alt="" loading="lazy">` : art(e.circuit);
  const facts = [e.mode === 'lan' ? t('lan') : t('online'), e.teams ? e.teams + ' ' + t('teams').toLowerCase() : '', e.time ? e.time : ''].filter(Boolean).join(' · ');
  return `<a class="ev" style="--cc:${cc(e.circuit)}" href="#event/${encodeURIComponent(e.id)}"><div class="im">${img}<div class="ov">${circ(e.circuit)}${chip(e)}</div></div><div class="bd"><h3>${esc(e.title)}</h3><div class="when">${esc(range(e))}${facts ? ' · ' + esc(facts) : ''}</div><span class="go">${t('details')} ${ARW()}</span></div></a>`;
}
function countdown(e){
  if (!e.start || status(e) !== 'upcoming' && status(e) !== 'open') return '';
  return `<div class="small mut" style="margin-top:8px">${t('startsIn')}</div><div class="count" data-cd="${esc(e.start)}T${esc(e.time || '00:00')}:00${tzOff(e.start)}"></div>`;
}
function runCountdowns(){
  clearInterval(tick);
  const els = [...document.querySelectorAll('[data-cd]')]; if (!els.length) return;
  const draw = () => els.forEach(el => { let ms = Date.parse(el.dataset.cd) - Date.now(); if (isNaN(ms)) return; if (ms < 0) ms = 0;
    const d = Math.floor(ms / 864e5), h = Math.floor(ms / 36e5) % 24, m = Math.floor(ms / 6e4) % 60, s = Math.floor(ms / 1e3) % 60;
    el.innerHTML = [[d, t('days')], [h, t('hours')], [m, t('mins')], [s, t('secs')]].map(([v, l]) => `<div><b>${v}</b><small>${l}</small></div>`).join(''); });
  draw(); tick = setInterval(draw, 1000);
}
const discordURL = () => { const d = (SITE.socials || []).find(s => s.id === 'discord'); return d && ext(d.url) ? d.url : ''; };
function socialsHTML(){
  const list = (SITE.socials || []).filter(s => ext(s.url));
  return `<div class="socials">${list.map(s => `<a class="soc" href="${esc(s.url)}" target="_blank" rel="noopener noreferrer" data-leave>${brandLogo(s.id) || SOC_ICON[s.id] || I.link}<span>${esc(s.label)}</span></a>`).join('')}</div>`;
}
function safetyHTML(big){
  const body = `<div class="safety">${I.alert}<div><h3>${t('safeTitle')}</h3><ul><li>${t('safe1')}</li><li>${t('safe2')}</li><li>${t('safe3')}</li><li>${t('safe4')} <a href="#contact">${t('report')}</a></li></ul></div></div>`;
  return body;
}
/* Casablanca night: Hassan II minaret (with its laser), Atlantic waves, stars. Inline SVG so CSS can animate it. */
function sceneSVG(){
  let r = 7; const rnd = () => (r = r * 16807 % 2147483647) / 2147483647;
  const stars = Array.from({length: 70}, (_, i) => `<circle class="st s${i % 5}" cx="${(rnd() * 1200).toFixed(0)}" cy="${(rnd() * 430).toFixed(0)}" r="${(0.6 + rnd() * 1.3).toFixed(1)}"/>`).join('');
  // minaret: shaft 1:6, upper arcade band, lantern with dome and three golden balls (jamour)
  const X = 860, W = 92, T = 170, B = 560, L = 34;
  const arc = (x, y, w, h) => `M${x},${y + h}V${y + w / 2}A${w / 2},${w / 2} 0 0 1 ${x + w},${y + w / 2}V${y + h}Z`;
  const panel = (y, h) => { let p = ''; for (let i = 0; i < 3; i++) p += `<path d="${arc(X + 10 + i * 25, y, 22, h)}"/>`; return p; };
  const merlons = Array.from({length: 7}, (_, i) => `<path d="M${X - 4 + i * 14.3},${T - 8}h8v-7l-4,-4l-4,4z"/>`).join('');
  const roofs = [[330, 150], [520, 130], [690, 120], [1000, 170]].map(([x, w]) => `<path d="M${x},500l18,-22h${w - 36}l18,22z"/>`).join('');
  const arcade = Array.from({length: 40}, (_, i) => 300 + i * 22.5).filter(x => x < X - 20 || x > X + W + 10).map(x => `<path d="${arc(x, 522, 12, 26)}"/>`).join('');
  return `<svg class="scene-svg" viewBox="0 0 1200 600" preserveAspectRatio="xMaxYMax slice" aria-hidden="true" focusable="false">
  <defs>
   <linearGradient id="skyG" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#041009"/><stop offset=".55" stop-color="#0a2a1e"/><stop offset="1" stop-color="#16422f"/></linearGradient>
   <linearGradient id="beamG" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#5dff9b" stop-opacity=".55"/><stop offset=".6" stop-color="#5dff9b" stop-opacity=".12"/><stop offset="1" stop-color="#5dff9b" stop-opacity="0"/></linearGradient>
   <pattern id="zlP" width="24" height="24" patternUnits="userSpaceOnUse"><image href="assets/img/zellige.svg" width="24" height="24"/></pattern><radialGradient id="glowG"><stop offset="0" stop-color="#f2cc66" stop-opacity=".55"/><stop offset="1" stop-color="#f2cc66" stop-opacity="0"/></radialGradient>
  </defs>
  <rect width="1200" height="600" fill="url(#skyG)"/>
  <g class="stars" fill="#f5efe3">${stars}</g>
  <path class="moon" d="M640,70a34,34 0 1 0 30,52a28,28 0 1 1 -30,-52z" fill="#f2cc66"/>
  <g class="beam" style="transform-origin:${X + W / 2}px ${T - 96}px"><path d="M${X + W / 2},${T - 96}L1500,-80L1500,6Z" fill="url(#beamG)"/><path d="M${X + W / 2},${T - 96}L1500,-37" stroke="#9dffc2" stroke-width="1.4" stroke-opacity=".8"/></g>
  <circle class="halo" cx="${X + W / 2}" cy="${T - 52}" r="54" fill="url(#glowG)"/>
  <g class="minaret">
   <g fill="#0a1f17">
    <rect x="${X}" y="${T}" width="${W}" height="${B - T}"/>
    <rect x="${X - 6}" y="${T - 10}" width="${W + 12}" height="12"/>${merlons}
    <rect x="${X + (W - L) / 2}" y="${T - 78}" width="${L}" height="68"/>
    <rect x="${X + (W - L) / 2 - 4}" y="${T - 84}" width="${L + 8}" height="8"/>
    <path d="M${X + W / 2 - 15},${T - 84}a15,15 0 0 1 30,0z"/>
    <rect x="${X + W / 2 - 1.2}" y="${T - 150}" width="2.4" height="52"/>
    <path d="M300,500H1200V560H260Z"/>
   </g>
   <g fill="#1d5a44">${roofs}</g>
   <g fill="#06130e" opacity=".9">${arcade}</g>
   <rect x="${X + 6}" y="${T + 24}" width="${W - 12}" height="${B - T - 200}" fill="url(#zlP)" opacity=".22"/>
   <g fill="#e3b23c"><circle cx="${X + W / 2}" cy="${T - 104}" r="6"/><circle cx="${X + W / 2}" cy="${T - 120}" r="5"/><circle cx="${X + W / 2}" cy="${T - 134}" r="4"/></g>
   <g class="tile" fill="#1f7a68" opacity=".85"><rect x="${X}" y="${T + 6}" width="${W}" height="14"/><rect x="${X}" y="${T + 120}" width="${W}" height="8"/><rect x="${X}" y="${B - 160}" width="${W}" height="6"/></g>
   <g fill="none" stroke="#e3b23c" stroke-width="1.2" opacity=".7">${panel(T + 30, 82)}${panel(T + 140, 150)}<rect x="${X + 4}" y="${T + 4}" width="${W - 8}" height="${B - T - 8}"/></g>
   <g class="lamp" fill="#f2cc66"><path d="${arc(X + W / 2 - 11, T - 70, 9, 34)}"/><path d="${arc(X + W / 2 + 2, T - 70, 9, 34)}"/><rect x="${X + 10}" y="${T + 54}" width="5" height="9" rx="2"/><rect x="${X + W - 15}" y="${T + 210}" width="5" height="9" rx="2"/></g>
  </g>
  <g class="sea"><path class="w1" d="M-600,560q50,-10 100,0t100,0t100,0t100,0t100,0t100,0t100,0t100,0t100,0t100,0t100,0t100,0t100,0t100,0t100,0t100,0t100,0t100,0t100,0V600H-600Z" fill="#0b2d24"/><path class="w2" d="M-600,572q60,-9 120,0t120,0t120,0t120,0t120,0t120,0t120,0t120,0t120,0t120,0t120,0t120,0t120,0t120,0t120,0V600H-600Z" fill="#082219"/></g>
 </svg>`;
}
/* ---------- team logos (assets/team-logos/index.json: logos {key:{n,t}}, alias {normalised name or tag: key}) ---------- */
let LOGOS = null, ALIAS = {}, STRIPPED = {};
const lnorm = v => String(v || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[’'`]/g, '').replace(/[^a-z0-9]+/g, '');
const lstrip = n => n.replace(/(esports?|esp|sports?|team|gaming|clan|squad|girls|ladies)+$/g, '').replace(/^team/, '');
function setLogos(d){
  LOGOS = (d && d.logos) || {}; ALIAS = (d && d.alias) || {}; STRIPPED = {};
  Object.keys(LOGOS).sort().forEach(k => { const sn = lstrip(lnorm(LOGOS[k].n)); if (sn.length > 1 && !STRIPPED[sn]) STRIPPED[sn] = k; });
  Object.keys(ALIAS).forEach(a => { const sn = lstrip(a); if (sn.length > 2 && !STRIPPED[sn]) STRIPPED[sn] = ALIAS[a]; });
}
function logoKey(name, tag, saved){
  if (!LOGOS) return '';
  if (saved && LOGOS[saved]) return saved;
  const n = lnorm(name), sn = lstrip(n), tg = lnorm(tag);
  let k = ALIAS[n] || (sn.length > 1 && (ALIAS[sn] || STRIPPED[sn])) || '';
  if (!k && tg.length >= 2) k = ALIAS[tg] || '';
  return LOGOS[k] ? k : '';
}
function logoHTML(r){
  const k = logoKey(r.name, r.tag, r.logo);
  const ini = esc((String(r.tag || r.name || '?').replace(/[^\p{L}\p{N}]/gu, '') || '?').slice(0, 3).toUpperCase());
  return k ? `<span class="lg"><img src="assets/team-logos/${esc(k)}.webp" alt="" width="36" height="36" loading="lazy" decoding="async"></span>` : `<span class="lg none" aria-hidden="true">${ini}</span>`;
}

/* ---------- home: results board first ---------- */
function boardData(){
  if (liveLatest && liveLatest.rows && liveLatest.rows.length){
    const g = liveLatest.rows[0].group_name || '';
    const rows = liveLatest.rows.filter(r => (r.group_name || '') === g).slice(0, 10).map((r, i) => ({rank:i + 1, name:r.team_name, tag:r.team_tag, mp:+r.matches_played || 0, wwcd:+r.wwcd || 0, place:+r.placement_pts || 0, kills:+r.kills || 0, total:+r.total_pts || 0, logo:r.logo_key}));
    const q = `event=${encodeURIComponent(liveLatest.event.id)}${liveLatest.stage && liveLatest.stage.id ? '&stage=' + encodeURIComponent(liveLatest.stage.id) : ''}`;
    return {live:true, title:liveLatest.event.name, sub:[liveLatest.stage && liveLatest.stage.name, g].filter(Boolean).join(' · '), maps:Math.max(0, ...rows.map(r => r.mp)), rows, href:'results.html?' + q};
  }
  const list = sorted(EVENTS);
  const last = list.filter(e => e.results && status(e) === 'finished').sort((a, b) => (b.end || '').localeCompare(a.end || ''))[0];
  if (!last) return null;
  const rows = computeStandings(played(last.results)).filter(r => r.mp > 0).slice(0, 10);
  if (!rows.length) return null;
  return {live:false, title:last.title, sub:range(last), maps:playedCount(last.results), rows, href:'#event/' + encodeURIComponent(last.id)};
}
function boardHTML(b){
  if (!b) return `<div class="board blank"><div class="board-h"><div><div class="eyebrow">${t('boardKick')}</div><h1>${t('boardSoon')}</h1></div></div>
    <p class="mut" style="margin:0">${t('boardSoonD')}</p>
    <div class="board-f"><a class="btn sm" href="results.html">${esc(t('liveResults'))} ${ARW()}</a></div></div>`;
  const head = `<tr><th class="rk">#</th><th>${t('team')}</th><th class="num hide-s">${t('mapsCol')}</th><th class="num">${t('wwcd')}</th><th class="num hide-s">${t('place')}</th><th class="num">${t('kills')}</th><th class="num">${t('total')}</th></tr>`;
  const top = b.rows[0] ? b.rows[0].total || 1 : 1;
  const body = b.rows.map(r => `<tr class="${r.rank <= 3 ? 'p' + r.rank : ''}"><td class="rk"><span>${r.rank}</span></td><td><div class="tm">${logoHTML(r)}<span class="tx"><b>${esc(r.name)}</b>${r.tag ? `<small>${esc(r.tag)}</small>` : ''}</span></div></td><td class="num hide-s">${r.mp}</td><td class="num">${r.wwcd}</td><td class="num hide-s">${r.place}</td><td class="num">${r.kills}</td><td class="num tot"><b>${r.total}</b><i style="--w:${Math.max(6, Math.round(r.total / top * 100))}%"></i></td></tr>`).join('');
  const chipHTML = b.live ? `<span class="chip st-live">${t('liveChip')}</span>` : `<span class="chip st-finished">${esc(t('archive'))}</span>`;
  const meta = [b.sub, b.maps ? b.maps + ' ' + (b.maps > 1 ? 'maps' : 'map') : ''].filter(Boolean).join(' · ');
  return `<div class="board"><div class="board-h"><div><div class="eyebrow">${b.live ? t('boardLive') : esc(t('latest'))}</div><h1>${esc(b.title)}</h1><p class="meta">${chipHTML}<span>${esc(meta)}</span></p></div></div>
    <div class="board-t"><table class="lb"><thead>${head}</thead><tbody>${body}</tbody></table></div>
    <div class="board-f"><a class="btn sm cta" href="${esc(b.href)}">${t('fullStandings')} ${ARW()}</a><a class="btn sm" href="results.html">${esc(t('liveResults'))}</a></div></div>`;
}
function nextHTML(feat){
  if (!feat) return '';
  const reg = ['open','live','ongoing','upcoming'].includes(status(feat));
  const facts = [range(feat), feat.mode === 'lan' ? t('lan') : t('online'), feat.time || ''].filter(Boolean).join(' · ');
  return `<div class="next-card" style="--cc:${cc(feat.circuit)}"><div class="eyebrow">${t('next')}</div><div class="tags">${circ(feat.circuit)}${chip(feat)}</div>
    <h2>${esc(feat.title)}</h2><p class="facts">${esc(facts)}</p>${countdown(feat)}
    <div class="actions"><a class="btn sm" href="#event/${encodeURIComponent(feat.id)}">${t('details')}</a>${reg ? `<a class="btn sm cta" href="captain.html">${t('register')}</a>` : ''}</div></div>`;
}
function viewHome(){
  const list = sorted(EVENTS);
  const feat = list.find(e => ['live','open','ongoing'].includes(status(e))) || list.find(e => status(e) === 'upcoming') || list[0];
  const dUrl = discordURL();
  const quick = `<div class="quick">
     <a class="qk lg" href="captain.html"><span class="bl pm"><img src="assets/img/pmmc-logo-96.webp" alt="" width="34" height="40"></span><b>${esc(t('captainPortal'))}</b><span>${t('manageTeam')}</span></a>
     ${dUrl ? `<a class="qk lg" href="${esc(dUrl)}" target="_blank" rel="noopener">${brandLogo('discord')}<b>Discord</b><span>${t('newsRooms')}</span></a>` : ''}</div>`;
  const howHTML = `<section class="band"><div class="wrap"><div class="rowh"><h2>${esc(t('howTitle'))}</h2><a class="link" href="captain.html">${esc(t('captainPortal'))} ${ARW()}</a></div><div class="cols">${[['s1t','s1d'],['s2t','s2d'],['s3t','s3d'],['s4t','s4d']].map(([k1,k2]) => `<div class="panel"><h3>${esc(t(k1))}</h3><p class="mut" style="margin:0">${esc(t(k2))}</p></div>`).join('')}</div></div></section>`;
  return `<section class="scene board-scene"><div class="sky">${sceneSVG()}<div class="hero-img" aria-hidden="true"></div></div><div class="wrap board-grid">${boardHTML(boardData())}<aside class="board-side">${nextHTML(feat)}${quick}</aside></div><div class="zfloor" aria-hidden="true"></div></section>
   <section class="band"><div class="wrap"><div class="rowh"><h2>${t('events')}</h2><a class="link" href="#events">${t('allEvents')} ${ARW()}</a></div>${list.length ? `<div class="rail">${list.map(evCard).join('')}</div>` : soonHTML()}</div></section>
   ${howHTML}
   <section class="band"><div class="wrap two"><div><h2>${t('followUs')}</h2>${socialsHTML()}</div><div>${safetyHTML(true)}</div></div></section>`;
}
const circuitsHTML = () => (SITE.circuits || []).map(c => `<div class="circ-item"><div>${circ(c.id)}</div><div><h3>${esc(c.t)}</h3><p class="mut">${esc(tr(c.d))}</p></div></div>`).join('');
const soonHTML = () => `<div class="empty soon"><b>${esc(t('seasonSoon'))}</b><span>${esc(t('seasonSoonD'))}</span></div>`;
function viewEvents(){
  const circs = ['all', ...new Set(EVENTS.map(e => e.circuit))], sts = ['all', 'live', 'open', 'upcoming', 'ongoing', 'finished'].filter(s => s === 'all' || EVENTS.some(e => status(e) === s));
  const list = sorted(EVENTS).filter(e => (evFilter === 'all' || status(e) === evFilter) && (circFilter === 'all' || e.circuit === circFilter));
  return `<div class="phead"><div class="wrap"><div><h1 style="font-size:clamp(36px,5.4vw,58px)">${t('events')}</h1><p class="mut" style="margin-top:10px">${t('eventsLead')}</p></div></div></div><div class="wrap"><section class="band" style="padding-top:22px">
   ${EVENTS.length ? `<div class="filters" role="group" aria-label="Status">${sts.map(s => `<button data-fs="${s}" class="${evFilter === s ? 'on' : ''}" aria-pressed="${evFilter === s}">${esc(t(s))}</button>`).join('')}</div>
   <div class="filters" role="group" aria-label="Circuit">${circs.map(c => `<button data-fc="${esc(c)}" class="${circFilter === c ? 'on' : ''}" aria-pressed="${circFilter === c}">${esc(c === 'all' ? t('all') : c)}</button>`).join('')}</div>` : ''}
   ${list.length ? `<div class="grid">${list.map(evCard).join('')}</div>` : EVENTS.length ? `<div class="empty">—</div>` : soonHTML()}</section></div>`;
}
function podiumHTML(e){
  const st = computeStandings(played(e.results)).filter(r => r.mp > 0).slice(0, 3); if (st.length < 3) return '';
  const cell = (r, cls) => `<div class="${cls}"><span class="md">${r.rank}</span><b>${esc(r.name)}</b><em>${r.total}</em><small>${r.wwcd} WWCD · ${r.kills} kills</small></div>`;
  return `<div class="podium">${cell(st[1], 'p2')}${cell(st[0], 'p1')}${cell(st[2], 'p3')}</div>`;
}
function played(R){ if (!R) return R; const used = new Set(); R.matches.forEach(m => m.results.forEach(x => { if (x.rank > 0) used.add(String(x.slot)); })); const slots = {}; Object.keys(R.slots).forEach(k => { if (used.has(String(k))) slots[k] = R.slots[k]; }); return {...R, slots}; }
function resultsHTML(e){
  const R = played(e.results); if (!R) return `<div class="empty">${t('noResults')}</div>`;
  const n = R.matches.length, tabs = [['overall', t('overall')], ...R.matches.map((m, i) => ['m' + i, t('map') + ' ' + (i + 1) + (m.map ? ' · ' + m.map : '')]), ...(R.players && R.players.length ? [['frag', t('fraggers')]] : [])];
  if (!tabs.some(x => x[0] === resTab)) resTab = 'overall';
  let body = '';
  if (resTab === 'overall'){
    const st = computeStandings(R).filter(r => r.mp > 0);
    body = `<div class="scroll"><table><thead><tr><th>#</th><th>${t('team')}</th><th class="num">${t('wwcd')}</th><th class="num hide-s">${t('place')}</th><th class="num hide-s">${t('kills')}</th><th class="num">${t('total')}</th></tr></thead><tbody>${st.map(r => `<tr class="${r.rank === 1 ? 'g1' : ''}"><td class="rk">${r.rank}</td><td><div class="tm"><span class="tag">${esc(r.tag)}</span><span class="tn">${esc(r.name)}</span></div></td><td class="num">${r.wwcd}</td><td class="num hide-s">${r.place}</td><td class="num hide-s">${r.kills}</td><td class="tot">${r.tie ? `<span class="tb" title="Tie-break">${esc(r.tie)}</span>` : ''}${r.total}</td></tr>`).join('')}</tbody></table></div>`;
  } else if (resTab === 'frag'){
    const pl = playerTable(R).slice(0, 20), top = pl[0];
    body = (top ? `<div class="panel" style="margin-bottom:12px;background:linear-gradient(150deg,#0f2a2e,#14181d 60%);border-color:#1f5b62"><span class="chip st-upcoming">${t('mvp')}</span><h3 style="font-size:28px;margin-top:8px">${esc(top.ign)}</h3><div class="mut">${esc(R.slots[top.slot] ? R.slots[top.slot].name : '')} · <b style="color:var(--cyan)">${top.total} kills</b> · ${(top.total / Math.max(1, top.mp)).toFixed(1)} ${t('perMap')}</div></div>` : '') +
      `<div class="scroll"><table><thead><tr><th>#</th><th>${t('player')}</th>${R.matches.map((m, i) => `<th class="num hide-s">M${i + 1}</th>`).join('')}<th class="num">${t('kills')}</th></tr></thead><tbody>${pl.map((p, i) => `<tr><td class="rk" style="font-size:18px">${i + 1}</td><td><div class="tn">${esc(p.ign)}</div><div class="small mut">${esc(R.slots[p.slot] ? R.slots[p.slot].tag + ' · ' + R.slots[p.slot].name : '')}</div></td>${p.kk.map(k => `<td class="num hide-s">${k}</td>`).join('')}<td class="tot" style="color:var(--cyan)">${p.total}</td></tr>`).join('')}</tbody></table></div>`;
  } else {
    const i = +resTab.slice(1), m = R.matches[i];
    const rows = m.results.filter(x => x.rank > 0).sort((a, b) => a.rank - b.rank);
    body = `<div class="scroll"><table><thead><tr><th>#</th><th>${t('team')}</th><th class="num">${t('place')}</th><th class="num">${t('kills')}</th><th class="num">${t('total')}</th></tr></thead><tbody>${rows.map(x => { const s = R.slots[x.slot] || {name:'Slot ' + x.slot, tag:''}; const p = pp(x.rank); return `<tr class="${x.rank === 1 ? 'g1' : ''}"><td class="rk">${x.rank}</td><td><div class="tm"><span class="tag">${esc(s.tag)}</span><span class="tn">${esc(s.name)}</span></div></td><td class="num">${p}</td><td class="num">${x.kills}</td><td class="tot">${p + (+x.kills || 0)}</td></tr>`; }).join('')}</tbody></table></div>`;
  }
  return `<div class="tabs" role="tablist">${tabs.map(([k, l]) => `<button role="tab" data-rt="${k}" class="${resTab === k ? 'on' : ''}" aria-selected="${resTab === k}">${esc(l)}</button>`).join('')}</div>${body}`;
}
function viewEvent(id){
  const e = EVENTS.find(x => x.id === id);
  if (!e) return `<div class="wrap band"><a class="back" href="#events">${I.back}${t('back')}</a><div class="empty">404</div></div>`;
  const s = status(e), d = todayMA(), reg = e.register && ext(e.register.url) && (s === 'open' || s === 'ongoing'), follow = !reg && e.register && ext(e.register.url) && (s === 'upcoming' || s === 'live');
  const via = e.register ? (e.register.type === 'whatsapp' ? 'WhatsApp' : e.register.type === 'discord' ? 'Discord' : '') : '';
  const facts = [[t('dates'), range(e)], [t('where'), e.location], e.teams ? [t('teams'), String(e.teams)] : null, e.time ? [t('time'), e.time + (e.tz ? ' ' + e.tz : '')] : null, e.maps ? [t('maps'), e.maps.join(', ')] : null, e.prizes ? [t('prize'), e.prizes.map(p => p.v).join(' / ')] : null].filter(Boolean);
  return `<div class="wrap"><a class="back" href="#events" style="margin-top:12px">${I.back}${t('back')}</a>
   <div class="ehead"><div><div style="display:flex;gap:6px;flex-wrap:wrap">${circ(e.circuit)}${chip(e)}</div><h1 style="font-size:clamp(32px,5vw,52px);margin-top:12px">${esc(e.title)}</h1><p class="lead mut" style="font-size:18px;margin-top:12px">${esc(tr(e.summary))}</p>
    <div class="facts">${facts.map(([k, v]) => `<div><small>${esc(k)}</small><b>${esc(v)}</b></div>`).join('')}</div>
    <div class="row" style="display:flex;gap:10px;flex-wrap:wrap">${reg ? `<a class="btn cta" href="captain.html">${t('register')} · ${esc(t('captainPortal'))}</a>` : ''}${follow ? `<a class="btn gold" href="${esc(e.register.url)}" target="_blank" rel="noopener noreferrer" data-leave>${t('followOn')} ${esc(via)}</a>` : ''}<button class="btn" data-share>${I.share}${t('share')}</button></div>
    ${reg ? `<p class="small mut" style="margin-top:12px">${t('minors')}</p>` : ''}${countdown(e)}
    ${e.supportedBy ? `<p class="small mut" style="margin-top:14px">${t('supported')} ${esc(e.supportedBy)}</p>` : ''}</div>
    ${e.image ? `<div class="poster"><img src="${esc(e.image)}" alt="${esc(e.title)}"></div>` : `<div class="poster artp">${art(e.circuit)}</div>`}</div>
   ${e.format ? `<section class="band" style="padding-bottom:0"><h2>${t('format')}</h2><ol class="timeline">${e.format.map(f => `<li class="${f.d && f.d < d ? 'past' : ''}${f.d ? '' : ' nod'}"><span class="d">${f.d ? esc(fmtDay(f.d)) : '·'}</span><span>${esc(tr(f.t))}</span></li>`).join('')}</ol></section>` : ''}
   ${e.prizes ? `<section class="band" style="padding-bottom:0"><h2>${t('prizes')}</h2><div class="prizes">${e.prizes.map(p => `<div><small>TOP ${p.p}</small><b>${esc(p.v)}</b></div>`).join('')}</div>${e.prizeNote ? `<p class="mut" style="margin-top:10px">${esc(tr(e.prizeNote))}</p>` : ''}</section>` : ''}
   ${(s === 'finished' || s === 'live' || e.results) && !e.recurring ? `<section class="band" style="padding-bottom:0"><h2>${t('results')}</h2><div id="res">${resultsHTML(e)}</div></section>` : ''}
   ${e.gallery && e.gallery.length ? `<section class="band" style="padding-bottom:0"><h2>${t('gallery')}</h2><div class="gallery">${e.gallery.map(g => `<button data-zoom="${esc(g)}" aria-label="${esc(t('gallery'))}"><img src="${esc(g)}" alt="" loading="lazy"></button>`).join('')}</div></section>` : ''}
   <section class="band">${safetyHTML(true)}</section></div>`;
}
function viewCommunity(){
  return `<div class="phead"><div class="wrap"><div><h1 style="font-size:clamp(36px,5.4vw,58px)">${t('aboutTitle')}</h1><p class="lead" style="font-size:18px;max-width:720px;margin-top:14px;color:#d3d9e0">${esc(tr(SITE.about))}</p></div></div></div><div class="wrap" style="margin-top:22px">
   <div class="stats">${(SITE.stats || []).map(s => `<div><b>${esc(s.v)}</b><span>${esc(tr(s.l))}</span></div>`).join('')}</div>
   <section class="band"><h2>${t('pillars')}</h2><div class="cols">${(SITE.pillars || []).map(p => `<div class="panel"><h3>${esc(tr(p.t))}</h3><p class="mut" style="margin:0">${esc(tr(p.d))}</p></div>`).join('')}</div></section>
   <section class="band" style="padding-top:0"><h2>${t('circuits')}</h2><div class="cols">${circuitsHTML()}</div></section>
   ${SITE.teams && SITE.teams.length ? `<section class="band" style="padding-top:0"><h2>${t('scene')}</h2><div class="pill-list">${SITE.teams.map(x => `<span>${esc(x)}</span>`).join('')}</div></section>` : ''}
   <section class="band" style="padding-top:0"><h2>${t('followUs')}</h2>${socialsHTML()}</section></div>`;
}
function viewContact(){
  const tpl = t('tpl');
  return `<div class="phead"><div class="wrap"><div><h1 style="font-size:clamp(36px,5.4vw,58px)">${t('contact')}</h1><p class="mut" style="margin-top:10px;max-width:640px">${t('contactText')}</p></div></div></div><div class="wrap"><section class="band" style="padding-top:22px">
   ${discordURL() ? `<div style="margin-top:16px"><a class="btn gold" href="${esc(discordURL())}" target="_blank" rel="noopener noreferrer" data-leave>${I.chat}${t('contactDiscord')}</a></div>` : ''}<h2 style="margin-top:28px">${t('staff')}</h2><div class="cols">${(SITE.staff || []).map(p => `<div class="panel"><h3>${esc(p.name)} <span class="mut">(${esc(p.ign)})</span></h3><p class="mut" style="margin:0">${esc(tr(p.role))}</p><div style="display:flex;gap:8px;flex-wrap:wrap">${p.whatsapp ? `<a class="btn sm" href="https://wa.me/${esc(p.whatsapp)}" target="_blank" rel="noopener noreferrer" data-leave>${I.phone}WhatsApp</a>` : ''}${p.email ? `<a class="btn sm" href="mailto:${esc(p.email)}">${I.mail}${esc(p.email)}</a>` : ''}</div></div>`).join('')}</div></section>
   <section class="band" style="padding-top:0"><div class="safety">${I.alert}<div><h3>${t('reportTitle')}</h3><p>${t('reportText')}</p><pre id="tpl" style="white-space:pre-wrap;background:#0e1115;border:1px solid var(--line);border-radius:10px;padding:12px;font-size:14px;margin:10px 0">${esc(tpl)}</pre>
   <div style="display:flex;gap:8px;flex-wrap:wrap"><button class="btn sm" data-copytpl>${t('copyTpl')}</button>${SITE.reportEmail ? `<a class="btn sm gold" href="mailto:${esc(SITE.reportEmail)}?subject=${encodeURIComponent('PMMC report')}">${I.mail}${esc(SITE.reportEmail)}</a>` : ''}${discordURL() ? `<a class="btn sm gold" href="${esc(discordURL())}" target="_blank" rel="noopener noreferrer" data-leave>${I.chat}${t('reportDiscord')}</a>` : ''}</div></div></div></section>
   <section class="band" style="padding-top:0"><h2>${t('followUs')}</h2>${socialsHTML()}</section></div>`;
}
const viewDoc = k => `<div class="wrap"><section class="band doc">${DOCS[k][lang] || DOCS[k].en}<p class="small mut" style="margin-top:24px">${t('updated')} ${esc(fmtDate(SITE.legalUpdated || todayMA()))}</p></section></div>`;

/* ---------- router ---------- */
function route(){
  const h = decodeURIComponent(location.hash.slice(1)), [r, id] = h.split('/');
  const name = ['home','events','event','community','rules','privacy','terms','contact'].includes(r) ? r : 'home';
  if (name !== 'event') resTab = 'overall';
  shell(name);
  const main = $('#main');
  if (!SITE){ main.innerHTML = loadFailed ? `<div class="wrap band"><div class="empty">${t('loadErr')}<div style="margin-top:12px"><button class="btn" data-retry>${t('retry')}</button></div></div></div>` : `<div class="wrap band"><div class="empty">…</div></div>`; return; }
  main.innerHTML = name === 'home' ? viewHome() : name === 'events' ? viewEvents() : name === 'event' ? viewEvent(id) : name === 'community' ? viewCommunity() : name === 'contact' ? viewContact() : viewDoc(name);
  const ev = name === 'event' && EVENTS.find(x => x.id === id);
  document.title = (ev ? ev.title + ' — ' : name === 'home' ? '' : t(name) + ' — ') + 'PMMC';
  runCountdowns(); liven();
}
function rerenderResults(){ const id = decodeURIComponent(location.hash.slice(1)).split('/')[1], e = EVENTS.find(x => x.id === id), box = $('#res'); if (e && box) box.innerHTML = resultsHTML(e); }

/* ---------- modal: leaving + install + zoom ---------- */
function openModal(html, cls){ const m = $('#modal'); m.className = 'modal on' + (cls ? ' ' + cls : ''); $('#sheet').innerHTML = html; const f = $('#sheet').querySelector('button,a'); if (f) f.focus(); }
function closeModal(){ $('#modal').className = 'modal'; }
function leave(url){
  let host = ''; try { host = new URL(url).hostname; } catch(e){ return; }
  openModal(`<h3 id="modalTitle">${t('leaveTitle')}</h3><p>${t('leaveText')} <b>${esc(host)}</b></p><ul class="small"><li>${t('safe1')}</li><li>${t('safe3')}</li><li>${t('minors')}</li></ul>
   <div class="act"><a class="btn gold" href="${esc(url)}" target="_blank" rel="noopener noreferrer" data-close>${t('leaveGo')}</a><button class="btn ghost" data-close>${t('cancel')}</button></div>`);
}
const isIOS = /iphone|ipad|ipod/i.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
const standalone = () => matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
function updateInstall(){ const b = $('#installBtn'); b.textContent = t('install'); b.hidden = standalone() || !(deferredInstall || isIOS); }
async function install(){
  if (deferredInstall){ deferredInstall.prompt(); try { await deferredInstall.userChoice; } catch(e){} deferredInstall = null; updateInstall(); return; }
  openModal(`<h3 id="modalTitle">${t('installTitle')}</h3><p>${t('iosSteps')}</p><p>${t('androidSteps')}</p><p class="small mut">${t('appNote')}</p><div class="act"><button class="btn gold" data-close>OK</button></div>`);
}
addEventListener('beforeinstallprompt', e => { e.preventDefault(); deferredInstall = e; updateInstall(); });
addEventListener('appinstalled', () => { deferredInstall = null; updateInstall(); });

/* ---------- events ---------- */
document.addEventListener('click', e => {
  const j = e.target.closest('a[href^="#r-"]'); if (j){ e.preventDefault(); const el = document.getElementById(j.getAttribute('href').slice(1)); if (el) el.scrollIntoView({behavior:'smooth'}); return; }
  const a = e.target.closest('a[data-leave]');
  if (a && !a.hasAttribute('data-close')){ e.preventDefault(); leave(a.href); return; }
  if (e.target.closest('[data-close]') || e.target.id === 'modal'){ closeModal(); return; }
  const fs = e.target.closest('[data-fs]'); if (fs){ evFilter = fs.dataset.fs; route(); return; }
  const fc = e.target.closest('[data-fc]'); if (fc){ circFilter = fc.dataset.fc; route(); return; }
  const rt = e.target.closest('[data-rt]'); if (rt){ resTab = rt.dataset.rt; rerenderResults(); return; }
  const z = e.target.closest('[data-zoom]'); if (z){ openModal(`<img src="${esc(z.dataset.zoom)}" alt=""><div class="act"><button class="btn sm" data-close>${t('cancel')}</button></div>`, 'lightbox'); return; }
  if (e.target.closest('[data-install]') || e.target.id === 'installBtn'){ install(); return; }
  if (e.target.closest('[data-retry]')){ load(); return; }
  if (e.target.closest('[data-share]')){ const url = location.href; if (navigator.share) navigator.share({title:document.title, url}).catch(() => {}); else navigator.clipboard && navigator.clipboard.writeText(url).then(() => toast(t('copied')), () => {}); return; }
  if (e.target.closest('[data-copytpl]')){ const txt = $('#tpl').textContent; navigator.clipboard && navigator.clipboard.writeText(txt).then(() => toast(t('tplCopied')), () => {}); return; }
});

document.addEventListener('keydown', e => { if (e.key === 'Escape') closeModal(); });
$('#langBtn').addEventListener('change', e => { const v = e.target.value; if (!LANGS.includes(v)) return; lang = v; store.set('pmmc-lang', lang); route(); });
addEventListener('hashchange', () => { route(); scrollTo(0, 0); });

/* ---------- data ---------- */
async function getJSON(u){ const r = await fetch(u, {cache:'no-cache'}); if (!r.ok) throw new Error(r.status); return r.json(); }
async function rpcPublic(fn, body){
  const C = window.PMMC_CONFIG;
  if (!C || !C.SUPABASE_URL || !C.SUPABASE_PUBLISHABLE_KEY) return null;
  const r = await fetch(C.SUPABASE_URL + '/rest/v1/rpc/' + fn, {
    method: 'POST',
    headers: {
      apikey: C.SUPABASE_PUBLISHABLE_KEY,
      Authorization: 'Bearer ' + C.SUPABASE_PUBLISHABLE_KEY,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify(body || {})
  });
  if (!r.ok) throw new Error(r.status);
  return r.json();
}
async function loadLiveLatest(){
  try {
    const evs = await rpcPublic('pmmc_public_events');
    if (!Array.isArray(evs) || !evs.length) return null;
    for (const ev of evs){
      const stages = (ev.stages || []).slice().sort((a, b) => (b.stage_order || 0) - (a.stage_order || 0));
      for (const st of stages){
        const std = await rpcPublic('pmmc_public_standings', {p_stage: st.id});
        if (Array.isArray(std) && std.length) return {event: ev, stage: st, rows: std};
      }
    }
  } catch (e) {}
  return null;
}
async function load(){
  loadFailed = false; route();
  try {
    const [s, ev, live, lg] = await Promise.all([getJSON('data/site.json'), getJSON('data/events.json'), loadLiveLatest(), getJSON('assets/team-logos/index.json').catch(() => null)]);
    setLogos(lg); SITE = s; const S0 = s.seasonStart || ''; EVENTS = (ev.events || []).filter(e => e && e.id && e.title && (!S0 || (e.start || '') >= S0)); liveLatest = live;
  }
  catch(err){ loadFailed = true; }
  route();
  if (!navigator.onLine && SITE) toast(t('offline'));
}
load();
})();
