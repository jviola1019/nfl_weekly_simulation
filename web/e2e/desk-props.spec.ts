import AxeBuilder from "@axe-core/playwright";
import { expect, type Page, test } from "@playwright/test";
import { SCHEMES, signIn, SIM_BUNDLE, WIDTHS } from "./helpers";

/**
 * The desk's Prices and Simulations screens on the simulator fixture, whose players, books and
 * prices are invented (scripts/write_sim_fixture.R). On a real run (E2E_SIM_BUNDLE) the same tests
 * read that run's own players, and expect the message a run without sportsbook prices shows.
 */
const DESK = ["/desk/prices", "/desk/sims"];

async function audit(page: Page, path: string) {
  await page.goto(path);
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  expect(overflow, `${path} scrolls sideways`).toBeLessThanOrEqual(0);
  const { violations } = await new AxeBuilder({ page }).withTags(["wcag2a", "wcag2aa", "wcag21aa", "best-practice"]).analyze();
  expect(violations.map((v) => `${v.id}: ${v.nodes[0]?.html.slice(0, 120)}`), path).toEqual([]);
}

for (const path of DESK) {
  test(`anonymous ${path} redirects to /login`, async ({ page }) => {
    const res = await page.request.get(path, { maxRedirects: 0 });
    expect([302, 303, 307, 308]).toContain(res.status());
    expect(res.headers()["location"]).toMatch(/\/login$/);
  });
}

for (const colorScheme of SCHEMES) {
  for (const width of WIDTHS) {
    test.describe(`${colorScheme} ${width}px @sim`, () => {
      test.use({ colorScheme, viewport: { width, height: 900 } });
      test("axe and overflow on the desk's Prices and Simulations", async ({ page }) => {
        test.setTimeout(90_000);
        await signIn(page);
        for (const path of DESK) await audit(page, path);
      });
    });
  }
}

test("Prices compares only the chosen books @sim", async ({ page }) => {
  await signIn(page);
  await page.getByRole("link", { name: "Prices" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Prices" })).toBeVisible();
  if (SIM_BUNDLE) {
    await expect(page.getByText("No prices in this run")).toBeVisible();
    await expect(page.locator("[data-desk=best-prices]")).toHaveCount(0);
    return;
  }
  const best = page.locator("[data-desk=best-prices]");
  await expect(best.locator("li")).toHaveCount(10);
  await page.getByLabel("Fixture Book A").uncheck();
  await page.getByLabel("Fixture Book B").uncheck();
  await page.getByRole("button", { name: "Compare these" }).click();
  await expect(page).toHaveURL(/book=fixture_book_c$/);
  await expect(best).not.toContainText("Fixture Book A");
  await expect(best).not.toContainText("Fixture Book B");
  await expect(best).toContainText("Fixture Book C");
  await expect(page.locator("[data-desk=book-report] tbody tr")).toHaveCount(3);
});

test("Simulations sorts by a player's line and steps through whole games by keyboard @sim", async ({ page }) => {
  await signIn(page);
  await page.getByRole("link", { name: "Simulations" }).click();
  const label = SIM_BUNDLE
    ? (await page.getByLabel("Sort by").locator("option").allInnerTexts()).find((t) => / over [\d.]+ passing yards$/.test(t))!
    : "Fixture Passer LA over 231.5 passing yards";
  await page.getByLabel("Sort by").selectOption({ label });
  await page.getByRole("button", { name: "Sort" }).click();
  const share = await page.locator("[data-desk=share] strong").innerText();
  const blue = await page.locator("[data-wall] rect[data-over=true]").count();
  const games = SIM_BUNDLE ? await page.locator("[data-wall] rect[data-over]").count() : 120;
  expect(share).toBe(`${Math.round((100 * blue) / games)}%`);
  const before = await page.locator("[data-desk=score]").innerText();
  await page.getByRole("link", { name: "Next game" }).focus();
  await page.keyboard.press("Enter");
  await expect(page).toHaveURL(/sim=\d+/);
  await expect(page.locator("[data-desk=box]")).toHaveCount(2);
  expect(await page.locator("[data-desk=score]").innerText()).not.toBe("");
  expect(before).toMatch(SIM_BUNDLE ? /^\D+ \d+, .+ \d+$/ : /^Los Angeles Rams \d+, San Francisco 49ers \d+$/);
});
