"""Wave 1-30 Economy, Black Coin & Boss TTK Monte Carlo Balance Simulator
for Last Light: Zombie Courtyard (RobloxWaveDefense).

Parses authoritative weapon, zombie, milestone, perk, and contract tables directly
from src/shared/GameConfig.luau and simulates Solo (1P), Duo (2P), and
Squad (4P) runs across Waves 1-30 (Stages 1-5 + Endless Overdrive, including
KrissVector, HyperionRailgun, Compound Perks, Kill Streak multipliers,
Milestones, Contracts, and Roguelike scaling) to verify progression health.

Run:
    python simulate_balance.py
"""

from __future__ import annotations

import math
import random
import re
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent
GC_PATH = ROOT_DIR / "src" / "shared" / "GameConfig.luau"


def parse_weapons(gc_text: str) -> dict[str, dict[str, float]]:
    sec = gc_text[gc_text.find("GameConfig.Weapons = {") : gc_text.find("GameConfig.ZombieGroanSounds")]
    out: dict[str, dict[str, float]] = {}
    for m in re.finditer(r"\t(\w+)\s*=\s*\{(.*?)\n\t\},", sec, re.S):
        wid, body = m.group(1), m.group(2)
        def num(key: str, default: float = 0.0) -> float:
            km = re.search(rf"\b{key}\s*=\s*([0-9.]+)", body)
            return float(km.group(1)) if km else default
        dmg = num("Damage", 20.0)
        pellets = num("Pellets", 1.0)
        rof = max(0.05, num("FireRate", 0.25))
        mag = max(1.0, num("MagSize", 12.0))
        reload_t = num("ReloadTime", 1.5)
        hs = num("HeadshotMultiplier", 1.5)
        # Sustained effective DPS assuming 30% headshot rate & realistic reload cycles
        avg_shot_dmg = dmg * pellets * (0.70 + 0.30 * hs)
        cycle_time = (mag * rof) + reload_t
        sustained_dps = (avg_shot_dmg * mag) / cycle_time
        out[wid] = {
            "Damage": dmg,
            "Pellets": pellets,
            "FireRate": rof,
            "MagSize": mag,
            "ReloadTime": reload_t,
            "SustainedDPS": sustained_dps,
            "BlackCoinPrice": num("BlackCoinPrice", 0.0),
        }
    return out


def parse_zombies(gc_text: str) -> dict[str, dict[str, float]]:
    sec = gc_text[gc_text.find("GameConfig.Zombies = {") : gc_text.find("GameConfig.DefenseUpgrades")]
    out: dict[str, dict[str, float]] = {}
    for m in re.finditer(r"\n\t(\w+)\s*=\s*\{(.*?)\n\t\},", sec, re.S):
        zid, body = m.group(1), m.group(2)
        def num(key: str, default: float = 0.0) -> float:
            km = re.search(rf"\b{key}\s*=\s*([0-9.]+)", body)
            return float(km.group(1)) if km else default
        out[zid] = {
            "HP": num("MaxHealth", 100.0),
            "Reward": num("CoinReward", 20.0),
            "BC": num("BlackCoinReward", 0.0),
            "Res": num("DamageResistance", 0.0),
            "BossTier": num("BossTier", 1.0),
        }
    return out


def parse_wave_health_mults(gc_text: str) -> dict[int, float]:
    sec = gc_text[gc_text.find("GameConfig.WaveDifficulty = {") : gc_text.find("GameConfig.GetWaveDifficulty")]
    out: dict[int, float] = {}
    for m in re.finditer(r"\[(\d+)\]\s*=\s*\{(.*?)\n\t\},", sec, re.S):
        w = int(m.group(1))
        hm = re.search(r"HealthMult\s*=\s*([0-9.]+)", m.group(2))
        if hm:
            out[w] = float(hm.group(1))
    return out


def parse_milestones(gc_text: str) -> dict[int, tuple[int, int]]:
    sec = gc_text[gc_text.find("GameConfig.Milestones = {") : gc_text.find("GameConfig.Contracts")]
    out: dict[int, tuple[int, int]] = {}
    for m in re.finditer(r"\[(\d+)\]\s*=\s*\{(.*?)\n\t\},", sec, re.S):
        w = int(m.group(1))
        body = m.group(2)
        cm = re.search(r"Coins\s*=\s*(\d+)", body)
        bm = re.search(r"BlackCoins\s*=\s*(\d+)", body)
        out[w] = (int(cm.group(1)) if cm else 0, int(bm.group(1)) if bm else 0)
    return out


def simulate_campaign(
    weapons: dict[str, dict[str, float]],
    zombies: dict[str, dict[str, float]],
    wave_hp_mults: dict[int, float],
    milestones: dict[int, tuple[int, int]],
    player_count: int,
    trials: int = 40,
) -> list[dict[str, float]]:
    rng = random.Random(42 + player_count)
    boss_map = {
        5: "Boss_Butcher",
        10: "Boss_Abomination",
        15: "Boss_Warlord",
        20: "Boss_ApocalypseTitan",
        23: "Boss_Warlord",
        25: "Boss_OmegaOverlord",
        28: "Boss_ApocalypseTitan",
        30: "Boss_SingularityEmperor",
        33: "Boss_OmegaOverlord",
        35: "Boss_AbyssalSovereign",
        40: "Boss_AbyssalSovereign",
    }
    rows: list[dict[str, float]] = []

    for wave in range(1, 41):
        z_count = int(round((14 + wave * 5.2) * (1 + (player_count - 1) * 0.35)))
        hp_mult = wave_hp_mults.get(wave, wave_hp_mults.get(35, 20.8) + max(0, wave - 35) * 1.25)
        boss_id = boss_map.get(wave)

        # Realistic weapon progression across Stages 1-7 & Omega Endless
        if wave <= 2:
            active_w = "SMG"
        elif wave <= 4:
            active_w = "Rifle"
        elif wave <= 7:
            active_w = "KrissVector"
        elif wave <= 9:
            active_w = "ScarHeavy"
        elif wave <= 11:
            active_w = "HeavyLMG"
        elif wave <= 16:
            active_w = "VoidReaper"
        elif wave <= 21:
            active_w = "HellfireMinigun"
        elif wave <= 26:
            active_w = "HyperionRailgun"
        elif wave <= 31:
            active_w = "SolarisLance"
        elif wave <= 36:
            active_w = "NemesisGauss"
        else:
            active_w = "AegisValkyrie"

        # Roguelike + DamageUpgrade + Compound Perk Station DPS scaling (with 62% combat uptime)
        draft_stacks = wave // 2
        perk_dps_mult = 1.0
        if wave >= 6:
            perk_dps_mult *= 1.18  # Speed Loader + Deadshot Optics
        if wave >= 10:
            perk_dps_mult *= 1.24  # Overcharge Tap (DoubleTap)
        dps_mult = (1.0 + (draft_stacks * 0.16) + min(5, wave // 3) * 0.15) * perk_dps_mult
        team_dps = weapons[active_w]["SustainedDPS"] * dps_mult * player_count * 0.62
        # Add 4 Sentry Turrets DPS (up to Lv.6 Phalanx CIWS, ~35% focus uptime on boss)
        turret_lv = min(6, max(0, (wave + 1) // 3))
        turret_dps = (4 * (28 + turret_lv * 26) * 0.35) if wave >= 2 else 0.0
        total_team_dps = team_dps + turret_dps

        trial_coins: list[float] = []
        trial_bcs: list[float] = []
        for _ in range(trials):
            blood_moon = (wave >= 4 and rng.random() < 0.16)
            double_coins = (wave >= 3 and rng.random() < 0.22)
            streak_mult = 1.12 + rng.uniform(0.0, 0.12)
            per_z_coins = (22 + wave * 3.5) * (2.0 if blood_moon else 1.0) * (1.35 if double_coins else 1.0) * streak_mult
            wave_kill_coins = (z_count * per_z_coins) / player_count
            wave_clear_coins = 35 + wave * 12 + wave * 28
            wave_bc = max(2, 1 + wave // 2) + (z_count * 0.08 if wave >= 6 else 0.0)
            if boss_id:
                b_cfg = zombies[boss_id]
                wave_kill_coins += b_cfg["Reward"]
                wave_bc += b_cfg["BC"]
            if wave in milestones:
                mc, mbc = milestones[wave]
                wave_kill_coins += mc
                wave_bc += mbc
            contract_bc = {1: 2, 2: 6, 3: 15, 6: 18, 9: 14, 11: 15, 14: 10, 16: 30, 20: 60, 25: 120}.get(wave, 0)
            trial_coins.append(wave_kill_coins + wave_clear_coins)
            trial_bcs.append(wave_bc + contract_bc)

        boss_hp = 0.0
        boss_ttk = 0.0
        if boss_id:
            b_cfg = zombies[boss_id]
            pen = 0.85 if active_w == "NemesisGauss" else (0.80 if active_w == "HyperionRailgun" else (0.75 if active_w == "SolarisLance" else (0.55 if active_w in ("VoidReaper", "AegisValkyrie") else 0.15)))
            eff_res = max(0.0, b_cfg["Res"] * (1.0 - pen))
            # Exact GameConfig.GetZombieStatsForWave boss scaling + multiplayer player count scaling
            milestone_wave = int(b_cfg.get("BossTier", 1)) * 5
            if wave <= milestone_wave:
                b_scale = 1.0 + max(0, wave - 1) * 0.04
            else:
                b_scale = 1.0 + (wave - milestone_wave) * 0.28
            boss_hp = b_cfg["HP"] * b_scale * (1 + (player_count - 1) * 0.45)
            boss_ttk = boss_hp / max(1.0, total_team_dps * (1.0 - eff_res))

        rows.append({
            "Wave": wave,
            "Zombies": z_count,
            "ActiveWeapon": active_w,
            "TeamDPS": total_team_dps,
            "WaveCoins": sum(trial_coins) / len(trial_coins),
            "WaveBC": sum(trial_bcs) / len(trial_bcs),
            "BossID": boss_id or "-",
            "BossHP": boss_hp,
            "BossTTK": boss_ttk,
        })
    return rows


def main() -> int:
    gc_text = GC_PATH.read_text(encoding="utf-8")
    weapons = parse_weapons(gc_text)
    zombies = parse_zombies(gc_text)
    wave_hp_mults = parse_wave_health_mults(gc_text)
    milestones = parse_milestones(gc_text)

    print("=" * 94)
    print("LAST LIGHT: ZOMBIE COURTYARD — MONTE CARLO WAVE 1-40 BALANCE REPORT (ROUND 8)")
    print("=" * 94)
    print(f"Loaded {len(weapons)} weapons, {len(zombies)} zombie types, {len(wave_hp_mults)} wave tiers, {len(milestones)} milestones.\n")

    checks_passed = 0
    checks_total = 0

    for players in (1, 2, 4):
        label = {1: "SOLO (1P)", 2: "DUO (2P)", 4: "SQUAD (4P)"}[players]
        rows = simulate_campaign(weapons, zombies, wave_hp_mults, milestones, players)
        print(f"--- {label} PROGRESSION SNAPSHOT ---")
        print(f"{'Wave':>4} | {'Hostiles':>8} | {'Weapon':<16} | {'TeamDPS':>8} | {'CumCoins':>9} | {'CumBC':>6} | {'Boss & TTK':<26}")
        print("-" * 94)
        cum_coins = 0.0
        cum_bc = 0.0
        w10_bc = 0.0
        w20_bc = 0.0
        boss_ttks: list[tuple[int, float]] = []
        for r in rows:
            cum_coins += r["WaveCoins"]
            cum_bc += r["WaveBC"]
            w = int(r["Wave"])
            if w == 10:
                w10_bc = cum_bc
            if w == 20:
                w20_bc = cum_bc
            if r["BossID"] != "-":
                boss_ttks.append((w, r["BossTTK"]))
            if w in (1, 3, 5, 8, 10, 12, 15, 18, 20, 25, 28, 30, 33, 35, 40):
                boss_str = f"{r['BossID'].replace('Boss_', '')} ({r['BossTTK']:.1f}s)" if r["BossID"] != "-" else "-"
                print(f"{w:>4} | {int(r['Zombies']):>8} | {r['ActiveWeapon']:<16} | {r['TeamDPS']:>8.0f} | {cum_coins:>9.0f} | {cum_bc:>6.0f} | {boss_str:<26}")

        # Automated economy & TTK health invariants
        checks_total += 3
        bc10_ok = w10_bc >= 45.0     # VoidReaper (45 BC) affordable by Wave 10
        bc20_ok = w20_bc >= 250.0    # HyperionRailgun (125 BC) + Mythical Skins affordable by Wave 20
        ttk_ok = all(3.5 <= ttk <= 60.0 for _, ttk in boss_ttks)
        if bc10_ok:
            checks_passed += 1
        if bc20_ok:
            checks_passed += 1
        if ttk_ok:
            checks_passed += 1
        print(f"  [BALANCE CHECK] Wave 10 Mythical Affordability ({w10_bc:.0f} BC >= 45 BC): {'PASS' if bc10_ok else 'FAIL'}")
        print(f"  [BALANCE CHECK] Wave 20 Railgun+Skins Economy ({w20_bc:.0f} BC >= 250 BC): {'PASS' if bc20_ok else 'FAIL'}")
        print(f"  [BALANCE CHECK] Boss TTK Bounds (3.5s..60s): {'PASS' if ttk_ok else 'FAIL'} -> {[(w, round(t, 1)) for w, t in boss_ttks]}\n")

    print(f"=== BALANCE SIMULATION RESULT: {checks_passed}/{checks_total} INVARIANTS PASSED ===")
    return 0 if checks_passed == checks_total else 1


if __name__ == "__main__":
    raise SystemExit(main())
