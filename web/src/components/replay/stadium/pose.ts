/**
 * Poses for the Blender player. Axes: x is the player's left, y is up, z is forward. Every bone rests
 * unrotated, so a pose is one [x, y, z] turn per bone (applied z, then x, then y) and a height.
 */
type Turn = [number, number, number];
const BONES = ["hips", "spine", "chest", "head", "armL", "armR", "foreL", "foreR", "handL", "handR", "legL", "legR", "shinL", "shinR", "footL", "footR"] as const;
type Bone = (typeof BONES)[number];
export interface Pose { turns: Record<Bone, Turn>; height: number }

const { sin, cos, PI } = Math;
export const lerp = (a: number, b: number, t: number) => a + (b - a) * t;
/** 0 to 1 with a soft start and stop. */
export const ease = (t: number) => (t <= 0 ? 0 : t >= 1 ? 1 : t * t * (3 - 2 * t));
const THIGH = 0.4313;
const SHIN = 0.4238;
const SIDES = [["L", 1, 0], ["R", -1, PI]] as const;

function rest(): Pose {
  const turns = Object.fromEntries(BONES.map((b) => [b, [0, 0, 0] as Turn])) as Record<Bone, Turn>;
  turns.armL = [0, 0, -0.42];
  turns.armR = [0, 0, 0.42];
  turns.foreL = [-0.25, 0, 0];
  turns.foreR = [-0.25, 0, 0];
  return { turns, height: 0 };
}

/** `stride` is the phase of the step, `effort` 0 (jog) to 1 (sprint). */
export function run(stride: number, effort: number): Pose {
  const p = rest();
  const a = 0.35 + 0.65 * effort;
  for (const [k, side, offset] of SIDES) {
    const q = stride + offset;
    const swing = sin(q);
    const lift = Math.max(0, cos(q + 0.45));
    p.turns[`leg${k}`] = [-(0.28 * effort + 0.86 * a * swing), 0, 0.02 * side];
    p.turns[`shin${k}`] = [0.22 + 1.5 * a * lift * lift, 0, 0];
    p.turns[`foot${k}`] = [-0.12 + 0.5 * a * Math.max(0, -sin(q - 0.35)) * (1 - lift), 0, 0];
    p.turns[`arm${k}`] = [0.15 + 0.95 * a * swing, 0, -0.52 * side];
    p.turns[`fore${k}`] = [-1.05 - 0.65 * a + 0.35 * swing, 0, -0.5 * side];
  }
  p.turns.hips = [0.12 * effort, 0.16 * a * sin(stride), 0];
  p.turns.spine = [0.16 * effort, -0.14 * a * sin(stride), 0];
  p.turns.chest = [0.06 * effort, -0.2 * a * sin(stride), 0];
  p.turns.head = [-0.26 * effort, 0.17 * a * sin(stride), 0];
  p.height = 0.055 * a * Math.abs(cos(stride + 0.2));
  return p;
}

/** The ball tucked under the right arm. */
export function carry(p: Pose): Pose {
  p.turns.armR = [0.12 + p.turns.armR[0] * 0.18, 0, 0.62];
  p.turns.foreR = [-1.95, 0, 0.95];
  p.turns.handR = [-0.35, 0, 0.3];
  return p;
}

export type Stance = "lineman" | "receiver" | "ready" | "quarterback";
export function stance(kind: Stance): Pose {
  const p = rest();
  const t = p.turns;
  if (kind === "lineman") {
    Object.assign(t, {
      hips: [0.95, 0, 0], spine: [0.22, 0, 0], head: [-0.85, 0, 0], legL: [-1.75, 0, 0.1], shinL: [1.45, 0, 0], legR: [-1.35, 0, -0.1], shinR: [1.5, 0, 0],
      footL: [-0.62, 0, 0], footR: [-1.05, 0, 0], armR: [-1.05, 0, 0.5], foreR: [-0.1, 0, 0], armL: [-0.55, 0, -0.35], foreL: [-1.2, 0, -0.75]
    } satisfies Partial<Record<Bone, Turn>>);
  } else if (kind === "receiver") {
    Object.assign(t, {
      hips: [0.22, 0, 0], spine: [0.12, 0, 0], head: [-0.25, 0, 0], legL: [-0.75, 0, 0.03], shinL: [0.62, 0, 0], footL: [-0.1, 0, 0], legR: [0.18, 0, -0.03], shinR: [0.5, 0, 0],
      footR: [-0.2, 0, 0], armL: [-0.25, 0, -0.45], armR: [-0.25, 0, 0.45], foreL: [-0.9, 0, -0.5], foreR: [-0.9, 0, 0.5]
    } satisfies Partial<Record<Bone, Turn>>);
  } else {
    const low = kind === "ready";
    t.hips = [low ? 0.42 : 0.12, 0, 0];
    t.spine = [low ? 0.2 : 0.12, 0, 0];
    t.head = [low ? -0.5 : -0.2, 0, 0];
    for (const [k, side] of SIDES) {
      t[`leg${k}`] = [low ? -1 : -0.42, 0, (low ? 0.16 : 0.13) * side];
      t[`shin${k}`] = [low ? 1.02 : 0.5, 0, 0];
      t[`foot${k}`] = [low ? -0.42 : -0.2, 0, -0.1 * side];
      t[`arm${k}`] = [-0.55, 0, (low ? -0.32 : -0.55) * side];
      t[`fore${k}`] = [low ? -1 : -1.15, 0, (low ? -0.62 : -0.95) * side];
    }
  }
  return p;
}

/** Wind up, release and follow through, `v` from 0 to 1. */
export function throwing(v: number): Pose {
  const p = stance("quarterback");
  const t = p.turns;
  const w = ease(v / 0.55);
  const r = ease((v - 0.55) / 0.22);
  const f = ease((v - 0.78) / 0.22);
  t.hips = [0.06, -0.75 * w + 0.95 * r, 0];
  t.spine = [-0.08 * w + 0.2 * r, -0.25 * w + 0.35 * r, 0];
  t.chest = [-0.1 * w + 0.25 * r, -0.3 * w + 0.5 * r, 0];
  t.head = [-0.06, 1.05 * w - 1.3 * r, 0];
  t.armR = [-0.4 - w - 0.9 * r + 1.9 * f, 0, 0.1 - 0.75 * w + 0.5 * r];
  t.foreR = [-1.6 - 0.5 * w + 1.75 * r - 0.3 * f, 0, 0.75 - 0.35 * r];
  t.armL = [-1.15 * w + 0.9 * r, 0, -0.7 + 0.2 * w];
  t.foreL = [-0.9 * w - 1.1 * r, 0, -0.6];
  t.legL = [-0.25 - 0.45 * r, 0, 0.1];
  t.shinL = [0.3 + 0.15 * r, 0, 0];
  t.legR = [0.05 + 0.3 * r, 0, -0.12];
  t.shinR = [0.3 + 0.2 * r, 0, 0];
  t.footR = [0.35 * r, 0, 0];
  return p;
}

function arms(p: Pose, v: number, arm: Turn, fore: Turn, head: number): Pose {
  const k = ease(v);
  for (const [s, side] of SIDES) {
    const a = p.turns[`arm${s}`];
    const f = p.turns[`fore${s}`];
    p.turns[`arm${s}`] = [lerp(a[0], arm[0], k), 0, lerp(a[2], arm[2] * side, k)];
    p.turns[`fore${s}`] = [lerp(f[0], fore[0], k), 0, lerp(f[2], fore[2] * side, k)];
  }
  p.turns.head[0] = lerp(p.turns.head[0], head, k);
  return p;
}
export const reach = (p: Pose, v: number) => arms(p, v, [-2.6, 0, -0.62], [-0.5, 0, -0.6], -0.5);
export function tackle(p: Pose, v: number): Pose {
  p.turns.spine[0] = lerp(p.turns.spine[0], 0.5, ease(v));
  return arms(p, v, [-1.35, 0, -0.15], [-0.75, 0, -1], -0.55);
}

export function block(stride: number, effort: number): Pose {
  const p = stance("ready");
  for (const [k, side, offset] of SIDES) {
    p.turns[`arm${k}`] = [-1.25, 0, -0.35 * side];
    p.turns[`fore${k}`] = [-0.55 + 0.12 * sin(stride + offset), 0, -0.5 * side];
    p.turns[`leg${k}`][0] += 0.28 * effort * sin(stride + offset);
    p.turns[`shin${k}`][0] += 0.25 * effort * Math.max(0, cos(stride + offset));
  }
  p.turns.hips = [0.3, 0, 0];
  p.turns.spine = [0.1, 0, 0];
  p.turns.head = [-0.3, 0, 0];
  return p;
}

export function kick(v: number): Pose {
  const p = run(0, 0.35);
  const w = ease(v / 0.45);
  const r = ease((v - 0.45) / 0.3);
  Object.assign(p.turns, {
    legR: [0.75 * w - 2 * r, 0, -0.05], shinR: [1.25 * w - 1.15 * r, 0, 0], footR: [0.3, 0, 0], legL: [-0.12, 0, 0.05], shinL: [0.18, 0, 0], footL: [0, 0, 0],
    armL: [-0.9 * r, 0, -0.25 - 0.5 * w], armR: [0.5 * r, 0, 0.2 + 0.2 * w], foreL: [-0.25, 0, 0], foreR: [-0.25, 0, 0],
    spine: [-0.12 * w + 0.3 * r, 0.25 * w, 0], hips: [-0.12 * w, -0.2 * w + 0.4 * r, 0], head: [0.25, 0, 0]
  } satisfies Partial<Record<Bone, Turn>>);
  p.height = 0;
  return p;
}

export function mix(a: Pose, b: Pose, t: number): Pose {
  if (t <= 0) return a;
  if (t >= 1) return b;
  const turns = Object.fromEntries(BONES.map((k) => [k, a.turns[k].map((x, i) => lerp(x, b.turns[k][i]!, t)) as Turn])) as Record<Bone, Turn>;
  return { turns, height: lerp(a.height, b.height, t) };
}

/** How far to lower the hips so that the lower foot meets the grass. */
export function sink(p: Pose): number {
  const drop = (k: "L" | "R") => {
    const a = p.turns.hips[0] + p.turns[`leg${k}`][0];
    const b = a + p.turns[`shin${k}`][0];
    const c = b + p.turns[`foot${k}`][0];
    return THIGH * cos(a) * cos(p.turns[`leg${k}`][2]) + SHIN * cos(b) + 0.11 * Math.max(0.35, cos(c)) + 0.17 * Math.max(0, sin(c));
  };
  return Math.max(drop("L"), drop("R")) - (THIGH + SHIN + 0.11);
}
