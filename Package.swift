// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HeraldSDK",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "HeraldSDK", targets: ["HeraldSDK"]),
        .library(name: "HeraldUI", targets: ["HeraldUI"]),
        // For a Notification Service Extension. Depends on Foundation and UserNotifications only.
        .library(name: "HeraldNotificationService", targets: ["HeraldNotificationService"]),
        // For a Notification Content Extension that shows push stories. No dependency on HeraldSDK.
        .library(name: "HeraldPushStory", targets: ["HeraldPushStory"]),
        // For a widget extension: the Live Activity attributes and widget. No dependency on HeraldSDK.
        .library(name: "HeraldLiveActivity", targets: ["HeraldLiveActivity"]),
        // Opt-in geofence monitoring. Kept out of HeraldSDK so apps that don't use it never link CoreLocation.
        .library(name: "HeraldGeofence", targets: ["HeraldGeofence"]),
    ],
    targets: [
        .target(name: "HeraldSDK", dependencies: ["HeraldLiveActivity"], resources: [.copy("PrivacyInfo.xcprivacy")]),
        .target(name: "HeraldUI", dependencies: ["HeraldSDK"]),
        .target(name: "HeraldNotificationService"),
        .target(name: "HeraldPushStory", dependencies: ["HeraldNotificationService"]),
        .target(name: "HeraldLiveActivity"),
        .target(name: "HeraldGeofence", dependencies: ["HeraldSDK"]),
        .testTarget(
            name: "HeraldSDKTests",
            dependencies: ["HeraldSDK"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "HeraldUITests", dependencies: ["HeraldUI"]),
        .testTarget(name: "HeraldNotificationServiceTests", dependencies: ["HeraldNotificationService"]),
        .testTarget(name: "HeraldLiveActivityTests", dependencies: ["HeraldLiveActivity"]),
        .testTarget(name: "HeraldGeofenceTests", dependencies: ["HeraldGeofence"]),
    ],
    swiftLanguageModes: [.v6]
)
