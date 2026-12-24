#import <Foundation/Foundation.h>
#import <Security/Security.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

// Socket.getRawOption reads the token from the accepted socket in Dart.
_Static_assert(SOL_LOCAL == 0 && LOCAL_PEERTOKEN == 6 && sizeof(audit_token_t) == 32,
               "Update the Darwin socket option in group.dart");

extern bool s1CheckIdentity(SecCodeRef guest, const char *identifier);

static bool checkCode(NSDictionary *attributes, NSString *role, NSString *identity, NSURL *expected) {
#ifdef S1_RUNNER
    // The sandboxed launcher cannot read the outer app or browser on disk.
    // Resolve their running code through Security.framework instead.
    NSMutableDictionary *dynamic = [attributes mutableCopy];
    dynamic[(__bridge NSString *)kSecGuestAttributeDynamicCode] = @YES;
    attributes = dynamic;
#endif
    SecCodeRef guest = NULL;
    OSStatus status = SecCodeCopyGuestWithAttributes(
        NULL, (__bridge CFDictionaryRef)attributes, kSecCSDefaultFlags, &guest);
    if (status != errSecSuccess) {
        NSLog(@"S1 rejected %@ peer during lookup (%d)", role, (int)status);
        return false;
    }
    if (expected) {
        if (!s1CheckIdentity(guest, identity.UTF8String)) {
            status = errSecCSReqFailed;
        }
    } else {
        // Chrome has its own Developer ID requirement, unrelated to AuthPass.
        SecRequirementRef requirement = NULL;
        status = SecRequirementCreateWithString((__bridge CFStringRef)identity,
                                                kSecCSDefaultFlags, &requirement);
        if (status == errSecSuccess) {
            status = SecCodeCheckValidity(guest, kSecCSDefaultFlags, requirement);
            CFRelease(requirement);
        }
    }
    CFURLRef path = NULL;
    if (status == errSecSuccess && expected) {
        status = SecCodeCopyPath(guest, kSecCSDefaultFlags, &path);
    }
    CFRelease(guest);
    NSURL *actual = CFBridgingRelease(path);
    if (status == errSecCSReqFailed) {
        NSLog(@"S1 rejected %@ peer signature", role);
        return false;
    }
    if (status != errSecSuccess || (expected && ![actual.path isEqualToString:expected.path])) {
        NSLog(@"S1 rejected %@ peer during verification (%d)", role, (int)status);
        return false;
    }
    return true;
}

static bool checkToken(const audit_token_t *token, NSString *role, NSString *identifier,
                       NSURL *expected) {
    NSData *data = [NSData dataWithBytes:token length:sizeof(*token)];
    if (!expected || !identifier.length) return false;
    return checkCode(@{(__bridge NSString *)kSecGuestAttributeAudit: data}, role, identifier, expected);
}

#ifdef S1_RUNNER
bool s1CheckRunner(int fd) {
    audit_token_t token;
    socklen_t size = sizeof(token);
    if (getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) || size != sizeof(token)) {
        return false;
    }
    // The launcher lives in <Runner>/Contents/Helpers/S1Bridge.app.
    NSURL *runner = NSBundle.mainBundle.bundleURL.URLByDeletingLastPathComponent
        .URLByDeletingLastPathComponent.URLByDeletingLastPathComponent;
    return checkToken(&token, @"Runner", @S1_RUNNER, runner);
}

#ifndef S1_PING_ONLY
bool s1CheckChrome(pid_t parent) {
    // Only the direct, live parent. Recheck after lookup to reject reparenting.
    NSString *rule = @"identifier \"com.google.Chrome\" and anchor apple generic "
        "and certificate 1[field.1.2.840.113635.100.6.2.6] "
        "and certificate leaf[field.1.2.840.113635.100.6.1.13] "
        "and certificate leaf[subject.OU] = \"EQHXZ8M8AV\"";
    return parent > 1 && getppid() == parent &&
        checkCode(@{(__bridge NSString *)kSecGuestAttributePid: @(parent)}, @"Chrome", rule, nil) &&
        getppid() == parent;
}
#endif

#else // Runner library
bool s1CheckPeer(const audit_token_t *token, bool runtime) {
    @autoreleasepool {
        NSString *identifier = [NSBundle.mainBundle.bundleIdentifier
            stringByAppendingString:runtime ? @".runtime" : @".bridge"];
        NSURL *helper = [NSBundle.mainBundle.bundleURL
            URLByAppendingPathComponent:@"Contents/Helpers/S1Bridge.app"];
        NSURL *expected = runtime
            ? [helper URLByAppendingPathComponent:@"Contents/MacOS/dartaotruntime"]
            : helper;
        return checkToken(token, runtime ? @"runtime" : @"launcher", identifier, expected);
    }
}
#endif
