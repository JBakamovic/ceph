#pragma once

#include <memory>

#include <boost/asio/basic_waitable_timer.hpp>
#include <boost/asio/ip/tcp.hpp>
#include <boost/intrusive_ptr.hpp>

#include "common/ceph_time.h"

namespace rgw {

// a WaitHandler that closes a stream if the timeout expires
template <typename Stream>
struct timeout_handler {
  // this handler may outlive the timer/stream, so we need to hold a reference
  // to keep the stream alive
  boost::intrusive_ptr<Stream> stream;

  explicit timeout_handler(boost::intrusive_ptr<Stream> stream) noexcept
      : stream(std::move(stream)) {}

  void operator()(boost::system::error_code ec) {
    if (!ec) { // wait was not canceled
      boost::system::error_code ec_ignored;
      stream->get_socket().cancel();
      stream->get_socket().shutdown(boost::asio::ip::tcp::socket::shutdown_both, ec_ignored);
    }
  }
};

// a timeout timer for stream operations
//
// start() is called before every read/write on the stream and cancel() after
// it, so a single small request involves several start/cancel pairs. Re-arming
// an asio timer each time costs a reactor update, and each cancellation posts
// an operation_aborted completion that wakes a thread just to discard it. So
// the timer is lazy: start() only records a deadline, and arms the timer if no
// wait is pending; cancel() only clears the deadline. When the wait completes
// the handler re-arms for a deadline that moved, ignores a cleared one, and
// only closes the stream once the current deadline has really passed.
//
// start(), cancel() and the wait handler must run on the same strand (the
// connection's), which also keeps the plain fields of state_t race-free.
template <typename Clock, typename Executor, typename Stream>
class basic_timeout_timer {
 public:
  using clock_type = Clock;
  using duration = typename clock_type::duration;
  using time_point = typename clock_type::time_point;
  using executor_type = Executor;

  explicit basic_timeout_timer(const executor_type& ex, duration dur,
                               boost::intrusive_ptr<Stream> stream)
      : timer(ex), dur(dur), stream(std::move(stream)),
        state(std::make_shared<state_t>())
  {
    state->timer = this;
  }
  ~basic_timeout_timer() {
    // a wait handler that already completed may still be queued; it must
    // not touch this object any more
    state->timer = nullptr;
  }

  basic_timeout_timer(const basic_timeout_timer&) = delete;
  basic_timeout_timer& operator=(const basic_timeout_timer&) = delete;

  void start() {
    if (dur.count() > 0) {
      state->deadline = clock_type::now() + dur;
      if (!state->pending) {
        arm(state->deadline);
      }
    }
  }

  void cancel() {
    if (dur.count() > 0) {
      state->deadline = time_point::max();  // no operation in progress
    }
  }

 private:
  using Timer = boost::asio::basic_waitable_timer<clock_type,
        boost::asio::wait_traits<clock_type>, executor_type>;

  struct state_t {
    basic_timeout_timer* timer = nullptr;  // null once the timer is gone
    time_point deadline = time_point::max();
    bool pending = false;  // an async_wait is outstanding
  };

  struct wait_handler {
    std::shared_ptr<state_t> state;
    // this handler may outlive the timer/stream, so we need to hold a
    // reference to keep the stream alive
    boost::intrusive_ptr<Stream> stream;

    void operator()(boost::system::error_code ec) {
      if (ec || !state->timer) {
        return;  // canceled because the timer was destroyed
      }
      state->pending = false;
      const time_point deadline = state->deadline;
      if (deadline == time_point::max()) {
        return;  // no operation in progress; next start() re-arms
      }
      if (clock_type::now() < deadline) {
        state->timer->arm(deadline);  // deadline moved: wait for the rest
        return;
      }
      timeout_handler<Stream>{std::move(stream)}(ec);
    }
  };

  void arm(time_point when) {
    state->pending = true;
    timer.expires_at(when);
    timer.async_wait(wait_handler{state, stream});
  }

  Timer timer;
  duration dur;
  boost::intrusive_ptr<Stream> stream;
  std::shared_ptr<state_t> state;
};

} // namespace rgw
