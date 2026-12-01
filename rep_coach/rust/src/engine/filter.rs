//! One Euro filter (Casiez et al., 2012): an adaptive low-pass filter that
//! removes jitter when the signal is slow and keeps lag low when it is fast.
//! Ideal for joint angles coming from a per-frame pose detector.

const GAP_RESET_MS: i64 = 600;

#[derive(Debug, Clone)]
pub struct OneEuroFilter {
    min_cutoff: f32,
    beta: f32,
    d_cutoff: f32,
    x_prev: Option<f32>,
    dx_prev: f32,
    t_prev: i64,
}

fn alpha(cutoff_hz: f32, dt_s: f32) -> f32 {
    let tau = 1.0 / (2.0 * std::f32::consts::PI * cutoff_hz);
    1.0 / (1.0 + tau / dt_s)
}

impl OneEuroFilter {
    pub fn new(min_cutoff: f32, beta: f32, d_cutoff: f32) -> Self {
        Self {
            min_cutoff,
            beta,
            d_cutoff,
            x_prev: None,
            dx_prev: 0.0,
            t_prev: 0,
        }
    }

    /// Defaults tuned for joint angles in degrees sampled at 15-30 fps.
    pub fn for_angles() -> Self {
        Self::new(1.2, 0.015, 1.0)
    }

    pub fn reset(&mut self) {
        self.x_prev = None;
        self.dx_prev = 0.0;
    }

    pub fn filter(&mut self, x: f32, t_ms: i64) -> f32 {
        let Some(x_prev) = self.x_prev else {
            self.x_prev = Some(x);
            self.t_prev = t_ms;
            return x;
        };
        let gap = t_ms - self.t_prev;
        if gap <= 0 {
            return x_prev;
        }
        if gap > GAP_RESET_MS {
            // After a long tracking gap, don't drag stale state along.
            self.reset();
            return self.filter(x, t_ms);
        }
        let dt = gap as f32 / 1000.0;
        let dx = (x - x_prev) / dt;
        let a_d = alpha(self.d_cutoff, dt);
        let edx = self.dx_prev + a_d * (dx - self.dx_prev);
        let cutoff = self.min_cutoff + self.beta * edx.abs();
        let a = alpha(cutoff, dt);
        let x_hat = x_prev + a * (x - x_prev);
        self.x_prev = Some(x_hat);
        self.dx_prev = edx;
        self.t_prev = t_ms;
        x_hat
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn passes_first_sample_through() {
        let mut f = OneEuroFilter::for_angles();
        assert_eq!(f.filter(42.0, 0), 42.0);
    }

    #[test]
    fn converges_to_constant() {
        let mut f = OneEuroFilter::for_angles();
        f.filter(0.0, 0);
        let mut y = 0.0;
        for i in 1..120 {
            y = f.filter(100.0, i * 33);
        }
        assert!((y - 100.0).abs() < 1.0, "y = {y}");
    }

    #[test]
    fn reduces_jitter() {
        let mut f = OneEuroFilter::for_angles();
        let mut max_dev: f32 = 0.0;
        for i in 0..200 {
            let noise = if i % 2 == 0 { 4.0 } else { -4.0 };
            let y = f.filter(90.0 + noise, i * 33);
            if i > 20 {
                max_dev = max_dev.max((y - 90.0).abs());
            }
        }
        assert!(max_dev < 2.0, "max_dev = {max_dev}");
    }

    #[test]
    fn resets_after_gap() {
        let mut f = OneEuroFilter::for_angles();
        f.filter(10.0, 0);
        f.filter(10.0, 33);
        assert_eq!(f.filter(170.0, 5000), 170.0);
    }
}
