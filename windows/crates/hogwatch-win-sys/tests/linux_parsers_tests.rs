use hogwatch_model::{MemoryPressureLevel, ServiceStatus, SocketProtocol, SocketState};
use hogwatch_win_sys::linux_parsers::{
    is_whole_disk_name, parse_cpuinfo_brand, parse_desktop_entry, parse_etc_passwd,
    parse_os_release, parse_proc_diskstats, parse_proc_meminfo, parse_proc_net_dev,
    parse_proc_net_sockets, parse_proc_pid_io, parse_proc_pid_stat, parse_proc_pid_status,
    parse_proc_stat, parse_proc_uptime, parse_systemctl_unit_line,
};

#[test]
fn parses_proc_stat_cpu_and_per_core_jiffies() {
    let raw = "\
cpu  100 20 50 800 10 5 15 0 0 0
cpu0 60 10 25 400 5 2 8 0 0 0
cpu1 40 10 25 400 5 3 7 0 0 0
intr 12345
";
    let (tot, cores) = parse_proc_stat(raw);
    assert_eq!(tot.user, 100);
    assert_eq!(tot.nice, 20);
    assert_eq!(tot.system, 50);
    assert_eq!(tot.idle, 800);
    assert_eq!(tot.busy(), 190);
    assert_eq!(tot.total(), 1000);
    assert_eq!(cores.len(), 2);
    assert_eq!(cores[0].0, 0);
    assert_eq!(cores[1].0, 1);
}

#[test]
fn parses_proc_meminfo_and_pressure_tier() {
    let raw = "\
MemTotal:       16384000 kB
MemFree:         1024000 kB
MemAvailable:    3276800 kB
Buffers:          262144 kB
Cached:          2048000 kB
SwapTotal:       2097152 kB
SwapFree:        1048576 kB
SReclaimable:     512000 kB
Committed_AS:    8000000 kB
CommitLimit:    10240000 kB
";
    let mem = parse_proc_meminfo(raw);
    assert_eq!(mem.total_bytes, 16_384_000 * 1024);
    assert_eq!(mem.available_bytes, 3_276_800 * 1024);
    assert_eq!(mem.used_bytes, (16_384_000 - 3_276_800) * 1024);
    assert_eq!(mem.swap_used_bytes, 1_048_576 * 1024);
    assert!((mem.used_percent - 80.0).abs() < 0.01);
    assert_eq!(mem.pressure_level, MemoryPressureLevel::Warning);
}

#[test]
fn parses_proc_pid_stat_with_spaces_and_parens() {
    let line = "4242 (Web Content (Isolated)) S 1001 4242 4242 0 -1 4194304 100 0 2 0 1500 320 0 0 20 5 12 0 987654 1234567 512 18446744073709551615";
    let st = parse_proc_pid_stat(line).expect("proc stat");
    assert_eq!(st.pid, 4242);
    assert_eq!(st.comm, "Web Content (Isolated)");
    assert_eq!(st.state, 'S');
    assert_eq!(st.ppid, 1001);
    assert_eq!(st.utime, 1500);
    assert_eq!(st.stime, 320);
    assert_eq!(st.nice, 5);
    assert_eq!(st.num_threads, 12);
    assert_eq!(st.starttime_ticks, 987654);

    let status = parse_proc_pid_status(
        "Uid:\t1000\t1000\t1000\t1000\nThreads:\t12\nVmRSS:\t65536 kB\nRssAnon:\t32768 kB\n",
    );
    assert_eq!(status.uid, 1000);
    assert_eq!(status.threads, 12);
    assert_eq!(status.vm_rss_bytes, 65536 * 1024);
    assert_eq!(status.rss_anon_bytes, 32768 * 1024);
    assert_eq!(
        parse_proc_pid_io("read_bytes: 4096\nwrite_bytes: 8192\n"),
        (4096, 8192)
    );
}

#[test]
fn parses_disks_networks_and_sockets() {
    assert!(is_whole_disk_name("nvme0n1"));
    assert!(!is_whole_disk_name("nvme0n1p1"));
    assert!(is_whole_disk_name("sda"));
    assert!(!is_whole_disk_name("sda1"));
    assert!(!is_whole_disk_name("loop0"));

    let diskstats = "\
 259       0 nvme0n1 100 0 2048 50 40 0 1024 20 0 60 70 0 0 0 0
 259       1 nvme0n1p1 100 0 2048 50 40 0 1024 20 0 60 70 0 0 0 0
";
    let disks = parse_proc_diskstats(diskstats);
    assert_eq!(disks.len(), 1);
    assert_eq!(disks[0].device_name, "nvme0n1");
    assert_eq!(disks[0].sectors_read, 2048);

    let netdev = "\
Inter-|   Receive                                                |  Transmit
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
  eth0: 1000000 500 0 0 0 0 0 0 2000000 800 0 0 0 0 0 0
";
    let nets = parse_proc_net_dev(netdev);
    assert_eq!(nets.len(), 1);
    assert_eq!(nets[0].name, "eth0");
    assert_eq!(nets[0].rx_bytes, 1_000_000);
    assert_eq!(nets[0].tx_bytes, 2_000_000);

    let tcp = "\
  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode
   0: 0100007F:1F90 00000000:0000 0A 00000000:00000000 00:00000000 00000000  1000        0 55123 1
";
    let socks = parse_proc_net_sockets(tcp, SocketProtocol::Tcp);
    assert_eq!(socks.len(), 1);
    assert_eq!(socks[0].local_address, "127.0.0.1");
    assert_eq!(socks[0].local_port, 8080);
    assert_eq!(socks[0].state, SocketState::Listen);
    assert_eq!(socks[0].remote_address, None);
    assert_eq!(socks[0].inode, 55123);
}

#[test]
fn parses_desktop_entries_os_release_and_systemctl() {
    let entry = parse_desktop_entry(
        "[Desktop Entry]\nName=HogWatch\nExec=/usr/bin/hogwatch-app --hidden\nHidden=false\nX-GNOME-Autostart-enabled=true\n",
    )
    .expect("desktop entry");
    assert_eq!(entry.name, "HogWatch");
    assert!(!entry.hidden);
    assert_eq!(entry.gnome_enabled, Some(true));

    let svc = parse_systemctl_unit_line(
        "  docker.service                loaded active running Docker Application Container Engine",
        false,
    )
    .expect("systemd unit");
    assert_eq!(svc.name, "docker.service");
    assert_eq!(svc.status, ServiceStatus::Running);
    assert_eq!(svc.startup_type, "systemd-system");

    let (os_name, ver) =
        parse_os_release("PRETTY_NAME=\"Ubuntu 24.04.1 LTS\"\nVERSION_ID=\"24.04\"\n");
    assert_eq!(os_name, "Ubuntu 24.04.1 LTS");
    assert_eq!(ver, "24.04");
    assert_eq!(parse_proc_uptime("3600.75 14000.12\n"), 3600);
    assert_eq!(
        parse_cpuinfo_brand("processor\t: 0\nmodel name\t: AMD Ryzen 9 7950X\n"),
        "AMD Ryzen 9 7950X"
    );
    let users = parse_etc_passwd(
        "root:x:0:0:root:/root:/bin/bash\nharris:x:1000:1000::/home/harris:/bin/zsh\n",
    );
    assert_eq!(users.get(&1000).map(String::as_str), Some("harris"));
}
