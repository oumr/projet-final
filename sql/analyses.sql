-- =====================================================================
-- analyses.sql : les questions métier résolues en SQL
-- Problématique : « Quels clients relancer en priorité ce mois-ci ? »
-- À exécuter après schema.sql et data.sql (pas nécessaire au pipeline).
--
-- Règle commune à toutes les requêtes : une commande compte dans le
-- chiffre d'affaires (CA) si son statut est confirmee, expediee ou livree.
-- Les commandes annulee et devis_envoye (simple proposition) sont exclues.
-- Le montant d'une commande n'est pas stocké : il se calcule avec
-- SUM(quantite * prix_unitaire_ht) sur lignes_commande.
-- =====================================================================
USE bazar_b2b;


-- ---------------------------------------------------------------------
-- Question 1 : comment le chiffre d'affaires évolue-t-il mois par mois ?
-- Y a-t-il une saisonnalité ?
-- Notions : WHERE, GROUP BY, ORDER BY, jointure de 2 tables.
-- ---------------------------------------------------------------------
SELECT
    DATE_FORMAT(c.date_commande, '%Y-%m')          AS mois,
    COUNT(DISTINCT c.id_commande)                  AS nb_commandes,
    ROUND(SUM(l.quantite * l.prix_unitaire_ht), 2) AS ca_ht
FROM commandes c
JOIN lignes_commande l ON l.id_commande = c.id_commande
WHERE c.statut IN ('confirmee', 'expediee', 'livree')
GROUP BY mois
ORDER BY mois;
-- Lecture : pics de septembre à novembre (commandes de Noël), creux en été.
-- Décembre 2026 est incomplet : les données s'arrêtent le 14/12/2026.


-- ---------------------------------------------------------------------
-- Question 2 : quels univers de produits se vendent le plus, et à quelle saison ?
-- Notions : jointure de 4 tables, GROUP BY, ORDER BY, CASE.
-- ---------------------------------------------------------------------
SELECT
    cat.univers,
    ROUND(SUM(CASE WHEN MONTH(c.date_commande) IN (12, 1, 2)  THEN l.quantite * l.prix_unitaire_ht ELSE 0 END)) AS ca_hiver,
    ROUND(SUM(CASE WHEN MONTH(c.date_commande) IN (3, 4, 5)   THEN l.quantite * l.prix_unitaire_ht ELSE 0 END)) AS ca_printemps,
    ROUND(SUM(CASE WHEN MONTH(c.date_commande) IN (6, 7, 8)   THEN l.quantite * l.prix_unitaire_ht ELSE 0 END)) AS ca_ete,
    ROUND(SUM(CASE WHEN MONTH(c.date_commande) IN (9, 10, 11) THEN l.quantite * l.prix_unitaire_ht ELSE 0 END)) AS ca_automne,
    ROUND(SUM(l.quantite * l.prix_unitaire_ht))                                                                AS ca_total
FROM commandes c
JOIN lignes_commande l ON l.id_commande  = c.id_commande
JOIN produits p        ON p.id_produit   = l.id_produit
JOIN categories cat    ON cat.id_categorie = p.id_categorie
WHERE c.statut IN ('confirmee', 'expediee', 'livree')
GROUP BY cat.univers
ORDER BY ca_total DESC;
-- Lecture : le Textile domine et explose en automne ; « Saison été »
-- ne se vend qu'au printemps et en été. Une relance doit tenir compte de la saison.


-- ---------------------------------------------------------------------
-- Question 3 : quels types de magasin rapportent le plus, et avec quel panier moyen ?
-- Notions : CTE (WITH), GROUP BY, ORDER BY.
-- La CTE calcule d'abord le montant de chaque commande ; on regroupe ensuite
-- par type de magasin. Sans elle, le panier moyen serait faux (moyenne des lignes
-- au lieu de la moyenne des commandes).
-- ---------------------------------------------------------------------
WITH montant_commandes AS (
    SELECT
        c.id_commande,
        c.id_client,
        SUM(l.quantite * l.prix_unitaire_ht) AS montant_ht
    FROM commandes c
    JOIN lignes_commande l ON l.id_commande = c.id_commande
    WHERE c.statut IN ('confirmee', 'expediee', 'livree')
    GROUP BY c.id_commande, c.id_client
)
SELECT
    cl.type_magasin,
    COUNT(DISTINCT cl.id_client)  AS nb_clients_acheteurs,
    COUNT(*)                      AS nb_commandes,
    ROUND(SUM(m.montant_ht))      AS ca_ht,
    ROUND(AVG(m.montant_ht))      AS panier_moyen_ht
FROM montant_commandes m
JOIN clients cl ON cl.id_client = m.id_client
GROUP BY cl.type_magasin
ORDER BY ca_ht DESC;
-- Lecture : les boutiques de cadeaux font le plus de CA ; les grandes surfaces
-- sont peu nombreuses mais ont de loin le plus gros panier.


-- ---------------------------------------------------------------------
-- Question 4 (question centrale) : quels bons clients ont arrêté de commander ?
-- = au moins 5 commandes passées, mais plus rien depuis plus de 180 jours.
-- Notions : sous-requête, GROUP BY, HAVING, ORDER BY, LIMIT.
-- La sous-requête donne la date de la dernière commande de la base : on mesure
-- l'inactivité par rapport à la fin des données, pas à la date du jour
-- (sinon le résultat changerait chaque jour).
-- ---------------------------------------------------------------------
SELECT
    cl.id_client,
    cl.raison_sociale,
    cl.type_magasin,
    cl.ville,
    COUNT(DISTINCT c.id_commande)                  AS nb_commandes,
    ROUND(SUM(l.quantite * l.prix_unitaire_ht))    AS ca_ht,
    MAX(c.date_commande)                           AS derniere_commande,
    DATEDIFF((SELECT MAX(date_commande) FROM commandes),
             MAX(c.date_commande))                 AS jours_sans_commande
FROM clients cl
JOIN commandes c       ON c.id_client   = cl.id_client
JOIN lignes_commande l ON l.id_commande = c.id_commande
WHERE c.statut IN ('confirmee', 'expediee', 'livree')
GROUP BY cl.id_client, cl.raison_sociale, cl.type_magasin, cl.ville
HAVING nb_commandes >= 5
   AND jours_sans_commande > 180
ORDER BY ca_ht DESC
LIMIT 15;
-- Lecture : liste des clients à relancer en premier, les plus gros CA en tête.


-- ---------------------------------------------------------------------
-- Question 5 : quelle source d'inscription amène les clients les plus fiables ?
-- (taux de comptes vérifiés et taux de clients qui ont vraiment acheté)
-- Notions : sous-requête dans un IN, GROUP BY, ORDER BY.
-- ---------------------------------------------------------------------
SELECT
    source_inscription,
    COUNT(*)                                     AS nb_inscrits,
    SUM(statut_compte = 'verifie')               AS nb_verifies,
    SUM(id_client IN (SELECT id_client
                      FROM commandes
                      WHERE statut IN ('confirmee', 'expediee', 'livree')))
                                                 AS nb_acheteurs,
    ROUND(100 * SUM(id_client IN (SELECT id_client
                                  FROM commandes
                                  WHERE statut IN ('confirmee', 'expediee', 'livree')))
              / COUNT(*), 1)                     AS taux_conversion_pct
FROM clients
GROUP BY source_inscription
ORDER BY taux_conversion_pct DESC;
-- Lecture : le salon convertit 100 % de ses inscrits ; Google Ads attire
-- beaucoup d'inscriptions refusées ou sans achat.


-- ---------------------------------------------------------------------
-- Question 6 : quels clients vérifiés ne sont jamais passés à l'achat ?
-- (une autre cible de relance : des comptes validés qui n'ont rien commandé)
-- Notions : sous-requête NOT EXISTS, WHERE, ORDER BY.
-- ---------------------------------------------------------------------
SELECT
    cl.id_client,
    cl.raison_sociale,
    cl.type_magasin,
    cl.source_inscription,
    cl.date_inscription,
    cl.abonne_newsletter
FROM clients cl
WHERE cl.statut_compte = 'verifie'
  AND NOT EXISTS (SELECT 1
                  FROM commandes c
                  WHERE c.id_client = cl.id_client)
ORDER BY cl.date_inscription;


-- ---------------------------------------------------------------------
-- Question 7 : quels sont les 10 meilleurs clients, et sont-ils encore actifs ?
-- Notions : jointure de 3 tables, GROUP BY, ORDER BY, LIMIT.
-- ---------------------------------------------------------------------
SELECT
    cl.raison_sociale,
    cl.type_magasin,
    COUNT(DISTINCT c.id_commande)                AS nb_commandes,
    ROUND(SUM(l.quantite * l.prix_unitaire_ht))  AS ca_ht,
    MAX(c.date_commande)                         AS derniere_commande
FROM clients cl
JOIN commandes c       ON c.id_client   = cl.id_client
JOIN lignes_commande l ON l.id_commande = c.id_commande
WHERE c.statut IN ('confirmee', 'expediee', 'livree')
GROUP BY cl.id_client, cl.raison_sociale, cl.type_magasin
ORDER BY ca_ht DESC
LIMIT 10;
-- Lecture : plusieurs clients du top 10 n'ont plus commandé depuis mai-juin 2026 :
-- perdre un gros client coûte cher, ce qui justifie le tableau de bord de relance.
