import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import { DriveStrip, type DriveStripProps } from "./DriveStrip";

const props: DriveStripProps = {
  label: "Josh Allen 240+ passing yards",
  teamId: "BUF",
  opponentId: "DEN",
  drive: { target: 240, side: "over", current: 122, down: 3, final: false, unit: ["yard", "yards"] },
  chance: 0.54,
  even: { value: 185, by: "the end of the 3rd" },
  projected: 246
};
const html = (p: Partial<DriveStripProps> = {}) => renderToStaticMarkup(<DriveStrip {...props} {...p} />);

describe("DriveStrip", () => {
  it("says everything it draws, so nothing depends on colour", () => {
    expect(html()).toContain(
      'aria-label="Josh Allen 240+ passing yards. 3rd and 118. Now 122. Even at 185 by the end of the 3rd. Projected 246."'
    );
  });
  it("draws one marker for now, one for the even mark and one for the projection", () => {
    const out = html();
    expect(out.match(/data-marker="/g)).toHaveLength(3);
    expect(out).toMatch(/data-marker="now"[^>]*left:50\.8/);
    expect(out).toContain("var(--field-actual)");
    expect(out).toContain("var(--field-model)");
    expect(out).toContain("var(--field-market)");
  });
  it("leaves out a marker it has no number for", () => {
    const out = html({ even: null, projected: null });
    expect(out.match(/data-marker="/g)).toHaveLength(1);
    expect(out).not.toContain("Projected");
  });
  it("shows the result in words once decided, and no chance", () => {
    const out = html({ drive: { ...props.drive, current: 251 } });
    expect(out).toContain("Hit");
    expect(out).toContain("Reached, 251");
    expect(out).not.toContain("54%");
  });
});
