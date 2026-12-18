"""
config.py : la connexion à la base MySQL, écrite une seule fois.

pipeline.py et dashboard.py importent tous les deux la variable « moteur »
depuis ce fichier, avec : from config import moteur

Le mot de passe n'est pas écrit dans le code : il est lu dans le fichier .env
(qui n'est pas envoyé sur GitHub).
"""

import os

from dotenv import load_dotenv
from sqlalchemy import create_engine

# Lit le fichier .env et met ses valeurs à disposition dans os.getenv(...)
load_dotenv()

hote = os.getenv("BASE_HOTE", "localhost")
port = os.getenv("BASE_PORT", "3306")
utilisateur = os.getenv("BASE_UTILISATEUR", "root")
mot_de_passe = os.getenv("BASE_MOT_DE_PASSE", "")
nom_base = os.getenv("BASE_NOM", "bazar_b2b")

# Adresse de connexion au format attendu par SQLAlchemy :
# mysql+pymysql://utilisateur:mot_de_passe@hote:port/nom_base
adresse_connexion = (
    f"mysql+pymysql://{utilisateur}:{mot_de_passe}@{hote}:{port}/{nom_base}"
    "?charset=utf8mb4"
)

# Le « moteur » SQLAlchemy : c'est lui qu'on donne à pandas
# pour lire (read_sql) et écrire (to_sql) dans la base.
moteur = create_engine(adresse_connexion)
