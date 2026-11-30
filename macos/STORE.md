# Publishing to the Mac App Store

Same process as Readout: `macos/publish.sh` builds the signed `.pkg`; the release workflow does it on a `v*` tag and uploads it once approved. Listing text: [design/app-store-listing.md](../design/app-store-listing.md).

## One-time setup

1. **App ID.** developer.apple.com > Identifiers: `md.alejandro.opnsense-widgets` (explicit, macOS), with no extra capabilities.
2. **Provisioning profile.** developer.apple.com > Profiles > Distribution > Mac App Store Connect, for that App ID and the Apple Distribution certificate, named **Widgets for OPNsense Mac App Store**. Download and double-click it. It expires after a year.
3. **App record.** App Store Connect > Apps > +: macOS, name Widgets for OPNsense, that bundle id, SKU `opnsense-widgets`.
4. **Certificates.** "Apple Distribution" and "3rd Party Mac Developer Installer" in the keychain, the ones Readout uses.
5. **Use of the name.** The OPNsense project's reply of November 6, 2026 (project@opnsense.org, in Gmail) accepts "Widgets for OPNsense" as long as the app says it isn't affiliated. Save it as a PDF and attach it to the review notes: App Review asks about trademarks (guideline 5.2.1). It answers a message about Windows, Linux and the Microsoft Store; asking about the Mac App Store as well would be safer.

For the workflow, in the repository's Settings:

6. **Environment** `app-store`, with yourself as a required reviewer.
7. **Repository secrets** (used by the build):
   - `APPLE_CERTIFICATES_P12`: both certificates with their private keys, exported from Keychain Access as one .p12, then `base64 -i certificates.p12`
   - `APPLE_CERTIFICATES_PASSWORD`: the .p12 password
   - `MAC_PROVISIONING_PROFILE`: `base64 -i` of the profile from step 2
8. **Environment secrets** (used by the upload): `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY` (the .p8 file's contents). A team key with the App Manager role; Readout's works here too.

Missing secrets skip the Mac package with a warning; the rest of the release still goes out.

## Each release

1. `macos/publish.sh --sandbox-test`, run the app it prints, and try a connection, Import key and a desktop widget.
2. Push the tag and approve the `app-store` job, or run `macos/publish.sh` and upload the `.pkg` with Transporter.
3. Install from TestFlight and check it against the real firewall.
4. In App Store Connect: pick the build, paste the listing and review notes, add the screenshots, submit.

The version comes from the tag; the build number is the date and time, as every upload needs a higher one.

## Notes

- A sandboxed app's data is in `~/Library/Containers/md.alejandro.opnsense-widgets`, and macOS ties that folder to the first signature that used it. A build signed differently (TestFlight, another certificate) makes macOS ask before the app can open it, and the app waits until you answer. That is why the test build has its own bundle id.
- The store version doesn't share settings or credentials with a `build.sh` install: set up the connection again. Both use port 47820, so quit one before running the other.
- macOS 15 and later ask for local network access the first time the app connects.
