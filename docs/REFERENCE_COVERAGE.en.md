# Reference coverage: Sigoura

[Ελληνικά](REFERENCE_COVERAGE.md) | **English**

This document lists the organizations, hostnames and sender domains in the app's reference data. It is derived directly from the data files bundled with the app and adds no information that is not in them.

## Summary

| Dataset | Version | Contents |
| --- | --- | --- |
| Organization registry | 1.3.0 (schema 1.2.0, 2026-12-07) | 89 organizations in 17 categories, 238 exact hostnames |
| Sender domains | 1.1.0 (2026-12-07) | 14 documented email domains |

## What coverage means

- **Destination recognition.** The hostname is the name of the website in a link, for example `www.example.com` in `https://www.example.com/login`. It does not include the scheme, any user information before an `@`, the port or the path. When a link's hostname exactly matches one of the hostnames listed below, the app recognizes it as an official hostname of the organization. The link's path does not affect recognition, and other subdomains of the same name are not recognized.
- **Impersonation detection.** The app compares other hostnames with the registry hostnames and the organizations' names to find hostnames that misleadingly resemble official ones. Of the 238 hostnames, 157 are used in all similarity checks, 76 (marked ¹) are compared only as complete hostnames, and 5 (marked ²) are recognized but not used as comparison targets.
- **Documented sender domains.** These are email domains that the organization itself publishes on its own pages. They are used when checking a sender address. They do not prove that a particular message was really sent by the organization or that the sender is authorized.

> [!IMPORTANT]
> Recognizing a hostname or domain **does not mean that a message is safe or genuine**, or that the sender is authorized by the organization. A hostname that is not listed is not by itself proof of fraud. Sigoura is not affiliated with or endorsed by these organizations.

## Limits of the coverage

- Coverage is limited: it includes only the organizations and hostnames listed here.
- The data is versioned and is updated only with a new release of the app. Organizations may change their hostnames after the last verification.
- Last verification: organization registry 2026-11-29 to 2026-12-07, sender domains 2026-12-02 to 2026-12-07.
- The sources for every entry are recorded in the data files themselves.

## Organizations by category

Hostnames without a mark are used in all similarity checks. ¹ Compared only as a complete hostname. ² Recognized, but not used as a comparison target.

### Banking (12)

| Organization | Exact hostnames |
| --- | --- |
| Alpha Bank | `alpha.gr`, `secure.alpha.gr`, `www.alpha.gr` |
| Cooperative Bank of Chania | `chaniabank.gr`, `www.chaniabank.gr`, `ebanking.chaniabank.gr` |
| CrediaBank | `crediabank.com`, `www.crediabank.com`, `ebanking.crediabank.com` |
| Eurobank | `ebanking.eurobank.gr`, `eurobank.gr`, `www.eurobank.gr` |
| National Bank of Greece | `ebanking.nbg.gr`, `nbg.gr`, `www.nbg.gr` |
| Piraeus Bank | `ebanking.piraeusbank.gr`, `piraeusbank.gr`, `www.ebanking.piraeusbank.gr`, `www.piraeusbank.gr` |
| Revolut | `app.revolut.com`, `help.revolut.com`, `revolut.com`, `www.revolut.com` |
| Optima bank | `www.optimabank.gr`, `ebanking.optimabank.gr` |
| TBI Bank | `tbibank.gr`, `pay.tbibank.gr`, `tbibank.bg`², `tbibank.com`² |
| Cooperative Bank of Thessaly | `www.bankofthessaly.gr`, `www.e-thesbank.gr` |
| Cooperative Bank of Karditsa | `www.bankofkarditsa.com.gr`, `web.bankofkarditsa.gr`¹, `www.bankofkarditsa.gr`² |
| Epirus Bank | `www.epirusbank.com`², `ebanking.epirusbank.com`, `www.boe.com.gr`¹ |

### Courier and postal services (12)

| Organization | Exact hostnames |
| --- | --- |
| ACS Courier | `acscourier.gr`, `acscourier.net`, `www.acscourier.gr`, `www.acscourier.net` |
| BOX NOW | `boxnow.gr`, `returns.boxnow.gr`, `steiledema.boxnow.gr`, `track.boxnow.gr`, `www.boxnow.gr` |
| DHL | `del.dhl.com`, `delivery.dhl.com`, `dhl.com`, `mydhl.express.dhl`, `www.dhl.com` |
| Hellenic Post (ELTA) | `elta.gr`, `itemsearch.elta.gr`, `www.elta.gr` |
| ELTA Courier | `www.elta-courier.gr` |
| FedEx | `fedex.com`, `www.fedex.com` |
| Geniki Taxydromiki | `taxydromiki.com`, `www.taxydromiki.com` |
| SPEEDEX Courier | `www.speedex.gr` |
| UPS | `ups.com`, `www.ups.com` |
| Taxydema | `www.taxydema.gr` |
| Courier Center | `www.courier.gr`² |
| DPD Greece | `www.dpd.gr`¹, `services.dpd.gr`¹ |

### Utilities (9)

| Organization | Exact hostnames |
| --- | --- |
| Hellenic Electricity Distribution Network Operator (HEDNO) | `deddie.gr`, `www.deddie.gr` |
| Public Power Corporation (PPC) | `dei.gr`, `ebill.dei.gr`, `mydei.dei.gr`, `www.dei.gr` |
| Enerwave | `elpedison.gr`, `enerwave.gr`, `my.enerwave.gr`, `www.elpedison.gr`, `www.enerwave.gr` |
| Thessaloniki Water Supply and Sewerage Company (EYATH) | `eyath.gr`, `portal.eyath.gr`, `www.eyath.gr` |
| Athens Water Supply and Sewerage Company (EYDAP) | `www.eydap.gr` |
| HERON | `heron.gr`, `my.heron.gr`, `mypayment.heron.gr`, `www.heron.gr` |
| nrg | `mynrg.gr`, `nrg.gr`, `www.mynrg.gr`, `www.nrg.gr` |
| Protergia | `account.protergia.gr`, `protergia.gr`, `www.protergia.gr` |
| Fysiko Aerio Hellenic Energy Company | `www.fysikoaerioellados.gr`, `fysikoaerioellados.gr` |

### Government (8)

| Organization | Exact hostnames |
| --- | --- |
| Independent Authority for Public Revenue (AADE) | `aade.gr`, `myaade.gov.gr`, `www.aade.gr`, `www1.aade.gr`, `1521.aade.gr`¹, `webchannel.1521.aade.gr`¹ |
| Public Employment Service (DYPA) | `dypa.gov.gr`, `www.dypa.gov.gr` |
| Electronic National Social Security Fund (e-EFKA) | `e-efka.gov.gr`, `www.e-efka.gov.gr`, `www.efka.gov.gr`¹, `apps.e-efka.gov.gr`¹, `services.e-efka.gov.gr`¹ |
| Single Digital Gateway (gov.gr) | `docs.gov.gr`, `my.gov.gr`, `wallet.gov.gr`, `www.gov.gr` |
| Hellenic Police | `astynomia.gr`, `www.astynomia.gr` |
| Ministry of Digital Governance | `mindigital.gr`, `www.mindigital.gr`, `www.gsis.gr`¹, `www1.gsis.gr`¹, `login.gsis.gr`¹, `mykeplive.gov.gr`¹ |
| Ministry of Labour and Social Security (1555) | `1555.gov.gr`¹, `ypergasias.gov.gr`¹ |
| Organization for Welfare Benefits and Social Solidarity (OPEKA) | `opeka.gov.gr`¹ |

### Tolls (8)

| Organization | Exact hostnames |
| --- | --- |
| Nea Attiki Odos | `epass.naodos.gr`, `naodos.gr`, `www.naodos.gr` |
| Nea Odos | `fastpass.gr`, `neaodos.gr`, `www.fastpass.gr`, `www.neaodos.gr` |
| Olympia Odos | `www.olympiaodos.gr` |
| Aegean Motorway | `www.aegeanmotorway.gr`, `www.myeway.gr`¹ |
| Kentriki Odos | `www.kentrikiodos.gr`, `www.myodos.gr`¹, `www.kentrikipass.gr`¹ |
| Gefyra (Rio-Antirrio Bridge) | `www.gefyra.gr`¹ |
| Moreas Motorway | `www.moreas.com.gr`¹ |
| Nea Egnatia Odos | `www.neodos.gr`¹, `neodos.gr`¹, `myegnatiapass.gr`¹ |

### Travel (8)

| Organization | Exact hostnames |
| --- | --- |
| Athens International Airport | `www.aia.gr`¹ |
| AEGEAN | `en.aegeanair.com`, `el.aegeanair.com` |
| SKY express | `www.skyexpress.gr`, `flights.skyexpress.gr` |
| Blue Star Ferries | `www.bluestarferries.com` |
| Minoan Lines | `www.minoan.gr`¹ |
| Seajets | `www.seajets.com`¹ |
| Ferryhopper | `www.ferryhopper.com`¹ |
| Booking.com | `www.booking.com`¹, `account.booking.com`¹, `secure.booking.com`¹ |

### Retail (5)

| Organization | Exact hostnames |
| --- | --- |
| My market | `www.mymarket.gr`¹, `mymarket.gr`¹ |
| Sklavenitis | `www.sklavenitis.gr` |
| AB Vassilopoulos | `www.ab.gr`¹ |
| Plaisio | `www.plaisio.gr`¹ |
| Amazon | `www.amazon.de`¹, `www.amazon.it`¹, `www.amazon.fr`¹, `www.amazon.es`¹, `www.amazon.co.uk`¹, `www.amazon.com`¹ |

### Transport (4)

| Organization | Exact hostnames |
| --- | --- |
| Athens Urban Transport Organisation (OASA) | `athenacard.gr`, `www.athenacard.gr`, `www.oasa.gr` |
| Thessaloniki Urban Transport Organization (OASTH) | `www.oasth.gr` |
| Athens Urban Rail Transport (STASY) | `stasy.gr`, `www.stasy.gr` |
| Hellenic Train | `www.hellenictrain.gr`, `newtickets.hellenictrain.gr` |

### Food delivery (3)

| Organization | Exact hostnames |
| --- | --- |
| efood | `www.e-food.gr`¹ |
| Wolt | `wolt.com`¹ |
| BOX (OTE Group) | `www.box.gr`¹, `box.gr`¹ |

### Marketplaces (3)

| Organization | Exact hostnames |
| --- | --- |
| Skroutz | `help.skroutz.gr`, `skroutz.gr`, `www.skroutz.gr` |
| Vendora | `support.vendora.gr`, `vendora.gr`, `www.vendora.gr` |
| XE.gr | `www.xe.gr`¹ |

### Payments (3)

| Organization | Exact hostnames |
| --- | --- |
| DIAS Interbanking Systems | `dias.com.gr`, `www.dias.com.gr` |
| PayPal | `paypal.com`, `www.paypal.com` |
| Viva.com | `viva.com`, `www.viva.com` |

### Social media and messaging (3)

| Organization | Exact hostnames |
| --- | --- |
| WhatsApp | `www.whatsapp.com`, `web.whatsapp.com` |
| Viber | `www.viber.com`¹, `account.viber.com`¹ |
| Telegram | `telegram.org`¹, `web.telegram.org`¹ |

### Technology accounts (3)

| Organization | Exact hostnames |
| --- | --- |
| Microsoft | `account.microsoft.com`, `www.microsoft.com`, `outlook.live.com`¹, `signup.live.com`¹, `login.live.com`¹ |
| Apple | `account.apple.com`¹, `iforgot.apple.com`¹, `www.apple.com`¹, `support.apple.com`¹, `www.icloud.com`¹ |
| Google | `accounts.google.com`¹, `myaccount.google.com`¹, `mail.google.com`¹ |

### Telecommunications (3)

| Organization | Exact hostnames |
| --- | --- |
| Nova | `nova.gr`, `www.nova.gr`¹, `ecare.nova.gr`¹, `novatv.gr`¹, `www.f2g.gr`¹, `www.myq.gr`¹ |
| Telekom Greece (OTE) | `cosmote.gr`, `my.cosmote.gr`, `my.telekom.gr`, `telekom.gr`, `www.cosmote.gr`, `www.telekom.gr`, `www.magentatv.gr`¹, `streaming.magentatv.gr`¹, `www.whatsup.gr`¹, `whatsup.gr`¹, `www.frogmobile.gr`¹ |
| Vodafone Greece | `vodafone.gr`, `www.vodafone.gr`, `www.vodafonecu.gr`¹ |

### Health (2)

| Organization | Exact hostnames |
| --- | --- |
| National Organization for Healthcare Services Provision (EOPYY) | `eopyy.gov.gr`, `www.eopyy.gov.gr` |
| e-Government Center for Social Security (IDIKA) | `www.idika.gr`¹, `ehealth.gov.gr`¹, `www.ehealthrecord.gov.gr`¹, `myhealth.gov.gr`¹ |

### Streaming (2)

| Organization | Exact hostnames |
| --- | --- |
| Netflix | `www.netflix.com`, `netflix.com` |
| Spotify | `www.spotify.com`, `accounts.spotify.com` |

### Financial supervisory authority (1)

| Organization | Exact hostnames |
| --- | --- |
| Bank of Greece | `www.bankofgreece.gr` |

## Documented sender domains

The 14 domains come from sender data 1.1.0. Each domain belongs to an organization in the registry.

| Organization | Domain | Evidence | Verified |
| --- | --- | --- | --- |
| AEGEAN | `aegeanair.com` | published contact address of the organization | 2026-12-07 |
| Aegean Motorway | `aegeanmotorway.gr` | published contact address of the organization | 2026-12-07 |
| Athens International Airport | `aia.gr` | published contact address of the organization | 2026-12-07 |
| Bank of Greece | `bankofgreece.gr` | published contact address of the organization | 2026-12-02 |
| Cooperative Bank of Thessaly | `bankofthessaly.gr` | published contact address of the organization | 2026-12-07 |
| Electronic National Social Security Fund (e-EFKA) | `efka.gov.gr` | published contact address of the organization | 2026-12-02 |
| efood | `e-food.gr` | published contact address of the organization | 2026-12-07 |
| Eurobank | `eurobank.gr` | published contact address of the organization | 2026-12-02 |
| Fysiko Aerio Hellenic Energy Company | `fysikoaerioellados.gr` | published contact address of the organization | 2026-12-07 |
| e-Government Center for Social Security (IDIKA) | `idika.gr` | published contact address of the organization | 2026-12-07 |
| National Bank of Greece | `nbg.gr` | stated by the organization as a sending domain | 2026-12-02 |
| Piraeus Bank | `piraeusbank.gr` | published contact address of the organization | 2026-12-02 |
| Wolt | `wolt.com` | published contact address of the organization | 2026-12-07 |
| XE.gr | `xe.gr` | published contact address of the organization | 2026-12-07 |

## Data files and licence

- Organization registry: [`app/assets/engine/gr_trusted_domains.v1.json`](../app/assets/engine/gr_trusted_domains.v1.json), with the version and integrity manifest [`packages/sigoura_engine/data/DATASETS_MANIFEST.json`](../packages/sigoura_engine/data/DATASETS_MANIFEST.json).
- Sender domains: [`app/assets/sender/gr_sender_domains.v1.json`](../app/assets/sender/gr_sender_domains.v1.json), with the manifest [`app/assets/sender/SENDER_DATASETS_MANIFEST.json`](../app/assets/sender/SENDER_DATASETS_MANIFEST.json).
- The project's compilation of the reference data (organizations and senders), and the content of this document derived from it: © 2026 Michael Ntamoulakis, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) for the project's compilation, with no rights in third-party names, marks or sources. The Apache License 2.0 does not apply to this data. See [NOTICE](../NOTICE).

---

[Back to the README](../README.en.md)
