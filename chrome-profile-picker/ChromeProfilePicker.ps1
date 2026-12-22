# Chrome Profile Picker v22 - 22 Dec 2026
# HD DPI aware UI, dark mode, danger Problem row, Excel-style column filters

# --- DPI awareness so the UI stays sharp ---
try {
    Add-Type @"
using System;
using System.Runtime.InteropServices;
public class DpiHelper {
    [DllImport("user32.dll")]
    public static extern bool SetProcessDPIAware();
    [DllImport("shcore.dll")]
    public static extern int SetProcessDpiAwareness(int value);
}
"@
    try { [void][DpiHelper]::SetProcessDpiAwareness(2) } catch { [void][DpiHelper]::SetProcessDPIAware() }
} catch {}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Security
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName WindowsFormsIntegration
[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)

$script:ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $script:ScriptDir) { $script:ScriptDir = (Get-Location).Path }
$script:DataFile = Join-Path $script:ScriptDir "profile-data.json"
$script:OptionsFile = Join-Path $script:ScriptDir "picker-options.json"
$script:UserData = Join-Path $env:LOCALAPPDATA "Google\Chrome\User Data"

function Get-ChromeExe {
    $paths = @(
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
        "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
    )
    foreach ($p in $paths) { if (Test-Path $p) { return $p } }
    try {
        $reg = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe" -ErrorAction Stop
        if ($reg.'(default)' -and (Test-Path $reg.'(default)')) { return $reg.'(default)' }
    } catch {}
    return $null
}

function Read-JsonFile($path) {
    if (-not (Test-Path $path)) { return $null }
    try {
        $text = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
        if (-not $text.Trim()) { return $null }
        return $text | ConvertFrom-Json
    } catch { return $null }
}

function Write-JsonFile($path, $obj) {
    $json = $obj | ConvertTo-Json -Depth 20
    [System.IO.File]::WriteAllText($path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

# Credentials are encrypted with Windows DPAPI (tied to this Windows user),
# never stored as plain text.
function Protect-Text($plain) {
    if (-not $plain) { return "" }
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($plain)
    $enc = [System.Security.Cryptography.ProtectedData]::Protect($bytes, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
    return [Convert]::ToBase64String($enc)
}
function Unprotect-Text($b64) {
    if (-not $b64) { return "" }
    try {
        $enc = [Convert]::FromBase64String($b64)
        $bytes = [System.Security.Cryptography.ProtectedData]::Unprotect($enc, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        return [System.Text.Encoding]::UTF8.GetString($bytes)
    } catch { return "" }
}

# --- Saved details: subscription, status, note, custom name ---
function Load-Meta {
    $meta = @{}
    $obj = Read-JsonFile $script:DataFile
    if ($obj) {
        foreach ($prop in $obj.PSObject.Properties) {
            $meta[$prop.Name] = @{
                Subscription = [string]$prop.Value.subscription
                Status       = [string]$prop.Value.status
                Note         = [string]$prop.Value.note
                CustomName   = [string]$prop.Value.customName
                PasswordEnc  = [string]$prop.Value.passwordEnc
                AuthEnc      = [string]$prop.Value.authEnc
                BackupEnc    = [string]$prop.Value.backupEnc
            }
        }
    }
    return $meta
}

function Save-Meta($meta) {
    $out = [ordered]@{}
    foreach ($key in ($meta.Keys | Sort-Object)) {
        $out[$key] = [ordered]@{
            subscription = $meta[$key].Subscription
            status       = $meta[$key].Status
            note         = $meta[$key].Note
            customName   = $meta[$key].CustomName
            passwordEnc  = $meta[$key].PasswordEnc
            authEnc      = $meta[$key].AuthEnc
            backupEnc    = $meta[$key].BackupEnc
        }
    }
    Write-JsonFile $script:DataFile ([PSCustomObject]$out)
}

function Load-Options {
    $opts = @{ Theme = "Light"; Subscriptions = @("Standard", "Pro", "Plus", "Free", "Trial", "Expired")
               Statuses = @("", "Available", "Sold", "Reserved", "In Use", "Expired", "Problem", "Personal") }
    $obj = Read-JsonFile $script:OptionsFile
    if ($obj) {
        if ($obj.theme) { $opts.Theme = [string]$obj.theme }
        if ($obj.subscriptions) { foreach ($v in @($obj.subscriptions)) { if ($v -and $opts.Subscriptions -notcontains [string]$v) { $opts.Subscriptions += [string]$v } } }
        if ($obj.statuses) { foreach ($v in @($obj.statuses)) { if ($v -and $opts.Statuses -notcontains [string]$v) { $opts.Statuses += [string]$v } } }
    }
    return $opts
}

function Save-Options($opts) {
    $out = [ordered]@{ theme = $opts.Theme; subscriptions = @($opts.Subscriptions); statuses = @($opts.Statuses | Where-Object { $_ }) }
    Write-JsonFile $script:OptionsFile ([PSCustomObject]$out)
}

function Add-Option($list, $value) {
    if ($value -and $list -notcontains $value) { return @($list) + $value }
    return @($list)
}

$script:Meta = Load-Meta
$script:Options = Load-Options

function Get-Profiles {
    $result = New-Object System.Collections.ArrayList
    if (-not (Test-Path $script:UserData)) { return $result }

    $localState = Read-JsonFile (Join-Path $script:UserData "Local State")
    $infoCache = $null
    if ($localState -and $localState.profile -and $localState.profile.info_cache) {
        $infoCache = $localState.profile.info_cache
    }

    $folders = @()
    if ($infoCache) { $folders = @($infoCache.PSObject.Properties.Name) }
    Get-ChildItem $script:UserData -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        if (($_.Name -eq "Default" -or $_.Name -match "^Profile \d+$") -and ($folders -notcontains $_.Name)) {
            $folders += $_.Name
        }
    }

    foreach ($folder in $folders) {
        $info = $null
        if ($infoCache) { $info = $infoCache.$folder }

        $email = ""; $accountName = ""; $chromeName = ""; $isDefaultName = $true
        if ($info) {
            if ($info.user_name) { $email = [string]$info.user_name }
            if ($info.gaia_name) { $accountName = [string]$info.gaia_name }
            if ($info.name) { $chromeName = [string]$info.name }
            if ($null -ne $info.is_using_default_name) { $isDefaultName = [bool]$info.is_using_default_name }
            if (-not $accountName -and $info.gaia_given_name) { $accountName = [string]$info.gaia_given_name }
        }

        # Check both Preferences and Secure Preferences, the name can be in either
        foreach ($prefFile in @("Preferences", "Secure Preferences")) {
            $prefs = Read-JsonFile (Join-Path (Join-Path $script:UserData $folder) $prefFile)
            if (-not $prefs) { continue }
            if ($prefs.profile -and $prefs.profile.name) {
                $pn = [string]$prefs.profile.name
                if ($pn -and $pn -ne "Your Chrome" -and $pn -ne "Person 1") { $chromeName = $pn; $isDefaultName = $false }
                elseif (-not $chromeName) { $chromeName = $pn }
            }
            if ($prefs.account_info -and @($prefs.account_info).Count -gt 0) {
                foreach ($acc in @($prefs.account_info)) {
                    if ($acc.email -and -not $email) { $email = [string]$acc.email }
                    if ($acc.full_name -and -not $accountName) { $accountName = [string]$acc.full_name }
                }
            }
        }

        $m = $script:Meta[$folder]
        $customName = ""; $subscription = ""; $status = ""; $note = ""
        $passwordEnc = ""; $authEnc = ""; $backupEnc = ""
        if ($m) {
            $customName = $m.CustomName; $subscription = $m.Subscription
            $status = $m.Status; $note = $m.Note
            $passwordEnc = $m.PasswordEnc; $authEnc = $m.AuthEnc; $backupEnc = $m.BackupEnc
        }

        # Display name: custom name first, then the real Chrome name,
        # then the account name. Default names like "Your Chrome" are not shown.
        $displayName = $customName
        if (-not $displayName -and $chromeName -and -not $isDefaultName) { $displayName = $chromeName }
        if (-not $displayName) { $displayName = $accountName }
        if (-not $displayName -and $chromeName) { $displayName = $chromeName }
        if (-not $displayName) { $displayName = $folder }
        if (-not $email) { $email = "(no email signed in)" }

        $sortKey = 9999
        if ($folder -eq "Default") { $sortKey = 0 }
        elseif ($folder -match "^Profile (\d+)$") { $sortKey = [int]$Matches[1] }

        [void]$result.Add([PSCustomObject]@{
            Email = $email; ProfileName = $displayName; ChromeName = $chromeName
            AccountName = $accountName; Folder = $folder; SortKey = $sortKey
            Subscription = $subscription; Status = $status; Note = $note
            CustomName = $customName
            PasswordEnc = $passwordEnc; AuthEnc = $authEnc; BackupEnc = $backupEnc
        })
    }
    return @($result | Sort-Object SortKey)
}

# Rename the profile inside Chrome (Local State + Preferences)
function Set-ChromeProfileName($folder, $newName) {
    $changed = $false
    # Local State
    $lsPath = Join-Path $script:UserData "Local State"
    $ls = Read-JsonFile $lsPath
    if ($ls -and $ls.profile -and $ls.profile.info_cache -and $ls.profile.info_cache.$folder) {
        if (-not (Test-Path "$lsPath.bak-picker")) { Copy-Item $lsPath "$lsPath.bak-picker" -ErrorAction SilentlyContinue }
        $ls.profile.info_cache.$folder.name = $newName
        $ls.profile.info_cache.$folder.is_using_default_name = $false
        Write-JsonFile $lsPath $ls
        $changed = $true
    }
    # Preferences
    $prefPath = Join-Path (Join-Path $script:UserData $folder) "Preferences"
    $prefs = Read-JsonFile $prefPath
    if ($prefs) {
        if (-not (Test-Path "$prefPath.bak-picker")) { Copy-Item $prefPath "$prefPath.bak-picker" -ErrorAction SilentlyContinue }
        if (-not $prefs.profile) { $prefs | Add-Member -NotePropertyName profile -NotePropertyValue ([PSCustomObject]@{}) }
        if ($prefs.profile.PSObject.Properties.Name -contains "name") { $prefs.profile.name = $newName }
        else { $prefs.profile | Add-Member -NotePropertyName name -NotePropertyValue $newName }
        Write-JsonFile $prefPath $prefs
        $changed = $true
    }
    return $changed
}


# Spell-checked input (WPF TextBox hosted in WinForms): red squiggle on
# wrong spelling, right click for suggestions. Language en-US.
function New-SpellInput($parent, $x, $y, $w, $h, $multiline, $isCombo) {
    $hostCtl = New-Object System.Windows.Forms.Integration.ElementHost
    $hostCtl.Location = New-Object System.Drawing.Point($x, $y)
    $hostCtl.Size = New-Object System.Drawing.Size($w, $h)
    if ($isCombo) {
        $box = New-Object System.Windows.Controls.ComboBox
        $box.IsEditable = $true
    } else {
        $box = New-Object System.Windows.Controls.TextBox
        if ($multiline) {
            $box.AcceptsReturn = $true
            $box.TextWrapping = [System.Windows.TextWrapping]::Wrap
            $box.VerticalScrollBarVisibility = [System.Windows.Controls.ScrollBarVisibility]::Auto
        }
    }
    $box.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe UI")
    $box.FontSize = 14
    $box.Padding = New-Object System.Windows.Thickness(6, 3, 6, 3)
    $box.VerticalContentAlignment = if ($multiline) { [System.Windows.VerticalAlignment]::Top } else { [System.Windows.VerticalAlignment]::Center }
    $box.Language = [System.Windows.Markup.XmlLanguage]::GetLanguage("en-US")
    if (-not $isCombo) { [System.Windows.Controls.SpellCheck]::SetIsEnabled($box, $true) }
    $hostCtl.Child = $box
    $parent.Controls.Add($hostCtl)
    return [PSCustomObject]@{ Box = $box; Host = $hostCtl }
}

# ---------------- UI ----------------
$bg = [System.Drawing.Color]::FromArgb(245, 247, 250)
$accent = [System.Drawing.Color]::FromArgb(26, 115, 232)
$dark = [System.Drawing.Color]::FromArgb(32, 33, 36)
$muted = [System.Drawing.Color]::FromArgb(95, 99, 104)

$form = New-Object System.Windows.Forms.Form
$form.Text = "Chrome Profile Picker"
$form.Size = New-Object System.Drawing.Size(1380, 800)
$form.StartPosition = "CenterScreen"
$form.MinimumSize = New-Object System.Drawing.Size(980, 560)
$form.BackColor = $bg
$form.Font = New-Object System.Drawing.Font("Segoe UI", 10.5)
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi

$title = New-Object System.Windows.Forms.Label
$title.Text = "Chrome Profiles"
$title.Font = New-Object System.Drawing.Font("Segoe UI", 18, [System.Drawing.FontStyle]::Bold)
$title.ForeColor = $dark
$title.Location = New-Object System.Drawing.Point(18, 12)
$title.AutoSize = $true
$form.Controls.Add($title)

$subtitle = New-Object System.Windows.Forms.Label
$subtitle.Text = "Double click to open a profile. Edit name, subscription, status and note on the right."
$subtitle.ForeColor = $muted
$subtitle.Location = New-Object System.Drawing.Point(20, 48)
$subtitle.AutoSize = $true
$form.Controls.Add($subtitle)

$searchInput = New-SpellInput $form 18 78 430 30 $false $false
$search = $searchInput.Box

$searchHint = New-Object System.Windows.Forms.Label
$searchHint.Text = "Search: email, name, subscription, note..."
$searchHint.ForeColor = $muted
$searchHint.Location = New-Object System.Drawing.Point(456, 84)
$searchHint.Visible = $false
$searchHint.AutoSize = $true
$form.Controls.Add($searchHint)

function New-Button($text, $x, $y, $w, $primary) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text
    $b.Location = New-Object System.Drawing.Point($x, $y)
    $b.Size = New-Object System.Drawing.Size($w, 34)
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.FlatAppearance.BorderSize = 1
    if ($primary) {
        $b.BackColor = $accent; $b.ForeColor = [System.Drawing.Color]::White
        $b.FlatAppearance.BorderColor = $accent
        $b.Font = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
    } else {
        $b.BackColor = [System.Drawing.Color]::White; $b.ForeColor = $dark
        $b.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(218, 220, 224)
    }
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    return $b
}

$refreshBtn = New-Button "Refresh" 460 76 110 $false
$form.Controls.Add($refreshBtn)
$openBtn = New-Button "Open Profile" 582 76 160 $true
$form.Controls.Add($openBtn)
$themeBtn = New-Button "Dark Mode" 752 76 120 $false
$form.Controls.Add($themeBtn)
$clearFiltersBtn = New-Button "Clear Filters" 884 76 130 $false
$clearFiltersBtn.Visible = $false
$form.Controls.Add($clearFiltersBtn)

# --- Table ---
$grid = New-Object System.Windows.Forms.DataGridView
$grid.Location = New-Object System.Drawing.Point(18, 120)
$grid.Size = New-Object System.Drawing.Size(880, 620)
$grid.Anchor = "Top,Bottom,Left,Right"
$grid.BackgroundColor = [System.Drawing.Color]::White
$grid.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$grid.GridColor = [System.Drawing.Color]::FromArgb(232, 234, 237)
$grid.RowHeadersVisible = $false
$grid.AllowUserToAddRows = $false
$grid.AllowUserToDeleteRows = $false
$grid.ReadOnly = $true
$grid.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
$grid.MultiSelect = $false
$grid.AutoSizeColumnsMode = [System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::Fill
$grid.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical
$grid.ColumnHeadersHeight = 38
$grid.RowTemplate.Height = 34
$grid.DefaultCellStyle.Padding = New-Object System.Windows.Forms.Padding(6, 0, 6, 0)
$grid.Font = New-Object System.Drawing.Font("Segoe UI", 10)
$grid.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
$grid.ColumnHeadersDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(241, 243, 244)
$grid.ColumnHeadersDefaultCellStyle.ForeColor = $dark
$grid.EnableHeadersVisualStyles = $false
$grid.DefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(210, 227, 252)
$grid.DefaultCellStyle.SelectionForeColor = $dark
$grid.AlternatingRowsDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(248, 249, 250)

$cols = @(
    @("Email", "Email", 250),
    @("ProfileName", "Profile", 160),
    @("AccountName", "Account", 120),
    @("Subscription", "Plan", 90),
    @("Status", "Status", 80),
    @("Note", "Note", 120),
    @("Folder", "Folder", 115)
)
foreach ($c in $cols) {
    $col = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
    $col.Name = $c[0]; $col.HeaderText = "$($c[1]) ▾"; $col.Tag = $c[1]; $col.FillWeight = $c[2]; $col.MinimumWidth = 65
    $col.SortMode = [System.Windows.Forms.DataGridViewColumnSortMode]::Programmatic
    [void]$grid.Columns.Add($col)
}
$form.Controls.Add($grid)

# --- Edit panel (right) ---
$panel = New-Object System.Windows.Forms.Panel
$panel.Location = New-Object System.Drawing.Point(916, 120)
$panel.Size = New-Object System.Drawing.Size(380, 620)
$panel.AutoScroll = $true
$panel.Anchor = "Top,Bottom,Right"
$panel.BackColor = [System.Drawing.Color]::White
$panel.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$form.Controls.Add($panel)

function Add-PanelLabel($text, $y) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text
    $l.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
    $l.ForeColor = $dark
    $l.Location = New-Object System.Drawing.Point(16, $y)
    $l.AutoSize = $true
    $panel.Controls.Add($l)
    return $l
}

$panelTitle = Add-PanelLabel "Edit Profile" 14
$panelTitle.Font = New-Object System.Drawing.Font("Segoe UI", 13, [System.Drawing.FontStyle]::Bold)

$editBtn = New-Button "Edit" 280 12 84 $false
$editBtn.Size = New-Object System.Drawing.Size(84, 32)
$editBtn.Anchor = "Top,Right"
$panel.Controls.Add($editBtn)
$selInfo = New-Object System.Windows.Forms.Label
$selInfo.Text = "Select a profile"
$selInfo.ForeColor = $muted
$selInfo.Location = New-Object System.Drawing.Point(16, 48)
$selInfo.Size = New-Object System.Drawing.Size(348, 30)
$panel.Controls.Add($selInfo)

$nameLabel = Add-PanelLabel "Profile Name" 84
$nameInput = New-SpellInput $panel 16 112 348 32 $false $false
$nameBox = $nameInput.Box

$subLabel = Add-PanelLabel "Subscription (type your own)" 154
$subBox = New-Object System.Windows.Forms.ComboBox
$subBox.Location = New-Object System.Drawing.Point(16, 182)
$subBox.Size = New-Object System.Drawing.Size(348, 32)
$subBox.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDown
$subBox.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$subBox.DrawMode = [System.Windows.Forms.DrawMode]::OwnerDrawFixed
$subBox.ItemHeight = 26
$panel.Controls.Add($subBox)
$subViewBox = New-Object System.Windows.Forms.TextBox
$subViewBox.Location = New-Object System.Drawing.Point(16, 182)
$subViewBox.Size = New-Object System.Drawing.Size(348, 32)
$subViewBox.ReadOnly = $true
$subViewBox.TabStop = $false
$subViewBox.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$panel.Controls.Add($subViewBox)
$subInput = [PSCustomObject]@{ Box = $subBox; Host = $subBox }
$script:Options.Subscriptions | ForEach-Object { [void]$subBox.Items.Add($_) }

$statusLabelP = Add-PanelLabel "Status / Mark" 224
$statusBox = New-Object System.Windows.Forms.ComboBox
$statusBox.Location = New-Object System.Drawing.Point(16, 252)
$statusBox.Size = New-Object System.Drawing.Size(348, 32)
$statusBox.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDown
$statusBox.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$statusBox.DrawMode = [System.Windows.Forms.DrawMode]::OwnerDrawFixed
$statusBox.ItemHeight = 26
$panel.Controls.Add($statusBox)
$statusViewBox = New-Object System.Windows.Forms.TextBox
$statusViewBox.Location = New-Object System.Drawing.Point(16, 252)
$statusViewBox.Size = New-Object System.Drawing.Size(348, 32)
$statusViewBox.ReadOnly = $true
$statusViewBox.TabStop = $false
$statusViewBox.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$panel.Controls.Add($statusViewBox)
$statusInput = [PSCustomObject]@{ Box = $statusBox; Host = $statusBox }
$script:Options.Statuses | ForEach-Object { [void]$statusBox.Items.Add($_) }

$noteLabel = Add-PanelLabel "Note / Review" 294
$noteInput = New-SpellInput $panel 16 322 348 56 $true $false
$noteBox = $noteInput.Box

$passLabel = Add-PanelLabel "Password" 388
$passBox = New-Object System.Windows.Forms.TextBox
$passBox.Location = New-Object System.Drawing.Point(16, 416)
$passBox.Size = New-Object System.Drawing.Size(196, 30)
$passBox.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$passBox.UseSystemPasswordChar = $true
$panel.Controls.Add($passBox)
$showPassBtn = New-Button "Show" 220 415 70 $false
$showPassBtn.Size = New-Object System.Drawing.Size(70, 30)
$showPassBtn.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
$panel.Controls.Add($showPassBtn)
$copyPassBtn = New-Button "Copy" 296 415 68 $false
$copyPassBtn.Size = New-Object System.Drawing.Size(68, 30)
$copyPassBtn.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
$panel.Controls.Add($copyPassBtn)

$authLabel = Add-PanelLabel "Authenticator / 2FA Secret" 456
$authInput = New-SpellInput $panel 16 484 348 32 $false $false
$authBox = $authInput.Box

$backupLabel = Add-PanelLabel "Backup Codes" 526
$backupInput = New-SpellInput $panel 16 554 348 58 $true $false
$backupBox = $backupInput.Box

$saveBtn = New-Button "Save" 16 626 348 $true
$saveBtn.Size = New-Object System.Drawing.Size(348, 40)
$panel.Controls.Add($saveBtn)

$panelHint = New-Object System.Windows.Forms.Label
$panelHint.Text = "Close Chrome before renaming. Credentials are encrypted for this Windows user."
$panelHint.ForeColor = $muted
$panelHint.Location = New-Object System.Drawing.Point(16, 674)
$panelHint.Visible = $false
$panelHint.Size = New-Object System.Drawing.Size(348, 36)
$panel.Controls.Add($panelHint)

$comboDrawHandler = {
    param($sender, $e)
    $darkMode = ($script:Options.Theme -eq "Dark")
    $bgC = if ($darkMode) { [System.Drawing.Color]::FromArgb(48, 49, 52) } else { [System.Drawing.Color]::White }
    $fgC = if ($darkMode) { [System.Drawing.Color]::FromArgb(232, 234, 237) } else { [System.Drawing.Color]::FromArgb(32, 33, 36) }
    $selBg = [System.Drawing.Color]::FromArgb(26, 115, 232)
    $isSel = (($e.State -band [System.Windows.Forms.DrawItemState]::Selected) -eq [System.Windows.Forms.DrawItemState]::Selected)
    $brushBg = New-Object System.Drawing.SolidBrush($(if ($isSel) { $selBg } else { $bgC }))
    $brushFg = New-Object System.Drawing.SolidBrush($(if ($isSel) { [System.Drawing.Color]::White } else { $fgC }))
    $e.Graphics.FillRectangle($brushBg, $e.Bounds)
    if ($e.Index -ge 0) {
        $txt = [string]$sender.Items[$e.Index]
        $sf = New-Object System.Drawing.StringFormat
        $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
        $rect = New-Object System.Drawing.RectangleF(($e.Bounds.X + 6), $e.Bounds.Y, ($e.Bounds.Width - 10), $e.Bounds.Height)
        $e.Graphics.DrawString($txt, $sender.Font, $brushFg, $rect, $sf)
        $sf.Dispose()
    }
    $brushBg.Dispose()
    $brushFg.Dispose()
}
$subBox.Add_DrawItem($comboDrawHandler)
$statusBox.Add_DrawItem($comboDrawHandler)

foreach ($ctl in @($nameInput.Host, $subInput.Host, $subViewBox, $statusInput.Host, $statusViewBox, $noteInput.Host, $authInput.Host, $backupInput.Host, $saveBtn, $selInfo, $panelHint)) {
    $ctl.Anchor = "Top,Left,Right"
}
$showPassBtn.Anchor = "Top,Right"
$copyPassBtn.Anchor = "Top,Right"
$passBox.Anchor = "Top,Left,Right"

$statusLabel = New-Object System.Windows.Forms.Label
$statusLabel.Location = New-Object System.Drawing.Point(18, 752)
$statusLabel.Size = New-Object System.Drawing.Size(1194, 26)
$statusLabel.Anchor = "Bottom,Left,Right"
$statusLabel.ForeColor = $muted
$form.Controls.Add($statusLabel)

$script:allProfiles = @()
$script:selected = $null


function Set-RowColor($row, $p) {
    $darkMode = ($script:Options.Theme -eq "Dark")
    $rowBg = $null
    $rowFg = $null
    if ($p.Status -eq "Problem") {
        $rowBg = if ($darkMode) { [System.Drawing.Color]::FromArgb(140, 28, 36) } else { [System.Drawing.Color]::FromArgb(253, 214, 214) }
        $rowFg = if ($darkMode) { [System.Drawing.Color]::FromArgb(255, 255, 255) } else { [System.Drawing.Color]::FromArgb(120, 14, 20) }
    }
    elseif ($p.Status -eq "Sold") { $rowBg = if ($darkMode) { [System.Drawing.Color]::FromArgb(74, 35, 35) } else { [System.Drawing.Color]::FromArgb(252, 232, 230) } }
    elseif ($p.Status -eq "Available") { $rowBg = if ($darkMode) { [System.Drawing.Color]::FromArgb(30, 60, 40) } else { [System.Drawing.Color]::FromArgb(230, 244, 234) } }
    elseif ($p.Status -eq "Personal") { $rowBg = if ($darkMode) { [System.Drawing.Color]::FromArgb(40, 44, 74) } else { [System.Drawing.Color]::FromArgb(232, 234, 246) } }
    elseif ($p.Status -eq "Reserved") { $rowBg = if ($darkMode) { [System.Drawing.Color]::FromArgb(74, 62, 25) } else { [System.Drawing.Color]::FromArgb(254, 247, 224) } }
    if ($rowBg) {
        $row.DefaultCellStyle.BackColor = $rowBg
        $row.DefaultCellStyle.ForeColor = if ($rowFg) { $rowFg } elseif ($darkMode) { [System.Drawing.Color]::FromArgb(232, 234, 237) } else { [System.Drawing.Color]::FromArgb(32, 33, 36) }
    } else {
        $row.DefaultCellStyle.BackColor = [System.Drawing.Color]::Empty
        $row.DefaultCellStyle.ForeColor = [System.Drawing.Color]::Empty
    }
}
function Recolor-Rows {
    foreach ($row in $grid.Rows) { if ($row.Tag) { Set-RowColor $row $row.Tag } }
}

$script:ColFilters = @{}
$script:SortCol = ""
$script:SortAsc = $true

function Get-ProfileField($p, $colName) {
    switch ($colName) {
        "Email"        { return [string]$p.Email }
        "ProfileName"  { return [string]$p.ProfileName }
        "AccountName"  { return [string]$p.AccountName }
        "Subscription" { return [string]$p.Subscription }
        "Status"       { return [string]$p.Status }
        "Note"         { return [string]$p.Note }
        "Folder"       { return [string]$p.Folder }
        default        { return "" }
    }
}

function Update-HeaderTexts {
    foreach ($col in $grid.Columns) {
        $base = [string]$col.Tag
        if ($script:ColFilters.ContainsKey($col.Name)) {
            $col.HeaderText = "$base [F] ▾"
        } else {
            $col.HeaderText = "$base ▾"
        }
    }
    $clearFiltersBtn.Visible = ($script:ColFilters.Count -gt 0)
}

function Show-ColumnFilterMenu($colIndex) {
    if ($colIndex -lt 0 -or $colIndex -ge $grid.Columns.Count) { return }
    $col = $grid.Columns[$colIndex]
    $colName = $col.Name
    $darkMode = ($script:Options.Theme -eq "Dark")

    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $menu.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $menu.ShowCheckMargin = $true
    $menu.ShowImageMargin = $false
    $menu.MaximumSize = New-Object System.Drawing.Size(340, 420)
    if ($darkMode) {
        $menu.BackColor = [System.Drawing.Color]::FromArgb(41, 42, 45)
        $menu.ForeColor = [System.Drawing.Color]::FromArgb(232, 234, 237)
    } else {
        $menu.BackColor = [System.Drawing.Color]::White
        $menu.ForeColor = [System.Drawing.Color]::FromArgb(32, 33, 36)
    }

    $activeVal = if ($script:ColFilters.ContainsKey($colName)) { $script:ColFilters[$colName] } else { $null }

    $allItem = New-Object System.Windows.Forms.ToolStripMenuItem("Show All")
    $allItem.Checked = ($null -eq $activeVal)
    $allItem.Tag = $colName
    $allItem.Add_Click({
        param($s, $e)
        $script:ColFilters.Remove($s.Tag)
        Update-HeaderTexts
        Show-Profiles
    })
    [void]$menu.Items.Add($allItem)

    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

    $sortAscItem = New-Object System.Windows.Forms.ToolStripMenuItem("Sort A → Z")
    $sortAscItem.Tag = $colName
    $sortAscItem.Add_Click({
        param($s, $e)
        $script:SortCol = $s.Tag; $script:SortAsc = $true
        Show-Profiles
    })
    [void]$menu.Items.Add($sortAscItem)

    $sortDescItem = New-Object System.Windows.Forms.ToolStripMenuItem("Sort Z → A")
    $sortDescItem.Tag = $colName
    $sortDescItem.Add_Click({
        param($s, $e)
        $script:SortCol = $s.Tag; $script:SortAsc = $false
        Show-Profiles
    })
    [void]$menu.Items.Add($sortDescItem)

    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

    # Count unique values across all profiles
    $counts = @{}
    foreach ($p in $script:allProfiles) {
        $v = (Get-ProfileField $p $colName).Trim()
        if (-not $v) { $v = "(Blank)" }
        if ($counts.ContainsKey($v)) { $counts[$v]++ } else { $counts[$v] = 1 }
    }

    foreach ($v in ($counts.Keys | Sort-Object)) {
        $label = "$v  ($($counts[$v]))"
        $item = New-Object System.Windows.Forms.ToolStripMenuItem($label)
        $item.Checked = ($activeVal -eq $v)
        $item.Tag = [PSCustomObject]@{ Col = $colName; Val = $v }
        $item.Add_Click({
            param($s, $e)
            $t = $s.Tag
            if ($script:ColFilters.ContainsKey($t.Col) -and $script:ColFilters[$t.Col] -eq $t.Val) {
                $script:ColFilters.Remove($t.Col)
            } else {
                $script:ColFilters[$t.Col] = $t.Val
            }
            Update-HeaderTexts
            Show-Profiles
        })
        [void]$menu.Items.Add($item)
    }

    $rect = $grid.GetCellDisplayRectangle($colIndex, -1, $false)
    $pt = $grid.PointToScreen((New-Object System.Drawing.Point($rect.Left, $rect.Bottom)))
    $menu.Show($pt)
}

$grid.Add_ColumnHeaderMouseClick({
    param($s, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        Show-ColumnFilterMenu $e.ColumnIndex
    }
})

$clearFiltersBtn.Add_Click({
    $script:ColFilters.Clear()
    $script:SortCol = ""
    Update-HeaderTexts
    Show-Profiles
    Show-Toast "All filters cleared."
})

function Show-Profiles {
    $q = $search.Text.Trim().ToLower()
    $grid.Rows.Clear()

    $list = @($script:allProfiles)
    if ($script:SortCol) {
        $sc = $script:SortCol
        if ($script:SortAsc) {
            $list = @($list | Sort-Object { Get-ProfileField $_ $sc })
        } else {
            $list = @($list | Sort-Object { Get-ProfileField $_ $sc } -Descending)
        }
    }

    $shown = 0
    foreach ($p in $list) {
        $hay = "$($p.Email) $($p.ProfileName) $($p.AccountName) $($p.Subscription) $($p.Status) $($p.Note) $($p.Folder)".ToLower()
        if ($q -and -not $hay.Contains($q)) { continue }

        $passFilter = $true
        foreach ($fk in $script:ColFilters.Keys) {
            $fv = (Get-ProfileField $p $fk).Trim()
            if (-not $fv) { $fv = "(Blank)" }
            if ($fv -ne $script:ColFilters[$fk]) { $passFilter = $false; break }
        }
        if (-not $passFilter) { continue }

        $idx = $grid.Rows.Add($p.Email, $p.ProfileName, $p.AccountName, $p.Subscription, $p.Status, $p.Note, $p.Folder)
        $grid.Rows[$idx].Tag = $p
        Set-RowColor $grid.Rows[$idx] $p
        $shown++
    }
    $filterInfo = if ($script:ColFilters.Count -gt 0) { "    |    Filters active: $($script:ColFilters.Count)" } else { "" }
    $statusLabel.Text = "Total profiles: $($script:allProfiles.Count)    |    Showing: $shown$filterInfo    |    Click column header to filter"
    if ($grid.Rows.Count -gt 0) {
        $grid.Rows[0].Selected = $true
        Update-EditPanel
    }
}

function Load-Profiles {
    function Load-Options {
    $opts = @{ Theme = "Light"; Subscriptions = @("Standard", "Pro", "Plus", "Free", "Trial", "Expired")
               Statuses = @("", "Available", "Sold", "Reserved", "In Use", "Expired", "Problem", "Personal") }
    $obj = Read-JsonFile $script:OptionsFile
    if ($obj) {
        if ($obj.theme) { $opts.Theme = [string]$obj.theme }
        if ($obj.subscriptions) { foreach ($v in @($obj.subscriptions)) { if ($v -and $opts.Subscriptions -notcontains [string]$v) { $opts.Subscriptions += [string]$v } } }
        if ($obj.statuses) { foreach ($v in @($obj.statuses)) { if ($v -and $opts.Statuses -notcontains [string]$v) { $opts.Statuses += [string]$v } } }
    }
    return $opts
}

function Save-Options($opts) {
    $out = [ordered]@{ theme = $opts.Theme; subscriptions = @($opts.Subscriptions); statuses = @($opts.Statuses | Where-Object { $_ }) }
    Write-JsonFile $script:OptionsFile ([PSCustomObject]$out)
}

function Add-Option($list, $value) {
    if ($value -and $list -notcontains $value) { return @($list) + $value }
    return @($list)
}

$script:Meta = Load-Meta
$script:Options = Load-Options
    $script:allProfiles = @(Get-Profiles)
    Show-Profiles
    if ($script:allProfiles.Count -eq 0) {
        $statusLabel.Text = "No Chrome profile found. Check that Chrome is installed."
    }
}

function Update-EditPanel {
    if ($grid.SelectedRows.Count -eq 0) { $script:selected = $null; return }
    $p = $grid.SelectedRows[0].Tag
    $script:selected = $p
    $selInfo.Text = "$($p.Email)  ($($p.Folder))"
    $nameBox.Text = $p.ProfileName
    $subBox.Text = $p.Subscription
    $subViewBox.Text = $p.Subscription
    $statusBox.Text = $p.Status
    $statusViewBox.Text = $p.Status
    $noteBox.Text = $p.Note
    $passBox.Text = Unprotect-Text $p.PasswordEnc
    $passBox.UseSystemPasswordChar = $true
    $showPassBtn.Text = "Show"
    $authBox.Text = Unprotect-Text $p.AuthEnc
    $backupBox.Text = Unprotect-Text $p.BackupEnc
    Layout-Panel
    Set-EditMode $false
}

function Open-Selected {
    if (-not $script:selected) { return }
    $p = $script:selected
    $chrome = Get-ChromeExe
    if (-not $chrome) {
        [System.Windows.Forms.MessageBox]::Show("chrome.exe not found. Check your Chrome installation.", "Chrome Profile Picker")
        return
    }
    Start-Process $chrome -ArgumentList "--profile-directory=`"$($p.Folder)`""
    Show-Toast "Opening profile: $($p.Email)"
}

function Save-Selected {
    if (-not $script:selected) {
        [System.Windows.Forms.MessageBox]::Show("Select a profile first.", "Chrome Profile Picker")
        return
    }
    $p = $script:selected
    $newName = $nameBox.Text.Trim()
    $script:Meta[$p.Folder] = @{
        Subscription = $subBox.Text.Trim()
        Status       = $statusBox.Text.Trim()
        Note         = $noteBox.Text.Trim()
        CustomName   = $newName
        PasswordEnc  = Protect-Text $passBox.Text
        AuthEnc      = Protect-Text $authBox.Text.Trim()
        BackupEnc    = Protect-Text $backupBox.Text.Trim()
    }
    Save-Meta $script:Meta
    $script:Options.Subscriptions = Add-Option $script:Options.Subscriptions $subBox.Text.Trim()
    $script:Options.Statuses = Add-Option $script:Options.Statuses $statusBox.Text.Trim()
    Save-Options $script:Options
    $subBox.Items.Clear(); $script:Options.Subscriptions | ForEach-Object { [void]$subBox.Items.Add($_) }
    $statusBox.Items.Clear(); $script:Options.Statuses | ForEach-Object { [void]$statusBox.Items.Add($_) }

    $chromeMsg = ""
    if ($newName -and $newName -ne $p.ChromeName) {
        try {
            if (Set-ChromeProfileName $p.Folder $newName) {
                $chromeMsg = " Name also changed inside Chrome."
            }
        } catch {
            $chromeMsg = " Name not changed inside Chrome, but saved here."
        }
    }
    $keepFolder = $p.Folder
    Load-Profiles
    foreach ($row in $grid.Rows) {
        if ($row.Tag.Folder -eq $keepFolder) {
            $row.Selected = $true
            $grid.CurrentCell = $row.Cells[0]
            Update-EditPanel
            break
        }
    }
    Set-EditMode $false
    Show-Toast "Saved: $($p.Email).$chromeMsg"
}

$search.Add_TextChanged({ Show-Profiles })
$refreshBtn.Add_Click({ Load-Profiles; Show-Toast "Profiles refreshed." })
$openBtn.Add_Click({ Open-Selected })
$saveBtn.Add_Click({ Save-Selected })
$showPassBtn.Add_Click({
    $passBox.UseSystemPasswordChar = -not $passBox.UseSystemPasswordChar
    $showPassBtn.Text = if ($passBox.UseSystemPasswordChar) { "Show" } else { "Hide" }
})
$copyPassBtn.Add_Click({
    if ($passBox.Text) { [System.Windows.Forms.Clipboard]::SetText($passBox.Text); Show-Toast "Password copied." }
})
$grid.Add_SelectionChanged({ Update-EditPanel })
$grid.Add_CellDoubleClick({ Open-Selected })
$grid.Add_KeyDown({
    if ($_.KeyCode -eq "Enter") { $_.Handled = $true; Open-Selected }
})


# In-app toast notification, bottom right, auto hide
$toast = New-Object System.Windows.Forms.Label
$toast.AutoSize = $false
$toast.Size = New-Object System.Drawing.Size(420, 44)
$toast.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
$toast.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
$toast.BackColor = [System.Drawing.Color]::FromArgb(32, 33, 36)
$toast.ForeColor = [System.Drawing.Color]::White
$toast.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$toast.Padding = New-Object System.Windows.Forms.Padding(14, 0, 14, 0)
$toast.Visible = $false
$form.Controls.Add($toast)
$toastTimer = New-Object System.Windows.Forms.Timer
$toastTimer.Interval = 2600
$toastTimer.Add_Tick({ $toast.Visible = $false; $toastTimer.Stop() })
function Show-Toast($message) {
    $toast.Text = $message
    $toast.Location = New-Object System.Drawing.Point(($form.ClientSize.Width - $toast.Width - 24), ($form.ClientSize.Height - $toast.Height - 24))
    $toast.Anchor = "Bottom,Right"
    $toast.BringToFront()
    $toast.Visible = $true
    $toastTimer.Stop(); $toastTimer.Start()
    $statusLabel.Text = $message
}



$script:EditMode = $false
function Update-SaveButtonStyle {
    $darkMode = ($script:Options.Theme -eq "Dark")
    if ($script:EditMode) {
        $saveBtn.BackColor = $accent
        $saveBtn.ForeColor = [System.Drawing.Color]::White
        $saveBtn.FlatAppearance.BorderColor = $accent
    } else {
        $saveBtn.BackColor = if ($darkMode) { [System.Drawing.Color]::FromArgb(55, 58, 63) } else { [System.Drawing.Color]::FromArgb(228, 231, 235) }
        $saveBtn.ForeColor = if ($darkMode) { [System.Drawing.Color]::FromArgb(154, 160, 166) } else { [System.Drawing.Color]::FromArgb(120, 125, 130) }
        $saveBtn.FlatAppearance.BorderColor = if ($darkMode) { [System.Drawing.Color]::FromArgb(80, 84, 90) } else { [System.Drawing.Color]::FromArgb(200, 204, 210) }
    }
}
function Set-EditMode($on) {
    $script:EditMode = $on
    foreach ($b in @($nameBox, $noteBox, $authBox, $backupBox)) { $b.IsReadOnly = -not $on }
    $subBox.Visible = $on
    $subBox.Enabled = $on
    $subViewBox.Visible = -not $on
    $statusBox.Visible = $on
    $statusBox.Enabled = $on
    $statusViewBox.Visible = -not $on
    $passBox.ReadOnly = -not $on
    $saveBtn.Enabled = $on
    $editBtn.Text = if ($on) { "Cancel" } else { "Edit" }
    Update-SaveButtonStyle
}
$editBtn.Add_Click({
    if ($script:EditMode) {
        Update-EditPanel
        Set-EditMode $false
        Show-Toast "Edit cancelled."
    } else {
        Set-EditMode $true
        Show-Toast "Edit mode on. Change and Save."
        $nameBox.Focus()
    }
})

# Note and Backup boxes grow with text so the full text stays visible.
function Get-BoxHeight($text, $minH) {
    if (-not $text) { return $minH }
    $lines = 0
    foreach ($line in ($text -split "`n")) {
        $lines += [Math]::Max(1, [Math]::Ceiling($line.Length / 42))
    }
    $h = 14 + ($lines * 20)
    if ($h -lt $minH) { $h = $minH }
    if ($h -gt 180) { $h = 180 }
    return $h
}
function Layout-Panel {
    $noteH = Get-BoxHeight $noteBox.Text 56
    $noteInput.Host.Height = $noteH
    $y = 322 + $noteH + 14
    $passLabel.Location = New-Object System.Drawing.Point(16, $y)
    $passBox.Location = New-Object System.Drawing.Point(16, ($y + 28))
    $showPassBtn.Location = New-Object System.Drawing.Point(220, ($y + 27))
    $copyPassBtn.Location = New-Object System.Drawing.Point(296, ($y + 27))
    $y = $y + 70
    $authLabel.Location = New-Object System.Drawing.Point(16, $y)
    $authInput.Host.Location = New-Object System.Drawing.Point(16, ($y + 28))
    $y = $y + 70
    $backupLabel.Location = New-Object System.Drawing.Point(16, $y)
    $backupH = Get-BoxHeight $backupBox.Text 58
    $backupInput.Host.Location = New-Object System.Drawing.Point(16, ($y + 28))
    $backupInput.Host.Height = $backupH
    $y = $y + 28 + $backupH + 18
    $saveBtn.Location = New-Object System.Drawing.Point(16, $y)
    $panelHint.Location = New-Object System.Drawing.Point(16, ($y + 48))
}
$noteBox.Add_TextChanged({ Layout-Panel })
$backupBox.Add_TextChanged({ Layout-Panel })


# Dark title bar and scrollbars in dark mode (Windows DWM + UxTheme)
try {
    Add-Type @"
using System;
using System.Runtime.InteropServices;
public class TitleBarHelper {
    [DllImport("dwmapi.dll")]
    public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)]
    public static extern int SetWindowTheme(IntPtr hwnd, string pszSubAppName, string pszSubIdList);
}
"@
} catch {}
function Set-TitleBarTheme {
    try {
        $darkMode = ($script:Options.Theme -eq "Dark")
        $val = if ($darkMode) { 1 } else { 0 }
        [void][TitleBarHelper]::DwmSetWindowAttribute($form.Handle, 20, [ref]$val, 4)
        [void][TitleBarHelper]::DwmSetWindowAttribute($form.Handle, 19, [ref]$val, 4)
        $themeName = if ($darkMode) { "DarkMode_Explorer" } else { "Explorer" }
        [void][TitleBarHelper]::SetWindowTheme($panel.Handle, $themeName, $null)
        [void][TitleBarHelper]::SetWindowTheme($grid.Handle, $themeName, $null)
        foreach ($c in $grid.Controls) {
            [void][TitleBarHelper]::SetWindowTheme($c.Handle, $themeName, $null)
        }
    } catch {}
}

function Apply-Theme {
    $darkMode = ($script:Options.Theme -eq "Dark")
    if ($darkMode) {
        $formBg = [System.Drawing.Color]::FromArgb(32, 33, 36)
        $surface = [System.Drawing.Color]::FromArgb(41, 42, 45)
        $surfaceAlt = [System.Drawing.Color]::FromArgb(48, 49, 52)
        $text = [System.Drawing.Color]::FromArgb(232, 234, 237)
        $mutedC = [System.Drawing.Color]::FromArgb(154, 160, 166)
        $border = [System.Drawing.Color]::FromArgb(95, 99, 104)
        $themeBtn.Text = "Light Mode"
    } else {
        $formBg = [System.Drawing.Color]::FromArgb(245, 247, 250)
        $surface = [System.Drawing.Color]::White
        $surfaceAlt = [System.Drawing.Color]::FromArgb(248, 249, 250)
        $text = [System.Drawing.Color]::FromArgb(32, 33, 36)
        $mutedC = [System.Drawing.Color]::FromArgb(95, 99, 104)
        $border = [System.Drawing.Color]::FromArgb(218, 220, 224)
        $themeBtn.Text = "Dark Mode"
    }
    $form.BackColor = $formBg
    $panel.BackColor = $surface
    $title.ForeColor = $text
    $subtitle.ForeColor = $mutedC
    $statusLabel.ForeColor = $mutedC
    $selInfo.ForeColor = $mutedC
    $panelHint.ForeColor = $mutedC
    foreach ($ctl in $panel.Controls) {
        if ($ctl -is [System.Windows.Forms.Label]) {
            if ($ctl -ne $selInfo -and $ctl -ne $panelHint) { $ctl.ForeColor = $text }
        } elseif ($ctl -is [System.Windows.Forms.TextBox] -or $ctl -is [System.Windows.Forms.ComboBox]) {
            $ctl.BackColor = $surfaceAlt; $ctl.ForeColor = $text
        }
    }
    $wpfBg = New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.Color]::FromArgb($surfaceAlt.A, $surfaceAlt.R, $surfaceAlt.G, $surfaceAlt.B))
    $wpfFg = New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.Color]::FromArgb($text.A, $text.R, $text.G, $text.B))
    $wpfBorder = New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.Color]::FromArgb($border.A, $border.R, $border.G, $border.B))
    foreach ($wb in @($search, $nameBox, $noteBox, $authBox, $backupBox)) {
        $wb.Background = $wpfBg; $wb.Foreground = $wpfFg; $wb.BorderBrush = $wpfBorder
        $wb.BorderThickness = New-Object System.Windows.Thickness(1)
        if ($wb -is [System.Windows.Controls.TextBox]) { $wb.CaretBrush = $wpfFg }
    }
    foreach ($b in @($refreshBtn, $themeBtn, $clearFiltersBtn, $showPassBtn, $copyPassBtn, $editBtn)) {
        $b.BackColor = $surface; $b.ForeColor = $text; $b.FlatAppearance.BorderColor = $border
    }
    Update-SaveButtonStyle
    $grid.BackgroundColor = $surface
    $grid.GridColor = $border
    $grid.DefaultCellStyle.BackColor = $surface
    $grid.DefaultCellStyle.ForeColor = $text
    $grid.AlternatingRowsDefaultCellStyle.BackColor = $surfaceAlt
    $grid.AlternatingRowsDefaultCellStyle.ForeColor = $text
    $grid.ColumnHeadersDefaultCellStyle.BackColor = $surfaceAlt
    $grid.ColumnHeadersDefaultCellStyle.ForeColor = $text
    $grid.DefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(26, 115, 232)
    $grid.DefaultCellStyle.SelectionForeColor = [System.Drawing.Color]::White
    $grid.Refresh()
    Set-TitleBarTheme
}
$themeBtn.Add_Click({
    $script:Options.Theme = if ($script:Options.Theme -eq "Dark") { "Light" } else { "Dark" }
    Save-Options $script:Options
    Apply-Theme
    Recolor-Rows
    Show-Toast "$($script:Options.Theme) mode on."
})
$form.Add_Shown({ Apply-Theme; Load-Profiles; $search.Focus() })

[void]$form.ShowDialog()
