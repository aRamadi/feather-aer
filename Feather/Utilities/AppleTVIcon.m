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

/// Draws the layers on top of each other. The first one is the front.
static CGImageRef FRCreateFlattened(CUINamedLayerStack *stack) CF_RETURNS_RETAINED {
	NSArray<CUINamedLayerImage *> *layers = stack.layers;
	CGImageRef back = layers.lastObject.image;
	if (!back) return NULL;
	
	size_t width = CGImageGetWidth(back), height = CGImageGetHeight(back);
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
	CUICatalog *catalog = [[class alloc] initWithURL:url error:nil];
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
				CUINamedLayerStack *stack = [catalog layerStackWithName:name scaleFactor:scale.doubleValue deviceIdiom:FRIdiomTV];
				if ([stack respondsToSelector:@selector(flattenedImage)] && FRIsWide(stack.flattenedImage)) {
					return CGImageRetain(stack.flattenedImage);
				}
				if ([stack respondsToSelector:@selector(layers)] && stack.layers.count > 0) {
					CGImageRef image = FRCreateFlattened(stack);
					if (FRIsWide(image)) return image;
					CGImageRelease(image);
				}
			}
			if (readsImages) {
				CUINamedImage *named = [catalog imageWithName:name scaleFactor:scale.doubleValue deviceIdiom:FRIdiomTV];
				if ([named respondsToSelector:@selector(image)] && FRIsWide(named.image)) {
					return CGImageRetain(named.image);
				}
			}
		}
	}
	return NULL;
}

CGImageRef FRCreateAppleTVIcon(NSURL *bundleURL) {
	NSDictionary *info = [NSDictionary dictionaryWithContentsOfURL:[bundleURL URLByAppendingPathComponent:@"Info.plist"]];
	NSArray<NSString *> *names = FRIconNames(info);
	
	NSURL *catalog = [bundleURL URLByAppendingPathComponent:@"Assets.car"];
	if ([NSFileManager.defaultManager fileExistsAtPath:catalog.path]) {
		// Private classes, and files we didn't make.
		@try {
			CGImageRef image = FRCreateIconFromCatalog(catalog, names);
			if (image) return image;
		} @catch (NSException *exception) {
			NSLog(@"Couldn't read the Apple TV icon: %@", exception);
		}
	}
	
	for (NSString *name in names) {
		NSString *base = [name.pathExtension.lowercaseString isEqualToString:@"png"] ? name.stringByDeletingPathExtension : name;
		for (NSString *suffix in @[@"@2x.png", @".png"]) {
			NSURL *file = [bundleURL URLByAppendingPathComponent:[base stringByAppendingString:suffix]];
			CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)file, NULL);
			if (!source) continue;
			CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
			CFRelease(source);
			if (image) return image;
		}
	}
	return NULL;
}
