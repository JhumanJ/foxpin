# Foxpin à l’écran

La première image montre le disque d’installation ouvert dans le Finder. Les autres vues proviennent des composants SwiftUI de l’app compilée. Le contrôle utilise une fenêtre AppKit avec des données de démonstration et des états d’autorisation simulés. Il ne capture ni document personnel ni boîte de dialogue macOS. Les boutons de fenêtre fournis par le système restent hors de l’image.

## Installer et retrouver Foxpin

À l’ouverture de **Foxpin.dmg**, faites glisser le renard vers le dossier **Applications** à droite. Ouvrez ensuite la copie installée.

<img src="screens/installer.png" width="664" alt="Fenêtre du Finder avec Foxpin à gauche et une flèche vers le dossier Applications à droite">

Si vous ouvrez directement l’app depuis le disque, vous pouvez aussi l’installer pour votre compte. L’écran d’accueil montre l’icône choisie et les trois gestes usuels. **Installer Foxpin** copie l’app dans le dossier Applications de votre compte. Quand la copie est prête, la fenêtre revient au premier plan. Rouvrir la même image disque redirige vers l’app déjà installée si les signatures et le contenu concordent. Pour un essai à l’emplacement actuel, choisissez **Continuer sans installer**.

Après fermeture de la fenêtre, cliquez sur le renard du Dock pour retrouver la rubrique en cours. Un clic droit donne accès à l’historique, aux réglages et à la copie ouverte dans le Finder. **⌘0** ramène à l’accueil. Si vous avez quitté l’app, ouvrez Foxpin dans Spotlight avec **⌘Espace**.

<img src="screens/sparkles.png" width="820" alt="Accueil de Foxpin avec le bouton Installer Foxpin et les raccourcis pour parler, pointer et coller">

## Activer le pointage avant la dictée

Cliquez sur **Autoriser le pointage**. La ligne illustrée montre l’interrupteur à activer dans **Réglages Système › Accessibilité**. Si vous souhaitez uniquement dicter, choisissez **Continuer sans le pointage**.

<img src="screens/onboarding.png" width="820" alt="Guide de mise en route et autorisations indépendantes">

**Ouvrir Accessibilité** affiche le bon panneau de macOS. Une petite fenêtre de Foxpin se place à côté de Réglages Système. Si Foxpin manque, glissez le renard de cette fenêtre dans la liste. Activez ensuite l’interrupteur. Le fichier transmis est l’application ouverte.

<img src="screens/drag-ax.png" width="276" alt="Guide flottant Accessibilité avec le renard à faire glisser">
<img src="screens/drag-capture.png" width="276" alt="Guide flottant de capture d’écran et flèche vers la liste">

Le guide se resserre quand l’espace manque. La flèche reste fixe avec **Réduire les animations**. **Plus tard** ferme le guide. Quand macOS confirme le droit, la coche verte apparaît et **Revenir à Foxpin** rouvre la configuration.

<img src="screens/drag-compact.png" width="198" alt="Guide compact en apparence sombre">
<img src="screens/drag-success.png" width="276" alt="Capture d’écran autorisée et bouton Revenir à Foxpin">

<img src="screens/access-help.png" width="820" alt="Pointage en attente avec accès au panneau Accessibilité">

<details>
<summary>Foxpin manque dans la liste ou le droit semble déjà accordé</summary>

Si l’interrupteur est bleu et que l’accès reste refusé, cliquez sur **Déjà activé mais ça ne marche pas ?**. Retirez uniquement l’ancienne entrée Foxpin avec **−**, déposez le renard dans la liste et activez son interrupteur. Si macOS demande de quitter l’app, choisissez **Quitter et rouvrir**. Foxpin vérifie le droit au prochain lancement.

<img src="screens/drag-repair.png" width="276" alt="Remplacer l’ancienne entrée Foxpin sans modifier les autres applications">

Sans glisser-déposer, ouvrez **Ajouter Foxpin avec le bouton +**. Le chemin de la copie en cours et l’accès au Finder sont disponibles dans cette aide.

<img src="screens/access-missing.png" width="820" alt="Ajouter l’application absente de la liste des autorisations">

<img src="screens/access-recovery.png" width="820" alt="Retrouver la copie autorisée lorsque l’interrupteur semble déjà activé">

<img src="screens/capture-restart.png" width="820" alt="Rouvrir Foxpin lorsque macOS le demande pour la capture d’écran">

</details>

## Choisir les images et le contexte Chrome

Après avoir activé ou passé le pointage, le guide propose deux étapes indépendantes. **Plus tard** permet de passer chacune. Le premier écran illustre le recadrage avec un exemple fictif. Il n’effectue aucune capture. Si macOS a déjà autorisé Foxpin, cliquez sur **Continuer**.

<img src="screens/setup-capture.png" width="820" alt="Choisir d’autoriser les captures ou de poursuivre sans image">

Le second propose de tester l’onglet actif de Chrome. **Autoriser tous les sites** est présélectionné. Désactivez l’accès global pour choisir les sites à autoriser. Le choix prend effet quand vous lancez le test. Si l’onglet nécessite un accès, vous pouvez autoriser uniquement ce site pour une prise ou durablement.

<img src="screens/setup-chrome.png" width="820" alt="Étape facultative Chrome avec accès à tous les sites présélectionné">

L’accueil permet de reprendre les étapes passées avec **Plus tard**. Le raccourci **Capture d’écran** disparaît quand les captures sont activées et autorisées. **Google Chrome** disparaît après un diagnostic réussi, même si les informations Vue sont partielles. Le raccourci réapparaît si DevTools se déconnecte.

<img src="screens/setup-revisit.png" width="820" alt="Deux étapes facultatives restent à configurer">

Après réouverture de Foxpin, **Connecter DevTools** permet de redémarrer la connexion depuis l’accueil. Les réglages restent accessibles dans **Confidentialité** pour les captures et **Chrome** pour le navigateur.

<img src="screens/setup-configured.png" width="820" alt="Accueil avec raccourci de connexion à DevTools après réouverture de Foxpin">

## Avec ou sans micro

Laissez **Par défaut du Mac** pour suivre le choix de macOS ou choisissez un micro pour Foxpin. Cliquez sur **Autoriser le micro** pour enregistrer la voix. **Annoter sans micro** permet de faire un essai sans clé ni téléchargement.

<img src="screens/microphone-setup.png" width="820" alt="Étape du micro après validation du pointage">

Lorsque l’accessibilité est autorisée, **Annoter sans micro** fonctionne même si le micro a été refusé. Vérifiez que le menu Foxpin indique **Pointage actif** avant de viser un bouton. L’app vérifie l’interception au début de chaque prise.

<img src="screens/silent.png" width="820" alt="L’accessibilité est autorisée et le bouton Annoter sans micro est accessible malgré le refus du micro">

## Choisir un moteur

**Parakeet Ultra** apparaît en premier, avec la mention **Recommandé** pour les langues compatibles. Foxpin le présélectionne à la première installation et conserve le moteur choisi lors des mises à jour.

<img src="screens/engine-local.png" width="820" alt="Préparer Parakeet Ultra dans le guide de démarrage">

Cliquez sur **Télécharger** pour lancer le transfert. Foxpin affiche le pourcentage du téléchargement, puis indique quand le Mac prépare le modèle. Le guide affiche l’état prêt une fois le chargement vérifié.

<img src="screens/preparing.png" width="820" alt="Préparation du modèle de transcription local dans les réglages de la voix">

Vous pouvez aussi choisir **OpenAI**. Le bouton **Tester la connexion** permet de [vérifier la clé OpenAI](guide.fr.md#tester-la-connexion-à-openai) avant de l’enregistrer.

<img src="screens/engine-setup.png" width="820" alt="Configurer une clé OpenAI dans le guide de démarrage">

L’accueil indique le moteur actif. Vous pouvez en changer dans **Réglages › Voix**.

<img src="screens/waveform.png" width="820" alt="Réglages de la voix, choix du moteur, langue et micro">

<img src="screens/ready-dark.png" width="820" alt="Accueil en apparence sombre lorsque les accès pour la voix et le pointage sont disponibles">

## Langues et confidentialité

**Réglages › Voix** distingue la langue des menus, la langue parlée et celle des indications pour l’agent. Dans **Réglages › Confidentialité › Historique**, une seule durée s’applique au texte, aux captures et à l’audio. Le réglage reste visible même si vous désactivez la sauvegarde audio.

Les deux blocs sont réunis ci-dessous pour une configuration de démonstration. La transcription est en allemand, les indications pour l’agent en anglais et la durée de conservation de trois jours.

<img src="screens/settings-fr.png" width="650" alt="Choix des trois langues et durée de conservation commune à toute la prise">

## Annoter Foxpin

Lancez une prise et utilisez le même geste dans la fenêtre courante, le guide des autorisations ou un menu ouvert. Le bandeau reste utilisable. Les contours colorés appartiennent à l’outil de pointage et ne deviennent jamais la cible d’un repère. Pour viser une autre application, passez dans sa fenêtre normalement.

## Pointage et navigation

Dans **Réglages › Pointage**, la navigation locale peut être activée ou désactivée entre deux prises. Les clics ordinaires, défilements et changements d’app restent consultables avec **Copier la commande timeline** dans l’historique. La dictée et les repères volontaires restent les seuls éléments décrits dans le texte copié.

<img src="screens/shortcuts.png" width="820" alt="Choix du geste de pointage, de l’affichage du bandeau, de la navigation locale et des raccourcis">

## Vérifier une page Chrome

Dans le guide ou **Réglages › Chrome**, connectez DevTools et autorisez l’automatisation de Chrome si macOS le demande. Activez le débogage à distance dans Chrome, puis confirmez la connexion. Chrome accorde un accès à tout le navigateur. Foxpin vérifie les exclusions et les autorisations de sites avant chaque inspection.

Si Chrome est ouvert et déconnecté au début d’une prise, cliquez sur **Connecter** près du bandeau compact ou dans le menu Foxpin en mode **Mini** ou **Masqué**. La croix ferme la demande et la prise continue.

Le bouton **Déconnecter** ferme la connexion. Une reconnexion nécessite un nouvel accord dans Chrome. **Vérifier à nouveau** teste l’onglet actif en réutilisant la connexion ouverte.

<img src="screens/chrome-devtools.png" width="820" alt="Chrome DevTools connecté et composant Vue identifié au centre">

<img src="screens/chrome-origin.png" width="820" alt="Autoriser le site affiché pour la prise ou de façon permanente">

Dans **Autorisations de sites**, Foxpin affiche automatiquement l’icône du site à côté de son adresse. Les vignettes enregistrées sont disponibles hors ligne. Une initiale colorée remplace les images indisponibles. **Retirer** révoque cette autorisation individuelle et efface l’icône. L’option **Autoriser tous les sites** reste indépendante et couvre uniquement les repères et le diagnostic. Les exclusions gardent la priorité.

<img src="screens/site-icons.png" width="650" alt="Autorisations de sites avec vignette locale, initiale et bouton Retirer">

**Contexte Vue DevTools** indique qu’un composant a pu être relié à un élément testé via le registre Vue DevTools.

**Composant confirmé** identifie un composant au point testé. **Partiel** indique les informations disponibles quand la cible n’expose pas son composant. Dans cet exemple, le template Vue et la position visible dans l’inspecteur Nuxt concordent. La ligne d’appel du composant reste inconnue.

<img src="screens/chrome-inspector.png" width="820" alt="Diagnostic avec une source Nuxt concordante et un template Vue, tous deux partiels">

Une annotation HTML peut indiquer la position d’une balise sans révéler le composant qui la rend. Chaque repère précise si la position appartient à la cible ou à un parent.

<img src="screens/chrome-annotation.png" width="820" alt="Diagnostic partiel avec une annotation de source au centre et aucun composant confirmé">

**Vue · composant non confirmé** précise que Foxpin a uniquement relié les styles à des fichiers Vue. Le style provient ici d’un parent. Il ne prouve ni le composant de la cible ni sa ligne d’appel. Vous pouvez continuer et placer un repère sur l’élément voulu.

<img src="screens/setup-chrome-styles.png" width="820" alt="DevTools connecté dans le guide et style Vue d’un parent au centre">

<img src="screens/chrome-vue.png" width="820" alt="Élément du centre identifié, fichiers Vue retrouvés à partir des styles">

<details>
<summary>Autres résultats du diagnostic</summary>

<img src="screens/chrome-window.png" width="820" alt="Aide lorsqu’aucune fenêtre Chrome ne peut être vérifiée">

<img src="screens/chrome-runtime.png" width="820" alt="Framework présent, noms de composants indisponibles">

<img src="screens/chrome-mixed.png" width="820" alt="Composants Vue et React détectés dans la même fenêtre">

Le meilleur indice peut venir d’un autre point de la fenêtre. Le diagnostic distingue Vue, Nuxt et React. Chaque clic reste lié à sa propre cible.

<img src="screens/chrome-nuxt.png" width="820" alt="Diagnostic de démonstration avec React DevTools au centre et des indices Vue et Nuxt ailleurs">

</details>

## Reconnaître la prise en cours

L’icône du menu s’adapte à l’apparence de macOS. Ouvrez ce menu pour commencer, terminer, retrouver l’historique ou revoir les accès.

<img src="screens/menu.png" width="312" alt="Icône orange de Foxpin et symbole monochrome de la barre des menus sur fonds clair et sombre">

Par défaut, le bandeau **Compact** apparaît au centre, juste au-dessus du Dock. Il affiche le temps et le nombre de repères. Cliquez sur le compteur pour voir la dernière cible. La flèche annule le dernier repère et le carré termine la prise.

<img src="screens/pill.png" width="248" alt="Bandeau compact après quatorze secondes de dictée et quatre repères">

Faites glisser le bandeau par la poignée ou le chrono jusqu’à l’emplacement voulu, même sur le Dock. Relâchez le pointeur sur le bord gauche ou droit de l’écran pour passer en **Mini**. La miniature se déplace librement. Cliquez sur le compteur pour le déplier.

<img src="screens/pill-mini.png" width="40" alt="Bandeau miniature avec le niveau du micro, quatre repères et le bouton d’arrêt">

Le menu Foxpin permet de masquer ou de recentrer le bandeau pendant la prise. Pour démarrer les prochaines prises en **Compact**, **Mini** ou **Masqué**, ouvrez **Réglages › Pointage › Affichage pendant la prise**. En mode **Masqué**, le chrono et les commandes restent dans la barre des menus.

Lorsque le pointage est suspendu, **vos clics atteignent l’application**. La voix peut continuer. Revenez dans **Réglages › Accès** pour vérifier l’accessibilité.

<img src="screens/warning.png" width="428" alt="Alerte de pointage suspendu et bouton Accessibilité">

## Revoir les repères

Pendant une prise, **Échap** et **Terminer et copier** enregistrent la prise. Si la transcription échoue, **Revoir** ouvre le résultat dans l’historique pour réessayer.

Chaque repère conserve son heure et sa précision dans l’historique. La recopie d’un nouvel export ne répète aucune heure. Les commandes de consultation sont accessibles en dépliant une cible. **Texte à coller** affiche ce que recevra l’agent. La dictée ouvre le texte. Sans voix, les repères apparaissent en premier. **Recopier** conserve exactement le texte enregistré, y compris pour les anciennes prises.

<img src="screens/clock.arrow.circlepath.png" width="820" alt="Historique avec quatre repères et le bouton Recopier">

## Reproduire les captures

La commande `scripts/test-ui.sh` régénère les rendus courants dans `build/checks`. Le test vérifie la fenêtre standard et la largeur minimale de 900 points, les apparences claire et sombre, le refus du micro, le pointage sans micro, l’accès restreint, la reprise d’une transcription interrompue, les formats du bandeau et le symbole du menu. Les boutons sont actionnés dans la fenêtre de test uniquement lorsque le processus peut utiliser l’accessibilité.
