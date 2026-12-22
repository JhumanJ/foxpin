# Tester Foxpin

## Contrôles reproductibles

Exécuter à la racine du projet. Les vérifications de base n’exigent ni clé, ni micro, ni accès à Chrome. Une première compilation peut télécharger les paquets Swift et les dépendances de démonstration isolées dans `Fixtures/Web`.

| Commande | Contrôle |
| --- | --- |
| `scripts/test.sh` | Syntaxe de l’extracteur, pages WebKit, `swift build --product foxpin`, tests Swift en série pour isoler les délais mesurés sur le fil principal, commandes du CLI et contrôles Git. Inclut `python3 scripts/test-model-cancellation.py`, qui vérifie l’annulation avant le premier octet et en cours de transfert, la reprise HTTP au bon octet et la suppression du téléchargement partiel via un serveur de test local. |
| `scripts/test-ui.sh` | Double Échap sur sept minutes synthétiques, arrêt forcé par SIGKILL pendant la prise, la transcription et le pointage seul, deux réouvertures par scénario et vérification des données récupérées. App de développement signée, icône et menu, événements internes, parcours de la fenêtre, [captures de l’interface](interface.md) et collage dans un éditeur vierge après fermeture. |
| `scripts/test-install.sh` | Installation depuis un DMG de test monté en lecture seule vers un dossier temporaire, lancement par macOS, conservation des préférences, contrôle du menu, relance et relecture du CLI. |
| `scripts/test-native.sh` | Essai sur une session graphique ouverte et un écran actif. L’absence d’accessibilité ou d’écran disponible est signalée par le code 77. Le recadrage requiert l’accès à l’écran. |
| `scripts/measure.sh` | Prise synthétique de dix minutes dans un processus de test optimisé, transport audio simulé. |
| `scripts/build-app.sh` | Compilation optimisée de l’app et du CLI, assemblage des ressources et signature locale. |
| `scripts/verify-bundle.sh` | Copie dans un autre dossier avec espaces, contrôle des droits et des ressources, vérification du CLI distribué et prévol des permissions via Launch Services. |
| `scripts/test-local-voice.sh` | Essai facultatif sur Apple Silicon, séparé des tests hors ligne. Télécharge environ 630 Mo dans une racine temporaire, utilise la voix française Thomas avec `say`, vérifie le moteur local, les repères, la copie et le CLI compilé, puis supprime le modèle chargé et relit la prise. Aucun enregistrement micro. |
| `scripts/package.sh` | Construction de `build/Foxpin.dmg` ou de `build/development/Foxpin.dmg` avec `--debug`. Après remontage en lecture seule, vérification du lien Applications, de la fenêtre, des positions des icônes, du fond 1× et 2×, de la signature, du menu et du CLI. |

Les scénarios de référence produisent [quatre gestes entre plusieurs applications](../Fixtures/expected.md) et [des repères voisins dans un tableau](../Fixtures/funds.expected.md). Leurs données sont synthétiques.

### Parakeet et placement des repères

1. Sur une configuration vierge, vérifier que le guide propose Parakeet Ultra en premier et le présélectionne. Le modèle reste absent jusqu’au clic sur **Télécharger**. Dans **Réglages › Voix**, vérifier la mention **Recommandé** en français et sa disparition quand la langue de dictée devient le japonais. Revenir au français. Sélectionner OpenAI, rouvrir l’app puis vérifier que le choix persiste.
2. Sur un Mac de test avec le modèle installé, choisir Parakeet et relancer l’app. Hors ligne, démarrer une dictée, prononcer quelques mots puis arrêter aussitôt. Vérifier la transcription locale et le démarrage d’une deuxième prise.
3. Vérifier le placement des repères sur des prises synthétiques avec `scripts/test.sh`. Deux clics de part et d’autre du milieu d’un mot doivent encadrer ce mot, même à côté d’une longue pause. Pendant la pause, les repères restent dans l’ordre entre les mêmes mots. Pour une zone, retenir l’instant initial du glisser. Contrôler aussi les temps manquants, la ponctuation et la recopie exacte des anciens exports.
4. Reproduire une prise de 1 200 mots en un seul segment avec un chevauchement de 160 ms. Les 31 repères gardent leur heure, leur ordre et un placement par mot. Vérifier que **Recopier** restitue exactement le texte archivé.

### Sites et consultation de plusieurs repères

1. Vérifier que **Autoriser tous les sites** est présélectionné sur une installation neuve ou sans préférence enregistrée. Décocher le choix dans le guide et passer l’étape sans lancer le test. Chrome reste désactivé et le réglage initial est conservé.
2. Activer Chrome, désactiver **Autoriser tous les sites**, rouvrir l’app et vérifier la persistance du choix. Sur un site de test non autorisé, vérifier que la pastille affiche **Autoriser** et le bon port dans son menu. Reporter, puis changer de site. Un ancien menu ne peut plus autoriser le premier site. Choisir un accès temporaire, poser un autre repère, puis arrêter la prise et vérifier l’expiration de l’accès.
3. Activer l’accès global depuis les réglages. Vérifier la détection des composants sur un site distant absent de la liste individuelle puis son refus après désactivation de l’accès global. Vérifier deux ports, un domaine exclu, un onglet privé, le maintien des restrictions sur les clics ordinaires et l’absence de requête de vignette pour un site sans autorisation individuelle.
4. Comparer les résultats de `inspect UUID 7 9 11 --components --dom --json` aux consultations individuelles. Essayer aussi `--all --css --ax`, un doublon et une sélection avec un numéro absent. La sortie standard doit rester vide en cas d’erreur. Vérifier que `screenshot` accepte toujours un seul numéro.

### Vue, Nuxt et React en contexte isolé

`scripts/test-web.sh` compare le même bouton dans deux mondes JavaScript WebKit. En développement et en production, [la fixture Vue DevTools](../Fixtures/Web/CheckVueDevTools.js) utilise deux applications Vue 3 et simule les registres. Elle teste l’identité du nœud, la provenance, un registre vide ou incompatible, un autre composant, une racine périmée et les champs protégés. [Le test en contexte isolé](../Fixtures/Web/CheckVueBridge.js) doit retrouver le composant et sa position Vue Tracer quand la lecture est autorisée. Sans autorisation ou en cas de refus par la politique de sécurité de la page, seul le style relié au bouton est attendu. Le test vérifie aussi le retrait du lecteur, les réponses invalides et le remplacement de la cible pendant l’inspection.

Sans extension, les deux instances du bouton Vue doivent conserver leurs icônes et leurs slots respectifs. Le test Swift et le CLI relisent ces observations issues du monde isolé. Dans la fixture Storybook, deux boutons identiques dans le cadre ont des composants distincts. Un troisième bouton sans VNode et le gestionnaire ne doivent en reprendre aucun.

Dans le guide Chrome, vérifier que l’état JavaScript reste indépendant du résultat Vue et du dessin des menus. Le test doit rester facultatif. Un refus du site laisse JavaScript non testé. Une erreur de transport ne doit pas ouvrir le schéma d’activation. Les [tests du transport](../Tests/FoxpinCoreTests/ChromeEventsTests.swift) vérifient les réponses Apple Events synthétiques. `scripts/test-ui.sh` rend le cas JavaScript activé et style d’un parent dans les dix langues.

Les contrôles montent aussi React 18 et 19 dans les deux modes de compilation. [Le test React](../Fixtures/Web/CheckReact.js) compare les mêmes contrôles dans les deux mondes, y compris un portail et deux appels JSX. Les observations isolées alimentent les tests Swift et CLI. Le bouton mémoïsé doit rester identifiable après un rendu voisin. Les registres passifs React DevTools et Nuxt DevTools sont simulés. Le parent d’un composant React anonyme reste séparé. Pour Nuxt, vérifier la provenance avec et sans registre, sans lecture des données d’hydratation. Un centre peu documenté et un neuvième point plus riche doivent améliorer le rapport sans changer les sources du clic central. Les hôtes vides, les racines périmées, les champs sensibles et les simples conteneurs Nuxt sont des témoins négatifs.

[CheckInspector](../Fixtures/Web/CheckInspector.js) simule les deux surfaces Nuxt dans le DOM partagé. Il vérifie entre autres une source périmée aux bonnes dimensions, un parent, un enfant, une page remplacée et un calque masqué. [CheckInstances](../Fixtures/Web/CheckInstances.js) distingue cinq lignes et deux poignées dans deux tableaux en iframe, puis vérifie la portée des identifiants et les champs protégés. [CheckSkill](../Fixtures/Web/CheckSkill.cjs) confronte le CLI aux balises SFC et JSX des fixtures. Ce dernier contrôle vérifie les positions des exemples et les cas ambigus sans exécuter de code du dépôt annoté. Il ne mesure pas les réponses d’un agent.

[CheckStorybook](../Fixtures/Web/CheckStorybook.js) sépare gestionnaire, iframe et aperçu, puis change la sélection et contrôle les cas ambigus. [CheckSourceAnnotations](../Fixtures/Web/CheckSourceAnnotations.js) vérifie la portée des deux attributs, les positions invalides et les chemins sensibles. Les tests du skill incluent des catalogues Nuxt absents et périmés, des alias, des appels répétés, plusieurs exports CSF et des liens hors projet. Le [test CLI](../scripts/cli_test.py) transmet le JSON d’un repère synthétique au script installé dans deux profils temporaires, puis vérifie la protection des personnalisations et la migration.

Pour contrôler le transport réel, utilisez des pages Vue, Nuxt et React de test autorisées dans Chrome. Lancez le diagnostic, puis pointez une cible connue. Comparez les résultats de `inspect --components --dom` avec la page. Un fichier de style seul ne doit produire ni composant identifié ni ligne d’appel, même si DevTools affiche ces informations dans son propre panneau.

## Parcours manuel à quatre gestes

La page de développement réelle et la session de référence sont indépendantes. Le scénario de référence fixe le numéro de ligne 42 pour illustrer un dépôt fictif. La page fournie utilise deux appels aux lignes 9 et 10 de [PublishActions.vue](../Fixtures/Web/components/PublishActions.vue).

1. Exécuter `scripts/test-web.sh`. Pour essayer les pages dans Chrome, servir le dossier localement avec `python3 -m http.server 3000 --bind 127.0.0.1 --directory Fixtures/Web/dist`. Ouvrir `http://127.0.0.1:3000/dev.html`. Le serveur est temporaire, arrêter avec Ctrl+C après la recette. Foxpin n’en lance aucun.
2. Ouvrir Foxpin, choisir son emplacement puis accorder individuellement les accès nécessaires. Choisir la voix dans **Réglages › Voix**. Dans **Réglages › Chrome**, activer l’enrichissement, valider le diagnostic, autoriser les sites locaux et choisir une origine de référence non sensible. Voir [la procédure Chrome](guide.fr.md#contexte-chrome).
3. Revenir dans Chrome, appuyer sur **⌃⌥R** et vérifier que le focus ne change pas. Attendre la confirmation du pointage. Dire « Ce bouton-là », puis faire **⌥ + clic** sur l’icône du premier bouton Publier. Vérifier **#1**, le contour et le compteur à zéro.
4. Dire « Je veux le descendre ici » et tracer **⌥ + glisser** sur la zone de destination. Vérifier une seule région **#2**. Relâcher **⌥** puis cliquer normalement sur le bouton de la page synthétique. Le compteur passe à un. Ouvrir Options, défiler et changer d’onglet normalement.
5. Sur le site de référence autorisé, dire « Et pour le style, inspire-toi de ça » et pointer le bouton **#3**. Passer dans Finder, dire « Au survol, j’aimerais le même genre de tooltip qu’ici » et pointer la commande Partager **#4**.
6. Arrêter avec **⌃⌥R**. Vérifier la copie unique et les quatre fiches dans l’ordre. Fermer Foxpin et coller avec **⌘V** dans un éditeur vierge. Sur un autre poste, retrouver le composant ou le libellé à partir du texte seul. Utiliser `foxpin inspect UUID 1 --components` et `foxpin screenshot UUID 2` sur le Mac de capture.
7. Répéter avec `production.html`. Lorsque Vue ne fournit aucun indice, vérifier que les faits DOM et CSS restent disponibles. Tester deux fenêtres côte à côte, le panneau latéral, les quatre zooms, une page défilée, un écran externe à densité différente et la barre d’outils du navigateur. Sur la barre d’outils, le résultat doit rester natif.
8. Révoquer les autorisations une par une et vérifier les modes de repli. Sans Automatisation, vérifier les données AX permises et l’absence de DOM. Sans capture, conserver les fiches. Sans micro, essayer le pointage seul. Sans Accessibilité, la pastille doit annoncer la suspension et les clics doivent fonctionner normalement. Vérifier qu’aucun geste ne relance une demande système.

À vérifier en session déverrouillée sur la version distribuée, depuis le Mac de capture.

- Pour vérifier la reprise au premier plan depuis l’image de test, exécuter `scripts/test-install.sh --built --foreground` en session disponible.
- Sur un Mac de test où le droit manque, dans **Réglages › Accès**, choisir **Autoriser** pour la capture. Vérifier la position du guide à côté de Réglages Système et la conservation du focus dans les Réglages. Si le droit de l’ancienne copie reste actif, retirer uniquement Foxpin avec **−**. Faire glisser le renard du guide dans la liste et activer l’interrupteur. Vérifier la confirmation et la reprise si macOS demande de quitter puis rouvrir.
- Répéter le parcours complet avec un micro physique et deux écrans de densités différentes. Le test automatisé à quatre zooms utilise WebKit. Les appels OpenAI des tests sont simulés.
