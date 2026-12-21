# Prova and Licenza (#16)

Decided with the owner on 2026-12-21. Terms: [GLOSSARY.md](../GLOSSARY.md). Why: [ADR 0002](adr/0002-paid-binary-open-source-outside-app-store.md).

## Behaviour

- **Prova:** 7 days from the first launch, everything unlocked. Days left are shown in the panel footer and in Settings → Licenza. The start date is kept in the login keychain, so deleting and reinstalling the app does not restart it. No further defence against tampering.
- **When it ends:** the Trial-ended window opens by itself once, and from then on whenever the drop is clicked. Readings, notifications and the red drop stop; the widgets show "Prova finita". Settings and authorized devices are kept and come back with a Licenza. Settings and Quit stay reachable from that window, and so do updates.
- **Buying:** "Acquista · 2,99 €" opens Polar's checkout in the browser. The Licenza arrives by email.
- **Unlocking:** the user pastes the Licenza in the Trial-ended window or in Settings → Licenza (also during the Prova). The app asks Polar once whether it is valid; from then on it works offline and never asks again.
- **No limit on Macs**, so there is nothing to deactivate and no activation count.
- **Keychain faults:** if the record cannot be read the app stays unlocked and tries again, because a fault must never lock out a buyer.
- **Errors:** Polar answers the same way for an unknown, disabled or revoked key, so there is one message for "not valid" and another for "could not reach Polar, try again". A failed attempt never shortens or ends the Prova.

## Polar

`POST https://api.polar.sh/v1/customer-portal/license-keys/validate` with `key` and `organization_id`. It needs no secret, so none ships in the app. 200 means valid; 404 not valid; 422 malformed, treated as not valid; 429, 5xx or no network mean try again. Nothing else is sent: no device name, no readings. The product must issue keys with no activation limit and no expiry. The organization id and the checkout address are `JuicyPolarOrganization` and `JuicyCheckoutURL` in `project.yml`; both are public, and `scripts/release.sh` stops if either is missing or malformed.

To try the end of the Prova in a Debug build without the keychain or Polar: `open JuicyBar.app --args -previewTrialSecondsLeft 0`; the Licenza `VALID` unlocks it.

## Perimeter

- **Rollout / kill switch:** ships in the first public release. A lock that misfires is fixed by an update, which is why updates keep working when the Prova is over.
- **Observability:** none leaves the Mac. Settings → Licenza shows the state and the last error.
- **Testing:** seam C, with a fake clock, fake storage and fake Polar answers: countdown, expiry, valid, not valid, unreachable, offline after unlocking, reinstall. A wrong organization id makes every Licenza look not valid, so after changing it do one real purchase and unlock. Done on 2026-12-21 with a 100% discount.
- **Data lifecycle & compliance:** the keychain holds the Prova start date and the Licenza. Payment data and email stay with Polar.
- **Ops owner:** the owner; Polar handles payments, VAT and refunds.
- **Revisit triggers:** a Licenza found published; Polar changes the endpoint or its fees; a second product in the same Polar organization (its keys would unlock JuicyBar too); price change.
