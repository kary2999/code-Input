// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AgentIME",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(name: "agentime", targets: ["agentime"]),
    ],
    targets: [
        // Single module so CLI does not need `import AgentIMECore`
        .executableTarget(
            name: "agentime",
            path: "Sources",
            exclude: ["AgentIMEApp"]
        ),
    ]
)
