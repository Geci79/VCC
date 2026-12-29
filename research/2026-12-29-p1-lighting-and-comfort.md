# P1 lighting and comfort configuration research — 29 December 2026

## Scope and evidence status

Reference vehicle: V50 D3 (D5204T5), MY2012; MongoosePro JLR J2534. The work combined offline queries against a local VIDA 2014D database and stationary, read-only on-car diagnostic experiments. No vehicle configuration was modified during this session. Vehicle identifiers, original raw configuration, database payloads and private logs are deliberately excluded.

**Legend:** DOCUMENTED = extracted from reference metadata; OBSERVED = measured on this vehicle; CANDIDATE = further evidence required.

## 1. CarConfig

The original 142-byte configuration, read twice on 25 December, was verified against its saved SHA-256 and the previously decoded 142-row table. Checksums matched: stored 0x2A, calculated 0x2A. For this observed format, the header byte is 0x8C; byte 1 is the low eight bits of the sum of bytes 2–141. A CarConfig read is not a full recoverable CEM flash/EEPROM backup.

Selected fields in diagnostic variant 3420, part identifier 31376491 AA (PJB-A logical variant):

| Field | Zero-based byte | VIDA block ID | Observed value |
|---|---:|---:|---|
| JC — automatic dipped headlights | 35 | 6788801 | 0x02 Standard |
| JT — fog lamps in spoiler | 37 | 6788864 | 0x02 Yes |
| JD — fog lamp function | 82 | 6789560 | 0x02 Without restrictions |
| JE — dimmed dipped headlights | 91 | 6789390 | 0x01 No |
| LK — lights in outer mirrors | 15 | 6789082 | 0x02 Yes |
| JB — headlight type | 76 | 6789401 | 0x02 Halogen lamp with adjuster |

### JC mode enumeration — DOCUMENTED

The same six modes are present in PJB-A variants 3097 / 31327338 AB (block 6168186) and 3420 / 31376491 AA (block 6788801).

| Raw value | OEM short identifier | Meaning, summarized |
|---|---|---|
| 0x01 | ZERO/DIP | Dipped beam except parking position |
| 0x02 | STDLIGHT | Standard lighting |
| 0x03 | ALL/DIP | Dipped beam in every position |
| 0x04 | DRL 0P | Dedicated DRL in positions 0 and P |
| 0x05 | DRL A | Dedicated DRL in AUTO position |
| 0x06 | DRL DA | Dedicated DRL or dipped beam in every position |

0xFF and an empty comparator appear as error/undefined, not usable modes. The configuration is currently 0x02. 0x06 is a research candidate only: the twilight-dependent behavior with the selector in position 2, physical lamp/relay requirements, regional restrictions, and write method are not established. Do not treat this table as a coding procedure.

An offline in-memory what-if comparison of the observed 0x02 value with the candidate 0x06 resulted in two differing byte positions, including the checksum. The other 140 bytes remained unchanged. This was an arithmetic check only: no modified configuration file was produced or sent to the vehicle, and the behavior of 0x06 remains unknown.

## 2. OEM software product — DOCUMENTED

Local VIDA repository cross-join: product 31330690, “Low-beam 4 application”, category AddAccessoryNoHW, has model-level profiles for S40 (04-), V50, C70 (06-) and C30. In the actual VIDA 2014D user interface it appeared under the V50 MY2012 profile as “Appl. anabbaglianti 4”. Order status remained initialized; no product was purchased, downloaded or programmed.

The product also appears in external parts catalogs under front parking lamps (see https://openvida.net/parts/70256591/). A dated owner discussion associates it with a factory DRL retrofit (https://www.motor-talk.de/forum/tagfahrlicht-t5728875.html?page=1); this is anecdotal, not a confirmed application result. The exact mapping between this product and JC mode 0x06 is **not** known. The catalog category AddAccessoryNoHW is not proof that a physical DRL retrofit is unnecessary. The local product row has the same numeric Name and Id, with no unique downloaded payload identified. Dedicated DRL units and standard fog lamps must not be assumed interchangeable just because of a shared circuit/relay.

Other DRL products checked were for other model families, not equivalent P1 software. The local script catalog yielded headlamp activation and twilight-status diagnostics but no identified DRL configuration-installation script.

## 3. Twilight and welcome-light research — OBSERVED

PJB-B variant 3177 / 31327872 AA: diagnostic twilight input 0x2F60, 10-bit signal scaled to 0–5 V. PJB-A variant 3420: day/night information 0x8A14. Big-endian interpretation is supported by the physical cover/uncover experiment on 26 December.

- Uncovered in daylight: approximately 1.97 V; day/night raw 0x01.
- Covered with a dark cloth: approximately 4.775–4.780 V; raw 0x00.
- Uncovered again: voltage returned immediately; the day/night decision returned to 0x01 approximately 20 seconds later.
- The second 90-second acquisition had 90 valid replies (45 sensor and 45 state readings).

The 29 December night tests are summarized in the adjacent CSV. Successful reads after unlocking with the ignition off, and with Approach Lights active while locked, are important observations. No diagnostic reply while locked and ignition off is **not** evidence that the CEM lacks an internal light state. Residual wakefulness from earlier use, active polling, and actual standby duration were not controlled fully. The second unlock test followed a short pause, not a verified deep-sleep interval. These tests demonstrate diagnostic accessibility in the tested conditions, not that the OEM firmware supports automatic Welcome Lights.

Approach Light and Home Safe Light are separate duration fields in PJB-B (block IDs 6327790 and 6328859). The existing comfort-block read on 27 December indicated 30 seconds for each. The native trigger for welcome lighting on normal unlock remains unverified.

## 4. Remote global window closing — OBSERVED and DOCUMENTED

PJB-B variant 3177:
- Block 6327761 / 0x6A, Power Window Remote Timers.
- Child 6327804: Global_Close_Request_Time, first byte, scaling x × 0.1.
- Child 6328220: Global_Open_Request_Time, second byte, scaling x × 0.1.

Two matching reads on 26 December returned the observed scaled values 2.0 for close request and 3.0 for open request; units were not explicitly supplied in the database. The separate switch timer block was also read, but is not the remote request.

Physical checks on 29 December: approximately one second of lock-button pressure did not initiate closure; continuous pressure of roughly two to three seconds did. After closure began, the windows continued to close when the button was released. The closing operation is therefore already autonomous after initiation on this car. The precise timer-to-observed-latency relationship and any supported adjustment range remain unverified. Automatic short-press closure is not implemented. Preserve the original window safety functions.

### Factory window configuration evidence — DOCUMENTED

The P1 catalog script 0900c8af847430ea concerns programming global remote window opening/closing. Its static structure declares a primary remote timer block and an alternate switch-timer block as a fallback on certain communication failures; they are not two mandatory sequential writes. The script re-reads the applicable block. This is evidence of a native preset workflow, not confirmation of a new supported timer value or a complete safe programming procedure.

Four OEM presets in the two matching reference variants (3099 and 3177) cover opening enabled/disabled and closing enabled/disabled in combination. Our observed remote timer record matches the **both enabled** preset. No short-press automatic-close preset was found. A physical long-press trigger already starts autonomous closure; reducing its request delay is only a hypothesis. Original anti-trap and other safety protections must be preserved. No window setting was changed.

## 5. Native configuration scan — DOCUMENTED

Three original static catalog scans were performed against the read-only local DiagSwdlRepository. All completed without reported errors, skips or truncation. Results are summarized in the adjacent [aggregate CSV](2026-12-29-catalog-scan-results.csv).

- P1 model-linked scan: 1,227 scripts, 117 explicit service-17 declaration matches, one relevant match.
- Full catalog explicit scan: 5,272 scripts, 567 declared block-write identifiers, 57 CarConfig read references, zero explicit CarConfig writes in scope, zero comfort-block references in scope, 14 lighting-title write references.
- Dynamic follow-up: 5,272 scripts, five raw CarConfig write-pattern hits, zero explicit CarConfig writes, six JC references, zero exact product-number references, and ten unique relevant scripts. None of the ten had a mapped P1 profile in this scan. The five raw-pattern hits were linked to the older S40/V40 (2000–2004), not the P1 S40/V50 generation. Two were reviewed separately and showed older, dynamically formed programming commands, not a demonstrated P1 writer.

PJB-B variant 3177 (31327872 AA) and PJB-A variant 3420 (31376491 AA) list the generic D2 read/write block services in the diagnostic metadata. They share the definitions examined. A generic service declaration does not establish that the specific P1 CarConfig block accepts a write, nor that distinct platform variants are interchangeable. Catalog scan matches are static evidence, not executions. The absence of a match cannot rule out dynamically generated logic or a separate authorized software-product workflow.

**Current conclusion:** the native window preset workflow is documented; a P1 lighting configuration writer is not. The 31330690 product remains a promising but unresolved factory route. No programming, security access or permanent changes were attempted in these offline scans.

## 6. Comparison with AyemKaan/volvo-passthru-cem

Static review of the supplied GPL-3.0 repository snapshot found matching selected CarConfig offsets and an independently matching checksum. The generic UI simplifies JC into three states rather than the six documented raw values; some UI descriptions can misrepresent higher variants. Welcome Lights and Global Windows UI entries do not have confirmed P1 byte mappings in that snapshot. The public source excludes the live RAM-SBL write engine and the README describes the P1 Sector-0 write path as experimental/unverified. This comparison is based on the supplied 28 December snapshot, not a claim about later releases.

## 7. Next decision gates

1. Investigate the authorized native configuration or software-product workflow; do not infer a write service from a read identifier or an offset.
2. Establish precise vehicle/variant applicability, a verified backup and recovery path, stable supply, and a documented factory-safe fallback before any permanent changes.
3. Distinguish separate projects: automatic driving lights, conditional welcome lighting and global remote closure.
4. If the OEM option is not possible, only then evaluate a separate external-module architecture. No external controller has been installed.
5. Freeze a clean read-only research baseline, verify the existing tool code and licenses, and review all proposed public files for private information and proprietary assets.

This report is prepared for review and possible future public collaboration. No public release or vehicle programming is claimed.
