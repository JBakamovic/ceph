// Cost of primitives Ceph uses on hot paths, on this CPU.
#include <atomic>
#include <chrono>
#include <cstdio>
#include <sched.h>
#include <thread>
#include <vector>
using clk = std::chrono::steady_clock;
template <class F> double ns_per(long n, F f) {
  auto t0 = clk::now(); for (long i = 0; i < n; ++i) f(i);
  return std::chrono::duration<double, std::nano>(clk::now() - t0).count() / n;
}
std::atomic<unsigned> a{0};
volatile int sink;
int main() {
  const long N = 50'000'000;
  printf("sched_getcpu           %6.2f ns\n", ns_per(N, [](long){ sink = sched_getcpu(); }));
  printf("atomic ++ (seq_cst)    %6.2f ns\n", ns_per(N, [](long){ a++; }));
  printf("fetch_add relaxed      %6.2f ns\n", ns_per(N, [](long){ a.fetch_add(1, std::memory_order_relaxed); }));
  printf("fetch_sub acq_rel      %6.2f ns\n", ns_per(N, [](long){ a.fetch_sub(1, std::memory_order_acq_rel); }));
  printf("load acquire           %6.2f ns\n", ns_per(N, [](long){ sink = a.load(std::memory_order_acquire); }));
  printf("load seq_cst           %6.2f ns\n", ns_per(N, [](long){ sink = a.load(); }));
  // contended spinlock: test-and-set (Ceph today) vs test-and-test-and-set
  for (int ttas = 0; ttas < 2; ++ttas) for (int th : {2, 4, 8, 16}) {
    std::atomic_flag f = ATOMIC_FLAG_INIT; std::atomic<bool> b{false}; long counter = 0;
    const long per = 400'000; std::vector<std::thread> v;
    auto t0 = clk::now();
    for (int t = 0; t < th; ++t) v.emplace_back([&]{
      for (long i = 0; i < per; ++i) {
        if (!ttas) { while (f.test_and_set(std::memory_order_acquire)) {} ++counter; f.clear(std::memory_order_release); }
        else { while (b.exchange(true, std::memory_order_acquire)) while (b.load(std::memory_order_relaxed)) asm volatile("isb" ::: "memory");
               ++counter; b.store(false, std::memory_order_release); }
      }});
    for (auto& t : v) t.join();
    double ns = std::chrono::duration<double, std::nano>(clk::now() - t0).count() / (per * th);
    printf("spinlock %-5s %2d thr  %7.1f ns/lock  (counter ok=%d)\n", ttas ? "TTAS" : "TAS", th, ns, counter == per * th);
  }
}
