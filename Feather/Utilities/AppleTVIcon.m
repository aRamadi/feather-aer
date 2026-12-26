//
//  AppleTVIcon.m
//  Feather
//

#import "AppleTVIcon.h"
#import <ImageIO/ImageIO.h>
#import <dlfcn.h>

// CoreUI's number for Apple TV. It isn't the same as UIUserInterfaceIdiomTV.
static const NSInteger FRIdiomTV = 3;

@interface CUINamedLookup : NSObject
- (NSString *)name;
@end

@interface CUINamedImage : CUINamedLookup
- (CGImageRef)image;
@end

@interface CUINamedLayerImage : CUINamedImage
- (CGRect)frame;
- (double)opacity;
@end

@interface CUINamedLayerStack : CUINamedLookup
- (CGSize)size;
- (NSArray<CUINamedLayerImage *> *)layers;
- (CGImageRef)flattenedImage;
@end

@interface CUICatalog : NSObject
- (instancetype)initWithURL:(NSURL *)url error:(NSError **)error;
- (NSArray<NSString *> *)allImageNames;
- (CUINamedLayerStack *)layerStackWithName:(NSString *)name scaleFactor:(double)scale deviceIdiom:(NSInteger)idiom;
- (CUINamedImage *)imageWithName:(NSString *)name scaleFactor:(double)scale deviceIdiom:(NSInteger)idiom;
@end

static BOOL FRIsWide(CGImageRef image) {
	if (!image) return NO;
	double height = CGImageGetHeight(image);
	double ratio = height > 0 ? CGImageGetWidth(image) / height : 0;
	// Icons are 5:3. Top Shelf pictures are much wider.
	return ratio > 1.5 && ratio < 1.8;
}

/// A small copy that doesn't depend on the file it came from. Pictures from a
/// catalog are only decoded when drawn, by which time it could be closed.
static CGImageRef FRCreateCopy(CGImageRef image) CF_RETURNS_RETAINED {
	double scale = MIN(1, 400.0 / CGImageGetWidth(image));
	size_t width = CGImageGetWidth(image) * scale, height = CGImageGetHeight(image) * scale;
	if (width == 0 || height == 0) return NULL;
	
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
	CGColorSpaceRelease(space);
	if (!context) return NULL;
	CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
	CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
	CGImageRef copy = CGBitmapContextCreateImage(context);
	CGContextRelease(context);
	return copy;
}

/// Draws the layers on top of each other. The first one is the front.
static CGImageRef FRCreateFlattened(CUINamedLayerStack *stack) CF_RETURNS_RETAINED {
	NSArray<CUINamedLayerImage *> *layers = stack.layers;
	CGImageRef back = layers.lastObject.image;
	if (!back) return NULL;
	
	size_t width = CGImageGetWidth(back), height = CGImageGetHeight(back);
	if (width == 0 || height == 0 || width > 4096 || height > 4096) return NULL;
	CGSize size = stack.size;
	double scale = size.width > 0 ? width / size.width : 1;
	
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
	CGColorSpaceRelease(space);
	if (!context) return NULL;
	
	for (CUINamedLayerImage *layer in layers.reverseObjectEnumerator) {
		CGImageRef image = layer.image;
		if (!image) continue;
		CGRect frame = layer.frame;
		if (CGRectIsEmpty(frame)) {
			frame = CGRectMake(0, 0, width, height);
		} else {
			frame = CGRectMake(frame.origin.x * scale, frame.origin.y * scale, frame.size.width * scale, frame.size.height * scale);
		}
		CGContextSetAlpha(context, layer.opacity);
		CGContextDrawImage(context, frame, image);
	}
	
	CGImageRef result = CGBitmapContextCreateImage(context);
	CGContextRelease(context);
	return result;
}

static NSArray<NSString *> *FRIconNames(NSDictionary *info) {
	NSMutableOrderedSet<NSString *> *names = [NSMutableOrderedSet orderedSet];
	for (NSString *key in @[@"CFBundleIcons", @"CFBundleIcons~appletv"]) {
		NSDictionary *icons = info[key];
		if (![icons isKindOfClass:NSDictionary.class]) continue;
		id primary = icons[@"CFBundlePrimaryIcon"];
		if ([primary isKindOfClass:NSDictionary.class]) {
			id files = primary[@"CFBundleIconFiles"];
			if ([primary[@"CFBundleIconName"] isKindOfClass:NSString.class]) [names addObject:primary[@"CFBundleIconName"]];
			if ([files isKindOfClass:NSArray.class]) {
				for (id file in files) if ([file isKindOfClass:NSString.class]) [names addObject:file];
			}
		} else if ([primary isKindOfClass:NSString.class]) {
			[names addObject:primary];
		}
	}
	for (NSString *key in @[@"CFBundleIconName", @"CFBundleIconFile"]) {
		if ([info[key] isKindOfClass:NSString.class]) [names addObject:info[key]];
	}
	return names.array;
}

static CGImageRef FRCreateIconFromCatalog(NSURL *url, NSArray<NSString *> *iconNames) CF_RETURNS_RETAINED {
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		dlopen("/System/Library/PrivateFrameworks/CoreUI.framework/CoreUI", RTLD_LAZY);
	});
	
	Class class = NSClassFromString(@"CUICatalog");
	if (![class instancesRespondToSelector:@selector(initWithURL:error:)]) return NULL;
	__attribute__((objc_precise_lifetime)) CUICatalog *catalog = [[class alloc] initWithURL:url error:nil];
	if (!catalog) return NULL;
	
	NSMutableOrderedSet<NSString *> *names = [NSMutableOrderedSet orderedSetWithArray:iconNames];
	if ([catalog respondsToSelector:@selector(allImageNames)]) {
		for (NSString *name in [catalog.allImageNames sortedArrayUsingSelector:@selector(compare:)]) {
			if ([name.lowercaseString containsString:@"icon"]) [names addObject:name];
		}
	}
	
	BOOL readsStacks = [catalog respondsToSelector:@selector(layerStackWithName:scaleFactor:deviceIdiom:)];
	BOOL readsImages = [catalog respondsToSelector:@selector(imageWithName:scaleFactor:deviceIdiom:)];
	for (NSString *name in names) {
		for (NSNumber *scale in @[@2, @1]) {
			if (readsStacks) {
				__attribute__((objc_precise_lifetime)) CUINamedLayerStack *stack = [catalog layerStackWithName:name scaleFactor:scale.doubleValue deviceIdiom:FRIdiomTV];
				if ([stack respondsToSelector:@selector(flattenedImage)] && FRIsWide(stack.flattenedImage)) {
					return FRCreateCopy(stack.flattenedImage);
				}
				if ([stack respondsToSelector:@selector(layers)] && stack.layers.count > 0) {
					CGImageRef image = FRCreateFlattened(stack);
					if (FRIsWide(image)) return image;
					CGImageRelease(image);
				}
			}
			if (readsImages) {
				__attribute__((objc_precise_lifetime)) CUINamedImage *named = [catalog imageWithName:name scaleFactor:scale.doubleValue deviceIdiom:FRIdiomTV];
				if ([named respondsToSelector:@selector(image)] && FRIsWide(named.image)) {
					return FRCreateCopy(named.image);
				}
			}
		}
	}
	return NULL;
}

/// There while an icon is being read. If it's still there the next time, then doing
/// so made Feather quit, so this version doesn't read any more of them.
static NSURL *FRMarker(void) {
	NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
	NSString *version = NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"0";
	return [caches URLByAppendingPathComponent:[@"ReadingAppleTVIcon-" stringByAppendingString:version]];
}

CGImageRef FRCreateAppleTVIcon(NSURL *bundleURL) {
	// One at a time, so a marker is never from another icon being read now.
	static NSObject *lock;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ lock = [NSObject new]; });
	
	NSDictionary *info = [NSDictionary dictionaryWithContentsOfURL:[bundleURL URLByAppendingPathComponent:@"Info.plist"]];
	NSArray<NSString *> *names = FRIconNames(info);
	
	NSURL *catalog = [bundleURL URLByAppendingPathComponent:@"Assets.car"];
	if ([NSFileManager.defaultManager fileExistsAtPath:catalog.path]) {
		CGImageRef image = NULL;
		@synchronized (lock) {
			NSURL *marker = FRMarker();
			if (![NSFileManager.defaultManager fileExistsAtPath:marker.path] && [NSData.data writeToURL:marker atomically:NO]) {
				// Private classes, and files we didn't make.
				@autoreleasepool {
					@try {
						image = FRCreateIconFromCatalog(catalog, names);
					} @catch (NSException *exception) {
						NSLog(@"Couldn't read the Apple TV icon: %@", exception);
					}
				}
				[NSFileManager.defaultManager removeItemAtURL:marker error:nil];
			}
		}
		if (image) return image;
	}
	
	for (NSString *name in names) {
		NSString *base = [name.pathExtension.lowercaseString isEqualToString:@"png"] ? name.stringByDeletingPathExtension : name;
		for (NSString *suffix in @[@"@2x.png", @".png"]) {
			NSURL *file = [bundleURL URLByAppendingPathComponent:[base stringByAppendingString:suffix]];
			CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)file, NULL);
			if (!source) continue;
			CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
			CGImageRef copy = image ? FRCreateCopy(image) : NULL;
			CGImageRelease(image);
			CFRelease(source);
			if (copy) return copy;
		}
	}
	return NULL;
}
