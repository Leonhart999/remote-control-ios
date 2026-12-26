/// Display orientation, corresponding to platform quarter turns 0, 1, 2, 3.
#[derive(Clone, Copy)]
#[repr(u8)]
pub enum Rotation {
    R0,
    R90,
    R180,
    R270,
}

#[derive(Clone, Copy)]
pub struct GyroSample {
    /// Device-frame X/Y/Z angular velocities in radians per second. Roll is unused.
    pub rate: [f32; 3],
    pub dt_sec: f32,
    pub rotation: Rotation,
}

impl GyroSample {
    /// Integrated yaw/pitch in screen coordinates (right/down). Use f64 for
    /// the product so any finite f32 sensor value has a finite scaled delta.
    fn travel(self, sensitivity: f32) -> [f64; 2] {
        const DEADZONE: f32 = 0.015;
        let [gx, gy, gz] = self.rate;
        if !gx.is_finite()
            || !gy.is_finite()
            || !gz.is_finite()
            || !self.dt_sec.is_finite()
            || self.dt_sec <= 0.0
            || !sensitivity.is_finite()
            || gx.hypot(gy) < DEADZONE
        {
            return [0.0; 2];
        }
        let (x, y) = match self.rotation {
            Rotation::R0 => (-gy, -gx),
            Rotation::R90 => (-gx, gy),
            Rotation::R180 => (gy, gx),
            Rotation::R270 => (gx, -gy),
        };
        let scale = f64::from(self.dt_sec.min(0.05)) * f64::from(sensitivity.clamp(0.2, 3.0));
        [f64::from(x) * scale, f64::from(y) * scale]
    }

    /// Relative normalized stick travel (right/up). At unit sensitivity one
    /// radian is one center-to-edge displacement; this is not an absolute position.
    pub fn stick_delta(self, sensitivity: f32) -> [f32; 2] {
        let [x, y] = self.travel(sensitivity);
        [x.clamp(-1.0, 1.0) as f32, (-y).clamp(-1.0, 1.0) as f32]
    }
}

/// Keep one per active aim session; a fresh instance has no fractional motion.
#[derive(Default)]
pub struct GyroAim {
    remainder: [f64; 2],
}

impl GyroAim {
    /// Relative mouse counts, right/down positive. Slow movement accumulates
    /// rather than being rounded away at high sensor sample rates.
    pub fn delta(&mut self, sample: GyroSample, sensitivity: f32) -> [i32; 2] {
        let travel = sample.travel(sensitivity);
        std::array::from_fn(|i| {
            let counts = self.remainder[i] + travel[i] * 420.0;
            self.remainder[i] = counts.fract();
            counts as i32
        })
    }
}
