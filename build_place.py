"""
build_place.py
Generates `ZombieWaveDefense.rbxlx` — a ready-to-open Roblox Studio XML place file
combining the expanded Last Light: Zombie Courtyard arena, Underground Black Market Bunker,
atmospheric overcast Lighting, all 32 Remotes, and all 28 Luau scripts in `src/`.

Usage:
    python build_place.py
"""

from __future__ import annotations

import math
import random
from pathlib import Path
from xml.sax.saxutils import escape as xml_escape

ROOT_DIR = Path(__file__).resolve().parent
SRC_DIR = ROOT_DIR / "src"
OUTPUT_FILE = ROOT_DIR / "ZombieWaveDefense.rbxlx"

# Verified Roblox Enum.Material numeric token IDs
MATERIAL = {
    "Plastic": 256,
    "SmoothPlastic": 272,
    "Neon": 288,
    "Wood": 512,
    "WoodPlanks": 528,
    "Slate": 800,
    "Concrete": 816,
    "Cobblestone": 880,
    "CorrodedMetal": 1040,
    "DiamondPlate": 1056,
    "Metal": 1088,
    "Grass": 1280,
    "Fabric": 1312,
    "Asphalt": 1376,
    "Glass": 1568,
    "ForceField": 1584,
}

# Enum.PartType numeric token IDs
SHAPE = {
    "Ball": 0,
    "Block": 1,
    "Cylinder": 2,
}


class RbxlxBuilder:
    def __init__(self) -> None:
        self._ref_counter = 0

    def next_ref(self) -> str:
        self._ref_counter += 1
        return f"RBX{self._ref_counter:06d}"

    @staticmethod
    def color3uint8(r: int, g: int, b: int) -> int:
        return (0xFF << 24) | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF)

    @staticmethod
    def cdata(text: str) -> str:
        # Safely split any accidental CDATA terminator sequence
        safe = text.replace("]]>", "]]]]><![CDATA[>")
        return f"<![CDATA[{safe}]]>"

    @staticmethod
    def rotation_matrix(rx_deg: float = 0.0, ry_deg: float = 0.0, rz_deg: float = 0.0) -> tuple[float, ...]:
        """Builds a standard XYZ Euler 3x3 rotation matrix (R00..R22)."""
        rx = math.radians(rx_deg)
        ry = math.radians(ry_deg)
        rz = math.radians(rz_deg)

        cx, sx = math.cos(rx), math.sin(rx)
        cy, sy = math.cos(ry), math.sin(ry)
        cz, sz = math.cos(rz), math.sin(rz)

        # R = Rx * Ry * Rz
        r00 = cy * cz
        r01 = -cy * sz
        r02 = sy

        r10 = sx * sy * cz + cx * sz
        r11 = -sx * sy * sz + cx * cz
        r12 = -sx * cy

        r20 = -cx * sy * cz + sx * sz
        r21 = cx * sy * sz + sx * cz
        r22 = cx * cy

        return (r00, r01, r02, r10, r11, r12, r20, r21, r22)

    def prop_string(self, name: str, value: str) -> str:
        return f'<string name="{name}">{xml_escape(value)}</string>'

    def prop_bool(self, name: str, value: bool) -> str:
        return f'<bool name="{name}">{"true" if value else "false"}</bool>'

    def prop_int(self, name: str, value: int) -> str:
        return f'<int name="{name}">{value}</int>'

    def prop_float(self, name: str, value: float) -> str:
        return f'<float name="{name}">{value:.6g}</float>'

    def prop_token(self, name: str, value: int) -> str:
        return f'<token name="{name}">{value}</token>'

    def prop_color3(self, name: str, r: int, g: int, b: int) -> str:
        return (
            f'<Color3 name="{name}">'
            f"<R>{r / 255.0:.6f}</R><G>{g / 255.0:.6f}</G><B>{b / 255.0:.6f}</B>"
            f"</Color3>"
        )

    def prop_color3uint8(self, name: str, r: int, g: int, b: int) -> str:
        return f'<Color3uint8 name="{name}">{self.color3uint8(r, g, b)}</Color3uint8>'

    def prop_vector3(self, name: str, x: float, y: float, z: float) -> str:
        return f'<Vector3 name="{name}"><X>{x:.6g}</X><Y>{y:.6g}</Y><Z>{z:.6g}</Z></Vector3>'

    def prop_cframe(
        self,
        name: str,
        x: float,
        y: float,
        z: float,
        rot: tuple[float, float, float] = (0.0, 0.0, 0.0),
    ) -> str:
        r00, r01, r02, r10, r11, r12, r20, r21, r22 = self.rotation_matrix(*rot)
        return (
            f'<CoordinateFrame name="{name}">'
            f"<X>{x:.6g}</X><Y>{y:.6g}</Y><Z>{z:.6g}</Z>"
            f"<R00>{r00:.6f}</R00><R01>{r01:.6f}</R01><R02>{r02:.6f}</R02>"
            f"<R10>{r10:.6f}</R10><R11>{r11:.6f}</R11><R12>{r12:.6f}</R12>"
            f"<R20>{r20:.6f}</R20><R21>{r21:.6f}</R21><R22>{r22:.6f}</R22>"
            f"</CoordinateFrame>"
        )

    def item(self, cls: str, props: list[str], children: list[str] | None = None) -> str:
        ref = self.next_ref()
        props_xml = "\n".join(props)
        children_xml = "\n".join(children or [])
        return (
            f'<Item class="{cls}" referent="{ref}">\n'
            f"<Properties>\n{props_xml}\n</Properties>\n"
            f"{children_xml}\n"
            f"</Item>"
        )

    def folder(self, name: str, children: list[str]) -> str:
        return self.item("Folder", [self.prop_string("Name", name)], children)

    def model(self, name: str, children: list[str]) -> str:
        return self.item("Model", [self.prop_string("Name", name)], children)

    def string_val(self, name: str, value: str) -> str:
        return self.item("StringValue", [self.prop_string("Name", name), self.prop_string("Value", value)])

    def bool_val(self, name: str, value: bool) -> str:
        return self.item("BoolValue", [self.prop_string("Name", name), self.prop_bool("Value", value)])

    def script_item(self, cls: str, name: str, source_path: Path) -> str:
        source = source_path.read_text(encoding="utf-8")
        props = [
            self.prop_string("Name", name),
            f'<ProtectedString name="Source">{self.cdata(source)}</ProtectedString>',
        ]
        if cls in ("Script", "LocalScript"):
            props.append(self.prop_bool("Disabled", False))
        return self.item(cls, props)

    def point_light(
        self,
        color: tuple[int, int, int],
        brightness: float = 2.0,
        light_range: float = 36.0,
        shadows: bool = True,
        name: str = "PointLight",
    ) -> str:
        return self.item(
            "PointLight",
            [
                self.prop_string("Name", name),
                self.prop_bool("Enabled", True),
                self.prop_float("Brightness", brightness),
                self.prop_float("Range", light_range),
                self.prop_bool("Shadows", shadows),
                self.prop_color3("Color", *color),
            ],
        )

    def part(
        self,
        name: str,
        size: tuple[float, float, float],
        pos: tuple[float, float, float],
        color: tuple[int, int, int],
        material: str = "Concrete",
        rot: tuple[float, float, float] = (0.0, 0.0, 0.0),
        shape: str = "Block",
        anchored: bool = True,
        can_collide: bool = True,
        cast_shadow: bool = True,
        transparency: float = 0.0,
        children: list[str] | None = None,
        cls: str = "Part",
        extra_props: list[str] | None = None,
    ) -> str:
        props = [
            self.prop_string("Name", name),
            self.prop_bool("Anchored", anchored),
            self.prop_bool("CanCollide", can_collide),
            self.prop_bool("CastShadow", cast_shadow),
            self.prop_cframe("CFrame", pos[0], pos[1], pos[2], rot),
            self.prop_color3uint8("Color3uint8", *color),
            self.prop_token("Material", MATERIAL[material]),
            self.prop_float("Reflectance", 0.0),
            self.prop_vector3("size", size[0], size[1], size[2]),
            self.prop_token("shape", SHAPE[shape]),
            self.prop_token("TopSurface", 0),
            self.prop_token("BottomSurface", 0),
            self.prop_float("Transparency", transparency),
        ]
        if extra_props:
            props.extend(extra_props)
        return self.item(cls, props, children)


def build_courtyard_arena(b: RbxlxBuilder) -> list[str]:
    """Constructs the moody Zombie Apocalypse Courtyard map inside Workspace."""
    workspace_children: list[str] = []

    # ------------------------------------------------------------------
    # 1. GROUND, EXPANDED COURTYARD & WIDE CENTRAL PLAYER BASE
    # ------------------------------------------------------------------
    ground_parts: list[str] = [
        # Expanded 1,100 x 1,100 post-apocalyptic grass outer world terrain pad
        b.part("OuterGround", (1100, 2, 1100), (0, -1, 0), (62, 78, 52), "Grass"),
        # Main inner courtyard cobblestone floor (expands dynamically 156 -> 260 across Waves 1-5)
        b.part("CourtyardFloor", (156, 0.4, 156), (0, 0.2, 0), (58, 62, 68), "Cobblestone"),
        # Crosswalk asphalt approach lanes from N/S/E/W gates toward the Player Base
        b.part("Lane_NS", (18, 0.44, 156), (0, 0.22, 0), (42, 46, 52), "Asphalt"),
        b.part("Lane_EW", (156, 0.44, 18), (0, 0.22, 0), (42, 46, 52), "Asphalt"),
        # Significantly widened Central Player Base (48x48 outer terrace, 38x38 inner command deck)
        b.part("CentralPlazaBase", (48, 0.7, 48), (0, 0.35, 0), (66, 72, 82), "Concrete"),
        b.part("CentralPlazaInner", (38, 0.85, 38), (0, 0.425, 0), (50, 56, 66), "Slate"),
        # Smooth low entry thresholds on all 4 sides connecting lanes to the raised player base
        b.part("BaseThreshold_N", (18, 0.48, 2.8), (0, 0.24, -25.4), (58, 64, 74), "Concrete"),
        b.part("BaseThreshold_S", (18, 0.48, 2.8), (0, 0.24, 25.4), (58, 64, 74), "Concrete"),
        b.part("BaseThreshold_E", (2.8, 0.48, 18), (25.4, 0.24, 0), (58, 64, 74), "Concrete"),
        b.part("BaseThreshold_W", (2.8, 0.48, 18), (-25.4, 0.24, 0), (58, 64, 74), "Concrete"),
        # Glowing cyan neon safety trim strips framing the widened inner deck (+/-19)
        b.part("PlazaTrim_N", (38, 0.14, 0.35), (0, 0.89, -19), (45, 210, 245), "Neon", can_collide=False),
        b.part("PlazaTrim_S", (38, 0.14, 0.35), (0, 0.89, 19), (45, 210, 245), "Neon", can_collide=False),
        b.part("PlazaTrim_E", (0.35, 0.14, 38), (19, 0.89, 0), (45, 210, 245), "Neon", can_collide=False),
        b.part("PlazaTrim_W", (0.35, 0.14, 38), (-19, 0.89, 0), (45, 210, 245), "Neon", can_collide=False),
    ]
    # Tactical low concrete corner bollards framing the 4 entrances of the widened Player Base
    bollard_coords = [
        (-11.5, -23.0), (11.5, -23.0),
        (-11.5, 23.0), (11.5, 23.0),
        (-23.0, -11.5), (-23.0, 11.5),
        (23.0, -11.5), (23.0, 11.5),
    ]
    for b_idx, (bx, bz) in enumerate(bollard_coords, start=1):
        ground_parts.append(b.part(f"BaseBollard_{b_idx}", (1.6, 2.2, 1.6), (bx, 1.8, bz), (54, 60, 70), "Metal"))
        ground_parts.append(b.part(f"BaseBollardCap_{b_idx}", (1.7, 0.22, 1.7), (bx, 2.95, bz), (45, 210, 245), "Neon", can_collide=False))

    workspace_children.append(b.folder("ArenaGround", ground_parts))

    # ------------------------------------------------------------------
    # 2. CENTRAL POWER CORE (DEFEND OBJECTIVE)
    # ------------------------------------------------------------------
    core_parts: list[str] = [
        b.part("PedestalBase", (8.5, 1.4, 8.5), (0, 1.55, 0), (46, 52, 64), "Metal"),
        b.part("PedestalMid", (6.0, 1.4, 6.0), (0, 2.75, 0), (64, 72, 86), "Metal"),
        b.part("EmitterRing", (5.2, 0.45, 5.2), (0, 3.6, 0), (45, 225, 255), "Neon"),
        # Floating glowing CorePart (animated & colored dynamically by GameManager)
        b.part(
            "CorePart",
            (4.2, 4.2, 4.2),
            (0, 6.45, 0),
            (50, 230, 255),
            "Neon",
            rot=(20, 45, 20),
            children=[b.point_light((55, 230, 255), brightness=2.8, light_range=46.0, shadows=True)],
        ),
    ]
    # 4 armored corner pylons protecting the core emitter
    for dx, dz in ((-4.2, -4.2), (4.2, -4.2), (-4.2, 4.2), (4.2, 4.2)):
        core_parts.append(b.part("CorePylon", (1.2, 4.4, 1.2), (dx, 3.05, dz), (52, 58, 70), "Metal"))
        core_parts.append(b.part("PylonCap", (1.35, 0.35, 1.35), (dx, 5.35, dz), (45, 225, 255), "Neon"))

    workspace_children.append(b.model("PowerCore", core_parts))

    # ------------------------------------------------------------------
    # 3. PERIMETER WALLS & 4 BREACHED GATES (N, S, E, W) AT +/-78
    # ------------------------------------------------------------------
    wall_parts: list[str] = []
    wall_h = 14.0
    wall_t = 3.5
    seg_len = 67.0  # Leaves a 22-stud breach opening in the middle of each 156-stud side
    seg_offset = 44.5

    # North & South walls (each split into Left and Right segments around X=0 gate)
    for side, z in (("North", -78.0), ("South", 78.0)):
        wall_parts.append(b.part(f"Wall_{side}_W", (seg_len, wall_h, wall_t), (-seg_offset, wall_h / 2, z), (76, 78, 82), "Concrete"))
        wall_parts.append(b.part(f"Wall_{side}_E", (seg_len, wall_h, wall_t), (seg_offset, wall_h / 2, z), (76, 78, 82), "Concrete"))
        # Coping ledges
        wall_parts.append(b.part(f"Coping_{side}_W", (seg_len + 0.5, 1.0, wall_t + 0.8), (-seg_offset, wall_h + 0.4, z), (56, 58, 64), "Slate"))
        wall_parts.append(b.part(f"Coping_{side}_E", (seg_len + 0.5, 1.0, wall_t + 0.8), (seg_offset, wall_h + 0.4, z), (56, 58, 64), "Slate"))
        # Breach gate pillars & overhead lintel with red warning beacon
        wall_parts.append(b.part(f"GatePost_{side}_L", (2.4, wall_h + 2.0, 4.4), (-12, (wall_h + 2.0) / 2, z), (52, 54, 58), "Metal"))
        wall_parts.append(b.part(f"GatePost_{side}_R", (2.4, wall_h + 2.0, 4.4), (12, (wall_h + 2.0) / 2, z), (52, 54, 58), "Metal"))
        wall_parts.append(b.part(f"GateLintel_{side}", (26.5, 2.2, 4.4), (0, wall_h + 1.0, z), (54, 56, 62), "Metal"))
        wall_parts.append(
            b.part(
                f"BreachBeacon_{side}",
                (3.4, 0.7, 0.7),
                (0, wall_h - 0.5, z + (2.3 if side == "North" else -2.3)),
                (255, 55, 55),
                "Neon",
                children=[b.point_light((255, 55, 55), brightness=2.2, light_range=30.0, shadows=False)],
            )
        )
        # Broken overhead wooden planks (visual flair, high enough zombies walk cleanly under)
        wall_parts.append(b.part(f"BrokenPlank_{side}_1", (10.5, 0.7, 0.4), (-5.5, 11.8, z), (108, 82, 56), "WoodPlanks", rot=(0, 0, -14), can_collide=False))
        wall_parts.append(b.part(f"BrokenPlank_{side}_2", (9.5, 0.7, 0.4), (6.0, 12.2, z), (98, 74, 50), "WoodPlanks", rot=(0, 0, 11), can_collide=False))

    # East & West walls (each split around Z=0 gate)
    for side, x in (("East", 78.0), ("West", -78.0)):
        wall_parts.append(b.part(f"Wall_{side}_N", (wall_t, wall_h, seg_len), (x, wall_h / 2, -seg_offset), (76, 78, 82), "Concrete"))
        wall_parts.append(b.part(f"Wall_{side}_S", (wall_t, wall_h, seg_len), (x, wall_h / 2, seg_offset), (76, 78, 82), "Concrete"))
        wall_parts.append(b.part(f"Coping_{side}_N", (wall_t + 0.8, 1.0, seg_len + 0.5), (x, wall_h + 0.4, -seg_offset), (56, 58, 64), "Slate"))
        wall_parts.append(b.part(f"Coping_{side}_S", (wall_t + 0.8, 1.0, seg_len + 0.5), (x, wall_h + 0.4, seg_offset), (56, 58, 64), "Slate"))
        wall_parts.append(b.part(f"GatePost_{side}_N", (4.4, wall_h + 2.0, 2.4), (x, (wall_h + 2.0) / 2, -12), (52, 54, 58), "Metal"))
        wall_parts.append(b.part(f"GatePost_{side}_S", (4.4, wall_h + 2.0, 2.4), (x, (wall_h + 2.0) / 2, 12), (52, 54, 58), "Metal"))
        wall_parts.append(b.part(f"GateLintel_{side}", (4.4, 2.2, 26.5), (x, wall_h + 1.0, 0), (54, 56, 62), "Metal"))
        wall_parts.append(
            b.part(
                f"BreachBeacon_{side}",
                (0.7, 0.7, 3.4),
                (x + (-2.3 if side == "East" else 2.3), wall_h - 0.5, 0),
                (255, 55, 55),
                "Neon",
                children=[b.point_light((255, 55, 55), brightness=2.2, light_range=30.0, shadows=False)],
            )
        )
        wall_parts.append(b.part(f"BrokenPlank_{side}_1", (0.4, 0.7, 10.5), (x, 11.8, -5.5), (108, 82, 56), "WoodPlanks", rot=(14, 0, 0), can_collide=False))
        wall_parts.append(b.part(f"BrokenPlank_{side}_2", (0.4, 0.7, 9.5), (x, 12.2, 6.0), (98, 74, 50), "WoodPlanks", rot=(-11, 0, 0), can_collide=False))

    # 4 heavy corner bastion towers
    for cx, cz in ((-78, -78), (78, -78), (-78, 78), (78, 78)):
        wall_parts.append(b.part("CornerBastion", (10, 18, 10), (cx, 9, cz), (60, 62, 68), "Slate"))
        wall_parts.append(b.part("BastionCap", (11, 1.2, 11), (cx, 18.4, cz), (46, 48, 54), "Concrete"))

    workspace_children.append(b.folder("PerimeterWalls", wall_parts))

    # ------------------------------------------------------------------
    # 4. STREETLAMPS (MOODY NIGHTTIME POOLS ACROSS EXPANDED COURTYARD)
    # ------------------------------------------------------------------
    lamp_parts: list[str] = []
    lamp_positions = [
        # 4 inner courtyard lamps framed outside the 100% expanded base footprint (+/-38)
        (-41, -41, 56.0),
        (41, -41, 56.0),
        (-41, 41, 56.0),
        (41, 41, 56.0),
        # 4 outer flank lamps illuminating the wider approaches
        (-62, -32, 46.0),
        (62, -32, 46.0),
        (-62, 32, 46.0),
        (62, 32, 46.0),
    ]
    for idx, (lx, lz, l_range) in enumerate(lamp_positions, start=1):
        arm_dx = -1.6 if lx > 0 else 1.6
        arm_dz = -1.6 if lz > 0 else 1.6
        lamp_parts.append(b.part(f"LampBase_{idx}", (2.0, 1.4, 2.0), (lx, 0.9, lz), (48, 52, 58), "Concrete"))
        lamp_parts.append(b.part(f"LampPole_{idx}", (0.7, 15.0, 0.7), (lx, 8.5, lz), (36, 40, 46), "Metal"))
        lamp_parts.append(b.part(f"LampArm_{idx}", (3.4, 0.45, 0.5), (lx + arm_dx * 0.7, 15.8, lz), (36, 40, 46), "Metal"))
        lamp_parts.append(
            b.part(
                f"LampBulb_{idx}",
                (1.4, 0.65, 1.4),
                (lx + arm_dx * 1.4, 15.35, lz + arm_dz * 0.2),
                (255, 205, 120),
                "Neon",
                children=[b.point_light((255, 195, 110), brightness=2.1, light_range=l_range, shadows=True)],
            )
        )
    workspace_children.append(b.folder("StreetLamps", lamp_parts))

    # ------------------------------------------------------------------
    # 5. TACTICAL BARRICADES, SUPPLY CRATES & SHIPPING CONTAINERS
    # ------------------------------------------------------------------
    props_list: list[str] = []

    # Low flanking barricades along all 4 wider lanes (clear center corridor so zombies never jam)
    barricade_specs = [
        ((-13.5, 2.0, -47), (8.5, 3.2, 1.8), (0, 15, 0)),
        ((13.5, 2.0, -47), (8.5, 3.2, 1.8), (0, -15, 0)),
        ((-13.5, 2.0, 47), (8.5, 3.2, 1.8), (0, -15, 0)),
        ((13.5, 2.0, 47), (8.5, 3.2, 1.8), (0, 15, 0)),
        ((-47, 2.0, -13.5), (1.8, 3.2, 8.5), (0, -15, 0)),
        ((-47, 2.0, 13.5), (1.8, 3.2, 8.5), (0, 15, 0)),
        ((47, 2.0, -13.5), (1.8, 3.2, 8.5), (0, 15, 0)),
        ((47, 2.0, 13.5), (1.8, 3.2, 8.5), (0, -15, 0)),
    ]
    for i, (pos, sz, rot) in enumerate(barricade_specs, start=1):
        props_list.append(b.part(f"Barricade_{i}", sz, pos, (112, 114, 118), "Concrete", rot=rot))
        stripe_sz = (sz[0] * 0.96, 0.3, sz[2] + 0.08) if sz[0] > sz[2] else (sz[0] + 0.08, 0.3, sz[2] * 0.96)
        props_list.append(
            b.part(f"BarricadeStripe_{i}", stripe_sz, (pos[0], pos[1] + sz[1] * 0.42, pos[2]), (215, 170, 42), "SmoothPlastic", rot=rot, can_collide=False)
        )

    # Supply crate clusters cleanly spaced in all 4 outer courtyard quadrants
    crate_clusters = [
        (-52, -50),
        (52, -50),
        (-52, 50),
        (52, 50),
    ]
    for idx, (cx, cz) in enumerate(crate_clusters, start=1):
        side_dx = -4.8 if cx > 0 else 4.8
        props_list.append(b.part(f"Crate_{idx}_A", (4.5, 4.2, 4.5), (cx, 2.5, cz), (138, 102, 64), "WoodPlanks", rot=(0, 12, 0)))
        props_list.append(b.part(f"Crate_{idx}_B", (4.0, 3.6, 4.0), (cx + side_dx, 2.2, cz - 1.2), (124, 90, 56), "WoodPlanks", rot=(0, -18, 0)))
        props_list.append(b.part(f"Crate_{idx}_Top", (3.6, 3.2, 3.6), (cx + 0.3, 6.2, cz - 0.3), (146, 112, 72), "WoodPlanks", rot=(0, 26, 0)))

    # 2 Apocalyptic Shipping Containers (NE & SW corners, cleanly clear of crates & walls)
    props_list.append(b.part("Container_Olive", (16, 8.5, 7.5), (54, 4.65, -65), (62, 82, 58), "Metal", rot=(0, -12, 0)))
    props_list.append(b.part("Container_Rust", (16, 8.5, 7.5), (-54, 4.65, 65), (122, 58, 46), "Metal", rot=(0, 12, 0)))

    workspace_children.append(b.folder("CourtyardProps", props_list))

    # ------------------------------------------------------------------
    # 6. FOUR AUTO-TURRET PADS (Mounted on the 4 corners of the Expanded Base)
    # ------------------------------------------------------------------
    turret_pads: list[str] = []
    pad_coords = [
        ("Pad_NW", -21.5, -21.5),
        ("Pad_NE", 21.5, -21.5),
        ("Pad_SW", -21.5, 21.5),
        ("Pad_SE", 21.5, 21.5),
    ]
    for pad_name, px, pz in pad_coords:
        turret_pads.append(
            b.part(pad_name, (4.8, 0.5, 4.8), (px, 0.95, pz), (230, 175, 45), "Metal")
        )
    workspace_children.append(b.folder("TurretPads", turret_pads))

    # ------------------------------------------------------------------
    # 7. FOUR PLAYER SPAWN LOCATIONS (Flush on Widened Inner Base Deck)
    # ------------------------------------------------------------------
    spawn_locations: list[str] = []
    spawn_coords = [
        ("Spawn_North", 0, -14.5),
        ("Spawn_South", 0, 14.5),
        ("Spawn_East", 14.5, 0),
        ("Spawn_West", -14.5, 0),
    ]
    for s_name, sx, sz in spawn_coords:
        spawn_locations.append(
            b.part(
                s_name,
                (5.0, 0.4, 5.0),
                (sx, 1.05, sz),
                (48, 60, 78),
                "Metal",
                cls="SpawnLocation",
                extra_props=[
                    b.prop_int("Duration", 2),
                    b.prop_bool("Neutral", True),
                    b.prop_bool("AllowTeamChangeOnTouch", False),
                ],
            )
        )
    workspace_children.append(b.folder("PlayerSpawns", spawn_locations))

    # ------------------------------------------------------------------
    # 8. FOUR ZOMBIE BREACH SPAWN PADS (Outside N/S/E/W Gates at +/-90)
    # ------------------------------------------------------------------
    zombie_spawns: list[str] = [
        b.part("ZombieSpawn_North", (12, 0.5, 6), (0, 0.5, -90), (180, 40, 40), "SmoothPlastic", can_collide=False, cast_shadow=False, transparency=1.0),
        b.part("ZombieSpawn_South", (12, 0.5, 6), (0, 0.5, 90), (180, 40, 40), "SmoothPlastic", can_collide=False, cast_shadow=False, transparency=1.0),
        b.part("ZombieSpawn_East", (6, 0.5, 12), (90, 0.5, 0), (180, 40, 40), "SmoothPlastic", can_collide=False, cast_shadow=False, transparency=1.0),
        b.part("ZombieSpawn_West", (6, 0.5, 12), (-90, 0.5, 0), (180, 40, 40), "SmoothPlastic", can_collide=False, cast_shadow=False, transparency=1.0),
    ]
    workspace_children.append(b.folder("ZombieSpawns", zombie_spawns))

    # ------------------------------------------------------------------
    # 9. UNDERGROUND BLACK MARKET BUNKER + COURTYARD HATCH (WAVE 10 UNLOCK)
    # ------------------------------------------------------------------
    bunker_parts: list[str] = [
        # Surface Courtyard Entry Hatch (South of Central Core, framed by Lv.4/5 Gantry)
        b.part("CourtyardBlackMarketHatch", (5.4, 0.5, 5.4), (0, 0.38, 29), (32, 34, 42), "DiamondPlate"),
        b.part(
            "CourtyardHatchRing",
            (6.2, 0.24, 6.2),
            (0, 0.48, 29),
            (186, 72, 255),
            "Neon",
            can_collide=False,
            children=[b.point_light((186, 72, 255), brightness=1.6, light_range=16.0, shadows=False)],
        ),
        # Underground Chamber Architecture (centered at Y = -56; players arrive at (0, -54.5, 11))
        b.part("BunkerFloor", (44, 2, 38), (0, -58, -2), (24, 26, 32), "DiamondPlate"),
        b.part("BunkerCeiling", (44, 2, 38), (0, -44, -2), (20, 22, 28), "Concrete"),
        b.part("BunkerWall_N", (44, 13, 2), (0, -51, -21), (28, 30, 36), "Concrete"),
        b.part("BunkerWall_S", (44, 13, 2), (0, -51, 17), (28, 30, 36), "Concrete"),
        b.part("BunkerWall_E", (2, 13, 38), (21, -51, -2), (28, 30, 36), "Concrete"),
        b.part("BunkerWall_W", (2, 13, 38), (-21, -51, -2), (28, 30, 36), "Concrete"),
        # Industrial Red & Purple Neon Lighting Strips
        b.part(
            "BunkerNeon_N",
            (34, 0.35, 0.35),
            (0, -46.2, -19.8),
            (255, 48, 86),
            "Neon",
            can_collide=False,
            children=[b.point_light((255, 58, 96), brightness=2.0, light_range=34.0, shadows=False)],
        ),
        b.part(
            "BunkerNeon_W",
            (0.35, 0.35, 30),
            (-19.8, -46.2, -2),
            (186, 72, 255),
            "Neon",
            can_collide=False,
            children=[b.point_light((186, 72, 255), brightness=1.8, light_range=32.0, shadows=False)],
        ),
        b.part(
            "BunkerNeon_E",
            (0.35, 0.35, 30),
            (19.8, -46.2, -2),
            (186, 72, 255),
            "Neon",
            can_collide=False,
            children=[b.point_light((186, 72, 255), brightness=1.8, light_range=32.0, shadows=False)],
        ),
        # Surface Lift Exit Pad (returns player smoothly to Courtyard)
        b.part("BunkerExitPad", (5.8, 0.45, 5.8), (0, -56.78, 12.5), (36, 46, 56), "Metal"),
        b.part(
            "BunkerExitRing",
            (6.4, 0.2, 6.4),
            (0, -56.68, 12.5),
            (58, 224, 255),
            "Neon",
            can_collide=False,
            children=[b.point_light((58, 224, 255), brightness=1.7, light_range=18.0, shadows=False)],
        ),
        # Exclusive Merchant Counter & Mysterious Hooded Merchant NPC
        b.part("MerchantCounter", (16, 3.6, 3.2), (0, -55.2, -13.5), (32, 26, 40), "Metal"),
        b.part("MerchantCounterTrim", (16.2, 0.24, 3.35), (0, -53.35, -13.5), (255, 56, 98), "Neon", can_collide=False),
        b.part("MerchantBody", (2.4, 4.4, 1.5), (0, -54.8, -16.8), (22, 16, 30), "Fabric"),
        b.part("MerchantHood", (1.7, 1.7, 1.7), (0, -51.7, -16.8), (28, 20, 38), "Fabric"),
        b.part("MerchantEyes", (1.0, 0.25, 0.25), (0, -51.7, -15.92), (255, 52, 88), "Neon", can_collide=False),
        # Industrial Storage Containers flanking the back room
        b.part("BunkerCrate_W", (5.5, 4.2, 4.2), (-16, -54.9, 10), (42, 46, 54), "CorrodedMetal", rot=(0, 14, 0)),
        b.part("BunkerCrate_E", (5.5, 4.2, 4.2), (16, -54.9, 10), (48, 36, 44), "CorrodedMetal", rot=(0, -16, 0)),
    ]
    # 5 Holographic Mythical Weapon Pedestals (auto-animated by BlackMarketService Heartbeat)
    holo_specs = [
        ("VoidReaper", (-15.5, -55.4, -10.0), (196, 86, 255), (0.65, 0.85, 3.4)),
        ("HellfireMinigun", (-15.5, -55.4, 0.5), (255, 108, 36), (1.05, 1.05, 3.6)),
        ("Thunderstrike", (15.5, -55.4, -10.0), (78, 232, 255), (0.7, 0.9, 3.3)),
        ("ShadowExecutioner", (15.5, -55.4, 0.5), (255, 58, 98), (0.55, 0.8, 4.2)),
        ("ApocalypseLauncher", (0.0, -54.8, -18.2), (255, 198, 56), (1.1, 1.1, 4.0)),
    ]
    for wid, (hx, hy, hz), hcol, hsz in holo_specs:
        bunker_parts.append(b.part(f"HoloPedestal_{wid}", (3.4, 2.2, 3.4), (hx, -55.9, hz), (30, 34, 42), "Metal"))
        bunker_parts.append(b.part(f"HoloRing_{wid}", (3.6, 0.22, 3.6), (hx, -54.75, hz), hcol, "Neon", can_collide=False))
        bunker_parts.append(
            b.part(
                f"HoloCase_{wid}",
                (3.0, 3.6, 3.0),
                (hx, -52.85, hz),
                hcol,
                "Glass",
                can_collide=False,
                cast_shadow=False,
                transparency=0.78,
            )
        )
        bunker_parts.append(
            b.part(
                f"HoloItem_{wid}",
                hsz,
                (hx, hy + 2.5, hz),
                hcol,
                "Neon",
                can_collide=False,
                cast_shadow=False,
                transparency=0.18,
            )
        )
    workspace_children.append(b.model("BlackMarketBunker", bunker_parts))

    # ------------------------------------------------------------------
    # 10. EXPANDED OUTER WORLD POST-APOCALYPTIC TOWN (UNLOCKS AFTER WAVE 5)
    # ------------------------------------------------------------------
    workspace_children.append(build_outer_world(b))

    # Empty runtime folders for neat Explorer organization
    for runtime_folder in (
        "BaseDefenses",
        "BaseEvolution",
        "BaseExpansions",
        "BlackMarketDeployables",
        "ExplorationBoundaries",
        "Turrets",
        "VFX",
        "WorldEvents",
        "ZombieAbilities",
        "Zombies",
    ):
        workspace_children.append(b.folder(runtime_folder, []))

    return workspace_children


def build_outer_world(b: RbxlxBuilder) -> str:
    """Builds the 1,100x1,100 post-apocalyptic abandoned town inside Workspace.OuterWorld:
    4 highways + ring boulevard, 8 explorable buildings, 3 key-locked vaults, 30+ loot containers,
    all 8 canonical Survivor Notes, abandoned vehicles, Water Tower landmark, NW Crashed Air Drop,
    flickering lamps, rolling hills, rocks, and 48 varied trees."""
    rng = random.Random(20261210)

    roads: list[str] = []
    buildings: list[str] = []
    vehicles: list[str] = []
    nature: list[str] = []
    loot_spawns: list[str] = []
    locked_doors: list[str] = []
    survivor_notes: list[str] = []

    def add_loot(
        name: str,
        pos: tuple[float, float, float],
        size: tuple[float, float, float],
        color: tuple[int, int, int],
        category: str,
        label: str,
        material: str = "WoodPlanks",
        rot: tuple[float, float, float] = (0.0, 0.0, 0.0),
        guaranteed_key: str | None = None,
        rarity_override: str | None = None,
        trim_color: tuple[int, int, int] = (242, 198, 72),
    ) -> None:
        children = [
            b.string_val("LootCategory", category),
            b.string_val("ContainerLabel", label),
            b.part(
                f"{name}_Trim",
                (size[0] + 0.14, 0.18, size[2] + 0.14),
                (pos[0], pos[1] + size[1] * 0.45, pos[2]),
                trim_color,
                "Neon",
                rot=rot,
                can_collide=False,
                cast_shadow=False,
            ),
        ]
        if guaranteed_key:
            children.append(b.string_val("GuaranteedKey", guaranteed_key))
        if rarity_override:
            children.append(b.string_val("RarityOverride", rarity_override))
        loot_spawns.append(b.part(name, size, pos, color, material, rot=rot, children=children))

    def add_locked_door(
        name: str,
        pos: tuple[float, float, float],
        size: tuple[float, float, float],
        req_key: str,
        label: str,
        accent: tuple[int, int, int],
        rot: tuple[float, float, float] = (0.0, 0.0, 0.0),
    ) -> None:
        children = [
            b.string_val("RequiredKey", req_key),
            b.string_val("DoorLabel", label),
            b.part(
                f"{name}_LockLight",
                (0.6, 0.6, 0.6),
                (pos[0], pos[1] + 1.2, pos[2]),
                accent,
                "Neon",
                can_collide=False,
                children=[b.point_light(accent, brightness=1.6, light_range=14.0, shadows=False)],
            ),
        ]
        locked_doors.append(b.part(name, size, pos, (44, 48, 56), "DiamondPlate", rot=rot, children=children))

    def add_note(note_id: str, pos: tuple[float, float, float]) -> None:
        children = [
            b.string_val("NoteId", note_id),
            b.point_light((255, 224, 148), brightness=1.1, light_range=10.0, shadows=False),
        ]
        survivor_notes.append(
            b.part(note_id, (1.5, 0.18, 1.9), pos, (238, 226, 186), "SmoothPlastic", rot=(0, rng.randint(-18, 18), 0), can_collide=False, children=children)
        )

    def add_flicker_lamp(name: str, x: float, z: float, height: float = 15.0, col: tuple[int, int, int] = (255, 198, 118), flicker: bool = True) -> None:
        roads.append(b.part(f"{name}_Pole", (0.65, height, 0.65), (x, height * 0.5, z), (46, 50, 56), "CorrodedMetal"))
        bulb_children = [b.point_light(col, brightness=1.9, light_range=38.0, shadows=False)]
        if flicker:
            bulb_children.append(b.bool_val("FlickerLight", True))
        roads.append(
            b.part(
                "FlickerLight" if flicker else f"{name}_Bulb",
                (1.5, 0.55, 1.5),
                (x, height + 0.25, z),
                col,
                "Neon",
                can_collide=False,
                children=bulb_children,
            )
        )

    def add_building_shell(
        tag: str,
        cx: float,
        cz: float,
        w: float,
        d: float,
        h: float,
        wall_col: tuple[int, int, int],
        roof_col: tuple[int, int, int],
        mat: str = "Concrete",
        door_side: str = "S",
        door_w: float = 7.0,
        accent_col: tuple[int, int, int] = (224, 156, 62),
        interior_light_col: tuple[int, int, int] | None = (255, 204, 136),
        flicker_interior: bool = True,
    ) -> list[str]:
        parts: list[str] = []
        t = 1.4
        # Floor & Roof
        parts.append(b.part(f"{tag}_Floor", (w, 0.5, d), (cx, 0.25, cz), (64, 66, 70), "Concrete"))
        parts.append(b.part(f"{tag}_Roof", (w + 1.2, 1.0, d + 1.2), (cx, h + 0.5, cz), roof_col, "Slate"))
        parts.append(b.part(f"{tag}_Trim", (w + 1.4, 0.35, 0.35), (cx, h - 0.3, cz + (d * 0.5 + 0.6 if door_side == "S" else -d * 0.5 - 0.6)), accent_col, "Neon", can_collide=False))

        def wall_with_optional_door(side: str) -> None:
            is_ns = side in ("N", "S")
            span = w if is_ns else d
            sign = -1 if side in ("N", "W") else 1
            if side == door_side:
                seg = max(2.0, (span - door_w) * 0.5)
                off = door_w * 0.5 + seg * 0.5
                door_h = min(h - 1.8, 8.6)
                lintel_h = max(1.4, h - door_h)
                if is_ns:
                    wz = cz + sign * (d * 0.5 - t * 0.5)
                    parts.append(b.part(f"{tag}_W_{side}L", (seg, h, t), (cx - off, h * 0.5, wz), wall_col, mat))
                    parts.append(b.part(f"{tag}_W_{side}R", (seg, h, t), (cx + off, h * 0.5, wz), wall_col, mat))
                    parts.append(b.part(f"{tag}_Lintel_{side}", (door_w, lintel_h, t), (cx, door_h + lintel_h * 0.5, wz), wall_col, mat))
                else:
                    wx = cx + sign * (w * 0.5 - t * 0.5)
                    parts.append(b.part(f"{tag}_W_{side}L", (t, h, seg), (wx, h * 0.5, cz - off), wall_col, mat))
                    parts.append(b.part(f"{tag}_W_{side}R", (t, h, seg), (wx, h * 0.5, cz + off), wall_col, mat))
                    parts.append(b.part(f"{tag}_Lintel_{side}", (t, lintel_h, door_w), (wx, door_h + lintel_h * 0.5, cz), wall_col, mat))
            else:
                if is_ns:
                    wz = cz + sign * (d * 0.5 - t * 0.5)
                    parts.append(b.part(f"{tag}_W_{side}", (span, h, t), (cx, h * 0.5, wz), wall_col, mat))
                else:
                    wx = cx + sign * (w * 0.5 - t * 0.5)
                    parts.append(b.part(f"{tag}_W_{side}", (t, h, span), (wx, h * 0.5, cz), wall_col, mat))

        for s in ("N", "S", "E", "W"):
            wall_with_optional_door(s)

        if interior_light_col:
            l_children = [b.point_light(interior_light_col, brightness=1.65, light_range=max(w, d) * 1.1, shadows=False)]
            if flicker_interior:
                l_children.append(b.bool_val("FlickerLight", True))
            parts.append(
                b.part(
                    "FlickerLight" if flicker_interior else f"{tag}_Light",
                    (3.2, 0.35, 1.0),
                    (cx, h - 0.35, cz),
                    interior_light_col,
                    "Neon",
                    can_collide=False,
                    children=l_children,
                )
            )
        return parts

    def add_vehicle(name: str, cx: float, cz: float, rot_y: float, body_col: tuple[int, int, int], style: str = "Sedan", with_loot: bool = True, loot_key: str | None = None) -> None:
        v_parts: list[str] = []
        if style == "Ambulance":
            v_parts.append(b.part(f"{name}_Chassis", (7.4, 2.6, 15.0), (cx, 2.0, cz), (225, 228, 232), "Metal", rot=(0, rot_y, 0)))
            v_parts.append(b.part(f"{name}_Box", (7.2, 4.2, 10.2), (cx, 4.8, cz), (235, 236, 240), "SmoothPlastic", rot=(0, rot_y, 0)))
            v_parts.append(b.part(f"{name}_Stripe", (7.35, 0.7, 10.3), (cx, 4.4, cz), (218, 46, 52), "Neon", rot=(0, rot_y, 0), can_collide=False))
            v_parts.append(b.part("FlickerLight", (2.6, 0.55, 0.8), (cx, 7.1, cz), (255, 58, 68), "Neon", rot=(0, rot_y, 0), can_collide=False,
                                  children=[b.bool_val("FlickerLight", True), b.point_light((255, 58, 68), brightness=1.8, light_range=22.0, shadows=False)]))
        elif style == "Humvee":
            v_parts.append(b.part(f"{name}_Chassis", (8.2, 2.8, 14.5), (cx, 2.1, cz), (64, 76, 54), "DiamondPlate", rot=(0, rot_y, 0)))
            v_parts.append(b.part(f"{name}_Cab", (7.4, 2.8, 7.8), (cx, 4.6, cz), (56, 68, 48), "Metal", rot=(0, rot_y, 0)))
        else:
            v_parts.append(b.part(f"{name}_Chassis", (6.4, 2.1, 13.0), (cx, 1.55, cz), body_col, "CorrodedMetal", rot=(0, rot_y, 0)))
            v_parts.append(b.part(f"{name}_Cab", (5.8, 1.9, 6.4), (cx, 3.4, cz), body_col, "Metal", rot=(0, rot_y, 0)))
        vehicles.append(b.model(name, v_parts))
        if with_loot:
            rad = math.radians(rot_y)
            tx = cx + math.sin(rad) * 7.8
            tz = cz + math.cos(rad) * 7.8
            add_loot(
                f"Loot_{name}_Trunk",
                (tx, 1.15, tz),
                (2.8, 1.7, 2.2),
                (82, 66, 48) if not loot_key else (228, 78, 78),
                "Clinic" if style == "Ambulance" else "Vehicle",
                f"{name} Emergency Trunk" if loot_key else f"{name} Trunk",
                material="Metal",
                guaranteed_key=loot_key,
                trim_color=(88, 226, 168) if loot_key else (238, 192, 68),
            )

    # ------------------------------------------------------------------
    # A. INTERCONNECTED ROAD NETWORK & STREETLIGHTS (CLEAR OF MAX 260x260 BASE)
    # ------------------------------------------------------------------
    # 4 Cardinal Highways starting at +/-130 out to +/-460
    roads.append(b.part("Highway_North", (24, 0.32, 330), (0, 0.16, -295), (48, 52, 58), "Asphalt"))
    roads.append(b.part("Highway_South", (24, 0.32, 330), (0, 0.16, 295), (48, 52, 58), "Asphalt"))
    roads.append(b.part("Highway_East", (330, 0.32, 24), (295, 0.16, 0), (48, 52, 58), "Asphalt"))
    roads.append(b.part("Highway_West", (330, 0.32, 24), (-295, 0.16, 0), (48, 52, 58), "Asphalt"))
    # Outer Ring Boulevard at +/-345 connecting all 4 districts
    roads.append(b.part("RingRoad_N", (710, 0.30, 20), (0, 0.15, -345), (46, 50, 56), "Asphalt"))
    roads.append(b.part("RingRoad_S", (710, 0.30, 20), (0, 0.15, 345), (46, 50, 56), "Asphalt"))
    roads.append(b.part("RingRoad_E", (20, 0.30, 710), (345, 0.15, 0), (46, 50, 56), "Asphalt"))
    roads.append(b.part("RingRoad_W", (20, 0.30, 710), (-345, 0.15, 0), (46, 50, 56), "Asphalt"))

    # Yellow dashed highway markings & roadside streetlights
    for dist in (170, 230, 290, 395):
        roads.append(b.part(f"Dash_N_{dist}", (0.6, 0.36, 12), (0, 0.18, -dist), (218, 178, 58), "SmoothPlastic", can_collide=False))
        roads.append(b.part(f"Dash_S_{dist}", (0.6, 0.36, 12), (0, 0.18, dist), (218, 178, 58), "SmoothPlastic", can_collide=False))
        roads.append(b.part(f"Dash_E_{dist}", (12, 0.36, 0.6), (dist, 0.18, 0), (218, 178, 58), "SmoothPlastic", can_collide=False))
        roads.append(b.part(f"Dash_W_{dist}", (12, 0.36, 0.6), (-dist, 0.18, 0), (218, 178, 58), "SmoothPlastic", can_collide=False))

    lamp_coords = [
        (-16, -195), (16, -265), (-16, -330),
        (16, 195), (-16, 265), (16, 330),
        (195, -16), (265, 16), (330, -16),
        (-195, 16), (-265, -16), (-330, 16),
    ]
    for idx, (lx, lz) in enumerate(lamp_coords, start=1):
        add_flicker_lamp(f"TownLamp_{idx}", lx, lz, height=15.5, flicker=(idx % 2 == 0))

    # ------------------------------------------------------------------
    # B. NORTH DISTRICT — GAS STATION, QUICKMART, IRONCLAD GUN SHOP & WATER TOWER
    # ------------------------------------------------------------------
    # 1. Redline Gas Station (-75, -255)
    gas_parts = add_building_shell("RedlineGas", -75, -255, 28, 22, 11.5, (112, 92, 82), (76, 40, 38), "Concrete", door_side="E", accent_col=(242, 68, 58))
    # Forecourt Canopy + 3 Fuel Pumps
    gas_parts.append(b.part("GasCanopy_Roof", (20, 1.4, 30), (-48, 11.8, -255), (168, 44, 42), "Metal"))
    for py_z in (-265, -245):
        gas_parts.append(b.part(f"GasCanopy_Col_{py_z}", (1.6, 11.5, 1.6), (-48, 5.75, py_z), (72, 76, 84), "Metal"))
    for p_idx, pz in enumerate((-261, -255, -249), start=1):
        gas_parts.append(b.part(f"FuelPump_{p_idx}", (2.2, 4.4, 1.8), (-48, 2.2, pz), (186, 48, 46), "Metal"))
    buildings.append(b.model("RedlineGasStation", gas_parts))
    add_loot("Loot_Gas_Key", (-82, 1.4, -260), (3.0, 2.0, 2.2), (166, 62, 48), "GasStation", "Redline Counter Lockbox", "Metal", guaranteed_key="ArmoryKey", trim_color=(248, 196, 64))
    add_loot("Loot_Gas_Tools", (-70, 1.4, -248), (3.2, 2.0, 2.2), (96, 86, 72), "GasStation", "Mechanic Tool Chest", "Metal")
    add_note("Note_NorthGas", (-76, 1.6, -254))

    # 2. QuickMart Convenience Store (-22, -305)
    qm_parts = add_building_shell("QuickMart", -22, -305, 32, 24, 12.0, (124, 130, 118), (62, 68, 76), "Concrete", door_side="S", accent_col=(72, 212, 152))
    qm_parts.append(b.part("QuickMart_ShelfA", (16, 4.2, 2.2), (-22, 2.4, -309), (86, 92, 98), "Metal"))
    buildings.append(b.model("QuickMartStore", qm_parts))
    add_loot("Loot_QM_1", (-31, 1.4, -302), (3.0, 2.0, 2.4), (112, 102, 82), "ConvenienceStore", "QuickMart Front Shelf", "WoodPlanks")
    add_loot("Loot_QM_2", (-14, 1.4, -312), (3.0, 2.0, 2.4), (108, 96, 78), "ConvenienceStore", "QuickMart Backroom Crate", "WoodPlanks")
    add_loot("Loot_QM_3", (-24, 1.4, -300), (2.6, 1.8, 2.0), (74, 88, 76), "ConvenienceStore", "Checkout Register Box", "Metal")

    # 3. Ironclad Gun Shop & Armory (72, -265) + Locked Steel Back Vault (ArmoryKey)
    gs_parts = add_building_shell("IroncladGunShop", 72, -265, 34, 28, 12.5, (68, 72, 78), (44, 48, 54), "Concrete", door_side="W", accent_col=(248, 196, 64))
    # Internal steel vault partition wall at X = 77 separating front showroom from locked backroom vault
    gs_parts.append(b.part("ArmoryVault_WallN", (1.4, 12.0, 9.5), (77, 6.0, -273.5), (48, 52, 60), "DiamondPlate"))
    gs_parts.append(b.part("ArmoryVault_WallS", (1.4, 12.0, 9.5), (77, 6.0, -256.5), (48, 52, 60), "DiamondPlate"))
    gs_parts.append(b.part("ArmoryVault_Lintel", (1.4, 3.6, 7.6), (77, 10.2, -265), (48, 52, 60), "DiamondPlate"))
    buildings.append(b.model("IroncladGunShop", gs_parts))
    add_locked_door("Door_ArmoryVault", (77, 4.4, -265), (1.2, 8.4, 7.4), "ArmoryKey", "Ironclad Armory Vault", (248, 196, 64))
    add_loot("Loot_GunShop_Front1", (64, 1.4, -274), (3.4, 2.0, 2.2), (62, 68, 74), "GunShop", "Showroom Rifle Case", "Metal")
    add_loot("Loot_GunShop_Front2", (64, 1.4, -256), (3.4, 2.0, 2.2), (66, 72, 78), "GunShop", "Ammo Counter Cabinet", "Metal")
    add_loot("Loot_GunShop_Vault1", (83, 1.4, -271), (3.8, 2.2, 2.4), (52, 58, 66), "GunShop", "Vault Precision Weapon Case", "DiamondPlate", rarity_override="Rare", trim_color=(250, 198, 62))
    add_loot("Loot_GunShop_Vault2", (83, 1.4, -259), (3.8, 2.2, 2.4), (52, 58, 66), "GunShop", "Vault AP Munitions Locker", "DiamondPlate", rarity_override="Rare", trim_color=(250, 198, 62))
    add_note("Note_GunShop", (69, 1.6, -265))

    # 4. Northern Water Tower Landmark (128, -295) — iconic silhouette visible from base
    wt_parts: list[str] = []
    for dx, dz in ((-6, -6), (6, -6), (-6, 6), (6, 6)):
        wt_parts.append(b.part(f"WT_Leg_{dx}_{dz}", (1.8, 34, 1.8), (128 + dx, 17, -295 + dz), (62, 66, 72), "CorrodedMetal"))
    wt_parts.append(b.part("WT_Tank", (18, 14, 18), (128, 40, -295), (96, 102, 108), "CorrodedMetal", shape="Cylinder", rot=(0, 0, 90)))
    wt_parts.append(b.part("WT_Cap", (19, 2.4, 19), (128, 48, -295), (68, 72, 78), "Metal"))
    wt_parts.append(b.part("FlickerLight", (2.0, 2.0, 2.0), (128, 50.5, -295), (255, 58, 58), "Neon", can_collide=False,
                           children=[b.bool_val("FlickerLight", True), b.point_light((255, 58, 58), brightness=2.4, light_range=55.0, shadows=False)]))
    buildings.append(b.model("NorthernWaterTower", wt_parts))

    # ------------------------------------------------------------------
    # C. EAST DISTRICT — FREIGHT WAREHOUSE (WITH CATWALK) & CIVIL DEFENSE OFFICE
    # ------------------------------------------------------------------
    wh_parts = add_building_shell("EastWarehouse", 275, -62, 42, 34, 18.0, (78, 84, 88), (52, 56, 62), "CorrodedMetal", door_side="S", door_w=10.0, accent_col=(238, 168, 52))
    # Walkable ramp & elevated steel catwalk inside warehouse holding a HiddenCache!
    wh_parts.append(b.part("Warehouse_Catwalk", (32, 0.8, 7.5), (275, 8.6, -73.5), (62, 68, 74), "DiamondPlate"))
    wh_parts.append(b.part("Warehouse_Ramp", (16.5, 0.7, 5.5), (262, 4.4, -64.5), (68, 74, 80), "DiamondPlate", rot=(0, 0, 28)))
    buildings.append(b.model("EastFreightWarehouse", wh_parts))
    add_loot("Loot_WH_1", (286, 1.4, -55), (4.2, 2.4, 3.2), (126, 94, 58), "Warehouse", "Freight Pallet Crate A", "WoodPlanks")
    add_loot("Loot_WH_2", (264, 1.4, -52), (4.2, 2.4, 3.2), (118, 88, 54), "Warehouse", "Freight Pallet Crate B", "WoodPlanks")
    add_loot("Loot_WH_3", (288, 1.4, -66), (3.6, 2.2, 2.6), (68, 78, 58), "Warehouse", "Military Freight Locker", "Metal")
    add_loot("Loot_WH_CatwalkCache", (284, 10.1, -73.5), (3.4, 2.2, 2.6), (52, 62, 72), "HiddenCache", "Catwalk Hidden Military Cache", "DiamondPlate", rarity_override="Rare", trim_color=(250, 198, 62))
    add_note("Note_Warehouse", (274, 10.0, -73.5))

    off_parts = add_building_shell("CivilDefenseOffice", 265, 72, 32, 26, 13.0, (96, 102, 108), (56, 60, 66), "Concrete", door_side="N", accent_col=(92, 188, 246))
    buildings.append(b.model("CivilDefenseOffice", off_parts))
    add_loot("Loot_Office_1", (256, 1.4, 78), (3.0, 2.0, 2.2), (74, 82, 92), "Warehouse", "Civil Defense Supply Locker", "Metal")
    add_loot("Loot_Office_2", (274, 1.4, 76), (3.0, 2.0, 2.2), (112, 88, 62), "House", "Dispatch Desk Drawer", "WoodPlanks")
    add_note("Note_Office", (265, 1.6, 70))

    # ------------------------------------------------------------------
    # D. SOUTH DISTRICT — CEDAR ST. HOUSES & MERCY CARE CLINIC + AMBULANCE
    # ------------------------------------------------------------------
    h1_parts = add_building_shell("CedarHouse_A", -74, 255, 28, 24, 11.5, (124, 104, 86), (74, 52, 42), "WoodPlanks", door_side="N", accent_col=(218, 178, 92))
    buildings.append(b.model("CedarStreetHouseA", h1_parts))
    add_loot("Loot_HouseA_1", (-82, 1.4, 260), (2.8, 2.0, 2.2), (128, 92, 60), "House", "Kitchen Pantry Cabinet", "WoodPlanks")
    add_loot("Loot_HouseA_2", (-65, 1.4, 262), (2.8, 2.0, 2.2), (118, 84, 54), "House", "Bedroom Closet Trunk", "WoodPlanks")
    add_note("Note_CedarHouse", (-74, 1.6, 254))

    h2_parts = add_building_shell("CedarHouse_B", -142, 285, 24, 26, 12.5, (108, 114, 118), (64, 56, 52), "Concrete", door_side="E", accent_col=(188, 152, 96))
    buildings.append(b.model("CedarStreetHouseB", h2_parts))
    add_loot("Loot_HouseB_1", (-148, 1.4, 290), (2.8, 2.0, 2.2), (122, 88, 56), "House", "Garage Workbench Box", "WoodPlanks")
    add_loot("Loot_HouseB_2", (-146, 1.4, 278), (2.8, 2.0, 2.2), (108, 82, 58), "House", "Hallway Emergency Bag", "Fabric")

    # Mercy Care Clinic (72, 268) + Locked Pharmacy Closet (ClinicKey) + Ambulance Out Front
    cl_parts = add_building_shell("MercyClinic", 72, 268, 34, 28, 12.5, (198, 206, 212), (62, 82, 88), "Concrete", door_side="W", accent_col=(88, 226, 168), interior_light_col=(188, 248, 232))
    # Glowing Red Cross Emblem above front entrance
    cl_parts.append(b.part("ClinicCross_V", (0.5, 4.2, 1.2), (54.4, 9.8, 268), (236, 56, 64), "Neon", can_collide=False))
    cl_parts.append(b.part("ClinicCross_H", (0.5, 1.2, 4.2), (54.4, 9.8, 268), (236, 56, 64), "Neon", can_collide=False))
    # Internal Pharmacy Vault Partition at X = 77
    cl_parts.append(b.part("Pharmacy_WallN", (1.4, 12.0, 9.5), (77, 6.0, 259.5), (168, 182, 188), "Concrete"))
    cl_parts.append(b.part("Pharmacy_WallS", (1.4, 12.0, 9.5), (77, 6.0, 276.5), (168, 182, 188), "Concrete"))
    cl_parts.append(b.part("Pharmacy_Lintel", (1.4, 3.6, 7.6), (77, 10.2, 268), (168, 182, 188), "Concrete"))
    buildings.append(b.model("MercyCareClinic", cl_parts))
    add_locked_door("Door_MercyPharmacy", (77, 4.4, 268), (1.2, 8.4, 7.4), "ClinicKey", "Mercy Care Pharmacy", (88, 226, 168))
    add_loot("Loot_Clinic_Front", (64, 1.4, 260), (3.0, 2.0, 2.2), (210, 220, 226), "Clinic", "Triage Med Cabinet", "SmoothPlastic", trim_color=(88, 226, 168))
    add_loot("Loot_Clinic_Pharm1", (83, 1.4, 262), (3.4, 2.2, 2.4), (206, 224, 222), "Clinic", "Sealed Trauma Stockpile", "Metal", rarity_override="Rare", trim_color=(88, 226, 168))
    add_loot("Loot_Clinic_Pharm2", (83, 1.4, 274), (3.4, 2.2, 2.4), (206, 224, 222), "Clinic", "Pharmacy Kevlar & Meds", "Metal", rarity_override="Rare", trim_color=(88, 226, 168))
    add_note("Note_Clinic", (68, 1.6, 272))
    # Ambulance parked outside Mercy Care Clinic holding GuaranteedKey = ClinicKey!
    add_vehicle("MercyAmbulance", 38, 266, 12, (230, 232, 236), style="Ambulance", with_loot=True, loot_key="ClinicKey")

    # ------------------------------------------------------------------
    # E. WEST DISTRICT — CHECKPOINT DELTA MILITARY OUTPOST & EVAC SHELTER
    # ------------------------------------------------------------------
    mil_parts = add_building_shell("CheckpointDelta", -290, -46, 36, 30, 13.0, (62, 72, 58), (44, 52, 42), "DiamondPlate", door_side="E", door_w=8.5, accent_col=(92, 210, 255), interior_light_col=(142, 218, 255))
    # Internal High-Security Bunker Armory Partition at X = -296
    mil_parts.append(b.part("DeltaArmory_WallN", (1.4, 12.5, 10.5), (-296, 6.25, -55.2), (46, 54, 48), "DiamondPlate"))
    mil_parts.append(b.part("DeltaArmory_WallS", (1.4, 12.5, 10.5), (-296, 6.25, -36.8), (46, 54, 48), "DiamondPlate"))
    mil_parts.append(b.part("DeltaArmory_Lintel", (1.4, 4.0, 8.0), (-296, 10.5, -46), (46, 54, 48), "DiamondPlate"))
    # Exterior Sandbag Berm & Guard Tower
    mil_parts.append(b.part("DeltaWatchtower_Base", (7.5, 22.0, 7.5), (-266, 11.0, -64), (56, 64, 52), "Concrete"))
    mil_parts.append(b.part("DeltaWatchtower_Roof", (9.2, 1.2, 9.2), (-266, 22.6, -64), (42, 48, 44), "Metal"))
    buildings.append(b.model("CheckpointDeltaOutpost", mil_parts))
    add_locked_door("Door_DeltaArmory", (-296, 4.4, -46), (1.2, 8.4, 7.8), "BunkerKeycard", "Delta Command Armory", (92, 210, 255))
    add_loot("Loot_Mil_Front", (-280, 1.4, -38), (3.6, 2.2, 2.4), (62, 76, 54), "MilitaryOutpost", "Checkpoint Munitions Crate", "Metal", trim_color=(92, 210, 255))
    add_loot("Loot_Mil_Armory1", (-302, 1.4, -52), (3.8, 2.2, 2.6), (48, 60, 56), "MilitaryOutpost", "Delta Tactical DMR Locker", "DiamondPlate", rarity_override="Rare", trim_color=(92, 210, 255))
    add_loot("Loot_Mil_Armory2", (-302, 1.4, -40), (3.8, 2.2, 2.6), (48, 60, 56), "MilitaryOutpost", "Delta Kevlar & AP Cache", "DiamondPlate", rarity_override="Rare", trim_color=(92, 210, 255))
    add_note("Note_Military", (-284, 1.6, -50))
    add_vehicle("DeltaHumvee", -254, -22, -24, (64, 76, 54), style="Humvee", with_loot=True)

    # West Evac Shelter (-285, 58) holding GuaranteedKey = BunkerKeycard!
    sh_parts = add_building_shell("WestEvacShelter", -285, 58, 26, 22, 10.5, (86, 94, 82), (58, 64, 56), "CorrodedMetal", door_side="N", accent_col=(255, 118, 62), interior_light_col=(255, 132, 92))
    buildings.append(b.model("WestEvacShelter", sh_parts))
    add_loot("Loot_Shelter_Keycard", (-289, 1.4, 62), (3.2, 2.0, 2.4), (62, 72, 84), "MilitaryOutpost", "Officer Command Footlocker", "Metal", guaranteed_key="BunkerKeycard", trim_color=(92, 210, 255))
    add_loot("Loot_Shelter_Supplies", (-278, 1.4, 60), (3.0, 2.0, 2.2), (122, 92, 58), "House", "Evac Ration Crate", "WoodPlanks")

    # ------------------------------------------------------------------
    # F. NW PINE CLEARING — CRASHED EMERGENCY AIR DROP (-362, -352)
    # ------------------------------------------------------------------
    ad_parts = [
        b.part("AirDrop_Crater", (24, 0.4, 24), (-362, 0.2, -352), (68, 56, 44), "Slate", shape="Cylinder", rot=(0, 0, 90)),
        b.part("AirDrop_FlareBeacon", (1.1, 48, 1.1), (-362, 24, -352), (255, 58, 72), "Neon", can_collide=False, transparency=0.42,
               children=[b.point_light((255, 58, 72), brightness=2.4, light_range=48.0, shadows=False)]),
    ]
    buildings.append(b.model("CrashedAirDropSite", ad_parts))
    add_loot("Loot_NW_AirDropPod", (-362, 2.1, -352), (5.0, 3.8, 5.0), (74, 88, 62), "SupplyDrop", "Wing-7 Emergency Supply Drop", "DiamondPlate", rot=(6, 18, -8), rarity_override="Rare", trim_color=(255, 86, 96))
    add_loot("Loot_NW_HiddenCache", (-374, 1.3, -342), (3.4, 2.0, 2.4), (58, 66, 54), "HiddenCache", "Pine Clearing Stash", "Metal", rarity_override="Rare", trim_color=(250, 198, 62))
    add_note("Note_AirDrop", (-354, 0.5, -346))

    # ------------------------------------------------------------------
    # G. ABANDONED ROADSIDE VEHICLES ALONG ALL 4 HIGHWAYS
    # ------------------------------------------------------------------
    road_vehicles = [
        ("NorthPoliceCruiser", 10, -212, 162, (38, 44, 58)),
        ("NorthWreckSedan", -9, -280, -18, (118, 54, 48)),
        ("EastCargoVan", 212, 9, 82, (124, 128, 122)),
        ("EastRoadSedan", 312, -10, -96, (66, 82, 98)),
        ("SouthRustPickup", -9, 210, 14, (128, 72, 46)),
        ("WestRoadSedan", -212, -9, 98, (88, 92, 82)),
    ]
    for vname, vx, vz, vrot, vcol in road_vehicles:
        add_vehicle(vname, vx, vz, vrot, vcol, style="Sedan", with_loot=True)

    # ------------------------------------------------------------------
    # H. NATURAL ENVIRONMENT: ROLLING HILLS, VARIED TREES, ROCKS & FALLEN LOGS
    # ------------------------------------------------------------------
    # Rolling perimeter hills framing the abandoned town skyline
    hill_specs = [
        (-445, -180, 110, 16, 140), (445, -210, 115, 18, 150),
        (-445, 210, 120, 17, 145), (445, 220, 110, 15, 140),
        (-190, -455, 150, 18, 95), (210, -455, 145, 16, 95),
        (-200, 455, 150, 17, 95), (200, 455, 145, 15, 95),
    ]
    for idx, (hx, hz, hw, hh, hd) in enumerate(hill_specs, start=1):
        nature.append(b.part(f"OuterHill_{idx}", (hw, hh, hd), (hx, hh * 0.32, hz), (56, 72, 48), "Grass"))

    # Exclusion zones so trees/rocks NEVER spawn inside Courtyard, Highways, Ring Road, or Buildings
    def is_clear_for_nature(x: float, z: float) -> bool:
        if abs(x) < 152 and abs(z) < 152:
            return False  # Inside max 100% expanded base perimeter
        if abs(x) < 28 or abs(z) < 28:
            return False  # Cardinal highways
        if abs(abs(x) - 345) < 24 or abs(abs(z) - 345) < 24:
            return False  # Ring boulevard
        poi_centers = [
            (-75, -255, 42), (-22, -305, 34), (72, -265, 36), (128, -295, 24),
            (275, -62, 40), (265, 72, 34), (-74, 255, 32), (-142, 285, 30),
            (72, 268, 42), (-290, -46, 44), (-285, 58, 30), (-362, -352, 30),
        ]
        for px, pz, rad in poi_centers:
            if math.hypot(x - px, z - pz) < rad:
                return False
        return True

    tree_count = 0
    attempts = 0
    while tree_count < 48 and attempts < 400:
        attempts += 1
        tx = rng.uniform(-440, 440)
        tz = rng.uniform(-440, 440)
        if not is_clear_for_nature(tx, tz):
            continue
        tree_count += 1
        is_dead = (tree_count % 6 == 0)
        trunk_h = rng.uniform(9.5, 17.5)
        trunk_r = rng.uniform(1.5, 2.5)
        rot_y = rng.uniform(0, 360)
        t_parts = [
            b.part(f"Trunk_{tree_count}", (trunk_r, trunk_h, trunk_r), (tx, trunk_h * 0.5, tz), (74, 54, 38) if not is_dead else (64, 58, 52), "Wood", rot=(0, rot_y, 0))
        ]
        if not is_dead:
            c_col = (rng.randint(36, 56), rng.randint(68, 92), rng.randint(38, 54))
            c1 = rng.uniform(8.0, 12.5)
            t_parts.append(b.part(f"CanopyA_{tree_count}", (c1, 6.2, c1), (tx, trunk_h + 1.2, tz), c_col, "Grass", rot=(0, rot_y + 18, 0)))
            t_parts.append(b.part(f"CanopyB_{tree_count}", (c1 * 0.68, 5.2, c1 * 0.68), (tx, trunk_h + 5.6, tz), c_col, "Grass", rot=(0, rot_y + 42, 0)))
        else:
            t_parts.append(b.part(f"DeadBranch_{tree_count}", (7.0, 1.0, 1.0), (tx + 1.8, trunk_h * 0.78, tz), (64, 58, 52), "Wood", rot=(0, rot_y, 28)))
        nature.append(b.model(f"OuterTree_{tree_count}", t_parts))

    # 18 Boulder outcrops & fallen mossy logs
    rock_count = 0
    attempts = 0
    while rock_count < 18 and attempts < 200:
        attempts += 1
        rx = rng.uniform(-420, 420)
        rz = rng.uniform(-420, 420)
        if not is_clear_for_nature(rx, rz):
            continue
        rock_count += 1
        rw = rng.uniform(4.5, 10.5)
        rh = rng.uniform(2.8, 6.2)
        rd = rng.uniform(4.5, 9.5)
        nature.append(
            b.part(f"OuterBoulder_{rock_count}", (rw, rh, rd), (rx, rh * 0.42, rz), (88, 92, 96), "Slate", rot=(rng.uniform(-6, 6), rng.uniform(0, 180), rng.uniform(-6, 6)))
        )

    return b.folder(
        "OuterWorld",
        [
            b.folder("RoadNetwork", roads),
            b.folder("Buildings", buildings),
            b.folder("Vehicles", vehicles),
            b.folder("Nature", nature),
            b.folder("LootSpawns", loot_spawns),
            b.folder("LockedDoors", locked_doors),
            b.folder("SurvivorNotes", survivor_notes),
        ],
    )


def build_place_xml() -> str:
    b = RbxlxBuilder()

    # Workspace (StreamingEnabled = true for smooth 1,100x1,100 Outer World performance)
    workspace_item = b.item(
        "Workspace",
        [
            b.prop_string("Name", "Workspace"),
            b.prop_bool("StreamingEnabled", True),
        ],
        build_courtyard_arena(b),
    )

    # Lighting (Stage 1 Overcast Outbreak baseline — dynamically blended by WeatherController & GameManager)
    lighting_item = b.item(
        "Lighting",
        [
            b.prop_string("Name", "Lighting"),
            b.prop_string("TimeOfDay", "16:54:00"),
            b.prop_float("Brightness", 2.05),
            b.prop_bool("GlobalShadows", True),
            b.prop_color3("Ambient", 108, 118, 134),
            b.prop_color3("OutdoorAmbient", 128, 138, 154),
            b.prop_color3("FogColor", 68, 76, 88),
            b.prop_float("FogStart", 140.0),
            b.prop_float("FogEnd", 820.0),
        ],
    )

    # ReplicatedStorage: Shared/* + all 32 Remotes (27 RemoteEvents + 5 RemoteFunctions)
    remote_event_names = (
        "FireWeapon",
        "ReloadWeapon",
        "EquipWeapon",
        "WeaponAction",
        "SprintToggle",
        "SkipIntermission",
        "GameStateUpdate",
        "PlayerStateUpdate",
        "DamageEffect",
        "KillFeed",
        "DefenseStateUpdate",
        "OuterWorldStateUpdate",
        "LootCollected",
        "SurvivorNoteOpen",
        "WeatherFlash",
        "StartEndlessWave",
        "BossStateUpdate",
        "UpgradeChoiceOpen",
        "PlayerUpgradesUpdate",
        "BaseEvolutionUpdate",
        "BlackMarketOpen",
        "PlayerGearUpdate",
        "UseEquipmentItem",
        "TacticalScannerPulse",
        "MilestoneUnlocked",
        "WorldEventUpdate",
        "ProfileUpdate",
        "KillStreakUpdate",
        "WaveDebrief",
        "BaseUnderAttack",
        "ContractUpdate",
        "CosmeticUpdate",
        "PowerupStateUpdate",
        "RewardsCodexUpdate",
    )
    remote_function_names = (
        "BuyItem",
        "DefenseAction",
        "PickUpgradeChoice",
        "BlackMarketAction",
        "ClaimMilestoneReward",
        "CosmeticAction",
        "RewardsAction",
    )
    remotes_children = [b.item("RemoteEvent", [b.prop_string("Name", name)]) for name in remote_event_names]
    remotes_children.extend(b.item("RemoteFunction", [b.prop_string("Name", name)]) for name in remote_function_names)

    replicated_storage = b.item(
        "ReplicatedStorage",
        [b.prop_string("Name", "ReplicatedStorage")],
        [
            b.folder(
                "Shared",
                [
                    b.script_item("ModuleScript", "GameConfig", SRC_DIR / "shared" / "GameConfig.luau"),
                    b.script_item("ModuleScript", "WeaponAudio", SRC_DIR / "client" / "WeaponAudio.luau"),
                    b.script_item("ModuleScript", "WeaponIconFactory", SRC_DIR / "shared" / "WeaponIconFactory.luau"),
                    b.script_item("ModuleScript", "IconArtFactory", SRC_DIR / "shared" / "IconArtFactory.luau"),
                    b.script_item("ModuleScript", "TacticalUIKit", SRC_DIR / "shared" / "TacticalUIKit.luau"),
                ],
            ),
            b.folder("Remotes", remotes_children),
        ],
    )

    # ServerScriptService: All 16 Service ModuleScripts + GameManager Orchestrator Script
    server_modules = (
        "AchievementService",
        "BaseEvolutionService",
        "BaseExpansionService",
        "BlackMarketService",
        "CosmeticService",
        "DataService",
        "DefenseUpgradeService",
        "ExplorationService",
        "LootService",
        "MilestoneService",
        "PowerupService",
        "RewardsAndCodexService",
        "TurretService",
        "UpgradeChoiceService",
        "WeaponService",
        "WorldEventService",
        "ZombieService",
    )
    server_children = [
        b.script_item("ModuleScript", mod_name, SRC_DIR / "server" / f"{mod_name}.luau")
        for mod_name in server_modules
    ]
    server_children.append(b.script_item("Script", "GameManager", SRC_DIR / "server" / "GameManager.server.luau"))
    server_script_service = b.item(
        "ServerScriptService",
        [b.prop_string("Name", "ServerScriptService")],
        server_children,
    )

    # StarterPlayer -> StarterPlayerScripts: All 12 Client LocalScripts
    client_scripts = (
        "BlackMarketUI",
        "DefenseUI",
        "HUDController",
        "InventoryUI",
        "MilestoneAndEventUI",
        "RewardsHubUI",
        "ShopUI",
        "SprintController",
        "TacticalRadar",
        "UpgradeChoiceUI",
        "WeaponAnimController",
        "WeaponClient",
        "WeatherController",
        "ZombiesIndexUI",
    )
    starter_player_scripts = b.item(
        "StarterPlayerScripts",
        [b.prop_string("Name", "StarterPlayerScripts")],
        [
            b.script_item("LocalScript", script_name, SRC_DIR / "client" / f"{script_name}.client.luau")
            for script_name in client_scripts
        ],
    )
    starter_character_scripts = b.item(
        "StarterCharacterScripts",
        [b.prop_string("Name", "StarterCharacterScripts")],
    )
    starter_player = b.item(
        "StarterPlayer",
        [b.prop_string("Name", "StarterPlayer")],
        [starter_player_scripts, starter_character_scripts],
    )

    # Standard Roblox services (explicitly enable modern TextChatService so deprecated Legacy ChatMain never loads)
    players_service = b.item("Players", [b.prop_string("Name", "Players")])
    starter_gui = b.item("StarterGui", [b.prop_string("Name", "StarterGui")])
    starter_pack = b.item("StarterPack", [b.prop_string("Name", "StarterPack")])
    sound_service = b.item("SoundService", [b.prop_string("Name", "SoundService")])
    chat_service = b.item(
        "Chat",
        [
            b.prop_string("Name", "Chat"),
            b.prop_bool("IsAutoMigrated", True),
            b.prop_bool("LoadDefaultChat", False),
        ],
    )
    text_chat_service = b.item(
        "TextChatService",
        [
            b.prop_string("Name", "TextChatService"),
            b.prop_token("ChatVersion", 1),  # Enum.ChatVersion.TextChatService
            b.prop_bool("IsLegacyChatDisabled", True),
            b.prop_bool("CreateDefaultCommands", True),
            b.prop_bool("CreateDefaultTextChannels", True),
        ],
    )

    services_xml = "\n".join(
        [
            workspace_item,
            players_service,
            lighting_item,
            replicated_storage,
            server_script_service,
            starter_gui,
            starter_pack,
            starter_player,
            sound_service,
            chat_service,
            text_chat_service,
        ]
    )

    return (
        '<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
        'xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">\n'
        "<External>null</External>\n"
        "<External>nil</External>\n"
        f"{services_xml}\n"
        "</roblox>\n"
    )


def main() -> None:
    xml_output = build_place_xml()
    OUTPUT_FILE.write_text(xml_output, encoding="utf-8")
    print(f"Built Roblox place file: {OUTPUT_FILE} ({len(xml_output):,} bytes)")


if __name__ == "__main__":
    main()
