#ifndef C_MEMORY_PROTECTIONS_H
#define C_MEMORY_PROTECTIONS_H

#include <stdbool.h>

// Whether each memory protection is on in this process, as found by asking or testing for it, never by looking at the
// device's model or OS version, or at a list of what Vault should have been built with.
//
// They're in C as Swift can't see the features the C code was compiled with, can't sign a pointer, and has no module for
// <os/security_config.h>.

// MARK: - What the kernel turned on

// From the security configuration the kernel gave this process at launch, for its signed entitlements, on this chip.

/// The heap's allocations are tagged, and the hardware checks the tag on every access (Memory Integrity Enforcement).
bool vault_memory_tagging_is_on(void);

/// The allocator keeps different types of allocation apart.
bool vault_hardened_heap_is_on(void);

/// The kernel puts guard objects between regions of memory.
bool vault_guard_objects_are_on(void);

/// The dynamic loader's state is read-only (Trusted Path Read-Only).
bool vault_read_only_platform_memory_is_on(void);

// MARK: - What the running slice does

/// The slice that's running signs pointers and return addresses, and the hardware does sign one when asked to.
bool vault_pointer_authentication_is_on(void);

/// The slice that's running has checked pointer arithmetic, and the hardware does catch an overflow into a pointer's
/// tag.
bool vault_checked_pointer_arithmetic_is_on(void);

// MARK: - What the C code was compiled with

// Every C target in the package is compiled with the same settings, from VaultApp/Hardening.xcconfig, so this target
// answers for them all. Xcode doesn't apply them when it builds the app itself, so there these are false.

/// C allocations tell the allocator their type.
bool vault_typed_allocation_is_compiled_in(void);

/// C local variables start as zeros, rather than as what was last on the stack.
bool vault_stack_zero_initialization_is_compiled_in(void);

#endif
