//
//  AppleTVIcon.h
//  Feather
//

#ifndef AppleTVIcon_h
#define AppleTVIcon_h

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

/// The Home Screen icon of a tvOS app, which is wide and made of layers, or
/// `NULL` if it can't be read. The caller releases it.
CGImageRef _Nullable FRCreateAppleTVIcon(NSURL * _Nonnull bundleURL) CF_RETURNS_RETAINED;

#endif /* AppleTVIcon_h */
