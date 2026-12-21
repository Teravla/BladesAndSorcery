# Blades and Sorcery VII

A turn-based multiplayer dungeon game. The project uses **standard Godot 4.5.1 and GDScript** and connects to [Nakama](https://nakama.techops.tf) over HTTPS and WSS.

Expeditions support one to four players. The Nakama Go module reads the XML catalogs in `models/`, validates commands against the authenticated account and runs the V3 engine. Godot submits commands and displays snapshots. Both ends require the `bas7-v3.5` protocol. Use the local Compose stack below until the matching module has been deployed to your target server.

## Play or edit the game

- **Play on Windows x64** by launching [BladesAndSorceryVII.exe](builds/BladesAndSorceryVII.exe) for a local build. For the signed version, extract the ZIP and keep the `.pck` file next to the `.exe`.
- **Open the editor** by double-clicking [Ouvrir Godot.cmd](Ouvrir%20Godot.cmd), then press **F5**. The starting scene is [main.tscn](main.tscn).
- **On another machine**, import [project.godot](project.godot) into standard Godot 4.5.1. This machine's portable editor, Windows export templates and generated executable remain in the local `.tools/` and `builds/` folders, which are ignored by Git.

## First game

A connection is required to join an adventure, even alone. Graphics and audio preferences remain on the device. Master volume defaults to 50%. Saved volume settings are preserved.

When you launch the game from the itch.io app, it signs in automatically and displays your username on the home screen. Select **Enter in the univers** to open the lobby.

If automatic sign-in is unavailable, click **Connexion** (Log in) at the top left or **Enter in the univers**. Create an account with your email address, a password of at least eight characters and a username, or log in to your existing account. The lobby contains the blacksmith, black market, merchant and tavern. The Nakama session remains active until you select **Déconnexion** (Log out) or close the game; the game stores neither passwords nor tokens on disk.

To keep an existing email account, choose **Associer un compte existant** in the itch.io app's launch actions **before** launching with **Play**, and sign in with that email account. Subsequent **Play** launches use the linked account automatically. **Play** creates a separate account immediately if the itch.io identity is not yet linked. Nakama does not merge accounts: if an identity is already linked to another account, the link is refused and neither account's progress is merged. Contact the server administrator before making any account migration. Editor and direct executable launches keep the normal email login.

All three shops sell resources individually or in batches of 5 or 10. At the **Forgeron** (Blacksmith), select a weapon or piece of armor to see its gold cost and how many of the required materials you have. Select **Fabriquer** (Craft) to spend the listed gold and materials, or **Acheter** (Buy) for items that cost only gold. You can own one copy of each piece of equipment. If a purchase is not confirmed, retry the same item and quantity. If you disconnected, check your inventory first.

Select an unlocked hero in any shop. The choice carries over to the next expedition, and selecting a hero in the expedition lobby also updates the shop. Search products, filter them by type or ownership, or sort them by name, type or value above the list. In a shop or the lobby's **Profil**, selecting an equipment slot filters the list to its type. The third column shows the selected hero's combat stats and can be collapsed in shops. In the profile, drag owned equipment onto a compatible slot to preview the stats, then drop it to equip or replace that slot. Hover over equipped items to see their value and effects. Selecting the same product again restores the equipment panel. Use **Équiper** (Equip) or **Retirer** (Unequip) to change only the selected hero’s loadout. Recipe materials and their products link to the corresponding merchant's item page.

All heroes share one inventory. The same item can be equipped by multiple heroes. Each hero has a primary weapon, armor, an outfit and up to three distinct artifacts. The Warrior, Rogue and Alchemist have two artifact slots. Existing shared equipment is copied once to each unlocked hero within their slot limits. Removing an artifact moves the remaining ones up. Your chosen hero uses them in the next expedition. Unequipping an item keeps it in your inventory and restores the hero's starting stats for that slot. Only recipes that require materials count toward dungeon crafting requirements. Each distinct crafted recipe adds one equipment level in its category. Black market artifacts count toward collection requirements. Buy or craft outfits and artifacts at the black market, except for `BattleMonkAttire` at the merchant and `CelestialGarment` at the blacksmith.

Nakama determines prices, validates ownership and applies equipment to the selected hero. Retrying a purchase with the same receipt returns the current profile without charging twice. After a restart, check the inventory before submitting a fresh purchase.

## Cooperative expeditions

1. Choose a dungeon, then select **Rechercher un groupe** (Find a group). You join or open a Nakama room; up to three other players who choose the same dungeon can join you. Only D01 is available at the start; hover over a locked dungeon to see its requirements.
2. During the 20-second selection period, you can choose a hero and toggle **Ready**. The Adventurer is selected initially. A first victory in each distinct dungeon unlocks the next hero in XML order, starting with the Warrior. If you are alone, you are automatically the leader. Choose **Partir seul** to start immediately, or wait for other players. Groups can vote for their leader; a tie is resolved randomly among the tied players. The game starts when the timer expires or every member of the group is ready, regardless of party size.
3. During your turn, click an enemy or use an available ability. The **1**, **2** and **3** keys also target enemies. The active hero has a gold halo; the leader also has a red border and is identified in the tooltip. Monster stuns are displayed over the affected hero, and a temporary death message leaves the player able to watch the rest of the expedition. Click the minimap or press **M** to open the map. Scroll to zoom and drag with the right mouse button to pan. After combat, the leader chooses an adjacent room along a gold path and confirms the move. The group can also vote to extract; a completed tie follows the leader's vote.
4. Open **Inventaire** (Inventory) or press **I** to see the shared treasures and resources, including the rooms where they were found. Leaving selection releases the slot. Leaving combat returns to the lobby and preserves the expedition. Open the tavern and select **Reprendre l’expédition** to rejoin.

Godot and Nakama generate French enemy names using the gender, label, prefixes and suffixes in `models/enemy_names.xml`, validated by `models/schema/enemy_names.xsd`. Bosses retain their dungeon names.

Local adventures and Nakama share the XML definitions in `models/entities/` and `models/items/`. The `localOrder` attribute sets the selection order for local heroes and starting artifacts. The French inventory labels live in `language/fr/items.xml`. Retired artifacts in `models/items/artifact.xml` remain readable in saved adventures and are excluded from new loot and shops.

After 30 seconds without a request, a participant is considered disconnected. If a living teammate remains online, the server skips absent turns and transfers leadership if needed. When everyone leaves, the stored run waits for the next request. The server checks the selection deadline and presence on incoming commands, including Godot’s half-second polls. Each accepted change increments a revision. Stale commands return the latest snapshot.

At the end, each participant receives an equal share of treasure gold, rounded down. Dead heroes receive 70% of their share through the room of death. Each cleared room adds one material from the first enemy type to the shared inventory. Materials are distributed by type among eligible players, with remaining items assigned in rotating order; dead heroes are eligible for materials found through their room of death. Expeditions already underway before this update retain their previous per-player material rewards. Enemy scores are separate from gold. The server commits final state, gold, inventory, kills and unlocks in one PostgreSQL transaction, including disconnected players.

Nakama evaluates `models/dungeons.xml` for every join. D02 requires victory in D01 and 20 personal Slime kills. Flawless expeditions require four surviving heroes and at least one cleared room. Each new expedition generates a connected map with branching paths and loops. Room hints describe danger, enemy density and treasure without revealing exact contents. Rare treasure is reserved for high-danger rooms. Cleared rooms can be revisited without another encounter or reward. The final room unlocks after all other rooms are cleared. Boss rooms have two enemy waves followed by the boss alone; health and abilities carry over, and the room pays out once. Boss types are specified in `models/dungeons.xml` and use the multipliers in `models/tier.xml`. Hell expands as explorers reach new areas and its recurring boss rooms select an existing dungeon boss. Boss encounters already underway retain their original rules. Expeditions already underway without a map retain their original linear progression. Dungeon-specific mechanics and unique boss attacks remain unimplemented.

At the start of each encounter or boss wave, enemy HP and damage scale with the ratio of living heroes to enemies. The factor is `(heroes / enemies)^0.85` when heroes are outnumbered and `(heroes / enemies)^1.8` when they outnumber enemies, clamped to 0.3–1.8. It combines with room difficulty and depth and does not change during that wave.

All participants must use the same game version. Legacy modes and their data are retained for compatibility but are no longer accessible from the main menu.

Damage types have directional affinities defined in `models/damage_types.xml`. The attack's type is compared with the target's current damage type (including its equipped weapon): a strong matchup deals 1.5 times damage, a weak matchup 0.75 times damage, and all other matchups are neutral. Standard is always neutral. The affinity multiplies the target's existing resistance, rounded to the nearest percent before armor and penetration are applied. Special attacks use their own damage type. These rules apply to players, enemies and summons.

| Attack    | Strong against | Weak against |
| --------- | -------------- | ------------ |
| Blunt     | Cut            | Magical      |
| Cut       | Toxic          | Blunt        |
| Elemental | Blunt          | Toxic        |
| Dark      | Magical        | Light        |
| Light     | Dark           | Elemental    |
| Magical   | Elemental      | Dark         |
| Toxic     | Light          | Cut          |

Elemental affinities are defined for future equipment or entities; the current V3 catalog does not use this type.

### Development configuration

The generated executable contains the Nakama client key. Copy `.env.example` to `.env` and set `NAKAMA_SERVER_KEY`, or set that environment variable directly, then run `.\Build.ps1`. The script writes only this key to `network/nakama_client.txt`, which is ignored by Git and included in exports. The client key can be extracted from the distributed game. Keep signing keys and console and database credentials out of this file. The server name is defined in `network/nakama_api.gd`.

Both workflows run on `github-runner-scale-set-blades-and-sorcery` without Docker. Pull requests run `check-pull-request.yml` for Go vet and tests, XML schemas, the itch.io manifest and offline Godot tests. On pushes to `main` or a manual run on `main`, `build-and-deploy.yml` repeats these checks before exporting the Windows client, tagging a GitHub release and publishing to the itch.io `windows-alpha` channel. The live Nakama integration tests run separately in local Compose (see below).

For GitHub Actions, set the `NAKAMA_ENV` repository secret to the client key alone, without `NAKAMA_SERVER_KEY=`. The workflow embeds this key in the executable; the key is public to anyone who can inspect the executable.

### Local Nakama development

For a one-command Windows development launch, start Docker Desktop and set `ITCHIO_API_KEY` in the project root's ignored `.env` file. Run this command in PowerShell from the project directory.

```powershell
.\Build.ps1 -Local
```

The script starts Compose, waits for Nakama, exports `builds/itch-local/BladesAndSorcery.exe` headlessly and opens it with automatic itch.io login. The first login creates a Nakama account on the local instance. The launcher passes the key to the game through its process environment. The game sends it to the local Nakama provider for verification with itch.io. Keep this key private. Close the running local game before rebuilding.

The fast `-Local` path skips the full client test suite. Use `.\Build.ps1 -ItchLocal` to run the suite and export without launching.

On Windows, start Docker Desktop and open **Jouer en local.cmd** to launch the local client with Compose. This launcher selects the local server and preserves any inherited itch.io session. It prefers the export in `builds/itch-local/` when present. Double-clicking an executable or a command file does not create an itch.io session, even if the itch.io app is running. Reload Nakama after server or catalog changes using the command below.

Each developer can run an isolated Nakama 3.41.0 and PostgreSQL instance using Docker Desktop and Docker Compose. From the project root:

```powershell
docker compose up -d --wait --force-recreate nakama
```

Compose runs the official plugin builder to check, test and compile the Go module. The `plugin` service exits with code 0 on success. Nakama then loads `bas7.so` from the shared `modules` volume and reads XML catalogs from the read-only `models` mount. Compose caches Go dependencies and build results in separate volumes. Nakama and its console are available only on this computer at `127.0.0.1:7350` and `127.0.0.1:17351`; PostgreSQL is not exposed on the host. The console's development-only credentials are `admin` / `password`. These defaults and the unencrypted local connection must never be exposed to a network or used in production.

To run the game against this instance, start the Godot editor from a PowerShell terminal with the opt-in variable set:

```powershell
$env:BAS7_NAKAMA_LOCAL = '1'
.\Ouvrir` Godot.cmd
```

Press F5 in the editor and create a local email account; local accounts and data are separate from production. The login screen identifies the unencrypted local connection. The variable is inherited by programs launched from that terminal, including exports: remove it with `Remove-Item Env:\BAS7_NAKAMA_LOCAL` and restart the editor to use the normal HTTPS production server again. Local mode always uses Nakama's `defaultkey`, not the configured production client key. Never use real passwords or production data in the local instance.

If ports are occupied, set `$env:BAS7_NAKAMA_PORT` and `$env:BAS7_NAKAMA_CONSOLE_PORT` before starting Compose; keep `BAS7_NAKAMA_PORT` set when starting Godot. Repeat the command above after Go or XML changes. Recreating Nakama loads the new module and catalogs while PostgreSQL keeps running. To stop the services without deleting the database:

```powershell
docker compose down
```

The named Compose volume persists across restarts. To reset this **local development project only**, first confirm the project and volumes with `docker compose config --volumes`. Then run `docker compose down --volumes` and `docker compose up -d --wait`. This deletes all local accounts and expeditions. Keep production credentials and data out of this project.

### Integration tests

Use a disposable local stack. The multiplayer test creates accounts, completes D01 and can kill and restart the local Nakama service. The itch.io test creates its own temporary Compose project with a simulated profile service on the container loopback. Its host ports are 17350 and 17352. The normal plugin only accepts itch.io profiles over HTTPS.

```powershell
$env:BAS7_NAKAMA_LOCAL = '1'
$env:BAS7_RESTART_TEST = '1'
python tests/nakama_compose.py
python tests/itch_compose.py
godot --headless --path . --script res://tests/nakama_local.gd
godot --headless --path . --script res://tests/nakama.gd
```

### Account providers

Keep the Nakama and plugin builder image tags in `docker-compose.yml` aligned (3.41.0 with nakama-common 1.48.0). Authentication requires the client version in session variables and RPC requests. This compatibility check does not establish trust. The server derives the player ID from the session and denies all direct client storage writes and deletes on this dedicated instance.

For a Windows build that targets Compose, run `.\Build.ps1 -ItchLocal`. This creates **both** `builds/itch-local/BladesAndSorcery.exe` and `builds/itch-local/.itch.toml`. Keep them together. Use `butler validate builds/itch-local` to validate the folder. The local manifest passes `--bas7-local` to each action. Never publish this development folder to a public channel.

The [itch.io app](https://itch.io/docs/itch/integrating/manifest-actions.html) supplies a temporary `ITCHIO_API_KEY` only when it launches an action requesting access. Building locally does not update an installed itch.io game. For a test with no real credentials, set `BAS7_NAKAMA_LOCAL=1` and `BAS7_TEST_ITCH_EXPORT=1` and run `python tests/itch_compose.py` after the local export. This checks that the Windows executable returns to the home screen after signing in using a synthetic session in an isolated stack.

The itch.io launcher manifest requests `profile:me`. Its two actions run `BladesAndSorcery.exe`, as named by the release workflow. The provider sends the bearer token to `https://api.itch.io/profile` and uses the returned stable ID. A real launcher test still requires an itch.io account. Verify a fresh login, linking before first launch, relaunch after token rotation and a refused duplicate link. Never log access tokens.

An explicit protocol mismatch during itch.io authentication is displayed as `BAS7-ITCH-400 · Please update your version`. Other HTTP 400 errors have separate codes. Deploy matching client and server builds when their protocol changes; a successful GitOps update alone does not confirm the server rollout.
The release workflow waits up to 10 minutes for the public Nakama server to accept the client's protocol before creating a release. It probes authentication with an intentionally invalid itch.io token; the expected rejection confirms the version check and provider are both active.

Steam integration exposes `link_steam(ticket)` for a signed-in Nakama account and `authenticate_steam(ticket)` for subsequent logins. The server rejects Steam account creation. Linking preserves the Nakama user ID. Live Steam testing requires a ticket from a Steamworks client and the matching server configuration. No Steamworks key belongs in the client.

## Saves and settings

In the [local Nakama console](http://127.0.0.1:17351), open a user account and inspect **Wallet** for the spendable `gold` balance. The wallet ledger records each credit and debit with its expedition or purchase reference. Godot receives this balance as `profile.wallet`. The profile's `treasureGold` tracks cumulative treasure.

Under **Storage**, filter by the user's ID and collection `bas7_profiles`, key `profile`, for inventory, equipment, unlocks and statistics. The user's `bas7_members/current` points to a server-owned `bas7_runs` snapshot. Purchase receipts use `bas7_receipts` and lobby pointers use `bas7_queues`. Only the server can read or write these objects. Nakama MultiUpdate commits versioned storage changes and wallet entries together.

To review a player's completed games in the Nakama console, filter **Storage** by collection `bas7_history` and user ID. Each key is a run ID that also identifies the full snapshot in `bas7_runs`. The summary records the UTC end time, dungeon, outcome, room, party size, hero, death, kills, gold and resources. The server saves one entry per participant with the final rewards, including zero payouts. Existing completed runs are imported once for surviving accounts using the snapshot's last update time as an estimate of the end time.

On the first startup with legacy V3 tables, the server imports existing accounts' progress and records nonzero opening balances as a single migration entry per user. Earlier transactions cannot be reconstructed. The `bas7_migrations/native_v1` marker prevents a second import. The old SQL tables remain as a snapshot and receive no further writes.

Godot uses `user://`, usually `%APPDATA%\Godot\app_userdata\Blades and Sorcery VII\` on Windows. In the editor, select **Project → Open User Data Folder** to locate it.

- `settings.json` contains local preferences. **Options → Graphismes** (Graphics) offers fullscreen, window resolution including 3440 × 1440, texture filtering (original, sharp or smooth), and impact visual effects. On ultrawide screens, backgrounds, shading and banners fill the width while controls remain centered. Fullscreen uses the desktop resolution. Filtering changes rendering, not the texture files or their resolution. Animations can be disabled separately under **Interface**. Changes are previewed when possible, kept with **Enregistrer** (Save), and discarded when leaving without saving.
- `saves/player/`, `saves/user1/`, `saves/user2/` and `saves/admin/` contain legacy local saves.
- `dungeon_progress/` contains legacy files only.
- **Options → Profil** (Profile) lets you rename the account profile, among other things.

Options contain only Interface and Graphics. The game uses the Nakama username assigned at account creation (the itch.io username for new itch.io accounts). Clients cannot rename the account or set an alternate display name.

## Archives

[Archives/](Archives/) contains the legacy solution and its resources. The `.gdignore` file excludes this folder from Godot imports. Do not distribute the archive's local configuration files with the game.

## Development

| Path                                           | Contents                                                                              |
| ---------------------------------------------- | ------------------------------------------------------------------------------------- |
| `main.tscn`, `main.gd`                         | Navigation, profiles, audio and overlays                                              |
| `ui/`                                          | Godot scenes for menus, character creation, adventures and combat, controls and theme |
| `server/`                                      | Authoritative Go engine, economy, account providers and persistence                   |
| `core/expedition_v3.gd`, `core/combat_v3.gd`   | Reference rules for regression tests                                                  |
| `models/`                                      | XML models for dungeons, characters, enemies, items, effects and settings             |
| `core/dungeons.gd`, `core/dungeon_progress.gd` | Dungeon display requirements and legacy local progress                                |
| `core/store.gd`                                | Versioned local files and statistics                                                  |
| `network/`                                     | Accounts, matchmaking and multiplayer transport; legacy server retained               |
| `core/coop.gd`                                | Cooperative adventure rules                                                           |
| `assets/`                                      | Artwork, audio, icons and fonts                                                       |
| `tests/`                                       | Godot tests, with data isolated in `.godot/`                                          |

For reproducible Monte-Carlo encounter simulations using the server engine and XML models, see [tests/balance/README.md](tests/balance/README.md).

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

The [Windows Desktop](export_presets.cfg) preset includes XML models and translations, the Nakama client key and licenses. It excludes archives, tools, tests and build outputs.

## Credits

Created by Valentin Menon and Yann Renvoisé. See [LICENCE](LICENCE). Engine: [Godot](https://godotengine.org/license/). [Cinzel](assets/fonts/Cinzel-LICENSE.txt) and [Lato](assets/fonts/Lato-LICENSE.txt) fonts are licensed under SIL Open Font License 1.1.
