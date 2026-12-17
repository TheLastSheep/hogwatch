#include "CKernDarwin.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <mach/host_info.h>
#include <mach/mach.h>
#include <mach/mach_host.h>
#include <mach/processor_info.h>
#include <mach/vm_map.h>
#include <math.h>
#include <string.h>
#include <sys/sysctl.h>

static mach_port_t kd_cached_host_port(void) {
    static mach_port_t host_port = MACH_PORT_NULL;
    static dispatch_once_t once_token;
    dispatch_once(&once_token, ^{
        host_port = mach_host_self();
    });
    return host_port;
}

int kd_cpu_ticks(KdCpuCoreTicks *out, int max_cores) {
    natural_t num_cpus = 0;
    processor_info_array_t cpu_info = NULL;
    mach_msg_type_number_t num_cpu_info = 0;

    kern_return_t kr = host_processor_info(
        kd_cached_host_port(),
        PROCESSOR_CPU_LOAD_INFO,
        &num_cpus,
        &cpu_info,
        &num_cpu_info
    );
    if (kr != KERN_SUCCESS || cpu_info == NULL) {
        return 0;
    }

    int count = (int)num_cpus;
    if (out != NULL && max_cores > 0) {
        int limit = count < max_cores ? count : max_cores;
        processor_cpu_load_info_t load = (processor_cpu_load_info_t)cpu_info;
        for (int i = 0; i < limit; i++) {
            out[i].core_index = (uint32_t)i;
            out[i].user_ticks = (uint64_t)load[i].cpu_ticks[CPU_STATE_USER];
            out[i].system_ticks = (uint64_t)load[i].cpu_ticks[CPU_STATE_SYSTEM];
            out[i].idle_ticks = (uint64_t)load[i].cpu_ticks[CPU_STATE_IDLE];
            out[i].nice_ticks = (uint64_t)load[i].cpu_ticks[CPU_STATE_NICE];
        }
        count = limit;
    }

    vm_deallocate(
        mach_task_self(),
        (vm_address_t)cpu_info,
        (vm_size_t)(num_cpu_info * sizeof(integer_t))
    );
    return count;
}

bool kd_vm_stats(KdVmStats *out) {
    if (out == NULL) return false;
    memset(out, 0, sizeof(*out));

    vm_size_t page_size = 0;
    mach_port_t host = kd_cached_host_port();
    if (host_page_size(host, &page_size) != KERN_SUCCESS || page_size == 0) {
        page_size = 16384;
    }
    out->page_size = (uint64_t)page_size;

    vm_statistics64_data_t vm;
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    if (host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vm, &count) != KERN_SUCCESS) {
        return false;
    }

    uint64_t ps = (uint64_t)page_size;
    out->free_bytes = (uint64_t)vm.free_count * ps;
    out->active_bytes = (uint64_t)vm.active_count * ps;
    out->inactive_bytes = (uint64_t)vm.inactive_count * ps;
    out->wired_bytes = (uint64_t)vm.wire_count * ps;
    out->speculative_bytes = (uint64_t)vm.speculative_count * ps;
    out->compressed_bytes = (uint64_t)vm.compressor_page_count * ps;
    out->compressed_uncompressed_bytes = vm.total_uncompressed_pages_in_compressor * ps;
    out->purgeable_bytes = (uint64_t)vm.purgeable_count * ps;
    out->external_bytes = (uint64_t)vm.external_page_count * ps;
    out->internal_bytes = (uint64_t)vm.internal_page_count * ps;

    uint64_t memsize = 0;
    size_t len = sizeof(memsize);
    if (sysctlbyname("hw.memsize", &memsize, &len, NULL, 0) == 0) {
        out->total_ram_bytes = memsize;
    }

    struct xsw_usage xsw;
    len = sizeof(xsw);
    if (sysctlbyname("vm.swapusage", &xsw, &len, NULL, 0) == 0) {
        out->swap_total_bytes = xsw.xsu_total;
        out->swap_used_bytes = xsw.xsu_used;
        out->swap_free_bytes = xsw.xsu_avail;
    }

    int pressure = 1;
    len = sizeof(pressure);
    if (sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &len, NULL, 0) == 0) {
        out->memory_pressure_level = (uint32_t)pressure;
    } else {
        out->memory_pressure_level = 1;
    }
    return true;
}

typedef void *KdHIDClientRef;
typedef void *KdHIDServiceRef;
typedef void *KdHIDEventRef;

typedef KdHIDClientRef (*KdHIDCreateFn)(CFAllocatorRef);
typedef int (*KdHIDSetMatchingFn)(KdHIDClientRef, CFDictionaryRef);
typedef CFArrayRef (*KdHIDCopyServicesFn)(KdHIDClientRef);
typedef CFTypeRef (*KdHIDServiceCopyPropFn)(KdHIDServiceRef, CFStringRef);
typedef KdHIDEventRef (*KdHIDServiceCopyEventFn)(KdHIDServiceRef, int64_t, int32_t, int64_t);
typedef double (*KdHIDEventGetFloatFn)(KdHIDEventRef, int32_t);

typedef struct {
    KdHIDCreateFn create;
    KdHIDSetMatchingFn set_matching;
    KdHIDCopyServicesFn copy_services;
    KdHIDServiceCopyPropFn copy_prop;
    KdHIDServiceCopyEventFn copy_event;
    KdHIDEventGetFloatFn get_float;
    bool ready;
} KdHIDApi;

static const KdHIDApi *kd_hid_api(void) {
    static KdHIDApi api;
    static dispatch_once_t once_token;
    dispatch_once(&once_token, ^{
        void *iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
        if (iokit == NULL) return;
        api.create = (KdHIDCreateFn)dlsym(iokit, "IOHIDEventSystemClientCreate");
        api.set_matching = (KdHIDSetMatchingFn)dlsym(iokit, "IOHIDEventSystemClientSetMatching");
        api.copy_services = (KdHIDCopyServicesFn)dlsym(iokit, "IOHIDEventSystemClientCopyServices");
        api.copy_prop = (KdHIDServiceCopyPropFn)dlsym(iokit, "IOHIDServiceClientCopyProperty");
        api.copy_event = (KdHIDServiceCopyEventFn)dlsym(iokit, "IOHIDServiceClientCopyEvent");
        api.get_float = (KdHIDEventGetFloatFn)dlsym(iokit, "IOHIDEventGetFloatValue");
        api.ready = api.create && api.set_matching && api.copy_services && api.copy_prop && api.copy_event && api.get_float;
    });
    return &api;
}

int kd_hid_thermal_sensors(KdThermalSensor *out, int max_sensors) {
    if (out == NULL || max_sensors <= 0) return 0;

    const KdHIDApi *api = kd_hid_api();
    if (!api->ready) return 0;

    KdHIDClientRef client = api->create(kCFAllocatorDefault);
    if (client == NULL) return 0;

    int page = 0xff00;
    int usage = 0x0005;
    CFNumberRef page_num = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &page);
    CFNumberRef usage_num = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &usage);
    if (page_num == NULL || usage_num == NULL) {
        if (page_num) CFRelease(page_num);
        if (usage_num) CFRelease(usage_num);
        CFRelease(client);
        return 0;
    }

    CFStringRef keys[2] = {CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage")};
    CFTypeRef vals[2] = {page_num, usage_num};
    CFDictionaryRef match = CFDictionaryCreate(
        kCFAllocatorDefault,
        (const void **)keys,
        (const void **)vals,
        2,
        &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks
    );

    if (match != NULL) {
        api->set_matching(client, match);
    }

    int written = 0;
    CFArrayRef services = api->copy_services(client);
    if (services != NULL) {
        CFIndex count = CFArrayGetCount(services);
        for (CFIndex i = 0; i < count && written < max_sensors; i++) {
            KdHIDServiceRef svc = (KdHIDServiceRef)CFArrayGetValueAtIndex(services, i);
            KdHIDEventRef event = api->copy_event(svc, 15, 0, 0);
            if (event == NULL) continue;

            double celsius = api->get_float(event, (15 << 16));
            CFRelease(event);
            if (!isfinite(celsius) || celsius < -40.0 || celsius > 150.0) continue;

            CFTypeRef prod = api->copy_prop(svc, CFSTR("Product"));
            char name[128] = "Thermal Sensor";
            if (prod != NULL) {
                if (CFGetTypeID(prod) == CFStringGetTypeID()) {
                    CFStringGetCString((CFStringRef)prod, name, sizeof(name), kCFStringEncodingUTF8);
                }
                CFRelease(prod);
            }
            if (name[0] == '\0') {
                strlcpy(name, "Thermal Sensor", sizeof(name));
            }

            strlcpy(out[written].name, name, sizeof(out[written].name));
            out[written].celsius = celsius;
            written++;
        }
        CFRelease(services);
    }

    if (match) CFRelease(match);
    if (page_num) CFRelease(page_num);
    if (usage_num) CFRelease(usage_num);
    CFRelease(client);
    return written;
}
