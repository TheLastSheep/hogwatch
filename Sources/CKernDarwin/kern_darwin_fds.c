#include "CKernDarwin.h"

#include <arpa/inet.h>
#include <libproc.h>
#include <limits.h>
#include <netinet/in.h>
#include <stdlib.h>
#include <string.h>
#include <sys/proc_info.h>
#include <sys/socket.h>

static void fill_in_sock(const struct in_sockinfo *ini, bool is_tcp, int tcp_state, KdOpenFdInfo *dst) {
    bool is_v6 = (ini->insi_vflag & INI_IPV6) != 0;
    if (is_tcp) {
        dst->socket_family = is_v6 ? KD_SOCK_TCP6 : KD_SOCK_TCP4;
        dst->tcp_state = tcp_state;
    } else {
        dst->socket_family = is_v6 ? KD_SOCK_UDP6 : KD_SOCK_UDP4;
        dst->tcp_state = -1;
    }
    dst->local_port = ntohs((uint16_t)ini->insi_lport);
    dst->remote_port = ntohs((uint16_t)ini->insi_fport);
    int af = is_v6 ? AF_INET6 : AF_INET;
    const void *lsrc = is_v6 ? (const void *)&ini->insi_laddr.ina_6 : (const void *)&ini->insi_laddr.ina_46.i46a_addr4;
    const void *fsrc = is_v6 ? (const void *)&ini->insi_faddr.ina_6 : (const void *)&ini->insi_faddr.ina_46.i46a_addr4;
    inet_ntop(af, lsrc, dst->local_addr, sizeof(dst->local_addr));
    inet_ntop(af, fsrc, dst->remote_addr, sizeof(dst->remote_addr));
}

int kd_proc_open_fds(pid_t pid, KdOpenFdInfo *out, int max_count, int *total_fd_count) {
    if (total_fd_count) *total_fd_count = 0;
    if (pid <= 0) return 0;

    int est_bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, NULL, 0);
    if (est_bytes <= 0) return 0;

    int padding = 32 * (int)sizeof(struct proc_fdinfo);
    if (est_bytes > INT_MAX - padding) return 0;
    int alloc_bytes = est_bytes + padding;
    struct proc_fdinfo *fds = (struct proc_fdinfo *)malloc((size_t)alloc_bytes);
    if (fds == NULL) return 0;

    int actual_bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, fds, alloc_bytes);
    if (actual_bytes <= 0) {
        free(fds);
        return 0;
    }
    int count = actual_bytes / (int)sizeof(struct proc_fdinfo);
    if (total_fd_count) *total_fd_count = count;
    if (out == NULL || max_count <= 0) {
        free(fds);
        return 0;
    }

    int written = 0;
    for (int i = 0; i < count && written < max_count; i++) {
        if (fds[i].proc_fdtype == PROX_FDTYPE_VNODE) {
            struct vnode_fdinfowithpath vpi;
            int r = proc_pidfdinfo(pid, fds[i].proc_fd, PROC_PIDFDVNODEPATHINFO, &vpi, (int)sizeof(vpi));
            if (r == (int)sizeof(vpi) && vpi.pvip.vip_path[0] != '\0') {
                KdOpenFdInfo *item = &out[written++];
                memset(item, 0, sizeof(*item));
                item->fd = fds[i].proc_fd;
                item->kind = KD_FD_VNODE;
                item->tcp_state = -1;
                strlcpy(item->path, vpi.pvip.vip_path, sizeof(item->path));
            }
        } else if (fds[i].proc_fdtype == PROX_FDTYPE_SOCKET) {
            struct socket_fdinfo si;
            int r = proc_pidfdinfo(pid, fds[i].proc_fd, PROC_PIDFDSOCKETINFO, &si, (int)sizeof(si));
            if (r == (int)sizeof(si)) {
                KdOpenFdInfo item;
                memset(&item, 0, sizeof(item));
                item.fd = fds[i].proc_fd;
                item.kind = KD_FD_SOCKET;
                item.tcp_state = -1;
                if (si.psi.soi_kind == SOCKINFO_TCP) {
                    fill_in_sock(&si.psi.soi_proto.pri_tcp.tcpsi_ini, true, si.psi.soi_proto.pri_tcp.tcpsi_state, &item);
                    out[written++] = item;
                } else if (si.psi.soi_kind == SOCKINFO_IN &&
                           (si.psi.soi_type == SOCK_DGRAM || si.psi.soi_protocol == IPPROTO_UDP || si.psi.soi_protocol == IPPROTO_TCP)) {
                    bool is_tcp = (si.psi.soi_type == SOCK_STREAM || si.psi.soi_protocol == IPPROTO_TCP);
                    fill_in_sock(&si.psi.soi_proto.pri_in, is_tcp, -1, &item);
                    out[written++] = item;
                } else if (si.psi.soi_kind == SOCKINFO_UN) {
                    item.socket_family = KD_SOCK_UNIX;
                    const char *sun_path = si.psi.soi_proto.pri_un.unsi_addr.ua_sun.sun_path;
                    size_t sun_max = sizeof(si.psi.soi_proto.pri_un.unsi_addr.ua_sun.sun_path);
                    size_t raw_len = strnlen(sun_path, sun_max);
                    size_t copy_len = raw_len < (sizeof(item.path) - 1) ? raw_len : (sizeof(item.path) - 1);
                    memcpy(item.path, sun_path, copy_len);
                    item.path[copy_len] = '\0';
                    if (item.path[0] != '\0') {
                        out[written++] = item;
                    }
                }
            }
        }
    }
    free(fds);
    return written;
}
