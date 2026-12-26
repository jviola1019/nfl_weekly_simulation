import AxeBuilder from "@axe-core/playwright";
import { expect, test } from "@playwright/test";

/** The 3D view of a simulated game on the fixture. Headless Chromium draws it in software, so these check behaviour, not speed. */
const SIM = "/games/2024_15_LA_SF/sim";
test.use({ launchOptions: { args: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader"] } });

test.describe("3D replay @sim", () => {
  test.skip(Boolean(process.env.E2E_SIM_BUNDLE), "reads the committed fixture's games");
  test.setTimeout(120_000);

  test("nothing of it loads until it is opened, and it does not start by itself", async ({ page }) => {
    const asked: string[] = [];
    let scripts = 0;
    page.on("request", (r) => {
      if (r.url().endsWith("models.bin")) asked.push(r.url());
      if (r.resourceType() === "script") scripts++;
    });
    await page.goto(SIM, { waitUntil: "networkidle" });
    expect(asked).toEqual([]);
    const before = scripts;
    await page.getByRole("button", { name: "Watch in 3D" }).click();
    await expect(page.locator('[data-replay="stadium"]')).toHaveAttribute("data-ready", "true", { timeout: 60_000 });
    expect(asked).toHaveLength(1);
    expect(scripts).toBeGreaterThan(before);
    await page.waitForTimeout(2000);
    await expect(page.getByText(/Snap 1 of/)).toBeVisible();
    await expect(page.getByText("Where each player runs is illustration.")).toBeVisible();
  });

  test("plays on from snap to snap, changes camera, and goes back to the flat field", async ({ page }) => {
    await page.goto(SIM);
    await page.getByRole("button", { name: "Watch in 3D" }).click();
    await expect(page.locator('[data-replay="stadium"]')).toHaveAttribute("data-ready", "true", { timeout: 60_000 });
    await page.getByRole("button", { name: "Play", exact: true }).click();
    await expect(page.getByText(/Snap [2-9] of/)).toBeVisible({ timeout: 60_000 });
    await page.getByRole("button", { name: "Pause" }).click();
    await page.getByRole("button", { name: "High" }).click();
    await expect(page.getByRole("button", { name: "High" })).toHaveAttribute("aria-pressed", "true");
    const { violations } = await new AxeBuilder({ page }).withTags(["wcag2a", "wcag2aa", "wcag21aa", "best-practice"]).analyze();
    expect(violations.map((v) => v.id)).toEqual([]);
    await page.getByRole("button", { name: "Flat field" }).click();
    await expect(page.locator('[data-replay="field"]')).toBeVisible();
  });

  test("plays on after a single step has finished", async ({ page }) => {
    await page.goto(SIM);
    await page.getByRole("button", { name: "Watch in 3D" }).click();
    await expect(page.locator('[data-replay="stadium"]')).toHaveAttribute("data-ready", "true", { timeout: 60_000 });
    await page.getByRole("button", { name: "Next", exact: true }).click();
    await expect(page.getByText(/Snap 2 of/)).toBeVisible();
    await page.waitForTimeout(8000);      // the step is over and nothing has moved on
    await expect(page.getByText(/Snap 2 of/)).toBeVisible();
    await page.getByRole("button", { name: "Play", exact: true }).click();
    await expect(page.getByText(/Snap [3-9] of/)).toBeVisible({ timeout: 60_000 });
  });

  test("readers who ask for less motion get the flat field only", async ({ browser }) => {
    const context = await browser.newContext({ reducedMotion: "reduce" });
    const page = await context.newPage();
    await page.goto(SIM, { waitUntil: "networkidle" });
    await expect(page.getByRole("button", { name: "Next", exact: true })).toBeEnabled();
    await expect(page.getByRole("button", { name: "Watch in 3D" })).toHaveCount(0);
    await context.close();
  });

  test("a browser that cannot draw it says so and keeps the flat field", async ({ page }) => {
    await page.route("**/replay/models.bin", (route) => route.fulfill({ status: 404 }));
    await page.goto(SIM);
    await page.getByRole("button", { name: "Watch in 3D" }).click();
    await expect(page.getByText("This browser could not draw the 3D view, so the flat field is shown.")).toBeVisible({ timeout: 60_000 });
    await expect(page.locator('[data-replay="field"]')).toBeVisible();
  });
});
