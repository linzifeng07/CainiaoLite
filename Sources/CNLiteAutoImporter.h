#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface CNLiteAutoImporter : NSObject

+ (instancetype)sharedImporter;

@property (nonatomic, assign) BOOL enabled;

/// Checks clipboard when app becomes active (skips if changeCount unchanged or disabled).
- (void)checkClipboardOnAppActive;

/// Forces an immediate clipboard check (used by manual trigger button or right after login).
- (void)checkClipboardForce:(BOOL)force showNoMatchToast:(BOOL)showNoMatch;

/// Returns recent auto-imported entries: array of dicts @{ @"mailNo", @"courier", @"time" }.
- (NSArray<NSDictionary<NSString *, NSString *> *> *)recentImportHistory;

/// Clears deduplication cache and history.
- (void)clearImportHistory;

@end

NS_ASSUME_NONNULL_END
