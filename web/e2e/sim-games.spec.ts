import AxeBuilder from "@axe-core/playwright";
import { expect, type Page, test } from "@playwright/test";
import { SCHEMES, WIDTHS } from "./helpers";

/** The public simulated games screen on the simulator fixture, whose players and plays are invented. */
const GAME = "/games/2024_15_LA_SF";
const SIM = `${GAME}/sim`;

async function audit(page: Page) {
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  expect(overflow, "scrolls sideways").toBeLessThanOrEqual(0);
  const { violations } = await new AxeBuilder({ page }).withTags(["wcag2a", "wcag2aa", "wcag21aa", "best-practice"]).analyze();
  expect(violations.map((v) => `${v.id}: ${v.nodes[0]?.html.slice(0, 120)}`)).toEqual([]);
}
const snap = async (page: Page) => Number(/Snap (\d+) of/.exec((await page.getByText(/Snap \d+ of \d+/).first().textContent()) ?? "")![1]);

test.describe("simulated games @sim", () => {
  test.skip(Boolean(process.env.E2E_SIM_BUNDLE), "reads the committed fixture's games");

  for (const colorScheme of SCHEMES) {
    for (const width of WIDTHS) {
      test.describe(`${colorScheme} ${width}px`, () => {
        test.use({ colorScheme, viewport: { width, height: 900 } });
        test("no accessibility violations and no sideways scroll, lists closed and open", async ({ page }) => {
          await page.goto(SIM);
          await audit(page);
          for (const d of await page.locator("main details > summary").all()) await d.click();
          await audit(page);
        });
      });
    }
  }

  test("the game page leads here, and nothing moves until it is asked to", async ({ page }) => {
    await page.goto(GAME);
    await page.getByRole("link", { name: "Open the simulated games" }).click();
    await expect(page).toHaveURL(new RegExp(`${SIM}$`));
    expect(await snap(page)).toBe(1);
    await page.waitForTimeout(1500);
    expect(await snap(page)).toBe(1);
  });

  test("steps, plays, pauses and jumps", async ({ page }) => {
    await page.goto(SIM);
    await page.getByRole("button", { name: "Next", exact: true }).click();
    expect(await snap(page)).toBe(2);
    await page.getByRole("button", { name: "Play", exact: true }).click();
    await expect.poll(() => snap(page), { timeout: 15_000 }).toBeGreaterThan(3);
    await page.getByRole("button", { name: "Pause" }).click();
    const at = await snap(page);
    await page.waitForTimeout(1500);
    expect(await snap(page)).toBe(at);
  });

  test("another game keeps the page and changes the score line", async ({ page }) => {
    await page.goto(SIM);
    const first = await page.locator("#replay").textContent();
    await page.getByRole("link", { name: "Next game" }).click();
    await expect(page.locator("#replay")).not.toHaveText(first ?? "");
    expect(await snap(page)).toBe(1);
  });

  test("the chance answers the score and time asked, without JavaScript too", async ({ browser }) => {
    const context = await browser.newContext({ javaScriptEnabled: false });
    const page = await context.newPage();
    await page.goto(SIM);
    await page.getByLabel("Los Angeles Rams points").fill("28");
    await page.getByLabel("San Francisco 49ers points").fill("7");
    await page.getByRole("combobox", { name: /^Quarter/ }).selectOption("4");
    await page.getByLabel("Minutes left in it").fill("2");
    await page.getByRole("button", { name: "Show the chance" }).click();
    await expect(page.locator('[data-sim="chance"]')).toContainText("at LA 28, SF 7 with 2:00 left in the 4th quarter");
    const sf = Number(/SF (\d+)%/.exec((await page.locator('[data-sim="chance"]').textContent()) ?? "")![1]);
    expect(sf).toBeLessThan(5);
    await context.close();
  });

  test("no price, pick or stake is shown", async ({ page }) => {
    await page.goto(SIM);
    expect(await page.locator("main").innerText()).not.toMatch(/(?<!\w)[+−-]\d{3,4}\b|\bstake\b|\bbet\b|\bodds\b|\bpayout\b|\bfair price\b/i);
  });
});
