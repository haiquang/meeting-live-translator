// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MeetingLiveTranslator",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "MeetingCore",
            targets: ["MeetingCore"]
        ),
        .executable(
            name: "MeetingLiveTranslator",
            targets: ["MeetingLiveTranslator"]
        )
    ],
    targets: [
        .target(
            name: "MeetingCore",
            path: "Sources/MeetingCore",
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AppKit"),
                .linkedFramework("Network"),
                .linkedFramework("PDFKit"),
                .linkedFramework("Security"),
                .linkedFramework("Speech"),
                .linkedFramework("UserNotifications")
            ]
        ),
        .executableTarget(
            name: "MeetingLiveTranslator",
            dependencies: ["MeetingCore"],
            path: "Sources/MeetingLiveTranslator",
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit")
            ]
        ),
        .testTarget(
            name: "MeetingCoreTests",
            dependencies: ["MeetingCore"],
            path: "Tests/MeetingCoreTests"
        )
    ]
)
