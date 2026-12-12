#import "Headers/YTMBrowseViewController.h"
#import "Headers/YTPivotBarView.h"
#import "Headers/YTIPivotBarSupportedRenderers.h"
#import "Headers/YTAssetLoader.h"
#import "Prefs/YTMDownloads.h"
#import <objc/runtime.h>

// Defensive rewrite for YouTube Music 9.49+:
// - The pivot renderer / browse endpoint objects are private and change
//   between app versions, so every touch is guarded (class, selector,
//   type and @try/@catch). A failure must degrade to "no downloads tab",
//   never crash the app.
// - The navigation endpoint may only be set after viewDidLoad on newer
//   versions, so installation is retried from viewWillAppear. Without
//   this the app tries to load the unknown FEytmu_downloads browse page
//   from the server when the tab is tapped.
// - Repeated setRenderer: calls must not stack duplicate tab items.

static BOOL YTMU(NSString *key) {
    NSDictionary *YTMUltimateDict = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"YTMUltimate"];
    return [YTMUltimateDict[key] boolValue];
}

static BOOL YTMUDownloadsTabEnabled(void) {
    return YTMU(@"YTMUltimateIsEnabled") && !YTMU(@"hideDownloadsTab");
}

static NSString *YTMUDownloadsTitle(void) {
    NSString *title = nil;
    @try { title = LOC(@"DOWNLOADS"); } @catch (__unused NSException *e) {}
    return title.length ? title : @"Downloads";
}

%hook YTMPivotBarItemStyle
- (UIImage *)pivotBarItemIconImageWithIconType:(int)type color:(UIColor *)color useNewIcons:(BOOL)isNew selected:(BOOL)isSelected {
    if (type == 1 || type == 2) {
        @try {
            NSString *imageName = isSelected ? @"icons/downloads_selected" : @"icons/downloads";
            if (type == 2) imageName = isSelected ? @"icons/downloads_cairo_selected" : @"icons/downloads_cairo";

            Class loaderClass = NSClassFromString(@"YTAssetLoader");
            NSBundle *bundle = NSBundle.ytmu_defaultBundle;
            if (loaderClass && bundle) {
                YTAssetLoader *al = [[loaderClass alloc] initWithBundle:bundle];
                UIImage *image = [al imageNamed:imageName];
                if (image) return image;
            }
        } @catch (__unused NSException *e) {}
    }

    return %orig;
}
%end

// https://gist.github.com/BandarHL/dce564ab717bed93d479fe849d654c75
%hook YTPivotBarView
- (void)setRenderer:(YTIPivotBarRenderer *)renderer {
    if (renderer && YTMUDownloadsTabEnabled()) {
        @try {
            id items = nil;
            if ([renderer respondsToSelector:@selector(itemsArray)]) {
                items = [(id)renderer itemsArray];
            }
            if ([items isKindOfClass:[NSArray class]]) {
                BOOL alreadyAdded = NO;
                for (id entry in (NSArray *)items) {
                    @try {
                        id barItem = [entry respondsToSelector:@selector(pivotBarItemRenderer)]
                            ? [entry pivotBarItemRenderer] : nil;
                        id pivotId = [barItem respondsToSelector:@selector(pivotIdentifier)]
                            ? [barItem pivotIdentifier] : nil;
                        if ([pivotId isEqual:@"FEytmu_downloads"]) { alreadyAdded = YES; break; }
                    } @catch (__unused NSException *e) {}
                }

                Class iconClass = NSClassFromString(@"YTIIcon");
                Class endpointClass = NSClassFromString(@"YTIBrowseEndpoint");
                Class commandClass = NSClassFromString(@"YTICommand");
                Class accessibilityDataClass = NSClassFromString(@"YTIAccessibilityData");
                Class accessibilityClass = NSClassFromString(@"YTIAccessibilitySupportedDatas");
                Class itemClass = NSClassFromString(@"YTIPivotBarItemRenderer");
                Class supportedClass = NSClassFromString(@"YTIPivotBarSupportedRenderers");
                Class formattedClass = NSClassFromString(@"YTIFormattedString");

                if (!alreadyAdded && iconClass && endpointClass && commandClass &&
                    accessibilityDataClass && accessibilityClass && itemClass &&
                    supportedClass && formattedClass) {
                    YTIIcon *ytmuIcon = [iconClass new];
                    ytmuIcon.iconType = 1;
                    if ([[renderer description] containsString:@"TAB_BOOKMARK"]) {
                        ytmuIcon.iconType = 2;
                    }

                    YTIBrowseEndpoint *ytmuBrowseEndpoint = [endpointClass new];
                    ytmuBrowseEndpoint.browseId = @"FEytmu_downloads";

                    YTICommand *ytmuCommand = [commandClass new];
                    ytmuCommand.browseEndpoint = ytmuBrowseEndpoint;

                    YTIAccessibilityData *ytmuData = [accessibilityDataClass new];
                    ytmuData.label = YTMUDownloadsTitle();

                    YTIAccessibilitySupportedDatas *ytmuAccessibility = [accessibilityClass new];
                    ytmuAccessibility.accessibilityData = ytmuData;

                    YTIPivotBarItemRenderer *barItem = [[itemClass alloc] init];
                    barItem.pivotIdentifier = @"FEytmu_downloads";
                    barItem.targetId = @"pivot-ytmu-downloads";
                    barItem.title = [formattedClass formattedStringWithString:YTMUDownloadsTitle()];
                    barItem.icon = ytmuIcon;
                    barItem.navigationEndpoint = ytmuCommand;
                    barItem.accessibility = ytmuAccessibility;

                    YTIPivotBarSupportedRenderers *ytmuRenderer = [supportedClass new];
                    ytmuRenderer.pivotBarItemRenderer = barItem;

                    if ([items isKindOfClass:[NSMutableArray class]]) {
                        [(NSMutableArray *)items addObject:ytmuRenderer];
                    } else if ([renderer respondsToSelector:@selector(setItemsArray:)]) {
                        NSMutableArray *mutableItems = [items mutableCopy];
                        [mutableItems addObject:ytmuRenderer];
                        [(id)renderer performSelector:@selector(setItemsArray:) withObject:mutableItems];
                    }
                }
            }
        } @catch (__unused NSException *e) {}
    }

    %orig(renderer);
}
%end

static void YTMUInstallDownloadsIfNeeded(UIViewController *host) {
    if (!host || !YTMUDownloadsTabEnabled()) return;
    static const void *kYTMUDownloadsInstalledKey = &kYTMUDownloadsInstalledKey;
    if (objc_getAssociatedObject(host, kYTMUDownloadsInstalledKey)) return;

    @try {
        YTICommand *navEndpoint = nil;
        for (NSString *ivarName in @[@"_navigationEndpoint", @"_navEndpoint"]) {
            if (class_getInstanceVariable([host class], ivarName.UTF8String) != NULL) {
                @try {
                    id value = [host valueForKey:ivarName];
                    if (value) { navEndpoint = value; break; }
                } @catch (__unused NSException *e) {}
            }
        }
        if (!navEndpoint && [host respondsToSelector:@selector(navigationEndpoint)]) {
            @try { navEndpoint = [(id)host navigationEndpoint]; }
            @catch (__unused NSException *e) {}
        }

        id browseEndpoint = [navEndpoint respondsToSelector:@selector(browseEndpoint)]
            ? navEndpoint.browseEndpoint : nil;
        id browseId = [browseEndpoint respondsToSelector:@selector(browseId)]
            ? [browseEndpoint browseId] : nil;
        if (![browseId isEqual:@"FEytmu_downloads"]) return;

        for (UIViewController *child in host.childViewControllers) {
            if ([child isKindOfClass:[YTMDownloads class]]) {
                objc_setAssociatedObject(host, kYTMUDownloadsInstalledKey, @YES,
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                return;
            }
        }

        YTMDownloads *ytmuDownloadsVC = [[YTMDownloads alloc] init];
        [host addChildViewController:ytmuDownloadsVC];
        ytmuDownloadsVC.view.frame = host.view.bounds;
        ytmuDownloadsVC.view.autoresizingMask =
            UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [host.view addSubview:ytmuDownloadsVC.view];
        [host.view endEditing:YES];
        [ytmuDownloadsVC didMoveToParentViewController:host];
        objc_setAssociatedObject(host, kYTMUDownloadsInstalledKey, @YES,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (__unused NSException *e) {}
}

%hook YTMBrowseViewController
- (void)viewDidLoad {
    %orig;
    YTMUInstallDownloadsIfNeeded(self);
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    YTMUInstallDownloadsIfNeeded(self);
}
%end
