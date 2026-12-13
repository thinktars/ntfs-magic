import Foundation
import Testing
@testable import NTFSMagicCore

@Suite("DiskutilPlistParser")
struct DiskutilPlistParserTests {
    @Test("Parses candidate partitions from diskutil list -plist and skips excluded types")
    func parsesCandidatePartitionsFromListPlist() throws {
        let listPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>AllDisksAndPartitions</key>
            <array>
                <dict>
                    <key>Content</key>
                    <string>GUID_partition_scheme</string>
                    <key>DeviceIdentifier</key>
                    <string>disk0</string>
                    <key>OSInternal</key>
                    <true/>
                    <key>Partitions</key>
                    <array>
                        <dict>
                            <key>Content</key>
                            <string>Apple_APFS_ISC</string>
                            <key>DeviceIdentifier</key>
                            <string>disk0s1</string>
                            <key>Size</key>
                            <integer>524288000</integer>
                        </dict>
                        <dict>
                            <key>Content</key>
                            <string>Apple_APFS</string>
                            <key>DeviceIdentifier</key>
                            <string>disk0s2</string>
                            <key>Size</key>
                            <integer>994662584320</integer>
                        </dict>
                        <dict>
                            <key>Content</key>
                            <string>Apple_HFS</string>
                            <key>DeviceIdentifier</key>
                            <string>disk0s3</string>
                            <key>Size</key>
                            <integer>1073741824</integer>
                        </dict>
                    </array>
                </dict>
                <dict>
                    <key>Content</key>
                    <string>GUID_partition_scheme</string>
                    <key>DeviceIdentifier</key>
                    <string>disk13</string>
                    <key>OSInternal</key>
                    <false/>
                    <key>Partitions</key>
                    <array>
                        <dict>
                            <key>Content</key>
                            <string>EFI</string>
                            <key>DeviceIdentifier</key>
                            <string>disk13s1</string>
                            <key>Size</key>
                            <integer>209715200</integer>
                        </dict>
                        <dict>
                            <key>Content</key>
                            <string>Microsoft Reserved</string>
                            <key>DeviceIdentifier</key>
                            <string>disk13s2</string>
                            <key>Size</key>
                            <integer>134217728</integer>
                        </dict>
                        <dict>
                            <key>Content</key>
                            <string>Microsoft Basic Data</string>
                            <key>DeviceIdentifier</key>
                            <string>disk13s3</string>
                            <key>MountPoint</key>
                            <string>/Volumes/Seagate Backup Plus Drive</string>
                            <key>Size</key>
                            <integer>4000650887168</integer>
                            <key>VolumeName</key>
                            <string>Seagate Backup Plus Drive</string>
                        </dict>
                    </array>
                </dict>
                <dict>
                    <key>Content</key>
                    <string>FDisk_partition_scheme</string>
                    <key>DeviceIdentifier</key>
                    <string>disk14</string>
                    <key>OSInternal</key>
                    <false/>
                    <key>Partitions</key>
                    <array>
                        <dict>
                            <key>Content</key>
                            <string>Windows_NTFS</string>
                            <key>DeviceIdentifier</key>
                            <string>disk14s1</string>
                            <key>Size</key>
                            <integer>500107862016</integer>
                            <key>VolumeName</key>
                            <string>LegacyMBR</string>
                        </dict>
                        <dict>
                            <key>DeviceIdentifier</key>
                            <string>disk14s2</string>
                            <key>Size</key>
                            <integer>100000000</integer>
                        </dict>
                        <dict>
                            <key>Content</key>
                            <string>Apple_partition_map</string>
                            <key>DeviceIdentifier</key>
                            <string>disk14s3</string>
                            <key>Size</key>
                            <integer>32768</integer>
                        </dict>
                    </array>
                </dict>
            </array>
        </dict>
        </plist>
        """

        let candidates = try DiskutilPlistParser.parseCandidatePartitions(
            fromListPlist: Data(listPlist.utf8)
        )

        #expect(candidates.map(\.bsdName) == ["disk13s3", "disk14s1", "disk14s2"])
        #expect(candidates[0].content == "Microsoft Basic Data")
        #expect(candidates[0].volumeName == "Seagate Backup Plus Drive")
        #expect(candidates[0].mountPoint == "/Volumes/Seagate Backup Plus Drive")
        #expect(candidates[0].sizeBytes == 4_000_650_887_168)
        #expect(candidates[0].isOSInternal == false)

        #expect(candidates[1].content == "Windows_NTFS")
        #expect(candidates[1].volumeName == "LegacyMBR")
        #expect(candidates[1].mountPoint == nil)

        #expect(candidates[2].content == nil)
        #expect(candidates[2].sizeBytes == 100_000_000)
    }

    @Test("Parses realistic Seagate 4TB NTFS plist with authoritative mount table state")
    func parsesRealisticSeagate4TBPlist() throws {
        let data = Data(Self.seagate4TBPlist.utf8)

        let roMounts = [
            ActiveMountEntry(
                deviceFrom: "/dev/disk13s2",
                mountPoint: "/Volumes/Seagate Backup Plus Drive",
                filesystemType: "ntfs",
                isReadOnly: true
            )
        ]

        let roVolume = try DiskutilPlistParser.parseNTFSVolume(
            fromInfoPlist: data,
            activeMounts: roMounts
        )

        #expect(roVolume != nil)
        #expect(roVolume?.bsdName == "disk13s2")
        #expect(roVolume?.deviceNode == "/dev/disk13s2")
        #expect(roVolume?.parentWholeDisk == "disk13")
        #expect(roVolume?.volumeName == "Seagate Backup Plus Drive")
        #expect(roVolume?.volumeUUID == "11111111-2222-3333-4444-555555555555")
        #expect(roVolume?.mountPoint == "/Volumes/Seagate Backup Plus Drive")
        #expect(roVolume?.mountState == .readOnly)
        #expect(roVolume?.activeFilesystemType == "ntfs")
        #expect(roVolume?.busProtocol == "USB")
        #expect(roVolume?.totalBytes == 4_000_650_883_072)
        #expect(roVolume?.freeBytes == 2_919_852_158_976)
        #expect(roVolume?.usedBytes == 1_080_798_724_096)
        #expect(roVolume?.isInternal == false)
        #expect(roVolume?.isEjectable == true)

        let rwMounts = [
            ActiveMountEntry(
                deviceFrom: "/dev/disk13s2@macfuse0",
                mountPoint: "/Volumes/Seagate Backup Plus Drive",
                filesystemType: "macfuse",
                isReadOnly: false
            )
        ]

        let rwVolume = try DiskutilPlistParser.parseNTFSVolume(
            fromInfoPlist: data,
            activeMounts: rwMounts
        )
        #expect(rwVolume?.mountState == .readWrite)
        #expect(rwVolume?.activeFilesystemType == "macfuse")
    }

    @Test("Falls back to WritableVolume when activeMounts has no matching entry and MountPoint is non-empty")
    func fallsBackToWritableVolumeWhenMountPointPresent() throws {
        let data = Data(Self.seagate4TBPlist.utf8)
        let volume = try DiskutilPlistParser.parseNTFSVolume(
            fromInfoPlist: data,
            activeMounts: []
        )

        #expect(volume?.mountState == .readOnly)
        #expect(volume?.mountPoint == "/Volumes/Seagate Backup Plus Drive")
        #expect(volume?.activeFilesystemType == "ntfs")
    }

    @Test("Parses unmounted NTFS volume accurately")
    func parsesUnmountedNTFSVolume() throws {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>BusProtocol</key>
            <string>USB</string>
            <key>Content</key>
            <string>Microsoft Basic Data</string>
            <key>DeviceIdentifier</key>
            <string>disk15s2</string>
            <key>DeviceNode</key>
            <string>/dev/disk15s2</string>
            <key>Ejectable</key>
            <true/>
            <key>FilesystemName</key>
            <string>NTFS</string>
            <key>FilesystemType</key>
            <string>ntfs</string>
            <key>FreeSpace</key>
            <integer>0</integer>
            <key>Internal</key>
            <false/>
            <key>MountPoint</key>
            <string></string>
            <key>ParentWholeDisk</key>
            <string>disk15</string>
            <key>Size</key>
            <integer>1000204886016</integer>
            <key>TotalSize</key>
            <integer>1000204886016</integer>
            <key>VolumeName</key>
            <string>ColdArchive</string>
            <key>WritableVolume</key>
            <false/>
        </dict>
        </plist>
        """

        let volume = try DiskutilPlistParser.parseNTFSVolume(
            fromInfoPlist: Data(plist.utf8),
            activeMounts: []
        )

        #expect(volume != nil)
        #expect(volume?.bsdName == "disk15s2")
        #expect(volume?.volumeName == "ColdArchive")
        #expect(volume?.mountState == .unmounted)
        #expect(volume?.mountPoint == nil)
        #expect(volume?.activeFilesystemType == nil)
        #expect(volume?.freeBytes == nil)
        #expect(volume?.usedBytes == nil)
        #expect(volume?.usedFraction == nil)
    }

    @Test("Recognizes MBR Windows_NTFS volume mounted via FUSE even when FilesystemType is omitted")
    func recognizesMBRWindowsNTFSWithFUSEActiveMount() throws {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>BusProtocol</key>
            <string>USB</string>
            <key>Content</key>
            <string>Windows_NTFS</string>
            <key>DeviceIdentifier</key>
            <string>disk16s1</string>
            <key>DeviceNode</key>
            <string>/dev/disk16s1</string>
            <key>Ejectable</key>
            <true/>
            <key>Internal</key>
            <false/>
            <key>MountPoint</key>
            <string></string>
            <key>ParentWholeDisk</key>
            <string>disk16</string>
            <key>TotalSize</key>
            <integer>500107862016</integer>
            <key>VolumeName</key>
            <string>MBRDrive</string>
        </dict>
        </plist>
        """

        let activeMounts = [
            ActiveMountEntry(
                deviceFrom: "macfuse@fskit0",
                mountPoint: "/Volumes/MBRDrive",
                filesystemType: "macfuse",
                isReadOnly: false
            )
        ]

        let volume = try DiskutilPlistParser.parseNTFSVolume(
            fromInfoPlist: Data(plist.utf8),
            activeMounts: activeMounts
        )

        #expect(volume != nil)
        #expect(volume?.bsdName == "disk16s1")
        #expect(volume?.volumeName == "MBRDrive")
        #expect(volume?.mountState == .readWrite)
        #expect(volume?.mountPoint == "/Volumes/MBRDrive")
        #expect(volume?.activeFilesystemType == "macfuse")
    }

    @Test("Returns nil for APFS and exFAT volumes")
    func excludesAPFSAndExFATVolumes() throws {
        let apfsPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Content</key>
            <string>Apple_APFS</string>
            <key>DeviceIdentifier</key>
            <string>disk3s1</string>
            <key>DeviceNode</key>
            <string>/dev/disk3s1</string>
            <key>FilesystemName</key>
            <string>APFS</string>
            <key>FilesystemType</key>
            <string>apfs</string>
            <key>MountPoint</key>
            <string>/</string>
            <key>ParentWholeDisk</key>
            <string>disk3</string>
            <key>TotalSize</key>
            <integer>1000000000000</integer>
            <key>VolumeName</key>
            <string>Macintosh HD</string>
        </dict>
        </plist>
        """

        let exfatPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Content</key>
            <string>Microsoft Basic Data</string>
            <key>DeviceIdentifier</key>
            <string>disk17s1</string>
            <key>DeviceNode</key>
            <string>/dev/disk17s1</string>
            <key>FilesystemName</key>
            <string>ExFAT</string>
            <key>FilesystemType</key>
            <string>exfat</string>
            <key>FilesystemUserVisibleName</key>
            <string>ExFAT</string>
            <key>MountPoint</key>
            <string>/Volumes/CameraSD</string>
            <key>ParentWholeDisk</key>
            <string>disk17</string>
            <key>TotalSize</key>
            <integer>128000000000</integer>
            <key>VolumeName</key>
            <string>CameraSD</string>
            <key>WritableVolume</key>
            <true/>
        </dict>
        </plist>
        """

        let exfatMounts = [
            ActiveMountEntry(
                deviceFrom: "/dev/disk17s1",
                mountPoint: "/Volumes/CameraSD",
                filesystemType: "exfat",
                isReadOnly: false
            )
        ]

        #expect(try DiskutilPlistParser.parseNTFSVolume(fromInfoPlist: Data(apfsPlist.utf8), activeMounts: []) == nil)
        #expect(try DiskutilPlistParser.parseNTFSVolume(fromInfoPlist: Data(exfatPlist.utf8), activeMounts: exfatMounts) == nil)
    }

    @Test("Throws on malformed plist data")
    func throwsOnMalformedPlist() {
        let badData = Data("not-a-plist".utf8)
        #expect(throws: (any Error).self) {
            _ = try DiskutilPlistParser.parseCandidatePartitions(fromListPlist: badData)
        }
        #expect(throws: (any Error).self) {
            _ = try DiskutilPlistParser.parseNTFSVolume(fromInfoPlist: badData, activeMounts: [])
        }
    }

    private static let seagate4TBPlist = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
        <key>BusProtocol</key>
        <string>USB</string>
        <key>Content</key>
        <string>Microsoft Basic Data</string>
        <key>DeviceIdentifier</key>
        <string>disk13s2</string>
        <key>DeviceNode</key>
        <string>/dev/disk13s2</string>
        <key>Ejectable</key>
        <true/>
        <key>FilesystemName</key>
        <string>NTFS</string>
        <key>FilesystemType</key>
        <string>ntfs</string>
        <key>FilesystemUserVisibleName</key>
        <string>Windows NT File System (NTFS)</string>
        <key>FreeSpace</key>
        <integer>2919852158976</integer>
        <key>Internal</key>
        <false/>
        <key>MountPoint</key>
        <string>/Volumes/Seagate Backup Plus Drive</string>
        <key>ParentWholeDisk</key>
        <string>disk13</string>
        <key>Size</key>
        <integer>4000650887168</integer>
        <key>TotalSize</key>
        <integer>4000650883072</integer>
        <key>VolumeName</key>
        <string>Seagate Backup Plus Drive</string>
        <key>VolumeSize</key>
        <integer>4000650883072</integer>
        <key>VolumeUUID</key>
        <string>11111111-2222-3333-4444-555555555555</string>
        <key>Writable</key>
        <false/>
        <key>WritableVolume</key>
        <false/>
    </dict>
    </plist>
    """
}
