/**
 * The Blender models (a player, a ball and a stadium) in one file: a header length, a JSON header that
 * says where each array starts, then the arrays. Vertices are whole numbers times a scale.
 */
const ARRAYS = { "<i2": Int16Array, "<u2": Uint16Array, i1: Int8Array, u1: Uint8Array } as const;
type Kind = keyof typeof ARRAYS;
type Numbers = Int16Array | Uint16Array | Int8Array | Uint8Array;

interface Mesh { v: Int16Array; s: number; n: Int8Array; i: Uint16Array; m: Uint8Array; ao?: Uint8Array; mat: string[] }
export interface PlayerModel extends Mesh { b: Uint8Array; w: Uint8Array; bone: string[]; joint: [number, number, number][]; par: number[] }
export interface StadiumModel extends Mesh { seat: Int16Array; ss: number }
export interface Models { player: PlayerModel; stadium: StadiumModel; ball: Mesh }

export function decodeModels(file: ArrayBuffer): Models {
  const headerBytes = new DataView(file).getUint32(0, true);
  const header = JSON.parse(new TextDecoder().decode(new Uint8Array(file, 4, headerBytes))) as Record<string, Record<string, unknown> & { a: Record<string, [Kind, number, number]> }>;
  const base = 4 + headerBytes;
  const part = (name: string) => {
    const { a, ...rest } = header[name]!;
    const arrays: Record<string, Numbers> = {};
    for (const [key, [kind, start, count]] of Object.entries(a)) {
      const Type = ARRAYS[kind];
      arrays[key] = new Type(file.slice(base + start, base + start + count * Type.BYTES_PER_ELEMENT));
    }
    return { ...rest, ...arrays };
  };
  return { player: part("player"), stadium: part("stadium"), ball: part("ball") } as unknown as Models;
}
