# BLOCKBOUND: INFINITE WORLDS

**An offline first-person voxel survival sandbox built with Godot 4.8.**

The active project is in `godot/`. Open that folder with Godot 4.8 stable.

## Included gameplay and systems

- Coordinate-seeded, effectively infinite procedural world streamed in chunks as you explore.
- Rolling hills, mountain ridges, beaches, ocean, climate zones, forests, caves and coal/iron ore veins.
- Original locally generated pixel-art block atlas. It is Minecraft-inspired, but does not copy or redistribute Minecraft's texture files.
- Procedural trees with trunks and leaf canopies.
- First-person gravity, collision, jumping, fall damage, mining and block placement.
- Passive sheep and pigs, hostile zombies and cave crawlers with simple roam/chase/attack AI.
- Nine-slot hotbar, inventory and crafting recipes for planks, sticks, a wooden pickaxe, crafting table and furnace.
- Day/night cycle, dynamic sun lighting, shadows, fog and translucent animated water.
- Graphics presets, render distance, FOV, mouse sensitivity, texture filtering, VSync, fullscreen and gravity settings.
- Custom key binding screen and Android touch movement/look/mine/place/jump/craft/attack controls.
- Autosave for block edits, player position, health, inventory, time, settings and custom bindings.
- Offline runtime. No external runtime assets or network services.

## Controls

| Action | Default |
|---|---|
| Move | WASD |
| Look | Mouse |
| Jump | Space |
| Sprint | Shift |
| Mine / break block | Left mouse |
| Place block | Right mouse |
| Attack mob | F |
| Crafting | E |
| Hotbar | 1–9 |
| Pause | Esc |

Controls can be remapped in Settings. On Android, drag the right side to look and use the on-screen movement/action buttons.

## Build the EXE and APK

GitHub Actions automatically builds a Windows x86-64 executable and a directly installable ARM64 Android APK on every main-branch push that changes `godot/` or the build workflow.

1. Open [GitHub Actions](https://github.com/siddop422/CHATGPT-GAME/actions/workflows/build.yml).
2. Watch the **Build BLOCKBOUND (Godot Windows + Android)** workflow.
3. After a successful build, open the generated [GitHub Releases](https://github.com/siddop422/CHATGPT-GAME/releases) and download `BLOCKBOUND.exe`, `BLOCKBOUND.apk`, or the combined ZIP.

The APK is release-template exported and signed with a temporary CI test key to remove debug overhead. Each build gets a new test key, so uninstall the previous test APK before installing a newer build. Google Play publication requires a private, persistent release keystore. The Windows EXE embeds the game data.

## Version and renderer

Godot 4.8 stable, released 10 December 2026. GL Compatibility is used for broad Windows/Android hardware support. Android export uses JDK 17 and Android SDK API 36.

## Scope

This is an original voxel sandbox, not a Minecraft clone using Mojang files. World size has no fixed map boundary: chunks are generated around the player. Water uses an animated vertex-wave material over generated water blocks. The game includes physics-based movement/collision and basic mob AI. Multiplayer and Minecraft-compatible save formats are not included.


## Smaller downloads

The Android APK uses Godot's ARM64 release template without debug overhead. The Windows EXE remains the original unmodified Godot executable: UPX rejects its PE section layout, so the build does not force-pack or risk corrupting it.

To reduce download size, GitHub Releases also includes LZMA2 Ultra-compressed `.7z` archives:
- `BLOCKBOUND-Windows.7z` contains the Windows EXE.
- `BLOCKBOUND-Android.7z` contains the APK.
- `BLOCKBOUND-All-Platforms.7z` contains both files.

Extract the archive with 7-Zip to get the normal `.exe` and `.apk`. The raw downloads and standard ZIP remain available too. The EXE is still about 104 MB after extraction; the 7z archive reduces transfer size, not installed size.
