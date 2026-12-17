#include <libproc.h>
#include <sys/resource.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <unistd.h>

static inline void sampleGlint(const char *phase, int cycle) {
    struct rusage_info_v6 info = {0};
    if (proc_pid_rusage(getpid(), RUSAGE_INFO_V6, (rusage_info_t *)&info) != 0) {
        perror("proc_pid_rusage");
        _exit(2);
    }
    mach_timebase_info_data_t ratio;
    mach_timebase_info(&ratio);
    double ns = (double)ratio.numer / ratio.denom;
    printf("%s,%d,%.0f,%llu,%llu,%.0f,%llu,%llu,%llu,%.0f\n",
           phase, cycle, mach_continuous_time() * ns, info.ri_phys_footprint, info.ri_resident_size,
           (info.ri_user_time + info.ri_system_time) * ns, info.ri_interrupt_wkups,
           info.ri_pkg_idle_wkups, info.ri_energy_nj, (info.ri_child_user_time + info.ri_child_system_time) * ns);
    fflush(stdout);
}
