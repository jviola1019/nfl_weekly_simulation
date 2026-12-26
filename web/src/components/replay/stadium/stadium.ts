import {
  Bone, BufferAttribute, BufferGeometry, CanvasTexture, CatmullRomCurve3, Color, DirectionalLight, DoubleSide, Group, HemisphereLight, Mesh, MeshBasicMaterial, MeshLambertMaterial,
  MeshStandardMaterial, PCFSoftShadowMap, PerspectiveCamera, PlaneGeometry, Points, PointsMaterial, Quaternion, RingGeometry, Scene, Skeleton, SkinnedMesh, SRGBColorSpace, TubeGeometry,
  Vector3, WebGLRenderer
} from "three";
import type { Models, PlayerModel, StadiumModel } from "./models";
import { type Motion, steady } from "./motion";
import { createPace } from "./pace";
import { block, carry, ease, kick, lerp, mix, type Pose, reach, run, sink, stance, type Stance, tackle, throwing } from "./pose";

/**
 * Acts out one snap at a time on the Blender stadium. It draws only while something moves, so a paused
 * replay costs nothing, and it never starts by itself: the page asks for a snap and is told when it is over.
 * The line, the yards and the result are the simulation's; where each player runs is illustration.
 */
export interface Palette {
  sky: string; ground: string; turfA: string; turfB: string; paint: string; stand: string; wall: string; roof: string; rail: string; post: string; pylon: string;
  cloth: string; gear: string; ball: string; scrimmage: string; firstDown: string;
}
export interface Side { id: string; primary: string; accent: string; ink: string }
export interface StadiumOptions { canvas: HTMLCanvasElement; models: Models; palette: Palette; away: Side; home: Side; onEnd: () => void; font: string }
export type View = "behind" | "sideline" | "high";
export interface Stadium {
  show(motion: Motion, animate: boolean): void;
  view(v: View): void;
  /** Stop between frames; show() starts again. */
  pause(): void;
  resume(): void;
  triangles(): number;
  dispose(): void;
}

const WIDTH = 53.3;
const UP = new Vector3(0, 1, 0);
const QUARTERBACK = 0;
const KICKER = 10;
/** Places at the snap: yards behind (-) or past the line for the offense's direction, and across from the hash. */
const OFFENSE = [[-5.2, 0], [-6.4, 2.4], [-0.95, -3.4], [-0.95, -1.7], [-0.75, 0], [-0.95, 1.7], [-0.95, 3.4], [-1, 5.2], [-1, -19], [-1, 19], [-1.6, -11]] as const;
const DEFENSE = [[1.05, -4], [1.05, -1.35], [1.05, 1.35], [1.05, 4], [5, -7], [5, 0.5], [5, 7], [7, -18], [7, 18], [14, -6], [14, 7]] as const;
const STANCES: Stance[] = ["quarterback", "ready", "lineman", "lineman", "lineman", "lineman", "lineman", "lineman", "receiver", "receiver", "receiver", "lineman", "lineman", "lineman", "lineman", "ready", "ready", "ready", "ready", "ready", "ready", "ready"];
const ROUGH: Record<string, number> = { helmet: 0.25, visor: 0.12, mask: 0.4, stripe: 0.35, shoe: 0.5, glove: 0.55 };

const clamp = (x: number, low = 0, high = 1) => Math.min(high, Math.max(low, x));

interface Man { group: Group; bones: Bone[]; body: SkinnedMesh; x: number; z: number; speed: number; yaw: number; stride: number; fall: number }

function scaled(v: Int16Array, s: number): Float32Array {
  const out = new Float32Array(v.length);
  for (let i = 0; i < v.length; i++) out[i] = v[i]! * s;
  return out;
}

/** The faces whose material passes, as a new index. */
function faces(model: { i: Uint16Array; m: Uint8Array }, keep: (material: number) => boolean): Uint16Array {
  const out: number[] = [];
  for (let i = 0; i < model.i.length; i += 3) if (keep(model.m[model.i[i]!]!)) out.push(model.i[i]!, model.i[i + 1]!, model.i[i + 2]!);
  return new Uint16Array(out);
}

/** One color per vertex from its material, darkened where Blender baked a crease. */
function painted(model: { m: Uint8Array; ao?: Uint8Array }, colors: string[], floor: number): Float32Array {
  const c = new Color();
  const list = colors.map((x) => c.set(x).toArray());
  const out = new Float32Array(model.m.length * 3);
  for (let i = 0; i < model.m.length; i++) {
    const shade = model.ao ? lerp(floor, 1, model.ao[i]! / 255) : 1;
    const rgb = list[model.m[i]!]!;
    for (let j = 0; j < 3; j++) out[i * 3 + j] = rgb[j]! * shade;
  }
  return out;
}

function geometry(model: { v: Int16Array; s: number; n: Int8Array }, index: Uint16Array, colors: Float32Array): BufferGeometry {
  const g = new BufferGeometry();
  g.setAttribute("position", new BufferAttribute(scaled(model.v, model.s), 3));
  g.setAttribute("normal", new BufferAttribute(model.n, 3, true));
  g.setAttribute("color", new BufferAttribute(colors, 3));
  g.setIndex(new BufferAttribute(index, 1));
  return g;
}

function turf(p: Palette, away: Side, home: Side, font: string): CanvasTexture {
  const w = 2400;
  const k = w / 120;
  const h = Math.round(WIDTH * k);
  const canvas = document.createElement("canvas");
  canvas.width = w;
  canvas.height = h;
  const x = canvas.getContext("2d")!;
  for (let i = 0; i < 24; i++) {
    x.fillStyle = i % 2 ? p.turfA : p.turfB;
    x.fillRect(i * 5 * k, 0, 5 * k + 1, h);
  }
  x.textAlign = "center";
  x.textBaseline = "middle";
  for (const [team, left, turn] of [[away, 0, -1], [home, 110, 1]] as const) {
    x.fillStyle = team.primary;
    x.fillRect(left * k, 0, 10 * k, h);
    x.save();
    x.translate((left + 5) * k, h / 2);
    x.rotate((turn * Math.PI) / 2);
    x.fillStyle = team.ink;
    x.font = `900 ${6.4 * k}px ${font}`;
    x.fillText(team.id, 0, 0.3 * k);
    x.restore();
  }
  x.fillStyle = p.paint;
  for (let yard = 0; yard <= 100; yard += 5) x.fillRect((10 + yard) * k - 2, 0, yard % 100 === 0 ? 7 : 4, h);
  for (let yard = 1; yard < 100; yard++) for (const across of [0.5, 22.9, 29.75, 52.1]) x.fillRect((10 + yard) * k - 1.5, across * k, 3, 0.68 * k);
  x.font = `800 ${3.1 * k}px ${font}`;
  for (let yard = 10; yard < 100; yard += 10) {
    const digits = String(yard > 50 ? 100 - yard : yard);
    for (const far of [false, true]) {
      x.save();
      x.translate((10 + yard) * k, (far ? 8.4 : WIDTH - 8.4) * k);
      if (far) x.rotate(Math.PI);
      x.fillText(digits[0]!, -1.3 * k, 0);
      x.fillText(digits[1]!, 1.3 * k, 0);
      x.restore();
    }
  }
  const texture = new CanvasTexture(canvas);
  texture.colorSpace = SRGBColorSpace;
  texture.anisotropy = 8;
  return texture;
}

function buildBowl(scene: Scene, model: StadiumModel, p: Palette, home: Side, away: Side) {
  const colors: Record<string, string> = {
    ground: p.ground, wall: p.wall, step: p.stand, rail: p.rail, led: home.primary, roof: p.roof, lamp: p.paint, post: p.post, pad: home.primary, pylon: p.pylon, frame: p.wall, screen: p.wall, bench: p.rail, net: p.rail
  };
  const net = model.mat.indexOf("net");
  const bowl = new Mesh(geometry(model, faces(model, (m) => m !== net), painted(model, model.mat.map((m) => colors[m] ?? p.stand), 0.25)), new MeshLambertMaterial({ vertexColors: true, side: DoubleSide }));
  scene.add(bowl);
  // the crowd: one dot a seat, in both teams' colors
  const seats = scaled(model.seat, model.ss);
  const tint = new Float32Array(seats.length);
  const shades = [home.primary, home.primary, home.accent, away.primary, p.rail, p.stand, p.wall].map((c) => new Color(c));
  for (let i = 0; i < seats.length / 3; i++) {
    seats[i * 3 + 1]! += 0.75;
    shades[Math.floor(steady(i, 3) * shades.length)]!.clone().multiplyScalar(0.55 + 0.35 * steady(i, 5)).toArray(tint, i * 3);
  }
  const g = new BufferGeometry();
  g.setAttribute("position", new BufferAttribute(seats, 3));
  g.setAttribute("color", new BufferAttribute(tint, 3));
  scene.add(new Points(g, new PointsMaterial({ size: 1.3, vertexColors: true })));
}

function kit(model: PlayerModel, p: Palette, team: Side, atHome: boolean): string[] {
  const parts: Record<string, string> = {
    jersey: atHome ? team.primary : p.cloth, trim: atHome ? team.accent : team.primary, pants: atHome ? p.cloth : team.primary, sleeve: atHome ? p.cloth : p.gear, glove: atHome ? team.accent : team.primary,
    helmet: team.primary, stripe: team.accent, mask: p.gear, visor: p.gear, sock: team.primary, shoe: p.cloth
  };
  parts.number = parts.jersey!;   // no numbers: a wrong one would name the wrong man
  return model.mat.map((m) => parts[m]!);
}

export function createStadium({ canvas, models, palette, away, home, onEnd, font }: StadiumOptions): Stadium {
  const renderer = new WebGLRenderer({ canvas, antialias: true, powerPreference: "low-power" });
  let pixels = Math.min(window.devicePixelRatio || 1, 2);
  renderer.setPixelRatio(pixels);
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = PCFSoftShadowMap;
  const scene = new Scene();
  scene.background = new Color(palette.sky);
  const camera = new PerspectiveCamera(42, 16 / 9, 0.4, 600);
  scene.add(new HemisphereLight(palette.paint, palette.ground, 2.4));
  const sun = new DirectionalLight(palette.paint, 2.8);
  sun.castShadow = true;
  sun.shadow.mapSize.setScalar(1024);
  Object.assign(sun.shadow.camera, { left: -34, right: 34, top: 30, bottom: -30, near: 5, far: 170 });
  sun.shadow.bias = -0.0006;
  sun.shadow.normalBias = 0.05;
  scene.add(sun, sun.target);

  const flat = (mesh: Mesh, y: number) => {
    mesh.rotation.x = -Math.PI / 2;
    mesh.position.y = y;
    scene.add(mesh);
    return mesh;
  };
  const texture = turf(palette, away, home, font);
  flat(new Mesh(new PlaneGeometry(120, WIDTH), new MeshLambertMaterial({ map: texture })), 0).receiveShadow = true;
  flat(new Mesh(new PlaneGeometry(124, WIDTH + 4), new MeshLambertMaterial({ color: palette.paint })), -0.02);
  flat(new Mesh(new PlaneGeometry(210, 150), new MeshLambertMaterial({ color: palette.ground })), -0.05);
  const stripe = (color: string) => flat(new Mesh(new PlaneGeometry(0.4, WIDTH), new MeshBasicMaterial({ color, transparent: true, opacity: 0.92, depthWrite: false })), 0.03);
  const scrimmage = stripe(palette.scrimmage);
  const firstDown = stripe(palette.firstDown);
  buildBowl(scene, models.stadium, palette, home, away);

  // Twenty-two copies of one skinned player; a team's kit is a different geometry on the same skeleton
  const model = models.player;
  const n = model.m.length;
  const rough = new Uint8Array(n);
  const skinIndex = new Uint8Array(n * 4);
  const skinWeight = new Uint8Array(n * 4);
  for (let i = 0; i < n; i++) {
    rough[i] = (ROUGH[model.mat[model.m[i]!]!] ?? 0.75) * 255;
    skinIndex.set([model.b[i * 2]!, model.b[i * 2 + 1]!], i * 4);
    skinWeight.set([model.w[i]!, 255 - model.w[i]!], i * 4);
  }
  const kits = ([[away, false], [home, true]] as const).map(([team, atHome]) => {
    const g = geometry(model, model.i, painted(model, kit(model, palette, team, atHome), 0.12));
    g.setAttribute("rough", new BufferAttribute(rough, 1, true));
    g.setAttribute("skinIndex", new BufferAttribute(skinIndex, 4));
    g.setAttribute("skinWeight", new BufferAttribute(skinWeight, 4, true));
    return g;
  });
  const cloth = new MeshStandardMaterial({ vertexColors: true, metalness: 0 });
  cloth.onBeforeCompile = (s) => {
    s.vertexShader = `attribute float rough;\nvarying float vRough;\n${s.vertexShader.replace("#include <begin_vertex>", "#include <begin_vertex>\nvRough = rough;")}`;
    s.fragmentShader = `varying float vRough;\n${s.fragmentShader.replace("#include <roughnessmap_fragment>", "float roughnessFactor = vRough;")}`;
  };
  const men: Man[] = STANCES.map((_, q) => {
    const bones = model.bone.map((__, i) => {
      const bone = new Bone();
      const at = model.joint[i]!;
      const up = model.par[i]! < 0 ? [0, 0, 0] : model.joint[model.par[i]!]!;
      bone.position.set(at[0] - up[0]!, at[1] - up[1]!, at[2] - up[2]!);
      bone.rotation.order = "YXZ";
      return bone;
    });
    bones.forEach((b, i) => model.par[i]! >= 0 && bones[model.par[i]!]!.add(b));
    const group = new Group();
    group.rotation.order = "YXZ";
    group.add(bones[0]!);
    group.updateMatrixWorld(true);
    const body = new SkinnedMesh(kits[0]!, cloth);
    body.bind(new Skeleton(bones), body.matrixWorld);
    body.frustumCulled = false;
    body.castShadow = true;
    group.add(body);
    scene.add(group);
    return { group, bones, body, x: 0, z: 0, speed: 0, yaw: 0, stride: steady(q, 9) * 6.28, fall: 0 };
  });
  const hand = model.bone.indexOf("handR");
  const forearm = model.bone.indexOf("foreR");
  const setPose = (m: Man, p: Pose) => {
    model.bone.forEach((name, i) => m.bones[i]!.rotation.set(...p.turns[name as keyof Pose["turns"]]));
    m.bones[0]!.position.y = model.joint[0]![1] + p.height + sink(p);
  };

  const ring = flat(new Mesh(new RingGeometry(0.72, 0.86, 40), new MeshBasicMaterial({ color: palette.firstDown, side: DoubleSide, transparent: true, opacity: 0.95, depthWrite: false })), 0.05);
  const ball = new Mesh(geometry(models.ball, models.ball.i, painted(models.ball, [palette.ball, palette.paint], 1)), new MeshStandardMaterial({ vertexColors: true, roughness: 0.55 }));
  ball.castShadow = true;
  scene.add(ball);
  const trailMaterial = new MeshBasicMaterial({ color: palette.paint, transparent: true, opacity: 0.6 });
  let trail: Mesh | null = null;

  let now: Motion | null = null;
  let u = 0;                          // how far through the snap: 0 at the snap, 1 when the whistle goes
  let ended = true;
  let settle = 0;                     // seconds of camera movement still owed after the whistle
  let frame = 0;
  let last = 0;
  let held = false;
  let angle: View = "behind";
  let path: Vector3[] = [];
  const eye = new Vector3();
  const look = new Vector3();
  const aim = new Vector3();
  const a = new Vector3();
  const b = new Vector3();
  const turn = new Quaternion();
  const HANDS = 0.44;                 // when a pass leaves the hand, and when it arrives
  const CAUGHT = 0.7;

  const passing = (m: Motion) => m.kind === "catch" || m.kind === "incomplete" || m.kind === "interception";
  const kicking = (m: Motion) => m.kind === "good" || m.kind === "missed" || m.kind === "punt";
  const holder = (m: Motion) => (m.kind === "catch" || m.kind === "incomplete" ? 8 + Math.floor(steady(m.seed, 4) * 2) : m.kind === "interception" ? 20 : m.kind === "run" ? 1 : m.kind === "sack" || m.kind === "still" ? QUARTERBACK : -1);

  /** Where the ball is when nobody carries it, and where its carrier runs. */
  function ballAt(m: Motion, v: number): Vector3 {
    const d = m.direction;
    const dropped = m.from - d * lerp(0.3, 6.4, ease(v / 0.1));
    if (v <= 0 || m.kind === "still") return a.set(m.from - d * 0.3, 0.22, m.hash);
    if (passing(m)) {
      const spotX = m.from + d * m.air;
      if (v < HANDS) return a.set(dropped, 1.9, m.hash);
      const w = clamp((v - HANDS) / (CAUGHT - HANDS));
      if (w < 1) return a.set(lerp(m.from - d * 6.4, spotX, w), lerp(2.6, 2.2, w) + Math.sin(w * Math.PI) * (1.2 + Math.abs(m.air) * 0.15), lerp(m.hash, m.lane, w));
      const after = clamp((v - CAUGHT) / 0.27);
      if (m.kind === "incomplete") return a.set(spotX + d * after * 2, Math.max(0.25, 2.2 - 2.8 * after * after), m.lane);
      return a.set(lerp(spotX, m.kind === "interception" ? spotX - d * 4 : m.to, ease(after)), 1.7, m.lane * lerp(1, 0.86, after));
    }
    if (m.kind === "run") {
      const f = ease((v - 0.16) / 0.74);
      return a.set(lerp(m.from - d * 5.8, m.to, f), 1.6, lerp(m.hash + 1.4, m.lane, Math.sin((f * Math.PI) / 2)));
    }
    if (m.kind === "sack") return a.set(lerp(dropped, m.to, ease((v - 0.2) / 0.6)), 1.7, m.hash + Math.sin(v * 7) * 1.3);
    const punt = m.kind === "punt";
    const foot = m.from - d * (punt ? 12.4 : 7);
    const w = (v - 0.2) / 0.7;
    if (w < 0) return a.set(lerp(m.from - d * 0.3, foot, ease(v / 0.2)), 0.9, m.hash);
    const endX = punt ? m.to : d * 60;
    const endZ = punt ? m.lane : m.kind === "good" ? (steady(m.seed, 6) - 0.5) * 3 : (steady(m.seed, 6) < 0.5 ? -1 : 1) * 5.4;
    const f = clamp(w);
    return a.set(lerp(foot, endX, f), lerp(0.4, punt ? 1.6 : 8.5, f) + Math.sin(f * Math.PI) * (punt ? 17 : 6 + Math.abs(endX - foot) * 0.11), lerp(m.hash, endZ, f));
  }

  function moveMen(m: Motion, dt: number, jump: boolean) {
    const d = m.direction;
    const v = clamp(u);
    const pass = passing(m);
    const boot = kicking(m);
    const who = holder(m);
    const target = ballAt(m, v).clone();
    const near = men.slice(11).map((p, i) => [Math.hypot(p.x - target.x, p.z - target.z), i + 11] as const).sort((p, q) => p[0] - q[0]);
    const tacklers = new Set(near.slice(0, 2).filter(([far]) => far < 3.4).map(([, i]) => i));
    const follow = 1 - Math.exp(-dt * 7.5);
    const size = camera.aspect < 1.2 ? 1.42 : 1.28;
    men.forEach((man, q) => {
      const offense = q < 11;
      const [dx, dz] = offense ? OFFENSE[q]! : DEFENSE[q - 11]!;
      const line = (q >= 2 && q <= 7) || (q >= 11 && q <= 14);
      let x = m.from + d * dx;
      let z = m.hash + dz;
      if (boot && q === KICKER) {
        const f = ease(v / 0.2);
        x = m.from - d * (m.kind === "punt" ? lerp(13, 12.7, f) : lerp(9.2, 7.6, f));
        z = m.hash + (m.kind === "punt" ? 0 : lerp(1.7, 0.35, f));
      } else if (boot && q === QUARTERBACK && m.kind !== "punt") {
        x = m.from - d * 7;
        z = m.hash - 0.75;
      } else if (v > 0 && m.kind !== "still") {
        if (q === QUARTERBACK) x = m.from - d * (m.kind === "run" ? 4.5 : 6.4);
        else if (q === 1 && m.kind !== "run") { x = m.from - d * 4; z = m.hash - 3; }
        else if (offense && q <= 6) { x = m.from + d * (pass || m.kind === "sack" ? -2.2 : boot ? -0.9 : 1 + v * 4); z = m.hash + dz * 1.15; }
        else if (offense) x += d * (pass ? 16 * v : boot ? (m.kind === "punt" ? 26 * v : 0) : 9 * v);
        else if (!boot) {
          const chase = clamp((v - (pass ? 0.62 : 0.22)) / 0.3) * 0.92;
          const around = 1.25 + (q % 5) * 0.95;
          x = lerp(x - (q < 15 ? d * 1.6 * v : pass ? -d * 6 * v : 0), target.x + Math.cos(q * 2.4) * around, chase);
          z = lerp(z, target.z + Math.sin(q * 2.4) * around, chase);
        }
      }
      const mine = v > 0 && q === who && !boot && m.kind !== "still";
      let quick = follow;
      if (mine) {
        if (pass && v <= CAUGHT) {
          const f = ease(v / CAUGHT);
          x = lerp(m.from + d * dx, m.from + d * m.air, f);
          z = lerp(m.hash + dz, m.lane, f);
        } else { x = target.x - d * 0.1; z = target.z; }
        quick = Math.min(1, follow * 3.4);
      }
      if (jump) quick = 1;
      const px = man.x;
      const pz = man.z;
      man.x += (x - man.x) * quick;
      man.z += (z - man.z) * quick;
      const vx = (man.x - px) / Math.max(0.001, dt);
      const vz = (man.z - pz) / Math.max(0.001, dt);
      man.speed = jump ? 0 : man.speed + (Math.min(16, Math.hypot(vx, vz)) - man.speed) * Math.min(1, dt * 9);
      const throwingNow = q === QUARTERBACK && pass && v < CAUGHT;
      const facing = ((offense ? d : -d) * Math.PI) / 2;
      const heading = v > 0 && man.speed > 1.6 && !throwingNow && !(line && offense && pass) ? Math.atan2(vx, vz) : v > 0 && !offense && !line ? Math.atan2(target.x - man.x, target.z - man.z) : facing;
      const gap = ((heading - man.yaw + Math.PI * 3) % (Math.PI * 2)) - Math.PI;
      man.yaw += gap * (jump ? 1 : Math.min(1, dt * 8));
      man.stride += Math.min(0.8, man.speed * dt * 1.2);

      const still = stance(boot && q === QUARTERBACK && m.kind !== "punt" ? "quarterback" : STANCES[q]!);
      let pose = still;
      if (v > 0) {
        pose = mix(still, run(man.stride, clamp(man.speed / 7.5)), clamp((man.speed - 0.5) / 2));
        if (line && !boot && m.kind !== "still" && v < 0.8) pose = mix(pose, block(man.stride, clamp(man.speed / 3)), clamp(v / 0.06));
        if (throwingNow && v > 0.1) pose = mix(pose, throwing(clamp((v - HANDS + 0.2) / 0.34)), clamp((v - HANDS + 0.26) / 0.08));
        if (mine && (!pass || (v > CAUGHT && m.kind !== "incomplete"))) pose = carry(pose);
        else if (mine && pass) pose = reach(pose, ((v - HANDS - 0.1) / 0.13) * (v < 0.85 ? 1 : 0));
        if (boot && q === KICKER && v < 0.62) pose = mix(kick(clamp(v / 0.33)), still, clamp((v - 0.45) / 0.17));
        if (tacklers.has(q) && v > 0.78 && !boot && !m.scores) pose = tackle(pose, (v - 0.78) / 0.12);
      }
      const down = !boot && !m.scores && m.kind !== "incomplete" && m.kind !== "still" && v > 0.88 && (q === who || tacklers.has(q)) ? (q === who ? 1 : 0.82) : 0;
      man.fall = jump ? 0 : man.fall + (down - man.fall) * Math.min(1, dt * (down ? 7 : 4));
      setPose(man, pose);
      man.group.position.set(man.x, man.fall * 0.2 * size, man.z);
      man.group.scale.setScalar(size * (line ? 1.05 : 0.98));
      man.group.rotation.set(man.fall * 1.42, man.yaw, 0);
    });
    placeBall(m, v, target, size, who);
  }

  function placeBall(m: Motion, v: number, target: Vector3, size: number, who: number) {
    const pass = passing(m);
    const boot = kicking(m);
    let by = -1;
    if (v > 0 && !boot) {
      if (m.kind === "run") by = v < 0.17 ? QUARTERBACK : who;
      else if (m.kind === "still" || m.kind === "sack" || (pass && v < HANDS)) by = QUARTERBACK;
      else if (v >= CAUGHT && m.kind !== "incomplete") by = who;
    }
    ball.scale.setScalar(size * 1.55);
    const before = ball.position.clone();
    if (by >= 0) {
      const man = men[by]!;
      man.group.updateMatrixWorld(true);
      man.bones[hand]!.getWorldPosition(a);
      man.bones[forearm]!.getWorldPosition(b);
      ball.position.copy(a).lerp(b, by === QUARTERBACK && pass ? -0.35 : 0.3);
      ball.quaternion.setFromUnitVectors(UP, b.sub(a).normalize());
    } else {
      ball.position.copy(target);
      const flying = target.clone().sub(before);
      if (v > 0 && flying.lengthSq() > 1e-5) ball.quaternion.copy(turn.setFromUnitVectors(UP, flying.normalize()));
      else ball.rotation.set(0, 0, Math.PI / 2);
    }
    const last = path[path.length - 1];
    if (v > 0.02 && m.kind !== "still" && (!last || last.distanceTo(target) > 0.7)) path.push(target.clone());
    const star = boot ? undefined : men[who];
    ring.visible = Boolean(star) && m.kind !== "still";
    if (star) ring.position.set(star.x, 0.05, star.z);
    ring.scale.setScalar(size);
  }

  function clearTrail() {
    if (trail) {
      scene.remove(trail);
      trail.geometry.dispose();
      trail = null;
    }
    path = [];
  }
  function drawTrail() {
    if (path.length < 3) return;
    trail = new Mesh(new TubeGeometry(new CatmullRomCurve3(path), Math.min(60, path.length * 2), 0.09, 6), trailMaterial);
    scene.add(trail);
  }

  function moveCamera(m: Motion, dt: number, jump: boolean) {
    const tall = camera.aspect < 1.2;
    const x = clamp(ball.position.x, -56, 56);
    const z = ball.position.z;
    if (angle === "behind") {
      eye.set(clamp(lerp(m.from, x, 0.35), -48, 48) - m.direction * (tall ? 16.5 : 15), tall ? 8.6 : 7.2, m.hash * 0.4 + 2.5);
      look.set(lerp(m.from, x, 0.6) + m.direction * (tall ? 1.2 : 4), tall ? 0.2 : 0.6, z * 0.4);
    } else if (angle === "sideline") {
      eye.set(x * 0.85, tall ? 12 : 8.5, tall ? 37 : 30);
      look.set(x * 0.94, 1.4, 0);
    } else {
      eye.set(-6, tall ? 80 : 58, tall ? 60 : 50);
      look.set(0, 0, 2);
    }
    camera.position.lerp(eye, jump ? 1 : 1 - Math.exp(-dt * 2.8));
    aim.lerp(look, jump ? 1 : 1 - Math.exp(-dt * 3.8));
    camera.lookAt(aim);
    sun.target.position.set(x, 0, z * 0.4);
    sun.position.copy(sun.target.position).add(a.set(-34, 58, 30));
  }

  let width = 0;
  let height = 0;
  function paint() {
    const w = canvas.clientWidth;
    const h = canvas.clientHeight;
    if (w && (w !== width || h !== height)) {
      width = w;
      height = h;
      renderer.setSize(w, h, false);
      camera.aspect = w / h;
      camera.fov = camera.aspect < 1.2 ? 54 : 42;
      camera.updateProjectionMatrix();
    }
    renderer.render(scene, camera);
  }

  // A phone that cannot keep up gets fewer pixels and a smaller shadow, then no shadow
  const pace = createPace();
  function watch(ms: number) {
    const less = pace(ms);
    if (!less) return;
    pixels = Math.min(pixels, less === 1 ? 1.25 : 1);
    renderer.setPixelRatio(pixels);
    width = 0;                        // the next frame sizes the canvas again
    if (less === 1) {
      sun.shadow.mapSize.setScalar(512);
      sun.shadow.map?.dispose();
      sun.shadow.map = null;
    } else sun.castShadow = false;
  }

  function step(t: number) {
    frame = 0;
    if (held || !now) return;
    const ms = last ? t - last : 16;
    last = t;
    watch(ms);
    const dt = Math.min(0.05, ms / 1000);
    if (!ended) {
      u += dt / now.seconds;
      moveMen(now, dt, false);
      if (u >= 1.15) {
        ended = true;
        settle = 0.5;
        drawTrail();
        onEnd();
      }
    } else settle -= dt;
    moveCamera(now, dt, false);
    paint();
    if (!ended || settle > 0) ask();
    else last = 0;
  }
  function ask() {
    if (!frame && !held) frame = window.requestAnimationFrame(step);
  }
  const redraw = () => {
    if (!now) return;
    if (ended) paint();
  };
  const sizes = new ResizeObserver(redraw);
  sizes.observe(canvas);

  return {
    show(motion, animate) {
      const fresh = !now;
      const side = motion.offense === "away" ? 0 : 1;
      now = motion;
      clearTrail();
      men.forEach((m, q) => { m.body.geometry = kits[q < 11 ? side : 1 - side]!; });
      scrimmage.position.x = motion.from;
      firstDown.visible = motion.firstDown !== null;
      if (motion.firstDown !== null) firstDown.position.x = motion.firstDown;
      u = 0;
      moveMen(motion, 0.016, true);
      if (fresh) moveCamera(motion, 0, true);
      if (animate) {
        ended = false;
        last = 0;
        ask();
        return;
      }
      // Not playing: run the snap through unseen and show where it ended
      for (let i = 0; i < 40; i++) {
        u = (i + 1) / 36;
        moveMen(motion, motion.seconds / 36, false);
      }
      drawTrail();
      ended = true;
      settle = 0.8;
      ask();
    },
    view(v) {
      angle = v;
      settle = 1.2;
      ask();
    },
    pause() {
      held = true;
      if (frame) window.cancelAnimationFrame(frame);
      frame = 0;
    },
    resume() {
      held = false;
      last = 0;
      if (now && (!ended || settle > 0)) ask();
      else redraw();
    },
    triangles: () => renderer.info.render.triangles,
    dispose() {
      held = true;
      if (frame) window.cancelAnimationFrame(frame);
      sizes.disconnect();
      clearTrail();
      scene.traverse((o) => {
        const mesh = o as Mesh;
        mesh.geometry?.dispose();
        for (const m of mesh.material ? [mesh.material].flat() : []) m.dispose();
      });
      texture.dispose();
      renderer.dispose();
    }
  };
}
