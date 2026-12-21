# Releasing JuicyBar

- **Artifact:** one notarized, stapled `JuicyBar-<version>.zip`, built once by `scripts/release.sh` and published unchanged with its `appcast.xml` on GitHub Releases. The tag `v<version>` is the unit of release.
- **Rollback:** Sparkle never installs a lower build, so a bad release is replaced by a newer one. On `main`, revert the bad changes, raise `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`, merge, run `scripts/release.sh` and publish. To stop new downloads and updates meanwhile, mark the bad release as a pre-release: `releases/latest` then points to the previous one. For the very first release there is no previous one, and the update check simply fails until the next release.
- **Migrations:** none. If a release changes the format of stored readings or settings, it must still read the old one.

## Steps

1. Raise `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml` (the second must always grow), merge to `main`.
2. Run `scripts/release.sh`. It tests, builds, signs, notarizes and writes the files; it publishes nothing.
3. Open the built app, go through the manual device checklist.
4. Publish with the command the script prints. The owner approves every publication.
5. Point the download buttons of the website to the new zip: two links in `site/index.html`. It goes online when merged to `main`.

`scripts/release.sh --test` tries the pipeline from any branch. Its output goes to `build/release/test-<version>/` and must never be published: it skips the checks above.

## What the build Mac needs (all in the login keychain)

- The "Developer ID Application" certificate of team 564GNZ95ST, with its private key (expires 2028-01-20; released apps keep working after that).
- The notarytool profile `juicybar`: `xcrun notarytool store-credentials juicybar --apple-id <apple id> --team-id 564GNZ95ST`, with an app-specific password.
- The Sparkle private key, account `juicybar`. **Keep a backup outside this Mac.** Every installed app only trusts updates signed with it. Export: `generate_keys --account juicybar -x <file>`; restore: `generate_keys --account juicybar -f <file>`. Delete the exported file once it is stored. `generate_keys` is in `build/SourcePackages/artifacts/sparkle/Sparkle/bin/`.

There is no CI: releases come from the owner's Mac. Revisit when someone else needs to release.

Never create a repository named `juicybar` under Vahn84: JuicyBar 1.0.0 looks for updates at `Vahn84/juicybar`, and GitHub forwards that address to Materia-Works only while the name stays free.
