# frozen_string_literal: true

RSpec.describe Pidfd do
  let(:pidfd) { nil }

  after do
    pidfd&.signal("KILL")
    pidfd&.cleanup
  end

  context "when checking if supported" do
    it "returns false on unsupported platforms" do
      if RUBY_DESCRIPTION.include?("darwin")
        expect(described_class.supported?).to be(false)
      else
        expect(described_class.supported?).to be(true)
      end
    end

    it "does not leave probe fds open until GC", :requires_linux do
      GC.disable
      before = Dir.children("/proc/self/fd").size
      50.times { described_class.supported? }

      expect(Dir.children("/proc/self/fd").size).to eq(before)
    ensure
      GC.enable
    end

    it "returns false without leaving an fd when pidfd cannot be opened", :requires_linux do
      before = Dir.children("/proc/self/fd").size
      described_class.pidfd_open_syscall = -1

      expect(described_class.supported?).to be(false)
      expect(Dir.children("/proc/self/fd").size).to eq(before)
    ensure
      described_class.pidfd_open_syscall = described_class::DEFAULT_PIDFD_OPEN_SYSCALL
    end
  end

  context "when on unsupported platform", if: RUBY_DESCRIPTION.include?("darwin") do
    it "raises error when trying to create pidfd" do
      expect { described_class.new(Process.pid) }.to raise_error(Pidfd::Errors::PidfdOpenFailedError)
    end
  end

  context "when on supported platform", unless: RUBY_DESCRIPTION.include?("darwin") do
    context "when fork is already dead" do
      subject(:pidfd) { described_class.new(fork { nil }) }

      # Give the fork time to die
      before do
        pidfd
        sleep(0.5)
      end

      it { expect(pidfd.alive?).to be(false) }
      it { expect(pidfd.signal("TERM")).to be(false) }
      it { expect { pidfd.cleanup }.not_to raise_error }
    end

    context "when fork is alive and we decide to kill it" do
      subject(:pidfd) { described_class.new(fork { sleep(60) }) }

      before { pidfd }

      it { expect(pidfd.alive?).to be(true) }
      it { expect(pidfd.signal("TERM")).to be(true) }

      context "when fork was killed by us" do
        before do
          pidfd.signal("KILL")
          sleep(0.5)
        end

        it { expect(pidfd.alive?).to be(false) }
      end
    end

    context "when cleaning up a fork that is still alive" do
      subject(:pidfd) { described_class.new(pid) }

      let(:pid) { fork { sleep(1) } }

      before { pidfd }

      it "does not block other threads while waiting" do
        ticks = []
        ticker = Thread.new do
          loop do
            ticks << Process.clock_gettime(Process::CLOCK_MONOTONIC)
            sleep(0.05)
          end
        end

        sleep(0.1)
        Thread.new { pidfd.cleanup }.join
        ticker.kill
        ticker.join

        expect(ticks.each_cons(2).map { |a, b| b - a }.max).to be < 0.5
      end

      context "when another thread waits in cleanup" do
        let!(:cleaner) { Thread.new { pidfd.cleanup } }

        before { Thread.pass until cleaner.stop? }

        after { cleaner.join }

        it "reports the fork as alive without waiting for its exit" do
          expect(pidfd.alive?).to be(true)
          expect(cleaner).to be_alive
        end

        it "sends a signal that ends the wait" do
          expect(pidfd.signal("KILL")).to be(true)
          expect(cleaner.value).to be(true)
          expect(pidfd.alive?).to be(false)
          expect(pidfd.signal("KILL")).to be(false)
        end

        it "returns nil from a second cleanup once the fork is reaped" do
          expect(pidfd.cleanup).to be_nil
          expect(cleaner.value).to be(true)
          expect { Process.waitpid(pid, Process::WNOHANG) }.to raise_error(Errno::ECHILD)
        end
      end

      it "does not close the pidfd while another thread checks it" do
        cleaner = nil
        allow(IO).to receive(:select).and_wrap_original do |original, *args|
          Process.kill("KILL", pid)
          cleaner = Thread.new { pidfd.cleanup }
          cleaner.join(0.3)
          original.call(*args)
        end

        expect(pidfd.alive?).to be(false)
        expect(cleaner.value).to be(true)
      end

      context "when a trapped signal arrives during the wait" do
        let(:previous_handler) { trap("CHLD") { nil } }

        before { previous_handler }

        after { trap("CHLD", previous_handler) }

        it "waits for the fork to exit and reaps it" do
          started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          other = fork { sleep(0.2) }

          pidfd.cleanup

          expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at).to be >= 0.9
          expect { Process.waitpid(pid, Process::WNOHANG) }.to raise_error(Errno::ECHILD)
        ensure
          Process.wait(other)
        end

        it "can check the fork from the signal handler" do
          checks = []
          trap("CHLD") { checks << pidfd.alive? }
          other = fork { sleep(0.2) }

          pidfd.cleanup

          expect(checks.first).to be(true)
        ensure
          Process.wait(other)
        end
      end
    end

    context "when the fork was already reaped elsewhere" do
      # Not named pidfd, so the outer after hook does not call cleanup again when this one fails
      subject(:reaped) { described_class.new(pid) }

      let(:pid) { fork { nil } }

      before do
        reaped
        Process.wait(pid)
      end

      it "finishes the cleanup" do
        expect(Timeout.timeout(5) { reaped.cleanup }).to be(true)
        expect(reaped.alive?).to be(false)
      end

      it "returns false when the process is reaped after the alive check" do
        # Fake being alive to simulate a race condition
        allow(IO).to receive(:select).and_return(nil)

        expect(reaped.signal("TERM")).to be(false)
      end
    end

    context "when we try to clean an already cleaned fork" do
      subject(:pidfd) { described_class.new(fork { nil }) }

      before do
        pidfd
        sleep(0.5)
        pidfd.cleanup
      end

      it { expect { pidfd.cleanup }.not_to raise_error }
    end

    context "when we try to send a signal to an already cleaned fork" do
      subject(:pidfd) { described_class.new(fork { nil }) }

      before do
        pidfd
        sleep(0.5)
        pidfd.cleanup
        # Fake being alive to simulate a race condition
        # note: since we do not signal after cleanup, this will not affect the execution
        allow(IO).to receive(:select).and_return(nil)
      end

      it { expect(pidfd.signal("TERM")).to be(false) }
    end

    context "when we could not open a pid" do
      it "names the cause when the pid is invalid" do
        expect { described_class.new(0) }
          .to raise_error(Pidfd::Errors::PidfdOpenFailedError, Errno::EINVAL.new.message)
      end

      it "names the cause when the process does not exist" do
        expect { described_class.new(999_999_999) }
          .to raise_error(Pidfd::Errors::PidfdOpenFailedError, Errno::ESRCH.new.message)
      end
    end

    context "when we could not send a signal" do
      subject(:pidfd) { described_class.new(fork { sleep(60) }) }

      it "names the cause" do
        pidfd
        described_class.pidfd_signal_syscall = -1

        expect { pidfd.signal("TERM") }
          .to raise_error(Pidfd::Errors::PidfdSignalFailedError, Errno::ENOSYS.new.message)
      ensure
        described_class.pidfd_signal_syscall = described_class::DEFAULT_PIDFD_SIGNAL_SYSCALL
      end
    end
  end
end
