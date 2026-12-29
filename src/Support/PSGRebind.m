#import "PSGRebind.h"
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <mach/mach.h>
#import <string.h>

// Filled while the tweak loads, only read afterwards.
static NSMutableSet<NSString *> *gRebound = nil;

static const struct mach_header_64 *PSGFramework(const char *name, intptr_t *slide) {
    for (uint32_t index = 0; index < _dyld_image_count(); index++) {
        const char *path = _dyld_get_image_name(index);
        const char *last = path != NULL ? strrchr(path, '/') : NULL;
        if (last == NULL || strcmp(last + 1, name) != 0) continue;
        *slide = _dyld_get_image_vmaddr_slide(index);
        return (const struct mach_header_64 *)_dyld_get_image_header(index);
    }
    return NULL;
}

// The pointer a framework keeps for one import, found by name in its symbol
// tables, along with the protection its memory has at rest.
static void **PSGImportSlot(const struct mach_header_64 *header, intptr_t slide,
                            const char *function, vm_prot_t *protection) {
    const struct segment_command_64 *linkedit = NULL;
    const struct symtab_command *symbols = NULL;
    const struct dysymtab_command *indirect = NULL;

    const uint8_t *first = (const uint8_t *)(header + 1);
    const uint8_t *cursor = first;
    for (uint32_t index = 0; index < header->ncmds; index++) {
        const struct load_command *command = (const struct load_command *)cursor;
        if (command->cmd == LC_SYMTAB) symbols = (const struct symtab_command *)command;
        if (command->cmd == LC_DYSYMTAB) indirect = (const struct dysymtab_command *)command;
        if (command->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *segment = (const struct segment_command_64 *)command;
            if (strcmp(segment->segname, SEG_LINKEDIT) == 0) linkedit = segment;
        }
        cursor += command->cmdsize;
    }
    if (linkedit == NULL || symbols == NULL || indirect == NULL) return NULL;

    uintptr_t base = (uintptr_t)slide + linkedit->vmaddr - linkedit->fileoff;
    const struct nlist_64 *table = (const struct nlist_64 *)(base + symbols->symoff);
    const char *names = (const char *)(base + symbols->stroff);
    const uint32_t *entries = (const uint32_t *)(base + indirect->indirectsymoff);

    cursor = first;
    for (uint32_t index = 0; index < header->ncmds; index++) {
        const struct segment_command_64 *segment = (const struct segment_command_64 *)cursor;
        cursor += segment->cmdsize;
        if (segment->cmd != LC_SEGMENT_64) continue;

        const struct section_64 *sections = (const struct section_64 *)(segment + 1);
        for (uint32_t number = 0; number < segment->nsects; number++) {
            const struct section_64 *section = &sections[number];
            uint32_t type = section->flags & SECTION_TYPE;
            if (type != S_NON_LAZY_SYMBOL_POINTERS && type != S_LAZY_SYMBOL_POINTERS) continue;

            void **slots = (void **)((uintptr_t)slide + section->addr);
            for (uint32_t slot = 0; slot < section->size / sizeof(void *); slot++) {
                uint32_t entry = entries[section->reserved1 + slot];
                if (entry & (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS)) continue;
                const char *name = names + table[entry].n_un.n_strx;
                if (name[0] != '_' || strcmp(name + 1, function) != 0) continue;
                *protection = (segment->flags & SG_READ_ONLY) ? VM_PROT_READ : segment->initprot;
                return &slots[slot];
            }
        }
    }
    return NULL;
}

BOOL PSGRebind(const char *framework, const char *function, void *replacement, void **original) {
    intptr_t slide = 0;
    const struct mach_header_64 *header = PSGFramework(framework, &slide);
    vm_prot_t protection = VM_PROT_READ;
    void **slot = header != NULL ? PSGImportSlot(header, slide, function, &protection) : NULL;
    if (slot == NULL || *slot == NULL) return NO;

    vm_address_t page = (vm_address_t)slot & ~((vm_address_t)vm_page_size - 1);
    vm_prot_t writable = VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY;
    if (vm_protect(mach_task_self(), page, vm_page_size, 0, writable) != KERN_SUCCESS) return NO;
    *original = *slot;
    *slot = replacement;
    vm_protect(mach_task_self(), page, vm_page_size, 0, protection);

    if (gRebound == nil) gRebound = [NSMutableSet set];
    [gRebound addObject:@(function)];
    return YES;
}

BOOL PSGIsRebound(NSString *function) {
    return [gRebound containsObject:function];
}

uintptr_t PSGCallTarget(const uint32_t *instruction) {
    if ((*instruction & 0xFC000000) != 0x94000000) return 0;
    intptr_t distance = (int32_t)(*instruction << 6) >> 4;
    return (uintptr_t)instruction + (uintptr_t)distance;
}
