/**
 * Publix product search scraper using Playwright.
 *
 * Publix.com is a Vue.js SPA that requires JavaScript execution to render
 * product search results. A store must be selected before products will
 * render (otherwise the page shows skeleton placeholders indefinitely).
 *
 * The scraper first selects a Publix store via the /locations page using
 * a configurable zip code (default: 33027, Miramar FL). Then it searches
 * for ingredients in parallel across multiple browser tabs that share the
 * same store cookie.
 *
 * Usage:
 *   node scripts/scrape-publix.mjs '["chicken breast", "olive oil", "cumin"]'
 *   node scripts/scrape-publix.mjs '["chicken breast"]' 33139
 *   echo '["chicken breast"]' | node scripts/scrape-publix.mjs --stdin
 *   echo '["chicken breast"]' | node scripts/scrape-publix.mjs --stdin 33139
 *   echo '["chicken breast"]' | node scripts/scrape-publix.mjs --stdin 33027 --concurrency 5
 *
 * Outputs a JSON array of results to stdout.
 */

import { chromium } from "playwright";
import { readFileSync } from "fs";

const useStdin = process.argv.includes("--stdin");
const concurrencyFlagIdx = process.argv.indexOf("--concurrency");
const concurrency = Math.min(
  5,
  Math.max(1, concurrencyFlagIdx !== -1 ? parseInt(process.argv[concurrencyFlagIdx + 1], 10) || 3 : 3)
);
let ingredientsArg;
let storeZip;

if (useStdin) {
  // Read JSON from stdin to avoid shell quoting issues with double-quotes.
  ingredientsArg = readFileSync(0, "utf-8").trim();
  const args = process.argv.slice(2).filter((a) => a !== "--stdin" && a !== "--concurrency" && a !== String(concurrency));
  storeZip = args[0] || "33027";
} else {
  ingredientsArg = process.argv[2];
  const args = process.argv.slice(3).filter((a) => a !== "--concurrency" && a !== String(concurrency));
  storeZip = args[0] || "33027";
}

if (!ingredientsArg) {
  process.stderr.write(
    "Usage: node scrape-publix.mjs '<JSON array of ingredients>' [zip_code]\n" +
      "       echo '<JSON array>' | node scrape-publix.mjs --stdin [zip_code]\n"
  );
  process.exit(1);
}

let ingredients;
try {
  ingredients = JSON.parse(ingredientsArg);
  if (!Array.isArray(ingredients) || ingredients.length === 0) {
    throw new Error("Input must be a non-empty JSON array of strings.");
  }
} catch (err) {
  process.stderr.write(`Failed to parse ingredients JSON: ${err.message}\n`);
  process.exit(1);
}

const results = [];

let browser;
try {
  browser = await chromium.launch({ headless: true });
} catch (err) {
  process.stderr.write(`Failed to launch browser: ${err.message}\n`);
  process.exit(1);
}

const context = await browser.newContext({
  userAgent:
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
    "(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36",
  viewport: { width: 1280, height: 720 },
});

const page = await context.newPage();
const searchSelector = '[data-qa-automation="product-search-input"]';
const prodTitleSelector = '[data-qa-automation="prod-title"] a';

// Select a Publix store so that product data actually renders.
// Without a store, the site shows skeleton placeholders indefinitely.
let storeSelected = false;
try {
  await page.goto("https://www.publix.com/locations", {
    timeout: 45000,
    waitUntil: "domcontentloaded",
  });
  await page.waitForTimeout(5000);

  const locationInput = page.locator(
    '[data-qa-automation="locations-search-input"]'
  );
  await locationInput.click();
  await locationInput.fill(storeZip);
  await page.waitForTimeout(500);
  await page.keyboard.press("Enter");
  await page.waitForTimeout(5000);

  await page
    .locator('button:has-text("Choose store")')
    .first()
    .click({ force: true });
  await page.waitForTimeout(3000);
  storeSelected = true;
  process.stderr.write(`Store selected for zip ${storeZip}\n`);
} catch (err) {
  process.stderr.write(
    `Warning: could not select store (${err.message}). Products may not load.\n`
  );
}

// Navigate to Publix homepage and wait for search to be ready
try {
  await page.goto("https://www.publix.com", {
    timeout: 45000,
    waitUntil: "domcontentloaded",
  });
  await page
    .locator(searchSelector)
    .first()
    .waitFor({ timeout: 15000 })
    .catch(() => {});
  await page.waitForTimeout(5000);
} catch (err) {
  process.stderr.write(`Failed to load publix.com: ${err.message}\n`);
  for (const raw of ingredients) {
    const ingredient = raw.toString().trim();
    if (!ingredient) continue;
    results.push({
      ingredient,
      productName: "",
      price: "",
      url: `https://www.publix.com/search?query=${encodeURIComponent(ingredient)}`,
      status: "manual_lookup_needed",
    });
  }
  console.log(JSON.stringify(results, null, 2));
  await browser.close();
  process.exit(0);
}

// Search for a single ingredient on a given page. Returns a result object.
async function searchIngredient(workerPage, ingredient) {
  const searchUrl = `https://www.publix.com/search?query=${encodeURIComponent(ingredient)}`;
  const placeholder = {
    ingredient,
    productName: "",
    price: "",
    url: searchUrl,
    status: "manual_lookup_needed",
  };

  let product = null;

  // Try up to 2 attempts (first may fail if page is still initializing)
  for (let attempt = 0; attempt < 2 && !product; attempt++) {
    try {
      // Navigate to homepage for each search so the inline search works
      // correctly with relevant results.
      if (attempt > 0 || !workerPage.url().startsWith("https://www.publix.com")) {
        await workerPage.goto("https://www.publix.com", {
          timeout: 30000,
          waitUntil: "domcontentloaded",
        });
        await workerPage
          .locator(searchSelector)
          .first()
          .waitFor({ timeout: 10000 })
          .catch(() => {});
        await workerPage.waitForTimeout(4000);
      }

      // Clear and fill the search input
      const searchInput = workerPage.locator(searchSelector).first();
      await searchInput.click({ force: true });
      await searchInput.fill("");
      await workerPage.waitForTimeout(300);
      await searchInput.fill(ingredient);
      await workerPage.waitForTimeout(500);

      // Press Enter — may trigger navigation or render inline.
      await Promise.all([
        workerPage
          .waitForNavigation({ timeout: 15000 })
          .catch(() => {}),
        workerPage.keyboard.press("Enter"),
      ]);

      try {
        await workerPage.waitForLoadState("domcontentloaded", { timeout: 10000 });
      } catch {
        // Ignore - page may not navigate
      }

      // Wait for product tiles to appear
      await workerPage
        .locator(prodTitleSelector)
        .first()
        .waitFor({ timeout: 20000 })
        .catch(() => {});
      await workerPage.waitForTimeout(2000);

      // Extract the first matching product
      product = await workerPage.evaluate(() => {
        const titles = document.querySelectorAll(
          '[data-qa-automation="prod-title"] a'
        );
        if (titles.length === 0) return null;

        const items = Array.from(titles)
          .slice(0, 10)
          .map((a) => {
            const card = a.closest(".content-wrapper");
            let price = "";
            if (card) {
              // Try the dedicated price link first
              const priceEl = card.querySelector("a.price");
              if (priceEl) {
                price = priceEl.textContent.trim();
              }
              // Fall back to regex on the card text
              if (!price) {
                const priceMatch = card.innerText.match(
                  /\$\s*(\d+\.\d{2}(?:\/\w+)?)/
                );
                if (priceMatch) price = `$${priceMatch[1]}`;
              }
            }
            return {
              name: a.textContent.trim(),
              href: a.href || "",
              price,
            };
          })
          .filter((item) => item.name.length >= 3);

        return items[0] || null;
      });
    } catch {
      // Retry on next attempt
    }
  }

  if (product && product.name) {
    return {
      ingredient,
      productName: product.name,
      price: product.price,
      url: product.href || searchUrl,
      status: "found",
    };
  }
  return placeholder;
}

// Create worker pages and initialize them on the Publix homepage.
const numWorkers = Math.min(concurrency, ingredients.length);
process.stderr.write(`Launching ${numWorkers} parallel worker(s) for ${ingredients.length} ingredient(s)\n`);

const workerPages = [];
for (let i = 0; i < numWorkers; i++) {
  const wp = await context.newPage();
  try {
    await wp.goto("https://www.publix.com", {
      timeout: 30000,
      waitUntil: "domcontentloaded",
    });
    await wp
      .locator(searchSelector)
      .first()
      .waitFor({ timeout: 10000 })
      .catch(() => {});
    await wp.waitForTimeout(3000);
  } catch {
    // Worker will retry navigation during its first search
  }
  workerPages.push(wp);
}

// Close the store-selection page — no longer needed.
await page.close();

// Queue-based worker pool: each worker pulls the next ingredient when done.
let nextIndex = 0;
const resultSlots = new Array(ingredients.length);

async function worker(workerPage) {
  while (true) {
    const idx = nextIndex++;
    if (idx >= ingredients.length) break;

    const ingredient = ingredients[idx].toString().trim();
    if (!ingredient) {
      resultSlots[idx] = null;
      continue;
    }

    resultSlots[idx] = await searchIngredient(workerPage, ingredient);

    // Polite delay between searches on this worker
    await new Promise((r) => setTimeout(r, 1500));
  }
}

await Promise.all(workerPages.map((wp) => worker(wp)));

// Collect results in original order, filtering out nulls (empty ingredient strings).
for (const slot of resultSlots) {
  if (slot) results.push(slot);
}

// Cleanup
for (const wp of workerPages) {
  await wp.close().catch(() => {});
}
await browser.close();

// Output JSON to stdout
console.log(JSON.stringify(results, null, 2));
