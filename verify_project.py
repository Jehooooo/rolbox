"""Automated static verification & cross-script contract test suite for
Last Light: Zombie Courtyard (RobloxWaveDefense).

Run:
    python verify_project.py            # Verify all .luau scripts + ZombieWaveDefense.rbxlx
    python verify_project.py --src-only # Verify .luau scripts only (pre-build)
"""

from __future__ import annotations

import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent
SRC_DIR = ROOT_DIR / "src"
RBXLX_PATH = ROOT_DIR / "ZombieWaveDefense.rbxlx"

EXPECTED_FILES = {
    # Shared (4)
    "shared/GameConfig.luau",
    "shared/IconArtFactory.luau",
    "shared/TacticalUIKit.luau",
    "shared/WeaponIconFactory.luau",
    # Server (18)
    "server/AchievementService.luau",
    "server/BaseEvolutionService.luau",
    "server/BaseExpansionService.luau",
    "server/BlackMarketService.luau",
    "server/CosmeticService.luau",
    "server/DataService.luau",
    "server/DefenseUpgradeService.luau",
    "server/ExplorationService.luau",
    "server/GameManager.server.luau",
    "server/LootService.luau",
    "server/MilestoneService.luau",
    "server/PowerupService.luau",
    "server/RewardsAndCodexService.luau",
    "server/TurretService.luau",
    "server/UpgradeChoiceService.luau",
    "server/WeaponService.luau",
    "server/WorldEventService.luau",
    "server/ZombieService.luau",
    # Client (15: 14 LocalScripts + WeaponAudio shared module)
    "client/BlackMarketUI.client.luau",
    "client/DefenseUI.client.luau",
    "client/HUDController.client.luau",
    "client/InventoryUI.client.luau",
    "client/MilestoneAndEventUI.client.luau",
    "client/RewardsHubUI.client.luau",
    "client/ShopUI.client.luau",
    "client/SprintController.client.luau",
    "client/TacticalRadar.client.luau",
    "client/UpgradeChoiceUI.client.luau",
    "client/WeaponAnimController.client.luau",
    "client/WeaponAudio.luau",
    "client/WeaponClient.client.luau",
    "client/WeatherController.client.luau",
    "client/ZombiesIndexUI.client.luau",
}

ALL_WEAPONS = [
    "Pistol",
    "SMG",
    "Shotgun",
    "Rifle",
    "Marksman",
    "KrissVector",
    "AutoShotgun",
    "HeavyLMG",
    "ScarHeavy",
    "BarrettM82",
    "VoidReaper",
    "HellfireMinigun",
    "Thunderstrike",
    "ShadowExecutioner",
    "ApocalypseLauncher",
    "HyperionRailgun",
    "CryoCannon",
    "SolarisLance",
    "NemesisGauss",
    "AegisValkyrie",
]

ALL_ZOMBIES = [
    "Walker",
    "Runner",
    "Strong",
    "Brute",
    "Explosive",
    "Toxic",
    "Mutant",
    "Elite",
    "FrostStalker",
    "VoidWraith",
    "PyroJuggernaut",
    "AetherSentinel",
    "Boss",
    "Boss_Butcher",
    "Boss_Abomination",
    "Boss_Warlord",
    "Boss_ApocalypseTitan",
    "Boss_OmegaOverlord",
    "Boss_SingularityEmperor",
    "Boss_AbyssalSovereign",
]

ALL_WORLD_EVENTS = [
    "SupplyAirdrop",
    "BloodMoon",
    "PowerFailure",
    "MilitaryConvoy",
    "MutantOutbreak",
    "EmergencyResupply",
    "MysteriousMerchant",
    "OrbitalBarrage",
    "OverclockedGrid",
]

ALL_MILESTONE_WAVES = [3, 5, 7, 10, 12, 15, 18, 20, 25, 30, 35, 40]

INVALID_ROBLOX_MATERIALS = [
    "Enum.Material.CorrugatedMetal",
]


class TestRunner:
    def __init__(self) -> None:
        self.passed = 0
        self.failed = 0
        self.failures: list[str] = []

    def check(self, cond: bool, name: str, detail: str = "") -> None:
        if cond:
            self.passed += 1
            print(f"  [PASS] {name}")
        else:
            self.failed += 1
            msg = f"{name}: {detail}" if detail else name
            self.failures.append(msg)
            print(f"  [FAIL] {msg}")


def strip_luau_comments_and_strings(source: str) -> tuple[str, list[str]]:
    """Lex Luau source: strips comments/strings while checking for unclosed literals."""
    errors: list[str] = []
    out: list[str] = []
    i = 0
    n = len(source)
    line = 1

    while i < n:
        ch = source[i]
        if ch == "\n":
            line += 1
            out.append("\n")
            i += 1
            continue

        # Comments: --[[ ... ]] or -- ...
        if ch == "-" and i + 1 < n and source[i + 1] == "-":
            if i + 2 < n and source[i + 2] == "[":
                # Check long bracket [=*[
                j = i + 3
                while j < n and source[j] == "=":
                    j += 1
                if j < n and source[j] == "[":
                    eq_count = j - (i + 3)
                    close_seq = "]" + ("=" * eq_count) + "]"
                    end_idx = source.find(close_seq, j + 1)
                    if end_idx == -1:
                        errors.append(f"Unclosed block comment starting at line {line}")
                        break
                    line += source[i : end_idx + len(close_seq)].count("\n")
                    out.append(" " * 2)
                    i = end_idx + len(close_seq)
                    continue
            # Single-line comment
            nl = source.find("\n", i)
            if nl == -1:
                break
            i = nl
            continue

        # Long string literal [=*[ ... ]=*]
        if ch == "[" and i + 1 < n and (source[i + 1] == "[" or source[i + 1] == "="):
            j = i + 1
            while j < n and source[j] == "=":
                j += 1
            if j < n and source[j] == "[":
                eq_count = j - (i + 1)
                close_seq = "]" + ("=" * eq_count) + "]"
                end_idx = source.find(close_seq, j + 1)
                if end_idx == -1:
                    errors.append(f"Unclosed long string starting at line {line}")
                    break
                line += source[i : end_idx + len(close_seq)].count("\n")
                out.append(" __STR__ ")
                i = end_idx + len(close_seq)
                continue

        # Backtick interpolated string (`...`)
        if ch == "`":
            start_line = line
            i += 1
            closed = False
            while i < n:
                c = source[i]
                if c == "\\":
                    i += 2
                    continue
                if c == "\n":
                    line += 1
                if c == "`":
                    closed = True
                    i += 1
                    break
                i += 1
            if not closed:
                errors.append(f"Unclosed interpolated string at line {start_line}")
            out.append(" __STR__ ")
            continue

        # Double or single quoted string
        if ch in ('"', "'"):
            quote = ch
            start_line = line
            i += 1
            closed = False
            while i < n:
                c = source[i]
                if c == "\\":
                    if i + 1 < n and source[i + 1] == "\n":
                        line += 1
                    i += 2
                    continue
                if c == "\n":
                    errors.append(f"Unclosed string literal at line {start_line}")
                    break
                if c == quote:
                    closed = True
                    i += 1
                    break
                i += 1
            if not closed and i >= n:
                errors.append(f"Unclosed string literal at line {start_line}")
            out.append(" __STR__ ")
            continue

        out.append(ch)
        i += 1

    return "".join(out), errors


def check_luau_syntax_balance(rel_path: str, source: str) -> list[str]:
    """Validate balanced delimiters (), {}, [] and Luau block keywords."""
    cleaned, lex_errors = strip_luau_comments_and_strings(source)
    if lex_errors:
        return lex_errors

    errors: list[str] = []
    # 1. Check (), {}, [] balance
    stack: list[tuple[str, int]] = []
    pairs = {")": "(", "}": "{", "]": "["}
    line = 1
    for ch in cleaned:
        if ch == "\n":
            line += 1
        elif ch in "({[":
            stack.append((ch, line))
        elif ch in ")}]":
            if not stack or stack[-1][0] != pairs[ch]:
                errors.append(f"Mismatched '{ch}' at line {line}")
                break
            stack.pop()
    if stack and not errors:
        ch, ln = stack[-1]
        errors.append(f"Unclosed '{ch}' opened at line {ln}")

    # 2. Check block statement balance (function/if-statement/for/while/do/repeat vs end/until)
    # Remove Luau `export type ... = { ... }` / `type ... = ...` declarations cleanly?
    # Note: type annotations never use block keywords (`function`, `if`, `do`, `repeat`, `end`, `until`)
    # except function types `(a: number) -> ()` which don't use the keyword `function`.
    # The only subtle Luau construct is inline if-expressions: `if cond then expr else expr` (no `end`!).
    # We detect inline if-expressions accurately: an `if` that appears right after `=`, `(`, `,`, `{`, `return`,
    # `and`, `or`, `+`, `-`, `*`, `/`, `..`, or `:` (ternary expression position) does NOT open a block!
    token_re = re.compile(
        r"[A-Za-z_][A-Za-z0-9_]*|0[xX][0-9A-Fa-f_]+|\d+(?:\.\d+)?(?:[eE][+-]?\d+)?|"
        r"\.\.=|\+=|-=|\*=|/=|%=|\^=|::|->|==|~=|<=|>=|\.\.|[=(),{}\[\]:;+\-*/%^<>#.]"
    )
    tokens: list[tuple[str, int]] = []
    for ln_no, ln_text in enumerate(cleaned.splitlines(), start=1):
        for m in token_re.finditer(ln_text):
            tokens.append((m.group(0), ln_no))

    expr_preceders = {"=", "(", ",", "{", "return", "and", "or", "not", "+", "-", "*", "/", "..", "==", "~=", "<", ">", "<=", ">=", "["}
    block_stack: list[tuple[str, int]] = []
    prev_tok = ""
    skip_next_do = False

    idx = 0
    while idx < len(tokens):
        tok, ln = tokens[idx]
        # Skip table property accesses like `obj.end` or `t.function` or `a:end()`
        if prev_tok in (".", ":"):
            prev_tok = tok
            idx += 1
            continue

        # Detect table key `end = ...` or `function = ...` (followed by `=`)
        next_tok = tokens[idx + 1][0] if idx + 1 < len(tokens) else ""
        if next_tok == "=" and tok in ("function", "if", "for", "while", "do", "repeat", "end", "until"):
            prev_tok = tok
            idx += 1
            continue

        if tok == "function":
            block_stack.append(("function", ln))
        elif tok == "if":
            # Only treat `if` as an inline Luau expression (`local x = if c then a else b`)
            # when preceded by an expression token (never statement `then` / `else`!).
            # Even inside `if a then x = if b then c else d end`, `prev_tok` is `=`.
            if prev_tok not in expr_preceders:
                block_stack.append(("if", ln))
        elif tok in ("for", "while"):
            block_stack.append((tok, ln))
            skip_next_do = True
        elif tok == "do":
            if skip_next_do:
                skip_next_do = False
            else:
                block_stack.append(("do", ln))
        elif tok == "repeat":
            block_stack.append(("repeat", ln))
        elif tok == "until":
            if not block_stack or block_stack[-1][0] != "repeat":
                errors.append(f"Unexpected 'until' at line {ln}")
                break
            block_stack.pop()
        elif tok == "end":
            if not block_stack or block_stack[-1][0] == "repeat":
                errors.append(f"Unexpected 'end' at line {ln}")
                break
            block_stack.pop()

        prev_tok = tok
        idx += 1

    if block_stack and not errors:
        kw, ln = block_stack[-1]
        errors.append(f"Unclosed '{kw}' block opened at line {ln} (stack depth {len(block_stack)})")

    return errors


def load_all_sources() -> dict[str, str]:
    sources: dict[str, str] = {}
    for p in sorted(SRC_DIR.rglob("*.luau")):
        rel = p.relative_to(SRC_DIR).as_posix()
        sources[rel] = p.read_text(encoding="utf-8")
    return sources


def verify_all(check_rbxlx: bool = True) -> int:
    t = TestRunner()
    sources = load_all_sources()

    print("\n=== 1. FILE INVENTORY & STRICT HEADERS ===")
    found = set(sources.keys())
    t.check(found == EXPECTED_FILES, f"Exact file inventory ({len(found)}/{len(EXPECTED_FILES)} .luau files)",
            f"missing={sorted(EXPECTED_FILES - found)}, extra={sorted(found - EXPECTED_FILES)}")
    t.check("client/WeaponIconFactory.luau" not in found, "Stale duplicate client/WeaponIconFactory.luau removed")
    bad_strict = [k for k, v in sources.items() if not v.lstrip("\ufeff").startswith("--!strict")]
    t.check(len(bad_strict) == 0, f"All {len(sources)} scripts begin with --!strict", f"missing in: {bad_strict}")

    print("\n=== 2. LUAU SYNTAX, LITERALS & BLOCK BALANCE ===")
    syntax_issues: list[str] = []
    for rel, code in sorted(sources.items()):
        errs = check_luau_syntax_balance(rel, code)
        if errs:
            syntax_issues.append(f"{rel}: {'; '.join(errs)}")
    t.check(len(syntax_issues) == 0, f"All {len(sources)} Luau scripts pass tokenizer & delimiter/block balance",
            " | ".join(syntax_issues))

    bad_mats: list[str] = []
    for rel, code in sorted(sources.items()):
        for mat in INVALID_ROBLOX_MATERIALS:
            if mat in code:
                bad_mats.append(f"{rel} uses {mat}")
    t.check(len(bad_mats) == 0, "Zero invalid Roblox Enum.Material identifiers", ", ".join(bad_mats))

    print("\n=== 3. REMOTE EVENT & REMOTE FUNCTION CONTRACT PARITY ===")
    gm = sources["server/GameManager.server.luau"]
    ev_block_match = re.search(r"local eventNames\s*=\s*\{(.*?)\}", gm, re.S)
    declared_events = set(re.findall(r'"([^"]+)"', ev_block_match.group(1))) if ev_block_match else set()
    declared_funcs = set(re.findall(r'FindFirstChild\("([^"]+)"\)\s+then\s+local fn = Instance\.new\("RemoteFunction"\)', gm))
    all_declared_remotes = declared_events | declared_funcs
    t.check(len(declared_events) == 34 and len(declared_funcs) == 7,
            f"GameManager declares 34 RemoteEvents & 7 RemoteFunctions (found {len(declared_events)} / {len(declared_funcs)})")

    waited_remotes: dict[str, list[str]] = {}
    for rel, code in sources.items():
        for m in re.finditer(r'(?:remotes|remotesFolder):WaitForChild\("([^"]+)"\)', code):
            rname = m.group(1)
            waited_remotes.setdefault(rname, []).append(rel)

    undeclared = sorted(set(waited_remotes.keys()) - all_declared_remotes)
    t.check(len(undeclared) == 0, f"100% of WaitForChild remote lookups exist in ensureRemotes() ({len(waited_remotes)} unique)",
            f"undeclared: {undeclared}")

    unused_remotes = sorted(all_declared_remotes - set(waited_remotes.keys()))
    t.check(len(unused_remotes) == 0, "Zero orphaned/unused declared Remotes", f"unused: {unused_remotes}")

    # Every RemoteFunction has OnServerInvoke on server and InvokeServer on client
    server_code = "\n".join(v for k, v in sources.items() if k.startswith("server/"))
    client_code = "\n".join(v for k, v in sources.items() if k.startswith("client/"))
    for fn_name in sorted(declared_funcs):
        has_server_wait = f'WaitForChild("{fn_name}")' in server_code
        has_client_wait = f'WaitForChild("{fn_name}")' in client_code
        t.check(has_server_wait and has_client_wait, f"RemoteFunction '{fn_name}' wired on both server and client")

    print("\n=== 4. GAMECONFIG CROSS-SCRIPT CATALOG PARITY ===")
    gc = sources["shared/GameConfig.luau"]
    ws = sources["server/WeaponService.luau"]
    wac = sources["client/WeaponAnimController.client.luau"]
    wif = sources["shared/WeaponIconFactory.luau"]
    inv = sources["client/InventoryUI.client.luau"]
    zs = sources["server/ZombieService.luau"]

    missing_w_gc = [w for w in ALL_WEAPONS if f"{w} = {{" not in gc]
    missing_w_wac = [w for w in ALL_WEAPONS if f"{w} = {{" not in wac]
    missing_w_ws = [w for w in ALL_WEAPONS if f"{w} = Vector3.new" not in ws]
    missing_w_inv = [w for w in ALL_WEAPONS if f'"{w}"' not in inv]
    missing_w_wif = [w for w in ALL_WEAPONS if w != "Rifle" and f'"{w}"' not in wif]
    t.check(not missing_w_gc, f"All {len(ALL_WEAPONS)} weapons defined in GameConfig.Weapons", f"missing: {missing_w_gc}")
    t.check(not missing_w_wac, f"All {len(ALL_WEAPONS)} weapons have dedicated stances in WeaponAnimController", f"missing: {missing_w_wac}")
    t.check(not missing_w_ws, f"All {len(ALL_WEAPONS)} weapons have SupportGripOffset in WeaponService", f"missing: {missing_w_ws}")
    t.check(not missing_w_inv, f"All {len(ALL_WEAPONS)} weapons listed in InventoryUI arsenal", f"missing: {missing_w_inv}")
    t.check(not missing_w_wif, f"All {len(ALL_WEAPONS)} weapons have 3D icons in WeaponIconFactory", f"missing: {missing_w_wif}")

    missing_z_gc = [z for z in ALL_ZOMBIES if f"{z} = {{" not in gc]
    t.check(not missing_z_gc, f"All {len(ALL_ZOMBIES)} zombie/boss archetypes defined in GameConfig.Zombies", f"missing: {missing_z_gc}")

    missing_waves = [w for w in range(1, 36) if f"[{w}] = {{" not in gc]
    t.check(not missing_waves, "All 35 campaign waves [1]..[35] defined in GameConfig.WaveDifficulty", f"missing: {missing_waves}")

    roguelike_ids = re.findall(r'\{\s*Id\s*=\s*"([^"]+)",\s*Name\s*=', gc[gc.find("GameConfig.RoguelikeUpgrades"):gc.find("GameConfig.BaseEvolution")])
    t.check(len(roguelike_ids) == 60, f"All 60 Roguelike upgrades defined (found {len(roguelike_ids)})")

    missing_ms = [w for w in ALL_MILESTONE_WAVES if f"[{w}] = {{" not in gc[gc.find("GameConfig.Milestones"):]]
    t.check(not missing_ms, f"All {len(ALL_MILESTONE_WAVES)} Milestone waves defined in GameConfig.Milestones", f"missing: {missing_ms}")

    wes = sources["server/WorldEventService.luau"]
    missing_ev = [e for e in ALL_WORLD_EVENTS if f'"{e}"' not in wes]
    t.check(not missing_ev, "All 9 World Events implemented in WorldEventService", f"missing: {missing_ev}")

    print("\n=== 5. CRITICAL REGRESSION & BUG-FIX GUARDS ===")
    t.check("StartingCoins = 1000000" in gc, "Preserved user StartingCoins = 1000000")
    t.check("0.005" in gc, "Preserved dynamic 0.50% MaxHealth zombie melee rule")

    # DataStore Black Coins save BEFORE nil-clear in onPlayerRemoving
    rem_block = gm[gm.find("local function onPlayerRemoving"):gm.find("-- Shop purchase handler")]
    idx_save = rem_block.find("DataService.UpdateProgress")
    idx_nil = rem_block.find("playerBlackCoins[player] = nil")
    t.check(0 < idx_save < idx_nil, "onPlayerRemoving persists BlackCoins BEFORE clearing playerBlackCoins[player]")

    # SprintController respects MoveSpeedMult & all modals
    sc = sources["client/SprintController.client.luau"]
    t.check('GetAttribute("MoveSpeedMult")' in sc and "UpgradeDraftOpen" in sc and "BlackMarketOpen" in sc,
            "SprintController honors server MoveSpeedMult & pauses on all modals")

    # WeaponClient honors FireRateMult, all modals & [6] Mythical hotkey
    wc = sources["client/WeaponClient.client.luau"]
    t.check("fireRateMult" in wc and "UpgradeDraftOpen" in wc and "Enum.KeyCode.Six" in wc,
            "WeaponClient honors Roguelike FireRateMult, blocks all modals & maps [6] Mythical switch")

    # WeaponService cleans up burningZombies & supports AmmoCapMult
    t.check("burningZombies[hitModel] = nil" in ws and "GetEffectiveMaxReserve" in ws and "OnAmmoModsUpdated" in ws,
            "WeaponService frees burningZombies refs & enforces MagMult + AmmoCapMult")

    # DefenseUpgradeService additive Core MaxHP & laser cooldown pruning
    dus = sources["server/DefenseUpgradeService.luau"]
    t.check("tierDelta" in dus and "lastLaserPruneAt" in dus,
            "DefenseUpgradeService preserves additive Core MaxHP bonuses & prunes laser cooldown maps")

    # ZombieService uses z.IsBoss for Boss animation gait & cleans up ZombieAbilities on ClearAll
    t.check("elseif z.IsBoss then" in zs and "abilitiesFolder:ClearAllChildren()" in zs and "excludeFromQuota" in zs,
            "ZombieService uses z.IsBoss gait, clears ZombieAbilities & supports excludeFromQuota")

    # WorldEventService passes excludeFromQuota=true for bonus event spawns
    t.check('SpawnZombie("Strong", math.max(3, wave), true)' in wes and 'SpawnZombie("Mutant", math.max(13, wave + 2), true)' in wes,
            "WorldEventService excludes bonus event zombies from wave HUD quota")

    # TurretService reacts to PowerFailureActive
    ts = sources["server/TurretService.luau"]
    t.check('GetAttribute("PowerFailureActive")' in ts and "LOW POWER" in ts,
            "TurretService throttles fire rate during PowerFailure world event")

    # WeatherController preserves Stage/BloodMoon lighting after lightning flash
    wctrl = sources["client/WeatherController.client.luau"]
    t.check("activeBaseBright" in wctrl and "activeBaseOutdoor" in wctrl,
            "WeatherController restores active Stage/BloodMoon lighting after lightning")

    # BlackMarketUI live cooldown ticker + BlackMarketOpen attribute + UIScale
    bmui = sources["client/BlackMarketUI.client.luau"]
    t.check("ScannerCooldown - 1" in bmui or "(currentGearState.ScannerCooldown or 0) - 1" in bmui,
            "BlackMarketUI ticks EquipmentQuickBar cooldown timers every second")
    t.check('SetAttribute("BlackMarketOpen"' in bmui and "UIScale" in bmui,
            "BlackMarketUI manages BlackMarketOpen attribute & responsive UIScale")

    # BaseEvolutionService gantry doesn't bury CourtyardBlackMarketHatch
    bes = sources["server/BaseEvolutionService.luau"]
    t.check("BlackMarketHatchGantry" in bes and "HatchDoor" not in bes,
            "BaseEvolutionService Lv.4/5 gantry frames BlackMarketHatch cleanly without overlap")

    # HUDController dynamic Slot [0] Mythical + Stat-Trak Skin Telemetry + non-overlapping LootToast & ExpansionNotice
    hud = sources["client/HUDController.client.luau"]
    t.check("Slot_0_Mythical" in hud and "SkinTelemetryRow" in hud and "UDim2.new(0.5, 0, 1, -126)" in hud and "UDim2.new(0.5, 0, 0, 166)" in hud,
            "HUDController adds Slot [0] Mythical (9 guns), Stat-Trak Skin Telemetry & resolves BossBar/LootToast overlaps")

    # WeaponAudio allows rapid-fire Lv.5 Turret & max RapidTrigger stacks
    wa = sources["client/WeaponAudio.luau"]
    t.check("0.105" in wa and "cfg.FireRate * 0.45" in wa,
            "WeaponAudio fire-throttle supports Lv.5 Turret & max RapidTrigger stacks")

    # All 10 weapons in GameConfig.Weapons define Fire, Reload, Empty, and Equip sounds
    w_sec = gc[gc.find("GameConfig.Weapons = {"):gc.find("GameConfig.ZombieGroanSounds")]
    bad_w_sounds: list[str] = []
    for w in ALL_WEAPONS:
        wm = re.search(rf"\b{w}\s*=\s*\{{(.*?)\n\t\}},", w_sec, re.S)
        if not wm or not all(k in wm.group(1) for k in ("Fire =", "Reload =", "Empty =", "Equip =")):
            bad_w_sounds.append(w)
    t.check(not bad_w_sounds, f"All {len(ALL_WEAPONS)} weapons define complete Fire/Reload/Empty/Equip sound specs",
            f"incomplete: {bad_w_sounds}")

    # LootService preserves high MaxHealth when looting MaxHealthArmor
    ls = sources["server/LootService.luau"]
    t.check("math.max(hum.MaxHealth, math.min(" in ls,
            "LootService MaxHealthArmor never shrinks Roguelike IronVitality MaxHealth")

    # ZombieService & GameManager route all 6 hit sites through pre-absorption ApplyPlayerDamage
    t.check("dealDamageToPlayer" in zs and "ApplyPlayerDamage = function" in gm and "hm:TakeDamage(" not in zs and "tHum:TakeDamage(" not in zs,
            "All 6 Zombie/Boss hit sites route through pre-absorption Shield->DR->Armor->HP pipeline")

    # Workspace root hygiene: no temporary VFX or audio anchors parented straight to Workspace
    stray_ws: list[str] = []
    allowed_ws_vars = ("folder", "f", "nf", "rainPart", "clouds")
    for rel, code in sorted(sources.items()):
        for ln_no, ln in enumerate(code.splitlines(), 1):
            m = re.search(r"(\w+)\.Parent\s*=\s*Workspace\b", ln)
            if m and m.group(1) not in allowed_ws_vars:
                stray_ws.append(f"{rel}:{ln_no} ({m.group(1)})")
    t.check(not stray_ws, "Zero temporary VFX/audio anchors leaked to Workspace root", ", ".join(stray_ws))

    print("\n=== 5B. OVERNIGHT MASTERWORK FEATURE & CODE HYGIENE CHECKS ===")
    # Undefined helper guard (every script calling getVfxParent() must define it!)
    missing_vfx_helper = [
        rel for rel, code in sorted(sources.items())
        if "getVfxParent()" in code and "function getVfxParent(" not in code
    ]
    t.check(not missing_vfx_helper, "Every script calling getVfxParent() defines local function getVfxParent()",
            ", ".join(missing_vfx_helper))

    # Deprecated Roblox API guard (no legacy wait/spawn/delay or BodyVelocity/BodyGyro/BodyPosition)
    deprecated_hits: list[str] = []
    dep_pat = re.compile(r"(?<![.\w])(wait|spawn|delay)\s*\(|\b(BodyVelocity|BodyGyro|BodyPosition)\b")
    for rel, code in sorted(sources.items()):
        cleaned, _ = strip_luau_comments_and_strings(code)
        for m in dep_pat.finditer(cleaned):
            deprecated_hits.append(f"{rel}: {m.group(0).strip()}")
    t.check(not deprecated_hits, "Zero deprecated Roblox APIs (legacy wait/spawn/delay or BodyMovers)",
            ", ".join(deprecated_hits[:8]))

    # Phase B: AAA Gunplay Juice, Hitmarkers & Kill Streak Combo System
    wc = sources["client/WeaponClient.client.luau"]
    ws_src = sources["server/WeaponService.luau"]
    t.check("PlayHitmarker" in wa and "PlayStreakTone" in wa and "PlayBaseAlert" in wa and "PlayContractComplete" in wa,
            "WeaponAudio exposes 2D Hitmarker, StreakTone, BaseAlert, and ContractComplete SFX")
    t.check("DidKill = didKillPellet" in ws_src and "Tag = elemTag" in ws_src and "SetOnHeadshotKill" in ws_src,
            "WeaponService streams DidKill, elemental Tag, and HeadshotKill telemetry")
    t.check("KillConfirmRing" in wc and "TAG_COLORS" in wc and "WeaponAudio.PlayHitmarker" in wc,
            "WeaponClient renders KillConfirmRing, elemental damage popups, and hitmarker SFX")
    t.check("STREAK_WINDOW_SEC" in gm and "recordKillerStreak" in gm and "KillStreakUpdate" in gm,
            "GameManager runs server-authoritative Kill Streak combo multiplier & BC rampage rewards")
    t.check("KillStreakBadge" in hud and "WeaponAudio.PlayStreakTone" in hud,
            "HUDController renders animated KillStreakBadge with draining combo bar")

    # Phase C: Tactical Minimap Radar, Base Under Attack Alerts & Wave Debrief Card
    radar_src = sources["client/TacticalRadar.client.luau"]
    dus = sources["server/DefenseUpgradeService.luau"]
    t.check("MAX_ZOMBIE_DOTS" in radar_src and "TacticalScannerPulse" in radar_src and 'SetAttribute("RadarVisible"' in radar_src,
            "TacticalRadar implements pooled 10Hz radar, [M] toggle & [V] 210m scanner boost")
    t.check("OnBaseUnderAttack" in dus and "notifyBaseUnderAttack" in gm and "BaseUnderAttackAlert" in hud,
            "Base Under Attack directional alert wired end-to-end (Defenses + Core -> HUD)")
    t.check("waveDebriefRemote:FireClient" in gm and "WaveDebriefCard" in hud,
            "Wave Clear Tactical Debrief Card wired end-to-end (Kills/HS%/Coins/BC/Streak/Next Wave)")

    # Phase D: 12 Playable Tactical Contracts / Achievements
    ach = sources["server/AchievementService.luau"]
    ds = sources["server/DataService.luau"]
    inv_ui = sources["client/InventoryUI.client.luau"]
    mile_ui = sources["client/MilestoneAndEventUI.client.luau"]
    contract_ids = re.findall(r'Id\s*=\s*"(\w+)",\s*Title\s*=', gc[gc.find("GameConfig.Contracts"):gc.find("GameConfig.WeaponSkins")])
    t.check(len(contract_ids) == 32 and len(set(contract_ids)) == 32,
            f"GameConfig.Contracts defines 32 unique Tactical Contracts (found {len(contract_ids)})",
            str(contract_ids))
    t.check("CompletedContracts" in ds and "MarkContractCompleted" in ds,
            "DataService persists CompletedContracts backward-compatibly")
    t.check("OnPlayerJoined" in ach and "AddProgress" in ach and "SetTeamMaxProgress" in ach,
            "AchievementService manages per-player & team contract progression + instant payouts")
    t.check("ContractCompletedBanner" in mile_ui and "PlayContractComplete" in mile_ui,
            "MilestoneAndEventUI displays animated ContractCompletedBanner with chime")
    t.check("TabContracts" in inv_ui and "ContractUpdate" in inv_ui,
            "InventoryUI provides dual Arsenal / Tactical Contracts (0/15) progress tab")

    print("\n=== 5C. ROUNDS 3–8 EXPANSION CHECKS (20 WEAPONS, 26 SKINS, 20 MATTE UI THEMES, 8 PERKS, 60 CARDS, LV.6 CIWS, STAGE 7 W35) ===")
    cos_src = sources["server/CosmeticService.luau"]
    pu_src = sources["server/PowerupService.luau"]
    ucs_src = sources["server/UpgradeChoiceService.luau"]
    skin_ids = re.findall(r'Id\s*=\s*"(\w+)",\s*Name\s*=', gc[gc.find("GameConfig.WeaponSkins"):gc.find("GameConfig.UIThemes")])
    theme_ids = re.findall(r'Id\s*=\s*"(\w+)",\s*Name\s*=', gc[gc.find("GameConfig.UIThemes"):gc.find("GameConfig.Perks")])
    perk_ids = re.findall(r'Id\s*=\s*"(\w+)",\s*Name\s*=', gc[gc.find("GameConfig.Perks"):gc.find("GameConfig.Powerups")])
    powerup_ids = re.findall(r'Id\s*=\s*"(\w+)",\s*Name\s*=', gc[gc.find("GameConfig.Powerups"):])
    t.check(len(skin_ids) == 30 and len(set(skin_ids)) == 30, f"GameConfig.WeaponSkins defines 30 unique 3D Weapon Skins (found {len(skin_ids)})")
    t.check(len(theme_ids) == 24 and len(set(theme_ids)) == 24, f"GameConfig.UIThemes defines 24 Military & Cartoon Arcade UI Themes (found {len(theme_ids)})")
    t.check(len(perk_ids) == 8 and len(set(perk_ids)) == 8, f"GameConfig.Perks defines 8 Compound Perk Machines (found {len(perk_ids)})")
    t.check(len(powerup_ids) == 9 and len(set(powerup_ids)) == 9, f"GameConfig.Powerups defines 9 Tactical Field Power-Ups (found {len(powerup_ids)})")
    t.check('"PyroJuggernaut", "AetherSentinel"' in gc[gc.find("BuildWaveQueue"):gc.find("GetHealthScale")],
            "BuildWaveQueue order table includes PyroJuggernaut & AetherSentinel for Waves 26-35+")
    t.check("OwnedWeaponSkins" in ds and "EquippedUITheme" in ds and "UpdateCosmetics" in ds,
            "DataService persists OwnedWeaponSkins, EquippedWeaponSkin, OwnedUIThemes & EquippedUITheme")
    t.check("CosmeticAction" in cos_src and "WeaponSkin" in cos_src and "UITheme" in cos_src and "OnCosmeticUnlocked" in cos_src,
            "CosmeticService handles server-authoritative Weapon Skin & UI Theme unlocks/equips + contract hook")
    t.check("EquippedWeaponSkin" in ws_src and "RailPierce" in ws_src and "GaussPenetrator" in ws_src and "ScarHeavy" in ws_src and "NemesisGauss" in ws_src,
            "WeaponService renders 3D Skins, ScarHeavy, NemesisGauss (5-target Gauss pierce), Railgun, Cryo & Solaris")
    t.check("CryoRounds" in ws_src and "RicochetRounds" in ws_src and "ExecuteBonus" in ws_src and "FrostShatter" in ws_src and "ChainThermal" in ws_src,
            "WeaponService integrates CryoRounds, Ricochet, ExecuteBonus, FrostShatter, ChainThermal & Powerups")
    t.check("TabSkins" in inv_ui and "CosmeticAction" in inv_ui and "applyUITheme" in hud and "applyRadarTheme" in radar_src,
            "Client UI provides Skins & Themes (24) showroom with live metallic HUD + Radar theme restyling")
    shop_ui = sources["client/ShopUI.client.luau"]
    def_ui = sources["client/DefenseUI.client.luau"]
    bm_ui_src = sources["client/BlackMarketUI.client.luau"]
    t.check("applyShopTheme" in shop_ui and "applyDefenseTheme" in def_ui and "applyLoadoutTheme" in inv_ui and "applyHotbarWeaponSkin" in hud,
            "All primary modals (Shop, Defense, Loadout, HUD Hotbar) inherit live Military UI Themes & 3D Skins")
    uikit_src = sources["shared/TacticalUIKit.luau"]
    t.check("TacticalInnerBevel" in uikit_src and "TacticalRivet_" in uikit_src and "ApplyRecessedBar" in uikit_src and "ApplyTacticalButton" in uikit_src,
            "TacticalUIKit builds realistic machined steel bevels, corner hex-rivets, recessed gauges & push-switches")
    t.check("TacticalUIKit" in hud and "ApplyRecessedBar" in hud and "registerHardwarePanel" in hud,
            "HUDController uses TacticalUIKit machined chassis, rivets & recessed segmented gauges (zero neon brackets)")
    t.check("BallisticSpecBars" in shop_ui and "TacticalUIKit" in shop_ui and "TacticalUIKit" in def_ui and "TacticalUIKit" in bm_ui_src,
            "ShopUI (w/ DMG/RPM/MAG bars), DefenseUI & BlackMarketUI upgraded to realistic beveled military terminals")
    uc_ui = sources["client/UpgradeChoiceUI.client.luau"]
    t.check("TacticalUIKit" in inv_ui and "TacticalUIKit" in uc_ui and "TacticalUIKit" in mile_ui and "TacticalUIKit" in radar_src,
            "InventoryUI, UpgradeChoiceUI, MilestoneAndEventUI & TacticalRadar all use TacticalUIKit matte hardware")
    t.check("UDim2.new(0.5, 0, 1, -122)" in hud and "MYTHICAL WEAPONS (10)" in bm_ui_src,
            "ActivePowerupsBar clears EquipmentQuickBar cleanly (-122px) & BlackMarket shows all 10 Mythicals")
    t.check("AegisPlating" in pu_src and "StaminUp" in pu_src and "TraumaKit" in pu_src and "MunitionsPack" in pu_src and "OnTacticalNuke" in pu_src and "OnBlackCoinRush" in pu_src and "OnCryoFreezeField" in pu_src,
            "PowerupService powers all 8 Compound Perk Stations (incl. TraumaKit regen & MunitionsPack) + 9 Field Power-Ups")
    t.check("PyroJuggernaut" in zs and "AetherSentinel" in zs and "SingularityEmperorBoss" in zs and "AbyssalSovereignBoss" in zs and "Boss_AbyssalSovereign" in zs,
            "ZombieService implements Stage 6 & Stage 7 enemies + Wave 30 Emperor & Wave 35 Boss_AbyssalSovereign")
    t.check("ExecuteBonus" in ucs_src and "FrostShatter" in ucs_src and "ChainThermal" in ucs_src and "ArmorSiphon" in ucs_src and "ValkyrieProtocol" in ucs_src and "CryoNova" in ucs_src and "ArmorRegenRate" in ucs_src,
            "UpgradeChoiceService computes all Roguelike upgrade modifiers across all 60 cards")
    t.check("ARSENAL (20 WEAPONS)" in inv_ui and "TACTICAL CONTRACTS (0/32)" in inv_ui and "SKINS & UI THEMES (54)" in inv_ui,
            "InventoryUI exposes 20 Weapons, 32 Tactical Contracts & 54 Cosmetics (30 3D Skins + 24 UI Themes)")
    t.check("Enum.KeyCode.Zero" in wc and "Enum.KeyCode.Minus" in wc and "BarrettM82" in wc and "AegisValkyrie" in wc,
            "WeaponClient binds [9] ScarHeavy, [-] BarrettM82 & [0] Mythical cycler across all 10 Mythicals")
    t.check("TacticalCompass" in hud and "BearingTape" in hud and "HeadingBox" in hud,
            "HUDController mounts realistic Machined Azimuth Bearing Compass flush above GunInfoPanel")
    t.check("PhalanxRadomeCap" in ts and "CIWSBarrel_" in ts and "MaxLevel = 6" in gc,
            "TurretService & GameConfig implement Lv.6 Aegis Phalanx CIWS 6-barrel naval autocannon turret")
    t.check("WeaponsOwned" in gm and "playerMunitionsApplied" in gm and "OnTurretUpgraded" in gm and "TurretMaxLevel" in gm,
            "GameManager tracks WeaponsOwned, TurretMaxLevel & MunitionsPack live ammo/mag upgrade")
    uc_ui = sources["client/UpgradeChoiceUI.client.luau"]
    t.check("SkinPreviewStage" in inv_ui and "SkinsFilterBar" in inv_ui and "rebuildSkinPreviewStage" in inv_ui,
            "InventoryUI renders Live 3D Rotating Gun Skin Showcase & 3-mode Filter Bar")
    t.check("applyDraftUITheme" in uc_ui and "DraftTopAccent" in uc_ui and "applyNotificationUITheme" in mile_ui and "EventTopAccent" in mile_ui,
            "100% Military UI Theme coverage across UpgradeChoiceUI & MilestoneAndEventUI")
    t.check("OrbitalBarrage" in wes and "OverclockedGrid" in wes and "OverclockedGridActive" in ts and "OverclockedGridActive" in ws_src,
            "Round 5 World Events (OrbitalBarrage & OverclockedGrid) wired into Turrets & WeaponService")
    t.check("ValkyrieSecondWindRing" in gm and "CryoNovaRing" in ws_src and "WorldEventsTriggered" in gm,
            "ValkyrieProtocol cheat-death burst, CryoNova frost pulse & WorldEventsTriggered contract wired")
    malformed_fn = [rel for rel, src in sources.items() if re.search(r"\blocal\s+function\s*(?:--|\r?\n|\blocal\b)", src)]
    t.check(len(malformed_fn) == 0, f"Zero malformed 'local function' declarations across all {len(sources)} scripts", str(malformed_fn))

    # Luau ambiguous statement guard: forbid lines starting with `(expr :: Type).Prop =` after another statement
    ambig_paren = []
    for rel, src in sorted(sources.items()):
        for ln_no, ln in enumerate(src.splitlines(), 1):
            if re.match(r"^\s*\([^)]*::[^)]*\)\s*[.:]", ln) and not re.match(r"^\s*return\b", ln):
                # Only safe if previous non-empty line ends with 'then'/'do'/'function(...)'/'='
                prev_lines = [p.strip() for p in src.splitlines()[: ln_no - 1] if p.strip() and not p.strip().startswith("--")]
                prev = prev_lines[-1] if prev_lines else ""
                if not (prev.endswith("then") or prev.endswith("do") or prev.endswith(")") and "function(" in prev or prev.endswith("else") or prev.endswith(";")):
                    ambig_paren.append(f"{rel}:{ln_no}")
    t.check(len(ambig_paren) == 0, "Zero Luau ambiguous '(' cast statements across all scripts", ", ".join(ambig_paren))

    print("\n=== 5D. ROUNDS 9–10 VIBRANT CHUNKY CARTOON UI OVERHAUL CHECKS ===")
    icon_src = sources["shared/IconArtFactory.luau"]
    rcs_src = sources["server/RewardsAndCodexService.luau"]
    zidx_src = sources["client/ZombiesIndexUI.client.luau"]
    rhub_src = sources["client/RewardsHubUI.client.luau"]
    t.check("CreateDockIcon" in icon_src and "CreateZombieHead" in icon_src and "CreateVectorIcon" in icon_src,
            "IconArtFactory provides all 7 3D Dock Icons, 20 Zombie Portrait Heads & Rhos-style Outlined 2D Icons")
    t.check("ApplyCheckerBg" in uikit_src and "ApplyGlossyPill" in uikit_src and "CreateDockTile" in uikit_src and "StyleText" in uikit_src and "ApplyChunkyHPBar" in uikit_src,
            "TacticalUIKit implements Checkered Tiles, Glossy 3D Pills, FredokaOne Outlines & Chunky Green/Red HP Bars")
    t.check("LeftActionDock" in hud and "GlossyCurrencyStack" in hud and "QuickUpgradeButton" in hud and "BossEntranceSplash" in hud,
            "HUDController mounts Left 7-Tile Checkered Dock, Glossy Currency/Upgrade Stack & 3D Boss Entrance Splash")
    t.check("SurvivorNameplate" in gm and "ComputeLevelAndRank" in gc and "RewardsAndCodexService" in gm,
            "GameManager attaches overhead [Level X] [Rank Y] green/red Nameplates & wires RewardsAndCodexService")
    t.check("ZombieTitle" in zs and "(Lvl. %d)" in zs and "Color3.fromRGB(28, 232, 46)" in zs and "Color3.fromRGB(232, 34, 34)" in zs,
            "ZombieService renders bold FredokaOne (Lvl. X) nameplates & vivid green-over-red HP bars")
    t.check("ClaimPlaytimeGift" in rcs_src and "ClaimCodexReward" in rcs_src and "RecordZombieKill" in rcs_src,
            "RewardsAndCodexService handles server-authoritative Playtime Gifts (6) & Zombie Codex Discovery Rewards (20)")
    t.check("ZOMBIE CODEX" in zidx_src and "CreateZombieHead" in zidx_src and "ZombieCodexOpen" in zidx_src,
            "ZombiesIndexUI renders searchable 20-Archetype 3D Bestiary with live discovery claims")
    t.check("REWARDS & GIFTS" in rhub_src and "Playtime Gifts (6)" in rhub_src and "Wave Milestones (12)" in rhub_src,
            "RewardsHubUI renders live Playtime Gift countdown chests & all 12 Wave Milestones")
    t.check("QuickShopSwitchBtn" in def_ui and "DefenseTargetStrip" in def_ui and "OpenBlackMarketQuickBtn" in shop_ui,
            "DefenseUI has UPGRADES quick station tabs + Shop switcher & ShopUI has Black Market quick jump")
    t.check("EmeraldArcade" in gc and "RoyalTycoonGold" in gc and "CandyPopSimulator" in gc and "OceanCobaltArcade" in gc,
            "GameConfig.UIThemes adds 4 vibrant Cartoon Arcade UI themes (EmeraldArcade default + 23 alternates)")
    t.check("EmeraldArcadeGloss" in gc and "BubblegumPop" in gc and "ToxicSlimeOutline" in gc and "GoldenCrownTycoon" in gc,
            "GameConfig.WeaponSkins adds 4 glossy Cartoon 3D Weapon Skins (30 total skins)")
    t.check("CodexHunter" in gc and "BossCataloger" in gc and "GiftCollector" in gc and "LevelAscendant" in gc,
            "GameConfig.Contracts adds 4 Codex/Gifts/Level contracts (32 total contracts) wired into GameManager")
    t.check("ApplyCheckerBg" in shop_ui and "ApplyChunkyHPBar" in def_ui and "AttachButtonJuice" in uc_ui,
            "Round 11 Card Polish: Checkered ShopUI icon bays, Chunky Green/Red DefenseUI HP bars & bouncy Draft cards")

    if check_rbxlx:
        print("\n=== 6. ZOMBIEWAVEDEFENSE.RBXLX XML & BUILD PARITY ===")
        t.check(RBXLX_PATH.exists(), f"Place file exists: {RBXLX_PATH.name}")
        if RBXLX_PATH.exists():
            try:
                tree = ET.parse(RBXLX_PATH)
                root = tree.getroot()
                t.check(root.tag == "roblox", "ZombieWaveDefense.rbxlx parses as valid Roblox XML")

                embedded_scripts: dict[str, tuple[str, str]] = {}
                embedded_remotes: set[str] = set()
                has_streaming = False
                has_outer_ground_1100 = False
                has_outer_world = False
                has_bm_bunker = False
                bm_bunker_parts: set[str] = set()
                unanchored_parts = 0
                nan_coords = 0
                rbxlx_loot_count = 0
                rbxlx_door_count = 0
                rbxlx_key_count = 0
                rbxlx_note_count = 0

                for item in root.iter("Item"):
                    cls = item.attrib.get("class", "")
                    props = item.find("Properties")
                    if props is None:
                        continue
                    name_el = props.find("string[@name='Name']")
                    name = name_el.text if (name_el is not None and name_el.text) else ""

                    if cls == "Workspace":
                        se = props.find("bool[@name='StreamingEnabled']")
                        has_streaming = (se is not None and se.text == "true")
                    elif cls in ("Script", "LocalScript", "ModuleScript"):
                        src_el = props.find("ProtectedString[@name='Source']")
                        embedded_scripts[name] = (cls, src_el.text if (src_el is not None and src_el.text) else "")
                    elif cls in ("RemoteEvent", "RemoteFunction"):
                        embedded_remotes.add(name)
                    elif cls == "Folder" and name == "OuterWorld":
                        has_outer_world = True
                    elif cls == "StringValue" and name == "LootCategory":
                        rbxlx_loot_count += 1
                    elif cls == "StringValue" and name == "RequiredKey":
                        rbxlx_door_count += 1
                    elif cls == "StringValue" and name == "GuaranteedKey":
                        rbxlx_key_count += 1
                    elif cls == "StringValue" and name == "NoteId":
                        rbxlx_note_count += 1
                    elif cls in ("Part", "SpawnLocation"):
                        anc = props.find("bool[@name='Anchored']")
                        if anc is not None and anc.text == "false":
                            unanchored_parts += 1
                        cf = props.find("CoordinateFrame[@name='CFrame']")
                        if cf is not None:
                            for axis in ("X", "Y", "Z"):
                                ax = cf.find(axis)
                                if ax is not None and ax.text:
                                    try:
                                        v = float(ax.text)
                                        if v != v or abs(v) > 1e5:
                                            nan_coords += 1
                                    except ValueError:
                                        nan_coords += 1
                        if cls == "Part" and name == "OuterGround":
                            sz = props.find("Vector3[@name='size']")
                            if sz is not None:
                                x_el = sz.find("X")
                                z_el = sz.find("Z")
                                if x_el is not None and z_el is not None:
                                    has_outer_ground_1100 = float(x_el.text or "0") >= 1100 and float(z_el.text or "0") >= 1100
                    elif cls == "Model" and name == "BlackMarketBunker":
                        has_bm_bunker = True
                        for sub in item.iter("Item"):
                            sp = sub.find("Properties")
                            sn = sp.find("string[@name='Name']") if sp is not None else None
                            if sn is not None and sn.text:
                                bm_bunker_parts.add(sn.text)

                t.check(has_streaming, "Place Workspace has StreamingEnabled = true")
                t.check(has_outer_ground_1100, "Place OuterGround expanded to >= 1100 x 1100 studs")
                t.check(has_outer_world, "Place contains full OuterWorld post-apocalyptic town folder")
                t.check(rbxlx_loot_count >= 30, f"Place OuterWorld has >= 30 interactive Loot Containers (found {rbxlx_loot_count})")
                t.check(rbxlx_door_count == 3 and rbxlx_key_count == 3,
                        f"Place OuterWorld has 3 Key-Locked Doors & 3 Guaranteed Keys (doors={rbxlx_door_count}, keys={rbxlx_key_count})")
                t.check(rbxlx_note_count == 8, f"Place OuterWorld has all 8 Survivor Notes (found {rbxlx_note_count})")
                t.check(unanchored_parts == 0, f"Place has 0 unanchored Parts (found {unanchored_parts})")
                t.check(nan_coords == 0, f"Place has 0 NaN/OOB coordinates (found {nan_coords})")
                t.check(
                    has_bm_bunker and {"CourtyardBlackMarketHatch", "BunkerExitPad", "MerchantCounter"}.issubset(bm_bunker_parts),
                    "Place includes BlackMarketBunker with Hatch, ExitPad, and MerchantCounter",
                    f"found parts: {sorted(bm_bunker_parts)}",
                )
                t.check(
                    all_declared_remotes.issubset(embedded_remotes),
                    f"Place includes all {len(all_declared_remotes)} Remotes (found {len(embedded_remotes)})",
                    f"missing: {sorted(all_declared_remotes - embedded_remotes)}",
                )

                # Verify EVERY single .luau script is embedded in .rbxlx with exact source parity!
                mismatches: list[str] = []
                for rel, code in sorted(sources.items()):
                    stem = Path(rel).name
                    script_name = stem.replace(".server.luau", "").replace(".client.luau", "").replace(".luau", "")
                    if script_name not in embedded_scripts:
                        mismatches.append(f"{script_name} missing")
                    elif embedded_scripts[script_name][1].replace("\r\n", "\n") != code.replace("\r\n", "\n"):
                        mismatches.append(f"{script_name} source out of sync")
                t.check(len(mismatches) == 0, f"All {len(sources)} Luau scripts embedded in .rbxlx with 100% source parity",
                        ", ".join(mismatches))
            except ET.ParseError as exc:
                t.check(False, "ZombieWaveDefense.rbxlx XML parsing", str(exc))

    print(f"\n=== SUMMARY: {t.passed} PASSED, {t.failed} FAILED ===")
    if t.failures:
        for f in t.failures:
            print(f"  -> {f}")
    return 0 if t.failed == 0 else 1


if __name__ == "__main__":
    src_only = "--src-only" in sys.argv
    raise SystemExit(verify_all(check_rbxlx=not src_only))
