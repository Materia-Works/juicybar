# Sold outside the App Store as a paid binary of open source code

JuicyBar ships as a notarized Developer ID app via GitHub Releases with Sparkle updates, sold for €2.99 one-time through Polar (merchant of record: handles EU VAT, issues license keys with a validate/activate API). The source stays public on GitHub; the paid product is the signed, updated build. The App Store was ruled out by ADR 0001 (sandbox can't reach pair records); Lemon Squeezy was ruled out because it stops processing payments on 2027-03-31; Paddle offers no license keys outside its deprecated Classic tier. The license is checked online once at activation and then works offline — at this price a stricter check isn't worth the friction for paying users.

## Consequences

- Polar fee is ~6.5% + $0.50 per EU sale: ~€2.30 net at €2.99 (research, 2026-12-18).
- Italian tax status of the seller (occasional vs partita IVA) must be settled with a commercialista before the first sale.
