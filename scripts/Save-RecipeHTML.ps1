<#
.SYNOPSIS
    Generates a beautiful self-contained HTML recipe file with Publix shopping links.

.DESCRIPTION
    Takes a structured recipe JSON object and Publix ingredient search results,
    then produces a fully inline-CSS HTML file saved to the specified output folder.
    The file is named using the recipe name and a timestamp.

.PARAMETER RecipeJson
    The full recipe as a JSON string. Must include name, description, prepTime,
    cookTime, totalTime, servings, ingredients (array of {quantity, item}),
    instructions (array of strings), and tips (array of strings).

.PARAMETER IngredientsJson
    The Publix scraper results as a JSON string. Array of objects with fields:
    ingredient, productName, price, url, status.

.PARAMETER OutputFolder
    The folder path where the HTML file should be saved.
    Will be created if it does not exist.

.EXAMPLE
    .\Save-RecipeHTML.ps1 -RecipeJson $recipe -IngredientsJson $publix -OutputFolder "./recipes"

.EXAMPLE
    $path = & .\Save-RecipeHTML.ps1 -RecipeJson $rj -IngredientsJson $ij -OutputFolder "C:\recipes"
    Start-Process $path
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$RecipeJson,

    [Parameter(Mandatory = $true)]
    [string]$IngredientsJson,

    [Parameter(Mandatory = $true)]
    [string]$OutputFolder
)

$ErrorActionPreference = "Stop"

#region - Parse Inputs

try {
    $recipe = $RecipeJson | ConvertFrom-Json
} catch {
    Write-Error "Failed to parse RecipeJson: $_"
    exit 1
}

try {
    $publixData = $IngredientsJson | ConvertFrom-Json
} catch {
    # Non-fatal - proceed with empty data
    $publixData = @()
}

#endregion

#region - Ensure Output Folder Exists

if (-not (Test-Path $OutputFolder)) {
    New-Item -ItemType Directory -Path $OutputFolder -Force | Out-Null
}

#endregion

#region - Build Publix Lookup Dictionary

$publixLookup = @{}
foreach ($item in $publixData) {
    $key = $item.ingredient.ToLower().Trim()
    $publixLookup[$key] = $item
}

function Get-PublixInfo {
    param([string]$IngredientName)
    $key = $IngredientName.ToLower().Trim()
    foreach ($k in $publixLookup.Keys) {
        if ($key -like "*$k*" -or $k -like "*$key*") {
            return $publixLookup[$k]
        }
    }
    return $null
}

#endregion

#region - Build Ingredient Rows HTML

$ingredientRows = ""
foreach ($ing in $recipe.ingredients) {
    $publix = Get-PublixInfo -IngredientName $ing.item
    $quantity = if ($ing.quantity) { $ing.quantity } else { "" }
    $itemName = if ($ing.item) { $ing.item } else { "Unknown" }

    if ($publix -and $publix.status -eq "found") {
        $priceTag = if ($publix.price) {
            "<span class='price-badge'>$($publix.price)</span>"
        } else { "" }

        $ingredientRows += @"
            <tr>
                <td class='qty'>$quantity</td>
                <td class='item-name'>$itemName</td>
                <td class='publix-cell'>
                    $priceTag
                    <a href='$($publix.url)' class='buy-link' target='_blank'>Buy at Publix</a>
                </td>
            </tr>
"@
    } elseif ($publix -and $publix.status -eq "not_found") {
        $searchUrl = "https://www.publix.com/search?query=$([uri]::EscapeDataString($itemName))"
        $ingredientRows += @"
            <tr>
                <td class='qty'>$quantity</td>
                <td class='item-name'>$itemName</td>
                <td class='publix-cell'>
                    <span class='warning-badge'>Search Manually</span>
                    <a href='$searchUrl' class='search-link' target='_blank'>Search Publix</a>
                </td>
            </tr>
"@
    } else {
        $searchUrl = "https://www.publix.com/search?query=$([uri]::EscapeDataString($itemName))"
        $ingredientRows += @"
            <tr>
                <td class='qty'>$quantity</td>
                <td class='item-name'>$itemName</td>
                <td class='publix-cell'>
                    <span class='warning-badge'>Manual Lookup</span>
                    <a href='$searchUrl' class='search-link' target='_blank'>Search Publix</a>
                </td>
            </tr>
"@
    }
}

#endregion

#region - Build Instructions HTML

$instructionItems = ""
$step = 1
foreach ($instruction in $recipe.instructions) {
    $instructionItems += "            <li><span class='step-num'>$step</span> $instruction</li>`n"
    $step++
}

#endregion

#region - Build Tips HTML

$tipItems = ""
foreach ($tip in $recipe.tips) {
    $tipItems += "            <li>$tip</li>`n"
}

#endregion

#region - Dietary and Meta Info

$dietaryBadges = ""
if ($recipe.dietaryNotes) {
    foreach ($note in $recipe.dietaryNotes) {
        if ($note -ne "None") {
            $dietaryBadges += "<span class='diet-badge'>$note</span>"
        }
    }
}

$spiceDisplay = if ($recipe.spiceLevel -and $recipe.spiceLevel -ne "N/A") {
    "<span class='spice-badge'>$($recipe.spiceLevel) Spice</span>"
} else { "" }

$timestamp = Get-Date -Format "yyyy-MM-dd HH:mm"
$generatedDate = Get-Date -Format "MMMM d, yyyy"

#endregion

#region - Full HTML Template

$html = @"
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>$($recipe.name) - Publix Agent</title>
    <style>
        /* ===== Reset & Base ===== */
        *, *::before, *::after { box-sizing: border-box; margin: 0; padding: 0; }
        body {
            font-family: 'Segoe UI', system-ui, -apple-system, sans-serif;
            background: #f5f7f2;
            color: #2d2d2d;
            line-height: 1.6;
        }

        /* ===== Header ===== */
        .header {
            background: linear-gradient(135deg, #006f3c 0%, #00a55a 100%);
            color: white;
            padding: 48px 40px 36px;
            position: relative;
            overflow: hidden;
        }
        .header::after {
            content: '';
            position: absolute;
            bottom: -20px; left: 0; right: 0;
            height: 40px;
            background: #f5f7f2;
            border-radius: 50% 50% 0 0 / 100% 100% 0 0;
        }
        .brand-tag {
            font-size: 12px;
            text-transform: uppercase;
            letter-spacing: 2px;
            opacity: 0.8;
            margin-bottom: 8px;
        }
        .recipe-title {
            font-size: 2.6rem;
            font-weight: 800;
            line-height: 1.15;
            margin-bottom: 12px;
            text-shadow: 0 2px 8px rgba(0,0,0,0.15);
        }
        .recipe-description {
            font-size: 1.05rem;
            opacity: 0.92;
            max-width: 680px;
            margin-bottom: 20px;
        }
        .badges {
            display: flex;
            flex-wrap: wrap;
            gap: 8px;
        }
        .diet-badge {
            background: rgba(255,255,255,0.2);
            border: 1px solid rgba(255,255,255,0.4);
            color: white;
            padding: 4px 12px;
            border-radius: 20px;
            font-size: 12px;
            font-weight: 600;
        }
        .spice-badge {
            background: rgba(255,100,0,0.25);
            border: 1px solid rgba(255,150,50,0.5);
            color: #ffe0b2;
            padding: 4px 12px;
            border-radius: 20px;
            font-size: 12px;
            font-weight: 600;
        }

        /* ===== Meta Cards ===== */
        .meta-bar {
            display: flex;
            gap: 16px;
            padding: 28px 40px;
            background: white;
            border-bottom: 1px solid #e8ede8;
            flex-wrap: wrap;
        }
        .meta-card {
            flex: 1;
            min-width: 100px;
            text-align: center;
            padding: 16px 12px;
            background: #f5f7f2;
            border-radius: 10px;
            border: 1px solid #dde8dd;
        }
        .meta-card .label {
            font-size: 11px;
            text-transform: uppercase;
            letter-spacing: 1px;
            color: #006f3c;
            font-weight: 700;
            margin-bottom: 4px;
        }
        .meta-card .value {
            font-size: 1.1rem;
            font-weight: 700;
            color: #1a1a1a;
        }

        /* ===== Content Layout ===== */
        .content {
            max-width: 900px;
            margin: 32px auto;
            padding: 0 24px;
            display: grid;
            grid-template-columns: 1fr;
            gap: 28px;
        }

        /* ===== Section Cards ===== */
        .card {
            background: white;
            border-radius: 14px;
            padding: 32px;
            box-shadow: 0 2px 12px rgba(0,111,60,0.07);
            border: 1px solid #e8ede8;
        }
        .section-title {
            font-size: 1.25rem;
            font-weight: 700;
            color: #006f3c;
            margin-bottom: 20px;
            padding-bottom: 10px;
            border-bottom: 2px solid #e8f5ee;
            display: flex;
            align-items: center;
            gap: 8px;
        }
        .section-title .icon { font-size: 1.2rem; }

        /* ===== Ingredients Table ===== */
        .ingredients-table {
            width: 100%;
            border-collapse: collapse;
        }
        .ingredients-table thead th {
            text-align: left;
            font-size: 11px;
            text-transform: uppercase;
            letter-spacing: 1px;
            color: #888;
            padding: 8px 10px;
            border-bottom: 1px solid #eee;
        }
        .ingredients-table tbody tr {
            border-bottom: 1px solid #f0f4f0;
            transition: background 0.15s;
        }
        .ingredients-table tbody tr:hover { background: #f8fdf8; }
        .ingredients-table tbody tr:last-child { border-bottom: none; }
        .ingredients-table td { padding: 10px 10px; vertical-align: middle; }
        .qty { font-weight: 700; color: #006f3c; white-space: nowrap; width: 90px; }
        .item-name { font-size: 0.97rem; }
        .publix-cell { white-space: nowrap; text-align: right; }

        .buy-link {
            display: inline-block;
            background: #006f3c;
            color: white;
            text-decoration: none;
            padding: 4px 12px;
            border-radius: 6px;
            font-size: 12px;
            font-weight: 600;
            transition: background 0.2s;
            margin-left: 6px;
        }
        .buy-link:hover { background: #005530; }

        .search-link {
            display: inline-block;
            background: transparent;
            color: #006f3c;
            text-decoration: none;
            padding: 4px 10px;
            border-radius: 6px;
            font-size: 12px;
            font-weight: 600;
            border: 1px solid #006f3c;
            margin-left: 6px;
        }
        .search-link:hover { background: #f0faf5; }

        .price-badge {
            display: inline-block;
            background: #e8f5ee;
            color: #006f3c;
            font-weight: 700;
            font-size: 13px;
            padding: 3px 8px;
            border-radius: 5px;
        }
        .warning-badge {
            display: inline-block;
            background: #fff8e1;
            color: #f57c00;
            font-weight: 600;
            font-size: 11px;
            padding: 3px 8px;
            border-radius: 5px;
            border: 1px solid #ffe082;
        }

        /* ===== Instructions ===== */
        .instructions-list {
            list-style: none;
            display: flex;
            flex-direction: column;
            gap: 16px;
        }
        .instructions-list li {
            display: flex;
            align-items: flex-start;
            gap: 16px;
            padding: 14px 16px;
            background: #f8fdf8;
            border-radius: 10px;
            border-left: 3px solid #006f3c;
            font-size: 0.97rem;
        }
        .step-num {
            display: inline-flex;
            align-items: center;
            justify-content: center;
            min-width: 28px;
            height: 28px;
            background: #006f3c;
            color: white;
            border-radius: 50%;
            font-size: 13px;
            font-weight: 700;
            flex-shrink: 0;
        }

        /* ===== Tips ===== */
        .tips-list {
            list-style: none;
            display: flex;
            flex-direction: column;
            gap: 10px;
        }
        .tips-list li {
            padding: 12px 16px 12px 44px;
            background: #fffde7;
            border-radius: 8px;
            border: 1px solid #fff9c4;
            position: relative;
            font-size: 0.95rem;
        }
        .tips-list li::before {
            content: '\1F4A1';
            position: absolute;
            left: 14px;
            top: 12px;
        }

        /* ===== Footer ===== */
        .footer {
            text-align: center;
            padding: 32px 24px;
            color: #888;
            font-size: 13px;
            border-top: 1px solid #e8ede8;
            margin-top: 16px;
        }
        .footer strong { color: #006f3c; }
    </style>
</head>
<body>

<!-- Header -->
<div class="header">
    <div class="brand-tag">Publix Agent - Recipe Generator</div>
    <h1 class="recipe-title">$($recipe.name)</h1>
    <p class="recipe-description">$($recipe.description)</p>
    <div class="badges">
        $dietaryBadges
        $spiceDisplay
    </div>
</div>

<!-- Meta Bar -->
<div class="meta-bar">
    <div class="meta-card">
        <div class="label">Prep Time</div>
        <div class="value">$($recipe.prepTime)</div>
    </div>
    <div class="meta-card">
        <div class="label">Cook Time</div>
        <div class="value">$($recipe.cookTime)</div>
    </div>
    <div class="meta-card">
        <div class="label">Total Time</div>
        <div class="value">$($recipe.totalTime)</div>
    </div>
    <div class="meta-card">
        <div class="label">Servings</div>
        <div class="value">$($recipe.servings)</div>
    </div>
</div>

<!-- Main Content -->
<div class="content">

    <!-- Ingredients -->
    <div class="card">
        <h2 class="section-title"><span class="icon">&#x1F6D2;</span> Ingredients + Shop at Publix</h2>
        <table class="ingredients-table">
            <thead>
                <tr>
                    <th>Qty</th>
                    <th>Ingredient</th>
                    <th style="text-align:right">Publix</th>
                </tr>
            </thead>
            <tbody>
$ingredientRows
            </tbody>
        </table>
    </div>

    <!-- Instructions -->
    <div class="card">
        <h2 class="section-title"><span class="icon">&#x1F468;&#x200D;&#x1F373;</span> Instructions</h2>
        <ol class="instructions-list">
$instructionItems
        </ol>
    </div>

    <!-- Tips -->
    <div class="card">
        <h2 class="section-title"><span class="icon">&#x2728;</span> Pro Tips</h2>
        <ul class="tips-list">
$tipItems
        </ul>
    </div>

</div>

<!-- Footer -->
<div class="footer">
    Generated by <strong>Publix Agent</strong> on $generatedDate &nbsp;·&nbsp;
    Shop fresh at <a href="https://www.publix.com" style="color:#006f3c;">publix.com</a>
</div>

</body>
</html>
"@

#endregion

#region - Save File

$safeName = $recipe.name -replace '[^a-zA-Z0-9\s\-]', '' -replace '\s+', '-'
$fileTimestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$fileName = "$safeName-$fileTimestamp.html"
$outputPath = Join-Path (Resolve-Path $OutputFolder) $fileName

try {
    $html | Out-File -FilePath $outputPath -Encoding UTF8 -Force
    Write-Output $outputPath
} catch {
    Write-Error "Failed to write HTML file: $_"
    exit 1
}

#endregion
