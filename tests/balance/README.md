# Simulations Monte-Carlo

Ces simulations chargent les modèles XML et utilisent le moteur de combat Go du serveur, sans Godot ni Nakama. Elles ne modifient pas les modèles. Il faut la version de Go indiquée dans `server/go.mod`.

Le [diagramme de fonctionnement](fonctionnement.mmd) décrit les simulations et le calcul du rapport.

Depuis la racine du dépôt, sous Linux :

```sh
cd server
BALANCE_RUN=1 go test -overlay ../tests/balance/overlay.json -run '^TestMonteCarloReport$' -count=1 -v
```

Sous PowerShell :

```powershell
cd server
$env:BALANCE_RUN = '1'
go test -overlay ../tests/balance/overlay.json -run '^TestMonteCarloReport$' -count=1 -v
Remove-Item Env:BALANCE_RUN
```

L'option `-overlay` permet de garder le simulateur dans ce dossier tout en utilisant les fonctions internes du serveur. Lancer la commande depuis `server` est nécessaire. Par défaut, le rapport simule 1 000 combats de base et 1 000 combats avec un objet aléatoire pour chaque combinaison de héros et d'ennemi, avec un héros contre un ennemi, en salle 1.

## Configurer

Les options suivantes sont des variables d'environnement. Les valeurs sont conservées dans le rapport JSON quand il est demandé.

| Variable              | Défaut     | Rôle                                                                                                                                              |
| --------------------- | ---------- | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| `BALANCE_SAMPLES`     | `1000`     | Combats par combinaison, de 1 à 1 000 000.                                                                                                        |
| `BALANCE_SEED`        | `42`       | Graine entière positive ou nulle, reproductible à code et modèles identiques.                                                                     |
| `BALANCE_MAX_ACTIONS` | `200`      | Limite d'actions de joueurs par combat.                                                                                                           |
| `BALANCE_HERO`        | tous       | Identifiant XML d'un héros, par exemple `MAGE`.                                                                                                   |
| `BALANCE_PARTY`       | `1`        | De 1 à 4 exemplaires du héros testé.                                                                                                              |
| `BALANCE_TEAM`        | non défini | Équipe explicite, par exemple `WARRIOR,ALCHEMIST,NECROMANCER` ; incompatible avec `BALANCE_HERO` et `BALANCE_PARTY`.                              |
| `BALANCE_ENEMY`       | tous       | Identifiant XML d'un ennemi, par exemple `LICH`.                                                                                                  |
| `BALANCE_DUNGEON`     | non défini | Identifiant de transport, par exemple `dungeon_04` ou `hell` ; tire chaque ennemi dans la liste XML du donjon. Incompatible avec `BALANCE_ENEMY`. |
| `BALANCE_ENEMIES`     | `1`        | Nombre d'ennemis par rencontre, de 1 à 4. Sans donjon, ils sont tous du type testé.                                                               |
| `BALANCE_ROOM`        | `1`        | Numéro de salle utilisé pour l'augmentation des statistiques, de 1 à 1 000.                                                                       |
| `BALANCE_DIFFICULTY`  | `moyenne`  | `faible`, `moyenne` ou `elevee`.                                                                                                                  |
| `BALANCE_BOSS`        | `false`    | Avec `true`, applique le niveau Boss du XML au dernier ennemi.                                                                                    |
| `BALANCE_GEAR`        | `{}`       | Objet JSON des emplacements et identifiants d'objets, appliqué à chaque héros.                                                                    |
| `BALANCE_ITEMS`       | `random`   | `none` : profil de base uniquement ; `random` : ajouter un objet aléatoire par combat ; `all` : tester chaque objet individuellement.             |
| `BALANCE_TARGET_MIN`  | `0.35`     | Borne basse indicative du taux de victoire, de 0 à 1.                                                                                             |
| `BALANCE_TARGET_MAX`  | `0.85`     | Borne haute indicative du taux de victoire, de 0 à 1.                                                                                             |
| `BALANCE_OUTPUT`      | non défini | Chemin du fichier JSON à écrire ; un fichier existant est remplacé. Chemin relatif à `server`.                                                    |

Exemple Linux, pour un groupe mixte face à trois ennemis du donjon D04, avec un boss :

```sh
BALANCE_RUN=1 BALANCE_SAMPLES=5000 BALANCE_TEAM=WARRIOR,ALCHEMIST,NECROMANCER \
BALANCE_DUNGEON=dungeon_04 BALANCE_ENEMIES=3 BALANCE_ROOM=8 BALANCE_BOSS=true \
BALANCE_OUTPUT=/tmp/equilibrage.json \
go test -overlay ../tests/balance/overlay.json -run '^TestMonteCarloReport$' -count=1 -v
```

Pour comparer un équipement précis au profil de départ, réutiliser la même graine avec et sans équipement, en désactivant le tirage supplémentaire :

```sh
BALANCE_RUN=1 BALANCE_ITEMS=none BALANCE_HERO=WARRIOR BALANCE_GEAR='{"Weapon":"MilitiaSword","Armor":"BronzeArmor"}' \
go test -overlay ../tests/balance/overlay.json -run '^TestMonteCarloReport$' -count=1 -v
```

Pour tester individuellement les objets sur un affrontement :

```sh
BALANCE_RUN=1 BALANCE_ITEMS=all BALANCE_HERO=ADVENTURER BALANCE_ENEMY=GOBLIN \
go test -overlay ../tests/balance/overlay.json -run '^TestMonteCarloReport$' -count=1 -v
```

Le profil `base` utilise les statistiques de départ et les objets de `BALANCE_GEAR`, s'ils sont fournis. Le profil `objet aléatoire` tire uniformément un objet équipable du catalogue pour chaque combat et l'ajoute ou remplace l'objet du même emplacement dans le profil de base. L'objet tiré est identique pour tous les héros du groupe. Le JSON indique le nombre de tirages de chaque objet dans `itemCounts`. Le taux affiché pour ce profil est celui du mélange, pas celui de chaque objet individuellement. Le catalogue complet est utilisé, y compris les objets chers ou de fin de jeu, sans simuler leur acquisition. Utiliser `all` pour obtenir une ligne par objet : ce mode peut être long avec tous les héros et ennemis.

Les emplacements acceptés sont `Weapon`, `Armor`, `Apparel`, `Artifact1`, `Artifact2` et `Artifact3`. Les types, doublons et limites d'artefacts sont vérifiés. Les autres emplacements de `BALANCE_GEAR` sont conservés ; les combinaisons complètes d'objets ne sont pas toutes énumérées.

## Interpréter

Le tableau indique le taux de victoire parmi les combats terminés, son intervalle de confiance de Wilson à 95 %, le nombre moyen de manches et le nombre de combats interrompus par la limite d'actions. Le JSON contient aussi le nombre de victoires et de défaites, le nombre moyen d'actions et le nombre moyen de survivants lors des victoires. Aucun combat terminé donne un taux affiché de 0 % et un intervalle de 0 à 100 % ; ce n'est pas une estimation exploitable.

Les bornes de 35 % et 85 % sont des repères réglables, pas une définition universelle de l'équilibre. Un diagnostic hors cible signifie que tout l'intervalle de confiance est hors de ces bornes. Avec un ou plusieurs combats interrompus, le diagnostic est toujours « inconclusif » ; augmenter la limite ou examiner un éventuel combat bloqué. Multiplier les comparaisons augmente aussi le risque de faux positifs. Le test ne modifie aucun modèle et ne fait pas échouer la CI pour un taux hors cible.

Chaque rencontre repart à pleine vie. Les ennemis utilisent l'IA et les règles serveur, notamment initiative, régénération, étourdissement, affinités et capacités. Les joueurs simulés ciblent le premier ennemi vivant ; le guerrier protège gratuitement l'allié vivant le plus blessé, l'alchimiste soigne quand au moins un quart des PV manque, et le nécromancien réanime dès que possible. Ces stratégies simples ne représentent pas tous les joueurs.

Les PV et dégâts ennemis sont adaptés au début de la rencontre selon le rapport entre le nombre de héros vivants et le nombre d'ennemis. Le facteur est `(héros / ennemis)^0,85` lorsque les héros sont en sous-nombre et `(héros / ennemis)^1,8` lorsqu'ils sont en surnombre, limité entre 0,3 et 1,8 ; il vaut 1 à effectifs égaux. Il se cumule avec la progression de salle et la difficulté. Le simulateur applique la même règle que le serveur.

Les résultats concernent des rencontres isolées, pas une expédition complète : progression entre salles, carte, butin, économie, choix stratégiques et épuisement des ressources entre combats ne sont pas simulés. Les groupes et équipements ne sont pas exhaustivement énumérés. Comparer plusieurs scénarios avant de conclure qu'un modèle est déséquilibré.