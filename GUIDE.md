# Flotte : guide d'installation (100 % gratuit)

*Application de Goldenman Technologies*

Rien n'est à installer sur votre ordinateur. Il vous faut deux comptes gratuits :

- **Supabase** : le serveur (comptes, données, photos) ;
- **GitHub** : il compile l'APK en ligne, l'héberge et sert les mises à jour.

Comptez environ 30 minutes la première fois.

---

## Étape 1 : créer le serveur Supabase

1. Allez sur **supabase.com**, puis *Start your project*, et créez un compte.
2. Cliquez sur **New project**. Nom : `flotte`. Choisissez un mot de passe de base de données (gardez-le) et la région **Europe (Frankfurt ou Paris)**, la plus proche du Cameroun.
3. Une fois le projet prêt, ouvrez **SQL Editor**, puis **New query**. Collez tout le contenu du fichier `supabase/schema.sql` et cliquez sur **Run**. Le message *Success* doit s'afficher.
4. Allez dans **Authentication**, puis **Sign In / Providers**, puis **Email**. Désactivez **Confirm email** et enregistrez.
5. Allez dans **Authentication**, puis **URL Configuration**, puis **Redirect URLs**, puis **Add URL**, et ajoutez :
   `com.goldenman.flotte://login-callback/**`
   C'est grâce à ce lien que l'e-mail « mot de passe oublié » rouvre l'application sur le téléphone.
6. Allez dans **Project Settings**, puis **API** (ou **Data API**). Notez deux valeurs :
   - **Project URL** (`https://xxxx.supabase.co`) ;
   - la clé **anon public** (elle commence par `eyJ…`, ou par `sb_publishable_…`).

> Inscrivez-vous sur Supabase avec l'e-mail que vous utiliserez comme propriétaire. Avec l'offre gratuite, les e-mails de récupération ne partent que vers les membres du projet.

## Étape 2 : mettre le code sur GitHub

1. Créez un compte sur **github.com**.
2. Cliquez sur **+**, puis **New repository**. Nom : `flotte`. Choisissez **Public**, car l'APK doit pouvoir se télécharger sans compte. Cliquez sur **Create repository**.
3. Sur la page du dépôt, cliquez sur **uploading an existing file** et glissez **tout le contenu** du dossier `flotte` (y compris le dossier `.github`). Cliquez sur **Commit changes**.
   > Si le dossier `.github` ne passe pas par glisser-déposer : *Add file*, puis *Create new file*, tapez le nom `.github/workflows/build-apk.yml` et collez le contenu du fichier.

## Étape 3 : ajouter les secrets

Dans le dépôt, allez dans **Settings**, puis **Secrets and variables**, puis **Actions**, et cliquez sur **New repository secret**. Ajoutez :

| Nom | Valeur |
|---|---|
| `SUPABASE_URL` | la Project URL de l'étape 1 |
| `SUPABASE_ANON_KEY` | la clé anon public de l'étape 1 |

## Étape 4 : fabriquer le premier APK

1. Ouvrez l'onglet **Actions**. Si GitHub le demande, cliquez sur *I understand… enable them*.
2. Choisissez **Construire et publier l'APK**, puis **Run workflow**, puis **Run workflow**.
3. Attendez environ 10 minutes jusqu'à la coche verte.
4. **Très important, la première fois seulement :** ouvrez l'exécution terminée, téléchargez l'artefact **CLE-A-SAUVEGARDER**, ouvrez le fichier texte qu'il contient et copiez tout son contenu dans un nouveau secret nommé **`KEYSTORE_BASE64`**. Gardez aussi une copie de ce fichier en lieu sûr.
   > Sans cette clé, les prochaines versions ne pourront pas s'installer par-dessus l'ancienne.

## Étape 5 : installer l'application

Le lien de téléchargement permanent, à partager avec vos chauffeurs, est :

```
https://github.com/VOTRE-NOM-GITHUB/flotte/releases/latest/download/flotte.apk
```

Sur le téléphone, ouvrez le lien, téléchargez, puis ouvrez le fichier. Android demande d'autoriser l'installation depuis cette source : acceptez.

## Étape 6 : premier démarrage

1. Dans l'app, touchez **Créer un compte propriétaire** (nom, e-mail, mot de passe).
2. Dans l'onglet **Voitures**, ajoutez la voiture, puis ses dépenses de départ (achat, vignette, carte grise, carte bleue…).
3. Dans l'onglet **Équipe**, ajoutez un administrateur et des chauffeurs. L'app affiche leurs identifiants (`CHF-0001`, `ADM-0001`…) et vous pouvez les envoyer par WhatsApp ou SMS.

---

## Publier une mise à jour

1. Sur GitHub, ouvrez `pubspec.yaml`, cliquez sur le crayon et augmentez la version. Exemple : `1.0.0+1` devient `1.0.1+2`. **Le nombre après le + doit toujours augmenter.**
2. Allez dans **Actions**, puis **Construire et publier l'APK**, puis **Run workflow**. Écrivez les nouveautés et cochez *obligatoire* si tout le monde doit mettre à jour.
3. À leur prochaine ouverture, les applications proposent la mise à jour, ou l'imposent si elle est obligatoire.

## Règles déjà en place

- **Versement par défaut :** mardi à vendredi 12 000, samedi 10 000, dimanche et lundi repos. Modifiable pour chaque chauffeur (fiche du chauffeur, puis *Calendrier de versement*).
- **Dettes :** chaque versement rembourse d'abord la dette la plus ancienne, puis le versement du jour. Un manque crée une dette datée, affichée en rouge. Un surplus devient une avance déduite le jour suivant.
- **Validation :** les versements et dépenses saisis par un chauffeur attendent la validation de l'admin ou du propriétaire. Un versement rejeté ne compte pas. Ce que saisit un admin ou le propriétaire est validé directement.
- **Droits :** le propriétaire fait tout. L'admin gère les chauffeurs et la validation, mais ne voit pas les investissements. Seul le propriétaire crée des administrateurs.
- **Mots de passe :** personne ne peut lire un mot de passe. Le propriétaire (ou l'admin, pour les chauffeurs) peut toujours le **réinitialiser**, et la personne choisit ensuite le sien.
- **Journal :** chaque création, modification ou suppression d'argent est enregistrée dans la table `audit_log`.

## Limites de l'offre gratuite

- Supabase met le projet **en pause après 7 jours sans aucune utilisation**. Avec un usage quotidien, ça n'arrive pas. S'il est en pause, cliquez sur *Restore* dans Supabase.
- Stockage gratuit : 500 Mo de données et 1 Go de photos, soit des dizaines de milliers de photos compressées.
- GitHub Actions : gratuit et illimité pour un dépôt public.
