# Building DoomiOS

[← Project overview](../README.md)

Use an Apple silicon Mac with full Xcode, the iOS 26 SDK and Homebrew. Open Xcode once, install its components and add your Apple account. Use a physical device with Developer Mode enabled. All commands below run from the repository root.

## 1. Prepare the toolchain

The matching framework is included in this tree. No submodule setup is required.

```bash
brew install llvm libclc spirv-llvm-translator spirv-tools spirv-headers bison meson ninja pkg-config xcodegen python
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun --sdk iphoneos --show-sdk-path
python3 -m venv .venv
.venv/bin/pip install capstone==5.0.6 lief==0.16.6
```

## 2. Check the game build

Set `GAME` to the folder that contains the Windows Vulkan executable. Keep that folder outside this checkout. The translator and campaign settings depend on a specific binary layout.

```bash
export GAME="/path/to/DOOM"
ln -s "$GAME/DOOMx64vk.exe" orig.exe
ln -s "$GAME/superscriptx64.dll" orig_superscript.dll
ln -s "$GAME/bink2w64.dll" orig_bink.dll
shasum -a 256 -c docs/game.sha256
```

Check that all three entries say **OK** before continuing. The listed hashes identify the locally tested files. A different release needs separate validation.

### GOG edition

The GOG release of `DOOMx64vk.exe` is a different build from the Steam one, so it has its own address tables. Check it against `docs/game_gog.sha256` instead (the two DLLs are identical to Steam's):

```bash
shasum -a 256 -c docs/game_gog.sha256
```

Then, in step 3, replace `make gen` with:

```bash
make gen NATIVE=tools/native_gog.txt PATCHES=tools/patches_gog.txt
```

Every other step is the same; `build_assists.sh` detects the edition from the translation. An app built from one edition only runs with that edition's game folder.

## 3. Translate and compile

The driver script fetches the Mesa revision in [MESA_COMMIT](MESA_COMMIT). Keep local changes out of its disposable checkout under `ios/build/mesa`.

```bash
make gen
.venv/bin/python framework/tools/recomp64.py orig_superscript.dll gen_superscript_ios --module superscriptx64 --rebase 155000000
.venv/bin/python framework/tools/recomp64.py orig_bink.dll gen_bink_ios --module bink2w64 --rebase 156000000 --no-abi-trim
bash ios/scripts/build-kosmickrisp-ios.sh
make -f ios/Makefile libs -j8
python3 ios/scripts/gen_display_ios.py .
python3 ios/scripts/ios_files.py
python3 ios/scripts/ios_pad.py
bash ios/scripts/build_assists.sh
(cd ios/app && xcodegen generate)
open ios/app/DOOM.xcodeproj
```

Run the assists script after rebuilding the game archive, even if you plan to leave assists off. It prepares the optional settings hooks using copies of four translation units.

## 4. Sign and install

Choose **DOOM → Signing & Capabilities** in the generated project. Select your team and use a unique bundle identifier. The target requests extended virtual addressing and an increased memory limit. Check that your provisioning profile supports both. Regenerating the Xcode project resets changes made only in Xcode.

Select the connected device, use the Release configuration and run. After installation, close the app and transfer the entire Windows game folder into its Files container. Reopen DOOM when copying finishes.

```text
DOOM/                     app document container
└── DOOM/                 Windows installation
    ├── DOOMx64vk.exe
    ├── superscriptx64.dll
    ├── bink2w64.dll
    ├── base/
    └── virtualtextures/
```

This is a partial listing. Keep the rest of the installation intact. Keep your bundle identifier and team consistent when updating and export saves before replacing the app.

## Optional resource packs

Use a trusted ZIP whose `mod/` entries replace resources in your own game index. The converter checks names, resource types and compression. Arbitrary Nexus downloads, additional assets and Windows plugins may be incompatible.

```bash
python3 ios/scripts/prepare_mod.py "$GAME/base" "/path/to/pack.zip" "$HOME/ExamplePack"
```

Choose **Mod manager → Manage packs in Files**. Copy the resulting folder into **DOOM → Mods**, select it in the menu and restart. Keep all generated pack files outside Git.

## Local checks

```bash
mkdir -p ios/build
xcrun clang -fobjc-arc -framework Foundation ios/tests/settings.m -o ios/build/settings-test
ios/build/settings-test
```

These checks cover local settings logic and save operations. Gameplay and GPU behavior require a device.

## Troubleshooting

| Symptom | First check |
| --- | --- |
| Game files missing | Verify the nested folder layout and confirm the copy finished. |
| Couldn’t reserve memory | Quit and reopen the app. Check the signed entitlements if it recurs. |
| Save appears damaged | Preserve the current files. Check the active profile and the date of the latest backup before restoring. |
| Video stops while audio plays | Check `DOOM-recomp.log` in Files for `vkWaitForFences failed: -4`. Relaunch after the device cools and try a lower frame target or resolution. The underlying GPU failure remains under investigation. |

For reports, include the device model, OS version, graphics settings and the relevant redacted log excerpt. Omit private paths, account details, game files and saves.
