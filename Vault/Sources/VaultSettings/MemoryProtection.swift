import CMemoryProtections

/// A protection against memory-safety bugs that Vault can run with, listed in About when it's on.
///
/// Each is found by asking the kernel, or by testing for it in this process, so one that this build doesn't have, or
/// that this device's chip or OS doesn't support, is never listed.
public enum MemoryProtection: CaseIterable, Hashable, Sendable {
    case memoryIntegrityEnforcement
    case pointerAuthentication
    case checkedPointerArithmetic
    case hardenedHeap
    case guardObjects
    case readOnlyPlatformMemory
    case typedAllocation
    case stackZeroInitialization

    /// The protections that are on in this process, in the order to list them.
    ///
    /// None of them can change while Vault runs.
    public static let active = allCases.filter(\.isActive)

    /// What Apple calls it, where Apple has a name for it. Not localized, as they're names.
    public var name: String {
        switch self {
        case .memoryIntegrityEnforcement: "Memory Integrity Enforcement"
        case .pointerAuthentication: "Pointer Authentication"
        case .checkedPointerArithmetic: "Checked Pointer Arithmetic"
        case .hardenedHeap: "Hardened Heap"
        case .guardObjects: "Guard Objects"
        case .readOnlyPlatformMemory: "Read-Only Platform Memory"
        case .typedAllocation: "Typed Allocation"
        case .stackZeroInitialization: "Stack Zero Initialization"
        }
    }

    var isActive: Bool {
        switch self {
        case .memoryIntegrityEnforcement: vault_memory_tagging_is_on()
        case .pointerAuthentication: vault_pointer_authentication_is_on()
        case .checkedPointerArithmetic: vault_checked_pointer_arithmetic_is_on()
        case .hardenedHeap: vault_hardened_heap_is_on()
        case .guardObjects: vault_guard_objects_are_on()
        case .readOnlyPlatformMemory: vault_read_only_platform_memory_is_on()
        case .typedAllocation: vault_typed_allocation_is_compiled_in()
        case .stackZeroInitialization: vault_stack_zero_initialization_is_compiled_in()
        }
    }
}
