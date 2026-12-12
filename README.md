# Last Light: Zombie Courtyard (Roblox Survival Wave Defense)

A complete, server-authoritative **35-Wave Campaign (7 Apocalypse Stages) + Endless Overdrive Zombie Survival & Fortress Evolution** game built natively in Roblox Studio Luau — featuring a **Vibrant Chunky Cartoon-Glossy Roblox UI Overhaul** (2-column Checkered Left Action Dock with 7 3D icons, glossy emerald currency pills & `Upgrade` button, bold `FredokaOne` pure-black outlined typography, chunky neon-green/red overhead `[Level X] [Rank Y]` & `(Lvl. X)` HP bars, **20-Archetype 3D Zombie Codex Bestiary**, **Playtime Gifts & Milestones Rewards Hub**, **3D Boss Entrance Splash**, and **24 switchable Arcade & Military UI Themes** via `TacticalUIKit` + `IconArtFactory` — 100% native Roblox UI/3D parts with ZERO AI images), **7 multi-phase campaign bosses** (through **Wave 35: The Abyssal Sovereign**), **20 distinct 3D weapons**, **30 3D Weapon Skins**, **8 Compound Perk Machines**, **9 Field Power-Up drops**, **60 Roguelike 3-Choice Upgrades**, **Lv.6 Aegis Phalanx CIWS Turrets**, **12 Campaign Milestones (Waves 3–40)**, **6 timed Playtime Gift Chests**, **32 persistent Tactical Contracts**, a **5-level physically evolving military fortress**, a wave-locked **1,100 × 1,100 post-apocalyptic outer town**, an **Underground Wave 10 Black Market**, and **9 dynamic World Events**.

**Latest Verified Roblox Cloud Version:** **Version 95** (`placeId: 85693706531366`, 100% synced & live-playtested with 0 console errors)

---

## Core Gameplay Systems

### 1. 35-Wave Apocalypse Campaign (7 Stages) + Endless Overdrive (Wave 36+)
- **Stage 1 — The Outbreak (Waves 1–5):** Walkers, Runners, Armored Enforcers (`Strong`), Heavy Brutes, Elites, and **Wave 5 Boss: The Butcher** (Cleaver Leap Slam). Clearing Wave 5 unlocks the **Outer Town**!
- **Stage 2 — The Spread (Waves 6–10):** Volatile Bloaters (`Explosive`) and **Wave 10 Boss: The Abomination** (Triple Acid Barrage + Bio-Burst Nova). Clearing Wave 10 unlocks the **Underground Black Market Bunker**!
- **Stage 3 — The Collapse (Waves 11–15):** Corrosive Spitters (`Toxic`), Bone-Plate Chargers (`Mutant`), and **Wave 15 Boss: The Warlord** (Tactical Energy Shield + Commander's Rally).
- **Stage 4 — The Apocalypse (Waves 16–20):** Full combined hordes culminating in **Wave 20 Boss: The Apocalypse Titan** (Cataclysmic Shockwave Slam, Void Beam Sweep, and 50% Sovereign Overdrive).
- **Stage 5 — Extinction Protocol (Waves 21–25):** Introduces **Cryo Frost Stalkers** (`FrostStalker`), **Void Phase Wraiths** (`VoidWraith` with phase blink teleportation), Wave 23 Warlord Mini-Boss, and **Wave 25 Mega-Boss: The Omega Overlord**.
- **Stage 6 — Singularity Endgame (Waves 26–30):** Introduces **Pyro Juggernauts** (`PyroJuggernaut`), **Aether Sentinels** (`AetherSentinel`), Wave 28 Titan siege, and **Wave 30 Boss: The Singularity Emperor**.
- **Stage 7 — Omega Horizon (Waves 31–35):** Scorched eclipse campaign (Ashfall Siege, Ironclad Vanguard, Wave 33 Omega Echo, Horizon Collapse) culminating in **Wave 35 Boss: The Abyssal Sovereign** (`Boss_AbyssalSovereign`, forged obsidian-steel siege colossus with shoulder artillery pods, 30-stud Tectonic Collapse slam, Armored Vanguard Rift summons & 50% Ironclad Overdrive)!
- **Endless Overdrive (Wave 36+):** Infinite scaling waves with rotating bosses every 3 waves and Abyssal Sovereign milestones every 5 waves (incl. **Wave 40 Ironclad Legend Milestone**).

### 2. Vibrant Chunky Cartoon UI, 20 Weapons, 30 3D Skins & 24 UI Themes
- **Left-Side 2-Column Checkered Icon Dock (`LeftActionDock`):** 7 bold black-outlined checkered square tiles with real 3D `ViewportFrame` icons (`Guns`, `Store`, `Gears`, `Tasks`, `Zombies`, `Rewards`, `Inventory`), live claimable notification badges, and bouncy spring hover/click animations + SFX.
- **Overhead Bold Nameplates & Vivid Green/Red HP Bars:** Players display `DisplayName [Level X] [Rank Y]` and zombies display `Walker (Lvl. 1)` / `Boss [BOSS Lv.X]` directly above chunky neon-green (`#1CE82B`) over vivid red (`#E82222`) health bars framed in thick pure black.
- **20-Archetype 3D Zombie Codex (`ZombiesIndexUI`, `[Z]`):** Interactive bestiary with 3D zombie portrait heads, debut waves, stats, live kill counts, and 1-click Discovery Coin + Black Coin payouts.
- **Playtime Gifts & Milestones Hub (`RewardsHubUI`, `[J]`):** 6 live countdown Survival Gift Chests (1m–25m) plus all 12 Wave Milestones (Waves 3–40).
- **10 Standard & Town Firearms (Slots `[1]`–`[9]` & `[-]`):** `M9 Tactical`, `MP5 Striker`, `M870 Breacher`, `AK-X Vanguard`, `M110 Tactical DMR` (Town Scavenge), `Viper-45 Tactical PDW`, `SPAS-12 Havoc`, `M249 SAW Bastion`, **`MK17 SCAR-H Battle Rifle` (`ScarHeavy`)**, and **`M82A1 .50 BMG Anti-Materiel` (`BarrettM82`)**.
- **10 Black Market Mythical Weapons (Slot `[0]` Cycle):** `Void Reaper`, `Hellfire Minigun`, `Thunderstrike`, `Shadow Executioner`, `Apocalypse Launcher`, `Hyperion X-9 Railcannon`, `Cryo-X Frostbite Cannon`, `Solaris Plasma Lance`, `Nemesis M99 Gauss Cannon`, and `M134 Vulcan Valkyrie`.
- **30 Physical 3D Weapon Skins + 24 Switchable UI Themes (54 Cosmetics):** Defaults to the glossy **`EmeraldArcade`** cartoon theme (`EmeraldArcade`, `RoyalTycoonGold`, `CandyPopSimulator`, `OceanCobaltArcade` + 20 matte military themes) and includes 4 glossy arcade weapon finishes (`EmeraldArcadeGloss`, `BubblegumPop`, `ToxicSlimeOutline`, `GoldenCrownTycoon`).

### 3. 8 Compound Perk Stations & 9 Field Power-Up Drops (`PowerupService`)
- **8 Symmetrical Compound Perk Machines** around the Power Core:
  - **Vitality Core (`$450`):** `+60 Max HP` + instant heal.
  - **Speed Loader (`$380`):** `-35% Reload Time`.
  - **Overcharge Tap (`$520`):** `+22% Fire Rate` & `+15% Bullet Damage`.
  - **Deadshot Optics (`$420`):** `+18% Body Crit Chance` & `+25% Headshot Multiplier`.
  - **Aegis Nano-Plate (`$480`):** `+50 Max Armor Shield` + `-15% Incoming Damage`.
  - **Marathon Exo-Servos (`$400`):** `+22% Movement & Sprint Speed`.
  - **Bio-Med Stabilizer (`$460`):** `+3.5 HP/sec` continuous passive regeneration & `+30%` stronger medical healing.
  - **Bandolier Munitions (`$440`):** `+40% Max Reserve Ammo`, `+20% Magazine Capacity` & instant full weapon resupply.
- **9 CoD-Style Rotating Field Power-Up Drops:** `INSTA-KILL`, `2X COINS`, `MAX AMMO`, `OVERDRIVE`, `NANITE REPAIR`, `TEAM AEGIS`, `TACTICAL NUKE`, `BC JACKPOT`, and `CRYO FREEZE`.

### 4. Evolving 5-Level Base, Lv.6 Phalanx CIWS Turrets, 60 Roguelike Upgrades & 28 Contracts
- **5-Level Physical Building Evolution (`BaseEvolutionService`):** *Safehouse* -> *Reinforced Outpost* -> *Military Base* -> *Survival Facility* -> *Apocalypse Fortress*.
- **Dynamic Base Defenses:** Main Power Core (Lv.1–5), 7-tier Circular Barricade (with Lv.7 Orbital Plasma Laser Ring), 4 Cardinal Entrances & Gateway Lasers, and **4 Corner Sentry Turrets (Lv.1–6, capped by the Lv.6 Aegis Phalanx CIWS 6-barrel naval autocannon with armored tracking radome!)**.
- **60-Card Roguelike 3-Choice Draft (`UpgradeChoiceService`):** Every 2 cleared waves, pick 1 of 3 stacking cards across Player, Weapon, Base & Special Ability trees.
- **9 Dynamic World Events (`WorldEventService`)**, **12 Campaign Milestones (Waves 3–40)**, and **28 Persistent Tactical Contracts (`AchievementService`)**.

---

## Controls & Hotkeys

| Key | Action |
|---|---|
| `WASD` + `Left Shift` | Move & Sprint (scales with Perks, Roguelike buffs & Phantom Boots) |
| `Left Click` / `R` | Fire weapon / Reload |
| `1` – `9`, `-` | Equip 10 Standard/Town Weapons (`M9`, `MP5`, `M870`, `AK-X`, `M110`, `Viper-45`, `SPAS-12`, `M249`, `SCAR-H`, `M82 .50`) |
| `0` | Equip / Cycle owned **Mythical Weapons** (all 10 Black Market guns) |
| `B` | Open Guns & Store Shop (with checkered weapon icons & Black Market jump) |
| `I` | Open Inventory: **Arsenal (20)**, **Tasks / Contracts (32)** & **Skins & UI Themes (54)** |
| `Z` | Open **Zombie Codex** (20 3D Zombie & Boss Archetypes + Discovery Rewards) |
| `J` | Open **Rewards Hub** (6 timed Playtime Gift Chests + 12 Wave Milestones) |
| `M` | Toggle Top-Right Tactical Minimap Radar |
| `E` | Interact (8 Perk Machines, Defense Terminals, Loot Crates, Bunker Hatch, Generator, Resupply) |
| `Q` / `V` / `F` | Black Market Equipment (`Emergency Injector` / `Tactical Scanner` / `Guardian Shield`) |
| `1` / `2` / `3` *(during draft)* | Quick-pick Roguelike Upgrade Card |
| `Esc` | Close active menu modal |

---

## Project Structure (37 Luau Scripts, 41 Remotes)

```text
RobloxWaveDefense/
├── build_place.py              # Compiles all 37 .luau scripts + 41 Remotes + OuterWorld + Bunker -> ZombieWaveDefense.rbxlx
├── verify_project.py           # 115-check static & XML verifier (Luau syntax, remotes, catalog parity, regressions & XML)
├── simulate_balance.py         # Wave 1-40 Solo/Duo/Squad Monte Carlo economy, Black Coin & Boss TTK simulator
├── STUDIO_SYNC_MANIFEST.json   # Mapping of local scripts -> Roblox Studio Cloud Explorer paths (Cloud v95)
├── ZombieWaveDefense.rbxlx     # Generated ready-to-open Roblox Studio XML place file (~2.00 MB)
└── src/
    ├── shared/                 # ReplicatedStorage/Shared (4 ModuleScripts: GameConfig, IconArtFactory, TacticalUIKit, WeaponIconFactory)
    ├── server/                 # ServerScriptService (17 ModuleScripts + GameManager Script)
    └── client/                 # StarterPlayerScripts (14 LocalScripts) + WeaponAudio -> ReplicatedStorage/Shared
```

---

## Build & Verify Commands (Windows PowerShell)

```powershell
# Rebuild ZombieWaveDefense.rbxlx from all 33 scripts in src/
python RobloxWaveDefense\build_place.py

# Run the full 101-check automated verification suite (scripts + .rbxlx XML parity)
python RobloxWaveDefense\verify_project.py

# Run Wave 1-40 Solo / Duo / Squad Monte Carlo balance & Boss TTK simulator
python RobloxWaveDefense\simulate_balance.py

# Run script-only verification without rebuilding .rbxlx
python RobloxWaveDefense\verify_project.py --src-only
```
