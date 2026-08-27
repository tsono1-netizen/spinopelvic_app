# Releasing

Builds and GitHub Releases are produced by
[`.github/workflows/release.yml`](../.github/workflows/release.yml).

## Cutting a release

1. Update `version:` in `pubspec.yaml` if needed.
2. Tag the commit and push the tag:

   ```sh
   git tag v1.2.0
   git push origin v1.2.0
   ```

3. The `Release` workflow then:
   - builds the **Windows** app (`windows-latest`) and zips it,
   - builds the **macOS** app (`macos-latest`), signs it with a Developer ID
     certificate, notarizes it with Apple and staples the ticket,
   - creates a GitHub Release named after the tag with both zips attached
     and auto-generated notes.

`workflow_dispatch` (the "Run workflow" button) runs the same build and
signing steps for a dry run but does **not** create a Release — only a
`v*` tag does.

## Required repository secrets

Set these under **Settings → Secrets and variables → Actions**.

| Secret | Value |
| --- | --- |
| `MACOS_CERTIFICATE_BASE64` | `base64 -i DeveloperID.p12` — the exported *Developer ID Application* certificate (with private key) |
| `MACOS_CERTIFICATE_PASSWORD` | the password set when exporting that `.p12` |
| `KEYCHAIN_PASSWORD` | any throwaway string; used only for the temporary CI keychain |
| `MACOS_SIGNING_IDENTITY` | the identity string, e.g. `Developer ID Application: Jane Doe (AB12CD34EF)` |
| `AC_API_KEY_ID` | App Store Connect API key ID (Users and Access → Integrations → App Store Connect API) |
| `AC_API_ISSUER_ID` | the Issuer ID shown on that same page |
| `AC_API_KEY_BASE64` | `base64 -i AuthKey_XXXXXXXXXX.p8` — the downloaded API key file |

### Regenerating the certificate secret

1. In **Keychain Access**, find *Developer ID Application: …*, expand it,
   select both the certificate and its private key, right-click → **Export 2 items…**,
   save as `DeveloperID.p12` with a password.
2. `base64 -i DeveloperID.p12 | pbcopy` and paste into `MACOS_CERTIFICATE_BASE64`.
3. Put the export password in `MACOS_CERTIFICATE_PASSWORD`.

### Regenerating the App Store Connect API key

1. <https://appstoreconnect.apple.com/access/integrations/api> →
   **Team Keys** → **+**, role **Developer** (enough for notarization).
2. Download the `.p8` once. `base64 -i AuthKey_*.p8 | pbcopy` →
   `AC_API_KEY_BASE64`. Copy the Key ID → `AC_API_KEY_ID`, Issuer ID →
   `AC_API_ISSUER_ID`.

## Notes

- The Windows build is **not** code-signed.
- The macOS bundle identifier is `io.github.tsono1-netizen.spinopelvic`
  (`macos/Runner/Configs/AppInfo.xcconfig`). It must stay stable across
  releases and match the certificate's team.
- `FLUTTER_VERSION` is pinned at the top of the workflow; bump it in one
  place when upgrading.
