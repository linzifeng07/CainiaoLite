#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// Shared notifications
static NSNotificationName const CNLiteDidAutoAddPackageNotification = @"CNLiteDidAutoAddPackageNotification";
static NSNotificationName const CNLiteLoginStatusDidChangeNotification = @"CNLiteLoginStatusDidChangeNotification";

// Host notifications verified from binary
static NSNotificationName const CNHostLoginCompletionNotification = @"CNLoginSDKLoginCompletionNotification";
static NSNotificationName const CNHostLogoutCompletionNotification = @"CNLoginSDKLogoutCompletionNotification";
static NSNotificationName const CNHostGLoginStatusNotification = @"CNGLoginStatusNotification";
static NSNotificationName const CNHostUserLoginNotification = @"UserLoginNotification";

// UserDefaults keys
static NSString * const CNLiteAutoImportEnabledKey = @"CNLite.AutoImportEnabled";
static NSString * const CNLiteImportedMailNosKey = @"CNLite.ImportedMailNos";
static NSString * const CNLiteImportHistoryKey = @"CNLite.ImportHistory";

// Send package URL verified from CNBHomeViewController (with standard WindVane fullScreen tab options)
static NSString * const CNLiteSendPackageURL = @"https://page.cainiao.com/mcn/union-post/index.html?disableNav=YES&__webview_options__=fullScreenV2%3DYES%26fullscreen%3DYES%26showStateBar%3DYES&source=app_bar_new#/pages/portal/index";

typedef NS_ENUM(NSInteger, CNLiteLoginMethod) {
    CNLiteLoginMethodAutoUI = 0,       // ALBBLoginCenter interactive login UI (SMS/Pwd/Taobao)
    CNLiteLoginMethodSMS = 1,          // Direct SMS login page (account://login/smsloginpage)
    CNLiteLoginMethodTaobaoSSO = 2,    // Taobao quick SSO login
    CNLiteLoginMethodOneKeyPhone = 3,  // Carrier one-key phone login
    CNLiteLoginMethodAppleID = 4,      // Apple ID login
    CNLiteLoginMethodGuideVC = 5       // Native CNGHomeBeforeLoginViewController
};

// Helper bridge functions to safely query host runtime singletons
FOUNDATION_EXTERN BOOL CNLiteIsUserLoggedIn(void);
FOUNDATION_EXTERN NSString * _Nullable CNLiteCurrentUserNickname(void);
FOUNDATION_EXTERN NSString * _Nullable CNLiteCurrentUserPhone(void);
FOUNDATION_EXTERN NSString * _Nullable CNLiteCurrentUserId(void);
FOUNDATION_EXTERN void CNLiteTriggerLoginWithMethod(CNLiteLoginMethod method, void (^ _Nullable completion)(BOOL success));
FOUNDATION_EXTERN void CNLiteTriggerNativeLogin(void (^ _Nullable completion)(BOOL success));
FOUNDATION_EXTERN void CNLiteTriggerNativeLogout(void);
FOUNDATION_EXTERN UIViewController * _Nullable CNLiteCreateManualAddViewController(void);
FOUNDATION_EXTERN void CNLiteSwitchToTabIndex(NSUInteger index);
FOUNDATION_EXTERN void CNLiteRefreshPackageList(void);
FOUNDATION_EXTERN void CNLiteReloadSendPage(void);

NS_ASSUME_NONNULL_END
