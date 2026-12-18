"""
pipeline.py : prépare les données du tableau de bord. À lancer une seule fois :
    python src/pipeline.py

Étapes :
    1. Lire la vue rfm_clients (calculée par MySQL, voir sql/vues.sql)
    2. Enrichir avec l'API geo.api.gouv.fr (département, région, population)
    3. Appliquer l'algorithme : la segmentation RFM
    4. Écrire le résultat dans une nouvelle table MySQL : segments_clients

Le tableau de bord (dashboard.py) lit ensuite cette table, sans rappeler l'API.
"""

import pandas as pd
import requests

from config import moteur


# =====================================================================
# Étape 1 : lire la vue
# =====================================================================

def lire_vue_rfm():
    """Lit la vue rfm_clients et la renvoie sous forme de tableau pandas."""
    clients = pd.read_sql("SELECT * FROM rfm_clients", moteur)
    print(f"Étape 1 : {len(clients)} clients lus depuis la vue rfm_clients")
    return clients


# =====================================================================
# Étape 2 : enrichir avec l'API geo.api.gouv.fr
# =====================================================================

def infos_commune(nom_ville, code_postal):
    """
    Interroge l'API geo.api.gouv.fr pour une ville.
    On envoie le nom ET le code postal, pour éviter les villes homonymes
    (exemple : il existe plusieurs communes appelées Valence).
    Renvoie un dictionnaire avec le département, la région et la population,
    ou None si la ville n'est pas trouvée ou si l'API ne répond pas.
    """
    try:
        reponse = requests.get(
            "https://geo.api.gouv.fr/communes",
            params={
                "nom": nom_ville,
                "codePostal": code_postal,
                "fields": "nom,departement,region,population",
                "limit": 1,
            },
            timeout=10,  # on n'attend pas plus de 10 secondes
        )
        reponse.raise_for_status()  # erreur claire si l'API répond mal
    except requests.RequestException:
        print(f"   L'API n'a pas répondu pour {nom_ville}")
        return None

    resultats = reponse.json()
    if len(resultats) == 0:
        print(f"   Ville introuvable : {nom_ville} ({code_postal})")
        return None

    commune = resultats[0]
    return {
        "departement": commune["departement"]["nom"],
        "region": commune["region"]["nom"],
        "population_ville": commune["population"],
    }


def enrichir_avec_api(clients):
    """
    Ajoute à chaque client le département, la région et la population de sa ville.
    On appelle l'API une seule fois par ville (et non une fois par client).
    """
    villes = clients[["ville", "code_postal"]].drop_duplicates()

    informations = []
    for ligne in villes.itertuples():
        commune = infos_commune(ligne.ville, ligne.code_postal)
        if commune is not None:
            commune["ville"] = ligne.ville
            commune["code_postal"] = ligne.code_postal
            informations.append(commune)

    villes_enrichies = pd.DataFrame(informations)
    print(f"Étape 2 : {len(villes_enrichies)} villes sur {len(villes)} trouvées par l'API")

    # merge = l'équivalent d'un LEFT JOIN en SQL :
    # on garde tous les clients, même si leur ville n'a pas été trouvée.
    return clients.merge(villes_enrichies, on=["ville", "code_postal"], how="left")


# =====================================================================
# Étape 3 : l'algorithme de segmentation RFM
# =====================================================================
#
# Pourquoi la segmentation RFM ?
# Notre question est : « quels clients relancer en priorité ? ».
# La méthode RFM répond exactement à cela en regardant trois choses :
#   R (récence)   : depuis quand le client n'a pas commandé
#   F (fréquence) : combien de fois il a commandé
#   M (montant)   : combien il a dépensé
# Un client qui commandait souvent (F élevé) mais qui ne commande plus
# (R mauvais) est un bon client en train de partir : c'est lui qu'il faut
# relancer en premier. La méthode est simple, connue en marketing, et chaque
# résultat s'explique facilement (contrairement à un algorithme « boîte noire »).
#
# Fonctionnement :
#   1. On classe les clients du meilleur au moins bon sur chaque critère,
#      puis on les répartit en 5 groupes de même taille : note de 1 à 5.
#   2. On combine les notes R et F pour donner un segment à chaque client.

def calculer_note(colonne, plus_petit_est_meilleur):
    """
    Donne une note de 1 (moins bon) à 5 (meilleur) à chaque client,
    en répartissant les clients en 5 groupes de même taille.
    Pour la récence, un petit nombre de jours est meilleur : on inverse les notes.
    """
    if plus_petit_est_meilleur:
        notes = [5, 4, 3, 2, 1]
    else:
        notes = [1, 2, 3, 4, 5]

    # rank() classe les clients (1er, 2e, 3e...) : cela évite les ex aequo
    # qui empêcheraient de faire 5 groupes de même taille.
    classement = colonne.rank(method="first")
    return pd.qcut(classement, q=5, labels=notes).astype(int)


def donner_segment(note_recence, note_frequence):
    """Donne un segment au client selon ses notes de récence et de fréquence."""
    if note_recence >= 4 and note_frequence >= 4:
        return "Champions"
    if note_recence >= 3 and note_frequence >= 3:
        return "Fidèles"
    if note_recence <= 2 and note_frequence >= 3:
        return "À risque"
    if note_recence >= 4 and note_frequence <= 2:
        return "Nouveaux"
    if note_recence <= 2 and note_frequence <= 2:
        return "Perdus"
    return "À surveiller"


# Pour chaque segment : la priorité de relance et l'action conseillée
PRIORITE_PAR_SEGMENT = {
    "À risque": "1 - Haute",
    "À surveiller": "2 - Moyenne",
    "Perdus": "3 - Basse",
    "Nouveaux": "3 - Basse",
    "Fidèles": "4 - Aucune",
    "Champions": "4 - Aucune",
}

ACTION_PAR_SEGMENT = {
    "À risque": "Appeler le client et proposer une remise de retour",
    "À surveiller": "Envoyer les nouveautés de la saison",
    "Perdus": "Inclure dans une campagne e-mail de réactivation",
    "Nouveaux": "Envoyer un e-mail de bienvenue avec les meilleures ventes",
    "Fidèles": "Proposer le programme de fidélité",
    "Champions": "Remercier et donner un accès en avant-première",
}


def segmenter_clients(clients):
    """Calcule les notes R, F, M puis le segment, la priorité et l'action de chaque client."""
    clients["note_recence"] = calculer_note(clients["recence_jours"], plus_petit_est_meilleur=True)
    clients["note_frequence"] = calculer_note(clients["frequence_commandes"], plus_petit_est_meilleur=False)
    clients["note_montant"] = calculer_note(clients["montant_total_ht"], plus_petit_est_meilleur=False)

    # Score RFM sous forme de texte, par exemple "155" = récence 1, fréquence 5, montant 5
    clients["score_rfm"] = (
        clients["note_recence"].astype(str)
        + clients["note_frequence"].astype(str)
        + clients["note_montant"].astype(str)
    )

    segments = []
    for ligne in clients.itertuples():
        segments.append(donner_segment(ligne.note_recence, ligne.note_frequence))
    clients["segment"] = segments

    clients["priorite_relance"] = clients["segment"].map(PRIORITE_PAR_SEGMENT)
    clients["action_conseillee"] = clients["segment"].map(ACTION_PAR_SEGMENT)

    print("Étape 3 : segmentation RFM terminée")
    print(clients["segment"].value_counts().to_string())
    return clients


# =====================================================================
# Étape 4 : écrire le résultat dans MySQL
# =====================================================================

def ecrire_resultats(clients, nom_table):
    """
    Écrit le tableau dans une table MySQL.
    if_exists="replace" : si on relance le pipeline, la table est remplacée
    (on n'ajoute pas de doublons).
    """
    clients.to_sql(nom_table, moteur, if_exists="replace", index=False)
    print(f"Étape 4 : {len(clients)} lignes écrites dans la table {nom_table}")


# =====================================================================
# Programme principal
# =====================================================================

if __name__ == "__main__":
    clients = lire_vue_rfm()
    clients = enrichir_avec_api(clients)
    clients = segmenter_clients(clients)
    ecrire_resultats(clients, nom_table="segments_clients")
    print("Pipeline terminé.")
