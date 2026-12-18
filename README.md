# Blades and Sorcery VII

Jeu de donjon au tour par tour en français. Le projet utilise **Godot 4.5.1 standard et GDScript**. Le mode solo fonctionne hors ligne, sans serveur ni compte distant ; le mode multijoueur nécessite un serveur auto-hébergé.

## Jouer ou modifier le jeu

- **Jouer sous Windows x64** en lançant [BladesAndSorceryVII.exe](builds/BladesAndSorceryVII.exe). Les ressources sont intégrées à l’exécutable.
- **Ouvrir l’éditeur** en double-cliquant sur [Ouvrir Godot.cmd](Ouvrir%20Godot.cmd), puis utiliser **F5**. La scène de départ est [main.tscn](main.tscn).
- **Sur une autre machine**, importer [project.godot](project.godot) dans Godot 4.5.1 standard. L’éditeur portable de ce poste, ses modèles d’export Windows et l’exécutable généré restent dans les dossiers locaux `.tools/` et `builds/`, ignorés par Git.

## Première partie

Le jeu utilise un seul profil local, nommé **Aventurier** par défaut. Cliquez sur son nom en haut à gauche pour le renommer. Toutes les aventures figurent dans la même liste.

Avant la première aventure, un tutoriel facultatif permet de s’entraîner au combat et à l’équipement. Il est rejouable depuis le menu principal et peut être quitté à tout moment. Cette partie indépendante n’est pas sauvegardée et ne compte ni dans les statistiques ni pour les déblocages.

Lancer **Nouvelle aventure**, saisir un nom, choisir une classe, une personnalité et un artefact. Les statistiques à gauche tiennent compte de ces choix. Les ennemis les plus rapides peuvent attaquer dès l’entrée dans une salle. La vitesse décide de l’initiative et l’agilité peut donner un tour supplémentaire.

| Commande                            | Effet                                                        |
| ----------------------------------- | ------------------------------------------------------------ |
| Clic sur un ennemi ou touches 1 à 3 | Attaquer la cible numérotée                                  |
| Survol d’un combattant              | Voir ses dégâts, ses faiblesses et ses résistances           |
| Clic sur le héros ou I              | Ouvrir le sac, l’équipement et les statistiques              |
| P                                   | Utiliser la capacité de l’Alchimiste ou du Nécromancien      |
| Clic ou glisser-déposer             | Équiper, remplacer ou retirer un objet                       |
| J ou F1                             | Consulter le journal ou l’aide                               |
| Entrée après un combat              | Avancer ou terminer le donjon                                |
| Échap                               | Fermer la fenêtre active, revenir au menu ou mettre en pause |
| F11                                 | Basculer le plein écran                                      |

Dans le sac, **À équiper** est sélectionné par défaut ; le dernier filtre et le dernier tri sont conservés pendant la session. Le tri par rareté utilise la valeur de l’objet comme indicateur, sans changer ses chances d’apparition. Survolez un objet pour comparer ses bonus à ceux des emplacements compatibles : les écarts verts sont favorables, les rouges défavorables. Les armes et les artefacts peuvent aussi être échangés ou déplacés directement entre leurs emplacements.

Le Guerrier et le Voleur disposent de deux emplacements d’arme et de deux d’artefact ; les autres classes disposent d’une arme et de trois artefacts. Toutes conservent une armure et une tenue. Les compétences de classe ne sont pas des objets équipables. Sélectionner ou déplacer un objet équipé montre un **aperçu** de son retrait ; le survol d’un emplacement compatible pendant le déplacement montre l’échange. Les statistiques et emplacements affichés sont provisoires : seul un dépôt ou un bouton d’action confirme le changement. Un glisser-déposer annulé ne modifie pas l’équipement.

À la reprise d’une ancienne partie dont la classe n’a plus d’arme secondaire, cette arme est transférée dans le sac sans être perdue. La migration est conservée à la prochaine sauvegarde de la partie.

La fuite coûte 3 PV et fait perdre le butin de la salle. Elle est impossible dans la dernière salle. Une victoire transfère le butin dans le sac. Le coffre affiche une icône par type d’objet : cliquer sur un butin le sélectionne dans l’inventaire, en passant à **Tout** si le filtre courant le masque. Un objet déjà équipé est sélectionné dans son emplacement. Les trésors ajoutent leur valeur au score. Les parties terminées restent consultables dans **Mes aventures**.

## Déblocages et classes

Au départ, seuls le Guerrier, la personnalité Équilibré et l’Anneau de Vigueur sont disponibles. Chaque choix suivant se débloque après avoir atteint la salle 30 dans deux parties normales distinctes utilisant le choix précédent ; les salles au-delà de 100 comptent aussi. Les progressions des classes, personnalités et artefacts sont indépendantes. Les parties créatives ne comptent pas, mais donnent accès aux classes et artefacts ; leurs personnalités restent configurables dans les options créatives. Les déblocages obtenus persistent même après suppression d’une aventure.

Les anciennes sauvegardes normales comptent pour leur classe et leur personnalité si elles ont atteint la salle 30. Comme elles ne conservent pas l’artefact choisi au départ, elles ne peuvent pas contribuer au déblocage des artefacts.

- **Alchimiste** : une potion de soin par salle, utilisable si des PV manquent ; elle restaure 25 % des PV maximum et coûte un tour. Le jeu étant actuellement solo, elle soigne le héros.
- **Archer** : ses attaques à distance infligent 20 % de dégâts supplémentaires, sans munitions.
- **Nécromancien** : P réanime le dernier ennemi vaincu ; l’allié attaque automatiquement pendant trois actions, au maximum jusqu’à la fin de la salle. Il peut être ciblé et vaincu par les ennemis. Un seul allié est actif à la fois.

Les portraits des nouvelles classes réutilisent provisoirement des illustrations existantes.

## Monnaie et revente

Chaque profil conserve ses pièces d’or entre ses aventures ; le portefeuille solo est indépendant du compte multijoueur. En solo, les ennemis laissent un nombre de pièces égal aux points qu’ils rapportent. L’or de la salle est récupéré lorsqu’elle est sécurisée et perdu en cas de fuite ou de défaite avant sa sécurisation.

Dans une salle sécurisée, sélectionnez un objet du sac puis **Vendre** pour obtenir sa valeur en pièces. Les objets équipés doivent d’abord être retirés. Vendre un trésor ne retire pas les points déjà obtenus à sa collecte. Le score reste distinct du portefeuille. Il n’y a pas encore de boutique ; la monnaie est désactivée en mode Créatif et dans le tutoriel.

En multijoueur, chaque compte possède un portefeuille propre au serveur, plafonné à un milliard de pièces. L’or des ennemis est partagé aussi équitablement que possible entre tous les membres du groupe, y compris les héros morts ; les pièces restantes vont aux premiers joueurs dans l’ordre du groupe. Il est crédité à la sécurisation de la salle et perdu en cas de fuite. La revente depuis son sac est calculée et enregistrée par le serveur.

## Multijoueur auto-hébergé

Le menu **Multijoueur** permet de créer un compte propre au serveur, de rejoindre une partie privée avec son code ou de rechercher une salle publique. La recherche associe des joueurs dont la meilleure salle multijoueur diffère d’au plus 10. Le créateur démarre la partie lorsqu’au moins deux joueurs sont présents ; quatre joueurs maximum contrôlent chacun leur héros. Le serveur calcule les combats et adapte le nombre d’ennemis ou la puissance du boss à la taille du groupe.

Les joueurs récupèrent les objets dans un coffre commun, par ordre d’arrivée, et peuvent les équiper depuis leur propre sac en salle sécurisée. Avancer abandonne le butin non récupéré. Si un joueur se déconnecte, la partie est mise en pause : il peut se reconnecter avec son compte pour la reprendre. Le serveur conserve les parties en cours **en mémoire uniquement** : un arrêt ou un redémarrage du serveur les perd.

Les comptes, résultats, succès affichés et déblocages multijoueurs sont distincts du profil solo. Une partie terminée à partir de la salle 30 compte pour les déblocages de sa classe, sa personnalité et son artefact de départ. Les résultats sont écrits à la fin de la partie. Il n’y a pas de récupération de mot de passe.

**Attention : cette connexion n’est pas chiffrée. Les mots de passe et les données de jeu peuvent être interceptés ou modifiés sur le réseau.** Utilisez des mots de passe uniques pour ce jeu, et limitez l’accès au serveur aux personnes et réseaux de confiance. Restreindre l’accès à l’adresse et au port ne protège pas contre une interception sur le trajet.

Pour héberger le serveur avec Godot 4.5.1 standard et les fichiers du projet :

```powershell
& .\.tools\Godot_v4.5.1-stable_win64_console.exe --headless --path . --script 'res://network/server.gd' -- --port=24680
```

Le port TCP 24680 est utilisé par défaut. Depuis un autre ordinateur, saisir `ws://adresse-du-serveur:24680` dans le jeu. L’accès depuis Internet nécessite une configuration adaptée de la box et du pare-feu. Les comptes sont stockés sous `user://online_server` sur la machine serveur ; l’option `--data=<chemin>` choisit un dossier privé différent. Protégez et sauvegardez ce dossier. Le serveur ne stocke pas les mots de passe en clair, mais cela ne protège pas leur transmission.

## Sauvegardes et réglages

Chaque tour et chaque changement d’équipement déclenchent une sauvegarde. La pause permet aussi de sauvegarder manuellement. Pour reprendre une aventure, choisir **Mes aventures → Reprendre**. La reprise restaure les ennemis, le tour, l’équipement, le journal et l’état du générateur aléatoire.

Godot utilise `user://`, soit habituellement `%APPDATA%\Godot\app_userdata\Blades and Sorcery VII\` sous Windows. Dans l’éditeur, **Projet → Ouvrir le dossier de données utilisateur** permet de le retrouver.

- `settings.json` contient le nom du profil et les réglages. **Options → Graphismes** propose le plein écran, la résolution de la fenêtre, dont 3440 × 1440, le filtrage des textures (original, net ou lissé) et les effets visuels des impacts. Sur les écrans ultralarges, les décors, ombrages et bandeaux remplissent la largeur, tandis que les commandes restent centrées. En plein écran, la résolution du bureau est utilisée. Le filtrage modifie le rendu, pas les fichiers ou la résolution des textures. La désactivation des animations reste indépendante dans **Interface**. Les modifications sont prévisualisées lorsque c’est possible, conservées avec **Enregistrer** et annulées en quittant sans enregistrer.
- `saves/player/<identifiant>.json` contient une nouvelle aventure. Les anciennes sauvegardes des dossiers `user1`, `user2` et `admin` restent accessibles ensemble, sans déplacement ni écrasement. En cas de fichier illisible, la dernière copie valide `.bak` est utilisée si elle existe. L’effacement depuis le jeu supprime également cette copie.
- **Options → Profil** permet de renommer le profil, de gérer les personnalités et d’exporter les aventures en CSV.

### Mode Créatif

Activez **Mode Créatif (OP)** dans **Options → Interface**, puis enregistrez pour l’utiliser. Ce mode donne accès aux réglages du donjon, du héros, des ennemis, du bestiaire et des personnalités. Les parties créées dans ce mode sont identifiées dans le menu, en combat et dans l’historique ; leur progression reste sauvegardée, mais elles ne comptent ni pour le record ni dans l’export statistique.

Le mode d’une aventure reste fixé à sa création. Une partie normale utilise toujours les règles et personnalités normales ; une partie créative reprise utilise les réglages créatifs courants, même si le mode a depuis été désactivé. Les anciennes sauvegardes sans indication de mode sont considérées normales et conservent leurs données existantes.

## Portage

Le jeu comprend six classes, six personnalités, neuf artefacts initiaux, sept décors de salle, six familles d’ennemis, quatre rangs et 121 objets. Les images et les sons proviennent du projet d’origine. Les trois copies de bruitages WAV dont la taille RIFF était erronée ont été corrigées pour l’import Godot.

- Les donjons comptent 200 salles par défaut. Les ennemis gagnent des points de vie à chaque salle jusqu’à la limite réglée dans **Options → Donjon**, et leurs dégâts augmentent progressivement. Les probabilités sont plafonnées dans leur progression après la salle 10 ; les enchaînements restent limités à trois tours supplémentaires. Le type et le rang des ennemis restent aléatoires : chaque rencontre n’est donc pas nécessairement plus difficile que la précédente. L’ancien plafond par défaut de 10 est relevé à 200 à la première lecture des anciens réglages.
- En mode Créatif, l’accès aux personnalités est modifiable par classe dans **Options → Profil**. La personnalité équilibrée reste disponible.
- Les profils et fichiers locaux remplacent les services web, Keycloak et PostgreSQL. Les anciens comptes et les sauvegardes PostgreSQL ne sont pas importés. Les services existants n’ont pas besoin d’être démarrés.
- [Archives/](Archives/) contient l’ancienne solution, ses ressources, les tests, les scripts, les notes et le [README d’origine](Archives/README.md). Le fichier `.gdignore` écarte ce dossier de l’import Godot. Ne pas distribuer les fichiers de configuration locaux de l’archive avec le jeu.

## Développement

| Chemin                                | Contenu                                                                              |
| ------------------------------------- | ------------------------------------------------------------------------------------ |
| `main.tscn`, `main.gd`                | Navigation, profils, sons et fenêtres superposées                                    |
| `ui/`                                 | Scènes Godot du menu, de la création, des aventures et du combat, contrôles et thème |
| `core/actors.gd`, `core/adventure.gd` | Personnages, génération de salles, règles et tours de combat                         |
| `core/items.gd`, `models/`            | Modèles XML des personnages, ennemis, objets, effets et paramètres                   |
| `core/store.gd`                       | Fichiers locaux versionnés et statistiques                                           |
| `core/coop.gd`, `network/`            | Combat coopératif, serveur, comptes et transport multijoueur                         |
| `assets/`                             | Illustrations, audio, icônes et polices                                              |
| `tests/`                              | Tests exécutables par Godot, avec données isolées dans `.godot/`                     |

### Vérifier et exporter

Les modèles de `models/` sont associés à des schémas XSD 1.1 dans `models/schema/`. Pour vérifier les documents, les assertions et les affectations conditionnelles de type, installer le paquet Python `xmlschema` puis exécuter :

```sh
python3 -m pip install 'xmlschema>=3,<5'
python3 -m unittest discover -s tests -p test_model_schemas.py
```

Un validateur limité à XSD 1.0, tel que `xmllint`, ne vérifie pas ces règles. Godot charge les XML sans validation XSD à l'exécution ; cette vérification est destinée au développement.

Les `UnlockConditions` des héros et des traits décrivent des règles structurées pour une future intégration : `All` exige toutes ses conditions et `Any` au moins une ; plusieurs conditions directement sous `UnlockConditions` sont également cumulatives. Chaque `Condition` compare un compteur à son seuil entier positif `minimum` : `completedDungeons` compte les donjons terminés et `enemyKills` compte les ennemis du type indiqué par `enemy`. Une absence de condition ne définit pas à elle seule une règle de déblocage. Ces données ne sont pas encore évaluées par Godot : l'intégration devra notamment enregistrer les compteurs nécessaires et décider comment les concilier avec la progression actuelle.

Depuis la racine du projet, en PowerShell, exécuter `.\Build.ps1` pour valider les modèles en XSD 1.1 et la syntaxe des XML de langue avant d'importer les ressources et de lancer les huit suites. Utiliser `.\Build.ps1 -Help` pour afficher les options. Python et le paquet `xmlschema` doivent être installés avant l'exécution ; `-Python <chemin>` permet de choisir l'interpréteur. Toute erreur XML arrête le script avant Godot. Ajouter `-Export` pour reconstruire l’exécutable Windows avec l’emblème du jeu comme icône. Le script accepte `-Godot <chemin>` pour cibler un autre binaire Godot standard. Sans cette option, il utilise une installation locale ou dans le `PATH` et, à défaut, télécharge Godot 4.5.1 dans `tools/` sous Windows ou Linux x86-64. L’export nécessite les modèles correspondant à la version de l’éditeur, à installer séparément.

La validation automatique s'applique à `Build.ps1` : un export direct depuis l'éditeur ou avec `godot --export-release` ne l'exécute pas. Dans ce cas, lancer les vérifications XML ci-dessous avant l'export.

Le script lance également un serveur temporaire sur l’interface locale pour tester deux clients, la reconnexion, les résultats et le matchmaking. Les comptes de test sont créés dans un dossier isolé sous `.godot/`, jamais dans la base du serveur de production.

Les mêmes opérations sont disponibles depuis un terminal avec Godot dans le PATH.

```sh
python3 -m unittest discover -s tests -p test_model_schemas.py -k test_all_models_validate -k test_language_xml_well_formed
godot --headless --path . --import
godot --headless --path . --script res://tests/items.gd
godot --headless --path . --script res://tests/combat.gd
godot --headless --path . --script res://tests/store.gd
godot --headless --path . --script res://tests/inventory.gd
godot --headless --path . --script res://tests/game.gd
godot --headless --path . --script res://tests/coop.gd
godot --headless --path . --script res://tests/accounts.gd
godot --headless --path . --script res://tests/server_rules.gd
mkdir -p builds
godot --headless --path . --export-release "Windows Desktop"
```

Le préréglage [Windows Desktop](export_presets.cfg) inclut les quatre fichiers JSON et les licences. Il exclut les archives, outils, tests et sorties de compilation.

## Crédits

Création de Valentin Menon et Yann Renvoisé. Voir [LICENCE](LICENCE). Moteur [Godot](https://godotengine.org/license/). Polices [Cinzel](assets/fonts/Cinzel-LICENSE.txt) et [Lato](assets/fonts/Lato-LICENSE.txt) sous SIL Open Font License 1.1.
