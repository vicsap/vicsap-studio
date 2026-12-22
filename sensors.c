#include <IOKit/IOKitLib.h>
#include <libkern/OSByteOrder.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
typedef unsigned int U;
typedef unsigned char B;
typedef struct {
  U key;
  B ver[6];
  struct {
    unsigned short a, b;
    U c, d, e;
  } p;
  struct {
    U size, type;
    B attr;
  } info;
  B result, status, cmd;
  U index;
  B data[32];
} Packet;
static io_connect_t port;
static int query(Packet *in, Packet *out) {
  size_t n = sizeof(Packet);
  return IOConnectCallStructMethod(port, 2, in, sizeof(Packet), out, &n) == 0 &&
         !out->result;
}
double sensor(const char *key) {
  if (!port) {
    io_service_t s = IOServiceGetMatchingService(kIOMainPortDefault,
                                                 IOServiceMatching("AppleSMC"));
    if (!s)
      return NAN;
    IOServiceOpen(s, mach_task_self(), 0, &port);
    IOObjectRelease(s);
    if (!port)
      return NAN;
  }
  Packet in = {0}, out = {0};
  in.key = OSReadBigInt32(key, 0);
  in.cmd = 9;
  if (!query(&in, &out) || out.info.size > 32)
    return NAN;
  in.info = out.info;
  in.cmd = 5;
  if (!query(&in, &out))
    return NAN;
  if (in.info.type == 'flt ') {
    float f;
    memcpy(&f, out.data, 4);
    return f;
  }
  if (in.info.type == 'sp78')
    return (short)OSReadBigInt16(out.data, 0) / 256.;
  if (in.info.type == 'fpe2')
    return OSReadBigInt16(out.data, 0) / 4.;
  if (in.info.size == 1)
    return out.data[0];
  if (in.info.size == 4)
    return OSReadBigInt32(out.data, 0);
  return NAN;
}
#ifdef TEST
int main() {
  printf("fan %f %f\n", sensor("FNum"), sensor("F0Ac"));
  int n = sensor("#KEY");
  for (int i = 0; i < n && i < 10000; i++) {
    Packet a = {.cmd = 8, .index = i}, b = {0};
    if (query(&a, &b) && b.key >> 24 == 'T') {
      char k[5] = {0};
      OSWriteBigInt32(k, 0, b.key);
      double t = sensor(k);
      if (t > 1 && t < 120)
        printf("%s %.1f ", k, t);
    }
  }
}
#endif
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <mach/mach.h>
#include <net/if.h>
#include <net/route.h>
#include <sys/sysctl.h>
void collect(double *v, char *name, const char *selected, char *available) {
  mach_port_t h = mach_host_self();
  host_cpu_load_info_data_t c = {0};
  mach_msg_type_number_t n = HOST_CPU_LOAD_INFO_COUNT;
  host_statistics(h, HOST_CPU_LOAD_INFO, (host_info_t)&c, &n);
  for (int i = 0; i < 4; i++)
    v[i] = c.cpu_ticks[i];
  vm_statistics64_data_t m = {0};
  n = HOST_VM_INFO64_COUNT;
  host_statistics64(h, HOST_VM_INFO64, (host_info64_t)&m, &n);
  mach_port_deallocate(mach_task_self(), h);
  double p = vm_kernel_page_size;
  v[4] = p * m.wire_count;
  v[5] = p * m.active_count;
  v[6] = p * m.inactive_count;
  v[7] = p * m.free_count;
  v[8] = p * m.compressor_page_count;
  struct xsw_usage x = {0};
  size_t len = sizeof x;
  sysctlbyname("vm.swapusage", &x, &len, 0, 0);
  v[9] = x.xsu_used;
  getloadavg(v + 10, 3);
  struct ifaddrs *list;
  if (!getifaddrs(&list)) {
    double best = -1;
    struct if_msghdr2 *msg;
    int mib[] = {CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0};
    size_t size = 0;
    if (sysctl(mib, 6, NULL, &size, NULL, 0)) {
      freeifaddrs(list);
      return;
    }
    char *buf = malloc(size);
    if (buf && !sysctl(mib, 6, buf, &size, NULL, 0))
      for (char *a = buf; a < buf + size; a += msg->ifm_msglen) {
        msg = (void *)a;
        if (!msg->ifm_msglen)
          break;
        if (msg->ifm_type == RTM_IFINFO2) {
          char id[IF_NAMESIZE];
          if (!if_indextoname(msg->ifm_index, id) || !strcmp(id, "lo0"))
            continue;
          for (struct ifaddrs *it = list; it; it = it->ifa_next) {
            if (!it->ifa_addr || it->ifa_addr->sa_family != AF_INET ||
                strcmp(id, it->ifa_name) || !(it->ifa_flags & IFF_UP))
              continue;
            double rx = msg->ifm_data.ifi_ibytes, tx = msg->ifm_data.ifi_obytes;
            if (strlen(available) + strlen(id) + 1 < 1024) {
              strlcat(available, id, 1024);
              strlcat(available, ",", 1024);
            }
            if (*selected ? !strcmp(selected, id)
                          : (!strncmp(id, "en", 2) && rx + tx > best)) {
              best = rx + tx;
              v[13] = rx;
              v[14] = tx;
              snprintf(
                  name, 32, "%s %s", id,
                  inet_ntoa(((struct sockaddr_in *)it->ifa_addr)->sin_addr));
            }
          }
        }
      }
    freeifaddrs(list);
    free(buf);
  }
}
