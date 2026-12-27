//
//  MachOUtils.m
//  Feather
//
//  Created by samara on 12.06.2025.
//

#import "MachOUtils.h"

#define SDK_VERSION_26_0_0 0x1A0000
#define SDK_VERSION_27_1_0 0x1B0100

/// https://github.com/LiveContainer/LiveContainer/commit/3a029b6bb36c11cc05784a8840d41c7e46af1540
/// this is licensed under Apache-2.0, bundled when compiled.
NSString *LCPatchMachOFixupARM64eSlice(const char *path) {
	int fd = open(path, O_RDWR, 0600);
	if(fd < 0) {
		return [NSString stringWithFormat:@"Failed to open %s: %s", path, strerror(errno)];
	}
	struct stat s = {0};
	fstat(fd, &s);
	void *map = mmap(NULL, s.st_size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if(map == MAP_FAILED) {
		close(fd);
		return [NSString stringWithFormat:@"Failed to map %s: %s", path, strerror(errno)];
	}
	
	uint32_t magic = *(uint32_t *)map;
	if(magic == FAT_CIGAM) {
		// Find arm64e slice without CPU_SUBTYPE_LIB64
		struct fat_header *header = (struct fat_header *)map;
		struct fat_arch *arch = (struct fat_arch *)(map + sizeof(struct fat_header));
		for(int i = 0; i < OSSwapInt32(header->nfat_arch); i++) {
			if(OSSwapInt32(arch->cputype) == CPU_TYPE_ARM64 && OSSwapInt32(arch->cpusubtype) == CPU_SUBTYPE_ARM64E) {
				struct mach_header_64 *header = (struct mach_header_64 *)(map + OSSwapInt32(arch->offset));
				header->cpusubtype |= CPU_SUBTYPE_LIB64;
				arch->cpusubtype = htonl(header->cpusubtype);
				break;
			}
			arch = (struct fat_arch *)((void *)arch + sizeof(struct fat_arch));
		}
	}
	
	msync(map, s.st_size, MS_SYNC);
	munmap(map, s.st_size);
	close(fd);
	return nil;
}

/// Changes which SDK one part of a program says it was made with.
/// - Parameter raiseOnly: Leaves it alone if it already says a newer one.
static NSString *PatchMachOAtOffset(uint8_t *mapped, size_t fileSize, size_t offset, uint32_t index, uint32_t sdk, BOOL raiseOnly) {
	if (offset > fileSize || fileSize - offset < sizeof(struct mach_header_64)) {
		return [NSString stringWithFormat:@"Slice %u: Invalid offset or truncated header", index];
	}
	
	struct mach_header_64 *header = (struct mach_header_64 *)(mapped + offset);
	if (header->magic != MH_MAGIC_64) {
		return [NSString stringWithFormat:@"Slice %u: Unsupported or non-64-bit Mach-O", index];
	}
	
	size_t start = offset + sizeof(struct mach_header_64);
	if (header->sizeofcmds > fileSize - start) {
		return [NSString stringWithFormat:@"Slice %u: Load commands exceed file size", index];
	}
	size_t end = start + header->sizeofcmds;
	
	for (uint32_t i = 0; i < header->ncmds; i++) {
		if (end - start < sizeof(struct load_command)) break;
		struct load_command *cmd = (struct load_command *)(mapped + start);
		if (cmd->cmdsize < sizeof(struct load_command) || cmd->cmdsize > end - start) {
			return [NSString stringWithFormat:@"Slice %u: Damaged load command", index];
		}
		
		uint32_t *current = NULL;
		if (cmd->cmd == LC_BUILD_VERSION && cmd->cmdsize >= sizeof(struct build_version_command)) {
			current = &((struct build_version_command *)cmd)->sdk;
		} else if (cmd->cmd == LC_VERSION_MIN_IPHONEOS && cmd->cmdsize >= sizeof(struct version_min_command)) {
			current = &((struct version_min_command *)cmd)->sdk;
		}
		if (current) {
			if (raiseOnly && *current >= sdk) {
				return [NSString stringWithFormat:@"Slice %u: Already has a newer SDK", index];
			}
			*current = sdk;
			return [NSString stringWithFormat:@"Slice %u: Patched SDK to %u.%u", index, sdk >> 16, (sdk >> 8) & 0xff];
		}
		
		start += cmd->cmdsize;
	}
	
	return [NSString stringWithFormat:@"Slice %u: No SDK version found", index];
}

static NSString *PatchMachOSDK(const char *path, uint32_t sdk, BOOL raiseOnly) {
	int fd = open(path, O_RDWR, 0600);
	if(fd < 0) {
		return [NSString stringWithFormat:@"Failed to open %s: %s", path, strerror(errno)];
	}
	struct stat s = {0};
	if(fstat(fd, &s) != 0 || s.st_size < (off_t)sizeof(struct mach_header_64)) {
		close(fd);
		return [NSString stringWithFormat:@"Too small to be a program: %s", path];
	}
	size_t fileSize = (size_t)s.st_size;
	uint8_t *map = mmap(NULL, fileSize, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if(map == MAP_FAILED) {
		close(fd);
		return [NSString stringWithFormat:@"Failed to map %s: %s", path, strerror(errno)];
	}
	
	NSMutableString *result = [NSMutableString string];
	uint32_t magic = *(uint32_t *)map;
	
	if (magic == FAT_CIGAM) {
		uint32_t nfat = OSSwapBigToHostInt32(((struct fat_header *)map)->nfat_arch);
		struct fat_arch *archs = (struct fat_arch *)(map + sizeof(struct fat_header));
		size_t room = (fileSize - sizeof(struct fat_header)) / sizeof(struct fat_arch);
		
		for (uint32_t i = 0; i < nfat && i < room; i++) {
			uint32_t offset = OSSwapBigToHostInt32(archs[i].offset);
			[result appendFormat:@"%@\n", PatchMachOAtOffset(map, fileSize, offset, i, sdk, raiseOnly)];
		}
	} else if (magic == MH_MAGIC_64) {
		[result appendFormat:@"%@\n", PatchMachOAtOffset(map, fileSize, 0, 0, sdk, raiseOnly)];
	} else {
		[result appendFormat:@"Unsupported binary format %s", path];
	}
	
	munmap(map, fileSize);
	close(fd);
	return result;
}

NSString *LCPatchMachOForSDK26(const char *path) {
	return PatchMachOSDK(path, SDK_VERSION_26_0_0, NO);
}

NSString *LCPatchMachOForIPhoneDuo(const char *path) {
	return PatchMachOSDK(path, SDK_VERSION_27_1_0, YES);
}

#define CSMAGIC_EMBEDDED_SIGNATURE 0xfade0cc0
#define CSSLOT_ENTITLEMENTS 5

typedef struct __attribute__((packed)) { uint32_t type; uint32_t offset; } LCBlobIndex;
typedef struct __attribute__((packed)) { uint32_t magic; uint32_t length; uint32_t count; LCBlobIndex index[]; } LCSuperBlob;
typedef struct __attribute__((packed)) { uint32_t magic; uint32_t length; } LCBlob;

NSData *LCGetMachOEntitlements(const char *path) {
	int fd = open(path, O_RDONLY);
	if (fd < 0) return nil;

	struct stat s = {0};
	if (fstat(fd, &s) != 0 || s.st_size < sizeof(uint32_t)) {
		close(fd);
		return nil;
	}

	size_t fileSize = s.st_size;
	uint8_t *map = mmap(NULL, fileSize, PROT_READ, MAP_PRIVATE, fd, 0);
	if (map == MAP_FAILED) {
		close(fd);
		return nil;
	}

	NSData *resultXML = nil;
	uint8_t *sliceBase = map;
	size_t sliceSize = fileSize;
	uint32_t magic = *(uint32_t *)map;

	if (magic == FAT_MAGIC || magic == FAT_CIGAM || magic == FAT_MAGIC_64 || magic == FAT_CIGAM_64) {
		BOOL is64 = (magic == FAT_MAGIC_64 || magic == FAT_CIGAM_64);
		BOOL swap = (magic == FAT_CIGAM || magic == FAT_CIGAM_64);

		if (fileSize < sizeof(struct fat_header)) goto bad;
		
		struct fat_header *fatHeader = (struct fat_header *)map;
		uint32_t nfat = swap ? OSSwapInt32(fatHeader->nfat_arch) : fatHeader->nfat_arch;
		if (nfat == 0) goto bad;

		size_t archHeaderSize = is64 ? sizeof(struct fat_arch_64) : sizeof(struct fat_arch);
		if (sizeof(struct fat_header) + archHeaderSize > fileSize) goto bad;

		uint64_t sliceOff = 0, sliceLen = 0;
		if (is64) {
			struct fat_arch_64 *arch = (struct fat_arch_64 *)(map + sizeof(struct fat_header));
			sliceOff = swap ? OSSwapInt64(arch->offset) : arch->offset;
			sliceLen = swap ? OSSwapInt64(arch->size) : arch->size;
		} else {
			struct fat_arch *arch = (struct fat_arch *)(map + sizeof(struct fat_header));
			sliceOff = swap ? OSSwapInt32(arch->offset) : arch->offset;
			sliceLen = swap ? OSSwapInt32(arch->size) : arch->size;
		}

		if (sliceOff > fileSize || sliceLen > fileSize - sliceOff) goto bad;
		sliceBase = map + sliceOff;
		sliceSize = (size_t)sliceLen;
	}

	if (sliceSize < sizeof(struct mach_header_64)) goto bad;
	struct mach_header_64 *header = (struct mach_header_64 *)sliceBase;
	if (header->magic != MH_MAGIC_64) goto bad;

	if (header->sizeofcmds > sliceSize - sizeof(struct mach_header_64)) goto bad;

	size_t offset = sizeof(struct mach_header_64);
	size_t endOfCmds = offset + header->sizeofcmds;
	struct linkedit_data_command *csCmd = NULL;

	for (uint32_t i = 0; i < header->ncmds; i++) {
		if (offset > endOfCmds || sizeof(struct load_command) > endOfCmds - offset) goto bad;
		
		struct load_command *cmd = (struct load_command *)(sliceBase + offset);
		
		if (cmd->cmdsize < sizeof(struct load_command) || cmd->cmdsize > endOfCmds - offset) goto bad;

		if (cmd->cmd == LC_CODE_SIGNATURE && cmd->cmdsize >= sizeof(struct linkedit_data_command)) {
			csCmd = (struct linkedit_data_command *)cmd;
			break;
		}
		offset += cmd->cmdsize;
	}

	if (!csCmd || csCmd->dataoff > sliceSize || csCmd->datasize > sliceSize - csCmd->dataoff) goto bad;

	uint8_t *csBase = sliceBase + csCmd->dataoff;
	uint32_t csSize = csCmd->datasize;
	if (csSize < sizeof(LCSuperBlob)) goto bad;

	LCSuperBlob *superBlob = (LCSuperBlob *)csBase;
	if (OSSwapBigToHostInt32(superBlob->magic) != CSMAGIC_EMBEDDED_SIGNATURE) goto bad;

	uint32_t count = OSSwapBigToHostInt32(superBlob->count);
	if (count > (csSize - sizeof(LCSuperBlob)) / sizeof(LCBlobIndex)) goto bad;

	for (uint32_t i = 0; i < count; i++) {
		if (OSSwapBigToHostInt32(superBlob->index[i].type) != CSSLOT_ENTITLEMENTS) continue;

		uint32_t blobOff = OSSwapBigToHostInt32(superBlob->index[i].offset);
		if (blobOff > csSize || sizeof(LCBlob) > csSize - blobOff) goto bad;

		LCBlob *blob = (LCBlob *)(csBase + blobOff);
		uint32_t blobLen = OSSwapBigToHostInt32(blob->length);
		if (blobLen <= sizeof(LCBlob) || blobLen > csSize - blobOff) goto bad;

		NSData *plistData = [NSData dataWithBytes:csBase + blobOff + sizeof(LCBlob)
										   length:blobLen - sizeof(LCBlob)];

		NSDictionary *entitlements = [NSPropertyListSerialization propertyListWithData:plistData
																			   options:NSPropertyListImmutable
																				format:nil
																				 error:nil];
		if (entitlements) {
			resultXML = [NSPropertyListSerialization dataWithPropertyList:entitlements
																   format:NSPropertyListXMLFormat_v1_0
																  options:0
																	error:nil];
		}
		break;
	}

bad:
	munmap(map, fileSize);
	close(fd);
	return resultXML;
}
