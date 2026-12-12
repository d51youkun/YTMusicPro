// YTMusicPro: IPA internal version = mod version (shown in AppNext My Apps,
// like the LINE build), while in-process the app declares the real base
// YouTube Music version to server / version checks.
//
// Packaging (main.yml) rewrites CFBundleShortVersionString/CFBundleVersion
// in the app + extensions to the mod version and drops YTMRealVersion.txt
// (real base version, e.g. 9.49.2) into the .app bundle. This tweak reads
// that file and answers version queries with the real version.

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static NSString *YTMRealVersion = nil;
static NSString *YTMModVersion = nil;

static void YTMLoadVersions(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        @try {
            NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
            NSString *realPath = [bundlePath stringByAppendingPathComponent:@"YTMRealVersion.txt"];
            NSString *real = [NSString stringWithContentsOfFile:realPath
                                                       encoding:NSUTF8StringEncoding
                                                          error:nil];
            real = [real stringByTrimmingCharactersInSet:
                        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (real.length > 0) YTMRealVersion = [real copy];

            // Read Info.plist directly from disk (bypasses our own hooks).
            NSString *plistPath = [bundlePath stringByAppendingPathComponent:@"Info.plist"];
            NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:plistPath];
            NSString *mod = info[@"CFBundleShortVersionString"];
            if ([mod isKindOfClass:[NSString class]] && mod.length > 0) {
                YTMModVersion = [mod copy];
            }
        } @catch (__unused NSException *e) {}
        if (!YTMRealVersion) YTMRealVersion = @"9.49.2";
    });
}

static BOOL YTMIsVersionKey(NSString *key) {
    return [key isEqualToString:@"CFBundleShortVersionString"] ||
           [key isEqualToString:@"CFBundleVersion"];
}

%hook NSBundle

- (id)objectForInfoDictionaryKey:(NSString *)key {
    @try {
        if (self == [NSBundle mainBundle] && YTMIsVersionKey(key)) {
            YTMLoadVersions();
            // Only spoof when plist carries the mod version; if a future
            // build ships the real version in plist, leave it alone.
            if (YTMModVersion && ![YTMModVersion isEqualToString:YTMRealVersion]) {
                return YTMRealVersion;
            }
        }
    } @catch (__unused NSException *e) {}
    return %orig;
}

- (NSDictionary *)infoDictionary {
    NSDictionary *orig = %orig;
    @try {
        if (self == [NSBundle mainBundle] && orig) {
            YTMLoadVersions();
            if (YTMModVersion && ![YTMModVersion isEqualToString:YTMRealVersion] &&
                [orig[@"CFBundleShortVersionString"] isEqual:YTMModVersion]) {
                NSMutableDictionary *copy = [orig mutableCopy];
                copy[@"CFBundleShortVersionString"] = YTMRealVersion;
                copy[@"CFBundleVersion"] = YTMRealVersion;
                return [copy copy];
            }
        }
    } @catch (__unused NSException *e) {}
    return orig;
}

%end

// YTVersionUtils (present in 9.49.2 binary): hook version getters only if
// they exist, and only rewrite a result equal to the mod version.
static void YTMHookVersionGetter(Class cls, SEL sel, BOOL isClassMethod) {
    if (!cls || !sel) return;
    Class target = isClassMethod ? object_getClass(cls) : cls;
    Method method = class_getInstanceMethod(target, sel);
    if (!method) return;
    IMP origIMP = method_getImplementation(method);
    IMP newIMP = imp_implementationWithBlock(^id(id self_) {
        id result = ((id (*)(id, SEL))origIMP)(self_, sel);
        @try {
            if ([result isKindOfClass:[NSString class]]) {
                YTMLoadVersions();
                if (YTMModVersion && [result isEqualToString:YTMModVersion] &&
                    ![YTMModVersion isEqualToString:YTMRealVersion]) {
                    return YTMRealVersion;
                }
            }
        } @catch (__unused NSException *e) {}
        return result;
    });
    method_setImplementation(method, newIMP);
}

%ctor {
    @autoreleasepool {
        YTMLoadVersions();
        Class utils = NSClassFromString(@"YTVersionUtils");
        if (utils) {
            NSArray<NSString *> *names = @[@"appVersion", @"clientVersion",
                                           @"versionString", @"bundleVersion",
                                           @"marketingVersion", @"version"];
            for (NSString *name in names) {
                SEL sel = NSSelectorFromString(name);
                YTMHookVersionGetter(utils, sel, YES);
                YTMHookVersionGetter(utils, sel, NO);
            }
        }
    }
}
