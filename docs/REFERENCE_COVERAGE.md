# Κάλυψη δεδομένων αναφοράς: Σίγουρα;

**Ελληνικά** | [English](REFERENCE_COVERAGE.en.md)

Αυτό το έγγραφο απαριθμεί τους φορείς, τα ονόματα host και τα domains αποστολέα που περιέχουν τα δεδομένα αναφοράς της εφαρμογής. Προκύπτει απευθείας από τα αρχεία δεδομένων που ενσωματώνονται στην εφαρμογή και δεν προσθέτει πληροφορίες που δεν υπάρχουν σε αυτά.

## Σύνοψη

| Σύνολο δεδομένων | Έκδοση | Περιεχόμενο |
| --- | --- | --- |
| Μητρώο φορέων | 1.3.0 (σχήμα 1.2.0, 2026-12-07) | 89 φορείς σε 17 κατηγορίες, 238 ακριβή ονόματα host |
| Domains αποστολέα | 1.1.0 (2026-12-07) | 14 τεκμηριωμένα domains email |

## Τι σημαίνει η κάλυψη

- **Αναγνώριση προορισμού.** Το όνομα host είναι το όνομα του ιστότοπου σε έναν σύνδεσμο, για παράδειγμα το `www.example.com` στο `https://www.example.com/login`. Δεν περιλαμβάνει το πρωτόκολλο, τυχόν στοιχεία χρήστη πριν από το `@`, τη θύρα ή τη διαδρομή. Όταν το όνομα host ενός συνδέσμου ταυτίζεται ακριβώς με ένα από τα ονόματα που αναφέρονται παρακάτω, η εφαρμογή το αναγνωρίζει ως επίσημο όνομα host του φορέα. Η διαδρομή του συνδέσμου δεν επηρεάζει την αναγνώριση, και άλλοι υποτομείς με το ίδιο όνομα δεν αναγνωρίζονται.
- **Ανίχνευση απομίμησης.** Η εφαρμογή συγκρίνει τα υπόλοιπα ονόματα host με αυτά του μητρώου και με τα ονόματα των φορέων, για να εντοπίσει ονόματα host που μοιάζουν παραπλανητικά με επίσημα. Από τα 238 ονόματα host, τα 157 χρησιμοποιούνται σε όλους τους ελέγχους ομοιότητας, τα 76 (σημείωση ¹) συγκρίνονται μόνο ως πλήρη ονόματα host και τα 5 (σημείωση ²) αναγνωρίζονται χωρίς να χρησιμοποιούνται ως στόχοι σύγκρισης.
- **Τεκμηριωμένα domains αποστολέα.** Πρόκειται για domains email που ο ίδιος ο φορέας δημοσιεύει στις σελίδες του. Χρησιμοποιούνται στον έλεγχο της διεύθυνσης αποστολέα. Δεν αποδεικνύουν ότι ένα συγκεκριμένο μήνυμα στάλθηκε πράγματι από τον φορέα ούτε ότι ο αποστολέας είναι εξουσιοδοτημένος.

> [!IMPORTANT]
> Η αναγνώριση ενός ονόματος host ή ενός domain **δεν σημαίνει ότι ένα μήνυμα είναι ασφαλές ή γνήσιο**, ούτε ότι ο αποστολέας είναι εξουσιοδοτημένος από τον φορέα. Ένα όνομα host που δεν περιλαμβάνεται στη λίστα δεν αποτελεί από μόνη της απόδειξη απάτης. Το Σίγουρα; δεν συνδέεται με τους φορείς ούτε έχει την έγκρισή τους.

## Όρια της κάλυψης

- Η κάλυψη είναι περιορισμένη: περιλαμβάνει μόνο τους φορείς και τα ονόματα host που αναφέρονται εδώ.
- Τα δεδομένα έχουν έκδοση και ενημερώνονται μόνο με νέα έκδοση της εφαρμογής. Οι φορείς μπορεί να αλλάξουν ονόματα host μετά την τελευταία επαλήθευση.
- Τελευταία επαλήθευση: μητρώο φορέων από 2026-11-29 έως 2026-12-07, domains αποστολέα από 2026-12-02 έως 2026-12-07.
- Οι πηγές κάθε καταχώρισης καταγράφονται στα ίδια τα αρχεία δεδομένων.

## Φορείς ανά κατηγορία

Τα ονόματα host χωρίς σημείωση χρησιμοποιούνται σε όλους τους ελέγχους ομοιότητας. ¹ Συγκρίνεται μόνο ως πλήρες όνομα host. ² Αναγνωρίζεται, αλλά δεν χρησιμοποιείται ως στόχος σύγκρισης.

### Τράπεζες (12)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| Alpha Bank | `alpha.gr`, `secure.alpha.gr`, `www.alpha.gr` |
| Συνεταιριστική Τράπεζα Χανίων | `chaniabank.gr`, `www.chaniabank.gr`, `ebanking.chaniabank.gr` |
| CrediaBank | `crediabank.com`, `www.crediabank.com`, `ebanking.crediabank.com` |
| Τράπεζα Eurobank | `ebanking.eurobank.gr`, `eurobank.gr`, `www.eurobank.gr` |
| Εθνική Τράπεζα της Ελλάδος | `ebanking.nbg.gr`, `nbg.gr`, `www.nbg.gr` |
| Τράπεζα Πειραιώς | `ebanking.piraeusbank.gr`, `piraeusbank.gr`, `www.ebanking.piraeusbank.gr`, `www.piraeusbank.gr` |
| Revolut | `app.revolut.com`, `help.revolut.com`, `revolut.com`, `www.revolut.com` |
| Optima bank | `www.optimabank.gr`, `ebanking.optimabank.gr` |
| TBI Bank | `tbibank.gr`, `pay.tbibank.gr`, `tbibank.bg`², `tbibank.com`² |
| Συνεταιριστική Τράπεζα Θεσσαλίας | `www.bankofthessaly.gr`, `www.e-thesbank.gr` |
| Συνεταιριστική Τράπεζα Καρδίτσας | `www.bankofkarditsa.com.gr`, `web.bankofkarditsa.gr`¹, `www.bankofkarditsa.gr`² |
| Τράπεζα Ηπείρου | `www.epirusbank.com`², `ebanking.epirusbank.com`, `www.boe.com.gr`¹ |

### Ταχυμεταφορές (12)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| ACS Ταχυδρομικές Υπηρεσίες | `acscourier.gr`, `acscourier.net`, `www.acscourier.gr`, `www.acscourier.net` |
| BOX NOW | `boxnow.gr`, `returns.boxnow.gr`, `steiledema.boxnow.gr`, `track.boxnow.gr`, `www.boxnow.gr` |
| DHL | `del.dhl.com`, `delivery.dhl.com`, `dhl.com`, `mydhl.express.dhl`, `www.dhl.com` |
| Ελληνικά Ταχυδρομεία (ΕΛΤΑ) | `elta.gr`, `itemsearch.elta.gr`, `www.elta.gr` |
| ΕΛΤΑ Courier | `www.elta-courier.gr` |
| FedEx | `fedex.com`, `www.fedex.com` |
| Γενική Ταχυδρομική | `taxydromiki.com`, `www.taxydromiki.com` |
| SPEEDEX Ταχυμεταφορές | `www.speedex.gr` |
| UPS | `ups.com`, `www.ups.com` |
| Ταχυδέμα | `www.taxydema.gr` |
| Courier Center | `www.courier.gr`² |
| DPD Greece | `www.dpd.gr`¹, `services.dpd.gr`¹ |

### Ενέργεια και ύδρευση (9)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| Διαχειριστής Ελληνικού Δικτύου Διανομής Ηλεκτρικής Ενέργειας (ΔΕΔΔΗΕ) | `deddie.gr`, `www.deddie.gr` |
| Δημόσια Επιχείρηση Ηλεκτρισμού (ΔΕΗ) | `dei.gr`, `ebill.dei.gr`, `mydei.dei.gr`, `www.dei.gr` |
| Enerwave | `elpedison.gr`, `enerwave.gr`, `my.enerwave.gr`, `www.elpedison.gr`, `www.enerwave.gr` |
| Εταιρεία Ύδρευσης και Αποχέτευσης Θεσσαλονίκης (ΕΥΑΘ) | `eyath.gr`, `portal.eyath.gr`, `www.eyath.gr` |
| Εταιρεία Ύδρευσης και Αποχέτευσης Πρωτευούσης (ΕΥΔΑΠ) | `www.eydap.gr` |
| ΗΡΩΝ | `heron.gr`, `my.heron.gr`, `mypayment.heron.gr`, `www.heron.gr` |
| nrg | `mynrg.gr`, `nrg.gr`, `www.mynrg.gr`, `www.nrg.gr` |
| Protergia | `account.protergia.gr`, `protergia.gr`, `www.protergia.gr` |
| Φυσικό Αέριο Ελληνική Εταιρεία Ενέργειας | `www.fysikoaerioellados.gr`, `fysikoaerioellados.gr` |

### Δημόσιος τομέας (8)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| Ανεξάρτητη Αρχή Δημοσίων Εσόδων (ΑΑΔΕ) | `aade.gr`, `myaade.gov.gr`, `www.aade.gr`, `www1.aade.gr`, `1521.aade.gr`¹, `webchannel.1521.aade.gr`¹ |
| Δημόσια Υπηρεσία Απασχόλησης (ΔΥΠΑ) | `dypa.gov.gr`, `www.dypa.gov.gr` |
| Ηλεκτρονικός Εθνικός Φορέας Κοινωνικής Ασφάλισης (e-ΕΦΚΑ) | `e-efka.gov.gr`, `www.e-efka.gov.gr`, `www.efka.gov.gr`¹, `apps.e-efka.gov.gr`¹, `services.e-efka.gov.gr`¹ |
| Ενιαία Ψηφιακή Πύλη (gov.gr) | `docs.gov.gr`, `my.gov.gr`, `wallet.gov.gr`, `www.gov.gr` |
| Ελληνική Αστυνομία | `astynomia.gr`, `www.astynomia.gr` |
| Υπουργείο Ψηφιακής Διακυβέρνησης | `mindigital.gr`, `www.mindigital.gr`, `www.gsis.gr`¹, `www1.gsis.gr`¹, `login.gsis.gr`¹, `mykeplive.gov.gr`¹ |
| Υπουργείο Εργασίας και Κοινωνικής Ασφάλισης (1555) | `1555.gov.gr`¹, `ypergasias.gov.gr`¹ |
| Οργανισμός Προνοιακών Επιδομάτων και Κοινωνικής Αλληλεγγύης (ΟΠΕΚΑ) | `opeka.gov.gr`¹ |

### Διόδια (8)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| Νέα Αττική Οδός | `epass.naodos.gr`, `naodos.gr`, `www.naodos.gr` |
| Νέα Οδός | `fastpass.gr`, `neaodos.gr`, `www.fastpass.gr`, `www.neaodos.gr` |
| Ολυμπία Οδός | `www.olympiaodos.gr` |
| Αυτοκινητόδρομος Αιγαίου | `www.aegeanmotorway.gr`, `www.myeway.gr`¹ |
| Κεντρική Οδός | `www.kentrikiodos.gr`, `www.myodos.gr`¹, `www.kentrikipass.gr`¹ |
| Γέφυρα Α.Ε. | `www.gefyra.gr`¹ |
| Μορέας Α.Ε. | `www.moreas.com.gr`¹ |
| Νέα Εγνατία Οδός | `www.neodos.gr`¹, `neodos.gr`¹, `myegnatiapass.gr`¹ |

### Ταξίδια (8)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| Διεθνής Αερολιμένας Αθηνών | `www.aia.gr`¹ |
| AEGEAN | `en.aegeanair.com`, `el.aegeanair.com` |
| SKY express | `www.skyexpress.gr`, `flights.skyexpress.gr` |
| Blue Star Ferries | `www.bluestarferries.com` |
| Μινωικές Γραμμές | `www.minoan.gr`¹ |
| Seajets | `www.seajets.com`¹ |
| Ferryhopper | `www.ferryhopper.com`¹ |
| Booking.com | `www.booking.com`¹, `account.booking.com`¹, `secure.booking.com`¹ |

### Λιανεμπόριο (5)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| My market | `www.mymarket.gr`¹, `mymarket.gr`¹ |
| Σκλαβενίτης | `www.sklavenitis.gr` |
| ΑΒ Βασιλόπουλος | `www.ab.gr`¹ |
| Πλαίσιο | `www.plaisio.gr`¹ |
| Amazon | `www.amazon.de`¹, `www.amazon.it`¹, `www.amazon.fr`¹, `www.amazon.es`¹, `www.amazon.co.uk`¹, `www.amazon.com`¹ |

### Μεταφορές (4)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| Οργανισμός Αστικών Συγκοινωνιών Αθηνών (ΟΑΣΑ) | `athenacard.gr`, `www.athenacard.gr`, `www.oasa.gr` |
| Οργανισμός Αστικών Συγκοινωνιών Θεσσαλονίκης (ΟΑΣΘ) | `www.oasth.gr` |
| Σταθερές Συγκοινωνίες (ΣΤΑΣΥ) | `stasy.gr`, `www.stasy.gr` |
| Hellenic Train | `www.hellenictrain.gr`, `newtickets.hellenictrain.gr` |

### Παράδοση φαγητού (3)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| efood | `www.e-food.gr`¹ |
| Wolt | `wolt.com`¹ |
| BOX | `www.box.gr`¹, `box.gr`¹ |

### Ηλεκτρονικές αγορές (3)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| Skroutz | `help.skroutz.gr`, `skroutz.gr`, `www.skroutz.gr` |
| Vendora | `support.vendora.gr`, `vendora.gr`, `www.vendora.gr` |
| Χρυσή Ευκαιρία (xe.gr) | `www.xe.gr`¹ |

### Πληρωμές (3)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| ΔΙΑΣ – Διατραπεζικά Συστήματα | `dias.com.gr`, `www.dias.com.gr` |
| PayPal | `paypal.com`, `www.paypal.com` |
| Viva.com | `viva.com`, `www.viva.com` |

### Κοινωνικά δίκτυα και μηνύματα (3)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| WhatsApp | `www.whatsapp.com`, `web.whatsapp.com` |
| Viber | `www.viber.com`¹, `account.viber.com`¹ |
| Telegram | `telegram.org`¹, `web.telegram.org`¹ |

### Λογαριασμοί τεχνολογίας (3)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| Microsoft | `account.microsoft.com`, `www.microsoft.com`, `outlook.live.com`¹, `signup.live.com`¹, `login.live.com`¹ |
| Apple | `account.apple.com`¹, `iforgot.apple.com`¹, `www.apple.com`¹, `support.apple.com`¹, `www.icloud.com`¹ |
| Google | `accounts.google.com`¹, `myaccount.google.com`¹, `mail.google.com`¹ |

### Τηλεπικοινωνίες (3)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| Nova | `nova.gr`, `www.nova.gr`¹, `ecare.nova.gr`¹, `novatv.gr`¹, `www.f2g.gr`¹, `www.myq.gr`¹ |
| Telekom Ελλάδας (ΟΤΕ) | `cosmote.gr`, `my.cosmote.gr`, `my.telekom.gr`, `telekom.gr`, `www.cosmote.gr`, `www.telekom.gr`, `www.magentatv.gr`¹, `streaming.magentatv.gr`¹, `www.whatsup.gr`¹, `whatsup.gr`¹, `www.frogmobile.gr`¹ |
| Vodafone Ελλάδας | `vodafone.gr`, `www.vodafone.gr`, `www.vodafonecu.gr`¹ |

### Υγεία (2)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| Εθνικός Οργανισμός Παροχής Υπηρεσιών Υγείας (ΕΟΠΥΥ) | `eopyy.gov.gr`, `www.eopyy.gov.gr` |
| Ηλεκτρονική Διακυβέρνηση Κοινωνικής Ασφάλισης (ΗΔΙΚΑ) | `www.idika.gr`¹, `ehealth.gov.gr`¹, `www.ehealthrecord.gov.gr`¹, `myhealth.gov.gr`¹ |

### Υπηρεσίες ροής (2)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| Netflix | `www.netflix.com`, `netflix.com` |
| Spotify | `www.spotify.com`, `accounts.spotify.com` |

### Εποπτική αρχή χρηματοπιστωτικού τομέα (1)

| Φορέας | Ακριβή ονόματα host |
| --- | --- |
| Τράπεζα της Ελλάδος | `www.bankofgreece.gr` |

## Τεκμηριωμένα domains αποστολέα

Τα 14 domains προέρχονται από τα δεδομένα αποστολέα 1.1.0. Κάθε domain ανήκει σε φορέα του μητρώου.

| Φορέας | Domain | Τεκμηρίωση | Επαλήθευση |
| --- | --- | --- | --- |
| AEGEAN | `aegeanair.com` | δημοσιευμένη διεύθυνση επικοινωνίας του φορέα | 2026-12-07 |
| Αυτοκινητόδρομος Αιγαίου | `aegeanmotorway.gr` | δημοσιευμένη διεύθυνση επικοινωνίας του φορέα | 2026-12-07 |
| Διεθνής Αερολιμένας Αθηνών | `aia.gr` | δημοσιευμένη διεύθυνση επικοινωνίας του φορέα | 2026-12-07 |
| Τράπεζα της Ελλάδος | `bankofgreece.gr` | δημοσιευμένη διεύθυνση επικοινωνίας του φορέα | 2026-12-02 |
| Συνεταιριστική Τράπεζα Θεσσαλίας | `bankofthessaly.gr` | δημοσιευμένη διεύθυνση επικοινωνίας του φορέα | 2026-12-07 |
| Ηλεκτρονικός Εθνικός Φορέας Κοινωνικής Ασφάλισης (e-ΕΦΚΑ) | `efka.gov.gr` | δημοσιευμένη διεύθυνση επικοινωνίας του φορέα | 2026-12-02 |
| efood | `e-food.gr` | δημοσιευμένη διεύθυνση επικοινωνίας του φορέα | 2026-12-07 |
| Τράπεζα Eurobank | `eurobank.gr` | δημοσιευμένη διεύθυνση επικοινωνίας του φορέα | 2026-12-02 |
| Φυσικό Αέριο Ελληνική Εταιρεία Ενέργειας | `fysikoaerioellados.gr` | δημοσιευμένη διεύθυνση επικοινωνίας του φορέα | 2026-12-07 |
| Ηλεκτρονική Διακυβέρνηση Κοινωνικής Ασφάλισης (ΗΔΙΚΑ) | `idika.gr` | δημοσιευμένη διεύθυνση επικοινωνίας του φορέα | 2026-12-07 |
| Εθνική Τράπεζα της Ελλάδος | `nbg.gr` | δηλώνεται από τον φορέα ως domain αποστολής | 2026-12-02 |
| Τράπεζα Πειραιώς | `piraeusbank.gr` | δημοσιευμένη διεύθυνση επικοινωνίας του φορέα | 2026-12-02 |
| Wolt | `wolt.com` | δημοσιευμένη διεύθυνση επικοινωνίας του φορέα | 2026-12-07 |
| Χρυσή Ευκαιρία (xe.gr) | `xe.gr` | δημοσιευμένη διεύθυνση επικοινωνίας του φορέα | 2026-12-07 |

## Αρχεία δεδομένων και άδεια χρήσης

- Μητρώο φορέων: [`app/assets/engine/gr_trusted_domains.v1.json`](../app/assets/engine/gr_trusted_domains.v1.json), με τον κατάλογο εκδόσεων και ελέγχων ακεραιότητας [`packages/sigoura_engine/data/DATASETS_MANIFEST.json`](../packages/sigoura_engine/data/DATASETS_MANIFEST.json).
- Domains αποστολέα: [`app/assets/sender/gr_sender_domains.v1.json`](../app/assets/sender/gr_sender_domains.v1.json), με τον κατάλογο [`app/assets/sender/SENDER_DATASETS_MANIFEST.json`](../app/assets/sender/SENDER_DATASETS_MANIFEST.json).
- Η συλλογή των δεδομένων αναφοράς του έργου (φορείς και αποστολείς), καθώς και το περιεχόμενο αυτού του εγγράφου που προέρχεται από αυτήν: © 2026 Michael Ntamoulakis, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) για τη συλλογή του έργου, χωρίς δικαιώματα σε ονόματα, σήματα ή πηγές τρίτων. Η Apache License 2.0 δεν εφαρμόζεται σε αυτά τα δεδομένα. Δείτε το [NOTICE](../NOTICE).

---

[Επιστροφή στο README](../README.md)
