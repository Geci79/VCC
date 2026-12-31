# 31 December 2026 — P1 diagnostics and CarConfig research update

Reference vehicle: Volvo V50 D3 MY2012, P1 platform. Interface: MongoosePro JLR J2534.

## Verified observations

- Five VCC read-only CarConfig acquisitions over three independent J2534 sessions across two days returned identical records.
- An independent analysis of diagnostic logs from four dates (24, 25, 30 and 31 December) reconstructed 24 identical records of 142 bytes. The two sets corroborate one another; a full cross-set byte comparison is not claimed here.
- The observed record format has header 0x8C, valid checksum 0x2A, and JC (zero-based byte 35) set to 0x02, STDLIGHT.
- Native automatic-light mode 0x06 (DRL DA) remains the candidate for a future supported configuration change. Offline validation succeeded, but the operation and actual lighting behavior have not been verified on the vehicle.
- VCC's local offline decoder (0.3.1) matched 119 named configuration fields, with 21 undescribed positions and two structural bytes.
- Normal-mode PJB diagnostics succeeded at address 0x4F over 125 kbit/s MS-CAN, diagnostic variant 3420.
- A separate read-only test with Volvo PassThru CEM v2.30.02 opened the J2534 interface but did not obtain ECU identification responses in that session. The underlying cause is not yet established.

## Configuration research

Research on authorized local diagnostic metadata confirms the existence of generic read/write block services for the relevant ECU variant. A scan of 5,272 distinct diagnostic scripts found no explicit static FC write matching the search patterns. This does not rule out a supported dynamic-identifier or separate configuration workflow. No validated write or recovery workflow has been established; none is implemented in VCC.

The immediate objective is to identify the supported native lighting configuration procedure and then verify the candidate DRL mode. Factory lighting and protective functions must remain intact. The preferred long-term outcome remains automatic day/night lighting and ignition-off behavior.

## Instrument cluster: separate research track

The factory instrument-cluster quick test activated gauges and lamps through VIDA. It is a temporary diagnostic actuation, not a validated persistent needle-sweep feature at ignition-on. VCC has not reproduced the test independently. This research track is paused while lighting functionality takes priority.

## Collaboration

Thanks to Kaan Yıldırım and the [Volvo PassThru CEM project](https://github.com/AyemKaan/volvo-passthru-cem) for constructive technical exchanges. The v2.30.02 release credits VCC for four read-only safety-review findings.

## Scope and reproducibility

No persistent ECU write or change to vehicle lighting settings was performed in these trials. Observations are distinguished from hypotheses. This note contains no raw vehicle dumps, VINs, credentials, proprietary diagnostic scripts, firmware, or private logs. VCC remains independent research, unaffiliated with Volvo Cars.

*It all started with a pair of parking lights. Things escalated quickly.*
