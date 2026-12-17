import Foundation
import SwiftUI
import AppKit

enum CanvasViewMode: String, CaseIterable, Identifiable {
    case graph = "Graph"
    case globe = "Globe"

    var id: String { rawValue }

    var systemIcon: String {
        switch self {
        case .graph: return "point.3.connected.trianglepath.dotted"
        case .globe: return "globe.europe.africa.fill"
        }
    }
}

enum GlobeMapProvider: String, CaseIterable, Identifiable {
    case appleHybridGlobe = "Apple 3D Globe (Hybrid)"
    case appleStandardGlobe = "Apple 3D Globe (Standard)"
    case appleSatelliteGlobe = "Apple 3D Globe (Satellite)"
    case openStreetMap = "OpenStreetMap (OSM)"

    var id: String { rawValue }

    var shortName: String {
        switch self {
        case .appleHybridGlobe: return "3D Hybrid"
        case .appleStandardGlobe: return "3D Map"
        case .appleSatelliteGlobe: return "3D Satellite"
        case .openStreetMap: return "OpenStreetMap"
        }
    }

    var systemIcon: String {
        switch self {
        case .appleHybridGlobe: return "globe.americas.fill"
        case .appleStandardGlobe: return "map.fill"
        case .appleSatelliteGlobe: return "sparkles.tv.fill"
        case .openStreetMap: return "network"
        }
    }
}

enum NodeType: String, CaseIterable, Codable, Identifiable {
    case base = "Base Target"
    case group = "Group"
    case folder = "Folder"
    case account = "Account"
    case person = "Person"
    case place = "Place"
    case name = "Name / Alias"
    case event = "Event"
    case custom = "Point / Note"

    var id: String { rawValue }

    var isBase: Bool {
        self == .base
    }

    var isGroupContainer: Bool {
        self == .group || self == .folder
    }

    static var pointTypes: [NodeType] {
        [.account, .person, .place, .name, .event, .custom]
    }

    var systemIcon: String {
        switch self {
        case .base: return "scope"
        case .group: return "rectangle.3.group.fill"
        case .folder: return "folder.fill"
        case .account: return "at.circle.fill"
        case .person: return "person.fill"
        case .place: return "mappin.and.ellipse"
        case .name: return "tag.fill"
        case .event: return "calendar.badge.clock"
        case .custom: return "circle.grid.cross.fill"
        }
    }

    var color: Color {
        switch self {
        case .base: return Color(red: 0.96, green: 0.36, blue: 0.36)      // Crimson Red
        case .group: return Color(red: 0.25, green: 0.85, blue: 0.88)     // Cyan / Teal
        case .folder: return Color(red: 0.98, green: 0.78, blue: 0.22)    // Folder Gold / Amber
        case .account: return Color(red: 0.35, green: 0.65, blue: 0.98)   // Cyber Blue
        case .person: return Color(red: 0.68, green: 0.48, blue: 0.98)    // Violet
        case .place: return Color(red: 0.28, green: 0.82, blue: 0.58)     // Emerald
        case .name: return Color(red: 0.96, green: 0.62, blue: 0.25)      // Orange
        case .event: return Color(red: 0.95, green: 0.48, blue: 0.72)     // Pink
        case .custom: return Color(red: 0.58, green: 0.66, blue: 0.76)    // Slate
        }
    }

    var radius: CGFloat {
        switch self {
        case .base: return 30
        case .group, .folder: return 24
        default: return 18
        }
    }
}

struct MetadataEntry: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var key: String
    var value: String
}

struct NodePicture: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var imageData: Data

    var nsImage: NSImage? {
        NSImage(data: imageData)
    }
}

struct OSINTNode: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var label: String
    var subtitle: String = ""
    var type: NodeType
    var notes: String = ""
    var metadata: [MetadataEntry] = []
    var pictures: [NodePicture] = []
    var groupedNodes: [OSINTNode] = []
    var x: Double
    var y: Double
    var vx: Double = 0
    var vy: Double = 0
    var isPinned: Bool = false
    var latitude: Double? = nil
    var longitude: Double? = nil
    var locationName: String = ""

    init(
        id: UUID = UUID(),
        label: String,
        subtitle: String = "",
        type: NodeType,
        notes: String = "",
        metadata: [MetadataEntry] = [],
        pictures: [NodePicture] = [],
        groupedNodes: [OSINTNode] = [],
        x: Double,
        y: Double,
        vx: Double = 0,
        vy: Double = 0,
        isPinned: Bool = false,
        latitude: Double? = nil,
        longitude: Double? = nil,
        locationName: String = ""
    ) {
        self.id = id
        self.label = label
        self.subtitle = subtitle
        self.type = type
        self.notes = notes
        self.metadata = metadata
        self.pictures = pictures
        self.groupedNodes = groupedNodes
        self.x = x
        self.y = y
        self.vx = vx
        self.vy = vy
        self.isPinned = isPinned
        self.latitude = latitude
        self.longitude = longitude
        self.locationName = locationName
    }

    enum CodingKeys: String, CodingKey {
        case id, label, subtitle, type, notes, metadata, pictures, groupedNodes
        case x, y, vx, vy, isPinned, latitude, longitude, locationName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        label = try c.decode(String.self, forKey: .label)
        subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        type = try c.decode(NodeType.self, forKey: .type)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        metadata = try c.decodeIfPresent([MetadataEntry].self, forKey: .metadata) ?? []
        pictures = try c.decodeIfPresent([NodePicture].self, forKey: .pictures) ?? []
        groupedNodes = try c.decodeIfPresent([OSINTNode].self, forKey: .groupedNodes) ?? []
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? 0
        y = try c.decodeIfPresent(Double.self, forKey: .y) ?? 0
        vx = try c.decodeIfPresent(Double.self, forKey: .vx) ?? 0
        vy = try c.decodeIfPresent(Double.self, forKey: .vy) ?? 0
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude)
        locationName = try c.decodeIfPresent(String.self, forKey: .locationName) ?? ""
    }

    var position: CGPoint {
        get { CGPoint(x: x, y: y) }
        set {
            x = newValue.x
            y = newValue.y
        }
    }

    var hasExplicitCoordinates: Bool {
        if latitude != nil && longitude != nil { return true }
        return parsedMetadataCoordinate != nil
    }

    var parsedMetadataCoordinate: (lat: Double, lon: Double)? {
        for item in metadata {
            let k = item.key.lowercased()
            if k.contains("coord") || k.contains("lat") || k.contains("gps") || k.contains("loc") {
                if let parsed = Self.parseCoordinatePair(from: item.value) {
                    return parsed
                }
            }
        }
        return nil
    }

    static func parseCoordinatePair(from raw: String) -> (lat: Double, lon: Double)? {
        let parts = raw.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        guard parts.count >= 2 else { return nil }

        func parseComponent(_ str: String) -> Double? {
            let upper = str.uppercased()
            let isNegative = upper.contains("S") || upper.contains("W") || upper.hasPrefix("-")
            let cleaned = upper.filter { "0123456789.".contains($0) }
            guard let val = Double(cleaned) else { return nil }
            return isNegative ? -abs(val) : val
        }

        guard let lat = parseComponent(parts[0]),
              let lon = parseComponent(parts[1]),
              (-90.0...90.0).contains(lat),
              (-180.0...180.0).contains(lon) else {
            return nil
        }
        return (lat, lon)
    }
}

struct OSINTEdge: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var sourceId: UUID
    var targetId: UUID
    var label: String = ""
}

struct InvestigationGraph: Codable {
    var title: String
    var nodes: [OSINTNode]
    var edges: [OSINTEdge]

    static func sample() -> InvestigationGraph {
        let baseId = UUID()
        let acc1Id = UUID()
        let acc2Id = UUID()
        let name1Id = UUID()
        let place1Id = UUID()
        let group1Id = UUID()
        let folder1Id = UUID()

        let memberNode1 = OSINTNode(
            label: "M. Kovalenko",
            subtitle: "Frequent Collaborator",
            type: .person,
            notes: "Co-authored 3 repositories and interacted frequently on security mailing lists.",
            metadata: [MetadataEntry(key: "Role", value: "Co-maintainer")],
            x: 0, y: 0,
            latitude: 59.3293,
            longitude: 18.0686,
            locationName: "Stockholm, Sweden"
        )

        let memberNode2 = OSINTNode(
            label: "zc99@proton.me",
            subtitle: "PGP Contact Email",
            type: .account,
            notes: "Listed in Git commit metadata and keyserver entry.",
            metadata: [MetadataEntry(key: "Key ID", value: "0x8F92A1C4")],
            x: 0, y: 0,
            latitude: 46.2044,
            longitude: 6.1432,
            locationName: "Geneva, Switzerland"
        )

        let nodes: [OSINTNode] = [
            OSINTNode(
                id: baseId,
                label: "Target: \"ZeroCool\"",
                subtitle: "Primary Subject",
                type: .base,
                notes: "Main target of investigation. Linked across multiple developer forums and social handles.",
                metadata: [
                    MetadataEntry(key: "Status", value: "Active"),
                    MetadataEntry(key: "Confidence", value: "High")
                ],
                x: 0, y: 0,
                isPinned: true,
                latitude: 56.9496,
                longitude: 24.1052,
                locationName: "Riga, Latvia (Primary Ops)"
            ),
            OSINTNode(
                id: acc1Id,
                label: "github.com/zc-dev99",
                subtitle: "GitHub Account",
                type: .account,
                notes: "Public commit history reveals timezone UTC+2 and personal email in early commits.",
                metadata: [
                    MetadataEntry(key: "Platform", value: "GitHub"),
                    MetadataEntry(key: "Created", value: "2021-04-12")
                ],
                x: -180, y: -110,
                latitude: 59.4370,
                longitude: 24.7536,
                locationName: "Tallinn, Estonia (SSH Relay)"
            ),
            OSINTNode(
                id: acc2Id,
                label: "@zerocool_sec",
                subtitle: "X / Twitter",
                type: .account,
                notes: "Bio references same PGP fingerprint as GitHub profile.",
                metadata: [
                    MetadataEntry(key: "Platform", value: "X"),
                    MetadataEntry(key: "Followers", value: "1,420")
                ],
                x: 190, y: -95,
                latitude: 50.1109,
                longitude: 8.6821,
                locationName: "Frankfurt, Germany (Exit Node)"
            ),
            OSINTNode(
                id: name1Id,
                label: "Alex V. Mercer",
                subtitle: "Possible Legal Name",
                type: .name,
                notes: "Found in domain WHOIS archive from 2020 before privacy guard was enabled.",
                metadata: [
                    MetadataEntry(key: "Source", value: "Historical WHOIS")
                ],
                x: -170, y: 120,
                latitude: 54.6872,
                longitude: 25.2797,
                locationName: "Vilnius, Lithuania (WHOIS Record)"
            ),
            OSINTNode(
                id: place1Id,
                label: "Riga, Latvia",
                subtitle: "Location / Timezone",
                type: .place,
                notes: "Matched via photo EXIF landmarks and consistent UTC+2 activity window.",
                metadata: [
                    MetadataEntry(key: "Coordinates", value: "56.9496° N, 24.1052° E")
                ],
                x: 185, y: 135,
                latitude: 56.9475,
                longitude: 24.1064,
                locationName: "Riga Old Town, Latvia"
            ),
            OSINTNode(
                id: group1Id,
                label: "Known Associates & Contacts",
                subtitle: "Combined Node Group",
                type: .group,
                notes: "Collection of linked contributor identities and contact endpoints combined into one group.",
                groupedNodes: [memberNode1, memberNode2],
                x: -20, y: -210,
                latitude: 59.3293,
                longitude: 18.0686,
                locationName: "Stockholm Cluster, Sweden"
            ),
            OSINTNode(
                id: folder1Id,
                label: "Evidence Screenshots",
                subtitle: "Picture Folder",
                type: .folder,
                notes: "Folder containing captured profile screenshots, avatars, and EXIF landmark photos.",
                x: 20, y: 215,
                latitude: 60.1699,
                longitude: 24.9384,
                locationName: "Helsinki Archive Server, Finland"
            )
        ]

        let edges: [OSINTEdge] = [
            OSINTEdge(sourceId: baseId, targetId: acc1Id, label: "owns"),
            OSINTEdge(sourceId: baseId, targetId: acc2Id, label: "operates"),
            OSINTEdge(sourceId: baseId, targetId: name1Id, label: "alias / identity"),
            OSINTEdge(sourceId: baseId, targetId: place1Id, label: "located in"),
            OSINTEdge(sourceId: baseId, targetId: group1Id, label: "network cluster"),
            OSINTEdge(sourceId: baseId, targetId: folder1Id, label: "evidence folder"),
            OSINTEdge(sourceId: acc1Id, targetId: group1Id, label: "linked contacts")
        ]

        return InvestigationGraph(
            title: "Operation ZeroCool",
            nodes: nodes,
            edges: edges
        )
    }
}
