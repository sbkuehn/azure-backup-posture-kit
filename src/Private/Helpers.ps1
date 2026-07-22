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

function ConvertTo-AbptImmutabilityState {
    <#
    .SYNOPSIS
        Normalizes immutability state across vault types.

    .DESCRIPTION
        Recovery Services Vaults and Backup Vaults report immutability with
        slightly different vocabularies depending on API surface and module
        version (Enabled vs Unlocked for the reversible state). This function
        maps everything to a canonical set:

            NotConfigured | Disabled | Enabled | Locked

        Enabled always means active but reversible; Locked always means
        active and irreversible.
    #>
    [CmdletBinding()]
    param (
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$State
    )

    if ([string]::IsNullOrWhiteSpace($State)) { return 'NotConfigured' }

    switch ($State) {
        'Locked'   { return 'Locked' }
        'Enabled'  { return 'Enabled' }
        'Unlocked' { return 'Enabled' }
        'Disabled' { return 'Disabled' }
        default    { return $State }
    }
}

function ConvertTo-AbptSoftDeleteState {
    <#
    .SYNOPSIS
        Normalizes soft delete state across vault types.

    .DESCRIPTION
        Recovery Services Vaults report Enabled / Disabled / AlwaysOn.
        Backup Vaults report On / Off / AlwaysOn. This function maps
        everything to a canonical set:

            Unknown | Disabled | Enabled | AlwaysOn
    #>
    [CmdletBinding()]
    param (
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$State
    )

    if ([string]::IsNullOrWhiteSpace($State)) { return 'Unknown' }

    switch ($State) {
        'AlwaysOn' { return 'AlwaysOn' }
        'Enabled'  { return 'Enabled' }
        'On'       { return 'Enabled' }
        'Disabled' { return 'Disabled' }
        'Off'      { return 'Disabled' }
        default    { return $State }
    }
}

function Get-AbptRsvSecuritySignals {
    <#
    .SYNOPSIS
        Extracts normalized security signals from a Recovery Services Vault.

    .DESCRIPTION
        Reads immutability state, soft delete configuration, and Resource
        Guard association from an Az.RecoveryServices vault object.
        Properties absent on older vault objects resolve to explicit
        sentinel values so downstream reporting is deterministic.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]$Vault
    )

    $props = $Vault.Properties

    $immutabilityRaw = $null
    if ($props.ImmutabilitySettings -and $props.ImmutabilitySettings.ImmutabilityState) {
        $immutabilityRaw = [string]$props.ImmutabilitySettings.ImmutabilityState
    }

    $softDeleteRaw  = $null
    $softDeleteDays = $null
    if ($props.SecuritySettings -and $props.SecuritySettings.SoftDeleteSettings) {
        $sd = $props.SecuritySettings.SoftDeleteSettings
        if ($sd.SoftDeleteState) { $softDeleteRaw = [string]$sd.SoftDeleteState }
        if ($null -ne $sd.SoftDeleteRetentionPeriodInDays) { $softDeleteDays = [int]$sd.SoftDeleteRetentionPeriodInDays }
    }

    $resourceGuardConfigured = $false
    if ($props.PSObject.Properties.Name -contains 'ResourceGuardOperationRequests') {
        $rg = $props.ResourceGuardOperationRequests
        if ($rg -and @($rg).Count -gt 0) { $resourceGuardConfigured = $true }
    }

    [PSCustomObject]@{
        VaultType               = 'RecoveryServicesVault'
        ImmutabilityState       = ConvertTo-AbptImmutabilityState -State $immutabilityRaw
        SoftDeleteState         = ConvertTo-AbptSoftDeleteState -State $softDeleteRaw
        SoftDeleteRetentionDays = $softDeleteDays
        ResourceGuardConfigured = $resourceGuardConfigured
    }
}

function Get-AbptBackupVaultSecuritySignals {
    <#
    .SYNOPSIS
        Extracts normalized security signals from a Backup Vault.

    .DESCRIPTION
        Reads immutability state, soft delete configuration, and Resource
        Guard association from an Az.DataProtection Backup Vault object.

        Az.DataProtection flattens vault properties onto the top-level
        object in current module versions, but older versions nest them
        under .Property. Both shapes are handled, and any missing property
        resolves to an explicit sentinel value.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]$Vault
    )

    # Handle both flattened (current) and nested (older) object shapes
    $source = $Vault
    if ($Vault.PSObject.Properties.Name -contains 'Property' -and $Vault.Property) {
        $source = $Vault.Property
    }

    $immutabilityRaw = $null
    foreach ($candidate in @('ImmutabilityState')) {
        if ($source.PSObject.Properties.Name -contains $candidate -and $source.$candidate) {
            $immutabilityRaw = [string]$source.$candidate
            break
        }
    }
    if (-not $immutabilityRaw -and
        $source.PSObject.Properties.Name -contains 'SecuritySetting' -and
        $source.SecuritySetting.ImmutabilitySetting.State) {
        $immutabilityRaw = [string]$source.SecuritySetting.ImmutabilitySetting.State
    }

    $softDeleteRaw  = $null
    $softDeleteDays = $null
    if ($source.PSObject.Properties.Name -contains 'SoftDeleteState' -and $source.SoftDeleteState) {
        $softDeleteRaw = [string]$source.SoftDeleteState
    }
    foreach ($candidate in @('SoftDeleteRetentionDurationInDay', 'SoftDeleteRetentionDurationInDays')) {
        if ($source.PSObject.Properties.Name -contains $candidate -and $null -ne $source.$candidate) {
            $softDeleteDays = [int]$source.$candidate
            break
        }
    }
    if (-not $softDeleteRaw -and
        $source.PSObject.Properties.Name -contains 'SecuritySetting' -and
        $source.SecuritySetting.SoftDeleteSetting) {
        $sd = $source.SecuritySetting.SoftDeleteSetting
        if ($sd.State) { $softDeleteRaw = [string]$sd.State }
        if ($null -ne $sd.RetentionDurationInDay) { $softDeleteDays = [int]$sd.RetentionDurationInDay }
    }

    $resourceGuardConfigured = $false
    foreach ($candidate in @('ResourceGuardOperationRequest', 'ResourceGuardOperationRequests')) {
        if ($source.PSObject.Properties.Name -contains $candidate) {
            $rg = $source.$candidate
            if ($rg -and @($rg).Count -gt 0) { $resourceGuardConfigured = $true }
            break
        }
    }

    [PSCustomObject]@{
        VaultType               = 'BackupVault'
        ImmutabilityState       = ConvertTo-AbptImmutabilityState -State $immutabilityRaw
        SoftDeleteState         = ConvertTo-AbptSoftDeleteState -State $softDeleteRaw
        SoftDeleteRetentionDays = $softDeleteDays
        ResourceGuardConfigured = $resourceGuardConfigured
    }
}

function Get-AbptPostureTier {
    <#
    .SYNOPSIS
        Assigns a posture tier based on normalized security signals.

    .DESCRIPTION
        Strong   : immutability Locked, soft delete AlwaysOn, retention at or above floor
        Moderate : immutability Enabled or Locked, soft delete not Disabled
        Weak     : everything else

        The tier logic operates on normalized states, so it applies
        identically to Recovery Services Vaults and Backup Vaults.

        Resource Guard is intentionally excluded from the tier calculation
        and reported as a separate signal. MUA deployment is a cross-team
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

    $immutable = $Signals.ImmutabilityState
    $sdState   = $Signals.SoftDeleteState
    $sdDays    = $Signals.SoftDeleteRetentionDays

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
        Produces a human-readable finding string for a signal set.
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
