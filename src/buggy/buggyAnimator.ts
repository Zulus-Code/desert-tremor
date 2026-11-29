import * as THREE from 'three';
import { BuggyRig } from './rigBuggy';

export interface BuggyControlState {
  autoDemo: boolean;
  speed: number; // m/s (-12 .. 18)
  steerDeg: number; // -24 .. +24 (+ = left, - = right)
  turretYawDeg: number; // -180 .. +180 (continuous in autoDemo)
  turretPitchDeg: number; // -12 .. +26
  turretAutoSweep: boolean;
  headlights: boolean;
}

export class BuggyAnimator {
  private rig: BuggyRig;
  private wheelSpinAngle = 0;
  private currentSpeed = 0;
  private currentSteerRad = 0;
  private currentTurretYawRad = 0;
  private currentTurretPitchRad = 0.08;
  private demoTime = 0;

  public state: BuggyControlState = {
    autoDemo: true,
    speed: 6.5,
    steerDeg: 0,
    turretYawDeg: 0,
    turretPitchDeg: 6,
    turretAutoSweep: true,
    headlights: true,
  };

  constructor(rig: BuggyRig) {
    this.rig = rig;
  }

  update(dt: number): {
    speed: number;
    steerDeg: number;
    turretYawDeg: number;
    turretPitchDeg: number;
    isAnimating: boolean;
    jointsMoved: boolean;
  } {
    const clampedDt = Math.min(dt, 0.1);
    this.demoTime += clampedDt;

    const prevSteer = this.currentSteerRad;
    const prevYaw = this.currentTurretYawRad;
    const prevPitch = this.currentTurretPitchRad;
    const prevHeave = this.rig.chassisBody.position.y;

    let targetSpeed = this.state.speed;
    let targetSteerRad = THREE.MathUtils.degToRad(this.state.steerDeg);
    let targetYawRad = THREE.MathUtils.degToRad(this.state.turretYawDeg);
    let targetPitchRad = THREE.MathUtils.degToRad(this.state.turretPitchDeg);

    if (this.state.autoDemo) {
      // Smooth showcase sequence: rolling wheels + sweeping left/right steering + 360 turret patrol
      const t = this.demoTime;
      targetSpeed = 6.2 + Math.sin(t * 0.55) * 2.2;
      targetSteerRad = THREE.MathUtils.degToRad(22 * Math.sin(t * 0.85));
      targetYawRad = t * 0.58; // Continuous 360-degree turret rotation
      targetPitchRad = THREE.MathUtils.degToRad(7 + Math.sin(t * 1.15) * 12);

      this.state.speed = targetSpeed;
      this.state.steerDeg = THREE.MathUtils.radToDeg(targetSteerRad);
      this.state.turretYawDeg = ((THREE.MathUtils.radToDeg(targetYawRad) + 180) % 360) - 180;
      this.state.turretPitchDeg = THREE.MathUtils.radToDeg(targetPitchRad);
    } else if (this.state.turretAutoSweep) {
      targetYawRad = this.currentTurretYawRad + clampedDt * 0.52;
      targetPitchRad = THREE.MathUtils.degToRad(7 + Math.sin(this.demoTime * 1.1) * 11);
      this.state.turretYawDeg = ((THREE.MathUtils.radToDeg(targetYawRad) + 180) % 360) - 180;
      this.state.turretPitchDeg = THREE.MathUtils.radToDeg(targetPitchRad);
    }

    const lerpRate = 1 - Math.exp(-8.5 * clampedDt);
    this.currentSpeed = THREE.MathUtils.lerp(this.currentSpeed, targetSpeed, lerpRate);
    if (!this.state.autoDemo && Math.abs(targetSpeed - this.currentSpeed) < 0.03) {
      this.currentSpeed = targetSpeed;
    }

    this.currentSteerRad = THREE.MathUtils.lerp(this.currentSteerRad, targetSteerRad, lerpRate);
    if (!this.state.autoDemo && Math.abs(targetSteerRad - this.currentSteerRad) < 0.001) {
      this.currentSteerRad = targetSteerRad;
    }

    if (this.state.autoDemo || this.state.turretAutoSweep) {
      this.currentTurretYawRad = targetYawRad;
      this.currentTurretPitchRad = THREE.MathUtils.lerp(this.currentTurretPitchRad, targetPitchRad, lerpRate);
    } else {
      // Shortest-angle interpolation for manual yaw slider
      let diff = targetYawRad - this.currentTurretYawRad;
      while (diff > Math.PI) diff -= Math.PI * 2;
      while (diff < -Math.PI) diff += Math.PI * 2;
      this.currentTurretYawRad =
        Math.abs(diff) < 0.001 ? targetYawRad : this.currentTurretYawRad + diff * lerpRate;

      this.currentTurretPitchRad = THREE.MathUtils.lerp(this.currentTurretPitchRad, targetPitchRad, lerpRate);
      if (Math.abs(targetPitchRad - this.currentTurretPitchRad) < 0.001) {
        this.currentTurretPitchRad = targetPitchRad;
      }
    }

    // 1. Wheel spin around X axis (negative X rotation rolls forward toward -Z)
    const angularVel = this.currentSpeed / this.rig.wheelRadius;
    this.wheelSpinAngle = (this.wheelSpinAngle + angularVel * clampedDt) % (Math.PI * 200);

    this.rig.wheelSpinFL.rotation.x = -this.wheelSpinAngle;
    this.rig.wheelSpinFR.rotation.x = -this.wheelSpinAngle;
    this.rig.wheelSpinRL.rotation.x = -this.wheelSpinAngle;
    this.rig.wheelSpinRR.rotation.x = -this.wheelSpinAngle;

    // 2. Front wheel Ackermann steering around Y axis (+Y = turn left toward -X)
    const { leftAngle, rightAngle } = this.computeAckermannAngles(this.currentSteerRad);
    this.rig.wheelSteerFL.rotation.y = leftAngle;
    this.rig.wheelSteerFR.rotation.y = rightAngle;

    // 3. Synchronized cockpit steering wheel rotation
    this.rig.steeringWheelPivot.setRotationFromAxisAngle(
      this.rig.steeringWheelAxis,
      this.currentSteerRad * 2.4
    );

    // 4. Turret azimuth (360 deg around Y) & elevation (pitch around X)
    this.rig.turretYawPivot.rotation.y = this.currentTurretYawRad;
    this.rig.turretPitchPivot.rotation.x = THREE.MathUtils.clamp(
      this.currentTurretPitchRad,
      THREE.MathUtils.degToRad(-12),
      THREE.MathUtils.degToRad(26)
    );

    // 5. Subtle chassis suspension dynamics (heave, roll on steering, slight pitch with speed)
    const speedFactor = Math.min(1, Math.abs(this.currentSpeed) / 8);
    const heave =
      speedFactor *
      (Math.sin(this.demoTime * 5.2) * 0.009 + Math.sin(this.demoTime * 11.4) * 0.003);
    const bodyRoll = -this.currentSteerRad * 0.075 * (0.3 + 0.7 * speedFactor);
    const bodyPitch = THREE.MathUtils.clamp(this.currentSpeed * 0.0014, -0.025, 0.025);

    this.rig.chassisBody.position.y = heave;
    this.rig.chassisBody.rotation.z = bodyRoll;
    this.rig.chassisBody.rotation.x = bodyPitch;

    const jointsMoved =
      Math.abs(this.currentSpeed) > 0.02 ||
      Math.abs(this.currentSteerRad - prevSteer) > 0.0005 ||
      Math.abs(this.currentTurretYawRad - prevYaw) > 0.0005 ||
      Math.abs(this.currentTurretPitchRad - prevPitch) > 0.0005 ||
      Math.abs(heave - prevHeave) > 0.0003;

    const isAnimating =
      this.state.autoDemo ||
      this.state.turretAutoSweep ||
      jointsMoved ||
      Math.abs(targetSpeed - this.currentSpeed) > 0.02 ||
      Math.abs(targetSteerRad - this.currentSteerRad) > 0.001;

    return {
      speed: this.currentSpeed,
      steerDeg: THREE.MathUtils.radToDeg(this.currentSteerRad),
      turretYawDeg: ((THREE.MathUtils.radToDeg(this.currentTurretYawRad) + 180) % 360) - 180,
      turretPitchDeg: THREE.MathUtils.radToDeg(this.rig.turretPitchPivot.rotation.x),
      isAnimating,
      jointsMoved,
    };
  }

  private computeAckermannAngles(centerAngle: number): {
    leftAngle: number;
    rightAngle: number;
  } {
    if (Math.abs(centerAngle) < 0.001) {
      return { leftAngle: 0, rightAngle: 0 };
    }
    const L = this.rig.wheelbase;
    const W = this.rig.trackWidth * 0.65;
    const absTan = Math.tan(Math.abs(centerAngle));
    const R = L / absTan;
    const inner = Math.atan(L / Math.max(0.4, R - W * 0.5));
    const outer = Math.atan(L / (R + W * 0.5));
    const maxAngle = THREE.MathUtils.degToRad(26);

    if (centerAngle > 0) {
      return {
        leftAngle: Math.min(inner, maxAngle),
        rightAngle: Math.min(outer, maxAngle),
      };
    } else {
      return {
        leftAngle: -Math.min(outer, maxAngle),
        rightAngle: -Math.min(inner, maxAngle),
      };
    }
  }
}
