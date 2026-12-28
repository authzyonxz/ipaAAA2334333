//
//  EXBypassVPNManager.h
//  EXTERNAL IOS — BYPASS v2 (task-49, 1.2.0)
//
//  Manages the BYPASS VPN trough NEVPNManager (IKEv2):
//    - downloads {base}/bypass/profile in memory (X-Bypass-Token), parses the
//      .mobileconfig (PKCS#12 PayloadContent+Password + com.apple.vpn.managed
//      IKEv2 payload);
//    - builds an NEVPNProtocolIKEv2 (identityData/identityDataPassword — no
//      Keychain import needed), saves it and starts the tunnel;
//    - exposes the real NEVPNStatus (Connected/Connecting/Disconnected/
//      Disconnecting/Reasserting) + a PT-BR status text and errors;
//    - posts EXBypassVPNStateDidChangeNotification on the main thread.
//
//  The VPN connection state is COMPLETELY independent from the BYPASS API
//  service status ("/bypass/status"): a status failure must not hide it.
//  Simulator: NEVPNManager is not usable -> clear error/Unavailable, no crash.
//
//  GPL-3.0-or-later.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EXBypassVPNState) {
    EXBypassVPNStateUnknown = 0,      // not probed yet / no configuration read
    EXBypassVPNStateDisconnected = 1,
    EXBypassVPNStateConnecting = 2,
    EXBypassVPNStateConnected = 3,
    EXBypassVPNStateDisconnecting = 4,
    EXBypassVPNStateFailed = 5,       // last attempt failed — see lastError
    EXBypassVPNStateReasserting = 6,  // IKEv2 is reconnecting after network loss
    EXBypassVPNStateUnavailable = 7,  // simulator / NEVPNManager not usable here
};

/// Posted on the main thread (object = [EXBypassVPNManager sharedManager]) when
/// state/statusText changes. The manager also observes the real
/// NEVPNStatusDidChangeNotification internally.
extern NSNotificationName const EXBypassVPNStateDidChangeNotification;

@interface EXBypassVPNManager : NSObject

@property (class, readonly, strong) EXBypassVPNManager *sharedManager;

/// Real connection state, mapped from NEVPNManager.connection.status.
@property (nonatomic, readonly) EXBypassVPNState state;
/// YES while the IKEv2 tunnel is Connected or Reasserting.
@property (nonatomic, readonly, getter=isConnected) BOOL connected;
/// YES during Connecting / Disconnecting (a connect/disconnect is in flight).
@property (nonatomic, readonly, getter=isBusy) BOOL busy;
/// Short PT-BR label: "VPN conectada", "Conectando VPN…", "VPN desconectada",
/// "Desconectando VPN…", "Reconectando VPN…", "VPN indisponível neste aparelho",
/// "Falha na VPN", "VPN não configurada".
@property (nonatomic, readonly, copy) NSString *statusText;
/// Last error (download/parse/save/start/entitlement); nil after a success.
@property (nonatomic, copy, readonly, nullable) NSError *lastError;
/// Convenience: lastError.localizedDescription (nil when no error).
@property (nonatomic, readonly, copy, nullable) NSString *lastErrorText;

/// Reloads the VPN configuration/status from NEVPNManager (async; safe in the
/// simulator) and posts EXBypassVPNStateDidChangeNotification if state changes.
/// Call on viewDidAppear / app-active; the manager also listens for
/// NEVPNStatusDidChangeNotification. Alias: refreshStatus.
- (void)refreshState;
- (void)refreshStatus;

/// Downloads {base}/bypass/profile in memory (with X-Bypass-Token when token is
/// non-empty), parses PKCS#12 + IKEv2 payload, saves the NEVPNProtocolIKEv2 and
/// calls startVPNTunnelAndReturnError:. Completion is called on the main thread:
/// success = the tunnel start was accepted (state then follows NEVPNStatus);
/// error = readable NSError (state becomes Failed/Unavailable).
- (void)connectWithBaseURL:(NSString *)baseURL
                     token:(nullable NSString *)token
                completion:(nullable void (^)(BOOL success, NSError *_Nullable error))completion;

/// Calls stopVPNTunnel on the current connection. Completion on the main
/// thread; the button/state follows NEVPNStatusDidChangeNotification.
- (void)disconnectWithCompletion:(nullable void (^)(BOOL success, NSError *_Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
