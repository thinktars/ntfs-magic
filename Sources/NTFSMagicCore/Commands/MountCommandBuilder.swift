import Foundation

public enum MountCommandBuilder {
    public static func isValidDeviceNode(_ deviceNode: String) -> Bool {
        return false
    }

    public static func isValidBSDName(_ bsdName: String) -> Bool {
        return false
    }

    public static func shellQuote(_ value: String) -> String {
        return value
    }

    public static func sanitizedVolumeFolderName(_ volumeName: String, fallbackBSDName: String) -> String {
        return fallbackBSDName
    }

    public static func ntfs3gOptionsString(
        volumeName: String,
        options: MountOptions,
        uid: UInt32,
        gid: UInt32
    ) -> String {
        return ""
    }

    public static func buildElevatedReadWriteScript(
        volume: NTFSVolume,
        ntfs3gPath: String,
        options: MountOptions,
        uid: UInt32,
        gid: UInt32,
        existingEntriesAtVolumes: Set<String> = []
    ) throws -> String {
        return ""
    }

    public static func buildElevatedUnmountScript(
        deviceNode: String,
        mountPoint: String?
    ) throws -> String {
        return ""
    }

    public static func buildElevatedEjectScript(
        parentWholeDisk: String,
        mountPoint: String?
    ) throws -> String {
        return ""
    }

    public static func buildAppleScriptAdminInvocation(shellScript: String) -> String {
        return ""
    }
}
