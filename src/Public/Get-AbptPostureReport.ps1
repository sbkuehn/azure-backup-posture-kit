function Get-AbptPostureReport {
    <#
    .SYNOPSIS
        Produces a tiered posture assessment across all vaults in scope.

    .DESCRIPTION
        Runs the full inventory, assigns each vault a posture tier
        (Strong, Moderate, Weak), generates human-readable findings, and
        renders a console summary. Optionally exports to CSV, JSON, or a
        standalone HTML report suitable for stakeholders.

        Tier criteria:
          Strong   : immutability Locked, soft delete AlwaysOn, retention at
                     or above the floor
          Moderate : immutability Enabled or Locked, soft delete not Disabled
          Weak     : everything else

        Resource Guard status is reported as a separate signal rather than
        folded into the tier.

    .PARAMETER SubscriptionId
        One or more subscription IDs to scope the report. Defaults to all
        enabled subscriptions.

    .PARAMETER SoftDeleteFloorDays
        Minimum acceptable soft delete retention in days for the Strong tier.
        Defaults to 30.

    .PARAMETER ExportPath
        Optional path to write the report. Format is inferred from the
        extension unless -Format is supplied.

    .PARAMETER Format
        Export format: Csv, Json, or Html.

    .PARAMETER PassThru
        Emit the per-vault result objects to the pipeline in addition to the
        console summary.

    .EXAMPLE
        Get-AbptPostureReport

        Console summary for the full tenant.

    .EXAMPLE
        Get-AbptPostureReport -ExportPath ./posture.html -Format Html

        Stakeholder-ready HTML report.

    .EXAMPLE
        Get-AbptPostureReport -PassThru | Where-Object Tier -eq 'Weak'

        Pipeline access to weak-tier vaults for further automation.

    .NOTES
        Author : Shannon Eldridge-Kuehn
        Blog   : https://wrongroadsworthtaking.com
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter()]
        [string[]]$SubscriptionId,

        [Parameter()]
        [ValidateSet('RecoveryServicesVault', 'BackupVault', 'All')]
        [string]$VaultType = 'All',

        [Parameter()]
        [ValidateRange(14, 180)]
        [int]$SoftDeleteFloorDays = 30,

        [Parameter()]
        [string]$ExportPath,

        [Parameter()]
        [ValidateSet('Csv', 'Json', 'Html')]
        [string]$Format,

        [Parameter()]
        [switch]$PassThru
    )

    $inventory = Get-AbptVaultInventory -SubscriptionId $SubscriptionId -VaultType $VaultType

    if (-not $inventory) {
        Write-Warning 'No Recovery Services Vaults found in scope.'
        return
    }

    $results = foreach ($vault in $inventory) {
        $signals = [PSCustomObject]@{
            ImmutabilityState       = $vault.ImmutabilityState
            SoftDeleteState         = $vault.SoftDeleteState
            SoftDeleteRetentionDays = $vault.SoftDeleteRetentionDays
            ResourceGuardConfigured = $vault.ResourceGuardConfigured
        }

        $tier    = Get-AbptPostureTier -Signals $signals -SoftDeleteFloorDays $SoftDeleteFloorDays
        $finding = Get-AbptFinding     -Signals $signals -SoftDeleteFloorDays $SoftDeleteFloorDays

        [PSCustomObject]@{
            PSTypeName              = 'Abpt.PostureReportItem'
            Subscription            = $vault.Subscription
            VaultType               = $vault.VaultType
            VaultName               = $vault.VaultName
            ResourceGroup           = $vault.ResourceGroup
            Location                = $vault.Location
            Tier                    = $tier
            ImmutabilityState       = $vault.ImmutabilityState
            SoftDeleteState         = $vault.SoftDeleteState
            SoftDeleteRetentionDays = $vault.SoftDeleteRetentionDays
            ResourceGuardConfigured = $vault.ResourceGuardConfigured
            Findings                = $finding
        }
    }

    # Console summary
    Write-Host ''
    Write-Host '=== Azure Backup Posture Summary ===' -ForegroundColor Cyan
    Write-Host ''

    foreach ($tierName in @('Strong', 'Moderate', 'Weak')) {
        $count = @($results | Where-Object Tier -eq $tierName).Count
        $color = switch ($tierName) {
            'Strong'   { 'Green' }
            'Moderate' { 'Yellow' }
            'Weak'     { 'Red' }
        }
        Write-Host ('{0,-8} : {1,3} vault(s)' -f $tierName, $count) -ForegroundColor $color
    }

    $weak = @($results | Where-Object Tier -eq 'Weak' | Select-Object -First 10)
    if ($weak.Count -gt 0) {
        Write-Host ''
        Write-Host 'Top findings:' -ForegroundColor Cyan
        foreach ($item in $weak) {
            Write-Host ("  [Weak] {0,-22} {1,-30} {2}" -f $item.VaultType, $item.VaultName, $item.Findings) -ForegroundColor Red
        }
    }
    Write-Host ''

    # Export
    if ($ExportPath) {
        $resolvedFormat = $Format
        if (-not $resolvedFormat) {
            $resolvedFormat = switch -Regex ([System.IO.Path]::GetExtension($ExportPath)) {
                '\.csv$'  { 'Csv' }
                '\.json$' { 'Json' }
                '\.html?$' { 'Html' }
                default   { throw "Cannot infer format from '$ExportPath'. Supply -Format." }
            }
        }

        switch ($resolvedFormat) {
            'Csv' {
                $results | Export-Csv -Path $ExportPath -NoTypeInformation
            }
            'Json' {
                $results | ConvertTo-Json -Depth 4 | Set-Content -Path $ExportPath
            }
            'Html' {
                $generated = Get-Date -Format 'yyyy-MM-dd HH:mm'
                $rows = foreach ($item in ($results | Sort-Object Tier, Subscription, VaultName)) {
                    $tierClass = $item.Tier.ToLower()
                    "<tr class=""$tierClass""><td>$($item.Tier)</td><td>$($item.Subscription)</td><td>$($item.VaultType)</td><td>$($item.VaultName)</td><td>$($item.ImmutabilityState)</td><td>$($item.SoftDeleteState)</td><td>$($item.SoftDeleteRetentionDays)</td><td>$($item.ResourceGuardConfigured)</td><td>$($item.Findings)</td></tr>"
                }

                $html = @"
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Azure Backup Posture Report</title>
<style>
  body { font-family: 'IBM Plex Mono', Consolas, monospace; background: #0d1421; color: #e2e8f0; margin: 2rem; }
  h1 { color: #f59e0b; border-bottom: 2px solid #f59e0b; padding-bottom: .5rem; }
  .meta { color: #94a3b8; font-size: .85rem; margin-bottom: 1.5rem; }
  table { border-collapse: collapse; width: 100%; font-size: .85rem; }
  th { background: #1e293b; color: #f59e0b; text-align: left; padding: .5rem .75rem; }
  td { padding: .5rem .75rem; border-bottom: 1px solid #1e293b; }
  tr.strong td:first-child   { color: #34d399; font-weight: bold; }
  tr.moderate td:first-child { color: #fbbf24; font-weight: bold; }
  tr.weak td:first-child     { color: #f87171; font-weight: bold; }
</style>
</head>
<body>
<h1>Azure Backup Posture Report</h1>
<div class="meta">Generated $generated | Soft delete floor: $SoftDeleteFloorDays days | AzureBackupPostureToolkit</div>
<table>
<thead><tr><th>Tier</th><th>Subscription</th><th>Type</th><th>Vault</th><th>Immutability</th><th>Soft Delete</th><th>Retention (d)</th><th>Resource Guard</th><th>Findings</th></tr></thead>
<tbody>
$($rows -join "`n")
</tbody>
</table>
</body>
</html>
"@
                Set-Content -Path $ExportPath -Value $html
            }
        }

        Write-Host "Report exported: $ExportPath" -ForegroundColor Green
    }

    if ($PassThru) {
        $results
    }
}
