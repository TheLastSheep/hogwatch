#include "CKernDarwin.h"

#include <dispatch/dispatch.h>
#include <errno.h>
#include <libproc.h>
#include <limits.h>
#include <mach/mach_time.h>
#include <stdlib.h>
#include <string.h>
#include <sys/proc.h>
#include <sys/proc_info.h>
#include <sys/resource.h>
#include <sys/sysctl.h>
#include <unistd.h>

static uint64_t kd_mach_ns(uint64_t ticks) {
    static mach_timebase_info_data_t tb = {0, 0};
    static dispatch_once_t once_token;
    dispatch_once(&once_token, ^{
        mach_timebase_info(&tb);
    });
    if (tb.denom == 0) {
        return ticks;
    }
    return (uint64_t)((__uint128_t)ticks * tb.numer / tb.denom);
}

int kd_list_pids(pid_t *pids, int max_count) {
    if (pids == NULL || max_count <= 0) {
        int count = proc_listallpids(NULL, 0);
        return count > 0 ? count : 0;
    }
    int safe_max = max_count;
    int max_allowed = INT_MAX / (int)sizeof(pid_t);
    if (safe_max > max_allowed) {
        safe_max = max_allowed;
    }
    int bytes = safe_max * (int)sizeof(pid_t);
    int count = proc_listallpids(pids, bytes);
    if (count <= 0) {
        return 0;
    }
    return count < safe_max ? count : safe_max;
}

bool kd_proc_bsdinfo(pid_t pid, KdProcBsdInfo *out) {
    if (out == NULL || pid < 0) return false;
    memset(out, 0, sizeof(*out));
    struct proc_bsdinfo info;
    int ret = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, (int)sizeof(info));
    if (ret < (int)sizeof(info)) return false;

    out->pid = (int32_t)info.pbi_pid;
    out->ppid = (int32_t)info.pbi_ppid;
    out->uid = info.pbi_uid;
    out->gid = info.pbi_gid;
    out->status = info.pbi_status;
    out->flags = info.pbi_flags;
    out->nice = info.pbi_nice;
    out->start_sec = info.pbi_start_tvsec;
    out->start_usec = info.pbi_start_tvusec;
    strlcpy(out->comm, info.pbi_comm, sizeof(out->comm));
    strlcpy(out->name, info.pbi_name, sizeof(out->name));
    return true;
}

bool kd_proc_taskinfo(pid_t pid, KdProcTaskInfo *out) {
    if (out == NULL || pid < 0) return false;
    memset(out, 0, sizeof(*out));
    struct proc_taskinfo info;
    int ret = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, (int)sizeof(info));
    if (ret < (int)sizeof(info)) return false;

    out->virtual_size = info.pti_virtual_size;
    out->resident_size = info.pti_resident_size;
    out->total_user_ns = kd_mach_ns(info.pti_total_user);
    out->total_system_ns = kd_mach_ns(info.pti_total_system);
    out->thread_count = info.pti_threadnum;
    out->running_threads = info.pti_numrunning;
    out->faults = info.pti_faults;
    out->pageins = info.pti_pageins;
    out->cow_faults = info.pti_cow_faults;
    out->context_switches = info.pti_csw;
    out->policy = info.pti_policy;
    out->priority = info.pti_priority;
    return true;
}

bool kd_proc_rusage(pid_t pid, KdProcRusage *out) {
    if (out == NULL || pid < 0) return false;
    memset(out, 0, sizeof(*out));
    struct rusage_info_v4 ri;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&ri) != 0) {
        return false;
    }
    out->user_ns = kd_mach_ns(ri.ri_user_time);
    out->system_ns = kd_mach_ns(ri.ri_system_time);
    out->phys_footprint = ri.ri_phys_footprint;
    out->resident_size = ri.ri_resident_size;
    out->wired_size = ri.ri_wired_size;
    out->disk_read_bytes = ri.ri_diskio_bytesread;
    out->disk_write_bytes = ri.ri_diskio_byteswritten;
    out->billed_energy = ri.ri_billed_energy;
    out->instructions = ri.ri_instructions;
    out->cycles = ri.ri_cycles;
    return true;
}

int kd_proc_path(pid_t pid, char *buf, int buf_size) {
    if (buf == NULL || buf_size <= 0 || pid <= 0) return -1;
    buf[0] = '\0';
    int len = proc_pidpath(pid, buf, (uint32_t)buf_size);
    return len > 0 ? len : -1;
}

int kd_proc_cmdline(pid_t pid, char *buf, int buf_size) {
    if (buf == NULL || buf_size <= 0 || pid <= 0) return -1;
    buf[0] = '\0';

    int argmax = 0;
    size_t size = sizeof(argmax);
    int mib_max[2] = {CTL_KERN, KERN_ARGMAX};
    if (sysctl(mib_max, 2, &argmax, &size, NULL, 0) != 0 || argmax <= 0) {
        argmax = 65536;
    }
    if (argmax > 262144) argmax = 262144;

    char *raw = (char *)malloc((size_t)argmax);
    if (raw == NULL) return -1;

    size = (size_t)argmax;
    int mib[3] = {CTL_KERN, KERN_PROCARGS2, pid};
    if (sysctl(mib, 3, raw, &size, NULL, 0) != 0 || size < sizeof(int)) {
        free(raw);
        return -1;
    }

    int nargs = 0;
    memcpy(&nargs, raw, sizeof(nargs));
    const char *p = raw + sizeof(nargs);
    const char *end = raw + size;

    while (p < end && *p != '\0') p++;
    while (p < end && *p == '\0') p++;

    int out_pos = 0;
    for (int i = 0; i < nargs && p < end; i++) {
        size_t alen = strnlen(p, (size_t)(end - p));
        if (i > 0 && out_pos + 1 < buf_size) {
            buf[out_pos++] = ' ';
        }
        int avail = buf_size - 1 - out_pos;
        if (avail > 0 && alen > 0) {
            int copy_len = (int)alen < avail ? (int)alen : avail;
            memcpy(buf + out_pos, p, (size_t)copy_len);
            out_pos += copy_len;
        }
        p += alen;
        if (p < end && *p == '\0') p++;
    }
    buf[out_pos] = '\0';
    free(raw);
    return out_pos;
}

bool kd_proc_is_translated(pid_t pid) {
    if (pid <= 0) return false;
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, pid};
    struct kinfo_proc kp;
    size_t len = sizeof(kp);
    if (sysctl(mib, 4, &kp, &len, NULL, 0) == 0 && len >= sizeof(kp)) {
        return (kp.kp_proc.p_flag & P_TRANSLATED) != 0;
    }
    if (pid == getpid()) {
        int val = 0;
        size_t vlen = sizeof(val);
        if (sysctlbyname("sysctl.proc_translated", &val, &vlen, NULL, 0) == 0) {
            return val == 1;
        }
    }
    return false;
}

int kd_set_nice(pid_t pid, int nice_val) {
    if (setpriority(PRIO_PROCESS, (id_t)pid, nice_val) != 0) {
        return -errno;
    }
    return 0;
}

int kd_get_nice(pid_t pid, int *out_nice) {
    if (out_nice == NULL) return -EINVAL;
    errno = 0;
    int val = getpriority(PRIO_PROCESS, (id_t)pid);
    if (errno != 0) return -errno;
    *out_nice = val;
    return 0;
}

int kd_set_efficiency_mode(pid_t pid, bool enabled) {
    if (setpriority(PRIO_DARWIN_PROCESS, (id_t)pid, enabled ? PRIO_DARWIN_BG : 0) != 0) {
        return -errno;
    }
    return 0;
}

bool kd_get_efficiency_mode(pid_t pid) {
    errno = 0;
    int val = getpriority(PRIO_DARWIN_PROCESS, (id_t)pid);
    return (errno == 0 && val > 0);
}
