/** Frames measured before deciding, and the average, in milliseconds, that counts as too slow (under about 37 a second). */
export const PACE_FRAMES = 45;
const SLOW_MS = 27;
/** Longer than this is a pause, not a frame: the reader was elsewhere. */
const PAUSE_MS = 200;

/**
 * Watches how long frames take. Returns a step when the view should draw less: 1 for fewer pixels
 * and a smaller shadow, 2 for one pixel per point and no shadows. Null means carry on as it is.
 */
export function createPace(): (ms: number) => 1 | 2 | null {
  let step: 0 | 1 | 2 = 0;
  let frames = 0;
  let total = 0;
  return (ms) => {
    if (step === 2 || ms > PAUSE_MS) return null;
    frames++;
    total += ms;
    if (frames < PACE_FRAMES) return null;
    const slow = total / frames > SLOW_MS;
    frames = 0;
    total = 0;
    if (!slow) return null;
    step = step === 0 ? 1 : 2;
    return step;
  };
}
