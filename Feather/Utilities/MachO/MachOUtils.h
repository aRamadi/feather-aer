//
//  MachOUtils.h
//  Feather
//
//  Created by samara on 12.06.2025.
//

@import Darwin;
@import Foundation;
@import MachO;

NSString *LCPatchMachOFixupARM64eSlice(const char *path);
NSString *LCPatchMachOForSDK26(const char *path);
/// Says the app was made for iOS 27.1, unless it was made for a newer one.
NSString *LCPatchMachOForIPhoneDuo(const char *path);
NSData *LCGetMachOEntitlements(const char *path);
