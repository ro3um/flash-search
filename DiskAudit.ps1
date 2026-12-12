<#
.SYNOPSIS
Checks physical disk serial numbers against an allowed CSV list.

.PARAMETER UsbOnly
Checks only disks where InterfaceType is USB.

.PARAMETER Json
Writes the result to the console as JSON.
#>

[CmdletBinding()]
param(
    [Alias('usb-only')]
    [switch]$UsbOnly,
    [switch]$Check,
    [switch]$Json,
    [string]$JsonFilePath,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$RemainingArguments
)

$ErrorActionPreference = 'Stop'

foreach ($argument in $RemainingArguments) {
    if ($argument -eq '--usb-only') {
        $UsbOnly = $true
    }
    elseif ($argument -eq '--json') {
        $Json = $true
    }
    elseif ($argument -eq '--check') {
        $Check = $true
    }
}

function Normalize-SerialNumber {
    param([AllowNull()][string]$SerialNumber)

    if ([string]::IsNullOrWhiteSpace($SerialNumber)) {
        return ''
    }

    $trimmed = $SerialNumber.Trim()
    $withoutSpaces = [regex]::Replace($trimmed, '\s', '')
    return $withoutSpaces.ToUpperInvariant()
}

function Write-ErrorJson {
    param([Exception]$Exception)

    $result = [ordered]@{
        status = 'ERROR'
        error = $Exception.Message
        exceptionType = $Exception.GetType().FullName
    }

    $jsonText = ConvertTo-Json -InputObject $result -Depth 5
    if (-not [string]::IsNullOrWhiteSpace($JsonFilePath)) {
        [System.IO.File]::WriteAllText(
            $JsonFilePath,
            $jsonText,
            [System.Text.UTF8Encoding]::new($false)
        )
    }
    else {
        Write-Output $jsonText
    }
}

function Normalize-ModelName {
    param([AllowNull()][string]$Model)

    $normalized = ([string]$Model).Trim()
    $normalized = [regex]::Replace($normalized, '\s+', ' ')
    return $normalized.ToUpperInvariant()
}

function Get-UsbStorageSerialNumber {
    param([AllowNull()][string]$InstanceName)

    if ([string]::IsNullOrWhiteSpace($InstanceName)) {
        return ''
    }

    $serialNumber = $InstanceName.Trim()
    if ($serialNumber -match '^\d+&[0-9A-F]{8}&0&_$') {
        return ''
    }
    if ($serialNumber -match '^(.+)&0$') {
        return $Matches[1]
    }
    return $serialNumber
}

function Get-CanonicalSerialNumber {
    param(
        [AllowNull()][string]$Model,
        [AllowNull()][string]$SerialNumber
    )

    $serial = ([string]$SerialNumber).Trim()
    if ((Normalize-ModelName -Model $Model) -eq 'TDK LOR TF10 USB DEVICE') {
        $normalizedSerial = Normalize-SerialNumber -SerialNumber $serial
        if ($normalizedSerial -match '^([0-9A-F]{15})3$') {
            return $Matches[1]
        }
        if ($normalizedSerial -match '^[0-9A-F]{15}$') {
            return $serial
        }
        return ''
    }
    return $serial
}

function Add-DiskRecord {
    param(
        [System.Collections.Generic.Dictionary[string, object]]$Dictionary,
        [string]$Model,
        [string]$SerialNumber,
        [string]$InterfaceType,
        [string]$DeviceId,
        [System.UInt64]$Size,
        [string]$Source
    )

    $normalizedDeviceId = ([string]$DeviceId).Trim().ToUpperInvariant()
    $normalizedModel = Normalize-ModelName -Model $Model
    $cleanSerial = ([string]$SerialNumber).Trim()
    if ($normalizedDeviceId.StartsWith('USBSTOR\', [System.StringComparison]::OrdinalIgnoreCase)) {
        $cleanSerial = Get-UsbStorageSerialNumber -InstanceName $cleanSerial
    }
    $cleanSerial = Get-CanonicalSerialNumber -Model $Model -SerialNumber $cleanSerial
    $normalizedSerial = Normalize-SerialNumber -SerialNumber $cleanSerial

    if (($normalizedDeviceId.StartsWith('USBSTOR\', [System.StringComparison]::OrdinalIgnoreCase) -or
         $normalizedModel -eq 'TDK LOR TF10 USB DEVICE') -and
        $normalizedSerial.Length -eq 0) {
        return
    }

    $key = if ($normalizedSerial.Length -gt 0 -and $normalizedModel.Length -gt 0) {
        "DISK:$normalizedModel|SERIAL:$normalizedSerial"
    }
    elseif ($normalizedSerial.Length -gt 0) {
        "SERIAL:$normalizedSerial"
    }
    elseif ($normalizedDeviceId.Length -gt 0) {
        "DEVICE:$normalizedDeviceId"
    }
    elseif ($normalizedModel.Length -gt 0) {
        "MODEL:$normalizedModel"
    }
    else {
        "UNKNOWN:$([Guid]::NewGuid().ToString('N'))"
    }

    if ($Dictionary.ContainsKey($key)) {
        $existing = $Dictionary[$key]
        if (-not [string]::IsNullOrWhiteSpace($Model) -and [string]::IsNullOrWhiteSpace($existing.model)) {
            $existing.model = $Model.Trim()
        }
        if ($normalizedSerial.Length -gt 0) {
            if ([string]::IsNullOrWhiteSpace($existing.serialNumber)) {
                $existing.serialNumber = $cleanSerial
                $existing.normalizedSerialNumber = $normalizedSerial
            }
            if (-not ($existing.normalizedSerialNumbers -contains $normalizedSerial)) {
                $existing.serialNumbers.Add($cleanSerial) | Out-Null
                $existing.normalizedSerialNumbers.Add($normalizedSerial) | Out-Null
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($InterfaceType) -and [string]::IsNullOrWhiteSpace($existing.interfaceType)) {
            $existing.interfaceType = $InterfaceType.Trim()
        }
        if (-not [string]::IsNullOrWhiteSpace($DeviceId) -and [string]::IsNullOrWhiteSpace($existing.deviceId)) {
            $existing.deviceId = $DeviceId.Trim()
        }
        if ($Size -gt 0 -and $existing.size -eq 0) {
            $existing.size = $Size
        }
        if (-not ($existing.sources -contains $Source)) {
            $existing.sources += $Source
        }
        return
    }

    $record = [ordered]@{
        model = ([string]$Model).Trim()
        serialNumber = $cleanSerial
        normalizedSerialNumber = $normalizedSerial
        serialNumbers = [System.Collections.Generic.List[string]]::new()
        normalizedSerialNumbers = [System.Collections.Generic.List[string]]::new()
        interfaceType = ([string]$InterfaceType).Trim()
        deviceId = ([string]$DeviceId).Trim()
        size = $Size
        sources = @($Source)
        status = 'UNKNOWN'
    }

    if ($normalizedSerial.Length -gt 0) {
        $record.serialNumbers.Add($cleanSerial) | Out-Null
        $record.normalizedSerialNumbers.Add($normalizedSerial) | Out-Null
    }

    $Dictionary[$key] = $record
}

try {
    $baseDirectory = $PSScriptRoot
    if ([string]::IsNullOrWhiteSpace($baseDirectory)) {
        $baseDirectory = (Get-Location).Path
    }

    $whitelistPath = Join-Path $baseDirectory 'allowed_disks.csv'
    $logsDirectory = Join-Path $baseDirectory 'logs'

    if (-not (Test-Path -LiteralPath $whitelistPath -PathType Leaf)) {
        throw [System.IO.FileNotFoundException]::new(
            "Whitelist file was not found: $whitelistPath",
            $whitelistPath
        )
    }

    $allowed = [System.Collections.Generic.HashSet[string]]::new(
        [System.StringComparer]::OrdinalIgnoreCase
    )

    $csvRows = Import-Csv -LiteralPath $whitelistPath
    foreach ($row in $csvRows) {
        $serialProperty = $row.PSObject.Properties |
            Where-Object { $_.Name -eq 'SerialNumber' } |
            Select-Object -First 1

        if ($null -ne $serialProperty) {
            $normalized = Normalize-SerialNumber -SerialNumber ([string]$serialProperty.Value)
            if ($normalized.Length -gt 0) {
                [void]$allowed.Add($normalized)
            }
        }
    }

    $blocked = [System.Collections.Generic.HashSet[string]]::new(
        [System.StringComparer]::OrdinalIgnoreCase
    )

    if ($Check) {
        $blockedPath = Join-Path $baseDirectory 'blocked_disks.csv'
        if (-not (Test-Path -LiteralPath $blockedPath -PathType Leaf)) {
            throw [System.IO.FileNotFoundException]::new(
                "Blocked disk list was not found: $blockedPath",
                $blockedPath
            )
        }

        $blockedRows = Import-Csv -LiteralPath $blockedPath
        foreach ($row in $blockedRows) {
            $serialProperty = $row.PSObject.Properties |
                Where-Object { $_.Name -eq 'SerialNumber' } |
                Select-Object -First 1

            if ($null -ne $serialProperty) {
                $normalized = Normalize-SerialNumber -SerialNumber ([string]$serialProperty.Value)
                if ($normalized.Length -gt 0) {
                    [void]$blocked.Add($normalized)
                }
            }
        }

        $conflicts = @($allowed | Where-Object { $blocked.Contains($_) })
        if ($conflicts.Count -gt 0) {
            throw [System.InvalidOperationException]::new(
                "Configuration error: the following serial numbers exist in both allowed_disks.csv and blocked_disks.csv: " +
                ($conflicts -join ', ')
            )
        }
    }

    $diskDictionary =
        [System.Collections.Generic.Dictionary[string, object]]::new(
            [System.StringComparer]::OrdinalIgnoreCase
        )

    # 1. WMI: Win32_DiskDrive, the primary physical-drive source.
    try {
        $diskObjects = Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop
        foreach ($disk in $diskObjects) {
            $interfaceType = ([string]$disk.InterfaceType).Trim()
            $size = [System.UInt64]0
            if ($null -ne $disk.Size) {
                [void][System.UInt64]::TryParse([string]$disk.Size, [ref]$size)
            }

            Add-DiskRecord `
                -Dictionary $diskDictionary `
                -Model ([string]$disk.Model) `
                -SerialNumber ([string]$disk.SerialNumber) `
                -InterfaceType $interfaceType `
                -DeviceId ([string]$disk.DeviceID) `
                -Size $size `
                -Source 'WMI:Win32_DiskDrive'
        }
    }
    catch {
        Write-Verbose "WMI disk enumeration failed: $($_.Exception.Message)"
    }

    # 2. Device Manager / Plug and Play entity information.
    try {
        $pnpObjects = Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction Stop |
            Where-Object {
                $_.PNPClass -eq 'DiskDrive' -or
                $_.Service -eq 'disk' -or
                ([string]$_.DeviceID).StartsWith('USBSTOR\', [System.StringComparison]::OrdinalIgnoreCase)
            }

        foreach ($pnp in $pnpObjects) {
            $deviceId = ([string]$pnp.DeviceID).Trim()
            $interfaceType = if ($deviceId.StartsWith('USB', [System.StringComparison]::OrdinalIgnoreCase)) {
                'USB'
            }
            elseif ($deviceId.StartsWith('SCSI', [System.StringComparison]::OrdinalIgnoreCase)) {
                'SCSI'
            }
            else {
                ''
            }

            $serialNumber = ''
            if ($deviceId.StartsWith('USBSTOR\', [System.StringComparison]::OrdinalIgnoreCase)) {
                $segments = $deviceId.Split('\')
                if ($segments.Count -ge 3) {
                    $serialNumber = $segments[$segments.Count - 1]
                }
            }

            Add-DiskRecord `
                -Dictionary $diskDictionary `
                -Model ([string]$pnp.Name) `
                -SerialNumber $serialNumber `
                -InterfaceType $interfaceType `
                -DeviceId $deviceId `
                -Size 0 `
                -Source 'DeviceManager:Win32_PnPEntity'
        }
    }
    catch {
        Write-Verbose "Device Manager enumeration failed: $($_.Exception.Message)"
    }

    # 3. Registry: USBSTOR stores USB mass-storage models and instance serial IDs.
    try {
        $usbStorPath = 'HKLM:\SYSTEM\CurrentControlSet\Enum\USBSTOR'
        if (Test-Path -LiteralPath $usbStorPath) {
            foreach ($modelKey in Get-ChildItem -LiteralPath $usbStorPath -ErrorAction Stop) {
                $modelName = $modelKey.PSChildName
                $modelName = $modelName -replace '^Disk&Ven_', ''
                $modelName = $modelName -replace '^Disk&', ''
                $modelName = $modelName -replace '&', ' '

                foreach ($instanceKey in Get-ChildItem -LiteralPath $modelKey.PSPath -ErrorAction Stop) {
                    $instanceName = $instanceKey.PSChildName
                    $serialNumber = Get-UsbStorageSerialNumber -InstanceName $instanceName
                    if ([string]::IsNullOrWhiteSpace($serialNumber)) {
                        continue
                    }

                    $friendlyName = ([string]$instanceKey.GetValue('FriendlyName')).Trim()
                    if ([string]::IsNullOrWhiteSpace($friendlyName)) {
                        $friendlyName = $modelName
                    }

                    $deviceId = "USBSTOR\$($modelKey.PSChildName)\$instanceName"
                    Add-DiskRecord `
                        -Dictionary $diskDictionary `
                        -Model $friendlyName `
                        -SerialNumber $serialNumber `
                        -InterfaceType 'USB' `
                        -DeviceId $deviceId `
                        -Size 0 `
                        -Source 'Registry:Enum\USBSTOR'
                }
            }
        }
    }
    catch {
        Write-Verbose "Registry USBSTOR enumeration failed: $($_.Exception.Message)"
    }

    $disks = @(
        foreach ($record in $diskDictionary.Values) {
            if ($UsbOnly -and
                -not ([string]$record.interfaceType).Equals(
                    'USB',
                    [System.StringComparison]::OrdinalIgnoreCase
                )) {
                continue
            }

            $record.status = 'UNKNOWN'

            if ($Check) {
                $isBlocked = $false
                foreach ($normalizedAlternative in $record.normalizedSerialNumbers) {
                    if ($blocked.Contains($normalizedAlternative)) {
                        $isBlocked = $true
                        break
                    }
                }
                if (-not $isBlocked -and $blocked.Contains($record.normalizedSerialNumber)) {
                    $isBlocked = $true
                }
                if ($isBlocked) {
                    $record.status = 'BLOCKED'
                }
            }

            if ($record.status -eq 'UNKNOWN') {
                $isAllowed = $false
                foreach ($normalizedAlternative in $record.normalizedSerialNumbers) {
                    if ($allowed.Contains($normalizedAlternative)) {
                        $isAllowed = $true
                        break
                    }
                }
                if (-not $isAllowed -and $allowed.Contains($record.normalizedSerialNumber)) {
                    $isAllowed = $true
                }
                if ($isAllowed) {
                    $record.status = 'ALLOWED'
                }
            }

            $record
        }
    )

    [System.IO.Directory]::CreateDirectory($logsDirectory) | Out-Null
    $scanTime = Get-Date
    $computerName = [string]$env:COMPUTERNAME
    if ([string]::IsNullOrWhiteSpace($computerName)) {
        $computerName = [System.Environment]::MachineName
    }
    $computerName = [regex]::Replace($computerName, '[^A-Za-z0-9._-]', '_')

    $baseBoard = Get-CimInstance -ClassName Win32_BaseBoard -ErrorAction Stop |
        Select-Object -First 1
    $baseBoardSerial = if ($null -ne $baseBoard -and
        -not [string]::IsNullOrWhiteSpace([string]$baseBoard.SerialNumber)) {
        ([string]$baseBoard.SerialNumber).Trim()
    }
    else {
        'UNKNOWN'
    }
    $baseBoardSerial = [regex]::Replace($baseBoardSerial, '[^A-Za-z0-9._-]', '_')
    $logName = 'scan_{0}_{1}_{2}.log' -f `
        $scanTime.ToString('yyyy-MM-dd_HH-mm-ss'), $computerName, $baseBoardSerial
    $logPath = Join-Path $logsDirectory $logName

    $logLines = New-Object System.Text.StringBuilder
    [void]$logLines.AppendLine('=' * 50)
    [void]$logLines.AppendLine(("Scan time: {0}" -f $scanTime.ToString('yyyy-MM-dd HH:mm:ss')))
    [void]$logLines.AppendLine('=' * 50)

    foreach ($disk in $disks) {
        [void]$logLines.AppendLine()
        [void]$logLines.AppendLine("Model: $($disk.model)")
        [void]$logLines.AppendLine("Serial: $(if ($disk.serialNumbers.Count -gt 0) { $disk.serialNumbers -join ', ' } else { $disk.serialNumber })")
        [void]$logLines.AppendLine("Interface: $($disk.interfaceType)")
        [void]$logLines.AppendLine("DeviceID: $($disk.deviceId)")
        [void]$logLines.AppendLine("Sources: $($disk.sources -join ', ')")
        [void]$logLines.AppendLine("Status: $($disk.status)")
    }

    [System.IO.File]::WriteAllText(
        $logPath,
        $logLines.ToString(),
        [System.Text.UTF8Encoding]::new($false)
    )

    $unknownCount = @($disks | Where-Object { $_.status -eq 'UNKNOWN' }).Count
    $blockedCount = @($disks | Where-Object { $_.status -eq 'BLOCKED' }).Count

    if ($Json) {
        $result = [ordered]@{
            scanTime = $scanTime.ToString('s')
            usbOnly = [bool]$UsbOnly
            check = [bool]$Check
            logFile = $logPath
            disks = $disks
            unknownCount = $unknownCount
            blockedCount = $blockedCount
        }

        $jsonText = ConvertTo-Json -InputObject $result -Depth 6
        if (-not [string]::IsNullOrWhiteSpace($JsonFilePath)) {
            [System.IO.File]::WriteAllText(
                $JsonFilePath,
                $jsonText,
                [System.Text.UTF8Encoding]::new($false)
            )
        }
        else {
            Write-Output $jsonText
        }
    }
    else {
        foreach ($disk in $disks) {
            $serialText = if ($disk.serialNumbers.Count -gt 0) {
                $disk.serialNumbers -join ', '
            }
            elseif (-not [string]::IsNullOrWhiteSpace($disk.serialNumber)) {
                $disk.serialNumber
            }
            else {
                '(serial number not available)'
            }

            if ($disk.status -eq 'ALLOWED') {
                Write-Host "[OK] $($disk.model) | Serial: $serialText" -ForegroundColor Green
            }
            elseif ($disk.status -eq 'BLOCKED') {
                Write-Host "[НЕДОЗВОЛЕНИЙ] $($disk.model) | Serial: $serialText" -ForegroundColor Red
            }
            else {
                Write-Host "[НЕІДЕНТИФІКОВАНИЙ] $($disk.model) | Serial: $serialText" -ForegroundColor Red
            }
        }

        Write-Host
        Write-Host "Log: $logPath"
    }

    if ($unknownCount -gt 0 -or $blockedCount -gt 0) {
        exit 1
    }

    exit 0
}
catch {
    if ($Json) {
        Write-ErrorJson -Exception $_.Exception
    }
    else {
        Write-Host "[ERROR] $($_.Exception.Message)" -ForegroundColor Red
    }

    exit 2
}
