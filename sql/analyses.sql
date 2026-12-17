-- =====================================================================
-- analyses.sql : les questions métier résolues en SQL
-- Problématique : « Quels clients relancer en priorité ce mois-ci ? »
-- À exécuter après schema.sql et data.sql (pas nécessaire au pipeline).
--
-- Règle commune à toutes les requêtes :
--   une commande compte dans le chiffre d'affaires si son statut est
--   'confirmee', 'expediee' ou 'livree'.
--   Les commandes 'annulee' et 'devis_envoye' (simple proposition) sont exclues.
--
-- Rappel : le montant d'une commande n'est pas stocké dans la base.
-- On le calcule : quantité × prix unitaire, additionné sur les lignes de commande.
-- =====================================================================
USE bazar_b2b;


-- ---------------------------------------------------------------------
-- Question 1 : comment le chiffre d'affaires évolue-t-il mois par mois ?
-- Notions utilisées : JOIN, WHERE, GROUP BY, ORDER BY.
-- ---------------------------------------------------------------------
SELECT
    DATE_FORMAT(commandes.date_commande, '%Y-%m')                              AS mois,
    COUNT(DISTINCT commandes.id_commande)                                      AS nombre_commandes,
    ROUND(SUM(lignes_commande.quantite * lignes_commande.prix_unitaire_ht), 2) AS chiffre_affaires_ht
FROM commandes
JOIN lignes_commande ON lignes_commande.id_commande = commandes.id_commande
WHERE commandes.statut IN ('confirmee', 'expediee', 'livree')
GROUP BY mois
ORDER BY mois;
-- Ce qu'on lit : des pics de septembre à novembre (commandes pour Noël)
-- et un creux en été. Décembre 2026 est incomplet (données jusqu'au 14/12/2026).


-- ---------------------------------------------------------------------
-- Question 2 : quels univers de produits rapportent le plus, et à quelle saison ?
-- Notions utilisées : jointure de 4 tables, WHERE, GROUP BY, ORDER BY, CASE.
-- CASE fonctionne comme un « si » : si le mois est en hiver, on compte le
-- montant dans la colonne hiver, sinon on compte 0.
-- ---------------------------------------------------------------------
SELECT
    categories.univers,
    ROUND(SUM(CASE WHEN MONTH(commandes.date_commande) IN (12, 1, 2)
                   THEN lignes_commande.quantite * lignes_commande.prix_unitaire_ht
                   ELSE 0 END)) AS chiffre_affaires_hiver,
    ROUND(SUM(CASE WHEN MONTH(commandes.date_commande) IN (3, 4, 5)
                   THEN lignes_commande.quantite * lignes_commande.prix_unitaire_ht
                   ELSE 0 END)) AS chiffre_affaires_printemps,
    ROUND(SUM(CASE WHEN MONTH(commandes.date_commande) IN (6, 7, 8)
                   THEN lignes_commande.quantite * lignes_commande.prix_unitaire_ht
                   ELSE 0 END)) AS chiffre_affaires_ete,
    ROUND(SUM(CASE WHEN MONTH(commandes.date_commande) IN (9, 10, 11)
                   THEN lignes_commande.quantite * lignes_commande.prix_unitaire_ht
                   ELSE 0 END)) AS chiffre_affaires_automne,
    ROUND(SUM(lignes_commande.quantite * lignes_commande.prix_unitaire_ht)) AS chiffre_affaires_total
FROM commandes
JOIN lignes_commande ON lignes_commande.id_commande = commandes.id_commande
JOIN produits        ON produits.id_produit         = lignes_commande.id_produit
JOIN categories      ON categories.id_categorie     = produits.id_categorie
WHERE commandes.statut IN ('confirmee', 'expediee', 'livree')
GROUP BY categories.univers
ORDER BY chiffre_affaires_total DESC;
-- Ce qu'on lit : le Textile domine et explose en automne ;
-- « Saison été » ne se vend qu'au printemps et en été.


-- ---------------------------------------------------------------------
-- Question 3 : quels types de magasin rapportent le plus, et quel est leur panier moyen ?
-- Notions utilisées : CTE (WITH), JOIN, GROUP BY, ORDER BY.
-- Étape 1 (le WITH) : on calcule le montant de chaque commande.
-- Étape 2 : on regroupe ces montants par type de magasin.
-- ---------------------------------------------------------------------
WITH montant_par_commande AS (
    SELECT
        commandes.id_commande,
        commandes.id_client,
        SUM(lignes_commande.quantite * lignes_commande.prix_unitaire_ht) AS montant_ht
    FROM commandes
    JOIN lignes_commande ON lignes_commande.id_commande = commandes.id_commande
    WHERE commandes.statut IN ('confirmee', 'expediee', 'livree')
    GROUP BY commandes.id_commande, commandes.id_client
)
SELECT
    clients.type_magasin,
    COUNT(DISTINCT clients.id_client)          AS nombre_clients_acheteurs,
    COUNT(*)                                   AS nombre_commandes,
    ROUND(SUM(montant_par_commande.montant_ht)) AS chiffre_affaires_ht,
    ROUND(AVG(montant_par_commande.montant_ht)) AS panier_moyen_ht
FROM montant_par_commande
JOIN clients ON clients.id_client = montant_par_commande.id_client
GROUP BY clients.type_magasin
ORDER BY chiffre_affaires_ht DESC;
-- Ce qu'on lit : les boutiques de cadeaux font le plus de chiffre d'affaires ;
-- les grandes surfaces sont peu nombreuses mais ont le plus gros panier.


-- ---------------------------------------------------------------------
-- Question 4 (la question centrale) : quels bons clients ont arrêté de commander ?
-- Un « bon client arrêté » = au moins 5 commandes, mais plus rien depuis plus de 180 jours.
-- Notions utilisées : jointure de 3 tables, sous-requête, GROUP BY, HAVING, ORDER BY, LIMIT.
-- La sous-requête (SELECT MAX(date_commande) FROM commandes) donne la date de la
-- dernière commande de toute la base : on compte les jours d'inactivité jusqu'à
-- cette date, pour que le résultat ne change pas selon le jour où on lance la requête.
-- ---------------------------------------------------------------------
SELECT
    clients.id_client,
    clients.raison_sociale,
    clients.type_magasin,
    clients.ville,
    COUNT(DISTINCT commandes.id_commande)                                   AS nombre_commandes,
    ROUND(SUM(lignes_commande.quantite * lignes_commande.prix_unitaire_ht)) AS chiffre_affaires_ht,
    MAX(commandes.date_commande)                                            AS date_derniere_commande,
    DATEDIFF((SELECT MAX(date_commande) FROM commandes),
             MAX(commandes.date_commande))                                  AS jours_sans_commande
FROM clients
JOIN commandes       ON commandes.id_client         = clients.id_client
JOIN lignes_commande ON lignes_commande.id_commande = commandes.id_commande
WHERE commandes.statut IN ('confirmee', 'expediee', 'livree')
GROUP BY clients.id_client, clients.raison_sociale, clients.type_magasin, clients.ville
HAVING nombre_commandes >= 5
   AND jours_sans_commande > 180
ORDER BY chiffre_affaires_ht DESC
LIMIT 15;
-- Ce qu'on lit : la liste des clients à relancer en premier, les plus gros en tête.


-- ---------------------------------------------------------------------
-- Question 5 : quelle source d'inscription amène les clients qui achètent vraiment ?
-- Notions utilisées : CTE (WITH), LEFT JOIN, GROUP BY, ORDER BY.
-- Étape 1 (le WITH) : la liste des clients qui ont passé au moins une commande.
-- Étape 2 : LEFT JOIN garde TOUS les inscrits, même ceux qui ne sont pas dans
-- la liste des acheteurs (pour eux, acheteurs.id_client est vide et n'est pas compté).
-- ---------------------------------------------------------------------
WITH acheteurs AS (
    SELECT DISTINCT id_client
    FROM commandes
    WHERE statut IN ('confirmee', 'expediee', 'livree')
)
SELECT
    clients.source_inscription,
    COUNT(*)                                             AS nombre_inscrits,
    COUNT(acheteurs.id_client)                           AS nombre_acheteurs,
    ROUND(100 * COUNT(acheteurs.id_client) / COUNT(*), 1) AS pourcentage_acheteurs
FROM clients
LEFT JOIN acheteurs ON acheteurs.id_client = clients.id_client
GROUP BY clients.source_inscription
ORDER BY pourcentage_acheteurs DESC;
-- Ce qu'on lit : le salon transforme 100 % de ses inscrits en acheteurs ;
-- Google Ads amène beaucoup d'inscrits qui n'achètent pas.


-- ---------------------------------------------------------------------
-- Question 6 : quels clients vérifiés n'ont jamais rien commandé ?
-- (une autre cible de relance : des comptes validés mais jamais actifs)
-- Notions utilisées : sous-requête avec NOT IN, WHERE, ORDER BY.
-- ---------------------------------------------------------------------
SELECT
    clients.id_client,
    clients.raison_sociale,
    clients.type_magasin,
    clients.source_inscription,
    clients.date_inscription
FROM clients
WHERE clients.statut_compte = 'verifie'
  AND clients.id_client NOT IN (SELECT id_client FROM commandes)
ORDER BY clients.date_inscription;


-- ---------------------------------------------------------------------
-- Question 7 : quels sont les 10 meilleurs clients, et commandent-ils encore ?
-- Notions utilisées : jointure de 3 tables, WHERE, GROUP BY, ORDER BY, LIMIT.
-- ---------------------------------------------------------------------
SELECT
    clients.raison_sociale,
    clients.type_magasin,
    COUNT(DISTINCT commandes.id_commande)                                   AS nombre_commandes,
    ROUND(SUM(lignes_commande.quantite * lignes_commande.prix_unitaire_ht)) AS chiffre_affaires_ht,
    MAX(commandes.date_commande)                                            AS date_derniere_commande
FROM clients
JOIN commandes       ON commandes.id_client         = clients.id_client
JOIN lignes_commande ON lignes_commande.id_commande = commandes.id_commande
WHERE commandes.statut IN ('confirmee', 'expediee', 'livree')
GROUP BY clients.id_client, clients.raison_sociale, clients.type_magasin
ORDER BY chiffre_affaires_ht DESC
LIMIT 10;
-- Ce qu'on lit : 6 des 10 meilleurs clients n'ont plus commandé depuis mai-juin 2026.
-- Perdre un gros client coûte cher : c'est ce qui justifie le tableau de bord de relance.
