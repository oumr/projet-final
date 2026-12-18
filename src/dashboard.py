"""
dashboard.py : le tableau de bord interactif. À lancer après pipeline.py :
    python src/dashboard.py
puis ouvrir http://127.0.0.1:8050 dans le navigateur.

Il lit la table segments_clients (créée par pipeline.py).
Il ne rappelle pas l'API et ne recalcule pas la segmentation.

Question à laquelle il répond : « Quels clients relancer en priorité ce mois-ci ? »
"""

import pandas as pd
import plotly.express as px
from dash import Dash, Input, Output, dash_table, dcc, html

from config import moteur


# =====================================================================
# Lecture des données (une seule fois, au démarrage)
# =====================================================================

clients = pd.read_sql("SELECT * FROM segments_clients", moteur)

# Ordre d'affichage des segments : du plus urgent au moins urgent
ORDRE_SEGMENTS = ["À risque", "À surveiller", "Perdus", "Nouveaux", "Fidèles", "Champions"]

# Couleurs : « À risque » en orange pour attirer l'œil, les autres en bleu
ORANGE = "#f47230"
BLEU = "#257de0"
COULEUR_PAR_SEGMENT = {}
for segment in ORDRE_SEGMENTS:
    if segment == "À risque":
        COULEUR_PAR_SEGMENT[segment] = ORANGE
    else:
        COULEUR_PAR_SEGMENT[segment] = BLEU

# L'action conseillée pour les clients « À risque » (calculée par pipeline.py)
ACTION_A_RISQUE = clients.loc[clients["segment"] == "À risque", "action_conseillee"].iloc[0]

# Listes de choix pour les filtres
liste_types_magasin = sorted(clients["type_magasin"].unique())
liste_regions = sorted(clients["region"].dropna().unique())


# =====================================================================
# Petites fonctions d'affichage
# =====================================================================

def format_euros(montant):
    """Écrit un montant à la française : 175693.4 devient « 175 693 € »."""
    return f"{montant:,.0f} €".replace(",", " ")


def carte_kpi(titre, valeur, detail):
    """Fabrique une carte KPI : un titre, un grand chiffre et une petite explication."""
    return html.Div(
        className="carte-kpi",
        children=[
            html.Div(titre, className="kpi-titre"),
            html.Div(valeur, className="kpi-valeur"),
            html.Div(detail, className="kpi-detail"),
        ],
    )


# =====================================================================
# Mise en page (layout) : ce qu'on voit à l'écran
# =====================================================================

app = Dash(__name__)
app.title = "Clients à relancer"

app.layout = html.Div(
    className="page",
    children=[
        html.H1("Quels clients relancer en priorité ce mois-ci ?"),
        html.P(
            "Segmentation RFM des magasins clients (récence, fréquence, montant). "
            "Données jusqu'au 14/12/2026.",
            className="sous-titre",
        ),

        # --- Les filtres, sur une ligne au-dessus de tout le reste ---
        html.Div(
            className="filtres",
            children=[
                html.Div([
                    html.Label("Type de magasin"),
                    dcc.Dropdown(
                        id="filtre_type_magasin",
                        options=liste_types_magasin,
                        placeholder="Tous les types de magasin",
                    ),
                ]),
                html.Div([
                    html.Label("Région"),
                    dcc.Dropdown(
                        id="filtre_region",
                        options=liste_regions,
                        placeholder="Toutes les régions",
                    ),
                ]),
            ],
        ),

        # --- Les KPI (remplis par le callback) ---
        html.Div(id="zone_kpi", className="ligne-kpi"),

        # --- Les deux graphiques côte à côte ---
        html.Div(
            className="ligne-graphiques",
            children=[
                dcc.Graph(id="graphique_segments"),
                dcc.Graph(id="graphique_regions"),
            ],
        ),

        # --- La liste des clients à relancer ---
        html.H2("Clients à relancer en priorité (segment « À risque »)"),
        html.P("Triés par montant total déjà dépensé : les plus gros clients en premier. "
               "Action conseillée : " + ACTION_A_RISQUE.lower() + ".",
               className="sous-titre"),
        dash_table.DataTable(
            id="tableau_relance",
            columns=[
                {"name": "Magasin", "id": "raison_sociale"},
                {"name": "Type", "id": "type_magasin"},
                {"name": "Ville", "id": "ville"},
                {"name": "Région", "id": "region"},
                {"name": "Commandes", "id": "frequence_commandes"},
                {"name": "Montant total (€ HT)", "id": "montant_total_ht"},
                {"name": "Dernière commande", "id": "date_derniere_commande"},
                {"name": "Jours sans commande", "id": "recence_jours"},
            ],
            page_size=10,
            sort_action="native",
            style_table={"overflowX": "auto"},
            # whiteSpace "normal" : les titres longs passent sur deux lignes
            style_header={"fontWeight": "bold", "backgroundColor": "#f2f2f2",
                          "whiteSpace": "normal", "height": "auto"},
            style_cell={"fontFamily": "Arial", "fontSize": "14px", "padding": "6px",
                        "textAlign": "left"},
        ),
    ],
)


# =====================================================================
# Callback : met à jour les KPI, les graphiques et le tableau
# chaque fois qu'un filtre change
# =====================================================================

@app.callback(
    Output("zone_kpi", "children"),
    Output("graphique_segments", "figure"),
    Output("graphique_regions", "figure"),
    Output("tableau_relance", "data"),
    Input("filtre_type_magasin", "value"),
    Input("filtre_region", "value"),
)
def mettre_a_jour(type_magasin_choisi, region_choisie):
    # 1. On applique les filtres (si un filtre est vide, on garde tout)
    donnees = clients
    if type_magasin_choisi:
        donnees = donnees[donnees["type_magasin"] == type_magasin_choisi]
    if region_choisie:
        donnees = donnees[donnees["region"] == region_choisie]

    a_relancer = donnees[donnees["segment"] == "À risque"]

    # 2. Les KPI
    chiffre_affaires_total = donnees["montant_total_ht"].sum()
    chiffre_affaires_en_jeu = a_relancer["montant_total_ht"].sum()
    if chiffre_affaires_total > 0:
        part_en_jeu = round(100 * chiffre_affaires_en_jeu / chiffre_affaires_total)
    else:
        part_en_jeu = 0

    kpi = [
        carte_kpi("Clients analysés", len(donnees), "magasins ayant déjà acheté"),
        carte_kpi("Chiffre d'affaires", format_euros(chiffre_affaires_total), "total hors taxes"),
        carte_kpi("Clients à relancer", len(a_relancer), "bons clients qui ne commandent plus"),
        carte_kpi("Chiffre d'affaires en jeu", format_euros(chiffre_affaires_en_jeu),
                  f"{part_en_jeu} % du chiffre d'affaires total"),
    ]

    # 3. Graphique 1 : chiffre d'affaires par segment
    par_segment = donnees.groupby("segment", as_index=False).agg(
        chiffre_affaires=("montant_total_ht", "sum"),
        nombre_clients=("id_client", "count"),
    )
    graphique_segments = px.bar(
        par_segment,
        x="chiffre_affaires",
        y="segment",
        orientation="h",
        color="segment",
        color_discrete_map=COULEUR_PAR_SEGMENT,
        category_orders={"segment": ORDRE_SEGMENTS},
        custom_data=["nombre_clients"],
        title="Chiffre d'affaires par segment",
        labels={"chiffre_affaires": "Chiffre d'affaires (€ HT)", "segment": ""},
    )
    graphique_segments.update_traces(
        hovertemplate="<b>%{y}</b><br>%{x:,.0f} € HT<br>%{customdata[0]} clients<extra></extra>"
    )

    # 4. Graphique 2 : nombre de clients à relancer par région (donnée de l'API)
    par_region = a_relancer.groupby("region", as_index=False).agg(
        nombre_clients=("id_client", "count")
    )
    par_region = par_region.sort_values("nombre_clients")
    graphique_regions = px.bar(
        par_region,
        x="nombre_clients",
        y="region",
        orientation="h",
        title="Clients à relancer par région",
        labels={"nombre_clients": "Nombre de clients à relancer", "region": ""},
    )
    graphique_regions.update_traces(
        marker_color=ORANGE,
        hovertemplate="<b>%{y}</b><br>%{x} clients à relancer<extra></extra>",
    )
    # Un nombre de clients est toujours entier : graduations de 1 en 1 (pas de 0,5 client)
    graphique_regions.update_xaxes(dtick=1)

    # Réglages communs aux deux graphiques : fond blanc, pas de légende
    # (les noms sont déjà écrits sur l'axe), grille discrète
    for graphique in [graphique_segments, graphique_regions]:
        graphique.update_layout(
            showlegend=False,
            plot_bgcolor="white",
            paper_bgcolor="white",
            font={"family": "Arial", "color": "#191919"},
            margin={"l": 10, "r": 20, "t": 50, "b": 40},
            bargap=0.35,
        )
        graphique.update_xaxes(gridcolor="#e6e6e6")

    # 5. Le tableau des clients à relancer, les plus gros en premier
    tableau = a_relancer.sort_values("montant_total_ht", ascending=False)
    tableau["montant_total_ht"] = tableau["montant_total_ht"].round()  # montant sans centimes
    tableau["date_derniere_commande"] = tableau["date_derniere_commande"].astype(str)

    return kpi, graphique_segments, graphique_regions, tableau.to_dict("records")


# =====================================================================
# Lancement de l'application
# =====================================================================

if __name__ == "__main__":
    app.run(debug=True)
