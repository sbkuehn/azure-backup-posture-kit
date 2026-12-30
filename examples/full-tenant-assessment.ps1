<#
.SYNOPSIS
    Example: full tenant posture assessment with exports.

.DESCRIPTION
    Runs the complete assessment workflow: posture report to console,
    HTML export for stakeholders, CSV export for tracking, and a
    pipeline pass to isolate weak vaults for follow-up.

.NOTES
    Author : Shannon Eldridge-Kuehn
    Blog   : https://wrongroadsworthtaking.com
#>

Import-Module "$PSScriptRoot/../src/AzureBackupPostureToolkit.psd1" -Force

if (-not (Get-AzContext)) {
    Connect-AzAccount
}

$timestamp = Get-Date -Format 'yyyyMMdd-HHmm'

# Console summary + HTML for stakeholders
Get-AbptPostureReport -ExportPath "./posture-$timestamp.html" -Format Html

# CSV for trend tracking, weak vaults isolated for follow-up
$results = Get-AbptPostureReport -PassThru
$results | Export-Csv "./posture-$timestamp.csv" -NoTypeInformation

$weak = $results | Where-Object Tier -eq 'Weak'
if ($weak) {
    Write-Host "`n$(@($weak).Count) vault(s) in the Weak tier. See docs/remediation-runbook.md for sequencing." -ForegroundColor Yellow
    $weak | Select-Object Subscription, VaultType, VaultName, Findings | Format-Table -Wrap
}
