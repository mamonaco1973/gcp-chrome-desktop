# ==============================================================================
# startup.ps1 - first boots of the Windows Server 2025 host
#
# Boot 1: creates crduser with the password from Secret Manager, installs the
#         Chrome Remote Desktop (CRD) host and Chrome, sets the logon options,
#         then restarts, because the logon screen reads those only as it starts.
# Boot 2: writes the ready marker that register-crd.sh waits for.
#
# The host is NOT registered with Google here: that needs a one-time code,
# which register-crd.sh sends later.
# ==============================================================================

$ErrorActionPreference = 'Stop'
$ProgressPreference   = 'SilentlyContinue'

# Google Cloud runs this on every boot, so each boot looks at how far it got.
$dir   = 'C:\ProgramData\crd'
$ready = "$dir\ready.txt"
$setup = "$dir\setup-done.txt"

if (Test-Path $ready) { exit 0 }
if (Test-Path $setup) {
    Set-Content -Path $ready -Value (Get-Date -Format o)
    exit 0
}

New-Item -Path $dir -ItemType Directory -Force | Out-Null
Start-Transcript -Path "$dir\startup.log" -Append -Force | Out-Null

function Install-Msi([string]$Url, [string]$Name) {
    $msi = Join-Path $env:TEMP $Name
    Write-Output "NOTE: Installing $Name"
    Invoke-WebRequest -Uri $Url -OutFile $msi -UseBasicParsing
    $p = Start-Process msiexec.exe -Wait -PassThru -NoNewWindow `
        -ArgumentList "/i `"$msi`" /qn /norestart"
    # 3010 = success, restart required.
    if ($p.ExitCode -ne 0 -and $p.ExitCode -ne 3010) {
        throw "msiexec $Name failed with exit code $($p.ExitCode)"
    }
    Remove-Item $msi -Force
}

function Set-Dword([string]$Path, [string]$Name, [int]$Value) {
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -Path $Path -Name $Name -Value $Value `
        -PropertyType DWord -Force | Out-Null
}

try {
    Write-Output "NOTE: Setup began $(Get-Date -Format o)"

    # --------------------------------------------------------------------------
    # crduser
    # --------------------------------------------------------------------------
    # Permission granted seconds ago can take a minute or two to reach the
    # secret, so ask again rather than fail.
    $secret = $null
    foreach ($try in 1..30) {
        $secret = gcloud secrets versions access latest --secret ${user_secret}
        if ($LASTEXITCODE -eq 0) { break }
        Start-Sleep -Seconds 10
    }
    if ($LASTEXITCODE -ne 0) { throw 'Could not read crduser from Secret Manager' }
    $user = $secret | ConvertFrom-Json
    $password = $user.password | ConvertTo-SecureString -AsPlainText -Force

    if (Get-LocalUser -Name $user.username -ErrorAction SilentlyContinue) {
        Set-LocalUser -Name $user.username -Password $password
    } else {
        New-LocalUser -Name $user.username -Password $password `
            -FullName 'Chrome Remote Desktop user' -PasswordNeverExpires | Out-Null
    }
    foreach ($group in 'Administrators', 'Remote Desktop Users') {
        Add-LocalGroupMember -Group $group -Member $user.username `
            -ErrorAction SilentlyContinue
    }
    Write-Output "NOTE: Created $($user.username)"

    # --------------------------------------------------------------------------
    # Chrome Remote Desktop host and Google Chrome
    # --------------------------------------------------------------------------
    Install-Msi 'https://dl.google.com/edgedl/chrome-remote-desktop/chromeremotedesktophost.msi' `
        'chromeremotedesktophost.msi'
    Install-Msi 'https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi' `
        'googlechromestandaloneenterprise64.msi'

    # --------------------------------------------------------------------------
    # Curtain mode
    # --------------------------------------------------------------------------
    # CRD normally mirrors the console, which on a cloud VM is a basic display
    # with few sizes. In curtain mode it connects through a local RDP session
    # instead, so the desktop resizes to the browser window and the console
    # stays blank. Google's setup for it needs RDP without Network Level
    # Authentication; the firewall keeps port 3389 closed to the internet.
    Set-Dword 'HKLM:\SOFTWARE\Policies\Google\Chrome' 'RemoteAccessHostRequireCurtain' 1

    $ts = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
    Set-Dword $ts 'fDenyTSConnections' 0
    Set-Dword "$ts\WinStations\RDP-Tcp" 'UserAuthentication' 0
    Set-Dword "$ts\WinStations\RDP-Tcp" 'SecurityLayer' 1

    # --------------------------------------------------------------------------
    # Sign-in
    # --------------------------------------------------------------------------
    # CRD can't pass a real Ctrl+Alt+Del from the keyboard, so go straight to
    # the password box. SoftwareSASGeneration makes the "Press Ctrl+Alt+Del"
    # item in CRD's side menu work too.
    $system = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    Set-Dword $system 'DisableCAD' 1
    Set-Dword $system 'SoftwareSASGeneration' 3

    # No privacy questions and no Server Manager window at first sign-in.
    Set-Dword 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OOBE' 'DisablePrivacyExperience' 1
    Set-Dword 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Server\ServerManager' 'DoNotOpenAtLogon' 1

    # --------------------------------------------------------------------------
    # Restart
    # --------------------------------------------------------------------------
    Set-Content -Path $setup -Value (Get-Date -Format o)
    Write-Output "NOTE: Setup complete $(Get-Date -Format o); restarting"
    shutdown /r /t 10 /f /d p:4:1 /c "Apply Chrome Remote Desktop logon settings"
}
catch {
    Write-Output "ERROR: $_"
    throw
}
finally {
    Stop-Transcript | Out-Null
}
