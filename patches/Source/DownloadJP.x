// YTMusicPro 1.0.2 additions:
// 1. Japanese download dialogs: exact-match / pattern replacement at the
//    presentation layer only (UIAlertController, UIAlertAction,
//    YTAlertView, YTActionSheetAction, tab formatted string, HUD labels).
//    No broad text rewriting: unknown strings pass through untouched.
// 2. Downloads also copied to Photos: scans Documents for new video files
//    and copies them via PHPhotoLibrary. Originals are never moved or
//    deleted, so the in-app Downloads tab keeps working. Audio files
//    (m4a/mp3) cannot be saved to Photos and are skipped.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

#pragma mark - Translation

static NSDictionary<NSString *, NSString *> *YTMJPExact(void) {
    static NSDictionary *dict = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dict = @{
            @"Don't rush brilliance": @"ちょっと待って",
            @"Required to play the song to extract the link":
                @"リンクを取得するには曲を再生する必要があります",
            @"Download All Playlist Tracks": @"プレイリストの全曲をダウンロード",
            @"How would you like to save this playlist?":
                @"このプレイリストをどう保存しますか？",
            @"Separate Songs": @"曲ごとに保存",
            @"Custom Offline Playlist": @"カスタムオフラインプレイリスト",
            @"Cancel": @"キャンセル",
            @"Playlist Not Found": @"プレイリストが見つかりません",
            @"YouTube Music returned no tracks for this playlist. No current or suggested track was downloaded.":
                @"このプレイリストの曲がYouTube Musicから返されませんでした。現在の曲もおすすめの曲もダウンロードされていません。",
            @"Could not find this playlist's ID. No tracks were downloaded.":
                @"プレイリストのIDが見つかりませんでした。曲はダウンロードされていません。",
            @"Unable to Start Download": @"ダウンロードを開始できません",
            @"Could not find a view controller to show the download options.":
                @"ダウンロードの選択肢を表示できませんでした。",
            @"Fetching playlist tracks...": @"プレイリストの曲を取得中…",
            @"Playlist Download Complete": @"プレイリストのダウンロード完了",
            @"Downloads": @"ダウンロード",
            @"Download audio": @"音声をダウンロード",
            @"Download cover image": @"カバー画像をダウンロード",
            @"Download (Premium required)": @"ダウンロード（プレミアムが必要）",
            @"Show All Downloads": @"すべてのダウンロードを表示",
            @"Delete All Downloads": @"すべてのダウンロードを削除",
            @"+ Create New Playlist": @"+ 新しいプレイリストを作成",
            @"Play Playlist": @"プレイリストを再生",
            @"Shuffle Playlist": @"シャッフル再生",
            @"View Tracks": @"曲を表示",
            @"Delete Playlist": @"プレイリストを削除",
            @"Create": @"作成",
        };
    });
    return dict;
}

static NSString *YTMJPTranslate(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) return text;
    @try {
        NSString *exact = YTMJPExact()[text];
        if (exact) return exact;

        // Formatted download progress / completion strings.
        static NSArray<NSArray<NSString *> *> *patterns = nil;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            patterns = @[
                @[@"^Downloading \\((\\d+)/(\\d+)\\): (.*)$",
                  @"ダウンロード中（$1/$2）：$3"],
                @[@"^Downloading Separate Songs \\((\\d+) tracks\\)\\.\\.\\.$",
                  @"曲を個別にダウンロード中（$1曲）…"],
                @[@"^Saving Custom Offline Playlist \\((\\d+) tracks\\)\\.\\.\\.$",
                  @"カスタムオフラインプレイリストを保存中（$1曲）…"],
                @[@"^Successfully downloaded (\\d+) songs separately\\.$",
                  @"$1曲を個別にダウンロードしました。"],
                @[@"^Successfully saved (\\d+) tracks to the custom offline playlist '(.+)'\\.$",
                  @"$1曲をカスタムオフラインプレイリスト「$2」に保存しました。"],
                @[@"^Downloaded (\\d+) songs separately\\. (\\d+) failed\\. Last error: (.*)$",
                  @"$1曲を個別にダウンロードしました。$2曲失敗。エラー：$3"],
                @[@"^Saved (\\d+) tracks to '(.+)'\\. (\\d+) failed\\. Last error: (.*)$",
                  @"$1曲を「$2」に保存しました。$3曲失敗。エラー：$4"],
            ];
        });
        for (NSArray<NSString *> *pair in patterns) {
            NSRegularExpression *re =
                [NSRegularExpression regularExpressionWithPattern:pair[0]
                                                          options:0
                                                            error:nil];
            NSTextCheckingResult *m =
                [re firstMatchInString:text
                               options:0
                                 range:NSMakeRange(0, text.length)];
            if (m) {
                return [re stringByReplacingMatchesInString:text
                                                    options:0
                                                      range:NSMakeRange(0, text.length)
                                               withTemplate:pair[1]];
            }
        }
    } @catch (__unused NSException *e) {}
    return text;
}

#pragma mark - Presentation hooks (manual, existence-guarded)

static void YTMJPSwizzle(Class cls, SEL sel, BOOL isClassMethod, id block) {
    if (!cls || !sel || !block) return;
    Class target = isClassMethod ? object_getClass(cls) : cls;
    Method method = class_getInstanceMethod(target, sel);
    if (!method) return;
    method_setImplementation(method, imp_implementationWithBlock(block));
}

static void YTMJPInstallHooks(void) {
    // UIAlertController title/message
    {
        SEL sel = @selector(alertControllerWithTitle:message:preferredStyle:);
        Method m = class_getClassMethod([UIAlertController class], sel);
        if (m) {
            IMP orig = method_getImplementation(m);
            YTMJPSwizzle([UIAlertController class], sel, YES,
                ^id(id self_, NSString *title, NSString *message, NSInteger style) {
                    return ((id (*)(id, SEL, id, id, NSInteger))orig)(
                        self_, sel, YTMJPTranslate(title), YTMJPTranslate(message), style);
                });
        }
    }
    // UIAlertAction title
    {
        SEL sel = @selector(actionWithTitle:style:handler:);
        Method m = class_getClassMethod([UIAlertAction class], sel);
        if (m) {
            IMP orig = method_getImplementation(m);
            YTMJPSwizzle([UIAlertAction class], sel, YES,
                ^id(id self_, NSString *title, NSInteger style, id handler) {
                    return ((id (*)(id, SEL, id, NSInteger, id))orig)(
                        self_, sel, YTMJPTranslate(title), style, handler);
                });
        }
    }
    // YTAlertView title/subtitle
    Class alertView = NSClassFromString(@"YTAlertView");
    if (alertView) {
        for (NSString *name in @[@"setTitle:", @"setSubtitle:"]) {
            SEL sel = NSSelectorFromString(name);
            Method m = class_getInstanceMethod(alertView, sel);
            if (!m) continue;
            IMP orig = method_getImplementation(m);
            YTMJPSwizzle(alertView, sel, NO, ^(id self_, NSString *text) {
                ((void (*)(id, SEL, id))orig)(self_, sel, YTMJPTranslate(text));
            });
        }
    }
    // YTActionSheetAction titles
    Class sheetAction = NSClassFromString(@"YTActionSheetAction");
    if (sheetAction) {
        SEL sel1 = @selector(actionWithTitle:iconImage:style:handler:);
        Method m1 = class_getClassMethod(sheetAction, sel1);
        if (m1) {
            IMP orig = method_getImplementation(m1);
            YTMJPSwizzle(sheetAction, sel1, YES,
                ^id(id self_, NSString *title, id icon, NSInteger style, id handler) {
                    return ((id (*)(id, SEL, id, id, NSInteger, id))orig)(
                        self_, sel1, YTMJPTranslate(title), icon, style, handler);
                });
        }
        SEL sel2 = @selector(actionWithTitle:iconImage:secondaryIconImage:accessibilityIdentifier:handler:);
        Method m2 = class_getClassMethod(sheetAction, sel2);
        if (m2) {
            IMP orig = method_getImplementation(m2);
            YTMJPSwizzle(sheetAction, sel2, YES,
                ^id(id self_, NSString *title, id icon, id icon2, id accId, id handler) {
                    return ((id (*)(id, SEL, id, id, id, id, id))orig)(
                        self_, sel2, YTMJPTranslate(title), icon, icon2, accId, handler);
                });
        }
    }
    // Downloads tab label (formatted string, exact "Downloads" only)
    Class formatted = NSClassFromString(@"YTIFormattedString");
    if (formatted) {
        SEL sel = @selector(formattedStringWithString:);
        Method m = class_getClassMethod(formatted, sel);
        if (m) {
            IMP orig = method_getImplementation(m);
            YTMJPSwizzle(formatted, sel, YES, ^id(id self_, NSString *text) {
                NSString *translated =
                    [text isEqualToString:@"Downloads"] ? @"ダウンロード" : text;
                return ((id (*)(id, SEL, id))orig)(self_, sel, translated);
            });
        }
    }
    // HUD / label text: exact-match and known patterns only, else untouched.
    {
        SEL sel = @selector(setText:);
        Method m = class_getInstanceMethod([UILabel class], sel);
        if (m) {
            IMP orig = method_getImplementation(m);
            YTMJPSwizzle([UILabel class], sel, NO, ^(id self_, NSString *text) {
                NSString *translated = text;
                @try {
                    if ([text isKindOfClass:[NSString class]] && text.length > 0 &&
                        (YTMJPExact()[text] ||
                         [text hasPrefix:@"Downloading"] ||
                         [text hasPrefix:@"Saving Custom"] ||
                         [text hasPrefix:@"Successfully"] ||
                         [text hasPrefix:@"Downloaded "] ||
                         [text hasPrefix:@"Saved "] ||
                         [text hasPrefix:@"Fetching playlist"])) {
                        translated = YTMJPTranslate(text);
                    }
                } @catch (__unused NSException *e) {}
                ((void (*)(id, SEL, id))orig)(self_, sel, translated);
            });
        }
    }
}

#pragma mark - Copy downloaded videos to Photos

static NSMutableSet<NSString *> *YTMPhotosSeen(void) {
    static NSMutableSet *seen = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray *saved = [[NSUserDefaults standardUserDefaults]
            arrayForKey:@"YTMProPhotosSeen"];
        seen = [NSMutableSet setWithArray:saved ?: @[]];
    });
    return seen;
}

static void YTMPhotosSaveSeen(void) {
    [[NSUserDefaults standardUserDefaults]
        setObject:YTMPhotosSeen().allObjects forKey:@"YTMProPhotosSeen"];
}

static BOOL YTMHasPhotoUsageDescription(void) {
    @try {
        NSString *path = [[[NSBundle mainBundle] bundlePath]
            stringByAppendingPathComponent:@"Info.plist"];
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:path];
        return info[@"NSPhotoLibraryAddUsageDescription"] != nil;
    } @catch (__unused NSException *e) {
        return NO;
    }
}

static void YTMSaveVideoToPhotos(NSURL *url, NSString *signature) {
    @try {
        dlopen("/System/Library/Frameworks/Photos.framework/Photos", RTLD_LAZY);
        Class libraryClass = NSClassFromString(@"PHPhotoLibrary");
        Class requestClass = NSClassFromString(@"PHAssetChangeRequest");
        if (!libraryClass || !requestClass) return;

        void (^save)(void) = ^{
            id library = ((id (*)(id, SEL))objc_msgSend)(
                libraryClass, @selector(sharedPhotoLibrary));
            void (^changes)(void) = ^{
                ((id (*)(id, SEL, id))objc_msgSend)(
                    requestClass,
                    @selector(creationRequestForAssetFromVideoAtFileURL:), url);
            };
            void (^done)(BOOL, NSError *) = ^(BOOL success, NSError *error) {
                [YTMPhotosSeen() addObject:signature];
                YTMPhotosSaveSeen();
            };
            ((void (*)(id, SEL, id, id))objc_msgSend)(
                library, @selector(performChanges:completionHandler:),
                changes, done);
        };

        // PHAuthorizationStatus: 0 notDetermined, 1 restricted, 2 denied,
        // 3 authorized, 4 limited. Access level 1 = addOnly.
        NSInteger status = ((NSInteger (*)(id, SEL, NSInteger))objc_msgSend)(
            libraryClass, @selector(authorizationStatusForAccessLevel:), 1);
        if (status == 3 || status == 4) {
            save();
        } else if (status == 0 && YTMHasPhotoUsageDescription()) {
            void (^handler)(NSInteger) = ^(NSInteger granted) {
                if (granted == 3 || granted == 4) save();
            };
            ((void (*)(id, SEL, NSInteger, id))objc_msgSend)(
                libraryClass,
                @selector(requestAuthorizationForAccessLevel:handler:),
                1, handler);
        }
        // Without usage description we never request (TCC crash); the file
        // stays in Documents and is retried on a later launch.
    } @catch (__unused NSException *e) {}
}

static void YTMScanDownloadsForPhotos(void) {
    @try {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        BOOL initialized = [defaults boolForKey:@"YTMProPhotosInit"];
        NSString *docs = NSSearchPathForDirectoriesInDomains(
            NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        if (!docs) return;
        NSSet<NSString *> *exts =
            [NSSet setWithArray:@[@"mp4", @"mov", @"m4v"]];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSDirectoryEnumerator *en =
            [fm enumeratorAtURL:[NSURL fileURLWithPath:docs]
                includingPropertiesForKeys:@[NSURLFileSizeKey,
                                             NSURLContentModificationDateKey]
                                   options:NSDirectoryEnumerationSkipsHiddenFiles
                              errorHandler:nil];
        BOOL changed = NO;
        for (NSURL *url in en) {
            if (en.level > 4) { [en skipDescendants]; continue; }
            if (![exts containsObject:url.pathExtension.lowercaseString]) continue;
            NSNumber *size = nil;
            NSDate *mtime = nil;
            [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
            [url getResourceValue:&mtime
                           forKey:NSURLContentModificationDateKey
                            error:nil];
            if (!size || size.unsignedLongLongValue == 0) continue;
            NSString *signature =
                [NSString stringWithFormat:@"%@|%@", url.lastPathComponent, size];
            if ([YTMPhotosSeen() containsObject:signature]) continue;
            if (!initialized) {
                // First run: mark existing files as seen, don't dump the
                // whole library into Photos.
                [YTMPhotosSeen() addObject:signature];
                changed = YES;
                continue;
            }
            if (mtime && [[NSDate date] timeIntervalSinceDate:mtime] < 4) {
                continue;  // still being written
            }
            YTMSaveVideoToPhotos(url, signature);
        }
        if (!initialized) {
            [defaults setBool:YES forKey:@"YTMProPhotosInit"];
            changed = YES;
        }
        if (changed) YTMPhotosSaveSeen();
    } @catch (__unused NSException *e) {}
}

%ctor {
    @autoreleasepool {
        YTMJPInstallHooks();
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSTimer scheduledTimerWithTimeInterval:5.0
                                            repeats:YES
                                              block:^(__unused NSTimer *timer) {
                dispatch_async(
                    dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                        YTMScanDownloadsForPhotos();
                    });
            }];
        });
    }
}
