// ntfs-magic-fdmount.c
// Tiny privileged helper for macFUSE 5 FSKit mounts.
// Executed as root (as a direct child of NTFSMagic.app via sudo so macOS TCC
// Full Disk Access applies):
//   1. Strictly validates device path (/dev/disk<N>[s<M>...]) and mount point (/Volumes/...).
//   2. Unmounts macOS's read-only mount (if mounted).
//   3. Optionally runs ntfsfix -d when --recover is passed.
//   4. Opens the block device O_RDWR as fd 3 (clearing FD_CLOEXEC).
//   5. Creates and chowns the target mount point to uid:gid.
//   6. Drops ALL root privileges (initgroups + setgid + setuid) to the console user.
//   7. execv()s the patched ntfs-3g-fskit with "/dev/fd/3" so FSKit runs in the user's session!

#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <pwd.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static bool is_valid_device_node(const char *path) {
    if (!path || strncmp(path, "/dev/disk", 9) != 0) return false;
    const char *p = path + 9;
    if (!isdigit((unsigned char)*p)) return false;
    while (isdigit((unsigned char)*p)) p++;
    while (*p == 's') {
        p++;
        if (!isdigit((unsigned char)*p)) return false;
        while (isdigit((unsigned char)*p)) p++;
    }
    return *p == '\0';
}

static bool is_valid_mount_point(const char *path) {
    if (!path || strncmp(path, "/Volumes/", 9) != 0) return false;
    const char *name = path + 9;
    if (*name == '\0' || *name == '.') return false;
    for (const char *p = name; *p; p++) {
        if (*p == '/' || *p == '\n' || *p == '\r') return false;
    }
    return true;
}

static int run_cmd(char *const argv[]) {
    pid_t pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
        execv(argv[0], argv);
        _exit(127);
    }
    int status = 0;
    if (waitpid(pid, &status, 0) < 0) return -1;
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    return 1;
}

static void restore_ro_mount(const char *device) {
    char *argv[] = { "/usr/sbin/diskutil", "mount", (char *)device, NULL };
    (void)run_cmd(argv);
}

int main(int argc, char *argv[]) {
    // Usage:
    //   ntfs-magic-fdmount <uid> <gid> <ntfs3g_path> <device_node> <mount_point> <options> [--recover] [--was-mounted] [--ntfsfix <path>]
    if (argc < 7) {
        fprintf(stderr, "Usage: %s <uid> <gid> <ntfs3g_path> <device_node> <mount_point> <options> [--recover] [--was-mounted] [--ntfsfix <path>]\n", argv[0]);
        return 2;
    }

    char *endptr = NULL;
    long uid_l = strtol(argv[1], &endptr, 10);
    if (*endptr != '\0' || uid_l <= 0) {
        fprintf(stderr, "Refusing invalid non-root uid: %s\n", argv[1]);
        return 2;
    }
    long gid_l = strtol(argv[2], &endptr, 10);
    if (*endptr != '\0' || gid_l < 0) {
        fprintf(stderr, "Refusing invalid gid: %s\n", argv[2]);
        return 2;
    }

    uid_t target_uid = (uid_t)uid_l;
    gid_t target_gid = (gid_t)gid_l;
    const char *ntfs3g_path = argv[3];
    const char *device = argv[4];
    const char *mount_point = argv[5];
    const char *options = argv[6];

    bool recover_dirty = false;
    bool was_mounted = false;
    const char *ntfsfix_path = NULL;

    for (int i = 7; i < argc; i++) {
        if (strcmp(argv[i], "--recover") == 0) {
            recover_dirty = true;
        } else if (strcmp(argv[i], "--was-mounted") == 0) {
            was_mounted = true;
        } else if (strcmp(argv[i], "--ntfsfix") == 0 && i + 1 < argc) {
            ntfsfix_path = argv[++i];
        }
    }

    if (!is_valid_device_node(device)) {
        fprintf(stderr, "Refusing unsafe device path: %s\n", device);
        return 2;
    }
    if (!is_valid_mount_point(mount_point)) {
        fprintf(stderr, "Refusing unsafe mount point: %s\n", mount_point);
        return 2;
    }
    if (access(ntfs3g_path, X_OK) != 0) {
        fprintf(stderr, "ntfs-3g binary not executable: %s (%s)\n", ntfs3g_path, strerror(errno));
        return 127;
    }

    // 1. Unmount existing read-only mount if present
    if (was_mounted) {
        char *unmount_argv[] = { "/usr/sbin/diskutil", "unmount", (char *)device, NULL };
        if (run_cmd(unmount_argv) != 0) {
            char *umount_argv[] = { "/sbin/umount", (char *)mount_point, NULL };
            if (run_cmd(umount_argv) != 0) {
                fprintf(stderr, "Volume failed to unmount: %s\n", device);
                return 16;
            }
        }
        usleep(300000); // 300ms settle delay for FSKit release
    }

    // 2. Optional dirty state recovery via ntfsfix -d
    if (recover_dirty && ntfsfix_path && access(ntfsfix_path, X_OK) == 0) {
        char *fix_argv[] = { (char *)ntfsfix_path, "-d", (char *)device, NULL };
        (void)run_cmd(fix_argv);
    }

    // 3. Open the block device read-write as root (inheriting app's Full Disk Access)
    int raw_fd = open(device, O_RDWR);
    if (raw_fd < 0) {
        int saved_errno = errno;
        fprintf(stderr, "Error opening '%s': %s\n", device, strerror(saved_errno));
        if (was_mounted) restore_ro_mount(device);
        return (saved_errno == EPERM || saved_errno == EACCES) ? 14 : 1;
    }

    if (raw_fd != 3) {
        if (dup2(raw_fd, 3) < 0) {
            int saved_errno = errno;
            fprintf(stderr, "dup2(fd, 3) failed: %s\n", strerror(saved_errno));
            close(raw_fd);
            if (was_mounted) restore_ro_mount(device);
            return 1;
        }
        close(raw_fd);
    }

    // Ensure fd 3 stays open across execv()
    int fd_flags = fcntl(3, F_GETFD);
    if (fd_flags >= 0) {
        fcntl(3, F_SETFD, fd_flags & ~FD_CLOEXEC);
    }

    // 4. Create mount point and make it owned by the target user
    if (mkdir(mount_point, 0755) != 0 && errno != EEXIST) {
        int saved_errno = errno;
        fprintf(stderr, "mkdir('%s') failed: %s\n", mount_point, strerror(saved_errno));
        close(3);
        if (was_mounted) restore_ro_mount(device);
        return 1;
    }
    if (chown(mount_point, target_uid, target_gid) != 0) {
        int saved_errno = errno;
        fprintf(stderr, "chown('%s') failed: %s\n", mount_point, strerror(saved_errno));
        rmdir(mount_point);
        close(3);
        if (was_mounted) restore_ro_mount(device);
        return 1;
    }

    // 5. Fork child that drops to console user and runs patched ntfs-3g-fskit
    // so parent can clean up mount_point & restore RO mount if ntfs-3g exits non-zero!
    pid_t child = fork();
    if (child < 0) {
        int saved_errno = errno;
        fprintf(stderr, "fork() failed: %s\n", strerror(saved_errno));
        rmdir(mount_point);
        close(3);
        if (was_mounted) restore_ro_mount(device);
        return 1;
    }

    if (child == 0) {
        struct passwd *pw = getpwuid(target_uid);
        if (pw) {
            (void)initgroups(pw->pw_name, target_gid);
        }
        if (setgid(target_gid) != 0 || setuid(target_uid) != 0) {
            fprintf(stderr, "Failed to drop privileges to %u:%u: %s\n", target_uid, target_gid, strerror(errno));
            _exit(1);
        }
        if (pw) {
            setenv("USER", pw->pw_name, 1);
            setenv("LOGNAME", pw->pw_name, 1);
            setenv("HOME", pw->pw_dir, 1);
        }

        char *ntfs_argv[] = {
            (char *)ntfs3g_path,
            "-o",
            (char *)options,
            "/dev/fd/3",
            (char *)mount_point,
            NULL
        };
        execv(ntfs3g_path, ntfs_argv);
        fprintf(stderr, "execv('%s') failed: %s\n", ntfs3g_path, strerror(errno));
        _exit(127);
    }

    // Parent closes its copy of fd 3 and waits for ntfs-3g startup/daemonization
    close(3);
    int status = 0;
    if (waitpid(child, &status, 0) < 0) {
        fprintf(stderr, "waitpid failed: %s\n", strerror(errno));
        return 1;
    }

    int exit_code = WIFEXITED(status) ? WEXITSTATUS(status) : 1;
    if (exit_code != 0) {
        rmdir(mount_point);
        if (was_mounted) restore_ro_mount(device);
    }
    return exit_code;
}
