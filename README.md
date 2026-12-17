<p align="center">
  <img src="docs/horizon.svg" alt="DoomiOS — static recompilation for ARM64 on iOS 26 and later" width="100%">
</p>

<p align="center"><strong>Run the single-player campaign of DOOM (2016) natively on iPhone and iPad.</strong></p>
<p align="center">
  <a href="#getting-started">Getting started</a> ·
  <a href="ios/BUILDING.md">Build guide</a> ·
  <a href="#tuning-the-game">Performance</a> ·
  <a href="#keeping-your-progress">Saves</a> ·
  <a href="#under-the-hood">Architecture</a>
</p>

DoomiOS translates the Windows x64 game into C on your Mac, then compiles it for Apple silicon. On your device, the game runs locally. Touch controls, controller mapping and a live performance display sit alongside the original campaign.

> [!IMPORTANT]
> **Bring your own copy of DOOM (2016).** This unofficial project ships source and build tools only. You build the app locally using your own Windows Steam or GOG installation. Keep the resulting app, translated code, game files and mod packs private.

## Getting started

| What you need | Details |
| --- | --- |
| Build machine | Apple silicon Mac, Xcode with the iOS 26 SDK, Homebrew and about 30 GB of working space |
| Device | iPhone or iPad running iOS or iPadOS 26 or later, Developer Mode enabled, and a compatible signing profile |
| Game | Windows Steam or GOG edition of DOOM (2016) with the Vulkan executable ([GOG notes](ios/BUILDING.md#gog-edition)). Allow roughly 74 GB for the game on the device, plus space for the app and saves |

```sh
git clone https://github.com/Dellex101/DoomiOS.git
cd DoomiOS
```

1. **[Build and sign the app](ios/BUILDING.md)** on your Mac. Install it on your device through Xcode.
2. **Copy the complete game folder** into the app using Finder file sharing or Files. In Files, check for `On My iPhone → DOOM → DOOM → DOOMx64vk.exe`. The two DOOM folders are intentional.
3. **Launch the game** and tap the sliders in the upper-right corner. Start with the Balanced preset and a 40 FPS target. Reopen the app after changing the graphics preset.

## Tuning the game

| Control | What it changes |
| --- | --- |
| Frame limit | Game default, 30, 40, 60, 90 or 120 FPS. The target is a ceiling. Actual performance depends on the scene and device. |
| Graphics | Performance at 60%, Balanced at 75%, Quality at 100%, or a manual scale from 50% to 100%. Dynamic resolution uses the engine’s own scaler. |
| Performance HUD | FPS alone or a full readout of CPU use, GPU time per frame, app memory and the iOS thermal state. GPU time is measured in milliseconds. |
| Thermal protection | Caps rendering at 40 FPS under Serious pressure and 30 FPS under Critical pressure. Lower limits remain in effect. |
| Controller | Adjust stick deadzones, remap buttons and swap triggers. Auto-hide clears touch controls when a compatible controller connects. |
| Touch | Move controls and adjust their size and opacity. The settings button stays accessible. |

**On-device status** · The opening campaign mission, checkpoint reload and controller input have been observed on hardware. Full campaign completion, sustained high refresh rates and every device configuration remain unverified. A GPU device loss can freeze the picture while audio continues. See [troubleshooting](ios/BUILDING.md#troubleshooting).

## Keeping your progress

Open **Save manager** to see which profile is active. The same slot number can hold different checkpoints in different profiles.

| Profile | When it opens |
| --- | --- |
| Original | No pack or assists selected, with the option to keep Assists saves switched off |
| Assists | Any campaign assist is enabled, or **Use Assists saves with assists off** is on and no pack is active |
| Modded | A resource pack is active with gameplay assists off |

A new build backs up the active profile before starting the game when save data exists. For a manual backup, pause, wait for the save indicator to clear and select **Back up all slots**. Copy the whole dated folder from **Files → DOOM → Save Backups** to another drive before deleting the app. A restore takes effect the next time that profile opens.

> [!TIP]
> If Continue shows an old or damaged slot, check the profile and checkpoint time before starting over. Keep the entire save folder together, including its verification files.

### Optional campaign settings

**Campaign assists** offers experimental health, ammo, throwable and air-jump settings. Changes apply on restart. **Mod manager** loads one prepared resource pack at a time. [Prepare a pack locally](ios/BUILDING.md#optional-resource-packs) and keep a backup before testing. Developer mode can permanently mark progress.

## Under the hood

```mermaid
flowchart LR
  subgraph Mac
    A[Windows x64 files] --> B[Recomp-Framework] --> C[Generated C] --> D[Clang · ARM64]
  end
  subgraph Device
    D --> E[Game + iOS runtime]
    E --> F[UIKit + GameController]
    E --> G[Vulkan] --> H[KosmicKrisp] --> I[Metal]
  end
```

| Source | Role |
| --- | --- |
| [src](src) | Game configuration and native functions |
| [framework](framework) | Bundled translator and compatibility runtime |
| [ios/runtime](ios/runtime) | Startup, display, input, performance HUD and save management |
| [ios/scripts](ios/scripts) · [ios/patches](ios/patches) | Build tools, iOS adapters and Mesa patches |
| [ios/tests](ios/tests) | Local checks for settings, controls and save handling |

## Credits and licensing

Built on [NightSightProductions’ DOOM-Recomp](https://github.com/NightSightProductions/DOOM-Recomp), [Recomp-Framework](https://github.com/NightSightProductions/Recomp-Framework) and [yoshisuga’s iOS port](https://github.com/yoshisuga/DOOM-Recomp/tree/ios-port). Vulkan rendering uses Mesa’s [KosmicKrisp](https://docs.mesa3d.org/drivers/kosmickrisp.html).

See the [MIT license](LICENSE) and [framework notices](framework/LICENSE). DOOM and its game content belong to their respective owners. This independent project has no affiliation with id Software, Bethesda or ZeniMax.
