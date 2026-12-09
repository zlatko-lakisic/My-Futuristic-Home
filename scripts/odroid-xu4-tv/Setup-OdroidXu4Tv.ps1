# End-to-end setup for the ODROID XU4 TV calling box (LineageOS 16).
# Dry-run by default. Pass -Apply to make changes.
#
#   powershell -ExecutionPolicy Bypass -File scripts/odroid-xu4-tv/Setup-OdroidXu4Tv.ps1
#   powershell -ExecutionPolicy Bypass -File scripts/odroid-xu4-tv/Setup-OdroidXu4Tv.ps1 -Apply
#   powershell -ExecutionPolicy Bypass -File scripts/odroid-xu4-tv/Setup-OdroidXu4Tv.ps1 -Apply -Phases adb,radio,wifi,bluetooth,verify
#
# Secrets (WIFI_PSK, router password) come from gitignored files only.
# See infrastructure/odroid-xu4-tv/README.md

param(
    [string]$Config = '',
    [string]$Secrets = '',
    [string[]]$Phases = @('adb', 'display', 'camera', 'radio', 'wifi', 'bluetooth', 'verify'),
    [string]$WhatsAppUrl = '',
    [switch]$Apply
)

$ErrorActionPreference = 'Stop'
$scriptDir = $PSScriptRoot
$repoRoot = (Resolve-Path (Join-Path $scriptDir '..\..')).Path
$filesDir = Join-Path $repoRoot 'infrastructure\odroid-xu4-tv\files'

if (-not $Config) { $Config = Join-Path $scriptDir 'odroid-xu4-tv.env' }
if (-not (Test-Path $Config)) {
    $Config = Join-Path $scriptDir 'odroid-xu4-tv.example.env'
}
if (-not $Secrets) {
    $Secrets = Join-Path $repoRoot '.cursor\secrets\odroid-xu4-tv.secrets.env'
}

function Read-EnvFile {
    param([string]$Path)
    $map = @{}
    if (-not (Test-Path $Path)) { return $map }
    Get-Content $Path | ForEach-Object {
        $line = $_.Trim()
        if (-not $line -or $line.StartsWith('#')) { return }
        $idx = $line.IndexOf('=')
        if ($idx -lt 1) { return }
        $key = $line.Substring(0, $idx).Trim()
        $val = $line.Substring($idx + 1).Trim()
        if (($val.StartsWith('"') -and $val.EndsWith('"')) -or ($val.StartsWith("'") -and $val.EndsWith("'"))) {
            $val = $val.Substring(1, $val.Length - 2)
        }
        $map[$key] = $val
    }
    return $map
}

function Write-Step {
    param([string]$Message)
    Write-Host "==> $Message"
}

function Write-Dry {
    param([string]$Message)
    Write-Host "DRY: $Message"
}

function Assert-Adb {
    param([string]$AdbPath)
    if (-not (Test-Path $AdbPath)) {
        throw "adb not found at '$AdbPath'. Install platform-tools or set ADB_PATH."
    }
}

function Get-Serial {
    param($Cfg)
    return "$($Cfg.ODROID_HOST):$($Cfg.ADB_PORT)"
}

function Invoke-Adb {
    param($Cfg, [Parameter(ValueFromRemainingArguments = $true)][string[]]$AdbArgs)
    $adb = $Cfg.ADB_PATH
    $serial = Get-Serial $Cfg
    & $adb -s $serial @AdbArgs
    if ($LASTEXITCODE -ne 0) {
        throw "adb failed ($LASTEXITCODE): adb -s $serial $($AdbArgs -join ' ')"
    }
}

function Invoke-AdbShell {
    param($Cfg, [string]$RemoteScript)
    $tmp = Join-Path $env:TEMP ("odroid-xu4-" + [guid]::NewGuid().ToString('n') + '.sh')
    try {
        $unix = ($RemoteScript -replace "`r", '')
        [IO.File]::WriteAllText($tmp, $unix)
        $remote = '/data/local/tmp/odroid_setup_cmd.sh'
        Invoke-Adb $Cfg push $tmp $remote | Out-Null
        Invoke-Adb $Cfg shell "chmod 700 $remote; sh $remote; rm -f $remote"
    }
    finally {
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    }
}

function Connect-AdbRoot {
    param($Cfg)
    $adb = $Cfg.ADB_PATH
    $serial = Get-Serial $Cfg
    Write-Step "ADB connect $serial"
    & $adb disconnect $serial 2>$null | Out-Null
    & $adb connect $serial | Out-Host
    $devices = & $adb devices | Out-String
    if ($devices -notmatch [regex]::Escape($serial) + '\s+device') {
        throw "Device $serial is not online over ADB TCP. Enable wireless debugging / adbd and retry."
    }
    & $adb -s $serial root | Out-Host
    Start-Sleep -Seconds 2
    & $adb connect $serial | Out-Null
}

function Install-DeviceFile {
    param($Cfg, [string]$LocalName, [string]$RemotePath, [string]$Mode)
    $local = Join-Path $filesDir $LocalName
    if (-not (Test-Path $local)) { throw "Missing device file: $local" }
    if (-not $Apply) {
        Write-Dry "push $LocalName -> $RemotePath (mode $Mode)"
        return
    }
    Invoke-Adb $Cfg push $local $RemotePath | Out-Host
    Invoke-Adb $Cfg shell "chmod $Mode `"$RemotePath`""
}

function Set-StaticDhcp {
    param($Cfg)
    $secretPath = Join-Path $repoRoot $Cfg.ROUTER_SECRET
    if (-not (Test-Path $secretPath)) {
        throw "Router secret file missing: $secretPath"
    }
    $router = Read-EnvFile $secretPath
    if (-not $router.IP -or -not $router.Username) {
        throw 'Router secret must define IP and Username.'
    }
    $mac = $Cfg.ODROID_MAC.ToUpper()
    $hostIp = $Cfg.ODROID_HOST
    $comment = $Cfg.ODROID_HOSTNAME
    $cmd = "/ip dhcp-server lease make-static [find where mac-address=`"$mac`"]; /ip dhcp-server lease set [find where mac-address=`"$mac`"] address=$hostIp comment=`"$comment`""
    if (-not $Apply) {
        Write-Dry "ssh $($router.Username)@$($router.IP) make-static lease for $mac -> $hostIp"
        return
    }
    Write-Step "Static DHCP for $mac -> $hostIp"
    # Password/key auth comes from the operator environment / ssh agent; do not echo secrets.
    ssh -o BatchMode=yes -o ConnectTimeout=10 "$($router.Username)@$($router.IP)" $cmd | Out-Host
}

function Set-Display {
    param($Cfg)
    $density = $Cfg.DENSITY
    $cec = $Cfg.HDMI_CEC
    if (-not $Apply) {
        Write-Dry "wm density $density; persist CEC=$cec"
        return
    }
    Write-Step "Display density=$density CEC=$cec"
    Invoke-AdbShell $Cfg @"
wm density $density
settings put global hdmi_control_enabled $cec
settings put global hdmi_control_auto_device_off_enabled 0
"@
}

function Set-Camera {
    param($Cfg)
    $legacy = $Cfg.CAMERA_LEGACY_HAL
    if (-not $Apply) {
        Write-Dry "setprop persist.camera.legacy_hal $legacy"
        return
    }
    Write-Step "Camera legacy_hal=$legacy"
    Invoke-AdbShell $Cfg "setprop persist.camera.legacy_hal $legacy; setprop ctl.restart zygote"
    Start-Sleep -Seconds 12
    Connect-AdbRoot $Cfg
}

function Install-Radio {
    param($Cfg)
    Write-Step 'Install radio / Bluetooth system files'
    if ($Apply) {
        Invoke-AdbShell $Cfg 'mount -o rw,remount /system; mount -o rw,remount / 2>/dev/null || true'
    }
    Install-DeviceFile $Cfg 'odroid_radio_fix.sh' '/system/bin/odroid_radio_fix.sh' '755'
    Install-DeviceFile $Cfg 'odroid_efs_setup.sh' '/system/bin/odroid_efs_setup.sh' '755'
    Install-DeviceFile $Cfg 'odroid_radio_fix.rc' '/system/etc/init/odroid_radio_fix.rc' '644'
    Install-DeviceFile $Cfg 'android.hardware.bluetooth.xml' '/system/etc/permissions/android.hardware.bluetooth.xml' '644'
    try {
        Install-DeviceFile $Cfg 'android.hardware.bluetooth@1.0-service.btlinux.rc' '/vendor/etc/init/android.hardware.bluetooth@1.0-service.btlinux.rc' '644'
    }
    catch {
        Write-Host "WARN: could not write vendor btlinux rc ($($_.Exception.Message)). Continue; radio_fix still starts the HAL."
    }
    if (-not $Apply) { return }
    Invoke-AdbShell $Cfg @"
setprop persist.disable_bluetooth false
settings put global bluetooth_on 1
settings put global wifi_on 1
restorecon /system/bin/odroid_radio_fix.sh /system/bin/odroid_efs_setup.sh /system/etc/init/odroid_radio_fix.rc /system/etc/permissions/android.hardware.bluetooth.xml 2>/dev/null || true
sync
"@
}

function Ensure-WifiConfig {
    param($Cfg, $SecretMap)
    $ssid = $Cfg.WIFI_SSID
    $psk = $SecretMap['WIFI_PSK']
    if (-not $psk) {
        throw "WIFI_PSK missing. Put it in .cursor/secrets/odroid-xu4-tv.secrets.env (see odroid-xu4-tv.secrets.example.env)."
    }
    if (-not $Apply) {
        Write-Dry "configure Wi-Fi SSID=$ssid (PSK length $($psk.Length), value not printed)"
        return
    }
    Write-Step "Configure Wi-Fi SSID=$ssid"
    # Build WifiConfigStore.xml on device via a pushed script that reads PSK from a temp file we delete.
    $pskFile = Join-Path $env:TEMP 'odroid-xu4-wifi.psk'
    $xmlLocal = Join-Path $env:TEMP 'odroid-xu4-WifiConfigStore.xml'
    try {
        [IO.File]::WriteAllText($pskFile, $psk)
        $xml = @"
<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<WifiConfigStoreData>
<int name="Version" value="1" />
<NetworkList>
<Network>
<WifiConfiguration>
<string name="ConfigKey">&quot;$ssid&quot;WPA_PSK</string>
<string name="SSID">&quot;$ssid&quot;</string>
<null name="BSSID" />
<string name="PreSharedKey">&quot;$psk&quot;</string>
<null name="WEPKeys" />
<int name="WEPTxKeyIndex" value="0" />
<boolean name="HiddenSSID" value="false" />
<boolean name="RequirePMF" value="false" />
<byte-array name="AllowedKeyMgmt" num="1">02</byte-array>
<byte-array name="AllowedProtocols" num="1">03</byte-array>
<byte-array name="AllowedAuthAlgos" num="1">01</byte-array>
<byte-array name="AllowedGroupCiphers" num="1">0f</byte-array>
<byte-array name="AllowedPairwiseCiphers" num="1">06</byte-array>
<boolean name="Shared" value="true" />
<int name="Status" value="2" />
<null name="FQDN" />
<null name="ProviderFriendlyName" />
<null name="LinkedNetworksList" />
<null name="DefaultGwMacAddress" />
<boolean name="ValidatedInternetAccess" value="false" />
<boolean name="NoInternetAccessExpected" value="false" />
<int name="UserApproved" value="0" />
<boolean name="MeteredHint" value="false" />
<int name="MeteredOverride" value="0" />
<boolean name="UseExternalScores" value="false" />
<int name="NumAssociation" value="0" />
<int name="CreatorUid" value="1000" />
<string name="CreatorName">android.uid.system:1000</string>
<string name="CreationTime">time=odroid-setup</string>
<int name="LastUpdateUid" value="1000" />
<string name="LastUpdateName">android.uid.system:1000</string>
<int name="LastConnectUid" value="1000" />
<boolean name="IsLegacyPasspointConfig" value="false" />
<long-array name="RoamingConsortiumOIs" num="0" />
<string name="RandomizedMacAddress">02:00:00:00:00:00</string>
</WifiConfiguration>
<NetworkStatus>
<string name="SelectionStatus">NETWORK_SELECTION_ENABLED</string>
<string name="DisableReason">NETWORK_SELECTION_ENABLE</string>
<null name="ConnectChoice" />
<long name="ConnectChoiceTimeStamp" value="-1" />
<boolean name="HasEverConnected" value="false" />
</NetworkStatus>
<IpConfiguration>
<string name="IpAssignment">DHCP</string>
<string name="ProxySettings">NONE</string>
</IpConfiguration>
</Network>
</NetworkList>
<PasspointConfigData>
<long name="ProviderIndex" value="0" />
</PasspointConfigData>
</WifiConfigStoreData>
"@
        [IO.File]::WriteAllText($xmlLocal, ($xml -replace "`r", ''))
        Invoke-Adb $Cfg shell 'svc wifi disable' | Out-Null
        Start-Sleep -Seconds 2
        Invoke-Adb $Cfg push $xmlLocal /data/misc/wifi/WifiConfigStore.xml | Out-Host
        Invoke-AdbShell $Cfg @"
rm -f /data/misc/wifi/WifiConfigStore.xml.encrypted-checksum
chown system:system /data/misc/wifi/WifiConfigStore.xml
chmod 600 /data/misc/wifi/WifiConfigStore.xml
restorecon /data/misc/wifi/WifiConfigStore.xml 2>/dev/null || true
svc wifi enable
"@
        Write-Step 'Restarting zygote so WifiConfigStore is loaded'
        Invoke-Adb $Cfg shell 'setprop ctl.restart zygote' | Out-Null
        Start-Sleep -Seconds 15
        Connect-AdbRoot $Cfg
        Join-WifiWithEthBounce $Cfg
    }
    finally {
        Remove-Item $pskFile -Force -ErrorAction SilentlyContinue
        Remove-Item $xmlLocal -Force -ErrorAction SilentlyContinue
    }
}

function Join-WifiWithEthBounce {
    param($Cfg)
    Write-Step 'Associate Wi-Fi (brief eth0 bounce; ADB may drop, then return)'
    $join = @'
#!/system/bin/sh
export PATH=/system/bin:/vendor/bin:$PATH
svc wifi enable
settings put global wifi_on 1
ip link set wlan0 up 2>/dev/null || true
rm -f /data/local/tmp/wifi_bounce.log
nohup sh -c '
  export PATH=/system/bin:/vendor/bin:$PATH
  sleep 1
  if [ ! -e /sys/class/net/wlan0 ]; then
    echo NO_WLAN > /data/local/tmp/wifi_bounce.log
    echo DONE >> /data/local/tmp/wifi_bounce.log
    exit 1
  fi
  ip link set eth0 down
  i=0
  while [ $i -lt 40 ]; do
    st=$(wpa_cli -i wlan0 status 2>/dev/null)
    if echo "$st" | grep -q wpa_state=COMPLETED; then
      echo WIFI_OK >> /data/local/tmp/wifi_bounce.log
      break
    fi
    i=$((i+1)); sleep 1
  done
  ip link set eth0 up
  j=0
  while [ $j -lt 30 ]; do
    ip -br addr show eth0 | grep -q "\." && break
    j=$((j+1)); sleep 1
  done
  wpa_cli -i wlan0 status >> /data/local/tmp/wifi_bounce.log 2>/dev/null
  ip -br addr >> /data/local/tmp/wifi_bounce.log
  echo DONE >> /data/local/tmp/wifi_bounce.log
' >/data/local/tmp/wifi_bounce.log 2>&1 &
echo STARTED
'@
    Invoke-AdbShell $Cfg $join
    $serial = Get-Serial $Cfg
    $adb = $Cfg.ADB_PATH
    for ($i = 1; $i -le 45; $i++) {
        Start-Sleep -Seconds 3
        if (-not (Test-Connection $Cfg.ODROID_HOST -Count 1 -Quiet -ErrorAction SilentlyContinue)) {
            Write-Host "waiting for ethernet ($i)"
            continue
        }
        & $adb connect $serial 2>$null | Out-Null
        try {
            $log = & $adb -s $serial shell 'cat /data/local/tmp/wifi_bounce.log 2>/dev/null' 2>$null | Out-String
        }
        catch {
            continue
        }
        if ($log -match 'DONE') {
            if ($log -match 'NO_WLAN') {
                throw 'wlan0 missing. Put the RTL8821CU on a USB 2 port and re-seat the dongle.'
            }
            if ($log -notmatch 'WIFI_OK' -and $log -notmatch 'wpa_state=COMPLETED') {
                throw 'Wi-Fi did not reach COMPLETED. Check SSID/PSK and dongle power.'
            }
            Write-Host $log
            return
        }
    }
    throw 'Timed out waiting for Wi-Fi association / ethernet restore.'
}

function Enable-Bluetooth {
    param($Cfg)
    if (-not $Apply) {
        Write-Dry 'stop stealing HCI; start btlinux; svc bluetooth enable'
        return
    }
    Write-Step 'Enable Bluetooth HAL cleanly'
    Invoke-AdbShell $Cfg @"
setprop persist.disable_bluetooth false
settings put global bluetooth_on 0
svc bluetooth disable 2>/dev/null || true
setprop ctl.stop btlinux-1.0
killall android.hardware.bluetooth@1.0-service.btlinux 2>/dev/null || true
killall com.android.bluetooth 2>/dev/null || true
sleep 2
hciconfig hci0 down 2>/dev/null || true
if lsusb | grep -qi '0bda:c820'; then
  echo '0bda c820' > /sys/bus/usb/drivers/btusb/new_id 2>/dev/null || true
fi
setprop ctl.start btlinux-1.0
sleep 2
settings put global bluetooth_on 1
svc bluetooth enable
sleep 6
dumpsys bluetooth_manager 2>/dev/null | head -n 25
pm has-feature android.hardware.bluetooth
"@
}

function Install-WhatsApp {
    param($Cfg)
    $apk = $Cfg.WHATSAPP_APK
    if (-not $apk -and $WhatsAppUrl) {
        $apk = Join-Path $env:TEMP 'WhatsApp.apk'
        if ($Apply) {
            Write-Step "Download WhatsApp APK"
            Invoke-WebRequest -Uri $WhatsAppUrl -OutFile $apk
        }
        else {
            Write-Dry "download WhatsApp from URL to temp APK"
        }
    }
    if (-not $apk) {
        Write-Host 'Skipping WhatsApp (set WHATSAPP_APK or -WhatsAppUrl).'
        return
    }
    if (-not $Apply) {
        Write-Dry "adb install -r $apk"
        return
    }
    if (-not (Test-Path $apk)) { throw "WhatsApp APK not found: $apk" }
    Write-Step 'Install WhatsApp'
    Invoke-Adb $Cfg install -r $apk | Out-Host
}

function Invoke-Verify {
    param($Cfg)
    Write-Step 'Verify'
    if (-not $Apply) {
        Write-Dry 'print eth / wifi / bluetooth health'
        return
    }
    Connect-AdbRoot $Cfg
    Invoke-AdbShell $Cfg @'
echo "=== ifaces ==="
ip -br addr
echo "=== wifi ==="
wpa_cli -i wlan0 status 2>/dev/null | grep -E "wpa_state|ssid=|ip_address|freq=" || true
echo "=== bluetooth ==="
echo "persist.disable_bluetooth=$(getprop persist.disable_bluetooth)"
pm has-feature android.hardware.bluetooth
dumpsys bluetooth_manager 2>/dev/null | head -n 20 || true
echo "=== camera prop ==="
getprop persist.camera.legacy_hal
'@
}

# ---- main ----
$cfgMap = Read-EnvFile $Config
$secretMap = Read-EnvFile $Secrets

function Require-Cfg([string]$Key) {
    if (-not $cfgMap.ContainsKey($Key) -or [string]::IsNullOrWhiteSpace($cfgMap[$Key])) {
        throw "Missing config value $Key in $Config"
    }
    return $cfgMap[$Key]
}

$Cfg = [pscustomobject]@{
    ODROID_HOST        = (Require-Cfg 'ODROID_HOST')
    ODROID_MAC         = $(if ($cfgMap.ODROID_MAC) { $cfgMap.ODROID_MAC } else { '' })
    ODROID_HOSTNAME    = $(if ($cfgMap.ODROID_HOSTNAME) { $cfgMap.ODROID_HOSTNAME } else { 'odroid-xu4-tv' })
    ADB_PATH           = $(if ($cfgMap.ADB_PATH) { $cfgMap.ADB_PATH } else { 'D:\platform-tools\adb.exe' })
    ADB_PORT           = $(if ($cfgMap.ADB_PORT) { $cfgMap.ADB_PORT } else { '5555' })
    DENSITY            = $(if ($cfgMap.DENSITY) { $cfgMap.DENSITY } else { '160' })
    HDMI_CEC           = $(if ($cfgMap.HDMI_CEC) { $cfgMap.HDMI_CEC } else { '1' })
    WIFI_SSID          = $(if ($cfgMap.WIFI_SSID) { $cfgMap.WIFI_SSID } else { 'iot_wifi' })
    WHATSAPP_APK       = $(if ($cfgMap.WHATSAPP_APK) { $cfgMap.WHATSAPP_APK } else { '' })
    CAMERA_LEGACY_HAL  = $(if ($cfgMap.CAMERA_LEGACY_HAL) { $cfgMap.CAMERA_LEGACY_HAL } else { 'false' })
    ROUTER_SECRET      = $(if ($cfgMap.ROUTER_SECRET) { $cfgMap.ROUTER_SECRET } else { '.cursor/secrets/.router-kuca' })
}

Assert-Adb $Cfg.ADB_PATH
$phaseSet = @{}
foreach ($p in $Phases) { $phaseSet[$p.ToLowerInvariant()] = $true }

Write-Host ("Mode: " + $(if ($Apply) { 'APPLY' } else { 'DRY-RUN' }))
Write-Host ("Host: $($Cfg.ODROID_HOST)  Phases: $($Phases -join ', ')")

if ($phaseSet.ContainsKey('dhcp')) {
    if (-not $Cfg.ODROID_MAC) { throw 'ODROID_MAC required for dhcp phase' }
    Set-StaticDhcp $Cfg
}
if ($phaseSet.ContainsKey('adb') -or $phaseSet.ContainsKey('display') -or $phaseSet.ContainsKey('camera') -or
    $phaseSet.ContainsKey('radio') -or $phaseSet.ContainsKey('wifi') -or $phaseSet.ContainsKey('bluetooth') -or
    $phaseSet.ContainsKey('whatsapp') -or $phaseSet.ContainsKey('verify')) {
    if ($Apply -or $phaseSet.ContainsKey('adb')) {
        if ($Apply) { Connect-AdbRoot $Cfg } else { Write-Dry "adb connect/root $(Get-Serial $Cfg)" }
    }
}
if ($phaseSet.ContainsKey('display')) { Set-Display $Cfg }
if ($phaseSet.ContainsKey('camera')) { Set-Camera $Cfg }
if ($phaseSet.ContainsKey('radio')) { Install-Radio $Cfg }
if ($phaseSet.ContainsKey('wifi')) { Ensure-WifiConfig $Cfg $secretMap }
if ($phaseSet.ContainsKey('bluetooth')) { Enable-Bluetooth $Cfg }
if ($phaseSet.ContainsKey('whatsapp')) { Install-WhatsApp $Cfg }
if ($phaseSet.ContainsKey('verify')) { Invoke-Verify $Cfg }

Write-Host 'Done.'
if (-not $Apply) {
    Write-Host 'Re-run with -Apply to make changes.'
}
