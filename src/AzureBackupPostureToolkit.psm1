<#
.SYNOPSIS
    AzureBackupPostureToolkit module loader.

.DESCRIPTION
    Dot-sources all public and private functions and exports the public surface.
    Public functions are exported by name from the manifest; this loader keeps
    the export list in sync by exporting whatever lives in the Public folder.

.NOTES
    Author : Shannon Eldridge-Kuehn
    Blog   : https://wrongroadsworthtaking.com
#>

$public  = @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'Public')  -Filter '*.ps1' -ErrorAction SilentlyContinue)
$private = @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'Private') -Filter '*.ps1' -ErrorAction SilentlyContinue)

foreach ($file in @($private + $public)) {
    try {
        . $file.FullName
    }
    catch {
        Write-Error "Failed to import function file '$($file.FullName)': $_"
    }
}

Export-ModuleMember -Function $public.BaseName
