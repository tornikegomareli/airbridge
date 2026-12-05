import Foundation

/// An `.app` that `xcodebuild` made for a device.
struct BuiltApp: Equatable {
    var path: URL
    var bundleId: String
    var name: String
    var version: String
    var executable: String
    /// The app's first URL scheme. The install page uses it for its Open button.
    var urlScheme: String? = nil
    /// The build number, `CFBundleVersion`.
    var build = ""
}

/// What to build: the project or workspace, the scheme and the configuration.
struct BuildRequest {
    /// `["-project", path]` or `["-workspace", path]`.
    var container: [String]
    var scheme: String
    var configuration: String
    /// More `xcodebuild` flags from the caller, such as `-skipMacroValidation`.
    var extra: [String] = []

    var arguments: [String] {
        container + [
            "-scheme", scheme,
            "-configuration", configuration,
            "-destination", "generic/platform=iOS",
            "-allowProvisioningUpdates",
        ] + extra
    }
}

enum Xcode {
    /// Finds the project or workspace: the flag, or else the only one in the folder.
    static func container(in entries: [String], project: String?, workspace: String?) throws -> [String] {
        if let workspace { return ["-workspace", workspace] }
        if let project { return ["-project", project] }

        let workspaces = entries.filter { $0.hasSuffix(".xcworkspace") }.sorted()
        let projects = entries.filter { $0.hasSuffix(".xcodeproj") }.sorted()
        switch (workspaces.count, projects.count) {
        case (1, _): return ["-workspace", workspaces[0]]
        case (0, 1): return ["-project", projects[0]]
        case (0, 0):
            throw Failure("No Xcode project or workspace in this folder. Run airbridge in the project folder, or pass --project or --workspace.")
        default:
            let found = (workspaces + projects).joined(separator: ", ")
            throw Failure("Several projects in this folder: \(found). Pass --project or --workspace.")
        }
    }

    /// Returns the given scheme, or the only scheme of the project.
    static func scheme(_ wanted: String?, container: [String]) throws -> String {
        if let wanted { return wanted }
        let result = Shell.run("xcodebuild", ["-list", "-json"] + container)
        guard result.succeeded else {
            throw Failure("xcodebuild could not read the project. \(lastLines(result.stderr, 3))")
        }
        let schemes = try schemes(fromList: Data(result.stdout.utf8))
        guard schemes.count == 1 else {
            throw Failure("The project has \(schemes.count) schemes: \(schemes.joined(separator: ", ")). Pass --scheme.")
        }
        return schemes[0]
    }

    static func schemes(fromList data: Data) throws -> [String] {
        struct Output: Decodable {
            var project: Listing?
            var workspace: Listing?
            struct Listing: Decodable { var schemes: [String]? }
        }
        guard let output = try? JSONDecoder().decode(Output.self, from: data) else {
            throw Failure("xcodebuild -list gave an unknown answer.")
        }
        return (output.workspace ?? output.project)?.schemes ?? []
    }

    /// Builds for a generic iOS device. The whole output goes to `log`.
    static func build(_ request: BuildRequest, log: URL) throws {
        let result = Shell.run("xcodebuild", request.arguments + ["build"], log: log)
        guard result.succeeded else {
            let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            throw Failure("The build failed.\n\(errorLines(inBuildLog: text))\nFull log: \(log.path)")
        }
    }

    /// The compiler's and the signing system's error lines, each once, 20 at most.
    static func errorLines(inBuildLog text: String) -> String {
        var seen: Set<Substring> = []
        return text.split(separator: "\n")
            .filter { $0.contains("error:") && seen.insert($0).inserted }
            .prefix(20)
            .joined(separator: "\n")
    }

    /// Finds the `.app` that the build made.
    static func builtApp(_ request: BuildRequest) throws -> BuiltApp {
        let result = Shell.run("xcodebuild", request.arguments + ["-showBuildSettings", "-json"])
        guard result.succeeded, let path = try? appPath(fromBuildSettings: Data(result.stdout.utf8)) else {
            throw Failure("xcodebuild did not say where the app is. Does the scheme '\(request.scheme)' build an iOS app?")
        }
        return try app(at: path)
    }

    static func appPath(fromBuildSettings data: Data) throws -> URL {
        struct Entry: Decodable { var buildSettings: [String: String] }
        let entries = try JSONDecoder().decode([Entry].self, from: data)
        guard let settings = entries.map(\.buildSettings).first(where: {
            $0["PRODUCT_TYPE"] == "com.apple.product-type.application" && $0["PLATFORM_NAME"] == "iphoneos"
        }), let folder = settings["TARGET_BUILD_DIR"], let name = settings["FULL_PRODUCT_NAME"] else {
            throw Failure("No iOS app target in the build settings.")
        }
        return URL(fileURLWithPath: folder).appending(path: name)
    }

    /// Reads the facts of a built app from its `Info.plist`.
    static func app(at path: URL) throws -> BuiltApp {
        guard let data = try? Data(contentsOf: path.appending(path: "Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let bundleId = info["CFBundleIdentifier"] as? String,
              let executable = info["CFBundleExecutable"] as? String
        else {
            throw Failure("No built app at \(path.path). The build did not make it.")
        }
        return BuiltApp(
            path: path,
            bundleId: bundleId,
            name: info["CFBundleDisplayName"] as? String ?? info["CFBundleName"] as? String ?? executable,
            version: info["CFBundleShortVersionString"] as? String ?? "1.0",
            executable: executable,
            urlScheme: urlScheme(in: info),
            build: info["CFBundleVersion"] as? String ?? ""
        )
    }

    /// The largest icon file that Xcode wrote into the app, such as `AppIcon60x60@2x.png`.
    static func iconFile(of app: BuiltApp) -> URL? {
        guard let data = try? Data(contentsOf: app.path.appending(path: "Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        let names = ["CFBundleIcons", "CFBundleIcons~ipad"].flatMap { key -> [String] in
            let primary = (info[key] as? [String: Any])?["CFBundlePrimaryIcon"] as? [String: Any]
            return primary?["CFBundleIconFiles"] as? [String] ?? []
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: app.path, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files
            .filter { file in file.pathExtension == "png" && names.contains { file.lastPathComponent.hasPrefix($0) } }
            .max { first, second in
                // A larger file is a larger picture, which is close enough to pick the best one.
                let firstSize = (try? first.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                let secondSize = (try? second.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                return firstSize < secondSize
            }
    }

    /// The first URL scheme of `CFBundleURLTypes`, when it has only the characters a scheme may have.
    static func urlScheme(in info: [String: Any]) -> String? {
        let types = info["CFBundleURLTypes"] as? [[String: Any]] ?? []
        let schemes = types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        return schemes.first { scheme in
            scheme.first?.isLetter == true && scheme.unicodeScalars.allSatisfy {
                $0.isASCII && ($0.properties.isAlphabetic || $0.properties.numericType != nil || "+-.".unicodeScalars.contains($0))
            }
        }
    }

    static func lastLines(_ text: String, _ count: Int) -> String {
        text.split(separator: "\n").suffix(count).joined(separator: "\n")
    }
}
