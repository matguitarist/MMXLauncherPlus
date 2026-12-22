# MMX Launcher Plus

> [English version](README.md)

Un lanceur natif pour Mac Apple Silicon qui compile les recompilations statiques de [`mstan`](https://github.com/mstan) pour *Mega Man X*, *X2* et *X3* (Super Nintendo, `snesrecomp`) ainsi que *Mega Man X4*, *X5* et *X6* (PlayStation, `psxrecomp`) directement sur votre Mac à partir de vos propres ROM et disques, en gardant sauvegardes, réglages et mods isolés par profil.

**[Télécharger MMX Launcher Plus](https://github.com/matguitarist/MMXLauncherPlus/releases/latest/download/MMXLauncherPlus.dmg)** · macOS 26 ou plus récent, Apple Silicon.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/play-dark.webp">
  <img src="docs/screenshots/play-light.webp" alt="Page Jouer de MMX Launcher Plus pour Mega Man X">
</picture>

## Ce qu’il fait

- **Vérifie vos ROM sur place** (`.sfc`, `.smc`, `.zip` ou `.7z`) pour *Mega Man X* (USA Rev 1), *Mega Man X2* (USA) et *Mega Man X3* (USA), sans jamais les copier ni les envoyer.
- **Accepte vos disques PlayStation** en `.chd`, `.cue` avec son `.bin`, ou `.bin` : *Mega Man X4* (USA), *Mega Man X5* (USA) et *Mega Man X6* (USA, v1.1). Un CHD est décompressé une fois dans le dossier de données, environ 600 Mo, pour que le jeu démarre vite. Aucun BIOS requis. X6 n’a pas encore été testé sur un Mac.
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

MMX Launcher Plus ne contient **aucune ROM, aucun fichier de jeu et aucun code généré**. Vous fournissez vos propres ROM et disques obtenus légalement ; chaque portage est compilé localement sur votre Mac. Les projets en amont `MegaManXSNESRecomp`, `MegaManX2Recomp`, `MegamanX3SNESRecomp`, `MegaManX5Recomp`, `MegaManX6Recomp`, `snesrecomp` et `psxrecomp` sont publiés sous licence PolyForm Noncommercial 1.0.0 ; `MegaManX4Recomp` est sous licence MIT. Les CHD sont lus avec [libchdr](https://github.com/rtissera/libchdr), dont les licences sont dans [Vendor](Vendor/Third-Party%20Licenses.txt). Projet non officiel, non affilié à Capcom ni aux auteurs des projets en amont.

## Licence

MIT — voir [LICENSE](LICENSE).
