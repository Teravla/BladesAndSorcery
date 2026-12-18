# Notes

## 2026-12-16

### Bug



### Updates



### Feature
Une fois qu'on a le butin de fin de salle, si je clique sur Ouvrir le sac commu, ca ouvre l'in,ventaire et ca doit fermer la popup de butin. Chaque joueur doit cliquer pour ouvrir l'inventaire individuellement.

Mettre des symbole à côté de chaque stat dans la fiche perso, les stats quand on hover un perso ou un item et dans la comparaisons
Hghlight les items pour la comparaison pour identifier mieux visuellement

Par défaut, à l'ouverture de l'inventaire , afficher "A équiper" par défaut

Quand je clique sur un aliée en multi, ca ouvre une fenetre à gauche pour voir ses stats

Ajoute toutes les stats de mon perso dans la la baniière basse du jeu, en enlevant le journal et en elargissant la zone des stats

Sous chaque ennemis, il y a un nom mais qui est pas le vrai nom du mob, corrige cela


Système où chaque joueur doit mettre pret pour que l'hote puisse passer à la salle suivante

Implémentation des compétences de chaque perso avec un arbre de compétence spécifique charactère

Implémentation d'un système de tier sur les armes et d'un pourcentage de 1 à 5 pourcent de différence entre l'arme de base et l'arme looté (une arme de base mais on a des variantes pour intégrer de la diversité)

Le système de scalling des ennemis est pas parfait en terme de stats ou de niveau de tier, a améliorer 

A l'inscriptions, le joueur peut choisir un character, une personnalité et un artifact de départ au lieu que ce soit imposé.




Limiter les dégat min des joueurs à 0 car actuellement ils peuvent avoir des valeurs négatives ce qui n'a pas de sens.

Dans le butin, afficher la valeur de chaque item looté

##  To Test


Dans l'inventaire:
- Pour trier les objets par type  et par rareté (par défaut), rareté, nom, ...
- Si je suis dans l'invetaire dans la section Sac -> A equiper, que je quitte l'inventaire et que j'y reviens, rester dans la même section plutot que de revenir à "Tout". L'onglet "A equipper" doit etre par défaut.
- Pour interchanger des objets dans l'quippement sans avoir a repasser par le sac



Créer un mode "OP" qui permet de modifier le donjon, héros, ennemis, bestiaire et les personnalités autorisée dans les options. Si actif, on indique sur le menu principal "Mode Créatif". chaque partie créer en mode OP doit avoir un label "Mode Créatif" visible et ses statistiques ne sont pas enregistrées.
Si le mode OP est désactivé, toutes les parties se déroulent normalement et les statistiques sont enregistrées mais les options de modification du donjon, héros, ennemis, bestiaire et personnalités ne sont pas accessibles.


Système de débloquage des personnages
- Au départ on commence avec le guerrier et on débloque les personnages en jouant, 
  chaque personnage ayant ses propres compétences et caractéristiques. On les débloques en ayant fait au minimum 2 parties avec le personnage précédent avec au minimum la salle 30 (entre la salle 30 et la salle 100). Même regle pour les personnalités et les artifacts de départ, on commence avec un, on débloque en jouant
- Ajouter 3 perspectives de jeu supplémentaires pour diversifier l'expérience et les stratégies possibles:
  - Alchimiste
    - Peut créer des potions et des élixirs pour soi-même et pour l'équipe
  - Archer
    - Expert en tir à distance, peut infliger des dégâts importants à distance
  - Nécromancien
    - Peut mettre dans son equipe un ennemis tuer au combat pour x tours

- Supprimer le concept de "Joueur 1", "Joueur 2", "Admin" pour simplifier le process en conservant unique un unique joueur
- Permettre à l'utilisateur de rename son profil pour éviter "Joueur 1"
- Vérifier que la difficultés des salles est croissante car ca n'a pas l'air effectif.
- Les options du menu principoal ne sont pas effectif, a corrigé
- Permettre de mettre en pleine ecran

Un ennemis mort peut quand meme jouer pendant son tour, ce qui ne devrait pas être possible. Je remarque qu'il meurt, joue puis disparaît après son action. Ca apparait souvent après un one shot.

Quand je clique sur un item issu du coffre de la salle sécurisée, ca ouvre l'invetaire mais ca me met pas sur l'objet looté, il faudrait que l'inventaire se positionne automatiquement sur l'objet sélectionné.

Dans le coffre de loot, mettre l'icone de chaque item pour que le joueur puisse rapidement identifier ce qu'il peut récupérer.

Prendre en charge le 3440x1440 (ultrawide) pour une meilleure expérience visuelle sur les écrans larges.

- Implémenter un système de comparatif entre les objets du sac et les objets équipés avec un modal qui affiche à gauche l'objet que la souris hover et à droite l'objet correspondant équipé de la même catégorie ( Ou les deux items si il y a deux items de la catégorie dans l'equippement comme les artifacts par exemple) avec un affichage clair des statistiques et bonus de chaque objet (vert, rouge) -> Partiellement implémenté, les delta positif sont pas en vert

Supprimer le boutton aide du menu principal

Mettre en place une partie tutoriel que le joueur peut suivre pour apprendre les bases du jeu avant de commencer une partie normale ou qu'il peut skip si il le souhaite

Enlever la bordure autour de l'image d'un ennemi quand on clique dessus, c'est moche

Supprimer le texte "Partie enregistrée" qui prends de la place pour rien

Améliorer les options pour ajouter des options graphiques telles que la résolution, la qualité des textures, les effets visuels et le plein écran. 

- Créer un favicon pour l'app (ou une icon, j'ai pas le nom)

Quand je selectionne un item de mon equippement, ca le met en "grab", parfait, mais ca doit refleter automatiquement l'état de l'équipement sur le personnage, par exemple en mettant à jour les slots disponibles et les effets des accessoires ou compétences spéciales. Comme ca pas besoin de mettre l'item dans l'inventaire pour voir les changements sur le personnage


Faire en sorte que les personnages aient pas tous le meme equipement: j'entend par là que le guerrier peut avoir arme principal et secondaire mais que d'autres personnages n'aient qu'un slot d'arme mais + de slots pour les accessoires ou les compétences spéciales par exemple, pour ajouter de la diversité et des stratégies différentes selon le personnage choisi.

Système de multi
- Permettre à plusieurs joueurs de jouer ensemble en ligne
- Implémenter un système de matchmaking pour trouver des parties avec des joueurs de niveaux similaires
- Ajouter la possibilité de créer des parties privées avec un code d'invitation
- Synchroniser l'état du jeu entre tous les joueurs pour garantir une expérience cohérente
- Gérer les déconnexions et les reconnexions des joueurs sans perturber la partie en cours



Implémenter un système de monnaie et permettree de revendre des items

