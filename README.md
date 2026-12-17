<div align="center">
  <img src="image.png" width="400" alt="Aperçu de l'application">
</div>

# Nettoyage clavier

Petite app macOS qui désactive le clavier pendant une durée choisie, pour le nettoyer sans taper n'importe quoi. La souris et le trackpad restent actifs : un clic suffit pour déverrouiller.

L'interface est native, avec une fenêtre translucide et un disque en Liquid Glass sur macOS 26 et plus récent (matériau translucide classique sur les versions antérieures).

## Fonctionnalités

- Verrouillage de tout le clavier, y compris les touches de volume, de luminosité et de lecture
- Durées au choix : 30 s, 1 min, 2 min, 5 min, 10 min
- Compte à rebours au centre d'un anneau de progression qui se vide seconde par seconde
- Déverrouillage automatique à la fin, ou à tout moment avec le bouton « Déverrouiller »
- Petit son système au déverrouillage
- Fenêtre translucide qui laisse voir le bureau
- Bulle de survol « liquide » : elle glisse d'un bouton à l'autre avec un effet de ressort, et se resserre au clic
- Thème clair et sombre automatique, couleur d'accent du système
- Animations réduites automatiquement si « Réduire les animations » est activé dans macOS
- Icône générée par le script de build

Le bouton d'alimentation et Touch ID ne peuvent pas être bloqués par un logiciel.

## Contenu du dossier

| Fichier | Rôle |
| --- | --- |
| `NettoyageClavier.swift` | Code de l'app (interface et blocage du clavier) |
| `make-icon.swift` | Dessine l'icône de l'app |
| `build.sh` | Compile l'app, génère l'icône, signe et crée le `.app` |

## Construire l'app

À faire une seule fois, installer les outils de compilation :

```
xcode-select --install
```

Ensuite, dans le dossier du projet :

```
cd ~/Documents/NettoyageClavier
bash build.sh
```

Le script crée **Nettoyage clavier.app** à côté des fichiers et ouvre le Finder dessus.

Pour l'installer :

```
cp -R "Nettoyage clavier.app" /Applications/
```

Lance toujours la même copie (celle de `/Applications`), car macOS considère deux copies comme deux apps différentes.

## Autorisations

Au premier verrouillage, macOS demande l'accès. Active **Nettoyage clavier** dans Réglages Système > Confidentialité et sécurité :

- **Accessibilité**
- **Surveillance de l'entrée**, si macOS le demande

Puis relance l'app.

## Garder les autorisations après une recompilation

macOS lie l'autorisation à la signature de l'app. Avec la signature locale par défaut, elle change à chaque build, et l'ancienne autorisation devient périmée même si la case reste cochée. `build.sh` efface alors l'ancienne autorisation tout seul : il suffit de l'accorder à nouveau.

Pour ne plus avoir à le faire, crée un certificat une seule fois :

1. Ouvre **Trousseaux d'accès**, puis Trousseaux d'accès > Assistant de certification > **Créer un certificat**
2. Nom : `Nettoyage Clavier Local`
3. Type d'identité : **Racine auto-signée**, type de certificat : **Signature de code**
4. Relance `bash build.sh` : il détecte le certificat et signe avec lui

## Dépannage

**La fenêtre d'autorisation revient alors que la case est cochée.** Efface les anciennes autorisations, puis relance l'app et accorde-les à nouveau :

```
tccutil reset Accessibility local.nettoyageclavier
tccutil reset ListenEvent local.nettoyageclavier
```

**« permission denied » sur `build.sh`.** Lance-le avec `bash build.sh`, pas `./build.sh`.

**macOS bloque l'ouverture de l'app.** Clic droit sur l'app > Ouvrir, puis confirme.

**Erreur de compilation.** Vérifie que les outils sont installés avec `xcode-select --install`, puis relance le build.

## Personnalisation

- **Transparence de la fenêtre :** dans `buildWindow` de `NettoyageClavier.swift`, change `background.material` : `.underWindowBackground` (actuel, doux), `.hudWindow` (plus sombre), `.sidebar` (plus clair), `.popover`.
- **Durées :** modifie le tableau `durations` dans `AppDelegate` (en secondes) et le tableau `labels` dans `LiquidControls` pour les libellés. Garde le même nombre d'éléments dans les deux (5 par défaut).
- **Nom ou identifiant de l'app :** variables `NAME` et `BUNDLE_ID` en haut de `build.sh`. Si tu changes l'identifiant, adapte aussi les commandes `tccutil`.
