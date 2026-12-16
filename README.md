# Blades and Sorcery VII

Jeu de donjon au tour par tour en français. Le projet utilise **Godot 4.5.1 standard et GDScript**. Il fonctionne hors ligne, sans .NET, serveur, Docker ni compte distant.

## Jouer ou modifier le jeu

- **Jouer sous Windows x64** en lançant [BladesAndSorceryVII.exe](builds/BladesAndSorceryVII.exe). Les ressources sont intégrées à l’exécutable.
- **Ouvrir l’éditeur** en double-cliquant sur [Ouvrir Godot.cmd](Ouvrir%20Godot.cmd), puis utiliser **F5**. La scène de départ est [main.tscn](main.tscn).
- **Sur une autre machine**, importer [project.godot](project.godot) dans Godot 4.5.1 standard. L’éditeur portable de ce poste, ses modèles d’export Windows et l’exécutable généré restent dans les dossiers locaux `.tools/` et `builds/`, ignorés par Git.

## Première partie

Le menu démarre sur **Joueur 1**. Le bouton en haut à gauche permet de choisir **Joueur 2** ou **Administration**. Chaque profil possède sa propre liste d’aventures.

Lancer **Nouvelle aventure**, saisir un nom, choisir une classe, une personnalité et un artefact. Les statistiques à gauche tiennent compte de ces choix. Les ennemis les plus rapides peuvent attaquer dès l’entrée dans une salle. La vitesse décide de l’initiative et l’agilité peut donner un tour supplémentaire.

| Commande | Effet |
| --- | --- |
| Clic sur un ennemi ou touches 1 à 3 | Attaquer la cible numérotée |
| Survol d’un combattant | Voir ses dégâts, ses faiblesses et ses résistances |
| Clic sur le héros ou I | Ouvrir le sac, l’équipement et les statistiques |
| Clic ou glisser-déposer | Équiper, remplacer ou retirer un objet |
| J ou F1 | Consulter le journal ou l’aide |
| Entrée après un combat | Avancer ou terminer le donjon |
| Échap | Fermer la fenêtre active, revenir au menu ou mettre en pause |
| F11 | Basculer le plein écran |

La fuite coûte 3 PV et fait perdre le butin de la salle. Elle est impossible dans la dernière salle. Une victoire transfère le butin dans le sac. Les trésors ajoutent leur valeur au score. Les parties terminées restent consultables dans **Mes aventures**.

## Sauvegardes et réglages

Chaque tour et chaque changement d’équipement déclenchent une sauvegarde. La pause permet aussi de sauvegarder manuellement. Pour reprendre une aventure, sélectionner le bon profil puis **Mes aventures → Reprendre**. La reprise restaure les ennemis, le tour, l’équipement, le journal et l’état du générateur aléatoire.

Godot utilise `user://`, soit habituellement `%APPDATA%\Godot\app_userdata\Blades and Sorcery VII\` sous Windows. Dans l’éditeur, **Projet → Ouvrir le dossier de données utilisateur** permet de le retrouver.

- `settings.json` contient les préférences et les réglages partagés.
- `saves/<profil>/<identifiant>.json` contient une aventure. En cas de fichier illisible, la dernière copie valide `.bak` est utilisée si elle existe. L’effacement depuis le jeu supprime également cette copie.
- **Administration → Gestion du jeu** donne accès aux règles de combat, à la longueur des donjons, au bestiaire, aux profils et à l’export CSV. Les profils locaux sont accessibles sans mot de passe.

## Portage

Le jeu reprend les trois classes, six personnalités, neuf artefacts initiaux, sept décors de salle, six familles d’ennemis, quatre rangs et 121 objets. Les images et les sons proviennent du projet d’origine. Les trois copies de bruitages WAV dont la taille RIFF était erronée ont été corrigées pour l’import Godot.

- Les donjons comptent 200 salles par défaut. Pour éviter les combats bloqués, les enchaînements sont limités à trois tours supplémentaires et la hausse des statistiques ennemies s’arrête par défaut à la salle 10. Dans **Gestion du jeu → Donjon**, régler **Dernière salle qui renforce les ennemis** sur 200 pour retrouver la progression linéaire initiale.
- Toutes les personnalités sont disponibles au départ. Leur accès est modifiable par profil et par classe dans **Gestion du jeu → Profils → Voir**. La personnalité équilibrée reste disponible.
- Les profils et fichiers locaux remplacent les services web, Keycloak et PostgreSQL. Les anciens comptes et les sauvegardes PostgreSQL ne sont pas importés. Les services existants n’ont pas besoin d’être démarrés.
- [Archives/](Archives/) contient l’ancienne solution, ses ressources, les tests, les scripts, les notes et le [README d’origine](Archives/README.md). Le fichier `.gdignore` écarte ce dossier de l’import Godot. Ne pas distribuer les fichiers de configuration locaux de l’archive avec le jeu.

## Développement

| Chemin | Contenu |
| --- | --- |
| `main.tscn`, `main.gd` | Navigation, profils, sons et fenêtres superposées |
| `ui/` | Scènes Godot du menu, de la création, des aventures et du combat, contrôles et thème |
| `core/actors.gd`, `core/adventure.gd` | Personnages, génération de salles, règles et tours de combat |
| `core/items.gd`, `data/` | Catalogue, effets, équipement et paramètres des personnages |
| `core/store.gd` | Fichiers locaux versionnés et statistiques |
| `assets/` | Illustrations, audio, icônes et polices |
| `tests/` | Tests exécutables par Godot, avec données isolées dans `.godot/` |

### Vérifier et exporter

Depuis la racine du projet, en PowerShell, exécuter `.\Verifier.ps1` pour importer les ressources et lancer les cinq suites. Ajouter `-Export` pour reconstruire l’exécutable Windows. Le script accepte `-Godot <chemin>` pour cibler un autre binaire Godot standard. L’export nécessite les modèles correspondant à la version de l’éditeur.

Les mêmes opérations sont disponibles depuis un terminal avec Godot dans le PATH.

```sh
godot --headless --path . --import
godot --headless --path . --script res://tests/items.gd
godot --headless --path . --script res://tests/combat.gd
godot --headless --path . --script res://tests/store.gd
godot --headless --path . --script res://tests/inventory.gd
godot --headless --path . --script res://tests/game.gd
mkdir -p builds
godot --headless --path . --export-release "Windows Desktop"
```

Le préréglage [Windows Desktop](export_presets.cfg) inclut les quatre fichiers JSON et les licences. Il exclut les archives, outils, tests et sorties de compilation.

## Crédits

Création de Valentin Menon et Yann Renvoisé. Voir [LICENCE](LICENCE). Moteur [Godot](https://godotengine.org/license/). Polices [Cinzel](assets/fonts/Cinzel-LICENSE.txt) et [Lato](assets/fonts/Lato-LICENSE.txt) sous SIL Open Font License 1.1.
