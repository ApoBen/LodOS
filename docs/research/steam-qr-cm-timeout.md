# Steam QR login: CM drops the logon-less socket at ~60 s (T639, input from T610)

Short answer: this is not an idle timeout we can heartbeat away. Steam's CM closes any
connection that has not completed a ClientLogon ~60 s after connect; the Steam client has the
same problem and solves it by reconnecting and **continuing to poll the same auth session**.
So the fix is app-side: stop throwing the QR auth session away on reconnect.

## SEARCHED

Sources: https://github.com/Longi94/JavaSteam (master), https://github.com/joshuatam/JavaSteam
(branch `gamenative-latest`), https://github.com/SteamRE/SteamKit (master), PR
https://github.com/SteamRE/SteamKit/pull/1129, https://github.com/utkarshdalal/GameNative
(`SteamService.kt`).

- Longi94/JavaSteam @ `a9c0b177` (master, 2026-11-12):
  `src/main/java/in/dragonbra/javasteam/steam/CMClient.java`,
  `steam/authentication/AuthSession.kt`, `QrAuthSession.kt`,
  `javasteam-samples/.../_001_authenticationwithqrcode/SampleLogonQRAuthentication.java`.
  Heartbeat (`heartBeatFunc`) is created in the constructor with a 5 s delay but only
  `.start()`ed in `handleLogOnResponse` when `EResult.OK` arrives (CMClient.java L163/177,
  L524-529); `stop()`ed on disconnect/logged-off. Never started before logon.
- joshuatam/JavaSteam branch `gamenative-latest` @ `433f2ad1` (2026-08-01, "bump version
  1.8.0.1-26-SNAPSHOT") = exactly the artifact we use
  (`io.github.joshuatam:javasteam:1.8.0.1-26-SNAPSHOT`, android/winlator/build.gradle.kts:63).
  Same post-logon-only heartbeat (CMClient.java L426-429 of that branch, no watchdog).
  Its `networking/steam3/WebSocketConnection.kt` has a `startConnectionMonitoring` loop that
  disconnects when Ktor's client/session goes inactive ("Client or Session is no longer
  active") — that is the log line T610 saw; it fires *after* Steam closed the socket, it is
  not the kick itself.
- SteamRE/SteamKit @ master (2026-12-04, renamed from SteamKit2):
  `SteamKit2/SteamKit2/Steam/CMClient.cs` — `case EMsg.ClientLogOnResponse: // ... to setup
  heartbeating` (L375), `heartBeatFunc.Start()` after OK logon (L606-609); nothing pre-logon.
  `Samples/001_AuthenticationWithQrCode/Program.cs` — connect, then BeginAuthSessionViaQR
  without any logon/heartbeat.
- SteamRE/SteamKit PR #1129 (the PR that added SteamAuthentication), comment by xPaw
  (2023-03-18): "Logging in as SteamClient requires to do it over CM. ... This means that CM
  will kick you in 60 seconds if you don't auth. Steam client also has this issue, but it will
  reconnect and just continue polling. I don't want to deal with graceful reconnections in the
  scope of this PR." Same note is copied into JavaSteam's QR sample header.
- utkarshdalal/GameNative `app/src/main/java/app/gamenative/service/SteamService.kt`:
  `connectToSteam()` connects with no logon; `onDisconnected` schedules exponential-backoff
  `connectToSteam()` (max retries); `startLoginWithQr()` polls
  `authSession.pollAuthSessionStatus()` in a loop, but any poll exception leaves the loop and
  emits `QrAuthEnded(false)` — GameNative does **not** continue the session either.
- JavaSteam issues (100 most recent, all states) and SteamKit issue search for QR/60 s: no
  upstream fix or newer release for pre-logon keepalive.
- Maven Central (`search.maven.org`, group `io.github.joshuatam`): 0 artifacts (JitPack/Sonatype
  snapshot only, cf. build.gradle.kts comment); joshuatam/JavaSteam has no releases and no tags.
  26-SNAPSHOT (433f2ad1) is the newest commit on the fork's GameNative branch.

## FINDINGS

1. No JavaSteam/SteamKit2 code sends ClientHeartBeat (or any keepalive) before a successful
   logon, and the Steam client does not either — its QR screen gets the same 60 s kick
   (xPaw, PR #1129). A heartbeat is a logged-on-session message; it is not the mechanism that
   keeps a pre-logon CM socket alive. T610's "suspected cause" is therefore not the upstream
   model; a vendored pre-logon heartbeat patch would be our invention, not upstream code.
2. The kick is an auth timer, not an idle/traffic timer, so polling every ~5 s does not help
   (T610's log: polls ran, socket still died at 65 s). It is unavoidable; every client
   reconnects roughly once a minute until the user scans.
3. The auth session survives the reconnect: `AuthSession` holds only `clientID` + `requestID`,
   and `pollAuthSessionStatus()` builds a fresh unified-message job on the current connection
   each call. `handlePollAuthSessionStatusResponse` also applies `newClientId` and
   `newChallengeUrl`, so continuing polling after a reconnect keeps the same challenge URL
   valid (or delivers the rotated one). Starting `beginAuthSessionViaQR()` again invalidates
   the QR on screen — this is exactly the "please scan the Steam QR code again" T610 saw.
4. Our `SteamService.startLoginWithQr()` (android/winlator/.../SteamService.kt L3818-3834) does
   the wrong thing: on the poll `CancellationException` after each 60 s kick it waits for
   reconnect and calls `beginAuthSessionViaQR()` again, replacing the session/QR. GameNative's
   original code simply aborts; ours added the re-begin.

## Recipe (app-side, ~10 lines, no vendored patch, no version bump)

File: `android/winlator/src/main/java/app/gamenative/service/SteamService.kt`,
`startLoginWithQr()` poll loop (L3818-3834):

1. Keep `authSession` as an immutable value; on disconnect `CancellationException` wait for
   `isConnected` (as today), then re-emit `SteamEvent.QrChallengeReceived(authSession.challengeUrl)`
   and `continue` the loop — do not call `beginAuthSessionViaQR()`.
2. Only when `pollAuthSessionStatus()` throws `AuthenticationException` with
   `result in (Expired, FileNotFound, Fail)` (session really dead) call
   `beginAuthSessionViaQR(authDetails)` once more and re-emit the new challenge URL.
3. Nothing to change in `onDisconnected`/`connectToSteam` (reconnect with backoff already runs),
   in the heartbeat, or in dependencies.

Expected result: one connection per ~60 s while waiting; the QR on screen stays valid across
reconnects; scanning after >60 s logs in instead of demanding a rescan.

Verification (not done here, read-only task): emulator `SteamLoginActivity`, leave the QR up
for 3+ minutes, logcat must show repeated reconnect/disconnect but **no** new
`beginAuthSessionViaQR`/`PollingInterval` line and no `QrAuthEnded`; QR string in the UI must
stay equal to the live `challengeUrl`.

VERDICT: app-side — keep the QR auth session across CM reconnects (wait for isConnected, re-emit challengeUrl, resume pollAuthSessionStatus; re-begin only on Expired/Fail), since upstream clients reconnect-and-continue rather than heartbeat pre-logon.
