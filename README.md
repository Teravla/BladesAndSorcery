# Blades and Sorcery VII

Jeu de donjon au tour par tour en français. Le projet utilise **Godot 4.5.1 standard et GDScript**. Le solo fonctionne hors ligne. Le mode **Multijoueur** se connecte par défaut à [Nakama](https://nakama.techops.tf) en HTTPS et WSS. L’ancien serveur local reste accessible séparément.

## Jouer ou modifier le jeu

- **Jouer sous Windows x64** en lançant [BladesAndSorceryVII.exe](builds/BladesAndSorceryVII.exe) pour une compilation locale. Pour la version signée, extrayez le ZIP et gardez le fichier `.pck` à côté du `.exe`.
- **Ouvrir l’éditeur** en double-cliquant sur [Ouvrir Godot.cmd](Ouvrir%20Godot.cmd), puis utiliser **F5**. La scène de départ est [main.tscn](main.tscn).
- **Sur une autre machine**, importer [project.godot](project.godot) dans Godot 4.5.1 standard. L’éditeur portable de ce poste, ses modèles d’export Windows et l’exécutable généré restent dans les dossiers locaux `.tools/` et `builds/`, ignorés par Git.

## Première partie

Le jeu démarre en **mode hors ligne**. Vous pouvez jouer en solo et suivre le tutoriel, sans sauvegarde, succès, déblocages ni portefeuille. Connectez-vous **avant** de lancer une aventure pour la conserver. Les préférences graphiques et sonores restent sur l’appareil.

Cliquez sur **Connexion** en haut à gauche ou passez par **Multijoueur**. La session Nakama reste active dans les menus, en solo et en coopération, jusqu’à **Déconnexion** ou à la fermeture du jeu. Le jeu ne conserve aucun mot de passe ni jeton sur disque. En cas de coupure, il tente de se reconnecter.

Cliquez sur votre nom pour consulter les résultats, les succès et l’or du compte. Le nom du profil est initialisé avec le pseudo Nakama. Vous pouvez modifier ce nom dans **Options → Profil** sans changer votre identifiant de connexion. Il est synchronisé avec vos aventures.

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

Dans le sac, **À équiper** est sélectionné à chaque ouverture ; le dernier tri est conservé pendant la session. Le tri par rareté utilise la valeur de l’objet comme indicateur, sans changer ses chances d’apparition. Survolez un objet pour comparer ses bonus à ceux des emplacements compatibles : les écarts verts sont favorables, les rouges défavorables. Les armes et les artefacts peuvent aussi être échangés ou déplacés directement entre leurs emplacements.

Le butin de fin de salle affiche la valeur de chaque objet. Les dégâts effectifs du héros ne descendent pas sous zéro, même avec des malus d’équipement.

Les armes trouvées ont un tier de 1 à 5 et une variation de −1 % à +5 % (hors zéro) sur leurs effets. Un effet entier non nul varie d’au moins un point, même lorsque cela dépasse le pourcentage indiqué ; les effets exprimés en pourcentage conservent leurs décimales. Une variation positive amplifie aussi les éventuels malus. Les tiers élevés deviennent plus fréquents en profondeur ; les armes de départ restent inchangées.

Le Guerrier et le Voleur disposent de deux emplacements d’arme et de deux d’artefact ; les autres classes disposent d’une arme et de trois artefacts. Toutes conservent une armure et une tenue. Les compétences de classe ne sont pas des objets équipables. Sélectionner ou déplacer un objet équipé montre un **aperçu** de son retrait, indiqué « Retrait prévu » sur son emplacement ; le survol d’un emplacement compatible pendant le déplacement montre l’échange. Les statistiques et emplacements affichés sont provisoires : seul un dépôt ou un bouton d’action confirme le changement. Un glisser-déposer annulé ne modifie pas l’équipement.

À la reprise d’une ancienne partie dont la classe n’a plus d’arme secondaire, cette arme est transférée dans le sac sans être perdue. La migration est conservée à la prochaine sauvegarde de la partie.

La fuite coûte 3 PV et fait perdre le butin de la salle. Elle est impossible dans la dernière salle. Une victoire transfère le butin dans le sac. Le coffre affiche une icône par type d’objet : cliquer sur un butin le sélectionne dans l’inventaire, en passant à **Tout** si le filtre courant le masque. Un objet déjà équipé est sélectionné dans son emplacement. Les trésors ajoutent leur valeur au score. Les parties terminées restent consultables dans **Mes aventures**.

## Déblocages et classes

À l’inscription, choisissez librement une classe, une personnalité et un artefact de départ. Dans chaque catégorie, deux parties normales distinctes atteignant la salle 30 avec un choix débloquent le suivant dans l’ordre du catalogue, qui reboucle après le dernier ; les salles au-delà de 100 comptent aussi. Les progressions des classes, personnalités et artefacts sont indépendantes. Les comptes existants et les invités conservent leurs choix initiaux précédents. Les parties créatives ne comptent pas, mais donnent accès aux classes et artefacts ; leurs personnalités restent configurables dans les options créatives. Les déblocages obtenus persistent même après suppression d’une aventure.

Les anciens profils locaux restent sur disque. Aucune sauvegarde locale n’est attribuée automatiquement à un compte Nakama.

Chaque classe possède un arbre permanent accessible depuis **Compétences** dans le menu principal ou dans le menu multijoueur. Sécuriser une nouvelle salle record avec une classe fait progresser son propre compteur : un point tous les 5 records jusqu’à 10 points, puis tous les 10 jusqu’à 20, puis tous les 15, etc. Refaire une salle, fuir, jouer en invité, dans le tutoriel ou en mode créatif ne donne pas de point. Les profils Nakama partagent leur progression solo et coop ; les comptes du serveur local ont une progression séparée.

Chaque arbre comprend quatre talents passifs et une compétence active, avec des prérequis. Les talents choisis sont figés au début d’une aventure : les achats suivants s’appliquent aux nouvelles aventures. En combat, la compétence active coûte un tour et est utilisable une fois par salle ; cliquez sur son bouton puis sur une cible, sauf pour l’élixir de l’Alchimiste. Les capacités habituelles de classe restent disponibles.

- **Alchimiste** : une potion de soin par salle, utilisable si des PV manquent ; elle restaure 25 % des PV maximum et coûte un tour. Elle soigne le héros qui la consomme.
- **Archer** : ses attaques à distance infligent 20 % de dégâts supplémentaires, sans munitions.
- **Nécromancien** : P réanime le dernier ennemi vaincu ; l’allié attaque automatiquement pendant trois actions, au maximum jusqu’à la fin de la salle. Il peut être ciblé et vaincu par les ennemis. Un seul allié est actif à la fois.

Les portraits des nouvelles classes réutilisent provisoirement des illustrations existantes.

## Monnaie et revente

Le solo et la coopération partagent le portefeuille du compte Nakama. En solo, les ennemis laissent un nombre de pièces égal aux points qu’ils rapportent. L’or de la salle est récupéré lorsqu’elle est sécurisée et perdu en cas de fuite ou de défaite avant sa sécurisation.

Dans une salle sécurisée, sélectionnez un objet du sac puis **Vendre** pour obtenir sa valeur en pièces. Les objets équipés doivent d’abord être retirés. Vendre un trésor ne retire pas les points déjà obtenus à sa collecte. Le score reste distinct du portefeuille. Il n’y a pas encore de boutique ; la monnaie est désactivée en mode Créatif et dans le tutoriel.

En multijoueur, l’or des ennemis rejoint la cagnotte commune lorsque la salle est sécurisée ; celui de la salle en cours est perdu en cas de fuite ou de défaite. Le prix de vente d’un objet du sac commun rejoint également la cagnotte. À la victoire ou à la défaite, celle-ci est divisée entre les membres encore dans le groupe, héros morts compris ; le chef reçoit tout le reste. Un joueur parti avant la fin ne reçoit pas de part. Dissoudre le groupe avant la fin abandonne la cagnotte non répartie. Le serveur local limite chaque portefeuille à un milliard de pièces et signale tout dépassement lors du versement.

## Coopération en ligne avec Nakama

1. Ouvrez **Multijoueur**. Pour vous inscrire, sélectionnez **Créer un compte**, renseignez votre adresse e-mail, un mot de passe d’au moins huit caractères et votre pseudo public, puis cliquez sur **Créer mon compte**. Pour vous reconnecter, utilisez l’onglet **Connexion** avec votre adresse e-mail et votre mot de passe.
2. Choisissez le nom, la classe, la personnalité et l’artefact de votre héros. Les parties en ligne utilisent les règles normales du donjon. Le mode créatif reste réservé au solo.
3. Sélectionnez **Créer une partie privée** puis **Copier** pour partager le code. Vos amis le collent dans **Code d’invitation** et choisissent **Rejoindre**. Pour un groupe public, choisissez **Trouver une partie**. Nakama recherche de deux à quatre joueurs dont les records en ligne diffèrent d’au plus dix salles. La recherche peut être annulée.
4. L’hôte choisit **Commencer**. Le cadre doré indique qui joue. Cliquez sur un ennemi pour attaquer ou utilisez **P** pour la capacité de classe. Les repères **Attaque** et **Cible** identifient les combattants pendant l’action. Cliquez sur un allié pour voir ses statistiques. Une croix rouge remplace chaque héros mort : quand elle est entourée d’or, cliquez dessus puis sur **Ressusciter** pour le relever avec 50 % de ses PV maximum. Pendant le combat, cette action prend votre tour et le héros rejoue à partir du prochain tour du groupe. En salle sécurisée, tout allié vivant peut le relever. Chaque héros peut être ressuscité une seule fois par aventure, même après reconnexion.
5. Seul l’hôte peut proposer la fuite. Le combat attend l’accord de tous. Un refus annule le vote sans perte de PV. Une fuite acceptée coûte 3 PV par survivant dans les salles 1 à 9, 8 dans les salles 10 à 19 et 13 dans les salles 20 à 29. Le coût augmente ensuite de 5 PV toutes les dix salles. La fuite reste impossible dans la dernière salle.
6. Tous les objets de la salle sécurisée rejoignent automatiquement le sac commun, sans sélection ni vote. L’écran de butin permet de les consulter. Chaque joueur peut ouvrir le sac depuis cet écran, ce qui le ferme uniquement pour lui jusqu’à la salle suivante.
7. Appuyez sur **I** pour ouvrir le sac commun. Faites glisser un objet sur un emplacement pour vous équiper ; l’ancien équipement revient dans ce même sac. Un membre vivant peut vendre un objet du sac en salle sécurisée. Chaque héros vivant doit cliquer sur **Je suis prêt** avant que l’hôte puisse passer à la salle suivante avec **Entrée**. Il peut annuler sa confirmation ; un héros ressuscité doit aussi confirmer. La partie reste en pause si un joueur est déconnecté.
8. Ouvrez **Pause** avec **Échap**. À trois ou quatre, un invité peut quitter la partie. L’hôte peut dissoudre le groupe ou transférer son rôle à un joueur présent lorsque le groupe est synchronisé. Les objets et l’équipement du joueur qui part rejoignent le sac commun. À deux, tout départ définitif dissout le groupe et abandonne la cagnotte.
9. En cas de coupure, la partie est suspendue et le jeu tente de se reconnecter. Si nécessaire, reconnectez-vous et choisissez **Reprendre avec le groupe**. Une dissolution est détectée même à la reconnexion.

Le compte conserve plusieurs aventures solo et une aventure coopérative à la fois. Les déblocages, la meilleure salle, les succès et les résultats sont communs. Deux parties terminées à partir de la salle 30 avec le même choix débloquent le suivant dans sa catégorie. Les anciens comptes du serveur local restent sur celui-ci.

### Fonctionnement et limites

Dans un [match relayé Nakama](https://heroiclabs.com/docs/nakama/concepts/multiplayer/relayed/), le chef ordonne les commandes. Chaque client exécute les règles de `core/coop.gd` avec la même graine et compare l’empreinte du combat avec celle du chef. Utilisez la même version du jeu dans le groupe. Nakama conserve pour chaque compte un objet privé `bas7_v1/profile` avec sa progression et le journal des commandes. Le jeu attend la sauvegarde de tous les membres à chaque action. La version de l’objet protège contre les écritures concurrentes.

Le journal conserve les actions et les changements d’hôte. Les opérations sur le sac commun sont validées avec son numéro de révision : si deux personnes tentent d’utiliser le même objet, seule la première commande valide est appliquée. Les anciennes parties sont rejouées avec leurs règles d’origine, puis leurs sacs personnels et leur butin en attente sont transférés dans le sac commun ; les pièces déjà versées ne sont pas créditées une seconde fois. En cas de départ, Nakama enregistre la décision dans le stockage du joueur sous une clé dérivée de l’empreinte du code d’invitation. Les autres comptes peuvent lire cette décision et, lors d’un transfert, la place du successeur et le numéro de l’action. Les données détaillées du profil restent privées.

Ce mode convient à la coopération. Un client modifié peut falsifier son propre profil et le chef contrôle l’ordre des actions. Une compétition avec une économie protégée nécessiterait de déployer les règles dans un module autoritaire sur le serveur.

### Configuration pour le développement

L’exécutable généré contient la clé client Nakama. Pour une nouvelle copie du dépôt, définissez la variable d’environnement `NAKAMA_SERVER_KEY` puis lancez `.\Verifier.ps1`. Le script peut aussi lire la ligne YAML `server_key` du fichier local `.env`. Il écrit uniquement cette clé dans `network/nakama_client.txt`, ignoré par Git et inclus dans l’export. La clé client est récupérable dans le jeu distribué. Gardez les clés de signature et les identifiants de console et de base de données hors de ce fichier. Le nom du serveur est défini dans `network/nakama_api.gd`.

## Ancien serveur local

Pour utiliser ce mode, sélectionnez **Multijoueur → Serveur local**.

Ce menu permet de créer un compte propre au serveur, de rejoindre une partie privée avec son code ou de rechercher une salle publique. La recherche associe des joueurs dont la meilleure salle multijoueur diffère d’au plus 10. Le créateur démarre la partie lorsqu’au moins deux joueurs sont présents ; quatre joueurs maximum contrôlent chacun leur héros. Le serveur calcule les combats et adapte le nombre d’ennemis ou la puissance du boss à la taille du groupe.

Le butin, le sac commun et la cagnotte suivent les mêmes règles que dans le mode Nakama. Le serveur local ne permet pas de départ définitif individuel pendant une partie. En cas de coupure, le joueur peut se reconnecter avec son compte pour reprendre la partie. Le serveur conserve les parties en cours **en mémoire uniquement** : un arrêt ou un redémarrage du serveur les perd, ainsi que leur cagnotte non répartie.

Les comptes, résultats, succès affichés et déblocages multijoueurs sont distincts du profil solo. Une partie terminée à partir de la salle 30 compte pour les déblocages de sa classe, sa personnalité et son artefact de départ. Les résultats sont écrits à la fin de la partie. Il n’y a pas de récupération de mot de passe.

**Attention : cette connexion n’est pas chiffrée. Les mots de passe et les données de jeu peuvent être interceptés ou modifiés sur le réseau.** Utilisez des mots de passe uniques pour ce jeu, et limitez l’accès au serveur aux personnes et réseaux de confiance. Restreindre l’accès à l’adresse et au port ne protège pas contre une interception sur le trajet.

Pour héberger le serveur avec Godot 4.5.1 standard et les fichiers du projet :

```powershell
& .\.tools\Godot_v4.5.1-stable_win64_console.exe --headless --path . --script 'res://network/server.gd' -- --port=24680
```

Le port TCP 24680 est utilisé par défaut. Depuis un autre ordinateur, saisir `ws://adresse-du-serveur:24680` dans le jeu. L’accès depuis Internet nécessite une configuration adaptée de la box et du pare-feu. Les comptes sont stockés sous `user://online_server` sur la machine serveur ; l’option `--data=<chemin>` choisit un dossier privé différent. Protégez et sauvegardez ce dossier. Le serveur ne stocke pas les mots de passe en clair, mais cela ne protège pas leur transmission.

## Sauvegardes et réglages

Avec un compte connecté, chaque tour et chaque changement d’équipement déclenchent une sauvegarde privée sur Nakama. Le jeu écrit ensemble le profil et les aventures modifiées dans la collection `bas7_v1`. Une écriture en attente est conservée en mémoire. En cas d’échec, réessayez depuis la pause avant de fermer le jeu. La pause permet aussi de sauvegarder manuellement. Pour reprendre une aventure, choisir **Mes aventures → Reprendre**. La reprise restaure les ennemis, le tour, l’équipement, le journal et l’état du générateur aléatoire.

Godot utilise `user://`, soit habituellement `%APPDATA%\Godot\app_userdata\Blades and Sorcery VII\` sous Windows. Dans l’éditeur, **Projet → Ouvrir le dossier de données utilisateur** permet de le retrouver.

- `settings.json` contient les préférences locales. **Options → Graphismes** propose le plein écran, la résolution de la fenêtre, dont 3440 × 1440, le filtrage des textures (original, net ou lissé) et les effets visuels des impacts. Sur les écrans ultralarges, les décors, ombrages et bandeaux remplissent la largeur, tandis que les commandes restent centrées. En plein écran, la résolution du bureau est utilisée. Le filtrage modifie le rendu, pas les fichiers ou la résolution des textures. La désactivation des animations reste indépendante dans **Interface**. Les modifications sont prévisualisées lorsque c’est possible, conservées avec **Enregistrer** et annulées en quittant sans enregistrer.
- `saves/player/`, `saves/user1/`, `saves/user2/` et `saves/admin/` contiennent les anciennes sauvegardes locales.
- **Options → Profil** permet de renommer le profil, de gérer les personnalités et d’exporter les aventures en CSV.

### Mode Créatif

Activez **Mode Créatif (OP)** dans **Options → Interface**, puis enregistrez pour l’utiliser. Ce mode donne accès aux réglages du donjon, du héros, des ennemis, du bestiaire et des personnalités. Les parties créées dans ce mode sont identifiées dans le menu, en combat et dans l’historique ; leur progression reste sauvegardée, mais elles ne comptent ni pour le record ni dans l’export statistique.

Le mode d’une aventure reste fixé à sa création. Une partie normale utilise toujours les règles et personnalités normales ; une partie créative reprise utilise les réglages créatifs courants, même si le mode a depuis été désactivé. Les anciennes sauvegardes sans indication de mode sont considérées normales et conservent leurs données existantes.

## Portage

Le jeu comprend six classes, six personnalités, neuf artefacts initiaux, sept décors de salle, six familles d’ennemis, quatre rangs et 121 objets. Les images et les sons proviennent du projet d’origine. Les trois copies de bruitages WAV dont la taille RIFF était erronée ont été corrigées pour l’import Godot.

- Les donjons comptent 200 salles par défaut. Les ennemis gagnent des points de vie à chaque salle jusqu’à la limite réglée dans **Options → Donjon**, et leurs dégâts augmentent progressivement. Les probabilités sont plafonnées dans leur progression après la salle 10 ; les enchaînements restent limités à trois tours supplémentaires. Le type et le rang des ennemis restent aléatoires : chaque rencontre n’est donc pas nécessairement plus difficile que la précédente. L’ancien plafond par défaut de 10 est relevé à 200 à la première lecture des anciens réglages.
- En mode Créatif, l’accès aux personnalités est modifiable par classe dans **Options → Profil**. La personnalité équilibrée reste disponible.
- Nakama gère les comptes et les sauvegardes. Les anciens comptes et les sauvegardes PostgreSQL ne sont pas importés. Les services existants n’ont pas besoin d’être démarrés.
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

Le préréglage [Windows Desktop](export_presets.cfg) inclut les fichiers JSON, la clé client Nakama et les licences. Il exclut les archives, outils, tests et sorties de compilation.

## Crédits

Création de Valentin Menon et Yann Renvoisé. Voir [LICENCE](LICENCE). Moteur [Godot](https://godotengine.org/license/). Polices [Cinzel](assets/fonts/Cinzel-LICENSE.txt) et [Lato](assets/fonts/Lato-LICENSE.txt) sous SIL Open Font License 1.1.
