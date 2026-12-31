# Pidfd Changelog

## Unreleased
- [Fix] `#cleanup` releases the GVL while it waits for the process, so other threads keep running.
- [Fix] `#cleanup` retries `waitid` when a handled signal interrupts it (`EINTR`), so it no longer returns before the process is reaped and leaves a zombie.
- [Fix] `Pidfd.supported?` closes its probe pidfd at once instead of leaving it open until GC.
- [Fix] `Pidfd::Errors::PidfdOpenFailedError` (from `Pidfd.new`) and `Pidfd::Errors::PidfdSignalFailedError` (from `#signal`) carry the system error text (e.g. "No such process") as their message instead of `-1`.
- [Fix] `#signal` returns `false` instead of raising `Pidfd::Errors::PidfdSignalFailedError` when the process exits and is reaped by someone else (its parent, `Process.wait` or `Process.detach`) right before the signal is sent.
- [Fix] `#alive?` and `#signal` no longer wait until the process exits when another thread is in `#cleanup` on the same `Pidfd`. `#alive?` returns `true` and `#signal` sends the signal while the process is alive.

## 1.0.1 (2026-11-02)
- [Breaking] Drop support for Ruby 3.2 (EOL March 2026). Minimum required Ruby is now 3.3.
- [Enhancement] Use dynamic Ruby warning category opt-in in test helpers
- [Change] Document Linux 5.4 as the minimum kernel. `#cleanup` uses `waitid(P_PIDFD)`, which Linux supports since 5.4. The 0.5.0 entry stated 5.3.

## 1.0.0 (2025-09-05)
- [Change] No changes. Just versioning update.

## 0.6.0 (2025-09-05)
- [Breaking] **BREAKING CHANGE**: Moved main API from `Pidfd::Pidfd` to `Pidfd` class
  - Old: `pidfd = Pidfd::Pidfd.new(pid)` → New: `pidfd = Pidfd.new(pid)`
  - Old: `Pidfd::Pidfd.supported?` → New: `Pidfd.supported?`
  - Old: `Pidfd::Pidfd.pidfd_open_syscall = 434` → New: `Pidfd.pidfd_open_syscall = 434`
  - Error classes remain namespaced as `Pidfd::Errors::*`
  - This simplifies the API and removes redundant nested class structure

## 0.5.0 (2025-09-05)
- [Feature] Initial release extracted from Karafka framework.
- [Feature] Core pidfd functionality for Linux 5.3+.
- [Feature] `Pidfd::Pidfd` class with process management capabilities.
- [Feature] `#alive?` method for race-free process status checking.
- [Feature] `#signal` method for safe signal delivery.
- [Feature] `#cleanup` method for zombie process reaping.
- [Feature] Platform support detection via `Pidfd::Pidfd.supported?`.
- [Feature] Configurable syscall numbers for different architectures.
- [Feature] Thread-safe operations with mutex protection.
- [Feature] Non-blocking process monitoring using IO.select.
- [Feature] Comprehensive error handling with custom exceptions.
- [Feature] Full test suite with RSpec.
- [Feature] GitHub Actions CI/CD pipeline.
- [Feature] Documentation and usage examples.
- [Enhancement] Uses FFI for direct syscall bindings.
- [Enhancement] Supports pidfd_open and pidfd_send_signal syscalls.
- [Enhancement] Implements waitid for process cleanup.
- [Enhancement] Compatible with Ruby 3.2+.
