#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface NXTrollStoreSupport : NSObject

+ (BOOL)isTrollStoreAvailable;
+ (BOOL)useTrollStoreMode;
+ (nullable NSString *)projectEntitlementsPathForProjectPath:(NSString *)projectPath error:(NSError **)error;
+ (BOOL)signExecutableAtPath:(NSString *)executablePath entitlementsPath:(NSString *)entitlementsPath error:(NSError **)error;
+ (BOOL)installIpaAtPath:(NSString *)ipaPath error:(NSError **)error;
+ (BOOL)installAppBundleAtPath:(NSString *)bundlePath error:(NSError **)error;
+ (BOOL)uninstallApplicationWithBundleIdentifier:(NSString *)bundleIdentifier error:(NSError **)error;
+ (BOOL)refreshIconCache:(NSError **)error;
+ (BOOL)openApplicationWithBundleIdentifier:(NSString *)bundleIdentifier error:(NSError **)error;
+ (NSString *)preferredLdidPath;
+ (BOOL)patchSwiftUICoreIfNeededAtPath:(NSString *)executablePath deploymentTarget:(nullable NSString *)deploymentTarget error:(NSError **)error;
+ (int)spawnRootBinary:(NSString *)path arguments:(NSArray<NSString *> *)arguments output:(NSString * _Nullable * _Nullable)output;

@end

NS_ASSUME_NONNULL_END
