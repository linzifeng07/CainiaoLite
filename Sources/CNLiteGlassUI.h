#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface CNLiteGlassUI : NSObject

/// Creates an iOS 26 UIGlassEffect visual effect view (with material blur fallback on older iOS).
+ (UIVisualEffectView *)glassEffectViewWithCornerRadius:(CGFloat)cornerRadius
                                            interactive:(BOOL)interactive
                                              tintColor:(nullable UIColor *)tintColor;

/// Configures a UIButton with iOS 26 native glass or prominent glass configuration.
+ (UIButton *)glassButtonWithTitle:(nullable NSString *)title
                   systemImageName:(nullable NSString *)symbolName
                         prominent:(BOOL)prominent
                         tintColor:(nullable UIColor *)tintColor;

/// Shows a floating iOS 26 Liquid Glass pill toast near the top safe area.
+ (void)showToast:(NSString *)message
  systemImageName:(nullable NSString *)symbolName
        tintColor:(nullable UIColor *)tintColor
           action:(nullable dispatch_block_t)action;

/// Returns the active key window on the foreground window scene.
+ (nullable UIWindow *)activeKeyWindow;

@end

NS_ASSUME_NONNULL_END
