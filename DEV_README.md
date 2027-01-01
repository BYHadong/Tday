# Tday Developer Architecture & Release Guide

> **Current Releases**
> - **Mobile / Desktop (`dev` branch)**: `0.2.8` (`versionCode` band `1xxxx`, e.g. `10074`)
> - **Wear OS Companion (`watch-app` branch, `:wear`)**: `0.1.2` (`versionCode` band `2xxxx`, e.g. `20006`)

This document summarizes the engineering architecture, branch/release topology, local network protocols, key management, deletion priority rules, and router paths for Tday.

---

## 1. Branch & Companion App Architecture (`0.2.4` + `0.1.0`)

| Component | Branch | Version / `versionCode` | `applicationId` | Role |
| :--- | :--- | :--- | :--- | :--- |
| **Android Mobile & Windows Desktop (`:app`, `windows/`)** | `dev` | `0.2.4` / `1xxxx` (`10000 + commitCount`) | `com.byhadong.tday` | Edge collector (phone), local AI hub (Windows PC), full Flutter UI |
| **Wear OS Companion (`:wear`)** | `watch-app` | `0.1.0` / `2xxxx` (`20002`) | `com.byhadong.tday` | One-Toggle VAD & 60s rolling Ogg Opus voice capture (`W-01`~`W-04`), `ChannelClient` transfer |

### Shared Signing & `versionCode` Separation
- `:app` and `:wear` **must** share the exact same `applicationId` (`com.byhadong.tday`) and upload/release signing certificate so `Wearable Data Layer` (`ChannelClient`, `MessageClient`, `CapabilityClient`) can pair and transfer chunks between watch and phone.
- Play Console & sideload collision prevention:
  - Mobile/desktop `:app` uses the `1xxxx` `versionCode` band (`10000 + commitCount` when `< 10000`, enforced in `pubspec.yaml` and `tool/release.ps1`).
  - Wear OS `:wear` uses the `2xxxx` `versionCode` band (`20001+`).

---

## 2. Local Network & AI Protocols

### LAN Sync Protocol (`:42817`)
Implemented in `lib/core/platform/lan_sync_service_io.dart` (`kTdayDefaultLanPort = 42817`):
- **Network Guard**: `LanHostGuard` restricts traffic to RFC1918 private LAN addresses.
- **Auth**: Per-device `Bearer <authToken>` header.
- **Endpoints**:
  - `GET /health` — hub liveness and capability check.
  - `POST /sync` — JSON vault delta sync (`SourceVersion` conflict protection, `32 MB` max JSON body).
  - `POST /audio/chunks/missing` — phone sends `{ chunkIds: [...] }`, PC returns `missingChunkIds`.
  - `POST /audio/chunks` — binary streaming (`application/octet-stream`, `X-Chunk-Id`, `X-Chunk-Sha256`, `X-Chunk-Meta`) sealed into `%APPDATA%\Tday\audio_vault\<chunkId>.opus.enc` via `TdayCrypto` (`SecretStore` DPAPI key), auto-triggering `:42818` STT + `DailyDiary` synthesis.
  - Watch ↔ Phone Wearable Data Layer (`tday_watch_recorder` ↔ `tday_phone_collector`): `ChannelClient` `/voice/chunk` (`[4B len][headerJson][raw Ogg/Opus]`) → `PhoneAudioVault` (`AndroidKeyStore`) → `MessageClient` `/voice/ack`, `/voice/transcribed`, and `/voice/revoke_recent`.

### Local STT (`:42818`) & Local LLM (`:11434`)
- **Local STT (`127.0.0.1:42818`)**: Single-binary `whisper.cpp` HTTP server (`whisper-server`) with Silero VAD pre-segmentation and hallucination filtering (`no_speech_prob > 0.6`, `compression_ratio > 2.4`, Korean boilerplate filter).
- **Local LLM (`127.0.0.1:11434`)**: Ollama REST API for structured extraction, Map-Reduce `DailyDiary` synthesis, and `HybridSearchEngine` (`BM25 + Vector RRF`).

### 3-Tier Local Storage Layout (PC Hub)
1. `vault.tdaydb` — core entities (activities, payments, schedules, `DailyDiary`, categories, `VoiceCaptureChunk` metadata).
2. `transcripts/yyyy-MM.tdaytr` — monthly `VoiceTranscriptSegment` + incremental `RagChunk` cache.
3. `audio_vault/yyyy-MM/<chunkId>.opus.enc` — per-chunk IV `AES-256-GCM` encrypted Ogg Opus audio.

---

## 3. Navigation Routes (`TdayRoute`)

Defined in `lib/core/navigation/tday_routes.dart`:

| Constant | Path | Screen |
| :--- | :--- | :--- |
| `TdayRoute.onboarding` | `/onboarding` | First-run onboarding |
| `TdayRoute.lock` | `/lock` | Stack-preserving 4-digit PIN lock (`?from=`) |
| `TdayRoute.pairing` | `/pairing` | PC LAN pairing (`:42817`) |
| `TdayRoute.pairingScan` | `/pairing-scan` | Full-screen QR scanner (mobile only) |
| `TdayRoute.home` | `/home` | Home dashboard |
| `TdayRoute.timeline` | `/timeline` | 24h timeline & quick capture |
| `TdayRoute.ledger` | `/ledger` | Ledger, budgets, subscriptions, AI review queue |
| `TdayRoute.calendar` | `/calendar` | Monthly/weekly calendar, todos, routines |
| `TdayRoute.stats` | `/stats` | 3-axis (time x expense x routine) insights |
| `TdayRoute.search` | `/search` | Hybrid BM25 + Vector RAG search |
| `TdayRoute.exportImport` | `/export` | CSV/XLSX import & Markdown/CSV/HTML export |
| `TdayRoute.settings` | `/settings` | Settings, privacy & data sovereignty |
| `TdayRoute.categories` | `/categories` | Category hierarchy & custom icons |
| `TdayRoute.llm` | `/llm` | Local Ollama (`:11434`), STT (`:42818`), optional BYOK |
| `TdayRoute.integrations` | `/integrations` | Google Calendar / Tasks / Gmail integrations |
| `TdayRoute.cloudBackup` | `/cloud-backup` | Encrypted Google Drive / OneDrive backup & opt-in relay |

---

## 4. Key Management, Rotation & Recovery

- **Zero Hardcoded Keys**: No encryption keys, OAuth client secrets, or service-account credentials may appear in source code, `vault.tdaydb`, logs, or LAN `/sync` payloads.
- **Platform Keystores**:
  - **Android (`:app` & `:wear`)**: `AndroidKeyStore` (`AES/GCM/NoPadding`, 12-byte random IV + 16-byte auth tag).
  - **Windows PC Hub**: Windows `DPAPI` (`crypt32.lib`) protecting local master keys.
  - **Flutter Credentials (`lib/core/platform/secret_store.dart`)**: `SecretStore` (`FlutterSecureSecretStore` backed by `flutter_secure_storage`, profile-scoped) stores `llm_api_key_*`, `oauth_tokens_*`, `cloud_backup_passphrase`, and `google_desktop_client_secret`.
- **Key Derivation & Rotation**:
  - E2EE Drive relay (`audio_inbox/*.opus.enc`) and backup snapshots derive chunk keys via `PBKDF2-HMAC-SHA256` from the pairing shared secret or backup passphrase.
  - Each chunk/envelope records `keyId` so key rotation decrypts in-flight untranscribed chunks with the prior key until untranscribed count reaches `0`, then retires the old key.
- **Recovery**:
  - On device loss/reinstall, keys are re-derived from the user's backup passphrase or PC hub recovery key. Chunks without a matching key remain safely quarantined and unreadable.

---

## 5. Audio Deletion Priority & Idempotency State Machine

To prevent data loss when network delays, retries, and user revocations overlap, deletion obeys a strict 3-tier priority:

1. **Priority 1 — Transcription Integrity Guard (Highest)**:
   - Raw `.opus.enc` chunks must **never** be auto-deleted by retention or cleanup jobs before `transcribedAt != null` (`VoiceSyncState.transcribed`) and SHA-256 verification succeed.
   - Watch `ChannelClient` transfer + `/voice/ack` only reclaims the watch's temporary local copy after the phone verifies SHA-256 and persists to `audio_vault/`.
2. **Priority 2 — Retention Expiry & Drive Relay Cleanup**:
   - Once `transcribedAt` is recorded, the default `AudioRetentionPolicy.keep7Days` purges local audio 7 days after transcription completion.
   - Google Drive `Tday Backups/audio_inbox/*.opus.enc` chunks are automatically deleted immediately after the PC hub downloads, decrypts, and transcribes them (protecting the 15 GB free quota).
3. **Priority 3 — User "Revoke Recent 5 Minutes" (`/voice/revoke_recent`) & Idempotency**:
   - Transfer and deletion commands carry an idempotency key (`chunkId:epoch`) and an `ackLease` timeout to prevent duplicate or stale lease races.
   - When the user explicitly triggers `/voice/revoke_recent`, `forceRevoke: true` bypasses the Priority 1 guard for chunks within the last 5 minutes, cascades tombstone deletion across watch, phone, PC, and Drive `audio_inbox/`, and records `revokedByUser` in `ChangeLog`.
   - System/background cleanup events **never** set `forceRevoke: true` and are always blocked by Priority 1 until transcription completes.

---

## 6. Build & Release Commands

```powershell
# Error gate (from d:\project\tday\Tday)
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test

# Release build & GitHub Release (builds APK, AAB, Windows setup EXE, Windows ZIP)
./tool/release.ps1 -Tag v0.2.8
```
