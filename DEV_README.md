# Tday Wear OS & Multimodal Voice Lifelog Developer Guide (`DEV_README`)

> **Branch**: `watch-app` (branched from `v0.2.3` `9f37c16`)  
> **Versions**: Watch `:wear` `0.1.0` (`versionCode = 20002`) · Mobile/Desktop `:app` `0.2.4` (`versionCode` `1xxxx` band)  
> **Primary Spec**: [WATCH_VOICE_LIFELOG_PLAN.md](docs/WATCH_VOICE_LIFELOG_PLAN.md)

---

## 1. Version & Companion Architecture (Override Rule 1)

| Target | Gradle Module | `applicationId` | `versionName` | `versionCode` Band | Signing Key |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Wear OS Watch** | `:wear` (`android/wear`) | `com.byhadong.tday` | `0.1.0` | `2xxxx` (`20002`) | Shared `android/key.properties` |
| **Android Mobile** | `:app` (`android/app`) | `com.byhadong.tday` | `0.2.4` | `1xxxx` | Shared `android/key.properties` |
| **Windows Desktop** | Flutter Desktop | — | `0.2.4` | — | — |

- **Wearable Data Layer Requirement**: `:app` and `:wear` MUST share the exact `applicationId` (`com.byhadong.tday`) and identical release signing certificate (`android/key.properties`) so `ChannelClient`, `MessageClient`, and `CapabilityClient` (`tday_phone_collector`, `tday_watch_recorder`) pair reliably.
- **Play Console Multi-Form-Factor Check**: Before publishing to Google Play Console, verify that the Wear OS track is enabled as a companion form factor under `com.byhadong.tday` and that `2xxxx` `versionCode` does not collide with mobile `1xxxx` releases.

---

## 2. Network Ports, Sync & `TdayRoute` Linkage

| Component | Endpoint / Port | Purpose | Security |
| :--- | :--- | :--- | :--- |
| **Watch → Phone** | Wearable Data Layer (`/voice/chunk`, `/voice/ack`, `/voice/transcribed`, `/voice/revoke_recent`) | In-memory unseal (`unsealBytes`, zero plaintext on disk) -> `[4B headerLen][UTF-8 headerJson][raw Ogg/Opus]` (`audioByteSize`, `audioSha256`, `sha256`), `600000ms` `ackLease`, `ConnectivityManager` + `CapabilityClient` auto-flush | Shared `applicationId` + signing key + SHA-256 |
| **Phone → PC LAN** | `IoLanSyncService` (`:42817`) | `POST /audio/chunks/missing`, `POST /audio/chunks/{chunkId}` raw binary stream | `LanHostGuard` (RFC1918) + `Bearer <token>` + `X-Chunk-Sha256` |
| **PC Local STT** | `whisper-server` (`127.0.0.1:42818`) | Local `whisper.cpp` HTTP server + Silero VAD + Korean hallucination filter | Localhost loopback only |
| **Drive Relay (Opt-in)** | `Tday Backups/audio_inbox/*.opus.enc` | Fallback E2EE relay when away from home LAN | Client `AES-256-GCM` (`PBKDF2-HMAC-SHA256`), auto-deleted after PC STT |

### `TdayRoute` & Wear OS Screen Mapping

- **Wear OS (`:wear`)**:
  - `W-01`: `TdayRecordTileService` — Quick Recording Tile (one-tap `EXTRA_TOGGLE_VAD = true` VAD toggle, today count/status).
  - `W-02`: `WearMainActivity` — Recording Control (`VoiceCaptureMode.VAD` default with `250ms` energy + `4000ms` hangover silence skip, top `VAD 수집 켜기` / `VAD 수집 끄기` toggle, elapsed timer, live level, one-tap `Mute`, `최근 5분 삭제` with `forceRevoke` option).
  - `W-03`: `TdayStatusComplicationService` — Watchface Complication (`IDLE` / `REC` / `MUTE` + `EXTRA_TOGGLE_VAD = true` tap shortcut).
  - `W-04`: Sync Queue & Storage Screen (pending chunk count, `256 MB` cap gauge, `ackLease` / `transcribedAt` status, `지금 폰으로 전송`, standalone Wi-Fi `WATCH_QUEUED` fallback & auto-flush).
- **Mobile & Desktop (`TdayRoute`)**:
  - `/home`: Today's voice count/duration, `DailyDiary` auto-synthesis & merge badge.
  - `/timeline`: Linked `VoiceTranscriptSegment` snippets, location badges, residual audio playback sheet.
  - `/ledger`: GPS + voice-inferred merchant/category, `lowConfidenceReview` queue.
  - `/search`: `HybridSearchEngine` incremental `RagChunk` filters (`음성`, `일기`, `장소`) with deep-links to `/timeline`, `/ledger`, `/home`.
  - `/pairing`: 3-tier sync queue (`:42817`).
  - `/llm`: Local `whisper-server` (`:42818`) & Ollama (`:11434`) status/config.
  - `/integrations`, `/cloud-backup`: Opt-in Drive `audio_inbox/` E2EE relay & auto-purge status.
  - `/settings`: `AudioRetentionPolicy` (`keep7Days` default), restricted zones, saved places.

---

## 3. Encryption Key Management, Rotation & Recovery (Override Rule 2)

- **Zero Plaintext / Hardcoded Keys**: No symmetric keys, keystores, service-account JSONs, or `key.properties` may ever be committed or hardcoded.
- **Watch & Phone (`WatchCryptoManager`)**:
  - Uses `AndroidKeyStore` (`AES/GCM/NoPadding`, 256-bit) with versioned alias `tday_watch_audio_master_v1`.
  - Every `.opus.enc` chunk uses a self-describing binary envelope:
    - Magic (`4B`: `TDAY`) + Format Version (`1B`) + `keyVersion` (`4B` big-endian int) + IV length (`1B` = `12`) + 12-byte random IV + ciphertext + 16-byte GCM auth tag.
- **PC Hub & Drive Relay**:
  - PC stores pairing/master secrets in Windows `DPAPI` / `SecretStore`.
  - Drive `audio_inbox/*.opus.enc` derives per-chunk/relay keys via `PBKDF2-HMAC-SHA256` from the pairing shared secret or user backup passphrase.
- **Key Rotation**:
  - Issue a new versioned alias (e.g., `tday_watch_audio_master_v2`), increment `keyVersion` in new chunk envelopes, and keep the previous key active until un-transcribed chunk count for the old `keyVersion` reaches `0`.
- **Recovery**:
  - On device loss or reinstall, re-derive Drive relay keys from the user backup passphrase or PC hub local recovery key. Chunks encrypted with an unrecoverable hardware-bound `AndroidKeyStore` key are safely quarantined as undecryptable.

---

## 4. Deletion Priority, `ackLease` & Idempotency State Machine (Override Rule 3)

`DeletionPolicyEngine` enforces strict priority ordering (**Priority 1 > Priority 2 > Priority 3**):

1. **Priority 1 (Highest — Mandatory Guard)**:
   - Raw audio deletion is **STRICTLY FORBIDDEN** until both `transcribedAt != null` (`VoiceSyncState.transcribed`) AND `integrityVerified == true` (SHA-256 verified) are satisfied.
   - Phone transfer (`/voice/ack`) grants a temporary `ackLease` (`ackLeaseExpiresAtUtc`) rather than immediate local destruction; local purge still requires Priority 1 completion.
2. **Priority 2 (Retention & Relay Cleanup)**:
   - Once `transcribedAt != null` and `integrityVerified == true`, chunks past `keep7Days` (computed from `transcribedAt`) are eligible for automatic purge (`RETENTION_EXPIRED_PURGE`).
   - Drive `audio_inbox/` chunks are deleted immediately after PC download, decryption, transcription, and verification.
3. **Priority 3 (Recent 5-Minute Cascade Revoke `/voice/revoke_recent`)**:
   - All delete/revoke requests carry idempotency key `chunkId:epoch`. Duplicate `(chunkId, epoch)` requests return `IDEMPOTENT_NOOP`.
   - When revoking a chunk that is NOT yet transcribed (`transcribedAt == null`):
     - Normal revoke (`forceRevoke = false`) is **blocked** with `GUARD_BLOCKED_UNTRANSCRIBED` (Priority 1 wins).
     - Explicit user immediate destruction (`forceRevoke = true`) performs a **zero-wipe** of the encrypted payload, writes a **tombstone**, and records an explicit `forceRevoke` audit state (`FORCE_REVOKED_WIPED`).

---

## 5. Build, Test & Verification Commands

Run from `android/` (or use `tool/build_wear_release.ps1` from repo root):

```powershell
# Run unit tests, debug APK, release APK, and release AAB
.\tool\build_wear_release.ps1

# Or directly via Gradle (using --no-daemon if loopback daemon fails)
cd android
.\gradlew.bat :wear:testDebugUnitTest :wear:assembleDebug :wear:assembleRelease :wear:bundleRelease --no-daemon
```

Release artifacts are copied to `build/release/Tday-wear-v0.1.0.apk` and `build/release/Tday-wear-v0.1.0.aab`, verified with `apksigner.bat verify --print-certs`, and hashed with SHA-256.
