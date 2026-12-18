# Quels clients relancer en priorité ce mois-ci ?

Projet final du module « Algorithmes et bases de données » : un pipeline data complet,
de la base MySQL jusqu'au tableau de bord Dash, sur une problématique de data marketing.

![Tableau de bord](docs/dashboard.png)

---

## Sommaire

1. [Le sujet et la problématique](#1-le-sujet-et-la-problématique)
2. [Les données](#2-les-données)
3. [Le schéma de la base et les choix de modélisation](#3-le-schéma-de-la-base-et-les-choix-de-modélisation)
4. [Installation pas à pas](#4-installation-pas-à-pas)
5. [Les questions métier en SQL](#5-les-questions-métier-en-sql)
6. [L'algorithme : la segmentation RFM](#6-lalgorithme--la-segmentation-rfm)
7. [L'API : geo.api.gouv.fr](#7-lapi--geoapigouvfr)
8. [Le tableau de bord : la réponse à la question](#8-le-tableau-de-bord--la-réponse-à-la-question)
9. [Les limites de l'analyse](#9-les-limites-de-lanalyse)
10. [Structure du dépôt](#10-structure-du-dépôt)

---

## 1. Le sujet et la problématique

L'entreprise étudiée est un **grossiste B2B en accessoires de bazar** : chaussettes fantaisie,
chaussons, tongs, sacs, bijoux fantaisie, accessoires beauté et cheveux, papeterie…
Elle vend **par lots**, sur un site e-commerce réservé aux professionnels, à des magasins :
boutiques de cadeaux, bazars, grandes surfaces, tabac-presse, boutiques de souvenirs,
instituts de beauté, magasins de prêt-à-porter.

Dans ce métier, une grande partie du chiffre d'affaires vient de magasins qui recommandent
régulièrement. Quand un bon client arrête de commander, personne ne s'en aperçoit tout de suite,
et le chiffre d'affaires se perd sans bruit.

**Question à laquelle répond le tableau de bord :**

> **Quels clients relancer en priorité ce mois-ci ?**

Le tableau de bord identifie les bons clients qui ne commandent plus, mesure le chiffre
d'affaires en jeu et donne la liste des magasins à appeler, les plus importants en premier.

---

## 2. Les données

### Origine

Les données sont **fictives et générées par IA**. Aucune donnée réelle n'est utilisée :

- les raisons sociales, les noms des contacts et les numéros SIRET sont inventés ;
- les adresses e-mail utilisent le domaine `.example`, réservé par la norme RFC 2606 et
  qui ne peut appartenir à personne ;
- seules les **villes et codes postaux sont réels**, pour que l'API `geo.api.gouv.fr`
  puisse les retrouver (une ville n'est pas une donnée personnelle).

Période couverte : **du 1er juillet 2025 au 14 décembre 2026** (18 mois).

### Contenu des tables

| Table | Lignes | Contenu |
|---|---|---|
| `commandes` | **689** | **La table principale** : une ligne par commande, avec sa date, son statut (`devis_envoye`, `confirmee`, `expediee`, `livree`, `annulee`) et son mode de paiement (`virement`, `lcr`, `carte`) |
| `lignes_commande` | 3 562 | Le détail des commandes : quel produit, en quelle quantité, à quel prix réellement facturé |
| `clients` | 160 | Une ligne par magasin inscrit : type de magasin, ville, code postal, source d'inscription, statut du compte (`a_traiter`, `verifie`, `refuse`), abonnement à la newsletter |
| `produits` | 93 | Le catalogue : référence, prix unitaire hors taxes, taille du lot, produit actif ou non |
| `categories` | 30 | Les familles de produits, regroupées en 7 univers (Textile, Beauté, Saison été…) |

### Les tendances volontairement injectées

Les données ont été générées pour contenir des comportements réalistes, que l'analyse
doit retrouver :

1. **Une saisonnalité de Noël.** Le chiffre d'affaires monte de septembre à novembre :
   les magasins commandent les chaussons et les chaussettes de Noël avant les fêtes.
   Le Textile passe d'environ 32 000 € au printemps ou en été à 117 000 € en automne.
2. **Une saisonnalité d'été.** L'univers « Saison été » (ventilateurs, éventails) se vend
   presque uniquement au printemps et en été : environ 10 000 € par saison, contre 1 000 € en hiver.
3. **Des bons clients qui arrêtent d'acheter.** Une quinzaine de magasins qui commandaient
   souvent (au moins 5 commandes) ne commandent plus rien depuis le printemps 2026,
   dont deux hypermarchés parmi les trois plus gros clients.
4. **Des sources d'inscription de qualité inégale.** Tous les magasins inscrits lors d'un salon
   sont vérifiés et achètent ; Google Ads attire beaucoup d'inscriptions refusées ou sans achat.
5. **Des grandes surfaces peu nombreuses mais à gros panier** : environ 1 800 € par commande,
   contre environ 600 € pour les autres types de magasin.
6. **Quelques détails réalistes** : des remises sur une partie des lignes (le prix facturé est
   alors inférieur au prix catalogue), des commandes encore en cours en fin de période,
   et des comptes refusés qui n'ont jamais pu commander.

---

## 3. Le schéma de la base et les choix de modélisation

![Schéma de la base](docs/schema.png)

Le code du schéma se trouve dans [`docs/schema.dbml`](docs/schema.dbml) ; il peut être collé
sur [dbdiagram.io](https://dbdiagram.io) pour afficher le diagramme.

**Choix de modélisation :**

- **Une table de liaison pour la relation plusieurs à plusieurs.** Une commande contient plusieurs
  produits et un produit apparaît dans plusieurs commandes. La table `lignes_commande` fait
  le lien ; sa clé primaire est le couple (`id_commande`, `id_produit`).
- **Le montant d'une commande n'est pas stocké.** Il se calcule avec
  `SUM(quantite * prix_unitaire_ht)` sur les lignes de commande. Stocker le total créerait une
  donnée en double, qui pourrait devenir fausse si une ligne était modifiée.
- **Deux prix différents.** `produits.prix_unitaire_ht` est le prix catalogue actuel ;
  `lignes_commande.prix_unitaire_ht` est le prix réellement facturé le jour de la commande
  (remise comprise). Le chiffre d'affaires est toujours calculé avec le second.
- **Les quantités sont exprimées en unités**, toujours un multiple de la taille du lot du produit.
- **Les contraintes protègent la qualité des données** : clés étrangères (`FOREIGN KEY`),
  champs obligatoires (`NOT NULL`), valeurs uniques (`UNIQUE` sur le SIRET, l'e-mail et la
  référence produit) et listes de valeurs autorisées (`CHECK` sur les statuts et les modes de paiement).

---

## 4. Installation pas à pas

### Prérequis

- **Python 3.10 ou plus récent**
- **Un serveur MySQL 8** (ou MariaDB 10.4 ou plus récent, compatible), par exemple celui fourni
  avec WAMP, XAMPP ou MAMP. Le projet a été testé avec MariaDB 10.4.

### Étape 1 : récupérer le projet

```bash
git clone https://github.com/oumr/projet-final.git
cd projet-final
```

### Étape 2 : créer l'environnement virtuel et installer les bibliothèques

```bash
python -m venv .venv
```

Activer l'environnement :

```bash
# Windows
.venv\Scripts\activate

# macOS / Linux
source .venv/bin/activate
```

Installer les bibliothèques :

```bash
pip install -r requirements.txt
```

### Étape 3 : configurer la connexion à la base

Copier le fichier `.env.example` en `.env` :

```bash
# Windows
copy .env.example .env

# macOS / Linux
cp .env.example .env
```

Puis ouvrir `.env` et y mettre ses propres valeurs :

```
BASE_HOTE=localhost
BASE_PORT=3306
BASE_UTILISATEUR=root
BASE_MOT_DE_PASSE=votre_mot_de_passe
BASE_NOM=bazar_b2b
```

Le fichier `.env` contient le mot de passe : il est exclu de Git par le `.gitignore`
et n'est jamais envoyé sur GitHub.

### Étape 4 : créer la base de données (dans MySQL)

Exécuter les trois fichiers SQL **dans cet ordre**, avec l'outil de votre choix
(MySQL Workbench, phpMyAdmin ou la ligne de commande) :

1. `sql/schema.sql` : crée la base `bazar_b2b` et les tables
2. `sql/data.sql` : insère les données
3. `sql/vues.sql` : crée la vue `rfm_clients` et la procédure stockée

En ligne de commande :

```bash
mysql -u root -p < sql/schema.sql
mysql -u root -p < sql/data.sql
mysql -u root -p < sql/vues.sql
```

Le fichier `sql/analyses.sql` contient les questions métier : il n'est pas nécessaire au
fonctionnement du projet, mais peut être exécuté pour voir les résultats.

### Étape 5 : lancer le pipeline (une seule fois)

```bash
python src/pipeline.py
```

Résultat attendu :

```
Étape 1 : 113 clients lus depuis la vue rfm_clients
Étape 2 : 45 villes sur 45 trouvées par l'API
Étape 3 : segmentation RFM terminée
Étape 4 : 113 lignes écrites dans la table segments_clients
Pipeline terminé.
```

Le pipeline a besoin d'une connexion internet pour appeler l'API. Il peut être relancé autant de
fois que nécessaire : la table `segments_clients` est remplacée à chaque fois, sans doublons.

### Étape 6 : lancer le tableau de bord

```bash
python src/dashboard.py
```

Puis ouvrir **http://127.0.0.1:8050** dans un navigateur.
Le tableau de bord lit la table `segments_clients` : il ne rappelle pas l'API et ne recalcule rien.

---

## 5. Les questions métier en SQL

Le fichier [`sql/analyses.sql`](sql/analyses.sql) contient **7 questions métier**, chacune avec
la question en commentaire puis la requête. Ensemble, elles utilisent `WHERE`, `GROUP BY`,
`HAVING`, `ORDER BY`, `LIMIT`, des jointures de 3 et 4 tables, des sous-requêtes et des CTE (`WITH`).

Une règle est commune à toutes les requêtes : une commande compte dans le chiffre d'affaires
si elle est `confirmee`, `expediee` ou `livree`. Les devis et les commandes annulées sont exclus.

| # | Question | Ce qu'on apprend |
|---|---|---|
| 1 | Comment le chiffre d'affaires évolue-t-il mois par mois ? | Pics de septembre à novembre, creux en été |
| 2 | Quels univers de produits rapportent le plus, et à quelle saison ? | Le Textile est multiplié par 3,6 en automne |
| 3 | Quels types de magasin rapportent le plus, et quel est leur panier moyen ? | Panier moyen des grandes surfaces : 1 835 € |
| 4 | Quels bons clients ont arrêté de commander ? | Une liste de clients à relancer, menée par deux hypermarchés |
| 5 | Quelle source d'inscription amène les clients qui achètent vraiment ? | Salon : 100 % d'acheteurs ; Google Ads : 37 % |
| 6 | Quels clients vérifiés n'ont jamais rien commandé ? | 21 comptes validés jamais actifs |
| 7 | Quels sont les 10 meilleurs clients, et commandent-ils encore ? | 6 des 10 ne commandent plus depuis mai-juin 2026 |

### Comment ces réponses ont guidé le tableau de bord

**Question 7 : 6 des 10 meilleurs clients ne commandent plus.**
C'est le constat qui justifie le projet : les clients qui partent ne sont pas des petits clients,
ce sont les plus importants. Le tableau de bord met donc en avant le **chiffre d'affaires en jeu**
(un KPI) et trie la liste des clients à relancer **par montant dépensé**.

| Magasin | Type | Commandes | Chiffre d'affaires HT | Dernière commande |
|---|---|---|---|---|
| Hyper du Beffroi Tours | grande surface | 16 | 26 303 € | 27/11/2026 |
| Hyper Capucine Reims | grande surface | 7 | 15 671 € | **21/05/2026** |
| Super des Remparts Albi | grande surface | 8 | 15 113 € | **09/05/2026** |
| Le Comptoir des Vacances des Remparts | boutique de souvenirs | 15 | 12 362 € | **09/06/2026** |

**Question 4 : les bons clients arrêtés (au moins 5 commandes, plus rien depuis 180 jours).**
Cette requête a servi de référence pour vérifier l'algorithme : tous les clients qu'elle trouve
sont bien classés « À risque » par la segmentation RFM. Elle a aussi conduit à écrire la procédure
stockée `clients_inactifs_depuis(nombre_jours)`, qui permet de changer le seuil d'inactivité :

```sql
CALL clients_inactifs_depuis(180);   -- 28 clients sans commande depuis 6 mois ou plus
```

**Question 2 : la saisonnalité.** Une relance au bon moment (avant l'automne pour le Textile)
a plus de chances de réussir : c'est une piste d'action indiquée dans les limites.

---

## 6. L'algorithme : la segmentation RFM

### Pourquoi cet algorithme ?

La question posée est « qui relancer en priorité ? ». La segmentation RFM y répond directement,
en regardant trois mesures pour chaque client :

- **R comme Récence** : depuis combien de jours le client n'a pas commandé ;
- **F comme Fréquence** : combien de commandes il a passées ;
- **M comme Montant** : combien il a dépensé au total.

Un client qui commandait souvent (bonne fréquence) mais qui ne commande plus (mauvaise récence)
est un bon client en train de partir : c'est lui qu'il faut relancer en premier.

C'est une méthode **classique en marketing**, **simple** et **explicable** : on peut dire à un
commercial pourquoi un client est dans telle catégorie, ce qui n'est pas le cas d'un algorithme
« boîte noire ».

### Comment ça marche

1. **La vue SQL `rfm_clients`** (dans `sql/vues.sql`) calcule les trois mesures pour chaque client
   ayant déjà acheté. Le script Python lit cette vue et ne recalcule pas ces mesures.
2. **Le pipeline donne une note de 1 à 5** sur chaque mesure : les clients sont classés, puis
   répartis en 5 groupes de même taille (des quintiles). Pour la récence, la note est inversée :
   peu de jours sans commande donne une bonne note.
3. **Les notes de récence et de fréquence donnent un segment** :

| Segment | Règle | Clients | Chiffre d'affaires | Priorité de relance | Action conseillée |
|---|---|---|---|---|---|
| **À risque** | récence ≤ 2 et fréquence ≥ 3 | **29** | **175 693 €** | **1 - Haute** | Appeler et proposer une remise de retour |
| À surveiller | les autres cas | 12 | 11 789 € | 2 - Moyenne | Envoyer les nouveautés de la saison |
| Perdus | récence ≤ 2 et fréquence ≤ 2 | 16 | 12 595 € | 3 - Basse | Campagne e-mail de réactivation |
| Nouveaux | récence ≥ 4 et fréquence ≤ 2 | 17 | 20 468 € | 3 - Basse | E-mail de bienvenue avec les meilleures ventes |
| Fidèles | récence ≥ 3 et fréquence ≥ 3 | 15 | 34 867 € | 4 - Aucune | Programme de fidélité |
| Champions | récence ≥ 4 et fréquence ≥ 4 | 24 | 179 688 € | 4 - Aucune | Remercier, accès en avant-première |

Les règles sont testées dans l'ordre du code (`donner_segment` dans `src/pipeline.py`) :
un client « Champion » n'est donc pas aussi compté comme « Fidèle ».

4. **Le résultat est écrit dans la table MySQL `segments_clients`** avec
   `to_sql(..., if_exists="replace")`.

---

## 7. L'API : geo.api.gouv.fr

L'API [Découpage administratif](https://geo.api.gouv.fr/decoupage-administratif) de l'État est
gratuite et ne demande pas de clé.

**Ce que fait le pipeline :** pour chaque ville des clients, il envoie le **nom de la ville et son
code postal** et récupère le **département**, la **région** et la **population** de la commune.
Le code postal évite les erreurs sur les villes homonymes (il existe plusieurs communes
appelées Valence). L'API est appelée **une seule fois par ville** (45 appels) et non une fois par
client, puis les résultats sont joints aux clients avec `merge` (l'équivalent d'un `LEFT JOIN`).

**Ce que cela apporte :** la base ne contient que la ville. Grâce à l'API, le tableau de bord
peut **filtrer par région** et montrer **où se trouvent les clients à relancer**, par exemple
pour organiser une tournée commerciale : la Provence-Alpes-Côte d'Azur et la Nouvelle-Aquitaine
concentrent le plus de clients à risque.

---

## 8. Le tableau de bord : la réponse à la question

![Tableau de bord](docs/dashboard.png)

Le tableau de bord (`src/dashboard.py`) contient :

- **2 filtres** (type de magasin, région), qui mettent à jour toute la page grâce à un callback ;
- **4 KPI** : le nombre de clients analysés, le chiffre d'affaires total, le nombre de clients
  à relancer et le **chiffre d'affaires en jeu** ;
- **2 graphiques** : le chiffre d'affaires par segment (le segment « À risque » en orange) et
  le nombre de clients à relancer par région ;
- **le tableau des clients à relancer**, trié du plus gros client au plus petit.

### La réponse

> **29 clients sont à relancer en priorité. Ils représentent 175 693 € de chiffre d'affaires,
> soit 40 % du total, et ne commandent plus depuis 7 mois en moyenne.**
> Les premiers à appeler sont deux hypermarchés, **Hyper Capucine Reims** et
> **Super des Remparts Albi**, qui pèsent à eux deux plus de 30 000 €.

Le segment « À risque » pèse presque autant que les « Champions » (179 688 €) : 40 % du
chiffre d'affaires historique vient de clients qui sont en train de partir.

### Avec un filtre : les grandes surfaces

Quand on choisit « grande_surface » dans le filtre, le callback met à jour toute la page :
les KPI, les deux graphiques et la liste.

![Tableau de bord filtré sur les grandes surfaces](docs/dashboard_filtre.png)

Sur les 10 grandes surfaces clientes, **3 sont à relancer**, et elles représentent **36 302 €,
soit 47 % du chiffre d'affaires** de ce type de magasin (contre 40 % pour l'ensemble des clients).
Les grandes surfaces sont peu nombreuses mais passent de grosses commandes : en perdre une
coûte cher. Ce sont donc les premiers appels à passer.

---

## 9. Les limites de l'analyse

- **Des données fictives.** Les tendances ont été injectées volontairement : elles sont plus
  nettes que dans la réalité. Les résultats illustrent la méthode, pas une vraie entreprise.
- **Un découpage relatif.** Les notes RFM comparent les clients entre eux (5 groupes de même
  taille). Un client peut donc être « À risque » après seulement 74 jours sans commande s'il
  commandait très souvent avant. Des seuils fixes (par exemple 180 jours) seraient plus faciles
  à expliquer mais moins adaptés à chaque client : la procédure `clients_inactifs_depuis` permet
  ce second point de vue.
- **La saisonnalité n'est pas prise en compte.** Une boutique de souvenirs qui ne commande pas
  en hiver n'est pas forcément perdue : elle peut simplement attendre la saison. Une version
  plus fine comparerait chaque client à son propre rythme d'achat habituel.
- **Le chiffre d'affaires n'est pas la marge.** Un client à gros chiffre d'affaires mais avec
  beaucoup de remises rapporte moins qu'il n'y paraît ; les coûts d'achat ne sont pas dans la base.
- **Seuls les clients ayant déjà acheté sont segmentés.** Les 21 comptes vérifiés qui n'ont
  jamais commandé (question 6) sont une autre cible de relance, non traitée par le tableau de bord.
- **Une date de référence figée.** La récence est mesurée jusqu'à la dernière commande de la base
  (14/12/2026), pour que le résultat ne change pas selon le jour où on lance le projet.
  Décembre 2026 est donc un mois incomplet.
- **Une incohérence dans les données.** 4 produits marqués comme retirés du catalogue
  (`actif = 0`) apparaissent encore dans des commandes récentes (fins de stock ou erreur de génération).
- **Une dépendance à l'API.** Si `geo.api.gouv.fr` ne répond pas au moment du pipeline, les
  clients concernés n'ont pas de région ; le pipeline continue quand même et le signale.

---

## 10. Structure du dépôt

```
projet-final/
├── README.md               ce fichier
├── requirements.txt        les bibliothèques Python
├── .env.example            les noms des variables du .env, sans les valeurs
├── .gitignore              exclut .venv/ et .env
│
├── sql/
│   ├── schema.sql          création de la base, des tables et des contraintes
│   ├── data.sql            insertion des données
│   ├── vues.sql            la vue rfm_clients et la procédure clients_inactifs_depuis
│   └── analyses.sql        les 7 questions métier résolues en SQL
│
├── src/
│   ├── config.py           lit le .env et crée la connexion à la base (écrite une seule fois)
│   ├── pipeline.py         lit la vue, appelle l'API, applique la segmentation RFM
│   ├── dashboard.py        l'application Dash
│   └── assets/style.css    la mise en forme du tableau de bord
│
└── docs/
    ├── schema.dbml         le code du schéma dbdiagram
    ├── schema.png          la capture du schéma
    ├── dashboard.png       la capture du tableau de bord (sans filtre)
    ├── dashboard_filtre.png   la capture avec le filtre « grande_surface »
    └── cours-donnees-et-tableau-de-bord.docx   notes d'explication des données
```

### Bibliothèques utilisées

| Bibliothèque | Rôle |
|---|---|
| pandas | manipulation des données (lecture de la vue, notes, segments) |
| SQLAlchemy et PyMySQL | connexion à MySQL, nécessaire à `read_sql` et `to_sql` |
| python-dotenv | lecture du fichier `.env` |
| requests | appels à l'API |
| dash et plotly | le tableau de bord et ses graphiques |
