# Google Play Store Setup & Release Guide — Illam

This checklist covers the one-time Play Console setup so tags (`vX.Y.Z`) and manual `Release` workflow runs publish self-updating `direct` split APKs (+ `update-manifest.json`) to GitHub Releases / Obtainium and clean `play` `.aab` bundles (without `REQUEST_INSTALL_PACKAGES` or in-app APK update code) to Google Play automatically while keeping the **same APK signature across both channels**.

---

## 1. Keep Obtainium & Play Store Signatures Identical (Play App Signing)

Google Play requires **Play App Signing** for every `.aab`. If you let Google auto-generate a brand-new signing key, Play Store builds will have a different certificate from your GitHub Release APKs and users cannot update across channels.

Instead, enroll your **existing `release.jks`** as the Play App Signing key:

1. In Play Console → **Create app** → **Illam** (`io.github.pvkarthikk.illam`), open **Test and release → Setup → App signing**.
2. Choose **Export and upload a key from Java keystore** (not "Let Google manage and protect your app signing key").
3. Download `pepk.jar` and Play Console's encryption public key directly from that Play Console screen, then export your existing release keystore:

```bash
java -jar pepk.jar \
  --keystore=android/app/release.jks \
  --alias=<KEY_ALIAS> \
  --output=encrypted-signing-key.zip \
  --include-cert \
  --rsa-aes-encryption \
  --encryption-key-path=encryption_public_key.pem
```

4. Upload `encrypted-signing-key.zip` to Play Console. Your Play Store APKs and Obtainium APKs will now share the **exact same app signing certificate**.
5. *(Recommended)* Generate a dedicated **Play Upload Key** (and upload its `.pem` certificate in the same Play Console flow) so your GitHub Actions Play upload key stays separate from the master app signing key:

```bash
keytool -genkeypair -v \
  -keystore play-upload.jks \
  -alias play-upload \
  -keyalg RSA -keysize 2048 -validity 10000

keytool -export -rfc \
  -keystore play-upload.jks \
  -alias play-upload \
  -file play-upload-cert.pem
```

---

## 2. Create a Google Play Service Account for CI Uploads

1. In [Google Cloud Console](https://console.cloud.google.com/) → **IAM & Admin → Service Accounts**, create a service account (e.g., `github-play-publisher`) and generate a JSON key.
2. In **Google Play Console → Users and permissions → Invite new users**, paste that service account's email (`...@...iam.gserviceaccount.com`) and grant **Release manager** (or app-scoped release permissions for **Illam**):
   - View app information and download bulk reports
   - Release apps to testing tracks / production
   - Manage store presence

---

## 3. GitHub Repository Secrets

Configure these under **GitHub → Settings → Secrets and variables → Actions**:

| Secret | Required | Purpose |
|---|---|---|
| `KEYSTORE_BASE64` | Yes | Base64 of `release.jks` (used for `direct` self-updating split APKs, and fallback for `play` `.aab` if upload key secrets are unset) |
| `KEYSTORE_PASSWORD` | Yes | Keystore password for `release.jks` |
| `KEY_ALIAS` | Yes | Key alias inside `release.jks` |
| `KEY_PASSWORD` | Yes | Key password inside `release.jks` |
| `PLAY_UPLOAD_KEYSTORE_BASE64` | Optional | Base64 of `play-upload.jks` (if using a separate Upload Key) |
| `PLAY_UPLOAD_KEYSTORE_PASSWORD` | Optional | Keystore password for `play-upload.jks` |
| `PLAY_UPLOAD_KEY_ALIAS` | Optional | Key alias inside `play-upload.jks` |
| `PLAY_UPLOAD_KEY_PASSWORD` | Optional | Key password inside `play-upload.jks` |
| `PLAY_SERVICE_ACCOUNT_JSON` | For automated Play upload | Full JSON contents of the Google Play service account key |

> When `PLAY_SERVICE_ACCOUNT_JSON` is not yet configured, `.github/workflows/release.yml` still builds the `play` `.aab`, enforces the Play policy manifest check (zero SMS and zero `REQUEST_INSTALL_PACKAGES` / `UpdateFileProvider`), and uploads `illam-vX.Y.Z-play-aab` as a GitHub Actions workflow artifact while skipping the Play API upload.

---

## 4. First Manual `.aab` Upload & Personal Account Closed Testing

- **First upload is manual:** Google's Publishing API rejects automated uploads until at least one `.aab` has been uploaded manually in Play Console. Run the **Release** workflow (or push a tag), download the `illam-vX.Y.Z-play-aab` artifact from GitHub Actions, and upload it manually to **Internal testing** or **Closed testing** once.
- **Personal Play Console rule:** Personal developer accounts created after November 2023 must run a **Closed test (`alpha` track) with at least 12 opted-in testers for 14 continuous days** before applying for Production access.

---

## 5. Play Console Declarations Reference

- **Privacy Policy URL:** `https://pvkarthikk.github.io/illam-app/privacy-policy.html`
- **Data Deletion URL:** `https://pvkarthikk.github.io/illam-app/data-deletion.html`
- **App Access:** All core features work without login/credentials (optional Gmail/Firebase bring-your-own configs are disabled by default).
- **Ads:** No ads.
- **Target Audience:** **13–15, 16–17, 18+** (or **18+** only; avoid under-13 to stay outside Google Play Families Policy).
- **Financial Features:** Expense tracker / offline personal ledger only (not a bank, wallet, lender, investment, or payment processor).
- **Foreground Service Permissions:** `workmanager` merges `FOREGROUND_SERVICE` + `FOREGROUND_SERVICE_SHORT_SERVICE` (`shortService` type only — not `dataSync`), which needs no special foreground-service video declaration.
- **Data Safety:** See [data-safety.md](./data-safety.md) for Google ML Kit on-device vision SDK diagnostic disclosures.
