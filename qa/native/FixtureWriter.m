// Disposable simulator QA app, never linked into or shipped with Field Tools.
#import <UIKit/UIKit.h>
#import <Photos/Photos.h>
#import <TargetConditionals.h>
#if !TARGET_OS_SIMULATOR
#error FixtureWriter is simulator-only.
#endif
@interface FixtureWriter : UIResponder <UIApplicationDelegate>
@property(strong, nonatomic) UIWindow *window;
@end
@implementation FixtureWriter
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    NSURL *fixture = [NSBundle.mainBundle URLForResource:@"public-fixture" withExtension:@"png"];
    // Add-only permission belongs solely to this test utility on a new simulator.
    // No enumeration, accounts, network, profile, or product permission changes.
    if (!fixture || [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelAddOnly] != PHAuthorizationStatusAuthorized) return YES;
    [PHPhotoLibrary.sharedPhotoLibrary performChanges:^{
        PHAssetCreationRequest *asset = [PHAssetCreationRequest creationRequestForAsset];
        PHAssetResourceCreationOptions *resource = [PHAssetResourceCreationOptions new];
        resource.originalFilename = @"FieldTools-public-fixture.png";
        [asset addResourceWithType:PHAssetResourceTypePhoto fileURL:fixture options:resource];
    } completionHandler:^(BOOL success, NSError *error){
        NSURL *marker = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:@"add-only-result"];
        [(success ? @"inserted" : @"not-inserted") writeToURL:marker atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    }];
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(FixtureWriter.class)); }
}
