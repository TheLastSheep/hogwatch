#ifndef CKERN_DARWIN_H
#define CKERN_DARWIN_H

#include <stdbool.h>
#include <stdint.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    int32_t pid;
    int32_t ppid;
    uint32_t uid;
    uint32_t gid;
    uint32_t status;
    uint32_t flags;
    int32_t nice;
    uint64_t start_sec;
    uint64_t start_usec;
    char comm[32];
    char name[64];
} KdProcBsdInfo;

typedef struct {
    uint64_t virtual_size;
    uint64_t resident_size;
    uint64_t total_user_ns;
    uint64_t total_system_ns;
    int32_t thread_count;
    int32_t running_threads;
    int32_t faults;
    int32_t pageins;
    int32_t cow_faults;
    int32_t context_switches;
    int32_t policy;
    int32_t priority;
} KdProcTaskInfo;

typedef struct {
    uint64_t user_ns;
    uint64_t system_ns;
    uint64_t phys_footprint;
    uint64_t resident_size;
    uint64_t wired_size;
    uint64_t disk_read_bytes;
    uint64_t disk_write_bytes;
    uint64_t billed_energy;
    uint64_t instructions;
    uint64_t cycles;
} KdProcRusage;

typedef enum {
    KD_FD_OTHER = 0,
    KD_FD_VNODE = 1,
    KD_FD_SOCKET = 2
} KdOpenFdKind;

typedef enum {
    KD_SOCK_NONE = 0,
    KD_SOCK_TCP4 = 1,
    KD_SOCK_TCP6 = 2,
    KD_SOCK_UDP4 = 3,
    KD_SOCK_UDP6 = 4,
    KD_SOCK_UNIX = 5
} KdSocketFamily;

typedef struct {
    int32_t fd;
    int32_t kind;
    int32_t socket_family;
    int32_t tcp_state;
    uint16_t local_port;
    uint16_t remote_port;
    char local_addr[64];
    char remote_addr[64];
    char path[1024];
} KdOpenFdInfo;

typedef struct {
    uint32_t core_index;
    uint64_t user_ticks;
    uint64_t system_ticks;
    uint64_t idle_ticks;
    uint64_t nice_ticks;
} KdCpuCoreTicks;

typedef struct {
    uint64_t page_size;
    uint64_t total_ram_bytes;
    uint64_t free_bytes;
    uint64_t active_bytes;
    uint64_t inactive_bytes;
    uint64_t wired_bytes;
    uint64_t speculative_bytes;
    uint64_t compressed_bytes;
    uint64_t compressed_uncompressed_bytes;
    uint64_t purgeable_bytes;
    uint64_t external_bytes;
    uint64_t internal_bytes;
    uint64_t swap_total_bytes;
    uint64_t swap_used_bytes;
    uint64_t swap_free_bytes;
    uint32_t memory_pressure_level;
} KdVmStats;

typedef struct {
    char name[128];
    double celsius;
} KdThermalSensor;

int kd_list_pids(pid_t *pids, int max_count);
bool kd_proc_bsdinfo(pid_t pid, KdProcBsdInfo *out);
bool kd_proc_taskinfo(pid_t pid, KdProcTaskInfo *out);
bool kd_proc_rusage(pid_t pid, KdProcRusage *out);
int kd_proc_path(pid_t pid, char *buf, int buf_size);
int kd_proc_cmdline(pid_t pid, char *buf, int buf_size);
bool kd_proc_is_translated(pid_t pid);
int kd_proc_open_fds(pid_t pid, KdOpenFdInfo *out, int max_count, int *total_fd_count);
int kd_cpu_ticks(KdCpuCoreTicks *out, int max_cores);
bool kd_vm_stats(KdVmStats *out);
int kd_set_nice(pid_t pid, int nice_val);
int kd_get_nice(pid_t pid, int *out_nice);
int kd_set_efficiency_mode(pid_t pid, bool enabled);
bool kd_get_efficiency_mode(pid_t pid);
int kd_hid_thermal_sensors(KdThermalSensor *out, int max_sensors);

#ifdef __cplusplus
}
#endif

#endif /* CKERN_DARWIN_H */
