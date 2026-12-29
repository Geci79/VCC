# Read-only offline VIDA catalog audit. No vehicle connection or CAN traffic.
param(
    [string]$VMName = 'VOLVO-LAB',
    [string]$Instance = '.\SQLEXPRESS',
    [PSCredential]$Credential,
    [ValidateRange(1,30000)][int]$MaxScripts = 15000,
    [string]$OutFile = (Join-Path ([Environment]::GetFolderPath('Desktop')) ('VCC_CoreLights_Scan_' + (Get-Date -Format yyyyMMdd_HHmmss) + '.json'))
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
    $counts = [ordered]@{catalog_scripts=0; scripts_scanned=0; xml_members=0; carconfig_read_refs=0; carconfig_write_refs=0; comfort_read_refs=0; comfort_write_refs=0; lighting_write_refs=0; omitted_matches=0; block_write_identifiers=0; service17_identifiers=0; relevant_matches=0; failed_scripts=0; skipped_scripts=0; compressed_bytes=0; expanded_bytes=0; truncated=$false}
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
        # Entire catalog, including general/unmapped and other-model scripts.
        $cmd.CommandText = 'SELECT COUNT(DISTINCT fkScript) FROM dbo.ScriptContent WHERE XmlDataCompressed IS NOT NULL'
        $counts.catalog_scripts = [int]$cmd.ExecuteScalar()
        # One localized XML per script; language 4 preferred when present.
        $cmd.CommandText = @'
WITH Candidate AS (
    SELECT sc.fkScript, sc.fkLanguage, sc.DisplayText, sc.XmlDataCompressed,
           ROW_NUMBER() OVER (PARTITION BY sc.fkScript ORDER BY CASE WHEN sc.fkLanguage=4 THEN 0 ELSE 1 END,sc.fkLanguage) AS rn
    FROM dbo.ScriptContent sc
    WHERE sc.XmlDataCompressed IS NOT NULL

)
SELECT TOP (@Limit) fkScript,fkLanguage,DisplayText,XmlDataCompressed
FROM Candidate WHERE rn=1
ORDER BY CASE WHEN DisplayText LIKE '%light%' OR DisplayText LIKE '%lamp%' OR DisplayText LIKE '%beam%' OR DisplayText LIKE '%anabbagl%' OR DisplayText LIKE '%CarConfig%' OR DisplayText LIKE '%DRL%' THEN 0 ELSE 1 END, fkScript;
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
                            $read = $xr.GetAttribute('read')
                            $hasWrite = -not [string]::IsNullOrWhiteSpace($write)
                            $hasRead = -not [string]::IsNullOrWhiteSpace($read)
                            if ($hasWrite) { $counts.block_write_identifiers++ }
                            if ($write -eq '17') { $counts.service17_identifiers++ }
                            $block = ([string]$xr.GetAttribute('value')).Trim().ToUpperInvariant()
                            $ecu = [string]$xr.GetAttribute('ecu')
                            # Exact catalog IDs encountered in original P1 CEM scripts.
                            # Other models or ECU types require separate applicability review.
                            $knownCem = $ecu -in @('372302','372304')
                            $isLightTitle = $title -match '(?i)light|lamp|beam|DRL|twilight|crepuscol|anabbagl|fendinebb|illumin|ljus|tagfahr|scheinwerfer'
                            $category = $null
                            if ($knownCem -and $block -eq 'FC') {
                                if ($hasRead) { $counts.carconfig_read_refs++ }
                                if ($hasWrite) { $counts.carconfig_write_refs++ }
                                $category = 'CarConfig reference on known CEM catalog ID'
                            } elseif ($knownCem -and $block -eq '80') {
                                if ($hasRead) { $counts.comfort_read_refs++ }
                                if ($hasWrite) { $counts.comfort_write_refs++ }
                                $category = 'Comfort block reference on known CEM catalog ID'
                            } elseif ($hasWrite -and $isLightTitle) {
                                $counts.lighting_write_refs++
                                $category = 'Lighting-title block write reference; ECU applicability unknown'
                            } elseif ($hasWrite -and $block -eq 'FC') {
                                $category = 'FC write on another catalog ID; applicability unknown'
                            }
                            if (-not $category) { continue }
                            $counts.relevant_matches++
                            if ($hits.Count -lt 1000) {
                                $hits.Add([pscustomobject]@{category=$category;script_id=$id;language_id=$lang;title=$title;ecu_catalog_id=$ecu;ecu_mode=$xr.GetAttribute('ecuMode');block=$block;read_service_id=$read;write_service_id=$write;native_B8_reference=($write -eq '17')})
                            } else { $counts.omitted_matches++ }
                        }
                    } finally { if ($xr) { $xr.Dispose() }; if ($stream) { $stream.Dispose() } }
                }
            } catch {
                $counts.failed_scripts++
                if ($failures.Count -lt 30) { $failures.Add([pscustomobject]@{script_id=$id; reason=$_.Exception.Message}) }
            } finally { if ($archive) { $archive.Dispose() }; if ($ms) { $ms.Dispose() } }
            if ($counts.truncated) { break }
        }
        [pscustomobject]@{version='0.2';database='DiagSwdlRepository';updateability=$mode;scope='Entire script catalog, one language per script; FC and 80 read/write references on known P1 CEM catalog IDs, FC writes on other IDs, lighting-title block writes; no model-specific applicability assumed';counts=[pscustomobject]$counts;matches=@($hits.ToArray());failures=@($failures.ToArray());note='Metadata only. A matching offset in another ECU does not prove PJB applicability. Missing or truncated matches do not prove lack of support. No XML executed; no database or vehicle writes.'}
    } finally { if ($reader) { $reader.Dispose() }; if ($cmd) { $cmd.Dispose() }; $cn.Dispose() }
}
$clean = $result | Select-Object version,database,updateability,scope,counts,matches,failures,note
$clean | ConvertTo-Json -Depth 7 | Set-Content -LiteralPath $OutFile -Encoding UTF8
$clean.counts | Format-List
$clean.matches | Format-Table script_id,ecu_catalog_id,block,read_service_id,write_service_id,title -Wrap
Write-Host "Report offline: $OutFile"
