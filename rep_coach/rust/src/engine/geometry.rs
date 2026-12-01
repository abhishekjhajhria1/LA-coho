//! Small 2D vector helpers. Image coordinates: x to the right, y downwards.

use std::ops::{Add, Mul, Sub};

#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct Vec2 {
    pub x: f32,
    pub y: f32,
}

impl Vec2 {
    pub const fn new(x: f32, y: f32) -> Self {
        Self { x, y }
    }

    pub fn dot(self, o: Vec2) -> f32 {
        self.x * o.x + self.y * o.y
    }

    pub fn cross(self, o: Vec2) -> f32 {
        self.x * o.y - self.y * o.x
    }

    pub fn len(self) -> f32 {
        self.dot(self).sqrt()
    }

    pub fn dist(self, o: Vec2) -> f32 {
        (self - o).len()
    }

    pub fn lerp(self, o: Vec2, t: f32) -> Vec2 {
        self + (o - self) * t
    }

    pub fn mid(self, o: Vec2) -> Vec2 {
        self.lerp(o, 0.5)
    }

    /// Unit vector pointing `deg` degrees clockwise from straight up
    /// (in y-down image space a positive angle leans towards +x).
    pub fn from_up_angle(deg: f32) -> Vec2 {
        let r = deg.to_radians();
        Vec2::new(r.sin(), -r.cos())
    }
}

impl Add for Vec2 {
    type Output = Vec2;
    fn add(self, o: Vec2) -> Vec2 {
        Vec2::new(self.x + o.x, self.y + o.y)
    }
}

impl Sub for Vec2 {
    type Output = Vec2;
    fn sub(self, o: Vec2) -> Vec2 {
        Vec2::new(self.x - o.x, self.y - o.y)
    }
}

impl Mul<f32> for Vec2 {
    type Output = Vec2;
    fn mul(self, s: f32) -> Vec2 {
        Vec2::new(self.x * s, self.y * s)
    }
}

/// Unsigned angle between two vectors in degrees, in `[0, 180]`.
/// Returns `None` for degenerate (zero-length) vectors.
pub fn angle_between(u: Vec2, v: Vec2) -> Option<f32> {
    let lu = u.len();
    let lv = v.len();
    if lu < 1e-6 || lv < 1e-6 {
        return None;
    }
    let c = (u.dot(v) / (lu * lv)).clamp(-1.0, 1.0);
    Some(c.acos().to_degrees())
}

/// Interior angle at `b` formed by the segments `b->a` and `b->c`, in degrees.
pub fn angle_at(a: Vec2, b: Vec2, c: Vec2) -> Option<f32> {
    angle_between(a - b, c - b)
}

/// Angle between `v` and straight up, in degrees (`0` = vertical, `90` = horizontal).
pub fn angle_from_vertical(v: Vec2) -> Option<f32> {
    angle_between(v, Vec2::new(0.0, -1.0))
}

/// Perpendicular offset of `p` from the infinite line through `a` and `b`,
/// divided by `|b - a|`. Positive means `p` lies *below* the line on screen
/// (larger y), negative means above.
pub fn offset_below_line(p: Vec2, a: Vec2, b: Vec2) -> Option<f32> {
    let d = b - a;
    let l = d.len();
    if l < 1e-6 {
        return None;
    }
    // Normal pointing "down" on screen.
    let mut n = Vec2::new(-d.y, d.x) * (1.0 / l);
    if n.y < 0.0 {
        n = n * -1.0;
    }
    Some((p - a).dot(n) / l)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn close(a: f32, b: f32) -> bool {
        (a - b).abs() < 1e-3
    }

    #[test]
    fn right_angle() {
        let a = Vec2::new(0.0, -1.0);
        let b = Vec2::new(0.0, 0.0);
        let c = Vec2::new(1.0, 0.0);
        assert!(close(angle_at(a, b, c).unwrap(), 90.0));
    }

    #[test]
    fn straight_line_is_180() {
        let a = Vec2::new(-1.0, 0.0);
        let b = Vec2::new(0.0, 0.0);
        let c = Vec2::new(2.0, 0.0);
        assert!(close(angle_at(a, b, c).unwrap(), 180.0));
    }

    #[test]
    fn degenerate_is_none() {
        let p = Vec2::new(1.0, 1.0);
        assert!(angle_at(p, p, Vec2::new(2.0, 2.0)).is_none());
    }

    #[test]
    fn vertical_reference() {
        assert!(close(
            angle_from_vertical(Vec2::new(0.0, -3.0)).unwrap(),
            0.0
        ));
        assert!(close(
            angle_from_vertical(Vec2::new(2.0, 0.0)).unwrap(),
            90.0
        ));
        assert!(close(
            angle_from_vertical(Vec2::from_up_angle(30.0)).unwrap(),
            30.0
        ));
    }

    #[test]
    fn offset_sign() {
        let a = Vec2::new(0.0, 0.0);
        let b = Vec2::new(10.0, 0.0);
        assert!(offset_below_line(Vec2::new(5.0, 2.0), a, b).unwrap() > 0.0);
        assert!(offset_below_line(Vec2::new(5.0, -2.0), a, b).unwrap() < 0.0);
        // Direction of the line must not matter.
        assert!(offset_below_line(Vec2::new(5.0, 2.0), b, a).unwrap() > 0.0);
    }
}
