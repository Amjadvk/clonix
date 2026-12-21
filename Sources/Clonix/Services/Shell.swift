import Foundation

/// Thin wrapper around `Process` for invoking command-line tools.
enum Shell {
    struct Result {
        let status: Int32
        let stdout: String
        let stderr: String
        var ok: Bool { status == 0 }
    }

    /// Run an executable at an absolute path with arguments. Blocking.
    @discardableResult
    static func run(_ launchPath: String, _ args: [String]) -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = args

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
        } catch {
            return Result(status: -1, stdout: "", stderr: "Failed to launch \(launchPath): \(error.localizedDescription)")
        }

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        return Result(
            status: process.terminationStatus,
            stdout: String(data: outData, encoding: .utf8) ?? "",
            stderr: String(data: errData, encoding: .utf8) ?? ""
        )
    }

    // Known tool paths.
    static let ditto = "/usr/bin/ditto"
    static let codesign = "/usr/bin/codesign"
    static let iconutil = "/usr/bin/iconutil"
    static let open = "/usr/bin/open"
    static let defaults = "/usr/bin/defaults"
    static let killall = "/usr/bin/killall"
    static let touch = "/usr/bin/touch"
    static let xattr = "/usr/bin/xattr"
    static let lsregister = "/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Support/lsregister"
}
