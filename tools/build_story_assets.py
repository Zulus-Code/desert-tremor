#!/usr/bin/env python3
"""Deterministic Blender 5.3 generator for Phase 2 (#33) bomb mockups & M1-M6 story props.

Updates:
- assets/models/lore_props.glb: upgrades GeoTecProbe (dual-surface with emissive beacon) and
  adds GeoTecRelay, GeoTecEquipmentPack, CableRun; preserves PssGarage, PssHq, PssRoadSign.
- assets/models/mission_landmarks.glb: adds BombCharge, ThermoBombCharge, CattleSkeletonCluster,
  ValPickup, FarmerVal, PssLogTerminal, EarlAmmoCrate, AcidReconSet, RockRouteMarker,
  GeoTecArchiveContainer, GeoTecMobileLab, QuarryRubble; preserves Phase 1 & base landmarks.

Usage:
    blender -b --factory-startup --python tools/build_story_assets.py
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

ROOT = Path(__file__).resolve().parent.parent
if str(Path(__file__).resolve().parent) not in sys.path:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

import build_pss_assets as pss  # noqa: E402

COL_BONE = (0.88, 0.84, 0.74)
COL_BONE_SHADE = (0.72, 0.66, 0.54)
COL_SCORCH_DARK = (0.20, 0.16, 0.12)
COL_HAZMAT_LIME = (0.44, 0.84, 0.24)
COL_ACID_GLOW = (0.48, 0.98, 0.28)
COL_BRASS = (0.84, 0.68, 0.28)
COL_SKIN = (0.76, 0.56, 0.42)
COL_BEACON_ORANGE = (1.0, 0.34, 0.12)


class StoryMeshBuilder(pss.MeshBuilder):
    """Extends MeshBuilder with dual-surface emissive beacon/display tagging."""

    def __init__(self, name: str) -> None:
        super().__init__(name)
        self.midx_layer = self.bm.faces.layers.int.new("midx")

    def _tag_new_faces(
        self,
        geom: list,
        color: tuple[float, float, float],
        mat_idx: int = 0,
    ) -> None:
        cidx = self._color_idx(color)
        verts = {g for g in geom if isinstance(g, bmesh.types.BMVert)}
        for f in self.bm.faces:
            if all(v in verts for v in f.verts):
                f[self.cidx_layer] = cidx
                f[self.midx_layer] = mat_idx

    def _tag_face(
        self,
        face: bmesh.types.BMFace,
        color: tuple[float, float, float],
        mat_idx: int = 0,
    ) -> None:
        face[self.cidx_layer] = self._color_idx(color)
        face[self.midx_layer] = mat_idx

    def box(
        self,
        center: tuple[float, float, float],
        size: tuple[float, float, float],
        color: tuple[float, float, float],
        rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0),
        emissive: bool = False,
    ) -> None:
        mat = self._xform_mat(center, rot_deg) @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=mat)
        self._tag_new_faces(res["verts"], color, 1 if emissive else 0)

    def cyl(
        self,
        center: tuple[float, float, float],
        r_bot: float,
        r_top: float,
        depth: float,
        segments: int,
        color: tuple[float, float, float],
        rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0),
        emissive: bool = False,
    ) -> None:
        mat = self._xform_mat(center, rot_deg)
        res = bmesh.ops.create_cone(
            self.bm,
            cap_ends=True,
            cap_tris=False,
            segments=segments,
            radius1=r_bot,
            radius2=r_top,
            depth=depth,
            matrix=mat,
        )
        self._tag_new_faces(res["verts"], color, 1 if emissive else 0)

    def sphere(
        self,
        center: tuple[float, float, float],
        radius: float,
        color: tuple[float, float, float],
        scale: tuple[float, float, float] = (1.0, 1.0, 1.0),
        subdivisions: int = 1,
        emissive: bool = False,
    ) -> None:
        mat = Matrix.Translation(Vector(center)) @ Matrix.Diagonal((scale[0], scale[1], scale[2], 1.0))
        res = bmesh.ops.create_icosphere(self.bm, subdivisions=subdivisions, radius=radius, matrix=mat)
        self._tag_new_faces(res["verts"], color, 1 if emissive else 0)

    def build_dual_object(
        self,
        mat: bpy.types.Material,
        glow_mat: bpy.types.Material | None = None,
    ) -> bpy.types.Object:
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        self.bm.faces.ensure_lookup_table()
        face_cidx = [int(f[self.cidx_layer]) for f in self.bm.faces]
        face_midx = [int(f[self.midx_layer]) for f in self.bm.faces]
        self.bm.faces.layers.int.remove(self.cidx_layer)
        self.bm.faces.layers.int.remove(self.midx_layer)

        mesh = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(mesh)
        self.bm.free()

        attr = mesh.color_attributes.new(name="Color", type="BYTE_COLOR", domain="CORNER")
        mesh.color_attributes.active_color = attr
        mesh.color_attributes.render_color_index = 0
        has_emissive = glow_mat is not None and any(m == 1 for m in face_midx)

        mesh.materials.append(mat)
        if has_emissive and glow_mat is not None:
            mesh.materials.append(glow_mat)

        for poly_idx, poly in enumerate(mesh.polygons):
            cidx = face_cidx[poly_idx] if poly_idx < len(face_cidx) else 0
            col = self._palette[cidx]
            rgba = (col[0], col[1], col[2], 1.0)
            for loop_idx in poly.loop_indices:
                attr.data[loop_idx].color_srgb = rgba
            if has_emissive and poly_idx < len(face_midx):
                poly.material_index = face_midx[poly_idx]

        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


def _ensure_glow_material() -> bpy.types.Material:
    mat = bpy.data.materials.get("BombBeaconMat")
    if mat is None:
        mat = bpy.data.materials.new(name="BombBeaconMat")
    if not mat.use_nodes:
        mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    if "Base Color" in bsdf.inputs:
        bsdf.inputs["Base Color"].default_value = (1.0, 0.36, 0.14, 1.0)
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (1.0, 0.30, 0.10, 1.0)
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = 3.2
    if "Roughness" in bsdf.inputs:
        bsdf.inputs["Roughness"].default_value = 0.25
    return mat


def _build_bomb_charge(mat: bpy.types.Material, glow_mat: bpy.types.Material) -> bpy.types.Object:
    """Seismic explosive pack (BombCharge) for M2, M4 twin charges & ARCH_BOMB. Base at Z=0."""
    b = StoryMeshBuilder("BombCharge")

    # Heavy steel skid & corner shock feet (Z: 0..0.14)
    for fx in (-0.52, 0.52):
        for fy in (-0.38, 0.38):
            b.box((fx, fy, 0.045), (0.18, 0.16, 0.09), pss.COL_PSS_AMBER)
        b.box((fx, 0.0, 0.09), (0.14, 0.86, 0.07), pss.COL_STEEL_DARK)
    b.box((0.0, 0.0, 0.13), (1.16, 0.84, 0.07), pss.COL_STEEL_DARK)
    # Grab handles on ends
    for hx in (-0.61, 0.61):
        b.box((hx, 0.0, 0.22), (0.06, 0.52, 0.06), pss.COL_PSS_AMBER)

    # Ribbed horizontal explosive cylinder + end caps + hazard stripe
    b.cyl((0.0, 0.0, 0.44), 0.29, 0.29, 0.96, 12, pss.COL_RED_PAINT, rot_deg=(0.0, 90.0, 0.0))
    for rx in (-0.45, -0.18, 0.18, 0.45):
        b.cyl((rx, 0.0, 0.44), 0.315, 0.315, 0.06, 12, pss.COL_STEEL_MID, rot_deg=(0.0, 90.0, 0.0))
    b.cyl((0.0, 0.0, 0.44), 0.305, 0.305, 0.14, 12, pss.COL_PSS_AMBER, rot_deg=(0.0, 90.0, 0.0))
    for ex in (-0.49, 0.49):
        b.cyl((ex, 0.0, 0.44), 0.23, 0.19, 0.07, 10, pss.COL_STEEL_DARK, rot_deg=(0.0, 90.0, 0.0))

    # Cinch straps & ratchet tensioners clamping canister to skid
    for sx in (-0.30, 0.30):
        b.box((sx, 0.0, 0.44), (0.08, 0.65, 0.62), pss.COL_PSS_AMBER)
        b.box((sx, -0.34, 0.30), (0.10, 0.08, 0.16), pss.COL_STEEL_LIGHT)
        b.box((sx, 0.34, 0.30), (0.10, 0.08, 0.16), pss.COL_STEEL_LIGHT)

    # Side-angled digital timer module + glowing countdown face (surface 1)
    b.box((0.0, -0.33, 0.56), (0.42, 0.16, 0.26), pss.COL_STEEL_DARK, rot_deg=(24.0, 0.0, 0.0))
    b.box((0.0, -0.39, 0.58), (0.34, 0.05, 0.16), pss.COL_STEEL_MID, rot_deg=(24.0, 0.0, 0.0))
    b.box((-0.04, -0.41, 0.59), (0.22, 0.04, 0.10), COL_BEACON_ORANGE, rot_deg=(24.0, 0.0, 0.0), emissive=True)
    b.box((0.12, -0.41, 0.59), (0.05, 0.04, 0.09), COL_BEACON_ORANGE, rot_deg=(24.0, 0.0, 0.0), emissive=True)

    # Top detonator cap + insulated wires from timer module
    b.cyl((0.0, 0.0, 0.76), 0.11, 0.09, 0.10, 8, pss.COL_STEEL_LIGHT)
    b.strut((-0.08, -0.30, 0.67), (-0.12, -0.14, 0.78), 0.022, pss.COL_PSS_AMBER)
    b.strut((-0.12, -0.14, 0.78), (-0.04, -0.02, 0.80), 0.022, pss.COL_PSS_AMBER)
    b.strut((0.08, -0.30, 0.67), (0.11, -0.13, 0.77), 0.020, pss.COL_RED_PAINT)
    b.strut((0.11, -0.13, 0.77), (0.04, 0.02, 0.80), 0.020, pss.COL_RED_PAINT)

    # Prominent strobe beacon mast (visible above desert sand & next to Chaborz)
    b.cyl((0.26, 0.16, 0.78), 0.032, 0.028, 0.24, 6, pss.COL_STEEL_LIGHT)
    b.cyl((0.26, 0.16, 0.90), 0.09, 0.09, 0.05, 8, pss.COL_STEEL_DARK)
    b.cyl((0.26, 0.16, 0.98), 0.075, 0.06, 0.12, 10, COL_BEACON_ORANGE, emissive=True)

    return b.build_dual_object(mat, glow_mat)


def _build_thermo_bomb_charge(mat: bpy.types.Material, glow_mat: bpy.types.Material) -> bpy.types.Object:
    """Heavy thermobaric charge (ThermoBombCharge) for M6 & ARCH_NEST. Base at Z=0."""
    b = StoryMeshBuilder("ThermoBombCharge")

    # Reinforced 4-leg stabilizer skid (Z: 0..0.16)
    for sx in (-0.68, 0.68):
        for sy in (-0.48, 0.48):
            b.box((sx, sy, 0.05), (0.22, 0.22, 0.10), pss.COL_PSS_AMBER)
        b.box((sx, 0.0, 0.11), (0.16, 1.12, 0.08), pss.COL_STEEL_DARK)
    b.box((0.0, 0.0, 0.16), (1.52, 1.08, 0.09), pss.COL_STEEL_DARK)

    # Twin pressurized fuel-air canisters flanking a central core
    for cy in (-0.28, 0.28):
        b.cyl((0.0, cy, 0.48), 0.24, 0.24, 1.24, 12, pss.COL_PSS_AMBER, rot_deg=(0.0, 90.0, 0.0))
        for rx in (-0.54, -0.22, 0.22, 0.54):
            b.cyl((rx, cy, 0.48), 0.265, 0.265, 0.065, 12, pss.COL_STEEL_DARK, rot_deg=(0.0, 90.0, 0.0))
        b.cyl((0.0, cy, 0.48), 0.255, 0.255, 0.18, 12, pss.COL_RED_PAINT, rot_deg=(0.0, 90.0, 0.0))

    # Central booster cylinder + cross-brace saddle
    b.cyl((0.0, 0.0, 0.72), 0.22, 0.22, 1.05, 12, pss.COL_RED_PAINT, rot_deg=(0.0, 90.0, 0.0))
    for sx in (-0.36, 0.36):
        b.box((sx, 0.0, 0.56), (0.10, 0.96, 0.74), pss.COL_STEEL_MID)
        b.box((sx, 0.0, 0.56), (0.12, 0.99, 0.10), pss.COL_PSS_AMBER)

    # Front digital countdown rack + glowing indicators (surface 1)
    b.box((0.0, -0.54, 0.62), (0.56, 0.18, 0.34), pss.COL_STEEL_DARK, rot_deg=(20.0, 0.0, 0.0))
    b.box((0.0, -0.62, 0.64), (0.44, 0.05, 0.18), COL_BEACON_ORANGE, rot_deg=(20.0, 0.0, 0.0), emissive=True)

    # Top fuzing manifold, wires & caged strobe beacon
    b.box((0.0, 0.0, 0.96), (0.44, 0.44, 0.12), pss.COL_STEEL_DARK)
    b.cyl((0.0, 0.0, 1.07), 0.14, 0.12, 0.12, 10, pss.COL_STEEL_LIGHT)
    for wx in (-0.18, 0.18):
        b.strut((wx, -0.44, 0.75), (wx * 0.7, -0.14, 1.02), 0.026, pss.COL_PSS_AMBER)
        b.strut((wx * 0.7, -0.14, 1.02), (wx * 0.4, 0.0, 1.06), 0.026, pss.COL_RED_PAINT)
    for gx in (-0.12, 0.12):
        b.box((gx, 0.0, 1.20), (0.03, 0.24, 0.20), pss.COL_STEEL_DARK)
    b.cyl((0.0, 0.0, 1.22), 0.11, 0.09, 0.17, 10, COL_BEACON_ORANGE, emissive=True)

    return b.build_dual_object(mat, glow_mat)


def _build_geotec_probe(mat: bpy.types.Material, glow_mat: bpy.types.Material) -> bpy.types.Object:
    """Upgraded yellow GeoTec seismic probe with tripod legs, telemetry box & emissive beacon."""
    b = StoryMeshBuilder("GeoTecProbe")

    # Tripod stabilizer feet grounded at Z=0
    for ang_deg in (30.0, 150.0, 270.0):
        ang = math.radians(ang_deg)
        fx, fy = math.cos(ang) * 0.56, math.sin(ang) * 0.56
        b.box((fx, fy, 0.045), (0.20, 0.20, 0.09), pss.COL_STEEL_DARK, rot_deg=(0.0, 0.0, ang_deg))
        b.strut((fx, fy, 0.08), (math.cos(ang) * 0.18, math.sin(ang) * 0.18, 0.62), 0.045, pss.COL_STEEL_MID)

    # Central seismic spike & damped yellow body
    b.cyl((0.0, 0.0, 0.30), 0.13, 0.10, 0.60, 8, pss.COL_STEEL_DARK)
    b.cyl((0.0, 0.0, 0.86), 0.28, 0.25, 0.68, 10, pss.COL_PSS_AMBER)
    b.cyl((0.0, 0.0, 0.64), 0.30, 0.30, 0.09, 10, pss.COL_STEEL_DARK)
    b.cyl((0.0, 0.0, 1.06), 0.30, 0.30, 0.09, 10, pss.COL_STEEL_DARK)
    b.hazard_stripes((0.0, -0.27, 0.86), "x", 0.36, 0.05, 0.12, 4)

    # Side telemetry battery pod + status strip (surface 1)
    b.box((0.30, 0.0, 0.86), (0.20, 0.30, 0.44), pss.COL_STEEL_MID)
    b.box((0.40, 0.0, 0.94), (0.04, 0.20, 0.14), COL_BEACON_ORANGE, emissive=True)
    # Coiled sensor wire to ground spike
    b.strut((0.28, -0.14, 0.64), (0.36, -0.24, 0.26), 0.022, pss.COL_TIRE)
    b.strut((0.36, -0.24, 0.26), (0.14, -0.12, 0.06), 0.022, pss.COL_TIRE)

    # Mast + cross-dipole seismic antenna + top beacon dome (surface 1)
    b.cyl((0.0, 0.0, 1.92), 0.05, 0.035, 1.65, 8, pss.COL_STEEL_LIGHT)
    b.box((0.0, 0.0, 2.38), (0.72, 0.05, 0.05), pss.COL_PSS_AMBER)
    b.box((0.0, 0.0, 2.15), (0.05, 0.56, 0.05), pss.COL_STEEL_DARK)
    b.cyl((0.0, 0.0, 2.82), 0.12, 0.10, 0.20, 10, COL_BEACON_ORANGE, emissive=True)

    return b.build_dual_object(mat, glow_mat)


def _build_cattle_skeleton_cluster(mat: bpy.types.Material) -> bpy.types.Object:
    """Expressive livestock remains cluster (horned skull, ribcage, vertebrae) for M1."""
    b = StoryMeshBuilder("CattleSkeletonCluster")

    # Scuffed earth / stained ground patch at Z=0..0.04
    b.cyl((0.0, 0.0, 0.02), 1.05, 0.98, 0.04, 12, COL_SCORCH_DARK)

    # Horned cattle skull at (-0.42, -0.25)
    b.box((-0.44, -0.24, 0.18), (0.42, 0.28, 0.22), COL_BONE, rot_deg=(6.0, -8.0, 24.0))
    b.tapered_box((-0.72, -0.34, 0.13), (0.24, 0.18), (0.14, 0.11), 0.24, COL_BONE, rot_deg=(0.0, 74.0, 24.0))
    # Eye sockets & curved horns
    for hy, sign in ((-0.40, -1.0), (-0.06, 1.0)):
        b.box((-0.48, hy, 0.22), (0.09, 0.07, 0.08), pss.COL_STEEL_DARK, rot_deg=(0.0, 0.0, 24.0))
        b.strut((-0.34, hy, 0.26), (-0.28, hy + sign * 0.28, 0.36), 0.04, COL_BONE_SHADE)
        b.strut((-0.28, hy + sign * 0.28, 0.36), (-0.36, hy + sign * 0.42, 0.48), 0.026, COL_BONE)

    # Arched ribcage & spine along (+0.25, +0.18)
    for i in range(5):
        t = (i - 2) * 0.22
        rx = 0.24 + t * 0.85
        ry = 0.16 - t * 0.25
        b.box((rx, ry, 0.11), (0.11, 0.11, 0.10), COL_BONE_SHADE, rot_deg=(0.0, 0.0, -16.0))
        b.strut((rx, ry, 0.12), (rx + 0.04, ry + 0.36, 0.38 - abs(t) * 0.20), 0.028, COL_BONE)
        b.strut((rx + 0.04, ry + 0.36, 0.38 - abs(t) * 0.20), (rx + 0.10, ry + 0.54, 0.18), 0.024, COL_BONE_SHADE)
        b.strut((rx, ry, 0.12), (rx - 0.05, ry - 0.34, 0.28 - abs(t) * 0.12), 0.028, COL_BONE)

    # Scattered femurs
    b.strut((-0.15, 0.58, 0.07), (0.55, 0.68, 0.09), 0.036, COL_BONE)
    b.strut((0.42, -0.52, 0.07), (0.94, -0.22, 0.11), 0.034, COL_BONE_SHADE)

    return b.build_dual_object(mat)


def _load_joined_blend_object(
    blend_name: str,
    obj_name: str,
    mat: bpy.types.Material,
    glow_mat: bpy.types.Material | None = None,
) -> bpy.types.Object | None:
    """Loads all non-empty meshes from assets/models/source/<blend_name> and joins them cleanly."""
    blend_src = ROOT / "assets" / "models" / "source" / blend_name
    if not blend_src.is_file():
        return None
    with bpy.data.libraries.load(str(blend_src), link=False) as (data_from, data_to):
        data_to.objects = list(data_from.objects)
    meshes: list[bpy.types.Object] = []
    for obj in data_to.objects:
        if obj is None:
            continue
        if obj.type != "MESH" or len(obj.data.vertices) == 0:
            bpy.data.objects.remove(obj, do_unlink=True)
            continue
        bpy.context.collection.objects.link(obj)
        obj.parent = None
        if obj.data.materials:
            for idx, src_mat in enumerate(obj.data.materials):
                if src_mat is not None and glow_mat is not None and src_mat.name.startswith("BombBeaconMat"):
                    obj.data.materials[idx] = glow_mat
                else:
                    obj.data.materials[idx] = mat
        else:
            obj.data.materials.append(mat)
        if obj.data.color_attributes:
            obj.data.color_attributes.active_color = obj.data.color_attributes[0]
        meshes.append(obj)
    if not meshes:
        return None
    bpy.ops.object.select_all(action="DESELECT")
    for m_obj in meshes:
        m_obj.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active
    joined.name = obj_name
    joined.data.name = obj_name
    joined.location = (0.0, 0.0, 0.0)
    joined.rotation_euler = (0.0, 0.0, 0.0)
    joined.scale = (1.0, 1.0, 1.0)
    if joined.data.color_attributes:
        joined.data.color_attributes.active_color = joined.data.color_attributes[0]
    return joined


def _build_val_pickup(mat: bpy.types.Material) -> bpy.types.Object:
    """Farmer Val's weathered desert ranch pickup truck (loads detailed source .blend when present)."""
    loaded = _load_joined_blend_object("val_pickup.blend", "ValPickup", mat)
    if loaded is not None:
        return loaded

    b = StoryMeshBuilder("ValPickup")

    # 4 tires resting at Z=0 (center Z=0.38, radius=0.38)
    for wx in (-0.86, 0.86):
        for wy in (-1.38, 1.28):
            b.cyl((wx, wy, 0.38), 0.38, 0.38, 0.26, 12, pss.COL_TIRE, rot_deg=(0.0, 90.0, 0.0))
            b.cyl((wx + (0.04 if wx > 0 else -0.04), wy, 0.38), 0.20, 0.20, 0.22, 10, pss.COL_STEEL_LIGHT, rot_deg=(0.0, 90.0, 0.0))

    # Chassis & bumpers
    b.box((0.0, 0.05, 0.44), (1.58, 4.15, 0.22), pss.COL_STEEL_DARK)
    b.box((0.0, -2.14, 0.48), (1.82, 0.18, 0.20), pss.COL_STEEL_LIGHT)
    b.box((0.0, 2.22, 0.48), (1.82, 0.16, 0.18), pss.COL_STEEL_LIGHT)

    # Hood & front grille (facing -Y)
    b.box((0.0, -1.32, 0.84), (1.74, 1.48, 0.58), pss.COL_RED_PAINT)
    b.box((0.0, -1.35, 1.14), (1.42, 1.32, 0.06), pss.COL_RUST_ROOF)
    b.box((0.0, -2.07, 0.82), (1.16, 0.06, 0.36), pss.COL_STEEL_MID)
    for hx in (-0.68, 0.68):
        b.box((hx, -2.07, 0.84), (0.24, 0.06, 0.16), pss.COL_WINDOW_WARM)

    # Cab + angled windshield + side glass + roof lightbar
    b.box((0.0, -0.05, 0.84), (1.76, 1.15, 0.58), pss.COL_RED_PAINT)
    b.tapered_box((0.0, 0.04, 1.42), (1.66, 1.12), (1.46, 0.92), 0.62, pss.COL_RED_PAINT)
    b.box((0.0, -0.49, 1.40), (1.36, 0.10, 0.46), pss.COL_WINDOW_COOL, rot_deg=(-18.0, 0.0, 0.0))
    for sx in (-0.79, 0.79):
        b.box((sx, 0.04, 1.40), (0.08, 0.78, 0.42), pss.COL_WINDOW_COOL)
    b.box((0.0, 0.04, 1.76), (1.48, 0.94, 0.06), pss.COL_CARD_CREAM)

    # Rear pickup bed + wooden side rails + cargo crates & fuel jerrycan
    b.box((0.0, 1.32, 0.64), (1.74, 1.65, 0.18), pss.COL_STEEL_DARK)
    for sx in (-0.82, 0.82):
        b.box((sx, 1.32, 0.92), (0.12, 1.65, 0.44), pss.COL_RED_PAINT)
        b.box((sx, 1.32, 1.24), (0.08, 1.56, 0.12), pss.COL_WOOD)
    b.box((0.0, 2.10, 0.92), (1.64, 0.12, 0.44), pss.COL_RUST_ROOF)
    b.box((-0.34, 1.25, 0.96), (0.68, 0.72, 0.46), pss.COL_WOOD)
    b.box((0.36, 1.45, 0.94), (0.36, 0.24, 0.42), pss.COL_PSS_AMBER)

    return b.build_dual_object(mat)


def _build_farmer_val(mat: bpy.types.Material, glow_mat: bpy.types.Material) -> bpy.types.Object:
    """Farmer Val holding a lit ranch lantern (loads detailed source .blend when present)."""
    loaded = _load_joined_blend_object("farmer_val.blend", "FarmerVal", mat, glow_mat)
    if loaded is not None:
        return loaded

    b = StoryMeshBuilder("FarmerVal")

    # Boots & denim jeans
    for lx in (-0.12, 0.12):
        b.box((lx, -0.04, 0.08), (0.14, 0.24, 0.16), pss.COL_RUST_DARK)
        b.cyl((lx, 0.0, 0.48), 0.10, 0.11, 0.72, 8, pss.COL_PSS_BLUE)

    # Torso (tan shirt + brown ranch vest)
    b.box((0.0, 0.0, 1.12), (0.46, 0.26, 0.60), pss.COL_SAND_WALL_ALT)
    b.box((0.0, 0.0, 1.13), (0.48, 0.28, 0.44), pss.COL_RUST_DARK)

    # Arms (right arm holding lantern, left resting)
    b.strut((-0.26, 0.0, 1.34), (-0.34, -0.10, 0.96), 0.075, pss.COL_SAND_WALL_ALT)
    b.strut((0.26, 0.0, 1.34), (0.38, -0.22, 1.10), 0.075, pss.COL_SAND_WALL_ALT)

    # Head + wide-brim cowboy hat
    b.sphere((0.0, 0.0, 1.56), 0.15, COL_SKIN, subdivisions=1)
    b.cyl((0.0, 0.0, 1.66), 0.34, 0.34, 0.04, 12, pss.COL_WOOD)
    b.cyl((0.0, 0.0, 1.77), 0.17, 0.14, 0.20, 10, pss.COL_WOOD)

    # Ranch lantern stand / held warm lantern (surface 1 emissive glass)
    b.box((0.40, -0.26, 0.48), (0.10, 0.10, 0.96), pss.COL_WOOD)
    b.box((0.40, -0.26, 0.04), (0.28, 0.28, 0.08), pss.COL_STEEL_DARK)
    b.box((0.40, -0.26, 1.00), (0.18, 0.18, 0.06), pss.COL_STEEL_DARK)
    b.cyl((0.40, -0.26, 1.12), 0.08, 0.08, 0.18, 8, pss.COL_WINDOW_WARM, emissive=True)
    b.cyl((0.40, -0.26, 1.24), 0.11, 0.04, 0.08, 8, pss.COL_STEEL_DARK)

    return b.build_dual_object(mat, glow_mat)


def _build_geotec_relay(mat: bpy.types.Material, glow_mat: bpy.types.Material) -> bpy.types.Object:
    """Prominent GeoTec cave repeater station for M2. Base at Z=0."""
    b = StoryMeshBuilder("GeoTecRelay")

    # Heavy skid base & corner anchor spikes
    b.box((0.0, 0.0, 0.09), (1.42, 1.10, 0.18), pss.COL_STEEL_DARK)
    for sx in (-0.64, 0.64):
        for sy in (-0.48, 0.48):
            b.box((sx, sy, 0.04), (0.18, 0.18, 0.08), pss.COL_PSS_AMBER)

    # Yellow transceiver cabinet + dark grille + cable outlet
    b.box((-0.12, 0.0, 0.74), (0.98, 0.84, 1.12), pss.COL_PSS_AMBER)
    b.box((-0.12, -0.43, 0.86), (0.68, 0.06, 0.42), pss.COL_STEEL_DARK)
    b.box((-0.12, -0.46, 0.90), (0.50, 0.04, 0.24), pss.COL_PSS_CYAN, emissive=True)
    b.hazard_stripes((-0.12, -0.44, 0.42), "x", 0.78, 0.06, 0.14, 6)
    b.box((0.52, 0.0, 0.48), (0.34, 0.62, 0.58), pss.COL_STEEL_MID)

    # Cable junction drum on side
    b.cyl((-0.68, -0.15, 0.34), 0.18, 0.18, 0.22, 10, pss.COL_TIRE, rot_deg=(0.0, 90.0, 0.0))

    # Tall mast + directional dish + strobe beacon (surface 1)
    b.cyl((0.26, 0.16, 2.08), 0.07, 0.045, 1.68, 8, pss.COL_STEEL_LIGHT)
    b.parabolic_dish(
        (0.26, -0.10, 2.38), 0.58, 0.18, 12, 3,
        pss.COL_STEEL_MID, pss.COL_DISH_WHITE, pss.COL_PSS_AMBER, rot_deg=(72.0, 0.0, 12.0),
    )
    b.cyl((0.26, 0.16, 3.04), 0.13, 0.10, 0.24, 10, COL_BEACON_ORANGE, emissive=True)

    return b.build_dual_object(mat, glow_mat)


def _build_geotec_equipment_pack(mat: bpy.types.Material, glow_mat: bpy.types.Material) -> bpy.types.Object:
    """Stacked GeoTec rugged cases, battery pack & cable spool. Base at Z=0."""
    b = StoryMeshBuilder("GeoTecEquipmentPack")

    # Main yellow Pelican crate + latches
    b.box((-0.25, 0.0, 0.26), (1.05, 0.68, 0.52), pss.COL_PSS_AMBER)
    b.box((-0.25, 0.0, 0.54), (1.08, 0.70, 0.08), pss.COL_STEEL_DARK)
    for lx in (-0.56, 0.06):
        b.box((lx, -0.35, 0.44), (0.10, 0.05, 0.14), pss.COL_STEEL_LIGHT)

    # Top portable analyzer case with glowing telemetry strip
    b.box((-0.30, 0.02, 0.72), (0.62, 0.48, 0.28), pss.COL_STEEL_MID)
    b.box((-0.30, -0.23, 0.74), (0.40, 0.04, 0.10), pss.COL_PSS_CYAN, emissive=True)

    # Cable reel drum beside crate
    b.cyl((0.56, 0.10, 0.34), 0.32, 0.32, 0.06, 12, pss.COL_STEEL_DARK, rot_deg=(0.0, 90.0, 0.0))
    b.cyl((0.78, 0.10, 0.34), 0.32, 0.32, 0.06, 12, pss.COL_STEEL_DARK, rot_deg=(0.0, 90.0, 0.0))
    b.cyl((0.67, 0.10, 0.34), 0.22, 0.22, 0.18, 12, pss.COL_PSS_AMBER, rot_deg=(0.0, 90.0, 0.0))

    return b.build_dual_object(mat, glow_mat)


def _build_cable_run(mat: bpy.types.Material) -> bpy.types.Object:
    """Low-profile armored ground cable segment (6m along Blender Y = Godot Z). Base at Z=0."""
    b = StoryMeshBuilder("CableRun")

    # Twin heavy cables hugging terrain
    b.box((-0.09, 0.0, 0.045), (0.09, 6.0, 0.08), pss.COL_TIRE)
    b.box((0.09, 0.0, 0.045), (0.09, 6.0, 0.08), pss.COL_STEEL_DARK)
    # Yellow cable-protector clamps every 1.2m
    for cy in (-2.4, -1.2, 0.0, 1.2, 2.4):
        b.box((0.0, cy, 0.055), (0.42, 0.26, 0.10), pss.COL_PSS_AMBER)
        b.box((0.0, cy, 0.095), (0.34, 0.12, 0.03), pss.COL_STEEL_DARK)

    return b.build_dual_object(mat)


def _build_earl_ammo_crate(mat: bpy.types.Material, glow_mat: bpy.types.Material) -> bpy.types.Object:
    """Earl's reinforced PSS heavy-ammo chest for M3 station defense. Base at Z=0."""
    b = StoryMeshBuilder("EarlAmmoCrate")

    # Skid base & PSS blue armored body
    b.box((0.0, 0.0, 0.07), (1.44, 0.92, 0.14), pss.COL_STEEL_DARK)
    b.box((0.0, 0.0, 0.40), (1.36, 0.84, 0.54), pss.COL_PSS_BLUE)
    b.box((0.0, 0.0, 0.72), (1.42, 0.88, 0.12), pss.COL_STEEL_MID)
    for cx in (-0.66, 0.66):
        b.box((cx, 0.0, 0.42), (0.12, 0.88, 0.64), pss.COL_PSS_AMBER)

    # Brass ammo canisters & spare MG barrel tube strapped on lid
    for ax in (-0.36, 0.05):
        b.box((ax, -0.08, 0.90), (0.32, 0.24, 0.24), COL_BRASS)
        b.box((ax, -0.08, 1.03), (0.34, 0.26, 0.04), pss.COL_STEEL_DARK)
    b.cyl((0.36, 0.14, 0.88), 0.07, 0.07, 0.58, 8, pss.COL_STEEL_DARK, rot_deg=(0.0, 90.0, 0.0))

    # Front PSS readiness indicator strip
    b.box((0.0, -0.44, 0.44), (0.58, 0.05, 0.14), pss.COL_STEEL_DARK)
    b.box((0.0, -0.46, 0.44), (0.42, 0.04, 0.07), pss.COL_CARD_GREEN, emissive=True)

    return b.build_dual_object(mat, glow_mat)


def _build_pss_log_terminal(mat: bpy.types.Material, glow_mat: bpy.types.Material) -> bpy.types.Object:
    """Dedicated M3 external uplink/jammer terminal & cable box. Base at Z=0."""
    b = StoryMeshBuilder("PssLogTerminal")

    b.box((0.0, 0.0, 0.10), (0.96, 0.82, 0.20), pss.COL_CONCRETE_DARK)
    b.box((0.0, 0.0, 0.66), (0.44, 0.38, 0.96), pss.COL_STEEL_DARK)
    b.box((0.0, 0.0, 0.72), (0.48, 0.42, 0.18), pss.COL_PSS_BLUE)
    # Angled dual-monitor hood & keyboard tray
    b.box((0.0, -0.08, 1.24), (0.88, 0.62, 0.46), pss.COL_STEEL_MID, rot_deg=(24.0, 0.0, 0.0))
    b.box((0.0, -0.34, 1.28), (0.72, 0.06, 0.30), pss.COL_PSS_CYAN, rot_deg=(24.0, 0.0, 0.0), emissive=True)
    b.box((0.0, -0.36, 1.00), (0.64, 0.26, 0.07), pss.COL_STEEL_DARK, rot_deg=(12.0, 0.0, 0.0))
    # Anti-jammer whip antenna & top beacon (surface 1)
    b.cyl((0.32, 0.16, 1.68), 0.04, 0.025, 0.74, 8, pss.COL_STEEL_LIGHT)
    b.cyl((0.32, 0.16, 2.08), 0.09, 0.08, 0.14, 8, pss.COL_PSS_CYAN, emissive=True)

    return b.build_dual_object(mat, glow_mat)


def _build_acid_recon_set(mat: bpy.types.Material, glow_mat: bpy.types.Material) -> bpy.types.Object:
    """M4 GeoTec chemical sample station: corroded rock slab, acid canisters & glowing etchings."""
    b = StoryMeshBuilder("AcidReconSet")

    # Corroded dark rock apron & acid etch pools (surface 1)
    b.cyl((0.0, 0.0, 0.03), 1.15, 1.05, 0.06, 12, pss.COL_STEEL_DARK)
    b.cyl((0.28, -0.22, 0.065), 0.46, 0.40, 0.03, 10, COL_ACID_GLOW, emissive=True)
    b.cyl((-0.44, 0.32, 0.065), 0.28, 0.24, 0.03, 8, COL_ACID_GLOW, emissive=True)

    # Hazmat acid sample drums (upright + tipped leaking drum)
    b.cyl((-0.45, -0.26, 0.48), 0.26, 0.26, 0.84, 10, pss.COL_PSS_AMBER)
    b.cyl((-0.45, -0.26, 0.66), 0.27, 0.27, 0.12, 10, COL_HAZMAT_LIME)
    b.cyl((0.32, 0.34, 0.28), 0.24, 0.24, 0.76, 10, COL_HAZMAT_LIME, rot_deg=(78.0, 0.0, 28.0))

    # Field sampling crate & reagent tubes
    b.box((0.05, -0.45, 0.24), (0.64, 0.42, 0.36), pss.COL_STEEL_MID)
    for tx in (-0.12, 0.04, 0.20):
        b.cyl((tx, -0.45, 0.50), 0.045, 0.045, 0.22, 8, COL_ACID_GLOW, emissive=True)

    return b.build_dual_object(mat, glow_mat)


def _build_rock_route_marker(mat: bpy.types.Material, glow_mat: bpy.types.Material) -> bpy.types.Object:
    """Safe rock-shelf route stake/reflector pylon for M4 acid canyon. Base at Z=0."""
    b = StoryMeshBuilder("RockRouteMarker")

    b.box((0.0, 0.0, 0.05), (0.48, 0.48, 0.10), pss.COL_STEEL_DARK)
    b.cyl((0.0, 0.0, 0.78), 0.06, 0.05, 1.46, 8, pss.COL_STEEL_MID)
    for hz in (0.45, 0.85, 1.25):
        b.cyl((0.0, 0.0, hz), 0.068, 0.068, 0.14, 8, pss.COL_PSS_AMBER)
    b.box((0.0, 0.0, 1.38), (0.38, 0.12, 0.22), pss.COL_STEEL_DARK)
    b.box((0.0, 0.0, 1.38), (0.28, 0.14, 0.12), pss.COL_PSS_CYAN, emissive=True)
    b.cyl((0.0, 0.0, 1.62), 0.09, 0.07, 0.16, 8, pss.COL_PSS_CYAN, emissive=True)

    return b.build_dual_object(mat, glow_mat)


def _build_geotec_archive_container(mat: bpy.types.Material, glow_mat: bpy.types.Material) -> bpy.types.Object:
    """M5 GeoTec plateau-entrance archive container & exterior terminal. Base at Z=0."""
    b = StoryMeshBuilder("GeoTecArchiveContainer")

    # Container skid & corrugated steel shell
    b.box((0.0, 0.0, 0.10), (4.25, 2.45, 0.20), pss.COL_STEEL_DARK)
    b.corrugated_wall((0.0, 1.10, 1.28), 4.10, 0.20, 2.16, True, pss.COL_STEEL_MID, pss.COL_STEEL_DARK, 10)
    b.corrugated_wall((-2.02, 0.0, 1.28), 2.30, 0.20, 2.16, False, pss.COL_STEEL_MID, pss.COL_STEEL_DARK, 6)
    b.corrugated_wall((2.02, 0.0, 1.28), 2.30, 0.20, 2.16, False, pss.COL_STEEL_MID, pss.COL_STEEL_DARK, 6)
    # Front wall with open document/server alcove on left
    b.box((-1.05, -1.10, 1.28), (1.98, 0.20, 2.16), pss.COL_STEEL_MID)
    b.box((1.55, -1.10, 1.28), (0.98, 0.20, 2.16), pss.COL_STEEL_MID)
    b.box((0.45, -1.10, 2.14), (1.30, 0.22, 0.44), pss.COL_STEEL_DARK)
    # Roof & GeoTec yellow-orange stripe
    b.box((0.0, 0.0, 2.44), (4.28, 2.48, 0.18), pss.COL_STEEL_DARK)
    b.box((0.0, -1.22, 1.98), (4.18, 0.08, 0.28), pss.COL_PSS_AMBER)

    # Interior server racks & archive crates visible inside alcove
    b.box((0.45, -0.35, 0.92), (1.10, 0.72, 1.45), pss.COL_STEEL_DARK)
    b.box((0.45, -0.73, 1.18), (0.80, 0.05, 0.36), pss.COL_PSS_CYAN, emissive=True)
    b.box((0.15, -0.82, 0.40), (0.48, 0.38, 0.40), pss.COL_PSS_AMBER)

    # Exterior armored terminal pedestal & flashing alarm beacon on roof (surface 1)
    b.box((-0.92, -1.48, 0.68), (0.72, 0.56, 1.18), pss.COL_STEEL_DARK)
    b.box((-0.92, -1.78, 1.06), (0.54, 0.06, 0.34), pss.COL_PSS_CYAN, rot_deg=(18.0, 0.0, 0.0), emissive=True)
    b.cyl((1.65, -0.85, 2.86), 0.05, 0.03, 0.72, 8, pss.COL_STEEL_LIGHT)
    b.cyl((1.65, -0.85, 3.26), 0.12, 0.10, 0.20, 8, COL_BEACON_ORANGE, emissive=True)

    return b.build_dual_object(mat, glow_mat)


def _build_geotec_mobile_lab(mat: bpy.types.Material, glow_mat: bpy.types.Material) -> bpy.types.Object:
    """M6 abandoned GeoTec evacuation lab trailer on the quarry rim. Base at Z=0."""
    b = StoryMeshBuilder("GeoTecMobileLab")

    # Heavy trailer wheels (Z=0..0.76) & outrigger jacks
    for wx in (-1.65, -0.85, 1.45):
        for wy in (-1.18, 1.18):
            b.cyl((wx, wy, 0.38), 0.38, 0.38, 0.26, 12, pss.COL_TIRE, rot_deg=(90.0, 0.0, 0.0))
            b.cyl((wx, wy + (0.04 if wy > 0 else -0.04), 0.38), 0.19, 0.19, 0.22, 10, pss.COL_STEEL_LIGHT, rot_deg=(90.0, 0.0, 0.0))
    for jx in (-2.35, 2.35):
        for jy in (-1.05, 1.05):
            b.box((jx, jy, 0.26), (0.14, 0.14, 0.52), pss.COL_PSS_AMBER)

    # Chassis & white/steel lab cabin + GeoTec hazard livery
    b.box((0.0, 0.0, 0.56), (5.20, 2.24, 0.24), pss.COL_STEEL_DARK)
    b.box((0.0, 0.0, 1.56), (5.05, 2.28, 1.78), pss.COL_DISH_WHITE)
    b.box((0.0, 0.0, 1.24), (5.12, 2.34, 0.28), pss.COL_PSS_AMBER)
    b.box((0.0, 0.0, 2.52), (5.18, 2.36, 0.18), pss.COL_STEEL_MID)

    # Side observation window + lit telemetry consoles (surface 1)
    for wy in (-1.16, 1.16):
        b.box((-0.65, wy, 1.78), (1.95, 0.08, 0.68), pss.COL_STEEL_DARK)
        b.box((-0.65, wy + (-0.03 if wy < 0 else 0.03), 1.78), (1.76, 0.05, 0.50), pss.COL_PSS_CYAN, emissive=True)
    b.box((1.35, -1.16, 1.56), (1.10, 0.10, 1.38), pss.COL_STEEL_DARK)

    # Rear lowered evacuation ramp + abandoned crates & spilled canister
    b.box((3.10, 0.0, 0.34), (1.48, 1.65, 0.12), pss.COL_STEEL_MID, rot_deg=(0.0, 22.0, 0.0))
    b.box((3.25, -0.45, 0.36), (0.64, 0.54, 0.46), pss.COL_PSS_AMBER, rot_deg=(0.0, 0.0, 18.0))
    b.box((3.95, 0.55, 0.24), (0.58, 0.46, 0.44), pss.COL_STEEL_DARK, rot_deg=(0.0, 0.0, -24.0))

    # Rooftop HVAC, comms dish & flashing emergency beacon
    b.box((-1.35, 0.0, 2.78), (1.15, 1.25, 0.38), pss.COL_STEEL_LIGHT)
    b.cyl((1.55, 0.0, 3.05), 0.06, 0.04, 0.92, 8, pss.COL_STEEL_DARK)
    b.cyl((1.55, 0.0, 3.55), 0.15, 0.12, 0.24, 10, COL_BEACON_ORANGE, emissive=True)

    return b.build_dual_object(mat, glow_mat)


def _build_quarry_rubble(mat: bpy.types.Material) -> bpy.types.Object:
    """M6 quarry landslide rockfall / collapsed scree cluster. Base at Z=0."""
    b = StoryMeshBuilder("QuarryRubble")

    b.tapered_box((0.0, 0.0, 0.42), (3.1, 2.5), (2.0, 1.5), 0.84, pss.COL_RUST_DARK, rot_deg=(4.0, -3.0, 12.0))
    b.tapered_box((-0.75, 0.35, 0.62), (1.6, 1.4), (0.9, 0.8), 0.86, pss.COL_CONCRETE_DARK, rot_deg=(12.0, 8.0, -28.0))
    b.tapered_box((0.82, -0.32, 0.54), (1.5, 1.3), (0.8, 0.7), 0.74, pss.COL_SAND_WALL_ALT, rot_deg=(-8.0, 14.0, 40.0))
    b.box((0.15, 0.55, 0.94), (1.05, 0.82, 0.56), pss.COL_CONCRETE, rot_deg=(18.0, -14.0, 22.0))
    b.box((-1.15, -0.62, 0.24), (0.76, 0.68, 0.44), pss.COL_RUST_ROOF, rot_deg=(-12.0, 6.0, -15.0))

    return b.build_dual_object(mat)


def _rebuild_dual_pack(
    src_path: Path,
    replacements: dict[str, callable],
) -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(src_path))
    mat = pss._ensure_landmark_material()
    glow_mat = _ensure_glow_material()

    for obj in list(bpy.data.objects):
        if obj.name in replacements and obj.type == "MESH":
            old_mesh = obj.data
            bpy.data.objects.remove(obj, do_unlink=True)
            if old_mesh.users == 0:
                bpy.data.meshes.remove(old_mesh)
        elif obj.type == "MESH" and obj.data.color_attributes:
            obj.data.color_attributes.active_color = obj.data.color_attributes[0]

    for builder_fn in replacements.values():
        import inspect
        sig = inspect.signature(builder_fn)
        if len(sig.parameters) >= 2:
            builder_fn(mat, glow_mat)
        else:
            builder_fn(mat)

    bpy.ops.export_scene.gltf(
        filepath=str(src_path),
        export_format="GLB",
        export_vertex_color="MATERIAL",
    )


def main() -> None:
    _rebuild_dual_pack(
        pss.LORE_GLB,
        {
            "GeoTecProbe": _build_geotec_probe,
            "GeoTecRelay": _build_geotec_relay,
            "GeoTecEquipmentPack": _build_geotec_equipment_pack,
            "CableRun": _build_cable_run,
        },
    )
    _rebuild_dual_pack(
        pss.LANDMARKS_GLB,
        {
            "BombCharge": _build_bomb_charge,
            "ThermoBombCharge": _build_thermo_bomb_charge,
            "CattleSkeletonCluster": _build_cattle_skeleton_cluster,
            "ValPickup": _build_val_pickup,
            "FarmerVal": _build_farmer_val,
            "EarlAmmoCrate": _build_earl_ammo_crate,
            "PssLogTerminal": _build_pss_log_terminal,
            "AcidReconSet": _build_acid_recon_set,
            "RockRouteMarker": _build_rock_route_marker,
            "GeoTecArchiveContainer": _build_geotec_archive_container,
            "GeoTecMobileLab": _build_geotec_mobile_lab,
            "QuarryRubble": _build_quarry_rubble,
        },
    )
    print("Built Phase 2 (#33) bomb mockups and M1-M6 story assets cleanly.")


if __name__ == "__main__":
    main()
