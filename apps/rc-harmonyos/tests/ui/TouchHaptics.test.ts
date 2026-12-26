import test from 'node:test';
import assert from 'node:assert/strict';
import { HapticLevel, TouchMode } from '../../entry/src/main/ets/v2/model/Models';
import { KbmControlHaptic, KbmHapticCue, kbmHapticFromNativeCue } from '../../entry/src/main/ets/v2/input/VirtualKbmModels';
import { ActiveMotorOwner, HapticCue, holdRingRadiusDp, resolveOhosHapticProfile, VirtualGamepadHaptics } from '../../entry/src/main/ets/v2/ui/TouchHaptics';
import { openPlayer, calls } from '../input/haptic-sdk.mjs';
import { setImmediate as settled } from 'node:timers/promises';

test('ui/TouchHapticsTest.holdRingRadiusMatchesTouchMode', () => {
  assert.equal(holdRingRadiusDp(TouchMode.Direct), 36);
  assert.equal(holdRingRadiusDp(TouchMode.Trackpad), 24);
});

test('native VKBM blank-area cue is light; unknown cues stay off', () => {
  for (const [cue, level] of [
    [0, KbmControlHaptic.OFF], [1, KbmControlHaptic.LIGHT], [2, KbmControlHaptic.MEDIUM],
    [3, KbmControlHaptic.STRONG], [4, KbmControlHaptic.LIGHT], [5, KbmControlHaptic.OFF], [99, KbmControlHaptic.OFF],
  ] as const) {
    assert.equal(kbmHapticFromNativeCue(cue), level, `cue ${cue}`);
  }
});

test('Harmony tiers keep their exact HD intensity/frequency and non-HD durations', () => {
  assert.equal(resolveOhosHapticProfile(HapticLevel.OFF), null);
  for (const [level, intensity, frequency, duration] of [
    [HapticLevel.LIGHT, 30, 82, 12], [HapticLevel.MEDIUM, 62, 56, 30], [HapticLevel.STRONG, 100, 34, 68],
  ] as const) {
    assert.deepEqual(resolveOhosHapticProfile(level), { intensity, frequency, secondPulseDelayMs: 0,
      secondPulseIntensity: 0, secondPulseFrequency: 0, timeFallbackMs: duration, durationMs: duration });
  }
  assert.deepEqual(resolveOhosHapticProfile(HapticLevel.MEDIUM, HapticCue.WHEEL_OPEN), {
    intensity: 45, frequency: 68, secondPulseDelayMs: 28, secondPulseIntensity: 62,
    secondPulseFrequency: 56, timeFallbackMs: 36, durationMs: 46,
  });
});

test('pre-18 uses time; API 18 non-HD uses continuous or falls back once on unsupported hardware', async () => {
  for (const [sdk, hd, continuous, effect] of [
    [17, true, true, 12], [18, false, true, [['continuous', 0, 12, 30, 82]]], [18, false, false, 12],
  ] as const) {
    const player = await openPlayer(sdk, hd, continuous);
    player.play(HapticLevel.LIGHT);
    await settled();
    assert.deepEqual(calls, [[effect, 'touch']]);
  }
});

test('touch honors Off, and a supported HD wheel cue emits a single two-pulse pattern', async () => {
  const player = await openPlayer();
  player.play(HapticLevel.OFF);
  player.playPreview(HapticLevel.OFF);
  await settled();
  assert.deepEqual(calls, []);
  player.play(HapticLevel.MEDIUM, KbmHapticCue.WHEEL_OPEN);
  await settled();
  assert.deepEqual(calls, [[[['transient', 0, 45, 68], ['transient', 28, 62, 56]], 'touch']]);
});

test('only enabled preview interrupts rumble; normal touch resumes before the old deadline', async () => {
  const clock = VirtualGamepadHaptics.clockMs;
  try {
    let now = 1000;
    VirtualGamepadHaptics.clockMs = () => now;
    VirtualGamepadHaptics.resetArbitrationForTest();
    const player = await openPlayer(17);
    VirtualGamepadHaptics.noteMotorStartLocked(ActiveMotorOwner.RUMBLE, now, 180);
    now += 10;
    player.play(HapticLevel.STRONG);
    player.playPreview(HapticLevel.OFF);
    await settled();
    assert.deepEqual(calls, []);
    assert.equal(VirtualGamepadHaptics.isRumbleActive(), true);
    player.playPreview(HapticLevel.STRONG);
    await settled();
    assert.deepEqual(calls, ['stop', [68, 'touch']]);
    assert.equal(VirtualGamepadHaptics.isRumbleActive(), false);
    assert.equal(VirtualGamepadHaptics.shouldCancelForRumbleStopLocked(now + 5), false);
    now += 50;
    player.play(HapticLevel.MEDIUM);
    await settled();
    assert.deepEqual(calls, ['stop', [68, 'touch'], [30, 'touch']]);
  } finally {
    VirtualGamepadHaptics.resetArbitrationForTest();
    VirtualGamepadHaptics.clockMs = clock;
  }
});

test('ui/TouchHapticsTest.motorArbitrationProtectsPreviewAndCancelsActiveRumbleOnly', () => {
  const prevClock = VirtualGamepadHaptics.clockMs;
  try {
    const now = 1000;
    VirtualGamepadHaptics.clockMs = (): number => now;
    VirtualGamepadHaptics.resetArbitrationForTest();

    assert.equal(VirtualGamepadHaptics.shouldCancelForRumbleStopLocked(now), false);

    // RUMBLE -> PREVIEW -> 0/0 stop must NOT cancel the preview.
    VirtualGamepadHaptics.noteMotorStartLocked(ActiveMotorOwner.RUMBLE, now, 180);
    assert.equal(VirtualGamepadHaptics.isRumbleActive(), true);
    let cancellations = 0;
    VirtualGamepadHaptics.interruptRumbleForPreviewLocked((): void => {
      cancellations += 1;
    });
    assert.equal(cancellations, 1);
    assert.equal(VirtualGamepadHaptics.isRumbleActive(), false);
    VirtualGamepadHaptics.noteMotorStartLocked(ActiveMotorOwner.PREVIEW, now + 10, 85);
    VirtualGamepadHaptics.interruptRumbleForPreviewLocked((): void => {
      throw new Error('must not cancel a preview');
    });
    assert.equal(VirtualGamepadHaptics.shouldCancelForRumbleStopLocked(now + 20), false);
    VirtualGamepadHaptics.clearRumbleStateLocked();
    assert.equal(VirtualGamepadHaptics.isRumbleActive(), false);
    assert.equal(VirtualGamepadHaptics.shouldCancelForRumbleStopLocked(now + 20), false);

    // Touch key owns the motor -> rumble 0/0 must NOT cancel it.
    VirtualGamepadHaptics.noteMotorStartLocked(ActiveMotorOwner.TOUCH_KEY, now, 20);
    assert.equal(VirtualGamepadHaptics.shouldCancelForRumbleStopLocked(now + 5), false);

    // RUMBLE -> 0/0 stop MUST cancel active rumble while active, not after expiry.
    VirtualGamepadHaptics.noteMotorStartLocked(ActiveMotorOwner.RUMBLE, now, 180);
    assert.equal(VirtualGamepadHaptics.isRumbleActive(), true);
    assert.equal(VirtualGamepadHaptics.shouldCancelForRumbleStopLocked(now + 50), true);
    assert.equal(VirtualGamepadHaptics.shouldCancelForRumbleStopLocked(now + 180), false);

    VirtualGamepadHaptics.clearRumbleStateLocked();
    assert.equal(VirtualGamepadHaptics.isRumbleActive(), false);
    assert.equal(VirtualGamepadHaptics.shouldCancelForRumbleStopLocked(now + 50), false);
  } finally {
    VirtualGamepadHaptics.resetArbitrationForTest();
    VirtualGamepadHaptics.clockMs = prevClock;
  }
});
