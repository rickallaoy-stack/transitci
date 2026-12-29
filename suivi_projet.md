# Suivi de Projet : Transit-ci ivoire

**Objectif :** Devenir la référence absolue du transport informel et multimodal à Abidjan (Sotra, Gbaka, Woro-woro).

---

## 📌 Les 7 Axes Stratégiques

1. **Le Terrain d'abord**
   - [ ] Fiches par mode (embarquement gare vs hélage sur corridor, prix, attente, limites géographiques).
   - [ ] Observations et entretiens dans les gares (Adjamé, Yopougon, Plateau, etc.).

2. **Modélisation des Règles d'Embarquement**
   - [ ] Adaptation du GTFS-Flex et du champ `continuous_pickup` (`routes.txt`).
   - [ ] Distinction claire : Transport structuré (gares obligatoires) vs Informel (hélage flexible).

3. **Moteur de Choix Multicritère**
   - [ ] Sortir des 3 options fixes : Algorithme Pareto-optimal (Temps, Prix/Budget, Confort, Robustesse).
   - [ ] Contrainte dure sur le budget de l'usager.

4. **Accessibilité Sans Savoir Lire ni Écrire (Text-Free & Voice)**
   - [ ] Pictogrammes forts, codes couleurs par commune/transport (Woro-woro orange, Gbaka rouge, Sotra vert).
   - [ ] Assistant vocal (Gemini) pour exprimer sa destination en langage naturel.

5. **Mode Offline (Résilience)**
   - [ ] Stockage local (SQLite / Isar) des données essentielles.
   - [ ] Cartographie hors-ligne avec **PMTiles** (Protomaps / OSM) optimisée pour Galaxy A15.

6. **Exactitude & Fiabilité (Crowdsourcing)**
   - [ ] Indicateurs de performance (erreur de prix, erreur de temps).
   - [ ] Système de signalement terrain avec score de confiance et expiration.

7. **Cadre Légal & Institutionnel**
   - [ ] Conformité ARTCI (Loi 2013-450 sur les données personnelles et géolocalisation).
   - [ ] Alignement / Partenariat potentiel avec l'**AMUGA** (Autorité de la mobilité urbaine dans le Grand Abidjan).
   - [ ] Configuration Google Play (Data Safety, politique de confidentialité, permissions background location).

---

## 🚀 Méthode Quotidienne (Anti-Gaspillage de Quotas)
- **1 session = 1 micro-tâche ciblée.**
- Mettre à jour ce fichier à chaque fin de micro-tâche pour garder le cap sans ré-expliquer tout le contexte.
