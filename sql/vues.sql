-- =====================================================================
-- vues.sql : la vue lue par le script Python, et une procédure stockée
-- À exécuter après schema.sql et data.sql.
-- =====================================================================
USE bazar_b2b;


-- ---------------------------------------------------------------------
-- VUE rfm_clients
-- Une ligne par client qui a déjà acheté, avec les trois mesures
-- de la méthode RFM :
--   R = récence   : nombre de jours depuis sa dernière commande
--   F = fréquence : nombre de commandes passées
--   M = montant   : total dépensé, hors taxes
-- Le script src/pipeline.py lit cette vue : il ne recalcule pas ces mesures,
-- il s'en sert pour donner une note et un segment à chaque client.
--
-- Comme dans analyses.sql, seules les commandes 'confirmee', 'expediee'
-- et 'livree' sont comptées.
-- La récence est mesurée jusqu'à la dernière commande de la base
-- (sous-requête SELECT MAX), pour que le résultat ne change pas selon le jour.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW rfm_clients AS
SELECT
    clients.id_client,
    clients.raison_sociale,
    clients.type_magasin,
    clients.ville,
    clients.code_postal,
    clients.source_inscription,
    clients.abonne_newsletter,
    MIN(commandes.date_commande)                                            AS date_premiere_commande,
    MAX(commandes.date_commande)                                            AS date_derniere_commande,
    DATEDIFF((SELECT MAX(date_commande) FROM commandes),
             MAX(commandes.date_commande))                                  AS recence_jours,
    COUNT(DISTINCT commandes.id_commande)                                   AS frequence_commandes,
    ROUND(SUM(lignes_commande.quantite * lignes_commande.prix_unitaire_ht), 2) AS montant_total_ht
FROM clients
JOIN commandes       ON commandes.id_client         = clients.id_client
JOIN lignes_commande ON lignes_commande.id_commande = commandes.id_commande
WHERE commandes.statut IN ('confirmee', 'expediee', 'livree')
GROUP BY
    clients.id_client,
    clients.raison_sociale,
    clients.type_magasin,
    clients.ville,
    clients.code_postal,
    clients.source_inscription,
    clients.abonne_newsletter;


-- ---------------------------------------------------------------------
-- PROCÉDURE STOCKÉE clients_inactifs_depuis
-- Donne la liste des clients sans commande depuis au moins N jours,
-- les plus gros en premier. Le nombre de jours est un paramètre :
-- on peut donc changer le seuil sans réécrire la requête.
--
-- Exemple d'utilisation :
--     CALL clients_inactifs_depuis(180);   -- inactifs depuis 6 mois ou plus
--     CALL clients_inactifs_depuis(90);    -- inactifs depuis 3 mois ou plus
--
-- DELIMITER : à l'intérieur de la procédure, chaque requête se termine par « ; ».
-- On change donc temporairement le signe de fin en « // » pour que MySQL
-- comprenne que la procédure entière se termine au « // ».
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS clients_inactifs_depuis;

DELIMITER //

CREATE PROCEDURE clients_inactifs_depuis(IN nombre_jours_minimum INT)
BEGIN
    SELECT
        id_client,
        raison_sociale,
        type_magasin,
        ville,
        frequence_commandes,
        montant_total_ht,
        date_derniere_commande,
        recence_jours
    FROM rfm_clients
    WHERE recence_jours >= nombre_jours_minimum
    ORDER BY montant_total_ht DESC;
END //

DELIMITER ;
