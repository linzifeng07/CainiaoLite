#import "CNLiteGlassUI.h"
#import <objc/runtime.h>

@interface CNLiteToastWindowTapHelper : NSObject
@property (nonatomic, copy, nullable) dispatch_block_t action;
@property (nonatomic, weak, nullable) UIView *toastView;
- (void)handleTap;
@end

@implementation CNLiteToastWindowTapHelper
- (void)handleTap {
    dispatch_block_t block = self.action;
    UIView *view = self.toastView;
    if (view) {
        [UIView animateWithDuration:0.2 animations:^{
            view.alpha = 0.0;
            view.transform = CGAffineTransformMakeTranslation(0, -16);
        } completion:^(BOOL finished) {
            [view removeFromSuperview];
        }];
    }
    if (block) {
        block();
    }
}
@end

static const NSInteger kCNLiteToastTag = 948271;

@implementation CNLiteGlassUI

+ (UIVisualEffectView *)glassEffectViewWithCornerRadius:(CGFloat)cornerRadius
                                            interactive:(BOOL)interactive
                                              tintColor:(nullable UIColor *)tintColor {
    UIVisualEffect *effect = nil;
    if (@available(iOS 26.0, *)) {
        UIGlassEffect *glass = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
        glass.interactive = interactive;
        if (tintColor) {
            glass.tintColor = tintColor;
        }
        effect = glass;
    } else {
        effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
    }

    UIVisualEffectView *view = [[UIVisualEffectView alloc] initWithEffect:effect];
    view.clipsToBounds = YES;
    view.layer.cornerRadius = cornerRadius;
    if (@available(iOS 13.0, *)) {
        view.layer.cornerCurve = kCACornerCurveContinuous;
    }
    return view;
}

+ (UIButton *)glassButtonWithTitle:(nullable NSString *)title
                   systemImageName:(nullable NSString *)symbolName
                         prominent:(BOOL)prominent
                         tintColor:(nullable UIColor *)tintColor {
    UIImage *image = nil;
    if (symbolName.length > 0) {
        UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithWeight:UIImageSymbolWeightMedium];
        image = [UIImage systemImageNamed:symbolName withConfiguration:symCfg];
    }

    if (@available(iOS 15.0, *)) {
        UIButtonConfiguration *config;
        if (@available(iOS 26.0, *)) {
            config = prominent ? [UIButtonConfiguration prominentGlassButtonConfiguration]
                               : [UIButtonConfiguration glassButtonConfiguration];
        } else {
            config = prominent ? [UIButtonConfiguration filledButtonConfiguration]
                               : [UIButtonConfiguration tintedButtonConfiguration];
        }
        config.title = title;
        config.image = image;
        config.imagePadding = 6.0;
        config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        if (tintColor) {
            config.baseBackgroundColor = tintColor;
        }
        return [UIButton buttonWithConfiguration:config primaryAction:nil];
    }

    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIColor *accent = tintColor ?: UIColor.systemBlueColor;
    button.tintColor = prominent ? UIColor.whiteColor : accent;
    button.backgroundColor = prominent ? accent : [accent colorWithAlphaComponent:0.15];
    button.layer.cornerRadius = 16.0;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    [button setTitleColor:button.tintColor forState:UIControlStateNormal];
    [button setTitle:title forState:UIControlStateNormal];
    [button setImage:image forState:UIControlStateNormal];
    if (title.length > 0) {
        button.contentEdgeInsets = UIEdgeInsetsMake(8.0, 14.0, 8.0, 14.0);
        if (image) {
            button.imageEdgeInsets = UIEdgeInsetsMake(0.0, -3.0, 0.0, 3.0);
            button.titleEdgeInsets = UIEdgeInsetsMake(0.0, 3.0, 0.0, -3.0);
        }
    }
    return button;
}

+ (nullable UIWindow *)activeKeyWindow {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive &&
            [scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *windowScene = (UIWindowScene *)scene;
            for (UIWindow *win in windowScene.windows) {
                if (win.isKeyWindow) {
                    return win;
                }
            }
            if (windowScene.windows.firstObject) {
                return windowScene.windows.firstObject;
            }
        }
    }
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *windowScene = (UIWindowScene *)scene;
            if (windowScene.windows.firstObject) {
                return windowScene.windows.firstObject;
            }
        }
    }
    return nil;
}

+ (void)showToast:(NSString *)message
  systemImageName:(nullable NSString *)symbolName
        tintColor:(nullable UIColor *)tintColor
           action:(nullable dispatch_block_t)action {
    if (message.length == 0) return;

    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *window = [self activeKeyWindow];
        if (!window) return;

        UIView *existing = [window viewWithTag:kCNLiteToastTag];
        if (existing) {
            [existing removeFromSuperview];
        }

        UIVisualEffectView *pill = [self glassEffectViewWithCornerRadius:22.0
                                                             interactive:(action != nil)
                                                               tintColor:nil];
        pill.tag = kCNLiteToastTag;
        pill.translatesAutoresizingMaskIntoConstraints = NO;
        pill.alpha = 0.0;
        pill.transform = CGAffineTransformMakeTranslation(0, -24);

        UIStackView *stack = [[UIStackView alloc] init];
        stack.axis = UILayoutConstraintAxisHorizontal;
        stack.alignment = UIStackViewAlignmentCenter;
        stack.spacing = 8.0;
        stack.translatesAutoresizingMaskIntoConstraints = NO;

        if (symbolName.length > 0) {
            UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:16.0 weight:UIImageSymbolWeightSemibold];
            UIImageView *iconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbolName withConfiguration:symCfg]];
            iconView.tintColor = tintColor ?: UIColor.systemBlueColor;
            iconView.contentMode = UIViewContentModeScaleAspectFit;
            [iconView setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [stack addArrangedSubview:iconView];
        }

        UILabel *label = [[UILabel alloc] init];
        label.text = message;
        label.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
        label.textColor = UIColor.labelColor;
        label.numberOfLines = 2;
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        [stack addArrangedSubview:label];

        [pill.contentView addSubview:stack];
        [NSLayoutConstraint activateConstraints:@[
            [stack.topAnchor constraintEqualToAnchor:pill.contentView.topAnchor constant:11.0],
            [stack.bottomAnchor constraintEqualToAnchor:pill.contentView.bottomAnchor constant:-11.0],
            [stack.leadingAnchor constraintEqualToAnchor:pill.contentView.leadingAnchor constant:16.0],
            [stack.trailingAnchor constraintEqualToAnchor:pill.contentView.trailingAnchor constant:-16.0],
        ]];

        if (action) {
            CNLiteToastWindowTapHelper *helper = [[CNLiteToastWindowTapHelper alloc] init];
            helper.action = action;
            helper.toastView = pill;
            UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:helper action:@selector(handleTap)];
            [pill addGestureRecognizer:tap];
            objc_setAssociatedObject(pill, "cnlite_tap_helper", helper, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }

        [window addSubview:pill];
        [NSLayoutConstraint activateConstraints:@[
            [pill.centerXAnchor constraintEqualToAnchor:window.centerXAnchor],
            [pill.topAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.topAnchor constant:8.0],
            [pill.widthAnchor constraintLessThanOrEqualToAnchor:window.widthAnchor constant:-32.0],
            [pill.heightAnchor constraintGreaterThanOrEqualToConstant:44.0],
        ]];

        [UIView animateWithDuration:0.35
                              delay:0
             usingSpringWithDamping:0.82
              initialSpringVelocity:0.6
                            options:UIViewAnimationOptionCurveEaseOut
                         animations:^{
            pill.alpha = 1.0;
            pill.transform = CGAffineTransformIdentity;
        } completion:nil];

        __weak UIView *weakPill = pill;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIView *strongPill = weakPill;
            if (!strongPill || !strongPill.superview) return;
            [UIView animateWithDuration:0.25 animations:^{
                strongPill.alpha = 0.0;
                strongPill.transform = CGAffineTransformMakeTranslation(0, -16);
            } completion:^(BOOL finished) {
                [strongPill removeFromSuperview];
            }];
        });
    });
}

@end
