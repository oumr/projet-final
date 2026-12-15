-- =====================================================================
-- schema.sql : création de la base et des tables
-- Projet : grossiste B2B en accessoires de bazar (site e-commerce pro)
-- Ordre d'exécution : schema.sql -> data.sql -> vues.sql
-- =====================================================================

DROP DATABASE IF EXISTS bazar_b2b;
CREATE DATABASE bazar_b2b CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE bazar_b2b;

-- ---------------------------------------------------------------------
-- categories : les familles de produits du catalogue
-- ---------------------------------------------------------------------
CREATE TABLE categories (
    id_categorie INT          AUTO_INCREMENT PRIMARY KEY,
    nom          VARCHAR(60)  NOT NULL UNIQUE,
    univers      VARCHAR(40)  NOT NULL          -- regroupement : Textile, Beauté, Saison été...
);

-- ---------------------------------------------------------------------
-- produits : les articles vendus, toujours par lot (conditionnement)
-- ---------------------------------------------------------------------
CREATE TABLE produits (
    id_produit       INT           AUTO_INCREMENT PRIMARY KEY,
    reference        VARCHAR(20)   NOT NULL UNIQUE,
    nom              VARCHAR(120)  NOT NULL,
    id_categorie     INT           NOT NULL,
    prix_unitaire_ht DECIMAL(8,2)  NOT NULL,     -- prix catalogue d'une unité, hors taxes
    taille_lot       INT           NOT NULL,     -- nombre d'unités dans un lot
    date_creation    DATE          NOT NULL,
    actif            TINYINT(1)    NOT NULL DEFAULT 1,
    CONSTRAINT fk_produits_categorie FOREIGN KEY (id_categorie) REFERENCES categories (id_categorie),
    CONSTRAINT chk_produits_prix CHECK (prix_unitaire_ht > 0),
    CONSTRAINT chk_produits_lot  CHECK (taille_lot > 0)
);

-- ---------------------------------------------------------------------
-- clients : une ligne par inscription d'un magasin sur le site
-- ---------------------------------------------------------------------
CREATE TABLE clients (
    id_client          INT           AUTO_INCREMENT PRIMARY KEY,
    raison_sociale     VARCHAR(120)  NOT NULL,
    siret              CHAR(14)      NOT NULL UNIQUE,
    nom_contact        VARCHAR(80)   NOT NULL,
    email              VARCHAR(150)  NOT NULL UNIQUE,
    type_magasin       VARCHAR(30)   NOT NULL,   -- boutique_cadeaux, bazar, grande_surface, pret_a_porter,
                                                 -- institut_beaute, tabac_presse, boutique_souvenirs
    ville              VARCHAR(60)   NOT NULL,   -- sert à l'enrichissement par API (geo.api.gouv.fr)
    code_postal        CHAR(5)       NOT NULL,
    date_inscription   DATE          NOT NULL,
    statut_compte      VARCHAR(15)   NOT NULL DEFAULT 'a_traiter',  -- a_traiter, verifie, refuse
    source_inscription VARCHAR(25)   NOT NULL,   -- google_ads, newsletter, salon, bouche_a_oreille, recherche_naturelle
    abonne_newsletter  TINYINT(1)    NOT NULL DEFAULT 0,
    CONSTRAINT chk_clients_statut CHECK (statut_compte IN ('a_traiter', 'verifie', 'refuse'))
);

-- ---------------------------------------------------------------------
-- commandes : table principale (une ligne par commande web)
-- Le montant n'est pas stocké : il se calcule à partir de lignes_commande.
-- ---------------------------------------------------------------------
CREATE TABLE commandes (
    id_commande   INT          AUTO_INCREMENT PRIMARY KEY,
    id_client     INT          NOT NULL,
    date_commande DATE         NOT NULL,
    statut        VARCHAR(15)  NOT NULL,   -- devis_envoye, confirmee, expediee, livree, annulee
    mode_paiement VARCHAR(10)  NOT NULL,   -- virement, lcr, carte
    CONSTRAINT fk_commandes_client FOREIGN KEY (id_client) REFERENCES clients (id_client),
    CONSTRAINT chk_commandes_statut   CHECK (statut IN ('devis_envoye', 'confirmee', 'expediee', 'livree', 'annulee')),
    CONSTRAINT chk_commandes_paiement CHECK (mode_paiement IN ('virement', 'lcr', 'carte'))
);

-- ---------------------------------------------------------------------
-- lignes_commande : table de liaison de la relation plusieurs à plusieurs
-- commandes <-> produits (une commande contient plusieurs produits,
-- un produit figure dans plusieurs commandes).
-- ---------------------------------------------------------------------
CREATE TABLE lignes_commande (
    id_commande      INT           NOT NULL,
    id_produit       INT           NOT NULL,
    quantite         INT           NOT NULL,     -- en unités (multiple de la taille du lot)
    prix_unitaire_ht DECIMAL(8,2)  NOT NULL,     -- prix réellement facturé (remise éventuelle incluse)
    PRIMARY KEY (id_commande, id_produit),
    CONSTRAINT fk_lignes_commande FOREIGN KEY (id_commande) REFERENCES commandes (id_commande),
    CONSTRAINT fk_lignes_produit  FOREIGN KEY (id_produit)  REFERENCES produits (id_produit),
    CONSTRAINT chk_lignes_quantite CHECK (quantite > 0)
);

-- Index pour accélérer les analyses par date
CREATE INDEX idx_commandes_date ON commandes (date_commande);
