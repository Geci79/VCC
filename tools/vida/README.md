# Offline VIDA metadata scanners

These original PowerShell tools were used during the 29 December 2026 research session. They use Windows PowerShell with Hyper-V PowerShell Direct and integrated SQL authentication in an existing Windows guest. An authorized local VIDA catalog is required; none is distributed.

| Script | Purpose |
| --- | --- |
| VCC_NativeWrite_Scan.ps1 (0.1) | P1-model-linked catalog search for declared block-write metadata |
| VCC_CoreLights_Scan.ps1 (0.2) | Full catalog scan of explicit lighting, CarConfig and comfort references |
| VCC_CoreLights_DynamicScan.ps1 (0.3) | Follow-up search for raw/dynamic patterns, JC references, software-product references and model-profile summaries |

Default guest: VOLVO-LAB. Default guest SQL instance: .\SQLEXPRESS. Supply the guest credentials privately through the prompt. Run from an authorized Windows Hyper-V host with the guest running, not from a vehicle diagnostic session. For example, from the repository root:

    .\tools\vida\VCC_CoreLights_DynamicScan.ps1 -VMName VOLVO-LAB -OutFile "$env:USERPROFILE\Desktop\VCC_scan_private.json"

The scanners require the DiagSwdlRepository database to report READ_ONLY. They issue SELECT queries and inspect compressed XML in memory, with bounded search/decompression and inert XML parsing. The third scan also looks up model profiles in BaseData. They do not execute OEM script instructions, export original XML documents, program a module or communicate with a vehicle. Output is a local JSON metadata report (including script titles and IDs); treat it as private and review it before sharing. Only aggregate counts and summarized research findings are distributed here.

These versions ran in the reference research environment; portability to another setup has not been tested. Limits, database version, language selection, dynamically generated commands and model-profile completeness affect coverage. A zero match is not proof that a feature cannot exist.
