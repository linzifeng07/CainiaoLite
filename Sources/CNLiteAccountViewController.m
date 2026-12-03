#import "CNLiteAccountViewController.h"
#import "CNLiteHeaders.h"
#import "CNLiteGlassUI.h"
#import "CNLiteAutoImporter.h"

typedef NS_ENUM(NSInteger, CNLiteAccountSection) {
    CNLiteAccountSectionProfile = 0,
    CNLiteAccountSectionAutoImport = 1,
    CNLiteAccountSectionHistory = 2,
    CNLiteAccountSectionCount = 3
};

@interface CNLiteAccountViewController ()
@property (nonatomic, assign) BOOL loggedIn;
@property (nonatomic, copy, nullable) NSString *nickname;
@property (nonatomic, copy, nullable) NSString *phone;
@property (nonatomic, copy, nullable) NSString *userId;
@property (nonatomic, copy) NSArray<NSDictionary<NSString *, NSString *> *> *history;
@end

@implementation CNLiteAccountViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        self.title = @"我的";
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = @"我的";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.tableView.backgroundColor = UIColor.systemGroupedBackgroundColor;

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    for (NSNotificationName name in @[
        CNHostLoginCompletionNotification,
        CNHostLogoutCompletionNotification,
        CNHostGLoginStatusNotification,
        CNHostUserLoginNotification,
        CNLiteDidAutoAddPackageNotification,
        CNLiteLoginStatusDidChangeNotification
    ]) {
        [nc addObserver:self selector:@selector(reloadAccountState) name:name object:nil];
    }

    [self reloadAccountState];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    [self reloadAccountState];
}

- (void)reloadAccountState {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.loggedIn = CNLiteIsUserLoggedIn();
        self.nickname = CNLiteCurrentUserNickname();
        self.phone = CNLiteCurrentUserPhone();
        self.userId = CNLiteCurrentUserId();
        self.history = [[CNLiteAutoImporter sharedImporter] recentImportHistory];
        [self.tableView reloadData];
    });
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.history.count > 0 ? CNLiteAccountSectionCount : (CNLiteAccountSectionCount - 1);
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case CNLiteAccountSectionProfile:
            // Logged in: Profile info + Logout
            // Logged out: Profile info + Interactive Login + SMS Login + Taobao SSO + Apple ID + Native Guide
            return self.loggedIn ? 2 : 6;
        case CNLiteAccountSectionAutoImport:
            return 3;
        case CNLiteAccountSectionHistory:
            return (NSInteger)MIN(self.history.count, 8) + 1;
        default:
            return 0;
    }
}

- (nullable NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case CNLiteAccountSectionProfile:
            return @"菜鸟账号";
        case CNLiteAccountSectionAutoImport:
            return @"快递自动识别与添加";
        case CNLiteAccountSectionHistory:
            return @"最近自动添加";
        default:
            return nil;
    }
}

- (nullable NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == CNLiteAccountSectionAutoImport) {
        return @"开启后，每次打开或切回菜鸟将自动识别剪贴板中的快递单号并加入包裹列表。建议在「系统设置 → 菜鸟 → 从其他 App 粘贴」中选择「允许」以实现无感自动添加。";
    }
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == CNLiteAccountSectionProfile) {
        if (indexPath.row == 0) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
            UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:30.0 weight:UIImageSymbolWeightRegular];
            if (self.loggedIn) {
                content.image = [UIImage systemImageNamed:@"person.crop.circle.fill" withConfiguration:symCfg];
                content.imageProperties.tintColor = UIColor.systemBlueColor;
                content.text = self.nickname.length > 0 ? self.nickname : @"已登录菜鸟账号";
                if (self.phone.length > 0) {
                    content.secondaryText = [NSString stringWithFormat:@"%@ · 数据已同步", self.phone];
                } else if (self.userId.length > 0) {
                    content.secondaryText = [NSString stringWithFormat:@"ID: %@", self.userId];
                } else {
                    content.secondaryText = @"取件与寄件数据已同步";
                }
            } else {
                content.image = [UIImage systemImageNamed:@"person.crop.circle" withConfiguration:symCfg];
                content.imageProperties.tintColor = UIColor.secondaryLabelColor;
                content.text = @"未登录";
                content.secondaryText = @"选择下方任意方式登录菜鸟账号";
            }
            content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
            cell.contentConfiguration = content;
            return cell;
        }

        if (self.loggedIn) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            UIListContentConfiguration *content = [UIListContentConfiguration cellConfiguration];
            content.text = @"退出登录";
            content.textProperties.color = UIColor.systemRedColor;
            content.textProperties.alignment = UIListContentTextAlignmentCenter;
            cell.contentConfiguration = content;
            return cell;
        }

        // Logged-out login methods
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        UIListContentConfiguration *content = [UIListContentConfiguration cellConfiguration];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        switch (indexPath.row) {
            case 1:
                content.image = [UIImage systemImageNamed:@"person.badge.key.fill"] ?: [UIImage systemImageNamed:@"lock.fill"];
                content.imageProperties.tintColor = UIColor.systemBlueColor;
                content.text = @"登录菜鸟账号（推荐）";
                content.textProperties.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightSemibold];
                content.textProperties.color = UIColor.systemBlueColor;
                break;
            case 2:
                content.image = [UIImage systemImageNamed:@"message.fill"];
                content.imageProperties.tintColor = UIColor.systemGreenColor;
                content.text = @"手机号短信验证码登录";
                break;
            case 3:
                content.image = [UIImage systemImageNamed:@"bag.fill"];
                content.imageProperties.tintColor = UIColor.systemOrangeColor;
                content.text = @"淘宝账号快捷登录";
                break;
            case 4:
                content.image = [UIImage systemImageNamed:@"apple.logo"] ?: [UIImage systemImageNamed:@"person.crop.circle"];
                content.imageProperties.tintColor = UIColor.labelColor;
                content.text = @"通过 Apple ID 登录";
                break;
            case 5:
            default:
                content.image = [UIImage systemImageNamed:@"rectangle.portrait.and.arrow.right"] ?: [UIImage systemImageNamed:@"arrow.right.circle"];
                content.imageProperties.tintColor = UIColor.systemIndigoColor;
                content.text = @"打开菜鸟完整登录引导页";
                break;
        }
        cell.contentConfiguration = content;
        return cell;
    }

    if (indexPath.section == CNLiteAccountSectionAutoImport) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        UIListContentConfiguration *content = [UIListContentConfiguration cellConfiguration];
        if (indexPath.row == 0) {
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            content.image = [UIImage systemImageNamed:@"doc.on.clipboard.fill"];
            content.imageProperties.tintColor = UIColor.systemBlueColor;
            content.text = @"打开时自动识别并添加单号";
            UISwitch *toggle = [[UISwitch alloc] init];
            toggle.on = [CNLiteAutoImporter sharedImporter].enabled;
            [toggle addTarget:self action:@selector(autoImportSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
        } else if (indexPath.row == 1) {
            content.image = [UIImage systemImageNamed:@"sparkles"];
            content.imageProperties.tintColor = UIColor.systemIndigoColor;
            content.text = @"立即识别剪贴板并添加";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            content.image = [UIImage systemImageNamed:@"plus.circle.fill"];
            content.imageProperties.tintColor = UIColor.systemGreenColor;
            content.text = @"手动输入 / 扫描添加单号";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
        cell.contentConfiguration = content;
        return cell;
    }

    // History section
    NSInteger maxVisible = (NSInteger)MIN(self.history.count, 8);
    if (indexPath.row < maxVisible) {
        NSDictionary<NSString *, NSString *> *entry = self.history[indexPath.row];
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
        content.image = [UIImage systemImageNamed:@"shippingbox"];
        content.imageProperties.tintColor = UIColor.systemBlueColor;
        content.text = entry[@"mailNo"] ?: @"";
        content.secondaryText = [NSString stringWithFormat:@"%@ · %@", entry[@"courier"] ?: @"快递", entry[@"time"] ?: @""];
        content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        cell.contentConfiguration = content;
        return cell;
    } else {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        UIListContentConfiguration *content = [UIListContentConfiguration cellConfiguration];
        content.text = @"清空自动添加记录与去重缓存";
        content.textProperties.color = UIColor.systemRedColor;
        content.textProperties.alignment = UIListContentTextAlignmentCenter;
        cell.contentConfiguration = content;
        return cell;
    }
}

#pragma mark - Actions

- (void)autoImportSwitchChanged:(UISwitch *)sender {
    [CNLiteAutoImporter sharedImporter].enabled = sender.isOn;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];

    if (indexPath.section == CNLiteAccountSectionProfile && indexPath.row > 0) {
        if (self.loggedIn) {
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"退出登录"
                                                                           message:@"确定要退出当前菜鸟账号吗？"
                                                                    preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
            [alert addAction:[UIAlertAction actionWithTitle:@"退出登录" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
                CNLiteTriggerNativeLogout();
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [self reloadAccountState];
                    CNLiteRefreshPackageList();
                    CNLiteReloadSendPage();
                });
            }]];
            [self presentViewController:alert animated:YES completion:nil];
            return;
        }

        CNLiteLoginMethod method = CNLiteLoginMethodAutoUI;
        switch (indexPath.row) {
            case 1: method = CNLiteLoginMethodAutoUI; break;
            case 2: method = CNLiteLoginMethodSMS; break;
            case 3: method = CNLiteLoginMethodTaobaoSSO; break;
            case 4: method = CNLiteLoginMethodAppleID; break;
            case 5: method = CNLiteLoginMethodGuideVC; break;
            default: break;
        }
        __weak typeof(self) weakSelf = self;
        CNLiteTriggerLoginWithMethod(method, ^(BOOL success) {
            [weakSelf reloadAccountState];
            if (success) {
                CNLiteRefreshPackageList();
                CNLiteReloadSendPage();
            }
        });
        return;
    }

    if (indexPath.section == CNLiteAccountSectionAutoImport) {
        if (indexPath.row == 1) {
            [[CNLiteAutoImporter sharedImporter] checkClipboardForce:YES showNoMatchToast:YES];
        } else if (indexPath.row == 2) {
            UIViewController *addVC = CNLiteCreateManualAddViewController();
            if (addVC) {
                addVC.hidesBottomBarWhenPushed = YES;
                [self.navigationController pushViewController:addVC animated:YES];
            }
        }
        return;
    }

    if (indexPath.section == CNLiteAccountSectionHistory) {
        NSInteger maxVisible = (NSInteger)MIN(self.history.count, 8);
        if (indexPath.row == maxVisible) {
            [[CNLiteAutoImporter sharedImporter] clearImportHistory];
            [self reloadAccountState];
            [CNLiteGlassUI showToast:@"已清空自动添加记录"
                     systemImageName:@"trash"
                           tintColor:UIColor.secondaryLabelColor
                              action:nil];
        }
    }
}

@end
