#import <Foundation/Foundation.h>
#import <Security/Security.h>
#include <sys/un.h>

// Socket.getRawOption reads the token from the accepted socket in Dart.
_Static_assert(SOL_LOCAL == 0 && LOCAL_PEERTOKEN == 6 && sizeof(audit_token_t) == 32,
               "Update the Darwin socket option in group.dart");

bool s1CheckPeer(const audit_token_t *token, bool runtime) {
    @autoreleasepool {
        NSString *role = runtime ? @"runtime" : @"launcher";
        NSData *data = [NSData dataWithBytes:token length:sizeof(*token)];
        NSDictionary *attributes = @{(__bridge NSString *)kSecGuestAttributeAudit: data};
        SecCodeRef guest = NULL;
        OSStatus status = SecCodeCopyGuestWithAttributes(
            NULL, (__bridge CFDictionaryRef)attributes, kSecCSDefaultFlags, &guest);
        if (status != errSecSuccess) {
            NSLog(@"S1 rejected %@ peer during lookup (%d)", role, (int)status);
            return false;
        }
        NSString *identifier = [NSBundle.mainBundle.bundleIdentifier
            stringByAppendingString:runtime ? @".runtime" : @".bridge"];
        NSString *rule = [NSString stringWithFormat:
            @"anchor apple generic and certificate leaf[subject.OU] = \"64ZPC769JY\" "
             "and identifier \"%@\"", identifier];
        SecRequirementRef requirement = NULL;
        status = SecRequirementCreateWithString((__bridge CFStringRef)rule,
                                                kSecCSDefaultFlags, &requirement);
        if (status == errSecSuccess) {
            status = SecCodeCheckValidity(guest, kSecCSDefaultFlags, requirement);
            CFRelease(requirement);
        }
        CFURLRef path = NULL;
        if (status == errSecSuccess) {
            status = SecCodeCopyPath(guest, kSecCSDefaultFlags, &path);
        }
        CFRelease(guest);
        NSURL *actual = CFBridgingRelease(path);
        if (status == errSecCSReqFailed) {
            NSLog(@"S1 rejected %@ peer signature", role);
            return false;
        }
        NSURL *helper = [NSBundle.mainBundle.bundleURL
            URLByAppendingPathComponent:@"Contents/Helpers/S1Bridge.app"];
        NSURL *expected = runtime
            ? [helper URLByAppendingPathComponent:@"Contents/MacOS/dartaotruntime"]
            : helper;
        if (status != errSecSuccess || ![actual.path isEqualToString:expected.path]) {
            NSLog(@"S1 rejected %@ peer during verification (%d)", role, (int)status);
            return false;
        }
        return true;
    }
}
