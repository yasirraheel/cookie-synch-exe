Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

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
        return $text | ConvertFrom-Json
    } catch { return $null }
}

function Get-Profiles {
    $userData = Join-Path $env:LOCALAPPDATA "Google\Chrome\User Data"
    $result = New-Object System.Collections.ArrayList
    if (-not (Test-Path $userData)) { return $result }

    $localState = Read-JsonFile (Join-Path $userData "Local State")
    $infoCache = $null
    if ($localState -and $localState.profile -and $localState.profile.info_cache) {
        $infoCache = $localState.profile.info_cache
    }

    $folders = @()
    if ($infoCache) {
        $folders = @($infoCache.PSObject.Properties.Name)
    }
    # Also catch any profile folder not present in info_cache
    Get-ChildItem $userData -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        if (($_.Name -eq "Default" -or $_.Name -match "^Profile \d+$") -and ($folders -notcontains $_.Name)) {
            $folders += $_.Name
        }
    }

    foreach ($folder in $folders) {
        $info = $null
        if ($infoCache) { $info = $infoCache.$folder }

        $email = ""
        $accountName = ""
        $profileName = ""

        if ($info) {
            if ($info.user_name) { $email = [string]$info.user_name }
            if ($info.gaia_name) { $accountName = [string]$info.gaia_name }
            if ($info.name) { $profileName = [string]$info.name }
        }

        $prefs = Read-JsonFile (Join-Path (Join-Path $userData $folder) "Preferences")
        if ($prefs) {
            if ($prefs.profile -and $prefs.profile.name) { $profileName = [string]$prefs.profile.name }
            if ($prefs.account_info -and $prefs.account_info.Count -gt 0) {
                $acc = $prefs.account_info[0]
                if ($acc.email) { $email = [string]$acc.email }
                if ($acc.full_name) { $accountName = [string]$acc.full_name }
            }
        }

        if (-not $email) { $email = "(koi email login nahi)" }
        if (-not $profileName) { $profileName = $folder }

        $sortKey = 9999
        if ($folder -eq "Default") { $sortKey = 0 }
        elseif ($folder -match "^Profile (\d+)$") { $sortKey = [int]$Matches[1] }

        [void]$result.Add([PSCustomObject]@{
            Email = $email
            ProfileName = $profileName
            AccountName = $accountName
            Folder = $folder
            SortKey = $sortKey
        })
    }
    return @($result | Sort-Object SortKey)
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "Chrome Profile Picker"
$form.Size = New-Object System.Drawing.Size(980, 640)
$form.StartPosition = "CenterScreen"
$form.MinimumSize = New-Object System.Drawing.Size(760, 480)
$form.Font = New-Object System.Drawing.Font("Segoe UI", 11)

$title = New-Object System.Windows.Forms.Label
$title.Text = "Chrome Profiles - email par double click karo, profile khul jaye ga"
$title.Font = New-Object System.Drawing.Font("Segoe UI", 14, [System.Drawing.FontStyle]::Bold)
$title.Location = New-Object System.Drawing.Point(14, 10)
$title.AutoSize = $true
$form.Controls.Add($title)

$searchLabel = New-Object System.Windows.Forms.Label
$searchLabel.Text = "Search:"
$searchLabel.Location = New-Object System.Drawing.Point(14, 52)
$searchLabel.AutoSize = $true
$form.Controls.Add($searchLabel)

$search = New-Object System.Windows.Forms.TextBox
$search.Location = New-Object System.Drawing.Point(80, 48)
$search.Size = New-Object System.Drawing.Size(420, 28)
$form.Controls.Add($search)

$refreshBtn = New-Object System.Windows.Forms.Button
$refreshBtn.Text = "Refresh"
$refreshBtn.Location = New-Object System.Drawing.Point(512, 47)
$refreshBtn.Size = New-Object System.Drawing.Size(100, 30)
$form.Controls.Add($refreshBtn)

$openBtn = New-Object System.Windows.Forms.Button
$openBtn.Text = "Profile Kholain"
$openBtn.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
$openBtn.Location = New-Object System.Drawing.Point(622, 47)
$openBtn.Size = New-Object System.Drawing.Size(150, 30)
$form.Controls.Add($openBtn)

$list = New-Object System.Windows.Forms.ListView
$list.Location = New-Object System.Drawing.Point(14, 90)
$list.Size = New-Object System.Drawing.Size(940, 470)
$list.Anchor = "Top,Bottom,Left,Right"
$list.View = "Details"
$list.FullRowSelect = $true
$list.GridLines = $true
$list.HideSelection = $false
$list.Font = New-Object System.Drawing.Font("Segoe UI", 12)
[void]$list.Columns.Add("Email (poori)", 430)
[void]$list.Columns.Add("Profile Name", 230)
[void]$list.Columns.Add("Account Name", 170)
[void]$list.Columns.Add("Folder", 110)
$form.Controls.Add($list)

$status = New-Object System.Windows.Forms.Label
$status.Location = New-Object System.Drawing.Point(14, 570)
$status.Size = New-Object System.Drawing.Size(940, 24)
$status.Anchor = "Bottom,Left,Right"
$form.Controls.Add($status)

$script:allProfiles = @()

function Show-Profiles {
    $q = $search.Text.Trim().ToLower()
    $list.Items.Clear()
    $shown = 0
    foreach ($p in $script:allProfiles) {
        if ($q -and -not ("$($p.Email) $($p.ProfileName) $($p.AccountName) $($p.Folder)".ToLower().Contains($q))) { continue }
        $item = New-Object System.Windows.Forms.ListViewItem($p.Email)
        [void]$item.SubItems.Add($p.ProfileName)
        [void]$item.SubItems.Add($p.AccountName)
        [void]$item.SubItems.Add($p.Folder)
        $item.Tag = $p
        [void]$list.Items.Add($item)
        $shown++
    }
    $status.Text = "Total profiles: $($script:allProfiles.Count)    |    Nazar aa rahe hain: $shown    |    Double click ya Enter dabao to profile khule ga"
    if ($list.Items.Count -gt 0) { $list.Items[0].Selected = $true }
}

function Load-Profiles {
    $script:allProfiles = @(Get-Profiles)
    Show-Profiles
    if ($script:allProfiles.Count -eq 0) {
        $status.Text = "Koi Chrome profile nahi mila. Chrome install hai ya nahi, check karo."
    }
}

function Open-Selected {
    if ($list.SelectedItems.Count -eq 0) { return }
    $p = $list.SelectedItems[0].Tag
    $chrome = Get-ChromeExe
    if (-not $chrome) {
        [System.Windows.Forms.MessageBox]::Show("chrome.exe nahi mila. Chrome install check karo.", "Chrome Profile Picker")
        return
    }
    Start-Process $chrome -ArgumentList "--profile-directory=`"$($p.Folder)`""
    $status.Text = "Khul raha hai: $($p.Email)  ($($p.Folder))"
}

$search.Add_TextChanged({ Show-Profiles })
$refreshBtn.Add_Click({ Load-Profiles })
$openBtn.Add_Click({ Open-Selected })
$list.Add_DoubleClick({ Open-Selected })
$list.Add_KeyDown({
    if ($_.KeyCode -eq "Enter") { Open-Selected }
})
$form.Add_Shown({ Load-Profiles; $search.Focus() })

[void]$form.ShowDialog()
