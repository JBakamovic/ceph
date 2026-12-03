// -*- mode:C++; tab-width:8; c-basic-offset:2; indent-tabs-mode:t -*-
// vim: ts=8 sw=2 smarttab

#include "common/TrackedOp.h"
#include "common/JSONFormatter.h"
#include "global/global_context.h"

#include <chrono>
#include <memory>
#include <sstream>
#include <thread>
#include <vector>

#include <gtest/gtest.h>

namespace {

// what OpTracker::create_request() reads from its parameter
struct TestParams {
  utime_t stamp = ceph_clock_now();
  utime_t get_recv_stamp() const { return stamp; }
  utime_t get_throttle_stamp() const { return stamp; }
  utime_t get_recv_complete_stamp() const { return stamp; }
  utime_t get_dispatch_stamp() const { return stamp; }
};

class TestOp : public TrackedOp {
 public:
  using Ref = boost::intrusive_ptr<TestOp>;
  TestOp(const TestParams* p, OpTracker* tracker)
    : TrackedOp(tracker, p->stamp) {}
 private:
  void _dump_op_descriptor(std::ostream& out) const override { out << "test_op"; }
};

// number of ops currently listed by dump_historic_ops()
size_t historic_ops(OpTracker& tracker) {
  ceph::JSONFormatter f;
  EXPECT_TRUE(tracker.dump_historic_ops(&f));
  std::ostringstream ss;
  f.flush(ss);
  const std::string s = ss.str();
  size_t n = 0;
  for (size_t pos = s.find("test_op"); pos != std::string::npos;
       pos = s.find("test_op", pos + 1)) {
    ++n;
  }
  return n;
}

} // anonymous namespace

// Completed ops are handed to the op history service thread from every
// thread that drops the last reference to an op. With many threads doing
// that concurrently, every op must still end up in the history exactly once.
TEST(TrackedOp, HistoryReceivesEveryOpFromManyThreads)
{
  constexpr int nthreads = 32;
  constexpr int ops_per_thread = 1000;
  constexpr size_t total = size_t(nthreads) * ops_per_thread;

  OpTracker tracker(g_ceph_context, true /* tracking */, 8 /* shards */);
  tracker.set_history_size_and_duration(total * 2, 3600);

  std::vector<std::thread> threads;
  for (int t = 0; t < nthreads; ++t) {
    threads.emplace_back([&tracker] {
      TestParams params;
      for (int i = 0; i < ops_per_thread; ++i) {
        auto op = tracker.create_request<TestOp>(&params);
        op->mark_event("done");
      } // last reference dropped: op goes to the history service thread
    });
  }
  for (auto& t : threads) {
    t.join();
  }

  // the service thread drains its queues asynchronously (it backs off up
  // to ~128ms when idle), so wait for the history to settle
  size_t n = 0;
  for (int i = 0; i < 200; ++i) {
    n = historic_ops(tracker);
    if (n >= total) {
      break;
    }
    std::this_thread::sleep_for(std::chrono::milliseconds(50));
  }
  std::this_thread::sleep_for(std::chrono::milliseconds(300));
  EXPECT_EQ(total, historic_ops(tracker));  // all of them, and no duplicates

  tracker.on_shutdown();
}
