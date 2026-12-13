<p align="center"><img src="Assets/icon.png" width="128" alt="Icône de DockApp"></p>

# DockApp

Éditeur de Dock pour macOS : ajoutez des espaces vides entre les icônes, réorganisez et retirez des éléments, avec un aperçu avant d'appliquer.

<p align="center"><img src="Assets/screenshot.png" width="900" alt="Fenêtre de DockApp : aperçu du Dock avec des espaces vides entre les icônes"></p>

## Démonstration

<p align="center"><img src="Assets/demo.gif" width="900" alt="Ajout de deux espaces et d'un demi-espace, puis déplacement d'une icône"></p>

## Fonctionnalités

- Aperçu du Dock actuel : les applications, puis les dossiers et fichiers.
- Ajout d'espaces vides et de demi-espaces, après l'élément sélectionné.
- Réorganisation par glisser-déposer ou avec les flèches, au sein d'une même section.
- Retrait d'un élément avec le bouton « Retirer » ou la touche ⌫.
- Rien n'est écrit tant que vous n'avez pas cliqué sur « Appliquer… » ; le Dock redémarre alors.
- Sauvegarde automatique avant chaque écriture, et bouton « Restaurer… » pour revenir en arrière.
- Avertissement si le Dock a été modifié ailleurs depuis son chargement dans DockApp.

## Installation

### Télécharger l'app

1. Récupérez `DockApp-x.y.z.dmg` sur la page [Releases](https://github.com/johnnypierre/DockApp/releases).
2. Ouvrez l'image disque et glissez DockApp dans Applications.
3. Au premier lancement, macOS refuse d'ouvrir l'app, car elle n'est pas notarisée par Apple. Ouvrez Réglages Système → Confidentialité et sécurité, puis cliquez sur « Ouvrir quand même ». Sur macOS 13 et 14, un clic droit sur l'app puis « Ouvrir » suffit.

### Compiler depuis les sources

Il faut macOS 13 ou plus récent et Xcode.

```bash
git clone https://github.com/johnnypierre/DockApp.git
cd DockApp
./build-app.sh
open DockApp.app
```

Le script produit `DockApp.app` (binaire universel, Apple Silicon et Intel) et `DockApp-x.y.z.dmg`. Une app compilée sur votre Mac n'est pas bloquée par Gatekeeper.

### Essayer sans toucher à son Dock

Le mode démo affiche un Dock d'exemple à la place du vôtre et n'écrit jamais rien :

```bash
open DockApp.app --args --demo
```

## Sauvegardes

Avant chaque écriture, DockApp enregistre l'état du Dock dans `~/Library/Application Support/DockApp/` :

- `backup-last.plist` : l'état précédant la dernière écriture. « Restaurer… » le remet en place et sauvegarde l'état courant à sa place, donc restaurer une seconde fois y revient.
- `backup-original.plist` : l'état précédant la toute première écriture. Ce fichier n'est jamais écrasé.

Pour revenir à l'état d'origine sans passer par l'app :

```bash
defaults import com.apple.dock ~/Library/Application\ Support/DockApp/backup-original.plist
killall Dock
```

## Fonctionnement

DockApp lit et écrit les clés `persistent-apps` et `persistent-others` des préférences `com.apple.dock`, puis relance le Dock avec `killall Dock`. Les espaces sont des tuiles `spacer-tile` et `small-spacer-tile`, que le Dock gère lui-même : aucun processus ne tourne en arrière-plan, et les espaces restent en place une fois DockApp fermée ou supprimée.

## Limites

- L'app est signée ad hoc et non notarisée, d'où l'étape Gatekeeper à l'installation.
- L'interface est en français uniquement.
- Les applications ouvertes non épinglées et les applications récentes ne sont pas affichées.
- L'avertissement de modification extérieure compare l'ordre, le type et la cible des éléments. Un changement de réglage d'affichage d'une pile fait entre-temps n'est pas détecté et sera écrasé à l'application.
- DockApp est développée sur macOS 27. Les versions antérieures, à partir de macOS 13, ne sont pas testées.

## Développement

`swift run` lance l'app sans passer par le bundle, et `swift run DockApp --demo` la lance en mode démo.

Les images de ce README se régénèrent depuis la racine du dépôt :

- `swift scripts/make-icon.swift` pour l'icône ;
- `swift scripts/make-demo.swift`, après `./build-app.sh`, pour la capture et la démonstration. L'app rejoue une visite guidée en mode démo et capture elle-même sa fenêtre.

## Licence

[MIT](LICENSE)
