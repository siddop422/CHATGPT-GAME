# BLOCKBOUND: INFINITE WORLDS

A first-person voxel sandbox built in Unity 2022.3.62f1. The world is generated from coordinates and streamed in chunks as you explore. Pixel-style textures are generated locally at runtime, and the game needs no online services or downloaded runtime assets.

## Gameplay
- Effectively endless chunk-streamed terrain with rolling hills, ridges, beaches and ocean shelves.
- Procedural forests, caves and layered stone.
- Pixel-style grass, dirt, stone, sand, logs, leaves, planks and crafting-table textures.
- Animated water surfaces.
- First-person movement, jumping, mining, block placement and an eight-slot hotbar.
- Craft planks, sticks, crafting tables and wooden pickaxes.
- Windows keyboard/mouse controls and Android landscape touch controls.
- Offline runtime.

## Controls
Windows: WASD move, mouse look, Space jump, left click mine, right click place, mouse wheel or 1–8 select, E/Tab craft, Escape release cursor.
Android: drag the left side to move and the right side to look; use the Mine, Place, Jump and Craft buttons.

## Open in Unity
Install Unity 2022.3.62f1 with Windows Build Support and Android Build Support. Open this repository in Unity Hub. The editor bootstrap creates the playable scene and registers it in Build Settings on first load. Press Play.

## Build the EXE and APK
The Actions workflow named "Build BLOCKBOUND (Windows + Android)" makes a Windows player and an Android APK, uploads both as artifacts, and can publish a combined release ZIP.

GameCI requires a Unity license secret:
1. Follow https://game.ci/docs/github/activation/ to activate a Unity Personal license and locate the generated .ulf file.
2. In GitHub, open Settings -> Secrets and variables -> Actions.
3. Add three repository secrets: UNITY_LICENSE (the complete .ulf file contents), UNITY_EMAIL (the Unity account email), and UNITY_PASSWORD (the Unity account password).
4. Open Actions, select "Build BLOCKBOUND (Windows + Android)", and click "Run workflow".

The Windows download includes the EXE and its required data folder; keep them together. The Android download is an APK. Persistent world saving and multiplayer are not implemented in this first version.

Android application ID: com.siddop422.blockbound (ARM64, minimum API 23).
