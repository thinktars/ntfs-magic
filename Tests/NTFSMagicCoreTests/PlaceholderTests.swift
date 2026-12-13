import Testing
@testable import NTFSMagicCore

@Test func smokeCheck() {
    let volume = NTFSVolume(
        bsdName: "disk13s2",
        deviceNode: "/dev/disk13s2",
        parentWholeDisk: "disk13",
        volumeName: "Seagate Backup Plus Drive",
        mountState: .readOnly,
        totalBytes: 4_000_650_883_072,
        freeBytes: 2_919_852_158_976
    )
    #expect(volume.usedBytes == 1_080_798_724_096)
}
