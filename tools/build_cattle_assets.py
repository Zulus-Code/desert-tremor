#!/usr/bin/env python3
"""Deterministic Blender 5.3 generator for static Ranch cattle variants.

Reads master sculpted cow parts from /tmp/cow_master.blend (when present) or
assets/models/source/ranch_cattle.blend, decimates cleanly for Godot 4.7 Mobile,
poses 5 static variants with baked vertex colors + raytraced AO + PBR slots, and exports:
- assets/models/source/ranch_cattle.blend
- assets/models/ranch_cattle.glb

Usage:
    blender -b --factory-startup --python tools/build_cattle_assets.py
"""

from __future__ import annotations

import math
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parent.parent
SOURCE_BLEND = ROOT / "assets" / "models" / "source" / "ranch_cattle.blend"
MASTER_TMP = Path("/tmp/cow_master.blend")
OUT_GLB = ROOT / "assets" / "models" / "ranch_cattle.glb"

PART_NAMES = [
    "Cow_Body",
    "Eye_L",
    "Eye_R",
    "Horn_L",
    "Horn_R",
    "Hoof_LF",
    "Hoof_LB",
    "Hoof_RF",
    "Hoof_RB",
    "TailTuft",
]


def _smoothstep(edge0: float, edge1: float, x: np.ndarray | float) -> np.ndarray | float:
    """Smooth Hermite interpolation supporting both ascending and descending edge bounds."""
    span = edge1 - edge0
    if abs(span) < 1e-8:
        return np.zeros_like(x, dtype=np.float32) if isinstance(x, np.ndarray) else 0.0
    t = np.clip((x - edge0) / span, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _rot_around_pivot(pts: np.ndarray, pivot: np.ndarray, rx: float, ry: float, rz: float, weights: np.ndarray) -> np.ndarray:
    """Smoothly rotates points around pivot by Euler XYZ (radians) scaled by per-vertex weights [0..1]."""
    out = pts.copy()
    mask = weights > 1e-4
    if not np.any(mask):
        return out
    for idx in np.where(mask)[0]:
        w = float(weights[idx])
        mat = Euler((rx * w, ry * w, rz * w), "XYZ").to_matrix()
        v = Vector(pts[idx] - pivot)
        out[idx] = pivot + np.array(mat @ v)
    return out


def _fbm3(pts: np.ndarray, freq: float = 2.6, seed_off: tuple[float, float, float] = (1.3, 2.7, 0.8)) -> np.ndarray:
    """Fast deterministic trigonometric 3D noise field in [0..1] for natural cow coat patches."""
    x = pts[:, 0] * freq + seed_off[0]
    y = pts[:, 1] * freq + seed_off[1]
    z = pts[:, 2] * freq + seed_off[2]
    n1 = np.sin(x * 1.1 + np.cos(y * 0.9 + z * 0.7)) * np.cos(y * 1.2 - np.sin(z * 1.1 + x * 0.8))
    n2 = np.sin(x * 2.3 - z * 1.9 + 1.4) * np.cos(y * 2.5 + x * 1.7 - 0.6)
    n3 = np.sin(z * 4.7 + y * 3.9 + x * 3.1)
    val = 0.5 + 0.30 * n1 + 0.14 * n2 + 0.06 * n3
    return np.clip(val, 0.0, 1.0)


def _create_pbr_materials() -> list[bpy.types.Material]:
    """Creates 5 clean glTF-compatible PBR materials reading vertex Color attributes."""
    specs = [
        ("CowCoatMat", 0.62, 0.02, 0.25),
        ("CowNoseMat", 0.24, 0.02, 0.55),
        ("CowEyeMat", 0.06, 0.05, 0.85),
        ("CowHornMat", 0.40, 0.02, 0.50),
        ("CowHoofMat", 0.46, 0.02, 0.48),
    ]
    mats: list[bpy.types.Material] = []
    for name, rough, metal, spec in specs:
        mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
        mat.use_nodes = True
        nt = mat.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        attr = nt.nodes.new("ShaderNodeAttribute")
        attr.attribute_name = "Color"

        for s in bsdf.inputs:
            if s.identifier == "Roughness":
                s.default_value = rough
            elif s.identifier == "Metallic":
                s.default_value = metal
            elif s.identifier == "Specular IOR Level":
                s.default_value = spec

        nt.links.new(
            next(o for o in attr.outputs if o.identifier == "Color"),
            next(i for i in bsdf.inputs if i.identifier == "Base Color"),
        )
        nt.links.new(
            next(o for o in bsdf.outputs if o.identifier == "BSDF"),
            next(i for i in out.inputs if i.identifier == "Surface"),
        )
        mats.append(mat)
    return mats


def _load_clean_master_parts() -> dict[str, bpy.types.Object]:
    """Loads master parts, decimates Cow_Body for mobile game use, and restores symmetric unposed coords."""
    src_file = MASTER_TMP if MASTER_TMP.is_file() else SOURCE_BLEND
    if not src_file.is_file():
        raise FileNotFoundError(f"Missing master cow source file: {src_file}")

    bpy.ops.wm.read_factory_settings(use_empty=True)
    with bpy.data.libraries.load(str(src_file), link=False) as (data_from, data_to):
        wanted = [n for n in PART_NAMES if n in data_from.objects]
        if not wanted:
            wanted = [n for n in data_from.objects if n.startswith("Master_")]
        data_to.objects = wanted

    parts: dict[str, bpy.types.Object] = {}
    for obj in data_to.objects:
        if obj is None or obj.type != "MESH":
            continue
        clean_name = obj.name.replace("Master_", "")
        bpy.context.collection.objects.link(obj)
        # Bake object local matrix_basis BEFORE clearing parent (parent 'Cow' is at identity)
        mb = obj.matrix_basis.copy()
        obj.parent = None
        if mb != Matrix.Identity(4):
            obj.data.transform(mb)
        obj.matrix_world = Matrix.Identity(4)
        parts[clean_name] = obj

    body = parts["Cow_Body"]
    if len(body.data.polygons) > 15000:
        bpy.ops.object.select_all(action="DESELECT")
        body.select_set(True)
        bpy.context.view_layer.objects.active = body
        dec = body.modifiers.new("GameDecimate", "DECIMATE")
        dec.ratio = 0.025
        bpy.ops.object.modifier_apply(modifier="GameDecimate")

    # Restore exact symmetric unposed vertex coordinates on Cow_Body so every pose starts symmetrically!
    me = body.data
    n_v = len(me.vertices)
    if "unposed_co" in me.attributes:
        uco = np.empty(n_v * 3, dtype=np.float32)
        me.attributes["unposed_co"].data.foreach_get("vector", uco)
        me.vertices.foreach_set("co", uco)
        me.update()

    # Un-pose Eye_L/R and Horn_L/R from the -13 deg yaw / -2.5 deg pitch head pose so they match unposed Cow_Body
    piv = np.array([0.0, -0.74, 1.24])
    inv_yaw = Euler((0.0, 0.0, math.radians(13.0)), "XYZ").to_matrix()
    inv_pitch = Euler((math.radians(2.5), 0.0, 0.0), "XYZ").to_matrix()
    inv_mat = inv_pitch @ inv_yaw

    # Only invert if eyes are currently posed (Eye_R x < -0.11 or Eye_L y < -0.96)
    eye_l = parts["Eye_L"]
    eye_l_co = np.empty(len(eye_l.data.vertices) * 3, dtype=np.float32)
    eye_l.data.vertices.foreach_get("co", eye_l_co)
    if float(np.mean(eye_l_co.reshape(-1, 3)[:, 0])) < 0.075:
        for pname in ("Eye_L", "Eye_R", "Horn_L", "Horn_R"):
            po = parts[pname]
            pme = po.data
            nv = len(pme.vertices)
            arr = np.empty(nv * 3, dtype=np.float32)
            pme.vertices.foreach_get("co", arr)
            pts = arr.reshape(-1, 3)
            for k in range(nv):
                w = float(np.clip((-0.52 - pts[k, 1]) / 0.24, 0.0, 1.0))
                w = 0.5 - 0.5 * math.cos(math.pi * w)
                # Approximate inverse at full head weight (w~1 for eyes & horns)
                if w > 0.1:
                    m_inv = Euler((math.radians(2.5 * w), 0.0, 0.0), "XYZ").to_matrix() @ Euler((0.0, 0.0, math.radians(13.0 * w)), "XYZ").to_matrix()
                    pts[k] = piv + np.array(m_inv @ Vector(pts[k] - piv))
            pme.vertices.foreach_set("co", pts.ravel())
            pme.update()

    return parts


def _compute_vertex_ao(mesh_obj: bpy.types.Object, samples: int = 10) -> np.ndarray:
    """Fast BVHTree hemisphere raycast Ambient Occlusion per vertex in [0.35..1.0]."""
    bm = bmesh.new()
    bm.from_mesh(mesh_obj.data)
    bm.verts.ensure_lookup_table()
    bvh = BVHTree.FromBMesh(bm, epsilon=0.001)

    # Golden-spiral hemisphere sample directions
    dirs = []
    golden = math.pi * (3.0 - math.sqrt(5.0))
    for i in range(samples):
        z = (i + 0.5) / samples
        r = math.sqrt(max(0.0, 1.0 - z * z))
        phi = golden * i
        dirs.append(Vector((math.cos(phi) * r, math.sin(phi) * r, z)))

    ao_vals = np.ones(len(bm.verts), dtype=np.float32)
    max_dist = 0.24
    for vi, v in enumerate(bm.verts):
        n = v.normal.normalized()
        if n.length_squared < 1e-6:
            continue
        up = Vector((0.0, 0.0, 1.0)) if abs(n.z) < 0.9 else Vector((1.0, 0.0, 0.0))
        t1 = n.cross(up).normalized()
        t2 = n.cross(t1).normalized()
        hits = 0
        origin = v.co + n * 0.004
        for d in dirs:
            world_d = (t1 * d.x + t2 * d.y + n * d.z).normalized()
            loc, _norm, _idx, dist = bvh.ray_cast(origin, world_d, max_dist)
            if loc is not None and dist < max_dist:
                hits += 1
        ao_vals[vi] = 1.0 - 0.62 * (hits / float(samples))
    bm.free()
    return ao_vals


def _apply_pose_to_pts(pts: np.ndarray, pose: dict) -> np.ndarray:
    """Deforms a full unified cow point cloud cleanly into natural static poses."""
    orig = pts.copy()
    out = pts.copy()

    # 1) Optional Lying-Down Pose (sternal recumbency)
    if pose.get("lie_down", False):
        # Fold forelegs first at carpal knee, then swing whole forelimb gently forward at shoulder
        for sign in (-1.0, 1.0):
            side_mask = (orig[:, 0] * sign > 0.04) & (orig[:, 1] < 0.05)

            # Knee pivot (±0.18, -0.43, 0.37): +rx folds cannon BACKWARD (+Y) and UP under brisket
            w_knee = _smoothstep(0.45, 0.31, orig[:, 2]) * side_mask.astype(float)
            piv_k = np.array([0.18 * sign, -0.43, 0.37])
            out = _rot_around_pivot(out, piv_k, math.radians(122.0), math.radians(-10.0 * sign), 0.0, w_knee)

            # Shoulder/elbow fold: -rx swings forearm & folded knee forward (-Y) & slightly up
            w_arm = _smoothstep(0.94, 0.68, orig[:, 2]) * side_mask.astype(float)
            piv_s = np.array([0.18 * sign, -0.44, 0.90])
            out = _rot_around_pivot(out, piv_s, math.radians(-26.0), math.radians(-6.0 * sign), 0.0, w_arm)

            # Hindlegs: first bend hock FORWARD (-Y) so cannon tucks along belly/flank
            hind_mask = (orig[:, 0] * sign > 0.04) & (orig[:, 1] > 0.25)
            hock_y = 0.62 if sign > 0.0 else 0.78
            hip_y = 0.54 if sign > 0.0 else 0.68
            w_hock = _smoothstep(0.50, 0.35, orig[:, 2]) * hind_mask.astype(float)
            piv_h = np.array([0.185 * sign, hock_y, 0.44])
            out = _rot_around_pivot(out, piv_h, math.radians(-82.0), math.radians(10.0 * sign), 0.0, w_hock)

            # Swing whole thigh + tucked cannon forward (-Y) & gently outward (-ry*sign) around hip
            w_hip = _smoothstep(1.02, 0.70, orig[:, 2]) * hind_mask.astype(float)
            piv_hip = np.array([0.185 * sign, hip_y, 1.00])
            out = _rot_around_pivot(out, piv_hip, math.radians(-38.0), math.radians(-14.0 * sign), 0.0, w_hip)

        # Calm neck & head pose computed on unposed spine before cozy torso lean
        w_neck = _smoothstep(-0.44, -0.78, orig[:, 1])
        out = _rot_around_pivot(
            out,
            np.array([0.0, -0.52, 1.12]),
            math.radians(pose.get("neck_pitch", -4.0)),
            math.radians(pose.get("neck_roll", 4.0)),
            math.radians(pose.get("neck_yaw", 26.0)),
            w_neck,
        )

        # Curl tail gently onto hip/ground
        w_tail = _smoothstep(0.86, 0.96, orig[:, 1]) * _smoothstep(1.24, 0.85, orig[:, 2])
        out = _rot_around_pivot(out, np.array([0.0, 0.92, 1.20]), math.radians(18.0), math.radians(24.0), 0.0, w_tail)

        # Cozy body lean (5.5 deg roll) and seat firmly onto ground plane Z=0
        out = _rot_around_pivot(out, np.array([0.0, 0.0, 0.50]), 0.0, math.radians(5.5), 0.0, np.ones(len(out)))
        out[:, 2] -= float(np.min(out[:, 2]))
        return out

    # 2) Optional Walking Stride on standing legs
    stride = float(pose.get("stride", 0.0))
    if abs(stride) > 1e-4:
        for sign, f_ang, h_ang in ((-1.0, -11.0 * stride, 14.0 * stride), (1.0, 15.0 * stride, -11.0 * stride)):
            f_mask = (orig[:, 0] * sign > 0.05) & (orig[:, 1] < -0.15)
            w_f = _smoothstep(0.95, 0.65, orig[:, 2]) * f_mask.astype(float)
            out = _rot_around_pivot(out, np.array([0.18 * sign, -0.44, 0.94]), math.radians(f_ang), 0.0, 0.0, w_f)

            h_mask = (orig[:, 0] * sign > 0.05) & (orig[:, 1] > 0.30)
            w_h = _smoothstep(0.96, 0.62, orig[:, 2]) * h_mask.astype(float)
            out = _rot_around_pivot(out, np.array([0.185 * sign, 0.64, 0.96]), math.radians(h_ang), 0.0, 0.0, w_h)

    # 3) Neck & Head Pitch/Yaw/Roll (weights from unposed orig Y!)
    w_neck = _smoothstep(-0.44, -0.78, orig[:, 1])
    out = _rot_around_pivot(
        out,
        np.array([0.0, -0.52, 1.12]),
        math.radians(pose.get("neck_pitch", 0.0)),
        math.radians(pose.get("neck_roll", 0.0)),
        math.radians(pose.get("neck_yaw", 0.0)),
        w_neck,
    )

    # 4) Tail swish (weights from unposed orig Y/Z!)
    tail_yaw = float(pose.get("tail_yaw", 0.0))
    tail_pitch = float(pose.get("tail_pitch", 0.0))
    if abs(tail_yaw) > 0.1 or abs(tail_pitch) > 0.1:
        w_tail = _smoothstep(0.86, 0.95, orig[:, 1]) * _smoothstep(1.26, 0.95, orig[:, 2])
        out = _rot_around_pivot(out, np.array([0.0, 0.92, 1.20]), math.radians(tail_pitch), math.radians(tail_yaw), 0.0, w_tail)

    # Ground lowest point strictly at Z = 0.0 across whole cow
    out[:, 2] -= float(np.min(out[:, 2]))
    return out


def _compute_coat_colors(unposed_co: np.ndarray, part_tag: np.ndarray, variant: dict) -> np.ndarray:
    """Computes realistic per-vertex sRGB colors for 5 cattle breeds/patterns."""
    n = len(unposed_co)
    col = np.zeros((n, 3), dtype=np.float32)
    x, y, z = unposed_co[:, 0], unposed_co[:, 1], unposed_co[:, 2]
    ax = np.abs(x)

    breed = variant["breed"]
    n_macro = _fbm3(unposed_co, freq=2.2, seed_off=variant["seed"])
    n_micro = _fbm3(unposed_co, freq=9.5, seed_off=(3.1, 1.2, 4.4))

    if breed == "black":
        base = np.array([0.042, 0.042, 0.047]) * (0.85 + 0.30 * n_macro[:, None])
        muz_c = np.array([0.065, 0.058, 0.062])
        udd_c = np.array([0.085, 0.070, 0.075])
        tail_c = np.array([0.036, 0.036, 0.040])
        hoof_c = np.array([0.11, 0.10, 0.095])
    elif breed == "holstein":
        # Classic black & white spotted patches (smooth-edged organic blotches)
        spot_field = _fbm3(unposed_co, freq=2.7, seed_off=variant["seed"])
        spot_mask = _smoothstep(0.47, 0.53, spot_field)[:, None]
        white = np.array([0.86, 0.84, 0.78]) * (0.94 + 0.10 * n_micro[:, None])
        black = np.array([0.048, 0.048, 0.054]) * (0.85 + 0.25 * n_micro[:, None])
        base = white * (1.0 - spot_mask) + black * spot_mask
        # Dark eye patches & white blaze on forehead
        muz_c = np.array([0.74, 0.50, 0.52])
        udd_c = np.array([0.82, 0.58, 0.60])
        tail_c = np.array([0.05, 0.05, 0.055])
        hoof_c = np.array([0.14, 0.13, 0.12])
    elif breed == "hereford":
        # Rich chestnut red-brown with classic white face (red ears), crest, brisket/belly underline & socks
        red = np.array([0.44, 0.15, 0.07]) * (0.84 + 0.28 * n_macro[:, None])
        white = np.array([0.88, 0.85, 0.79])
        face_w = _smoothstep(-0.78, -0.90, y) * _smoothstep(0.96, 1.08, z) * _smoothstep(0.19, 0.14, ax)
        crest_w = _smoothstep(-0.40, -0.82, y) * _smoothstep(1.26, 1.34, z) * _smoothstep(0.10, 0.04, ax)
        belly_w = _smoothstep(0.68, 0.56, z) * _smoothstep(0.18, 0.06, ax) * _smoothstep(-0.82, -0.58, y)
        sock_w = _smoothstep(0.32, 0.20, z)
        w_mask = np.clip(np.maximum.reduce([face_w, crest_w, belly_w, sock_w]), 0.0, 1.0)[:, None]
        base = red * (1.0 - w_mask) + white * w_mask
        muz_c = np.array([0.74, 0.48, 0.48])
        udd_c = np.array([0.78, 0.54, 0.54])
        tail_c = np.array([0.85, 0.82, 0.76])
        hoof_c = np.array([0.28, 0.23, 0.18])
    elif breed == "jersey":
        # Golden fawn brown with darker shading on face/shoulders/legs + dark nose with pale mealy muzzle ring
        fawn = np.array([0.52, 0.32, 0.17]) * (0.86 + 0.26 * n_macro[:, None])
        dark_pts = np.array([0.22, 0.13, 0.075])
        dark_mask = np.clip(
            _smoothstep(-0.72, -1.05, y) * 0.55 + _smoothstep(0.45, 0.15, z) * 0.45,
            0.0,
            0.75,
        )[:, None]
        base = fawn * (1.0 - dark_mask) + dark_pts * dark_mask
        # Pale mealy ring just behind nose pad
        mealy = (_smoothstep(-1.05, -1.11, y) * (1.0 - _smoothstep(-1.12, -1.16, y)))[:, None]
        base = base * (1.0 - mealy * 0.7) + np.array([0.76, 0.68, 0.56]) * (mealy * 0.7)
        muz_c = np.array([0.09, 0.075, 0.07])
        udd_c = np.array([0.58, 0.42, 0.34])
        tail_c = np.array([0.12, 0.09, 0.07])
        hoof_c = np.array([0.14, 0.12, 0.10])
    else:  # "dun" (Creamy Charolais / Tan-Dun)
        cream = np.array([0.76, 0.67, 0.52]) * (0.90 + 0.18 * n_macro[:, None])
        warm_tan = np.array([0.58, 0.48, 0.36])
        pts_m = np.clip(_smoothstep(0.42, 0.12, z) * 0.45 + _smoothstep(-0.75, -1.05, y) * 0.30, 0.0, 0.65)[:, None]
        base = cream * (1.0 - pts_m) + warm_tan * pts_m
        muz_c = np.array([0.54, 0.37, 0.35])
        udd_c = np.array([0.72, 0.54, 0.50])
        tail_c = np.array([0.62, 0.54, 0.42])
        hoof_c = np.array([0.28, 0.24, 0.20])

    col[:] = base

    # Apply muzzle, udder, inner ear, horn, hoof, eye, tailtuft tags
    # part_tag: 0=body, 1=muzzle, 2=nostril, 3=udder, 4=ear_inner, 5=eye, 6=horn, 7=hoof, 8=tailtuft
    m_muz = (part_tag == 1)
    m_nos = (part_tag == 2)
    m_udd = (part_tag == 3)
    m_ear = (part_tag == 4)
    m_eye = (part_tag == 5)
    m_hrn = (part_tag == 6)
    m_hof = (part_tag == 7)
    m_tt  = (part_tag == 8)

    col[m_muz] = muz_c * (0.92 + 0.15 * n_micro[m_muz, None])
    col[m_nos] = muz_c * 0.28
    col[m_udd] = udd_c
    col[m_ear] = muz_c * 0.62
    col[m_eye] = np.array([0.04, 0.025, 0.015])
    # Horns: warm dark base -> ivory-gray body -> dark tip
    hz = np.clip((z[m_hrn] - 1.43) / 0.15, 0.0, 1.0)
    horn_col = np.zeros((np.sum(m_hrn), 3), dtype=np.float32)
    for k, t in enumerate(hz):
        if t < 0.25:
            u = t / 0.25
            horn_col[k] = np.array([0.28, 0.25, 0.22]) * (1 - u) + np.array([0.76, 0.72, 0.65]) * u
        elif t < 0.72:
            horn_col[k] = np.array([0.78, 0.74, 0.67])
        else:
            u = (t - 0.72) / 0.28
            horn_col[k] = np.array([0.78, 0.74, 0.67]) * (1 - u) + np.array([0.14, 0.12, 0.11]) * u
    col[m_hrn] = horn_col
    col[m_hof] = hoof_c * (0.88 + 0.20 * n_micro[m_hof, None])
    col[m_tt] = tail_c

    return np.clip(col, 0.0, 1.0)


def _build_cow_variant(
    master_parts: dict[str, bpy.types.Object],
    mats: list[bpy.types.Material],
    variant: dict,
) -> bpy.types.Object:
    """Builds one posed, multi-material, vertex-colored + AO static cow mesh."""
    bm_all = bmesh.new()
    unposed_all: list[np.ndarray] = []
    tags_all: list[int] = []
    mat_idx_all: list[int] = []

    # 1) Process Cow_Body
    body_obj = master_parts["Cow_Body"]
    bme = body_obj.data
    nbv = len(bme.vertices)

    muz_arr = np.zeros(nbv, dtype=np.float32)
    nos_arr = np.zeros(nbv, dtype=np.float32)
    udd_arr = np.zeros(nbv, dtype=np.float32)
    ear_arr = np.zeros(nbv, dtype=np.float32)
    if "muzzle_mask" in bme.attributes:
        bme.attributes["muzzle_mask"].data.foreach_get("value", muz_arr)
    if "nostril_mask" in bme.attributes:
        bme.attributes["nostril_mask"].data.foreach_get("value", nos_arr)
    if "udder_mask" in bme.attributes:
        bme.attributes["udder_mask"].data.foreach_get("value", udd_arr)
    if "ear_inner_mask" in bme.attributes:
        bme.attributes["ear_inner_mask"].data.foreach_get("value", ear_arr)

    bco = np.empty(nbv * 3, dtype=np.float32)
    bme.vertices.foreach_get("co", bco)
    bco = bco.reshape(-1, 3)

    all_unposed_chunks: list[np.ndarray] = [bco]
    all_poly_verts: list[tuple[int, ...]] = []
    for vi in range(nbv):
        unposed_all.append(bco[vi])
        if nos_arr[vi] > 0.45:
            tags_all.append(2)
        elif muz_arr[vi] > 0.45:
            tags_all.append(1)
        elif udd_arr[vi] > 0.45:
            tags_all.append(3)
        elif ear_arr[vi] > 0.45:
            tags_all.append(4)
        else:
            tags_all.append(0)

    for poly in bme.polygons:
        all_poly_verts.append(tuple(int(vi) for vi in poly.vertices))
        avg_muz = sum(muz_arr[vi] for vi in poly.vertices) / len(poly.vertices)
        mat_idx_all.append(1 if avg_muz > 0.45 else 0)

    # 2) Append Eye_L/R, Horn_L/R, Hoof_*, TailTuft to the same unified point cloud!
    part_specs = [
        ("Eye_L", 5, 2),
        ("Eye_R", 5, 2),
        ("Horn_L", 6, 3),
        ("Horn_R", 6, 3),
        ("Hoof_LF", 7, 4),
        ("Hoof_LB", 7, 4),
        ("Hoof_RF", 7, 4),
        ("Hoof_RB", 7, 4),
        ("TailTuft", 8, 0),
    ]
    vert_offset = nbv
    for pname, ptag, pmat in part_specs:
        po = master_parts[pname]
        pme = po.data
        nv = len(pme.vertices)
        arr = np.empty(nv * 3, dtype=np.float32)
        pme.vertices.foreach_get("co", arr)
        pco = arr.reshape(-1, 3)
        all_unposed_chunks.append(pco)
        for vi in range(nv):
            unposed_all.append(pco[vi])
            tags_all.append(ptag)
        for poly in pme.polygons:
            all_poly_verts.append(tuple(vert_offset + int(vi) for vi in poly.vertices))
            mat_idx_all.append(pmat)
        vert_offset += nv

    # Pose all parts together as one unified cow so Z_min, eyes, horns, hooves, and tail stay locked!
    posed_all = _apply_pose_to_pts(np.vstack(all_unposed_chunks), variant["pose"])
    v_map = [bm_all.verts.new(tuple(p)) for p in posed_all]
    for pverts in all_poly_verts:
        f = bm_all.faces.new([v_map[vi] for vi in pverts])
        f.smooth = True

    bmesh.ops.recalc_face_normals(bm_all, faces=bm_all.faces)
    me_out = bpy.data.meshes.new(variant["name"])
    bm_all.to_mesh(me_out)
    bm_all.free()

    for m in mats:
        me_out.materials.append(m)
    for fi, poly in enumerate(me_out.polygons):
        poly.material_index = mat_idx_all[fi]
        poly.use_smooth = True

    obj_out = bpy.data.objects.new(variant["name"], me_out)
    bpy.context.collection.objects.link(obj_out)

    # Bake raytraced Ambient Occlusion & breed coat colors onto CORNER Color attribute!
    ao_vals = _compute_vertex_ao(obj_out, samples=10)
    uco_np = np.array(unposed_all, dtype=np.float32)
    tag_np = np.array(tags_all, dtype=np.int32)
    rgb_np = _compute_coat_colors(uco_np, tag_np, variant) * ao_vals[:, None]

    # Subtle dorsal sun highlight & belly under-shadowing for rich volume in mobile renderer
    z_shade = np.clip(0.84 + 0.18 * _smoothstep(0.35, 1.35, uco_np[:, 2]), 0.78, 1.05)[:, None]
    rgb_np = np.clip(rgb_np * z_shade, 0.0, 1.0)

    attr = me_out.color_attributes.new(name="Color", type="BYTE_COLOR", domain="CORNER")
    me_out.color_attributes.active_color = attr
    me_out.color_attributes.render_color_index = 0
    for poly in me_out.polygons:
        for loop_idx, vert_idx in zip(poly.loop_indices, poly.vertices):
            c = rgb_np[vert_idx]
            attr.data[loop_idx].color_srgb = (float(c[0]), float(c[1]), float(c[2]), 1.0)

    me_out.update()
    return obj_out


VARIANTS = [
    {
        "name": "Cow_Alert_Black",
        "breed": "black",
        "seed": (1.1, 2.3, 0.7),
        "pose": {"neck_pitch": 2.0, "neck_yaw": -14.0, "neck_roll": 0.0, "tail_yaw": 3.0, "tail_pitch": 0.0, "stride": 0.0},
    },
    {
        "name": "Cow_Graze_Holstein",
        "breed": "holstein",
        "seed": (4.7, 1.9, 3.2),
        "pose": {"neck_pitch": 42.0, "neck_yaw": 10.0, "neck_roll": -3.0, "tail_yaw": -8.0, "tail_pitch": 3.0, "stride": 0.4},
    },
    {
        "name": "Cow_Drink_Hereford",
        "breed": "hereford",
        "seed": (2.5, 5.1, 1.4),
        "pose": {"neck_pitch": 32.0, "neck_yaw": -8.0, "neck_roll": 0.0, "tail_yaw": 10.0, "tail_pitch": 4.0, "stride": -0.35},
    },
    {
        "name": "Cow_Rest_Jersey",
        "breed": "jersey",
        "seed": (6.2, 3.8, 2.1),
        "pose": {"lie_down": True, "neck_pitch": -4.0, "neck_yaw": 26.0, "neck_roll": 4.0},
    },
    {
        "name": "Cow_Walk_Dun",
        "breed": "dun",
        "seed": (8.4, 0.9, 5.5),
        "pose": {"neck_pitch": -5.0, "neck_yaw": 16.0, "neck_roll": 0.0, "tail_yaw": -6.0, "tail_pitch": 7.0, "stride": 1.0},
    },
]


def main() -> None:
    master_parts = _load_clean_master_parts()
    mats = _create_pbr_materials()

    built_objs: list[bpy.types.Object] = []
    for var in VARIANTS:
        obj = _build_cow_variant(master_parts, mats, var)
        built_objs.append(obj)
        print(f"Built {obj.name}: verts={len(obj.data.vertices)} polys={len(obj.data.polygons)}")

    # Save workbench .blend including master parts + all 5 variants spaced out cleanly
    for idx, obj in enumerate(built_objs):
        obj.location = ((idx - 2) * 1.4, 0.0, 0.0)
    for mname, mo in master_parts.items():
        mo.name = f"Master_{mname}"
        mo.hide_viewport = True
        mo.hide_render = True

    SOURCE_BLEND.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE_BLEND))

    # Remove hidden master parts & reset variant origins to (0,0,0) before exporting GLB
    for mo in list(master_parts.values()):
        bpy.data.objects.remove(mo, do_unlink=True)
    for obj in built_objs:
        obj.location = (0.0, 0.0, 0.0)

    OUT_GLB.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(OUT_GLB),
        export_format="GLB",
        export_vertex_color="MATERIAL",
    )
    print(f"Exported {len(built_objs)} cow variants to {OUT_GLB} and saved {SOURCE_BLEND}.")


if __name__ == "__main__":
    main()
