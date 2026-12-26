import { describe, expect, it } from "vitest";
import { clockText, describePlay, drives, endSpot, lineToGain, situation, spot } from "./simGames";
import { parsePlays } from "./parsePlays";

const rows = [
  // away drive: run 6, pass 69 touchdown
  [1, 900, 0, 1, 10, 75, 0, 6, 0, "r1", null, 0, 0, 0],
  [1, 865, 0, 2, 4, 69, 1, 69, 1, "w1", "q1", 1, 7, 0],
  // home drive: sack, incomplete, punt
  [1, 850, 1, 1, 10, 75, 1, -7, 0, null, "q2", 2, 7, 0],
  [1, 815, 1, 2, 17, 82, 1, 0, 0, null, "q2", 0, 7, 0],
  [1, 808, 1, 3, 17, 82, 2, 0, 4, null, null, 0, 7, 0],
  // away: field goal at the end of the half
  [2, 4, 0, 4, 2, 20, 3, 0, 2, null, null, 0, 10, 0]
];
const plays = parsePlays(rows)!;
const name = (id: string) => ({ r1: "R One", w1: "W One", q1: "Q One", q2: "Q Two" })[id] ?? id;

describe("a simulated game's plays", () => {
  it("reads the stored rows, and refuses the whole game when one is wrong", () => {
    expect(plays).toHaveLength(6);
    expect(plays[1]).toMatchObject({ ball: "away", kind: "pass", complete: true, outcome: "touchdown", away: 7, home: 0 });
    expect(parsePlays([...rows, [1, 2, 3]])).toBeNull();
    expect(parsePlays([])).toBeNull();
    expect(parsePlays([[1, 900, 0, 5, 10, 75, 0, 6, 0, null, null, 0, 0, 0]])).toBeNull();
  });

  it("puts the away team on the left moving right and the home team the other way", () => {
    expect(spot(plays[0]!)).toBe(25);
    expect(endSpot(plays[0]!)).toBe(31);
    expect(lineToGain(plays[0]!)).toBe(35);
    expect(endSpot(plays[1]!)).toBe(100);
    expect(spot(plays[2]!)).toBe(75);
    expect(endSpot(plays[2]!)).toBe(82);
    expect(lineToGain(plays[2]!)).toBe(65);
  });

  it("splits the game into drives with their yards and result", () => {
    expect(drives(plays).map((d) => [d.ball, d.first, d.count, d.yards, d.outcome])).toEqual([
      ["away", 0, 2, 75, "touchdown"], ["home", 2, 3, -7, "punt"], ["away", 5, 1, 0, "field_goal"]
    ]);
  });

  it("says each snap in one sentence", () => {
    expect(plays.map((p) => describePlay(p, name))).toEqual([
      "R One runs for 6 yards.", "Q One to W One for 69 yards, touchdown.", "Q Two is sacked for a loss of 7.", "Q Two throws incomplete.", "Punt.", "Field goal from 38 yards is good."
    ]);
    expect(describePlay({ ...plays[1]!, complete: false, outcome: "turnover", yards: 0 }, name)).toBe("Q One is intercepted.");
    expect(describePlay({ ...plays[0]!, player: null, outcome: "turnover", yards: 0 }, name)).toBe("A teammate runs for no gain, fumble lost.");
  });

  it("names the spot from the nearer goal line", () => {
    expect(situation(plays[0]!, "LA", "SEA")).toBe("1st and 10 at LA 25");
    expect(situation(plays[5]!, "LA", "SEA")).toBe("4th and 2 at SEA 20");
    expect(situation({ ...plays[0]!, toGoal: 8, distance: 8 }, "LA", "SEA")).toBe("1st and goal at SEA 8");
    expect(clockText(plays[1]!)).toBe("Q1 14:25");
    expect(clockText({ quarter: 5, seconds: 61 })).toBe("Overtime 1:01");
  });
});
