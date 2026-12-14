import Foundation
import Testing
@testable import NTFSMagicCore

@Suite("MountTableParser")
struct MountTableParserTests {
    @Test("Matches directly by deviceFrom == deviceNode first")
    func matchesByDeviceNode() {
        let entries = [
            ActiveMountEntry(
                deviceFrom: "/dev/disk13s2",
                mountPoint: "/Volumes/Seagate Backup Plus Drive",
                filesystemType: "ntfs",
                isReadOnly: true
            ),
            ActiveMountEntry(
                deviceFrom: "macfuse@osxfuse0",
                mountPoint: "/Volumes/Seagate Backup Plus Drive",
                filesystemType: "macfuse",
                isReadOnly: false
            )
        ]

        let match = MountTableParser.matchMount(
            forDeviceNode: "/dev/disk13s2",
            diskutilMountPoint: "/Volumes/Other",
            volumeName: "Other",
            in: entries
        )

        #expect(match == entries[0])
        #expect(MountTableParser.mountState(for: match) == .readOnly)
    }

    @Test("Falls back to diskutilMountPoint when FUSE uses synthetic deviceFrom")
    func matchesByDiskutilMountPoint() {
        let entries = [
            ActiveMountEntry(
                deviceFrom: "/dev/disk13s2@macfuse0",
                mountPoint: "/Volumes/Seagate Backup Plus Drive",
                filesystemType: "macfuse",
                isReadOnly: false
            )
        ]

        let match = MountTableParser.matchMount(
            forDeviceNode: "/dev/disk13s2",
            diskutilMountPoint: "/Volumes/Seagate Backup Plus Drive/",
            volumeName: "Seagate Backup Plus Drive",
            in: entries
        )

        #expect(match == entries[0])
        #expect(MountTableParser.mountState(for: match) == .readWrite)
    }

    @Test("Falls back to /Volumes/<volumeName> for NTFS, FUSE, and NFS mounts")
    func matchesByVolumeNameFallbackForNTFSFUSEAndNFS() {
        let fuseEntry = ActiveMountEntry(
            deviceFrom: "localhost:/",
            mountPoint: "/Volumes/Work Drive",
            filesystemType: "nfs",
            isReadOnly: false
        )
        let fuseTMatch = MountTableParser.matchMount(
            forDeviceNode: "/dev/disk14s1",
            diskutilMountPoint: nil,
            volumeName: "Work Drive",
            in: [fuseEntry]
        )
        #expect(fuseTMatch == fuseEntry)
        #expect(MountTableParser.mountState(for: fuseTMatch) == .readWrite)

        let macFuseEntry = ActiveMountEntry(
            deviceFrom: "macfuse0",
            mountPoint: "/Volumes/Work Drive",
            filesystemType: "macfuse",
            isReadOnly: false
        )
        let macFuseMatch = MountTableParser.matchMount(
            forDeviceNode: "/dev/disk14s1",
            diskutilMountPoint: "",
            volumeName: "Work Drive",
            in: [macFuseEntry]
        )
        #expect(macFuseMatch == macFuseEntry)

        let ntfsEntry = ActiveMountEntry(
            deviceFrom: "synthetic-ntfs",
            mountPoint: "/Volumes/Work Drive",
            filesystemType: "ntfs",
            isReadOnly: true
        )
        let ntfsMatch = MountTableParser.matchMount(
            forDeviceNode: "/dev/disk14s1",
            diskutilMountPoint: nil,
            volumeName: "Work Drive",
            in: [ntfsEntry]
        )
        #expect(ntfsMatch == ntfsEntry)
    }

    @Test("Does not match /Volumes/<volumeName> fallback when filesystem is non-NTFS/FUSE/NFS")
    func ignoresNonNTFSFallbackFilesystem() {
        let apfsEntry = ActiveMountEntry(
            deviceFrom: "/dev/disk3s5",
            mountPoint: "/Volumes/SharedName",
            filesystemType: "apfs",
            isReadOnly: false
        )
        let exfatEntry = ActiveMountEntry(
            deviceFrom: "/dev/disk9s1",
            mountPoint: "/Volumes/SharedName",
            filesystemType: "exfat",
            isReadOnly: false
        )

        let match = MountTableParser.matchMount(
            forDeviceNode: "/dev/disk13s2",
            diskutilMountPoint: nil,
            volumeName: "SharedName",
            in: [apfsEntry, exfatEntry]
        )

        #expect(match == nil)
        #expect(MountTableParser.mountState(for: match) == .unmounted)
    }

    @Test("Maps ActiveMountEntry to MountState accurately")
    func mapsMountState() {
        let ro = ActiveMountEntry(
            deviceFrom: "/dev/disk13s2",
            mountPoint: "/Volumes/Drive",
            filesystemType: "ntfs",
            isReadOnly: true
        )
        let rw = ActiveMountEntry(
            deviceFrom: "/dev/disk13s2@macfuse0",
            mountPoint: "/Volumes/Drive",
            filesystemType: "macfuse",
            isReadOnly: false
        )

        #expect(MountTableParser.mountState(for: nil) == .unmounted)
        #expect(MountTableParser.mountState(for: ro) == .readOnly)
        #expect(MountTableParser.mountState(for: rw) == .readWrite)
    }

    @Test("Prefers active writable macFUSE mount over a duplicate macOS read-only ntfs mount")
    func prefersWritableFUSEOverDuplicateReadOnlyNTFS() {
        let duplicateRO = ActiveMountEntry(
            deviceFrom: "/dev/disk13s2",
            mountPoint: "/Volumes/Seagate Backup Plus Drive 1",
            filesystemType: "ntfs",
            isReadOnly: true
        )
        let activeFUSERW = ActiveMountEntry(
            deviceFrom: "/dev/disk8s1",
            mountPoint: "/Volumes/Seagate Backup Plus Drive",
            filesystemType: "macfuse",
            isReadOnly: false
        )

        let match = MountTableParser.matchMount(
            forDeviceNode: "/dev/disk13s2",
            diskutilMountPoint: "/Volumes/Seagate Backup Plus Drive 1",
            volumeName: "Seagate Backup Plus Drive",
            in: [duplicateRO, activeFUSERW]
        )

        #expect(match == activeFUSERW)
        #expect(MountTableParser.mountState(for: match) == .readWrite)
    }
}
