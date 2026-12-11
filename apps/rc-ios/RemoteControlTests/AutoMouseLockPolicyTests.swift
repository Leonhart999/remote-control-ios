import XCTest

final class AutoMouseLockPolicyTests: XCTestCase {
    func testAutoStartsWhenHostRequestsAndMouseAvailable() {
        var policy = AutoMouseLockPolicy()

        XCTAssertEqual(policy.onHostRelativeMouse(active: true, canAutoLock: false), .none)
        XCTAssertTrue(policy.hostRequested)
        XCTAssertFalse(policy.isLocked)

        XCTAssertEqual(policy.onHostRelativeMouse(active: true, canAutoLock: true), .startAutoLock)
        policy.didStartLock(automatic: true)
        XCTAssertTrue(policy.isLocked)
        XCTAssertTrue(policy.lockedAutomatically)
        XCTAssertFalse(policy.suppressedUntilHostReleases)

        // Duplicate host-active notifications while already locked are no-ops.
        XCTAssertEqual(policy.onHostRelativeMouse(active: true, canAutoLock: true), .none)
    }

    func testAutoStopsWhenHostReleases() {
        var policy = AutoMouseLockPolicy()

        XCTAssertEqual(policy.onHostRelativeMouse(active: true, canAutoLock: true), .startAutoLock)
        policy.didStartLock(automatic: true)

        XCTAssertEqual(policy.onHostRelativeMouse(active: false, canAutoLock: true), .stopAutoLock)
        XCTAssertFalse(policy.hostRequested)
        policy.didEndLock(userInitiated: false)
        XCTAssertFalse(policy.isLocked)
        XCTAssertFalse(policy.lockedAutomatically)
        XCTAssertFalse(policy.suppressedUntilHostReleases)
    }

    func testManualLockPreservedWhenHostReleases() {
        var policy = AutoMouseLockPolicy()

        policy.didStartLock(automatic: false)
        XCTAssertTrue(policy.isLocked)
        XCTAssertFalse(policy.lockedAutomatically)

        XCTAssertEqual(policy.onHostRelativeMouse(active: true, canAutoLock: true), .none)
        XCTAssertTrue(policy.hostRequested)
        XCTAssertFalse(policy.lockedAutomatically)

        XCTAssertEqual(policy.onHostRelativeMouse(active: false, canAutoLock: true), .none)
        XCTAssertFalse(policy.hostRequested)
        XCTAssertTrue(policy.isLocked)
        XCTAssertFalse(policy.lockedAutomatically)
    }

    func testUserExitSuppressesRelockUntilHostReleasesAndRerequests() {
        var policy = AutoMouseLockPolicy()

        XCTAssertEqual(policy.onHostRelativeMouse(active: true, canAutoLock: true), .startAutoLock)
        policy.didStartLock(automatic: true)

        // User unlocks via Esc or Unlock button while host still wants relative mouse.
        policy.didEndLock(userInitiated: true)
        XCTAssertFalse(policy.isLocked)
        XCTAssertFalse(policy.lockedAutomatically)
        XCTAssertTrue(policy.hostRequested)
        XCTAssertTrue(policy.suppressedUntilHostReleases)

        // Must not immediately re-lock while host remains in relative mode.
        XCTAssertEqual(policy.onHostRelativeMouse(active: true, canAutoLock: true), .none)

        // Host exits relative mode: suppression clears.
        XCTAssertEqual(policy.onHostRelativeMouse(active: false, canAutoLock: true), .none)
        XCTAssertFalse(policy.hostRequested)
        XCTAssertFalse(policy.suppressedUntilHostReleases)

        // Host re-enters relative mode: auto-lock resumes.
        XCTAssertEqual(policy.onHostRelativeMouse(active: true, canAutoLock: true), .startAutoLock)
    }

    func testManualLockClearsSuppression() {
        var policy = AutoMouseLockPolicy()

        XCTAssertEqual(policy.onHostRelativeMouse(active: true, canAutoLock: true), .startAutoLock)
        policy.didStartLock(automatic: true)
        policy.didEndLock(userInitiated: true)
        XCTAssertTrue(policy.suppressedUntilHostReleases)

        policy.didStartLock(automatic: false)
        XCTAssertTrue(policy.isLocked)
        XCTAssertFalse(policy.lockedAutomatically)
        XCTAssertFalse(policy.suppressedUntilHostReleases)

        // Host release does not stop the manual lock.
        XCTAssertEqual(policy.onHostRelativeMouse(active: false, canAutoLock: true), .none)
        XCTAssertTrue(policy.isLocked)
    }

    func testUserExitWithoutHostRequestDoesNotSuppress() {
        var policy = AutoMouseLockPolicy()

        policy.didStartLock(automatic: false)
        policy.didEndLock(userInitiated: true)
        XCTAssertFalse(policy.suppressedUntilHostReleases)
        XCTAssertEqual(policy.onHostRelativeMouse(active: true, canAutoLock: true), .startAutoLock)
    }

    func testNonUserExitClearsHostRequestWithoutSuppressingFreshSignal() {
        var policy = AutoMouseLockPolicy()

        XCTAssertEqual(policy.onHostRelativeMouse(active: true, canAutoLock: true), .startAutoLock)
        policy.didStartLock(automatic: true)

        // Background, disconnect, or system revoke ends lock non-user-initiated.
        policy.didEndLock(userInitiated: false)
        XCTAssertFalse(policy.isLocked)
        XCTAssertFalse(policy.lockedAutomatically)
        XCTAssertFalse(policy.hostRequested)
        XCTAssertFalse(policy.suppressedUntilHostReleases)

        // A fresh host signal later can auto-lock again.
        XCTAssertEqual(policy.onHostRelativeMouse(active: true, canAutoLock: true), .startAutoLock)
    }

    func testResetClearsSuppressionAndLockState() {
        var policy = AutoMouseLockPolicy()

        XCTAssertEqual(policy.onHostRelativeMouse(active: true, canAutoLock: true), .startAutoLock)
        policy.didStartLock(automatic: true)
        policy.didEndLock(userInitiated: true)
        XCTAssertTrue(policy.suppressedUntilHostReleases)
        XCTAssertTrue(policy.hostRequested)

        policy.reset()
        XCTAssertFalse(policy.hostRequested)
        XCTAssertFalse(policy.isLocked)
        XCTAssertFalse(policy.lockedAutomatically)
        XCTAssertFalse(policy.suppressedUntilHostReleases)

        XCTAssertEqual(policy.onHostRelativeMouse(active: true, canAutoLock: true), .startAutoLock)
    }
}
