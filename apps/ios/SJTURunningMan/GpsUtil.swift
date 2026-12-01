//
//  GpsUtil.swift
//  SJTURunningMan
//
//  Created by Jie Tang on 2026/5/4.
//


import Foundation

struct GpsUtil {
    static let earthRadius: Double = 6371000.0
    private static let xPi = Double.pi * 3000.0 / 180.0
    private static let krasovskyA = 6378245.0
    private static let krasovskyEE = 0.00669342162296594323

    static func haversineDistance(lat1: Double, lon1: Double,
                                  lat2: Double, lon2: Double) -> Double {
        let dLat = (lat2 - lat1).degreesToRadians
        let dLon = (lon2 - lon1).degreesToRadians
        let a = sin(dLat / 2) * sin(dLat / 2) +
                cos(lat1.degreesToRadians) * cos(lat2.degreesToRadians) *
                sin(dLon / 2) * sin(dLon / 2)
        let c = 2 * atan2(sqrt(a), sqrt(1 - a))
        return earthRadius * c
    }

    private static func outOfChina(lon: Double, lat: Double) -> Bool {
        !(72.004...137.8347).contains(lon) || !(0.8293...55.8271).contains(lat)
    }

    private static func transformLat(x: Double, y: Double) -> Double {
        var r = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        r += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        r += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        r += (160.0 * sin(y / 12.0 * .pi) + 320.0 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return r
    }

    private static func transformLon(x: Double, y: Double) -> Double {
        var r = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        r += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        r += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        r += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return r
    }

    /// 将系统定位返回的 WGS84 坐标转为国内地图与交大打卡接口使用的 GCJ02 坐标。
    static func wgs84ToGcj02(lon: Double, lat: Double) -> Coord {
        if outOfChina(lon: lon, lat: lat) { return Coord(lon: lon, lat: lat) }
        var dLat = transformLat(x: lon - 105.0, y: lat - 35.0)
        var dLon = transformLon(x: lon - 105.0, y: lat - 35.0)
        let radLat = lat / 180.0 * .pi
        let magic = 1.0 - krasovskyEE * sin(radLat) * sin(radLat)
        let sqrtMagic = sqrt(magic)
        dLat = (dLat * 180.0) / ((krasovskyA * (1.0 - krasovskyEE)) / (magic * sqrtMagic) * .pi)
        dLon = (dLon * 180.0) / (krasovskyA / sqrtMagic * cos(radLat) * .pi)
        return Coord(lon: lon + dLon, lat: lat + dLat)
    }

    /// 将 GCJ02 坐标转为项目路线文件使用的 BD09 坐标（与 DataGenerator.correct 互逆）。
    static func gcj02ToBd09(lon: Double, lat: Double) -> Coord {
        let z = hypot(lon, lat) + 0.00002 * sin(lat * xPi)
        let theta = atan2(lat, lon) + 0.000003 * cos(lon * xPi)
        return Coord(lon: z * cos(theta) + 0.0065, lat: z * sin(theta) + 0.006)
    }

    static func readCoordinates() -> [Coord] {
        guard let url = Bundle.main.url(forResource: "route_coordinates", withExtension: nil) else {
            print("❌ route_coordinates not found in bundle")
            return []
        }
        return readCoordinates(from: url)
    }

    static func readCoordinates(from fileURL: URL) -> [Coord] {
        do {
            let text = try String(contentsOf: fileURL)
            return text.split(separator: "\n").compactMap { line -> Coord? in
                let parts = line.split(separator: ",")
                guard parts.count == 2,
                      let lon = Double(parts[0]),
                      let lat = Double(parts[1]) else { return nil }
                return Coord(lon: lon, lat: lat)
            }
        } catch {
            print("❌ Cannot read coordinates from \(fileURL): \(error)")
            return []
        }
    }
}

struct Coord: Equatable {
    let lon: Double
    let lat: Double
}

extension Double {
    var degreesToRadians: Double { self * .pi / 180 }
}