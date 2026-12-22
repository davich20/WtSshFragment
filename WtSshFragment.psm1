Set-StrictMode -Version Latest

$script:DefaultColors = @{
    prod = '#dc2626'
    vps  = '#1d4ed8'
    lab  = '#059669'
    home = '#d97706'
}

# Namespace GUID (RFC 4122 DNS), как в Python uuid.uuid5
$script:NamespaceDns = [Guid]'6ba7b810-9dad-11d1-80b4-00c04fd430c8'

function Get-WtSshFragmentPath {
    [CmdletBinding()]
    param(
        [string]$Vendor = 'DavichTools',
        [string]$Package = 'ssh-servers',
        [string]$FilePath
    )

    if ($FilePath) {
        return [System.IO.Path]::GetFullPath($FilePath)
    }

    $base = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { Join-Path $HOME 'AppData\Local' }
    return Join-Path $base "Microsoft\Windows Terminal\Fragments\$Vendor.$Package\servers.json"
}

function Get-DeterministicGuid {
    param([Parameter(Mandatory)][string]$Name)

    $key = 'ssh-fragment:' + $Name.Trim().ToLowerInvariant()
    $nsBytes = $script:NamespaceDns.ToByteArray()
    foreach ($i in 0, 1, 2, 3) {
        $tmp = $nsBytes[$i]; $nsBytes[$i] = $nsBytes[3 - $i]; $nsBytes[3 - $i] = $tmp
    }
    $tmp = $nsBytes[4]; $nsBytes[4] = $nsBytes[5]; $nsBytes[5] = $tmp
    $tmp = $nsBytes[6]; $nsBytes[6] = $nsBytes[7]; $nsBytes[7] = $tmp

    $nameBytes = [System.Text.Encoding]::UTF8.GetBytes($key)
    $sha1 = [System.Security.Cryptography.SHA1]::Create()
    try {
        $null = $sha1.TransformBlock($nsBytes, 0, $nsBytes.Length, $null, 0)
        $null = $sha1.TransformFinalBlock($nameBytes, 0, $nameBytes.Length)
        $hash = $sha1.Hash
    }
    finally {
        $sha1.Dispose()
    }

    $guidBytes = New-Object byte[] 16
    [Array]::Copy($hash, 0, $guidBytes, 0, 16)
    $guidBytes[6] = ($guidBytes[6] -band 0x0f) -bor 0x50
    $guidBytes[8] = ($guidBytes[8] -band 0x3f) -bor 0x80

    $tmp = $guidBytes[0]; $guidBytes[0] = $guidBytes[3]; $guidBytes[3] = $tmp
    $tmp = $guidBytes[1]; $guidBytes[1] = $guidBytes[2]; $guidBytes[2] = $tmp
    $tmp = $guidBytes[4]; $guidBytes[4] = $guidBytes[5]; $guidBytes[5] = $tmp
    $tmp = $guidBytes[6]; $guidBytes[6] = $guidBytes[7]; $guidBytes[7] = $tmp

    '{' + ([Guid]::new($guidBytes)).ToString() + '}'
}

function Resolve-TabColor {
    param([string]$Color)

    if ([string]::IsNullOrWhiteSpace($Color)) {
        return $null
    }

    $v = $Color.Trim().ToLowerInvariant()
    if ($script:DefaultColors.ContainsKey($v)) {
        return $script:DefaultColors[$v]
    }

    if (-not $v.StartsWith('#')) {
        $v = '#' + $v
    }

    if ($v -match '^#[0-9a-f]{6}$') {
        return $v
    }

    throw "Некорректный цвет вкладки '$Color'. Укажите #RRGGBB или тег (prod, vps, lab, home)."
}

function Format-PsSingleQuotedArg {
    param([string]$Arg)
    return "'" + ($Arg -replace "'", "''") + "'"
}

function Read-FragmentDoc {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return [PSCustomObject]@{ profiles = @() }
    }

    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) {
        return [PSCustomObject]@{ profiles = @() }
    }

    $doc = $raw | ConvertFrom-Json
    if ($null -eq $doc -or $null -eq $doc.profiles) {
        return [PSCustomObject]@{ profiles = @() }
    }

    return [PSCustomObject]@{
        profiles = [System.Collections.Generic.List[object]]@($doc.profiles)
    }
}

function Write-FragmentDoc {
    param(
        [string]$Path,
        [object[]]$Profiles
    )

    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }

    $payload = [PSCustomObject]@{
        profiles = @($Profiles)
    }
    $json = ($payload | ConvertTo-Json -Depth 6) + [Environment]::NewLine

    $tmpPath = "$Path.tmp.$([System.Diagnostics.Process]::GetCurrentProcess().Id)"
    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllText($tmpPath, $json, $utf8Bom)
    Move-Item -LiteralPath $tmpPath -Destination $Path -Force
}

function Add-WtSshProfile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [string]$HostName,

        [string]$User = 'root',

        [ValidateRange(1, 65535)]
        [int]$Port = 22,

        [string]$IdentityFile,
        [string]$ProxyJump,
        [string]$Command,
        [string]$TabColor,
        [string]$Icon,
        [string]$StartingDirectory,
        [switch]$PreferPwsh,

        [string]$Vendor = 'DavichTools',
        [string]$Package = 'ssh-servers',
        [string]$FilePath
    )

    $fragmentPath = Get-WtSshFragmentPath -Vendor $Vendor -Package $Package -FilePath $FilePath
    $guid = Get-DeterministicGuid -Name $Name
    $color = Resolve-TabColor -Color $TabColor

    $sshParts = [System.Collections.Generic.List[string]]@('ssh', '-p', "$Port")
    if ($IdentityFile) {
        $sshParts.Add('-i')
        $sshParts.Add((Format-PsSingleQuotedArg $IdentityFile))
    }
    if ($ProxyJump) {
        $sshParts.Add('-J')
        $sshParts.Add((Format-PsSingleQuotedArg $ProxyJump))
    }
    $sshParts.Add((Format-PsSingleQuotedArg "$User@$HostName"))
    if ($Command) {
        $sshParts.Add((Format-PsSingleQuotedArg $Command))
    }

    $sshCmd = $sshParts -join ' '
    $shellExe = if ($PreferPwsh -and (Get-Command -Name 'pwsh.exe' -ErrorAction SilentlyContinue)) {
        'pwsh.exe'
    }
    else {
        'powershell.exe'
    }
    $commandline = "$shellExe -NoExit -Command `"& { $sshCmd }`""

    $profileObj = [ordered]@{
        guid        = $guid
        name        = $Name
        commandline = $commandline
    }
    if ($color) {
        $profileObj['tabColor'] = $color
    }
    if ($Icon) {
        $profileObj['icon'] = $Icon
    }
    if ($StartingDirectory) {
        $profileObj['startingDirectory'] = $StartingDirectory
    }

    $doc = Read-FragmentDoc -Path $fragmentPath
    $list = [System.Collections.Generic.List[object]]@($doc.profiles)

    $replaced = $false
    for ($i = 0; $i -lt $list.Count; $i++) {
        $existing = $list[$i]
        if ($existing.guid -eq $guid -or $existing.name -eq $Name) {
            $list[$i] = [PSCustomObject]$profileObj
            $replaced = $true
            break
        }
    }
    if (-not $replaced) {
        $list.Add([PSCustomObject]$profileObj)
    }

    Write-FragmentDoc -Path $fragmentPath -Profiles $list.ToArray()

    [PSCustomObject]@{
        Name        = $Name
        Guid        = $guid
        TabColor    = $color
        Icon        = $Icon
        Commandline = $profileObj.commandline
        Path        = $fragmentPath
    }
}

function Remove-WtSshProfile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [string]$Vendor = 'DavichTools',
        [string]$Package = 'ssh-servers',
        [string]$FilePath
    )

    $fragmentPath = Get-WtSshFragmentPath -Vendor $Vendor -Package $Package -FilePath $FilePath
    if (-not (Test-Path -LiteralPath $fragmentPath)) {
        return $false
    }

    $guid = Get-DeterministicGuid -Name $Name
    $doc = Read-FragmentDoc -Path $fragmentPath
    $before = $doc.profiles.Count

    $remaining = @($doc.profiles | Where-Object { $_.name -ne $Name -and $_.guid -ne $guid })
    if ($remaining.Count -eq $before) {
        return $false
    }

    Write-FragmentDoc -Path $fragmentPath -Profiles $remaining
    return $true
}

function Get-WtSshProfile {
    [CmdletBinding()]
    param(
        [string]$Name,
        [string]$Vendor = 'DavichTools',
        [string]$Package = 'ssh-servers',
        [string]$FilePath
    )

    $fragmentPath = Get-WtSshFragmentPath -Vendor $Vendor -Package $Package -FilePath $FilePath
    if (-not (Test-Path -LiteralPath $fragmentPath)) {
        return @()
    }

    $doc = Read-FragmentDoc -Path $fragmentPath
    $items = @($doc.profiles)
    if ($Name) {
        $items = @($items | Where-Object { $_.name -eq $Name })
    }

    return $items
}

function Open-WtSshTab {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]$Name,

        [string]$Vendor = 'DavichTools',
        [string]$Package = 'ssh-servers',
        [string]$FilePath,

        [string]$WindowId = '0',
        [switch]$NewWindow,
        [switch]$PassThru
    )

    $wtCmd = Get-Command -Name 'wt.exe' -ErrorAction SilentlyContinue
    $wtPath = if ($wtCmd) { $wtCmd.Source } else { $null }
    if (-not $wtPath) {
        $candidate = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\wt.exe'
        if (Test-Path -LiteralPath $candidate) {
            $wtPath = $candidate
        }
    }
    if (-not $wtPath) {
        throw 'Не удалось найти wt.exe. Установите Windows Terminal или проверьте PATH.'
    }

    $profiles = @(Get-WtSshProfile -Name $Name -Vendor $Vendor -Package $Package -FilePath $FilePath)
    if ($profiles.Count -eq 0) {
        throw "Профиль '$Name' не найден во фрагменте. Сначала добавьте его через Add-WtSshProfile."
    }

    $profileObj = $profiles[0]
    $guid = [string]$profileObj.guid
    $title = [string]$profileObj.name

    $baseTabArgs = @('new-tab')
    if ($guid) {
        $baseTabArgs += @('--profile', $guid)
    }
    $baseTabArgs += @('--title', $title)

    $fallbackArgs = @('new-tab', '--title', $title)
    if ($profileObj.PSObject.Properties['commandline'] -and $profileObj.commandline) {
        $fallbackArgs += @('cmd.exe', '/c', [string]$profileObj.commandline)
    }

    $tabArgs = if ($NewWindow) {
        $baseTabArgs
    }
    else {
        @('-w', $WindowId) + $baseTabArgs
    }

    try {
        $process = Start-Process -FilePath $wtPath -ArgumentList $tabArgs -PassThru -ErrorAction Stop
    }
    catch {
        if (-not $NewWindow) {
            $process = Start-Process -FilePath $wtPath -ArgumentList $fallbackArgs -PassThru -ErrorAction Stop
        }
        else {
            throw
        }
    }

    if ($PassThru) {
        [PSCustomObject]@{
            Name      = $title
            Guid      = $guid
            WindowId  = if ($NewWindow) { 'new' } else { $WindowId }
            WtPath    = $wtPath
            ProcessId = if ($process) { $process.Id } else { $null }
        }
    }
}

Export-ModuleMember -Function Add-WtSshProfile, Remove-WtSshProfile, Get-WtSshProfile, Open-WtSshTab