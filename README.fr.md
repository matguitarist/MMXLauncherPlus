# MMX Launcher Plus

Un lanceur natif pour Mac Apple Silicon qui compile les recompilations statiques `snesrecomp` de [`mstan`](https://github.com/mstan) pour *Mega Man X*, *Mega Man X2* et *Mega Man X3* directement sur votre Mac à partir de vos propres ROM `.sfc`/`.smc`, en gardant sauvegardes, réglages et mods isolés par profil.

[Télécharger la dernière version](https://github.com/matguitarist/MMXLauncherPlus/releases/latest/download/MMXLauncherPlus.dmg) · [English](README.md)

## Ce qu’il fait

- **Vérifie vos ROM sur place** (`.sfc`, `.smc`, `.zip` ou `.7z`) pour *Mega Man X* (USA Rev 1), *Mega Man X2* (USA) et *Mega Man X3* (USA), sans jamais les copier ni les envoyer.
- **Compile nativement sur Apple Silicon** à partir de commits épinglés, avec les outils de ligne de commande d’Apple et des outils isolés (sans Homebrew).
- **Met les jeux à jour** : signale chaque nouvelle version d’un portage sur GitHub, montre les nouveautés et recompile votre profil en un clic, en gardant sauvegardes, réglages et mods.
- **Profils et sauvegardes** : gérez plusieurs profils par jeu avec `config.ini`, `mmx-password.srm`, états de sauvegarde et copies de sécurité automatiques.
- **ROM donneuses pour les mods de X1** : vos ROM X2 et X3 vérifiées alimentent automatiquement les mods Zero, Saber Zero, Coop et armes/armures X2/X3 dans X1.

## Compiler depuis les sources

Nécessite macOS 26 sur Apple Silicon et Swift 6.2 (Xcode ou outils de ligne de commande) :

```zsh
./build.sh --open
```

## Mentions légales

MMX Launcher Plus ne contient **aucune ROM, aucun fichier de jeu et aucun code généré**. Vous fournissez vos propres ROM `.sfc`/`.smc` obtenues légalement ; chaque portage est compilé localement sur votre Mac. Les projets en amont `MegaManXSNESRecomp`, `MegaManX2Recomp`, `MegamanX3SNESRecomp` et `snesrecomp` sont publiés sous licence PolyForm Noncommercial 1.0.0. Projet non officiel, non affilié à Capcom ni aux auteurs des projets en amont.

## Licence

MIT — voir [LICENSE](LICENSE).
