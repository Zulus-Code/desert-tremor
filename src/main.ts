import * as THREE from 'three';
import { OrbitControls } from 'three/examples/jsm/controls/OrbitControls.js';
import './style.css';
import { loadAndRigBuggy, BuggyRig } from './buggy/rigBuggy';
import { BuggyAnimator } from './buggy/buggyAnimator';
import { SceneTheme } from './buggy/camoMaterials';
import { createDesertScene, EnvironmentScene } from './scenes/desertScene';
import { createForestScene } from './scenes/forestScene';
import { BuggyHud, CameraPreset, GpuMode } from './ui/hud';

interface CameraGoal {
  position: THREE.Vector3;
  target: THREE.Vector3;
}

interface GpuProfile {
  maxDpr: number;
  dragDpr: number;
  demoFps: number;
  interactiveFps: number;
  shadowInterval: number;
  label: string;
}

const GPU_PROFILES: Record<GpuMode, GpuProfile> = {
  eco: {
    maxDpr: 1.0,
    dragDpr: 1.0,
    demoFps: 24,
    interactiveFps: 45,
    shadowInterval: 2,
    label: '24 FPS • DPR 1.0',
  },
  balanced: {
    maxDpr: 1.25,
    dragDpr: 1.0,
    demoFps: 30,
    interactiveFps: 60,
    shadowInterval: 2,
    label: '30 FPS • DRS',
  },
  high: {
    maxDpr: 2.0,
    dragDpr: 2.0,
    demoFps: 0,
    interactiveFps: 0,
    shadowInterval: 1,
    label: '60+ FPS • HiDPI',
  },
};

const CAMERA_PRESETS: Record<CameraPreset, { pos: [number, number, number]; target: [number, number, number] }> = {
  hero: { pos: [3.75, 2.25, -4.35], target: [0, 0.88, -0.05] },
  front: { pos: [0.15, 1.35, -4.6], target: [0, 0.85, 0] },
  side: { pos: [-4.9, 1.45, -0.15], target: [0, 0.85, -0.1] },
  wheels: { pos: [-2.15, 0.72, -2.55], target: [-0.55, 0.45, -1.25] },
  turret: { pos: [1.85, 2.45, 1.65], target: [0, 1.65, 0.1] },
};

async function init(): Promise<void> {
  const canvas = document.getElementById('scene-canvas') as HTMLCanvasElement;
  const loadingOverlay = document.getElementById('loading-overlay') as HTMLElement;
  const loadingStatus = document.getElementById('loading-status') as HTMLElement;
  const hudContainer = document.getElementById('hud') as HTMLElement;

  let currentGpuMode: GpuMode = 'balanced';
  let currentDpr = Math.min(window.devicePixelRatio || 1, GPU_PROFILES[currentGpuMode].maxDpr);

  const renderer = new THREE.WebGLRenderer({
    canvas,
    antialias: true,
    powerPreference: 'high-performance',
  });
  renderer.setPixelRatio(currentDpr);
  renderer.setSize(window.innerWidth, window.innerHeight);
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = THREE.PCFShadowMap;
  renderer.shadowMap.autoUpdate = false;
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1.05;

  const scene = new THREE.Scene();

  const camera = new THREE.PerspectiveCamera(45, window.innerWidth / window.innerHeight, 0.1, 350);
  camera.position.set(...CAMERA_PRESETS.hero.pos);

  const controls = new OrbitControls(camera, canvas);
  controls.target.set(...CAMERA_PRESETS.hero.target);
  controls.enableDamping = true;
  controls.dampingFactor = 0.12;
  controls.enableRotate = true;
  controls.enableZoom = true;
  controls.minDistance = 2.0;
  controls.maxDistance = 15.5;
  controls.minPolarAngle = 0.08;
  controls.maxPolarAngle = Math.PI * 0.485;
  controls.update();

  let cameraGoal: CameraGoal | null = null;
  let cameraActiveFrames = 4;
  let interactionBoostUntil = performance.now() + 800;
  let isPointerDragging = false;
  let forceRender = true;
  let forceShadowUpdate = true;
  let shadowFrameCounter = 0;

  const markInteractive = (durationMs = 900) => {
    const now = performance.now();
    interactionBoostUntil = Math.max(interactionBoostUntil, now + durationMs);
    forceRender = true;
  };

  controls.addEventListener('start', () => {
    cameraGoal = null;
    isPointerDragging = true;
    cameraActiveFrames = 6;
    markInteractive(900);
  });
  controls.addEventListener('end', () => {
    isPointerDragging = false;
    cameraActiveFrames = 8;
  });
  controls.addEventListener('change', () => {
    cameraActiveFrames = Math.max(cameraActiveFrames, 2);
  });
  canvas.addEventListener(
    'wheel',
    () => {
      cameraActiveFrames = 8;
      markInteractive(700);
    },
    { passive: true }
  );

  // Build both desert & forest environments
  loadingStatus.textContent = 'Создание окружения пустыни и леса...';
  const environments: Record<SceneTheme, EnvironmentScene> = {
    desert: createDesertScene(),
    forest: createForestScene(),
  };

  // Pre-bake PMREM reflections from each scene's sky dome for realistic PBR metal & glass
  const pmrem = new THREE.PMREMGenerator(renderer);
  const buildEnvMap = (skyMesh: THREE.Mesh): THREE.Texture => {
    const skyOnly = new THREE.Scene();
    const clonedSky = skyMesh.clone();
    skyOnly.add(clonedSky);
    const rt = pmrem.fromScene(skyOnly, 0.04);
    return rt.texture;
  };
  const envMaps: Record<SceneTheme, THREE.Texture> = {
    desert: buildEnvMap(environments.desert.skyDome),
    forest: buildEnvMap(environments.forest.skyDome),
  };
  pmrem.dispose();

  // Load & rig the Chaborz buggy exported from Blender
  loadingStatus.textContent = 'Загрузка 3D-модели Chaborz из Blender...';
  const rig: BuggyRig = await loadAndRigBuggy('/models/chaborz.glb', (pct) => {
    loadingStatus.textContent = `Загрузка 3D-модели Chaborz: ${pct}%`;
  });
  scene.add(rig.root);

  const animator = new BuggyAnimator(rig);
  let activeTheme: SceneTheme = 'desert';

  const applySceneTheme = (theme: SceneTheme) => {
    activeTheme = theme;
    scene.remove(environments.desert.group);
    scene.remove(environments.forest.group);

    const env = environments[theme];
    scene.add(env.group);
    scene.fog = env.fog;
    scene.environment = envMaps[theme];
    scene.environmentIntensity = theme === 'desert' ? 0.78 : 0.85;

    rig.materials.applyTheme(theme);
    renderer.toneMappingExposure = theme === 'desert' ? 1.04 : 1.12;
    forceShadowUpdate = true;
    markInteractive(600);
  };

  applySceneTheme('desert');

  const syncHeadlights = () => {
    const on = animator.state.headlights;
    rig.materials.setHeadlights(on);
    for (const beam of rig.headlightBeams) {
      beam.visible = on;
    }
    forceRender = true;
  };
  syncHeadlights();

  const applyPixelRatio = (targetDpr: number) => {
    const clamped = Math.min(window.devicePixelRatio || 1, targetDpr);
    if (Math.abs(clamped - currentDpr) > 0.02) {
      currentDpr = clamped;
      renderer.setPixelRatio(currentDpr);
      renderer.setSize(window.innerWidth, window.innerHeight, false);
      forceRender = true;
    }
  };

  const hud = new BuggyHud(hudContainer, animator.state, {
    onThemeChange: (theme) => applySceneTheme(theme),
    onCameraPreset: (preset) => {
      const p = CAMERA_PRESETS[preset];
      cameraGoal = {
        position: new THREE.Vector3(...p.pos),
        target: new THREE.Vector3(...p.target),
      };
      markInteractive(1200);
    },
    onGpuModeChange: (mode) => {
      currentGpuMode = mode;
      applyPixelRatio(GPU_PROFILES[mode].maxDpr);
      forceShadowUpdate = true;
      markInteractive(800);
    },
    onStateMutated: () => {
      syncHeadlights();
      markInteractive(700);
    },
  });

  // Keyboard shortcuts for direct driving & turret control
  const pressedKeys = new Set<string>();
  window.addEventListener('keydown', (e) => {
    const code = e.code;
    pressedKeys.add(code);
    markInteractive(800);

    if (code === 'Digit1') hud.setTheme('desert');
    if (code === 'Digit2') hud.setTheme('forest');
    if (code === 'Space') {
      e.preventDefault();
      animator.state.autoDemo = !animator.state.autoDemo;
      if (animator.state.autoDemo) animator.state.turretAutoSweep = true;
      hud.syncUI();
      forceRender = true;
    }
  });
  window.addEventListener('keyup', (e) => {
    pressedKeys.delete(e.code);
  });

  const handleKeyboardControls = (dt: number) => {
    const fwd = pressedKeys.has('KeyW') || pressedKeys.has('ArrowUp');
    const back = pressedKeys.has('KeyS') || pressedKeys.has('ArrowDown');
    const left = pressedKeys.has('KeyA') || pressedKeys.has('ArrowLeft');
    const right = pressedKeys.has('KeyD') || pressedKeys.has('ArrowRight');
    const tLeft = pressedKeys.has('KeyQ');
    const tRight = pressedKeys.has('KeyE');
    const tUp = pressedKeys.has('KeyR');
    const tDown = pressedKeys.has('KeyF');

    if (fwd || back || left || right || tLeft || tRight || tUp || tDown) {
      animator.state.autoDemo = false;
      markInteractive(600);
    }

    if (fwd) animator.state.speed = THREE.MathUtils.clamp(animator.state.speed + dt * 10, -10, 16);
    if (back) animator.state.speed = THREE.MathUtils.clamp(animator.state.speed - dt * 10, -10, 16);

    if (left) animator.state.steerDeg = THREE.MathUtils.clamp(animator.state.steerDeg + dt * 42, -24, 24);
    if (right) animator.state.steerDeg = THREE.MathUtils.clamp(animator.state.steerDeg - dt * 42, -24, 24);

    if (tLeft || tRight || tUp || tDown) {
      animator.state.turretAutoSweep = false;
    }
    if (tLeft) {
      let y = animator.state.turretYawDeg + dt * 65;
      if (y > 180) y -= 360;
      animator.state.turretYawDeg = y;
    }
    if (tRight) {
      let y = animator.state.turretYawDeg - dt * 65;
      if (y < -180) y += 360;
      animator.state.turretYawDeg = y;
    }
    if (tUp) animator.state.turretPitchDeg = THREE.MathUtils.clamp(animator.state.turretPitchDeg + dt * 25, -12, 26);
    if (tDown) animator.state.turretPitchDeg = THREE.MathUtils.clamp(animator.state.turretPitchDeg - dt * 25, -12, 26);
  };

  window.addEventListener('resize', () => {
    camera.aspect = window.innerWidth / window.innerHeight;
    camera.updateProjectionMatrix();
    const profile = GPU_PROFILES[currentGpuMode];
    currentDpr = Math.min(window.devicePixelRatio || 1, profile.maxDpr);
    renderer.setPixelRatio(currentDpr);
    renderer.setSize(window.innerWidth, window.innerHeight);
    forceRender = true;
  });

  // Hide loading screen
  loadingOverlay.classList.add('hidden');

  let prevSimTime = performance.now();
  let lastRenderTime = 0;
  let uiSyncTimer = 0;
  let rafId = 0;
  let isIdle = false;

  const tick = (now: number) => {
    if (document.hidden) {
      rafId = 0;
      return;
    }
    rafId = requestAnimationFrame(tick);

    const profile = GPU_PROFILES[currentGpuMode];
    const isInteracting = now < interactionBoostUntil || cameraGoal !== null || pressedKeys.size > 0;
    const targetFps = isInteracting ? profile.interactiveFps : profile.demoFps;

    if (targetFps > 0 && lastRenderTime > 0) {
      const minInterval = 1000 / targetFps;
      if (now - lastRenderTime < minInterval - 1.5 && !forceRender) {
        return;
      }
    }

    const rawDt = Math.max(0.001, (now - prevSimTime) / 1000);
    const dt = Math.min(rawDt, 0.08);
    prevSimTime = now;

    // Dynamic Resolution Scaling during active camera drag
    const desiredDpr = isPointerDragging ? profile.dragDpr : profile.maxDpr;
    applyPixelRatio(desiredDpr);

    handleKeyboardControls(dt);
    const motion = animator.update(dt);

    if (cameraGoal) {
      const camDt = Math.min(rawDt, 0.16);
      const k = 1 - Math.exp(-7.5 * camDt);
      controls.target.lerp(cameraGoal.target, k);

      const curOffset = camera.position.clone().sub(controls.target);
      const goalOffset = cameraGoal.position.clone().sub(cameraGoal.target);
      const curSph = new THREE.Spherical().setFromVector3(curOffset);
      const goalSph = new THREE.Spherical().setFromVector3(goalOffset);

      let dTheta = goalSph.theta - curSph.theta;
      while (dTheta > Math.PI) dTheta -= Math.PI * 2;
      while (dTheta < -Math.PI) dTheta += Math.PI * 2;

      curSph.theta += dTheta * k;
      curSph.phi = THREE.MathUtils.lerp(curSph.phi, goalSph.phi, k);
      curSph.radius = THREE.MathUtils.lerp(curSph.radius, goalSph.radius, k);

      camera.position.copy(controls.target).add(new THREE.Vector3().setFromSpherical(curSph));

      if (
        camera.position.distanceTo(cameraGoal.position) < 0.03 &&
        controls.target.distanceTo(cameraGoal.target) < 0.03
      ) {
        cameraGoal = null;
      }
      cameraActiveFrames = Math.max(cameraActiveFrames, 2);
    }

    controls.update();

    const needsRender =
      forceRender ||
      motion.isAnimating ||
      cameraActiveFrames > 0 ||
      cameraGoal !== null ||
      pressedKeys.size > 0;

    if (!needsRender) {
      if (!isIdle) {
        isIdle = true;
        hud.setGpuStatus('Пауза (0% GPU)');
      }
      return;
    }

    isIdle = false;
    forceRender = false;
    if (cameraActiveFrames > 0) {
      cameraActiveFrames--;
    }

    if (motion.isAnimating) {
      environments[activeTheme].update(dt, motion.speed);
    }

    // Conditional Shadow Map Update: skip shadow pass during static camera orbit
    if (forceShadowUpdate) {
      renderer.shadowMap.needsUpdate = true;
      forceShadowUpdate = false;
      shadowFrameCounter = 0;
    } else if (motion.jointsMoved) {
      shadowFrameCounter++;
      if (shadowFrameCounter >= profile.shadowInterval) {
        renderer.shadowMap.needsUpdate = true;
        shadowFrameCounter = 0;
      }
    }

    renderer.render(scene, camera);
    lastRenderTime = now;

    hud.setGpuStatus(
      isInteracting && profile.interactiveFps > 0
        ? `${profile.interactiveFps} FPS • DPR ${currentDpr.toFixed(2)}`
        : profile.label
    );

    uiSyncTimer += dt;
    if (uiSyncTimer > 0.06) {
      uiSyncTimer = 0;
      if (animator.state.autoDemo || animator.state.turretAutoSweep || pressedKeys.size > 0) {
        hud.syncUI();
      }
    }
  };

  document.addEventListener('visibilitychange', () => {
    if (!document.hidden && !rafId) {
      prevSimTime = performance.now();
      forceRender = true;
      rafId = requestAnimationFrame(tick);
    }
  });

  rafId = requestAnimationFrame(tick);
}

init().catch((err) => {
  const statusEl = document.getElementById('loading-status');
  if (statusEl) {
    statusEl.textContent = `Ошибка загрузки: ${err instanceof Error ? err.message : String(err)}`;
  }
  console.error(err);
});
