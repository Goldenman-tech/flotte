# Flotte : corrections et ajouts à faire

*Liste mise à jour le 29/11/2026. Version publiée : 1.0.0 (build 1).*

## 1. Photos (priorité)
- [ ] Jusqu'à **5 photos** par versement, dépense du chauffeur, panne/incident et dépense de voiture.
- [ ] Deux boutons : **Appareil photo** et **Galerie** (captures d'écran Orange Money / MTN MoMo, factures enregistrées).
- [ ] Anti-fraude : chaque photo indique **« prise sur le moment »** ou **« venant de la galerie »**, visible à la validation.
- [ ] **Photos de facture** sur les dépenses de la voiture (propriétaire : achat, vignette, carte grise, dépannage…).
- [ ] Catégorie **Panne / Réparation** : photos de la panne, photo de la facture du garage, montant, voiture concernée.

## 2. Niveau super propriétaire
- [ ] Question en attente : « plusieurs propriétaires » =
  **A.** clients différents avec chacun sa flotte, **B.** associés sur la même flotte, ou **les deux** ?
- [ ] Retirer « Créer un compte propriétaire » de l'application.
- [ ] Le super propriétaire crée les propriétaires (nom + code, sans e-mail), réinitialise leur mot de passe, les suspend, voit toutes les flottes.
- [ ] Plus tard : abonnements.

## 3. Règles encore à confirmer
- [x] Lundi : **jour de repos** du chauffeur. Dimanche : **son jour**, il garde ce qu'il gagne, sans versement. Contrat actuel, qui doit rester **modifiable à tout moment** par chauffeur (calendrier de versement) : ça fonctionne déjà, à garder tel quel.
- [ ] Versement en trop sans dette : avance pour le lendemain (réglage actuel) ou bonus pour le propriétaire ?
- [ ] Chauffeur créé par l'admin : actif tout de suite (réglage actuel) ou après validation du propriétaire ?
- [ ] Autres informations personnelles du chauffeur à ajouter (à définir).

### Retour 10 : contrat et papiers du véhicule
- [ ] Nouvel onglet **Documents** dans la fiche du chauffeur et de la voiture :
  - **Contrat** du chauffeur (photos ou PDF, plusieurs pages) : visible par le **propriétaire**, le **super admin**, l'**administrateur** et **le chauffeur lui-même** ;
  - **Papiers originaux du véhicule** (carte grise, vignette, assurance, visite technique, carte bleue…) : visibles **uniquement** par le **propriétaire** et le **super admin**.
- [ ] Téléversement de photos et de fichiers PDF. Proposition : une date d'expiration facultative, avec rappel avant expiration (assurance, visite technique, vignette).

### Retour 11 : rapports PDF
- [ ] **Rapport hebdomadaire automatique** créé chaque **dimanche vers 21 h** : versements, dépenses, dettes, suggestions, doléances, incidents, ce qui a été créé ou modifié, ce qui manque. **Totaux** : gagné, dépensé, perdu, bénéfice net.
- [ ] **Version propriétaire** (et super admin) : toute la flotte, avec le détail par voiture et par chauffeur.
- [ ] **Version chauffeur** : seulement **sa voiture** et ce qui le concerne.
- [ ] **Rapport à la demande** pour n'importe quelle période : semaine, mois, 12 mois, ou dates choisies. Téléchargeable à tout moment.
- [ ] Historique des rapports hebdomadaires conservé et retéléchargeable.
- [x] Réponses :
  - créé **le dimanche vers 21 h** et **téléchargé automatiquement dans le téléphone** à ce moment-là. On peut aussi le télécharger avant, à la demande ;
  - l'**administrateur** a accès aux rapports, mais **sans investissements ni bénéfices** : le rapport de la semaine (versements, dépenses, signalements) et les rapports par chauffeur, comme la version chauffeur.

### Décisions générales
- [x] **Numéros de version** : la prochaine est **1.0.1**, puis 1.0.2 … 1.0.9, puis **1.1.0**, 1.1.1 … 1.1.9, puis 1.2.0, etc. (Le numéro de build après le « + » augmente toujours de 1.)
- [x] Données de test : **gardées**, le propriétaire les modifiera ou les supprimera lui-même dans l'application.
- [x] Administrateurs et super administrateurs : **pas** de « Mes informations » obligatoire pour l'instant (seulement les chauffeurs).
- [x] Contrat du chauffeur : déposé par le **propriétaire**, le **super admin** et l'**admin** de ce chauffeur ; le chauffeur peut seulement le **consulter**.
- [x] Taille maximale de l'APK : **100 Mo au plus**.
- [ ] **Réduire l'APK** (~25 Mo au lieu de 57) : un APK par type de processeur (arm64, armv7), le bon est choisi automatiquement. Objectif : moins d'espace sur le téléphone et moins de données mobiles.
- [ ] **Mises à jour par-dessus, sans désinstaller**, avec les données gardées. C'est déjà le cas grâce à la clé de signature fixe ; à garder.
- [ ] Android impose **une touche « Installer »** pour toute application hors Play Store. Option à étudier : **Shorebird** (correctifs du code envoyés en silence, sans téléchargement d'APK ni confirmation, quelques centaines de Ko seulement), gratuit jusqu'à un certain volume.

## 4. Plus tard
- [ ] Version iPhone (version web gratuite, puis App Store à 99 $/an si besoin). **Mise de côté pour l'instant.**
- [ ] APK plus léger (~20 Mo au lieu de 57 Mo).
- [ ] Mode hors-ligne (saisie sans internet, envoi automatique au retour du réseau).
- [ ] Vrai logo Flotte (icône de l'application).

## 5. Retours de test de l'application
*(à compléter avec vos remarques ; ne rien modifier avant le « commence » du propriétaire)*

### Retour 1 : quatre types de comptes
- [ ] **Propriétaire** : crée tous les comptes (super administrateur, administrateur, chauffeur).
- [ ] **Super administrateur** (nouveau) : crée des administrateurs et des chauffeurs.
- [ ] **Administrateur** : crée seulement des chauffeurs.
- [ ] **Chauffeur** : ne crée rien.
- [ ] Le super administrateur voit **toutes les informations et modifications du propriétaire**, et inversement. Ils ont la même vue complète : investissements, tableau de bord, journal.
- [ ] L'administrateur ne voit **rien** de ce que font le propriétaire et le super administrateur.
- [ ] Le chauffeur ne voit **que ses onglets et ce qui le concerne**.
- [x] Réponse : le super administrateur **ne remplace pas** le « super propriétaire » (plusieurs flottes clientes), qui est **gardé pour plus tard**.
- [ ] Le super administrateur fait **presque tout** comme le propriétaire : il gère vraiment la flotte, les administrateurs, les chauffeurs, les voitures, les validations et les discussions.
- [ ] **Réservé au propriétaire** (il possède le capital) : **créer** ou **résilier** un compte super administrateur. Le super admin ne peut donc pas toucher au propriétaire ni aux autres super admins (proposition retenue : le propriétaire reste intouchable).

### Retour 2 : discussions et notifications sur Dépense, Incident, Doléance, Suggestion
*Captures : `retours/r2-depense-incident-doleance.jpg`, `retours/r2-signalements.jpg`*
- [ ] Chaque **dépense**, **incident**, **doléance** et **suggestion** devient une **discussion** : le chauffeur et le propriétaire (ou le super admin) échangent des messages, **avec photos dans les deux sens**.
- [ ] **Dépense** : le propriétaire voit le commentaire du chauffeur, peut ajouter un commentaire ou poser une question avant de décider, puis **valide** ou **rejette** une fois tout clair.
- [ ] **Incident / accident** : le chauffeur envoie photo et commentaire ; le propriétaire commente, pose des questions, demande des éclaircissements.
- [ ] **Doléance / suggestion** : le propriétaire répond, peut envoyer des photos, puis choisit **traité**, **laisser ouvert** ou **rejeté** (nouvel état).
- [ ] **Pastilles de notification avec un chiffre** (1, 2, 3…) sur les tuiles Dépense / Incident / Doléance et sur l'onglet Signaler du chauffeur, pour chaque nouveau message ou nouvelle réponse.
- [ ] Mêmes pastilles **côté propriétaire** (et super admin) sur son tableau de bord, par catégorie : nouvelle dépense, nouvel incident, nouvelle doléance, nouveau message.
- [ ] En entrant dans l'application, on voit tout de suite les nouveaux messages de chaque catégorie.
- [ ] Qui répond et traite : **propriétaire et super administrateur**. **Pas l'administrateur** pour les doléances et suggestions.
- [x] ~~Question : l'administrateur garde-t-il la validation des versements ?~~ Réponse : **oui**, voir le retour 8.

### Retour 8 : validation des versements par trois personnes
- [ ] L'**administrateur**, le **super administrateur** et le **propriétaire** reçoivent chacun la notification « nouveau versement », avec un chiffre.
- [ ] Chacun, **indépendamment**, peut **valider**, **invalider** ou **laisser en attente**. L'action de l'un n'empêche pas l'action de l'autre.
- [ ] Proposition d'affichage : sur chaque versement, trois marques (Admin / Super admin / Propriétaire), avec qui a validé ou invalidé, et quand.
- [x] Règle de décision (réponse du propriétaire) :
  - **la décision qui compte est celle de la personne la plus haute qui s'est prononcée** : Propriétaire > Super administrateur > Administrateur ;
  - le propriétaire invalide → **invalidé**, quoi qu'aient dit les autres ;
  - le super admin valide et le propriétaire ne dit rien → **validé** ;
  - l'admin valide et les deux autres ne disent rien (ou valident aussi) → **validé** ;
  - **toute décision peut être changée à tout moment** (une seconde, une heure ou un jour après, par ex. après un nouveau versement du chauffeur). Le calcul des dettes se met à jour aussitôt ;
  - chaque changement est gardé dans l'historique (qui, quoi, quand).
- [x] Réponse : les **dépenses** suivent **la même règle à trois niveaux** que les versements.

### Retour 9 : un seul compte de dépenses par voiture
- [ ] Toutes les dépenses d'une même voiture vont dans **un seul et même compte de dépenses**, qu'elles soient saisies par le **chauffeur**, l'**administrateur**, le **super administrateur** ou le **propriétaire**.
- [ ] Aujourd'hui, il y a deux listes séparées : les dépenses de départ du propriétaire (onglet Voitures) et les dépenses du chauffeur (validation). Il faut les **fusionner** dans la fiche de la voiture.
- [ ] Chaque ligne indique **qui** a saisi la dépense, sa catégorie (libre, retour 4), ses photos et son **statut de validation**.
- [x] Deux types de dépenses (accepté) :
  - **Investissement de départ** : achat du véhicule, vignette, carte grise, carte bleue, tout ce qu'il faut pour démarrer, y compris le **dépannage de départ** ;
  - **Dépenses d'exploitation** : toutes les dépenses **après le début des versements** du chauffeur.
  - Proposition : classement **automatique** selon la date (avant le premier versement de la voiture = départ), modifiable à la main.
- [ ] Le total de la voiture et le retour sur investissement utilisent cette distinction.

### Retour 12 : saisie des jours passés (rattrapage) avec un calendrier
- [ ] Un **calendrier** dans l'application : on touche une date passée et on saisit à la main les **versements** (recettes), les **dépenses** et les **suggestions** de ce jour. Sert à enregistrer l'activité d'avant l'application.
- [ ] Qui peut saisir ou modifier le passé : le **propriétaire** et le **super administrateur**. Le super admin peut modifier les **versements et dépenses passés**, « jusqu'à nouvel ordre » (droit retirable plus tard par le propriétaire ; proposition : un interrupteur dans les réglages du propriétaire).
- [ ] Le **chauffeur** ne peut agir que sur **le jour présent** : versement, dépense, suggestion du jour.
- [ ] Toute saisie ou modification du passé est notée dans l'historique (qui, quoi, quand, ancienne et nouvelle valeur).
- [x] L'**administrateur** ne peut **pas** saisir ni modifier le passé. Seuls le **propriétaire** et le **super administrateur** le peuvent.

### Retour 13 : le calendrier sert aussi à tout consulter, et le journal du super admin
- [ ] Le calendrier montre, **jour par jour**, **toutes les actions** : versements, dépenses, pannes, incidents, doléances, suggestions, créations de comptes et de voitures, validations. Pour chacune : **qui** l'a faite (chauffeur, admin, super admin, propriétaire) et à quelle heure.
- [ ] Petits **points de couleur** sur les jours du calendrier selon le type d'action. On touche un jour pour voir le détail.
- [ ] Filtres : par voiture, par chauffeur, par type d'action.
- [ ] Qui voit quoi (proposition, selon les règles du retour 1) : propriétaire et super admin voient **tout** ; l'admin voit les actions des chauffeurs et les siennes, sans ce que font le propriétaire et le super admin ; le chauffeur voit **seulement ses propres actions**.
- [ ] **Journal des actions du super administrateur**, consultable par le **propriétaire** : chaque action ou modification du super admin (avec l'ancienne et la nouvelle valeur).
- [ ] **Chaque nouvelle action du super admin apparaît dans l'interface du propriétaire**, avec un chiffre de nouveautés (lien avec le retour 6), jusqu'à ce qu'il l'ait vue.
- [x] ~~« Versement du dimanche 15 000 »~~ : **pas un bug**, réglage de test du propriétaire.

### Retour 3 : documents du chauffeur
*Captures : `retours/r2-mes-informations.png`, `retours/r2-photos-identite.jpg`*
- [ ] Une fois envoyées, les photos de la **carte d'identité** et du **permis** restent **visibles par le chauffeur** dans l'application, en grand, pour les montrer à un contrôle de police. Aujourd'hui, on affiche seulement « déjà fournie ».
- [ ] Nouvelle rubrique **« Autres documents »** : nom du document, **numéro** (facultatif), **photo**. On peut en ajouter autant qu'il faut (10 et plus), les regarder, les remplacer.

### Retour 4 : catégories de dépenses de la voiture libres
*Capture : `retours/r4-categories-depenses-voiture.jpg`*
- [ ] La liste (Achat, Vignette, Carte grise…) ne doit pas être limitée. En touchant **« Autre »**, un champ apparaît pour **écrire le nom de la dépense** (ex. « Dépannage de la ceinture de sécurité », « Habillage de l'intérieur »), puis montant, détail et date.
- [ ] Proposition : les noms saisis sont **mémorisés** et réapparaissent ensuite comme boutons, pour ne pas les retaper.

### Retour 5 : compteurs sur les onglets Versements / Dépenses / Signalements
*Capture : `retours/r4-onglets-a-valider.jpg`*
- [ ] Un **chiffre** sur chaque onglet : nombre de versements à vérifier (ex. 10 voitures = 10), de dépenses (ex. 3) et de signalements ou messages non lus.
- [ ] Le propriétaire entre, vérifie, **valide ou invalide** chaque élément. Le chiffre diminue au fur et à mesure.
- [ ] Les réponses du propriétaire font apparaître un chiffre **chez le chauffeur** (lien avec le retour 2).

### Retour 6 : chiffres « nouveautés » sur la barre du bas (Tableau, Voitures, Équipe, À valider)
*Captures : `retours/r4-barre-onglets.jpg`, `retours/r4-equipe.jpg`*
- [ ] Chaque onglet affiche le **nombre d'actions faites par les autres** depuis la dernière visite (surtout le super administrateur quand le propriétaire n'était pas là, et inversement).
  - **Équipe** : nouveaux chauffeurs ou administrateurs ajoutés ; on ouvre la fiche, on voit ce qui est à jour ou manquant, on modifie, on **ajoute un commentaire**, ou on observe simplement.
  - **Voitures** : voitures ajoutées (ex. 3) ; on consulte leurs informations.
  - **À valider** : éléments validés ou traités par le super admin, et nouvelles actions.
  - **Tableau** : idem, résumé des nouveautés.
- [ ] Les éléments nouveaux sont **marqués comme nouveaux** dans les listes jusqu'à ce qu'on les ait vus.

### Retour 7 : messagerie (chat)
- [ ] Nouvelle rubrique **Messages** avec des conversations privées entre deux personnes.
- [ ] **Qui peut écrire à qui** (précisé au retour 14) :
  - **Propriétaire** : tous les super admins, tous les administrateurs, tous les chauffeurs ;
  - **Super administrateur** : le propriétaire, **ses** administrateurs (ceux qu'il a créés ou que le propriétaire lui a assignés) et **ses** chauffeurs ;
  - **Administrateur** : **son** super administrateur, le propriétaire et **ses** chauffeurs ;
  - **Chauffeur** : **son** administrateur, **son** super administrateur et le propriétaire. Jamais les autres chauffeurs.

### Retour 14 : rattachement (qui dépend de qui)
- [ ] Chaque **chauffeur** est rattaché à **un administrateur précis** et chaque **administrateur** à **un super administrateur précis**. Le propriétaire est au-dessus de tous.
- [ ] Par défaut, le rattachement va à celui qui crée le compte. Le **propriétaire** peut **réassigner** un administrateur ou un chauffeur à un autre responsable.
- [x] Le rattachement limite **aussi ce que chacun voit et gère** (accepté) :
  - **Administrateur** : voit, valide et gère **uniquement ses chauffeurs** ;
  - **Super administrateur** : uniquement **son équipe** (ses admins et leurs chauffeurs, plus ses chauffeurs directs). Il ne voit **pas** les équipes des autres super admins ;
  - **Propriétaire** : voit **tout**.
- [x] Un chauffeur peut dépendre **directement d'un super administrateur**, sans administrateur entre les deux.
- [x] Les **voitures** sont visibles par l'équipe du chauffeur qui les conduit.
- [x] Un chauffeur ou une voiture **sans responsable** est visible par le **propriétaire** et par **tous les super administrateurs**. Un super admin peut agir dessus et **l'assigner** (à un de ses admins, ou le prendre dans son équipe).
- [x] Les retours 1 et 13 (« le super admin voit tout ce que fait le propriétaire ») s'appliquent **dans les limites de son équipe**.
- [ ] Chiffre de messages non lus sur l'onglet Messages.
- [ ] Photos dans les messages (cohérent avec le retour 2).
