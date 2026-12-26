//
//  SharedGroupsFix.m
//  Feather
//
//  Added to apps signed with Fix Shared App Data. The system only lets an app use the
//  app groups its certificate allows, so when the app asks for any other, this asks for
//  an allowed one instead. The app and all its extensions have it, so they end up with
//  the same one.
//
//  Built by the Makefile, without ARC.
//

#import <Foundation/Foundation.h>
#import <TargetConditionals.h>
#import <objc/runtime.h>

/// The groups the app was signed with, in its Info.plist. The first is used in place of others.
static NSArray<NSString *> *allowedGroups;

static NSString *AllowedGroup(NSString *group) {
	if (
		![group isKindOfClass:NSString.class]
		|| ![group hasPrefix:@"group."]
		|| [group hasPrefix:@"group.com.apple."]
		|| [allowedGroups containsObject:group]
	) {
		return group;
	}
	return allowedGroups.firstObject;
}

static NSURL *(*originalContainer)(id, SEL, NSString *);
static NSURL *Container(id self, SEL _cmd, NSString *group) {
	NSString *allowed = AllowedGroup(group);
	NSURL *url = originalContainer(self, _cmd, allowed);
#if !TARGET_OS_TV // where only Library/Caches can be written to
	if (url && allowed != group) {
		// Other apps signed with the same certificate can have the same group, so this
		// keeps their files apart.
		url = [[url URLByAppendingPathComponent:@"FeatherSharedGroups" isDirectory:YES]
			URLByAppendingPathComponent:group isDirectory:YES];
		// The system makes this one too.
		[self createDirectoryAtURL:[url URLByAppendingPathComponent:@"Library/Caches" isDirectory:YES]
			withIntermediateDirectories:YES attributes:nil error:nil];
	}
#endif
	return url;
}

static id (*originalInit)(id, SEL, NSString *);
static id Init(id self, SEL _cmd, NSString *suite) {
	return originalInit(self, _cmd, AllowedGroup(suite));
}

static void (*originalAdd)(id, SEL, NSString *);
static void Add(id self, SEL _cmd, NSString *suite) {
	originalAdd(self, _cmd, AllowedGroup(suite));
}

static void (*originalRemove)(id, SEL, NSString *);
static void Remove(id self, SEL _cmd, NSString *suite) {
	originalRemove(self, _cmd, AllowedGroup(suite));
}

static void (*originalSession)(id, SEL, NSString *);
static void Session(id self, SEL _cmd, NSString *group) {
	originalSession(self, _cmd, AllowedGroup(group));
}

static void Replace(Class type, SEL name, void *replacement, void *original) {
	Method method = class_getInstanceMethod(type, name);
	if (method) {
		// First, as another thread could call it right away.
		*(IMP *)original = method_getImplementation(method);
		method_setImplementation(method, (IMP)replacement);
	}
}

__attribute__((constructor)) static void Start(void) {
	@autoreleasepool {
		NSArray *groups = [NSBundle.mainBundle objectForInfoDictionaryKey:@"FeatherSharedGroups"];
		if (![groups isKindOfClass:NSArray.class] || groups.count == 0) {
			return;
		}
		allowedGroups = [groups copy];
		
		Replace(NSFileManager.class, @selector(containerURLForSecurityApplicationGroupIdentifier:), Container, &originalContainer);
		Replace(NSUserDefaults.class, @selector(initWithSuiteName:), Init, &originalInit);
		Replace(NSUserDefaults.class, @selector(addSuiteNamed:), Add, &originalAdd);
		Replace(NSUserDefaults.class, @selector(removeSuiteNamed:), Remove, &originalRemove);
		Replace(NSURLSessionConfiguration.class, @selector(setSharedContainerIdentifier:), Session, &originalSession);
	}
}
