import * as THREE from 'three';
import {
  createDesertGroundTextures,
  createParticleTexture,
  createSkyDome,
} from './groundTextures';

export interface EnvironmentScene {
  group: THREE.Group;
  fog: THREE.FogExp2;
  skyDome: THREE.Mesh;
  update(dt: number, wheelSpeed: number): void;
}

function seededRand(seed: number): () => number {
  let s = seed >>> 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 4294967296;
  };
}

function desertHeight(x: number, z: number): number {
  const r = Math.hypot(x, z);
  const padMask = THREE.MathUtils.smoothstep(r, 4.8, 13.0);
  const farMask = THREE.MathUtils.smoothstep(r, 14.0, 55.0);

  // Rolling wind-swept sand dunes around the showcase pad
  const dune1 = Math.sin(x * 0.085 + z * 0.045) * 1.45;
  const dune2 = Math.cos(z * 0.07 - x * 0.03) * 1.15;
  const ridge = Math.abs(Math.sin(x * 0.045 - z * 0.055)) * 1.8;
  const distantMesa =
    farMask *
    (Math.max(0, Math.sin(x * 0.032 + 0.7) * Math.cos(z * 0.028 - 0.4)) * 7.5);

  return padMask * (dune1 + dune2 + ridge * 0.6) + distantMesa;
}

export function createDesertScene(): EnvironmentScene {
  const group = new THREE.Group();
  group.name = 'DesertEnvironment';

  const sunDir = new THREE.Vector3(18, 15, -10).normalize();
  const skyDome = createSkyDome({
    topColor: 0x3f7ec2,
    midColor: 0x99b8cf,
    horizonColor: 0xe6c79c,
    groundColor: 0xb78f5c,
    sunDir,
    sunColor: 0xffe4aa,
  });
  group.add(skyDome);

  const fog = new THREE.FogExp2(0xe2c294, 0.0095);

  // Lighting
  const hemi = new THREE.HemisphereLight(0xffe9c7, 0x9e774a, 0.95);
  group.add(hemi);

  const sun = new THREE.DirectionalLight(0xfff1d4, 3.1);
  sun.position.copy(sunDir).multiplyScalar(32);
  sun.castShadow = true;
  sun.shadow.mapSize.set(1024, 1024);
  sun.shadow.camera.near = 2;
  sun.shadow.camera.far = 65;
  sun.shadow.camera.left = -4.5;
  sun.shadow.camera.right = 4.5;
  sun.shadow.camera.top = 4.5;
  sun.shadow.camera.bottom = -4.5;
  sun.shadow.bias = -0.0004;
  group.add(sun);

  const rimFill = new THREE.DirectionalLight(0x9fc2e8, 0.55);
  rimFill.position.set(-14, 8, 16);
  group.add(rimFill);

  // Terrain mesh (80x80 smooth grid + MeshLambertMaterial to save iGPU fill-rate)
  const { map } = createDesertGroundTextures();
  const terrainGeo = new THREE.PlaneGeometry(180, 180, 80, 80);
  terrainGeo.rotateX(-Math.PI / 2);
  const pos = terrainGeo.attributes.position;
  for (let i = 0; i < pos.count; i++) {
    const x = pos.getX(i);
    const z = pos.getZ(i);
    pos.setY(i, desertHeight(x, z));
  }
  terrainGeo.computeVertexNormals();

  const terrainMat = new THREE.MeshLambertMaterial({
    map,
    color: 0xe8d0a7,
  });

  const terrain = new THREE.Mesh(terrainGeo, terrainMat);
  terrain.receiveShadow = true;
  terrain.name = 'DesertTerrain';
  group.add(terrain);

  // Weathered desert sandstone boulders
  const rand = seededRand(1031);
  const rockGeo = new THREE.IcosahedronGeometry(1, 2);
  const rPos = rockGeo.attributes.position;
  for (let i = 0; i < rPos.count; i++) {
    const vx = rPos.getX(i);
    const vy = rPos.getY(i);
    const vz = rPos.getZ(i);
    const n =
      0.84 +
      0.2 * Math.sin(vx * 2.8 + vy * 3.1 + vz * 2.4) +
      0.08 * Math.cos(vx * 6.2 - vz * 5.5);
    rPos.setXYZ(i, vx * n, vy * n * 0.58, vz * n);
  }
  rockGeo.computeVertexNormals();

  const rockMat = new THREE.MeshLambertMaterial({
    color: 0xb08354,
    flatShading: true,
  });

  const rockCount = 42;
  const rocks = new THREE.InstancedMesh(rockGeo, rockMat, rockCount);
  rocks.castShadow = false;
  rocks.receiveShadow = true;
  const dummy = new THREE.Object3D();

  for (let i = 0; i < rockCount; i++) {
    const angle = rand() * Math.PI * 2;
    const dist = 8.5 + rand() * 34;
    const x = Math.cos(angle) * dist;
    const z = Math.sin(angle) * dist;
    const y = desertHeight(x, z);
    const s = 0.25 + rand() * 0.55;
    dummy.position.set(x, y + s * 0.04, z);
    dummy.rotation.set(rand() * 0.3, rand() * Math.PI * 2, rand() * 0.3);
    dummy.scale.set(s * (1.0 + rand() * 0.5), s * (0.45 + rand() * 0.35), s * (0.95 + rand() * 0.5));
    dummy.updateMatrix();
    rocks.setMatrixAt(i, dummy.matrix);
  }
  rocks.instanceMatrix.needsUpdate = true;
  group.add(rocks);

  // Dry desert scrub bushes
  const bushGeo = new THREE.IcosahedronGeometry(0.36, 1);
  const bushMat = new THREE.MeshLambertMaterial({
    color: 0x8e7c52,
    flatShading: true,
  });
  const bushCount = 56;
  const bushes = new THREE.InstancedMesh(bushGeo, bushMat, bushCount);
  bushes.castShadow = false;
  bushes.receiveShadow = true;

  for (let i = 0; i < bushCount; i++) {
    const angle = rand() * Math.PI * 2;
    const dist = 6.8 + rand() * 30;
    const x = Math.cos(angle) * dist;
    const z = Math.sin(angle) * dist;
    const y = desertHeight(x, z);
    const s = 0.45 + rand() * 0.65;
    dummy.position.set(x, y + s * 0.14, z);
    dummy.rotation.set(0, rand() * Math.PI * 2, 0);
    dummy.scale.set(s * 1.25, s * 0.62, s * 1.15);
    dummy.updateMatrix();
    bushes.setMatrixAt(i, dummy.matrix);
  }
  bushes.instanceMatrix.needsUpdate = true;
  group.add(bushes);

  // Ambient wind-blown desert dust motes + tire sand spray
  const dustTex = createParticleTexture();
  const moteCount = 75;
  const motePos = new Float32Array(moteCount * 3);
  const moteBase = new Float32Array(moteCount * 3);
  for (let i = 0; i < moteCount; i++) {
    const x = (rand() - 0.5) * 24;
    const y = 0.15 + rand() * 4.5;
    const z = (rand() - 0.5) * 24;
    motePos[i * 3] = moteBase[i * 3] = x;
    motePos[i * 3 + 1] = moteBase[i * 3 + 1] = y;
    motePos[i * 3 + 2] = moteBase[i * 3 + 2] = z;
  }
  const moteGeo = new THREE.BufferGeometry();
  moteGeo.setAttribute('position', new THREE.BufferAttribute(motePos, 3));
  const moteMat = new THREE.PointsMaterial({
    map: dustTex,
    color: 0xf2d9af,
    size: 0.16,
    transparent: true,
    opacity: 0.45,
    depthWrite: false,
  });
  const motes = new THREE.Points(moteGeo, moteMat);
  group.add(motes);

  // Wheel dust kickup puffs
  const wheelDustCount = 48;
  const wdPos = new Float32Array(wheelDustCount * 3);
  const wdLife = new Float32Array(wheelDustCount);
  const wdVel = new Float32Array(wheelDustCount * 3);
  const wheelCenters = [
    [-0.76, 0.12, -1.298],
    [0.76, 0.12, -1.298],
    [-0.76, 0.12, 1.298],
    [0.76, 0.12, 1.298],
  ];
  for (let i = 0; i < wheelDustCount; i++) {
    wdLife[i] = rand();
    const wc = wheelCenters[i % 4];
    wdPos[i * 3] = wc[0];
    wdPos[i * 3 + 1] = wc[1];
    wdPos[i * 3 + 2] = wc[2];
    wdVel[i * 3] = (rand() - 0.5) * 0.45;
    wdVel[i * 3 + 1] = 0.25 + rand() * 0.55;
    wdVel[i * 3 + 2] = 1.4 + rand() * 1.4;
  }
  const wdGeo = new THREE.BufferGeometry();
  wdGeo.setAttribute('position', new THREE.BufferAttribute(wdPos, 3));
  const wdMat = new THREE.PointsMaterial({
    map: dustTex,
    color: 0xe3c898,
    size: 0.46,
    transparent: true,
    opacity: 0.28,
    depthWrite: false,
  });
  const wheelDust = new THREE.Points(wdGeo, wdMat);
  group.add(wheelDust);

  let elapsed = 0;

  return {
    group,
    fog,
    skyDome,
    update(dt: number, wheelSpeed: number) {
      elapsed += dt;
      const pAttr = moteGeo.attributes.position as THREE.BufferAttribute;
      for (let i = 0; i < moteCount; i++) {
        let x = pAttr.getX(i) + dt * (0.4 + Math.abs(wheelSpeed) * 0.16);
        const y = moteBase[i * 3 + 1] + Math.sin(elapsed * 0.9 + i) * 0.15;
        const z = pAttr.getZ(i) + dt * (0.35 + wheelSpeed * 0.25);
        if (x > 12) x = -12;
        let wz = z;
        if (wz > 12) wz = -12;
        if (wz < -12) wz = 12;
        pAttr.setXYZ(i, x, y, wz);
      }
      pAttr.needsUpdate = true;

      const absSpd = Math.abs(wheelSpeed);
      wdMat.opacity = THREE.MathUtils.clamp(absSpd / 10, 0, 1) * 0.3;
      const wdAttr = wdGeo.attributes.position as THREE.BufferAttribute;
      const dirSign = wheelSpeed >= 0 ? 1 : -1;

      for (let i = 0; i < wheelDustCount; i++) {
        wdLife[i] += dt * (0.8 + absSpd * 0.18);
        if (wdLife[i] >= 1) {
          wdLife[i] -= 1;
          const wc = wheelCenters[i % 4];
          wdAttr.setXYZ(
            i,
            wc[0] + (rand() - 0.5) * 0.18,
            wc[1] + rand() * 0.08,
            wc[2] + dirSign * 0.22
          );
        } else if (absSpd > 0.25) {
          wdAttr.setXYZ(
            i,
            wdAttr.getX(i) + wdVel[i * 3] * dt,
            wdAttr.getY(i) + wdVel[i * 3 + 1] * dt,
            wdAttr.getZ(i) + dirSign * wdVel[i * 3 + 2] * (0.3 + absSpd * 0.22) * dt
          );
        }
      }
      wdAttr.needsUpdate = true;
    },
  };
}
