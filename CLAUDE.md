# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Project Is

A Claude Code skill (`publix-agent`) that turns a natural language food request into a complete recipe with Publix.com shopping links. The skill is defined in `.claude/skills/publix-agent/SKILL.md` and orchestrates a 4-step pipeline: GUI clarification -> recipe generation -> Publix scraping -> HTML output.

## Architecture

The project has no build step. It consists of a Claude Code skill definition and three PowerShell scripts + one Node.js scraper:

1. **Show-FoodClarificationUI.ps1** - Generic Windows Forms GUI renderer. Accepts `-Food` (display name) and `-QuestionsJson` (JSON array of question objects). Claude generates the questions dynamically per dish at runtime. Outputs JSON to stdout.

2. **Save-RecipeHTML.ps1** - Takes `-RecipeJson` (structured recipe) and `-IngredientsJson` (Publix scraper results) and `-OutputFolder`. Produces a self-contained HTML file with inline CSS (Publix green `#006f3c` theme). Output files go to `recipes/`.

3. **Get-PublixIngredients.ps1** - Wrapper that takes `-IngredientsJson` (JSON array of ingredient name strings). Calls `scrape-publix.mjs` via Node.js if available; falls back to generating manual search URLs.

4. **scrape-publix.mjs** - Playwright-based headless Chromium scraper. First selects a store via zip code (default `32801`), then searches each ingredient on publix.com. Reads input via `--stdin` flag or CLI arg. Outputs JSON array to stdout.

## Running Scripts

All scripts must be run via PowerShell. When invoking from Claude Code (bash shell), **always write a temp `.ps1` file and run it with `powershell -ExecutionPolicy Bypass -File`** — do NOT use `powershell -Command "..."` with inline `$` variables, as quotes and dollar signs break.

```bash
# Pattern for all script invocations:
cat > /tmp/my-script.ps1 << 'PS1'
$var = @'
<JSON here>
'@
& scripts/SomeScript.ps1 -Param $var
PS1
powershell -ExecutionPolicy Bypass -File /tmp/my-script.ps1
```

## Dependencies

- **Windows** required (Windows Forms GUI)
- **PowerShell 5.1+**
- **Node.js** + `playwright` npm package (for Publix scraping; falls back gracefully if unavailable)
- Playwright browsers installed: `npx playwright install chromium`

## Key Conventions

- The GUI script (`Show-FoodClarificationUI.ps1`) is a generic form renderer — it has no hardcoded food knowledge. Claude generates tailored questions per dish.
- Question types: `dropdown` (single-select), `checkboxes` (multi-select), `text` (free-form)
- Recipe JSON must include: `name`, `description`, `prepTime`, `cookTime`, `totalTime`, `servings`, `ingredients` (array of `{quantity, item}`), `instructions` (string array), `tips` (string array)
- Publix scraper results have status: `found`, `not_found`, or `manual_lookup_needed`
- HTML output files are named `RecipeName-YYYYMMDD-HHmmss.html` in `recipes/`
- The scraper uses a 1.5s polite delay between searches and requires a store to be selected first (zip-based)
