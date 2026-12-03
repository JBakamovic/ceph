// -*- mode:C++; tab-width:8; c-basic-offset:2; indent-tabs-mode:t -*-
// vim: ts=8 sw=2 smarttab ft=cpp

#include "rgw/rgw_asio_frontend_timer.h"

#include <chrono>
#include <thread>
#include <boost/asio/io_context.hpp>
#include <boost/asio/ip/tcp.hpp>
#include <boost/smart_ptr/intrusive_ref_counter.hpp>
#include <gtest/gtest.h>

namespace {

using namespace std::chrono_literals;

// counts what timeout_handler does to the stream
struct MockSocket {
  int canceled = 0;
  int shutdowns = 0;
  void cancel() { ++canceled; }
  void shutdown(boost::asio::socket_base::shutdown_type,
                boost::system::error_code&) { ++shutdowns; }
};

struct MockStream : boost::intrusive_ref_counter<MockStream> {
  MockSocket socket;
  MockSocket& get_socket() { return socket; }
};

using clock_type = ceph::coarse_mono_clock;
using Timer = rgw::basic_timeout_timer<
    clock_type, boost::asio::io_context::executor_type, MockStream>;

constexpr auto timeout = 50ms;
// generous slack: coarse_mono_clock ticks in jiffies
constexpr auto well_past = 200ms;

void run_for(boost::asio::io_context& ctx, std::chrono::milliseconds d) {
  ctx.restart();
  ctx.run_for(d);
}

} // anonymous namespace

TEST(AsioFrontendTimer, Expires)
{
  boost::asio::io_context ctx;
  auto stream = boost::intrusive_ptr{new MockStream};
  Timer timer{ctx.get_executor(), timeout, stream};
  timer.start();
  run_for(ctx, well_past);
  EXPECT_EQ(1, stream->socket.canceled);
  EXPECT_EQ(1, stream->socket.shutdowns);
}

TEST(AsioFrontendTimer, CanceledDoesNotExpire)
{
  boost::asio::io_context ctx;
  auto stream = boost::intrusive_ptr{new MockStream};
  Timer timer{ctx.get_executor(), timeout, stream};
  timer.start();
  timer.cancel();
  run_for(ctx, well_past);
  EXPECT_EQ(0, stream->socket.shutdowns);
}

TEST(AsioFrontendTimer, ManyOperationsThenIdle)
{
  // like a busy keep-alive connection: many start/cancel pairs, then idle
  boost::asio::io_context ctx;
  auto stream = boost::intrusive_ptr{new MockStream};
  Timer timer{ctx.get_executor(), timeout, stream};
  for (int i = 0; i < 10000; ++i) {
    timer.start();
    timer.cancel();
  }
  run_for(ctx, well_past);
  EXPECT_EQ(0, stream->socket.shutdowns);
}

TEST(AsioFrontendTimer, RestartExtendsDeadline)
{
  // the first wait fires at the first deadline, which a later start() has
  // moved; it must re-arm instead of closing the stream
  boost::asio::io_context ctx;
  auto stream = boost::intrusive_ptr{new MockStream};
  Timer timer{ctx.get_executor(), timeout, stream};
  timer.start();
  run_for(ctx, 30ms);
  timer.cancel();
  timer.start();  // new deadline: ~80ms after the first start
  run_for(ctx, 30ms);  // past the first deadline, before the second
  EXPECT_EQ(0, stream->socket.shutdowns);
  run_for(ctx, well_past);  // now the operation really times out
  EXPECT_EQ(1, stream->socket.shutdowns);
}

TEST(AsioFrontendTimer, ExpiresAfterCancelAndRestart)
{
  // the wait armed by the first start() is still pending when the operation
  // finishes; the next operation must still time out on its own deadline
  boost::asio::io_context ctx;
  auto stream = boost::intrusive_ptr{new MockStream};
  Timer timer{ctx.get_executor(), timeout, stream};
  timer.start();
  timer.cancel();
  run_for(ctx, well_past);  // pending wait fires, finds no operation
  EXPECT_EQ(0, stream->socket.shutdowns);
  timer.start();
  run_for(ctx, well_past);
  EXPECT_EQ(1, stream->socket.shutdowns);
}

TEST(AsioFrontendTimer, DestroyWithPendingWait)
{
  boost::asio::io_context ctx;
  auto stream = boost::intrusive_ptr{new MockStream};
  {
    Timer timer{ctx.get_executor(), timeout, stream};
    timer.start();
  }
  run_for(ctx, well_past);
  EXPECT_EQ(0, stream->socket.shutdowns);
  // the canceled wait handler released its stream reference
  EXPECT_EQ(1, stream->use_count());
}

TEST(AsioFrontendTimer, ZeroDurationDisables)
{
  boost::asio::io_context ctx;
  auto stream = boost::intrusive_ptr{new MockStream};
  Timer timer{ctx.get_executor(), 0ms, stream};
  timer.start();
  run_for(ctx, well_past);
  EXPECT_EQ(0, stream->socket.shutdowns);
}
