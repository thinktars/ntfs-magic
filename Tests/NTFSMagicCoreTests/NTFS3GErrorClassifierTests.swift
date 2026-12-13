import Foundation
import Testing
@testable import NTFSMagicCore

@Suite("NTFS3GErrorClassifier")
struct NTFS3GErrorClassifierTests {
    @Test("Classifies osascript -128 and User canceled as .userCancelled")
    func classifiesUserCancelled() {
        let fromMessage = NTFS3GErrorClassifier.classify(
            exitCode: 1,
            stderr: "36:124: execution error: User canceled. (-128)",
            volumeName: "Seagate"
        )
        #expect(fromMessage == .userCancelled)
        #expect(fromMessage.isSilentCancellation == true)

        let fromExitCode = NTFS3GErrorClassifier.classify(
            exitCode: -128,
            stderr: "",
            volumeName: "Seagate"
        )
        #expect(fromExitCode == .userCancelled)
    }

    @Test("Classifies Windows hibernation, dirty cache, unclean FS, and fast restart")
    func classifiesWindowsHibernatedOrDirty() {
        let messages = [
            "Windows is hibernated, refused to mount.",
            "Metadata kept in Windows cache, refused to mount.",
            "The disk contains an unclean file system (0, 0).",
            "Please resume and shutdown Windows fully (no hibernation or fast restarting)."
        ]

        for message in messages {
            let result = NTFS3GErrorClassifier.classify(
                exitCode: 14,
                stderr: message,
                volumeName: "Seagate Backup Plus Drive"
            )
            #expect(result == .windowsHibernatedOrDirty(volumeName: "Seagate Backup Plus Drive", detail: message))
            #expect(result.logDetail.contains(message))
        }
    }

    @Test("Classifies FSKit and File System Extension disabled errors")
    func classifiesFSKitExtensionDisabled() {
        let messages = [
            "mount_macfuse: fskit backend failed to start",
            "macFUSE File System Extension is not enabled in System Settings",
            "FSModule com.macfuse.fskit is not registered",
            "mount_macfuse: macfuse-local backend error"
        ]

        for message in messages {
            let result = NTFS3GErrorClassifier.classify(
                exitCode: 1,
                stderr: message,
                volumeName: "Seagate"
            )
            #expect(result == .fskitExtensionDisabled(detail: message))
        }
    }

    @Test("Classifies busy volume and unmount failure errors")
    func classifiesVolumeBusy() {
        let messages = [
            "umount: /Volumes/Seagate: Resource busy",
            "Volume Seagate on disk13s2 failed to unmount",
            "Mount is denied because the NTFS volume is already exclusively opened."
        ]

        for message in messages {
            let result = NTFS3GErrorClassifier.classify(
                exitCode: 16,
                stderr: message,
                volumeName: "Seagate"
            )
            #expect(result == .volumeBusy(volumeName: "Seagate", detail: message))
            #expect(result.logDetail.contains(message))
        }
    }

    @Test("Falls back to .commandFailed for unclassified errors")
    func fallsBackToCommandFailed() {
        let result = NTFS3GErrorClassifier.classify(
            exitCode: 21,
            stderr: "  ntfs-3g: unknown I/O error  \n",
            volumeName: "Seagate"
        )
        #expect(result == .commandFailed(exitCode: 21, detail: "ntfs-3g: unknown I/O error"))
    }

    @Test("Classifies Operation not permitted as .fullDiskAccessRequired even when ntfs-3g also mentions hibernation/fast restarting")
    func classifiesOperationNotPermittedBeforeHibernation() {
        let realMacOSTCCOutput = """
        Error opening '/dev/disk13s2': Operation not permitted
        Failed to mount '/dev/disk13s2': Operation not permitted
        The NTFS partition is in an unsafe state. Please resume and shutdown
        Windows fully (no hibernation or fast restarting), or mount the volume
        read-only with the 'ro' mount option.
        """
        let result = NTFS3GErrorClassifier.classify(
            exitCode: 14,
            stderr: realMacOSTCCOutput,
            volumeName: "Seagate Backup Plus Drive"
        )
        #expect(result == .fullDiskAccessRequired(detail: realMacOSTCCOutput))
    }

    @Test("Classifies sudo incorrect password as .authenticationFailed")
    func classifiesAuthenticationFailed() {
        let result = NTFS3GErrorClassifier.classify(
            exitCode: 1,
            stderr: "sudo: 1 incorrect password attempt",
            volumeName: "Seagate"
        )
        #expect(result == .authenticationFailed)
    }
}
