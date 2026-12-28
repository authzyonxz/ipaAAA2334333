//
//  EXSession.h
//  EXTERNAL IOS
//
//  App-facing session/model: credentials (Keychain), login/auto-login, /me,
//  activate/deactivate (backend + EXInjector, with rollback), access state and
//  launch reconciliation.
//
//  Threading: call the methods from the main thread. Every completion and
//  every notification is posted on the main thread. The key, token and the v2
//  session material (enc_key/mac_key/session_id) are kept privately (and in
//  the Keychain); they are never exposed, logged or written to NSUserDefaults.
//
//  Security v2 (app 1.0.2 / build 3; protocol v2; EXTERNAL-SECURITY-CONTRACT.md):
//   - login uses ECDH P-256 + HKDF-SHA256 + AES-256-GCM via EXAPIClient v2
//     (EXCrypto); no plaintext/v1 fallback. The session stores key + token +
//     enc_key + mac_key + session_id; device.id is a stable Keychain UUID.
//   - device binding: login of the same key from another device.id fails with
//     EXErrorCodeDeviceMismatch ("Key já vinculada a outro dispositivo").
//   - 401 on /me (restore or refresh) triggers ONE automatic re-login with the
//     stored key (device.id preserved) before giving up. Fatal credential
//     errors clear key + session and go to NeedsLogin with a PT-BR message;
//     network/timeout/rate-limit keep the key (never deleted on network error).
//   - a 401 during activate/deactivate clears only the session material (the
//     key + device.id stay) and goes to NeedsLogin; the login screen can
//     authenticate again with the same key. Logout clears everything except
//     device.id.
//   - EXSecurityGuard blocks login/refresh/activate/deactivate on a compromised
//     environment (EXErrorCodeSecurityBlocked).
//
//  Hotfix runtime (real-device freeze report):
//   - restore/login/refresh have a hard 15 s watchdog: the completion is
//     always called exactly once and the state leaves Loading (auto-login
//     failure -> Error; login failure -> NeedsLogin; refresh failure keeps
//     Authenticated). Late network answers after the timeout are ignored.
//   - The completion of restore/login/refresh is delivered as soon as /me (or
//     /login) succeeds: the background reconcile and the container access
//     preparation never block the launch/login transition. Reconcile starts
//     only when accessState == Ready and is capped by a 25 s watchdog.
//   - prepareAccess has a 30 s watchdog + join/dedupe; access preparation runs
//     on EXInjector's background serial queue (never on the main thread).
//  GPL-3.0-or-later.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "EXModels.h"
#import "EXDeviceInfo.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EXSessionState) {
    EXSessionStateUnknown = 0,
    EXSessionStateLoading,        // login / auto-login / refresh in progress
    EXSessionStateNeedsLogin,     // no valid credentials (or 401/403)
    EXSessionStateAuthenticated,  // key validated, /me loaded
    EXSessionStateError,          // auto-login failed for a non-auth reason (e.g. offline);
                                  // credentials were kept, the UI may offer "Tentar novamente"
};

/// Posted on the main thread whenever state, keyInfo, functions, active
/// function, config, warningMessage, busy flags or the device/route info change.
extern NSNotificationName const EXSessionDidChangeNotification;
/// Posted on the main thread whenever accessState / accessTitle / accessDetail /
/// needsCarrierSetup change.
extern NSNotificationName const EXAccessStateDidChangeNotification;

@interface EXSession : NSObject

@property (class, nonatomic, readonly) EXSession *sharedSession;

#pragma mark State (main thread)

@property (nonatomic, readonly) EXSessionState state;
@property (nonatomic, strong, readonly, nullable) EXKeyInfo *keyInfo;
/// Always the 9 functions in the order returned by the server (sort_order).
@property (nonatomic, copy, readonly) NSArray<EXFunctionInfo *> *functions;
/// task-89 (dual-active): all active function ids (1 HS and/or HOLOGRAMA
/// ARMAS). Set; empty when nothing is active. Ordered list is available from
/// `functions` filtered by `active` (or `activeFunctionIDs` for membership).
@property (nonatomic, copy, readonly) NSSet<NSString *> *activeFunctionIDs;
/// Legacy/HS slot: id of the HS function active for this key, or nil when only
/// HOLOGRAMA ARMAS (or nothing) is active. `activeAsset` is the HS asset too.
@property (nonatomic, copy, readonly, nullable) NSString *activeFunctionID;
@property (nonatomic, strong, readonly, nullable) EXAssetInfo *activeAsset;
/// task-89: HOLOGRAMA ARMAS active companion id / shaders asset (nil when the
/// hologram is not active). `isFunctionActive:` covers both slots.
@property (nonatomic, copy, readonly, nullable) NSString *activeHologramID;
@property (nonatomic, strong, readonly, nullable) EXAssetInfo *activeHologramAsset;
@property (nonatomic, strong, readonly) EXAppConfig *config;
@property (nonatomic, strong, readonly) EXDeviceInfo *deviceInfo;

/// Access to the Free Fire container/assetindexer (see EXAccessState).
@property (nonatomic, readonly) EXAccessState accessState;
/// "Acesso pronto", "Preparando acesso…", "Acesso necessário", ... (PT-BR).
@property (nonatomic, copy, readonly) NSString *accessTitle;
/// Longer PT-BR diagnostic for the access state (never contains secrets).
@property (nonatomic, copy, readonly) NSString *accessDetail;
/// YES when accessState == EXAccessStateNeedsCarrier: call
/// -requestCarrierSetupFromViewController:completion:.
@property (nonatomic, readonly) BOOL needsCarrierSetup;
/// YES when accessState == EXAccessStateNeedsKernel: the iOS 17–18.7.1 kernel
/// route is available but has not been confirmed yet. The UI must show the
/// "Ativar acesso kernel" button + risk warning and call
/// -activateKernelAccessWithCompletion: only after the user confirms.
@property (nonatomic, readonly) BOOL needsKernelSetup;
/// YES during login/auto-login/refresh/activate/deactivate AND while the
/// background reconcile of the active function is running (it is not part of
/// the launch/login transition, but actions stay disabled until it ends or its
/// 25 s watchdog releases them).
@property (nonatomic, readonly) BOOL isBusy;
/// YES while the background container/health preparation is running.
@property (nonatomic, readonly) BOOL isPreparingAccess;
@property (nonatomic, readonly) BOOL isAuthenticated;
/// Last session-level error (login/auto-login/refresh/deactivate), PT-BR.
@property (nonatomic, copy, readonly, nullable) NSString *lastErrorMessage;
/// Non-fatal notice from reconciliation or a partial failure (PT-BR). The UI
/// should show it (alert or banner) and may call -clearWarningMessage.
@property (nonatomic, copy, readonly, nullable) NSString *warningMessage;
/// task-39: full-container backup state forwarded from EXInjector so the UI
/// (Conta/diagnóstico) reads it through EXSession and never touches EXInjector
/// directly. Updated from EXInjector's dedicated background queue.
@property (nonatomic, copy, readonly, nullable) NSString *containerBackupStatusText;
@property (nonatomic, copy, readonly, nullable) NSString *containerBackupDiagnostic;
@property (nonatomic, copy, readonly, nullable) NSString *containerBackupManifestPath;
@property (nonatomic, readonly) BOOL containerBackupInProgress;
@property (nonatomic, readonly) BOOL containerBackupFailed;
/// task-50: last write-failure diagnostic forwarded from EXInjector (real
/// wq_write/MHA-fallback errno, stage and outcome). Shown in the Conta footer
/// and "Copiar diagnóstico"; set only on a failed apply/restore write.
@property (nonatomic, copy, readonly, nullable) NSString *lastWriteDiagnostic;
/// task-72: last assetindexer baseline diagnostic forwarded from EXInjector
/// ("baseline criado... arquivo original <nome>" / "backup reutilizado...").
@property (nonatomic, copy, readonly, nullable) NSString *lastBaselineDiagnostic;

/// YES when the Keychain has a saved API key (v2: a session may be absent
/// after a 401; auto-login can always re-login with the key and the same
/// device.id). NO means there is nothing to auto-login with.
@property (nonatomic, readonly) BOOL hasStoredCredentials;

- (void)clearWarningMessage;
- (void)clearLastError;
- (nullable EXFunctionInfo *)functionWithIdentifier:(NSString *)identifier;

#pragma mark Account

/// Auto-login (v2): loads key/token/enc_key/mac_key/session_id from the
/// Keychain. With a complete v2 session it validates GET /api/external/me; a
/// 401 triggers one automatic re-login with the stored key (device.id
/// preserved). Without v2 session material (v1 upgrade / interrupted login)
/// it logs in again with the stored key. On success it also starts access
/// preparation, the backend/local reconciliation and a background /me refresh
/// — none of which block this completion. Hard 15 s timeout: success=NO with
/// EXErrorCodeTimeout and the state becomes Error. Completion: success=NO
/// with nil error means "no stored credentials" (show Login); fatal credential
/// errors (invalid/expired/revoked key, device mismatch) clear the Keychain and
/// yield NeedsLogin + a specific PT-BR message; network/timeout keep the key
/// and yield Error (auto-login retry).
- (void)restoreSessionWithCompletion:(void (^_Nullable)(BOOL success, NSError *_Nullable error))completion;

/// Validates the key with POST /api/external/login (key only, no IPv4), saves
/// key + token in the Keychain, loads functions/config and kicks reconciliation
/// and access preparation. Completion on the main thread.
- (void)loginWithKey:(NSString *)key
          completion:(void (^)(BOOL success, NSError *_Nullable error))completion;

/// Reloads GET /api/external/me (signed v2) and reconciles the local game file
/// with the backend active_function. On a 401 the session material is dropped
/// and one automatic re-login with the stored key is attempted; if that fails
/// (or on any fatal credential error) the Keychain credentials are cleared and
/// the state becomes NeedsLogin. Hard 15 s timeout (state stays Authenticated on
/// a transient failure, with lastErrorMessage set). The reconcile runs after
/// this completion and never blocks it.
- (void)refreshWithCompletion:(void (^_Nullable)(BOOL success, NSError *_Nullable error))completion;

/// Revokes the token on the server (best effort), clears the Keychain and
/// resets the session to NeedsLogin. Completion on the main thread.
- (void)logoutWithCompletion:(void (^_Nullable)(BOOL success))completion;

#pragma mark Functions

/// Activates `functionID`: POST /api/external/function -> download + validate
/// the asset -> backup + wq_write + read-back verification -> update state.
/// success=YES ONLY after the file was written and verified. On any failure
/// the backend is reverted to the previous active function (or nil) when the
/// local file is unchanged; the toggle should then revert.
- (void)activateFunctionWithID:(NSString *)functionID
                    completion:(void (^)(BOOL success, NSError *_Nullable error))completion;

/// task-89: YES when `functionID` is one of the active slots (HS or HOLOGRAMA).
- (BOOL)isFunctionActive:(NSString *)functionID;

/// task-89 (dual-active): deactivates ONLY `functionID`: POST /api/external/
/// function {function_id: X, active: false} -> restore that target's original
/// backup + read-back verification -> update state. Never turns off the other
/// active function (HS desligado mantém HOLOGRAMA; HOLOGRAMA desligado mantém
/// HS). On failure the backend is re-activated to X when the local file is
/// unchanged. success=YES ONLY after the restore was verified.
- (void)deactivateFunctionWithID:(NSString *)functionID
                     completion:(void (^)(BOOL success, NSError *_Nullable error))completion;

/// Legacy "deactivate everything": POST /api/external/function
/// {function_id: null} -> restore every active target's original backup +
/// read-back verification -> update state. On failure the backend is
/// re-activated to the previous active function(s) when the local files are
/// unchanged. success=YES ONLY after all restores were verified.
- (void)deactivateFunctionWithCompletion:(void (^)(BOOL success, NSError *_Nullable error))completion;

#pragma mark Access

/// Runs the WQ access/health bootstrap and locates the Free Fire container and
/// assetindexer. Idempotent fast path when accessState == Ready. Idle calls
/// during a preparation join the running one. Completion on the main thread
/// (ready=NO with a PT-BR NSError; see session.accessState for the UI state).
- (void)prepareAccessWithCompletion:(void (^_Nullable)(BOOL ready, NSError *_Nullable error))completion;

/// Shows the UIDocumentPicker for an "On My iPhone" folder (hotd0g carrier),
/// saves it through wq_hotdog_set_carrier_url and re-runs access preparation.
/// Use when session.needsCarrierSetup is YES. Completion: ready=YES when the
/// container/assetindexer is now reachable; saved=NO + error when cancelled or
/// the bookmark could not be saved / access still fails.
- (void)requestCarrierSetupFromViewController:(UIViewController *)viewController
                                    completion:(void (^_Nullable)(BOOL ready, NSError *_Nullable error))completion;

/// Explicit kernel-route activation (iOS 17.0–17.7.x / 18.0–18.7.1 only).
/// Runs the 3105 chain once per launch on a background queue (never on the
/// simulator), then prepares access through the kernel POSIX path. On failure
/// the app falls back to the current hotd0g route and reports the real error
/// (diagnostic included). The UI MUST have shown the risk warning (device may
/// freeze/reboot) and the user MUST have confirmed before calling this.
/// Completion on the main thread; success only when the container/assetindexer
/// were located and access is Ready.
- (void)activateKernelAccessWithCompletion:(void (^_Nullable)(BOOL ready, NSError *_Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
