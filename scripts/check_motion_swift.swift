import CryptoKit
// Compile with the real iOS DataGenerator, GpsUtil, TaskModels and AppConfig sources.
import Foundation

@main
struct MotionCheck {
  static func main() throws {
    let path = CommandLine.arguments.dropFirst().first ?? "tests/fixtures/motion-v2.json"
    let fixture =
      try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path)))
      as! [String: Any]
    let coords = (fixture["route"] as! [[Double]]).map { Coord(lon: $0[0], lat: $0[1]) }
    for item in fixture["expected"] as! [[String: Any]] {
      let seed = (item["seed"] as! NSNumber).int64Value
      let result = try DataGenerator.generate(
        coordinates: coords, userId: "offline-test",
        targetDistanceM: fixture["target_m"] as! Double,
        startTimeMs: (fixture["start_ms"] as! NSNumber).int64Value,
        seed: seed, log: { _, _ in })
      let tracks = result.payload[0]["tracks"] as! [[String: Any]]
      var points: [[String: Any]] = []
      var valid = 0.0
      for track in tracks {
        let ps = track["points"] as! [[String: Any]]
        if let last = points.last {
          precondition(NSDictionary(dictionary: last).isEqual(to: ps[0]))
        }
        if track["status"] as! String == "normal" { valid += (track["distance"] as! Double) - 0.01 }
        for p in ps {
          if points.last?["locatetime"] as? Int64 != p["locatetime"] as? Int64 { points.append(p) }
        }
      }
      let text = points.map { p -> String in
        let ll = p["latLng"] as! [String: Double]
        return String(
          format: "%.7f,%.7f,%lld,%d\n", locale: Locale(identifier: "en_US_POSIX"),
          ll["longitude"]!, ll["latitude"]!, p["locatetime"] as! Int64, p["step"] as! Int)
      }.joined()
      let hash = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
      precondition(
        hash == item["fingerprint_sha256"] as! String,
        "point stream differs for seed \(seed): \(hash)")
      precondition(result.pointCount == item["point_count"] as! Int)
      precondition(result.segmentCount == item["track_count"] as! Int)
      precondition(result.payload[0]["spavg"] as! Int == item["spavg"] as! Int)
      precondition(abs(result.distanceM - (item["distance_m"] as! Double)) < 1e-5)
      precondition(valid >= fixture["target_m"] as! Double)
      print("Swift seed \(seed): complete point stream and aggregates match")
    }
  }
}
