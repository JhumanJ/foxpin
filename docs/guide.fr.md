<img src="../Resources/Brand/icone.png" width="100" alt="Icône Foxpin">

# Guide de Foxpin

[Site de Foxpin](https://getfoxpin.com/) · [English overview](../README.md)

Parlez, pointez, puis collez le résultat dans votre agent de code. Foxpin associe les mots d’une prise à des éléments et des zones de l’écran. Une prise peut passer d’un éditeur Vue à un site de référence puis à une application Mac.

> Ce bouton-là [#1] je veux le descendre ici. [#2] Et pour le style, inspire-toi de ça. [#3] Au survol, j’aimerais le même genre de tooltip qu’ici. [#4]

La dictée ouvre le texte. Les mentions [#1], [#2] renvoient à une fiche par geste. En mode sans micro, le texte commence par **Repères**. Le collage ne comporte aucune heure ajoutée par Foxpin. L’identifiant de la prise figure dans les commandes finales. Voir [le texte exact produit sur la prise de référence](../Fixtures/expected.md) et [l’exemple d’un tableau avec deux cellules voisines](../Fixtures/funds.expected.md).

Foxpin est une application indépendante pour **Mac Apple Silicon, macOS 14 ou supérieur**. L’interaction s’inspire de [Tack v0.4.0](https://github.com/damianpdr/tack/tree/v0.4.0). Le projet possède sa propre identité, son propre stockage et sa propre chaîne de compilation. Voir les [attributions](../NOTICE.md).

[Découvrir les écrans de Foxpin](interface.md) · [Tests et vérifications](acceptance.md)

## Installer et faire une première prise

1. [Téléchargez la version signée](https://github.com/JhumanJ/foxpin/releases/latest/download/Foxpin.dmg) et ouvrez **Foxpin.dmg**. Faites glisser **Foxpin** sur le dossier **Applications** dans la même fenêtre. Une fois la copie terminée, éjectez le disque et ouvrez **Foxpin** depuis Applications. Si vous ne pouvez pas écrire dans ce dossier, ouvrez Foxpin sur le disque et choisissez **Installer Foxpin** pour installer l’app dans votre compte.
2. Cliquez sur **Autoriser le pointage**. Dans **Réglages Système › Confidentialité et sécurité › Accessibilité**, activez **Foxpin**. Si l’app manque, faites glisser le renard du guide dans la liste. Une fois la coche verte affichée, cliquez sur **Revenir à Foxpin**. Vous pouvez aussi choisir **Continuer sans le pointage**. Les deux étapes facultatives restent visibles et vous pouvez passer chacune avec **Plus tard**.
3. **Capture écran** est facultative. Choisissez **Autoriser les captures** pour joindre une image locale de la cible à chaque repère, ou **Plus tard**. Le guide de glisser-déposer ouvre le panneau **Enregistrement de l’écran**. Si macOS rouvre Foxpin, le guide reprend selon l’autorisation réelle.
4. **Chrome** est facultatif. **Autoriser tous les sites** est présélectionné. Pour limiter l’accès à certains sites, désactivez cette option avant de cliquer sur **Activer et tester Chrome**. Autorisez l’automatisation de Chrome dans macOS, puis confirmez la connexion DevTools dans Chrome. **Plus tard** permet de passer cette étape.
5. Pour dicter, cliquez sur **Autoriser le micro**, puis validez la demande de macOS. À l’étape **Transcription**, choisissez [Parakeet ou OpenAI](#choisir-le-moteur-de-transcription). Vous pouvez aussi choisir **Annoter sans micro**.
6. Retournez dans l’app à commenter. Appuyez brièvement sur **⌃⌥R**, parlez, puis maintenez **⌥** pour cliquer sur un élément ou délimiter une zone. Avant de viser une action sensible, vérifiez que le menu Foxpin indique **Pointage actif**. Relâchez ⌥ pour interagir normalement avec l’app. Appuyez de nouveau sur **⌃⌥R**. Après la confirmation de copie, collez avec **⌘V** où vous voulez.

L’**Accueil** affiche les raccourcis des options qui restent à configurer et propose de reconnecter DevTools après une déconnexion. Après configuration, retrouvez les captures dans **Réglages › Confidentialité** et le diagnostic dans **Réglages › Chrome**. Pour ajouter des repères pendant une prise, le pointage doit être actif.

Foxpin copie une seule chaîne de texte simple. Le focus reste dans l’application utilisée. Une dictée sans repère donne la transcription seule. Si des actions ont été observées, la commande de chronologie est proposée à la fin. Si la transcription est incomplète, Foxpin copie le texte disponible et les repères en signalant les passages manquants. S’il n’a capté que du silence, il conserve l’audio et copie un court message. Sans échantillon audio ni repère, le presse-papier reste intact. Si Foxpin indique **Pointage suspendu**, vos clics restent actifs. La voix peut continuer seule.

La liste des captures figure uniquement à côté de la commande `screenshot`. Elle utilise les mêmes crochets que les repères. Au-delà de trois captures, elle affiche les deux premiers numéros disponibles puis le dernier, par exemple `📷 [#1], [#2], …, [#31]`. Cela évite d’ouvrir les suggestions de pull requests de T3 au collage. Une ancienne prise recopiée depuis l’historique conserve son format d’origine.

### Mettre à jour Foxpin

À partir de la version 1.0.9 installée dans Applications, choisissez **Rechercher des mises à jour…** dans le menu Foxpin ou celui du renard. Consultez les nouveautés puis confirmez l’installation. Si une prise ou une transcription est en cours, Foxpin attend la fin avant de redémarrer.

**Réglages › Accès › Mises à jour** permet de désactiver la vérification quotidienne. Foxpin consulte le flux signé sur GitHub sans envoyer de prise, de capture ni de contexte de site. Les copies lancées depuis l’image disque et les compilations locales ne recherchent pas de mise à jour.

Avec la version 1.0.8 ou une version antérieure, quittez Foxpin et installez une dernière fois la [version signée](https://github.com/JhumanJ/foxpin/releases/latest/download/Foxpin.dmg). Gardez vos prises et vos réglages. Après un changement de certificat, macOS peut redemander les autorisations.

### Choisir le microphone

Dans **Réglages › Voix › Microphone**, l’option **Par défaut du Mac** suit l’entrée choisie dans macOS. Le menu indique le nom du micro utilisé. Pour toujours utiliser le même micro dans Foxpin, sélectionnez-le dans la liste. Vous pouvez aussi le choisir à l’étape **Micro** du guide de démarrage.

Ce choix reste sur ce Mac et s’applique à Parakeet et à OpenAI. Il ne modifie pas l’entrée des autres applications. Si le micro choisi est débranché, reconnectez-le ou sélectionnez une autre entrée avant de dicter.

### Choisir le moteur de transcription

À la première installation, Foxpin présélectionne **Parakeet Ultra**. La mention **Recommandé** apparaît pour les langues de dictée compatibles dans le guide de démarrage et dans **Réglages › Voix**. Si vous utilisiez déjà Foxpin, votre choix de moteur reste actif.

- **Parakeet Ultra**. Cliquez sur **Télécharger** pour obtenir le modèle local d’environ 630 Mo. La préparation sur le Mac peut encore prendre quelques dizaines de secondes après le transfert.
- **OpenAI**. Cliquez sur **Créer une clé OpenAI** pour ouvrir la [page des clés API](https://platform.openai.com/api-keys). Collez la clé dans **Clé API OpenAI**. Vous pouvez choisir **Tester la connexion** avant de cliquer sur **Enregistrer**. Seul **Enregistrer** remplace la clé dans le Trousseau de ce Mac.

Pour Parakeet, **Annuler** est disponible dès la connexion. Si des fichiers ont déjà été reçus, **Reprendre** permet de poursuivre en réutilisant les données disponibles. Pendant la préparation sur le Mac, l’annulation peut attendre la fin de l’étape Core ML en cours.

Une fois le modèle installé, Foxpin le charge en arrière-plan au démarrage du micro si nécessaire. Même si vous arrêtez la prise aussitôt, la transcription utilise ce même chargement. Elle commence à l’arrêt et l’audio reste sur le Mac.

Pour libérer de l’espace, choisissez **Supprimer le modèle**, puis confirmez. Cette action efface les fichiers de Parakeet, même après un téléchargement partiel. Vos prises et vos réglages sont conservés. Attendez la fin d’une prise ou d’une transcription en cours avant de supprimer le modèle. Pour réutiliser Parakeet, téléchargez-le de nouveau. Foxpin ne passe pas automatiquement à OpenAI.

### Tester la connexion à OpenAI

Dans **Réglages › Voix › OpenAI**, laissez le champ vide pour tester la clé enregistrée. Si vous collez une autre clé, le test utilise celle que vous venez de saisir. Il envoie une seule seconde de silence générée sur le Mac au service de transcription. Ce test peut être facturé par OpenAI. Il ne consulte ni le micro, ni vos prises, ni le glossaire. **Connexion réussie** indique que le service a accepté la requête.

En cas d’erreur, consultez le message sous le bouton ou ouvrez la prise concernée dans **Historique**.

- Pour une clé refusée, contrôlez la clé et vérifiez que le projet autorise la transcription avec `gpt-transcribe`. Si macOS refuse la lecture de la clé, déverrouillez le Trousseau et autorisez son accès.
- Pour un problème de crédits ou de quota, vérifiez la [facturation de l’API](https://platform.openai.com/settings/organization/billing). [ChatGPT et l’API ont des facturations séparées](https://help.openai.com/en/articles/9039756-managing-billing-for-chatgpt-and-the-api-platform). Un plafond de dépenses peut aussi venir de la clé, du projet ou de l’organisation. Consultez les [limites de l’API](https://platform.openai.com/settings/organization/limits).
- Si trop de requêtes ont été envoyées ou si le service est indisponible, attendez un instant.

Une fois le problème résolu, choisissez **Réessayer avec OpenAI** sur la prise. Si elle est partielle, Foxpin reprend uniquement les extraits manquants.

### Choisir les langues

Dans **Réglages › Voix › Langues**, chaque choix est indépendant.

| Réglage | Effet |
| --- | --- |
| Interface | Suit les langues préférées de macOS. Le choix manuel s’applique aussi aux menus, à l’historique, aux dates et à l’aide du CLI. Les dialogues de consentement appartiennent à macOS. |
| Dictée | Conserve le mode **Français + anglais technique**, accepte une langue précise ou **Automatique**. Une reprise utilise le réglage choisi et le moteur de la prise. Les passages déjà réussis restent intacts lors d’une reprise partielle. |
| Métadonnées pour les agents | Choisit la langue des fiches, avertissements et aides des prochains exports. Une nouvelle installation utilise l’anglais. Une configuration antérieure garde le français. Changer de langue ne modifie aucun texte déjà archivé. |

Foxpin propose le français, l’anglais, l’espagnol, l’allemand, le chinois simplifié, le japonais, le portugais du Brésil, l’italien, le coréen et le russe. La dictée et les libellés relevés sur les cibles restent dans leur langue d’origine. Les traductions de l’interface et des métadonnées sont embarquées. Aucun appel de traduction n’a lieu pendant l’utilisation.

Parakeet Ultra traite l’audio sur ce Mac. Son paramètre de langue filtre le système d’écriture. Il ne garantit pas la langue reconnue. Le chinois, le japonais et le coréen ne sont pas pris en charge par ce moteur local. Pour ces choix, Foxpin avertit avant la prise ou la reprise et attend un changement explicite. Aucun basculement automatique vers OpenAI.

### Retrouver Foxpin et vérifier les accès

La fenêtre fermée, Foxpin reste dans le Dock tant que l’app tourne. Cliquez sur son icône pour revenir à l’étape en cours. Un clic droit donne accès à l’historique, aux réglages et à la copie ouverte dans le Finder. Après avoir quitté l’app, ouvrez **Foxpin** dans Spotlight avec **⌘Espace**. Le renard de la barre des menus ouvre aussi **Accueil** et **Réglages…**. Dans Foxpin, **⌘0** affiche l’accueil et **⌘1**, **⌘2**, **⌘3** changent de vue.

- Pour [Accessibilité](https://support.apple.com/fr-fr/guide/mac-help/mh43185/mac) et [Enregistrement de l’écran](https://support.apple.com/fr-fr/guide/mac-help/mchld6aa7d23/mac), cliquez sur **Autoriser** ou **Ouvrir les réglages**. Une petite fenêtre Foxpin se place près de Réglages Système. Si Foxpin est déjà dans la liste, activez son interrupteur. S’il manque, faites glisser le renard du guide dans la liste, puis activez-le.
- L’interrupteur est déjà bleu et Foxpin attend toujours ? Ouvrez **Déjà activé mais ça ne marche pas ?**. Une autorisation peut correspondre à une ancienne copie. Sélectionnez uniquement Foxpin, retirez-le avec **−**, faites glisser le renard dans la liste et activez-le. Le guide affiche une coche verte lorsque macOS confirme l’accès. **Revenir à Foxpin** reprend la configuration.
- Sans glisser-déposer, dépliez **Ajouter Foxpin avec le bouton +** dans Foxpin. Dans le sélecteur de fichiers, tapez **⇧⌘G**, puis utilisez le chemin indiqué. Le menu Foxpin propose aussi **Afficher Foxpin dans le Finder** avec **⇧⌘F**.
- **Plus tard** permet de continuer sans cet accès. Pour le micro ou la capture, si macOS demande de quitter l’application, l’aide propose **Fermer et rouvrir Foxpin**. L’app reprend l’étape en cours. **Réglages › Accès › Vérifier** relit les droits à tout moment.
- L’installation dans votre dossier personnel ne nécessite pas de mot de passe administrateur. **macOS peut demander une authentification pour modifier les droits**. Seul l’utilisateur peut les valider. Un refus du micro laisse le mode sans voix disponible. Le refus des images laisse les informations textuelles disponibles.
- Rouvrir une image disque strictement identique à la version installée affiche directement la copie d’Applications. Pour une nouvelle version, quittez la copie en cours avec **⌘Q**, puis ouvrez la nouvelle. Foxpin demande confirmation avant de placer l’ancienne copie dans la corbeille. Les prises, les clés et les préférences sont séparées de l’application. Un élément inconnu au même emplacement est préservé.

### Compiler depuis le projet

Utilisez Xcode et Swift 6.2 ou ultérieur. SwiftPM récupère FluidAudio au premier build. Python 3 vérifie les catalogues avant leur compilation par `xcstringstool`. Node sert aux tests web. Les commandes ci-dessous ne font aucune installation.

```sh
scripts/build-app.sh
open build/Foxpin.app
```

Pour préparer une image disque locale après la compilation, utilisez `scripts/package.sh`.

## Gestes et reprise

Dans **Réglages › Pointage**, cliquez sur le crayon d’un raccourci et appuyez sur les nouvelles touches. **Échap** quitte la modification. Si la combinaison est indisponible ou déjà utilisée, l’ancien raccourci reste enregistré. La flèche de la ligne rétablit sa valeur d’origine.

Pour changer le clic et le glisser, sélectionnez une ou plusieurs touches parmi **⌃ Contrôle**, **⌥ Option**, **⇧ Maj** et **⌘ Commande**. Pour remplacer la dernière touche sélectionnée, activez d’abord sa remplaçante. **Rétablir les raccourcis par défaut** restaure les cinq commandes et le geste **⌥**, sans modifier les autres réglages.

Le tableau indique les valeurs par défaut.

| Action | Utilisation |
| --- | --- |
| ⌃⌥R | Appui bref pour commencer ou terminer. Un appui maintenu enregistre jusqu’au relâchement. Le pointage accepte aussi ⌃⌥ pendant le maintien. |
| Note sur un élément | Depuis le menu, lancez la voix et suivez l’indication de pointage. Terminez avec ⌃⌥R. |
| Annoter sans micro | Depuis le menu, rassemblez plusieurs cibles sans clé, micro, téléchargement ou transcription. |
| ⌥ + clic gauche | Crée un repère dès l’enfoncement. La séquence est consommée quand le pointage est actif. Vous pouvez notamment choisir ⌃⌥ à la place. |
| ⌥ + glisser | Au-delà de 6 points logiques, crée une seule zone et conserve l’heure initiale. |
| ⌃⌥4 | Arme une sélection au clavier. Hors prise, démarre une prise sans micro. |
| Échap | Termine, enregistre et copie la prise, même pendant le tracé d’une zone. |
| ⌃⌥Z | Annule le dernier repère. ⌘Z reste disponible dans l’app active. |
| ⌃⌥V | Ouvre l’historique. Recherchez une prise, comparez les repères au texte à coller, ouvrez une fiche ou recopiez l’export exact. |

Le bandeau apparaît par défaut au centre, juste au-dessus du Dock. Glissez-le par la poignée ou le chrono où vous voulez, même sur le Dock. Pour passer en **Mini**, faites glisser le pointeur jusqu’au bord gauche ou droit de l’écran. La miniature se déplace aussi librement. Cliquez sur le compteur pour le déplier, puis cliquez à nouveau pour voir le dernier repère. Le menu Foxpin permet de masquer, réafficher ou recentrer le bandeau pendant la prise.

Dans **Réglages › Pointage › Affichage pendant la prise**, choisissez **Compact**, **Mini** ou **Masqué** pour les prochaines prises. En mode **Masqué**, le chrono et les commandes restent dans la barre des menus. Foxpin mémorise les positions par écran et par format. La flèche de réinitialisation efface les positions enregistrées.

**Annoter Foxpin** fonctionne avec le même geste que dans les autres apps. Démarrez une prise depuis la fenêtre ou avec le raccourci, puis visez un bouton, un menu ouvert, l’historique, les réglages ou le guide flottant. La fenêtre reste ouverte. Le bandeau garde ses commandes et les contours de repérage sont ignorés. Un point ou une zone sur un champ de saisie de Foxpin reste protégé. Les autres champs de la fenêtre sont masqués dans les PNG, y compris les captures de fenêtre entière. Si Foxpin ne peut pas vérifier leur position, l’image est omise.

Retirer un repère laisse un trou dans la numérotation. Une nouvelle transcription garde les numéros. Dans **Réglages › Pointage**, **Enregistrer la navigation sur ce Mac** est activé pour une nouvelle installation. Foxpin respecte le choix enregistré sur les installations existantes, même si la valeur enregistrée correspondait à l’ancien réglage par défaut. Uniquement pendant une prise, la chronologie locale garde les clics ordinaires, les défilements groupés et les changements d’app. Elle peut aussi indiquer un changement de page ou la présence d’un dialogue quand les observations le permettent. L’aide locale propose `foxpin timeline` seulement si Foxpin a enregistré au moins une de ces actions, y compris pour une dictée sans repère. Le parcours reste sur le Mac. La navigation seule ne remplace jamais le presse-papiers. Les actions ne produisent ni image, ni repère, ni appel de transcription supplémentaire.

Quand Foxpin dispose de temps fiables pour chaque mot, il place le repère au plus près du clic ou du début du glisser. Si vous cliquez au début d’un mot, le repère le précède. Vers la fin du mot, il le suit. Un clic pendant une pause reste entre les mêmes mots. Par exemple, si vous cliquez juste avant de dire « là », vous obtenez « déplace ce bouton [#1] là ». Un chevauchement entre deux mots dont les débuts et les fins restent ordonnés ne fait pas perdre les horaires des autres mots. Sans temps fiables, Foxpin garde la phrase entière. La précision de chaque repère reste consultable dans l’historique et avec `foxpin inspect` ou `foxpin timeline`. Elle ne figure pas dans le texte copié.

Dans **Historique › Repères**, chaque geste garde son temps à la milliseconde et son placement dans la dictée. Ouvrez la fiche pour copier une commande d’inspection ciblée ou obtenir le chemin de son image. **Copier la commande timeline** donne accès à toute la chronologie. **Texte à coller**, **Recopier** et `foxpin show` utilisent le texte enregistré à l’origine, y compris les horodatages des anciennes prises.

### Protéger et retrouver une prise

**Échap** et **Terminer et copier** déclenchent le même arrêt. Un second appui pendant la transcription ne l’interrompt pas. Demander à quitter Foxpin pendant une prise déclenche aussi l’arrêt. Attendez la fin de la sauvegarde avant de quitter à nouveau ou de lancer une autre prise.

Pendant l’enregistrement, Foxpin crée une sauvegarde temporaire sur ce Mac. Elle comprend l’audio par blocs d’environ un quart de seconde, les repères, les captures autorisées, les actions locales activées et les passages transcrits. Elle est retirée après l’archivage. Le réglage **Conserver l’audio après transcription** continue de s’appliquer aux prises réussies. En cas de fermeture forcée, rouvrez Foxpin puis **Historique** et choisissez **Réessayer**. Foxpin récupère ce qui a atteint le disque. Le dernier bloc audio et les changements en cours d’écriture peuvent manquer. Les passages déjà transcrits restent disponibles. Rouvrir l’app ne déclenche aucun envoi à un service de transcription.

Si le micro cesse de fournir des échantillons, Foxpin termine la prise avec ce qu’il a reçu. En cas d’échec d’écriture, gardez Foxpin ouvert, libérez de l’espace ou rétablissez l’accès au dossier des prises, puis cliquez sur **Réessayer** dans **Historique**. Foxpin garde le résultat en mémoire et tente une copie de secours sans référence locale. Une fermeture forcée peut perdre ce qui n’a pas pu être écrit.

## Contexte Chrome

L’intégration de **Google Chrome stable** est facultative et désactivée à l’origine. Elle utilise le [débogage à distance de Chrome](https://developer.chrome.com/blog/chrome-devtools-mcp-debug-your-browser-session) sur votre Mac, sans extension, profil spécial ni modification de votre projet.

1. Dans **Réglages › Chrome**, activez **Enrichir les repères Chrome**. L’accès aux sites de développement locaux est distinct et concerne HTTP et HTTPS sur `localhost`, `127.0.0.1` et `[::1]`, sur tous les ports.
2. Affichez une page de test dans une fenêtre normale de Chrome. Cliquez sur **Connecter DevTools** dans Foxpin et autorisez le contrôle de Chrome dans **Automatisation** si macOS vous le demande.
3. Si nécessaire, activez le débogage à distance dans `chrome://inspect/#remote-debugging`. Acceptez la demande de connexion dans Chrome. Le bandeau de débogage indique que la connexion est active. Chrome accorde un accès à l’ensemble du navigateur. Foxpin vérifie vos règles avant de lire les éléments d’une page.
4. Si vous avez désactivé **Autoriser tous les sites**, vous pouvez autoriser l’adresse affichée pour une prise ou durablement. Pendant une prise, le bouton **Autoriser** du bandeau compact ouvre le menu avec l’adresse exacte et ces deux choix. Ils sont aussi disponibles dans le menu Foxpin. **Plus tard** masque la demande pour ce site jusqu’à la fin de la prise. Le diagnostic reprend si le schéma, l’hôte et le port correspondent toujours au site choisi. Après une autorisation pendant la prise, pointez à nouveau la cible. Retirez les autorisations dans ce même panneau.
5. Vous pouvez changer de site et faire plusieurs prises avec la même connexion. **Vérifier à nouveau** relance le diagnostic de l’onglet actif. **Déconnecter** coupe la connexion. Après une déconnexion ou un redémarrage de Foxpin ou Chrome, vous pouvez vous reconnecter au début de la prochaine prise.

Si Chrome est ouvert et activé dans Foxpin, le bandeau compact ou le menu Foxpin propose **Connecter** lorsque DevTools est déconnecté, même si le pointage est suspendu. La prise commence immédiatement. Cliquez sur **Connecter** et confirmez dans Chrome avant de pointer. La croix masque la demande pour cette prise. Les repères créés avant la connexion gardent leur contexte initial. Pointez à nouveau un élément pour obtenir ses composants.

Si macOS refuse l’accès au pointage, ouvrez **Accessibilité** depuis le bandeau ou le menu Foxpin et activez Foxpin. La dictée continue. Attendez que le menu indique **Pointage actif** avant de pointer. Si l’accès est déjà accordé mais que le pointage s’est interrompu, cliquez sur **Réessayer**.

Une fois l’intégration activée, **Réglages › Chrome › Autoriser tous les sites** est activé par défaut pour les repères volontaires et le diagnostic des pages HTTP et HTTPS. Foxpin mémorise votre choix si vous désactivez cette option. Les exclusions, les fenêtres privées et les champs protégés restent hors périmètre. Désactivez-le pour retrouver vos choix précédents. Dans le guide initial, le choix prend effet au lancement du test Chrome. Passer l’étape ne l’active pas.

Avec **Autoriser tous les sites**, Foxpin accepte aussi les adresses Tailscale en `.ts.net`, quel que soit le port. Ces adresses ne font pas partie des sites de développement locaux, même si le serveur tourne sur votre Mac. Avec les autorisations individuelles, deux ports distincts demandent chacun un accord. Un repère déjà enregistré sans accès au site reste sans données DOM ou Vue.

Dans **Autorisations de sites**, les icônes apparaissent automatiquement pour les adresses autorisées individuellement. Au lancement de Foxpin et quand vous autorisez un site, l’app vérifie d’abord le cache du Mac. S’il manque une icône, Foxpin demande `/favicon.ico` directement au site autorisé, en HTTPS ou en HTTP sur la boucle locale. Le site voit l’adresse IP de la connexion. La requête ne transmet ni identifiant ni cookie et ne suit aucune redirection. Aucun service tiers n’intervient. Si le site ne fournit pas d’icône compatible, une initiale colorée reste affichée. Rouvrir les réglages ne relance aucun téléchargement. Une autorisation temporaire conserve l’icône en mémoire seulement. **Retirer** révoque l’autorisation individuelle et supprime la vignette. Si une autorisation générale couvre toujours ce site, les repères et le diagnostic restent possibles. Pour bloquer un domaine, ajoutez-le aux exclusions.

Pour les clics ordinaires, les options **Autoriser tous les sites** et **Sites de développement locaux** ne suffisent pas. L’origine exacte doit figurer dans **Autorisations de sites**. Pour autoriser un port précis, désactivez les options générales qui le couvrent, puis lancez le diagnostic sur le site et accordez l’accès à cette adresse. Seul un contrôle reconnu avant et après le clic peut recevoir un libellé. Un changement d’onglet, un doute sur la cible ou un passage trop rapide laisse le clic anonyme. Ces vérifications n’exécutent aucun JavaScript. Pour une cible protégée ou une app exclue, le type d’action et son heure peuvent apparaître seuls dans la chronologie.

Le **diagnostic** vise l’onglet actif de la première fenêtre indiquée par Chrome, si la page est visible. Il vérifie le centre puis, si possible, huit autres points visibles. Le script renvoie seulement des états, sans texte de la page, sélecteur, nom de composant ni chemin de fichier.

- Foxpin retient l’indice le plus précis pour chaque technologie, avec sa provenance et sa position au centre ou ailleurs dans la fenêtre. Un composant vérifié via DevTools ailleurs peut ainsi remplacer un simple style détecté au centre. À qualité égale, le centre reste prioritaire.
- **Composant confirmé** signifie que Foxpin a relié un composant au point testé. **Partiel** indique un indice utile, par exemple un fichier, une annotation JSX, un style ou la présence du moteur. L’accès à Chrome peut fonctionner même si aucun composant ne peut être confirmé.
- **Vue · composant non confirmé** indique que les styles renvoient à un fichier `.vue`. Foxpin précise si le style a été trouvé sur la cible, un sous-élément ou un parent. Vous pouvez continuer et poser un repère sur l’élément voulu.
- **Noms de composants indisponibles** indique que Foxpin n’a pu confirmer aucun nom. Le HTML et les styles restent accessibles. Essayez un bouton dans une version de développement.
- **Aucun aux points testés** ne permet pas de conclure pour toute la page. Si la page se charge encore, relancez le diagnostic une fois le contenu visible.

Un **repère** se limite à la cible sous le pointeur dans la fenêtre visible. Il ne reprend jamais les composants trouvés ailleurs par le diagnostic. Foxpin vérifie la fenêtre, l’onglet, l’URL, l’origine, la géométrie et l’identité de la réponse. Si ces contrôles échouent, ou pour la barre d’outils et les autres navigateurs, Foxpin peut utiliser l’accessibilité macOS (AX).

Quand les [métadonnées Vue](https://github.com/vuejs/core/blob/main/packages/runtime-core/src/renderer.ts) sont visibles, Foxpin distingue la **définition** du composant, son **parent possible**, la position d’un **template** et un **usage observé**. Le composant d’une icône dans un slot peut être indiqué séparément.

La mention **Vue DevTools** indique que Foxpin a retrouvé le composant d’un élément précis grâce à un registre Vue 3 accessible. La simple présence de l’extension ne suffit pas. Si Vue Tracer expose déjà une position vérifiable, `inspect --components` indique sa provenance. Aucune extension ni installation dans le projet annoté n’est nécessaire.

Pour retrouver la bonne instance, combinez `foxpin inspect UUID {numeroRepere} --components --dom --json`. Le repère indique la route filtrée, les identifiants de la cible et jusqu’à quatre `data-testid` de parents. La mention **unique** et les nombres comme **×3** décrivent les occurrences au moment du geste, dans le document ou le DOM fantôme concerné. Dans un tableau, la position observée peut changer après un tri.

Si vous passez de `/fonds?dossier=42` à `/fonds?dossier=43`, chaque repère garde l’adresse observée au moment du geste. Le texte copié et l’historique affichent tous les paramètres de l’URL, dans leur ordre d’origine, y compris les paramètres répétés ou vides. Dans le JSON de `inspect --dom`, le champ facultatif `query` les contient sans le `?`, séparément de `path`. La chronologie locale distingue aussi ce changement si Foxpin a pu vérifier les deux adresses.

**Avant de partager un repère**, vérifiez son adresse. Les recherches, données personnelles et jetons d’accès présents entre `?` et `#` figurent aussi dans le texte copié. Le fragment après `#` reste exclu.

L’app et `foxpin inspect` ne parcourent aucun projet. Avec le [skill foxpin-feedback](../Skills/foxpin-feedback/SKILL.md), l’agent peut ensuite chercher la balise d’appel dans le dépôt ouvert. Il vérifie les attributs transmis, les propriétés et les boucles. Deux boutons peuvent venir du même appel et un seul bouton visible peut correspondre à deux branches du code. Dans ce cas, l’agent signale l’ambiguïté.

Sur une page **Storybook** reconnue, Foxpin distingue l’interface de Storybook, la story dans son cadre et l’aperçu autonome. Il indique l’identifiant vérifié de la story, par exemple `tableaux--actions`. Les arguments présents dans l’URL restent visibles dans l’adresse du repère. Un bouton de l’interface de Storybook n’est jamais attribué à la story sélectionnée.

Quand la page contient déjà `data-tsd-source` ou `data-insp-path`, Foxpin peut indiquer un fichier et une position pour la cible ou pour un parent identifié séparément. Ces annotations seules ne confirment ni un composant React ni une ligne d’appel. Aucune extension, aucun serveur MCP et aucune modification du projet ne sont nécessaires.

Foxpin utilise la connexion DevTools pour interroger directement le document visible. Le lecteur ne crée aucun élément dans la page. Pour un point ou un diagnostic, il recherche le composant React 18 ou 19, Vue 3 ou Nuxt du contrôle ciblé. Cela inclut les aperçus Storybook de même origine. Les zones et les clics ordinaires ne déclenchent aucune recherche de composant.

Si le framework ne donne pas les informations recherchées, Foxpin conserve les indices disponibles. Avec Vite, Foxpin peut relier un identifiant de style présent dans le HTML à un fichier `.vue`. Il indique si le style concerne la cible, un sous-élément ou un parent. Ce lien seul ne prouve ni la définition du composant, ni son emplacement d’appel, ni un numéro de ligne.

Pour **React**, Foxpin rapproche le contrôle et son icône de leurs composants respectifs. Il indique **React DevTools** si un registre lisible confirme le Fiber courant, puis utilise les informations accessibles directement sur le rendu ou ses annotations. Quand le composant est anonyme, Foxpin peut indiquer le nom d’un composant englobant avec la mention **parent possible**. Une position JSX sur la balise HTML décrit le rendu. Un usage dans le parent exige une position distincte et un lien vérifiable entre le parent et le composant. Les versions de production et React 19 peuvent ne donner aucun emplacement.

Pour **Nuxt**, une page, un layout ou un composant peut préciser le contexte Vue du repère. [Nuxt DevTools et Vue DevTools](https://nuxt.com/modules/devtools/features) fournissent des indices distincts. Foxpin peut vérifier un composant via une racine Nuxt accessible. Il peut aussi recouper une position déjà observée sur la cible avec le calque ou le panneau visible de l’inspecteur. Un survol peut dater d’une sélection précédente. Il ne suffit jamais à attribuer un composant ou une ligne. Foxpin n’active aucun panneau et ne simule aucun clic. Les détails sont disponibles dans `foxpin inspect UUID {numeroRepere} --components`.

Foxpin lit aussi les annotations déjà présentes dans le HTML, dont `data-v-inspector` pour Vue, les positions [React Dev Inspector](https://github.com/zthxxx/react-dev-inspector/blob/dev/packages/inspector/src/Inspector/types.ts) et les couples composant/fichier JSX de Sentry. Sans indice Vue ou React, le repère conserve les informations disponibles dans le DOM, dont le libellé, le sélecteur vérifié ou marqué ambigu, la géométrie et les styles calculés.

Quand plusieurs éléments partagent la même balise, Foxpin essaie un chemin court tel que `h1 > span` et vérifie qu’il désigne la cible seule. Pour un clic dans l’espace libre près d’un couple libellé et valeur, « près de » donne un indice visuel, par exemple « Solde dû ». Les styles et le composant restent ceux du conteneur pointé. La valeur voisine reste hors de cet indice.

Chaque repère conserve ses propres indices. Selon la page, `foxpin inspect` avec `--dom` indique la section, le dialogue, le libellé associé, les identifiants, les attributs ARIA utiles et la géométrie. Dans un tableau simple, les numéros de ligne et de colonne complètent l’en-tête et le libellé de ligne quand ils peuvent être lus sans ambiguïté. `--components` sépare les sources des styles, les définitions et les usages observés. Ces commandes relisent l’archive locale sans consulter la page.

Dans le scénario `/funds/supports`, les repères #2 et #3 visent la même ligne. Le second texte est plus clair malgré une typographie identique. Le retour sur la cellule Identifiant garde son numéro #4 et reste consultable séparément. Un texte, un sélecteur ambigu ou un composant commun ne suffit jamais pour établir que deux gestes ciblent le même élément. `--css` précise les styles calculés et les dimensions mesurées. Un style `ellipsis` peut être prévu sans débordement réel. Une infobulle peut exister sans indice observable au clic.

Si l’automatisation est refusée ou que DevTools est déconnecté, le pointage conserve les informations AX et le recadrage quand ils sont permis et fiables. Sur une fenêtre privée identifiée ou une cible exclue ou protégée, Foxpin conserve uniquement l’identification du repère, son temps et un motif neutre. Le **mode Chrome strict** limite aussi les cas incertains au temps et à la géométrie.

## Agents et CLI

L’export se suffit à lui-même. Sur un autre poste, l’agent peut rechercher le composant, le libellé ou le sélecteur dans le dépôt et ignorer l’aide locale. Sur le même Mac, ouvrez **Réglages › Agents** pour installer explicitement le CLI et, séparément, le skill pour Codex ou Claude Code.

Dans le bloc final **Foxpin CLI · Contexte supplémentaire facultatif**, `inspect` permet de consulter un ou plusieurs repères. Combinez les filtres utiles sur la même ligne, par exemple `--dom --css`. La commande `screenshot` apparaît uniquement pour les prises avec recadrages. Les numéros après 📷 indiquent les recadrages et ceux après `--full` les fenêtres disponibles. La plage [#1–#4] indique quatre captures consécutives. Quand les deux listes sont identiques, `--full` apparaît seul. En cas de liste abrégée, consultez `assets.crop` ou `assets.window` avec `inspect UUID {numeroRepere} --json` sans filtre. Comparez les exemples [sans navigation](../Fixtures/expected.md) et [avec navigation](../Fixtures/funds.expected.md).

Depuis une image disque, Foxpin propose de s’installer avant de créer le lien du CLI, puis rouvre **Agents**. La procédure équivalente en ligne de commande utilise le binaire fourni avec la copie de l’app que vous garderez.

```sh
bin="$HOME/Applications/Foxpin.app/Contents/Helpers/foxpin"
"$bin" install-cli
export PATH="$HOME/.local/bin:$PATH"
foxpin doctor
foxpin skill install --agent codex
foxpin skill install --agent claude
```

Le lien `~/.local/bin/foxpin` pointe vers le binaire de l’app. Pour choisir un autre dossier, utilisez `install-cli --bin /chemin/absolu`. L’installateur ne modifie aucun profil shell. Assurez-vous que l’agent hérite du bon `PATH`. Un fichier existant différent est signalé, même si c’est un lien périmé.

Le [skill fourni](../Skills/foxpin-feedback/SKILL.md) s’installe dans `~/.agents/skills/foxpin-feedback/` pour [Codex](https://developers.openai.com/codex/skills/) ou `~/.claude/skills/foxpin-feedback/` pour [Claude Code](https://code.claude.com/docs/en/skills). Rechargez l’agent si nécessaire. Pour l’invoquer explicitement, utilisez **`$foxpin-feedback`** ou **`/foxpin-feedback`**. Un collage ne garantit pas son activation. `foxpin skill status --agent codex` indique son état, `foxpin skill uninstall --agent codex` le retire uniquement s’il est géré et intact. Remplacez `codex` par `claude` pour l’autre environnement.

### Retrouver les sources dans le projet ouvert

Pour trouver une ligne manquante, exécutez `foxpin inspect UUID {numeroRepere} --locate` depuis la racine du projet. Ce mode utilise le script inclus dans Foxpin et Python 3, même sans le skill. Indiquez un seul repère, sans filtre. La sortie courte suggère au plus six balises à vérifier. Ajoutez `--json` pour voir les autres candidats et les limites de recherche. Les indices `ownerImport` et `componentTag` indiquent respectivement un import du composant par le parent possible et une balise compatible dans son template. Une observation du navigateur et une piste dans le dépôt peuvent correspondre à deux révisions différentes.

Pour départager plusieurs balises Vue, le CLI compare leurs parents HTML, leurs classes de texte statiques et le texte observé. Il peut aussi repérer une interpolation simple comme `{{ titre }}`, sans en évaluer la valeur. Si plusieurs pistes restent plausibles, il les conserve. Les lignes sont calculées à la demande dans les fichiers du projet. Le message copié reste inchangé.

Avec un ancien CLI et Python 3, l’agent peut utiliser le script installé avec le skill. Depuis la racine du projet, remplacez `UUID` et `{numeroRepere}` par les valeurs de la prise. Pour Claude Code, utilisez `~/.claude` à la place de `~/.agents`.

```sh
foxpin inspect UUID {numeroRepere} --components --dom --json | python3 -I -S "$HOME/.agents/skills/foxpin-feedback/sources.py"
```

Le script lit les sources locales sans réseau ni exécution du projet. Pour **Nuxt**, il recoupe les catalogues générés déjà présents avec les imports, les alias, les balises `Lazy` et les fichiers existants. Pour **Storybook**, il cherche l’export dans les fichiers `*.stories.*` en s’aidant de l’index ou du manifeste local quand ils existent. Les positions proposées correspondent à la version du dépôt sur ce Mac. L’agent vérifie encore l’instance à l’aide du contexte du repère, par exemple le tableau, la colonne et la ligne. Sans Python, le skill décrit la même recherche manuelle.

Une mise à jour du skill conserve vos fichiers personnalisés. Si le guide ou le script a été modifié, l’installateur le signale et ne l’écrase pas.

### Essai reproductible sans installation

Cette séquence utilise les données synthétiques de la recette et fonctionne avec Foxpin fermé. Le changement de racine reste limité au sous-shell.

```sh
scripts/test.sh
(
  export FOXPIN_HOME="$PWD/build/Exemple"
  bin="$PWD/build/Foxpin.app/Contents/Helpers/foxpin"
  sid=70c45c31-3ecd-49e1-9af0-b44e139783f8
  "$bin" show "$sid"
  "$bin" inspect "$sid" 1 --components
  "$bin" screenshot "$sid" 2
  sid=22222222-2222-4222-8222-222222222222
  "$bin" show "$sid"
  "$bin" inspect "$sid" 2 --dom --css
  "$bin" inspect "$sid" 3 --css
  "$bin" timeline "$sid"
  "$bin" screenshot "$sid" 3 --full
)
```

Le premier repère indique `components/editor/PublishActions.vue:42:7` dans ce scénario synthétique. Le second renvoie le seul chemin de `captures/2.png`. La [page Vue de test](../Fixtures/Web/components/PublishActions.vue) est un autre exemple, dont les deux appels réels se trouvent aux lignes 9 et 10. Les [deux appels du bouton React](../Fixtures/Web/components/PublishToolbar.tsx) se trouvent aux lignes 8 et 9. Après les tests, essayez `FOXPIN_HOME="$PWD/build/Exemple" build/Foxpin.app/Contents/Helpers/foxpin inspect 18000000-1900-4000-8000-000000000003 1 --components`.

Pour comparer plusieurs cibles, indiquez leurs numéros dans l’ordre souhaité. Les filtres s’appliquent à chaque résultat. Ces deux exemples montrent une sélection puis l’ensemble de la prise.

```sh
foxpin inspect UUID 7 9 11 --components --dom --json
foxpin inspect UUID --all --css --ax
```

Un numéro répété ne produit qu’un résultat, à sa première position. `--all` parcourt les repères dans l’ordre de la prise, même si la numérotation comporte des trous. Cette option ne se combine pas avec une liste de numéros. En JSON, un seul numéro renvoie un objet. Plusieurs numéros ou `--all` renvoient un tableau, même si une seule cible reste après déduplication. Si un numéro manque dans la prise, toute la commande échoue sans résultat partiel.

Dans les commandes de fin d’export, l’identifiant de la prise remplace déjà `UUID`. Remplacez `{numeroRepere}` par le numéro entier positif du repère, par exemple `2` pour #2. Si le numéro manque, est invalide ou n’existe pas dans cette prise, `inspect` et `screenshot` affichent sur stderr un aperçu des repères disponibles et un exemple à partir d’un numéro existant. Ce résumé présente au plus douze repères. Pour proposer une capture, Foxpin vérifie la présence d’un fichier ordinaire déclaré dans la prise, sans lire les pixels. En l’absence de capture disponible, il propose `inspect`. La sortie standard reste vide en cas d’erreur, y compris avec `--json`.

| Commande | Sortie |
| --- | --- |
| `show UUID` | Texte enregistré, ou session structurée avec `--json`. |
| `timeline UUID` | Temps et précision des repères, commentaires, parcours local, clics, défilements, changements d’app, pages et dialogues observés. |
| `inspect UUID {numeroRepere}` | Une ou plusieurs cibles, ou toutes avec `--all`. Temps et placement par repère. Filtres combinables `--components`, `--dom`, `--css` et `--ax`. |
| `inspect UUID {numeroRepere} --locate` | Lignes candidates dans le projet courant pour un seul repère. |
| `screenshot UUID {numeroRepere}` | 📷 signale un recadrage sans annotation. La commande renvoie le chemin absolu d’un seul PNG et un saut de ligne. Si la fenêtre a été conservée, `--full` encadre la zone ou l’élément, ou entoure le clic si seul son emplacement est connu. En l’absence de position fiable ou avec `--full --original`, la fenêtre reste sans annotation. `--json` inclut les dimensions. |
| `doctor` | Version, schéma, racine, binaire et skill. Les permissions Mac se vérifient dans l’app. |
| `models` | État local des moteurs. |
| `transcribe /chemin/audio.m4a` | Ajoutez `--local` pour utiliser Parakeet. Sans cette option, la commande utilise OpenAI quel que soit le choix du moteur dans l’app. `--auto` choisit la détection de langue. |

Utilisez `--help` avec chaque commande et `--json` pour les consultations structurées. Les erreurs arrivent sur stderr. Les statuts sont 0 pour un succès, 2 pour les arguments, 3 pour une prise absente ou expirée, 4 pour un repère absent, 5 pour une ressource indisponible, 6 pour une archive invalide ou un accès refusé, 7 pour un conflit. Les lectures ne demandent ni clé, ni réseau, ni accès au micro ou au navigateur. Les arguments de session acceptent exclusivement un UUID canonique et, pour une cible, un entier positif. Aucune résolution implicite de `latest`.

## Confidentialité et stockage

- **Voix.** [Parakeet Ultra](https://huggingface.co/FluidInference/parakeet-ultra-coreml) traite la prise sur le Mac. Ses fichiers restent dans `~/.foxpin/models/parakeet-ultra/`. Si vous choisissez [OpenAI](https://developers.openai.com/api/docs/guides/speech-to-text/), Foxpin envoie à `gpt-transcribe` après l’arrêt les morceaux audio, les langues choisies et le glossaire facultatif. En mode automatique, la requête omet les langues. Les heures exactes des repères restent dans l’historique, `timeline` et `inspect`.
- **Captures.** Recadrage local seul par défaut, fenêtre entière en option ou **Sans image**. Le menu permet de couper les images pendant une prise pour les gestes suivants. L’absence d’autorisation n’empêche pas les repères. Des données privées peuvent rester visibles à proximité de la zone sélectionnée. Utilisez les exclusions d’applications et de domaines ainsi que le mode sans image avant de montrer une page sensible.
- **Durée de conservation.** Dans **Réglages › Confidentialité › Historique**, choisissez 1, 3, 7, 14, 30 ou 90 jours avec **Conserver les prises pendant**. Le délai par défaut est de 1 jour (24 h). Il s’applique à la prise entière, y compris la transcription, les repères, la chronologie, les captures et l’audio enregistré. Un réessai ne repousse pas l’échéance. Pour une prise récupérée après un arrêt brutal, le délai commence à la récupération. Foxpin demande confirmation avant de raccourcir la durée. Après une mise à jour, la durée de l’historique existant reste sélectionnée. Les anciens fichiers audio ayant déjà une échéance plus courte la conservent.
- **Sauvegarde locale.** `~/.foxpin/sessions/<uuid>/` contient `session.json` (schéma 1), `transcript.txt`, `prompt.md`, les PNG disponibles et éventuellement `audio.m4a`. Désactivez **Conserver l’audio après transcription** pour ne pas enregistrer l’audio des prochaines transcriptions réussies. En cas d’échec ou de transcription partielle, l’audio reste disponible pour un réessai tant que la prise existe. À l’échéance, le CLI ne donne plus accès à la prise. Foxpin supprime le dossier après le traitement en cours ou à la prochaine ouverture si l’app est fermée. Le texte déjà collé reste utilisable.
- **Racines isolées.** L’app et le CLI acceptent `FOXPIN_HOME` puis `TACK_FEEDBACK_HOME` avec un chemin absolu. `FOXPIN_SKILL_HOME` isole l’installation des skills, notamment pendant les tests. Les commandes de consultation ouvrent uniquement le dossier demandé.
- **Première ouverture après renommage.** Sans configuration actuelle ni racine personnalisée, Foxpin peut reprendre les réglages compatibles de `~/.voxpin/preferences.json`. Il ouvre le guide et laisse les fichiers d’origine en place. Pour consulter une ancienne prise, sélectionnez son dossier avec **Historique › Ouvrir une archive…** ou indiquez l’ancienne racine à une seule commande de lecture avec `FOXPIN_HOME`. Les archives Tack v0.4.0 se lisent sur sélection explicite. Le dossier `~/.tack` reste indépendant.
- **Identité.** L’app `net.nahum.foxpin` utilise le service Trousseau `net.nahum.foxpin.transcription`. Accordez les accès à cette copie de Foxpin et saisissez à nouveau la clé si nécessaire. Les anciennes clés ne sont ni lues ni supprimées. `OPENAI_API_KEY` est pris en charge uniquement en développement ou par la commande explicite `transcribe`.
- **Signature.** Le script accepte `FOXPIN_SIGN_IDENTITY` en priorité. Pour conserver le même certificat Apple Development, vous pouvez enregistrer son empreinte publique de 40 caractères dans `.foxpin-signing`, hors Git. Cette identité s’applique aussi aux compilations de développement. Si elle est indisponible, la compilation s’arrête. Sans choix configuré, le script utilise « Foxpin Local Signing » si disponible, puis une signature ad hoc par défaut. macOS peut redemander les autorisations après un changement de signature. Les builds de développement utilisent `net.nahum.foxpin.development` et `~/.foxpin-development`, séparés de l’app installée. Le script ne publie aucune version. Les mises à jour intégrées sont réservées aux versions de distribution. Foxpin ne collecte pas de télémétrie.

Voir la [procédure de test](acceptance.md) et les [choix d’architecture](architecture.md).
