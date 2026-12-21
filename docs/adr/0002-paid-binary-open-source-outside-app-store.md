# Sold outside the App Store as a paid binary of open source code

JuicyBar ships as a notarized Developer ID app via GitHub Releases with Sparkle updates, sold for €2.99 one-time through Polar (merchant of record: handles EU VAT, issues license keys with a validate/activate API). The source stays public on GitHub; the paid product is the signed, updated build. The App Store was ruled out by ADR 0001 (sandbox can't reach pair records); Lemon Squeezy was ruled out because it stops processing payments on 2027-03-31; Paddle offers no license keys outside its deprecated Classic tier. The license is checked online once at activation and then works offline — at this price a stricter check isn't worth the friction for paying users.

The source is licensed under GPL-3.0: anyone may read, build and change it, and whoever redistributes a changed version must publish its source. As sole author the owner can still sell the official build. Someone able to compile it can remove the lock; that is accepted.

A Licenza has no limit on Macs and is never checked again after it is accepted (owner's decision, 2026-12-21). One published key would therefore unlock anyone who finds it: disabling it in Polar stops new unlocks only.

## Consequences

- €2.99 includes VAT. After 22% Italian VAT and Polar's fees (5% + $0.50, +1.5% for non-US cards; checked 2026-12-21) about €1.80 is left per sale, before the seller's own taxes. This replaces the earlier €2.30 estimate, which left VAT out.
- A refunded buyer keeps a working app.
- The owner chose on 2026-12-21 to start selling without first consulting a commercialista. The seller's Italian tax status is still open.
