#import "CNLiteAutoImporter.h"
#import "CNLiteHeaders.h"
#import "CNLiteGlassUI.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

@interface CNLiteAutoImporter ()
@property (nonatomic, assign) NSInteger lastCheckedChangeCount;
@property (nonatomic, assign) BOOL isImporting;
@property (nonatomic, strong, nullable) id activeDataSource;
@property (nonatomic, copy, nullable) NSString *pendingClipboardTextAfterLogin;
@end

@implementation CNLiteAutoImporter

+ (instancetype)sharedImporter {
    static CNLiteAutoImporter *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[CNLiteAutoImporter alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _lastCheckedChangeCount = -1;
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        if ([ud objectForKey:CNLiteAutoImportEnabledKey] == nil) {
            [ud setBool:YES forKey:CNLiteAutoImportEnabledKey];
        }
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(handleLoginCompleted:)
                                                     name:CNHostLoginCompletionNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(handleLoginCompleted:)
                                                     name:CNLiteLoginStatusDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (BOOL)enabled {
    return [[NSUserDefaults standardUserDefaults] boolForKey:CNLiteAutoImportEnabledKey];
}

- (void)setEnabled:(BOOL)enabled {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:CNLiteAutoImportEnabledKey];
}

- (void)handleLoginCompleted:(NSNotification *)note {
    if (!self.enabled) return;
    if (self.pendingClipboardTextAfterLogin.length > 0) {
        NSString *text = self.pendingClipboardTextAfterLogin;
        self.pendingClipboardTextAfterLogin = nil;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self processClipboardText:text showNoMatchToast:NO forceReimport:NO];
        });
    }
}

- (void)checkClipboardOnAppActive {
    if (!self.enabled) return;
    // Small delay so window scene, login state, and MTOP stack finish warming up
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
            return;
        }
        [self checkClipboardForce:NO showNoMatchToast:NO];
    });
}

- (void)checkClipboardForce:(BOOL)force showNoMatchToast:(BOOL)showNoMatch {
    if (self.isImporting) return;

    UIPasteboard *pb = [UIPasteboard generalPasteboard];
    NSInteger currentCount = pb.changeCount;
    if (!force && currentCount == self.lastCheckedChangeCount) {
        return;
    }

    if (!pb.hasStrings) {
        self.lastCheckedChangeCount = currentCount;
        if (showNoMatch) {
            [CNLiteGlassUI showToast:@"剪贴板中没有文本内容"
                     systemImageName:@"doc.on.clipboard"
                           tintColor:UIColor.secondaryLabelColor
                              action:nil];
        }
        return;
    }

    NSString *rawText = pb.string;
    self.lastCheckedChangeCount = currentCount;

    NSString *trimmed = [rawText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length < 8 || trimmed.length > 1200) {
        if (showNoMatch) {
            [CNLiteGlassUI showToast:@"剪贴板未检测到快递单号"
                     systemImageName:@"magnifyingglass"
                           tintColor:UIColor.secondaryLabelColor
                              action:nil];
        }
        return;
    }

    [self processClipboardText:trimmed showNoMatchToast:showNoMatch forceReimport:force];
}

#pragma mark - Candidate Detection

- (NSArray<NSString *> *)extractCandidateTrackingNumbersFromText:(NSString *)text {
    if (text.length == 0) return @[];

    NSMutableOrderedSet<NSString *> *candidates = [NSMutableOrderedSet orderedSet];
    NSRange fullRange = NSMakeRange(0, text.length);

    // 1. Alphanumeric tracking numbers with common domestic/international courier prefixes
    NSString *alphaPattern = @"(?<![A-Za-z0-9])(?:SF|YT|JT|JDVA|JDV|JDX|JD|EMS|ZTO|STO|YTO|YD|DPK|TT|CN|KK|KYE|KY|LP|TB|HTKY|EY|EA|EB|EC|EE|EF|EG|EH|EJ|EK|EL|EM|EN|EP|EQ|ER|ES|ET|EU|EV|EW|EX|EZ)[A-Za-z0-9]{7,20}(?![A-Za-z0-9])";
    NSRegularExpression *alphaRegex = [NSRegularExpression regularExpressionWithPattern:alphaPattern
                                                                                options:NSRegularExpressionCaseInsensitive
                                                                                  error:nil];
    for (NSTextCheckingResult *match in [alphaRegex matchesInString:text options:0 range:fullRange]) {
        NSString *token = [[text substringWithRange:match.range] uppercaseString];
        if (token.length >= 10 && token.length <= 24) {
            [candidates addObject:token];
        }
    }

    // 2. Pure numeric tracking numbers (10-20 digits), excluding standalone Chinese mobile numbers
    BOOL hasLogisticsContext = ([text rangeOfString:@"快递"].location != NSNotFound ||
                                [text rangeOfString:@"运单"].location != NSNotFound ||
                                [text rangeOfString:@"单号"].location != NSNotFound ||
                                [text rangeOfString:@"物流"].location != NSNotFound ||
                                [text rangeOfString:@"包裹"].location != NSNotFound ||
                                [text rangeOfString:@"顺丰"].location != NSNotFound ||
                                [text rangeOfString:@"圆通"].location != NSNotFound ||
                                [text rangeOfString:@"中通"].location != NSNotFound ||
                                [text rangeOfString:@"韵达"].location != NSNotFound ||
                                [text rangeOfString:@"申通"].location != NSNotFound ||
                                [text rangeOfString:@"极兔"].location != NSNotFound ||
                                [text rangeOfString:@"邮政"].location != NSNotFound ||
                                [text rangeOfString:@"德邦"].location != NSNotFound ||
                                [text rangeOfString:@"京东"].location != NSNotFound ||
                                [text rangeOfString:@"菜鸟"].location != NSNotFound);

    NSRegularExpression *numRegex = [NSRegularExpression regularExpressionWithPattern:@"(?<![A-Za-z0-9])\\d{10,20}(?![A-Za-z0-9])"
                                                                              options:0
                                                                                error:nil];
    NSRegularExpression *mobileRegex = [NSRegularExpression regularExpressionWithPattern:@"^1[3-9]\\d{9}$"
                                                                                 options:0
                                                                                   error:nil];
    Class dsCls = NSClassFromString(@"CNGMailSearchPackageInfoDataSource");

    for (NSTextCheckingResult *match in [numRegex matchesInString:text options:0 range:fullRange]) {
        NSString *token = [text substringWithRange:match.range];
        // Skip 11-digit mobile numbers
        if (token.length == 11 && [mobileRegex numberOfMatchesInString:token options:0 range:NSMakeRange(0, token.length)] > 0) {
            continue;
        }
        // Skip Unix timestamps (10 or 13 digits starting with 16/17/18/19/20) unless logistics context exists
        if (!hasLogisticsContext && (token.length == 10 || token.length == 13) &&
            ([token hasPrefix:@"16"] || [token hasPrefix:@"17"] || [token hasPrefix:@"18"] || [token hasPrefix:@"20"])) {
            continue;
        }
        // Verify with Cainiao's own isLegalMailNo: if available
        BOOL legal = YES;
        if (dsCls && [dsCls respondsToSelector:@selector(isLegalMailNo:)]) {
            legal = ((BOOL (*)(id, SEL, id))objc_msgSend)(dsCls, @selector(isLegalMailNo:), token);
        }
        if (legal) {
            [candidates addObject:token];
        }
    }

    return candidates.array;
}

#pragma mark - Deduplication & History

- (NSSet<NSString *> *)importedMailNoSet {
    NSArray<NSString *> *arr = [[NSUserDefaults standardUserDefaults] stringArrayForKey:CNLiteImportedMailNosKey];
    return arr ? [NSSet setWithArray:arr] : [NSSet set];
}

- (void)markMailNosImported:(NSArray<NSDictionary<NSString *, NSString *> *> *)entries {
    if (entries.count == 0) return;

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSMutableArray<NSString *> *saved = [[ud stringArrayForKey:CNLiteImportedMailNosKey] mutableCopy] ?: [NSMutableArray array];
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *history = [[self recentImportHistory] mutableCopy];

    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"MM-dd HH:mm";
    NSString *nowStr = [fmt stringFromDate:[NSDate date]];

    for (NSDictionary<NSString *, NSString *> *entry in entries) {
        NSString *mailNo = entry[@"mailNo"];
        if (mailNo.length == 0) continue;
        if (![saved containsObject:mailNo]) {
            [saved addObject:mailNo];
        }
        NSDictionary *rec = @{
            @"mailNo": mailNo,
            @"courier": entry[@"courier"] ?: @"快递",
            @"time": nowStr ?: @""
        };
        [history insertObject:rec atIndex:0];
    }

    // Keep bounded storage
    while (saved.count > 200) {
        [saved removeObjectAtIndex:0];
    }
    while (history.count > 30) {
        [history removeLastObject];
    }

    [ud setObject:saved forKey:CNLiteImportedMailNosKey];
    [ud setObject:history forKey:CNLiteImportHistoryKey];
}

- (NSArray<NSDictionary<NSString *, NSString *> *> *)recentImportHistory {
    NSArray *arr = [[NSUserDefaults standardUserDefaults] arrayForKey:CNLiteImportHistoryKey];
    return [arr isKindOfClass:[NSArray class]] ? arr : @[];
}

- (void)clearImportHistory {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud removeObjectForKey:CNLiteImportedMailNosKey];
    [ud removeObjectForKey:CNLiteImportHistoryKey];
    self.lastCheckedChangeCount = -1;
}

#pragma mark - Query & Auto Save

- (void)processClipboardText:(NSString *)text showNoMatchToast:(BOOL)showNoMatch forceReimport:(BOOL)forceReimport {
    NSArray<NSString *> *candidates = [self extractCandidateTrackingNumbersFromText:text];
    if (candidates.count == 0) {
        if (showNoMatch) {
            [CNLiteGlassUI showToast:@"未识别到有效快递单号"
                     systemImageName:@"magnifyingglass"
                           tintColor:UIColor.secondaryLabelColor
                              action:nil];
        }
        return;
    }

    // Check local dedupe cache first
    NSSet<NSString *> *alreadyImported = [self importedMailNoSet];
    NSMutableArray<NSString *> *freshCandidates = [NSMutableArray array];
    for (NSString *c in candidates) {
        if (forceReimport || ![alreadyImported containsObject:c]) {
            [freshCandidates addObject:c];
        }
    }

    if (freshCandidates.count == 0) {
        if (showNoMatch) {
            [CNLiteGlassUI showToast:@"剪贴板中的单号此前已自动添加"
                     systemImageName:@"checkmark.circle"
                           tintColor:UIColor.systemGreenColor
                              action:nil];
        }
        return;
    }

    // Require login before calling authenticated save API
    if (!CNLiteIsUserLoggedIn()) {
        self.pendingClipboardTextAfterLogin = text;
        NSString *firstNo = freshCandidates.firstObject;
        NSString *msg = [NSString stringWithFormat:@"识别到单号 %@，点击登录以自动添加", firstNo];
        [CNLiteGlassUI showToast:msg
                 systemImageName:@"person.crop.circle.badge.exclamationmark"
                       tintColor:UIColor.systemOrangeColor
                          action:^{
            CNLiteSwitchToTabIndex(2);
            CNLiteTriggerNativeLogin(nil);
        }];
        return;
    }

    Class dsCls = NSClassFromString(@"CNGMailSearchPackageInfoDataSource");
    Class saveItemCls = NSClassFromString(@"CNGMailSearchPackageSaveItem");
    if (!dsCls || !saveItemCls) return;

    id ds = [[dsCls alloc] init];
    SEL querySel = @selector(queryMultiPackageInfoWithContent:needThrottle:callback:);
    SEL saveListSel = @selector(savePackageToListWithItemList:needLocationOnHomeAppear:callback:);
    if (![ds respondsToSelector:querySel] || ![ds respondsToSelector:saveListSel]) {
        return;
    }

    self.isImporting = YES;
    self.activeDataSource = ds;

    // Query with Cainiao's multi-search MTOP API (mtop.cainiao.nbopen.miniapp.package.multisearch.cn)
    // Verified block signature: v28@?0B8@"NSArray"12@"NSString"20
    __weak typeof(self) weakSelf = self;
    void (^queryCallback)(BOOL, NSArray *, NSString *) = ^(BOOL success, NSArray *items, NSString *errorMessage) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;

            if (!success || ![items isKindOfClass:[NSArray class]] || items.count == 0) {
                strongSelf.isImporting = NO;
                strongSelf.activeDataSource = nil;
                if (showNoMatch) {
                    NSString *err = errorMessage.length > 0 ? errorMessage : @"未查询到对应物流信息";
                    [CNLiteGlassUI showToast:err
                             systemImageName:@"exclamationmark.triangle"
                                   tintColor:UIColor.systemOrangeColor
                                      action:nil];
                }
                return;
            }

            NSMutableArray *saveItems = [NSMutableArray array];
            NSMutableArray<NSDictionary<NSString *, NSString *> *> *summaryEntries = [NSMutableArray array];
            NSMutableArray<NSDictionary<NSString *, NSString *> *> *alreadyInListEntries = [NSMutableArray array];

            for (id item in items) {
                id pkgInfo = [item respondsToSelector:@selector(packageInfo)]
                    ? ((id (*)(id, SEL))objc_msgSend)(item, @selector(packageInfo))
                    : nil;

                NSString *mailNo = nil;
                if (pkgInfo && [pkgInfo respondsToSelector:@selector(mailNo)]) {
                    mailNo = ((id (*)(id, SEL))objc_msgSend)(pkgInfo, @selector(mailNo));
                }
                if (mailNo.length == 0 && [item respondsToSelector:@selector(mailNo)]) {
                    mailNo = ((id (*)(id, SEL))objc_msgSend)(item, @selector(mailNo));
                }

                NSString *cpCode = (pkgInfo && [pkgInfo respondsToSelector:@selector(partnerCode)])
                    ? ((id (*)(id, SEL))objc_msgSend)(pkgInfo, @selector(partnerCode))
                    : nil;
                NSString *courierName = (pkgInfo && [pkgInfo respondsToSelector:@selector(partnerName)])
                    ? ((id (*)(id, SEL))objc_msgSend)(pkgInfo, @selector(partnerName))
                    : nil;
                NSString *packageId = (pkgInfo && [pkgInfo respondsToSelector:@selector(packageId)])
                    ? ((id (*)(id, SEL))objc_msgSend)(pkgInfo, @selector(packageId))
                    : nil;
                BOOL inPackageList = (pkgInfo && [pkgInfo respondsToSelector:@selector(inPackageList)])
                    ? ((BOOL (*)(id, SEL))objc_msgSend)(pkgInfo, @selector(inPackageList))
                    : NO;

                if (mailNo.length == 0 || cpCode.length == 0) {
                    continue;
                }

                NSDictionary *entry = @{
                    @"mailNo": mailNo,
                    @"courier": courierName.length > 0 ? courierName : cpCode
                };

                if (inPackageList) {
                    [alreadyInListEntries addObject:entry];
                    continue;
                }

                id saveItem = [[saveItemCls alloc] init];
                if ([saveItem respondsToSelector:@selector(setMailNo:)]) {
                    ((void (*)(id, SEL, id))objc_msgSend)(saveItem, @selector(setMailNo:), mailNo);
                }
                if ([saveItem respondsToSelector:@selector(setCpCode:)]) {
                    ((void (*)(id, SEL, id))objc_msgSend)(saveItem, @selector(setCpCode:), cpCode);
                }
                if (packageId.length > 0 && [saveItem respondsToSelector:@selector(setPackageId:)]) {
                    ((void (*)(id, SEL, id))objc_msgSend)(saveItem, @selector(setPackageId:), packageId);
                }
                if ([saveItem respondsToSelector:@selector(setSkipLocalCheck:)]) {
                    ((void (*)(id, SEL, BOOL))objc_msgSend)(saveItem, @selector(setSkipLocalCheck:), YES);
                }

                [saveItems addObject:saveItem];
                [summaryEntries addObject:entry];
            }

            if (alreadyInListEntries.count > 0) {
                [strongSelf markMailNosImported:alreadyInListEntries];
            }

            if (saveItems.count == 0) {
                strongSelf.isImporting = NO;
                strongSelf.activeDataSource = nil;
                if (showNoMatch) {
                    NSString *msg = alreadyInListEntries.count > 0 ? @"该快递单号已在你的包裹列表中" : @"识别到单号但无法确定快递公司";
                    [CNLiteGlassUI showToast:msg
                             systemImageName:@"checkmark.circle"
                                   tintColor:UIColor.systemGreenColor
                                      action:nil];
                }
                return;
            }

            // Batch save to user's package list (mtop.cainiao.pcs.querypack.add.batch.cn)
            // Verified block signature: v20@?0B8@"NSString"12
            void (^saveCallback)(BOOL, NSString *) = ^(BOOL saveSuccess, NSString *saveErr) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    __strong typeof(weakSelf) innerSelf = weakSelf;
                    if (!innerSelf) return;
                    innerSelf.isImporting = NO;
                    innerSelf.activeDataSource = nil;

                    if (saveSuccess) {
                        [innerSelf markMailNosImported:summaryEntries];

                        NSString *toastText = nil;
                        if (summaryEntries.count == 1) {
                            NSDictionary *first = summaryEntries.firstObject;
                            toastText = [NSString stringWithFormat:@"已自动添加 · %@ %@", first[@"courier"], first[@"mailNo"]];
                        } else {
                            toastText = [NSString stringWithFormat:@"已自动添加 %lu 个快递包裹", (unsigned long)summaryEntries.count];
                        }

                        [CNLiteGlassUI showToast:toastText
                                 systemImageName:@"shippingbox.fill"
                                       tintColor:UIColor.systemBlueColor
                                          action:^{
                            CNLiteSwitchToTabIndex(0);
                            CNLiteRefreshPackageList();
                        }];

                        // Delay refresh slightly so server list reflects newly persisted package
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                            [[NSNotificationCenter defaultCenter] postNotificationName:CNLiteDidAutoAddPackageNotification object:nil];
                            CNLiteRefreshPackageList();
                        });
                    } else if (showNoMatch) {
                        NSString *err = saveErr.length > 0 ? saveErr : @"添加包裹失败，请稍后重试";
                        [CNLiteGlassUI showToast:err
                                 systemImageName:@"xmark.circle"
                                       tintColor:UIColor.systemRedColor
                                          action:nil];
                    }
                });
            };

            ((void (*)(id, SEL, id, BOOL, id))objc_msgSend)(
                ds,
                saveListSel,
                saveItems,
                NO,
                saveCallback
            );
        });
    };

    ((void (*)(id, SEL, id, BOOL, id))objc_msgSend)(
        ds,
        querySel,
        text,
        NO,
        queryCallback
    );
}

@end
