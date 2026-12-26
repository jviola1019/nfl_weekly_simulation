/**
 * The part of three.js the stadium replay uses. The package ships no types, and the owner's approval
 * was for `three` alone, so these few are written here instead of adding @types/three.
 */
declare module "three" {
  export const DoubleSide: number;
  export const PCFSoftShadowMap: number;
  export const SRGBColorSpace: string;
  export class Vector3 {
    constructor(x?: number, y?: number, z?: number);
    x: number; y: number; z: number;
    set(x: number, y: number, z: number): this;
    copy(v: Vector3): this;
    clone(): Vector3;
    add(v: Vector3): this;
    sub(v: Vector3): this;
    lerp(v: Vector3, t: number): this;
    normalize(): this;
    lengthSq(): number;
    distanceTo(v: Vector3): number;
    setScalar(s: number): this;
  }
  export class Quaternion {
    copy(q: Quaternion): this;
    setFromUnitVectors(a: Vector3, b: Vector3): this;
  }
  export class Color {
    constructor(c?: string);
    set(c: string): this;
    clone(): Color;
    multiplyScalar(s: number): this;
    toArray(target?: Float32Array | number[], offset?: number): number[];
  }
  interface Euler { x: number; y: number; z: number; order: string; set(x: number, y: number, z: number): this }
  export class Object3D {
    position: Vector3; rotation: Euler; quaternion: Quaternion; scale: Vector3; visible: boolean; castShadow: boolean; receiveShadow: boolean; frustumCulled: boolean;
    add(...o: Object3D[]): this;
    remove(...o: Object3D[]): this;
    traverse(f: (o: Object3D) => void): void;
    updateMatrixWorld(force?: boolean): void;
    getWorldPosition(target: Vector3): Vector3;
    lookAt(v: Vector3): void;
  }
  export class Bone extends Object3D {}
  export class Group extends Object3D {}
  export class Scene extends Object3D { background: Color | null }
  export class BufferAttribute { constructor(array: ArrayLike<number>, size: number, normalized?: boolean) }
  export class BufferGeometry {
    setAttribute(name: string, a: BufferAttribute): this;
    setIndex(a: BufferAttribute): this;
    dispose(): void;
  }
  export class PlaneGeometry extends BufferGeometry { constructor(w: number, h: number) }
  export class RingGeometry extends BufferGeometry { constructor(inner: number, outer: number, segments: number) }
  export class CatmullRomCurve3 { constructor(points: Vector3[]) }
  export class TubeGeometry extends BufferGeometry { constructor(path: CatmullRomCurve3, segments: number, radius: number, sides: number) }
  interface Look { color?: string; map?: Texture; vertexColors?: boolean; transparent?: boolean; opacity?: number; depthWrite?: boolean; side?: number; metalness?: number; roughness?: number; size?: number }
  export class Material { dispose(): void; onBeforeCompile: (s: { vertexShader: string; fragmentShader: string }) => void }
  export class MeshBasicMaterial extends Material { constructor(p: Look) }
  export class MeshLambertMaterial extends Material { constructor(p: Look) }
  export class MeshStandardMaterial extends Material { constructor(p: Look) }
  export class PointsMaterial extends Material { constructor(p: Look) }
  export class Mesh extends Object3D { constructor(g: BufferGeometry, m: Material); geometry: BufferGeometry; material: Material | Material[] }
  export class Points extends Object3D { constructor(g: BufferGeometry, m: Material) }
  export class Skeleton { constructor(bones: Bone[]) }
  export class SkinnedMesh extends Mesh { bind(s: Skeleton, m: unknown): void; matrixWorld: unknown }
  export class Texture { colorSpace: string; anisotropy: number; dispose(): void }
  export class CanvasTexture extends Texture { constructor(c: HTMLCanvasElement) }
  export class HemisphereLight extends Object3D { constructor(sky: string, ground: string, intensity: number) }
  export class DirectionalLight extends Object3D {
    constructor(color: string, intensity: number);
    target: Object3D;
    shadow: { mapSize: { setScalar(s: number): void }; camera: Record<string, unknown>; bias: number; normalBias: number; map: { dispose(): void } | null };
  }
  export class PerspectiveCamera extends Object3D { constructor(fov: number, aspect: number, near: number, far: number); aspect: number; fov: number; updateProjectionMatrix(): void }
  export class WebGLRenderer {
    constructor(p: { canvas: HTMLCanvasElement; antialias?: boolean; powerPreference?: string });
    shadowMap: { enabled: boolean; type: number };
    info: { render: { triangles: number } };
    setPixelRatio(r: number): void;
    setSize(w: number, h: number, style?: boolean): void;
    render(s: Scene, c: PerspectiveCamera): void;
    dispose(): void;
  }
}
