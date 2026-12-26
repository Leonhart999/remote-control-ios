//! PNG admission, normalized draw geometry and cache lifetime. Native image
//! codecs and filtered drawing stay native: no second PNG codec on the hot path.
use std::collections::VecDeque;

const MAX_SIDE: usize = 1024; // 4 MiB of RGBA; hosts normally send 64–128 px.
const MAX_STRIP_PIXELS: usize = 512 * 512;
const MAX_ICONS: usize = 128;

/// Cheap preflight before allocating a native bitmap. The native PNG decoder
/// still validates the payload, including its chunks and CRCs.
pub fn decode_size(png: &[u8]) -> Option<(usize, usize)> {
    let header = png.get(..33)?;
    if &header[..16] != b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR" {
        return None;
    }
    let read = |i| u32::from_be_bytes(header[i..i + 4].try_into().unwrap()) as usize;
    let (w, h) = (read(16), read(20));
    ((1..=MAX_SIDE).contains(&w) && (1..=MAX_SIDE).contains(&h)).then_some((w, h))
}

#[derive(Copy, Clone, Debug, PartialEq, Eq, serde::Serialize)]
pub struct Crop {
    pub x: usize,
    pub y: usize,
    pub w: usize,
    pub h: usize,
}

impl Crop {
    fn indices(self, stride: usize) -> impl Iterator<Item = usize> {
        (self.y..self.y + self.h)
            .flat_map(move |y| (self.x..self.x + self.w).map(move |x| y * stride + x))
    }

    // Used only on rectangles with both dimensions >= 2.
    fn edge(self, stride: usize) -> impl Iterator<Item = usize> {
        let top = self.y * stride + self.x;
        let bottom = top + (self.h - 1) * stride;
        (0..self.w).flat_map(move |x| [top + x, bottom + x]).chain(
            (1..self.h - 1).flat_map(move |y| [top + y * stride, top + y * stride + self.w - 1]),
        )
    }
}

fn bounds(mut indices: impl Iterator<Item = usize>, w: usize) -> Option<(Crop, usize)> {
    let first = indices.next()?;
    let (mut x, mut y) = (first % w, first / w);
    let (mut right, mut bottom, mut count) = (x, y, 1);
    for i in indices {
        x = x.min(i % w);
        y = y.min(i / w);
        right = right.max(i % w);
        bottom = bottom.max(i / w);
        count += 1;
    }
    Some((
        Crop {
            x,
            y,
            w: right - x + 1,
            h: bottom - y + 1,
        },
        count,
    ))
}

fn neutral(p: &[u8; 4]) -> u8 {
    p[0].max(p[1]).max(p[2]) - p[0].min(p[1]).min(p[2])
}

/// Remove a flat neutral matte only if the corners agree, at least 85% of
/// the rim agrees, and flood fill leaves a substantial, distinct foreground.
/// A matching gray island *inside* the foreground must survive.
fn strip_matte(p: &mut [[u8; 4]], stride: usize, r: Crop) -> Option<Crop> {
    let first = r.y * stride + r.x;
    let last = first + (r.h - 1) * stride;
    let corners = [p[first], p[first + r.w - 1], p[last], p[last + r.w - 1]];
    let mut bg = [0u16; 3];
    for c in corners {
        let luma = 299 * c[0] as u32 + 587 * c[1] as u32 + 114 * c[2] as u32;
        if c[3] < 220 || neutral(&c) > 20 || !(60_000..=225_000).contains(&luma) {
            return None;
        }
        for k in 0..3 {
            bg[k] += u16::from(c[k]);
        }
    }
    let matches = |c: &[u8; 4], tolerance: u16| {
        (0..3).all(|k| (4 * u16::from(c[k])).abs_diff(bg[k]) <= 4 * tolerance)
    };
    let edge_len = 2 * (r.w + r.h) - 4;
    if !corners.iter().all(|c| matches(c, 16))
        || r.edge(stride)
            .filter(|&i| p[i][3] >= 220 && matches(&p[i], 22))
            .count()
            * 100
            < edge_len * 85
    {
        return None;
    }
    let area = r.w * r.h;
    let mut visited = vec![false; area];
    let mut todo = Vec::new();
    let at = |i: usize| (r.y + i / r.w) * stride + r.x + i % r.w;
    let mut enqueue = |i: usize, todo: &mut Vec<usize>| {
        let c = &p[at(i)];
        if !visited[i] && (c[3] < 16 || matches(c, 24)) {
            visited[i] = true;
            todo.push(i);
        }
    };
    let local = Crop {
        x: 0,
        y: 0,
        w: r.w,
        h: r.h,
    };
    for i in local.edge(r.w) {
        enqueue(i, &mut todo);
    }
    while let Some(i) = todo.pop() {
        if i % r.w != 0 {
            enqueue(i - 1, &mut todo);
        }
        if i % r.w + 1 < r.w {
            enqueue(i + 1, &mut todo);
        }
        if i >= r.w {
            enqueue(i - r.w, &mut todo);
        }
        if i + r.w < area {
            enqueue(i + r.w, &mut todo);
        }
    }
    let (crop, n) = bounds(
        (0..area)
            .filter(|&i| !visited[i] && p[at(i)][3] >= 16)
            .map(at),
        stride,
    )?;
    if n < 16 || n * 100 >= area * 85 {
        return None;
    }
    for (i, yes) in visited.into_iter().enumerate() {
        if yes {
            p[at(i)] = [0; 4];
        }
    }
    Some(crop)
}

// Windows jumbo icons can instead have a gray outline around *transparent* space.
fn hollow(p: &[[u8; 4]], stride: usize, r: Crop) -> Option<Crop> {
    if r.w.min(r.h) < 16 {
        return None;
    }
    let edge = (r.w + r.h) * 2 - 4;
    if r.edge(stride)
        .filter(|&i| p[i][3] >= 16 && neutral(&p[i]) <= 24)
        .count()
        * 100
        < edge * 85
    {
        return None;
    }
    let d = 4.min(r.w.min(r.h) / 8);
    let inner = Crop {
        x: r.x + d,
        y: r.y + d,
        w: r.w - 2 * d,
        h: r.h - 2 * d,
    };
    if inner.edge(stride).filter(|&i| p[i][3] < 16).count() * 100
        < ((inner.w + inner.h) * 2 - 4) * 95
    {
        return None;
    }
    bounds(inner.indices(stride).filter(|&i| p[i][3] >= 16), stride)
        .filter(|(_, n)| *n >= 16)
        .map(|(c, _)| c)
}

#[derive(Copy, Clone, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Fit {
    Tight,
    Optical,
}

pub struct Layout {
    pub crop: Crop,
    /// Pixel rect [left, top, width, height] on a square, caller-sized canvas.
    pub dest: [f32; 4],
}

/// RGBA8888 work surface for the dock asset, not the untouched original app icon.
/// Tight is the Android/OHOS silhouette; optical fit retains the iOS shadow inset.
pub fn layout(p: &mut [[u8; 4]], w: usize, h: usize, canvas: u16, fit: Fit) -> Option<Layout> {
    if w == 0 || h == 0 || w > MAX_SIDE || h > MAX_SIDE || w * h != p.len() || canvas == 0 {
        return None;
    }
    let optical = matches!(fit, Fit::Optical);
    let alpha = if optical { 28 } else { 16 };
    let (mut crop, _) = bounds((0..p.len()).filter(|&i| p[i][3] >= alpha), w)?;
    let (fraction, bias) = if optical {
        let solid = crop.indices(w).filter(|&i| p[i][3] >= 96).count();
        (
            (0.96 - 0.13 * solid as f32 / (crop.w * crop.h) as f32).clamp(0.84, 0.94),
            1.0,
        )
    } else {
        if crop.w.min(crop.h) >= 4 && crop.w * crop.h <= MAX_STRIP_PIXELS {
            crop = strip_matte(p, w, crop)
                .or_else(|| hollow(p, w, crop))
                .unwrap_or(crop);
        }
        (1.0, 0.0)
    };
    let size = f32::from(canvas);
    let scale = size * fraction / crop.w.max(crop.h) as f32;
    let (dw, dh) = (crop.w as f32 * scale, crop.h as f32 * scale);
    Some(Layout {
        crop,
        dest: [(size - dw) / 2.0, (size - dh) / 2.0 - bias, dw, dh],
    })
}

/// One cache per session; value owns the original and dock asset together. Replacing
/// an app key refreshes its eviction order. Drop the whole cache on session retirement.
pub struct IconCache<T>(VecDeque<(String, T)>);

impl<T> Default for IconCache<T> {
    fn default() -> Self {
        Self(VecDeque::new())
    }
}

impl<T> IconCache<T> {
    pub fn get(&self, key: &str) -> Option<&T> {
        self.0.iter().find(|(k, _)| k == key).map(|(_, v)| v)
    }
    pub fn put(&mut self, key: String, value: T) {
        if let Some(i) = self.0.iter().position(|(k, _)| *k == key) {
            self.0.remove(i);
        } else if self.0.len() == MAX_ICONS {
            self.0.pop_front();
        }
        self.0.push_back((key, value));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn admission_checks_ihdr_before_native_allocation() {
        let mut h = [0; 33];
        h[..16].copy_from_slice(b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR");
        h[16..20].copy_from_slice(&128u32.to_be_bytes());
        h[20..24].copy_from_slice(&64u32.to_be_bytes());
        assert_eq!(decode_size(&h), Some((128, 64)));
        assert!(decode_size(&h[..24]).is_none());
        h[16] = 0xff;
        assert!(decode_size(&h).is_none());
        h[16] = 0;
        h[12] = 0;
        assert!(decode_size(&h).is_none());
    }
    #[test]
    fn tight_and_optical_layout_preserve_aspect_and_centering() {
        let mut p = [[0; 4]; 100];
        assert!(layout(&mut p, 10, 10, 128, Fit::Tight).is_none());
        for i in (Crop {
            x: 1,
            y: 3,
            w: 8,
            h: 4,
        })
        .indices(10)
        {
            p[i] = [255, 0, 0, 255];
        }
        let a = layout(&mut p, 10, 10, 192, Fit::Tight).unwrap();
        assert_eq!(
            a.crop,
            Crop {
                x: 1,
                y: 3,
                w: 8,
                h: 4
            }
        );
        assert_eq!(a.dest, [0., 48., 192., 96.]);
        let a = layout(&mut p, 10, 10, 128, Fit::Optical).unwrap();
        assert!((a.dest[2] - 107.52).abs() < 0.001);
        assert!((a.dest[1] + a.dest[3] * 0.5 - 63.0).abs() < 0.001);
    }
    #[test]
    fn neutral_matte_only_removes_connected_background() {
        let mut p = [[128, 128, 128, 255]; 100];
        let center = Crop {
            x: 2,
            y: 2,
            w: 6,
            h: 6,
        };
        for i in center.indices(10) {
            p[i] = [211, 0, 0, 255];
        }
        p[44] = [128, 128, 128, 255];
        assert_eq!(
            layout(&mut p, 10, 10, 128, Fit::Tight).unwrap().crop,
            center
        );
        assert_eq!(p[0], [0; 4]);
        assert_eq!(p[44][3], 255);
    }
    #[test]
    fn hollow_outline_is_not_used_as_foreground_and_flat_tile_is_not_erased() {
        let mut p = [[0; 4]; 400];
        for i in (Crop {
            x: 0,
            y: 0,
            w: 20,
            h: 20,
        })
        .edge(20)
        {
            p[i] = [128, 128, 128, 255];
        }
        let center = Crop {
            x: 7,
            y: 7,
            w: 6,
            h: 6,
        };
        for i in center.indices(20) {
            p[i] = [255, 0, 0, 255];
        }
        assert_eq!(
            layout(&mut p, 20, 20, 128, Fit::Tight).unwrap().crop,
            center
        );
        p.fill([128, 128, 128, 255]);
        assert_eq!(layout(&mut p, 20, 20, 128, Fit::Tight).unwrap().crop.w, 20);
        assert_eq!(p[0][3], 255);
    }
    #[test]
    fn replacement_refreshes_key_and_evicts_assets_together() {
        let mut cache = IconCache::default();
        for i in 0..128 {
            cache.put(i.to_string(), (i, i));
        }
        cache.put("0".into(), (140, 141));
        cache.put("new".into(), (150, 151));
        assert_eq!(cache.get("0"), Some(&(140, 141)));
        assert_eq!(cache.get("1"), None);
        assert_eq!(cache.0.len(), 128);
    }
}
