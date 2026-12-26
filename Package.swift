// swift-tools-version:5.9
import PackageDescription
// Sparkle 2.11.1(업데이트)은 vendor/에 넣어 둔다. 지킴이(apps/jaso)와 같은 파일
let vendor = Context.packageDirectory + "/vendor"
let package = Package(
  name: "Bank", platforms: [.macOS(.v13)],
  targets: [
    .target(name: "BankCore"),
    .executableTarget(name: "Bank", dependencies: ["BankCore"],
      swiftSettings: [.unsafeFlags(["-F", vendor])],
      linkerSettings: [.unsafeFlags(["-F", vendor, "-Xlinker", "-weak_framework", "-Xlinker", "Sparkle", "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
    .executableTarget(name: "BankHelper", dependencies: ["BankCore"]),
    .testTarget(name: "BankCoreTests", dependencies: ["BankCore"]),
  ])
