// SPDX-License-Identifier: GPL-3.0-or-later

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

enum vault_path_kind {
  vault_missing = 0,
  vault_regular = 1,
  vault_keep_identity = 2,
  vault_unsupported = 3,
};

// Functions return a nonnegative result or the negated platform error code.
#ifdef _WIN32
#include <windows.h>
#include <aclapi.h>

#define VAULT_EXPORT __declspec(dllexport)
typedef wchar_t vault_path_char;

static int32_t inspect_file(const vault_path_char *path,
                            BY_HANDLE_FILE_INFORMATION *info) {
  HANDLE file = CreateFileW(path, 0,
                            FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                            NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS |
                                FILE_FLAG_OPEN_REPARSE_POINT, NULL);
  if (file == INVALID_HANDLE_VALUE) {
    DWORD error = GetLastError();
    return error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND
        ? vault_missing : -(int32_t)error;
  }
  int32_t kind = vault_unsupported;
  if (GetFileType(file) == FILE_TYPE_DISK) {
    if (!GetFileInformationByHandle(file, info)) {
      kind = -(int32_t)GetLastError();
    } else if (!(info->dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) {
      kind = info->nNumberOfLinks != 1 ? vault_keep_identity : vault_regular;
      if (info->dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) {
        FILE_ATTRIBUTE_TAG_INFO tag;
        if (!GetFileInformationByHandleEx(file, FileAttributeTagInfo, &tag,
                                          sizeof(tag))) {
          kind = -(int32_t)GetLastError();
        } else {
          // A final symlink should already have been resolved in Dart. Cloud
          // placeholders and other provider-owned files keep their identity.
          kind = tag.ReparseTag == IO_REPARSE_TAG_SYMLINK ||
                         tag.ReparseTag == IO_REPARSE_TAG_MOUNT_POINT
                     ? vault_unsupported : vault_keep_identity;
        }
      }
    }
  }
  CloseHandle(file);
  return kind;
}

static int32_t same_security(const vault_path_char *a, const vault_path_char *b) {
  const SECURITY_INFORMATION security = OWNER_SECURITY_INFORMATION |
      GROUP_SECURITY_INFORMATION | DACL_SECURITY_INFORMATION |
      LABEL_SECURITY_INFORMATION;
  PSECURITY_DESCRIPTOR first = NULL, second = NULL;
  DWORD status = GetNamedSecurityInfoW(a, SE_FILE_OBJECT, security, NULL, NULL,
                                       NULL, NULL, &first);
  if (status == ERROR_SUCCESS) {
    status = GetNamedSecurityInfoW(b, SE_FILE_OBJECT, security, NULL, NULL,
                                    NULL, NULL, &second);
  }
  int32_t result;
  if (status != ERROR_SUCCESS) {
    // Filesystems without a Windows security descriptor can still allow
    // editing the existing file.
    result = status == ERROR_INVALID_FUNCTION ? 0 : -(int32_t)status;
  } else {
    DWORD size = GetSecurityDescriptorLength(first);
    result = size == GetSecurityDescriptorLength(second) &&
        memcmp(first, second, size) == 0;
  }
  LocalFree(first);
  LocalFree(second);
  return result;
}

VAULT_EXPORT int32_t authpass_vault_path_kind(const vault_path_char *path) {
  BY_HANDLE_FILE_INFORMATION info;
  return inspect_file(path, &info);
}

VAULT_EXPORT int32_t authpass_vault_metadata_matches(const vault_path_char *a,
                                                     const vault_path_char *b) {
  BY_HANDLE_FILE_INFORMATION first, second;
  int32_t original = inspect_file(a, &first);
  int32_t staged = inspect_file(b, &second);
  if (original < 0 || staged < 0) {
    return original < 0 ? original : staged;
  }
  if (staged != vault_regular) {
    return -(int32_t)ERROR_INVALID_DATA;
  }
  if (original != vault_regular) {
    return 0;
  }
  return same_security(a, b);
}

#else
#include <errno.h>
#include <sys/stat.h>
#include <sys/xattr.h>
#ifdef __APPLE__
#include <sys/acl.h>
#endif

#define VAULT_EXPORT __attribute__((visibility("default")))
typedef char vault_path_char;

static int32_t inspect_file(const char *path, struct stat *info) {
  if (lstat(path, info) != 0) {
    return errno == ENOENT ? vault_missing : -errno;
  }
  if (!S_ISREG(info->st_mode)) {
    return vault_unsupported;
  }
  return info->st_nlink == 1 ? vault_regular : vault_keep_identity;
}

static ssize_t list_attributes(const char *path, char *buffer, size_t size) {
#ifdef __APPLE__
  return listxattr(path, buffer, size, XATTR_NOFOLLOW);
#else
  return llistxattr(path, buffer, size);
#endif
}

static ssize_t get_attribute(const char *path, const char *name, void *buffer,
                             size_t size) {
#ifdef __APPLE__
  return getxattr(path, name, buffer, size, 0, XATTR_NOFOLLOW);
#else
  return lgetxattr(path, name, buffer, size);
#endif
}

static int32_t same_attribute(const char *a, const char *b, const char *name) {
  ssize_t size = get_attribute(a, name, NULL, 0);
  if (size < 0) {
    return -errno;
  }
  // Large resource forks and other unusual metadata keep the original inode.
  if (size > 65536) {
    return 0;
  }
  ssize_t other_size = get_attribute(b, name, NULL, 0);
  if (other_size < 0) {
#ifdef __APPLE__
    return errno == ENOATTR ? 0 : -errno;
#else
    return errno == ENODATA ? 0 : -errno;
#endif
  }
#ifdef __APPLE__
  // A sandboxed app's own files are quarantined, and the stamp holds the time
  // the file was created, so a copy never has the same one. Being quarantined
  // is what carries over.
  if (strcmp(name, "com.apple.quarantine") == 0) {
    return 1;
  }
#endif
  if (size != other_size || size == 0) {
    return size == other_size;
  }
  char *values = malloc((size_t)size * 2);
  if (!values) {
    return -ENOMEM;
  }
  ssize_t left = get_attribute(a, name, values, (size_t)size);
  int32_t result = left < 0 ? -errno : 0;
  if (left == size) {
    ssize_t right = get_attribute(b, name, values + size, (size_t)size);
    result = right < 0 ? -errno :
        right == size && memcmp(values, values + size, (size_t)size) == 0;
  }
  free(values);
  return result;
}

static int32_t same_attributes(const char *a, const char *b) {
  ssize_t size = list_attributes(a, NULL, 0);
  if (size < 0) {
    return -errno;
  }
  ssize_t other_size = list_attributes(b, NULL, 0);
  if (other_size < 0) {
    return -errno;
  }
  if (size != other_size || size == 0) {
    return size == other_size;
  }
  char *names = malloc((size_t)size);
  if (!names) {
    return -ENOMEM;
  }
  ssize_t actual = list_attributes(a, names, (size_t)size);
  int32_t result = actual < 0 ? -errno : actual == size;
  // If all names in the first list are present in the equally sized second
  // list and have the same values, there are no extra attributes in either.
  for (ssize_t offset = 0; result == 1 && offset < size;) {
    const char *name = names + offset;
    result = same_attribute(a, b, name);
    offset += (ssize_t)strlen(name) + 1;
  }
  free(names);
  return result;
}

#ifdef __APPLE__
static int32_t same_acl(const char *a, const char *b) {
  int32_t result = 0;
  acl_t first = acl_get_link_np(a, ACL_TYPE_EXTENDED);
  int first_error = first ? 0 : errno;
  acl_t second = acl_get_link_np(b, ACL_TYPE_EXTENDED);
  int second_error = second ? 0 : errno;
  if (first_error && first_error != ENOENT) {
    result = -first_error;
  } else if (second_error && second_error != ENOENT) {
    result = -second_error;
  } else if (first && second) {
    char *left = acl_to_text(first, NULL);
    int left_error = left ? 0 : errno;
    char *right = acl_to_text(second, NULL);
    int right_error = right ? 0 : errno;
    if (left_error || right_error) {
      result = -(left_error ? left_error : right_error);
    } else if (left && right) {
      result = strcmp(left, right) == 0;
    }
    if (left) {
      acl_free(left);
    }
    if (right) {
      acl_free(right);
    }
  } else {
    result = !first && !second;
  }
  if (first) {
    acl_free(first);
  }
  if (second) {
    acl_free(second);
  }
  return result;
}
#endif

VAULT_EXPORT int32_t authpass_vault_path_kind(const char *path) {
  struct stat info;
  return inspect_file(path, &info);
}

// Gives the staged copy the permission bits of the original. Anything this
// cannot change is left for the comparison of the two to find.
VAULT_EXPORT int32_t authpass_vault_copy_mode(const char *original,
                                              const char *staged) {
  struct stat first, second;
  int32_t original_kind = inspect_file(original, &first);
  int32_t staged_kind = inspect_file(staged, &second);
  if (original_kind < 0 || staged_kind < 0) {
    return original_kind < 0 ? original_kind : staged_kind;
  }
  if (original_kind != vault_regular || staged_kind != vault_regular) {
    return 0;
  }
  return first.st_mode == second.st_mode ||
      chmod(staged, first.st_mode & 07777) == 0;
}

VAULT_EXPORT int32_t authpass_vault_metadata_matches(const char *a, const char *b) {
  struct stat first, second;
  int32_t original = inspect_file(a, &first);
  int32_t staged = inspect_file(b, &second);
  if (original < 0 || staged < 0) {
    return original < 0 ? original : staged;
  }
  if (staged != vault_regular) {
    return -EINVAL;
  }
  if (original != vault_regular ||
      first.st_uid != second.st_uid || first.st_gid != second.st_gid ||
      first.st_mode != second.st_mode) {
    return 0;
  }
#ifdef __APPLE__
  if (first.st_flags != second.st_flags) {
    return 0;
  }
  int32_t acl_result = same_acl(a, b);
  if (acl_result != 1) {
    return acl_result;
  }
#endif
  return same_attributes(a, b);
}
#endif
