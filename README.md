# Last Light: Zombie Courtyard (Roblox Survival Wave Defense)

A complete, server-authoritative **35-Wave Campaign (7 Apocalypse Stages) + Endless Overdrive Zombie Survival & Fortress Evolution** game built natively in Roblox Studio Luau — featuring **7 multi-phase campaign bosses** (through **Wave 35: The Abyssal Sovereign**), **20 distinct 3D weapons** (10 Armory/Town + 10 Black Market Mythicals), **26 realistic 3D Weapon Finishes** with a **live 3D rotating Skin Showcase**, **20 Authentic Matte Military Hardware UI Themes** (ZERO neon slop — machined beveled steel, corner hex-rivets, recessed segmented gauges, MIL-STD stencils, and a live **Machined Azimuth Bearing Compass** across **100% of all 8 ScreenGuis** via `TacticalUIKit`), **8 physical Compound Perk Machines**, **9 glowing Field Power-Up drops**, **60 Roguelike 3-Choice Upgrades**, **Lv.6 Aegis Phalanx CIWS 6-barrel Sentry Turrets**, **12 Campaign Milestones (Waves 3–40)**, **28 persistent Tactical Contracts**, a **5-level physically evolving military fortress**, a wave-locked **1,100 × 1,100 post-apocalyptic outer town**, an **Underground Wave 10 Black Market**, and **9 dynamic World Events**.

**Latest Verified Roblox Cloud Version:** **Version 90** (`placeId: 85693706531366`, 100% synced & live-playtested with 0 console errors)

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

### 2. 20 Weapons, 26 Realistic 3D Weapon Skins & 20 Matte Military Hardware UI Themes
- **10 Standard & Town Firearms (Slots `[1]`–`[9]` & `[-]`):** `M9 Tactical`, `MP5 Striker`, `M870 Breacher`, `AK-X Vanguard`, `M110 Tactical DMR` (Town Scavenge), `Viper-45 Tactical PDW`, `SPAS-12 Havoc`, `M249 SAW Bastion`, **`MK17 SCAR-H Battle Rifle` (`ScarHeavy`, `$840`, suppressed 7.62mm NATO w/ ACOG optic)**, and **`M82A1 .50 BMG Anti-Materiel` (`BarrettM82`, `$1,280`, 65% armor shred + 2-target collateral pierce)**.
- **10 Black Market Mythical Weapons (Slot `[0]` Cycle):** `Void Reaper`, `Hellfire Minigun`, `Thunderstrike`, `Shadow Executioner`, `Apocalypse Launcher`, `Hyperion X-9 Railcannon`, `Cryo-X Frostbite Cannon`, `Solaris Plasma Lance`, **`Nemesis M99 Gauss Cannon` (`NemesisGauss`, `170 BC`, 5-target straight-line pierce + 85% armor shred + shockwave)**, and **`M134 Vulcan Valkyrie` (`AegisValkyrie`, `190 BC`, 140-round 6-barrel titanium rotary autocannon w/ incendiary ricochet)**.
- **26 Physical 3D Weapon Skins + Live 3D Rotating Showcase:** Physically reskins equipped 3D weapon parts & materials — including realistic matte finishes (*Parkerized M16 Phosphate*, *Burnt Bronze Cerakote*, *Alpine Winter Multicam*, *Forged Damascus Gunmetal*, *SOCOM Anodized FDE & Black*, *H-237 Tungsten Cerakote*, *M81 Woodland Field Wrap*, *Brushed Nickel & Walnut*).
- **20 Authentic Matte Military Hardware UI Themes (`TacticalUIKit`, ZERO Neon Slop):**
  - Powered by `src/shared/TacticalUIKit.luau`: directional brushed anodized steel gradients, 3D recessed inner bevels, top aluminum catchlights, 4 machined corner hex-rivets, etched plate seams, recessed hardware status diodes, stamped MIL-STD stencils, recessed segmented gauges (`ApplyRecessedBar`), ballistic spec bars (`DMG`, `RPM`, `MAG`), machined push-switches (`ApplyTacticalButton`), and a **live 60Hz Machined Azimuth Bearing Compass (`TacticalCompass`)** mounted flush above `GunInfoPanel`.
  - Restyles **100% of all 8 ScreenGuis** live (`WaveDefenseHUD`, `ArmoryShopGui`, `DefenseUpgradeGui`, `BlackMarketAndGearUI`, `InventoryLoadoutUI`, `UpgradeChoiceUI`, `MilestoneAndEventUI`, and `TacticalRadarGui`).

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
| `B` | Open Tactical Supply Shop (with realistic DMG/RPM/MAG ballistic bars) |
| `I` | Open Loadout: **Arsenal (20)**, **Tactical Contracts (28)** & **Skins & UI Themes (46)** w/ Live 3D Showcase |
| `M` | Toggle Top-Right Tactical Minimap Radar |
| `E` | Interact (8 Perk Machines, Defense Terminals, Loot Crates, Bunker Hatch, Generator, Resupply) |
| `Q` / `V` / `F` | Black Market Equipment (`Emergency Injector` / `Tactical Scanner` / `Guardian Shield`) |
| `1` / `2` / `3` *(during draft)* | Quick-pick Roguelike Upgrade Card |
| `Esc` | Close active menu modal |

---

## Project Structure (33 Luau Scripts, 39 Remotes)

```text
RobloxWaveDefense/
├── build_place.py              # Compiles all 33 .luau scripts + 39 Remotes + OuterWorld + Bunker -> ZombieWaveDefense.rbxlx
├── verify_project.py           # 101-check static & XML verifier (Luau syntax, remotes, catalog parity, regressions & XML)
├── simulate_balance.py         # Wave 1-40 Solo/Duo/Squad Monte Carlo economy, Black Coin & Boss TTK simulator
├── STUDIO_SYNC_MANIFEST.json   # Mapping of local scripts -> Roblox Studio Cloud Explorer paths (Cloud v90)
├── ZombieWaveDefense.rbxlx     # Generated ready-to-open Roblox Studio XML place file (~1.88 MB)
└── src/
    ├── shared/                 # ReplicatedStorage/Shared (3 ModuleScripts: GameConfig, TacticalUIKit, WeaponIconFactory)
    ├── server/                 # ServerScriptService (16 ModuleScripts + GameManager Script)
    └── client/                 # StarterPlayerScripts (12 LocalScripts) + WeaponAudio -> ReplicatedStorage/Shared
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
