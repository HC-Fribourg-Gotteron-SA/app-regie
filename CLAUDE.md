# Outil Sponsoring ↔ Régie — HC Fribourg-Gottéron

Contexte du projet pour Claude. Mets ce fichier à jour quand une décision est prise ou qu'une étape avance.

## ⏰ À rappeler à Léa en début de prochaine session

0-bis. **Tests des collègues sur données fictives** : `23_remise_a_zero.sql` (efface, puis remet HCFG et National
   League) → `demo_donnees_test.sql` (sponsors « (démo) », tous les états, changements Match du jour vs match
   précédent, 5 demandes, notes « Pour ce soir » ; refuse une base non vide ; fonction d'aide `demo_ligne` supprimée
   à la fin) → tests → `23` à nouveau → vrai import. Exécution à confirmer.
   `changements.js` : un visuel ne compte comme changé que si l'ancien ET le nouveau sont connus (les diffusions
   importées n'ont pas de visuel sur les matchs passés → sinon tout serait « Remplacer le visuel »).
0. **Plan décidé le 28.09.2026 : remise à zéro puis nouvel import.** Léa va bientôt faire ses tests, puis on
   **efface les données de test** et on **réimporte ce qui passe actuellement** en Régie. À faire quand elle est prête :
   (a) ✅ écrit : `23_remise_a_zero.sql` (demandé par Léa pour tester sur une base vide ; exécution à confirmer) — efface sponsors, contrats, diffusions, passages, demandes, fichiers du bucket,
   documents_sponsors, colosseo_fait, journal, imports_donnees — et **garde** produits, emplacements, saisons, matchs,
   profils ; (b) nouvel export Airtable (ou vérifié avec Colosseo) ; (c) ✅ fait le 29.09.2026 (`outils/import-airtable.mjs`
   passe validee / visuel_attendu / priorite / priorite de l'anneau à la base, remplit les visuels des matchs passés,
   refuse une base non vide ; ne génère plus la migration 15) — script d'import qui intègre directement tout
   ce qui a été corrigé après coup : ordre de diffusion (15), À l'écran (16 + 21 : LED toutes à l'écran sauf club),
   anneau de la pause tiers sur le produit inactif (17), visuel attendu (18), LED 6M = 2 emplacements, Banner HCFG
   = libre. Tout exécuter en **un seul bloc `do`** (piège du SQL Editor).

00. **Recette du 01.10.2026 : corrections faites, à faire tester par Léa** (migration **28** à exécuter sur les deux
   bases) — décisions prises avec Léa :
   - **Traitement partout pareil** : `app/js/traitement.js` = LA carte de traitement d'un produit de demande (fichiers,
     dimensions, plan LED, remarques Sponsoring / Régie, Ajouter ✓ / Mettre le nouveau visuel / Retirer / Ignorer).
     Utilisée sur la fiche produit (« À ajouter », mode `produit`) ET dans le détail d'une demande (mode `demande`) ;
     Match du jour ouvre la demande. Ne jamais recréer une 2e façon de traiter.
   - **Une seule case « À l'écran »** : plus de « Désactivé » à l'écran. Décocher = `validee = false` + raison facultative
     dans `motif_suspension` (`suspendue` remis à false) ; anciennes lignes `suspendue` affichées « Pas à l'écran ».
   - **Comment la Régie travaille (expliqué par Léa, 01.10.2026 — à respecter)** : TOUT se fait le jour du match.
     Traiter une demande = l'ajouter dans l'outil ET dans Colosseo en même temps (nouveau sponsor à la saison, nouveau
     logo / vidéo, retrait…). Puis on regarde le **spécial du match** (vendu pour ce match) et on l'ajoute dans Colosseo.
     **Match du jour = 2 blocs** : 1) « Demandes à traiter » (bouton Ajouter / Changer le visuel / Retirer → ouvre la
     demande ; traitée = reste affichée **grisée** (même grisé que « Fait », validé par Léa le 03.10.2026, **pas de badge**)
     + « ✓ Ajouté par … le … » + Voir ; aussi une demande pour CE match traitée avant le match précédent
     (avant : elle disparaissait) ; pas de case Fait ;
     « Prendre en charge » retiré de Demandes, inutile) ; 2) « À changer dans Colosseo » (02.10.2026 : « Spécial de ce match » puis « Ventes au match » refusés par Léa ;
     phrase du bilan en haut retirée, le bilan ne parle plus que des demandes et tâches) = changements des seules diffusions
     **au match** (➕ ce soir, ➖ celles du match précédent, 🔄) avec case « Fait » + « Détails ». Les changements à la
     saison faits sur une fiche (retrait, case À l'écran) **ne sont pas listés** (Colosseo fait au même moment).
     Ne PAS remettre une liste de « tous les changements depuis le match précédent » (confusion Ajouter / Fait).
     **08.10.2026** : une demande traitée **le jour du match** n'est pas répétée en ➕ dans le bloc 2 (déjà mise dans
     Colosseo en la traitant) ; traitée un autre jour, elle y reste. « Supprimer la demande… » aussi sur une demande
     traitée ; demande déjà ajoutée → confirmation, ses diffusions sont annulées (+ anneau) et détachées, puis la
     demande est supprimée (elle disparaît partout).
   - **Supprimer (erreur, ne se fera pas)** (02.10.2026, demandé par Léa : ni « traité » ni « fait ») : carte de traitement
     (« Ignorer » remplacé par « Supprimer »), détail d'une demande (« Supprimer la demande… », Régie / admin) et Match du
     jour (demande à traiter → `confirmerSuppressionProduit` de traitement.js : un produit, ou toute la demande si c'est le
     dernier, avec ses fichiers et lignes documents_sponsors ; refusé si une diffusion a déjà été créée) ; ligne du
     spécial match pas encore faite → diffusion `statut = annule` (+ anneau couplé).
   - **Fichier arrivé après la demande = option A** : « + Ajouter un fichier » sur chaque produit de la demande
     (Sponsoring et Régie) → RPC `fichier_ajoute_demande` (28) : produit déjà ajouté → revient à traiter avec
     « Mettre le nouveau visuel » sur la même diffusion (`ligne_id` gardé), demande traitée → « Nouvelle ».
   - **Pub pause tiers** (fiche + Match du jour) : groupes avec son + anneau, avec son, sans son + anneau, sans son
     sans anneau, puis ordre de diffusion.
   - Demande « changement de visuel » / « suppression » : seuls les produits que le sponsor a sont proposés.
     « Suppression » en badge rouge dans la liste des demandes.
   - Sponsoring : ne voit plus Match du jour, Par match, Calendrier.
   - **Fiche produit = playlist Colosseo** (Léa) : un sponsor « au match » n'entre dans la playlist que le jour de son
     match. Sur les fiches et la page Action scenes, au lieu de « À l'écran » : « 📅 Prévu le JJ.MM » avant,
     « À l'écran ce soir » le jour J, puis « Matchs passés » (`etatAuMatch()` dans app.js). Match du jour : ➖ =
     « Dans l'outil : enlevé automatiquement · Dans Colosseo : à enlever à la main ».
   - Slides « Aucun logo » dans la Pub pause tiers : normal si aucun logo des fiches Slides n'est « À l'écran ».
   - Téléphone : pas important (outil fait pour l'ordinateur), dit par Léa.
0-quater. **Run of show (refait le 02.10.2026 sur le vrai rundown NL de Léa ; migrations 30 + 31 à exécuter, pas encore
   testé)**. Menu Jour de match → « Run of show » (`run-of-show.html?match=` ou `?modele=`). **Comme l'Excel de la Régie** :
   face-off en haut (calendrier, modifiable pour un match) ; colonnes N° · Heure · Compte à rebours · Durée · Action ·
   Cube · Light · Audio · Speaker · Instructions (+ Lien si rempli). **Avant le match** : on tape l'**heure réelle**
   (18:00) → gardée en `decalage_s` par rapport au face-off (suit le face-off s'il change, ou d'un match à l'autre) ;
   compte à rebours calculé. **Sans heure** (pendant le match) : `quand` = texte libre (à la suite, arrêt de jeu,
   00:01:00, 0:18:00…). **Sections** (`est_section`, bandeau : 1er TIERS, 1ère PAUSE…), **lignes importantes**
   (`important`, en rouge, ex. face-off). Ligne en cours : automatique d'après l'heure avant le face-off ; pendant le
   match la Régie **clique une ligne** → `ros_matchs.reperes.en_cours`, vu en direct (realtime) par tous.
   Modèles copiés pour un match ; migration 31 crée le modèle **« NL Regular Season 26/27 »** (92 lignes transcrites de
   la capture du rundown du 02.10.2026 ; script générateur dans le scratchpad de la session). Abandonné : repères
   pauses / « Pause 1 commence » / comptes à rebours saisis (V1 du 01.10, jugée mal adaptée par Léa).
   **Rôle `animation` = « Chrono & animation »** : ne voit QUE le run of show (menu filtré, accueil run-of-show.html,
   `est_membre()` l'exclut, lecture des matchs autorisée). Sponsoring : consulte. Import Excel : pas fait.
   **Défile tout seul** (03.10.2026, demandé par Léa) : la ligne en cours reste au milieu de l'écran (`suivreLigne`) ;
   défilement à la main (molette, tactile, flèches) = pause 20 s ; rien en mode Modifier. Barre du haut (face-off, horloge, compte à rebours) **fixe**
   quand on défile (`position: sticky`). **Ligne en cours = la plus récente** des deux : ligne cliquée par la Régie
   (`reperes.en_cours` + `en_cours_le`) ou ligne dont l'heure est arrivée (avant : un clic bloquait les heures suivantes,
   signalé par Léa le 03.10.2026). La surbrillance automatique d'après l'heure ne marche que le jour du match (pas sur
   un modèle ni un autre jour). **Lecture compacte** (03.10.2026, Léa : « lire les commentaires sans défiler ») : pas
   de colonne N° (gardée en mode Modifier pour ↑ ↓), Heure / Compte à rebours / Durée étroites en format court
   (`tempsCourt`, `heureCourteLigne` dans ros-calcul.js : 45:00, 1:30, 18:00 ; texte libre « quand » inchangé),
   tableau sans largeur minimale (`.ros-lecture`), le texte passe à la ligne. **Mode Modifier** (même jour) : Heure /
   Durée en petits champs au format court (18:00, 1:30), « quand » 7rem, textes en .95rem, Action / Instructions grands
   (17rem, s'agrandissent avec `field-sizing: content`), tableau 1150px min ; colonnes de temps à `width: 1%` (strict
   minimum, Léa : « beaucoup de place là où il y a des trucs à écrire »), Action / Instructions 26 %.
   **Heures estimées pendant le match (idée B, essai demandé par Léa le 03.10.2026)** : `heuresLignes()` dans
   ros-calcul.js — après la ligne du face-off (1re ligne avec `decalage_s >= 0`), chaque section SANS heure dure
   tiers 35 min / pause 20 min / prolongation-tirs au but 10 min (d'après son nom, `dureeSection`), ses lignes réparties
   régulièrement ; affiché « ≈ 20:20 » en gris (lecture) ; `ligneEnCours` les utilise (défilement jusqu'à la fin du
   match). Se décale si un tiers dure plus / moins : le clic de la Régie reste prioritaire (le plus récent gagne).
   **Puis bouton « ▶ Lancer : <section> »** (même jour, maquette validée par Léa « on peut tester comme ça ») : dans la
   barre fixe, Régie seulement, le jour du match ; lance la prochaine section du match (`prochaineSection`) à l'heure
   du clic → `ros_matchs.reperes.sections[<id section>] = { debut, par }` ; `heuresLignes(lignes, fo, lancements)` fait
   partir la section (et les suivantes, estimées) de là. Affiché à tous : « ✓ 1er TIERS lancé à 19:47 par Léa »
   (+ « corriger » pour la Régie : prompt heure, vide = annuler) et sur le bandeau de la section. Rappel : bouton orange
   clignotant si l'heure estimée est dépassée de 3 min. **Case « Suivre la ligne en cours » retirée** (Léa : inutile),
   le suivi est toujours actif. **Plus d'estimation dans les tiers** (même jour, Léa : trop dur avec les arrêts de jeu) :
   tiers lancé = sa 1re ligne s'allume, puis la Régie clique les lignes ; seules les **pauses** lancées avancent seules
   (20 min, `estPause`). Rappel orange seulement si le début est connu (1er tiers = face-off ; tiers après une pause
   lancée = +20 min). **Jamais de retour en arrière** (corrigé le 03.10.2026, signalé par Léa) : une fois une section
   lancée, `ligneEnCours` ne propose plus aucune ligne avant elle (sinon les lignes de la pause estimées après le
   lancement anticipé du tiers suivant repassaient « en cours »).
   **Modèle « CHL Regular Season 26/27 »** (migration 40, 05.10.2026) : transcrit du « Jumbotron Operator Rundown » CHL
   collé par Léa (FO 19:45, 66 éléments, textes en anglais ; sections en français pour « Lancer » / pauses ;
   « +0:06:00 » / « 0:18:00 » dans `quand` ; liens dans `lien` ; face-off et « Timing is fix! » en rouge ; lignes du
   1er match (100 CHL Games, GD1) gardées). Léa supprime elle-même son ancien modèle CHL (bouton dans l'outil).
   **Migration 43 (06.10.2026)** : c'était le mauvais rundown ; lignes du modèle remplacées par le rundown
   **Game Day 5 (HK Nitra)** (capture de Léa : plus de cérémonie, heures décalées, TEXT 1–12, boucle sponsors à -8:00
   dans les pauses, CHL Live Standings) ; Cube / Instructions / Lien repris de la 40. Run of show de match déjà créé :
   le supprimer puis le recréer depuis le modèle.0-quinquies. **Formats des produits (02.10.2026, media kit https://hcfg.brandboard.app/media-kit-hcfg ; migration 32 à
   exécuter sur les deux bases, pas encore testé)** : format attendu affiché dans la demande (par fichier, + « format OK »
   ou ⚠), dans la carte de traitement et en haut de la fiche produit (« ✏️ Format » pour la Régie : dimensions, formats,
   durée max, remarque). Toujours une **alerte, jamais un blocage** (LED 3M / 6M : souvent un logo seul, accepté).
0-sexies. **Supprimer un mauvais fichier (02.10.2026, migration 33 à exécuter sur les deux bases, pas encore testé)** :
   bouton « Supprimer » (Régie / admin) à côté de chaque fichier — carte de traitement (`boutonSupprimerFichier` /
   `confirmerSuppressionFichier` de traitement.js, utilisés partout), détail d'une demande, Match du jour (carte de
   demande + fenêtre Détails), détail d'une diffusion. Supprime LE FICHIER, pas la demande : RPC `supprimer_fichier`
   (visuel mis sur une diffusion → refusé « Mauvais fichier », l'ancien visuel revient, ⏳ visuel attendu ; ligne du
   dossier sponsor supprimée), puis retrait du stockage. Le bon fichier : « + Ajouter un fichier ».
0-septies. **Durée et son lus dans la vidéo (02.10.2026, demandé par Léa, pas de migration, pas encore testé)** :
   dans la demande, plus de champ « Durée du spot » à remplir : la durée est lue dans la vidéo déposée (la plus
   longue s'il y a plusieurs versions) et enregistrée dans `duree_s`. Le son est détecté (`js/son-video.js` : piste
   son dans le MP4 / MOV, puis décodage pour voir si elle est muette) et **seulement noté** : plus de boutons
   Avec / Sans son (Léa : « juste que ça soit noté »), même si le son n'est pas lu (`avec_son` reste null, « la Régie
   vérifiera »). Affiché à côté de chaque fichier (« 15 s · 🔊 avec son »), aussi dans la carte de traitement ;
   « Ajouter » / « Mettre le nouveau visuel » reprennent la durée et le son de la vidéo (demande + diffusion). WebM : son non lu. Test : `pisteAudioIsoBmff` dans Node (OK) ; à tester par Léa avec
   un vrai spot avec son, un sans son.
0-octies. **FR / DE un match sur deux (02.10.2026, migration 34 à exécuter sur les deux bases, pas encore testé)**.
   Travail réel (Léa) : le Sponsoring donne tous les fichiers (VF et DE), la Régie les a **tous dans Colosseo** et
   **active / désactive** la langue du match. Demande : dès 2 fichiers sur un produit → « Un match sur deux » /
   « Autrement (remarque) » obligatoire ; version par fichier (devinée du nom : `devinerVersion` dans app.js, VF / FR /
   DE / _f / _d…) ; « Au premier match (date) : [FR] ». Stocké dans `demandes_produits.rotation / versions /
   ordre_versions`. Traitement → diffusion `regle_rotation = alterner`, `ordre_variantes`, `alternance_depart`
   (prochain match) ; assets avec `variante` (FR et DE restent validés tous les deux). `choisir_asset` : rang du match
   parmi les matchs de la diffusion, à partir du match de départ. Carte de traitement : version modifiable par fichier.
   Match du jour (bloc 2) : « 🔁 Activer DE · désactiver FR » (`changementDeVersion` dans changements.js), même pour
   une diffusion à la saison. Fiche produit : badge « FR / DE · 1 match sur 2 ».
   **Anneau LED aussi (migration 36, à exécuter APRÈS la 34)** : ex. la Mobilière, seul l'anneau change VF / DE. Chaque
   zone de fichiers de la demande (vidéo, anneau) a sa propre question « Plusieurs fichiers : comment passent-ils ? »
   (`d.rotation[role]`, `d.premiere[role]`). Stocké : `rotation_anneau`, `ordre_versions_anneau` ; `versions` a des clés
   « role__nom » (anciennes clés sans rôle = vidéo). `traiter_produit` fait alterner la ligne couplée de l'anneau et
   garde la `variante` des visuels d'anneau. Match du jour : « Anneau LED : activer DE · désactiver FR ». Fiche : colonne
   Anneau LED « oui + FR / DE · 1 match sur 2 ».
   **Vidéo du chef (Leguriviera) : PAS encore faite**, idée proposée à Léa et en attente de son accord : une demande
   « Changement de visuel » avec les matchs du chef cochés, vidéo « à venir » ajoutée la veille / le jour même
   (« + Ajouter un fichier » → pour quel match ?), Match du jour « vidéo du chef ce soir » / ⏳ pas reçue, puis
   « remettre la vidéo normale ». Ils ont la liste des matchs du chef à l'avance, le chef et la vidéo arrivent tard.
0-nonies. **Anneau LED pour tout le vidéotron (02.10.2026, demandé par Léa, migration 35 à exécuter sur les deux bases,
   pas encore testé)** : comme la Pub pause tiers, chaque produit du vidéotron (Pub warm-up, après warm-up, arrêt de
   jeu…) et chaque action scene propose « Avec / sans anneau LED » dans la demande (choix obligatoire) + visuel de
   l'anneau. Ce n'est pas le produit « Anneau LED ». Mécanisme de la migration 17 : `lie_a_produit_id` → produit
   technique INACTIF « Anneau LED couplé » (partagé ; la Pub pause tiers garde « Anneau LED pause tiers »), jamais
   affiché. Slides exclues. L'ordre en 4 groupes (son / anneau) reste réservé à la Pub pause tiers.
0-decies. **« Fichier à refaire » — REMPLACÉ le 05.10.2026 par « ✉ Avertir le Sponsoring » (voir 0-undecies) ;
   bouton retiré, le reste ci-dessous ne sert plus qu'aux anciennes demandes** (03.10.2026, migration 37) : fichier reçu pas utilisable (ex. LED au mauvais format). Carte de traitement : bouton « Fichier à
   refaire… » à côté du fichier (Régie), motif pré-rempli avec l'alerte de format → RPC `fichier_a_refaire` : fichier
   ajouté à `demandes_produits.fichiers_refuses` (gardé, barré « refusé · à refaire », jamais ajouté), `a_corriger`
   = motif (+ `_le`, `_par`), demande → `question` (le motif n'est plus recopié dans `reponse_regie`, 05.10.2026). Sponsoring : statut « ⚠ Fichier à
   refaire » dans la liste, message rouge sur le produit + « + Ajouter un fichier ». `fichier_ajoute_demande` (37) :
   le bon fichier efface `a_corriger` et remet la demande « Nouvelle » s'il ne reste rien à corriger. Match du jour :
   « ⏳ En attente d'un nouveau fichier du Sponsoring · motif », bouton « Voir » au lieu d'« Ajouter ». « Ajouter »
   quand même = confirmation puis `a_corriger` effacé. Pas d'e-mail (Brevo pas branché).
0-undecies. **Une seule remarque de la Régie (05.10.2026, idée A choisie par Léa)** : plus de « Réponse de la Régie »
   (`demandes.reponse_regie`, toute la demande) — seulement la **« Remarque Régie » par produit**
   (`demandes_produits.remarque_regie`, « Remarque / commentaire »). **Bouton « Poser une question » retiré** (Léa, même
   jour) ; seul « Fichier à refaire » met encore une demande en `question` (Sponsoring : « La Régie attend un nouveau
   fichier »). Ancienne réponse déjà écrite : affichée en lecture seule (« Ancienne réponse de la Régie »), et
   toujours dans l'historique. Migration 37 mise à jour (n'écrit plus dans `reponse_regie`) : à (ré)exécuter.
   **« ✉ Avertir le Sponsoring »** (même jour, **remplace « Fichier à refaire »**, choix de Léa) : bouton à côté de
   chaque fichier dans la carte de traitement → `mailto:` à l'auteur de la demande (`demandes.cree_par` → profiles.email),
   objet « Demande <sponsor> · <produit> : fichier à corriger », texte avec le fichier, les défauts lus
   (`alertesFichier`), le format attendu et le lien vers la demande. Rien n'est changé dans l'outil (pas de statut).
   Colonnes / RPC de la migration 37 gardées (anciennes demandes : fichier refusé toujours barré).
0-duodecies. **« Déroulement du match » : idée EN ATTENTE (05.10.2026, Léa : « on fait ça une autre fois », elle doit
   voir avec Yann comment il veut faire)**. Rien codé. Besoin : à côté du run of show (technique / Régie), un
   déroulement pour **toutes les personnes qui travaillent le soir du match** (aujourd'hui : feuille PDF de Yann +
   e-mail « Divers / Informations pour le public : Ticketing, Programme, Parking, Fanshop, Place du Fairplay / Sponsor
   de match / mentions Ice Cleaners », contact Yann 026/564.21.61). Décidé : **option A** (liste à part par match, pas
   tirée du run of show), **Yann remplit**, page dans l'outil comme le run of show, **bouton pour envoyer l'e-mail à
   tous**. Proposé (pas validé) : rôle « Événementiel » pour Yann, « Partir du match précédent », sponsor du match
   repris de la fiche, bouton « ✉ Envoyer à tous » = copie du déroulement mis en forme + Outlook ouvert avec la liste
   de destinataires et l'objet (Yann colle). Questions ouvertes : liste des destinataires, compte de Yann.
0-terdecies. **Créer / modifier un produit (06.10.2026, demandé par Léa, pas de migration, pas encore testé)** :
   Régie + admin. Onglet « + Nouveau produit » au bout de la barre des fiches, « ✏️ Modifier le produit » en haut
   d'une fiche → `js/produit-edition.js` (fenêtre) : nom, catégorie (existante ou nouvelle), type (temps / un seul
   sponsor / slides ; pas les bandes LED ; non modifiable ensuite), écran (« Vidéotron » = question son), moment,
   saison / certains matchs par défaut, avec / sans anneau LED (→ « Anneau LED couplé », migration 35), temps max,
   logos par slide, format. Nouveau produit : `ordre` = celui de sa catégorie, sinon 100 ; Action scenes : préfixe
   « Action scene – » ajouté. Nom non modifiable pour les produits que l'outil reconnaît par leur nom (pause tiers,
   sponsor du match, LED, slides). Désactiver / changer l'ordre : pas demandé.
   **« + Ajouter un sponsor » sans demande (même jour, option B choisie par Léa ; migration 42 à exécuter sur les deux
   bases, pas encore testé)** : pour ce qui passe sans être passé par Airtable (ex. Pub warm-up décidée en discussion).
   Bouton sur la fiche produit (Régie / admin, pas les bandes LED) → `js/ajout-diffusion.js` → RPC `ajouter_diffusion` :
   sponsor (liste ou nouveau), « Passe déjà » (passages aussi sur les matchs passés → rien dans Match du jour) ou
   « À mettre » (`date_debut` = aujourd'hui → « Ajouter » au prochain match), saison / certains matchs, son, anneau,
   durée (lue dans la vidéo), visuel = nom Colosseo et / ou fichier (`diffusions/<ligne_id>/<role>__…`, aussi dans le
   dossier du sponsor), remarques ; validé directement. « Ajouter et en saisir un autre ». Origine affichée :
   « ajouté par …, sans demande ».
0-quaterdecies. **PSD des LED / Canva des slides (08.10.2026, demandé par Léa ; migration 44 à exécuter sur les deux
   bases, pas encore testé)**. Travail réel (Léa) : la Régie tient **un seul PSD** (calques) pour les bandes LED 3M et 6M ;
   les slides se font sur **Canva, un design par série** (Honorary, Golden…). Fiche produit (Régie / admin), bloc
   `js/fichiers-travail.js` : LED → « 📁 Fichier PSD des LED » (déposer le PSD, ≤ 50 Mo, sinon « Lien OneDrive… » ;
   versions précédentes) ; slides → « 🎨 Design Canva » (lien du design, « Ouvrir dans Canva ») ; bouton « ✓ à jour »
   (point de départ). Dessous « À mettre dans le PSD / dans Canva » = changements depuis la dernière mise à jour
   (`travail-calcul.js`, testable dans Node : ➕ ajout, ➖ retrait → Banner HCFG, 🔄 nouveau logo ; emplacement A12…),
   Télécharger par logo + « Tout télécharger » (.zip, JSZip). Table `fichiers_travail` (cle = 'led' ou id du produit).
   Poids réel du PSD inconnu (Léa).
0-quindecies. **Doublons de sponsors (09.10.2026)** : migration 45 = RPC `fusionner_sponsors(garder, absorbe)` (contrats,
   demandes, documents, alias ; puis suppression) + Verbier → Téléverbier ; migration 46 = recherche sans accents
   (`sans_accent`) ; migration 47 = Restaurant l'Agy → **« Fritennis (Restaurant l'Agy) »** : Pub pause tiers à la saison
   **jusqu'au 27.10.2026 compris** (contrat attendu), matchs de janvier décochés « À l'écran » (en attente du contrat),
   11 s avec son, tâche « Pour ce soir » au 1er match après. **Migration 48** (même jour, Léa : « il n'est justement
   pas toute la saison ») : la ligne saison devient **au match, chaque match de saison jusqu'au 27.10 compris** (visible
   dans Par match, ➖ automatique dans Match du jour), la ligne de janvier ne garde que ses matchs après le 27.10,
   tâche manuelle retirée. « Centre Tennis Agy » (slides Honorary) : ne pas toucher
   (Léa ne sait pas). Dossier sponsor (Régie / admin) : boutons **« ✏️ Renommer »** (ancien nom → alias) et
   **« Fusionner un doublon… »** (garde ce dossier, absorbe le doublon choisi, irréversible).
0-sexdecies. **Un match sur deux réglable par la Régie (09.10.2026 ; migration 49 à exécuter sur les deux bases, pas
   encore testé)**. Airtable le notait en remarque (Villars « 1 MATCH SUR 2 ») : l'import ne l'a pas compris.
   Détail d'une diffusion (Régie / admin), colonne « Diffusion » : deux listes comme le Son (Léa : un bloc sur chaque
   diffusion était « hyper confus ») — **« Passe » : à chaque match / un match sur deux** et **« Langue » : toujours
   la même / change un match sur deux** ; le petit formulaire n'apparaît qu'en changeant le choix. **Présence** (RPC `un_match_sur_deux`,
   `un_match_sur = 2` + `un_match_sur_depart` = 1er match où il passe ; `matchs_de_ligne` compte les matchs de SAISON
   depuis ce départ, CHL / amicaux ignorés) — **Villars : ne passe PAS au prochain match (17.10)** ; et **langue**
   (RPC `langue_un_match_sur_deux` : vidéo ou anneau LED, nom de chaque ligne Colosseo + langue, langue du prochain
   match ; visuels sans fichier créés au besoin) — **Mobilière : VF au prochain match** ; Léa : dans Colosseo, une
   ligne par langue qu'on active / désactive. Match du jour : ➕ / ➖ « un match sur deux : il passe / pas ce soir »
   (bloc 2 inclut `un_match_sur > 1`) et « 🔁 Activer DE · désactiver VF ».
0-septdecies. **« Pour ce soir » ouvert à l'animation (13.10.2026, demandé par Léa ; migration 51 à exécuter sur les deux
   bases, pas encore testé)** : Stéphane (rôle `animation`) glisse des fichiers pour les matchs (visuels d'anniversaire,
   vidéos ; 3-4 max, à tout moment ; pas de compteur). Une page à part a été faite puis retirée (Léa : « juste il met
   dans Pour ce soir »). **Match du jour pour le rôle animation = seulement le bloc « Pour ce soir »** (`estAnimation`
   dans match-du-jour.js : ne charge que matchs + notes) : il voit toutes les notes du match (Régie comprise), en
   ajoute (info / tâche + fichiers), supprime les siennes pas encore faites, ne coche pas « fait ». Régie / admin :
   inchangé (tout). RLS 51 : notes_match + storage `notes/%` pour animation. Menu : Match du jour visible pour animation.
0-octodecies. **Matchs Ladies (13.10.2026, validé par Léa ; migration 52 à exécuter sur les deux bases, pas encore
   testé)** : la Régie fait aussi les matchs Ladies ; aucun visuel ne change, il faut surtout le run of show. Type de match
   `ladies` (calendrier : import détecté « Ladies / Women / Frauen / Dames / SWHL », ou type choisi à la main).
   **Menu Jour de match → UNE entrée « Ladies »** (Léa : pas deux entrées) → `match-du-jour.html?ladies=1` avec deux
   onglets en haut (`ongletsLadies` dans app.js) : **Match du jour** (le match + « Pour ce soir », rien d'autre) et
   **Run of show** (`run-of-show.html?ladies=1`). `modeLadies()` / `matchsDuMode()` : en mode Ladies seulement les
   matchs Ladies, sinon **jamais** (Match du jour NL, Run of show NL, Par match, demandes, + Ajouter un sponsor).
   Modèle « Ladies 26/27 » (38 éléments transcrits de la capture, FO 14:45 ; dans la feuille, le Shootout disait
   « avant début overtime » : mis « avant début shootout »).
   **Migration 53** (même jour, « statement timeout » à l'import des matchs Ladies) : `importer_matchs` ne met plus à
   jour un match du même jour que s'il est de la même famille (avant : un match Ladies aurait REMPLACÉ le match NL du
   même jour ; l'erreur a tout annulé) ; Ladies numérotés à part (1001… → affiché « L1 ») ; `tg_match_passages` :
   renumérotation = seulement les diffusions qui dépendent encore du numéro, rien pour CHL / Ladies.
0-novemdecies. **Espace Digital (16.10.2026, « vasy » de Léa ; migration 55 à exécuter sur les deux bases, pas encore
   testé)**. Léa gère aussi le digital (avant : Airtable), toujours reçu du Sponsoring par **la même demande**. 3 produits
   `espace = 'digital'` (catégorie Digital) : **Programme de match** (matchs cochés + page pleine / demi-page, alerte
   au-delà de **3 pubs par programme**, quelle que soit la taille), **Bannière app** (du … au …), **Parrainage joueur**
   (joueur choisi dans `joueurs` = contingent 26/27 du site, toute la saison ; cases Vidéotron / App / Site / Programme).
   Ajouter = RPC `traiter_digital` → `digital_elements` (programme : un par match ; `fait` jsonb = cases « c'est mis » ;
   retrait → `statut = retire` + case « Enlevé ») ; **aucune diffusion / passage**. Page `digital.html?vue=programme|app|parrainage`
   (« À ajouter » = carte de traitement de traitement.js). Invisible pour la Régie : fiches, onglets, Match du jour, Par
   match. Qui voit : `profiles.espaces` (admin + Sponsoring = `{regie,digital}`), menu « Digital » filtré. Pas de date
   limite pour le programme (question restée sans réponse). **Plus tard** : tuiles d'accueil + choix de l'espace.
   **« + Ajouter » sans demande** (même jour, Léa : « pour aller plus vite ») : bouton en haut de chaque page Digital
   (Régie / admin) → `js/ajout-digital.js` : sponsor (liste ou nouveau), questions du produit, fichiers
   (`digital/<groupe>/…`, aussi dans le dossier du sponsor), remarque ; insère directement dans `digital_elements`.
   Match du jour : lien « N autres demandes en cours » **retiré** (Léa, 16.10.2026 : pas besoin).
   **Migration 56** : 6 parrainages actuels (capture Airtable : Solsystems 39, Kingnature 37, Laiterie-Fromagerie
   d'Arconciel 97, Net26 23, Marmy 9, HKM 93 ; lignes 1-5 de la capture pas reçues) + colonne `digital_elements.commentaire`
   (colonne « Commentaire » modifiable sur place, Régie / admin, à part de la remarque du Sponsoring).
   **Migration 57** : pubs actuelles du Programme de match (capture Airtable : Balmat, Rouvinez, Arconciel sans format,
   BSH, Bellarena « jusqu'au 7 nov » = chaque match de saison jusqu'au 07.11 ; « Ajouté » → case cochée ; visuels pas
   repris). Date sans match au calendrier → erreur, rien importé. 56 et 57 exclues de `installation_base_test.sql`.
0-vicies. **Lettre des slides (19.10.2026, option A de Léa ; migration 58 à exécuter sur les deux bases, pas encore
   testé)** : comme Airtable (« A Golden », « B Golden »…), `lignes_vendues.slide` (A, B…). Fiches Slides Young Dragons /
   Ladies : colonne « Slide » (liste, Régie / admin), liste groupée par slide avec titre « Slide A · 4 / 4 logos » (⚠ si
   plus que `logos_par_slide`), puis « À placer » (nouveau sponsor sans lettre) ; flèches ↑ ↓ dans la même slide.
   Migration générée par `node outils/lettres-slides.mjs` depuis les CSV Airtable (même nettoyage des noms que
   l'import ; ne remplace pas une lettre déjà choisie). Proposé, pas fait : la lettre dans « À mettre dans Canva ».
0-unvicies. **Durées des produits (20.10.2026, option A de Léa ; migration 59 à exécuter sur les deux bases, pas encore
   testé)** : fiche d'un produit `temps` → encadré « ⏱ Au prochain match : 12:40 / 17:00 » + barre (verte, orange ≥ 90 %,
   rouge au-delà) ; total = passages du prochain match (CHL compris, pas Ladies) × durée (vidéo, sinon `duree_s`)
   + slides + intercalaire ; « N sans durée » signalé. **Durée à disposition** (`capacite_s`) modifiable par les
   **admins** (✏️ sur la fiche ; aussi dans « Modifier le produit », Régie comprise). Colonne **Durée** : lue dans la
   vidéo = lecture seule (🎬), sinon saisie par la Régie (même règle dans le détail). **Intercalaire** (migration 59,
   `produits.intercalaire_nom / intercalaire_s`) : Anneau LED = « fond_Transparent.png » 5 s **après chaque sponsor**
   (playlist Colosseo de Léa), ligne grise dans la liste + compté dans le total ; admin : « ✏️ Après chaque sponsor ».
   LED 3M / 6M d'1:00 dans la playlist de l'Anneau LED : pas compris (Léa ne sait pas), pas géré.
   **Play Count** (migration 60) : comme Colosseo, `duree_s` = UN passage, `occurrences` = passages par match (colonne
   Durée « 15 s × 2 », × modifiable par la Régie) ; FRAPP et La Liberté 15 s × 2, ITS 10 s × 1. Comparaison
   playlist Colosseo (74 lignes, 20.10.2026) ↔ feuille Airtable LED match : mêmes 37 éléments dans le même ordre ;
   visuels « -SA » / « -SB » (BCF, BATR, TCS) et LED_3M_1A / 1B = probablement 2 versions qui alternent (pas renommés). Timings exacts des
   produits : Léa les donnera → les mettre en base (`capacite_s`). Lenteur (20.10.2026) : supabase-js fixé en 2.118.0 ;
   capture réseau = fiche ~1,9 s sans cache, base 65–200 ms/requête → OK ; Léa refuse d'alléger menu / Match du jour.
0-duovicies. **Sauvegarde (21.10.2026, option B de Léa ; pas de migration, pas encore testé)** : Supabase gratuit = aucune
   sauvegarde récupérable. Bouton **« 💾 Sauvegarde »** en bas du menu (admin seulement) → `js/sauvegarde.js` : ZIP avec un
   CSV par table (« ; », BOM, pour Excel) + `sauvegarde.json` (tout, pour restaurer) + LISEZMOI.txt (nb de lignes) ;
   pagination triée par clé ; tables absentes notées. **Pas les fichiers du Storage.** Rappel « à faire » à côté du bouton
   si la dernière sauvegarde de CE navigateur (localStorage `derniere-sauvegarde`) a plus de 7 jours. Refusé / écarté :
   sauvegarde auto par GitHub Actions (dépôt de l'entreprise, droits / IT) ; plan Pro Supabase = option pour plus tard.
   Lenteur des fiches (20.10.2026) : requête `passages` de la durée totale retirée (calcul sur la page) ; verrou de
   session supabase-js par onglet (`verrouOnglet` dans app.js : un onglet en veille bloquait les autres).
0-trevicies. **Vidéo par match / Spot chef (21.10.2026, accord de Léa « on peut tenter » ; migration 64 à exécuter sur
   les deux bases, pas encore testé)** : la vidéo du chef (Leguriviera) change à chaque match et arrive le jour même, par
   le **Sponsoring**. Diffusion en `regle_rotation = 'par_match'` (64 : la ligne « Spot chef » de la Pub pause tiers) →
   une vidéo par match (`assets.match_id`, choisie par `choisir_asset`). RPC `deposer_video_match` (security definer,
   Sponsoring / Régie / admin, seulement une ligne par_match et un de ses matchs ; valide tout de suite grâce au réglage
   de transaction `outil.depot_video_match` lu par `tg_asset_avant` ; aussi dans le dossier du sponsor). Front
   `js/video-match.js` : carte « 🎬 Spot chef · Leguriviera · ⏳ vidéo pas encore reçue / ✓ reçue » + zone de dépôt ; en
   haut de **Demandes** (prochain match) et dans **Match du jour** (match affiché, dépôt Régie). Seulement les lignes
   « au match » (lignes_matchs). Remplace l'idée en attente « Vidéo du chef » du point 0-octies.
   Autres changements du 21.10 : dossier sponsor = aussi les produits Digital (en cours + retirés / terminés) ; joueurs
   déjà parrainés retirés de la liste de la demande (sauf ceux du sponsor) et grisés dans « + Ajouter » ; plus d'écoute
   temps réel sur Demandes (rechargement au retour + 60 s), run of show en direct seulement onglet affiché.
   ⚠ Lecture du graphique CPU de Supabase : la ligne grise en haut = part INUTILISÉE ; l'utilisation = lignes de
   couleur en bas (CPU bas, ~3 %). La lenteur des fiches n'est donc pas le CPU ; cause encore à confirmer (capture
   Network demandée ; connecteur MCP Supabase en lecture seule proposé).
0-quattuorvicies. **Réseaux sociaux (22.10.2026, plan validé par Léa ; migration 65 à exécuter sur les deux bases, pas
   encore testé)** : 4e produit Digital « Réseaux sociaux ». À chaque match, des **types de posts** (table `types_posts` :
   GAMEDAY, MVP, STATISTIQUES, FIN DE TIERS, LINEUP, réglable), chacun avec un sponsor ou libre ; vendu **à la saison**
   (élément sans match = tous les matchs de saison / playoffs ; Alloboissons GAMEDAY, Rouvinez MVP repris par la 65) ou
   pour certains matchs. Demande : posts cochés + saison / matchs + logo (`demandes_produits.types_posts`) ;
   `traiter_digital` crée un élément par type (× match). Page `digital.html?vue=reseaux` : carte par match, post →
   sponsor (⚠ 2 sponsors), logo, commentaire. **Pas de case « Publié » ni de lien** (retirés par Léa le même jour).
   Traité par une personne **hors Régie** : pas dans Match du jour ; accès **`profiles.espaces` contient 'reseaux'**
   (admins l'ont par la 65) → menu Digital / Réseaux sociaux seulement si pas l'espace digital.
   **Mathys, community manager (30.10.2026, option A de Léa ; migration 74 à exécuter sur les deux bases, pas encore
   testé)** : rôle `sponsoring` + `profiles.espaces` = `{regie,digital,reseaux}`. `gere_reseaux()` : sur le produit Réseaux
   sociaux seulement, « + Ajouter », traiter les demandes (`peutModifier` dans digital.js), commentaires, créer un sponsor ;
   pas de suppression de demande / fichier (`sansSuppression`, carte de traitement). Jeux app : Léa. Le Sponsoring passe par
   la demande. La 74 interdit aussi de modifier ses propres `espaces` (seul un admin).
   Posts déjà pris **à la saison** par un autre sponsor : grisés dans la demande et « + Ajouter ».
   **Onglet « App » unique** (même jour, Léa) : menu Digital → « App » ; dans la page, sous-onglets « Bannières » /
   « Jeux app » (`dans: 'app'` dans VUES de digital.js). Les 2 produits restent séparés dans la demande.
   **Jeux app (produit renommé à la demande de Léa, ex « Jeux et onglets app » ; même jour, option A de Léa ; migration 66)** : 5e produit Digital, même mécanisme que les
   Réseaux sociaux (`listeDigital(vue)` dans app.js : reseaux → liste 'reseaux', jeux → liste 'app' ;
   `types_posts.liste`) : Jeu MVP, Pronostics, Quiz, Sondage (+ d'autres onglets à ajouter, Léa n'a plus la liste) ;
   saison ou certains matchs ; Rouvinez = Jeu MVP à la saison (en plus de son post MVP). Page `digital.html?vue=jeux`
   (= vueReseaux), 66 patche `traiter_digital` (« jeux% » traité comme réseaux).
0-quinvicies. **Visuels manquants (26.10.2026, option B de Léa ; migration 67 à exécuter sur les deux bases, pas encore
   testé)** : diffusions importées d'Airtable sans visuel (ex. Garage Klaus · Sponsor du match). En haut de **Demandes**,
   bloc replié « ⏳ N visuels manquants » (`js/visuels-manquants.js`) : diffusion en cours, produit actif hors Digital,
   pas club / ligue, pas `par_match`, **seulement les diffusions « au match » avec un match à venir** (Léa : pas les
   diffusions à la saison, déjà dans Colosseo), **sans visuel valide / à valider**
   ou avec `visuel_attendu`. Dépôt direct (Sponsoring / Régie / admin) → RPC `deposer_visuel_manquant` : asset validé
   tout de suite (`outil.depot_video_match`), durée / son repris, dossier du sponsor, et si la diffusion passait déjà
   (match passé prévu / diffusé) → tâche « Pour ce soir » au prochain match (sinon le ➕ de Match du jour le montre).
   **Migration 68 (27.10.2026)** : **Sponsor du match = vidéo vidéotron + anneau LED complet facultatif, comme la Pub
   pause tiers** (Léa) : produit passé en support « Vidéotron » + `lie_a_produit_id` = « Anneau LED couplé » (demande :
   son, avec / sans anneau, visuel de l'anneau). Visuels manquants : 2e zone « anneau LED » quand la diffusion a un
   anneau couplé sans visuel (`anneauManquant`) ; la RPC (redéfinie dans la 68) nomme le produit de base, jamais le
   produit technique. La 68 crée l'anneau couplé des Sponsor du match à venir de **Téléverbier** (match du 30.10).
   **Migration 69 (même jour)** : plusieurs fichiers d'un coup dans chaque zone ; chaque fichier reçoit sa version
   (`p_variante` : FR / DE devinés du nom, sinon V1, V2…) sinon le dernier archiverait les autres ; un seul fichier =
   sans version. Ancienne signature de la RPC supprimée. Tâche « Pour ce soir » pas répétée pour la même diffusion.
   **Migration 70 (même jour, Léa : Solsystems restait sur Jamiro Reber)** : Digital, une demande « Suppression » traitée
   **supprime** le produit — bouton « Supprimer le produit » (ex « Retirer ») OU « Marquer comme traitée » (trigger
   `demande_suppression_traitee` → `retirer_digital_demande`) ; les pages Digital ne chargent plus que `statut = actif`
   (plus de « retiré : à enlever » ni de case « Enlevé partout ») ; historique = dossier du sponsor (« Retiré »).
   Suppressions déjà marquées traitées rattrapées par la 70.
   **Migration 71 (même jour, AHG Cars · Angles match V1 / V2 / V3)** : cycle des versions (3 ou plus) = on part de la
   version choisie et on CONTINUE dans l'ordre (V2 → V3 → V1), avant : choisie en tête puis les autres (V2, V1, V3).
   Corrigé dans `langue_un_match_sur_deux` et `ordreVersions` (demande.js, versions triées V1, V2…). AHG : V2 au
   27.10. Si une version n'a plus de visuel validé, `choisir_asset` prend le dernier validé (V3 au lieu de V2) : la 71
   remet en service le visuel archivé et liste les visuels validés de chaque diffusion à 3 versions ou plus.
   Vraie cause (même jour) : la fiche calculait la version du prochain match sur TOUS les matchs de saison (V2),
   la base (`choisir_asset`) sur les matchs de la diffusion (V3) → choisir V2 ne déclenchait rien. Le détail affiche
   maintenant la version du passage (`afficherVersionPrevue` dans produit.js). **Migration 72** : toutes les
   diffusions à 3 versions ou plus remises dans l'ordre V1 → V2 → V3… (ECAB était V2 → V1 → V3 → V4), version du
   prochain match gardée. Léa : cycle affiché « V2 → V3 → V1 » = à partir du prochain match (ça l'a troublée).
   **Migration 73** (dernière vraie cause, « parfait » de Léa) : V1 / V2 / V3 avaient le même nom de visuel →
   `langue_un_match_sur_deux` réutilisait le même asset pour chaque version (il ne restait que V3). Corrigé (un asset
   déjà pris n'est pas réutilisé) + chaque version du cycle sans visuel validé en reçoit un (sans fichier).
0-sexvicies. **Déplacer un sponsor LED 3M / 6M (16.11.2026, Léa : ce qui passe sur la LED 3M ≠ ce qui est noté ;
   migration 75 à exécuter sur les deux bases, pas encore testé)** : détail d'une diffusion LED (Régie / admin), liste
   « Emplacement » (par anneau, avec qui occupe chaque place) → RPC `deplacer_emplacement(ligne, emplacement)` :
   libre = il y va (ancienne place → Banner HCFG) ; occupé = **échange** ; LED 6M = 2 emplacements qui se suivent
   (on choisit le 1er), bande 6M seulement ; refus : réservé club, 3M sur la moitié d'un 6M. Rien dans Match du jour
   (correction de l'outil, Colosseo reste la référence).
0-septvicies. **« Marquer comme traitée » REMPLACE « Ajouter » (23.11.2026, Léa) : le bouton du bas de la demande est retiré ; sur chaque produit (carte de traitement) le bouton principal s'appelle « ✓ Marquer comme traitée » et fait l'action (ajouter / nouveau visuel / retirer, titre au survol). Avant : doublon avec « Ajouter », ses collègues ne
   faisaient que ça)**. Cas JPF · Sponsor du match puis Red Bull : demandes marquées traitées (surtout par le compte
   « Digital ») sans « Ajouter » → rien dans l'outil, disparues de Match du jour, pas d'« Enlever » ensuite. **45 demandes**
   dans ce cas (liste du 23.11) : requête de contrôle donnée à Léa (sponsor sur la fiche ? visuel mis après la demande ?
   diffusion arrêtée ?) → migration à faire qui rouvre seulement celles « À FAIRE ». Une demande est traitée quand chaque
   produit a été fait avec son bouton. Match du jour : demande marquée traitée sans ajout = affichée grisée « ✓ Demande
   traitée » (Léa : « mets juste Demande traitée ») ; détail de la demande : « ✓ Demande traitée ».
   **Règle de Léa : tout ce qui est fait reste affiché, grisé / barré ; rien ne disparaît.**
0-ter. ✅ **Hébergement passé sur Cloudflare Pages (02.10.2026, déploiement auto à chaque push testé OK par Léa)**. Ancien point : **Netlify gratuit bloque les déploiements** (30.09.2026 : crédits épuisés ; 2 sites reliés au même dépôt =
   2 déploiements par push). Léa teste d'abord sur le site actuel ; **plus tard** : passer le site de test (puis
   peut-être le vrai) sur **Cloudflare Pages** (recommandé) ou plan payant. En attendant : regrouper les push.
   Recette des tests (page claude.ai, commentaires + export) : https://claude.ai/artifact/AKvYKr63XcgFcWQF76MMbQ
1. **Remarques Régie / admin + case « Validé » + détail au clic** (fait le 26.09.2026, migration 16, pas encore
   testé) : demander à Léa si c'est bon. Page Action scenes (28.09.2026) : rangées cliquables → fiche de la scène
   avec le détail ouvert (`produit.html?id=…&ligne=…`, retour vers la page Action scenes ; fermer le détail ✕ /
   Échap / clic à côté, ou « Retirer », ramène à la page Action scenes), état À l'écran /
   Désactivé / visuel attendu à la place des anciens badges.
3. **Anneau LED à vérifier par Léa** (26.09.2026) : comparer la fiche **Anneau LED** (bandeaux pendant le match,
   importés de la feuille « LED match ») et les anneaux de la **Pub pause tiers** avec ce qui tourne
   **actuellement dans le système de diffusion (Colosseo)** : sponsors, visuels, durées, ordre. Lui demander le
   résultat et corriger ce qui ne correspond pas.
4. **Fiche Pub pause tiers** (pas encore testé) : colonne Anneau LED = oui / non. Demander une capture à Léa.
5. **Dossiers sponsors** (28.09.2026) : migration 19 exécutée ? page testée (liste, dossier, ajout d'un document) ?
7. **Match du jour** (28.09.2026) : migrations 20, 21, 22 exécutées ? Page testée sur un vrai match ? Ce qui manque
   ou ce qui est en trop pour la Régie (ordre des blocs, wording, son d'abord, slides) ?
6. Colonne « Visuel écran » de la liste d'un produit : **laissée de côté** par Léa (28.09.2026) ; ne pas relancer
   sauf si elle en reparle (options : « dernier visuel reçu » ou suppression).
2. Vérifier que les migrations **13** (Ajouter = valider le visuel), **14**, **15** (ordre de diffusion), **16**
   (Validé), **17** (anneau de la pause tiers) et **18** (visuel attendu) ont été exécutées, et que l'ordre des fiches correspond à Airtable (nouveaux en bas, « au match » à leur place).

## Le projet

Application web interne qui remplace Airtable (un formulaire + une feuille par produit) pour l'échange
d'infos entre le **département Sponsoring** (vend des produits de visibilité aux sponsors) et la
**Régie** (diffuse : anneau LED, vidéotron, bandes LED, angles, slides de logos…).

- Porteuse du projet : Léa Talon (Régie), admin de l'outil. Elle parle français ; réponds en français.
- Cahier des charges complet (Claude Docs) : https://claude.ai/code/artifact/deecc0db-6e12-4cf6-b96f-06bd15ee4bac
- **Suivi pour Léa (Claude Docs, créé le 20.10.2026)** : https://claude.ai/code/artifact/682b38bf-afd6-4eca-9f9d-34eeb65114cc
  (résumé, migrations à exécuter, ce qui est en place, décisions, idées en attente, journal des mises en ligne).
  Le tenir à jour : à chaque push, une ligne en haut du journal ; nouvelle migration → tableau « À faire ».
- Utilisateurs : Sponsoring, Régie, admin. **Pas de portail sponsor** en V1.
- La diffusion se fait dans **Colosseo**, qui **n'accepte aucun import** : la Régie recopie à la main
  les playlists depuis l'outil. L'outil doit donc rendre cette saisie facile (ordre, noms exacts, changements).

## Stack

- **Supabase** : Postgres, Auth (e-mail + mot de passe), Storage (bucket privé `assets`), RLS, Realtime.
  **Deux projets** (30.09.2026) : **vraie base** `https://qxclmmzmhenudhvaikmp.supabase.co` (en ligne, **Cloudflare Pages** depuis le 02.10.2026) et
  **base de test** `https://euuglujtfyampnymwenz.supabase.co` (données fictives). `app/js/config.js` choisit tout seul :
  **en local (Live Server) = base de TEST** (bandeau orange en bas de l'écran), en ligne = vraie base ; lien en bas du
  menu (en local) « Passer sur la vraie base / Revenir sur la base de test » (localStorage `base-choisie`, bandeau
  rouge sur la vraie base en local). Installer / mettre à jour la base de test : `node outils/installation-base-test.mjs`
  → `supabase/installation_base_test.sql` (toutes les migrations sauf 15 et 23), puis `demo_donnees_test.sql`.
  **Nouvelle migration = à exécuter sur LES DEUX bases** (test d'abord).
  **Site de test en ligne** pour les collègues : tout site dont l'adresse contient « test » (ex. 2e site Netlify
  `…-test.netlify.app`, même dépôt) utilise la base de test (`SITE_TEST`, bandeau orange). ⚠ L'adresse du vrai site ne
  doit jamais contenir « test ». Les collègues ont besoin d'un compte dans le projet de test (Auth séparée).
- **Front** : HTML + CSS + JS vanilla en modules ES, **sans build**. supabase-js v2 importé depuis
  `https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm`. Lancé en local avec Live Server
  (`http://127.0.0.1:5500/app/index.html`).
- Éditeur : VS Code. E-mails transactionnels prévus via le SMTP de Brevo (déjà utilisé au club).

## Structure

```
outil-regie/
├── CLAUDE.md
├── LISEZMOI.md            ← installation, ajout d'un collègue, pages
├── supabase/
│   ├── 01_schema.sql      ← types, tables, fonctions métier, triggers, vues
│   ├── 02_securite.sql    ← profil auto, rôles, RLS, storage
│   ├── 03_donnees_depart.sql ← saison 2026-27, produits, 148 emplacements LED
│   ├── 04_temps_reel.sql  ← realtime sur `demandes`
│   ├── 05_demandes_saison_ou_matchs.sql ← demandes : type_vente, saison_id, dates_matchs
│   ├── 06_calendrier.sql  ← RPC importer_matchs(saison, jsonb), renumeroter_matchs(saison)
│   ├── 07_demandes_details_produits.sql ← demandes_produits : type_vente, dates_matchs, duree_s, remarques
│   ├── 08_produits_au_match.sql ← Sponsor du match (produit + action scene) proposés « au match »
│   ├── 09_demandes_son_anneau.sql ← demandes_produits : avec_son, avec_anneau
│   ├── 10_noms_categories.sql ← catégories renommées (vocabulaire Régie)
│   ├── 11_traiter_demande.sql ← demandes_produits.suite/traite_le/traite_par/ligne_id, RPC traiter_produit(),
│   │                            sponsor_de_demande(), contrat_pour()
│   ├── 12_ordre_produits.sql ← produits.ordre (importance)
│   ├── 13_ajouter_valide_visuel.sql ← traiter_produit() : les visuels sont créés directement « validés »
│   ├── 14_ordre_diffusion.sql ← lignes_vendues.priorite = ordre de diffusion dans le produit (+ trigger : fin)
│   ├── 15_ordre_import_airtable.sql ← (généré) ordre des lignes importées = ordre des feuilles Airtable
│   ├── 16_diffusion_validee.sql ← lignes_vendues.validee (+ validee_le / validee_par)
│   ├── 17_anneau_pause_tiers.sql ← anneau de la Pub pause tiers séparé de l'Anneau LED (produit technique inactif)
│   ├── 18_visuel_attendu.sql ← lignes_vendues.visuel_attendu (+ trigger : enlevé quand un visuel est validé)
│   ├── 19_dossiers_sponsors.sql ← table documents_sponsors (dossier par sponsor) + reprise des fichiers des demandes
│   ├── 20_emplacements_liberes.sql ← v_plan_emplacements : sponsor retiré = emplacement LED libre (Banner HCFG)
│   ├── 21_led_a_l_ecran.sql ← LED 3M / 6M : tout « À l'écran » sauf réservé club / contenu club / désactivé
│   ├── 22_match_du_jour.sql ← passages suivent À l'écran / désactivé (matchs futurs) + table colosseo_fait
│   ├── 23_remise_a_zero.sql ← ⚠ vide les données (sponsors, diffusions, demandes…), garde produits / emplacements /
│   │                           saisons / matchs / comptes ; fichiers du bucket à supprimer à la main (Storage)
│   ├── 24_droits_sponsoring.sql ← Sponsoring = demandes + consultation (RLS)
│   ├── 25_regie_egal_admin.sql ← a_role() : regie et admin ont les mêmes droits
│   ├── 26_notes_match.sql ← table notes_match : infos et tâches d'un match (« Pour ce soir »)
│   ├── 27_comptes_externes.sql ← toutes les adresses e-mail acceptées (comptes créés par un admin)
│   ├── 28_fichier_ajoute_apres.sql ← RPC fichier_ajoute_demande : fichier ajouté après la demande
│   ├── 29_ordre_produits_soiree.sql ← ordre des produits = déroulé de la soirée
│   ├── 30_run_of_show.sql ← run of show (ros_modeles, ros_matchs, ros_lignes) + rôle « animation »
│   ├── 31_run_of_show_rundown.sql ← colonnes du rundown Régie (quand, light, important, sections) + modèle NL
│   ├── 32_formats_produits.sql ← formats du media kit (dimensions, PNG/JPEG/MP4/MOV) + produits.remarque_format
│   ├── 33_supprimer_fichier.sql ← RPC supprimer_fichier(chemin) : mauvais fichier (visuel refusé, ancien revient, visuel attendu)
│   ├── 34_versions_visuels.sql ← FR / DE un match sur deux (choisir_asset, traiter_produit, demandes_produits.rotation)
│   ├── 35_anneau_tous_videotron.sql ← avec / sans anneau LED pour tout le vidéotron + action scenes (« Anneau LED couplé »)
│   ├── 36_versions_anneau.sql ← FR / DE un match sur deux aussi pour l'anneau LED (traiter_produit, rotation_anneau)
│   ├── 37_fichier_a_refaire.sql ← « Fichier à refaire » (fichier pas utilisable) : a_corriger, fichiers_refuses, RPC
│   ├── 38_champions_league.sql ← type de match « Champions League »
│   ├── 39_matchs_plus_rapides.sql ← tg_match_passages : plus de « statement timeout » en enregistrant un match
│   ├── 40_run_of_show_modele_chl.sql ← modèle de run of show « CHL Regular Season 26/27 » (rundown officiel CHL)
│   ├── 41_fichiers_notes_match.sql ← notes_match.fichiers : fichiers joints aux tâches / infos « Pour ce soir »
│   ├── 42_ajouter_sans_demande.sql ← RPC ajouter_diffusion : la Régie ajoute un sponsor sur un produit sans demande
│   ├── 43_run_of_show_chl_gd5.sql ← modèle CHL remplacé par le bon rundown (Game Day 5, HK Nitra)
│   ├── 44_fichiers_travail.sql ← table fichiers_travail : PSD des LED, liens Canva des slides (versions, « à jour »)
│   ├── 45_fusionner_sponsors.sql ← RPC fusionner_sponsors + Verbier fusionné dans Téléverbier
│   ├── 46_recherche_sans_accents.sql ← sans_accent() ; rechercher_sponsors ignore accents et majuscules
│   ├── 47_fritennis.sql ← Restaurant l'Agy → « Fritennis (Restaurant l'Agy) », Pub pause tiers jusqu'au 27.10
│   ├── 48_fritennis_au_match.sql ← Fritennis : Pub pause tiers au match, chaque match jusqu'au 27.10 compris
│   ├── 49_un_match_sur_deux.sql ← un match sur deux (présence + départ, langue FR / DE) réglable par la Régie
│   ├── 50_langue_prochain_match.sql ← RPC langue_au_prochain_match : la Régie choisit la langue du prochain match
│   ├── 51_animation_pour_le_match.sql ← « Pour ce soir » de Match du jour ouvert au rôle animation
│   ├── 52_matchs_ladies.sql ← type de match « Ladies » + modèle de run of show « Ladies 26/27 »
│   ├── 53_import_ladies.sql ← import Ladies séparé des matchs NL (même jour), numéros Ladies à part, moins de recalcul
│   ├── 54_leguriviera_spots.sql ← Leguriviera : versions « Spot chef » / « Spot normal »
│   ├── 55_espace_digital.sql ← espace Digital : produits.espace, joueurs, digital_elements, traiter_digital, profiles.espaces
│   ├── 56 / 57 ← parrainages et programme actuels (Airtable, vraie base seulement) ; 58 lettres des slides
│   ├── 59_intercalaire_anneau.sql ← produits.intercalaire_nom / _s : Anneau LED, fond transparent 5 s après chaque sponsor
│   ├── 75_deplacer_led.sql ← RPC deplacer_emplacement : déplacer / échanger un sponsor LED 3M / 6M
│   ├── 76_format_action_scenes.sql ← Action scenes / Sponsor du match : 1920 × 1080 (tout 16:9 accepté) comme le vidéotron
│   ├── 77_run_of_show_chl_round16.sql ← modèle de run of show « CHL Round of 16 – Return game 26/27 » (heures relatives au face-off, retour à 19:45)
│   ├── 78_rouvrir_demandes_marquees.sql ← demandes marquées traitées sans ajout : la migration fait le travail du bouton (traiter_produit au nom de Léa)
│   ├── 79_anneau_video_match.sql ← Spot chef : anneau LED du match facultatif, déposé avec la vidéo (deposer_video_match p_role)
│   ├── 80_led_comme_ecran.sql ← LED 3M / 6M remises comme les PNG du 26.11 (A-9 media f, C-24/25 Sagérime, C-26 RM Montage, UPCF C-24 retiré)
│   └── 81_run_of_show_chl_01_12.sql ← rundown CHL du 01.12.2026 (FO 19:45) : modèle CHL Round of 16 + run of show du match du jour
├── import-airtable/       ← CSV exportés d'Airtable (une feuille par produit ; liens Airtable retirés)
├── outils/import-airtable.mjs ← `node outils/import-airtable.mjs` : CSV -> supabase/import_airtable_2026-27.sql
│                                (+ import_airtable_annuler.sql) et résumé (sponsors regroupés, lignes ignorées)
└── app/
    ├── index.html / js/connexion.js        ← connexion + mot de passe oublié
    ├── mot-de-passe.html / js/mot-de-passe.js
    ├── demande.html / js/demande.js        ← nouvelle demande
    ├── demandes.html / js/demandes.js      ← file des demandes + détail
    ├── produits.html / js/produits.js      ← liste des fiches produit (+ « demandes à ajouter »)
    ├── produit.html / js/produit.js        ← fiche d'UN produit (?id=…) : « À ajouter » + sponsors du produit
    ├── categorie.html / js/categorie.js    ← une catégorie sur une page (?c=Action%20scenes) : toutes les scènes + sponsor
    ├── match-du-jour.html / js/match-du-jour.js ← « Match du jour » : à faire dans Colosseo + playlist (accueil Régie)
    ├── digital.html / js/digital.js        ← espace Digital (?vue=programme|app|parrainage), comptes avec l'espace Digital
    ├── run-of-show.html / js/run-of-show.js ← run of show d'un match ou d'un modèle (Régie modifie, tous consultent)
    ├── js/ros-calcul.js   ← calcul pur des heures du run of show (testable dans Node)
    ├── js/changements.js  ← calcul pur des changements entre 2 matchs (testable dans Node)
    ├── js/son-video.js    ← son d'une vidéo (piste son MP4 / MOV, muette ou non), lu dans le navigateur
    ├── js/produit-edition.js ← fenêtre « Nouveau produit » / « Modifier le produit » (Régie / admin)
    ├── js/ajout-diffusion.js ← fenêtre « + Ajouter un sponsor » sans demande (fiche produit, Régie / admin)
    ├── js/fichiers-travail.js ← bloc PSD des LED / Canva des slides sur la fiche produit (+ travail-calcul.js, pur)
    ├── js/traitement.js   ← LA carte de traitement d'un produit de demande (fiche produit + détail d'une demande)
    ├── matchs.html / js/matchs.js          ← « Par match » : ventes au match + demandes au match à ajouter, par match
    ├── calendrier.html / js/calendrier.js  ← matchs à domicile (lecture tous ; ajout/import/modif admin)
    ├── sponsors.html / js/sponsors.js      ← « Dossiers sponsors » : liste (avec produits / avec documents / tous)
    ├── sponsor.html / js/sponsor.js        ← dossier d'UN sponsor (?id=…) : ce qu'il a, documents reçus, demandes
    ├── import-dossiers.html / js/import-dossiers.js ← import en masse d'un dossier (un sous-dossier par sponsor), Régie
    ├── js/rapprochement.js ← calcul pur : nom de dossier -> sponsor, nom de fichier -> visuel (testable dans Node)
    ├── img/logo.jpg
    ├── js/app.js      ← client `sb`, exigerConnexion({roles}), menu, LIBELLES, outils (echapper, notifier…)
    ├── js/config.js
    └── css/style.css  ← variables CSS dans :root, classes en français
```

Les fichiers SQL 01 → 12 ont été exécutés **dans l'ordre** sur le projet Supabase (septembre 2026 ; 10–12
vérifiés le 25.09.2026 avec une requête qui teste leurs traces : colonnes / fonctions / valeurs).
13 → 22 exécutés et testés : « tout bon » confirmé par Léa (session suivant le 28.09.2026).
Pour modifier la base, **écrire un nouveau fichier** `supabase/32_….sql` (migration) plutôt que
réécrire 01–04, et donner à Léa les instructions pour l'exécuter dans le SQL Editor.

## Modèle métier (à respecter)

**Quatre familles de produits** (`produits.famille`) :

| Famille | Exemples | Capacité |
| --- | --- | --- |
| `emplacement` | LED 3M (1 emplacement), LED 6M (2 emplacements) | Emplacements physiques de 300 × 80 px ; 74 par bande (3M = anneaux A/B, 6M = C/D) ; 5 NORD-OUEST réservés club par bande. Un 3M vendu peut être placé sur la bande 6M. |
| `slide` | Young Dragons Golden 4 / Active 6 / Honorary 12 / Club de soutien 4 ; Ladies Legend 4 / Ailes 6 / Founders 12 (logos par slide) | Élastique : une slide de plus quand la dernière est pleine. Les slides sont diffusées comme une vidéo dans la « Pub pause tiers » et consomment son temps. |
| `temps` | Anneau LED, Pub pause tiers (vidéotron, **max 17 min**), Angles match (**max 20 min**), LED Sportcafé (1344 × 96), Pub après warm-up, arrêt de jeu, warm-up | Secondes par match |
| `exclusif` | 39 Action scenes, Sponsor du match, Top Ring, Bottom Ring | 1 sponsor par produit et par match |

**Vocabulaire des catégories** (`produits.categorie`, migration 10) : « Anneau LED 3M & 6M » (les bandes LED 3M / 6M),
« Anneau LED » (le produit temps qui passe pendant le match), « LED Sportcafé », « Slides Ladies »,
« Slides Young Dragons », « Vidéotron pub (warm-up, après warm-up, pause tiers, arrêt de jeu) », « Action scenes »…

**Ordre = déroulé de la soirée** (`produits.ordre`, migrations 12 puis **29** du 01.10.2026 ; plus petit = d'abord) :
1 Action scenes, 2 Pub warm-up, 3 Pub après warm-up, 4 Pub pause tiers, 5 Angles match, 6 Anneau LED, 7 LED 3M / 6M,
8 LED Sportcafé, 9 Slides Young Dragons, 10 Slides Ladies, puis 100 pour tout le reste (alphabétique). Toujours trier `order('ordre').order('categorie').order('nom')` ;
une catégorie se place selon son produit le plus important.

**Action scenes** = animations affichées au moment d'une action du match (goal, temps mort, pénalité…).
Un seul sponsor par scène, **en principe pris pour la saison** ; certaines se prennent pour un match
(comme « Sponsor du match »). **Tout produit** peut être pris à la saison ou pour un ou plusieurs matchs :
`produits.mode_vente` ne sert qu'à pré-cocher le choix dans la demande (`match` = « Seulement certains matchs »).

Autres règles décidées :

- Vente **à la saison** (tous les matchs à domicile, playoffs en option, matchs ajoutés plus tard inclus)
  ou **par match** (matchs cochés). Contrats pluriannuels possibles (`saison_debut_id` → `saison_fin_id`).
- Capacité dépassée = **alerte, jamais de blocage** (vue `v_alertes`).
- Ordre des playlists : **spots avec son d'abord** (contrainte technique), puis ordre manuel de la Régie.
- **Ordre de diffusion dans un produit** = `lignes_vendues.priorite` (migrations 14 + 15) : les diffusions
  importées reprennent **la position de leur ligne dans la feuille Airtable** (15, généré par le script d'import ;
  les « au match » de la Pub pause tiers gardent leur place dans la feuille, les anneaux couplés passent après la
  feuille LED match) ; tout ce qui est ajouté hors import va **en bas**, dans l'ordre d'ajout (trigger `lignes_priorite`).
  **Jamais trier les sponsors par ordre alphabétique** dans les listes d'un produit (erreur corrigée le 26.09.2026).
  **Flèches ↑ ↓** (09.10.2026, choix de Léa ; même style que le run of show) dans la colonne N° de la fiche produit (Régie / admin, pas les LED) :
  échange avec la voisine **dans le même groupe** (Pub pause tiers : les 4 groupes son / anneau restent), puis toute la
  liste est renumérotée `priorite` = 10, 20, 30… Match du jour suit cet ordre. Détail d'une diffusion : son et durée
  modifiables par la Régie (même jour).
- Plusieurs visuels par ligne avec `regle_rotation` (unique / alterner / equilibrer / par_match / par_langue).
- Couplage vidéotron ↔ anneau selon le produit de base (`lie_a_produit_id`, `ligne_couplee_id`).
  **L'anneau de la Pub pause tiers ≠ le produit « Anneau LED »** (bandeaux pendant le match, feuille « LED match »).
  Il est **compris dans la Pub pause tiers** (migration 17) : ligne couplée rattachée au produit technique
  **inactif** « Anneau LED pause tiers » (invisible : menu, produits, formulaire, Par match) ; ses visuels
  s'affichent sur la fiche Pub pause tiers. Colonne « Anneau LED » = **simplement oui / non** (décidé le 26.09.2026).
  Détail d'une ligne : liste des visuels (vidéo écran + anneau). **Pas de bloc « Ce qui passe » ni de saisie du nom
  du visuel dans l'outil** (essayé puis retiré le 28.09.2026) : **Colosseo est la seule référence de ce qui passe** ;
  recopier les visuels dans l'outil = double saisie et risque de décalage. L'outil garde ce que le Sponsoring
  envoie (demande + fichiers) et ce que la Régie doit faire.
  **Slides dans la fiche Pub pause tiers** : 7 lignes calculées (bleues, lecture seule, en bas, ordre Airtable :
  YD Golden, Active, Club de soutien, Honorary, Ladies Legend, Ailes, Founder) = logos **à l'écran** des fiches
  Slides → nb de slides × `duree_par_slide_s` (5 s, à confirmer) ; clic = fiche Slides.
  **Pub pause tiers = 4 cas** : vidéotron avec/sans son × avec/sans anneau LED. Dans la demande, le Sponsoring
  choisit obligatoirement le son (toutes les pubs vidéotron) et l'anneau (produits avec `lie_a_produit_id`).
- Suspension temporaire d'une ligne (météo, trop de pub) sans toucher au contrat.
- **Sponsors « au match » dont tous les matchs sont passés** (30.09.2026, validé par Léa) : quittent la liste principale
  de la fiche produit → section repliée **« Matchs passés »** en bas (historique, cliquable) ; masqués sur la page
  Action scenes. Rien n'est effacé. Match du jour les propose déjà à « Enlever » au match suivant (cocher Fait).
- **Retirer un sponsor d'un produit sans demande** (28.09.2026) : bouton « Retirer de ce produit… » dans le détail
  d'une ligne (Régie / admin, confirmation) → `statut = 'termine'`, `date_fin = aujourd'hui` (ligne + anneau couplé) ;
  disparaît des listes, reste dans l'historique. Pas de suppression réelle (réservée à l'admin en base).
  Pas encore de moyen de le remettre depuis l'outil.
  **LED 3M / 6M** : un emplacement existe toujours ; retirer le sponsor = l'emplacement **redevient libre (Banner
  HCFG) et à vendre**. Migration 20 : `v_plan_emplacements` ignore les lignes annulées / terminées **et** celles dont
  la `date_fin` est passée (retrait par demande « Suppression ») ; corrige aussi le doublon (ligne « libre » + nouveau
  sponsor) qu'on avait avec l'ancienne vue quand un emplacement était revendu.
  **Liste des fiches LED 3M / 6M = par emplacement** (28.09.2026, comme Airtable) : tous les emplacements de la bande
  dans l'ordre (anneau, position) ; sponsor du produit (rangée cliquable ; **une LED 6M = 2 rangées au même nom**, une par emplacement, décidé
  le 28.09.2026 ; les 2 rangées se mettent à jour ensemble),
  **« Banner HCFG » (libre)** sinon, « réservé club », ou sponsor d'un autre produit (ex. LED 3M sur la bande 6M :
  chargé dans `etat.autres`, rangée normale et cliquable avec un badge du produit ; `trouverLigne(id)` cherche dans
  les deux listes).
  En fin de fiche 3M : « LED 3M placées sur la bande 6M » puis « À placer ». Compteur « N Banner HCFG libres ».
- **État d'une diffusion = 3 informations seulement** (décidé le 26.09.2026, pour éviter la confusion
  case « Validé » / badge « programmé ») : **À l'écran / Pas à l'écran** (`validee`, migration 16 = « Validation
  saison 26/27 » d'Airtable), **⏸ Désactivé** + motif (`suspendue`, `motif_suspension`), **⏳ visuel attendu**
  (`visuel_attendu`, migration 18 ; l'ancien visuel passe en attendant ; s'enlève tout seul quand un visuel est
  validé). Dans la fiche produit : **une seule colonne « État »** (case + libellé), plus de colonne « Statut »
  technique ni de badges « validé / programmé » sur les visuels (seulement « à valider » quand il faut agir).
  Régie / admin : case À l'écran et **Remarques** (`consignes`) modifiables sur place ; **clic sur une ligne** =
  détail (État : À l'écran, Nouveau visuel attendu, Désactiver… / Réactiver ; visuels écran + anneau ; remarques ;
  matchs, emplacement, origine).
- Contenu club (HCFG, Banner) et ligue (National League…) = sponsors avec `origine` club / ligue.
- Tout le monde en Régie peut traiter les demandes et valider les fichiers. Pas de preuve photo exigée,
  mais il faut un **export de ce qui a été diffusé par match**.
- Produits hors Airtable (speaker, glace…) : **hors périmètre** (pas gérés par la Régie).
- **Champions League** (05.10.2026, migration 38 à exécuter sur les deux bases, pas encore testé) : type de match
  `champions_league` (calendrier : ajout manuel, import détecté « CHL / Champions (Hockey) League », type modifiable
  dans l'aperçu de l'import). **Ce qu'on affiche en CHL ≠ saison** (Léa) : un sponsor « à la saison » n'y passe pas
  (`matchs_de_ligne` ne prend que « saison » + playoffs si inclus) ; seuls les produits vendus pour ces matchs y
  passent. Match du jour : un match CHL se compare au match CHL précédent, les autres sautent les CHL.
  **Playoffs** (Léa, même jour) : même playlist que la saison + des produits en plus → **à voir plus tard**.
  **Migration 39** (même jour, « statement timeout » en enregistrant un match CHL) : `tg_match_passages` régénérait
  les passages des 600+ diffusions saison à chaque match ajouté ET à chaque match renuméroté ; maintenant :
  renumérotation seule → seulement `un_match_sur > 1` / rotation ; CHL / amical → rien ; playoffs → `inclut_playoffs`.
  Ajouter / modifier un match de SAISON recalcule encore toutes les diffusions saison (à surveiller si ça coupe).
- **Répartition des rôles (décidé le 25.09.2026)** : c'est le **Sponsoring** qui précise ce qu'il faut diffuser
  (durée, nombre de passages, son, consignes…) dans sa demande. La **Régie ne gère pas les contrats** : on lui
  envoie ce qu'il faut afficher pour la saison. Le contrat reste un conteneur technique créé **automatiquement**
  (invisible à l'écran). Traiter une demande côté Régie = vérifier, placer sur les bandes LED, valider les fichiers.

## Base de données — points clés

- Tables : `profiles`, `saisons`, `matchs`, `produits`, `emplacements`, `sponsors`, `contrats`,
  `demandes`, `demandes_produits`, `lignes_vendues`, `lignes_matchs`, `lignes_emplacements`,
  `assets`, `passages`, `journal`.
- `passages` = une ligne vendue × un match ; **générés automatiquement** par `generer_passages(ligne)`
  (triggers sur lignes, lignes_matchs, contrats, matchs, assets). Ne jamais les créer à la main côté front.
- `assets` : version auto, contrôle auto (`conformite` jsonb : dimensions, format, durée, poids),
  seule la Régie/admin peut passer à `valide`/`refuse` (motif obligatoire), l'ancienne version est archivée.
- Une ligne passée à `vendu` devient `fichiers_attendus` → `a_valider` → `programme` selon ses fichiers.
- Vues (security_invoker) : `v_diffusions` (tout à plat), `v_capacite`, `v_alertes`,
  `v_preparation_colosseo` (ordre de saisie + colonne `changement`), `v_colosseo_retraits`, `v_plan_emplacements`.
- RPC : `rechercher_sponsors(q, nb)` (pg_trgm + alias), `renouveler_contrats(ids[], saison)`,
  `traiter_produit(p_demande, p_produit, p_suite, p_options)` avec suite = ajoute / visuel / retire / ignore
  (tout ou rien pour UN produit : sponsor repris par nom ou créé via `sponsor_de_demande`, contrat via
  `contrat_pour(sponsor, saison)`, ligne + ligne Anneau LED couplée si « avec anneau », lignes_matchs depuis les
  dates, emplacements, assets à valider ; marque le produit traité ; **demande → traitée quand tous ses produits
  sont traités**).
- Fichiers des demandes : bucket `assets`. **Par produit** : `demandes/<demande_id>/<produit_id>/<role>__<nom_sûr>`
  avec role = `visuel` (vidéo vidéotron, logo, visuel…) ou `anneau` (visuel anneau LED d'une Pub pause tiers
  « avec anneau »). Facultatifs à la demande (« Fichier à venir »). Autres fichiers (charte, zip) :
  `demandes/<demande_id>/<nom_sûr>`.
  Au traitement, les `assets` **pointent vers ces mêmes fichiers** (`storage_path` = chemin de la demande, pas de copie).
  Visuels déposés plus tard directement sur une ligne (à venir) : `<sponsor_id>/<ligne_id>/<fichier>`.

## Sécurité

- Rôles dans `profiles.role` : `sponsoring`, `regie`, `admin` ; `null` = compte en attente (ne voit rien).
- Inscription publique désactivée : les comptes sont créés par un admin (Authentication > Users).
  **Toutes les adresses acceptées depuis la migration 27** (décidé par Léa le 30.09.2026 : comptes pour des
  personnes hors club) : `handle_new_user` ne filtre plus le domaine, la page de connexion non plus. Garde-fous :
  inscription publique **désactivée** dans les deux projets (Authentication > Sign In / Providers) + nouveau compte
  **sans rôle** (ne voit rien) tant qu'un admin ne l'a pas activé.
- Lecture : tous les membres. **Sponsoring = faire des demandes et consulter** (décidé par Léa, migration 24) :
  écrit seulement `demandes`, `demandes_produits`, fichiers du stockage et `documents_sponsors` de ses demandes.
  Sponsors, contrats, diffusions (lignes, matchs, emplacements), visuels, dépôt dans un dossier sponsor : Régie + admin.
  **Régie = admin : mêmes droits** (décidé par Léa, migration 25 : `a_role` traite regie et admin comme
  interchangeables) ; référentiels (produits, emplacements, saisons, matchs / calendrier) et suppressions aussi pour la Régie.
  Les deux rôles restent distincts à l'affichage.
  À l'écran, toute action de modification est derrière `estRegie` (regie / admin).
- Helpers SQL : `mon_role()`, `est_membre()`, `a_role(...)`. `auth.uid()` est null dans le SQL Editor
  (c'est ce qui permet d'y nommer un admin).
- Ne jamais utiliser ni demander la clé `sb_secret_…` / service_role côté front.

## Conventions de code

- Noms en **français** (tables, colonnes, fonctions, variables, classes CSS), sans accents dans les identifiants.
- Une page = un fichier HTML + un module JS ; logique commune dans `app.js`. Chaque page protégée
  commence par `await exigerConnexion({ roles: [...] })`.
- Toujours échapper le texte venant de la base avec `echapper()` avant de l'injecter en HTML.
- Messages d'erreur clairs en français pour l'utilisateur ; libellés des enums dans `LIBELLES`.
- Mise en page responsive (390 px de large sans défilement horizontal).
- Navigation : **menu latéral gauche** (`MENU` dans `app.js` : rubriques avec un titre et les onglets dessous,
  compteur « à traiter » / « questions en attente » ; tiroir derrière ☰ sous 860 px). Ajouter une page = ajouter
  un lien dans `MENU`. Rubrique « Produits » : « Vue d'ensemble » + **une entrée par produit** générée par
  `menuProduits()` (sous-menus dépliables par catégorie, lien direct si la catégorie n'a qu'un produit, compteur
  « à ajouter » par produit, catégorie de la page ouverte dépliée). Le tout est dans « Tous les produits (N) »,
  **replié par défaut** (ouvert sur produits.html / produit.html, sinon dernier choix gardé en localStorage),
  avec le total « à ajouter » visible même replié. Catégories dans `CATEGORIES_UNE_PAGE` (aujourd'hui « Action
  scenes ») : **une seule entrée** vers `categorie.html` (tableau de toutes les scènes, filtre toutes/vendues/libres),
  aussi une seule carte dans la vue d'ensemble ; chaque scène reste cliquable vers sa fiche (pour « Ajouter »).
- **Fiches produit en onglets = la façon d'ouvrir les produits** (01.10.2026 : Léa remplace « Vue d'ensemble » par les onglets ; menu Produits → « Fiches produit », compteur à ajouter ; lien « ← Tous les produits » retiré sauf retour Action scenes ; produits.html reste accessible mais n'est plus dans le menu). Historique : **variante à tester (28.09.2026) : fiches produit en onglets**, comme les feuilles d'un classeur Excel. Menu Produits
  → « Fiches en onglets » (`produit.html` sans id = dernier onglet ouvert, gardé en localStorage `dernier-onglet`,
  sinon le premier produit). Barre `ongletsProduits(zone, { produit | categorie })` dans `app.js`, en haut de
  `produit.html` et `categorie.html`, **sous le titre**, onglets grands et bien visibles (demandé par Léa), collante sur ordinateur : un onglet par produit dans l'ordre d'importance,
  petit écart entre catégories, Action scenes = un seul onglet, compteur « à ajouter ». L'ancien menu dépliant
  « Tous les produits » est gardé en attendant le choix de Léa (garder l'un, l'autre ou les deux).
- Identité visuelle (25.09.2026) : **bleu nuit** (`--noir: #0f2240`, nom de variable historique) et blanc,
  fond gris bleuté, menu bleu nuit avec liseré blanc,
  titres avec `surtitre`, formulaires en étapes numérotées (`etape`, `etape-num`), choix en pastilles noires,
  statuts en couleur (liseré à gauche des lignes). Logo : `app/img/logo.jpg` (écusson triangulaire sur fond blanc,
  affiché dans un carré blanc arrondi ; monogramme « HCFG » s'il manque ; constante `LOGO` dans `app.js`),
  aussi utilisé comme icône d'onglet (`<link rel="icon">` sur chaque page). Détail d'une demande : colonne principale + colonne « Suivi / Historique »,
  actions dans la barre fixe `fenetre-pied`.
- Tests : sur le PC de Léa, **pas de Postgres local ni de navigateur automatisable** (Edge bloqué par l'IT
  pour Playwright / headless). Vérifier la syntaxe (`node --check`), tester la logique pure dans Node, puis
  faire tester Léa en vrai (Live Server) et lui demander une capture d'écran pour le rendu.

## Avancement

- [x] Cahier des charges validé (réponses de la Régie intégrées)
- [x] Base Supabase installée (01 → 04), compte admin de Léa créé
- [x] Connexion e-mail + mot de passe, mot de passe oublié, changement de mot de passe (connexion testée OK)
- [x] Nouvelle demande + file des demandes (traitement : en cours / question / traitée)
- [x] Détail d'une demande en **fenêtre centrée** (plein écran sur mobile) + **historique complet**
      (créée, prise en charge, question, réponse, traitée, rouverte), reconstruit depuis `journal` — pas de table dédiée
- [x] Demande « Quand ? » = **Saison 2026-27 (dès maintenant)** ou **Au match** (une ou plusieurs dates ;
      cases à cocher si le calendrier est chargé, sinon saisie libre des dates) — migration 05 exécutée (25.09.2026).
      Les dates sont stockées en `date[]` ; la Régie les rattache aux matchs lors du traitement.
- [x] Calendrier des matchs : page `calendrier.html` (liste, ajout manuel, import d'un **fichier .ics**
      (« Télécharger ICS » sur sihf.ch) ou d'une liste collée (Excel, page sihf.ch) avec aperçu, matchs à l'extérieur écartés, numérotation chronologique auto) —
      migration 06 exécutée, calendrier 2026-27 importé (25.09.2026)
- [x] Demande : **détails par produit** (migrations 07, 08, 09 exécutées ; testé OK par Léa le 25.09.2026),
      son + anneau LED, fichiers par produit. Chaque produit coché a son propre
      « Quand ? » (**toute la saison** ou **seulement certains matchs**, cochés dans le calendrier), une durée de
      spot **facultative** pour les produits vidéo (plus tard : reprise automatiquement de la vidéo), une
      **Remarque Sponsoring** et une **Remarque Régie** (modifiable par la Régie dans le détail). Pas de nombre de
      passages, pas de zone ni de nombre d'emplacements LED (6M = 2 × 3M automatiquement), slides = logo seul.
      **Plus de zone « Autres fichiers »** en fin de formulaire (retirée le 28.09.2026 : sinon le Sponsoring y met
      tout au lieu de ranger par produit) ; tous les fichiers se déposent dans le produit concerné.
      Une phrase explique chaque produit (ex. « Anneau LED · passe pendant le match » ≠ bandes LED 3M / 6M).
      Le « Quand ? » global (05) n'est plus rempli ; il reste affiché pour les anciennes demandes.
- [x] Refonte visuelle : bleu nuit, logo, menu latéral, étapes numérotées, liste lisible, détail en 2 colonnes
      (migration 10 : noms des catégories — exécutée)
- [x] **Traitement par les fiches produit** (décidé le 25.09.2026 ; migrations 11 et 12 exécutées ; « Ajouter »
      testé OK par Léa le 25.09.2026 : sponsor créé, anneau couplé, LED placée, demande passée en « Traitée »). Comme dans Airtable : la Régie travaille **produit par produit**. Une page de traitement en étapes a été
      essayée puis **abandonnée** (trop compliquée, « ça sert à rien »). Menu « Produits » → `produits.html` (fiches
      par catégorie, badge « N à ajouter ») → `produit.html?id=` : en haut **« À ajouter »** (demandes reçues pour ce
      produit, avec fichiers, dimensions lues, avertissement si nom de sponsor proche), boutons **Ajouter ✓** /
      Mettre le nouveau visuel (changement de visuel) / Retirer (suppression) / Ignorer ; dessous **« Sur ce
      produit »** (sponsors, quand, son, anneau, emplacement, visuel, statut, remarques). Nouveau sponsor créé
      automatiquement. LED : on met le logo **là où il y a un Banner HCFG** (emplacement libre), clic sur le plan,
      facultatif. Fiche LED 3M : seulement la bande 3M (A/B) ; la bande 6M n'apparaît **que si la 3M est pleine**.
      Fiche LED 6M : seulement la bande 6M (C/D). Dans le détail d'une demande : état par produit (« Ajouté le … par … » / « À ajouter ») + lien vers
      la fiche ; « Marquer comme traitée » reste en secours.
- [ ] **Par match** (`matchs.html` ; depuis le 02.10.2026 = **premier onglet « 📅 Par match » de la barre des fiches
      produit**, Régie / admin, retiré du menu Saison, demandé par Léa ; pas encore testé) : pour chaque match (à venir / avec ventes au
      match / passés), les lignes vendues **au match** (produit, sponsor, son, état du visuel) et les produits de
      demandes « au match » pas encore ajoutés (lien vers la fiche produit). Future porte d'entrée de la
      préparation Colosseo.
- [ ] **Ajouter = valider le visuel** (décidé le 25.09.2026, migration 13 à exécuter par Léa) : pas de page de
      validation séparée pour les demandes ; « Ajouter » / « Mettre le nouveau visuel » créent les visuels
      directement validés (l'ancien est archivé). Bouton « Valider » dans « Sur ce produit » pour un visuel resté
      « à valider ». Une vraie page de validation ne servira que si des fichiers arrivent hors demande
      (cf. question « fichier qui arrive après la demande »).
- [ ] **Dossiers sponsors** (demandé le 28.09.2026, migration 19 à exécuter, pas encore testé) : menu « Sponsors »
      → `sponsors.html` → `sponsor.html?id=` : **ce qu'il a** (produits en cours, quand, état), **documents reçus**
      (table `documents_sponsors` : nom, type, produit, reçu le / par, note, lien vers la demande, Télécharger) et
      ses demandes. Le « dossier » est **dans l'outil** (fichiers dans le bucket, pas de copie) : les fichiers joints à
      une demande y sont inscrits automatiquement (demande.js ; nouveau sponsor : trigger quand la demande reçoit
      son sponsor_id) ; on peut aussi y déposer un document reçu hors demande (`sponsors/<sponsor_id>/<horodatage>__<fichier>`).
      Suppression d'un document : admin seulement (pas encore de bouton).
      **Import en masse** (30.09.2026, demandé par Léa, pas encore testé) : menu Sponsors → « Importer des dossiers »
      (Régie / admin ; lien de menu filtré par `roles`). Léa choisit un dossier (pas de zip) avec **un sous-dossier par
      sponsor** ; aperçu : sous-dossier → sponsor (`rapprochement.js` : même nom, alias, puis « contient », marqué « à
      vérifier » ; correction via une case avec liste), fichiers > 50 Mo refusés (limite Supabase gratuit, alerte au-delà
      de ~900 Mo au total), déjà présents ignorés (même sponsor + nom + taille : on peut relancer). Envoi 3 à la fois
      vers `sponsors/<sponsor_id>/…` + ligne `documents_sponsors` (note « Import des dossiers de la saison 26-27 ») ;
      si le nom du fichier (sans extension) = nom d'un visuel importé sans fichier, l'asset reçoit `storage_path` →
      **Télécharger** dans Match du jour et les fiches. Ne jamais déposer à la main dans Supabase Storage.
      Diffusion **sans fichier à elle** (ex. Sponsor du match importé sans nom de visuel) : Match du jour (carte) et le
      détail d'une diffusion (section « Dossier du sponsor ») proposent les fichiers du **dossier du sponsor** avec
      Télécharger (ceux du même produit d'abord). Signalé par Léa le 30.09.2026 (Comptoir Gruérien).
      **Match du jour → bouton d'un changement = fenêtre « comme une demande »** (demandé par Léa le 30.09.2026, avec
      captures) : ouverte sur la page même (`ouvrirChangement`), mise en page de demandes.html (`detail-produit`,
      `suivi-produit`, badges saison / matchs / son / anneau, liste des matchs, emplacement, durée, **Fichiers** : visuel,
      ancien visuel, visuel de l'anneau, dossier du sponsor, tous avec Télécharger ; Remarques + « Pourquoi ce
      changement » ; à droite Suivi : origine (import Airtable / lien vers la demande), demande traitée par, fait dans
      Colosseo) ; pied : bouton « ✓ Fait dans Colosseo » (même effet que la case) ; lien « Ouvrir la fiche → ».
      Les demandes pas encore traitées ouvrent la vraie demande (demandes.html?id=…&retour=…).
- [ ] **Match du jour** (28.09.2026, migration 22 à exécuter, pas encore testé). **But n° 1 de l'outil : faciliter la
      vie de la Régie le jour de match, rester simple.** Décidé avec Léa : les playlists Colosseo **restent** d'un
      match à l'autre ; la Régie prépare **le jour du match** ; « changement » = **depuis le match précédent**.
      Page `match-du-jour.html` = page d'arrivée de la Régie / admin (connexion.js, logo du menu ; Sponsoring →
      demandes). **Réservée Régie / admin** (30.09.2026, Léa : le Sponsoring ne touche pas à Colosseo) : lien caché
      du menu, « Accès réservé » sinon : bilan en une ligne (« N choses à faire dans Colosseo » / « ✓ Rien à changer »), demandes pas
      traitées, **À faire dans Colosseo** par produit (➖ enlever / ➕ ajouter / 🔄 remplacer le visuel, avec sponsor,
      raison, emplacement LED, son, visuel, Télécharger, case **Fait** partagée = table `colosseo_fait`), puis
      **Ce qui passe** (playlist repliée par produit, ordre de diffusion). Choix d'un autre match (liste).
      Calcul : passages du match vs match précédent (**le dernier joué, même de la saison d'avant** : 1er match de
      saison comparé à la fin de la saison précédente, décidé le 30.09.2026) ; un passage « passe » si statut prévu / diffusé.
      Migration 22 : `generer_passages` met les passages futurs en `suspendu` si la ligne n'est pas À l'écran ou
      est désactivée (les matchs passés restent figés = historique) ; point de départ aligné sur l'état actuel.
      **Le nom « Anneau LED pause tiers » ne doit jamais s'afficher** (rappel de Léa le 28.09.2026) : l'anneau fait
      partie (ou non) de la Pub pause tiers. Dans Match du jour : ajout / retrait de l'anneau fusionné avec sa Pub
      pause tiers (« avec anneau LED (visuel) »), sinon « Ajouter / Enlever l'anneau LED », « Remplacer le visuel de
      l'anneau LED » sous Pub pause tiers ; playlist : badge « + anneau LED ». Attention : `ligne_couplee_id` est posé
      **dans les deux sens** (Pub ↔ anneau) ; l'anneau se reconnaît à son produit **inactif**.
      **Demandes pas encore traitées dans « À faire dans Colosseo »** (demandé par Léa) : les produits de demandes
      non ajoutés qui concernent ce match (saison, ou « au match » avec cette date) apparaissent en tête de leur
      produit (📨 « Demande à ajouter » / « Nouveau visuel demandé » / « Retrait demandé », son, anneau, durée,
      remarque, bouton **Traiter** → fiche produit ; Sponsoring : « en attente de la Régie ») et comptent dans le
      bilan (« dont N demandes à traiter d'abord »). Une fois ajoutée, la demande devient un vrai changement.
      Le lien du haut ne montre plus que les **autres** demandes en cours (pas pour ce match, questions).
      Les **fichiers de la demande** (dossier `demandes/<demande>/<produit>/` du bucket) sont listés dans la carte avec
      **Télécharger** (vidéo vidéotron, visuel anneau LED, logo…) ou « ⏳ Fichier à venir » — pour les mettre dans
      Colosseo sans changer de page (demandé par Léa).
      Bouton de la demande = « Ajouter » (pour Léa, « traiter » et « ajouter » c'est pareil). Mais **« traitée » ≠
      « fait »** (corrigé par Léa) : traitée = ajoutée dans l'outil ; fait = mis dans Colosseo. Donc PAS de « Fait »
      automatique : le changement issu d'une demande affiche « Demande traitée par … le … » (info) et garde sa case Fait.
      **Libellés** (01.10.2026, demandé par Léa) : « Ajouter à <produit> » / « Enlever de <produit> » (ex. « Ajouter à
      Sponsor du match », « Ajouter à Action scene · Goal ») ; LED : « Mettre le logo » / « remettre Banner HCFG ». **Chaque changement a un bouton** (Ajouter / Remplacer / Voir)
      qui ouvre la diffusion sur sa fiche (`produit.html?id=…&ligne=…&retour=match-du-jour.html?match=…` : détail
      ouvert, visuels avec **Télécharger** ; fermer = retour au Match du jour).
      **« Pour ce soir »** (demandé par Léa, migration 26) : bloc sous le bilan pour les infos générales du match et
      les tâches hors sponsors (📝 info / ☐ tâche à cocher, qui / quand, ✕ supprimer) ; Régie / admin écrivent,
      Sponsoring lit ; le bilan compte les tâches restantes. Caché si la table n'existe pas encore.
      **Fichiers joints** (05.10.2026, migration 41, pas encore testé ; Léa : visuels à faire qui ne viennent pas du
      Sponsoring) : sous la ligne d'ajout, zone « 📎 Glissez des fichiers ou un dossier » (dossier parcouru avec
      `webkitGetAsEntry`, nom = « dossier/fichier ») ; envoyés à l'ajout dans `notes/<match>/<note>/…` (bucket assets),
      liste dans `notes_match.fichiers` jsonb ; affichés sous la note (📎 nom = Télécharger) ; supprimer la note
      supprime ses fichiers. Pas d'ajout de fichier sur une note déjà créée (pas demandé).
      « Retirer de ce produit » met maintenant `date_fin = hier` (ne passe plus dès le prochain match, même le soir même).
- [ ] Préparation Colosseo par match (+ case « saisi dans Colosseo », zip des fichiers, retraits)
- [ ] Vue produit, grille de capacité, plan des emplacements LED
- [ ] Export « diffusé au match » (PDF / CSV), pointage après match
- [ ] Administration : utilisateurs et rôles, calendrier des matchs (import CSV), produits
- [ ] Renouvellement de saison
- [x] **Migration des données Airtable** (importée avec succès le 25.09.2026, 2e essai) : 467 sponsors, 649 diffusions.
      Règles : LED = une ligne CSV par emplacement dans l'ordre (37 par anneau) ; sur la bande 6M, 2 lignes identiques
      consécutives = LED 6M, sinon LED 3M sur bande 6M ; « Banner HCFG » = emplacement libre (rien créé) ;
      « désactivé » (Validation régie) = ligne suspendue ; non coché « Validation saison 26/27 » = importé avec
      « ⚠ Non validé » dans les consignes ; noms de visuels = assets **validés** sans fichier (trigger assets_avant
      désactivé le temps de l'import) ; lignes « Youngs/Ladies » de la Pub pause tiers ignorées (vidéos des slides) ;
      « Emplacement au match » = lignes au match (dates -> matchs du calendrier), et leur ligne saison de la Pub pause
      tiers n'est pas importée (durée/son/anneau reportés). Feuille « Nouveaux Sponsors » (historique) non importée.
      Garde-fou : table `imports_donnees` (import une seule fois). Annulation : lignes `created_by is null` sans demande.
- [x] **Mise en ligne** : **Cloudflare Pages** (02.10.2026) relié au dépôt GitHub `HC-Fribourg-Gotteron-SA/app-regie`, branche `main`, dossier publié `app`, sans build ; 2 projets (vrai site + site de test dont l'adresse contient « test ») ; chaque push redéploie. Si « disconnected from your Git account » : reconnecter l'app GitHub Cloudflare sur l'organisation. Penser à changer `VERSION` dans app.js à chaque mise en ligne. Historique : (décidé au départ : **dépôt GitHub privé + Netlify**, gratuit, abandonné le 02.10.2026 car crédits épuisés). Dépôt transféré le 29.09.2026 dans
      l'organisation de l'entreprise : **`HC-Fribourg-Gotteron-SA/app-regie`** (remote `origin` mis à jour) ; Netlify à
      relier au dépôt de l'organisation (Project configuration → Build & deploy → Manage repository). Dépôt Git local créé (branche `main`,
      premier commit ; identité Git du projet = Léa Talon). `.gitignore` : **jamais les données réelles**
      (`import-airtable/`, `supabase/import_airtable_2026-27.sql`). `netlify.toml` : publie le dossier `app/` tel quel.
      Reste : publier sur GitHub (VS Code → Contrôle de code source → « Publish Branch » → dépôt **privé**), relier
      Netlify au dépôt, puis dans Supabase **Authentication → URL Configuration** : Site URL = adresse Netlify et
      `https://<site>.netlify.app/**` dans Redirect URLs (mot de passe oublié). SMTP Brevo : plus tard, facultatif.

## Valeurs encore à confirmer

- Durée d'affichage d'une slide : 5 s (estimation).
- 74 emplacements **par bande** (lu dans Airtable) plutôt que 74 au total.
- Largeur du visuel de l'anneau LED et capacité de l'anneau (vides).
- Les 5 emplacements NORD-OUEST « réservés club » par bande : peut-on y mettre un logo sponsor (ils affichent
  aussi Banner HCFG) ? Pour l'instant non cliquables.
- ~~Fichier qui arrive après la demande~~ : **option A choisie le 01.10.2026** (voir point 00 en haut).

## Pièges connus

- Toute adresse de retour d'un e-mail Supabase (mot de passe oublié) doit être dans
  Authentication > URL Configuration > Redirect URLs, sinon Supabase renvoie vers la Site URL
  (`connexion.js` rattrape ce cas pour la récupération de mot de passe).
- L'envoi d'e-mails par défaut de Supabase est limité à quelques e-mails par heure : brancher le SMTP Brevo en production.
- Pas d'option « Magic Link » à activer dans Supabase : ne pas la mentionner.
- **Connecteur Brevo de claude.ai : Léa ne veut pas le connecter** : ne plus le proposer, même si un message
  système le signale. Brevo ne servira (éventuellement) que comme SMTP dans les réglages Supabase, à la mise en ligne.
- **SQL Editor de Supabase** : ne pas compter sur `begin; … commit;`, les tables temporaires ni les fonctions
  `pg_temp` (le premier import a échoué : « relation import_remarques does not exist »). Pour un traitement
  « tout ou rien », tout mettre dans **un seul bloc `do $x$ … $x$;`** ; tables/fonctions d'aide = objets normaux,
  supprimés ensuite. Le résultat affiché est celui de la **dernière** instruction (mettre le `select` de résumé à la fin).
