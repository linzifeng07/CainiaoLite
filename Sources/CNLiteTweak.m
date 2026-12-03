#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

#import "CNLiteHeaders.h"
#import "CNLiteGlassUI.h"
#import "CNLiteAutoImporter.h"
#import "CNLiteAccountViewController.h"

static char kCNLiteTabBarTagKey;
static char kCNLiteRootPkgTagKey;
static char kCNLiteRootSendTagKey;
static char kCNLiteGlassStyledKey;
static char kCNLiteAddBtnKey;

#pragma mark - Lazy Host ViewControllers (Ensures All App Launch Initializers Finish First)

@interface CNLitePickupHostViewController : UIViewController
@property (nonatomic, strong, nullable) UIViewController *embeddedPkgVC;
@property (nonatomic, strong, nullable) UIView *loginBanner;
- (void)refreshPackages;
- (void)updateLoginBanner;
@end

@interface CNLiteSendHostViewController : UIViewController
@property (nonatomic, strong, nullable) UIViewController *embeddedWebVC;
@property (nonatomic, strong, nullable) UIButton *reloadGlassButton;
@property (nonatomic, assign) BOOL didRequestInitialLoad;
- (void)reloadSendPage;
@end

#pragma mark - Coordinator & Safe TabBar Delegate

@interface CNLiteCoordinator : NSObject <UITabBarControllerDelegate>
@property (nonatomic, weak, nullable) UITabBarController *tabBarController;
@property (nonatomic, weak, nullable) CNLitePickupHostViewController *pickupHostVC;
@property (nonatomic, weak, nullable) CNLiteSendHostViewController *sendHostVC;
@property (nonatomic, weak, nullable) CNLiteAccountViewController *accountVC;
+ (instancetype)shared;
- (void)handleManualAddTapped;
@end

@implementation CNLiteCoordinator

+ (instancetype)shared {
    static CNLiteCoordinator *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[CNLiteCoordinator alloc] init];
    });
    return inst;
}

- (void)tabBarController:(UITabBarController *)tabBarController didSelectViewController:(UIViewController *)viewController {
    if (tabBarController.selectedIndex == 0) {
        [self.pickupHostVC updateLoginBanner];
    } else if (tabBarController.selectedIndex == 2) {
        [self.accountVC reloadAccountState];
    }
}

- (void)handleManualAddTapped {
    UINavigationController *nav = self.pickupHostVC.navigationController;
    if (!nav) return;
    UIViewController *addVC = CNLiteCreateManualAddViewController();
    if (addVC) {
        addVC.hidesBottomBarWhenPushed = YES;
        [nav pushViewController:addVC animated:YES];
    }
}

@end

#pragma mark - CNLitePickupHostViewController Implementation (Dock Tab 0: 取件)

@implementation CNLitePickupHostViewController

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"取件";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    for (NSNotificationName name in @[
        CNHostLoginCompletionNotification,
        CNHostLogoutCompletionNotification,
        CNHostGLoginStatusNotification,
        CNHostUserLoginNotification,
        CNLiteDidAutoAddPackageNotification,
        CNLiteLoginStatusDidChangeNotification
    ]) {
        [nc addObserver:self selector:@selector(refreshPackages) name:name object:nil];
    }

    // Mount native CNAllPackageListViewController right after launch initializers complete
    dispatch_async(dispatch_get_main_queue(), ^{
        [self mountPackageListIfNeeded];
    });
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    [self mountPackageListIfNeeded];
    [self updateLoginBanner];
}

- (void)mountPackageListIfNeeded {
    if (self.embeddedPkgVC) return;

    Class allPkgCls = NSClassFromString(@"CNAllPackageListViewController");
    if (!allPkgCls) return;

    UIViewController *pkgVC = nil;
    if ([allPkgCls respondsToSelector:@selector(controllerInitedInputData:)]) {
        pkgVC = ((id (*)(id, SEL, id))objc_msgSend)(allPkgCls, @selector(controllerInitedInputData:), nil);
    }
    if (!pkgVC) {
        pkgVC = [[allPkgCls alloc] init];
    }
    if (![pkgVC isKindOfClass:[UIViewController class]]) return;

    objc_setAssociatedObject(pkgVC, &kCNLiteRootPkgTagKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    self.embeddedPkgVC = pkgVC;

    [self addChildViewController:pkgVC];
    pkgVC.view.frame = self.view.bounds;
    pkgVC.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:pkgVC.view];
    [pkgVC didMoveToParentViewController:self];

    [self updateLoginBanner];
}

- (void)refreshPackages {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self mountPackageListIfNeeded];
        [self updateLoginBanner];
        UIViewController *pkgVC = self.embeddedPkgVC;
        if (pkgVC && [pkgVC respondsToSelector:@selector(viewModel)]) {
            id vm = ((id (*)(id, SEL))objc_msgSend)(pkgVC, @selector(viewModel));
            if (vm && [vm respondsToSelector:@selector(refresh)]) {
                ((void (*)(id, SEL))objc_msgSend)(vm, @selector(refresh));
            }
        }
    });
}

- (void)updateLoginBanner {
    if (!self.isViewLoaded) return;
    if (CNLiteIsUserLoggedIn()) {
        self.loginBanner.hidden = YES;
        return;
    }

    if (!self.loginBanner) {
        UIVisualEffectView *card = [CNLiteGlassUI glassEffectViewWithCornerRadius:22.0
                                                                      interactive:YES
                                                                        tintColor:nil];
        card.translatesAutoresizingMaskIntoConstraints = NO;

        UIStackView *vStack = [[UIStackView alloc] init];
        vStack.axis = UILayoutConstraintAxisVertical;
        vStack.alignment = UIStackViewAlignmentCenter;
        vStack.spacing = 12.0;
        vStack.translatesAutoresizingMaskIntoConstraints = NO;

        UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:34.0 weight:UIImageSymbolWeightMedium];
        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"shippingbox.fill" withConfiguration:symCfg]];
        icon.tintColor = UIColor.systemBlueColor;

        UILabel *titleLabel = [[UILabel alloc] init];
        titleLabel.text = @"登录菜鸟查看快递";
        titleLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
        titleLabel.textColor = UIColor.labelColor;

        UILabel *subLabel = [[UILabel alloc] init];
        subLabel.text = @"登录后可同步全部取件包裹并自动添加剪贴板单号";
        subLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
        subLabel.textColor = UIColor.secondaryLabelColor;
        subLabel.textAlignment = NSTextAlignmentCenter;
        subLabel.numberOfLines = 0;

        UIButton *loginBtn = [CNLiteGlassUI glassButtonWithTitle:@"立即登录"
                                                 systemImageName:@"person.crop.circle.badge.checkmark"
                                                       prominent:YES
                                                       tintColor:UIColor.systemBlueColor];
        [loginBtn addTarget:self action:@selector(handleLoginTapped) forControlEvents:UIControlEventTouchUpInside];

        [vStack addArrangedSubview:icon];
        [vStack addArrangedSubview:titleLabel];
        [vStack addArrangedSubview:subLabel];
        [vStack addArrangedSubview:loginBtn];

        [card.contentView addSubview:vStack];
        [NSLayoutConstraint activateConstraints:@[
            [vStack.topAnchor constraintEqualToAnchor:card.contentView.topAnchor constant:20.0],
            [vStack.bottomAnchor constraintEqualToAnchor:card.contentView.bottomAnchor constant:-20.0],
            [vStack.leadingAnchor constraintEqualToAnchor:card.contentView.leadingAnchor constant:20.0],
            [vStack.trailingAnchor constraintEqualToAnchor:card.contentView.trailingAnchor constant:-20.0],
        ]];

        [self.view addSubview:card];
        [NSLayoutConstraint activateConstraints:@[
            [card.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
            [card.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:-20.0],
            [card.widthAnchor constraintLessThanOrEqualToAnchor:self.view.widthAnchor constant:-48.0],
            [card.widthAnchor constraintGreaterThanOrEqualToConstant:260.0],
        ]];
        self.loginBanner = card;
    }

    self.loginBanner.hidden = NO;
    [self.view bringSubviewToFront:self.loginBanner];
}

- (void)handleLoginTapped {
    __weak typeof(self) weakSelf = self;
    CNLiteTriggerNativeLogin(^(BOOL success) {
        [weakSelf updateLoginBanner];
        if (success) {
            [weakSelf refreshPackages];
            CNLiteReloadSendPage();
        }
    });
}

@end

#pragma mark - CNLiteSendHostViewController Implementation (Dock Tab 1: 寄件)

static WKWebView * _Nullable CNLiteFindWKWebView(UIView *rootView) {
    if (!rootView) return nil;
    if ([rootView isKindOfClass:[WKWebView class]]) {
        return (WKWebView *)rootView;
    }
    for (UIView *sub in rootView.subviews) {
        WKWebView *found = CNLiteFindWKWebView(sub);
        if (found) return found;
    }
    return nil;
}

@implementation CNLiteSendHostViewController

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"寄件";
    self.view.backgroundColor = UIColor.systemBackgroundColor;

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    for (NSNotificationName name in @[
        CNHostLoginCompletionNotification,
        CNHostLogoutCompletionNotification,
        CNHostGLoginStatusNotification,
        CNHostUserLoginNotification
    ]) {
        [nc addObserver:self selector:@selector(reloadSendPage) name:name object:nil];
    }

    [self mountSendWebViewIfNeeded];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    [self mountSendWebViewIfNeeded];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self ensureWebPageLoadedIfBlank];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.embeddedWebVC) {
        WKWebView *wk = CNLiteFindWKWebView(self.embeddedWebVC.view);
        if (wk) {
            UIEdgeInsets inset = wk.scrollView.contentInset;
            if (inset.bottom < 92.0) {
                inset.bottom = 92.0;
                wk.scrollView.contentInset = inset;
            }
        }
    }
    if (self.reloadGlassButton) {
        [self.view bringSubviewToFront:self.reloadGlassButton];
    }
}

- (void)mountSendWebViewIfNeeded {
    if (self.embeddedWebVC) return;

    // Ensure WindVane JS bridges are registered before instantiating the WebViewController
    Class baseWebCls = NSClassFromString(@"CNWebViewController");
    if (baseWebCls && [baseWebCls respondsToSelector:@selector(registerWindVane)]) {
        ((void (*)(id, SEL))objc_msgSend)(baseWebCls, @selector(registerWindVane));
    }

    // Use CNNormalWebViewController directly (avoid CNPreloadWebViewController which skips viewDidLoad auto-load)
    Class normalWebCls = NSClassFromString(@"CNNormalWebViewController") ?: baseWebCls;
    UIViewController *webVC = nil;
    if (normalWebCls) {
        id allocated = [normalWebCls alloc];
        if ([allocated respondsToSelector:@selector(initWithUrl:openType:)]) {
            webVC = ((id (*)(id, SEL, id, NSUInteger))objc_msgSend)(allocated, @selector(initWithUrl:openType:), CNLiteSendPackageURL, 1);
        } else {
            webVC = [allocated init];
        }
    }
    if (![webVC isKindOfClass:[UIViewController class]]) return;

    if ([webVC respondsToSelector:@selector(openAutomaticalyLoad)]) {
        ((void (*)(id, SEL))objc_msgSend)(webVC, @selector(openAutomaticalyLoad));
    }
    if ([webVC respondsToSelector:@selector(setDisableShowNavigationBar:)]) {
        ((void (*)(id, SEL, id))objc_msgSend)(webVC, @selector(setDisableShowNavigationBar:), @YES);
    }
    if ([webVC respondsToSelector:@selector(setHiddenFirstLeftBtn:)]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(webVC, @selector(setHiddenFirstLeftBtn:), YES);
    }
    if ([webVC respondsToSelector:@selector(setRefreshOnRelogin:)]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(webVC, @selector(setRefreshOnRelogin:), YES);
    }
    objc_setAssociatedObject(webVC, &kCNLiteRootSendTagKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    self.embeddedWebVC = webVC;
    [self addChildViewController:webVC];
    webVC.view.frame = self.view.bounds;
    webVC.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:webVC.view];
    [webVC didMoveToParentViewController:self];

    // Explicitly kick off page load so it never remains blank
    [self triggerLoadOnEmbeddedWebVC];

    // Subtle floating Liquid Glass reload button in bottom-right above Dock
    if (!self.reloadGlassButton) {
        UIButton *btn = [CNLiteGlassUI glassButtonWithTitle:nil
                                            systemImageName:@"arrow.clockwise"
                                                  prominent:NO
                                                  tintColor:UIColor.systemBlueColor];
        btn.translatesAutoresizingMaskIntoConstraints = NO;
        [btn addTarget:self action:@selector(reloadSendPage) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:btn];
        [NSLayoutConstraint activateConstraints:@[
            [btn.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-16.0],
            [btn.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-16.0],
            [btn.widthAnchor constraintEqualToConstant:40.0],
            [btn.heightAnchor constraintEqualToConstant:40.0],
        ]];
        self.reloadGlassButton = btn;
    }
}

- (void)triggerLoadOnEmbeddedWebVC {
    UIViewController *webVC = self.embeddedWebVC;
    if (!webVC) return;

    self.didRequestInitialLoad = YES;
    if ([webVC respondsToSelector:@selector(loadPageByUrl:)]) {
        ((void (*)(id, SEL, id))objc_msgSend)(webVC, @selector(loadPageByUrl:), CNLiteSendPackageURL);
    } else if ([webVC respondsToSelector:@selector(refreshWeb)]) {
        ((void (*)(id, SEL))objc_msgSend)(webVC, @selector(refreshWeb));
    }

    // Fallback safety check after 0.6s in case WindVane deferred loading
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf ensureWebPageLoadedIfBlank];
    });
}

- (void)ensureWebPageLoadedIfBlank {
    UIViewController *webVC = self.embeddedWebVC;
    if (!webVC) return;

    WKWebView *wk = CNLiteFindWKWebView(webVC.view);
    NSString *currentURL = wk.URL.absoluteString;
    if (wk && (currentURL.length == 0 || [currentURL isEqualToString:@"about:blank"])) {
        if ([webVC respondsToSelector:@selector(loadPageByUrl:)]) {
            ((void (*)(id, SEL, id))objc_msgSend)(webVC, @selector(loadPageByUrl:), CNLiteSendPackageURL);
        }
        // Final fallback directly on WKWebView if WindVane still hasn't started navigation
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSString *afterURL = wk.URL.absoluteString;
            if (!wk.isLoading && (afterURL.length == 0 || [afterURL isEqualToString:@"about:blank"])) {
                NSURL *url = [NSURL URLWithString:CNLiteSendPackageURL];
                if (url) {
                    [wk loadRequest:[NSURLRequest requestWithURL:url]];
                }
            }
        });
    }
}

- (void)reloadSendPage {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.embeddedWebVC) {
            [self mountSendWebViewIfNeeded];
            return;
        }
        if ([self.embeddedWebVC respondsToSelector:@selector(refreshWeb)]) {
            ((void (*)(id, SEL))objc_msgSend)(self.embeddedWebVC, @selector(refreshWeb));
        } else {
            [self triggerLoadOnEmbeddedWebVC];
        }
    });
}

@end

#pragma mark - Shared Host Runtime Bridge Functions

BOOL CNLiteIsUserLoggedIn(void) {
    Class accCls = NSClassFromString(@"CNAccountService");
    if (accCls && [accCls respondsToSelector:@selector(shareInstance)]) {
        id service = ((id (*)(id, SEL))objc_msgSend)(accCls, @selector(shareInstance));
        if (service && [service respondsToSelector:@selector(hasLogin)]) {
            if (((BOOL (*)(id, SEL))objc_msgSend)(service, @selector(hasLogin))) {
                return YES;
            }
        }
    }
    Class albbCenterCls = NSClassFromString(@"ALBBLoginCenter");
    if (albbCenterCls && [albbCenterCls respondsToSelector:@selector(sharedInstance)]) {
        id center = ((id (*)(id, SEL))objc_msgSend)(albbCenterCls, @selector(sharedInstance));
        if (center && [center respondsToSelector:@selector(isValidLogin)]) {
            if (((BOOL (*)(id, SEL))objc_msgSend)(center, @selector(isValidLogin))) {
                return YES;
            }
        }
    }
    Class obsCls = NSClassFromString(@"CNLoginStatusObserver");
    if (obsCls && [obsCls respondsToSelector:@selector(isLoggedIn)]) {
        return ((BOOL (*)(id, SEL))objc_msgSend)(obsCls, @selector(isLoggedIn));
    }
    return NO;
}

NSString * _Nullable CNLiteCurrentUserNickname(void) {
    Class accCls = NSClassFromString(@"CNAccountService");
    if (accCls && [accCls respondsToSelector:@selector(shareInstance)]) {
        id service = ((id (*)(id, SEL))objc_msgSend)(accCls, @selector(shareInstance));
        if (service && [service respondsToSelector:@selector(nickName)]) {
            NSString *nick = ((id (*)(id, SEL))objc_msgSend)(service, @selector(nickName));
            if ([nick isKindOfClass:[NSString class]] && nick.length > 0) {
                return nick;
            }
        }
    }
    Class albbCls = NSClassFromString(@"ALBBAccountLogin");
    if (albbCls && [albbCls respondsToSelector:@selector(sharedInstance)]) {
        id albb = ((id (*)(id, SEL))objc_msgSend)(albbCls, @selector(sharedInstance));
        if (albb && [albb respondsToSelector:@selector(getUserDisplayNick)]) {
            NSString *nick = ((id (*)(id, SEL))objc_msgSend)(albb, @selector(getUserDisplayNick));
            if ([nick isKindOfClass:[NSString class]] && nick.length > 0) {
                return nick;
            }
        }
        if (albb && [albb respondsToSelector:@selector(getUserNick)]) {
            NSString *nick = ((id (*)(id, SEL))objc_msgSend)(albb, @selector(getUserNick));
            if ([nick isKindOfClass:[NSString class]] && nick.length > 0) {
                return nick;
            }
        }
    }
    return nil;
}

NSString * _Nullable CNLiteCurrentUserPhone(void) {
    Class albbCls = NSClassFromString(@"ALBBAccountLogin");
    if (albbCls && [albbCls respondsToSelector:@selector(sharedInstance)]) {
        id albb = ((id (*)(id, SEL))objc_msgSend)(albbCls, @selector(sharedInstance));
        if (albb && [albb respondsToSelector:@selector(getUserLoginPhone)]) {
            NSString *phone = ((id (*)(id, SEL))objc_msgSend)(albb, @selector(getUserLoginPhone));
            if ([phone isKindOfClass:[NSString class]] && phone.length > 0) {
                return phone;
            }
        }
    }
    return nil;
}

NSString * _Nullable CNLiteCurrentUserId(void) {
    Class accCls = NSClassFromString(@"CNAccountService");
    if (accCls && [accCls respondsToSelector:@selector(shareInstance)]) {
        id service = ((id (*)(id, SEL))objc_msgSend)(accCls, @selector(shareInstance));
        if (service && [service respondsToSelector:@selector(userId)]) {
            NSString *uid = ((id (*)(id, SEL))objc_msgSend)(service, @selector(userId));
            if ([uid isKindOfClass:[NSString class]] && uid.length > 0) {
                return uid;
            }
        }
    }
    Class albbCls = NSClassFromString(@"ALBBAccountLogin");
    if (albbCls && [albbCls respondsToSelector:@selector(sharedInstance)]) {
        id albb = ((id (*)(id, SEL))objc_msgSend)(albbCls, @selector(sharedInstance));
        if (albb && [albb respondsToSelector:@selector(getUserId)]) {
            NSString *uid = ((id (*)(id, SEL))objc_msgSend)(albb, @selector(getUserId));
            if ([uid isKindOfClass:[NSString class]] && uid.length > 0) {
                return uid;
            }
        }
    }
    return nil;
}

static void CNLitePresentBeforeLoginGuideVC(void) {
    Class beforeLoginCls = NSClassFromString(@"CNGHomeBeforeLoginViewController");
    UIViewController *root = [CNLiteGlassUI activeKeyWindow].rootViewController;
    if (!beforeLoginCls || !root) return;

    UIViewController *vc = [[beforeLoginCls alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    while (root.presentedViewController) {
        root = root.presentedViewController;
    }
    [root presentViewController:nav animated:YES completion:nil];
}

void CNLiteTriggerLoginWithMethod(CNLiteLoginMethod method, void (^ _Nullable completion)(BOOL success)) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (method == CNLiteLoginMethodGuideVC) {
            CNLitePresentBeforeLoginGuideVC();
            return;
        }

        Class barrierCls = NSClassFromString(@"CNLoginBarrier");
        id barrier = (barrierCls && [barrierCls respondsToSelector:@selector(shareInstance)])
            ? ((id (*)(id, SEL))objc_msgSend)(barrierCls, @selector(shareInstance))
            : nil;

        if (method == CNLiteLoginMethodSMS) {
            if (barrier && [barrier respondsToSelector:@selector(accountLoginWithResultBlock:)]) {
                ((void (*)(id, SEL, id))objc_msgSend)(barrier, @selector(accountLoginWithResultBlock:), nil);
                return;
            }
        } else if (method == CNLiteLoginMethodTaobaoSSO) {
            if (barrier && [barrier respondsToSelector:@selector(taobaoQuickLoginResultBlock:)]) {
                ((void (*)(id, SEL, id))objc_msgSend)(barrier, @selector(taobaoQuickLoginResultBlock:), nil);
                return;
            }
        } else if (method == CNLiteLoginMethodOneKeyPhone) {
            if (barrier && [barrier respondsToSelector:@selector(phoneNumQuickLoginWithResultBlock:)]) {
                ((void (*)(id, SEL, id))objc_msgSend)(barrier, @selector(phoneNumQuickLoginWithResultBlock:), nil);
                return;
            }
        } else if (method == CNLiteLoginMethodAppleID) {
            if (barrier && [barrier respondsToSelector:@selector(appleidLoginWithResultBlock:)]) {
                ((void (*)(id, SEL, id))objc_msgSend)(barrier, @selector(appleidLoginWithResultBlock:), nil);
                return;
            }
        }

        // Primary consumer interactive login: ALBBLoginCenter (loginOption = 0 => manual UI allowed!)
        Class centerCls = NSClassFromString(@"ALBBLoginCenter");
        if (centerCls && [centerCls respondsToSelector:@selector(sharedInstance)]) {
            id center = ((id (*)(id, SEL))objc_msgSend)(centerCls, @selector(sharedInstance));
            SEL loginSel = @selector(loginWithLoginOption:completionHandler:cancelationHandler:);
            if (center && [center respondsToSelector:loginSel]) {
                if ([center respondsToSelector:@selector(isProcessingLogin)] &&
                    ((BOOL (*)(id, SEL))objc_msgSend)(center, @selector(isProcessingLogin))) {
                    if ([center respondsToSelector:@selector(forceChangeIsLoginingToFalse)]) {
                        ((void (*)(id, SEL))objc_msgSend)(center, @selector(forceChangeIsLoginingToFalse));
                    }
                }
                // Verified ABI from 0x105a476f8: v20@?0B8@"NSDictionary"12
                void (^onComplete)(BOOL, NSDictionary *) = ^(BOOL isSuccess, NSDictionary *info) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [[NSNotificationCenter defaultCenter] postNotificationName:CNLiteLoginStatusDidChangeNotification object:nil];
                        BOOL ok = isSuccess || CNLiteIsUserLoggedIn();
                        if (completion) {
                            completion(ok);
                        }
                    });
                };
                void (^onCancel)(void) = ^{
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (completion) {
                            completion(CNLiteIsUserLoggedIn());
                        }
                    });
                };
                ((void (*)(id, SEL, int, id, id))objc_msgSend)(center, loginSel, 0, onComplete, onCancel);
                return;
            }
        }

        // Secondary fallback: SMS login page via CNLoginBarrier
        if (barrier && [barrier respondsToSelector:@selector(accountLoginWithResultBlock:)]) {
            ((void (*)(id, SEL, id))objc_msgSend)(barrier, @selector(accountLoginWithResultBlock:), nil);
            return;
        }

        // Tertiary fallback: native before-login guide controller
        CNLitePresentBeforeLoginGuideVC();
    });
}

void CNLiteTriggerNativeLogin(void (^ _Nullable completion)(BOOL success)) {
    CNLiteTriggerLoginWithMethod(CNLiteLoginMethodAutoUI, completion);
}

void CNLiteTriggerNativeLogout(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        Class accCls = NSClassFromString(@"CNAccountService");
        if (accCls && [accCls respondsToSelector:@selector(shareInstance)]) {
            id svc = ((id (*)(id, SEL))objc_msgSend)(accCls, @selector(shareInstance));
            if (svc && [svc respondsToSelector:@selector(loginOut)]) {
                ((void (*)(id, SEL))objc_msgSend)(svc, @selector(loginOut));
            }
        }
        Class centerCls = NSClassFromString(@"ALBBLoginCenter");
        if (centerCls && [centerCls respondsToSelector:@selector(sharedInstance)]) {
            id center = ((id (*)(id, SEL))objc_msgSend)(centerCls, @selector(sharedInstance));
            if (center && [center respondsToSelector:@selector(logout)]) {
                ((void (*)(id, SEL))objc_msgSend)(center, @selector(logout));
            }
        }
        [[NSNotificationCenter defaultCenter] postNotificationName:CNLiteLoginStatusDidChangeNotification object:nil];
    });
}

UIViewController * _Nullable CNLiteCreateManualAddViewController(void) {
    Class addCls = NSClassFromString(@"CNGMailAddViewController");
    if (!addCls) return nil;
    if ([addCls respondsToSelector:@selector(controllerInitedInputData:)]) {
        id vc = ((id (*)(id, SEL, id))objc_msgSend)(addCls, @selector(controllerInitedInputData:), nil);
        if ([vc isKindOfClass:[UIViewController class]]) {
            return (UIViewController *)vc;
        }
    }
    id vc = [[addCls alloc] init];
    return [vc isKindOfClass:[UIViewController class]] ? (UIViewController *)vc : nil;
}

void CNLiteSwitchToTabIndex(NSUInteger index) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UITabBarController *tab = [CNLiteCoordinator shared].tabBarController;
        if (tab && index < tab.viewControllers.count) {
            tab.selectedIndex = index;
        }
    });
}

void CNLiteRefreshPackageList(void) {
    [[CNLiteCoordinator shared].pickupHostVC refreshPackages];
}

void CNLiteReloadSendPage(void) {
    [[CNLiteCoordinator shared].sendHostVC reloadSendPage];
}

#pragma mark - Swizzling Helpers

static BOOL CNLiteReturnEncodingMatches(const char *encoding, char expectedRet) {
    if (expectedRet == '\0' || !encoding || encoding[0] == '\0') return YES;
    char actualRet = encoding[0];
    if (actualRet == expectedRet) return YES;
    if (expectedRet == '@' && actualRet == '#') return YES;
    if (expectedRet == 'B' && actualRet == 'c') return YES;
    if (expectedRet == 'q' && (actualRet == 'Q' || actualRet == 'l' || actualRet == 'i')) return YES;
    return NO;
}

static void CNLiteSwizzleInstanceChecked(Class cls, SEL sel, char expectedRet, IMP newImp, IMP *outOrigImp) {
    if (!cls) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    const char *encoding = method_getTypeEncoding(m);
    if (!CNLiteReturnEncodingMatches(encoding, expectedRet)) return;
    IMP orig = method_getImplementation(m);
    if (outOrigImp) *outOrigImp = orig;
    if (!class_addMethod(cls, sel, newImp, encoding)) {
        method_setImplementation(m, newImp);
    }
}

static void CNLiteSwizzleClassChecked(Class cls, SEL sel, char expectedRet, IMP newImp, IMP *outOrigImp) {
    if (!cls) return;
    Class meta = object_getClass(cls);
    CNLiteSwizzleInstanceChecked(meta, sel, expectedRet, newImp, outOrigImp);
}

static void CNLiteSwizzleInstance(Class cls, SEL sel, IMP newImp, IMP *outOrigImp) {
    CNLiteSwizzleInstanceChecked(cls, sel, '\0', newImp, outOrigImp);
}

static void CNLiteHideAdViewClass(Class cls) {
    if (!cls) return;
    SEL sel = @selector(didMoveToSuperview);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    const char *encoding = method_getTypeEncoding(m);
    if (!CNLiteReturnEncodingMatches(encoding, 'v')) return;
    Class superCls = class_getSuperclass(cls);
    BOOL ownedByCls = (class_getInstanceMethod(superCls, sel) != m);
    IMP origImp = method_getImplementation(m);
    IMP newImp = imp_implementationWithBlock(^(UIView *selfView) {
        if (ownedByCls && origImp) {
            ((void (*)(id, SEL))origImp)(selfView, sel);
        } else if (superCls) {
            struct objc_super sup = { selfView, superCls };
            ((void (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, sel);
        }
        selfView.hidden = YES;
        selfView.alpha = 0.0;
        selfView.userInteractionEnabled = NO;
    });
    if (!class_addMethod(cls, sel, newImp, encoding)) {
        method_setImplementation(m, newImp);
    }
}

static void CNLiteInstallDetailAdBlockersOnce(void);

#pragma mark - 1. Root TabBar Builder (Dock: 取件 · 寄件 · 我的)

static id (*orig_createTabBarControllerWith)(id, SEL, id) = NULL;
static void (*orig_tabBarSetDelegate)(id, SEL, id) = NULL;
static void (*orig_tabBarAddSubview)(id, SEL, UIView *) = NULL;
static void (*orig_tabBarGroupDidMoveToSuperview)(id, SEL) = NULL;
static void (*orig_tabBarGroupLayoutSubviews)(id, SEL) = NULL;

static UINavigationController *CNLiteWrapInNav(id navigator, UIViewController *vc) {
    if (navigator && [navigator respondsToSelector:@selector(createNavigationControllerWith:)]) {
        id nav = ((id (*)(id, SEL, id))objc_msgSend)(navigator, @selector(createNavigationControllerWith:), vc);
        if ([nav isKindOfClass:[UINavigationController class]]) {
            return (UINavigationController *)nav;
        }
    }
    return [[UINavigationController alloc] initWithRootViewController:vc];
}

static id hook_createTabBarControllerWith(id self, SEL _cmd, id originalArg) {
    // Install logistics detail ad-blockers lazily after UIApplicationMain has initialized
    CNLiteInstallDetailAdBlockersOnce();

    // Dock Tab 0: 取件
    CNLitePickupHostViewController *pickupHost = [[CNLitePickupHostViewController alloc] init];
    UINavigationController *pickupNav = CNLiteWrapInNav(self, pickupHost);
    pickupNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"取件"
                                                         image:[UIImage systemImageNamed:@"shippingbox"]
                                                 selectedImage:[UIImage systemImageNamed:@"shippingbox.fill"]];

    // Dock Tab 1: 寄件
    CNLiteSendHostViewController *sendHost = [[CNLiteSendHostViewController alloc] init];
    UINavigationController *sendNav = CNLiteWrapInNav(self, sendHost);
    sendNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"寄件"
                                                       image:[UIImage systemImageNamed:@"paperplane"]
                                               selectedImage:[UIImage systemImageNamed:@"paperplane.fill"]];

    // Dock Tab 2: 我的
    CNLiteAccountViewController *accountVC = [[CNLiteAccountViewController alloc] init];
    UINavigationController *accountNav = CNLiteWrapInNav(self, accountVC);
    accountNav.navigationBar.prefersLargeTitles = YES;
    accountNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"我的"
                                                          image:[UIImage systemImageNamed:@"person.crop.circle"]
                                                  selectedImage:[UIImage systemImageNamed:@"person.crop.circle.fill"]];

    // Pure native UITabBarController -> Native iOS 26 Liquid Glass floating Dock
    UITabBarController *tabBarVC = [[UITabBarController alloc] init];
    objc_setAssociatedObject(tabBarVC, &kCNLiteTabBarTagKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    tabBarVC.viewControllers = @[pickupNav, sendNav, accountNav];
    tabBarVC.selectedIndex = 0;

    tabBarVC.tabBar.hidden = NO;
    tabBarVC.tabBar.translucent = YES;
    tabBarVC.tabBar.tintColor = UIColor.systemBlueColor;
    if (@available(iOS 26.0, *)) {
        tabBarVC.tabBar.backgroundImage = nil;
        tabBarVC.tabBar.shadowImage = nil;
    }

    CNLiteCoordinator *coord = [CNLiteCoordinator shared];
    coord.tabBarController = tabBarVC;
    coord.pickupHostVC = pickupHost;
    coord.sendHostVC = sendHost;
    coord.accountVC = accountVC;

    if (orig_tabBarSetDelegate) {
        orig_tabBarSetDelegate(tabBarVC, @selector(setDelegate:), coord);
    } else {
        tabBarVC.delegate = coord;
    }

    return tabBarVC;
}

static void hook_tabBarSetDelegate(UITabBarController *self, SEL _cmd, id delegate) {
    if (objc_getAssociatedObject(self, &kCNLiteTabBarTagKey)) {
        if (delegate != [CNLiteCoordinator shared]) {
            if (orig_tabBarSetDelegate) {
                orig_tabBarSetDelegate(self, _cmd, [CNLiteCoordinator shared]);
            }
            return;
        }
    }
    if (orig_tabBarSetDelegate) {
        orig_tabBarSetDelegate(self, _cmd, delegate);
    }
}

static void hook_tabBarAddSubview(UITabBar *self, SEL _cmd, UIView *view) {
    Class groupCls = NSClassFromString(@"CNBTabBarGroupView");
    if (groupCls && [view isKindOfClass:groupCls]) {
        view.hidden = YES;
        view.alpha = 0.0;
        view.userInteractionEnabled = NO;
        return;
    }
    if (orig_tabBarAddSubview) {
        orig_tabBarAddSubview(self, _cmd, view);
    }
}

static void hook_tabBarGroupDidMoveToSuperview(UIView *self, SEL _cmd) {
    if (orig_tabBarGroupDidMoveToSuperview) {
        orig_tabBarGroupDidMoveToSuperview(self, _cmd);
    }
    self.hidden = YES;
    self.alpha = 0.0;
    self.userInteractionEnabled = NO;
    if (self.superview) {
        [self removeFromSuperview];
    }
}

static void hook_tabBarGroupLayoutSubviews(UIView *self, SEL _cmd) {
    if (orig_tabBarGroupLayoutSubviews) {
        orig_tabBarGroupLayoutSubviews(self, _cmd);
    }
    self.hidden = YES;
    self.alpha = 0.0;
    self.userInteractionEnabled = NO;
}

#pragma mark - 2. CNAllPackageListViewController Liquid Glass Adaptation (Inside 取件 Tab)

static void (*orig_allPkgViewDidLoad)(id, SEL) = NULL;
static void (*orig_allPkgViewWillAppear)(id, SEL, BOOL) = NULL;
static void (*orig_allPkgViewDidLayoutSubviews)(id, SEL) = NULL;

static void CNLiteStyleAllPackageVC(UIViewController *vc) {
    if (!objc_getAssociatedObject(vc, &kCNLiteRootPkgTagKey)) return;

    // 1. Repurpose left backButton slot into a Liquid Glass "+" manual tracking-add button
    UIButton *backBtn = [vc respondsToSelector:@selector(backButton)]
        ? ((id (*)(id, SEL))objc_msgSend)(vc, @selector(backButton))
        : nil;
    UIView *host = backBtn.superview;
    if (host && !objc_getAssociatedObject(vc, &kCNLiteAddBtnKey)) {
        backBtn.hidden = YES;
        backBtn.userInteractionEnabled = NO;

        UIButton *addBtn = [CNLiteGlassUI glassButtonWithTitle:nil
                                               systemImageName:@"plus"
                                                     prominent:NO
                                                     tintColor:UIColor.systemBlueColor];
        addBtn.translatesAutoresizingMaskIntoConstraints = NO;
        [addBtn addTarget:[CNLiteCoordinator shared]
                   action:@selector(handleManualAddTapped)
         forControlEvents:UIControlEventTouchUpInside];

        [host addSubview:addBtn];
        [NSLayoutConstraint activateConstraints:@[
            [addBtn.centerXAnchor constraintEqualToAnchor:backBtn.centerXAnchor constant:4.0],
            [addBtn.centerYAnchor constraintEqualToAnchor:backBtn.centerYAnchor],
            [addBtn.widthAnchor constraintEqualToConstant:36.0],
            [addBtn.heightAnchor constraintEqualToConstant:36.0],
        ]];
        objc_setAssociatedObject(vc, &kCNLiteAddBtnKey, addBtn, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    // 2. Apply iOS 26 Liquid Glass styling to top search bar & clean header
    if (!objc_getAssociatedObject(vc, &kCNLiteGlassStyledKey)) {
        objc_setAssociatedObject(vc, &kCNLiteGlassStyledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        UIView *topNavView = [vc respondsToSelector:@selector(topNavView)]
            ? ((id (*)(id, SEL))objc_msgSend)(vc, @selector(topNavView))
            : nil;
        UIView *lineView = [vc respondsToSelector:@selector(lineView)]
            ? ((id (*)(id, SEL))objc_msgSend)(vc, @selector(lineView))
            : nil;
        UIView *searchView = [vc respondsToSelector:@selector(searchView)]
            ? ((id (*)(id, SEL))objc_msgSend)(vc, @selector(searchView))
            : nil;

        if (lineView) {
            lineView.hidden = YES;
        }
        if (topNavView) {
            topNavView.backgroundColor = UIColor.clearColor;
            UIVisualEffectView *headerGlass = [CNLiteGlassUI glassEffectViewWithCornerRadius:0.0
                                                                                 interactive:NO
                                                                                   tintColor:nil];
            headerGlass.translatesAutoresizingMaskIntoConstraints = NO;
            [topNavView insertSubview:headerGlass atIndex:0];
            [NSLayoutConstraint activateConstraints:@[
                [headerGlass.topAnchor constraintEqualToAnchor:topNavView.topAnchor],
                [headerGlass.bottomAnchor constraintEqualToAnchor:topNavView.bottomAnchor],
                [headerGlass.leadingAnchor constraintEqualToAnchor:topNavView.leadingAnchor],
                [headerGlass.trailingAnchor constraintEqualToAnchor:topNavView.trailingAnchor],
            ]];
        }
        if (searchView) {
            searchView.backgroundColor = UIColor.clearColor;
            searchView.clipsToBounds = YES;
            searchView.layer.cornerRadius = 18.0;
            UIVisualEffectView *searchGlass = [CNLiteGlassUI glassEffectViewWithCornerRadius:18.0
                                                                                 interactive:YES
                                                                                   tintColor:nil];
            searchGlass.userInteractionEnabled = NO;
            searchGlass.translatesAutoresizingMaskIntoConstraints = NO;
            [searchView insertSubview:searchGlass atIndex:0];
            [NSLayoutConstraint activateConstraints:@[
                [searchGlass.topAnchor constraintEqualToAnchor:searchView.topAnchor],
                [searchGlass.bottomAnchor constraintEqualToAnchor:searchView.bottomAnchor],
                [searchGlass.leadingAnchor constraintEqualToAnchor:searchView.leadingAnchor],
                [searchGlass.trailingAnchor constraintEqualToAnchor:searchView.trailingAnchor],
            ]];
        }
    }
}

static void hook_allPkgViewDidLoad(UIViewController *self, SEL _cmd) {
    if (orig_allPkgViewDidLoad) {
        orig_allPkgViewDidLoad(self, _cmd);
    }
    CNLiteStyleAllPackageVC(self);
}

static void hook_allPkgViewWillAppear(UIViewController *self, SEL _cmd, BOOL animated) {
    if (orig_allPkgViewWillAppear) {
        orig_allPkgViewWillAppear(self, _cmd, animated);
    }
    CNLiteStyleAllPackageVC(self);
}

static void hook_allPkgViewDidLayoutSubviews(UIViewController *self, SEL _cmd) {
    if (orig_allPkgViewDidLayoutSubviews) {
        orig_allPkgViewDidLayoutSubviews(self, _cmd);
    }
    if (!objc_getAssociatedObject(self, &kCNLiteRootPkgTagKey)) return;
    // The host can attach its back button after viewWillAppear.
    if (!objc_getAssociatedObject(self, &kCNLiteAddBtnKey)) {
        CNLiteStyleAllPackageVC(self);
    }

    if ([self respondsToSelector:@selector(tableView)]) {
        UITableView *tv = ((id (*)(id, SEL))objc_msgSend)(self, @selector(tableView));
        if ([tv isKindOfClass:[UITableView class]]) {
            UIEdgeInsets inset = tv.contentInset;
            if (inset.bottom < 104.0) {
                inset.bottom = 104.0;
                tv.contentInset = inset;
                UIEdgeInsets ind = tv.verticalScrollIndicatorInsets;
                ind.bottom = 104.0;
                tv.verticalScrollIndicatorInsets = ind;
            }
        }
    }
}

#pragma mark - 3. Skip CNNavigationBarHandler for Our Custom Host/Account VCs

static void (*orig_navHandlerViewDidLoad)(id, SEL, UIViewController *) = NULL;
static void (*orig_navHandlerViewWillAppear)(id, SEL, BOOL, UIViewController *) = NULL;
static void (*orig_navHandlerInitStyle)(id, SEL, UIViewController *) = NULL;

static BOOL CNLiteShouldSkipNavHandler(UIViewController *vc) {
    return [vc isKindOfClass:[CNLiteAccountViewController class]] ||
           [vc isKindOfClass:[CNLitePickupHostViewController class]] ||
           [vc isKindOfClass:[CNLiteSendHostViewController class]];
}

static void hook_navHandlerViewDidLoad(id self, SEL _cmd, UIViewController *vc) {
    if (CNLiteShouldSkipNavHandler(vc)) return;
    if (orig_navHandlerViewDidLoad) orig_navHandlerViewDidLoad(self, _cmd, vc);
}

static void hook_navHandlerViewWillAppear(id self, SEL _cmd, BOOL animated, UIViewController *vc) {
    if (CNLiteShouldSkipNavHandler(vc)) return;
    if (orig_navHandlerViewWillAppear) orig_navHandlerViewWillAppear(self, _cmd, animated, vc);
}

static void hook_navHandlerInitStyle(id self, SEL _cmd, UIViewController *vc) {
    if (CNLiteShouldSkipNavHandler(vc)) return;
    if (orig_navHandlerInitStyle) orig_navHandlerInitStyle(self, _cmd, vc);
}

#pragma mark - 4. Ad / Splash / Popup / Built-in Pasteboard Dialog Suppression

static BOOL hook_returnNO(id self, SEL _cmd) { return NO; }
static BOOL hook_returnNO1(id self, SEL _cmd, id a) { return NO; }
static BOOL hook_returnYES(id self, SEL _cmd) { return YES; }
static id hook_returnNil0(id self, SEL _cmd) { return nil; }
static id hook_returnNil1(id self, SEL _cmd, id a) { return nil; }
static id hook_returnNil6(id self, SEL _cmd, id a, id b, id c, id d, BOOL e, id f) { return nil; }
static NSArray *hook_returnEmptyArray0(id self, SEL _cmd) { return @[]; }
static NSInteger hook_returnZeroInt0(id self, SEL _cmd) { return 0; }
static NSInteger hook_returnZeroInt1(id self, SEL _cmd, id a) { return 0; }
static double hook_returnZeroDouble0(id self, SEL _cmd) { return 0.0; }
static double hook_returnZeroDouble2(id self, SEL _cmd, double w, id cellModel) { return 0.0; }
static void hook_noop0(id self, SEL _cmd) {}
static void hook_noop1(id self, SEL _cmd, id a) {}
static void hook_noop2(id self, SEL _cmd, id a, id b) {}
static void hook_noop3(id self, SEL _cmd, id a, id b, id c) {}
static void hook_noop4(id self, SEL _cmd, id a, id b, id c, id d) {}
static void hook_noop5(id self, SEL _cmd, id a, id b, id c, id d, id e) {}
static void hook_noop6Obj(id self, SEL _cmd, id a, id b, id c, id d, id e, id f) {}
static void hook_noop1Bool(id self, SEL _cmd, BOOL b) {}
static void hook_noop1UInt(id self, SEL _cmd, NSUInteger u) {}

static BOOL (*orig_homeLaunchCanHook)(id, SEL, UIViewController *) = NULL;
static BOOL hook_homeLaunchCanHook(id self, SEL _cmd, UIViewController *vc) {
    if (vc && ([vc isKindOfClass:[CNLitePickupHostViewController class]] ||
               objc_getAssociatedObject(vc, &kCNLiteRootPkgTagKey))) {
        return YES;
    }
    return orig_homeLaunchCanHook ? orig_homeLaunchCanHook(self, _cmd, vc) : NO;
}

#pragma mark - 5. Deferred Logistics Detail Ad Blockers (Installed Post-Launch)

static void CNLiteInstallDetailAdBlockersOnce(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // 5a. Logistics Detail Ad Service layer (every hook return-type checked at runtime)
        Class ldAdsSvc = NSClassFromString(@"CNLDAdsService");
        CNLiteSwizzleInstanceChecked(ldAdsSvc, @selector(fetchAdsWithSceneId:parameters:), 'v', (IMP)hook_noop2, NULL);
        CNLiteSwizzleInstanceChecked(ldAdsSvc, @selector(fetchAdsWithPitId:materialItemClass:completionBlock:), 'v', (IMP)hook_noop3, NULL);
        CNLiteSwizzleInstanceChecked(ldAdsSvc, @selector(fetchAdsWithPitId:materialItemClass:parameters:completionBlock:), 'v', (IMP)hook_noop4, NULL);
        CNLiteSwizzleInstanceChecked(ldAdsSvc, @selector(fetchAdsWithPitId:materialItemClass:parameters:extraParameters:completionBlock:), 'v', (IMP)hook_noop5, NULL);
        CNLiteSwizzleInstanceChecked(ldAdsSvc, @selector(fetchAdsWithPitId:materialItemClass:parameters:extraParameters:shouldCache:completionBlock:), '@', (IMP)hook_returnNil6, NULL);
        CNLiteSwizzleInstanceChecked(ldAdsSvc, @selector(syncQueryAdsWithPitId:), '@', (IMP)hook_returnNil1, NULL);
        CNLiteSwizzleInstanceChecked(ldAdsSvc, @selector(asyncQueryAdsWithPitId:dataChangeCallback:), 'v', (IMP)hook_noop2, NULL);
        CNLiteSwizzleInstanceChecked(ldAdsSvc, @selector(asyncQueryAdsWithPitId:materialItemClass:resultCallback:), 'v', (IMP)hook_noop3, NULL);
        CNLiteSwizzleInstanceChecked(ldAdsSvc, @selector(asyncQueryAdsWithPitId:materialItemClass:dataChangeCallback:), 'v', (IMP)hook_noop3, NULL);
        CNLiteSwizzleInstanceChecked(ldAdsSvc, @selector(asyncQueryAdsWithPitTypeName:materialItemClass:dataChangeCallback:), 'v', (IMP)hook_noop3, NULL);
        CNLiteSwizzleInstanceChecked(ldAdsSvc, @selector(queryAdsWithBatchPitIdMaterialItemClassDict:dataChangeCallback:), 'v', (IMP)hook_noop2, NULL);
        CNLiteSwizzleInstanceChecked(ldAdsSvc, @selector(firstMaterialItemWithPitTypeName:), '@', (IMP)hook_returnNil1, NULL);
        CNLiteSwizzleInstanceChecked(ldAdsSvc, @selector(firstMaterialItemWithPitId:), '@', (IMP)hook_returnNil1, NULL);

        Class ldAdHybrid = NSClassFromString(@"CNLDAdServerHybridAPI");
        CNLiteSwizzleInstanceChecked(ldAdHybrid, @selector(syncQueryAdsWithPitId:), '@', (IMP)hook_returnNil1, NULL);
        CNLiteSwizzleInstanceChecked(ldAdHybrid, @selector(ayncQueryAdsWithPitId:responseCallback:viewController:), 'v', (IMP)hook_noop3, NULL);

        // 5b. Logistics Detail middle banner ad ("每日提现无门槛红包") & floating/popup ads
        CNLiteSwizzleInstanceChecked(NSClassFromString(@"CNNewLDManager"), @selector(fetchAdData), 'v', (IMP)hook_noop0, NULL);

        Class newLDContent = NSClassFromString(@"CNNewLDTemplateContentView");
        CNLiteSwizzleInstanceChecked(newLDContent, @selector(fetchAdsWithItem:), 'v', (IMP)hook_noop1, NULL);
        CNLiteSwizzleInstanceChecked(newLDContent, @selector(queryAdsInTableView), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(newLDContent, @selector(updateAdData:), 'v', (IMP)hook_noop1, NULL);
        CNLiteSwizzleInstanceChecked(newLDContent, @selector(queryAdsInFloatView), 'v', (IMP)hook_noop0, NULL);

        Class oldLDContent = NSClassFromString(@"CNLogisticsDetailTemplateContentView");
        CNLiteSwizzleInstanceChecked(oldLDContent, @selector(queryAdsFetchData), 'v', (IMP)hook_noop0, NULL);

        Class oldLDVM = NSClassFromString(@"CNLogisticsDetailTemplateContentViewModel");
        CNLiteSwizzleInstanceChecked(oldLDVM, @selector(fetchAdsWithItem:), 'v', (IMP)hook_noop1, NULL);
        CNLiteSwizzleInstanceChecked(oldLDVM, @selector(queryAdsInTableView), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(oldLDVM, @selector(queryAdsInMap), 'v', (IMP)hook_noop0, NULL);

        for (NSString *vmName in @[@"CNNewLDTemplateContentViewModel", @"CNLDTemplateViewModel"]) {
            Class cls = NSClassFromString(vmName);
            CNLiteSwizzleInstanceChecked(cls, @selector(updateBannerDTO:), 'v', (IMP)hook_noop1, NULL);
        }

        // Collapse banner card models safely to 0 rows & 0 height (without returning nil to array callers)
        for (NSString *bannerCardName in @[@"CNLogisticsDetailBannerCardModel", @"CNLDBannerCardViewModel"]) {
            Class cls = NSClassFromString(bannerCardName);
            CNLiteSwizzleInstanceChecked(cls, @selector(setBannerDTO:), 'v', (IMP)hook_noop1, NULL);
            CNLiteSwizzleInstanceChecked(cls, @selector(bannerDTO), '@', (IMP)hook_returnNil0, NULL);
            CNLiteSwizzleInstanceChecked(cls, @selector(buildViewModels), 'v', (IMP)hook_noop0, NULL);
            CNLiteSwizzleInstanceChecked(cls, @selector(hasBannerClosed), 'B', (IMP)hook_returnYES, NULL);
            CNLiteSwizzleInstanceChecked(cls, @selector(numberOfViewModel), 'q', (IMP)hook_returnZeroInt0, NULL);
            CNLiteSwizzleInstanceChecked(cls, @selector(viewModels), '@', (IMP)hook_returnEmptyArray0, NULL);
            CNLiteSwizzleInstanceChecked(cls, @selector(height), 'd', (IMP)hook_returnZeroDouble0, NULL);
            CNLiteSwizzleInstanceChecked(cls, @selector(marginTop), 'd', (IMP)hook_returnZeroDouble0, NULL);
            CNLiteSwizzleInstanceChecked(cls, @selector(marginBottom), 'd', (IMP)hook_returnZeroDouble0, NULL);
            CNLiteSwizzleInstanceChecked(cls, @selector(paddingTop), 'd', (IMP)hook_returnZeroDouble0, NULL);
            CNLiteSwizzleInstanceChecked(cls, @selector(paddingBottom), 'd', (IMP)hook_returnZeroDouble0, NULL);
        }

        CNLiteSwizzleInstanceChecked(NSClassFromString(@"CNLogisticsDetailBannerNewViewModel"), @selector(height), 'd', (IMP)hook_returnZeroDouble0, NULL);
        CNLiteSwizzleClassChecked(NSClassFromString(@"CNLogisticsDetailNewBannerView"), @selector(heightConstrinedTo:cellModel:), 'd', (IMP)hook_returnZeroDouble2, NULL);

        for (NSString *adViewName in @[
            @"CNLogisticsDetailNewBannerView",
            @"CNLogisticsDetailBannerChannelAdsView",
            @"CNLogisticsDetailBannerOneTwoImageAdsView",
            @"CNLogisticsDetailBannerThreeImageAdsView",
            @"CNLogisticsDetailBannerYLHAdView",
            @"CNLDMapFloatingAdsView",
            @"CNLDMapFloatingTaobaoAdsView",
            @"CNNGuideAdsMainView"
        ]) {
            CNLiteHideAdViewClass(NSClassFromString(adViewName));
        }

        CNLiteSwizzleInstanceChecked(NSClassFromString(@"CNLogisticsDetailBrandPopupTaskManager"), @selector(startBrandPopupTaskForViewController:), 'v', (IMP)hook_noop1, NULL);
        CNLiteSwizzleInstanceChecked(NSClassFromString(@"CNLogisticsDetailBrandAdManager"),
                                     @selector(startAnimationWithLottieUrl:defaultImgUrl:onView:onPopupEvent:onAnimationStart:onAnimationComplete:),
                                     'v',
                                     (IMP)hook_noop6Obj,
                                     NULL);
        Class mailPopupMgr = NSClassFromString(@"CNMailTrackPopupManager");
        CNLiteSwizzleInstanceChecked(mailPopupMgr, @selector(start), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(mailPopupMgr, @selector(addPopupTask:), 'v', (IMP)hook_noop1, NULL);

        // 5c. Logistics Detail bottom 2-column waterfall ad feed & reward popups
        Class recModel = NSClassFromString(@"CNLogisticsRecommendModel");
        CNLiteSwizzleInstanceChecked(recModel, @selector(initViewModels), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(recModel, @selector(numberOfViewModel), 'q', (IMP)hook_returnZeroInt0, NULL);
        CNLiteSwizzleInstanceChecked(recModel, @selector(viewModels), '@', (IMP)hook_returnEmptyArray0, NULL);
        CNLiteSwizzleInstanceChecked(recModel, @selector(height), 'd', (IMP)hook_returnZeroDouble0, NULL);
        CNLiteSwizzleInstanceChecked(recModel, @selector(marginTop), 'd', (IMP)hook_returnZeroDouble0, NULL);
        CNLiteSwizzleInstanceChecked(recModel, @selector(marginBottom), 'd', (IMP)hook_returnZeroDouble0, NULL);
        CNLiteSwizzleInstanceChecked(recModel, @selector(paddingTop), 'd', (IMP)hook_returnZeroDouble0, NULL);
        CNLiteSwizzleInstanceChecked(recModel, @selector(paddingBottom), 'd', (IMP)hook_returnZeroDouble0, NULL);
        CNLiteSwizzleInstanceChecked(recModel, @selector(outterScrollViewDidScroll:), 'v', (IMP)hook_noop1, NULL);

        CNLiteSwizzleInstanceChecked(NSClassFromString(@"CNLogisticsRecommendViewModel"), @selector(height), 'd', (IMP)hook_returnZeroDouble0, NULL);

        Class recCtrl = NSClassFromString(@"CNAdRecommendController");
        CNLiteSwizzleInstanceChecked(recCtrl, @selector(createGuideAdsView), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(recCtrl, @selector(loadTabData), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(recCtrl, @selector(loadDefaultSingleTab), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(recCtrl, @selector(loadAdsReward), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(recCtrl, @selector(refresh), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(recCtrl, @selector(setupMainTabView), 'v', (IMP)hook_noop0, NULL);

        Class recAdsVC = NSClassFromString(@"CNAdRecommendAdsViewController");
        CNLiteSwizzleInstanceChecked(recAdsVC, @selector(loadTabData), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(recAdsVC, @selector(loadDefaultTabData), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(recAdsVC, @selector(loadData), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(recAdsVC, @selector(numberOfListsInlistContainerView:), 'q', (IMP)hook_returnZeroInt1, NULL);

        Class recColVC = NSClassFromString(@"CNAdRecommendCollectionViewController");
        CNLiteSwizzleInstanceChecked(recColVC, @selector(refresh), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(recColVC, @selector(fetchRecommendItemsWithCompletionHandler:), 'v', (IMP)hook_noop1, NULL);
        CNLiteSwizzleInstanceChecked(recColVC, @selector(getRecommendItems), '@', (IMP)hook_returnEmptyArray0, NULL);

        Class adRecModel = NSClassFromString(@"CNAdRecommendModel");
        CNLiteSwizzleInstanceChecked(adRecModel, @selector(refresh), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(adRecModel, @selector(loadMoreData), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(adRecModel, @selector(fetchRecommendItemsWithCompletionHandler:), 'v', (IMP)hook_noop1, NULL);
        CNLiteSwizzleInstanceChecked(adRecModel, @selector(loadRecommendDataWithCompletionHandler:), 'v', (IMP)hook_noop1, NULL);
        CNLiteSwizzleInstanceChecked(adRecModel, @selector(traverseToLoadThirdPartySDKAdsWithItems:), 'v', (IMP)hook_noop1, NULL);
        CNLiteSwizzleInstanceChecked(adRecModel, @selector(getRecommendItems), '@', (IMP)hook_returnEmptyArray0, NULL);

        Class rewardMgr = NSClassFromString(@"CNAdRecommendRewardManager");
        CNLiteSwizzleInstanceChecked(rewardMgr, @selector(refreshData), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(rewardMgr, @selector(showRewardFloating), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(rewardMgr, @selector(showRewardFloatingWithPartiallyHide:), 'v', (IMP)hook_noop1Bool, NULL);
        CNLiteSwizzleInstanceChecked(rewardMgr, @selector(showLogisticDetailGuide), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(rewardMgr, @selector(showHomeGuide), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(rewardMgr, @selector(showExpandRewardFloatingView), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(rewardMgr, @selector(showBottomFloatingBar), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(rewardMgr, @selector(showBottomFloatingBarWithShowAnimate:), 'v', (IMP)hook_noop1Bool, NULL);
        CNLiteSwizzleInstanceChecked(rewardMgr, @selector(showExpandRewardDialogWithType:), 'v', (IMP)hook_noop1UInt, NULL);

        CNLiteSwizzleInstanceChecked(NSClassFromString(@"CNNGuideAdsMainView"), @selector(refresh), 'v', (IMP)hook_noop0, NULL);
    });
}

#pragma mark - Constructor

__attribute__((constructor))
static void CNLiteInitialize(void) {
    @autoreleasepool {
        // 1. Hook TabBar construction & native Liquid Glass preservation
        CNLiteSwizzleInstanceChecked(NSClassFromString(@"CNBNavigatorImp"),
                                     @selector(createTabBarControllerWith:),
                                     '@',
                                     (IMP)hook_createTabBarControllerWith,
                                     (IMP *)&orig_createTabBarControllerWith);

        CNLiteSwizzleInstance([UITabBarController class],
                              @selector(setDelegate:),
                              (IMP)hook_tabBarSetDelegate,
                              (IMP *)&orig_tabBarSetDelegate);

        CNLiteSwizzleInstance([UITabBar class],
                              @selector(addSubview:),
                              (IMP)hook_tabBarAddSubview,
                              (IMP *)&orig_tabBarAddSubview);

        Class tabGroupCls = NSClassFromString(@"CNBTabBarGroupView");
        CNLiteSwizzleInstance(tabGroupCls,
                              @selector(didMoveToSuperview),
                              (IMP)hook_tabBarGroupDidMoveToSuperview,
                              (IMP *)&orig_tabBarGroupDidMoveToSuperview);
        CNLiteSwizzleInstance(tabGroupCls,
                              @selector(layoutSubviews),
                              (IMP)hook_tabBarGroupLayoutSubviews,
                              (IMP *)&orig_tabBarGroupLayoutSubviews);

        // 2. Hook CNAllPackageListViewController for Liquid Glass styling inside 取件 tab
        Class allPkgCls = NSClassFromString(@"CNAllPackageListViewController");
        CNLiteSwizzleInstance(allPkgCls,
                              @selector(viewDidLoad),
                              (IMP)hook_allPkgViewDidLoad,
                              (IMP *)&orig_allPkgViewDidLoad);
        CNLiteSwizzleInstance(allPkgCls,
                              @selector(viewWillAppear:),
                              (IMP)hook_allPkgViewWillAppear,
                              (IMP *)&orig_allPkgViewWillAppear);
        CNLiteSwizzleInstance(allPkgCls,
                              @selector(viewDidLayoutSubviews),
                              (IMP)hook_allPkgViewDidLayoutSubviews,
                              (IMP *)&orig_allPkgViewDidLayoutSubviews);

        // 3. Preserve native iOS 26 NavigationBar on custom host/account VCs
        Class navHandlerCls = NSClassFromString(@"CNNavigationBarHandler");
        CNLiteSwizzleClassChecked(navHandlerCls,
                                  @selector(viewDidLoad:),
                                  'v',
                                  (IMP)hook_navHandlerViewDidLoad,
                                  (IMP *)&orig_navHandlerViewDidLoad);
        CNLiteSwizzleClassChecked(navHandlerCls,
                                  @selector(viewWillAppear:viewController:),
                                  'v',
                                  (IMP)hook_navHandlerViewWillAppear,
                                  (IMP *)&orig_navHandlerViewWillAppear);
        CNLiteSwizzleClassChecked(navHandlerCls,
                                  @selector(initNavigationBarStyle:),
                                  'v',
                                  (IMP)hook_navHandlerInitStyle,
                                  (IMP *)&orig_navHandlerInitStyle);

        // 4. Disable splash ads, third-party ad SDKs, home alert popups & floating ads
        Class splashSwitch = NSClassFromString(@"CNSplashAdsSwitch");
        CNLiteSwizzleClassChecked(splashSwitch, @selector(serviceOn), 'B', (IMP)hook_returnNO, NULL);
        CNLiteSwizzleClassChecked(splashSwitch, @selector(ignoreSplashAds), 'B', (IMP)hook_returnYES, NULL);
        CNLiteSwizzleClassChecked(splashSwitch, @selector(isDoubleSplashEnabled), 'B', (IMP)hook_returnNO, NULL);
        CNLiteSwizzleClassChecked(splashSwitch, @selector(isDoubleSplashColdStartEnabled), 'B', (IMP)hook_returnNO, NULL);
        CNLiteSwizzleClassChecked(splashSwitch, @selector(isDoubleSplashHotStartEnabled), 'B', (IMP)hook_returnNO, NULL);
        CNLiteSwizzleClassChecked(splashSwitch, @selector(isYLHSDKEnabled), 'B', (IMP)hook_returnNO, NULL);
        CNLiteSwizzleClassChecked(splashSwitch, @selector(isCSJSDKEnabled), 'B', (IMP)hook_returnNO, NULL);
        CNLiteSwizzleClassChecked(splashSwitch, @selector(isMSSDKEnabled), 'B', (IMP)hook_returnNO, NULL);
        CNLiteSwizzleClassChecked(splashSwitch, @selector(isUbiXSDKEnabled), 'B', (IMP)hook_returnNO, NULL);
        CNLiteSwizzleClassChecked(splashSwitch, @selector(isYouKuSDKEnabled), 'B', (IMP)hook_returnNO, NULL);

        Class alertMgr = NSClassFromString(@"CNBHomeAlertManager");
        CNLiteSwizzleInstanceChecked(alertMgr, @selector(requestAlertScene), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(alertMgr, @selector(handleHomeAlertIfNeed:), 'B', (IMP)hook_returnNO1, NULL);

        Class floatTask = NSClassFromString(@"CNBHomeBottomFloatTask");
        CNLiteSwizzleInstanceChecked(floatTask, @selector(showBottomFloatIfNeed), 'v', (IMP)hook_noop0, NULL);
        CNLiteSwizzleInstanceChecked(floatTask, @selector(showFloatBottomView:), 'v', (IMP)hook_noop1, NULL);

        Class launchTask = NSClassFromString(@"CNBHomeLaunchTask");
        CNLiteSwizzleInstanceChecked(launchTask, @selector(handleGuideBubbleIfNeed), 'v', (IMP)hook_noop0, NULL);

        Class friendsTask = NSClassFromString(@"CNNHomeFriendsAuthAlertTask");
        CNLiteSwizzleInstanceChecked(friendsTask, @selector(homePageDidFinishLaunching), 'v', (IMP)hook_noop0, NULL);

        Class poplayerTask = NSClassFromString(@"CNGPoplayerHomeTask");
        CNLiteSwizzleInstanceChecked(poplayerTask, @selector(homePageDidFinishLaunching), 'v', (IMP)hook_noop0, NULL);

        Class stationAuthTask = NSClassFromString(@"CNStationAuthHomeTask");
        CNLiteSwizzleInstanceChecked(stationAuthTask, @selector(homePageDidFinishLaunching), 'v', (IMP)hook_noop0, NULL);

        Class pbHomeTask = NSClassFromString(@"CNPasteBoardHomeTask");
        CNLiteSwizzleInstanceChecked(pbHomeTask, @selector(homePageDidFinishLaunching), 'v', (IMP)hook_noop0, NULL);

        // Let essential post-launch tasks run on our root 取件 VC
        CNLiteSwizzleClassChecked(NSClassFromString(@"HomePageLaunchListenerHandler"),
                                  @selector(cnb_canHookViewConLife:),
                                  'B',
                                  (IMP)hook_homeLaunchCanHook,
                                  (IMP *)&orig_homeLaunchCanHook);

        // Suppress Cainiao's built-in manual pasteboard confirmation popups so our silent auto-importer owns the flow
        Class pbMgr = NSClassFromString(@"CNGHomePackageListPasteBoardManager");
        CNLiteSwizzleInstanceChecked(pbMgr, @selector(showSearchMailNoDialog:), 'v', (IMP)hook_noop1, NULL);
        CNLiteSwizzleInstanceChecked(pbMgr, @selector(showPickupNoDialog:), 'v', (IMP)hook_noop1, NULL);
        CNLiteSwizzleInstanceChecked(pbMgr, @selector(showDplDialog:timeoutData:), 'v', (IMP)hook_noop2, NULL);

        // 6. Start automatic clipboard tracking number recognition on app launch & resume
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification * _Nonnull note) {
            [[CNLiteAutoImporter sharedImporter] checkClipboardOnAppActive];
        }];
    }
}
