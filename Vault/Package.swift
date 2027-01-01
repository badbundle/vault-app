// swift-tools-version: 6.0

import PackageDescription

let swiftLintVersion: Version = "0.65.1"
let swiftFormatVersion: Version = "0.63.0"
let swiftFormatChecksum: String = "d3c350a6655c0f687e2c23aac3e777b35345313a6428bb36b915fe7d9840ec78"

let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
    .enableExperimentalFeature("AccessLevelOnImport"),
    .unsafeFlags(["-warnings-as-errors"]),
//    .unsafeFlags([
//        "-Xfrontend",
//        "-warn-long-function-bodies=100",
//        "-Xfrontend",
//        "-warn-long-expression-type-checking=100"
//    ]),
]

let targetPlugins: [Target.PluginUsage] = [
    .plugin(name: "RunMockolo"),
    .plugin(name: "SwiftLintBuildToolPlugin", package: "SwiftLintPlugins"),
]

let testTargetPlugins: [Target.PluginUsage] = [
    .plugin(name: "SwiftLintBuildToolPlugin", package: "SwiftLintPlugins"),
]

let package = Package(
    name: "Vault",
    defaultLocalization: "en",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [
        .library(
            name: "VaultiOS",
            targets: ["VaultiOS"],
        ),
        .library(name: "VaultiOSAutofill", targets: ["VaultiOSAutofill"]),
        .library(name: "VaultiOSShared", targets: ["VaultiOSShared"]),
        .library(name: "VaultiOSWidgets", targets: ["VaultiOSWidgets"]),
        .library(name: "VaultMac", targets: ["VaultMac"]),
        .library(name: "VaultMacAutofill", targets: ["VaultMacAutofill"]),
        .executable(
            name: "vault-keygen-speedtest",
            targets: ["VaultKeygenSpeedtest"],
        ),
        .library(name: "VaultAppIcon", targets: ["VaultAppIcon"]),
        .executable(
            name: "vault-app-icon-generator",
            targets: ["VaultAppIconGenerator"],
        ),
        .plugin(name: "FormatLint", targets: ["FormatLint"]),
    ],
    dependencies: [
        .package(url: "https://github.com/pointfreeco/swift-snapshot-testing", exact: "1.19.4"),
        .package(url: "https://github.com/attaswift/BigInt.git", exact: "6.0.1"),
        .package(url: "https://github.com/krzyzanowskim/CryptoSwift", exact: "1.10.0"),
        .package(url: "https://github.com/sunghyun-k/swiftui-toasts.git", exact: "1.1.1"),
        .package(url: "https://github.com/apple/swift-argument-parser", exact: "1.8.2"),
        .package(url: "https://github.com/twostraws/CodeScanner", exact: "2.5.2"),
        .package(url: "https://github.com/dm-zharov/swift-security.git", exact: "2.5.1"),
        .package(url: "https://github.com/gonzalezreal/swift-markdown-ui", exact: "2.4.1"),
        .package(url: "https://github.com/SimplyDanny/SwiftLintPlugins", exact: swiftLintVersion),
        // Tooling only: `make screenshots` runs its `framer` executable to put
        // marketing screenshots in device frames. Untagged upstream, so tracks
        // its main branch.
        .package(url: "https://github.com/badbundle/device-screenshot-framer", branch: "main"),
        // The About page every Bad Bundle app has, with the list of the other apps.
        .package(url: "https://github.com/badbundle/bad-bundle-apps", exact: "0.2.0"),
    ],
    targets: [
        .target(
            name: "VaultiOSShared",
            dependencies: [
                "VaultFeed",
            ],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        .target(
            name: "VaultiOS",
            dependencies: [
                "VaultFeed",
                "VaultRatings",
                "VaultSettings",
                "VaultiOSShared",
                "VaultAppIcon",
                "CodeScanner",
                "FoundationExtensions",
                .product(name: "MarkdownUI", package: "swift-markdown-ui"),
                .product(name: "Toasts", package: "swiftui-toasts"),
                .product(name: "BadBundleApps", package: "bad-bundle-apps"),
            ],
            resources: [
                .process("Resources/Feed.xcstrings"),
            ],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        .testTarget(
            name: "VaultiOSTests",
            dependencies: [
                "VaultiOS",
                "VaultAppIcon",
                "VaultCore",
                "VaultFeed",
                "VaultRatings",
                "VaultSettings",
                "TestHelpers",
            ],
            exclude: ["__Snapshots__"],
            swiftSettings: swiftSettings,
            plugins: testTargetPlugins,
        ),
        .target(
            name: "VaultBackup",
            dependencies: ["VaultCore", "VaultKeygen", "VaultExport", "FoundationExtensions"],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        .testTarget(
            name: "VaultBackupTests",
            dependencies: ["VaultBackup", "TestHelpers", "CryptoEngine"],
            exclude: ["__Snapshots__"],
            resources: [
                // Golden fixtures: backups as the app saves them, kept so the format can't change under them. See
                // the README there.
                .copy("Fixtures"),
            ],
            swiftSettings: swiftSettings,
            plugins: testTargetPlugins,
        ),
        .target(
            name: "TestHelpers",
            dependencies: [
                "FoundationExtensions",
                .product(name: "SnapshotTesting", package: "swift-snapshot-testing"),
            ],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        .target(
            name: "VaultCore",
            dependencies: ["CryptoEngine", "FoundationExtensions"],
            resources: [
                // Recovery phrase wordlists (BIP39, SLIP-39, Monero) and EFF's list for
                // suggested passwords, loaded lazily by `RecoveryPhraseWordlist` and
                // `SuggestedPassword`. Provenance is documented there.
                .copy("Resources/Wordlists"),
            ],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        .testTarget(
            name: "VaultCoreTests",
            dependencies: ["VaultCore", "TestHelpers"],
            swiftSettings: swiftSettings,
            plugins: testTargetPlugins,
        ),
        .target(
            name: "VaultExport",
            dependencies: [
                "CryptoEngine",
                "FoundationExtensions",
                "ImageTools",
            ],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        .testTarget(
            name: "VaultExportTests",
            dependencies: [
                "VaultExport",
                "ImageTools",
                "TestHelpers",
            ],
            exclude: ["__Snapshots__"],
            swiftSettings: swiftSettings,
            plugins: testTargetPlugins,
        ),
        .target(
            name: "ImageTools",
            dependencies: [
                "FoundationExtensions",
            ],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        .testTarget(
            name: "ImageToolsTests",
            dependencies: [
                "ImageTools",
                "TestHelpers",
                .product(
                    name: "SnapshotTesting",
                    package: "swift-snapshot-testing",
                ),
            ],
            exclude: ["__Snapshots__"],
            swiftSettings: swiftSettings,
            plugins: testTargetPlugins,
        ),
        .target(
            name: "CryptoEngine",
            dependencies: ["FoundationExtensions", "CryptoSwift", "BigInt", "CArgon2"],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        // The Argon2 reference implementation (CC0), vendored unmodified. Provenance and the upstream commit are in
        // its README. With more than one lane, each lane runs on a thread of its own; with one, it never starts a
        // thread. The App Lock Password uses 1, 2 or 4 lanes, as calibration chooses, and backup and item passwords
        // always use 4.
        .target(
            name: "CArgon2",
            exclude: ["LICENSE", "README.md"],
            cSettings: [
                // Fully optimized in every configuration. Unlocking gets a fixed time budget, so a faster
                // derivation buys more passes, and more cost for anyone guessing the password.
                .unsafeFlags(["-O3"]),
            ],
        ),
        // Finds which memory protections are on in the running process, for About. In C, as Swift can't.
        .target(name: "CMemoryProtections"),
        .testTarget(
            name: "CryptoEngineTests",
            dependencies: ["CryptoEngine", "TestHelpers"],
            swiftSettings: swiftSettings,
            plugins: testTargetPlugins,
        ),
        .target(
            name: "VaultSettings",
            dependencies: [
                "CMemoryProtections",
                "FoundationExtensions",
                "VaultCore",
            ],
            resources: [
                .process("Resources/Settings.xcstrings"),
            ],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        .testTarget(
            name: "VaultSettingsTests",
            dependencies: ["VaultSettings", "TestHelpers"],
            swiftSettings: swiftSettings,
            plugins: testTargetPlugins,
        ),
        // When Vault may ask for a rating with Apple's prompt, and asking for one.
        .target(
            name: "VaultRatings",
            dependencies: ["VaultCore"],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        .testTarget(
            name: "VaultRatingsTests",
            dependencies: ["VaultRatings", "VaultCore", "TestHelpers"],
            swiftSettings: swiftSettings,
            plugins: testTargetPlugins,
        ),
        .target(
            name: "VaultFeed",
            dependencies: [
                "VaultBackup",
                "VaultCore",
                "CryptoEngine",
                "FoundationExtensions",
                .product(name: "SwiftSecurity", package: "swift-security"),
            ],
            resources: [
                .process("Resources/VaultFeed.xcstrings"),
            ],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        .testTarget(
            name: "VaultFeedTests",
            dependencies: ["VaultFeed", "VaultBackup", "VaultCore", "FoundationExtensions", "TestHelpers"],
            resources: [
                // Golden fixtures: an encrypted vault file and encrypted items as the app stores them, kept so the
                // formats can't change under them. See the README there.
                .copy("Fixtures"),
            ],
            swiftSettings: swiftSettings,
            plugins: testTargetPlugins,
        ),
        .target(
            name: "FoundationExtensions",
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        .testTarget(
            name: "FoundationExtensionsTests",
            dependencies: ["FoundationExtensions", "TestHelpers"],
            swiftSettings: swiftSettings,
            plugins: testTargetPlugins,
        ),
        .target(
            name: "VaultKeygen",
            dependencies: ["CryptoEngine", "FoundationExtensions"],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        .testTarget(
            name: "VaultKeygenTests",
            dependencies: ["VaultKeygen", "TestHelpers"],
            swiftSettings: swiftSettings,
            plugins: testTargetPlugins,
        ),
        .executableTarget(
            name: "VaultKeygenSpeedtest",
            dependencies: [
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                "CryptoEngine",
                "VaultKeygen",
            ],
            swiftSettings: swiftSettings,
        ),
        .testTarget(
            name: "VaultKeygenSpeedtestCompileTests",
            dependencies: ["VaultKeygenSpeedtest"],
            swiftSettings: swiftSettings,
        ),

        // MARK: - APP ICON

        // The app icon as a SwiftUI view, plus the unlock animation built from the
        // same artwork. Deliberately a leaf (SwiftUI + Foundation only) so the
        // generator below can build it for the macOS host with `swift run`.
        .target(
            name: "VaultAppIcon",
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        // Renders `VaultAppIcon` into the app's `AppIcon.appiconset`, and the Mac app's `AppIcon.icon` (`make
        // app-icon`).
        .executableTarget(
            name: "VaultAppIconGenerator",
            dependencies: [
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                "VaultAppIcon",
            ],
            swiftSettings: swiftSettings,
        ),
        // Also what makes CI compile the generator: the CI schemes only build
        // what the test plans reach (see `VaultKeygenSpeedtestCompileTests`).
        .testTarget(
            name: "VaultAppIconGeneratorTests",
            dependencies: ["VaultAppIconGenerator", "VaultAppIcon"],
            swiftSettings: swiftSettings,
            plugins: testTargetPlugins,
        ),
        .target(
            name: "VaultiOSAutofill",
            dependencies: ["VaultCore", "VaultiOS"],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        .testTarget(
            name: "VaultiOSAutofillTests",
            dependencies: ["VaultiOSAutofill", "TestHelpers"],
            swiftSettings: swiftSettings,
            plugins: testTargetPlugins,
        ),
        .target(
            name: "VaultiOSWidgets",
            dependencies: [
                "CryptoEngine",
                "FoundationExtensions",
                "VaultCore",
                "VaultFeed",
                "VaultiOSShared",
                "VaultSettings",
            ],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        .testTarget(
            name: "VaultiOSWidgetsTests",
            dependencies: [
                "VaultiOSWidgets",
                "VaultiOSShared",
                "VaultCore",
                "VaultFeed",
                "VaultSettings",
                "FoundationExtensions",
                "TestHelpers",
            ],
            exclude: ["__Snapshots__"],
            swiftSettings: swiftSettings,
            plugins: testTargetPlugins,
        ),

        // MARK: - MAC

        // The views and AppKit pieces the Mac app and its AutoFill extension share: the lock screen, a code's digits,
        // the search field and the field editor it types with. macOS only.
        .target(
            name: "VaultMacShared",
            dependencies: [
                "VaultCore",
                "VaultFeed",
                "VaultAppIcon",
                "FoundationExtensions",
            ],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        // The Mac app's views, its composition root and the AppKit pieces it needs. macOS only, as VaultiOS is
        // iOS only: see docs/mac-app.md.
        .target(
            name: "VaultMac",
            dependencies: [
                "VaultFeed",
                "VaultSettings",
                "VaultAppIcon",
                "VaultMacShared",
                "FoundationExtensions",
                .product(name: "MarkdownUI", package: "swift-markdown-ui"),
                .product(name: "BadBundleApps", package: "bad-bundle-apps"),
            ],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        // The Mac's AutoFill extension: only what it needs to unlock the vault and fill a code. It never links
        // `VaultMac`, so the extension has none of the app's camera code, which the App Store would require the
        // camera entitlement for (docs/mac-app.md, "QuickType and AutoFill").
        .target(
            name: "VaultMacAutofill",
            dependencies: [
                "VaultCore",
                "VaultFeed",
                "VaultSettings",
                "VaultMacShared",
                "FoundationExtensions",
                .product(name: "SwiftSecurity", package: "swift-security"),
            ],
            swiftSettings: swiftSettings,
            plugins: targetPlugins,
        ),
        .testTarget(
            name: "VaultMacTests",
            dependencies: [
                "VaultMac",
                "VaultMacAutofill",
                "VaultMacShared",
                "VaultFeed",
                "TestHelpers",
            ],
            exclude: ["__Snapshots__"],
            swiftSettings: swiftSettings,
            plugins: testTargetPlugins,
        ),

        // MARK: - TOOLING

        .plugin(
            name: "RunMockolo",
            capability: .buildTool(),
            dependencies: [.target(name: "mockolo")],
        ),
        .binaryTarget(
            name: "mockolo",
            url: "https://github.com/uber/mockolo/releases/download/2.6.1/mockolo.artifactbundle.zip",
            checksum: "8ed3fd73a7b76b87b3d53cd702e5b977443d4ffd00d50161200e2526fc08e7bf",
        ),

        .plugin(
            name: "FormatLint",
            capability: .command(
                intent: .custom(
                    verb: "format",
                    description: "Formats Swift source files using swiftformat only",
                ),
                permissions: [.writeToPackageDirectory(reason: "Format source code")],
            ),
            dependencies: [
                "swiftformat",
            ],
        ),
        .binaryTarget(
            name: "swiftformat",
            url: "https://github.com/nicklockwood/SwiftFormat/releases/download/\(swiftFormatVersion)/swiftformat.artifactbundle.zip",
            checksum: swiftFormatChecksum,
        ),
    ],
)
