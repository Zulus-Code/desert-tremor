#!/usr/bin/env python3
"""Deterministic Blender 5.3 generator for Phase 4 (#38) GeoTec M5 Quiet Tunnel assets.

Updates:
- assets/models/source/geotec_tunnel.blend: clean Blender workbench with all 5 tunnel assets.
- assets/models/geotec_mine.glb: adds TunnelPortal, TunnelGalleryBay, TunnelWarningSign,
  TunnelMineCart, TunnelBumper; preserves existing GeoTecDrillRig, MinePortal,
  SeismicGenerator, and SeismicGeneratorWreck untouched.

Usage:
    blender -b --factory-startup --python tools/build_geotec_tunnel_assets.py
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parent.parent
TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import build_pss_assets as pss  # noqa: E402
import build_story_assets as story  # noqa: E402

GEOTEC_GLB = ROOT / "assets" / "models" / "geotec_mine.glb"
TUNNEL_SOURCE_BLEND = ROOT / "assets" / "models" / "source" / "geotec_tunnel.blend"

# Industrial GeoTec underground mine gallery palette (sRGB, matched to M5 dark slate terrain).
COL_CONCRETE_HEAVY = (0.34, 0.34, 0.35)
COL_CONCRETE_MID = (0.47, 0.46, 0.45)
COL_CONCRETE_TRIM = (0.58, 0.56, 0.52)
COL_SLATE_ROCK = (0.28, 0.27, 0.27)
COL_SLATE_CAP = (0.37, 0.35, 0.34)
COL_GEOTEC_AMBER = (0.94, 0.64, 0.16)
COL_GEOTEC_YELLOW = (0.95, 0.80, 0.22)
COL_DUCT_GALV = (0.55, 0.59, 0.63)
COL_CABLE_TEAL = (0.20, 0.68, 0.72)
COL_RUST_ORE = (0.44, 0.24, 0.14)
COL_DARK_ORE = (0.19, 0.18, 0.19)
COL_SIGN_WHITE = (0.88, 0.88, 0.84)


class TunnelMeshBuilder(story.StoryMeshBuilder):
    """GeoTec reinforced concrete portal, ribbed arch gallery, and mining hardware builder."""

    def arch_rib(self, y_pos: float, half_w: float = 6.95, height: float = 6.75) -> None:
        """Heavy steel I-beam arched support rib hugging inner tunnel walls and roof."""
        # Left & right vertical steel stanchions + angled haunch knees + overhead beam
        for sx in (-1.0, 1.0):
            x_w = sx * half_w
            self.box((x_w, y_pos, 2.45), (0.36, 0.42, 4.9), pss.COL_STEEL_DARK)
            self.box((x_w - sx * 0.16, y_pos, 2.45), (0.09, 0.28, 4.7), COL_GEOTEC_AMBER)
            # Angled shoulder brace up to ceiling crown
            self.strut((x_w - sx * 0.10, y_pos, 4.65), (sx * (half_w - 1.95), y_pos, height - 0.15), 0.22, pss.COL_STEEL_MID)
            self.strut((x_w - sx * 0.24, y_pos, 4.15), (sx * (half_w - 2.65), y_pos, height - 0.32), 0.11, COL_GEOTEC_AMBER)
        # Overhead girder truss spanning roof width
        self.box((0.0, y_pos, height), ((half_w - 1.7) * 2.0, 0.44, 0.42), pss.COL_STEEL_DARK)
        self.box((0.0, y_pos, height - 0.22), ((half_w - 2.2) * 2.0, 0.24, 0.12), pss.COL_STEEL_LIGHT)


def _build_tunnel_gallery_bay(mat: bpy.types.Material) -> bpy.types.Object:
    """14.0m ribbed mine tunnel gallery bay with ventilation duct, cable trays & rock cap.
    Axis convention: Y in [-7.0, +7.0] (14m span along tunnel), clear drive X in [-6.4, +6.4], Z in [0..6.3m].
    """
    b = TunnelMeshBuilder("TunnelGalleryBay")

    # Left & right sloped concrete wall batter + crash curbs (X beyond +-6.6m keeps drive clear)
    for sx in (-1.0, 1.0):
        # Crash jersey barrier curb protecting lower walls (-6.7..+6.7 clear)
        b.tapered_box((sx * 6.95, 0.0, 0.45), (0.85, 14.05), (0.48, 14.05), 0.90, COL_CONCRETE_MID)
        b.box((sx * 6.66, 0.0, 0.82), (0.14, 14.02, 0.16), COL_GEOTEC_YELLOW)
        # Reinforced concrete structural wall panels (thick dark concrete + vertical pilasters)
        b.box((sx * 7.65, 0.0, 3.35), (1.30, 14.04, 6.70), COL_CONCRETE_HEAVY)
        # Outer bedrock earth shoulder covering wall exterior into ridge terrain (sunk to Z=-1.4m)
        b.tapered_box((sx * 8.65, 0.0, 2.40), (1.75, 14.04), (1.10, 14.04), 7.60, COL_SLATE_ROCK)

    # Thick arched concrete roof deck & slate rock overburden cap (replaces bare flat BoxMesh)
    b.box((0.0, 0.0, 7.25), (16.4, 14.05, 0.95), COL_CONCRETE_HEAVY)
    for sx in (-1.0, 1.0):
        b.box((sx * 5.65, 0.0, 6.30), (3.4, 14.05, 0.72), COL_CONCRETE_HEAVY, rot_deg=(0.0, sx * 24.0, 0.0))
    # Contoured rock ridge overburden blanket over the concrete roof
    b.tapered_box((0.0, 0.0, 8.25), (17.2, 14.05), (11.8, 14.05), 1.45, COL_SLATE_ROCK)
    b.tapered_box((-1.2, 0.0, 9.20), (11.2, 14.02), (7.6, 13.80), 0.85, COL_SLATE_CAP)

    # Three heavy ribbed steel arch frames inside the 14m bay (-4.6, 0.0, +4.6)
    for ry in (-4.65, 0.0, 4.65):
        b.arch_rib(ry, half_w=6.88, height=6.62)

    # Continuous overhead round ventilation duct along +X ceiling corner (X=+4.75, Z=5.35)
    b.cyl((4.75, 0.0, 5.35), 0.56, 0.56, 14.05, 10, COL_DUCT_GALV, rot_deg=(90.0, 0.0, 0.0))
    for fy in (-6.8, -2.2, 2.2, 6.8):
        b.cyl((4.75, fy, 5.35), 0.64, 0.64, 0.16, 10, pss.COL_STEEL_DARK, rot_deg=(90.0, 0.0, 0.0))
        b.strut((4.75, fy, 5.90), (5.55, fy, 6.65), 0.06, pss.COL_STEEL_MID)

    # Cable tray rack + amber/teal power conduits along -X inner wall (X=-6.68, Z=2.95)
    b.box((-6.72, 0.0, 2.95), (0.28, 14.04, 0.14), pss.COL_STEEL_MID)
    b.cyl((-6.65, 0.0, 3.06), 0.065, 0.065, 14.04, 6, COL_GEOTEC_AMBER, rot_deg=(90.0, 0.0, 0.0))
    b.cyl((-6.65, 0.0, 3.22), 0.055, 0.055, 14.04, 6, COL_CABLE_TEAL, rot_deg=(90.0, 0.0, 0.0))
    for by in (-4.65, 0.0, 4.65):
        b.box((-6.78, by, 2.86), (0.38, 0.14, 0.22), pss.COL_STEEL_DARK)
        # Recessed emergency lamp housings on both ribs
        for lx in (-6.62, 6.62):
            b.box((lx, by, 3.85), (0.16, 0.44, 0.24), pss.COL_STEEL_DARK)

    return b.build_object(mat)


def _build_tunnel_portal(mat: bpy.types.Material) -> bpy.types.Object:
    """Reinforced GeoTec mine-head concrete & steel tunnel portal with 'SECTOR 5' overhead sign.
    -Y faces outward approach road, +Y connects inward to TunnelGalleryBay. Origin Z=0.
    """
    b = TunnelMeshBuilder("TunnelPortal")

    # Flared wing concrete headwalls anchored to Z=-1.8m & flanking slate rock embankments
    for sx in (-1.0, 1.0):
        # Main concrete portal pier framing drive mouth (X=+-7.85m, clear opening +-6.6m)
        b.tapered_box((sx * 7.85, -1.35, 3.60), (2.55, 4.90), (2.05, 4.10), 8.80, COL_CONCRETE_MID)
        b.tapered_box((sx * 7.85, -3.55, 1.85), (2.20, 2.10), (1.35, 1.05), 5.10, COL_CONCRETE_HEAVY)
        # Flared angled wing retaining walls catching mountain slope
        b.tapered_box((sx * 10.6, -2.55, 2.35), (4.60, 2.80), (3.60, 2.10), 6.40, COL_CONCRETE_HEAVY, rot_deg=(0.0, 0.0, sx * 24.0))
        b.tapered_box((sx * 12.2, 0.85, 3.10), (5.20, 6.20), (3.80, 4.60), 8.20, COL_SLATE_ROCK, rot_deg=(0.0, 0.0, -sx * 12.0))
        # High-visibility black/amber chevron bumper stripes on portal cheek pillars
        for hi in range(5):
            hz = 0.65 + float(hi) * 0.56
            hcol = COL_GEOTEC_AMBER if hi % 2 == 0 else pss.COL_STEEL_DARK
            b.box((sx * 6.56, -2.55, hz), (0.12, 0.95, 0.42), hcol)

    # Heavy concrete collar lintel & steel gantry visor over entrance (-Y front at -3.9m)
    b.tapered_box((0.0, -1.65, 7.65), (18.8, 5.20), (17.2, 4.40), 2.30, COL_CONCRETE_MID)
    b.box((0.0, -3.95, 6.95), (14.4, 0.62, 0.95), pss.COL_STEEL_DARK)
    b.box((0.0, -4.18, 6.62), (14.1, 0.24, 0.22), COL_GEOTEC_AMBER)

    # Slate rock brow banked naturally over the concrete portal roof (+Y blends into mountain ridge)
    b.tapered_box((0.0, 0.15, 9.15), (22.0, 7.4), (14.5, 5.4), 2.15, COL_SLATE_ROCK)
    b.tapered_box((-2.2, 1.15, 10.45), (12.5, 5.8), (8.2, 4.0), 1.45, COL_SLATE_CAP)

    # Rooftop GeoTec ventilation exhaust fan housing & beacon stanchions above collar
    b.cyl((4.4, -2.4, 8.25), 0.78, 0.72, 1.25, 10, pss.COL_STEEL_MID, rot_deg=(90.0, 0.0, 0.0))
    b.cyl((4.4, -3.05, 8.25), 0.64, 0.64, 0.15, 10, pss.COL_STEEL_DARK, rot_deg=(90.0, 0.0, 0.0))
    for bx in (-6.2, 6.2):
        b.box((bx, -4.18, 7.55), (0.34, 0.34, 0.34), COL_GEOTEC_YELLOW)

    # Large industrial header signboard ("СЕКТОР 5 · СКАЛЬНОЕ ОСНОВАНИЕ") mounted front center
    b.box((0.0, -4.25, 7.45), (7.8, 0.16, 1.38), pss.COL_STEEL_DARK)
    b.box((0.0, -4.34, 7.45), (7.45, 0.06, 1.12), COL_GEOTEC_AMBER)
    b.box((0.0, -4.37, 7.45), (7.10, 0.05, 0.88), pss.COL_STEEL_DARK)
    # Stylized high-contrast geometric header bars ("SECTOR 5" emblem + safety chevron bars)
    b.box((-2.75, -4.40, 7.45), (0.88, 0.06, 0.64), COL_GEOTEC_YELLOW)
    b.box((-2.75, -4.43, 7.45), (0.48, 0.04, 0.36), pss.COL_STEEL_DARK)
    for bi in range(6):
        b.box((-1.35 + float(bi) * 0.88, -4.40, 7.58), (0.62, 0.05, 0.24), COL_SIGN_WHITE)
        b.box((-1.35 + float(bi) * 0.88, -4.40, 7.26), (0.68, 0.05, 0.14), COL_GEOTEC_AMBER if bi % 2 == 0 else COL_CABLE_TEAL)

    return b.build_object(mat)


def _build_tunnel_warning_sign(mat: bpy.types.Material) -> bpy.types.Object:
    """Roadside GeoTec 'SECTOR 5 / BEDROCK TUNNEL' industrial portal approach sign on twin posts. Base Z=0."""
    b = TunnelMeshBuilder("TunnelWarningSign")

    for sx in (-0.95, 0.95):
        b.cyl((sx, 0.0, 1.30), 0.085, 0.075, 3.60, 8, pss.COL_STEEL_MID)
        b.box((sx, 0.0, 0.0), (0.34, 0.34, 0.36), COL_CONCRETE_HEAVY)
    # Wide yellow/dark-steel industrial signboard panel (Z=2.15..3.25)
    b.box((0.0, 0.06, 2.65), (2.75, 0.12, 1.25), pss.COL_STEEL_DARK)
    b.box((0.0, -0.01, 2.65), (2.55, 0.05, 1.08), COL_GEOTEC_AMBER)
    b.box((0.0, -0.04, 2.68), (2.30, 0.04, 0.72), pss.COL_STEEL_DARK)
    # Crisp schematic legend strips ("5" diamond + bedrock arrow lines)
    b.box((-0.78, -0.07, 2.68), (0.46, 0.04, 0.46), COL_GEOTEC_YELLOW, rot_deg=(0.0, 45.0, 0.0))
    for li, lcol in enumerate([COL_SIGN_WHITE, COL_CABLE_TEAL, COL_GEOTEC_AMBER]):
        b.box((0.36, -0.07, 2.86 - float(li) * 0.18), (1.35, 0.04, 0.10), lcol)
    # Beacon cap light on left post
    b.cyl((-0.95, 0.0, 3.36), 0.14, 0.12, 0.24, 8, COL_GEOTEC_YELLOW)

    return b.build_object(mat)


def _build_tunnel_mine_cart(mat: bpy.types.Material) -> bpy.types.Object:
    """Abandoned GeoTec ore minecart on a short timber-tie rail section. Base Z=0."""
    b = TunnelMeshBuilder("TunnelMineCart")

    # Short weathered rail track bed (-Y..+Y 3.2m)
    for ty in (-1.2, -0.4, 0.4, 1.2):
        b.box((0.0, ty, 0.04), (1.32, 0.18, 0.08), pss.COL_WOOD)
    for rx in (-0.48, 0.48):
        b.box((rx, 0.0, 0.10), (0.07, 3.15, 0.08), pss.COL_STEEL_LIGHT)

    # Steel cart undercarriage + 4 flanged wheels + ore hopper body + GeoTec amber stripe
    for wx in (-0.48, 0.48):
        for wy in (-0.65, 0.65):
            b.cyl((wx, wy, 0.30), 0.19, 0.19, 0.10, 10, pss.COL_STEEL_DARK, rot_deg=(0.0, 90.0, 0.0))
            b.cyl((wx, wy, 0.30), 0.09, 0.09, 0.13, 8, COL_RUST_ORE, rot_deg=(0.0, 90.0, 0.0))
    b.box((0.0, 0.0, 0.42), (1.12, 1.88, 0.14), pss.COL_STEEL_DARK)
    # Flared rusted steel hopper tub
    b.tapered_box((0.0, 0.0, 0.88), (1.02, 1.72), (1.36, 2.12), 0.82, COL_RUST_ORE)
    b.box((0.0, 0.0, 1.29), (1.42, 2.18, 0.08), pss.COL_STEEL_DARK)
    for sx in (-0.64, 0.64):
        b.box((sx, 0.0, 0.92), (0.06, 1.75, 0.16), COL_GEOTEC_AMBER)
    # Chunky crushed dark slate ore load heaped in hopper
    b.tapered_box((0.0, 0.15, 1.36), (1.05, 1.55), (0.58, 0.95), 0.42, COL_DARK_ORE, rot_deg=(6.0, -4.0, 12.0))
    b.box((-0.24, -0.35, 1.34), (0.48, 0.56, 0.34), COL_SLATE_ROCK, rot_deg=(-8.0, 12.0, -18.0))

    return b.build_object(mat)


def _build_tunnel_bumper(mat: bpy.types.Material) -> bpy.types.Object:
    """Heavy industrial tunnel portal wheel-guard bumper barrier with amber hazard stripes. Base Z=0."""
    b = TunnelMeshBuilder("TunnelBumper")

    b.tapered_box((0.0, 0.0, 0.36), (2.40, 0.85), (2.20, 0.48), 0.86, COL_CONCRETE_HEAVY)
    b.box((0.0, 0.0, 0.62), (2.28, 0.54, 0.22), COL_GEOTEC_AMBER)
    for sx in (-0.75, 0.0, 0.75):
        b.box((sx, -0.27, 0.62), (0.28, 0.05, 0.24), pss.COL_STEEL_DARK)
    b.cyl((-0.95, 0.0, 0.94), 0.08, 0.07, 0.42, 8, pss.COL_STEEL_MID)
    b.cyl((-0.95, 0.0, 1.18), 0.11, 0.09, 0.16, 8, COL_GEOTEC_YELLOW)

    return b.build_object(mat)


def _build_source_workbench() -> None:
    """Saves organized Phase 4 tunnel assets to assets/models/source/geotec_tunnel.blend."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = pss._ensure_landmark_material()
    mat.name = "GeoTekLandmarkMat"

    builders = [
        ("TunnelPortal", _build_tunnel_portal, Vector((-18.0, 0.0, 0.0))),
        ("TunnelGalleryBay", _build_tunnel_gallery_bay, Vector((6.0, 0.0, 0.0))),
        ("TunnelWarningSign", _build_tunnel_warning_sign, Vector((20.0, -3.0, 0.0))),
        ("TunnelMineCart", _build_tunnel_mine_cart, Vector((20.0, 2.5, 0.0))),
        ("TunnelBumper", _build_tunnel_bumper, Vector((20.0, 6.5, 0.0))),
    ]
    for _name, fn, pos in builders:
        obj = fn(mat)
        obj.location = pos

    TUNNEL_SOURCE_BLEND.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(TUNNEL_SOURCE_BLEND))


def _update_geotec_pack(replacements: dict[str, callable]) -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(GEOTEC_GLB))
    mat = bpy.data.materials.get("GeoTekLandmarkMat")
    if mat is None:
        mat = pss._ensure_landmark_material()
        mat.name = "GeoTekLandmarkMat"

    for obj in list(bpy.data.objects):
        if obj.name in replacements and obj.type == "MESH":
            old_mesh = obj.data
            bpy.data.objects.remove(obj, do_unlink=True)
            if old_mesh.users == 0:
                bpy.data.meshes.remove(old_mesh)
        elif obj.type == "MESH" and obj.data.color_attributes:
            obj.data.color_attributes.active_color = obj.data.color_attributes[0]

    for builder_fn in replacements.values():
        builder_fn(mat)

    bpy.ops.export_scene.gltf(
        filepath=str(GEOTEC_GLB),
        export_format="GLB",
        export_vertex_color="MATERIAL",
    )


def main() -> None:
    _build_source_workbench()
    _update_geotec_pack(
        {
            "TunnelPortal": _build_tunnel_portal,
            "TunnelGalleryBay": _build_tunnel_gallery_bay,
            "TunnelWarningSign": _build_tunnel_warning_sign,
            "TunnelMineCart": _build_tunnel_mine_cart,
            "TunnelBumper": _build_tunnel_bumper,
        }
    )
    print("Built Phase 4 (#38) GeoTec tunnel portal & gallery assets cleanly (geotec_tunnel.blend + geotec_mine.glb).")


if __name__ == "__main__":
    main()
