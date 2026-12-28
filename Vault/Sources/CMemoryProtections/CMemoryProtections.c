#include "CMemoryProtections.h"

#include <os/security_config.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#if __has_feature(ptrauth_calls)
#include <ptrauth.h>
#endif

// MARK: - What the kernel turned on

static bool security_config_has(os_security_config_t flag) {
    return (os_security_config_get() & flag) == flag;
}

bool vault_memory_tagging_is_on(void) {
    return security_config_has(OS_SECURITY_CONFIG_MTE);
}

bool vault_hardened_heap_is_on(void) {
    return security_config_has(OS_SECURITY_CONFIG_HARDENED_HEAP);
}

bool vault_guard_objects_are_on(void) {
    return security_config_has(OS_SECURITY_CONFIG_GUARD_OBJECTS);
}

bool vault_read_only_platform_memory_is_on(void) {
    return security_config_has(OS_SECURITY_CONFIG_TPRO);
}

// MARK: - What the running slice does

bool vault_pointer_authentication_is_on(void) {
#if __has_feature(ptrauth_calls) && __has_feature(ptrauth_returns)
    // Where pointer authentication is off, signing leaves a pointer as it was. A signature can also be all zeros by
    // chance, so this signs with several discriminators: they can't all be.
    static const char target;
    void *pointer = (void *)&target;
    for (uintptr_t discriminator = 1; discriminator <= 8; discriminator++) {
        void *volatile signed_pointer =
            ptrauth_sign_unauthenticated(pointer, ptrauth_key_process_independent_code, discriminator);
        if (signed_pointer != pointer) {
            return true;
        }
    }
#endif
    return false;
}

bool vault_checked_pointer_arithmetic_is_on(void) {
    // Not a check of `__arm64e_x1__`: Xcode compiles a package's arm64e and arm64e.x1 slices from source it preprocesses
    // once, as arm64e, so the macro isn't defined in either. This is ordinary pointer arithmetic instead, which the
    // compiler makes checked in one slice and not in the other.
    //
    // It carries into the pointer's top byte, where the tag is. When that's checked, the result is a pointer that can't
    // be used, rather than the sum. Nothing is read through it. Being volatile keeps the compiler from working any of it
    // out itself.
    static char target;
    char *volatile base = &target;
    volatile uintptr_t offset = (uintptr_t)1 << 56;
    char *volatile result = base + offset;
    return (uintptr_t)result != (uintptr_t)base + offset;
}

// MARK: - What the C code was compiled with

bool vault_typed_allocation_is_compiled_in(void) {
    return __has_feature(typed_memory_operations);
}

enum { stack_probe_size = 256 };

/// Leaves the stack just below the caller filled with ones.
__attribute__((noinline)) static void fill_stack(void) {
    unsigned char bytes[stack_probe_size];
    memset(bytes, 0xFF, sizeof(bytes));
    // Keeps the compiler from dropping a write that nothing reads.
    __asm__ volatile("" : : "r"(bytes) : "memory");
}

/// Whether an array nothing has set, where `fill_stack` has just been, is zeros.
__attribute__((noinline)) static bool unset_stack_is_zero(void) {
    unsigned char bytes[stack_probe_size];
    // The compiler has to take this to have set them, so it can't assume anything about what they hold.
    __asm__ volatile("" : : "r"(bytes) : "memory");
    unsigned char seen = 0;
    for (size_t index = 0; index < sizeof(bytes); index++) {
        seen |= bytes[index];
    }
    return seen == 0;
}

bool vault_stack_zero_initialization_is_compiled_in(void) {
    // No macro says whether the compiler was asked for this, so look at what it did.
    fill_stack();
    return unset_stack_is_zero();
}
