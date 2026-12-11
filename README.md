# Last Light: Zombie Courtyard (Roblox Survival Wave Defense)

A complete, server-authoritative **30-Wave Campaign (6 Apocalypse Stages) + Endless Overdrive Zombie Survival & Fortress Evolution** game built natively in Roblox Studio Luau — featuring **6 multi-phase campaign bosses** (through **Wave 30: The Singularity Emperor**), **16 distinct 3D weapons** (8 Armory/Town + 8 Mythicals), **18 realistic 3D Weapon Skins** with a **live 3D rotating Skin Showcase**, **12 Realistic Military UI Themes** restyling **100% of all 7 ScreenGuis**, **Stat-Trak™ live HUD weapon telemetry**, **6 physical Compound Perk Machines**, **9 glowing Field Power-Up drops**, **48 Roguelike 3-Choice Upgrades**, **22 persistent Tactical Contracts**, a **5-level physically evolving military fortress**, a wave-locked **1,100 × 1,100 post-apocalyptic outer town**, an **Underground Wave 10 Black Market**, and **9 dynamic World Events**.

**Latest Verified Roblox Cloud Version:** **Version 85** (`placeId: 85693706531366`, 100% synced & live-playtested with 0 console errors)

---

## Core Gameplay Systems

### 1. 30-Wave Apocalypse Campaign (6 Stages) + Endless Overdrive (Wave 31+)
- **Stage 1 — The Outbreak (Waves 1–5):** Walkers, Runners, Armored Enforcers (`Strong`), Heavy Brutes, Elites, and **Wave 5 Boss: The Butcher** (Cleaver Leap Slam). Clearing Wave 5 unlocks the **Outer Town**!
- **Stage 2 — The Spread (Waves 6–10):** Volatile Bloaters (`Explosive`) and **Wave 10 Boss: The Abomination** (Triple Acid Barrage + Bio-Burst Nova). Clearing Wave 10 unlocks the **Underground Black Market Bunker**!
- **Stage 3 — The Collapse (Waves 11–15):** Corrosive Spitters (`Toxic`), Bone-Plate Chargers (`Mutant`), and **Wave 15 Boss: The Warlord** (Tactical Energy Shield + Commander's Rally).
- **Stage 4 — The Apocalypse (Waves 16–20):** Full combined hordes culminating in **Wave 20 Boss: The Apocalypse Titan** (Cataclysmic Shockwave Slam, Void Beam Sweep, and 50% Sovereign Overdrive).
- **Stage 5 — Extinction Protocol (Waves 21–25):** Introduces **Cryo Frost Stalkers** (`FrostStalker`), **Void Phase Wraiths** (`VoidWraith` with phase blink teleportation!), Wave 23 Warlord Mini-Boss, and **Wave 25 Mega-Boss: The Omega Overlord** (6-prong void halo, twin plasma blades, 26-stud Singularity Nova, Void Rift Summons & Phase 2 Overdrive)!
- **Stage 6 — Singularity Ascension (Waves 26–30):** Introduces **Pyro Juggernauts** (`PyroJuggernaut` basalt + magma vents + flame shockwaves), **Aether Sentinels** (`AetherSentinel` cobalt + cyan halo + shield pulse), Wave 28 Titan siege, and **Wave 30 Ultimate Boss: The Singularity Emperor** (`Boss_SingularityEmperor`, gilded obsidian colossus, 8 imperial wings, twin solar-void glaives, 28-stud Singularity Collapse nova, Imperial Guard Rift summon & 50% Ascended Overdrive)!
- **Endless Overdrive (Wave 31+):** Infinite scaling waves with rotating bosses every 3 waves and Singularity Emperor milestones every 5 waves.

### 2. 16 Weapons, 18 Realistic 3D Weapon Skins & 12 Military UI Themes (`CosmeticService`)
- **8 Standard & Town Firearms (Slots `[1]`–`[8]`):** `M9 Tactical`, `MP5 Striker`, `M870 Breacher`, `AK-X Vanguard`, `M110 Tactical DMR` (Town Scavenge), `Viper-45 Tactical PDW` (`KrissVector`, `$540`), **`SPAS-12 Havoc` (`AutoShotgun`, `$720`, 8×17 pellets, heatshield & folding stock)**, and **`M249 SAW Bastion` (`HeavyLMG`, `$960`, 95-round box mag, carry handle & bipod)**.
- **8 Black Market Mythical Weapons (Slot `[9]` Cycle):** `Void Reaper`, `Hellfire Minigun`, `Thunderstrike`, `Shadow Executioner`, `Apocalypse Launcher`, `Hyperion X-9 Railcannon`, **`Cryo-X Frostbite Cannon` (`CryoCannon`, `135 BC`, freezing beam + Glacial Ice Shatter + 60% shred)**, and **`Solaris Plasma Lance` (`SolarisLance`, `155 BC`, solar burn + ChainThermal + HE + 75% shred)**.
- **18 Physical 3D Weapon Skins + Live 3D Rotating Showcase:** Physically reskins equipped 3D weapon parts, materials (`SmoothPlastic`, `Fabric`, `Metal`, `DiamondPlate`, `CorrodedMetal`, `Basalt`, `Marble`, `Glass`), and neon optics across the live 3D gun, Hotbar, Armory, Black Market, and Loadout. Browse all 18 skins & 12 UI themes in `[I]` -> **`SKINS & UI THEMES (30)`** with filter pills (`ALL` / `3D GUN SKINS` / `MILITARY UI THEMES`) and a live **rotating 3D gun turntable preview**!
- **12 Realistic Military UI Themes (100% UI Coverage):** *Tactical Charcoal*, *Night Ops NVG Phosphor*, *Quarantine Hazard Amber*, *Naval Spec-Ops Cobalt*, *Crimson Extinction HUD*, *Sandstorm Armored Plate*, *Cryo Recon Visor*, *Stealth Ops Matte Black*, *NATO Field Command Olive*, *Omega Sovereign HUD*, *USS Naval CIC Combat*, and *CBRN Quarantine HUD* — live-restyles **all 7 ScreenGuis** (`WaveDefenseHUD`, `ArmoryShopGui`, `DefenseUpgradeGui`, `InventoryLoadoutUI`, `UpgradeChoiceUI`, `MilestoneAndEventUI`, and `TacticalRadarGui`) with brushed-metal gradients, hardware top trim bars, corner L-brackets, pulsing `TelemetryLED` dots, and a **Stat-Trak™ active 3D Skin & live kill counter** on the bottom-right weapon card!

### 3. 6 Compound Perk Stations & 9 Field Power-Up Drops (`PowerupService`)
- **6 Physical Glowing Compound Perk Machines** (`Workspace.PerkStations`) around the Power Core:
  - **Vitality Core (`$450`):** `+60 Max HP` + instant heal.
  - **Speed Loader (`$380`):** `-35% Reload Time`.
  - **Overcharge Tap (`$520`):** `+22% Fire Rate` & `+15% Bullet Damage`.
  - **Deadshot Optics (`$420`):** `+18% Body Crit Chance` & `+25% Headshot Multiplier`.
  - **Aegis Nano-Plate (`$480`):** `+50 Max Armor Shield` + `-15% Incoming Damage`.
  - **Marathon Exo-Servos (`$400`):** `+22% Movement & Sprint Speed`.
- **9 CoD-Style Rotating Field Power-Up Drops** (tracked on `TacticalRadar` with live HUD countdown pills):
  - `INSTA-KILL` (10s), `2X COINS` (20s), `MAX AMMO`, `OVERDRIVE` (+45% ROF + bottomless mag, 12s), `NANITE REPAIR` (+350 Core HP), `TEAM AEGIS` (+50 Armor + 45% DR, 12s), **`TACTICAL NUKE`** (vaporizes non-bosses + 1,200 Boss DMG + `+$400` team Coins), **`BC JACKPOT`** (`+12 BC` team-wide), and **`CRYO FREEZE`** (`-55%` speed deep freeze across all infected for 10s).

### 4. Evolving 5-Level Base, 48 Roguelike Upgrades, 9 World Events & 22 Contracts
- **5-Level Physical Building Evolution (`BaseEvolutionService`):** *Safehouse* -> *Reinforced Outpost* -> *Military Base* -> *Survival Facility* -> *Apocalypse Fortress*.
- **Dynamic 5-Wave Base Expansion & Tactical Defenses:** Main Power Core (Lv.1–5), 7-tier Circular Barricade (with Lv.7 Orbital Plasma Laser Grid), 4 Cardinal Entrances & Gateway Lasers, and 4 Corner Sentry Turrets (Lv.1–5).
- **48-Card Roguelike 3-Choice Draft (`UpgradeChoiceService`):** Every 2 cleared waves, pick 1 of 3 stacking cards across Player, Weapon, Base & Special Ability trees — including *CryoRounds*, *VampiricLeech*, *KineticRicochet*, *ChainThermal*, *ArmorSiphon*, *ExecutionerEdge*, *FrostShatter*, *OmegaAscension*, *CryoNova*, *JuggernautPlate* (passive Armor regen), *OverchargeMags*, and *ValkyrieProtocol* (cheat-death golden shockwave once per wave!).
- **9 Dynamic World Events (`WorldEventService`):** *Supply Airdrop*, *Blood Moon*, *Power Failure*, *Military Convoy*, *Mutant Outbreak*, *Emergency Resupply*, *Mysterious Merchant*, **`Allied Orbital Barrage`** (14s sky plasma bombardment), and **`Fortress Grid Overclock`** (25s surge granting Turrets `+65% ROF / +35% DMG`, Guns `+25% ROF`, and `+150 Core HP`)!
- **10 Campaign Milestones (Waves 3, 5, 7, 10, 12, 15, 18, 20, 25, 30)** + **22 Persistent Tactical Contracts (`AchievementService`)**.

---

## Controls & Hotkeys

| Key | Action |
|---|---|
| `WASD` + `Left Shift` | Move & Sprint (scales with Perks, Roguelike buffs & Phantom Boots) |
| `Left Click` / `R` | Fire weapon / Reload |
| `1` – `8` | Equip Standard/Town Weapons (`M9`, `MP5`, `M870`, `AK-X`, `M110 DMR`, `Viper-45`, `SPAS-12`, `M249 SAW`) |
| `9` | Equip / Cycle owned **Mythical Weapons** (all 8 Black Market guns) |
| `B` | Open Tactical Supply Shop |
| `I` | Open Loadout: **Arsenal (16)**, **Tactical Contracts (22)** & **Skins & UI Themes (30)** w/ Live 3D Showcase |
| `M` | Toggle Top-Right Tactical Minimap Radar |
| `E` | Interact (Perk Machines, Defense Terminals, Loot Crates, Bunker Hatch, Generator, Resupply) |
| `Q` / `V` / `F` | Black Market Equipment (`Emergency Injector` / `Tactical Scanner` / `Guardian Shield`) |
| `1` / `2` / `3` *(during draft)* | Quick-pick Roguelike Upgrade Card |
| `Esc` | Close active menu modal |

---

## Project Structure (32 Luau Scripts, 39 Remotes)

```text
RobloxWaveDefense/
├── build_place.py              # Compiles all 32 .luau scripts + 39 Remotes + OuterWorld + Bunker -> ZombieWaveDefense.rbxlx
├── verify_project.py           # 92-check static & XML verifier (Luau syntax, remotes, catalog parity, regressions & XML)
├── simulate_balance.py         # Wave 1-35 Solo/Duo/Squad Monte Carlo economy, Black Coin & Boss TTK simulator
├── STUDIO_SYNC_MANIFEST.json   # Mapping of local scripts -> Roblox Studio Cloud Explorer paths (Cloud v85)
├── ZombieWaveDefense.rbxlx     # Generated ready-to-open Roblox Studio XML place file (~1.81 MB)
└── src/
    ├── shared/                 # ReplicatedStorage/Shared (2 ModuleScripts)
    ├── server/                 # ServerScriptService (16 ModuleScripts + GameManager Script)
    └── client/                 # StarterPlayerScripts (12 LocalScripts) + WeaponAudio -> ReplicatedStorage/Shared
```

---

## Build & Verify Commands (Windows PowerShell)

```powershell
# Rebuild ZombieWaveDefense.rbxlx from all 32 scripts in src/
python RobloxWaveDefense\build_place.py

# Run the full 92-check automated verification suite (scripts + .rbxlx XML parity)
python RobloxWaveDefense\verify_project.py

# Run Wave 1-35 Solo / Duo / Squad Monte Carlo balance & Boss TTK simulator
python RobloxWaveDefense\simulate_balance.py

# Run script-only verification without rebuilding .rbxlx
python RobloxWaveDefense\verify_project.py --src-only
```
