//! Offline only: no Session is created and no network request is made.
use serde_json::json;
use sjturunningman::{route, settings::RunConfig, task};
use std::{env, fs, path::PathBuf};
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = env::args().skip(1);
    let output = PathBuf::from(
        args.next()
            .ok_or("usage: simulate OUTPUT_DIR [COUNT=50] [ROUTE.txt]")?,
    );
    let count: usize = args.next().unwrap_or_else(|| "50".into()).parse()?;
    if !(1..=1000).contains(&count) {
        return Err("COUNT must be 1..1000".into());
    }
    let points = match args.next() {
        Some(path) => route::read(std::path::Path::new(&path))?,
        None => route::parse(route::DEFAULT_ROUTE)?,
    };
    fs::create_dir_all(&output)?;
    let config = RunConfig::parse("1", "1.2", "2026-10-15", "08:00:00")?;
    for seed in 0..count {
        let preview = task::generate_seeded(
            &points,
            &config,
            "offline-research",
            1_700_000_000_000,
            &json!({"rules":{"id":9,"spmin":180,"spmax":540}}),
            seed as i64,
        )?;
        let document = json!({"synthetic":true,"algorithm":"motion-v2","seed":seed,
            "distance_m":preview.distance_m,"duration_s":preview.duration_s,"record":preview.payload});
        // Do not overwrite prior experiment outputs.
        let path = output.join(format!("motion-{seed:03}.json"));
        let file = fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(path)?;
        serde_json::to_writer_pretty(file, &document)?;
    }
    println!(
        "Wrote {count} labeled synthetic records to {} (offline)",
        output.display()
    );
    Ok(())
}
