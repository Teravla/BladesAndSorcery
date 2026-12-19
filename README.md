# Blades and Sorcery VII

Jeu de donjon multijoueur au tour par tour en français. Le projet utilise **Godot 4.5.1 standard et GDScript** et se connecte à [Nakama](https://nakama.techops.tf) en HTTPS et WSS.

Le parcours principal utilise les catalogues XML dans `models/` et un moteur exécuté sur le client hôte. Nakama gère les comptes et les salons relayés : aucun moteur de jeu n'est déployé sur Nakama.

Les expéditions réunissent un à quatre joueurs connectés à Nakama. L'Aventurier est débloqué dès le début ; les autres héros attendent des règles de déblocage. L'hôte exécute les combats et les votes ; aucun module Nakama n'est requis. Les joueurs présents à la fin calculent leur part et l'enregistrent sur leur profil Nakama. Cette implémentation ne protège pas contre la triche et ne conserve pas l'état des expéditions.

## Jouer ou modifier le jeu

- **Jouer sous Windows x64** en lançant [BladesAndSorceryVII.exe](builds/BladesAndSorceryVII.exe) pour une compilation locale. Pour la version signée, extrayez le ZIP et gardez le fichier `.pck` à côté du `.exe`.
- **Ouvrir l’éditeur** en double-cliquant sur [Ouvrir Godot.cmd](Ouvrir%20Godot.cmd), puis utiliser **F5**. La scène de départ est [main.tscn](main.tscn).
- **Sur une autre machine**, importer [project.godot](project.godot) dans Godot 4.5.1 standard. L’éditeur portable de ce poste, ses modèles d’export Windows et l’exécutable généré restent dans les dossiers locaux `.tools/` et `builds/`, ignorés par Git.

## Première partie

Une connexion est nécessaire pour rejoindre une aventure, même seul ; les préférences graphiques et sonores restent sur l’appareil.

Cliquez sur **Connexion** en haut à gauche ou sur **Enter in the univers**. Créez un compte avec votre adresse e-mail, un mot de passe d’au moins huit caractères et un pseudo, ou connectez-vous à votre compte existant. Le lobby présente le forgeron, le marché noir, le marchand et l'auberge. La session Nakama reste active jusqu’à **Déconnexion** ou à la fermeture du jeu ; le jeu ne conserve ni mot de passe ni jeton sur disque.

Les trois boutiques vendent des ressources. Chez le **forgeron**, sélectionnez une arme ou une armure pour voir votre stock et le coût en or. **Fabriquer** consomme les matériaux et l’or indiqués. **Acheter** suffit pour les objets sans matériaux. Chaque équipement est acquis une seule fois. Si la confirmation échoue, réessayez le même objet. Les achats et les matériaux sont conservés dans le profil Nakama.

Dans **Mon équipement**, choisissez **Équiper** ou **Retirer**. Vous pouvez porter une arme principale et une armure par profil. Le héros sélectionné les utilise pendant la prochaine expédition. Retirer un objet le conserve dans l’inventaire et rétablit les statistiques de départ de cet emplacement. Les recettes avec matériaux comptent pour les conditions de fabrication des donjons. Les vêtements, artefacts et améliorations restent indisponibles.

Le client vérifie la possession et transmet au groupe les identifiants des objets équipés. L’hôte vérifie les emplacements et calcule les effets à partir du catalogue local. Il ne peut pas vérifier l’inventaire privé des autres joueurs. Utilisez la même version du jeu pour tous les membres du groupe.

## Expédition en coopération

1. Choisissez un donjon puis lancez **Rechercher un groupe**. Vous rejoignez ou ouvrez un salon Nakama ; jusqu'à trois autres joueurs choisissant le même donjon peuvent vous rejoindre. Seul D01 est accessible au départ ; survolez un donjon verrouillé pour voir ses conditions.
2. Pendant 20 secondes, l'écran commun affiche les joueurs, leurs héros et leur état **Ready**. L'Aventurier est sélectionné au début ; les autres héros sont verrouillés tant que leurs conditions ne sont pas définies. Vous pouvez confirmer ou annuler **Ready** et voter pour le chef. La partie démarre à la fin du délai, même seul, ou plus tôt si quatre joueurs sont prêts.
3. Pendant votre tour, cliquez sur un ennemi ou utilisez une capacité disponible. Les touches **1**, **2** et **3** ciblent également les ennemis. Après une salle, le chef peut passer à la suivante. Le groupe peut également voter pour l’extraction.
4. Ouvrez **Inventaire** ou appuyez sur **I** pour consulter les trésors accumulés, leur salle et leur valeur. Les ressources ne sont pas affichées dans cet inventaire. Quitter la préparation ou l'expédition ramène à l'auberge sans déconnecter le compte ; revenir depuis l'auberge ouvre le lobby.

À la fin d'une expédition, les trésors sont convertis en or et partagés également entre les participants. Un héros mort reçoit 70 % de sa part pour les trésors des salles atteintes avant sa mort ; les fractions sont arrondies à l'entier inférieur. Chaque client présent enregistre sa propre part une seule fois dans le portefeuille Nakama. Un joueur absent à la clôture ne reçoit pas automatiquement sa récompense ; réessayez en cas d'échec d'enregistrement. Les scores des ennemis ne sont pas de la monnaie. Le portrait de l'Aventurier utilise provisoirement l'image du Guerrier.

Les conditions sont définies dans `models/dungeons.xml` et contrôlées individuellement avant la recherche. Ce contrôle est local et ne peut pas empêcher un client modifié de rejoindre une file verrouillée. Les noms et descriptions en anglais sont dans `language/en/dungeons/` ; les textes communs aux conditions sont dans `language/en/dungeon_conditions.xml`. Dans les libellés, `{minimum}` et `{target}` reprennent les valeurs de la condition. Les éliminations personnelles et les victoires sont enregistrées localement pour chaque compte ; D02 exige une victoire en D01 et 20 Slimes éliminés. Les expéditions terminées ou extraites avec les quatre héros vivants sont aussi comptabilisées. Cette progression reste sur l'appareil : elle n'est pas synchronisée par Nakama et ne peut pas être récupérée sur un autre appareil.

Le nombre de salles et les ennemis proviennent du catalogue. Les boss et les mécaniques spécifiques ne sont pas encore implémentés : actuellement, la victoire est accordée après la dernière salle normale. Les autres fonctionnalités des hubs, les niveaux d’équipement et la distribution aux joueurs absents restent à développer ; leurs conditions de déblocage restent donc non satisfaites. La reprise d'une expédition après une coupure n'est pas garantie.

Tous les participants doivent utiliser la même version du jeu. Les anciens modes et leurs données sont conservés pour compatibilité, mais ne sont plus accessibles depuis le menu principal.

### Configuration pour le développement

L’exécutable généré contient la clé client Nakama. Définissez `NAKAMA_SERVER_KEY` ou renseignez la ligne YAML `server_key` dans le fichier local `.env`, puis lancez `.\Build.ps1`. Le script écrit uniquement cette clé dans `network/nakama_client.txt`, ignoré par Git et inclus dans les exports. La clé client est récupérable dans le jeu distribué. Gardez les clés de signature et les identifiants de console et de base de données hors de ce fichier. Le nom du serveur est défini dans `network/nakama_api.gd`.

## Sauvegardes et réglages

Les anciennes sauvegardes restent sur disque ou sur le compte. Le solde et les récompenses déjà créditées sont enregistrés sur le profil Nakama ; les expéditions elles-mêmes ne sont pas persistées. Les compteurs de déblocage, dont l'or gagné grâce aux trésors, sont enregistrés localement.

Godot utilise `user://`, soit habituellement `%APPDATA%\Godot\app_userdata\Blades and Sorcery VII\` sous Windows. Dans l’éditeur, **Projet → Ouvrir le dossier de données utilisateur** permet de le retrouver.

- `settings.json` contient les préférences locales. **Options → Graphismes** propose le plein écran, la résolution de la fenêtre, dont 3440 × 1440, le filtrage des textures (original, net ou lissé) et les effets visuels des impacts. Sur les écrans ultralarges, les décors, ombrages et bandeaux remplissent la largeur, tandis que les commandes restent centrées. En plein écran, la résolution du bureau est utilisée. Le filtrage modifie le rendu, pas les fichiers ou la résolution des textures. La désactivation des animations reste indépendante dans **Interface**. Les modifications sont prévisualisées lorsque c’est possible, conservées avec **Enregistrer** et annulées en quittant sans enregistrer.
- `saves/player/`, `saves/user1/`, `saves/user2/` et `saves/admin/` contiennent les anciennes sauvegardes locales.
- `dungeon_progress/` contient un fichier de progression des donjons par compte. Sauvegardez ce dossier si vous souhaitez conserver cette progression.
- **Options → Profil** permet notamment de renommer le profil du compte.

Les réglages créatifs historiques ne modifient pas les parties multijoueur.

## Archives

[Archives/](Archives/) contient l’ancienne solution et ses ressources. Le fichier `.gdignore` écarte ce dossier de l’import Godot. Ne pas distribuer les fichiers de configuration locaux de l’archive avec le jeu.

## Développement

| Chemin                                | Contenu                                                                              |
| ------------------------------------- | ------------------------------------------------------------------------------------ |
| `main.tscn`, `main.gd`                | Navigation, profils, sons et fenêtres superposées                                    |
| `ui/`                                 | Scènes Godot du menu, de la création, des aventures et du combat, contrôles et thème |
| `core/expedition_v3.gd`, `core/combat_v3.gd` | Règles des expéditions et combats côté client                                |
| `models/`                             | Modèles XML des donjons, personnages, ennemis, objets, effets et paramètres         |
| `core/dungeons.gd`, `core/dungeon_progress.gd` | Conditions et progression locale des donjons                              |
| `core/store.gd`                       | Fichiers locaux versionnés et statistiques                                           |
| `network/`                            | Comptes, matchmaking et transport multijoueur ; ancien serveur conservé             |
| `legacy_models/`, `core/coop.gd`      | Données et règles du mode historique                                                  |
| `assets/`                             | Illustrations, audio, icônes et polices                                              |
| `tests/`                              | Tests exécutables par Godot, avec données isolées dans `.godot/`                     |

### Signature Windows

Utilisez PowerShell avec le SDK Windows x64 installé. Le préréglage **Windows Distribution** exporte les ressources dans un fichier séparé, conformément aux [recommandations de Godot 4.5](https://docs.godotengine.org/en/4.5/tutorials/export/exporting_for_windows.html). Le script signe ensuite l’exécutable avec [SignTool](https://learn.microsoft.com/fr-fr/windows/win32/seccrypto/signtool), en SHA-256 avec horodatage RFC 3161. La signature Authenticode couvre uniquement l’exécutable. Pour vérifier l’ensemble du téléchargement, comparez le SHA-256 de l’archive avec celui affiché à la compilation.

**Test local** — `.\Verifier.ps1 -TestSign` produit `builds/BladesAndSorceryVII-test-autosigne.zip`. Le script crée un certificat temporaire dans le magasin personnel et supprime ce certificat et sa clé après le test. Il ne modifie aucune racine de confiance. Cette archive ne convient pas à la distribution sous [Smart App Control](https://learn.microsoft.com/en-us/windows/apps/develop/smart-app-control/code-signing-for-smart-app-control).

**Publication** — Utilisez un certificat de signature de code d’un fournisseur reconnu, avec accès à la clé privée depuis le magasin personnel Windows. Ne placez aucune clé privée dans le projet. Pour trouver l’empreinte publique et lancer la compilation dans le même terminal, utilisez les commandes suivantes en remplaçant la valeur entre chevrons.

```powershell
Get-ChildItem Cert:\CurrentUser\My,Cert:\LocalMachine\My -CodeSigningCert |
    Format-Table Subject, Thumbprint, NotAfter, HasPrivateKey
$env:BAS7_SIGN_THUMBPRINT = '<empreinte du certificat>'
.\Verifier.ps1 -Sign
```

Le script vérifie le certificat, le signataire, l’horodatage et la confiance Windows avant de produire `builds/BladesAndSorceryVII-Windows.zip`. En cas d’échec, une archive antérieure peut rester sur disque. Publiez uniquement le résultat d’une commande réussie. Vous pouvez aussi fournir l’empreinte avec `-Thumbprint`. Tant que la variable est définie, `-Export` active la signature. Sans empreinte, `-Export` seul conserve l’export local non signé en un fichier.

### Vérifier et exporter

Les modèles de `models/` sont associés à des schémas XSD 1.1 dans `models/schema/`. Pour vérifier les documents, les assertions et les affectations conditionnelles de type, installer le paquet Python `xmlschema` puis exécuter :

```sh
python3 -m pip install 'xmlschema>=3,<5'
python3 -m unittest discover -s tests -p test_model_schemas.py
```

Un validateur limité à XSD 1.0, tel que `xmllint`, ne vérifie pas ces règles. Godot charge les XML sans validation XSD à l'exécution ; cette vérification est destinée au développement.

Les `UnlockConditions` des héros et des traits décrivent des règles structurées pour une future intégration : `All` exige toutes ses conditions et `Any` au moins une ; plusieurs conditions directement sous `UnlockConditions` sont également cumulatives. Chaque `Condition` compare un compteur à son seuil entier positif `minimum` : `completedDungeons` compte les donjons terminés et `enemyKills` compte les ennemis du type indiqué par `enemy`. Une absence de condition ne définit pas à elle seule une règle de déblocage. Ces données ne sont pas encore évaluées par Godot : l'intégration devra notamment enregistrer les compteurs nécessaires et décider comment les concilier avec la progression actuelle.

Depuis la racine du projet, en PowerShell, exécuter `.\Build.ps1` pour valider les modèles en XSD 1.1 et la syntaxe des XML de langue avant d'importer les ressources et de lancer les suites de tests. Utiliser `.\Build.ps1 -Help` pour afficher les options. Python et le paquet `xmlschema` doivent être installés avant l'exécution ; `-Python <chemin>` permet de choisir l'interpréteur. Toute erreur XML arrête le script avant Godot. Ajouter `-Export` pour reconstruire l’exécutable Windows avec l’emblème du jeu comme icône. Le script accepte `-Godot <chemin>` pour cibler un autre binaire Godot standard. Sans cette option, il utilise une installation locale ou dans le `PATH` et, à défaut, télécharge Godot 4.5.1 dans `tools/` sous Windows ou Linux x86-64. L’export nécessite les modèles correspondant à la version de l’éditeur, à installer séparément.

La validation automatique s'applique à `Build.ps1` : un export direct depuis l'éditeur ou avec `godot --export-release` ne l'exécute pas. Dans ce cas, lancer les vérifications XML ci-dessous avant l'export.

Le script lance également l'ancien serveur de test sur l’interface locale pour ses tests de compatibilité. Ce n'est pas une instance Nakama. Les comptes de test sont créés dans un dossier isolé sous `.godot/`, jamais dans la base du serveur de production.

Les mêmes opérations sont disponibles depuis un terminal avec Godot dans le PATH.

```sh
python3 -m unittest discover -s tests -p test_model_schemas.py -k test_all_models_validate -k test_language_xml_well_formed
godot --headless --path . --import
godot --headless --path . --script res://tests/items.gd
godot --headless --path . --script res://tests/combat.gd
godot --headless --path . --script res://tests/store.gd
godot --headless --path . --script res://tests/inventory.gd
godot --headless --path . --script res://tests/game.gd
godot --headless --path . --script res://tests/multiplayer_only.gd
godot --headless --path . --script res://tests/dungeons.gd
godot --headless --path . --script res://tests/expedition_v3.gd
godot --headless --path . --script res://tests/nakama_v3_relay.gd
godot --headless --path . --script res://tests/nakama_storage_format.gd
godot --headless --path . --script res://tests/coop.gd
godot --headless --path . --script res://tests/accounts.gd
godot --headless --path . --script res://tests/server_rules.gd
mkdir -p builds
godot --headless --path . --export-release "Windows Desktop"
```

Le préréglage [Windows Desktop](export_presets.cfg) inclut les fichiers JSON, la clé client Nakama et les licences. Il exclut les archives, outils, tests et sorties de compilation.

## Crédits

Création de Valentin Menon et Yann Renvoisé. Voir [LICENCE](LICENCE). Moteur [Godot](https://godotengine.org/license/). Polices [Cinzel](assets/fonts/Cinzel-LICENSE.txt) et [Lato](assets/fonts/Lato-LICENSE.txt) sous SIL Open Font License 1.1.
