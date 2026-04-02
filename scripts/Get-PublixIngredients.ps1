<#
.SYNOPSIS
    Searches Publix.com for each ingredient in a provided list.

.DESCRIPTION
    Accepts a JSON array of ingredient name strings and searches Publix.com
    for each one using a Playwright-based headless browser (Node.js).
    This is necessary because Publix.com is a JavaScript SPA that requires
    a real browser to render search results.

    Falls back to generating manual-lookup search URLs if Node.js or
    Playwright is not available.

.PARAMETER IngredientsJson
    A JSON array of ingredient name strings.
    Example: '["chicken breast", "cumin", "lime juice"]'

.EXAMPLE
    .\Get-PublixIngredients.ps1 -IngredientsJson '["chicken breast", "cumin"]'
    # Returns a JSON array with Publix product data for each ingredient.

.EXAMPLE
    $results = & .\Get-PublixIngredients.ps1 -IngredientsJson '["olive oil", "garlic"]'
    $data = $results | ConvertFrom-Json
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$IngredientsJson
)

$ErrorActionPreference = "Continue"

#region - Parse input

try {
    $ingredients = $IngredientsJson | ConvertFrom-Json
    if (-not $ingredients) { throw "Empty ingredients list." }
} catch {
    Write-Error "Failed to parse IngredientsJson: $_"
    exit 1
}

#endregion

#region - Locate Node.js and scraper script

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$scraperScript = Join-Path $scriptDir "scrape-publix.mjs"
$nodeAvailable = $false

try {
    $null = Get-Command node -ErrorAction Stop
    if (Test-Path $scraperScript) {
        $nodeAvailable = $true
    }
} catch {
    $nodeAvailable = $false
}

#endregion

if ($nodeAvailable) {
    #region - Playwright-based scraping (primary path)

    try {
        # Pass the ingredients JSON via stdin to avoid PowerShell stripping
        # double-quotes when handing arguments to native executables.
        $output = $IngredientsJson | & node $scraperScript "--stdin" 2>&1

        # Separate stdout from stderr
        $stdout = ($output | Where-Object { $_ -is [string] -or $_ -isnot [System.Management.Automation.ErrorRecord] }) -join "`n"
        $stderr = ($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }) -join "`n"

        if ($stderr) {
            Write-Warning "Playwright scraper warnings: $stderr"
        }

        if ($stdout) {
            # Validate that the output is valid JSON
            try {
                $null = $stdout | ConvertFrom-Json
                Write-Output $stdout
                exit 0
            } catch {
                Write-Warning "Playwright scraper returned invalid JSON. Falling back to URL generation."
            }
        } else {
            Write-Warning "Playwright scraper returned no output. Falling back to URL generation."
        }
    } catch {
        Write-Warning "Playwright scraper failed: $_. Falling back to URL generation."
    }

    #endregion
}

#region - Fallback: generate search URLs without scraping

Write-Warning "Using fallback mode: generating Publix search URLs without product data."

$results = [System.Collections.Generic.List[object]]::new()

foreach ($ingredient in $ingredients) {
    $ingredient = $ingredient.ToString().Trim()
    if (-not $ingredient) { continue }

    $results.Add([ordered]@{
        ingredient  = $ingredient
        productName = ""
        price       = ""
        url         = "https://www.publix.com/search?query=$([uri]::EscapeDataString($ingredient))"
        status      = "manual_lookup_needed"
    }) | Out-Null
}

$results | ConvertTo-Json -Depth 5

#endregion
