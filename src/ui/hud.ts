import { BuggyControlState } from '../buggy/buggyAnimator';
import { SceneTheme } from '../buggy/camoMaterials';

export type CameraPreset = 'hero' | 'side' | 'wheels' | 'turret' | 'front';
export type GpuMode = 'eco' | 'balanced' | 'high';

export interface HudCallbacks {
  onThemeChange: (theme: SceneTheme) => void;
  onCameraPreset: (preset: CameraPreset) => void;
  onGpuModeChange: (mode: GpuMode) => void;
  onStateMutated: () => void;
}

export class BuggyHud {
  private root: HTMLElement;
  private state: BuggyControlState;
  private callbacks: HudCallbacks;
  private gpuMode: GpuMode = 'balanced';

  private desertBtn!: HTMLButtonElement;
  private forestBtn!: HTMLButtonElement;
  private autoBtn!: HTMLButtonElement;
  private turretAutoBtn!: HTMLButtonElement;
  private lightsBtn!: HTMLButtonElement;
  private collapseBtn!: HTMLButtonElement;
  private panelEl!: HTMLElement;

  private speedSlider!: HTMLInputElement;
  private speedVal!: HTMLElement;
  private steerSlider!: HTMLInputElement;
  private steerVal!: HTMLElement;
  private yawSlider!: HTMLInputElement;
  private yawVal!: HTMLElement;
  private pitchSlider!: HTMLInputElement;
  private pitchVal!: HTMLElement;
  private sceneSubtitle!: HTMLElement;
  private gpuStatusEl!: HTMLElement;

  private steerLeftBtn!: HTMLButtonElement;
  private steerCenterBtn!: HTMLButtonElement;
  private steerRightBtn!: HTMLButtonElement;
  private gpuButtons!: NodeListOf<HTMLButtonElement>;

  constructor(container: HTMLElement, state: BuggyControlState, callbacks: HudCallbacks) {
    this.root = container;
    this.state = state;
    this.callbacks = callbacks;
    this.render();
    this.bindEvents();
    this.syncUI();
  }

  private render(): void {
    this.root.innerHTML = `
      <div class="hud-top-bar">
        <div class="brand-card">
          <div class="brand-badge">
            <span class="brand-dot"></span>
            <span>THREE.JS • CHABORZ M-3</span>
          </div>
          <div class="brand-title">Тактический багги «Чаборз»</div>
          <div class="brand-subtitle" id="scene-subtitle">Сцена 1: Пустыня • Пустынный камуфляж</div>
        </div>

        <div class="scene-switcher" role="group" aria-label="Выбор сцены">
          <button class="scene-btn active" id="btn-scene-desert" data-theme="desert">
            <span class="scene-swatch swatch-desert"></span>
            <span>1. Пустыня</span>
          </button>
          <button class="scene-btn" id="btn-scene-forest" data-theme="forest">
            <span class="scene-swatch swatch-forest"></span>
            <span>2. Лес (Хакки)</span>
          </button>
        </div>
      </div>

      <div class="control-panel" id="control-panel">
        <div class="panel-header">
          <span class="panel-title">Управление агрегатами</span>
          <div class="panel-actions">
            <button class="pill-btn active" id="btn-auto-demo">Авто-демо</button>
            <button class="pill-btn" id="btn-collapse">Свернуть</button>
          </div>
        </div>

        <div class="panel-body">
          <div class="control-group">
            <div class="control-label">
              <span>Кручение колёс (скорость)</span>
              <span class="control-val" id="val-speed">0.0 м/с</span>
            </div>
            <input type="range" id="slider-speed" min="-10" max="16" step="0.2" value="6.5" />
            <div class="quick-row">
              <button class="mini-btn" id="btn-speed-rev">◀ Назад</button>
              <button class="mini-btn" id="btn-speed-stop">Стоп</button>
              <button class="mini-btn" id="btn-speed-fwd">Вперёд ▶</button>
            </div>
          </div>

          <div class="divider"></div>

          <div class="control-group">
            <div class="control-label">
              <span>Поворот передних колёс</span>
              <span class="control-val" id="val-steer">0°</span>
            </div>
            <input type="range" id="slider-steer" min="-24" max="24" step="0.5" value="0" />
            <div class="quick-row">
              <button class="mini-btn" id="btn-steer-left">↶ Влево</button>
              <button class="mini-btn" id="btn-steer-center">Прямо</button>
              <button class="mini-btn" id="btn-steer-right">Вправо ↷</button>
            </div>
          </div>

          <div class="divider"></div>

          <div class="control-group">
            <div class="control-label">
              <span>Турель: поворот (360°)</span>
              <span class="control-val" id="val-yaw">0°</span>
            </div>
            <input type="range" id="slider-yaw" min="-180" max="180" step="1" value="0" />
          </div>

          <div class="control-group">
            <div class="control-label">
              <span>Турель: угол наклона</span>
              <span class="control-val" id="val-pitch">+6°</span>
            </div>
            <input type="range" id="slider-pitch" min="-12" max="26" step="0.5" value="6" />
          </div>

          <div class="quick-row">
            <button class="mini-btn active" id="btn-turret-auto">Авто-турель</button>
            <button class="mini-btn" id="btn-turret-reset">Центр турели</button>
            <button class="mini-btn active" id="btn-lights">Фары: ВКЛ</button>
          </div>

          <div class="divider"></div>

          <div class="gpu-row">
            <div class="control-label">
              <span>Режим GPU</span>
              <span class="gpu-status" id="gpu-status">30 FPS • DRS</span>
            </div>
            <div class="quick-row">
              <button class="mini-btn" data-gpu="eco">Эко</button>
              <button class="mini-btn active" data-gpu="balanced">Баланс</button>
              <button class="mini-btn" data-gpu="high">Макс</button>
            </div>
          </div>
        </div>
      </div>

      <div class="hud-bottom-right">
        <div class="camera-bar">
          <button class="mini-btn" data-cam="hero">Общий 3/4</button>
          <button class="mini-btn" data-cam="front">Спереди</button>
          <button class="mini-btn" data-cam="side">Сбоку</button>
          <button class="mini-btn" data-cam="wheels">Колёса</button>
          <button class="mini-btn" data-cam="turret">Турель</button>
        </div>
        <div class="hint-chip">
          <strong>ЛКМ</strong> — вращение 360° • <strong>Колесо</strong> — зум • <strong>ПКМ</strong> — сдвиг<br />
          <strong>W/S</strong> газ • <strong>A/D</strong> руль • <strong>Q/E/R/F</strong> турель • <strong>1/2</strong> сцена
        </div>
      </div>
    `;

    this.desertBtn = this.root.querySelector('#btn-scene-desert')!;
    this.forestBtn = this.root.querySelector('#btn-scene-forest')!;
    this.autoBtn = this.root.querySelector('#btn-auto-demo')!;
    this.turretAutoBtn = this.root.querySelector('#btn-turret-auto')!;
    this.lightsBtn = this.root.querySelector('#btn-lights')!;
    this.collapseBtn = this.root.querySelector('#btn-collapse')!;
    this.panelEl = this.root.querySelector('#control-panel')!;

    this.speedSlider = this.root.querySelector('#slider-speed')!;
    this.speedVal = this.root.querySelector('#val-speed')!;
    this.steerSlider = this.root.querySelector('#slider-steer')!;
    this.steerVal = this.root.querySelector('#val-steer')!;
    this.yawSlider = this.root.querySelector('#slider-yaw')!;
    this.yawVal = this.root.querySelector('#val-yaw')!;
    this.pitchSlider = this.root.querySelector('#slider-pitch')!;
    this.pitchVal = this.root.querySelector('#val-pitch')!;
    this.sceneSubtitle = this.root.querySelector('#scene-subtitle')!;
    this.gpuStatusEl = this.root.querySelector('#gpu-status')!;

    this.steerLeftBtn = this.root.querySelector('#btn-steer-left')!;
    this.steerCenterBtn = this.root.querySelector('#btn-steer-center')!;
    this.steerRightBtn = this.root.querySelector('#btn-steer-right')!;
    this.gpuButtons = this.root.querySelectorAll<HTMLButtonElement>('[data-gpu]');
  }

  private bindEvents(): void {
    this.desertBtn.addEventListener('click', () => this.setTheme('desert'));
    this.forestBtn.addEventListener('click', () => this.setTheme('forest'));

    this.autoBtn.addEventListener('click', () => {
      this.state.autoDemo = !this.state.autoDemo;
      if (this.state.autoDemo) {
        this.state.turretAutoSweep = true;
      }
      this.callbacks.onStateMutated();
      this.syncUI();
    });

    this.collapseBtn.addEventListener('click', () => {
      const collapsed = this.panelEl.classList.toggle('collapsed');
      this.collapseBtn.textContent = collapsed ? 'Панель' : 'Свернуть';
    });

    this.speedSlider.addEventListener('input', () => {
      this.state.autoDemo = false;
      this.state.speed = parseFloat(this.speedSlider.value);
      this.callbacks.onStateMutated();
      this.syncUI();
    });

    this.steerSlider.addEventListener('input', () => {
      this.state.autoDemo = false;
      this.state.steerDeg = parseFloat(this.steerSlider.value);
      this.callbacks.onStateMutated();
      this.syncUI();
    });

    this.yawSlider.addEventListener('input', () => {
      this.state.autoDemo = false;
      this.state.turretAutoSweep = false;
      this.state.turretYawDeg = parseFloat(this.yawSlider.value);
      this.callbacks.onStateMutated();
      this.syncUI();
    });

    this.pitchSlider.addEventListener('input', () => {
      this.state.autoDemo = false;
      this.state.turretAutoSweep = false;
      this.state.turretPitchDeg = parseFloat(this.pitchSlider.value);
      this.callbacks.onStateMutated();
      this.syncUI();
    });

    this.root.querySelector('#btn-speed-rev')!.addEventListener('click', () => {
      this.state.autoDemo = false;
      this.state.speed = -5.5;
      this.callbacks.onStateMutated();
      this.syncUI();
    });

    this.root.querySelector('#btn-speed-stop')!.addEventListener('click', () => {
      this.state.autoDemo = false;
      this.state.speed = 0;
      this.callbacks.onStateMutated();
      this.syncUI();
    });

    this.root.querySelector('#btn-speed-fwd')!.addEventListener('click', () => {
      this.state.autoDemo = false;
      this.state.speed = 8.0;
      this.callbacks.onStateMutated();
      this.syncUI();
    });

    this.steerLeftBtn.addEventListener('click', () => {
      this.state.autoDemo = false;
      this.state.steerDeg = 22;
      this.callbacks.onStateMutated();
      this.syncUI();
    });

    this.steerCenterBtn.addEventListener('click', () => {
      this.state.autoDemo = false;
      this.state.steerDeg = 0;
      this.callbacks.onStateMutated();
      this.syncUI();
    });

    this.steerRightBtn.addEventListener('click', () => {
      this.state.autoDemo = false;
      this.state.steerDeg = -22;
      this.callbacks.onStateMutated();
      this.syncUI();
    });

    this.turretAutoBtn.addEventListener('click', () => {
      this.state.autoDemo = false;
      this.state.turretAutoSweep = !this.state.turretAutoSweep;
      this.callbacks.onStateMutated();
      this.syncUI();
    });

    this.root.querySelector('#btn-turret-reset')!.addEventListener('click', () => {
      this.state.autoDemo = false;
      this.state.turretAutoSweep = false;
      this.state.turretYawDeg = 0;
      this.state.turretPitchDeg = 4;
      this.callbacks.onStateMutated();
      this.syncUI();
    });

    this.lightsBtn.addEventListener('click', () => {
      this.state.headlights = !this.state.headlights;
      this.callbacks.onStateMutated();
      this.syncUI();
    });

    this.gpuButtons.forEach((btn) => {
      btn.addEventListener('click', () => {
        const mode = btn.dataset.gpu as GpuMode;
        this.setGpuMode(mode);
      });
    });

    this.root.querySelectorAll<HTMLButtonElement>('[data-cam]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const preset = btn.dataset.cam as CameraPreset;
        this.callbacks.onCameraPreset(preset);
      });
    });
  }

  public setGpuMode(mode: GpuMode): void {
    this.gpuMode = mode;
    this.gpuButtons.forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.gpu === mode);
    });
    this.callbacks.onGpuModeChange(mode);
  }

  public setGpuStatus(text: string): void {
    if (this.gpuStatusEl.textContent !== text) {
      this.gpuStatusEl.textContent = text;
    }
  }

  public getGpuMode(): GpuMode {
    return this.gpuMode;
  }

  public setTheme(theme: SceneTheme): void {
    this.desertBtn.classList.toggle('active', theme === 'desert');
    this.forestBtn.classList.toggle('active', theme === 'forest');
    document.body.classList.toggle('theme-forest', theme === 'forest');
    this.sceneSubtitle.textContent =
      theme === 'desert'
        ? 'Сцена 1: Пустыня • Пустынный камуфляж'
        : 'Сцена 2: Лес • Лесной камуфляж (хакки)';
    this.callbacks.onThemeChange(theme);
  }

  public syncUI(): void {
    this.autoBtn.classList.toggle('active', this.state.autoDemo);
    this.turretAutoBtn.classList.toggle('active', this.state.autoDemo || this.state.turretAutoSweep);
    this.lightsBtn.classList.toggle('active', this.state.headlights);
    this.lightsBtn.textContent = this.state.headlights ? 'Фары: ВКЛ' : 'Фары: ВЫКЛ';

    this.speedSlider.value = this.state.speed.toFixed(1);
    this.speedVal.textContent = `${this.state.speed.toFixed(1)} м/с`;

    this.steerSlider.value = this.state.steerDeg.toFixed(1);
    const sDeg = Math.round(this.state.steerDeg);
    if (Math.abs(sDeg) < 1) {
      this.steerVal.textContent = '0° (прямо)';
    } else {
      this.steerVal.textContent = sDeg > 0 ? `+${sDeg}° (влево)` : `${sDeg}° (вправо)`;
    }

    this.steerLeftBtn.classList.toggle('active', sDeg > 8);
    this.steerCenterBtn.classList.toggle('active', Math.abs(sDeg) <= 2);
    this.steerRightBtn.classList.toggle('active', sDeg < -8);

    this.yawSlider.value = this.state.turretYawDeg.toFixed(0);
    this.yawVal.textContent = `${Math.round(this.state.turretYawDeg)}°`;

    this.pitchSlider.value = this.state.turretPitchDeg.toFixed(1);
    const pDeg = this.state.turretPitchDeg;
    this.pitchVal.textContent = `${pDeg >= 0 ? '+' : ''}${pDeg.toFixed(1)}°`;
  }
}
