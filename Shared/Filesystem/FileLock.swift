import Foundation

/// Lets one change at a time be made to a file, whether it comes from the app, Siri or an agent.
/// Changing a folder waits for the changes to the files inside it.
enum FileLock {

    private static let condition = NSCondition()
    nonisolated(unsafe) private static var lockedPaths = Set<String>()
    nonisolated(unsafe) private static var isClosed = false

    /// - Important: Can't be nested for the same file, and `body` must not wait for the main thread.
    nonisolated static func withLock<T>(_ url: URL, _ body: () throws -> T) rethrows -> T {
        let path = FilesystemManager.lockPath(for: url)
        condition.lock()
        while isClosed || lockedPaths.contains(where: { overlaps($0, path) }) {
            condition.wait()
        }
        lockedPaths.insert(path)
        condition.unlock()
        defer {
            condition.lock()
            lockedPaths.remove(path)
            condition.broadcast()
            condition.unlock()
        }
        return try body()
    }

    /// Waits for changes in progress and holds back new ones, as quitting partway through a write damages the file.
    nonisolated static func close() {
        condition.lock()
        isClosed = true
        while !lockedPaths.isEmpty {
            condition.wait()
        }
        condition.unlock()
    }

    nonisolated private static func overlaps(_ first: String, _ second: String) -> Bool {
        first == second || first.hasPrefix(second + "/") || second.hasPrefix(first + "/")
    }
}

/// Tells whether a file was changed or replaced since it was read.
struct FileVersion: Equatable {

    private let device: Int32
    private let inode: UInt64
    private let size: Int64
    private let seconds: Int
    private let nanoseconds: Int

    init?(path: String) {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        device = info.st_dev
        inode = info.st_ino
        size = info.st_size
        seconds = info.st_mtimespec.tv_sec
        nanoseconds = info.st_mtimespec.tv_nsec
    }
}
