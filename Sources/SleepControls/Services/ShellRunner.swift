import Foundation

struct ShellResult: Sendable {
    let exitCode: Int32
    let stdout: String
    let stderr: String

    var succeeded: Bool { exitCode == 0 }
}

enum ShellRunnerError: Error, LocalizedError {
    case launchFailed(String)

    var errorDescription: String? {
        switch self {
        case .launchFailed(let message):
            return message
        }
    }
}

enum ShellRunner {
    static func run(executable: String, arguments: [String]) async throws -> ShellResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments

                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: ShellRunnerError.launchFailed("Failed to launch \(executable): \(error.localizedDescription)"))
                    return
                }

                final class Box: @unchecked Sendable {
                    var stdout = Data()
                    var stderr = Data()
                }
                let box = Box()
                let group = DispatchGroup()

                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    box.stdout = outPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }

                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    box.stderr = errPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }

                process.waitUntilExit()
                group.wait()

                let result = ShellResult(
                    exitCode: process.terminationStatus,
                    stdout: String(data: box.stdout, encoding: .utf8) ?? "",
                    stderr: String(data: box.stderr, encoding: .utf8) ?? ""
                )
                continuation.resume(returning: result)
            }
        }
    }
}
