# Publix Agent

A skill-based AI agent that turns a food request into a complete recipe with
Publix.com shopping links — all in one automated pipeline.

---

## How It Works

The agent orchestrates a 4-step workflow:

```
User says "I want tacos"
        │
        ▼
Step 1: GUI Clarification
  └─ Show-FoodClarificationUI.ps1
  └─ Asks: protein, servings, spice, diet, base type, notes
  └─ Outputs: JSON preferences
        │
        ▼
Step 2: Recipe Generation (Claude)
  └─ Reads clarification JSON
  └─ Generates complete recipe with quantities
  └─ Outputs: structured recipe JSON
        │
        ▼
Step 3: Publix Ingredient Scraping
  └─ Get-PublixIngredients.ps1
  └─ Searches publix.com for each ingredient
  └─ Outputs: JSON array with product names, prices, URLs
        │
        ▼
Step 4: HTML Recipe File Output
  └─ Save-RecipeHTML.ps1
  └─ Combines recipe + Publix data
  └─ Saves: recipes/RecipeName-YYYYMMDD-HHmmss.html
```

---

## Project Structure

```
publix-agent/
├── .claude/
│   └── skills/
│       └── publix-agent.md           # Agent skill definition & workflow
├── README.md                         # This file
├── scripts/
│   ├── Show-FoodClarificationUI.ps1  # Step 1: Windows Forms GUI
│   ├── Get-PublixIngredients.ps1     # Step 3: Publix web scraper
│   └── Save-RecipeHTML.ps1           # Step 4: HTML file generator
└── recipes/
    └── (generated HTML recipe files)
```

---

## Prerequisites

- **Windows** (required for the GUI script — Windows Forms)
- **PowerShell 5.1+** or **PowerShell 7+**
- **Internet access** for Publix.com scraping
- **Claude Code** with the `publix-agent` skill loaded (for full AI orchestration)

---

## Running the Full Agent

Simply tell Claude:

> "I want to make tacos"
> "Make me a pasta recipe"
> "I need ingredients for chicken stir fry"

Claude will detect the trigger phrases defined in `.claude/skills/publix-agent.md`
and run the complete workflow automatically.

---

## Running Scripts Manually

### Step 1 — Clarification UI

The UI script is a generic form renderer — questions are passed in as JSON.
When run via Claude, the agent generates food-specific questions at runtime.
To run manually, supply your own questions:

```powershell
cd C:\Coding\publix-agent

# Define questions for tacos
$questions = @'
[
  {"key":"Protein","label":"Protein Choice","type":"dropdown","options":["Chicken","Beef","Carnitas","Shrimp","Tofu"]},
  {"key":"Servings","label":"Servings","type":"dropdown","options":["1","2","4","6","8"],"default":"4"},
  {"key":"SpiceLevel","label":"Spice Level","type":"dropdown","options":["Mild","Medium","Hot","Extra Hot"],"default":"Medium"},
  {"key":"TortillaType","label":"Tortilla Type","type":"dropdown","options":["Flour","Corn","Whole Wheat"]},
  {"key":"DietaryRestrictions","label":"Dietary Restrictions","type":"checkboxes","options":["Gluten-Free","Dairy-Free","Vegetarian","Vegan","None"],"default":"None"},
  {"key":"AdditionalNotes","label":"Additional Notes","type":"text","default":"e.g., extra lime, no cilantro"}
]
'@

$json = & .\scripts\Show-FoodClarificationUI.ps1 -Food "tacos" -QuestionsJson $questions

# View the output
$json | ConvertFrom-Json | Format-List
```

Expected output:
```json
{
  "Food": "tacos",
  "Protein": "Chicken",
  "Servings": "4",
  "SpiceLevel": "Medium",
  "TortillaType": "Flour",
  "DietaryRestrictions": ["None"],
  "AdditionalNotes": ""
}
```

### Step 3 — Publix Ingredient Scraper

```powershell
$ingredients = '["chicken breast", "cumin", "lime juice", "flour tortillas"]'
$results = & .\scripts\Get-PublixIngredients.ps1 -IngredientsJson $ingredients

# View results
$results | ConvertFrom-Json | Format-Table ingredient, productName, price, status
```

### Step 4 — HTML Recipe Generator

```powershell
# Assumes you have $recipeJson and $publixResults from prior steps
$outputPath = & .\scripts\Save-RecipeHTML.ps1 `
    -RecipeJson $recipeJson `
    -IngredientsJson $publixResults `
    -OutputFolder ".\recipes"

# Open the recipe in your browser
Start-Process $outputPath
```

---

## Dynamic Questions

There is no hardcoded list of supported foods. When Claude runs the agent, it
generates tailored clarification questions at runtime for **any** dish — whether
it's tacos, Thai green curry, shakshuka, or beef Wellington. The UI script is a
generic form renderer that accepts three control types:

| Type | Renders as |
|------|------------|
| `dropdown` | Single-select combo box |
| `checkboxes` | Multi-select checkboxes |
| `text` | Free-text multiline input |

Claude decides which questions to ask and what options to show based on the
specific food. This means the agent works with any cuisine or dish without
needing code changes.

---

## HTML Recipe Output

Generated files are saved to the `recipes/` folder as:
```
recipes/Chicken-Street-Tacos-20241215-143022.html
```

Each file is fully self-contained (no external dependencies) and includes:
- Recipe title, description, and timing
- Ingredient table with **"Buy at Publix"** links and prices
- Yellow warning badges for ingredients not found
- Numbered step-by-step instructions
- Pro tips section
- Publix green color scheme (`#006f3c`)

---

## Scraper Notes

The Publix scraper uses realistic browser headers and a 1-second delay between
requests to be polite to the server. Due to Publix.com's dynamic JavaScript
rendering, some items may return `"manual_lookup_needed"` — in that case a
direct search link is provided so you can find the item yourself.

---

## Troubleshooting

| Issue | Solution |
|-------|----------|
| GUI doesn't appear | Ensure you're on Windows with .NET Framework available |
| Scraper returns all manual lookups | Publix may be rate-limiting; wait a minute and retry |
| HTML file not opening | Check that the `recipes/` folder is writable |
| Script execution blocked | Run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` |
