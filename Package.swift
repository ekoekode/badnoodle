// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BadNoodle",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "WhatCableCore", path: "Vendor/WhatCable/Sources/WhatCableCore",
                resources: [.process("Resources")]),
        .target(name: "WhatCableDarwinBackend", dependencies: ["WhatCableCore"],
                path: "Vendor/WhatCable/Sources/WhatCableDarwinBackend"),
        .executableTarget(name: "BadNoodle", dependencies: ["WhatCableCore", "WhatCableDarwinBackend"],
                          path: "Sources"),
    ]
)
