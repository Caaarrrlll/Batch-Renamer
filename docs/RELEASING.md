# Releasing

## One-time setup: the Windows signing certificate

Windows only installs an `.msix` signed with a certificate the PC trusts, and
it only upgrades an installed app when the new installer is signed by the
same publisher.

Until this is set up, the release workflow signs with msix's built-in test
certificate (publisher `CN=Msix Testing`). Users have to trust that
certificate before the installer will install.

- **Certificate:** `%USERPROFILE%\.msix\bulk-renamer-signing.pfx`, outside
  the repo. **Back it up somewhere safe, together with its password.** If
  it's lost, new releases have a different publisher, so installed apps can't
  upgrade and everyone has to uninstall and reinstall once.
- **Publisher:** read from the certificate when the installer is built.
  Nothing in `pubspec.yaml` needs changing.
- **GitHub:** the release workflow reads the certificate from the repo
  secrets `MSIX_CERTIFICATE` (the `.pfx` as base64) and
  `MSIX_CERTIFICATE_PASSWORD`. When they aren't set, it falls back to the test
  certificate.

### Get a certificate

A certificate from a code-signing provider (or Azure Trusted Signing) is
trusted by Windows out of the box. A self-signed certificate is free, but
like the test certificate, users must trust it before installing. Its
advantage is a publisher under your own name that you control.

To make a self-signed one:

```powershell
# PowerShell
$cert = New-SelfSignedCertificate `
    -Type Custom `
    -Subject "CN=<your name>" `
    -KeyUsage DigitalSignature `
    -FriendlyName "Bulk Renamer signing" `
    -CertStoreLocation "Cert:\CurrentUser\My" `
    -TextExtension @("2.5.29.37={text}1.3.6.1.5.5.7.3.3", "2.5.29.19={text}")

New-Item -ItemType Directory -Force "$env:USERPROFILE\.msix" | Out-Null

Export-PfxCertificate `
    -Cert $cert `
    -FilePath "$env:USERPROFILE\.msix\bulk-renamer-signing.pfx" `
    -Password (Read-Host -AsSecureString "Certificate password")
```

Use only letters and digits in the password: the build passes it through a
batch file, which mangles characters like `&`, `^` and `%`.

### Store it in GitHub

```powershell
# PowerShell
$pfx = "$env:USERPROFILE\.msix\bulk-renamer-signing.pfx"
[Convert]::ToBase64String([IO.File]::ReadAllBytes($pfx)) |
    gh secret set MSIX_CERTIFICATE --repo Caaarrrlll/Batch-Renamer

# Prompts for the password
gh secret set MSIX_CERTIFICATE_PASSWORD --repo Caaarrrlll/Batch-Renamer
```

```sh
# Bash
base64 -w0 "$USERPROFILE/.msix/bulk-renamer-signing.pfx" |
    gh secret set MSIX_CERTIFICATE --repo Caaarrrlll/Batch-Renamer

# Prompts for the password
gh secret set MSIX_CERTIFICATE_PASSWORD --repo Caaarrrlll/Batch-Renamer
```

The first release signed with the new certificate has a new publisher, so
people who installed an earlier release must uninstall it once before
installing the new one. Mention this in that release's notes.

To build a signed installer locally:

```powershell
dart run msix:create `
    --certificate-path "$env:USERPROFILE\.msix\bulk-renamer-signing.pfx" `
    --certificate-password "<password>"
```

## Publishing a release

1. Set `version:` in `pubspec.yaml` to the new version (for example `0.7.6`)
   and commit. The workflow refuses a tag that doesn't match it.
2. Create an **annotated** tag; its message becomes the top of the release
   notes, followed by GitHub's generated list of changes:

   ```sh
   git tag -a v0.7.6 -m "What's new for users, in a few lines."
   ```

3. Push the commit and the tag:

   ```sh
   git push origin master
   git push origin v0.7.6
   ```

The workflow builds Windows, Linux and macOS, then publishes the GitHub
release with:

- `bulk_renamer.msix`: the Windows installer;
- `BulkRenamer-signing.cer`: the installer's public certificate, taken from
  the signed `.msix` during the build. Users trust it once, then the
  installer installs (see below);
- `BulkRenamer-Windows-Portable.zip`: the same Windows app, unzip and run,
  no installing or certificate needed;
- `BulkRenamer-Linux.zip`;
- `BulkRenamer-macOS.zip`.

The app's update check finds the release as soon as it's the latest.

Users trust the certificate once, in an administrator PowerShell:

```powershell
Import-Certificate `
    -FilePath .\BulkRenamer-signing.cer `
    -CertStoreLocation Cert:\LocalMachine\TrustedPeople
```

Or: double-click the `.cer`, **Install Certificate**, **Local Machine**,
**Place all certificates in the following store**, **Trusted People**.

The macOS app is not signed or notarised (that needs a Mac and an Apple
developer account), so macOS warns the first time it's opened.
