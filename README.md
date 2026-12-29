# VCC — Volvo Car Companion

*It all started with a pair of parking lights. Things escalated quickly.*

VCC is an independent, community-oriented research project for Volvo vehicle diagnostics and configuration, initially focused on the P1 platform. It began with a simple goal: have the parking lights switch off automatically when the car is turned off.

## Goals and current status

Reference vehicle: Volvo V50 D3, MY2012, MongoosePro JLR J2534. This is a research baseline, not a finished diagnostic or programming application.

| Research area | Status |
| --- | --- |
| CarConfig layout and checksum | Verified against two matching reads on our reference vehicle |
| Automatic driving lights | Six native configuration values documented; mode 6 is an untested candidate |
| Twilight sensor and day/night decision | Observed on the reference vehicle |
| Approach and Home Safe lighting | Separate timer fields identified |
| Automatic conditional welcome lights | Unlock and wake behavior observed; native trigger not established |
| Remote window closure | Already autonomous after a long press; stock timer configuration identified |
| Permanent configuration changes | No validated write/recovery workflow; not implemented |

The preferred route is native factory functionality: daylight parking lamps (rear lamps acceptable), dipped beams at night, lights off after ignition-off, no welcome lighting in daylight and welcome lighting at night, with the original switch left in its normal dipped-beam position. Dedicated DRLs are a secondary possibility if supported by the actual hardware. An external controller is a fallback research concept only. For window closure, retain existing protective functions.

## Findings

- [29 December 2026 — P1 lighting and comfort research](research/2026-12-29-p1-lighting-and-comfort.md)
- [Anonymized twilight diagnostic measurements](research/2026-12-29-twilight-results.csv)
- [Offline catalog scan results](research/2026-12-29-catalog-scan-results.csv)

## Offline tools

Python 3, standard library only:

    python tools/check_carconfig.py path/to/your-own-carconfig.json
    python -m unittest discover -s tests -v

The inspector accepts a JSON object containing a hexadecimal `hex` field, or a local 142-byte binary input. It validates the observed header/checksum format and displays selected fields. It cannot connect to a vehicle or write configuration data. Synthetic tests contain no vehicle data.

The [VIDA metadata scanners](tools/vida/README.md) are original PowerShell research utilities for an existing, authorized local read-only database in a Hyper-V VM. They never execute vendor scripts or contact a vehicle. No VIDA installation, driver, raw data, or vendor software comes with VCC.

## Contributions and attribution

Record vehicle model, year, diagnostic variant, tooling, observed behavior, and whether a result was physically verified or inferred. Anonymized failed experiments are welcome too.

Other independent work consulted: [AyemKaan/volvo-passthru-cem](https://github.com/AyemKaan/volvo-passthru-cem). VCC does not bundle its source code; see the research notes for the scope of comparison.

Do not upload VINs, credentials, security data, private configuration backups, proprietary firmware, vendor scripts or databases. Review diagnostic logs before sharing, even when a repository is private.

## License

VCC's original code and documentation are released under the [MIT License](LICENSE).

This is an experimental research project, not a finished diagnostic or programming application. VCC is not affiliated with or endorsed by Volvo Cars. Third-party materials are not covered by this license.

Contributions, suggestions and independent verification are welcome!
