function Resolve-AbptSubscription {
    <#
    .SYNOPSIS
        Resolves the target subscription set for a toolkit operation.

    .DESCRIPTION
        If no subscription IDs are provided, returns every enabled subscription
        visible to the current context. Otherwise validates and returns the
        requested subscriptions.
    #>
    [CmdletBinding()]
    param (
        [Parameter()]
        [string[]]$SubscriptionId
    )

    $all = Get-AzSubscription -ErrorAction Stop | Where-Object { $_.State -eq 'Enabled' }

    if (-not $SubscriptionId) {
        return $all
    }

    $resolved = foreach ($id in $SubscriptionId) {
        $match = $all | Where-Object { $_.Id -eq $id }
        if (-not $match) {
            Write-Warning "Subscription '$id' not found or not enabled in the current context. Skipping."
            continue
        }
        $match
    }

    if (-not $resolved) {
        throw 'None of the requested subscriptions were resolvable in the current context.'
    }

    return $resolved
}

function Get-AbptVaultSecuritySignals {
    <#
    .SYNOPSIS
        Extracts security-relevant properties from a Recovery Services Vault object.

    .DESCRIPTION
        Normalizes immutability state, soft delete configuration, and Resource
        Guard association into a consistent shape. Properties absent on older
        vault objects resolve to explicit sentinel values rather than nulls so
        downstream reporting is deterministic.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]$Vault
    )

    $props = $Vault.Properties

    $immutability = 'NotConfigured'
    if ($props.ImmutabilitySettings -and $props.ImmutabilitySettings.ImmutabilityState) {
        $immutability = [string]$props.ImmutabilitySettings.ImmutabilityState
    }

    $softDeleteState = 'Unknown'
    $softDeleteDays  = $null
    if ($props.SecuritySettings -and $props.SecuritySettings.SoftDeleteSettings) {
        $sd = $props.SecuritySettings.SoftDeleteSettings
        if ($sd.SoftDeleteState) { $softDeleteState = [string]$sd.SoftDeleteState }
        if ($null -ne $sd.SoftDeleteRetentionPeriodInDays) { $softDeleteDays = [int]$sd.SoftDeleteRetentionPeriodInDays }
    }

    $resourceGuardConfigured = $false
    if ($props.PSObject.Properties.Name -contains 'ResourceGuardOperationRequests') {
        $rg = $props.ResourceGuardOperationRequests
        if ($rg -and @($rg).Count -gt 0) { $resourceGuardConfigured = $true }
    }

    [PSCustomObject]@{
        ImmutabilityState       = $immutability
        SoftDeleteState         = $softDeleteState
        SoftDeleteRetentionDays = $softDeleteDays
        ResourceGuardConfigured = $resourceGuardConfigured
    }
}

function Get-AbptPostureTier {
    <#
    .SYNOPSIS
        Assigns a posture tier to a vault based on its security signals.

    .DESCRIPTION
        Strong   : immutability Locked, soft delete AlwaysOn, retention at or above floor
        Moderate : immutability Enabled or Locked, soft delete not Disabled
        Weak     : everything else

        Resource Guard is intentionally excluded from the tier calculation and
        reported as a separate signal. MUA deployment is a cross-team
        architectural decision that scoring should surface, not silently
        penalize.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]$Signals,

        [Parameter()]
        [int]$SoftDeleteFloorDays = 30
    )

    $immutable  = $Signals.ImmutabilityState
    $sdState    = $Signals.SoftDeleteState
    $sdDays     = $Signals.SoftDeleteRetentionDays

    if ($immutable -eq 'Locked' -and $sdState -eq 'AlwaysOn' -and $sdDays -ge $SoftDeleteFloorDays) {
        return 'Strong'
    }

    if ($immutable -in @('Enabled', 'Locked') -and $sdState -notin @('Disabled')) {
        return 'Moderate'
    }

    return 'Weak'
}

function Get-AbptFinding {
    <#
    .SYNOPSIS
        Produces a human-readable finding string for a vault's signal set.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]$Signals,

        [Parameter()]
        [int]$SoftDeleteFloorDays = 30
    )

    $findings = [System.Collections.Generic.List[string]]::new()

    switch ($Signals.ImmutabilityState) {
        'NotConfigured' { $findings.Add('Immutability not configured') }
        'Disabled'      { $findings.Add('Immutability disabled') }
        'Enabled'       { $findings.Add('Immutability enabled but reversible; consider locking after retention validation') }
    }

    switch ($Signals.SoftDeleteState) {
        'Disabled' { $findings.Add('Soft delete disabled') }
        'Enabled'  { $findings.Add('Soft delete reversible; consider AlwaysOn to close the disable-first attack path') }
        'Unknown'  { $findings.Add('Soft delete state could not be determined') }
    }

    if ($null -ne $Signals.SoftDeleteRetentionDays -and $Signals.SoftDeleteRetentionDays -lt $SoftDeleteFloorDays) {
        $findings.Add("Soft delete retention $($Signals.SoftDeleteRetentionDays) days is below the $SoftDeleteFloorDays day floor")
    }

    if (-not $Signals.ResourceGuardConfigured) {
        $findings.Add('No Resource Guard association; destructive operations require only single-admin authorization')
    }

    if ($findings.Count -eq 0) {
        return 'No findings'
    }

    return ($findings -join '; ')
}
