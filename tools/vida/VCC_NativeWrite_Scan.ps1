# Read-only offline VIDA catalog audit. No vehicle connection or CAN traffic.
param(
    [string]$VMName = 'VOLVO-LAB',
    [string]$Instance = '.\SQLEXPRESS',
    [PSCredential]$Credential,
    [ValidateRange(1,12000)][int]$MaxScripts = 6000,
    [string]$OutFile = (Join-Path ([Environment]::GetFolderPath('Desktop')) ('VCC_NativeWrite_Scan_' + (Get-Date -Format yyyyMMdd_HHmmss) + '.json'))
)
$ErrorActionPreference = 'Stop'
if (Test-Path -LiteralPath $OutFile) { throw 'Output already exists; choose a different OutFile.' }
if ((Get-VM -Name $VMName).State -ne 'Running') { throw 'Start VOLVO-LAB first.' }
if (-not $Credential) { $Credential = Get-Credential -Message 'Windows credentials for VOLVO-LAB (local only)' }
if (-not $Credential) { throw 'Cancelled.' }
$result = Invoke-Command -VMName $VMName -Credential $Credential -ArgumentList $Instance,$MaxScripts -ScriptBlock {
    param($instance,$maxScripts)
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName System.IO.Compression
    $builder = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
    $builder['Data Source'] = $instance
    $builder['Initial Catalog'] = 'DiagSwdlRepository'
    $builder['Integrated Security'] = $true
    $builder['Connect Timeout'] = 10
    $cn = New-Object System.Data.SqlClient.SqlConnection $builder.ConnectionString
    $hits = New-Object 'System.Collections.Generic.List[object]'
    $failures = New-Object 'System.Collections.Generic.List[object]'
    $counts = [ordered]@{scripts_scanned=0; xml_members=0; block_write_identifiers=0; service17_identifiers=0; relevant_matches=0; failed_scripts=0; skipped_scripts=0; compressed_bytes=0; expanded_bytes=0; truncated=$false}
    $maxCompressed = 256MB
    $maxExpanded = 768MB
    $cmd = $null; $reader = $null
    try {
        $cn.Open()
        $cmd = $cn.CreateCommand()
        $cmd.CommandTimeout = 240
        $cmd.CommandText = "SELECT CAST(DATABASEPROPERTYEX(DB_NAME(),'Updateability') AS varchar(32))"
        $mode = [string]$cmd.ExecuteScalar()
        if ($mode -ne 'READ_ONLY') { throw "Expected read-only DiagSwdlRepository; actual: $mode" }
        # Eligible model profiles (P1 V50, S40 II, C30, C70 II).
        # One localized XML per script; English preferred when present.
        $cmd.CommandText = @'
WITH Candidate AS (
    SELECT sc.fkScript, sc.fkLanguage, sc.DisplayText, sc.XmlDataCompressed,
           ROW_NUMBER() OVER (PARTITION BY sc.fkScript ORDER BY CASE WHEN sc.fkLanguage=4 THEN 0 ELSE 1 END,sc.fkLanguage) AS rn
    FROM dbo.ScriptContent sc
    WHERE sc.XmlDataCompressed IS NOT NULL
      AND EXISTS (
        SELECT 1 FROM dbo.ScriptProfileMap sm
        JOIN BaseData.dbo.VehicleProfile vp ON vp.id=sm.fkProfile
        WHERE sm.fkScript=sc.fkScript AND vp.fkVehicleModel IN (1013,1014,1015,1033)
      )
)
SELECT TOP (@Limit) fkScript,fkLanguage,DisplayText,XmlDataCompressed
FROM Candidate WHERE rn=1
ORDER BY fkScript;
'@
        $null = $cmd.Parameters.Add('@Limit',[System.Data.SqlDbType]::Int)
        $cmd.Parameters['@Limit'].Value = $maxScripts+1
        $reader = $cmd.ExecuteReader()
        while ($reader.Read()) {
            if ($counts.scripts_scanned -ge $maxScripts) { $counts.truncated=$true; break }
            $counts.scripts_scanned++
            $id = ([string]$reader.GetValue(0)).Trim()
            $lang = [int]$reader.GetValue(1)
            $title = if ($reader.IsDBNull(2)) { '' } else { ([string]$reader.GetValue(2)).Trim() }
            $blob = [byte[]]$reader.GetValue(3)
            if ($counts.compressed_bytes + $blob.Length -gt $maxCompressed) { $counts.truncated=$true; break }
            $counts.compressed_bytes += $blob.Length
            if ($blob.Length -gt 4MB) { $counts.skipped_scripts++; continue }
            $ms = $null; $archive = $null
            try {
                if ($blob.Length -lt 4 -or $blob[0] -ne 0x50 -or $blob[1] -ne 0x4B) { throw 'Not a ZIP-format XML container' }
                $ms = [System.IO.MemoryStream]::new($blob)
                $archive = [System.IO.Compression.ZipArchive]::new($ms,[System.IO.Compression.ZipArchiveMode]::Read,$false)
                foreach ($entry in $archive.Entries) {
                    if ($entry.Length -eq 0) { continue }
                    if ($entry.Length -gt 8MB) { throw 'XML member exceeds scan limit' }
                    if ($counts.expanded_bytes + $entry.Length -gt $maxExpanded) { $counts.truncated=$true; break }
                    $counts.expanded_bytes += $entry.Length
                    $stream = $null; $xr = $null
                    try {
                        $settings = New-Object System.Xml.XmlReaderSettings
                        $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
                        $settings.XmlResolver = $null
                        $settings.MaxCharactersInDocument = 8MB
                        $stream = $entry.Open()
                        $xr = [System.Xml.XmlReader]::Create($stream,$settings)
                        $counts.xml_members++
                        while ($xr.Read()) {
                            if ($xr.NodeType -ne [System.Xml.XmlNodeType]::Element -or $xr.LocalName -ne 'identifier') { continue }
                            if ($xr.GetAttribute('type') -ne 'BLOFF') { continue }
                            $write = $xr.GetAttribute('write')
                            if ([string]::IsNullOrWhiteSpace($write)) { continue }
                            $counts.block_write_identifiers++
                            if ($write -eq '17') { $counts.service17_identifiers++ }
                            $block = ([string]$xr.GetAttribute('value')).Trim().ToUpperInvariant()
                            $ecu = [string]$xr.GetAttribute('ecu')
                            # Only report the three project-relevant block identifiers.
                            # No raw payloads, security records, command frames, or XML contents.
                            if ($block -notin @('FC','6A','80')) { continue }
                            $counts.relevant_matches++
                            if ($hits.Count -lt 300) {
                                $hits.Add([pscustomobject]@{script_id=$id;language_id=$lang;title=$title;ecu_catalog_id=$ecu;ecu_mode=$xr.GetAttribute('ecuMode');block=$block;read_service_id=$xr.GetAttribute('read');write_service_id=$write;native_B8_reference=($write -eq '17')})
                            }
                        }
                    } finally { if ($xr) { $xr.Dispose() }; if ($stream) { $stream.Dispose() } }
                }
            } catch {
                $counts.failed_scripts++
                if ($failures.Count -lt 30) { $failures.Add([pscustomobject]@{script_id=$id; reason=$_.Exception.Message}) }
            } finally { if ($archive) { $archive.Dispose() }; if ($ms) { $ms.Dispose() } }
            if ($counts.truncated) { break }
        }
        [pscustomobject]@{version='0.1';database='DiagSwdlRepository';updateability=$mode;scope='P1 model-linked profiles; one language per script; exact BLOFF identifier with a write attribute';counts=[pscustomobject]$counts;matches=@($hits.ToArray());failures=@($failures.ToArray());note='Metadata only. A matching offset in another ECU does not prove PJB applicability. Missing or truncated matches do not prove lack of support. No XML executed; no database or vehicle writes.'}
    } finally { if ($reader) { $reader.Dispose() }; if ($cmd) { $cmd.Dispose() }; $cn.Dispose() }
}
$clean = $result | Select-Object version,database,updateability,scope,counts,matches,failures,note
$clean | ConvertTo-Json -Depth 7 | Set-Content -LiteralPath $OutFile -Encoding UTF8
$clean.counts | Format-List
$clean.matches | Format-Table script_id,ecu_catalog_id,block,write_service_id,title -Wrap
Write-Host "Report offline: $OutFile"
