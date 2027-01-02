# Play Console submission checklist — Logophilia Operator

## Current state

- **Internal testing:** a free-edition release is available on the internal testing track; production remains inactive.
- **Paid edition:** **Logophilia Operator Galore** (`eu.logophilia.operator.galore`) is not yet present in Play Console.
- **Free store listing:** draft saved with app name, descriptions, icon, feature graphic and feature screenshots. Not published.
- **Play Games project:** project `501933055057` is still Draft. Configuration, Achievements and Leaderboards are ready to publish; no Publish click has been made.
- **App content:** privacy policy URL saved; remaining declarations are still to complete below.

## Artifacts and technical setup

- **Packages:** free `eu.logophilia.operator`; paid `eu.logophilia.operator.galore`.
- **Build AABs/APKs** with `tools/build_release.sh` and confirm version code/name via the export environment/generator:

  ```sh
  GODOT=/path/to/godot tools/build_release.sh android-free aab build/operator-free-release.aab
  GODOT=/path/to/godot tools/build_release.sh android-paid aab build/operator-paid-release.aab
  ```

- Signing uses the git-ignored `keystore.properties` (release/upload key) or `OPERATOR_KEYSTORE_RELEASE*` environment overrides. R8 mapping and matching official Godot Android native debug symbols are copied beside release artifacts for Play Console upload.
- `tools/stage_release.sh <version>` stages release APKs/AABs under `../Apps/Logophilia-Operator/` and only copies debug symbols when they changed.
- Technical gates: `minSdk 24` (Android 7.0+), `targetSdk`/`compileSdk 36`; manifest declares only `INTERNET` and `ACCESS_NETWORK_STATE`; `android:allowBackup="false"`; no `REQUEST_INSTALL_PACKAGES`; Play Games metadata resolves to project `501933055057`; native libraries are 16 KB aligned; free/paid isolation scan passes; core/UI tests and level validation pass.

## Play Console — App content

Complete each section for the free app:

- [x] **Privacy policy:** URL saved (`https://logophilia.eu/operator/privacy/`); change not yet sent for review/published.
- [ ] **App access:** select “All functionality available without special access”; optionally paste `app-access-reviewer-notes.md`.
- [ ] **Ads:** No ads.
- [ ] **Content rating:** complete the IARC game/puzzle questionnaire using `content-rating.md`; apply the resulting rating.
- [ ] **Target audience and content:** general/13+ audience; not enrolled in Families unless targeting children.
- [ ] **Data safety:** use `data-safety.md`. Declare Google Play Games Services data (gamer identity/User IDs, achievements/scores, SDK diagnostics/analytics); no developer server, no ads/developer analytics, HTTPS in transit, deletion via Google Play Games/Google Account and uninstall for local data.
- [ ] **Government app:** No.
- [ ] **Financial features / Health / VPN / other declarations:** No (see `content-rating.md`).
- [ ] **News app / COVID / other declarations:** not applicable.
- [ ] **Play Games services:** project `501933055057` is linked to the free app; Galore still needs linking.

## Play Console — Store listing

- [x] **App name:** `Logophilia Operator` (short alternative `Operator`).
- [x] **Short description** and **full description** from `store-listing.md`.
- [x] **App icon** (`graphics/app-icon-512.png`) and **feature graphic** (`graphics/feature-graphic-1024x500.png`).
- [x] **Phone screenshots** from `screenshots/features/` uploaded as draft.
- [x] **Category:** Games → Puzzle saved as draft.
- [ ] **Contact details:** use `eduard.pech@logophilia.eu` and `https://logophilia.eu/operator/` when ready to publish; saving this dialog also publishes the listing.
- [x] **Release notes / What's new** prepared in `store-listing.md`.
- [x] **English (default) language** filled.
- [ ] **Refresh screenshots/listing copy** if UI or level-set copy changed since the draft was prepared.

## Play Games project `501933055057` (Logophilia Operator)

Status: Draft — do not publish achievements/leaderboards until the final release decision.

- [x] **Properties:** display name, full description, category `Puzzle`, app icon and feature graphic filled and saved.
- [x] Configuration, Achievements and Leaderboards show **Ready to publish**; playable release values (including achievement points) match the code/docs.
- [ ] **Publish the Play Games project and catalog** together with the release decision.
- [ ] **Galore:** create `eu.logophilia.operator.galore` in Play Console, link it to project `501933055057`, and add its Android OAuth credential.
- [x] **Testers:** allowlisted in Play Games services → Testers; testers need a Play Games profile to access the Draft project.

## Testing and rollout

- [x] Upload a free AAB to internal testing with native debug symbols; production remains inactive.
- [ ] Install the latest Play-signed build on a physical device with a Google Play Games profile and verify sign-in, achievement unlocks, leaderboard submission/ranking, own-row highlight/pinning, Operator/Galore toggles and stars-only tabs.
- [ ] Verify signed-out/offline behavior: local leaderboard fallback row, local achievement progress, offline gameplay and cached soundtrack.
- [ ] Check Play Console pre-launch report and policy status.
- [ ] Review the uploaded screenshots, icon and feature graphic in the listing preview.
- [ ] Promote/publish only after explicit final release approval.

## Notes

- Operator is free with no ads and no in-app purchases. Operator Galore is a separate paid app, not an IAP.
- Play Games Services uses Google's servers; see `data-safety.md` and `privacy-policy.md`. The developer operates no account server.
- Soundtrack sync is optional and gated to validated unmetered connections; gameplay remains offline.
- Re-capture the leaderboard screenshot while signed in with a Play Games profile if live multiplayer rows are preferred over the local fallback row.
