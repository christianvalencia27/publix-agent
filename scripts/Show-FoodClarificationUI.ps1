<#
.SYNOPSIS
    Launches a Windows Forms GUI to collect meal preferences from the user.

.DESCRIPTION
    A generic form renderer that accepts a food name and a JSON array of question
    definitions. Dynamically builds the form at runtime based on whatever questions
    are provided - no hardcoded food lists. Claude generates the questions per food
    and passes them in via -QuestionsJson.

    Supported question types: "dropdown", "checkboxes", "text"

.PARAMETER Food
    The food item the user wants to make (e.g., "tacos", "pasta", "stir fry").
    Used only for display in the form header.

.PARAMETER QuestionsJson
    A JSON array of question objects. Each object must have:
      - key       (string)  : JSON output key name (e.g., "Protein", "SpiceLevel")
      - label     (string)  : Display label shown above the control
      - type      (string)  : "dropdown", "checkboxes", or "text"
      - options   (string[]) : Required for dropdown/checkboxes - list of choices
      - default   (string)  : Optional - default selected value (dropdown) or placeholder (text)

.EXAMPLE
    $questions = @'
    [
      {"key":"Protein","label":"Protein Choice","type":"dropdown","options":["Chicken","Beef","Tofu","None"]},
      {"key":"Servings","label":"Number of Servings","type":"dropdown","options":["1","2","4","6","8"],"default":"4"},
      {"key":"SpiceLevel","label":"Spice Level","type":"dropdown","options":["Mild","Medium","Hot","Extra Hot"],"default":"Medium"},
      {"key":"DietaryRestrictions","label":"Dietary Restrictions","type":"checkboxes","options":["Gluten-Free","Dairy-Free","Vegetarian","Vegan","Nut-Free","None"],"default":"None"},
      {"key":"TortillaType","label":"Tortilla Type","type":"dropdown","options":["Flour","Corn","Whole Wheat","Lettuce Wrap"]},
      {"key":"AdditionalNotes","label":"Additional Customization","type":"text","default":"e.g., extra garlic, no onions"}
    ]
    '@
    .\Show-FoodClarificationUI.ps1 -Food "tacos" -QuestionsJson $questions

.EXAMPLE
    $json = & .\Show-FoodClarificationUI.ps1 -Food "pasta" -QuestionsJson $q
    $prefs = $json | ConvertFrom-Json
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$Food,

    [Parameter(Mandatory = $true)]
    [string]$QuestionsJson
)

#region - Parse Questions

try {
    $questions = $QuestionsJson | ConvertFrom-Json
    if (-not $questions -or $questions.Count -eq 0) {
        throw "No questions provided."
    }
} catch {
    Write-Error "Failed to parse QuestionsJson: $_"
    exit 1
}

#endregion

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

#region - Form Construction

$form = New-Object System.Windows.Forms.Form
$form.Text = "Publix Agent - Let's Clarify Your Meal"
$form.StartPosition = "CenterScreen"
$form.BackColor = [System.Drawing.Color]::White
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font("Segoe UI", 9)

# Header panel
$headerPanel = New-Object System.Windows.Forms.Panel
$headerPanel.Dock = "Top"
$headerPanel.Height = 64
$headerPanel.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#006f3c")

$headerLabel = New-Object System.Windows.Forms.Label
$headerLabel.Text = "  Publix Agent - Meal Preferences"
$headerLabel.ForeColor = [System.Drawing.Color]::White
$headerLabel.Font = New-Object System.Drawing.Font("Segoe UI", 14, [System.Drawing.FontStyle]::Bold)
$headerLabel.Dock = "Fill"
$headerLabel.TextAlign = "MiddleLeft"
$headerPanel.Controls.Add($headerLabel)
$form.Controls.Add($headerPanel)

$subLabel = New-Object System.Windows.Forms.Label
$subLabel.Text = "  Tell us how you'd like your $($Food.ToUpper()) - we'll build the perfect recipe."
$subLabel.ForeColor = [System.Drawing.Color]::White
$subLabel.Font = New-Object System.Drawing.Font("Segoe UI", 8)
$subLabel.Dock = "Bottom"
$subLabel.Height = 20
$subLabel.TextAlign = "MiddleLeft"
$headerPanel.Controls.Add($subLabel)

# Scrollable content panel
$scrollPanel = New-Object System.Windows.Forms.Panel
$scrollPanel.AutoScroll = $true
$scrollPanel.Dock = "None"
$scrollPanel.Anchor = "Top,Left,Right,Bottom"
$scrollPanel.Location = New-Object System.Drawing.Point(0, 64)
$form.Controls.Add($scrollPanel)

$y = 16
$padding = 20
$labelFont = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$inputWidth = 440

function Add-SectionLabel {
    param([string]$Text, [int]$YPos)
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $Text
    $lbl.Location = New-Object System.Drawing.Point($padding, $YPos)
    $lbl.Size = New-Object System.Drawing.Size($inputWidth, 20)
    $lbl.Font = $labelFont
    $lbl.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#006f3c")
    $scrollPanel.Controls.Add($lbl)
    return $YPos + 22
}

function Add-Separator {
    param([int]$YPos)
    $sep = New-Object System.Windows.Forms.Panel
    $sep.Location = New-Object System.Drawing.Point($padding, $YPos)
    $sep.Size = New-Object System.Drawing.Size($inputWidth, 1)
    $sep.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#e0e0e0")
    $scrollPanel.Controls.Add($sep)
    return $YPos + 10
}

#endregion

#region - Dynamic Question Rendering

# Stores references to controls keyed by question key, for reading values later
$controls = @{}

foreach ($q in $questions) {
    $y = Add-SectionLabel -Text $q.label -YPos $y

    switch ($q.type) {
        "dropdown" {
            $combo = New-Object System.Windows.Forms.ComboBox
            $combo.Location = New-Object System.Drawing.Point($padding, $y)
            $combo.DropDownStyle = "DropDownList"

            # Wider for longer labels, shorter for short lists
            $maxLen = ($q.options | ForEach-Object { $_.Length } | Measure-Object -Maximum).Maximum
            $comboWidth = [Math]::Min($inputWidth, [Math]::Max(140, $maxLen * 10 + 40))
            $combo.Size = New-Object System.Drawing.Size($comboWidth, 26)

            foreach ($opt in $q.options) { [void]$combo.Items.Add($opt) }

            # Set default
            if ($q.default) {
                $idx = $combo.Items.IndexOf($q.default)
                $combo.SelectedIndex = if ($idx -ge 0) { $idx } else { 0 }
            } else {
                $combo.SelectedIndex = 0
            }

            $scrollPanel.Controls.Add($combo)
            $controls[$q.key] = @{ type = "dropdown"; control = $combo }
            $y += 36
        }

        "checkboxes" {
            $checkboxList = @{}
            $checkX = $padding
            $checkY = $y
            $defaultVal = if ($q.default) { $q.default } else { $null }

            foreach ($opt in $q.options) {
                $cb = New-Object System.Windows.Forms.CheckBox
                $cb.Text = $opt
                $cb.Location = New-Object System.Drawing.Point($checkX, $checkY)
                $cb.Size = New-Object System.Drawing.Size(150, 22)
                $cb.Tag = $opt
                if ($opt -eq $defaultVal) { $cb.Checked = $true }
                $scrollPanel.Controls.Add($cb)
                $checkboxList[$opt] = $cb

                $checkX += 155
                if ($checkX + 150 -gt ($padding + $inputWidth)) {
                    $checkX = $padding
                    $checkY += 26
                }
            }
            $controls[$q.key] = @{ type = "checkboxes"; control = $checkboxList; defaultVal = $defaultVal }
            $y = $checkY + 34
        }

        "text" {
            $textBox = New-Object System.Windows.Forms.TextBox
            $textBox.Location = New-Object System.Drawing.Point($padding, $y)
            $textBox.Size = New-Object System.Drawing.Size($inputWidth, 60)
            $textBox.Multiline = $true
            $textBox.ScrollBars = "Vertical"

            # Simulate placeholder text (PlaceholderText requires .NET 5+)
            $placeholder = if ($q.default) { $q.default } else { "Type here..." }
            $textBox.Text = $placeholder
            $textBox.ForeColor = [System.Drawing.Color]::Gray
            $textBox.Tag = $placeholder

            $textBox.Add_GotFocus({
                if ($this.Text -eq $this.Tag) {
                    $this.Text = ""
                    $this.ForeColor = [System.Drawing.Color]::Black
                }
            })
            $textBox.Add_LostFocus({
                if ([string]::IsNullOrWhiteSpace($this.Text)) {
                    $this.Text = $this.Tag
                    $this.ForeColor = [System.Drawing.Color]::Gray
                }
            })

            $scrollPanel.Controls.Add($textBox)
            $controls[$q.key] = @{ type = "text"; control = $textBox }
            $y += 72
        }

        default {
            # Unknown type - skip
            Write-Warning "Unknown question type: $($q.type) - skipping."
        }
    }

    $y = Add-Separator -YPos $y
}

#endregion

#region - Calculate Form Size & Button Position

# Add some bottom padding for the button
$contentHeight = $y + 20
$buttonAreaHeight = 56
$headerHeight = 64

# Cap the form height at 720px, scrolling kicks in if content is taller
$maxFormHeight = 720
$idealHeight = $headerHeight + $contentHeight + $buttonAreaHeight + 40
$formHeight = [Math]::Min($maxFormHeight, [Math]::Max(400, $idealHeight))

$form.Size = New-Object System.Drawing.Size(520, $formHeight)

# Scroll panel fills between header and button
$scrollPanelHeight = $formHeight - $headerHeight - $buttonAreaHeight - 40
$scrollPanel.Size = New-Object System.Drawing.Size(504, $scrollPanelHeight)

# OK Button - anchored at bottom
$okButton = New-Object System.Windows.Forms.Button
$okButton.Text = "  Generate My Recipe"
$okButton.Size = New-Object System.Drawing.Size(200, 38)
$okButton.Location = New-Object System.Drawing.Point(154, ($formHeight - $buttonAreaHeight - 4))
$okButton.Anchor = "Bottom"
$okButton.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#006f3c")
$okButton.ForeColor = [System.Drawing.Color]::White
$okButton.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$okButton.FlatStyle = "Flat"
$okButton.FlatAppearance.BorderSize = 0
$okButton.Cursor = [System.Windows.Forms.Cursors]::Hand
$form.Controls.Add($okButton)

#endregion

#region - OK Button Click Handler

$okButton.Add_Click({
    $result = [ordered]@{
        Food = $Food
    }

    foreach ($key in $controls.Keys) {
        $entry = $controls[$key]

        switch ($entry.type) {
            "dropdown" {
                $val = if ($entry.control.SelectedItem) { $entry.control.SelectedItem.ToString() } else { "" }
                $result[$key] = $val
            }
            "checkboxes" {
                $selected = @()
                foreach ($optName in $entry.control.Keys) {
                    if ($entry.control[$optName].Checked -and $optName -ne $entry.defaultVal) {
                        $selected += $optName
                    }
                }
                if ($selected.Count -eq 0) {
                    $selected = @(if ($entry.defaultVal) { $entry.defaultVal } else { "None" })
                }
                $result[$key] = $selected
            }
            "text" {
                $val = $entry.control.Text.Trim()
                # Ignore placeholder text (simulated via Tag)
                if ($val -eq $entry.control.Tag) { $val = "" }
                $result[$key] = $val
            }
        }
    }

    $script:jsonOutput = $result | ConvertTo-Json -Compress
    $form.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $form.Close()
})

$form.AcceptButton = $okButton

#endregion

# Show form
[void]$form.ShowDialog()

# Output JSON to stdout
if ($script:jsonOutput) {
    Write-Output $script:jsonOutput
} else {
    Write-Error "User cancelled the clarification form."
    exit 1
}
