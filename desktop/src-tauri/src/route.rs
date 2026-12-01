use serde::{Deserialize, Serialize};
use std::{
    fs,
    path::{Path, PathBuf},
};

pub const DEFAULT_ROUTE: &str = include_str!("../../../assets/Routes/default.txt");
pub const SOUTH_STADIUM_ROUTE: &str = include_str!("../../../assets/Routes/south_stadium.txt");
pub const MAX_ROUTE_BYTES: u64 = 2 * 1024 * 1024;

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Point {
    pub lon: f64,
    pub lat: f64,
}

#[derive(Clone, Debug)]
pub struct Route {
    pub name: String,
    pub path: Option<PathBuf>,
    pub points: Vec<Point>,
}

pub fn parse(text: &str) -> Result<Vec<Point>, String> {
    let mut points = Vec::new();
    for (index, line) in text.trim_start_matches('\u{feff}').lines().enumerate() {
        let line = line.trim();
        if line.is_empty() {
            continue;
        }
        let values: Vec<_> = line.split(',').collect();
        let invalid = || format!("路线第 {} 行无效，应为 longitude,latitude", index + 1);
        if values.len() != 2 {
            return Err(invalid());
        }
        let lon: f64 = values[0].trim().parse().map_err(|_| invalid())?;
        let lat: f64 = values[1].trim().parse().map_err(|_| invalid())?;
        if !lon.is_finite() || !lat.is_finite() || lon.abs() > 180.0 || lat.abs() > 90.0 {
            return Err(invalid());
        }
        let point = Point { lon, lat };
        if points.last() != Some(&point) {
            points.push(point);
        }
        if points.len() > 30_000 {
            return Err("路线不能超过 30,000 个点".into());
        }
    }
    if points.len() < 2 || distance(&points) < 1.0 {
        return Err("路线至少需要 2 个不同的点，长度不少于 1 m".into());
    }
    Ok(points)
}

pub fn read(path: &Path) -> Result<Vec<Point>, String> {
    if fs::metadata(path).map_err(|_| "无法读取路线文件")?.len() > MAX_ROUTE_BYTES {
        return Err("路线文件不能超过 2 MB".into());
    }
    parse(&fs::read_to_string(path).map_err(|_| "路线必须是 UTF-8 文本")?)
}

/// 返回可用路线，以及被跳过的文件说明。
///
/// 单个损坏的 txt 不能让整个列表消失 —— 那会让用户在启动时丢掉所有导入路线。
pub fn list(dir: &Path) -> Result<(Vec<Route>, Vec<String>), String> {
    let mut routes = vec![
        Route {
            name: "default".into(),
            path: None,
            points: parse(DEFAULT_ROUTE)?,
        },
        Route {
            name: "south_stadium".into(),
            path: None,
            points: parse(SOUTH_STADIUM_ROUTE)?,
        },
    ];
    let mut skipped = Vec::new();
    let path = dir.join("routes");
    if path.exists() {
        let mut files: Vec<_> = fs::read_dir(path)
            .map_err(|_| "无法读取路线目录")?
            .filter_map(Result::ok)
            .map(|e| e.path())
            .collect();
        files.sort();
        for path in files {
            if path
                .extension()
                .is_some_and(|e| e.eq_ignore_ascii_case("txt"))
            {
                let name = path.file_name().unwrap_or_default().to_string_lossy();
                match read(&path) {
                    Ok(points) => routes.push(Route {
                        name: path
                            .file_stem()
                            .unwrap_or_default()
                            .to_string_lossy()
                            .into(),
                        path: Some(path),
                        points,
                    }),
                    Err(error) => skipped.push(format!("{name}：{error}")),
                }
            }
        }
    }
    Ok((routes, skipped))
}

fn sanitize_route_stem(raw_name: &str) -> Result<String, String> {
    let trimmed = raw_name.trim();
    if trimmed.is_empty() {
        return Err("请填写路线名称".into());
    }
    let cleaned: String = trimmed
        .chars()
        .map(|ch| match ch {
            '/' | '\\' | '\0' | ':' | '*' | '?' | '"' | '<' | '>' | '|' => '_',
            c if c.is_control() => '_',
            c => c,
        })
        .collect();
    let stem = cleaned.trim().trim_matches('.');
    if stem.is_empty() || stem == "." || stem == ".." || stem.contains("..") {
        return Err("路线名称无效".into());
    }
    Ok(stem.to_owned())
}

fn write_unique_route(dir: &Path, stem: &str, points: &[Point]) -> Result<String, String> {
    if points.len() < 2
        || points.len() > 30_000
        || points.iter().any(|p| {
            !p.lon.is_finite() || !p.lat.is_finite() || p.lon.abs() > 180.0 || p.lat.abs() > 90.0
        })
        || distance(points) < 1.0
    {
        return Err("路线至少需要 2 个不同的有效坐标点，长度不少于 1 m".into());
    }
    let routes_dir = dir.join("routes");
    fs::create_dir_all(&routes_dir).map_err(|_| "无法创建路线目录")?;
    let mut name = stem.to_owned();
    let mut index = 1;
    while name == "default"
        || name == "south_stadium"
        || routes_dir.join(format!("{name}.txt")).exists()
    {
        name = format!("{stem}_{index}");
        index += 1;
    }
    let text = points
        .iter()
        .map(|p| format!("{:.14},{:.14}\n", p.lon, p.lat))
        .collect::<String>();
    fs::write(routes_dir.join(format!("{name}.txt")), text).map_err(|_| "无法保存路线")?;
    Ok(name)
}

pub fn import(dir: &Path, source: &Path) -> Result<String, String> {
    let points = read(source)?;
    let stem = source
        .file_stem()
        .and_then(|v| v.to_str())
        .ok_or("文件名无效")?;
    write_unique_route(dir, stem, &points)
}

pub fn save_named(dir: &Path, raw_name: &str, points: &[Point]) -> Result<String, String> {
    let stem = sanitize_route_stem(raw_name)?;
    write_unique_route(dir, &stem, points)
}

pub fn delete(dir: &Path, route: &Route) -> Result<(), String> {
    let path = route.path.as_ref().ok_or("内置路线不能删除")?;
    let parent = dir
        .join("routes")
        .canonicalize()
        .map_err(|_| "路线目录不存在")?;
    if path.canonicalize().map_err(|_| "路线不存在")?.parent() != Some(parent.as_path()) {
        return Err("只能删除已导入的路线".into());
    }
    fs::remove_file(path).map_err(|_| "无法删除路线".into())
}

pub fn haversine(a: Point, b: Point) -> f64 {
    let dlat = (b.lat - a.lat).to_radians();
    let dlon = (b.lon - a.lon).to_radians();
    let h = (dlat / 2.0).sin().powi(2)
        + a.lat.to_radians().cos() * b.lat.to_radians().cos() * (dlon / 2.0).sin().powi(2);
    6_371_000.0 * 2.0 * h.sqrt().min(1.0).asin()
}

pub fn distance(points: &[Point]) -> f64 {
    points.windows(2).map(|p| haversine(p[0], p[1])).sum()
}
pub fn jumps(points: &[Point]) -> usize {
    points
        .windows(2)
        .filter(|p| haversine(p[0], p[1]) > 150.0)
        .count()
}

pub fn corrected(points: &[Point]) -> Vec<Point> {
    points
        .iter()
        .map(|p| {
            let x = p.lon - 0.0065;
            let y = p.lat - 0.006;
            let xpi = std::f64::consts::PI * 3000.0 / 180.0;
            let z = x.hypot(y) - 0.00002 * (y * xpi).sin();
            let theta = y.atan2(x) - 0.000003 * (x * xpi).cos();
            Point {
                lon: z * theta.cos(),
                lat: z * theta.sin(),
            }
        })
        .collect()
}

#[cfg(test)]
pub fn resample(points: &[Point], target_m: f64, step_m: f64) -> Result<Vec<Point>, String> {
    let route_distance = distance(points);
    if points.len() < 2
        || points.iter().any(|p| {
            !p.lon.is_finite() || !p.lat.is_finite() || p.lon.abs() > 180.0 || p.lat.abs() > 90.0
        })
        || !route_distance.is_finite()
        || route_distance < 1.0
        || !target_m.is_finite()
        || target_m <= 0.0
        || target_m > 6_000.0
        || !step_m.is_finite()
        || step_m < 1.0
    {
        return Err("路线或采样参数无效".into());
    }
    let mut cycle = points.to_vec();
    if haversine(points[0], *points.last().unwrap()) > 15.0 {
        cycle.extend(points.iter().rev().skip(1).copied());
    } else if points[0] != *points.last().unwrap() {
        cycle.push(points[0]);
    }
    let lengths: Vec<_> = cycle.windows(2).map(|p| haversine(p[0], p[1])).collect();
    let mut result = vec![cycle[0]];
    let mut traveled = 0.0;
    let mut next_sample = step_m;
    let mut index = 0;
    while traveled < target_m {
        if result.len() > 30_000 {
            return Err("路线过密，生成轨迹超过 30,000 个点，请简化路线".into());
        }
        let length = lengths[index];
        if length > 1e-8 {
            let a = cycle[index];
            let b = cycle[index + 1];
            let end = (traveled + length).min(target_m);
            let interpolate = |position: f64| {
                let fraction = (position - traveled) / length;
                Point {
                    lon: a.lon + (b.lon - a.lon) * fraction,
                    lat: a.lat + (b.lat - a.lat) * fraction,
                }
            };
            while next_sample < end {
                if next_sample > traveled + 1e-8 {
                    result.push(interpolate(next_sample));
                }
                next_sample += step_m;
            }
            // 保留拐点，避免采样跨越弯道后将实际距离缩短。
            result.push(interpolate(end));
            traveled = end;
        }
        index = (index + 1) % lengths.len();
    }
    Ok(result)
}

/// 本地离线几何智能拟合：自动识别操场椭圆跑道（两直道 + 两半圆）或校园道路转弯，
/// 分别进行标准跑道解析拟合或自适应圆角化，并按 `spacing_m` 均匀补点。
/// 输入与输出均保持原坐标系（BD09），100% 离线且无网络依赖。
pub fn smart_fit(points: &[Point], spacing_m: f64) -> (Vec<Point>, &'static str) {
    if points.len() < 2 {
        return (points.to_vec(), "raw");
    }
    let spacing = spacing_m.clamp(2.0, 20.0);
    let origin = points[0];
    let sy = 6_371_000.0 * std::f64::consts::PI / 180.0;
    let sx = sy * origin.lat.to_radians().cos().max(1e-6);
    let xy: Vec<(f64, f64)> = points
        .iter()
        .map(|p| ((p.lon - origin.lon) * sx, (p.lat - origin.lat) * sy))
        .collect();
    let to_point = |(x, y): (f64, f64)| Point {
        lon: origin.lon + x / sx,
        lat: origin.lat + y / sy,
    };

    if let Some(stadium) = try_fit_stadium_xy(&xy, spacing) {
        return (stadium.into_iter().map(to_point).collect(), "stadium");
    }
    let road = fit_road_corners_xy(&xy, spacing);
    (road.into_iter().map(to_point).collect(), "road")
}

fn dist_xy(a: (f64, f64), b: (f64, f64)) -> f64 {
    (b.0 - a.0).hypot(b.1 - a.1)
}

fn resample_xy(pts: &[(f64, f64)], spacing: f64) -> Vec<(f64, f64)> {
    if pts.len() < 2 {
        return pts.to_vec();
    }
    let mut out = vec![pts[0]];
    let mut acc = 0.0;
    for pair in pts.windows(2) {
        let mut cur_a = pair[0];
        let b = pair[1];
        let d = dist_xy(cur_a, b);
        if d < 1e-6 {
            continue;
        }
        let mut rem = d;
        while acc + rem >= spacing {
            let need = spacing - acc;
            let f = need / rem;
            let next = (cur_a.0 + (b.0 - cur_a.0) * f, cur_a.1 + (b.1 - cur_a.1) * f);
            out.push(next);
            cur_a = next;
            rem -= need;
            acc = 0.0;
        }
        acc += rem;
    }
    if let Some(&tail) = pts.last() {
        if dist_xy(tail, *out.last().unwrap()) > 0.5 {
            out.push(tail);
        }
    }
    out
}

fn try_fit_stadium_xy(xy: &[(f64, f64)], spacing: f64) -> Option<Vec<(f64, f64)>> {
    if xy.len() < 6 {
        return None;
    }
    let mut raw = xy.to_vec();
    let close_dist = dist_xy(raw[0], *raw.last().unwrap());
    if close_dist > 35.0 {
        return None;
    }
    if close_dist < 2.0 && raw.len() > 3 {
        raw.pop();
    }
    let n = raw.len();
    let (mut perim, mut area2) = (0.0, 0.0);
    for i in 0..n {
        let a = raw[i];
        let b = raw[(i + 1) % n];
        perim += dist_xy(a, b);
        area2 += a.0 * b.1 - b.0 * a.1;
    }
    if !(240.0..=620.0).contains(&perim) {
        return None;
    }
    let ccw = area2 >= 0.0;
    let mut loop_pts = raw.clone();
    loop_pts.push(raw[0]);
    let mut uniform = resample_xy(&loop_pts, 4.0);
    if uniform.len() > 2 {
        uniform.pop();
    }
    let u_len = uniform.len() as f64;
    let mx = uniform.iter().map(|p| p.0).sum::<f64>() / u_len;
    let my = uniform.iter().map(|p| p.1).sum::<f64>() / u_len;
    let (mut cxx, mut cxy, mut cyy) = (0.0, 0.0, 0.0);
    for &(x, y) in &uniform {
        let (dx, dy) = (x - mx, y - my);
        cxx += dx * dx;
        cxy += dx * dy;
        cyy += dy * dy;
    }
    let theta = 0.5 * (2.0 * cxy).atan2(cxx - cyy);
    let (ux, uy) = (theta.cos(), theta.sin());
    let (vx, vy) = (-uy, ux);
    let (mut u_min, mut u_max, mut v_min, mut v_max) = (
        f64::INFINITY,
        f64::NEG_INFINITY,
        f64::INFINITY,
        f64::NEG_INFINITY,
    );
    let uv: Vec<(f64, f64)> = raw
        .iter()
        .map(|&(x, y)| {
            let (dx, dy) = (x - mx, y - my);
            let (pu, pv) = (dx * ux + dy * uy, dx * vx + dy * vy);
            u_min = u_min.min(pu);
            u_max = u_max.max(pu);
            v_min = v_min.min(pv);
            v_max = v_max.max(pv);
            (pu, pv)
        })
        .collect();
    let u_center = (u_min + u_max) * 0.5;
    let v_center = (v_min + v_max) * 0.5;
    let mut r = (v_max - v_min) * 0.5;
    let h = ((u_max - u_min) - (v_max - v_min)).max(0.0) * 0.5;
    if !(22.0..=62.0).contains(&r) || !(12.0..=85.0).contains(&h) {
        return None;
    }
    let signed_dist = |(pu, pv): (f64, f64), radius: f64| -> f64 {
        let (lu, lv) = (pu - u_center, pv - v_center);
        if lu.abs() <= h {
            lv.abs() - radius
        } else {
            (lu.abs() - h).hypot(lv) - radius
        }
    };
    let mean_err = uv.iter().map(|&p| signed_dist(p, r)).sum::<f64>() / uv.len() as f64;
    r = (r + mean_err).max(15.0);
    let rmse =
        (uv.iter().map(|&p| signed_dist(p, r).powi(2)).sum::<f64>() / uv.len() as f64).sqrt();
    let stadium_perim = 4.0 * h + 2.0 * std::f64::consts::PI * r;
    if rmse > 11.5 || ((stadium_perim - perim).abs() / stadium_perim) > 0.22 {
        return None;
    }
    let cx = mx + u_center * ux + v_center * vx;
    let cy = my + u_center * uy + v_center * vy;
    let local_to_world = |lu: f64, lv: f64| (cx + lu * ux + lv * vx, cy + lu * uy + lv * vy);
    let pi = std::f64::consts::PI;
    let arc_len = pi * r;
    let (seg1, seg2, seg3, total) = (2.0 * h, 2.0 * h + arc_len, 4.0 * h + arc_len, stadium_perim);
    let stadium_at = |s: f64| {
        let w = s.rem_euclid(total);
        if w < seg1 {
            local_to_world(-h + w, -r)
        } else if w < seg2 {
            let a = -pi * 0.5 + (w - seg1) / r;
            local_to_world(h + r * a.cos(), r * a.sin())
        } else if w < seg3 {
            local_to_world(h - (w - seg2), r)
        } else {
            let a = pi * 0.5 + (w - seg3) / r;
            local_to_world(-h + r * a.cos(), r * a.sin())
        }
    };
    let count = ((total / spacing).round() as usize).max(24);
    let (mut best_s, mut best_d) = (0.0, f64::INFINITY);
    for m in 0..(count * 2) {
        let s_cand = total * m as f64 / (count * 2) as f64;
        let d = dist_xy(stadium_at(s_cand), raw[0]);
        if d < best_d {
            best_d = d;
            best_s = s_cand;
        }
    }
    let mut fitted = Vec::with_capacity(count + 1);
    for j in 0..=count {
        let delta = total * j as f64 / count as f64;
        let s = if ccw { best_s + delta } else { best_s - delta };
        fitted.push(stadium_at(s));
    }
    Some(fitted)
}

fn fit_road_corners_xy(xy: &[(f64, f64)], spacing: f64) -> Vec<(f64, f64)> {
    let closed = xy.len() >= 3 && dist_xy(xy[0], *xy.last().unwrap()) <= 25.0;
    let mut raw = xy.to_vec();
    if closed && dist_xy(raw[0], *raw.last().unwrap()) < 1.0 {
        raw.pop();
    }
    let n = raw.len();
    let pi = std::f64::consts::PI;
    let mut dense = Vec::new();
    for i in 0..n {
        if !closed && (i == 0 || i == n - 1) {
            dense.push(raw[i]);
            continue;
        }
        let a = raw[(i + n - 1) % n];
        let b = raw[i];
        let c = raw[(i + 1) % n];
        let (ab, bc) = (dist_xy(a, b), dist_xy(b, c));
        if ab < 0.5 || bc < 0.5 {
            dense.push(b);
            continue;
        }
        let dot =
            (((b.0 - a.0) * (c.0 - b.0) + (b.1 - a.1) * (c.1 - b.1)) / (ab * bc)).clamp(-1.0, 1.0);
        let turn_angle = dot.acos();
        if turn_angle > (10.0 * pi / 180.0) && turn_angle < (155.0 * pi / 180.0) {
            let target_r: f64 = if turn_angle <= (45.0 * pi / 180.0) {
                12.0
            } else {
                8.0
            };
            let trim = target_r.min(ab * 0.45).min(bc * 0.45);
            let pre = (
                b.0 + (a.0 - b.0) * (trim / ab),
                b.1 + (a.1 - b.1) * (trim / ab),
            );
            let post = (
                b.0 + (c.0 - b.0) * (trim / bc),
                b.1 + (c.1 - b.1) * (trim / bc),
            );
            for k in 0..=10 {
                let f = k as f64 / 10.0;
                let u = 1.0 - f;
                dense.push((
                    u * u * pre.0 + 2.0 * u * f * b.0 + f * f * post.0,
                    u * u * pre.1 + 2.0 * u * f * b.1 + f * f * post.1,
                ));
            }
        } else {
            dense.push(b);
        }
    }
    if closed && !dense.is_empty() {
        dense.push(dense[0]);
    }
    resample_xy(&dense, spacing)
}

const PREVIEW_TEMPLATE: &str = include_str!("route_preview.html");

pub fn preview_html(points: &[Point], title: &str) -> String {
    let title = match title {
        "default" => "思源湖",
        "south_stadium" => "南区体育场",
        other => other,
    };
    // BD09 原始路线与 GCJ02 payload 在调用端统一为 GCJ02；OpenStreetMap 页面
    // 显示前再转 WGS84。
    let points = serde_json::to_string(points).unwrap_or_else(|_| "[]".into());
    let title = title
        .replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;");
    // 标题最后替换，避免标题里的占位符文本被再次展开。
    PREVIEW_TEMPLATE
        .replace("__POINTS__", &points)
        .replace("__TITLE__", &title)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn validates_route_files() {
        assert!(parse(DEFAULT_ROUTE).unwrap().len() > 20);
        assert!(parse(SOUTH_STADIUM_ROUTE).unwrap().len() > 20);
        for input in [
            "",
            "1,2",
            "NaN,2\n3,4",
            "181,31\n121,31",
            "1,2,3\n4,5",
            "1,2\n1,2",
        ] {
            assert!(parse(input).is_err());
        }
        assert_eq!(parse("\u{feff}121,31\n\n121.001,31").unwrap().len(), 2);
    }
    #[test]
    fn resampling_goes_back_without_teleporting() {
        let points = parse("121,31\n121.002,31").unwrap();
        let sampled = resample(&points, 1_000.0, 3.0).unwrap();
        assert!(sampled.windows(2).all(|p| haversine(p[0], p[1]) < 3.01));
        assert!((distance(&sampled) - 1_000.0).abs() < 0.1);
        assert!(resample(&points, 1_000.0, 0.0).is_err());
        assert!(resample(
            &[
                Point {
                    lon: f64::NAN,
                    lat: 31.0
                },
                points[0]
            ],
            1_000.0,
            3.0
        )
        .is_err());
    }
    #[test]
    fn resampling_stops_at_the_configured_distance() {
        let points = parse("121,31\n121.002,31").unwrap();
        let sampled = resample(&points, 5_000.0, 3.0).unwrap();
        assert!((distance(&sampled) - 5_000.0).abs() < 0.1);
        assert!(resample(&points, 6_100.0, 3.0).is_err());
    }
    #[test]
    fn preview_uses_domestic_cdn_and_amap_with_osm_fallback() {
        let points = parse("121,31\n121.1,31").unwrap();
        assert_eq!(jumps(&points), 1);
        let html = preview_html(&points, "<script>");
        assert!(html.contains("&lt;script&gt;"));
        // 预览页不再加载百度或显示引擎切换，默认高德 GCJ-02 并在失败时降级 OSM。
        assert!(!html.contains("api.map.baidu.com"));
        assert!(!html.contains("BMap"));
        assert!(!html.contains("id=\"provider\""));
        assert!(!html.contains("地图引擎"));
        assert!(!html.contains("map-status"));
        assert!(html.contains("L.map('map')"));
        assert!(html.contains("gcj02ToWgs84"));
        assert!(html.contains(">150"));
        assert!(html.contains("https://registry.npmmirror.com/leaflet/1.9.4"));
        assert!(html.contains("https://cdn.bootcdn.net/ajax/libs/leaflet/1.9.4"));
        assert!(html.contains("https://unpkg.com/leaflet@1.9.4"));
        assert!(html.contains("webrd0{s}.is.autonavi.com"));
        assert!(html.contains("https://tile.openstreetmap.org/{z}/{x}/{y}.png"));
        assert!(html.contains("strict-origin-when-cross-origin"));
        assert!(!html.contains("https://{s}.tile.openstreetmap.org"));
        assert!(html.contains("https://www.openstreetmap.org/copyright"));
    }

    #[test]
    fn planner_uses_domestic_cdn_and_amap_with_osm_fallback() {
        let html = include_str!("../../../route_planner.html");
        assert!(!html.contains("api.map.baidu.com"));
        assert!(!html.contains("BMap"));
        assert!(!html.contains("value=\"baidu\""));
        assert!(!html.contains("overpass-api.de"));
        assert!(html.contains("registry.npmmirror.com/leaflet/1.9.4"));
        assert!(html.contains("cdn.bootcdn.net/ajax/libs/leaflet/1.9.4"));
        assert!(html.contains("unpkg.com/leaflet@1.9.4"));
        assert!(html.contains("webrd0{s}.is.autonavi.com"));
        assert!(html.contains("https://tile.openstreetmap.org/{z}/{x}/{y}.png"));
        assert!(html.contains("bd09ToGcj02"));
        assert!(html.contains("gcj02ToBd09"));
        assert!(html.contains("wgs84ToBd09"));
        assert!(html.contains("bd09ToWgs84"));
    }

    #[test]
    fn save_named_sanitizes_names_and_handles_collisions() {
        let dir = tempfile::tempdir().unwrap();
        let points = parse(DEFAULT_ROUTE).unwrap();
        assert!(save_named(dir.path(), "   ", &points).is_err());
        assert!(save_named(dir.path(), "..", &points).is_err());
        assert_eq!(
            save_named(dir.path(), "东操场/夜跑", &points).unwrap(),
            "东操场_夜跑"
        );
        assert_eq!(
            save_named(dir.path(), "东操场/夜跑", &points).unwrap(),
            "东操场_夜跑_1"
        );
        assert_eq!(
            save_named(dir.path(), "default", &points).unwrap(),
            "default_1"
        );
        let (routes, skipped) = list(dir.path()).unwrap();
        assert!(skipped.is_empty());
        assert_eq!(routes.len(), 5);
    }

    #[test]
    fn smart_fit_detects_stadium_and_rounds_road_corners() {
        let stadium = parse(SOUTH_STADIUM_ROUTE).unwrap();
        let (fitted, mode) = smart_fit(&stadium, 6.0);
        assert_eq!(mode, "stadium");
        assert!(fitted.len() >= 24);
        let road = parse("121.430,31.020\n121.432,31.020\n121.432,31.022").unwrap();
        let (rounded, road_mode) = smart_fit(&road, 6.0);
        assert_eq!(road_mode, "road");
        assert!(rounded.len() > road.len());
    }

    #[test]
    fn imports_are_persistent_unique_and_only_copies_are_deleted() {
        let dir = tempfile::tempdir().unwrap();
        let source = dir.path().join("default.txt");
        fs::write(&source, DEFAULT_ROUTE).unwrap();
        assert_eq!(import(dir.path(), &source).unwrap(), "default_1");
        assert_eq!(import(dir.path(), &source).unwrap(), "default_2");
        let (routes, skipped) = list(dir.path()).unwrap();
        assert!(skipped.is_empty());
        assert_eq!(routes.len(), 4);
        assert!(delete(dir.path(), &routes[0]).is_err());
        assert!(delete(dir.path(), &routes[1]).is_err());
        let outside = Route {
            name: "outside".into(),
            path: Some(source.clone()),
            points: parse(DEFAULT_ROUTE).unwrap(),
        };
        assert!(delete(dir.path(), &outside).is_err());
        delete(dir.path(), &routes[2]).unwrap();
        assert_eq!(list(dir.path()).unwrap().0.len(), 3);
        assert!(source.exists());
    }

    #[test]
    fn one_broken_route_file_does_not_hide_the_others() {
        let dir = tempfile::tempdir().unwrap();
        let routes_dir = dir.path().join("routes");
        fs::create_dir_all(&routes_dir).unwrap();
        fs::write(routes_dir.join("good.txt"), DEFAULT_ROUTE).unwrap();
        fs::write(routes_dir.join("broken.txt"), "not a route").unwrap();
        let (routes, skipped) = list(dir.path()).unwrap();
        assert_eq!(
            routes.iter().map(|r| r.name.as_str()).collect::<Vec<_>>(),
            ["default", "south_stadium", "good"]
        );
        assert_eq!(skipped.len(), 1);
        assert!(skipped[0].starts_with("broken.txt："));
    }

    #[test]
    fn oversized_invalid_and_empty_imports_do_not_create_routes() {
        let dir = tempfile::tempdir().unwrap();
        let source = dir.path().join("invalid.txt");
        for text in ["", "NaN,31\n121,31", "1,2,3\n4,5"] {
            fs::write(&source, text).unwrap();
            assert!(import(dir.path(), &source).is_err());
        }
        let file = fs::File::create(&source).unwrap();
        file.set_len(MAX_ROUTE_BYTES + 1).unwrap();
        assert!(read(&source).is_err());
        assert!(!dir.path().join("routes").exists());
    }

    #[test]
    fn closed_route_can_repeat_and_bd09_inverse_round_trips() {
        let points = parse("121,31\n121.001,31\n121.001,31.001\n121,31").unwrap();
        let sample = resample(&points, 2_000.0, 3.0).unwrap();
        assert!(sample.windows(2).all(|p| haversine(p[0], p[1]) < 3.01));
        let corrected = corrected(&points);
        let p = corrected[0];
        let xpi = std::f64::consts::PI * 3000.0 / 180.0;
        let z = p.lon.hypot(p.lat) + 0.00002 * (p.lat * xpi).sin();
        let theta = p.lat.atan2(p.lon) + 0.000003 * (p.lon * xpi).cos();
        assert!((z * theta.cos() + 0.0065 - points[0].lon).abs() < 2e-6);
        assert!((z * theta.sin() + 0.006 - points[0].lat).abs() < 2e-6);
    }
}
