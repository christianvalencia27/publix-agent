---
name: publix-agent
description: >
  Triggers when the user says they want to eat something, cook something,
  make a recipe, need ingredients, or asks what to make for dinner.
  Orchestrates a 4-step workflow: clarify → recipe → scrape → output.
triggers:
  - "I want to eat"
  - "I want to cook"
  - "I want to make"
  - "make a recipe"
  - "need ingredients"
  - "what should I make"
  - "I'm hungry"
  - "cook something"
  - "dinner ideas"
  - "recipe for"
  - "how do I make"
version: "1.0.0"
author: publix-agent
---

# Publix Agent — Skill Workflow

This skill turns a simple food request into a complete, actionable recipe with
Publix.com shopping links — all in one automated pipeline.

---

## Overview

When triggered, Claude orchestrates four sequential steps:

1. **Clarify** — Launch a GUI to collect meal preferences from the user
2. **Recipe** — Generate a complete, structured recipe from those preferences
3. **Scrape** — Search Publix.com for each ingredient
4. **Output** — Save a beautiful self-contained HTML recipe file

---

## Step 1 — Clarification UI

**Identify the food** from the user's message. Extract the primary dish name
(e.g., "tacos", "pasta", "stir fry", "soup").

**Generate questions dynamically.** The UI script is a generic form renderer —
Claude must produce the questions JSON at runtime based on the food. Think about
what makes sense for the specific dish and generate a JSON array of question
objects.

Each question object has:
- `key` (string) — JSON output key (e.g., `"Protein"`, `"SpiceLevel"`)
- `label` (string) — Display label shown to the user
- `type` (string) — `"dropdown"`, `"checkboxes"`, or `"text"`
- `options` (string[]) — Choices for dropdown/checkboxes (omit for text)
- `default` (string) — Optional default selection or placeholder text

**Guidelines for generating questions:**
- Always include: protein choice, number of servings, dietary restrictions, and an additional notes text field
- Include spice level when the dish is known for spice variation (e.g., tacos, curry, stir fry, chili)
- Include a base/side question tailored to the food (tortilla type for tacos, pasta shape for pasta, bread for sandwiches, rice type for curry, etc.)
- Include any other food-specific questions that would meaningfully affect the recipe (e.g., sauce style for pasta, broth base for soup, cooking method for steak)
- Protein options should be relevant to the dish (e.g., don't offer "pepperoni" for a salad)
- Keep it to 4–7 questions — enough to customize well, not so many it's tedious

**Example questions JSON for tacos:**

```json
[
  {"key":"Protein","label":"Protein Choice","type":"dropdown","options":["Chicken","Beef","Pork (Carnitas)","Shrimp","Fish","Tofu","Black Beans","None"]},
  {"key":"Servings","label":"Number of Servings","type":"dropdown","options":["1","2","4","6","8"],"default":"4"},
  {"key":"SpiceLevel","label":"Spice Level","type":"dropdown","options":["Mild","Medium","Hot","Extra Hot"],"default":"Medium"},
  {"key":"TortillaType","label":"Tortilla Type","type":"dropdown","options":["Flour","Corn","Whole Wheat","Lettuce Wrap"]},
  {"key":"DietaryRestrictions","label":"Dietary Restrictions (select all that apply)","type":"checkboxes","options":["Gluten-Free","Dairy-Free","Vegetarian","Vegan","Nut-Free","None"],"default":"None"},
  {"key":"AdditionalNotes","label":"Additional Customization","type":"text","default":"e.g., extra garlic, no onions, low sodium"}
]
```

**Execute the clarification script:**

IMPORTANT: Do NOT use `powershell -Command "..."` with inline variable assignments
-- the `$` signs and nested quotes break parsing. Instead, always write a temp
`.ps1` file and invoke it with `-File`:

```bash
# 1. Write the temp script (use Write tool or bash heredoc)
cat > /tmp/publix-clarify.ps1 << 'PS1'
$questionsJson = @'
<the generated questions JSON goes here -- paste the raw JSON>
'@
& scripts/Show-FoodClarificationUI.ps1 -Food "<extracted_food>" -QuestionsJson $questionsJson
PS1

# 2. Run it
powershell -ExecutionPolicy Bypass -File /tmp/publix-clarify.ps1
```

Capture the full JSON string written to stdout. If the script fails or the user
closes the window without clicking OK, stop and tell the user the request was
cancelled.

**Parse the JSON** to extract all answers -- the keys match whatever you defined
in the questions.

---

## Step 2 — Recipe Generation

Using the food name and all clarification answers, generate a **complete,
detailed recipe** as a structured JSON object. The recipe must include:

```json
{
  "name": "Recipe Title",
  "description": "A brief, appetizing one-paragraph description.",
  "prepTime": "15 minutes",
  "cookTime": "25 minutes",
  "totalTime": "40 minutes",
  "servings": 4,
  "protein": "chicken",
  "spiceLevel": "Medium",
  "dietaryNotes": ["Gluten-Free"],
  "ingredients": [
    { "quantity": "1.5 lbs", "item": "boneless skinless chicken breast" },
    { "quantity": "2 tbsp", "item": "olive oil" },
    { "quantity": "1 tsp", "item": "ground cumin" }
  ],
  "instructions": [
    "Slice the chicken breast into thin strips.",
    "Heat olive oil in a large skillet over medium-high heat.",
    "Season chicken with cumin, chili powder, salt, and pepper."
  ],
  "tips": [
    "Marinate the chicken overnight for deeper flavor.",
    "Use a cast iron skillet for best searing results."
  ]
}
```

**Rules for recipe generation:**
- Limit ingredients to **9 or fewer** — only include the main, distinguishing ingredients that the person needs to buy. Assume basics are already at home (salt, pepper, oil, butter, sugar, flour, common condiments like ketchup/mustard/mayo, vinegar, garlic powder, onion powder, etc.)
- Quantities must be precise and realistic for the specified serving count
- Ingredients must be purchasable at a grocery store (no vague items)
- Instructions must be numbered and clearly written for a home cook
- Instructions should still reference pantry basics where needed (e.g., "season with salt and pepper") — just don't list them as ingredients
- Respect all dietary restrictions strictly
- Adjust spice quantities to match the selected spice level
- Include at least 3 tips

Store this JSON internally — it will be passed to Steps 3 and 4.

---

## Step 3 — Publix Ingredient Scraping

Extract a plain array of ingredient item names (without quantities) from the
recipe JSON. Then execute via a temp script file (same pattern as Step 1):

```bash
cat > /tmp/publix-scrape.ps1 << 'PS1'
$ingredientsList = @'
["chicken breast", "olive oil", "ground cumin"]
'@
& scripts/Get-PublixIngredients.ps1 -IngredientsJson $ingredientsList
PS1

powershell -ExecutionPolicy Bypass -File /tmp/publix-scrape.ps1
```

Capture the JSON array of results. Each result contains:
- `ingredient` — the search term used
- `productName` — found product name (or empty if not found)
- `price` — found price string (or empty)
- `url` — direct Publix product URL
- `status` — `"found"`, `"not_found"`, or `"manual_lookup_needed"`

---

## Step 4 — HTML Recipe File Output

Pass the recipe JSON and Publix results to the HTML generator via a temp script
file (same pattern as Steps 1 and 3):

```bash
cat > /tmp/publix-save.ps1 << 'PS1'
$recipeJson = @'
<paste the full recipe JSON here>
'@
$publixResults = @'
<paste the full Publix results JSON here>
'@
& scripts/Save-RecipeHTML.ps1 -RecipeJson $recipeJson -IngredientsJson $publixResults -OutputFolder "./recipes"
PS1

powershell -ExecutionPolicy Bypass -File /tmp/publix-save.ps1
```

Capture the output file path.

---

## Final Response to User

After all steps complete, respond to the user with:

1. A confirmation that the recipe file has been saved, with the **full file path**
2. A **summary table** of Publix ingredient results:
   - Found items with price
   - Items needing manual lookup
3. **Total estimated cost** (sum of all found prices, if available)
4. Any **dietary or customization notes** applied
5. Offer to regenerate with different preferences if the user wants changes

---

## Error Handling

- If Step 1 returns no output or the user cancels: stop and ask the user to try again
- If Step 3 fails entirely: proceed to Step 4 with empty Publix data, note all items need manual lookup
- If Step 4 fails: output the recipe as plain text in the chat as a fallback
- Always tell the user what went wrong in plain language
