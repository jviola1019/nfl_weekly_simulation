import { describe, expect, it } from "vitest";
import type { Play } from "@/lib/simGames";
import { snapMotion } from "./motion";

const play = (over: Partial<Play>): Play => ({
  quarter: 1, seconds: 600, ball: "away", down: 1, distance: 10, toGoal: 60, kind: "run", yards: 5, outcome: "on", player: "p", passer: null, complete: false, sack: false, away: 0, home: 0, ...over
});

describe("what a snap looks like in the stadium", () => {
  it("puts the ball on the same yard as the flat field, with the away team moving right", () => {
    expect(snapMotion(play({}), 0)).toMatchObject({ kind: "run", direction: 1, from: -10, to: -5, firstDown: 0 });
    expect(snapMotion(play({ ball: "home" }), 0)).toMatchObject({ direction: -1, from: 10, to: 5, firstDown: 0 });
  });

  it("carries a touchdown into the end zone and never past its back line", () => {
    const m = snapMotion(play({ toGoal: 8, distance: 8, yards: 8, outcome: "touchdown" }), 3);
    expect(m.to).toBeGreaterThan(50);
    expect(m.to).toBeLessThan(60);
    expect(m.scores).toBe(true);
    expect(m.firstDown).toBeNull();
  });

  it.each([
    [{ kind: "pass", complete: true }, "catch"],
    [{ kind: "pass", complete: false }, "incomplete"],
    [{ kind: "pass", complete: false, outcome: "turnover" }, "interception"],
    [{ kind: "pass", sack: true, yards: -7 }, "sack"],
    [{ kind: "field_goal", outcome: "field_goal" }, "good"],
    [{ kind: "field_goal", outcome: "missed_field_goal" }, "missed"],
    [{ kind: "punt", outcome: "punt" }, "punt"],
    [{ kind: "kneel" }, "still"],
    [{ kind: "spike" }, "still"],
    [{ kind: "penalty" }, "still"]
  ] as const)("%j is drawn as %s", (over, kind) => {
    expect(snapMotion(play(over as Partial<Play>), 0).kind).toBe(kind);
  });

  it("is the same every time it is replayed", () => {
    expect(snapMotion(play({}), 7)).toEqual(snapMotion(play({}), 7));
    expect(snapMotion(play({}), 7).lane).not.toBe(snapMotion(play({}), 8).lane);
  });
});
