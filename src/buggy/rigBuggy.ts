import * as THREE from 'three';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import { BuggyMaterialManager } from './camoMaterials';

export interface BuggyRig {
  root: THREE.Group;
  chassisBody: THREE.Group;
  wheelSteerFL: THREE.Group;
  wheelSteerFR: THREE.Group;
  wheelSpinFL: THREE.Group;
  wheelSpinFR: THREE.Group;
  wheelSpinRL: THREE.Group;
  wheelSpinRR: THREE.Group;
  steeringWheelPivot: THREE.Group;
  steeringWheelAxis: THREE.Vector3;
  turretYawPivot: THREE.Group;
  turretPitchPivot: THREE.Group;
  headlightBeams: THREE.Mesh[];
  wheelRadius: number;
  wheelbase: number;
  trackWidth: number;
  materials: BuggyMaterialManager;
}

const TINY_NO_SHADOW_PREFIXES = [
  'roof_bolt_',
  'taillight_gh_',
  'taillight_gv_',
  'taillight_lens_',
  'fender_gill_',
  'fender_led_',
  'headlight_led_',
  'roof_spot_led_',
  'gauge_',
  'console_switch_',
  'turn_signal_',
  'shackle_pin_',
  'winch_cable_',
  'seat_slot_',
  'pax_pouch_buckle_',
  'pax_flag_',
  'mg_brake_rib_',
  'mg_sight_',
  'front_marker_',
  'rear_marker_',
];

function shouldCastShadow(meshName: string, matName: string): boolean {
  if (matName === 'Glass' || matName === 'Lamp') return false;
  for (const prefix of TINY_NO_SHADOW_PREFIXES) {
    if (meshName.startsWith(prefix)) return false;
  }
  return true;
}

function getWorldBox(objects: THREE.Object3D[]): THREE.Box3 {
  const box = new THREE.Box3();
  for (const obj of objects) {
    obj.updateMatrixWorld(true);
    box.expandByObject(obj);
  }
  return box;
}

function addCamoPositionAttribute(mesh: THREE.Mesh, rootInvMatrix: THREE.Matrix4): void {
  const geom = mesh.geometry;
  const posAttr = geom.getAttribute('position');
  if (!posAttr) return;

  const toBuggyLocal = new THREE.Matrix4().multiplyMatrices(rootInvMatrix, mesh.matrixWorld);
  const v = new THREE.Vector3();
  const camoArray = new Float32Array(posAttr.count * 3);

  for (let i = 0; i < posAttr.count; i++) {
    v.fromBufferAttribute(posAttr, i).applyMatrix4(toBuggyLocal);
    camoArray[i * 3] = v.x;
    camoArray[i * 3 + 1] = v.y;
    camoArray[i * 3 + 2] = v.z;
  }

  geom.setAttribute('aCamoPos', new THREE.BufferAttribute(camoArray, 3));
}

function mergeDirectChildMeshes(group: THREE.Group, label: string): void {
  group.updateMatrixWorld(true);
  const groupInv = new THREE.Matrix4().copy(group.matrixWorld).invert();

  const directMeshes: THREE.Mesh[] = [];
  for (const child of group.children) {
    if (child instanceof THREE.Mesh && !Array.isArray(child.material)) {
      directMeshes.push(child);
    }
  }
  if (directMeshes.length <= 1) return;

  const buckets = new Map<
    string,
    {
      material: THREE.Material;
      castShadow: boolean;
      receiveShadow: boolean;
      meshes: THREE.Mesh[];
    }
  >();

  for (const mesh of directMeshes) {
    const mat = mesh.material as THREE.Material;
    const key = `${mat.uuid}_${mesh.castShadow ? 1 : 0}_${mesh.receiveShadow ? 1 : 0}`;
    let bucket = buckets.get(key);
    if (!bucket) {
      bucket = {
        material: mat,
        castShadow: mesh.castShadow,
        receiveShadow: mesh.receiveShadow,
        meshes: [],
      };
      buckets.set(key, bucket);
    }
    bucket.meshes.push(mesh);
  }

  let partIdx = 0;
  for (const bucket of buckets.values()) {
    if (bucket.meshes.length <= 1) continue;

    const prepared: THREE.BufferGeometry[] = [];
    let anyNonIndexed = false;

    for (const m of bucket.meshes) {
      const g = m.geometry.clone();
      // Normalize attributes so all geometries in the bucket share identical layout
      for (const attrName of Object.keys(g.attributes)) {
        if (attrName !== 'position' && attrName !== 'normal' && attrName !== 'aCamoPos') {
          g.deleteAttribute(attrName);
        }
      }
      if (!g.getAttribute('normal')) {
        g.computeVertexNormals();
      }
      const relMat = new THREE.Matrix4().multiplyMatrices(groupInv, m.matrixWorld);
      // Transform position & normal to group space; aCamoPos stays in BuggyRoot rest space
      g.applyMatrix4(relMat);
      if (!g.index) {
        anyNonIndexed = true;
      }
      prepared.push(g);
    }

    const normalized = anyNonIndexed
      ? prepared.map((g) => (g.index ? g.toNonIndexed() : g))
      : prepared;

    const mergedGeo = mergeGeometries(normalized, false);
    for (const g of prepared) g.dispose();
    if (anyNonIndexed) {
      for (const g of normalized) g.dispose();
    }

    if (!mergedGeo) continue;

    for (const oldMesh of bucket.meshes) {
      group.remove(oldMesh);
      oldMesh.geometry.dispose();
    }

    const mergedMesh = new THREE.Mesh(mergedGeo, bucket.material);
    mergedMesh.name = `${label}_merged_${partIdx++}`;
    mergedMesh.castShadow = bucket.castShadow;
    mergedMesh.receiveShadow = bucket.receiveShadow;
    group.add(mergedMesh);
  }
}

function createHeadlightBeamTexture(): THREE.CanvasTexture {
  const w = 128;
  const h = 256;
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext('2d')!;

  const grad = ctx.createLinearGradient(0, h, 0, 0);
  grad.addColorStop(0.0, 'rgba(255, 240, 200, 0.45)');
  grad.addColorStop(0.35, 'rgba(255, 236, 190, 0.22)');
  grad.addColorStop(1.0, 'rgba(255, 230, 180, 0.0)');

  ctx.fillStyle = grad;
  ctx.beginPath();
  ctx.moveTo(w * 0.38, h);
  ctx.lineTo(w * 0.62, h);
  ctx.lineTo(w * 0.98, 0);
  ctx.lineTo(w * 0.02, 0);
  ctx.closePath();
  ctx.fill();

  // Soft lateral falloff mask
  ctx.globalCompositeOperation = 'destination-in';
  const sideGrad = ctx.createRadialGradient(w * 0.5, h * 0.65, w * 0.05, w * 0.5, h * 0.5, w * 0.56);
  sideGrad.addColorStop(0, 'rgba(255,255,255,1)');
  sideGrad.addColorStop(0.7, 'rgba(255,255,255,0.55)');
  sideGrad.addColorStop(1, 'rgba(255,255,255,0)');
  ctx.fillStyle = sideGrad;
  ctx.fillRect(0, 0, w, h);

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

export async function loadAndRigBuggy(
  url = '/models/chaborz.glb',
  onProgress?: (pct: number) => void
): Promise<BuggyRig> {
  const loader = new GLTFLoader();
  const gltf = await new Promise<import('three/examples/jsm/loaders/GLTFLoader.js').GLTF>((resolve, reject) => {
    loader.load(
      url,
      resolve,
      (evt) => {
        if (evt.total > 0 && onProgress) {
          onProgress(Math.min(99, Math.round((evt.loaded / evt.total) * 100)));
        }
      },
      reject
    );
  });

  const importedRoot = gltf.scene;
  importedRoot.updateMatrixWorld(true);

  const root = new THREE.Group();
  root.name = 'BuggyRoot';

  const chassisBody = new THREE.Group();
  chassisBody.name = 'ChassisBody';
  root.add(chassisBody);

  const materials = new BuggyMaterialManager();
  const seenGeometries = new Set<THREE.BufferGeometry>();
  const meshMap = new Map<string, THREE.Mesh>();
  const allMeshes: THREE.Mesh[] = [];

  root.updateMatrixWorld(true);
  const rootInv = new THREE.Matrix4().copy(root.matrixWorld).invert();

  importedRoot.traverse((obj) => {
    if (obj instanceof THREE.Mesh) {
      if (seenGeometries.has(obj.geometry)) {
        obj.geometry = obj.geometry.clone();
      }
      seenGeometries.add(obj.geometry);

      addCamoPositionAttribute(obj, rootInv);
      materials.registerMesh(obj);

      const matName =
        !Array.isArray(obj.material) && obj.material
          ? obj.material.userData.sourceName || ''
          : '';
      obj.castShadow = shouldCastShadow(obj.name, matName);
      obj.receiveShadow = true;

      meshMap.set(obj.name, obj);
      allMeshes.push(obj);
    }
  });

  // Helper to claim meshes into a specific pivot group
  const claimed = new Set<THREE.Mesh>();
  const attachNamed = (target: THREE.Group, names: string[]) => {
    for (const name of names) {
      const m = meshMap.get(name);
      if (m) {
        target.attach(m);
        claimed.add(m);
      }
    }
  };

  const makeWheelAssembly = (suffix: 'fl' | 'fr' | 'rl' | 'rr', steerable: boolean) => {
    const names = [`tire_${suffix}`, `rim_${suffix}`, `hub_${suffix}`, `brake_${suffix}`];
    const tire = meshMap.get(`tire_${suffix}`);
    if (!tire) {
      throw new Error(`Missing wheel mesh tire_${suffix}`);
    }
    const box = getWorldBox([tire]);
    const center = box.getCenter(new THREE.Vector3());

    const spinGroup = new THREE.Group();
    spinGroup.name = `WheelSpin_${suffix.toUpperCase()}`;

    let steerGroup: THREE.Group | null = null;
    if (steerable) {
      steerGroup = new THREE.Group();
      steerGroup.name = `WheelSteer_${suffix.toUpperCase()}`;
      steerGroup.position.copy(center);
      root.add(steerGroup);
      steerGroup.add(spinGroup);
    } else {
      spinGroup.position.copy(center);
      root.add(spinGroup);
    }

    attachNamed(spinGroup, names);
    const radius = (box.max.y - box.min.y) * 0.5;
    return { steerGroup, spinGroup, center, radius };
  };

  const fl = makeWheelAssembly('fl', true);
  const fr = makeWheelAssembly('fr', true);
  const rl = makeWheelAssembly('rl', false);
  const rr = makeWheelAssembly('rr', false);

  const wheelRadius = fl.radius;
  const wheelbase = Math.abs(fl.center.z - rl.center.z);
  const trackWidth = Math.abs(fr.center.x - fl.center.x);

  // Align bottom of tires cleanly to y = 0
  const lowestTireY = Math.min(
    getWorldBox([meshMap.get('tire_fl')!]).min.y,
    getWorldBox([meshMap.get('tire_fr')!]).min.y,
    getWorldBox([meshMap.get('tire_rl')!]).min.y,
    getWorldBox([meshMap.get('tire_rr')!]).min.y
  );
  if (Math.abs(lowestTireY) > 0.0005) {
    root.position.y = -lowestTireY;
  }

  // Steering wheel inside cockpit
  const steeringWheelPivot = new THREE.Group();
  steeringWheelPivot.name = 'SteeringWheelPivot';
  const swMesh = meshMap.get('steering_wheel');
  if (swMesh) {
    const swCenter = getWorldBox([swMesh]).getCenter(new THREE.Vector3());
    steeringWheelPivot.position.copy(swCenter);
  } else {
    steeringWheelPivot.position.set(-0.3, 0.685, -0.785);
  }
  chassisBody.add(steeringWheelPivot);
  attachNamed(steeringWheelPivot, ['steering_wheel', 'wheel_hub']);
  const steeringWheelAxis = new THREE.Vector3(0, 0.6018, 0.7986).normalize();

  // Turret Yaw (azimuth) centered on turret_ring
  const turretYawPivot = new THREE.Group();
  turretYawPivot.name = 'TurretYawPivot';
  const turretRing = meshMap.get('turret_ring');
  const turretCenter = turretRing
    ? getWorldBox([turretRing]).getCenter(new THREE.Vector3())
    : new THREE.Vector3(0, 1.505, 0.45);
  turretYawPivot.position.copy(turretCenter);
  chassisBody.add(turretYawPivot);

  attachNamed(turretYawPivot, [
    'turret_inner_ring',
    'turret_ring_grab_l',
    'turret_ring_grab_r',
    'turret_ring_grab_top',
    'turret_swivel_base',
    'turret_pintle_arm_0',
    'turret_pintle_arm_1',
    'turret_pintle_pin',
  ]);

  // Turret Pitch (elevation) centered on turret_pintle_pin
  const turretPitchPivot = new THREE.Group();
  turretPitchPivot.name = 'TurretPitchPivot';
  const pintlePin = meshMap.get('turret_pintle_pin');
  const pintleWorldCenter = pintlePin
    ? getWorldBox([pintlePin]).getCenter(new THREE.Vector3())
    : new THREE.Vector3(0, 1.685, 0.075);

  turretPitchPivot.position.copy(pintleWorldCenter);
  root.add(turretPitchPivot);
  turretYawPivot.attach(turretPitchPivot);

  const mgNames = allMeshes
    .map((m) => m.name)
    .filter((name) => name.startsWith('mg_'));
  attachNamed(turretPitchPivot, mgNames);

  // Attach all remaining static meshes to chassisBody
  for (const mesh of allMeshes) {
    if (!claimed.has(mesh)) {
      chassisBody.attach(mesh);
      claimed.add(mesh);
    }
  }

  // Merge static sub-parts by (material, castShadow) to slash draw calls from ~541 to ~35
  mergeDirectChildMeshes(chassisBody, 'Chassis');
  mergeDirectChildMeshes(turretYawPivot, 'TurretYaw');
  mergeDirectChildMeshes(turretPitchPivot, 'TurretPitch');

  // Lightweight projected ground headlight beams (avoids 4 dynamic SpotLights in PBR shaders)
  const beamTex = createHeadlightBeamTexture();
  const beamMat = new THREE.MeshBasicMaterial({
    map: beamTex,
    color: 0xffecc2,
    transparent: true,
    opacity: 0.34,
    blending: THREE.AdditiveBlending,
    depthWrite: false,
  });
  const beamGeo = new THREE.PlaneGeometry(2.6, 5.2);
  beamGeo.rotateX(-Math.PI / 2);

  const leftBeam = new THREE.Mesh(beamGeo, beamMat);
  leftBeam.position.set(-0.32, 0.02, -4.4);
  leftBeam.rotation.y = 0.05;
  leftBeam.renderOrder = 2;

  const rightBeam = new THREE.Mesh(beamGeo, beamMat);
  rightBeam.position.set(0.32, 0.02, -4.4);
  rightBeam.rotation.y = -0.05;
  rightBeam.renderOrder = 2;

  root.add(leftBeam, rightBeam);
  const headlightBeams = [leftBeam, rightBeam];

  materials.applyTheme('desert');

  return {
    root,
    chassisBody,
    wheelSteerFL: fl.steerGroup!,
    wheelSteerFR: fr.steerGroup!,
    wheelSpinFL: fl.spinGroup,
    wheelSpinFR: fr.spinGroup,
    wheelSpinRL: rl.spinGroup,
    wheelSpinRR: rr.spinGroup,
    steeringWheelPivot,
    steeringWheelAxis,
    turretYawPivot,
    turretPitchPivot,
    headlightBeams,
    wheelRadius,
    wheelbase,
    trackWidth,
    materials,
  };
}
