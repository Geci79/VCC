# Read-only offline VIDA catalog audit. No vehicle connection or CAN traffic.
param(
    [string]$VMName = 'VOLVO-LAB',
    [string]$Instance = '.\SQLEXPRESS',
    [PSCredential]$Credential,
    [ValidateRange(1,30000)][int]$MaxScripts = 15000,
    [string]$OutFile = (Join-Path ([Environment]::GetFolderPath('Desktop')) ('VCC_CoreLights_DynamicScan_' + (Get-Date -Format yyyyMMdd_HHmmss) + '.json'))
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
    $counts = [ordered]@{catalog_scripts=0; scripts_scanned=0; xml_members=0; raw_fc_write_scripts=0; split_candidate_scripts=0; explicit_fc_write_scripts=0; jc_reference_scripts=0; product_reference_scripts=0; omitted_matches=0; relevant_matches=0; failed_scripts=0; skipped_scripts=0; compressed_bytes=0; expanded_bytes=0; truncated=$false}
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
            $flags = [ordered]@{raw_fc_write=$false;raw_b8_prefix=$false;fc_reference=$false;explicit_fc_write=$false;jc_reference=$false;product_reference=$false}
            $ecus = New-Object 'System.Collections.Generic.HashSet[string]'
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
                            $candidate = ''
                            if ($xr.NodeType -eq [System.Xml.XmlNodeType]::Element) {
                                $candidate = ([string]$xr.GetAttribute('value')).Trim()
                                if ($xr.LocalName -eq 'identifier') {
                                    $ecu = [string]$xr.GetAttribute('ecu')
                                    if ($ecu) { $null = $ecus.Add($ecu) }
                                    if ($xr.GetAttribute('type') -eq 'BLOFF' -and $candidate -eq 'FC') {
                                        $flags.fc_reference=$true
                                        if (-not [string]::IsNullOrWhiteSpace($xr.GetAttribute('write'))) { $flags.explicit_fc_write=$true }
                                    }
                                }
                                if ($xr.LocalName -eq 'property' -and $xr.GetAttribute('name') -eq 'EcuType' -and $candidate) { $null = $ecus.Add($candidate) }
                                if ($xr.GetAttribute('textid') -eq '46843' -or $xr.GetAttribute('textId') -eq '46843' -or $xr.GetAttribute('name') -eq 'JC-AUTOMATIC DIPPED HEADLIGHTS') { $flags.jc_reference=$true }
                                if ($xr.HasAttributes -and $xr.MoveToFirstAttribute()) {
                                    do { if ($xr.Value -match '(?<!\d)31330690(?!\d)') { $flags.product_reference=$true } } while ($xr.MoveToNextAttribute())
                                    $null=$xr.MoveToElement()
                                }
                            } elseif ($xr.NodeType -in @([System.Xml.XmlNodeType]::Text,[System.Xml.XmlNodeType]::CDATA)) {
                                $candidate = ([string]$xr.Value).Trim()
                            } else { continue }
                            # Inspect value/text fields rather than opaque internal IDs. No payload exported.
                            if ($candidate -match '(?i)(?<![0-9A-F])(?:0x)?B8[\s,:;_-]*(?:0x)?FC') { $flags.raw_fc_write=$true }
                            if ($candidate -match '(?i)^\s*(?:0x)?B8(?:$|[\s{:,_-])') { $flags.raw_b8_prefix=$true }
                            if ($candidate -match '(?i)^(?:0x)?FC(?:$|[\s{:,_-])|^B9[\s,:;_-]*FC') { $flags.fc_reference=$true }
                            if ($candidate -match '(?<!\d)31330690(?!\d)') { $flags.product_reference=$true }
                        }
                    } finally { if ($xr) { $xr.Dispose() }; if ($stream) { $stream.Dispose() } }
                }
            } catch {
                $counts.failed_scripts++
                if ($failures.Count -lt 30) { $failures.Add([pscustomobject]@{script_id=$id; reason=$_.Exception.Message}) }
            } finally { if ($archive) { $archive.Dispose() }; if ($ms) { $ms.Dispose() } }
            $split = $flags.raw_b8_prefix -and $flags.fc_reference -and -not $flags.raw_fc_write
            if ($flags.raw_fc_write) { $counts.raw_fc_write_scripts++ }
            if ($split) { $counts.split_candidate_scripts++ }
            if ($flags.explicit_fc_write) { $counts.explicit_fc_write_scripts++ }
            if ($flags.jc_reference) { $counts.jc_reference_scripts++ }
            if ($flags.product_reference) { $counts.product_reference_scripts++ }
            if ($flags.raw_fc_write -or $split -or $flags.explicit_fc_write -or $flags.jc_reference -or $flags.product_reference) {
                $counts.relevant_matches++
                if ($hits.Count -lt 1000) {
                    $hits.Add([pscustomobject]@{script_id=$id;language_id=$lang;title=$title;ecu_catalog_ids=@($ecus | Sort-Object);raw_fc_write=$flags.raw_fc_write;split_candidate=$split;explicit_fc_write=$flags.explicit_fc_write;jc_reference=$flags.jc_reference;product_reference=$flags.product_reference;profile_models=@();p1_profile_count=0;profile_lookup='pending'})
                } else { $counts.omitted_matches++ }
            }
            if ($counts.truncated) { break }
        }
        $reader.Close()
        # For relevant scripts, identify actual mapped model families without exporting other script contents.
        $pc = $cn.CreateCommand()
        try {
            $pc.CommandTimeout=60
            $pc.CommandText=@'
SELECT vp.fkVehicleModel AS ModelID,COUNT(*) AS ProfileCount
FROM dbo.ScriptProfileMap sm
LEFT JOIN BaseData.dbo.VehicleProfile vp ON vp.id=sm.fkProfile
WHERE sm.fkScript=@ScriptID
GROUP BY vp.fkVehicleModel
ORDER BY vp.fkVehicleModel;
'@
            $null=$pc.Parameters.Add('@ScriptID',[System.Data.SqlDbType]::Char,16)
            foreach ($hit in $hits) {
                $pr=$null
                try {
                    $pc.Parameters['@ScriptID'].Value=$hit.script_id
                    $pr=$pc.ExecuteReader()
                    $models=New-Object 'System.Collections.Generic.List[object]'
                    while ($pr.Read()) {
                        $model=if ($pr.IsDBNull(0)) {$null} else {[int]$pr.GetValue(0)}
                        $n=[int]$pr.GetValue(1)
                        $models.Add([pscustomobject]@{model_id=$model;profile_count=$n})
                        if ($model -in @(1013,1014,1015,1033)) { $hit.p1_profile_count += $n }
                    }
                    $hit.profile_models=@($models.ToArray())
                    $hit.profile_lookup='complete'
                } catch { $hit.profile_lookup='error: '+$_.Exception.Message }
                finally { if ($pr) {$pr.Dispose()} }
            }
        } finally { $pc.Dispose() }
        [pscustomobject]@{version='0.3';database='DiagSwdlRepository';updateability=$mode;scope='Entire script catalog, one language per script; raw/dynamic FC write patterns, explicit FC write metadata, JC text ID, exact application part number; model-profile summary for each candidate';counts=[pscustomobject]$counts;matches=@($hits.ToArray());failures=@($failures.ToArray());note='Static metadata/pattern evidence only. A raw pattern may be unused or constructed differently; a split hit may be unrelated. No mapped P1 profile is not proof of incompatibility. No XML executed; no database or vehicle writes.'}
    } finally { if ($reader) { $reader.Dispose() }; if ($cmd) { $cmd.Dispose() }; $cn.Dispose() }
}
$clean = $result | Select-Object version,database,updateability,scope,counts,matches,failures,note
$clean | ConvertTo-Json -Depth 7 | Set-Content -LiteralPath $OutFile -Encoding UTF8
$clean.counts | Format-List
$clean.matches | Format-Table script_id,raw_fc_write,split_candidate,explicit_fc_write,jc_reference,product_reference,p1_profile_count,title -Wrap
Write-Host "Report offline: $OutFile"
