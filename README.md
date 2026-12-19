# Blades and Sorcery VII

A turn-based multiplayer dungeon game. The project uses **standard Godot 4.5.1 and GDScript** and connects to [Nakama](https://nakama.techops.tf) over HTTPS and WSS.

The main game uses the XML catalogs in `models/` and an engine running on the host client. Nakama handles accounts and relayed rooms; no game engine is deployed on Nakama.

Expeditions bring together one to four players connected to Nakama. The Adventurer is unlocked from the start; unlock rules for the other heroes are pending. The host runs combat and voting; no Nakama module is required. Players present at the end calculate their share and save it to their Nakama profile. This implementation does not protect against cheating or persist expedition state.

## Play or edit the game

- **Play on Windows x64** by launching [BladesAndSorceryVII.exe](builds/BladesAndSorceryVII.exe) for a local build. For the signed version, extract the ZIP and keep the `.pck` file next to the `.exe`.
- **Open the editor** by double-clicking [Ouvrir Godot.cmd](Ouvrir%20Godot.cmd), then press **F5**. The starting scene is [main.tscn](main.tscn).
- **On another machine**, import [project.godot](project.godot) into standard Godot 4.5.1. This machine's portable editor, Windows export templates and generated executable remain in the local `.tools/` and `builds/` folders, which are ignored by Git.

## First game

A connection is required to join an adventure, even alone; graphics and audio preferences remain on the device.

When launched from the itch.io app, the game signs in automatically and opens the lobby if the server's itch.io provider is deployed. Otherwise, click **Connexion** (Log in) at the top left or **Enter in the univers**. Create an account with your email address, a password of at least eight characters and a username, or log in to your existing account. The lobby contains the blacksmith, black market, merchant and tavern. The Nakama session remains active until you select **Déconnexion** (Log out) or close the game; the game stores neither passwords nor tokens on disk.

To keep an existing email account, choose **Associer un compte existant** in the itch.io app's launch actions **before** launching with **Play**, and sign in with that email account. Subsequent **Play** launches use the linked account automatically. **Play** creates a separate account immediately if the itch.io identity is not yet linked. Nakama does not merge accounts: if an identity is already linked to another account, the link is refused and neither account's progress is merged. Contact the server administrator before making any account migration. Editor and direct executable launches keep the normal email login.

All three shops sell resources. At the **Forgeron** (Blacksmith), select a weapon or piece of armor to see its gold cost and how many of the required materials you have. Select **Fabriquer** (Craft) to spend the listed gold and materials, or **Acheter** (Buy) for items that cost only gold. You can own one copy of each piece of equipment. If a purchase is not confirmed, retry the same item. If you disconnected, check your inventory first.

Open **Mon équipement** (My equipment) at the blacksmith and select **Équiper** (Equip) or **Retirer** (Unequip). Each profile can equip one primary weapon and one piece of armor. Your chosen hero uses them in the next expedition. Unequipping an item keeps it in your inventory and restores the hero's starting stats for that slot. Only recipes that require materials count toward dungeon crafting requirements. Apparel, artifacts, consumables and upgrades are still unavailable.

Your Nakama profile stores your inventory and equipment choices. Each client checks ownership and sends the IDs of equipped items to the group. The host checks that each item fits its slot and calculates its effects using the local catalog. The host cannot verify another player's private inventory. Everyone in the group should use the same game version.

## Cooperative expeditions

1. Choose a dungeon, then select **Rechercher un groupe** (Find a group). You join or open a Nakama room; up to three other players who choose the same dungeon can join you. Only D01 is available at the start; hover over a locked dungeon to see its requirements.
2. For 20 seconds, the shared screen displays players, their heroes and their **Ready** status. The Adventurer is selected initially; other heroes remain locked until their requirements are defined. You can confirm or cancel **Ready** and vote for the leader. The game starts when the timer expires, even if you are alone, or earlier if four players are ready.
3. During your turn, click an enemy or use an available ability. The **1**, **2** and **3** keys also target enemies. After a room, the leader can move on to the next one. The group can also vote to extract.
4. Open **Inventaire** (Inventory) or press **I** to see accumulated treasures, their rooms and values. Resources are not displayed in this inventory. Leaving preparation or the expedition returns you to the tavern without logging out; going back from the tavern opens the lobby.

At the end of an expedition, treasures are converted to gold and shared equally among participants. A dead hero receives 70% of their share of treasures from rooms reached before their death; fractions are rounded down. Each client present records its own share once in the Nakama wallet. A player absent at the end does not automatically receive their reward; retry if saving fails. Enemy scores are not currency. The Adventurer portrait temporarily uses the Warrior's image.

Requirements are defined in `models/dungeons.xml` and checked individually before searching. This check is local and cannot prevent a modified client from joining a locked queue. English names and descriptions are in `language/en/dungeons/`; common requirement text is in `language/en/dungeon_conditions.xml`. In labels, `{minimum}` and `{target}` use the requirement's values. Personal kills and victories are recorded locally for each account; D02 requires a victory in D01 and 20 Slimes killed. Expeditions completed or extracted with all four heroes alive are also counted. This progress remains on the device: it is not synchronized by Nakama and cannot be recovered on another device.

The number of rooms and enemies come from the catalog. Bosses and dungeon-specific mechanics are not yet implemented: victory is currently awarded after the last normal room. Other hub features, equipment upgrades and reward distribution to absent players remain to be developed, so their unlock requirements remain unmet. Resuming an expedition after a disconnection is not guaranteed.

All participants must use the same game version. Legacy modes and their data are retained for compatibility but are no longer accessible from the main menu.

### Development configuration

The generated executable contains the Nakama client key. Copy `.env.example` to `.env` and set `NAKAMA_SERVER_KEY`, or set that environment variable directly, then run `.\Build.ps1`. The script writes only this key to `network/nakama_client.txt`, which is ignored by Git and included in exports. The client key can be extracted from the distributed game. Keep signing keys and console and database credentials out of this file. The server name is defined in `network/nakama_api.gd`.

For GitHub Actions, set the `NAKAMA_ENV` repository secret to the client key alone, without `NAKAMA_SERVER_KEY=`. The workflow embeds this key in the executable; the key is public to anyone who can inspect the executable.

### Local Nakama development

Each developer can run an isolated Nakama 3.41.0 and PostgreSQL instance using Docker Desktop and Docker Compose. From the project root:

```powershell
docker compose up --build -d --wait
```

The image compiles and tests the itch.io provider. Nakama and its console are available only on this computer at `127.0.0.1:7350` and `127.0.0.1:7351`; PostgreSQL is not exposed on the host. The console's development-only credentials are `admin` / `password`. These defaults and the unencrypted local connection must never be exposed to a network or used in production.

To run the game against this instance, start the Godot editor from a PowerShell terminal with the opt-in variable set:

```powershell
$env:BAS7_NAKAMA_LOCAL = '1'
.\Ouvrir` Godot.cmd
```

Press F5 in the editor and create a local email account; local accounts and data are separate from production. The login screen identifies the unencrypted local connection. The variable is inherited by programs launched from that terminal, including exports: remove it with `Remove-Item Env:\BAS7_NAKAMA_LOCAL` and restart the editor to use the normal HTTPS production server again. Local mode always uses Nakama's `defaultkey`, not the configured production client key. Never use real passwords or production data in the local instance.

If ports are occupied, set `$env:BAS7_NAKAMA_PORT` and `$env:BAS7_NAKAMA_CONSOLE_PORT` before starting Compose; keep `BAS7_NAKAMA_PORT` set when starting Godot. Rebuild with the same `up --build` command after changing the Go module; a running Go plugin does not reload automatically. To stop the services without deleting the database:

```powershell
docker compose down
```

The named Docker volume persists across restarts. It contains only the accounts created in this local instance. To run the optional integration test against it, set `BAS7_NAKAMA_LOCAL=1` as above and run `godot --headless --path . --script res://tests/nakama_local.gd`. The test creates and deletes a test account. The regular test suite does not require this server.

### Deploying itch.io authentication on Nakama

The itch.io integration requires the Go provider in `server/itchio/` on the **Nakama server**; deploying the game alone does not install it. The included module targets Nakama **3.41.0** and `nakama-common` **1.48.0**. Check the actual server version and hosting capabilities first. Older versions do not support this provider API; for a different version at or above 3.41, use the matching [Nakama Common version](https://heroiclabs.com/docs/nakama/server-framework/go-runtime/) and rebuild with the exact matching Nakama plugin-builder image. Upgrading Nakama can require database migrations: back up the database and test the upgrade and rollback separately before production.

1. Copy only `server/itchio/` to a trusted build machine. Do not copy game `.env` files, API keys, or database credentials into the module or container image.
2. On Linux with Docker, in that directory, build and test using the image matching the server. For Nakama 3.41.0:

   ```sh
   docker run --rm -v "$(pwd):/work" -w /work \
     --entrypoint sh registry.heroiclabs.com/heroiclabs/nakama-pluginbuilder:3.41.0 \
     -c 'go mod download && go test ./... && go build --trimpath --buildmode=plugin -o itchio.so .'
   ```

3. Install `itchio.so` into the server's configured Nakama runtime module directory (normally `/nakama/data/modules`), preserving existing modules and configuration. Ensure every Nakama node loads the same module. Restart or roll out according to the hosting setup and check startup logs for successful loading. Go plugins must match the Nakama build and dependencies; see [Nakama Go runtime](https://heroiclabs.com/docs/nakama/server-framework/go-runtime/).
4. Ensure the server can reach `https://api.itch.io/profile` over HTTPS and the game reaches Nakama over HTTPS/WSS. Do not log request bodies, authorization headers, or tokens in Nakama, proxies, or diagnostics. The provider verifies the token with itch.io and uses its stable user ID; it does not verify game ownership.
5. Test on a staging server with a real itch.io launcher: new account, repeat launch, invalid/expired token, email login, and association of an existing email account before its first **Play** launch. Test an identity already associated with another account to confirm it is refused. No real credentials are needed in the module.

The GitHub workflow copies `.itch.toml` to the root of the itch.io build next to `BladesAndSorcery.exe`; the standalone executable and editor still support email login. The manifest requests `profile:me` and provides the separate account-linking action. Until the provider is deployed, automatic itch.io login fails and the player can use email login instead. Steam authentication and account migration are not implemented. Dungeon progress described below remains local even when the Nakama account is linked.

## Saves and settings

Legacy saves remain on disk or in the account. The balance and previously credited rewards are stored in the Nakama profile; expeditions themselves are not persisted. Dungeon crafting requirements use your Nakama inventory. Other progress counters, including gold earned from treasures, are stored locally.

Godot uses `user://`, usually `%APPDATA%\Godot\app_userdata\Blades and Sorcery VII\` on Windows. In the editor, select **Project → Open User Data Folder** to locate it.

- `settings.json` contains local preferences. **Options → Graphismes** (Graphics) offers fullscreen, window resolution including 3440 × 1440, texture filtering (original, sharp or smooth), and impact visual effects. On ultrawide screens, backgrounds, shading and banners fill the width while controls remain centered. Fullscreen uses the desktop resolution. Filtering changes rendering, not the texture files or their resolution. Animations can be disabled separately under **Interface**. Changes are previewed when possible, kept with **Enregistrer** (Save), and discarded when leaving without saving.
- `saves/player/`, `saves/user1/`, `saves/user2/` and `saves/admin/` contain legacy local saves.
- `dungeon_progress/` contains one dungeon progress file per account. Back up this folder to preserve that progress.
- **Options → Profil** (Profile) lets you rename the account profile, among other things.

Legacy creative settings do not affect multiplayer games.

## Archives

[Archives/](Archives/) contains the legacy solution and its resources. The `.gdignore` file excludes this folder from Godot imports. Do not distribute the archive's local configuration files with the game.

## Development

| Path | Contents |
| ---- | -------- |
| `main.tscn`, `main.gd` | Navigation, profiles, audio and overlays |
| `ui/` | Godot scenes for menus, character creation, adventures and combat, controls and theme |
| `core/expedition_v3.gd`, `core/combat_v3.gd` | Client-side expedition and combat rules |
| `models/` | XML models for dungeons, characters, enemies, items, effects and settings |
| `core/dungeons.gd`, `core/dungeon_progress.gd` | Dungeon requirements and local progress |
| `core/store.gd` | Versioned local files and statistics |
| `network/` | Accounts, matchmaking and multiplayer transport; legacy server retained |
| `legacy_models/`, `core/coop.gd` | Legacy mode data and rules |
| `assets/` | Artwork, audio, icons and fonts |
| `tests/` | Godot tests, with data isolated in `.godot/` |

### Windows signing

Use PowerShell with the Windows x64 SDK installed. The **Windows Distribution** preset exports resources to a separate file, following the [Godot 4.5 recommendations](https://docs.godotengine.org/en/4.5/tutorials/export/exporting_for_windows.html). The script then signs the executable with [SignTool](https://learn.microsoft.com/fr-fr/windows/win32/seccrypto/signtool), using SHA-256 and RFC 3161 timestamping. The Authenticode signature covers only the executable. To verify the entire download, compare the archive's SHA-256 hash with the one displayed during the build.

**Local test** — `.\Verifier.ps1 -TestSign` produces `builds/BladesAndSorceryVII-test-autosigne.zip`. The script creates a temporary certificate in the personal certificate store and removes it and its key after the test. It does not modify trusted roots. This archive is not suitable for distribution under [Smart App Control](https://learn.microsoft.com/en-us/windows/apps/develop/smart-app-control/code-signing-for-smart-app-control).

**Release** — Use a code-signing certificate from a recognized provider, with access to the private key from the Windows personal certificate store. Do not place private keys in the project. To find the public thumbprint and run the build in the same terminal, use the following commands, replacing the value in angle brackets.

```powershell
Get-ChildItem Cert:\CurrentUser\My,Cert:\LocalMachine\My -CodeSigningCert |
    Format-Table Subject, Thumbprint, NotAfter, HasPrivateKey
$env:BAS7_SIGN_THUMBPRINT = '<certificate thumbprint>'
.\Verifier.ps1 -Sign
```

The script checks the certificate, signer, timestamp and Windows trust before producing `builds/BladesAndSorceryVII-Windows.zip`. If it fails, a previous archive may remain on disk. Publish only the result of a successful command. You can also supply the thumbprint with `-Thumbprint`. While the environment variable is set, `-Export` enables signing. Without a thumbprint, `-Export` alone retains the unsigned local single-file export.

### Validate and export

The models in `models/` are associated with XSD 1.1 schemas in `models/schema/`. To check the documents, assertions and conditional type assignments, install the Python `xmlschema` package and run:

```sh
python3 -m pip install 'xmlschema>=3,<5'
python3 -m unittest discover -s tests -p test_model_schemas.py
```

An XSD 1.0-only validator such as `xmllint` does not check these rules. Godot loads XML without XSD validation at runtime; this check is intended for development.

The `UnlockConditions` for heroes and traits describe structured rules for future integration: `All` requires all its conditions and `Any` at least one; multiple conditions directly under `UnlockConditions` are also cumulative. Each `Condition` compares a counter against its positive integer `minimum` threshold: `completedDungeons` counts completed dungeons and `enemyKills` counts enemies of the type specified by `enemy`. The absence of a condition does not itself define an unlock rule. Godot does not yet evaluate this data: integration will need to record the necessary counters and determine how to reconcile them with current progress.

From the project root in PowerShell, run `.\Build.ps1` to validate the models against XSD 1.1 and check language XML syntax before importing resources and running the test suites. Use `.\Build.ps1 -Help` to display the options. Python and the `xmlschema` package must be installed before running it; `-Python <path>` selects the interpreter. Any XML error stops the script before Godot runs. Add `-Export` to rebuild the Windows executable with the game's emblem as its icon. The script accepts `-Godot <path>` to select another standard Godot binary. Without this option, it uses a local installation or one in `PATH`; otherwise, it downloads Godot 4.5.1 to `tools/` on Windows or Linux x86-64. Export requires templates matching the editor version, installed separately.

Automatic validation applies to `Build.ps1`: exporting directly from the editor or with `godot --export-release` does not run it. In that case, run the XML checks below before exporting.

The script also starts the legacy test server on the local interface for compatibility tests. This is not a Nakama instance. Test accounts are created in an isolated folder under `.godot/`, never in the production server's database.

The same operations are available from a terminal with Godot in the PATH.

```sh
python3 -m unittest discover -s tests -p test_model_schemas.py -k test_all_models_validate -k test_language_xml_well_formed
godot --headless --path . --import
godot --headless --path . --script res://tests/items.gd
godot --headless --path . --script res://tests/combat.gd
godot --headless --path . --script res://tests/store.gd
godot --headless --path . --script res://tests/inventory.gd
godot --headless --path . --script res://tests/game.gd
godot --headless --path . --script res://tests/multiplayer_only.gd
godot --headless --path . --script res://tests/dungeons.gd
godot --headless --path . --script res://tests/expedition_v3.gd
godot --headless --path . --script res://tests/nakama_v3_relay.gd
godot --headless --path . --script res://tests/nakama_storage_format.gd
godot --headless --path . --script res://tests/itch_auth.gd
godot --headless --path . --script res://tests/coop.gd
godot --headless --path . --script res://tests/accounts.gd
godot --headless --path . --script res://tests/server_rules.gd
mkdir -p builds
godot --headless --path . --export-release "Windows Desktop"
```

The [Windows Desktop](export_presets.cfg) preset includes JSON files, the Nakama client key and licenses. It excludes archives, tools, tests and build outputs.

## Credits

Created by Valentin Menon and Yann Renvoisé. See [LICENCE](LICENCE). Engine: [Godot](https://godotengine.org/license/). [Cinzel](assets/fonts/Cinzel-LICENSE.txt) and [Lato](assets/fonts/Lato-LICENSE.txt) fonts are licensed under SIL Open Font License 1.1.
