//
//  RouteManager.swift
//  SJTURunningMan
//
//  Created by Jie Tang on 2026/7/8.
//

import Foundation

@MainActor
class RouteManager {
    static let shared = RouteManager()

    private let fileManager = FileManager.default
    private let metadataKey = "route_metadata"

    private var routesDir: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("routes")
    }

    // MARK: - Built-in Routes

    private static let southStadiumCoordinates: [Coord] = [
        Coord(lon: 121.43950725891223, lat: 31.02710174481721),
        Coord(lon: 121.43952223533535, lat: 31.02704949765823),
        Coord(lon: 121.43953721175846, lat: 31.02699725049924),
        Coord(lon: 121.43955218818158, lat: 31.02694500334026),
        Coord(lon: 121.43956716460470, lat: 31.02689275618127),
        Coord(lon: 121.43958214102781, lat: 31.02684050902229),
        Coord(lon: 121.43959711745093, lat: 31.02678826186331),
        Coord(lon: 121.43961209387405, lat: 31.02673601470432),
        Coord(lon: 121.43962707029715, lat: 31.02668376754534),
        Coord(lon: 121.43964204672027, lat: 31.02663152038636),
        Coord(lon: 121.43965702314338, lat: 31.02657927322737),
        Coord(lon: 121.43967199956650, lat: 31.02652702606839),
        Coord(lon: 121.43968697598962, lat: 31.02647477890940),
        Coord(lon: 121.43970195241273, lat: 31.02642253175042),
        Coord(lon: 121.43971838143742, lat: 31.02637062739400),
        Coord(lon: 121.43974265165926, lat: 31.02632106115009),
        Coord(lon: 121.43977505815431, lat: 31.02627503732861),
        Coord(lon: 121.43981491496670, lat: 31.02623353012656),
        Coord(lon: 121.43986137843797, lat: 31.02619741813664),
        Coord(lon: 121.43991346506492, lat: 31.02616746574976),
        Coord(lon: 121.43997007231771, lat: 31.02614430697514),
        Coord(lon: 121.44003000197738, lat: 31.02612843201996),
        Coord(lon: 121.44009198549878, lat: 31.02612017691314),
        Coord(lon: 121.44015471086219, lat: 31.02611971639244),
        Coord(lon: 121.44021685034517, lat: 31.02612706020581),
        Coord(lon: 121.44027708862670, lat: 31.02614205290505),
        Coord(lon: 121.44033415062900, lat: 31.02616437713617),
        Coord(lon: 121.44038682850727, lat: 31.02619356035693),
        Coord(lon: 121.44043400721655, lat: 31.02622898483929),
        Coord(lon: 121.44047468811404, lat: 31.02626990074491),
        Coord(lon: 121.44050801009766, lat: 31.02631544199725),
        Coord(lon: 121.44053326783316, lat: 31.02636464461395),
        Coord(lon: 121.44054992668416, lat: 31.02641646711169),
        Coord(lon: 121.44055763402883, lat: 31.02646981255153),
        Coord(lon: 121.44055622672403, lat: 31.02652355175804),
        Coord(lon: 121.44054573455850, lat: 31.02657654722087),
        Coord(lon: 121.44053075813538, lat: 31.02662879437985),
        Coord(lon: 121.44051578171226, lat: 31.02668104153884),
        Coord(lon: 121.44050080528915, lat: 31.02673328869782),
        Coord(lon: 121.44048582886604, lat: 31.02678553585681),
        Coord(lon: 121.44047085244293, lat: 31.02683778301579),
        Coord(lon: 121.44045587601981, lat: 31.02689003017477),
        Coord(lon: 121.44044089959669, lat: 31.02694227733376),
        Coord(lon: 121.44042592317358, lat: 31.02699452449274),
        Coord(lon: 121.44041094675046, lat: 31.02704677165173),
        Coord(lon: 121.44039597032734, lat: 31.02709901881071),
        Coord(lon: 121.44038099390423, lat: 31.02715126596969),
        Coord(lon: 121.44036601748111, lat: 31.02720351312868),
        Coord(lon: 121.44035104105799, lat: 31.02725576028766),
        Coord(lon: 121.44033461203331, lat: 31.02730766464408),
        Coord(lon: 121.44031034181148, lat: 31.02735723088799),
        Coord(lon: 121.44027793531642, lat: 31.02740325470947),
        Coord(lon: 121.44023807850402, lat: 31.02744476191151),
        Coord(lon: 121.44019161503276, lat: 31.02748087390145),
        Coord(lon: 121.44013952840582, lat: 31.02751082628832),
        Coord(lon: 121.44008292115302, lat: 31.02753398506295),
        Coord(lon: 121.44002299149335, lat: 31.02754986001812),
        Coord(lon: 121.43996100797196, lat: 31.02755811512494),
        Coord(lon: 121.43989828260854, lat: 31.02755857564565),
        Coord(lon: 121.43983614312556, lat: 31.02755123183227),
        Coord(lon: 121.43977590484403, lat: 31.02753623913303),
        Coord(lon: 121.43971884284173, lat: 31.02751391490192),
        Coord(lon: 121.43966616496346, lat: 31.02748473168115),
        Coord(lon: 121.43961898625417, lat: 31.02744930719879),
        Coord(lon: 121.43957830535669, lat: 31.02740839129316),
        Coord(lon: 121.43954498337308, lat: 31.02736285004083),
        Coord(lon: 121.43951972563757, lat: 31.02731364742413),
        Coord(lon: 121.43950306678659, lat: 31.02726182492639),
        Coord(lon: 121.43949535944189, lat: 31.02720847948655),
        Coord(lon: 121.43949676674670, lat: 31.02715474028004),
        Coord(lon: 121.43950725891223, lat: 31.02710174481721),
    ]

    func getDefaultRoute() -> RouteInfo {
        let coords = GpsUtil.readCoordinates()
        return RouteInfo(
            id: "default",
            name: "思源湖路线",
            filePath: "",
            isDefault: true,
            pointCount: coords.count,
            createdAt: Date(timeIntervalSince1970: 0)
        )
    }

    func getSouthStadiumRoute() -> RouteInfo {
        RouteInfo(
            id: "south_stadium",
            name: "南区体育场路线",
            filePath: "",
            isDefault: true,
            pointCount: Self.southStadiumCoordinates.count,
            createdAt: Date(timeIntervalSince1970: 0)
        )
    }

    // MARK: - Custom Routes Metadata

    func getCustomRoutes() -> [RouteInfo] {
        guard let data = UserDefaults.standard.data(forKey: metadataKey) else {
            return []
        }
        do {
            let routes = try JSONDecoder().decode([RouteInfo].self, from: data)
            return routes.filter { route in
                let url = routesDir.appendingPathComponent(route.filePath)
                return fileManager.fileExists(atPath: url.path)
            }
        } catch {
            print("❌ Failed to decode route metadata: \(error)")
            return []
        }
    }

    func getAllRoutes() -> [RouteInfo] {
        [getDefaultRoute(), getSouthStadiumRoute()] + getCustomRoutes()
    }

    // MARK: - Save / Delete

    func saveCustomRoute(name: String, coordinates: [Coord]) -> RouteInfo? {
        try? fileManager.createDirectory(at: routesDir, withIntermediateDirectories: true)

        let id = UUID().uuidString
        let fileName = "\(id).txt"
        let fileURL = routesDir.appendingPathComponent(fileName)

        let content = coordinates.map { "\($0.lon),\($0.lat)" }.joined(separator: "\n")
        do {
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
        } catch {
            print("❌ Failed to write route file: \(error)")
            return nil
        }

        let route = RouteInfo(
            id: id,
            name: name,
            filePath: fileName,
            isDefault: false,
            pointCount: coordinates.count,
            createdAt: Date()
        )

        var routes = getCustomRoutes()
        routes.append(route)
        saveMetadata(routes)

        return route
    }

    func deleteRoute(id: String) {
        var routes = getCustomRoutes()
        guard let route = routes.first(where: { $0.id == id }) else { return }

        let fileURL = routesDir.appendingPathComponent(route.filePath)
        try? fileManager.removeItem(at: fileURL)

        routes.removeAll { $0.id == id }
        saveMetadata(routes)
    }

    // MARK: - Read Coordinates

    func getRouteCoordinates(for route: RouteInfo) -> [Coord] {
        if route.id == "south_stadium" {
            return Self.southStadiumCoordinates
        }
        if route.isDefault {
            return GpsUtil.readCoordinates()
        } else {
            let fileURL = routesDir.appendingPathComponent(route.filePath)
            return GpsUtil.readCoordinates(from: fileURL)
        }
    }

    // MARK: - Private

    private func saveMetadata(_ routes: [RouteInfo]) {
        do {
            let data = try JSONEncoder().encode(routes)
            UserDefaults.standard.set(data, forKey: metadataKey)
        } catch {
            print("❌ Failed to encode route metadata: \(error)")
        }
    }
}
