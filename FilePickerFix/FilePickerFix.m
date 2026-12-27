//
//  FilePickerFix.m
//  Feather
//
//  Added to apps signed with Fix File Picker. Signed with another certificate, some apps
//  can't read the files you pick, and nothing happens. This has iOS give the app copies
//  instead, and copies what still comes from outside the app's own folder.
//
//  Based on the one in RyukSign by Ryuk (GPL-3.0),
//  https://github.com/faroukbmiled/RyukSign
//
//  Built by the Makefile, with ARC.
//

#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>

static BOOL IsInside(NSURL *url) {
	NSString *path = url.path.stringByResolvingSymlinksInPath;
	for (NSString *folder in @[NSHomeDirectory(), NSTemporaryDirectory()]) {
		if ([path hasPrefix:[folder.stringByResolvingSymlinksInPath stringByAppendingString:@"/"]]) return YES;
	}
	return NO;
}

/// A file the app can read, or the same one if it can't be copied. Folders are kept, as an
/// app that asks for one wants that one.
static NSURL *Readable(NSURL *url) {
	if (![url isKindOfClass:NSURL.class] || !url.isFileURL || IsInside(url)) {
		return url;
	}
	
	BOOL hasAccess = [url startAccessingSecurityScopedResource];
	NSURL *result = url;
	NSNumber *isFolder = nil, *isPackage = nil;
	[url getResourceValue:&isFolder forKey:NSURLIsDirectoryKey error:nil];
	[url getResourceValue:&isPackage forKey:NSURLIsPackageKey error:nil];
	
	if (!isFolder.boolValue || isPackage.boolValue) {
		NSFileManager *files = NSFileManager.defaultManager;
		NSURL *folder = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
			URLByAppendingPathComponent:[@"FilePickerFix-" stringByAppendingString:NSUUID.UUID.UUIDString] isDirectory:YES];
		NSURL *copy = [folder URLByAppendingPathComponent:url.lastPathComponent];
		if (
			[files createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil]
			&& [files copyItemAtURL:url toURL:copy error:nil]
		) {
			result = copy;
		}
	}
	
	if (hasAccess) [url stopAccessingSecurityScopedResource];
	return result;
}

/// Changes a method where it's defined, once.
static void Wrap(Class type, SEL name, id (^wrapper)(IMP original)) {
	static NSMutableSet<NSValue *> *wrapped;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ wrapped = [NSMutableSet set]; });
	
	Method method = class_getInstanceMethod(type, name);
	if (!method) return;
	IMP original = method_getImplementation(method);
	@synchronized (wrapped) {
		if ([wrapped containsObject:[NSValue valueWithPointer:original]]) return;
		IMP replacement = imp_implementationWithBlock(wrapper(original));
		[wrapped addObject:[NSValue valueWithPointer:replacement]];
		method_setImplementation(method, replacement);
	}
}

/// What the app gets the picked files with.
static void WrapDelegate(id delegate) {
	Class type = object_getClass(delegate);
	
	SEL several = @selector(documentPicker:didPickDocumentsAtURLs:);
	Wrap(type, several, ^id(IMP original) {
		return ^(id self, id picker, NSArray<NSURL *> *urls) {
			NSMutableArray *readable = [NSMutableArray array];
			for (NSURL *url in urls) [readable addObject:Readable(url)];
			((void (*)(id, SEL, id, id))original)(self, several, picker, readable);
		};
	});
	
	SEL one = @selector(documentPicker:didPickDocumentAtURL:);
	Wrap(type, one, ^id(IMP original) {
		return ^(id self, id picker, NSURL *url) {
			((void (*)(id, SEL, id, id))original)(self, one, picker, Readable(url));
		};
	});
}

/// iOS can't give an app a copy of a folder.
static BOOL HasFolder(NSArray *types) {
	for (id item in types) {
		UTType *type = [item isKindOfClass:NSString.class] ? [UTType typeWithIdentifier:item] : item;
		if ([type isKindOfClass:UTType.class] && [type conformsToType:UTTypeFolder]) return YES;
	}
	return NO;
}

__attribute__((constructor)) static void Start(void) {
	@autoreleasepool {
		Class picker = UIDocumentPickerViewController.class;
		
		SEL setDelegate = @selector(setDelegate:);
		Wrap(picker, setDelegate, ^id(IMP original) {
			return ^(id self, id delegate) {
				if (delegate) WrapDelegate(delegate);
				((void (*)(id, SEL, id))original)(self, setDelegate, delegate);
			};
		});
		
		// Initializers use up the object they're called on, and return one to own.
		SEL open = @selector(initForOpeningContentTypes:asCopy:);
		Wrap(picker, open, ^id(IMP original) {
			return ^id(__unsafe_unretained id self, NSArray *types, BOOL asCopy) {
				typedef id (*Init)(id, SEL, NSArray *, BOOL);
				return ((Init)original)(self, open, types, asCopy || !HasFolder(types));
			};
		});
		
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
		SEL old = @selector(initWithDocumentTypes:inMode:);
		Wrap(picker, old, ^id(IMP original) {
			return ^id(__unsafe_unretained id self, NSArray *types, NSUInteger mode) {
				typedef id (*Init)(id, SEL, NSArray *, NSUInteger);
				BOOL isOpen = mode == UIDocumentPickerModeOpen && !HasFolder(types);
				return ((Init)original)(self, old, types, isOpen ? UIDocumentPickerModeImport : mode);
			};
		});
#pragma clang diagnostic pop
	}
}
