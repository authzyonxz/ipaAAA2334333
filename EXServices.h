//
//  EXServices.h
//  EXTERNAL IOS
//
//  Umbrella header for the EXTERNAL IOS service layer. The UI imports this
//  header (and EXRootController.h for the root factory):
//
//      #import "EXServices.h"
//
//  Quick reference (all completions and notifications run on the main thread):
//
//  Models      EXKeyInfo, EXAssetInfo, EXFunctionInfo, EXAppConfig, EXDeviceInfo
//  Errors      NSError in EXErrorDomain; localizedDescription is PT-BR.
//  Keychain    EXKeychain (key + token; never UserDefaults/NSLog)
//  API         EXAPIClient (https://proxyios.online/api/external/*)
//  Device      EXDeviceInfo.currentDevice
//  Injector    EXInjector (container, assetindexer, backup, wq_write, verify)
//  Session     EXSession.sharedSession — the API the UI should use for state,
//              login, refresh, logout, activate/deactivate and access setup.
//
//  Notifications (main thread):
//      EXSessionDidChangeNotification       state/keyInfo/functions/active/
//                                           warningMessage/isBusy/device changed
//      EXAccessStateDidChangeNotification   accessState/accessTitle/
//                                           accessDetail/needsCarrierSetup changed
//
//  Typical UI flows:
//    Launch:   [EXSession.sharedSession restoreSessionWithCompletion:...]
//              (success=NO with nil error -> show Login)
//    Login:    [EXSession.sharedSession loginWithKey:key completion:...]
//    Refresh:  [EXSession.sharedSession refreshWithCompletion:...]
//    Toggle:   [EXSession.sharedSession activateFunctionWithID:id completion:...]
//              [EXSession.sharedSession deactivateFunctionWithCompletion:...]
//              -> success=YES only after verified write/restore. On NO, show
//                 error.localizedDescription (PT-BR) and reload state.
//    Access:   session.accessState / accessTitle / accessDetail;
//              if session.needsCarrierSetup -> requestCarrierSetupFromViewController:...
//              else prepareAccessWithCompletion:... for retry.
//    Logout:   [EXSession.sharedSession logoutWithCompletion:...]
//    Reconcile warning: if session.warningMessage.length, show it and
//              -clearWarningMessage.
//
//  GPL-3.0-or-later. Base: WQ Files 0.9.75 (kolbicz/WQFiles, GPL-3.0).
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#import "EXModels.h"
#import "EXKeychain.h"
#import "EXDeviceInfo.h"
#import "EXAPIClient.h"
#import "EXInjector.h"
#import "EXSession.h"
