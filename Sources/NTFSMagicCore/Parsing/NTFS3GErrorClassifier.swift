import Foundation

public enum NTFS3GErrorClassifier {
    public static func classify(
        exitCode: Int32,
        stderr: String,
        volumeName: String
    ) -> MountError {
        return .commandFailed(exitCode: exitCode, detail: stderr)
    }
}
