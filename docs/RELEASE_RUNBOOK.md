# My Bike — Release, Signing, API & Migration Runbook

This runbook contains **zero secret values or private backups**. Store all keys, keystores, and database backups securely outside Git.

## 1. Baseline Findings (v1.0.7)

| Property | Value from `MyBike-v1.0.7.apk` |
| --- | --- |
| Application ID | `com.mybike.my_bike` |
| Version Name / Code | `1.0.0` / `1` |
| minSdk / targetSdk | `24` / `36` |
| ABIs | `arm64-v8a`, `armeabi-v7a`, `x86_64` |
| Signer DN | `C=US, O=Android, CN=Android Debug` |
| Signer SHA-256 | `b7d9e59b91ddf32602f7a1132dcc68893e0d6a39add344ef6aabe1d275a973df` |
| Signer SHA-1 | `346f0275ec7cf4440403ca2afe957a4157e13561` |

**Important Upgrade Compatibility Notice**: `v1.0.7` was signed on a clean GitHub Actions runner using an ephemeral `Android Debug` key (no release keystore secrets existed). Because an owner-controlled release key does not match that debug certificate, **the very first v2.0.0 release requires a one-time backup → uninstall → install** on the phone. Starting with v2.0.0, **every future release signed with the same persistent keystore supports seamless in-place updates directly inside My Bike (`More → App updates`)**.

## 2. Single Version Source

`flutter_app/pubspec.yaml` is the single source of truth:

```yaml
version: 2.0.0+20000
```

- `build-name` (versionName) must be `X.Y.Z` matching Git tag `vX.Y.Z` and APK filename `MyBike-vX.Y.Z.apk`.
- `build-number` (versionCode) must strictly increase above every previously shipped `versionCode` (currently `1`). Recommended formula: `MAJOR * 10000 + MINOR * 100 + PATCH` (e.g., `2.0.0` → `20000`, `2.0.1` → `20001`).

## 3. Required GitHub Actions Secrets (Release Workflow Only)

Configure under **Repository Settings → Secrets and variables → Actions** (never expose to PR workflows):

| Secret Name | Purpose |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Base64-encoded permanent PKCS12/JKS release keystore (`base64 -w0 mybike-release.jks`) |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password |
| `ANDROID_KEY_ALIAS` | Signing key alias (e.g., `mybike`) |
| `ANDROID_KEY_PASSWORD` | Private key password |
| `MAPS_API_KEY` | Android-restricted Google Maps SDK key (bound to `com.mybike.my_bike` + release SHA-1) |

Generate a permanent keystore locally (keep an encrypted offline backup!):

```bash
keytool -genkeypair -v -keystore mybike-release.jks -storetype PKCS12 \
  -keyalg RSA -keysize 2048 -validity 10000 -alias mybike
```

Print the release certificate SHA-1 to restrict `MAPS_API_KEY`:

```bash
keytool -list -v -keystore mybike-release.jks -alias mybike | grep -E "SHA1:|SHA256:"
```

## 4. Cloudflare Worker Secrets & D1 Migration

Configure on the `bike-api` Worker via `wrangler secret put` (never in `wrangler.jsonc` or Git):

- `CREDENTIALS_MASTER_KEY`: 32+ byte random master key used for AES-256-GCM encryption of user-managed API keys stored in D1 (`Settings > API & Integrations`).
- `GOOGLE_ROUTES_API_KEY` (optional fallback): Server-only key restricted to **Routes API** (with billing budget/alert and quota cap enabled).
- `GOOGLE_PLACES_API_KEY` (optional fallback): Server-only key restricted to **Places API**.
- `GOOGLE_GEOCODING_API_KEY` (optional fallback): Server-only key restricted to **Geocoding API**.
- `ANTHROPIC_API_KEY` (optional fallback): Existing Claude Vision OCR key.
- `SESSION_SECRET` (optional): Overrides auto-generated D1 session secret.

### Safe Production Rollout Order (Zero Data Loss)

1. **Private D1 backup first** (verify file stored outside Git):
   ```bash
   cd app
   npx wrangler d1 export bike-db --remote --output ../private-backups/bike-db-pre-v2.sql
   ```
2. **Test migration locally** on a copy:
   ```bash
   node --test app/test/worker.test.mjs
   ```
3. **Apply backward-compatible v2 migration** (preserves all IDs, links, timestamps, and v1 compatibility):
   ```bash
   cd app
   npx wrangler d1 execute bike-db --remote --file ./migrations/0002_v2_gps_earnings_sync.sql
   npx wrangler d1 execute bike-db --remote --file ./migrations/0003_integrations_and_ai.sql
   ```
4. **Verify row counts** before & after migration (`bikes`, `readings`, `rides`, `fuel_logs`, `maintenance_bills`, `documents`, `service_schedules`).
5. **Deploy Worker**:
   ```bash
   cd app
   npx wrangler deploy
   ```
6. **Smoke test**:
   ```bash
   curl -sS https://bike-api.oneclicksolution-online.workers.dev/api/health
   ```
7. **Rollback plan**: The v2 schema is backward-compatible with v1 clients (`app/public/app.js` and `v1.0.7` APK continue working against nullable columns). If a Worker bug appears, roll back the Worker deployment in Cloudflare without dropping D1 tables or resetting data. To revert app code, ship a higher `versionCode` hotfix release — never instruct the user to erase phone data.

## 5. Next Release Workflow

1. Bump `version:` in `flutter_app/pubspec.yaml` (e.g., `2.0.1+20001`).
2. Open a PR; wait for `CI (PR Checks)` (`dart format`, `flutter analyze`, `flutter test`, `node --test`, Android lint, debug build) to pass.
3. Merge PR into `main`.
4. Trigger `.github/workflows/release-android.yml` (via `workflow_dispatch` or pushing tag `v2.0.1`).
5. The trusted release job builds `MyBike-v2.0.1.apk`, verifies signature/package/versionCode, runs `scripts/generate_update_manifest.py` to emit `update.json` + `SHA256SUMS`, creates a draft GitHub Release, verifies all 3 uploaded assets + SHA-256 checksums, and automatically publishes it as the **stable latest** release.
6. Phones running v2.0.0+ automatically detect the update via `https://github.com/oneclicksolutiononline-max/bike/releases/latest/download/update.json` and install it inside the app.

## 6. Rotating Android Google Maps SDK Key (Zero Admin Tokens in App)

1. Save the replacement key in `Settings > API & Integrations > Google Maps SDK for Android` (status becomes `Pending Update`).
2. Update the GitHub Actions secret `MAPS_API_KEY` (bound to `com.mybike.my_bike` + your permanent release certificate SHA-1).
3. Bump `version:` in `flutter_app/pubspec.yaml` and run `.github/workflows/release-android.yml`.
4. Install the newly published APK via `More → App updates`. The app will then use the new native Maps SDK key.
