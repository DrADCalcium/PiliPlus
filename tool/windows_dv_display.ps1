# Read-only diagnostic for Windows PowerShell 5.1. Do not print EDID, device
# paths or serial numbers. A Dolby block alone does not indicate active DV.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Devices.Display.DisplayMonitor, Windows.Devices.Display, ContentType=WindowsRuntime]
$null = [Windows.Devices.Enumeration.DeviceInformation, Windows.Devices.Enumeration, ContentType=WindowsRuntime]

function Wait-DisplayOperation($Operation, [Type]$ResultType) {
    $method = [System.WindowsRuntimeSystemExtensions].GetMethods() |
        Where-Object {
            $_.Name -eq 'AsTask' -and $_.IsGenericMethod -and
            $_.GetParameters().Count -eq 1 -and
            $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
        } | Select-Object -First 1
    $task = $method.MakeGenericMethod($ResultType).Invoke($null, @($Operation))
    if (-not $task.Wait(6000)) { throw 'Display query timed out' }
    return $task.Result
}

function Find-DolbyVideoBlock([byte[]]$Edid) {
    if ($Edid.Length -lt 128) { return $null }
    $count = $Edid[126]
    if ($Edid.Length -lt 128 * ($count + 1)) { return $null }
    for ($n = 1; $n -le $count; $n++) {
        $start = $n * 128
        if ($Edid[$start] -ne 2) { continue } # CTA extension
        $end = $Edid[$start + 2]
        if ($end -eq 0) { continue }
        if ($end -lt 4 -or $end -gt 127) { return $null }
        $offset = $start + 4
        while ($offset -lt $start + $end) {
            $tag = $Edid[$offset] -shr 5
            $size = $Edid[$offset] -band 31
            $offset++
            if ($offset + $size -gt $start + $end) { return $null }
            # Extended tag 1 = vendor-specific video data block, OUI 00-D0-46.
            if ($tag -eq 7 -and $size -ge 5 -and $Edid[$offset] -eq 1 -and
                $Edid[$offset + 1] -eq 0x46 -and $Edid[$offset + 2] -eq 0xD0 -and
                $Edid[$offset + 3] -eq 0) { return $true }
            $offset += $size
        }
    }
    return $false
}

$selector = [Windows.Devices.Display.DisplayMonitor]::GetDeviceSelector()
$devices = Wait-DisplayOperation ([Windows.Devices.Enumeration.DeviceInformation]::FindAllAsync($selector)) ([Windows.Devices.Enumeration.DeviceInformationCollection])
foreach ($device in $devices) {
    $monitor = Wait-DisplayOperation ([Windows.Devices.Display.DisplayMonitor]::FromInterfaceIdAsync($device.Id)) ([Windows.Devices.Display.DisplayMonitor])
    if (-not $monitor) { continue }
    $block = $null
    try {
        $block = Find-DolbyVideoBlock ($monitor.GetDescriptor([Windows.Devices.Display.DisplayMonitorDescriptorKind]::Edid))
    } catch { Write-Warning 'Monitor descriptor unavailable' }
    [PSCustomObject]@{
        Display = $monitor.DisplayName
        Connector = $monitor.PhysicalConnector
        DolbyVideoBlock = $block
        IsDolbyVisionSupportedInHdrMode = $monitor.IsDolbyVisionSupportedInHdrMode
    }
}
